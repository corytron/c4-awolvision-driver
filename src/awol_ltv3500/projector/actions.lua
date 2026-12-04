-- Composer actions (docs/v1-design.md, section 3.6) and programming commands
-- (section 3.10), registered in common/dispatch.lua (section 4.17).
--
-- Test Connection and Find Projector only read; Use This Address changes only the address on the Network
-- page, and only after reading the offered projector again (address-follow AF14); Use This Projector and Use
-- Previous Projector change only the driver's own identity. A programming command goes through the same
-- modules as the proxy (AV A2): Picture Blank to picture:blank, Send Key to keys:press, which end in their own
-- outcome record; a parameter outside the command's LIST ends here, refused. Every action and command ends in
-- exactly one outcome (AC1), a second click on one that is still running included.
--
-- Find Projector, the ACKN code and Use This Address are in projector/actions_address.lua (V61), which
-- install()s its methods into this object.
--
--   local ac = actions.new({ log, now, epoch, timer, transport, queue, identity, listener, power,
--                            picture, keys, surface, texts, on_outcome, address = fn() -> host | nil,
--                            config = <projector.config> (optional: Find Projector's window and cap and Use
--                            This Address's cap follow its SEARCH_WINDOW_MS, VERIFY_MS, WHO_WAIT_MS,
--                            QUIET_MAX_MS and WRITE_READBACK_MS),
--                            finder = <projector.finder> | fn() -> it | nil,
--                            address_object = <projector.address> | fn() -> it | nil,
--                            pjlink = <projector.pjlink>, evidence = <transport.evidence>,
--                            blocked = fn() -> reason | nil (2.0, the proxy guard of
--                            docs/projector-driver-design.md L3: every action and command refused "wrong_proxy") })
--   ac:register(dispatch)   ac:ackn(ip, mac)   ac:stop()
--
--   finder and address_object are late-bound (the build order has cycles, as power's address_object is): the
--   object itself, or a function that returns it, or nil while it is not built. The methods this file calls on
--   them are fd:window(done, opts), fd:heard(item), fd:evaluate(done), fd:list(all), fd:more(), fd:offer(),
--   ad:use_this(done) and ad:proven().
--
-- Methods (the handlers of RUN and COMMAND_RUN, also callable by specs): ac:test_connection(),
-- ac:find_projector(), ac:use_this_address(), ac:use_this(), ac:use_previous(), ac:picture_blank(params),
-- ac:send_key(params).

local address_actions = require("projector.actions_address")

local M = {}

-- Section 3.6 (free to change later; Use This Address is order 2 since 2026-12-03, V46).
M.ACTIONS = {
	{ order = 0, name = "Test Connection", command = "TestConnection" },
	{ order = 1, name = "Find Projector", command = "FindProjector" },
	{ order = 2, name = "Use This Address", command = "UseThisAddress" },
	{ order = 3, name = "Use This Projector", command = "UseThisProjector" },
	{ order = 4, name = "Use Previous Projector", command = "UsePreviousProjector" },
}

-- Section 3.10 (names, parameters and LIST items final; Send Key's items
-- pending G1).
M.COMMANDS = {
	{ order = 0, name = "Picture Blank", param = "State", items = { "On", "Off", "Toggle" } },
	{ order = 1, name = "Send Key", param = "Key",
		items = { "Up", "Down", "Left", "Right", "OK", "Back", "Menu", "Settings", "Home" } },
}

-- Send Key's items -> the keys module's names (section 4.11).
M.KEY_IDS = {
	Up = "up", Down = "down", Left = "left", Right = "right", OK = "ok", Back = "back",
	Menu = "menu", Settings = "settings", Home = "home",
}

M.FIND_MS = address_actions.FIND_MS -- Find Projector collects answers this long (section 3.6)
M.FIND_MAX_MS = address_actions.FIND_MAX_MS -- and always reports by then, whatever is still being read
M.USE_MAX_MS = address_actions.USE_MAX_MS -- Use This Address always reports by then
M.TEST_MAX_MS = 30000 -- Test Connection always reports by then, whatever did not answer
M.CHECK_MAX_MS = 8000 -- the identity check's answer is awaited this long

-- Section 4.1: what a result shows (transport.evidence's mapping, used when
-- ctx.evidence is not given).
local EVIDENCE = {
	replied = "answer", connected = "up", busy = "up", greeting_closed = "up", not_pjlink = "up",
	auth_required = "up", auth_rejected = "up", no_reply = "up", reply_timeout = "up", reply_closed = "up",
	overflow = "up", refused = "refused", connect_timeout = "silent", unreachable = "silent",
}

local Actions = {}
Actions.__index = Actions

function M.new(ctx)
	ctx = ctx or {}
	local self = setmetatable({
		log = ctx.log or require("common.log"),
		now = ctx.now or function() return 0 end,
		epoch = ctx.epoch or os.time,
		timer = ctx.timer,
		transport = ctx.transport,
		queue = ctx.queue,
		identity = ctx.identity,
		listener = ctx.listener,
		power = ctx.power,
		picture = ctx.picture,
		keys = ctx.keys,
		surface = ctx.surface,
		texts = ctx.texts or require("projector.texts"),
		on_outcome = ctx.on_outcome,
		address = ctx.address,
		config = ctx.config,
		finder = ctx.finder,
		address_object = ctx.address_object,
		pjlink = ctx.pjlink,
		evidence = ctx.evidence,
		blocked = ctx.blocked,
		timers = {},
		test = nil,
		find = nil,
		use = nil,
		stopped = false,
	}, Actions)
	return self
end

local function pack(...)
	return select("#", ...), { ... }
end

-- fn(...) under pcall: true and every value it returns, or false (logged).
local function try(self, what, fn, ...)
	if type(fn) ~= "function" then
		self.log.error("actions: %s is not available", what)
		return false
	end
	local n, r = pack(pcall(fn, ...))
	if not r[1] then
		self.log.error("actions: %s failed: %s", what, tostring(r[2]))
		return false
	end
	return true, unpack(r, 2, n)
end

local function call(self, obj, name, ...)
	return try(self, name, obj and obj[name], obj, ...)
end

-- A late-bound collaborator (finder, address_object): the object, or fn() -> object | nil.
local function obj(self, name)
	local o = self[name]
	if type(o) == "function" then
		local ok, value = try(self, name, o)
		o = ok and value or nil
	end
	return type(o) == "table" and o or nil
end

-- A method of a late-bound object that may not exist yet (a dormant module): nothing happens when it does not.
local function optional(self, name, method, ...)
	local o = obj(self, name)
	if o == nil or type(o[method]) ~= "function" then
		return false
	end
	return call(self, o, method, ...)
end

local function outcome(self, record)
	record.at = record.at or self.epoch()
	record.from = record.from or "action"
	if self.on_outcome then
		try(self, "on_outcome", self.on_outcome, record)
	else
		call(self, self.surface, "outcome", record)
	end
end

-- self.timers is the set of the handles still waiting: one that fired or was cancelled is dropped, so the
-- set never grows with the clicks of the life of the driver.
local function later(self, ms, fn)
	if type(self.timer) ~= "function" then
		self.log.error("actions: no timer")
		return nil
	end
	local handle, fired = nil, false
	local ok, h = try(self, "timer", self.timer, ms, function()
		fired = true
		if handle ~= nil then
			self.timers[handle] = nil
		end
		if not self.stopped then
			fn()
		end
	end)
	handle = ok and h or nil
	if handle ~= nil and not fired then
		self.timers[handle] = true
	end
	return handle
end

local function cancel(self, handle)
	if handle == nil then
		return
	end
	self.timers[handle] = nil
	if type(handle.cancel) == "function" then
		pcall(handle.cancel, handle)
	end
end

function Actions:stop()
	self.stopped = true
	for handle in pairs(self.timers) do
		cancel(self, handle)
	end
	self.timers, self.test, self.find, self.use = {}, nil, nil, nil
end

local function evidence_of(self, result)
	if type(result) ~= "table" then
		return "none"
	end
	if type(self.evidence) == "function" then
		local ok, e = pcall(self.evidence, result)
		if ok and e then
			return e
		end
	end
	return EVIDENCE[result.outcome] or "none"
end

local function codec(self)
	if self.pjlink == nil then
		local ok, mod = pcall(require, "projector.pjlink")
		self.pjlink = ok and mod or false
	end
	return self.pjlink or nil
end

local function address(self)
	if type(self.address) ~= "function" then
		return nil
	end
	local ok, host = pcall(self.address)
	if ok and host ~= nil and host ~= "" then
		return host
	end
	return nil
end

-- Submits one read; done(result) exactly once, a refusal by the queue included.
local function submit(self, job, done)
	local fired = false
	local function once(result)
		if not fired then
			fired = true
			if not self.stopped then
				done(result)
			end
		end
	end
	job.prio, job.changes_state = "user", false
	job.done = function(result)
		once(result)
	end
	local ok, id, why, reason = call(self, self.queue, "submit", job)
	if not ok or id == nil then
		once({ outcome = "unusable", written = false, msg = why, reason = reason })
	end
end

-- Test Connection ---------------------------------------------------------------

-- What PJLink showed, by the result's reason key (queue.REASONS) first, then
-- by its outcome; never by the wording of a `why`.
local PJLINK_SEEN = {
	pjlink_held = "busy", pjlink_off = "off", pjlink_password_required = "auth_required",
	pjlink_password_rejected = "auth_rejected", not_pjlink = "not_pjlink", refused = "refused",
	unreachable = "silent", closed = "silent", no_reply = "silent", bad_reply = "silent",
	busy = "busy", resting = "resting", auth_required = "auth_required", auth_rejected = "auth_rejected",
	connect_timeout = "silent", reply_timeout = "silent", reply_closed = "silent", unusable = "unusable",
}
local K01_SEEN = { k01_mute = "mute", refused = "refused", unreachable = "silent", no_reply = "silent",
	closed = "silent", bad_reply = "silent" }

local function finish_test(self, test)
	if self.test ~= test or test.finished then
		return
	end
	test.finished = true
	self.test = nil
	cancel(self, test.cap)
	local d = test.detail
	local all = d.pjlink.seen == "answer" and d.k01.seen == "answer"
	outcome(self, { cmd = "action", what = "Test Connection", result = all and "landed" or "failed",
		detail = d, ms = self.now() - test.t0 })
end

local function test_identity(self, test)
	local d = test.detail
	local id = self.identity
	local function done(verdict)
		if test.finished then
			return
		end
		local ok, mac = call(self, id, "mac")
		d.mac = ok and mac or nil
		d.verdict = verdict
		finish_test(self, test)
	end
	if d.pjlink.seen ~= "answer" and d.k01.seen ~= "answer" then
		-- Nothing answered: no contact for the controller's ARP table to show.
		local ok, verdict = call(self, id, "verdict")
		return done(ok and verdict or "unknown")
	end
	test.check = later(self, M.CHECK_MAX_MS, function()
		done("unknown")
	end)
	local ok = call(self, id, "check", function(verdict)
		cancel(self, test.check)
		done(verdict or "unknown")
	end)
	if not ok then
		cancel(self, test.check)
		done("unknown")
	end
end

local function test_probe(self, test)
	submit(self, { op = "probe", kind = "probe" }, function(result)
		if test.finished then
			return
		end
		local e = evidence_of(self, result)
		local seen = ((e == "answer" or e == "up") and "answer") or K01_SEEN[result.reason or ""]
			or (result.outcome == "unusable" and "unusable") or e
		if seen == "none" then
			local ok, health = call(self, self.transport, "health", "k01")
			seen = (ok and type(health) == "table" and health.state == "mute") and "mute" or "none"
		end
		test.detail.k01 = { seen = seen }
		test_identity(self, test)
	end)
end

function Actions:test_connection()
	if self.test then
		return outcome(self, { cmd = "action", what = "Test Connection", result = "refused", reason = "testing" })
	end
	if address(self) == nil then
		return outcome(self, { cmd = "action", what = "Test Connection", result = "refused", reason = "no_address" })
	end
	local test = { t0 = self.now(), detail = { pjlink = { seen = "none" }, k01 = { seen = "none" } } }
	self.test = test
	test.cap = later(self, M.TEST_MAX_MS, function()
		finish_test(self, test)
	end)
	local pj = codec(self)
	local line = pj and pj.line and pj.line("SVER_Q")
	if not line then
		self.log.error("actions: no PJLink line SVER_Q")
		return test_probe(self, test)
	end
	submit(self, { op = "identity_read", kind = "query", pjlink = line }, function(result)
		if test.finished then
			return
		end
		local d = test.detail
		local e = evidence_of(self, result)
		if e == "answer" then
			d.pjlink = { seen = "answer", ms = self.now() - test.t0 }
			local reply = result.reply
			if type(reply) == "table" and reply.err == nil and reply.value then
				d.sver = tostring(reply.value)
			end
		else
			local seen = PJLINK_SEEN[result.reason or ""] or PJLINK_SEEN[result.outcome] or e
			if seen == "unusable" or seen == "none" then
				local ok, health = call(self, self.transport, "health", "pjlink")
				if ok and type(health) == "table" and health.state == "off" then
					seen = "off"
				end
			end
			d.pjlink = { seen = seen }
		end
		test_probe(self, test)
	end)
end

-- Use This Projector, Use Previous Projector ----------------------------------------

-- identity:accept_current() and identity:use_previous() answer info | nil, why
-- (info = { mac, previous }); the record names the MAC now in use and the one
-- before. A refusal's text comes from a reason key, never from why's wording:
-- another AWOL line when identity:info() says so, else empty_reason. Use This Projector is the dealer's own
-- acceptance of the projector at the address, so the address module is told it is relied on (ad:proven(),
-- AF4: an adopted MAC the dealer accepted is not forgotten when another address is typed).
local function use(self, what, method, empty_reason)
	local id = self.identity
	local _, before = call(self, id, "mac")
	local ok, info, why = call(self, id, method)
	if not ok then
		return outcome(self, { cmd = "action", what = what, result = "failed", reason = "error" })
	end
	local _, after = call(self, id, "mac")
	if not info or after == nil then
		self.log.info("actions: %s: %s", what, tostring(why))
		local _, state = call(self, id, "info")
		local other = type(state) == "table" and state.family == "other"
		return outcome(self, { cmd = "action", what = what, result = "refused",
			reason = other and "other_line" or empty_reason })
	end
	local was = type(info) == "table" and info.previous or before
	outcome(self, { cmd = "action", what = what, result = "landed", detail = { mac = after, was = was } })
	if what == "Use This Projector" then
		optional(self, "address_object", "proven")
	end
	-- The hold may be gone: the power machine reads again (it only reads).
	call(self, self.power, "hint", "identity")
end

function Actions:use_this()
	return use(self, "Use This Projector", "accept_current", "nothing_answers")
end

function Actions:use_previous()
	return use(self, "Use Previous Projector", "use_previous", "nothing_previous")
end

-- Programming commands ------------------------------------------------------------

local function param(params, name)
	if type(params) ~= "table" then
		return nil
	end
	local v = params[name]
	if v == nil then
		for k, value in pairs(params) do
			if type(k) == "string" and k:lower() == name:lower() then
				v = value
			end
		end
	end
	return v ~= nil and tostring(v) or nil
end

local function item_of(items, value)
	if value == nil then
		return nil
	end
	for _, item in ipairs(items) do
		if item:lower() == value:lower() then
			return item
		end
	end
	return nil
end

function Actions:picture_blank(params)
	local raw = param(params, "State")
	local state = item_of(M.COMMANDS[1].items, raw)
	if state == nil then
		return outcome(self, { cmd = "blank", what = raw or "?", result = "refused", reason = "bad_state",
			from = "programming" })
	end
	local ok = call(self, self.picture, "blank", state, "programming")
	if not ok then
		outcome(self, { cmd = "blank", what = state, result = "failed", reason = "error", from = "programming" })
	end
end

function Actions:send_key(params)
	local raw = param(params, "Key")
	local item = item_of(M.COMMANDS[2].items, raw)
	if item == nil then
		return outcome(self, { cmd = "key", what = raw or "?", result = "refused", reason = "unknown_key",
			from = "programming" })
	end
	local ok = call(self, self.keys, "press", M.KEY_IDS[item], "programming")
	if not ok then
		outcome(self, { cmd = "key", what = M.KEY_IDS[item], result = "failed", reason = "error", from = "programming" })
	end
end

-- Find Projector, the ACKN code and Use This Address live in projector/actions_address.lua (V61).
address_actions.install(Actions, { call = call, try = try, outcome = outcome, later = later, cancel = cancel,
	obj = obj, address = address })

-- Registration -------------------------------------------------------------------

local function dispatch_key(name)
	return (string.gsub(name, "%s+", "_"))
end

local RUN = {
	TestConnection = Actions.test_connection,
	FindProjector = Actions.find_projector,
	UseThisAddress = Actions.use_this_address,
	UseThisProjector = Actions.use_this,
	UsePreviousProjector = Actions.use_previous,
}
local COMMAND_RUN = { ["Picture Blank"] = Actions.picture_blank, ["Send Key"] = Actions.send_key }
local COMMAND_CMD = { ["Picture Blank"] = "blank", ["Send Key"] = "key" }

-- What a refused programming command names in its record: the key or the state it carried, as its own records do.
local function command_what(command, params)
	local raw = param(params, command.param)
	local item = item_of(command.items, raw)
	if command.name == "Send Key" then
		return item and M.KEY_IDS[item] or raw or "?"
	end
	return item or raw or "?"
end

-- The proxy guard's reason (2.0, docs/projector-driver-design.md L3: ctx.blocked), or nil. While it holds, every
-- action and command ends refused with "wrong_proxy", one outcome each, and nothing runs (nothing is sent).
local function blocked(self)
	if type(self.blocked) ~= "function" then
		return nil
	end
	local ok, why = pcall(self.blocked)
	return ok and why or nil
end

function Actions:register(dispatch)
	for _, action in ipairs(M.ACTIONS) do
		local run = RUN[action.command]
		dispatch.actions[dispatch_key(action.command)] = function()
			if self.stopped then
				return
			end
			local why = blocked(self)
			if why then
				self.log.warn("actions: %s refused: %s", action.name, tostring(why))
				return outcome(self, { cmd = "action", what = action.name, result = "refused", reason = "wrong_proxy" })
			end
			run(self)
		end
	end
	for _, command in ipairs(M.COMMANDS) do
		local run = COMMAND_RUN[command.name]
		dispatch.commands[dispatch_key(command.name)] = function(params)
			if self.stopped then
				return
			end
			local why = blocked(self)
			if why then
				self.log.warn("actions: %s refused: %s", command.name, tostring(why))
				return outcome(self, { cmd = COMMAND_CMD[command.name], what = command_what(command, params),
					result = "refused", reason = "wrong_proxy", from = "programming" })
			end
			run(self, params)
		end
	end
end

return M
