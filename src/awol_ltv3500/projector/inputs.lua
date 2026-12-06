-- The projector's inputs: the frozen table of docs/v1-design.md §3.4 and the
-- input sequence of §4.10 (with §5.2, §5.7 and decisions V11, V23, V42, V43; amended
-- 2026-12-03 by docs/power-timing-design.md PT6, PT7, PT12, §7 and §10.3).
--
-- Only the four codes of the table are ever built: the firmware answers OK to
-- any well-formed unknown INPT pair and switches to HDMI 1 (research
-- 08-firmware-reread.md R2.2), so the driver validates the input itself and
-- never trusts an OK. An input counts as landed only when a read of
-- `%1INPT ?` shows it, INPUT_SETTLE_MS after the set's reply. A read that
-- answers ERR3 means an Android screen is in front: an input like any other
-- ("android"), never an error. A set is sent again only when the read-back
-- disagrees. Every read-back is PJLink's (4660 has no query, 08 R1.1): when
-- PJLink cannot be read, the sequence ends accepted, not confirmed, with the
-- reason.
--
--   inputs.TABLE                -- { video, audio | alias, name, pj, k01, var } per row, in back-panel order
--   inputs.by_binding(id) -> row | nil          -- a video or an audio binding id, or an HDMI row's alias
--   inputs.by_code(code) -> row | "android" | "other" | nil   -- an INPT ? answer
--   inputs.cause(result, info, generic) -> the queue's reason key (queue.REASONS), or `generic`
--   inputs.profile(config, from, input_ms) -> { tries, window, gap, hold, pre_set_ms, fresh_first }
--   local s = inputs.new(ctx)   -- ctx: now, timer, log, config, queue, on_input, on_outcome
--                               --      [, epoch] [, delays = { input_ms = fn() -> ms }]
--   s:want(binding) -> row | nil, "no input <id> on this projector"
--   s:apply(from, done [, opts])   -- done("landed" | "accepted" | "failed" | "refused" | "superseded", detail),
--                                  -- once; opts = { input_ms = <the dealer's Input Delay (s), ms> }
--   s:note(result)              -- every input_read result; updates the current input
--   s:current() -> row | "android" | "other" | nil, since (epoch), since_ms
--   s:wanted() -> row | nil     s:cancel(why)    s:stop()
--
-- `from` is who asked and chooses the profile (inputs_seq.lua has the sequences and says what each
-- phase does): "proxy" or "programming" (a lone SET_INPUT: V11's profile, an outcome record of its own,
-- cmd "input"), or "power" / "resume" (the input step of a power-on: the power-on profile, no record
-- here, the power sequence reports the whole On from done's detail). The profile of a power-on needs the
-- dealer's Input Delay (s) as read when the On was received: apply passes it in opts.input_ms (what
-- power's intent holds, `it.input_ms`); without it the object asks ctx.delays.input_ms() once, at the
-- apply, and without that it is 0. want() with an unknown id returns nil and the reason and records
-- nothing: its caller reports the refusal. A newer want() replaces the older and restarts a running
-- sequence: the older command's record and done say superseded, or accepted when its set was already
-- written, and a power-on waiting for "the input step" moves to the new sequence, which inherits the
-- profile and the step's start (its done reports the input finally confirmed). A second apply() for the
-- input in progress joins it (duplicates fold, EC R1) and the longer profile wins. A sequence never
-- starts by itself: a read that shows another input only updates the current input (EP R2).
--
-- done's detail and the record's: reason (nil when landed; "input_not_confirmed" after the last set the
-- profile allows, with seen = "android" | "other" | an input's name; "input_reverted" when the hold read
-- of a power-on found another input after the landing; a key of queue.REASONS when nothing was written
-- or nothing could be read, "not_sent" or "not_read" when the queue gave none it lists; "no_reply",
-- "projector_error", "unsupported" (a 4660 NAK), "superseded", "identity_held"), input, tries, sets (the
-- sets written by the last sequence: the same number; a replacement by another want() counts its own),
-- server, seen, outcome, why (the queue's text, only to show), and for a landing: landed_at
-- (ctx.now's clock), landed_ms (from the first set to the landing; nil when no set was sent), already =
-- true (a read showed the input at once or before the first set), held = true (the hold read after a
-- landing that followed a set saw the input stay; nil when there was no hold read or it could not read)
-- and, with input_reverted, reverted = the input then seen. A set is stamped when its exchange ends
-- (the transport gives no write time), so landed_ms, the gap and the window count from there: "12 sets
-- fill the window" is an upper bound (inputs_seq.lua, "How the numbers are counted").
--
-- Stateful (docs/v1-design.md §4.1): every DriverWorks call comes through ctx;
-- stop() cancels the timers and silences every callback.

local REASONS = require("projector.queue").REASONS
local seqm = require("projector.inputs_seq")

local M = {}

-- §3.4, frozen: binding ids and names follow the back panel and never move;
-- if H23 shows another order, only the pj and k01 codes move between rows.
-- `audio` is a declared audio input: only AV In has one (3003, STEREO). An HDMI
-- input carries its sound with the picture, so 2.0 beta 5 removed the HDMI
-- rows' audio inputs 3000 to 3002 from driver.xml (#68); `alias` keeps each old
-- id, which SET_INPUT (and an intent persisted before the update) may still
-- name, as that HDMI input. No connection carries an alias any more.
M.TABLE = {
	{ video = 1000, alias = 3000, name = "HDMI 1", pj = "31", k01 = "input_hdmi1", var = "HDMI 1" },
	{ video = 1001, alias = 3001, name = "HDMI 2", pj = "32", k01 = "input_hdmi2", var = "HDMI 2" },
	{ video = 1002, alias = 3002, name = "HDMI 3", pj = "33", k01 = "input_hdmi3", var = "HDMI 3" },
	{ video = 1003, audio = 3003, name = "AV In", pj = "34", k01 = "input_av", var = "AV In" },
}

-- Why an attempt wrote nothing or read nothing: the queue's stable key
-- (info.reason, else the result's own; the closed list queue.REASONS), or
-- `generic` when it gave none of them. info.why is text to show, never parsed.
function M.cause(result, info, generic)
	local r = type(info) == "table" and info.reason or nil
	if not REASONS[r or ""] then r = type(result) == "table" and result.reason or nil end
	if REASONS[r or ""] then return r end
	return generic
end

function M.by_binding(id)
	local n = tonumber(id)
	if not n then return nil end
	for _, row in ipairs(M.TABLE) do
		if row.video == n or row.audio == n or row.alias == n then return row end
	end
	return nil
end

function M.by_code(code)
	if code == nil then return nil end
	code = tostring(code)
	for _, row in ipairs(M.TABLE) do
		if row.pj == code then return row end
	end
	if code == "0" then return "other" end
	if code == "ERR3" then return "android" end
	return nil
end

M.profile = seqm.profile

-- What an input_read result shows, or nil when it shows nothing.
local function seen_of(result)
	if type(result) ~= "table" or result.outcome ~= "replied" or type(result.reply) ~= "table" then
		return nil
	end
	local reply = result.reply
	if reply.err == "ERR3" then return "android" end
	if reply.err ~= nil then return nil end
	return M.by_code(reply.value)
end

local Inputs = {}
Inputs.__index = Inputs

function M.new(ctx)
	assert(type(ctx) == "table" and ctx.queue and ctx.config, "inputs.new: ctx with queue and config")
	return setmetatable({
		ctx = ctx,
		cfg = ctx.config,
		want_row = nil,     -- the row asked for, until its sequence ends
		seq = nil,          -- the running sequence
		cur = nil,          -- what the last read showed
		cur_since = nil, cur_ms = nil,
		noted = setmetatable({}, { __mode = "k" }),
		stopped = false,
	}, Inputs)
end

-- What inputs_seq.lua's methods use.
function Inputs:_now() return self.ctx.now() end
function Inputs:_epoch() return self.ctx.epoch and self.ctx.epoch() or nil end
function Inputs._seen(_, result) return seen_of(result) end
function Inputs._cause(_, result, info, generic) return M.cause(result, info, generic) end

function Inputs:_log(level, fmt, ...)
	local l = self.ctx.log
	if l and l[level] then l[level]("inputs: " .. fmt, ...) end
end

function Inputs:_protect(what, fn, ...)
	if type(fn) ~= "function" then return end
	local ok, err = pcall(fn, ...)
	if not ok then self:_log("error", "%s failed: %s", what, tostring(err)) end
end

-- The dealer's Input Delay (s) in ms for a power-on's profile: what the caller read at receipt
-- (opts.input_ms), else ctx.delays.input_ms() now, else 0. profile() makes it whole and clamps it.
function Inputs:_input_ms(opts)
	if type(opts) == "table" and opts.input_ms ~= nil then return opts.input_ms end
	local d = self.ctx.delays
	if type(d) == "table" and type(d.input_ms) == "function" then
		local ok, ms = pcall(d.input_ms)
		if ok then return ms end
	end
	return 0
end

seqm.install(Inputs)

function Inputs:want(binding)
	local row = M.by_binding(binding)
	if not row then
		return nil, string.format("no input %s on this projector", tostring(binding))
	end
	if self.stopped then return row end
	self.want_row = row
	local old = self.seq
	if old and old.row ~= row then self:seq_replace(old, row) end
	return row
end

function Inputs:apply(from, done, opts)
	if self.stopped then return end
	local row = self.want_row
	if not row then
		self:_protect("done", done, "landed", { reason = "no_input_given" })
		return
	end
	local rec_from = (not seqm.SEQUENCE_FROM[from or ""]) and (from or "proxy") or nil
	local input_ms = rec_from == nil and self:_input_ms(opts) or 0
	local profile = seqm.profile(self.cfg, from, input_ms)
	local seq = self.seq
	if seq and seq.row == row then return self:seq_join(seq, done, rec_from, profile) end
	self:seq_begin(row, rec_from and "user" or "seq", { { fn = done, carry = rec_from == nil } }, rec_from, profile)
end

function Inputs:note(result)
	if self.stopped or type(result) ~= "table" or result.op ~= "input_read" then return end
	if self.noted[result] then return end
	self.noted[result] = true
	local seen = seen_of(result)
	if seen == nil or seen == self.cur then return end
	self.cur, self.cur_since, self.cur_ms = seen, self:_epoch(), self:_now()
	self:_log("info", "current input: %s", tostring(seqm.label(seen)))
	self:_protect("on_input", self.ctx.on_input, seen, self.seq == nil, self.seq and "sequence" or "read")
end

function Inputs:current()
	return self.cur, self.cur_since, self.cur_ms
end

function Inputs:wanted()
	return self.want_row
end

-- Ends the running sequence (an Off, an address change): see inputs_seq.lua.
function Inputs:cancel(why)
	self:seq_cancel(why)
end

function Inputs:stop()
	self.stopped = true
	local seq = self.seq
	if seq and seq.timer then
		seq.timer:cancel()
		seq.timer = nil
	end
	self.seq, self.want_row = nil, nil
end

return M
