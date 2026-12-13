-- common/tcp_tx.lua (docs/v1-design.md section 4.2, the steps of 5.1 and
-- 5.3, the result table of 4.1). Two halves:
--
-- 1. A scripted client of the spec's own, built from the SDK pages of the
--    C4LuaTCPClient (~/c4-tools/reference/docs-driverworks-api/source/includes/
--    14_lua_tcp_client/): the spec plays Director and fires every callback
--    itself, also out of turn and after Close, which no fake runtime does.
--    Time is the spec's own clock.
-- 2. The fake runtime's C4:CreateTCPClient() (tests/helpers/fake_c4.lua)
--    through its transport hook, against the Lua fake projector
--    (tests/helpers/fake_projector.lua, docs/fake-projector-design.md 7.5).
--
-- Placeholders only: projector 10.0.2.160, password TEST-PASSWORD-NOT-REAL.
-- No socket is opened and no packet sent.
local tcp_tx = require("common.tcp_tx")
local md5 = require("common.md5")

local HOST = "10.0.2.160"

-- A clock with timers: ctx.now and ctx.timer (ms >= 1, a handle with cancel).
local function new_clock()
	local clock = { now = 0, timers = {}, seq = 0 }
	function clock.timer(ms, fn)
		assert(type(ms) == "number" and ms >= 1 and ms % 1 == 0, "timer ms must be a whole number >= 1")
		clock.seq = clock.seq + 1
		local t = { due = clock.now + ms, fn = fn, seq = clock.seq, active = true }
		clock.timers[#clock.timers + 1] = t
		return { cancel = function() t.active = false end }
	end
	function clock.advance(ms)
		local target = clock.now + ms
		while true do
			local best
			for _, t in ipairs(clock.timers) do
				if t.active and t.due <= target and (not best or t.due < best.due
					or (t.due == best.due and t.seq < best.seq)) then
					best = t
				end
			end
			if not best then break end
			best.active = false
			if best.due > clock.now then clock.now = best.due end
			best.fn()
		end
		clock.now = target
	end
	function clock.pending()
		local n = 0
		for _, t in ipairs(clock.timers) do if t.active then n = n + 1 end end
		return n
	end
	return clock
end

-- A C4LuaTCPClient as its SDK pages describe it: the setters return the
-- client (_6, _7, _8, _9), Connect returns the client or nil (_3), Option
-- the client or nil (_11), ReadUntil takes a function answering fulfilled,
-- bytes to remove and replacement data (_13), Write as in _1-Overview.md,
-- Close (_2). Director's side: connect(), data(bytes) (a pending read is
-- satisfied from the buffer), err(code, msg), disconnect(code, msg) and
-- raw_read(data); each fires whatever the client's state, so a spec can
-- deliver a callback late.
local function new_client(behaviour)
	behaviour = behaviour or {}
	local c = { calls = {}, writes = {}, buffer = "", cb = {}, options = {}, closed = false }
	local function rec(name, ...) c.calls[#c.calls + 1] = { name, ... } end
	for _, pair in ipairs({ { "OnConnect", "connect" }, { "OnRead", "read" }, { "OnError", "error" },
		{ "OnDisconnect", "disconnect" } }) do
		c[pair[1]] = function(self, fn)
			rec(pair[1])
			self.cb[pair[2]] = fn
			return self
		end
	end
	function c:Connect(host, port)
		rec("Connect", host, port)
		self.host, self.port = host, port
		if behaviour.connect_nil then return nil end
		return self
	end
	function c:Option(name, value)
		rec("Option", name, value)
		if behaviour.option_nil then return nil end
		self.options[name] = value
		return self
	end
	function c:Write(data)
		rec("Write", data)
		if behaviour.write_raises then error("socket gone") end
		self.writes[#self.writes + 1] = data
		return self
	end
	function c:ReadUntil(fn)
		rec("ReadUntil")
		self.reader = fn
		return self
	end
	function c:Close(flush)
		rec("Close", flush)
		self.closed = true
	end
	-- Director's side.
	function c:connect() self.cb.connect(self) end
	function c:err(code, msg) self.cb.error(self, code, msg) end
	function c:disconnect(code, msg) self.cb.disconnect(self, code or 0, msg or "") end
	function c:raw_read(data) self.cb.read(self, data) end
	function c:data(bytes)
		self.buffer = self.buffer .. bytes
		while self.reader and self.buffer ~= "" do
			local ok, n, replace = self.reader(self.buffer)
			if not ok then
				if type(n) == "number" and n > 0 then self.buffer = self.buffer:sub(n + 1) end
				return
			end
			n = type(n) == "number" and n or #self.buffer
			local out = self.buffer:sub(1, n)
			self.buffer = self.buffer:sub(n + 1)
			if replace ~= nil and not behaviour.ignore_replace then out = replace end
			self.reader = nil
			self.cb.read(self, out)
		end
	end
	function c:count(name)
		local n = 0
		for _, call in ipairs(self.calls) do if call[1] == name then n = n + 1 end end
		return n
	end
	function c:index(name)
		for i, call in ipairs(self.calls) do if call[1] == name then return i end end
		return nil
	end
	return c
end

local function quiet_log()
	local lines = {}
	local log = {}
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		log[level] = function(fmt, ...) lines[#lines + 1] = level .. " " .. string.format(fmt, ...) end
	end
	return log, lines
end

-- A tx on the spec's clock; every client it creates is kept in `clients`.
local function setup(opts)
	opts = opts or {}
	local clock = new_clock()
	local clients = {}
	local log, lines = quiet_log()
	local tx = tcp_tx.new({
		client = function()
			local c = new_client(opts.behaviour)
			clients[#clients + 1] = c
			return c
		end,
		timer = clock.timer,
		now = function() return clock.now end,
		log = log,
		config = opts.config,
	})
	return { tx = tx, clients = clients, clock = clock, lines = lines }
end

local function recorder()
	local got = {}
	return got, function(...) got[#got + 1] = { ... } end
end

local function pjlink_opts(on_line, extra)
	local o = { host = HOST, port = 4352, connect_ms = 3000, nodelay = true,
		greeting = { ms = 3000, max = 64, on_line = on_line }, reply = { ms = 5000, max = 256 } }
	for k, v in pairs(extra or {}) do o[k] = v end
	return o
end

-- A stand-in for the transport's greeting rule (the codec strips the raw line).
local function line_for(greeting_line)
	if greeting_line:gsub("^[%z ]+", ""):find("^PJLINK 0") then return "%1INPT ?\r" end
	return nil, "not_pjlink"
end

describe("common.tcp_tx", function()
	after_each(function() tcp_tx.invalidate() end)

	describe("an exchange", function()
		it("connects with nodelay, reads the greeting, writes in that callback, reads one reply, closes", function()
			local s = setup()
			local got, done = recorder()
			s.tx:exchange(pjlink_opts(line_for), done)
			local c = s.clients[1]
			assert.equal(1, #s.clients)
			assert.is_true(c.options.nodelay)
			assert.is_true(c:index("Option") < c:index("Connect"))
			assert.same({ "Connect", HOST, 4352 }, c.calls[c:index("Connect")])
			s.clock.advance(40)
			c:connect()
			s.clock.advance(10)
			c:data("PJLINK 0 \r")
			-- on_line ran inside OnRead and its bytes went out in that callback.
			assert.same({ "%1INPT ?\r" }, c.writes)
			s.clock.advance(20)
			c:data("%1INPT=31\r")
			assert.is_true(c.closed)
			assert.same({ "Close", false }, c.calls[c:index("Close")])
			assert.equal(0, #got)   -- done waits for the 1 ms timer
			s.clock.advance(1)
			assert.equal(1, #got)
			local r = got[1][1]
			assert.equal("replied", r.outcome)
			assert.is_true(r.written)
			assert.equal("%1INPT=31\r", r.line)
			assert.equal("PJLINK 0 \r", r.greeting)
			assert.same({ connect = 40, greeting = 10, reply = 20 }, r.t)
			assert.equal(70, r.at)
			assert.equal(1, c:count("Write"))
			assert.equal(1, c:count("Connect"))
			assert.equal(0, s.clock.pending())
		end)

		it("without a greeting writes in OnConnect; without a reply it ends connected", function()
			local s = setup()
			local got, done = recorder()
			s.tx:exchange({ host = HOST, port = 4660, write = "k01sU000\r", reply = { ms = 3000, max = 128 } }, done)
			local c = s.clients[1]
			assert.is_nil(c.options.nodelay)
			c:connect()
			assert.same({ "k01sU000\r" }, c.writes)
			c:data("k01y\r")
			s.clock.advance(1)
			assert.equal("replied", got[1][1].outcome)
			assert.equal("k01y\r", got[1][1].line)

			s.tx:exchange({ host = HOST, port = 4660, write = "k01sU001\r" }, done)
			s.clients[2]:connect()
			s.clock.advance(1)
			assert.equal("connected", got[2][1].outcome)
			assert.is_true(got[2][1].written)
			assert.is_true(s.clients[2].closed)
		end)

		it("skips blank lines and takes CR, LF or CR LF as the end; the raw line goes to the caller", function()
			local s = setup()
			local got, done = recorder()
			s.tx:exchange(pjlink_opts(line_for), done)
			local c = s.clients[1]
			c:connect()
			c:data("\0\0PJLINK 0 \r\n")
			assert.equal(1, #c.writes)
			c:data("\r\n \r\0")
			assert.is_false(c.closed)   -- blank lines are not the reply
			c:data("%2RCNC=OK\r\r")
			s.clock.advance(1)
			assert.equal("replied", got[1][1].outcome)
			-- The NUL that ended the blanks is part of the next line: raw, for the codec to strip.
			assert.equal("\0%2RCNC=OK\r", got[1][1].line)
			assert.equal("\0\0PJLINK 0 \r", got[1][1].greeting)

			s.tx:exchange({ host = HOST, port = 4352, reply = { ms = 1000, max = 64 } }, done)
			s.clients[2]:connect()
			s.clients[2]:data("%1INPT=32\n%1INPT=33\r")
			s.clock.advance(1)
			assert.equal("%1INPT=32\n", got[2][1].line)
		end)

		it("works when Director hands OnRead the bytes instead of the reader's value", function()
			local s = setup({ behaviour = { ignore_replace = true } })
			local got, done = recorder()
			s.tx:exchange(pjlink_opts(line_for), done)
			local c = s.clients[1]
			c:connect()
			c:data("PJLINK 0 \r")
			c:data("\r%1INPT=31\r")
			s.clock.advance(1)
			assert.equal("replied", got[1][1].outcome)
			assert.equal("%1INPT=31\r", got[1][1].line)
		end)

		describe("ends in every outcome of section 4.1 it owns", function()
			local function run_to(script, opts, setup_opts)
				local s = setup(setup_opts)
				local got, done = recorder()
				local run = s.tx:exchange(opts or pjlink_opts(line_for), done)
				script(s.clients[1], s, run)
				s.clock.advance(10000)
				assert.equal(1, #got, "done runs once")
				return got[1][1], s.clients[1], s
			end

			it("refused: OnError 111 before OnConnect", function()
				local r, c = run_to(function(c) c:err(111, "Connection refused") end)
				assert.equal("refused", r.outcome)
				assert.is_false(r.written)
				assert.equal(111, r.code)
				assert.equal("Connection refused", r.msg)
				assert.equal(0, c:count("Write"))
			end)

			it("unreachable: any other OnError before OnConnect", function()
				local r = run_to(function(c) c:err(113, "No route to host") end)
				assert.equal("unreachable", r.outcome)
				assert.equal(113, r.code)
			end)

			it("connect_timeout: a connect that never reports, closed by its deadline", function()
				local r, c, s = run_to(function(c, s)
					s.clock.advance(2999)
					assert.is_false(c.closed)
					s.clock.advance(1)
					assert.is_true(c.closed)
					-- Close cancels the pending connect; its OnError (and anything else) is ignored.
					c:err(125, "Operation canceled")
					c:connect()
					c:data("PJLINK 0 \r")
				end)
				assert.equal("connect_timeout", r.outcome)
				assert.equal(3000, r.t.connect)
				assert.equal(0, c:count("Write"))
				assert.equal(0, s.clock.pending())
			end)

			it("error: Connect returning nil, at once", function()
				local r, c = run_to(function() end, nil, { behaviour = { connect_nil = true } })
				assert.equal("error", r.outcome)
				assert.equal(0, r.at)
				assert.is_true(c.closed)
			end)

			it("busy: the connection is accepted and no greeting comes", function()
				local r, c = run_to(function(c, s)
					c:connect()
					s.clock.advance(3000)
					c:data("PJLINK 0 \r")   -- too late
				end)
				assert.equal("busy", r.outcome)
				assert.is_false(r.written)
				assert.equal(3000, r.t.greeting)
				assert.equal(0, c:count("Write"))
			end)

			it("greeting_closed: closed before the greeting", function()
				local r = run_to(function(c)
					c:connect()
					c:disconnect(0, "")
				end)
				assert.equal("greeting_closed", r.outcome)
				assert.is_nil(r.code)
			end)

			it("overflow: a greeting longer than max, with or without its terminator", function()
				local r, c = run_to(function(c)
					c:connect()
					c:data(string.rep("P", 65) .. "\r")
				end)
				assert.equal("overflow", r.outcome)
				assert.equal(0, c:count("Write"))
				r = run_to(function(cl)
					cl:connect()
					cl:data(string.rep("P", 40))
					cl:data(string.rep("P", 40))
				end)
				assert.equal("overflow", r.outcome)
			end)

			it("the greeting's verdict: not_pjlink, auth_required, auth_rejected, with nothing written", function()
				for _, reason in ipairs({ "not_pjlink", "auth_required", "auth_rejected" }) do
					local r, c = run_to(function(c)
						c:connect()
						c:data("PJLINK 1 498e4a67\r")
					end, pjlink_opts(function() return nil, reason end))
					assert.equal(reason, r.outcome)
					assert.is_false(r.written)
					assert.equal("PJLINK 1 498e4a67\r", r.greeting)
					assert.equal(0, c:count("Write"))
					assert.is_true(c.closed)
				end
			end)

			it("error: on_line raises; nothing is written", function()
				local r, c = run_to(function(c)
					c:connect()
					c:data("PJLINK 0 \r")
				end, pjlink_opts(function() error("codec broke") end))
				assert.equal("error", r.outcome)
				assert.matches("codec broke", r.msg)
				assert.equal(0, c:count("Write"))
			end)

			it("replied with an authenticated line: the digest prefix is written, never logged", function()
				local password = "TEST-PASSWORD-NOT-REAL"
				local digest
				local s = setup()
				local got, done = recorder()
				s.tx:exchange(pjlink_opts(function(line)
					local seed = line:match("^PJLINK 1 (%x+)")
					digest = md5.hex(seed .. password)
					return digest .. "%1POWR ?\r"
				end), done)
				local c = s.clients[1]
				c:connect()
				c:data("PJLINK 1 498e4a67\r")
				c:data("%1POWR=1\r")
				s.clock.advance(1)
				assert.equal("replied", got[1][1].outcome)
				assert.equal(md5.hex("498e4a67" .. password), digest)
				assert.same({ digest .. "%1POWR ?\r" }, c.writes)
				for _, line in ipairs(s.lines) do
					assert.is_nil(line:find(digest, 1, true))
					assert.is_nil(line:find("POWR", 1, true))
				end
			end)

			it("no_reply: closed after the write with nothing", function()
				local r = run_to(function(c)
					c:connect()
					c:data("PJLINK 0 \r")
					c:disconnect(0, "")
				end)
				assert.equal("no_reply", r.outcome)
				assert.is_true(r.written)
			end)

			it("reply_closed: closed after part of a reply", function()
				local r = run_to(function(c)
					c:connect()
					c:data("PJLINK 0 \r")
					c:data("%1IN")
					c:disconnect(104, "Connection reset by peer")
				end)
				assert.equal("reply_closed", r.outcome)
				assert.is_true(r.written)
				assert.equal(104, r.code)
			end)

			it("reply_timeout: no reply within reply.ms; a late reply changes nothing", function()
				local r, c = run_to(function(c, s)
					c:connect()
					c:data("PJLINK 0 \r")
					s.clock.advance(4999)
					assert.is_false(c.closed)
					s.clock.advance(1)
					assert.is_true(c.closed)
					c:data("%1INPT=31\r")
					c:raw_read({ line = "%1INPT=31\r" })
				end)
				assert.equal("reply_timeout", r.outcome)
				assert.is_true(r.written)
				assert.equal(5000, r.t.reply)
				assert.equal(1, c:count("Write"))
			end)

			it("overflow: a reply longer than max", function()
				local r = run_to(function(c)
					c:connect()
					c:data("PJLINK 0 \r")
					c:data("%1NAME=" .. string.rep("x", 300) .. "\r")
				end)
				assert.equal("overflow", r.outcome)
				assert.is_true(r.written)
			end)

			it("error: OnError after OnConnect", function()
				local r = run_to(function(c)
					c:connect()
					c:data("PJLINK 0 \r")
					c:err(32, "Broken pipe")
				end)
				assert.equal("error", r.outcome)
				assert.is_true(r.written)
				assert.equal(32, r.code)
			end)

			it("error: a write that fails, counted as written", function()
				local r, c = run_to(function(c)
					c:connect()
					c:data("PJLINK 0 \r")
				end, nil, { behaviour = { write_raises = true } })
				assert.equal("error", r.outcome)
				assert.is_true(r.written)
				assert.matches("socket gone", r.msg)
				assert.is_true(c.closed)
				assert.equal(1, c:count("ReadUntil"))   -- the greeting's; none after the failed write
			end)

			it("cancelled: run:cancel(reason), in any step; a cancel after the end does nothing", function()
				local r, c = run_to(function(c, s, run)
					run:cancel("address changed")
					c:err(125, "Operation canceled")
					s.clock.advance(1)
					run:cancel("again")
				end)
				assert.equal("cancelled", r.outcome)
				assert.equal("address changed", r.msg)
				assert.is_true(c.closed)
				r = run_to(function(cl, _, run)
					cl:connect()
					cl:data("PJLINK 0 \r")
					run:cancel("stop")
					cl:data("%1INPT=31\r")
				end)
				assert.equal("cancelled", r.outcome)
				assert.is_true(r.written)
			end)

			it("error: options it cannot use, without creating a client", function()
				local s = setup()
				local got, done = recorder()
				s.tx:exchange({ port = 4352 }, done)
				s.tx:exchange({ host = HOST, port = 0 }, done)
				s.tx:exchange({ host = HOST, port = 4352, greeting = { ms = 1 } }, done)
				s.clock.advance(1)
				assert.equal(3, #got)
				for _, g in ipairs(got) do assert.equal("error", g[1].outcome) end
				assert.equal(0, #s.clients)
			end)
		end)

		it("calls done from a 1 ms timer, so done can start the next exchange", function()
			local s = setup()
			local outcomes = {}
			local second
			s.tx:exchange(pjlink_opts(line_for), function(r)
				outcomes[#outcomes + 1] = r.outcome
				second = s.tx:exchange(pjlink_opts(line_for), function(r2) outcomes[#outcomes + 1] = r2.outcome end)
			end)
			s.clients[1]:connect()
			s.clients[1]:data("PJLINK 0 \r")
			s.clients[1]:data("%1INPT=31\r")
			assert.equal(1, #s.clients)
			s.clock.advance(1)
			assert.is_truthy(second)
			assert.equal(2, #s.clients)
			s.clients[2]:err(111, "Connection refused")
			s.clock.advance(1)
			assert.same({ "replied", "refused" }, outcomes)
		end)

		it("keeps the callbacks of an exchange that ended from acting, whatever arrives", function()
			local s = setup()
			local got, done = recorder()
			s.tx:exchange(pjlink_opts(line_for), done)
			local c = s.clients[1]
			c:connect()
			c:data("PJLINK 0 \r")
			c:data("%1INPT=31\r")
			s.clock.advance(1)
			c:connect()
			c:data("PJLINK 0 \r")
			c:raw_read({ line = "PJLINK 0 \r" })
			c:err(104, "Connection reset by peer")
			c:disconnect(0, "")
			s.clock.advance(10000)
			assert.equal(1, #got)
			assert.equal(1, #c.writes)
			assert.equal(1, c:count("Close"))
		end)

		it("logs the error of a done that raises, and runs the next callback", function()
			local s = setup()
			local ran = false
			s.tx:exchange({ host = HOST, port = 4352 }, function() error("caller bug") end)
			s.tx:exchange({ host = HOST, port = 4352 }, function() ran = true end)
			s.clients[1]:err(111, "Connection refused")
			s.clients[2]:err(111, "Connection refused")
			s.clock.advance(1)
			assert.is_true(ran)
			local found = false
			for _, line in ipairs(s.lines) do if line:find("caller bug", 1, true) then found = true end end
			assert.is_true(found)
		end)

		it("with CLOSE_FROM_TIMER closes from the 1 ms timer, before done, never inside OnRead", function()
			local s = setup({ config = { CLOSE_FROM_TIMER = true } })
			local closed_at_done
			s.tx:exchange(pjlink_opts(line_for), function() closed_at_done = s.clients[1].closed end)
			local c = s.clients[1]
			c:connect()
			c:data("PJLINK 0 \r")
			c:data("%1INPT=31\r")
			assert.is_false(c.closed)
			c:data("junk\r")   -- the exchange is over: ignored
			s.clock.advance(1)
			assert.is_true(c.closed)
			assert.is_true(closed_at_done)
			assert.equal(1, c:count("Close"))
		end)
	end)

	describe("a kept link", function()
		local function open_link(s, opts)
			local opened, on_open = recorder()
			local closed, on_closed = recorder()
			local link = s.tx:open(opts or { host = HOST, port = 4660, connect_ms = 3000, nodelay = true },
				on_open, on_closed)
			return link, opened, closed, s.clients[#s.clients]
		end

		it("opens once with nodelay, then carries one frame at a time", function()
			local s = setup()
			local link, opened, closed, c = open_link(s)
			assert.is_true(c.options.nodelay)
			assert.is_false(link:is_open())
			s.clock.advance(5)
			c:connect()
			assert.is_true(link:is_open())
			assert.equal(0, #opened)
			s.clock.advance(1)
			assert.equal("connected", opened[1][1].outcome)
			assert.equal(5, opened[1][1].t.connect)
			local got, done = recorder()
			link:send("k01sU000\r", { ms = 3000, max = 128 }, done)
			assert.same({ "k01sU000\r" }, c.writes)
			s.clock.advance(7)
			c:data("k01y\r")
			s.clock.advance(1)
			assert.equal("replied", got[1][1].outcome)
			assert.equal("k01y\r", got[1][1].line)
			assert.is_true(got[1][1].written)
			assert.equal(7, got[1][1].t.reply)
			link:send("k01sU001\r", { ms = 3000, max = 128 }, done)
			c:data("k01n\r")
			s.clock.advance(1)
			assert.equal("k01n\r", got[2][1].line)
			assert.equal(1, #s.clients)
			assert.equal(1, c:count("Connect"))
			assert.equal(0, #closed)
			assert.is_true(link:is_open())
		end)

		it("refuses a send while one is pending, and one before it opens or after it closed", function()
			local s = setup()
			local link, _, _, c = open_link(s)
			local early, on_early = recorder()
			link:send("k01sU000\r", { ms = 3000 }, on_early)
			c:connect()
			local first, on_first = recorder()
			local second, on_second = recorder()
			link:send("k01sU000\r", { ms = 3000 }, on_first)
			link:send("k01sU001\r", { ms = 3000 }, on_second)
			s.clock.advance(1)
			assert.equal("error", early[1][1].outcome)
			assert.equal("the link is not open", early[1][1].msg)
			assert.equal("error", second[1][1].outcome)
			assert.equal("a send is pending", second[1][1].msg)
			assert.is_false(second[1][1].written)
			assert.same({ "k01sU000\r" }, c.writes)
			c:data("k01y\r")
			s.clock.advance(1)
			assert.equal("replied", first[1][1].outcome)
			link:close("projector off")
			local after, on_after = recorder()
			link:send("k01sU000\r", { ms = 3000 }, on_after)
			s.clock.advance(1)
			assert.equal("the link is closed", after[1][1].msg)
			assert.equal(1, #c.writes)
		end)

		it("closes itself after a reply_timeout; a late reply is never taken for the next frame's", function()
			local s = setup()
			local link, _, closed, c = open_link(s)
			c:connect()
			local got, done = recorder()
			link:send("k01sU000\r", { ms = 3000, max = 128 }, done)
			s.clock.advance(3000)
			assert.is_true(c.closed)
			assert.is_false(link:is_open())
			c:data("k01y\r")   -- the late reply, on the closed client
			s.clock.advance(1)
			assert.equal(1, #got)
			assert.equal("reply_timeout", got[1][1].outcome)
			assert.is_true(got[1][1].written)
			assert.same({ { "reply_timeout" } }, closed)
		end)

		it("closes itself when bytes arrive while no send waits; a stray CR or LF is harmless", function()
			local s = setup()
			local link, _, closed, c = open_link(s)
			c:connect()
			c:data("\r\n")
			assert.is_true(link:is_open())
			local got, done = recorder()
			link:send("k01sU000\r", { ms = 3000 }, done)
			c:data("k01y\r")
			c:data("k0")   -- half of something late, while nothing waits
			assert.is_false(link:is_open())
			assert.is_true(c.closed)
			s.clock.advance(1)
			assert.equal("replied", got[1][1].outcome)
			assert.same({ { "unexpected_data" } }, closed)
		end)

		it("ends on OnDisconnect or OnError: the waiting send first, then on_closed, once", function()
			local s = setup()
			local order = {}
			local link = s.tx:open({ host = HOST, port = 4660 }, function() end,
				function(why) order[#order + 1] = "closed:" .. why end)
			local c = s.clients[1]
			c:connect()
			link:send("k01sU000\r", { ms = 3000 }, function(r) order[#order + 1] = "send:" .. r.outcome end)
			c:disconnect(0, "")
			c:disconnect(0, "")
			c:err(104, "Connection reset by peer")
			s.clock.advance(1)
			assert.same({ "send:reply_closed", "closed:disconnected" }, order)

			order = {}
			local link2 = s.tx:open({ host = HOST, port = 4660 }, function() end,
				function(why, detail) order[#order + 1] = "closed:" .. why .. ":" .. tostring(detail) end)
			local c2 = s.clients[2]
			c2:connect()
			link2:send("k01sU000\r", { ms = 3000 }, function(r) order[#order + 1] = "send:" .. r.outcome end)
			c2:err(104, "Connection reset by peer")
			s.clock.advance(1)
			assert.same({ "send:error", "closed:error:Connection reset by peer" }, order)

			order = {}
			s.tx:open({ host = HOST, port = 4660 }, function() end, function(why) order[#order + 1] = why end)
			s.clients[3]:connect()
			s.clients[3]:disconnect(0, "")
			s.clock.advance(1)
			assert.same({ "disconnected" }, order)
		end)

		it("ends on a write that fails, the frame counted as written", function()
			local s = setup({ behaviour = { write_raises = true } })
			local link, _, closed, c = open_link(s)
			c:connect()
			local got, done = recorder()
			link:send("k01s`000\r", { ms = 3000 }, done)
			s.clock.advance(1)
			assert.equal("error", got[1][1].outcome)
			assert.is_true(got[1][1].written)
			assert.is_false(link:is_open())
			assert.is_true(c.closed)
			assert.equal("error", closed[1][1])
		end)

		it("reports a connect failure through on_open only", function()
			local cases = {
				{ function(c) c:err(111, "Connection refused") end, "refused" },
				{ function(c) c:err(110, "Connection timed out") end, "unreachable" },
				{ function(_, s) s.clock.advance(3000) end, "connect_timeout" },
				{ function(_, _, link) link:close("address changed") end, "cancelled" },
			}
			for _, case in ipairs(cases) do
				local s = setup()
				local link, opened, closed, c = open_link(s)
				case[1](c, s, link)
				c:connect()   -- late: ignored
				s.clock.advance(5000)
				assert.equal(1, #opened)
				assert.equal(case[2], opened[1][1].outcome)
				assert.equal(0, #closed)
				assert.is_false(link:is_open())
			end
			local s = setup({ behaviour = { connect_nil = true } })
			local _, opened = open_link(s)
			s.clock.advance(1)
			assert.equal("error", opened[1][1].outcome)
		end)

		it("close(why): the waiting send ends cancelled, then on_closed(why)", function()
			local s = setup()
			local link, _, closed, c = open_link(s)
			c:connect()
			local got, done = recorder()
			link:send("k01sU000\r", { ms = 3000 }, done)
			link:close("projector off")
			link:close("twice")
			c:data("k01y\r")
			s.clock.advance(5000)
			assert.equal("cancelled", got[1][1].outcome)
			assert.is_true(got[1][1].written)
			assert.same({ { "projector off", "projector off" } }, closed)
			assert.equal(1, c:count("Close"))
		end)

		it("reopens as a new link; the old client's late callbacks touch nothing", function()
			local s = setup()
			local link, _, closed, old = open_link(s)
			old:connect()
			local got, done = recorder()
			link:send("k01sU000\r", { ms = 3000 }, done)
			s.clock.advance(3001)
			assert.equal("reply_timeout", got[1][1].outcome)
			assert.equal(1, #closed)

			local link2, opened2, closed2, new = open_link(s)
			assert.are_not.equal(old, new)
			new:connect()
			link2:send("k01sU001\r", { ms = 3000 }, done)
			-- The old connection's late reply and close arrive now.
			old:data("k01y\r")
			old:raw_read({ line = "k01y\r" })
			old:disconnect(0, "")
			old:err(104, "Connection reset by peer")
			s.clock.advance(1)
			assert.equal(1, #got)
			assert.is_true(link2:is_open())
			new:data("k01n\r")
			s.clock.advance(1)
			assert.equal(2, #got)
			assert.equal("k01n\r", got[2][1].line)
			assert.equal("connected", opened2[1][1].outcome)
			assert.equal(0, #closed2)
			assert.equal(1, #closed)
			assert.is_false(link:is_open())
		end)

		it("overflow: a reply past max closes the link", function()
			local s = setup()
			local link, _, closed, c = open_link(s)
			c:connect()
			local got, done = recorder()
			link:send("k01sU000\r", { ms = 3000, max = 8 }, done)
			c:data("k01yyyyyyyyy\r")
			s.clock.advance(1)
			assert.equal("overflow", got[1][1].outcome)
			assert.equal("overflow", closed[1][1])
		end)
	end)

	describe("stop and invalidate", function()
		it("stop closes every connection of its tx; nothing of it calls back again", function()
			local s = setup()
			local calls = 0
			local function count() calls = calls + 1 end
			s.tx:exchange(pjlink_opts(line_for), count)
			local link = s.tx:open({ host = HOST, port = 4660 }, count, count)
			s.clients[1]:connect()
			s.clients[2]:connect()   -- on_open is queued
			s.tx:stop()
			assert.is_true(s.clients[1].closed)
			assert.is_true(s.clients[2].closed)
			s.clients[1]:data("PJLINK 0 \r")
			s.clients[2]:data("k01y\r")
			link:send("k01sU000\r", { ms = 1 }, count)
			s.tx:exchange(pjlink_opts(line_for), count)
			s.tx:open({ host = HOST, port = 4660 }, count, count)
			s.clock.advance(10000)
			assert.equal(0, calls)
			assert.equal(2, #s.clients)
			assert.equal(0, #s.clients[1].writes)
			assert.is_false(link:is_open())
		end)

		it("invalidate closes every run and link of every tx; their queued callbacks never run", function()
			local a, b = setup(), setup()
			local calls = 0
			local function count() calls = calls + 1 end
			a.tx:exchange(pjlink_opts(line_for), count)
			local link = b.tx:open({ host = HOST, port = 4660 }, count, count)
			b.clients[1]:connect()   -- on_open queued
			a.clients[1]:err(111, "Connection refused")   -- done queued
			local pending = b.tx:exchange(pjlink_opts(line_for), count)
			tcp_tx.invalidate()
			assert.is_true(b.clients[1].closed)
			assert.is_true(b.clients[2].closed)
			b.clients[2]:connect()
			b.clients[2]:data("PJLINK 0 \r")
			pending:cancel("late")
			link:close("late")
			a.clock.advance(10000)
			b.clock.advance(10000)
			assert.equal(0, calls)
			assert.equal(0, #b.clients[2].writes)
			-- Connections made afterwards work.
			local got, done = recorder()
			a.tx:exchange({ host = HOST, port = 4352 }, done)
			a.clients[2]:err(111, "Connection refused")
			a.clock.advance(1)
			assert.equal("refused", got[1][1].outcome)
		end)
	end)

	-- #110: on the house's OS 3.4.3 a Close did not end a pending connect, and the driver forgot the client and ignored
	-- its later callbacks: Director kept one descriptor per timed-out connect until its table of 4096 was full.
	describe("#110: no client is let go while Director may still hold its socket", function()
		local base = 0
		before_each(function() base = tcp_tx.draining() end)
		local function drains() return tcp_tx.draining() - base end

		local function nops(c)
			for _, name in ipairs({ "connect", "read", "error", "disconnect" }) do
				c.cb[name](c, 0, "")   -- the no-ops tcp_tx left: nothing happens
			end
		end

		it("a connect that times out is cancelled and kept; the kernel's failure closes it again and lets it go",
			function()
			local s = setup()
			local got, done = recorder()
			s.tx:exchange(pjlink_opts(line_for), done)
			local c = s.clients[1]
			s.clock.advance(3001)
			assert.equal("connect_timeout", got[1][1].outcome, "the caller hears it at the deadline, as before")
			assert.equal(1, c:count("Close"))
			assert.equal(1, drains(), "kept while its connect may still be under way")
			s.clock.advance(124000)
			c:err(110, "Connection timed out")   -- the kernel gave up on the SYN: Close ignored on OS 3.4.3
			assert.equal(2, c:count("Close"), "closed again at its OnError")
			assert.equal(0, drains())
			assert.equal(2, c:count("OnError"), "its callbacks replaced by no-ops")
			nops(c)
			assert.equal(2, c:count("Close"))
			assert.equal(1, #got)
		end)

		it("a timed-out connect that completes after all is closed at once with nothing written", function()
			local s = setup()
			local got, done = recorder()
			s.tx:exchange(pjlink_opts(line_for), done)
			local c = s.clients[1]
			s.clock.advance(3000)
			c:connect()
			assert.equal(2, c:count("Close"))
			assert.equal(true, c.calls[#c.calls - 4][2], "the second Close with flush")
			assert.same({}, c.writes)
			assert.equal(0, drains())
			s.clock.advance(10000)
			assert.equal(1, #got)
		end)

		it("a pending connect no callback ever ends is closed again at the backstop (CONNECT_DRAIN_MS)", function()
			local s = setup({ config = { CONNECT_DRAIN_MS = 150000 } })
			local _, done = recorder()
			s.tx:open({ host = HOST, port = 4660, connect_ms = 3000 }, done, done)
			local c = s.clients[1]
			s.clock.advance(3000)
			assert.equal(1, drains())
			s.clock.advance(149999)
			assert.equal(1, c:count("Close"))
			s.clock.advance(1)
			assert.equal(2, c:count("Close"))
			assert.equal(0, drains())
			assert.equal(0, s.clock.pending())
		end)

		it("a link at rest the projector closes is closed and let go (no CLOSE_WAIT)", function()
			local s = setup()
			local closed = {}
			s.tx:open({ host = HOST, port = 4660 }, function() end, function(why) closed[#closed + 1] = why end)
			local c = s.clients[1]
			c:connect()
			s.clock.advance(60000)
			c:disconnect(0, "")
			assert.equal(1, c:count("Close"))
			s.clock.advance(1)
			assert.same({ "disconnected" }, closed)
			nops(c)
			assert.equal(1, c:count("Close"))
			assert.equal(0, drains())
		end)

		it("stop and invalidate with a connect pending: cancelled, kept, closed again at its OnError", function()
			local s = setup()
			s.tx:exchange(pjlink_opts(line_for), function() end)
			s.tx:stop()
			local c = s.clients[1]
			assert.equal(1, c:count("Close"))
			assert.equal(1, drains())
			c:err(110, "Connection timed out")
			assert.equal(2, c:count("Close"))
			assert.equal(0, drains())
			local t = setup()
			t.tx:open({ host = HOST, port = 4660 }, function() end, function() end)
			tcp_tx.invalidate()
			local d = t.clients[1]
			assert.equal(1, drains())
			d:connect()   -- connected after all
			assert.equal(2, d:count("Close"))
			assert.equal(0, drains())
		end)

		it("under CLOSE_FROM_TIMER the second Close of a drained connect runs from the timer, not its callback",
			function()
			local s = setup({ config = { CLOSE_FROM_TIMER = true } })
			s.tx:exchange(pjlink_opts(line_for), function() end)
			local c = s.clients[1]
			s.clock.advance(3001)
			assert.equal(1, c:count("Close"))
			c:err(110, "Connection timed out")
			assert.equal(1, c:count("Close"), "not inside OnError")
			s.clock.advance(1)
			assert.equal(2, c:count("Close"))
			assert.equal(0, drains())
		end)

		it("a cancel whose OnError runs inside Close is closed again and not kept", function()
			local s = setup()
			s.tx:exchange(pjlink_opts(line_for), function() end)
			local c = s.clients[1]
			local close = c.Close
			c.Close = function(me, flush)
				close(me, flush)
				if me:count("Close") == 1 then me:err(125, "Operation canceled") end
			end
			s.clock.advance(3001)
			assert.equal(2, c:count("Close"))
			assert.equal(0, drains())
		end)

		it("a client let go is collected one second later, once for every client let go meanwhile", function()
			local clock = new_clock()
			local collects, list = 0, {}
			local tx = tcp_tx.new({ timer = clock.timer, now = function() return clock.now end,
				collect = function() collects = collects + 1 end,
				client = function() local c = new_client() list[#list + 1] = c return c end })
			tx:open({ host = HOST, port = 4660 }, function() end, function() end)
			tx:open({ host = HOST, port = 4661 }, function() end, function() end)
			list[1]:connect()
			list[2]:connect()
			list[1]:disconnect(0, "")
			list[2]:disconnect(0, "")
			assert.equal(0, collects, "not inside the client's own callback")
			clock.advance(999)
			assert.equal(0, collects)
			clock.advance(1)
			assert.equal(1, collects)
			clock.advance(60000)
			assert.equal(1, collects)
		end)

		it("an exchange that ends normally lets its client go: its callbacks become no-ops", function()
			local s = setup()
			local got, done = recorder()
			s.tx:exchange(pjlink_opts(line_for), done)
			local c = s.clients[1]
			c:connect()
			c:data("PJLINK 0\r")
			c:data("%1POWR=1\r")
			s.clock.advance(1)
			assert.equal("replied", got[1][1].outcome)
			assert.equal(1, c:count("Close"))
			assert.equal(2, c:count("OnConnect"))
			nops(c)
			assert.equal(1, c:count("Close"))
		end)
	end)

	describe("through the fake runtime and the fake projector", function()
		local fake, fake_projector, c4, pj

		local function ctx_for(config)
			return {
				client = function() return C4:CreateTCPClient() end,
				timer = function(ms, fn)
					local t = C4:SetTimer(ms, function() fn() end)
					return { cancel = function() t:Cancel() end }
				end,
				now = function() return c4.now_ms end,
				log = quiet_log(),
				config = config,
			}
		end

		local function start(opts)
			fake = require("helpers.fake_c4")
			fake_projector = require("helpers.fake_projector")
			c4 = fake.install_c4()
			pj = fake_projector.new(opts or {})
			pj:attach(fake)
			return tcp_tx.new(ctx_for({ CLOSE_FROM_TIMER = false }))
		end

		local function sends(port)
			local n = 0
			local ids = {}
			for _, r in ipairs(fake.net_record()) do
				if r.op == "tcp_connect" and r.args[1].port == port then ids[r.args[1].id] = true end
				if r.op == "tcp_send" and ids[r.args[1]] then n = n + 1 end
			end
			return n
		end

		after_each(function()
			if fake then fake.set_net_transport(nil) end
		end)

		it("reads the input over PJLink in one line on one connection", function()
			local tx = start()
			local got, done = recorder()
			tx:exchange(pjlink_opts(line_for), done)
			c4.advance(2000)
			assert.equal(1, #got)
			local r = got[1][1]
			assert.equal("replied", r.outcome)
			assert.equal("%1INPT=31\r", r.line)
			assert.matches("^PJLINK 0", r.greeting)
			assert.equal(1, sends(4352))
		end)

		it("authenticates with this module's MD5 against the fake's digest check", function()
			local password = "TEST-PASSWORD-NOT-REAL"
			local tx = start({ set = { ["settings.password"] = password } })
			local function on_line(line)
				local seed = line:match("^PJLINK 1 (%x+)")
				if not seed then return nil, "not_pjlink" end
				return md5.hex(seed .. password) .. "%1INPT ?\r"
			end
			local got, done = recorder()
			tx:exchange(pjlink_opts(on_line), done)
			c4.advance(2000)
			assert.equal("replied", got[1][1].outcome)
			assert.equal("%1INPT=31\r", got[1][1].line)
			local checked = 0
			for _, e in ipairs(pj:log()) do
				if type(e.bytes) == "string" and e.bytes:find("^<digest ok>") then checked = checked + 1 end
			end
			assert.equal(1, checked)

			local function wrong(line)
				return md5.hex(line:match("^PJLINK 1 (%x+)") .. password:reverse()) .. "%1INPT ?\r"
			end
			tx:exchange(pjlink_opts(wrong), done)
			c4.advance(2000)
			assert.equal("replied", got[2][1].outcome)
			assert.equal("PJLINK ERRA\r", got[2][1].line)
		end)

		it("is busy while another client holds the PJLink thread", function()
			local tx = start()
			pj:fault("holder", { hold_s = 30 })
			c4.advance(100)
			local got, done = recorder()
			tx:exchange(pjlink_opts(line_for), done)
			c4.advance(5000)
			assert.equal(1, #got)
			assert.equal("busy", got[1][1].outcome)
			assert.is_false(got[1][1].written)
			assert.equal(0, sends(4352))
		end)

		it("times out a connect to a projector that does not answer, and one that never reports", function()
			local tx = start({ start = "standby" })
			local got, done = recorder()
			tx:exchange(pjlink_opts(line_for), done)
			c4.advance(5000)
			assert.equal("connect_timeout", got[1][1].outcome)
			c4.net_never_report = true
			tx:open({ host = HOST, port = 4660, connect_ms = 1500, nodelay = true }, done)
			c4.advance(5000)
			assert.equal("connect_timeout", got[2][1].outcome)
		end)

		it("is refused by a port that refuses", function()
			local tx = start()
			pj:fault("refuse", { server = "k01" })
			local got, done = recorder()
			tx:open({ host = HOST, port = 4660, connect_ms = 3000, nodelay = true }, done)
			c4.advance(1000)
			assert.equal("refused", got[1][1].outcome)
			assert.equal(111, got[1][1].code)
		end)

		it("keeps one 4660 link for several frames, closes it after a lost reply, and reopens", function()
			local tx = start()
			local opened, on_open = recorder()
			local closed, on_closed = recorder()
			local opts = { host = HOST, port = 4660, connect_ms = 3000, nodelay = true }
			local link = tx:open(opts, on_open, on_closed)
			c4.advance(500)
			assert.equal("connected", opened[1][1].outcome)
			local got, done = recorder()
			link:send("k01sU000\r", { ms = 3000, max = 128 }, done)
			c4.advance(1000)
			link:send("k01sU001\r", { ms = 3000, max = 128 }, done)
			c4.advance(1000)
			assert.equal("k01y\r", got[1][1].line)
			assert.equal("k01y\r", got[2][1].line)
			assert.equal(2, sends(4660))

			pj:fault("lose_reply", { server = "k01", count = 1 })
			link:send("k01sU002\r", { ms = 3000, max = 128 }, done)
			c4.advance(4000)
			assert.equal("reply_timeout", got[3][1].outcome)
			assert.same({ { "reply_timeout" } }, closed)
			assert.is_false(link:is_open())

			local link2 = tx:open(opts, on_open, on_closed)
			c4.advance(500)
			assert.equal("connected", opened[2][1].outcome)
			link2:send("k01sU003\r", { ms = 3000, max = 128 }, done)
			c4.advance(1000)
			assert.equal("replied", got[4][1].outcome)

			pj:fault("k01_close")
			c4.advance(100)
			assert.is_false(link2:is_open())
			assert.equal("disconnected", closed[2][1])
		end)
	end)
end)
