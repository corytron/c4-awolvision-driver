-- AWOL Vision LTV-3500 Pro driver: the DriverWorks entry points and the
-- wiring of the modules under projector/ (docs/v1-design.md section 4.18).
-- No device logic lives here: every decision is a module's, and this file
-- builds the objects, hands each the DriverWorks calls it needs through its
-- ctx (section 4.1), routes the entry points to them, and puts together what
-- Composer shows from what they report (Status, Attention, Control Ports).
--
-- Wired the way the owner's Modern Forms skeleton was
-- (corytron/c4-modernforms-driver, src/modernforms_fan/driver.lua at its
-- scaffold, 8c47453): the DriverWorks entry points go through
-- common/dispatch.lua, the log through common/log.lua, and the dev loop hooks
-- in as it does in that project's fan driver: a guarded require of
-- common/devloop.lua, which only a dev build ships, a Dev Server property
-- handler, and the loop started last in late init. From the Hue project
-- (corytron/c4-hue-driver at 215821c, its security review of 2026-11-13,
-- I-4 to I-6) come the build kind: a dev build's Driver Version reads
-- "<build>-dev", a release build never loads the dev loop, even a copy an
-- earlier dev build left behind, and a release build locks Composer's Lua
-- command window.
--
-- The loop's reload runs OnDriverDestroyed, this file again, then
-- OnDriverInit and OnDriverLateInit("DIT_UPDATING"), so all of this may run
-- twice in one Lua state: handlers are registered at load into the fresh
-- dispatch module, every object is built anew at each late init (a late init
-- run again stops the objects of the one before), and every timer armed here
-- is cancelled in OnDriverDestroyed.
--
-- UpdateProperty, SetTimer and GetDriverConfigInfo are not safe before
-- OnDriverLateInit; AllowExecute, AddVariable and GetVersionInfo are
-- [verified: API 22_miscellaneous/_25.2-SafeUsageTable.md, _2-AllowExecute.md].
-- Nothing is sent to the projector at add, start-up, restart, update or
-- delete (V20, AC6): late init only reads, through power:start.

-- OnServerDataIn is a DriverWorks entry point [API 33_server_sockets/_5-OnServerDataIn.md]
-- that .luacheckrc does not list yet (section 4.18 says it joins its globals).
-- luacheck: globals OnServerDataIn

local log = require("common.log")
local dispatch = require("common.dispatch")

-- Prefix of every line this driver logs.
local LOG_PREFIX = "AWOL Projector"
log.set_prefix(LOG_PREFIX)

-- What kind of build this is: tools/build.sh writes common/build_kind.lua
-- into every package, "dev" in a --dev build and "release" otherwise; the
-- specs have none, and then the kind is nil, neither. It is read afresh from
-- the package: an answer cached in package.loaded could be an earlier
-- install's, should Director keep a Lua state across an install (the Hue
-- project's I-6).
local build_kind = (function()
	package.loaded["common.build_kind"] = nil
	local ok, kind = pcall(require, "common.build_kind")
	return ok and (kind == "dev" or kind == "release") and kind or nil
end)()

-- Dev builds only (tools/build.sh --dev ships common/devloop.lua): the
-- driver fetches its code from a server on the LAN and reloads itself.
-- See docs/dev-loop.md. Release builds have no such module, so this is nil;
-- a release build does not even look for it.
local function optional(name)
	local ok, module = pcall(require, name)
	if ok then
		return module
	end
	-- Absent in release builds (expected); anything else is a real error that
	-- must be visible, since the loop is how the controller gets tested. A
	-- missing module reads "not found" under busted and "An unknown error
	-- occurred" on the controller [hardware 2026-10-24, the Hue project].
	local reason = tostring(module):lower()
	if not (reason:find("not found", 1, true) or reason:find("unknown error", 1, true)) then
		print("[ERROR] " .. LOG_PREFIX .. ": " .. name .. " failed to load: " .. tostring(module))
	end
	return nil
end
local devloop = nil
if build_kind ~= "release" then
	devloop = optional("common.devloop")
end

local late_init_done = false

