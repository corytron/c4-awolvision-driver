-- projector.transport: one PJLink exchange per call, one frame per call on the
-- kept 4660 link, and each server's health (docs/v1-design.md §4.6, §5.1,
-- §5.3, §6.2). The first part runs on a double of common.tcp_tx built from
-- its contract (§4.2: done once, from a 1 ms timer), so every outcome can be
-- given exactly; the last part runs the real common.tcp_tx over the fake
-- runtime's TCP client against the Lua fake projector (FP §7.5), with the
-- faults the transport exists for: the held thread, the late reply, the lost
-- reply. The codecs are B's. Placeholders only.

local fake = require("helpers.fake_c4")
local FP = require("helpers.fake_projector")
local log = require("common.log")
local md5 = require("common.md5")
local tcp_tx = require("common.tcp_tx")
local config = require("projector.config")
local pjlink = require("projector.pjlink")
local transport = require("projector.transport")
local queue = require("projector.queue")

local HOST, HOST2 = "10.0.2.160", "10.0.2.161"
local PASSWORD = "TEST-PASSWORD-NOT-REAL"
local SEED = "498e4a67"
local INPT_Q = pjlink.line("INPT_Q")
local AVMT_Q = pjlink.line("AVMT_Q")
local RCNC_UP = pjlink.line("RCNC", 0)
local INPT_31 = pjlink.line("INPT_SET", "31")

