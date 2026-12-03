-- projector.queue: one exchange in flight across both servers, priorities,
-- coalescing, routing, the fallback only an unwritten attempt may take, the
-- one retry of a query, deadlines, the identity hold and unsupported pairs
-- (docs/v1-design.md §4.7, §5.7, §6.3). The first part runs on a double of
-- projector.transport built from §4.6, so each attempt's result is given
-- exactly; the last part runs the real transport over common.tcp_tx, the
-- fake runtime's TCP client and the Lua fake projector (FP §7.5), with the
-- held PJLink thread, a late reply and a lost reply. Placeholders only.

local fake = require("helpers.fake_c4")
local FP = require("helpers.fake_projector")
local log = require("common.log")
local md5 = require("common.md5")
local tcp_tx = require("common.tcp_tx")
local config = require("projector.config")
local pjlink = require("projector.pjlink")
local transport = require("projector.transport")
local queue = require("projector.queue")

local HOST = "10.0.2.160"
local INPT_Q = pjlink.line("INPT_Q")
local INPT_31 = pjlink.line("INPT_SET", "31")
local INPT_32 = pjlink.line("INPT_SET", "32")
local AVMT_11 = pjlink.line("AVMT_SET", "11")
local AVMT_Q = pjlink.line("AVMT_Q")
local RCNC_UP = pjlink.line("RCNC", 0)
local RCNC_HOME = pjlink.line("RCNC", 8)

local REPLIED = { outcome = "replied", written = true, reply = { class = "1", cmd = "INPT", value = "OK" } }
local ACK = { outcome = "replied", written = true, reply = { ack = true } }
local BUSY = { outcome = "busy", written = false }

local function copy(t)
	local out = {}
	for k, v in pairs(t) do out[k] = v end
	return out
end