-- The modules (docs/v1-design.md section 4.1).
local config = require("projector.config")
local texts = require("projector.texts")
local surface = require("projector.surface")
local inputs = require("projector.inputs")
local store = require("projector.store")
local tcp_tx = require("common.tcp_tx")
local transport = require("projector.transport")
local M = {
	md5 = require("common.md5"), pjlink = require("projector.pjlink"), queue = require("projector.queue"),
	identity = require("projector.identity"), wol = require("projector.wol"), picture = require("projector.picture"),
	keys = require("projector.keys"), listener = require("projector.listener"), power = require("projector.power"),
	proxy = require("projector.proxy"), actions = require("projector.actions"),
}

local PROXY_BINDING, NET_BINDING = 5001, 6001

-- The objects of the running late init, by name; what the Attention row
-- remembers between reads (A); the driver's own bits of state (S).
local O = {}
local A = {}
local S = {}

-- Timers -------------------------------------------------------------------

-- ctx.timer (section 4.1): C4:SetTimer [API 34_timer/_1-SetTimer.md: the
-- delay above 0, a C4LuaTimer with Cancel()] behind a handle with a
-- lower-case cancel(), as every module calls it. Every handle still armed is
-- cancelled in OnDriverDestroyed, and a callback of a cancelled one does
-- nothing.
local live = {}
local Timer = {}
Timer.__index = Timer

function Timer:cancel()
	live[self] = nil
	local h = self.h
	self.h = nil
	if h then pcall(h.Cancel, h) end
end

local function timer(ms, fn)
	local t = setmetatable({}, Timer)
	live[t] = true
	t.h = C4:SetTimer(math.max(1, math.floor(tonumber(ms) or 1)), function()
		if not live[t] then return end
		live[t], t.h = nil, nil
		local ok, err = pcall(fn)
		if not ok then log.error("a timer's callback failed: %s", tostring(err)) end
	end)
	return t
end

local function cancel_timers()
	local list = {}
	for t in pairs(live) do list[#list + 1] = t end
	for _, t in ipairs(list) do t:cancel() end
end

-- Small helpers ---------------------------------------------------------------

local function now() return C4:GetTime() end         -- API 34_timer/_2-GetTime.md
local function epoch() return os.time() end          -- section 4.1: the driver's only call of os.time

-- The address on Connections ▸ Network [API 32_serial_network_device/_2-GetBindingAddress.md].
local function address()
	local ok, a = pcall(C4.GetBindingAddress, C4, NET_BINDING)
	if ok and type(a) == "string" and a ~= "" then return a end
	return nil
end

-- obj:method(...) of a running object, under pcall (section 4.1).
local function call(name, method, ...)
	local o = O[name]
	if o == nil or type(o[method]) ~= "function" then return nil end
	local ok, a, b, c = pcall(o[method], o, ...)
	if not ok then
		log.error("%s:%s failed: %s", name, method, tostring(a))
		return nil
	end
	return a, b, c
end

local function row(name, text)
	if O.surface then O.surface:row(name, text) end
end

-- awol.seen's input and blank fields; power writes its power field itself.
local function remember_seen(field, value)
	local st = O.store
	if not st or value == nil then return end
	local seen = st:get("awol.seen")
	seen = type(seen) == "table" and seen or {}
	if seen[field] == value then return end
	seen[field] = value
	st:put("awol.seen", seen)
end

-- Properties ---------------------------------------------------------------

local function prop(name, value)
	C4:UpdateProperty(name, tostring(value == nil and "" or value))
end

-- Director answers the version lookup with nothing at the first init of a
-- device created by AddDevice [hardware 2026-10-24, the Hue project], so the
-- build's own stamp (common/build_version.lua, written by tools/build.sh) is
-- the fallback. A dev build reads "<build>-dev", so it is never taken for
-- the release with the same build number; the number itself is what
-- Composer compares.
local build_version_ok, build_version = pcall(require, "common.build_version")
local function driver_version()
	local v = C4:GetDriverConfigInfo("version")
	if v == nil or tostring(v) == "" then
		v = build_version_ok and tostring(build_version) or ""
	end
	v = tostring(v)
	if v ~= "" and build_kind == "dev" and not v:find("%-dev$") then
		v = v .. "-dev"
	end
	return v
end

-- V3: the controller's version against the minimum [API
-- 5_director_command/_2-GetVersionInfo.md, its "version" field]: true, false
-- (older: Driver Version and Status say so, the driver runs on), or nil when
-- the controller answers nothing readable.
local function os_ok()
	local ok, info = pcall(C4.GetVersionInfo, C4)
	local v = ok and type(info) == "table" and info.version or nil
	local have = { tostring(v or ""):match("^(%d+)%.(%d+)%.(%d+)") }
	if #have < 3 then return nil end
	log.info("controller OS %s", tostring(v))
	local want = { texts.MIN_OS:match("^(%d+)%.(%d+)%.(%d+)") }
	for i = 1, 3 do
		local a, b = tonumber(have[i]), tonumber(want[i])
		if a ~= b then return a > b end
	end
	return true