-- A double of common.tcp_tx: a run or link is driven by the spec, and every
-- callback goes out from a 1 ms timer, as the contract says.
local function tx_double(c4)
	local d = { runs = {}, links = {} }
	local function later(fn, ...)
		local args, n = { ... }, select("#", ...)
		c4:SetTimer(1, function() fn(unpack(args, 1, n)) end)
	end
	function d:exchange(spec, done)
		local run = { spec = spec, writes = {} }
		function run.finish(r)
			if run.ended then return end
			run.ended = true
			later(done, r)
		end
		function run.cancel(_, reason)
			run.cancelled = reason
			run.finish({ outcome = "cancelled", written = #run.writes > 0, msg = reason })
		end
		-- what tcp_tx does in OnRead with a greeting line
		function run.greet(raw)
			local bytes, why = spec.greeting.on_line(raw)
			if type(bytes) == "string" and bytes ~= "" then
				run.writes[#run.writes + 1] = bytes
				return bytes
			end
			if #run.writes == 0 then run.finish({ outcome = why or "error", written = false }) end
			return nil, why
		end
		function run.reply(line) run.finish({ outcome = "replied", written = true, line = line, t = { connect = 2 } }) end
		self.runs[#self.runs + 1] = run
		return run
	end
	function d:open(spec, on_open, on_closed)
		local link = { spec = spec, sent = {}, state = "connecting", closes = 0 }
		local function finish_link(why, send_outcome)
			if link.state == "ended" then return end
			local was = link.state
			link.state = "ended"
			if was == "connecting" then return later(on_open, { outcome = "cancelled", written = false, msg = why }) end
			local p = link.pending
			link.pending = nil
			if p then later(p.done, { outcome = send_outcome, written = true }) end
			later(on_closed, why)
		end
		function link.accept()
			link.state = "idle"
			later(on_open, { outcome = "connected", written = false, t = { connect = 5 } })
		end
		function link.fail(outcome)
			link.state = "ended"
			later(on_open, { outcome = outcome, written = false })
		end
		function link.is_open() return link.state == "idle" or link.state == "waiting" end
		function link.send(_, bytes, o, done)
			if link.state ~= "idle" then return later(done, { outcome = "error", written = false, msg = "not idle" }) end
			link.state = "waiting"
			link.sent[#link.sent + 1] = bytes
			link.pending = { o = o, done = done }
		end
		function link.reply(line)
			local p = link.pending
			link.pending, link.state = nil, "idle"
			later(p.done, { outcome = "replied", written = true, line = line })
		end
		function link.timeout() finish_link("reply_timeout", "reply_timeout") end
		function link.drop() finish_link("disconnected", "reply_closed") end
		function link.close(_, why)
			link.closes = link.closes + 1
			finish_link(why or "closed", "cancelled")
		end
		self.links[#self.links + 1] = link
		return link
	end
	return d
end

-- A TCP client factory that counts the driver's own live connections per port.
local function counting_clients(c4, stats)
	stats.live, stats.max = {}, {}
	return function()
		local c = c4:CreateTCPClient()
		local port, live = nil, false
		local function down()
			if live then
				live = false
				stats.live[port] = stats.live[port] - 1
			end
		end
		local connect, close, on_error, on_disc = c.Connect, c.Close, c.OnError, c.OnDisconnect
		function c.Connect(self, host, p)
			local r = connect(self, host, p)
			if r then
				port, live = tonumber(p), true
				stats.live[port] = (stats.live[port] or 0) + 1
				stats.max[port] = math.max(stats.max[port] or 0, stats.live[port])
			end
			return r
		end
		function c.Close(self, flush)
			down()
			return close(self, flush)
		end
		function c.OnError(self, fn) return on_error(self, function(...) down() return fn(...) end) end
		function c.OnDisconnect(self, fn) return on_disc(self, function(...) down() return fn(...) end) end
		return c
	end
end

local function harness(opts)
	opts = opts or {}
	local c4 = fake.install_c4()
	local h = { c4 = c4, addr = HOST, password = opts.password or "", health = {}, got = {}, stats = {} }
	if opts.no_address then h.addr = nil end
	h.cfg = opts.config and setmetatable(opts.config, { __index = config }) or config
	h.now = function() return c4.now_ms end
	h.timer = function(ms, fn)
		local t = c4:SetTimer(ms, function() fn() end)
		return { cancel = function() t:Cancel() end }
	end
	if opts.real then
		h.pj = FP.new(opts.fake or {}):attach(fake)
		h.tx = tcp_tx.new({ client = counting_clients(c4, h.stats), timer = h.timer, now = h.now, log = log,
			config = h.cfg })
	else
		h.tx = tx_double(c4)
	end
	h.tr = transport.new({
		now = h.now, timer = h.timer, log = log, config = h.cfg, tx = h.tx,
		address = function() return h.addr end, password = function() return h.password end, md5 = md5.hex,
		on_health = function(server, health, why)
			-- every health text has its key from the closed list (queue.REASONS)
			assert.is_true(queue.REASONS[health.reason] == true, "health reason " .. tostring(health.reason))
			h.health[#h.health + 1] = { server, health.state, why, health.reason }
		end,
	})
	-- each call's results, by name: h.got[name] = { result, ... }; every
	-- result that is not a success carries a reason key from the closed list
	function h.cb(name)
		h.got[name] = h.got[name] or {}
		return function(r)
			if r.outcome ~= "replied" and r.outcome ~= "connected" then
				assert.is_true(queue.REASONS[r.reason] == true, name .. ": reason " .. tostring(r.reason))
			else
				assert.is_nil(r.reason, name)
			end
			table.insert(h.got[name], r)
		end
	end
	function h.total()
		local n = 0
		for _, list in pairs(h.got) do n = n + #list end
		return n
	end
	function h.one(name)
		local list = h.got[name] or {}
		assert.equal(1, #list, "exactly one result for " .. name)
		return list[1]
	end
	return h
end

local function states(h, server)
	local out = {}
	for _, e in ipairs(h.health) do
		if e[1] == server then out[#out + 1] = e[2] end
	end
	return out
end

describe("projector.transport", function()
	local lines, real_sink

	before_each(function()
		lines = {}
		real_sink = log.sink
		log.sink = function(line) lines[#lines + 1] = line end
		log.set_debug(true)
	end)

	after_each(function()
		log.sink = real_sink
		log.set_debug(false)
		tcp_tx.invalidate()
		fake.set_net_transport(nil)
	end)

	it("sorts every outcome into answer, up, refused, silent or none (§4.1)", function()
		local e = transport.evidence
		assert.equal("answer", e({ outcome = "replied" }))
		for _, o in ipairs({ "busy", "greeting_closed", "auth_required", "auth_rejected", "no_reply", "reply_timeout",
			"reply_closed", "connected", "not_pjlink", "overflow" }) do
			assert.equal("up", e({ outcome = o }), o)
		end
		assert.equal("refused", e({ outcome = "refused" }))
		assert.equal("silent", e({ outcome = "connect_timeout" }))
		assert.equal("silent", e({ outcome = "unreachable" }))
		for _, o in ipairs({ "resting", "unusable", "cancelled", "superseded", "expired" }) do
			assert.equal("none", e({ outcome = o }), o)
		end
		assert.equal("up", e({ outcome = "error", t = { connect = 4 } }), "an error after OnConnect")
		assert.equal("none", e({ outcome = "error", t = {} }))
		assert.equal("none", e(nil))
	end)

	describe("PJLink, one line per connection (§5.1, V5)", function()
		it("never connects to TCP 4352 without a line ready to send", function()
			local h = harness()
			h.tr:pjlink(nil, { op = "input_read" }, h.cb("nil"))
			h.tr:pjlink("%1POWR 1\r", { op = "power" }, h.cb("never"))         -- V23: the codec cannot build it
			h.tr:pjlink("%1INPT ?\r%1AVMT ?\r", { op = "input_read" }, h.cb("two"))
			h.tr:pjlink("%1INPT ?", { op = "input_read" }, h.cb("no_cr"))
			assert.equal(0, h.total(), "nothing ends inside the call")
			h.c4.advance(5)
			assert.equal(0, #h.tx.runs, "no exchange, so no connection")
			for _, name in ipairs({ "nil", "never", "two", "no_cr" }) do
				local r = h.one(name)
				assert.equal("error", r.outcome, name)
				assert.is_false(r.written, name)
				assert.equal("none", transport.evidence(r), name)
			end
		end)

		it("writes the line in the callback that read the greeting, and never a second line on one connection", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
			local run = h.tx.runs[1]
			assert.equal(HOST, run.spec.host)
			assert.equal(4352, run.spec.port)
			assert.is_true(run.spec.nodelay)
			assert.is_nil(run.spec.write, "nothing is written before the greeting")
			assert.equal(config.GREETING_MS, run.spec.greeting.ms)
			assert.equal(config.REPLY_MS, run.spec.reply.ms)
			assert.equal(INPT_Q, run.greet("PJLINK 0 \r"), "the line, from inside the greeting's callback")
			assert.is_nil(run.greet("PJLINK 0 \r"), "a second greeting gets nothing")
			assert.same({ INPT_Q }, run.writes)
			run.reply("%1INPT=31\r")
			h.c4.advance(1)
			local r = h.one("read")
			assert.equal("pjlink", r.server)
			assert.equal("input_read", r.op)
			assert.equal("replied", r.outcome)
			assert.is_true(r.written)
			assert.same({ class = "1", cmd = "INPT", value = "31" }, r.reply)
			assert.equal("ok", h.tr:health("pjlink").state)
			assert.same({ "ok" }, states(h, "pjlink"))
		end)

		it("puts the digest in front of the line when the greeting asks, and never logs either", function()
			local h = harness({ password = PASSWORD })
			h.tr:pjlink(AVMT_Q, { op = "blank_read" }, h.cb("read"))
			local digest = md5.hex(SEED .. PASSWORD)
			assert.equal(digest .. AVMT_Q, h.tx.runs[1].greet("PJLINK 1 " .. SEED .. "\r"))
			h.tx.runs[1].reply("%1AVMT=10\r")
			h.c4.advance(1)
			assert.equal("replied", h.one("read").outcome)
			for _, line in ipairs(lines) do
				assert.is_nil(line:find(PASSWORD, 1, true), line)
				assert.is_nil(line:find(digest, 1, true), line)
			end
		end)

		it("ends auth_required without writing when the projector asks and no password is set, until it changes", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
			assert.is_nil(h.tx.runs[1].greet("PJLINK 1 " .. SEED .. "\r"))
			h.c4.advance(1)
			local r = h.one("read")
			assert.equal("auth_required", r.outcome)
			assert.is_false(r.written)
			assert.equal("up", transport.evidence(r))
			local ok, why = h.tr:usable("pjlink", "input_read")
			assert.is_false(ok)
			assert.truthy(why:find("asks for a PJLink password", 1, true))
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("again"))
			h.c4.advance(1)
			assert.equal("unusable", h.one("again").outcome)
			assert.equal(1, #h.tx.runs, "not contacted again")
			h.password = PASSWORD
			h.tr:password_changed()
			assert.equal("unknown", h.tr:health("pjlink").state)
			assert.is_true((h.tr:usable("pjlink", "input_read")))
		end)

		it("ends auth_rejected on PJLINK ERRA, as a greeting or after the digest", function()
			local h = harness({ password = PASSWORD })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("greeting"))
			assert.is_nil(h.tx.runs[1].greet("PJLINK ERRA\r"))
			h.c4.advance(1)
			assert.equal("auth_rejected", h.one("greeting").outcome)
			assert.is_false(h.one("greeting").written)
			h.tr:password_changed()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("digest"))
			h.tx.runs[2].greet("PJLINK 1 " .. SEED .. "\r")
			h.tx.runs[2].reply("PJLINK ERRA\r")
			h.c4.advance(1)
			local r = h.one("digest")
			assert.equal("auth_rejected", r.outcome)
			assert.is_true(r.written)
			local ok, why = h.tr:usable("pjlink")
			assert.is_false(ok)
			assert.truthy(why:find("rejected the PJLink password", 1, true))
		end)

		it("ends not_pjlink on a greeting that is not PJLink's, and keeps off it until the address changes", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
			assert.is_nil(h.tx.runs[1].greet("SSH-2.0-OpenSSH_9.6\r"))
			h.c4.advance(1)
			assert.equal("not_pjlink", h.one("read").outcome)
			assert.is_false((h.tr:usable("pjlink")))
			h.addr = HOST2
			assert.is_true((h.tr:usable("pjlink")))
			assert.equal("unknown", h.tr:health("pjlink").state)
		end)

		it("passes no_reply (closed after the line) and reply_timeout through, written", function()
			local h = harness()
			h.tr:pjlink(RCNC_UP, { op = "key" }, h.cb("closed"))
			h.tx.runs[1].greet("PJLINK 0 \r")
			h.tx.runs[1].finish({ outcome = "no_reply", written = true })
			h.c4.advance(1)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("late"))
			h.tx.runs[2].greet("PJLINK 0 \r")
			h.tx.runs[2].finish({ outcome = "reply_timeout", written = true })
			h.c4.advance(1)
			assert.equal("no_reply", h.one("closed").outcome)
			assert.equal("reply_timeout", h.one("late").outcome)
			assert.is_true(h.one("closed").written and h.one("late").written)
		end)

		it("gives RCNC KEY_REPLY_MS, other lines REPLY_MS, and the caller's reply_ms first", function()
			local h = harness({ config = { KEY_REPLY_MS = 7000 } })
			h.tr:pjlink(RCNC_UP, { op = "key" }, h.cb("key"))
			assert.equal(7000, h.tx.runs[1].spec.reply.ms)
			h.tx.runs[1].finish({ outcome = "busy", written = false })
			h.c4.advance(1)
			h.tr:pjlink(INPT_Q, { op = "input_read", reply_ms = 1234 }, h.cb("read"))
			assert.equal(1234, h.tx.runs[2].spec.reply.ms)
		end)

		it("never opens two connections of its own to one server: a second call while one is in flight", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("first"))
			h.tr:pjlink(AVMT_Q, { op = "blank_read" }, h.cb("second"))
			h.c4.advance(1)
			assert.equal(1, #h.tx.runs)
			local r = h.one("second")
			assert.equal("unusable", r.outcome)
			assert.is_false(r.written)
			assert.truthy(r.msg:find("in flight", 1, true))
			h.tx.runs[1].greet("PJLINK 0 \r")
			h.tx.runs[1].reply("%1INPT=32\r")
			h.c4.advance(1)
			assert.equal("replied", h.one("first").outcome)
			h.tr:pjlink(AVMT_Q, { op = "blank_read" }, h.cb("third"))
			assert.equal(2, #h.tx.runs, "the next one once the first ended")
		end)

		it("rests after PJLINK_BUSY_LIMIT busy greetings in a row, one try after each rest, doubling to the cap", function()
			local h = harness()
			local function busy()
				h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("busy"))
				h.tx.runs[#h.tx.runs].finish({ outcome = "busy", written = false })
				h.c4.advance(1)
			end
			busy()
			assert.equal("busy", h.tr:health("pjlink").state)
			assert.is_true((h.tr:usable("pjlink")), "busy is still usable: one more starts the rest")
			busy()
			local hl = h.tr:health("pjlink")
			assert.equal("resting", hl.state)
			assert.equal(h.c4.now_ms + config.PJLINK_REST_MS, hl.rest_until)
			local ok, why = h.tr:usable("pjlink")
			assert.is_false(ok)
			assert.truthy(why:find("holds PJLink", 1, true))
			local runs = #h.tx.runs
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("rest"))
			h.c4.advance(1)
			assert.equal("resting", h.one("rest").outcome)
			assert.equal(runs, #h.tx.runs, "a resting server is not contacted")
			local rests = {}
			for _ = 1, 5 do
				h.c4.advance(h.tr:health("pjlink").rest_until - h.c4.now_ms)
				assert.equal("busy", h.tr:health("pjlink").state, "the rest's end: one try")
				busy()
				local now_h = h.tr:health("pjlink")
				assert.equal("resting", now_h.state, "one busy after a rest starts the next")
				rests[#rests + 1] = now_h.rest_until - h.c4.now_ms
			end
			assert.same({ 60000, 120000, 240000, 300000, 300000 }, rests)
			h.c4.advance(300000)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("ok"))
			h.tx.runs[#h.tx.runs].greet("PJLINK 0 \r")
			h.tx.runs[#h.tx.runs].reply("%1INPT=31\r")
			h.c4.advance(1)
			assert.equal("ok", h.tr:health("pjlink").state)
			busy()
			busy()
			assert.equal(h.c4.now_ms + config.PJLINK_REST_MS, h.tr:health("pjlink").rest_until,
				"an answer starts the rests over")
		end)

		it("calls PJLink off when it refuses beyond BOOT_WINDOW_MS while 4660 answers, and tries it once a period", function()
			local h = harness()
			h.tr:probe(h.cb("probe"))
			h.tx.links[1].accept()
			h.c4.advance(1)
			local function refused()
				h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("refused"))
				h.tx.runs[#h.tx.runs].finish({ outcome = "refused", written = false })
				h.c4.advance(1)
			end
			refused()
			assert.equal("refused", h.tr:health("pjlink").state)
			assert.is_true((h.tr:usable("pjlink")))
			h.c4.advance(config.BOOT_WINDOW_MS)
			refused()
			assert.equal("off", h.tr:health("pjlink").state)
			local ok, why = h.tr:usable("pjlink")
			assert.is_false(ok)
			assert.truthy(why:find("switched off", 1, true))
			h.c4.advance(config.PJLINK_OFF_RETRY_MS)
			assert.is_true((h.tr:usable("pjlink")), "one try every PJLINK_OFF_RETRY_MS")
			refused()
			assert.equal("off", h.tr:health("pjlink").state)
			assert.is_false((h.tr:usable("pjlink")))
			h.c4.advance(config.PJLINK_OFF_RETRY_MS)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("back"))
			h.tx.runs[#h.tx.runs].greet("PJLINK 0 \r")
			h.tx.runs[#h.tx.runs].reply("%1INPT=31\r")
			h.c4.advance(1)
			assert.equal("ok", h.tr:health("pjlink").state, "an answer ends off")
		end)

		it("(AC3 1) calls PJLink occupied while its own exchange waits past GREETING_SLOW_MS for a greeting", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("stuck"))
			h.c4.advance(config.GREETING_SLOW_MS)
			assert.is_true((h.tr:usable("pjlink", "input_set")), "an idle projector greets at once: not yet")
			h.c4.advance(1)
			local ok, why, reason = h.tr:usable("pjlink", "input_set")
			assert.is_false(ok)
			assert.equal("pjlink_slow", reason)
			assert.truthy(why:find("holds PJLink", 1, true), why)
			assert.is_true((h.tr:usable("k01", "input_set")), "4660 stays usable")
			assert.equal("unknown", h.tr:health("pjlink").state, "a wait is not an outcome: health is unchanged")
			-- the read in flight runs on: its greeting ends the occupation, its deadline its exchange
			assert.equal(INPT_Q, h.tx.runs[1].greet("PJLINK 0 \r"))
			assert.is_true((h.tr:usable("pjlink", "input_set")))
			h.tx.runs[1].reply("%1INPT=31\r")
			h.c4.advance(1)
			assert.equal("replied", h.one("stuck").outcome)
			-- a busy greeting deadline ends it too
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("busy"))
			h.c4.advance(config.GREETING_SLOW_MS + 1)
			assert.equal("pjlink_slow", select(3, h.tr:usable("pjlink")))
			h.tx.runs[2].finish({ outcome = "busy", written = false })
			h.c4.advance(1)
			assert.equal("busy", h.one("busy").outcome)
			assert.is_true((h.tr:usable("pjlink")), "busy once is still usable")
		end)

		it("(AC3 4) opens no second connection to 4352 while its own waits for a greeting; 4660 goes on beside", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("stuck"))
			h.c4.advance(config.GREETING_SLOW_MS + 1)
			h.tr:pjlink(INPT_31, { op = "input_set" }, h.cb("second"))
			h.tr:k01("input_hdmi1", { op = "input_set" }, h.cb("beside"))
			h.tx.links[1].accept()
			h.c4.advance(1)
			h.tx.links[1].reply("k01y\r")
			h.c4.advance(1)
			assert.equal(1, #h.tx.runs, "one connection to 4352")
			assert.equal("in_flight", h.one("second").reason)
			assert.is_false(h.one("second").written)
			assert.equal("replied", h.one("beside").outcome, "a 4660 frame while the PJLink read waits")
			assert.equal(0, #(h.got.stuck or {}), "the stuck read still waits")
		end)

		it("keeps refused and silent usable, and leaves both on an answer", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, {}, h.cb("a"))
			h.tx.runs[1].finish({ outcome = "connect_timeout", written = false })
			h.c4.advance(1)
			assert.equal("silent", h.tr:health("pjlink").state)
			assert.is_true((h.tr:usable("pjlink")))
			assert.equal("silent", transport.evidence(h.one("a")))
		end)
	end)

	describe("the 4660 link (§5.3, V6)", function()
		it("is opened by a probe and kept: the next frame goes on it with no new connect", function()
			local h = harness()
			h.tr:probe(h.cb("probe"))
			local link = h.tx.links[1]
			assert.equal(4660, link.spec.port)
			assert.equal(config.PROBE_CONNECT_MS, link.spec.connect_ms)
			assert.is_true(link.spec.nodelay)
			link.accept()
			h.c4.advance(1)
			local r = h.one("probe")
			assert.equal("connected", r.outcome)
			assert.equal("k01", r.server)
			assert.equal("probe", r.op)
			assert.equal("up", transport.evidence(r))
			h.tr:probe(h.cb("kept"))
			h.c4.advance(1)
			assert.equal("connected", h.one("kept").outcome)
			assert.is_true(h.one("kept").kept)
			h.tr:k01("key_up", { op = "key" }, h.cb("key"))
			assert.equal(1, #h.tx.links, "no new connection")
			assert.same({ "k01sU000\r" }, link.sent)
			assert.equal(config.KEY_REPLY_MS, link.pending.o.ms)
			link.reply("k01y\r")
			h.c4.advance(1)
			assert.same({ ack = true }, h.one("key").reply)
			h.tr:k01("input_hdmi2", { op = "input_set" }, h.cb("input"))
			assert.equal(config.K01_REPLY_MS, link.pending.o.ms)
			link.reply("k01y\r")
			h.c4.advance(1)
			assert.equal("ok", h.tr:health("k01").state)
		end)

		it("sends one frame at a time: a second while one waits is refused, never written", function()
			local h = harness()
			h.tr:k01("key_up", { op = "key" }, h.cb("first"))
			h.tr:k01("key_down", { op = "key" }, h.cb("connecting"))
			h.tx.links[1].accept()
			h.c4.advance(1)
			h.tr:k01("key_down", { op = "key" }, h.cb("waiting"))
			h.tr:probe(h.cb("probe"))
			h.c4.advance(1)
			assert.same({ "k01sU000\r" }, h.tx.links[1].sent)
			for _, name in ipairs({ "connecting", "waiting", "probe" }) do
				assert.equal("unusable", h.one(name).outcome, name)
				assert.is_false(h.one(name).written, name)
			end
			assert.equal(1, #h.tx.links, "never two connections to 4660")
		end)

		it("closes after a reply deadline (no_reply, written) and sends the next frame on a new connection", function()
			local h = harness()
			h.tr:k01("power_off", { op = "power_off" }, h.cb("off"))
			h.tx.links[1].accept()
			h.c4.advance(1)
			h.tx.links[1].timeout()
			h.c4.advance(1)
			local r = h.one("off")
			assert.equal("no_reply", r.outcome)
			assert.is_true(r.written)
			assert.equal("up", transport.evidence(r))
			h.tr:k01("key_back", { op = "key" }, h.cb("next"))
			assert.equal(2, #h.tx.links, "a new connection")
			assert.same({}, h.tx.links[2].sent, "nothing before the connect")
			h.tx.links[2].accept()
			h.c4.advance(1)
			assert.same({ "k01sU007\r" }, h.tx.links[2].sent)
		end)

		it("closes the link on k01_close and on an address change; a pending connect ends cancelled", function()
			local h = harness()
			h.tr:probe(h.cb("probe"))
			h.tx.links[1].accept()
			h.c4.advance(1)
			h.tr:k01_close("the projector went off")
			assert.equal(1, h.tx.links[1].closes)
			h.tr:k01("key_up", { op = "key" }, h.cb("pending"))
			h.tr:k01_close("address cleared")
			h.c4.advance(5)
			assert.equal("cancelled", h.one("pending").outcome)
			assert.is_false(h.one("pending").written)
			h.tr:probe(h.cb("again"))
			h.tx.links[3].accept()
			h.c4.advance(1)
			h.addr = HOST2
			h.tr:probe(h.cb("moved"))
			assert.equal(1, h.tx.links[3].closes, "the old address's link closed")
			assert.equal(HOST2, h.tx.links[4].spec.host)
			assert.same({ "unknown" }, { h.tr:health("k01").state })
		end)

		it("opens one connection per frame with K01_KEEP off", function()
			local h = harness({ config = { K01_KEEP = false } })
			h.tr:k01("key_up", { op = "key" }, h.cb("a"))
			h.tx.links[1].accept()
			h.c4.advance(1)
			h.tx.links[1].reply("k01y\r")
			h.c4.advance(1)
			assert.equal(1, h.tx.links[1].closes)
			h.tr:probe(h.cb("p"))
			h.tx.links[2].accept()
			h.c4.advance(1)
			assert.equal(1, h.tx.links[2].closes)
			assert.equal("connected", h.one("p").outcome)
		end)

		it("refuses a frame the codec does not build, with no connect", function()
			local h = harness()
			h.tr:k01("key_202", { op = "key" }, h.cb("never"))
			h.tr:k01(nil, { op = "key" }, h.cb("nil"))
			h.c4.advance(1)
			assert.equal(0, #h.tx.links)
			assert.equal("error", h.one("never").outcome)
			assert.equal("error", h.one("nil").outcome)
		end)

		it("passes a failed connect through unwritten, and calls 4660 refused or silent", function()
			local h = harness()
			h.tr:k01("power_off", { op = "power_off" }, h.cb("refused"))
			h.tx.links[1].fail("refused")
			h.c4.advance(1)
			assert.equal("refused", h.one("refused").outcome)
			assert.is_false(h.one("refused").written)
			assert.equal("refused", h.tr:health("k01").state)
			h.tr:probe(h.cb("silent"))
			h.tx.links[2].fail("connect_timeout")
			h.c4.advance(1)
			assert.equal("silent", h.tr:health("k01").state)
		end)

		it("calls 4660 mute after K01_MUTE_LIMIT lost replies over a minute; probes pass, one frame a minute", function()
			local h = harness()
			local function lost(id)
				h.tr:k01(id, { op = "key" }, h.cb("lost"))
				local link = h.tx.links[#h.tx.links]
				link.accept()
				h.c4.advance(1)
				link.timeout()
				h.c4.advance(1)
			end
			lost("key_up")
			lost("key_up")
			lost("key_up")
			assert.not_equal("mute", h.tr:health("k01").state, "three within a few seconds are not a minute")
			h.c4.advance(60000)
			lost("key_up")
			assert.equal("mute", h.tr:health("k01").state)
			local ok, why = h.tr:usable("k01", "key")
			assert.is_false(ok)
			assert.truthy(why:find("no reply", 1, true))
			assert.is_true((h.tr:usable("k01", "probe")), "a probe sends no frame")
			h.c4.advance(60000)
			assert.is_true((h.tr:usable("k01", "key")), "one more frame a minute later")
			h.tr:k01("key_up", { op = "key" }, h.cb("answered"))
			assert.is_false((h.tr:usable("k01", "key")))
			h.tx.links[#h.tx.links].accept()
			h.c4.advance(1)
			h.tx.links[#h.tx.links].reply("k01n\r")
			h.c4.advance(1)
			assert.equal("ok", h.tr:health("k01").state, "an answer ends mute")
		end)
	end)

	describe("reasons", function()
		it("gives every why a stable key from the closed list: results, usable and health", function()
			for key in pairs(transport.REASONS) do
				assert.is_true(queue.REASONS[key], "transport key " .. key .. " is in queue.REASONS")
			end
			local h = harness({ no_address = true })
			assert.same({ false, "no address", "address_unset" }, { h.tr:usable("pjlink") })
			h.tr:pjlink(INPT_Q, {}, h.cb("unset"))
			h.c4.advance(1)
			assert.equal("address_unset", h.one("unset").reason)
			h.addr = HOST
			assert.equal("not_contacted", h.tr:health("pjlink").reason)
			h.tr:pjlink("%1POWR 1\r", {}, h.cb("never"))
			h.tr:k01("key_202", {}, h.cb("never_k01"))
			h.tr:pjlink(INPT_Q, {}, h.cb("first"))
			h.tr:pjlink(AVMT_Q, {}, h.cb("in_flight"))
			h.c4.advance(1)
			assert.equal("never_send", h.one("never").reason)
			assert.equal("never_send", h.one("never_k01").reason)
			assert.equal("in_flight", h.one("in_flight").reason)
			-- busy, then the rest: pjlink_held everywhere
			h.tx.runs[1].finish({ outcome = "busy", written = false })
			h.c4.advance(1)
			assert.equal("pjlink_held", h.one("first").reason)
			assert.equal("pjlink_held", h.tr:health("pjlink").reason)
			h.tr:pjlink(INPT_Q, {}, h.cb("second"))
			h.tx.runs[2].finish({ outcome = "busy", written = false })
			h.c4.advance(1)
			local ok, why, reason = h.tr:usable("pjlink")
			assert.is_false(ok)
			assert.truthy(why:find("holds PJLink", 1, true), "the text is unchanged")
			assert.equal("pjlink_held", reason)
			h.tr:pjlink(INPT_Q, {}, h.cb("resting"))
			h.c4.advance(1)
			assert.equal("resting", h.one("resting").outcome)
			assert.equal("pjlink_held", h.one("resting").reason)
			-- each outcome's key
			local keys = {
				refused = "refused", connect_timeout = "unreachable", unreachable = "unreachable",
				greeting_closed = "closed", no_reply = "no_reply", reply_timeout = "no_reply", reply_closed = "no_reply",
				overflow = "bad_reply", error = "error", cancelled = "cancelled",
			}
			for outcome, key in pairs(keys) do
				local hh = harness()
				hh.tr:pjlink(INPT_Q, {}, hh.cb(outcome))
				hh.tx.runs[1].finish({ outcome = outcome, written = false })
				hh.c4.advance(1)
				assert.equal(key, hh.one(outcome).reason, outcome)
			end
			-- the greeting's verdicts and an unreadable reply
			local hp = harness()
			hp.tr:pjlink(INPT_Q, {}, hp.cb("required"))
			hp.tx.runs[1].greet("PJLINK 1 " .. SEED .. "\r")
			hp.c4.advance(1)
			assert.equal("pjlink_password_required", hp.one("required").reason)
			assert.equal("pjlink_password_required", select(3, hp.tr:usable("pjlink")))
			hp.password = PASSWORD
			hp.tr:password_changed()
			hp.tr:pjlink(INPT_Q, {}, hp.cb("rejected"))
			hp.tx.runs[2].greet("PJLINK ERRA\r")
			hp.c4.advance(1)
			assert.equal("pjlink_password_rejected", hp.one("rejected").reason)
			assert.equal("pjlink_password_rejected", hp.tr:health("pjlink").reason)
			local hn = harness()
			hn.tr:pjlink(INPT_Q, {}, hn.cb("not"))
			hn.tx.runs[1].greet("HELLO\r")
			hn.tr:k01("key_up", {}, hn.cb("garbled"))
			hn.tx.links[1].accept()
			hn.c4.advance(1)
			hn.tx.links[1].reply("k01x\r")
			hn.c4.advance(1)
			assert.equal("not_pjlink", hn.one("not").reason)
			assert.equal("not_pjlink", select(3, hn.tr:usable("pjlink")))
			assert.equal("bad_reply", hn.one("garbled").reason)
			-- the watchdog, a cancelled connect, stop
			local hw = harness()
			hw.tr:pjlink(INPT_Q, {}, hw.cb("silent"))
			hw.tr:k01("key_up", {}, hw.cb("closed"))
			hw.tr:k01_close("gone")
			hw.c4.advance(20000)
			assert.equal("no_result", hw.one("silent").reason)
			assert.equal("cancelled", hw.one("closed").reason)
			hw.tr:stop()
			assert.same({ false, "stopped", "stopped" }, { hw.tr:usable("k01") })
		end)

		it("keys the PJLink off and 4660 mute states", function()
			local h = harness()
			h.tr:probe(h.cb("probe"))
			h.tx.links[1].accept()
			h.c4.advance(1)
			for _ = 1, 2 do
				h.tr:pjlink(INPT_Q, {}, h.cb("refused"))
				h.tx.runs[#h.tx.runs].finish({ outcome = "refused", written = false })
				h.c4.advance(config.BOOT_WINDOW_MS)
			end
			assert.equal("off", h.tr:health("pjlink").state)
			assert.equal("pjlink_off", h.tr:health("pjlink").reason)
			assert.equal("pjlink_off", select(3, h.tr:usable("pjlink")))
			local hm = harness()
			for i = 1, 4 do
				if i == 4 then hm.c4.advance(60000) end
				hm.tr:k01("key_up", {}, hm.cb("lost"))
				hm.tx.links[i].accept()
				hm.c4.advance(1)
				hm.tx.links[i].timeout()
				hm.c4.advance(1)
			end
			assert.equal("mute", hm.tr:health("k01").state)
			assert.equal("k01_mute", hm.tr:health("k01").reason)
			assert.equal("k01_mute", select(3, hm.tr:usable("k01", "key")))
			hm.tr:k01("key_up", {}, hm.cb("muted"))
			hm.c4.advance(1)
			assert.equal("k01_mute", hm.one("muted").reason)
			hm.c4.advance(60000)
			hm.tr:k01("key_up", {}, hm.cb("answered"))
			hm.tx.links[#hm.tx.links].accept()
			hm.c4.advance(1)
			hm.tx.links[#hm.tx.links].reply("k01y\r")
			hm.c4.advance(1)
			assert.equal("answered", hm.tr:health("k01").reason)
		end)
	end)

	describe("lifecycle", function()
		it("sends nothing while the address is unset", function()
			local h = harness({ no_address = true })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("pj"))
			h.tr:k01("key_up", { op = "key" }, h.cb("k"))
			h.tr:probe(h.cb("probe"))
			h.c4.advance(5)
			assert.equal(0, #h.tx.runs)
			assert.equal(0, #h.tx.links)
			for _, name in ipairs({ "pj", "k", "probe" }) do
				assert.equal("unusable", h.one(name).outcome)
				assert.equal("no address", h.one(name).msg)
			end
			assert.same({ false, "no address", "address_unset" }, { h.tr:usable("pjlink") })
			h.addr = HOST
			h.tr:probe(h.cb("now"))
			assert.equal(1, #h.tx.links)
		end)

		it("ends every call in exactly one outcome: a call tcp_tx never answers ends by the watchdog", function()
			local h = harness()
			h.tr:pjlink(RCNC_UP, { op = "key" }, h.cb("greeted"))
			h.tx.runs[1].greet("PJLINK 0 \r")
			h.c4.advance(config.CONNECT_MS + config.GREETING_MS + config.KEY_REPLY_MS + 5000)
			local r = h.one("greeted")
			assert.equal("error", r.outcome)
			assert.is_true(r.written, "the line was handed over: it may have run")
			assert.equal("no result", h.tx.runs[1].cancelled)
			h.tr:k01("power_off", { op = "power_off" }, h.cb("connecting"))
			h.c4.advance(config.CONNECT_MS + config.K01_REPLY_MS + 5000)
			assert.equal("error", h.one("connecting").outcome)
			assert.is_false(h.one("connecting").written, "nothing was handed over")
			-- the late answers change nothing
			h.tx.runs[1].reply("%2RCNC=OK\r")
			h.tx.links[1].accept()
			h.c4.advance(10)
			assert.equal(1, #h.got.greeted)
			assert.equal(1, #h.got.connecting)
		end)

		it("after stop no callback acts and nothing more is sent", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("run"))
			h.tr:k01("key_up", { op = "key" }, h.cb("link"))
			h.tr:pjlink(AVMT_Q, {}, h.cb("refused"))
			h.tr:stop()
			assert.equal("stopped", h.tx.runs[1].cancelled)
			assert.equal(1, h.tx.links[1].closes)
			h.tx.runs[1].greet("PJLINK 0 \r")
			h.tx.links[1].accept()
			h.c4.advance(60000)
			assert.equal(0, h.total())
			assert.same({}, h.tx.runs[1].writes, "the greeting after stop writes nothing")
			h.tr:pjlink(INPT_Q, {}, h.cb("after"))
			h.tr:probe(h.cb("after"))
			h.c4.advance(10)
			assert.equal(1, #h.tx.runs)
			assert.equal(1, #h.tx.links)
			assert.equal(0, h.total())
		end)

		it("resets both servers to unknown when the address changes", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, {}, h.cb("a"))
			h.tx.runs[1].finish({ outcome = "busy", written = false })
			h.tr:probe(h.cb("b"))
			h.tx.links[1].fail("refused")
			h.c4.advance(1)
			assert.equal("busy", h.tr:health("pjlink").state)
			assert.equal("refused", h.tr:health("k01").state)
			h.addr = HOST2
			assert.equal("unknown", h.tr:health("pjlink").state)
			assert.equal("unknown", h.tr:health("k01").state)
		end)
	end)

	describe("over common.tcp_tx and the Lua fake projector (FP §7.5)", function()
		it("reads the input: one connection, the greeting read and the line written at once, one line", function()
			local h = harness({ real = true })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
			h.c4.advance(100)
			local r = h.one("read")
			assert.equal("replied", r.outcome)
			assert.equal("31", r.reply.value)
			assert.equal(1, h.pj:count({ server = "pjlink", kind = "accept" }))
			assert.equal(1, h.pj:count({ server = "pjlink", kind = "rx" }))
			assert.equal(0, h.pj:count({ server = "pjlink", kind = "rx", verdict = "discarded" }))
		end)

		it("authenticates with the digest when the projector has a password", function()
			local h = harness({ real = true, password = PASSWORD, fake = { set = { ["settings.password"] = PASSWORD } } })
			h.tr:pjlink(pjlink.line("INPT_SET", "33"), { op = "input_set" }, h.cb("set"))
			h.c4.advance(100)
			assert.equal("replied", h.one("set").outcome)
			assert.equal("OK", h.one("set").reply.value)
			assert.equal("hdmi3", h.pj:get("source"))
			h.password = PASSWORD:reverse()   -- a wrong one, built at run time
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("wrong"))
			h.c4.advance(100)
			assert.equal("auth_rejected", h.one("wrong").outcome)
			assert.equal("auth_rejected", h.tr:health("pjlink").state)
		end)

		it("the held thread: busy at GREETING_MS, then rests; never more than one abandoned connection a rest", function()
			local h = harness({ real = true })
			h.pj:fault("holder", { hold_s = 30 })
			h.c4.advance(10)
			local start = h.c4.now_ms
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("poll"))
			h.c4.advance(config.GREETING_MS + 50)
			local r = h.one("poll")
			assert.equal("busy", r.outcome)
			assert.is_false(r.written)
			assert.equal("up", transport.evidence(r))
			assert.is_true(h.c4.now_ms - start < 5000, "busy within the greeting deadline")
			-- ten minutes of a caller asking every 2 s whenever PJLink is usable
			local asked, rests = 1, 0
			for _ = 1, 300 do
				if h.tr:usable("pjlink") and #h.got.poll == asked then
					asked = asked + 1
					h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("poll"))
				end
				h.c4.advance(2000)
			end
			h.c4.advance(config.GREETING_MS + 50)
			for _, e in ipairs(h.health) do
				if e[1] == "pjlink" and e[2] == "resting" then rests = rests + 1 end
			end
			assert.equal(asked, #h.got.poll)
			for _, res in ipairs(h.got.poll) do assert.equal("busy", res.outcome) end
			assert.is_true(rests >= 4, "rests: " .. rests)
			assert.equal(rests + 1, asked, "two busy start the first rest, then one try after each")
			local connects = 0
			for _, rec in ipairs(fake.net_record()) do
				if rec.op == "tcp_connect" and rec.args[1].port == 4352 then connects = connects + 1 end
			end
			assert.equal(asked, connects, "one connection per try, none without a line in hand")
			assert.equal(1, h.stats.max[4352], "never two of its own at once")
			assert.equal(0, h.pj:count({ server = "pjlink", kind = "rx" }), "nothing reached the held thread")
		end)

		it("a late 4660 reply after the deadline is never taken for the next frame's", function()
			local h = harness({ real = true })
			h.pj:fault("reply_delay", { server = "k01", match = "key_up", ms = 8000, count = 1 })
			h.tr:k01("key_up", { op = "key" }, h.cb("late"))
			h.c4.advance(config.KEY_REPLY_MS + 100)
			local r = h.one("late")
			assert.equal("no_reply", r.outcome)
			assert.is_true(r.written)
			h.tr:k01("key_down", { op = "key" }, h.cb("next"))
			h.c4.advance(10000)
			assert.equal("replied", h.one("next").outcome)
			assert.same({ ack = true }, h.one("next").reply)
			assert.equal(2, h.pj:count({ server = "k01", kind = "accept" }), "the next frame on a new connection")
			assert.equal(1, h.pj:count({ server = "k01", kind = "rx", frame = "key_up" }), "key_up written once")
			assert.equal(0, h.pj:count({ server = "k01", kind = "rx", verdict = "unmatched" }))
			assert.equal(1, h.stats.max[4660])
		end)

		it("a lost reply: written once, no_reply, and the link reopened for the next frame", function()
			local h = harness({ real = true })
			h.pj:fault("lose_reply", { server = "k01", match = "key_back", ["then"] = "keep", count = 1 })
			h.tr:k01("key_back", { op = "key" }, h.cb("lost"))
			h.c4.advance(config.KEY_REPLY_MS + 100)
			assert.equal("no_reply", h.one("lost").outcome)
			assert.is_true(h.one("lost").written)
			h.tr:k01("key_menu", { op = "key" }, h.cb("next"))
			h.c4.advance(100)
			assert.equal("replied", h.one("next").outcome)
			assert.equal(2, h.pj:count({ server = "k01", kind = "accept" }))
			assert.equal(1, h.pj:count({ server = "k01", kind = "rx", frame = "key_back" }))
			assert.equal(0, h.pj:count({ server = "k01", kind = "rx", verdict = "unmatched" }))
		end)

		it("the 4660 standby whose reply is lost is written once; the projector's going dark ends the link", function()
			local h = harness({ real = true })
			h.pj:fault("lose_reply", { server = "k01", match = "power_off", ["then"] = "keep", count = 1 })
			h.tr:k01("power_off", { op = "power_off" }, h.cb("off"))
			h.c4.advance(config.K01_REPLY_MS + 100)
			local r = h.one("off")
			assert.is_true(r.outcome == "no_reply" or r.outcome == "reply_closed", r.outcome)
			assert.is_true(r.written)
			assert.equal(1, h.pj:count({ server = "k01", kind = "rx", frame = "power_off" }))
			assert.equal("standby", h.pj:get("power"))
		end)

		it("a PJLink line whose reply is lost ends no_reply, written once", function()
			local h = harness({ real = true })
			h.pj:fault("lose_reply", { server = "pjlink", match = "RCNC", ["then"] = "fin", count = 1 })
			h.tr:pjlink(RCNC_UP, { op = "key" }, h.cb("key"))
			h.c4.advance(config.KEY_REPLY_MS + 100)
			assert.equal("no_reply", h.one("key").outcome)
			assert.is_true(h.one("key").written)
			assert.equal(1, h.pj:count({ server = "pjlink", kind = "rx", cmd = "RCNC 0" }))
		end)

		it("a probe opens the kept link; frames follow on it, one write each", function()
			local h = harness({ real = true })
			h.tr:probe(h.cb("probe"))
			h.c4.advance(50)
			assert.equal("connected", h.one("probe").outcome)
			for i, id in ipairs({ "key_up", "key_down", "key_settings", "key_back" }) do
				h.tr:k01(id, { op = "key" }, h.cb("k" .. i))
				h.c4.advance(50)
				assert.equal("replied", h.one("k" .. i).outcome, id)
			end
			assert.equal(1, h.pj:count({ server = "k01", kind = "accept" }))
			assert.equal(4, h.pj:count({ server = "k01", kind = "rx", verdict = "ok" }))
			assert.equal(0, h.pj:count({ server = "k01", kind = "rx", verdict = "unmatched" }))
		end)
	end)
end)
