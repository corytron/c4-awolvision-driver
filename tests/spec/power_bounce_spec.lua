-- The power-state bounce of #47 (docs/projector-driver-design.md §10, E1), reproduced with the house timeline
-- against the Lua fake projector (tests/helpers/fake_projector.lua) through the real transport, queue, identity,
-- inputs, picture, store and Wake-on-LAN modules in the fake runtime (tests/helpers/fake_c4.lua). The fake's settled
-- timeline (2026-12-03): after Wake-on-LAN the network is up at 18 s, PJLink answers at 42 s and 4660 at 58 s; the
-- 4660 Power_Off raises the power-off dialog, whose OK turns the unit off 4 s later.
--
-- What beta 1 did (build 45, read from the house log on 2026-12-04): an Off during a wake set Off, the projector came
-- up anyway (the Wake-on-LAN was out), the boot was timed "from the first answer (turned on outside Control4)", went
-- Starting and On, and then the Off met a 4660 port that was not open yet; each refused connect set On again
-- ("off_not_sent") and the wait for 4660 tried again POLL_TRANSITION_MS later: Turning Off and On alternated every 2 s
-- until 4660 opened. An Off 3 s after an On had landed did the same.
--
-- E1: from the Off until it lands, Power State reads only Turning Off and then Off. A read that the projector is on
-- during an off already running is evidence for the off sequence and never sets On; an Off that cancels a wake after
-- the Wake-on-LAN went out finishes the off as soon as the projector can take it, through the normal off path (the
-- standby, then OK on the dialog), with no "turned on outside Control4". Fake time only; placeholders only.

local fake = require("helpers.fake_c4")
local FP = require("helpers.fake_projector")
local tcp_tx = require("common.tcp_tx")
local md5 = require("common.md5")
local config = require("projector.config")
local power = require("projector.power")
local wol = require("projector.wol")
local transport = require("projector.transport")
local queue = require("projector.queue")
local identity = require("projector.identity")
local inputs = require("projector.inputs")
local picture = require("projector.picture")
local store = require("projector.store")

local MAC = "00:00:5e:00:53:01"
local HOST = "10.0.2.160"
local T0 = 1000000
local E0 = 1764700000

