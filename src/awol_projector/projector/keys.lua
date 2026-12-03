-- The projector's navigation keys (docs/v1-design.md §4.11, §5.2, §5.3, §5.7;
-- decision V12).
--
-- A key is written at most once for one press, whatever happens: one key in
-- flight, extra presses dropped with a reason, never queued behind another
-- key, never retried. PJLink `%2RCNC n` replies after the key was injected (a
-- firm receipt); 4660 acknowledges while the key is still in flight (08 R2.2,
-- R3.2). The queue sends a key on 4660 only when nothing was written on PJLink
-- (§4.7), and Home exists on PJLink only (no 4660 row: the job carries none).
-- A held key repeats one press at a time, KEY_REPEAT_MS after each reply,
-- until it is released or KEY_HOLD_MAX_MS has passed since the hold began; a
-- press with no reply in KEY_REPLY_MS "may have been pressed" and ends the
-- hold, unrepeated. A key while the projector is not ready is refused with the
-- reason.
--
--   keys.KEYS     -- up, down, left, right, ok, back, menu, settings, home -> { rcnc = 0..8, k01 = id | nil, name }
--   keys.PROXY    -- proxy command -> key (§4.16), e.g. UP, START_UP and STOP_UP -> "up"
--   keys.proxy(cmd) -> key, "press" | "hold" | "release"  (nil for a command that is not a key)
--   local k = keys.new(ctx)   -- ctx: now, timer, log, config, queue, ready = fn() -> bool[, reason],
--                             --      on_outcome [, epoch]
--   k:press(key, from) -> true | nil, reason   -- one key; refused when not ready or another key is in flight
--   k:hold(key[, from]) -> true | nil, reason  -- press now, then one press KEY_REPEAT_MS after each reply
--   k:release(key)    k:busy() -> bool    k:stop()
--
-- Outcome records (§4.15): cmd "key", what the key ("up" ... "home"), one per
-- press, and one per hold when the hold ends (detail.hold, detail.presses
-- accepted, detail.ended "released" | "cap" | "another_key" | a failure's
-- reason). Results and reasons (texts.REASONS): accepted (no reason); refused
-- "projector_off" (or the reason ready() gives, "projector_starting" while
-- booting), "key_in_flight", "unknown_key", "identity_held"; failed
-- "no_reply" (written, no reply in detail.ms: it may have been pressed; not
-- repeated), the queue's key of queue.REASONS when nothing was written
-- ("pjlink_held", "no_route", "expired" ...; "not_sent" when it gave none it
-- lists), "projector_error" (detail.err), "unsupported" (a 4660 NAK).
-- detail.why keeps the queue's text, only to show.

local pjlink = require("projector.pjlink")
local REASONS = require("projector.queue").REASONS

local M = {}

-- RCNC digits from 08 R2.2 (0-8: up, down, left, right, dpad-centre, back,
-- menu, settings, home); 4660 ids from §5.3. Home has no 4660 row.
M.KEYS = {
	up = { rcnc = 0, k01 = "key_up", name = "Up" },
	down = { rcnc = 1, k01 = "key_down", name = "Down" },
	left = { rcnc = 2, k01 = "key_left", name = "Left" },
	right = { rcnc = 3, k01 = "key_right", name = "Right" },
	ok = { rcnc = 4, k01 = "key_enter", name = "OK" },
	back = { rcnc = 5, k01 = "key_back", name = "Back" },
	menu = { rcnc = 6, k01 = "key_menu", name = "Menu" },
	settings = { rcnc = 7, k01 = "key_settings", name = "Settings" },
	home = { rcnc = 8, name = "Home" },
}

-- §4.16: the d-pad and its START_/STOP_ forms, BACK, CANCEL and EXIT, MENU,
-- SETTINGS and HOME with their START_/STOP_ forms.
M.PROXY = { BACK = "back", CANCEL = "back", EXIT = "back" }
for cmd, key in pairs({ UP = "up", DOWN = "down", LEFT = "left", RIGHT = "right", ENTER = "ok",
	MENU = "menu", SETTINGS = "settings", HOME = "home" }) do
	M.PROXY[cmd] = key
	M.PROXY["START_" .. cmd] = key
	M.PROXY["STOP_" .. cmd] = key