end

-- Director fills a new device's property table late: at the first init of
-- a device created by AddDevice the replay of the properties reaches no
-- handler [hardware 2026-10-24, the Hue project], so late init writes the
-- read-only row itself (it has no property handler) and looks again twice
-- while it is empty. A late init run again starts over instead of adding a
-- second chain.
local version_timer = nil

local function cancel_version_timer()
	if version_timer then
		version_timer:Cancel()
		version_timer = nil
	end
end

local function show_driver_version(attempt)
	cancel_version_timer()
	local v = driver_version()
	prop("Driver Version", v ~= "" and texts.driver_version(v, not S.os_old, texts.MIN_OS) or v)
	if v == "" and attempt < 3 then
		version_timer = C4:SetTimer(5000 * attempt, function()
			version_timer = nil
			show_driver_version(attempt + 1)
		end)
	end
end

-- Composer's rows ---------------------------------------------------------------

-- Status (section 10.1), from what the objects report.
local function status_of()
	local st, info = O.power:state(), O.identity:info()
	local pj = O.transport:health("pjlink")
	return {
		os_old = S.os_old, min_os = texts.MIN_OS, address = address(),
		held = info.held and info.verdict == "mismatch", other_line = info.family == "other",
		power = st.observed, elapsed_ms = now() - (st.since or now()), since = st.since_epoch,
		input = (O.inputs:current()), pjlink = pj and pj.state, wake_failed_at = st.wake_failed_at,
		wake_again = st.will_wake,
	}
end

-- The PJLink items of Attention (section 10.3), from the two servers' health (section 6.2).
local function port_items(add)
	local pj, k = O.transport:health("pjlink").state, O.transport:health("k01").state
	if pj == "off" then
		add("pjlink_off")
	elseif pj == "auth_required" then
		add("password_needed")
	elseif pj == "auth_rejected" then
		add("password_refused")
	elseif (pj == "busy" or pj == "resting") and k == "mute" then
		add("hung")
	elseif pj == "busy" or pj == "resting" then
		add("pjlink_held")
	end
end

-- The identity's items of Attention (section 10.3).
local function identity_items(add, info)
	if info.verdict == "mismatch" then
		add("another_device", { address = address(), seen = info.reported or info.arp, stored = info.stored or info.mac })
	end
	if info.moved then add("moved", { address = info.moved }) end
	if A.reset then add("settings_reset", { old = A.reset.old, new = A.reset.new, controller = S.controller }) end
	if A.wake_failed then add("wake_failed") end
	if A.no_mac and not info.mac then add("no_mac") end
	if A.wake_failed and info.verdict == "unverified" then add("other_segment") end
	if info.wifi then add("wifi") end
end

