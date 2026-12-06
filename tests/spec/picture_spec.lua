-- projector/picture.lua: the laser blank of docs/v1-design.md §4.12 (§5.2,
-- §5.7; decisions V13, V23, V52). The blank runs against a queue double built
-- from §4.7's interface (jobs wait until the spec starts and answers one), the
-- real PJLink codec and the real texts; the audio frame's rules (the AVMT lane,
-- the last known state across a 2x code, a Toggle from an unknown state, ARA3)
-- have their own block; the last block runs it on the real queue, transport
-- and tcp_tx against the Lua fake projector.

local fake = require("helpers.fake_c4")
local log = require("common.log")
local config = require("projector.config")
local pjlink = require("projector.pjlink")
local texts = require("projector.texts")
local picture = require("projector.picture")
local avmt = require("projector.avmt")

local EPOCH0 = 1796000000
local HOLDER_WHY = "another system holds PJLink (no greeting); resting 30 s"
local ALLOWED = { ["%1AVMT 11\r"] = true, ["%1AVMT 10\r"] = true, ["%1AVMT ?\r"] = true }

local function quiet()
	log.sink = function() end
end

local function copy(t, over)
	local out = {}
	for k, v in pairs(t) do out[k] = v end
	for k, v in pairs(over or {}) do out[k] = v end
	return out
end

-- the audio frame declared (V51, V52): the rules its block tests apply only then
local AUDIO = copy(config, { AUDIO_FRAME = true })

local function timer(ms, fn)
	local t = C4:SetTimer(ms, function() fn() end)
	return { cancel = function() t:Cancel() end }
end

