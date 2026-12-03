-- The owner's complaint, end to end (docs/v1-design.md §1.3: AC2, AC3, AC4,
-- AC5 and AC7; §11.3's complaint_spec.lua). AWOL's own driver lands a command
-- only on the second press, power included; these specs drive the real
-- driver (src/awol_projector/driver.lua in the fake runtime,
-- tests/helpers/fake_c4.lua) against the Lua fake projector
-- (tests/helpers/fake_projector.lua, profile ltv3500pro, as
-- docs/research/08-firmware-reread.md corrected it) and assert on what the
-- fake received and executed (its log, docs/fake-projector-design.md §6.4)
-- and on what the driver told Control4 (proxy notifications, events,
-- variables and Composer rows), in fake time only.
--
-- Written from the contract, not from an implementation: a failure means the
-- driver (or a module) disagrees with the contract. Every case waits,
-- pending with the reason, while a piece it needs is not in the tree; it runs
-- by itself once the piece is there. Each case also checks the invariants
-- that hold in every spec (AC5: 4660 frames whole; V5 and V23: one line per
-- PJLink connection, only §5.2's lines; AC7: every ON, OFF and
-- INPUT_CHANGED paired with the evidence before it).
--
-- Placeholders only: projector 10.0.2.160, controller 10.0.2.10, MAC
-- 00:00:5e:00:53:01.

-- ======================================================================= harness
-- The helper layer, kept identical in tests/spec/complaint_spec.lua and
-- tests/spec/lifecycle_spec.lua (tests/helpers/ belongs to others). It hides
-- how the driver is loaded (fake.load_driver and its entry points, restarts
-- that carry the store, the properties and the Network tab), how the fake
-- projector is driven (on the runtime's network hook, through a tap that
-- times every contact) and how results are read back (the fake's log, the
-- tap, C4 calls stamped with the fake time), so that an interface that
-- shifts is a change to this block only.

local fake = require("helpers.fake_c4")
local fake_projector = require("helpers.fake_projector")
local log = require("common.log")
local config = require("projector.config")

local H = {}

H.DRIVER = "awol_projector"
H.HOST = "10.0.2.160"
H.MOVED = "10.0.2.161"
H.CONTROLLER = "10.0.2.10"
H.MAC = "00:00:5e:00:53:01"
H.OTHER_MAC = "00:00:5e:00:53:02"
H.PROXY = 5001
H.NET = 6001
-- The controller's local time when a session starts (os.time and os.date follow the fake clock).
H.EPOCH0 = os.time({ year = 2026, month = 12, day = 3, hour = 20, min = 0, sec = 0 })
H.HHMM = "^%d%d:%d%d "

-- §3.4: binding -> PJLink code, Composer name, the fake's source and 4660 row.
H.INPUT = {
	[1000] = { code = "31", name = "HDMI 1", source = "hdmi1", frame = "input_hdmi1" },
	[1001] = { code = "32", name = "HDMI 2", source = "hdmi2", frame = "input_hdmi2" },
	[1002] = { code = "33", name = "HDMI 3", source = "hdmi3", frame = "input_hdmi3" },
	[1003] = { code = "34", name = "AV In", source = "av", frame = "input_av" },
}
H.BY_CODE = {}
for id, row in pairs(H.INPUT) do H.BY_CODE[row.code] = id end

-- §3.10 and §5.3: a key's name in Last Action, its RCNC digit, its 4660 row and what the fake
-- logs when it is injected over each server (PJLink's OK is DPAD_CENTER, 4660's is ENTER).
H.KEY = {
	up = { label = "Up", rcnc = "0", frame = "key_up", pjlink = "key:up", k01 = "key:up" },
	down = { label = "Down", rcnc = "1", frame = "key_down", pjlink = "key:down", k01 = "key:down" },
	left = { label = "Left", rcnc = "2", frame = "key_left", pjlink = "key:left", k01 = "key:left" },
	right = { label = "Right", rcnc = "3", frame = "key_right", pjlink = "key:right", k01 = "key:right" },
	ok = { label = "OK", rcnc = "4", frame = "key_enter", pjlink = "key:dpad_center", k01 = "key:enter" },
	back = { label = "Back", rcnc = "5", frame = "key_back", pjlink = "key:back", k01 = "key:back" },
	menu = { label = "Menu", rcnc = "6", frame = "key_menu", pjlink = "key:menu", k01 = "key:menu" },
	settings = { label = "Settings", rcnc = "7", frame = "key_settings", pjlink = "key:settings",
		k01 = "key:settings" },
	home = { label = "Home", rcnc = "8", pjlink = "key:home" },
}

-- §3.7.
H.EVENT = { powered_on = 1, powered_off = 2, on_outside = 3, off_outside = 4, on_failed = 5, off_failed = 6,
	input_changed = 7, command_failed = 8, needs_attention = 9, attention_cleared = 10 }

-- §5.3: the only 4660 frames v1 writes, whole.
H.FRAMES = {
	power_off = "k01s`000\r", input_hdmi1 = "k01sB014\r", input_hdmi2 = "k01sB024\r", input_hdmi3 = "k01sB034\r",
	input_av = "k01sB001\r", key_up = "k01sU000\r", key_down = "k01sU001\r", key_left = "k01sU002\r",
	key_right = "k01sU003\r", key_enter = "k01sU004\r", key_menu = "k01sU006\r", key_back = "k01sU007\r",
	key_settings = "k01sU008\r",
}

H.FRAME_OF = {}
for id, bytes in pairs(H.FRAMES) do H.FRAME_OF[bytes] = id end

-- §5.2 (and V23): the only PJLink lines v1 builds, without their CR.
H.LINES = { "^%%1POWR %?$", "^%%1INPT 3[1-4]$", "^%%1INPT %?$", "^%%1AVMT 1[01]$", "^%%1AVMT %?$",
	"^%%2RCNC [0-8]$", "^%%1NAME %?$", "^%%1INF1 %?$", "^%%1INF2 %?$", "^%%1INFO %?$", "^%%1CLSS %?$",
	"^%%2SVER %?$" }