local function attention_items()
	local items = {}
	local function add(key, item)
		item = item or {}
		item.key = key
		items[#items + 1] = item
	end
	port_items(add)
	identity_items(add, O.identity:info())
	local ls = O.listener:status()
	if ls.bound and (A.missed or 0) >= 2 then add("notifications", { controller = S.controller }) end
	if not ls.bound and ls.err and ls.err ~= "switched off" then add("udp_taken") end
	if A.controller_moved then add("controller_moved", { controller = S.controller }) end
	return items
end

-- Status, Attention and Control Ports, after anything that may change them.
-- Re-entry (a health change while these are read) is skipped: the outer call
-- reads the state after it.
local function refresh()
	local sf = O.surface
	if not sf or not O.power or S.refreshing then return end
	S.refreshing = true
	local ok, err = pcall(function()
		sf:status(status_of())
		sf:attention(attention_items())
		sf:row("Control Ports", texts.ports({ pjlink = O.transport:health("pjlink"), k01 = O.transport:health("k01"),
			udp = O.listener:status(), now = now(), epoch = epoch() }))
	end)
	S.refreshing = false
	if not ok then log.error("refreshing the rows failed: %s", tostring(err)) end
end

-- Inputs (section 10.4): what is bound to each input of section 3.4, from the
-- proxy device's bindings [API 32_serial_network_device/_3-GetBoundConsumerDevices.md
-- for the proxy's id, _4-GetBoundProviderDevice.md for each input (0 means
-- nothing bound, HOUSE), _6-GetDeviceDisplayName.md].
local function inputs_row()
	local ok, err = pcall(function()
		local proxy_id
		for id in pairs(C4:GetBoundConsumerDevices(C4:GetDeviceID(), PROXY_BINDING) or {}) do proxy_id = id end
		local list = {}
		for _, r in ipairs(inputs.TABLE) do
			local dev = proxy_id and C4:GetBoundProviderDevice(proxy_id, r.video) or nil
			local bound = (dev ~= nil and dev ~= 0) and (C4:GetDeviceDisplayName(dev) or tostring(dev)) or nil
			list[#list + 1] = { name = r.name, bound = bound }
		end
		row("Inputs", texts.inputs(list))
	end)
	if not ok then log.warn("the Inputs row could not be read: %s", tostring(err)) end
end

-- The callbacks the objects report through ---------------------------------------

-- Every outcome record (section 4.15) goes to the surface; the Attention row
-- keeps what some of them say (a failed wake, no MAC, a Test Connection).
local function on_outcome(record)
	if type(record) ~= "table" then return end
	if record.cmd == "on" and record.reason == "no_answer" then A.wake_failed = true end
	if record.reason == "no_mac" then A.no_mac = true end
	if record.cmd == "action" and record.what == "Test Connection" then A.reset = nil end
	if O.surface then O.surface:outcome(record) end
	refresh()
end

-- §10.2's start line, once the first read after a start settled the state
-- (power's why.start): what Director did and what the projector is.
local START_POWER = { ON = "on", SHUTTING_DOWN = "on", OFF = "off", UNREACHABLE = "unreachable" }

local function start_record(info)
	if not O.power then return end
	local cur = O.inputs:current()
	local input = cur ~= nil and texts.input_var(cur) or nil
	on_outcome({ cmd = "start", what = info.dit, result = "landed", from = "start", at = epoch(), ms = 0,
		detail = { build = driver_version(), power = START_POWER[O.power:state().observed], input = input,
			resumed = info.resumed } })
end

-- The queue's on_result: every exchange's result, for the evidence it carries.
local function on_result(_, result)
	call("power", "note", result)
	call("inputs", "note", result)
	call("picture", "note", result)
	if transport.evidence(result) == "answer" and O.surface then O.surface:binding_status(true) end
	refresh()
end

-- power's on_state(new, old, why) (section 4.8).
local function on_state(new, old, why)
	why = type(why) == "table" and why or {}
	local sf = O.surface
	if sf then sf:power(new, old, why) end
	call("proxy", "state", new, old, why)
	if sf and (new == "OFF" or new == "UNREACHABLE") and new ~= old then sf:binding_status(false) end
	if new == "BOOTING" or new == "ON" then A.wake_failed = nil end
	if new == "ON" and old ~= "ON" then inputs_row() end   -- EC R17: at each power-on
	if why.start and S.start_info and new ~= old then
		local info = S.start_info
		S.start_info = nil
		timer(1, function() start_record(info) end)   -- after this result's input was noted
	end
	refresh()
end

-- inputs' on_input(current, outside, why): the row, the variable, the event,
-- INPUT_CHANGED (only for an input of section 3.4), awol.seen; and S4's count
-- of input changes a read saw with no %2INPT= datagram before it.
local function on_input(_, outside)
	local cur, since = O.inputs:current()
	if O.surface then O.surface:input(cur, since) end
	call("proxy", "input", cur)
	remember_seen("input", type(cur) == "table" and cur.pj or (cur == "android" and "ERR3") or (cur == "other" and "0")
		or nil)
	local ls = O.listener:status()
	if outside and A.input_seen and ls.bound then
		local fresh = A.inpt_at ~= nil and now() - A.inpt_at <= config.POLL_ON_MS
		A.missed = fresh and 0 or (A.missed or 0) + 1
	end
	A.input_seen = true
	refresh()
end

-- picture's on_blank: the row, PICTURE_BLANKED, awol.seen.
local function on_blank()
	local st = O.picture:state()
	if O.surface then O.surface:picture(st) end
	if st.code == "11" or st.code == "10" then remember_seen("blank", st.code) end
end

-- identity's on_change(verdict, info): the MAC Address and Projector rows, and
-- a firmware change (a new sver): the unsupported pairs forgotten (EP S6),
-- and the settings-reset item when the name is back to the factory's (EP S5).
local function on_identity(_, info)
	if type(info) ~= "table" then return end
	row("MAC Address", texts.mac(info))
	row("Projector", texts.projector(info))
	if info.sver and A.sver and info.sver ~= A.sver then
		call("queue", "forget_unsupported", "firmware " .. tostring(info.sver))
		if O.store then O.store:delete("awol.unsupported") end
		if info.name == "AWOL" then A.reset = { old = A.sver, new = info.sver } end
	end
	A.sver = info.sver or A.sver
	refresh()
end

-- The listener's on_hint: a datagram is a hint that triggers a read (EP rule 12).
local function on_hint(dg)
	if type(dg) == "table" and dg.cmd == "INPT" then A.inpt_at = now() end
	A.missed, A.controller_moved = 0, nil
	local pj = O.transport and O.transport:health("pjlink")
	if A.reset and pj and pj.state == "ok" then A.reset = nil end
	call("power", "hint", "datagram")
	refresh()
end

local function on_ackn(ip, mac)
	call("identity", "report", ip, mac)
	call("actions", "ackn", ip, mac)
end

-- The queue's on_unsupported: awol.unsupported = { sver, pjlink = { op = true }, k01 = { op = true } }.
local function on_unsupported(_, _, map)
	local value = { sver = A.sver, pjlink = {}, k01 = {} }
	for k in pairs(type(map) == "table" and map or {}) do
		local op, server = tostring(k):match("^(.-):(.-)$")
		if op and value[server] then value[server][op] = true end
	end
	if O.store then O.store:put("awol.unsupported", value) end
end

-- keys' ready(): a key only while the projector is on (EP P5).
local function keys_ready()
	local obs = O.power and O.power:state().observed
	if obs == "ON" then return true end
	if obs == "WAKING" or obs == "BOOTING" then return false, "projector_starting" end
	return false, "projector_off"
end

-- MD5 for the PJLink digest (V22): C4:Hash when C4:GetSupportedDigests lists
-- MD5 [API 6_encryption/_8-GetSupportedDigests.md, _9-Hash.md], lower-cased;
-- else common/md5.lua. Never logged.
local function md5_hex(text)
	if S.hash_md5 then
		local ok, out = pcall(C4.Hash, C4, "MD5", text, { return_encoding = "HEX", data_encoding = "NONE" })
		if ok and type(out) == "string" and #out == 32 then return out:lower() end
	end
	return M.md5.hex(text)
end

-- Building the objects (section 4.18) ----------------------------------------------

local function base_ctx(extra)
	local ctx = { now = now, epoch = epoch, timer = timer, log = log, config = config }
	for k, v in pairs(extra) do ctx[k] = v end
	return ctx
end

-- Persistence [API 26.5_persistence/_3-PersistGetValue.md, _4-PersistSetValue.md,
-- _2-PersistDeleteValue.md], the surface, TCP and the transport.
local function build_core()
	O.store = store.new({ log = log,
		get = function(key) return C4:PersistGetValue(key) end,
		set = function(key, value) C4:PersistSetValue(key, value) end,
		delete = function(key) C4:PersistDeleteValue(key) end })
	O.store:load()
	O.surface = surface.new({ c4 = C4, log = log, seen = O.store:get("awol.seen"), by_code = inputs.by_code })
	-- API 14_lua_tcp_client/_1-Overview.md: C4:CreateTCPClient(), never before late init.
	O.tx = tcp_tx.new(base_ctx({ client = function() return C4:CreateTCPClient() end }))
	local digests = C4:GetSupportedDigests()
	S.hash_md5 = type(digests) == "table" and digests.MD5 ~= nil
	O.transport = transport.new(base_ctx({ tx = O.tx, address = address, md5 = md5_hex,
		password = function() return Properties["PJLink Password"] end,
		on_health = function() refresh() end }))
end

-- The identity [API 32_serial_network_device/_7-GetDeviceMAC.md] and the queue.
local function build_identity()
	O.identity = M.identity.new(base_ctx({ store = O.store, address = address, on_change = on_identity,
		arp = function() return C4:GetDeviceMAC(NET_BINDING) end,
		override = function() return Properties["MAC Address Override"] end,
		project = function() return Properties["MAC Address"] end,
		search = function() return O.listener ~= nil and (O.listener:search()) or false end,
		listening = function() return O.listener ~= nil and O.listener:status().bound == true end }))
	O.queue = M.queue.new(base_ctx({ transport = O.transport, identity = O.identity, on_result = on_result,
		on_unsupported = on_unsupported }))
end

-- Wake-on-LAN [API 32_serial_network_device/_22-SendWOL.md], inputs, the
-- picture, the keys, and the UDP listener [API 33_server_sockets/_2-CreateServer.md,
-- _3-DestroyServer.md; 32_serial_network_device/_18-SendBroadcast.md].
local function build_features()
	O.wol = M.wol.new(base_ctx({ send = function(mac, port) C4:SendWOL(mac, port) end }))
	O.inputs = inputs.new(base_ctx({ queue = O.queue, on_input = on_input, on_outcome = on_outcome }))
	O.picture = M.picture.new(base_ctx({ queue = O.queue, on_outcome = on_outcome, on_blank = on_blank }))
	O.keys = M.keys.new(base_ctx({ queue = O.queue, ready = keys_ready, on_outcome = on_outcome }))
	O.listener = M.listener.new(base_ctx({ address = address, on_hint = on_hint, on_ackn = on_ackn,
		create = function(port, delim, udp) return C4:CreateServer(port, delim, udp) end,
		destroy = function(port) C4:DestroyServer(port) end,
		broadcast = function(payload, port) C4:SendBroadcast(payload, port) end,
		mac = function() return (O.identity:mac()) end,
		on_status = function() refresh() end }))
end

-- Power, the proxy [API 25_proxy/_6-SendToProxy.md] and the actions.
local function build_control()
	O.power = M.power.new(base_ctx({ queue = O.queue, transport = O.transport, wol = O.wol, identity = O.identity,
		inputs = O.inputs, picture = O.picture, store = O.store, address = address, on_state = on_state,
		on_outcome = on_outcome }))
	O.proxy = M.proxy.new({ log = log, power = O.power, inputs = O.inputs, keys = O.keys, on_outcome = on_outcome,
		by_binding = inputs.by_binding, epoch = epoch,
		send = function(cmd, params) C4:SendToProxy(PROXY_BINDING, cmd, params) end })
	O.proxy:register(dispatch)
	O.actions = M.actions.new(base_ctx({ transport = O.transport, queue = O.queue, identity = O.identity,
		listener = O.listener, power = O.power, picture = O.picture, keys = O.keys, surface = O.surface,
		texts = texts, on_outcome = on_outcome, address = address, pjlink = M.pjlink, evidence = transport.evidence }))
	O.actions:register(dispatch)
end

-- Every object stopped, the listener's (which destroys only the UDP server it
-- holds) among them and the store's last; every TCP client and link closed
-- (tcp_tx.invalidate, AV A73); every timer cancelled. Nothing is sent.
local STOP_ORDER = { "actions", "proxy", "power", "keys", "picture", "inputs", "wol", "listener", "identity", "queue",
	"transport", "tx", "surface", "store" }

local function teardown()
	for _, name in ipairs(STOP_ORDER) do call(name, "stop") end
	tcp_tx.invalidate()
	cancel_timers()
	O, A = {}, {}
	S.debug_timer, S.start_info = nil, nil
end

-- What late init writes before the first read: the read-only rows, and
-- awol.controller against the controller's address (EC L16) [API
-- 32_serial_network_device/_5-GetControllerNetworkAddress.md].
local function first_rows()
	local info = O.identity:info()
	A.sver = info.sver
	row("Power State", texts.power("UNKNOWN"))
	row("Current Input", texts.input(nil))
	row("Picture", texts.picture(nil))
	row("Projector", texts.projector(info))
	row("Projector Address", address() or "")
	row("MAC Address", texts.mac(info))
	local ok, controller = pcall(C4.GetControllerNetworkAddress, C4)
	S.controller = ok and type(controller) == "string" and controller ~= "" and controller or nil
	local before = O.store:get("awol.controller")
	if S.controller and before and before ~= S.controller then A.controller_moved = true end
	if S.controller then O.store:put("awol.controller", S.controller) end
