-- The display proxy on binding 5001 (docs/v1-design.md, sections 4.16 and 6.5).
--
-- Commands: the union of the tv and projector proxies' commands (PP
-- 28_tv_proxy_commands/, 18_projector_proxy_commands/), so nothing here
-- depends on which proxy driver.xml declares (V2, pending K12), plus the
-- plain d-pad names neither page lists (AV A10). Every command name is
-- accepted: one this table does not know ends as "Not supported by the
-- projector" in Last Action and a debug line, never an error (AV A9).
--
-- Notifications: only ON, OFF and INPUT_CHANGED, each only from evidence and
-- never twice in a row (section 6.5, AC7): ON at the first answer after off,
-- OFF at confirmed silence (departure D1), INPUT_CHANGED after a read-back of
-- an input of section 3.4. Never MUTE_CHANGED or VOLUME_LEVEL_CHANGED (V15).
-- The proxy never selects a source or turns a room off (AV A18, EC R11).
--
--   local px = proxy.new({ log, send = fn(cmd, params), power, inputs, keys, on_outcome,
--                          by_binding = inputs.by_binding, epoch = os.time })
--   px:register(dispatch)   -- dispatch.binding(5001)
--   px:power(on)            -- ON or OFF, only when it differs from the last sent (the first always)
--   px:state(new, old)      -- the power state machine's transition, as section 6.5 says
--   px:input(row)           -- INPUT_CHANGED { INPUT = row.video }, only for a new input of section 3.4
--   px:command(name, params)  px:stop()

local M = {}

M.BINDING = 5001

-- The only notifications this driver sends (PP 29_tv_protocol_notifications/
-- _8-OFF.md, _9-ON.md, _5-INPUTCHANGED.md; PP 17_projector_protocol_notifications/
-- _8-OFF.md, _9-ON.md, _5-INPUTCHANGED_.md).
M.NOTIFICATIONS = { ON = true, OFF = true, INPUT_CHANGED = true }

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
-- Logged, nothing sent, no Last Action (AV A15, A16; EC R5, R15).
M.LOG_ONLY = { GET_DEFAULT_INPUT = true, DISCONNECT_OUTPUT = true }

-- Volume and mute, refused while v1 declares no audio (V15, AV A12).
function M.is_volume(name)
	return name:find("^PULSE_VOL_") ~= nil or name:find("^START_VOL_") ~= nil or name:find("^STOP_VOL_") ~= nil
		or name:find("^SET_VOL") ~= nil or name:find("^MUTE_") ~= nil
end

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
		on_outcome = ctx.on_outcome,
		by_binding = ctx.by_binding,
		epoch = ctx.epoch or os.time,
		last_power = nil,
		last_input = nil,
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
		return true
	end
	return false
end

-- Section 6.5: ON at the first answer or up after OFF, UNKNOWN or
-- UNREACHABLE (the machine enters BOOTING or ON); OFF when silence is
-- confirmed (the machine enters OFF). Nothing at WAKING (the Wake-on-LAN),
-- SHUTTING_DOWN (the off's receipt), UNREACHABLE or UNKNOWN.
-- projector/power.lua's on_state(new, old, why) says itself what to tell
-- (why.proxy = "ON" | "OFF" | nil): when why has that shape, it decides.
function Proxy:state(new, _, why)
	if type(why) == "table" and (why.proxy ~= nil or why.events ~= nil) then
		if why.proxy == "ON" or why.proxy == "OFF" then
			return self:power(why.proxy == "ON")
		end
		return false
	end
	if new == "BOOTING" or new == "ON" then
		return self:power(true)
	elseif new == "OFF" then
		return self:power(false)
	end
	return false
end

function Proxy:input(row)
	if self.stopped or type(row) ~= "table" then
		return false
	end
	local video = tonumber(row.video)
	if video == nil or video == self.last_input then
		return false
	end
	if notify(self, "INPUT_CHANGED", { INPUT = video }) then
		self.last_input = video
		return true
	end
	return false
end

-- Commands -----------------------------------------------------------------------

-- A parameter by name in any case (SET_INPUT's INPUT, PASSTHROUGH_COMMAND).
local function param(params, name)
	if type(params) ~= "table" then
		return nil
	end
	if params[name] ~= nil then
		return params[name]
	end
	for k, v in pairs(params) do
		if type(k) == "string" and k:upper() == name then
			return v
		end
	end
	return nil
end

local function ready(self)
	local ok, is = try(self, "power:ready", method(self.power_obj, "ready"), self.power_obj)
	return ok and is == true
end

local function set_input(self, params)
	local raw = param(params, "INPUT")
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
	if ready(self) then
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

-- One command, by its name as Director sends it. Returns what it did, for the
-- log and the specs: "power", "input", "key", "hold", "release", "refused",
-- "logged" or "unsupported".
function Proxy:command(name, params, depth)
	if self.stopped then
		return nil
	end
	if type(name) ~= "string" or name == "" then
		self.log.debug("proxy: a command with no name")
		return "logged"
	end
	if name == "ON" then
		try(self, "power:request_on", method(self.power_obj, "request_on"), self.power_obj, { from = "proxy" })
		return "power"
	elseif name == "OFF" then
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
		try(self, "keys:hold", method(self.keys, "hold"), self.keys, M.HELD[held])
		return "hold"
	end
	held = name:match("^STOP_(.+)$")
	if held and M.HELD[held] then
		try(self, "keys:release", method(self.keys, "release"), self.keys, M.HELD[held])
		return "release"
	end
	if name == "PASSTHROUGH" then
		local inner = param(params, "PASSTHROUGH_COMMAND")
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
	if M.is_volume(name) then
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
-- (common/dispatch.lua looks the handler up by name).
local NAMED = { "ON", "OFF", "SET_INPUT", "PASSTHROUGH" }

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
	for _, t in ipairs({ M.KEYS, M.CHOOSE_INPUT, M.LOG_ONLY }) do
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
