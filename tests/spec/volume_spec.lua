-- projector/volume.lua: volume steps, bounded ramps and the mute of
-- docs/v1-design.md §4.25 (§1.2, §1.3 ARA1 and ARA2, §5.7; decision V52;
-- docs/av-compliance-review.md sections 5.4 and 5.5). The module runs against
-- a queue double built from §4.7's interface (jobs wait until the spec starts
-- and answers one), the real codecs and a real AVMT lane; the last block runs
-- it on the real queue, transport and tcp_tx against the Lua fake projector.
-- Every claim about the projector is the fake's table and the firmware
-- re-read's (docs/research/08-firmware-reread.md R1.2, R2.2, R2.3).

local fake = require("helpers.fake_c4")
local log = require("common.log")
local config = require("projector.config")
local pjlink = require("projector.pjlink")
local k01 = require("projector.k01")
local avmt = require("projector.avmt")
local volume = require("projector.volume")

local EPOCH0 = 1796000000

local function quiet()
	log.sink = function() end
end

local function copy(t, over)
	local out = {}
	for k, v in pairs(t) do out[k] = v end
	for k, v in pairs(over or {}) do out[k] = v end
	return out
end

local function timer(ms, fn)
	local t = C4:SetTimer(ms, function() fn() end)
	return { cancel = function() t:Cancel() end }
end