end

-- awol.unsupported back into the queue, unless the firmware it was learned
-- on is not the one the identity last read (cleared when sver changes).
local function restore_unsupported()
	local saved = O.store:get("awol.unsupported")
	if type(saved) ~= "table" then return end
	if saved.sver ~= nil and A.sver ~= nil and saved.sver ~= A.sver then
		O.store:delete("awol.unsupported")
		return
	end
	local map = {}
	for _, server in ipairs({ "pjlink", "k01" }) do
		for op in pairs(type(saved[server]) == "table" and saved[server] or {}) do map[op .. ":" .. server] = true end
	end
	O.queue:set_unsupported(map)
end

-- Debug Mode (V28): On logs everything, Off (the default) warnings and
-- errors; On turns itself Off after DEBUG_HOURS, its deadline persisted in
-- awol.debug_until so a restart keeps it (EC T7). The driver's own
-- UpdateProperty is not relied on to call OnPropertyChanged (AV A53).
local function debug_expired()
	S.debug_timer = nil
	log.set_debug(false)
	C4:UpdateProperty("Debug Mode", "Off")
	if O.store then O.store:delete("awol.debug_until") end
	on_outcome({ cmd = "debug", result = "landed", from = "driver", at = epoch(), ms = 0,
		detail = { hours = config.DEBUG_HOURS } })
