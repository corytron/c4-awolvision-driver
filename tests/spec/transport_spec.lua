-- projector.transport: one PJLink exchange per call, one frame per call on the
-- kept 4660 link, and each server's health (docs/v1-design.md §4.6, §5.1,
-- §5.3, §6.2). The first part runs on a double of common.tcp_tx built from
-- its contract (§4.2: done once, from a 1 ms timer), so every outcome can be
-- given exactly; the last part runs the real common.tcp_tx over the fake
-- runtime's TCP client against the Lua fake projector (FP §7.5), with the
-- faults the transport exists for: the held thread, the late reply, the lost
-- reply. The codecs are B's. Placeholders only.
--
-- Amended 2026-12-03 (V46, V49, V52, V53): pjlink_at (a host that is not the
-- bound address), the digest gate ctx.verified, result.host, the separate
-- counter of the new 4660 frames' no_reply (ARA4) and health.lua, which holds
-- the table of section 6.2 since the seam of V61 (this file's older tests run
-- unchanged against it).

local fake = require("helpers.fake_c4")
local FP = require("helpers.fake_projector")
local log = require("common.log")
local md5 = require("common.md5")
local tcp_tx = require("common.tcp_tx")
local config = require("projector.config")
local pjlink = require("projector.pjlink")
local transport = require("projector.transport")
local queue = require("projector.queue")

local k01 = require("projector.k01")
local health_mod = require("projector.health")

local HOST, HOST2, HOST3 = "10.0.2.160", "10.0.2.161", "10.0.2.162"
local PASSWORD = "TEST-PASSWORD-NOT-REAL"
local SEED = "498e4a67"
local INPT_Q = pjlink.line("INPT_Q")
local AVMT_Q = pjlink.line("AVMT_Q")
-- the reads pjlink_at may send (AF21): the three standard queries
local AT_Q = pjlink.line("CLSS_Q")
local SVER_AT = pjlink.line("SVER_Q")
local RCNC_UP = pjlink.line("RCNC", 0)
local INPT_31 = pjlink.line("INPT_SET", "31")

-- The frames of the audio frame (V52): the volume steps and the mute key. projector.k01 builds them once
-- agent P7's change is in; until then (and only then) the spec lends the codec their bytes, so that the
-- transport's counter is tested either way. Returns the function that puts the codec back.
local AUDIO_BYTES = { vol_up = "k01sP201\r", vol_down = "k01sP200\r", mute_key = "k01sU009\r" }
local function lend_audio_frames()
	local frame, allowed = k01.frame, k01.allowed
	if frame("vol_up") ~= nil then return function() end end
	k01.frame = function(id) return AUDIO_BYTES[id] or frame(id) end
	k01.allowed = function(bytes)
		for id, b in pairs(AUDIO_BYTES) do
			if b == bytes then return id end
		end
		return allowed(bytes)
	end
	return function() k01.frame, k01.allowed = frame, allowed end
end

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

