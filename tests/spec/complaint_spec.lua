-- The owner's complaint, end to end (docs/v1-design.md §1.3: AC2, AC3, AC4,
-- AC5 and AC7; §11.3's complaint_spec.lua). AWOL's own driver lands a command
-- only on the second press, power included; these specs drive the real
-- driver (src/awol_ltv3500/driver.lua in the fake runtime,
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
-- Amended 2026-12-03 (docs/v1-design.md §12.2, row P18): AC2 once more with the
-- Power On Delay at 15 s, PTA1 to PTA7, AFA2 and AFA4 to AFA6, ARA1 to ARA4 and
-- a wake with a late TV app and lost sets, at the end of the file (the section
-- headed "P18's cases"). Everything that ships dormant (ADDRESS_ADOPT,
-- ADDRESS_FOLLOW, MEASURED_OS, AUDIO_FRAME, TVAPP_EVIDENCE) is switched on only
-- inside the case that tests it, by Session:configure, on the tables each runtime
-- loads. A case that meets a defect of the driver is written as pending with the
-- defect named; setting P18_PENDING=1 in the environment runs its body, which
-- fails until the defect is fixed.
--
-- Amended 2026-12-06 (#77, docs/follow-enable-design.md §2.4 G-1 and §8 row
-- P3): beta 6 ships ADDRESS_ADOPT and ADDRESS_FOLLOW on and MEASURED_OS =
-- { "3.4.3" } (§4.2 row 1); the cases still set them (H.ARMED), so they hold
-- whichever row Round 1 ends in. FW2's wake gets a timing bound: on the
-- measured boot timeline the ON lands within 75 s, the follow coming from the
-- unit's own %2LKUP (T1) or the wake's first search, never the 100 s one.
--
-- Placeholders only: projector 10.0.2.160 (moved 10.0.2.161), controller
-- 10.0.2.10, MAC 00:00:5e:00:53:01.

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
			assert.matches(H.HHMM .. "HDMI 2 sent: PJLink in use$", text)
			assert.equal(1, #s:last_actions(m), "one outcome")
			-- accepted, not confirmed: the record says so (the text leaves "not confirmed" to the word "sent")
			local rec = s:records(m)[1]
			assert.same({ "input", "accepted", "pjlink_held", true },
				{ rec.cmd, rec.result, rec.reason, rec.detail and rec.detail.not_confirmed })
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

		case("the laser blank, PJLink only, fails with \"PJLink in use elsewhere\"", function(s)
			held(s)
			local m = s:mark("press")
			s:command("Picture Blank", { State = "On" })
			local text = s:wait_outcome(m, "Blank", H.WINDOW.blank)
			s:advance(H.SETTLE)
			assert.matches(H.HHMM .. "Blank On: PJLink in use$", text)
			-- beta 4's line names only the reason's phrase: the record says it failed
			local rec = s:record_of(text, m)
			assert.same({ "failed", "pjlink_held" }, { rec and rec.result, rec and rec.reason })
			assert.equal(1, #s:last_actions(m), "one outcome")
			assert.equal(0, s:count(m, { kind = "rx", server = "pjlink", cmd = "AVMT 11" }), "no blank written")
			assert.equal(true, s.pj:get("laser"))
			assert.equal(1, s:fired(m, H.EVENT.command_failed), "Command Failed")
		end)

		case("Home, PJLink only, fails with \"PJLink in use elsewhere\" and never goes to 4660", function(s)
			held(s)
			local m = s:mark("press")
			s:proxy("HOME")
			local text = s:wait_outcome(m, "Key Home", H.WINDOW.key)
			s:advance(H.SETTLE)
			assert.matches(H.HHMM .. "Key Home: PJLink in use$", text)
			local rec = s:record_of(text, m)
			assert.equal("pjlink_held", rec and rec.reason, text)
			assert.is_true(rec.result == "failed" or rec.result == "refused", tostring(rec.result))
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
			assert.matches(H.HHMM .. "Key Up: no reply; no resend$", text)
			assert.equal("no_reply", (s:record_of(text, m) or {}).reason)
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
			assert.truthy(text:find("no reply; no resend", 1, true), text)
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
			assert.truthy(text:find("no reply; no resend", 1, true), text)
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
			assert.truthy(text:find("no reply; no resend", 1, true), text)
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
			s:expect_power_off(m, text, { no_ok = true })   -- the reply timed out: no OK for an off not acknowledged
		end)

		case("the standby whose ACK is lost is sent once and lands", function(s)
			s:installed()
			s.pj:fault("lose_reply", { server = path.server, match = path.match, ["then"] = path.lose })
			local m = s:mark("press")
			s:proxy("OFF")
			local text = s:wait_outcome(m, "Off", H.WINDOW.off)
			s:advance(config.OFF_WINDOW_MS)
			s:expect_power_off(m, text, { no_ok = true })   -- no acknowledgement: no OK, never a second standby
		end)

		-- The OK of the projector's power-off dialog (the settling contract of 2026-12-03, power_confirm.lua) is a key,
		-- and a key is never repeated: whatever happens to its reply, to the read that precedes it or to the dialog.
		if path.server == "k01" and config.OFF_CONFIRM_OK then
			case("the OK of the power-off dialog whose ACK is lost is pressed once, never again, and the off lands",
				function(s)
					s:installed()
					s.pj:fault("lose_reply", { server = "k01", match = "key_enter", ["then"] = "keep" })
					local m = s:mark("press")
					s:proxy("OFF")
					local text = s:wait_outcome(m, "Off", H.WINDOW.off)
					s:advance(config.OFF_WINDOW_MS + 60000)
					s:expect_power_off(m, text)   -- the OK was written: one frame, named in the record
				end)

			case("the OK of the power-off dialog whose ACK comes 8 s late is pressed once, never again", function(s)
				s:installed()
				s.pj:fault("reply_delay", { server = "k01", match = "key_enter", ms = 8000 })
				local m = s:mark("press")
				s:proxy("OFF")
				local text = s:wait_outcome(m, "Off", H.WINDOW.off)
				s:advance(config.OFF_WINDOW_MS + 60000)
				s:expect_power_off(m, text)
			end)

			case("a projector with no power-off dialog gets no OK: the read answers an input, nothing is sent", function(s)
				s:installed()
				s.pj:set("switches.power_off.dialog", false)
				local m = s:mark("press")
				s:proxy("OFF")
				local text = s:wait_outcome(m, "Off", H.WINDOW.off)
				s:advance(H.SETTLE)
				s:expect_power_off(m, text, { no_ok = true })
			end)

			case("PJLink held when the OK's read comes: no read answer, no OK, and the countdown ends the off", function(s)
				s:installed()
				local m = s:mark("press")
				s:proxy("OFF")
				local acked = s:wait(function() return s:frames(m, "power_off") >= 1 end, 10000, 5)
				assert(acked, "set-up: the standby never went out")
				s.pj:fault("holder", { hold_s = 30, gap_s = 0.1 })
				local text = s:wait_outcome(m, "Off", H.WINDOW.off + config.OFF_WINDOW_MS)
				s:advance(config.OFF_WINDOW_MS)
				s:expect_power_off(m, text, { no_ok = true })
			end)

			case("an On pressed while the dialog is up is not undone by an OK: no OK, the countdown, then the wake",
				function(s)
					s:installed()
					local m = s:mark("press")
					s:proxy("OFF")
					local acked = s:wait(function() return s:frames(m, "power_off") >= 1 end, 10000, 5)
					assert(acked, "set-up: the standby never went out")
					s:advance(300)
					s:proxy("ON")
					local on = s:wait_outcome(m, "On", H.WINDOW.on + config.OFF_WINDOW_MS + 60000)
					s:advance(H.SETTLE)
					assert.equal(0, s:frames(m, "key_enter"), "an OK was pressed for an off an On had replaced")
					assert.equal(1, s:frames(m, "power_off"), "one standby")
					assert.truthy(s:outcomes(m, "Off")[1], "the Off's record")
					assert.is_true(H.off_landed(s:outcomes(m, "Off")[1]) or s:outcomes(m, "Off")[1]:find("cancelled by On", 1, true)
						~= nil, s:outcomes(m, "Off")[1])
					assert.truthy(on, "the On's record")
					assert.equal("on", s.pj:get("power"))
				end)
		end

		case("a standby that acts after OFF_WINDOW_MS ends in Power Off Failed and is not repeated", function(s)
			s:installed()
			s.pj:fault("reply_delay", { server = path.server, match = path.match, phase = "before_action",
				ms = config.OFF_WINDOW_MS + 20000 })
			local m = s:mark("press")
			s:proxy("OFF")
			local text = s:wait_outcome(m, "Off", H.WINDOW.off)
			assert.matches(H.HHMM .. "Off: on after %d+ s, not resent$", text)
			local rec = s:record_of(text, m)
			assert.same({ "failed", "still_answering" }, { rec and rec.result, rec and rec.reason })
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
				if text:find("^%d%d:%d%d Key Up: key still pending$") then dropped = dropped + 1 end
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

		-- 2.0 (docs/projector-driver-design.md L5, departure D5): the projector proxy documents no STOP_, so a d-pad
		-- hold is one press; the repeating hold of the tv proxy is keys_spec's and proxy_spec's.
		case("a d-pad hold on the projector proxy is one whole frame, and its STOP_UP sends nothing more", function(s)
			resting(s)
			local m = s:mark("hold")
			s:proxy("START_UP")
			s:advance(2000)
			s:proxy("STOP_UP")
			local stopped = s:mark("released")
			s:advance(10000)
			assert.equal(1, s:frames(m, "key_up"), "one press, not a repeating hold")
			assert.equal(0, s:frames(stopped, "key_up"), "nothing after the STOP_UP")
			assert.equal(0, s:count(m, { kind = "rx", server = "k01", verdict = "unmatched" }))
			assert.equal(1, s:key_presses(m, "up"), "the frame one injection")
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

-- ================================================================== P18's cases of 2026-12-03
-- The amendments end to end (docs/v1-design.md §12.2, row P18): AC2 once more with the delay at 15 s, PTA1 to
-- PTA7, AFA2 and AFA4 to AFA6, ARA1 to ARA4 and the late TV app with lost sets. What ships dormant is switched
-- on only inside the case that tests it (Session:configure; the flags are the table config.lua holds, which
-- every runtime loads afresh), and the address flags beta 6 ships on are set by each case too (H.ARMED; #77).

local DELAY = "Power On Delay (s)"
local INPUT_DELAY = "Input Delay (s)"

local function set_delays(s, report, input)
	if report ~= nil then s:set_property(DELAY, tostring(report)) end
	if input ~= nil then s:set_property(INPUT_DELAY, tostring(input)) end
end

-- The projector in standby after its remote, the delays set, one Control4 ON with its input pressed `idle` ms later.
local function press_on(s, idle, input)
	s:standby_by_remote()
	s:advance(idle or 31000)
	local m = s:mark("press")
	s:proxy("ON")
	s:proxy("SET_INPUT", { INPUT = tostring(input or 1001) })
	return m
end

-- Every row and variable that must read the same whatever the delay (PTA1): the power state in all its
-- spellings, the input, Status's state words (what followed its first ";" was the told-at clause, gone from the row in
-- beta 4), Attention, and the events the projector's own truth fires.
local function snapshot(s, m)
	return table.concat({ tostring(s:row("Power State")), tostring(s:var("IS_ON")), tostring(s:var("POWER_STATE")),
		tostring(s:row("Current Input")), tostring(s:var("CURRENT_INPUT")), (tostring(s:row("Status")):gsub(";.*$", "")),
		tostring(s:row("Attention")), "events " .. s:fired(m, H.EVENT.powered_on) .. "," .. s:fired(m, H.EVENT.on_outside)
		.. "," .. s:fired(m, H.EVENT.input_changed) .. "," .. s:fired(m, H.EVENT.on_failed) }, " | ")
end

-- The boot's snapshots, in the order they changed, over `span` ms at 250 ms.
local function boot_series(s, delay, span)
	s:installed()
	set_delays(s, delay)
	local m = press_on(s)
	local series, last = {}, nil
	for step = 1, span / 250 do
		s:advance(250)
		local snap = snapshot(s, m)
		if snap ~= last then
			series[#series + 1] = { at = step * 250, snap = snap }
			last = snap
		end
	end
	return series, m
end

-- The last On's outcome record since m (section 4.15), or nil: what a Last Action text no longer spells out since G3
-- (an accepted On's "not confirmed" and its time) is read here.
local function on_record(s, m)
	local rec
	for _, r in ipairs(s:records(m)) do
		if r.cmd == "on" then rec = r end
	end
	return rec
end

-- An accepted On: the projector woke, the input was sent and not read back, and the record keeps how long it took.
local function expect_on_accepted(s, m)
	local rec = on_record(s, m)
	assert(rec, "no On record: " .. table.concat(s:last_actions(m), " | "))
	assert.same({ "accepted", "input_not_confirmed" }, { rec.result, rec.reason })
	assert(tonumber(rec.ms) and rec.ms > 0, "the accepted On's record has no duration")
	return rec
end

-- A held boot with the input landed and the hold read passed, the proxy ON still held (a delay far above the
-- boot). Returns the mark of the press.
local function held_boot(s, delay, input)
	s:installed()
	set_delays(s, delay)
	local m = press_on(s, 31000, input)
	local id = input or 1001
	local ok = s:wait(function() return tostring(s:row("Current Input")):find("^" .. plain(H.INPUT[id].name)) ~= nil end,
		H.WINDOW.on, 100)
	assert(ok, "set-up: the input never landed (" .. tostring(s:row("Current Input")) .. ")")
	s:advance(config.INPUT_HOLD_MS + 4000)
	assert.equal("On", s:row("Power State"), "set-up: not On")
	assert.same({}, s:notified(m, "ON"), "set-up: the proxy ON was not held")
	assert.same({}, s:outcomes(m, "On"), "set-up: the landed record must wait for the release")
	return m
end

describe("P18: the amendments of 2026-12-03, end to end", function()
	describe("AC2 once more, with Power On Delay (s) at 15 s (PTA1)", function()
		describe("one ON with one SET_INPUT from standby lands the first time, told 15 s after the first answer", function()
			for _, gap in ipairs(GAPS) do
				case("after " .. gap[1] .. " in standby", function(s)
					s:installed()
					set_delays(s, 15)
					local m = press_on(s, gap[2])
					local text = s:wait_outcome(m, "On", H.WINDOW.on + 15000)
					s:advance(H.SETTLE)
					s:expect_power_on(m, 1001, text, { delay = 15 })
					local first, told = s:first_alive(m.t), s:notified(m, "ON")[1]
					assert(told.t - first >= 15000 and told.t - first <= 16000, "the proxy ON came " .. (told.t - first)
						.. " ms after the first answer, not 15 s")
					local changed = s:notified(m, "INPUT_CHANGED")
					assert.equal(1, #changed, "INPUT_CHANGED once")
					assert(changed[1].t >= told.t, "INPUT_CHANGED before the proxy ON")
					assert.equal("1001", tostring(changed[1].args[3].INPUT))
				end)
			end
		end)

		describe("the other commands do not meet the hold: they land as with no delay", function()
			for _, gap in ipairs(GAPS) do
				case("one OFF from on after " .. gap[1], function(s)
					s:installed()
					set_delays(s, 15, 10)
					s:advance(gap[2])
					local m = s:mark("press")
					s:proxy("OFF")
					local text = s:wait_outcome(m, "Off", H.WINDOW.off)
					s:advance(H.SETTLE)
					s:expect_power_off(m, text)
				end)

				case("one SET_INPUT while on after " .. gap[1], function(s)
					s:installed()
					set_delays(s, 15, 10)
					s:advance(gap[2])
					local m = s:mark("press")
					s:proxy("SET_INPUT", { INPUT = "1001" })
					local text = s:wait_outcome(m, "HDMI 2", H.WINDOW.input)
					s:advance(H.SETTLE)
					s:expect_input(m, 1001, text)
				end)

				case("one key while on after " .. gap[1], function(s)
					s:installed()
					set_delays(s, 15, 10)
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

	describe("PTA1: the delay moves only the proxy ON", function()
		-- The reference run: no delay.
		local function same_as_no_delay(s, delay)
			local base = boot_series(s, 0, 70000)
			s:close()
			local other = H.session()
			finally(function() other:close() end)
			local series = boot_series(other, delay, 70000)
			assert.same(base, series, "Power State, POWER_STATE, IS_ON, Current Input, Status's state words and the events "
				.. "of a boot with a delay of " .. delay .. " s differ from the boot with none")
			other:invariants()
		end

		for _, n in ipairs({ 5, 120 }) do
			case("N = " .. n .. ": every row, variable and event reads as with N = 0 at every step", function(s)
				same_as_no_delay(s, n)
			end)
		end

		for _, n in ipairs({ 0, 5, 120 }) do
			case("N = " .. n .. ": the proxy ON follows the first answer by N s, once, before INPUT_CHANGED", function(s)
				s:installed()
				set_delays(s, n)
				local m = press_on(s)
				local text = s:wait_outcome(m, "On", H.WINDOW.on + n * 1000)
				s:advance(H.SETTLE)
				s:expect_power_on(m, 1001, text, { delay = n })
				local first, ons = s:first_alive(m.t), s:notified(m, "ON")
				assert.equal(1, #ons, "the proxy ON once")
				assert(ons[1].t - first >= n * 1000, "told " .. (ons[1].t - first) .. " ms after the first answer")
				assert(ons[1].t - first <= n * 1000 + 1000, "told " .. (ons[1].t - first) .. " ms after the first answer: late")
				for _, st in ipairs(s:notified(m, "INPUT_CHANGED")) do
					assert(st.t >= ons[1].t, "INPUT_CHANGED before the ON (TR4)")
				end
			end)
		end

		describe("a hold waiting 120 s is cancelled, never sent late (TR2), by each of its causes", function()
			case("a Control4 OFF at receipt (PE5): no ON is ever told, the off follows, the events pair", function(s)
				local m = held_boot(s, 120)
				s:proxy("OFF")
				local text = s:wait_outcome(m, "Off", H.WINDOW.off)
				s:advance(125000)
				assert.is_true(H.off_landed(text), text)
				assert.truthy(s:outcomes(m, "On")[1]:find("On: cancelled by Off", 1, true), table.concat(s:last_actions(m), " | "))
				assert.same({}, s:notified(m, "ON"), "the proxy ON of a cancelled hold")
				assert.equal(1, s:fired(m, H.EVENT.powered_on), "Powered On fired at ready")
				assert.equal(1, s:fired(m, H.EVENT.powered_off), "Powered Off follows the silence")
				assert.equal(H.off_state(), s.pj:get("power"))
				assert.equal("Off", s:row("Power State"))
			end)

			case("the projector turned off (confirmed silence, PE4): the On ends failed, Control4 is never told ON", function(s)
				local m = held_boot(s, 120)
				-- the On landed at PJLink's first answer; the unit's own boot is over when its 4660 app is up (the remote's
				-- key is ignored until then, PW7)
				assert(s:wait(function() return s.pj:get("power") == "on" end, 30000, 100), "set-up: the boot never ended")
				s.pj:key("power")
				s:advance(130000)
				local on = s:outcomes(m, "On")
				assert.equal(1, #on, table.concat(s:last_actions(m), " | "))
				assert.matches(H.HHMM .. "On: off before ready$", on[1])
				assert.equal("failed", on_record(s, m).result)
				assert.equal("turned_off_again", on_record(s, m).reason)
				assert.same({}, s:notified(m, "ON"), "the proxy ON of a cancelled hold")
				assert.same({}, s:notified(m, "INPUT_CHANGED"), "a held INPUT_CHANGED must be dropped with its hold")
				assert.equal(1, s:fired(m, H.EVENT.powered_on), "Powered On fired at ready")
				assert.equal(1, s:fired(m, H.EVENT.powered_off), "Powered Off follows the silence: the events pair")
				assert.equal(1, s:fired(m, H.EVENT.on_failed), "Power On Failed")
				assert.equal("Off", s:row("Power State"))
			end)

			case("the address cleared (the state leaves ON, PE8): no ON is told, the On ends landed naming the cancel",
				function(s)
					local m = held_boot(s, 120)
					s:identify(nil, nil)
					s:advance(130000)
					local on = s:outcomes(m, "On")
					assert.equal(1, #on, table.concat(s:last_actions(m), " | "))
					assert.truthy(on[1]:find("On: landed", 1, true), on[1])
					assert.same({}, s:notified(m, "ON"), "the proxy ON of a cancelled hold")
					assert.same({}, s:notified(m, "INPUT_CHANGED"))
					assert.equal(0, s:fired(m, H.EVENT.on_failed), "no Power On Failed for a cleared address")
					assert.equal("Unknown", s:row("Power State"))
				end)

			case("the address typed elsewhere (a dealer's edit sends the state to UNKNOWN): no ON is told", function(s)
				local m = held_boot(s, 120)
				s:identify(H.MOVED, nil)
				s:arp(nil)
				s:advance(130000)
				assert.same({}, s:notified(m, "ON"), "the proxy ON of a cancelled hold")
				assert.same({}, s:notified(m, "INPUT_CHANGED"))
				assert.equal(0, s:fired(m, H.EVENT.on_failed))
			end)

			case("a Director start (the stop, PT4): nothing is told late; the new runtime finds the projector on, no hold",
				function(s)
					local m = held_boot(s, 120)
					local restarted = s:mark("restart")
					s:restart("director", "DIT_STARTUP")
					s:settle("On")
					s:advance(20000)
					local ons = s:notified(restarted, "ON")
					assert.equal(1, #ons, "the new runtime tells ON once, at once: a found projector gets no hold (PT3)")
					assert(ons[1].t - restarted.t < 20000, "the ON of a found projector waited")
					for _, st in ipairs(s:notified(m, "ON")) do   -- and the dead runtime told nothing late (TR2)
						assert(st.t >= restarted.t, "the proxy ON of a cancelled hold, told before the restart")
					end
					for _, st in ipairs(s:notified(m, "INPUT_CHANGED")) do
						assert(st.t >= restarted.t, "an INPUT_CHANGED of the cancelled hold, told before the restart")
					end
				end)
		end)

		case("an update (the stop, PT4): the interrupted On resumes on a projector that is found on, told at once, once",
			function(s)
				local m = held_boot(s, 120)
				local restarted = s:mark("update")
				s:restart("update", "DIT_UPDATING")
				local text = s:wait_outcome(restarted, "On", H.WINDOW.on)
				s:advance(20000)
				assert.matches(H.HHMM .. "On: landed", text)
				local ons = s:notified(restarted, "ON")
				assert.equal(1, #ons, "the new runtime tells ON once")
				assert(ons[1].t - restarted.t < 20000, "the resumed On's ON waited")
				for _, st in ipairs(s:notified(m, "ON")) do
					assert(st.t >= restarted.t, "the proxy ON of a cancelled hold, told before the update")
				end
				assert.equal(1, s:fired(m, H.EVENT.powered_on), "Powered On once")
			end)

		describe("no hold for what Control4 did not start (PT3, PE11, PE25)", function()
			case("a projector found on at a start tells ON at once, whatever the delay", function(s)
				s:projector()
				s:start({ dit = "DIT_ADDING", properties = { [DELAY] = "15" } })
				local m = s:mark("start")
				s:identify(H.HOST, H.MAC)
				s:settle("On")
				local ons = s:notified(m, "ON")
				assert.equal(1, #ons, "ON once")
				assert(ons[1].t - m.t < 10000, "the ON of a found projector waited " .. (ons[1].t - m.t) .. " ms")
			end)

			case("an outside boot (the remote's power key) tells ON at the first answer, whatever the delay", function(s)
				s:installed()
				set_delays(s, 15)
				s:standby_by_remote()
				local m = s:mark("remote")
				s.pj:key("power")
				s:settle("On", 120000)
				s:advance(20000)
				local first, ons = s:first_alive(m.t), s:notified(m, "ON")
				assert.equal(1, #ons, "ON once")
				assert(ons[1].t - first < 3000, "told " .. (ons[1].t - first) .. " ms after the first answer, not at it")
				assert.equal(1, s:fired(m, H.EVENT.on_outside), "Turned On Outside Control4")
				assert.same({}, s:changes(m), "an outside boot chooses no input")
			end)

			case("a late boot after a failed wake (a late adoption, PE25) tells ON at once", function(s)
				s:installed()
				set_delays(s, 15)
				s:standby_by_remote()
				s:advance(60000)
				s.pj:set("switches.wol.from_standby", false)   -- Wake-on-LAN cannot undo this standby
				local m = s:mark("press")
				s:proxy("ON")
				local text = s:wait_outcome(m, "On", H.WINDOW.on)
				assert.matches(H.HHMM .. "On: no answer %d+ s after WOL$", text)
				assert.same({ "failed", "no_answer" }, { (s:record_of(text, m) or {}).result, (s:record_of(text, m) or {}).reason })
				s:press_over()
				local late = s:mark("late boot")
				s.pj:key("power")   -- the remote does what the wake could not, inside LATE_ADOPT_MS
				s:settle("On", 120000)
				s:advance(30000)
				local first, ons = s:first_alive(late.t), s:notified(late, "ON")
				assert.equal(1, #ons, "ON once")
				assert(ons[1].t - first < 3000, "told " .. (ons[1].t - first) .. " ms after the first answer: a hold was armed")
			end)
		end)

		case("a refresh during a hold changes no row (a datagram, a property change, a read)", function(s)
			local m = held_boot(s, 120)
			local rows = { "Status", "Power State", "Attention", "Current Input", "Control Ports", "Power-On Timing", "Picture" }
			local before = {}
			for _, name in ipairs(rows) do before[name] = tostring(s:row(name)) end
			s:set_property("Debug Mode", "On")
			s:datagram("%2INPT=31\r")
			s:advance(5000)
			s:set_property("Debug Mode", "Off")
			for _, name in ipairs(rows) do
				if name ~= "Control Ports" then   -- its "last datagram" time changes with the datagram
					assert.equal(before[name], tostring(s:row(name)), name .. " changed under a refresh in a hold")
				end
			end
			assert.same({}, s:notified(m, "ON"))
		end)
	end)
end)

describe("P18: PTA2 to PTA7, the power-on timing end to end", function()
	-- A 4660 connection the driver opened in the FRESH_READ_MS before t: the release's fresh contact when PJLink
	-- cannot be read (power-timing §4.5: a new connection, never the kept link's probe).
	local function fresh_4660(s, t)
		for _, c in ipairs(s.tap.list) do
			if c.port == 4660 and c.at <= t and c.at >= t - config.FRESH_READ_MS and H.contact(c) ~= nil then return c end
		end
	end

	describe("PTA2: the proxy ON of a hold pairs with evidence, a fresh contact and no silence", function()
		-- Power On Delay 15 s over a boot whose PJLink thread cannot be read: the ON still goes at the first answer
		-- plus 15 s, on a fresh 4660 contact, once.
		local function unusable(label, prep, ends)
			case("PJLink " .. label .. ": told once at the first answer + 15 s, after a fresh 4660 contact", function(s)
				s:installed()
				set_delays(s, 15)
				s:standby_by_remote()
				s:advance(31000)
				prep(s)
				local m = s:mark("press")
				s:proxy("ON")
				s:proxy("SET_INPUT", { INPUT = "1001" })
				local text = s:wait_outcome(m, "On", H.WINDOW.on + 15000)
				s:advance(H.SETTLE)
				local first, ons = s:first_alive(m.t), s:notified(m, "ON")
				assert.equal(1, #ons, "the proxy ON once")
				-- the first contact is the PJLink connect that gets no greeting: it is known GREETING_MS after it was made
				assert(ons[1].t - first >= 15000 and ons[1].t - first <= 16000 + config.GREETING_MS, "told "
					.. (ons[1].t - first) .. " ms after the first answer")
				assert.truthy(fresh_4660(s, ons[1].t), "no new 4660 connection in the " .. config.FRESH_READ_MS
					.. " ms before the ON")
				assert.same({}, s:notified(m, "INPUT_CHANGED"), "no read-back, so no INPUT_CHANGED")
				assert.matches(H.HHMM .. "On, HDMI 2: " .. ends .. "$", text)
				expect_on_accepted(s, m)
				assert.equal(0, s:fired(m, H.EVENT.on_failed))
			end)
		end
		unusable("held by another system", function(s) s.pj:fault("holder", { hold_s = 30, gap_s = 0.1 }) end,
			"PJLink in use")
		-- PJLink refuses from the network's coming up (the wake looks at it too), so by the end of the input step it has
		-- refused for more than BOOT_WINDOW_MS while 4660 answers: health calls that "switched off" (§6.2)
		unusable("switched off in its menu", function(s) s.pj:set("settings.pjlink", false) end,
			"PJLink switched off")
		unusable("password-protected, none set here", function(s) s.pj:set("settings.password", "TEST-PASSWORD-NOT-REAL") end,
			"password needed")

		case("a slow read: the ON goes after the hold, INPUT_CHANGED after it, both paired with a contact", function(s)
			s:installed()
			set_delays(s, 15)
			s:standby_by_remote()
			s:advance(31000)
			s.pj:fault("reply_delay", { server = "pjlink", match = "INPT", ms = 4000 })
			local m = s:mark("press")
			s:proxy("ON")
			s:proxy("SET_INPUT", { INPUT = "1001" })
			local text = s:wait_outcome(m, "On", H.WINDOW.on + 15000)
			s:advance(H.SETTLE)
			-- the wake's first contact is the PJLink read, whose reply takes 4 s: the burst goes on until it is in
			s:expect_power_on(m, 1001, text, { delay = 15, answered_at = s:first_alive(m.t) + 4500 })
			local ons, changed = s:notified(m, "ON"), s:notified(m, "INPUT_CHANGED")
			assert.equal(1, #ons)
			assert(changed[1].t >= ons[1].t, "INPUT_CHANGED before the ON")
		end)

		case("Powered Off never fires for a boot whose Powered On did not", function(s)
			-- the wake's first contact is PJLink's answer, so ready is BOOT_SETTLE_MS (1 s, measured) after it: a settle
			-- that no cut can beat is lengthened here, the cut being made as soon as the boot is seen
			s:configure({ config = { BOOT_SETTLE_MS = 20000 } })
			s:installed()
			local m = press_on(s, 31000)
			-- cut as soon as the boot is seen, which is before ready (the wake takes the measured 42 s to the first
			-- answer, so no fixed time can do it)
			local seen = s:wait(function() return s:row("Power State") == "Starting" end, config.WAKE_WINDOW_MS, 50)
			assert(seen, "set-up: the boot was never seen")
			assert.are_not.equal("On", s:row("Power State"), "set-up: the boot was meant to be cut before ready")
			-- turned off before ready: the mains, since the remote's key now raises the power-off dialog first (as it
			-- does on the unit) and the dialog lets the boot finish
			s.pj:event("mains_off")
			s:advance(300000)
			assert.equal(0, s:fired(m, H.EVENT.powered_on), "Powered On")
			assert.equal(0, s:fired(m, H.EVENT.powered_off), "Powered Off for a boot that never fired Powered On")
			assert.same({}, s:notified(m, "INPUT_CHANGED"))
			assert.equal(1, s:fired(m, H.EVENT.on_failed), "Power On Failed")
		end)
	end)

	describe("the Off in the stretch between PJLink's first answer and 4660's (settling, #30)", function()
		-- The wake ends at PJLink's answer (42 s), 4660 opens later (58 s on the fake): an Off that comes at once finds no
		-- 4660 port. It waits for it, sends the standby once the port is there, never twice, then the OK.
		case("one OFF pressed as the On lands lands once: the toggle goes out once, after the port opened", function(s)
			s:installed()
			local m = press_on(s, 31000)
			s:wait_outcome(m, "On", H.WINDOW.on)
			assert.are_not.equal("on", s.pj:get("power"), "set-up: the unit's boot is not over, 4660 is not open yet")
			local m2 = s:mark("off")
			s:proxy("OFF")
			local text = s:wait_outcome(m2, "Off", H.WINDOW.off + config.OFF_K01_WAIT_MS)
			s:advance(H.SETTLE)
			s:expect_power_off(m2, text)
			-- (expect_power_off checked the one record, one standby, one OK, Powered Off once and no Power Off Failed)
			assert.equal(1, #s:notified(m2, "OFF"), "Control4 told OFF once")
		end)

		case("an OFF pressed twice while it waits is the same Off: one standby, one OK", function(s)
			s:installed()
			local m = press_on(s, 31000)
			s:wait_outcome(m, "On", H.WINDOW.on)
			local m2 = s:mark("off")
			s:proxy("OFF")
			s:advance(3000)
			s:proxy("OFF")
			local text = s:wait_outcome(m2, "Off", H.WINDOW.off + config.OFF_K01_WAIT_MS)
			s:advance(H.SETTLE)
			s:expect_power_off(m2, text)
		end)
	end)

	describe("PTA3: readiness", function()
		-- Fake ms from the press until Power State reads On, sampled every 50 ms.
		local function ready_after(s)
			local ok, took = s:wait(function() return s:row("Power State") == "On" end, 120000, 50)
			assert(ok, "never ready")
			return took
		end

		case("by default ready is v1's: a PJLink answer and BOOT_SETTLE_MS since the first contact", function(s)
			s:installed()
			local m = press_on(s)
			local took = ready_after(s)
			local first = s:first_alive(m.t) - m.t
			-- the wake's first contact is PJLink's own answer when PJLink answers first (it does, 41 to 43 s into the
			-- wake, before 4660), so the settle (1 s, measured) is what ends the wait; else the next poll's PJLink answer
			local after = math.max(config.BOOT_SETTLE_MS, config.POLL_TRANSITION_MS)
			assert(took >= first + config.BOOT_SETTLE_MS and took <= first + after + 500,
				"ready " .. took .. " ms after the press; the first contact was at " .. first)
		end)

		case("a projector found answering is ready at once (no settle)", function(s)
			local long = 30000   -- a settle no found projector may wait for
			s:configure({ config = { BOOT_SETTLE_MS = long } })
			s:projector()
			s:start({ dit = "DIT_ADDING" })
			s:identify(H.HOST, H.MAC)
			local ok, took = s:wait(function() return s:row("Power State") == "On" end, long + 20000, 50)
			assert(ok and took < long, "found projector ready after " .. tostring(took) .. " ms")
		end)

		case("with TVAPP_EVIDENCE on, 31 to 34 twice ends BOOTING at the second read, after a PJLink answer",
			function(s)
				local long = 30000   -- a settle that evidence must beat (the shipped 1 s is shorter than two polls)
				s:configure({ config = { TVAPP_EVIDENCE = true, BOOT_SETTLE_MS = long } })
				s:installed()
				s:standby_by_remote()
				s:advance(31000)
				s.pj:set("timing.resume.picture_s", 1)   -- the TV app is up almost with the ports
				local m = s:mark("press")
				s:proxy("ON")
				s:proxy("SET_INPUT", { INPUT = "1001" })
				local took = ready_after(s)
				local first = s:first_alive(m.t) - m.t
				assert(took < first + long, "ready after " .. took .. " ms: evidence did not end it before "
					.. "the settle (first contact " .. first .. ")")
				local answers, ready_at, pjlink_at = 0, m.t + took, nil
				for _, l in ipairs(s:pjlink_lines(m)) do
					if l.reply and l.at <= ready_at then
						pjlink_at = pjlink_at or l.at
						if l.line == "%1INPT ?" and l.reply:match("^%%1INPT=3[1-4]$") then answers = answers + 1 end
					end
				end
				assert(pjlink_at and pjlink_at <= ready_at, "ready before any PJLink answer")
				assert(answers >= config.TVAPP_CONFIRMS, "ready on " .. answers .. " answers of 31 to 34")
				local text = s:wait_outcome(m, "On", H.WINDOW.on)
				s:advance(H.SETTLE)
				s:expect_power_on(m, 1001, text)
			end)

		case("with TVAPP_EVIDENCE on and ERR3 for good (Default Source the Android home), the settle ends it", function(s)
			s:configure({ config = { TVAPP_EVIDENCE = true } })
			s:installed()
			s:standby_by_remote()
			s:advance(31000)
			s.pj:set("settings.default_source", "home")
			local m = s:mark("press")
			s:proxy("ON")
			s:proxy("SET_INPUT", { INPUT = "1001" })
			local took = ready_after(s)
			local first = s:first_alive(m.t) - m.t
			assert(took >= first + config.BOOT_SETTLE_MS, "ready " .. took .. " ms after the press, before the settle: ERR3 "
				.. "is no evidence")
			local text = s:wait_outcome(m, "On", H.WINDOW.on)
			s:advance(H.SETTLE)
			s:expect_power_on(m, 1001, text)
		end)

		case("PJLink held: 4660's rule ends the wait (BOOT_SETTLE_MS since the first up), the On is accepted", function(s)
			s:installed()
			s:standby_by_remote()
			s:advance(31000)
			s.pj:fault("holder", { hold_s = 30, gap_s = 0.1 })
			local m = s:mark("press")
			s:proxy("ON")
			s:proxy("SET_INPUT", { INPUT = "1001" })
			local took = ready_after(s)
			local first = s:first_alive(m.t) - m.t
			assert(took >= first + config.BOOT_SETTLE_MS, "ready " .. took .. " ms after the press, first contact " .. first)
			assert(took < config.BOOT_WINDOW_MS, "4660's rule waited for the whole boot window")
			local text = s:wait_outcome(m, "On", H.WINDOW.on)
			assert.matches(H.HHMM .. "On, HDMI 2: PJLink in use$", text)
			expect_on_accepted(s, m)
		end)
	end)

	describe("PTA4: a boot with a late TV app and lost sets lands within its window, by repeats", function()
		local function late_tv(s, opts)
			opts = opts or {}
			s:installed()
			set_delays(s, opts.delay, opts.input_delay)
			s:standby_by_remote()
			s:advance(31000)
			-- the TV app comes `picture_s` (25 s) after the driver's first contact, which is PJLink's: the wake reads PJLink
			-- and 4660 in turn, and the fake opens PJLink accept_s after the wake (42 s by default; 4660 comes later)
			local first_port_s = H.fixture_resume().accept_s
			s.pj:set("timing.resume.picture_s", first_port_s + (opts.picture_s or 25))
			s.pj:set("switches.input.from_android", "ignored")
			local m = s:mark("press")
			s:proxy("ON")
			s:proxy("SET_INPUT", { INPUT = tostring(opts.input or 1001) })
			return m
		end

		-- { at, kind = "read" | "set", answer } of the input traffic since m, in order
		local function input_traffic(s, m)
			local out = {}
			for _, l in ipairs(s:pjlink_lines(m)) do
				if l.line == "%1INPT ?" then
					out[#out + 1] = { at = l.at, kind = "read", answer = l.reply and l.reply:match("INPT=(%w+)") }
				elseif l.line:find("^%%1INPT 3[1-4]$") then
					out[#out + 1] = { at = l.at, kind = "set", code = l.line:match("(%d%d)$") }
				end
			end
			return out
		end

		case("the On lands by repeats; the first set waits step start + margin + Input Delay, each repeat the gap",
			function(s)
				local m = late_tv(s, { input_delay = 7 })
				local text = s:wait_outcome(m, "On", H.WINDOW.on)
				s:advance(H.SETTLE)
				s:expect_power_on(m, 1001, text, { max_sets = config.INPUT_TRIES_ON })
				local traffic = input_traffic(s, m)
				local sets = {}
				for _, e in ipairs(traffic) do
					if e.kind == "set" then sets[#sets + 1] = e end
				end
				assert(#sets >= 2, "the lost set was never repeated: " .. #sets .. " set(s)")
				-- the step starts at its fresh read, the first INPT ? after the unblank pair (the last AVMT line)
				local fresh
				for _, l in ipairs(s:pjlink_lines(m)) do
					if l.line:find("^%%1AVMT") then fresh = nil end
					if l.line == "%1INPT ?" and fresh == nil and l.at > 0 then fresh = l.at end
				end
				local step_start
				for _, e in ipairs(traffic) do
					if e.kind == "read" and e.at >= (fresh or 0) then step_start = e.at break end
				end
				assert(step_start, "no fresh read at the step's start")
				assert(sets[1].at >= step_start + config.INPUT_AFTER_READY_MS + 7000, "the first set at +" .. (sets[1].at - m.t)
					.. " ms, before the step's start (+" .. (step_start - m.t) .. ") + margin + Input Delay")
				for i = 2, #sets do
					assert(sets[i].at - sets[i - 1].at >= config.INPUT_RETRY_GAP_MS, "a repeat " .. (sets[i].at - sets[i - 1].at)
						.. " ms after the previous set")
				end
				assert(sets[#sets].at - sets[1].at <= config.INPUT_WINDOW_ON_MS, "a set after the window")
				assert(#sets <= config.INPUT_TRIES_ON)
				-- a set follows a disagreeing read; a repeat follows one that disagreed after the previous set
				for i, e in ipairs(traffic) do
					if e.kind == "set" then
						local read
						for j = i - 1, 1, -1 do
							if traffic[j].kind == "read" then read = traffic[j] break end
						end
						assert(read and read.answer ~= H.INPUT[1001].code, "a set at +" .. (e.at - m.t) .. " ms with no disagreeing "
							.. "read before it (" .. tostring(read and read.answer) .. ")")
					end
				end
				assert.equal(H.INPUT[1001].source, s.pj:get("source"))
				assert.equal(1, s:fired(m, H.EVENT.powered_on))
				assert.equal(0, s:fired(m, H.EVENT.on_failed))
			end)

		case("the hold read after the landing only reads: nothing is sent after it", function(s)
			local m = late_tv(s)
			local text = s:wait_outcome(m, "On", H.WINDOW.on)
			s:advance(config.INPUT_HOLD_MS + 20000)
			s:expect_power_on(m, 1001, text, { max_sets = config.INPUT_TRIES_ON })
			local traffic = input_traffic(s, m)
			local last_set
			for i, e in ipairs(traffic) do
				if e.kind == "set" then last_set = i end
			end
			assert(last_set and #traffic > last_set + 1, "no read after the last set")
			for i = last_set + 1, #traffic do
				assert.equal("read", traffic[i].kind)
				assert.equal(H.INPUT[1001].code, traffic[i].answer, "a read after the landing disagreed, nothing was resent")
			end
		end)

		case("a revert caught by the hold read ends the On failed input_reverted and sends nothing again", function(s)
			local m = late_tv(s, { picture_s = 6 })
			-- the first set meets the boot (the TV app is not up) and is lost; then the app comes and the next lands
			local sent = s:wait(function() return s:count(m, { kind = "rx", server = "pjlink", cmd = "INPT 32" }) >= 1 end,
				H.WINDOW.on, 20)
			assert(sent, "set-up: no set was sent")
			s.pj:set("switches.input.from_android", "switches")   -- the TV app is up soon: the next set lands
			local ok = s:wait(function() return s.pj:get("source") == "hdmi2" end, H.WINDOW.on, 20)
			assert(ok, "set-up: the input never switched")
			s:advance(config.INPUT_SETTLE_MS + 500)   -- after the read-back, before the hold read
			local sets = s:count(m, { kind = "rx", server = "pjlink", cmd = "INPT 32" })
			-- the projector (or a person) takes the screen back (a remote key is ignored while the unit boots)
			s.pj:set("source", "hdmi3")
			local text = s:wait_outcome(m, "On", H.WINDOW.on)
			s:advance(60000)
			assert.matches(H.HHMM .. "On: HDMI 2 not kept, now HDMI 3$", text)
			-- the projector is on (the text no longer says it): only the input failed
			assert.same({ "failed", "input_reverted" }, { on_record(s, m).result, on_record(s, m).reason })
			assert.equal("On", s:row("Power State"))
			assert.equal("on", s.pj:get("power"))
			assert.equal(1, s:fired(m, H.EVENT.on_failed), "Power On Failed")
			assert.equal(sets, s:count(m, { kind = "rx", server = "pjlink", cmd = "INPT 32" }), "set again after a revert")
			assert.equal(0, s:count(m, { kind = "rx", server = "pjlink", cmd = "INPT 31" }), "set back after a revert")
			assert.equal("hdmi3", s.pj:get("source"), "the driver switched it back")
		end)

		case("no set when the fresh read already shows the input (Default Source is the room's input)", function(s)
			s:installed()
			s:standby_by_remote()
			s:advance(31000)
			s.pj:set("settings.default_source", "hdmi2")
			local m = s:mark("press")
			s:proxy("ON")
			s:proxy("SET_INPUT", { INPUT = "1001" })
			local text = s:wait_outcome(m, "On", H.WINDOW.on)
			s:advance(H.SETTLE)
			s:expect_power_on(m, 1001, text)
			assert.equal(0, s:input_lines(m, 1001), "a set was sent although the fresh read showed HDMI 2")
		end)

		case("accepted ends at once, not at the release: PJLink held, the delay at 60 s", function(s)
			s:installed()
			set_delays(s, 60)
			s:standby_by_remote()
			s:advance(31000)
			s.pj:fault("holder", { hold_s = 30, gap_s = 0.1 })
			local m = s:mark("press")
			s:proxy("ON")
			s:proxy("SET_INPUT", { INPUT = "1001" })
			local text = s:wait_outcome(m, "On", H.WINDOW.on + 60000)
			local at = s:now()
			assert.matches(H.HHMM .. "On, HDMI 2: ", text)
			expect_on_accepted(s, m)
			s:advance(70000)
			local told = s:notified(m, "ON")[1]
			assert(told and told.t > at, "the accepted record waited for the release")
		end)

		case("failed ends at once, not at the release: the TV app never comes, the delay at 120 s", function(s)
			local m = late_tv(s, { picture_s = 900, delay = 120 })
			local text = s:wait_outcome(m, "On", H.WINDOW.on + 120000)
			local at = s:now()
			assert.matches(H.HHMM .. "On: HDMI 2 unconfirmed, %d+ tries", text)
			-- the projector is on for Control4 (the text no longer says it; the fake's own boot waits for the TV app):
			-- only the input failed
			assert.equal("failed", on_record(s, m).result)
			assert.equal("On", s:row("Power State"))
			assert.equal(1, s:fired(m, H.EVENT.on_failed), "Power On Failed")
			-- the hold goes on (the projector is on: TR2 cancels it for a leaving state, an OFF or a stop, not for a
			-- failed input): Control4 is told ON at the release, after the failure was reported
			local ok = s:wait(function() return #s:notified(m, "ON") > 0 end, 125000, 250)
			assert(ok, "the hold was never released")
			assert(s:notified(m, "ON")[1].t > at, "the failure waited for the release")
		end)
	end)

	describe("PTA5: the boot's PJLink thread", function()
		case("never two exchanges at once, none before a contact, a read per POLL_TRANSITION_MS, then polls", function(s)
			s:installed()
			set_delays(s, 15)
			local m = press_on(s)
			local text = s:wait_outcome(m, "On", H.WINDOW.on + 15000)
			s:advance(200000)
			s:expect_power_on(m, 1001, text, { delay = 15 })
			local first = s:first_alive(m.t)
			local lines = s:pjlink_lines(m)
			assert(#lines > 0)
			for i, l in ipairs(lines) do
				assert(l.at >= first, "a PJLink exchange at +" .. (l.at - m.t) .. " ms, before anything answered (+"
					.. (first - m.t) .. ")")
				if i > 1 then
					assert(l.at >= H.conn_end(lines[i - 1].c), "two PJLink exchanges at once at +" .. (l.at - m.t) .. " ms")
				end
			end
			-- the reads before ready, ready being when Power State first read On: the timing's "ready N s" from the press
			-- (beta 4: the row shows "told" in its place when the delay made them differ; the full text keeps both)
			local logs = s:timing_logs(m)
			local full = logs[#logs] and logs[#logs].full
			local ready = tonumber(tostring(full):match("ready (%d+) s"))
			assert(ready, "no ready in the timing: " .. tostring(full) .. " (row " .. tostring(s:row("Power-On Timing")) .. ")")
			local ready_at = m.t + ready * 1000
			-- Before the first contact the driver reads PJLink and 4660 in turn, a read a poll apart (PJLink refuses until it
			-- listens, which sends nothing); the first answer ends the wait.
			-- (a datagram, the unit's own %2POWR and %2LKUP 25.6 s into a wake, is a hint that polls at once, rate-capped)
			local function hinted(at)
				for _, d in ipairs(s.tap.datagrams) do
					if d.t and d.t <= at and at - d.t < 500 then return true end
				end
				return false
			end
			local probes, last_probe = 0, nil
			for i = m.conns + 1, #s.tap.list do
				local c = s.tap.list[i]
				if c.port == 4660 and c.at < first then
					if last_probe and not hinted(c.at) then
						assert(c.at - last_probe >= config.POLL_TRANSITION_MS - 5, "two 4660 probes " .. (c.at - last_probe)
							.. " ms apart while waking")
					end
					last_probe, probes = c.at, probes + 1
				end
			end
			assert(probes >= 1, "no look at 4660 before the first contact")
			local before, last_read = 0, nil
			for _, l in ipairs(lines) do
				if l.line == "%1INPT ?" and l.at < ready_at - 1000 then
					if last_read then
						assert(l.at - last_read >= config.POLL_TRANSITION_MS - 5, "two INPT ? " .. (l.at - last_read)
							.. " ms apart before ready")
					end
					last_read, before = l.at, before + 1
				end
			end
			assert(before == 0 or last_read, "reads before ready are polls a POLL_TRANSITION_MS apart")
			-- after the input step (the last set, its read-back and the hold read), only the 30 s polls
			local last_set = 0
			for _, l in ipairs(lines) do
				if l.line:find("^%%1INPT 3[1-4]$") then last_set = l.at end
			end
			local prev
			local released = s:notified(m, "ON")[1].t
			for _, l in ipairs(lines) do   -- (the one refresh read at the release is the next test's)
				if l.line == "%1INPT ?" and l.at > last_set + config.INPUT_HOLD_MS + config.INPUT_SETTLE_MS + 1000
					and math.abs(l.at - released) > config.FRESH_READ_MS + 100 then
					if prev then
						assert(l.at - prev >= config.POLL_ON_MS - 5, "polls " .. (l.at - prev) .. " ms apart after ready")
					end
					prev = l.at
				end
			end
			assert(prev, "no poll after the boot")
			assert.equal(0, s:count(m, { kind = "rx", server = "pjlink", cmd = "IRES ?" }), "an IRES read (PT9)")
		end)

		case("at most one refresh read at the release", function(s)
			s:installed()
			set_delays(s, 15)
			local m = press_on(s)
			s:wait_outcome(m, "On", H.WINDOW.on + 15000)
			local told = s:notified(m, "ON")[1]
			local n = 0
			for _, l in ipairs(s:pjlink_lines(m)) do
				if l.at > told.t - config.FRESH_READ_MS and l.at <= told.t then n = n + 1 end
			end
			assert(n <= 1, n .. " PJLink reads in the " .. config.FRESH_READ_MS .. " ms before the release")
		end)
	end)

	describe("PTA6: the Power-On Timing row", function()
		-- G3 and beta 4 (H4): the row keeps the stages that fit its field, by rank ("up" for the first answer, "told" in
		-- place of "ready" once a delay made them differ, the input), and is written again as each stage is reached;
		-- every stage (the TV app and PJLink too) is named, with its time, in the full text built with the row
		-- (texts.timing_log, the log's), and the last row keeps the first answer, told (or ready) and the input.
		case("names every stage reached with its time from the Wake-on-LAN, in time order", function(s)
			s:installed()
			set_delays(s, 15)
			local m = press_on(s)
			s:wait_outcome(m, "On", H.WINDOW.on + 15000)
			s:advance(H.SETTLE)
			local row = tostring(s:row("Power-On Timing"))
			local STAGES = { "answer", "PJLink", "TV app", "ready", "HDMI 2", "told" }
			local seen, rows = {}, {}
			local built = s:timing_logs(m)
			for _, e in ipairs(built) do
				local text = tostring(e.full)
				rows[#rows + 1] = text
				assert.matches("^Power%-On Timing: %d%d:%d%d wake: ", text)
				-- the stages of each row are listed in time order, whatever order they were marked in
				local last = -1
				for n in text:gmatch(" (%d+) s") do
					assert(tonumber(n) >= last, "stages out of time order: " .. text)
					last = tonumber(n)
				end
				for _, stage in ipairs(STAGES) do
					local n = tonumber(text:match(plain(stage) .. " (%d+) s"))
					if n then
						assert(seen[stage] == nil or seen[stage] == n, stage .. " changed its time: " .. text)
						seen[stage] = n
					end
				end
			end
			assert.equal(row, built[#built].row, "the row's last write")
			-- every row Composer was shown names each of its stages with the time of the full text (ordered by rank, not
			-- by time, so no order check here: the full text's above)
			local ROW_STAGE = { up = "answer", ready = "ready", told = "told", ["HDMI 2"] = "HDMI 2" }
			local shown, named = 0, 0
			for _, st in ipairs(s:stamped("UpdateProperty", m)) do
				if st.args[1] == "Power-On Timing" then
					local text = tostring(st.args[2])
					assert.matches("^%d%d:%d%d C4 ", text)
					shown = shown + 1
					for word, stage in pairs(ROW_STAGE) do
						local n = tonumber(text:match(" " .. plain(word) .. " (%d+)s"))
						if n then
							assert.equal(seen[stage], n, stage .. " in the row differs from the full text: " .. text)
							named = named + 1
						end
					end
				end
			end
			assert(shown > 0 and named >= shown, "no stage time checked in the rows written")
			local order = {}
			for i, stage in ipairs(STAGES) do
				assert(seen[stage], "no '" .. stage .. "' in any row written: " .. table.concat(rows, " | "))
				order[i] = seen[stage]
			end
			-- the last row: "HH:MM C4 up Ns told Ns HDMI 2 Ns" ("ready Ns" when told is ready)
			assert.equal(seen.answer, tonumber(row:match(" up (%d+)s")), "the last row keeps the first answer: " .. row)
			assert.equal(seen["HDMI 2"], tonumber(row:match(" HDMI 2 (%d+)s")), "the last row keeps HDMI 2: " .. row)
			if seen.told ~= seen.ready then
				assert.equal(seen.told, tonumber(row:match(" told (%d+)s")), "the last row keeps told: " .. row)
			else
				assert.equal(seen.ready, tonumber(row:match(" ready (%d+)s")), "the last row keeps ready: " .. row)
			end
			local first = math.floor((s:first_alive(m.t) - m.t) / 1000 + 0.5)
			assert.equal(first, order[1], "the first answer: " .. row)
			assert.equal(first + 15, order[6], "Control4 told: the first answer + 15 s: " .. row)
		end)

		case("reads the none text after every late init", function(s)
			s:installed()
			local m = press_on(s)
			s:wait_outcome(m, "On", H.WINDOW.on)
			assert.matches("^%d%d:%d%d C4 up ", tostring(s:row("Power-On Timing")))
			for _, how in ipairs({ "director", "update", "power" }) do
				s:restart(how, how == "update" and "DIT_UPDATING" or "DIT_STARTUP")
				assert.equal("No power-on seen yet", s:row("Power-On Timing"), how)
				s:settle("On")
			end
		end)
	end)

	describe("PTA7: one writer of the input", function()
		case("a SET_INPUT while the On runs folds into it: one record, one sequence, the later input wins", function(s)
			s:installed()
			local m = press_on(s)   -- ON, SET_INPUT HDMI 2
			s:advance(1000)
			s:proxy("SET_INPUT", { INPUT = "1002" })   -- HDMI 3, while the projector wakes
			local text = s:wait_outcome(m, "On", H.WINDOW.on)
			s:advance(H.SETTLE)
			s:expect_power_on(m, 1002, text)
			assert.equal(1, #s:last_actions(m), "one record: " .. table.concat(s:last_actions(m), " | "))
			assert.equal(0, s:input_lines(m, 1001), "the first input was sent although it was replaced")
			assert.equal("hdmi3", s.pj:get("source"))
		end)

		case("afterwards it is a lone one with V11's profile: its own record, at once, no pre-set wait", function(s)
			local m = held_boot(s, 60)   -- the input step has finished, the proxy ON still held
			local lone = s:mark("lone")
			s:proxy("SET_INPUT", { INPUT = "1002" })
			local text = s:wait_outcome(lone, "HDMI 3", H.WINDOW.input)
			assert.matches(H.HHMM .. "HDMI 3: landed in [%d%.]+ s$", text)
			local set = s:pjlink_lines(lone)[1]
			assert(set, "nothing sent")
			assert(set.at - lone.t < 2000, "the lone set waited " .. (set.at - lone.t)
				.. " ms: the power-on profile's pre-set wait")
			assert.equal(1, s:input_lines(lone, 1002), "one set")
			assert.equal(1, #s:last_actions(lone), "one record for the lone SET_INPUT")
			assert.same({}, s:outcomes(m, "On"), "the held On record stays held")
		end)
	end)
end)

describe("P18: finding and following the address, end to end (AFA2, AFA4 to AFA6)", function()
	-- The three reads a candidate gets (§7.4): one PJLink line each, no digest.
	local READS = { ["%1CLSS ?"] = true, ["%2SVER ?"] = true, ["%1INF2 ?"] = true }

	local function lkup_at(s, m)   -- when the unit's %2LKUP from its new address reached the controller
		for _, d in ipairs(s.tap.datagrams) do
			if d.t >= m.t and tostring(d.data):find("^%%2LKUP=") then return d.t end
		end
	end

	local function followed(s, m, max_ms)
		local ok = s:wait(function() return s:wrote_last_action("Followed to ", m) ~= nil end, max_ms, 10)
		assert(ok, "never followed; Status reads " .. tostring(s:row("Status")) .. ", Last Action "
			.. tostring(s:row("Last Action")))
		return s:wrote_last_action("Followed to ", m)
	end

	-- The first of the driver's contacts after m that found the old address silent or refused.
	local function first_silent(s, m, old)
		for i = m.conns + 1, #s.tap.list do
			local c = s.tap.list[i]
			local how = H.contact(c)
			if c.host == old and (how == "silent" or how == "refused") then return c.at end
		end
	end

	describe("AFA2: after the projector's address event a device ends at the new address with no click", function()
		case("with its %2LKUP: within CONFIRM_MS + SETTLE_MAX_MS of it, and every command lands at the new address",
			function(s)
				s:installed_armed()
				s:advance(40000)
				local m = s:mark("move")
				s:move(H.MOVED, { down_s = 3 })
				local lkup = lkup_at(s, m)
				assert.is_nil(lkup, "set-up: the LKUP must come after the link is back")
				s:advance(1)
				local done = followed(s, m, 60000)
				lkup = lkup_at(s, m)
				assert(lkup, "the fake never announced itself from the new address")
				assert(done - lkup <= config.CONFIRM_MS + config.SETTLE_MAX_MS, "followed " .. (done - lkup) .. " ms after the "
					.. "LKUP, over " .. (config.CONFIRM_MS + config.SETTLE_MAX_MS))
				assert.equal(H.MOVED, s.c4.network[H.NET].address, "the Network page")
				assert.equal(H.MOVED, s:row("Projector Address"))
				assert.equal(1, #s:writes(m), "one write of the Network page")
				assert.equal(H.MOVED, s:writes(m)[1].address)
				assert.truthy(s:wrote_last_action("Followed to " .. H.MOVED, m), "the follow's Last Action")
				-- beta 4's line names only the new address: the address record keeps the old one and the MAC
				local recs = s.surfaces[#s.surfaces].sf:address_history()
				local rec = recs[#recs]
				assert.same({ "followed", H.MOVED, H.HOST, mac_key(H.MAC) },
					{ rec and rec.what, rec and rec.address, rec and rec.was, rec and rec.mac and mac_key(rec.mac) })
				-- every command lands, at the new address (the unit answers nowhere else)
				s:advance(H.SETTLE)
				local key = s:mark("key")
				s:proxy("UP")
				s:expect_key(key, "up", s:wait_outcome(key, "Key Up", H.WINDOW.key))
				local input = s:mark("input")
				s:proxy("SET_INPUT", { INPUT = "1001" })
				s:expect_input(input, 1001, s:wait_outcome(input, "HDMI 2", H.WINDOW.input))
				local off = s:mark("off")
				s:proxy("OFF")
				local text = s:wait_outcome(off, "Off", H.WINDOW.off)
				s:advance(H.SETTLE)
				s:expect_power_off(off, text)
				assert.equal(1, #s:writes(m), "no second write")
			end)

		case("with no LKUP (an IP change the firmware does not announce): within that plus SEARCH_WINDOW_MS of the first "
			.. "silent contact, the search having found it", function(s)
			s:installed_armed()
			s:advance(40000)
			s.pj:set("switches.udp.lkup_on_address_change", false)
			local m = s:mark("move")
			s:move(H.MOVED, { down_s = 0 })
			local done = followed(s, m, 200000)
			assert.is_nil(lkup_at(s, m), "the fake announced itself")
			local silent = first_silent(s, m, H.HOST)
			assert(silent, "no silent contact at the old address")
			assert(done - silent <= config.CONFIRM_MS + config.SETTLE_MAX_MS + config.SEARCH_WINDOW_MS, "followed "
				.. (done - silent) .. " ms after the first silent contact")
			assert.equal(H.MOVED, s.c4.network[H.NET].address)
			local key = s:mark("key")
			s:advance(H.SETTLE)
			s:proxy("UP")
			s:expect_key(key, "up", s:wait_outcome(key, "Key Up", H.WINDOW.key))
		end)

		-- Amended 2026-12-06 (#77, docs/follow-enable-design.md §2.4 G-1, §6.1 FW2, §8 row P3): on the measured boot
		-- timeline (tests/fixtures/fake_projector.json, resume: the unit's %2LKUP at 25.6 s, PJLink's first answer at
		-- 42 s) the reads at the new address are refused until PJLink opens and are retried at VERIFY_RETRY_MS (10, 30
		-- and 90 s from the start of the window), so the follow comes from that %2LKUP (T1) or the wake's first search,
		-- never from its 100 s search, and the ON lands within FW2_ON_MS of the press. Beta 5 waited for the 100 s
		-- search: the ON landed at about 117 s, against WAKE_WINDOW_MS (120 s).
		local FW2_ON_MS = 75000

		case("the wake of FW2: moved in standby, a Control4 ON wakes it at its new address, follows inside the sequence",
			function(s)
				local boot = H.fixture_resume()
				assert.same({ 25.6, 42 }, { boot.notify_s, boot.accept_s }, "set-up: the fake boots on the measured timeline")
				s:installed_armed()
				s:standby_by_remote()
				s:advance(40000)
				local m = s:mark("move")
				s:move(H.MOVED)   -- the link is down for nobody: it moved in standby, silently
				s:advance(1000)
				local press = s:mark("press")
				s:proxy("ON")
				s:proxy("SET_INPUT", { INPUT = "1001" })
				local text = s:wait_outcome(press, "On", H.WINDOW.on)
				local landed = s:wrote_last_action(text, press)
				s:advance(H.SETTLE)
				-- (the wake keeps sending until the bound address answers as the projector: what the new address says is no
				-- evidence for the power machine until the ARP table has confirmed the write, AF26)
				s:expect_power_on(press, 1001, text, { answered_at = s:wrote_last_action("Followed", m) })
				assert.equal(1, #s:writes(m), "one write of the Network page")
				assert.equal(H.MOVED, s.c4.network[H.NET].address)
				assert.truthy(tostring(s:row("Last Action")):find("Followed", 1, true) or s:wrote_last_action("Followed", m),
					"no follow record")
				assert.equal(1, s:fired(m, H.EVENT.powered_on), "Powered On once")
				assert.equal(0, s:fired(m, H.EVENT.on_failed), "Power On Failed")
				assert.equal(1, #s:notified(press, "ON"), "the proxy ON once")
				-- G-1: the ON lands within 75 s of the press ...
				assert(landed and landed - press.t <= FW2_ON_MS, "the ON landed " .. tostring(landed and landed - press.t)
					.. " ms after the press, over " .. FW2_ON_MS .. " (" .. text .. ")")
				-- ... because the follow came from the boot's %2LKUP or the wake's first search: it was written before the
				-- second search was due (FOLLOW_WAKE_SEARCH_MS[2] after the wake began, which is the press or later)
				assert(lkup_at(s, press), "set-up: the unit never announced itself from its new address while booting")
				local wrote = s:writes(m)[1].t
				assert(wrote - press.t < config.FOLLOW_WAKE_SEARCH_MS[2], "the follow was written " .. (wrote - press.t)
					.. " ms after the press, at or after the wake's second search")
			end)
	end)

	describe("AFA5: a command that arrives between the move and the follow lands (FW29)", function()
		-- After a move whose LKUP comes at +3 s and a follow written at about +12 s and confirmed at about +14 s.
		local function moved(s)
			s:installed_armed()
			s:advance(40000)
			return s:mark("move")
		end

		local function nothing_early(s, m, confirmed)
			for _, ch in ipairs(s:changes(m)) do
				assert(ch.t >= confirmed, "a state-changing " .. ch.text .. " at +" .. (ch.t - m.t) .. " ms, before the "
					.. "confirmation at +" .. (confirmed - m.t))
			end
			assert.equal(0, s:fired(m, H.EVENT.on_failed), "Power On Failed")
			assert.equal(0, s:fired(m, H.EVENT.off_failed), "Power Off Failed")
			assert.equal(0, s:fired(m, H.EVENT.command_failed), "Command Failed")
			-- (beta 4's lines name only a reason's phrase: the records say what was refused or failed, and why)
			for _, r in ipairs(s:records(m)) do
				assert(r.reason ~= "identity_held", "an identity refusal: " .. tostring(r.text))
				assert(r.result ~= "refused", tostring(r.text))
				assert(r.result ~= "failed", tostring(r.text))
			end
		end

		case("an OFF 100 ms after the move (the old address silent, the LKUP on its way) waits and lands", function(s)
			local m = moved(s)
			s:move(H.MOVED, { down_s = 3 })
			s:advance(100)
			local off = s:mark("off")
			s:proxy("OFF")
			local text = s:wait_outcome(off, "Off", H.WINDOW.off)
			s:advance(H.SETTLE)
			local confirmed = s:wrote_last_action("Followed", m)
			assert(confirmed, "no follow")
			nothing_early(s, m, confirmed)
			assert.is_true(H.off_landed(text), text)
			assert.equal(1, s:off_lines(off), "the off was sent once")
			assert.equal(H.off_state(), s.pj:get("power"))
			assert.equal(1, #s:notified(m, "OFF"), "proxy OFF once")
			assert.equal(1, s:fired(m, H.EVENT.powered_off), "Powered Off once")
		end)

		case("an input while a candidate is being read waits and lands at the new address", function(s)
			local m = moved(s)
			s:move(H.MOVED, { down_s = 3 })
			s:advance(6000)   -- the LKUP is heard, the three reads are being made
			local input = s:mark("input")
			s:proxy("SET_INPUT", { INPUT = "1001" })
			local text = s:wait_outcome(input, "HDMI 2", H.WINDOW.input)
			s:advance(H.SETTLE)
			local confirmed = s:wrote_last_action("Followed", m)
			assert(confirmed, "no follow")
			nothing_early(s, m, confirmed)
			s:expect_input(input, 1001, text)
		end)

		case("a key in the confirmation window (after the write, before the ARP table agrees) waits and lands", function(s)
			local m = moved(s)
			s:move(H.MOVED, { down_s = 3 })
			s:wait(function() return #s:writes(m) > 0 end, 60000, 10)
			assert.is_nil(s:wrote_last_action("Followed", m), "set-up: the write must come before the confirmation")
			local key = s:mark("key")
			s:proxy("UP")
			local text = s:wait_outcome(key, "Key Up", H.WINDOW.key)
			s:advance(H.SETTLE)
			local confirmed = s:wrote_last_action("Followed", m)
			assert(confirmed, "no follow")
			nothing_early(s, m, confirmed)
			s:expect_key(key, "up", text)
		end)

		-- A silent move (no LKUP), and the OFF is the first thing the driver tries at the old address. The Off's
		-- fresh read meets the first silence before anything was sent, which is a possible outage (power_evidence's
		-- outage_check, address-follow T3 and FW29): the search starts, the Off waits on when_settled, and it goes to
		-- the address the follow left. It never ends "already off" for a projector that is running.
		case("an OFF as the first contact after a SILENT move lands at the new address", function(s)
			s:installed_armed()
			s:advance(40000)
			s.pj:set("switches.udp.lkup_on_address_change", false)
			s:move(H.MOVED, { down_s = 0 })
			s:advance(100)
			local off = s:mark("off")
			s:proxy("OFF")
			local text = s:wait_outcome(off, "Off", 200000)
			s:advance(H.SETTLE + 60000)
			assert.is_true(H.off_landed(text), text)
			assert.equal(1, s:off_lines(off), "the off was sent once, to the new address")
			assert.equal(H.off_state(), s.pj:get("power"), "the projector is off")
			assert.equal(H.MOVED, s.c4.network[H.NET].address)
		end)
	end)

	describe("AFA6: a follow raises no Attention item, no Needs Attention event and no power event, writes no awol.seen",
		function()
			case("the whole follow, sampled every 250 ms", function(s)
				s:installed_armed()
				s:advance(60000)
				local m = s:mark("move")
				local seen = tostring(s.c4.persist["awol.seen"])
				s:move(H.MOVED, { down_s = 3 })
				local attention, status = {}, {}
				for _ = 1, 160 do
					s:advance(250)
					attention[#attention + 1] = tostring(s:row("Attention"))
					if s:row("Power State") ~= "On" then status[#status + 1] = tostring(s:row("Power State")) end
				end
				assert.truthy(s:wrote_last_action("Followed", m), "no follow")
				for _, a in ipairs(attention) do assert.equal("None", a, "an Attention item during the follow") end
				assert.same({}, status, "the power state left On during the follow")
				for _, id in ipairs({ H.EVENT.powered_on, H.EVENT.powered_off, H.EVENT.on_outside, H.EVENT.off_outside,
					H.EVENT.needs_attention, H.EVENT.attention_cleared }) do
					assert.equal(0, s:fired(m, id), "event " .. id .. " fired")
				end
				assert.same({}, s:notified(m, "ON"), "a proxy ON")
				assert.same({}, s:notified(m, "OFF"), "a proxy OFF")
				for _, st in ipairs(s:stamped("PersistSetValue", m)) do
					assert.are_not.equal("awol.seen", st.args[1], "awol.seen written during a follow (AF27)")
				end
				assert.equal(seen, tostring(s.c4.persist["awol.seen"]))
				assert.same({}, s:changes(m), "a follow sends the projector nothing that changes it")
			end)
		end)

	describe("AFA4 and AC6: adoption and follow send nothing but the three reads; no digest before the confirmation",
		function()
			local PASSWORD = "TEST-PASSWORD-NOT-REAL"

			case("an adoption: before its write only the three reads, no digest; nothing ever changes the projector", function(s)
				s:projector()
				s:configure(H.ARMED)
				s:start({ dit = "DIT_ADDING" })
				local m = s:mark("start")
				local ok = s:wait(function() return #s:writes(m) > 0 end, 180000, 100)
				assert(ok, "never adopted; Status reads " .. tostring(s:row("Status")))
				local wrote = s:writes(m)[1].t
				for _, l in ipairs(s:pjlink_lines(m)) do
					if l.at < wrote then
						assert(READS[l.line], "a PJLink line before the write that is no standard read: " .. l.line)
						assert.is_false(l.digest, "a digest before the write")
					end
				end
				s:advance(600000)
				assert.same({}, s:changes(m), "adoption changed the projector")
				assert.equal(1, #s:writes(m))
				assert.equal(H.HOST, s.c4.network[H.NET].address)
				assert.equal(H.HOST, s:row("Projector Address"))
				assert.same({}, s.c4.calls_to("NetConnect"), "AF-D1: no NetConnect")
			end)

			case("a password-protected adoption: only the harmless read, no digest; nothing adopted, offered", function(s)
				s:projector({ set = { ["settings.password"] = PASSWORD } })
				s:configure(H.ARMED)
				s:start({ dit = "DIT_ADDING", properties = { ["PJLink Password"] = PASSWORD } })
				local m = s:mark("start")
				s:advance(300000)
				assert.equal(0, #s:writes(m), "adopted a projector it could not check")
				-- G2 (V5 amended, docs/projector-driver-design.md §11): a greeting the driver declines carries only the
				-- harmless read, with no digest, so nothing of the password goes anywhere
				for _, l in ipairs(s:pjlink_lines(m)) do
					assert.same({ "%1CLSS ?", false }, { l.line, l.digest }, "a line to a candidate that asks for a password")
				end
				assert.truthy(tostring(s:row("Status")):find(H.HOST .. " has a password: type it", 1, true),
					s:row("Status"))
				-- one answer: its address, its MAC and its class's word (beta 4's "password": set there, not checked)
				assert.truthy(tostring(s:row("Found Projectors")):find("^" .. plain(H.HOST) .. " .- password$"),
					s:row("Found Projectors"))
				assert.same({}, s:changes(m))
			end)

			case("a follow with a password set: no digest to the new address until the ARP table has confirmed it", function(s)
				s:projector({ set = { ["settings.password"] = PASSWORD } })
				s:configure(H.ARMED)
				s:start({ dit = "DIT_ADDING", properties = { ["PJLink Password"] = PASSWORD } })
				s:identify(H.HOST, H.MAC)
				s:settle("On")
				s:advance(40000)
				local m = s:mark("move")
				s:move(H.MOVED, { down_s = 3 })
				-- a read at the bound address made while the written address is unconfirmed (Test Connection is one):
				-- the transport must answer no authentication seed there, so no digest can reach a host that may be forged
				assert(s:wait(function() return #s:writes(m) > 0 end, 60000, 10), "the follow never wrote")
				s:advance(200)
				s:action("TestConnection")
				local done = followed(s, m, 100000)
				s:advance(60000)
				local digests, plain_lines = 0, 0
				for _, l in ipairs(s:pjlink_lines(m)) do
					if l.at < done then
						assert.is_false(l.digest, "a digest at +" .. (l.at - m.t) .. " ms (" .. l.line .. ") before the confirmation at +"
							.. (done - m.t))
						assert(READS[l.line] or l.line:find("%?$"), "a line that is no read before the confirmation: " .. l.line)
						plain_lines = plain_lines + 1
					elseif l.digest then
						digests = digests + 1
					end
				end
				assert(digests > 0, "the digest never came back after the confirmation")
				assert.same({}, s:changes(m))
			end)

			case("a follow: until the write only the three reads reach the new address, and no line changes the projector",
				function(s)
					s:installed_armed()
					s:advance(40000)
					local m = s:mark("move")
					s:move(H.MOVED, { down_s = 3 })
					local done = followed(s, m, 60000)
					local wrote = s:writes(m)[1].t
					for _, l in ipairs(s:pjlink_lines(m)) do
						if l.at < wrote and l.c.host == H.MOVED then
							assert(READS[l.line], "a PJLink line at the candidate before the write: " .. l.line)
							assert.is_false(l.digest)
						end
					end
					for _, c in ipairs(s.tap.list) do
						if c.port == 4660 and c.host == H.MOVED then
							assert(c.at >= done, "a 4660 connection to the candidate before its confirmation")
						end
					end
					assert.same({}, s:changes(m))
				end)
		end)
end)

describe("P18: the audio frame end to end (ARA1 to ARA4; AUDIO_FRAME on only inside these cases)", function()
	local AUDIO = { config = { AUDIO_FRAME = true } }

	-- A working installation with the audio frame declared.
	local function audio_installed(s)
		s:configure(AUDIO)
		s:installed()
	end

	-- The volume or mute records since m: "Vol up: 3 steps accepted", "Mute on: stored, sound not read".
	local function audio_records(s, m, what)
		local out = {}
		for _, text in ipairs(s:last_actions(m)) do
			if text:find(H.HHMM .. what .. "[: ]") then out[#out + 1] = text end
		end
		return out
	end

	describe("ARA1: one record per volume run, ramps end by their bounds, a step is never repeated", function()
		case("three steps inside VOL_BURST_MS of each other are one record, written when the run ends", function(s)
			audio_installed(s)
			local m = s:mark("steps")
			for _ = 1, 3 do
				s:proxy("PULSE_VOL_UP", { OUTPUT = 4000 })
				s:advance(200)
			end
			s:advance(config.VOL_BURST_MS - 600)
			assert.same({}, audio_records(s, m, "Vol"), "a record before the run ended")
			s:advance(5000)
			local records = audio_records(s, m, "Vol")
			assert.equal(1, #records, table.concat(s:last_actions(m), " | "))
			assert.matches(H.HHMM .. "Vol up: 3 steps accepted$", records[1])
			assert.equal(3, s:frames(m, "vol_up"), "one frame a step")
			assert.equal(3, s.pj:count({ action = "key:vol_up", since = m.seq }), "one injection a step")
			assert.equal(23, s.pj:get("volume"))
			assert.same({}, s:unexpected(m, { function(ch)
				return (ch.kind == "chunk" and ch.frame == "vol_up")
					or (ch.kind == "exec" and (ch.action == "key:vol_up" or tostring(ch.action):find("^volume:") ~= nil
						or tostring(ch.action):find("^notify:") ~= nil))
			end }))
		end)

		case("steps more than VOL_BURST_MS apart, or in two directions, are separate records", function(s)
			audio_installed(s)
			local m = s:mark("steps")
			s:proxy("PULSE_VOL_UP", { OUTPUT = 4000 })
			s:advance(config.VOL_BURST_MS + 2000)
			s:proxy("PULSE_VOL_UP", { OUTPUT = 4000 })
			s:advance(config.VOL_BURST_MS + 2000)
			s:proxy("PULSE_VOL_DOWN", { OUTPUT = 4000 })
			s:advance(config.VOL_BURST_MS + 2000)
			local records = audio_records(s, m, "Vol")
			assert.equal(3, #records, table.concat(s:last_actions(m), " | "))
			assert.matches("Vol up: 1 step accepted$", records[1])
			assert.matches("Vol up: 1 step accepted$", records[2])
			assert.matches("Vol down: 1 step accepted$", records[3])
		end)

		case("a ramp ends at a STOP_VOL_*, once, with its steps in one record", function(s)
			audio_installed(s)
			local m = s:mark("ramp")
			s:proxy("START_VOL_UP", { OUTPUT = 4000 })
			s:advance(600)
			s:proxy("STOP_VOL_UP", { OUTPUT = 4000 })
			local stopped = s:mark("stopped")
			s:advance(5000)
			local records = audio_records(s, m, "Vol")
			assert.equal(1, #records, table.concat(s:last_actions(m), " | "))
			assert.matches(H.HHMM .. "Vol up: %d+ steps accepted$", records[1])
			assert(s:frames(stopped, "vol_up") <= 1, "pressed again after the release")
			assert.equal(s:frames(m, "vol_up"), s.pj:count({ action = "key:vol_up", since = m.seq }))
		end)

		case("a ramp nobody stops ends at the first of VOL_HOLD_MAX_MS and VOL_HOLD_MAX_STEPS", function(s)
			audio_installed(s)
			local m = s:mark("ramp")
			s:proxy("START_VOL_DOWN", { OUTPUT = 4000 })
			s:advance(config.VOL_HOLD_MAX_MS + 8000)
			local records = audio_records(s, m, "Vol")
			assert.equal(1, #records, table.concat(s:last_actions(m), " | "))
			local n = tonumber(records[1]:match("Vol down: (%d+) steps accepted$"))
			assert(n and n >= 1 and n <= config.VOL_HOLD_MAX_STEPS, records[1])
			assert.equal(n, s:frames(m, "vol_down"), "the steps the record counts are the frames sent")
			assert(s:frames(m, "vol_down") <= config.VOL_HOLD_MAX_STEPS)
			local before = s:frames(m, "vol_down")
			s:advance(30000)
			assert.equal(before, s:frames(m, "vol_down"), "the ramp went on after its cap")
		end)

		case("a ramp ends with the projector's OFF: the run is closed first, one record, nothing pressed after", function(s)
			audio_installed(s)
			local m = s:mark("ramp")
			s:proxy("START_VOL_UP", { OUTPUT = 4000 })
			s:advance(300)
			local at_off = s:mark("off")
			s:proxy("OFF")
			local off = s:wait_outcome(m, "Off", H.WINDOW.off)
			s:advance(H.SETTLE)
			local records = audio_records(s, m, "Vol")
			assert.equal(1, #records, table.concat(s:last_actions(m), " | "))
			local all = s:last_actions(m)
			assert.matches(H.HHMM .. "Vol up: ", all[1], "the volume record comes before the Off's")
			assert.matches(H.HHMM .. "Off: landed", off)
			-- the ramp ended by the OFF itself (the halt's reason, "off"), not at its own cap while the projector still ran
			local run
			for _, r in ipairs(s:records(m)) do
				if r.cmd == "volume" then run = r end
			end
			assert(run and run.detail, "no volume record")
			assert.equal("off", run.detail.ended, "the ramp did not end with the OFF")
			assert(s:frames(at_off, "vol_up") <= 1, s:frames(at_off, "vol_up") .. " volume steps after the OFF was ordered")
			local pressed = s:frames(m, "vol_up")
			s:advance(60000)
			assert.equal(pressed, s:frames(m, "vol_up"))
		end)

		case("a step whose acknowledgement is lost is pressed once and never repeated", function(s)
			audio_installed(s)
			s.pj:fault("lose_reply", { server = "k01", match = "volume_up", ["then"] = "keep" })
			local m = s:mark("step")
			s:proxy("PULSE_VOL_UP", { OUTPUT = 4000 })
			s:advance(config.VOL_BURST_MS + config.K01_REPLY_MS + 10000)
			local records = audio_records(s, m, "Vol")
			assert.equal(1, #records, table.concat(s:last_actions(m), " | "))
			assert.truthy(records[1]:find("no reply; no resend", 1, true), records[1])
			assert.equal(1, s:frames(m, "vol_up"), "the step was written more than once")
			assert.equal(1, s.pj:count({ action = "key:vol_up", since = m.seq }), "and pressed more than once")
		end)

		case("a ramp whose acknowledgement is lost ends at the failure, once, never pressed again", function(s)
			audio_installed(s)
			s.pj:fault("lose_reply", { server = "k01", match = "volume_down", ["then"] = "keep" })
			local m = s:mark("ramp")
			s:proxy("START_VOL_DOWN", { OUTPUT = 4000 })
			s:advance(config.VOL_HOLD_MAX_MS + config.K01_REPLY_MS + 10000)
			local records = audio_records(s, m, "Vol")
			assert.equal(1, #records, table.concat(s:last_actions(m), " | "))
			assert.truthy(records[1]:find("no reply; no resend", 1, true), records[1])
			assert.equal(1, s:frames(m, "vol_down"), "the step of a ramp was written again after a lost reply")
			assert.equal(1, s.pj:count({ action = "key:vol_down", since = m.seq }))
		end)

		case("a step whose reply comes 8 s late is pressed once", function(s)
			audio_installed(s)
			s.pj:fault("reply_delay", { server = "k01", match = "volume_up", ms = 8000 })
			local m = s:mark("step")
			s:proxy("PULSE_VOL_UP", { OUTPUT = 4000 })
			s:advance(60000)
			assert.equal(1, s:frames(m, "vol_up"))
			assert.equal(1, s.pj:count({ action = "key:vol_up", since = m.seq }))
			assert.equal(1, #audio_records(s, m, "Vol"), table.concat(s:last_actions(m), " | "))
		end)

		case("a mute is one record", function(s)
			audio_installed(s)
			local m = s:mark("mute")
			s:proxy("MUTE_ON", { OUTPUT = 4000 })
			s:advance(10000)
			local records = audio_records(s, m, "Mute")
			assert.equal(1, #records, table.concat(s:last_actions(m), " | "))
			assert.matches(H.HHMM .. "Mute on: stored, sound not read$", records[1])
			assert.equal("accepted", (s:record_of(records[1], m) or {}).result)
			assert.equal(true, s.pj:get("muted"))
			assert.equal(1, s:count(m, { kind = "rx", server = "pjlink", cmd = "AVMT 21" }), "one AVMT 21")
		end)

		case("volume and mute are refused while the projector is off, with one record each, nothing sent", function(s)
			s:configure(AUDIO)
			s:installed()
			s:standby_by_remote()
			local m = s:mark("off")
			s:proxy("PULSE_VOL_UP", { OUTPUT = 4000 })
			s:proxy("MUTE_ON", { OUTPUT = 4000 })
			s:advance(10000)
			assert.same({}, s:changes(m), "nothing may reach a projector in standby")
			assert.equal(2, #s:last_actions(m), table.concat(s:last_actions(m), " | "))
			assert.equal(0, #s:notified(m, "MUTE_CHANGED"))
		end)
	end)

	describe("ARA2: MUTE_CHANGED only after a discrete mute written and read back equal, never VOLUME_LEVEL_CHANGED",
		function()
			case("MUTE_ON and MUTE_OFF are each told once, after their read-back", function(s)
				audio_installed(s)
				local m = s:mark("mute")
				s:proxy("MUTE_ON", { OUTPUT = 4000 })
				s:advance(10000)
				s:proxy("MUTE_OFF", { OUTPUT = 4000 })
				s:advance(10000)
				local told = s:notified(m, "MUTE_CHANGED")
				assert.equal(2, #told, "MUTE_CHANGED twice")
				assert.equal(true, told[1].args[3].MUTE)
				assert.equal(false, told[2].args[3].MUTE)
				assert.equal(4000, told[1].args[3].output)
			end)

			case("the toggle key and the remote's mute are never told", function(s)
				audio_installed(s)
				local m = s:mark("toggle")
				s:proxy("MUTE_TOGGLE", { OUTPUT = 4000 })
				s:advance(10000)
				s.pj:key("mute")   -- a change made outside Control4
				s:advance(config.POLL_ON_MS + 10000)
				assert.same({}, s:notified(m, "MUTE_CHANGED"))
				assert.equal(1, s:frames(m, "mute_key"), "the toggle key once")
				assert.equal(1, #audio_records(s, m, "Mute"), table.concat(s:last_actions(m), " | "))
			end)

			case("steps and SET_VOLUME_LEVEL never tell a level; the level command is refused", function(s)
				audio_installed(s)
				local m = s:mark("volume")
				s:proxy("PULSE_VOL_UP", { OUTPUT = 4000 })
				s:advance(3000)
				s:proxy("SET_VOLUME_LEVEL", { LEVEL = "30", OUTPUT = 4000 })
				s:advance(3000)
				assert.same({}, s:notified(m, "VOLUME_LEVEL_CHANGED"))
				assert.equal(21, s.pj:get("volume"), "the one step, and no level command")
				local refused = s:outcomes(m, "Unsupported")
				assert.equal(1, #refused, table.concat(s:last_actions(m), " | "))
			end)

			case("a mute whose read-back disagrees is not told (the projector stores another value)", function(s)
				audio_installed(s)
				s.pj:set("switches.pjlink.avmt_initial", "11")
				local m = s:mark("mute")
				s.pj:fault("lose_reply", { server = "pjlink", match = "AVMT 21", ["then"] = "fin" })
				s:proxy("MUTE_ON", { OUTPUT = 4000 })
				s:advance(60000)
				-- written (the line reached the projector), its reply lost: the read-back decides what Control4 hears
				local written = s:count(m, { kind = "rx", server = "pjlink", cmd = "AVMT 21" })
				assert(written >= 1)
				local told = s:notified(m, "MUTE_CHANGED")
				for _, st in ipairs(told) do
					assert.equal(true, st.args[3].MUTE, "told a state the read-back did not show")
				end
			end)
		end)

	describe("ARA3: mute and blank never interleave", function()
		-- The AVMT lines of the driver, in order, as "set 11" and "read".
		local function avmt_sequence(s, m)
			local out = {}
			for _, l in ipairs(s:pjlink_lines(m)) do
				local set = l.line:match("^%%1AVMT (%d%d)$")
				if set then
					out[#out + 1] = "set " .. set
				elseif l.line == "%1AVMT ?" then
					out[#out + 1] = "read " .. tostring(l.reply and l.reply:match("AVMT=(%w+)"))
				end
			end
			return out
		end

		-- Every set is followed by its own read-back before any other set (one sequence at a time): no set may meet
		-- another set with no read between them.
		local function never_interleaved(seq)
			for i = 1, #seq - 1 do
				assert(not (seq[i]:find("^set") and seq[i + 1]:find("^set")), "a set (" .. seq[i + 1] .. ") inside another "
					.. "sequence's set-to-read-back window: " .. table.concat(seq, ", "))
			end
			assert(not (seq[#seq] or ""):find("^set"), "a sequence ended on its set: " .. table.concat(seq, ", "))
		end

		case("a blank, then a mute in the same millisecond: both records right, one sequence at a time", function(s)
			audio_installed(s)
			local m = s:mark("both")
			s:command("Picture Blank", { State = "On" })
			s:proxy("MUTE_ON", { OUTPUT = 4000 })
			s:advance(60000)
			never_interleaved(avmt_sequence(s, m))
			local blank, mute = audio_records(s, m, "Blank"), audio_records(s, m, "Mute")
			assert.equal(1, #blank, table.concat(s:last_actions(m), " | "))
			assert.equal(1, #mute, table.concat(s:last_actions(m), " | "))
			assert.matches("Blank On: landed", blank[1])
			assert.matches("Mute on: stored, sound not read", mute[1])
			assert.equal("accepted", (s:record_of(mute[1], m) or {}).result)
			assert.equal(1, s:count(m, { kind = "rx", server = "pjlink", cmd = "AVMT 11" }))
			assert.equal(1, s:count(m, { kind = "rx", server = "pjlink", cmd = "AVMT 21" }))
		end)

		case("a mute, then a blank in the same millisecond: both records right, one sequence at a time", function(s)
			audio_installed(s)
			local m = s:mark("both")
			s:proxy("MUTE_ON", { OUTPUT = 4000 })
			s:command("Picture Blank", { State = "On" })
			s:advance(60000)
			never_interleaved(avmt_sequence(s, m))
			assert.equal(1, #audio_records(s, m, "Blank"), table.concat(s:last_actions(m), " | "))
			assert.equal(1, #audio_records(s, m, "Mute"), table.concat(s:last_actions(m), " | "))
			assert.equal(1, #s:notified(m, "MUTE_CHANGED"), "the mute was told once")
		end)

		case("a blank 50 ms into a mute's set-to-read-back window (its reply 400 ms late) waits for the mute's read-back",
			function(s)
				audio_installed(s)
				s.pj:fault("reply_delay", { server = "pjlink", match = "AVMT", ms = 400 })
				local m = s:mark("both")
				s:proxy("MUTE_ON", { OUTPUT = 4000 })
				s:advance(50)
				s:command("Picture Blank", { State = "On" })
				s:advance(90000)
				never_interleaved(avmt_sequence(s, m))
				assert.equal(1, #audio_records(s, m, "Blank"), table.concat(s:last_actions(m), " | "))
				assert.equal(1, #audio_records(s, m, "Mute"), table.concat(s:last_actions(m), " | "))
				assert.equal(1, #s:notified(m, "MUTE_CHANGED"), "the mute was read back before the blank touched the value")
			end)

		case("a mute 50 ms into a blank's set-to-read-back window waits for the blank's read-back", function(s)
			audio_installed(s)
			s.pj:fault("reply_delay", { server = "pjlink", match = "AVMT", ms = 400 })
			local m = s:mark("both")
			s:command("Picture Blank", { State = "On" })
			s:advance(50)
			s:proxy("MUTE_ON", { OUTPUT = 4000 })
			s:advance(90000)
			never_interleaved(avmt_sequence(s, m))
			assert.equal(1, #audio_records(s, m, "Blank"), table.concat(s:last_actions(m), " | "))
			assert.matches("Blank On: landed", audio_records(s, m, "Blank")[1])
			assert.equal(1, #audio_records(s, m, "Mute"), table.concat(s:last_actions(m), " | "))
		end)

		case("a Toggle of the laser from an unknown stored state refuses blank_unknown and writes nothing", function(s)
			s:configure(AUDIO)
			s:projector()
			s.pj:set("avmt_stored", "21")   -- the stored value a mute left; this runtime never saw a blank state
			s:start({ dit = "DIT_ADDING" })
			s:identify(H.HOST, H.MAC)
			s:settle("On")
			local m = s:mark("toggle")
			s:command("Picture Blank", { State = "Toggle" })
			s:advance(20000)
			assert.same({}, s:changes(m), "a Toggle of an unknown state sent something")
			local text = audio_records(s, m, "Blank")[1]
			assert(text, table.concat(s:last_actions(m), " | "))
			assert.truthy(text:find("Toggle", 1, true), text)
			assert.is_nil(text:find("landed", 1, true), text)
		end)
	end)

	describe("ARA4: the new 4660 frames' lost acknowledgements never mark the server mute", function()
		case("volume steps nobody acknowledges leave 4660 usable: a key goes over it while PJLink is held", function(s)
			audio_installed(s)
			s.pj:set("switches.k01.ack_volume", false)
			local m = s:mark("steps")
			for _ = 1, config.K01_MUTE_LIMIT + 2 do
				s:proxy("PULSE_VOL_UP", { OUTPUT = 4000 })
				s:advance(config.VOL_BURST_MS + config.K01_REPLY_MS + 2000)
			end
			assert.equal(config.K01_MUTE_LIMIT + 2, s:frames(m, "vol_up"), "every step was written once")
			assert.equal(false, config.K01_AUDIO_COUNTS_TOWARD_MUTE)
			s.pj:fault("holder", { hold_s = 30, gap_s = 0.1 })
			s:advance(1000)
			local key = s:mark("key")
			s:proxy("UP")
			local ok = s:wait(function() return s:frames(key, "key_up") > 0 end, 5000, 50)
			assert(ok, "no 4660 key frame within 5 s: the server was marked mute by the volume frames")
			s:expect_key(key, "up", s:wait_outcome(key, "Key Up", H.WINDOW.key))
		end)
	end)
end)
