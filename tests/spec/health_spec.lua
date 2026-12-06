-- projector.health: the rests of a run of busies (docs/projector-driver-design.md §12, H1 B; #55, #61). The copy of
-- PJLink carries `rests`: one more each time a rest starts, back to 0 at a reply, a refusal, a silent connect and an
-- address change. The rows
-- raise the "PJLink held" Attention only from the second rest on, so a projector still starting, whose first
-- greetings come late, raises none, and a real holder still does, one rest later. Nothing else of the table changes:
-- the rests, the try after each and the reasons are the ones transport_spec pins. Fake time; no C4 runtime needed.

local config = require("projector.config")
local health = require("projector.health")

local function make()
	local now = { ms = 1000 }
	local timers, seen = {}, {}
	local hl = health.new({
		now = function() return now.ms end,
		timer = function(ms, fn)
			local t = { at = now.ms + ms, fn = fn }
			timers[#timers + 1] = t
			return { cancel = function() t.fn = nil end }
		end,
		log = { info = function() end, warn = function() end, error = function() end, debug = function() end },
		config = config,
		on_health = function(server, copy) seen[#seen + 1] = { server = server, state = copy.state, rests = copy.rests } end,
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
	return hl, advance, seen
end

-- busies until the next rest starts (PJLINK_BUSY_LIMIT from a fresh run, one after a rest's try)
local function busy_until_rest(hl)
	for _ = 1, config.PJLINK_BUSY_LIMIT do
		hl:note("pjlink", { outcome = "busy" })
		if hl:state("pjlink") == "resting" then return end
	end
	error("no rest")
end

describe("projector.health: the rests of a run of busies (§12 H1 B)", function()
	it("starts at 0 and stays 0 through busies short of a rest", function()
		local hl = make()
		assert.equal(0, hl:copy("pjlink").rests)
		for _ = 1, config.PJLINK_BUSY_LIMIT - 1 do hl:note("pjlink", { outcome = "busy" }) end
		assert.equal("busy", hl:state("pjlink"))
		assert.equal(0, hl:copy("pjlink").rests)
		assert.equal(0, hl:copy("k01").rests, "4660 has none")
	end)

	it("counts each rest of the run, the try after a rest included, and on_health's copy has it", function()
		local hl, advance, seen = make()
		busy_until_rest(hl)
		assert.equal(1, hl:copy("pjlink").rests)
		assert.equal(1, seen[#seen].rests, "the copy given to on_health at the rest")
		advance(config.PJLINK_REST_MS)
		assert.equal("busy", hl:state("pjlink"), "the rest is over: one try")
		assert.equal(1, hl:copy("pjlink").rests, "the try keeps the count")
		hl:note("pjlink", { outcome = "busy" })
		assert.equal("resting", hl:state("pjlink"))
		assert.equal(2, hl:copy("pjlink").rests, "the try after the first rest was busy too")
	end)

	it("goes back to 0 at a reply, and a later run counts from 1 again", function()
		local hl, advance = make()
		busy_until_rest(hl)
		advance(config.PJLINK_REST_MS)
		hl:note("pjlink", { outcome = "replied" })
		assert.equal("ok", hl:state("pjlink"))
		assert.equal(0, hl:copy("pjlink").rests)
		busy_until_rest(hl)
		assert.equal(1, hl:copy("pjlink").rests)
	end)

	it("goes back to 0 at an address change", function()
		local hl = make()
		busy_until_rest(hl)
		hl:reset("address changed")
		assert.equal("unknown", hl:state("pjlink"))
		assert.equal(0, hl:copy("pjlink").rests)
	end)

	it("changes no rest and no reason: the state, rest_until and the key are as before", function()
		local hl = make()
		busy_until_rest(hl)
		local c = hl:copy("pjlink")
		assert.equal("resting", c.state)
		assert.equal("pjlink_held", c.reason)
		assert.equal(1000 + config.PJLINK_REST_MS, c.rest_until)
	end)

	for _, o in ipairs({ "connect_timeout", "unreachable", "refused" }) do
		it("goes back to 0 at " .. o .. ", with the rest's back-off: one rest, standby, then a boot with one rest "
			.. "gives rests 1 and a first-length rest (no Attention, #61)", function()
			local hl, advance = make()
			busy_until_rest(hl)
			assert.equal(1, hl:copy("pjlink").rests)
			advance(config.PJLINK_REST_MS)
			-- the owner's Off goes over 4660; standby polls end silent (or a boot refuses first)
			hl:note("pjlink", { outcome = o })
			assert.equal(0, hl:copy("pjlink").rests)
			hl:note("pjlink", { outcome = "connect_timeout" })
			-- the next wake: the projector greets late again
			busy_until_rest(hl)
			local c = hl:copy("pjlink")
			assert.equal(1, c.rests, "a starting projector's first rest, not its second")
			assert.equal(1000 + 2 * config.PJLINK_REST_MS, c.rest_until, "the rest is back to its first length")
		end)
	end
end)
