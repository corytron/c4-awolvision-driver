-- projector/inputs.lua: the input table of docs/v1-design.md §3.4 and the
-- input sequence of §4.10 (§5.2, §5.7; decisions V11, V23). The sequence runs
-- against a queue double built from §4.7's interface (jobs wait until the spec
-- starts and answers one), the real PJLink codec and the real texts; the last
-- block runs it on the real queue, transport and tcp_tx against the Lua fake
-- projector (tests/helpers/fake_projector.lua) and counts the lines the fake
-- received.

local fake = require("helpers.fake_c4")
local log = require("common.log")
local config = require("projector.config")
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
-- first, then to the job's done, as the driver wires it.
local PRIO = { user = 1, seq = 2, poll = 3 }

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
		local best
		for i, j in ipairs(self.waiting) do
			if not best or PRIO[j.prio] < PRIO[self.waiting[best].prio] then best = i end
		end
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
	function q:idle() return self.inflight == nil and #self.waiting == 0 end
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

local function harness(cfg)
	local c4 = fake.install_c4()
	local h = { c4 = c4, records = {}, seen = {}, dones = {}, t0 = c4.now_ms }
	local s
	h.q = new_queue(function(_, result) s:note(result) end)
	s = inputs.new({
		now = function() return c4:GetTime() end,
		epoch = function() return EPOCH0 + math.floor(c4.now_ms / 1000) end,
		timer = timer, log = log, config = cfg or config, queue = h.q,
		on_input = function(seen, outside, why) h.seen[#h.seen + 1] = { seen = seen, outside = outside, why = why } end,
		on_outcome = function(rec) h.records[#h.records + 1] = rec end,
	})
	h.s = s
	function h.done(name)
		return function(result, detail) h.dones[#h.dones + 1] = { name = name, result = result, detail = detail } end
	end
	-- Start the next job, answer it with answer(job) -> result[, info].
	function h.serve(answer)
		local job = h.q:start()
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
	return h
end

describe("projector.inputs", function()
	before_each(quiet)

	it("holds §3.4's four inputs, found by video or audio id and by the code INPT ? answers", function()
		assert.equal(4, #inputs.TABLE)
		local want = {
			{ 1000, 3000, "HDMI 1", "31", "input_hdmi1" }, { 1001, 3001, "HDMI 2", "32", "input_hdmi2" },
			{ 1002, 3002, "HDMI 3", "33", "input_hdmi3" }, { 1003, 3003, "AV In", "34", "input_av" },
		}
		for i, w in ipairs(want) do
			local row = inputs.TABLE[i]
			assert.same(w, { row.video, row.audio, row.name, row.pj, row.k01 })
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
			assert.equal(row, h.s:want(row.audio))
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
		for _, job in ipairs(h.q.submitted) do
			assert.equal(h.t0 + config.INPUT_SETTLE_MS + 1000, job.deadline)
		end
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
		assert.equal("HDMI 1: accepted by the projector, not confirmed (PJLink held by another system)",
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
		local set = h.q:start()
		assert.equal("seq", set.prio)
		h.q:finish(ok(set))
		h.s:want(1001)                            -- a SET_INPUT while the input step runs
		h.s:apply("proxy", h.done("proxy"))
		h.c4.advance(config.INPUT_SETTLE_MS * 2)  -- the first set's settle timer is gone
		local second = h.q:start()
		assert.equal("%1INPT 32\r", second.pjlink)
		h.q:finish(ok(second))
		h.settle()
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
