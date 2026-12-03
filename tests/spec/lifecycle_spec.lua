-- The driver over its life, end to end (docs/v1-design.md §1.3: AC1, AC6 and
-- AC8; §11.3's lifecycle_spec.lua; the cases of §7.2, EC L1-L18). AC1: every
-- Control4 command of §3.10 and of the proxy table (§4.16) ends in exactly one
-- outcome, never silence. AC6: nothing commands the projector unbidden: no
-- state-changing line at add, start-up, Director restart, controller boot,
-- update, address change, identity change and delete. AC8: an ON interrupted
-- by an update resumes until its deadline; after a Director start nothing is
-- sent and Control4 is told what a read shows. The real driver
-- (src/awol_projector/driver.lua in tests/helpers/fake_c4.lua) runs against
-- the Lua fake projector (tests/helpers/fake_projector.lua), in fake time.
--
-- Written from the contract, not from an implementation; every case waits,
-- pending with the reason, while a piece it needs is not in the tree, and
-- also checks the invariants every spec keeps (AC5, V5, V23, AC7; see the
-- harness). Placeholders only: projector 10.0.2.160 (moved 10.0.2.161),
-- controller 10.0.2.10, MACs 00:00:5e:00:53:01 and :02.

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

-- AC1's table ------------------------------------------------------------------

local function proxy(cmd, params)
	return function(s) s:proxy(cmd, params) end
end

local function command(name, params)
	return function(s) s:command(name, params) end
end

local function nothing_sent(s, m)
	assert.same({}, s:changes(m), "nothing may reach the projector")
end

local function key_once(name)
	return function(s, m)
		assert.equal(1, s:key_lines(m, name), "the key was sent once")
		assert.equal(1, s:key_presses(m, name), "the key was injected once")
	end
end

local function input_once(id)
	return function(s, m)
		assert.equal(1, s:input_lines(m, id), "the input was sent once")
		assert.equal(H.INPUT[id].source, s.pj:get("source"))
	end
end

local function blank_once(code, laser)
	return function(s, m)
		assert.equal(1, s:count(m, { kind = "rx", server = "pjlink", cmd = "AVMT " .. code }), "AVMT " .. code)
		assert.equal(laser, s.pj:get("laser"))
	end
end

-- §4.16 and §10.2's refusals (the two say the volume text two ways: "Not supported: the room's
-- receiver …" and "Not supported by the projector: …: the room's receiver …"; both fit).
local VOLUME = H.HHMM .. "Not supported.*: the room's receiver or soundbar controls volume$"
local CHOOSE = H.HHMM .. "Not supported.*: choose an input$"
local function unsupported(name)
	return H.HHMM .. "Not supported by the projector: " .. plain(name) .. "$"
end

local function key_text(name, outcome)
	return H.HHMM .. "Key " .. plain(H.KEY[name].label) .. ": " .. outcome .. "$"
end

-- The projector on (the driver settled on On), or in standby after its remote (Off).
local SETUP = {
	on = function(s) s:installed() end,
	off = function(s)
		s:installed()
		s:standby_by_remote()
	end,
	-- Added while the projector was in standby and the ARP table empty: no MAC learned (EC L11).
	no_mac = function(s)
		s:projector({ start = "standby" })
		s:start({ dit = "DIT_ADDING" })
		s:identify(H.HOST, nil)
		s:settle("Off", 120000)
	end,
	no_address = function(s)
		s:projector({ start = "standby" })
		s:start({ dit = "DIT_ADDING" })
		s:advance(10000)
	end,
}

-- { name, setup, send, what (Last Action's <what>), pattern of the whole text, window, check }
local AC1 = {
	-- §10.2 "on, already on": "On: already on (HDMI 1 confirmed)" when an input came with it; an ON
	-- with none names no input (texts.lua).
	{ "proxy ON while on (no wake, EC R10)", "on", proxy("ON"), "On", H.HHMM .. "On: already on$", "input",
		function(s, m)
			assert.same({}, s:stamped("SendWOL", m), "no Wake-on-LAN while on")
			nothing_sent(s, m)
		end },
	{ "proxy OFF", "on", proxy("OFF"), "Off", H.HHMM .. "Off: landed in %d+ s$", "off",
		function(s, m)
			assert.equal(1, s:off_lines(m), "the off was sent once")
			assert.equal(H.off_state(), s.pj:get("power"))
		end },
	{ "proxy SET_INPUT HDMI 2", "on", proxy("SET_INPUT", { INPUT = "1001" }), "HDMI 2",
		H.HHMM .. "HDMI 2: landed in [%d%.]+ s$", "input", input_once(1001) },
	{ "proxy SET_INPUT by HDMI 2's audio binding 3001 (§4.10)", "on", proxy("SET_INPUT", { INPUT = "3001" }), "HDMI 2",
		H.HHMM .. "HDMI 2: landed in [%d%.]+ s$", "input", input_once(1001) },
	{ "proxy SET_INPUT with its parameter in lower case (§4.16: case-tolerant)", "on",
		proxy("SET_INPUT", { input = "1001" }), "HDMI 2", H.HHMM .. "HDMI 2: landed in [%d%.]+ s$", "input",
		input_once(1001) },
	{ "proxy SET_INPUT of an input the projector lacks (EC R16)", "on", proxy("SET_INPUT", { INPUT = "1005" }),
		"Not switched", H.HHMM .. "Not switched: no input 1005 on this projector$", "now", nothing_sent },
}

for _, k in ipairs({ { "UP", "up" }, { "DOWN", "down" }, { "LEFT", "left" }, { "RIGHT", "right" }, { "ENTER", "ok" },
	{ "BACK", "back" }, { "CANCEL", "back" }, { "EXIT", "back" }, { "MENU", "menu" }, { "SETTINGS", "settings" },
	{ "HOME", "home" } }) do
	AC1[#AC1 + 1] = { "proxy " .. k[1], "on", proxy(k[1]), "Key " .. H.KEY[k[2]].label, key_text(k[2], "accepted"),
		"key", key_once(k[2]) }
end

AC1[#AC1 + 1] = { "proxy PASSTHROUGH of UP (§4.16)", "on", proxy("PASSTHROUGH", { PASSTHROUGH_COMMAND = "UP" }),
	"Key Up", key_text("up", "accepted"), "key", key_once("up") }
AC1[#AC1 + 1] = { "proxy PASSTHROUGH of GUIDE", "on", proxy("PASSTHROUGH", { PASSTHROUGH_COMMAND = "GUIDE" }),
	"Not supported", unsupported("GUIDE"), "now", nothing_sent }

for _, cmd in ipairs({ "PULSE_VOL_UP", "PULSE_VOL_DOWN", "START_VOL_UP", "START_VOL_DOWN", "STOP_VOL_UP",
	"STOP_VOL_DOWN", "MUTE_ON", "MUTE_OFF", "MUTE_TOGGLE" }) do
	AC1[#AC1 + 1] = { "proxy " .. cmd .. " (V15)", "on", proxy(cmd), "Not supported", VOLUME, "now", nothing_sent }
end
AC1[#AC1 + 1] = { "proxy SET_VOLUME_LEVEL (V15)", "on", proxy("SET_VOLUME_LEVEL", { LEVEL = "30" }), "Not supported",
	VOLUME, "now", nothing_sent }

for _, cmd in ipairs({ "PULSE_INPUT", "INPUT_TOGGLE", "TV_VIDEO", "SET_DEFAULT_INPUT" }) do
	AC1[#AC1 + 1] = { "proxy " .. cmd .. " (AV A14, A15)", "on", proxy(cmd), "Not supported", CHOOSE, "now",
		nothing_sent }
end

for _, cmd in ipairs({ "PULSE_CHANNEL_UP", "NUMBER_1", "PLAY", "INFO", "GUIDE", "RECALL", "PAGE_UP", "PIP",
	"CLOSED_CAPTION", "PULSE_ASPECT_RATIO", "EMIT_CODE", "A_COMMAND_NO_PROXY_SENDS" }) do
	AC1[#AC1 + 1] = { "proxy " .. cmd .. " (AV A9, A10, A17)", "on", proxy(cmd), "Not supported", unsupported(cmd),
		"now", nothing_sent }
end

AC1[#AC1 + 1] = { "programming Picture Blank On (§3.10, V13)", "on", command("Picture Blank", { State = "On" }),
	"Picture blank", H.HHMM .. "Picture blank On: landed %(the projector stores On%)$", "blank", blank_once("11", false) }
AC1[#AC1 + 1] = { "programming Picture Blank Off", "on", command("Picture Blank", { State = "Off" }),
	"Picture blank", H.HHMM .. "Picture blank Off: landed %(the projector stores Off%)$", "blank",
	blank_once("10", true) }
AC1[#AC1 + 1] = { "programming Picture Blank Toggle (reads the stored value first)", "on",
	command("Picture Blank", { State = "Toggle" }), "Picture blank",
	H.HHMM .. "Picture blank %a+: landed %(the projector stores %a+%)$", "blank",
	function(s, m)
		local sets = s:count(m, { kind = "rx", server = "pjlink", cmd = "AVMT 11" })
			+ s:count(m, { kind = "rx", server = "pjlink", cmd = "AVMT 10" })
		assert.equal(1, sets, "one AVMT set")
	end }

for _, key in ipairs({ "up", "down", "left", "right", "ok", "back", "menu", "settings", "home" }) do
	local label = H.KEY[key].label
	AC1[#AC1 + 1] = { "programming Send Key " .. label .. " (§3.10)", "on", command("Send Key", { Key = label }),
		"Key " .. label, key_text(key, "accepted"), "key", key_once(key) }
end

-- With the projector off, and before the driver knows enough to wake it.
AC1[#AC1 + 1] = { "proxy UP while off (EP P5, §10.2)", "off", proxy("UP"), "Key Up",
	key_text("up", "not sent %(the projector is off%)"), "now", nothing_sent }
AC1[#AC1 + 1] = { "programming Send Key OK while off", "off", command("Send Key", { Key = "OK" }), "Key OK",
	key_text("ok", "not sent %(the projector is off%)"), "now", nothing_sent }
AC1[#AC1 + 1] = { "programming Picture Blank On while off: one outcome, not landed", "off",
	command("Picture Blank", { State = "On" }), "Picture blank", H.HHMM .. "Picture blank On: ", "blank",
	function(s, m, text)
		assert.is_nil(text:find("landed", 1, true), text)
		nothing_sent(s, m)
	end }
AC1[#AC1 + 1] = { "proxy OFF while off (EC R9): one outcome, nothing sent", "off", proxy("OFF"), "Off",
	H.HHMM .. "Off", "off", nothing_sent }
AC1[#AC1 + 1] = { "proxy PULSE_VOL_UP while off", "off", proxy("PULSE_VOL_UP"), "Not supported", VOLUME, "now",
	nothing_sent }
AC1[#AC1 + 1] = { "proxy SET_INPUT 1005 while off", "off", proxy("SET_INPUT", { INPUT = "1005" }), "Not switched",
	H.HHMM .. "Not switched: no input 1005 on this projector$", "now", nothing_sent }
AC1[#AC1 + 1] = { "proxy ON with no MAC learned yet (EP P13)", "no_mac", proxy("ON"), "On",
	H.HHMM .. "On: not sent: the projector's MAC is not known yet$", "now", nothing_sent }
AC1[#AC1 + 1] = { "proxy ON with no address (EC N5)", "no_address", proxy("ON"), "On",
	H.HHMM .. "On: not sent: no address$", "now",
	function(s, m)
		nothing_sent(s, m)
		assert.same({}, s:stamped("SendWOL", m), "no Wake-on-LAN without an address")
	end }

describe("the driver over its life (docs/v1-design.md §1.3)", function()
	describe("AC1: one Control4 command, one outcome, within its window", function()
		for _, row in ipairs(AC1) do
			local name, setup, send, what, pattern, window, check = unpack(row)
			case(name, function(s)
				SETUP[setup](s)
				local m = s:mark("command")
				send(s)
				local text = s:wait_outcome(m, what, H.WINDOW[window])
				s:advance(H.SETTLE)
				assert.matches(pattern, text)
				local all = s:last_actions(m)
				assert.equal(1, #all, "one outcome, not: " .. table.concat(all, " | "))
				if check then check(s, m, text) end
			end)
		end

		-- §1.2 as corrected: a hold makes one key record when it ends, with its number of presses
		-- (§10.2 "key, held").
		case("a held key (START_UP … STOP_UP): one record at its end with its presses, none after", function(s)
			s:installed()
			local m = s:mark("hold")
			s:proxy("START_UP")
			s:advance(1500)
			s:proxy("STOP_UP")
			local released = s:mark("released")
			s:wait_outcome(m, "Key Up", H.WINDOW.key)
			s:advance(H.SETTLE)
			local all = s:last_actions(m)
			assert.equal(1, #all, "one record for the hold, not: " .. table.concat(all, " | "))
			local n = tonumber(all[1]:match(H.HHMM .. "Key Up held: (%d+) presses? accepted %(released%)$"))
			assert(n and n >= 1, "§10.2's held-key text: " .. all[1])
			assert.equal(n, s:key_presses(m, "up"), "the presses the record counts are the presses injected")
			assert.equal(n, s:key_lines(m, "up"), "and the presses sent")
			assert(s:key_lines(released, "up") <= 1, "pressed again after STOP_UP")
		end)

		for _, cmd in ipairs({ "GET_DEFAULT_INPUT", "DISCONNECT_OUTPUT" }) do
			case("proxy " .. cmd .. " sends nothing to the projector (AV A15, A16)", function(s)
				s:installed()
				local m = s:mark("command")
				s:proxy(cmd)
				s:advance(H.SETTLE)
				nothing_sent(s, m)
				assert.equal("on", s.pj:get("power"))
			end)
			-- §1.2 as corrected: an informational proxy command makes no outcome record (§4.16).
			case("proxy " .. cmd .. " is informational: it makes no outcome record (§1.2, §4.16)", function(s)
				s:installed()
				local m = s:mark("command")
				s:proxy(cmd)
				s:advance(H.SETTLE)
				assert.same({}, s:last_actions(m), "no record for an informational command")
			end)
		end
	end)

	describe("AC6: nothing commands the projector unbidden", function()
		case("the first add, no address yet: no contact at all (EC L1)", function(s)
			s:projector()
			s:start({ dit = "DIT_ADDING" })
			s:advance(600000)
			for _, r in ipairs(fake.net_record()) do
				assert(r.op ~= "tcp_connect" and r.op ~= "tcp_send" and r.op ~= "udp_send", "contact with no address: " .. r.op)
			end
			assert.equal("No address: identify the projector under Connections ▸ Network", s:row("Status"))
			assert.same({}, s:changes(nil))
		end)

		case("the address typed with the projector on: reads only, the MAC learned (EC N1, EP A8)", function(s)
			s:projector()
			s:start({ dit = "DIT_ADDING" })
			local m = s:mark("typed")
			s:identify(H.HOST, H.MAC)
			s:settle("On")
			s:advance(600000)
			assert.same({}, s:changes(m))
			assert.truthy(tostring(s:row("MAC Address")):find("^" .. plain(H.MAC) .. " %(learned"), s:row("MAC Address"))
		end)

		case("the address typed with the projector in standby: reads only, no wake", function(s)
			s:projector({ start = "standby" })
			s:start({ dit = "DIT_ADDING" })
			local m = s:mark("typed")
			s:identify(H.HOST, H.MAC)
			s:settle("Off")
			s:advance(600000)
			assert.same({}, s:changes(m))
			assert.equal("standby", s.pj:get("power"))
		end)

		case("a Director restart with the projector on: reads only, no event (EC L12)", function(s)
			s:installed()
			s:advance(60000)
			local m = s:mark("restart")
			s:restart("director", "DIT_STARTUP")
			s:settle("On")
			s:advance(300000)
			assert.same({}, s:changes(m))
			assert.equal(0, s:fired(m, H.EVENT.powered_on), "Powered On: awol.seen said on")
			assert.equal(0, s:fired(m, H.EVENT.on_outside))
		end)

		case("a Director restart with the projector in standby: reads only, no event", function(s)
			s:installed()
			s:standby_by_remote()
			s:advance(60000)
			local m = s:mark("restart")
			s:restart("director", "DIT_STARTUP")
			s:settle("Off")
			s:advance(300000)
			assert.same({}, s:changes(m))
			assert.equal(0, s:fired(m, H.EVENT.powered_off), "Powered Off: awol.seen said off")
			assert.equal("standby", s.pj:get("power"))
		end)

		case("a Director restart while the remote turned it off: reads only, one Powered Off (EC L12)", function(s)
			s:installed()
			s:advance(60000)
			local m = s:mark("restart")
			s:stop("director")
			s.pj:key("power")
			s.pj:advance(60000)
			s:start({ dit = "DIT_STARTUP", carry = s.carried })
			s:settle("Off")
			s:advance(120000)
			assert.same({}, s:changes(m))
			assert.equal(1, s:fired(m, H.EVENT.powered_off), "Powered Off")
			assert.equal(1, s:fired(m, H.EVENT.off_outside), "Turned Off Outside Control4")
		end)

		case("a power cut of the controller while the remote turned it on: reads only (EC L14, Q4)", function(s)
			s:installed()
			s:standby_by_remote()
			s:advance(60000)
			local m = s:mark("power cut")
			s:stop("power")
			s.pj:key("power")
			s.pj:advance(120000)
			s:start({ dit = "DIT_STARTUP", carry = s.carried })
			s:settle("On")
			s:advance(120000)
			assert.same({}, s:changes(m))
			assert.equal(1, s:fired(m, H.EVENT.powered_on), "Powered On")
			assert.equal(1, s:fired(m, H.EVENT.on_outside), "Turned On Outside Control4")
		end)

		case("a controller boot with the projector on: reads only (EC L13)", function(s)
			s:installed()
			s:advance(60000)
			local m = s:mark("boot")
			s:restart("power", "DIT_STARTUP", 60000)
			s:settle("On")
			s:advance(300000)
			assert.same({}, s:changes(m))
		end)

		case("an update with nothing pending: reads only, the old runtime closed its own sockets (EC L2, A73)", function(s)
			s:installed()
			s:advance(60000)
			local m = s:mark("update")
			local left = s:restart("update", "DIT_UPDATING")
			assert.same({}, left.conns, "connections the old runtime left open")
			assert.same({}, left.udp, "UDP ports the old runtime still held")
			s:settle("On")
			s:advance(300000)
			assert.same({}, s:changes(m))
			local said = false
			for _, text in ipairs(s:last_actions(m)) do
				said = said or text:find(H.HHMM .. "Updated to build %d+; projector on, HDMI 1$") ~= nil
			end
			assert(said, "no start text of §10.2: " .. table.concat(s:last_actions(m), " | "))
		end)

		case("an update with the projector in standby: reads only", function(s)
			s:installed()
			s:standby_by_remote()
			s:advance(60000)
			local m = s:mark("update")
			local left = s:restart("update", "DIT_UPDATING")
			assert.same({}, left.conns, "connections the old runtime left open")
			s:settle("Off")
			s:advance(300000)
			assert.same({}, s:changes(m))
			assert.equal("standby", s.pj:get("power"))
		end)

		case("the address changed to one where nothing answers: reads only, the old link closed (EC N3)", function(s)
			s:installed()
			local m = s:mark("moved")
			s:identify(H.MOVED, nil)
			s:arp(nil)   -- nothing at the new address, so no ARP entry either
			s:advance(1000)
			for i = 1, m.conns do
				local c = s.tap.list[i]
				assert(c.closed or c.ended, "connection " .. c.id .. " to " .. c.host .. ":" .. c.port .. " left open")
			end
			s:advance(300000)
			for i = m.conns + 1, #s.tap.list do
				assert.equal(H.MOVED, s.tap.list[i].host, "contact with the old address after the change")
			end
			assert.same({}, s:changes(m))
		end)

		case("the projector moved and the dealer typed its new address: reads only, nothing held (EP A1)", function(s)
			s:installed()
			local m = s:mark("moved")
			s.pj:event("address", { host = H.MOVED })
			s:identify(H.MOVED, H.MAC)
			s:advance(5000)
			s:settle("On")
			s:advance(300000)
			assert.same({}, s:changes(m))
			assert.equal("None", s:row("Attention"))
		end)

		case("the address cleared: nothing sent afterwards, the binding offline (EC N5)", function(s)
			s:installed()
			s:identify(nil, nil)
			local m = s:mark("cleared")
			s:advance(600000)
			local record = fake.net_record()
			for i = m.net + 1, #record do
				local op = record[i].op
				assert(op ~= "tcp_connect" and op ~= "tcp_send" and op ~= "udp_send", "sent with no address: " .. op)
			end
			assert.equal("No address: identify the projector under Connections ▸ Network", s:row("Status"))
			local status = s:stamped("SetBindingStatus", nil)
			assert.equal("offline", status[#status] and status[#status].args[2])
			assert.same({}, s:changes(m))
		end)

		case("another unit at the address: reads only, every state-changing command held (EP A2, A3)", function(s)
			s:installed()
			s.pj:event("mains_off")
			s:settle("Off", 300000)
			s.pj:event("replace_unit", { mac = H.OTHER_MAC, settings = "same" })
			s:arp(H.OTHER_MAC)
			s.pj:event("mains_on")
			s.pj:key("power")
			local m = s:mark("another unit")
			local ok = s:wait(function() return tostring(s:row("Attention")):find("53:02", 1, true) ~= nil end,
				300000, 250)
			assert(ok, "the other unit was never reported; Attention reads " .. tostring(s:row("Attention")))
			assert.truthy(tostring(s:row("Attention")):find(
				"Another device answers at 10.0.2.160 (MAC …:53:02, not …:53:01)", 1, true), s:row("Attention"))
			assert.equal("10.0.2.160 answers as another device: no command is sent (reads continue)", s:row("Status"))
			for _, send in ipairs({ proxy("OFF"), proxy("SET_INPUT", { INPUT = "1001" }), proxy("UP"),
				command("Picture Blank", { State = "On" }), proxy("ON") }) do
				send(s)
				s:advance(30000)
			end
			s:advance(60000)
			assert.same({}, s:changes(m))
			assert(s:fired(m, H.EVENT.needs_attention) >= 1, "Needs Attention")
		end)

		case("delete: no command, the driver closes its own sockets and listener (EC L7, A73)", function(s)
			s:installed()
			s:advance(60000)
			local m = s:mark("delete")
			local left = s:stop("delete")
			assert.same({}, left.conns, "connections left open by the deleted driver")
			assert.same({}, left.udp, "UDP ports still held by the deleted driver")
			local conns = #s.tap.list
			s.pj:advance(600000)
			assert.equal(conns, #s.tap.list, "a contact after the delete")
			assert.same({}, s:changes(m))
		end)

		case("a project restored with an empty store: reads only, the MAC back from the MAC Address row (EC L15)",
			function(s)
				s:installed()
				s:standby_by_remote()
				s:advance(60000)
				local m = s:mark("restore")
				s:restart("director", "DIT_STARTUP", 0, function(carry)
					carry.persist, carry.mac = {}, nil
				end)
				s:settle("Off")
				s:advance(config.STARTUP_REPLAY_MS + 30000)
				assert.same({}, s:changes(m))
				local press = s:mark("press")
				s:proxy("ON")
				s:proxy("SET_INPUT", { INPUT = "1001" })
				local text = s:wait_outcome(press, "On", H.WINDOW.on)
				s:advance(H.SETTLE)
				s:expect_power_on(press, 1001, text)
			end)

		case("property changes command nothing (Debug Mode, MAC Address Override, PJLink Password)", function(s)
			s:installed()
			local m = s:mark("properties")
			s:set_property("Debug Mode", "On")
			s:advance(30000)
			s:set_property("MAC Address Override", H.MAC)
			s:advance(30000)
			s:set_property("PJLink Password", "TEST-PASSWORD-NOT-REAL")
			s:advance(60000)
			s:set_property("PJLink Password", "")
			s:advance(60000)
			s:set_property("Debug Mode", "Off")
			s:advance(60000)
			assert.same({}, s:changes(m))
		end)

		case("Test Connection and Find Projector only read (§3.6)", function(s)
			s:installed()
			local m = s:mark("actions")
			s:action("TestConnection")
			s:advance(30000)
			s:action("FindProjector")
			s:advance(30000)
			assert.same({}, s:changes(m))
			local tested, found = false, false
			for _, text in ipairs(s:last_actions(m)) do
				tested = tested or text:find("Test Connection: PJLink answers", 1, true) ~= nil
				found = found or text:find("Find Projector: 1 answer", 1, true) ~= nil
			end
			assert(tested and found, "the actions' texts of §10.2: " .. table.concat(s:last_actions(m), " | "))
			assert.truthy(tostring(s:row("Found Projectors")):find("10.0.2.160 00:00:5e:00:53:01 (this projector)", 1,
				true), s:row("Found Projectors"))
		end)
	end)

	describe("AC8: an update resumes an ON until its deadline; a Director start sends nothing", function()
		local lost = 2 * config.WOL_BURST * #config.WOL_PORTS   -- the first bursts' packets, lost

		local function waking(s)
			s:installed()
			s:standby_by_remote()
			s:advance(60000)
			s.pj:fault("wol_ignore", { count = lost })
			local m = s:mark("press")
			s:proxy("ON")
			s:proxy("SET_INPUT", { INPUT = "1001" })
			s:advance(config.WOL_BURST_GAP_MS * (config.WOL_BURST - 1) + 200)
			assert.equal("standby", s.pj:get("power"), "set-up: the first burst was meant to be lost")
			return m
		end

		case("an update while waking: the ON resumes, the projector boots once, the input is read back", function(s)
			local m = waking(s)
			local left = s:restart("update", "DIT_UPDATING")
			assert.same({}, left.conns, "connections the old runtime left open")
			local text = s:wait_outcome(m, "On", H.WINDOW.on)
			s:advance(H.SETTLE)
			s:expect_power_on(m, 1001, text)
		end)

		case("an update while the projector boots: one boot, the input read back once", function(s)
			s:installed()
			s:standby_by_remote()
			s:advance(60000)
			local m = s:mark("press")
			s:proxy("ON")
			s:proxy("SET_INPUT", { INPUT = "1001" })
			local ok = s:wait(function() return s:row("Power State") == "Starting" end, H.WINDOW.on, 50)
			assert(ok, "set-up: Power State never read Starting")
			s:restart("update", "DIT_UPDATING")
			local text = s:wait_outcome(m, "On", H.WINDOW.on)
			s:advance(H.SETTLE)
			s:expect_power_on(m, 1001, text)
		end)

		case("a resumed ON ends at its first deadline, not one counted from the update", function(s)
			s:installed()
			s:standby_by_remote()
			s:advance(60000)
			s.pj:set("switches.wol.from_standby", false)   -- Wake-on-LAN cannot undo this standby
			local m = s:mark("press")
			s:proxy("ON")
			s:advance(60000)
			s:restart("update", "DIT_UPDATING")
			s:wait_outcome(m, "On", H.WINDOW.on)
			s:advance(H.SETTLE)
			local deadline = m.t + config.WAKE_WINDOW_MS
			for _, w in ipairs(s:stamped("SendWOL", m)) do
				assert(w.t <= deadline + config.WOL_REPEAT_MS, "a magic packet " .. (w.t - deadline) .. " ms after the deadline")
			end
			assert.equal(1, s:fired(m, H.EVENT.on_failed), "Power On Failed")
			assert.matches(H.HHMM .. "On: failed: no answer %d+ s after Wake%-on%-LAN", s:outcomes(m, "On")[1])
			assert.equal("standby", s.pj:get("power"))
		end)

		case("an update whose new runtime starts after the deadline: nothing sent", function(s)
			waking(s)
			local m = s:mark("update")
			s:restart("update", "DIT_UPDATING", H.WINDOW.on + 10000)
			s:advance(H.WINDOW.on)
			assert.same({}, s:changes(m))
			assert.equal("standby", s.pj:get("power"))
			assert.equal(0, s:fired(m, H.EVENT.powered_on))
		end)

		-- The coordinator's decision for v1: only an ON (with its input) is resumed after an update; a
		-- lone SET_INPUT that an update interrupts is not, and the new runtime only reads and reports.
		case("a lone SET_INPUT interrupted by an update is not resumed: nothing sent for it, the read reported",
			function(s)
				s:installed()
				local m = s:mark("press")
				s:proxy("SET_INPUT", { INPUT = "1001" })
				local ok = s:wait(function() return s:input_lines(m, 1001) > 0 end, H.WINDOW.input, 20)
				assert(ok, "set-up: the input was never sent")
				local restarted = s:mark("update")
				s:restart("update", "DIT_UPDATING")
				s:settle("On")
				s:advance(H.WINDOW.input + H.SETTLE)
				assert.same({}, s:changes(restarted), "sent for the interrupted input after the update")
				assert.equal(1, s:input_lines(m, 1001), "the one line before the update")
				assert.equal("hdmi2", s.pj:get("source"), "the projector took the line before the update")
				local changed = s:notified(restarted, "INPUT_CHANGED")
				assert.equal(1, #changed, "the new runtime reports the input it reads, once")
				assert.equal("1001", tostring(changed[1].args[3].INPUT))
				assert.truthy(tostring(s:row("Current Input")):find("^HDMI 2"), s:row("Current Input"))
				assert.equal("HDMI 2", s:var("CURRENT_INPUT"))
				local said = false
				for _, text in ipairs(s:last_actions(restarted)) do
					said = said or text:find(H.HHMM .. "Updated to build %d+; projector on, HDMI 2$") ~= nil
				end
				assert(said, "the start record of §10.2: " .. table.concat(s:last_actions(restarted), " | "))
			end)

		case("a Director start while waking drops the ON: nothing sent, Last Action says so, OFF after a read",
			function(s)
				waking(s)
				local m = s:mark("restart")
				s:restart("director", "DIT_STARTUP")
				s:advance(H.WINDOW.on)
				assert.same({}, s:changes(m))
				assert.equal("standby", s.pj:get("power"))
				local dropped = false
				for _, text in ipairs(s:last_actions(m)) do
					dropped = dropped or text:find(H.HHMM .. ".*On") ~= nil
				end
				assert(dropped, "no Last Action for the dropped ON: " .. table.concat(s:last_actions(m), " | "))
				assert.equal(1, #s:notified(m, "OFF"), "OFF once, after the read")
				assert.same({}, s:notified(m, "ON"))
				assert.equal(0, s:fired(m, H.EVENT.powered_on))
			end)

		case("after a Director start with the projector on: nothing sent, ON and INPUT_CHANGED once", function(s)
			s:installed()
			s:advance(60000)
			local m = s:mark("restart")
			s:restart("director", "DIT_STARTUP")
			s:settle("On")
			s:advance(120000)
			assert.same({}, s:changes(m))
			assert.equal(1, #s:notified(m, "ON"), "ON once")
			local changed = s:notified(m, "INPUT_CHANGED")
			assert.equal(1, #changed, "INPUT_CHANGED once")
			assert.equal("1000", tostring(changed[1].args[3].INPUT))
			assert.same({}, s:notified(m, "OFF"))
		end)

		case("after a Director start with the projector in standby: nothing sent, OFF once", function(s)
			s:installed()
			s:standby_by_remote()
			s:advance(60000)
			local m = s:mark("restart")
			s:restart("director", "DIT_STARTUP")
			s:settle("Off")
			s:advance(120000)
			assert.same({}, s:changes(m))
			assert.equal(1, #s:notified(m, "OFF"), "OFF once")
			assert.same({}, s:notified(m, "ON"))
		end)

		local guard = not config.GUARD_STARTUP_ON and "config.GUARD_STARTUP_ON true (V31)" or nil

		case("V31: an ON in the first STARTUP_REPLAY_MS after a Director start does not wake it", function(s)
			s:installed()
			s:standby_by_remote()
			s:advance(60000)
			local m = s:mark("restart")
			s:restart("director", "DIT_STARTUP")
			s:settle("Off")
			assert(s:now() - m.t < config.STARTUP_REPLAY_MS, "set-up: the read took longer than the guard")
			s:proxy("ON")
			local text = s:wait_outcome(m, "On", H.WINDOW.input)
			s:advance(config.STARTUP_REPLAY_MS + H.SETTLE)
			assert.matches(H.HHMM .. "On at Director start: not acted on %(a restart must not switch the projector on%)$",
				text)
			assert.same({}, s:changes(m))
			assert.equal("standby", s.pj:get("power"))
		end, guard)

		case("V31: an OFF in that window is obeyed", function(s)
			s:installed()
			s:advance(60000)
			local restarted = s:mark("restart")
			s:restart("director", "DIT_STARTUP")
			s:settle("On")
			assert(s:now() - restarted.t < config.STARTUP_REPLAY_MS, "set-up: the read took longer than the guard")
			local m = s:mark("press")
			s:proxy("OFF")
			local text = s:wait_outcome(m, "Off", H.WINDOW.off)
			s:advance(H.SETTLE)
			s:expect_power_off(m, text)
		end, guard)

		case("V31: an ON once STARTUP_REPLAY_MS has passed wakes it and lands", function(s)
			s:installed()
			s:standby_by_remote()
			s:advance(60000)
			local restarted = s:mark("restart")
			s:restart("director", "DIT_STARTUP")
			s:wait(function() return s:now() - restarted.t > config.STARTUP_REPLAY_MS + 1000 end, H.WINDOW.on, 500)
			local m = s:mark("press")
			s:proxy("ON")
			s:proxy("SET_INPUT", { INPUT = "1001" })
			local text = s:wait_outcome(m, "On", H.WINDOW.on)
			s:advance(H.SETTLE)
			s:expect_power_on(m, 1001, text)
		end, guard)
	end)
end)
