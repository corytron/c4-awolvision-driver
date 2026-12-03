-- projector/power.lua: the power state machine of docs/v1-design.md §6.1, with §4.8, §5.5, §6.4,
-- §6.5, §6.6 and decisions V8, V9, V10, V20, V21, V31.
--
-- Part 1 runs the machine against spec doubles built from §4's interfaces: a queue that runs one
-- exchange at a time against a small simulated projector (its power timeline, its ports per state,
-- Wake-on-LAN), and doubles of identity, inputs, picture, transport and store. projector.wol is
-- the real module. Part 2 runs whole power-ons and power-offs through the real transport, queue,
-- codecs and feature modules against the Lua fake projector (tests/helpers/fake_projector.lua),
-- for each value of POWER_OFF_PATH and of the fake's standby switches. Fake time only;
-- placeholders only.

local power = require("projector.power")
local wol = require("projector.wol")
local config = require("projector.config")
local pjlink = require("projector.pjlink")

local MAC = "00:00:5e:00:53:01"
local HOST = "10.0.2.160"
local T0 = 1000000
local E0 = 1764700000

-- The clock -----------------------------------------------------------------------------------

local function clock()
	local c = { t = T0, timers = {}, seq = 0 }
	function c.now() return c.t end
	function c.epoch() return E0 + math.floor((c.t - T0) / 1000) end
	function c.timer(ms, fn)
		assert(type(ms) == "number" and ms >= 1, "a timer of at least 1 ms, got " .. tostring(ms))
		c.seq = c.seq + 1
		local h = { due = c.t + ms, fn = fn, seq = c.seq, live = true }
		function h.cancel(self) self.live = false end
		c.timers[#c.timers + 1] = h
		return h
	end
	function c.advance(ms)
		local target = c.t + ms
		for _ = 1, 200000 do
			local best
			for _, h in ipairs(c.timers) do
				if h.live and h.due <= target and (not best or h.due < best.due or (h.due == best.due and h.seq < best.seq)) then
					best = h
				end
			end
			if not best then break end
			best.live = false
			if best.due > c.t then c.t = best.due end
			best.fn()
		end
		c.t = target
		local keep = {}
		for _, h in ipairs(c.timers) do if h.live then keep[#keep + 1] = h end end
		c.timers = keep
	end
	return c
end

local function deep(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = deep(x) end
	return out
end

-- The simulated projector ---------------------------------------------------------------------
--
-- power: "on", "standby", "off", "booting" (boot.up ms of silence, then 4660 up and PJLink
-- refused until boot.pj), "going" (as on for going_ms, then `to`). Ports in standby and off are
-- `looks` ("silent" or "refused"). Faults: ignore_off (the off is acknowledged and nothing
-- happens), lose_reply (the off runs, its reply is lost), pjlink = "busy" | "refused" | "silent"
-- while on, wol_from_standby / wol_from_off, wol_ignore.

local IDENT = { INF2 = "%1INF2=LTV-3500Pro\r", SVER = "%2SVER=V1.00.1A.20250506.0.0\r", NAME = "%1NAME=AWOL\r",
	CLSS = "%1CLSS=CLASS2\r" }

local function simulator(clk, opts)
	local s = { power = opts.start or "on", looks = "silent", pjlink = "ok", k01 = "ok", input = "31",
		boot = { up = 15000, pj = 18000 }, going_ms = 3000, wol_from_standby = true, wol_from_off = false,
		packets = 0, woke = 0, offs = 0, lines = {}, frames = {} }
	for k, v in pairs(opts.sim or {}) do s[k] = v end

	function s.boot_now()
		s.power, s.boot_at = "booting", clk.t
		s.woke = s.woke + 1
	end
	function s.go(to)
		s.power, s.go_at, s.to = "going", clk.t, to
	end
	function s.settle()
		if s.power == "booting" and clk.t - s.boot_at >= s.boot.pj then s.power = "on" end
		if s.power == "going" and clk.t - s.go_at >= s.going_ms then s.power = s.to end
	end
	-- the mode of a server now: "ok", "busy", "refused", "silent"
	function s.mode(server)
		s.settle()
		if (s.drop or 0) > 0 then
			s.drop = s.drop - 1
			return "silent"
		end
		local p = s.power
		if p == "on" or p == "going" then return server == "pjlink" and s.pjlink or s.k01 end
		if p == "booting" then
			local dt = clk.t - s.boot_at
			if dt < s.boot.up then return "silent" end
			return server == "k01" and "ok" or "refused"
		end
		return s.looks
	end
	function s.packet(mac)
		s.packets = s.packets + 1
		s.settle()
		if mac ~= MAC or s.wol_ignore then return end
		if (s.power == "standby" and s.wol_from_standby) or (s.power == "off" and s.wol_from_off) then s.boot_now() end
	end
	function s.remote_power()
		s.settle()
		if s.power == "on" then s.go("standby") elseif s.power == "standby" or s.power == "off" then s.boot_now() end
	end
	return s
end

-- The queue double: one exchange in flight across both servers, user before seq before poll,
-- coalescing by key, deadlines, held identity refuses state-changing jobs; every result goes to
-- power:note first, then to job.done (§4.7).

local PRIO = { user = 1, seq = 2, poll = 3 }

local function queue_double(h)
	local q = { log = {}, pending = {}, next_id = 0 }
	local clk, sim = h.clk, h.sim

	local function result_of(job)
		local server = job.k01 and "k01" or "pjlink"
		local r = { server = server, op = job.op, written = false, at = clk.t }
		if job.op == "probe" then
			local m = sim.mode("k01")
			r.outcome = (m == "ok" and "connected") or (m == "refused" and "refused") or "connect_timeout"
			return r, m == "silent" and h.cfg.PROBE_CONNECT_MS or 20
		end
		local m = sim.mode(server)
		if m == "silent" then
			r.outcome = "connect_timeout"
			return r, h.cfg.CONNECT_MS
		end
		if m == "refused" then
			r.outcome = "refused"
			return r, 5
		end
		if m == "busy" then
			r.outcome, r.reason = "busy", "pjlink_held"
			return r, h.cfg.GREETING_MS
		end
		r.written = true
		if server == "k01" then
			sim.frames[#sim.frames + 1] = job.k01
			if job.k01 == "power_off" then
				sim.offs = sim.offs + 1
				if not sim.ignore_off and sim.power == "on" then sim.go("standby") end
				if sim.lose_reply or sim.off_reply == "no_reply" then
					r.outcome = "no_reply"
					return r, h.cfg.K01_REPLY_MS
				end
				if sim.off_reply == "reply_timeout" then
					r.outcome = "reply_timeout"
					return r, h.cfg.K01_REPLY_MS
				end
				if sim.off_reply == "nak" then
					r.outcome, r.reply = "replied", { nak = true }
					return r, 30
				end
			end
			r.outcome, r.reply = "replied", { ack = true }
			return r, 30
		end
		local line = job.pjlink
		sim.lines[#sim.lines + 1] = line
		local cmd = pjlink.command(line)
		local raw
		if line == "%1POWR 0\r" then
			raw = "%1POWR=OK\r"
			if not sim.ignore_off and sim.power == "on" then sim.go("off") end
		elseif line == "%1INPT ?\r" then
			raw = sim.android and "%1INPT=ERR3\r" or ("%1INPT=" .. sim.input .. "\r")
		elseif cmd == "INPT" then
			sim.input = line:match("(%d%d)")
			raw = "%1INPT=OK\r"
		else
			raw = IDENT[cmd] or "%1" .. tostring(cmd) .. "=OK\r"
		end
		r.outcome, r.reply = "replied", pjlink.reply(raw, cmd)
		return r, 40
	end

	local function finish(job, r)
		if os.getenv("POWER_SPEC_TRACE") then
			print(string.format("%8d queue %s %s -> %s", clk.t - T0, job.op, tostring(job.pjlink or job.k01), r.outcome))
		end
		q.inflight = nil
		h.pw:note(r)
		job.done(r, { attempts = 1, server = r.server })
		q.kick()
	end

	function q.kick()
		if q.inflight or #q.pending == 0 or q.paused then return end
		local best, bi
		for i, j in ipairs(q.pending) do
			if not best or PRIO[j.prio] < PRIO[best.prio] then best, bi = j, i end
		end
		table.remove(q.pending, bi)
		q.inflight = best
		clk.timer(1, function()
			if best.deadline and clk.t > best.deadline then
				q.inflight = nil
				best.done({ op = best.op, outcome = "expired", written = false }, { why = "expired" })
				return q.kick()
			end
			if best.changes_state and h.identity.is_held then
				q.inflight = nil
				best.done({ op = best.op, outcome = "refused", written = false }, { why = "identity held" })
				return q.kick()
			end
			if not best.k01 and not best.pjlink then
				q.inflight = nil
				best.done({ op = best.op, outcome = "unusable", written = false }, { why = "nothing to send" })
				return q.kick()
			end
			best.started_at = clk.t
			local r, ms = result_of(best)
			clk.timer(ms, function() finish(best, r) end)
		end)
	end

	function q.submit(_, job)
		assert(type(job) == "table" and job.op and job.kind and PRIO[job.prio] and type(job.done) == "function",
			"a job of §4.7")
		if job.pjlink then assert(pjlink.allowed(job.pjlink), "a line the codec builds: " .. tostring(job.pjlink)) end
		if q.refuse then return nil, q.refuse end
		q.next_id = q.next_id + 1
		job.id = q.next_id
		for i, j in ipairs(q.pending) do
			if job.key and j.key == job.key then
				table.remove(q.pending, i)
				j.done({ op = j.op, outcome = "superseded", written = false }, { why = "superseded" })
				break
			end
		end
		q.pending[#q.pending + 1] = job
		q.log[#q.log + 1] = job
		q.kick()
		return job.id
	end

	function q.cancel(_, id, why)
		for i, j in ipairs(q.pending) do
			if j.id == id or j.key == id then
				table.remove(q.pending, i)
				j.done({ op = j.op, outcome = "cancelled", written = false }, { why = why })
				return true
			end
		end
		return false
	end

	function q.count(op)
		local n = 0
		for _, j in ipairs(q.log) do if j.op == op then n = n + 1 end end
		return n
	end
	return q
end

-- The harness ---------------------------------------------------------------------------------

local ROWS = {
	[1000] = { video = 1000, name = "HDMI 1", pj = "31" }, [1001] = { video = 1001, name = "HDMI 2", pj = "32" },
	[1002] = { video = 1002, name = "HDMI 3", pj = "33" }, [1003] = { video = 1003, name = "AV In", pj = "34" },
}

local function harness(opts)
	opts = opts or {}
	local h = { states = {}, records = {}, proxy = {}, events = {}, errors = {}, logs = {} }
	h.clk = clock()
	h.cfg = setmetatable(deep(opts.cfg or {}), { __index = config })
	h.sim = simulator(h.clk, opts)
	local clk = h.clk
	local function sink(level)
		return function(fmt, ...)
			local ok, msg = pcall(string.format, fmt, ...)
			msg = ok and msg or tostring(fmt)
			h.logs[#h.logs + 1] = level .. " " .. msg
			if os.getenv("POWER_SPEC_TRACE") then print(string.format("%8d %s %s", clk.t - T0, level, msg)) end
			if level == "error" then h.errors[#h.errors + 1] = msg end
		end
	end
	h.log = { debug = sink("debug"), info = sink("info"), warn = sink("warn"), error = sink("error"),
		always = sink("info") }

	h.queue = queue_double(h)
	h.identity = { the_mac = opts.mac == nil and MAC or opts.mac or nil, is_held = false, v = "same", result = "same",
		checks = 0, resets = 0 }
	if opts.mac == false then h.identity.the_mac = nil end
	function h.identity.mac(self) return self.the_mac, "arp" end
	function h.identity.held(self) return self.is_held end
	function h.identity.verdict(self) return self.v end
	function h.identity.reset(self)
		self.resets = self.resets + 1
		if not self.is_held then self.v = "unknown" end
	end
	function h.identity.check(self, done)
		self.checks = self.checks + 1
		self.v = self.result
		if self.result == "mismatch" then self.is_held = true end
		done(self.v)
	end
	function h.identity.strings(self, t) self.strings = t end

	h.inputs = { wants = {}, applies = {}, cancels = {}, result = "landed", apply_ms = 2000 }
	function h.inputs.want(self, b)
		local r = ROWS[tonumber(b)]
		if not r then return nil, "no input " .. tostring(b) .. " on this projector" end
		self.wanted, self.wants[#self.wants + 1] = r, b
		return r
	end
	function h.inputs.apply(self, from, done)
		local a = { from = from, at = clk.t, row = self.wanted }
		self.applies[#self.applies + 1] = a
		clk.timer(self.apply_ms, function()
			if not a.cancelled then done(self.result, { seen = a.row and a.row.name }) end
		end)
	end
	function h.inputs.cancel(self, why)
		self.cancels[#self.cancels + 1] = why
		for _, a in ipairs(self.applies) do a.cancelled = true end
	end

	h.picture = { calls = 0 }
	function h.picture.after_power_on(self, done)
		self.calls = self.calls + 1
		clk.timer(40, function() done("unchanged", {}) end)
	end

	h.transport = { closes = {}, unusable = {} }
	function h.transport.usable(self, server)
		if self.unusable[server] then return false, self.unusable[server] end
		return true
	end
	function h.transport.k01_close(self, why) self.closes[#self.closes + 1] = why end

	h.store = { data = deep(opts.store or {}), puts = {}, deletes = {} }
	function h.store.get(self, k) return deep(self.data[k]) end
	function h.store.put(self, k, v)
		self.data[k] = deep(v)
		self.puts[#self.puts + 1] = { key = k, value = deep(v) }
		return true
	end
	function h.store.delete(self, k)
		self.data[k] = nil
		self.deletes[#self.deletes + 1] = k
		return true
	end

	h.address = opts.address == nil and HOST or opts.address or nil
	if opts.address == false then h.address = nil end
	h.wol = wol.new({ now = clk.now, timer = clk.timer, log = h.log, config = h.cfg,
		send = function(mac, port)
			h.sent_wol = (h.sent_wol or 0) + 1
			h.last_wol_port = port
			h.sim.packet(mac)
		end })

	h.pw = power.new({
		now = clk.now, epoch = clk.epoch, timer = clk.timer, log = h.log, config = h.cfg, queue = h.queue,
		transport = h.transport, wol = h.wol, identity = h.identity, inputs = h.inputs, picture = h.picture,
		store = h.store, address = function() return h.address end,
		on_state = function(new, old, why)
			h.states[#h.states + 1] = { new = new, old = old, why = why, at = clk.t - T0 }
			if why.proxy then h.proxy[#h.proxy + 1] = why.proxy end
			for _, e in ipairs(why.events or {}) do h.events[#h.events + 1] = e end
		end,
		on_outcome = function(rec)
			h.records[#h.records + 1] = rec
			if rec.event then h.events[#h.events + 1] = rec.event end
		end,
	})
	local pw = h.pw

	function h.run(ms) clk.advance(ms) end
	function h.obs() return pw:state().observed end
	-- the observed states in order, starting with the first change
	function h.path()
		local out = {}
		for _, s in ipairs(h.states) do if s.new ~= s.old then out[#out + 1] = s.new end end
		return out
	end
	-- the records of Control4 commands (outside changes left out)
	function h.outcomes()
		local out = {}
		for _, r in ipairs(h.records) do if r.from ~= "outside" then out[#out + 1] = r end end
		return out
	end
	function h.last() return h.records[#h.records] end
	function h.jobs(op)
		local out = {}
		for _, j in ipairs(h.queue.log) do if op == nil or j.op == op then out[#out + 1] = j end end
		return out
	end
	-- the first `ms` of a fresh start against a projector that is on, settled
	function h.settled(dit)
		pw:start(dit or "DIT_ADDING")
		h.run(15000)
		return h
	end
	-- run in steps of 100 ms until the observed state is `state` (at most `max` ms); the ms it took
	function h.wait_for(state, max)
		local t = 0
		while h.obs() ~= state and t < (max or 600000) do
			h.run(100)
			t = t + 100
		end
		assert.equal(state, h.obs(), "reached " .. state)
		return t
	end
	-- a fresh answer: a hint polls at once
	function h.freshen()
		pw:hint("datagram")
		h.run(200)
	end
	function h.has_event(id)
		for _, e in ipairs(h.events) do if e == id then return true end end
		return false
	end
	return h
end

-- What every spec of part 1 must hold, whatever it tested.
local function invariants(h)
	assert.same({}, h.errors, "no error logged")
	for i = 2, #h.proxy do
		assert.is_true(h.proxy[i] ~= h.proxy[i - 1], "the proxy is never told " .. h.proxy[i] .. " twice in a row")
	end
	for _, j in ipairs(h.queue.log) do
		assert.is_true(j.pjlink == nil or not j.pjlink:find("^%%1POWR 1"), "POWR 1 is never sent")
		if j.pjlink and j.pjlink:find("POWR") then
			assert.is_true(j.pjlink == "%1POWR 0\r" or j.pjlink == "%1POWR ?\r")
		end
	end
end

local function rec_of(h, cmd)
	local out = {}
	for _, r in ipairs(h.outcomes()) do if r.cmd == cmd then out[#out + 1] = r end end
	return out
end

-- Part 1: the machine against doubles ----------------------------------------------------------

describe("projector.power", function()
	local h
	before_each(function() h = nil end)
	after_each(function() if h then invariants(h) end end)

	describe("the rules", function()
		it("power-on is a Wake-on-LAN burst, then a probe until a server answers, then a settle, then the input, "
			.. "inside named windows, ending in exactly one outcome", function()
			h = harness({ start = "standby" }).settled("DIT_ADDING")
			assert.equal("OFF", h.obs())
			h.pw:request_on({ input = 1001, from = "proxy" })
			assert.equal("WAKING", h.obs())
			assert.is_true(h.wol:running())
			assert.equal(2, h.sent_wol, "the first round at once, on both ports")
			h.run(14000)
			assert.equal("WAKING", h.obs(), "silent until the network is up")
			assert.is_true(#h.jobs("probe") >= 7, "a probe every POLL_TRANSITION_MS")
			h.run(3000)
			assert.equal("BOOTING", h.obs(), "the first probe the projector accepts")
			assert.is_false(h.wol:running(), "the burst stops at the first answer")
			assert.same({ "OFF", "WAKING", "BOOTING" }, h.path())
			h.run(10000)
			assert.equal("ON", h.obs(), "ready: a PJLink answer and BOOT_SETTLE_MS since the first up")
			assert.equal(1, h.picture.calls, "UNBLANK_ON_POWER_ON inside the power-on")
			h.run(3000)
			assert.equal(1, #h.inputs.applies, "the input once ready")
			assert.equal("power", h.inputs.applies[1].from)
			local on = rec_of(h, "on")
			assert.equal(1, #on, "exactly one outcome")
			assert.equal("landed", on[1].result)
			assert.equal("HDMI 2", on[1].what)
			assert.equal("HDMI 2", on[1].detail.input)
			assert.same({ 1 }, h.events, "Powered On at ready, not at the first answer")
			assert.same({ "OFF", "ON" }, h.proxy, "proxy ON at the first answer (V21)")
		end)

		it("never sends POWR 1: no ON, sequence or poll builds it", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(60000)
			h.pw:request_off({ from = "proxy" })
			h.run(60000)
			for _, j in ipairs(h.jobs()) do
				assert.is_true(j.pjlink == nil or not j.pjlink:find("POWR 1"))
			end
			assert.is_nil(pjlink.line("POWR_ON"), "the codec has no line for it")
		end)

		it("power-off follows POWER_OFF_PATH = standby: the 4660 Power_Off, once, after a fresh answer", function()
			h = harness().settled()
			h.pw:request_off({ from = "proxy" })
			h.run(30000)
			local offs = h.jobs("power_off")
			assert.equal(1, #offs)
			assert.equal("power_off", offs[1].k01)
			assert.equal("toggle", offs[1].kind)
			assert.is_true(offs[1].changes_state)
			assert.equal(0, #h.jobs("power_off_full"))
			assert.equal("OFF", h.obs())
			assert.equal("landed", rec_of(h, "off")[1].result)
		end)

		it("power-off follows POWER_OFF_PATH = shutdown: PJLink %1POWR 0, one-way, sent once", function()
			h = harness({ cfg = { POWER_OFF_PATH = "shutdown" } }).settled()
			h.pw:request_off({ from = "proxy" })
			h.run(30000)
			local offs = h.jobs("power_off_full")
			assert.equal(1, #offs)
			assert.equal("%1POWR 0\r", offs[1].pjlink)
			assert.equal("one_way", offs[1].kind)
			assert.equal(0, #h.jobs("power_off"))
			assert.equal("off", h.sim.power)
			assert.equal("OFF", h.obs())
		end)

		it("writes the 4660 standby at most once per request and only right after a fresh answer", function()
			h = harness().settled()
			h.run(25000)   -- the last answer is long gone
			h.pw:request_off({ from = "proxy" })
			h.run(1)
			local jobs = h.jobs()
			local n = #jobs
			assert.equal("input_read", jobs[n].op, "a read first: no answer within FRESH_READ_MS")
			assert.equal("user", jobs[n].prio)
			assert.equal(0, #h.jobs("power_off"))
			h.run(200)
			local off = h.jobs("power_off")[1]
			assert.is_truthy(off, "the standby right after the read answered")
			assert.is_true(off.deadline - h.clk.t <= config.FRESH_READ_MS, "a deadline: never sent on a stale answer")
			h.run(60000)
			assert.equal(1, h.sim.offs)
			assert.equal(1, #h.jobs("power_off"))
		end)

		it("confirms an off by silence, never by its receipt", function()
			h = harness({ sim = { going_ms = 20000 } }).settled()
			h.pw:request_off({ from = "proxy" })
			h.run(500)
			assert.equal(1, h.sim.offs)
			assert.equal("SHUTTING_DOWN", h.obs(), "the k01y is a receipt")
			assert.same({}, rec_of(h, "off"))
			h.run(15000)
			assert.equal("SHUTTING_DOWN", h.obs(), "still answering: no outcome yet")
			h.run(20000)
			assert.equal("OFF", h.obs())
			local off = rec_of(h, "off")
			assert.equal(1, #off)
			assert.equal("landed", off[1].result)
			assert.equal("silence", off[1].reason)
		end)

		it("never retries an off blindly: a lost reply and a projector still answering end in Power Off Failed", function()
			h = harness({ sim = { ignore_off = true, lose_reply = true } }).settled()
			h.pw:request_off({ from = "proxy" })
			h.run(config.OFF_WINDOW_MS + 30000)
			assert.equal(1, h.sim.offs, "one standby, even with the reply lost (EP P16)")
			assert.equal(1, #h.jobs("power_off"))
			assert.equal("ON", h.obs())
			local off = rec_of(h, "off")
			assert.equal(1, #off)
			assert.equal("failed", off[1].result)
			assert.equal("still_answering", off[1].reason)
			assert.equal(6, off[1].event)
		end)

		it("holds an OFF that arrives during a boot until it can land", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ from = "proxy" })
			h.wait_for("BOOTING")
			h.pw:request_off({ from = "proxy" })
			assert.equal(0, #h.jobs("power_off"), "nothing sent to a projector that is not ready")
			h.run(1000)
			assert.equal(0, #h.jobs("power_off"))
			h.run(10000)
			assert.equal(1, #h.jobs("power_off"), "the off once ready")
			h.run(20000)
			assert.equal("OFF", h.obs())
			assert.equal("superseded", rec_of(h, "on")[1].result)
			assert.equal("landed", rec_of(h, "off")[1].result)
		end)

		it("holds an ON that arrives during a shutdown, then wakes the projector", function()
			h = harness().settled()
			h.pw:request_off({ from = "proxy" })
			h.run(500)
			assert.equal("SHUTTING_DOWN", h.obs())
			h.pw:request_on({ input = 1000, from = "proxy" })
			assert.is_true(h.pw:state().will_wake)
			assert.equal(0, h.sent_wol or 0, "no Wake-on-LAN while it is still turning off")
			h.wait_for("WAKING", 20000)
			assert.equal(1, #h.jobs("power_off"))
			assert.is_true((h.sent_wol or 0) > 0)
			h.run(40000)
			assert.equal("ON", h.obs())
			local off, on = rec_of(h, "off"), rec_of(h, "on")
			assert.equal("landed", off[1].result)
			assert.equal("landed", on[1].result)
			assert.same({ "ON", "OFF", "ON" }, h.proxy)
		end)

		it("lets the last command win: ON, OFF, ON seconds apart end in one sequence and one record each", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(1000)
			h.pw:request_off({ from = "proxy" })
			assert.equal("OFF", h.obs(), "the wake stops")
			assert.is_false(h.wol:running())
			h.run(1000)
			h.pw:request_on({ input = 1002, from = "proxy" })
			assert.equal("WAKING", h.obs())
			h.run(60000)
			assert.equal("ON", h.obs())
			local results = {}
			for _, r in ipairs(h.outcomes()) do results[#results + 1] = r.cmd .. " " .. r.result end
			assert.same({ "on superseded", "off superseded", "on landed" }, results)
			assert.equal("HDMI 3", h.last().what)
			assert.equal(0, #h.jobs("power_off"))
		end)

		it("sends nothing at start-up: one input_read and one probe, for every dit", function()
			for _, dit in ipairs({ "DIT_ADDING", "DIT_STARTUP", "DIT_UPDATING" }) do
				for _, start in ipairs({ "on", "standby" }) do
					h = harness({ start = start, store = { ["awol.seen"] = { power = "off" } } })
					h.pw:start(dit)
					h.run(1)
					local ops = {}
					for _, j in ipairs(h.jobs()) do ops[#ops + 1] = j.op end
					assert.same({ "input_read", "probe" }, ops)
					h.run(120000)
					for _, j in ipairs(h.jobs()) do
						assert.is_false(j.changes_state, dit .. ": nothing that changes the projector")
					end
					assert.is_nil(h.sent_wol, dit .. ": no Wake-on-LAN")
					invariants(h)
				end
			end
			h = nil
		end)

		it("does not wake a projector that is off for an ON inside STARTUP_REPLAY_MS after a Director start", function()
			h = harness({ start = "standby" })
			h.pw:start("DIT_STARTUP")
			h.pw:request_on({ input = 1000, from = "proxy" })
			h.run(20000)
			assert.equal("OFF", h.obs())
			assert.is_nil(h.sent_wol)
			local on = rec_of(h, "on")
			assert.equal("refused", on[1].result)
			assert.equal("startup_guard", on[1].reason)
			assert.is_nil(on[1].event, "a rule, not a fault: no Power On Failed")
			h.pw:request_on({ from = "proxy" })   -- 20 s after the start: still inside the window
			h.run(1)
			assert.is_nil(h.sent_wol)
			h.run(15000)
			h.pw:request_on({ from = "proxy" })   -- past STARTUP_REPLAY_MS: obeyed
			assert.equal("WAKING", h.obs())
		end)

		it("tells the proxy ON and OFF only as §6.5 says, never twice in a row", function()
			h = harness()
			h.pw:start("DIT_UPDATING")
			h.run(5000)
			assert.same({ "ON" }, h.proxy, "the first one after the start always goes")
			h.pw:request_off({ from = "proxy" })
			h.run(500)
			assert.same({ "ON" }, h.proxy, "never at the off's receipt")
			h.run(20000)
			assert.same({ "ON", "OFF" }, h.proxy, "at confirmed silence")
			h.pw:request_on({ from = "proxy" })
			h.run(1000)
			assert.same({ "ON", "OFF" }, h.proxy, "never at the Wake-on-LAN")
			h.run(16000)
			assert.same({ "ON", "OFF", "ON" }, h.proxy, "at the first answer after silence")
			h.run(60000)
			h.sim.remote_power()
			h.run(30000)
			h.sim.remote_power()
			h.run(60000)
			h.sim.remote_power()
			h.run(60000)
			assert.same({ "ON", "OFF", "ON", "OFF", "ON", "OFF" }, h.proxy)
		end)

		it("follows and reports a change made outside Control4, and never fights it", function()
			h = harness({ start = "standby" }).settled()
			h.sim.remote_power()   -- the remote's power key (EP P8)
			h.run(config.POLL_OFF_MS + 30000)
			assert.equal("ON", h.obs())
			assert.same({ 1, 3 }, h.events, "Powered On and Turned On Outside Control4")
			assert.equal("outside", h.last().from)
			assert.equal(0, #h.inputs.applies, "no input chosen (EP R2)")
			h.sim.remote_power()   -- the remote's standby (EP P2)
			h.run(40000)
			assert.equal("OFF", h.obs())
			assert.same({ 1, 3, 2, 4 }, h.events)
			assert.is_nil(h.sent_wol, "never woken again")
			for _, j in ipairs(h.jobs()) do assert.is_false(j.changes_state) end
			assert.same({}, h.outcomes(), "no Control4 command, no command record")
		end)
	end)

	describe("§6.1, row by row", function()
		it("UNKNOWN | start: one input_read, one probe, no command", function()
			h = harness()
			h.pw:start("DIT_ADDING")
			assert.equal("UNKNOWN", h.obs())
			h.run(1)
			assert.equal(2, #h.jobs())
			assert.equal("input_read", h.jobs()[1].op)
			assert.equal("probe", h.jobs()[2].op)
		end)

		it("UNKNOWN | answer or up: ON, identity checked, strings once; proxy ON; no event unless seen differed", function()
			h = harness({ store = { ["awol.seen"] = { power = "on" } } })
			h.pw:start("DIT_STARTUP")
			h.run(3000)
			assert.equal("ON", h.obs())
			assert.equal(1, h.identity.checks)
			assert.same({ model = "LTV-3500Pro", sver = "V1.00.1A.20250506.0.0", name = "AWOL", clss = "CLASS2" },
				h.identity.strings)
			assert.same({ "ON" }, h.proxy)
			assert.same({}, h.events)
			assert.is_true(h.states[#h.states].why.start)
			h.run(120000)
			assert.equal(4, #h.jobs("identity_read"), "the strings once per session")
		end)

		it("UNKNOWN | answer after a start that saw it off: Powered On and Turned On Outside Control4 (EC L14)", function()
			h = harness({ store = { ["awol.seen"] = { power = "off" } } })
			h.pw:start("DIT_STARTUP")
			h.run(3000)
			assert.same({ 1, 3 }, h.events)
			assert.equal("found_on", h.last().reason)
		end)

		it("UNKNOWN | up without a PJLink answer: BOOTING until ready", function()
			h = harness({ sim = { pjlink = "busy" } })
			h.pw:start("DIT_ADDING")
			h.run(4000)
			assert.equal("BOOTING", h.obs())
			h.sim.pjlink = "ok"
			h.run(10000)
			assert.equal("ON", h.obs())
		end)

		it("UNKNOWN | silence confirmed: OFF, proxy OFF once; Powered Off only if awol.seen said on", function()
			h = harness({ start = "standby", store = { ["awol.seen"] = { power = "on" } } })
			h.pw:start("DIT_STARTUP")
			h.run(12000)
			assert.equal("OFF", h.obs())
			assert.same({ "OFF" }, h.proxy)
			assert.same({ 2, 4 }, h.events)
			assert.equal("off", h.store.data["awol.seen"].power)
		end)

		it("UNKNOWN, OFF, BOOTING | refused beyond BOOT_WINDOW_MS (STANDBY_LOOKS silent): UNREACHABLE, backoff", function()
			h = harness({ start = "standby", sim = { looks = "refused" } })
			h.pw:start("DIT_ADDING")
			h.run(config.BOOT_WINDOW_MS + 5000)
			assert.equal("UNREACHABLE", h.obs())
			assert.same({}, h.proxy, "nothing told: Status and Attention say it")
			local before = #h.jobs()
			h.run(config.POLL_BACKOFF_MS * 3 + 1000)
			assert.is_true(#h.jobs() - before <= 3, "backoff polling, doubling")
			assert.equal("unreachable", h.store.data["awol.seen"].power)
		end)

		it("UNKNOWN | refused with STANDBY_LOOKS = refused: counts as silence, OFF", function()
			h = harness({ start = "standby", sim = { looks = "refused" }, cfg = { STANDBY_LOOKS = "refused" } })
			h.pw:start("DIT_ADDING")
			h.run(10000)
			assert.equal("OFF", h.obs())
		end)

		it("OFF | Control4 ON with address, MAC, identity not held, no guard: WAKING; burst; probes; deadline", function()
			h = harness({ start = "standby", sim = { wol_from_standby = false } }).settled()
			h.pw:request_on({ from = "programming" })
			assert.equal("WAKING", h.obs())
			assert.is_true(h.wol:running())
			assert.equal(h.cfg.WOL_PORTS[2], h.last_wol_port)
			assert.equal("on", h.store.data["awol.intent"].kind, "awol.intent on receipt")
		end)

		it("OFF | Control4 ON with no MAC: refused with the reason, Power On Failed", function()
			h = harness({ start = "standby", mac = false }).settled()
			h.pw:request_on({ from = "proxy" })
			assert.equal("OFF", h.obs())
			assert.is_nil(h.sent_wol)
			assert.equal("refused", h.last().result)
			assert.equal("no_mac", h.last().reason)
			assert.equal(5, h.last().event)
			assert.is_nil(h.store.data["awol.intent"])
		end)

		it("OFF | Control4 ON while the identity is held, or with no address: refused, Power On Failed", function()
			h = harness({ start = "standby" }).settled()
			h.identity.is_held = true
			h.pw:request_on({ from = "proxy" })
			assert.equal("identity_held", h.last().reason)
			assert.equal(5, h.last().event)
			invariants(h)
			h = harness({ address = false })
			h.pw:start("DIT_ADDING")
			h.pw:request_on({ from = "proxy" })
			assert.equal("no_address", h.last().reason)
			assert.same({}, h.jobs(), "nothing read without an address")
			assert.is_nil(h.sent_wol)
		end)

		it("OFF | answer or up, no intent: BOOTING (outside), identity checked, proxy ON", function()
			h = harness({ start = "standby" }).settled()
			local checks = h.identity.checks
			h.sim.remote_power()
			h.run(config.POLL_OFF_MS + 20000)
			assert.is_true(h.pw:state().outside)
			assert.equal(checks + 1, h.identity.checks)
			assert.same({ "OFF", "BOOTING", "ON" }, h.path())
			assert.same({ "OFF", "ON" }, h.proxy)
		end)

		it("WAKING | answer or up: BOOTING; wol stopped; identity checked; proxy ON", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ from = "proxy" })
			h.wait_for("BOOTING")
			assert.is_false(h.wol:running())
			assert.equal(1, h.identity.checks)
			assert.equal(1, h.store.data["awol.wake_seen"].ok)
			assert.same({ "OFF", "ON" }, h.proxy)
		end)

		it("WAKING | WAKE_WINDOW_MS ends: OFF, wol stopped, Power On Failed with the likely causes", function()
			h = harness({ start = "standby", sim = { wol_from_standby = false } }).settled()
			h.pw:request_on({ input = 1000, from = "proxy" })
			h.run(config.WAKE_WINDOW_MS + 1000)
			assert.equal("OFF", h.obs())
			assert.is_false(h.wol:running())
			local on = rec_of(h, "on")
			assert.equal(1, #on)
			assert.equal("failed", on[1].result)
			assert.equal("no_answer", on[1].reason)
			assert.equal(5, on[1].event)
			assert.is_true(on[1].detail.packets > 100)
			assert.is_truthy(h.pw:state().wake_failed_at)
			assert.equal(1, h.store.data["awol.wake_seen"].failed)
			assert.is_nil(h.store.data["awol.intent"])
		end)

		it("WAKING | WAKE_WINDOW_MS ends, then a late boot within LATE_ADOPT_MS: taken as that On's, not outside", function()
			h = harness({ start = "standby", sim = { wol_from_standby = false } }).settled()
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.run(config.WAKE_WINDOW_MS + 1000)
			h.sim.boot_now()   -- the boot comes late (a slow wake, the remote)
			h.run(config.POLL_OFF_MS + 30000)
			assert.equal("ON", h.obs())
			assert.is_false(h.has_event(3), "not Turned On Outside Control4")
			assert.is_true(h.has_event(1))
			assert.equal(1, #h.inputs.applies, "the input the On asked for")
			assert.equal(1, #rec_of(h, "on"), "the command already had its one record")
		end)

		it("WAKING | Control4 OFF: OFF, wol stopped; a boot within LATE_ADOPT_MS is put back off once ready", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(2000)   -- the packets went out: the boot will come
			h.pw:request_off({ from = "proxy" })
			assert.equal("OFF", h.obs())
			assert.is_false(h.wol:running())
			assert.equal("superseded_by_off", h.last().reason)
			h.run(60000)
			assert.equal(1, #h.jobs("power_off"), "the off once the late boot was ready (EC R6, R8)")
			assert.equal("OFF", h.obs())
			local off = rec_of(h, "off")
			assert.equal(1, #off)
			assert.equal("landed", off[1].result)
		end)

		it("WAKING | Control4 OFF and no boot comes: the Off lands when LATE_ADOPT_MS ends", function()
			h = harness({ start = "standby", sim = { wol_from_standby = false } }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(1000)
			h.pw:request_off({ from = "proxy" })
			h.run(config.LATE_ADOPT_MS + 1000)
			local off = rec_of(h, "off")
			assert.equal(1, #off)
			assert.equal("landed", off[1].result)
			assert.equal("stayed_off", off[1].reason)
			assert.equal(0, #h.jobs("power_off"))
		end)

		it("BOOTING | ready with an intent: picture, then the input; Powered On; no Turned On Outside", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ input = 1003, from = "proxy" })
			h.run(40000)
			assert.equal(1, h.picture.calls)
			assert.equal(1, #h.inputs.applies)
			assert.is_true(h.inputs.applies[1].at - T0 >= h.states[#h.states].at, "the input after ready")
			assert.same({ 1 }, h.events)
			assert.equal("AV In", h.last().what)
		end)

		it("BOOTING | ready with no intent: Powered On and Turned On Outside Control4, nothing sent", function()
			h = harness({ start = "standby" }).settled()
			h.sim.remote_power()
			h.run(config.POLL_OFF_MS + 30000)
			assert.same({ 1, 3 }, h.events)
			assert.equal(0, h.picture.calls)
		end)

		it("BOOTING | ready with desired off: the off sequence", function()
			h = harness({ start = "standby" }).settled()
			h.sim.remote_power()
			h.wait_for("BOOTING")
			h.pw:request_off({ from = "proxy" })
			h.run(60000)
			assert.equal(1, #h.jobs("power_off"))
			assert.equal("OFF", h.obs())
			assert.equal("landed", rec_of(h, "off")[1].result)
		end)

		it("BOOTING | silence confirmed: OFF, proxy OFF (turned off again, EP R3); an On in progress fails", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ from = "proxy" })
			h.wait_for("BOOTING")
			h.sim.power = "standby"   -- the remote, during the boot
			h.run(20000)
			assert.equal("OFF", h.obs())
			assert.same({ "OFF", "ON", "OFF" }, h.proxy)
			assert.equal("turned_off_again", h.last().reason)
			assert.equal(1, h.sim.woke, "not a wake to repeat")
		end)

		it("BOOTING | refused on both servers beyond BOOT_WINDOW_MS: UNREACHABLE, the On fails", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ from = "proxy" })
			h.wait_for("BOOTING")
			h.sim.mode = function() return "refused" end   -- the boot hangs with no server
			h.run(config.BOOT_WINDOW_MS + 10000)
			assert.equal("UNREACHABLE", h.obs())
			assert.equal("not_answering", h.last().reason)
			assert.equal(5, h.last().event)
		end)

		it("BOOTING | 4660 up and PJLink never answering: ready by 4660 when BOOT_WINDOW_MS ends", function()
			h = harness({ start = "standby", sim = { boot = { up = 5000, pj = 10 ^ 9 } } }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(config.BOOT_WINDOW_MS + 20000)
			assert.equal("ON", h.obs())
		end)

		it("ON | Control4 OFF with an answer within FRESH_READ_MS: SHUTTING_DOWN, the off path", function()
			h = harness().settled()
			h.freshen()
			h.pw:request_off({ from = "proxy" })
			assert.equal("SHUTTING_DOWN", h.obs(), "a fresh answer: the off at once")
			assert.equal(1, #h.jobs("power_off"))
		end)

		it("ON | Control4 OFF while identity is held: refused, nothing sent", function()
			h = harness().settled()
			h.identity.is_held = true
			h.pw:request_off({ from = "proxy" })
			h.run(5000)
			assert.equal(0, #h.jobs("power_off"))
			assert.equal("identity_held", h.last().reason)
			assert.equal(6, h.last().event)
		end)

		it("ON | Control4 OFF with the off path's server unusable: failed, no switch to the other path", function()
			h = harness().settled()
			h.transport.unusable.k01 = "4660 not answering"
			h.pw:request_off({ from = "proxy" })
			assert.equal("ON", h.obs())
			assert.equal(0, #h.jobs("power_off") + #h.jobs("power_off_full"))
			assert.equal("failed", h.last().result)
			assert.equal("path_unusable", h.last().reason)
			assert.equal(6, h.last().event)
		end)

		it("ON | silence confirmed, no intent: OFF, link closed; Powered Off, Turned Off Outside Control4", function()
			h = harness().settled()
			h.sim.power = "standby"
			h.run(config.POLL_ON_MS + 15000)
			assert.equal("OFF", h.obs())
			assert.is_true(#h.transport.closes >= 1)
			assert.same({ 2, 4 }, h.events)
			assert.equal("outside", h.last().reason)
		end)

		it("ON | one silent contact is not silence: a network blip is absorbed", function()
			h = harness().settled()
			h.sim.drop = 1
			h.run(config.POLL_ON_MS + 100)
			assert.equal(0, h.sim.drop, "one contact was silent")
			h.run(60000)
			assert.equal("ON", h.obs())
			assert.same({ "ON" }, h.proxy)
		end)

		it("ON | Control4 ON: no Wake-on-LAN; the input applied when one came", function()
			h = harness().settled()
			h.pw:request_on({ from = "proxy" })
			assert.equal("landed", h.last().result)
			assert.equal("already_on", h.last().reason)
			h.pw:request_on({ input = 1002, from = "proxy" })
			h.run(3000)
			assert.is_nil(h.sent_wol)
			assert.equal(1, #h.inputs.applies)
			assert.equal(0, h.picture.calls, "no unblank outside a power-on")
			assert.equal("HDMI 3", h.last().what)
		end)

		it("SHUTTING_DOWN | the off failed with written = false: back to ON, one more attempt", function()
			h = harness().settled()
			h.freshen()
			h.queue.paused = true
			h.pw:request_off({ from = "proxy" })
			assert.equal("SHUTTING_DOWN", h.obs())
			h.run(config.FRESH_READ_MS + 10)   -- the standby's deadline passes in the queue
			h.queue.paused = false
			h.queue.kick()
			h.run(1000)
			assert.equal(2, #h.jobs("power_off"), "nothing reached the projector: one more attempt")
			assert.equal(1, h.sim.offs, "the projector got exactly one")
			h.run(30000)
			assert.equal("OFF", h.obs())
		end)

		it("SHUTTING_DOWN | the off answered nak, no_reply or reply_timeout: watch for silence, no second off", function()
			for _, reply in ipairs({ "nak", "no_reply", "reply_timeout" }) do
				h = harness({ sim = { off_reply = reply } }).settled()
				h.pw:request_off({ from = "proxy" })
				h.run(40000)
				assert.equal(1, #h.jobs("power_off"), reply)
				assert.equal(1, h.sim.offs, reply)
				assert.equal("OFF", h.obs(), reply)
				assert.equal("landed", rec_of(h, "off")[1].result, reply)
				invariants(h)
			end
			h = nil
		end)

		it("SHUTTING_DOWN | STANDBY_LOOKS both ways: refused counts as silence only when it says so", function()
			h = harness({ sim = { looks = "refused" }, cfg = { STANDBY_LOOKS = "refused" } }).settled()
			h.pw:request_off({ from = "proxy" })
			h.run(30000)
			assert.equal("OFF", h.obs())
			assert.equal("landed", rec_of(h, "off")[1].result)
			invariants(h)
			h = harness({ sim = { looks = "refused" } }).settled()   -- STANDBY_LOOKS = silent
			h.pw:request_off({ from = "proxy" })
			h.run(config.OFF_WINDOW_MS + 10000)
			assert.equal(1, h.sim.offs, "never a second standby")
			assert.equal("UNREACHABLE", h.obs(), "refusing, never silent: Not Answering, not On")
			assert.equal("failed", rec_of(h, "off")[1].result)
			assert.equal("refusing", rec_of(h, "off")[1].reason)
		end)

		it("SHUTTING_DOWN | silence confirmed after OFF_MIN_HOLD_MS: OFF, link closed, Powered Off, landed", function()
			h = harness({ sim = { going_ms = 100 } }).settled()
			h.pw:request_off({ from = "proxy" })
			h.run(4000)
			assert.equal("SHUTTING_DOWN", h.obs(), "OFF_MIN_HOLD_MS not passed yet")
			h.run(10000)
			assert.equal("OFF", h.obs())
			assert.same({ 2 }, h.events, "Powered Off, not outside")
			assert.is_true(#h.transport.closes >= 1)
			assert.is_true(h.last().ms >= config.OFF_MIN_HOLD_MS)
		end)

		it("SHUTTING_DOWN | OFF_WINDOW_MS ends still answering: ON, failed, not repeated", function()
			h = harness({ sim = { ignore_off = true } }).settled()
			h.pw:request_off({ from = "proxy" })
			h.run(config.OFF_WINDOW_MS + 1000)
			assert.equal("ON", h.obs())
			assert.equal("still_answering", h.last().reason)
			assert.equal(1, #h.jobs("power_off"))
			assert.same({ "ON" }, h.proxy)
		end)

		it("SHUTTING_DOWN | Control4 ON before the off was sent: the off is withdrawn, never written", function()
			h = harness().settled()
			h.queue.paused = true
			h.pw:request_off({ from = "proxy" })
			h.pw:request_on({ from = "proxy" })
			h.queue.paused = false
			h.queue.kick()
			h.run(5000)
			assert.equal(0, h.sim.offs)
			assert.equal("ON", h.obs())
			local results = {}
			for _, r in ipairs(h.outcomes()) do results[#results + 1] = r.cmd .. " " .. r.result end
			assert.same({ "off superseded", "on landed" }, results)
		end)

		it("UNREACHABLE | answer or up: BOOTING, identity checked, as from OFF", function()
			h = harness({ start = "standby", sim = { looks = "refused" } }).settled()
			h.run(config.BOOT_WINDOW_MS)
			assert.equal("UNREACHABLE", h.obs())
			h.sim.power, h.sim.looks = "on", "silent"
			h.run(config.POLL_BACKOFF_MAX_MS)
			assert.equal("ON", h.obs())
			assert.same({ "ON" }, h.proxy)
		end)

		it("UNREACHABLE | silence confirmed: OFF, proxy OFF", function()
			h = harness({ start = "standby", sim = { looks = "refused" } }).settled()
			h.run(config.BOOT_WINDOW_MS)
			assert.equal("UNREACHABLE", h.obs())
			h.sim.looks = "silent"
			h.run(config.POLL_BACKOFF_MAX_MS * 2)
			assert.equal("OFF", h.obs())
			assert.same({ "OFF" }, h.proxy)
		end)

		it("UNREACHABLE | Control4 ON: woken as from OFF", function()
			h = harness({ start = "standby", sim = { looks = "refused" } }).settled()
			h.run(config.BOOT_WINDOW_MS)
			h.pw:request_on({ from = "proxy" })
			assert.equal("WAKING", h.obs())
		end)

		it("any | identity mismatch: the state is kept and the off is refused", function()
			h = harness().settled()
			h.identity.result = "mismatch"
			h.sim.power = "standby"
			h.wait_for("OFF")
			h.sim.power = "on"
			h.wait_for("ON")
			assert.is_true(h.identity.is_held)
			h.pw:request_off({ from = "proxy" })
			h.run(5000)
			assert.equal(0, #h.jobs("power_off"))
		end)

		it("any | address cleared: UNKNOWN, the On ended with its reason, nothing more read", function()
			h = harness({ start = "standby", sim = { wol_from_standby = false } }).settled()
			h.pw:request_on({ from = "proxy" })
			h.address = nil
			h.pw:hint("address")
			assert.equal("UNKNOWN", h.obs())
			assert.is_false(h.wol:running())
			assert.equal("no_address", h.last().reason)
			local n = #h.jobs()
			h.run(600000)
			assert.equal(n, #h.jobs())
		end)

		it("any | address changed: identity reset, read again at the new address", function()
			h = harness().settled()
			local resets = h.identity.resets
			h.address = "10.0.2.161"
			h.pw:hint("address")
			assert.equal("UNKNOWN", h.obs())
			assert.equal(resets + 1, h.identity.resets)
			h.run(3000)
			assert.equal("ON", h.obs())
			assert.same({ "ON" }, h.proxy, "the proxy is not told ON twice")
			assert.same({}, h.events)
		end)
	end)

	describe("the cases of §11.3", function()
		it("the owner's complaint (AC2): from standby after 0 s, 31 s, 5 min and 1 h, one ON with one input lands", function()
			for _, gap in ipairs({ 0, 31000, 300000, 3600000 }) do
				h = harness({ start = "standby" }).settled()
				h.run(gap)
				h.pw:request_on({ input = 1000, from = "proxy" })
				h.run(60000)
				local on = rec_of(h, "on")
				assert.equal(1, #on, "one outcome after a gap of " .. gap)
				assert.equal("landed", on[1].result)
				assert.equal(1, h.sim.woke, "one wake")
				assert.equal(1, #h.inputs.applies, "one input step")
				invariants(h)
			end
			h = nil
		end)

		it("ON before and after SET_INPUT, each twice (EC R1): one sequence, one record", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ input = 1000, from = "proxy" })
			h.pw:request_on({ from = "proxy" })
			h.pw:request_on({ input = 1000, from = "proxy" })
			h.pw:request_on({ from = "proxy" })
			assert.equal(2, h.sent_wol, "one burst")
			h.run(60000)
			assert.equal(1, #rec_of(h, "on"))
			assert.equal(1, h.sim.woke)
			assert.equal("HDMI 1", h.last().what)
		end)

		it("a newer input during the boot wins, and awol.intent follows it", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ input = 1000, from = "proxy" })
			h.run(5000)
			h.pw:request_on({ input = 1001, from = "proxy" })
			assert.equal(1001, h.store.data["awol.intent"].input)
			h.run(60000)
			assert.equal("HDMI 2", h.last().what)
			assert.equal(1, #rec_of(h, "on"))
			assert.is_nil(h.store.data["awol.intent"], "deleted when the intent ends")
		end)

		it("an unknown input is refused and wakes nothing (EC R16)", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ input = 1005, from = "proxy" })
			assert.equal("OFF", h.obs())
			assert.is_nil(h.sent_wol)
			assert.equal("unknown_input", h.last().reason)
		end)

		it("an ON whose input is not confirmed ends failed (Power On Failed); accepted ends accepted", function()
			h = harness({ start = "standby" }).settled()
			h.inputs.result = "failed"
			h.pw:request_on({ input = 1000, from = "proxy" })
			h.run(60000)
			assert.equal("failed", h.last().result)
			assert.equal("input_failed", h.last().reason)
			assert.equal(5, h.last().event)
			invariants(h)
			h = harness({ start = "standby" }).settled()
			h.inputs.result = "accepted"
			h.pw:request_on({ input = 1000, from = "proxy" })
			h.run(60000)
			assert.equal("accepted", h.last().result)
			assert.is_nil(h.last().event)
		end)

		it("an Off whose fresh read met one silent contact waits for the next answer, then sends the standby", function()
			h = harness().settled()
			h.run(25000)
			h.sim.drop = 1   -- the read right after the Off gets no answer: a blip, not an off
			h.pw:request_off({ from = "proxy" })
			h.run(3100)
			assert.equal(0, #h.jobs("power_off"), "no standby without a fresh answer")
			h.run(30000)
			assert.equal(1, #h.jobs("power_off"))
			assert.equal(1, h.sim.offs)
			assert.equal("OFF", h.obs())
			assert.equal("landed", rec_of(h, "off")[1].result)
		end)

		it("an Off with PJLink held: two reads, no standby, failed no_fresh_answer naming the cause (§6.1)", function()
			h = harness().settled()
			h.run(25000)
			h.sim.pjlink = "busy"
			h.pw:request_off({ from = "proxy" })
			h.run(30000)
			assert.equal(0, #h.jobs("power_off"), "never the standby without a fresh answer")
			local off = rec_of(h, "off")[1]
			assert.equal("failed", off.result)
			assert.equal("no_fresh_answer", off.reason)
			assert.same({ reads = 2, cause = "pjlink_held", path = config.POWER_OFF_PATH }, off.detail)
			assert.equal(6, off.event)
		end)

		it("Room Off with the projector already off (EC R9): one read, nothing sent, landed", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_off({ from = "proxy" })
			h.run(5000)
			assert.equal(0, #h.jobs("power_off"))
			assert.equal("landed", h.last().result)
			assert.equal("already_off", h.last().reason)
			assert.same({ "OFF" }, h.proxy)
		end)

		it("the toggle hazard: a delayed reply on power_off never produces a second one", function()
			h = harness({ sim = { lose_reply = true, ignore_off = true } }).settled()
			h.pw:request_off({ from = "proxy" })
			h.run(5000)
			h.pw:request_off({ from = "proxy" })   -- a second press folds into the running Off
			h.run(config.OFF_WINDOW_MS + 30000)
			assert.equal(1, h.sim.offs)
			assert.equal(1, #rec_of(h, "off"))
			assert.equal(6, h.last().event)
			h.pw:request_off({ from = "proxy" })   -- a new Control4 Off after the failure: a new attempt
			h.run(10000)
			assert.equal(2, h.sim.offs)
		end)

		it("a slow boot (beyond the usual) still lands inside the wake window", function()
			h = harness({ start = "standby", sim = { boot = { up = 120000, pj = 130000 } } }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(150000)
			assert.equal("ON", h.obs())
			assert.equal("landed", h.last().result)
		end)

		it("a boot that hangs refusing (EP boot_hang): Power On Failed at the wake window, then Not Answering", function()
			h = harness({ start = "standby", sim = { boot = { up = 3000, pj = 10 ^ 9 }, k01 = "refused" } }).settled()
			h.sim.mode = function() return h.sim.power == "booting" and "refused" or "silent" end
			h.pw:request_on({ from = "proxy" })
			h.run(config.WAKE_WINDOW_MS + 10000)
			local on = rec_of(h, "on")
			assert.equal("failed", on[1].result)
			assert.equal("no_answer", on[1].reason)
			assert.same({ "OFF", "WAKING", "OFF", "UNREACHABLE" }, h.path(), "refused for BOOT_WINDOW_MS: Not Answering")
		end)

		it("a projector that is silent while it starts (boot_silent) is waited for", function()
			h = harness({ start = "standby", sim = { boot = { up = 40000, pj = 45000 } } }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(70000)
			assert.equal("landed", h.last().result)
		end)

		it("start silent for each dit; the update resume and the Director-start drop (V20)", function()
			local intent = { kind = "on", input = 1001, received = E0 - 10, deadline = E0 + 200 }
			h = harness({ start = "standby", store = { ["awol.intent"] = intent } })
			h.pw:start("DIT_UPDATING")
			h.run(12000)
			assert.equal("WAKING", h.obs(), "resumed: the On's deadline has not passed")
			h.run(60000)
			assert.equal("landed", h.last().result)
			assert.equal("ready", h.last().reason, "a resumed On is no already_on")
			assert.equal("resume", h.last().from)
			assert.equal("resume", h.inputs.applies[1].from)
			assert.is_nil(h.store.data["awol.intent"])
			invariants(h)

			h = harness({ start = "standby", store = { ["awol.intent"] = intent } })
			h.pw:start("DIT_STARTUP")
			assert.equal("refused", h.last().result)
			assert.equal("dropped_at_start", h.last().reason)
			assert.is_nil(h.store.data["awol.intent"])
			h.run(60000)
			assert.is_nil(h.sent_wol)
			invariants(h)

			h = harness({ start = "standby", store = { ["awol.intent"] = { kind = "on", received = E0 - 400,
				deadline = E0 - 10 } } })
			h.pw:start("DIT_UPDATING")
			assert.equal("expired", h.last().reason)
			h.run(60000)
			assert.is_nil(h.sent_wol)
		end)

		it("persists awol.seen on each change of the observed power, keeping the other fields", function()
			h = harness({ store = { ["awol.seen"] = { power = "off", input = "31", blank = "10" } } })
			h.pw:start("DIT_ADDING")
			h.run(3000)
			assert.same("on", h.store.data["awol.seen"].power)
			assert.equal("31", h.store.data["awol.seen"].input)
			assert.equal("10", h.store.data["awol.seen"].blank)
		end)

		it("persists BOOTING as off: on means last seen ready (§3.11)", function()
			h = harness({ start = "standby", sim = { boot = { up = 1000, pj = 30000 } } }).settled()
			h.pw:request_on({ from = "proxy" })
			h.wait_for("BOOTING", 30000)
			assert.equal("BOOTING", h.obs())
			assert.equal("off", h.store.data["awol.seen"].power)
			h.wait_for("ON", 120000)
			assert.equal("on", h.store.data["awol.seen"].power)
		end)

		it("a Control4 On or Off makes no outside record beside its own (§4.8)", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ from = "proxy" })
			h.wait_for("ON", 120000)
			h.run(10000)
			h.pw:request_off({ from = "proxy" })
			h.wait_for("OFF", 120000)
			h.run(10000)
			for _, r in ipairs(h.records) do
				assert.are_not.equal("outside", r.from, "an outside record: " .. tostring(r.cmd) .. " " .. tostring(r.reason))
			end
			assert.same({ 1, 2 }, h.events, "Powered On, Powered Off, neither outside")
		end)

		it("at start, a boot found after awol.intent was found is no outside change (§6.1, §6.5)", function()
			local intent = { kind = "on", received = E0 - 10, deadline = E0 + 200 }
			h = harness({ store = { ["awol.seen"] = { power = "off" }, ["awol.intent"] = intent } })
			h.pw:start("DIT_UPDATING")
			h.run(10000)
			assert.equal("ON", h.obs())
			assert.same({ 1 }, h.events, "Powered On, not Turned On Outside Control4")
			for _, r in ipairs(h.records) do assert.are_not.equal("outside", r.from) end

			h = harness({ store = { ["awol.seen"] = { power = "on" } } })
			h.pw:start("DIT_STARTUP")
			h.run(10000)
			assert.equal("ON", h.obs())
			assert.same({}, h.events, "awol.seen said on: no event")
			assert.same({}, h.records, "and no record: nothing changed outside Control4")
		end)

		it("a resumed On keeps its wake window counted from receipt; past it, nothing is sent (V20)", function()
			local secs = math.floor((config.WAKE_WINDOW_MS + config.BOOT_WINDOW_MS + config.INPUT_WINDOW_MS) / 1000)
			local intent = { kind = "on", received = E0 - 100, deadline = E0 - 100 + secs }
			h = harness({ start = "standby", sim = { wol_from_standby = false }, store = { ["awol.intent"] = intent } })
			h.pw:start("DIT_UPDATING")
			h.run(config.WAKE_WINDOW_MS - 100000 - 1000)
			assert.equal("WAKING", h.obs())
			h.run(2000 + config.POLL_TRANSITION_MS)
			assert.equal("failed", h.last().result)
			assert.equal("no_answer", h.last().reason)

			intent = { kind = "on", received = E0 - 200, deadline = E0 - 200 + secs }
			h = harness({ start = "standby", store = { ["awol.intent"] = intent } })
			h.pw:start("DIT_UPDATING")
			h.run(30000)
			assert.is_nil(h.sent_wol, "the wake window has passed: no packet")
			assert.equal("no_answer", h.last().reason)
			assert.equal("OFF", h.obs())
		end)

		it("exports its record reasons as power.REASONS (§4.8)", function()
			for _, key in ipairs({ "ready", "already_on", "no_answer", "startup_guard", "superseded_by_off", "silence",
				"stayed_off", "no_fresh_answer", "refusing", "superseded_by_on", "found_on", "found_off" }) do
				assert.is_true(power.REASONS[key], key)
			end
		end)

		it("stop() silences every timer and callback, and keeps awol.intent for the update resume", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(1000)
			local n, states = #h.jobs(), #h.states
			h.pw:stop()
			assert.is_false(h.wol:running())
			h.run(600000)
			assert.equal(n, #h.jobs())
			assert.equal(states, #h.states)
			assert.is_truthy(h.store.data["awol.intent"])
		end)

		it("a datagram hint polls at once, rate-capped; it never changes the state by itself", function()
			h = harness({ start = "standby" }).settled()
			local n = #h.jobs()
			h.pw:hint("datagram")
			h.pw:hint("datagram")
			h.pw:hint("datagram")
			h.run(1)
			assert.equal(n + 1, #h.jobs())
			assert.equal("OFF", h.obs())
		end)

		it("polls as §6.1 says: 30 s on, 60 s off, 2 s in a transition", function()
			h = harness().settled()
			local n = #h.jobs("input_read")
			h.run(90000)
			assert.equal(n + 3, #h.jobs("input_read"))
			invariants(h)
			h = harness({ start = "standby" }).settled()
			n = #h.jobs("probe")
			h.run(120000)
			assert.equal(n + 2, #h.jobs("probe"))
		end)

		it("state() and ready() say what the machine knows", function()
			h = harness().settled()
			local s = h.pw:state()
			assert.equal("ON", s.observed)
			assert.equal("On", s.word)
			assert.is_true(h.pw:ready())
			assert.equal("standby", s.off_path)
			h.freshen()
			h.pw:request_off({ from = "proxy" })
			s = h.pw:state()
			assert.equal("off", s.desired)
			assert.equal("off", s.intent.kind)
			assert.is_false(h.pw:ready())
		end)
	end)

	-- Part 2: whole sequences against the Lua fake projector ------------------------------------

	describe("against the Lua fake projector, through the real transport, queue and modules", function()
		local fake = require("helpers.fake_c4")
		local FP = require("helpers.fake_projector")
		local tcp_tx = require("common.tcp_tx")
		local md5 = require("common.md5")
		local transport = require("projector.transport")
		local queue = require("projector.queue")
		local identity = require("projector.identity")
		local inputs = require("projector.inputs")
		local picture = require("projector.picture")
		local store = require("projector.store")

		-- The objects the driver builds at late init (§4.18), wired as §4.7 says: every exchange
		-- result to power, inputs and picture, then to the job's done.
		local function stack(opts)
			opts = opts or {}
			local c4, env = fake.install_c4()
			local s = { c4 = c4, env = env, states = {}, records = {}, proxy = {}, events = {}, errors = {} }
			s.pj = FP.new({ profile = "ltv3500pro", start = opts.start or "on", set = opts.set,
				host = HOST, controller = "10.0.2.10" }):attach(fake)
			fake.set_device_mac(env, 6001, MAC)
			local cfg = setmetatable(deep(opts.cfg or {}), { __index = config })
			local function now() return c4:GetTime() end
			local function epoch() return E0 + math.floor((c4:GetTime() - T0) / 1000) end
			local function timer(ms, fn)
				local t = c4:SetTimer(ms, function() fn() end)
				return { cancel = function() t:Cancel() end }
			end
			local function sink(level)
				return function(fmt, ...)
					local ok, msg = pcall(string.format, fmt, ...)
					msg = ok and msg or tostring(fmt)
					if os.getenv("POWER_SPEC_TRACE") then print(string.format("%8d %s %s", c4:GetTime() - T0, level, msg)) end
					if level == "error" then s.errors[#s.errors + 1] = msg end
				end
			end
			local log = { debug = sink("debug"), info = sink("info"), warn = sink("warn"), error = sink("error"),
				always = sink("info") }
			local function nop() end
			local function record(r) s.records[#s.records + 1] = r end
			local address = function() return HOST end
			for k, v in pairs(opts.persist or {}) do c4:PersistSetValue(k, deep(v)) end
			s.store = store.new({ log = log, get = function(k) return c4:PersistGetValue(k) end,
				set = function(k, v) c4:PersistSetValue(k, v) end, delete = function(k) c4:PersistDeleteValue(k) end })
			s.store:load()
			local tx = tcp_tx.new({ client = function() return c4:CreateTCPClient() end, timer = timer, now = now,
				log = log, config = cfg })
			s.tr = transport.new({ now = now, timer = timer, log = log, config = cfg, tx = tx, address = address,
				password = function() return "" end, md5 = md5.hex or md5.sumhexa or nop, on_health = nop })
			s.id = identity.new({ log = log, epoch = epoch, timer = timer, config = cfg, store = s.store,
				arp = function() return c4:GetDeviceMAC(6001) end, override = function() return "" end,
				search = function() return false end, listening = function() return false end, on_change = nop,
				address = address })
			local pw, ins, pic
			s.q = queue.new({ now = now, timer = timer, log = log, config = cfg, transport = s.tr, identity = s.id,
				on_result = function(_, r)
					if pw then pw:note(r) end
					if ins then ins:note(r) end
					if pic then pic:note(r) end
				end })
			ins = inputs.new({ now = now, epoch = epoch, timer = timer, log = log, config = cfg, queue = s.q,
				on_input = nop, on_outcome = record })
			pic = picture.new({ now = now, epoch = epoch, timer = timer, log = log, config = cfg, queue = s.q,
				on_outcome = record, on_blank = nop })
			s.wol = wol.new({ now = now, timer = timer, log = log, config = cfg,
				send = function(mac, port) c4:SendWOL(mac, port) end })
			pw = power.new({ now = now, epoch = epoch, timer = timer, log = log, config = cfg, queue = s.q,
				transport = s.tr, wol = s.wol, identity = s.id, inputs = ins, picture = pic, store = s.store,
				address = address,
				on_state = function(new, old, why)
					s.states[#s.states + 1] = { new = new, old = old, why = why }
					if why.proxy then s.proxy[#s.proxy + 1] = why.proxy end
					for _, e in ipairs(why.events or {}) do s.events[#s.events + 1] = e end
				end,
				on_outcome = function(r)
					record(r)
					if r.event then s.events[#s.events + 1] = r.event end
				end })
			s.pw = pw
			function s.run(ms)
				local step = 500
				while ms > 0 do
					c4.advance(math.min(step, ms))
					ms = ms - step
				end
			end
			function s.obs() return pw:state().observed end
			function s.wait_for(state, max)
				local t = 0
				while s.obs() ~= state and t < (max or 400000) do
					s.run(500)
					t = t + 500
				end
				assert.equal(state, s.obs(), "reached " .. state)
				return t
			end
			function s.outcomes(cmd)
				local out = {}
				for _, r in ipairs(s.records) do
					if r.from ~= "outside" and (cmd == nil or r.cmd == cmd) then out[#out + 1] = r end
				end
				return out
			end
			-- every byte the driver wrote to a socket
			function s.written()
				local out = {}
				for _, r in ipairs(fake.net_record()) do
					if r.op == "tcp_send" then out[#out + 1] = r.args[2] end
				end
				return out
			end
			function s.check()
				assert.same({}, s.errors, "no error logged")
				for i = 2, #s.proxy do assert.is_true(s.proxy[i] ~= s.proxy[i - 1], "never twice in a row") end
				for _, bytes in ipairs(s.written()) do
					assert.is_nil(bytes:find("POWR 1", 1, true), "POWR 1 is never sent")
				end
				assert.equal(0, s.pj:count({ kind = "rx", verdict = "unmatched" }), "4660 never merges two frames (AC5)")
			end
			return s
		end

		local function standby_offs(s) return s.pj:count({ kind = "rx", server = "k01", cmd = "power_off" }) end
		local function shutdowns(s) return s.pj:count({ kind = "rx", cmd = "POWR 0" }) end

		for _, path in ipairs({ "standby", "shutdown" }) do
			for _, ports in ipairs({ "silent", "refused" }) do
				for _, from_off in ipairs({ false, true }) do
					local name = string.format("POWER_OFF_PATH %s, standby and off ports %s, wol.from_off %s",
						path, ports, tostring(from_off))
					it(name .. ": an Off and an On, each landing once (or failing as the switches say)", function()
						local s = stack({
							cfg = { POWER_OFF_PATH = path, STANDBY_LOOKS = ports },
							set = { ["switches.standby.ports"] = ports, ["switches.off.ports"] = ports,
								["switches.wol.from_off"] = from_off },
						})
						s.pw:start("DIT_ADDING")
						s.wait_for("ON", 20000)
						s.pw:request_off({ from = "proxy" })
						s.wait_for("OFF", 90000)
						local off = s.outcomes("off")
						assert.equal(1, #off)
						assert.equal("landed", off[1].result)
						assert.equal(path == "standby" and 1 or 0, standby_offs(s))
						assert.equal(path == "shutdown" and 1 or 0, shutdowns(s))
						s.run(30000)
						assert.equal(path == "standby" and "standby" or "off", s.pj:get("power"))
						s.pw:request_on({ input = 1001, from = "proxy" })
						local wakes = path == "standby" or from_off
						if wakes then
							s.wait_for("ON", 120000)
							s.run(30000)
							local on = s.outcomes("on")
							assert.equal(1, #on)
							assert.equal("landed", on[1].result, tostring(on[1].reason))
							assert.equal("hdmi2", s.pj:get("source"))
							assert.equal("on", s.pj:get("power"))
						else
							s.run(config.WAKE_WINDOW_MS + 5000)
							local on = s.outcomes("on")
							assert.equal(1, #on)
							assert.equal("failed", on[1].result)
							assert.equal("no_answer", on[1].reason)
							assert.equal(5, on[1].event)
							assert.equal("off", s.pj:get("power"), "Wake-on-LAN cannot undo the full shutdown")
						end
						assert.equal(path == "standby" and 1 or 0, standby_offs(s), "never a second standby")
						assert.equal(path == "shutdown" and 1 or 0, shutdowns(s))
						s.check()
					end)
				end
			end
		end

		it("the owner's complaint (AC2): from standby after 0 s, 31 s and 5 min, one ON with SET_INPUT lands", function()
			for _, gap in ipairs({ 0, 31000, 300000 }) do
				local s = stack({ start = "standby", set = { ["settings.default_source"] = "home" },
					persist = { ["awol.identity"] = { mac = MAC, how = "arp", at = E0 - 86400 } } })
				s.pw:start("DIT_ADDING")
				s.wait_for("OFF", 30000)
				s.run(gap)
				s.pw:request_on({ input = 1000, from = "proxy" })
				s.pw:request_on({ from = "proxy" })
				s.wait_for("ON", 60000)
				s.run(30000)
				local on = s.outcomes("on")
				assert.equal(1, #on, "one outcome")
				assert.equal("landed", on[1].result, tostring(on[1].reason))
				assert.equal(1, s.pj:count({ kind = "exec", action = "power:resume" }), "one wake")
				assert.equal("livetv", s.pj:get("foreground"), "the input fixed the Android home (EP R2)")
				assert.equal("hdmi1", s.pj:get("source"))
				s.check()
			end
		end)

		it("V31 against the fake: an ON just after a Director start sends no magic packet", function()
			local s = stack({ start = "standby",
				persist = { ["awol.identity"] = { mac = MAC, how = "arp", at = E0 - 86400 } } })
			s.pw:start("DIT_STARTUP")
			s.pw:request_on({ from = "proxy" })
			s.run(60000)
			assert.equal(0, s.pj:count({ kind = "wol" }))
			assert.equal("standby", s.pj:get("power"))
			assert.equal("startup_guard", s.outcomes("on")[1].reason)
			s.check()
		end)

		it("ports refused in standby while STANDBY_LOOKS says silent: the off is never taken for landed", function()
			local s = stack({ set = { ["switches.standby.ports"] = "refused" } })
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			s.pw:request_off({ from = "proxy" })
			s.run(config.OFF_WINDOW_MS + 20000)
			assert.equal(1, standby_offs(s))
			assert.equal("standby", s.pj:get("power"))
			assert.equal("UNREACHABLE", s.obs())
			assert.equal("refusing", s.outcomes("off")[1].reason)
			s.check()
		end)

		it("wol.from_standby false: the burst ends at the wake window with Power On Failed", function()
			local s = stack({ start = "standby", set = { ["switches.wol.from_standby"] = false },
				persist = { ["awol.identity"] = { mac = MAC, how = "arp", at = E0 - 86400 } } })
			s.pw:start("DIT_ADDING")
			s.wait_for("OFF", 30000)
			s.pw:request_on({ from = "proxy" })
			s.run(config.WAKE_WINDOW_MS + 5000)
			assert.equal("OFF", s.obs())
			assert.equal("no_answer", s.outcomes("on")[1].reason)
			assert.is_true(s.pj:count({ kind = "wol" }) > 100, "the bounded burst reached the fake")
			s.check()
		end)

		it("start-up sends nothing that changes the projector, on or in standby, for each dit", function()
			for _, start in ipairs({ "on", "standby" }) do
				for _, dit in ipairs({ "DIT_ADDING", "DIT_STARTUP", "DIT_UPDATING" }) do
					local s = stack({ start = start })
					s.pw:start(dit)
					s.run(120000)
					assert.same({}, s.pj:actions(), start .. " " .. dit .. ": the fake executed nothing")
					assert.equal(0, s.pj:count({ kind = "wol" }))
					for _, r in ipairs(fake.net_record()) do
						assert.is_true(r.op ~= "udp_send", "no datagram, no Wake-on-LAN")
					end
					for _, bytes in ipairs(s.written()) do
						assert.is_truthy(bytes:find("?", 1, true), "only queries: " .. bytes)
					end
					s.check()
				end
			end
		end)

		it("the toggle hazard: lose_reply on power_off never produces a second one", function()
			local s = stack()
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			s.pj:fault("lose_reply", { server = "k01", match = "power_off" })
			s.pw:request_off({ from = "proxy" })
			s.wait_for("OFF", 90000)
			assert.equal(1, standby_offs(s))
			assert.equal("landed", s.outcomes("off")[1].result)
			s.check()
		end)

		it("reply_delay on power_off: one standby, confirmed by silence", function()
			local s = stack()
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			s.pj:fault("reply_delay", { server = "k01", ms = 8000 })
			s.pw:request_off({ from = "proxy" })
			s.wait_for("OFF", 90000)
			assert.equal(1, standby_offs(s))
			s.check()
		end)

		it("follows the remote both ways and sends nothing back (EP P2, P8)", function()
			local s = stack()
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			local before = #s.written()
			s.pj:key("power")
			s.wait_for("OFF", 90000)
			assert.same({ 2, 4 }, s.events)
			s.pj:key("power")
			s.wait_for("ON", 120000)
			assert.same({ 2, 4, 1, 3 }, s.events)
			for i = before + 1, #s.written() do
				assert.is_truthy(s.written()[i]:find("?", 1, true), "only reads after the remote")
			end
			assert.same({ "ON", "OFF", "ON" }, s.proxy)
			s.check()
		end)

		it("an ON during the shutdown wakes the projector once it is off; one standby, one wake", function()
			local s = stack()
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			s.pw:request_off({ from = "proxy" })
			s.run(600)
			s.pw:request_on({ input = 1002, from = "proxy" })
			s.wait_for("WAKING", 60000)
			s.wait_for("ON", 120000)
			s.run(30000)
			assert.equal(1, standby_offs(s))
			assert.equal("hdmi3", s.pj:get("source"))
			assert.equal(1, s.pj:count({ kind = "exec", action = "power:resume" }))
			s.check()
		end)
	end)
end)
