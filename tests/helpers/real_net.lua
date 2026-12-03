-- The socket bridge's Lua side (docs/fake-projector-design.md §7.6): a
-- transport for the fake runtime's network hook (fake.set_net_transport,
-- §7.5) whose connections are real sockets, held for it by the fake
-- projector's socket bridge (tools/fakepj/bridge.py) and reached with curl
-- through io.popen, as the Hue project's tests/helpers/real_url.lua reaches
-- its fake box. Lua 5.1 has no sockets and the project takes no socket rock.
-- The end-to-end harness (tools/e2e_projector.sh, tests/e2e/) runs with it;
-- busted specs never do (they use tests/helpers/fake_projector.lua).
--
--   local real_net = require("helpers.real_net")
--   local T = real_net.new(opts)
--     opts.state_dir  the running fake's state directory, whose server.json
--                     names its control URL and token (default build/fakepj)
--     opts.curl       the curl command (default "curl")
--     opts.trace      function(line): every bridge call in one line (the
--                     token is never in it)
--     opts.scale      the session's fake seconds per real second (default:
--                     the fake's own --time-scale)
--     opts.c4         the runtime whose clock it follows (default: the global
--                     C4 at each call)
--     opts.routes     the hosts to route at once, {host = pj} or
--                     {host = {pj, kind}}; default the environment's
--                     E2E_ROUTES (what a script's `-- e2e:routes` line asks
--                     tools/e2e_projector.sh for: "HOST=PJ,HOST=PJ"); false
--                     routes nothing
--   T:route(host, pj, kind)   route a host: kind "fake" (default) maps its
--                     TCP 4352 and 4660, UDP 4352 and UDP 9, 7 and 8096 to
--                     projector pj (nil: the only one); "silent", "refused".
--                     Several hosts may name one projector (dual-homed: it
--                     answers at each, and a search is answered from the
--                     address it went to)
--   T:move_projector(pj, host, args)  the `address` event (§6.2, PW13):
--                     projector pj moves to `host` and the old address goes
--                     silent. With only a host the move is instant and
--                     silent; with args.down_s or args.notify the link is
--                     down for args.down_s (default 0) and the unit then
--                     notifies from the new address (unless args.notify is
--                     false, or the switch udp.lkup_on_address_change is
--                     off: then nothing is sent); args.ports moves the
--                     listeners. A host that is no projector's address
--                     (broadcast, loopback) or another projector's is
--                     refused, and a live fake cannot move (an error)
--   T:inject_datagram(from_host, data, opts)  a forged datagram (§6.2
--                     /inject, PU8): the driver's UDP opts.port (4352)
--                     hears `data` from `from_host`, a host that need not be
--                     routed; opts.from_port (4352), opts.pj, opts.session
--                     returns how many sessions heard it
--   T:install(fake)   fake.set_net_transport(T) when the runtime has the hook
--                     (agent F5's); returns how. T:uninstall(fake) clears it
--   T:run_until(pred, max_ms)  move the runtime's clock to each event's
--                     at_ms, firing the timers due before it, then deliver the
--                     event, until pred() holds (true) or max_ms of fake time
--                     have passed (false)
--   T:wait(ms)        let ms of the SESSION's time pass: the runtime's clock
--                     runs on to the session's now plus ms, delivering what
--                     comes. The runtime lags the session while nothing drives
--                     it (a check that waits on real sockets, another runtime's
--                     test), so a window counted in the runtime's own clock
--                     (run_until(false, ms)) may end before an answer that was
--                     sent at its start arrives; T:wait does not
--   T.on_event        function(event): where events go when no hook is
--                     installed (a harness that drives the transport itself)
--   T:control(route, body), T:control_get(route, query)  the rest of the
--                     control API (§6.2): POST /<route>, GET /<route>?query
--   T:close()         ends the bridge session and removes the temporary
--                     directory
--
-- The transport (§7.5): tcp_connect(h), tcp_send(id, data), tcp_close(id),
-- udp_send(host, port, data, opts), udp_listen(port), udp_unlisten(port),
-- next_due(), take_due(now_ms); one curl call each. Events are §7.5's:
-- { at_ms, kind, id, data, port, from_host, from_port }, with `id` the one
-- tcp_connect was given and `at_ms` on the runtime's clock.
--
-- Time. The bridge session's clock is real time times the scale, from the
-- moment the session opened; the runtime's clock is mapped onto it once, by
-- an offset taken when the transport first meets that runtime. take_due(t)
-- long-polls until the session's clock has reached t, so the runtime is
-- never ahead of the real sockets. next_due() is now plus 20 ms, or the
-- session time already known when that is later (nothing can happen before
-- it that the transport has not been told about).
--
-- Safety: the token goes to curl in a config file (curl -K) of mode 0600 in
-- a private temporary directory, never on a command line, so it is not in a
-- process listing; request bodies go through a file of that directory too.
-- The control URL must be http://127.0.0.1:<port>. The bridge itself refuses
-- any target that is not on 127.0.0.1.

local json = require("dkjson")

local real_net = {}

real_net.STEP_MS = 20           -- next_due's look-ahead (§7.6)
real_net.MAX_WAIT_MS = 1000     -- the longest one poll waits (§7.6)
real_net.CURL_MAX_TIME_S = 15   -- one bridge call, the long-poll included

local T = {}
T.__index = T

-- One shell word.
local function q(s)
	return "'" .. (tostring(s):gsub("'", "'\\''")) .. "'"
end

local function slurp(path)
	local f = io.open(path, "rb")
	if not f then
		return nil
	end
	local data = f:read("*a")
	f:close()
	return data
end

local function spit(path, data)
	local f = assert(io.open(path, "wb"))
	f:write(data)
	f:close()
end

-- Base64 (RFC 4648), for the bytes of every send and event.
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64_INDEX = {}
for i = 1, #B64 do
	B64_INDEX[B64:byte(i)] = i - 1
end

function real_net.b64encode(data)
	local out = {}
	for i = 1, #data, 3 do
		local a, b, c = data:byte(i, i + 2)
		local n = a * 65536 + (b or 0) * 256 + (c or 0)
		local d1, d2 = math.floor(n / 262144) % 64, math.floor(n / 4096) % 64
		local d3, d4 = math.floor(n / 64) % 64, n % 64
		out[#out + 1] = B64:sub(d1 + 1, d1 + 1) .. B64:sub(d2 + 1, d2 + 1)
			.. (b and B64:sub(d3 + 1, d3 + 1) or "=") .. (c and B64:sub(d4 + 1, d4 + 1) or "=")
	end
	return table.concat(out)
end

function real_net.b64decode(text)
	text = tostring(text or ""):gsub("[^%w%+/=]", "")
	local out = {}
	for i = 1, #text, 4 do
		local n, pad = 0, 0
		for j = 0, 3 do
			local ch = text:byte(i + j)
			local v = ch and B64_INDEX[ch]
			if v == nil then
				pad = pad + 1
				v = 0
			end
			n = n * 64 + v
		end
		local bytes = string.char(math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
		out[#out + 1] = bytes:sub(1, 3 - pad)
	end
	return table.concat(out)
end

-- server.json of the running fake.
local function read_server(state_dir)
	local path = state_dir .. "/server.json"
	local text = slurp(path)
	assert(text, "real_net: no fake running: " .. path .. " not found (start one with tools/fakepj.py serve)")
	local info = json.decode(text)
	assert(type(info) == "table", "real_net: " .. path .. " is not JSON")
	assert(type(info.control_url) == "string" and info.control_url:match("^http://127%.0%.0%.1:%d+$"),
		"real_net: the control API is on http://127.0.0.1:<port> only")
	assert(type(info.token) == "string" and info.token:match("^[%w%-_]+$"), "real_net: server.json has no token")
	return info
end

function real_net.new(opts)
	opts = opts or {}
	local self = setmetatable({
		state_dir = opts.state_dir or "build/fakepj",
		curl = opts.curl or "curl",
		trace = opts.trace,
		c4 = opts.c4,
		ids = {},          -- the runtime's connection id -> the bridge's
		names = {},        -- the bridge's id -> the runtime's
		pending = {},      -- events polled, not yet taken, oldest first (session ms)
		horizon = 0,       -- the session time up to which every event is known
		seq = 0,
		calls = 0,
	}, T)
	local info = read_server(self.state_dir)
	self.url = info.control_url
	local p = assert(io.popen("mktemp -d \"${TMPDIR:-/tmp}/c4e2e-net.XXXXXX\""))
	self.dir = p:read("*l")
	p:close()
	assert(self.dir and self.dir ~= "", "real_net.new: mktemp -d failed")
	-- The token in a curl config file, mode 0600 from its creation, in the
	-- directory mktemp made 0700.
	self.config = self.dir .. "/curl.cfg"
	assert(os.execute("umask 077 && : > " .. q(self.config)) == 0, "real_net.new: cannot create the curl config")
	spit(self.config, table.concat({
		"header = \"X-Fakepj-Token: " .. info.token .. "\"",
		"header = \"Content-Type: application/json\"",
		"",
	}, "\n"))
	local opened = self:call("open", { scale = opts.scale })
	self.session = opened.session
	self.scale = opened.scale or opts.scale or 1
	self.horizon = opened.now_ms or 0
	self:route_all(opts.routes)
	return self
end

-- The routes of a session at its start: opts.routes (a table), or the
-- environment's E2E_ROUTES ("HOST=PJ[:KIND],HOST=PJ"), or none.
function real_net.parse_routes(text)
	local routes = {}
	for item in tostring(text or ""):gmatch("[^,%s]+") do
		local host, pj, kind = item:match("^([%d%.]+)=([%w_%-]+):?(%a*)$")
		assert(host, "real_net: a route is HOST=PJ or HOST=PJ:KIND, not " .. item)
		routes[#routes + 1] = { host = host, pj = pj, kind = kind ~= "" and kind or "fake" }
	end
	return routes
end

function T:route_all(routes)
	if routes == false then
		return
	end
	local list = {}
	if routes == nil then
		list = real_net.parse_routes(os.getenv("E2E_ROUTES"))
	else
		for host, target in pairs(routes) do
			if type(target) == "table" then
				list[#list + 1] = { host = host, pj = target[1], kind = target[2] or "fake" }
			else
				list[#list + 1] = { host = host, pj = target, kind = "fake" }
			end
		end
		table.sort(list, function(a, b) return a.host < b.host end)
	end
	for _, r in ipairs(list) do
		self:route(r.host, r.pj, r.kind)
	end
end

-- One request of the control API: `method` and `path` (/state, /bridge/poll),
-- a JSON body for a POST, a query for a GET; the decoded answer, or an error
-- naming what went wrong.
function T:request(method, path, body, query)
	assert(self.dir, "real_net: the transport is closed")
	self.seq = self.seq + 1
	self.calls = self.calls + 1
	local url = self.url .. path
	if query then
		local parts = {}
		for k, v in pairs(query) do
			parts[#parts + 1] = tostring(k) .. "=" .. tostring(v):gsub("[^%w%-%._~]", function(c)
				return string.format("%%%02X", c:byte())
			end)
		end
		table.sort(parts)
		if #parts > 0 then
			url = url .. "?" .. table.concat(parts, "&")
		end
	end
	local args = { q(self.curl), "-q -s -S --noproxy '*'", "-K", q(self.config), "--max-time",
		tostring(real_net.CURL_MAX_TIME_S), "-X", method }
	local req
	if method == "POST" then
		req = string.format("%s/req%d.json", self.dir, self.seq)
		-- dkjson writes an empty table as [], and the control API takes objects only.
		spit(req, (body == nil or next(body) == nil) and "{}" or json.encode(body))
		args[#args + 1] = "--data-binary @" .. q(req)
	end
	args[#args + 1] = "-w " .. q("\n%{http_code}") .. " " .. q(url) .. " 2>&1"
	local p = assert(io.popen(table.concat(args, " ")))
	local out = p:read("*a")
	p:close()
	if req then
		os.remove(req)
	end
	local text, code = out:match("^(.*)\n(%d%d%d)$")
	code = tonumber(code)
	local answer = text and json.decode(text) or nil
	if self.trace then
		local shown = {}
		for k, v in pairs(body or query or {}) do
			if k ~= "session" then
				shown[#shown + 1] = k .. "=" .. tostring(v)
			end
		end
		table.sort(shown)
		self.trace(string.format("%s %s {%s} -> %s %s", method, path, table.concat(shown, ", "), tostring(code),
			(text or out):sub(1, 300)))
	end
	if code ~= 200 or type(answer) ~= "table" then
		local why = type(answer) == "table" and answer.error or ((text or out) .. " (HTTP " .. tostring(code) .. ")")
		error("real_net: " .. method .. " " .. path .. " failed: " .. tostring(why), 3)
	end
	return answer
end

-- One bridge request: POST /bridge/<route>, the session added.
function T:call(route, body)
	body = body or {}
	if self.session and route ~= "open" then
		body.session = self.session
	end
	return self:request("POST", "/bridge/" .. route, body)
end

-- The rest of the control API (§6.2), for a harness that drives the fake:
-- T:control("set", {path = "settings.name", value = "Theatre"}) is POST /set;
-- T:control_get("state", {path = "power"}) is GET /state?path=power.
function T:control(route, body)
	return self:request("POST", "/" .. route, body or {})
end

function T:control_get(route, query)
	return self:request("GET", "/" .. route, nil, query)
end

function T:close()
	if self.session and self.dir then
		pcall(self.call, self, "close_session", {})
	end
	self.session = nil
	if self.dir then
		os.execute("rm -rf " .. q(self.dir))
		self.dir = nil
	end
end

function T:route(host, pj, kind)
	return self:call("route", { host = host, pj = pj, kind = kind or "fake" })
end

-- The `address` event: projector pj is now at `host` (the old address goes
-- silent), and after args.down_s of fake time it notifies from there.
function T:move_projector(pj, host, args)
	local body = { host = host }
	for k, v in pairs(args or {}) do
		body[k] = v
	end
	return self:control("event", { pj = pj, name = "address", args = body })
end

-- A forged datagram: the driver's UDP port hears `data` from `from_host`.
function T:inject_datagram(from_host, data, opts)
	opts = opts or {}
	local answer = self:control("inject", { pj = opts.pj, from = from_host,
		data_b64 = real_net.b64encode(tostring(data)), port = opts.port, from_port = opts.from_port,
		session = opts.session })
	return answer.delivered
end

-- The clock ---------------------------------------------------------------

function T:runtime()
	local c4 = self.c4 or rawget(_G, "C4")
	assert(type(c4) == "table" and c4.now_ms, "real_net: no fake runtime (C4 with now_ms)")
	return c4
end

-- runtime ms = session ms + offset, the offset taken when the transport
-- first meets a runtime (a new fake.load_driver is a new runtime).
function T:offset()
	local c4 = self:runtime()
	if self.offset_of ~= c4 then
		self.offset_of = c4
		self.offset_ms = c4.now_ms - self.horizon
	end
	return self.offset_ms
end

-- Ask the bridge for events, waiting up to wait_ms real ms for one.
function T:poll(wait_ms)
	local answer = self:call("poll", { wait_ms = math.max(0, math.min(real_net.MAX_WAIT_MS, math.floor(wait_ms or 0))) })
	for _, ev in ipairs(answer.events or {}) do
		self.pending[#self.pending + 1] = ev
	end
	if answer.dropped then
		error("real_net: the bridge dropped " .. tostring(answer.dropped) .. " events (poll more often)")
	end
	if (answer.now_ms or 0) > self.horizon then
		self.horizon = answer.now_ms
	end
	return answer
end

-- The bridge's event as the runtime sees it.
function T:convert(ev, offset)
	local out = {
		at_ms = ev.at_ms + offset,
		kind = ev.kind,
		port = ev.port,
		from_host = ev.from_host,
		from_port = ev.from_port,
	}
	if ev.id then
		out.id = self.names[ev.id] or ev.id
	end
	if ev.data_b64 then
		out.data = real_net.b64decode(ev.data_b64)
	end
	return out
end

function T:next_due()
	local offset = self:offset()
	if #self.pending > 0 then
		return self.pending[1].at_ms + offset
	end
	return math.max(self:runtime().now_ms + real_net.STEP_MS, self.horizon + offset)
end

function T:take_due(now_ms)
	local offset = self:offset()
	local target = now_ms - offset
	while self.horizon < target do
		local wait = (target - self.horizon) / (self.scale > 0 and self.scale or 1)
		self:poll(math.ceil(wait))
	end
	local out, keep = {}, {}
	for _, ev in ipairs(self.pending) do
		if ev.at_ms <= target then
			out[#out + 1] = self:convert(ev, offset)
		else
			keep[#keep + 1] = ev
		end
	end
	self.pending = keep
	return out
end

-- The transport ------------------------------------------------------------

function T:tcp_connect(h)
	assert(type(h) == "table" and h.id and h.host and h.port, "real_net: tcp_connect({id, host, port})")
	local answer = self:call("connect", { host = h.host, port = tonumber(h.port) })
	self.ids[h.id] = answer.id
	self.names[answer.id] = h.id
	return true
end

function T:tcp_send(id, data)
	local bridge_id = self.ids[id]
	if not bridge_id then
		return nil, "no such connection " .. tostring(id)
	end
	local answer = self:call("send", { id = bridge_id, data_b64 = real_net.b64encode(tostring(data)) })
	if not answer.ok then
		return nil, answer.error
	end
	return true
end

function T:tcp_close(id, rst)
	local bridge_id = self.ids[id]
	if not bridge_id then
		return nil, "no such connection " .. tostring(id)
	end
	self:call("close", { id = bridge_id, rst = rst and true or false })
	return true
end

function T:udp_send(host, port, data, opts)
	opts = opts or {}
	local answer = self:call("udp_send", { host = host, port = tonumber(port),
		data_b64 = real_net.b64encode(tostring(data)), broadcast = opts.broadcast and true or false,
		source_port = opts.source_port and tonumber(opts.source_port) or nil })
	return true, answer.delivered
end

function T:udp_listen(port)
	local ok, err = pcall(self.call, self, "udp_listen", { port = tonumber(port) })
	if not ok then
		return nil, err
	end
	return true
end

function T:udp_unlisten(port)
	self:call("udp_unlisten", { port = tonumber(port) })
	return true
end

-- The harness side ---------------------------------------------------------

function T:install(fake)
	if type(fake) == "table" and type(fake.set_net_transport) == "function" then
		fake.set_net_transport(self)
		self.attached = true
		self.how = "fake.set_net_transport"
	else
		self.attached = false
		self.how = "none (fake.set_net_transport is not in the fake runtime): events go to T.on_event"
	end
	return self.how
end

function T:uninstall(fake)
	if self.attached and type(fake) == "table" and type(fake.set_net_transport) == "function" then
		fake.set_net_transport(nil)
	end
	self.attached = false
end

function T:deliver(ev)
	if self.on_event then
		self.on_event(ev)
	end
end

function T:wait(ms)
	local c4 = self:runtime()
	self:poll(0)  -- the session's clock now, which the runtime may lag
	local target = self.horizon + self:offset() + ms
	return self:run_until(function() return c4.now_ms >= target end, math.max(ms, target - c4.now_ms)
		+ real_net.STEP_MS)
end

function T:run_until(pred, max_ms)
	local c4 = self:runtime()
	local deadline = c4.now_ms + (max_ms or 10000)
	while true do
		if pred() then
			return true
		end
		if c4.now_ms >= deadline then
			return false
		end
		-- One step: at least STEP_MS, and up to what the session already
		-- knows when the runtime lags behind it.
		local step = math.max(real_net.STEP_MS, self.horizon + self:offset() - c4.now_ms)
		local stop = math.min(deadline, c4.now_ms + step)
		if self.attached then
			-- The runtime's advance takes the events through next_due and
			-- take_due, in time order with its timers.
			c4.advance(stop - c4.now_ms)
		else
			for _, ev in ipairs(self:take_due(stop)) do
				if ev.at_ms > c4.now_ms then
					c4.advance(ev.at_ms - c4.now_ms)
				end
				self:deliver(ev)
				if pred() then
					return true
				end
			end
			if stop > c4.now_ms then
				c4.advance(stop - c4.now_ms)
			end
		end
	end
end

return real_net
