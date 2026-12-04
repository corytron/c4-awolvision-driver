-- The display proxy on binding 5001 (docs/v1-design.md, sections 4.16 and 6.5).
--
-- Commands: the union of the tv and projector proxies' commands (PP
-- 28_tv_proxy_commands/, 18_projector_proxy_commands/), so nothing here
-- depends on which proxy driver.xml declares (V2, pending K12), plus the
-- plain d-pad names neither page lists (AV A10). Every command name is
-- accepted: one this table does not know ends as "Not supported by the
-- projector" in Last Action and a debug line, never an error (AV A9).
--
-- Notifications: ON, OFF and INPUT_CHANGED, each only from evidence and
-- never twice in a row (section 6.5, AC7): ON at the first answer after off
-- (or, for a boot a Control4 ON caused, when power's report hold ends: V38,
-- TR4), OFF at confirmed silence (departure D1), INPUT_CHANGED after a
-- read-back of an input of section 3.4, held back while the ON waits and
-- sent right after it. With AUDIO_FRAME true one more: MUTE_CHANGED, only
-- after a discrete mute that was written and read back equal (ARA2, V52);
-- VOLUME_LEVEL_CHANGED is never sent (V15, no level exists). The proxy never
-- selects a source or turns a room off (AV A18, EC R11).
--
-- Volume and mute: while AUDIO_FRAME (config.lua) is false they are refused
-- with the reason "volume" (V15, AV A12) and volume.lua is never called. With
-- it true they go to projector/volume.lua (section 4.25): PULSE_VOL_* a step,
-- START_VOL_* and SET_VOL_UP a bounded ramp, STOP_VOL_* ends one, MUTE_ON,
-- MUTE_OFF and MUTE_TOGGLE a mute, and a Control4 OFF ends a ramp that runs
-- (ARA1: volume:halt); the level, tone, balance and loudness commands are
-- refused "steps only". volume.lua refuses the routed ones while the projector
-- is off or starting and writes their records; this file writes only the
-- refusals. All the audio code sits in one block ("Audio" below), the seam
-- for a projector/proxy_audio.lua if the work split ever adds that file.
--
-- Since 2.0 (docs/projector-driver-design.md L3, L5, L6) the package declares the projector proxy, and two
-- things depend on which proxy the device has, read at late init (ctx.kind, projector/family.lua):
--  * On the projector proxy a START_<dir> of the d-pad (and of the other held keys) is one press, never a
--    repeating hold: the projector pages list START_UP and START_RIGHT and no STOP_ at all (PP
--    18_projector_proxy_commands/, research 09 section 4.1), so a hold would repeat until KEY_HOLD_MAX_MS.
--    Every STOP_<dir> that arrives is logged whatever Debug Mode says, so the beta shows whether the proxy
--    sends them (K4, check B4); it releases nothing, since nothing is held. Departure D5 of the contract.
--    Any other kind (the tv proxy of 1.0, or none given, as the module specs build it) keeps v1's holds.
--  * ctx.blocked() answering a reason (the proxy guard: this package must not drive a device with another
--    proxy) refuses every command with the reason "wrong_proxy", one outcome each, and sends nothing; a
--    STOP_<dir> and the logged-only commands stay logged only.
-- Every command of the projector pages ends in a defined outcome (proxy_spec walks the list); START_SCAN_FWD
-- and START_SCAN_REV, the two only those pages have, end as "not supported": the projector has no transport.
--
-- Beta 2 (docs/projector-driver-design.md §10, #48), two commands that make no record, under the guard too:
--  * E2: Composer sends SET_DEFAULT_INPUT naming binding 0 each time a device's page loads (HOUSE, 2026-12-04).
--    One that names no input (0, empty, or no binding id at all) is logged at debug only, so Last Action keeps the
--    real last action; one that names an input is still refused "choose an input" (AV A15).
--  * E5: BINDING_CHANGE_ACTION, the amplifier proxy's notice that a binding changed (PP 4_amplifier_proxy_commands/
--    _2-BINDING_CHANGE_ACTION.md; no tv or projector page lists it), is logged and handed to ctx.on_bindings (the
--    driver reads its Inputs row again), never "not supported". E5's "read at the next page refresh" is the page load
--    E2 recognises (a SET_DEFAULT_INPUT naming no input, seen on the house): it goes to ctx.on_bindings too, with no
--    binding id, so a dealer who changes a connection and opens the device's page sees it at that page load. A
--    GET_DEFAULT_INPUT goes there the same way, but it is no sign of a page load: the proxy sends it at its own
--    initialization (PP 18_projector_proxy_commands/_7-GETDEFAULTINPUT.md, 28_tv_proxy_commands/_7-GETDEFAULTINPUT.md),
--    so it reads the row once more when the proxy starts, which costs a read of Director's project and nothing else.
--
--   local px = proxy.new({ log, send = fn(cmd, params), power, inputs, keys, volume, config, on_outcome,
--                          by_binding = inputs.by_binding, epoch = os.time,
--                          kind = "projector" | "tv" | nil, blocked = fn() -> reason | nil,
--                          on_bindings = fn(binding_id | nil, why) })   -- why: the command's name
--                           -- config defaults to projector.config; volume only matters with AUDIO_FRAME
--   px:register(dispatch)   -- dispatch.binding(5001)
--   px:power(on)            -- ON or OFF, only when it differs from the last sent (the first always)
--   px:state(new, old, why) -- the power state machine's transition, as section 6.5 says; also power's
--                           --   report_released (the ON that waited) and report_cancelled (it never goes)
--   px:input(row)           -- INPUT_CHANGED { INPUT = row.video }, only for a new input of section 3.4;
--                           --   false, "held" while power:state().report_at is set
--   px:mute_changed(muted, output)  -- MUTE_CHANGED { output, MUTE }; volume's on_mute; AUDIO_FRAME only
--   px:command(name, params)  px:stop()