local function deep(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = deep(x) end
	return out
end

-- The objects the driver builds at late init, wired as v1 §4.7 says (as power_spec.lua's part 2 does): every
-- exchange result to power, inputs and picture, then to the job's done.
local function stack(opts)
	opts = opts or {}
	local c4, env = fake.install_c4()
	local s = { c4 = c4, env = env, states = {}, records = {}, proxy = {}, events = {}, errors = {}, timings = {},
		results = {} }
	s.pj = FP.new({ profile = "ltv3500pro", start = opts.start or "on", set = opts.set, host = HOST,
		controller = "10.0.2.10" }):attach(fake)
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
	local tx = tcp_tx.new({ client = function() return c4:CreateTCPClient() end, timer = timer, now = now, log = log,
		config = cfg })
	s.tr = transport.new({ now = now, timer = timer, log = log, config = cfg, tx = tx, address = address,
		password = function() return "" end, md5 = md5.hex or md5.sumhexa or nop, on_health = nop })
	s.id = identity.new({ log = log, epoch = epoch, timer = timer, config = cfg, store = s.store,
		arp = function() return c4:GetDeviceMAC(6001) end, override = function() return "" end,
		search = function() return false end, listening = function() return false end, on_change = nop,
		address = address })
	local pw, ins, pic
	s.q = queue.new({ now = now, timer = timer, log = log, config = cfg, transport = s.tr, identity = s.id,
		on_result = function(_, r)
			s.results[#s.results + 1] = r
			if pw then pw:note(r) end
			if ins then ins:note(r) end
			if pic then pic:note(r) end
		end })
	ins = inputs.new({ now = now, epoch = epoch, timer = timer, log = log, config = cfg, queue = s.q, on_input = nop,
		on_outcome = record })
	pic = picture.new({ now = now, epoch = epoch, timer = timer, log = log, config = cfg, queue = s.q,
		on_outcome = record, on_blank = nop })
	s.wol = wol.new({ now = now, timer = timer, log = log, config = cfg,
		send = function(mac, port) c4:SendWOL(mac, port) end })
	pw = power.new({ now = now, epoch = epoch, timer = timer, log = log, config = cfg, queue = s.q, transport = s.tr,
		wol = s.wol, identity = s.id, inputs = ins, picture = pic, store = s.store, address = address,
		delays = { report_ms = function() return opts.report_ms or 0 end, input_ms = function() return 0 end },
		on_timing = function(list, kind) s.timings[#s.timings + 1] = { list = list, kind = kind } end,
		on_state = function(new, old, why)
			s.states[#s.states + 1] = { new = new, old = old, why = why, at = c4:GetTime() - T0 }
			if why.proxy then s.proxy[#s.proxy + 1] = why.proxy end
			for _, e in ipairs(why.events or {}) do s.events[#s.events + 1] = e end
		end,
		on_outcome = function(r)
			record(r)
			if r.event then s.events[#s.events + 1] = r.event end
		end })
	s.pw = pw
	function s.t() return c4:GetTime() - T0 end
	function s.run(ms)
		while ms > 0 do
			c4.advance(math.min(500, ms))
			ms = ms - 500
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
	-- the records of Control4 commands (`cmd` "on" or "off"), outside changes left out
	function s.outcomes(cmd)
		local out = {}
		for _, r in ipairs(s.records) do
			if r.from ~= "outside" and (cmd == nil or r.cmd == cmd) then out[#out + 1] = r end
		end
		return out
	end
	function s.outside()
		local out = {}
		for _, r in ipairs(s.records) do if r.from == "outside" then out[#out + 1] = r end end
		return out
	end
	-- run until `cmd` has `n` records, at most max ms
	function s.until_records(cmd, n, max)
		local t = 0
		while #s.outcomes(cmd) < n and t < (max or 400000) do
			s.run(500)
			t = t + 500
		end
		assert.equal(n, #s.outcomes(cmd), cmd .. " records")
	end
	-- Control4's commands, each with the place in the state trail where it came (for check_e1)
	s.cmds = {}
	function s.on(input)
		s.cmds[#s.cmds + 1] = { kind = "on", at = #s.states }
		pw:request_on({ input = input, from = "proxy" })
	end
	function s.off()
		s.cmds[#s.cmds + 1] = { kind = "off", at = #s.states }
		pw:request_off({ from = "proxy" })
	end
	-- a mark in the state trail: the trail's changes after it, in order
	function s.mark() return #s.states end
	function s.trail(from)
		local out = {}
		for i = from + 1, #s.states do
			local st = s.states[i]
			if st.new ~= st.old then out[#out + 1] = st.new end
		end
		return out
	end
	function s.check()
		assert.same({}, s.errors, "no error logged")
		for i = 2, #s.proxy do assert.is_true(s.proxy[i] ~= s.proxy[i - 1], "the proxy never told twice in a row") end
		assert.equal(0, s.pj:count({ kind = "rx", verdict = "unmatched" }), "4660 never merges two frames (AC5)")
	end
	return s
end

local function standby_stack(opts)
	opts = opts or {}
	opts.start = opts.start or "standby"
	opts.persist = { ["awol.identity"] = { mac = MAC, how = "arp", at = E0 - 86400 } }
	return stack(opts)
end

-- The fake's settled timeline: 4660 accepts 58 s after the wake; an off by the standby and the OK lands about 19.5 s
-- after the frame (the OK at 1 s, the unit off 4 s later, the ports refused 5 s, CONFIRM_SILENCE_MS).
local K01_OPEN_MS, OFF_MS = 58000, 21000

local function standby_offs(s) return s.pj:count({ kind = "rx", server = "k01", cmd = "power_off" }) end
local function ok_frames(s) return s.pj:count({ kind = "rx", server = "k01", cmd = "key_enter" }) end
local function wakes(s) return s.pj:count({ kind = "exec", action = "power:resume" }) end

local function has(list, x)
	for _, v in ipairs(list) do if v == x then return true end end
	return false
end

-- E1: the changes of Power State from `from` on are Turning Off (once) and then Off, and nothing else.
local function only_turning_off(s, from, why)
	local trail = s.trail(from)
	assert.same({ "SHUTTING_DOWN", "OFF" }, trail, (why or "") .. ": " .. table.concat(trail, ","))
end

-- E1 for every Off a spec sent with s.off(): from the Off to the next command (or the end), Power State changes only
-- to Turning Off and then to Off, never back (no bounce), and never to On, Starting, Waking or Unknown.
local ALLOWED = { ["SHUTTING_DOWN,OFF"] = true, ["SHUTTING_DOWN"] = true, ["OFF"] = true, [""] = true }
local function check_e1(s)
	for i, c in ipairs(s.cmds) do
		if c.kind == "off" then
			local stop = s.cmds[i + 1] and s.cmds[i + 1].at or #s.states
			local trail = {}
			for k = c.at + 1, stop do
				local st = s.states[k]
				if st.new ~= st.old then trail[#trail + 1] = st.new end
			end
			local text = table.concat(trail, ",")
			assert.is_true(ALLOWED[text] == true, "Off #" .. i .. ": Power State went " .. text)
		end
	end
end

-- No "turned on outside Control4" of any kind: no outside record, no event 3 (Turned On Outside Control4), and no
-- Power-On Timing row timed "from the first answer" (texts_timing's "turned on outside Control4").
local function nothing_outside(s, from_timing)
	assert.same({}, s.outside(), "no outside record")
	assert.is_false(has(s.events, 3), "no Turned On Outside Control4")
	for i = (from_timing or 0) + 1, #s.timings do
		assert.is_true(s.timings[i].kind ~= "first_answer", "the boot is never timed as one turned on outside Control4")
	end
end

-- The wake of an On from standby, to the moment `at_ms` after the On (the Wake-on-LAN is out at 0).
local function waking(at_ms, opts)
	local s = standby_stack(opts)
	s.pw:start("DIT_ADDING")
	s.wait_for("OFF", 30000)
	s.on_at = s.t()
	s.on(1001)
	assert.equal("WAKING", s.obs())
	assert.is_true(s.pj:count({ kind = "wol" }) > 0, "the Wake-on-LAN went out")
	s.run(at_ms)
	return s
end

-- An On from standby that has landed (PJLink at 42 s, the input at about 45 s; 4660 still closed until 58 s).
local function landed(opts)
	local s = standby_stack(opts)
	s.pw:start("DIT_ADDING")
	s.wait_for("OFF", 30000)
	s.on_at = s.t()
	s.on(1001)
	s.until_records("on", 1, 120000)
	assert.equal("landed", s.outcomes("on")[1].result)
	assert.equal("ON", s.obs())
	return s
end

describe("#47: the power-state bounce (E1)", function()
	describe("the house timeline", function()
		it("an Off during a Wake-on-LAN wake: Turning Off until Off, the standby and OK once the projector can take "
			.. "them, nothing turned on outside Control4", function()
			local s = waking(20000)
			assert.equal("WAKING", s.obs(), "set-up: still waking 20 s in")
			local mark, timing = s.mark(), #s.timings
			s.off()
			assert.equal("SHUTTING_DOWN", s.obs(), "Turning Off at the Off")
			assert.is_false(s.wol:running(), "the burst stops")
			s.until_records("off", 1, 200000)
			local off = s.outcomes("off")[1]
			assert.equal("landed", off.result, tostring(off.reason))
			assert.equal("silence", off.reason)
			assert.is_true(off.detail.ok, "the OK on the dialog")
			only_turning_off(s, mark, "from the Off to its landing")
			nothing_outside(s, timing)
			assert.equal(1, wakes(s), "one boot: the one the Wake-on-LAN started")
			assert.equal(1, standby_offs(s), "one standby")
			assert.equal(1, ok_frames(s), "one OK")
			assert.equal("superseded", s.outcomes("on")[1].result)
			assert.same({}, s.events, "the projector was never On: no Powered On, no Powered Off")
			assert.same({ "OFF" }, s.proxy, "Control4 is never told ON")
			-- the standby is a 4660 frame and 4660 opens 58 s after the wake: the off lands an off's time after that (about
			-- 20 s on the fake, 18 s on the unit), the wait for 4660 trying every POLL_TRANSITION_MS (the house: 52 s)
			local landed_at = s.t()
			assert.is_true(landed_at - s.on_at <= K01_OPEN_MS + config.POLL_TRANSITION_MS + OFF_MS,
				"landed " .. (landed_at - s.on_at) .. " ms after the wake")
			assert.is_true(landed_at - s.on_at >= K01_OPEN_MS, "not before 4660 could take the standby")
			s.run(120000)
			assert.equal("OFF", s.obs())
			assert.equal("standby", s.pj:get("power"))
			assert.equal(1, #s.outcomes("off"), "one record")
			check_e1(s)
			s.check()
		end)

		it("an Off 3 s after an On landed: Turning Off until Off, never On while 4660 is not open yet", function()
			local s = landed()
			assert.is_true(s.pj:get("ports.k01") ~= "serve", "set-up: 4660 is not open yet")
			s.run(3000)
			local mark = s.mark()
			local asked = s.t()
			s.off()
			s.until_records("off", 1, 200000)
			local off = s.outcomes("off")[1]
			assert.equal("landed", off.result, tostring(off.reason))
			only_turning_off(s, mark, "from the Off to its landing")
			assert.equal(1, standby_offs(s), "one standby, once 4660 was there")
			assert.equal(1, ok_frames(s))
			assert.same({ 1, 2 }, s.events, "Powered On at the On's ready, Powered Off at the landing")
			assert.same({ "OFF", "ON", "OFF" }, s.proxy)
			assert.is_true(s.t() - s.on_at <= K01_OPEN_MS + config.POLL_TRANSITION_MS + OFF_MS,
				"landed " .. (s.t() - asked) .. " ms after the Off: by 4660's time plus an off's (the house: 25 s)")
			check_e1(s)
			s.check()
		end)

		it("an Off from steady On is unchanged: Turning Off, then Off about 18 s later", function()
			local s = stack()
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			s.run(60000)
			local mark = s.mark()
			s.off()
			s.until_records("off", 1, 90000)
			local off = s.outcomes("off")[1]
			assert.equal("landed", off.result)
			assert.is_true(off.ms >= 15000 and off.ms <= 21000, "off after " .. off.ms .. " ms: about 18 s")
			only_turning_off(s, mark)
			assert.equal(1, standby_offs(s))
			check_e1(s)
			s.check()
		end)
	end)

	describe("an Off during a wake", function()
		for _, at in ipairs({ 0, 1000, 20000, 35000 }) do
			it(string.format("Wake-on-LAN out, the Off %d s later: Turning Off and then Off, one standby and one OK once "
				.. "the boot is ready, nothing outside Control4", at / 1000), function()
				local s = waking(at)
				local timing = #s.timings
				s.off()
				assert.equal("SHUTTING_DOWN", s.obs())
				s.until_records("off", 1, 200000)
				assert.equal("landed", s.outcomes("off")[1].result, tostring(s.outcomes("off")[1].reason))
				nothing_outside(s, timing)
				assert.same({}, s.events, "never On")
				assert.same({ "OFF" }, s.proxy, "never told ON")
				assert.equal(1, wakes(s))
				assert.equal(1, standby_offs(s))
				assert.equal(1, ok_frames(s))
				assert.is_true(s.t() - s.on_at <= K01_OPEN_MS + config.POLL_TRANSITION_MS + OFF_MS,
					"landed " .. (s.t() - s.on_at) .. " ms after the wake")
				s.run(120000)
				assert.equal("standby", s.pj:get("power"))
				assert.equal(1, #s.outcomes("off"))
				check_e1(s)
				s.check()
			end)
		end

		it("the Off before the Wake-on-LAN (an On waiting for the first read at a start): no magic packet, landed already "
			.. "off", function()
			local s = standby_stack()
			s.pw:start("DIT_ADDING")
			s.on(1001)
			s.off()
			s.until_records("off", 1, 60000)
			assert.equal(0, s.pj:count({ kind = "wol" }), "nothing woke the projector")
			assert.equal("superseded", s.outcomes("on")[1].result)
			local off = s.outcomes("off")[1]
			assert.equal("landed", off.result)
			assert.equal("already_off", off.reason)
			assert.equal("OFF", s.obs())
			s.run(120000)
			assert.equal(0, wakes(s))
			assert.equal(0, standby_offs(s))
			check_e1(s)
			s.check()
		end)

		it("the same with the projector found on: Turning Off at the first answer, never On, one standby", function()
			local s = stack()
			s.pw:start("DIT_ADDING")
			s.on(1001)
			s.off()
			s.until_records("off", 1, 90000)
			assert.equal("landed", s.outcomes("off")[1].result)
			assert.same({ "SHUTTING_DOWN", "OFF" }, s.trail(0))
			assert.equal(0, s.pj:count({ kind = "wol" }))
			assert.equal(1, standby_offs(s))
			nothing_outside(s)
			check_e1(s)
			s.check()
		end)

		it("the Off before the Wake-on-LAN (an On held behind a shutdown that was written): the On never wakes it",
			function()
			local s = stack()
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			s.off()
			s.run(1000)
			assert.equal(1, standby_offs(s), "set-up: the standby is written")
			s.on(1002)
			assert.is_true(s.pw:state().will_wake)
			s.off()
			assert.is_false(s.pw:state().will_wake)
			s.until_records("off", 1, 90000)
			s.run(60000)
			assert.equal("OFF", s.obs())
			assert.equal(0, s.pj:count({ kind = "wol" }), "no magic packet")
			assert.equal("superseded", s.outcomes("on")[1].result)
			assert.equal("landed", s.outcomes("off")[1].result)
			assert.equal(1, #s.outcomes("off"), "the second Off folded into the first")
			assert.equal(1, standby_offs(s))
			check_e1(s)
			s.check()
		end)

		it("an Off during the boot (Starting, before ready): Turning Off, the standby only once ready", function()
			local s = waking(0, { cfg = { BOOT_SETTLE_MS = 6000 } })
			s.wait_for("BOOTING", 120000)
			local timing = #s.timings
			s.off()
			assert.equal("SHUTTING_DOWN", s.obs())
			s.run(3000)
			assert.equal(0, standby_offs(s), "nothing sent before ready")
			s.until_records("off", 1, 200000)
			assert.equal("landed", s.outcomes("off")[1].result)
			assert.same({}, s.events, "never On")
			nothing_outside(s, timing)
			assert.equal(1, standby_offs(s))
			check_e1(s)
			s.check()
		end)
	end)

	describe("an Off right after an On", function()
		it("at the On's landing: Turning Off until Off, the standby once 4660 opens", function()
			local s = landed()
			s.off()
			s.until_records("off", 1, 200000)
			assert.equal("landed", s.outcomes("off")[1].result)
			assert.equal(1, standby_offs(s))
			assert.same({ 1, 2 }, s.events)
			check_e1(s)
			s.check()
		end)

		it("3 s after it landed on the shutdown path (PJLink POWR 0): no wait for 4660, Turning Off and then Off", function()
			local s = landed({ cfg = { POWER_OFF_PATH = "shutdown" } })
			s.run(3000)
			s.off()
			s.until_records("off", 1, 120000)
			local off = s.outcomes("off")[1]
			assert.equal("landed", off.result)
			assert.equal(1, s.pj:count({ kind = "rx", cmd = "POWR 0" }))
			assert.equal(0, standby_offs(s))
			check_e1(s)
			s.check()
		end)
	end)

	describe("what Turning Off keeps", function()
		it("a projector that goes off by itself while the Off waits for 4660 lands the Off already off, nothing sent",
			function()
			local s = landed()
			local mark = s.mark()
			s.off()
			s.run(3000)
			assert.equal("SHUTTING_DOWN", s.obs())
			s.pj:event("mains_off")
			s.until_records("off", 1, 60000)
			local off = s.outcomes("off")[1]
			assert.equal("landed", off.result)
			assert.equal("already_off", off.reason)
			assert.same({ "SHUTTING_DOWN", "OFF" }, s.trail(mark))
			assert.equal(0, standby_offs(s))
			check_e1(s)
			s.check()
		end)

		it("awol.seen: a Turning Off that was never On is kept as off, one from On as on (a restart in it, section 3.11)",
			function()
			local s = waking(20000)
			s.off()
			s.run(30000)
			assert.equal("SHUTTING_DOWN", s.obs())
			assert.equal("off", s.store:get("awol.seen").power, "the cancelled wake's boot was never ready")
			s.until_records("off", 1, 200000)
			assert.equal("off", s.store:get("awol.seen").power)
			s = stack()
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			s.off()
			s.run(500)
			assert.equal("SHUTTING_DOWN", s.obs())
			assert.equal("on", s.store:get("awol.seen").power, "last seen ready")
			s.check()
		end)
	end)

	describe("a standby that cannot be sent", function()
		local function power_off_jobs(s)
			local n = 0
			for _, r in ipairs(s.results) do if r.op == "power_off" then n = n + 1 end end
			return n
		end

		-- Steady On with 4660 broken by `fault` from the start (no kept link: every standby is a new connect) while
		-- PJLink answers, then an Off.
		local function broken_k01(fault, cfg)
			local s = stack({ cfg = cfg })
			s.pj:fault(fault, { server = "k01" })
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			s.run(60000)
			assert.equal("ON", s.obs(), "set-up: PJLink answers")
			local mark = s.mark()
			s.off()
			return s, mark
		end

		-- The standby's own connect times out while PJLink keeps answering: that silence is the failed connect's, not the
		-- projector going quiet. Two attempts and not_sent, as beta 1 did; never a retry until the Off's deadline.
		it("a 4660 that times out while PJLink answers: not_sent after two attempts, Turning Off and back to On",
			function()
			local s, mark = broken_k01("blackhole")
			s.until_records("off", 1, 60000)
			local off = s.outcomes("off")[1]
			assert.equal("failed", off.result)
			assert.equal("not_sent", off.reason, "never no_fresh_answer: PJLink answered throughout")
			assert.equal("connect_timeout", off.detail.outcome)
			assert.equal(6, off.event, "Power Off Failed")
			assert.is_true(off.ms <= 15000, "failed after " .. off.ms .. " ms: two connects, not the Off's deadline")
			assert.equal(2, power_off_jobs(s), "two attempts")
			assert.same({ "SHUTTING_DOWN", "ON" }, s.trail(mark))
			s.run(120000)
			assert.equal(2, power_off_jobs(s), "nothing more after the record")
			assert.equal(1, #s.outcomes("off"))
			assert.equal("ON", s.obs())
			assert.equal("on", s.pj:get("power"))
			s.check()
		end)

		it("a refused 4660 with STANDBY_LOOKS refused: not_sent once OFF_K01_WAIT_MS is spent, then nothing more",
			function()
			local s, mark = broken_k01("refuse", { STANDBY_LOOKS = "refused" })
			s.until_records("off", 1, config.OFF_K01_WAIT_MS + 30000)
			local off = s.outcomes("off")[1]
			assert.equal("failed", off.result)
			assert.equal("not_sent", off.reason)
			assert.is_true(off.detail.waited_ms >= config.OFF_K01_WAIT_MS, "waited " .. tostring(off.detail.waited_ms))
			assert.is_true(off.ms <= config.OFF_K01_WAIT_MS + 10000, "failed after " .. off.ms .. " ms")
			assert.same({ "SHUTTING_DOWN", "ON" }, s.trail(mark))
			local jobs = power_off_jobs(s)
			s.run(120000)
			assert.equal(jobs, power_off_jobs(s), "nothing more after the record")
			assert.equal(0, standby_offs(s))
			assert.equal("on", s.pj:get("power"))
			s.check()
		end)

		it("a projector that goes quiet while the standby's connect times out lands the Off already off", function()
			local s, mark = broken_k01("blackhole")
			s.run(1000)
			s.pj:event("mains_off")
			s.until_records("off", 1, 120000)
			local off = s.outcomes("off")[1]
			assert.equal("landed", off.result, tostring(off.reason))
			assert.equal("already_off", off.reason)
			assert.same({ "SHUTTING_DOWN", "OFF" }, s.trail(mark))
			s.check()
		end)
	end)

	-- The wake window ends with no answer and the On fails (no_answer); a boot within LATE_ADOPT_MS after that is still
	-- the driver's own Wake-on-LAN's (§6.1's late adoption). An Off in that window is the last command: it stays open to
	-- the window's end, turns such a boot off once it is ready (EC R6: never left on after a Room Off, R8: the last
	-- command wins) and reports nothing outside; with no boot it lands stayed_off when the window ends.
	describe("an Off after a failed wake, inside the late window", function()
		local function failed_wake(set)
			local s = standby_stack({ set = set })
			s.pw:start("DIT_ADDING")
			s.wait_for("OFF", 30000)
			-- PJLink answers about 126 s after the wake, past the window (with no Wake-on-LAN taken, no boot at all)
			if not set then s.pj:fault("slow_boot", { factor = 3 }) end
			s.on_at = s.t()
			s.on(1001)
			s.until_records("on", 1, config.WAKE_WINDOW_MS + 10000)
			local on = s.outcomes("on")[1]
			assert.equal("failed", on.result, "set-up: the wake window ended with no answer")
			assert.equal("no_answer", on.reason)
			assert.equal("OFF", s.obs())
			s.run(s.on_at + config.WAKE_WINDOW_MS + 2000 - s.t())
			return s
		end

		it("an Off inside the late window is EC R9's one read: landed already off, and a later boot is left alone",
			function()
			local s = failed_wake({ ["switches.wol.from_standby"] = false })
			s.off()
			s.run(5000)
			local off = s.outcomes("off")
			assert.equal(1, #off, "one silent read lands the Off at once")
			assert.equal("landed", off[1].result)
			assert.equal("already_off", off[1].reason)
			-- a boot started with the projector's own remote minutes later is not the Off's to turn off
			s.run(60000)
			s.pj:key("power")
			s.run(120000)
			assert.equal(0, standby_offs(s), "no standby sent for a boot after the Off landed")
			assert.equal(1, #s.outcomes("off"))
			s.check()
		end)

		it("an Off after the late window: EC R9's one read, landed already off at once", function()
			local s = failed_wake({ ["switches.wol.from_standby"] = false })
			s.run(config.LATE_ADOPT_MS + 5000)
			s.off()
			s.until_records("off", 1, 15000)
			local off = s.outcomes("off")[1]
			assert.equal("landed", off.result)
			assert.equal("already_off", off.reason)
			assert.is_true(off.ms <= 10000, "at its read, " .. off.ms .. " ms")
			s.check()
		end)
	end)

	describe("an On during an off", function()
		it("while the boot of the cancelled wake is awaited: the On takes the boot over and lands, nothing sent to turn it "
			.. "off", function()
			local s = waking(20000)
			s.off()
			s.run(5000)
			assert.equal("SHUTTING_DOWN", s.obs())
			local mark = s.mark()
			s.on(1002)
			assert.equal("WAKING", s.obs(), "woken again: the boot is the On's")
			s.until_records("on", 2, 150000)
			s.run(10000)
			local on = s.outcomes("on")
			assert.equal("superseded", on[1].result)
			assert.equal("landed", on[2].result, tostring(on[2].reason))
			assert.equal("superseded", s.outcomes("off")[1].result)
			assert.equal("ON", s.obs())
			local trail = s.trail(mark)
			assert.equal("ON", trail[#trail])
			assert.is_false(has(trail, "SHUTTING_DOWN"), "no Turning Off after the On")
			assert.equal(0, standby_offs(s))
			assert.equal(1, wakes(s), "one boot")
			assert.equal("hdmi3", s.pj:get("source"))
			assert.same({ 1 }, s.events, "Powered On at ready")
			nothing_outside(s)
			check_e1(s)
			s.check()
		end)

		it("while the Off waits for 4660: back to On at the On, the Off superseded, nothing sent", function()
			local s = landed()
			local mark = s.mark()
			s.off()
			s.run(1000)
			assert.equal("SHUTTING_DOWN", s.obs())
			s.on()
			assert.same({ "SHUTTING_DOWN", "ON" }, s.trail(mark))
			s.run(90000)
			assert.equal("superseded", s.outcomes("off")[1].result)
			assert.equal(0, standby_offs(s))
			assert.equal("ON", s.obs())
			assert.same({ 1 }, s.events, "no second Powered On: it was On")
			check_e1(s)
			s.check()
		end)

		it("while the standby is written: Turning Off, Off, then the wake", function()
			local s = stack()
			s.pw:start("DIT_ADDING")
			s.wait_for("ON", 20000)
			local mark = s.mark()
			s.off()
			s.run(600)
			s.on(1002)
			s.until_records("on", 1, 200000)
			s.run(10000)
			assert.same({ "SHUTTING_DOWN", "OFF", "WAKING", "BOOTING", "ON" }, s.trail(mark))
			assert.equal("landed", s.outcomes("off")[1].result)
			assert.equal("landed", s.outcomes("on")[1].result)
			check_e1(s)
			s.check()
		end)
	end)

	describe("repeated toggles", function()
		it("On, Off, On, Off 5 s apart during a wake: the last Off wins, Turning Off and then Off after each Off", function()
			local s = waking(5000)
			s.off()
			s.run(5000)
			s.on(1001)
			s.run(5000)
			s.off()
			s.until_records("off", 2, 200000)
			s.run(60000)
			local off = s.outcomes("off")
			assert.equal("superseded", off[1].result)
			assert.equal("landed", off[2].result)
			assert.equal("OFF", s.obs())
			assert.equal(1, standby_offs(s), "one standby")
			assert.equal(1, wakes(s), "one boot")
			assert.equal("standby", s.pj:get("power"))
			assert.same({}, s.events)
			nothing_outside(s)
			check_e1(s)
			s.check()
		end)

		it("Off, On, Off a second apart after an On landed: one standby, the last Off lands", function()
			local s = landed()
			s.off()
			s.run(1000)
			s.on(1002)
			s.run(1000)
			s.off()
			s.until_records("off", 2, 200000)
			s.run(60000)
			local off = s.outcomes("off")
			assert.equal("superseded", off[1].result)
			assert.equal("landed", off[2].result)
			assert.equal(1, standby_offs(s))
			assert.equal("standby", s.pj:get("power"))
			assert.same({ 1, 2 }, s.events)
			check_e1(s)
			s.check()
		end)

		for _, from in ipairs({ "steady On", "an On that landed before 4660 opened" }) do
			it("eleven commands half a second apart from " .. from .. ", ending with an Off: one standby, never a bounce",
				function()
				local s
				if from == "steady On" then
					s = stack()
					s.pw:start("DIT_ADDING")
					s.wait_for("ON", 20000)
					s.run(30000)
				else
					s = landed()
				end
				local ons = #s.outcomes("on")
				for i = 1, 11 do
					if i % 2 == 1 then s.off() else s.on() end
					s.run(500)
				end
				local t = 0
				while (s.obs() ~= "OFF" or #s.outcomes("on") < ons + 5) and t < 200000 do
					s.run(500)
					t = t + 500
				end
				s.run(60000)
				assert.equal("OFF", s.obs())
				assert.equal("standby", s.pj:get("power"))
				assert.equal(1, standby_offs(s), "one standby: never the toggle twice")
				local off = s.outcomes("off")
				assert.equal("landed", off[#off].result, "the last Off lands")
				for i = 1, #off - 1 do assert.equal("superseded", off[i].result) end
				local on = s.outcomes("on")
				assert.equal(ons + 5, #on, "one record per On")
				for i = ons + 1, #on do   -- superseded by the next Off, or landed at once (already on) before it came
					assert.is_true(on[i].result == "superseded" or on[i].result == "landed", on[i].result)
				end
				check_e1(s)
				s.check()
			end)
		end
	end)
end)

-- §12 H3 (#55, #61): on the house the unblank at ready met a PJLink resting behind a held session ("picture: blank
-- Off failed: pjlink_held", 18:47:55), an Off came a second later, and nothing ever tried the unblank again. Now the
-- unblank waits for PJLink, at most BOOT_WINDOW_MS, after the input step, and runs once while the power-on stands.
describe("§12 H3: the unblank deferred while PJLink is held at ready", function()
	-- An On from standby with the picture blanked (the projector stores 11); another client holds the PJLink thread
	-- for hold_s from the moment PJLink serves, so ready comes through 4660 (readiness rule (c)) while PJLink rests.
	local function held_boot(hold_s)
		local s = standby_stack({ set = { ["switches.pjlink.avmt_initial"] = "11" } })
		s.pw:start("DIT_ADDING")
		s.wait_for("OFF", 30000)
		s.on_at = s.t()
		s.on(1001)
		local t = 0
		while s.pj:get("ports.pjlink") ~= "serve" and t < 120000 do
			s.run(500)
			t = t + 500
		end
		assert.equal("serve", s.pj:get("ports.pjlink"), "set-up: PJLink serves")
		s.pj:fault("holder", { server = "pjlink", count = 1, params = { hold_s = hold_s } })
		s.wait_for("ON", 120000)
		s.ready_at = s.t()
		assert.equal("resting", s.tr:health("pjlink").state, "set-up: ready while PJLink rests behind the holder")
		return s
	end

	local function avmt(s, cmd) return s.pj:count({ kind = "rx", server = "pjlink", cmd = cmd }) end

	it("PJLink free within 120 s: the input lands over 4660 first, then one AVMT ? and one AVMT 10 with its read-back",
		function()
		local s = held_boot(30)
		assert.equal(0, avmt(s, "AVMT ?"), "nothing read at ready: PJLink rests")
		s.run(150000)
		assert.equal(1, avmt(s, "AVMT 10"), "one unblank")
		assert.equal(2, avmt(s, "AVMT ?"), "its read, and the set's read-back")
		assert.equal("10", s.pj:get("avmt_stored"), "the picture is shown again")
		local on = s.outcomes("on")[1]
		assert.is_truthy(on, "the On has its record")
		-- the deferred pair comes after the input step and within BOOT_WINDOW_MS of ready (PTA5, as amended by H3)
		local first_avmt, last_input
		for _, e in ipairs(s.pj:log({ kind = "rx" })) do
			if e.server == "pjlink" and tostring(e.cmd):find("^AVMT") then
				first_avmt = first_avmt or e
			elseif e.server == "k01" and tostring(e.cmd):find("^input") then
				last_input = e
			end
		end
		assert.is_truthy(first_avmt)
		assert.is_truthy(last_input, "the input went over 4660")
		assert.is_true(first_avmt.seq > last_input.seq, "the unblank after the input step")
		s.check()
	end)

	it("the house at 18:47: ready while held, an Off 1 s later: no AVMT set ever, the Off lands", function()
		local s = held_boot(30)
		s.run(1000)
		s.off()
		s.until_records("off", 1, 200000)
		assert.equal("landed", s.outcomes("off")[1].result)
		s.run(200000)
		assert.equal(0, avmt(s, "AVMT 10"), "no unblank after the Off")
		assert.equal("11", s.pj:get("avmt_stored"))
		check_e1(s)
		s.check()
	end)

	it("an Off outside Control4 during the deferral: no AVMT set ever", function()
		local s = held_boot(30)
		s.run(5000)
		s.pj:set("power", "standby")
		s.run(200000)
		assert.equal("OFF", s.obs())
		assert.equal(0, avmt(s, "AVMT 10"))
		s.check()
	end)

	it("PJLink held past 120 s: the deferral is dropped, and nothing is set when PJLink answers later", function()
		local s = held_boot(150)
		s.run(400000)
		assert.equal("ok", s.tr:health("pjlink").state, "PJLink answers in the end")
		assert.equal(0, avmt(s, "AVMT 10"), "an unblank hours later could undo another client's AVMT 11")
		s.check()
	end)
end)