-- §4.7's queue as a double: one job in flight, coalescing by key (the
-- replaced job's done gets "superseded"), cancel by key (done gets
-- "cancelled"), refusals by rule, and beside every why a key of
-- queue.REASONS, as the real queue gives it. q:start() starts the next
-- job, q:finish() answers it: on_result first, then the job's done, as the
-- driver wires it.
local function new_queue(on_result)
	local q = { waiting = {}, inflight = nil, submitted = {}, started = {}, next_id = 0, refuse = nil }
	function q:submit(job)
		if self.refuse then
			local why, reason = self.refuse(job)
			if why then return nil, why, reason end
		end
		if job.key then
			for i, j in ipairs(self.waiting) do
				if j.key == job.key then
					table.remove(self.waiting, i)
					j.done({ op = j.op, outcome = "superseded", written = false, reason = "superseded" },
						{ attempts = 0, why = "replaced by a later command", reason = "superseded" })
					break
				end
			end
		end
		self.next_id = self.next_id + 1
		job.id = self.next_id
		self.submitted[#self.submitted + 1] = job
		self.waiting[#self.waiting + 1] = job
		return job.id
	end
	function q:start()
		assert(not self.inflight, "a job is in flight")
		self.inflight = assert(table.remove(self.waiting, 1), "nothing queued")
		self.started[#self.started + 1] = self.inflight
		return self.inflight
	end
	function q:finish(result, info)
		local job = assert(self.inflight, "nothing in flight")
		self.inflight = nil
		result.op = result.op or job.op
		if on_result then on_result(job, result) end
		job.done(result, info or { attempts = 1, server = result.server })
		return job
	end
	function q:cancel(key_or_id, why)
		for i = #self.waiting, 1, -1 do
			local j = self.waiting[i]
			if j.key == key_or_id or j.id == key_or_id then
				table.remove(self.waiting, i)
				j.done({ op = j.op, outcome = "cancelled", written = false, reason = "cancelled" },
					{ attempts = 0, why = why, reason = "cancelled" })
			end
		end
	end
	function q:idle() return self.inflight == nil and #self.waiting == 0 end
	return q
end

local function pj(job, raw)
	return { server = "pjlink", op = job.op, outcome = "replied", written = true, reply = assert(pjlink.reply(raw)) }
end
local function ok(job) return pj(job, "%1AVMT=OK\r") end
local function stores(code)
	return function(job) return pj(job, "%1AVMT=" .. code .. "\r") end
end

local function harness(cfg, lane)
	local c4 = fake.install_c4()
	local h = { c4 = c4, records = {}, blanks = {}, dones = {} }
	local p
	h.q = new_queue(function(_, result) p:note(result) end)
	p = picture.new({
		now = function() return c4:GetTime() end,
		epoch = function() return EPOCH0 + math.floor(c4.now_ms / 1000) end,
		timer = timer, log = log, config = cfg or config, queue = h.q, avmt = lane,
		on_outcome = function(rec) h.records[#h.records + 1] = rec end,
		on_blank = function(blanked, how) h.blanks[#h.blanks + 1] = { blanked, how } end,
	})
	h.p = p
	function h.serve(answer)
		local job = h.q:start()
		h.q:finish(answer(job))
		return job
	end
	function h.done(result, detail) h.dones[#h.dones + 1] = { result = result, detail = detail } end
	function h.sets()
		local out = {}
		for _, j in ipairs(h.q.submitted) do
			if j.op == "blank_set" then out[#out + 1] = j.pjlink end
		end
		return out
	end
	function h.only_allowed()
		for _, j in ipairs(h.q.submitted) do assert.is_true(ALLOWED[j.pjlink], tostring(j.pjlink)) end
	end
	return h
end

local function text(rec)
	return texts.last_action({ cmd = rec.cmd, what = rec.what, result = rec.result, reason = rec.reason,
		detail = rec.detail, ms = rec.ms })
end

describe("projector.picture", function()
	before_each(quiet)

	it("builds AVMT 11 and AVMT 10 only, on PJLink only; the other AVMT codes never", function()
		assert.same({ On = "11", Off = "10" }, picture.CODES)
		local h = harness()
		h.p:blank("On", "proxy")
		local set = h.q:start()
		assert.same({ "blank_set", "absolute", "blank", true }, { set.op, set.kind, set.key, set.changes_state })
		assert.equal("%1AVMT 11\r", set.pjlink)
		assert.is_nil(set.k01)
		h.q:finish(ok(set))
		local read = h.q:start()
		assert.same({ "blank_read", "query", false, "%1AVMT ?\r" }, { read.op, read.kind, read.changes_state, read.pjlink })
		assert.is_nil(read.k01)
		h.q:finish(stores("11")(read))
		h.p:blank("off")
		h.serve(ok)
		h.serve(stores("10"))
		h.p:blank("Toggle")
		h.serve(stores("10"))
		h.serve(ok)
		h.serve(stores("11"))
		assert.same({ "%1AVMT 11\r", "%1AVMT 10\r", "%1AVMT 11\r" }, h.sets())
		h.only_allowed()
		-- a stored audio-mute code is read, never built; with the audio frame off (the build default) the
		-- picture is taken as shown, as before V52, so the Toggle blanks
		h.p:blank("Toggle")
		h.serve(stores("21"))
		h.serve(ok)
		h.serve(stores("11"))
		assert.same({ "%1AVMT 11\r", "%1AVMT 10\r", "%1AVMT 11\r", "%1AVMT 11\r" }, h.sets())
		h.only_allowed()
	end)

	it("lands when the read-back returns the value set, saying what was set and when, never observed", function()
		local h = harness()
		h.p:blank("On", "programming")
		h.serve(ok)
		assert.same({}, h.records)          -- an OK is a receipt, not the blank
		h.serve(stores("11"))
		local rec = h.records[1]
		assert.same({ "blank", "On", "landed", "programming" }, { rec.cmd, rec.what, rec.result, rec.from })
		assert.same({ "On", "11" }, { rec.detail.stored, rec.detail.code })
		assert.equal(EPOCH0 + 1000, rec.detail.set_at)
		assert.equal("Blank On: landed, stores On", text(rec))
		local st = h.p:state()
		assert.same({ true, "set", EPOCH0 + 1000, "11" }, { st.blanked, st.how, st.at, st.code })
		assert.equal("Blanked by C4 at " .. texts.hhmm(EPOCH0 + 1000), texts.picture(st))
		assert.same({ { true, "set" } }, h.blanks)
		for k in pairs(st) do assert.is_nil(k:find("observ"), k) end
		for k in pairs(rec.detail) do assert.is_nil(k:find("observ"), k) end
		h.c4.advance(60000)
		h.p:blank("Off")
		h.serve(ok)
		h.serve(stores("10"))
		assert.equal("Shown (set " .. texts.hhmm(EPOCH0 + 1060) .. ")", texts.picture(h.p:state()))
	end)

	it("carries set_at only when its own sequence wrote: a refused or unsent blank names no time", function()
		local h = harness()
		h.p:blank("On")
		h.serve(ok)
		h.serve(stores("11"))
		assert.equal(EPOCH0 + 1000, h.records[1].detail.set_at)
		-- the same state asked again, refused before anything was written: the earlier write is not this one's
		h.q.refuse = function(job)
			if job.changes_state then return "identity held", "identity_held" end
		end
		h.p:blank("On")
		assert.same({ "refused", "identity_held" }, { h.records[2].result, h.records[2].reason })
		assert.is_nil(h.records[2].detail.set_at)
		-- and failed with nothing written
		h.q.refuse = nil
		h.p:blank("On")
		h.serve(function(job) return { op = job.op, outcome = "busy", written = false, reason = "pjlink_held" },
			{ why = "held", reason = "pjlink_held" } end)
		assert.same({ "failed", "pjlink_held" }, { h.records[3].result, h.records[3].reason })
		assert.is_nil(h.records[3].detail.set_at)
		-- written, and the read-back could not be made: the write was this sequence's, so it keeps its time
		h.p:blank("On")
		h.serve(ok)
		h.serve(function(job) return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
			{ why = "held", reason = "pjlink_held" } end)
		assert.same({ "accepted", "pjlink_held" }, { h.records[4].result, h.records[4].reason })
		assert.is_number(h.records[4].detail.set_at)
	end)

	it("sends a set once more when the read-back disagrees, then fails with what the projector stores", function()
		local h = harness()
		h.p:blank("On")
		h.serve(ok)
		h.serve(stores("10"))
		assert.same({}, h.records)
		h.serve(ok)
		h.serve(stores("10"))
		assert.is_true(h.q:idle())
		assert.same({ "%1AVMT 11\r", "%1AVMT 11\r" }, h.sets())
		local rec = h.records[1]
		assert.same({ "failed", "stored_other", "Off" }, { rec.result, rec.reason, rec.detail.stored })
		-- disagreeing once, then agreeing: landed after the one re-send
		h = harness()
		h.p:blank("Off")
		h.serve(ok)
		h.serve(stores("11"))
		h.serve(ok)
		h.serve(stores("10"))
		assert.equal("landed", h.records[1].result)
		assert.equal(2, #h.sets())
	end)

	it("Toggle reads the stored value first and sets the other one; an unread value sets nothing", function()
		local h = harness()
		h.p:blank("Toggle", "proxy")
		local read = h.q:start()
		assert.equal("blank_read", read.op)
		h.q:finish(stores("11")(read))
		local set = h.q:start()
		assert.equal("%1AVMT 10\r", set.pjlink)
		h.q:finish(ok(set))
		h.serve(stores("10"))
		assert.same({ "Off", "landed", true }, { h.records[1].what, h.records[1].result, h.records[1].detail.toggle })
		h = harness()
		h.p:blank("Toggle")
		h.serve(function(job) return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
			{ why = HOLDER_WHY, reason = "pjlink_held" } end)
		assert.same({ "Toggle", "failed", "pjlink_held" },
			{ h.records[1].what, h.records[1].result, h.records[1].reason })
		assert.same({}, h.sets())
	end)

	it("shows a stored 11 it did not set as stored by the projector, never as blanked by Control4", function()
		local h = harness()
		-- a never-used unit stores 11 while the picture is on (08 R2.3)
		h.q:submit({ op = "blank_read", kind = "query", prio = "poll", pjlink = pjlink.line("AVMT_Q"),
			done = function() end })
		h.serve(stores("11"))
		local st = h.p:state()
		assert.same({ true, "stored" }, { st.blanked, st.how })
		assert.equal("Blanked by projector", texts.picture(st))
		assert.same({ { true, "stored" } }, h.blanks)
		assert.same({}, h.records)
		-- this driver sets 11: now it is Control4's
		h.p:blank("On")
		h.serve(ok)
		h.serve(stores("11"))
		assert.same({ true, "set" }, { h.p:state().blanked, h.p:state().how })
		-- another PJLink client sets 10 and then 11 again: stored, not ours
		h.p:note(stores("10")({ op = "blank_read" }))
		h.p:note(stores("11")({ op = "blank_read" }))
		assert.same({ true, "stored" }, { h.p:state().blanked, h.p:state().how })
		assert.same({ { true, "stored" }, { true, "set" }, { false, "stored" }, { true, "stored" } }, h.blanks)
	end)

	it("after a power-on, reads the blank and sets 10 once when the projector stores 11", function()
		local h = harness()
		h.p:after_power_on(h.done)
		local read = h.q:start()
		assert.equal("seq", read.prio)
		h.q:finish(stores("11")(read))
		local set = h.q:start()
		assert.equal("%1AVMT 10\r", set.pjlink)
		h.q:finish(ok(set))
		h.serve(stores("10"))
		assert.same({ "landed" }, { h.dones[1].result })
		assert.same({}, h.records)          -- the power sequence reports
		-- 11 again after the one set: failed, never sent twice
		h = harness()
		h.p:after_power_on(h.done)
		h.serve(stores("11"))
		h.serve(ok)
		h.serve(stores("11"))
		assert.same({ "failed", "stored_other" }, { h.dones[1].result, h.dones[1].detail.reason })
		assert.equal(1, #h.sets())
		-- not blanked: nothing set
		h = harness()
		h.p:after_power_on(h.done)
		h.serve(stores("10"))
		assert.same({ "unchanged" }, { h.dones[1].result })
		assert.same({}, h.sets())
		-- UNBLANK_ON_POWER_ON off: nothing read, nothing set
		h = harness(copy(config, { UNBLANK_ON_POWER_ON = false }))
		h.p:after_power_on(h.done)
		assert.same({ "unchanged", "switch_off" }, { h.dones[1].result, h.dones[1].detail.reason })
		assert.same({}, h.q.submitted)
	end)

	it("ends accepted, not confirmed, when PJLink cannot be read after the projector's OK", function()
		local h = harness()
		h.p:blank("On")
		h.serve(ok)
		h.serve(function(job) return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
			{ why = HOLDER_WHY, reason = "pjlink_held" } end)
		assert.same({ "accepted", "pjlink_held" }, { h.records[1].result, h.records[1].reason })
		assert.is_nil(h.p:state().blanked)
		-- nothing written: failed with the cause; the identity held: refused
		h = harness()
		h.p:blank("Off")
		h.serve(function(job)
			return { op = job.op, outcome = "busy", written = false, reason = "pjlink_held" },
				{ why = "no greeting: another system holds PJLink", reason = "pjlink_held" }
		end)
		assert.same({ "failed", "pjlink_held" }, { h.records[1].result, h.records[1].reason })
		h = harness()
		h.q.refuse = function(job)
			if job.changes_state then return "identity held", "identity_held" end
		end
		h.p:blank("On")
		assert.same({ "refused", "identity_held" }, { h.records[1].result, h.records[1].reason })
	end)

	it("reads the queue's reason key, never its words: a reworded why gives the same outcome and key", function()
		local function run(read_info, set_info)
			local h = harness()
			h.p:blank("On")
			if set_info then
				h.serve(function(job) return { op = job.op, outcome = "unusable", written = false }, set_info end)
				return h.records[1]
			end
			h.serve(ok)
			h.serve(function(job) return { op = job.op, outcome = "unusable", written = false }, read_info end)
			return h.records[1]
		end
		local a = run({ why = HOLDER_WHY, reason = "pjlink_held" })
		local b = run({ why = "PJLink: some other client has the port", reason = "pjlink_held" })
		assert.same({ "accepted", "pjlink_held" }, { a.result, a.reason })
		assert.same({ a.result, a.reason }, { b.result, b.reason })
		assert.equal(text(a), text(b))
		local c = run(nil, { why = "PJLink wants a password, said differently", reason = "pjlink_password_required" })
		assert.same({ "failed", "pjlink_password_required" }, { c.result, c.reason })
		-- a key outside queue.REASONS, or none, falls back to a generic key, never "error"
		assert.equal("not_read", run({ why = HOLDER_WHY, reason = "made_up" }).reason)
		assert.equal("not_read", run({ why = HOLDER_WHY }).reason)
		local d = run(nil, { why = "something new", reason = "made_up" })
		assert.same({ "failed", "not_sent", "something new" }, { d.result, d.reason, d.detail.why })
		-- submit's third value is the key when the queue refuses at once
		local h = harness()
		h.q.refuse = function() return "the identity, in other words", "identity_held" end
		h.p:blank("Off")
		assert.same({ "refused", "identity_held" }, { h.records[1].result, h.records[1].reason })
	end)

	it("lets a later blank supersede one not yet written: only the later one reaches the projector", function()
		local h = harness()
		h.p:blank("On")
		h.p:blank("Off")
		assert.same({ "On", "superseded" }, { h.records[1].what, h.records[1].result })
		h.serve(ok)
		h.serve(stores("10"))
		assert.same({ "Off", "landed" }, { h.records[2].what, h.records[2].result })
		for _, job in ipairs(h.q.started) do assert.is_not_equal("%1AVMT 11\r", job.pjlink) end
		-- refused: a state that is not On, Off or Toggle
		h.p:blank("Blink")
		assert.same({ "refused", "bad_state" }, { h.records[3].result, h.records[3].reason })
	end)

	it("stops: no reply of a stopped object acts", function()
		local h = harness()
		h.p:blank("On")
		local set = h.q:start()
		h.p:stop()
		h.q:finish(ok(set))
		assert.is_true(h.q:idle())
		assert.same({}, h.records)
		assert.is_nil(h.p:blank("Off"))
	end)
end)

-- The audio frame is dormant (V51, V52): with config.AUDIO_FRAME false, the build default, nothing the
-- audio work changed is done on the wire or shown; the module is what it was before it.
-- §12 H3 (#55, #61): build 57 logged every power-on unblank that did not land at warn ("blank Off unchanged: nil",
-- "blank Off failed: pjlink_held"), and an unblank whose read met a PJLink that could not be used at ready was lost.
describe("projector.picture: the power-on unblank's log and its deferral (§12 H3)", function()
	local lines

	before_each(function()
		lines = {}
		log.sink = function(line) lines[#lines + 1] = line end
		log.set_debug(true)
	end)

	after_each(function()
		log.set_debug(false)
		quiet()
	end)

	local function grep(needle, level)
		local out = {}
		for _, line in ipairs(lines) do
			if line:find(needle, 1, true) and (level == nil or line:find("[" .. level .. "]", 1, true)) then
				out[#out + 1] = line
			end
		end
		return out
	end

	local function warns()
		local out = {}
		for _, line in ipairs(lines) do
			if line:find("[WARN]", 1, true) then out[#out + 1] = line end
		end
		return out
	end

	-- one PJLink result of another op, replied (an ON poll's INPT ?)
	local function poll_reply()
		return { server = "pjlink", op = "input_read", outcome = "replied", written = true,
			reply = assert(pjlink.reply("%1INPT=32\r")) }
	end

	-- the power-on read refused with `reason` by the queue (nothing written), or answered with outcome `outcome`
	local function deferred(reason, how, still)
		local h = harness()
		if how == "result" then
			h.p:after_power_on(h.done, still)
			h.serve(function(job)
				return { server = "pjlink", op = job.op, outcome = reason == "no_reply" and "no_reply" or "unusable",
					written = reason == "no_reply", reason = reason }, { reason = reason, why = "spec" }
			end)
		else
			h.q.refuse = function(job) if job.op == "blank_read" then return "spec: " .. reason, reason end end
			h.p:after_power_on(h.done, still)
			h.q.refuse = nil
		end
		return h
	end

	it("logs a stored 10 as unchanged at info, with what the projector stores, never 'nil' at warn", function()
		local h = harness()
		h.p:after_power_on(h.done)
		h.serve(stores("10"))
		assert.equal("unchanged", h.dones[1].result)
		assert.equal(1, #grep("picture: blank Off unchanged: stores Off", "INFO"))
		assert.same({}, warns())
		assert.same({}, grep("nil"))
	end)

	it("logs landed, superseded and an accepted power-on unblank at info, and a failed one at warn", function()
		local h = harness()
		h.p:after_power_on(h.done)
		h.serve(stores("11"))
		h.serve(ok)
		h.serve(function(job) return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
			{ reason = "pjlink_held" } end)
		assert.equal("accepted", h.dones[1].result)
		assert.equal(1, #grep("blank Off accepted: pjlink_held", "INFO"))
		assert.same({}, warns())
		h = harness()
		h.p:after_power_on(h.done)
		h.serve(stores("11"))
		h.serve(ok)
		h.serve(stores("11"))
		assert.equal("failed", h.dones[1].result)
		assert.equal(1, #grep("blank Off failed: stored_other", "WARN"))
		-- a user's blank left unconfirmed is a warn
		lines = {}
		h = harness()
		h.p:blank("On")
		h.serve(ok)
		h.serve(function(job) return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
			{ reason = "pjlink_held" } end)
		assert.equal(1, #grep("blank On accepted: pjlink_held", "WARN"))
	end)

	for _, t in ipairs({ { "pjlink_held" }, { "pjlink_slow" }, { "in_flight" }, { "no_reply", "result" },
		{ "pjlink_held", "result" } }) do
		local reason, how = t[1], t[2]
		it("defers when the power-on read fails " .. reason .. (how and " (the queue's result)" or " (refused)")
			.. ": done 'deferred' at once, nothing written, then one read and one set at the first PJLink reply",
			function()
			local h = deferred(reason, how, function() return true end)
			assert.same({ "deferred", reason }, { h.dones[1].result, h.dones[1].detail.reason })
			assert.equal(1, #h.dones, "at once, so the input step is not delayed")
			assert.same({}, h.sets())
			assert.equal(1, #grep("unblank waits for PJLink (", "INFO"))
			assert.equal(1, #grep("blank Off deferred: " .. reason, "INFO"))
			assert.same({}, warns())
			local before = #h.q.submitted
			h.p:note(poll_reply())
			assert.equal(before + 1, #h.q.submitted, "one AVMT ?")
			assert.equal("%1AVMT ?\r", h.q.submitted[#h.q.submitted].pjlink)
			assert.equal(1, #grep("unblank after PJLink came free", "INFO"))
			local read = h.serve(stores("11"))
			assert.equal("seq", read.prio)
			local set = h.serve(ok)
			assert.equal("%1AVMT 10\r", set.pjlink)
			assert.equal("seq", set.prio)
			h.serve(stores("10"))
			assert.same({ "%1AVMT 10\r" }, h.sets())
			assert.same({}, h.records, "not recorded: the power sequence reports")
			assert.equal(1, #h.dones, "the power sequence heard once")
			-- once only: a later reply starts nothing
			local n = #h.q.submitted
			h.p:note(poll_reply())
			assert.equal(n, #h.q.submitted)
			h.only_allowed()
		end)
	end

	for _, reason in ipairs({ "identity_held", "stopped", "cancelled" }) do
		it("does not defer a power-on read that failed " .. reason .. ": failed, and a later reply starts nothing",
			function()
			local h = deferred(reason, nil, function() return true end)
			assert.same({ "failed", reason }, { h.dones[1].result, h.dones[1].detail.reason })
			assert.same({}, grep("unblank waits"))
			local n = #h.q.submitted
			h.p:note(poll_reply())
			assert.equal(n, #h.q.submitted)
		end)
	end

	it("waits while still() is nil (the input step runs), and runs at the first reply after it is true", function()
		local state = nil
		local h = deferred("pjlink_held", nil, function() return state end)
		local n = #h.q.submitted
		h.p:note(poll_reply())
		assert.equal(n, #h.q.submitted, "the input step still runs")
		state = true
		h.p:note(poll_reply())
		assert.equal(n + 1, #h.q.submitted)
		h.serve(stores("10"))
		assert.same({}, h.sets(), "a stored 10: nothing set")
	end)

	it("drops the deferral when still() is false (power changed), and a later reply starts nothing", function()
		local state = false
		local h = deferred("pjlink_held", nil, function() return state end)
		local n = #h.q.submitted
		h.p:note(poll_reply())
		assert.equal(1, #grep("unblank dropped: power changed", "INFO"))
		state = true
		h.p:note(poll_reply())
		assert.equal(n, #h.q.submitted)
	end)

	it("asks still() again between the late read and its set: a power intent started meanwhile sets nothing",
		function()
		local state = true
		local h = deferred("pjlink_held", nil, function() return state end)
		h.p:note(poll_reply())
		assert.equal("%1AVMT ?\r", h.q.submitted[#h.q.submitted].pjlink)
		state = false   -- e.g. an Off that ended path_unusable while the read was out
		local n = #h.q.submitted
		h.serve(stores("11"))
		assert.equal(n, #h.q.submitted, "no AVMT 10")
		assert.same({}, h.sets())
		assert.equal(1, #grep("unblank dropped: power changed before its set", "INFO"))
		assert.equal(1, #grep("blank Off superseded: superseded", "INFO"))
		h.p:note(poll_reply())
		assert.equal(n, #h.q.submitted, "once only")
	end)

	it("ignores results that are not PJLink replies: a 4660 answer, a busy PJLink", function()
		local h = deferred("pjlink_held", nil, function() return true end)
		local n = #h.q.submitted
		h.p:note({ server = "k01", op = "input_set", outcome = "replied", written = true, reply = { ack = true } })
		h.p:note({ server = "pjlink", op = "input_read", outcome = "busy", written = false, reason = "pjlink_held" })
		assert.equal(n, #h.q.submitted)
		h.p:note(poll_reply())
		assert.equal(n + 1, #h.q.submitted)
	end)

	it("drops the deferral past 120 s, at its own timer, and runs nothing after", function()
		local h = deferred("pjlink_held", nil, function() return true end)
		h.c4.advance(config.BOOT_WINDOW_MS)
		assert.same({}, grep("unblank dropped"))
		h.c4.advance(2)
		assert.equal(1, #grep("unblank dropped: past 120 s", "INFO"))
		local n = #h.q.submitted
		h.p:note(poll_reply())
		assert.equal(n, #h.q.submitted)
	end)

	it("drops it past 120 s at the next result too, when the timer is late or missing", function()
		local c4 = fake.install_c4()
		local q = new_queue()
		local p = picture.new({ now = function() return c4:GetTime() end, log = log, config = config, queue = q })
		q.refuse = function() return "spec", "pjlink_held" end
		p:after_power_on(function() end, function() return true end)
		q.refuse = nil
		c4.advance(config.BOOT_WINDOW_MS + 1)
		p:note(poll_reply())
		assert.equal(1, #grep("unblank dropped: past 120 s", "INFO"))
		assert.equal(0, #q.submitted)
	end)

	it("writes nothing for a 2x code read late", function()
		local h = deferred("pjlink_held", nil, function() return true end)
		h.p:note(poll_reply())
		h.serve(stores("21"))
		assert.same({}, h.sets())
		assert.equal(1, #grep("blank Off unchanged: stores 21", "INFO"))
	end)

	it("drops it at a Control4 blank command: the last command wins, and only that command goes out", function()
		for _, cmd in ipairs({ "On", "Off", "Toggle" }) do
			lines = {}
			local h = deferred("pjlink_held", nil, function() return true end)
			h.p:blank(cmd)
			assert.equal(1, #grep("unblank dropped: a Control4 blank command", "INFO"), cmd)
			local n = #h.q.submitted
			h.p:note(poll_reply())
			assert.equal(n, #h.q.submitted, cmd .. ": the reply starts no unblank")
		end
	end)

	it("does not defer again when the late read fails: failed, at warn", function()
		local h = deferred("pjlink_held", nil, function() return true end)
		h.p:note(poll_reply())
		h.serve(function(job) return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
			{ reason = "pjlink_held" } end)
		assert.equal(1, #grep("blank Off failed: pjlink_held", "WARN"))
		local n = #h.q.submitted
		h.p:note(poll_reply())
		assert.equal(n, #h.q.submitted)
	end)

	it("a new power-on ends an older deferral; stop ends it too", function()
		local h = deferred("pjlink_held", nil, function() return true end)
		h.p:after_power_on(h.done, function() return true end)
		assert.equal(1, #grep("unblank dropped: power changed", "INFO"))
		h.serve(stores("10"))
		h = deferred("pjlink_held", nil, function() return true end)
		h.p:stop()
		local n = #h.q.submitted
		h.p:note(poll_reply())
		assert.equal(n, #h.q.submitted)
	end)
end)

describe("projector.picture with the audio frame off (the build default)", function()
	before_each(quiet)

	local function mute_read(code) return stores(code)({ op = "mute_read" }) end

	it("shows a stored 2x code as it is read: no last known state, no last_known", function()
		local h = harness()
		assert.is_false(config.AUDIO_FRAME)
		h.p:blank("On")
		h.serve(ok)
		h.serve(stores("11"))
		h.p:note(mute_read("21"))
		local st = h.p:state()
		assert.same({ nil, "stored", "21" }, { st.blanked, st.how, st.code })
		assert.is_nil(st.last_known)
		assert.same({ { true, "set" }, { nil, "stored" } }, h.blanks)
	end)

	it("Toggles from a stored 2x code as before: the picture is taken as shown, so it blanks", function()
		local h = harness()
		h.p:blank("Off")
		h.serve(ok)
		h.serve(stores("10"))
		h.p:blank("Toggle")
		h.serve(stores("21"))
		assert.equal("%1AVMT 11\r", h.q:start().pjlink)
		-- the last known state is not consulted: a blank known before the 2x code does not make it Off
		local h2 = harness()
		h2.p:blank("On")
		h2.serve(ok)
		h2.serve(stores("11"))
		h2.p:blank("Toggle")
		h2.serve(stores("20"))
		assert.equal("%1AVMT 11\r", h2.q:start().pjlink)
	end)

	it("is never refused 'blank_unknown': a Toggle from a 2x code with nothing known blanks", function()
		local h = harness()
		h.p:blank("Toggle")
		h.serve(stores("21"))
		assert.equal("%1AVMT 11\r", h.q:start().pjlink)
		for _, rec in ipairs(h.records) do assert.is_not_equal("blank_unknown", rec.reason) end
	end)

	it("undoes a stored 11 after a power-on and writes nothing for a 31 or a 2x code", function()
		for _, code in ipairs({ "31", "30", "21", "20", "10" }) do
			local h = harness()
			h.p:after_power_on(h.done)
			h.serve(stores(code))
			assert.same({ "unchanged" }, { h.dones[1].result }, code)
			assert.equal(code, h.dones[1].detail.code)
			assert.same({}, h.sets(), code)
		end
		local h = harness()
		h.p:after_power_on(h.done)
		h.serve(stores("11"))
		assert.equal("%1AVMT 10\r", h.q:start().pjlink)
	end)

	it("follows the switch at each call: the audio rules apply from the next call after it turns true", function()
		local cfg = copy(config)
		local h = harness(cfg)
		h.p:blank("On")
		h.serve(ok)
		h.serve(stores("11"))
		h.p:note(mute_read("21"))
		assert.is_nil(h.p:state().last_known)
		cfg.AUDIO_FRAME = true
		h.p:note(mute_read("20"))
		h.p:note(stores("11")({ op = "blank_read" }))   -- known again (stored by someone else)
		h.p:note(mute_read("21"))
		assert.is_true(h.p:state().last_known)
		cfg.AUDIO_FRAME = false
		h.p:blank("Toggle")
		h.serve(stores("21"))
		assert.equal("%1AVMT 11\r", h.q:start().pjlink)
	end)
end)

-- The audio frame (V52, ARA3): the stored 2x codes, the last known state, the
-- Toggle from an unknown state, the power-on unblank, and the AVMT lane.
describe("projector.picture in the audio frame (V52)", function()
	before_each(quiet)

	-- what a mute's read-back looks like to the picture
	local function mute_read(code) return stores(code)({ op = "mute_read" }) end
	local function blank_read(code) return stores(code)({ op = "blank_read" }) end

	describe("the last known state across a 2x code", function()
		it("keeps blanked, how and when across a stored 21 or 20 and says it is the last known", function()
			local h = harness(AUDIO)
			h.p:blank("On")
			h.serve(ok)
			h.serve(stores("11"))
			local before = h.p:state()
			assert.same({ true, "set", "11" }, { before.blanked, before.how, before.code })
			assert.is_nil(before.last_known)
			h.p:note(mute_read("21"))
			local st = h.p:state()
			assert.same({ true, "set", before.at, "21", true }, { st.blanked, st.how, st.at, st.code, st.last_known })
			-- the row is told once for the change from known to last known, and not again for a 2x that changes nothing
			assert.same({ { true, "set" }, { true, "set" } }, h.blanks)
			h.p:note(mute_read("21"))
			h.p:note(mute_read("20"))
			assert.equal("20", h.p:state().code)
			assert.is_true(h.p:state().last_known)
			assert.equal(2, #h.blanks)
			-- the Picture row's wording for a last known state is texts.lua's (P10's), not pinned here
			assert.is_string(texts.picture(h.p:state()))
		end)

		it("reads a blank_read and a mute_read alike, and nothing else", function()
			local h = harness(AUDIO)
			h.p:note(blank_read("11"))
			assert.same({ true, "stored" }, { h.p:state().blanked, h.p:state().how })
			h.p:note(stores("10")({ op = "input_read" }))
			h.p:note(stores("10")({ op = "key" }))
			assert.same({ true, "11" }, { h.p:state().blanked, h.p:state().code })
			h.p:note(mute_read("10"))
			assert.same({ false, "10" }, { h.p:state().blanked, h.p:state().code })
		end)

		it("ends the last known state at the next code that says something of the laser", function()
			local h = harness(AUDIO)
			h.p:blank("Off")
			h.serve(ok)
			h.serve(stores("10"))
			h.p:note(mute_read("21"))
			assert.is_true(h.p:state().last_known)
			-- another PJLink client blanks: stored, not set by this driver, and no longer 'last known'
			h.p:note(blank_read("11"))
			local st = h.p:state()
			assert.same({ true, "stored", "11" }, { st.blanked, st.how, st.code })
			assert.is_nil(st.last_known)
			assert.same({ true, "stored" }, h.blanks[#h.blanks])
		end)

		it("does not credit this driver with a 11 or 10 it set before a mute overwrote the stored value", function()
			local h = harness(AUDIO)
			h.p:blank("On")
			h.serve(ok)
			h.serve(stores("11"))
			h.p:note(mute_read("21"))
			-- the stored value comes back as 11 without this driver setting it again: someone else's
			h.p:note(blank_read("11"))
			assert.same({ true, "stored" }, { h.p:state().blanked, h.p:state().how })
		end)

		it("knows nothing from a 2x code when nothing was known: the state stays unread", function()
			local h = harness(AUDIO)
			h.p:note(mute_read("21"))
			local st = h.p:state()
			assert.same({ nil, "21" }, { st.blanked, st.code })
			assert.is_nil(st.last_known)
			assert.equal("Not read", texts.picture(st))
		end)

		it("takes a 3x code as a blank (31) or not (30), which is not a mute", function()
			local h = harness(AUDIO)
			h.p:note(blank_read("31"))
			assert.same({ true, "stored" }, { h.p:state().blanked, h.p:state().how })
			h.p:note(blank_read("30"))
			assert.same({ false, "stored", "30" }, { h.p:state().blanked, h.p:state().how, h.p:state().code })
		end)
	end)

	describe("Toggle", function()
		it("works from a stored 11, 10, 31 or 30 as before", function()
			for code, want in pairs({ ["11"] = "%1AVMT 10\r", ["31"] = "%1AVMT 10\r", ["10"] = "%1AVMT 11\r",
				["30"] = "%1AVMT 11\r" }) do
				local h = harness(AUDIO)
				h.p:blank("Toggle")
				h.serve(stores(code))
				assert.equal(want, h.q:start().pjlink, code)
			end
		end)

		it("works from the last known state when a 2x code is stored", function()
			local h = harness(AUDIO)
			h.p:blank("On")
			h.serve(ok)
			h.serve(stores("11"))
			h.p:note(mute_read("21"))
			h.p:blank("Toggle")
			h.serve(stores("21"))
			local set = h.q:start()
			assert.equal("%1AVMT 10\r", set.pjlink)   -- known blanked: the Toggle shows the picture
			h.q:finish(ok(set))
			h.serve(stores("10"))
			assert.same({ "Off", "landed", true }, { h.records[2].what, h.records[2].result, h.records[2].detail.toggle })
			-- known shown: the Toggle blanks
			h.p:note(mute_read("20"))
			h.p:blank("Toggle")
			h.serve(stores("20"))
			assert.equal("%1AVMT 11\r", h.q:start().pjlink)
		end)

		it("is refused 'blank_unknown' from a 2x code with nothing known, and sends nothing", function()
			local h = harness(AUDIO)
			h.p:blank("Toggle", "programming")
			h.serve(stores("21"))
			assert.is_true(h.q:idle())
			assert.same({}, h.sets())
			local rec = h.records[1]
			assert.same({ "blank", "Toggle", "refused", "blank_unknown", "programming" },
				{ rec.cmd, rec.what, rec.result, rec.reason, rec.from })
			assert.same({ true, "21", "21" }, { rec.detail.toggle, rec.detail.stored, rec.detail.code })
			assert.is_nil(h.p:state().blanked)
			-- the choice it asks for works: Blank On and Blank Off do not need to know
			h.p:blank("On")
			h.serve(ok)
			h.serve(stores("11"))
			assert.same({ "blank", "On", "landed" }, { h.records[2].cmd, h.records[2].what, h.records[2].result })
			-- the same after a code that is not a blank's and not a mute's either
			local h2 = harness(AUDIO)
			h2.p:blank("Toggle")
			h2.serve(stores("12"))
			assert.same({ "refused", "blank_unknown" }, { h2.records[1].result, h2.records[1].reason })
			assert.same({}, h2.sets())
		end)

		it("still fails 'not_read' when the stored value cannot be read, and sets nothing", function()
			local h = harness(AUDIO)
			h.p:blank("Toggle")
			h.serve(function(job) return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
				{ why = HOLDER_WHY, reason = "pjlink_held" } end)
			assert.same({ "failed", "pjlink_held" }, { h.records[1].result, h.records[1].reason })
			assert.same({}, h.sets())
		end)
	end)

	describe("the power-on unblank", function()
		it("undoes a blank, 11 or 31, with one set and no more", function()
			for _, code in ipairs({ "11", "31" }) do
				local h = harness(AUDIO)
				h.p:after_power_on(h.done)
				h.serve(stores(code))
				local set = h.q:start()
				assert.equal("%1AVMT 10\r", set.pjlink, code)
				h.q:finish(ok(set))
				h.serve(stores("10"))
				assert.equal("landed", h.dones[1].result, code)
				assert.same({}, h.records)
			end
		end)

		it("writes nothing for a stored 2x code, 10 or 30, and says what it read", function()
			for _, code in ipairs({ "21", "20", "10", "30" }) do
				local h = harness(AUDIO)
				h.p:after_power_on(h.done)
				h.serve(stores(code))
				assert.same({ "unchanged" }, { h.dones[1].result }, code)
				assert.equal(code, h.dones[1].detail.code)
				assert.same({}, h.sets(), code)
			end
		end)
	end)

	describe("the AVMT lane", function()
		-- a lane another sequence holds, which the spec gives back
		local function busy_lane()
			local lane = avmt.new({ now = function() return 0 end, timer = timer, log = log, config = config })
			local held
			lane:acquire("mute", function(release) held = release end)
			return lane, held
		end

		it("takes the lane before the first exchange and gives it back when the read-back ends", function()
			local lane = avmt.new({ timer = timer, log = log })
			local h = harness(AUDIO, lane)
			h.p:blank("On")
			assert.equal("blank", lane:holder())
			h.serve(ok)
			assert.equal("blank", lane:holder())     -- still inside the window
			h.serve(stores("11"))
			assert.is_false(lane:busy())
			assert.equal("landed", h.records[1].result)
		end)

		it("waits for a lane that is busy without sending anything, then runs", function()
			local lane, held = busy_lane()
			local h = harness(AUDIO, lane)
			h.p:blank("On")
			assert.same({}, h.q.submitted)
			assert.same({}, h.records)
			held()
			assert.equal("blank_set", h.q:start().op)
			h.q:finish(ok(h.q.inflight))
			h.serve(stores("11"))
			assert.equal("landed", h.records[1].result)
			assert.is_false(lane:busy())
		end)

		it("a Toggle waits for the lane before it reads", function()
			local lane, held = busy_lane()
			local h = harness(AUDIO, lane)
			h.p:blank("Toggle")
			assert.same({}, h.q.submitted)
			held()
			assert.equal("blank_read", h.q:start().op)
		end)

		it("lets a later blank replace one that waits for the lane: the first is superseded and never sent", function()
			local lane, held = busy_lane()
			local h = harness(AUDIO, lane)
			h.p:blank("On")
			assert.equal(1, lane:queued())
			h.p:blank("Off")
			assert.equal(1, lane:queued())            -- the replaced blank left the lane's line: one waits, not two
			assert.same({ "On", "superseded" }, { h.records[1].what, h.records[1].result })
			assert.same({}, h.q.submitted)
			held()
			h.serve(ok)
			h.serve(stores("10"))
			assert.same({ "%1AVMT 10\r" }, h.sets())
			assert.same({ "Off", "landed" }, { h.records[2].what, h.records[2].result })
			assert.is_false(lane:busy())
		end)

		it("a blank that supersedes one in its window waits for that one's read-back, then runs", function()
			local lane = avmt.new({ timer = timer, log = log })
			local h = harness(AUDIO, lane)
			h.p:blank("On")
			h.serve(ok)                              -- its set was written
			h.p:blank("Off")
			assert.equal(1, #h.q.waiting)            -- the read-back of the retired blank, and no second set yet
			assert.equal("blank_read", h.q.waiting[1].op)
			h.serve(stores("11"))                    -- the retired blank ends accepted: its set was written
			assert.same({ "On", "accepted" }, { h.records[1].what, h.records[1].result })
			h.serve(ok)
			h.serve(stores("10"))
			assert.same({ "Off", "landed" }, { h.records[2].what, h.records[2].result })
			assert.same({ "%1AVMT 11\r", "%1AVMT 10\r" }, h.sets())
			assert.is_false(lane:busy())
		end)

		it("gives the lane back at every ending: failed, refused, superseded, accepted", function()
			local lane = avmt.new({ timer = timer, log = log })
			local h = harness(AUDIO, lane)
			h.p:blank("On")
			h.serve(function(job) return { op = job.op, outcome = "busy", written = false, reason = "pjlink_held" },
				{ why = "held", reason = "pjlink_held" } end)
			assert.same({ "failed", "pjlink_held" }, { h.records[1].result, h.records[1].reason })
			assert.is_false(lane:busy())
			h.q.refuse = function(job)
				if job.changes_state then return "identity held", "identity_held" end
			end
			h.p:blank("Off")
			assert.same({ "refused", "identity_held" }, { h.records[2].result, h.records[2].reason })
			assert.is_false(lane:busy())
			h.q.refuse = nil
			h.p:blank("Toggle")
			h.serve(stores("21"))
			assert.same({ "refused", "blank_unknown" }, { h.records[3].result, h.records[3].reason })
			assert.is_false(lane:busy())
			h.p:blank("On")
			h.serve(ok)
			h.serve(function(job) return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
				{ why = "held", reason = "pjlink_held" } end)
			assert.same({ "accepted", "pjlink_held" }, { h.records[4].result, h.records[4].reason })
			assert.is_false(lane:busy())
		end)

		it("the power-on unblank takes the lane too, and a blank asked meanwhile replaces it", function()
			local lane, held = busy_lane()
			local h = harness(AUDIO, lane)
			h.p:after_power_on(h.done)
			assert.same({}, h.q.submitted)
			h.p:blank("On")
			assert.same({ "superseded" }, { h.dones[1].result })
			held()
			h.serve(ok)
			h.serve(stores("11"))
			assert.same({ "On", "landed" }, { h.records[1].what, h.records[1].result })
		end)

		it("stopping gives the lane back and a waiting sequence never starts", function()
			local lane, held = busy_lane()
			local h = harness(AUDIO, lane)
			h.p:blank("On")
			h.p:stop()
			held()
			assert.same({}, h.q.submitted)
			assert.is_false(lane:busy())
			-- stopped while it holds the lane
			lane = avmt.new({ timer = timer, log = log })
			h = harness(AUDIO, lane)
			h.p:blank("On")
			assert.is_true(lane:busy())
			h.p:stop()
			assert.is_false(lane:busy())
		end)

		it("fails 'stopped' when the lane itself is stopped, and sends nothing", function()
			local lane = avmt.new({ timer = timer, log = log })
			lane:stop()
			local h = harness(AUDIO, lane)
			h.p:blank("On")
			assert.same({ "blank", "On", "failed", "stopped" },
				{ h.records[1].cmd, h.records[1].what, h.records[1].result, h.records[1].reason })
			assert.same({}, h.q.submitted)
		end)
	end)
end)

-- Against the real queue, transport and tcp_tx, with the Lua fake projector
-- attached to the fake runtime (docs/fake-projector-design.md §7.5).
local function stack()
	local fake_projector = require("helpers.fake_projector")
	local tcp_tx = require("common.tcp_tx")
	local transport = require("projector.transport")
	local queue = require("projector.queue")
	local c4 = fake.install_c4()
	local fp = fake_projector.new({ start = "on" })
	fp:attach(fake)
	local h = { c4 = c4, pj = fp, records = {} }
	local now = function() return c4:GetTime() end
	local tx = tcp_tx.new({ client = function() return C4:CreateTCPClient() end, timer = timer, now = now,
		log = log, config = config })
	local tr = transport.new({ now = now, timer = timer, log = log, config = config, tx = tx,
		address = function() return fake_projector.HOST end, password = function() return "" end,
		md5 = function(t) return fake_projector.md5_hex(t) end })
	local p
	local q = queue.new({ now = now, timer = timer, log = log, config = config, transport = tr,
		identity = { held = function() return false end },
		on_result = function(_, result) if p then p:note(result) end end })
	p = picture.new({ now = now, timer = timer, log = log, config = config, queue = q,
		epoch = function() return EPOCH0 end,
		on_outcome = function(rec) h.records[#h.records + 1] = rec end, on_blank = function() end })
	h.p = p
	return h
end

describe("projector.picture against the Lua fake projector", function()
	before_each(quiet)

	it("blanks the laser with one AVMT 11 and shows it back with one AVMT 10", function()
		local h = stack()
		h.p:blank("On")
		h.c4.advance(10000)
		assert.same({ "landed", "On" }, { h.records[1].result, h.records[1].detail.stored })
		assert.equal(1, h.pj:count({ kind = "rx", cmd = "AVMT 11" }))
		assert.equal(1, h.pj:count({ action = "laser:off" }))
		h.p:blank("Off")
		h.c4.advance(10000)
		assert.equal("landed", h.records[2].result)
		assert.equal(1, h.pj:count({ kind = "rx", cmd = "AVMT 10" }))
		assert.equal(1, h.pj:count({ action = "laser:on" }))
		for _, e in ipairs(h.pj:log({ kind = "rx", server = "pjlink" })) do
			assert.is_true(ALLOWED[(e.bytes or ""):gsub("\\r", "\r")] ~= nil or e.holder == true, tostring(e.bytes))
		end
	end)

	it("Toggle on a never-used unit reads its stored 11 and sets 10", function()
		local h = stack()
		h.p:blank("Toggle")
		h.c4.advance(10000)
		assert.same({ "Off", "landed" }, { h.records[1].what, h.records[1].result })
		assert.equal(2, h.pj:count({ kind = "rx", cmd = "AVMT ?" }))   -- the toggle's read and the read-back
		assert.equal(1, h.pj:count({ kind = "rx", cmd = "AVMT 10" }))
		assert.equal(0, h.pj:count({ kind = "rx", cmd = "AVMT 11" }))
	end)
end)
