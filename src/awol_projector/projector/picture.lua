-- The laser blank (docs/v1-design.md §4.12, §5.2, §5.7; decisions V13, V23,
-- V52).
--
-- Blank On is `%1AVMT 11` (laser off), blank Off is `%1AVMT 10` (laser on):
-- the only two AVMT codes this module ever builds; the audio-mute codes (2x,
-- volume.lua's) and the combined ones (3x) are never built here (08 R2.2: they
-- share the one stored value). The only read-back is `%1AVMT ?`, the
-- projector's stored value: the last code set over PJLink by anyone, kept
-- across reboots, `11` on a never-used unit while the picture is on (08 R2.3).
-- So a set lands when the read-back returns the value set ("the projector
-- stores On"), the state says what this driver set and when ("set") or what
-- the projector holds that this driver did not set ("stored"), and nothing
-- here claims the laser was seen. A set is sent again once when the read-back
-- disagrees (§5.7); PJLink only.
--
-- The audio frame (V52, ARA3; dormant until the gate): the mute shares the
-- stored value, so (1) a sequence of this module takes the AVMT lane
-- (projector/avmt.lua) before its first exchange and gives it back when it
-- ends, so that no mute set falls between a blank's set and its read-back
-- (ctx.avmt is optional: without it a sequence runs at once, as before);
-- (2) a stored 2x code (a mute, `21` and `20`) says nothing of the laser, so
-- note() keeps the last known blank state across it and state() says so
-- (`last_known`); and (3) a Toggle works from a stored 10, 11, 30 or 31 or from
-- that last known state, and from neither (a 2x code and nothing known, as
-- after a Director restart: `awol.seen.blank` only seeds variables) it is
-- refused `blank_unknown` instead of guessing and perhaps blanking a picture
-- the owner wanted shown; (4) the power-on unblank also undoes a stored 31.
-- Points 2 to 4 are what this driver does on the wire and shows, so they are
-- dormant too: they apply only while config.AUDIO_FRAME is true (read at each
-- call, so a spec or the driver can flip it). With it false the module is what
-- it was before V52: a stored 2x code is shown as it is read, a Toggle from it
-- sets On (the picture is taken as shown), the power-on unblank undoes a stored
-- 11 only, and nothing new is written; only the lane (point 1, which writes
-- nothing and exists only when the driver hands it over) is independent of it.
--
--   local p = picture.new(ctx)   -- ctx: now, timer, log, config, queue, on_outcome,
--                                --      on_blank = fn(blanked, how) [, epoch] [, avmt]
--   p:blank(state, from)         -- "On" | "Off" | "Toggle"; Toggle reads blank_read first
--   p:after_power_on(done)       -- UNBLANK_ON_POWER_ON: blank_read; if "11" (AUDIO_FRAME: or "31") a blank,
--                                -- one blank_set "10"; done("landed" | "accepted" | "failed" | "unchanged"
--                                -- | "superseded", detail)
--   p:note(result)               -- every blank_read and mute_read result (both read `AVMT ?`)
--   p:state() -> { blanked = bool | nil, how = "set" | "stored" | nil, at = epoch | nil, code = "11" | ...,
--                  last_known = true | nil }   -- last_known (AUDIO_FRAME only): the code is a 2x one;
--                                              -- blanked, how, at are older
--   p:stop()
--
-- Outcome records (§4.15): cmd "blank", what "On" or "Off" (the state set; a
-- Toggle that could not read is "Toggle"), detail.toggle for a Toggle.
-- landed (no reason; detail.stored "On" | "Off", what the projector now
-- stores, and detail.set_at); accepted (the projector said OK, no read
-- followed: reason the queue's key of queue.REASONS, "pjlink_held" ..., or
-- "not_read"); failed "stored_other" (after the one re-send the projector
-- stores another value: detail.stored), "no_reply", the queue's key when
-- nothing was written ("not_sent" when it gave none it lists) or a Toggle
-- could not read ("not_read"), "projector_error", "stopped" (the AVMT lane was
-- stopped); refused "bad_state", "identity_held", "blank_unknown" (AUDIO_FRAME only: a Toggle
-- with the laser state not known: detail.stored the code read, detail.toggle);
-- detail.why keeps the queue's text, only to show; superseded (a later blank
-- before this one's set was written; accepted when it was).
-- after_power_on records nothing: the power sequence reports.

local pjlink = require("projector.pjlink")
local REASONS = require("projector.queue").REASONS

local M = {}

M.CODES = { On = "11", Off = "10" }   -- the only two codes ever set

-- The reads of the stored value: the blank's and the mute's read-back are the same line.
local READS = { blank_read = true, mute_read = true }

-- What a stored code says of the laser: 11 and 31 off, 10 and 30 on; 2x
-- (audio mute only) says nothing of it.
function M.blanked_of(code)
	if code == "11" or code == "31" then return true end
	if code == "10" or code == "30" then return false end
	return nil
end
local blanked_of = M.blanked_of

-- A stored code in the words of a record: "On" (blanked), "Off", or the code.
local function word_of(code)
	local b = blanked_of(code)
	if b == nil then return code end
	return b and "On" or "Off"
end

-- Why an attempt wrote nothing or read nothing: the queue's stable key
-- (info.reason, else the result's own; the closed list queue.REASONS), or
-- `generic` when it gave none of them. info.why is text to show, never parsed.
local function cause(result, info, generic)
	local r = info.reason
	if not REASONS[r or ""] then r = result.reason end
	if REASONS[r or ""] then return r end
	return generic
end

local STATES = { on = "On", off = "Off", toggle = "Toggle" }

-- The audio frame's rules (points 2 to 4 of the header) apply only while it is declared.
local function audio_frame(self)
	return self.cfg.AUDIO_FRAME == true
end

local function stored_of(result)
	if type(result) ~= "table" or result.outcome ~= "replied" or type(result.reply) ~= "table" then return nil end
	local reply = result.reply
	if reply.err ~= nil or type(reply.value) ~= "string" or not reply.value:match("^%d%d$") then return nil end
	return reply.value
end

local Picture = {}
Picture.__index = Picture

function M.new(ctx)
	assert(type(ctx) == "table" and ctx.queue and ctx.config, "picture.new: ctx with queue and config")
	return setmetatable({
		ctx = ctx, cfg = ctx.config,
		seq = nil,
		last_set = nil,     -- { code, at, at_ms }: the code this driver last wrote
		st = { blanked = nil, how = nil, at = nil, code = nil, last_known = false },
		noted = setmetatable({}, { __mode = "k" }),
		lane_seqs = {},     -- the sequences that hold or wait for the AVMT lane
		stopped = false,
	}, Picture)
end

local function now(self) return self.ctx.now() end
local function epoch(self) return self.ctx.epoch and self.ctx.epoch() or nil end

local function log(self, level, fmt, ...)
	local l = self.ctx.log
	if l and l[level] then l[level]("picture: " .. fmt, ...) end
end

local function protect(self, what, fn, ...)
	if type(fn) ~= "function" then return end
	local ok, err = pcall(fn, ...)
	if not ok then log(self, "error", "%s failed: %s", what, tostring(err)) end
end

local function finish(self, seq, result, detail)
	if seq.ended then return end
	seq.ended = true
	if self.seq == seq then self.seq = nil end
	detail.toggle = seq.toggle or nil
	-- set_at is this sequence's own write: a sequence that wrote nothing (refused, held) carries none
	if seq.written and seq.target and self.last_set and self.last_set.code == M.CODES[seq.target] then
		detail.set_at = self.last_set.at
	end
	log(self, result == "landed" and "info" or "warn", "blank %s %s: %s", tostring(seq.target or seq.asked),
		result, tostring(detail.reason))
	if seq.record then
		protect(self, "on_outcome", self.ctx.on_outcome, {
			cmd = "blank", what = seq.target or seq.asked, result = result, reason = detail.reason, detail = detail,
			ms = now(self) - seq.started, at = epoch(self), from = seq.from,
		})
	end
	if seq.done then protect(self, "done", seq.done, result, detail) end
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
	finish(self, seq, seq.written and "accepted" or "superseded", { reason = "superseded" })
end

local function submit(self, seq, job, on_done)
	seq.pending = true
	job.prio = seq.prio
	local function settle(result, info)
		if self.stopped or not seq.pending then return end
		seq.pending = false
		result = type(result) == "table" and result or { outcome = "error", written = false }
		info = type(info) == "table" and info or {}
		if result.written and job.op == "blank_set" then seq.written = true end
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

local function read(self, seq, on_value)
	seq.phase = "read"
	submit(self, seq, { op = "blank_read", kind = "query", pjlink = pjlink.line("AVMT_Q"), changes_state = false },
		function(result, info)
			self:note(result)
			on_value(stored_of(result), result, info)
		end)
end

local set

-- The read-back after a set: equal lands; different re-sends once, then fails.
local function confirm(self, seq)
	local code = M.CODES[seq.target]
	read(self, seq, function(stored, result, info)
		if stored == code then
			return finish(self, seq, "landed", { stored = word_of(code), code = code })
		end
		if stored ~= nil then
			if not seq.resent then
				seq.resent = true
				log(self, "info", "blank %s: the projector stores %s; sent once more", seq.target, stored)
				return set(self, seq)
			end
			return finish(self, seq, "failed", { reason = "stored_other", stored = word_of(stored), code = stored })
		end
		local detail = failure(result, info, "not_read")
		if not seq.receipt then detail.reason = "no_reply" end
		finish(self, seq, seq.receipt and "accepted" or "failed", detail)
	end)
end

set = function(self, seq)
	local code = M.CODES[seq.target]
	seq.phase = "set"
	submit(self, seq, {
		op = "blank_set", kind = "absolute", key = "blank", changes_state = true,
		pjlink = pjlink.line("AVMT_SET", code),
	}, function(result, info)
		if not result.written or result.outcome == "auth_rejected" then
			local detail = failure(result, info, "not_sent")
			local word = (detail.reason == "identity_held" and not seq.written) and "refused" or "failed"
			return finish(self, seq, word, detail)
		end
		self.last_set = { code = code, at = epoch(self), at_ms = now(self) }
		local reply = result.outcome == "replied" and type(result.reply) == "table" and result.reply or nil
		if reply and (reply.err == "ERR1" or reply.err == "ERR2") then
			return finish(self, seq, "failed", { reason = "projector_error", err = reply.err })
		end
		seq.receipt = reply ~= nil and reply.value == "OK" and reply.err == nil
		confirm(self, seq)
	end)
end

-- Last command wins: a running sequence is retired; a set of it not yet
-- started must not reach the projector, and one still waiting for the AVMT
-- lane never starts.
local function take_over(self, seq)
	local old = self.seq
	if old then
		old.retired = true
		self.seq = nil
		if old.handle and old.handle:state() == "waiting" then old.handle:cancel() end
		if old.pending and old.phase == "set" then self.ctx.queue:cancel("blank", "superseded") end
		resolve_retired(self, old)
	end
	self.seq = seq
end

-- The sequence's first step, once the AVMT lane is its (V52, ARA3): at once
-- when the driver gave none or the lane is free, else when the sequences ahead
-- of it have read back. The lane goes back in finish().
local function begin(self, seq, go)
	local av = self.ctx.avmt
	if not av then return go() end
	seq.phase = "lane"
	self.lane_seqs[seq] = true
	local handle, why = av:acquire("blank", function(release)
		if seq.ended or self.stopped then return release() end
		seq.release = release
		go()
	end)
	if not handle then
		self.lane_seqs[seq] = nil
		return finish(self, seq, "failed", { reason = "stopped", why = why })
	end
	seq.handle = handle
end

function Picture:blank(state, from)
	if self.stopped then return nil, "stopped" end
	local asked = type(state) == "string" and STATES[state:lower()] or nil
	from = from or "proxy"
	if not asked then
		protect(self, "on_outcome", self.ctx.on_outcome, {
			cmd = "blank", what = tostring(state), result = "refused", reason = "bad_state", detail = {},
			ms = 0, at = epoch(self), from = from,
		})
		return nil, "bad_state"
	end
	local seq = { asked = asked, target = asked ~= "Toggle" and asked or nil, toggle = asked == "Toggle",
		from = from, prio = "user", record = true, started = now(self) }
	take_over(self, seq)
	if seq.target then
		begin(self, seq, function() set(self, seq) end)
		return true
	end
	-- Toggle: the stored value decides. In the audio frame a 2x code (or any code
	-- that is not a blank's) says nothing of the laser, so the last known state
	-- decides, and with none the Toggle is refused rather than guessed (V52,
	-- ARA3); otherwise the picture is taken as shown, as before V52.
	begin(self, seq, function()
		read(self, seq, function(stored, result, info)
			if stored == nil then return finish(self, seq, "failed", failure(result, info, "not_read")) end
			local blanked = blanked_of(stored)
			if audio_frame(self) then
				if blanked == nil then blanked = self.st.blanked end
				if blanked == nil then
					return finish(self, seq, "refused", { reason = "blank_unknown", stored = word_of(stored), code = stored })
				end
			end
			seq.target = blanked and "Off" or "On"
			set(self, seq)
		end)
	end)
	return true
end

function Picture:after_power_on(done)
	if self.stopped then return end
	if not self.cfg.UNBLANK_ON_POWER_ON then
		protect(self, "done", done, "unchanged", { reason = "switch_off" })
		return
	end
	local seq = { asked = "Off", from = "power", prio = "seq", record = false, started = now(self), done = done }
	take_over(self, seq)
	begin(self, seq, function()
		read(self, seq, function(stored, result, info)
			if stored == nil then return finish(self, seq, "failed", failure(result, info, "not_read")) end
			-- only a blank is undone: 11 (in the audio frame also 31, blank and mute); a 2x code says
			-- nothing of the laser
			if stored ~= "11" and not (stored == "31" and audio_frame(self)) then
				if blanked_of(stored) == nil then
					log(self, "info", "after power-on the projector stores %s, which says nothing of the laser: nothing set",
						stored)
				end
				return finish(self, seq, "unchanged", { stored = word_of(stored), code = stored })
			end
			seq.target, seq.resent = "Off", true   -- one set, no re-send
			set(self, seq)
		end)
	end)
end

function Picture:note(result)
	if self.stopped or type(result) ~= "table" or not READS[result.op] then return end
	if self.noted[result] then return end
	self.noted[result] = true
	local code = stored_of(result)
	if code == nil then return end
	local st, how, at = self.st, "stored", epoch(self)
	local blanked, last_known = blanked_of(code), false
	if blanked == nil and st.blanked ~= nil and audio_frame(self) then
		-- a 2x code (an audio mute) says nothing of the laser: what was known before still stands,
		-- shown as the last known (V52)
		blanked, how, at, last_known = st.blanked, st.how, st.at, true
		self.last_set = nil
	elseif self.last_set and self.last_set.code == code then
		how, at = "set", self.last_set.at
	else
		self.last_set = nil   -- what the projector holds is no longer what this driver set
	end
	local changed = blanked ~= st.blanked or how ~= st.how or last_known ~= st.last_known
	st.blanked, st.how, st.at, st.code, st.last_known = blanked, how, at, code, last_known
	if changed then
		log(self, "info", "the projector stores %s (%s%s)", code, how,
			last_known and "; the laser state is the last known" or "")
		protect(self, "on_blank", self.ctx.on_blank, blanked, how)
	end
end

function Picture:state()
	local st = self.st
	return { blanked = st.blanked, how = st.how, at = st.at, code = st.code, last_known = st.last_known or nil }
end

function Picture:stop()
	self.stopped = true
	self.seq = nil
	-- nothing of a stopped object may hold the lane: waiting sequences never start, a holder gives it back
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
