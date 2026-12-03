-- Volume steps, bounded ramps and the mute (docs/v1-design.md §4.25, §1.2,
-- §1.3 ARA1 and ARA2, §5.7; decision V52; docs/av-compliance-review.md
-- sections 5.4 and 5.5). Dormant until the audio gate (V51): built and tested
-- with AUDIO_FRAME both ways, used only when it is true.
--
-- What the projector can do, and so what this module offers (08 R1.2, R1.5,
-- R2.2, R2.3): a volume STEP, one index a key, over 4660 (`k01sP201` up,
-- `k01sP200` down: acknowledged while the key is in flight, FW only until H30);
-- no level and no read-back of one, so nothing here claims a level and
-- VOLUME_LEVEL_CHANGED is never sent; a discrete MUTE over PJLink (`%1AVMT 21`
-- mute, `%1AVMT 20` unmute), which the projector stores in the one value the
-- laser blank also uses, so it is confirmed only as "the projector stores it"
-- and ends accepted, never landed (the sound is not read); and the mute key
-- (`k01sU009`), a toggle.
--
-- Steps and the key: a step is a key. It is written at most once per request,
-- never repeated after a lost reply (EP rule on keys; the acknowledgement may
-- come before the effect or be lost after it, 08 R3.2), one step in flight at a
-- time (a step that finds another in flight is refused `key_in_flight`; the
-- queue also lets one key at a time through, navigation keys included). Steps
-- of one direction, each within VOL_BURST_MS of the last, are one RUN and make
-- one record, written when the run ends, with its count ("Volume: 7 steps up
-- accepted", ARA1). A RAMP (START_VOL_*, SET_VOL_UP) presses once now and again
-- VOL_REPEAT_MS after each acknowledgement until the first of VOL_HOLD_MAX_MS
-- since it began, VOL_HOLD_MAX_STEPS accepted steps, a release (a STOP_VOL_*
-- if Control4 ever sends one: no page documents an end for these proxies, so
-- the caps are the real end, kept short on purpose), an OFF (halt) or a
-- failure; it makes one record. A run that has no accepted step ends at its
-- first refusal or failure, so a refused command is written at once.
--
-- Mute: "On" and "Off" are an AVMT sequence through the lane of avmt.lua (the
-- set, its read-back, one re-send when the read-back disagrees, a read-back
-- again), so no blank falls between its set and its read-back (ARA3);
-- on_mute(muted, output) is called only after a discrete write read back equal
-- and never after the toggle key or a change made outside Control4 (ARA2; it
-- is MUTE_CHANGED's only source). "Toggle" is the key once, never retried,
-- accepted and not confirmed, with no on_mute: a toggle sent inside a discrete
-- mute's window (its set written, its read-back not yet made) leaves that
-- mute accepted but without on_mute, since the state afterwards is not known.
-- A mute asked while another is waiting or not yet written replaces it (last
-- command wins, as the laser blank does). Nothing here reads the sound.
--
-- Volume and mute are state-changing: refused with the reason ctx.ready() gives
-- while the projector is not ON (`projector_off` when it names none,
-- `projector_starting` while it boots; the rule of keys.lua), held on an
-- identity mismatch (`identity_held`).
--
-- A step that arrives while a RAMP's press is in flight is refused
-- `key_in_flight` and the ramp goes on, as keys.lua's press leaves a hold
-- running; between two presses a step ends the ramp (`another`) and opens its
-- own run. A run's one record names the first FAILURE of its steps (written, no
-- answer; a k01n; nothing sent) and only when nothing failed the first
-- refusal, so a double-tap refused during one step's latency never hides that
-- step's lost reply.
--
--   local vo = volume.new(ctx)    -- ctx: now, timer, log, config, queue, avmt, ready = fn() -> bool[, reason],
--                                 --      on_outcome = fn(record), on_mute = fn(muted, output) [, epoch]
--   vo:step(dir, from)            -- "up" | "down": one step, joining or opening a run -> true | nil, reason
--   vo:hold(dir[, from])          -- START_VOL_*, SET_VOL_UP: a bounded ramp -> true | nil, reason
--   vo:release([dir])             -- STOP_VOL_*: ends a ramp now (or after its step in flight) -> true | false
--   vo:halt([why])                -- the projector went off (or anything else that ends a run now) -> true | false
--   vo:mute(state, from, output)  -- "On" | "Off" | "Toggle" -> true | nil, reason; output is the command's
--                                 --   binding id (nil: 4000, the first audio output)
--   vo:busy() -> bool             -- a step in flight, a run open or a discrete mute under way
--   vo:stop()                     -- nothing of a stopped object is reported
--
-- Outcome records (§4.15), through on_outcome:
--   cmd "volume", what "up" | "down", one per run: result accepted (every step the projector
--     acknowledged; no reason), failed or refused (the first step that was not accepted: reason as keys.lua
--     has them: "no_reply" (written, no answer: it may have been pressed, never repeated), "unsupported" (a
--     4660 k01n, or a direction that is not one), the queue's key of queue.REASONS when nothing was written
--     ("not_sent" when it gave none it lists), "projector_off" or "projector_starting", "key_in_flight",
--     "identity_held"); detail = { steps = accepted, failed = n, refused = n, ramp = true | nil,
--     ended = "burst" | "released" | "cap" | "another" | "halted" | the halt's reason | a failure's reason,
--     cap = "ms" | "steps" | nil, server }.
--   cmd "mute", what "On" | "Off" | "Toggle" (the state asked; a refusal for another word names it):
--     accepted (detail.stored "On" | "Off", detail.code "21" | "20" and detail.set_at when the read-back
--     equalled the write; with no stored, the read could not be made and the reason says why: the queue's
--     key, or "not_read"; a Toggle: detail empty, "accepted, not confirmed"); failed "stored_other" (after the
--     one re-send the projector stores another value: detail.stored the code), "no_reply", the queue's key
--     when nothing was written ("not_sent" otherwise), "projector_error", "unsupported" (a k01n on the
--     toggle); refused "projector_off", "projector_starting", "identity_held", "bad_state" (not On, Off or
--     Toggle), "unsupported" (On or Off while AUDIO_DISCRETE_MUTE is false); superseded (a later mute
--     before this one's set was written; accepted when it was).
-- detail.why keeps the queue's text, only to show.

local pjlink = require("projector.pjlink")
local REASONS = require("projector.queue").REASONS

local M = {}

M.OUTPUT = 4000                             -- the first audio output (v1 §3.3), when a mute names none
M.STEPS = { up = "vol_up", down = "vol_down" }   -- the 4660 frames of k01.lua
M.MUTE_CODES = { On = "21", Off = "20" }   -- the only two AVMT codes this module sets

local MUTE_STATES = { on = "On", off = "Off", toggle = "Toggle" }
local MUTE_WORDS = { ["21"] = "On", ["20"] = "Off" }

-- Refusals among the causes: a rule or a hold, not a failure of the exchange.
local REFUSALS = { identity_held = true, key_in_flight = true }

-- Why nothing was written: the queue's stable key (info.reason, else the
-- result's own; the closed list queue.REASONS), or `generic` when it gave none
-- of them. info.why is text to show, never parsed.
local function cause(result, info, generic)
	local r = info.reason
	if not REASONS[r or ""] then r = result.reason end
	if REASONS[r or ""] then return r end
	return generic
end

local function stored_of(result)
	if type(result) ~= "table" or result.outcome ~= "replied" or type(result.reply) ~= "table" then return nil end
	local reply = result.reply
	if reply.err ~= nil or type(reply.value) ~= "string" or not reply.value:match("^%d%d$") then return nil end
	return reply.value
end

local Volume = {}
Volume.__index = Volume

function M.new(ctx)
	assert(type(ctx) == "table" and ctx.queue and ctx.config and type(ctx.now) == "function"
		and type(ctx.timer) == "function", "volume.new: ctx with now, timer, queue and config")
	return setmetatable({
		ctx = ctx, cfg = ctx.config,
		run = nil,          -- the run (pulses or a ramp) that takes the next step
		inflight = nil,     -- the one step in flight, of whatever run
		mseq = nil,         -- the discrete mute under way
		last_set = nil,     -- { code, at }: the mute code this object last wrote
		lane_seqs = {},     -- the mute sequences that hold or wait for the AVMT lane
		stopped = false,
	}, Volume)
end

local function now(self) return self.ctx.now() end

local function log(self, level, fmt, ...)
	local l = self.ctx.log
	if l and l[level] then l[level]("volume: " .. fmt, ...) end
end

local function protect(self, what, fn, ...)
	if type(fn) ~= "function" then return end
	local ok, err = pcall(fn, ...)
	if not ok then log(self, "error", "%s failed: %s", what, tostring(err)) end
end

local function cancel_timer(t)
	if t then pcall(function() t:cancel() end) end
end

local function emit(self, rec)
	rec.at = self.ctx.epoch and self.ctx.epoch() or nil
	rec.from = rec.from or "proxy"
	rec.ms = rec.ms or 0
	rec.detail = rec.detail or {}
	if rec.result ~= "accepted" then
		log(self, "info", "%s %s %s: %s", rec.cmd, tostring(rec.what), rec.result, tostring(rec.reason))
	end
	protect(self, "on_outcome", self.ctx.on_outcome, rec)
end

local function ready(self)
	if not self.ctx.ready then return true end
	local ok, why = self.ctx.ready()
	if ok then return true end
	return false, type(why) == "string" and why or "projector_off"
end

-- A 4660 exchange's result as an outcome: result word, reason and detail. The
-- step and the toggle key judge alike: k01y accepts, k01n is not supported, a
-- write with no answer may have gone out and is never repeated.
local function judge(self, result, info)
	local outcome = result.outcome or "error"
	local reply = outcome == "replied" and type(result.reply) == "table" and result.reply or nil
	if reply then
		if reply.ack then return "accepted", nil, {} end
		if reply.nak then return "failed", "unsupported", { nak = true } end
	end
	if result.written then
		return "failed", "no_reply", { outcome = outcome, ms = self.cfg.KEY_REPLY_MS }
	end
	local reason = cause(result, info, "not_sent")
	return REFUSALS[reason] and "refused" or "failed", reason, { outcome = outcome, why = info.why }
end

local function sanitize(result, info)
	result = type(result) == "table" and result or { outcome = "error", written = false }
	info = type(info) == "table" and info or {}
	return result, info
end

-- Runs -------------------------------------------------------------------------

local function new_run(self, dir, ramp, from)
	local run = { dir = dir, ramp = ramp, from = from, started = now(self), steps = 0, failed = 0, refused = 0 }
	self.run = run
	return run
end

-- The record's headline is the first failure, else the first refusal: a refusal is a rule at work, a
-- failure may be a press the projector took with no answer, which a reader of the record must not lose.
local function note_bad(run, word, reason, detail)
	if word == "refused" then run.refused = run.refused + 1 else run.failed = run.failed + 1 end
	local bad = run.bad
	if not bad or (bad.result == "refused" and word ~= "refused") then
		run.bad = { result = word, reason = reason, detail = detail }
	end
end

-- The run's one record, from what its steps did.
local function finalize(self, run, ended)
	if run.over then return end
	run.over = true
	cancel_timer(run.timer)
	cancel_timer(run.burst)
	run.timer, run.burst = nil, nil
	if self.run == run then self.run = nil end
	local bad = run.bad
	local detail = bad and bad.detail or {}
	detail.steps, detail.failed, detail.refused = run.steps, run.failed, run.refused
	detail.ramp, detail.ended, detail.cap = run.ramp or nil, ended, run.cap
	emit(self, { cmd = "volume", what = run.dir, result = bad and bad.result or "accepted",
		reason = bad and bad.reason or nil, detail = detail, ms = now(self) - run.started, from = run.from })
end

-- A run is over now, or as soon as its step in flight has answered. A new step
-- opens a new run meanwhile. Every caller passes self.run, which this function
-- clears first, so a run gets here once: the first guard is a defence that the
-- public interface cannot reach (no spec can pin it; the whole suite was run with
-- it raising instead, and it never fired).
local function end_run(self, run, ended)
	if run.over or run.ending then return false end
	if self.run == run then self.run = nil end
	if run.inflight then
		run.ending = ended
		cancel_timer(run.timer)
		cancel_timer(run.burst)
		run.timer, run.burst = nil, nil
		return true
	end
	finalize(self, run, ended)
	return true
end

local function arm_burst(self, run)
	cancel_timer(run.burst)
	run.burst = self.ctx.timer(self.cfg.VOL_BURST_MS, function()
		run.burst = nil
		if self.stopped or run.over or run.ending then return end
		-- a step in flight re-arms this when it answers
		if run.inflight then return end
		finalize(self, run, "burst")
	end)
end

-- Which cap a ramp has reached, if any.
local function capped(self, run)
	if run.steps >= self.cfg.VOL_HOLD_MAX_STEPS then return "steps" end
	if now(self) - run.started >= self.cfg.VOL_HOLD_MAX_MS then return "ms" end
	return nil
end

local send

-- A ramp's reply came: the next press after VOL_REPEAT_MS, or its end.
local function next_press(self, run)
	run.timer = nil
	if self.stopped or run.over then return end
	if run.ending then return finalize(self, run, run.ending) end
	local cap = capped(self, run)
	if cap then
		run.cap = cap
		return finalize(self, run, "cap")
	end
	local ok, reason = send(self, run)
	if not ok then finalize(self, run, reason) end
end

-- The reply of one step.
local function answered(self, step, result, info)
	if self.stopped or step.finished then return end
	step.finished = true
	local run = step.run
	if self.inflight == step then self.inflight = nil end
	run.inflight = nil
	result, info = sanitize(result, info)
	local word, reason, detail = judge(self, result, info)
	detail.server = result.server or info.server
	log(self, "debug", "step %s: %s (%s)", run.dir, word, tostring(reason))
	if word == "accepted" then
		run.steps = run.steps + 1
	else
		note_bad(run, word, reason, detail)
	end
	if run.over then return end
	if run.ending then return finalize(self, run, run.ending) end
	if word ~= "accepted" and (run.ramp or run.steps == 0) then return finalize(self, run, reason) end
	if not run.ramp then return arm_burst(self, run) end
	local cap = capped(self, run)
	if cap then
		run.cap = cap
		return finalize(self, run, "cap")
	end
	run.timer = self.ctx.timer(self.cfg.VOL_REPEAT_MS, function() next_press(self, run) end)
end

-- Checks, then one 4660 step. Returns true, or nil and the reason (counted in
-- the run; the run's caller decides whether that ends it).
send = function(self, run)
	local function bad(word, reason, detail)
		note_bad(run, word, reason, detail or {})
		return nil, reason
	end
	if self.inflight then return bad("refused", "key_in_flight", { busy = true }) end
	local ok, why = ready(self)
	if not ok then return bad("refused", why) end
	local step = { run = run, started = now(self) }
	self.inflight, run.inflight = step, step
	local id, qwhy, qreason = self.ctx.queue:submit({
		op = "vol_step", kind = "key", prio = "user", changes_state = true, name = run.dir,
		k01 = M.STEPS[run.dir],
		reply_ms = self.cfg.KEY_REPLY_MS, deadline = now(self) + self.cfg.KEY_REPLY_MS,
		done = function(result, info) answered(self, step, result, info) end,
	})
	if not id and not step.finished then
		step.finished = true
		if self.inflight == step then self.inflight = nil end
		run.inflight = nil
		local reason = cause({}, { reason = qreason }, "not_sent")
		return bad(REFUSALS[reason] and "refused" or "failed", reason, { why = qwhy })
	end
	return true
end

local function direction(dir)
	if type(dir) ~= "string" then return nil end
	dir = dir:lower()
	return M.STEPS[dir] and dir or nil
end

local function refuse_direction(self, dir, from)
	emit(self, { cmd = "volume", what = tostring(dir), result = "refused", reason = "unsupported", from = from,
		detail = { steps = 0, failed = 0, refused = 1 } })
	return nil, "unsupported"
end

-- A step refused while a ramp's press is out: its own record at once; the ramp is left as it was.
local function refuse_in_flight(self, dir, from)
	emit(self, { cmd = "volume", what = dir, result = "refused", reason = "key_in_flight", from = from,
		detail = { steps = 0, failed = 0, refused = 1, busy = true, ended = "key_in_flight" } })
	return nil, "key_in_flight"
end

function Volume:step(dir, from)
	if self.stopped then return nil, "stopped" end
	from = from or "proxy"
	local d = direction(dir)
	if not d then return refuse_direction(self, dir, from) end
	local run = self.run
	if run and run.ramp and run.inflight then return refuse_in_flight(self, d, from) end
	if run and (run.ramp or run.dir ~= d) then
		end_run(self, run, "another")
		run = nil
	end
	run = run or new_run(self, d, false, from)
	local ok, reason = send(self, run)
	if not ok and run.steps == 0 and not run.inflight then
		finalize(self, run, reason)
		return nil, reason
	end
	arm_burst(self, run)
	return ok or nil, reason
end

function Volume:hold(dir, from)
	if self.stopped then return nil, "stopped" end
	from = from or "proxy"
	local d = direction(dir)
	if not d then return refuse_direction(self, dir, from) end
	local run = self.run
	if run and run.ramp and run.dir == d then return true end
	if run then end_run(self, run, "another") end
	run = new_run(self, d, true, from)
	local ok, reason = send(self, run)
	if not ok then
		finalize(self, run, reason)
		return nil, reason
	end
	return true
end

function Volume:release(dir)
	local run = self.run
	if self.stopped or not run or not run.ramp then return false end
	if dir ~= nil and direction(dir) ~= run.dir then
		log(self, "debug", "release of %s while %s ramps: ignored", tostring(dir), run.dir)
		return false
	end
	return end_run(self, run, "released")
end

function Volume:halt(why)
	local run = self.run
	if self.stopped or not run then return false end
	return end_run(self, run, type(why) == "string" and why or "halted")
end

-- Mute -------------------------------------------------------------------------

-- The mute's own result as an outcome, for the set (PJLink: OK) and the read.
local function finish_mute(self, seq, result, detail)
	if seq.ended then return end
	seq.ended = true
	if self.mseq == seq then self.mseq = nil end
	-- set_at is this sequence's own write: a sequence that wrote nothing (refused, held) carries none
	if seq.written and seq.target and self.last_set and self.last_set.code == M.MUTE_CODES[seq.target] then
		detail.set_at = self.last_set.at
	end
	emit(self, { cmd = "mute", what = seq.target or seq.asked, result = result, reason = detail.reason,
		detail = detail, ms = now(self) - seq.started, from = seq.from })
	-- MUTE_CHANGED's one source (ARA2): a discrete write read back equal, with no toggle inside its window
	if seq.equal and not seq.touched then
		protect(self, "on_mute", self.ctx.on_mute, seq.target == "On", seq.output)
	elseif seq.equal then
		log(self, "info", "mute %s read back equal, but the toggle key was sent inside its window: no MUTE_CHANGED",
			seq.target)
	end
	-- the lane goes back last: the next sequence starts once this one is over
	self.lane_seqs[seq] = nil
	local release = seq.release
	if release then
		seq.release = nil
		release()
	end
end

-- A sequence replaced by a newer one ends once nothing of it is pending:
-- superseded when its set was not written, else accepted.
local function resolve_retired(self, seq)
	if seq.ended or seq.pending then return end
	finish_mute(self, seq, seq.written and "accepted" or "superseded", { reason = "superseded" })
end

local function submit(self, seq, job, on_done)
	seq.pending = true
	job.prio = "user"
	local function settle(result, info)
		if self.stopped or not seq.pending then return end
		seq.pending = false
		result, info = sanitize(result, info)
		if result.written and job.op == "mute_set" then seq.written = true end
		if seq.retired then return resolve_retired(self, seq) end
		if seq.ended then return end
		on_done(result, info)
	end
	job.done = settle
	local id, why, reason = self.ctx.queue:submit(job)
	if not id then settle({ outcome = "unusable", written = false, reason = reason }, { why = why, reason = reason }) end
end

local function failure(result, info, generic)
	return { reason = cause(result, info, generic), outcome = result.outcome, why = info.why }
end

local set

-- The read-back after a set: equal ends accepted with what the projector stores; a different
-- value re-sends once, then fails; no read ends accepted when the projector said OK.
local function confirm(self, seq)
	local code = M.MUTE_CODES[seq.target]
	seq.phase = "read"
	submit(self, seq, { op = "mute_read", kind = "query", pjlink = pjlink.line("AVMT_Q"), changes_state = false },
		function(result, info)
			local stored = stored_of(result)
			if stored == code then
				seq.equal = true
				return finish_mute(self, seq, "accepted", { stored = MUTE_WORDS[code], code = code })
			end
			if stored ~= nil then
				if not seq.resent then
					seq.resent = true
					log(self, "info", "mute %s: the projector stores %s; sent once more", seq.target, stored)
					return set(self, seq)
				end
				return finish_mute(self, seq, "failed",
					{ reason = "stored_other", stored = MUTE_WORDS[stored] or stored, code = stored })
			end
			local detail = failure(result, info, "not_read")
			if not seq.receipt then detail.reason = "no_reply" end
			finish_mute(self, seq, seq.receipt and "accepted" or "failed", detail)
		end)
end

set = function(self, seq)
	local code = M.MUTE_CODES[seq.target]
	seq.phase = "set"
	submit(self, seq, {
		op = "mute_set", kind = "absolute", key = "mute", changes_state = true,
		pjlink = pjlink.line("AVMT_MUTE", code),
	}, function(result, info)
		if not result.written or result.outcome == "auth_rejected" then
			local detail = failure(result, info, "not_sent")
			local word = (detail.reason == "identity_held" and not seq.written) and "refused" or "failed"
			return finish_mute(self, seq, word, detail)
		end
		self.last_set = { code = code, at = self.ctx.epoch and self.ctx.epoch() or nil }
		local reply = result.outcome == "replied" and type(result.reply) == "table" and result.reply or nil
		if reply and (reply.err == "ERR1" or reply.err == "ERR2") then
			return finish_mute(self, seq, "failed", { reason = "projector_error", err = reply.err })
		end
		seq.receipt = reply ~= nil and reply.value == "OK" and reply.err == nil
		confirm(self, seq)
	end)
end

-- Last command wins: a running mute is retired; a set of it not yet started must not reach the
-- projector, and one still waiting for the AVMT lane never starts.
local function take_over(self, seq)
	local old = self.mseq
	if old then
		old.retired = true
		self.mseq = nil
		if old.handle and old.handle:state() == "waiting" then old.handle:cancel() end
		if old.pending and old.phase == "set" then self.ctx.queue:cancel("mute", "superseded") end
		resolve_retired(self, old)
	end
	self.mseq = seq
end

-- The sequence's first step, once the AVMT lane is its (without a lane: at once).
local function begin(self, seq, go)
	local av = self.ctx.avmt
	if not av then return go() end
	seq.phase = "lane"
	self.lane_seqs[seq] = true
	local handle, why = av:acquire("mute", function(release)
		if seq.ended or self.stopped then return release() end
		seq.release = release
		go()
	end)
	if not handle then
		self.lane_seqs[seq] = nil
		return finish_mute(self, seq, "failed", { reason = "stopped", why = why })
	end
	seq.handle = handle
end

local function refuse_mute(self, what, reason, from)
	emit(self, { cmd = "mute", what = what, result = "refused", reason = reason, detail = {}, from = from })
	return nil, reason
end

-- The key: once, never retried, accepted and not confirmed.
local function toggle(self, from, started)
	-- a discrete mute whose set may already be out: the state after the key is not what it reads back
	if self.mseq and self.mseq.phase ~= "lane" then self.mseq.touched = true end
	local done = false
	local id, qwhy, qreason = self.ctx.queue:submit({
		op = "mute_key", kind = "toggle", prio = "user", changes_state = true, name = "mute",
		k01 = "mute_key", reply_ms = self.cfg.KEY_REPLY_MS, deadline = started + self.cfg.KEY_REPLY_MS,
		done = function(result, info)
			if self.stopped or done then return end
			done = true
			result, info = sanitize(result, info)
			local word, reason, detail = judge(self, result, info)
			detail.server = result.server or info.server
			emit(self, { cmd = "mute", what = "Toggle", result = word, reason = reason, detail = detail,
				ms = now(self) - started, from = from })
		end,
	})
	if not id and not done then
		done = true
		local reason = cause({}, { reason = qreason }, "not_sent")
		emit(self, { cmd = "mute", what = "Toggle", result = REFUSALS[reason] and "refused" or "failed",
			reason = reason, detail = { why = qwhy }, from = from })
		return nil, reason
	end
	return true
end

function Volume:mute(state, from, output)
	if self.stopped then return nil, "stopped" end
	from = from or "proxy"
	local asked = type(state) == "string" and MUTE_STATES[state:lower()] or nil
	if not asked then return refuse_mute(self, tostring(state), "bad_state", from) end
	if asked ~= "Toggle" and self.cfg.AUDIO_DISCRETE_MUTE == false then
		return refuse_mute(self, asked, "unsupported", from)
	end
	local ok, why = ready(self)
	if not ok then return refuse_mute(self, asked, why, from) end
	if asked == "Toggle" then return toggle(self, from, now(self)) end
	local seq = { asked = asked, target = asked, from = from, output = output or M.OUTPUT, started = now(self) }
	take_over(self, seq)
	begin(self, seq, function()
		-- the wait for the lane may have outlived the projector's being on
		local still, reason = ready(self)
		if not still then
			return finish_mute(self, seq, "refused", { reason = reason })
		end
		set(self, seq)
	end)
	return true
end

function Volume:busy()
	return self.inflight ~= nil or self.run ~= nil or self.mseq ~= nil
end

function Volume:stop()
	self.stopped = true
	local run = self.run
	if run then
		cancel_timer(run.timer)
		cancel_timer(run.burst)
	end
	self.run, self.inflight, self.mseq = nil, nil, nil
	-- nothing of a stopped object may hold the lane: a waiting mute never starts, a holder gives it back
	for seq in pairs(self.lane_seqs) do
		self.lane_seqs[seq] = nil
		if seq.handle and seq.handle:state() == "waiting" then seq.handle:cancel() end
		local release = seq.release
		if release then
			seq.release = nil
			release()
		end
	end
end

return M
