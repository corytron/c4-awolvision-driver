-- The projector's inputs: the frozen table of docs/v1-design.md §3.4 and the
-- input sequence of §4.10 (with §5.2, §5.7 and decisions V11, V23).
--
-- Only the four codes of the table are ever built: the firmware answers OK to
-- any well-formed unknown INPT pair and switches to HDMI 1 (research
-- 08-firmware-reread.md R2.2), so the driver validates the input itself and
-- never trusts an OK. An input counts as landed only when a read of
-- `%1INPT ?` shows it, INPUT_SETTLE_MS after the set's reply. A read that
-- answers ERR3 means an Android screen is in front: an input like any other
-- ("android"), never an error. A set is sent again only when the read-back
-- disagrees, at most INPUT_TRIES sets within INPUT_WINDOW_MS. Every read-back
-- is PJLink's (4660 has no query, 08 R1.1): when PJLink cannot be read, the
-- sequence ends accepted, not confirmed, with the reason.
--
--   inputs.TABLE                -- { video, audio, name, pj, k01, var } per row, in back-panel order
--   inputs.by_binding(id) -> row | nil          -- a video or an audio binding id
--   inputs.by_code(code) -> row | "android" | "other" | nil   -- an INPT ? answer
--   inputs.cause(result, info, generic) -> the queue's reason key (queue.REASONS), or `generic`
--   local s = inputs.new(ctx)   -- ctx: now, timer, log, config, queue, on_input, on_outcome [, epoch]
--   s:want(binding) -> row | nil, "no input <id> on this projector"
--   s:apply(from, done)         -- done("landed" | "accepted" | "failed" | "superseded", detail), once
--   s:note(result)              -- every input_read result; updates the current input
--   s:current() -> row | "android" | "other" | nil, since (epoch), since_ms
--   s:wanted() -> row | nil     s:cancel(why)    s:stop()
--
-- `from` is who asked: "proxy" or "programming" (an outcome record of its own,
-- cmd "input"), or "power" / "resume" (the input step of a power-on: no record
-- here, the power sequence reports the whole On from done's detail). want()
-- with an unknown id returns nil and the reason and records nothing: its caller
-- reports the refusal. A newer want() replaces the older and restarts a running
-- sequence: the older command's record and done say superseded, or accepted
-- when its set was already written, and a power-on waiting for "the input step"
-- moves to the new sequence (its done reports the input finally confirmed). A
-- second apply() for the input in progress joins it (duplicates fold, EC R1).
-- When the last read already shows the input wanted, the sequence reads first
-- and switches only if needed (EC R4). The sequence never starts by itself: a
-- read that shows another input only updates the current input (EP R2).
--
-- done's detail and the record's: reason (nil when landed; "input_not_confirmed"
-- after INPUT_TRIES sets, with seen = "android" | "other" | an input's name; a
-- key of queue.REASONS when nothing was written or nothing could be read,
-- "not_sent" or "not_read" when the queue gave none it lists; "no_reply",
-- "projector_error", "unsupported" (a 4660 NAK), "superseded",
-- "identity_held"), input, tries, server, seen, outcome, why (the queue's
-- text, only to show).
--
-- Stateful (docs/v1-design.md §4.1): every DriverWorks call comes through ctx;
-- stop() cancels the timers and silences every callback.

local pjlink = require("projector.pjlink")
local REASONS = require("projector.queue").REASONS

local M = {}

-- §3.4, frozen: binding ids and names follow the back panel and never move;
-- if H23 shows another order, only the pj and k01 codes move between rows.
M.TABLE = {
	{ video = 1000, audio = 3000, name = "HDMI 1", pj = "31", k01 = "input_hdmi1", var = "HDMI 1" },
	{ video = 1001, audio = 3001, name = "HDMI 2", pj = "32", k01 = "input_hdmi2", var = "HDMI 2" },
	{ video = 1002, audio = 3002, name = "HDMI 3", pj = "33", k01 = "input_hdmi3", var = "HDMI 3" },
	{ video = 1003, audio = 3003, name = "AV In", pj = "34", k01 = "input_av", var = "AV In" },
}

-- Who asks for the input step of a power-on: the power sequence reports it.
local SEQUENCE_FROM = { power = true, resume = true, seq = true }

-- Why an attempt wrote nothing or read nothing: the queue's stable key
-- (info.reason, else the result's own; the closed list queue.REASONS), or
-- `generic` when it gave none of them. info.why is text to show, never parsed.
function M.cause(result, info, generic)
	local r = type(info) == "table" and info.reason or nil
	if not REASONS[r or ""] then r = type(result) == "table" and result.reason or nil end
	if REASONS[r or ""] then return r end
	return generic
end
local cause = M.cause

function M.by_binding(id)
	local n = tonumber(id)
	if not n then return nil end
	for _, row in ipairs(M.TABLE) do
		if row.video == n or row.audio == n then return row end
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

local function label(seen)
	if type(seen) == "table" then return seen.name end
	return seen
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

local function now(self) return self.ctx.now() end
local function epoch(self) return self.ctx.epoch and self.ctx.epoch() or nil end

local function log(self, level, fmt, ...)
	local l = self.ctx.log
	if l and l[level] then l[level]("inputs: " .. fmt, ...) end
end

local function protect(self, what, fn, ...)
	if type(fn) ~= "function" then return end
	local ok, err = pcall(fn, ...)
	if not ok then log(self, "error", "%s failed: %s", what, tostring(err)) end
end

local function cancel_timer(seq)
	if seq.timer then
		seq.timer:cancel()
		seq.timer = nil
	end
end

local function fill(seq, detail)
	detail.tries = detail.tries or seq.tries
	detail.input = seq.row.name
	detail.server = detail.server or seq.server
	return detail
end

-- One outcome record (§4.15) for the Control4 command that asked, if any.
local function record(self, seq, result, detail)
	if not seq.record then return end
	protect(self, "on_outcome", self.ctx.on_outcome, {
		cmd = "input", what = seq.row.name, result = result, reason = detail.reason, detail = detail,
		ms = now(self) - seq.started, at = epoch(self), from = seq.record_from,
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
		log(self, "info", "%s landed (%d tries)", seq.row.name, seq.tries)
	else
		log(self, "warn", "%s %s: %s", seq.row.name, result, tostring(detail.reason))
	end
	record(self, seq, result, detail)
	for _, d in ipairs(seq.dones) do protect(self, "done", d.fn, result, detail) end
end

-- A sequence replaced (by a newer want) or cancelled ends for the command
-- that started it once nothing of it is pending: superseded when none of its
-- sets was written, else accepted (the projector took it; no read will show it).
local function resolve_retired(self, seq)
	if seq.ended or seq.pending then return end
	seq.ended = true
	cancel_timer(seq)
	local result = seq.written and "accepted" or "superseded"
	local detail = fill(seq, { reason = "superseded", by = seq.replaced_by, why = seq.retire_why })
	record(self, seq, result, detail)
	for _, d in ipairs(seq.dones) do protect(self, "done", d.fn, result, detail) end
end

local function retire(self, seq, why)
	seq.retired, seq.retire_why = true, why
	cancel_timer(seq)
	if self.seq == seq then self.seq = nil end
	if seq.pending and seq.phase == "set" then
		-- a set not yet started must not reach the projector
		self.ctx.queue:cancel("input", why)
	end
	resolve_retired(self, seq)
end

local function may_retry(self, seq)
	return seq.tries < self.cfg.INPUT_TRIES and now(self) - seq.started < self.cfg.INPUT_WINDOW_MS
end

local send_set, read_back

-- Hand one job to the queue; `on_done(result, info)` runs only while `seq`
-- lives, and a retired `seq` resolves instead. A job refused at once arrives
-- as an "unusable" result with the queue's reason.
local function submit(self, seq, job, on_done)
	seq.pending = true
	job.prio = seq.prio
	job.deadline = seq.started + self.cfg.INPUT_WINDOW_MS
	local function settle(result, info)
		if self.stopped or not seq.pending then return end
		seq.pending = false
		result = type(result) == "table" and result or { outcome = "error", written = false }
		info = type(info) == "table" and info or {}
		if result.written then seq.written = true end
		if seq.retired then return resolve_retired(self, seq) end
		if seq.ended then return end
		on_done(result, info)
	end
	job.done = settle
	local id, why, reason = self.ctx.queue:submit(job)
	if not id then settle({ outcome = "unusable", written = false, reason = reason }, { why = why, reason = reason }) end
end

local function read_job()
	return { op = "input_read", kind = "query", pjlink = pjlink.line("INPT_Q"), changes_state = false }
end

-- The last read shows the input wanted: read again, switch only if needed (EC R4).
local function verify(self, seq)
	seq.phase = "verify"
	submit(self, seq, read_job(), function(result)
		self:note(result)
		if seen_of(result) == seq.row then
			return finish(self, seq, "landed", { already = true, seen = seq.row.name })
		end
		send_set(self, seq)
	end)
end

send_set = function(self, seq)
	if not may_retry(self, seq) then
		return finish(self, seq, "failed", { reason = "input_not_confirmed", seen = label(seq.seen) })
	end
	seq.tries = seq.tries + 1
	seq.phase = "set"
	local line = pjlink.line("INPT_SET", seq.row.pj)
	if not line then log(self, "error", "the codec refused INPT %s", seq.row.pj) end
	log(self, "debug", "%s: set, try %d", seq.row.name, seq.tries)
	submit(self, seq, {
		op = "input_set", kind = "absolute", key = "input", changes_state = true,
		pjlink = line, k01 = seq.row.k01,
	}, function(result, info)
		seq.server = result.server or info.server or seq.server
		local reason = cause(result, info, "not_sent")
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
		seq.phase = "settle"
		seq.timer = self.ctx.timer(self.cfg.INPUT_SETTLE_MS, function()
			seq.timer = nil
			if self.stopped or seq.ended or seq.retired then return end
			read_back(self, seq)
		end)
	end)
end

read_back = function(self, seq)
	seq.phase = "read"
	submit(self, seq, read_job(), function(result, info)
		self:note(result)
		local seen = seen_of(result)
		if seen == seq.row then
			return finish(self, seq, "landed", { seen = seq.row.name })
		end
		if seen ~= nil then
			seq.seen = seen
			log(self, "info", "%s: the read shows %s", seq.row.name, tostring(label(seen)))
			return send_set(self, seq)
		end
		-- PJLink could not be read: there is no other read-back (08 R1.1).
		finish(self, seq, seq.receipt and "accepted" or "failed", {
			reason = seq.receipt and cause(result, info, "not_read") or "no_reply", outcome = result.outcome,
			why = info.why, seen = label(seq.seen), not_confirmed = true,
		})
	end)
end

local function begin(self, row, prio, dones, rec_from)
	local seq = { row = row, prio = prio, started = now(self), tries = 0, dones = dones,
		record = rec_from ~= nil, record_from = rec_from, written = false }
	self.seq = seq
	if self.cur == row then verify(self, seq) else send_set(self, seq) end
end

function Inputs:want(binding)
	local row = M.by_binding(binding)
	if not row then
		return nil, string.format("no input %s on this projector", tostring(binding))
	end
	if self.stopped then return row end
	self.want_row = row
	local old = self.seq
	if old and old.row ~= row then
		-- the callers waiting for the input step move to the new sequence;
		-- the old command's own record resolves with the old sequence
		local carried, kept = {}, {}
		for _, d in ipairs(old.dones) do
			if d.carry then carried[#carried + 1] = d else kept[#kept + 1] = d end
		end
		old.dones, old.replaced_by = kept, row.name
		retire(self, old, "replaced by " .. row.name)
		begin(self, row, old.prio, carried, nil)
	end
	return row
end

function Inputs:apply(from, done)
	if self.stopped then return end
	local row = self.want_row
	if not row then
		protect(self, "done", done, "landed", { reason = "no_input_given" })
		return
	end
	local rec_from = (not SEQUENCE_FROM[from or ""]) and (from or "proxy") or nil
	local seq = self.seq
	if seq and seq.row == row then
		seq.dones[#seq.dones + 1] = { fn = done, carry = rec_from == nil }
		if rec_from then
			if not seq.record then seq.record, seq.record_from = true, rec_from end
			seq.prio = "user"
		end
		return
	end
	begin(self, row, rec_from and "user" or "seq", { { fn = done, carry = rec_from == nil } }, rec_from)
end

function Inputs:note(result)
	if self.stopped or type(result) ~= "table" or result.op ~= "input_read" then return end
	if self.noted[result] then return end
	self.noted[result] = true
	local seen = seen_of(result)
	if seen == nil or seen == self.cur then return end
	self.cur, self.cur_since, self.cur_ms = seen, epoch(self), now(self)
	log(self, "info", "current input: %s", tostring(label(seen)))
	protect(self, "on_input", self.ctx.on_input, seen, self.seq == nil, self.seq and "sequence" or "read")
end

function Inputs:current()
	return self.cur, self.cur_since, self.cur_ms
end

function Inputs:wanted()
	return self.want_row
end

-- Ends the running sequence (an Off, an address change): its callers get
-- done("failed", { reason = "cancelled", why }) at once; its command's record
-- says superseded, or accepted when a set was already written.
function Inputs:cancel(why)
	self.want_row = nil
	local seq = self.seq
	if not seq or self.stopped then return end
	local dones = seq.dones
	seq.dones = {}
	retire(self, seq, why or "cancelled")
	local detail = fill(seq, { reason = "cancelled", why = why })
	for _, d in ipairs(dones) do protect(self, "done", d.fn, "failed", detail) end
end

function Inputs:stop()
	self.stopped = true
	if self.seq then cancel_timer(self.seq) end
	self.seq, self.want_row = nil, nil
end

return M