end

local function debug_mode(on)
	log.set_debug(on)
	if S.debug_timer then
		S.debug_timer:cancel()
		S.debug_timer = nil
	end
	local st = O.store
	if not st then return end
	if not on then
		st:delete("awol.debug_until")
		return
	end
	local t, deadline = epoch(), st:get("awol.debug_until")
	if type(deadline) ~= "number" then
		deadline = t + config.DEBUG_HOURS * 3600
		st:put("awol.debug_until", deadline)
	end
	if deadline <= t then return debug_expired() end
	S.debug_timer = timer((deadline - t) * 1000, debug_expired)
end

dispatch.properties["Debug_Mode"] = function(value)
	debug_mode(value == "On")
end

-- MAC Address Override: the identity reads the property itself; the MAC
-- Address row shows the MAC in use, and power reads again (it only reads).
dispatch.properties["MAC_Address_Override"] = function()
	if not O.identity then return end
	row("MAC Address", texts.mac(O.identity:info()))
	call("power", "hint", "identity")
	refresh()
end

-- PJLink Password: the transport may try PJLink again (section 6.2); never logged.
dispatch.properties["PJLink_Password"] = function()
	call("transport", "password_changed")
	call("power", "hint", "password")
	refresh()
end

-- Dev loop -------------------------------------------------------------------

