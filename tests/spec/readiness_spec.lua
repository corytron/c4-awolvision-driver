-- projector/readiness.lua: the ready rule and the stage recorder (docs/v1-design.md §4.20, §6.1, decisions
-- V33 and V41; docs/power-timing-design.md §4.2, §4.3, §10.3, §10.7; PTA3). Pure: no fake runtime, no timer,
-- no clock; every time is a number the spec passes in. `decide` is pinned branch by branch and at every
-- boundary (the millisecond before and after each limit), then the recorder: first mark wins, reset, clear.
--
-- The cases do not read config.lua's values. They run on DEFAULT below, a literal table of the defaults the
-- contract names, so the settling PR (V41 raising BOOT_SETTLE_MS, PTH2 switching TVAPP_EVIDENCE on) turns red
-- one canary case and not sixty; the cases that must see the real config set it themselves (`with_config`)
-- and put it back.

local readiness = require("projector.readiness")
local config = require("projector.config")

local NAN = 0 / 0

local T0 = 1000000 -- the first contact, in the caller's milliseconds

-- Facts of a boot, `dt` ms after the first contact; `over` changes or removes fields.
local function facts(dt, over)
	local f = { now = T0 + dt, first_up = T0, last_pj_answer = nil, tv_run = 0, pj_unusable = false, k01_up = false }
	for k, v in pairs(over or {}) do
		if v == "nil" then f[k] = nil else f[k] = v end
	end
	return f
end

-- The defaults the contract names, pinned: settle 5000, window 180000, evidence off, two confirmations.
local DEFAULT = { BOOT_SETTLE_MS = 5000, BOOT_WINDOW_MS = 180000, TVAPP_EVIDENCE = false, TVAPP_CONFIRMS = 2 }
local EVIDENCE = { BOOT_SETTLE_MS = 5000, BOOT_WINDOW_MS = 180000, TVAPP_EVIDENCE = true, TVAPP_CONFIRMS = 2 }

-- The cfg of a case: the pinned defaults with the fields of `over` laid on top (nil: the defaults alone).
local function cfg_of(over)
	local cfg = {}
	for k, v in pairs(DEFAULT) do
		cfg[k] = v
	end
	for k, v in pairs(over or {}) do
		cfg[k] = v
	end
	return cfg
end

-- `decide` on the pinned defaults, `over` changing some of them; the result is the first two values.
local function decide(f, over)
	local a, b = readiness.decide(f, cfg_of(over))
	return a, b
end

-- Runs `fn` with the fields of `over` set in config.lua's table, the one `decide` falls back to, and puts
-- them back whatever `fn` does, so no other case (nor any other spec file in the same process) sees them.
local function with_config(over, fn)
	local old = {}
	for k in pairs(over) do
		old[k] = config[k]
	end
	for k, v in pairs(over) do
		config[k] = v
	end
	local ok, err = pcall(fn)
	for k in pairs(over) do
		config[k] = old[k]
	end
	if not ok then
		error(err, 0)
	end
end