-- A double of projector.transport: every call is recorded and waits for the
-- spec's answer, delivered from a 1 ms timer as the real one does.
local function tr_double(c4)
	local d = { calls = {}, closed = {} }
	d.unusable = {}   -- server -> { why, reason } as the transport gives them
	-- d.slow = true: PJLink is occupied while one of its calls waits, unanswered
	-- and not greeted (c.greet()), longer than GREETING_SLOW_MS (transport §AC3)
	function d.usable(_, server)
		local u = d.unusable[server]
		if u then return false, u[1], u[2] end
		if d.slow and server == "pjlink" then
			for _, c in ipairs(d.calls) do
				if c.server == "pjlink" and not c.answered and not c.greeted
					and c4.now_ms - c.at > config.GREETING_SLOW_MS then
					return false, "another system holds PJLink: no greeting yet", "pjlink_slow"
				end
			end
		end
		return true
	end
	local function call(server, what, opts, done)
		local c = { server = server, what = what, opts = opts or {}, done = done, at = c4.now_ms }
		function c.greet() c.greeted = true end
		function c.answer(r)
			c.answered = true
			r = copy(r)
			r.server = r.server or server
			c4:SetTimer(1, function() done(r) end)
		end
		d.calls[#d.calls + 1] = c
		if d.auto then
			local r = d.auto(c)
			if r then c.answer(r) end
		end
	end
	function d.pjlink(_, line, opts, done) call("pjlink", line, opts, done) end
	function d.k01(_, id, opts, done) call("k01", id, opts, done) end
	function d.probe(_, done) call("k01", "probe", { op = "probe" }, done) end
	function d.last() return d.calls[#d.calls] end
	function d.sent()
		local out = {}
		for _, c in ipairs(d.calls) do out[#out + 1] = c.server .. " " .. tostring(c.what) end
		return out
	end
	return d
end

local function harness(opts)
	opts = opts or {}
	local c4 = fake.install_c4()
	local h = { c4 = c4, got = {}, results = {}, held = false, unsupported = {}, addr = HOST }
	h.now = function() return c4.now_ms end
	h.timer = function(ms, fn)
		local t = c4:SetTimer(ms, function() fn() end)
		return { cancel = function() t:Cancel() end }
	end
	h.identity = { held = function() return h.held end }
	if opts.real then
		h.pj = FP.new(opts.fake or {}):attach(fake)
		h.stats = { live = {}, max = {} }
		local clients = function()
			local client = c4:CreateTCPClient()
			local port, live = nil, false
			local function down()
				if live then
					live = false
					h.stats.live[port] = h.stats.live[port] - 1
				end
			end
			local connect, close, on_error, on_disc = client.Connect, client.Close, client.OnError, client.OnDisconnect
			function client.Connect(self, host, p)
				local r = connect(self, host, p)
				if r then
					port, live = tonumber(p), true
					h.stats.live[port] = (h.stats.live[port] or 0) + 1
					h.stats.max[port] = math.max(h.stats.max[port] or 0, h.stats.live[port])
				end
				return r
			end
			function client.Close(self, flush)
				down()
				return close(self, flush)
			end
			function client.OnError(self, fn) return on_error(self, function(...) down() return fn(...) end) end
			function client.OnDisconnect(self, fn) return on_disc(self, function(...) down() return fn(...) end) end
			return client
		end
		h.tx = tcp_tx.new({ client = clients, timer = h.timer, now = h.now, log = log, config = config })
		h.tr = transport.new({ now = h.now, timer = h.timer, log = log, config = config, tx = h.tx,
			address = function() return h.addr end, password = function() return "" end, md5 = md5.hex })
	else
		h.tr = tr_double(c4)
	end
	h.q = queue.new({
		now = h.now, timer = h.timer, log = log, config = opts.config or config, transport = h.tr,
		identity = h.identity,
		on_result = function(job, r) h.results[#h.results + 1] = { op = job.op, outcome = r.outcome, server = r.server } end,
		on_unsupported = function(op, server, map) h.unsupported[#h.unsupported + 1] = { op, server, map } end,
	})
	-- submit a job named `name`; its done results land in h.got[name]
	-- every why comes with its reason key from the closed list (queue.REASONS)
	local function keyed(what, why, reason)
		if why ~= nil then
			assert.is_true(queue.REASONS[reason] == true, what .. ": no key from the list for " .. tostring(why))
		end
	end
	function h.submit(name, job)
		h.got[name] = h.got[name] or {}
		job.done = function(r, info)
			keyed(name .. " info", info.why, info.reason)
			if r.reason ~= nil then keyed(name .. " result", r.reason, r.reason) end
			table.insert(h.got[name], { r = r, info = info })
		end
		local id, why, reason = h.q:submit(job)
		keyed(name .. " submit", why, reason)
		return id, why, reason
	end
	function h.one(name)
		local list = h.got[name] or {}
		assert.equal(1, #list, "exactly one outcome for " .. name)
		return list[1].r, list[1].info
	end
	function h.count(name) return #(h.got[name] or {}) end
	return h
end

local function input_set(line, frame, extra)
	local job = { op = "input_set", kind = "absolute", prio = "user", key = "input", changes_state = true,
		pjlink = line or INPT_31, k01 = frame or "input_hdmi1" }
	for k, v in pairs(extra or {}) do job[k] = v end
	return job
end

local function input_read(extra)
	local job = { op = "input_read", kind = "query", prio = "poll", key = "input_read", pjlink = INPT_Q }
	for k, v in pairs(extra or {}) do job[k] = v end
	return job
end

local function key(line, frame, extra)
	local job = { op = "key", kind = "key", prio = "user", changes_state = true, pjlink = line or RCNC_UP,
		k01 = frame == nil and "key_up" or frame or nil, reply_ms = config.KEY_REPLY_MS }
	for k, v in pairs(extra or {}) do job[k] = v end
	return job
end

local function power_off()
	return { op = "power_off", kind = "toggle", prio = "seq", changes_state = true, k01 = "power_off" }
end

describe("projector.queue", function()
	local real_sink

	before_each(function()
		real_sink = log.sink
		log.sink = function() end
		log.set_debug(true)
	end)

	after_each(function()
		log.sink = real_sink
		log.set_debug(false)
		tcp_tx.invalidate()
		fake.set_net_transport(nil)
	end)

	describe("on a transport double", function()
		it("keeps one exchange in flight across both servers", function()
			local h = harness()
			h.submit("read", input_read())
			h.c4.advance(1)
			h.submit("off", power_off())
			h.c4.advance(10)
			assert.same({ "pjlink " .. INPT_Q }, h.tr.sent(), "the 4660 job waits for the PJLink one")
			assert.is_false(h.q:idle())
			h.tr.last().answer(REPLIED)
			h.c4.advance(10)
			assert.same({ "pjlink " .. INPT_Q, "k01 power_off" }, h.tr.sent())
			h.tr.last().answer(ACK)
			h.c4.advance(10)
			assert.is_true(h.q:idle())
			assert.equal("replied", h.one("read").outcome)
			assert.equal("replied", h.one("off").outcome)
		end)

		it("takes user before seq before poll, first in first out within one", function()
			local h = harness()
			h.tr.auto = function() return REPLIED end
			h.submit("first", input_read({ key = "a" }))      -- poll; starts at once
			h.c4.advance(1)
			h.submit("poll", input_read({ key = "b" }))
			h.submit("seq", { op = "blank_read", kind = "query", prio = "seq", pjlink = AVMT_Q })
			h.submit("user1", input_set(INPT_31))
			h.submit("user2", { op = "blank_set", kind = "absolute", prio = "user", pjlink = AVMT_11 })
			h.c4.advance(100)
			local order = {}
			for _, c in ipairs(h.tr.calls) do order[#order + 1] = c.what end
			assert.same({ INPT_Q, INPT_31, AVMT_11, AVMT_Q, INPT_Q }, order)
		end)

		it("lets a later command of the same key supersede one not yet written", function()
			local h = harness()
			h.submit("busy", input_read({ key = "x" }))
			h.c4.advance(1)
			h.submit("hdmi1", input_set(INPT_31, "input_hdmi1"))
			h.submit("hdmi2", input_set(INPT_32, "input_hdmi2"))
			h.c4.advance(5)
			local r, info = h.one("hdmi1")
			assert.equal("superseded", r.outcome)
			assert.is_false(r.written)
			assert.equal(0, info.attempts)
			assert.equal(0, h.count("hdmi2"))
			h.tr.last().answer(REPLIED)
			h.c4.advance(5)
			assert.same({ "pjlink " .. INPT_Q, "pjlink " .. INPT_32 }, h.tr.sent(), "HDMI 1 was never written")
			h.tr.last().answer(REPLIED)
			h.c4.advance(5)
			assert.equal("replied", h.one("hdmi2").outcome)
			assert.equal(1, h.count("hdmi1"))
		end)

		it("joins a query to a queued one of its key: one exchange, each request its result; a user one raises it", function()
			local h = harness()
			h.submit("busy", { op = "blank_read", kind = "query", prio = "seq", pjlink = AVMT_Q })
			h.c4.advance(1)
			h.submit("other", { op = "blank_read", kind = "query", prio = "seq", key = "b", pjlink = AVMT_Q })
			h.submit("poll", input_read())
			h.submit("user", input_read({ prio = "user" }))
			h.tr.last().answer(REPLIED)
			h.c4.advance(5)
			assert.equal(INPT_Q, h.tr.last().what, "the joined read went before the seq one")
			h.tr.last().answer(REPLIED)
			h.c4.advance(5)
			assert.equal("replied", h.one("poll").outcome)
			assert.equal("replied", h.one("user").outcome)
			local reads = 0
			for _, c in ipairs(h.tr.calls) do if c.what == INPT_Q then reads = reads + 1 end end
			assert.equal(1, reads)
		end)

		it("refuses a key while another key is queued or in flight", function()
			local h = harness()
			assert.is_number(h.submit("k1", key()))
			local id, why = h.submit("k2", key(pjlink.line("RCNC", 1), "key_down"))
			assert.is_nil(id)
			assert.equal("one key in flight", why)
			h.c4.advance(1)
			assert.is_nil((h.submit("k3", key())), "in flight")
			h.tr.last().answer({ outcome = "replied", written = true, reply = { value = "OK" } })
			h.c4.advance(5)
			assert.is_number(h.submit("k4", key()))
			assert.equal(0, h.count("k2"), "a refusal at once never calls done")
		end)

		it("routes to the first server with something to send that is usable; none: unusable with the reason", function()
			local h = harness()
			h.tr.unusable.pjlink = { "another system holds PJLink (no greeting); resting 30 s", "pjlink_held" }
			h.submit("input", input_set())
			h.c4.advance(5)
			assert.same({ "k01 input_hdmi1" }, h.tr.sent())
			h.tr.last().answer(ACK)
			h.c4.advance(5)
			assert.equal("k01", h.one("input").server)
			h.submit("home", key(RCNC_HOME, false, { name = "home" }))
			h.c4.advance(5)
			local r, info = h.one("home")
			assert.equal("unusable", r.outcome)
			assert.is_false(r.written)
			assert.truthy(info.why:find("holds PJLink", 1, true))
			assert.equal("pjlink_held", info.reason, "the transport's key, beside its text")
			assert.equal(1, #h.tr.calls, "Home has no 4660 frame")
		end)

		it("falls back to the other server only when nothing was written on the first", function()
			local h = harness()
			h.submit("held", input_set())
			h.c4.advance(1)
			h.tr.last().answer(BUSY)
			h.c4.advance(5)
			assert.same({ "pjlink " .. INPT_31, "k01 input_hdmi1" }, h.tr.sent())
			h.tr.last().answer(ACK)
			h.c4.advance(5)
			local r, info = h.one("held")
			assert.equal("k01", r.server)
			assert.equal(2, info.attempts)
			-- written on PJLink with no answer: never sent to 4660
			for _, outcome in ipairs({ "reply_timeout", "no_reply", "reply_closed", "error" }) do
				local name = "written_" .. outcome
				h.submit(name, key())
				h.c4.advance(1)
				h.tr.last().answer({ outcome = outcome, written = true })
				h.c4.advance(10)
				local res = h.one(name)
				assert.equal(outcome, res.outcome)
				assert.equal("pjlink", res.server)
			end
			local k01_keys = 0
			for _, c in ipairs(h.tr.calls) do if c.server == "k01" and c.what == "key_up" then k01_keys = k01_keys + 1 end end
			assert.equal(0, k01_keys)
			-- nothing written on either: the job ends with the last attempt's result
			h.submit("both", input_set())
			h.c4.advance(1)
			h.tr.last().answer(BUSY)
			h.c4.advance(5)
			h.tr.last().answer({ outcome = "refused", written = false })
			h.c4.advance(5)
			assert.equal("refused", h.one("both").outcome)
			assert.equal(2, select(2, h.one("both")).attempts)
		end)

		it("writes a toggle or a key at most once per request, even when its reply is late or lost", function()
			local h = harness()
			local cases = {
				{ "off_lost", power_off(), { outcome = "no_reply", written = true } },
				{ "off_closed", power_off(), { outcome = "reply_closed", written = true } },
				{ "key_late", key(), { outcome = "reply_timeout", written = true } },
				{ "key_lost", key(), { outcome = "no_reply", written = true } },
				{ "key_err", key(), { outcome = "error", written = true } },
			}
			for _, case in ipairs(cases) do
				local before = #h.tr.calls
				h.submit(case[1], case[2])
				h.c4.advance(1)
				h.tr.last().answer(case[3])
				h.c4.advance(60000)
				assert.equal(before + 1, #h.tr.calls, case[1] .. ": written once")
				assert.equal(case[3].outcome, h.one(case[1]).outcome)
			end
			-- the transport never answers: the watchdog ends it as written, and nothing is sent again
			local before = #h.tr.calls
			h.submit("off_silent", power_off())
			h.c4.advance(120000)
			local r = h.one("off_silent")
			assert.equal("error", r.outcome)
			assert.is_true(r.written)
			assert.equal(before + 1, #h.tr.calls)
			h.tr.calls[#h.tr.calls].answer(ACK)
			h.c4.advance(10)
			assert.equal(1, h.count("off_silent"), "the late answer changes nothing")
		end)

		it("retries a query once after its write, and no more", function()
			local h = harness()
			h.submit("read", input_read())
			h.c4.advance(1)
			h.tr.last().answer({ outcome = "reply_timeout", written = true })
			h.c4.advance(5)
			assert.equal(2, #h.tr.calls)
			h.tr.last().answer({ outcome = "no_reply", written = true })
			h.c4.advance(5)
			assert.equal(2, #h.tr.calls)
			local r, info = h.one("read")
			assert.equal("no_reply", r.outcome)
			assert.equal(2, info.attempts)
			-- an absolute setting is not retried here (inputs retries after a read-back)
			h.submit("set", input_set())
			h.c4.advance(1)
			h.tr.last().answer({ outcome = "reply_timeout", written = true })
			h.c4.advance(5)
			assert.equal(3, #h.tr.calls)
			assert.equal("reply_timeout", h.one("set").outcome)
			-- a query that failed before its write is not retried either
			h.tr.unusable.k01 = { "unused", "k01_mute" }
			h.submit("busy", input_read())
			h.c4.advance(1)
			h.tr.last().answer(BUSY)
			h.c4.advance(5)
			assert.equal(4, #h.tr.calls)
			assert.equal("busy", h.one("busy").outcome)
		end)

		it("ends a request not started by its deadline expired", function()
			local h = harness()
			h.submit("long", input_read({ key = "z" }))
			h.c4.advance(1)
			h.submit("soon", input_set(nil, nil, { deadline = h.c4.now_ms + 500 }))
			h.submit("past", input_read({ key = "p", deadline = h.c4.now_ms - 1 }))
			h.c4.advance(600)
			local r = h.one("soon")
			assert.equal("expired", r.outcome)
			assert.is_false(r.written)
			assert.equal("expired", h.one("past").outcome)
			h.tr.last().answer(REPLIED)
			h.c4.advance(10)
			assert.equal(1, #h.tr.calls, "nothing expired was sent")
			assert.is_true(h.q:idle())
		end)

		it("refuses a state-changing job while the identity is held, at submit and when it comes to start", function()
			local h = harness()
			h.held = true
			local id, why = h.submit("at_once", input_set())
			assert.is_nil(id)
			assert.equal("identity held", why)
			assert.is_number(h.submit("read", input_read()), "reads go on")
			h.c4.advance(1)
			h.held = false
			h.submit("queued", input_set())
			h.held = true
			h.tr.last().answer(REPLIED)
			h.c4.advance(10)
			local r, info = h.one("queued")
			assert.equal("refused", r.outcome)
			assert.equal("identity held", info.why)
			assert.equal(1, #h.tr.calls)
		end)

		it("marks an op unsupported on a server after two no_reply with an answer between, until forgotten", function()
			local h = harness()
			h.tr.auto = function(c)
				if c.what == "key_up" then return { outcome = "no_reply", written = true } end
				return ACK
			end
			h.tr.unusable.pjlink = { "held", "pjlink_held" }
			local function press(name)
				h.submit(name, key())
				h.c4.advance(10)
			end
			press("k1")
			press("k2")
			assert.same({}, h.unsupported, "twice in a row with nothing answered between is not enough")
			h.submit("other", input_set())
			h.c4.advance(10)
			press("k3")
			assert.equal(1, #h.unsupported)
			assert.same({ "key", "k01", { ["key:k01"] = true } }, h.unsupported[1])
			local calls = #h.tr.calls
			press("k4")
			local r, info = h.one("k4")
			assert.equal("unusable", r.outcome)
			assert.truthy(info.why:find("does not support", 1, true) or info.why == "held")
			assert.equal(calls, #h.tr.calls, "routing skips the pair")
			assert.same({ ["key:k01"] = true }, h.q:unsupported())
			h.q:forget_unsupported("sver changed")
			assert.same({}, h.q:unsupported())
			press("k5")
			assert.equal(calls + 1, #h.tr.calls)
			h.q:set_unsupported({ ["key:k01"] = true, bad = true, ["x:y"] = "yes" })
			assert.same({ ["key:k01"] = true }, h.q:unsupported())
		end)

		it("ends every request in exactly one outcome, never silence", function()
			local h = harness()
			h.tr.unusable.k01 = { "no reply to 3 frames in a row", "k01_mute" }
			h.submit("a_read", input_read({ key = "r1" }))
			h.c4.advance(1)
			h.submit("superseded", input_set(INPT_31))
			h.submit("winner", input_set(INPT_32))
			h.submit("expired", { op = "blank_read", kind = "query", key = "bq", pjlink = AVMT_Q, deadline = h.c4.now_ms + 10 })
			h.submit("cancelled", { op = "blank_set", kind = "absolute", key = "blank", pjlink = AVMT_11 })
			h.submit("unusable", power_off())
			h.submit("joined", input_read({ key = "r2" }))
			h.submit("joiner", input_read({ key = "r2", prio = "user" }))
			h.submit("no_done", input_read({ key = "r3" }))
			h.got.no_done = nil
			h.q:cancel("blank", "replaced")
			h.c4.advance(50)
			h.tr.last().answer(REPLIED)
			h.c4.advance(50)
			while #h.tr.calls < 10 and not h.q:idle() do
				h.tr.last().answer({ outcome = "reply_timeout", written = true })
				h.c4.advance(50)
			end
			h.c4.advance(200000)
			for _, name in ipairs({ "a_read", "superseded", "winner", "expired", "cancelled", "unusable", "joined",
				"joiner" }) do
				assert.equal(1, h.count(name), name)
			end
			assert.equal("superseded", h.one("superseded").outcome)
			assert.equal("expired", h.one("expired").outcome)
			assert.equal("cancelled", h.one("cancelled").outcome)
			assert.equal("unusable", h.one("unusable").outcome)
			assert.is_true(h.q:idle())
		end)

		it("gives every why a stable key from the closed list", function()
			local h = harness()
			local function refusal(job) return select(3, h.q:submit(job)) end
			assert.equal("bad_job", refusal({ op = "nope", pjlink = INPT_Q }))
			h.held = true
			assert.equal("identity_held", refusal(input_set()))
			h.held = false
			h.submit("k", key())
			assert.equal("key_in_flight", refusal(key()))
			h.c4.advance(1)
			h.tr.last().answer({ outcome = "reply_timeout", written = true, reason = "no_reply" })
			h.c4.advance(5)
			assert.equal("no_reply", select(2, h.one("k")).reason)
			-- the queue's own endings
			h.submit("busy", input_read({ key = "b" }))
			h.c4.advance(1)
			h.submit("old", input_set(INPT_31))
			h.submit("new", input_set(INPT_32))
			h.submit("late", { op = "blank_read", kind = "query", key = "bq", pjlink = AVMT_Q, deadline = h.c4.now_ms + 5 })
			h.submit("cancel", { op = "blank_set", kind = "absolute", key = "blank", pjlink = AVMT_11 })
			h.submit("held", { op = "blank_set", kind = "absolute", prio = "poll", changes_state = true, pjlink = AVMT_11 })
			h.q:cancel("blank", "replaced")
			h.c4.advance(10)
			h.held = true
			h.tr.last().answer(REPLIED)   -- "new" and "held" come to start while the identity is held
			h.c4.advance(5)
			assert.equal("superseded", select(2, h.one("old")).reason)
			assert.equal("expired", select(2, h.one("late")).reason)
			assert.equal("cancelled", select(2, h.one("cancel")).reason)
			assert.equal("identity_held", select(2, h.one("held")).reason)
			assert.equal("identity_held", select(2, h.one("new")).reason)
			h.held = false
			-- routing: the transport's key, unsupported, no route
			h.tr.unusable.pjlink = { "the projector rejected the PJLink password", "pjlink_password_rejected" }
			h.submit("blank", { op = "blank_set", kind = "absolute", pjlink = AVMT_11 })
			h.c4.advance(5)
			assert.equal("pjlink_password_rejected", select(2, h.one("blank")).reason)
			h.tr.unusable.pjlink = nil
			h.q:set_unsupported({ ["power_off:k01"] = true })
			h.submit("unsup", power_off())
			h.c4.advance(5)
			assert.equal("unsupported", select(2, h.one("unsup")).reason)
			h.submit("noroute", { op = "blank_set", kind = "absolute", k01 = "key_up" })   -- nothing for PJLink
			h.c4.advance(5)
			assert.equal("no_route", select(2, h.one("noroute")).reason)
			-- a result without a reason of its own gets its outcome's; the watchdog says no_result
			h.q:set_unsupported({})
			h.submit("bare", input_read({ key = "c" }))
			h.c4.advance(1)
			h.tr.last().answer({ outcome = "greeting_closed", written = false })
			h.c4.advance(5)
			assert.equal("closed", select(2, h.one("bare")).reason)
			h.submit("silent", power_off())
			h.c4.advance(60000)
			assert.equal("no_result", select(2, h.one("silent")).reason)
			h.q:stop()
			assert.equal("stopped", refusal(input_read()))
			for name in pairs(transport.REASONS) do assert.is_true(queue.REASONS[name], name) end
		end)

		it("(AC3 2) sends a user job with a 4660 route to 4660 at once, beside a PJLink read stuck before its greeting",
			function()
				local h = harness()
				h.tr.slow = true
				h.submit("read", { op = "identity_read", kind = "query", prio = "seq", pjlink = pjlink.line("NAME_Q") })
				h.c4.advance(1)
				local read = h.tr.last()
				h.c4.advance(99)
				h.submit("input", input_set(INPT_32, "input_hdmi2"))
				h.c4.advance(config.GREETING_SLOW_MS - 100)
				assert.same({ "pjlink " .. pjlink.line("NAME_Q") }, h.tr.sent(), "not before GREETING_SLOW_MS")
				h.c4.advance(3)   -- the read's GREETING_SLOW_MS + 1 timer, then the pump
				assert.same({ "pjlink " .. pjlink.line("NAME_Q"), "k01 input_hdmi2" }, h.tr.sent(),
					"on 4660 at once, never on the occupied PJLink")
				assert.is_nil(read.answered, "the read still waits")
				h.tr.last().answer(ACK)
				h.c4.advance(5)
				local r, info = h.one("input")
				assert.equal("replied", r.outcome)
				assert.equal("k01", r.server)
				assert.equal(1, info.attempts)
				assert.is_true(h.c4.now_ms - read.at < 1000)
				-- a key goes the same way, one at a time; the read ends at its own deadline
				h.submit("key", key(pjlink.line("RCNC", 1), "key_down"))
				h.c4.advance(2)
				assert.equal("k01 key_down", h.tr.sent()[3])
				h.tr.last().answer(ACK)
				h.c4.advance(5)
				assert.equal("k01", h.one("key").server)
				read.answer(BUSY)
				h.c4.advance(5)
				assert.equal("busy", h.one("read").outcome)
				assert.is_true(h.q:idle())
				assert.equal(3, #h.tr.calls, "the read, the input and the key, each once")
			end)

		it("(AC3 3) keeps PJLink-only and non-user jobs waiting behind the stuck read, as before", function()
			local h = harness()
			h.tr.slow = true
			h.submit("read", input_read())
			h.c4.advance(1)
			local read = h.tr.last()
			h.submit("blank", { op = "blank_set", kind = "absolute", prio = "user", pjlink = AVMT_11 })
			h.submit("home", key(RCNC_HOME, false, { name = "home" }))
			h.submit("off", power_off())
			h.c4.advance(config.GREETING_MS)
			assert.equal(1, #h.tr.calls, "nothing beside the stuck read")
			read.answer(BUSY)
			h.c4.advance(5)
			assert.same({ "pjlink " .. INPT_Q, "pjlink " .. AVMT_11 }, h.tr.sent(), "the blank goes on PJLink next")
			h.tr.last().answer({ outcome = "busy", written = false, reason = "pjlink_held" })
			h.c4.advance(5)
			local r, info = h.one("blank")
			assert.equal("busy", r.outcome)
			assert.equal("pjlink_held", info.reason)
			assert.equal("pjlink " .. RCNC_HOME, h.tr.sent()[3], "then Home, PJLink only")
		end)

		it("(AC3 4) never opens a second PJLink exchange while one of its own waits for a greeting", function()
			local h = harness()
			h.tr.slow = true
			h.submit("read", input_read())
			h.c4.advance(1)
			for i = 1, 5 do
				h.submit("set" .. i, input_set(INPT_31, "input_hdmi1", { key = "k" .. i }))
				h.submit("read" .. i, input_read({ key = "r" .. i, prio = "user" }))
			end
			h.c4.advance(config.GREETING_SLOW_MS + 2)
			for _ = 1, 5 do
				local c = h.tr.last()
				if c.server == "k01" and not c.answered then c.answer(ACK) end
				h.c4.advance(5)
			end
			local pj = 0
			for _, c in ipairs(h.tr.calls) do if c.server == "pjlink" then pj = pj + 1 end end
			assert.equal(1, pj, "only the stuck read on PJLink")
			assert.equal(5, #h.tr.calls - pj, "the five inputs on 4660, one after another")
			assert.equal(0, h.count("read1"), "reads wait for PJLink")
		end)

		it("hands every attempt's result to on_result before done", function()
			local h = harness()
			local order = {}
			h.q = queue.new({ now = h.now, timer = h.timer, log = log, config = config, transport = h.tr,
				on_result = function(job, r) order[#order + 1] = "result " .. job.op .. " " .. r.outcome end })
			h.q:submit(input_set(nil, nil, { done = function(r) order[#order + 1] = "done " .. r.outcome end }))
			h.c4.advance(1)
			h.tr.last().answer(BUSY)
			h.c4.advance(5)
			h.tr.last().answer(ACK)
			h.c4.advance(5)
			assert.same({ "result input_set busy", "result input_set replied", "done replied" }, order)
		end)

		it("cancels and clears queued requests; the exchange in flight ends with its own result, nothing more", function()
			local h = harness()
			local a = h.submit("flight", input_set())
			h.submit("q1", input_read())
			h.submit("q2", { op = "blank_read", kind = "query", prio = "seq", pjlink = AVMT_Q })
			h.c4.advance(1)
			assert.equal(1, h.q:cancel(a, "changed mind"))
			h.tr.last().answer(BUSY)
			h.c4.advance(5)
			for _, c in ipairs(h.tr.calls) do assert.not_equal("k01", c.server, "no fallback for a cancelled request") end
			assert.equal("busy", h.one("flight").outcome)
			assert.equal(AVMT_Q, h.tr.last().what, "the seq read is in flight now")
			h.q:clear("no address")
			h.c4.advance(5)
			local r, info = h.one("q1")
			assert.equal("cancelled", r.outcome)
			assert.equal("no address", info.why)
			assert.equal(0, h.count("q2"), "the one in flight ends with its own result")
			h.tr.last().answer({ outcome = "reply_timeout", written = true })
			h.c4.advance(5)
			assert.equal("reply_timeout", h.one("q2").outcome, "and is not retried")
			assert.equal(2, #h.tr.calls)
			assert.is_true(h.q:idle())
		end)

		it("refuses malformed jobs at once", function()
			local h = harness()
			local cases = {
				{ { op = "nope", pjlink = INPT_Q }, "unknown op" },
				{ { op = "power_off", kind = "query", k01 = "power_off" }, "is not the route's" },
				{ { op = "input_read", kind = "query" }, "nothing to send" },
				{ { op = "input_read", prio = "urgent", pjlink = INPT_Q }, "unknown priority" },
				{ "x", "not a job" },
			}
			for _, case in ipairs(cases) do
				local id, why = h.q:submit(case[1])
				assert.is_nil(id)
				assert.truthy(why:find(case[2], 1, true), why)
			end
		end)

		it("after stop no callback acts and nothing more is sent", function()
			local h = harness()
			h.submit("flight", input_read())
			h.c4.advance(1)
			h.submit("queued", input_set())
			h.submit("superseded", input_set(INPT_32))
			h.submit("expiring", input_read({ key = "e", deadline = h.c4.now_ms + 100 }))
			h.q:stop()
			h.tr.last().answer(REPLIED)
			h.c4.advance(200000)
			assert.equal(1, #h.tr.calls)
			assert.equal(0, h.count("flight") + h.count("queued") + h.count("superseded") + h.count("expiring"))
			assert.is_nil((h.q:submit(input_read())))
			assert.equal(0, #h.results)
		end)
	end)

	describe("over the transport, common.tcp_tx and the Lua fake projector (FP §7.5)", function()
		local function connects(port)
			local n = 0
			for _, rec in ipairs(fake.net_record()) do
				if rec.op == "tcp_connect" and rec.args[1].port == port then n = n + 1 end
			end
			return n
		end

		it("sends nothing while the address is unset", function()
			local h = harness({ real = true })
			h.addr = nil
			h.submit("read", input_read())
			h.submit("off", power_off())
			h.submit("probe", { op = "probe", kind = "probe", prio = "poll" })
			h.c4.advance(10000)
			for _, name in ipairs({ "read", "off", "probe" }) do
				local r, info = h.one(name)
				assert.equal("unusable", r.outcome, name)
				assert.equal("no address", info.why, name)
			end
			assert.same({}, fake.net_record(), "not one network call")
		end)

		it("the held PJLink thread: an input goes through 4660 within 5 s; a PJLink-only command fails held", function()
			local h = harness({ real = true })
			h.pj:fault("holder", { hold_s = 30 })
			h.c4.advance(10)
			local t0 = h.c4.now_ms
			h.submit("input", input_set(pjlink.line("INPT_SET", "32"), "input_hdmi2"))
			h.c4.advance(5000)
			local r, info = h.one("input")
			assert.equal("replied", r.outcome)
			assert.equal("k01", r.server)
			assert.same({ ack = true }, r.reply)
			assert.equal(2, info.attempts)
			assert.is_true(h.c4.now_ms - t0 <= 5000)
			assert.equal("hdmi2", h.pj:get("source"))
			h.submit("blank", { op = "blank_set", kind = "absolute", prio = "user", pjlink = AVMT_11 })
			h.c4.advance(config.GREETING_MS + 100)
			local b = h.one("blank")
			assert.equal("busy", b.outcome, "PJLink only: no 4660 frame means the same")
			assert.is_false(b.written)
			assert.equal("resting", h.tr:health("pjlink").state, "the second busy in a row starts the rest")
			h.submit("again", { op = "blank_set", kind = "absolute", prio = "user", pjlink = AVMT_11 })
			h.c4.advance(10)
			local again, ainfo = h.one("again")
			assert.equal("unusable", again.outcome)
			assert.truthy(ainfo.why:find("holds PJLink", 1, true), ainfo.why)
			assert.equal(0, h.pj:count({ server = "pjlink", kind = "rx" }), "nothing reached the held thread")
			assert.is_true(connects(4352) <= 2, "the two busy tries that start the rest, no more")
			assert.equal(1, h.stats.max[4352])
		end)

		it("a key on PJLink that timed out after the write never goes to 4660, and is written once", function()
			local h = harness({ real = true })
			h.pj:fault("reply_delay", { server = "pjlink", match = "RCNC", ms = 8000, count = 1 })
			h.submit("key", key())
			h.c4.advance(config.KEY_REPLY_MS + 1000)
			local r = h.one("key")
			assert.equal("reply_timeout", r.outcome)
			assert.is_true(r.written)
			h.c4.advance(10000)
			assert.equal(1, h.pj:count({ server = "pjlink", kind = "rx", cmd = "RCNC 0" }))
			assert.equal(0, connects(4660), "no fallback after a write")
		end)

		it("the 4660 standby is written once when its reply is late or lost", function()
			for _, fault in ipairs({ { "reply_delay", { ms = 8000 } }, { "lose_reply", { ["then"] = "keep" } } }) do
				local h = harness({ real = true })
				local params = fault[2]
				params.server, params.match, params.count = "k01", "power_off", 1
				h.pj:fault(fault[1], params)
				h.submit("off", power_off())
				h.c4.advance(60000)
				local r = h.one("off")
				assert.is_true(r.written, fault[1])
				assert.not_equal("replied", r.outcome, fault[1])
				assert.equal(1, h.pj:count({ server = "k01", kind = "rx", frame = "power_off" }), fault[1])
				assert.equal(0, h.pj:count({ server = "k01", kind = "rx", verdict = "unmatched" }), fault[1])
				tcp_tx.invalidate()
			end
		end)

		it("(AC3) the holder starts during the identity reads: the input's 4660 frame arrives within 5 s, once",
			function()
				local h = harness({ real = true })
				local names = { "NAME_Q", "INF2_Q", "SVER_Q", "CLSS_Q" }
				local first
				for _, name in ipairs(names) do
					h.submit(name, { op = "identity_read", kind = "query", prio = "seq", pjlink = pjlink.line(name) })
				end
				-- the holder takes the thread the moment the first read has its answer, before the second starts
				local done = h.q.ctx.on_result
				h.q.ctx.on_result = function(job, r)
					done(job, r)
					if not first and r.outcome == "replied" then
						first = true
						h.pj:fault("holder", { hold_s = 30 })
					end
				end
				h.c4.advance(100)
				assert.equal("replied", h.one("NAME_Q").outcome, "the first read before the hold")
				assert.equal(0, h.count("INF2_Q"), "the second waits on the held thread")
				local t0 = h.c4.now_ms
				h.submit("input", input_set(pjlink.line("INPT_SET", "32"), "input_hdmi2"))
				while h.count("input") == 0 and h.c4.now_ms - t0 < 10000 do h.c4.advance(50) end
				local r, info = h.one("input")
				assert.equal("replied", r.outcome)
				assert.equal("k01", r.server)
				assert.same({ ack = true }, r.reply)
				assert.equal(1, info.attempts, "PJLink was never tried for it")
				assert.is_true(h.c4.now_ms - t0 <= 5000, "within 5 s: " .. (h.c4.now_ms - t0) .. " ms")
				assert.equal(1, h.pj:count({ server = "k01", kind = "rx", frame = "input_hdmi2" }), "received once")
				assert.equal("hdmi2", h.pj:get("source"))
				h.c4.advance(60000)
				assert.equal(1, h.pj:count({ server = "k01", kind = "rx", frame = "input_hdmi2" }), "still once")
				assert.equal(0, h.pj:count({ server = "pjlink", kind = "rx", cmd = "INPT 32" }), "never on PJLink")
				assert.equal(1, h.stats.max[4352], "never two of its own to PJLink at once")
				assert.equal(1, h.stats.max[4660])
				for _, name in ipairs(names) do assert.equal(1, h.count(name), name) end
				assert.equal("busy", h.one("INF2_Q").outcome, "the stuck read ended at its own greeting deadline")
			end)

		it("a late 4660 key reply is not taken for the next key's; never two connections to one server", function()
			local h = harness({ real = true })
			h.pj:fault("reply_delay", { server = "k01", match = "key_up", ms = 8000, count = 1 })
			h.pj:fault("holder", { hold_s = 30 })
			h.c4.advance(10)
			h.submit("up", key())
			h.c4.advance(config.GREETING_MS + config.KEY_REPLY_MS + 500)
			local up = h.one("up")
			assert.equal("no_reply", up.outcome)
			assert.equal("k01", up.server)
			h.submit("down", key(pjlink.line("RCNC", 1), "key_down"))
			h.submit("read", input_read())
			h.submit("off", power_off())
			h.c4.advance(20000)
			assert.equal("replied", h.one("down").outcome)
			assert.equal("k01", h.one("down").server)
			assert.same({ ack = true }, h.one("down").reply)
			assert.equal(1, h.pj:count({ server = "k01", kind = "rx", frame = "key_up" }))
			assert.equal(1, h.pj:count({ server = "k01", kind = "rx", frame = "key_down" }))
			assert.equal(0, h.pj:count({ server = "k01", kind = "rx", verdict = "unmatched" }), "4660 never merges two")
			assert.equal(1, h.stats.max[4352], "never two of its own to PJLink at once")
			assert.equal(1, h.stats.max[4660], "never two of its own to 4660 at once")
		end)
	end)
end)
