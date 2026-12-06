-- Beta 4, the 2.0 contract's §12 H2 (#61): "Instant updates off" after a Control4 Off. The driver counts an input
-- change a read saw with no %2INPT= datagram before it (v1-design S4) only when the read came from outside an input
-- sequence, the device can hear UDP 4352, the projector is steadily On (observed ON, no power intent running), and the
-- previous and the new value are both inputs of section 3.4 (not "android" or "other"). Two such misses raise the
-- Attention item; only a datagram resets the count, and leaving On does not. The driver end to end against the fake
-- projector (tests/helpers/fake_projector.lua) through the fake runtime; placeholders only.

local fake = require("helpers.fake_c4")
local fake_projector = require("helpers.fake_projector")
local log = require("common.log")
local config = require("projector.config")

local DRIVER = "awol_ltv3500"
local HOST, CONTROLLER = "10.0.2.160", "10.0.2.10"
local MAC = "00:00:5e:00:53:01"
local PROXY = 5001

-- The Attention item: beta 3's text ("Instant updates off: set its PJLink remote IP to …", cut at the row's width) or
-- beta 4's short one ("Set PJLink remote IP to …"); also read from the ATTENTION variable, which is not cut.
local function item(env)
	local row = tostring(env.Properties["Attention"])
	local var = env.C4.variables and env.C4.variables.ATTENTION and tostring(env.C4.variables.ATTENTION.value) or ""
	for _, text in ipairs({ row, var }) do
		if text:find("Instant updates", 1, true) or text:find("remote IP", 1, true) then return true end
	end
	return false
end

-- A driver on the house's projector at 10.0.2.160, its MAC typed, Follow Address Off. opts.start "on" or "standby";
-- opts.notify true: the projector's remote IP is the controller (the house), so it sends its notifications there.
local function world(opts)
	opts = opts or {}
	local set = {}
	if opts.notify then set["settings.notify_ip"] = CONTROLLER end
	local pj = fake_projector.new({ set = set, start = opts.start or "on", host = HOST, controller = CONTROLLER })
	local env, c4 = fake.load_driver(DRIVER, { ["Follow Address"] = "Off", ["MAC Override"] = MAC })
	c4.network[6001] = { address = HOST, ports = {} }
	pj:attach(fake, c4)
	env.OnDriverInit("DIT_ADDING")
	env.OnDriverLateInit("DIT_ADDING")
	c4.advance(40000)
	return env, c4, pj
end

-- `ms` of fake time in steps of a second, failing at the first step that shows the item.
local function clean_for(env, c4, ms, what)
	local left = ms
	while left > 0 do
		local step = math.min(1000, left)
		c4.advance(step)
		left = left - step
		assert.is_false(item(env), what .. ": " .. tostring(env.Properties["Attention"]))
	end
end

describe("§12 H2: a missed input datagram counts only between inputs while steadily On", function()
	before_each(function() log.sink = function() end end)
	after_each(function()
		log.set_debug(false)
		fake.set_net_transport(nil)
	end)

	it("the house sequence (SET_INPUT, OFF, ON, SET_INPUT, OFF, then standby) raises nothing at any step", function()
		for _, notify in ipairs({ true, false }) do
			local env, c4 = world({ notify = notify })
			local tag = notify and "notifications on" or "notifications off"
			env.ReceivedFromProxy(PROXY, "SET_INPUT", { INPUT = 1001 })
			clean_for(env, c4, 30000, tag .. ", SET_INPUT")
			env.ReceivedFromProxy(PROXY, "OFF", {})
			clean_for(env, c4, 90000, tag .. ", OFF")
			assert.equal("Off", env.Properties["Power State"], tag)
			env.ReceivedFromProxy(PROXY, "ON", {})
			clean_for(env, c4, 120000, tag .. ", ON")
			assert.equal("On", env.Properties["Power State"], tag)
			env.ReceivedFromProxy(PROXY, "SET_INPUT", { INPUT = 1002 })
			clean_for(env, c4, 30000, tag .. ", SET_INPUT again")
			env.ReceivedFromProxy(PROXY, "OFF", {})
			clean_for(env, c4, 90000, tag .. ", OFF again")
			clean_for(env, c4, 150000, tag .. ", over two minutes in standby")
		end
	end)

	it("a Control4 Off's read for the power-off dialog (ERR3) never counts: Off, On, Off with notifications off",
		function()
			local env, c4 = world({ notify = false })
			for round = 1, 3 do
				env.ReceivedFromProxy(PROXY, "OFF", {})
				clean_for(env, c4, 90000, "OFF " .. round)
				env.ReceivedFromProxy(PROXY, "ON", {})
				clean_for(env, c4, 120000, "ON " .. round)
			end
			env.ReceivedFromProxy(PROXY, "OFF", {})
			clean_for(env, c4, 150000, "the last OFF, and standby")
		end)

	it("excursions to Android while On do not count, there or back", function()
		local env, c4, pj = world({ notify = false })
		for round = 1, 3 do
			pj:key("home")
			clean_for(env, c4, config.POLL_ON_MS + 5000, "to Android " .. round)
			pj:key(round % 2 == 1 and "pick_hdmi2" or "pick_hdmi1")
			clean_for(env, c4, config.POLL_ON_MS + 5000, "back from Android " .. round)
		end
	end)

	it("a remote-key Off stays clean, notifications on or off", function()
		for _, notify in ipairs({ true, false }) do
			local env, c4, pj = world({ notify = notify })
			for round = 1, 2 do
				pj:key("power")
				clean_for(env, c4, 120000, "remote power key " .. round)
				pj:key("power")
				clean_for(env, c4, 120000, "remote power key, the wake " .. round)
			end
		end
	end)

	it("the true positive still raises it: two changes between inputs while On with no datagram", function()
		local env, c4, pj = world({ notify = false })
		pj:key("pick_hdmi2")
		c4.advance(config.POLL_ON_MS + 5000)
		assert.is_false(item(env), "one miss is not enough")
		pj:key("pick_hdmi3")
		c4.advance(config.POLL_ON_MS + 5000)
		assert.is_true(item(env), tostring(env.Properties["Attention"]))
		-- leaving On does not reset the count: the finding stays until a datagram arrives
		env.ReceivedFromProxy(PROXY, "OFF", {})
		c4.advance(150000)
		assert.equal("Off", env.Properties["Power State"])
		assert.is_true(item(env), "kept while off: " .. tostring(env.Properties["Attention"]))
		-- a datagram resets it
		env.OnServerDataIn(101, "%2LKUP=" .. MAC:gsub(":", ""):upper() .. "\r", HOST, 4352)
		assert.is_false(item(env), "reset by a datagram: " .. tostring(env.Properties["Attention"]))
	end)

	it("a datagram before the change still makes it no miss (the change was announced)", function()
		local env, c4, pj = world({ notify = true })
		for _, key in ipairs({ "pick_hdmi2", "pick_hdmi3", "pick_hdmi1" }) do
			pj:key(key)
			clean_for(env, c4, config.POLL_ON_MS + 5000, key)
		end
	end)
end)
