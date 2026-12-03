-- The input sequence: docs/v1-design.md §4.10 (with §5.2, §5.7 and decisions V11, V23, V42, V43) and
-- docs/power-timing-design.md PT6, PT7, PT12 and §7, split from projector/inputs.lua, whose object it
-- extends the way power_seq.lua extends power's. inputs.lua's header holds the interface; install(Inputs)
-- adds the methods below to that object, and nothing here is called from outside inputs.lua. It uses
-- the object's own helpers: _now, _epoch, _log, _protect, _seen (what an input_read result shows) and
-- _cause (the queue's reason key).
--
-- Two profiles run the one machine (power-timing §10.3):
--
--   profile = { tries, window, gap, hold, pre_set_ms, fresh_first }
--   V11's  (a lone SET_INPUT, "proxy" or "programming")
--          { INPUT_TRIES, INPUT_WINDOW_MS, 0, 0, 0, false }
--   power  (the input step of a power-on, "power" or "resume")
--          { INPUT_TRIES_ON, INPUT_WINDOW_ON_MS, INPUT_RETRY_GAP_MS, INPUT_HOLD_MS,
--            INPUT_AFTER_READY_MS + the dealer's Input Switch Delay, true }
--
-- V11's profile, as before: when the last read already shows the input wanted, read first and switch
-- only if needed (EC R4), else set at once; after INPUT_SETTLE_MS read back; a disagreeing read is
-- followed by the next set at once; at most `tries` sets within `window` of the sequence's start.
--
-- The power-on profile (PT6, §7.1 to §7.3), phase by phase:
--   fresh    one `INPT ?` first, whatever the last read was (inputs.lua's stored value is never
--            cleared at power-off, so it could be last boot's). It shows the input wanted: landed,
--            nothing sent, no wait, no hold read. Otherwise:
--   pre      wait until pre_set_ms after the step began (a replacement sequence inherits the step's
--            start, so the wait is never counted twice);
--   recheck  one more `INPT ?`, only when time passed since the fresh read: a person with the remote,
--            the projector's Default Source or auto-detection may have switched meanwhile. It shows the
--            input wanted: landed. When PJLink could not be read at the fresh read there is no recheck
--            and no read: the set goes after the wait and the step ends accepted (there is no other
--            read-back, 08 R1.1);
--   set      `%1INPT 3x`; its OK is a receipt, the firmware answers before it switches (08 R2.2);
--   settle   INPUT_SETTLE_MS later `%1INPT ?`: equal is the landing; ERR3, another code or `0` disagree;
--   gap      the next set goes when `gap` has passed since the previous set (not before the read-back
--            and only after a read that disagreed), while fewer than `tries` sets went out and `window`
--            has not passed since the FIRST set: the window governs (12 sets at a 5 s gap fill 60 s; the
--            cap by tries is a safety bound);
--   hold     after a landing that followed a set (one that needed no set has none), one more `INPT ?`
--            at `hold`: observation only. The same input: held. Another: the step ends failed
--            `input_reverted`, `reverted` names what was seen and nothing is sent again (V43: after a
--            confirmed success the remote wins, EP R1, R3, R4). Unreadable: the landing stands.
--
-- Job deadlines follow the profile (V42 b): V11's is the sequence's start plus its window; the power-on
-- profile's is the first set plus its window (before a set: the step's start plus pre_set_ms, or the
-- sequence's own start when later, plus the window). Two reads get more than that, because the queue
-- ends a job that has not started by its deadline ("expired") and a set let out just inside the window
-- must still be read back: the read-back's deadline is never earlier than INPUT_SETTLE_MS after it is
-- due, and the hold read's is INPUT_SETTLE_MS after it is due. A newer want() for another input
-- retires the old sequence and begins the new one at once with the old one's profile, step start and
-- carried power dones (V42 a); a second apply() for the input in progress joins it and takes the
-- longer of every field (V42 c): the longer values act in the phases that have not begun, and a wait
-- already running is not moved. cancel, a replacement and stop leave nothing of the sequence behind:
-- every timer (the pre-set wait, the settle, the gap and the hold read; at most one runs at a time, so
-- one slot, seq.timer, holds it) is killed, and a job of the sequence still waiting in the queue, a read
-- or a set, is cancelled there (cancel and replacement; stop leaves the queue to its owner), so
-- nothing more is written for it (§4.10).
--
-- How the numbers are counted (readings the contract has to carry; the hand-back lists them):
--   * A set is stamped when its exchange ENDS (the queue's done: the reply was read or its timeout
--     passed), not at the write: the transport gives no write time. The gap, the window and
--     detail.landed_ms count from those stamps. So "12 sets fill the window" is an upper bound that holds
--     with an instant exchange; with PJLink's real exchange time (hundreds of ms) 11 or 12 sets fit, and
--     landed_ms reads short by the first set's exchange time. The gap between two writes is never less
--     than the gap.
--   * detail.sets, detail.tries and landed_ms describe the LAST sequence: a replacement (a want() for
--     another input) starts its own count, window and clock, since its sets are for another input; the
--     power sequence's own deadline bounds the whole step.
--   * After a fresh read that answers when the pre-set wait is already over, the set follows at once:
--     no time passed since that read, so it is the recheck, and the single-thread PJLink server is
--     spared a read.
--   * A recheck that cannot be read (refused, held, an error) is no disagreeing answer and no agreeing
--     one either: the set goes, as it does when the fresh read could not be read (§7.1 item 3).

local pjlink = require("projector.pjlink")

local M = {}

-- Who asks for the input step of a power-on: the power sequence reports it.
M.SEQUENCE_FROM = { power = true, resume = true, seq = true }

local function whole_ms(v, max_ms)
	v = tonumber(v)
	if not v or v ~= v or v < 0 then return 0 end
	v = math.floor(v)
	if max_ms and v > max_ms then return max_ms end
	return v
end

-- The profile of a request: `from` is who asked, `input_ms` the dealer's Input Switch Delay in
-- milliseconds (read at receipt; only the power-on profile uses it; empty, negative or not a number is
-- 0, above INPUT_DELAY_MAX_S it clamps).
--
-- A config table without the power-on constants (a spec's own, or an older config.lua) gets their
-- shipped defaults, so the same table works for both profiles; the hold stays off (0) without its row.
function M.profile(cfg, from, input_ms)
	if M.SEQUENCE_FROM[from or ""] then
		local max_ms = (cfg.INPUT_DELAY_MAX_S or 60) * 1000
		return {
			tries = cfg.INPUT_TRIES_ON or 12, window = cfg.INPUT_WINDOW_ON_MS or 60000,
			gap = cfg.INPUT_RETRY_GAP_MS or 5000, hold = cfg.INPUT_HOLD_MS or 0,
			pre_set_ms = (cfg.INPUT_AFTER_READY_MS or 1000) + whole_ms(input_ms, max_ms),
			fresh_first = true,
		}
	end
	return {
		tries = cfg.INPUT_TRIES, window = cfg.INPUT_WINDOW_MS, gap = 0, hold = 0, pre_set_ms = 0,
		fresh_first = false,
	}
end

function M.label(seen)
	if type(seen) == "table" then return seen.name end
	return seen
end
local label = M.label

-- The longer of two profiles, field by field.
local function longer(a, b)
	return {
		tries = math.max(a.tries, b.tries), window = math.max(a.window, b.window), gap = math.max(a.gap, b.gap),
		hold = math.max(a.hold, b.hold), pre_set_ms = math.max(a.pre_set_ms, b.pre_set_ms),
		fresh_first = a.fresh_first or b.fresh_first,
	}
end

local S = {}

local function now(self) return self:_now() end

local function cancel_timer(seq)
	if seq.timer then
		seq.timer:cancel()
		seq.timer = nil
	end
end

local function fill(seq, detail)
	detail.tries = detail.tries or seq.tries
	detail.sets = detail.sets or seq.tries
	detail.input = seq.row.name
	detail.server = detail.server or seq.server
	return detail
end

-- One outcome record (§4.15) for the Control4 command that asked, if any.
local function record(self, seq, result, detail)
	if not seq.record then return end
	self:_protect("on_outcome", self.ctx.on_outcome, {
		cmd = "input", what = seq.row.name, result = result, reason = detail.reason, detail = detail,
		ms = now(self) - seq.started, at = self:_epoch(), from = seq.record_from,
	})
end

local function finish(self, seq, result, detail)
	if seq.ended then return end
	seq.ended = true
	cancel_timer(seq)
	if self.seq == seq then self.seq = nil end
	if self.want_row == seq.row then self.want_row = nil end
	fill(seq, detail)
	if result == "landed" then
		self:_log("info", "%s landed (%d tries)", seq.row.name, seq.tries)
	else
		self:_log("warn", "%s %s: %s", seq.row.name, result, tostring(detail.reason))
	end
	record(self, seq, result, detail)
	for _, d in ipairs(seq.dones) do self:_protect("done", d.fn, result, detail) end
end

-- A sequence replaced (by a newer want) or cancelled ends for the command that started it once
-- nothing of it is pending: landed when its landing was already confirmed (only the hold read was
-- left), else superseded when none of its sets was written, else accepted (the projector took it; no
-- read will show it).
local function resolve_retired(self, seq)
	if seq.ended or seq.pending then return end
	seq.ended = true
	cancel_timer(seq)
	local result, detail
	if seq.landed_detail then
		result, detail = "landed", seq.landed_detail
	else
		result = seq.written and "accepted" or "superseded"
		detail = fill(seq, { reason = "superseded", by = seq.replaced_by, why = seq.retire_why })
	end
	record(self, seq, result, detail)
	for _, d in ipairs(seq.dones) do self:_protect("done", d.fn, result, detail) end
end

local function retire(self, seq, why)
	seq.retired, seq.retire_why = true, why
	cancel_timer(seq)
	if self.seq == seq then self.seq = nil end
	if seq.pending and seq.job_id then
		-- a job not yet started, a read as much as a set, must not reach the projector: cancel writes
		-- nothing more (§4.10). One already on the wire keeps its exchange and tries nothing more.
		self.ctx.queue:cancel(seq.job_id, why)
	end
	resolve_retired(self, seq)
end

-- Whether another set may go out `ahead` ms from now: fewer than `tries` went out and the window has
-- not closed. V11's window runs from the sequence's start; the power-on profile's from its first set.
local function may_retry(self, seq, ahead)
	local p = seq.profile
	if seq.tries >= p.tries then return false end
	local from
	if p.fresh_first then from = seq.first_set_at else from = seq.started end
	return from == nil or now(self) + (ahead or 0) - from < p.window
end

-- When a job of the sequence stops being worth starting.
local function limit(seq)
	local p = seq.profile
	if not p.fresh_first then return seq.started + p.window end
	return (seq.first_set_at or math.max(seq.started, seq.step_started + p.pre_set_ms)) + p.window
end

local send_set, read_back, recheck, next_set

-- Hand one job to the queue; `on_done(result, info)` runs only while `seq` lives, and a retired `seq`
-- resolves instead. A job refused at once arrives as an "unusable" result with the queue's reason.
local function submit(self, seq, job, on_done, deadline)
	seq.pending = true
	job.prio = seq.prio
	job.deadline = deadline or limit(seq)
	local function settle(result, info)
		if self.stopped or not seq.pending then return end
		seq.pending, seq.job_id = false, nil
		result = type(result) == "table" and result or { outcome = "error", written = false }
		info = type(info) == "table" and info or {}
		if result.written then seq.written = true end
		if seq.retired then return resolve_retired(self, seq) end
		if seq.ended then return end
		on_done(result, info)
	end
	job.done = settle
	local id, why, reason = self.ctx.queue:submit(job)
	if not id then
		settle({ outcome = "unusable", written = false, reason = reason }, { why = why, reason = reason })
	elseif seq.pending then
		seq.job_id = id   -- what retire() cancels; a job that already ended (settle ran) has none
	end
end

local function read_job()
	return { op = "input_read", kind = "query", pjlink = pjlink.line("INPT_Q"), changes_state = false }
end

-- The one timer of the sequence: `fn(self, seq)` runs after `ms` unless the sequence ended, was retired
-- or the object stopped.
local function wait(self, seq, ms, phase, fn)
	seq.phase = phase
	seq.timer = self.ctx.timer(ms, function()
		seq.timer = nil
		if self.stopped or seq.ended or seq.retired then return end
		fn(self, seq)
	end)
end

-- The landing, confirmed by a read: one after a set is watched for `hold` ms (observation only), the
-- others end at once.
local function landed(self, seq, detail)
	local t = now(self)
	seq.landed_at = t
	detail.landed_at = t
	detail.landed_ms = seq.first_set_at and (t - seq.first_set_at) or nil
	fill(seq, detail)
	seq.landed_detail = detail
	local hold = seq.profile.hold
	if seq.tries == 0 or hold <= 0 then return finish(self, seq, "landed", detail) end
	wait(self, seq, hold, "hold", function()
		submit(self, seq, read_job(), function(result)
			self:note(result)
			local seen = self:_seen(result)
			if seen == nil or seen == seq.row then
				detail.held = (seen == seq.row) or nil
				return finish(self, seq, "landed", detail)
			end
			detail.reason, detail.reverted, detail.seen = "input_reverted", label(seen), label(seen)
			self:_log("warn", "%s: the read shows %s after the landing; nothing is sent again", seq.row.name,
				tostring(label(seen)))
			finish(self, seq, "failed", detail)
		end, now(self) + self.cfg.INPUT_SETTLE_MS)
	end)
end

-- Out of tries or window.
local function no_more(self, seq)
	finish(self, seq, "failed", { reason = "input_not_confirmed", seen = label(seq.seen) })
end

-- V11's start when the last read already shows the input wanted: read again, switch only if needed
-- (EC R4).
local function verify(self, seq)
	seq.phase = "verify"
	submit(self, seq, read_job(), function(result)
		self:note(result)
		if self:_seen(result) == seq.row then
			return landed(self, seq, { already = true, seen = seq.row.name })
		end
		send_set(self, seq)
	end)
end

-- The power-on profile's start: the fresh read, the pre-set wait, the recheck.
recheck = function(self, seq)
	seq.phase = "recheck"
	submit(self, seq, read_job(), function(result)
		self:note(result)
		local seen = self:_seen(result)
		if seen == seq.row then return landed(self, seq, { already = true, seen = seq.row.name }) end
		if seen ~= nil then seq.seen = seen end
		send_set(self, seq)
	end)
end

local function fresh(self, seq)
	seq.phase = "fresh"
	submit(self, seq, read_job(), function(result)
		self:note(result)
		local seen = self:_seen(result)
		if seen == seq.row then return landed(self, seq, { already = true, seen = seq.row.name }) end
		if seen ~= nil then seq.seen = seen end
		local left = seq.step_started + seq.profile.pre_set_ms - now(self)
		if seen == nil then
			-- PJLink cannot be read: no recheck is possible, the set goes after the wait
			if left > 0 then return wait(self, seq, left, "pre", send_set) end
			return send_set(self, seq)
		end
		-- no time passed since this read when the wait is over: it is the recheck
		if left > 0 then return wait(self, seq, left, "pre", recheck) end
		send_set(self, seq)
	end)
end

send_set = function(self, seq)
	if not may_retry(self, seq, 0) then return no_more(self, seq) end
	seq.tries = seq.tries + 1
	seq.phase = "set"
	local line = pjlink.line("INPT_SET", seq.row.pj)
	if not line then self:_log("error", "the codec refused INPT %s", seq.row.pj) end
	self:_log("debug", "%s: set, try %d", seq.row.name, seq.tries)
	submit(self, seq, {
		op = "input_set", kind = "absolute", key = "input", changes_state = true,
		pjlink = line, k01 = seq.row.k01,
	}, function(result, info)
		seq.server = result.server or info.server or seq.server
		if result.written then
			seq.set_at = now(self)
			seq.first_set_at = seq.first_set_at or seq.set_at
		end
		local reason = self:_cause(result, info, "not_sent")
		if not result.written or result.outcome == "auth_rejected" then
			local word = (reason == "identity_held" and not seq.written) and "refused" or "failed"
			return finish(self, seq, word, { reason = reason, outcome = result.outcome, why = info.why,
				seen = label(seq.seen) })
		end
		local reply = result.outcome == "replied" and type(result.reply) == "table" and result.reply or nil
		if reply and (reply.err == "ERR1" or reply.err == "ERR2") then
			return finish(self, seq, "failed", { reason = "projector_error", err = reply.err })
		end
		if reply and reply.nak then
			return finish(self, seq, "failed", { reason = "unsupported", nak = true })
		end
		seq.receipt = reply ~= nil and (reply.ack == true or (reply.value == "OK" and reply.err == nil))
		wait(self, seq, self.cfg.INPUT_SETTLE_MS, "settle", read_back)
	end)
end

-- After a read that disagreed: the next set, when the gap since the previous one has passed.
next_set = function(self, seq)
	if not may_retry(self, seq, 0) then return no_more(self, seq) end
	local gap_left = (seq.set_at or 0) + seq.profile.gap - now(self)
	if gap_left <= 0 then return send_set(self, seq) end
	-- the repeat would fall outside the window: nothing more can be tried
	if not may_retry(self, seq, gap_left) then return no_more(self, seq) end
	wait(self, seq, gap_left, "gap", send_set)
end

read_back = function(self, seq)
	seq.phase = "read"
	-- never a deadline earlier than the settle: the set that may_retry let out just inside the window
	-- has its read-back due INPUT_SETTLE_MS later, and it must be read, not expired
	local deadline = math.max(limit(seq), now(self) + self.cfg.INPUT_SETTLE_MS)
	submit(self, seq, read_job(), function(result, info)
		self:note(result)
		local seen = self:_seen(result)
		if seen == seq.row then
			return landed(self, seq, { seen = seq.row.name })
		end
		if seen ~= nil then
			seq.seen = seen
			self:_log("info", "%s: the read shows %s", seq.row.name, tostring(label(seen)))
			return next_set(self, seq)
		end
		-- PJLink could not be read: there is no other read-back (08 R1.1).
		finish(self, seq, seq.receipt and "accepted" or "failed", {
			reason = seq.receipt and self:_cause(result, info, "not_read") or "no_reply", outcome = result.outcome,
			why = info.why, seen = label(seq.seen), not_confirmed = true,
		})
	end, deadline)
end

-- Entry points, called by inputs.lua -------------------------------------------------------------

-- Begin a sequence for `row`. `step_started` is the start of the power-on step this sequence
-- belongs to (a replacement passes the old one's), else now.
function S:seq_begin(row, prio, dones, rec_from, profile, step_started)
	local t = now(self)
	local seq = {
		row = row, prio = prio, started = t, step_started = step_started or t, tries = 0, dones = dones,
		record = rec_from ~= nil, record_from = rec_from, written = false, profile = profile,
	}
	self.seq = seq
	if profile.fresh_first then
		fresh(self, seq)
	elseif self.cur == row then
		verify(self, seq)
	else
		send_set(self, seq)
	end
end

-- A newer want() for another row: the callers waiting for the input step move to the new sequence,
-- which inherits the profile and the step's start; the old command's own record resolves with the old
-- sequence.
function S:seq_replace(old, row)
	local carried, kept = {}, {}
	for _, d in ipairs(old.dones) do
		if d.carry then carried[#carried + 1] = d else kept[#kept + 1] = d end
	end
	old.dones, old.replaced_by = kept, row.name
	retire(self, old, "replaced by " .. row.name)
	self:seq_begin(row, old.prio, carried, nil, old.profile, old.step_started)
end

-- A second apply() for the input in progress: duplicates fold (EC R1), the longer profile wins.
function S.seq_join(_, seq, done, rec_from, profile)
	seq.dones[#seq.dones + 1] = { fn = done, carry = rec_from == nil }
	seq.profile = longer(seq.profile, profile)
	if rec_from then
		if not seq.record then seq.record, seq.record_from = true, rec_from end
		seq.prio = "user"
	end
end

-- Ends the running sequence (an Off, an address change): its callers get done("failed", { reason =
-- "cancelled", why }) at once; its command's record says superseded, or accepted when a set was already
-- written, or landed when only the hold read was left.
function S:seq_cancel(why)
	self.want_row = nil
	local seq = self.seq
	if not seq or self.stopped then return end
	local dones = seq.dones
	seq.dones = {}
	retire(self, seq, why or "cancelled")
	local detail = fill(seq, { reason = "cancelled", why = why })
	for _, d in ipairs(dones) do self:_protect("done", d.fn, "failed", detail) end
end

function M.install(Inputs)
	for name, fn in pairs(S) do
		assert(Inputs[name] == nil, "inputs_seq: " .. name .. " twice")
		Inputs[name] = fn
	end
end

return M