end

function M.proxy(cmd)
	local key = type(cmd) == "string" and M.PROXY[cmd] or nil
	if not key then return nil end
	if cmd:sub(1, 6) == "START_" then return key, "hold" end
	if cmd:sub(1, 5) == "STOP_" then return key, "release" end
	return key, "press"
end

-- Why nothing was written: the queue's stable key (info.reason, else the
-- result's own; the closed list queue.REASONS), or "not_sent" when it gave
-- none of them. info.why is text to show, never parsed.
local function cause(result, info)
	local r = info.reason
	if not REASONS[r or ""] then r = result.reason end
	if REASONS[r or ""] then return r end
	return "not_sent"
end

-- Refusals among the causes: a rule or a hold, not a failure of the exchange.
local REFUSALS = { identity_held = true, key_in_flight = true }

local function key_of(key)
	if type(key) ~= "string" then return nil end
	key = key:lower()
	return M.KEYS[key] and key or nil
end

local Keys = {}
Keys.__index = Keys

function M.new(ctx)
	assert(type(ctx) == "table" and ctx.queue and ctx.config, "keys.new: ctx with queue and config")
	return setmetatable({ ctx = ctx, cfg = ctx.config, inflight = nil, held = nil, stopped = false }, Keys)
end

local function now(self) return self.ctx.now() end

local function log(self, level, fmt, ...)
	local l = self.ctx.log
	if l and l[level] then l[level]("keys: " .. fmt, ...) end
end

local function emit(self, rec)
	rec.cmd = "key"
	rec.at = self.ctx.epoch and self.ctx.epoch() or nil
	rec.from = rec.from or "proxy"
	rec.ms = rec.ms or 0
	if rec.result ~= "accepted" then
		log(self, "info", "key %s %s: %s", tostring(rec.what), rec.result, tostring(rec.reason))
	end
	local fn = self.ctx.on_outcome
	if type(fn) ~= "function" then return end
	local ok, err = pcall(fn, rec)
	if not ok then log(self, "error", "on_outcome failed: %s", tostring(err)) end
end

-- A press's result as an outcome: result word, reason and detail.
local function judge(self, result, info)
	local outcome = result.outcome or "error"
	local reply = outcome == "replied" and type(result.reply) == "table" and result.reply or nil
	if reply then
		if reply.ack or (reply.value == "OK" and reply.err == nil) then return "accepted", nil, {} end
		if reply.nak then return "failed", "unsupported", { nak = true } end
		if reply.err then return "failed", "projector_error", { err = reply.err } end
	end
	if result.written and outcome ~= "auth_rejected" then
		-- written, no answer: it may have been pressed; never repeated
		return "failed", "no_reply", { outcome = outcome, ms = self.cfg.KEY_REPLY_MS }
	end
	local reason = cause(result, info)
	return REFUSALS[reason] and "refused" or "failed", reason, { outcome = outcome, why = info.why }
end

local function cancel_repeat(hold)
	if hold.timer then
		hold.timer:cancel()
		hold.timer = nil
	end
end

-- A hold ends: its one record, from what its presses did.
local function end_hold(self, hold, ended)
	if hold.ended then return end
	hold.ended = true
	cancel_repeat(hold)
	if self.held == hold then self.held = nil end
	local last = hold.last or { result = "accepted", detail = {} }
	local detail = last.detail
	detail.presses, detail.ended, detail.hold = hold.presses, ended, true
	emit(self, { what = hold.key, result = last.result, reason = last.reason, detail = detail,
		ms = now(self) - hold.started, from = hold.from })
end

local send

-- After a reply's KEY_REPEAT_MS: the next press of a hold, or its end.
local function next_press(self, hold)
	hold.timer = nil
	if self.stopped or hold.ended then return end
	if hold.released then return end_hold(self, hold, "released") end
	if now(self) - hold.started >= self.cfg.KEY_HOLD_MAX_MS then return end_hold(self, hold, "cap") end
	local ok, reason = send(self, hold.key, hold.from, hold)
	if not ok then end_hold(self, hold, reason) end
end

