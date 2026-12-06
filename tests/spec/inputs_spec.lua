-- projector/inputs.lua and inputs_seq.lua: the input table of docs/v1-design.md §3.4 and the
-- input sequence of §4.10 (§5.2, §5.7; decisions V11, V23, V42, V43), with the power-on profile of
-- docs/power-timing-design.md (PT6, PT7, §7, §10.3). The sequence runs against a queue double built from
-- §4.7's interface (jobs wait until the spec starts and answers one), the real PJLink codec and the real
-- texts; the last block runs it on the real queue, transport and tcp_tx against the Lua fake projector
-- (tests/helpers/fake_projector.lua) and counts the lines the fake received.
--
--   the first block: the table, V11's profile (a lone SET_INPUT) and the shared machinery;
--   the second: the power-on profile, phase by phase (fresh read, pre-set wait, recheck, sets and gap,
--               window and tries, hold read), the replacement and the joins (every field of the longer
--               profile), the timers and the deadlines, the jobs of a retired sequence still queued, and
--               a queue double that expires a job not started by its deadline (q.enforce), on which the
--               last set the window lets out is read back whatever its exchange takes;
--   the last: both profiles on the real stack.

local fake = require("helpers.fake_c4")
local log = require("common.log")
local shipped = require("projector.config")
-- The mechanics of the power-on profile are pinned with a pre-set margin of 1 s, the contract's first value; the
-- settling PR (2026-12-03) measured it at 0 (every earliest set landed on the first try) and config.lua ships that:
-- the last case of the second block pins the shipped value on its own.
local config = {}
for k, v in pairs(shipped) do config[k] = v end
config.INPUT_AFTER_READY_MS = 1000
local pjlink = require("projector.pjlink")
local texts = require("projector.texts")
local inputs = require("projector.inputs")

local EPOCH0 = 1796000000
local HOLDER_WHY = "another system holds PJLink (no greeting); resting 30 s"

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