-- §4.7's queue as a double: jobs wait until q:start() and q:finish(answer); a job with a key replaces the
-- queued job of that key (the replaced job's done gets "superseded"); q:cancel(key) ends a queued job
-- "cancelled"; q.refuse(job) -> why, reason refuses a submit at once, as the real queue does.
local function new_queue()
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

-- Answers.
local function on4660(job, raw)
	return { server = "k01", op = job.op, outcome = "replied", written = true, reply = assert(k01.reply(raw)) }
end
local function ack(job) return on4660(job, "k01y\r") end
local function nak(job) return on4660(job, "k01n\r") end
local function lost(job)
	return { server = "k01", op = job.op, outcome = "no_reply", written = true, reason = "no_reply" }
end
local function not_written(reason, why)
	return function(job)
		return { op = job.op, outcome = "unusable", written = false, reason = reason },
			{ why = why or reason, reason = reason }
	end
end
local function pj(job, raw)
	return { server = "pjlink", op = job.op, outcome = "replied", written = true, reply = assert(pjlink.reply(raw)) }
end
local function ok(job) return pj(job, "%1AVMT=OK\r") end
local function stores(code)
	return function(job) return pj(job, "%1AVMT=" .. code .. "\r") end
end

local function harness(opts)
	opts = opts or {}
	local c4 = fake.install_c4()
	local h = { c4 = c4, records = {}, mutes = {}, ready_ok = true, ready_why = nil }
	h.q = new_queue()
	h.lane = opts.lane ~= false and avmt.new({ timer = timer, log = log }) or nil
	h.vo = volume.new({
		now = function() return c4:GetTime() end,
		epoch = function() return EPOCH0 + math.floor(c4.now_ms / 1000) end,
		timer = timer, log = log, config = opts.config or config, queue = h.q, avmt = h.lane,
		ready = function() return h.ready_ok, h.ready_why end,
		on_outcome = function(rec) h.records[#h.records + 1] = rec end,
		on_mute = function(muted, output) h.mutes[#h.mutes + 1] = { muted, output } end,
	})
	function h.serve(answer, info)
		local job = h.q:start()
		h.q:finish(answer(job), info)
		return job
	end
	function h.submitted_ops()
		local out = {}
		for _, j in ipairs(h.q.submitted) do out[#out + 1] = j.op end
		return out
	end
	return h
end

local function one(h)
	assert.equal(1, #h.records, "records: " .. #h.records)
	return h.records[1]
end

describe("projector.volume", function()
	before_each(quiet)

	describe("one step", function()
		it("is one 4660 key, in the key's lane of the queue, never a PJLink line", function()
			local h = harness()
			local t0 = h.c4:GetTime()
			assert.is_true(h.vo:step("up", "proxy"))
			local job = h.q:start()
			assert.same({ "vol_step", "key", "user", true, "vol_up", "up" },
				{ job.op, job.kind, job.prio, job.changes_state, job.k01, job.name })
			assert.is_nil(job.pjlink)
			assert.is_nil(job.key)               -- steps are never coalesced
			assert.equal(config.KEY_REPLY_MS, job.reply_ms)
			assert.equal(t0 + config.KEY_REPLY_MS, job.deadline)
			assert.equal("k01sP201\r", k01.frame(job.k01))
			h.q:finish(ack(job))
			h.vo:step("down")
			job = h.q:start()
			assert.same({ "vol_down", "down" }, { job.k01, job.name })
			assert.equal("k01sP200\r", k01.frame(job.k01))
		end)

		it("is accepted on k01y, written when its run ends, with its count and no reason", function()
			local h = harness()
			h.vo:step("up", "proxy")
			h.serve(ack)
			assert.same({}, h.records)           -- the run is still open: a next step may join it
			h.c4.advance(config.VOL_BURST_MS)
			local rec = one(h)
			assert.same({ "volume", "up", "accepted", nil, "proxy" }, { rec.cmd, rec.what, rec.result, rec.reason, rec.from })
			assert.same({ 1, 0, 0, "burst" }, { rec.detail.steps, rec.detail.failed, rec.detail.refused, rec.detail.ended })
			assert.is_nil(rec.detail.ramp)
			assert.equal(EPOCH0 + 1001, rec.at)   -- the fake clock starts at 1000 s
			assert.is_false(h.vo:busy())
		end)

		it("folds steps of one direction, each within VOL_BURST_MS of the last, into one record", function()
			local h = harness()
			for i = 1, 7 do
				h.vo:step("up")
				h.serve(ack)
				h.c4.advance(750)                -- the slider's default pace: inside VOL_BURST_MS
				assert.same({}, h.records, "step " .. i)
			end
			h.c4.advance(config.VOL_BURST_MS)
			local rec = one(h)
			assert.same({ "accepted", 7, "burst" }, { rec.result, rec.detail.steps, rec.detail.ended })
			assert.equal(7, #h.q.submitted)
		end)

		it("starts a new run after a gap longer than VOL_BURST_MS", function()
			local h = harness()
			h.vo:step("up")
			h.serve(ack)
			h.c4.advance(config.VOL_BURST_MS)
			h.c4.advance(1)
			h.vo:step("up")
			h.serve(ack)
			h.c4.advance(config.VOL_BURST_MS)
			assert.equal(2, #h.records)
			assert.same({ 1, 1 }, { h.records[1].detail.steps, h.records[2].detail.steps })
		end)

		it("ends a run at a change of direction and opens another: up 3 then down 2 are two records", function()
			local h = harness()
			for _ = 1, 3 do
				h.vo:step("up")
				h.serve(ack)
			end
			h.vo:step("down")
			assert.same({ "up", 3, "another" }, { h.records[1].what, h.records[1].detail.steps, h.records[1].detail.ended })
			h.serve(ack)
			h.vo:step("down")
			h.serve(ack)
			h.c4.advance(config.VOL_BURST_MS)
			assert.equal(2, #h.records)
			assert.same({ "down", "accepted", 2 }, { h.records[2].what, h.records[2].result, h.records[2].detail.steps })
		end)

		it("never repeats a step after a lost reply: written, no answer, once, and the record is written at once", function()
			local h = harness()
			h.vo:step("up")
			h.serve(lost)
			assert.equal(1, #h.q.submitted)
			assert.is_true(h.q:idle())
			local rec = one(h)
			assert.same({ "failed", "no_reply", 0, 1 }, { rec.result, rec.reason, rec.detail.steps, rec.detail.failed })
			assert.equal(config.KEY_REPLY_MS, rec.detail.ms)
			h.c4.advance(60000)
			assert.equal(1, #h.q.submitted)
			assert.equal(1, #h.records)
			-- and the next request is a new step on a new run
			h.vo:step("up")
			assert.equal(2, #h.q.submitted)
		end)

		it("fails 'unsupported' on a k01n, and counts a failure inside a run that has accepted steps", function()
			local h = harness()
			h.vo:step("up")
			h.serve(nak)
			local rec = one(h)
			assert.same({ "failed", "unsupported" }, { rec.result, rec.reason })
			assert.is_true(rec.detail.nak)
			h = harness()
			h.vo:step("down")
			h.serve(ack)
			h.vo:step("down")
			h.serve(lost)
			assert.same({}, h.records)           -- the run goes on: a later step may be fine
			h.vo:step("down")
			h.serve(ack)
			h.c4.advance(config.VOL_BURST_MS)
			rec = one(h)
			assert.same({ "failed", "no_reply", 2, 1 }, { rec.result, rec.reason, rec.detail.steps, rec.detail.failed })
		end)

		it("is refused while the projector is off or starting, at once, with nothing sent", function()
			local h = harness()
			h.ready_ok, h.ready_why = false, "projector_off"
			assert.same({ nil, "projector_off" }, { h.vo:step("up") })
			local rec = one(h)
			assert.same({ "volume", "up", "refused", "projector_off" }, { rec.cmd, rec.what, rec.result, rec.reason })
			assert.same({}, h.q.submitted)
			h.ready_why = "projector_starting"
			assert.same({ nil, "projector_starting" }, { h.vo:step("down") })
			assert.same({ "refused", "projector_starting" }, { h.records[2].result, h.records[2].reason })
			h.ready_why = nil
			h.vo:step("up")
			assert.same({ "refused", "projector_off" }, { h.records[3].result, h.records[3].reason })
			assert.same({}, h.q.submitted)
			assert.is_false(h.vo:busy())
		end)

		it("is refused by the queue's rules and failed by its other reasons, by key and never by words", function()
			local h = harness()
			h.q.refuse = function() return "the identity, in other words", "identity_held" end
			h.vo:step("up")
			assert.same({ "refused", "identity_held" }, { h.records[1].result, h.records[1].reason })
			h.q.refuse = function() return "one key at a time", "key_in_flight" end
			h.vo:step("up")
			assert.same({ "refused", "key_in_flight" }, { h.records[2].result, h.records[2].reason })
			h.q.refuse = function() return "no such thing", "made_up" end
			h.vo:step("up")
			assert.same({ "failed", "not_sent", "no such thing" },
				{ h.records[3].result, h.records[3].reason, h.records[3].detail.why })
			h.q.refuse = nil
			h.vo:step("up")
			h.serve(not_written("no_route", "nothing to send"))
			assert.same({ "failed", "no_route" }, { h.records[4].result, h.records[4].reason })
			h.vo:step("up")
			h.serve(not_written("expired"))
			assert.same({ "failed", "expired" }, { h.records[5].result, h.records[5].reason })
			h.vo:step("up")
			h.serve(function(job) return { op = job.op, outcome = "unusable", written = false }, { why = "?" } end)
			assert.same({ "failed", "not_sent" }, { h.records[6].result, h.records[6].reason })
			assert.is_false(h.vo:busy())
		end)

		it("refuses a second step while one is in flight, and counts it in its run", function()
			local h = harness()
			h.vo:step("up")
			local job = h.q:start()
			assert.same({ nil, "key_in_flight" }, { h.vo:step("up") })
			assert.equal(1, #h.q.submitted)
			h.q:finish(ack(job))
			h.c4.advance(config.VOL_BURST_MS)
			local rec = one(h)
			assert.same({ "refused", "key_in_flight", 1, 1 }, { rec.result, rec.reason, rec.detail.steps, rec.detail.refused })
		end)

		it("headlines the first failure of a run, never a refusal that came before it", function()
			local h = harness()
			h.vo:step("up")
			local job = h.q:start()
			assert.same({ nil, "key_in_flight" }, { h.vo:step("up") })   -- a double-tap while the first is out
			h.q:finish(lost(job))                                        -- and the first one's reply is lost
			local rec = one(h)
			assert.same({ "failed", "no_reply", 0, 1, 1 },
				{ rec.result, rec.reason, rec.detail.steps, rec.detail.failed, rec.detail.refused })
			assert.equal("no_reply", rec.detail.ended)
			assert.equal(config.KEY_REPLY_MS, rec.detail.ms)             -- the failure's own detail, not the refusal's
			assert.is_nil(rec.detail.busy)
			-- the first failure stays: a later one, or a later refusal, does not replace it
			h = harness()
			h.vo:step("up")
			job = h.q:start()
			h.vo:step("up")                                              -- refused
			h.q:finish(ack(job))                                         -- the first step is accepted
			h.vo:step("up")
			h.serve(nak)                                                 -- the first failure
			h.vo:step("up")
			h.serve(lost)                                                -- a second one
			h.vo:step("up")
			local third = h.q:start()
			h.vo:step("up")                                              -- another refusal
			h.q:finish(ack(third))
			h.c4.advance(config.VOL_BURST_MS)
			rec = one(h)
			assert.same({ "failed", "unsupported", 2, 2, 2 },
				{ rec.result, rec.reason, rec.detail.steps, rec.detail.failed, rec.detail.refused })
			assert.is_true(rec.detail.nak)
			-- refusals alone still headline, the first of them
			h = harness()
			h.vo:step("up")
			job = h.q:start()
			h.vo:step("up")                                              -- key_in_flight: the first step is out
			h.vo:step("up")                                              -- and again
			h.q:finish(ack(job))
			h.c4.advance(config.VOL_BURST_MS)
			rec = one(h)
			assert.same({ "refused", "key_in_flight", 1, 0, 2 },
				{ rec.result, rec.reason, rec.detail.steps, rec.detail.failed, rec.detail.refused })
		end)

		it("does not end a run while its step is in flight, however long the reply takes", function()
			local h = harness()
			h.vo:step("up")
			local job = h.q:start()
			h.c4.advance(config.VOL_BURST_MS * 4)
			assert.same({}, h.records)
			h.q:finish(ack(job))
			assert.same({}, h.records)
			h.c4.advance(config.VOL_BURST_MS)
			assert.equal("accepted", one(h).result)
		end)

		it("refuses a direction that is not one, with a record and nothing sent", function()
			local h = harness()
			for _, dir in ipairs({ "sideways", "", 5, true }) do
				assert.same({ nil, "unsupported" }, { h.vo:step(dir) })
			end
			assert.equal(4, #h.records)
			assert.same({ "refused", "unsupported" }, { h.records[1].result, h.records[1].reason })
			assert.same({}, h.q.submitted)
			assert.same({ nil, "unsupported" }, { h.vo:hold("sideways") })
			-- the refusal names where the command came from, as every other record does
			assert.equal("proxy", h.records[1].from)
			assert.same({ nil, "unsupported" }, { h.vo:step("sideways", "keypad") })
			assert.equal("keypad", h.records[#h.records].from)
			assert.same({ nil, "unsupported" }, { h.vo:hold("sideways", "programming") })
			assert.equal("programming", h.records[#h.records].from)
			h.vo:step(7, "keypad")
			assert.same({ "7", "keypad" }, { h.records[#h.records].what, h.records[#h.records].from })
		end)

		it("accepts the direction in any letter case", function()
			local h = harness()
			h.vo:step("UP")
			assert.equal("vol_up", h.q:start().k01)
		end)
	end)

	describe("a ramp", function()
		it("presses now and again VOL_REPEAT_MS after each acknowledgement, one record at its end", function()
			local h = harness()
			assert.is_true(h.vo:hold("up"))
			local presses = 0
			for _ = 1, 3 do
				h.serve(ack)
				presses = presses + 1
				assert.is_true(h.q:idle())
				h.c4.advance(config.VOL_REPEAT_MS - 1)
				assert.is_true(h.q:idle())
				h.c4.advance(1)
				assert.equal(1, #h.q.waiting)    -- the next press, not before
			end
			assert.equal(3, presses)
			assert.same({}, h.records)
			h.serve(ack)
			assert.is_true(h.vo:release("up"))
			local rec = one(h)
			assert.same({ "volume", "up", "accepted", true, 4, "released" },
				{ rec.cmd, rec.what, rec.result, rec.detail.ramp, rec.detail.steps, rec.detail.ended })
			h.c4.advance(60000)
			assert.equal(4, #h.q.submitted)
			assert.is_false(h.vo:busy())
		end)

		it("ends at VOL_HOLD_MAX_STEPS accepted steps, with no more", function()
			local h = harness()
			h.vo:hold("down")
			for _ = 1, config.VOL_HOLD_MAX_STEPS do
				h.serve(ack)
				h.c4.advance(config.VOL_REPEAT_MS)
			end
			local rec = one(h)
			assert.same({ "accepted", config.VOL_HOLD_MAX_STEPS, "cap", "steps" },
				{ rec.result, rec.detail.steps, rec.detail.ended, rec.detail.cap })
			assert.equal(config.VOL_HOLD_MAX_STEPS, #h.q.submitted)
			assert.is_true(h.q:idle())
			h.c4.advance(60000)
			assert.equal(config.VOL_HOLD_MAX_STEPS, #h.q.submitted)
		end)

		it("ends at VOL_HOLD_MAX_MS after it began, whatever the step count", function()
			local h = harness({ config = copy(config, { VOL_HOLD_MAX_STEPS = 100 }) })
			h.vo:hold("up")
			local presses = 0
			while not h.q:idle() or #h.q.waiting > 0 do
				h.serve(ack)
				presses = presses + 1
				assert(presses < 50, "the ramp does not end")
				h.c4.advance(config.VOL_REPEAT_MS)
			end
			local rec = one(h)
			assert.same({ "accepted", "cap", "ms" }, { rec.result, rec.detail.ended, rec.detail.cap })
			assert.equal(config.VOL_HOLD_MAX_MS / config.VOL_REPEAT_MS, rec.detail.steps)
			assert.is_true(rec.ms >= config.VOL_HOLD_MAX_MS)
		end)

		it("ends the moment a slow reply makes the time cap pass, without a further press", function()
			local h = harness({ config = copy(config, { VOL_HOLD_MAX_STEPS = 100 }) })
			h.vo:hold("up")
			local job = h.q:start()
			h.c4.advance(config.VOL_HOLD_MAX_MS + 500)   -- the reply is very late
			h.q:finish(ack(job))
			local rec = one(h)
			assert.same({ "cap", "ms", 1 }, { rec.detail.ended, rec.detail.cap, rec.detail.steps })
			assert.is_true(h.q:idle())
		end)

		it("never has two presses in flight, and never presses before the previous reply", function()
			local h = harness({ config = copy(config, { VOL_REPEAT_MS = 1 }) })
			h.vo:hold("up")
			local job = h.q:start()
			h.c4.advance(1500)                    -- no reply yet: no second press
			assert.equal(1, #h.q.submitted)
			h.q:finish(ack(job))
			h.c4.advance(1)
			assert.equal(2, #h.q.submitted)
		end)

		it("ends between two presses at once on a release, and one in flight at its reply", function()
			local h = harness()
			h.vo:hold("up")
			h.serve(ack)
			assert.is_true(h.vo:release())
			assert.same({ "released", 1 }, { one(h).detail.ended, one(h).detail.steps })
			h.c4.advance(60000)
			assert.equal(1, #h.q.submitted)
			-- a press in flight: the release waits for its reply, which still counts
			h = harness()
			h.vo:hold("down")
			local job = h.q:start()
			assert.is_true(h.vo:release("down"))
			assert.same({}, h.records)
			h.q:finish(ack(job))
			assert.same({ "released", 1, "accepted" }, { one(h).detail.ended, one(h).detail.steps, one(h).result })
			h.c4.advance(60000)
			assert.equal(1, #h.q.submitted)
			assert.is_false(h.vo:busy())
		end)

		it("ignores a release of the other direction, or of nothing, without a record", function()
			local h = harness()
			assert.is_false(h.vo:release("up"))
			assert.is_false(h.vo:release())
			assert.same({}, h.records)
			h.vo:hold("up")
			h.serve(ack)
			assert.is_false(h.vo:release("down"))
			assert.same({}, h.records)
			assert.is_true(h.vo:release("up"))
			assert.equal(1, #h.records)
			-- a pulse run is not a ramp: a stop of it is informational
			h = harness()
			h.vo:step("up")
			h.serve(ack)
			assert.is_false(h.vo:release("up"))
			assert.same({}, h.records)
		end)

		it("ends at a failure with its reason, and the steps before it still count", function()
			local h = harness()
			h.vo:hold("up")
			h.serve(ack)
			h.c4.advance(config.VOL_REPEAT_MS)
			h.serve(lost)
			local rec = one(h)
			assert.same({ "failed", "no_reply", 1, "no_reply" }, { rec.result, rec.reason, rec.detail.steps, rec.detail.ended })
			h.c4.advance(60000)
			assert.equal(2, #h.q.submitted)
			-- a k01n on the first press: nothing was pressed
			h = harness()
			h.vo:hold("down")
			h.serve(nak)
			assert.same({ "failed", "unsupported", 0 }, { one(h).result, one(h).reason, one(h).detail.steps })
		end)

		it("ends when the projector stops being ready between presses, refused with the reason", function()
			local h = harness()
			h.vo:hold("up")
			h.serve(ack)
			h.ready_ok, h.ready_why = false, "projector_off"
			h.c4.advance(config.VOL_REPEAT_MS)
			local rec = one(h)
			assert.same({ "refused", "projector_off", 1, "projector_off" },
				{ rec.result, rec.reason, rec.detail.steps, rec.detail.ended })
			assert.equal(1, #h.q.submitted)
		end)

		it("is refused at its first press when the projector is not ready, with one record", function()
			local h = harness()
			h.ready_ok, h.ready_why = false, "projector_starting"
			assert.same({ nil, "projector_starting" }, { h.vo:hold("up") })
			assert.same({ "refused", "projector_starting", true }, { one(h).result, one(h).reason, one(h).detail.ramp })
			assert.same({}, h.q.submitted)
		end)

		it("ends at halt, as an OFF does, with the reason it was given", function()
			local h = harness()
			h.vo:hold("up")
			h.serve(ack)
			assert.is_true(h.vo:halt("off"))
			assert.same({ "accepted", "off", 1 }, { one(h).result, one(h).detail.ended, one(h).detail.steps })
			h.c4.advance(60000)
			assert.equal(1, #h.q.submitted)
			assert.is_false(h.vo:halt())
			-- a pulse run too, and with a press in flight at its reply
			h = harness()
			h.vo:hold("up")
			local job = h.q:start()
			assert.is_true(h.vo:halt())
			assert.same({}, h.records)
			h.q:finish(ack(job))
			assert.same({ "halted", 1 }, { one(h).detail.ended, one(h).detail.steps })
		end)

		it("is idempotent for the same direction, and replaced by the other, each with one record", function()
			local h = harness()
			h.vo:hold("up")
			assert.is_true(h.vo:hold("up"))
			assert.equal(1, #h.q.submitted)
			h.serve(ack)
			h.vo:hold("down")                     -- the other direction: the first ramp ends, the second starts
			assert.same({ "up", "another", 1 }, { h.records[1].what, h.records[1].detail.ended, h.records[1].detail.steps })
			assert.equal(1, #h.q.waiting)
			assert.equal("vol_down", h.q.waiting[1].k01)
			h.serve(ack)
			h.vo:release()
			assert.equal(2, #h.records)
			assert.same({ "down", "released" }, { h.records[2].what, h.records[2].detail.ended })
		end)

		it("is ended by a step: the ramp's record is written, the step opens its own run", function()
			local h = harness()
			h.vo:hold("up")
			h.serve(ack)
			h.vo:step("up")
			assert.same({ true, "another" }, { h.records[1].detail.ramp, h.records[1].detail.ended })
			h.serve(ack)
			h.c4.advance(config.VOL_BURST_MS)
			assert.equal(2, #h.records)
			assert.is_nil(h.records[2].detail.ramp)
			h.c4.advance(60000)
			assert.equal(2, #h.q.submitted)
		end)

		it("is not ended by a step that arrives while its press is in flight: the step is refused, the ramp goes on",
		function()
			local h = harness()
			h.vo:hold("up")
			local job = h.q:start()                          -- the ramp's press is out
			assert.same({ nil, "key_in_flight" }, { h.vo:step("up") })
			assert.same({ nil, "key_in_flight" }, { h.vo:step("down") })   -- the other direction too
			assert.equal(2, #h.records)
			assert.same({ "up", "refused", "key_in_flight", 1, 0 },
				{ h.records[1].what, h.records[1].result, h.records[1].reason, h.records[1].detail.refused,
					h.records[1].detail.steps })
			assert.same({ "down", "refused", "key_in_flight" },
				{ h.records[2].what, h.records[2].result, h.records[2].reason })
			assert.is_nil(h.records[1].detail.ramp)
			assert.equal(1, #h.q.submitted)                  -- nothing more was sent
			h.q:finish(ack(job))
			assert.equal(2, #h.records)                      -- the ramp has not ended, and wrote no record
			h.c4.advance(config.VOL_REPEAT_MS)
			assert.equal(1, #h.q.waiting)                    -- its next press
			assert.equal("vol_up", h.q.waiting[1].k01)
			h.serve(ack)
			assert.is_true(h.vo:release("up"))               -- and it is still the ramp that releases
			local rec = h.records[3]
			assert.same({ "up", "accepted", true, 2, "released" },
				{ rec.what, rec.result, rec.detail.ramp, rec.detail.steps, rec.detail.ended })
			assert.equal(3, #h.records)
		end)

		it("is bounded even when every limit is generous: the ceiling holds VOL_HOLD_MAX_STEPS at its default", function()
			assert.is_true(config.VOL_HOLD_MAX_STEPS <= 8)
			assert.is_true(config.VOL_HOLD_MAX_MS <= 2000)
			assert.is_true(config.VOL_REPEAT_MS >= 200)
		end)
	end)

	describe("the mute, discrete", function()
		it("sets 21 for On, reads it back and ends accepted with what the projector stores, never landed", function()
			local h = harness()
			assert.is_true(h.vo:mute("On", "proxy", 4000))
			local set = h.q:start()
			assert.same({ "mute_set", "absolute", "mute", true, "%1AVMT 21\r" },
				{ set.op, set.kind, set.key, set.changes_state, set.pjlink })
			assert.is_nil(set.k01)
			assert.is_true(h.vo:busy())
			h.q:finish(ok(set))
			assert.same({}, h.records)            -- an OK is a receipt
			local read = h.q:start()
			assert.same({ "mute_read", "query", false, "%1AVMT ?\r" }, { read.op, read.kind, read.changes_state, read.pjlink })
			h.q:finish(stores("21")(read))
			local rec = one(h)
			assert.same({ "mute", "On", "accepted", nil, "proxy" }, { rec.cmd, rec.what, rec.result, rec.reason, rec.from })
			assert.same({ "On", "21", EPOCH0 + 1000 }, { rec.detail.stored, rec.detail.code, rec.detail.set_at })
			assert.not_equal("landed", rec.result)
			assert.same({ { true, 4000 } }, h.mutes)
			assert.is_false(h.vo:busy())
			assert.is_false(h.lane:busy())
		end)

		it("sets 20 for Off and tells the output the command named, else 4000", function()
			local h = harness()
			h.vo:mute("Off", "proxy", 4001)
			h.serve(ok)
			h.serve(stores("20"))
			assert.equal("%1AVMT 20\r", h.q.started[1].pjlink)
			assert.same({ "mute", "Off", "accepted" }, { h.records[1].cmd, h.records[1].what, h.records[1].result })
			assert.same({ { false, 4001 } }, h.mutes)
			h.vo:mute("on")
			h.serve(ok)
			h.serve(stores("21"))
			assert.same({ false, 4001 }, h.mutes[1])
			assert.same({ true, volume.OUTPUT }, h.mutes[2])
			assert.equal(4000, volume.OUTPUT)
		end)

		it("sends the set again once when the read-back disagrees, and notifies after the second read equals", function()
			local h = harness()
			h.vo:mute("On")
			h.serve(ok)
			h.serve(stores("20"))
			assert.same({}, h.records)
			assert.same({}, h.mutes)
			h.serve(ok)
			h.serve(stores("21"))
			assert.same({ "accepted", "On" }, { one(h).result, one(h).detail.stored })
			assert.same({ { true, 4000 } }, h.mutes)
			local sets = 0
			for _, j in ipairs(h.q.started) do
				if j.op == "mute_set" then sets = sets + 1 end
			end
			assert.equal(2, sets)
		end)

		it("fails 'stored_other' after the one re-send, saying what it stores, and notifies nothing", function()
			local h = harness()
			h.vo:mute("On")
			h.serve(ok)
			h.serve(stores("11"))
			h.serve(ok)
			h.serve(stores("11"))
			assert.is_true(h.q:idle())
			local rec = one(h)
			assert.same({ "failed", "stored_other", "11" }, { rec.result, rec.reason, rec.detail.stored })
			assert.same({}, h.mutes)
			assert.is_false(h.lane:busy())
		end)

		it("ends accepted with the cause when the read-back could not be made, and notifies nothing", function()
			local h = harness()
			h.vo:mute("On")
			h.serve(ok)
			h.serve(not_written("pjlink_held", "another system holds PJLink"))
			local rec = one(h)
			assert.same({ "accepted", "pjlink_held" }, { rec.result, rec.reason })
			assert.is_nil(rec.detail.stored)
			assert.same({}, h.mutes)
			-- an unreadable value, with no read key at all: not_read
			h = harness()
			h.vo:mute("Off")
			h.serve(ok)
			h.serve(function(job) return { op = job.op, outcome = "unusable", written = false }, { why = "?" } end)
			assert.same({ "accepted", "not_read" }, { one(h).result, one(h).reason })
			assert.same({}, h.mutes)
		end)

		it("fails 'no_reply' when written without a receipt and without a read-back", function()
			local h = harness()
			h.vo:mute("On")
			h.serve(function(job)
				return { server = "pjlink", op = job.op, outcome = "reply_timeout", written = true, reason = "no_reply" }
			end)
			h.serve(not_written("pjlink_held"))
			assert.same({ "failed", "no_reply" }, { one(h).result, one(h).reason })
			assert.same({}, h.mutes)
		end)

		it("fails when nothing was written, with the queue's key; refused when the identity is held", function()
			local h = harness()
			h.vo:mute("On")
			h.serve(not_written("pjlink_password_required", "PJLink wants a password"))
			assert.same({ "failed", "pjlink_password_required" }, { one(h).result, one(h).reason })
			assert.is_false(h.lane:busy())
			h = harness()
			h.q.refuse = function(job)
				if job.changes_state then return "identity held", "identity_held" end
			end
			h.vo:mute("On")
			assert.same({ "refused", "identity_held" }, { one(h).result, one(h).reason })
			assert.same({}, h.mutes)
			assert.is_false(h.lane:busy())
		end)

		it("ends failed 'projector_error' on ERR1 or ERR2 from the set, and does not read back", function()
			local h = harness()
			h.vo:mute("On")
			h.serve(function(job) return pj(job, "%1AVMT=ERR2\r") end)
			assert.same({ "failed", "projector_error", "ERR2" }, { one(h).result, one(h).reason, one(h).detail.err })
			assert.is_true(h.q:idle())
			assert.same({}, h.mutes)
		end)

		it("is refused while the projector is off or starting, and sends nothing", function()
			local h = harness()
			h.ready_ok, h.ready_why = false, "projector_off"
			assert.same({ nil, "projector_off" }, { h.vo:mute("On") })
			assert.same({ "mute", "On", "refused", "projector_off" },
				{ h.records[1].cmd, h.records[1].what, h.records[1].result, h.records[1].reason })
			h.ready_why = "projector_starting"
			h.vo:mute("Toggle")
			assert.same({ "Toggle", "refused", "projector_starting" },
				{ h.records[2].what, h.records[2].result, h.records[2].reason })
			assert.same({}, h.q.submitted)
			assert.is_false(h.lane:busy())
		end)

		it("is refused when the projector goes off while the mute waits for the lane", function()
			local h = harness()
			local held
			h.lane:acquire("blank", function(release) held = release end)
			h.vo:mute("On")
			assert.same({}, h.q.submitted)
			h.ready_ok, h.ready_why = false, "projector_off"
			held()
			assert.same({ "refused", "projector_off" }, { one(h).result, one(h).reason })
			assert.same({}, h.q.submitted)
			assert.is_false(h.lane:busy())
		end)

		it("is refused 'bad_state' for another word, and 'unsupported' for On and Off with only the toggle declared",
		function()
			local h = harness()
			for _, word in ipairs({ "Maybe", "", 5, true }) do
				assert.same({ nil, "bad_state" }, { h.vo:mute(word) })
			end
			assert.equal(4, #h.records)
			assert.same({ "mute", "refused", "bad_state" }, { h.records[1].cmd, h.records[1].result, h.records[1].reason })
			assert.same({}, h.q.submitted)
			h = harness({ config = copy(config, { AUDIO_DISCRETE_MUTE = false }) })
			assert.same({ nil, "unsupported" }, { h.vo:mute("On") })
			assert.same({ nil, "unsupported" }, { h.vo:mute("Off") })
			assert.same({ "refused", "unsupported", "On" }, { h.records[1].result, h.records[1].reason, h.records[1].what })
			assert.same({}, h.q.submitted)
			-- the toggle is what a toggle-only declaration is for
			assert.is_true(h.vo:mute("Toggle"))
			assert.equal("mute_key", h.q:start().op)
		end)

		it("lets a later mute replace one whose set was not written: only the later one reaches the projector", function()
			local h = harness()
			h.vo:mute("On")
			h.vo:mute("Off")
			assert.same({ "On", "superseded" }, { h.records[1].what, h.records[1].result })
			h.serve(ok)
			h.serve(stores("20"))
			local sets = {}
			for _, j in ipairs(h.q.started) do
				if j.op == "mute_set" then sets[#sets + 1] = j.pjlink end
			end
			assert.same({ "%1AVMT 20\r" }, sets)
			assert.same({ { false, 4000 } }, h.mutes)
			assert.equal(2, #h.records)
		end)

		it("a later mute replaces one that waits for the lane: it leaves the lane's line and never starts", function()
			local h = harness()
			local held
			h.lane:acquire("blank", function(release) held = release end)
			h.vo:mute("On")
			assert.equal(1, h.lane:queued())
			h.vo:mute("Off")
			assert.equal(1, h.lane:queued())             -- one waits, not two
			assert.same({ "mute", "On", "superseded" }, { h.records[1].cmd, h.records[1].what, h.records[1].result })
			assert.same({}, h.q.submitted)
			held()
			h.serve(ok)
			h.serve(stores("20"))
			assert.same({ "%1AVMT 20\r" }, { h.q.started[1].pjlink })
			assert.equal(2, #h.q.started)
			assert.is_false(h.lane:busy())
			assert.same({ { false, 4000 } }, h.mutes)
		end)

		it("carries set_at only when its own sequence wrote: a refused or unsent mute names no time", function()
			local h = harness()
			h.vo:mute("On")
			h.serve(ok)
			h.serve(stores("21"))
			assert.equal(EPOCH0 + 1000, h.records[1].detail.set_at)
			-- the same state asked again, refused before anything was written: the earlier write is not this one's
			h.q.refuse = function(job)
				if job.changes_state then return "identity held", "identity_held" end
			end
			h.vo:mute("On")
			assert.same({ "refused", "identity_held" }, { h.records[2].result, h.records[2].reason })
			assert.is_nil(h.records[2].detail.set_at)
			-- failed with nothing written
			h.q.refuse = nil
			h.vo:mute("On")
			h.serve(not_written("pjlink_held"))
			assert.same({ "failed", "pjlink_held" }, { h.records[3].result, h.records[3].reason })
			assert.is_nil(h.records[3].detail.set_at)
			-- written, and the read-back could not be made: the write was this sequence's, so it keeps its time
			h.vo:mute("On")
			h.serve(ok)
			h.serve(not_written("pjlink_held"))
			assert.same({ "accepted", "pjlink_held" }, { h.records[4].result, h.records[4].reason })
			assert.is_number(h.records[4].detail.set_at)
		end)

		it("ends a retired mute accepted when its set was written, and then runs the later one", function()
			local h = harness()
			h.vo:mute("On")
			h.serve(ok)                           -- written; its read-back waits in the queue
			h.vo:mute("Off")
			assert.same({}, h.records)
			h.serve(stores("21"))                 -- the retired mute reads back
			assert.same({ "On", "accepted" }, { h.records[1].what, h.records[1].result })
			assert.same({}, h.mutes)              -- retired: no notification for a state that was replaced
			h.serve(ok)
			h.serve(stores("20"))
			assert.same({ "Off", "accepted" }, { h.records[2].what, h.records[2].result })
			assert.same({ { false, 4000 } }, h.mutes)
		end)

		it("reads like the blank: the same fake, no lane, runs at once", function()
			local h = harness({ lane = false })
			h.vo:mute("On")
			h.serve(ok)
			h.serve(stores("21"))
			assert.same({ "accepted", "On" }, { one(h).result, one(h).detail.stored })
			assert.same({ { true, 4000 } }, h.mutes)
		end)

		it("stops: nothing of a stopped object is reported, the lane goes back, a waiting mute never starts",
		function()
			local h = harness()
			h.vo:mute("On")
			local set = h.q:start()
			h.vo:stop()
			h.q:finish(ok(set))
			assert.same({}, h.records)
			assert.is_true(h.q:idle())
			assert.is_false(h.lane:busy())
			assert.same({ nil, "stopped" }, { h.vo:mute("On") })
			assert.same({ nil, "stopped" }, { h.vo:step("up") })
			assert.same({ nil, "stopped" }, { h.vo:hold("up") })
			-- waiting for the lane
			h = harness()
			local held
			h.lane:acquire("blank", function(release) held = release end)
			h.vo:mute("On")
			h.vo:stop()
			held()
			assert.same({}, h.q.submitted)
			assert.is_false(h.lane:busy())
		end)

		it("fails 'stopped' when the lane itself has been stopped", function()
			local h = harness()
			h.lane:stop()
			h.vo:mute("On")
			assert.same({ "mute", "On", "failed", "stopped" }, { one(h).cmd, one(h).what, one(h).result, one(h).reason })
			assert.same({}, h.q.submitted)
		end)
	end)

	describe("the mute, toggle", function()
		it("is the 4660 key once, accepted and not confirmed, with no notification", function()
			local h = harness()
			assert.is_true(h.vo:mute("Toggle", "proxy", 4000))
			local job = h.q:start()
			assert.same({ "mute_key", "toggle", "user", true, "mute_key" },
				{ job.op, job.kind, job.prio, job.changes_state, job.k01 })
			assert.is_nil(job.pjlink)
			assert.is_nil(job.key)
			assert.equal("k01sU009\r", k01.frame(job.k01))
			h.q:finish(ack(job))
			local rec = one(h)
			assert.same({ "mute", "Toggle", "accepted", nil }, { rec.cmd, rec.what, rec.result, rec.reason })
			assert.same({}, rec.detail.stored and { rec.detail.stored } or {})
			assert.same({}, h.mutes)
			assert.is_false(h.lane:busy())
		end)

		it("is never repeated: a lost reply is failed 'no_reply', one write", function()
			local h = harness()
			h.vo:mute("Toggle")
			h.serve(lost)
			assert.same({ "failed", "no_reply" }, { one(h).result, one(h).reason })
			h.c4.advance(60000)
			assert.equal(1, #h.q.submitted)
			assert.same({}, h.mutes)
		end)

		it("fails 'unsupported' on a k01n and by the queue's key when nothing was written", function()
			local h = harness()
			h.vo:mute("Toggle")
			h.serve(nak)
			assert.same({ "failed", "unsupported" }, { one(h).result, one(h).reason })
			h = harness()
			h.vo:mute("Toggle")
			h.serve(not_written("k01_mute"))
			assert.same({ "failed", "k01_mute" }, { one(h).result, one(h).reason })
			h = harness()
			h.q.refuse = function() return "identity held", "identity_held" end
			assert.same({ nil, "identity_held" }, { h.vo:mute("Toggle") })
			assert.same({ "refused", "identity_held" }, { one(h).result, one(h).reason })
		end)

		it("is never notified, and a toggle inside a discrete mute's window leaves that mute without one",
		function()
			local h = harness()
			h.vo:mute("On")
			h.serve(ok)                           -- the set is written: the state may change under the read-back
			h.vo:mute("Toggle")
			h.serve(stores("21"))                 -- the read-back still equals
			assert.same({ "mute", "On", "accepted" }, { h.records[1].cmd, h.records[1].what, h.records[1].result })
			assert.same({}, h.mutes)
			h.serve(ack)
			assert.same({ "Toggle", "accepted" }, { h.records[2].what, h.records[2].result })
			assert.same({}, h.mutes)
			-- a toggle before the set is written (the mute still waits for the lane) leaves it alone
			h = harness()
			local held
			h.lane:acquire("blank", function(release) held = release end)
			h.vo:mute("On")
			h.vo:mute("Toggle")
			held()
			h.serve(ack)                          -- the key goes first: it is the next job queued
			h.serve(ok)
			h.serve(stores("21"))
			assert.same({ { true, 4000 } }, h.mutes)
		end)

		it("reports nothing of a toggle whose reply comes after stop", function()
			local h = harness()
			h.vo:mute("Toggle")
			local job = h.q:start()
			h.vo:stop()
			h.q:finish(ack(job))
			assert.same({}, h.records)
			assert.same({}, h.mutes)
		end)

		it("takes no lane: the toggle is not an AVMT sequence", function()
			local h = harness()
			local held
			h.lane:acquire("blank", function(release) held = release end)
			h.vo:mute("Toggle")
			assert.equal("mute_key", h.q.waiting[1].op)
			held()
		end)
	end)

	describe("what it never does", function()
		it("sends no level, no tone and no PJLink SVOL: every job is a step, a mute line or the mute key", function()
			local h = harness()
			h.vo:step("up")
			h.serve(ack)
			h.vo:hold("down")
			h.serve(ack)
			h.vo:release()
			h.vo:mute("On")
			h.serve(ok)
			h.serve(stores("21"))
			h.vo:mute("Toggle")
			h.serve(ack)
			local allowed = { vol_step = { k01 = { vol_up = true, vol_down = true } },
				mute_key = { k01 = { mute_key = true } },
				mute_set = { pjlink = { ["%1AVMT 21\r"] = true, ["%1AVMT 20\r"] = true } },
				mute_read = { pjlink = { ["%1AVMT ?\r"] = true } } }
			for _, j in ipairs(h.q.submitted) do
				local rule = assert(allowed[j.op], j.op)
				if rule.k01 then
					assert.is_true(rule.k01[j.k01], tostring(j.k01))
					assert.is_nil(j.pjlink)
				else
					assert.is_true(rule.pjlink[j.pjlink], tostring(j.pjlink))
					assert.is_nil(j.k01)
				end
				assert.is_not_nil(k01.frame(j.k01 or "") or pjlink.allowed(j.pjlink or ""))
			end
			assert.is_nil(volume.set_level)
			assert.is_nil(volume.level)
		end)

		it("logs no secret and nothing it was not told: a failing callback is logged and does not stop it", function()
			local c4 = fake.install_c4()
			local seen = {}
			log.sink = function(line) seen[#seen + 1] = line end
			local records = 0
			local q = new_queue()
			local vo = volume.new({ now = function() return c4:GetTime() end, timer = timer, log = log, config = config,
				queue = q, ready = function() return true end,
				on_outcome = function() records = records + 1 error("boom") end,
				on_mute = function() error("boom2") end })
			vo:step("up")
			q:start()
			q:finish(ack(q.inflight))
			c4.advance(config.VOL_BURST_MS)
			assert.equal(1, records)
			local logged = false
			for _, line in ipairs(seen) do
				if line:find("boom", 1, true) then logged = true end
			end
			assert.is_true(logged)
			vo:mute("On")
			q:start()
			q:finish(ok(q.inflight))
			q:start()
			q:finish(stores("21")(q.inflight))
			assert.is_false(vo:busy())
		end)

		it("needs a queue, a config, a clock and a timer", function()
			assert.has_error(function() volume.new({}) end)
			assert.has_error(function() volume.new({ queue = new_queue(), config = config }) end)
		end)
	end)
end)

-- Against the real queue, transport and tcp_tx, with the Lua fake projector attached to the fake runtime
-- (docs/fake-projector-design.md §7.5). config.lua's routes for the audio ops are the coordinator's; until
-- they are there the spec adds them to its own copy.
local function audio_routes(cfg)
	local routes = copy(cfg.ROUTES)
	routes.mute_set = routes.mute_set or { kind = "absolute", servers = { "pjlink" } }
	routes.mute_read = routes.mute_read or { kind = "query", servers = { "pjlink" } }
	routes.mute_key = routes.mute_key or { kind = "toggle", servers = { "k01" } }
	routes.vol_step = routes.vol_step or { kind = "key", servers = { "k01" } }
	return copy(cfg, { ROUTES = routes })
end

local function stack()
	local fake_projector = require("helpers.fake_projector")
	local tcp_tx = require("common.tcp_tx")
	local transport = require("projector.transport")
	local queue = require("projector.queue")
	local picture = require("projector.picture")
	-- the audio frame declared: the picture's last known state across a 2x code is its rule
	local cfg = copy(audio_routes(config), { AUDIO_FRAME = true })
	local c4 = fake.install_c4()
	local fp = fake_projector.new({ start = "on" })
	fp:attach(fake)
	local h = { c4 = c4, pj = fp, records = {}, mutes = {}, blanks = {} }
	local now = function() return c4:GetTime() end
	local tx = tcp_tx.new({ client = function() return C4:CreateTCPClient() end, timer = timer, now = now,
		log = log, config = cfg })
	local tr = transport.new({ now = now, timer = timer, log = log, config = cfg, tx = tx,
		address = function() return fake_projector.HOST end, password = function() return "" end,
		md5 = function(t) return fake_projector.md5_hex(t) end })
	local p, vo
	local q = queue.new({ now = now, timer = timer, log = log, config = cfg, transport = tr,
		identity = { held = function() return false end },
		on_result = function(_, result) if p then p:note(result) end end })
	local lane = avmt.new({ now = now, timer = timer, log = log, config = cfg })
	local base = { now = now, timer = timer, log = log, config = cfg, queue = q, avmt = lane,
		epoch = function() return EPOCH0 end,
		on_outcome = function(rec) h.records[#h.records + 1] = rec end }
	p = picture.new(setmetatable({ on_blank = function(b, how) h.blanks[#h.blanks + 1] = { b, how } end },
		{ __index = base }))
	vo = volume.new(setmetatable({ ready = function() return true end,
		on_mute = function(m, o) h.mutes[#h.mutes + 1] = { m, o } end }, { __index = base }))
	h.p, h.vo, h.lane = p, vo, lane
	return h
end

describe("projector.volume against the Lua fake projector", function()
	before_each(quiet)

	it("config.lua carries the routes the audio ops need", function()
		if config.ROUTES.vol_step == nil then return pending("config.lua's audio routes are the coordinator's (§4.5)") end
		assert.same({ kind = "key", servers = { "k01" } },
			{ kind = config.ROUTES.vol_step.kind, servers = config.ROUTES.vol_step.servers })
		assert.same({ kind = "toggle", servers = { "k01" } },
			{ kind = config.ROUTES.mute_key.kind, servers = config.ROUTES.mute_key.servers })
		assert.same({ kind = "absolute", servers = { "pjlink" } },
			{ kind = config.ROUTES.mute_set.kind, servers = config.ROUTES.mute_set.servers })
		assert.same({ kind = "query", servers = { "pjlink" } },
			{ kind = config.ROUTES.mute_read.kind, servers = config.ROUTES.mute_read.servers })
	end)

	it("moves the volume by one index a step, once each, and writes one record for a run", function()
		local h = stack()
		local before = h.pj:get("volume")
		for _ = 1, 3 do
			h.vo:step("up")
			h.c4.advance(200)
		end
		h.vo:step("down")
		h.c4.advance(config.VOL_BURST_MS + 1000)
		assert.equal(3, h.pj:count({ action = "key:vol_up" }))
		assert.equal(1, h.pj:count({ action = "key:vol_down" }))
		assert.equal(before + 2, h.pj:get("volume"))
		assert.equal(2, #h.records)
		assert.same({ "up", "accepted", 3 }, { h.records[1].what, h.records[1].result, h.records[1].detail.steps })
		assert.same({ "down", "accepted", 1 }, { h.records[2].what, h.records[2].result, h.records[2].detail.steps })
	end)

	it("ends a held ramp at its step cap with each press written once", function()
		local h = stack()
		h.vo:hold("up")
		h.c4.advance(10000)
		assert.equal(config.VOL_HOLD_MAX_STEPS, h.pj:count({ action = "key:vol_up" }))
		assert.equal(1, #h.records)
		assert.same({ "accepted", "cap", true }, { h.records[1].result, h.records[1].detail.ended, h.records[1].detail.ramp })
	end)

	it("mutes with AVMT 21, reads it back, and notifies; unmutes with AVMT 20", function()
		local h = stack()
		h.vo:mute("On", "proxy", 4000)
		h.c4.advance(10000)
		assert.equal(1, h.pj:count({ kind = "rx", cmd = "AVMT 21" }))
		assert.equal(1, h.pj:count({ action = "mute:on" }))
		assert.is_true(h.pj:get("muted"))
		assert.equal("21", h.pj:get("avmt_stored"))
		assert.same({ "mute", "On", "accepted", "On" }, { h.records[1].cmd, h.records[1].what, h.records[1].result,
			h.records[1].detail.stored })
		assert.same({ { true, 4000 } }, h.mutes)
		h.vo:mute("Off")
		h.c4.advance(10000)
		assert.equal(1, h.pj:count({ kind = "rx", cmd = "AVMT 20" }))
		assert.is_false(h.pj:get("muted"))
		assert.same({ { true, 4000 }, { false, 4000 } }, h.mutes)
	end)

	it("sends the toggle key once and never notifies", function()
		local h = stack()
		h.vo:mute("Toggle")
		h.c4.advance(10000)
		assert.equal(1, h.pj:count({ action = "key:mute" }))
		assert.is_true(h.pj:get("muted"))
		assert.same({ "mute", "Toggle", "accepted" }, { h.records[1].cmd, h.records[1].what, h.records[1].result })
		assert.same({}, h.mutes)
	end)

	it("keeps a blank and a mute apart on the one stored value: both land, in arrival order", function()
		local h = stack()
		h.p:blank("On")
		h.vo:mute("On")
		h.c4.advance(20000)
		local order = {}
		for _, e in ipairs(h.pj:log({ kind = "rx", server = "pjlink" })) do
			local line = (e.bytes or ""):gsub("\\r", "")
			if line:find("AVMT [12]") then order[#order + 1] = line end
		end
		assert.same({ "%1AVMT 11", "%1AVMT 21" }, order)
		assert.equal("21", h.pj:get("avmt_stored"))
		local by = {}
		for _, r in ipairs(h.records) do by[r.cmd] = r end
		assert.same({ "landed", "On" }, { by.blank.result, by.blank.what })
		assert.same({ "accepted", "On" }, { by.mute.result, by.mute.detail.stored })
		-- the laser is still blank-last-known after the mute's 21
		local st = h.p:state()
		assert.same({ true, "set", true }, { st.blanked, st.how, st.last_known })
	end)
end)