local function trimmed(value)
	return tostring(value or ""):match("^%s*(.-)%s*$")
end

-- Dev Server (a DEV-ONLY row of driver.xml): host:port of tools/devserver.py;
-- empty stops the loop. A value set before late init (the replay of the
-- properties) waits for late init, which starts the loop last. A release
-- build registers no handler: it has neither the row nor the module.
if devloop then
	dispatch.properties["Dev_Server"] = function(value)
		local host = trimmed(value)
		if host == "" then
			devloop.stop()
		elseif late_init_done then
			log.always("dev loop: starting against %s", host)
			devloop.start(host)
		end
	end
end

-- Lifecycle ----------------------------------------------------------------

dispatch.install(_G)

-- The PJLink password is never logged (V22): common/dispatch.lua logs every
-- property's value at debug, so a secret property's change reaches its
-- handler here, with its name only in the log. Every other property goes
-- through dispatch as before.
local SECRET = { ["PJLink Password"] = true }

local function property_changed(name)
	local props = Properties or {}
	if not SECRET[name] then
		return dispatch.property_changed(name, props[name])
	end
	log.debug("OnPropertyChanged %s (the value is not logged)", tostring(name))
	local fn = dispatch.properties[(tostring(name):gsub("%s+", "_"))]
	if type(fn) == "function" then
		local ok, err = pcall(fn, props[name] or "")
		if not ok then log.error("property handler %s failed: %s", tostring(name), tostring(err)) end
	end
end

function OnPropertyChanged(name)
	return property_changed(name)
end

