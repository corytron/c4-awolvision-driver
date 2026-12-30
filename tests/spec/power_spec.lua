-- projector/power.lua: the power state machine of docs/v1-design.md §6.1, with §4.8, §5.5, §6.4,
-- §6.5, §6.6 and decisions V8, V9, V10, V20, V21, V31.
--
-- Part 1 runs the machine against spec doubles built from §4's interfaces: a queue that runs one
-- exchange at a time against a small simulated projector (its power timeline, its ports per state,
-- Wake-on-LAN), and doubles of identity, inputs, picture, transport, store and the address module.
-- projector.wol and projector.readiness are the real modules. It also holds the amendments of
-- 2026-12-03: the report hold of the proxy ON (power-timing PT1 to PT4, TR1 to TR6, PE1 to PE28, PTA1
-- to PTA3, PTA7; v1 V38 to V40), readiness and the stage recorder (PT5, §4.20), the address module's
-- hooks (AF26, AF27, V47) and the two UNREACHABLE rows (EP P17, P18). Part 2 runs whole power-ons and
-- power-offs through the real transport, queue,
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
--
-- The standby's own power-off dialog (the settling contract of 2026-12-03, measured: UNIT): with `dialog` set to
-- a number of ms, the 4660 Power_Off of an ON projector starts "dialog" instead of "going": the ports answer as
-- on, `%1INPT ?` reads `dialog_raw` (default ERR3, the dialog is an Android screen), and after `dialog` ms the
-- unit is in standby by itself; the 4660 enter key (key_enter) while the dialog is up shortens what is left to
-- 4 s (unless `ok_ignored`), its reply is lost with `ok_reply` = "no_reply". `after_off` is a table of fields laid
-- on the simulator at the Power_Off (a PJLink gone busy, say). `oks` counts the enter keys received.

local IDENT = { INF2 = "%1INF2=LTV-3500Pro\r", SVER = "%2SVER=V1.00.1A.20250506.0.0\r", NAME = "%1NAME=AWOL\r",
	CLSS = "%1CLSS=CLASS2\r" }