-- The reply of one press.
local function answered(self, press, result, info)
	if self.stopped or press.finished then return end
	press.finished = true
	if self.inflight == press then self.inflight = nil end
	result = type(result) == "table" and result or { outcome = "error", written = false }
	info = type(info) == "table" and info or {}
	local word, reason, detail = judge(self, result, info)
	detail.server = result.server or info.server
	log(self, "debug", "key %s: %s (%s)", press.key, word, tostring(reason))
	local h = press.hold
	if not h then
		return emit(self, { what = press.key, result = word, reason = reason, detail = detail,
			ms = now(self) - press.started, from = press.from })
	end
	h.last = { result = word, reason = reason, detail = detail }
	if word ~= "accepted" then return end_hold(self, h, reason) end
	h.presses = h.presses + 1
	if h.ended then return end
	if h.released then return end_hold(self, h, "released") end
	h.timer = self.ctx.timer(self.cfg.KEY_REPEAT_MS, function() next_press(self, h) end)
end

-- Checks, then one job. Returns true, or nil and the reason (recorded, or
-- handed to the hold when the press belongs to one).
send = function(self, key, from, hold)
	local def = M.KEYS[key]
	local function refuse(word, reason, detail)
		detail = detail or {}
		if hold then
			hold.last = { result = word, reason = reason, detail = detail }
		else
			emit(self, { what = key, result = word, reason = reason, detail = detail, from = from })
		end
		return nil, reason
	end
	if self.inflight then return refuse("refused", "key_in_flight", { busy = self.inflight.key }) end
	if self.ctx.ready then
		local ready, why = self.ctx.ready()
		if not ready then return refuse("refused", type(why) == "string" and why or "projector_off") end
	end
	local press = { key = key, started = now(self), hold = hold, from = from }
	self.inflight = press
	local id, qwhy, qreason = self.ctx.queue:submit({
		op = "key", kind = "key", prio = "user", changes_state = true, name = key,
		pjlink = pjlink.line("RCNC", def.rcnc), k01 = def.k01,
		reply_ms = self.cfg.KEY_REPLY_MS, deadline = now(self) + self.cfg.KEY_REPLY_MS,
		done = function(result, info) answered(self, press, result, info) end,
	})
	if not id and not press.finished then
		press.finished = true
		if self.inflight == press then self.inflight = nil end
		local reason = cause({}, { reason = qreason })
		return refuse(REFUSALS[reason] and "refused" or "failed", reason, { why = qwhy })
	end
	return true
end

function Keys:press(key, from)
	if self.stopped then return nil, "stopped" end
	from = from or "proxy"
	local k = key_of(key)
	if not k then
		emit(self, { what = tostring(key), result = "refused", reason = "unknown_key", detail = {}, from = from })
		return nil, "unknown_key"
	end
	-- a press of any key ends a hold that waits for its next repeat
	local hold = self.held
	if hold and not self.inflight then end_hold(self, hold, "another_key") end
	return send(self, k, from, nil)
end

function Keys:hold(key, from)
	if self.stopped then return nil, "stopped" end
	from = from or "proxy"
	local k = key_of(key)
	if not k then
		emit(self, { what = tostring(key), result = "refused", reason = "unknown_key", detail = {}, from = from })
		return nil, "unknown_key"
	end
	local old = self.held
	if old and old.key == k and not old.released then return true end
	if old then
		-- another key's START_: that hold is over; its press in flight ends it
		old.released = true
		if not self.inflight then end_hold(self, old, "another_key") end
	end
	local hold = { key = k, from = from, started = now(self), presses = 0 }
	local ok, reason = send(self, k, from, hold)
	if not ok then
		end_hold(self, hold, reason)
		return nil, reason
	end
	if not hold.ended then self.held = hold end
	return true
end

function Keys:release(key)
	local hold = self.held
	if self.stopped or not hold then return end
	if key ~= nil and key_of(key) ~= hold.key then
		log(self, "debug", "release of %s while %s is held: ignored", tostring(key), hold.key)
		return
	end
	hold.released = true
	-- a press in flight ends the hold when its reply comes; between presses it ends now
	if hold.timer or not self.inflight then end_hold(self, hold, "released") end
end

function Keys:busy()
	return self.inflight ~= nil
end

function Keys:stop()
	self.stopped = true
	if self.held then cancel_repeat(self.held) end
	self.held, self.inflight = nil, nil
end

return M