local M = {}

M.BINDING = 5001

-- The only notifications this driver sends (PP 29_tv_protocol_notifications/
-- _8-OFF.md, _9-ON.md, _5-INPUTCHANGED.md, _7-MUTECHANGED.md; PP
-- 17_projector_protocol_notifications/ _8-OFF.md, _9-ON.md, _5-INPUTCHANGED_.md,
-- _7-MUTECHANGED.md). MUTE_CHANGED goes out only from Proxy:mute_changed.
M.NOTIFICATIONS = { ON = true, OFF = true, INPUT_CHANGED = true, MUTE_CHANGED = true }

-- Navigation: a pulse presses once; START_ holds, STOP_ releases (AV A11).
M.KEYS = {
	UP = "up", DOWN = "down", LEFT = "left", RIGHT = "right", ENTER = "ok",
	BACK = "back", CANCEL = "back", EXIT = "back",
	MENU = "menu", SETTINGS = "settings", HOME = "home",
}
M.HELD = {
	UP = "up", DOWN = "down", LEFT = "left", RIGHT = "right", ENTER = "ok",
	MENU = "menu", SETTINGS = "settings", HOME = "home",
}

-- Input cycling and the projector's own default input: refused (AV A14, A15).
M.CHOOSE_INPUT = { PULSE_INPUT = true, INPUT_TOGGLE = true, TV_VIDEO = true, SET_DEFAULT_INPUT = true }
-- Logged, nothing sent, no Last Action (AV A15, A16; EC R5, R15). CONNECT_OUTPUT
-- is on no tv or projector page (only DISCONNECT_OUTPUT is); it is here until K4
-- shows what Director really sends with a source pick (V45, AR section 9 finding 6).
M.LOG_ONLY = { GET_DEFAULT_INPUT = true, DISCONNECT_OUTPUT = true, CONNECT_OUTPUT = true }
-- E5: a binding changed (the amplifier page's name; see the header).
M.BINDING_CHANGE = "BINDING_CHANGE_ACTION"

local Proxy = {}
Proxy.__index = Proxy

function M.new(ctx)
	ctx = ctx or {}
	return setmetatable({
		log = ctx.log or require("common.log"),
		send_fn = ctx.send,
		power_obj = ctx.power,
		inputs = ctx.inputs,
		keys = ctx.keys,
		volume = ctx.volume,
		config = ctx.config or require("projector.config"),
		on_outcome = ctx.on_outcome,
		by_binding = ctx.by_binding,
		epoch = ctx.epoch or os.time,
		kind = ctx.kind,
		blocked_fn = ctx.blocked,
		on_bindings = ctx.on_bindings,
		last_power = nil,
		last_input = nil,
		held_input = nil, -- the input to tell right after the ON that waits (TR4)
		unreported = false, -- a boot whose report hold was cancelled: no INPUT_CHANGED until its ON or its end
		stopped = false,
	}, Proxy)
end

function Proxy:stop()
	self.stopped = true
end

-- Calls into another object run under pcall, the error logged (section 4.1).
local function try(self, what, fn, ...)
	if type(fn) ~= "function" then
		self.log.error("proxy: %s is not available", what)
		return false
	end
	local ok, a, b = pcall(fn, ...)
	if not ok then
		self.log.error("proxy: %s failed: %s", what, tostring(a))
		return false
	end
	return true, a, b
end

local function method(obj, name)
	return obj and obj[name]
end

local function outcome(self, record)
	record.at = record.at or self.epoch()
	record.from = record.from or "proxy"
	try(self, "on_outcome", self.on_outcome, record)
end

-- C4:SendToProxy(5001, name, params) through ctx.send (API 25_proxy/_6-SendToProxy.md:
-- a NOTIFY from binding 1000 up; a table even when empty, AV A20).
local function notify(self, name, params)
	if not M.NOTIFICATIONS[name] then
		self.log.error("proxy: %s is not a notification this driver sends", tostring(name))
		return false
	end
	self.log.debug("proxy: notify %s", name)
	return (try(self, "send " .. name, self.send_fn, name, params or {}))
end

-- A key as Director spells it varies ("INPUT", "Input Binding ID", "InputBindingID"): keys compare
-- upper-cased with spaces and underscores removed (AR section 9 finding 5).
local function squash(key)
	return (tostring(key):upper():gsub("[ _]", ""))
end

-- A parameter by name; `names` are in squashed form, most wanted first. Of two keys that squash alike the
-- first in sorted order wins, so the answer never depends on pairs()'s order.
local function param(params, ...)
	if type(params) ~= "table" then
		return nil
	end
	local keys = {}
	for k in pairs(params) do
		if type(k) == "string" then
			keys[#keys + 1] = k
		end
	end
	table.sort(keys)
	for _, want in ipairs({ ... }) do
		for _, k in ipairs(keys) do
			if squash(k) == want then
				return params[k]
			end
		end
	end
	return nil
end

-- The names of a command's parameters, sorted, never their values: K4 reads which keys Director sends.
local function key_names(params)
	local names = {}
	for k in pairs(type(params) == "table" and params or {}) do
		names[#names + 1] = tostring(k)
	end
	table.sort(names)
	return table.concat(names, ", ")
end

-- E2: a SET_DEFAULT_INPUT that names no input: no binding id, an empty one, or 0. The key is matched as SET_INPUT's
-- is: the house saw BINDING_ID; the pages name InputBindingID (PP 18_projector_proxy_commands/_53 SETDEFAULTINPUT.md,
-- 28_tv_proxy_commands/_54 SETDEFAULTINPUT.md).
local function names_no_default(name, params)
	if name ~= "SET_DEFAULT_INPUT" then
		return false
	end
	local raw = param(params, "BINDINGID", "INPUTBINDINGID", "INPUT")
	if raw == nil then
		return true
	end
	local text = tostring(raw):match("^%s*(.-)%s*$")
	return text == "" or tonumber(text) == 0
end

-- E5: the driver reads its Inputs row again (ctx.on_bindings, under pcall), `why` the command that asked.
local function reread(self, id, why)
	if type(self.on_bindings) == "function" then
		try(self, "on_bindings", self.on_bindings, id, why)
	end
end

-- The commands that make no record (the header's E2 and E5): true when `name` was one of them. A page load (E2's
-- SET_DEFAULT_INPUT naming no input), the proxy's start (GET_DEFAULT_INPUT, PP 18/_7) and BINDING_CHANGE_ACTION read
-- the Inputs row again.
local function quiet(self, name, params)
	if names_no_default(name, params) then
		self.log.debug("proxy: SET_DEFAULT_INPUT naming no input logged, nothing sent (Composer sends it when a page "
			.. "loads; parameters: %s); the Inputs row is read again", key_names(params))
		reread(self, nil, name)
		return true
	elseif name == "GET_DEFAULT_INPUT" then
		self.log.debug("proxy: GET_DEFAULT_INPUT logged, nothing sent (the proxy sends it when it starts); the Inputs "
			.. "row is read again")
		reread(self, nil, name)
		return true
	elseif name == M.BINDING_CHANGE then
		local id = param(params, "BINDINGID")
		self.log.debug("proxy: %s for binding %s: the Inputs row is read again", name, tostring(id))
		reread(self, tonumber(id), name)
		return true
	end
	return false
end

-- Audio (AUDIO_FRAME, V52; AR section 5.4) ------------------------------------------
-- Everything below, up to "Notifications", is the audio part of this file and depends on nothing after
-- it: the tables, the commands' routing to volume.lua and MUTE_CHANGED.

-- The audio outputs of PP 28_tv_proxy_commands/_55 SETINPUT.md's usage note (Audio Outputs = 4000 to
-- 4999); 4000 is the first of the driver's (optical).
M.AUDIO_OUTPUT = 4000
M.AUDIO_OUTPUT_MAX = 4999

-- Volume and mute, refused while AUDIO_FRAME is false (V15, AV A12).
function M.is_volume(name)
	return name:find("^PULSE_VOL_") ~= nil or name:find("^START_VOL_") ~= nil or name:find("^STOP_VOL_") ~= nil
		or name:find("^SET_VOL") ~= nil or name:find("^MUTE_") ~= nil
end

-- Under AUDIO_FRAME: the commands volume.lua takes, by direction or mute state. STOP_VOL_* is on no tv or
-- projector page (AR section 5.2): accepted by name, it ends a ramp if one arrives.
M.VOLUME_STEP = { PULSE_VOL_UP = "up", PULSE_VOL_DOWN = "down" }
M.VOLUME_RAMP = { START_VOL_UP = "up", START_VOL_DOWN = "down", SET_VOL_UP = "up" }
M.VOLUME_RAMP_STOP = { STOP_VOL_UP = "up", STOP_VOL_DOWN = "down" }
M.MUTE = { MUTE_ON = "On", MUTE_OFF = "Off", MUTE_TOGGLE = "Toggle" }

-- Level, tone, balance and loudness: no level exists to set (FW, 08 R1.2, R1.5), so these are refused
-- with the reason "steps_only" (texts.REASONS: "the projector sets volume in steps only", AR section 5.4);
-- the names are those of PP 28_tv_proxy_commands/ and 18_projector_proxy_commands/.
local TONE_WORDS = { "BALANCE", "BASS", "TREBLE", "LOUDNESS" }
function M.is_level_or_tone(name)
	if name == "SET_VOLUME_LEVEL" then
		return true
	end
	for _, word in ipairs(TONE_WORDS) do
		if name:find(word, 1, true) then
			return true
		end
	end
	return false
end

local function audio_on(self)
	return self.config.AUDIO_FRAME == true
end

-- The audio output id a volume or mute command carried (OutputBindingID on the pages, Output Binding ID on
-- SET_INPUT's), when it is one of the audio outputs (4000 to 4999); nil otherwise.
local function output_of(params)
	local id = tonumber(param(params, "OUTPUTBINDINGID", "OUTPUT", "OUTPUTID"))
	if id ~= nil and id == math.floor(id) and id >= M.AUDIO_OUTPUT and id <= M.AUDIO_OUTPUT_MAX then
		return id
	end
	return nil
end

-- K19 reads this: the names of the parameters of an audio command, and the output parameter as it came (an
-- integer binding id, nothing private, cut at 32 characters), whether or not output_of accepts it.
local function log_audio_params(self, name, params)
	local raw = param(params, "OUTPUTBINDINGID", "OUTPUT", "OUTPUTID")
	self.log.debug("proxy: %s parameters: %s; output parameter: %s", name, key_names(params),
		raw == nil and "none" or tostring(raw):sub(1, 32))
end

-- A Control4 OFF ends a ramp that runs, now (ARA1, AR section 5.4): volume:halt("off") writes the run's
-- record with `ended` = "off". Only with AUDIO_FRAME true: with it false volume.lua is never called.
local function halt_volume(self)
	if not audio_on(self) then
		return
	end
	local ok, ended = try(self, "volume:halt", method(self.volume, "halt"), self.volume, "off")
	if ok and ended then
		self.log.debug("proxy: OFF ended a volume run")
	end
end

-- The volume and mute commands under AUDIO_FRAME (V52), through volume.lua (section 4.25). Returns what it
-- did, or nil for a name that is not this table's (it then ends as an unsupported command).
local function audio_command(self, name, params)
	local vo = self.volume
	local dir = M.VOLUME_STEP[name]
	if dir then
		log_audio_params(self, name, params)
		try(self, "volume:step", method(vo, "step"), vo, dir, "proxy")
		return "volume"
	end
	dir = M.VOLUME_RAMP[name]
	if dir then
		log_audio_params(self, name, params)
		try(self, "volume:hold", method(vo, "hold"), vo, dir)
		return "hold"
	end
	dir = M.VOLUME_RAMP_STOP[name]
	if dir then
		log_audio_params(self, name, params)
		try(self, "volume:release", method(vo, "release"), vo, dir)
		return "release"
	end
	local state = M.MUTE[name]
	if state then
		log_audio_params(self, name, params)
		try(self, "volume:mute", method(vo, "mute"), vo, state, "proxy", output_of(params))
		return "mute"
	end
	if M.is_level_or_tone(name) then
		-- Whatever the power state: nothing about this refusal depends on the projector, and section 10.6
		-- has one text for it. (The routed commands above are refused projector_off or projector_starting by
		-- volume.lua while the projector is not on; these never reach it.)
		self.log.debug("proxy: %s refused: the projector sets volume in steps only", name)
		outcome(self, { cmd = "unsupported", what = name, result = "refused", reason = "steps_only" })
		return "refused"
	end
	return nil
end

-- MUTE_CHANGED { output, MUTE }: volume.lua's on_mute, called only after a discrete mute that was written
-- and read back equal (ARA2, V52), for the state written, with the output id the command carried, else 4000
-- (an id outside 4000 to 4999, a video output say, is not an audio output: 4000 as well; K19's log line above
-- shows what Director sends). Not deduplicated: Control4 is told after each command (AV A91). The parameter
-- spelling is the tv page's (PP 29_tv_protocol_notifications/_7-MUTECHANGED.md: output INT, MUTE BOOL); how
-- the BOOL travels through SendToProxy is ASSUMED (a native boolean, as the owner's Hue drivers send) and
-- which spelling Director takes is K19's to log. Never sent with AUDIO_FRAME false.
function Proxy:mute_changed(muted, output)
	if self.stopped then
		return false
	end
	if not audio_on(self) then
		self.log.debug("proxy: MUTE_CHANGED not sent: the audio frame is off")
		return false
	end
	local id = tonumber(output)
	if id == nil or id ~= math.floor(id) or id < M.AUDIO_OUTPUT or id > M.AUDIO_OUTPUT_MAX then
		id = M.AUDIO_OUTPUT
	end
	return notify(self, "MUTE_CHANGED", { output = id, MUTE = muted and true or false })
end

-- Notifications -----------------------------------------------------------------

function Proxy:power(on)
	if self.stopped then
		return false
	end
	on = on and true or false
	if self.last_power == on then
		return false
	end
	if notify(self, on and "ON" or "OFF", {}) then
		self.last_power = on
		if on then
			self.unreported = false
		end
		return true
	end
	return false
end

-- Whether power is holding the ON back (PT3): power:state().report_at is set from the boot's first contact
-- until the release or the cancel. true or false; nil when power cannot say (no state(), it fails or answers
-- no table): a power object with no state() holds nothing (a spec double, v1's power).
local function report_pending(self)
	if type(method(self.power_obj, "state")) ~= "function" then
		return nil
	end
	local ok, st = try(self, "power:state", self.power_obj.state, self.power_obj)
	if not ok or type(st) ~= "table" then
		return nil
	end
	return st.report_at ~= nil
end

-- The held INPUT_CHANGED, right after the ON that released it (TR4): only if the ON is told (this call
-- sent it, or it was told before) and the input differs from the last one sent.
local function flush_input(self)
	local video = self.held_input
	self.held_input = nil
	if video ~= nil and video ~= self.last_input and notify(self, "INPUT_CHANGED", { INPUT = video }) then
		self.last_input = video
	end
end

local function tell_on(self)
	local sent = self:power(true)
	if sent or self.last_power == true then
		self.unreported = false
		flush_input(self)
	end
	return sent
end

-- Section 6.5: ON at the first answer or up after OFF, UNKNOWN or
-- UNREACHABLE (the machine enters BOOTING or ON); OFF when silence is
-- confirmed (the machine enters OFF). Nothing at WAKING (the Wake-on-LAN),
-- SHUTTING_DOWN (the off's receipt), UNREACHABLE or UNKNOWN.
-- projector/power.lua's on_state(new, old, why) says itself what to tell
-- (why.proxy = "ON" | "OFF" | nil): when why has that shape, it decides.
-- Power's report hold (power-timing PT3, PT4): the BOOTING call carries no
-- proxy while the ON waits; the release is on_state(obs, obs, why) with
-- why.reason "report_released" and why.proxy "ON", and tells ON (a release
-- without the proxy field does too); a cancel at a Control4 OFF has why.reason
-- "report_cancelled" and tells nothing. An INPUT_CHANGED held for the ON is
-- dropped on the cancel and whenever `new` is neither BOOTING nor ON (TR2, TR4).
function Proxy:state(new, _, why)
	if self.stopped then
		return false
	end
	local kind = type(why) == "table" and why.reason or nil
	if kind == "report_cancelled" then
		self.held_input = nil
		self.unreported = true
		return false
	end
	if new ~= nil and new ~= "BOOTING" and new ~= "ON" then
		self.held_input = nil
		self.unreported = false
	end
	if type(why) == "table" and (why.proxy ~= nil or why.events ~= nil or kind == "report_released") then
		local tell = why.proxy
		if tell == nil and kind == "report_released" then
			tell = "ON"
		end
		if tell == "ON" then
			return tell_on(self)
		elseif tell == "OFF" then
			return self:power(false)
		end
		return false
	end
	if new == "BOOTING" or new == "ON" then
		return tell_on(self)
	elseif new == "OFF" then
		return self:power(false)
	end
	return false
end

-- INPUT_CHANGED { INPUT = video id }: only for a new input of section 3.4. While power holds the ON back
-- the input waits (the latest one wins) and goes right after the ON (TR4); after a cancelled hold it is not
-- sent, since Control4 was never told the projector is on.
function Proxy:input(row)
	if self.stopped or type(row) ~= "table" then
		return false
	end
	local video = tonumber(row.video)
	if video == nil then
		return false
	end
	if self.unreported then
		self.log.debug("proxy: INPUT_CHANGED %d not sent: the ON of this boot was never told", video)
		return false, "unreported"
	end
	local pending = report_pending(self)
	if pending then
		self.held_input = video
		self.log.debug("proxy: INPUT_CHANGED %d held until the ON", video)
		return false, "held"
	end
	if pending == false and self.held_input ~= nil then
		-- An input waited for the ON, and no hold is pending now: it ended with no call telling this object
		-- how (a release or a cancel that notified would have cleared it). That is power's cancel without a
		-- notification (power_hold.lua at a desired off), or an ON this object could not send: Control4 has
		-- not been told the ON of this boot, so it ends as report_cancelled does (TR2, TR4).
		self.held_input = nil
		self.unreported = true
		self.log.warn("proxy: the report hold ended without a call: INPUT_CHANGED %d not sent, none held back", video)
		return false, "unreported"
	end
	self.held_input = nil -- power cannot say (pending nil): this input is the latest, and goes now
	if video == self.last_input then
		return false
	end
	if notify(self, "INPUT_CHANGED", { INPUT = video }) then
		self.last_input = video
		return true
	end
	return false
end

-- Commands -----------------------------------------------------------------------

-- PASSTHROUGH_COMMAND as it was built: the exact name in any case. PASSTHROUGH is ASSUMED (v1 section 4.16)
-- and goes, with this function, if K4 never sees it sent.
local function passthrough_command(params)
	if type(params) ~= "table" then
		return nil
	end
	for k, v in pairs(params) do
		if type(k) == "string" and k:upper() == "PASSTHROUGH_COMMAND" then
			return v
		end
	end
	return nil
end

-- PT12: false while a Control4 ON runs and its input step has not finished, so the SET_INPUT folds into
-- that ON through request_on; also false while the projector is not on (A92: a lone SET_INPUT wakes it).
local function takes_input(self)
	local ok, is = try(self, "power:takes_input", method(self.power_obj, "takes_input"), self.power_obj)
	return ok and is == true
end

local function set_input(self, params)
	self.log.debug("proxy: SET_INPUT parameters: %s", key_names(params))
	local raw = param(params, "INPUT", "INPUTBINDINGID")
	local id = tonumber(raw)
	if id == nil then
		self.log.warn("proxy: SET_INPUT without an input binding (%s)", tostring(raw))
		return outcome(self, { cmd = "input", result = "refused", reason = "no_input_given" })
	end
	-- Refused before anything moves when the id is not in section 3.4 (EC
	-- R16). Without by_binding, inputs:want (on) or power (off) decides.
	if self.by_binding ~= nil then
		local found, row = try(self, "inputs.by_binding", self.by_binding, id)
		if not found or type(row) ~= "table" then
			self.log.warn("proxy: SET_INPUT %d: no such input on this projector", id)
			return outcome(self, { cmd = "input", what = tostring(id), result = "refused", reason = "no_input",
				detail = { id = id } })
		end
	end
	if takes_input(self) then
		local inputs = self.inputs
		local ok, wanted, why = try(self, "inputs:want", method(inputs, "want"), inputs, id)
		if not ok then
			return outcome(self, { cmd = "input", what = tostring(id), result = "failed", reason = "error" })
		elseif wanted == nil then
			self.log.warn("proxy: SET_INPUT %d: %s", id, tostring(why))
			return outcome(self, { cmd = "input", what = tostring(id), result = "refused", reason = "no_input",
				detail = { id = id } })
		end
		-- The input sequence ends in its own outcome record (inputs' on_outcome).
		try(self, "inputs:apply", method(inputs, "apply"), inputs, "proxy", function(result, detail)
			self.log.debug("proxy: SET_INPUT %d ended %s %s", id, tostring(result), tostring(detail))
		end)
		return
	end
	try(self, "power:request_on", method(self.power_obj, "request_on"), self.power_obj,
		{ input = id, from = "proxy" })
end

local function press(self, key)
	try(self, "keys:press", method(self.keys, "press"), self.keys, key, "proxy")
end

-- The projector proxy: a START_ is one press (L5).
local function single_press(self)
	return self.kind == "projector"
end

-- A line whatever Debug Mode says (common/log.lua's always), for what the beta must show (K4, B4).
local function always(self, fmt, ...)
	local fn = self.log.always or self.log.info
	if type(fn) == "function" then
		pcall(fn, fmt, ...)
	end
end

-- The proxy guard's reason, or nil (L3).
local function blocked(self)
	if type(self.blocked_fn) ~= "function" then
		return nil
	end
	local ok, why = pcall(self.blocked_fn)
	return ok and why or nil
end

-- Under the proxy guard: the commands that stay logged only, and every other one refused, one outcome each.
local BLOCKED_CMD = { ON = "on", OFF = "off", SET_INPUT = "input" }

local function refuse_blocked(self, name, why)
	local held = name:match("^STOP_(.+)$")
	if M.LOG_ONLY[name] or (held and M.HELD[held]) then
		self.log.debug("proxy: %s logged, nothing sent (%s)", name, tostring(why))
		return "logged"
	end
	local start = name:match("^START_(.+)$")
	local key = M.KEYS[name] or (start and M.HELD[start]) or nil
	local cmd = BLOCKED_CMD[name] or (key and "key") or "unsupported"
	self.log.warn("proxy: %s refused: %s", name, tostring(why))
	outcome(self, { cmd = cmd, what = key or (cmd == "unsupported" and name or nil), result = "refused",
		reason = "wrong_proxy" })
	return "refused"
end

-- One command, by its name as Director sends it. Returns what it did, for the
-- log and the specs: "power", "input", "key", "hold", "release", "volume",
-- "mute", "logged", "refused" or "unsupported".
function Proxy:command(name, params, depth)
	if self.stopped then
		return nil
	end
	if type(name) ~= "string" or name == "" then
		self.log.debug("proxy: a command with no name")
		return "logged"
	end
	if quiet(self, name, params) then
		return "logged"
	end
	local why = name ~= "PASSTHROUGH" and blocked(self) or nil
	if why then
		return refuse_blocked(self, name, why)
	end
	if name == "ON" then
		try(self, "power:request_on", method(self.power_obj, "request_on"), self.power_obj, { from = "proxy" })
		return "power"
	elseif name == "OFF" then
		halt_volume(self)
		try(self, "power:request_off", method(self.power_obj, "request_off"), self.power_obj, { from = "proxy" })
		return "power"
	elseif name == "SET_INPUT" then
		set_input(self, params)
		return "input"
	elseif M.KEYS[name] then
		press(self, M.KEYS[name])
		return "key"
	end
	local held = name:match("^START_(.+)$")
	if held and M.HELD[held] then
		if single_press(self) then
			-- L5: the projector proxy documents no STOP_, so a hold would repeat to KEY_HOLD_MAX_MS: one press
			self.log.debug("proxy: %s is one press on the projector proxy", name)
			press(self, M.HELD[held])
			return "key"
		end
		try(self, "keys:hold", method(self.keys, "hold"), self.keys, M.HELD[held])
		return "hold"
	end
	held = name:match("^STOP_(.+)$")
	if held and M.HELD[held] then
		if single_press(self) then
			always(self, "proxy: %s received from the projector proxy (K4): its START_ was one press, nothing is "
				.. "released", name)
			return "logged"
		end
		self.log.debug("proxy: %s received", name)
		try(self, "keys:release", method(self.keys, "release"), self.keys, M.HELD[held])
		return "release"
	end
	if name == "PASSTHROUGH" then
		local inner = passthrough_command(params)
		if (depth or 0) > 0 or type(inner) ~= "string" or inner == "PASSTHROUGH" then
			self.log.debug("proxy: PASSTHROUGH of %s ignored", tostring(inner))
			return "logged"
		end
		local rest = {}
		for k, v in pairs(params or {}) do
			if type(k) ~= "string" or k:upper() ~= "PASSTHROUGH_COMMAND" then
				rest[k] = v
			end
		end
		return self:command(inner, rest, (depth or 0) + 1)
	end
	if M.LOG_ONLY[name] then
		self.log.debug("proxy: %s logged, nothing sent", name)
		return "logged"
	end
	if audio_on(self) then
		local did = audio_command(self, name, params)
		if did then
			return did
		end
	elseif M.is_volume(name) then
		self.log.debug("proxy: %s refused: no volume in this driver", name)
		outcome(self, { cmd = "unsupported", what = name, result = "refused", reason = "volume" })
		return "refused"
	end
	if M.CHOOSE_INPUT[name] then
		self.log.debug("proxy: %s refused: discrete inputs only", name)
		outcome(self, { cmd = "unsupported", what = name, result = "refused", reason = "choose_input" })
		return "refused"
	end
	self.log.debug("proxy: %s is not supported by the projector", name)
	outcome(self, { cmd = "unsupported", what = name, result = "refused", reason = "unsupported" })
	return "unsupported"
end

-- Registers every command of this file in dispatch.binding(5001), and every
-- other name through the table's fallback, so no proxy command goes unanswered
-- (common/dispatch.lua looks the handler up by name). The volume and mute
-- names are registered whatever AUDIO_FRAME says: the frame is read when the
-- command arrives.
local NAMED = { "ON", "OFF", "SET_INPUT", "PASSTHROUGH", M.BINDING_CHANGE }

function Proxy:register(dispatch)
	local handlers = dispatch.binding(M.BINDING)
	local function handler(name)
		return function(_, params)
			return self:command(name, params)
		end
	end
	local names = {}
	for _, name in ipairs(NAMED) do
		names[#names + 1] = name
	end
	for _, t in ipairs({ M.KEYS, M.CHOOSE_INPUT, M.LOG_ONLY, M.VOLUME_STEP, M.VOLUME_RAMP, M.VOLUME_RAMP_STOP, M.MUTE }) do
		for name in pairs(t) do
			names[#names + 1] = name
		end
	end
	for name in pairs(M.HELD) do
		names[#names + 1] = "START_" .. name
		names[#names + 1] = "STOP_" .. name
	end
	for _, name in ipairs(names) do
		handlers[name] = handler(name)
	end
	setmetatable(handlers, {
		__index = function(_, name)
			if type(name) ~= "string" then
				return nil
			end
			return handler(name)
		end,
	})
	return handlers
end

return M
