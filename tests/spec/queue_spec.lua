-- projector.queue: one exchange in flight across both servers, priorities,
-- coalescing, routing, the fallback only an unwritten attempt may take, the
-- one retry of a query, deadlines, the identity hold and unsupported pairs
-- (docs/v1-design.md §4.7, §5.7, §6.3). The first part runs on a double of
-- projector.transport built from §4.6, so each attempt's result is given
-- exactly; the last part runs the real transport over common.tcp_tx, the
-- fake runtime's TCP client and the Lua fake projector (FP §7.5), with the
-- held PJLink thread, a late reply and a lost reply. Placeholders only.
--
-- Amended 2026-12-03 (V49, V52, V61): q:quiet(), the parking of state-changing
-- jobs while ctx.settling() says an address is being confirmed, ctx.proven,
-- the unverified outcome, and the routes of the audio frame served like the
-- others. The older tests run unchanged against the seam of V61
-- (queue_route.lua).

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
	-- d.wait: what tr:pjlink_wait() answers ("connecting", "greeting", "held"; nil by default), H1 A4
	function d.pjlink_wait() return d.wait end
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
	local h = { c4 = c4, got = {}, results = {}, held = false, unsupported = {}, addr = HOST, proven = {},
		verified = true }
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
			address = function() return h.addr end, password = function() return opts.password or "" end,
			md5 = md5.hex, verified = function() return h.verified end })
	else
		h.tr = tr_double(c4)
	end
	h.q = queue.new({
		now = h.now, timer = h.timer, log = log, config = opts.config or config, transport = h.tr,
		identity = h.identity,
		settling = function()
			if type(h.settling) == "function" then return h.settling() end
			return h.settling == true
		end,
		proven = function(job, r) h.proven[#h.proven + 1] = { job = job, r = r } end,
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

-- The four routes of the audio frame (v1 section 4.5). config.lua carries them as the route table's own
-- rows once the coordinator adds them; until then (and only then) the spec lends them.
local AUDIO_ROUTES = {
	mute_set = { kind = "absolute", servers = { "pjlink" } },
	mute_read = { kind = "query", servers = { "pjlink" } },
	mute_key = { kind = "toggle", servers = { "k01" } },
	vol_step = { kind = "key", servers = { "k01" } },
}
local function audio_config(extra)
	local routes = {}
	for op, route in pairs(config.ROUTES) do routes[op] = route end
	for op, route in pairs(AUDIO_ROUTES) do routes[op] = routes[op] or route end
	local c = { ROUTES = routes }
	for k, v in pairs(extra or {}) do c[k] = v end
	return setmetatable(c, { __index = config })
end

-- The OK that confirms the projector's power-off dialog (power_confirm.lua, the settling contract of 2026-12-03):
-- one 4660 enter key on a route of 4660 alone.
local function power_off_ok(extra)
	local job = { op = "power_off_ok", kind = "key", prio = "user", key = "power_off_ok", changes_state = true,
		k01 = "key_enter" }
	for k, v in pairs(extra or {}) do job[k] = v end
	return job
end

local function vol_step(extra)
	local job = { op = "vol_step", kind = "key", prio = "user", changes_state = true, k01 = "vol_up" }
	for k, v in pairs(extra or {}) do job[k] = v end
	return job
end

local function mute_set(extra)
	local job = { op = "mute_set", kind = "absolute", prio = "user", key = "mute", changes_state = true,
		pjlink = "%1AVMT 21\r" }
	for k, v in pairs(extra or {}) do job[k] = v end
	return job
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

		it("serves the power-off OK on 4660 alone, once: never PJLink, never a second try after a write or a refusal",
			function()
			assert.same({ kind = "key", servers = { "k01" } }, config.ROUTES.power_off_ok)
			local h = harness()
			-- answered: one frame on 4660
			h.submit("ok", power_off_ok())
			h.c4.advance(5)
			assert.same({ "k01 key_enter" }, h.tr.sent())
			h.tr.last().answer(ACK)
			h.c4.advance(5)
			assert.equal("replied", h.one("ok").outcome)
			-- a PJLink line on the job is never used, whatever happens on 4660
			h.submit("ok_pj", power_off_ok({ pjlink = RCNC_UP, key = "second_ok" }))
			h.c4.advance(5)
			h.tr.last().answer({ outcome = "refused", written = false })
			h.c4.advance(60000)
			assert.same({ "k01 key_enter", "k01 key_enter" }, h.tr.sent(), "no PJLink, no second 4660 try")
			assert.equal("refused", h.one("ok_pj").outcome)
			assert.is_false(h.one("ok_pj").written)
			-- written, the reply lost: not repeated
			h.submit("ok_lost", power_off_ok({ key = "third_ok" }))
			h.c4.advance(5)
			h.tr.last().answer({ outcome = "no_reply", written = true })
			h.c4.advance(60000)
			assert.equal(3, #h.tr.calls)
			assert.equal("no_reply", h.one("ok_lost").outcome)
			-- another kind than the route's is refused at submit
			local bad = { op = "power_off_ok", kind = "absolute", prio = "user", k01 = "key_enter" }
			local id, why, reason = h.q:submit(bad)
			assert.is_nil(id)
			assert.truthy(why:find("not the route's", 1, true))
			assert.equal("bad_job", reason)
		end)

		it("holds the power-off OK back like any state-changing job, and expires it at its deadline, never late", function()
			local h = harness()
			h.settling = true
			h.submit("ok", power_off_ok({ deadline = h.now() + 2000 }))
			h.c4.advance(2500)
			assert.same({}, h.tr.sent(), "parked while an address is confirmed, then expired")
			local r = h.one("ok")
			assert.equal("expired", r.outcome)
			assert.is_false(r.written)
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

		it("(AC3, §12 H1 A4) names a PJLink connect still pending as not connected yet, not as another client", function()
			local lines = {}
			log.sink = function(line) lines[#lines + 1] = line end
			for _, t in ipairs({ { "connecting", "PJLink not connected yet; 4660 used meanwhile (input_set)" },
				{ "greeting", "PJLink not greeted yet; 4660 used meanwhile (input_set)" },
				{ "held", "PJLink is held by another client; input_set goes to 4660 beside it" },
				{ nil, "PJLink is held by another client; input_set goes to 4660 beside it" } }) do
				lines = {}
				local h = harness()
				h.tr.slow, h.tr.wait = true, t[1]
				h.submit("read", { op = "identity_read", kind = "query", prio = "seq", pjlink = pjlink.line("NAME_Q") })
				h.c4.advance(1)
				h.submit("input", input_set(INPT_32, "input_hdmi2"))
				h.c4.advance(config.GREETING_SLOW_MS + 3)
				assert.equal("k01 input_hdmi2", h.tr.sent()[2], tostring(t[1]))
				local found = 0
				for _, line in ipairs(lines) do
					if line:find("[INFO] queue: " .. t[2], 1, true) then found = found + 1 end
					assert.is_nil(t[1] ~= "held" and t[1] ~= nil and line:find("another client", 1, true) or nil, line)
				end
				assert.equal(1, found, tostring(t[1]) .. ": " .. table.concat(lines, "\n"))
				h.q:stop()
			end
			log.sink = function() end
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

	describe("q:quiet() (address-follow section 12.3)", function()
		it("says whether an exchange of its own is in flight to the bound address, on either server", function()
			local h = harness()
			assert.is_true(h.q:quiet())
			h.submit("read", input_read())
			assert.is_true(h.q:quiet(), "queued is not in flight")
			h.c4.advance(1)
			assert.is_false(h.q:quiet())
			h.tr.last().answer(REPLIED)
			h.c4.advance(5)
			assert.is_true(h.q:quiet())
			h.submit("off", power_off())
			h.c4.advance(1)
			assert.is_false(h.q:quiet(), "a 4660 frame is an exchange too")
			h.tr.last().answer(ACK)
			h.c4.advance(5)
			assert.is_true(h.q:quiet())
			assert.is_true(h.q:idle())
		end)

		it("stays false while the exchange beside a stuck PJLink read runs, after the read has ended", function()
			local h = harness()
			h.tr.slow = true
			h.submit("read", input_read())
			h.c4.advance(1)
			local read = h.tr.last()
			h.submit("input", input_set(INPT_32, "input_hdmi2"))
			h.c4.advance(config.GREETING_SLOW_MS + 5)
			assert.same({ "pjlink " .. INPT_Q, "k01 input_hdmi2" }, h.tr.sent())
			read.answer(BUSY)
			h.c4.advance(5)
			assert.equal("busy", h.one("read").outcome)
			assert.is_false(h.q:quiet(), "the input beside it is still in flight")
			h.tr.last().answer(ACK)
			h.c4.advance(5)
			assert.is_true(h.q:quiet())
		end)

		it("stays false for a cancelled exchange until its own result comes, and is true after stop", function()
			local h = harness()
			local id = h.submit("set", input_set())
			h.c4.advance(1)
			h.q:cancel(id, "changed mind")
			h.q:clear("cleared")
			assert.is_false(h.q:quiet(), "bytes cannot be unsent: it is still in flight")
			h.tr.last().answer(REPLIED)
			h.c4.advance(5)
			assert.is_true(h.q:quiet())
			h.submit("again", input_read())
			h.c4.advance(1)
			h.q:stop()
			assert.is_true(h.q:quiet())
		end)
	end)

	describe("parked while an address is confirmed: ctx.settling (AF26)", function()
		it("holds a job submitted while settling, then sends it within a poll (250 ms) of settling ending", function()
			local h = harness()
			h.settling = true
			assert.is_number(h.submit("set", input_set()))
			h.c4.advance(10000)
			assert.same({}, h.tr.sent(), "nothing is sent while the address settles")
			assert.equal(0, h.count("set"), "and nothing is said: it is parked, not refused")
			assert.is_false(h.q:idle())
			assert.is_true(h.q:quiet())
			h.settling = false
			h.c4.advance(300)
			assert.same({ "pjlink " .. INPT_31 }, h.tr.sent())
			h.tr.last().answer(REPLIED)
			h.c4.advance(5)
			local r, info = h.one("set")
			assert.equal("replied", r.outcome)
			assert.equal(1, info.attempts)
		end)

		it("is not refused and never ends identity_held for the wait; a mismatch that still holds refuses at the release",
			function()
				local h = harness()
				h.held, h.settling = true, true
				local id, why = h.submit("set", input_set())
				assert.is_number(id, "not refused at submit: " .. tostring(why))
				h.c4.advance(20000)
				assert.equal(0, h.count("set"))
				h.settling = false
				h.c4.advance(300)
				local r, info = h.one("set")
				assert.equal("refused", r.outcome)
				assert.equal("identity_held", info.reason, "the normal path: a held identity still refuses")
				assert.equal(0, #h.tr.calls)
				-- the confirmation cleared the doubt: the parked job goes
				h.held, h.settling = true, true
				h.submit("again", input_set(INPT_32, "input_hdmi2"))
				h.c4.advance(5000)
				h.held, h.settling = false, false
				h.c4.advance(300)
				assert.same({ "pjlink " .. INPT_32 }, h.tr.sent())
			end)

		it("lets reads go on while settling", function()
			local h = harness()
			h.settling = true
			h.submit("set", input_set())
			h.submit("read", input_read())
			h.c4.advance(5)
			assert.same({ "pjlink " .. INPT_Q }, h.tr.sent())
			h.tr.last().answer(REPLIED)
			h.c4.advance(5)
			assert.equal("replied", h.one("read").outcome)
			assert.equal(0, h.count("set"))
		end)

		it("parks a job that reaches the front after settling began, and lets a read behind it pass", function()
			local h = harness()
			h.submit("busy", input_read({ key = "x" }))
			h.c4.advance(1)
			h.submit("set", input_set())
			h.submit("read", { op = "blank_read", kind = "query", prio = "seq", pjlink = AVMT_Q })
			h.settling = true
			h.tr.last().answer(REPLIED)
			h.c4.advance(5)
			assert.same({ "pjlink " .. INPT_Q, "pjlink " .. AVMT_Q }, h.tr.sent(),
				"the user input is parked, the seq read goes")
			h.tr.last().answer(REPLIED)
			h.c4.advance(100)
			assert.equal(0, h.count("set"))
			assert.equal(2, #h.tr.calls)
			h.settling = false
			h.c4.advance(300)
			assert.equal("pjlink " .. INPT_31, h.tr.sent()[3])
		end)

		it("keeps the order of the jobs it parked", function()
			local h = harness()
			h.settling = true
			h.submit("first", input_set(INPT_31, "input_hdmi1"))
			h.submit("second", { op = "blank_set", kind = "absolute", prio = "user", changes_state = true,
				pjlink = AVMT_11 })
			h.submit("third", power_off())
			h.c4.advance(1000)
			h.settling = false
			h.tr.auto = function() return REPLIED end
			h.c4.advance(400)
			assert.same({ "pjlink " .. INPT_31, "pjlink " .. AVMT_11, "k01 power_off" }, h.tr.sent(),
				"user, user, then seq: submit order within a lane, lanes as ever")
		end)

		it("releases a job SETTLE_MAX_MS after it was parked even if settling goes on, at that time and not a poll later",
			function()
				local h = harness()
				h.settling = true
				h.submit("set", input_set())
				h.c4.advance(config.SETTLE_MAX_MS - 5)
				assert.same({}, h.tr.sent())
				h.c4.advance(10)
				assert.same({ "pjlink " .. INPT_31 }, h.tr.sent(), "its time ran out: the normal path, within a millisecond")
				h.tr.last().answer(REPLIED)
				h.c4.advance(5)
				assert.equal("replied", h.one("set").outcome)
				-- a job parked later waits for its own SETTLE_MAX_MS, not the first one's
				h.submit("later", input_set(INPT_32, "input_hdmi2", { key = "other" }))
				h.c4.advance(config.SETTLE_MAX_MS - 500)
				assert.equal(1, #h.tr.calls)
				h.c4.advance(1000)
				assert.equal(2, #h.tr.calls)
			end)

		describe("one clock per window of settling", function()
			local SHORT = { SETTLE_MAX_MS = 6000 }
			local function short() return setmetatable({ SETTLE_MAX_MS = SHORT.SETTLE_MAX_MS }, { __index = config }) end

			it("parks a job afresh in a second window, though it waited behind an exchange the whole time", function()
				local h = harness({ config = short() })
				h.settling = true
				h.submit("read", input_read({ prio = "user", key = "r" }))   -- a read is never parked: it is the exchange in front
				h.c4.advance(1)
				h.submit("set", input_set())                                  -- parked in window 1, clock 6000 ms
				h.c4.advance(2000)
				h.settling = false                                            -- window 1 ends while the set waits behind the read
				h.c4.advance(300)
				assert.equal(1, #h.tr.calls)
				h.c4.advance(1700)
				h.settling = true                                             -- window 2 begins, nobody was looking
				h.c4.advance(3000)                                            -- window 1's clock (6000 ms) is long out
				assert.equal(1, #h.tr.calls)
				h.tr.calls[1].answer(REPLIED)                                 -- the read ends: the set reaches the front
				h.c4.advance(5)
				assert.equal(1, #h.tr.calls, "in window 2 it is parked again, on a clock of its own")
				h.c4.advance(SHORT.SETTLE_MAX_MS - 500)
				assert.equal(1, #h.tr.calls)
				h.c4.advance(1000)
				assert.equal(2, #h.tr.calls, "and its own SETTLE_MAX_MS ran out")
				assert.same({ "pjlink " .. INPT_Q, "pjlink " .. INPT_31 }, h.tr.sent())
			end)

			it("lets a job go when the exchange in front of it ends, its clock out in an unbroken window", function()
				local lines = {}
				log.sink = function(line) lines[#lines + 1] = line end
				local h = harness({ config = short() })
				h.settling = true
				h.submit("read", input_read({ prio = "user", key = "r" }))
				h.c4.advance(1)
				h.submit("set", input_set())
				h.c4.advance(SHORT.SETTLE_MAX_MS + 1000)                      -- settling never turned false
				assert.equal(1, #h.tr.calls)
				h.tr.calls[1].answer(REPLIED)
				h.c4.advance(5)
				assert.same({ "pjlink " .. INPT_Q, "pjlink " .. INPT_31 }, h.tr.sent(), "released, and not parked again")
				local released = 0
				for _, line in ipairs(lines) do
					if line:find("released", 1, true) then released = released + 1 end
				end
				assert.equal(1, released, "the release is logged once, where the job starts")
			end)

			it("starts looking again only while a clock is running: none runs for a job whose time is out", function()
				local h = harness({ config = short() })
				h.settling = true
				h.submit("read", input_read({ prio = "user", key = "r" }))
				h.c4.advance(1)
				h.submit("set", input_set())
				h.c4.advance(SHORT.SETTLE_MAX_MS + 100)
				local polls = 0
				local real_timer = h.q.ctx.timer
				h.q.ctx.timer = function(ms, fn)
					polls = polls + 1
					return real_timer(ms, fn)
				end
				h.c4.advance(5000)
				assert.equal(0, polls, "its clock is out: it only waits for the exchange in front")
			end)
		end)

		it("keeps the job's own deadline running: a parked job expires, and is never sent", function()
			local h = harness()
			h.settling = true
			h.submit("soon", input_set(nil, nil, { deadline = h.c4.now_ms + 1000 }))
			h.c4.advance(900)
			assert.equal(0, h.count("soon"))
			h.c4.advance(200)
			local r, info = h.one("soon")
			assert.equal("expired", r.outcome)
			assert.equal("expired", info.reason)
			assert.is_false(r.written)
			h.settling = false
			h.c4.advance(1000)
			assert.same({}, h.tr.sent())
			assert.is_true(h.q:idle())
		end)

		it("lets a later job of the same key supersede a parked one, which is then parked itself", function()
			local h = harness()
			h.settling = true
			h.submit("old", input_set(INPT_31, "input_hdmi1"))
			h.submit("new", input_set(INPT_32, "input_hdmi2"))
			h.c4.advance(5)
			assert.equal("superseded", h.one("old").outcome)
			assert.equal(0, #h.tr.calls)
			h.settling = false
			h.c4.advance(300)
			assert.same({ "pjlink " .. INPT_32 }, h.tr.sent(), "the old one was never written")
		end)

		it("counts a parked key as the key in flight, and cancel and clear end parked jobs", function()
			local h = harness()
			h.settling = true
			assert.is_number(h.submit("k1", key(nil, nil, { key = "nav" })))
			local id, why, reason = h.submit("k2", key(pjlink.line("RCNC", 1), "key_down"))
			assert.is_nil(id)
			assert.equal("key_in_flight", reason, why)
			h.submit("set", input_set())
			h.submit("off", power_off())
			h.c4.advance(1000)
			assert.equal(1, h.q:cancel("input", "changed mind"))
			assert.equal(1, h.q:cancel("nav", "dropped"))
			h.c4.advance(5)
			assert.equal("cancelled", h.one("set").outcome)
			assert.equal("cancelled", h.one("k1").outcome)
			h.q:clear("no address")
			h.c4.advance(5)
			assert.equal("cancelled", h.one("off").outcome)
			assert.is_true(h.q:idle())
			assert.same({}, h.tr.sent())
		end)

		it("treats a settling that raises as false, and parks nothing when there is no callback", function()
			local h = harness()
			h.settling = function() error("boom") end
			h.submit("set", input_set())
			h.c4.advance(5)
			assert.same({ "pjlink " .. INPT_31 }, h.tr.sent())
			local bare = harness()
			bare.q = queue.new({ now = bare.now, timer = bare.timer, log = log, config = config, transport = bare.tr })
			local got = {}
			assert.is_number(bare.q:submit(input_set(nil, nil, { done = function(r) got[#got + 1] = r end })))
			bare.c4.advance(5)
			assert.equal(1, #bare.tr.calls, "no callback, no parking")
		end)

		it("(AC3) parks a user job instead of starting it beside the stuck PJLink read, then sends it beside", function()
			local h = harness()
			h.tr.slow = true
			h.submit("read", input_read())
			h.c4.advance(1)
			h.settling = true
			h.submit("input", input_set(INPT_32, "input_hdmi2"))
			h.c4.advance(config.GREETING_SLOW_MS + 50)
			assert.same({ "pjlink " .. INPT_Q }, h.tr.sent(), "not beside it while the address settles")
			h.settling = false
			h.c4.advance(300)
			assert.same({ "pjlink " .. INPT_Q, "k01 input_hdmi2" }, h.tr.sent())
		end)

		it("looks again every SETTLE_POLL_MS, and stops looking when nothing is parked", function()
			local h = harness({ config = setmetatable({ SETTLE_POLL_MS = 20 }, { __index = config }) })
			h.settling = true
			h.submit("set", input_set())
			h.c4.advance(100)
			h.settling = false
			h.c4.advance(25)
			assert.equal(1, #h.tr.calls, "released within one poll of 20 ms")
			h.tr.last().answer(REPLIED)
			h.c4.advance(5)
			assert.is_true(h.q:idle())
			local polls = 0
			local real_timer = h.q.ctx.timer
			h.q.ctx.timer = function(ms, fn)
				polls = polls + 1
				return real_timer(ms, fn)
			end
			h.c4.advance(100000)
			assert.equal(0, polls, "no timer runs for a queue with nothing parked")
		end)
	end)

	describe("ctx.proven: a state-changing exchange was written (AF4)", function()
		it("is called with the job and the result when a state-changing job's line was written", function()
			local h = harness()
			h.submit("set", input_set())
			h.c4.advance(1)
			h.tr.last().answer(REPLIED)
			h.c4.advance(5)
			assert.equal(1, #h.proven)
			assert.equal("input_set", h.proven[1].job.op)
			assert.equal("replied", h.proven[1].r.outcome)
			assert.equal("pjlink", h.proven[1].r.server)
		end)

		it("is not called for a read, nor for an attempt that wrote nothing, and once for the fallback that did", function()
			local h = harness()
			h.submit("read", input_read())
			h.c4.advance(1)
			h.tr.last().answer(REPLIED)
			h.c4.advance(5)
			assert.same({}, h.proven)
			h.submit("set", input_set())
			h.c4.advance(1)
			h.tr.last().answer(BUSY)
			h.c4.advance(5)
			assert.same({}, h.proven, "busy: nothing was written")
			h.tr.last().answer(ACK)
			h.c4.advance(5)
			assert.equal(1, #h.proven)
			assert.equal("k01", h.proven[1].r.server)
		end)

		it("is called for a write that got no answer, a key and a toggle, and not for a refusal", function()
			local h = harness()
			h.submit("key", key())
			h.c4.advance(1)
			h.tr.last().answer({ outcome = "reply_timeout", written = true })
			h.c4.advance(5)
			h.submit("off", power_off())
			h.c4.advance(1)
			h.tr.last().answer({ outcome = "no_reply", written = true })
			h.c4.advance(5)
			assert.equal(2, #h.proven)
			h.held = true
			h.submit("refused", input_set())
			h.held = false
			h.tr.unusable.k01 = { "no reply", "k01_mute" }
			h.submit("unusable", power_off())
			h.c4.advance(10)
			assert.equal(2, #h.proven)
		end)

		it("is not called for an ending the watchdog only assumed was written", function()
			local h = harness()
			h.submit("off", power_off())
			h.c4.advance(120000)
			local r = h.one("off")
			assert.is_true(r.written)
			assert.equal("no_result", r.reason)
			assert.is_true(r.assumed, "the queue guessed: it says so")
			assert.same({}, h.proven)
		end)

		it("is called for the transport's own watchdog ending, which says exactly what it handed to tcp_tx", function()
			local h = harness()
			h.submit("set", input_set())
			h.c4.advance(1)
			h.tr.last().answer({ outcome = "error", written = true, reason = "no_result", msg = "no result from the TCP layer" })
			h.c4.advance(5)
			assert.equal(1, #h.proven, "the transport knows the line really went to tcp_tx")
			assert.equal("no_result", h.proven[1].r.reason)
			assert.is_nil(h.proven[1].r.assumed)
			h.submit("off", power_off())
			h.c4.advance(1)
			h.tr.last().answer({ outcome = "error", written = false, reason = "no_result", msg = "no result from tcp_tx" })
			h.c4.advance(5)
			assert.equal(1, #h.proven, "and when it says nothing was handed over, nothing is proven")
		end)

		it("is not called when the transport call itself raised: the queue only assumes the write", function()
			local h = harness()
			h.tr.pjlink = function() error("boom") end
			h.tr.k01 = function() error("boom") end
			h.submit("set", input_set())
			h.submit("off", power_off())
			h.c4.advance(10)
			for _, name in ipairs({ "set", "off" }) do
				local r = h.one(name)
				assert.equal("error", r.outcome, name)
				assert.is_true(r.written, name)
				assert.is_true(r.assumed, name)
				assert.equal("error", r.reason, name)
			end
			assert.same({}, h.proven)
		end)

		it("survives a callback that raises, and nothing is called after stop", function()
			local h = harness()
			h.q.ctx.proven = function() error("boom") end
			h.submit("set", input_set())
			h.c4.advance(1)
			h.tr.last().answer(REPLIED)
			h.c4.advance(5)
			assert.equal("replied", h.one("set").outcome)
			h.q.ctx.proven = function(job, r) h.proven[#h.proven + 1] = { job = job, r = r } end
			h.submit("again", input_set(INPT_32, "input_hdmi2"))
			h.c4.advance(1)
			h.q:stop()
			h.tr.last().answer(REPLIED)
			h.c4.advance(100)
			assert.same({}, h.proven)
		end)
	end)

	describe("the lost acknowledgements of the audio frames are no evidence that an op is unsupported (ARA4)", function()
		local NO_REPLY = { outcome = "no_reply", written = true }
		local function mute_key()
			return { op = "mute_key", kind = "toggle", prio = "user", changes_state = true, k01 = "mute_key" }
		end

		-- 4660 answers the standby and nothing else's step or key; a step's or the mute key's ack is lost
		local function lossy(h)
			h.tr.auto = function(c)
				if c.what == "vol_up" or c.what == "vol_down" or c.what == "mute_key" then return NO_REPLY end
				return ACK
			end
		end

		it("never marks vol_step or mute_key unsupported, however often their acks are lost with 4660 answering", function()
			assert.is_false(config.K01_AUDIO_COUNTS_TOWARD_MUTE)
			local h = harness({ config = audio_config() })
			lossy(h)
			local function go(name, job)
				h.submit(name, job)
				h.c4.advance(10)
			end
			go("s1", vol_step())
			go("s2", vol_step({ k01 = "vol_down" }))
			go("off", power_off())   -- an answer from 4660 in between
			go("s3", vol_step())
			go("s4", vol_step())
			go("m1", mute_key())
			go("off2", power_off())
			go("m2", mute_key())
			go("m3", mute_key())
			assert.same({}, h.unsupported, "no persisted marking")
			assert.same({}, h.q:unsupported())
			local calls = #h.tr.calls
			go("s5", vol_step())
			assert.equal(calls + 1, #h.tr.calls, "the step still goes to 4660")
			assert.equal("no_reply", h.one("s5").outcome)
		end)

		it("still marks them when the audio frames count toward mute (the switch says their acks are verified)", function()
			local h = harness({ config = audio_config({ K01_AUDIO_COUNTS_TOWARD_MUTE = true }) })
			lossy(h)
			h.submit("s1", vol_step())
			h.c4.advance(10)
			h.submit("off", power_off())
			h.c4.advance(10)
			h.submit("s2", vol_step())
			h.c4.advance(10)
			assert.same({ "vol_step", "k01", { ["vol_step:k01"] = true } }, h.unsupported[1])
			h.submit("s3", vol_step())
			h.c4.advance(10)
			assert.equal("unusable", h.one("s3").outcome)
		end)

		it("takes the answer to a step for an answer from 4660: it is the 'in between' of another op's lost acks", function()
			local h = harness({ config = audio_config() })
			h.tr.unusable.pjlink = { "held", "pjlink_held" }   -- the keys go to 4660 only
			h.tr.auto = function(c)
				if c.what == "key_up" then return NO_REPLY end
				return ACK
			end
			h.submit("k1", key())
			h.c4.advance(10)
			h.submit("step", vol_step())   -- answered
			h.c4.advance(10)
			h.submit("k2", key())
			h.c4.advance(10)
			assert.same({ "key", "k01", { ["key:k01"] = true } }, h.unsupported[1])
		end)

		it("keeps the rule for every other frame of 4660, whatever lossy steps are in between", function()
			local h = harness({ config = audio_config() })
			h.tr.unusable.pjlink = { "held", "pjlink_held" }
			h.tr.auto = function(c)
				if c.what == "key_up" or c.what == "vol_up" then return NO_REPLY end
				return ACK
			end
			h.submit("k1", key())
			h.c4.advance(10)
			h.submit("step", vol_step())   -- lost: neither counted nor an answer
			h.c4.advance(10)
			h.submit("k2", key())
			h.c4.advance(10)
			assert.same({}, h.unsupported, "twice in a row with no answer between")
			h.submit("off", power_off())
			h.c4.advance(10)
			h.submit("k3", key())
			h.c4.advance(10)
			assert.equal(1, #h.unsupported)
			assert.equal("key", h.unsupported[1][1])
		end)
	end)

	describe("the unverified outcome (AF21)", function()
		local UNVERIFIED = { outcome = "unverified", written = false, reason = "unverified" }

		it("ends a job at once: no fallback to the other port, no retry, its reason given", function()
			local h = harness()
			h.submit("set", input_set())
			h.c4.advance(1)
			h.tr.last().answer(UNVERIFIED)
			h.c4.advance(5)
			local r, info = h.one("set")
			assert.equal("unverified", r.outcome)
			assert.is_false(r.written)
			assert.equal("unverified", info.reason)
			assert.equal(1, info.attempts)
			assert.same({ "pjlink " .. INPT_31 }, h.tr.sent(), "4660 was not tried for an address nobody has vouched for")
			assert.same({}, h.proven)
			assert.is_true(queue.REASONS.unverified)
			h.submit("read", input_read())
			h.c4.advance(1)
			h.tr.last().answer(UNVERIFIED)
			h.c4.advance(5)
			assert.equal("unverified", h.one("read").outcome)
			assert.equal(2, #h.tr.calls, "a query is not retried either: it wrote nothing")
			assert.equal("unverified", h.results[#h.results].outcome, "on_result saw it")
		end)
	end)

	describe("the routes of the audio frame are served like the others (V52)", function()
		it("sends a volume step to 4660 only, never to PJLink, and fails when 4660 cannot take it", function()
			local h = harness({ config = audio_config() })
			h.submit("up", vol_step({ pjlink = "%1AVMT ?\r" }))
			h.c4.advance(1)
			assert.same({ "k01 vol_up" }, h.tr.sent())
			h.tr.last().answer(ACK)
			h.c4.advance(5)
			assert.equal("k01", h.one("up").server)
			assert.equal(1, #h.proven)
			h.tr.unusable.k01 = { "no reply to 3 frames in a row", "k01_mute" }
			h.submit("down", vol_step({ k01 = "vol_down", pjlink = "%1AVMT ?\r" }))
			h.c4.advance(5)
			local r, info = h.one("down")
			assert.equal("unusable", r.outcome)
			assert.equal("k01_mute", info.reason)
			assert.equal(1, #h.tr.calls, "no PJLink call: SVOL never replies and is not a second route")
		end)

		it("writes a step and the mute key at most once, even when the reply is late or lost", function()
			local h = harness({ config = audio_config() })
			local cases = {
				{ "step_lost", vol_step(), { outcome = "no_reply", written = true } },
				{ "step_late", vol_step({ k01 = "vol_down" }), { outcome = "reply_timeout", written = true } },
				{ "mute_lost", { op = "mute_key", kind = "toggle", prio = "user", changes_state = true, k01 = "mute_key" },
					{ outcome = "reply_closed", written = true } },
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
		end)

		it("sets the mute over PJLink and retries only its read, once", function()
			local h = harness({ config = audio_config() })
			h.submit("set", mute_set())
			h.c4.advance(1)
			assert.same({ "pjlink %1AVMT 21\r" }, h.tr.sent())
			h.tr.last().answer({ outcome = "reply_timeout", written = true })
			h.c4.advance(60000)
			assert.equal(1, #h.tr.calls, "an absolute setting is not retried by the queue")
			h.submit("read", { op = "mute_read", kind = "query", prio = "seq", key = "mute_read", pjlink = AVMT_Q })
			h.c4.advance(1)
			h.tr.last().answer({ outcome = "reply_timeout", written = true })
			h.c4.advance(5)
			h.tr.last().answer({ outcome = "no_reply", written = true })
			h.c4.advance(5)
			assert.equal(3, #h.tr.calls)
			assert.equal("no_reply", h.one("read").outcome)
		end)

		it("holds a mute or a step on an identity mismatch, and lets the reads through", function()
			local h = harness({ config = audio_config() })
			h.held = true
			local id, why, reason = h.submit("mute", mute_set())
			assert.is_nil(id, why)
			assert.equal("identity_held", reason)
			assert.is_nil((h.submit("step", vol_step())))
			assert.is_number(h.submit("read", { op = "mute_read", kind = "query", prio = "seq", pjlink = AVMT_Q }))
		end)

		it("takes one key at a time with the navigation keys, and refuses a kind that is not the route's", function()
			local h = harness({ config = audio_config() })
			assert.is_number(h.submit("nav", key()))
			local id, why, reason = h.submit("step", vol_step())
			assert.is_nil(id)
			assert.equal("key_in_flight", reason, why)
			assert.equal("bad_job", select(3, h.q:submit({ op = "vol_step", kind = "absolute", k01 = "vol_up" })))
			assert.equal("bad_job", select(3, h.q:submit({ op = "mute_unknown", pjlink = INPT_Q })))
		end)

		it("parks a step while an address is confirmed, and sends it once, afterwards", function()
			local h = harness({ config = audio_config() })
			h.settling = true
			assert.is_number(h.submit("step", vol_step()))
			h.c4.advance(5000)
			assert.same({}, h.tr.sent())
			h.settling = false
			h.c4.advance(300)
			assert.same({ "k01 vol_up" }, h.tr.sent())
			h.tr.last().answer(ACK)
			h.c4.advance(5)
			assert.equal("replied", h.one("step").outcome)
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

		it("parked while an address is confirmed: not one connection, then one write, and proven once", function()
			local h = harness({ real = true })
			h.settling = true
			h.submit("input", input_set(pjlink.line("INPT_SET", "32"), "input_hdmi2"))
			h.c4.advance(20000)
			assert.same({}, fake.net_record(), "no network call at all while the address settles")
			assert.equal(0, h.count("input"))
			h.settling = false
			h.c4.advance(1000)
			local r = h.one("input")
			assert.equal("replied", r.outcome)
			assert.equal("pjlink", r.server)
			assert.equal(1, h.pj:count({ server = "pjlink", kind = "rx" }), "written once, after the settle")
			assert.equal("hdmi2", h.pj:get("source"))
			assert.equal(1, #h.proven)
			assert.equal(HOST, h.proven[1].r.host)
		end)

		it("an address that is not verified: no digest, not the line, no 4660 frame, then the command goes through",
			function()
			local h = harness({ real = true, password = "TEST-PASSWORD-NOT-REAL",
				fake = { set = { ["settings.password"] = "TEST-PASSWORD-NOT-REAL" } } })
			h.verified = false
			h.submit("input", input_set(pjlink.line("INPT_SET", "33"), "input_hdmi3"))
			h.c4.advance(1000)
			local r, info = h.one("input")
			assert.equal("unverified", r.outcome)
			assert.equal("unverified", info.reason)
			-- only the harmless read reached the reader, with no digest (transport.lua, G2), and the projector refused it
			local rx = h.pj:log({ server = "pjlink", kind = "rx" })
			assert.equal(1, #rx, "one line: the harmless read")
			assert.truthy(tostring(rx[1].bytes):find("%1CLSS ?", 1, true), tostring(rx[1].bytes))
			for _, call in ipairs(h.c4.calls) do
				if call.name == "TCPClient:Write" then
					assert.equal(transport.HARMLESS, call.args[1], "no digest and not the input set")
				end
			end
			assert.equal(0, h.pj:count({ server = "k01", kind = "accept" }), "and no connection to 4660")
			assert.equal("hdmi1", h.pj:get("source"))
			assert.same({}, h.proven)
			h.verified = true
			h.submit("again", input_set(pjlink.line("INPT_SET", "33"), "input_hdmi3"))
			h.c4.advance(1000)
			assert.equal("replied", h.one("again").outcome)
			assert.equal("hdmi3", h.pj:get("source"))
			assert.equal(1, #h.proven)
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