local function simulator(clk, opts)
	local s = { power = opts.start or "on", looks = "silent", pjlink = "ok", k01 = "ok", input = "31",
		boot = { up = 15000, pj = 18000 }, going_ms = 3000, wol_from_standby = true, wol_from_off = false,
		packets = 0, woke = 0, offs = 0, oks = 0, lines = {}, frames = {} }
	for k, v in pairs(opts.sim or {}) do s[k] = v end

	function s.boot_now()
		s.power, s.boot_at = "booting", clk.t
		s.woke = s.woke + 1
	end
	function s.go(to)
		s.power, s.go_at, s.to = "going", clk.t, to
	end
	function s.settle()
		-- booting ends when both servers are up: PJLink at boot.pj and 4660 at boot.k01 (default: the network's
		-- coming up, boot.up; on the unit 4660 comes after PJLink, set boot.k01 above boot.pj for that order)
		if s.power == "booting" and clk.t - s.boot_at >= math.max(s.boot.pj, s.boot.k01 or 0) then s.power = "on" end
		if s.power == "going" and clk.t - s.go_at >= s.going_ms then s.power = s.to end
		if s.power == "dialog" and clk.t >= s.dialog_until then s.power = "standby" end
	end
	-- the mode of a server now: "ok", "busy", "refused", "silent"
	function s.mode(server)
		s.settle()
		-- a projector at another address (a move): the bound address is silent
		if s.bound and s.host and s.bound() ~= s.host then return "silent" end
		if (s.drop or 0) > 0 then
			s.drop = s.drop - 1
			return "silent"
		end
		local p = s.power
		if p == "on" or p == "going" or p == "dialog" then return server == "pjlink" and s.pjlink or s.k01 end
		if p == "booting" then
			local dt = clk.t - s.boot_at
			if dt < s.boot.up then return "silent" end
			if server == "k01" then return dt >= (s.boot.k01 or s.boot.up) and s.k01 or "refused" end
			return dt >= s.boot.pj and s.pjlink or "refused"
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
		local r = { server = server, op = job.op, written = false, at = clk.t, host = q.force_host or h.address }
		if job.op == "probe" then
			local m = sim.mode("k01")
			r.outcome = (m == "ok" and "connected") or (m == "refused" and "refused") or "connect_timeout"
			if r.outcome == "connected" then   -- the kept link's probe proves nothing (§4.5): transport sets kept
				r.kept = h.transport.link_open or nil
				h.transport.link_open = true
			end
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
			h.transport.link_open = true
			sim.frames[#sim.frames + 1] = job.k01
			if job.k01 == "key_enter" then
				sim.oks = sim.oks + 1
				sim.settle()
				if sim.power == "dialog" and not sim.ok_ignored then
					sim.dialog_until = math.min(sim.dialog_until, clk.t + 4000)
				end
				if sim.ok_reply == "no_reply" then
					r.outcome = "no_reply"
					return r, h.cfg.KEY_REPLY_MS
				end
			end
			if job.k01 == "power_off" then
				sim.offs = sim.offs + 1
				for k, v in pairs(sim.after_off or {}) do sim[k] = v end
				if sim.dialog and not sim.ignore_off and sim.power == "on" then
					sim.power, sim.dialog_until = "dialog", clk.t + sim.dialog
				elseif not sim.ignore_off and sim.power == "on" then
					sim.go("standby")
				end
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
			if sim.power == "dialog" then raw = sim.dialog_raw or "%1INPT=ERR3\r" end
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
		job.id, job.at = q.next_id, clk.t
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

	-- none of the driver's own exchanges is in flight (a spec may hold it busy)
	function q.quiet() return not q.inflight and not q.busy end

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
	local h = { states = {}, records = {}, proxy = {}, proxy_at = {}, order = {}, events = {}, errors = {}, logs = {},
		timings = {}, releases = {} }
	h.clk = clock()
	h.cfg = setmetatable(deep(opts.cfg or {}), { __index = config })
	h.sim = simulator(h.clk, opts)
	h.sim.bound = function() return h.address end
	local clk = h.clk
	-- the dealer's two delays, as the closures of delays.lua over the properties would answer, now
	h.delays = { report = opts.report_ms or 0, input = opts.input_ms or 0 }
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

	h.inputs = { wants = {}, applies = {}, cancels = {}, result = "landed", apply_ms = 2000, detail = nil }
	function h.inputs.want(self, b)
		local r = ROWS[tonumber(b)]
		if not r then return nil, "no input " .. tostring(b) .. " on this projector" end
		self.wanted, self.wants[#self.wants + 1] = r, b
		return r
	end
	function h.inputs.apply(self, from, done, args)
		local a = { from = from, at = clk.t, row = self.wanted, opts = args, done = done }
		self.applies[#self.applies + 1] = a
		clk.timer(self.apply_ms, function()
			if a.cancelled then return end
			a.finished = true
			local detail = { seen = a.row and a.row.name }
			if self.result == "landed" then detail.landed_at, detail.landed_ms = clk.t, 1500 end
			for k, v in pairs(self.detail or {}) do detail[k] = v end
			done(self.result, detail)
		end)
	end
	-- inputs.lua tells the step's own caller at once: done("failed", { reason = "cancelled" }); cancel_done
	-- makes this double do the same
	function h.inputs.cancel(self, why)
		self.cancels[#self.cancels + 1] = why
		for _, a in ipairs(self.applies) do
			if not a.cancelled and not a.finished then
				a.cancelled = true
				if self.cancel_done then a.done("failed", { reason = "cancelled", why = why }) end
			end
		end
	end

	h.picture = { calls = 0 }
	function h.picture.after_power_on(self, done, still)
		self.calls = self.calls + 1
		self.still = still   -- §12 H3: the power sequence's still(), for a deferred unblank
		clk.timer(40, function() done("unchanged", {}) end)
	end

	h.transport = { closes = {}, unusable = {}, link_open = false }
	function h.transport.usable(self, server)
		if self.unusable[server] then return false, self.unusable[server] end
		return true
	end
	function h.transport.k01_close(self, why)
		self.closes[#self.closes + 1] = why
		self.link_open = false
	end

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

	-- the address module (address-follow §12.3): nothing in it acts, it records what power calls and holds
	-- when_settled waiters while `settling` is true
	if opts.address_object then
		local ad = { calls = {}, settling = false, waiters = {}, is_verified = true }
		function ad.outage(_, kind) ad.calls[#ad.calls + 1] = "outage:" .. tostring(kind) end
		function ad.when_settled(_, fn)
			ad.calls[#ad.calls + 1] = "when_settled"
			if not ad.settling then return fn() end
			ad.waiters[#ad.waiters + 1] = fn
		end
		function ad.wake_started() ad.calls[#ad.calls + 1] = "wake_started" end
		function ad.wake_ended() ad.calls[#ad.calls + 1] = "wake_ended" end
		function ad.proven() ad.calls[#ad.calls + 1] = "proven" end
		function ad.verified() return ad.is_verified end
		function ad.moved_to() return ad.moved end   -- #95: where the projector announced itself, when not here
		function ad.count(_, what)
			local n = 0
			for _, c in ipairs(ad.calls) do if c == what then n = n + 1 end end
			return n
		end
		function ad.release()   -- the follow ended (or SETTLE_MAX_MS): every waiter goes, once
			ad.settling = false
			local list = ad.waiters
			ad.waiters = {}
			for _, fn in ipairs(list) do fn() end
		end
		h.ad = ad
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
		delays = { report_ms = function() return h.delays.report end, input_ms = function() return h.delays.input end },
		on_timing = function(list, kind, at_epoch, info)
			h.timings[#h.timings + 1] = { list = list, kind = kind, epoch = at_epoch, info = deep(info) }
		end,
		address_object = h.ad and function() return h.ad end or nil,
		on_state = function(new, old, why)
			h.states[#h.states + 1] = { new = new, old = old, why = why, at = clk.t - T0 }
			if why.proxy then
				h.proxy[#h.proxy + 1] = why.proxy
				h.proxy_at[#h.proxy] = clk.t - T0
				h.order[#h.order + 1] = "proxy " .. why.proxy
				-- PTA2: a proxy ON that came from a release pairs with a contact within FRESH_READ_MS
				if why.reason == "report_released" then h.releases[#h.releases + 1] = h.pw:contact_fresh() end
			end
			for _, e in ipairs(why.events or {}) do h.events[#h.events + 1] = e end
		end,
		on_outcome = function(rec)
			h.records[#h.records + 1] = rec
			h.order[#h.order + 1] = "record " .. tostring(rec.cmd) .. " " .. tostring(rec.result)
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
	for _, fresh in ipairs(h.releases) do
		assert.is_true(fresh, "a release pairs with a contact within FRESH_READ_MS (PTA2)")
	end
	-- TR6: a call that changes no state carries a proxy ON only as a release
	for _, s in ipairs(h.states) do
		if s.new == s.old and s.why.proxy ~= nil then
			assert.equal("report_released", s.why.reason)
			assert.equal("ON", s.why.proxy)
		end
	end
	for _, j in ipairs(h.queue.log) do
		assert.is_true(j.pjlink == nil or not j.pjlink:find("^%%1POWR 1"), "POWR 1 is never sent")
		assert.is_true(j.pjlink == nil or not j.pjlink:find("IRES", 1, true), "no IRES read in release 1 (PT9, PTA5)")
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
			assert.is_true(#h.jobs("probe") + #h.jobs("input_read") >= 7, "a read every POLL_TRANSITION_MS")
			assert.is_true(#h.jobs("probe") >= 3 and #h.jobs("input_read") >= 3, "the 4660 probe and PJLink's INPT ? in turn")
			h.run(5000)
			assert.equal("BOOTING", h.obs(), "the first read the projector accepts")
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
			assert.equal("SHUTTING_DOWN", h.obs(), "the wake stops; Turning Off while its boot is awaited (E1)")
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
			h.wait_for("OFF", 120000)   -- by states and not by clock: the polls' phase moves with the settle constants
			h.sim.remote_power()
			h.wait_for("ON", 240000)
			h.sim.remote_power()
			h.wait_for("OFF", 120000)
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

		-- 4660 never opens in these (boot.k01 is far off): PJLink alone has to tell the driver the projector is up
		local PJLINK_ONLY = { boot = { up = 15000, pj = 18000, k01 = 10000000 } }

		it("WAKING | PJLink answers and 4660 never does: PJLink's answer ends WAKING, the On lands (the poll reads both)",
			function()
			h = harness({ start = "standby", sim = PJLINK_ONLY }).settled()
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.run(config.WAKE_WINDOW_MS)
			assert.same({ "OFF", "WAKING", "BOOTING", "ON" }, h.path())
			assert.equal("answer", h.states[3].why.reason)
			local on = rec_of(h, "on")
			assert.equal(1, #on)
			assert.equal("landed", on[1].result, tostring(on[1].reason))
			assert.equal(0, #h.jobs("power_off"), "nothing but reads and the input went to the projector")
			for _, j in ipairs(h.queue.log) do
				if j.op == "probe" then
					assert.is_true(j.key == "power_probe" or j.key == "power_start_probe", "only the poll's probes")
				end
			end
			invariants(h)
		end)

		it("OFF | a boot after the failed wake that only PJLink shows: found by the Off-state poll's PJLink read, the On's",
			function()
			h = harness({ start = "standby", sim = { wol_from_standby = false, boot = PJLINK_ONLY.boot } }).settled()
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.run(config.WAKE_WINDOW_MS + 1000)
			assert.equal("OFF", h.obs())
			assert.equal("no_answer", rec_of(h, "on")[1].reason)
			h.sim.boot_now()   -- the remote, or a slow wake: PJLink up 18 s later, 4660 never
			h.run(config.POLL_OFF_MS * 2 + 30000)
			assert.equal("ON", h.obs(), "found by PJLink, with 4660 closed")
			assert.is_false(h.has_event(3), "not Turned On Outside Control4: the late boot is that On's")
			assert.equal(1, #h.inputs.applies, "the input the On asked for")
			assert.equal(1, #rec_of(h, "on"), "the command already had its one record")
		end)

		it("UNREACHABLE | PJLink answers while 4660 still refuses: ON (the poll reads both)", function()
			h = harness({ start = "standby", sim = { looks = "refused" } }).settled()
			h.run(config.BOOT_WINDOW_MS)
			assert.equal("UNREACHABLE", h.obs())
			h.sim.power, h.sim.k01, h.sim.pjlink = "on", "refused", "ok"
			h.run(config.POLL_BACKOFF_MAX_MS * 3)   -- the backoff doubles; the poll alternates the two reads
			assert.equal("ON", h.obs())
			assert.same({ "ON" }, h.proxy)
		end)

		it("WAKING | Control4 OFF: Turning Off, wol stopped; the boot the packets started is put back off once ready, "
			.. "Turning Off and then Off alone (E1, #47)", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(2000)   -- the packets went out: the boot will come
			local mark = #h.states
			h.pw:request_off({ from = "proxy" })
			assert.equal("SHUTTING_DOWN", h.obs())
			assert.is_false(h.wol:running())
			assert.equal("superseded_by_off", h.last().reason)
			h.run(60000)
			assert.equal(1, #h.jobs("power_off"), "the off once the late boot was ready (EC R6, R8)")
			assert.equal("OFF", h.obs())
			local off = rec_of(h, "off")
			assert.equal(1, #off)
			assert.equal("landed", off[1].result)
			local trail = {}
			for i = mark + 1, #h.states do
				if h.states[i].new ~= h.states[i].old then trail[#trail + 1] = h.states[i].new end
			end
			assert.same({ "SHUTTING_DOWN", "OFF" }, trail, "never Starting or On in between")
			assert.same({}, h.events, "never On: no Powered On, no Powered Off")
			assert.same({ "OFF" }, h.proxy)
			for _, t in ipairs(h.timings) do
				assert.is_true(t.kind ~= "first_answer", "not timed as a boot turned on outside Control4")
			end
		end)

		it("WAKING | Control4 OFF and no boot comes: Turning Off past the wake window, the Off lands stayed_off when "
			.. "LATE_ADOPT_MS ends, Turning Off and then Off (E1)", function()
			h = harness({ start = "standby", sim = { wol_from_standby = false } }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(1000)
			local mark = #h.states
			h.pw:request_off({ from = "proxy" })
			assert.equal("SHUTTING_DOWN", h.obs(), "Turning Off while the boot is awaited (E1)")
			h.run(config.WAKE_WINDOW_MS - 2000)
			assert.equal("SHUTTING_DOWN", h.obs(), "its silence is the boot's, not the off's landing")
			assert.same({}, rec_of(h, "off"))
			h.run(4000)
			assert.equal("SHUTTING_DOWN", h.obs(), "the wake window ended with no answer: Turning Off kept for a late boot")
			h.run(config.LATE_ADOPT_MS - config.WAKE_WINDOW_MS - 4000)
			assert.same({}, rec_of(h, "off"), "open until its deadline")
			assert.equal("SHUTTING_DOWN", h.obs())
			h.run(2000)
			assert.equal("OFF", h.obs())
			local off = rec_of(h, "off")
			assert.equal(1, #off)
			assert.equal("landed", off[1].result)
			assert.equal("stayed_off", off[1].reason)
			assert.is_nil(off[1].event)
			assert.equal(0, #h.jobs("power_off"))
			local trail = {}
			for i = mark + 1, #h.states do
				if h.states[i].new ~= h.states[i].old then trail[#trail + 1] = h.states[i].new end
			end
			assert.same({ "SHUTTING_DOWN", "OFF" }, trail, "never Off before the record")
			assert.same({}, h.events)
			assert.same({ "OFF" }, h.proxy)
		end)

		it("WAKING | Control4 OFF, the boot of its Wake-on-LAN answers after WAKE_WINDOW_MS: Turning Off throughout, the "
			.. "boot put back off once ready, nothing outside (E1)", function()
			-- PJLink answers 130 s after the wake: past the window the Off cancelled
			h = harness({ start = "standby", sim = { boot = { up = 125000, pj = 130000, k01 = 131000 } } }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(2000)
			local mark = #h.states
			h.pw:request_off({ from = "proxy" })
			h.run(config.WAKE_WINDOW_MS)
			assert.equal("SHUTTING_DOWN", h.obs(), "the window ended: still Turning Off, never Off before the record")
			assert.equal(0, #h.jobs("power_off"))
			h.run(120000)
			assert.equal(1, #h.jobs("power_off"), "the off once the late boot was ready (EC R6, R8)")
			assert.equal("OFF", h.obs())
			local off = rec_of(h, "off")
			assert.equal(1, #off)
			assert.equal("landed", off[1].result, tostring(off[1].reason))
			local trail = {}
			for i = mark + 1, #h.states do
				if h.states[i].new ~= h.states[i].old then trail[#trail + 1] = h.states[i].new end
			end
			assert.same({ "SHUTTING_DOWN", "OFF" }, trail, "Turning Off and then Off alone")
			assert.same({}, h.events, "never On, never outside")
			assert.same({ "OFF" }, h.proxy)
			for _, r in ipairs(h.records) do assert.is_true(r.from ~= "outside", "an outside record") end
		end)

		-- #52 item 1 (beta 3): the edge of the window an Off awaits. Whenever the boot of the cancelled wake answers, just
		-- before the wake window ends, at its end, just after it, or near the Off's own deadline, Power State reads
		-- Turning Off from the Off to its landing and then Off: never Off and then Turning Off again.
		it("WAKING | Control4 OFF, the cancelled wake's boot answering around the window's end or near the Off's "
			.. "deadline: Turning Off and then Off, nothing else (#52.1)", function()
			local W, L = config.WAKE_WINDOW_MS, config.LATE_ADOPT_MS
			for _, up in ipairs({ W - 3000, W - 1001, W - 1000, W - 999, W, W + 1, W + 2000, L - 3000 }) do
				h = harness({ start = "standby", sim = { boot = { up = up, pj = up + 1000, k01 = up + 2000 } } }).settled()
				h.pw:request_on({ from = "proxy" })
				h.run(1000)
				local mark = #h.states
				h.pw:request_off({ from = "proxy" })
				h.run(L + config.BOOT_WINDOW_MS + 60000)
				local trail = {}
				for i = mark + 1, #h.states do
					if h.states[i].new ~= h.states[i].old then trail[#trail + 1] = h.states[i].new end
				end
				assert.same({ "SHUTTING_DOWN", "OFF" }, trail, "boot up at " .. up .. " ms")
				local off = rec_of(h, "off")
				assert.equal(1, #off, "one Off record, boot up at " .. up)
				assert.equal("landed", off[1].result, "boot up at " .. up .. ": " .. tostring(off[1].reason))
				assert.equal(1, #h.jobs("power_off"), "the boot put back off once, boot up at " .. up)
				assert.same({}, h.events, "never On, never outside, boot up at " .. up)
				for _, r in ipairs(h.records) do assert.is_true(r.from ~= "outside", "an outside record at " .. up) end
			end
		end)

		-- #52 item 2 (beta 3): every Control4 command ends a late boot's adoption (§6.1), whether the adopted On still
		-- waits for ready or its input step runs: that step is cancelled, and nothing of it starts afterwards.
		it("BOOTING | a late boot adopted after a failed wake: a Control4 OFF before ready leaves it nothing to apply "
			.. "(#52.2)", function()
			h = harness({ start = "standby", sim = { wol_from_standby = false, boot = { up = 15000, pj = 18000 } } })
				.settled()
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.run(config.WAKE_WINDOW_MS + 1000)
			h.sim.boot_now()
			h.wait_for("BOOTING", config.POLL_OFF_MS + 30000)
			h.pw:request_off({ from = "proxy" })
			h.run(120000)
			assert.equal(0, #h.inputs.applies, "the adopted On's input never starts")
			assert.equal("OFF", h.obs())
		end)

		it("ON | a late boot's adopted input step still running: a Control4 OFF cancels it (#52.2)", function()
			h = harness({ start = "standby", sim = { wol_from_standby = false } }).settled()
			h.inputs.apply_ms = 60000   -- a slow input step, still running when the Off comes
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.run(config.WAKE_WINDOW_MS + 1000)
			h.sim.boot_now()
			h.wait_for("ON", config.POLL_OFF_MS + 60000)
			h.run(config.INPUT_AFTER_READY_MS + 5000)
			assert.equal(1, #h.inputs.applies, "the adopted On's input step runs")
			h.pw:request_off({ from = "proxy" })
			assert.same({ "superseded by Off" }, h.inputs.cancels)
			assert.is_true(h.inputs.applies[1].cancelled, "the step is cancelled")
			h.run(120000)
			assert.equal(1, #h.inputs.applies, "nothing of it again")
		end)

		it("ON | a late boot's adopted input step still running: a Control4 ON cancels it, and its own input is the one "
			.. "wanted (#52.2)", function()
			h = harness({ start = "standby", sim = { wol_from_standby = false } }).settled()
			h.inputs.apply_ms = 60000
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.run(config.WAKE_WINDOW_MS + 1000)
			h.sim.boot_now()
			h.wait_for("ON", config.POLL_OFF_MS + 60000)
			h.run(config.INPUT_AFTER_READY_MS + 5000)
			assert.equal(1, #h.inputs.applies)
			local wants = #h.inputs.wants
			h.pw:request_on({ input = 1002, from = "proxy" })
			assert.same({ "superseded by On" }, h.inputs.cancels)
			assert.is_true(h.inputs.applies[1].cancelled)
			assert.equal(1002, h.inputs.wants[#h.inputs.wants], "the new On's input named again after the cancel")
			assert.is_true(#h.inputs.wants > wants)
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

		it("§12 H3: gives the picture still(): nil while the power-on's input step runs, true once it ended, false "
			.. "once a newer intent starts or the power state leaves On", function()
			h = harness({ start = "standby" }).settled()
			h.inputs.apply_ms = 5000
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.wait_for("ON", 60000)
			assert.equal(1, h.picture.calls)
			local still = h.picture.still
			assert.equal("function", type(still))
			h.run(100)   -- the picture's done (40 ms in the double), then the input step
			assert.equal(1, #h.inputs.applies)
			assert.is_nil(still(), "the input step runs: wait")
			h.run(h.inputs.apply_ms + 100)
			assert.is_true(h.inputs.applies[1].finished)
			assert.is_true(still(), "the input step ended, the power state is On, no newer intent")
			h.run(config.POLL_ON_MS)
			assert.is_true(still(), "after the On's intent ended too")
			h.pw:request_off({ from = "proxy" })
			assert.is_false(still(), "a newer intent: an Off")
			h.wait_for("OFF", 120000)
			assert.is_false(still(), "the power state is no longer On")
		end)

		it("§12 H3: still() is false once a newer On starts while the projector is on", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.wait_for("ON", 60000)
			h.run(10000)
			local still = h.picture.still
			assert.is_true(still())
			h.pw:request_on({ input = 1002, from = "proxy" })
			assert.is_false(still(), "a newer On")
		end)

		it("§12 H3: still() stays false once a newer intent has started and already ended: an Off that failed "
			.. "path_unusable, with the power state back at On", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.wait_for("ON", 60000)
			h.run(10000)
			local still = h.picture.still
			assert.is_true(still())
			h.transport.unusable.k01 = "4660 not answering"
			h.pw:request_off({ from = "proxy" })
			assert.equal("path_unusable", h.last().reason)
			assert.is_nil(h.pw.intent, "that Off has ended")
			assert.equal("ON", h.obs())
			assert.is_false(still(), "a newer intent started: the deferral is not the earlier On's any more")
		end)

		it("§12 H3: still() stays false after an On met by a projector already on, with no input asked", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.wait_for("ON", 60000)
			h.run(10000)
			local still = h.picture.still
			assert.is_true(still())
			local calls = h.picture.calls
			h.pw:request_on({ from = "proxy" })
			h.run(1000)
			assert.equal(calls, h.picture.calls, "no new power-on step")
			assert.equal("ON", h.obs())
			assert.is_false(still())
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

		it("SHUTTING_DOWN | the off failed with written = false: Turning Off kept (E1, #47), one more attempt", function()
			h = harness().settled()
			h.freshen()
			h.queue.paused = true
			local mark = #h.states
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
			local changes = {}
			for i = mark + 1, #h.states do
				if h.states[i].new ~= h.states[i].old then changes[#changes + 1] = h.states[i].new end
			end
			assert.same({ "SHUTTING_DOWN", "OFF" }, changes, "never back to On between the two (beta 1 went On)")
		end)

		it("SHUTTING_DOWN | silence confirmed while the standby is out, then nothing written: landed already off, never "
			.. "On (E1)", function()
			h = harness().settled()
			h.freshen()
			local silent = { server = "pjlink", op = "input_read", outcome = "connect_timeout", written = false,
				host = HOST }
			h.pw:note(silent)   -- the projector goes quiet (the remote, a cut)
			h.queue.paused = true
			h.sim.power = "standby"
			h.run(2000)
			local mark = #h.states
			h.pw:request_off({ from = "proxy" })
			assert.equal("SHUTTING_DOWN", h.obs(), "the answer is still fresh: the standby is out")
			h.run(config.CONFIRM_SILENCE_MS - 2000)
			h.pw:note(silent)   -- silence confirmed while the standby waits in the queue: the hold keeps it out
			assert.is_true(config.CONFIRM_SILENCE_MS - 2000 < config.OFF_MIN_HOLD_MS, "inside the hold")
			assert.equal("SHUTTING_DOWN", h.obs())
			h.queue.paused = false
			h.queue.kick()
			h.run(10000)
			assert.equal("OFF", h.obs())
			local off = rec_of(h, "off")
			assert.equal(1, #off)
			assert.equal("landed", off[1].result)
			assert.equal("already_off", off[1].reason)
			assert.equal(0, h.sim.offs)
			local changes = {}
			for i = mark + 1, #h.states do
				if h.states[i].new ~= h.states[i].old then changes[#changes + 1] = h.states[i].new end
			end
			assert.same({ "SHUTTING_DOWN", "OFF" }, changes)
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

		it("an Off with PJLink held and OFF_PJLINK_WAIT_MS 0: two reads, failed no_fresh_answer (§6.1)", function()
			h = harness({ cfg = { OFF_PJLINK_WAIT_MS = 0 } }).settled()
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

		it("#55: an Off with PJLink held waits for it, Power State On, and goes once at the first answer", function()
			h = harness().settled()
			h.run(25000)
			h.sim.pjlink = "busy"
			h.pw:request_off({ from = "proxy" })
			h.run(180000)   -- three minutes of a stalled PJLink, as on 2026-12-14
			assert.equal(0, #h.jobs("power_off"), "never the standby without a fresh answer")
			assert.same({}, rec_of(h, "off"), "no Power Off Failed while it waits")
			assert.equal("ON", h.obs(), "nothing was sent: the projector is still on")
			h.sim.pjlink = "ok"
			h.run(60000)
			assert.equal(1, #h.jobs("power_off"), "the standby, once")
			assert.equal("OFF", h.obs())
			local off = rec_of(h, "off")
			assert.equal(1, #off)
			assert.equal("landed", off[1].result)
		end)

		it("#55: past OFF_PJLINK_WAIT_MS the waiting Off fails no_fresh_answer, naming the wait", function()
			h = harness().settled()
			h.run(25000)
			h.sim.pjlink = "busy"
			h.pw:request_off({ from = "proxy" })
			h.run(config.OFF_PJLINK_WAIT_MS - 30000)
			assert.same({}, rec_of(h, "off"))
			h.run(120000)
			assert.equal(0, #h.jobs("power_off"))
			local off = rec_of(h, "off")
			assert.equal(1, #off)
			assert.equal("failed", off[1].result)
			assert.equal("no_fresh_answer", off[1].reason)
			assert.equal("pjlink_held", off[1].detail.cause)
			assert.is_true(off[1].detail.waited_ms >= config.OFF_PJLINK_WAIT_MS)
			assert.equal(6, off[1].event)
		end)

		it("#55: an On during the wait ends the waiting Off superseded, and no standby is ever sent", function()
			h = harness().settled()
			h.run(25000)
			h.sim.pjlink = "busy"
			h.pw:request_off({ from = "proxy" })
			h.run(60000)
			h.pw:request_on({ from = "proxy" })
			h.run(5000)
			h.sim.pjlink = "ok"
			h.run(60000)
			assert.equal(0, #h.jobs("power_off"), "the old Off never goes after the On")
			assert.equal("superseded", rec_of(h, "off")[1].result)
			assert.equal("ON", h.obs())
		end)

		it("#55: the projector turned off by other means during the wait lands the Off, nothing sent", function()
			h = harness().settled()
			h.run(25000)
			h.sim.pjlink = "busy"
			h.pw:request_off({ from = "proxy" })
			h.run(60000)
			h.sim.power = "standby"   -- the remote
			h.sim.pjlink = "ok"
			h.run(120000)
			assert.equal(0, #h.jobs("power_off"))
			assert.equal("OFF", h.obs())
			assert.equal("landed", rec_of(h, "off")[1].result)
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
			-- slow: 90 s to the first port and 100 s to PJLink, against the usual 15 and 18 s (measured: PJLink at
			-- 41 to 43 s), and inside the wake window of config.lua
			assert.is_true(config.WAKE_WINDOW_MS >= 110000)
			h = harness({ start = "standby", sim = { boot = { up = 90000, pj = 100000 } } }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(130000)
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
			n = #h.jobs("probe") + #h.jobs("input_read")
			local probes, reads = #h.jobs("probe"), #h.jobs("input_read")
			h.run(120000)
			assert.equal(n + 2, #h.jobs("probe") + #h.jobs("input_read"), "one read a minute")
			assert.equal(probes + 1, #h.jobs("probe"), "4660 and PJLink in turn: a probe in two minutes")
			assert.equal(reads + 1, #h.jobs("input_read"), "and one INPT ?")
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

	-- The amendments of 2026-12-03 ---------------------------------------------------------------

	-- The time (ms from T0) at which the observed state first became `state`; the jobs of one queue key.
	local function first_at(hh, state)
		for _, s in ipairs(hh.states) do
			if s.new == state and s.old ~= state then return s.at end
		end
	end
	local function jobs_key(hh, key)
		local out = {}
		for _, j in ipairs(hh.queue.log) do if j.key == key then out[#out + 1] = j end end
		return out
	end
	-- What the observed rows did, step by step: the state, the events due at it, whether it was outside.
	local function trail(hh)
		local out = {}
		for _, s in ipairs(hh.states) do
			if s.new ~= s.old then
				out[#out + 1] = s.new .. ":" .. table.concat(s.why.events or {}, ",") .. (s.why.outside and ":outside" or "")
			end
		end
		return out
	end
	-- A Control4 ON with an input against a projector in standby, the delays as given.
	local function boot_on(opts)
		opts = opts or {}
		opts.start = "standby"
		local hh = harness(opts).settled()
		hh.pw:request_on({ input = 1001, from = "proxy" })
		return hh
	end
	-- Run on until `ms` after T0 (the same clock as first_at and proxy_at).
	local function run_to(hh, ms)
		hh.run(ms - (hh.clk.t - T0))
	end
	-- An INPT ? reply as the codec parses it, fed to note by hand.
	local function pj_answer(code)
		return { server = "pjlink", op = "input_read", outcome = "replied", host = HOST, written = true,
			reply = { class = "1", cmd = "INPT", value = code } }
	end

	describe("the report hold of the proxy ON (PT1 to PT4, V38 to V40)", function()
		it("a delay of 0 is v1: the proxy ON at the first contact, nothing held, no report time", function()
			h = boot_on()
			h.wait_for("BOOTING")
			assert.same({ "OFF", "ON" }, h.proxy)
			assert.is_nil(h.pw:state().report_at)
			assert.is_true(h.pw:state().reported)
			h.run(60000)
			local on = rec_of(h, "on")
			assert.equal("landed", on[1].result)
			assert.is_nil(on[1].detail.report_s)
			assert.same({ 1 }, h.events)
		end)

		it("N seconds after the first contact, and Power State, Powered On and the rest identical to N = 0 (PTA1)", function()
			local base = boot_on()
			base.run(200000)
			assert.same({ "OFF", "ON" }, base.proxy)
			local want = trail(base)
			invariants(base)
			for _, n in ipairs({ 5, 120 }) do
				h = boot_on({ report_ms = n * 1000 })
				h.wait_for("BOOTING")
				local contact = first_at(h, "BOOTING")
				assert.same({ "OFF" }, h.proxy, "held: " .. n .. " s")
				assert.is_false(h.pw:state().reported)
				assert.equal(E0 + math.floor(contact / 1000) + n, h.pw:state().report_at, "when the proxy ON will go")
				h.run(n * 1000 + 15000)
				assert.same({ "OFF", "ON" }, h.proxy)
				assert.is_true(h.proxy_at[2] >= contact + n * 1000, "never before first contact + N")
				assert.is_true(h.proxy_at[2] <= contact + n * 1000 + 3000, "and the release does not dawdle")
				assert.is_nil(h.pw:state().report_at)
				assert.is_true(h.pw:state().reported)
				assert.same(want, trail(h), "the rows say the same at every step, N = " .. n)
				assert.same({ 1 }, h.events)
				h.run(200000)
				invariants(h)
			end
			h = nil
		end)

		it("each cause cancels the hold and the proxy ON is never sent late (TR2, PE4, PE5, PE8)", function()
			local function held(opts)
				opts = opts or {}
				opts.report_ms = 100000
				local hh = boot_on(opts)
				hh.wait_for("BOOTING")
				assert.is_truthy(hh.pw:state().report_at)
				return hh
			end
			-- confirmed silence (the remote, a cut): Control4 was never told ON; the events pair
			h = held()
			h.sim.power = "standby"
			h.run(40000)
			assert.equal("OFF", h.obs())
			assert.is_nil(h.pw:state().report_at)
			assert.same({ "OFF" }, h.proxy, "v1's dedupe: an OFF only when the last thing told was not OFF")
			assert.equal("turned_off_again", h.last().reason)
			h.run(200000)
			assert.same({ "OFF" }, h.proxy)
			invariants(h)
			-- a Control4 OFF at receipt, not at ready (PE5)
			h = held()
			local n = #h.states
			h.pw:request_off({ from = "proxy" })
			assert.is_nil(h.pw:state().report_at)
			assert.equal("report_cancelled", h.states[n + 1].why.reason)
			assert.same({}, h.states[n + 1].why.events)
			assert.equal("SHUTTING_DOWN", h.obs(), "Turning Off at receipt (E1); the off waits for ready, as v1")
			assert.equal(0, #h.jobs("power_off"))
			h.run(200000)
			assert.equal("OFF", h.obs())
			assert.same({ "OFF" }, h.proxy, "never ON, the OFF deduped on told")
			assert.equal("landed", rec_of(h, "off")[1].result)
			invariants(h)
			-- a stop
			h = held()
			h.pw:stop()
			assert.is_nil(h.pw:state().report_at)
			h.run(300000)
			assert.same({ "OFF" }, h.proxy)
			-- UNREACHABLE: refused beyond the boot window
			h = held({ cfg = { BOOT_WINDOW_MS = 60000 } })
			h.sim.mode = function() return "refused" end
			h.run(80000)
			assert.equal("UNREACHABLE", h.obs())
			assert.is_nil(h.pw:state().report_at)
			h.run(200000)
			assert.same({ "OFF" }, h.proxy)
			invariants(h)
			-- an address cleared: UNKNOWN
			h = held()
			h.address = nil
			h.pw:hint("address")
			assert.equal("UNKNOWN", h.obs())
			assert.is_nil(h.pw:state().report_at)
			h.run(200000)
			assert.same({ "OFF" }, h.proxy)
			-- a dealer's edit to another address: the projector found there gets no hold (PE8, PT3)
			h = held()
			h.address = "10.0.2.161"
			h.pw:hint("address")
			assert.is_nil(h.pw:state().report_at)
			h.run(3000)
			assert.same({ "OFF", "ON" }, h.proxy, "found: the proxy ON at once, no hold")
			assert.is_nil(h.pw:state().report_at)
			h.run(60000)
			assert.equal("ON", h.obs())
			assert.same({ "OFF", "ON" }, h.proxy)
			h = nil
		end)

		it("a hold that is cancelled drops nothing it should keep: Powered Off pairs with Powered On (TR2)", function()
			-- ready came, then the silence: Powered On fired, so Powered Off follows
			h = boot_on({ report_ms = 100000 })
			h.wait_for("ON")
			h.run(2000)
			assert.is_truthy(h.pw:state().report_at)
			assert.same({ 1 }, h.events)
			h.sim.power = "standby"
			h.run(config.POLL_ON_MS + 15000)
			assert.equal("OFF", h.obs())
			assert.same({ 1, 2, 4, 5 }, h.events, "Powered On and Off, outside, and the On still running failed (PE4)")
			assert.equal("turned_off_again", h.last().reason)
			assert.same({ "OFF" }, h.proxy)
			invariants(h)
			-- silence before ready: Powered On never fired, so Powered Off never does
			h = boot_on({ report_ms = 100000 })
			h.wait_for("BOOTING")
			h.sim.power = "standby"
			h.run(30000)
			assert.equal("OFF", h.obs())
			assert.same({ 5 }, h.events, "only Power On Failed: no Powered On fired, so no Powered Off does")
		end)

		it("a second ON and a SET_INPUT during the hold fold into the running On; the hold is unchanged (PE6)", function()
			h = boot_on({ report_ms = 60000 })
			h.wait_for("BOOTING")
			local due = h.pw:state().report_at
			h.run(3000)
			h.pw:request_on({ input = 1002, from = "proxy" })
			h.pw:request_on({ from = "proxy" })
			assert.equal(due, h.pw:state().report_at)
			h.run(120000)
			assert.equal(1, #rec_of(h, "on"))
			assert.equal("HDMI 3", rec_of(h, "on")[1].what)
			assert.same({ "OFF", "ON" }, h.proxy)
		end)

		it("a refresh during the hold changes no row and sends no proxy message (TR6, PTA1)", function()
			h = boot_on({ report_ms = 60000 })
			h.wait_for("ON")
			local n = #h.proxy
			h.pw:request_off({ from = "proxy" })   -- cancels the hold: the only call that follows is its own
			h.pw:request_off({ from = "proxy" })   -- a folded Off: refresh("off")
			assert.equal(n, #h.proxy)
			h.run(60000)
			invariants(h)
		end)

		it("a Control4 OFF during the hold: the off at ready, the proxy never told ON, the events pair (none: never On, E1)",
			function()
			h = boot_on({ report_ms = 60000 })
			h.wait_for("BOOTING")
			h.pw:request_off({ from = "proxy" })
			h.run(120000)
			assert.equal("OFF", h.obs())
			assert.same({ "OFF" }, h.proxy)
			assert.same({ "OFF", "WAKING", "BOOTING", "SHUTTING_DOWN", "OFF" }, h.path(), "Turning Off from the Off")
			assert.same({}, h.events, "never On: no Powered On, so no Powered Off")
			assert.equal("superseded", rec_of(h, "on")[1].result)
			assert.equal("landed", rec_of(h, "off")[1].result)
		end)

		it("a boot whose hold a Control4 OFF cancelled never tells ON; once it is off the next On holds and tells (TR2)",
			function()
				h = boot_on({ report_ms = 60000 })
				h.wait_for("BOOTING")
				h.pw:request_off({ from = "proxy" })
				h.run(200000)
				assert.equal("OFF", h.obs())
				assert.same({ "OFF" }, h.proxy, "the first boot never told ON, not at ready and not later")
				-- the block ended with that boot: the second boot is a new one, held and then told
				h.pw:request_on({ input = 1001, from = "proxy" })
				h.wait_for("BOOTING", 120000)
				assert.is_truthy(h.pw:state().report_at, "this boot holds")
				h.run(150000)
				assert.same({ "OFF", "ON" }, h.proxy)
				assert.equal(60, rec_of(h, "on")[2].detail.report_s)
			end)

		it("the block ends with the boot: after the silence an outside boot is told ON at once, as v1 does (TR2)", function()
			h = boot_on({ report_ms = 60000 })
			h.wait_for("BOOTING")
			h.pw:request_off({ from = "proxy" })
			h.run(200000)
			assert.equal("OFF", h.obs())
			assert.same({ "OFF" }, h.proxy)
			h.sim.remote_power()
			h.run(config.POLL_OFF_MS + 40000)
			assert.equal("ON", h.obs())
			assert.is_true(h.pw:state().outside)
			assert.same({ "OFF", "ON" }, h.proxy, "a new boot: nothing of the old one's cancelled hold is left")
			assert.is_nil(h.pw:state().report_at)
		end)

		it("a new On in the same boot lifts the block: told ON at ready, not after the delay (the last command wins)",
			function()
				h = boot_on({ report_ms = 60000 })
				h.wait_for("BOOTING")
				local contact = first_at(h, "BOOTING")
				h.pw:request_off({ from = "proxy" })
				h.run(config.BOOT_SETTLE_MS / 2)   -- not ready yet: the off waits for it
				assert.equal("SHUTTING_DOWN", h.obs(), "Turning Off from the Off (E1)")
				assert.equal(0, #h.jobs("power_off"))
				h.pw:request_on({ from = "proxy" })
				h.run(60000)
				assert.equal("ON", h.obs())
				assert.same({ "OFF", "ON" }, h.proxy)
				assert.is_true(h.proxy_at[2] < contact + 60000, "at ready, as v1 does")
				assert.is_nil(h.pw:state().report_at)
				assert.equal("landed", rec_of(h, "on")[2].result)
			end)

		it("an Off the projector ignores comes back to ON and Control4 is still not told ON: SHUTTING_DOWN does not end the "
			.. "boot (TR2)", function()
			h = boot_on({ report_ms = 60000, sim = { ignore_off = true } })
			h.wait_for("BOOTING")
			h.pw:request_off({ from = "proxy" })
			h.run(200000)
			local path = table.concat(h.path(), ",")
			assert.is_truthy(path:find("SHUTTING_DOWN,ON", 1, true), "the off was tried and the state came back: " .. path)
			assert.equal("ON", h.obs())
			local off = rec_of(h, "off")[1]
			assert.equal("failed", off.result)
			assert.equal("still_answering", off.reason)
			assert.same({ "OFF" }, h.proxy, "Control4's last command is OFF and its hold was cancelled: never told ON late")
			assert.same({ 1, 6 }, h.events, "Powered On at ready, Power Off Failed")
			-- a new On is a new command: told at once, as v1 does
			h.pw:request_on({ from = "proxy" })
			h.run(1000)
			h.sim.ignore_off = nil
			h.pw:request_off({ from = "proxy" })
			h.run(120000)
			assert.equal("OFF", h.obs())
		end)

		it("an outside boot told ON, then not answering, then a Control4 On with a delay: no hold arms (PE12)",
			function()
				h = harness({ start = "standby", report_ms = 60000, cfg = { BOOT_WINDOW_MS = 60000 } }).settled()
				h.sim.remote_power()
				h.wait_for("BOOTING", config.POLL_OFF_MS + 40000)
				assert.same({ "OFF", "ON" }, h.proxy)
				local mode = h.sim.mode
				h.sim.mode = function() return "refused" end
				h.run(80000)
				assert.equal("UNREACHABLE", h.obs())
				assert.same({ "OFF", "ON" }, h.proxy, "UNREACHABLE sends no OFF, so told stays ON")
				h.sim.mode = mode
				h.pw:request_on({ input = 1001, from = "proxy" })
				h.run(5000)
				assert.is_nil(h.pw:state().report_at, "a hold arms only when it would tell")
				h.run(200000)
				assert.same({ "OFF", "ON" }, h.proxy, "and nothing is told twice")
				assert.equal("landed", rec_of(h, "on")[1].result)
				assert.is_nil(rec_of(h, "on")[1].detail.report_s)
			end)

		it("report_at is the first contact plus the delay, rounded up to a whole second", function()
			h = boot_on({ report_ms = 12500 })
			h.wait_for("BOOTING")
			local contact = first_at(h, "BOOTING")
			assert.equal(E0 + math.floor(contact / 1000) + 13, h.pw:state().report_at)
		end)

		it("while the release waits for a contact Status never names a time that has passed (PT2)", function()
			h = boot_on({ report_ms = 20000 })
			h.wait_for("ON")
			h.sim.pjlink = "busy"   -- another client holds the thread: no reply line, no ON
			local contact = first_at(h, "BOOTING")
			run_to(h, contact + 19000)
			local due = h.pw:state().report_at
			local function ahead() return h.pw:state().report_at - h.clk.epoch() end
			run_to(h, contact + 20000 + 500)   -- the timer ended and its read is under way
			assert.is_true(ahead() >= 1, "the next try is named ahead of now, not only clamped to it")
			run_to(h, contact + 20000 + config.GREETING_MS + 500)   -- that read ended with no reply line: the retry waits
			assert.is_true(ahead() >= 1, "and so is the retry's")
			assert.same({ "OFF" }, h.proxy)
			for _ = 1, 400 do   -- 40 s: the release keeps looking
				h.run(100)
				local at = h.pw:state().report_at
				assert.is_truthy(at, "the hold waits, it is not cancelled")
				assert.is_true(at >= h.clk.epoch(), "never a time that has already passed")
			end
			assert.same({ "OFF" }, h.proxy)
			assert.is_true(h.pw:state().report_at > due, "moved on from the first due time")
			h.sim.pjlink = "ok"
			h.run(8000)
			assert.same({ "OFF", "ON" }, h.proxy)
			assert.is_nil(h.pw:state().report_at)
		end)
	end)

	describe("the release: a contact no older than FRESH_READ_MS (PT4, §4.5, PTA2)", function()
		it("with a PJLink reply that recent the proxy ON goes at once, with no read of its own", function()
			-- PJLink first and 4660 much later, as measured: the first contact is PJLink's own answer
			h = boot_on({ report_ms = 5000, sim = { boot = { up = 15000, pj = 18000, k01 = 40000 } } })
			h.wait_for("BOOTING")
			h.run(60000)
			assert.same({ "OFF", "ON" }, h.proxy)
			assert.equal(0, #jobs_key(h, "power_hold_read"), "BOOTING polls every 2 s: always a recent answer")
			assert.equal(0, #jobs_key(h, "power_hold_probe"))
			assert.same({ true }, h.releases)
		end)

		it("when the last answer is stale one INPT ? goes first, at seq priority, and the ON follows its answer", function()
			h = boot_on({ report_ms = 60000 })
			h.wait_for("BOOTING")
			local contact = first_at(h, "BOOTING")
			h.run(70000)
			assert.same({ "OFF", "ON" }, h.proxy)
			local reads = jobs_key(h, "power_hold_read")
			assert.equal(1, #reads, "ON polls every 30 s: the answer was older than 3 s")
			assert.equal("seq", reads[1].prio)
			assert.equal("%1INPT ?\r", reads[1].pjlink)
			assert.is_false(reads[1].changes_state)
			assert.is_true(h.proxy_at[2] >= contact + 60000)
			assert.is_true(h.proxy_at[2] - (contact + 60000) < 1000, "right after the refresh answered")
			assert.same({ true }, h.releases)
		end)

		it("with PJLink held, off or asking a password the refresh is a new 4660 connection, never the kept probe", function()
			h = boot_on({ report_ms = 60000 })
			h.wait_for("ON")
			h.transport.unusable.pjlink = "pjlink_held"
			h.run(70000)
			assert.same({ "OFF", "ON" }, h.proxy)
			assert.equal(0, #jobs_key(h, "power_hold_read"))
			local probes = jobs_key(h, "power_hold_probe")
			assert.equal(1, #probes)
			assert.equal("seq", probes[1].prio)
			assert.is_truthy(probes[1].k01)
			local closed = false
			for _, why in ipairs(h.transport.closes) do
				if why == "a new connection for the release" then closed = true end
			end
			assert.is_true(closed, "the kept link is closed first so the probe has to connect")
			assert.same({ true }, h.releases)
			invariants(h)
		end)

		it("PJLink refusing the release's read: the next try is a new 4660 connection whatever the poll does", function()
			h = boot_on({ report_ms = 60000 })
			h.wait_for("ON")
			h.sim.pjlink = "refused"
			h.run(70000)
			assert.same({ "OFF", "ON" }, h.proxy)
			assert.is_true(#jobs_key(h, "power_hold_probe") >= 1)
			assert.same({ true }, h.releases)
			assert.is_true(#h.transport.closes >= 1)
			invariants(h)
		end)

		it("contact_fresh: a PJLink reply and a new 4660 connection count; the kept link's probe never does", function()
			h = harness().settled()
			h.freshen()
			assert.is_true(h.pw:contact_fresh(), "a PJLink reply a moment ago")
			h.run(config.FRESH_READ_MS + 100)
			assert.is_false(h.pw:contact_fresh(), "older than FRESH_READ_MS")
			h.pw:note({ server = "k01", op = "probe", outcome = "connected", kept = true, host = HOST })
			assert.is_false(h.pw:contact_fresh(), "a probe on an open kept link proves nothing")
			h.pw:note({ server = "k01", op = "probe", outcome = "connected", host = HOST })
			assert.is_true(h.pw:contact_fresh(), "a connection that was opened")
			h.run(config.FRESH_READ_MS + 100)
			assert.is_false(h.pw:contact_fresh())
		end)

		it("a slow or busy read releases nothing until the projector answers; confirmed silence cancels instead", function()
			h = boot_on({ report_ms = 60000 })
			h.wait_for("ON")
			h.sim.pjlink = "busy"   -- another client holds the thread
			h.run(80000)
			assert.same({ "OFF" }, h.proxy, "no reply line, no ON")
			assert.is_truthy(h.pw:state().report_at, "still waiting for a reply line, not cancelled")
			assert.equal("ON", h.obs())
			h.sim.pjlink = "ok"
			h.run(8000)
			assert.same({ "OFF", "ON" }, h.proxy, "the release tries again each transition poll, it does not wait 30 s")
			invariants(h)
			h = boot_on({ report_ms = 60000 })
			h.wait_for("ON")
			h.sim.pjlink = "busy"
			h.run(61000)
			h.sim.power = "standby"
			h.run(120000)
			assert.equal("OFF", h.obs())
			assert.same({ "OFF" }, h.proxy, "a hold that never found a fresh contact is cancelled, never sent late")
			h = nil
		end)

		it("a 4660-only boot (PJLink never answers): the new connection tells it", function()
			h = boot_on({ report_ms = 30000, sim = { boot = { up = 5000, pj = 10 ^ 9 } } })
			h.wait_for("BOOTING")
			local contact = first_at(h, "BOOTING")
			h.run(40000)
			assert.same({ "OFF", "ON" }, h.proxy)
			assert.is_true(h.proxy_at[2] >= contact + 30000)
			assert.equal(1, #jobs_key(h, "power_hold_probe"))
			assert.same({ true }, h.releases)
			h = nil
		end)

		it("a contact after the timer ended releases at once; the release does not wait for its own retry", function()
			h = boot_on({ report_ms = 60000, cfg = { POLL_ON_MS = 10 ^ 8 } })   -- no poll after ready: only what this feeds
			h.wait_for("ON")
			local contact = first_at(h, "BOOTING")
			h.sim.pjlink = "busy"
			run_to(h, contact + 60000 + config.GREETING_MS + 500)   -- the busy read has ended, the retry is 2 s away
			assert.same({ "OFF" }, h.proxy, "the timer ended and the projector's PJLink is held: nothing to tell it by")
			assert.is_truthy(h.pw:state().report_at)
			h.pw:note(pj_answer("32"))   -- a reply line from anywhere: a datagram's read, a user's command
			assert.same({ "OFF", "ON" }, h.proxy, "no wait for the next try of the release")
			assert.same({ true }, h.releases)
		end)

		it("a release already reading asks for no second read (a second contact meanwhile)", function()
			h = boot_on({ report_ms = 60000, cfg = { POLL_ON_MS = 10 ^ 8 } })
			h.wait_for("ON")
			local contact = first_at(h, "BOOTING")
			run_to(h, contact + 59000)
			h.queue.paused = true   -- the read waits in the queue
			run_to(h, contact + 60500)
			assert.equal(1, #jobs_key(h, "power_hold_read"), "the timer ended: one read, queued")
			h.pw:hold_release()
			h.pw:hold_release()
			assert.equal(1, #jobs_key(h, "power_hold_read"), "still the one: the answer to it releases")
			h.queue.paused = false
			h.queue.kick()
			h.run(1000)
			assert.same({ "OFF", "ON" }, h.proxy)
		end)

		it("PJLink refusing the poll sends the release to a new 4660 connection with no INPT ? of its own", function()
			h = boot_on({ report_ms = 60000, cfg = { POLL_ON_MS = 10 ^ 8 } })
			h.wait_for("ON")
			local contact = first_at(h, "BOOTING")
			run_to(h, contact + 30000)
			h.pw:note({ server = "pjlink", op = "input_read", outcome = "refused", host = HOST })   -- the poll was refused
			h.run(40000)
			assert.same({ "OFF", "ON" }, h.proxy)
			assert.equal(0, #jobs_key(h, "power_hold_read"), "PJLink says it is off: it is not asked again")
			assert.equal(1, #jobs_key(h, "power_hold_probe"))
			assert.same({ true }, h.releases)
		end)

		it("the kept 4660 link is closed for the release only when the queue is quiet, and the release goes on after a few "
			.. "looks whatever the queue does", function()
			h = boot_on({ report_ms = 60000, cfg = { POLL_ON_MS = 10 ^ 8 } })
			h.wait_for("ON")
			h.transport.unusable.pjlink = "pjlink_held"
			local contact = first_at(h, "BOOTING")
			local function closed()
				local n = 0
				for _, why in ipairs(h.transport.closes) do
					if why == "a new connection for the release" then n = n + 1 end
				end
				return n
			end
			h.queue.busy = true   -- a key or an input frame is in flight on the kept link
			run_to(h, contact + 62000)
			assert.equal(0, closed(), "a frame in flight on that link would lose its reply, and keys are never retried")
			assert.equal(0, #jobs_key(h, "power_hold_probe"))
			assert.same({ "OFF" }, h.proxy)
			assert.is_truthy(h.pw:state().report_at)
			h.queue.busy = false
			h.run(500)
			assert.equal(1, closed())
			assert.equal(1, #jobs_key(h, "power_hold_probe"))
			h.run(2000)
			assert.same({ "OFF", "ON" }, h.proxy)
			-- a queue that is never quiet does not hold the notification back for good
			h = boot_on({ report_ms = 60000, cfg = { POLL_ON_MS = 10 ^ 8 } })
			h.wait_for("ON")
			h.transport.unusable.pjlink = "pjlink_held"
			contact = first_at(h, "BOOTING")
			h.queue.busy = true
			run_to(h, contact + 60000 + 12000)
			assert.equal(1, closed(), "after QUIET_TRIES looks")
			h.run(2000)
			assert.same({ "OFF", "ON" }, h.proxy)
		end)
	end)

	describe("what gets no hold (PT3, PE11, PE25, PE26)", function()
		it("a projector found on at a start: the proxy ON at once", function()
			h = harness({ report_ms = 60000 })
			h.pw:start("DIT_ADDING")
			h.run(3000)
			assert.same({ "ON" }, h.proxy)
			assert.is_nil(h.pw:state().report_at)
		end)

		it("a boot turned on outside Control4: the proxy ON at once, with no input and no delay", function()
			h = harness({ start = "standby", report_ms = 60000 }).settled()
			h.sim.remote_power()
			h.run(config.POLL_OFF_MS + 20000)
			assert.same({ "OFF", "ON" }, h.proxy)
			assert.is_nil(h.pw:state().report_at)
			assert.is_true(h.pw:state().outside)
			assert.equal(0, #h.inputs.applies)
		end)

		it("a late boot after a failed wake: the proxy ON at once, the asked input still applied (PE25)", function()
			h = harness({ start = "standby", report_ms = 60000, input_ms = 7000, sim = { wol_from_standby = false } }).settled()
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.run(config.WAKE_WINDOW_MS + 1000)
			h.sim.boot_now()
			h.run(config.POLL_OFF_MS + 30000)
			assert.equal("ON", h.obs())
			assert.same({ "OFF", "ON" }, h.proxy)
			assert.is_nil(h.pw:state().report_at)
			assert.equal(1, #h.inputs.applies, "the input of the adopted On")
			assert.equal(7000, h.inputs.applies[1].opts.input_ms, "with the delay its intent held, not a newer reading")
			assert.equal(1, #rec_of(h, "on"), "no second record")
		end)

		it("an On during a boot already told ON (outside) folds and applies its input, no hold (PE26)", function()
			h = harness({ start = "standby", report_ms = 60000 }).settled()
			h.sim.remote_power()
			h.wait_for("BOOTING", config.POLL_OFF_MS + 40000)
			assert.same({ "OFF", "ON" }, h.proxy)
			h.pw:request_on({ input = 1000, from = "proxy" })
			assert.is_nil(h.pw:state().report_at)
			h.run(60000)
			assert.equal("landed", rec_of(h, "on")[1].result)
			assert.same({ "OFF", "ON" }, h.proxy)
			assert.equal(1, #h.inputs.applies)
		end)

		it("a network blip with the proxy already told ON arms no hold (PE12)", function()
			h = boot_on({ report_ms = 5000 })
			h.run(120000)
			assert.same({ "OFF", "ON" }, h.proxy)
			h.sim.drop = 1
			h.run(config.POLL_ON_MS + 60000)
			assert.is_nil(h.pw:state().report_at)
			assert.same({ "OFF", "ON" }, h.proxy)
		end)
	end)

	describe("the ON record while a hold is pending (§5.2, §10.4)", function()
		it("landed waits for the release and names the delay; the proxy ON goes before the record", function()
			h = boot_on({ report_ms = 60000 })
			h.run(50000)
			assert.equal("ON", h.obs())
			assert.equal(1, #h.inputs.applies)
			assert.same({}, rec_of(h, "on"), "ready and the input landed, but Control4 has not been told yet")
			h.run(60000)
			local on = rec_of(h, "on")
			assert.equal(1, #on)
			assert.equal("landed", on[1].result)
			assert.equal("ready", on[1].reason)
			assert.equal(60, on[1].detail.report_s)
			assert.is_true(on[1].ms >= 60000)
			local at_proxy, at_record
			for i, o in ipairs(h.order) do
				if o == "proxy ON" then at_proxy = at_proxy or i end
				if o == "record on landed" then at_record = i end
			end
			assert.is_true(at_proxy < at_record, "told first, then recorded")
		end)

		it("another input asked after the landing, while the release waits, is applied: the On's own step again", function()
			h = boot_on({ report_ms = 100000 })
			h.run(50000)
			assert.same({}, rec_of(h, "on"))
			assert.equal(1, #h.inputs.applies)
			h.pw:request_on({ input = 1002, from = "proxy" })
			h.run(5000)
			assert.equal(2, #h.inputs.applies, "the new input is switched, not only recorded")
			assert.same({}, rec_of(h, "on"), "still waiting for the release")
			h.run(120000)
			local on = rec_of(h, "on")
			assert.equal(1, #on)
			assert.equal("HDMI 3", on[1].what)
			assert.equal("landed", on[1].result)
		end)

		it("accepted and failed end at once, the hold still running", function()
			for _, result in ipairs({ "accepted", "failed" }) do
				h = boot_on({ report_ms = 100000 })
				h.inputs.result = result
				h.run(50000)
				local on = rec_of(h, "on")
				assert.equal(1, #on, result .. " ends at once")
				assert.equal(result, on[1].result)
				assert.is_truthy(h.pw:state().report_at, "the hold belongs to the boot, not to the intent")
				assert.same({ "OFF" }, h.proxy)
				h.run(100000)
				assert.same({ "OFF", "ON" }, h.proxy, "and it still tells ON for the boot")
				assert.equal(1, #rec_of(h, "on"))
				invariants(h)
			end
			h = nil
		end)

		it("a revert ends it failed input_reverted at once, with what was seen, and nothing is sent again (V43)", function()
			h = boot_on({ report_ms = 100000 })
			h.inputs.result = "failed"
			h.inputs.detail = { reason = "input_reverted", reverted = "android", seen = "android", sets = 1,
				landed_at = h.clk.now() + 30000, landed_ms = 1500 }
			h.run(50000)
			local on = rec_of(h, "on")
			assert.equal(1, #on)
			assert.equal("failed", on[1].result)
			assert.equal("input_reverted", on[1].reason)
			assert.equal(5, on[1].event)
			assert.equal("android", on[1].detail.reverted)
			assert.equal("HDMI 2", on[1].detail.input)
			assert.equal(1, #h.inputs.applies, "no second apply")
			assert.is_true(power.REASONS.input_reverted)
			assert.is_truthy(h.pw:state().report_at, "the boot's hold is not the intent's")
			-- the row says the input came, then went
			local last = h.timings[#h.timings]
			assert.equal("android", last.info.reverted)
			assert.equal("HDMI 2", last.info.input)
		end)

		it("an address edit while landed waits ends it landed, naming the cancelled hold; no release can come", function()
			h = boot_on({ report_ms = 100000 })
			h.run(50000)
			assert.same({}, rec_of(h, "on"))
			h.address = "10.0.2.161"
			h.pw:hint("address")
			local on = rec_of(h, "on")
			assert.equal(1, #on)
			assert.equal("landed", on[1].result)
			assert.equal("cancelled", on[1].detail.hold)
			assert.is_nil(h.pw:state().report_at)
		end)

		it("an address cleared while landed waits ends it landed too, not as the failure it is to a running On", function()
			h = boot_on({ report_ms = 100000 })
			h.run(50000)
			assert.same({}, rec_of(h, "on"))
			h.address = nil
			h.pw:hint("address")
			assert.equal("UNKNOWN", h.obs())
			local on = rec_of(h, "on")
			assert.equal(1, #on)
			assert.equal("landed", on[1].result)
			assert.equal("ready", on[1].reason)
			assert.equal("cancelled", on[1].detail.hold)
			assert.is_nil(on[1].event, "no Power On Failed for an On that landed")
			assert.is_false(h.has_event(5))
			assert.is_nil(h.pw:state().report_at)
			assert.is_nil(h.pw:state().intent)
		end)

		it("a release that comes during a later On's input step does not name its delay there", function()
			h = boot_on({ report_ms = 30000 })
			h.inputs.result = "failed"
			h.wait_for("ON")
			h.run(4000)
			assert.equal(1, #rec_of(h, "on"), "the first On failed at once")
			assert.is_truthy(h.pw:state().report_at, "the boot's hold goes on")
			h.inputs.result, h.inputs.apply_ms = "landed", 60000
			h.pw:request_on({ input = 1002, from = "proxy" })   -- a second On: its step outlasts the release
			h.run(70000)
			assert.same({ "OFF", "ON" }, h.proxy)
			local on = rec_of(h, "on")
			assert.equal(2, #on)
			assert.equal("landed", on[2].result)
			assert.is_nil(on[2].detail.report_s, "it did not wait for the release: that On's delay was not its own")
		end)

		it("a release that comes before the input lands still names the delay in the landed record (PE10)", function()
			h = boot_on({ report_ms = 1000 })
			h.run(50000)
			local on = rec_of(h, "on")
			assert.equal(1, #on)
			assert.equal("landed", on[1].result)
			assert.equal(1, on[1].detail.report_s, "told one second after the first contact, before the input landed")
			assert.is_true(h.proxy_at[2] < first_at(h, "ON"), "the proxy ON went before ready")
			-- a delay of 0 names none
			h = boot_on({ report_ms = 0 })
			h.run(50000)
			assert.is_nil(rec_of(h, "on")[1].detail.report_s)
		end)
	end)

	describe("the delays are read once, at receipt (PE1, PE2, PE7)", function()
		it("the intent's deadline sums the windows and the two delays read then; a later change moves nothing", function()
			h = harness({ start = "standby", report_ms = 10000, input_ms = 4000 }).settled()
			h.pw:request_on({ input = 1001, from = "proxy" })
			local c = config
			local span = c.WAKE_WINDOW_MS + c.BOOT_WINDOW_MS + 10000 + c.INPUT_AFTER_READY_MS + 4000 + c.INPUT_WINDOW_ON_MS
				+ c.INPUT_HOLD_MS
			local it = h.pw:state().intent
			assert.equal(span, it.deadline - it.started)
			h.delays.report, h.delays.input = 0, 0   -- the dealer edits the properties mid-boot
			assert.equal(span, h.pw:state().intent.deadline - h.pw:state().intent.started)
			assert.equal(math.ceil(span / 1000), h.store.data["awol.intent"].deadline - h.store.data["awol.intent"].received)
			assert.is_true(span / 1000 < 3600, "under store.MAX_INTENT_S")
			h.wait_for("BOOTING")
			assert.is_truthy(h.pw:state().report_at, "the running On keeps the delay it read")
			h.run(30000)
			h.pw:request_on({ from = "proxy" })   -- a new On after the intent ended reads 0 now
			assert.is_nil(h.pw:state().report_at)
		end)

		it("an On with no delay closure, or one that answers nothing usable, reads 0", function()
			for _, bad in ipairs({ "x", -5, 0 / 0 }) do
				h = harness({ start = "standby" }).settled()
				h.delays.report, h.delays.input = bad, bad
				h.pw:request_on({ from = "proxy" })
				local it = h.pw:state().intent
				assert.equal(config.WAKE_WINDOW_MS + config.BOOT_WINDOW_MS + config.INPUT_AFTER_READY_MS
					+ config.INPUT_WINDOW_ON_MS + config.INPUT_HOLD_MS, it.deadline - it.started)
				invariants(h)
			end
			h = harness({ start = "standby" })
			h.pw.ctx.delays = nil
			h.pw:start("DIT_ADDING")
			h.run(15000)
			h.pw:request_on({ from = "proxy" })
			assert.is_truthy(h.pw:state().intent)
			h = nil
		end)

		it("an On resumed after an update reads the delays when it is resumed (V20, PE7)", function()
			local intent = { kind = "on", input = 1001, received = E0 - 10, deadline = E0 + 400 }
			h = harness({ start = "standby", report_ms = 7000, input_ms = 3000, store = { ["awol.intent"] = intent } })
			h.pw:start("DIT_UPDATING")
			h.wait_for("BOOTING", 60000)
			assert.is_truthy(h.pw:state().report_at, "the resumed On holds the proxy ON for the delay read at the resume")
			h.run(60000)
			assert.equal(3000, h.inputs.applies[1].opts.input_ms)
			assert.same({ "ON" }, { h.proxy[#h.proxy] })
			assert.equal("ready", h.last().reason)
		end)
	end)

	describe("takes_input (PT12, PTA7)", function()
		it("false while an On's input step has not finished, true after and with no On", function()
			h = harness().settled()
			assert.is_true(h.pw:takes_input(), "on, no intent")
			h = boot_on({ report_ms = 60000 })
			assert.is_false(h.pw:takes_input(), "not on yet")
			h.wait_for("ON")
			h.run(500)
			assert.equal(1, #h.inputs.applies, "the step is running")
			assert.is_false(h.pw:takes_input(), "its input step has not finished: a SET_INPUT folds in")
			h.run(5000)
			assert.same({}, rec_of(h, "on"), "landed, and waiting for the release")
			assert.is_true(h.pw:takes_input(), "finished: a SET_INPUT is a lone one now")
			assert.is_true(h.pw:ready(), "ready() is unchanged")
			h.pw:request_off({ from = "proxy" })
			assert.is_true(h.pw:takes_input() or h.obs() ~= "ON")
		end)
	end)

	describe("readiness and the stage recorder (PT5, §4.20, PTA3, PTA5)", function()
		local function answer(code)   -- an INPT ? reply, as the codec parses it
			local err = code:find("^ERR") and code or nil
			return { server = "pjlink", op = "input_read", outcome = "replied", host = HOST, written = true,
				reply = { class = "1", cmd = "INPT", value = code, err = err } }
		end

		it("with the defaults ready is v1's: five seconds after the first contact, once PJLink has answered", function()
			h = boot_on()
			h.wait_for("BOOTING")
			local contact = first_at(h, "BOOTING")
			h.wait_for("ON")
			local ready = first_at(h, "ON")
			assert.is_true(ready - contact >= config.BOOT_SETTLE_MS)
			assert.is_true(ready - contact < config.BOOT_SETTLE_MS + 8000)
			assert.equal("ready", h.states[#h.states].why.reason)
			-- PTA5: nothing before something answered but probes, and about one INPT ? per transition poll
			local reads, prev_op = 0, nil
			for _, j in ipairs(h.queue.log) do
				if j.op == "input_read" and j.at - T0 >= contact and j.at - T0 <= ready then reads = reads + 1 end
				if j.at - T0 < contact and j.at - T0 > 15000 then
					assert.is_true(j.op == "probe" or j.op == "input_read", "WAKING reads: the probe and INPT ? only")
					if prev_op then assert.not_equal(prev_op, j.op, "the probe and INPT ? in turn") end
					prev_op = j.op
				end
			end
			assert.is_true(reads <= (ready - contact) / config.POLL_TRANSITION_MS + 1)
		end)

		it("a projector found answering is ready at once, with no settle and no timeline", function()
			h = harness()
			h.pw:start("DIT_ADDING")
			h.run(3000)
			assert.equal("found", h.states[#h.states].why.reason)
			assert.equal(0, #h.timings)
			assert.is_nil(h.pw:state().stage_kind)
			assert.same({}, h.pw:state().stages)
		end)

		it("with TVAPP_EVIDENCE on, two answers 31 to 34 end BOOTING before a long settle, after a PJLink answer", function()
			h = boot_on({ cfg = { TVAPP_EVIDENCE = true, BOOT_SETTLE_MS = 30000 }, sim = { boot = { up = 5000, pj = 8000 } } })
			h.wait_for("BOOTING")
			local contact = first_at(h, "BOOTING")
			h.wait_for("ON")
			local ready = first_at(h, "ON")
			assert.equal("ready_evidence", h.states[#h.states].why.reason)
			assert.is_true(ready - contact < 30000, "well before the settle")
			assert.is_true(ready - contact >= 2000, "not before the PJLink answer and a second read")
			-- without evidence the same boot waits out the settle
			h = boot_on({ cfg = { BOOT_SETTLE_MS = 30000 }, sim = { boot = { up = 5000, pj = 8000 } } })
			h.wait_for("BOOTING")
			contact = first_at(h, "BOOTING")
			h.wait_for("ON")
			assert.is_true(first_at(h, "ON") - contact >= 30000)
			assert.equal("ready", h.states[#h.states].why.reason)
		end)

		it("ERR3 or 0 resets the run; the second answer in a row ends it; a stale run never carries over (PTA3)", function()
			h = boot_on({ cfg = { TVAPP_EVIDENCE = true, BOOT_SETTLE_MS = 600000 } })
			h.wait_for("BOOTING")
			h.queue.paused = true   -- nothing but what this spec feeds
			h.pw:note(answer("ERR3"))
			h.pw:note(answer("31"))
			h.pw:note(answer("ERR3"))
			h.pw:note(answer("31"))
			h.pw:note(answer("0"))
			h.pw:note(answer("33"))
			assert.equal("BOOTING", h.obs(), "no run of two yet")
			h.pw:note(answer("34"))
			assert.equal("ON", h.obs())
			assert.equal("ready_evidence", h.states[#h.states].why.reason)
			-- off, then a second boot: the first answer alone is a run of one
			h.queue.paused = false
			h.sim.power = "standby"
			h.run(60000)
			assert.equal("OFF", h.obs())
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.wait_for("BOOTING")
			h.queue.paused = true
			h.pw:note(answer("31"))
			assert.equal("BOOTING", h.obs(), "the first boot's run died with the silence")
			h.pw:note(answer("32"))
			assert.equal("ON", h.obs())
		end)

		it("the TV app is never marked before the first answer of the boot (the stage ladder keeps its order)", function()
			h = harness({ start = "standby", cfg = { TVAPP_CONFIRMS = 1 } }).settled()
			h.pw:request_on({ from = "proxy" })
			assert.equal("WAKING", h.obs())
			h.queue.paused = true
			h.pw:note(pj_answer("32"))   -- the first thing that answers is an INPT ? read
			local function marked(name)
				for _, m in ipairs(h.pw:state().stages) do
					if m.name == name then return true end
				end
				return false
			end
			assert.is_true(marked("up"))
			assert.is_false(marked("tvapp"), "one answer counted, but the boot had not shown itself yet")
			h.pw:note(pj_answer("32"))
			assert.is_true(marked("tvapp"), "the next one is the TV app")
		end)

		it("a follow restarts the run with the contact record, keeping the state (V47)", function()
			h = boot_on({ cfg = { TVAPP_EVIDENCE = true, BOOT_SETTLE_MS = 600000 } })
			h.wait_for("BOOTING")
			h.queue.paused = true
			h.pw:note(answer("31"))
			assert.equal("BOOTING", h.obs())
			h.pw:hint("address", "follow")
			assert.equal("BOOTING", h.obs())
			h.pw:note(answer("31"))
			assert.equal("BOOTING", h.obs(), "the run before the follow does not count")
			h.pw:note(answer("32"))
			assert.equal("ON", h.obs())
		end)

		it("never ready on evidence before a PJLink answer, whatever the run says", function()
			h = boot_on({ cfg = { TVAPP_EVIDENCE = true, BOOT_SETTLE_MS = 600000, TVAPP_CONFIRMS = 1 },
				sim = { boot = { up = 5000, pj = 10 ^ 9 } } })
			h.wait_for("BOOTING")
			h.queue.paused = true
			h.pw:note({ server = "k01", op = "probe", outcome = "connected", host = HOST })
			assert.equal("BOOTING", h.obs())
		end)

		it("4660 only: ready by the settle while PJLink is unusable, and by the window when it is merely silent", function()
			h = boot_on()
			h.transport.unusable.pjlink = "pjlink_held"
			h.wait_for("BOOTING")
			local contact = first_at(h, "BOOTING")
			h.wait_for("ON")
			assert.is_true(first_at(h, "ON") - contact >= config.BOOT_SETTLE_MS)
			assert.is_true(first_at(h, "ON") - contact < config.BOOT_SETTLE_MS + 4000)
			assert.equal("ready_k01", h.states[#h.states].why.reason)
			h = harness({ start = "standby", sim = { boot = { up = 5000, pj = 10 ^ 9 } } }).settled()
			h.pw:request_on({ from = "proxy" })
			h.wait_for("BOOTING")
			contact = first_at(h, "BOOTING")
			h.run(config.BOOT_WINDOW_MS + 5000)
			assert.equal("ON", h.obs())
			assert.is_true(first_at(h, "ON") - contact >= config.BOOT_WINDOW_MS - 3000)
		end)

		it("the stages of a wake: from the first packet, in time order, the row rewritten as each is reached", function()
			h = boot_on()
			h.run(90000)
			local last = h.timings[#h.timings]
			assert.equal("wake", last.kind)
			assert.is_true(#h.timings >= 6, "rewritten at each stage")
			local seen, prev = {}, -1
			for _, s in ipairs(last.list) do
				seen[s.name] = s.ms
				assert.is_true(s.ms >= prev, "time order")
				prev = s.ms
			end
			for _, name in ipairs({ "wake", "up", "pjlink", "tvapp", "ready", "told", "input_landed" }) do
				assert.is_truthy(seen[name], name .. " reached")
			end
			assert.equal(0, seen.wake)
			assert.is_true(seen.up > 0 and seen.pjlink >= seen.up and seen.ready >= seen.pjlink)
			assert.equal(seen.up, seen.told, "D = 0: told at the first contact")
			assert.equal("HDMI 2", last.info.input)
			assert.equal(E0 + 15, last.epoch, "the epoch of the first packet is given")
			local at = h.pw:state()
			assert.equal("wake", at.stage_kind)
			assert.same(last.list, at.stages)
			-- and the hold moves told, nothing else
			local held = boot_on({ report_ms = 20000 })
			held.run(90000)
			local hl = held.timings[#held.timings].list
			local hs = {}
			for _, s in ipairs(hl) do hs[s.name] = s.ms end
			assert.is_true(hs.told >= hs.up + 20000 and hs.told < hs.up + 23000,
				"Control4 told at the first contact plus the delay, after a refresh read at most")
			assert.equal(seen.ready, hs.ready, "readiness does not wait for it")
			assert.equal(seen.input_landed, hs.input_landed)
		end)

		it("a boot the driver did not start is timed from its first answer, with no wake and no input", function()
			h = harness({ start = "standby" }).settled()
			h.sim.remote_power()
			h.run(config.POLL_OFF_MS + 40000)
			local last = h.timings[#h.timings]
			assert.equal("first_answer", last.kind)
			local seen = {}
			for _, s in ipairs(last.list) do seen[s.name] = s.ms end
			assert.is_nil(seen.wake)
			assert.is_nil(seen.input_landed)
			assert.equal(0, seen.up)
			assert.is_truthy(seen.pjlink and seen.ready and seen.told)
		end)

		it("the recorder starts again with each wake and silence: boot, off, boot reads the second's marks", function()
			h = boot_on()
			h.run(60000)
			local first = h.pw:state().stages
			assert.is_true(#first >= 5)
			h.pw:request_off({ from = "proxy" })
			h.run(60000)
			assert.equal("OFF", h.obs())
			assert.same({}, h.pw:state().stages, "cleared by the confirmed silence")
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.run(1000)
			local names = {}
			for _, s in ipairs(h.pw:state().stages) do names[#names + 1] = s.name end
			assert.same({ "wake" }, names, "only the new wake so far")
			h.run(60000)
			local second = {}
			for _, s in ipairs(h.pw:state().stages) do second[s.name] = s.ms end
			assert.is_true(second.up < 40000, "counted from the second wake, not the first")
		end)

		it("a state change to UNKNOWN clears the recorder", function()
			h = boot_on()
			h.run(60000)
			assert.is_true(#h.pw:state().stages > 0)
			h.address = "10.0.2.161"
			h.pw:hint("address")
			assert.equal("UNKNOWN", h.obs())
			assert.same({}, h.pw:state().stages)
			assert.is_nil(h.pw:state().stage_kind)
		end)
	end)

	describe("the address module's hooks (AF26, AF27, V47, §12.3)", function()
		local MOVED = "10.0.2.161"
		local function puts_of(hh, key)
			local n = 0
			for _, p in ipairs(hh.store.puts) do if p.key == key then n = n + 1 end end
			return n
		end

		it("a confirmed follow keeps WAKING: the intent and its deadline, the wake, no event, no seen write (FW2)", function()
			h = harness({ start = "standby", address_object = true, sim = { host = MOVED } }).settled()
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.run(40000)
			assert.equal("WAKING", h.obs(), "the probes ask the old address, which is silent")
			local deadline = h.pw:state().intent.deadline
			local states, seen_puts, resets
			assert.is_true(h.wol:running())
			local waited = 0
			local function polling() return h.queue.inflight and (h.queue.inflight.op == "probe"
				or h.queue.inflight.op == "input_read") end
			while not polling() and waited < 5000 do
				h.run(100)
				waited = waited + 100
			end
			assert.is_truthy(polling(), "a read of the old address is in flight")
			states, seen_puts, resets = #h.states, puts_of(h, "awol.seen"), h.identity.resets
			local jobs = #h.queue.log
			h.address = MOVED
			h.pw:hint("address", "follow")
			assert.equal(jobs + 1, #h.queue.log, "the read moves to the new address at once, not after the old one ends")
			assert.equal("WAKING", h.obs())
			assert.equal(deadline, h.pw:state().intent.deadline)
			assert.equal(states, #h.states, "no state change, so no event and no call")
			assert.same({}, h.events)
			assert.equal(seen_puts, puts_of(h, "awol.seen"))
			assert.equal(resets + 1, h.identity.resets, "identity is read again at the new address")
			assert.is_true(h.wol:running(), "the burst goes on until a server answers")
			h.run(1)
			local last = h.queue.log[#h.queue.log]
			assert.is_true(last.op == "probe" or last.op == "input_read", "the read moves to the new address at once")
			h.run(60000)
			assert.equal("ON", h.obs())
			local on = rec_of(h, "on")
			assert.equal(1, #on)
			assert.equal("landed", on[1].result)
			assert.equal("ready", on[1].reason)
			assert.equal("HDMI 2", on[1].what)
			assert.is_false(h.wol:running())
		end)

		it("a follow in BOOTING keeps the hold and the stage marks; the settle counts from the first answer there", function()
			h = boot_on({ address_object = true, report_ms = 100000 })
			h.wait_for("BOOTING")
			h.run(1000)
			local report_at, marks, states = h.pw:state().report_at, h.pw:state().stages, #h.states
			h.sim.host = MOVED   -- the projector went to its new address: the bound one is silent
			h.address = MOVED
			h.pw:hint("address", "follow")
			assert.equal("BOOTING", h.obs())
			assert.equal(report_at, h.pw:state().report_at, "the hold is kept")
			assert.same(marks, h.pw:state().stages, "and the marks, the Wake-on-LAN time base")
			assert.equal("wake", h.pw:state().stage_kind)
			assert.equal(states, #h.states)
			h.run(1)
			local again = first_at(h, "BOOTING")
			h.run(config.BOOT_SETTLE_MS - 1000)
			assert.equal("BOOTING", h.obs(), "the settle counts again from the first answer at the new address")
			h.run(10000)
			assert.equal("ON", h.obs())
			assert.is_true(first_at(h, "ON") - again >= config.BOOT_SETTLE_MS)
			assert.same({ 1 }, h.events, "Powered On once, none of the outside events")
			assert.same({ "OFF" }, h.proxy, "the hold still stands")
		end)

		it("a follow in ON keeps ON, tells nothing and reads the identity again", function()
			h = harness({ address_object = true }).settled()
			local checks, states = h.identity.checks, #h.states
			h.sim.host = MOVED
			h.address = MOVED
			h.pw:hint("address", "follow")
			h.run(5000)
			assert.equal("ON", h.obs())
			assert.equal(states, #h.states)
			assert.same({ "ON" }, h.proxy)
			assert.same({}, h.events)
			assert.equal(checks + 1, h.identity.checks)
			assert.equal(1, puts_of(h, "awol.seen"), "awol.seen written once, for the first state")
		end)

		it("a dealer's edit or a clear keeps v1's UNKNOWN: the hook is told apart by its argument", function()
			h = harness({ address_object = true }).settled()
			h.address = MOVED
			h.pw:hint("address")
			assert.equal("UNKNOWN", h.obs())
			h = harness({ address_object = true }).settled()
			h.address = MOVED
			h.pw:hint("address", "edit")
			assert.equal("UNKNOWN", h.obs(), "any argument but follow is an edit")
		end)

		it("the first silent contact of an outage tells the address module once, a standby it ordered not (T3)", function()
			h = harness({ address_object = true }).settled()
			h.sim.power = "standby"
			h.run(config.POLL_ON_MS + 15000)
			assert.equal(1, h.ad:count("outage:outage"))
			assert.equal("OFF", h.obs())
			assert.same({ 2, 4 }, h.events, "no follow: the events fire as in v1")
			-- an Off the driver ordered: no outage
			h = harness({ address_object = true }).settled()
			h.freshen()
			h.pw:request_off({ from = "proxy" })
			h.run(40000)
			assert.equal("OFF", h.obs())
			assert.equal(0, h.ad:count("outage:outage"))
			-- a wake: the projector off is silent by design
			h = harness({ start = "standby", address_object = true }).settled()
			h.run(150000)
			assert.equal(0, h.ad:count("outage:outage"))
			assert.equal(0, h.ad:count("outage:start"))
		end)

		it("at a start that last saw the projector on and finds it silent it is the same call (T5)", function()
			h = harness({ start = "standby", address_object = true, store = { ["awol.seen"] = { power = "on" } } })
			h.pw:start("DIT_STARTUP")
			h.run(15000)
			assert.equal(1, h.ad:count("outage:start"))
			assert.equal("OFF", h.obs())
			-- seen off: nothing to look for
			h = harness({ start = "standby", address_object = true, store = { ["awol.seen"] = { power = "off" } } })
			h.pw:start("DIT_STARTUP")
			h.run(15000)
			assert.equal(0, h.ad:count("outage:start"))
		end)

		it("silence confirmed waits for the follow: it lands first and Powered Off never fires (AF27, FW1)", function()
			h = harness({ address_object = true }).settled()
			h.ad.settling = true
			h.sim.host = MOVED
			h.run(config.POLL_ON_MS + 30000)
			assert.equal("ON", h.obs(), "the confirmation waits on when_settled")
			assert.is_true(h.ad:count("when_settled") >= 1)
			assert.same({}, h.events)
			h.address = MOVED
			h.pw:hint("address", "follow")
			h.ad.release()
			h.run(10000)
			assert.equal("ON", h.obs())
			assert.same({}, h.events, "no Powered Off, no Turned Off Outside Control4")
			assert.same({ "ON" }, h.proxy)
			-- no follow: the window ends and the events fire as in v1
			h = harness({ address_object = true }).settled()
			h.ad.settling = true
			h.sim.power = "standby"
			h.run(config.POLL_ON_MS + 30000)
			assert.equal("ON", h.obs())
			h.ad.release()
			assert.equal("OFF", h.obs())
			assert.same({ 2, 4 }, h.events)
			assert.same({ "ON", "OFF" }, h.proxy)
		end)

		it("an Off whose reads failed waits for a follow under way, then reads again from the start (FW29)", function()
			h = harness({ address_object = true }).settled()
			h.run(25000)
			h.ad.settling = true
			h.sim.pjlink = "busy"
			h.pw:request_off({ from = "proxy" })
			h.run(30000)
			assert.equal(0, #h.jobs("power_off"))
			assert.same({}, rec_of(h, "off"), "no Power Off Failed for a projector that is being found")
			h.sim.pjlink = "ok"
			h.pw:hint("address", "follow")
			h.ad.release()
			h.run(60000)
			assert.equal(1, #h.jobs("power_off"))
			assert.equal("OFF", h.obs())
			local off = rec_of(h, "off")
			assert.equal(1, #off)
			assert.equal("landed", off[1].result)
			-- the settle ends with no follow and no #55 wait: it fails as in v1
			h = harness({ address_object = true, cfg = { OFF_PJLINK_WAIT_MS = 0 } }).settled()
			h.run(25000)
			h.ad.settling = true
			h.sim.pjlink = "busy"
			h.pw:request_off({ from = "proxy" })
			h.run(30000)
			assert.same({}, rec_of(h, "off"))
			h.ad.release()
			local failed = rec_of(h, "off")[1]
			assert.equal("failed", failed.result)
			assert.equal("no_fresh_answer", failed.reason)
			assert.equal(6, failed.event)
		end)

		it("tells the address module when a wake begins, that a line was sent and when it ends, once (any cause)", function()
			-- a server answers
			h = harness({ start = "standby", address_object = true }).settled()
			h.pw:request_on({ from = "proxy" })
			assert.equal(1, h.ad:count("proven"), "a state-changing line goes out")
			assert.equal(1, h.ad:count("wake_started"))
			assert.equal(0, h.ad:count("wake_ended"))
			h.wait_for("BOOTING")
			assert.equal(1, h.ad:count("wake_ended"))
			h.run(120000)
			assert.equal(1, h.ad:count("wake_ended"), "once")
			-- the window ends; and the old identity:locate is gone
			h = harness({ start = "standby", address_object = true, sim = { wol_from_standby = false } }).settled()
			h.identity.locates = 0
			function h.identity.locate(self) self.locates = self.locates + 1 end
			h.pw:request_on({ from = "proxy" })
			h.run(config.WAKE_WINDOW_MS + 1000)
			assert.equal(1, h.ad:count("wake_ended"))
			assert.equal(0, h.identity.locates, "no identity:locate: the address module owns the searches")
			-- an Off supersedes the wake
			h = harness({ start = "standby", address_object = true, sim = { wol_from_standby = false } }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(1000)
			h.pw:request_off({ from = "proxy" })
			assert.equal(1, h.ad:count("wake_ended"))
			-- a stop
			h = harness({ start = "standby", address_object = true, sim = { wol_from_standby = false } }).settled()
			h.pw:request_on({ from = "proxy" })
			h.pw:stop()
			assert.equal(1, h.ad:count("wake_ended"))
			-- an address cleared
			h = harness({ start = "standby", address_object = true, sim = { wol_from_standby = false } }).settled()
			h.pw:request_on({ from = "proxy" })
			h.address = nil
			h.pw:hint("address")
			assert.equal(1, h.ad:count("wake_ended"))
			-- nothing to call while the module is dormant
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(120000)
			assert.equal("ON", h.obs())
		end)

		it("takes no evidence from another host, nor from the bound one while a follow is unconfirmed (AF26)", function()
			h = harness({ start = "standby", address_object = true }).settled()
			h.pw:note({ server = "k01", op = "probe", outcome = "connected", host = "10.0.2.170" })
			assert.equal("OFF", h.obs(), "another host's answer is no evidence")
			h.ad.is_verified = false
			h.pw:note({ server = "k01", op = "probe", outcome = "connected", host = HOST })
			assert.equal("OFF", h.obs(), "unverified: not counted")
			h.ad.is_verified = true
			h.pw:note({ server = "k01", op = "probe", outcome = "connected", host = HOST })
			assert.equal("BOOTING", h.obs(), "verified, from the bound address: an outside boot")
			-- a result with no host (a double that does not say) is the bound address's
			h = harness({ start = "standby" }).settled()
			h.pw:note({ server = "k01", op = "probe", outcome = "connected" })
			assert.equal("BOOTING", h.obs())
		end)

		it("probe_now reads the bound address once, changes nothing and says what came back (G11)", function()
			h = harness().settled()
			local before = #h.jobs()
			local got
			assert.is_true(h.pw:probe_now(function(e, result) got = { e = e, result = result } end))
			h.run(200)
			local job = h.queue.log[before + 1]
			assert.equal("power_probe_now", job.key)
			assert.equal("seq", job.prio)
			assert.is_false(job.changes_state)
			assert.equal("answer", got.e)
			assert.equal(HOST, got.result.host)
			assert.equal("ON", h.obs())
			-- silent
			h.sim.power = "standby"
			got = nil
			h.pw:probe_now(function(e) got = e end)
			h.run(5000)
			assert.equal("silent", got)
			-- another host's answer is visible to the caller by result.host
			h.sim.power = "on"
			h.queue.force_host = "10.0.2.170"
			got = nil
			h.pw:probe_now(function(_, result) got = result.host end)
			h.run(5000)
			assert.equal("10.0.2.170", got)
			h.queue.force_host = nil
			-- not queued: refused, done is not called
			h.queue.refuse = "no"
			local called = false
			local ok, why = h.pw:probe_now(function() called = true end)
			assert.is_false(ok)
			assert.equal("not_queued", why)
			assert.is_false(called)
			h.queue.refuse = nil
			-- no address, or stopped
			h.address = nil
			assert.same({ false, "no_address" }, { h.pw:probe_now(function() end) })
			h.address = HOST
			h.pw:stop()
			assert.same({ false, "stopped" }, { h.pw:probe_now(function() end) })
			h = nil
		end)

		it("probe_now leaves the poll's own bookkeeping alone: the PJLink refusal flag, the kept link in a shutdown (G11)",
			function()
				h = harness({ cfg = { POLL_ON_MS = 10000 } }).settled()
				h.freshen()
				h.pw:note({ server = "pjlink", op = "input_read", outcome = "refused", host = HOST })   -- PJLink refused
				local before = #h.queue.log
				h.pw:probe_now(function() end)
				local mine = h.queue.log[before + 1]
				assert.equal("probe", mine.op, "PJLink just refused: the read goes by 4660")
				-- the poll that follows still skips PJLink once (probe_now did not reset the flag), then reads it again
				h.run(25000)
				local polls = {}
				for i = before + 2, #h.queue.log do
					local j = h.queue.log[i]
					if j.key == "power_read" or j.key == "power_probe" then polls[#polls + 1] = j.op end
				end
				assert.equal("probe", polls[1], "the flag stands until a poll has used it")
				assert.equal("input_read", polls[2])
				-- a shutdown being watched: the poll closes the kept link to see the standby, probe_now does not
				h = harness().settled()
				h.freshen()
				h.pw:request_off({ from = "proxy" })
				h.run(300)
				assert.equal("SHUTTING_DOWN", h.obs())
				h.transport.unusable.pjlink = "pjlink_held"
				local closes = #h.transport.closes
				h.pw:probe_now(function() end)
				assert.equal(closes, #h.transport.closes, "the link the Off is watching is left open")
			end)

		it("takes no evidence from any host once the address is cleared: a late result of the exchange in flight (AF26)",
			function()
				h = harness().settled()
				h.address = nil
				h.pw:hint("address")
				assert.equal("UNKNOWN", h.obs())
				h.pw:note({ server = "k01", op = "probe", outcome = "connected", host = HOST })
				assert.equal("UNKNOWN", h.obs(), "with nothing bound, no host is the bound one")
				h.pw:note({ server = "pjlink", op = "input_read", outcome = "replied", host = HOST, written = true,
					reply = { class = "1", cmd = "INPT", value = "31" } })
				assert.equal("UNKNOWN", h.obs())
				assert.same({}, h.pw:state().stages)
				assert.is_false(h.pw:contact_fresh())
				-- a result that names no host is not another host's
				h.pw:note({ server = "k01", op = "probe", outcome = "connected" })
				assert.equal("BOOTING", h.obs())
			end)

		it("a Control4 Off that is done, a remote that turns the projector on, then silence: an outage again (T3)", function()
			h = harness({ address_object = true }).settled()
			h.freshen()
			h.pw:request_off({ from = "proxy" })
			h.run(40000)
			assert.equal("OFF", h.obs())
			assert.equal(0, h.ad:count("outage:outage"))
			h.sim.remote_power()
			h.run(config.POLL_OFF_MS + 40000)
			assert.equal("ON", h.obs())
			assert.is_true(h.pw:state().outside)
			assert.equal("off", h.pw:state().desired, "the last Control4 command was still the Off")
			h.sim.power = "standby"
			h.run(config.POLL_ON_MS + 15000)
			assert.equal(1, h.ad:count("outage:outage"), "no Control4 Off is behind this silence: the follow gets its search")
			assert.equal("OFF", h.obs())
		end)

		it("an Off whose fresh read meets the first silence is a possible outage: one search, then it lands (T3)", function()
			h = harness({ address_object = true }).settled()
			h.run(25000)   -- the last answer is stale: the Off reads before it sends
			h.sim.power = "standby"
			h.pw:request_off({ from = "proxy" })
			h.run(30000)
			assert.equal("OFF", h.obs())
			assert.equal(1, h.ad:count("outage:outage"), "nothing was sent yet: no standby the driver ordered")
			assert.equal("landed", rec_of(h, "off")[1].result, "a projector that is not found is off, as in v1")
		end)

		it("the Off waits on the search the silence started, and goes to the address the follow left (FW29)", function()
			h = harness({ address_object = true }).settled()
			h.run(25000)   -- the last answer is stale: the Off reads before it sends
			h.ad.settling = true   -- the search the silence starts is open
			h.sim.host = MOVED   -- the projector moved without a word: the bound address is silent
			h.pw:request_off({ from = "proxy" })
			h.run(config.CONFIRM_SILENCE_MS + 20000)
			assert.equal(1, h.ad:count("outage:outage"))
			assert.equal("ON", h.obs(), "the Off did not land at an address that stopped answering")
			assert.same({}, rec_of(h, "off"), "no record while the follow is being looked for")
			assert.equal(0, #h.jobs("power_off"), "nothing was sent to the projector yet")
			h.address = MOVED
			h.pw:hint("address", "follow")
			h.ad.release()
			h.run(60000)
			assert.equal(1, #h.jobs("power_off"), "the Off was sent once, to the address the follow left")
			assert.equal("OFF", h.obs())
			assert.equal("landed", rec_of(h, "off")[1].result)
			assert.same({ 2 }, h.events, "Powered Off once, no Turned Off Outside Control4")
		end)

		it("a confirmation that waited through a follow is not acted on twice: the stale waiter is dropped (AF27)", function()
			h = harness({ address_object = true }).settled()
			h.ad.settling = true
			h.sim.power = "standby"   -- silent
			h.run(config.POLL_ON_MS + 30000)
			assert.equal("ON", h.obs())
			assert.equal(1, #h.ad.waiters, "the first silence confirmed: its waiter is parked")
			h.pw:hint("address", "follow")   -- a follow lands: the contact record starts again
			h.run(30000)
			assert.equal("ON", h.obs())
			assert.equal(2, #h.ad.waiters, "the projector is silent at the new address too: a second cycle, a second waiter")
			local resets = h.identity.resets
			h.ad.release()
			assert.equal("OFF", h.obs())
			assert.same({ 2, 4 }, h.events, "Powered Off and Turned Off Outside, once")
			assert.equal(resets + 1, h.identity.resets, "one confirmation acted, the one that began after the follow")
		end)

		it("the address module hears of a wake ending only once, whatever ends the machine's wake_over later", function()
			h = harness({ start = "standby", address_object = true }).settled()
			h.pw:request_on({ from = "proxy" })
			h.wait_for("BOOTING")
			assert.equal(1, h.ad:count("wake_ended"))
			h.address = nil
			h.pw:hint("address")   -- wake_over runs again for the cleared address
			assert.equal(1, h.ad:count("wake_ended"), "no wake was open")
			h.pw:stop()
			assert.equal(1, h.ad:count("wake_ended"))
		end)
	end)

	describe("UNKNOWN | Control4 ON or OFF (§6.1): the intent waits for the first read, its deadline running", function()
		it("an ON before the first read: nothing sent, then as from the state found", function()
			h = harness()   -- on
			h.pw:start("DIT_ADDING")
			h.pw:request_on({ input = 1001, from = "proxy" })
			assert.equal("UNKNOWN", h.obs())
			assert.is_nil(h.sent_wol)
			assert.is_truthy(h.pw:state().intent, "the intent waits")
			h.run(10000)
			assert.equal("landed", h.last().result)
			assert.equal("already_on", h.last().reason)
			assert.equal(1, #h.inputs.applies)
			assert.is_nil(h.sent_wol)
			h = harness({ start = "standby" })
			h.pw:start("DIT_ADDING")
			h.pw:request_on({ input = 1001, from = "proxy" })
			h.run(12000)
			assert.equal("WAKING", h.obs(), "found off: the wake")
			assert.is_truthy(h.sent_wol)
			h.run(90000)
			assert.equal("landed", h.last().result)
			assert.equal("ready", h.last().reason)
			h = nil
		end)

		it("an OFF before the first read: the off once the projector is found on, already off if found off", function()
			h = harness()
			h.pw:start("DIT_ADDING")
			h.pw:request_off({ from = "proxy" })
			assert.equal("UNKNOWN", h.obs())
			h.run(40000)
			assert.equal("OFF", h.obs())
			assert.equal(1, #h.jobs("power_off"))
			assert.equal("landed", h.last().result)
			h = harness({ start = "standby" })
			h.pw:start("DIT_ADDING")
			h.pw:request_off({ from = "proxy" })
			h.run(15000)
			assert.equal(0, #h.jobs("power_off"))
			assert.equal("landed", h.last().result)
			assert.equal("already_off", h.last().reason)
			h = nil
		end)
	end)

	describe("the two UNREACHABLE rows (EP P17, P18; §6.1)", function()
		local function unreachable()
			local hh = harness({ start = "standby", sim = { looks = "refused" } }).settled()
			hh.run(config.BOOT_WINDOW_MS)
			assert.equal("UNREACHABLE", hh.obs())
			return hh
		end

		it("P17: a Control4 ON wakes as from Off, its deadline running from receipt, under the same guards", function()
			h = unreachable()
			h.sim.looks = "silent"
			h.pw:request_on({ input = 1001, from = "proxy" })
			assert.equal("WAKING", h.obs())
			assert.is_true(h.wol:running())
			local it = h.pw:state().intent
			assert.equal(h.clk.now(), it.started, "the deadline counts from receipt")
			h.run(120000)
			assert.equal("ON", h.obs())
			assert.equal("landed", rec_of(h, "on")[1].result)
			invariants(h)
			-- no MAC, a held identity, no address: refused for the same reasons
			h = unreachable()
			h.identity.the_mac = nil
			h.pw:request_on({ from = "proxy" })
			assert.equal("no_mac", h.last().reason)
			assert.equal("UNREACHABLE", h.obs())
			h = unreachable()
			h.identity.is_held = true
			h.pw:request_on({ from = "proxy" })
			assert.equal("identity_held", h.last().reason)
			assert.is_nil(h.sent_wol)
			h = nil
		end)

		it("P18: a Control4 OFF writes nothing, fails not_answering, is not 'already off', and polling goes on", function()
			h = unreachable()
			local written = #h.jobs("power_off") + #h.jobs("power_off_full")
			local n = #h.jobs()
			h.pw:request_off({ from = "proxy" })
			assert.equal("UNREACHABLE", h.obs())
			assert.equal(written, #h.jobs("power_off") + #h.jobs("power_off_full"), "no standby sent blind")
			assert.equal("failed", h.last().result)
			assert.equal("not_answering", h.last().reason)
			assert.are_not.equal("already_off", h.last().reason)
			assert.equal(6, h.last().event)
			h.run(config.POLL_BACKOFF_MAX_MS * 3)
			assert.is_true(#h.jobs() > n, "polling goes on")
			-- confirmed silence still ends in Off with the proxy OFF
			h.sim.looks = "silent"
			h.run(config.POLL_BACKOFF_MAX_MS * 2)
			assert.equal("OFF", h.obs())
			assert.same({ "OFF" }, h.proxy)
			invariants(h)
		end)
	end)

	describe("an input step cancelled by the machine ends the On with the reason that cancelled it (PE27)", function()
		-- inputs.lua answers a cancel at once with done("failed", cancelled): the On's own reason must win
		local function applying(opts)
			opts = opts or {}
			opts.cfg = opts.cfg or {}
			local hh = boot_on(opts)
			hh.inputs.apply_ms = 10 ^ 9
			hh.inputs.cancel_done = true
			hh.wait_for("ON")
			hh.run(3000)
			assert.equal(1, #hh.inputs.applies, "the input step is running")
			return hh
		end

		it("silence confirmed during the step: turned_off_again, once", function()
			h = applying()
			h.sim.power = "standby"
			h.run(config.POLL_ON_MS + 15000)
			assert.equal(1, #rec_of(h, "on"))
			assert.equal("turned_off_again", h.last().reason)
			assert.equal(1, #h.inputs.cancels)
			invariants(h)
		end)

		it("the On's deadline during the step: window", function()
			h = applying()
			h.run(700000)
			assert.equal(1, #rec_of(h, "on"))
			assert.equal("window", h.last().reason)
		end)

		it("a Control4 OFF during the step: superseded, the cancel not taken for a failure", function()
			h = applying()
			h.pw:request_off({ from = "proxy" })
			assert.equal("superseded", rec_of(h, "on")[1].result)
			assert.equal("superseded_by_off", rec_of(h, "on")[1].reason)
			assert.equal(1, #rec_of(h, "on"))
		end)

		it("an address cleared during the step: refused no_address", function()
			h = applying()
			h.address = nil
			h.pw:hint("address")
			assert.equal(1, #rec_of(h, "on"))
			assert.equal("no_address", h.last().reason)
			assert.equal(1, #h.inputs.cancels)
		end)

		it("an address edited during the step: the step dies with it, the On applies its input again when found", function()
			h = applying()
			h.address = "10.0.2.161"
			h.pw:hint("address")
			assert.equal(1, #h.inputs.cancels)
			assert.same({}, rec_of(h, "on"), "the On is still running")
			h.inputs.apply_ms = 2000
			h.run(60000)
			assert.equal(2, #h.inputs.applies, "applied again at the new address")
			assert.equal(1, #rec_of(h, "on"))
			assert.equal("landed", h.last().result)
		end)
	end)

	describe("the power-on input step's profile (PT6, PT7, V42)", function()
		it("passes the Input Switch Delay read at receipt, and the power-on step's origin", function()
			h = boot_on({ input_ms = 15000 })
			h.run(90000)
			assert.equal(1, #h.inputs.applies)
			assert.equal("power", h.inputs.applies[1].from)
			assert.equal(15000, h.inputs.applies[1].opts.input_ms)
			local on = rec_of(h, "on")
			assert.equal("landed", on[1].result)
			assert.equal("ready", on[1].reason)
		end)

		it("marks the landing at the read-back's own time, not at the end of the hold read", function()
			h = boot_on()
			h.inputs.apply_ms = 5000
			h.run(90000)
			local last = h.timings[#h.timings]
			local seen = {}
			for _, s in ipairs(last.list) do seen[s.name] = s.ms end
			assert.is_truthy(seen.input_landed)
			local landed = h.inputs.applies[1].at + 5000   -- the double's own landing time, detail.landed_at
			assert.equal(landed - (T0 + 15000), seen.input_landed, "from the first packet, at the step's own figure")
		end)

		it("a lost SET_INPUT, an unconfirmed input and a refusal each end the On as before (failed, accepted)", function()
			h = boot_on()
			h.inputs.result = "refused"
			h.run(90000)
			assert.equal("failed", h.last().result)
			assert.equal("input_failed", h.last().reason)
			assert.equal(5, h.last().event)
			local last = h.timings[#h.timings]
			assert.equal("refused", last.info.input_result)
		end)
	end)

	-- The OK that confirms the projector's power-off dialog (the settling contract of 2026-12-03, issue #30;
	-- power_confirm.lua). The simulator's `dialog` raises the standby's own dialog (see its header); `turn_off`
	-- returns the time at which the Power_Off's acknowledgement reached power, which is what OFF_CONFIRM_READ_MS
	-- counts from.
	describe("the OK of the projector's power-off dialog (settling contract 2026-12-03, #30)", function()
		local function written(hh)
			for i = #hh.logs, 1, -1 do
				if hh.logs[i]:find("the off was written", 1, true) then return true end
			end
			return false
		end
		-- Sends the Off and steps a millisecond at a time to the moment power takes the standby's acknowledgement.
		local function turn_off(hh)
			hh.pw:request_off({ from = "proxy" })
			for _ = 1, 9000 do   -- a lost reply is given up after K01_REPLY_MS
				if written(hh) then break end
				hh.run(1)
			end
			assert.is_true(written(hh), "the standby was acknowledged")
			assert.equal(1, hh.sim.offs, "the standby went out")
			return hh.clk.t
		end
		local function by_key(hh, key)
			local out = {}
			for _, j in ipairs(hh.queue.log) do if j.key == key then out[#out + 1] = j end end
			return out
		end
		local function dialog_h(sim, cfg)
			sim = sim or {}
			if sim.dialog == nil then sim.dialog = 20000 end
			return harness({ sim = sim, cfg = cfg }).settled()
		end
		local function off_record(hh)
			local off = rec_of(hh, "off")
			assert.equal(1, #off, "exactly one record for the off")
			return off[1]
		end

		it("ships on, one second after the acknowledgement, on a route of 4660 alone, with the key_enter frame", function()
			assert.is_true(config.OFF_CONFIRM_OK)
			assert.equal(1000, config.OFF_CONFIRM_READ_MS)
			assert.same({ kind = "key", servers = { "k01" } }, config.ROUTES.power_off_ok)
			assert.equal("k01sU004\r", require("projector.k01").frame("key_enter"))
			assert.equal("standby", config.POWER_OFF_PATH)
		end)

		it("an ERR3 after the acknowledgement sends the OK once, on 4660, and the unit is off in seconds, not 23 s",
			function()
			h = dialog_h()
			local acked = turn_off(h)
			h.run(config.OFF_CONFIRM_READ_MS + 200)
			local reads = by_key(h, "power_off_dialog")
			assert.equal(1, #reads, "one fresh read")
			assert.equal("input_read", reads[1].op)
			assert.equal("%1INPT ?\r", reads[1].pjlink)
			assert.equal(acked + config.OFF_CONFIRM_READ_MS, reads[1].at, "OFF_CONFIRM_READ_MS after the acknowledgement")
			assert.equal("user", reads[1].prio)
			assert.is_false(reads[1].changes_state)
			local oks = h.jobs("power_off_ok")
			assert.equal(1, #oks)
			assert.equal("key_enter", oks[1].k01)
			assert.is_nil(oks[1].pjlink, "never on PJLink")
			assert.equal("key", oks[1].kind)
			assert.equal("user", oks[1].prio)
			assert.is_true(oks[1].changes_state)
			assert.equal("power_off_ok", oks[1].key)
			assert.is_true(oks[1].deadline - oks[1].at <= config.FRESH_READ_MS, "never a late OK")
			assert.is_true(oks[1].at > reads[1].at and oks[1].at - reads[1].at < 500, "after the read's answer")
			assert.same({ "power_off", "key_enter" }, h.sim.frames)
			assert.equal(1, h.sim.oks)
			h.wait_for("OFF", 60000)
			-- the sim's countdown is 20 s and the off is confirmed by silence about 10 s after the unit is gone: 30 s
			-- after the acknowledgement alone; with the OK the unit is gone 4 s after it
			assert.is_true(h.clk.t - acked < 20000, "off well before the countdown would have ended it")
			local rec = off_record(h)
			assert.equal("landed", rec.result)
			assert.equal("silence", rec.reason)
			assert.is_true(rec.detail.ok, "the record says the OK was sent")
			assert.is_nil(rec.detail.ok_why)
			assert.equal("standby", rec.detail.path)
			h.run(300000)
			assert.equal(1, #h.jobs("power_off_ok"), "never twice")
			assert.equal(1, h.sim.oks)
			assert.equal(1, h.sim.offs)
			assert.equal(1, #by_key(h, "power_off_dialog"), "one read")
		end)

		it("the OK is part of the off request: no record or event of its own, and the off window keeps counting from "
			.. "the acknowledgement", function()
			h = dialog_h({ dialog = 10 ^ 9, ok_ignored = true })   -- the unit never turns off, whatever it is sent
			local acked = turn_off(h)
			h.run(config.OFF_WINDOW_MS + 2000)
			assert.equal(1, h.sim.oks)
			local rec = off_record(h)
			assert.equal("failed", rec.result)
			assert.equal("still_answering", rec.reason)
			assert.equal(config.OFF_WINDOW_MS, rec.detail.after_ms, "from the acknowledgement, not from the OK")
			assert.is_true(rec.detail.ok)
			assert.same({}, rec_of(h, "key"), "a key record for the OK would count as a command (AC1)")
			assert.equal(1, #h.outcomes(), "one command, one record")
			assert.same({ 6 }, h.events)
			assert.is_true(h.clk.t >= acked + config.OFF_WINDOW_MS)
			assert.equal("ON", h.obs())
			h.run(120000)
			assert.equal(1, h.sim.oks, "not pressed again")
			assert.equal(1, h.sim.offs, "not repeated")
		end)

		it("any answer but ERR3 sends nothing: an input number, another source, ERR1, ERR2, ERR4", function()
			for _, raw in ipairs({ "%1INPT=31\r", "%1INPT=32\r", "%1INPT=0\r", "%1INPT=ERR1\r", "%1INPT=ERR2\r",
				"%1INPT=ERR4\r" }) do
				h = dialog_h({ dialog_raw = raw })
				turn_off(h)
				h.run(config.OFF_CONFIRM_READ_MS + 500)
				assert.equal(1, #by_key(h, "power_off_dialog"), raw)
				assert.equal(0, #h.jobs("power_off_ok"), raw)
				assert.equal(0, h.sim.oks, raw)
				h.wait_for("OFF", 120000)   -- the countdown turns it off by itself
				local rec = off_record(h)
				assert.equal("landed", rec.result, raw)
				assert.is_false(rec.detail.ok, raw)
				assert.equal("not_dialog", rec.detail.ok_why, raw)
				assert.equal(0, h.sim.oks, raw)
				assert.equal(1, #by_key(h, "power_off_dialog"), "the one read is not repeated: " .. raw)
				invariants(h)
				h = nil
			end
		end)

		it("a projector that shows no dialog (the read answers an input) is turned off by its own standby, nothing more",
			function()
				h = harness().settled()   -- the simulator's standby goes at once: no dialog, no ERR3
				turn_off(h)
				h.run(config.OFF_CONFIRM_READ_MS + 500)
				assert.equal(0, #h.jobs("power_off_ok"))
				h.wait_for("OFF", 60000)
				local rec = off_record(h)
				assert.is_false(rec.detail.ok)
				assert.equal("not_dialog", rec.detail.ok_why)
				assert.same({ "power_off" }, h.sim.frames)
			end)

		it("no answer to the one read (busy, refused, silent, unusable, expired) sends nothing and does not read again",
			function()
				for _, how in ipairs({ "busy", "refused", "silent" }) do
					h = dialog_h({ after_off = { pjlink = how } })
					turn_off(h)
					h.run(config.OFF_CONFIRM_READ_MS + config.CONNECT_MS + config.GREETING_MS + 500)
					assert.equal(1, #by_key(h, "power_off_dialog"), how)
					assert.equal(0, #h.jobs("power_off_ok"), how)
					h.run(120000)
					assert.equal(0, h.sim.oks, how)
					assert.equal(1, #by_key(h, "power_off_dialog"), "one read only: " .. how)
					local rec = off_record(h)
					assert.is_false(rec.detail.ok, how)
					assert.equal("no_read", rec.detail.ok_why, how)
					h = nil
				end
				-- a queue that refuses the read (PJLink unusable)
				h = dialog_h()
				turn_off(h)
				h.run(500)
				h.queue.refuse = "pjlink held by another client"
				h.run(600)
				h.queue.refuse = nil
				assert.equal(0, #h.jobs("power_off_ok"))
				h.run(120000)
				assert.equal(0, h.sim.oks)
				assert.equal("no_read", off_record(h).detail.ok_why)
				-- a read that is not started before its deadline expires, and the OK never goes late
				h = dialog_h()
				turn_off(h)
				h.run(500)
				h.queue.paused = true
				h.run(config.OFF_CONFIRM_READ_MS + config.REPLY_MS + 1000)
				h.queue.paused = false
				h.queue.kick()
				h.run(2000)
				assert.equal(0, #h.jobs("power_off_ok"))
				h.run(120000)
				assert.equal(0, h.sim.oks)
				assert.equal("no_read", off_record(h).detail.ok_why)
			end)

		it("a Power_Off that was not acknowledged (nak, no reply, reply timeout) sends no read and no OK", function()
			for _, reply in ipairs({ "nak", "no_reply", "reply_timeout" }) do
				h = dialog_h({ off_reply = reply })
				turn_off(h)
				h.run(60000)
				assert.equal(0, #by_key(h, "power_off_dialog"), reply)
				assert.equal(0, #h.jobs("power_off_ok"), reply)
				assert.equal(0, h.sim.oks, reply)
				assert.equal(1, h.sim.offs, "never a second Power_Off: " .. reply)
				local rec = off_record(h)
				assert.is_false(rec.detail.ok, reply)
				assert.equal("no_ack", rec.detail.ok_why, reply)
				h = nil
			end
		end)

		it("a newer command (an On) before the read: no read, no OK; during the read: no OK", function()
			h = dialog_h()
			turn_off(h)
			h.run(300)
			h.pw:request_on({ from = "proxy" })   -- the dialog is up; the wake comes once it is off
			h.run(config.OFF_CONFIRM_READ_MS + 500)
			assert.equal(0, #by_key(h, "power_off_dialog"), "no read for an off that an On has replaced")
			assert.equal(0, #h.jobs("power_off_ok"))
			assert.equal(0, h.sim.oks)
			h.run(120000)
			assert.equal(0, h.sim.oks, "the countdown turned it off, and the On woke it")
			assert.equal("ON", h.obs())
			local off = rec_of(h, "off")
			assert.equal(1, #off)
			assert.is_false(off[1].detail.ok)
			assert.equal("newer_command", off[1].detail.ok_why)
			assert.equal(1, h.sim.offs)
			-- the On arrives while the read is in flight (it started a millisecond after the timer, takes 40 ms)
			h = dialog_h()
			local acked = turn_off(h)
			h.run(config.OFF_CONFIRM_READ_MS + 20)
			assert.equal(1, #by_key(h, "power_off_dialog"), "the read is in flight")
			h.pw:request_on({ from = "proxy" })
			h.run(120000)
			assert.equal(0, #h.jobs("power_off_ok"), "ERR3 came back, and no OK was sent for a replaced off")
			assert.equal(0, h.sim.oks)
			assert.equal("newer_command", rec_of(h, "off")[1].detail.ok_why)
			assert.is_true(h.clk.t > acked)
			-- an On and then an Off again: the Off is the last command, the OK may go
			h = dialog_h()
			turn_off(h)
			h.run(300)
			h.pw:request_on({ from = "proxy" })
			h.pw:request_off({ from = "proxy" })
			h.run(config.OFF_CONFIRM_READ_MS + 500)
			assert.equal(1, #h.jobs("power_off_ok"))
			assert.equal(1, h.sim.oks)
		end)

		it("once per off: a repeated Control4 Off folded into the running one adds no OK", function()
			h = dialog_h()
			turn_off(h)
			h.pw:request_off({ from = "proxy" })
			h.run(config.OFF_CONFIRM_READ_MS + 200)
			h.pw:request_off({ from = "programming" })
			h.run(60000)
			assert.equal(1, h.sim.oks)
			assert.equal(1, h.sim.offs)
			assert.equal(1, #by_key(h, "power_off_dialog"))
		end)

		it("a lost reply to the OK is no reason to press it again: written means sent, and it is never repeated", function()
			h = dialog_h({ ok_reply = "no_reply", ok_ignored = true })
			turn_off(h)
			h.run(config.OFF_CONFIRM_READ_MS + config.KEY_REPLY_MS + 2000)
			assert.equal(1, h.sim.oks)
			h.wait_for("OFF", 120000)   -- the countdown
			assert.equal(1, h.sim.oks, "no repeat, no retry")
			assert.equal(1, #h.jobs("power_off_ok"))
			local rec = off_record(h)
			assert.is_true(rec.detail.ok, "the bytes were written")
			assert.equal(1, h.sim.offs)
		end)

		it("an OK that wrote nothing (4660 refuses it) is not retried and the record says it was not sent", function()
			h = dialog_h({ after_off = { k01 = "refused" } })
			turn_off(h)
			h.run(config.OFF_CONFIRM_READ_MS + 3000)
			assert.equal(1, #h.jobs("power_off_ok"), "one try")
			assert.equal(0, h.sim.oks)
			h.run(120000)
			assert.equal(1, #h.jobs("power_off_ok"), "never retried")
			assert.equal(0, h.sim.oks)
			local rec = off_record(h)
			assert.is_false(rec.detail.ok)
			assert.equal("not_sent", rec.detail.ok_why)
			-- and the queue refusing the key (a user key in flight, identity held, 4660 unusable)
			h = dialog_h()
			turn_off(h)
			h.run(config.OFF_CONFIRM_READ_MS + 20)   -- the read is in flight: the key comes when it answers
			assert.equal(1, #by_key(h, "power_off_dialog"))
			h.queue.refuse = "one key in flight"
			h.run(2000)
			h.queue.refuse = nil
			h.run(120000)
			assert.equal(0, h.sim.oks)
			assert.equal("not_sent", off_record(h).detail.ok_why)
		end)

		it("never presses OK on PJLink: no RCNC line goes out, and the key is not the user-key route", function()
			h = dialog_h()
			turn_off(h)
			h.run(60000)
			for _, line in ipairs(h.sim.lines) do
				assert.is_nil(line:find("RCNC", 1, true), line)
			end
			for _, j in ipairs(h.queue.log) do
				if j.op == "power_off_ok" then
					assert.is_nil(j.pjlink)
					assert.equal("key_enter", j.k01)
				end
				assert.is_not.equal("key", j.op, "no job of the Send Key route")
			end
		end)

		it("is skipped when the address changed or was followed after the acknowledgement", function()
			for _, how in ipairs({ "follow", "edit" }) do
				h = dialog_h()
				turn_off(h)
				h.run(300)
				if how == "follow" then h.pw:hint("address", "follow") else h.pw:hint("address") end
				h.run(config.OFF_CONFIRM_READ_MS + 500)
				assert.equal(0, #h.jobs("power_off_ok"), how)
				assert.equal(0, h.sim.oks, how)
				h.run(120000)
				assert.equal(0, h.sim.oks, how)
				h = nil
			end
		end)

		it("a unit that is gone before the read asks gets no OK; an off that ends takes the OK's timer with it", function()
			h = dialog_h({ dialog = 800 })   -- standby by itself 0.8 s after the Power_Off: the read finds nobody
			turn_off(h)
			h.run(config.OFF_CONFIRM_READ_MS + config.CONNECT_MS + 500)
			h.run(120000)
			assert.equal(0, h.sim.oks)
			assert.equal(0, #h.jobs("power_off_ok"))
			assert.equal("no_read", off_record(h).detail.ok_why)
			-- the address cleared ends the off (refused, no address): the read and the OK never go
			h = dialog_h()
			turn_off(h)
			h.run(300)
			h.address = nil
			h.pw:hint("address")
			h.run(config.OFF_CONFIRM_READ_MS + 2000)
			assert.equal(0, #by_key(h, "power_off_dialog"))
			assert.equal(0, #h.jobs("power_off_ok"))
			assert.equal(0, h.sim.oks)
			-- stop() disarms the OK's timer
			h = dialog_h()
			turn_off(h)
			h.pw:stop()
			h.run(120000)
			assert.equal(0, #by_key(h, "power_off_dialog"))
			assert.equal(0, h.sim.oks)
		end)

		it("OFF_CONFIRM_OK off: no read and no OK, and the off's record says nothing of one", function()
			h = dialog_h({}, { OFF_CONFIRM_OK = false })
			turn_off(h)
			h.run(120000)
			assert.equal(0, #by_key(h, "power_off_dialog"))
			assert.equal(0, #h.jobs("power_off_ok"))
			assert.equal(0, h.sim.oks)
			local rec = off_record(h)
			assert.equal("landed", rec.result)
			assert.is_nil(rec.detail.ok)
			assert.is_nil(rec.detail.ok_why)
		end)

		it("POWER_OFF_PATH shutdown: an immediate off with no dialog, so no read, no OK, nothing in the record", function()
			h = harness({ cfg = { POWER_OFF_PATH = "shutdown" }, sim = { dialog = 20000 } }).settled()
			h.pw:request_off({ from = "proxy" })
			h.run(120000)
			assert.equal(0, #by_key(h, "power_off_dialog"))
			assert.equal(0, #h.jobs("power_off_ok"))
			assert.equal(0, h.sim.oks)
			local rec = off_record(h)
			assert.equal("landed", rec.result)
			assert.is_nil(rec.detail.ok)
			assert.is_nil(rec.detail.ok_why)
		end)

		it("the off of an On whose wake comes after it: the OK is not pressed for the next boot's dialog", function()
			h = dialog_h()
			turn_off(h)
			h.run(300)
			h.pw:request_on({ from = "proxy" })
			h.run(300000)
			assert.equal("ON", h.obs())
			assert.equal(0, h.sim.oks)
			assert.equal(1, h.sim.offs)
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
				delays = { report_ms = function() return opts.report_ms or 0 end,
					input_ms = function() return opts.input_ms or 0 end },
				on_timing = function(list) s.timing = list end,
				on_state = function(new, old, why)
					s.states[#s.states + 1] = { new = new, old = old, why = why, at = c4:GetTime() - T0 }
					if why.proxy then
						s.proxy[#s.proxy + 1] = why.proxy
						s.proxy_at = s.proxy_at or {}
						s.proxy_at[#s.proxy] = c4:GetTime() - T0
					end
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

		-- The settling contract of 2026-12-03 (power_confirm.lua) against the fake's own power-off dialog: the 4660
		-- Power_Off raises it (PJLink reads ERR3 while it is up), the OK key turns the unit off in seconds.
		local function ok_frames(s) return s.pj:count({ kind = "rx", server = "k01", cmd = "key_enter" }) end

		it("the standby is followed by one OK on the fake's dialog: the unit is off in seconds, the record says so",
			function()
			local s = stack()
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			s.pw:request_off({ from = "proxy" })
			s.wait_for("OFF", 90000)
			local off = s.outcomes("off")
			assert.equal(1, #off)
			assert.equal("landed", off[1].result)
			assert.is_true(off[1].detail.ok, "the record says the OK was sent")
			-- the figure the manual and the Composer checklist state (about 20 s): the unit turns off about 4 s after the
			-- OK on the fake (6 s on the unit), the ports refuse for 5 s more and silence takes CONFIRM_SILENCE_MS
			assert.is_true(off[1].ms >= 15000 and off[1].ms <= 21000, "off after " .. off[1].ms .. " ms: about 19.5 s")
			assert.equal(1, standby_offs(s), "one standby")
			assert.equal(1, ok_frames(s), "one OK")
			assert.equal(0, s.pj:count({ kind = "rx", server = "pjlink", cmd = "RCNC 4" }), "never the OK on PJLink")
			s.run(120000)
			assert.equal(1, ok_frames(s), "never again")
			assert.equal("standby", s.pj:get("power"))
			s.check()
		end)

		it("with OFF_CONFIRM_OK off the countdown ends the dialog by itself: no OK, and the off lands later, about 37.5 s",
			function()
			local s = stack({ cfg = { OFF_CONFIRM_OK = false } })
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			s.pw:request_off({ from = "proxy" })
			s.wait_for("OFF", 90000)
			local off = s.outcomes("off")
			assert.equal(1, #off)
			assert.equal("landed", off[1].result)
			assert.is_nil(off[1].detail.ok, "an off that never reached the OK says nothing of it")
			assert.equal(0, ok_frames(s), "no OK")
			assert.is_true(off[1].ms >= 30000 and off[1].ms <= 45000, "off after " .. off[1].ms .. " ms: the countdown's 20 s, "
				.. "the 5 s of refused ports and the confirmation")
			s.check()
		end)

		it("a unit with no dialog (the standby at once) gets no OK, and the record says it was not needed", function()
			local s = stack({ set = { ["switches.power_off.dialog"] = false } })
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			s.pw:request_off({ from = "proxy" })
			s.wait_for("OFF", 90000)
			local off = s.outcomes("off")
			assert.equal(1, #off)
			assert.equal("landed", off[1].result)
			assert.is_false(off[1].detail.ok)
			assert.equal("not_dialog", off[1].detail.ok_why)
			assert.equal(0, ok_frames(s), "no OK without an ERR3")
			assert.equal(1, standby_offs(s))
			s.check()
		end)

		it("an OK whose reply is lost is not pressed again, and the off lands all the same", function()
			local s = stack()
			s.pj:fault("lose_reply", { server = "k01", match = "key_enter", ["then"] = "keep", count = 1 })
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			s.pw:request_off({ from = "proxy" })
			s.wait_for("OFF", 120000)
			s.run(120000)
			local off = s.outcomes("off")
			assert.equal(1, #off)
			assert.equal("landed", off[1].result)
			assert.is_true(off[1].detail.ok, "written, so sent")
			assert.equal(1, ok_frames(s), "pressed once, never repeated")
			assert.equal(1, standby_offs(s))
			s.check()
		end)

		it("the owner's complaint (AC2): from standby after 0 s, 31 s and 5 min, one ON with SET_INPUT lands", function()
			for _, gap in ipairs({ 0, 31000, 300000 }) do
				local s = stack({ start = "standby", set = { ["settings.default_source"] = "home" },
					persist = { ["awol.identity"] = { mac = MAC, how = "arp", at = E0 - 86400 } } })
				s.pw:start("DIT_ADDING")
				s.wait_for("OFF", 30000)
				s.run(gap)
				s.pw:request_on({ input = 1000, from = "proxy" })
				s.pw:request_on({ from = "proxy" })
				s.wait_for("ON", config.WAKE_WINDOW_MS)   -- the wake takes the measured 58 s to the first port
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

		-- The wake against the settled fake (2026-12-03): the network is up at 18 s, PJLink answers at 42 s and 4660 later
		-- (58 s by default). The poll reads PJLink and 4660 in turn, so the wake ends at PJLink's own answer.
		local function standby_stack(opts)
			opts = opts or {}
			opts.start = "standby"
			opts.persist = { ["awol.identity"] = { mac = MAC, how = "arp", at = E0 - 86400 } }
			return stack(opts)
		end

		local function state_at(s, new)
			for _, st in ipairs(s.states) do
				if st.new == new then return st end
			end
		end

		it("the wake ends at PJLink's first answer, 42 s in, not at 4660's: an On with its input lands at about 48 to 52 s",
			function()
			local s = standby_stack()
			s.pw:start("DIT_ADDING")
			s.wait_for("OFF", 30000)
			local t0 = s.c4:GetTime() - T0
			s.pw:request_on({ input = 1001, from = "proxy" })
			s.wait_for("ON", 120000)
			s.run(10000)
			local booting = state_at(s, "BOOTING")
			assert.equal("answer", booting.why.reason)
			local pj_up = booting.at - t0
			assert.is_true(pj_up >= 42000 and pj_up <= 42000 + 2 * config.POLL_TRANSITION_MS + 500,
				"BOOTING " .. pj_up .. " ms after the On: PJLink's answer at 42 s, noticed within its poll")
			local on = s.outcomes("on")
			assert.equal(1, #on)
			assert.equal("landed", on[1].result, tostring(on[1].reason))
			-- PJLink's answer at 42 s (noticed within its 4 s poll), ready a second later, then the unblank and the input's
			-- set and read-back; with 4660 as the first contact it could not land before 58 s plus all of that
			assert.is_true(on[1].ms >= 44000 and on[1].ms <= 55000, "landed after " .. on[1].ms .. " ms")
			assert.equal("hdmi2", s.pj:get("source"))
			assert.equal(0, s.pj:count({ kind = "rx", server = "k01" })
				- s.pj:count({ kind = "rx", server = "k01", cmd = "probe" }), "nothing but probes went to 4660")
			s.check()
		end)

		for _, late in ipairs({ { "400 s late", { ["timing.resume.k01_after_s"] = 400 } },
			{ "never (no 4660 app)", { ["switches.k01.enabled"] = false } } }) do
			it("4660 " .. late[1] .. ": the On lands at PJLink's answer all the same, never failing no_answer", function()
				local s = standby_stack({ set = late[2] })
				s.pw:start("DIT_ADDING")
				s.wait_for("OFF", 30000)
				s.pw:request_on({ input = 1001, from = "proxy" })
				s.wait_for("ON", config.WAKE_WINDOW_MS)
				s.run(config.WAKE_WINDOW_MS)
				local on = s.outcomes("on")
				assert.equal(1, #on)
				assert.equal("landed", on[1].result, tostring(on[1].reason))
				assert.is_true(on[1].ms < 55000, "landed after " .. on[1].ms .. " ms")
				assert.equal("hdmi2", s.pj:get("source"))
				assert.equal("ON", s.obs(), "still on, not Not Answering, with PJLink answering")
				s.check()
			end)
		end

		-- The stretch between PJLink's first answer (42 s) and 4660's (58 s here): the On has landed and the standby,
		-- a 4660 frame, has no port yet. The Off waits for it (OFF_K01_WAIT_MS) and sends the standby once.
		local function landed_before_4660(opts)
			local s = standby_stack(opts)
			s.pw:start("DIT_ADDING")
			s.wait_for("OFF", 30000)
			s.pw:request_on({ input = 1001, from = "proxy" })
			s.wait_for("ON", 120000)
			local waited = 0
			while #s.outcomes("on") == 0 and waited < 30000 do
				s.run(500)
				waited = waited + 500
			end
			assert.equal("landed", s.outcomes("on")[1].result)
			return s
		end

		it("an Off before 4660 opens waits for it: one standby once the port is there, one OK, one record that landed",
			function()
			local s = landed_before_4660()
			assert.is_true(s.pj:get("ports.k01") ~= "serve", "set-up: 4660 is not open yet")
			local asked = s.c4:GetTime() - T0
			local mark = #s.states
			s.pw:request_off({ from = "proxy" })
			s.run(1000)
			assert.equal(0, standby_offs(s), "nothing sent to a port that is not there")
			assert.equal("SHUTTING_DOWN", s.obs(), "Turning Off while the Off waits for 4660 (E1, #47)")
			s.wait_for("OFF", 150000)
			local changes = {}
			for i = mark + 1, #s.states do
				if s.states[i].new ~= s.states[i].old then changes[#changes + 1] = s.states[i].new end
			end
			assert.same({ "SHUTTING_DOWN", "OFF" }, changes, "never On between the tries (beta 1's bounce)")
			local off = s.outcomes("off")
			assert.equal(1, #off, "one record")
			assert.equal("landed", off[1].result, tostring(off[1].reason))
			assert.is_true(off[1].detail.ok, "the OK went after the standby")
			assert.equal(1, standby_offs(s), "one standby")
			assert.equal(1, ok_frames(s), "one OK")
			local first_k01 = s.pj:count({ kind = "rx", server = "k01", cmd = "power_off" })
			assert.equal(1, first_k01)
			assert.is_true(s.c4:GetTime() - T0 - asked > 10000, "the Off waited for 4660, which opens at 58 s")
			assert.equal("standby", s.pj:get("power"))
			s.check()
		end)

		it("an Off whose 4660 never opens fails not_sent after OFF_K01_WAIT_MS, sends nothing, and says how long it waited",
			function()
			local s = landed_before_4660({ set = { ["switches.k01.enabled"] = false } })
			s.pw:request_off({ from = "proxy" })
			s.run(config.OFF_K01_WAIT_MS - 5000)
			assert.same({}, s.outcomes("off"), "still waiting")
			assert.equal("SHUTTING_DOWN", s.obs(), "Turning Off while it waits (E1)")
			s.run(15000)
			local off = s.outcomes("off")
			assert.equal(1, #off)
			assert.equal("failed", off[1].result)
			assert.equal("not_sent", off[1].reason)
			assert.equal(6, off[1].event, "Power Off Failed")
			assert.is_true(off[1].detail.waited_ms >= config.OFF_K01_WAIT_MS, "waited " .. tostring(off[1].detail.waited_ms))
			assert.equal(0, standby_offs(s), "the standby was never sent")
			assert.equal(0, ok_frames(s))
			assert.equal("ON", s.obs())
			assert.equal("on", s.pj:get("power"))
			s.run(120000)
			assert.equal(1, #s.outcomes("off"), "no second record")
			s.check()
		end)

		it("a Control4 On while the Off waits for 4660 cancels it: nothing sent, the Off's record says superseded", function()
			local s = landed_before_4660()
			s.pw:request_off({ from = "proxy" })
			s.run(1000)
			s.pw:request_on({ from = "proxy" })
			s.run(90000)
			local off = s.outcomes("off")
			assert.equal(1, #off)
			assert.equal("superseded", off[1].result)
			assert.equal(0, standby_offs(s), "no standby after the On won")
			assert.equal("ON", s.obs())
			assert.equal("on", s.pj:get("power"))
			s.check()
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

		it("the hold against the fake: the proxy ON 15 s after the first contact, Powered On at ready, one record", function()
			local s = stack({ start = "standby", report_ms = 15000,
				persist = { ["awol.identity"] = { mac = MAC, how = "arp", at = E0 - 86400 } } })
			s.pw:start("DIT_ADDING")
			s.wait_for("OFF", 30000)
			s.pw:request_on({ input = 1001, from = "proxy" })
			s.wait_for("BOOTING", 120000)
			local contact
			for _, st in ipairs(s.states) do if st.new == "BOOTING" then contact = st.at end end
			assert.same({ "OFF" }, s.proxy, "held")
			s.run(40000)
			assert.same({ "OFF", "ON" }, s.proxy)
			assert.is_true(s.proxy_at[2] >= contact + 15000)
			assert.is_true(s.proxy_at[2] <= contact + 15000 + 3000)
			assert.same({ 1 }, s.events, "Powered On at ready, never delayed")
			local on = s.outcomes("on")
			assert.equal(1, #on)
			assert.equal("landed", on[1].result)
			assert.equal(15, on[1].detail.report_s)
			assert.equal("hdmi2", s.pj:get("source"))
			assert.is_truthy(s.timing, "the Power-On Timing row's data")
			s.check()
		end)

		it("with PJLink refused the release connects to 4660 anew, and tells ON only after that", function()
			local s = stack({ start = "standby", report_ms = 40000,
				persist = { ["awol.identity"] = { mac = MAC, how = "arp", at = E0 - 86400 } } })
			s.pw:start("DIT_ADDING")
			s.wait_for("OFF", 30000)
			s.pw:request_on({ from = "proxy" })
			s.wait_for("BOOTING", 120000)
			local contact
			for _, st in ipairs(s.states) do if st.new == "BOOTING" then contact = st.at end end
			s.pj:fault("refuse", { server = "pjlink" })
			s.run(contact + 40000 - (s.c4:GetTime() - T0) - 3000)
			assert.same({ "OFF" }, s.proxy, "not yet")
			local mark = s.pj:mark("before the release")
			s.run(8000)
			assert.same({ "OFF", "ON" }, s.proxy)
			assert.is_true(s.pj:count({ kind = "accept", server = "k01", since = mark }) >= 1,
				"a connection that was opened for it, not the kept link's probe")
			assert.is_true(s.proxy_at[2] >= contact + 40000)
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

	-- #127: an update recorded "On: not sent in time" from an awol.intent no running On stood behind.
	describe("#127: awol.intent never outlives its On", function()
		local SPAN = config.WAKE_WINDOW_MS + config.BOOT_WINDOW_MS + config.INPUT_WINDOW_ON_MS + config.INPUT_HOLD_MS

		-- each brings an On into being and returns the harness with it running, queued or already over
		local KINDS = {
			["on an On projector"] = function(o)
				local x = harness(o).settled()
				x.pw:request_on({ from = "proxy" })
				return x
			end,
			["on an On projector, with an input"] = function(o)
				local x = harness(o).settled()
				x.pw:request_on({ from = "proxy", input = 1001 })
				return x
			end,
			["a wake with an input"] = function(o)
				o.start = "standby"
				local x = harness(o).settled()
				x.pw:request_on({ from = "proxy", input = 1001 })
				x.run(5000)
				return x
			end,
			["folded twice"] = function(o)
				o.start = "standby"
				local x = harness(o).settled()
				x.pw:request_on({ from = "proxy" })
				x.run(1000)
				x.pw:request_on({ from = "programming", input = 1002 })
				return x
			end,
			["landed, waiting for the Power On Delay"] = function(o)
				o.start, o.report_ms = "standby", 100000
				local x = harness(o).settled()
				x.pw:request_on({ from = "proxy", input = 1001 })
				x.wait_for("ON", 120000)
				x.run(5000)
				assert.is_truthy(x.pw.intent.landed_wait, "set-up")
				return x
			end,
			["resumed after an update"] = function(o)
				o.start = "standby"
				o.store = { ["awol.intent"] = { kind = "on", input = 1001, received = E0 - 10, deadline = E0 + 200 } }
				local x = harness(o)
				x.pw:start("DIT_UPDATING")
				x.run(12000)
				assert.equal("WAKING", x.obs(), "set-up")
				return x
			end,
			["parked behind a written Off"] = function(o)
				local x = harness(o).settled()
				x.pw:request_off({ from = "proxy" })
				x.run(1000)
				x.pw:request_on({ from = "proxy", input = 1001 })
				assert.is_truthy(x.pw.next, "set-up")
				return x
			end,
			["in the place of a waiting Off"] = function(o)
				local x = harness(o).settled()
				x.run(25000)
				x.sim.pjlink = "busy"
				x.pw:request_off({ from = "proxy" })
				x.run(30000)
				x.pw:request_on({ from = "proxy", input = 1001 })
				return x
			end,
			["failed, its late boot adopted"] = function(o)
				o.start, o.sim = "standby", { boot = { up = 200000, pj = 205000 } }
				local x = harness(o).settled()
				x.pw:request_on({ from = "proxy", input = 1001 })
				x.run(125000)
				x.wait_for("BOOTING", 150000)
				assert.is_truthy(x.pw.adopted or x.pw.adopting, "set-up")
				return x
			end,
		}
		local WAYS = {
			["left to land"] = function() end,
			["an input only accepted"] = function(x) x.inputs.result = "accepted" end,
			["a failed input"] = function(x) x.inputs.result = "failed" end,
			["an input step that never ends"] = function(x) x.inputs.apply_ms = 10 ^ 9 end,
			["a Control4 Off"] = function(x) x.pw:request_off({ from = "proxy" }) end,
			["an Off, then an On, then an Off"] = function(x)
				x.pw:request_off({ from = "proxy" })
				x.run(700)
				x.pw:request_on({ from = "proxy" })
				x.run(700)
				x.pw:request_off({ from = "proxy" })
			end,
			["the remote"] = function(x) x.sim.power = "standby" end,
			["a projector that never answers again"] = function(x) x.sim.mode = function() return "silent" end end,
			["a projector that only refuses"] = function(x) x.sim.mode = function() return "refused" end end,
			["the address cleared"] = function(x)
				x.address = nil
				x.pw:hint("address")
			end,
			["the address edited"] = function(x) x.pw:hint("address") end,
			["a held identity"] = function(x)
				x.identity.is_held = true
				x.pw:hint("identity")
			end,
			["no MAC"] = function(x) x.identity.the_mac = nil end,
		}

		it("every kind of On, ended every way, leaves none", function()
			for kind, begin in pairs(KINDS) do
				for way, ending in pairs(WAYS) do
					h = begin({})
					ending(h)
					-- an On parked behind an Off begins its own span only when the Off is over
					h.run(2 * SPAN + config.OFF_PJLINK_WAIT_MS)
					local what = kind .. ", ended by " .. way
					assert.is_nil(h.pw.intent, what)
					assert.is_nil(h.pw.next, what)
					assert.is_nil(h.store.data["awol.intent"], what)
					assert.is_nil(h.store.data["awol.off_wait"], what)
					invariants(h)
				end
			end
		end)

		it("while an On runs or is parked its intent is there to resume", function()
			for _, kind in ipairs({ "a wake with an input", "folded twice", "landed, waiting for the Power On Delay",
				"resumed after an update", "parked behind a written Off", "in the place of a waiting Off" }) do
				h = KINDS[kind]({})
				assert.is_truthy(h.store.data["awol.intent"], kind)
			end
		end)

		it("an On that ends inside its own call is never written: a set that lands after the delete would stay", function()
			-- [assumed] the order of the two in Director: PersistSetValue has a thread of its own (EC F6), and nothing
			-- says PersistDeleteValue goes through it. Here the set lands 5 ms later and the delete at once
			for name, opts in pairs({ ["already on"] = {}, ["no MAC"] = { start = "standby", mac = false } }) do
				h = harness(opts).settled()
				local clk, data = h.clk, h.store.data
				function h.store.put(_, k, v)
					local value = deep(v)
					clk.timer(5, function() data[k] = value end)
					return true
				end
				h.pw:request_on({ from = "proxy" })
				h.run(10000)
				assert.equal(1, #rec_of(h, "on"), name)
				assert.is_nil(data["awol.intent"], name)
			end
		end)

		it("an On asked for from inside the Off's own records leaves nothing behind the Off", function()
			h = harness({ start = "standby" }).settled()
			h.pw:request_on({ from = "proxy" })
			h.run(1000)
			local real = h.pw.ctx.on_outcome
			h.pw.ctx.on_outcome = function(rec)
				real(rec)
				if rec.reason == "superseded_by_off" then
					h.pw.ctx.on_outcome = real
					h.pw:request_on({ from = "programming" })
				end
			end
			h.pw:request_off({ from = "proxy" })
			assert.equal("off", h.pw:state().intent.kind)
			assert.is_nil(h.store.data["awol.intent"])
		end)
	end)

	describe("#102: a Director start while the projector is at another address", function()
		local function away(before)
			h = harness({ address_object = true, store = { ["awol.seen"] = { power = before } } })
			h.ad.moved = "10.0.2.170"
			h.sim.pjlink, h.sim.k01 = "silent", "silent"
			h.pw:start("DIT_STARTUP")
			h.run(20000)
			assert.equal("UNREACHABLE", h.obs(), "set-up: Not Answering (moved)")
			assert.same({}, h.events)
		end
		local function back()
			h.ad.moved, h.sim.pjlink, h.sim.k01 = nil, "ok", "ok"
			h.pw:hint("datagram")
			h.run(10000)
			assert.equal("ON", h.obs())
		end

		it("last seen on, or already Not Answering: on all along, no Powered On when it answers", function()
			for _, before in ipairs({ "on", "unreachable" }) do
				away(before)
				back()
				assert.same({}, h.events, before)
			end
		end)

		it("last seen off: it was turned on meanwhile, Powered On", function()
			away("off")
			back()
			assert.same({ 1 }, h.events)
		end)
	end)

	describe("#124: a waiting Off", function()
		local WAIT = config.OFF_PJLINK_WAIT_MS
		local function waiting(opts)
			h = harness(opts).settled()
			h.run(25000)
			h.sim.pjlink = "busy"
			h.pw:request_off({ from = "proxy" })
			h.run(30000)
			assert.is_true(h.pw.intent.pj_waiting, "set-up: the Off waits")
		end
		-- an Off whose 4660 refuses, its reads answered
		local function waiting_k01()
			h = harness().settled()
			h.sim.k01 = "refused"
			h.pw:request_off({ from = "proxy" })
			h.run(10000)
			assert.equal("SHUTTING_DOWN", h.obs())
			assert.is_true(h.pw.intent.k01_waiting, "set-up: the Off waits")
		end

		it("a second Off starts the wait again, and still sends one standby", function()
			waiting()
			h.run(WAIT - 60000)
			h.pw:request_off({ from = "proxy" })
			h.run(WAIT - 60000)
			assert.same({}, rec_of(h, "off"), "past the first Off's 10 minutes, inside the second's")
			h.sim.pjlink = "ok"
			h.run(60000)
			assert.equal(1, h.sim.offs)
			assert.equal(1, #rec_of(h, "off"))
			assert.equal("landed", rec_of(h, "off")[1].result)
		end)

		it("a second Off starts the wait for 4660 again too", function()
			waiting_k01()
			h.run(config.OFF_K01_WAIT_MS - 30000)
			h.pw:request_off({ from = "proxy" })
			h.run(config.OFF_K01_WAIT_MS - 30000)
			assert.same({}, rec_of(h, "off"))
			h.sim.k01 = "ok"
			h.run(60000)
			assert.equal(1, h.sim.offs)
			assert.equal("landed", rec_of(h, "off")[1].result)
		end)

		it("ending at its deadline says why and how long, as at the wait's end", function()
			waiting()
			h.pw:intent_deadline()
			local off = rec_of(h, "off")[1]
			assert.equal("no_fresh_answer", off.reason)
			assert.equal("pjlink_held", off.detail.cause)
			assert.equal(config.POWER_OFF_PATH, off.detail.path)
			assert.is_true(off.detail.waited_ms > 10000 and off.detail.waited_ms <= 30000)
		end)

		it("keeps awol.off_wait while it waits, and no awol.intent", function()
			for _, wait in ipairs({ waiting, waiting_k01 }) do
				wait()
				assert.is_truthy(h.store.data["awol.off_wait"])
				assert.is_nil(h.store.data["awol.intent"])
				assert.is_true(h.pw:state().off_waits, "Status says so")
			end
		end)

		it("clears the marker on every end", function()
			local ENDS = {
				sent = function() h.sim.pjlink, h.sim.k01 = "ok", "ok" end,
				["its wait over"] = function() end,
				["an On"] = function() h.pw:request_on({ from = "proxy" }) end,
				["the remote"] = function() h.sim.power = "standby" end,
				["the address cleared"] = function()
					h.address = nil
					h.pw:hint("address")
				end,
				["a held identity"] = function() h.identity.is_held = true end,
			}
			for _, wait in ipairs({ waiting, waiting_k01 }) do
				for name, ending in pairs(ENDS) do
					wait()
					ending()
					h.run(WAIT + 60000)
					assert.equal(1, #rec_of(h, "off"), name)
					assert.is_nil(h.store.data["awol.off_wait"], name)
					assert.is_nil(h.pw:state().off_waits, name)
				end
			end
		end)

		it("an Off that never waited writes no marker", function()
			h = harness().settled()
			h.pw:request_off({ from = "proxy" })
			h.run(60000)
			for _, p in ipairs(h.store.puts) do assert.are_not.equal("awol.off_wait", p.key) end
		end)

		it("cut off by a restart is recorded as dropped and never sent", function()
			for dit, reason in pairs({ DIT_STARTUP = "dropped_at_start", DIT_UPDATING = "expired" }) do
				waiting()
				local kept = h.store.data
				h.pw:stop()
				h = harness({ store = kept })
				h.pw:start(dit)
				local off = rec_of(h, "off")
				assert.equal(1, #off, dit)
				assert.same({ "refused", reason }, { off[1].result, off[1].reason })
				assert.is_nil(off[1].event)
				assert.is_nil(h.store.data["awol.off_wait"])
				h.run(WAIT)
				assert.equal(0, h.sim.offs, "the projector answers, and nothing is sent")
				assert.equal("ON", h.obs())
				assert.equal(1, #h.records)
			end
		end)

		it("a restart after its standby was written, before the Off lands, records no dropped Off", function()
			for dit in pairs({ DIT_STARTUP = true, DIT_UPDATING = true }) do
				waiting()
				h.sim.pjlink = "ok"
				local t = 0
				while h.sim.offs == 0 and t < 60000 do
					h.run(100)
					t = t + 100
				end
				h.run(1000)   -- the standby's reply is in
				assert.equal(1, h.sim.offs, "set-up: the standby went out")
				assert.same({}, rec_of(h, "off"), "set-up: the Off has not landed")
				local kept = h.store.data
				h.pw:stop()
				h = harness({ start = "standby", store = kept })
				h.pw:start(dit)
				h.run(60000)
				assert.same({}, rec_of(h, "off"), dit)
				assert.equal(0, h.sim.offs)
			end
		end)

		it("a marker an older build left behind for hours is cleared without a record", function()
			h = harness({ store = { ["awol.off_wait"] = { at = E0 - 7200 } } })
			h.pw:start("DIT_UPDATING")
			h.run(10000)
			assert.same({}, h.records)
			assert.is_nil(h.store.data["awol.off_wait"])
		end)

		it("a saved On beside the marker is resumed as ever", function()
			h = harness({ start = "standby", store = { ["awol.off_wait"] = { at = E0 - 5 },
				["awol.intent"] = { kind = "on", received = E0 - 3, deadline = E0 + 200 } } })
			h.pw:start("DIT_UPDATING")
			h.run(90000)
			assert.equal("ON", h.obs())
			assert.equal("landed", rec_of(h, "on")[1].result)
			assert.equal(0, h.sim.offs)
		end)

		-- item 4 is left out: on the house the stall of 2026-12-14 itself began with PJLink silent, and a PJLink app
		-- that restarts refuses for a moment (docs/edge-cases-projector.md P17)
		it("PJLink silent or refusing for a moment is no sign of the remote: the Off still goes (#55)", function()
			for _, mode in ipairs({ "silent", "refused" }) do
				waiting()
				h.sim.pjlink = mode
				h.run(4000)
				h.sim.pjlink = "ok"
				h.run(60000)
				assert.equal(1, h.sim.offs, mode)
				assert.equal("landed", rec_of(h, "off")[1].result, mode)
			end
		end)
	end)
end)
