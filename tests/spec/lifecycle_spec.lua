-- The driver over its life, end to end (docs/v1-design.md §1.3: AC1, AC6 and
-- AC8; §11.3's lifecycle_spec.lua; the cases of §7.2, EC L1-L18). AC1: every
-- Control4 command of §3.10 and of the proxy table (§4.16) ends in exactly one
-- outcome, never silence. AC6: nothing commands the projector unbidden: no
-- state-changing line at add, start-up, Director restart, controller boot,
-- update, address change, identity change and delete. AC8: an ON interrupted
-- by an update resumes until its deadline; after a Director start nothing is
-- sent and Control4 is told what a read shows. The real driver
-- (src/awol_ltv3500/driver.lua in tests/helpers/fake_c4.lua) runs against
-- the Lua fake projector (tests/helpers/fake_projector.lua), in fake time.
--
-- Written from the contract, not from an implementation; every case waits,
-- pending with the reason, while a piece it needs is not in the tree, and
-- also checks the invariants every spec keeps (AC5, V5, V23, AC7; see the
-- harness). Amended 2026-12-03 (§12.2, row P18): AC1's table once more with the
-- audio frame declared, CT1 to CT17 of docs/address-follow-design.md §4.3, AFA1
-- and AFA3, at the end of the file (the section headed "P18's cases"). What
-- ships dormant is switched on only inside the case that tests it
-- (Session:configure). A case that meets a defect of the driver is written as
-- pending with the defect named; P18_PENDING=1 in the environment runs its body,
-- which fails until the defect is fixed.
-- Amended 2026-12-06 (#77, docs/follow-enable-design.md §8 row P3): beta 6 ships
-- ADDRESS_ADOPT and ADDRESS_FOLLOW on and MEASURED_OS = { "3.4.3" } (§4.2 row 1).
-- The cases still set what they test (H.ARMED: row 1, on a version of four
-- numbers); a case that means a controller the checks did not measure pins
-- MEASURED_OS = {} (H.UNMEASURED: AC6's first add, CT1's empty table, CT3's
-- search, CT15) instead of leaning on the fake runtime's default version; CT15
-- also checks the version strings (3.4.3.12345 matches; 3.4.30 with a fourth
-- number, written with table.concat as an OS version, does not).
-- Placeholders only: projector 10.0.2.160 (moved 10.0.2.161), controller
-- 10.0.2.10, MACs 00:00:5e:00:53:01 and :02.

-- ======================================================================= harness
-- The helper layer, kept identical in tests/spec/complaint_spec.lua and
-- tests/spec/lifecycle_spec.lua (tests/helpers/ belongs to others; both specs
-- are agent P18's, and the block between its two marker lines is spliced into
-- each from one source, never edited in one alone). It hides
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

H.DRIVER = "awol_ltv3500"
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
-- A landed Off's Last Action: "hh:mm Off: landed in 20 s", with ", OK pressed" after it when the standby was
-- acknowledged and the dialog confirmed (the settling contract of 2026-12-03; beta 4's short form, §12 H4).
H.OFF_LANDED = H.HHMM .. "Off: landed in %d+ s"
H.OFF_LANDED_OK = H.OFF_LANDED .. ", OK pressed$"
function H.off_landed(text)
	return type(text) == "string" and (text:match(H.OFF_LANDED .. "$") ~= nil or text:match(H.OFF_LANDED_OK) ~= nil)
end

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

-- V52: the three more frames of the audio frame (config.AUDIO_FRAME, dormant by default): a volume step up and
-- down and the mute key. Whole frames only while a spec has switched the audio frame on.
H.AUDIO_FRAMES = { vol_up = "k01sP201\r", vol_down = "k01sP200\r", mute_key = "k01sU009\r" }

H.FRAME_OF = {}
for id, bytes in pairs(H.FRAMES) do H.FRAME_OF[bytes] = id end
for id, bytes in pairs(H.AUDIO_FRAMES) do H.FRAME_OF[bytes] = id end

-- §5.2 (and V23): the only PJLink lines v1 builds, without their CR.
H.LINES = { "^%%1POWR %?$", "^%%1INPT 3[1-4]$", "^%%1INPT %?$", "^%%1AVMT 1[01]$", "^%%1AVMT %?$",
	"^%%2RCNC [0-8]$", "^%%1NAME %?$", "^%%1INF1 %?$", "^%%1INF2 %?$", "^%%1INFO %?$", "^%%1CLSS %?$",
	"^%%2SVER %?$" }
if config.POWER_OFF_PATH == "shutdown" then H.LINES[#H.LINES + 1] = "^%%1POWR 0$" end
-- V23 amended (V37): the discrete mute, `AVMT 21` and `20`, only while the audio frame is on.
H.AUDIO_LINES = { "^%%1AVMT 2[01]$" }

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

-- The fake's default timing of a boot from standby, from its own fixture (the Lua fake does not expose it).
local json = require("dkjson")
function H.fixture_resume()
	local file = assert(io.open("tests/fixtures/fake_projector.json", "rb"))
	local doc = assert(json.decode(file:read("*a")))
	file:close()
	return doc.profiles.ltv3500pro.timing.resume
end

-- What the specs need, by file and owner (§4.1, §12).
H.PIECES = {
	{ "src/common/tcp_tx.lua", "agent A" }, { "src/common/md5.lua", "agent A" },
	{ "src/awol_ltv3500/projector/pjlink.lua", "agent B" }, { "src/awol_ltv3500/projector/k01.lua", "agent B" },
	{ "src/awol_ltv3500/projector/transport.lua", "agent C" },
	{ "src/awol_ltv3500/projector/queue.lua", "agent C" },
	{ "src/awol_ltv3500/projector/power.lua", "agent D" }, { "src/awol_ltv3500/projector/wol.lua", "agent D" },
	{ "src/awol_ltv3500/projector/inputs.lua", "agent E" }, { "src/awol_ltv3500/projector/keys.lua", "agent E" },
	{ "src/awol_ltv3500/projector/picture.lua", "agent E" },
	{ "src/awol_ltv3500/projector/identity.lua", "agent F" },
	{ "src/awol_ltv3500/projector/listener.lua", "agent F" },
	{ "src/awol_ltv3500/projector/store.lua", "agent F" },
	{ "src/awol_ltv3500/projector/texts.lua", "agent G" }, { "src/awol_ltv3500/projector/surface.lua", "agent G" },
	{ "src/awol_ltv3500/projector/proxy.lua", "agent G" }, { "src/awol_ltv3500/projector/actions.lua", "agent G" },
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
	local lua = read_file("src/awol_ltv3500/driver.lua") or ""
	if not lua:find("projector%.%a") then   -- the scaffold requires no module of projector/
		out[#out + 1] = "driver.lua wired to the modules (§4.18, the coordinator)"
	end
	local xml = (read_file("src/awol_ltv3500/driver.xml") or ""):gsub("<!%-%-.-%-%->", "")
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
	-- the controller's ARP table learns what the projector's network card answers at an address (the fake
	-- runtime asks its transport; with c4.arp_mode = "tracks" GetDeviceMAC then follows the bound address)
	function t:arp(address) return s.pj:arp(address) end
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
	"SetBindingStatus", "CreateServer", "DestroyServer", "SetBindingAddress", "PersistSetValue", "NetConnect",
	"SendToDevice" }

-- One spec's world: a fake projector, the driver's runtimes on it one after another, the fake
-- clock (os.time and os.date follow it: the contract's epoch() is os.time(), §4.1).
function H.session()
	local s = setmetatable({ stamps = {}, instances = 0, starts = {}, lines = {}, surfaces = {}, cfg = {},
		switches = {}, presses = {}, timings = {} }, Session)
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

-- Setup that lasts the session (every start of it): what ships dormant is switched on here and only here, and so
-- are the address flags that beta 6 ships on (H.ARMED, H.UNMEASURED), so no case leans on config.lua's values.
-- opts.config overrides projector.config on the tables each runtime loads (AUDIO_FRAME, ADDRESS_ADOPT,
-- ADDRESS_FOLLOW, MEASURED_OS, TVAPP_EVIDENCE, REVERT_MS ...), opts.c4 sets switches of the fake runtime
-- (arp_mode, binding_write, binding_write_callback ...), opts.os the controller's software version. Call it
-- before the first start, or give the same opts to start().
function Session:configure(opts)
	opts = opts or {}
	for k, v in pairs(opts.config or {}) do self.cfg[k] = v end
	for k, v in pairs(opts.c4 or {}) do self.switches[k] = v end
	if opts.os then self.os = opts.os end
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
	-- (every start loads the tables afresh, so the session's setup is applied to each runtime)
	self:configure(opts)
	local frame = require("projector.config")
	for k, v in pairs(self.cfg) do frame[k] = copy(v) end
	for k, v in pairs(self.switches) do c4[k] = v end
	if self.os then c4.os_version = self.os end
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
	-- Beta 4 (H4): the Power-On Timing row keeps only the stages that fit by rank; every stage reached, with its time,
	-- is in texts.timing_log of the same arguments. Each row the driver builds is kept with that full text.
	local tm = package.loaded["projector.texts"]
	if type(tm) ~= "table" or type(tm.timing_row) ~= "function" or tm.watched_by == self then return end
	local row_of, full_of = tm.timing_row, tm.timing_log
	tm.watched_by = self
	tm.timing_row = function(list, kind, at, info)
		local text = row_of(list, kind, at, info)
		s.timings[#s.timings + 1] = { t = s.c4 and s.c4.now_ms, row = text,
			full = type(full_of) == "function" and full_of(list, kind, at, info) or nil }
		return text
	end
end

-- The full texts (texts.timing_log) of the Power-On Timing rows built since m, in order.
function Session:timing_logs(m)
	local out = {}
	for _, e in ipairs(self.timings) do
		if not m or (e.t and e.t >= m.t) then out[#out + 1] = e end
	end
	return out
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
	if cmd == "ON" then   -- PTA2's pairing needs the delay in force when an ON was received (read once, at receipt)
		self.presses[#self.presses + 1] = { t = self.c4.now_ms, inst = self.instances,
			delay = tonumber(self.env.Properties["Power On Delay (s)"]) or 0 }
	end
	return self:call("ReceivedFromProxy", H.PROXY, cmd, params or {})
end

-- The last Control4 ON has ended (failed, cancelled): a proxy ON told after this is no hold's release (a late
-- adoption, an outside boot), so PTA2's pairing does not wait for the delay behind it.
function Session:press_over()
	local last = self.presses[#self.presses]
	if last then last.over = true end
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

-- When Last Action was last written with a text containing `part` (the fake time of the UpdateProperty), or nil.
function Session:wrote_last_action(part, m)
	local found
	for _, st in ipairs(self:stamped("UpdateProperty", m)) do
		if st.args[1] == "Last Action" and tostring(st.args[2]):find(part, 1, true) then found = found or st.t end
	end
	return found
end

-- The latest outcome record since m whose Last Action text is `text` (beta 4's short texts leave out what the
-- record still holds: its result, reason and detail), or nil.
function Session:record_of(text, m)
	local found
	for _, r in ipairs(self:records(m)) do
		if r.text == text then found = r end
	end
	return found
end

-- The Last Action texts of the outcome records since m, in order (§10.2).
function Session:last_actions(m)
	local out = {}
	for _, r in ipairs(self:records(m)) do out[#out + 1] = tostring(r.text) end
	return out
end

-- The outcomes since m that report `what` ("On", "Off", "HDMI 2", "Key Up", ...): §10.2's
-- "hh:mm <what>: ..." (and "hh:mm <what> <...>" for "HDMI 2 sent: ..." and the like, "hh:mm <what>, <...>" for beta
-- 4's "On, HDMI 2: PJLink in use").
function Session:outcomes(m, what)
	local out = {}
	for _, text in ipairs(self:last_actions(m)) do
		if what == nil or text:find(H.HHMM .. plain(what) .. "[:, ]") then out[#out + 1] = text end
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
	local shift = self.pj:now_ms() - self.pj:t_ms()   -- the fake's log time on the runtime's clock
	for _, e in ipairs(self:log(m)) do
		if e.kind == "exec" and (e.channel == "pjlink" or e.channel == "k01" or e.channel == "wol") then
			out[#out + 1] = { kind = "exec", action = e.action, text = "executed " .. tostring(e.action), t = e.t_ms + shift }
		elseif e.kind == "rx" and e.server == "pjlink" and not line_of(e):find("%?$") then
			out[#out + 1] = { kind = "line", line = line_of(e), text = "PJLink line " .. line_of(e), t = e.t_ms + shift }
		elseif e.kind == "rx" and e.server == "k01" then
			out[#out + 1] = { kind = "chunk", frame = H.FRAME_OF[unescape(e.bytes)], text = "4660 chunk " .. tostring(e.bytes),
				t = e.t_ms + shift }
		elseif e.kind == "wol" then
			out[#out + 1] = { kind = "wol", text = "magic packet (" .. tostring(e.verdict) .. ")", t = e.t_ms + shift }
		end
	end
	for _, st in ipairs(self:stamped("SendWOL", m)) do
		out[#out + 1] = { kind = "sendwol", text = "C4:SendWOL(" .. tostring(st.args[1]) .. ")", t = st.t }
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
-- The standby's confirming OK (power_confirm.lua, the settling contract of 2026-12-03): the one 4660 enter key, and
-- whatever the projector executes for it (it confirms the power-off dialog).
function H.allow.off(ch)
	return (ch.kind == "chunk" and (ch.frame == "power_off" or ch.frame == "key_enter"))
		or (ch.kind == "line" and ch.line == "%1POWR 0")
		or (ch.kind == "exec" and (ch.action == "power:standby_key" or ch.action == "power:shutdown"
			or ch.action == "key:enter" or tostring(ch.action):find("^power:") ~= nil))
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
		if unescape(e.bytes) == (H.FRAMES[id] or H.AUDIO_FRAMES[id]) then n = n + 1 end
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

-- The driver's PJLink exchanges since m that sent a line, in the order made: { at, line, reply, digest, c }:
-- the line without its CR (and without the digest when it carried one), the first reply line after the
-- greeting (nil when none came), and whether a digest preceded the line (PJLink authentication, V22).
function Session:pjlink_lines(m)
	local out = {}
	for i = (m and m.conns or 0) + 1, #self.tap.list do
		local c = self.tap.list[i]
		if c.port == 4352 and c.sent[1] then
			local data, reply = c.sent[1].data, nil
			for _, ev in ipairs(c.events) do
				if ev.kind == "data" and not ev.data:find("^PJLINK") then reply = reply or (ev.data:gsub("[\r\n]+$", "")) end
			end
			local digest = not data:find("^%%")
			out[#out + 1] = { at = c.at, line = (data:gsub("^%x+", ""):gsub("[\r\n]+$", "")), reply = reply, digest = digest,
				c = c }
		end
	end
	return out
end

-- When a connection ended: the driver's own close, the projector's end, else its last event.
local function conn_end(c)
	if c.closed then return c.closed end
	if c.ended then return c.ended end
	local last = c.at
	for _, ev in ipairs(c.events) do
		if ev.t > last then last = ev.t end
	end
	return last
end
H.conn_end = conn_end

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

-- The address feature switched on as beta 6 ships it (docs/follow-enable-design.md §4.2 row 1: ADDRESS_ADOPT and
-- ADDRESS_FOLLOW true, MEASURED_OS { "3.4.3" }) on a controller whose software K3b measured (AF24), its version in
-- the four numbers Director gives (3.4.3.<build>), the controller's ARP table following the bound address (K3b's good
-- answer). Set here rather than read from config.lua, so a case holds whichever row of §4.2 Round 1 ends in.
H.ARMED = { config = { ADDRESS_ADOPT = true, ADDRESS_FOLLOW = true, MEASURED_OS = { "3.4.3" } },
	c4 = { arp_mode = "tracks" }, os = "3.4.3.12345" }

-- A controller the checks did not measure (AF24, CT15), whatever version the fake runtime gives (3.4.2.746094 unless
-- a case sets one): searches, reads and offers, never an automatic write. A case that means this pins it, rather
-- than leaning on the fake runtime's default version.
H.UNMEASURED = { config = { MEASURED_OS = {} } }

function Session:installed_armed(opts)
	self:configure(H.ARMED)
	self:installed(opts)
end

-- The Network page's writes by the driver since m: { binding, address } in order (the fake runtime's record).
function Session:writes(m)
	local out = {}
	for _, st in ipairs(self:stamped("SetBindingAddress", m)) do
		out[#out + 1] = { binding = st.args[1], address = st.args[2], t = st.t }
	end
	return out
end

-- The projector's own address changes (the fake's `address` event, PW13): with `down_s` it is a network-up
-- from the new address and the unit's %2LKUP follows it, with notify = false the move is silent.
function Session:move(host, args)
	local a = { host = host }
	for k, v in pairs(args or {}) do a[k] = v end
	self.pj:event("address", a)
end

-- The projector put in standby with its own remote (EP P2), and the driver settled on Off.
function Session:standby_by_remote()
	self.pj:key("power")
	self:settle("Off", 300000)
end

-- Checks ---------------------------------------------------------------------------

-- §5.5: one wake sequence, the stored MAC in every packet, no packet once the projector
-- answered.
function Session:expect_one_burst(m, answered_at)
	local wols = self:stamped("SendWOL", m)
	assert(#wols > 0, "no Wake-on-LAN was sent")
	-- (answered_at: the bound address first answered then; a projector that moved answers the finder's reads at its
	-- new address before it answers the old one, so a follow's case names the write of the page)
	local alive = answered_at or self:first_alive(m.t)
	for _, w in ipairs(wols) do
		assert.equal(mac_key(H.MAC), mac_key(w.args[1]), "a magic packet for another MAC")
		assert(alive == nil or w.t <= alive, "a magic packet at +" .. (w.t - m.t) .. " ms, after the projector "
			.. "answered at +" .. tostring(alive and alive - m.t) .. " ms: a second burst")
	end
	assert.equal(1, self:count(m, { kind = "exec", action = "power:resume" }), "one boot")
end

-- AC2's power-on: landed with the input confirmed by read-back, everything once.
function Session:expect_power_on(m, id, text, opts)
	local row = H.INPUT[id]
	local delay = opts and opts.delay or 0
	-- PTA1: with a delay the record says when Control4 was told (texts_timing.told_after: ", told +N s" in the line
	-- when it fits, detail.report_s always); the input confirmed by read-back is the record's input_result (beta 4)
	local told = text:match(", told %+(%d+) s$")
	if told then assert.equal(delay, tonumber(told), "the delay the line names") end
	assert.matches(H.HHMM .. "On: landed in %d+ s, " .. plain(row.name) .. "$", (text:gsub(", told %+%d+ s$", "")))
	local rec = self:record_of(text, m)
	assert(rec, "no record for " .. text)
	assert.equal("on", rec.cmd)
	assert.equal("landed", rec.result)
	assert.equal("landed", (rec.detail or {}).input_result, "the input confirmed by read-back")
	if delay > 0 then
		assert.equal(delay, (rec.detail or {}).report_s, "Control4 told after the delay")
	else
		assert(((rec.detail or {}).report_s or 0) <= 0, "no delay named")
	end
	for _, r in ipairs(self:records(m)) do
		assert(not (r.result == "failed" or r.result == "refused"), "a failure was reported along the way: "
			.. tostring(r.text))
	end
	assert.equal("on", self.pj:get("power"))
	assert.equal(row.source, self.pj:get("source"))
	assert.equal("livetv", self.pj:get("foreground"))
	self:expect_one_burst(m, opts and opts.answered_at)
	-- one line, or (opts.max_sets) the repeats a lost set earned (PTA4: after a disagreeing read, each a gap apart)
	assert(self:input_lines(m, id) <= (opts and opts.max_sets or 1),
		"the input was sent " .. self:input_lines(m, id) .. " times")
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

-- Whether the standby is followed by the OK of the projector's power-off dialog (the settling contract).
local function confirms_off()
	return config.OFF_CONFIRM_OK and config.POWER_OFF_PATH ~= "shutdown"
end

-- opts.no_ok: the standby was not acknowledged in time (a late or lost k01y), so no OK may follow it (the
-- contract presses OK only after an acknowledged Power_Off) and the countdown turns the unit off by itself.
function Session:expect_power_off(m, text, opts)
	local confirmed = confirms_off() and not (opts and opts.no_ok)
	local ok = confirmed and ", OK pressed" or ""
	assert.matches(H.HHMM .. "Off: landed in %d+ s" .. ok .. "$", text)
	assert.equal(1, #self:last_actions(m), "one outcome: " .. table.concat(self:last_actions(m), " | "))
	assert.equal(1, self:off_lines(m), "the off was sent once")
	assert.equal(1, self:off_runs(m), "the projector turned off once")
	if config.POWER_OFF_PATH == "shutdown" then
		assert.equal(1, self:count(m, { kind = "rx", server = "pjlink", cmd = "POWR 0" }), "the PJLink shutdown")
	else
		assert.equal(1, self:frames(m, "power_off"), "the 4660 standby")
	end
	-- the OK: one enter key after an ERR3 read, nothing else of PJLink's but reads (no RCNC), the standby never doubled
	assert.equal(confirmed and 1 or 0, self:frames(m, "key_enter"), "the OK of the power-off dialog, once or not at all")
	assert.equal(0, self:count(m, { kind = "rx", server = "pjlink", cmd = "RCNC 4" }), "never the OK on PJLink")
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
	assert.matches(H.HHMM .. "Key " .. plain(k.label) .. ": sent$", text)
	local rec = self:record_of(text, m)
	assert(rec and rec.result == "accepted", "the key's record is accepted")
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
	local whole, audio = {}, self.cfg.AUDIO_FRAME == true
	for _, bytes in pairs(H.FRAMES) do whole[bytes] = true end
	if audio then
		for _, bytes in pairs(H.AUDIO_FRAMES) do whole[bytes] = true end
	end
	local patterns = {}
	for _, pattern in ipairs(H.LINES) do patterns[#patterns + 1] = pattern end
	if audio then
		for _, pattern in ipairs(H.AUDIO_LINES) do patterns[#patterns + 1] = pattern end
	end
	local lines_per_conn = {}
	for _, e in ipairs(self:log(nil, { kind = "rx" })) do
		if e.server == "k01" then
			if e.verdict == "unmatched" then bad("AC5: an unmatched 4660 chunk " .. tostring(e.bytes)) end
			if not whole[unescape(e.bytes)] then bad("AC5/V23: a 4660 chunk that is no v1 frame: " .. tostring(e.bytes)) end
		elseif e.server == "pjlink" then
			lines_per_conn[e.conn] = (lines_per_conn[e.conn] or 0) + 1
			if e.verdict == "discarded" then bad("V5: bytes after the line on PJLink " .. tostring(e.conn)) end
			local ok = false
			for _, pattern in ipairs(patterns) do ok = ok or line_of(e):find(pattern) ~= nil end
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
	-- AC1, §4.15: the command records of one runtime are numbered without a gap (address records are not
	-- among them: they have a ring of their own)
	for i, entry in ipairs(self.surfaces) do
		local last
		for _, r in ipairs(entry.sf:history()) do
			if last and r.seq ~= last + 1 then
				bad("AC1: the records of runtime " .. i .. " jump from " .. last .. " to " .. tostring(r.seq))
			end
			last = r.seq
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
	-- ARA2: the discrete mute the driver last wrote before t and the stored code the projector last answered to a
	-- read after it (only the reply to `AVMT ?` is a value: `AVMT=<code>`)
	local function mute_evidence(a, b)
		local written, read
		for _, c in ipairs(self.tap.list) do
			if c.port == 4352 and c.at >= a and c.at <= b then
				local line = c.sent[1] and c.sent[1].data:gsub("^<digest %a+>", "") or ""
				local code = line:match("^%%1AVMT (%d%d)")
				local value
				for _, ev in ipairs(c.events) do
					if ev.kind == "data" then value = value or ev.data:match("AVMT=(%d%d)") end
				end
				if code and (written == nil or c.at >= written.at) then written = { at = c.at, code = code } end
				if line:find("^%%1AVMT %?") and value and (read == nil or c.at >= read.at) then
					read = { at = c.at, code = value }
				end
			end
		end
		return written, read
	end
	local function held_press(t, inst)   -- the Control4 ON of this runtime whose wake the proxy ON of t waited behind
		local found
		for _, p in ipairs(self.presses) do
			if p.inst == inst and not p.over and p.t <= t and (found == nil or p.t >= found.t) then found = p end
		end
		if found and found.delay > 0 then
			for _, w in ipairs(self:stamped("SendWOL")) do
				if w.t >= found.t and w.t <= t then return found end
			end
		end
		return nil
	end
	local last_power = {}
	for _, st in ipairs(self:notified(nil)) do
		local cmd, params, t = st.args[2], st.args[3] or {}, st.t
		local since = start_of[st.inst] or self.t0
		if cmd == "VOLUME_LEVEL_CHANGED" then
			problems[#problems + 1] = "AC7: VOLUME_LEVEL_CHANGED was sent (never: no channel reads a level, V15)"
		elseif cmd == "MUTE_CHANGED" and self.cfg.AUDIO_FRAME ~= true then
			problems[#problems + 1] = "AC7: MUTE_CHANGED was sent with the audio frame off (v1 sends none, V15)"
		elseif cmd == "MUTE_CHANGED" then
			-- ARA2: only after a discrete mute written and read back equal, for the state written
			local written, read = mute_evidence(since, t)
			local code = params.MUTE == true and "21" or "20"
			if not (written and read and written.code == code and read.code == code and read.at >= written.at) then
				problems[#problems + 1] = "ARA2: MUTE_CHANGED " .. tostring(params.MUTE) .. " at +" .. (t - self.t0)
					.. " ms with no discrete mute written and read back equal before it"
			end
		elseif cmd == "ON" or cmd == "OFF" then
			local prev = last_power[st.inst]
			if prev and prev.cmd == cmd then
				problems[#problems + 1] = "§6.5: proxy " .. cmd .. " twice in a row (at +" .. (t - self.t0) .. " ms)"
			end
			if cmd == "ON" and not alive_in(prev and prev.t or since, t) then
				problems[#problems + 1] = "AC7: proxy ON at +" .. (t - self.t0) .. " ms with no answer from the projector"
			elseif cmd == "ON" and held_press(t, st.inst) then
				-- PTA2: an ON sent after a hold pairs with evidence at least the delay earlier, a contact within
				-- FRESH_READ_MS before it, and no confirmed silence between
				local press = held_press(t, st.inst)
				local first = self:first_alive(press.t)
				if not (first and t - first >= press.delay * 1000) then
					problems[#problems + 1] = "PTA2: proxy ON at +" .. (t - self.t0) .. " ms, " .. (t - (first or t))
						.. " ms after the first contact: the delay was " .. press.delay .. " s"
				end
				if not alive_in(t - config.FRESH_READ_MS, t) then
					problems[#problems + 1] = "PTA2: proxy ON at +" .. (t - self.t0) .. " ms with no contact in the "
						.. config.FRESH_READ_MS .. " ms before it"
				end
				if confirmed_silence(t) then
					problems[#problems + 1] = "PTA2: proxy ON at +" .. (t - self.t0) .. " ms after confirmed silence"
				end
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
			-- TR4 (PTA2): the proxy has been told ON, in this runtime, before any INPUT_CHANGED of the boot.
			if not (last_power[st.inst] and last_power[st.inst].cmd == "ON") then
				problems[#problems + 1] = "TR4: INPUT_CHANGED " .. tostring(params.INPUT) .. " at +" .. (t - self.t0)
					.. " ms with no ON told before it"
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

-- §4.16 and §10.2's refusals, as G3 and H4 shortened them (docs/projector-driver-design.md §11, §12): the volume
-- refusal names the receiver in one short phrase (texts.REASONS.volume); the manual's table says the rest.
local VOLUME = H.HHMM .. "Unsupported: volume: receiver's$"
local CHOOSE = H.HHMM .. "Unsupported: choose an input$"
-- G3 and H4: a command's name is shown as a name (texts_reasons.name, 16 lower-case letters wide), so a long one in
-- capitals is cut ("A_COMMAND_N…"); `shown` is the name as the line shows it when it is cut, and the record keeps it
-- whole (unsupported_record).
local function unsupported(name, shown)
	return H.HHMM .. "Unsupported: " .. plain(shown or name) .. "$"
end

-- The record behind the line names the command whole, whatever the line shows (§4.15), and nothing was sent.
local function unsupported_record(name)
	return function(s, m)
		nothing_sent(s, m)
		local records = s:records(m)
		assert.equal(1, #records, "one record")
		assert.equal("unsupported", records[1].cmd)
		assert.equal(name, records[1].what, "the record names the command whole")
	end
end

local function key_text(name, outcome)
	return H.HHMM .. "Key " .. plain(H.KEY[name].label) .. ": " .. outcome .. "$"
end

-- H4: a refusal reads as its reason's phrase alone ("On: no address"), so the record says it was refused, with which
-- reason, and that nothing reached the projector.
local function refused(reason)
	return function(s, m)
		nothing_sent(s, m)
		local records = s:records(m)
		assert.equal(1, #records, "one record")
		assert.equal("refused", records[1].result, records[1].text)
		if reason then assert.equal(reason, records[1].reason, records[1].text) end
	end
end

-- H4 (docs/projector-driver-design.md §12): the MAC Address row is "<mac> <source> <date>", where a learned MAC's
-- source is the controller's ARP, the projector's own report or its 4660 answer.
local LEARNED = { ARP = true, reported = true, ["4660"] = true }
local function learned_mac(s, mac)
	local source = tostring(s:row("MAC Address")):match("^" .. plain(mac) .. " (%w+) %d%d%d%d%-%d%d%-%d%d$")
	assert(LEARNED[source], "the MAC Address row names no learned " .. mac .. ": " .. tostring(s:row("MAC Address")))
end

-- H4: Status of a device with no address names only the action ("10.0.2.160: Use This Address"); why the one eligible
-- projector was not taken by itself is texts.status_log's, of the table rows.status built. This keeps the last table
-- the current runtime's surface wrote, so a case can read that line.
local function watch_status(s)
	local sf = s.surfaces[#s.surfaces].sf
	local write = sf.status
	sf.status = function(self, st)
		s.last_status = st
		return write(self, st)
	end
end

local function status_log(s)
	return package.loaded["projector.texts"].status_log(s.last_status)
end

-- The Projector Address row of an address changed on the Network page and not followed: H4's "<ip> (not followed)",
-- which projector/address.lua writes (texts_spec's pending row check): the address is the dealer's, nothing moves it.
local function pending_row(s, address, msg)
	local row = tostring(s:row("Projector Address"))
	assert(row == address .. " (not followed)",
		(msg and (msg .. "; ") or "") .. "Projector Address reads " .. row)
end

-- The address records (the ring of surface:address_history, §10.6) of the current runtime with `what`.
local function address_records(s, what)
	local out = {}
	for _, r in ipairs(s.surfaces[#s.surfaces].sf:address_history()) do
		if r.what == what then out[#out + 1] = r end
	end
	return out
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
	-- §10.2 "on, already on" (H4): "On: already on, HDMI 1" when an input came with it; an ON
	-- with none names no input (texts.lua).
	{ "proxy ON while on (no wake, EC R10)", "on", proxy("ON"), "On", H.HHMM .. "On: already on$", "input",
		function(s, m)
			assert.same({}, s:stamped("SendWOL", m), "no Wake-on-LAN while on")
			nothing_sent(s, m)
		end },
	{ "proxy OFF", "on", proxy("OFF"), "Off", H.OFF_LANDED .. ".-$", "off",
		function(s, m)
			assert.equal(1, s:off_lines(m), "the off was sent once")
			assert.equal(H.off_state(), s.pj:get("power"))
		end },
	{ "proxy SET_INPUT HDMI 2", "on", proxy("SET_INPUT", { INPUT = "1001" }), "HDMI 2",
		H.HHMM .. "HDMI 2: landed in [%d%.]+ s$", "input", input_once(1001) },
	{ "proxy SET_INPUT by HDMI 2's old audio id 3001, kept as its alias (§4.10, #68)", "on",
		proxy("SET_INPUT", { INPUT = "3001" }), "HDMI 2", H.HHMM .. "HDMI 2: landed in [%d%.]+ s$", "input",
		input_once(1001) },
	{ "proxy SET_INPUT with its parameter in lower case (§4.16: case-tolerant)", "on",
		proxy("SET_INPUT", { input = "1001" }), "HDMI 2", H.HHMM .. "HDMI 2: landed in [%d%.]+ s$", "input",
		input_once(1001) },
	{ "proxy SET_INPUT of an input the projector lacks (EC R16)", "on", proxy("SET_INPUT", { INPUT = "1005" }),
		"Input 1005", H.HHMM .. "Input 1005: no such input$", "now", refused("no_input") },
}

for _, k in ipairs({ { "UP", "up" }, { "DOWN", "down" }, { "LEFT", "left" }, { "RIGHT", "right" }, { "ENTER", "ok" },
	{ "BACK", "back" }, { "CANCEL", "back" }, { "EXIT", "back" }, { "MENU", "menu" }, { "SETTINGS", "settings" },
	{ "HOME", "home" } }) do
	AC1[#AC1 + 1] = { "proxy " .. k[1], "on", proxy(k[1]), "Key " .. H.KEY[k[2]].label, key_text(k[2], "sent"),
		"key", key_once(k[2]) }
end

AC1[#AC1 + 1] = { "proxy PASSTHROUGH of UP (§4.16)", "on", proxy("PASSTHROUGH", { PASSTHROUGH_COMMAND = "UP" }),
	"Key Up", key_text("up", "sent"), "key", key_once("up") }
AC1[#AC1 + 1] = { "proxy PASSTHROUGH of GUIDE", "on", proxy("PASSTHROUGH", { PASSTHROUGH_COMMAND = "GUIDE" }),
	"Unsupported", unsupported("GUIDE"), "now", nothing_sent }

for _, cmd in ipairs({ "PULSE_VOL_UP", "PULSE_VOL_DOWN", "START_VOL_UP", "START_VOL_DOWN", "STOP_VOL_UP",
	"STOP_VOL_DOWN", "MUTE_ON", "MUTE_OFF", "MUTE_TOGGLE" }) do
	AC1[#AC1 + 1] = { "proxy " .. cmd .. " (V15)", "on", proxy(cmd), "Unsupported", VOLUME, "now", nothing_sent }
end
AC1[#AC1 + 1] = { "proxy SET_VOLUME_LEVEL (V15)", "on", proxy("SET_VOLUME_LEVEL", { LEVEL = "30" }), "Unsupported",
	VOLUME, "now", nothing_sent }

for _, cmd in ipairs({ "PULSE_INPUT", "INPUT_TOGGLE", "TV_VIDEO" }) do
	AC1[#AC1 + 1] = { "proxy " .. cmd .. " (AV A14, A15)", "on", proxy(cmd), "Unsupported", CHOOSE, "now",
		nothing_sent }
end
-- A SET_DEFAULT_INPUT that names an input; one naming none (Composer's page load) makes no record (beta 2's E2, below).
AC1[#AC1 + 1] = { "proxy SET_DEFAULT_INPUT of HDMI 2 (AV A15)", "on",
	proxy("SET_DEFAULT_INPUT", { BINDING_ID = "1001" }), "Unsupported", CHOOSE, "now", nothing_sent }

-- { command, its name as the line shows it when that is cut }
for _, row in ipairs({ { "PULSE_CHANNEL_UP", "PULSE_CHANN…" }, { "NUMBER_1" }, { "PLAY" }, { "INFO" }, { "GUIDE" },
	{ "RECALL" }, { "PAGE_UP" }, { "PIP" }, { "CLOSED_CAPTION", "CLOSED_CAPTI…" },
	{ "PULSE_ASPECT_RATIO", "PULSE_ASPECT…" }, { "EMIT_CODE" }, { "A_COMMAND_NO_PROXY_SENDS", "A_COMMAND_N…" } }) do
	local cmd = row[1]
	AC1[#AC1 + 1] = { "proxy " .. cmd .. " (AV A9, A10, A17)", "on", proxy(cmd), "Unsupported",
		unsupported(cmd, row[2]), "now", unsupported_record(cmd) }
end

-- H4: "Blank On: landed, stores On"; a Toggle is named as asked, and the state it set is the one the projector stores.
AC1[#AC1 + 1] = { "programming Picture Blank On (§3.10, V13)", "on", command("Picture Blank", { State = "On" }),
	"Blank", H.HHMM .. "Blank On: landed, stores On$", "blank", blank_once("11", false) }
AC1[#AC1 + 1] = { "programming Picture Blank Off", "on", command("Picture Blank", { State = "Off" }),
	"Blank", H.HHMM .. "Blank Off: landed, stores Off$", "blank",
	blank_once("10", true) }
AC1[#AC1 + 1] = { "programming Picture Blank Toggle (reads the stored value first)", "on",
	command("Picture Blank", { State = "Toggle" }), "Blank",
	H.HHMM .. "Blank Toggle: landed, stores %a+$", "blank",
	function(s, m, text)
		local sets = s:count(m, { kind = "rx", server = "pjlink", cmd = "AVMT 11" })
			+ s:count(m, { kind = "rx", server = "pjlink", cmd = "AVMT 10" })
		assert.equal(1, sets, "one AVMT set")
		-- the state the Toggle set: the line's stored value, the record's what (§4.12) and the laser agree
		local stored = text:match("stores (%a+)$")
		assert.truthy(stored == "On" or stored == "Off", text)
		assert.equal(stored, s:records(m)[1].what, "the record names the state the Toggle set")
		assert.equal(stored == "Off", s.pj:get("laser"), "the laser follows the stored value " .. tostring(stored))
	end }

for _, key in ipairs({ "up", "down", "left", "right", "ok", "back", "menu", "settings", "home" }) do
	local label = H.KEY[key].label
	AC1[#AC1 + 1] = { "programming Send Key " .. label .. " (§3.10)", "on", command("Send Key", { Key = label }),
		"Key " .. label, key_text(key, "sent"), "key", key_once(key) }
end

-- With the projector off, and before the driver knows enough to wake it.
AC1[#AC1 + 1] = { "proxy UP while off (EP P5, §10.2)", "off", proxy("UP"), "Key Up",
	key_text("up", "projector is off"), "now", refused("projector_off") }
AC1[#AC1 + 1] = { "programming Send Key OK while off", "off", command("Send Key", { Key = "OK" }), "Key OK",
	key_text("ok", "projector is off"), "now", refused("projector_off") }
AC1[#AC1 + 1] = { "programming Picture Blank On while off: one outcome, not landed", "off",
	command("Picture Blank", { State = "On" }), "Blank", H.HHMM .. "Blank On: ", "blank",
	function(s, m, text)
		assert.is_nil(text:find("landed", 1, true), text)
		nothing_sent(s, m)
	end }
AC1[#AC1 + 1] = { "proxy OFF while off (EC R9): one outcome, nothing sent", "off", proxy("OFF"), "Off",
	H.HHMM .. "Off", "off", nothing_sent }
AC1[#AC1 + 1] = { "proxy PULSE_VOL_UP while off", "off", proxy("PULSE_VOL_UP"), "Unsupported", VOLUME, "now",
	nothing_sent }
AC1[#AC1 + 1] = { "proxy SET_INPUT 1005 while off", "off", proxy("SET_INPUT", { INPUT = "1005" }), "Input 1005",
	H.HHMM .. "Input 1005: no such input$", "now", refused("no_input") }
AC1[#AC1 + 1] = { "proxy ON with no MAC learned yet (EP P13)", "no_mac", proxy("ON"), "On",
	H.HHMM .. "On: MAC not known yet$", "now", refused() }
AC1[#AC1 + 1] = { "proxy ON with no address (EC N5)", "no_address", proxy("ON"), "On",
	H.HHMM .. "On: no address$", "now",
	function(s, m)
		refused()(s, m)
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

		-- §1.2 as corrected, and 2.0 (docs/projector-driver-design.md L5, departure D5): on the projector proxy a
		-- d-pad hold is one press, so it makes one key record, and its STOP_UP is only logged. (A repeating hold
		-- and its "Key Up held" record are the tv proxy's: keys_spec and proxy_spec.)
		case("a d-pad hold on the projector proxy (START_UP … STOP_UP): one record, one press, none after", function(s)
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
			assert.truthy(all[1]:match(H.HHMM .. "Key Up: sent$"), "a single press's text: " .. all[1])
			assert.equal(1, s:key_presses(m, "up"), "one press injected")
			assert.equal(1, s:key_lines(m, "up"), "and one sent")
			assert.equal(0, s:key_lines(released, "up"), "pressed again after STOP_UP")
		end)

		-- Beta 2's E2 (docs/projector-driver-design.md section 10, #48.1): Composer sends SET_DEFAULT_INPUT naming
		-- binding 0 each time a device's page loads; it is logged only, so Last Action keeps the real last action.
		case("proxy SET_DEFAULT_INPUT naming binding 0 (Composer's page load) leaves Last Action alone (E2)", function(s)
			s:installed()
			local m = s:mark("command")
			s:proxy("SET_DEFAULT_INPUT", { BINDING_ID = "0" })
			s:advance(H.SETTLE)
			nothing_sent(s, m)
			assert.same({}, s:last_actions(m), "no record for Composer's page load")
			assert.equal("on", s.pj:get("power"))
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
		-- Amended 2026-12-03 (EC section 14, L1; V46): a device with no address that has never held one searches (the
		-- ladder's broadcast, one `%2SRCH`) and reads what answers, with the three standard queries and no digest
		-- (AFA4); it sends no Wake-on-LAN and no other line to the projector, whatever the flags say, and changes
		-- nothing on it (checked below by what the fake executed).
		local function standard_read(line)
			return tostring(line):match("^%%[12](%u%u%u[%u%d]) %?\r?$") ~= nil
				and (line:find("CLSS", 1, true) or line:find("SVER", 1, true) or line:find("INF2", 1, true)) ~= nil
		end
		local function searched_and_read(records)
			for _, r in ipairs(records) do
				if r.op == "udp_send" then
					assert.equal("%2SRCH\r", r.args[3], "only the search goes out by UDP: " .. tostring(r.args[3]))
				elseif r.op == "tcp_send" then
					assert.truthy(standard_read(r.args[2]), "only the standard reads go out by TCP: " .. tostring(r.args[2]))
				end
			end
		end

		-- Amended 2026-12-06 (#77): pinned to a controller the checks did not measure (H.UNMEASURED), where beta 6
		-- still offers on the first add; the measured controller's adoption is the next case.
		case("the first add, no address yet: it searches and reads, and offers what answered (EC L1)", function(s)
			s:projector()
			s:configure(H.UNMEASURED)
			s:start({ dit = "DIT_ADDING" })
			watch_status(s)
			s:advance(600000)
			searched_and_read(fake.net_record())
			-- the one projector that answered is offered, not picked: AF24 holds the adoption on a controller the checks
			-- did not measure (beta 5: ADDRESS_ADOPT was off until K3 had run). H4: Status offers the click, the status
			-- log says why; the model it answered as is on Found Projectors (an eligible entry shows its model, and its
			-- MAC's last two octets when the whole MAC and the model do not fit)
			assert.equal(H.HOST .. ": Use This Address", s:row("Status"))
			assert.truthy(status_log(s):find("not taken by itself: not on this OS", 1, true), status_log(s))
			assert.equal(H.HOST .. " …:53:01 LTV-3500Pro", s:row("Found Projectors"))
			assert.same({}, s:changes(nil))
		end)

		-- Beta 6 (#77, docs/follow-enable-design.md §4.2 row 1 and §7 A72): with the flags as it ships them, on the
		-- controller K3b measured, the first add of the project's only device adopts the one projector that answered
		-- (AF5). Start-up still sends the projector nothing but the search and the three reads before its one write of
		-- the Network page, and nothing that changes it at all.
		case("the first add on a measured controller: it adopts what answered, with one write and nothing commanded (A72)",
			function(s)
				s:projector()
				s:configure(H.ARMED)
				s:start({ dit = "DIT_ADDING" })
				local wrote = s:wait(function() return #s:writes(nil) > 0 end, 600000, 50)
				assert(wrote, "never adopted; Status reads " .. tostring(s:row("Status")))
				searched_and_read(fake.net_record())
				s:advance(600000)
				assert.equal(1, #s:writes(nil), "one write of the Network page")
				assert.equal(H.HOST, s.c4.network[H.NET].address)
				assert.same({}, s:stamped("SendWOL", nil), "no Wake-on-LAN")
				assert.same({}, s.c4.calls_to("NetConnect"), "AF-D1: no NetConnect after the write")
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
			learned_mac(s, H.MAC)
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
				said = said or text:find(H.HHMM .. "Build %d+; on, HDMI 1$") ~= nil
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
			assert.equal("No address: Connections ▸ Network", s:row("Status"))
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
			-- H4: Attention names the address (the way back is the manual's); the stored MAC and the one that answers
			-- are on the MAC Address row, the stored one first
			local ok = s:wait(function()
				return tostring(s:row("Attention")):find("Other unit at 10.0.2.160", 1, true) ~= nil
			end, 300000, 250)
			assert(ok, "the other unit was never reported; Attention reads " .. tostring(s:row("Attention")))
			assert.truthy(tostring(s:row("MAC Address")):find("^…:53:01 vs "), s:row("MAC Address"))
			assert.truthy(tostring(s:row("MAC Address")):find("…:53:02", 1, true), s:row("MAC Address"))
			assert.equal("Another device at 10.0.2.160", s:row("Status"))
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

		case("property changes command nothing (Debug Mode, MAC Override, PJLink Password)", function(s)
			s:installed()
			local m = s:mark("properties")
			s:set_property("Debug Mode", "On")
			s:advance(30000)
			s:set_property("MAC Override", H.MAC)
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
				-- H4: "Test: all ok, PJLink 0.2 s" (every check fine: PJLink, 4660 and the MAC)
				tested = tested or text:find(H.HHMM .. "Test: all ok, PJLink [%d%.]+ s$") ~= nil
				found = found or text:find(H.HHMM .. "Find: 1 answer") ~= nil
			end
			assert(tested and found, "the actions' texts of §10.2: " .. table.concat(s:last_actions(m), " | "))
			assert.equal("10.0.2.160 00:00:5e:00:53:01 this", s:row("Found Projectors"))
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
			assert.matches(H.HHMM .. "On: no answer %d+ s after WOL$", s:outcomes(m, "On")[1])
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
					said = said or text:find(H.HHMM .. "Build %d+; on, HDMI 2$") ~= nil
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
			-- G3: the why is the manual's; the record keeps it (the startup guard)
			assert.matches(H.HHMM .. "On: no On at a restart$", text)
			local reason
			for _, r in ipairs(s:records(m)) do
				if r.text == text then reason = r.reason end
			end
			assert.equal("startup_guard", reason, "the record of the ON names the startup guard")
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

-- ================================================================== P18's cases of 2026-12-03
-- The amendments over the driver's life (docs/v1-design.md §12.2, row P18): AC1's table once more with the audio
-- frame declared (V52), CT1 to CT17 of docs/address-follow-design.md §4.3, AFA1 and AFA3. What ships dormant is
-- switched on only inside the case that tests it (Session:configure; each runtime loads config.lua afresh), and the
-- address flags beta 6 ships on are set by each case too (H.ARMED, H.UNMEASURED; #77).

local AUDIO = { config = { AUDIO_FRAME = true } }
local EMPTY_TABLE = { ["Follow Address"] = "", ["Power On Delay (s)"] = "", ["Input Delay (s)"] = "" }

describe("P18: AC1 with the audio frame declared (V52): one record per command, never silence", function()
	-- With AUDIO_FRAME true: the proxy's audio commands go to volume.lua and the routes of config.lua. A volume
	-- run writes its one record when it ends (VOL_BURST_MS after its last step; a ramp at its cap).
	local WINDOW = {
		volume = H.WINDOW.key + config.VOL_BURST_MS + 2000,
		ramp = H.WINDOW.key + config.VOL_HOLD_MAX_MS + config.VOL_BURST_MS + 5000,
		mute = H.WINDOW.blank,
		now = 2000,
	}
	-- H4's short texts (texts_audio.lua): "Vol up: 7 steps accepted", "Mute on: stored, sound not read"; a refusal
	-- while off reads as its phrase, and the record says it was refused (refused below)
	local STEPS_ONLY = H.HHMM .. "Unsupported: only volume steps$"
	local STORED = ": stored, sound not read$"
	local NOT_SENT = " projector is off$"
	local OFF = refused("projector_off")

	local function volume_frames(n, id)
		return function(s, m)
			assert.equal(n, s:frames(m, id), n .. " frame(s) of " .. id)
		end
	end

	local OUT = { OUTPUT = 4000 }
	-- { name, setup, command, parameters, what, pattern, window, check }
	local ROWS = {
		{ "PULSE_VOL_UP", "on", "PULSE_VOL_UP", OUT, "Vol", H.HHMM .. "Vol up: 1 step accepted$", "volume",
			volume_frames(1, "vol_up") },
		{ "PULSE_VOL_DOWN", "on", "PULSE_VOL_DOWN", OUT, "Vol", H.HHMM .. "Vol down: 1 step accepted$", "volume",
			volume_frames(1, "vol_down") },
		{ "START_VOL_UP (a ramp nobody ends: its bounds)", "on", "START_VOL_UP", OUT, "Vol",
			H.HHMM .. "Vol up: %d+ steps accepted$", "ramp", nil },
		{ "START_VOL_DOWN", "on", "START_VOL_DOWN", OUT, "Vol", H.HHMM .. "Vol down: %d+ steps accepted$", "ramp",
			nil },
		{ "SET_VOL_UP", "on", "SET_VOL_UP", OUT, "Vol", H.HHMM .. "Vol up: %d+ steps accepted$", "ramp", nil },
		{ "MUTE_ON", "on", "MUTE_ON", OUT, "Mute", H.HHMM .. "Mute on" .. STORED, "mute",
			function(s, m) assert.equal(1, s:count(m, { kind = "rx", server = "pjlink", cmd = "AVMT 21" })) end },
		{ "MUTE_OFF", "on", "MUTE_OFF", OUT, "Mute", H.HHMM .. "Mute off" .. STORED, "mute",
			function(s, m) assert.equal(1, s:count(m, { kind = "rx", server = "pjlink", cmd = "AVMT 20" })) end },
		{ "MUTE_TOGGLE", "on", "MUTE_TOGGLE", OUT, "Mute", H.HHMM .. "Mute toggle: sent, unconfirmed$", "mute",
			volume_frames(1, "mute_key") },
		{ "SET_VOLUME_LEVEL (V15: no level exists)", "on", "SET_VOLUME_LEVEL", { LEVEL = "30", OUTPUT = 4000 },
			"Unsupported", STEPS_ONLY, "now", nil },
		{ "BASS_UP (tone: no tone exists)", "on", "BASS_UP", OUT, "Unsupported", STEPS_ONLY, "now", nil },
		-- refused while the projector is off, with one record each and nothing sent
		{ "PULSE_VOL_UP while off", "off", "PULSE_VOL_UP", OUT, "Vol", H.HHMM .. "Vol up:" .. NOT_SENT, "now", OFF },
		{ "START_VOL_UP while off", "off", "START_VOL_UP", OUT, "Vol", H.HHMM .. "Vol up:" .. NOT_SENT, "now", OFF },
		{ "MUTE_ON while off", "off", "MUTE_ON", OUT, "Mute", H.HHMM .. "Mute on:" .. NOT_SENT, "now", OFF },
		{ "MUTE_TOGGLE while off", "off", "MUTE_TOGGLE", OUT, "Mute", H.HHMM .. "Mute toggle:" .. NOT_SENT, "now", OFF },
		{ "SET_VOLUME_LEVEL while off", "off", "SET_VOLUME_LEVEL", { LEVEL = "30" }, "Unsupported", STEPS_ONLY, "now",
			nil },
	}

	for _, row in ipairs(ROWS) do
		local name, setup, cmd, params, what, pattern, window, check = unpack(row)
		case("proxy " .. name, function(s)
			s:configure(AUDIO)
			SETUP[setup](s)
			local m = s:mark("command")
			s:proxy(cmd, copy(params))
			local text = s:wait_outcome(m, what, WINDOW[window])
			s:advance(H.SETTLE)
			assert.matches(pattern, text)
			local all = s:last_actions(m)
			assert.equal(1, #all, "one outcome, not: " .. table.concat(all, " | "))
			if setup == "off" or window == "now" then
				assert.same({}, s:changes(m), "nothing may reach the projector")
			end
			if check then check(s, m, text) end
		end)
	end

	for _, cmd in ipairs({ "STOP_VOL_UP", "STOP_VOL_DOWN" }) do
		case("proxy " .. cmd .. " with no ramp running is informational: no record, nothing sent (§1.2)", function(s)
			s:configure(AUDIO)
			SETUP.on(s)
			local m = s:mark("command")
			s:proxy(cmd, copy(OUT))
			s:advance(H.SETTLE)
			assert.same({}, s:last_actions(m), "no record for an informational command")
			assert.same({}, s:changes(m))
		end)
	end

	case("a ramp ended by its STOP_VOL_* and an OFF during one are each one record; the numbers have no gap", function(s)
		s:configure(AUDIO)
		SETUP.on(s)
		local m = s:mark("ramp")
		s:proxy("START_VOL_UP", copy(OUT))
		s:advance(600)
		s:proxy("STOP_VOL_UP", copy(OUT))
		s:advance(H.SETTLE)
		s:proxy("START_VOL_DOWN", copy(OUT))
		s:advance(400)
		s:proxy("OFF")
		s:wait_outcome(m, "Off", H.WINDOW.off)
		s:advance(H.SETTLE)
		local all = s:last_actions(m)
		assert.equal(3, #all, table.concat(all, " | "))
		local seqs = {}
		for _, r in ipairs(s:records(m)) do seqs[#seqs + 1] = r.seq end
		assert.equal(seqs[1] + 1, seqs[2])
		assert.equal(seqs[2] + 1, seqs[3])
	end)

	-- ARA2's other half, on the AC1 table: under AUDIO_FRAME false the volume and mute refusals pass (the first
	-- table of this file) and MUTE_CHANGED is a violation the helper reports.
	case("with the audio frame NOT declared every audio command is refused with the receiver's text, once", function(s)
		SETUP.on(s)
		local m = s:mark("refusals")
		for _, cmd in ipairs({ "PULSE_VOL_UP", "START_VOL_UP", "MUTE_ON", "MUTE_TOGGLE", "SET_VOLUME_LEVEL" }) do
			s:proxy(cmd, copy(OUT))
			s:advance(1000)
		end
		local all = s:last_actions(m)
		assert.equal(5, #all, table.concat(all, " | "))
		for _, text in ipairs(all) do assert.matches(VOLUME, text) end
		assert.same({}, s:changes(m))
		assert.same({}, s:notified(m, "MUTE_CHANGED"))
	end)
end)

describe("P18: CT1 to CT17, Control4's side of the address (address-follow-design.md §4.3)", function()
	local function searches(m)   -- the %2SRCH broadcasts since the net record's mark
		local n = 0
		for i = (m and m.net or 0) + 1, #fake.net_record() do
			local r = fake.net_record()[i]
			if r.op == "udp_send" and r.args[3] == "%2SRCH\r" then n = n + 1 end
		end
		return n
	end

	local function wait_write(s, m, max_ms)
		local ok = s:wait(function() return #s:writes(m) > 0 end, max_ms or 180000, 50)
		assert(ok, "never wrote the address; Status reads " .. tostring(s:row("Status")))
	end

	describe("CT1: a device is added (EC L1)", function()
		case("with the property table empty (EC F28) the switch reads On: it searches once and reads, changes nothing",
			function(s)
				-- (beta 6, #77: on a controller the checks did not measure, so the answer is offered and the Status
				-- below shows it; AFA1 next is the measured controller's adoption)
				s:projector()
				s:configure(H.UNMEASURED)
				s:start({ dit = "DIT_ADDING", properties = EMPTY_TABLE })
				watch_status(s)
				local m = s:mark("added")
				s:advance(30000)
				assert.equal(1, searches(m), "one broadcast by the end of the ladder's first step (5 s and its jitter)")
				s:advance(300000)
				assert.same({}, s:changes(m), "an add sends nothing that changes the projector")
				assert.is_nil(next(s:writes(m)), "an address was written on a controller the checks did not measure")
				assert.equal(H.HOST .. ": Use This Address", s:row("Status"))
				assert.truthy(status_log(s):find("not taken by itself: ", 1, true), status_log(s))
				assert.equal("none", s:row("Projector Address"))
			end)

		case("AFA1: with the flags on and the only device of the project, it ends addressed and identified with no click",
			function(s)
				s:projector()
				s:configure(H.ARMED)
				s:start({ dit = "DIT_ADDING", properties = EMPTY_TABLE })
				local m = s:mark("added")
				wait_write(s, m)
				s:advance(120000)
				assert.equal(1, #s:writes(m), "one write")
				assert.equal(H.HOST, s:writes(m)[1].address)
				assert.equal(H.HOST, s.c4.network[H.NET].address)
				assert.equal(H.HOST, s:row("Projector Address"))
				assert.equal("On, HDMI 1", s:row("Status"))
				learned_mac(s, H.MAC)
				assert.equal("Found at " .. H.HOST .. ", …:53:01", tostring(s:row("Last Action")):gsub(H.HHMM, ""))
				assert.same({}, s.c4.calls_to("NetConnect"), "AF-D1: no NetConnect after the write")
				assert.same({}, s:changes(m), "an adoption sends the projector nothing that changes it")
				assert.same({}, s:stamped("SendWOL", m), "no Wake-on-LAN")
				assert.equal("None", s:row("Attention"))
				-- and nothing was counted as a command: the address record has a ring of its own
				assert.same({}, s:last_actions(m), "an adoption is no command outcome (AC1, AC10)")
			end)

		case("AFA1: an address the dealer typed (present) is never written over, and nothing is adopted", function(s)
			s:projector()
			s:configure(H.ARMED)
			s:start({ dit = "DIT_ADDING" })
			local m = s:mark("added")
			s:identify(H.HOST, H.MAC)
			s:settle("On")
			s:advance(300000)
			assert.equal(0, #s:writes(m), "the driver wrote an address that was typed")
			assert.equal(H.HOST, s:row("Projector Address"))
		end)

		case("AFA1: with another device of this driver in the project nothing is adopted by itself (AF5)", function(s)
			s:projector()
			s:configure(H.ARMED)
			s:start({ dit = "DIT_ADDING" })
			watch_status(s)
			fake.add_device("awol_ltv3500.c4z", { id = 1204 })
			local m = s:mark("added")
			s:advance(300000)
			assert.equal(0, #s:writes(m), "adopted with two devices in the project")
			assert.equal(H.HOST .. ": Use This Address", s:row("Status"))
			assert.truthy(status_log(s):find("not taken by itself: other devices", 1, true), status_log(s))
			assert.truthy(tostring(s:row("Found Projectors")):find(H.HOST .. " …:53:01", 1, true), s:row("Found Projectors"))
			s:action("UseThisAddress")   -- the click is the way: it needs no second device to be absent
			s:advance(60000)
			assert.equal(H.HOST, s.c4.network[H.NET].address, "the click did not set the address")
			assert.same({}, s:changes(m))
		end)
	end)

	describe("CT2: an update in place (EC L2)", function()
		case("in the middle of a follow (written, not yet confirmed): the new runtime confirms it, nothing is undone",
			function(s)
				s:installed_armed()
				s:advance(40000)
				local m = s:mark("move")
				s:move(H.MOVED, { down_s = 3 })
				assert(s:wait(function() return #s:writes(m) > 0 end, 60000, 10), "the follow never wrote")
				local left = s:restart("update", "DIT_UPDATING")
				assert.same({}, left.conns, "connections the old runtime left open")
				assert.same({}, left.udp, "UDP ports the old runtime still held")
				assert.same({}, s.c4.calls_to("SendToDevice"), "no BYE from a hub that was never declared (SHARE_UDP off)")
				s:advance(120000)
				assert.equal(H.MOVED, s.c4.network[H.NET].address, "the page after the update")
				assert.equal(1, #s:writes(m), "one write: the new runtime wrote nothing again")
				assert.equal("On, HDMI 1", s:row("Status"))
				assert.equal(H.MOVED, s:row("Projector Address"))
				assert.equal("None", s:row("Attention"))
				for _, text in ipairs(s:last_actions(m)) do assert.is_nil(text:find("Not followed", 1, true), text) end
				assert.same({}, s:changes(m))
			end)

		-- After an update in the middle of a follow, the new runtime reads the new address while its write is
		-- unconfirmed (row 1 of §5.3: S:note drops what is read, AF21, AF26). inputs and the picture take the same
		-- two tests (driver.lua result_counts), so the proxy gets ON before any INPUT_CHANGED (TR4, PTA2) and
		-- the read of an unconfirmed address drives no Current Input.
		case("an update mid-follow: INPUT_CHANGED never goes before the ON (TR4)", function(s)
			s:installed_armed()
			s:advance(40000)
			s:move(H.MOVED, { down_s = 3 })
			s:wait(function() return #s:writes(nil) > 0 end, 60000, 10)
			s:restart("update", "DIT_UPDATING")
			s:advance(120000)
		end)

		-- P5's request (fix_P5, finding 1): a restart in the middle of a write with the projector in standby and no ARP
		-- entry: the write stays unconfirmed, nothing is undone or written again, and the Control4 ON that wakes the
		-- projector is what makes the ARP entry appear and lands (§5.3 row 1, AF26).
		case("a restart in the middle of a write, the projector in standby, then a Control4 ON: it lands, nothing is undone",
			function(s)
				s:installed_armed()
				s:advance(40000)
				local m = s:mark("move")
				s:move(H.MOVED, { down_s = 3 })
				assert(s:wait(function() return #s:writes(m) > 0 end, 60000, 10), "the follow never wrote")
				s.pj:key("power")   -- put in standby right after the write
				s:advance(300)
				fake.arp_flush()    -- the controller's ARP table has nothing for it
				s:restart("update", "DIT_UPDATING")
				s:advance(60000)
				assert.equal("Off", s:row("Power State"))
				assert.equal(H.MOVED, s.c4.network[H.NET].address, "the unconfirmed write was undone while the projector slept")
				assert.equal(1, #s:writes(m), "written again")
				local press = s:mark("press")
				s:proxy("ON")
				s:proxy("SET_INPUT", { INPUT = "1001" })
				local text = s:wait_outcome(press, "On", H.WINDOW.on)
				s:advance(H.SETTLE + 30000)
				s:expect_power_on(press, 1001, text)
				assert.equal(1, #s:writes(m), "a second write")
				assert.equal(H.MOVED, s.c4.network[H.NET].address)
				assert.equal(H.MOVED, s:row("Projector Address"))
				assert.equal("None", s:row("Attention"))
				for _, t in ipairs(s:last_actions(m)) do
					assert.is_nil(t:find("identity", 1, true), t)
					assert.is_nil(t:find("Not followed", 1, true), t)
				end
				assert.equal(0, s:fired(press, H.EVENT.on_failed), "Power On Failed")
			end)

		case("in the middle of an adoption: the ladder starts again, one write in all", function(s)
			s:projector()
			s:configure(H.ARMED)
			s:start({ dit = "DIT_ADDING" })
			local m = s:mark("added")
			s:advance(config.DISCOVER_LADDER_MS[1] + 3000)
			assert.equal(0, #s:writes(m), "set-up: the adoption must not have written yet")
			s:restart("update", "DIT_UPDATING")
			wait_write(s, m)
			s:advance(300000)
			assert.equal(1, #s:writes(m), "one write")
			assert.equal(H.HOST, s.c4.network[H.NET].address)
			assert.same({}, s:changes(m))
		end)
	end)

	describe("CT3: a Director restart or a controller boot (EC L12, L13)", function()
		case("a device still searching starts its ladder again from the first step", function(s)
			-- (still searching after 200 s: it offers and never adopts, on a controller the checks did not measure; on
			-- the measured one, the project's only device adopts at its first step, as in AFA1)
			s:projector()
			s:configure(H.UNMEASURED)
			s:start({ dit = "DIT_ADDING" })
			s:advance(200000)
			local first = s:mark("restart")
			s:restart("director", "DIT_STARTUP")
			local m = s:mark("restarted")
			s:advance(config.DISCOVER_LADDER_MS[1] - 500)
			assert.equal(0, searches(m), "a search before the ladder's first step")
			s:advance(20000)
			assert.equal(1, searches(m), "the ladder's first step: one broadcast")
			assert.same({}, s:changes(first))
		end)

		case("a typed address that is pending stays pending across a restart: nothing is written over it", function(s)
			s:installed_armed()
			s:identify(H.MOVED, nil)   -- the dealer types an address where nothing answers
			s:advance(60000)
			pending_row(s, H.MOVED)
			s:restart("director", "DIT_STARTUP")
			local m = s:mark("restarted")
			s:advance(60000)
			s.pj:event("address", { host = "10.0.2.162", down_s = 3 })   -- the projector announces itself elsewhere
			s:advance(180000)
			pending_row(s, H.MOVED)
			assert.equal(0, #s:writes(m), "the driver wrote over the dealer's address after a restart")
			assert.equal(H.MOVED, s.c4.network[H.NET].address)
		end)

		case("the follow caps survive a restart: the fourth move in an hour is not followed (AF11)", function(s)
			s:installed_armed()
			local m = s:mark("moves")
			local hosts = { H.MOVED, "10.0.2.162", H.HOST }   -- three moves, the last one back to where it began
			for i, host in ipairs(hosts) do
				s:advance(80000)
				s:move(host, { down_s = 3 })
				local before = i
				assert(s:wait(function() return #s:writes(m) >= before end, 120000, 50), "follow " .. i .. " never came")
				s:advance(30000)
				assert.equal(host, s.c4.network[H.NET].address)
			end
			s:restart("director", "DIT_STARTUP")
			s:advance(80000)
			local last = #s:writes(m)
			s:move(H.MOVED, { down_s = 3 })
			s:advance(180000)
			assert.equal(last, #s:writes(m), "a fourth follow within the hour after a restart")
			assert.equal(H.HOST, s.c4.network[H.NET].address)
			assert.truthy(tostring(s:row("Attention")):find("moved", 1, true), s:row("Attention"))
		end)

		case("a controller boot (the ARP table empty): the follow's confirmation still works at the next move", function(s)
			s:installed_armed()
			s:restart("power", "DIT_STARTUP", 30000)
			s:settle("On")
			s:advance(60000)
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 3 })
			wait_write(s, m, 120000)
			s:advance(30000)
			assert.equal(H.MOVED, s.c4.network[H.NET].address)
			assert.equal("On, HDMI 1", s:row("Status"))
		end)
	end)

	describe("CT4 and CT5: deleted, and deleted and added again (EC L7, L8)", function()
		case("a delete in the middle of an adoption stops it: no write, nothing sent, no socket left", function(s)
			s:projector()
			s:configure(H.ARMED)
			s:start({ dit = "DIT_ADDING" })
			local m = s:mark("added")
			s:advance(config.DISCOVER_LADDER_MS[1] + 2500)
			local left = s:stop("delete")
			assert.same({}, left.conns)
			assert.same({}, left.udp)
			local conns = #s.tap.list
			s.pj:advance(600000)
			assert.equal(0, #s:writes(m), "an address written by a deleted device")
			assert.equal(conns, #s.tap.list, "a contact after the delete")
			assert.same({}, s:changes(m))
		end)

		case("added again: a new device with an empty store is armed and adopts the projector as in DS1 (CT5)", function(s)
			s:projector()
			s:configure(H.ARMED)
			s:start({ dit = "DIT_ADDING" })
			local first = s:mark("first")
			wait_write(s, first)
			s:advance(30000)
			s:stop("delete")
			local again = s:mark("again")
			s:start({ dit = "DIT_ADDING" })   -- nothing carried: a new device (id, properties, store, binding)
			wait_write(s, again)
			s:advance(60000)
			assert.equal(1, #s:writes(again))
			assert.equal(H.HOST, s.c4.network[H.NET].address)
			assert.equal("On, HDMI 1", s:row("Status"))
			assert.same({}, s:changes(first))
		end)
	end)

	describe("CT6: a project restored on the same controller with an empty store (EC L15, AF28)", function()
		local function restored(s)
			s:restart("director", "DIT_STARTUP", 0, function(carry) carry.persist = {} end)
		end

		case("a pending address stays pending, read back from the Projector Address row", function(s)
			s:installed_armed()
			s:identify(H.MOVED, nil)
			s:advance(60000)
			restored(s)
			local m = s:mark("restored")
			s:advance(60000)
			s.pj:event("address", { host = "10.0.2.162", down_s = 3 })
			s:advance(180000)
			pending_row(s, H.MOVED)
			assert.equal(0, #s:writes(m))
			assert.equal(H.MOVED, s.c4.network[H.NET].address)
		end)

		case("a stopped device (the address cleared) stays stopped: nothing searches, nothing is written", function(s)
			s:installed_armed()
			s:identify(nil, nil)
			s:advance(60000)
			assert.equal("none (stopped)", s:row("Projector Address"))
			restored(s)
			local m = s:mark("restored")
			s:advance(600000)
			assert.equal("none (stopped)", s:row("Projector Address"))
			assert.equal(0, #s:writes(m), "a stopped device wrote an address")
			assert.equal(0, searches(m), "a stopped device searched")
			assert.equal("No address: Connections ▸ Network", s:row("Status"))
		end)

		case("an address on the page with no record is addressed: reads only, no write, no search", function(s)
			s:installed_armed()
			s:advance(60000)
			restored(s)
			local m = s:mark("restored")
			s:settle("On")
			s:advance(300000)
			assert.equal(0, #s:writes(m))
			assert.equal(0, searches(m), "an addressed device searched with a working address")
			assert.same({}, s:changes(m))
		end)

		case("a restore that predates the first address leaves the device armed: it adopts", function(s)
			s:projector()
			s:configure(H.ARMED)
			s:start({ dit = "DIT_ADDING" })
			s:advance(2000)
			local m = s:mark("restored")
			s:restart("director", "DIT_STARTUP", 0, function(carry) carry.persist, carry.address, carry.mac = {}, nil, nil end)
			wait_write(s, m)
			s:advance(60000)
			assert.equal(H.HOST, s.c4.network[H.NET].address)
		end)
	end)
end)

describe("P18: CT7 to CT17, Control4's side of the address, continued", function()
	local function searches(m)
		local n = 0
		for i = (m and m.net or 0) + 1, #fake.net_record() do
			local r = fake.net_record()[i]
			if r.op == "udp_send" and r.args[3] == "%2SRCH\r" then n = n + 1 end
		end
		return n
	end

	local function wait_write(s, m, max_ms)
		local ok = s:wait(function() return #s:writes(m) > 0 end, max_ms or 180000, 50)
		assert(ok, "never wrote the address; Status reads " .. tostring(s:row("Status")))
	end

	local function followed(s, m, max_ms)
		local ok = s:wait(function() return s:wrote_last_action("Followed to ", m) ~= nil end,
			max_ms or 120000, 50)
		assert(ok, "never followed; Status reads " .. tostring(s:row("Status")))
	end

	describe("CT7: restored on a replacement controller (EC L16)", function()
		case("the controller's address changed: Attention says so, and an armed device anchors on the new /24", function(s)
			s:installed_armed()
			s:advance(30000)
			s:configure({ c4 = { controller_address = "10.0.2.11" } })
			s:restart("director", "DIT_STARTUP")
			s:advance(30000)
			assert.truthy(tostring(s:row("Attention")):find("Controller moved: set remote IP", 1, true), s:row("Attention"))
			-- searching still works (FW23): a device added now adopts at the new controller's /24
			s:stop("delete")
			s:start({ dit = "DIT_ADDING" })
			local m = s:mark("added")
			wait_write(s, m)
			assert.equal(H.HOST, s.c4.network[H.NET].address)
		end)

		case("a candidate outside the new controller's /24 is offered, never adopted (AF20)", function(s)
			s:projector()
			s:configure(H.ARMED)
			s:configure({ c4 = { controller_address = "192.0.2.5" } })
			s:start({ dit = "DIT_ADDING" })
			local m = s:mark("added")
			s:advance(300000)
			assert.equal(0, #s:writes(m), "adopted a projector outside the controller's network")
			assert.equal(H.HOST .. ": other subnet, type IP", s:row("Status"))
			assert.equal(H.HOST .. " " .. H.MAC .. " outside", s:row("Found Projectors"))
			assert.same({}, s:changes(m))
		end)
	end)

	describe("CT8: the stock device is armed and holds the PJLink thread (EC M1)", function()
		case("the candidate reads wait or end busy: slow, never wrong; nothing is adopted until they are made", function(s)
			s:projector()
			s:configure(H.ARMED)
			s.pj:fault("holder", { hold_s = 30, gap_s = 0.1 })
			s:start({ dit = "DIT_ADDING" })
			local m = s:mark("added")
			s:advance(60000)
			assert.equal(0, #s:writes(m), "adopted a projector it could not check")
			assert.same({}, s:changes(m))
			-- the driver's reads abandon a PJLink connection only when it is busy, never two before a rest (V5, AC3)
			assert(s:busy_run(m) <= config.PJLINK_BUSY_LIMIT, "more abandoned connections in a row than the limit")
			s.pj:clear("holder")
			wait_write(s, m, 400000)
			assert.equal(H.HOST, s.c4.network[H.NET].address)
			assert.same({}, s:changes(m))
		end)
	end)

	describe("CT9: MAC Override (beta 3's MAC Address Override) is edited", function()
		case("discovery's pick follows the override: another MAC is not adopted, the unit's own is", function(s)
			s:projector()
			s:configure(H.ARMED)
			s:start({ dit = "DIT_ADDING", properties = { ["MAC Override"] = H.OTHER_MAC } })
			local m = s:mark("added")
			s:advance(180000)
			assert.equal(0, #s:writes(m), "adopted a unit that is not the override's")
			assert.truthy(tostring(s:row("Status")):find("No projector with MAC", 1, true), s:row("Status"))
			assert.equal(H.HOST .. " " .. H.MAC .. " other unit", s:row("Found Projectors"))
			s:set_property("MAC Override", H.MAC)
			wait_write(s, m, 400000)
			assert.equal(H.HOST, s.c4.network[H.NET].address)
		end)

		case("the follower's target is the MAC in use: an override naming another unit follows that unit only", function(s)
			s:installed_armed()
			s:set_property("MAC Override", H.OTHER_MAC)   -- the dealer says this device is the other unit
			s:advance(5000)
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 3 })   -- the unit that answers here carries the first MAC
			s:advance(180000)
			assert.equal(0, #s:writes(m), "followed a unit whose MAC is not the one in use")
			assert.equal(H.HOST, s.c4.network[H.NET].address)
		end)
	end)

	describe("CT10: the switch Follow Address (beta 3's Find And Follow Address) is toggled (AF13)", function()
		case("Off during the reads cancels the adoption, On re-arms it", function(s)
			s:projector()
			s:configure(H.ARMED)
			s:start({ dit = "DIT_ADDING" })
			local m = s:mark("added")
			s:advance(config.DISCOVER_LADDER_MS[1] + 1500)   -- the search is out, the reads are being made
			s:set_property("Follow Address", "Off")
			s:advance(300000)
			assert.equal(0, #s:writes(m), "adopted with the switch Off")
			assert.equal("No address: Connections ▸ Network", s:row("Status"))
			s:set_property("Follow Address", "On")
			wait_write(s, m, 400000)
			assert.equal(H.HOST, s.c4.network[H.NET].address)
		end)

		case("Off before a move leaves the address as it is; the move is only offered", function(s)
			s:installed_armed()
			s:set_property("Follow Address", "Off")
			s:advance(5000)
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 3 })
			s:advance(300000)
			assert.equal(0, #s:writes(m), "followed with the switch Off")
			assert.equal(H.HOST, s.c4.network[H.NET].address)
			assert.truthy(tostring(s:row("Attention")):find("Now at " .. H.MOVED .. "? Follow is Off", 1, true),
				s:row("Attention"))
		end)

		-- #95 (owner, 2026-12-08; Round 3, step 84 (b)): the projector announced itself elsewhere, so the silence at
		-- the bound address is a projector that is not answering there, not one that is off: Control4 is told nothing.
		case("#95: Off before a move while on: Not Answering, never a proxy OFF or Turned Off Outside Control4", function(s)
			s:installed_armed()
			s:set_property("Follow Address", "Off")
			s:advance(5000)
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 0 })
			s:advance(120000)
			assert.equal("Not Answering", s:row("Power State"))
			assert.equal(0, #s:notified(m, "OFF"), "a proxy OFF for a projector that moved and is on")
			assert.equal(0, s:fired(m, H.EVENT.off_outside), "Turned Off Outside Control4")
			assert.equal(0, s:fired(m, H.EVENT.powered_off), "Powered Off")
			assert.equal(0, #s:writes(m), "followed with the switch Off")
			assert.truthy(tostring(s:row("Attention")):find("Now at " .. H.MOVED .. "? Follow is Off", 1, true),
				s:row("Attention"))
			-- the click follows it, and the same projector is On again without a power event
			local c = s:mark("click")
			s:action("UseThisAddress")
			s:advance(60000)
			assert.equal(H.MOVED, s.c4.network[H.NET].address)
			assert.equal("On", s:row("Power State"))
			assert.equal(0, s:fired(c, H.EVENT.on_outside), "Turned On Outside Control4 after the click")
		end)

		-- #94 (Round 3, step 84 (b): the notice went 4.3 s after it came): the standing compare of SYNC_MS falls anywhere
		-- between the announcement and the confirmed silence, while the verdict is still the old address's `same`.
		for phase = 0, 28, 4 do
			case("#94: the offer outlives the standing compare, whenever it comes: +" .. phase .. " s", function(s)
				s:installed_armed()
				s:set_property("Follow Address", "Off")
				s:advance(5000 + phase * 1000)
				s:move(H.MOVED, { down_s = 0 })
				for t = 1, 60 do
					s:advance(1000)
					assert.truthy(tostring(s:row("Attention")):find("Now at " .. H.MOVED .. "? Follow is Off", 1, true),
						"gone after " .. t .. " s: " .. tostring(s:row("Attention")))
				end
				assert.equal("Not Answering", s:row("Power State"))
			end)
		end

		case("#94, #102: Find Projector while it is away keeps the notice; back at its address, an Off is an Off", function(s)
			s:installed_armed()
			s:set_property("Follow Address", "Off")
			s:advance(5000)
			s:move(H.MOVED, { down_s = 0 })
			s:advance(20000)
			s:action("FindProjector")
			s:advance(20000)
			assert.truthy(tostring(s:row("Attention")):find("Now at " .. H.MOVED .. "? Follow is Off", 1, true),
				s:row("Attention"))
			assert.equal("Not Answering", s:row("Power State"))
			s:move(H.HOST, { down_s = 0 })
			s:advance(90000)
			assert.equal("On", s:row("Power State"))
			assert.equal("None", s:row("Attention"))
			s:standby_by_remote()
			assert.equal("Off", s:row("Power State"))
		end)

		-- #102, item 1 with the whole driver: a Director start while the projector is away. The offer is not kept over a
		-- restart: the projector's next %2LKUP raises it again (heard before the silence is confirmed, or after a Find).
		for name, away_ms in pairs({ ["Not Answering before the start"] = 60000, ["moved just before it"] = 1000 }) do
			case("#102: a Director start while away, then back: On, with no power event, " .. name, function(s)
				s:installed_armed()
				s:set_property("Follow Address", "Off")
				s:advance(5000)
				s:move(H.MOVED, { down_s = 0 })
				s:advance(away_ms)
				local m = s:mark("start")
				s:restart("director", "DIT_STARTUP")
				s:datagram("%2LKUP=" .. H.MAC:upper() .. "\r", H.MOVED)
				s:advance(60000)
				assert.equal("Not Answering", s:row("Power State"))
				s:move(H.HOST, { down_s = 0 })
				assert(s:wait(function() return s:row("Power State") == "On" end, 330000, 250), s:row("Power State"))
				s:advance(10000)
				assert.equal(0, s:fired(m, H.EVENT.powered_on), "Powered On")
				assert.equal(0, s:fired(m, H.EVENT.on_outside), "Turned On Outside Control4")
				assert.equal(0, s:fired(m, H.EVENT.powered_off), "Powered Off")
				assert.equal(0, #s:notified(m, "OFF"))
				assert.equal(nil, tostring(s:row("Attention")):match("Now at"), s:row("Attention"))
			end)
		end

		-- The projector away for 60 s with Follow Address Off, then back at the bound address.
		local function away_and_back(s, before_return)
			s:installed_armed()
			s:set_property("Follow Address", "Off")
			s:advance(5000)
			s:move(H.MOVED, { down_s = 0 })
			s:advance(60000)
			assert.equal("Not Answering", s:row("Power State"))
			if before_return then before_return() end
			s:move(H.HOST, { down_s = 0 })
		end

		for name, fault in pairs({ ["PJLink answering"] = false, ["PJLink hung"] = "hung" }) do
			case("#94: back at its address, first seen on 4660: the notice goes at once, " .. name, function(s)
				away_and_back(s, fault and function() s.pj:fault(fault, { server = "pjlink" }) end)
				assert(s:wait(function() return s:row("Power State") == "On" end, 90000, 250), s:row("Power State"))
				s:advance(1000)
				assert.equal(nil, tostring(s:row("Attention")):match("Now at"), s:row("Attention"))
			end)
		end

		case("#94: back at its address, a standby by remote within seconds is Off, not Not Answering", function(s)
			away_and_back(s)
			assert(s:wait(function() return s:row("Power State") == "On" end, 90000, 250), s:row("Power State"))
			s:advance(2000)
			s.pj:key("power")
			s:advance(90000)
			assert.equal("Off", s:row("Power State"))
		end)

		case("#94: the kept 4660 link standing open says nothing about a projector that left", function(s)
			s:installed_armed()
			s:set_property("Follow Address", "Off")
			s.pj:fault("hung", { server = "pjlink" })
			s:advance(120000)   -- PJLink rests: the poll probes 4660 and keeps the link, which the move does not close
			s:move(H.MOVED, { down_s = 0 })
			for t = 1, 24 do
				s:advance(5000)
				assert.truthy(tostring(s:row("Attention")):find("Now at " .. H.MOVED .. "? Follow is Off", 1, true),
					"gone after " .. 5 * t .. " s: " .. tostring(s:row("Attention")))
			end
			assert.equal("Not Answering", s:row("Power State"))
		end)

		case("#95: the projector moves back to the bound address: On again, Control4 told nothing", function(s)
			s:installed_armed()
			s:set_property("Follow Address", "Off")
			s:advance(5000)
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 0 })
			s:advance(60000)
			assert.equal("Not Answering", s:row("Power State"))
			s:move(H.HOST, { down_s = 0 })
			s:advance(120000)
			assert.equal("On", s:row("Power State"))
			assert.equal(0, #s:notified(m, "OFF"))
			assert.equal(0, s:fired(m, H.EVENT.off_outside))
		end)

		case("#95: a Control4 ON while it moved: refused, naming Use This Address; no wake, never a proxy OFF", function(s)
			s:installed_armed()
			s:set_property("Follow Address", "Off")
			s:advance(5000)
			s:move(H.MOVED, { down_s = 0 })
			s:advance(120000)
			assert.equal("Not Answering", s:row("Power State"))
			local m = s:mark("on")
			s:proxy("ON")
			s:advance(180000)
			assert.equal("Not Answering", s:row("Power State"))
			assert.equal(0, #s:notified(m, "OFF"), "a proxy OFF for a projector that is on")
			assert.truthy(tostring(s:row("Last Action")):find("projector moved", 1, true), s:row("Last Action"))
		end)

		case("#95: the projector turned off where it moved, the offer expires: Off then, as v1", function(s)
			s:installed_armed()
			s:set_property("Follow Address", "Off")
			s:advance(5000)
			local m = s:mark("x")
			s:move(H.MOVED, { down_s = 0 })
			s:advance(120000)
			assert.equal(0, #s:notified(m, "OFF"))
			s.pj:key("power")
			s:advance(1800000)
			assert.equal("Off", s:row("Power State"))
			assert.equal(1, #s:notified(m, "OFF"), "Control4 told Off once the offer was gone")
		end)

		case("#95: with no announcement from elsewhere, silence is still Off (v1)", function(s)
			s:installed_armed()
			s:set_property("Follow Address", "Off")
			s:advance(5000)
			local m = s:mark("off")
			s:standby_by_remote()
			s:advance(60000)
			assert.equal("Off", s:row("Power State"))
			assert.equal(1, #s:notified(m, "OFF"))
		end)

		case("Off during a follow's confirmation: the write that was made stays confirmed or undone, never half", function(s)
			s:installed_armed()
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 3 })
			assert(s:wait(function() return #s:writes(m) > 0 end, 60000, 10))
			s:set_property("Follow Address", "Off")
			s:advance(120000)
			assert.equal(1, #s:writes(m), "a second write")
			local page = s.c4.network[H.NET].address
			assert(page == H.MOVED or page == H.HOST, "the page holds " .. tostring(page))
			assert.equal(page, (s:row("Projector Address"):gsub(" %(.*$", "")))
		end)
	end)

	describe("CT11: an edit arrives as false then true, or not at all (K3a)", function()
		case("false then true: the transient empty address is not a clear; the typed address is the dealer's", function(s)
			s:installed_armed()
			s:configure({ c4 = { binding_edit_callback = "false_then_true" } })
			s.c4.binding_edit_callback = "false_then_true"
			local m = s:mark("edit")
			s:identify(H.MOVED, nil)
			s:advance(config.EDIT_SETTLE_MS + 3000)
			assert.equal(H.MOVED, s.c4.network[H.NET].address)
			pending_row(s, H.MOVED, "a transient empty read was taken for a clear")
			assert.is_nil(tostring(s:row("Projector Address")):find("stopped", 1, true))
			s:advance(300000)
			assert.equal(0, #s:writes(m))
		end)

		case("no callback at all: the edit is found by the compare, and a projector announcing itself does not undo it",
			function(s)
				s:installed_armed()
				s.c4.binding_edit_callback = "never"
				local m = s:mark("edit")
				s:identify(H.MOVED, nil)   -- OnNetworkBindingChanged never comes
				s:advance(1000)
				-- the projector's LKUP from its real address comes before the driver has compared: the re-read before the
				-- write finds the page changed (AF2, AF8), so nothing is written
				s:datagram("%2LKUP=" .. H.MAC:upper() .. "\r", H.HOST)
				s:advance(config.SYNC_MS + config.EDIT_SETTLE_MS + 5000)
				assert.equal(0, #s:writes(m), "the driver wrote over an edit that raised no callback")
				assert.equal(H.MOVED, s.c4.network[H.NET].address)
				pending_row(s, H.MOVED)
				s:advance(300000)
				assert.equal(H.MOVED, s.c4.network[H.NET].address)
			end)
	end)

	describe("CT12: the driver's own write raises OnNetworkBindingChanged (K3)", function()
		local function own_write_callback(mode)
			return function(s)
				s:installed_armed()
				s.c4.binding_write_callback = mode == "late" and fake.late(5000) or mode
				local m = s:mark("move")
				s:move(H.MOVED, { down_s = 3 })
				local seen = {}
				for _ = 1, 240 do
					s:advance(250)
					seen[#seen + 1] = tostring(s:row("Power State"))
				end
				followed(s, m)
				for _, word in ipairs(seen) do assert.equal("On", word, "the power state left On around the write's callback") end
				assert.equal(H.MOVED, s.c4.network[H.NET].address)
				assert.equal(H.MOVED, s:row("Projector Address"), "a driver write is no pending edit")
				assert.equal(1, #s:writes(m))
				for _, id in ipairs({ H.EVENT.powered_on, H.EVENT.powered_off, H.EVENT.on_outside, H.EVENT.off_outside }) do
					assert.equal(0, s:fired(m, id), "event " .. id)
				end
				assert.same({}, s:notified(m, "ON"))
				assert.same({}, s:notified(m, "OFF"))
				for _, text in ipairs(s:last_actions(m)) do assert.is_nil(text:find("outside Control4", 1, true), text) end
				assert.equal("None", s:row("Attention"))
				-- H4: "Followed to 10.0.2.161"; the address record keeps where it came from
				assert.truthy(tostring(s:row("Last Action")):find("Followed to " .. H.MOVED, 1, true), s:row("Last Action"))
				local follows = address_records(s, "followed")
				assert.equal(1, #follows, "one follow record")
				assert.equal(H.HOST, follows[1].was)
				assert.equal(H.MOVED, follows[1].address)
			end
		end

		for _, mode in ipairs({ "once", "late" }) do
			case("the callback comes " .. mode .. ": it is no edit; nothing of v1's handler runs; the state never leaves ON",
				own_write_callback(mode))
		end

		-- With the driver's own write raising false then true (the page empty for an instant, K3's
		-- binding_write_callback), identity:reset() in write_applied makes driver.lua's on_identity call
		-- address:sync() in the same instant, which reads the transient empty page: inside the write's window an
		-- empty page is "not applied yet", like the previous address, not a dealer's clear (address-follow CT11 and
		-- CT12). A dealer's clear inside the window is still caught by the follower's confirmation read.
		case("the callback comes false then true: a transient empty page is not a clear",
			own_write_callback("false_then_true"))
	end)

	describe("CT13: Composer's stale copy puts the old address back (K3e)", function()
		case("with no re-apply (REVERT_MS 0) the old address back is a dealer's edit: pending, never overwritten", function(s)
			s:installed_armed()
			s.c4.composer_revert = 3000
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 3 })
			s:advance(120000)
			assert.equal(H.HOST, s.c4.network[H.NET].address, "the dealer's (or the copy's) address was overwritten")
			pending_row(s, H.HOST)
			assert.equal(1, #s:writes(m), "the driver wrote again over the address that was put back")
			s:advance(600000)
			assert.equal(H.HOST, s.c4.network[H.NET].address)
		end)

		case("with REVERT_MS 30000 and one revert it writes the followed address once more, and says so", function(s)
			s:configure({ config = { REVERT_MS = 30000 } })
			s:installed_armed()
			s.c4.composer_revert = 3000
			s.c4.composer_revert_times = 1
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 3 })
			s:advance(120000)
			assert.equal(H.MOVED, s.c4.network[H.NET].address)
			assert.equal(2, #s:writes(m), "one write and one re-apply")
			assert.equal(H.MOVED, s:row("Projector Address"))
			assert(s:wrote_last_action("Wrote " .. H.MOVED .. " again", m),
				"no Last Action for the re-apply: " .. tostring(s:row("Last Action")))
			-- H4: the line names what was written again; the address record keeps what Composer had put back
			local again = address_records(s, "reapplied")
			assert.equal(1, #again, "one re-apply record")
			assert.equal(H.HOST, again[1].was)
			assert.equal(H.MOVED, again[1].address)
		end)

		-- #78: silence at the old address confirmed while the follow settles parks power's waiter; an end of the follow
		-- that did not reset power (a revert seen inside the write window, path W, or a re-apply, path R) released it
		-- and sent a proxy OFF while the projector was on at the new address. AC7, checked after every case, fails then.
		for _, shape in ipairs({ { "W", 0, 1000 }, { "R", 30000, 1000 }, { "R", 30000, 3000 } }) do
			for _, revert in ipairs({ 300, 900, 1500, 2500, 3500 }) do
				for _, down in ipairs({ 3, 14 }) do
					case(("#78 path %s: REVERT_MS %d, ARP_LAG_MS %d, a revert %d ms after the write, down %d s: no OFF "
						.. "before silence is confirmed"):format(shape[1], shape[2], shape[3], revert, down), function(s)
						s:configure({ config = { REVERT_MS = shape[2], ARP_LAG_MS = shape[3] } })
						s:installed_armed()
						s.c4.composer_revert = revert
						s.c4.composer_revert_times = 1
						s:move(H.MOVED, { down_s = down })
						s:advance(120000)
					end)
				end
			end
		end
	end)

	describe("CT14: Composer's Network page and Network Tools", function()
		case("the binding is online after the confirming exchange and offline when silence is confirmed", function(s)
			s:installed_armed()
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 3 })
			followed(s, m)
			s:advance(60000)
			-- online before and after the move (a follow is no outage: the binding is never told offline for it) ...
			local status = s:stamped("SetBindingStatus", nil)
			assert(#status >= 1, "SetBindingStatus never said online")
			assert.equal("online", status[#status].args[2])
			for _, st in ipairs(s:stamped("SetBindingStatus", m)) do
				assert.equal("online", st.args[2], "the binding was told offline during a follow")
			end
			-- ... and offline when silence is confirmed
			s:standby_by_remote()
			status = s:stamped("SetBindingStatus", nil)
			assert.equal("offline", status[#status].args[2])
		end)
	end)

	describe("CT15: OS 4.x, or any build K3 did not measure (AF24)", function()
		-- Amended 2026-12-06 (#77, docs/follow-enable-design.md §8 row P3): every shape is written against what beta 6
		-- ships (§4.2 row 1: both flags on, MEASURED_OS { "3.4.3" }), set here and never read from config.lua; the first
		-- one empties the list. AF24 takes the version Director gives whole, or its first three numbers
		-- (driver.lua os_measured): 3.4.3 with a fourth number, and with a suffix after it, is the measured build;
		-- 3.4.30 with a fourth number (OS_3_4_30, built with table.concat: a four-part version string reads as an
		-- address to the secrets check), 3.4.2 and 4.0.0 are not.
		local function shipped(version, measured)
			return { config = { ADDRESS_ADOPT = true, ADDRESS_FOLLOW = true, MEASURED_OS = measured or { "3.4.3" } },
				c4 = { arp_mode = "tracks" }, os = version }
		end
		local OS_3_4_30 = table.concat({ 3, 4, 30, 1 }, ".")   -- an OS version, not an address

		for _, shape in ipairs({
			{ "a build the checks did not measure (MEASURED_OS empty)", shipped("3.4.3.12345", {}) },
			{ "OS 4.0.0, with only 3.4.3 measured", shipped("4.0.0") },
			{ "OS " .. OS_3_4_30 .. ", with only 3.4.3 measured (its first three numbers are 3.4.30)", shipped(OS_3_4_30) },
			{ "OS 3.4.2.746094, the build before the measured one", shipped("3.4.2.746094") },
		}) do
			case(shape[1] .. ": it searches, reads and offers, and writes nothing by itself; the click works", function(s)
				s:projector()
				s:configure(shape[2])
				s:start({ dit = "DIT_ADDING" })
				watch_status(s)
				local m = s:mark("added")
				s:advance(300000)
				assert.equal(0, #s:writes(m), "an automatic write on a controller that was not measured")
				-- H4: Status names the action and the status log the gate in a word, no longer the controller's version
				-- (the manual's Status table); no write with both flags on is what proves the measured-build gate held
				assert.equal(H.HOST .. ": Use This Address", s:row("Status"))
				assert.truthy(status_log(s):find("not taken by itself: not on this OS", 1, true), status_log(s))
				assert.same({}, s:changes(m))
				s:action("UseThisAddress")
				s:advance(60000)
				assert.equal(H.HOST, s.c4.network[H.NET].address, "the click did not set the address")
				assert.equal("On, HDMI 1", s:row("Status"))
				assert.same({}, s:changes(m), "the click sends the projector nothing that changes it (AC6)")
			end)
		end

		case("a move on such a build is announced, not followed; Use This Address follows it", function(s)
			s:projector()
			s:configure(shipped("4.0.0"))
			s:start({ dit = "DIT_ADDING" })
			s:identify(H.HOST, H.MAC)
			s:settle("On")
			s:advance(40000)
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 3 })
			s:advance(120000)
			assert.equal(0, #s:writes(m), "followed on a build that was not measured")
			assert.equal(H.HOST, s.c4.network[H.NET].address)
			assert.truthy(tostring(s:row("Attention")):find("Now at " .. H.MOVED .. "? not measured", 1, true),
				s:row("Attention"))
			s:action("UseThisAddress")
			s:advance(60000)
			assert.equal(H.MOVED, s.c4.network[H.NET].address)
			assert.truthy(tostring(s:row("Last Action")):find("Use Address: " .. H.MOVED, 1, true)
				or s:wrote_last_action("Use Address: " .. H.MOVED, m), tostring(s:row("Last Action")))
		end)

		-- The measured build, in the shapes a version string takes: three numbers, the four Director gives
		-- (3.4.3.<build>), and that with Director's suffix (the Hue project read 3.4.3.<build>-res on this house's
		-- controller). Each passes AF24: the project's only device adopts by itself, then follows a move (FW1).
		for _, version in ipairs({ "3.4.3", "3.4.3.12345", "3.4.3.12345-res" }) do
			case("OS " .. version .. ", with 3.4.3 measured: the only device adopts by itself, then follows a move",
				function(s)
					s:projector()
					s:configure(shipped(version))
					s:start({ dit = "DIT_ADDING" })
					local m = s:mark("added")
					wait_write(s, m)
					s:advance(120000)
					assert.equal(1, #s:writes(m), "one write: the adoption")
					assert.equal(H.HOST, s:writes(m)[1].address)
					assert.equal(H.HOST, s.c4.network[H.NET].address)
					assert.equal("On, HDMI 1", s:row("Status"))
					local moved = s:mark("move")
					s:move(H.MOVED, { down_s = 3 })
					followed(s, moved)
					s:advance(30000)
					assert.equal(1, #s:writes(moved), "one write: the follow")
					assert.equal(H.MOVED, s.c4.network[H.NET].address)
					assert.equal(H.MOVED, s:row("Projector Address"))
					assert.equal("None", s:row("Attention"))
					assert.same({}, s:changes(m), "an adoption and a follow send the projector nothing that changes it")
				end)
		end
	end)

	describe("CT16: stale callbacks after an update (EC T2)", function()
		case("a timer, a binding callback and a datagram of the dead runtime change nothing", function(s)
			s:installed_armed()
			s:advance(40000)
			local armed = {}
			for _, timer in ipairs(s.c4.timers) do
				if timer.active then armed[#armed + 1] = timer end
			end
			assert(#armed > 0, "set-up: the runtime had no timers")
			local old = s.env
			s:restart("update", "DIT_UPDATING")
			s:settle("On")
			s:advance(60000)
			local m = s:mark("stale")
			local rows = { s:row("Status"), s:row("Projector Address"), s:row("Power State"), s:row("Last Action") }
			for _, timer in ipairs(armed) do
				local ok, err = pcall(timer.callback, timer, 0)
				assert(ok, "a stale timer's callback raised: " .. tostring(err))
			end
			old.OnNetworkBindingChanged(H.NET)
			old.OnServerDataIn(101, "%2LKUP=" .. H.MAC:upper() .. "\r", H.MOVED, 4352)
			s:advance(60000)
			assert.same({}, s:changes(m), "a dead runtime sent something")
			assert.equal(0, #s:writes(m), "a dead runtime wrote the address")
			assert.equal(0, searches(m), "a dead runtime searched")
			assert.same(rows, { s:row("Status"), s:row("Projector Address"), s:row("Power State"), s:row("Last Action") })
			assert.equal(H.HOST, s.c4.network[H.NET].address)
		end)
	end)

	describe("CT17: programming, Navigators and rooms", function()
		local function programming(s)
			local out = {}
			for name, v in pairs(s.c4.variables) do out[name] = tostring(v.value) end
			out.device_id = tostring(s.c4.device_id)
			return out
		end

		case("the device, its proxy and every variable are the same after a follow; no event, no notification", function(s)
			s:installed_armed()
			s:advance(60000)
			local before = programming(s)
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 3 })
			followed(s, m)
			s:advance(60000)
			assert.same(before, programming(s), "a variable or the device id changed with the address")
			assert.equal(0, #s:stamped("FireEventByID", m))
			assert.same({}, s:notified(m), "something was told to the proxy")
			assert.equal(H.PROXY, 5001)
		end)

		case("a follow that lands after silence was announced shows as the outage and the return (AF15)", function(s)
			s:installed_armed()
			s:advance(60000)
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 40 })   -- the unit is away longer than CONFIRM_SILENCE_MS and SETTLE_MAX_MS
			s:advance(40000 + config.CONFIRM_MS + 30000)
			followed(s, m, 120000)
			s:advance(60000)
			assert.equal(H.MOVED, s.c4.network[H.NET].address)
			assert.equal(1, s:fired(m, H.EVENT.powered_off), "the outage: Powered Off")
			assert.equal(1, s:fired(m, H.EVENT.powered_on), "the return: Powered On")
			assert.equal("On", s:row("Power State"))
			local told = s:notified(m)
			local order = {}
			for _, st in ipairs(told) do
				if st.args[2] == "ON" or st.args[2] == "OFF" then order[#order + 1] = st.args[2] end
			end
			assert.same({ "OFF", "ON" }, order)
		end)
	end)

	describe("AFA3: an address changed by hand is never overwritten (FW4 to FW6, CT10 to CT13)", function()
		case("FW4: a typed address where the projector is not: the projector's announcement is only offered", function(s)
			s:installed_armed()
			s:identify(H.MOVED, nil)
			local m = s:mark("typed")
			s:advance(5000)
			s.pj:event("address", { host = "10.0.2.162", down_s = 3 })
			s:advance(300000)
			assert.equal(H.MOVED, s.c4.network[H.NET].address, "the dealer's address was overwritten")
			assert.equal(0, #s:writes(m))
			assert.truthy(tostring(s:row("Attention")):find("^Now at 10%.0%.2%.162%? changed %d%d:%d%d$"), s:row("Attention"))
		end)

		case("FW5: a typo (nothing answers there) is never replaced by a guess", function(s)
			s:installed_armed()
			s:identify("10.0.2.162", nil)   -- a mistyped address: nothing answers there
			local m = s:mark("typed")
			s:advance(900000)
			assert.equal("10.0.2.162", s.c4.network[H.NET].address)
			assert.equal(0, #s:writes(m))
			pending_row(s, "10.0.2.162")
		end)

		case("FW6: the old address typed back after a follow stays, whatever the projector does", function(s)
			s:installed_armed()
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 3 })
			followed(s, m)
			s:advance(60000)
			s:identify(H.HOST, nil)   -- the dealer types the old address back
			s:advance(5000)
			local typed = s:mark("typed")
			s.pj:event("address", { host = H.MOVED, down_s = 3 })   -- announces itself again from where it is
			s:advance(300000)
			assert.equal(H.HOST, s.c4.network[H.NET].address, "the old address typed back was overwritten")
			assert.equal(0, #s:writes(typed))
		end)

		case("CT11: no callback, then the projector announces itself: the page stays the dealer's", function(s)
			s:installed_armed()
			s.c4.binding_edit_callback = "never"
			local m = s:mark("edit")
			s:identify(H.MOVED, nil)
			s:advance(config.SYNC_MS * 2)
			s.pj:event("address", { host = "10.0.2.162", down_s = 3 })
			s:advance(300000)
			assert.equal(H.MOVED, s.c4.network[H.NET].address)
			assert.equal(0, #s:writes(m))
		end)
	end)
end)