-- Controller clients the spec drives by hand (API 14_lua_tcp_client), for the timing of G1 over the real
-- common.tcp_tx: each records the callbacks tcp_tx sets, the reader it reads with and what is written; its connect
-- stays pending until the spec calls connect(). A Close of a pending connect is confirmed by OnError opts.cancel_ms
-- (1) later (_2-Close.md; HOUSE, the Hue project's sweep on OS 3.4.2), or never when opts.confirm_cancel is false;
-- opts.close_raises: Close raises after it has taken effect. A Write on a client that is not connected raises (after
-- Close no data can be written, _2-Close.md); tries counts every Write call. opts.harmless_raises: a Write of the
-- harmless read raises that many times on each client (true: always). A Write is still queued in the millisecond it
-- was made (a Write completes later, with OnWrite: _1-Overview.md): a Close(false) in that millisecond drops it
-- (_2-Close.md: flush), and the client records dropped. opts.write_after_close_drops: a Write on a client the driver
-- has closed returns normally and sends nothing, the way fake_c4 models it (H1 C: _2-Close.md documents no error).
local function hand_clients(c4, list, opts)
	opts = opts or {}
	return function()
		local c = { cb = {}, writes = {}, closes = 0, state = "idle", tries = 0, harmless_failures = 0 }
		for _, name in ipairs({ "OnConnect", "OnError", "OnDisconnect", "OnRead" }) do
			c[name] = function(self, fn)
				self.cb[name] = fn
				return self
			end
		end
		function c.Option(self) return self end
		function c.Connect(self, host, port)
			self.state, self.host, self.port = "connecting", host, port
			return self
		end
		function c.ReadUntil(self, fn)
			self.reader = fn
			return self
		end
		function c.Write(self, data)
			self.tries = self.tries + 1
			if self.state ~= "connected" then error("Write on a client that is not connected") end
			if opts.write_after_close_drops and self.closes > 0 then
				self.silent = (self.silent or 0) + 1
				return self
			end
			local limit = opts.harmless_raises == true and math.huge or tonumber(opts.harmless_raises) or 0
			if data == transport.HARMLESS and self.harmless_failures < limit then
				self.harmless_failures = self.harmless_failures + 1
				error("Write failed (spec)")
			end
			self.writes[#self.writes + 1] = data
			self.written_at = c4.now_ms
			return self
		end
		function c.Close(self, flush)
			self.closes, self.flush = self.closes + 1, flush
			if self.state == "connected" and self.written_at == c4.now_ms and flush ~= true then self.dropped = true end
			local was = self.state
			self.state = "closed"
			if was == "connecting" and opts.confirm_cancel ~= false then
				c4:SetTimer(opts.cancel_ms or 1, function() self.cb.OnError(self, 7, "canceled") end)
			end
			if opts.close_raises then error("Close failed (spec)") end
		end
		-- Director's events, by the spec's hand
		function c.connect()
			c.state = "connected"
			c.cb.OnConnect(c)
		end
		function c.line(text)
			local done, _, v = c.reader(text)
			assert(done, "a whole line")
			c.cb.OnRead(c, v)
		end
		function c.drop()
			c.state = "done"
			c.cb.OnDisconnect(c, 0, "")
		end
		list[#list + 1] = c
		return c
	end
end

local function harness(opts)
	opts = opts or {}
	local c4 = fake.install_c4()
	local h = { c4 = c4, addr = HOST, password = opts.password or "", health = {}, got = {}, stats = {},
		verified = true, password_calls = 0, verified_calls = 0 }
	if opts.no_address then h.addr = nil end
	h.cfg = opts.config and setmetatable(opts.config, { __index = config }) or config
	h.now = function() return c4.now_ms end
	-- opts.late: every timer of the transport and its tcp_tx is served that many ms late; opts.tick: at the next
	-- multiple of that many ms (34_timer/_1-SetTimer.md: Director may be busy before it serves a timer)
	h.timer = function(ms, fn)
		local delay = ms
		if opts.tick then delay = math.ceil((c4.now_ms + ms) / opts.tick) * opts.tick - c4.now_ms end
		local t = c4:SetTimer(delay + (opts.late or 0), function() fn() end)
		return { cancel = function() t:Cancel() end }
	end
	if opts.real then
		h.pj = FP.new(opts.fake or {}):attach(fake)
		h.tx = tcp_tx.new({ client = counting_clients(c4, h.stats), timer = h.timer, now = h.now, log = log,
			config = h.cfg })
	elseif opts.client then
		-- the real common.tcp_tx over clients the spec drives (hand_clients)
		h.tx = tcp_tx.new({ client = opts.client(c4), timer = h.timer, now = h.now, log = log, config = h.cfg })
	else
		h.tx = tx_double(c4)
	end
	h.tr = transport.new({
		now = h.now, timer = h.timer, log = log, config = h.cfg, tx = h.tx,
		address = function() return h.addr end, md5 = md5.hex,
		password = function()
			h.password_calls = h.password_calls + 1
			return h.password
		end,
		verified = (not opts.no_verified) and function()
			h.verified_calls = h.verified_calls + 1
			if type(h.verified) == "function" then return h.verified() end
			return h.verified
		end or nil,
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

-- G2's hard cap of one PJLink connection whose reply deadline is reply_ms (transport.lua).
local function cap_of(reply_ms)
	return math.max(config.PJLINK_CAP_MS or 15000, config.CONNECT_MS + config.GREETING_MS + reply_ms + 1000)
end

-- Every Write the driver made on a TCP client of the fake runtime, in order (c4.calls).
local function writes_of(c4)
	local out = {}
	for _, call in ipairs(c4.calls) do
		if call.name == "TCPClient:Write" then out[#out + 1] = call.args[1] end
	end
	return out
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
			-- tcp_tx's greeting deadline (from OnConnect) is set past G2's hard cap (from the start), a backstop that never
			-- comes first: the transport gives up on the greeting itself (G1), and its cap lines a drain before closing it
			assert.equal(cap_of(config.REPLY_MS) + 1000, run.spec.greeting.ms)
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

		it("ends auth_required when the projector asks and no password is set, until it changes: the connection gets "
			.. "the harmless read and no digest, and drains (G2)", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
			assert.equal(transport.HARMLESS, h.tx.runs[1].greet("PJLINK 1 " .. SEED .. "\r"), "no digest, no caller's line")
			h.c4.advance(1)
			local r = h.one("read")
			assert.equal("auth_required", r.outcome)
			assert.is_false(r.written, "the caller's line was not written")
			assert.equal("up", transport.evidence(r))
			assert.same({ transport.HARMLESS }, h.tx.runs[1].writes)
			assert.is_nil(h.tx.runs[1].cancelled, "it drains: the projector answers and closes it")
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
			-- G2: one line on every greeted connection the exchange gives up, the harmless read
			assert.equal(transport.HARMLESS, h.tx.runs[1].greet("SSH-2.0-OpenSSH_9.6\r"))
			h.c4.advance(1)
			assert.equal("not_pjlink", h.one("read").outcome)
			assert.is_false(h.one("read").written)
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

	-- #55 (docs/projector-driver-design.md §11): the transport gives up on a greeting itself, and no connection of its
	-- own is ever left with nothing on it (G1); one client per host, the hard cap, and the check of its own
	-- connections before a busy, refused or "another system" verdict (G2). The double has no client to write on, so
	-- here the harmless read goes at the late greeting; the last part of this file writes it at the give-up.
	describe("#55: a connection given up before its greeting, and the safety net (G1, G2)", function()
		-- the double has no connect step: its give-up counts from the start (over common.tcp_tx, from OnConnect)
		local GIVE_UP = config.GREETING_MS

		local function warns(text)
			local n = 0
			for _, line in ipairs(lines) do
				if line:find(text, 1, true) then n = n + 1 end
			end
			return n
		end

		it("gives up on the greeting itself: busy then, the connection drains, and its late greeting gets the harmless "
			.. "read and never the caller's line (G1)", function()
			local h = harness({ password = PASSWORD })
			h.tr:pjlink(INPT_31, { op = "input_set" }, h.cb("set"))
			local run = h.tx.runs[1]
			h.c4.advance(GIVE_UP - 1)
			assert.equal(0, h.total(), "not before the give-up")
			h.c4.advance(1)
			local r = h.one("set")
			assert.equal("busy", r.outcome)
			assert.is_false(r.written)
			assert.equal("pjlink_held", r.reason)
			assert.equal("up", transport.evidence(r))
			assert.equal("busy", h.tr:health("pjlink").state)
			assert.is_nil(run.cancelled, "the connection is not closed with nothing on it: it drains")
			assert.is_true((h.tr:usable("pjlink")), "the slot is free: the drain blocks nothing")
			local calls = h.password_calls
			assert.equal(transport.HARMLESS, run.greet("PJLINK 1 " .. SEED .. "\r"), "no digest, no caller's line")
			assert.equal(calls, h.password_calls, "the password is never read for it")
			assert.same({ transport.HARMLESS }, run.writes)
			run.reply("PJLINK ERRA\r")
			h.c4.advance(1)
			assert.equal(1, #h.got.set, "the caller heard once")
			assert.equal("busy", h.tr:health("pjlink").state, "a drain's end is no outcome")
			assert.equal("%1CLSS ?\r", transport.HARMLESS)
		end)

		it("closes the draining connection before the next exchange to that host, so one client per host (G2)", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("first"))
			h.c4.advance(GIVE_UP)
			assert.equal("busy", h.one("first").outcome)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("second"))
			assert.equal("a new exchange", h.tx.runs[1].cancelled, "closed before the second one opens")
			assert.equal(2, #h.tx.runs)
			assert.equal(INPT_Q, h.tx.runs[2].greet("PJLINK 0 \r"))
			h.tx.runs[2].reply("%1INPT=31\r")
			h.c4.advance(1)
			assert.equal("replied", h.one("second").outcome)
			assert.equal(1, #h.got.first)
			-- a pjlink_at read to the host of a drain closes it the same way
			h.addr = HOST3
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("third"))
			h.c4.advance(GIVE_UP)
			h.addr = HOST
			h.tr:pjlink_at(HOST3, AT_Q, {}, h.cb("at"))
			assert.equal("a new exchange", h.tx.runs[3].cancelled)
		end)

		it("ends a draining connection at the hard cap, a little longer than the longest exchange (G2)", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("poll"))
			local cap = cap_of(config.REPLY_MS)
			assert.is_true(cap > config.CONNECT_MS + config.GREETING_MS + config.REPLY_MS)
			assert.is_true(cap < 30000, "well under PJLink's 30 s (which this firmware never enforces, FW 08 R2.1)")
			h.c4.advance(cap - 1)
			assert.is_nil(h.tx.runs[1].cancelled)
			h.c4.advance(1)
			assert.equal("the hard cap", h.tx.runs[1].cancelled)
			assert.equal(1, #h.got.poll)
		end)

		it("answers a late greeting from an address the binding has left with the harmless read alone: nothing of the "
			.. "caller's goes there (AF8), the read AF21 allows to any host does (G2)", function()
			local h = harness({ password = PASSWORD })
			h.tr:pjlink(INPT_31, { op = "input_set" }, h.cb("poll"))
			h.c4.advance(GIVE_UP)
			assert.equal("busy", h.one("poll").outcome)
			h.addr = HOST2
			local calls = h.password_calls
			assert.equal(transport.HARMLESS, h.tx.runs[1].greet("PJLINK 1 " .. SEED .. "\r"), "no digest, no caller's line")
			assert.same({ transport.HARMLESS }, h.tx.runs[1].writes)
			assert.equal(calls, h.password_calls, "the password is never read for it")
		end)

		it("before a busy verdict, finds a connection of its own left with nothing on it, warns once and tries once "
			.. "more on a new connection (G2)", function()
			local h = harness()
			-- the double has no client to write on: a drain that meets the cap un-greeted is left with nothing on it
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("first"))
			h.c4.advance(cap_of(config.REPLY_MS) + 1)
			assert.equal(0, warns("of the driver's own may still"))
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("second"))
			h.c4.advance(GIVE_UP)
			assert.equal(3, #h.tx.runs, "the second request tries once more, on a new connection")
			assert.equal("G2: retried on a new connection", h.tx.runs[2].cancelled)
			assert.equal(0, #h.got.second, "no verdict yet")
			assert.equal(1, warns("of the driver's own may still"))
			assert.equal(INPT_Q, h.tx.runs[3].greet("PJLINK 0 \r"))
			h.tx.runs[3].reply("%1INPT=31\r")
			h.c4.advance(1)
			assert.equal("replied", h.one("second").outcome)
			-- once a request: the connection the retry replaced was closed with nothing on it too (the double cannot
			-- write the harmless read), so the next request tries once more as well, and its retry, given up, is busy
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("third"))
			h.c4.advance(GIVE_UP)
			assert.equal(0, #h.got.third)
			h.c4.advance(GIVE_UP)
			assert.equal("busy", h.one("third").outcome)
			assert.equal(5, #h.tx.runs, "one retry a request")
			assert.equal(2, warns("of the driver's own may still"))
		end)

		it("tries once more before a refused verdict too, and only once (G2)", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("first"))
			h.c4.advance(cap_of(config.REPLY_MS) + 1)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("second"))
			h.tx.runs[2].finish({ outcome = "refused", written = false })
			h.c4.advance(1)
			assert.equal(3, #h.tx.runs)
			h.tx.runs[3].finish({ outcome = "refused", written = false })
			h.c4.advance(1)
			assert.equal("refused", h.one("second").outcome)
			assert.equal(3, #h.tx.runs)
		end)

		it("does not blame another system while a connection of its own may hold the thread: in_flight, once (G2)",
			function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("first"))
			h.c4.advance(cap_of(config.REPLY_MS) + 1)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("second"))
			h.c4.advance(config.GREETING_SLOW_MS + 1)
			local ok, why, reason = h.tr:usable("pjlink", "input_set")
			assert.is_false(ok)
			assert.equal("in_flight", reason, why)
			assert.equal(1, warns("of the driver's own may still"))
			assert.equal("pjlink_slow", select(3, h.tr:usable("pjlink", "input_set")), "then: another system")
			h.c4.advance(GIVE_UP)
			assert.equal("busy", h.one("second").outcome, "nothing left to retry for")
			assert.equal(2, #h.tx.runs)
		end)

		it("closes a draining connection at stop", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("poll"))
			h.c4.advance(GIVE_UP)
			h.tr:stop()
			assert.equal("stopped", h.tx.runs[1].cancelled)
		end)
	end)

	-- #55, the review of beta 3: the give-up counts from OnConnect, never from the start of the exchange, so a connect
	-- that fails is reported as what it is however late Director serves the deadline that ends it (34_timer/
	-- _1-SetTimer.md); and G2's list holds every connection of the driver's own closed with nothing on it. Over the
	-- real common.tcp_tx, with clients the spec drives (hand_clients).
	describe("#55: the give-up from OnConnect, and G2's list, over common.tcp_tx", function()
		local function warns(text)
			local n = 0
			for _, line in ipairs(lines) do
				if line:find(text, 1, true) then n = n + 1 end
			end
			return n
		end

		-- the levels of the lines that hold `text`, in order ("WARN", "DEBUG", ...)
		local function levels(text)
			local out = {}
			for _, line in ipairs(lines) do
				if line:find(text, 1, true) then out[#out + 1] = line:match("^%[(%u+)%]") end
			end
			return out
		end

		local function hand(opts)
			opts = opts or {}
			local list = {}
			local h = harness({ late = opts.late, tick = opts.tick, password = opts.password,
				client = function(c4) return hand_clients(c4, list, opts) end })
			h.clients = list
			return h
		end

		it("#110: a PJLink client let go keeps tcp_tx's bare no-op as every callback, nothing of the request", function()
			local h = hand()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
			local c = h.clients[1]
			c.connect()
			c.line("PJLINK 0 \r")
			c.line("%1INPT=31\r")
			h.c4.advance(2)
			assert.equal("replied", h.one("read").outcome)
			assert.equal(1, c.closes)
			for _, name in ipairs({ "OnConnect", "OnError", "OnDisconnect", "OnRead" }) do
				assert.equal(tcp_tx.NOP, c.cb[name], name .. " still wraps a note of the request")
			end
		end)

		it("gives up GREETING_MS after OnConnect: a connect at 2.5 s that greets at 4 s gets the caller's line, and "
			.. "one that does not greet is busy at 5.5 s, lined, and drains", function()
			local h = hand()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
			local c = h.clients[1]
			h.c4.advance(2500)
			c.connect()
			h.c4.advance(1500)
			assert.equal(0, h.total(), "no verdict 4 s from the start, 1.5 s from the connect")
			c.line("PJLINK 0 \r")
			assert.same({ INPT_Q }, c.writes)
			c.line("%1INPT=31\r")
			h.c4.advance(2)
			assert.equal("replied", h.one("read").outcome)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("slow"))
			local d = h.clients[2]
			h.c4.advance(2500)
			d.connect()
			h.c4.advance(config.GREETING_MS - 1)
			assert.equal(0, #(h.got.slow or {}), "not before GREETING_MS from the connect")
			h.c4.advance(1)
			local r = h.one("slow")
			assert.equal("busy", r.outcome)
			assert.is_false(r.written)
			assert.same({ transport.HARMLESS }, d.writes)
			assert.equal(0, d.closes, "it drains")
		end)

		for _, t in ipairs({ { late = 0 }, { late = 1 }, { late = 2 }, { late = 3 }, { late = 10 }, { tick = 10 },
			{ tick = 10, late = 2 } }) do
			local label = (t.tick and ("on a " .. t.tick .. " ms tick, ") or "") .. (t.late or 0) .. " ms late"
			it("a connect that never completes ends connect_timeout, silent, never busy, timers served " .. label, function()
				-- Director confirms the cancel some time after the Close, by when every timer of the exchange is due
				local h = hand({ late = t.late, tick = t.tick, cancel_ms = 50 })
				h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
				h.c4.advance(config.CONNECT_MS + config.GREETING_MS + 200)
				local r = h.one("read")
				assert.equal("connect_timeout", r.outcome)
				assert.equal("silent", transport.evidence(r))
				assert.equal("unreachable", r.reason)
				local c = h.clients[1]
				assert.same({}, c.writes, "nothing written on a connect that never completed")
				-- the pending connect cancelled, then closed once more at the OnError that confirms it (#110)
				assert.equal(2, c.closes, "the pending connect cancelled, and closed again at its OnError")
				assert.equal("silent", h.tr:health("pjlink").state)
				-- its cancel was confirmed (OnError): nothing of its own for the next verdict to blame
				h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("next"))
				h.clients[2].connect()
				h.c4.advance(config.GREETING_MS + 20)
				assert.equal("busy", h.one("next").outcome)
				assert.equal(2, #h.clients, "no retry")
				assert.equal(0, warns("of the driver's own may still"))
			end)
		end

		it("the socket's end before the give-up is tcp_tx's to report, however late it is served: greeting_closed", function()
			local h = hand({ late = 10 })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
			local c = h.clients[1]
			c.connect()
			h.c4.advance(config.GREETING_MS - 5)
			c.drop()
			h.c4.advance(100)
			assert.equal("greeting_closed", h.one("read").outcome)
			assert.same({}, c.writes, "nothing written on a socket Director ended")
			assert.same({}, h.tr.unlined, "nor listed")
		end)

		it("keeps a cancelled connect Director never confirms on G2's list: the next busy verdict closes it again, writes "
			.. "nothing on it, warns once and tries once more; the connection it gives up carries its harmless read through "
			.. "its Close (flush)", function()
			local h = hand({ confirm_cancel = false })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("silent"))
			h.c4.advance(config.CONNECT_MS + 10)
			assert.equal("connect_timeout", h.one("silent").outcome)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("held"))
			h.clients[2].connect()
			h.c4.advance(config.GREETING_MS)
			assert.equal(0, #(h.got.held or {}), "no verdict yet: tried once more")
			assert.equal(3, #h.clients)
			assert.equal(1, warns("of the driver's own may still"))
			-- §12 H1 A3: a connect cancelled before it connected, alone, is logged at debug
			assert.same({ "DEBUG" }, levels("of the driver's own may still"))
			local c = h.clients[1]
			assert.equal(2, c.closes, "closed again")
			assert.equal(0, c.tries, "no Write on a closed client (_2-Close.md)")
			-- the retried connection: lined at the give-up, then closed in the same turn, with flush (finding of the
			-- second review: a Close(false) there drops the line, and a kept socket would hold the thread)
			local d = h.clients[2]
			assert.same({ transport.HARMLESS }, d.writes)
			assert.equal(1, d.closes)
			assert.is_true(d.flush, "closed with flush")
			assert.is_nil(d.dropped, "its line was not dropped by its Close")
			assert.same({}, h.tr.unlined)
			h.clients[3].connect()
			h.clients[3].line("PJLINK 0 \r")
			h.clients[3].line("%1INPT=31\r")
			h.c4.advance(2)
			assert.equal("replied", h.one("held").outcome)
		end)

		it("ends a drain at the transport's hard cap, never at tcp_tx's own greeting deadline: one whose harmless write "
			.. "raised is lined there before it is closed, with flush, and goes on no list", function()
			local h = hand({ harmless_raises = 1 })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("poll"))
			local c = h.clients[1]
			c.connect()
			h.c4.advance(config.GREETING_MS)
			assert.equal("busy", h.one("poll").outcome)
			assert.same({}, c.writes, "the harmless write raised")
			assert.equal(1, warns("the harmless read could not be written"))
			local cap = cap_of(config.REPLY_MS)
			h.c4.advance(cap - config.GREETING_MS - 1)
			assert.equal(0, c.closes, "open until the cap, which counts from the start")
			h.c4.advance(1)
			assert.same({ transport.HARMLESS }, c.writes, "lined at the cap")
			assert.equal(1, c.closes)
			assert.is_true(c.flush)
			assert.is_nil(c.dropped)
			assert.same({}, h.tr.unlined)
			assert.equal(1, warns("the harmless read could not be written"), "one warn a connection")
		end)

		it("lines a drain whose harmless write raised when the next exchange to that host closes it, with flush", function()
			local h = hand({ harmless_raises = 1 })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("first"))
			h.clients[1].connect()
			h.c4.advance(config.GREETING_MS)
			assert.equal("busy", h.one("first").outcome)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("second"))
			local c = h.clients[1]
			assert.same({ transport.HARMLESS }, c.writes, "lined before the second connection opens")
			assert.equal(1, c.closes)
			assert.is_true(c.flush)
			assert.is_nil(c.dropped)
			assert.same({}, h.tr.unlined)
		end)

		it("puts a connection whose harmless write raises at every try on G2's list when it is closed with nothing on "
			.. "it; the next verdict closes it again, writes nothing on it, warns once and tries once more", function()
			local h = hand({ harmless_raises = true })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("first"))
			local c = h.clients[1]
			c.connect()
			h.c4.advance(cap_of(config.REPLY_MS) + 1)
			assert.equal("busy", h.one("first").outcome)
			assert.same({}, c.writes)
			assert.equal(1, c.closes)
			assert.equal(1, #h.tr.unlined, "closed with nothing on it: listed")
			local tries = c.tries
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("second"))
			h.clients[2].connect()
			h.c4.advance(config.GREETING_MS)
			assert.equal(1, warns("of the driver's own may still"))
			assert.equal(2, c.closes, "closed again")
			assert.equal(tries, c.tries, "nothing written on it after its Close")
			assert.equal(3, #h.clients, "one retry")
			-- the connection the retry replaced could not be lined either: listed in its turn, and the retry tries no more
			assert.equal(1, #h.tr.unlined)
			assert.equal(h.clients[2], h.tr.unlined[1].client)
			h.clients[3].connect()
			h.c4.advance(config.GREETING_MS)
			assert.equal("busy", h.one("second").outcome)
			assert.equal(3, #h.clients)
			assert.equal(1, warns("of the driver's own may still"))
		end)

		it("lines a greeting tcp_tx ends by itself (one that overflows) before its Close: no connection the projector "
			.. "may have greeted is closed with nothing on it", function()
			local h = hand()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
			local c = h.clients[1]
			c.connect()
			c.line(string.rep("x", 80) .. "\r")
			h.c4.advance(2)
			assert.equal("overflow", h.one("read").outcome)
			assert.is_false(h.one("read").written)
			assert.same({ transport.HARMLESS }, c.writes)
			assert.equal(1, c.closes)
			assert.is_true(c.flush)
			assert.same({}, h.tr.unlined)
		end)

		it("closes every connection that carries a line with flush: after a reply, after a declined greeting, at stop",
			function()
			local h = hand()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
			h.clients[1].connect()
			h.clients[1].line("PJLINK 0 \r")
			h.clients[1].line("%1INPT=31\r")
			h.c4.advance(2)
			assert.equal("replied", h.one("read").outcome)
			h.tr:pjlink(RCNC_UP, { op = "key" }, h.cb("key"))
			h.clients[2].connect()
			h.clients[2].line("PJLINK 1 " .. SEED .. "\r")
			h.c4.advance(2)
			h.tr:stop()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("after"))
			for i, c in ipairs(h.clients) do
				assert.equal(1, c.closes, "client " .. i)
				assert.is_true(c.flush, "client " .. i)
				assert.is_nil(c.dropped, "client " .. i)
			end
			assert.same({ INPT_Q }, h.clients[1].writes)
			assert.same({ transport.HARMLESS }, h.clients[2].writes)
		end)

		it("puts a client whose Close raised on G2's list", function()
			local h = hand({ confirm_cancel = false, close_raises = true })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("silent"))
			h.c4.advance(config.CONNECT_MS + 10)
			assert.equal("connect_timeout", h.one("silent").outcome)
			assert.equal(1, warns("Close failed"), "tcp_tx logs it")
			assert.equal(1, #h.tr.unlined)
		end)

		it("lines a greeted connection at an address the binding has left: nothing of the caller's goes there (AF8), the "
			.. "harmless read does (AF21's), so none goes on G2's list; nor does a lined one",
			function()
			local h = hand()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("moved"))
			local c = h.clients[1]
			c.connect()
			h.addr = HOST2
			c.line("PJLINK 0 \r")
			h.c4.advance(2)
			local r = h.one("moved")
			assert.equal("cancelled", r.outcome)
			assert.is_false(r.written, "the caller's line was not written")
			assert.same({ transport.HARMLESS }, c.writes, "the harmless read alone went to the address the driver left")
			assert.equal(0, c.closes, "it drains until the server there answers and closes")
			c.line("%1CLSS=1\r")
			h.c4.advance(2)
			assert.equal(1, c.closes)
			assert.is_true(c.flush)
			assert.same({}, h.tr.unlined)
			-- at the new address: a reply, a refusal of the seed (lined) and a greeting_closed list nothing
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("ok"))
			h.clients[2].connect()
			h.clients[2].line("PJLINK 0 \r")
			h.clients[2].line("%1INPT=31\r")
			h.c4.advance(2)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("seed"))
			h.clients[3].connect()
			h.clients[3].line("PJLINK 1 " .. SEED .. "\r")
			h.c4.advance(2)
			assert.equal("auth_required", h.one("seed").outcome)
			assert.same({ transport.HARMLESS }, h.clients[3].writes)
			h.clients[3].line("PJLINK ERRA\r")
			h.c4.advance(2)
			assert.same({}, h.tr.unlined, "nothing listed")
		end)

		-- §12 H1 (#55, beta 3 on the house): the OnError of a cancelled connect late or never, on OS 3.4.3 [inferred]
		it("H1 A1: a pending connect past slow_ms, with a cancelled connect on G2's list, is pjlink_slow: no "
			.. "connection yet, nothing blamed, the list untouched, no warn (build 57 checked, closed and warned)", function()
			local h = hand({ confirm_cancel = false })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("standby"))
			h.c4.advance(config.CONNECT_MS + 10)
			assert.equal("connect_timeout", h.one("standby").outcome)
			assert.equal(1, #h.tr.unlined, "the cancel Director never confirmed is listed")
			h.c4.advance(120000 - config.CONNECT_MS - 10)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("next"))
			h.c4.advance(config.GREETING_SLOW_MS + 1)
			local ok, why, reason = h.tr:usable("pjlink", "input_set")
			assert.is_false(ok)
			assert.equal("pjlink_slow", reason)
			assert.truthy(why:find("no connection yet", 1, true), why)
			assert.equal("connecting", h.tr:pjlink_wait())
			assert.equal(1, #h.tr.unlined, "the list is untouched")
			assert.equal(1, h.clients[1].closes, "not closed again")
			assert.equal(0, warns("of the driver's own may still"))
			assert.equal(0, warns("another system"))
			-- the second connect fails the same way: still nothing blamed, and the next standby poll sees the same
			h.c4.advance(config.CONNECT_MS)
			assert.equal("connect_timeout", h.one("next").outcome)
			assert.equal(0, #levels("of the driver's own may still"))
		end)

		it("H1 A2: once connected, the hold counts slow_ms from OnConnect: until then pjlink_slow with no check; past "
			.. "it, G2's check runs (a listed cancel alone: at debug) and then another system is blamed", function()
			local h = hand({ confirm_cancel = false })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("silent"))
			h.c4.advance(config.CONNECT_MS + 10)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("held"))
			h.c4.advance(2000)
			h.clients[2].connect()
			h.c4.advance(config.GREETING_SLOW_MS)
			local ok, why, reason = h.tr:usable("pjlink", "input_set")
			assert.is_false(ok)
			assert.equal("pjlink_slow", reason, why)
			assert.equal("greeting", h.tr:pjlink_wait())
			assert.equal(1, #h.tr.unlined, "no check before slow_ms from OnConnect")
			h.c4.advance(1)
			assert.equal("held", h.tr:pjlink_wait())
			ok, why, reason = h.tr:usable("pjlink", "input_set")
			assert.is_false(ok)
			assert.equal("in_flight", reason, why)
			assert.same({ "DEBUG" }, levels("of the driver's own may still"))
			assert.same({}, h.tr.unlined)
			ok, why, reason = h.tr:usable("pjlink", "input_set")
			assert.is_false(ok)
			assert.equal("pjlink_slow", reason)
			assert.truthy(why:find("another system holds PJLink: no greeting in " .. (config.GREETING_SLOW_MS + 1), 1,
				true), why)
			h.clients[2].line("PJLINK 0 \r")
			assert.is_nil(h.tr:pjlink_wait(), "greeted")
		end)

		it("H1 A3: G2's check warns when one of the clients it found had been established", function()
			local h = hand({ harmless_raises = true })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("first"))
			h.clients[1].connect()
			h.c4.advance(cap_of(config.REPLY_MS) + 1)
			assert.equal(1, #h.tr.unlined)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("second"))
			h.clients[2].connect()
			h.c4.advance(config.GREETING_MS)
			assert.same({ "WARN" }, levels("of the driver's own may still"))
		end)

		it("H1 C: a connect cancelled at its deadline that completes after all gets one try of the harmless read and a "
			.. "Close with flush at once, one warn, and stays on G2's list: the next busy checks it and retries", function()
			local h = hand({ confirm_cancel = false })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("standby"))
			h.c4.advance(config.CONNECT_MS + 10)
			assert.equal("connect_timeout", h.one("standby").outcome)
			local c = h.clients[1]
			assert.equal(1, c.closes)
			assert.equal(1, #h.tr.unlined)
			h.c4.advance(5000)
			c.connect()   -- the controller's Close did not stop the kernel's connect
			assert.same({ transport.HARMLESS }, c.writes)
			-- the transport's Close with flush, then tcp_tx's own at the OnConnect of a connection that is over (#110)
			assert.equal(3, c.closes)
			assert.is_true(c.flush, "closed with flush")
			assert.is_nil(c.dropped)
			assert.equal(1, #h.tr.unlined, "a Write after Close proves nothing: it stays listed")
			assert.same({ "WARN" }, levels("a connect cancelled at its deadline completed after all; tried a harmless "
				.. "read; kept on G2's list"))
			-- a second OnConnect (it cannot come, but late_lined guards it) tries nothing more
			c.cb.OnConnect(c)
			assert.equal(1, #c.writes)
			-- the verdict was given already: nothing more for the caller
			h.c4.advance(10)
			assert.equal(1, #h.got.standby)
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("next"))
			h.clients[2].connect()
			h.c4.advance(config.GREETING_MS)
			assert.same({ "WARN" }, levels("of the driver's own may still"), "established: at warn (A3)")
			assert.same({}, h.tr.unlined)
			assert.equal(3, #h.clients, "one retry instead of blaming another system")
		end)

		it("H1 C: when the late write is silently dropped (a closed client, _2-Close.md), the next busy still runs G2's "
			.. "check and retries", function()
			local h = hand({ confirm_cancel = false, write_after_close_drops = true })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("standby"))
			h.c4.advance(config.CONNECT_MS + 10)
			local c = h.clients[1]
			h.c4.advance(5000)
			c.connect()
			assert.same({}, c.writes, "nothing reached the projector")
			assert.equal(1, c.silent)
			assert.equal(1, #h.tr.unlined)
			assert.equal(0, warns("closed it with a harmless read"))
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("next"))
			h.clients[2].connect()
			h.c4.advance(config.GREETING_MS)
			assert.same({ "WARN" }, levels("of the driver's own may still"))
			assert.equal(3, #h.clients, "retried once")
			assert.equal(0, #(h.got.next or {}), "no busy verdict yet: the retry is in flight")
		end)

		it("H1 C, A3: a late-connecting cancel whose harmless write raised stays listed as established, and the next "
			.. "busy verdict warns about it", function()
			local h = hand({ confirm_cancel = false, harmless_raises = true })
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("standby"))
			h.c4.advance(config.CONNECT_MS + 10)
			h.clients[1].connect()
			assert.same({}, h.clients[1].writes)
			assert.equal(1, #h.tr.unlined)
			assert.equal(1, warns("completed after all; the harmless read could not be written"))
			assert.equal(1, warns("closed it again; kept on G2's list"))
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("next"))
			h.clients[2].connect()
			h.c4.advance(config.GREETING_MS)
			assert.same({ "WARN" }, levels("of the driver's own may still"))
		end)

		it("answers a PJLINK 1 greeting with no password set by the harmless read at once, not by the caller's line, and "
			.. "frees the slot while the connection drains", function()
			local h = hand()
			h.tr:pjlink(RCNC_UP, { op = "key" }, h.cb("key"))
			local c = h.clients[1]
			c.connect()
			c.line("PJLINK 1 " .. SEED .. "\r")
			assert.same({ transport.HARMLESS }, c.writes)
			h.c4.advance(1)
			local r = h.one("key")
			assert.equal("auth_required", r.outcome)
			assert.is_false(r.written, "the key was never pressed")
			assert.equal(0, c.closes, "the connection drains until the projector answers")
			c.line("PJLINK ERRA\r")
			h.c4.advance(2)
			assert.equal(1, c.closes)
			assert.same({}, h.tr.unlined)
		end)
	end)

	describe("the 4660 link (§5.3, V6)", function()
		it("reached_at (#94): a new connection and a reply count, the kept link and a lost reply do not", function()
			local h = harness()
			assert.is_nil(h.tr:reached_at())
			h.tr:probe(h.cb("probe"))
			h.c4.advance(100)
			assert.is_nil(h.tr:reached_at(), "still connecting")
			h.tx.links[1].accept()
			h.c4.advance(1)
			local at = h.tr:reached_at()
			assert.is_number(at)
			h.c4.advance(1000)
			h.tr:probe(h.cb("kept"))
			h.c4.advance(1)
			assert.is_true(h.one("kept").kept)
			assert.equal(at, h.tr:reached_at(), "the kept link")
			h.tr:k01("key_up", { op = "key" }, h.cb("key"))
			h.tx.links[1].reply("k01y\r")
			h.c4.advance(1)
			local replied = h.tr:reached_at()
			assert.is_true(replied > at, "a reply")
			h.tr:k01("key_up", { op = "key" }, h.cb("lost"))
			h.c4.advance(config.KEY_REPLY_MS)
			h.tx.links[1].timeout()
			h.c4.advance(1)
			assert.equal("no_reply", h.one("lost").outcome)
			assert.equal(replied, h.tr:reached_at(), "a frame nobody answered on the kept link")
			h.addr = HOST2
			assert.is_nil(h.tr:reached_at(), "another address")
		end)

		it("reached_at (#94): a PJLink exchange without its reply counts at its connect, not at its end", function()
			local h = harness({ real = true })
			h.pj:fault("hung", { server = "pjlink" })
			h.tr:pjlink(pjlink.line("INPT_Q"), { op = "input_read" }, h.cb("read"))
			h.c4.advance(30000)
			local r = h.one("read")
			assert.equal("up", transport.evidence(r))
			assert.is_true(h.tr:reached_at() <= r.at - config.GREETING_MS, tostring(h.tr:reached_at()))
		end)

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
			-- the watchdog (a greeted exchange tcp_tx never ends), a cancelled connect, stop
			local hw = harness()
			hw.tr:pjlink(INPT_Q, {}, hw.cb("silent"))
			hw.tx.runs[1].greet("PJLINK 0 \r")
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

	describe("the digest gate: ctx.verified (AF21)", function()
		it("answers no seed while the bound address is unverified: unverified, the caller's line unsent, no health note; "
			.. "the connection gets the harmless read, with no digest (G2)", function()
			local h = harness({ password = PASSWORD })
			h.verified = false
			h.tr:pjlink(INPT_31, { op = "input_set" }, h.cb("set"))
			assert.equal(transport.HARMLESS, h.tx.runs[1].greet("PJLINK 1 " .. SEED .. "\r"), "no digest, no caller's line")
			h.c4.advance(1)
			local r = h.one("set")
			assert.equal("unverified", r.outcome)
			assert.is_false(r.written)
			assert.equal("unverified", r.reason)
			assert.equal("none", transport.evidence(r))
			assert.same({ transport.HARMLESS }, h.tx.runs[1].writes)
			assert.equal(0, h.password_calls, "the stored password was not even read")
			assert.same({}, h.health, "no health note, no change of state")
			assert.equal("unknown", h.tr:health("pjlink").state)
			assert.is_true((h.tr:usable("pjlink", "input_set")), "the next call may try again")
			for _, line in ipairs(lines) do
				assert.is_nil(line:find(PASSWORD, 1, true), line)
				assert.is_nil(line:find(md5.hex(SEED .. PASSWORD), 1, true), line)
			end
		end)

		it("answers the seed once it returns true, and the gate is read when the greeting arrives", function()
			local h = harness({ password = PASSWORD })
			h.verified = false
			h.tr:pjlink(AVMT_Q, { op = "blank_read" }, h.cb("read"))
			h.verified = true   -- confirmed between the call and the greeting
			local digest = md5.hex(SEED .. PASSWORD)
			assert.equal(digest .. AVMT_Q, h.tx.runs[1].greet("PJLINK 1 " .. SEED .. "\r"))
			h.tx.runs[1].reply("%1AVMT=10\r")
			h.c4.advance(1)
			assert.equal("replied", h.one("read").outcome)
			assert.equal(1, h.verified_calls)
		end)

		it("reads that send no digest run while unverified: a PJLINK 0 greeting gets its line", function()
			local h = harness()
			h.verified = false
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
			assert.equal(INPT_Q, h.tx.runs[1].greet("PJLINK 0 \r"))
			h.tx.runs[1].reply("%1INPT=31\r")
			h.c4.advance(1)
			assert.equal("replied", h.one("read").outcome)
			assert.equal(0, h.verified_calls, "the gate is asked only when a seed must be answered")
		end)

		it("is checked before the password: no password and unverified ends unverified, not auth_required", function()
			local h = harness()
			h.verified = false
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
			assert.equal(transport.HARMLESS, h.tx.runs[1].greet("PJLINK 1 " .. SEED .. "\r"))
			h.c4.advance(1)
			assert.equal("unverified", h.one("read").outcome)
			assert.equal("unknown", h.tr:health("pjlink").state, "no password-required state for an unconfirmed host")
			h.verified = true
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("again"))
			assert.equal(transport.HARMLESS, h.tx.runs[2].greet("PJLINK 1 " .. SEED .. "\r"))
			h.c4.advance(1)
			assert.equal("auth_required", h.one("again").outcome, "once verified, the old rule")
		end)

		it("leaves the busy streak alone: busy, unverified, busy still starts the rest", function()
			local h = harness({ password = PASSWORD })
			local function busy()
				h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("busy"))
				h.tx.runs[#h.tx.runs].finish({ outcome = "busy", written = false })
				h.c4.advance(1)
			end
			busy()
			h.verified = false
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("gate"))
			h.tx.runs[#h.tx.runs].greet("PJLINK 1 " .. SEED .. "\r")
			h.c4.advance(1)
			assert.equal("busy", h.tr:health("pjlink").state)
			busy()
			assert.equal("resting", h.tr:health("pjlink").state)
		end)

		it("treats an error in the callback as unverified, logs it, and without the callback as verified", function()
			local h = harness({ password = PASSWORD })
			h.verified = function() error("boom") end
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("read"))
			assert.equal(transport.HARMLESS, h.tx.runs[1].greet("PJLINK 1 " .. SEED .. "\r"))
			h.c4.advance(1)
			assert.equal("unverified", h.one("read").outcome)
			local logged = false
			for _, line in ipairs(lines) do
				if line:find("verified failed", 1, true) then logged = true end
			end
			assert.is_true(logged)
			local none = harness({ password = PASSWORD, no_verified = true })
			none.tr:pjlink(INPT_Q, { op = "input_read" }, none.cb("read"))
			assert.equal(md5.hex(SEED .. PASSWORD) .. INPT_Q, none.tx.runs[1].greet("PJLINK 1 " .. SEED .. "\r"))
		end)
	end)

	describe("result.host", function()
		it("names the address every result went to: pjlink, 4660, a probe and a refused call", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("pj"))
			h.tx.runs[1].greet("PJLINK 0 \r")
			h.tx.runs[1].reply("%1INPT=31\r")
			h.tr:k01("key_up", { op = "key" }, h.cb("k"))
			h.tx.links[1].accept()
			h.c4.advance(1)
			h.tx.links[1].reply("k01y\r")
			h.tr:pjlink("%1POWR 1\r", {}, h.cb("never"))
			h.tr:probe(h.cb("probe"))
			h.c4.advance(1)
			h.tr:k01_close("again")
			h.tr:probe(h.cb("fresh"))
			h.tx.links[2].accept()
			h.c4.advance(5)
			for _, name in ipairs({ "pj", "k", "never", "probe", "fresh" }) do assert.equal(HOST, h.one(name).host, name) end
			local none = harness({ no_address = true })
			none.tr:pjlink(INPT_Q, {}, none.cb("unset"))
			none.c4.advance(1)
			assert.is_nil(none.one("unset").host)
		end)

		it("writes nothing of the caller's to an address the driver has left: the greeting of an exchange the binding "
			.. "moved from gets the harmless read alone (AF8; AF21's read, G2)", function()
			for _, greeting in ipairs({ "PJLINK 1 " .. SEED .. "\r", "PJLINK 0 \r" }) do
				local h = harness({ password = PASSWORD })
				h.tr:pjlink(INPT_31, { op = "input_set" }, h.cb("set"))
				h.addr = HOST2   -- a dealer edit, a click or an undo moved the binding while the call waited
				h.verified = true   -- and the new address is already vouched for: the gate does not stop it
				assert.equal(transport.HARMLESS, h.tx.runs[1].greet(greeting),
					"no digest and not the caller's line go to the old address: the harmless read")
				h.c4.advance(1)
				local r = h.one("set")
				assert.equal("cancelled", r.outcome)
				assert.equal("cancelled", r.reason)
				assert.is_false(r.written)
				assert.equal(HOST, r.host, "the result keeps the address it went to")
				assert.truthy(r.msg:find("address moved", 1, true))
				assert.equal("none", transport.evidence(r))
				assert.same({ transport.HARMLESS }, h.tx.runs[1].writes)
				assert.equal(0, h.password_calls, "the stored password was not even read")
				assert.equal(0, h.verified_calls)
				assert.same({}, h.health, "and the new address's table took no note")
				assert.equal("unknown", h.tr:health("pjlink").state)
				for _, line in ipairs(lines) do
					assert.is_nil(line:find(PASSWORD, 1, true), line)
					assert.is_nil(line:find(md5.hex(SEED .. PASSWORD), 1, true), line)
				end
				-- the next call is to the new address and goes as ever
				h.tr:pjlink(INPT_31, { op = "input_set" }, h.cb("next"))
				assert.equal(HOST2, h.tx.runs[2].spec.host)
				local bytes = h.tx.runs[2].greet(greeting)
				assert.equal(greeting:find("PJLINK 1", 1, true) and (md5.hex(SEED .. PASSWORD) .. INPT_31) or INPT_31, bytes)
			end
			-- an address cleared, not moved, is a move too
			local h = harness()
			h.tr:pjlink(INPT_31, { op = "input_set" }, h.cb("set"))
			h.addr = nil
			assert.equal(transport.HARMLESS, h.tx.runs[1].greet("PJLINK 0 \r"))
			h.c4.advance(1)
			assert.equal("cancelled", h.one("set").outcome)
			assert.same({ transport.HARMLESS }, h.tx.runs[1].writes)
		end)

		it("notices the move before it notes a late result: nothing lands in the new address's table", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("old"))
			h.addr = HOST2   -- no call of the transport since: it has not looked at the address yet
			h.tx.runs[1].finish({ outcome = "busy", written = false })
			h.c4.advance(1)
			assert.equal("busy", h.one("old").outcome)
			assert.same({}, h.health, "busy was never noted: no state change was announced")
			assert.equal("unknown", h.tr:health("pjlink").state)
			assert.equal("not_contacted", h.tr:health("pjlink").reason)
			assert.is_nil(h.tr:health("pjlink").last, "and the new address's table has no last outcome of the old")
		end)

		it("keeps the old address on a result that arrives after the address moved, and notes nothing", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("old"))
			h.addr = HOST2   -- the follower wrote a new address while the read was in flight
			assert.equal("unknown", h.tr:health("pjlink").state)
			h.tx.runs[1].finish({ outcome = "busy", written = false })
			h.c4.advance(1)
			local r = h.one("old")
			assert.equal(HOST, r.host, "a consumer drops it: it is not the bound address's")
			assert.equal("unknown", h.tr:health("pjlink").state, "and the new address's health took no note")
		end)
	end)

	describe("pjlink_at: one read at a host that is not the bound address (address-follow §12.3)", function()
		it("sends one query at that host, with the deadlines of pjlink, and reports its result", function()
			local h = harness({ config = { REPLY_MS = 4321 } })
			h.tr:pjlink_at(HOST2, pjlink.line("CLSS_Q"), { op = "verify" }, h.cb("clss"))
			local run = h.tx.runs[1]
			assert.equal(HOST2, run.spec.host)
			assert.equal(4352, run.spec.port)
			assert.is_true(run.spec.nodelay)
			assert.equal(config.CONNECT_MS, run.spec.connect_ms)
			assert.equal(cap_of(4321) + 1000, run.spec.greeting.ms)
			assert.equal(4321, run.spec.reply.ms)
			assert.is_nil(run.spec.write, "nothing before the greeting")
			assert.equal(pjlink.line("CLSS_Q"), run.greet("PJLINK 0 \r"))
			assert.is_nil(run.greet("PJLINK 0 \r"), "a second greeting gets nothing")
			assert.equal(0, h.total(), "never inside the call")
			run.reply("%1CLSS=CLASS2\r")
			h.c4.advance(1)
			local r = h.one("clss")
			assert.equal("replied", r.outcome)
			assert.equal("pjlink", r.server)
			assert.equal("verify", r.op)
			assert.equal(HOST2, r.host)
			assert.is_true(r.written)
			assert.same({ class = "1", cmd = "CLSS", value = "CLASS2" }, r.reply)
			assert.equal("answer", transport.evidence(r))
			h.tr:pjlink_at(HOST3, pjlink.line("SVER_Q"), { reply_ms = 777 }, h.cb("sver"))
			assert.equal(777, h.tx.runs[2].spec.reply.ms, "the caller's reply_ms first")
		end)

		it("never touches health, and never uses the bound address's slot", function()
			local h = harness()
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("at"))
			h.tr:pjlink(AVMT_Q, { op = "blank_read" }, h.cb("bound"))
			assert.equal(2, #h.tx.runs, "both at once: two hosts, two connections")
			assert.equal(HOST, h.tx.runs[2].spec.host)
			h.tx.runs[1].finish({ outcome = "busy", written = false })
			h.tx.runs[2].greet("PJLINK 0 \r")
			h.tx.runs[2].reply("%1AVMT=10\r")
			h.c4.advance(1)
			assert.equal("busy", h.one("at").outcome)
			assert.equal("replied", h.one("bound").outcome)
			assert.same({ "ok" }, states(h, "pjlink"), "only the bound answer moved the table")
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("again"))
			h.tx.runs[3].finish({ outcome = "refused", written = false })
			h.tr:pjlink_at(HOST3, AT_Q, {}, h.cb("silent"))
			h.tx.runs[4].finish({ outcome = "connect_timeout", written = false })
			h.c4.advance(1)
			assert.equal("ok", h.tr:health("pjlink").state)
			assert.same({ "ok" }, states(h, "pjlink"))
			assert.equal("unknown", h.tr:health("k01").state)
		end)

		it("is not made occupied by an exchange of its own that waits for a greeting", function()
			local h = harness()
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("at"))
			h.c4.advance(config.GREETING_SLOW_MS + 100)
			assert.is_true((h.tr:usable("pjlink", "input_set")), "pjlink_slow is about the bound address's own exchange")
			h.tr:pjlink(INPT_Q, {}, h.cb("bound"))
			assert.equal(2, #h.tx.runs)
		end)

		it("never answers a seed, whatever the password and the gate: auth_required, no digest, only the harmless read "
			.. "(G2)", function()
			local h = harness({ password = PASSWORD })
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("at"))
			assert.equal(transport.HARMLESS, h.tx.runs[1].greet("PJLINK 1 " .. SEED .. "\r"))
			h.c4.advance(1)
			local r = h.one("at")
			assert.equal("auth_required", r.outcome)
			assert.is_false(r.written)
			assert.equal("pjlink_password_required", r.reason)
			assert.equal("up", transport.evidence(r))
			assert.same({ transport.HARMLESS }, h.tx.runs[1].writes, "not the caller's read: the harmless one, no digest")
			assert.equal(0, h.password_calls, "the password is never read")
			assert.equal(0, h.verified_calls, "and the gate is not asked: the bound address's rule")
			assert.equal("unknown", h.tr:health("pjlink").state, "no password-required state for the bound address")
			-- ERRA (the server refused the session itself) gets nothing; a greeting that is not PJLink's, the harmless read
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("erra"))
			assert.equal("a new exchange", h.tx.runs[1].cancelled, "the drain to that host closed first (one per host)")
			assert.is_nil(h.tx.runs[2].greet("PJLINK ERRA\r"))
			h.tr:pjlink_at(HOST3, AT_Q, {}, h.cb("ssh"))
			assert.equal(transport.HARMLESS, h.tx.runs[3].greet("SSH-2.0-OpenSSH_9.6\r"))
			h.c4.advance(1)
			assert.equal("auth_rejected", h.one("erra").outcome)
			assert.equal("not_pjlink", h.one("ssh").outcome)
			assert.same({}, h.tx.runs[2].writes)
			assert.same({ transport.HARMLESS }, h.tx.runs[3].writes)
		end)

		it("sends one of the three standard reads and nothing else: no set, no key, no power line, no other read", function()
			local h = harness()
			-- the reads of AF21 are CLSS ?, SVER ? and INF2 ?; every other line the codec builds, queries
			-- included, is refused with no socket, and so is anything the codec does not build
			local never = { INPT_31, RCNC_UP, pjlink.line("AVMT_SET", "11"), pjlink.line("POWR_OFF_FULL"),
				pjlink.line("SRCH"), "%1POWR 1\r", "%1INPT ?", "%1INPT ?\r%1AVMT ?\r", "", 42,
				pjlink.line("POWR_Q"), INPT_Q, AVMT_Q, pjlink.line("NAME_Q"), pjlink.line("INF1_Q"), pjlink.line("INFO_Q") }
			for i, line in ipairs(never) do h.tr:pjlink_at(HOST2, line, {}, h.cb("never" .. i)) end
			h.tr:pjlink_at(HOST2, nil, {}, h.cb("nil"))
			h.c4.advance(5)
			assert.equal(0, #h.tx.runs, "no connection for a line the gate refuses")
			for i = 1, #never do
				local r = h.one("never" .. i)
				assert.equal("error", r.outcome, i)
				assert.equal("never_send", r.reason, i)
				assert.is_false(r.written)
			end
			assert.equal("never_send", h.one("nil").reason)
			for _, name in ipairs({ "INF2_Q", "CLSS_Q", "SVER_Q" }) do
				local hh = harness()
				hh.tr:pjlink_at(HOST2, pjlink.line(name), {}, hh.cb(name))
				assert.equal(1, #hh.tx.runs, name .. " is one of the three reads")
			end
		end)

		it("refuses the bound address, an unset host and a stopped transport; works while the binding is empty", function()
			local h = harness()
			h.tr:pjlink_at(HOST, AT_Q, {}, h.cb("bound"))
			h.tr:pjlink_at(nil, AT_Q, {}, h.cb("nil"))
			h.tr:pjlink_at("", AT_Q, {}, h.cb("empty"))
			h.c4.advance(5)
			assert.equal(0, #h.tx.runs)
			assert.equal("error", h.one("bound").outcome, "the bound address is served by pjlink, with its own rules")
			assert.equal("address_unset", h.one("nil").reason)
			assert.equal("address_unset", h.one("empty").reason)
			assert.is_nil(h.one("nil").host)
			assert.is_nil(h.one("empty").host, "an empty host is no host: the result says so, not \"\"")
			local e = harness({ no_address = true })
			e.tr:pjlink_at(HOST2, AT_Q, {}, e.cb("adopt"))
			assert.equal(1, #e.tx.runs, "an empty binding is where adoption reads candidates")
			assert.equal(HOST2, e.tx.runs[1].spec.host)
			e.tr:stop()
			e.tr:pjlink_at(HOST3, AT_Q, {}, e.cb("after"))
			e.c4.advance(5)
			assert.equal(1, #e.tx.runs)
			assert.equal(0, #(e.got.after or {}))
		end)

		it("runs at most one exchange per host, many hosts at once", function()
			local h = harness()
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("first"))
			h.tr:pjlink_at(HOST2, SVER_AT, {}, h.cb("second"))
			h.tr:pjlink_at(HOST3, AT_Q, {}, h.cb("other"))
			h.c4.advance(1)
			assert.equal(2, #h.tx.runs)
			local r = h.one("second")
			assert.equal("unusable", r.outcome)
			assert.equal("in_flight", r.reason)
			assert.is_false(r.written)
			assert.equal(HOST3, h.tx.runs[2].spec.host)
			h.tx.runs[1].greet("PJLINK 0 \r")
			h.tx.runs[1].reply("%1CLSS=2\r")
			h.c4.advance(1)
			h.tr:pjlink_at(HOST2, SVER_AT, {}, h.cb("third"))
			assert.equal(3, #h.tx.runs, "the next one once the first ended")
		end)

		it("rests a host that holds the thread by section 6.2's rules, per host, and tells when", function()
			local h = harness()
			local function busy(host)
				h.tr:pjlink_at(host, AT_Q, {}, h.cb("busy" .. host))
				h.tx.runs[#h.tx.runs].finish({ outcome = "busy", written = false })
				h.c4.advance(1)
			end
			busy(HOST2)
			local first = h.tr:host_health(HOST2)
			assert.same({ "busy", 1 }, { first.state, first.busy })
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("still"))
			assert.equal(2, #h.tx.runs, "one busy is still tried")
			h.tx.runs[2].finish({ outcome = "busy", written = false })
			h.c4.advance(1)
			local info = h.tr:host_health(HOST2)
			assert.equal("resting", info.state)
			assert.equal(h.c4.now_ms + config.PJLINK_REST_MS, info.rest_until)
			local runs = #h.tx.runs
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("rest"))
			h.c4.advance(1)
			local r = h.one("rest")
			assert.equal("resting", r.outcome)
			assert.equal("pjlink_held", r.reason)
			assert.equal("none", transport.evidence(r))
			assert.truthy(r.msg:find("holds PJLink", 1, true))
			assert.equal(runs, #h.tx.runs, "a resting host is not contacted")
			h.tr:pjlink_at(HOST3, AT_Q, {}, h.cb("other"))
			assert.equal(runs + 1, #h.tx.runs, "another host is not resting")
			h.tx.runs[#h.tx.runs].greet("PJLINK 0 \r")
			h.tx.runs[#h.tx.runs].reply("%1CLSS=2\r")
			h.c4.advance(config.PJLINK_REST_MS)
			-- the rest's end: one try; one more busy starts the next, doubled
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("try"))
			assert.equal(runs + 2, #h.tx.runs)
			h.tx.runs[#h.tx.runs].finish({ outcome = "busy", written = false })
			h.c4.advance(1)
			assert.equal(h.c4.now_ms + 2 * config.PJLINK_REST_MS, h.tr:host_health(HOST2).rest_until)
			-- an answer ends it all
			h.c4.advance(2 * config.PJLINK_REST_MS)
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("ok"))
			h.tx.runs[#h.tx.runs].greet("PJLINK 0 \r")
			h.tx.runs[#h.tx.runs].reply("%1CLSS=2\r")
			h.c4.advance(1)
			assert.is_nil(h.tr:host_health(HOST2))
			assert.same({}, h.health, "the bound address's table never moved")
		end)

		it("clears its table VERIFY_MS after the last use, and not before a rest in progress ends", function()
			local h = harness({ config = { PJLINK_REST_MS = 200000, PJLINK_REST_MAX_MS = 400000 } })
			local function busy(host)
				h.tr:pjlink_at(host, AT_Q, {}, h.cb("busy" .. host))
				h.tx.runs[#h.tx.runs].finish({ outcome = "busy", written = false })
				h.c4.advance(1)
			end
			busy(HOST3)
			assert.equal("busy", h.tr:host_health(HOST3).state)
			h.c4.advance(config.VERIFY_MS)
			assert.is_nil(h.tr:host_health(HOST3), "a single busy is forgotten after one verification window")
			busy(HOST2)
			busy(HOST2)
			assert.equal("resting", h.tr:host_health(HOST2).state)
			h.c4.advance(config.VERIFY_MS + 1000)
			assert.equal("resting", h.tr:host_health(HOST2).state, "VERIFY_MS is shorter than this rest: it still holds")
			h.c4.advance(100000)
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("after"))
			assert.is_true(#h.tx.runs >= 3)
		end)

		it("ends a streak with another outcome, and leaves it for the outcomes that say nothing", function()
			local h = harness()
			local function outcome(o)
				h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("o" .. #h.tx.runs))
				h.tx.runs[#h.tx.runs].finish({ outcome = o, written = false })
				h.c4.advance(1)
			end
			outcome("busy")
			outcome("refused")
			outcome("busy")
			assert.equal(1, h.tr:host_health(HOST2).busy, "refused ended the streak")
			outcome("greeting_closed")
			assert.equal(1, h.tr:host_health(HOST2).busy, "a close before the greeting says nothing")
			outcome("busy")
			assert.equal("resting", h.tr:host_health(HOST2).state)
			-- a streak that another outcome ended leaves no "busy" host behind: nothing to report
			local quiet = harness()
			quiet.tr:pjlink_at(HOST3, AT_Q, {}, quiet.cb("a"))
			quiet.tx.runs[1].finish({ outcome = "busy", written = false })
			quiet.c4.advance(1)
			assert.equal("busy", quiet.tr:host_health(HOST3).state)
			quiet.tr:pjlink_at(HOST3, AT_Q, {}, quiet.cb("b"))
			quiet.tx.runs[2].finish({ outcome = "refused", written = false })
			quiet.c4.advance(1)
			assert.is_nil(quiet.tr:host_health(HOST3), "refused ended the run: not busy, not resting")
			assert.is_nil(quiet.tr:host_health("not a host table"), "a host that was never asked")
			assert.is_nil(quiet.tr:host_health(nil))
		end)

		it("ends a call tcp_tx never answers by the watchdog, frees the host, and stop cancels what runs", function()
			local h = harness()
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("silent"))
			h.tx.runs[1].greet("PJLINK 0 \r")
			h.c4.advance(config.CONNECT_MS + config.GREETING_MS + config.REPLY_MS + 5000)
			local r = h.one("silent")
			assert.equal("error", r.outcome)
			assert.equal("no_result", r.reason)
			assert.is_true(r.written, "the line was handed over")
			assert.equal("no result", h.tx.runs[1].cancelled)
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("next"))
			assert.equal(2, #h.tx.runs, "the host is free again")
			h.tr:pjlink_at(HOST3, AT_Q, {}, h.cb("running"))
			h.tr:stop()
			assert.equal("stopped", h.tx.runs[2].cancelled)
			assert.equal("stopped", h.tx.runs[3].cancelled)
			h.tx.runs[2].greet("PJLINK 0 \r")
			h.c4.advance(60000)
			assert.equal(0, #(h.got.next or {}) + #(h.got.running or {}), "nothing reported after stop")
		end)

		it("stays at its host when the bound address becomes that host: no note, the result keeps its host", function()
			local h = harness()
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("candidate"))
			h.addr = HOST2   -- the follow wrote the candidate as the bound address
			assert.equal("unknown", h.tr:health("pjlink").state)
			h.tx.runs[1].finish({ outcome = "busy", written = false })
			h.c4.advance(1)
			assert.equal("busy", h.one("candidate").outcome)
			assert.equal(HOST2, h.one("candidate").host)
			assert.equal("unknown", h.tr:health("pjlink").state, "an exchange of the candidate's is not the bound table's")
			h.tr:pjlink(INPT_Q, {}, h.cb("bound"))
			assert.equal(2, #h.tx.runs, "and it did not hold the bound slot: the read had ended")
		end)

		it("never has two connections to one host: a bound call waits out a pjlink_at read of the same host", function()
			local h = harness()
			h.tr:pjlink_at(HOST2, AT_Q, {}, h.cb("candidate"))
			h.addr = HOST2   -- the follow (or a click, or an undo) wrote the candidate as the bound address
			h.tr:pjlink(pjlink.line("INPT_SET", "32"), { op = "input_set" }, h.cb("bound"))
			h.c4.advance(1)
			assert.equal(1, #h.tx.runs, "no second connection to 4352 of that host")
			local r = h.one("bound")
			assert.equal("unusable", r.outcome)
			assert.equal("in_flight", r.reason)
			assert.is_false(r.written)
			assert.equal(HOST2, r.host)
			assert.same({}, h.health, "a refusal says nothing about the server: no busy, no rest started")
			assert.equal("unknown", h.tr:health("pjlink").state)
			-- the read ends; the next bound call goes
			h.tx.runs[1].greet("PJLINK 0 \r")
			h.tx.runs[1].reply("%1CLSS=2\r")
			h.c4.advance(1)
			assert.equal("replied", h.one("candidate").outcome)
			h.tr:pjlink(pjlink.line("INPT_SET", "32"), { op = "input_set" }, h.cb("again"))
			assert.equal(2, #h.tx.runs)
			assert.equal(HOST2, h.tx.runs[2].spec.host)
			assert.equal(4352, h.tx.runs[2].spec.port)
		end)

		it("never has two connections to one host: a pjlink_at read waits out an old bound exchange to that host", function()
			local h = harness()
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("old"))   -- bound at HOST, no greeting yet
			h.addr = HOST2                                            -- the binding moved away
			h.tr:pjlink_at(HOST, AT_Q, {}, h.cb("back"))                 -- and the old address is asked as a candidate
			h.c4.advance(1)
			assert.equal(1, #h.tx.runs)
			local r = h.one("back")
			assert.equal("unusable", r.outcome)
			assert.equal("in_flight", r.reason)
			assert.equal(HOST, r.host)
			assert.is_nil(h.tr:host_health(HOST), "a refusal starts no rest")
			h.tx.runs[1].finish({ outcome = "greeting_closed", written = false })
			h.c4.advance(1)
			h.tr:pjlink_at(HOST, AT_Q, {}, h.cb("later"))
			assert.equal(2, #h.tx.runs, "once the old exchange ended")
		end)

		it("logs the host and the line, and nothing secret", function()
			local h = harness({ password = PASSWORD })
			h.tr:pjlink_at(HOST2, pjlink.line("INF2_Q"), {}, h.cb("at"))
			h.tx.runs[1].greet("PJLINK 1 " .. SEED .. "\r")
			h.c4.advance(1)
			local seen = false
			for _, line in ipairs(lines) do
				assert.is_nil(line:find(PASSWORD, 1, true), line)
				assert.is_nil(line:find(SEED, 1, true), line)
				if line:find(HOST2, 1, true) then seen = true end
			end
			assert.is_true(seen, "the address is logged")
		end)
	end)

	describe("the new 4660 frames' no_reply is counted apart (ARA4, V53)", function()
		local restore
		before_each(function() restore = lend_audio_frames() end)
		after_each(function() restore() end)

		local function lost(h, id, op)
			h.tr:k01(id, { op = op }, h.cb("lost"))
			local link = h.tx.links[#h.tx.links]
			link.accept()
			h.c4.advance(1)
			link.timeout()
			h.c4.advance(1)
		end

		it("never marks 4660 mute while K01_AUDIO_COUNTS_TOWARD_MUTE is false, and counts what it saw", function()
			local h = harness()
			assert.is_false(config.K01_AUDIO_COUNTS_TOWARD_MUTE)
			local frames = { { "vol_up", "vol_step" }, { "vol_down", "vol_step" }, { "mute_key", "mute_key" } }
			for i = 1, 8 do
				local frame = frames[i % 3 + 1]
				lost(h, frame[1], frame[2])
				h.c4.advance(20000)
			end
			assert.not_equal("mute", h.tr:health("k01").state)
			assert.equal(8, h.tr:health("k01").audio_noreply)
			assert.is_true((h.tr:usable("k01", "power_off")), "the standby off keeps its path")
			assert.same({}, states(h, "k01"), "and 4660's state did not move")
			for _, r in ipairs(h.got.lost) do
				assert.equal("no_reply", r.outcome)
				assert.is_true(r.written)
				assert.equal("up", transport.evidence(r), "a lost reply is still evidence that the server listened")
			end
		end)

		it("still marks it mute for the plain frames, with the audio ones in between ignored", function()
			local h = harness()
			lost(h, "key_up", "key")
			lost(h, "vol_up", "vol_step")
			lost(h, "key_up", "key")
			lost(h, "mute_key", "mute_key")
			lost(h, "key_up", "key")
			assert.not_equal("mute", h.tr:health("k01").state, "three plain ones inside a minute are not a minute")
			h.c4.advance(60000)
			lost(h, "key_up", "key")
			assert.equal("mute", h.tr:health("k01").state)
			assert.equal(2, h.tr:health("k01").audio_noreply)
		end)

		it("ends the run of audio no_reply with an answer, and an answer to a plain frame does not", function()
			local h = harness()
			lost(h, "vol_up", "vol_step")
			lost(h, "vol_down", "vol_step")
			assert.equal(2, h.tr:health("k01").audio_noreply)
			h.tr:k01("key_up", { op = "key" }, h.cb("plain"))
			h.tx.links[#h.tx.links].accept()
			h.c4.advance(1)
			h.tx.links[#h.tx.links].reply("k01y\r")
			h.c4.advance(1)
			assert.equal(2, h.tr:health("k01").audio_noreply)
			h.tr:k01("vol_up", { op = "vol_step" }, h.cb("step"))
			h.tx.links[#h.tx.links].accept()
			h.c4.advance(1)
			local link = h.tx.links[#h.tx.links]
			assert.equal("k01sP201\r", link.sent[#link.sent])
			link.reply("k01y\r")
			h.c4.advance(1)
			assert.equal(0, h.tr:health("k01").audio_noreply)
			assert.equal("ok", h.tr:health("k01").state)
		end)

		it("feeds the mute counter as before when K01_AUDIO_COUNTS_TOWARD_MUTE is true", function()
			local h = harness({ config = { K01_AUDIO_COUNTS_TOWARD_MUTE = true } })
			lost(h, "vol_up", "vol_step")
			lost(h, "vol_down", "vol_step")
			h.c4.advance(60000)
			lost(h, "mute_key", "mute_key")
			assert.equal("mute", h.tr:health("k01").state)
			assert.equal(3, h.tr:health("k01").audio_noreply)
			assert.equal("k01_mute", h.tr:health("k01").reason)
		end)

		it("is reset with the table when the address changes", function()
			local h = harness()
			lost(h, "vol_up", "vol_step")
			assert.equal(1, h.tr:health("k01").audio_noreply)
			h.addr = HOST2
			assert.equal(0, h.tr:health("k01").audio_noreply or 0)
		end)
	end)

	describe("projector.health on its own (the seam of V61)", function()
		local function make(opts)
			opts = opts or {}
			local now = { ms = 1000 }
			local log_lines = {}
			local timers = {}
			local hl = health_mod.new({
				now = function() return now.ms end,
				timer = function(ms, fn)
					local t = { at = now.ms + ms, fn = fn }
					timers[#timers + 1] = t
					return { cancel = function() t.fn = nil end }
				end,
				log = { info = function(...) log_lines[#log_lines + 1] = string.format(...) end,
					warn = function() end, error = function(...) log_lines[#log_lines + 1] = string.format(...) end,
					debug = function() end },
				config = setmetatable(opts.config or {}, { __index = config }),
				on_health = opts.on_health,
				link_open = opts.link_open,
			})
			local function advance(ms)
				now.ms = now.ms + ms
				for _, t in ipairs(timers) do
					if t.fn and t.at <= now.ms then
						local fn = t.fn
						t.fn = nil
						fn()
					end
				end
			end
			return hl, advance, now, log_lines
		end

		it("starts both servers unknown, with their keys, and knows only those two", function()
			local hl = make()
			assert.equal("unknown", hl:state("pjlink"))
			assert.equal("not_contacted", hl:copy("k01").reason)
			assert.is_true(hl:has("pjlink"))
			assert.is_false(hl:has("udp"))
			assert.is_nil(hl:copy("udp"))
			assert.same({ false, "no such server: udp", "error" }, { hl:gate("udp") })
			for _, key in pairs(health_mod.STATE_REASON) do assert.is_true(queue.REASONS[key], key) end
		end)

		it("rests on its own timer and goes back to one try, with no help from the transport", function()
			local hl, advance = make()
			hl:note("pjlink", { outcome = "busy" })
			hl:note("pjlink", { outcome = "busy" })
			assert.equal("resting", hl:state("pjlink"))
			assert.is_false((hl:gate("pjlink")))
			advance(config.PJLINK_REST_MS)
			assert.equal("busy", hl:state("pjlink"))
			assert.is_true((hl:gate("pjlink")))
			hl:stop()
			hl:note("pjlink", { outcome = "replied" })
			assert.equal("busy", hl:state("pjlink"), "after stop nothing is noted")
		end)

		it("reads the kept link through ctx.link_open when it decides PJLink is off", function()
			local open = false
			local hl, advance = make({ link_open = function() return open end })
			hl:note("pjlink", { outcome = "refused" })
			advance(config.BOOT_WINDOW_MS)
			hl:note("pjlink", { outcome = "refused" })
			assert.equal("refused", hl:state("pjlink"), "the 4660 port has not answered")
			open = true
			hl:note("pjlink", { outcome = "refused" })
			assert.equal("off", hl:state("pjlink"))
			assert.equal("pjlink_off", hl:copy("pjlink").reason)
		end)

		it("reports a host as busy or resting, and as nothing when it is neither (host_info)", function()
			local hl, advance, now = make()
			assert.is_nil(hl:host_info(HOST2))
			hl:host_note(HOST2, { outcome = "busy" })
			assert.same({ state = "busy", busy = 1 }, hl:host_info(HOST2))
			hl:host_note(HOST2, { outcome = "refused" })
			assert.is_nil(hl:host_info(HOST2), "the run ended: a record with busy 0 and no rest is no state")
			assert.is_true((hl:host_gate(HOST2)))
			hl:host_note(HOST2, { outcome = "busy" })
			hl:host_note(HOST2, { outcome = "busy" })
			local info = hl:host_info(HOST2)
			assert.same({ "resting", 0, now.ms + config.PJLINK_REST_MS }, { info.state, info.busy, info.rest_until })
			advance(config.PJLINK_REST_MS)
			assert.same({ "busy", config.PJLINK_BUSY_LIMIT - 1 }, { hl:host_info(HOST2).state, hl:host_info(HOST2).busy },
				"after the rest: one try")
			hl:host_note(HOST2, { outcome = "replied" })
			assert.is_nil(hl:host_info(HOST2), "an answer clears the record")
			-- a limit of one: the rest begins at the first busy and leaves no busy count behind it
			local one, advance_one = make({ config = { PJLINK_BUSY_LIMIT = 1 } })
			one:host_note(HOST3, { outcome = "busy" })
			assert.equal("resting", one:host_info(HOST3).state)
			advance_one(config.PJLINK_REST_MS)
			assert.is_nil(one:host_info(HOST3), "the rest is over and nothing is counted: not busy")
			assert.is_true((one:host_gate(HOST3)))
		end)

		it("keeps a callback that raises from stopping the table", function()
			local hl, _, _, log_lines = make({ on_health = function() error("boom") end })
			hl:note("k01", { outcome = "replied" })
			assert.equal("ok", hl:state("k01"))
			assert.truthy(log_lines[#log_lines]:find("on_health failed", 1, true))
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
			-- G1: what reaches the thread once the holder lets go is only the harmless read of a connection given up
			-- before its greeting, at most one a try: never a caller's line, never a connection with nothing on it
			local rx = h.pj:log({ server = "pjlink", kind = "rx" })
			for _, e in ipairs(rx) do assert.equal("%1CLSS ?\\r", e.bytes) end
			assert.is_true(#rx <= asked, "one harmless read a try at most")
		end)

		it("#55 G1: a connection given up at its greeting carries the harmless read before anything closes it; the "
			.. "projector answers it and the caller's line never goes", function()
			local h = harness({ real = true })
			local seq = h.pj:count({})
			h.pj:fault("greeting_delay", { server = "pjlink", count = 1, params = { ms = config.GREETING_MS + 500 } })
			h.tr:pjlink(pjlink.line("INPT_SET", "33"), { op = "input_set" }, h.cb("set"))
			-- GREETING_MS after OnConnect, which the fake runtime reports within a millisecond or two of the Connect
			h.c4.advance(config.GREETING_MS + 2)
			local r = h.one("set")
			assert.equal("busy", r.outcome)
			assert.is_false(r.written)
			h.c4.advance(2000)
			local rx = {}
			for _, e in ipairs(h.pj:log({ server = "pjlink", kind = "rx" })) do
				if e.seq > seq then rx[#rx + 1] = e.bytes end
			end
			assert.same({ "%1CLSS ?\\r" }, rx, "the harmless read alone reached the projector")
			assert.equal("hdmi1", h.pj:get("source"), "the given-up input set never went")
			assert.equal(0, h.stats.live[4352], "the connection ended once the projector served it")
			-- the next exchange is served at once
			h.tr:pjlink(INPT_Q, { op = "input_read" }, h.cb("next"))
			h.c4.advance(100)
			assert.equal("replied", h.one("next").outcome)
			assert.equal(1, h.stats.max[4352], "never two of its own at once")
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
			-- the key ran once, whatever its lost reply: the unit shows its power-off dialog (the standby follows the
			-- countdown or the OK), as the remote's own key does
			assert.equal(1, h.pj:count({ kind = "exec", action = "power:standby_key" }))
			assert.is_true(h.pj:get("power") == "shutting_down" or h.pj:get("power") == "standby", h.pj:get("power"))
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

		it("pjlink_at reads a candidate while the bound address is another host, and leaves the bound table alone", function()
			local h = harness({ real = true })
			h.addr = HOST2
			h.tr:pjlink_at(HOST, pjlink.line("INF2_Q"), { op = "verify" }, h.cb("candidate"))
			h.tr:pjlink_at(HOST3, pjlink.line("CLSS_Q"), { op = "verify" }, h.cb("silent"))
			h.c4.advance(config.CONNECT_MS + 100)
			local r = h.one("candidate")
			assert.equal("replied", r.outcome)
			assert.equal(HOST, r.host)
			assert.equal("LTV-3500Pro", r.reply.value)
			assert.equal(1, h.pj:count({ server = "pjlink", kind = "accept" }))
			assert.equal(1, h.pj:count({ server = "pjlink", kind = "rx" }), "one line, one connection")
			local silent = h.one("silent")
			assert.equal("connect_timeout", silent.outcome)
			assert.equal("silent", transport.evidence(silent))
			assert.equal(HOST3, silent.host)
			assert.equal("unknown", h.tr:health("pjlink").state, "the bound table is the bound address's alone")
			assert.same({}, h.health)
		end)

		it("pjlink_at never answers a seed: a candidate with a password gets no digest and not the read, only the "
			.. "harmless one, which it refuses and closes, freeing its thread (G2; FW 08 R2.1)", function()
			local h = harness({ real = true, password = PASSWORD, fake = { set = { ["settings.password"] = PASSWORD } } })
			h.addr = HOST2
			h.tr:pjlink_at(HOST, pjlink.line("INF2_Q"), { op = "verify" }, h.cb("candidate"))
			h.c4.advance(200)
			local r = h.one("candidate")
			assert.equal("auth_required", r.outcome)
			assert.is_false(r.written)
			local rx = h.pj:log({ server = "pjlink", kind = "rx" })
			assert.equal(1, #rx, "one line reached the projector's reader")
			assert.same({ transport.HARMLESS }, writes_of(h.c4), "the harmless read, with no digest in front")
			assert.equal(0, h.password_calls)
			assert.is_nil(h.pj:pjlink_thread(), "the projector's PJLink thread is free")
			assert.equal(0, h.stats.live[4352], "and the connection is gone")
		end)

		it("the digest gate over the wire: unverified sends no digest and not the line, only the harmless read; verified "
			.. "authenticates", function()
			local h = harness({ real = true, password = PASSWORD, fake = { set = { ["settings.password"] = PASSWORD } } })
			h.verified = false
			h.tr:pjlink(pjlink.line("INPT_SET", "33"), { op = "input_set" }, h.cb("held"))
			h.c4.advance(200)
			local r = h.one("held")
			assert.equal("unverified", r.outcome)
			assert.is_false(r.written)
			local rx = h.pj:log({ server = "pjlink", kind = "rx" })
			assert.equal(1, #rx)
			assert.same({ transport.HARMLESS }, writes_of(h.c4), "no digest and not the input set: the harmless read alone")
			assert.equal("hdmi1", h.pj:get("source"), "the input did not change")
			assert.equal("unknown", h.tr:health("pjlink").state)
			assert.is_nil(h.pj:pjlink_thread(), "the projector refused it and freed its thread")
			h.verified = true
			h.tr:pjlink(pjlink.line("INPT_SET", "33"), { op = "input_set" }, h.cb("go"))
			h.c4.advance(200)
			assert.equal("replied", h.one("go").outcome)
			assert.equal("hdmi3", h.pj:get("source"))
			assert.equal(2, h.pj:count({ server = "pjlink", kind = "rx" }))
			assert.equal("ok", h.tr:health("pjlink").state)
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