if config.POWER_OFF_PATH == "shutdown" then H.LINES[#H.LINES + 1] = "^%%1POWR 0$" end

-- How long a spec waits for each kind of command to end (§6.4's constants), and how long it
-- watches afterwards for anything sent twice.
H.WINDOW = {
	on = config.WAKE_WINDOW_MS + config.BOOT_SETTLE_MS + config.INPUT_WINDOW_MS + 30000,
	off = config.FRESH_READ_MS + config.CONNECT_MS + config.GREETING_MS + config.REPLY_MS + config.OFF_WINDOW_MS
		+ 30000,
	input = config.INPUT_WINDOW_MS + 2 * (config.CONNECT_MS + config.GREETING_MS + config.REPLY_MS) + 10000,
	key = config.KEY_REPLY_MS + config.CONNECT_MS + config.GREETING_MS + config.K01_REPLY_MS + 10000,
	blank = 3 * (config.CONNECT_MS + config.GREETING_MS + config.REPLY_MS) + 10000,
	now = 2000,
}
H.SETTLE = 30000

-- What the specs need, by file and owner (§4.1, §12).
H.PIECES = {
	{ "src/common/tcp_tx.lua", "agent A" }, { "src/common/md5.lua", "agent A" },
	{ "src/awol_projector/projector/pjlink.lua", "agent B" }, { "src/awol_projector/projector/k01.lua", "agent B" },
	{ "src/awol_projector/projector/transport.lua", "agent C" },
	{ "src/awol_projector/projector/queue.lua", "agent C" },
	{ "src/awol_projector/projector/power.lua", "agent D" }, { "src/awol_projector/projector/wol.lua", "agent D" },
	{ "src/awol_projector/projector/inputs.lua", "agent E" }, { "src/awol_projector/projector/keys.lua", "agent E" },
	{ "src/awol_projector/projector/picture.lua", "agent E" },
	{ "src/awol_projector/projector/identity.lua", "agent F" },
	{ "src/awol_projector/projector/listener.lua", "agent F" },
	{ "src/awol_projector/projector/store.lua", "agent F" },
	{ "src/awol_projector/projector/texts.lua", "agent G" }, { "src/awol_projector/projector/surface.lua", "agent G" },
	{ "src/awol_projector/projector/proxy.lua", "agent G" }, { "src/awol_projector/projector/actions.lua", "agent G" },
}

local function read_file(path)
	local f = io.open(path, "rb")
	if not f then return nil end
	local text = f:read("*a")
	f:close()
	return text
end

local function copy(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = copy(x) end
	return out
end

local function unescape(text)   -- the fake log's escaping (§6.4) undone
	text = tostring(text or "")
	local out, i = {}, 1
	while i <= #text do
		local c, n = text:sub(i, i), text:sub(i + 1, i + 1)
		if c ~= "\\" then
			out[#out + 1], i = c, i + 1
		elseif n == "r" or n == "n" then
			out[#out + 1], i = (n == "r" and "\r" or "\n"), i + 2
		elseif n == "x" then
			out[#out + 1], i = string.char(tonumber(text:sub(i + 2, i + 3), 16)), i + 4
		else
			out[#out + 1], i = n, i + 2
		end
	end
	return table.concat(out)
end

local function mac_key(mac)
	return (tostring(mac or ""):lower():gsub("[^%x]", ""))
end

local function plain(text)   -- a literal for a Lua pattern
	return (tostring(text):gsub("%p", "%%%0"))
end

-- What is not in the tree yet, in words; empty once the driver is integrated.
function H.missing()
	if H.missing_cache then return H.missing_cache end
	local out = {}
	for _, piece in ipairs(H.PIECES) do
		if not read_file(piece[1]) then out[#out + 1] = piece[1] .. " (" .. piece[2] .. ")" end
	end
	local lua = read_file("src/awol_projector/driver.lua") or ""
	if not lua:find("projector%.%a") then   -- the scaffold requires no module of projector/
		out[#out + 1] = "driver.lua wired to the modules (§4.18, the coordinator)"
	end
	local xml = (read_file("src/awol_projector/driver.xml") or ""):gsub("<!%-%-.-%-%->", "")
	if not (xml:find('proxybindingid="5001"', 1, true) and xml:find("<id>6001</id>", 1, true)) then
		out[#out + 1] = "driver.xml's frame of §3: proxy 5001 and connection 6001 (the coordinator)"
	end
	for _, name in ipairs({ "set_net_transport", "identify_network", "set_device_mac", "net_record", "net_deliver" }) do
		if type(fake[name]) ~= "function" then out[#out + 1] = "fake." .. name .. " (tests/helpers/fake_c4.lua)" end
	end
	H.missing_cache = out
	return out
end

-- pending() with the reason while anything the case needs is missing; `extra` adds a case's
-- own needs (nil when met).
function H.need(...)
	local wants = {}
	for _, m in ipairs(H.missing()) do wants[#wants + 1] = m end
	for i = 1, select("#", ...) do
		local w = select(i, ...)
		if w then wants[#wants + 1] = w end
	end
	if #wants > 0 then pending("waits for " .. table.concat(wants, "; ")) end
end

-- The wire as the driver sees it: every connection the driver opens, timed, with every event
-- the projector sends back. Datagrams are kept apart (they are hints, never evidence, §5.6).
function H.tap(s)
	local t = { conns = {}, list = {}, datagrams = {}, listening = {} }
	local function now() return s.c4.now_ms end
	function t:tcp_connect(h)
		local c = { id = h.id, host = h.host, port = tonumber(h.port), at = now(), events = {}, sent = {},
			inst = s.instances }
		self.conns[h.id] = c
		self.list[#self.list + 1] = c
		return s.pj:tcp_connect(h)
	end
	function t:tcp_send(id, data)
		local c = self.conns[id]
		if c then c.sent[#c.sent + 1] = { t = now(), data = tostring(data) } end
		return s.pj:tcp_send(id, data)
	end
	function t:tcp_close(id)
		local c = self.conns[id]
		if c and not c.closed then c.closed = now() end
		return s.pj:tcp_close(id)
	end
	function t:udp_send(host, port, data, opts) return s.pj:udp_send(host, port, data, opts) end
	function t:udp_listen(port)
		local ok, err = s.pj:udp_listen(port)
		if ok then self.listening[port] = true end
		return ok, err
	end
	function t:udp_unlisten(port)
		self.listening[port] = nil
		return s.pj:udp_unlisten(port)
	end
	function t:next_due() return s.pj:next_due() end
	function t:take_due(now_ms)
		local evs = s.pj:take_due(now_ms)
		for _, ev in ipairs(evs) do
			if ev.kind == "datagram" then
				self.datagrams[#self.datagrams + 1] = { t = ev.at_ms, data = ev.data, from = ev.from_host }
			else
				local c = self.conns[ev.id]
				if c then
					c.events[#c.events + 1] = { t = ev.at_ms, kind = ev.kind, data = ev.data }
					if ev.kind ~= "data" and ev.kind ~= "connected" and not c.ended then c.ended = ev.at_ms end
				end
			end
		end
		return evs
	end
	return t
end

-- How one contact ended, as §4.1's evidence: "answer" (bytes came), "up" (accepted only),
-- "refused", "silent" (nothing at all until the driver let it go), or nil while open.
function H.contact(c)
	local up
	for _, ev in ipairs(c.events) do
		if ev.kind == "data" then return "answer", ev.t end
		if ev.kind == "connected" then up = up or ev.t end
		if ev.kind == "refused" and not up then return "refused", ev.t end
	end
	if up then return "up", up end
	if c.closed then return "silent", c.closed end
	return nil
end

local Session = {}
Session.__index = Session

local real_time, real_date = os.time, os.date
local STAMPED = { "SendToProxy", "UpdateProperty", "FireEventByID", "SetVariable", "SendWOL", "SendBroadcast",
	"SetBindingStatus", "CreateServer", "DestroyServer" }

-- One spec's world: a fake projector, the driver's runtimes on it one after another, the fake
-- clock (os.time and os.date follow it: the contract's epoch() is os.time(), §4.1).
function H.session()
	local s = setmetatable({ stamps = {}, instances = 0, starts = {}, lines = {}, surfaces = {} }, Session)
	s.saved_sink = log.sink
	log.sink = function(line) s.lines[#s.lines + 1] = line end
	rawset(os, "time", function(t)
		if t ~= nil then return real_time(t) end
		return s:epoch()
	end)
	rawset(os, "date", function(fmt, t)
		return real_date(fmt or "%c", t == nil and s:epoch() or t)
	end)
	return s
end

function Session:epoch()
	local ms = self.c4 and self.c4.now_ms or self.t0 or 0
	return H.EPOCH0 + math.floor((ms - (self.t0 or ms)) / 1000)
end

function Session:close()
	rawset(os, "time", real_time)
	rawset(os, "date", real_date)
	log.sink = self.saved_sink or print
	log.set_debug(false)
	log.set_prefix(nil)
	if type(fake.set_net_transport) == "function" then fake.set_net_transport(nil) end
end

-- The fake projector: ltv3500pro, on, its PJLink remote IP set to the controller (the house).
function Session:projector(opts)
	opts = opts or {}
	local set = { ["settings.notify_ip"] = H.CONTROLLER }
	for k, v in pairs(opts.set or {}) do set[k] = v end
	self.pj = fake_projector.new({ profile = opts.profile, set = set, start = opts.start or "on", host = H.HOST,
		controller = H.CONTROLLER })
	return self.pj
end

function Session:stamp(c4)
	local s, inst = self, self.instances
	for _, name in ipairs(STAMPED) do
		local orig = c4[name]
		if type(orig) == "function" then
			c4[name] = function(me, ...)
				s.stamps[#s.stamps + 1] = { t = c4.now_ms, name = name, args = { ... }, inst = inst }
				return orig(me, ...)
			end
		end
	end
end

function Session:call(name, ...)
	local fn = self.env and self.env[name]
	if type(fn) == "function" then return fake.as(self.env, fn, ...) end
end

-- A runtime of the driver as Director starts one. opts.dit (default DIT_ADDING); opts.carry
-- (what Director keeps: { properties, persist, address, mac }, the address bound before init);
-- opts.properties for a first start.
function Session:start(opts)
	opts = opts or {}
	if not self.pj then self:projector() end
	local carry = opts.carry or {}
	local props, declared = {}, fake.declared_properties(H.DRIVER)
	for k, v in pairs(carry.properties or opts.properties or {}) do
		if declared[k] ~= nil then props[k] = v end
	end
	local env, c4 = fake.load_driver(H.DRIVER, props)
	self:watch_surface()
	if self.c4 then c4.now_ms = self.c4.now_ms end
	self.t0 = self.t0 or c4.now_ms
	for k, v in pairs(carry.persist or {}) do c4.persist[k] = copy(v) end
	if carry.address then c4.network[H.NET] = { address = carry.address, ports = {} } end
	if carry.mac then c4.device_macs[H.NET] = carry.mac end
	self.instances = self.instances + 1
	self.env, self.c4 = env, c4
	self:stamp(c4)
	self.pj:attach(nil, c4)
	self.tap = self.tap or H.tap(self)
	fake.set_net_transport(self.tap)
	local dit = opts.dit or "DIT_ADDING"
	self.starts[#self.starts + 1] = { t = c4.now_ms, dit = dit, inst = self.instances }
	self:call("OnDriverInit", dit)
	self:call("OnDriverLateInit", dit)
	self:advance(0)
	return env, c4
end

-- Every surface the driver builds (projector/surface.lua, section 4.15), with the runtime it
-- belongs to: their histories are the outcome records the cases count (AC1). The driver calls
-- surface.new at late init through the module table fake.load_driver has just loaded afresh.
function Session:watch_surface()
	local sm = package.loaded["projector.surface"]
	if type(sm) ~= "table" or type(sm.new) ~= "function" or sm.watched_by == self then return end
	local orig, s = sm.new, self
	sm.watched_by = self
	sm.new = function(ctx)
		local sf = orig(ctx)
		s.surfaces[#s.surfaces + 1] = { sf = sf, inst = s.instances }
		return sf
	end
end

-- What Director keeps of this runtime for the next one.
function Session:carry()
	local c4 = self.c4
	local net = c4.network[H.NET]
	return { properties = copy(self.env.Properties), persist = copy(c4.persist), address = net and net.address,
		mac = c4.device_macs[H.NET] }
end

-- The end of this runtime: `how` = "update" (OnDriverDestroyed("DIT_UPDATING")), "director"
-- (Director shut down: OnDriverDestroyed without a type), "delete" (Composer's delete:
-- fake.delete_device) or "power" (the controller lost power: nothing is called). Afterwards
-- Director's teardown [assumed]: the runtime's timers are dead, and whatever it left open
-- is closed under it. Returns what the runtime itself left open, and what Director keeps
-- (also in self.carried, for a start({ carry = s.carried }) after a gap).
function Session:stop(how)
	local carry = self:carry()
	if how == "update" then
		self:call("OnDriverDestroyed", "DIT_UPDATING")
	elseif how == "director" then
		self:call("OnDriverDestroyed")
	elseif how == "delete" then
		fake.delete_device(self.c4.device_id)
	end
	local left = { conns = {}, udp = {} }
	for _, c in ipairs(self.tap.list) do
		if c.inst == self.instances and not c.closed and not c.ended then left.conns[#left.conns + 1] = c end
	end
	for port in pairs(self.tap.listening) do left.udp[#left.udp + 1] = port end
	for _, timer in ipairs(self.c4.timers) do timer.active = false end
	for _, c in ipairs(left.conns) do self.tap:tcp_close(c.id) end
	for _, port in ipairs(left.udp) do self.tap:udp_unlisten(port) end
	fake.set_net_transport(self.tap)   -- Director forgets the dead runtime's sockets and servers
	self.stopped, self.carried = how, carry
	return left, carry
end

-- A restart of the same device: `how` as stop(); the next runtime starts with `dit` after
-- `gap_ms` (the time Director takes). Returns what the old runtime left open.
function Session:restart(how, dit, gap_ms, change)
	local left, carry = self:stop(how)
	if gap_ms and gap_ms > 0 then self.pj:advance(gap_ms) end
	if change then change(carry) end
	self:start({ dit = dit, carry = carry })
	return left
end

-- The dealer types (or clears) the address on Connections ▸ Network; `mac` is the ARP entry.
function Session:identify(address, mac)
	fake.identify_network(self.env, H.NET, address, mac)
	self:advance(0)
end

function Session:arp(mac)
	fake.set_device_mac(self.env, H.NET, mac)
end

function Session:proxy(cmd, params)
	return self:call("ReceivedFromProxy", H.PROXY, cmd, params or {})
end

function Session:command(name, params)
	return self:call("ExecuteCommand", name, params or {})
end

function Session:action(name)
	return self:call("ExecuteCommand", "LUA_ACTION", { ACTION = name })
end

function Session:set_property(name, value)
	self.env.Properties[name] = value
	return self:call("OnPropertyChanged", name)
end

-- A datagram arriving at the controller's UDP 4352 as if the projector had sent it.
function Session:datagram(data, from)
	fake.net_deliver({ kind = "datagram", port = 4352, data = data, from_host = from or H.HOST, from_port = 40321 })
	self:advance(0)
end

function Session:now()
	return self.c4.now_ms
end

function Session:advance(ms)
	local left = ms
	repeat
		local step = math.min(left, 60000)
		self.c4.advance(step)
		left = left - step
	until left <= 0
end

-- Advance until pred() holds: true and the time it took, or false after max_ms.
function Session:wait(pred, max_ms, step)
	local start = self.c4.now_ms
	step = step or 100
	while not pred() do
		local spent = self.c4.now_ms - start
		if spent >= max_ms then return false, spent end
		self.c4.advance(math.min(step, max_ms - spent))
	end
	return true, self.c4.now_ms - start
end

function Session:row(name)
	return self.env.Properties[name]
end

function Session:var(name)
	local v = self.c4.variables[name]
	return v and v.value
end

-- A point in time to count from.
function Session:mark(label)
	local last = self.surfaces[#self.surfaces]
	local hist = last and last.sf:history() or {}
	return { t = self.c4.now_ms, seq = self.pj:mark(label or "mark"), stamp = #self.stamps,
		net = #fake.net_record(), conns = #self.tap.list, surf = #self.surfaces,
		rec = hist[#hist] and hist[#hist].seq or 0 }
end

function Session:stamped(name, m)
	local out = {}
	for i = (m and m.stamp or 0) + 1, #self.stamps do
		if self.stamps[i].name == name then out[#out + 1] = self.stamps[i] end
	end
	return out
end

-- The outcome records since m, in order, from the surfaces' histories (§4.15: one record per
-- command, numbered without a gap within a runtime).
function Session:records(m)
	local out = {}
	for i, entry in ipairs(self.surfaces) do
		if not m or i >= m.surf then
			for _, r in ipairs(entry.sf:history()) do
				if not m or i > m.surf or r.seq > m.rec then out[#out + 1] = r end
			end
		end
	end
	return out
end

-- The Last Action texts of the outcome records since m, in order (§10.2).
function Session:last_actions(m)
	local out = {}
	for _, r in ipairs(self:records(m)) do out[#out + 1] = tostring(r.text) end
	return out
end

-- The outcomes since m that report `what` ("On", "Off", "HDMI 2", "Key Up", ...): §10.2's
-- "hh:mm <what>: ..." (and "hh:mm <what> <...>" for "On cancelled by Off" and the like).
function Session:outcomes(m, what)
	local out = {}
	for _, text in ipairs(self:last_actions(m)) do
		if what == nil or text:find(H.HHMM .. plain(what) .. "[: ]") then out[#out + 1] = text end
	end
	return out
end

function Session:wait_outcome(m, what, max_ms)
	local ok = self:wait(function() return #self:outcomes(m, what) > 0 end, max_ms, 100)
	assert(ok, "no outcome for " .. what .. " within " .. max_ms .. " ms; Last Action reads "
		.. tostring(self:row("Last Action")) .. "; Status " .. tostring(self:row("Status")))
	return self:outcomes(m, what)[1]
end

function Session:notified(m, cmd)
	local out = {}
	for _, st in ipairs(self:stamped("SendToProxy", m)) do
		if tonumber(st.args[1]) == H.PROXY and (cmd == nil or st.args[2] == cmd) then out[#out + 1] = st end
	end
	return out
end

function Session:fired(m, id)
	local n = 0
	for _, st in ipairs(self:stamped("FireEventByID", m)) do
		if tonumber(st.args[1]) == id then n = n + 1 end
	end
	return n
end

-- The fake's log since m without the holder's own connections (§5 holder).
function Session:log(m, filter)
	local out, holders = {}, {}
	for _, e in ipairs(self.pj:log({ kind = "accept" })) do
		if e.holder then holders[e.conn] = true end
	end
	local f = copy(filter or {})
	f.since = m and m.seq or nil
	for _, e in ipairs(self.pj:log(f)) do
		if not (e.holder or (e.conn and holders[e.conn])) then out[#out + 1] = e end
	end
	return out
end

function Session:count(m, filter)
	return #self:log(m, filter)
end

-- A PJLink line as it was received, without its digest and line end.
local function line_of(e)
	local text = unescape(e.bytes):gsub("^<digest %a+>", "")
	return (text:gsub("[\r\n]+$", ""))
end

-- Every state-changing thing the driver did to the projector since m (AC6): lines that are no
-- query, every 4660 chunk (v1 has no 4660 query, 08 R1.1), every magic packet, every action
-- the projector executed for the driver's lines and packets, and every C4:SendWOL.
function Session:changes(m)
	local out = {}
	for _, e in ipairs(self:log(m)) do
		if e.kind == "exec" and (e.channel == "pjlink" or e.channel == "k01" or e.channel == "wol") then
			out[#out + 1] = { kind = "exec", action = e.action, text = "executed " .. tostring(e.action) }
		elseif e.kind == "rx" and e.server == "pjlink" and not line_of(e):find("%?$") then
			out[#out + 1] = { kind = "line", line = line_of(e), text = "PJLink line " .. line_of(e) }
		elseif e.kind == "rx" and e.server == "k01" then
			out[#out + 1] = { kind = "chunk", frame = H.FRAME_OF[unescape(e.bytes)], text = "4660 chunk " .. tostring(e.bytes) }
		elseif e.kind == "wol" then
			out[#out + 1] = { kind = "wol", text = "magic packet (" .. tostring(e.verdict) .. ")" }
		end
	end
	for _, st in ipairs(self:stamped("SendWOL", m)) do
		out[#out + 1] = { kind = "sendwol", text = "C4:SendWOL(" .. tostring(st.args[1]) .. ")" }
	end
	return out
end

-- The changes since m that none of `allowed` (predicates on a change) accounts for, as texts.
function Session:unexpected(m, allowed)
	local out = {}
	for _, ch in ipairs(self:changes(m)) do
		local ok = false
		for _, pred in ipairs(allowed or {}) do ok = ok or pred(ch) end
		if not ok then out[#out + 1] = ch.text end
	end
	return out
end

H.allow = {}
function H.allow.wake(ch)
	return ch.kind == "wol" or ch.kind == "sendwol" or (ch.kind == "exec" and ch.action == "power:resume")
end
function H.allow.input(id)
	local row = H.INPUT[id]
	return function(ch)
		return (ch.kind == "line" and ch.line == "%1INPT " .. row.code) or (ch.kind == "chunk" and ch.frame == row.frame)
			or (ch.kind == "exec" and (ch.action == "source:" .. row.source or ch.action == "notify:%2INPT=" .. row.code
				or ch.action == "foreground:livetv"))
	end
end
-- UNBLANK_ON_POWER_ON (§4.12): a fresh unit stores 11 (08 R2.3), so a power-on may light it once.
function H.allow.unblank(ch)
	return (ch.kind == "line" and ch.line == "%1AVMT 10")
		or (ch.kind == "exec" and (ch.action == "laser:on" or ch.action == "avmt_store:10"))
end
function H.allow.off(ch)
	return (ch.kind == "chunk" and ch.frame == "power_off") or (ch.kind == "line" and ch.line == "%1POWR 0")
		or (ch.kind == "exec" and (ch.action == "power:standby_key" or ch.action == "power:shutdown"))
end
function H.allow.key(name)
	local k = H.KEY[name]
	return function(ch)
		return (ch.kind == "line" and ch.line == "%2RCNC " .. k.rcnc) or (ch.kind == "chunk" and k.frame ~= nil
			and ch.frame == k.frame) or (ch.kind == "exec" and (ch.action == k.pjlink or ch.action == k.k01
			or tostring(ch.action):find("^foreground:") ~= nil or tostring(ch.action):find("^notify:") ~= nil))
	end
end
function H.allow.blank(code)
	return function(ch)
		return (ch.kind == "line" and ch.line == "%1AVMT " .. code)
			or (ch.kind == "exec" and (ch.action == "avmt_store:" .. code or ch.action == "laser:on"
				or ch.action == "laser:off"))
	end
end

-- Counts of what the projector received from the driver since m. A 4660 frame is counted by its
-- bytes: the fake logs no row id for a chunk a reply_delay holds before its action.
function Session:frames(m, id)
	local n = 0
	for _, e in ipairs(self:log(m, { kind = "rx", server = "k01" })) do
		if unescape(e.bytes) == H.FRAMES[id] then n = n + 1 end
	end
	return n
end

function Session:input_lines(m, id)
	local row = H.INPUT[id]
	return self:count(m, { kind = "rx", server = "pjlink", cmd = "INPT " .. row.code }) + self:frames(m, row.frame)
end

function Session:key_lines(m, name)
	local k = H.KEY[name]
	local n = self:count(m, { kind = "rx", server = "pjlink", cmd = "RCNC " .. k.rcnc })
	if k.frame then n = n + self:frames(m, k.frame) end
	return n
end

function Session:key_presses(m, name)
	local k = H.KEY[name]
	local n = self:count(m, { kind = "exec", action = k.pjlink, channel = "pjlink" })
	if k.frame then n = n + self:count(m, { kind = "exec", action = k.k01, channel = "k01" }) end
	return n
end

function Session:off_lines(m)
	return self:frames(m, "power_off") + self:count(m, { kind = "rx", server = "pjlink", cmd = "POWR 0" })
end

function Session:off_runs(m)
	return self:count(m, { kind = "exec", action = "power:standby_key", channel = "k01" })
		+ self:count(m, { kind = "exec", action = "power:shutdown", channel = "pjlink" })
end

-- The power state the off path of §6.6 ends in on the fake.
function H.off_state()
	return config.POWER_OFF_PATH == "shutdown" and "off" or "standby"
end

-- The earliest answer or accept from the projector on any of the driver's contacts after t.
function Session:first_alive(t)
	local first
	for _, c in ipairs(self.tap.list) do
		for _, ev in ipairs(c.events) do
			if (ev.kind == "connected" or ev.kind == "data") and ev.t >= t and (first == nil or ev.t < first) then
				first = ev.t
			end
		end
	end
	return first
end

-- The driver's PJLink contacts since m that the projector accepted and that the driver gave up
-- before a greeting (§5.1 `busy`): each leaves a socket on the projector (08 R2.1).
function Session:abandoned(m)
	local n = 0
	for i = m.conns + 1, #self.tap.list do
		local c = self.tap.list[i]
		if c.port == 4352 then
			local up, data = false, false
			for _, ev in ipairs(c.events) do
				up = up or ev.kind == "connected"
				data = data or ev.kind == "data"
			end
			if up and not data and c.closed then n = n + 1 end
		end
	end
	return n
end

-- The driver's PJLink contacts since m, in the order made: { c, at, how }, how = "answer" (the
-- greeting came), "busy" (accepted, given up before a greeting, §5.1), "closed" (the projector
-- closed it first), "refused", "silent", or "open" (still waiting).
function Session:pjlink_contacts(m)
	local out = {}
	for i = (m and m.conns or 0) + 1, #self.tap.list do
		local c = self.tap.list[i]
		if c.port == 4352 then
			local how = H.contact(c)
			if how == "up" then how = (c.closed and "busy") or (c.ended and "closed") or "open" end
			out[#out + 1] = { c = c, at = c.at, how = how or "open" }
		end
	end
	return out
end

-- How many of the driver's latest PJLink contacts since m were given up busy, in a row.
function Session:busy_run(m)
	local n = 0
	for _, k in ipairs(self:pjlink_contacts(m)) do
		if k.how == "busy" then
			n = n + 1
		elseif k.how ~= "open" then
			n = 0
		end
	end
	return n
end

-- Setups -----------------------------------------------------------------------

-- Power State reads `word` (§3.5) within max_ms, or the spec fails in its set-up.
function Session:settle(word, max_ms)
	local ok = self:wait(function() return self:row("Power State") == word end, max_ms or 120000, 250)
	assert(ok, "set-up: Power State never read " .. word .. " (it reads " .. tostring(self:row("Power State"))
		.. "; Status " .. tostring(self:row("Status")) .. ")")
end

-- A working installation: the device added (DIT_ADDING) and addressed while the projector was
-- on, so the driver learned its MAC (EP A8), and the driver settled on On.
function Session:installed(opts)
	self:projector(opts)
	self:start({ dit = "DIT_ADDING" })
	self:identify(H.HOST, H.MAC)
	self:settle("On")
end

-- The projector put in standby with its own remote (EP P2), and the driver settled on Off.
function Session:standby_by_remote()
	self.pj:key("power")
	self:settle("Off", 300000)
end

-- Checks ---------------------------------------------------------------------------

-- §5.5: one wake sequence, the stored MAC in every packet, no packet once the projector
-- answered.
function Session:expect_one_burst(m)
	local wols = self:stamped("SendWOL", m)
	assert(#wols > 0, "no Wake-on-LAN was sent")
	local alive = self:first_alive(m.t)
	for _, w in ipairs(wols) do
		assert.equal(mac_key(H.MAC), mac_key(w.args[1]), "a magic packet for another MAC")
		assert(alive == nil or w.t <= alive, "a magic packet at +" .. (w.t - m.t) .. " ms, after the projector "
			.. "answered at +" .. tostring(alive and alive - m.t) .. " ms: a second burst")
	end
	assert.equal(1, self:count(m, { kind = "exec", action = "power:resume" }), "one boot")
end

-- AC2's power-on: landed with the input confirmed by read-back, everything once.
function Session:expect_power_on(m, id, text)
	local row = H.INPUT[id]
	assert.matches(H.HHMM .. "On: landed in %d+ s %(" .. plain(row.name) .. " confirmed%)$", text)
	for _, t in ipairs(self:last_actions(m)) do
		assert(not (t:find(": failed", 1, true) or t:find("not sent", 1, true) or t:find("Not switched", 1, true)
			or t:find("not acted on", 1, true)), "a failure was reported along the way: " .. t)
	end
	assert.equal("on", self.pj:get("power"))
	assert.equal(row.source, self.pj:get("source"))
	assert.equal("livetv", self.pj:get("foreground"))
	self:expect_one_burst(m)
	assert(self:input_lines(m, id) <= 1, "the input was sent " .. self:input_lines(m, id) .. " times")
	assert.equal(1, self:fired(m, H.EVENT.powered_on), "Powered On")
	assert.equal(0, self:fired(m, H.EVENT.on_failed), "Power On Failed")
	assert.equal(0, self:fired(m, H.EVENT.command_failed), "Command Failed")
	assert.equal(0, self:fired(m, H.EVENT.on_outside), "Turned On Outside Control4")
	-- Proxy ON: once, or once per runtime when an update came in between (§4.16: forced once after start).
	local ons, per = self:notified(m, "ON"), {}
	assert(#ons >= 1, "no proxy ON")
	for _, st in ipairs(ons) do
		per[st.inst] = (per[st.inst] or 0) + 1
		assert(per[st.inst] == 1, "proxy ON twice from one runtime")
	end
	assert.same({}, self:unexpected(m, { H.allow.wake, H.allow.input(id), H.allow.unblank }))
	assert.equal("On", self:row("Power State"))
	assert.equal("1", tostring(self:var("IS_ON")))
end

function Session:expect_power_off(m, text)
	assert.matches(H.HHMM .. "Off: landed in %d+ s$", text)
	assert.equal(1, #self:last_actions(m), "one outcome: " .. table.concat(self:last_actions(m), " | "))
	assert.equal(1, self:off_lines(m), "the off was sent once")
	assert.equal(1, self:off_runs(m), "the projector turned off once")
	if config.POWER_OFF_PATH == "shutdown" then
		assert.equal(1, self:count(m, { kind = "rx", server = "pjlink", cmd = "POWR 0" }), "the PJLink shutdown")
	else
		assert.equal(1, self:frames(m, "power_off"), "the 4660 standby")
	end
	assert.equal(H.off_state(), self.pj:get("power"))
	assert.equal(1, self:fired(m, H.EVENT.powered_off), "Powered Off")
	assert.equal(0, self:fired(m, H.EVENT.off_failed), "Power Off Failed")
	assert.equal(0, self:fired(m, H.EVENT.off_outside), "Turned Off Outside Control4")
	assert.equal(1, #self:notified(m, "OFF"), "proxy OFF")
	assert.same({}, self:unexpected(m, { H.allow.off }))
	assert.equal("Off", self:row("Power State"))
	assert.equal("0", tostring(self:var("IS_ON")))
end

function Session:expect_input(m, id, text)
	local row = H.INPUT[id]
	assert.matches(H.HHMM .. plain(row.name) .. ": landed in [%d%.]+ s$", text)
	assert.equal(1, #self:last_actions(m), "one outcome: " .. table.concat(self:last_actions(m), " | "))
	assert.equal(1, self:input_lines(m, id), "the input was sent once")
	assert.equal(row.source, self.pj:get("source"))
	assert.equal(1, self:fired(m, H.EVENT.input_changed), "Input Changed")
	assert.equal(0, self:fired(m, H.EVENT.command_failed), "Command Failed")
	local changed = self:notified(m, "INPUT_CHANGED")
	assert.equal(1, #changed, "INPUT_CHANGED once")
	assert.equal(tostring(id), tostring((changed[1].args[3] or {}).INPUT))
	assert.same({}, self:unexpected(m, { H.allow.input(id) }))
end

function Session:expect_key(m, name, text)
	local k = H.KEY[name]
	assert.matches(H.HHMM .. "Key " .. plain(k.label) .. ": accepted$", text)
	assert.equal(1, #self:last_actions(m), "one outcome: " .. table.concat(self:last_actions(m), " | "))
	assert.equal(1, self:key_lines(m, name), "the key was sent once")
	assert.equal(1, self:key_presses(m, name), "the key was injected once")
	assert.equal(0, self:fired(m, H.EVENT.command_failed), "Command Failed")
	assert.same({}, self:unexpected(m, { H.allow.key(name) }))
end

-- The invariants every spec keeps (run after each case).
function Session:invariants()
	if not self.pj then return end
	local problems = {}
	local function bad(text) problems[#problems + 1] = text end
	-- AC5 (and V23 for 4660): every chunk the projector read from the driver is one whole v1 frame.
	local whole = {}
	for _, bytes in pairs(H.FRAMES) do whole[bytes] = true end
	local lines_per_conn = {}
	for _, e in ipairs(self:log(nil, { kind = "rx" })) do
		if e.server == "k01" then
			if e.verdict == "unmatched" then bad("AC5: an unmatched 4660 chunk " .. tostring(e.bytes)) end
			if not whole[unescape(e.bytes)] then bad("AC5/V23: a 4660 chunk that is no v1 frame: " .. tostring(e.bytes)) end
		elseif e.server == "pjlink" then
			lines_per_conn[e.conn] = (lines_per_conn[e.conn] or 0) + 1
			if e.verdict == "discarded" then bad("V5: bytes after the line on PJLink " .. tostring(e.conn)) end
			local ok = false
			for _, pattern in ipairs(H.LINES) do ok = ok or line_of(e):find(pattern) ~= nil end
			if not ok and e.verdict ~= "discarded" then bad("V23: a PJLink line §5.2 does not build: " .. line_of(e)) end
		end
	end
	for conn, n in pairs(lines_per_conn) do
		if n > 1 then bad("V5: " .. n .. " lines on PJLink connection " .. conn) end
	end
	-- V5 and AC3: a PJLink line is written in the callback that read the greeting.
	for _, c in ipairs(self.tap.list) do
		if c.port == 4352 then
			local greeting
			for _, ev in ipairs(c.events) do
				if ev.kind == "data" and ev.data:find("^PJLINK") then
					greeting = ev.t
					break
				end
			end
			-- (a close may come 1 ms later, from CLOSE_FROM_TIMER's timer, §4.2)
			if greeting and (#c.sent == 0 or c.sent[1].t > greeting) and not (c.closed and c.closed <= greeting + 1) then
				bad("V5: PJLink connection " .. c.id .. " held after its greeting at " .. (greeting - self.t0) .. " ms")
			end
			if #c.sent > 1 then bad("V5: " .. #c.sent .. " writes on PJLink connection " .. c.id) end
		elseif c.port == 4660 then
			-- AC5, V6: the next frame only after the previous one's reply.
			for i = 2, #c.sent do
				local replied = false
				for _, ev in ipairs(c.events) do
					replied = replied or (ev.kind == "data" and ev.t >= c.sent[i - 1].t and ev.t <= c.sent[i].t)
				end
				if not replied then bad("AC5: a 4660 frame written before the previous one's reply on " .. c.id) end
			end
		end
	end
	for _, p in ipairs(self:pairing_problems()) do bad(p) end
	assert.same({}, problems)
end

-- AC7 and §6.5: every ON, OFF and INPUT_CHANGED the driver sent paired with the evidence before
-- it on the wire; never MUTE_CHANGED or VOLUME_LEVEL_CHANGED; ON and OFF never twice in a row.
function Session:pairing_problems()
	local problems = {}
	local refused_silent = config.STANDBY_LOOKS == "refused"
	local start_of = {}
	for _, st in ipairs(self.starts) do start_of[st.inst] = st.t end
	local function alive_in(a, b)
		for _, c in ipairs(self.tap.list) do
			for _, ev in ipairs(c.events) do
				if (ev.kind == "connected" or ev.kind == "data") and ev.t >= a and ev.t <= b then return true end
			end
		end
		return false
	end
	local function last_alive(b)
		local last
		for _, c in ipairs(self.tap.list) do
			for _, ev in ipairs(c.events) do
				if (ev.kind == "connected" or ev.kind == "data") and ev.t <= b and (last == nil or ev.t > last) then
					last = ev.t
				end
			end
		end
		return last
	end
	local function confirmed_silence(b)
		local after = last_alive(b) or -math.huge
		local first, last
		for _, c in ipairs(self.tap.list) do
			local how, at = H.contact(c)
			if (how == "silent" or (how == "refused" and refused_silent)) and c.at >= after and at <= b then
				first = (first == nil or c.at < first) and c.at or first
				last = (last == nil or c.at > last) and c.at or last
			end
		end
		return first ~= nil and last - first >= config.CONFIRM_SILENCE_MS
	end
	local function last_read(a, b)
		local value, at
		for _, c in ipairs(self.tap.list) do
			if c.port == 4352 then
				for _, ev in ipairs(c.events) do
					local v = ev.kind == "data" and ev.data:match("INPT=(%w+)")
					if v and v ~= "OK" and ev.t >= a and ev.t <= b and (at == nil or ev.t >= at) then value, at = v, ev.t end
				end
			end
		end
		return value
	end
	local last_power = {}
	for _, st in ipairs(self:notified(nil)) do
		local cmd, params, t = st.args[2], st.args[3] or {}, st.t
		local since = start_of[st.inst] or self.t0
		if cmd == "MUTE_CHANGED" or cmd == "VOLUME_LEVEL_CHANGED" then
			problems[#problems + 1] = "AC7: " .. cmd .. " was sent (v1 sends none, V15)"
		elseif cmd == "ON" or cmd == "OFF" then
			local prev = last_power[st.inst]
			if prev and prev.cmd == cmd then
				problems[#problems + 1] = "§6.5: proxy " .. cmd .. " twice in a row (at +" .. (t - self.t0) .. " ms)"
			end
			if cmd == "ON" and not alive_in(prev and prev.t or since, t) then
				problems[#problems + 1] = "AC7: proxy ON at +" .. (t - self.t0) .. " ms with no answer from the projector"
			elseif cmd == "OFF" and not confirmed_silence(t) then
				problems[#problems + 1] = "AC7: proxy OFF at +" .. (t - self.t0) .. " ms before silence was confirmed"
			end
			last_power[st.inst] = { cmd = cmd, t = t }
		elseif cmd == "INPUT_CHANGED" then
			local id = tonumber(params.INPUT)
			local read = last_read(since, t)
			if not (id and H.INPUT[id] and read == H.INPUT[id].code) then
				problems[#problems + 1] = "AC7: INPUT_CHANGED " .. tostring(params.INPUT) .. " at +" .. (t - self.t0)
					.. " ms; the last read showed " .. tostring(read)
			end
		end
	end
	return problems
end

-- One case: the gate, a session, the case, the invariants, and the session closed whatever
-- happened.
local function case(name, fn, ...)
	local extra = { ... }
	it(name, function()
		H.need(unpack(extra))
		local s = H.session()
		finally(function() s:close() end)
		fn(s)
		s:invariants()
	end)
end
-- =================================================================== end of harness

local GAPS = { { "0 s", 0 }, { "31 s", 31000 }, { "5 min", 300000 }, { "1 h", 3600000 } }

-- PJLink held until the transport rests (§5.1, §6.2: PJLINK_BUSY_LIMIT busy contacts in a row).
-- The holds last three poll intervals, back to back, so two of the driver's attempts in a row
-- land inside one hold whatever the phase of its polls (with 30 s holds and a 30 s poll every
-- attempt can fall in a hold's last moments and be served). Fails in the set-up unless the
-- rest was reached; returns with the rest just begun, so the command under test is sent in it.
local function rest_pjlink(s)
	s.pj:fault("holder", { hold_s = 3 * config.POLL_ON_MS / 1000, gap_s = 0.1 })
	local start = s:mark("until resting")
	local ok = s:wait(function() return s:busy_run(start) >= config.PJLINK_BUSY_LIMIT end,
		3 * config.POLL_ON_MS, 20)
	assert(ok, "set-up: the driver never gave PJLink up " .. config.PJLINK_BUSY_LIMIT .. " times in a row ("
		.. s:busy_run(start) .. ")")
	local contacts = s:pjlink_contacts(start)
	assert.equal("busy", contacts[#contacts].how, "set-up: the rest begins at the last busy contact")
	s:advance(100)
end

describe("the owner's complaint (docs/v1-design.md §1.3)", function()
	describe("AC2: a command lands on the first press", function()
		describe("one ON with one SET_INPUT from standby: the projector boots and the input is read back", function()
			for _, gap in ipairs(GAPS) do
				case("after " .. gap[1] .. " in standby", function(s)
					s:installed()
					s:standby_by_remote()
					s:advance(gap[2])
					local m = s:mark("press")
					s:proxy("ON")
					s:proxy("SET_INPUT", { INPUT = "1001" })
					local text = s:wait_outcome(m, "On", H.WINDOW.on)
					s:advance(H.SETTLE)
					s:expect_power_on(m, 1001, text)
					assert.equal(1, s:input_lines(m, 1001), "one input line")
					local changed = s:notified(m, "INPUT_CHANGED")
					assert.equal(1, #changed, "INPUT_CHANGED once")
					assert.equal("1001", tostring(changed[1].args[3].INPUT))
					assert.equal(1, s:fired(m, H.EVENT.input_changed), "Input Changed")
				end)
			end

			case("with SET_INPUT before ON, as a source pick may send them (EC R1)", function(s)
				s:installed()
				s:standby_by_remote()
				s:advance(31000)
				local m = s:mark("press")
				s:proxy("SET_INPUT", { INPUT = "1001" })
				s:proxy("ON")
				local text = s:wait_outcome(m, "On", H.WINDOW.on)
				s:advance(H.SETTLE)
				s:expect_power_on(m, 1001, text)
				assert.equal(1, s:input_lines(m, 1001), "one input line")
			end)

			-- The house: the projector stays on the receiver's input, HDMI 1, which it already
			-- shows after the boot. §4.10 sends the input before reading it back, §7.2 R4 says
			-- "switch only if needed": either way at most one line, and the read-back confirms it.
			case("to the input it already shows (the house: the receiver on HDMI 1)", function(s)
				s:installed()
				s:standby_by_remote()
				s:advance(300000)
				local m = s:mark("press")
				s:proxy("ON")
				s:proxy("SET_INPUT", { INPUT = "1000" })
				local text = s:wait_outcome(m, "On", H.WINDOW.on)
				s:advance(H.SETTLE)
				s:expect_power_on(m, 1000, text)
			end)
		end)

		describe("one OFF from on: one standby, confirmed by silence", function()
			for _, gap in ipairs(GAPS) do
				case("after " .. gap[1] .. " on", function(s)
					s:installed()
					s:advance(gap[2])
					local m = s:mark("press")
					s:proxy("OFF")
					local text = s:wait_outcome(m, "Off", H.WINDOW.off)
					s:advance(H.SETTLE)
					s:expect_power_off(m, text)
				end)
			end
		end)

		describe("one SET_INPUT while on: one input line, read back", function()
			for _, gap in ipairs(GAPS) do
				case("after " .. gap[1] .. " on", function(s)
					s:installed()
					s:advance(gap[2])
					local m = s:mark("press")
					s:proxy("SET_INPUT", { INPUT = "1001" })
					local text = s:wait_outcome(m, "HDMI 2", H.WINDOW.input)
					s:advance(H.SETTLE)
					s:expect_input(m, 1001, text)
				end)
			end
		end)

		describe("one key while on: injected once", function()
			for _, gap in ipairs(GAPS) do
				case("after " .. gap[1] .. " on", function(s)
					s:installed()
					s:advance(gap[2])
					local m = s:mark("press")
					s:proxy("UP")
					local text = s:wait_outcome(m, "Key Up", H.WINDOW.key)
					s:advance(H.SETTLE)
					s:expect_key(m, "up", text)
				end)
			end
		end)
	end)

	describe("AC3: the held PJLink thread (fault holder: 30 s holds, back to back)", function()
		local function held(s)
			s:installed()
			s.pj:fault("holder", { hold_s = 30, gap_s = 0.1 })
			s:advance(1000)
		end

		case("an input goes through 4660 within 5 s and ends accepted, not confirmed", function(s)
			held(s)
			local m = s:mark("press")
			s:proxy("SET_INPUT", { INPUT = "1001" })
			local ok = s:wait(function() return s:frames(m, "input_hdmi2") > 0 end,
				5000, 50)
			assert(ok, "no 4660 input frame within 5 s")
			local text = s:wait_outcome(m, "HDMI 2", H.WINDOW.input)
			s:advance(H.SETTLE)
			assert.matches(H.HHMM .. "HDMI 2: accepted by the projector, not confirmed %(PJLink held by another system%)$",
				text)
			assert.equal(1, #s:last_actions(m), "one outcome")
			assert.equal("hdmi2", s.pj:get("source"))
			assert.equal(1, s:input_lines(m, 1001), "one input line, on 4660")
			assert.equal(0, s:count(m, { kind = "rx", server = "pjlink", cmd = "INPT 32" }), "nothing written on PJLink")
			assert.same({}, s:notified(m, "INPUT_CHANGED"), "no INPUT_CHANGED without a read-back")
			assert.equal(0, s:fired(m, H.EVENT.input_changed))
			assert.equal(0, s:fired(m, H.EVENT.command_failed))
		end)

		case("a key goes through 4660 within 5 s and ends accepted", function(s)
			held(s)
			local m = s:mark("press")
			s:proxy("UP")
			local ok = s:wait(function() return s:frames(m, "key_up") > 0 end,
				5000, 50)
			assert(ok, "no 4660 key frame within 5 s")
			local text = s:wait_outcome(m, "Key Up", H.WINDOW.key)
			s:advance(H.SETTLE)
			s:expect_key(m, "up", text)
			assert.equal(0, s:count(m, { kind = "rx", server = "pjlink", cmd = "RCNC 0" }), "nothing written on PJLink")
		end)

		case("the laser blank, PJLink only, fails with \"PJLink held by another system\"", function(s)
			held(s)
			local m = s:mark("press")
			s:command("Picture Blank", { State = "On" })
			local text = s:wait_outcome(m, "Picture blank", H.WINDOW.blank)
			s:advance(H.SETTLE)
			assert.matches(H.HHMM .. "Picture blank On: failed", text)
			assert.truthy(text:find("PJLink held by another system", 1, true), text)
			assert.equal(1, #s:last_actions(m), "one outcome")
			assert.equal(0, s:count(m, { kind = "rx", server = "pjlink", cmd = "AVMT 11" }), "no blank written")
			assert.equal(true, s.pj:get("laser"))
			assert.equal(1, s:fired(m, H.EVENT.command_failed), "Command Failed")
		end)

		case("Home, PJLink only, fails with \"PJLink held by another system\" and never goes to 4660", function(s)
			held(s)
			local m = s:mark("press")
			s:proxy("HOME")
			local text = s:wait_outcome(m, "Key Home", H.WINDOW.key)
			s:advance(H.SETTLE)
			assert.truthy(text:find("PJLink held by another system", 1, true), text)
			assert.equal(1, #s:last_actions(m), "one outcome")
			assert.equal(0, s:key_lines(m, "home"), "no Home written")
			assert.equal(0, s:count(m, { kind = "rx", server = "k01" }), "nothing on 4660")
			assert.equal(1, s:fired(m, H.EVENT.command_failed), "Command Failed")
		end)

		-- AC3 as corrected: a PJLink connection is given up only on a `busy` outcome, and never a
		-- third in a row without a rest of PJLINK_REST_MS between (§5.1: each rest ends in one
		-- try, which starts the next rest when it is busy too); a try the holder lets through is
		-- served and counts as an answer.
		case("the driver gives PJLink up only when busy, never a third time in a row without a rest", function(s)
			held(s)
			local m = s:mark("ten minutes held")
			s:advance(120000)
			s:proxy("SET_INPUT", { INPUT = "1001" })
			s:advance(60000)
			s:proxy("DOWN")
			s:advance(420000)
			local contacts = s:pjlink_contacts(m)
			local run, last_busy = 0, nil
			for i, k in ipairs(contacts) do
				local where = "PJLink contact " .. k.c.id .. " at +" .. (k.at - m.t) .. " ms"
				if k.how == "answer" then
					assert(#k.c.sent >= 1, where .. " got its greeting and carried no line")
					run = 0
				elseif k.how == "busy" then
					if run >= config.PJLINK_BUSY_LIMIT then
						assert(k.at - last_busy >= config.PJLINK_REST_MS, where .. ": busy again " .. (k.at - last_busy)
							.. " ms after the last, with no rest between")
					end
					run, last_busy = run + 1, k.at
				else
					assert(k.how == "open" and i == #contacts, where .. " ended " .. k.how
						.. ": neither carrying its line nor busy")
				end
			end
			assert(s:abandoned(m) >= config.PJLINK_BUSY_LIMIT, "the holder was never met")
		end)

		case("while PJLink rests, a command goes to 4660 at once, opening no PJLink connection", function(s)
			s:installed()
			rest_pjlink(s)
			local m = s:mark("press")
			s:proxy("DOWN")
			local sent = s:wait(function() return s:frames(m, "key_down") > 0 end,
				config.CONNECT_MS + config.K01_REPLY_MS, 20)
			assert(sent, "no 4660 key frame while PJLink rests")
			for i = m.conns + 1, #s.tap.list do
				assert.are_not.equal(4352, s.tap.list[i].port, "a PJLink connection opened during the rest")
			end
			local text = s:wait_outcome(m, "Key Down", H.WINDOW.key)
			s:expect_key(m, "down", text)
		end)
	end)

	describe("AC4: never twice, even when the reply is late or lost", function()
		local path = config.POWER_OFF_PATH == "shutdown" and { server = "pjlink", match = "POWR", lose = "fin" }
			or { server = "k01", match = "power_off", lose = "keep" }

		case("a key over PJLink whose reply comes 8 s late is injected once, never repeated", function(s)
			s:installed()
			s.pj:fault("reply_delay", { server = "pjlink", match = "RCNC", ms = 8000 })
			local m = s:mark("press")
			s:proxy("UP")
			local text = s:wait_outcome(m, "Key Up", H.WINDOW.key)
			s:advance(60000)
			assert.matches(H.HHMM .. "Key Up: no answer in %d+ s: it may have been pressed; not repeated$", text)
			assert.equal(1, s:key_lines(m, "up"), "one key line")
			assert.equal(0, s:count(m, { kind = "rx", server = "k01" }), "no fallback to 4660 after the write")
			assert.equal(1, s:key_presses(m, "up"), "one injection")
		end)

		case("a key over PJLink whose reply is lost is injected once, never repeated", function(s)
			s:installed()
			s.pj:fault("lose_reply", { server = "pjlink", match = "RCNC", ["then"] = "fin" })
			local m = s:mark("press")
			s:proxy("UP")
			local text = s:wait_outcome(m, "Key Up", H.WINDOW.key)
			s:advance(60000)
			assert.truthy(text:find("not repeated", 1, true), text)
			assert.equal(1, s:key_lines(m, "up"), "one key line")
			assert.equal(0, s:count(m, { kind = "rx", server = "k01" }), "no fallback to 4660 after the write")
			assert.equal(1, s:key_presses(m, "up"), "one injection")
		end)

		case("a key over 4660 (PJLink held) whose ACK comes 8 s late is injected once", function(s)
			s:installed()
			s.pj:fault("holder", { hold_s = 30, gap_s = 0.1 })
			s.pj:fault("reply_delay", { server = "k01", match = "key_up", ms = 8000 })
			s:advance(1000)
			local m = s:mark("press")
			s:proxy("UP")
			local text = s:wait_outcome(m, "Key Up", H.WINDOW.key)
			s:advance(60000)
			assert.truthy(text:find("not repeated", 1, true), text)
			assert.equal(1, s:key_lines(m, "up"), "one key frame")
			assert.equal(0, s:count(m, { kind = "rx", server = "pjlink", cmd = "RCNC 0" }), "nothing on PJLink")
			assert.equal(1, s:key_presses(m, "up"), "one injection")
		end)

		case("a key over 4660 (PJLink held) whose ACK is lost is injected once", function(s)
			s:installed()
			s.pj:fault("holder", { hold_s = 30, gap_s = 0.1 })
			s.pj:fault("lose_reply", { server = "k01", match = "key_up", ["then"] = "keep" })
			s:advance(1000)
			local m = s:mark("press")
			s:proxy("UP")
			local text = s:wait_outcome(m, "Key Up", H.WINDOW.key)
			s:advance(60000)
			assert.truthy(text:find("not repeated", 1, true), text)
			assert.equal(1, s:key_lines(m, "up"), "one key frame")
			assert.equal(1, s:key_presses(m, "up"), "one injection")
		end)

		case("the standby whose ACK comes 8 s late is sent once and lands", function(s)
			s:installed()
			s.pj:fault("reply_delay", { server = path.server, match = path.match, ms = 8000 })
			local m = s:mark("press")
			s:proxy("OFF")
			local text = s:wait_outcome(m, "Off", H.WINDOW.off)
			s:advance(config.OFF_WINDOW_MS)
			s:expect_power_off(m, text)
		end)

		case("the standby whose ACK is lost is sent once and lands", function(s)
			s:installed()
			s.pj:fault("lose_reply", { server = path.server, match = path.match, ["then"] = path.lose })
			local m = s:mark("press")
			s:proxy("OFF")
			local text = s:wait_outcome(m, "Off", H.WINDOW.off)
			s:advance(config.OFF_WINDOW_MS)
			s:expect_power_off(m, text)
		end)

		case("a standby that acts after OFF_WINDOW_MS ends in Power Off Failed and is not repeated", function(s)
			s:installed()
			s.pj:fault("reply_delay", { server = path.server, match = path.match, phase = "before_action",
				ms = config.OFF_WINDOW_MS + 20000 })
			local m = s:mark("press")
			s:proxy("OFF")
			local text = s:wait_outcome(m, "Off", H.WINDOW.off)
			assert.matches(H.HHMM .. "Off: failed: still answering %d+ s after the .-; not repeated", text)
			assert.equal(1, s:fired(m, H.EVENT.off_failed), "Power Off Failed")
			s:advance(config.OFF_WINDOW_MS + 60000)
			assert.equal(1, s:off_lines(m), "the off was sent once")
			assert.equal(1, s:off_runs(m), "and ran once, late")
			assert.equal(H.off_state(), s.pj:get("power"))
		end)

		case("a second press while a key is in flight is dropped, not queued", function(s)
			s:installed()
			s.pj:fault("ui_busy", { ms = 2000 })
			local m = s:mark("press")
			s:proxy("UP")
			s:advance(100)
			s:proxy("UP")
			s:wait_outcome(m, "Key Up", H.WINDOW.key)
			s:advance(H.SETTLE)
			local dropped = 0
			for _, text in ipairs(s:outcomes(m, "Key Up")) do
				if text:find("^%d%d:%d%d Key Up: dropped %(another key was still in flight%)$") then dropped = dropped + 1 end
			end
			assert.equal(1, dropped, "the second press dropped: " .. table.concat(s:last_actions(m), " | "))
			assert.equal(1, s:key_lines(m, "up"), "one key line")
			assert.equal(1, s:key_presses(m, "up"), "one injection")
		end)
	end)

	describe("AC5: 4660 never merges two commands", function()
		local function held(s)
			s:installed()
			s.pj:fault("holder", { hold_s = 30, gap_s = 0.1 })
			s:advance(1000)
		end
		-- Held until PJLink rests (§6.2): every command of the case goes to 4660 at once.
		local function resting(s)
			s:installed()
			rest_pjlink(s)
		end

		case("an input and a key in the same millisecond reach 4660 as two whole frames", function(s)
			held(s)
			local m = s:mark("press")
			s:proxy("SET_INPUT", { INPUT = "1001" })
			s:proxy("UP")
			s:advance(H.WINDOW.input)
			assert.equal(1, s:frames(m, "input_hdmi2"), "the input frame")
			assert.equal(1, s:frames(m, "key_up"), "the key frame")
			assert.equal(0, s:count(m, { kind = "rx", server = "k01", verdict = "unmatched" }))
			assert.equal("hdmi2", s.pj:get("source"))
			assert.equal(1, s:key_presses(m, "up"))
		end)

		case("a held key repeats one whole frame at a time, each after the reply, and stops at its release", function(s)
			resting(s)
			local m = s:mark("hold")
			s:proxy("START_UP")
			s:advance(2000)
			s:proxy("STOP_UP")
			local stopped = s:mark("released")
			s:advance(10000)
			local frames = s:frames(m, "key_up")
			assert(frames >= 2, "the held key was pressed " .. frames .. " times in 2 s")
			assert(frames <= math.floor(2000 / config.KEY_REPEAT_MS) + 2, frames .. " presses in 2 s")
			assert(s:frames(stopped, "key_up") <= 1, "more than the frame in flight after the release")
			assert.equal(0, s:count(m, { kind = "rx", server = "k01", verdict = "unmatched" }))
			assert.equal(frames, s:key_presses(m, "up"), "every frame one injection")
		end)

		-- The 4660 server accepts a connection 100 ms after the last (08 R3.3) and reads what has
		-- arrived as one chunk: two frames written on a fresh link before that would be one.
		case("after the server closed the link, a reopened link still carries one frame at a time", function(s)
			resting(s)
			s.pj:fault("k01_close")
			s:advance(0)
			local m = s:mark("press")
			s:proxy("SET_INPUT", { INPUT = "1001" })
			s:proxy("DOWN")
			s:advance(H.WINDOW.input)
			assert.equal(1, s:frames(m, "input_hdmi2"), "the input frame")
			assert.equal(1, s:frames(m, "key_down"), "the key frame")
			assert.equal(0, s:count(m, { kind = "rx", server = "k01", verdict = "unmatched" }))
			assert.equal("hdmi2", s.pj:get("source"))
		end)
	end)

	describe("AC7: Control4 is told the truth only", function()
		case("a start with the projector on: ON and INPUT_CHANGED once each, after the reads", function(s)
			s:projector()
			s:start({ dit = "DIT_ADDING" })
			local m = s:mark("address typed")
			s:identify(H.HOST, H.MAC)
			s:settle("On")
			s:advance(60000)
			assert.equal(1, #s:notified(m, "ON"), "ON once")
			assert.same({}, s:notified(m, "OFF"))
			local changed = s:notified(m, "INPUT_CHANGED")
			assert.equal(1, #changed, "INPUT_CHANGED once")
			assert.equal("1000", tostring(changed[1].args[3].INPUT))
			assert.same({}, s:changes(m))
		end)

		case("a start with the projector in standby: OFF once, after confirmed silence", function(s)
			s:projector({ start = "standby" })
			s:start({ dit = "DIT_ADDING" })
			local m = s:mark("address typed")
			s:identify(H.HOST, H.MAC)
			s:settle("Off")
			s:advance(120000)
			assert.equal(1, #s:notified(m, "OFF"), "OFF once")
			assert.same({}, s:notified(m, "ON"))
			assert.same({}, s:notified(m, "INPUT_CHANGED"))
			assert.same({}, s:changes(m))
		end)

		case("the remote's standby: OFF only once silence is confirmed, and the events say outside", function(s)
			s:installed()
			local m = s:mark("remote")
			s.pj:key("power")
			s:settle("Off", 300000)
			s:advance(60000)
			local off = s:notified(m, "OFF")
			assert.equal(1, #off, "OFF once")
			assert(off[1].t - m.t >= config.CONFIRM_SILENCE_MS, "OFF " .. (off[1].t - m.t) .. " ms after the standby")
			assert.equal(1, s:fired(m, H.EVENT.powered_off), "Powered Off")
			assert.equal(1, s:fired(m, H.EVENT.off_outside), "Turned Off Outside Control4")
			assert.same({}, s:changes(m))
		end)

		case("the remote's power-on: ON at the first answer, outside events, no input chosen (EP P8)", function(s)
			s:installed()
			s:standby_by_remote()
			local m = s:mark("remote")
			s.pj:key("power")
			s:settle("On", 120000)
			s:advance(60000)
			assert.equal(1, #s:notified(m, "ON"), "ON once")
			assert.equal(1, s:fired(m, H.EVENT.powered_on), "Powered On")
			assert.equal(1, s:fired(m, H.EVENT.on_outside), "Turned On Outside Control4")
			assert.same({}, s:changes(m), "the driver selected nothing")
		end)

		case("an input picked with the remote: INPUT_CHANGED after a read shows it, nothing sent (EP R1)", function(s)
			s:installed()
			local m = s:mark("remote")
			s.pj:key("pick_hdmi3")
			local ok = s:wait(function() return #s:notified(m, "INPUT_CHANGED") > 0 end,
				config.POLL_ON_MS + H.WINDOW.input, 100)
			assert(ok, "no INPUT_CHANGED for the remote's input")
			s:advance(60000)
			local changed = s:notified(m, "INPUT_CHANGED")
			assert.equal(1, #changed, "INPUT_CHANGED once")
			assert.equal("1002", tostring(changed[1].args[3].INPUT))
			assert.equal(1, s:fired(m, H.EVENT.input_changed), "Input Changed")
			assert.same({}, s:changes(m), "the driver switched nothing")
		end)

		case("the same with no datagram (PJLink's remote IP elsewhere): the poll reads it", function(s)
			s:installed({ set = { ["settings.notify_ip"] = "" } })
			local m = s:mark("remote")
			s.pj:key("pick_hdmi3")
			local ok = s:wait(function() return #s:notified(m, "INPUT_CHANGED") > 0 end,
				config.POLL_ON_MS + H.WINDOW.input, 100)
			assert(ok, "no INPUT_CHANGED within a poll")
			assert.equal("1002", tostring(s:notified(m, "INPUT_CHANGED")[1].args[3].INPUT))
		end)

		case("Android's home in front: no INPUT_CHANGED, Current Input says Android home or app (EP T4)", function(s)
			s:installed()
			local m = s:mark("home")
			s.pj:key("home")
			s:advance(config.POLL_ON_MS + H.WINDOW.input)
			assert.same({}, s:notified(m, "INPUT_CHANGED"))
			assert.truthy(tostring(s:row("Current Input")):find("^Android home or app"), s:row("Current Input"))
			assert.equal("Android home or app", s:var("CURRENT_INPUT"))   -- §3.8 as corrected
			assert.same({}, s:changes(m))
		end)

		case("datagrams are hints: a spoofed input or power-up tells Control4 nothing a read does not show", function(s)
			s:installed()
			local m = s:mark("spoofed input")
			s:datagram("%2INPT=33\r")
			s:advance(60000)
			assert.same({}, s:notified(m, "INPUT_CHANGED"), "the read shows HDMI 1")
			s:standby_by_remote()
			local m2 = s:mark("spoofed power")
			s:datagram("%2LKUP=" .. H.MAC:upper() .. "\r")
			s:datagram("%2POWR=1\r")
			s:advance(60000)
			assert.same({}, s:notified(m2, "ON"), "nothing answers in standby")
			assert.equal("Off", s:row("Power State"))
			assert.same({}, s:changes(m))
		end)

		case("volume and mute commands send nothing and never notify MUTE_CHANGED or VOLUME_LEVEL_CHANGED", function(s)
			s:installed()
			local m = s:mark("volume")
			for _, cmd in ipairs({ "PULSE_VOL_UP", "PULSE_VOL_DOWN", "MUTE_TOGGLE", "MUTE_ON", "MUTE_OFF" }) do
				s:proxy(cmd)
				s:advance(1000)
			end
			s:proxy("SET_VOLUME_LEVEL", { LEVEL = "30" })
			s:advance(10000)
			assert.same({}, s:notified(m, "MUTE_CHANGED"))
			assert.same({}, s:notified(m, "VOLUME_LEVEL_CHANGED"))
			assert.same({}, s:changes(m))
			assert.equal(20, s.pj:get("volume"))
		end)
	end)
end)