describe("projector.readiness.decide", function()
	-- The one case that binds the pinned table to config.lua (PTA3: with the defaults, ready is v1's). When the
	-- settling PR changes a default on purpose (V41, PTH2) this is the only case that goes red: edit it, and
	-- only it, to the fields still at the contract's values. Every other case runs on DEFAULT's own literals
	-- and keeps pinning the rule at those settings, whatever config.lua ships.
	it("the pinned defaults are the ones config.lua ships (the canary)", function()
		-- The settling PR (2026-12-03) set the two windows by measurement: DEFAULT keeps the contract's first values
		-- (5000 and 180000) for the cases below, and config.lua ships the measured ones, pinned on their own.
		for k, v in pairs(DEFAULT) do
			if k ~= "BOOT_SETTLE_MS" and k ~= "BOOT_WINDOW_MS" then
				assert.equal(v, config[k], k)
			end
		end
		assert.equal(1000, config.BOOT_SETTLE_MS)
		assert.equal(120000, config.BOOT_WINDOW_MS)
	end)

	describe("with nothing to go on", function()
		it("waits for a fact, with no time, before any first contact", function()
			local ans, ms = decide(facts(0, { first_up = "nil" }))
			assert.equal("wait", ans)
			assert.is_nil(ms)
			ans, ms = decide(facts(99999, { first_up = "nil", last_pj_answer = T0, k01_up = true }))
			assert.equal("wait", ans)
			assert.is_nil(ms)
		end)

		it("returns exactly two values, whichever way it answers", function()
			assert.equal(2, select("#", readiness.decide(facts(0, { first_up = "nil" }), DEFAULT)))
			assert.equal(2, select("#", readiness.decide(facts(0, { last_pj_answer = T0 }), DEFAULT)))
			assert.equal(2, select("#", readiness.decide(facts(9000, { last_pj_answer = T0 }), DEFAULT)))
		end)

		it("waits with no time while only a first contact exists and PJLink has not answered", function()
			for _, dt in ipairs({ 0, 1, 4999, 5000, 5001, 60000, 179999 }) do
				local ans, ms = decide(facts(dt))
				assert.equal("wait", ans)
				assert.is_nil(ms)
			end
		end)

		it("never raises and only waits on facts it cannot read", function()
			local bad = {
				{ now = "nil" },
				{ now = NAN },
				{ now = "soon" },
				{ now = {} },
				{ first_up = NAN },
				{ first_up = "never" },
				{ first_up = math.huge },
				{ now = math.huge },
			}
			for _, over in ipairs(bad) do
				local f = facts(9000, over)
				f.last_pj_answer = T0
				f.k01_up = true
				local ans, ms = decide(f)
				assert.equal("wait", ans)
				assert.is_nil(ms)
			end
			local ans = decide(nil)
			assert.equal("wait", ans)
			ans = decide("facts")
			assert.equal("wait", ans)
			ans = decide({})
			assert.equal("wait", ans)
		end)

		it("takes a PJLink answer it cannot read as no answer", function()
			for _, v in ipairs({ NAN, "yes", true, {}, math.huge }) do
				local ans, ms = decide(facts(9000, { last_pj_answer = v }))
				assert.equal("wait", ans)
				assert.is_nil(ms)
			end
		end)
	end)

	describe("rule (b), the settle: a PJLink answer and BOOT_SETTLE_MS since the first contact", function()
		it("waits for the rest of the settle after a PJLink answer, counted from the first contact", function()
			local ans, ms = decide(facts(0, { last_pj_answer = T0 }))
			assert.equal("wait", ans)
			assert.equal(5000, ms)
			ans, ms = decide(facts(1000, { last_pj_answer = T0 + 1000 }))
			assert.equal("wait", ans)
			assert.equal(4000, ms)
			-- the answer came 3 s after the first contact: the count still runs from the first contact
			ans, ms = decide(facts(3000, { last_pj_answer = T0 + 3000 }))
			assert.equal("wait", ans)
			assert.equal(2000, ms)
		end)

		it("is not ready the millisecond before the settle ends and is ready at it", function()
			local ans, ms = decide(facts(4999, { last_pj_answer = T0 }))
			assert.equal("wait", ans)
			assert.equal(1, ms)
			ans, ms = decide(facts(5000, { last_pj_answer = T0 }))
			assert.equal("ready", ans)
			assert.equal("settle", ms)
			ans, ms = decide(facts(5001, { last_pj_answer = T0 }))
			assert.equal("ready", ans)
			assert.equal("settle", ms)
		end)

		it("stays ready long after the settle", function()
			for _, dt in ipairs({ 6000, 30000, 179999, 180000, 500000 }) do
				local ans, why = decide(facts(dt, { last_pj_answer = T0 }))
				assert.equal("ready", ans)
				assert.equal("settle", why)
			end
		end)

		it("is ready at once for an answer that comes after the settle has already passed", function()
			local ans, why = decide(facts(7000, { last_pj_answer = T0 + 7000 }))
			assert.equal("ready", ans)
			assert.equal("settle", why)
		end)

		it("counts an answer at the first contact itself, not one from before it", function()
			-- the answer is the first contact (equal times): it counts
			local ans = decide(facts(5000, { last_pj_answer = T0 }))
			assert.equal("ready", ans)
			-- an answer a millisecond older than the first contact belongs to the last boot: it does not
			local ms
			ans, ms = decide(facts(5000, { last_pj_answer = T0 - 1 }))
			assert.equal("wait", ans)
			assert.is_nil(ms)
			ans, ms = decide(facts(60000, { last_pj_answer = T0 - 1000 }))
			assert.equal("wait", ans)
			assert.is_nil(ms)
		end)

		it("walks one boot in 250 ms steps: ready when 5000 ms have passed, else wait is the remainder", function()
			for dt = 0, 7000, 250 do
				local ans, x = decide(facts(dt, { last_pj_answer = T0 }))
				if dt >= 5000 then
					assert.equal("ready", ans)
					assert.equal("settle", x)
				else
					assert.equal("wait", ans)
					assert.equal(5000 - dt, x)
					assert.is_true(x > 0)
				end
			end
		end)

		it("follows a BOOT_SETTLE_MS of its own", function()
			local cfg = { BOOT_SETTLE_MS = 12000 }
			local ans, ms = decide(facts(11999, { last_pj_answer = T0 }), cfg)
			assert.equal("wait", ans)
			assert.equal(1, ms)
			ans, ms = decide(facts(12000, { last_pj_answer = T0 }), cfg)
			assert.equal("ready", ans)
			assert.equal("settle", ms)
			-- a settle of 0 is ready at the first answer
			ans, ms = decide(facts(0, { last_pj_answer = T0 }), { BOOT_SETTLE_MS = 0 })
			assert.equal("ready", ans)
			assert.equal("settle", ms)
		end)

		it("clamps a clock that runs backwards: the wait is never longer than the settle", function()
			local ans, ms = decide(facts(-3000, { last_pj_answer = T0 }))
			assert.equal("wait", ans)
			assert.equal(5000, ms)
		end)

		it("does not need the 4660 link, and a 4660 link that is up changes nothing", function()
			local ans, ms = decide(facts(2000, { last_pj_answer = T0, k01_up = true }))
			assert.equal("wait", ans)
			assert.equal(3000, ms)
			ans, ms = decide(facts(5000, { last_pj_answer = T0, k01_up = true }))
			assert.equal("ready", ans)
			assert.equal("settle", ms)
		end)

		it("is still the settle when PJLink has become unusable after it answered", function()
			local ans, why = decide(facts(5000, { last_pj_answer = T0, pj_unusable = true }))
			assert.equal("ready", ans)
			assert.equal("settle", why)
			local ms
			ans, ms = decide(facts(4000, { last_pj_answer = T0, pj_unusable = true }))
			assert.equal("wait", ans)
			assert.equal(1000, ms)
		end)
	end)

	describe("rule (a), the evidence, off by default (TVAPP_EVIDENCE false)", function()
		it("changes nothing while off, as it ships (the defaults)", function()
			for _, run in ipairs({ 0, 1, 2, 3, 50 }) do
				local ans, ms = decide(facts(1000, { last_pj_answer = T0, tv_run = run }))
				assert.equal("wait", ans)
				assert.equal(4000, ms)
			end
		end)

		it("ignores evidence when the cfg says false, whatever the run", function()
			local ans, ms = decide(facts(1000, { last_pj_answer = T0, tv_run = 9 }), { TVAPP_EVIDENCE = false })
			assert.equal("wait", ans)
			assert.equal(4000, ms)
		end)

		it("takes a switch that is not a boolean as the config's, which has it off here", function()
			with_config(DEFAULT, function()
				for _, cfg in ipairs({ { TVAPP_EVIDENCE = "yes" }, { TVAPP_EVIDENCE = 1 }, { TVAPP_EVIDENCE = {} }, {} }) do
					local ans, ms = readiness.decide(facts(1000, { last_pj_answer = T0, tv_run = 9 }), cfg)
					assert.equal("wait", ans)
					assert.equal(4000, ms)
				end
				local ans = readiness.decide(facts(1000, { last_pj_answer = T0, tv_run = 9 }), nil)
				assert.equal("wait", ans)
			end)
		end)

		-- What the settling PR may ship (PTH2): config.lua with the switch on. A cfg that names the switch as
		-- false is a spec double asking for evidence off, and `false` is a value, not "unset": it must stay off
		-- (`cfg and cfg.X or nil` would have turned it into the config's true).
		describe("against a config that has the switch on", function()
			local function run(cfg)
				return readiness.decide(facts(1000, { last_pj_answer = T0, tv_run = 2 }), cfg)
			end

			it("keeps a cfg that says false at false", function()
				with_config(EVIDENCE, function()
					local ans, ms = run({ TVAPP_EVIDENCE = false })
					assert.equal("wait", ans)
					assert.equal(4000, ms)
					ans, ms = run(cfg_of({ TVAPP_EVIDENCE = false }))
					assert.equal("wait", ans)
					assert.equal(4000, ms)
				end)
			end)

			it("takes a switch that is not a boolean, or no cfg at all, as the config's true", function()
				with_config(EVIDENCE, function()
					for _, cfg in ipairs({ { TVAPP_EVIDENCE = "yes" }, { TVAPP_EVIDENCE = 1 }, { TVAPP_EVIDENCE = 0 },
						{ TVAPP_EVIDENCE = {} }, {}, "not a table", true }) do
						local ans, why = run(cfg)
						assert.equal("ready", ans)
						assert.equal("evidence", why)
					end
					local ans, why = run(nil)
					assert.equal("ready", ans)
					assert.equal("evidence", why)
				end)
			end)

			it("follows a cfg that says true, the same as when the config has it on", function()
				with_config(EVIDENCE, function()
					local ans, why = run({ TVAPP_EVIDENCE = true })
					assert.equal("ready", ans)
					assert.equal("evidence", why)
				end)
			end)
		end)

		describe("against a config that has the switch off", function()
			it("follows a cfg that says true, and takes a switch that is not a boolean as off", function()
				with_config(DEFAULT, function()
					local f = facts(1000, { last_pj_answer = T0, tv_run = 2 })
					local ans, why = readiness.decide(f, { TVAPP_EVIDENCE = true })
					assert.equal("ready", ans)
					assert.equal("evidence", why)
					ans = readiness.decide(f, { TVAPP_EVIDENCE = "yes" })
					assert.equal("wait", ans)
					ans = readiness.decide(f, { TVAPP_EVIDENCE = false })
					assert.equal("wait", ans)
				end)
			end)
		end)
	end)

	describe("rule (a), the evidence, switched on", function()
		it("is ready at the second answer 31 to 34, not the first", function()
			local ans, ms = decide(facts(1000, { last_pj_answer = T0, tv_run = 1 }), EVIDENCE)
			assert.equal("wait", ans)
			assert.equal(4000, ms)
			ans, ms = decide(facts(1000, { last_pj_answer = T0, tv_run = 2 }), EVIDENCE)
			assert.equal("ready", ans)
			assert.equal("evidence", ms)
			ans, ms = decide(facts(1000, { last_pj_answer = T0, tv_run = 3 }), EVIDENCE)
			assert.equal("ready", ans)
			assert.equal("evidence", ms)
		end)

		it("is not ready after an ERR3 or a 0 reset the run", function()
			local ans, ms = decide(facts(2000, { last_pj_answer = T0, tv_run = 0 }), EVIDENCE)
			assert.equal("wait", ans)
			assert.equal(3000, ms)
			-- nil is a run of 0
			ans, ms = decide(facts(2000, { last_pj_answer = T0, tv_run = "nil" }), EVIDENCE)
			assert.equal("wait", ans)
			assert.equal(3000, ms)
		end)

		it("ends the wait before the settle, at any time after the first contact", function()
			for _, dt in ipairs({ 0, 1, 1999, 2000, 4999 }) do
				local ans, why = decide(facts(dt, { last_pj_answer = T0, tv_run = 2 }), EVIDENCE)
				assert.equal("ready", ans)
				assert.equal("evidence", why)
			end
		end)

		it("needs a PJLink answer since the first contact, whatever the run", function()
			local ans, ms = decide(facts(1000, { tv_run = 5 }), EVIDENCE)
			assert.equal("wait", ans)
			assert.is_nil(ms)
			-- an answer from before the first contact is the last boot's
			ans, ms = decide(facts(1000, { last_pj_answer = T0 - 1, tv_run = 5 }), EVIDENCE)
			assert.equal("wait", ans)
			assert.is_nil(ms)
			-- one at the first contact counts
			ans = decide(facts(1000, { last_pj_answer = T0, tv_run = 5 }), EVIDENCE)
			assert.equal("ready", ans)
		end)

		it("follows a TVAPP_CONFIRMS of its own", function()
			local cfg = { TVAPP_EVIDENCE = true, TVAPP_CONFIRMS = 3 }
			local ans = decide(facts(1000, { last_pj_answer = T0, tv_run = 2 }), cfg)
			assert.equal("wait", ans)
			ans = decide(facts(1000, { last_pj_answer = T0, tv_run = 3 }), cfg)
			assert.equal("ready", ans)
			cfg.TVAPP_CONFIRMS = 1
			ans = decide(facts(1000, { last_pj_answer = T0, tv_run = 1 }), cfg)
			assert.equal("ready", ans)
		end)

		it("needs at least one answer even when TVAPP_CONFIRMS is 0 or negative", function()
			for _, c in ipairs({ 0, -1, 0.5 }) do
				local cfg = { TVAPP_EVIDENCE = true, TVAPP_CONFIRMS = c }
				local ans, ms = decide(facts(1000, { last_pj_answer = T0, tv_run = 0 }), cfg)
				assert.equal("wait", ans)
				assert.equal(4000, ms)
				ans = decide(facts(1000, { last_pj_answer = T0, tv_run = 1 }), cfg)
				assert.equal("ready", ans)
			end
		end)

		it("takes a run it cannot read as 0", function()
			for _, v in ipairs({ NAN, "many", true, {} }) do
				local ans, ms = decide(facts(1000, { last_pj_answer = T0, tv_run = v }), EVIDENCE)
				assert.equal("wait", ans)
				assert.equal(4000, ms)
			end
		end)

		it("gives the evidence as the reason when the settle has passed at the same moment", function()
			local ans, why = decide(facts(5000, { last_pj_answer = T0, tv_run = 2 }), EVIDENCE)
			assert.equal("ready", ans)
			assert.equal("evidence", why)
			ans, why = decide(facts(9000, { last_pj_answer = T0, tv_run = 2 }), EVIDENCE)
			assert.equal("ready", ans)
			assert.equal("evidence", why)
		end)

		it("falls back to the settle when the run is too short, with the evidence on", function()
			local ans, why = decide(facts(5000, { last_pj_answer = T0, tv_run = 1 }), EVIDENCE)
			assert.equal("ready", ans)
			assert.equal("settle", why)
		end)

		it("ends the wait early against a settle above 5 s (V41's case (ii)); the rule has no floor", function()
			local cfg = { BOOT_SETTLE_MS = 12000, TVAPP_EVIDENCE = true, TVAPP_CONFIRMS = 2 }
			-- 6 s after the first contact: a settle of 12 s would wait 6 s more; two answers 31 to 34 do not
			local ans, ms = decide(facts(6000, { last_pj_answer = T0, tv_run = 1 }), cfg)
			assert.equal("wait", ans)
			assert.equal(6000, ms)
			ans, ms = decide(facts(6000, { last_pj_answer = T0, tv_run = 2 }), cfg)
			assert.equal("ready", ans)
			assert.equal("evidence", ms)
		end)
	end)

	describe("rule (c), the 4660 link, while PJLink is unusable", function()
		-- `decide` takes one boolean, `pj_unusable`: it cannot tell busy, resting, switched off and password
		-- (§6.2) apart, so one case pins it. That each of the four states reaches `decide` as `true` is the power
		-- machine's mapping (power_evidence.lua ready_facts: `not self:usable("pjlink", "input_read")`), pinned
		-- in power_spec.lua and not here.
		it("is the settle from the first contact with 4660 up and pj_unusable true", function()
			local over = { pj_unusable = true, k01_up = true }
			local ans, ms = decide(facts(0, over))
			assert.equal("wait", ans)
			assert.equal(5000, ms)
			ans, ms = decide(facts(4999, over))
			assert.equal("wait", ans)
			assert.equal(1, ms)
			ans, ms = decide(facts(5000, over))
			assert.equal("ready", ans)
			assert.equal("k01_settle", ms)
			ans, ms = decide(facts(5001, over))
			assert.equal("ready", ans)
			assert.equal("k01_settle", ms)
			ans, ms = decide(facts(120000, over))
			assert.equal("ready", ans)
			assert.equal("k01_settle", ms)
		end)

		it("reads pj_unusable and k01_up as booleans: only true counts, so a fact it cannot read only waits", function()
			-- pj_unusable not true: PJLink is usable, so the window rule governs and not the settle
			for _, v in ipairs({ false, 0, "yes", 1, "true" }) do
				local ans, ms = decide(facts(5000, { pj_unusable = v, k01_up = true }))
				assert.equal("wait", ans)
				assert.equal(175000, ms)
			end
			local ans, ms = decide(facts(5000, { pj_unusable = "nil", k01_up = true }))
			assert.equal("wait", ans)
			assert.equal(175000, ms)
			-- k01_up not true: the 4660 link is not up, so there is nothing to go on, even past the window
			for _, v in ipairs({ false, 0, "yes", 1, "true" }) do
				ans, ms = decide(facts(200000, { pj_unusable = true, k01_up = v }))
				assert.equal("wait", ans)
				assert.is_nil(ms)
			end
		end)

		it("waits with no time when PJLink is unusable and 4660 is not up", function()
			for _, dt in ipairs({ 0, 5000, 5001, 60000, 180000, 200000 }) do
				local ans, ms = decide(facts(dt, { pj_unusable = true, k01_up = false }))
				assert.equal("wait", ans)
				assert.is_nil(ms)
			end
		end)

		it("walks one boot in 250 ms steps: the same limit as the settle of rule (b)", function()
			for dt = 0, 7000, 250 do
				local ans, x = decide(facts(dt, { pj_unusable = true, k01_up = true }))
				if dt >= 5000 then
					assert.equal("ready", ans)
					assert.equal("k01_settle", x)
				else
					assert.equal("wait", ans)
					assert.equal(5000 - dt, x)
				end
			end
		end)

		it("is not ready by evidence: with the evidence on, a run still needs a PJLink answer", function()
			local ans, ms = decide(facts(1000, { pj_unusable = true, k01_up = true, tv_run = 5 }), EVIDENCE)
			assert.equal("wait", ans)
			assert.equal(4000, ms)
		end)

		it("follows a BOOT_SETTLE_MS of its own", function()
			local cfg = { BOOT_SETTLE_MS = 8000 }
			local over = { pj_unusable = true, k01_up = true }
			local ans, ms = decide(facts(7999, over), cfg)
			assert.equal("wait", ans)
			assert.equal(1, ms)
			ans, ms = decide(facts(8000, over), cfg)
			assert.equal("ready", ans)
			assert.equal("k01_settle", ms)
		end)

		it("prefers the PJLink settle when PJLink answered, even with PJLink unusable and 4660 up", function()
			local ans, why = decide(facts(5000, { last_pj_answer = T0, pj_unusable = true, k01_up = true }))
			assert.equal("ready", ans)
			assert.equal("settle", why)
		end)

		it("does not take a PJLink answer of the last boot for an answer (it stays the 4660 rule)", function()
			local ans, why = decide(facts(5000, { last_pj_answer = T0 - 1, pj_unusable = true, k01_up = true }))
			assert.equal("ready", ans)
			assert.equal("k01_settle", why)
		end)
	end)

	describe("rule (c), the boot window: 4660 up and PJLink never answering (case PE16)", function()
		it("waits for the end of BOOT_WINDOW_MS while PJLink is still usable but silent", function()
			local over = { k01_up = true }
			local ans, ms = decide(facts(5000, over))
			assert.equal("wait", ans)
			assert.equal(175000, ms)
			ans, ms = decide(facts(60000, over))
			assert.equal("wait", ans)
			assert.equal(120000, ms)
		end)

		it("is ready_4660 at the window's end, not the millisecond before", function()
			local over = { k01_up = true }
			local ans, ms = decide(facts(179999, over))
			assert.equal("wait", ans)
			assert.equal(1, ms)
			ans, ms = decide(facts(180000, over))
			assert.equal("ready", ans)
			assert.equal("ready_4660", ms)
			ans, ms = decide(facts(180001, over))
			assert.equal("ready", ans)
			assert.equal("ready_4660", ms)
		end)

		it("is not ready at the window's end when 4660 is not up (PJLink usable or not)", function()
			for _, unusable in ipairs({ false, true }) do
				for _, dt in ipairs({ 180000, 180001, 400000 }) do
					local ans, ms = decide(facts(dt, { k01_up = false, pj_unusable = unusable }))
					assert.equal("wait", ans)
					assert.is_nil(ms)
				end
			end
		end)

		it("is not the rule once PJLink has answered (the settle governs)", function()
			local ans, why = decide(facts(180000, { k01_up = true, last_pj_answer = T0 + 100 }))
			assert.equal("ready", ans)
			assert.equal("settle", why)
			local ms
			ans, ms = decide(facts(1000, { k01_up = true, last_pj_answer = T0 }))
			assert.equal("wait", ans)
			assert.equal(4000, ms)
		end)

		it("is the settle of the 4660 link, not the window, once PJLink is unusable (the earlier of the two)", function()
			local over = { k01_up = true, pj_unusable = true }
			local ans, why = decide(facts(5000, over))
			assert.equal("ready", ans)
			assert.equal("k01_settle", why)
			ans, why = decide(facts(180000, over))
			assert.equal("ready", ans)
			assert.equal("k01_settle", why)
		end)

		it("follows a BOOT_WINDOW_MS of its own, and the earlier limit wins when the window is the shorter", function()
			local cfg = { BOOT_WINDOW_MS = 30000 }
			local ans, ms = decide(facts(29999, { k01_up = true }), cfg)
			assert.equal("wait", ans)
			assert.equal(1, ms)
			ans, ms = decide(facts(30000, { k01_up = true }), cfg)
			assert.equal("ready", ans)
			assert.equal("ready_4660", ms)
			-- a window shorter than the settle ends the wait first, even with PJLink unusable
			cfg = { BOOT_WINDOW_MS = 3000, BOOT_SETTLE_MS = 5000 }
			ans, ms = decide(facts(3000, { k01_up = true, pj_unusable = true }), cfg)
			assert.equal("ready", ans)
			assert.equal("ready_4660", ms)
			ans, ms = decide(facts(2999, { k01_up = true, pj_unusable = true }), cfg)
			assert.equal("wait", ans)
			assert.equal(1, ms)
			-- equal limits: the 4660 settle is named
			cfg = { BOOT_WINDOW_MS = 5000, BOOT_SETTLE_MS = 5000 }
			ans, ms = decide(facts(5000, { k01_up = true, pj_unusable = true }), cfg)
			assert.equal("ready", ans)
			assert.equal("k01_settle", ms)
		end)
	end)

	describe("what cfg may be", function()
		-- A config of its own, with values that are not the defaults, so these cases show that it is the real
		-- config that is read and not the pinned table.
		local OWN = { BOOT_SETTLE_MS = 7000, BOOT_WINDOW_MS = 90000, TVAPP_EVIDENCE = false, TVAPP_CONFIRMS = 3 }

		it("reads the real config for nil, an empty table and a table with bad fields", function()
			with_config(OWN, function()
				local f = facts(7000, { last_pj_answer = T0 })
				local ans, why = readiness.decide(f, nil)
				assert.equal("ready", ans)
				assert.equal("settle", why)
				for _, cfg in ipairs({ {}, { BOOT_SETTLE_MS = "soon" }, { BOOT_SETTLE_MS = NAN },
					{ BOOT_SETTLE_MS = math.huge }, { BOOT_SETTLE_MS = {} }, { BOOT_SETTLE_MS = false }, "not a table" }) do
					ans, why = readiness.decide(f, cfg)
					assert.equal("ready", ans)
					assert.equal("settle", why)
					ans, why = readiness.decide(facts(6999, { last_pj_answer = T0 }), cfg)
					assert.equal("wait", ans)
					assert.equal(1, why)
				end
			end)
		end)

		it("reads each field on its own: a field the cfg names, the others from the real config", function()
			with_config(OWN, function()
				-- the window from the real config (90000), the settle from the cfg (3000)
				local f = facts(3000, { last_pj_answer = T0, tv_run = 3 })
				local ans, why = readiness.decide(f, { BOOT_SETTLE_MS = 3000 })
				assert.equal("ready", ans)
				assert.equal("settle", why)
				ans, why = readiness.decide(facts(89999, { k01_up = true }), { BOOT_SETTLE_MS = 3000 })
				assert.equal("wait", ans)
				assert.equal(1, why)
				ans, why = readiness.decide(facts(90000, { k01_up = true }), { BOOT_SETTLE_MS = 3000 })
				assert.equal("ready", ans)
				assert.equal("ready_4660", why)
				-- the confirmations from the real config (3), the switch from the cfg
				ans = readiness.decide(facts(1000, { last_pj_answer = T0, tv_run = 2 }), { TVAPP_EVIDENCE = true })
				assert.equal("wait", ans)
				ans, why = readiness.decide(facts(1000, { last_pj_answer = T0, tv_run = 3 }), { TVAPP_EVIDENCE = true })
				assert.equal("ready", ans)
				assert.equal("evidence", why)
			end)
		end)

		it("with no cfg follows config.lua as it ships, whatever its values are", function()
			local settle, window = config.BOOT_SETTLE_MS, config.BOOT_WINDOW_MS
			assert.is_true(settle >= 1 and window > settle)
			local ans, why = readiness.decide(facts(settle - 1, { last_pj_answer = T0 }))
			assert.equal("wait", ans)
			assert.equal(1, why)
			ans, why = readiness.decide(facts(settle, { last_pj_answer = T0 }))
			assert.equal("ready", ans)
			assert.equal("settle", why)
			ans, why = readiness.decide(facts(window - 1, { k01_up = true }))
			assert.equal("wait", ans)
			assert.equal(1, why)
			ans, why = readiness.decide(facts(window, { k01_up = true }))
			assert.equal("ready", ans)
			assert.equal("ready_4660", why)
			-- the evidence switch as it ships: one answer and a run of the shipped length
			ans, why = readiness.decide(facts(0, { last_pj_answer = T0, tv_run = math.max(1, config.TVAPP_CONFIRMS) }))
			assert.equal(config.TVAPP_EVIDENCE and "ready" or "wait", ans)
			assert.equal(config.TVAPP_EVIDENCE and "evidence" or settle, why)
		end)

		it("changes neither the facts nor the cfg it reads", function()
			local f = facts(3000, { last_pj_answer = T0, tv_run = 2, k01_up = true, pj_unusable = true })
			local function make_cfg()
				return { BOOT_SETTLE_MS = 5000, BOOT_WINDOW_MS = 180000, TVAPP_EVIDENCE = true, TVAPP_CONFIRMS = 2, X = { 1 } }
			end
			local cfg = make_cfg()
			readiness.decide(f, cfg)
			assert.same(facts(3000, { last_pj_answer = T0, tv_run = 2, k01_up = true, pj_unusable = true }), f)
			assert.same(make_cfg(), cfg)
		end)

		it("keeps no state between calls: the same facts give the same answer in any order", function()
			local early = facts(1000, { last_pj_answer = T0 })
			local late = facts(6000, { last_pj_answer = T0 })
			for _ = 1, 3 do
				local a1, w1 = decide(late)
				local a2, w2 = decide(early)
				assert.equal("ready", a1)
				assert.equal("settle", w1)
				assert.equal("wait", a2)
				assert.equal(4000, w2)
			end
		end)
	end)

	describe("a boot walked end to end, as the power machine reads it", function()
		it("a resume from standby: 4660 up at 0, PJLink at 1 s, ready at 5 s by the settle", function()
			local ready_at, why
			for dt = 0, 10000, 500 do
				local over = { k01_up = true }
				if dt >= 1000 then over.last_pj_answer = T0 + 1000 end
				local ans, x = decide(facts(dt, over))
				if ans == "ready" then
					ready_at, why = dt, x
					break
				end
			end
			assert.equal(5000, ready_at)
			assert.equal("settle", why)
		end)

		it("PJLink off in the menu: 4660 up, PJLink refused until the transport marks it unusable", function()
			-- the first 60 s PJLink is only refused (usable, silent), then the transport says "off"
			local ans, ms = decide(facts(10000, { k01_up = true }))
			assert.equal("wait", ans)
			assert.equal(170000, ms)
			ans, ms = decide(facts(60000, { k01_up = true, pj_unusable = true }))
			assert.equal("ready", ans)
			assert.equal("k01_settle", ms)
		end)

		it("evidence on, the settle raised to 12 s (V41's case (ii)): ready at the second 31 to 34 read", function()
			local cfg = { BOOT_SETTLE_MS = 12000, BOOT_WINDOW_MS = 180000, TVAPP_EVIDENCE = true, TVAPP_CONFIRMS = 2 }
			local run, ready_at, why = 0, nil, nil
			-- reads every 2 s from the first PJLink answer at 1 s: ERR3, ERR3, then 32, 32
			local answers = { "ERR3", "ERR3", "32", "32", "32" }
			local at = 1000
			for i = 1, #answers do
				if answers[i] == "32" then run = run + 1 else run = 0 end
				local ans, x = decide(facts(at, { last_pj_answer = T0 + at, tv_run = run }), cfg)
				if ans == "ready" then
					ready_at, why = at, x
					break
				end
				at = at + 2000
			end
			-- the reads at 1, 3 and 5 s are ERR3, ERR3 and 32 (a run of 1); the 32 at 7 s is the second in a row
			assert.equal(7000, ready_at)
			assert.equal("evidence", why)
		end)

		it("evidence on with the default settle: the settle ends the wait at 5 s, a run of 1 does not", function()
			local run, ready_at, why = 0, nil, nil
			local answers = { "ERR3", "ERR3", "32", "32", "32" }
			local at = 1000
			for i = 1, #answers do
				if answers[i] == "32" then run = run + 1 else run = 0 end
				local ans, x = decide(facts(at, { last_pj_answer = T0 + at, tv_run = run }), EVIDENCE)
				if ans == "ready" then
					ready_at, why = at, x
					break
				end
				at = at + 2000
			end
			assert.equal(5000, ready_at)
			assert.equal("settle", why)
		end)
	end)
end)

describe("projector.readiness.stages", function()
	local function recorder()
		return readiness.stages()
	end

	describe("a new recorder", function()
		it("is idle: nothing marked, no kind, no start", function()
			local st = recorder()
			assert.same({}, st:list())
			assert.is_nil(st:since("wake"))
			assert.is_nil(st:since("ready"))
			assert.is_nil(st:kind())
			assert.is_nil(st:t0_ms())
		end)

		it("ignores marks until it is reset", function()
			local st = recorder()
			local ok, why = st:mark("pjlink", 5000)
			assert.is_false(ok)
			assert.equal("idle", why)
			assert.same({}, st:list())
			assert.is_nil(st:since("pjlink"))
		end)

		it("is independent of every other recorder (two devices keep their own, case PE22)", function()
			local a, b = recorder(), recorder()
			assert.is_true(a:reset("wake", 1000))
			assert.is_true(a:mark("wake", 1000))
			assert.is_true(a:mark("up", 9000))
			assert.same({}, b:list())
			assert.is_nil(b:kind())
			assert.is_true(b:reset("first_answer", 50))
			assert.is_true(b:mark("pjlink", 1050))
			assert.same({ { name = "wake", ms = 0 }, { name = "up", ms = 8000 } }, a:list())
			assert.same({ { name = "pjlink", ms = 1000 } }, b:list())
			assert.equal("wake", a:kind())
			assert.equal("first_answer", b:kind())
		end)
	end)

	describe("reset", function()
		it("starts a record of either kind at the given time", function()
			local st = recorder()
			assert.is_true(st:reset("wake", 1000))
			assert.equal("wake", st:kind())
			assert.equal(1000, st:t0_ms())
			assert.is_true(st:reset("first_answer", 2500))
			assert.equal("first_answer", st:kind())
			assert.equal(2500, st:t0_ms())
		end)

		it("discards every mark of the record before", function()
			local st = recorder()
			st:reset("wake", 1000)
			st:mark("wake", 1000)
			st:mark("up", 9000)
			st:mark("ready", 14000)
			st:reset("wake", 100000)
			assert.same({}, st:list())
			assert.is_nil(st:since("up"))
			-- the marks of the second record count from its own start, and a stage marked before can be marked again
			assert.is_true(st:mark("up", 103000))
			assert.equal(3000, st:since("up"))
		end)

		it("takes the time zero and a negative time as a start", function()
			local st = recorder()
			assert.is_true(st:reset("wake", 0))
			assert.is_true(st:mark("up", 500))
			assert.equal(500, st:since("up"))
			assert.is_true(st:reset("wake", -1000))
			assert.is_true(st:mark("up", 500))
			assert.equal(1500, st:since("up"))
		end)

		it("refuses an unknown kind, goes idle (a stale record never reads as the new boot's) and says false", function()
			for _, kind in ipairs({ "found", "", "WAKE", "first answer", 1, true, {} }) do
				local st = recorder()
				st:reset("wake", 1000)
				st:mark("up", 5000)
				assert.is_false(st:reset(kind, 9000))
				assert.is_nil(st:kind())
				assert.is_nil(st:t0_ms())
				assert.same({}, st:list())
				assert.is_false((st:mark("pjlink", 9500)))
			end
			local st = recorder()
			assert.is_false(st:reset(nil, 1000))
		end)

		it("refuses a start that is not a number the same way", function()
			for _, at in ipairs({ NAN, math.huge, -math.huge, "soon", true, {} }) do
				local st = recorder()
				st:reset("wake", 1000)
				st:mark("up", 5000)
				assert.is_false(st:reset("wake", at))
				assert.is_nil(st:kind())
				assert.same({}, st:list())
			end
			local st = recorder()
			assert.is_false(st:reset("wake", nil))
			assert.is_nil(st:kind())
		end)

		it("takes a start written as a number in a string (the value is finite)", function()
			local st = recorder()
			assert.is_true(st:reset("wake", "1000"))
			assert.equal(1000, st:t0_ms())
		end)
	end)

	describe("mark", function()
		it("records each of the seven stages and since reads them from the start", function()
			local st = recorder()
			st:reset("wake", 100000)
			local at = { wake = 0, up = 8000, pjlink = 9000, tvapp = 19000, ready = 13000, told = 18000, input_landed = 16000 }
			for name, ms in pairs(at) do
				assert.is_true(st:mark(name, 100000 + ms))
			end
			for name, ms in pairs(at) do
				assert.equal(ms, st:since(name))
			end
		end)

		it("lets the first mark of a name win and says false for a later one", function()
			local st = recorder()
			st:reset("wake", 1000)
			assert.is_true(st:mark("pjlink", 4000))
			local ok, why = st:mark("pjlink", 9000)
			assert.is_false(ok)
			assert.equal("already", why)
			assert.equal(3000, st:since("pjlink"))
			-- an earlier time does not win either: the first call does
			ok = st:mark("pjlink", 2000)
			assert.is_false(ok)
			assert.equal(3000, st:since("pjlink"))
			assert.same({ { name = "pjlink", ms = 3000 } }, st:list())
		end)

		it("lets the first mark win for each of the seven stages alone", function()
			local names = { "wake", "up", "pjlink", "tvapp", "ready", "told", "input_landed" }
			for _, name in ipairs(names) do
				local st = recorder()
				st:reset("first_answer", 0)
				assert.is_true(st:mark(name, 10))
				assert.is_false((st:mark(name, 20)))
				assert.equal(10, st:since(name))
			end
		end)

		it("ignores a name that is not a stage, without raising", function()
			local st = recorder()
			st:reset("wake", 1000)
			for _, name in ipairs({ "boot", "READY", "", "input landed", "found", 1, true, {} }) do
				local ok, why = st:mark(name, 2000)
				assert.is_false(ok)
				assert.equal("unknown_stage", why)
			end
			local ok, why = st:mark(nil, 2000)
			assert.is_false(ok)
			assert.equal("unknown_stage", why)
			assert.same({}, st:list())
		end)

		it("ignores a time that is not a number, without raising, and the stage can still be marked", function()
			local st = recorder()
			st:reset("wake", 1000)
			for _, at in ipairs({ NAN, math.huge, -math.huge, "soon", true, {} }) do
				local ok, why = st:mark("up", at)
				assert.is_false(ok)
				assert.equal("bad_time", why)
			end
			local ok, why = st:mark("up", nil)
			assert.is_false(ok)
			assert.equal("bad_time", why)
			assert.same({}, st:list())
			assert.is_true(st:mark("up", 4000))
			assert.equal(3000, st:since("up"))
		end)

		it("reads a mark before the start as 0", function()
			local st = recorder()
			st:reset("wake", 5000)
			assert.is_true(st:mark("wake", 4999))
			assert.equal(0, st:since("wake"))
			assert.same({ { name = "wake", ms = 0 } }, st:list())
		end)

		it("marks a stage at the start as 0", function()
			local st = recorder()
			st:reset("first_answer", 5000)
			assert.is_true(st:mark("up", 5000))
			assert.equal(0, st:since("up"))
		end)

		it("is not bound to the ladder's order: a later stage may be marked first", function()
			local st = recorder()
			st:reset("wake", 0)
			assert.is_true(st:mark("tvapp", 19000))
			assert.is_true(st:mark("up", 8000))
			assert.equal(19000, st:since("tvapp"))
			assert.equal(8000, st:since("up"))
		end)
	end)

	describe("since", function()
		it("is nil for a stage not marked and for a name that is not a stage", function()
			local st = recorder()
			st:reset("wake", 1000)
			st:mark("up", 2000)
			assert.is_nil(st:since("ready"))
			assert.is_nil(st:since("told"))
			assert.is_nil(st:since("nonsense"))
			assert.is_nil(st:since(nil))
			assert.is_nil(st:since(1))
			assert.equal(1000, st:since("up"))
		end)
	end)

	describe("list", function()
		it("is empty before any mark of a started record", function()
			local st = recorder()
			st:reset("wake", 1000)
			assert.same({}, st:list())
		end)

		it("gives the stages reached, in time order, each as { name, ms }", function()
			local st = recorder()
			st:reset("wake", 100000)
			-- the example row of power-timing §6, marked in the order the driver would reach them
			st:mark("wake", 100000)
			st:mark("up", 108000)
			st:mark("pjlink", 109000)
			st:mark("ready", 113000)
			st:mark("input_landed", 116000)
			st:mark("told", 118000)
			st:mark("tvapp", 119000)
			assert.same({
				{ name = "wake", ms = 0 },
				{ name = "up", ms = 8000 },
				{ name = "pjlink", ms = 9000 },
				{ name = "ready", ms = 13000 },
				{ name = "input_landed", ms = 16000 },
				{ name = "told", ms = 18000 },
				{ name = "tvapp", ms = 19000 },
			}, st:list())
		end)

		it("orders by time and not by the order of the marks", function()
			local st = recorder()
			st:reset("wake", 0)
			st:mark("told", 18000)
			st:mark("wake", 0)
			st:mark("tvapp", 19000)
			st:mark("up", 8000)
			local names = {}
			for _, e in ipairs(st:list()) do names[#names + 1] = e.name end
			assert.same({ "wake", "up", "told", "tvapp" }, names)
		end)

		it("puts a tvapp that came after told after it, as the row shows it", function()
			local st = recorder()
			st:reset("first_answer", 1000)
			st:mark("pjlink", 2000)
			st:mark("ready", 7000)
			st:mark("told", 2000)
			st:mark("tvapp", 20000)
			local names = {}
			for _, e in ipairs(st:list()) do names[#names + 1] = e.name end
			assert.same({ "pjlink", "told", "ready", "tvapp" }, names)
		end)

		it("breaks a tie in time by the ladder's order", function()
			local st = recorder()
			st:reset("first_answer", 1000)
			-- all seven in one millisecond, marked backwards
			local backwards = { "input_landed", "told", "ready", "tvapp", "pjlink", "up", "wake" }
			for _, name in ipairs(backwards) do st:mark(name, 1000) end
			local names = {}
			for _, e in ipairs(st:list()) do
				names[#names + 1] = e.name
				assert.equal(0, e.ms)
			end
			assert.same({ "wake", "up", "pjlink", "tvapp", "ready", "told", "input_landed" }, names)
		end)

		it("keeps the time order when only some of a tie's stages are marked", function()
			local st = recorder()
			st:reset("first_answer", 0)
			st:mark("told", 5000)
			st:mark("pjlink", 5000)
			st:mark("up", 6000)
			local names = {}
			for _, e in ipairs(st:list()) do names[#names + 1] = e.name end
			assert.same({ "pjlink", "told", "up" }, names)
		end)

		it("gives a new list each call: changing it changes nothing in the recorder", function()
			local st = recorder()
			st:reset("wake", 0)
			st:mark("up", 8000)
			local first = st:list()
			first[1].ms = 1
			first[1].name = "ready"
			first[#first + 1] = { name = "told", ms = 99 }
			table.remove(first, 1)
			assert.same({ { name = "up", ms = 8000 } }, st:list())
			assert.equal(8000, st:since("up"))
			assert.is_nil(st:since("told"))
			assert.not_equal(st:list(), st:list())
		end)

		it("gives each entry exactly the two fields", function()
			local st = recorder()
			st:reset("wake", 0)
			st:mark("up", 8000)
			local e = st:list()[1]
			local keys = 0
			for _ in pairs(e) do keys = keys + 1 end
			assert.equal(2, keys)
			assert.equal("up", e.name)
			assert.equal(8000, e.ms)
		end)
	end)

	describe("clear", function()
		it("goes idle: marks, start and kind gone, and marks ignored until the next reset", function()
			local st = recorder()
			st:reset("wake", 1000)
			st:mark("wake", 1000)
			st:mark("up", 9000)
			st:clear()
			assert.same({}, st:list())
			assert.is_nil(st:since("wake"))
			assert.is_nil(st:since("up"))
			assert.is_nil(st:kind())
			assert.is_nil(st:t0_ms())
			local ok, why = st:mark("pjlink", 10000)
			assert.is_false(ok)
			assert.equal("idle", why)
			assert.same({}, st:list())
		end)

		it("is harmless on an idle recorder and twice in a row", function()
			local st = recorder()
			st:clear()
			st:clear()
			assert.same({}, st:list())
			assert.is_nil(st:kind())
		end)

		it("lets a new boot start clean after a clear (boot, off, boot reads the second boot's marks)", function()
			local st = recorder()
			-- the first boot
			st:reset("wake", 1000)
			st:mark("wake", 1000)
			st:mark("up", 9000)
			st:mark("pjlink", 10000)
			st:mark("ready", 14000)
			-- silence confirmed: the projector went off
			st:clear()
			-- the second boot is one the driver did not start
			st:reset("first_answer", 500000)
			st:mark("pjlink", 501000)
			assert.same({ { name = "pjlink", ms = 1000 } }, st:list())
			assert.is_nil(st:since("up"))
			assert.is_nil(st:since("ready"))
			assert.equal("first_answer", st:kind())
		end)

		it("lets a stage be marked again after the record is cleared and started again", function()
			local st = recorder()
			st:reset("wake", 0)
			assert.is_true(st:mark("up", 8000))
			st:clear()
			st:reset("wake", 0)
			assert.is_true(st:mark("up", 3000))
			assert.equal(3000, st:since("up"))
		end)
	end)

	describe("kind and t0_ms", function()
		it("say what the times count from while a record is running", function()
			local st = recorder()
			st:reset("first_answer", 42)
			assert.equal("first_answer", st:kind())
			assert.equal(42, st:t0_ms())
			st:mark("pjlink", 1042)
			assert.equal("first_answer", st:kind())
			assert.equal(42, st:t0_ms())
		end)
	end)
end)