local function replay_properties()
	local names = {}
	for name in pairs(Properties or {}) do names[#names + 1] = name end
	table.sort(names)
	for _, name in ipairs(names) do property_changed(name) end
end

-- OnDriverInit: the variables of section 3.8, in order, seeded from the
-- persisted awol.seen so a start shows no change (EC T9) [API
-- 36_variable/_1-AddVariable.md; Fundamentals 28_api_specific_info/_2-DRIVERINIT.md];
-- awol.seen is read with the store's own check (store.validate) and nothing
-- is written.
local function add_variables()
	local ok, raw = pcall(C4.PersistGetValue, C4, "awol.seen")
	local seen = ok and raw ~= nil and store.validate("awol.seen", raw, false) or nil
	local added_ok, err = pcall(surface.add_variables, C4, seen, inputs.by_code)
	if not added_ok then log.error("adding the variables failed: %s", tostring(err)) end
end

-- A release build locks Composer's Lua command window, belt and braces, since
-- the SDK says it is locked by default [verified: API
-- 22_miscellaneous/_2-AllowExecute.md, callable in OnDriverInit]; a dev build
-- keeps the window dp3 --allowexecute opens for it, and a driver that does
-- not say which it is (the specs) is left as it is.
local function lock_command_window()
	if build_kind ~= "release" or type(C4.AllowExecute) ~= "function" then
		return
	end
	local ok, err = pcall(C4.AllowExecute, C4, false)
	if not ok then
		log.warn("C4:AllowExecute(false) failed: %s", tostring(err))
	end
end

function OnDriverInit()
	lock_command_window()
	add_variables()
end

-- Late init (section 4.18): the objects in dependency order, the properties
-- replayed, the OS check, the rows, awol.unsupported, the listener, then
-- power:start, which only reads.
function OnDriverLateInit(dit)
	teardown()
	S.os_old = os_ok() == false
	build_core()
	build_identity()
	build_features()
	build_control()
	first_rows()
	replay_properties()
	show_driver_version(1)
	restore_unsupported()
	O.listener:start()
	O.power:start(dit)
	local intent = O.power:state().intent
	S.start_info = { dit = dit, resumed = dit == "DIT_UPDATING" and intent ~= nil }
	inputs_row()
	refresh()
	late_init_done = true
	-- Dev builds: the dev loop starts last, so a reload pushed through it
	-- sees a fully initialised driver.
	if devloop then
		local host = trimmed(Properties["Dev Server"])
		if host ~= "" then
			devloop.start(host)
		end
	end
end

-- The dev loop keeps running: its reload calls this before it loads the new
-- code, and its state outlives the reload; Director kills every timer of a
-- driver that is really destroyed [verified: API
-- 22_miscellaneous/_24-OnDriverDestroyed.md].
function OnDriverDestroyed()
	cancel_version_timer()
	teardown()
end

-- Deleted from the project: the same, and no command to the projector (EC L7)
-- [API 22_miscellaneous/_26-OnDriverRemovedFromProject.md].
function OnDriverRemovedFromProject()
	cancel_version_timer()
	teardown()
end

-- The address typed or cleared on Connections ▸ Network (EC N3-N5) [API
-- 32_serial_network_device/_28-OnNetworkBindingChanged.md].
function OnNetworkBindingChanged(binding)
	if tonumber(binding) ~= NET_BINDING or not O.power then return end
	local host = address()
	row("Projector Address", host or "")
	call("transport", "k01_close", "address changed")
	call("power", "hint", "address")
	if not host then
		call("queue", "clear", "no address")
		if O.surface then O.surface:binding_status(false) end
	end
	refresh()
end

-- Route C never connects 6001 (V4): logged only [API 32_serial_network_device/_27-OnConnectionStatusChanged.md].
function OnConnectionStatusChanged(binding, port, status)
	log.debug("OnConnectionStatusChanged %s %s %s", tostring(binding), tostring(port), tostring(status))
end

-- UDP 4352's datagrams [API 33_server_sockets/_5-OnServerDataIn.md].
function OnServerDataIn(handle, data, ip, port)
	call("listener", "data_in", handle, data, ip, port)
end

-- The conditionals of section 3.9 [Fundamentals 10_conditionals/_4-USINGTHETESTCONDITIONFUNCTION.md].
function TestCondition(name, params)
	if not O.surface then return false end
	return O.surface:test_condition(name, params) == true
end
