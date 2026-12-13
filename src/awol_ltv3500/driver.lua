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
-- delete (V20, AC6): late init only reads, through power:start. Amended
-- 2026-12-03 (V46, V62): a device with no address that has never held one is
-- armed and searches from the ladder's first step (one UDP broadcast, then
-- the three standard reads at what answers), and an armed device may write
-- the Network page's address (never a line to the projector) once
-- ADDRESS_ADOPT, ADDRESS_FOLLOW and a measured controller allow it; the
-- hub between devices waits for SHARE_UDP, volume and mute for AUDIO_FRAME.
-- The objects are wired through the O table in the order of V62 (store,
-- tcp_tx, transport, queue, identity, wol, inputs, avmt and picture, keys,
-- volume, listener, finder, follower, hub, address, power, proxy, actions),
-- the later ones reached by the earlier through late-bound closures.
--
-- 2.0 (docs/projector-driver-design.md section 5): the package is the projector-proxy successor of 1.0's
-- awol_projector.c4z, and projector/family.lua is built first at each late init. It lists the devices of both
-- packages for every sibling lookup (L1), leaves UDP 4352 to a family device that has an address while this one
-- has none, binds at once when this one gets an address, and retries a failed bind every minute (L2, with
-- listener.lua and config.lua), checks this device's proxy before anything starts (L3: under the guard nothing is
-- started, sent, bound or written, and every command ends refused "wrong_proxy"), and finds the family devices on
-- the same projector for Attention (L4, read only). A d-pad START_ on the projector proxy is one press (L5,
-- proxy.lua).
--
-- Beta 2 (the contract's §10, #48): the rows name a 1.0 device by its package (E3, the family's files in
-- S.sibling_files); no text depends on Director reporting another device's address (E4, rows.lua and family.lua);
-- the Inputs row follows binding changes through OnPIP, the proxy's BINDING_CHANGE_ACTION, Composer's page load and,
-- as a last resort, a refresh once a minute (E5, inputs_row). A SET_DEFAULT_INPUT naming no input, Composer's page
-- load, is logged only (E2, proxy.lua), and the row is read again at it, as at the proxy's GET_DEFAULT_INPUT, which
-- it sends at its initialization and which is no page load.
--
-- Beta 3 (the contract's §11, G3): every read-only row fits Composer's field (projector/texts_reasons.lua WIDTH and
-- FIELD); the Attention row names several items by their titles, and refresh() logs each item's line at info when
-- the set changes, and once more when Debug Mode is switched On (debug_mode), so the lines behind the titles already
-- shown reach the log.
--
-- Beta 4 (the contract's §12): H2, a change of input counts as a missed %2INPT= datagram only while the projector is
-- steadily On and only from one input to another (on_input); H5, three labels renamed (MAC Override, Follow Address,
-- Input Delay (s)), the old properties kept hidden and in step, and a value typed into an old one carried across once
-- (the section "Renamed properties" below).

-- OnServerDataIn is a DriverWorks entry point [API 33_server_sockets/_5-OnServerDataIn.md] and
-- AwolDevAddressFlags the one global a dev build adds (see "Dev loop" below); .luacheckrc lists both.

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
local rows = require("projector.rows")
local inputs = require("projector.inputs")
local store = require("projector.store")
local tcp_tx = require("common.tcp_tx")
local transport = require("projector.transport")
local hub = require("projector.hub")
local family = require("projector.family")
local M = {
	md5 = require("common.md5"), pjlink = require("projector.pjlink"), queue = require("projector.queue"),
	identity = require("projector.identity"), wol = require("projector.wol"), picture = require("projector.picture"),
	keys = require("projector.keys"), listener = require("projector.listener"), power = require("projector.power"),
	proxy = require("projector.proxy"), actions = require("projector.actions"),
	-- 2026-12-03 (V62): the delays, the AVMT lane and volume, and the address feature's objects
	delays = require("projector.delays"), avmt = require("projector.avmt"), volume = require("projector.volume"),
	finder = require("projector.finder"), follower = require("projector.address_follow"),
	address = require("projector.address"),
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

-- The Network page's address as Director reports it, an error not hidden: the address module reads it through this
-- one, since a read that failed is "nothing is known" to it and a read that answered nothing is a cleared address
-- [API 32_serial_network_device/_2-GetBindingAddress.md].
local function binding_address()
	return C4:GetBindingAddress(NET_BINDING)
end

-- The controller's own address [API 32_serial_network_device/_5-GetControllerNetworkAddress.md], or nil.
local function controller_address()
	local ok, controller = pcall(C4.GetControllerNetworkAddress, C4)
	return ok and type(controller) == "string" and controller ~= "" and controller or nil
end

-- The devices of this driver in the project, since 2.0 of its whole family (docs/projector-driver-design.md L1):
-- C4:GetDevices filtered by the file names of both packages, this device's own as C4:GetDriverFileName() spells it
-- first [API 22_miscellaneous/_9-GetDevices.md: C4iNames, a comma-delimited list; _13.5-GetDriverFileName.md],
-- through projector/family.lua; a table keyed by device id; nil when the lookup failed, which is "unknown", never
-- "no siblings" (address-follow AF3).
local function project_devices()
	local fm = O.family
	if fm == nil then return nil end
	return fm:devices()
end

-- The proxy guard (L3): a reason while this package must not drive this device, else nil.
local function blocked()
	local g = S.guard
	if type(g) == "table" and g.proxy then return "the device has the " .. tostring(g.proxy) .. " proxy" end
	return nil
end

-- The family's lookups (L1 to L4) [API 22_miscellaneous/_9-GetDevices.md, _13.5-GetDriverFileName.md,
-- _13-GetDriverConfigInfo.md (not during OnDriverInit: built at late init); 32_serial_network_device/
-- _2.5-GetBindingsByDevice.md and, the second source of another device's address, _10-GetNetworkBindingsByDevice.md,
-- both from 3.0.0].
local function build_family()
	O.family = family.new({ log = log, now = now, config = config,
		file = function() return C4:GetDriverFileName() end,
		get_devices = function(filter) return C4:GetDevices(filter) end,
		bindings = function(id) return C4:GetBindingsByDevice(id) end,
		network_bindings = function(id) return C4:GetNetworkBindingsByDevice(id) end,
		config_info = function(tag) return C4:GetDriverConfigInfo(tag) end,
		my_id = function() return C4:GetDeviceID() end })
	S.guard = O.family:proxy_check()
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

-- A late-bound reference to an object of the running late init: the build order has cycles (power and identity need
-- the address module, which needs them), so what is built first holds a function that finds the other when it is
-- asked (section 4.18, V62).
local function late(name)
	return function() return O[name] end
end

-- A yes-or-no question of the address module, answered `default` while it is not built. An error raised by the
-- module is not caught here: the caller's own pcall counts it as "no" and logs it (transport, queue, identity).
local function address_says(method, default)
	local ad = O.address
	if ad == nil or type(ad[method]) ~= "function" then return default end
	return ad[method](ad)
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

-- Renamed properties (beta 4, docs/projector-driver-design.md §12 H5) ------------------------------------------------
--
-- Composer's label column holds about 18 characters, so three labels became shorter ones. The new property takes the
-- old one's place in driver.xml with the same type, items, range, default and meaning; the old one stays declared,
-- after Power-On Timing, with its beta 3 type and default, so that Director keeps its value across the update in place
-- ([assumed]: a property whose name and type stay keeps its value, as every in-place update of this project has shown).
--
-- * Hidden: C4:SetPropertyAttribs(old, 1) at every late init and again HIDE_AGAIN_MS later, since Composer drops an
--   attribute change that arrives in the same burst as row updates (the Hue project's hardware finding of 2026-10-24)
--   [API 24_properties/_4-SetPropertyAttribs.md: not during OnDriverInit]. A runtime without it is logged at debug.
-- * One accessor (setting) reads the three settings. Until this start's copy has run (S.renamed_done) it applies the
--   copy's rule: the new property, unless it is at its default while the old one is not and the old value is not the
--   one awol.renamed records as stale; then the old value. So no module can read a setting before the copy (an old
--   Follow switch set to Off never lets a first start search). Once the copy has run it reads the new property alone,
--   so a value Director reports in a hidden old row later is ignored until the next start's copy.
-- * The copy (carry_renamed), at every late init before any object reads a setting: a new property at its default and
--   an old one that is not (and not stale) is written into the new property [API 24_properties/_5-UpdateProperty.md]
--   and applied by the replay of the properties, as a dealer's change would be; logged at info. A new property not at
--   its default wins and nothing is copied.
-- * Kept in step (keep_in_step): whenever the new property changes, and once after the copy at each start, its value
--   is written into the hidden old one and read back from Properties [API 24_properties/_1-Properties_table.md], so a
--   downgrade to beta 3 shows what was set last; a read-back that differs is logged at warn and recorded as stale.
-- * awol.renamed (v1-design §3.11), a record of what the driver did, never a desired state: per pair (mac, follow,
--   input_delay) { at, build, copied, stale }, written for every pair at the first start of a build with the new
--   labels, copied or not, and again whenever a copy runs or the stale value changes.
-- * OnPropertyChanged for an old name changes nothing: logged at info ("ignored"), or at debug when it reports the
--   value the driver itself just wrote there. Nothing is written under the proxy guard (L3).
local HIDE_AGAIN_MS = { 400, 1500 }
local RECORD_TEXT_MAX = 255   -- the longest value awol.renamed keeps (store.lua's check)

local RENAMED = {
	{ key = "mac", old = "MAC Address Override", new = "MAC Override",
		-- empty after trimming
		default = function(v) return tostring(v or ""):match("^%s*(.-)%s*$") == "" end },
	{ key = "follow", old = "Find And Follow Address", new = "Follow Address",
		-- anything but Off reads On (AF13: a fresh device's table is empty at its first init)
		default = function(v) return v ~= "Off" end },
	{ key = "input_delay", old = "Input Switch Delay (s)", new = "Input Delay (s)",
		-- whatever delays.input_ms reads as 0
		default = function(v) return M.delays.input_ms(v, config) == 0 end },
}
local RENAMED_BY = {}
for _, p in ipairs(RENAMED) do
	RENAMED_BY[p.key], RENAMED_BY[p.old], RENAMED_BY[p.new] = p, p, p
end

local function prop_text(v)
	return v == nil and "" or tostring(v)
end

-- awol.renamed as stored, or an empty record; a store not built yet (before late init) is an empty one.
local function renamed_record()
	local st = O.store
	local rec = st and st:get("awol.renamed") or nil
	return type(rec) == "table" and rec or {}
end

-- The setting of a pair (its key, old or new name): see the section's comment.
local function setting(name)
	local p = RENAMED_BY[name]
	local props = Properties or {}
	local new = props[p.new]
	if S.renamed_done or not p.default(new) then return new end
	local old = props[p.old]
	if old == nil or p.default(old) then return new end
	local entry = renamed_record()[p.key]
	if type(entry) == "table" and entry.stale ~= nil and entry.stale == prop_text(old):sub(1, RECORD_TEXT_MAX) then
		return new
	end
	return old
end

-- A new entry of awol.renamed: now, and the build (Driver Version, looked up once per start: `memo` keeps it).
local function renamed_entry(memo)
	if memo.build == nil then memo.build = driver_version() end
	return { at = epoch(), build = memo.build:sub(1, 64) }
end

-- The old property of `p` written with the new one's value and read back; `rec` (awol.renamed) gets the entry's stale
-- value set or cleared. Returns true when the entry changed.
local function keep_in_step(p, rec, memo)
	local props = Properties or {}
	local value = prop_text(props[p.new])
	if prop_text(props[p.old]) ~= value then
		S.step = S.step or {}
		S.step[p.old] = value
		local ok, err = pcall(C4.UpdateProperty, C4, p.old, value)
		if not ok then log.debug("properties: UpdateProperty %s: %s", p.old, tostring(err)) end
	end
	local back = prop_text((Properties or {})[p.old])
	local entry = type(rec[p.key]) == "table" and rec[p.key] or renamed_entry(memo)
	local was = entry.stale
	if back ~= value then
		log.warn("properties: could not keep %s in step with %s; a downgrade to beta 3 would show %s", p.old, p.new, back)
		entry.stale = back:sub(1, RECORD_TEXT_MAX)
	else
		entry.stale = nil
	end
	rec[p.key] = entry
	return entry.stale ~= was
end

-- A change of a new property (its handler, the replay included): the old one kept in step, awol.renamed updated when
-- its stale value changed. Nothing is written under the proxy guard.
local function step_renamed(name)
	local p = RENAMED_BY[name]
	if blocked() or not O.store then return end
	local rec = renamed_record()
	if keep_in_step(p, rec, {}) then O.store:put("awol.renamed", rec) end
end

-- The copy, at every late init, after the store is built and before any object that reads a setting.
local function carry_renamed()
	if blocked() or not O.store then return end
	local rec, changed, memo = renamed_record(), false, {}
	for _, p in ipairs(RENAMED) do
		local entry = type(rec[p.key]) == "table" and rec[p.key] or nil
		local value = setting(p.key)
		local props = Properties or {}
		local copied = nil
		if prop_text(value) ~= prop_text(props[p.new]) then
			copied = prop_text(value)
			prop(p.new, copied)
			log.info("properties: carried %s to %s (%s)", p.old, p.new, copied)
		end
		local old_text = prop_text(props[p.old])
		if copied == nil and props[p.old] ~= nil and old_text ~= prop_text(props[p.new])
			and not (entry and entry.stale ~= nil and entry.stale == old_text:sub(1, RECORD_TEXT_MAX)) then
			-- H5: the old row differs from the new one that wins (after a downgrade, if Director kept the new value):
			-- said once, not lost silently, before keep_in_step writes over it
			log.info("properties: kept %s (%s); its hidden old row read %s", p.new, prop_text(props[p.new]), old_text)
		end
		if entry == nil or copied ~= nil then
			local fresh = renamed_entry(memo)
			fresh.copied, fresh.stale = copied and copied:sub(1, RECORD_TEXT_MAX), entry and entry.stale or nil
			rec[p.key] = fresh
			changed = true
		end
		changed = keep_in_step(p, rec, memo) or changed
	end
	if changed then O.store:put("awol.renamed", rec) end
	S.renamed_done = true
end

-- The old rows hidden in Composer, now and again HIDE_AGAIN_MS later.
local function hide_renamed()
	if type(C4.SetPropertyAttribs) ~= "function" then
		return log.debug("properties: SetPropertyAttribs unavailable; the old rows stay shown")
	end
	for _, p in ipairs(RENAMED) do
		local ok, err = pcall(C4.SetPropertyAttribs, C4, p.old, 1)
		if not ok then log.debug("properties: SetPropertyAttribs %s: %s", p.old, tostring(err)) end
	end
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
	S.os_version = tostring(v)
	local want = { texts.MIN_OS:match("^(%d+)%.(%d+)%.(%d+)") }
	for i = 1, 3 do
		local a, b = tonumber(have[i]), tonumber(want[i])
		if a ~= b then return a > b end
	end
	return true
end

-- AF24: whether the controller's software is one the address checks measured (config.MEASURED_OS, empty until K3b
-- has run): its version's first three numbers, or the whole text, is in the list. The automatic address writes run
-- only here; the search, the reads, the offers and the click do not need it.
local function os_measured()
	local v = S.os_version
	if v == nil then return false end
	local triple = v:match("^(%d+%.%d+%.%d+)")
	for _, measured in ipairs(config.MEASURED_OS or {}) do
		if measured == v or measured == triple then return true end
	end
	return false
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

-- Status, Attention, Control Ports and Found Projectors (projector/rows.lua), after anything that may change them.
-- Re-entry (a health change while these are read) is skipped: the outer call reads the state after it. rows.lua keeps
-- no timer, so a row that changes with the clock alone (the flap guard ends, a refused follow's notice ends, the next
-- search falls due) gets one one-shot refresh at the moment it names.
local function rows_ctx()
	return { O = O, S = S, A = A, address = address, now = now, epoch = epoch, config = config }
end

-- L4: the other devices of the family on this projector, by address (the family looks the others up at most every
-- SYNC_MS; the only match for a 1.0 device, which answers no hub message) or, only while the hub is on (SHARE_UDP),
-- a 2.0 device by MAC (the last sibling round of the finder, from the last OFFER_MS); read only. Also the ids of the
-- other devices of the family, which Attention names while UDP 4352 cannot be bound (L2 (c)).
local function family_rows()
	local fm = O.family
	S.also, S.siblings, S.sibling_files = nil, nil, nil
	if fm == nil or blocked() then return end
	local others = fm:others_cached()
	if type(others) == "table" and #others > 0 then
		-- beta 2 (E3): each one's file too, so the rows name a 1.0 device by its package
		S.siblings, S.sibling_files = {}, {}
		for i, o in ipairs(others) do
			S.siblings[i] = o.id
			S.sibling_files[o.id] = o.file
		end
	end
	local mac = O.identity and (O.identity:mac()) or nil
	local claims = O.finder and O.finder:claimed(config.OFFER_MS) or nil
	S.also = fm:also(address(), mac, claims)
end

-- Inputs (section 10.4): what is bound to each input of section 3.4, from the
-- proxy device's bindings [API 32_serial_network_device/_3-GetBoundConsumerDevices.md
-- for the proxy's id, _4-GetBoundProviderDevice.md for each input (0 means
-- nothing bound, HOUSE), _6-GetDeviceDisplayName.md].
--
-- Beta 2 (docs/projector-driver-design.md E5, #48.4): the row follows binding changes. A protocol driver is not told
-- of AV bindings by OnBindingChanged [API 9_helper/_12-OnBindingChanged.md, its usage note], and the inputs are its
-- proxy's. It is read at late init, at each power-on (EC R17), when Director fires OnPIP, its "Refresh Navigator"
-- event, which it fires when bindings, device names or media change [API 7_event/_1-RegisteringforSystemEvents.md,
-- 23_notification/_7-Refresh_Navigator.md], when the proxy sends BINDING_CHANGE_ACTION (projector/proxy.lua), at
-- Composer's page load (the SET_DEFAULT_INPUT naming no input that E2 recognises, seen on the house: proxy.lua hands
-- it here, so a dealer who changes a connection and opens the device's page sees it), at the proxy's
-- GET_DEFAULT_INPUT, which is no page load: the proxy sends it at its initialization [PP
-- 18_projector_proxy_commands/_7-GETDEFAULTINPUT.md, 28_tv_proxy_commands/_7-GETDEFAULTINPUT.md], and, since
-- neither notification has been seen on a controller yet, at a refresh of the rows once the last read is
-- INPUTS_ROW_MS old. The rows refresh at each poll's result, so that last resort catches a change within about two
-- minutes (the minute, then the next poll's result) while the polls run every 30 s (On), 60 s (Off: standby or
-- silence) or 2 s (the states between): not while Power State reads Not Answering (the polls back off from
-- POLL_BACKOFF_MS to POLL_BACKOFF_MAX_MS), and not while the device has no address (no polls; only the search
-- ladder's steps and the other occasions refresh), or under the proxy guard; the manual says so. These are reads of
-- Director's project, nothing on the network. `why` names the occasion; a change of the row is logged with it at
-- info, so the beta's log shows which path caught a binding change.
local INPUTS_ROW_MS = 60000

local function inputs_row(why)
	local ok, err = pcall(function()
		S.inputs_at = now()
		local proxy_id
		for id in pairs(C4:GetBoundConsumerDevices(C4:GetDeviceID(), PROXY_BINDING) or {}) do proxy_id = id end
		local list = {}
		for _, r in ipairs(inputs.TABLE) do
			local dev = proxy_id and C4:GetBoundProviderDevice(proxy_id, r.video) or nil
			local bound = (dev ~= nil and dev ~= 0) and (C4:GetDeviceDisplayName(dev) or tostring(dev)) or nil
			list[#list + 1] = { name = r.name, bound = bound }
		end
		local text = texts.inputs(list)
		if S.inputs_text ~= nil and text ~= S.inputs_text then
			log.info("the Inputs row changed (read at %s)", tostring(why or "a refresh"))
		end
		S.inputs_text = text
		row("Inputs", text)
	end)
	if not ok then log.warn("the Inputs row could not be read: %s", tostring(err)) end
end

local function refresh()
	local sf = O.surface
	if not sf or not O.power or S.refreshing then return end
	S.refreshing = true
	local ok, err = pcall(function()
		local found, why = pcall(family_rows)
		if not found then log.warn("the family lookup failed: %s", tostring(why)) end
		-- E5's last resort: the Inputs row once a minute at most, at a refresh
		if S.inputs_at ~= nil and now() - S.inputs_at >= INPUTS_ROW_MS then inputs_row("a refresh") end
		local ctx = rows_ctx()
		sf:status(rows.status(ctx))
		local items = rows.attention(ctx)
		sf:attention(items)
		-- G3 (docs/projector-driver-design.md §11): the row names several items by their titles; each item's line goes
		-- to the log when the set changes
		local said = texts.attention_log(items)
		if said ~= S.attention_said then
			S.attention_said = said
			log.info("Attention: %s", said)
		end
		sf:row("Control Ports", rows.ports(ctx))
		sf:found(rows.found(ctx))
		local at = rows.next_change(ctx)
		if at ~= S.row_at or not S.row_timer then
			if S.row_timer then S.row_timer:cancel() end
			S.row_timer, S.row_at = nil, at
			if at then
				S.row_timer = timer(math.max(1000, (at - epoch()) * 1000 + 500), function()
					S.row_timer, S.row_at = nil, nil
					refresh()
				end)
			end
		end
	end)
	S.refreshing = false
	if not ok then log.error("refreshing the rows failed: %s", tostring(err)) end
end

-- E5: OnPIP, Director's "Refresh Navigator" event [API 7_event/_1-RegisteringforSystemEvents.md and
-- _5.5-RegisterSystemEvent.md: C4:RegisterSystemEvent(C4SystemEvents["OnPIP"], 0), with OnSystemEvent(data)
-- implemented, _4.2-OnSystemEvent.md; _6.1-UnRegisterSystemEvent.md: C4:UnregisterSystemEvent(eventId, deviceId)],
-- registered at late init and given up at each teardown, so a late init run again (the dev loop's reload) holds one
-- registration. A runtime without the event table (the module specs) goes without it.
local function pip_event()
	if type(C4SystemEvents) ~= "table" then return nil end
	return C4SystemEvents["OnPIP"]
end

local function register_pip()
	local id = pip_event()
	if id == nil or type(C4.RegisterSystemEvent) ~= "function" then
		return log.debug("system events unavailable in this runtime: the Inputs row is read at refreshes only")
	end
	local ok, err = pcall(C4.RegisterSystemEvent, C4, id, 0)
	if ok then
		S.pip = id
	else
		log.warn("RegisterSystemEvent OnPIP: %s", tostring(err))
	end
end

local function unregister_pip()
	local id = S.pip
	S.pip = nil
	if id == nil or type(C4.UnregisterSystemEvent) ~= "function" then return end
	local ok, err = pcall(C4.UnregisterSystemEvent, C4, id, 0)
	if not ok then log.debug("UnregisterSystemEvent OnPIP: %s", tostring(err)) end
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

-- Whether a result is evidence about the projector at the bound address: it was read at that address (a result of
-- the address a dealer or a follow has left, or one that came with nothing bound, is no evidence of it) and the
-- address module has confirmed that address (not between a write of a followed address and its ARP confirmation).
-- The same two tests power:note applies (AF21, AF26); an error of the module counts as "confirmed", as there.
local function result_counts(result)
	local host = type(result) == "table" and result.host or nil
	if host ~= nil and host ~= address() then return false end
	local ok, verified = pcall(address_says, "verified", true)
	return not (ok and verified == false)
end

-- The queue's on_result: every exchange's result, for the evidence it carries. power:note drops a result that is no
-- evidence by its own rule (AF26); inputs, the picture and the binding's status take theirs from the same test, so that
-- a read of an address under confirmation can neither tell the proxy an input before the ON that waits for the
-- confirmation (TR4, PTA2) nor drive the Current Input, and a wrong device there never sets the binding online.
local function on_result(_, result)
	call("power", "note", result)
	if result_counts(result) then
		call("inputs", "note", result)
		call("picture", "note", result)
		if transport.evidence(result) == "answer" and O.surface then O.surface:binding_status(true) end
	end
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
	if new == "ON" and old ~= "ON" then inputs_row("a power-on") end   -- EC R17: at each power-on
	-- ARA1: a volume ramp ends when the projector leaves ON, whoever turned it off (the proxy halts one on a Control4
	-- OFF itself); only an audio frame has a ramp, and the frame ships dark.
	if old == "ON" and new ~= "ON" and config.AUDIO_FRAME == true then call("volume", "halt", "off") end
	if why.start and S.start_info and new ~= old then
		local info = S.start_info
		S.start_info = nil
		timer(1, function() start_record(info) end)   -- after this result's input was noted
	end
	refresh()
end

-- Beta 4 (§12 H2): whether the projector is steadily On: observed ON and no power intent running (an On still in its
-- input step, an Off from its first step to its landing, a resume). An error of the module counts as "no".
local function steady_on()
	local pw = O.power
	if pw == nil then return false end
	local ok, st = pcall(pw.state, pw)
	return ok and type(st) == "table" and st.observed == "ON" and st.intent == nil
end

-- inputs' on_input(current, outside, why): the row, the variable, the event,
-- INPUT_CHANGED (only for an input of section 3.4), awol.seen; and S4's count
-- of input changes a read saw with no %2INPT= datagram before it.
--
-- Beta 4 (§12 H2, amending v1-design S4): a change counts as a missed datagram only when all hold: the read came from
-- outside an input sequence, the device can hear UDP 4352, the projector is steadily On, and both the previous and the
-- new value are inputs of section 3.4 (rows, not "android" or "other"). The firmware sends %2INPT= only when its TV app
-- announces a change of input, nothing for ERR3 and nothing at an off (research 08 R2.4): a Control4 Off's read for the
-- power-off dialog (ERR3, "android"), a boot read that finds another row, and an excursion to Android while On are no
-- misses. The count is not reset when the projector leaves On: only a datagram resets it (on_hint).
local function on_input(_, outside)
	local cur, since = O.inputs:current()
	local prev = A.input_last
	A.input_last = cur
	if O.surface then O.surface:input(cur, since) end
	call("proxy", "input", cur)
	remember_seen("input", type(cur) == "table" and cur.pj or (cur == "android" and "ERR3") or (cur == "other" and "0")
		or nil)
	-- S4 counts only on a device that can hear UDP 4352, by its own socket or through the hub's forwards (`receiving`,
	-- address-follow section 8.5; `bound` alone on a status that says nothing of the hub)
	local ls = O.listener:status()
	local hears = ls.receiving
	if hears == nil then hears = ls.bound end
	if outside and A.input_seen and hears and type(prev) == "table" and type(cur) == "table" and steady_on() then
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
local function on_identity(verdict, info)
	if type(info) ~= "table" then return end
	row("MAC Address", texts.mac(info))
	row("Projector", texts.projector(info))
	if info.sver and A.sver and info.sver ~= A.sver then
		call("queue", "forget_unsupported", "firmware " .. tostring(info.sver))
		if O.store then O.store:delete("awol.unsupported") end
		if info.name == "AWOL" then A.reset = { old = A.sver, new = info.sver } end
	end
	A.sver = info.sver or A.sver
	-- The address module follows the identity's verdict (address-follow section 12.3): the compare with the page,
	-- which ends a pending change when the stored projector answers there, and T4 when another device does (once
	-- for each held episode, which the module counts).
	call("address", "sync")
	if verdict == "mismatch" then call("address", "mismatch") end
	refresh()
end

-- L2 (b): a device binds UDP 4352 at once when it gets an address, typed or written by a click, and starts the retry
-- schedule over (listener:rebind); the family's cached lookup is dropped, since the addresses changed. Nothing is
-- bound under the proxy guard, or while the listener is not running.
local function listen_on_address()
	local a = address()
	if a == S.listen_addr then return end   -- the same address told again (the edit's settle, a driver's write)
	S.listen_addr = a
	if O.family then O.family:forget() end
	local l = O.listener
	if blocked() or not l or not S.listening or not a then return end
	local ok, st = pcall(l.status, l)
	if ok and type(st) == "table" and st.bound then return end
	call("listener", "rebind")
end

-- The address module's on_change(info, record): a record of its own (adopted, followed, undone, an edit, a change
-- put back) goes to Last Action and its own ring, never into the command history (section 10.6, V37).
local function on_address_change(_, record)
	if type(record) == "table" and O.surface then O.surface:address_outcome(record) end
	listen_on_address()
	refresh()
end

-- The address module's on_edit(kind), EDIT_SETTLE_MS after the dealer changed or cleared the address on Connections
-- ▸ Network: v1's whole handler for that page (EC N3-N5), now run only for an edit that is the dealer's. The module
-- writes the Projector Address row itself. A change the driver wrote is no edit and reaches none of this.
local function on_address_edit(_)
	call("transport", "k01_close", "address changed")
	call("power", "hint", "address")
	if not address() then
		call("queue", "clear", "no address")
		if O.surface then O.surface:binding_status(false) end
	end
	listen_on_address()
	refresh()
end

-- power's on_timing(list, kind, at, info): the Power-On Timing row (power-timing section 6, 10.3).
local function on_timing(list, kind, at, info)
	if O.surface then O.surface:timing(texts.timing_row(list, kind, at, info)) end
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
	-- collect (#110): a full collection, so a TCP client tcp_tx let go is destroyed and Director frees its socket
	local ctx = { now = now, epoch = epoch, timer = timer, log = log, config = config,
		collect = function() collectgarbage("collect") end }
	for k, v in pairs(extra) do ctx[k] = v end
	return ctx
end

-- Persistence [API 26.5_persistence/_3-PersistGetValue.md, _4-PersistSetValue.md,
-- _2-PersistDeleteValue.md], the surface, TCP and the transport. The transport answers a PJLink authentication
-- seed only while the address module says the bound address is a confirmed projector (AF21: not between a write of a
-- followed address and its ARP confirmation).
local function build_core()
	O.store = store.new({ log = log,
		get = function(key) return C4:PersistGetValue(key) end,
		set = function(key, value) C4:PersistSetValue(key, value) end,
		delete = function(key) C4:PersistDeleteValue(key) end })
	O.store:load()
	O.surface = surface.new({ c4 = C4, log = log, seen = O.store:get("awol.seen"), by_code = inputs.by_code })
	-- API 14_lua_tcp_client/_1-Overview.md: C4:CreateTCPClient(), never before late init; none under the proxy guard
	-- (L3), so no exchange can reach the projector whatever asks for one.
	O.tx = tcp_tx.new(base_ctx({ client = function()
		if blocked() then return nil end
		return C4:CreateTCPClient()
	end }))
	local digests = C4:GetSupportedDigests()
	S.hash_md5 = type(digests) == "table" and digests.MD5 ~= nil
	O.transport = transport.new(base_ctx({ tx = O.tx, address = address, md5 = md5_hex,
		password = function() return Properties["PJLink Password"] end,
		on_health = function() refresh() end,
		verified = function() return address_says("verified", true) end }))
end

-- The identity [API 32_serial_network_device/_7-GetDeviceMAC.md] and the queue. The queue parks a state-changing job
-- while the address module settles a followed address (AF26) and tells it when a state-changing line was written to
-- the bound address (AF4); a result that went to another address proves nothing about the bound one.
local function build_identity()
	O.identity = M.identity.new(base_ctx({ store = O.store, address = address, on_change = on_identity,
		arp = function() return C4:GetDeviceMAC(NET_BINDING) end,
		override = function() return setting("mac") end,
		project = function() return Properties["MAC Address"] end,
		search = function() return O.listener ~= nil and (O.listener:search("identity")) or false end,
		listening = function() return O.listener ~= nil and O.listener:status().receiving == true end,
		settling = function() return address_says("settling", false) == true end,
		when_settled = function(fn)
			if O.address ~= nil and type(O.address.when_settled) == "function" then
				O.address:when_settled(fn)
			else
				fn()
			end
		end,
		on_candidate = function(ip, mac, source) call("address", "candidate", ip, mac, source) end }))
	O.queue = M.queue.new(base_ctx({ transport = O.transport, identity = O.identity, on_result = on_result,
		on_unsupported = on_unsupported,
		settling = function() return address_says("settling", false) == true end,
		proven = function(_, result)
			local host = type(result) == "table" and result.host or nil
			if host ~= nil and host ~= address() then return end
			call("address", "proven")
		end }))
end

-- Wake-on-LAN [API 32_serial_network_device/_22-SendWOL.md], inputs, the AVMT lane and the picture, the keys, volume,
-- and the UDP listener [API 33_server_sockets/_2-CreateServer.md, _3-DestroyServer.md;
-- 32_serial_network_device/_18-SendBroadcast.md]. Volume is built whatever AUDIO_FRAME says; only the proxy sends
-- it work, and only while the frame is declared.
local function build_features()
	-- Under the proxy guard (L3) nothing goes out: no wake, no UDP server, no broadcast.
	O.wol = M.wol.new(base_ctx({ send = function(mac, port)
		if blocked() then error("not sent: " .. blocked()) end
		C4:SendWOL(mac, port)
	end }))
	O.inputs = inputs.new(base_ctx({ queue = O.queue, on_input = on_input, on_outcome = on_outcome }))
	O.avmt = M.avmt.new(base_ctx({}))
	O.picture = M.picture.new(base_ctx({ queue = O.queue, on_outcome = on_outcome, on_blank = on_blank, avmt = O.avmt }))
	O.keys = M.keys.new(base_ctx({ queue = O.queue, ready = keys_ready, on_outcome = on_outcome }))
	O.volume = M.volume.new(base_ctx({ queue = O.queue, avmt = O.avmt, ready = keys_ready, on_outcome = on_outcome,
		on_mute = function(muted, output) call("proxy", "mute_changed", muted, output) end }))
	O.listener = M.listener.new(base_ctx({ address = address, on_hint = on_hint, on_ackn = on_ackn,
		create = function(port, delim, udp)
			if blocked() then return false, blocked() end
			return C4:CreateServer(port, delim, udp)
		end,
		destroy = function(port) C4:DestroyServer(port) end,
		broadcast = function(payload, port)
			if blocked() then error("not sent: " .. blocked()) end
			C4:SendBroadcast(payload, port)
		end,
		-- L2 (a): no address here while a device of the family has one: the port is left to it (projector/family.lua)
		yield = function() return O.family ~= nil and O.family:yield_to(address()) or nil end,
		mac = function() return (O.identity:mac()) end,
		on_status = function() refresh() end,
		-- the address feature and the hub (V46, V49), all late-bound: the hub and the address module are built later
		armed = function() return address_says("state", nil) == "armed" end,
		on_candidate = function(c) call("address", "candidate", c) end,
		forward = function(item, ip, port) return call("hub", "forward", item, ip, port) end,
		subscribed = function() return call("hub", "subscribed") == true end,
		retry_ms = function(attempt) return call("hub", "retry_ms", attempt) or hub.retry_ms(config, attempt) end,
		role = function() return call("hub", "role") end }))
end

-- The address feature (address-follow section 12.3): the finder, the follower, the hub and the address module,
-- every one reached by the others through late-bound references. Dormant by default: the writes wait for
-- ADDRESS_ADOPT, ADDRESS_FOLLOW and a measured controller, the hub for SHARE_UDP.
local function build_address()
	O.finder = M.finder.new(base_ctx({ listener = late("listener"), transport = late("transport"), hub = late("hub"),
		anchor = function() return (call("address", "anchor")) end,
		mac = function() return (call("identity", "mac")) end,
		override = function() return M.pjlink.mac(setting("mac")) end,
		bound = function() return address() end,
		id = function() return C4:GetDeviceID() end }))
	O.follower = M.follower.new(base_ctx({
		-- "" clears the binding, as Control4's own helper modules do (the page does not say) [API
		-- 32_serial_network_device/_16-SetBindingAddress.md: no NetConnect follows, departure AF-D1]
		set = function(host)
			if blocked() then error("not written: " .. blocked()) end
			C4:SetBindingAddress(NET_BINDING, host or "")
		end,
		address = late("address"), identity = late("identity"), transport = late("transport"),
		power = late("power"), queue = late("queue"), finder = late("finder") }))
	-- C4:SendToDevice(id, command, params, allowEmptyValues, logCommand) [API
	-- 32_serial_network_device/_19-SendToDevice.md]: the datagram messages carry full MACs, so Director does not log them.
	O.hub = hub.new(base_ctx({ listener = O.listener,
		send = function(id, command, params) C4:SendToDevice(id, command, params, false, false) end,
		siblings = function()
			local list = project_devices()
			if list == nil then return nil end
			local ids = {}
			for id in pairs(list) do ids[#ids + 1] = id end
			table.sort(ids, function(a, b)
				if type(a) == "number" and type(b) == "number" then return a < b end
				return tostring(a) < tostring(b)
			end)
			return ids
		end,
		my_id = function() return C4:GetDeviceID() end,
		mine = function()
			local info = O.identity:info()
			return { address = address(), mac = (O.identity:mac()), verdict = info.verdict,
				state = O.power ~= nil and O.power:state().observed or nil }
		end,
		on_dgram = function(item, ip, port) call("listener", "forwarded", item, ip, port) end }))
	O.address = M.address.new(base_ctx({ store = O.store, get = binding_address, row = function(text)
			row("Projector Address", text)
		end,
		project = function() return Properties["Projector Address"] end,
		identity = late("identity"), finder = late("finder"), follower = late("follower"), queue = late("queue"),
		power = late("power"), hub = late("hub"), transport = late("transport"), listener = late("listener"),
		-- an empty property reads On (AF13): a fresh device's table is empty at its first init
		switch = function() return setting("follow") ~= "Off" end,
		measured = os_measured, controller = controller_address, devices = project_devices,
		-- #77: the start line names the controller's software (os_ok keeps it in S.os_version)
		os_version = function() return S.os_version end,
		my_id = function() return C4:GetDeviceID() end,
		on_edit = on_address_edit, on_change = on_address_change }))
end

-- Power, the proxy [API 25_proxy/_6-SendToProxy.md] and the actions. The two delays are read from their properties
-- when an On is received (the exact keys are the XML's names, which carry spaces and parentheses), never again.
local function build_control()
	O.power = M.power.new(base_ctx({ queue = O.queue, transport = O.transport, wol = O.wol, identity = O.identity,
		inputs = O.inputs, picture = O.picture, store = O.store, address = address, on_state = on_state,
		on_outcome = on_outcome, on_timing = on_timing, address_object = late("address"),
		delays = {
			report_ms = function() return M.delays.report_ms((Properties or {})["Power On Delay (s)"], config) end,
			input_ms = function() return M.delays.input_ms(setting("input_delay"), config) end,
		} }))
	-- The proxy's kind (L5): this package's, projector, unless the guard found another; the guard itself (L3).
	local g = type(S.guard) == "table" and S.guard or {}
	O.proxy = M.proxy.new({ log = log, power = O.power, inputs = O.inputs, keys = O.keys, volume = O.volume,
		config = config, on_outcome = on_outcome, by_binding = inputs.by_binding, epoch = epoch,
		kind = g.proxy or family.PROXY, blocked = blocked,
		-- E5: the proxy's BINDING_CHANGE_ACTION, should Director send it, Composer's page load (SET_DEFAULT_INPUT
		-- naming no input) and the proxy's start (GET_DEFAULT_INPUT): the Inputs row is read again, `why` the
		-- command's name
		on_bindings = function(_, why) inputs_row(why or "BINDING_CHANGE_ACTION") end,
		send = function(cmd, params) C4:SendToProxy(PROXY_BINDING, cmd, params) end })
	O.proxy:register(dispatch)
	O.actions = M.actions.new(base_ctx({ transport = O.transport, queue = O.queue, identity = O.identity,
		listener = O.listener, power = O.power, picture = O.picture, keys = O.keys, surface = O.surface,
		texts = texts, on_outcome = on_outcome, address = address, pjlink = M.pjlink, evidence = transport.evidence,
		finder = late("finder"), address_object = late("address"), blocked = blocked }))
	O.actions:register(dispatch)
end

-- Every object stopped, the listener's (which destroys only the UDP server it holds) among them and the store's
-- last; every TCP client and link closed (tcp_tx.invalidate, AV A73); every timer cancelled. Nothing is sent to the
-- projector. The hub tells its siblings it is going first (AWOL_BYE, address-follow section 8.5), before the socket
-- it listens on is destroyed.
local STOP_ORDER = { "actions", "proxy", "volume", "power", "address", "follower", "finder", "hub", "keys", "picture",
	"avmt", "inputs", "wol", "listener", "identity", "queue", "transport", "tx", "surface", "store" }

local function teardown()
	call("hub", "bye")
	for _, name in ipairs(STOP_ORDER) do call(name, "stop") end
	tcp_tx.invalidate()
	cancel_timers()
	O, A = {}, {}
	S.debug_timer, S.start_info, S.row_timer, S.row_at, S.os_version = nil, nil, nil, nil, nil
	S.guard, S.also, S.siblings, S.listening, S.listen_addr = nil, nil, nil, nil, nil
	S.sibling_files, S.inputs_at, S.inputs_text, S.renamed_done = nil, nil, nil, nil
	unregister_pip()
end

-- What late init writes before the first read: the read-only rows, and
-- awol.controller against the controller's address (EC L16) [API
-- 32_serial_network_device/_5-GetControllerNetworkAddress.md]. The Projector Address row is the address module's
-- (AF28), written when it starts.
local function first_rows()
	local info = O.identity:info()
	A.sver = info.sver
	row("Power State", texts.power("UNKNOWN"))
	row("Current Input", texts.input(nil))
	row("Picture", texts.picture(nil))
	row("Projector", texts.projector(info))
	row("MAC Address", texts.mac(info))
	row("Power-On Timing", texts.TIMING_NONE)
	S.controller = controller_address()
	local before = O.store:get("awol.controller")
	if S.controller and before and before ~= S.controller then A.controller_moved = true end
	-- under the proxy guard (L3) the device's store is another package's: read, never written here
	if S.controller and not blocked() then O.store:put("awol.controller", S.controller) end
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
	if on then
		-- G3: the Attention row names several items by their titles and each item's line goes to the log at info,
		-- which only Debug Mode shows; log the lines of the items already shown now, not only at the next change
		S.attention_said = nil
		refresh()
	end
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

-- MAC Override (beta 3's MAC Address Override, §12 H5): the identity reads the setting itself; the MAC
-- Address row shows the MAC in use, and power reads again (it only reads). The hidden old row is kept in step.
dispatch.properties["MAC_Override"] = function()
	if not O.identity then return end
	step_renamed("mac")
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

-- Follow Address (beta 3's Find And Follow Address, §12 H5; V46, AF13): On (the default; an empty value reads On) or
-- Off. The module reads the switch itself wherever it matters; this tells it the property changed, so that it arms or
-- stands off at once. The two delays are read when an On is received (build_control); Input Delay (s)'s handler only
-- keeps its hidden old row in step.
dispatch.properties["Follow_Address"] = function()
	if not O.address then return end
	step_renamed("follow")
	call("address", "switched")
	refresh()
end

dispatch.properties["Input_Delay_(s)"] = function()
	if not O.store then return end
	step_renamed("input_delay")
end

-- The seven messages the devices of this driver send each other (section 3.13, address-follow section 8.3) arrive in
-- ExecuteCommand, so they are registered here at load: one that comes before this device's hub object exists (a
-- sibling's late init is earlier) is held by the module and handled first when the hub starts (hub.hold).
-- Dormant, they are ignored while SHARE_UDP is false.
for _, name in ipairs(hub.COMMANDS) do
	dispatch.commands[name] = function(params)
		if O.hub then
			O.hub:command(name, params)
		else
			hub.hold(name, params)
		end
	end
end

-- Dev loop -------------------------------------------------------------------

local function trimmed(value)
	return tostring(value or ""):match("^%s*(.-)%s*$")
end

-- Dev Server (a development-only row of driver.xml): host:port of tools/devserver.py;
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

-- Dev builds only (a release build loads no devloop): the Lua command window turns the address module's runtime
-- flags on, for the dev-loop check of address-follow section 13.7 (ADDRESS_ADOPT and ADDRESS_FOLLOW ship false, and
-- the flags can only be set true here; `measured` true also passes the measured-controller gate of AF24, for a
-- controller MEASURED_OS does not list yet). Not a command, not reachable from another driver's ExecuteCommand: only
-- the window (or a signed dev-loop command) can call a global.
if devloop then
	function AwolDevAddressFlags(adopt, follow, measured)
		return call("address", "flags", adopt, follow, measured)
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
	-- §12 H5: an old, hidden name changes nothing; the driver's own keep-in-step write is no news
	local renamed = RENAMED_BY[name]
	if renamed ~= nil and renamed.old == name then
		if S.step ~= nil and S.step[name] ~= nil and S.step[name] == prop_text(props[name]) then
			return log.debug("properties: %s kept in step with %s", name, renamed.new)
		end
		return log.info("properties: %s is replaced by %s; ignored", name, renamed.new)
	end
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
	for name in pairs(Properties or {}) do
		-- §12 H5: the old names are the copy's, not the replay's
		local renamed = RENAMED_BY[name]
		if renamed == nil or renamed.old ~= name then names[#names + 1] = name end
	end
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

-- Late init (section 4.18, V62): the objects in dependency order (store, tcp_tx,
-- transport, queue, identity, wol, inputs, avmt and picture, keys, volume,
-- listener, finder, follower, hub, address, power, proxy, actions), the
-- properties replayed, the OS check, the rows, awol.unsupported, the listener,
-- the hub, the address module, then power:start, which only reads.
function OnDriverLateInit(dit)
	teardown()
	S.os_old = os_ok() == false
	-- 2.0 (docs/projector-driver-design.md L1, L3): the family's lookups, and the proxy guard before anything is built
	build_family()
	build_core()
	-- §12 H5: the renamed properties, before any object reads a setting; their old rows hidden, now and again later
	carry_renamed()
	hide_renamed()
	for _, ms in ipairs(HIDE_AGAIN_MS) do timer(ms, hide_renamed) end
	build_identity()
	build_features()
	build_address()
	build_control()
	first_rows()
	replay_properties()
	show_driver_version(1)
	restore_unsupported()
	-- The listener first, then the hub (it asks the listener for its role), then the address module (it reconciles
	-- the page with its record before any read goes out), then power, which only reads. Under the proxy guard none
	-- of them starts: the device sends nothing, binds nothing and writes nothing, and its rows say why.
	if blocked() then
		log.warn("late init (%s): %s, and this package drives only projector-proxy devices: nothing is started",
			tostring(dit), blocked())
	else
		O.listener:start()
		S.listening, S.listen_addr = true, address()
		O.hub:start()
		O.address:start(dit)
		O.power:start(dit)
	end
	local intent = O.power:state().intent
	S.start_info = { dit = dit, resumed = dit == "DIT_UPDATING" and intent ~= nil }
	inputs_row("start")
	register_pip()   -- E5: the Inputs row follows binding changes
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
	hub.clear()   -- a message held for a hub that will never be built
end

-- Deleted from the project: the same, and no command to the projector (EC L7)
-- [API 22_miscellaneous/_26-OnDriverRemovedFromProject.md].
function OnDriverRemovedFromProject()
	cancel_version_timer()
	teardown()
	hub.clear()
end

-- The address typed or cleared on Connections ▸ Network (EC N3-N5) [API
-- 32_serial_network_device/_28-OnNetworkBindingChanged.md]. The address module decides what it was: it compares the
-- page with the address it knows (a change the driver wrote itself is no edit, and an edit that raised no callback
-- is found by the same compare) and, EDIT_SETTLE_MS later, calls on_address_edit for a dealer's edit or a clear
-- (v1's handler). Nothing else happens here.
function OnNetworkBindingChanged(binding)
	if tonumber(binding) ~= NET_BINDING or not O.address then return end
	call("address", "edited")
	listen_on_address()   -- L2 (b): at once, not EDIT_SETTLE_MS later
end

-- E5: Director's OnPIP, registered at late init (register_pip): bindings, device names or media changed [API
-- 7_event/_1-RegisteringforSystemEvents.md]. The Inputs row is read again, and the family's cached lookup dropped,
-- since a device of the family may have been added, renamed or deleted. The data is event specific and undocumented
-- [API 7_event/_4.2-OnSystemEvent.md]: logged at debug, cut short, and not read.
function OnSystemEvent(data)
	if not late_init_done or not O.surface then return end
	log.debug("OnSystemEvent: %s", tostring(data):sub(1, 200))
	if O.family then O.family:forget() end
	inputs_row("OnPIP")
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