-- The queue of §4.7 as a double: one job in flight, priorities, coalescing by
-- key (the replaced job's done gets "superseded"), one key in flight, cancel
-- by key or id (done gets "cancelled"); beside every why a key of
-- queue.REASONS, as the real queue gives it (info.reason, result.reason,
-- submit's third value). The spec starts the next job with q:start() and
-- answers it with q:finish(result, info); every result goes to on_result
-- first, then to the job's done, as the driver wires it. With q.enforce set,
-- a job whose deadline has come before it starts ends "expired" (queue.lua
-- _expire and _pump: `now >= deadline`), so q:start() returns nil when only
-- expired jobs were waiting; the spec lists them in q.expired.
local PRIO = { user = 1, seq = 2, poll = 3 }

local function new_queue(on_result)
	local q = { waiting = {}, inflight = nil, submitted = {}, started = {}, expired = {}, next_id = 0, refuse = nil,
		clock = nil, enforce = false }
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
		job.submitted_at = self.clock and self.clock() or nil
		self.submitted[#self.submitted + 1] = job
		self.waiting[#self.waiting + 1] = job
		return job.id
	end
	function q:expire_due()
		local again = self.enforce
		while again do
			again = false
			local t = self.clock()
			for i, j in ipairs(self.waiting) do
				if j.deadline and t >= j.deadline then
					table.remove(self.waiting, i)
					self.expired[#self.expired + 1] = j
					j.done({ op = j.op, outcome = "expired", written = false, reason = "expired" },
						{ attempts = 0, why = "not started before its deadline", reason = "expired" })
					again = true
					break
				end
			end
		end
	end
	function q:start()
		assert(not self.inflight, "a job is in flight")
		self:expire_due()
		local best
		for i, j in ipairs(self.waiting) do
			if not best or PRIO[j.prio] < PRIO[self.waiting[best].prio] then best = i end
		end
		if not best and self.enforce then return nil end
		assert(best, "nothing queued")
		self.inflight = table.remove(self.waiting, best)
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
	function q:idle()
		self:expire_due()
		return self.inflight == nil and #self.waiting == 0
	end
	function q:stop() end
	return q
end

-- Results as the transport and the queue hand them over (§4.1).
local function pj(job, raw)
	return { server = "pjlink", op = job.op, outcome = "replied", written = true, reply = assert(pjlink.reply(raw)) }
end
local function shows(code)
	return function(job) return pj(job, "%1INPT=" .. code .. "\r") end
end
local function ok(job) return pj(job, "%1INPT=OK\r") end

local function harness(cfg, extra)
	local c4 = fake.install_c4()
	local h = { c4 = c4, records = {}, seen = {}, dones = {}, t0 = c4.now_ms }
	local s
	h.q = new_queue(function(_, result) s:note(result) end)
	h.q.clock = function() return c4.now_ms end
	local ctx = {
		now = function() return c4:GetTime() end,
		epoch = function() return EPOCH0 + math.floor(c4.now_ms / 1000) end,
		timer = timer, log = log, config = cfg or config, queue = h.q,
		on_input = function(seen, outside, why) h.seen[#h.seen + 1] = { seen = seen, outside = outside, why = why } end,
		on_outcome = function(rec) h.records[#h.records + 1] = rec end,
	}
	for k, v in pairs(extra or {}) do ctx[k] = v end
	s = inputs.new(ctx)
	h.s = s
	function h.done(name)
		return function(result, detail) h.dones[#h.dones + 1] = { name = name, result = result, detail = detail } end
	end
	-- Start the next job, answer it with answer(job) -> result[, info].
	function h.serve(answer)
		local job = h.q:start()
		if not job then return nil end   -- only with q.enforce: what was waiting had expired
		h.q:finish(answer(job))
		return job
	end
	function h.settle() c4.advance(config.INPUT_SETTLE_MS) end
	function h.sets()
		local out = {}
		for _, j in ipairs(h.q.submitted) do
			if j.op == "input_set" then out[#out + 1] = j end
		end
		return out
	end
	function h.reads()
		local out = {}
		for _, j in ipairs(h.q.submitted) do
			if j.op == "input_read" then out[#out + 1] = j end
		end
		return out
	end
	return h
end

describe("projector.inputs", function()
	before_each(quiet)

	it("holds §3.4's four inputs, found by video or audio id (or an HDMI input's old audio id) and by the code"
		.. " INPT ? answers", function()
		assert.equal(4, #inputs.TABLE)
		-- { video, audio or alias, name, code, frame }: an HDMI input has no audio input of its own since beta 5,
		-- only its old audio id as an alias (#68); AV In keeps its audio input 3003.
		local want = {
			{ 1000, 3000, "HDMI 1", "31", "input_hdmi1" }, { 1001, 3001, "HDMI 2", "32", "input_hdmi2" },
			{ 1002, 3002, "HDMI 3", "33", "input_hdmi3" }, { 1003, 3003, "AV In", "34", "input_av" },
		}
		for i, w in ipairs(want) do
			local row = inputs.TABLE[i]
			assert.same(w, { row.video, row.audio or row.alias, row.name, row.pj, row.k01 })
			if row.name == "AV In" then
				assert.same({ 3003, nil }, { row.audio, row.alias })
			else
				assert.same({ nil, w[2] }, { row.audio, row.alias }, row.name .. ": an alias, no audio input")
			end
			assert.equal(w[3], row.var)
			assert.equal(row, inputs.by_binding(w[1]))
			assert.equal(row, inputs.by_binding(w[2]))
			assert.equal(row, inputs.by_binding(tostring(w[1])))
			assert.equal(row, inputs.by_code(w[4]))
		end
		assert.equal("other", inputs.by_code("0"))
		assert.equal("android", inputs.by_code("ERR3"))
		assert.is_nil(inputs.by_code("35"))
		assert.is_nil(inputs.by_code("OK"))
		assert.is_nil(inputs.by_binding(1004))
		assert.is_nil(inputs.by_binding(4000))
		assert.is_nil(inputs.by_binding("HDMI 1"))
	end)

	it("requests only the four codes of §3.4: an unknown id is refused and nothing is sent", function()
		for _, row in ipairs(inputs.TABLE) do
			local h = harness()
			assert.equal(row, h.s:want(row.audio or row.alias))
			h.s:apply("proxy", h.done("a"))
			local set = h.q:start()
			assert.equal("input_set", set.op)
			assert.equal("absolute", set.kind)
			assert.equal("input", set.key)
			assert.is_true(set.changes_state)
			assert.equal("%1INPT " .. row.pj .. "\r", set.pjlink)
			assert.equal(row.k01, set.k01)
		end
		local h = harness()
		local row, why = h.s:want(1005)
		assert.is_nil(row)
		assert.equal("no input 1005 on this projector", why)
		assert.is_nil(h.s:wanted())
		h.s:apply("proxy", h.done("a"))
		assert.same({}, h.q.submitted)
		assert.same({}, h.records)
		-- every line any sequence below builds is one of these (V23)
		local allowed = { ["%1INPT 31\r"] = true, ["%1INPT 32\r"] = true, ["%1INPT 33\r"] = true,
			["%1INPT 34\r"] = true, ["%1INPT ?\r"] = true }
		h.s:want(1002)
		h.s:apply("proxy", h.done("b"))
		for _ = 1, config.INPUT_TRIES do
			h.serve(ok)
			h.settle()
			h.serve(shows("ERR3"))
		end
		assert.equal(config.INPUT_TRIES, #h.sets())
		for _, job in ipairs(h.q.submitted) do assert.is_true(allowed[job.pjlink], tostring(job.pjlink)) end
	end)

	it("never trusts an OK: the input lands only on a read-back, INPUT_SETTLE_MS after the set's reply", function()
		local h = harness()
		h.s:want(1001)
		h.s:apply("proxy", h.done("a"))
		h.serve(ok)
		assert.same({}, h.records)
		assert.same({}, h.dones)
		assert.is_true(h.q:idle())
		h.c4.advance(config.INPUT_SETTLE_MS - 1)
		assert.is_true(h.q:idle())
		h.c4.advance(1)
		local read = h.q:start()
		assert.equal("input_read", read.op)
		assert.equal("query", read.kind)
		assert.is_false(read.changes_state)
		assert.equal("%1INPT ?\r", read.pjlink)
		h.q:finish(shows("32")(read))
		assert.equal(1, #h.dones)
		assert.equal("landed", h.dones[1].result)
		assert.equal("HDMI 2", h.dones[1].detail.input)
		assert.equal(1, h.dones[1].detail.tries)
		local rec = h.records[1]
		assert.same({ "input", "HDMI 2", "landed", "proxy" }, { rec.cmd, rec.what, rec.result, rec.from })
		assert.equal(config.INPUT_SETTLE_MS, rec.ms)
		assert.equal(EPOCH0 + 1000 + math.floor(config.INPUT_SETTLE_MS / 1000), rec.at)
		assert.equal("HDMI 2: landed in 2 s", texts.last_action({ cmd = rec.cmd, what = rec.what, result = rec.result,
			reason = rec.reason, detail = rec.detail, ms = rec.ms }))
		assert.equal(inputs.TABLE[2], h.s:current())
		assert.is_nil(h.s:wanted())
	end)

	it("takes an ERR3 read as an Android screen in front, never an error: the set goes again", function()
		local h = harness()
		h.s:want(1000)
		h.s:apply("proxy", h.done("a"))
		h.serve(ok)
		h.settle()
		h.serve(shows("ERR3"))
		assert.equal("android", h.s:current())
		assert.same({ seen = "android", outside = false, why = "sequence" }, h.seen[1])
		assert.same({}, h.records)
		assert.same({}, h.dones)
		assert.equal(2, #h.sets())
		h.serve(ok)
		h.settle()
		h.serve(shows("31"))
		assert.equal("landed", h.dones[1].result)
		assert.equal(2, h.dones[1].detail.tries)
		-- a poll that answers ERR3 only says what is in front
		h.q:submit({ op = "input_read", kind = "query", prio = "poll", pjlink = pjlink.line("INPT_Q"),
			done = function() end })
		h.serve(shows("ERR3"))
		assert.equal("android", h.s:current())
		assert.equal(1, #h.records)
		assert.is_true(h.q:idle())
	end)

	it("sends a set again only when the read-back disagrees, at most INPUT_TRIES within INPUT_WINDOW_MS", function()
		-- a lost reply is not a reason to send again: the read decides
		local h = harness()
		h.s:want(1001)
		h.s:apply("proxy", h.done("a"))
		h.serve(function(job) return { server = "pjlink", op = job.op, outcome = "reply_timeout", written = true } end)
		h.settle()
		h.serve(shows("32"))
		assert.equal(1, #h.sets())
		assert.equal("landed", h.dones[1].result)

		-- disagreeing reads: INPUT_TRIES sets, then failed with what was seen
		h = harness()
		h.s:want(1001)
		h.s:apply("proxy", h.done("a"))
		for _ = 1, config.INPUT_TRIES do
			h.serve(ok)
			h.settle()
			h.serve(shows("31"))
		end
		assert.is_true(h.q:idle())
		assert.equal(config.INPUT_TRIES, #h.sets())
		assert.equal("failed", h.dones[1].result)
		local rec = h.records[1]
		assert.equal("input_not_confirmed", rec.reason)
		assert.equal(config.INPUT_TRIES, rec.detail.tries)
		assert.equal("HDMI 1", rec.detail.seen)

		-- the window closes first: no set starts after INPUT_WINDOW_MS
		h = harness(copy(config, { INPUT_WINDOW_MS = config.INPUT_SETTLE_MS + 1000 }))
		h.s:want(1001)
		h.s:apply("proxy", h.done("a"))
		h.serve(ok)
		h.settle()
		h.serve(shows("ERR3"))
		h.serve(ok)
		h.settle()
		h.serve(shows("ERR3"))
		assert.equal(2, #h.sets())
		assert.equal("failed", h.dones[1].result)
		assert.equal("android", h.dones[1].detail.seen)
		-- a set must start inside the window; a read-back is due INPUT_SETTLE_MS after its set and has at
		-- least that long to start, so the last set's is read, not expired (finding 1 of the second review)
		for _, job in ipairs(h.q.submitted) do
			if job.op == "input_set" then
				assert.equal(h.t0 + config.INPUT_SETTLE_MS + 1000, job.deadline)
			else
				assert.equal(job.submitted_at + config.INPUT_SETTLE_MS, job.deadline)
			end
		end
	end)

	it("reads back the last set that fits the window, on a queue that expires a job past its deadline", function()
		-- V11: window SETTLE + 1000; the second set goes at SETTLE (inside), its read-back is due at 2 * SETTLE
		-- (past the window's end)
		local h = harness(copy(config, { INPUT_WINDOW_MS = config.INPUT_SETTLE_MS + 1000 }))
		h.q.enforce = true
		h.s:want(1001)
		h.s:apply("proxy", h.done("a"))
		h.serve(ok)
		h.settle()
		h.serve(shows("ERR3"))
		h.serve(ok)
		h.settle()
		h.serve(shows("ERR3"))
		assert.same({}, h.q.expired)
		assert.equal("failed", h.dones[1].result)
		assert.same({ "input_not_confirmed", "android", 2 },
			{ h.records[1].reason, h.records[1].detail.seen, h.records[1].detail.sets })

		-- the same set that lands is seen to land
		h = harness(copy(config, { INPUT_WINDOW_MS = config.INPUT_SETTLE_MS + 1000 }))
		h.q.enforce = true
		h.s:want(1001)
		h.s:apply("proxy", h.done("a"))
		h.serve(ok)
		h.settle()
		h.serve(shows("ERR3"))
		h.serve(ok)
		h.settle()
		h.serve(shows("32"))
		assert.equal("landed", h.dones[1].result)
		assert.equal(2, h.dones[1].detail.tries)
	end)

	it("lets a later input supersede one not yet written: only the later one reaches the projector", function()
		local h = harness()
		h.s:want(1000)
		h.s:apply("proxy", h.done("first"))
		h.s:want(1001)
		h.s:apply("proxy", h.done("second"))
		assert.equal(1, #h.records)
		assert.same({ "HDMI 1", "superseded" }, { h.records[1].what, h.records[1].result })
		assert.equal(1, #h.q.waiting)
		h.serve(ok)
		h.settle()
		h.serve(shows("32"))
		for _, job in ipairs(h.q.started) do assert.is_not_equal("%1INPT 31\r", job.pjlink) end
		assert.same({ "HDMI 2", "landed" }, { h.records[2].what, h.records[2].result })
		assert.equal(2, #h.dones)
		assert.same({ "first", "superseded" }, { h.dones[1].name, h.dones[1].result })
		assert.same({ "second", "landed" }, { h.dones[2].name, h.dones[2].result })

		-- one already written ends accepted (the projector took it), not superseded
		h = harness()
		h.s:want(1000)
		h.s:apply("proxy", h.done("first"))
		h.serve(ok)
		h.s:want(1001)
		h.s:apply("proxy", h.done("second"))
		assert.same({ "HDMI 1", "accepted", "superseded" },
			{ h.records[1].what, h.records[1].result, h.records[1].reason })
		h.c4.advance(config.INPUT_SETTLE_MS * 2)
		local set = h.q:start()
		assert.equal("%1INPT 32\r", set.pjlink)
	end)

	it("ends accepted, not confirmed, when the input went through 4660 and PJLink cannot be read", function()
		local h = harness()
		h.s:want(1000)
		h.s:apply("proxy", h.done("a"))
		-- the queue found PJLink held and wrote the input on 4660 (§4.7's fallback)
		h.serve(function(job)
			return { server = "k01", op = job.op, outcome = "replied", written = true, reply = { ack = true } },
				{ attempts = 2, server = "k01" }
		end)
		h.settle()
		h.serve(function(job)
			return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
				{ attempts = 0, why = HOLDER_WHY, reason = "pjlink_held" }
		end)
		assert.equal("accepted", h.dones[1].result)
		local rec = h.records[1]
		assert.same({ "accepted", "pjlink_held", "k01" }, { rec.result, rec.reason, rec.detail.server })
		assert.is_true(rec.detail.not_confirmed)
		assert.equal("HDMI 1 sent: PJLink in use",
			texts.last_action({ cmd = "input", what = rec.what, result = rec.result, reason = rec.reason,
				detail = rec.detail }))
		assert.is_nil(h.s:current())
		assert.equal(1, #h.sets())

		-- a read that ends busy (the 3 s greeting timeout) says the same
		h = harness()
		h.s:want(1000)
		h.s:apply("proxy", h.done("a"))
		h.serve(ok)
		h.settle()
		h.serve(function(job)
			return { server = "pjlink", op = job.op, outcome = "busy", written = false, reason = "pjlink_held" },
				{ attempts = 1, why = "no greeting: another system holds PJLink", reason = "pjlink_held" }
		end)
		assert.same({ "accepted", "pjlink_held" }, { h.records[1].result, h.records[1].reason })
	end)

	it("reads the queue's reason key, never its words: a reworded why gives the same outcome and key", function()
		local function run(read_info, set_info)
			local h = harness()
			h.s:want(1000)
			h.s:apply("proxy", h.done("a"))
			if set_info then
				h.serve(function(job) return { op = job.op, outcome = "unusable", written = false }, set_info end)
				return h.records[1]
			end
			h.serve(ok)
			h.settle()
			h.serve(function(job) return { op = job.op, outcome = "unusable", written = false }, read_info end)
			return h.records[1]
		end
		local a = run({ why = HOLDER_WHY, reason = "pjlink_held" })
		local b = run({ why = "PJLink: some other client has the port", reason = "pjlink_held" })
		assert.same({ "accepted", "pjlink_held" }, { a.result, a.reason })
		assert.same({ a.result, a.reason }, { b.result, b.reason })
		assert.equal(texts.last_action(a), texts.last_action(b))
		-- the old words with another key follow the key, not the words
		local c = run({ why = HOLDER_WHY, reason = "pjlink_off" })
		assert.same({ "accepted", "pjlink_off" }, { c.result, c.reason })
		-- a key outside queue.REASONS, or none, falls back to a generic key, never "error"
		assert.same({ "accepted", "not_read" }, { run({ why = HOLDER_WHY, reason = "made_up" }).result,
			run({ why = HOLDER_WHY, reason = "made_up" }).reason })
		assert.equal("not_read", run({ why = HOLDER_WHY }).reason)
		local d = run(nil, { why = "no route at all", reason = "made_up" })
		assert.same({ "failed", "not_sent" }, { d.result, d.reason })
		assert.equal("no route at all", d.detail.why)
		-- submit's third value is the key when the queue refuses at once
		local h = harness()
		h.q.refuse = function() return "the queue is stopped, in other words", "stopped" end
		h.s:want(1000)
		h.s:apply("proxy", h.done("a"))
		assert.same({ "failed", "stopped" }, { h.records[1].result, h.records[1].reason })
	end)

	it("never selects an input because a read saw another one", function()
		local h = harness()
		h.q:submit({ op = "input_read", kind = "query", prio = "poll", pjlink = pjlink.line("INPT_Q"),
			done = function() end })
		h.serve(shows("33"))
		assert.equal(inputs.TABLE[3], h.s:current())
		assert.same({ seen = inputs.TABLE[3], outside = true, why = "read" }, h.seen[1])
		h.q:submit({ op = "input_read", kind = "query", prio = "poll", pjlink = pjlink.line("INPT_Q"),
			done = function() end })
		h.serve(shows("0"))
		assert.equal("other", h.s:current())
		assert.is_true(h.q:idle())
		assert.same({}, h.records)
		assert.equal(2, #h.seen)
		-- the same reading twice is one change
		local result = shows("0")({ op = "input_read" })
		h.s:note(result)
		h.s:note(result)
		assert.equal(2, #h.seen)
	end)

	it("lets the power-on's input step record nothing and a newer want carry its caller along", function()
		local h = harness()
		h.s:want(1000)
		h.s:apply("power", h.done("power"))
		h.serve(shows("ERR3"))                       -- the step's fresh read
		h.c4.advance(config.INPUT_AFTER_READY_MS)    -- the margin is over: the recheck
		h.serve(shows("ERR3"))
		local set = h.q:start()
		assert.equal("seq", set.prio)
		h.q:finish(ok(set))
		h.s:want(1001)                            -- a SET_INPUT while the input step runs
		h.s:apply("proxy", h.done("proxy"))
		h.c4.advance(config.INPUT_SETTLE_MS * 2)  -- the first set's settle timer is gone
		-- the replacement runs the power-on profile too: a fresh read, no margin left, then the set
		local fresh = h.q:start()
		assert.equal("input_read", fresh.op)
		h.q:finish(shows("ERR3")(fresh))
		local second = h.q:start()
		assert.equal("%1INPT 32\r", second.pjlink)
		h.q:finish(ok(second))
		h.settle()
		h.serve(shows("32"))
		h.c4.advance(config.INPUT_HOLD_MS)        -- the landing that followed a set is watched once
		h.serve(shows("32"))
		-- the power sequence gets the input that was confirmed; the proxy its own record
		assert.same({ "power", "landed", "HDMI 2" }, { h.dones[1].name, h.dones[1].result, h.dones[1].detail.input })
		assert.same({ "proxy", "landed" }, { h.dones[2].name, h.dones[2].result })
		assert.equal(1, #h.records)
		assert.same({ "HDMI 2", "landed", "proxy" }, { h.records[1].what, h.records[1].result, h.records[1].from })

		-- duplicates fold into one sequence and one record
		h = harness()
		h.s:want(1002)
		h.s:apply("proxy", h.done("a"))
		h.s:want(1002)
		h.s:apply("proxy", h.done("b"))
		assert.equal(1, #h.q.waiting)
		h.serve(ok)
		h.settle()
		h.serve(shows("33"))
		assert.equal(2, #h.dones)
		assert.equal(1, #h.records)

		-- nothing wanted: the step has nothing to do
		h = harness()
		h.s:apply("power", h.done("power"))
		assert.same({ "landed", "no_input_given" }, { h.dones[1].result, h.dones[1].detail.reason })
		assert.is_true(h.q:idle())
	end)

	it("reads first when the last read already shows the input wanted, and switches only if needed", function()
		local h = harness()
		h.q:submit({ op = "input_read", kind = "query", prio = "poll", pjlink = pjlink.line("INPT_Q"),
			done = function() end })
		h.serve(shows("32"))
		h.s:want(1001)
		h.s:apply("proxy", h.done("a"))
		local read = h.q:start()
		assert.equal("input_read", read.op)
		h.q:finish(shows("32")(read))
		assert.same({ "landed", 0 }, { h.dones[1].result, h.dones[1].detail.tries })
		assert.equal(0, #h.sets())

		-- the receiver's other output took over meanwhile: then the set follows
		h.s:want(1001)
		h.s:apply("proxy", h.done("b"))
		h.serve(shows("ERR3"))
		local set = h.q:start()
		assert.equal("%1INPT 32\r", set.pjlink)
	end)

	it("fails with the cause when nothing was written, and is refused while the identity is held", function()
		local h = harness()
		h.s:want(1000)
		h.s:apply("proxy", h.done("a"))
		h.serve(function(job)
			return { op = job.op, outcome = "unusable", written = false, reason = "address_unset" },
				{ attempts = 0, why = "no address", reason = "address_unset" }
		end)
		assert.same({ "failed", "address_unset" }, { h.records[1].result, h.records[1].reason })
		assert.equal(1, #h.sets())

		h = harness()
		h.q.refuse = function(job)
			if job.changes_state then return "identity held", "identity_held" end
		end
		h.s:want(1000)
		h.s:apply("proxy", h.done("a"))
		assert.same({ "refused", "identity_held" }, { h.records[1].result, h.records[1].reason })
		assert.equal("refused", h.dones[1].result)
	end)

	it("cancels a sequence: its set not yet started never reaches the projector", function()
		local h = harness()
		h.s:want(1000)
		h.s:apply("proxy", h.done("a"))
		h.s:cancel("cancelled_by_off")
		assert.is_true(h.q:idle())
		assert.same({}, h.q.started)
		assert.same({ "superseded" }, { h.records[1].result })
		assert.same({ "failed", "cancelled" }, { h.dones[1].result, h.dones[1].detail.reason })
		assert.is_nil(h.s:wanted())
	end)

	it("stops: no timer or reply of a stopped object acts", function()
		local h = harness()
		h.s:want(1000)
		h.s:apply("proxy", h.done("a"))
		h.serve(ok)
		h.s:stop()
		h.settle()
		assert.is_true(h.q:idle())
		assert.same({}, h.records)
		assert.same({}, h.dones)
		assert.same({}, h.c4.active_timers())
	end)
end)

-- The input step of a power-on: the profile of power-timing PT6, PT7 and §7 (v1 V42, V43).
local PRE = config.INPUT_AFTER_READY_MS
local SETTLE = config.INPUT_SETTLE_MS
local GAP = config.INPUT_RETRY_GAP_MS
local HOLD = config.INPUT_HOLD_MS
local WINDOW = config.INPUT_WINDOW_ON_MS

local function unusable(job)
	return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
		{ attempts = 0, why = HOLDER_WHY, reason = "pjlink_held" }
end

local function begin_power(h, binding, opts, from)
	h.s:want(binding or 1001)
	h.s:apply(from or "power", h.done("power"), opts)
end

-- Start the next job and check which op it is.
local function next_op(h, op)
	local job = h.q:start()
	assert(job, "nothing was started")
	assert.equal(op, job.op)
	return job
end

-- The fresh read and the recheck, both showing `code`, with the margin (`pre` ms) between them;
-- returns the first set, started.
local function to_first_set(h, code, pre)
	h.serve(shows(code))
	h.c4.advance(pre or PRE)
	h.serve(shows(code))
	return next_op(h, "input_set")
end

-- The first set, its receipt and a read-back showing `code` (the input wanted is HDMI 2, code 32).
local function land_after_set(h, code)
	local set = to_first_set(h, "31")
	h.q:finish(ok(set))
	h.settle()
	h.serve(shows(code or "32"))
end

-- On a queue that enforces deadlines (h.q.enforce = true): answer what the queue starts until the
-- sequence ends. A set gets its receipt `latency` ms after it started (the sequence stamps it then),
-- every read shows `code` (default ERR3, a disagreement); while nothing waits, time moves to the next
-- timer.
local function drive(h, latency, code)
	for _ = 1, 2000 do
		if #h.dones > 0 then return end
		local job = h.q:start()
		if not job then
			h.c4.advance(assert(h.c4.next_due_in(), "nothing is due and nothing waits"))
		elseif job.op == "input_set" then
			h.c4.advance(latency or 0)
			h.q:finish(ok(job))
		else
			h.q:finish(shows(code or "ERR3")(job))
		end
	end
	error("the sequence did not end")
end

-- The gaps between the submissions of the sets of a harness, in order.
local function gaps(h)
	local out, sets = {}, h.sets()
	for i = 2, #sets do out[#out + 1] = sets[i].submitted_at - sets[i - 1].submitted_at end
	return out
end

local function repeated(n, v)
	local out = {}
	for i = 1, n do out[i] = v end
	return out
end

-- The elements of a list after its first n.
local function after(list, n)
	local out = {}
	for i = n + 1, #list do out[#out + 1] = list[i] end
	return out
end

describe("projector.inputs, the power-on profile", function()
	before_each(quiet)

	it("ships no pre-set margin (INPUT_AFTER_READY_MS 0, measured 2026-12-03): the set follows a disagreeing fresh "
		.. "read at once", function()
		assert.equal(0, shipped.INPUT_AFTER_READY_MS)
		assert.equal(0, inputs.profile(shipped, "power", 0).pre_set_ms)
		local h = harness(shipped)
		begin_power(h, 1001)
		h.serve(shows("ERR3"))                         -- the step's fresh read: an Android screen
		local set = next_op(h, "input_set")            -- no wait, no recheck: the fresh read is the check
		assert.equal("%1INPT 32\r", set.pjlink)
		assert.equal(1, #h.reads())
		h.q:finish(ok(set))
		h.settle()
		h.serve(shows("32"))
		h.c4.advance(shipped.INPUT_HOLD_MS)
		h.serve(shows("32"))
		assert.same({ "power", "landed", 1 }, { h.dones[1].name, h.dones[1].result, h.dones[1].detail.sets })
	end)

	it("builds the two profiles of power-timing §10.3 from the config", function()
		local v11 = { tries = config.INPUT_TRIES, window = config.INPUT_WINDOW_MS, gap = 0, hold = 0, pre_set_ms = 0,
			fresh_first = false }
		assert.same(v11, inputs.profile(config, "proxy", 9000))
		assert.same(v11, inputs.profile(config, "programming"))
		assert.same(v11, inputs.profile(config, nil))
		for _, from in ipairs({ "power", "resume" }) do
			assert.same({ tries = config.INPUT_TRIES_ON, window = WINDOW, gap = GAP, hold = HOLD, pre_set_ms = PRE,
				fresh_first = true }, inputs.profile(config, from, 0))
			assert.equal(PRE + 7000, inputs.profile(config, from, 7000).pre_set_ms)
			-- the dealer's delay: empty, not a number, negative or not finite is none; a decimal floors;
			-- above INPUT_DELAY_MAX_S it clamps
			for _, bad in ipairs({ "", "abc", -5, 0 / 0, false, {} }) do
				assert.equal(PRE, inputs.profile(config, from, bad).pre_set_ms)
			end
			assert.equal(PRE, inputs.profile(config, from, nil).pre_set_ms)
			assert.equal(PRE + 7900, inputs.profile(config, from, 7900.9).pre_set_ms)
			assert.equal(PRE + config.INPUT_DELAY_MAX_S * 1000,
				inputs.profile(config, from, config.INPUT_DELAY_MAX_S * 1000).pre_set_ms)
			assert.equal(PRE + config.INPUT_DELAY_MAX_S * 1000,
				inputs.profile(config, from, config.INPUT_DELAY_MAX_S * 1000 + 1).pre_set_ms)
		end
	end)

	it("begins with one fresh read and lands at once when it shows the input: no set, no wait, no hold", function()
		local h = harness()
		begin_power(h, 1001)
		local fresh = next_op(h, "input_read")
		assert.equal("seq", fresh.prio)
		assert.equal(h.t0, fresh.submitted_at)   -- at once: no wait before the first read
		assert.equal("%1INPT ?\r", fresh.pjlink)
		assert.is_false(fresh.changes_state)
		h.q:finish(shows("32")(fresh))
		assert.equal(1, #h.dones)
		assert.equal("landed", h.dones[1].result)
		local detail = h.dones[1].detail
		assert.same({ true, 0, "HDMI 2" }, { detail.already, detail.sets, detail.input })
		assert.is_nil(detail.landed_ms)
		assert.is_nil(detail.held)
		assert.is_nil(detail.reason)
		assert.equal(0, #h.sets())
		assert.equal(1, #h.reads())
		assert.is_true(h.q:idle())
		assert.same({}, h.c4.active_timers())
		h.c4.advance(WINDOW)                      -- no hold read follows a landing that needed no set
		assert.equal(1, #h.reads())
		assert.same({}, h.records)
		assert.equal(inputs.TABLE[2], h.s:current())
		assert.is_nil(h.s:wanted())
	end)

	it("never trusts the stored input: a fresh read goes first even when the last read showed the input wanted", function()
		local h = harness()
		h.q:submit({ op = "input_read", kind = "query", prio = "poll", pjlink = pjlink.line("INPT_Q"),
			done = function() end })
		h.serve(shows("32"))
		assert.equal(inputs.TABLE[2], h.s:current())
		begin_power(h, 1001)
		-- V11's start would verify and, on a disagreement, set at once; the power-on step waits
		local fresh = next_op(h, "input_read")
		h.q:finish(shows("31")(fresh))         -- last boot's HDMI 2 is gone: the projector shows HDMI 1
		assert.is_true(h.q:idle())              -- no set before the margin
		assert.equal(0, #h.sets())
		h.c4.advance(PRE)
		h.serve(shows("31"))
		assert.equal("%1INPT 32\r", next_op(h, "input_set").pjlink)
	end)

	it("waits the margin from the step's start, rechecks, and sets only after a disagreeing answer", function()
		local h = harness()
		begin_power(h, 1001)
		local fresh = next_op(h, "input_read")
		h.q:finish(shows("31")(fresh))
		assert.is_true(h.q:idle())
		h.c4.advance(PRE - 1)
		assert.is_true(h.q:idle())
		assert.equal(0, #h.sets())
		h.c4.advance(1)
		local recheck = next_op(h, "input_read")
		assert.equal(h.t0 + PRE, recheck.submitted_at)
		assert.equal("seq", recheck.prio)
		h.q:finish(shows("31")(recheck))
		local set = next_op(h, "input_set")
		assert.equal("%1INPT 32\r", set.pjlink)
		assert.equal("seq", set.prio)
		assert.equal(h.t0 + PRE, set.submitted_at)
		assert.same({}, h.dones)
		h.q:finish(ok(set))
		h.settle()
		h.serve(shows("32"))
		assert.equal(3, #h.reads())             -- fresh, recheck, read-back; the hold read comes later
		h.c4.advance(HOLD)
		h.serve(shows("32"))
		assert.equal("landed", h.dones[1].result)
		assert.same({}, h.records)               -- the power sequence reports the whole On
	end)

	it("adds the dealer's Input Delay (s) to the margin: from the caller at receipt, else from ctx.delays", function()
		local h = harness()
		begin_power(h, 1001, { input_ms = 4000 })
		h.serve(shows("ERR3"))
		h.c4.advance(PRE + 4000 - 1)
		assert.is_true(h.q:idle())
		h.c4.advance(1)
		local recheck = next_op(h, "input_read")
		assert.equal(h.t0 + PRE + 4000, recheck.submitted_at)
		h.q:finish(shows("ERR3")(recheck))
		assert.equal(h.t0 + PRE + 4000, next_op(h, "input_set").submitted_at)

		local delays = { input_ms = function() return 3000 end }
		h = harness(nil, { delays = delays })
		begin_power(h, 1001)                     -- the object asks ctx.delays once, at the apply
		h.serve(shows("ERR3"))
		h.c4.advance(PRE + 3000 - 1)
		assert.is_true(h.q:idle())
		h.c4.advance(1)
		assert.equal("input_read", next_op(h, "input_read").op)

		-- what the caller read at receipt wins over ctx.delays, and a lone SET_INPUT has no margin
		h = harness(nil, { delays = delays })
		begin_power(h, 1001, { input_ms = 0 })
		h.serve(shows("ERR3"))
		h.c4.advance(PRE)
		assert.equal("input_read", next_op(h, "input_read").op)
		h = harness(nil, { delays = delays })
		h.s:want(1001)
		h.s:apply("proxy", h.done("a"))
		assert.equal("input_set", next_op(h, "input_set").op)

		-- a delay function that fails is no delay
		h = harness(nil, { delays = { input_ms = function() error("boom") end } })
		begin_power(h, 1001)
		h.serve(shows("ERR3"))
		h.c4.advance(PRE)
		assert.equal("input_read", next_op(h, "input_read").op)
	end)

	it("lands when the recheck shows the input wanted (someone switched it meanwhile): no set, no hold", function()
		local h = harness()
		begin_power(h, 1001)
		h.serve(shows("ERR3"))
		h.c4.advance(PRE)
		h.serve(shows("32"))
		assert.equal(0, #h.sets())
		assert.equal("landed", h.dones[1].result)
		assert.same({ true, 0, "HDMI 2" }, { h.dones[1].detail.already, h.dones[1].detail.sets, h.dones[1].detail.input })
		assert.is_true(h.q:idle())
		assert.same({}, h.c4.active_timers())
		h.c4.advance(WINDOW)
		assert.equal(2, #h.reads())
	end)

	it("sends no recheck when PJLink cannot be read at the fresh read: the set follows the wait, accepted", function()
		local h = harness()
		begin_power(h, 1001)
		h.serve(unusable)
		assert.is_true(h.q:idle())
		h.c4.advance(PRE - 1)
		assert.is_true(h.q:idle())
		h.c4.advance(1)
		local set = next_op(h, "input_set")           -- not a second read
		assert.equal(1, #h.reads())
		assert.equal(h.t0 + PRE, set.submitted_at)
		h.q:finish(ok(set))
		h.settle()
		h.serve(unusable)                            -- no read-back either
		assert.equal("accepted", h.dones[1].result)
		local detail = h.dones[1].detail
		assert.same({ "pjlink_held", true, 1 }, { detail.reason, detail.not_confirmed, detail.sets })
		assert.is_true(h.q:idle())
		assert.same({}, h.c4.active_timers())        -- no hold read after an unconfirmed landing
		h.c4.advance(WINDOW)
		assert.equal(2, #h.reads())

		-- an error answer (not ERR3) is no reading either
		h = harness()
		begin_power(h, 1001)
		h.serve(function(job) return pj(job, "%1INPT=ERR4\r") end)
		h.c4.advance(PRE)
		assert.equal("input_set", next_op(h, "input_set").op)
	end)

	it("takes a fresh read that answers after the margin as the recheck: the set goes at once", function()
		local h = harness()
		begin_power(h, 1001)
		local fresh = next_op(h, "input_read")
		h.c4.advance(PRE + 500)                    -- the read took longer than the margin
		h.q:finish(shows("31")(fresh))
		local set = next_op(h, "input_set")          -- no second read, no wait
		assert.equal(1, #h.reads())
		assert.equal(h.t0 + PRE + 500, set.submitted_at)

		h = harness()
		begin_power(h, 1001)
		fresh = next_op(h, "input_read")
		h.c4.advance(PRE + 500)
		h.q:finish(unusable(fresh))
		assert.equal("input_set", next_op(h, "input_set").op)
		assert.equal(1, #h.reads())
	end)

	it("spaces the sets at least INPUT_RETRY_GAP_MS apart, and sends a repeat only after a read that disagreed", function()
		local h = harness()
		begin_power(h, 1001)
		local set1 = to_first_set(h, "ERR3")
		local t1 = h.c4.now_ms
		h.q:finish(ok(set1))
		h.settle()
		h.serve(shows("ERR3"))                       -- the read-back disagrees at t1 + SETTLE
		assert.is_true(h.q:idle())                    -- the gap since the previous set has not passed
		h.c4.advance(GAP - SETTLE - 1)
		assert.is_true(h.q:idle())
		h.c4.advance(1)
		local set2 = next_op(h, "input_set")          -- no read in between: the disagreeing one was enough
		assert.equal(t1 + GAP, set2.submitted_at)
		assert.equal(3, #h.reads())
		assert.equal("%1INPT 32\r", set2.pjlink)

		-- a lost reply is no reason to send again: the read decides
		h = harness()
		begin_power(h, 1001)
		local set = to_first_set(h, "31")
		h.q:finish({ server = "pjlink", op = set.op, outcome = "reply_timeout", written = true })
		h.settle()
		h.serve(shows("32"))
		h.c4.advance(HOLD)
		h.serve(shows("32"))
		assert.equal(1, #h.sets())
		assert.equal("landed", h.dones[1].result)
		-- and an unreadable read-back is no disagreement: nothing is sent again
		h = harness()
		begin_power(h, 1001)
		set = to_first_set(h, "31")
		h.q:finish(ok(set))
		h.settle()
		h.serve(unusable)
		h.c4.advance(WINDOW)
		assert.equal(1, #h.sets())
		assert.equal("accepted", h.dones[1].result)
	end)

	it("lets the window govern: 12 sets at the gap fill it, and the cap by tries is a safety bound", function()
		local function run(cfg, expect_sets)
			local h = harness(cfg)
			begin_power(h, 1001)
			local at = {}
			local set = to_first_set(h, "ERR3")
			for i = 1, expect_sets do
				at[i] = h.c4.now_ms
				h.q:finish(ok(set))
				h.settle()
				h.serve(shows("ERR3"))
				if i < expect_sets then
					assert.is_true(h.q:idle())
					h.c4.advance(GAP - SETTLE)
					set = next_op(h, "input_set")
				end
			end
			return h, at
		end

		-- the shipped numbers: the window and the gap make twelve sets, one every 5 s from the first
		assert.equal(60000, WINDOW)
		assert.equal(12, config.INPUT_TRIES_ON)
		local h, at = run(nil, 12)
		assert.equal(12, #h.sets())
		for i = 2, 12 do assert.equal(GAP, at[i] - at[i - 1]) end
		assert.equal("failed", h.dones[1].result)
		assert.same({ "input_not_confirmed", "android", 12 },
			{ h.dones[1].detail.reason, h.dones[1].detail.seen, h.dones[1].detail.sets })
		assert.equal(at[1] + 11 * GAP + SETTLE, h.c4.now_ms)   -- ends at the last read, not after another gap
		assert.is_true(h.q:idle())
		assert.same({}, h.c4.active_timers())
		h.c4.advance(WINDOW)
		assert.equal(12, #h.sets())

		-- the cap by tries is not what binds: with tries to spare the window still stops the 13th set
		-- (it would go out at 60 s, not before the window's end), and nothing waits for it
		h, at = run(copy(config, { INPUT_TRIES_ON = 99 }), 12)
		assert.equal(12, #h.sets())
		assert.equal("failed", h.dones[1].result)
		assert.equal("input_not_confirmed", h.dones[1].detail.reason)
		assert.equal(at[1] + 11 * GAP + SETTLE, h.c4.now_ms)
		assert.same({}, h.c4.active_timers())

		-- a shorter window binds sooner: sets at 0, 5 and 10 s, the next would be at 15 s
		h = run(copy(config, { INPUT_WINDOW_ON_MS = 12000 }), 3)
		assert.equal(3, #h.sets())
		assert.equal("input_not_confirmed", h.dones[1].detail.reason)
		assert.same({}, h.c4.active_timers())

		-- and the tries cap is the safety bound when it is lower
		h = run(copy(config, { INPUT_TRIES_ON = 3 }), 3)
		assert.equal(3, #h.sets())
		assert.equal("input_not_confirmed", h.dones[1].detail.reason)
		assert.equal(3, h.dones[1].detail.sets)
	end)

	it("counts the window from the first set, not from the step's start", function()
		-- a long margin and a slow fresh read take 20 s before the first set; the window is still 60 s
		local h = harness()
		begin_power(h, 1001, { input_ms = 20000 })
		local set = to_first_set(h, "ERR3", PRE + 20000)
		local first = h.c4.now_ms
		for i = 1, config.INPUT_TRIES_ON do
			h.q:finish(ok(set))
			h.settle()
			h.serve(shows("ERR3"))
			if i < config.INPUT_TRIES_ON then
				h.c4.advance(GAP - SETTLE)
				set = next_op(h, "input_set")
			end
		end
		assert.equal(config.INPUT_TRIES_ON, #h.sets())
		assert.equal(first + 11 * GAP + SETTLE, h.c4.now_ms)
		assert.equal("failed", h.dones[1].result)
	end)

	it("watches a landing that followed a set with one read at INPUT_HOLD_MS: observation only", function()
		local h = harness()
		begin_power(h, 1001)
		land_after_set(h)
		local landed_at = h.c4.now_ms
		assert.same({}, h.dones)                      -- the On lands after the hold read
		assert.is_true(h.q:idle())
		h.c4.advance(HOLD - 1)
		assert.is_true(h.q:idle())
		h.c4.advance(1)
		local hold = next_op(h, "input_read")
		assert.equal("seq", hold.prio)
		assert.equal(landed_at + HOLD, hold.submitted_at)
		assert.equal(landed_at + HOLD + SETTLE, hold.deadline)
		assert.is_false(hold.changes_state)
		h.q:finish(shows("32")(hold))
		assert.equal("landed", h.dones[1].result)
		local detail = h.dones[1].detail
		assert.same({ "HDMI 2", 1, true }, { detail.input, detail.sets, detail.held })
		assert.equal(SETTLE, detail.landed_ms)          -- from the first set to the landing read
		assert.equal(landed_at, detail.landed_at)         -- the landing, not the end of the hold
		assert.is_nil(detail.reverted)
		assert.is_nil(detail.reason)
		assert.is_nil(detail.already)
		assert.is_true(h.q:idle())
		assert.same({}, h.c4.active_timers())
		h.c4.advance(WINDOW)
		assert.equal(1, #h.sets())
		assert.equal(4, #h.reads())                   -- fresh, recheck, read-back, hold
	end)

	it("ends failed input_reverted when the hold read shows another input, and sends nothing again", function()
		local cases = {
			{ "31", "HDMI 1", inputs.TABLE[1] }, { "33", "HDMI 3", inputs.TABLE[3] }, { "34", "AV In", inputs.TABLE[4] },
			{ "ERR3", "android", "android" }, { "0", "other", "other" },
		}
		for _, c in ipairs(cases) do
			local h = harness()
			begin_power(h, 1001)
			land_after_set(h)
			h.c4.advance(HOLD)
			h.serve(shows(c[1]))
			assert.equal(1, #h.dones)
			assert.equal("failed", h.dones[1].result)
			local detail = h.dones[1].detail
			assert.same({ "input_reverted", c[2], c[2], 1, "HDMI 2" },
				{ detail.reason, detail.reverted, detail.seen, detail.sets, detail.input })
			assert.is_nil(detail.held)
			assert.equal(c[3], h.s:current())          -- Current Input follows what the projector shows
			h.c4.advance(WINDOW * 2)                    -- nothing is sent, not now and not later
			assert.is_true(h.q:idle())
			assert.equal(1, #h.sets())
			assert.equal(4, #h.reads())
			assert.same({}, h.c4.active_timers())
			assert.same({}, h.records)
			assert.is_nil(h.s:wanted())
		end
	end)

	it("has no hold read with INPUT_HOLD_MS 0, and a hold read that cannot read leaves the landing", function()
		-- 0 is off
		local h = harness(copy(config, { INPUT_HOLD_MS = 0 }))
		begin_power(h, 1001)
		land_after_set(h)
		assert.equal("landed", h.dones[1].result)
		assert.is_nil(h.dones[1].detail.held)
		assert.same({}, h.c4.active_timers())
		h.c4.advance(WINDOW)
		assert.equal(3, #h.reads())

		-- a hold read that cannot read leaves the landing standing
		h = harness()
		begin_power(h, 1001)
		land_after_set(h)
		h.c4.advance(HOLD)
		h.serve(unusable)
		assert.equal("landed", h.dones[1].result)
		assert.is_nil(h.dones[1].detail.held)
		assert.is_nil(h.dones[1].detail.reverted)
		assert.is_nil(h.dones[1].detail.reason)

		-- and one that cannot start in time (expired) is the same
		h = harness()
		begin_power(h, 1001)
		land_after_set(h)
		h.c4.advance(HOLD)
		h.serve(function(job)
			return { op = job.op, outcome = "expired", written = false, reason = "expired" },
				{ attempts = 0, why = "not started before its deadline", reason = "expired" }
		end)
		assert.equal("landed", h.dones[1].result)
	end)

	it("reports sets and the time from the first set to the landing in the done detail", function()
		local h = harness()
		begin_power(h, 1001)
		local set1 = to_first_set(h, "ERR3")
		h.q:finish(ok(set1))
		h.settle()
		h.serve(shows("ERR3"))
		h.c4.advance(GAP - SETTLE)
		local set2 = next_op(h, "input_set")
		h.q:finish(ok(set2))
		h.settle()
		h.serve(shows("32"))
		h.c4.advance(HOLD)
		h.serve(shows("32"))
		local detail = h.dones[1].detail
		assert.same({ "landed", 2, 2, true }, { h.dones[1].result, detail.sets, detail.tries, detail.held })
		assert.equal(GAP + SETTLE, detail.landed_ms)
		assert.equal("pjlink", detail.server)
	end)

	it("lets a newer want inherit the profile, the carried dones and the step's start", function()
		local h = harness()
		begin_power(h, 1000)
		h.serve(shows("ERR3"))                        -- the step waits for its margin
		h.c4.advance(400)
		h.s:want(1001)                                -- the replacement begins at once
		assert.same({}, h.dones)                      -- the power done is carried, not answered
		assert.same({}, h.records)
		local fresh = next_op(h, "input_read")
		assert.equal(h.t0 + 400, fresh.submitted_at)
		h.q:finish(shows("ERR3")(fresh))
		h.c4.advance(PRE - 400 - 1)                   -- the margin counts from the step's start
		assert.is_true(h.q:idle())
		h.c4.advance(1)
		local recheck = next_op(h, "input_read")
		assert.equal(h.t0 + PRE, recheck.submitted_at)
		h.q:finish(shows("ERR3")(recheck))
		local set = next_op(h, "input_set")
		assert.equal("%1INPT 32\r", set.pjlink)
		h.q:finish(ok(set))
		h.settle()
		h.serve(shows("32"))
		h.c4.advance(HOLD)                            -- the hold read is the power-on profile's
		h.serve(shows("32"))
		assert.equal(1, #h.dones)
		assert.same({ "power", "landed", "HDMI 2", true }, { h.dones[1].name, h.dones[1].result,
			h.dones[1].detail.input, h.dones[1].detail.held })
		assert.equal(1, #h.sets())
		for _, job in ipairs(h.q.submitted) do assert.is_not_equal("%1INPT 31\r", job.pjlink) end

		-- once the margin has passed the replacement waits no more: a fresh read, then the set
		h = harness()
		begin_power(h, 1000)
		h.serve(shows("ERR3"))
		h.c4.advance(PRE)
		h.serve(shows("ERR3"))                        -- the recheck; the first set waits in the queue
		assert.equal(1, #h.q.waiting)
		h.s:want(1001)                                -- the set not yet started never reaches the projector
		assert.same({}, h.dones)
		assert.equal(2, #h.q.started)                  -- the fresh read and the recheck
		fresh = next_op(h, "input_read")
		assert.equal(h.t0 + PRE, fresh.submitted_at)
		h.q:finish(shows("ERR3")(fresh))
		local second = next_op(h, "input_set")
		assert.equal("%1INPT 32\r", second.pjlink)
		assert.equal(3, #h.reads())
		for _, job in ipairs(h.q.started) do assert.is_not_equal("%1INPT 31\r", job.pjlink) end

		-- a sequence whose landing only waits for the hold read is retired too: the carried done follows
		-- the new input and the old hold read never goes out
		h = harness()
		begin_power(h, 1001)
		land_after_set(h)                               -- HDMI 2 landed; the hold read is left
		assert.same({}, h.dones)
		h.s:want(1002)
		assert.same({}, h.dones)
		assert.same({}, h.c4.active_timers())
		h.serve(shows("32"))                            -- the replacement's fresh read
		assert.equal("%1INPT 33\r", next_op(h, "input_set").pjlink)   -- the margin has long passed
		assert.same({}, h.dones)
	end)

	it("keeps a replacement of a lone SET_INPUT on V11's profile: the new set goes at once", function()
		local h = harness()
		h.s:want(1000)
		h.s:apply("proxy", h.done("first"))
		h.s:want(1001)
		assert.equal(1, #h.q.waiting)
		assert.equal("input_set", h.q.waiting[1].op)
		assert.equal("%1INPT 32\r", h.q.waiting[1].pjlink)
	end)

	it("makes job deadlines follow the profile", function()
		local h = harness()
		begin_power(h, 1001, { input_ms = 4000 })
		local pre = PRE + 4000
		local fresh = next_op(h, "input_read")
		assert.equal(h.t0 + pre + WINDOW, fresh.deadline)
		h.q:finish(shows("ERR3")(fresh))
		h.c4.advance(pre)
		local recheck = next_op(h, "input_read")
		assert.equal(h.t0 + pre + WINDOW, recheck.deadline)
		h.q:finish(shows("ERR3")(recheck))
		local set = next_op(h, "input_set")
		assert.equal(h.t0 + pre + WINDOW, set.deadline)
		h.c4.advance(300)                             -- the set is written 300 ms late
		h.q:finish(ok(set))
		h.settle()
		local readback = next_op(h, "input_read")
		assert.equal(h.t0 + pre + 300 + WINDOW, readback.deadline)   -- from the first set
		h.q:finish(shows("ERR3")(readback))
		h.c4.advance(GAP - SETTLE)
		set = next_op(h, "input_set")
		assert.equal(h.t0 + pre + 300 + WINDOW, set.deadline)

		-- a lone SET_INPUT keeps V11's: its window from the sequence's start
		h = harness()
		h.s:want(1001)
		h.s:apply("proxy", h.done("a"))
		assert.equal(h.t0 + config.INPUT_WINDOW_MS, next_op(h, "input_set").deadline)
	end)

	it("joins a second apply for the input in progress, and the longer profile wins", function()
		-- the power-on step running, a SET_INPUT joins it (PT12 makes this rare): the power-on profile stays
		local h = harness()
		h.s:want(1001)
		h.s:apply("power", h.done("power"))
		h.s:apply("proxy", h.done("proxy"))
		assert.equal(1, #h.q.waiting)                   -- one sequence, one fresh read
		local set = to_first_set(h, "ERR3")
		assert.equal("user", set.prio)                  -- the proxy command raises later jobs' priority
		for _ = 1, config.INPUT_TRIES + 2 do            -- more than V11's tries: the longer profile
			h.q:finish(ok(set))
			h.settle()
			h.serve(shows("ERR3"))
			h.c4.advance(GAP - SETTLE)
			set = next_op(h, "input_set")
		end
		assert.same({}, h.dones)
		h.q:finish(ok(set))
		h.settle()
		h.serve(shows("32"))
		h.c4.advance(HOLD)
		h.serve(shows("32"))
		assert.same({ "power", "proxy" }, { h.dones[1].name, h.dones[2].name })
		assert.same({ "landed", "landed" }, { h.dones[1].result, h.dones[2].result })
		assert.equal(1, #h.records)
		assert.same({ "input", "HDMI 2", "landed", "proxy" },
			{ h.records[1].cmd, h.records[1].what, h.records[1].result, h.records[1].from })

		-- a lone SET_INPUT running when the power-on step joins: the gap and the hold read now apply
		h = harness()
		h.s:want(1001)
		h.s:apply("proxy", h.done("proxy"))
		h.s:apply("power", h.done("power"))
		assert.equal(1, #h.q.waiting)
		local first = next_op(h, "input_set")
		local t1 = h.c4.now_ms
		h.q:finish(ok(first))
		h.settle()
		h.serve(shows("ERR3"))
		assert.is_true(h.q:idle())                      -- V11's profile alone would repeat at once
		h.c4.advance(GAP - SETTLE)
		local second = next_op(h, "input_set")
		assert.equal(t1 + GAP, second.submitted_at)
		h.q:finish(ok(second))
		h.settle()
		h.serve(shows("32"))
		assert.same({}, h.dones)                        -- the landing is watched
		h.c4.advance(HOLD)
		h.serve(shows("32"))
		assert.same({ "landed", "landed" }, { h.dones[1].result, h.dones[2].result })
		assert.equal(1, #h.records)

		-- the power-on profile first, then V11's: nothing shortens it
		h = harness()
		h.s:want(1001)
		h.s:apply("power", h.done("power"))
		h.s:apply("proxy", h.done("proxy"))
		h.serve(shows("31"))
		h.c4.advance(PRE - 1)
		assert.is_true(h.q:idle())                      -- the margin of the power-on profile stands
	end)

	it("runs the same profile for a resumed On, and for the alias \"seq\"", function()
		for _, from in ipairs({ "resume", "seq" }) do
			local h = harness()
			begin_power(h, 1001, nil, from)
			h.serve(shows("ERR3"))
			h.c4.advance(PRE - 1)
			assert.is_true(h.q:idle(), from)
			h.c4.advance(1)
			assert.equal("input_read", next_op(h, "input_read").op, from)
			assert.same({}, h.records, from)
			assert.same(inputs.profile(config, "power", 0), inputs.profile(config, from, 0), from)
		end
	end)

	it("reads back the last set the window let out, whatever its exchange takes: never ended by expiry", function()
		-- Shipped numbers on a queue that expires a job not started by its deadline. A set is stamped when its
		-- exchange ends, so the window and the gap count from there: 12 sets fit with an instant exchange and
		-- up to about 0.5 s of exchange, 11 with more. Whichever it is, every set is read back and the step
		-- ends failed input_not_confirmed: the 12th (or 11th) read-back falls past the window's end and used
		-- to expire, which ended the step accepted.
		for _, c in ipairs({ { 0, 12 }, { 250, 12 }, { 300, 12 }, { 400, 12 }, { 600, 11 } }) do
			local h = harness()
			h.q.enforce = true
			begin_power(h, 1001)
			drive(h, c[1])
			local detail = h.dones[1].detail
			local name = "exchange " .. c[1] .. " ms"
			assert.same({ "failed", "input_not_confirmed", c[2], "android" },
				{ h.dones[1].result, detail.reason, detail.sets, detail.seen }, name)
			assert.same({}, h.q.expired, name)
			assert.equal(c[2], #h.sets(), name)
			assert.equal(2 + c[2], #h.reads(), name)       -- fresh, recheck, and one read-back per set
			assert.same({}, h.c4.active_timers(), name)
		end

		-- the plainest case: an 11 s window, sets at 1, 6 and 11 s, the last read back at 13 s
		local h = harness(copy(config, { INPUT_WINDOW_ON_MS = 11000 }))
		h.q.enforce = true
		begin_power(h, 1001)
		drive(h, 0)
		assert.same({ "failed", "input_not_confirmed", 3 },
			{ h.dones[1].result, h.dones[1].detail.reason, h.dones[1].detail.sets })
		assert.same({}, h.q.expired)
		assert.equal(5, #h.reads())
		assert.same({ GAP, GAP }, gaps(h))

		-- and the same set that lands is seen to land: the last read-back shows the input
		h = harness(copy(config, { INPUT_WINDOW_ON_MS = 11000 }))
		h.q.enforce = true
		begin_power(h, 1001)
		local set = to_first_set(h, "ERR3")
		h.q:finish(ok(set))
		h.settle()
		h.serve(shows("ERR3"))
		h.c4.advance(GAP - SETTLE)
		h.q:finish(ok(next_op(h, "input_set")))
		h.settle()
		h.serve(shows("ERR3"))
		h.c4.advance(GAP - SETTLE)
		h.q:finish(ok(next_op(h, "input_set")))
		h.settle()                                  -- 13 s: past the window, inside the read-back's own
		h.serve(shows("32"))
		h.c4.advance(HOLD)
		h.serve(shows("32"))
		assert.same({ "landed", 3, true }, { h.dones[1].result, h.dones[1].detail.sets, h.dones[1].detail.held })
		assert.same({}, h.q.expired)
	end)

	it("sets after the margin when the recheck cannot be read: neither a disagreement nor an agreement", function()
		-- how the recheck fails: PJLink held, an error answer that is no reading, or refused at submit
		local ways = {
			held = function(h) h.serve(unusable) end,
			error_answer = function(h) h.serve(function(job) return pj(job, "%1INPT=ERR4\r") end) end,
			refused = function(h)
				h.q.refuse = function(job) if job.op == "input_read" then return "resting", "pjlink_held" end end
			end,
		}
		for _, name in ipairs({ "held", "error_answer", "refused" }) do
			local h = harness()
			begin_power(h, 1001)
			h.serve(shows("ERR3"))                      -- the fresh read: readable, not the input wanted
			if name == "refused" then
				ways.refused(h)
				h.c4.advance(PRE)                         -- the recheck is refused at submit; the set follows
				h.q.refuse = nil
			else
				h.c4.advance(PRE)
				ways[name](h)
			end
			local set = next_op(h, "input_set")
			assert.equal("%1INPT 32\r", set.pjlink, name)
			assert.equal(h.t0 + PRE, set.submitted_at, name)
			h.q:finish(ok(set))
			h.settle()
			h.serve(shows("32"))                         -- the read-back sees the switch
			h.c4.advance(HOLD)
			h.serve(shows("32"))
			assert.same({ "landed", 1, true }, { h.dones[1].result, h.dones[1].detail.sets, h.dones[1].detail.held }, name)
		end
	end)

	it("keeps the longer window and tries after a join, the window from the first set, the gap never shorter", function()
		local function check(h, first_at)
			drive(h, 0)
			local sets = h.sets()
			assert.equal(config.INPUT_TRIES_ON, #sets)
			-- the second set goes GAP after the first one's exchange ended, every later one GAP after the last
			assert.equal(h.t0 + first_at + GAP, sets[2].submitted_at)
			assert.same(repeated(10, GAP), after(gaps(h), 1))
			assert.equal(h.t0 + first_at + 11 * GAP, sets[12].submitted_at)
			assert.same({ "failed", "input_not_confirmed", 12 },
				{ h.dones[1].result, h.dones[1].detail.reason, h.dones[1].detail.sets })
			assert.same({}, h.q.expired)
			assert.equal(2, #h.dones)
			assert.same({ "failed", "failed" }, { h.dones[1].result, h.dones[2].result })
			assert.equal(1, #h.records)
			assert.same({ "failed", "input_not_confirmed" }, { h.records[1].result, h.records[1].reason })
		end

		-- a lone SET_INPUT begins and its first set waits 20 s in the queue (V11's deadline is 30 s from
		-- the start); the power-on step then joins: 12 sets 5 s apart, the last one 75 s after the sequence
		-- began and 55 s after the first, past V11's 30 s, V11's 3 tries and a window of 60 s from the start
		local h = harness()
		h.q.enforce = true
		h.s:want(1001)
		h.s:apply("proxy", h.done("proxy"))
		h.s:apply("power", h.done("power"))
		h.c4.advance(20000)
		h.q:finish(ok(next_op(h, "input_set")))
		check(h, 20000)

		-- the power-on step running (a fresh read, the margin with the dealer's 20 s, the recheck) and a
		-- SET_INPUT joins: V11's shorter window, tries, gap and window-from-the-start shorten nothing (the
		-- first set goes at 21 s, the 12th at 76 s: a window from the start would have closed at 60 s)
		h = harness()
		h.q.enforce = true
		h.s:want(1001)
		h.s:apply("power", h.done("power"), { input_ms = 20000 })
		h.s:apply("proxy", h.done("proxy"))
		h.serve(shows("ERR3"))
		h.c4.advance(PRE + 20000)
		h.serve(shows("ERR3"))
		check(h, PRE + 20000)
	end)

	it("lets a joining power-on apply lengthen the margin before it begins, and never moves a wait running", function()
		-- joined before the fresh read answers: the longer margin acts
		local h = harness()
		h.s:want(1001)
		h.s:apply("power", h.done("a"), { input_ms = 0 })
		h.s:apply("power", h.done("b"), { input_ms = 4000 })
		h.serve(shows("ERR3"))
		h.c4.advance(PRE + 4000 - 1)
		assert.is_true(h.q:idle())
		h.c4.advance(1)
		assert.equal("input_read", next_op(h, "input_read").op)           -- the recheck

		-- a shorter one joining shortens nothing
		h = harness()
		h.s:want(1001)
		h.s:apply("power", h.done("a"), { input_ms = 4000 })
		h.s:apply("power", h.done("b"), { input_ms = 0 })
		h.serve(shows("ERR3"))
		h.c4.advance(PRE + 4000 - 1)
		assert.is_true(h.q:idle())

		-- the wait already running is not moved by a longer join
		h = harness()
		h.s:want(1001)
		h.s:apply("power", h.done("a"), { input_ms = 0 })
		h.serve(shows("ERR3"))                                              -- the wait to PRE is running
		h.s:apply("power", h.done("b"), { input_ms = 4000 })
		h.c4.advance(PRE)
		assert.equal("input_read", next_op(h, "input_read").op)
	end)

	it("keeps V11's window from the sequence's start, though its set is written late", function()
		local h = harness()
		h.s:want(1001)
		h.s:apply("proxy", h.done("a"))
		local set = h.q:start()
		assert.equal(h.t0 + config.INPUT_WINDOW_MS, set.deadline)
		h.c4.advance(300)                               -- written 300 ms into the sequence
		h.q:finish(ok(set))
		h.settle()
		local readback = next_op(h, "input_read")
		assert.equal(h.t0 + config.INPUT_WINDOW_MS, readback.deadline)   -- not from the first set
		h.q:finish(shows("ERR3")(readback))
		assert.equal(h.t0 + config.INPUT_WINDOW_MS, next_op(h, "input_set").deadline)

		-- and the window itself is counted from the start: written 1.5 s late, a window of 3 s is over at the
		-- first read-back (3.5 s), though only 2 s have passed since the set
		h = harness(copy(config, { INPUT_WINDOW_MS = config.INPUT_SETTLE_MS + 1000 }))
		h.q.enforce = true
		h.s:want(1001)
		h.s:apply("proxy", h.done("a"))
		set = h.q:start()
		h.c4.advance(1500)
		h.q:finish(ok(set))
		h.settle()
		h.serve(shows("ERR3"))
		assert.equal(1, #h.sets())
		assert.equal("failed", h.dones[1].result)
		assert.equal("input_not_confirmed", h.records[1].reason)
	end)

	it("cancels the jobs of a retired sequence still waiting in the queue, reads as much as sets", function()
		local stages = {
			fresh = function() end,                      -- the fresh read waits
			recheck = function(h)
				h.serve(shows("ERR3"))
				h.c4.advance(PRE)
			end,
			set = function(h)
				h.serve(shows("ERR3"))
				h.c4.advance(PRE)
				h.serve(shows("ERR3"))
			end,
			readback = function(h)
				local set = to_first_set(h, "ERR3")
				h.q:finish(ok(set))
				h.settle()
			end,
			hold = function(h)
				land_after_set(h)
				h.c4.advance(HOLD)
			end,
		}
		local ops = { fresh = "input_read", recheck = "input_read", set = "input_set", readback = "input_read",
			hold = "input_read" }
		for _, name in ipairs({ "fresh", "recheck", "set", "readback", "hold" }) do
			-- cancel (an Off): the queue holds nothing afterwards and nothing more is written
			local h = harness()
			begin_power(h, 1001)
			stages[name](h)
			assert.equal(1, #h.q.waiting, name)
			assert.equal(ops[name], h.q.waiting[1].op, name)
			local started = #h.q.started
			h.s:cancel("an Off")
			assert.same({}, h.q.waiting, name)
			assert.is_true(h.q:idle(), name)
			assert.equal(started, #h.q.started, name)
			assert.equal(1, #h.dones, name)
			assert.same({ "failed", "cancelled" }, { h.dones[1].result, h.dones[1].detail.reason }, name)
			assert.same({}, h.c4.active_timers(), name)

			-- replacement (a want for another input): the old job is gone, the new sequence's fresh read is
			-- the only thing waiting
			h = harness()
			begin_power(h, 1001)
			stages[name](h)
			local old = h.q.waiting[1]
			h.s:want(1002)
			assert.equal(1, #h.q.waiting, name)
			assert.is_not_equal(old, h.q.waiting[1], name)
			assert.same({ "input_read", "seq" }, { h.q.waiting[1].op, h.q.waiting[1].prio }, name)
			assert.same({}, h.dones, name)                -- the power done follows the new sequence
		end

		-- a lone SET_INPUT's queued read-back is cancelled the same way
		local h = harness()
		h.s:want(1001)
		h.s:apply("proxy", h.done("a"))
		h.serve(ok)
		h.settle()
		assert.equal("input_read", h.q.waiting[1].op)
		h.s:cancel("an Off")
		assert.is_true(h.q:idle())
		assert.same({ "accepted", "superseded" }, { h.records[1].result, h.records[1].reason })
	end)

	it("works with a config that lacks the power-on constants: their shipped defaults, no hold read", function()
		local sparse = { INPUT_SETTLE_MS = config.INPUT_SETTLE_MS, INPUT_TRIES = config.INPUT_TRIES,
			INPUT_WINDOW_MS = config.INPUT_WINDOW_MS }
		assert.same({ tries = 12, window = 60000, gap = 5000, hold = 0, pre_set_ms = 1000, fresh_first = true },
			inputs.profile(sparse, "power", 0))
		assert.equal(1000 + 4000, inputs.profile(sparse, "resume", 4000).pre_set_ms)
		local h = harness(sparse)
		begin_power(h, 1001)
		h.serve(shows("ERR3"))
		h.c4.advance(1000)
		h.serve(shows("ERR3"))
		local set = next_op(h, "input_set")
		h.q:finish(ok(set))
		h.settle()
		h.serve(shows("32"))
		assert.equal("landed", h.dones[1].result)           -- no INPUT_HOLD_MS row: no hold read
		assert.is_nil(h.dones[1].detail.held)
		assert.same({}, h.c4.active_timers())
	end)

	it("counts sets and landed_ms of the last sequence after a replacement: its sets are for its input", function()
		local h = harness()
		begin_power(h, 1000)
		local first = to_first_set(h, "ERR3")             -- one set written for HDMI 1
		h.q:finish(ok(first))
		h.s:want(1001)                                    -- then the input wanted changes
		h.serve(shows("ERR3"))                            -- the replacement's fresh read: no margin left
		local set = next_op(h, "input_set")
		assert.equal("%1INPT 32\r", set.pjlink)
		h.q:finish(ok(set))
		h.settle()
		h.serve(shows("32"))
		h.c4.advance(HOLD)
		h.serve(shows("32"))
		assert.equal("landed", h.dones[1].result)
		assert.same({ 1, SETTLE, 2 }, { h.dones[1].detail.sets, h.dones[1].detail.landed_ms, #h.sets() })
	end)

	-- Every timer of a sequence, in each phase it holds one.
	local phases = {
		pre = function(h)
			h.serve(shows("ERR3"))
		end,
		settle = function(h)
			local set = to_first_set(h, "ERR3")
			h.q:finish(ok(set))
		end,
		gap = function(h)
			local set = to_first_set(h, "ERR3")
			h.q:finish(ok(set))
			h.settle()
			h.serve(shows("ERR3"))
		end,
		hold = function(h)
			land_after_set(h)
		end,
	}
	local order = { "pre", "settle", "gap", "hold" }

	it("kills every timer on cancel: the pre-set wait, the settle, the gap and the hold read included", function()
		for _, name in ipairs(order) do
			local h = harness()
			begin_power(h, 1001)
			phases[name](h)
			assert.equal(1, #h.c4.active_timers(), name)
			local jobs = #h.q.submitted
			h.s:cancel("the projector went off")
			assert.same({}, h.c4.active_timers(), name)
			assert.equal(1, #h.dones, name)
			assert.same({ "failed", "cancelled" }, { h.dones[1].result, h.dones[1].detail.reason }, name)
			h.c4.advance(WINDOW * 2)
			assert.equal(jobs, #h.q.submitted, name)      -- nothing more is sent
			assert.equal(1, #h.dones, name)
			assert.is_nil(h.s:wanted(), name)
		end
	end)

	it("kills every timer on stop, and silences the read in flight", function()
		for _, name in ipairs(order) do
			local h = harness()
			begin_power(h, 1001)
			phases[name](h)
			assert.equal(1, #h.c4.active_timers(), name)
			local jobs = #h.q.submitted
			h.s:stop()
			assert.same({}, h.c4.active_timers(), name)
			h.c4.advance(WINDOW * 2)
			assert.equal(jobs, #h.q.submitted, name)
			assert.same({}, h.dones, name)
			assert.same({}, h.records, name)
		end

		-- the hold read already started: its answer acts no more
		local h = harness()
		begin_power(h, 1001)
		land_after_set(h)
		h.c4.advance(HOLD)
		local hold = next_op(h, "input_read")
		local seen = #h.seen
		h.s:stop()
		h.q:finish(shows("31")(hold))
		assert.same({}, h.dones)
		assert.equal(seen, #h.seen)
		assert.equal(inputs.TABLE[2], h.s:current())     -- the stopped object does not even note it
	end)

	it("cancels with the hold read in flight: one answer to the caller, and the record says landed", function()
		local h = harness()
		h.s:want(1001)
		h.s:apply("proxy", h.done("proxy"))
		h.s:apply("power", h.done("power"))            -- the longer profile: a hold read follows the landing
		local set = next_op(h, "input_set")
		h.q:finish(ok(set))
		h.settle()
		h.serve(shows("32"))
		h.c4.advance(HOLD)
		local hold = next_op(h, "input_read")
		h.s:cancel("an Off")
		assert.equal(2, #h.dones)
		assert.same({ "failed", "failed" }, { h.dones[1].result, h.dones[2].result })
		assert.equal("cancelled", h.dones[1].detail.reason)
		h.q:finish(shows("31")(hold))                   -- late: nothing acts on it twice
		assert.equal(2, #h.dones)
		-- the command's own record says what happened: it had landed
		assert.equal(1, #h.records)
		assert.same({ "HDMI 2", "landed" }, { h.records[1].what, h.records[1].result })
		assert.is_nil(h.records[1].reason)
	end)
end)

-- Against the real queue, transport and tcp_tx, with the Lua fake projector
-- attached to the fake runtime (docs/fake-projector-design.md §7.5).
local have_stack = pcall(require, "projector.queue") and pcall(require, "projector.transport")
	and pcall(require, "common.tcp_tx")

local function stack(fp_opts)
	local fake_projector = require("helpers.fake_projector")
	local tcp_tx = require("common.tcp_tx")
	local transport = require("projector.transport")
	local queue = require("projector.queue")
	local c4 = fake.install_c4()
	local fp = fake_projector.new(fp_opts or { start = "on" })
	fp:attach(fake)
	local h = { c4 = c4, pj = fp, records = {}, dones = {} }
	local now = function() return c4:GetTime() end
	local tx = tcp_tx.new({ client = function() return C4:CreateTCPClient() end, timer = timer, now = now,
		log = log, config = config })
	local tr = transport.new({ now = now, timer = timer, log = log, config = config, tx = tx,
		address = function() return fake_projector.HOST end, password = function() return "" end,
		md5 = function(text) return fake_projector.md5_hex(text) end })
	local s
	local q = queue.new({ now = now, timer = timer, log = log, config = config, transport = tr,
		identity = { held = function() return false end },
		on_result = function(_, result) if s then s:note(result) end end })
	s = inputs.new({ now = now, timer = timer, log = log, config = config, queue = q,
		on_input = function() end, on_outcome = function(rec) h.records[#h.records + 1] = rec end })
	h.s, h.q, h.tr = s, q, tr
	function h.done(result, detail) h.dones[#h.dones + 1] = { result = result, detail = detail } end
	return h
end

describe("projector.inputs against the Lua fake projector", function()
	before_each(quiet)

	it("switches an input with one INPT line and confirms it by read-back", function()
		if not have_stack then return pending("projector.queue, projector.transport or common.tcp_tx not there yet") end
		local h = stack()
		h.s:want(1001)
		h.s:apply("proxy", h.done)
		h.c4.advance(20000)
		assert.same({ "landed" }, { h.dones[1] and h.dones[1].result })
		assert.equal(1, h.pj:count({ kind = "rx", cmd = "INPT 32" }))
		assert.equal(0, h.pj:count({ kind = "rx", server = "k01" }))
		assert.equal("source:hdmi2", (h.pj:actions()[1] or {}).action)
	end)

	it("runs the power-on profile: fresh read, margin, recheck, one INPT line, read-back, hold read", function()
		if not have_stack then return pending("projector.queue, projector.transport or common.tcp_tx not there yet") end
		local h = stack()
		h.s:want(1001)
		h.s:apply("power", h.done)
		h.c4.advance(30000)
		assert.equal("landed", h.dones[1] and h.dones[1].result)
		assert.same({ 1, true }, { h.dones[1].detail.sets, h.dones[1].detail.held })
		assert.equal(1, h.pj:count({ kind = "rx", cmd = "INPT 32" }))
		assert.equal(4, h.pj:count({ kind = "rx", cmd = "INPT ?" }))   -- fresh, recheck, read-back, hold
		assert.equal(0, h.pj:count({ kind = "rx", server = "k01" }))
		assert.equal("source:hdmi2", (h.pj:actions()[1] or {}).action)
	end)

	it("sends nothing when the fresh read shows the input already: the step is one read", function()
		if not have_stack then return pending("projector.queue, projector.transport or common.tcp_tx not there yet") end
		local h = stack()                       -- the fake starts on HDMI 1
		h.s:want(1000)
		h.s:apply("power", h.done)
		h.c4.advance(30000)
		assert.same({ "landed", true, 0 }, { h.dones[1] and h.dones[1].result, h.dones[1].detail.already,
			h.dones[1].detail.sets })
		assert.equal(1, h.pj:count({ kind = "rx", cmd = "INPT ?" }))
		assert.same({}, h.pj:actions())
	end)

	it("goes through 4660 under the holder fault in a power-on and ends accepted, not confirmed", function()
		if not have_stack then return pending("projector.queue, projector.transport or common.tcp_tx not there yet") end
		local h = stack()
		h.pj:fault("holder", { hold_s = 30 })
		h.s:want(1001)
		h.s:apply("power", h.done)
		h.c4.advance(60000)
		assert.equal("accepted", h.dones[1] and h.dones[1].result)
		assert.equal(1, h.pj:count({ kind = "rx", server = "k01", cmd = "input_hdmi2" }))
		assert.equal(0, h.pj:count({ kind = "rx", cmd = "INPT 32" }))
	end)

	it("goes through 4660 under the holder fault and ends accepted, not confirmed", function()
		if not have_stack then return pending("projector.queue, projector.transport or common.tcp_tx not there yet") end
		local h = stack()
		h.pj:fault("holder", { hold_s = 30 })
		h.s:want(1001)
		h.s:apply("proxy", h.done)
		h.c4.advance(5000)   -- AC3: through 4660 within 5 s
		assert.equal(1, h.pj:count({ kind = "rx", server = "k01", cmd = "input_hdmi2" }))
		h.c4.advance(55000)
		assert.equal("accepted", h.dones[1] and h.dones[1].result)
		assert.equal(0, h.pj:count({ kind = "rx", cmd = "INPT 32" }))
		assert.equal(1, h.pj:count({ kind = "rx", server = "k01", cmd = "input_hdmi2" }))
	end)
end)
