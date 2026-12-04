-- The fake runtime itself: bindings, routing, the project model, the
-- Composer-side helpers, the url, timer, property and persistence fakes and
-- the colour maths. Two loaded drivers are two instances of the projector
-- driver (the project ships one driver); a driver with a proxy is one the
-- spec describes with fake.define_driver. Ported from the owner's Modern
-- Forms project (corytron/c4-modernforms-driver,
-- tests/spec/fake_harness_spec.lua at b73ec58), whose driver brought two
-- proxies of its own.
--
-- The projector driver declares one proxy, a projector on binding 5001 (2.0)
-- (src/awol_ltv3500/driver.xml), so a runtime of it owns proxy device 3001
-- (OWN_PROXY) and the first proxy AddDevice hands out is 3002 (NEXT_PROXY).
-- The specs of the proxy bookkeeping between runtimes give a loaded runtime
-- the file of a defined driver with two proxies (as_pair_driver below), whose
-- proxies then take the first ids, 3001 and 3002.

local fake = require("helpers.fake_c4")
local log = require("common.log")

local DRIVER = "awol_ltv3500"
local NAME = "AWOL Vision LTV-3500 Pro Projector (community)"

-- A light_v2 device and a TV device this project does not ship, as Composer
-- would read them from their driver.xml.
local LIGHT_XML = [[
<devicedata>
	<name>Example Light</name>
	<proxies>
		<proxy proxybindingid="5001" name="Example Light">light_v2</proxy>
	</proxies>
</devicedata>]]
local TV_XML = [[
<devicedata>
	<name>Example TV</name>
	<proxies>
		<proxy proxybindingid="5002" name="Example TV">tv</proxy>
	</proxies>
</devicedata>]]

-- A combo driver names itself as its proxy and has no proxy device; a driver
-- with two proxies; and one written with a bare <proxy> element, which sits
-- on the default 5001.
local COMBO_XML = [[
<devicedata>
	<name>Example Combo</name>
	<proxies>
		<proxy proxybindingid="5001" name="Example Combo">example_combo</proxy>
	</proxies>
</devicedata>]]
local PAIR_XML = [[
<devicedata>
	<name>Example Pair</name>
	<proxies>
		<proxy proxybindingid="5001" name="Example Pair" primary="True">tv</proxy>
		<proxy proxybindingid="5002" name="Example Pair Light">light_v2</proxy>
	</proxies>
</devicedata>]]
local BARE_XML = [[
<devicedata>
	<name>Example Bare</name>
	<proxies>
		<proxy>light_v2</proxy>
		<proxy proxybindingid="5003" name="Example Bare TV">tv</proxy>
	</proxies>
</devicedata>]]

-- The runtime's own proxy device (the projector driver's tv proxy), and the
-- first proxy id AddDevice hands out in a spec with one runtime.
local OWN_PROXY = 3001
local NEXT_PROXY = 3002
local FIRST_PROXY = 3001   -- the first proxy id of a fresh project

-- The binding fake.pair makes when a spec asks for one.
local BIND = { provider_binding = 1, consumer_binding = 1, class = "EXAMPLE_LINK" }

-- A projector (15) and a second projector bound to it; the second is 2001.
local function pair_up(opts)
	local provider = fake.load_driver(DRIVER, {})
	local consumer = fake.load_driver(DRIVER, {})
	local id = fake.pair(provider, consumer, opts or { bind = BIND })
	return provider, consumer, id
end

-- A loaded runtime registered as example_pair (two proxies) from now on:
-- its file is what the project registers it as (fake.reset_project and
-- fake.pair read it), and the projector driver has no proxy of its own.
local function as_pair_driver(env)
	env.C4.driver_file = "example_pair.c4z"
end

-- Sorted keys of a table.
local function keys(t)
	local out = {}
	for k in pairs(t) do out[#out + 1] = k end
	table.sort(out)
	return out
end

local function clear(t)
	for i = #t, 1, -1 do t[i] = nil end
end

-- The ids of the protocol devices in the project: everything but the proxies.
local function protocols()
	local out = {}
	for id, rec in pairs(fake.project.devices) do
		if not rec.protocol_id then out[#out + 1] = id end
	end
	table.sort(out)
	return out
end

-- Record every OnBindingChanged of an env as { who, ...its five params }.
local function watch_bindings(env, who, into)
	env.OnBindingChanged = function(...) into[#into + 1] = { who, ... } end
end

describe("fake C4 harness", function()
	before_each(function()
		log.sink = function() end
		fake.define_driver("example_light", LIGHT_XML)
		fake.define_driver("example_tv", TV_XML)
		fake.define_driver("example_combo", COMBO_XML)
		fake.define_driver("example_pair", PAIR_XML)
		fake.define_driver("example_bare", BARE_XML)
	end)

	after_each(function()
		fake.define_driver("example_light", nil)
		fake.define_driver("example_tv", nil)
		fake.define_driver("example_combo", nil)
		fake.define_driver("example_pair", nil)
		fake.define_driver("example_bare", nil)
	end)

	describe("pairs", function()
		it("binds two loaded drivers and answers the bound-device lookups", function()
			local provider, consumer, id = pair_up()
			assert.equal(2001, id)
			-- The value is the driver's <name>, not the Composer name [verified: hardware].
			assert.same({ [2001] = NAME }, provider.C4:GetBoundConsumerDevices(15, 1))
			assert.equal(15, consumer.C4:GetBoundProviderDevice(2001, 1))
			assert.is_nil(provider.C4:GetBoundConsumerDevices(15, 2))
			assert.same({ { 15, 1, 2001, 1, "EXAMPLE_LINK" } }, provider.C4.calls_to("Bind"))
		end)

		it("binds nothing without opts.bind, shares one table, and wants a class for a bind", function()
			local provider, consumer, id = pair_up({})
			assert.equal(2001, id)
			assert.equal(0, #provider.C4.bindings)
			assert.equal(provider.C4.bindings, consumer.C4.bindings, "one shared table")
			local a = fake.load_driver(DRIVER, {})
			local b = fake.load_driver(DRIVER, {})
			assert.has_error(function() fake.pair(a, b, { bind = {} }) end, "fake.pair: opts.bind needs the binding's class")
		end)

		it("binds the bindings opts.bind names", function()
			local provider, consumer, id = pair_up({ bind = { provider_binding = 7, consumer_binding = 2, class = "X" } })
			assert.same({ [id] = NAME }, provider.C4:GetBoundConsumerDevices(15, 7))
			assert.equal(15, consumer.C4:GetBoundProviderDevice(id, 2))
			assert.is_nil(consumer.C4:GetBoundProviderDevice(id, 1))
		end)

		it("routes SendToDevice between the pair with stringified params", function()
			local provider, consumer, id = pair_up()
			local got, saw_c4
			consumer.ExecuteCommand = function(command, params)
				got = { command, params }
				saw_c4 = rawget(_G, "C4")
			end
			fake.as(provider, function() provider.C4:SendToDevice(id, "EXAMPLE_STATE", { input = 3, on = true }) end)
			assert.equal(1, fake.pump())
			assert.same({ "EXAMPLE_STATE", { input = "3", on = "true" } }, got)
			assert.equal(consumer.C4, saw_c4, "receiver ran with its own C4")
			assert.equal(0, fake.pump())
		end)

		it("runs each driver's timers with its own globals once paired", function()
			local provider, consumer = pair_up()
			local seen
			fake.as(consumer, function()
				consumer.C4:SetTimer(100, function() seen = rawget(_G, "C4") end)
			end)
			fake.as(provider, function()
				assert.equal(1, consumer.C4.fire_timers())
				assert.equal(provider.C4, rawget(_G, "C4"), "the caller's globals are back afterwards")
			end)
			assert.equal(consumer.C4, seen)
		end)
	end)

	it("keeps SendToDevice's two flags readable but out of the message", function()
		local c4 = fake.install_c4()
		c4:SendToDevice(16, "EXAMPLE", { a = 1 }, true, false)
		assert.same({ { id = 16, command = "EXAMPLE", params = { a = 1 } } }, c4.sent)
		assert.is_true(c4.sent[1].allow_empty)
		assert.is_false(c4.sent[1].log_command)
		assert.same({ { 16, "EXAMPLE", { a = 1 } } }, c4.calls_to("SendToDevice"))
		assert.equal(0, fake.pump(), "nobody loaded at 16: nothing delivered")
	end)

	it("AddDevice hands back ascending ids and records the request", function()
		local c4 = fake.install_c4()
		local ids, infos = {}, {}
		c4:AddDevice("example_light.c4z", 7, "Desk", function(id, info) ids[#ids + 1] = id; infos[#infos + 1] = info end)
		c4:AddDevice("example_light.c4z", function(id, info) ids[#ids + 1] = id; infos[#infos + 1] = info end)
		assert.same({ 2001, 2002 }, ids)
		assert.same({ {}, {} }, infos, "the callback's info table stays empty")
		assert.equal("Desk", c4.added[1].name)
		assert.same({ { "example_light.c4z", 7, "Desk" }, { "example_light.c4z" } }, c4.calls_to("AddDevice"))
	end)

	it("colour conversions round-trip to within a few percent", function()
		local c4 = fake.install_c4()
		for _, k in ipairs({ 2000, 2700, 4000, 6500 }) do
			local x, y = c4:ColorCCTtoXY(k)
			local back = c4:ColorXYtoCCT(x, y)
			assert.is_true(math.abs(back - k) / k < 0.05, string.format("%d K -> %.4f,%.4f -> %.0f K", k, x, y, back))
		end
	end)

	describe("define_driver", function()
		it("refuses to stand in for a driver this project ships, and forgets a definition given nil", function()
			assert.has_error(function() fake.define_driver(DRIVER, LIGHT_XML) end)
			fake.define_driver("example_light", nil)
			local c4 = fake.install_c4()
			c4:AddDevice("example_light.c4z", function() end)
			assert.same({ name = "example_light", room_id = 7, c4i = "example_light.c4z", driver_name = "example_light" },
				fake.project.devices[2001], "unknown again: base name, no proxy")
		end)
	end)

	describe("load_driver", function()
		it("loads a driver with its declared properties and points the globals at it", function()
			local env, c4 = fake.load_driver(DRIVER, { ["Debug Mode"] = "On" }, { device_id = 2101 })
			assert.equal("On", env.Properties["Debug Mode"])
			assert.equal("", env.Properties["Driver Version"])
			assert.equal(c4, rawget(_G, "C4"))
			assert.equal(env.Properties, rawget(_G, "Properties"))
			assert.equal(2101, c4:GetDeviceID())
			assert.equal("awol_ltv3500.c4z", c4:GetDriverFileName())
			assert.is_function(env.OnDriverLateInit)
			assert.is_nil(rawget(_G, "OnDriverLateInit"), "the driver's globals stay in its env")
		end)

		it("refuses a property its driver.xml does not declare", function()
			assert.has_error(function() fake.load_driver(DRIVER, { ["No Such Row"] = "x" }) end,
				"property not declared in driver.xml: No Such Row")
		end)

		it("reads the declared properties and defaults, the DEV-ONLY ones included", function()
			local props = fake.declared_properties(DRIVER)
			assert.equal("", props["Driver Version"])
			assert.equal("Off", props["Debug Mode"])
			assert.equal("", props["Dev Server"], "a DEV-ONLY row is in the source xml")
			assert.is_nil(props["No Such Row"])
		end)
	end)

	describe("project", function()
		it("starts every runtime with the default room and the runtime's own device", function()
			local c4 = fake.install_c4()
			assert.same({ name = "Example Room", floor_id = 3, floor_name = "Main" }, fake.project.rooms[7])
			assert.same({ 7 }, keys(fake.project.rooms))
			assert.equal(7, c4:RoomGetId())
			assert.equal(NAME, c4:GetDeviceDisplayName())
			local own = fake.project.devices[15]
			assert.same({ NAME, 7, "awol_ltv3500.c4z", NAME }, { own.name, own.room_id, own.c4i, own.driver_name })
			assert.same({ 15 }, protocols())
			assert.same({ 15, OWN_PROXY }, keys(fake.project.devices), "the projector driver brings its projector proxy")
			assert.same({ proxy_id = OWN_PROXY, proxy_binding = 5001 }, { proxy_id = own.proxy_id,
				proxy_binding = own.proxy_binding })
			assert.same({ name = NAME, room_id = 7, c4i = "projector.c4i", protocol_id = 15, driver_name = NAME },
				fake.project.devices[OWN_PROXY])
			assert.same({ [OWN_PROXY] = NAME }, c4:GetBoundConsumerDevices(15, 5001))
			assert.same({ [OWN_PROXY] = NAME }, c4:GetBoundConsumerDevices(0, 5001), "0 is this device [API 32/_3]")
			assert.equal(15, c4:GetBoundProviderDevice(OWN_PROXY, 5001))
			c4:Bind(77, 1, 15, 2, "EXAMPLE_LINK")
			assert.equal(77, c4:GetBoundProviderDevice(0, 2), "0 is this device [API 32/_4]")
			assert.equal("awol_ltv3500.c4z", c4:GetDriverFileName())
		end)

		it("gives a combo driver, whose proxy is the driver itself, no proxy device", function()
			local c4 = fake.install_c4()
			c4:AddDevice("example_combo.c4z", 7, "Combined", function() end)
			assert.same({ name = "Combined", room_id = 7, c4i = "example_combo.c4z", driver_name = "Example Combo" },
				fake.project.devices[2001])
			assert.same({ 15, 2001 }, protocols())
			assert.is_nil(c4:GetBoundConsumerDevices(2001, 5001))
			assert.is_nil(c4:GetDevices({ DeviceIds = "2001" })[2001].proxies)
		end)

		it("gives a driver with a proxy its proxy device on the binding its xml names", function()
			local _, c4 = fake.load_driver(DRIVER, {})
			c4:AddDevice("example_light.c4z", 7, "Ceiling Light", function() end)
			assert.same({ name = "Ceiling Light", room_id = 7, c4i = "example_light.c4z", proxy_id = NEXT_PROXY,
				proxy_binding = 5001, driver_name = "Example Light" }, fake.project.devices[2001])
			assert.same({ name = "Ceiling Light", room_id = 7, c4i = "light_v2.c4i", protocol_id = 2001,
				driver_name = "Example Light" }, fake.project.devices[NEXT_PROXY])
			assert.same({ [NEXT_PROXY] = "Example Light" }, c4:GetBoundConsumerDevices(2001, 5001))
			assert.equal(2001, c4:GetBoundProviderDevice(NEXT_PROXY, 5001))
			assert.is_nil(c4:GetBoundProviderDevice(NEXT_PROXY, 1))
			assert.equal(0, #c4.bindings, "the proxy binding is implied, not listed")

			c4:AddDevice("example_tv.c4z", 7, "Wall TV", function() end)
			assert.same({ name = "Wall TV", room_id = 7, c4i = "example_tv.c4z", proxy_id = NEXT_PROXY + 1,
				proxy_binding = 5002, driver_name = "Example TV" }, fake.project.devices[2002])
			assert.equal("tv.c4i", fake.project.devices[NEXT_PROXY + 1].c4i)
			assert.same({ [NEXT_PROXY + 1] = "Example TV" }, c4:GetBoundConsumerDevices(2002, 5002))
			assert.is_nil(c4:GetBoundConsumerDevices(2002, 5001))
		end)

		it("resets when a runtime is loaded; pair registers both drivers at their final ids", function()
			local provider = fake.load_driver(DRIVER, {})
			fake.add_room(8, "Second Room")
			local consumer = fake.load_driver(DRIVER, {})
			assert.is_nil(fake.project.rooms[8], "a new runtime starts a new project")
			assert.equal(consumer.C4, rawget(_G, "C4"))

			local id = fake.pair(provider, consumer)
			assert.equal(2001, id)
			assert.same({ 15, 2001 }, protocols())
			assert.same({ 15, 2001, OWN_PROXY, OWN_PROXY + 1 }, keys(fake.project.devices),
				"the consumer's placeholder at 15 is gone; its proxy id went back to the provider")
			assert.equal("awol_ltv3500.c4z", fake.project.devices[15].c4i)
			assert.same({ OWN_PROXY, OWN_PROXY + 1 }, { fake.proxy_id(provider), fake.proxy_id(consumer) })
			assert.equal(NAME, provider.C4:GetDeviceDisplayName(2001))
			assert.equal(2001, consumer.C4:GetDeviceID())
		end)

		it("keeps the entry AddDevice made when pair reuses its id", function()
			local consumer = fake.load_driver(DRIVER, {}, { device_id = 2001 })
			local provider = fake.load_driver(DRIVER, {})
			provider.C4:AddDevice("awol_ltv3500.c4z", 7, "Second Projector", function() end)
			fake.pair(provider, consumer, { consumer_id = 2001 })
			assert.same({ 15, 2001 }, protocols())
			assert.equal("Second Projector", consumer.C4:GetDeviceDisplayName())
			assert.equal(2002, provider.C4.next_device_id, "consumer_id takes no id from the provider")
		end)

		it("reset_project keeps the loaded drivers and drops everything else", function()
			local provider, _, id = pair_up()
			fake.add_room(8, "Second Room")
			provider.C4:AddDevice("example_light.c4z", 8, "Ceiling Light", function() end)
			fake.move_device(id, 8)
			fake.reset_project()
			assert.same({ 7 }, keys(fake.project.rooms))
			assert.same({ 15, id }, protocols())
			assert.equal(7, fake.project.devices[id].room_id)
		end)

		it("AddDevice registers the device and its proxy in the room it was given", function()
			local c4 = fake.install_c4()
			fake.add_room(8, "Second Room", 4, "Upstairs")
			c4:AddDevice("example_light.c4z", 8, "Ceiling Light", function() end)
			assert.same({ name = "Ceiling Light", room_id = 8, c4i = "example_light.c4z", proxy_id = NEXT_PROXY,
				proxy_binding = 5001, driver_name = "Example Light" }, fake.project.devices[2001])
			assert.same({ name = "Ceiling Light", room_id = 8, c4i = "light_v2.c4i", protocol_id = 2001,
				driver_name = "Example Light" }, fake.project.devices[NEXT_PROXY])

			-- No room: the caller's; no name: the driver's <name>.
			c4:AddDevice("example_light.c4z", function() end)
			assert.equal(7, fake.project.devices[2002].room_id)
			assert.equal("Example Light", fake.project.devices[2002].name)
			assert.equal(NEXT_PROXY + 1, fake.project.devices[2002].proxy_id)

			-- A driver neither under src/ nor defined: base name, no proxy.
			c4:AddDevice("driver_properties.c4z", function() end)
			assert.same({ name = "driver_properties", room_id = 7, c4i = "driver_properties.c4z",
				driver_name = "driver_properties" }, fake.project.devices[2003])

			assert.has_error(function() c4:AddDevice("example_light.c4z", 99, function() end) end,
				"C4:AddDevice: unknown room 99; fake.add_room() it first")
		end)

		it("moves devices and renames and deletes rooms", function()
			local c4 = fake.install_c4()
			fake.add_room(8, "Second Room")
			c4:AddDevice("example_light.c4z", 7, "Lamp", function() end)
			fake.move_device(NEXT_PROXY, 8)  -- by proxy id: both halves move
			assert.equal(8, fake.project.devices[2001].room_id)
			assert.equal(8, fake.project.devices[NEXT_PROXY].room_id)
			fake.move_device(15, 8)
			assert.equal(8, c4:RoomGetId(), "the room containing this driver")
			assert.equal(8, fake.project.devices[15].room_id)

			fake.rename_room(8, "Renamed Room")
			assert.equal("Renamed Room", c4:GetDevices({ DeviceIds = "2001" })[2001].roomName)

			assert.has_error(function() fake.delete_room(8) end)  -- still holds devices
			fake.delete_room(7)
			assert.same({ 8 }, keys(fake.project.rooms))
			assert.has_error(function() fake.move_device(2001, 7) end)
			assert.has_error(function() fake.add_room(8, "Again") end)
			assert.has_error(function() fake.rename_room(7, "Gone") end)
		end)
	end)

	describe("several proxies per driver", function()
		it("gives each <proxy> its own proxy device, in the order declared, bound on its own binding", function()
			local c4 = fake.install_c4()
			c4:AddDevice("example_pair.c4z", 7, "Pair", function() end)
			local tv, light = NEXT_PROXY, NEXT_PROXY + 1
			assert.same({ name = "Pair", room_id = 7, c4i = "example_pair.c4z", driver_name = "Example Pair",
				proxy_id = tv, proxy_binding = 5001, more_proxies = { { id = light, binding = 5002 } } },
				fake.project.devices[2001])
			assert.same({ name = "Pair", room_id = 7, c4i = "tv.c4i", protocol_id = 2001, driver_name = "Example Pair" },
				fake.project.devices[tv])
			assert.same({ name = "Pair", room_id = 7, c4i = "light_v2.c4i", protocol_id = 2001,
				driver_name = "Example Pair" }, fake.project.devices[light])
			assert.same({ [tv] = "Example Pair" }, c4:GetBoundConsumerDevices(2001, 5001))
			assert.same({ [light] = "Example Pair" }, c4:GetBoundConsumerDevices(2001, 5002))
			assert.is_nil(c4:GetBoundConsumerDevices(2001, 5003))
			assert.equal(2001, c4:GetBoundProviderDevice(tv, 5001))
			assert.equal(2001, c4:GetBoundProviderDevice(light, 5002))
			assert.is_nil(c4:GetBoundProviderDevice(tv, 5002), "a proxy is bound on its own binding only")
			assert.is_nil(c4:GetBoundProviderDevice(light, 5001))
			assert.equal(0, #c4.bindings, "the proxy bindings are implied, not listed")
			assert.same({ [tv] = { deviceName = "Pair", driverFileName = "tv.c4i" },
				[light] = { deviceName = "Pair", driverFileName = "light_v2.c4i" } },
				c4:GetDevices({ DeviceIds = "2001" })[2001].proxies)
			assert.same({ [tv] = "Pair" }, c4:GetDevicesByC4iName("tv.c4i"), "the pair's tv proxy")
			assert.same({ [OWN_PROXY] = NAME }, c4:GetDevicesByC4iName("projector.c4i"), "the projector's own proxy")
		end)

		it("answers fake.proxy_id for each binding of a loaded driver, the first declared without one", function()
			local env = fake.load_driver(DRIVER, {})
			assert.equal(OWN_PROXY, fake.proxy_id(env), "the projector driver's tv proxy")
			assert.equal(OWN_PROXY, fake.proxy_id(env, 5001))
			assert.is_nil(fake.proxy_id(env, 5002))
			as_pair_driver(env)
			fake.reset_project()
			local tv, light = FIRST_PROXY, FIRST_PROXY + 1
			assert.equal(tv, fake.proxy_id(env, 5001))
			assert.equal(light, fake.proxy_id(env, 5002))
			assert.equal(light, fake.proxy_id(env, "5002"), "a numeric string names the same binding")
			assert.is_nil(fake.proxy_id(env, 5003))
			assert.equal(tv, fake.proxy_id(env))
			assert.is_nil(fake.proxy_id({ C4 = { device_id = 99 } }, 5001), "no such device")
			assert.same({ [tv] = "Example Pair" }, env.C4:GetBoundConsumerDevices(15, 5001))
			assert.same({ [light] = "Example Pair" }, env.C4:GetBoundConsumerDevices(15, 5002))
			assert.equal(15, env.C4:GetBoundProviderDevice(light, 5002))
			assert.is_nil(env.C4:GetBoundProviderDevice(light, 5001))
		end)

		it("keeps the proxy ids apart across a pair: the consumer's follow the provider's", function()
			local provider = fake.load_driver(DRIVER, {})
			local consumer = fake.load_driver(DRIVER, {})
			as_pair_driver(provider)
			as_pair_driver(consumer)
			fake.reset_project()
			assert.same({ FIRST_PROXY, FIRST_PROXY + 1 }, { fake.proxy_id(consumer, 5001), fake.proxy_id(consumer, 5002) },
				"the consumer's placeholder at 15 holds the first ids")
			local id = fake.pair(provider, consumer, {})
			assert.equal(2001, id)
			assert.same({ 15, 2001, 3001, 3002, 3003, 3004 }, keys(fake.project.devices),
				"the consumer's proxies follow the provider's: the placeholder's ids went back")
			assert.same({ FIRST_PROXY, FIRST_PROXY + 1 }, { fake.proxy_id(provider, 5001), fake.proxy_id(provider, 5002) })
			assert.same({ FIRST_PROXY + 2, FIRST_PROXY + 3 },
				{ fake.proxy_id(consumer, 5001), fake.proxy_id(consumer, 5002) })
			assert.same({ [FIRST_PROXY + 3] = "Example Pair" }, consumer.C4:GetBoundConsumerDevices(2001, 5002))
		end)

		it("reads a bare <proxy> as binding 5001 and mixed forms in document order", function()
			local c4 = fake.install_c4()
			c4:AddDevice("example_bare.c4z", 7, "Bare", function() end)
			local rec = fake.project.devices[2001]
			assert.same({ NEXT_PROXY, 5001, { { id = NEXT_PROXY + 1, binding = 5003 } } },
				{ rec.proxy_id, rec.proxy_binding, rec.more_proxies })
			assert.equal("light_v2.c4i", fake.project.devices[NEXT_PROXY].c4i)
			assert.equal("tv.c4i", fake.project.devices[NEXT_PROXY + 1].c4i)
		end)

		it("moves a device with all its proxies, and deletes it with them and the bindings on any of them", function()
			local c4 = fake.install_c4()
			fake.add_room(8, "Second Room")
			c4:AddDevice("example_pair.c4z", 7, "Pair", function() end)
			fake.move_device(NEXT_PROXY + 1, 8) -- by the second proxy's id
			assert.same({ 8, 8, 8 }, { fake.project.devices[2001].room_id, fake.project.devices[NEXT_PROXY].room_id,
				fake.project.devices[NEXT_PROXY + 1].room_id })
			c4:Bind(NEXT_PROXY + 1, 5002, 7, 1, "LIGHT_V2")
			local removed = fake.delete_device(2001)
			assert.equal(NEXT_PROXY, removed.proxy_id)
			assert.same({ 15, OWN_PROXY }, keys(fake.project.devices))
			assert.equal(0, #c4.bindings, "a binding on the second proxy goes too")
		end)
	end)

	describe("GetDevices", function()
		local c4

		before_each(function()
			c4 = fake.install_c4()
			fake.add_room(8, "Second Room")
			fake.add_room(9, "Third Room", 4, "Upstairs")
			c4:AddDevice("example_light.c4z", 8, "Ceiling Light", function() end)   -- 2001, proxy NEXT_PROXY
			c4:AddDevice("example_light.c4z", 9, "Wall Light", function() end)      -- 2002, the proxy after it
		end)

		it("filters by a comma-delimited DeviceIds string, proxy ids included", function()
			local got = c4:GetDevices({ DeviceIds = "2001, " .. (NEXT_PROXY + 1) })
			assert.same({
				[2001] = { deviceName = "Ceiling Light", roomId = 8, roomName = "Second Room",
					driverFileName = "example_light.c4z",
					proxies = { [NEXT_PROXY] = { deviceName = "Ceiling Light", driverFileName = "light_v2.c4i" } } },
				[NEXT_PROXY + 1] = { deviceName = "Wall Light", roomId = 9, roomName = "Third Room",
					driverFileName = "light_v2.c4i",
					protocol = { [2002] = { deviceName = "Wall Light", driverFileName = "example_light.c4z" } } },
			}, got)
			assert.same({ { { DeviceIds = "2001, " .. (NEXT_PROXY + 1) } } }, c4.calls_to("GetDevices"))
			assert.same({}, c4:GetDevices({ DeviceIds = "99" }))
		end)

		it("filters by C4iNames: the protocol devices of that driver, a proxies key only with proxies", function()
			assert.same({ 2001, 2002 }, keys(c4:GetDevices({ C4iNames = "example_light.c4z" })))
			local own = c4:GetDevices({ C4iNames = "awol_ltv3500.c4z" })
			assert.same({ 15 }, keys(own))
			assert.same({ [OWN_PROXY] = { deviceName = NAME, driverFileName = "projector.c4i" } }, own[15].proxies,
				"the projector driver's projector proxy")
			c4:AddDevice("example_pair.c4z", 7, "Pair", function() end)
			assert.same({ [NEXT_PROXY + 2] = { deviceName = "Pair", driverFileName = "tv.c4i" },
				[NEXT_PROXY + 3] = { deviceName = "Pair", driverFileName = "light_v2.c4i" } },
				c4:GetDevices({ C4iNames = "example_pair.c4z" })[2003].proxies, "every proxy of a driver that has two")
			c4:AddDevice("example_combo.c4z", 7, "Combined", function() end)
			assert.same({ [2004] = { deviceName = "Combined", roomId = 7, roomName = "Example Room",
				driverFileName = "example_combo.c4z" } }, c4:GetDevices({ C4iNames = "example_combo.c4z" }),
				"no proxies key without proxies")
			assert.same({ 15, 2001, 2002 }, keys(c4:GetDevices({ C4iNames = "awol_ltv3500.c4z,example_light.c4z" })))
			assert.same({ NEXT_PROXY, NEXT_PROXY + 1, NEXT_PROXY + 3 }, keys(c4:GetDevices({ C4iNames = "light_v2.c4i" })))
		end)

		it("narrows by location: a room, a floor, the building or site", function()
			local lights = { C4iNames = "example_light.c4z" }
			assert.same({ 2002 }, keys(c4:GetDevices(lights, "9")))
			assert.same({ 2002 }, keys(c4:GetDevices(lights, 4)), "floor Upstairs")
			assert.same({ 2001, 2002 }, keys(c4:GetDevices(lights, "3,9")))
			assert.same({ 2001, 2002 }, keys(c4:GetDevices(lights, 2)), "the building")
			assert.same({}, keys(c4:GetDevices(lights, 99)))
			assert.same({ 7, 15, OWN_PROXY }, keys(c4:GetDevices({}, 7)), "the room, the projector and its proxy in it")
		end)

		it("returns everything, rooms included, for an empty or missing filter", function()
			local got = c4:GetDevices({})
			assert.same({ 7, 8, 9, 15, 2001, 2002, OWN_PROXY, NEXT_PROXY, NEXT_PROXY + 1 }, keys(got))
			assert.same({ deviceName = "Second Room", roomId = 8, roomName = "Second Room",
				driverFileName = "roomdevice.c4i" }, got[8])
			assert.same(keys(got), keys(c4:GetDevices()))
			assert.same({ 7, 8, 9 }, keys(c4:GetDevices({ C4iNames = "roomdevice.c4i" })))
		end)

		it("refuses a table of ids and unknown filter keys, as the controller does", function()
			assert.has_error(function() c4:GetDevices({ DeviceIds = { 2001 } }) end, "DeviceIds should be a string")
			assert.has_error(function() c4:GetDevices({ C4iNames = { "example_light.c4z" } }) end,
				"C4iNames should be a string")
			assert.has_error(function() c4:GetDevices({ c4iNames = "example_light.c4z" }) end)
			assert.has_error(function() c4:GetDevices("example_light.c4z") end)
		end)
	end)

	describe("project lookups", function()
		it("GetDevicesByC4iName lists devices by driver file and rooms through roomdevice.c4i", function()
			local c4 = fake.install_c4()
			fake.add_room(8, "Second Room")
			c4:AddDevice("example_light.c4z", 8, "Ceiling Light", function() end)
			assert.same({ [2001] = "Ceiling Light" }, c4:GetDevicesByC4iName("example_light.c4z"))
			assert.same({ [NEXT_PROXY] = "Ceiling Light" }, c4:GetDevicesByC4iName("light_v2.c4i"))
			assert.same({ [15] = NAME }, c4:GetDevicesByC4iName("awol_ltv3500.c4z"))
			assert.same({ [OWN_PROXY] = NAME }, c4:GetDevicesByC4iName("projector.c4i"), "the projector's own proxy")
			assert.same({ [7] = "Example Room", [8] = "Second Room" }, c4:GetDevicesByC4iName("roomdevice.c4i"))
			assert.same({}, c4:GetDevicesByC4iName("nothing.c4z"))
			assert.same({ { "example_light.c4z" } }, { c4.calls_to("GetDevicesByC4iName")[1] })
		end)

		it("GetProjectHierarchy nests the tree with the controller's numeric types", function()
			local c4 = fake.install_c4()
			fake.add_room(8, "Second Room")
			fake.add_room(9, "Third Room", 4, "Upstairs")
			local second, third = { name = "Second Room", type = 8 }, { name = "Third Room", type = 8 }
			local upstairs = { name = "Upstairs", type = 4, [9] = third }
			assert.same({ [1] = { name = "Home", type = 2, [2] = { name = "House", type = 3,
				[3] = { name = "Main", type = 4, [7] = { name = "Example Room", type = 8 }, [8] = second },
				[4] = upstairs } } }, c4:GetProjectHierarchy())
			assert.same({ [4] = upstairs }, c4:GetProjectHierarchy(4))
			assert.same({ [8] = second }, c4:GetProjectHierarchy("8"))
			assert.same({}, c4:GetProjectHierarchy(99))
			assert.same({ site = 2, building = 3, floor = 4, room = 8 }, fake.location_types)
		end)

		it("GetDeviceDisplayName answers for protocol and proxy ids, nil for strangers", function()
			local c4 = fake.install_c4()
			c4:AddDevice("example_light.c4z", 7, "Ceiling Light", function() end)
			assert.equal("Ceiling Light", c4:GetDeviceDisplayName(2001))
			assert.equal("Ceiling Light", c4:GetDeviceDisplayName(NEXT_PROXY))
			assert.equal(NAME, c4:GetDeviceDisplayName())
			assert.is_nil(c4:GetDeviceDisplayName(99))
			assert.equal(4, #c4.calls_to("GetDeviceDisplayName"))
		end)

		it("RenameDevice records the rename and applies it to the id named only", function()
			local c4 = fake.install_c4()
			c4:AddDevice("example_light.c4z", 7, "Ceiling Light", function() end)
			c4:RenameDevice(NEXT_PROXY, "Screen Light")
			assert.same({ { id = NEXT_PROXY, name = "Screen Light" } }, c4.renamed)
			assert.same({ { NEXT_PROXY, "Screen Light" } }, c4.calls_to("RenameDevice"))
			assert.equal("Screen Light", c4:GetDeviceDisplayName(NEXT_PROXY))
			assert.equal("Ceiling Light", c4:GetDeviceDisplayName(2001), "the protocol driver keeps its name")
			assert.equal("Screen Light", c4:GetDevices({ DeviceIds = "2001" })[2001].proxies[NEXT_PROXY].deviceName)
			assert.has_no.errors(function() c4:RenameDevice(99, "Ghost") end)
			assert.equal(2, #c4.renamed)
		end)
	end)

	describe("Bind and Unbind", function()
		it("tell both drivers of a pair, provider first, and mirror each other", function()
			local provider, consumer, id = pair_up({})
			local seen = {}
			watch_bindings(provider, "provider", seen)
			watch_bindings(consumer, "consumer", seen)

			provider.C4:Bind(15, 1, id, 1, "EXAMPLE_LINK")
			assert.same({
				{ "provider", 1, "EXAMPLE_LINK", true, id, 1 },
				{ "consumer", 1, "EXAMPLE_LINK", true, 15, 1 },
			}, seen)
			assert.equal(1, #consumer.C4.bindings, "one shared table")

			clear(seen)
			consumer.C4:Unbind(id, 1)
			assert.same({
				{ "provider", 1, "EXAMPLE_LINK", false, id, 1 },
				{ "consumer", 1, "EXAMPLE_LINK", false, 15, 1 },
			}, seen)
			assert.equal(0, #provider.C4.bindings)
			assert.is_nil(provider.C4:GetBoundConsumerDevices(15, 1))
			assert.is_nil(consumer.C4:GetBoundProviderDevice(id, 1))
			assert.same({ { id, 1 } }, consumer.C4.calls_to("Unbind"))

			clear(seen)
			consumer.C4:Unbind(id, 1)
			assert.same({}, seen, "nothing to unbind, nothing said")
		end)

		it("stay silent while one end is not a loaded driver, and for pair's own bind", function()
			local seen = {}
			local alone = fake.load_driver(DRIVER, {}, { device_id = 2001 })
			watch_bindings(alone, "alone", seen)
			alone.C4:Bind(15, 1, 2001, 1, "EXAMPLE_LINK")
			assert.equal(15, alone.C4:GetBoundProviderDevice(2001, 1))
			alone.C4:Unbind(2001, 1)
			assert.is_nil(alone.C4:GetBoundProviderDevice(2001, 1))
			assert.same({}, seen)

			local provider = fake.load_driver(DRIVER, {})
			local consumer = fake.load_driver(DRIVER, {})
			watch_bindings(provider, "provider", seen)
			watch_bindings(consumer, "consumer", seen)
			fake.pair(provider, consumer, { bind = BIND })
			assert.same({}, seen)
			assert.equal(1, #provider.C4.bindings)
		end)
	end)

	describe("link_keypad and unlink_keypad", function()
		it("bind a keypad button to a link and tell the driver alone, then take it away", function()
			local provider, consumer = pair_up({})
			local seen, saw_c4 = {}, nil
			watch_bindings(provider, "provider", seen)
			watch_bindings(consumer, "consumer", seen)
			local record = provider.OnBindingChanged
			provider.OnBindingChanged = function(...)
				saw_c4 = rawget(_G, "C4")
				record(...)
			end
			fake.link_keypad(provider, 200, 77, 3)
			assert.same({ { "provider", 200, "BUTTON_LINK", true, 77, 3 } }, seen)
			assert.equal(provider.C4, saw_c4, "the driver ran with its own globals")
			assert.same({ { provider = 15, provider_binding = 200, consumer = 77, consumer_binding = 3,
				class = "BUTTON_LINK" } }, provider.C4.bindings)
			assert.same({ [77] = "Device 77" }, provider.C4:GetBoundConsumerDevices(15, 200))
			assert.equal(15, provider.C4:GetBoundProviderDevice(77, 3))
			assert.equal(0, #provider.C4.calls_to("Bind"), "Composer binds, the driver does not")
			assert.is_nil(provider.C4:GetDeviceDisplayName(77))
			fake.project.devices[77] = { name = "Example Keypad", room_id = 7, c4i = "keypad.c4i",
				driver_name = "Example Keypad" }
			assert.equal("Example Keypad", provider.C4:GetDeviceDisplayName(77))
			assert.same({ [77] = "Example Keypad" }, provider.C4:GetBoundConsumerDevices(15, 200))

			clear(seen)
			fake.unlink_keypad(provider, 200, 77, 3)
			assert.same({ { "provider", 200, "BUTTON_LINK", false, 77, 3 } }, seen)
			assert.same({}, provider.C4.bindings)
			assert.is_nil(provider.C4:GetBoundConsumerDevices(15, 200))
			clear(seen)
			fake.unlink_keypad(provider, 200, 77, 3)
			assert.same({}, seen, "nothing linked, nothing said")
		end)

		it("let several keypads share a link, and unlink by keypad when no binding is named", function()
			local env = fake.load_driver(DRIVER, {})
			local seen = {}
			watch_bindings(env, "projector", seen)
			fake.link_keypad(env, 300, 77, 3)
			fake.link_keypad(env, 300, 78, 3)
			fake.link_keypad(env, 301, 77, 4)
			assert.same({ [77] = "Device 77", [78] = "Device 78" }, env.C4:GetBoundConsumerDevices(15, 300))
			clear(seen)
			fake.unlink_keypad(env, 300, 77)
			assert.same({ { "projector", 300, "BUTTON_LINK", false, 77, 3 } }, seen)
			assert.same({ [78] = "Device 78" }, env.C4:GetBoundConsumerDevices(15, 300))
			assert.same({ [77] = "Device 77" }, env.C4:GetBoundConsumerDevices(15, 301), "another link is not touched")
			clear(seen)
			fake.unlink_keypad(env, 300, 77, 9)
			assert.same({}, seen, "a binding the keypad does not have")
		end)

		it("want the arguments that make the binding", function()
			local env = fake.load_driver(DRIVER, {})
			assert.has_error(function() fake.link_keypad(env, 200, 77) end)
			assert.has_error(function() fake.unlink_keypad(env, 200) end)
		end)
	end)

	describe("delete_device", function()
		it("runs Composer's delete on a paired driver: callbacks, its last message, unbinding, gone", function()
			local provider, consumer, id = pair_up()
			local events = {}
			consumer.OnDriverRemovedFromProject = function()
				events[#events + 1] = { "removed", rawget(_G, "C4") == consumer.C4 }
				consumer.C4:SendToDevice(15, "EXAMPLE_GOODBYE", { device_id = id })
			end
			consumer.OnDriverDestroyed = function(dit) events[#events + 1] = { "destroyed", dit } end
			consumer.OnBindingChanged = function() error("the deleted driver hears nothing") end
			provider.ExecuteCommand = function(command, params) events[#events + 1] = { "provider", command, params } end
			watch_bindings(provider, "unbound", events)
			fake.as(consumer, function() consumer.C4:SetTimer(500, function() end) end)

			local removed = fake.delete_device(id)
			assert.same({
				{ "removed", true },
				{ "destroyed", "DIT_LOADED" },
				{ "provider", "EXAMPLE_GOODBYE", { device_id = tostring(id) } },
				{ "unbound", 1, "EXAMPLE_LINK", false, id, 1 },
			}, events)
			assert.equal(NAME, removed.name)
			assert.equal(0, #consumer.C4.active_timers(), "OnDriverDestroyed kills the timers")
			assert.same({}, provider.C4.bindings)
			assert.same({ 15, OWN_PROXY }, keys(fake.project.devices), "the consumer is gone, the provider stays")
			assert.is_nil(provider.C4:GetBoundConsumerDevices(15, 1))

			-- Messages to the dead id vanish; the id cannot be deleted twice.
			fake.as(provider, function() provider.C4:SendToDevice(id, "EXAMPLE_STATE", { input = "3" }) end)
			assert.equal(0, fake.pump())
			assert.has_error(function() fake.delete_device(id) end)
		end)

		it("accepts the proxy id and a device whose driver is not loaded; bindings on its proxy go too", function()
			local c4, env = fake.install_c4()
			c4:AddDevice("example_light.c4z", 7, "Ceiling Light", function() end)
			c4:Bind(15, 1, 2001, 1, "EXAMPLE_LINK")
			-- A second binding on the proxy side, as Director wires a light_v2 proxy.
			c4:Bind(NEXT_PROXY, 5001, 7, 1, "LIGHT_V2")
			local seen = {}
			watch_bindings(env, "projector", seen)
			local removed = fake.delete_device(NEXT_PROXY)
			assert.equal("Ceiling Light", removed.name)
			assert.equal(NEXT_PROXY, removed.proxy_id)
			assert.same({ { "projector", 1, "EXAMPLE_LINK", false, 2001, 1 } }, seen,
				"the side still in the project hears the unbinding; the proxy's other end is no runtime")
			assert.same({ 15, OWN_PROXY }, keys(fake.project.devices))
			assert.equal(0, #c4.bindings)
			assert.has_error(function() fake.delete_device(99) end)
		end)

		it("deleting the provider unbinds the consumer and leaves it in the project", function()
			local provider, consumer, id = pair_up()
			provider.OnDriverDestroyed = function() end
			local seen = {}
			watch_bindings(consumer, "consumer", seen)
			fake.delete_device(15)
			assert.same({ { "consumer", 1, "EXAMPLE_LINK", false, 15, 1 } }, seen)
			assert.same({ id }, protocols())
			assert.is_nil(fake.project.devices[15], "the provider left the project")
			assert.is_nil(consumer.C4:GetBoundProviderDevice(id, 1))
			assert.equal(7, consumer.C4:RoomGetId())
		end)
	end)

	it("custom_select calls a driver's list function with its globals in place", function()
		local provider, consumer = pair_up()
		provider.ListRooms = function(prefix)
			return { prefix .. tostring(rawget(_G, "C4") == provider.C4), tostring(C4:GetDeviceID()) }
		end
		fake.as(consumer, function()
			assert.same({ "mine: true", "15" }, fake.custom_select(provider, "ListRooms", "mine: "))
			assert.equal(consumer.C4, rawget(_G, "C4"), "globals restored afterwards")
		end)
		assert.has_error(function() fake.custom_select(provider, "NoSuchList") end)
	end)

	describe("url transfers", function()
		local URL = "http://10.0.2.160/example"

		it("record the request and answer it in one go, the body gathered when there is no OnBodyChunk", function()
			local c4 = fake.install_c4()
			local got
			local t = c4:url()
				:SetOption("timeout", 5)
				:SetOptions({ connect_timeout = 2 })
				:OnDone(function(transfer, responses, err) got = { transfer, responses, err } end)
				:Post(URL, '{"example":1}', { ["Content-Type"] = "application/json" })
			assert.equal(t, c4.last_transfer())
			assert.same({ "POST", URL, '{"example":1}', "application/json", 5, 2 },
				{ t.method, t.url, t.data, t.headers["Content-Type"], t.options.timeout, t.options.connect_timeout })
			assert.equal(1, t:TicketId())
			t:respond(200, '{"ok":true}')
			assert.equal(t, got[1])
			assert.equal(0, got[3])
			assert.same({ { code = 200, headers = {}, body = '{"ok":true}' } }, got[2])
			assert.has_error(function() t:Get(URL) end, "transfer already started")
		end)

		it("hand the body to OnBodyChunk instead, and end a transfer that never answered with its error", function()
			local c4 = fake.install_c4()
			local chunks, done = {}, {}
			c4:url()
				:OnBodyChunk(function(_, _, data) chunks[#chunks + 1] = data end)
				:OnDone(function(_, responses, err, msg) done = { #responses, err, msg } end)
				:Get(URL)
			local t = c4.last_transfer()
			t:respond_headers(200, { ["Content-Type"] = "text/plain" })
			t:chunk("one ")
			t:chunk("two")
			t:done(0)
			assert.same({ "one ", "two" }, chunks)
			assert.same({ 1, 0 }, done)

			c4:url():OnDone(function(_, responses, err, msg) done = { #responses, err, msg } end):Get(URL)
			c4.last_transfer():done(7, "Couldn't connect to server")
			assert.same({ 0, 7, "Couldn't connect to server" }, done)
			assert.equal(2, #c4.transfers)
		end)

		it("abort when OnHeaders or OnBodyChunk answers true: no more chunks, OnDone with -1", function()
			local c4 = fake.install_c4()
			local done
			c4:url()
				:OnHeaders(function(_, response) return response.code ~= 200 end)
				:OnDone(function(_, responses, err) done = { #responses, err, responses[1].body } end)
				:Get(URL)
			local t = c4.last_transfer()
			t:respond(503, "busy")
			assert.is_true(t.aborted and t.cancelled)
			assert.same({ 1, -1, nil }, done, "no body after an aborting OnHeaders")

			local chunks = {}
			c4:url()
				:OnBodyChunk(function(_, _, data) chunks[#chunks + 1] = data; return data == "stop" end)
				:Get(URL)
			t = c4.last_transfer()
			t:respond_headers(200)
			t:chunk("stop")
			t:chunk("never")
			assert.same({ "stop" }, chunks)
			assert.is_true(t.aborted)
		end)

		it("follow a redirect on the same transfer: OnHeaders per response, OnDone with both", function()
			local c4 = fake.install_c4()
			local codes, done = {}, nil
			c4:url()
				:OnHeaders(function(_, response) codes[#codes + 1] = response.code end)
				:OnDone(function(_, responses, err) done = { #responses, err } end)
				:Get(URL)
			local t = c4.last_transfer()
			t:redirect(301, "http://10.0.2.160/elsewhere")
			t:respond(200, "{}")
			assert.same({ 301, 200 }, codes)
			assert.same({ 2, 0 }, done)
			assert.equal("http://10.0.2.160/elsewhere", t.responses[1].headers.Location)
		end)

		it("Cancel marks the transfer; an unstarted one has ticket 0; Put, Delete and Custom record their method",
			function()
				local c4 = fake.install_c4()
				local t = c4:url()
				assert.equal(0, t:TicketId())
				t:Put(URL, "x")
				assert.equal(t, t:Cancel())
				assert.is_true(t.cancelled)
				c4:url():Delete(URL)
				c4:url():Custom(URL, "PATCH", "y")
				assert.same({ "PUT", "DELETE", "PATCH" },
					{ c4.transfers[1].method, c4.transfers[2].method, c4.transfers[3].method })
			end)

		it("fail ends a transfer with the error and no responses; finished and open_transfers follow", function()
			local c4 = fake.install_c4()
			local done = {}
			local function start(name)
				c4:url():OnDone(function(_, responses, err, msg) done[name] = { #responses, err, msg } end):Get(URL)
				return c4.last_transfer()
			end
			assert.same({}, c4.open_transfers())
			c4:url() -- never started: not open
			local a, b, c = start("a"), start("b"), start("c")
			assert.is_false(a.finished)
			local open = c4.open_transfers()
			assert.same({ a, b, c }, { open[1], open[2], open[3] }, "in the order started")

			a:fail(7, "Couldn't connect to server")
			assert.same({ 0, 7, "Couldn't connect to server" }, done.a)
			assert.is_true(a.finished)
			b:respond(200, "{}")
			assert.same({ 1, 0 }, done.b)
			assert.is_true(b.finished)
			assert.equal(1, #c4.open_transfers())
			c:Cancel()
			assert.same({}, c4.open_transfers(), "finished, answered and cancelled transfers are over")
			assert.is_nil(done.c, "a cancelled transfer is not told")
		end)

		it("fail needs a real error code; a transfer without OnDone still finishes; an aborted one is over", function()
			local c4 = fake.install_c4()
			c4:url():Get(URL)
			local t = c4.last_transfer()
			assert.has_error(function() t:fail() end)
			assert.has_error(function() t:fail(0, "not an error") end)
			assert.is_false(t.finished)
			assert.has_no.errors(function() t:fail(28, "Timeout was reached") end)
			assert.is_true(t.finished)

			c4:url():OnHeaders(function() return true end):Get(URL)
			local aborted = c4.last_transfer()
			aborted:respond(503, "busy")
			assert.is_true(aborted.finished)
			assert.same({}, c4.open_transfers())
		end)
	end)

	describe("advance", function()
		-- The milliseconds since the runtime started, as a callback sees them.
		local function clock(c4)
			local t0 = c4.now_ms
			return function() return c4:GetTime() - t0 end
		end

		it("fires the timers that fall due in due order, the one armed first going first at the same time", function()
			local c4 = fake.install_c4()
			local t0, since = c4.now_ms, clock(c4)
			local fired = {}
			local function mark(name)
				return function() fired[#fired + 1] = name .. "@" .. since() end
			end
			c4:SetTimer(300, mark("c"))
			c4:SetTimer(100, mark("a"))
			c4:SetTimer(100, mark("b"))
			c4:SetTimer(500, mark("late"))
			c4.advance(350)
			assert.same({ "a@100", "b@100", "c@300" }, fired)
			assert.equal(t0 + 350, c4.now_ms)
			assert.equal(t0 + 350, c4:GetTime())
			assert.equal(1, #c4.active_timers())
			c4.advance(150)
			assert.same({ "a@100", "b@100", "c@300", "late@500" }, fired)
			assert.equal(0, #c4.active_timers())
		end)

		it("fires the timers a callback arms when they fall due within the same advance", function()
			local c4 = fake.install_c4()
			local since = clock(c4)
			local fired = {}
			c4:SetTimer(100, function()
				fired[#fired + 1] = "first@" .. since()
				c4:SetTimer(100, function() fired[#fired + 1] = "second@" .. since() end)
				c4:SetTimer(1000, function() fired[#fired + 1] = "far@" .. since() end)
			end)
			c4.advance(250)
			assert.same({ "first@100", "second@200" }, fired)
			assert.equal(1, #c4.active_timers())
			c4.advance(849)
			assert.equal(2, #fired)
			c4.advance(1)
			assert.same({ "first@100", "second@200", "far@1100" }, fired)
		end)

		it("re-arms a repeating timer, which can fire several times in one advance, until it is cancelled", function()
			local c4 = fake.install_c4()
			local since = clock(c4)
			local fired = {}
			c4:SetTimer(100, function(timer, skips)
				fired[#fired + 1] = since()
				assert.equal(0, skips)
				if #fired == 4 then timer:Cancel() end
			end, true)
			c4.advance(250)
			assert.same({ 100, 200 }, fired)
			assert.equal(1, #c4.active_timers())
			c4.advance(750)
			assert.same({ 100, 200, 300, 400 }, fired, "cancelled by its fourth firing")
			assert.equal(0, #c4.active_timers())
			assert.equal(1000, since())
		end)

		it("lets a callback cancel a timer that falls due later in the advance, and leaves cancelled ones alone", function()
			local c4 = fake.install_c4()
			local t0 = c4.now_ms
			local fired = {}
			local later = c4:SetTimer(200, function() fired[#fired + 1] = "later" end)
			c4:SetTimer(100, function() later:Cancel() fired[#fired + 1] = "canceller" end)
			local never = c4:SetTimer(50, function() fired[#fired + 1] = "never" end)
			never:Cancel()
			c4.advance(500)
			assert.same({ "canceller" }, fired)
			assert.equal(t0 + 500, c4.now_ms, "the clock moves with nothing left due")
		end)

		it("leaves fire_timers as it is: every active timer once; a repeating one then falls due a delay later", function()
			local c4 = fake.install_c4()
			local fired = {}
			c4:SetTimer(1000, function() fired[#fired + 1] = "once" end)
			c4:SetTimer(60000, function() fired[#fired + 1] = "every" end, true)
			assert.equal(2, c4.fire_timers())
			assert.same({ "once", "every" }, fired)
			c4.advance(59999)
			assert.same({ "once", "every" }, fired, "not at once: a delay after the firing")
			c4.advance(1)
			assert.same({ "once", "every", "every" }, fired)
		end)

		it("fires what falls due after the spec moved c4.now_ms itself", function()
			local c4 = fake.install_c4()
			local fired = 0
			c4:SetTimer(250, function() fired = fired + 1 end)
			c4.now_ms = c4.now_ms + 1000
			c4.advance(0)
			assert.equal(1, fired)
		end)

		it("runs a paired driver's timers with its own globals", function()
			local provider, consumer = pair_up({})
			local seen
			fake.as(consumer, function()
				consumer.C4:SetTimer(100, function() seen = rawget(_G, "C4") end)
			end)
			fake.as(provider, function()
				consumer.C4.advance(100)
				assert.equal(provider.C4, rawget(_G, "C4"), "the caller's globals are back afterwards")
			end)
			assert.equal(consumer.C4, seen)
		end)

		it("refuses a step backwards, and takes a timer that never stops falling due for a runaway", function()
			local c4 = fake.install_c4()
			assert.has_error(function() c4.advance(-1) end)
			assert.has_error(function() c4.advance("soon") end)
			c4:SetTimer(1, function() end, true)
			local ok, err = pcall(c4.advance, 1e9)
			assert.is_false(ok)
			assert.truthy(tostring(err):find("more than 100000 timers fired", 1, true))
		end)
	end)

	describe("SendToProxy", function()
		it("records its fourth argument, COMMAND or NOTIFY, and proxy_messages lists one binding in order", function()
			local c4 = fake.install_c4()
			c4:SendToProxy(5001, "INPUT_CHANGED", { INPUT = 3 }, "NOTIFY")
			c4:SendToProxy(300, "MATCH_LED_STATE", { STATE = true }, "COMMAND")
			c4:SendToProxy(5002, "PRESET_LEVEL", "100")
			c4:SendToProxy(5001, "ON", {})
			c4:SendToProxy(300, "MATCH_LED_STATE", { STATE = false }, "COMMAND")
			assert.same({
				{ 5001, "INPUT_CHANGED", { INPUT = 3 }, "NOTIFY" },
				{ 300, "MATCH_LED_STATE", { STATE = true }, "COMMAND" },
				{ 5002, "PRESET_LEVEL", "100" },
				{ 5001, "ON", {} },
				{ 300, "MATCH_LED_STATE", { STATE = false }, "COMMAND" },
			}, c4.calls_to("SendToProxy"))
			assert.same({ { "INPUT_CHANGED", { INPUT = 3 }, "NOTIFY" }, { "ON", {} } }, c4.proxy_messages(5001))
			assert.same({ { "MATCH_LED_STATE", { STATE = true }, "COMMAND" },
				{ "MATCH_LED_STATE", { STATE = false }, "COMMAND" } }, c4.proxy_messages(300))
			assert.same({ { "PRESET_LEVEL", "100" } }, c4.proxy_messages("5002"))
			assert.same({}, c4.proxy_messages(5003))
		end)
	end)

	describe("network connections", function()
		it("record the dynamic connection calls and nothing else", function()
			local c4 = fake.install_c4()
			c4:CreateNetworkConnection(6001, "224.0.0.251", "MULTICAST")
			c4:NetPortOptions(6001, 5353, "UDP", { MIRROR_UDP_PORT = false })
			c4:NetConnect(6001, 5353, "MULTICAST")
			c4:SendToNetwork(6001, 5353, "\0\1query")
			c4:NetDisconnect(6001, 5353)
			assert.same({ { 6001, "224.0.0.251", "MULTICAST" } }, c4.calls_to("CreateNetworkConnection"))
			assert.same({ { 6001, 5353, "UDP", { MIRROR_UDP_PORT = false } } }, c4.calls_to("NetPortOptions"))
			assert.same({ { 6001, 5353, "MULTICAST" } }, c4.calls_to("NetConnect"))
			assert.same({ { 6001, 5353, "\0\1query" } }, c4.calls_to("SendToNetwork"))
			assert.same({ { 6001, 5353 } }, c4.calls_to("NetDisconnect"))
			assert.equal(0, #c4.transfers)
		end)

		it("network_receive calls the driver's ReceivedFromNetwork with its globals in place, and the sender", function()
			local provider, consumer = pair_up({})
			local got, saw_c4
			provider.ReceivedFromNetwork = function(...)
				got = { ... }
				saw_c4 = rawget(_G, "C4")
			end
			fake.as(consumer, function()
				fake.network_receive(provider, 6001, 4352, "%1POWR=1\r", "10.0.2.160")
				assert.equal(consumer.C4, rawget(_G, "C4"), "the caller's globals are back afterwards")
			end)
			assert.same({ 6001, 4352, "%1POWR=1\r", "10.0.2.160" }, got)
			assert.equal(provider.C4, saw_c4)
			got = nil
			fake.network_receive(provider, 6001, 4352, "x") -- no sender: before OS 4.0.0
			assert.same({ 6001, 4352, "x" }, got)
		end)

		it("network_receive is harmless to a driver without ReceivedFromNetwork", function()
			local env = fake.load_driver(DRIVER, {})
			env.ReceivedFromNetwork = nil
			assert.has_no.errors(function() fake.network_receive(env, 6001, 4352, "x", "10.0.2.160") end)
		end)
	end)

	describe("timers, properties, persistence and the rest of the runtime", function()
		it("fire_timers runs every active timer once, retires one-shots and keeps repeating ones", function()
			local c4 = fake.install_c4()
			local fired = {}
			local once = c4:SetTimer(100, function() fired[#fired + 1] = "once" end)
			c4:SetTimer(3000, function(timer) fired[#fired + 1] = timer.delay end, true)
			local cancelled = c4:SetTimer(50, function() fired[#fired + 1] = "cancelled" end)
			cancelled:Cancel()
			assert.equal(2, c4.fire_timers())
			assert.same({ "once", 3000 }, fired)
			assert.is_false(once.active)
			assert.equal(1, c4.fire_timers())
			assert.same({ 3000 }, { c4.active_timers()[1].delay })
			assert.same({ { 100, false }, { 3000, true }, { 50, false } }, c4.calls_to("SetTimer"))
			assert.has_error(function() c4:SetTimer(0, function() end) end)
		end)

		it("properties: UpdateProperty, UpdatePropertyList and SetPropertyAttribs", function()
			local c4, env = fake.install_c4({ ["Debug Mode"] = "Off" })
			c4:UpdateProperty("Driver Version", "12")
			c4:UpdatePropertyList("Example List", "a,b,c", "b")
			c4:SetPropertyAttribs("Example List", 1)
			assert.equal("12", env.Properties["Driver Version"])
			assert.equal("b", env.Properties["Example List"])
			assert.equal("a,b,c", c4.property_lists["Example List"])
			assert.equal(1, c4.property_attribs["Example List"])
			assert.equal(env.Properties, rawget(_G, "Properties"))
		end)

		it("persists, reads back and deletes values; a key never written reads nil here", function()
			local c4 = fake.install_c4()
			c4:PersistSetValue("example_key", "x")
			c4:PersistSetValue("secret", "y", true)
			assert.equal("x", c4:PersistGetValue("example_key"))
			assert.is_nil(c4:PersistGetValue("never_written"))
			c4:PersistDeleteValue("example_key")
			assert.same({ secret = "y" }, c4.persist)
			assert.same({ { "example_key", "x", false }, { "secret", "y", true } }, c4.calls_to("PersistSetValue"))
		end)

		it("adds variables with ids from 1001, refuses a second of one name, and raises on an unknown one", function()
			local c4 = fake.install_c4()
			assert.same({ true, 1001 }, { c4:AddVariable("EXAMPLE_NUMBER", "0", "NUMBER") })
			assert.same({ true, 1002 }, { c4:AddVariable("EXAMPLE_BOOL", "0", "BOOL", true, false) })
			assert.is_false(c4:AddVariable("EXAMPLE_NUMBER", "1", "NUMBER"))
			c4:SetVariable("EXAMPLE_NUMBER", "3")
			assert.equal("3", c4.variables.EXAMPLE_NUMBER.value)
			assert.is_true(c4.variables.EXAMPLE_BOOL.read_only)
			assert.same({ "EXAMPLE_NUMBER", "EXAMPLE_BOOL" }, c4.variable_names)
			assert.has_error(function() c4:SetVariable("NOPE", "1") end)
			c4:FireEventByID(3)
			c4:FireEventByID(1)
			assert.same({ 3, 1 }, c4.events_fired)
		end)

		it("JSON, the version table, the clock and ISO 8601 times", function()
			local c4 = fake.install_c4()
			assert.same({ a = 1, b = { true, "x" } }, c4:JsonDecode(c4:JsonEncode({ a = 1, b = { true, "x" } })))
			local value, err = c4:JsonDecode("{not json")
			assert.is_nil(value)
			assert.truthy(err)
			assert.same({ version = "3.4.2.746094" }, c4:GetVersionInfo())
			c4.director_version = nil
			assert.is_nil(c4:GetVersionInfo())
			c4.now_ms = c4.now_ms + 250
			assert.equal(1000250, c4:GetTime())
			local t, epoch, micro = c4:ParseIso8601DateTime(" 2026-10-26T14:02:31.120+01:00 ")
			assert.same({ 2026, 10, 26, 13, 2, 31 }, { t.year, t.month, t.day, t.hour, t.min, t.sec })
			assert.equal(1793019751, epoch)
			assert.equal(120000, micro)
			assert.is_nil(c4:ParseIso8601DateTime(" 2026-10-26T14:02:31Z ", true), "strict: no white space")
			assert.is_nil(c4:ParseIso8601DateTime("yesterday"))
		end)

		it("JsonDecode answers nil and a message for invalid JSON, or raises once json_decode_raises is set", function()
			local c4 = fake.install_c4()
			local value, err = c4:JsonDecode("{not json")
			assert.is_nil(value)
			assert.truthy(err)
			c4.json_decode_raises = true
			local ok, raised = pcall(c4.JsonDecode, c4, "{not json")
			assert.is_false(ok)
			assert.truthy(raised)
			assert.same({ a = 1 }, c4:JsonDecode('{"a":1}'), "valid JSON decodes as before")
			c4.json_decode_raises = false
			assert.is_nil((c4:JsonDecode("{not json")))
		end)

		it("the File API: alias directories, handles that open at the end, read, write, list and delete", function()
			local c4 = fake.install_c4()
			assert.is_true(c4:FileSetDir("SANDBOX"))
			local fh = c4:FileOpen("state.txt")
			assert.equal(5, c4:FileWriteString(fh, "hello"))
			c4:FileSetPos(fh, 0)
			assert.equal("hel", c4:FileRead(fh, 3))
			assert.equal("lo", c4:FileRead(fh, 10))
			assert.equal(5, c4:FileGetSize(fh))
			c4:FileClose(fh)
			fh = c4:FileOpen("state.txt")
			assert.equal("", c4:FileRead(fh, 1), "FileOpen positions at the end")
			assert.is_true(c4:FileExists("state.txt"))
			assert.same({ "state.txt" }, c4:FileList())
			assert.equal("hello", c4.files["state.txt"])
			c4:FileSetDir("C4Z")
			assert.is_false(c4:FileExists("state.txt"))
			c4:FileSetDir("SANDBOX")
			c4:FileDelete("state.txt")
			assert.is_false(c4:FileExists("state.txt"))
			assert.has_error(function() c4:FileSetDir("NOWHERE") end)
		end)
	end)

	-- The additions of 2026-12-03 (docs/address-follow-design.md §12.7, docs/v1-design.md §11.1, V63):
	-- the switches the address specs, the hub specs and the lifecycle cases are written against.
	describe("binding behaviour (K3): c4.binding_write and the callbacks", function()
		local HOST_A, HOST_B, HOST_C = "10.0.2.160", "10.0.2.161", "10.0.2.162"
		local c4, env, bound

		before_each(function()
			c4, env = fake.install_c4()
			bound = {}
			env.OnNetworkBindingChanged = function(binding, is_bound)
				bound[#bound + 1] = { binding, is_bound, c4:GetBindingAddress(binding) }
			end
			fake.identify_network(env, 6001, HOST_A)
			c4.advance(0)
			clear(bound)
		end)

		it("sticks by default: read back at once, kept by the project file, no callback", function()
			c4:SetBindingAddress(6001, HOST_B)
			c4.advance(1000)
			assert.equal(HOST_B, c4:GetBindingAddress(6001))
			assert.equal(HOST_B, fake.network_page(env, 6001))
			assert.same({}, bound, "a driver's write raises no callback unless a spec says so")
		end)

		it("memory_only: read back, but the project file keeps the old address and a restart brings it back", function()
			c4.binding_write = "memory_only"
			c4:SetBindingAddress(6001, HOST_B)
			assert.equal(HOST_B, c4:GetBindingAddress(6001))
			assert.equal(HOST_A, fake.network_page(env, 6001), "Composer's page")
			local env2, c4b = fake.restart(env, { init = false })
			assert.equal(HOST_A, c4b:GetBindingAddress(6001))
			assert.equal(HOST_A, fake.network_page(env2, 6001))
		end)

		it("sticks survives a restart", function()
			c4:SetBindingAddress(6001, HOST_B)
			local _, c4b = fake.restart(env, { init = false })
			assert.equal(HOST_B, c4b:GetBindingAddress(6001))
		end)

		it("ignored: the call is recorded and does nothing", function()
			c4.binding_write = "ignored"
			c4:SetBindingAddress(6001, HOST_B)
			assert.equal(HOST_A, c4:GetBindingAddress(6001))
			assert.same({ { 6001, HOST_B } }, c4.calls_to("SetBindingAddress"))
		end)

		it("late(ms): reads the old address until the time has passed", function()
			c4.binding_write = fake.late(1500)
			c4:SetBindingAddress(6001, HOST_B)
			assert.equal(HOST_A, c4:GetBindingAddress(6001))
			c4.advance(1499)
			assert.equal(HOST_A, c4:GetBindingAddress(6001))
			c4.advance(1)
			assert.equal(HOST_B, c4:GetBindingAddress(6001))
		end)

		it("raises the callback of a write once, by the next advance and never inside the call", function()
			c4.binding_write_callback = "once"
			c4:SetBindingAddress(6001, HOST_B)
			assert.same({}, bound, "not inside the call")
			c4.advance(0)
			assert.same({ { 6001, true, HOST_B } }, bound)
			c4.advance(5000)
			assert.equal(1, #bound)
		end)

		it("late(ms) for the callback, never for none", function()
			c4.binding_write_callback = fake.late(700)
			c4:SetBindingAddress(6001, HOST_B)
			c4.advance(699)
			assert.same({}, bound)
			c4.advance(1)
			assert.same({ { 6001, true, HOST_B } }, bound)
			clear(bound)
			c4.binding_write_callback = "never"
			c4:SetBindingAddress(6001, HOST_C)
			c4.advance(5000)
			assert.same({}, bound)
		end)

		it("false_then_true: false with the address empty meanwhile, then true with the new one", function()
			c4.binding_write_callback = "false_then_true"
			c4.binding_callback_gap_ms = 250
			c4:SetBindingAddress(6001, HOST_B)
			c4.advance(0)
			assert.same({ { 6001, false, nil } }, bound, "the read inside the first callback is empty")
			assert.is_nil(c4:GetBindingAddress(6001))
			c4.advance(250)
			assert.same({ { 6001, false, nil }, { 6001, true, HOST_B } }, bound)
			assert.equal(HOST_B, c4:GetBindingAddress(6001))
			local events = c4.binding_events
			assert.equal(250, events[#events].at - events[#events - 1].at)
			assert.same({ false, true }, { events[#events - 1].bound, events[#events].bound })
		end)

		it("the transient empty can be switched off: the new address is read in both callbacks", function()
			c4.binding_write_callback = "false_then_true"
			c4.binding_transient_empty = false
			c4:SetBindingAddress(6001, HOST_B)
			c4.advance(1000)
			assert.same({ { 6001, false, HOST_B }, { 6001, true, HOST_B } }, bound)
		end)

		it("a dealer's edit calls back once inside the call by default, as v1's specs expect", function()
			fake.identify_network(env, 6001, HOST_B)
			assert.same({ { 6001, true, HOST_B } }, bound)
		end)

		it("binding_edit_callback: none, false_then_true, late(ms); clearing is one false", function()
			c4.binding_edit_callback = "none"
			fake.identify_network(env, 6001, HOST_B)
			c4.advance(1000)
			assert.same({}, bound)
			c4.binding_edit_callback = "false_then_true"
			fake.identify_network(env, 6001, HOST_C)
			assert.same({ { 6001, false, nil } }, bound, "the first is inside the call, the address empty")
			c4.advance(100)
			assert.same({ { 6001, false, nil }, { 6001, true, HOST_C } }, bound)
			clear(bound)
			c4.binding_edit_callback = fake.late(400)
			fake.identify_network(env, 6001, HOST_A)
			assert.same({}, bound)
			c4.advance(400)
			assert.same({ { 6001, true, HOST_A } }, bound)
			clear(bound)
			c4.binding_edit_callback = "false_then_true"
			fake.identify_network(env, 6001, nil)
			c4.advance(1000)
			assert.same({ { 6001, false, nil } }, bound, "no true for an address taken away")
		end)

		it("fake.delay(ms) makes an edit's callback late too", function()
			fake.delay(300)
			fake.identify_network(env, 6001, HOST_B)
			assert.same({}, bound)
			c4.advance(300)
			assert.same({ { 6001, true, HOST_B } }, bound)
		end)

		it("a write into an unaddressed binding takes by default; ignored on request", function()
			fake.identify_network(env, 6002, nil)
			c4:SetBindingAddress(6002, HOST_B)
			assert.equal(HOST_B, c4:GetBindingAddress(6002))
			fake.identify_network(env, 6002, nil)
			c4.binding_write_unaddressed = "ignored"
			c4:SetBindingAddress(6002, HOST_B)
			assert.is_nil(c4:GetBindingAddress(6002))
			c4:SetBindingAddress(6001, HOST_C)
			assert.equal(HOST_C, c4:GetBindingAddress(6001), "an addressed binding takes it")
		end)

		it("binding_clear_empty: the empty string, nil, ignored, and the two ways a cycle fails", function()
			c4:SetBindingAddress(6001, "")
			assert.equal("", c4:GetBindingAddress(6001), "the default: the empty string")
			c4.binding_clear_empty = "nil"
			c4:SetBindingAddress(6001, HOST_B)
			c4:SetBindingAddress(6001, "")
			assert.is_nil(c4:GetBindingAddress(6001))
			c4.binding_clear_empty = "ignored"
			c4:SetBindingAddress(6001, HOST_B)
			c4:SetBindingAddress(6001, "")
			assert.equal(HOST_B, c4:GetBindingAddress(6001))
			c4.binding_clear_empty = "cycle_ignored"
			c4:SetBindingAddress(6001, "")
			assert.is_nil(c4:GetBindingAddress(6001))
			c4:SetBindingAddress(6001, HOST_C)
			assert.is_nil(c4:GetBindingAddress(6001), "a write after the clear does nothing")
			c4:SetBindingAddress(6001, HOST_C)
			assert.equal(HOST_C, c4:GetBindingAddress(6001), "and only the one")
			c4.binding_clear_empty = "cycle_inherits"
			c4:SetBindingAddress(6001, "")
			c4:SetBindingAddress(6001, HOST_A)
			assert.equal(HOST_C, c4:GetBindingAddress(6001), "the write after the clear brings back the old address")
		end)

		it("composer_revert: the old address comes back after the delay, as an edit, for as many writes as asked", function()
			c4.composer_revert = 5000
			c4.composer_revert_times = 1
			c4:SetBindingAddress(6001, HOST_B)
			c4.advance(4999)
			assert.equal(HOST_B, c4:GetBindingAddress(6001))
			c4.advance(1)
			assert.equal(HOST_A, c4:GetBindingAddress(6001))
			assert.equal(HOST_A, fake.network_page(env, 6001))
			assert.same({ { 6001, true, HOST_A } }, bound, "an edit raises the edit callback")
			c4:SetBindingAddress(6001, HOST_B)
			c4.advance(60000)
			assert.equal(HOST_B, c4:GetBindingAddress(6001), "the second write is not reverted: times = 1")
			assert.equal(1, c4.composer_reverts)
		end)

		it("composer_revert leaves an address the dealer changed meanwhile alone", function()
			c4.composer_revert = 5000
			c4:SetBindingAddress(6001, HOST_B)
			fake.identify_network(env, 6001, HOST_C)
			c4.advance(60000)
			assert.equal(HOST_C, c4:GetBindingAddress(6001))
		end)

		it("memory_only into a binding that held no address: the project file still holds none, restart included", function()
			c4.binding_write = "memory_only"
			c4:SetBindingAddress(6002, HOST_B)   -- a binding nobody addressed (a new device adopting its first address)
			assert.equal(HOST_B, c4:GetBindingAddress(6002), "read back at once")
			assert.is_nil(fake.network_page(env, 6002), "Composer's page shows none")
			local env2, c4b = fake.restart(env, { init = false })
			assert.is_nil(c4b:GetBindingAddress(6002), "the restart brings back the project: none")
			assert.is_nil(fake.network_page(env2, 6002))
			assert.equal(HOST_A, c4b:GetBindingAddress(6001), "the addressed binding keeps its own")
		end)

		it("memory_only after the dealer cleared the address: the project file holds none, restart included", function()
			fake.identify_network(env, 6001, nil)
			c4.binding_write = "memory_only"
			c4:SetBindingAddress(6001, HOST_B)
			assert.equal(HOST_B, c4:GetBindingAddress(6001))
			assert.is_nil(fake.network_page(env, 6001))
			local env2, c4b = fake.restart(env, { init = false })
			assert.is_nil(c4b:GetBindingAddress(6001))
			assert.is_nil(fake.network_page(env2, 6001))
		end)

		it("memory_only keeps the first project address through further writes", function()
			c4.binding_write = "memory_only"
			c4:SetBindingAddress(6001, HOST_B)
			c4:SetBindingAddress(6001, HOST_C)
			assert.equal(HOST_C, c4:GetBindingAddress(6001))
			assert.equal(HOST_A, fake.network_page(env, 6001))
			local _, c4b = fake.restart(env, { init = false })
			assert.equal(HOST_A, c4b:GetBindingAddress(6001))
		end)

		it("false_then_true: an address the driver writes in the gap stands, the true callback does not undo it", function()
			c4.binding_edit_callback = "false_then_true"
			env.OnNetworkBindingChanged = function(binding, is_bound)
				bound[#bound + 1] = { binding, is_bound, c4:GetBindingAddress(binding) }
				if not is_bound then c4:SetBindingAddress(binding, HOST_C) end   -- the follower reacts to "unaddressed"
			end
			fake.identify_network(env, 6001, HOST_B)
			assert.same({ { 6001, false, nil } }, bound, "the first callback, the address read empty")
			assert.equal(HOST_C, c4:GetBindingAddress(6001), "the driver's write was accepted")
			c4.advance(100)
			assert.equal(HOST_C, c4:GetBindingAddress(6001), "and the late true does not put the dealer's back")
			assert.equal(HOST_C, fake.network_page(env, 6001))
			assert.same({ { 6001, false, nil }, { 6001, true, HOST_C } }, bound,
				"the true callback still comes, with what stands")
		end)

		it("false_then_true: a dealer's edit in the gap stands too", function()
			c4.binding_write_callback = "false_then_true"
			c4:SetBindingAddress(6001, HOST_B)
			c4.advance(0)
			assert.is_nil(c4:GetBindingAddress(6001), "in the gap")
			c4.binding_edit_callback = "once"
			fake.identify_network(env, 6001, HOST_C)
			c4.advance(100)
			assert.equal(HOST_C, c4:GetBindingAddress(6001))
			assert.equal(HOST_C, fake.network_page(env, 6001))
		end)

		it("false_then_true puts the address back when nothing wrote one in the gap", function()
			c4.binding_write_callback = "false_then_true"
			c4:SetBindingAddress(6001, HOST_B)
			c4.advance(0)
			assert.is_nil(c4:GetBindingAddress(6001))
			c4.advance(100)
			assert.equal(HOST_B, c4:GetBindingAddress(6001))
		end)

		it("a memory_only write in the gap of a dealer's edit: the project holds the dealer's address, not none", function()
			c4.binding_edit_callback = "false_then_true"
			c4.binding_write = "memory_only"
			env.OnNetworkBindingChanged = function(binding, is_bound)
				if not is_bound then c4:SetBindingAddress(binding, HOST_C) end
			end
			fake.identify_network(env, 6001, HOST_B)
			c4.advance(100)
			assert.equal(HOST_C, c4:GetBindingAddress(6001))
			assert.equal(HOST_B, fake.network_page(env, 6001), "Composer's page shows the edit")
			local _, c4b = fake.restart(env, { init = false })
			assert.equal(HOST_B, c4b:GetBindingAddress(6001))
		end)
	end)

	-- The string-valued switches: a spelling the fake does not know raises at the assignment and names the
	-- valid ones, instead of falling into a default branch (the contract's prose spells them with hyphens
	-- too, so those are accepted).
	describe("the string-valued switches of a runtime", function()
		local c4, env

		before_each(function()
			c4, env = fake.install_c4()
		end)

		-- { switch, a misspelling, a valid value that must be named in the message }
		local BAD = {
			{ "binding_write", "memory-onli", "memory_only" },
			{ "binding_write_callback", "twice", "false_then_true" },
			{ "binding_edit_callback", "false_then_tru", "false_then_true" },
			{ "binding_write_unaddressed", "take", "takes" },
			{ "binding_clear_empty", "empty-strin", "empty_string" },
			{ "arp_mode", "track", "tracks" },
			{ "enumeration", "none", "empty" },
			{ "udp_reuse", "firs", "first" },
		}
		for _, case in ipairs(BAD) do
			it(case[1] .. " raises on " .. ("%q"):format(case[2]) .. ", naming the valid values", function()
				local ok, err = pcall(function() c4[case[1]] = case[2] end)
				assert.is_false(ok)
				assert.matches(case[1], err, 1, true)
				assert.matches(case[2], err, 1, true)
				assert.matches(case[3], err, 1, true)
				assert.is_nil(c4[case[1]], "nothing was set")
			end)
		end

		it("checks every assignment, not only the first", function()
			c4.binding_write = "sticks"
			assert.has_error(function() c4.binding_write = "memory-onli" end)
			assert.equal("sticks", c4.binding_write)
			c4.arp_mode = "tracks"
			assert.has_error(function() c4.arp_mode = "track" end)
			assert.equal("tracks", c4.arp_mode)
		end)

		it("accepts the hyphen spelling of the contract's prose and reads it back in the one spelling", function()
			c4.binding_write = "memory-only"
			assert.equal("memory_only", c4.binding_write)
			c4.binding_write_callback = "false-then-true"
			assert.equal("false_then_true", c4.binding_write_callback)
			c4.binding_clear_empty = "cycle-inherits"
			assert.equal("cycle_inherits", c4.binding_clear_empty)
			c4.arp_mode = "device-keyed"
			assert.equal("device_keyed", c4.arp_mode)
		end)

		it("a hyphen spelling behaves as the underscore one", function()
			fake.identify_network(env, 6001, "10.0.2.160")
			c4.binding_write = "memory-only"
			c4:SetBindingAddress(6001, "10.0.2.161")
			assert.equal("10.0.2.161", c4:GetBindingAddress(6001))
			assert.equal("10.0.2.160", fake.network_page(env, 6001), "the project file keeps the old address")
			c4.binding_write_callback = "false-then-true"
			c4:SetBindingAddress(6001, "10.0.2.162")
			assert.is_nil(c4:GetBindingAddress(6001), "the false_then_true gap: the address reads empty")
			c4.advance(100)
			assert.equal("10.0.2.162", c4:GetBindingAddress(6001))
		end)

		it("takes nil (the default), the table forms, and the string nil of arp_mode and enumeration", function()
			c4.binding_write = fake.late(5)
			c4.binding_write = nil
			assert.is_nil(c4.binding_write)
			c4.binding_edit_callback = fake.late(5)
			c4.arp_mode = fake.lags(5)
			c4.arp_mode = "nil"
			assert.equal("nil", c4.arp_mode, "the string nil is a value")
			c4.binding_clear_empty = "nil"
			c4.enumeration = "nil"
			c4.udp_reuse = true
			c4.udp_reuse = false
			c4.udp_reuse = "all"
		end)

		it("refuses a table of the wrong kind: lags for a write, late for the ARP mode", function()
			assert.has_error(function() c4.binding_write = fake.lags(5) end)
			assert.has_error(function() c4.arp_mode = fake.late(5) end)
			assert.has_error(function() c4.binding_write_unaddressed = fake.late(5) end)
		end)

		it("fake.udp_reuse is checked where it is used", function()
			local a = fake.load_driver(DRIVER, {})
			local b = fake.load_driver(DRIVER, {})
			fake.pair(a, b, {})
			fake.udp_reuse = "firs"
			local ok, err = pcall(function() a.C4:CreateServer(4352, "", true) end)
			assert.is_false(ok)
			assert.matches("udp_reuse", err, 1, true)
			assert.matches("first", err, 1, true)
			assert.is_nil(a.C4.servers[4352], "nothing was bound")
			fake.udp_reuse = nil
			assert.is_true(a.C4:CreateServer(4352, "", true))
			fake.udp_reuse = true
			assert.is_true(b.C4:CreateServer(4352, "", true))
			fake.udp_reuse = "las"
			assert.has_error(function()
				fake.net_deliver({ kind = "datagram", port = 4352, data = "x", from_host = "10.0.2.160", from_port = 1 })
			end)
			fake.udp_reuse = nil
		end)
	end)

	describe("fake.restart", function()
		it("ends a runtime as Director does and starts the same device with what Director keeps", function()
			local env = fake.load_driver(DRIVER, { ["Debug Mode"] = "On" })
			local c4 = env.C4
			local destroyed
			local orig = env.OnDriverDestroyed
			env.OnDriverDestroyed = function(...)
				destroyed = { n = select("#", ...), ... }
				return orig(...)
			end
			c4.persist.example = "kept"
			c4.now_ms = c4.now_ms + 500
			local timer_fired = false
			local timer = c4:SetTimer(10000, function() timer_fired = true end)
			fake.identify_network(env, 6001, "10.0.2.160")
			c4.director_version = "3.4.3.1"
			c4.arp_mode = "stale"
			fake.add_room(8, "Second Room")
			local before = c4.now_ms
			local env2, c4b = fake.restart(env, { how = "update", gap_ms = 2500, init = false })
			assert.same({ n = 1, "DIT_UPDATING" }, destroyed)
			assert.is_false(timer.active, "the old runtime's timers are dead")
			c4.advance(60000)
			assert.is_false(timer_fired)
			assert.equal(c4b, env2.C4)
			assert.equal(c4.device_id, c4b:GetDeviceID())
			assert.equal(before + 2500, c4b.now_ms)
			assert.equal("kept", c4b:PersistGetValue("example"))
			assert.equal("On", env2.Properties["Debug Mode"])
			assert.equal("10.0.2.160", c4b:GetBindingAddress(6001))
			assert.equal("3.4.3.1", c4b:GetVersionInfo().version)
			assert.equal("stale", c4b.arp_mode, "the switches are Director's")
			assert.is_true(c4.removed)
			assert.equal(c4b, rawget(_G, "C4"), "the new runtime is the current one, as after load_driver")
			assert.same({}, c4b.calls_to("SetTimer"), "a fresh record of calls: the old timers are not the new runtime's")
			assert.equal("Second Room", c4b:GetProjectHierarchy()[1][2][3][8].name, "the project is kept")
		end)

		it("calls OnDriverDestroyed with no argument for a Director restart, nothing after a power loss", function()
			local env = fake.load_driver(DRIVER, {})
			local seen = {}
			local orig = env.OnDriverDestroyed
			env.OnDriverDestroyed = function(...)
				seen[#seen + 1] = select("#", ...)
				return orig(...)
			end
			local env2 = fake.restart(env, { init = false })
			assert.same({ 0 }, seen)
			local orig2 = env2.OnDriverDestroyed
			env2.OnDriverDestroyed = function(...)
				seen[#seen + 1] = "second"
				return orig2(...)
			end
			fake.restart(env2, { how = "power", init = false })
			assert.same({ 0 }, seen, "no OnDriverDestroyed when the power fails")
		end)

		it("runs OnDriverInit and OnDriverLateInit afterwards unless told not to", function()
			local env = fake.load_driver(DRIVER, {})
			local env2, c4b = fake.restart(env, { dit = "DIT_STARTUP" })
			assert.truthy(#c4b.variable_names > 0, "the driver added its variables at init")
			assert.equal(c4b, env2.C4)
		end)

		it("closes what the old runtime left open, and drops its pending deliveries", function()
			local t = { closes = {}, unlistened = {} }
			function t:tcp_connect() return true end
			function t:tcp_send() return true end
			function t:tcp_close(id) self.closes[#self.closes + 1] = id return true end
			function t:udp_send() return true end
			function t:udp_listen() return true end
			function t:udp_unlisten(port) self.unlistened[#self.unlistened + 1] = port return true end
			function t:next_due() return nil end
			function t:take_due() return {} end
			local env = fake.load_driver(DRIVER, {})
			fake.set_net_transport(t)
			local c4 = env.C4
			c4:CreateServer(4352, "", true)
			local client = c4:CreateTCPClient()
			client:Connect("10.0.2.160", 4352)
			c4:SetBindingAddress(6009, "10.0.2.160")   -- a pending Director delivery of the old runtime
			c4.binding_write_callback = "once"
			c4:SetBindingAddress(6009, "10.0.2.161")
			local seen = {}
			env.OnNetworkBindingChanged = function() seen[#seen + 1] = true end
			local env2, c4b = fake.restart(env, { init = false })
			assert.same({ "t1" }, t.closes)
			assert.same({ 4352 }, t.unlistened)
			c4b.advance(1000)
			assert.same({}, seen, "a delivery the old runtime owed is gone with it")
			assert.is_true(c4b:CreateServer(4352, "", true), "the port is free for the new runtime")
			assert.equal(c4b, env2.C4)
			c4b:CreateTCPClient():Connect("10.0.2.160", 4352)
			local connects = 0
			for _, r in ipairs(fake.net_record()) do
				if r.op == "tcp_connect" then connects = connects + 1 end
			end
			assert.equal(2, connects, "one connect of the old runtime, one of the new")
			fake.set_net_transport(nil)
		end)

		it("re-wraps the timers of a paired runtime, so advance keeps running with its own globals", function()
			local provider, consumer, consumer_id = pair_up({})
			local fired
			local consumer2, c4b = fake.restart(consumer, { init = false })
			c4b:SetTimer(10, function() fired = rawget(_G, "C4") end)
			c4b.advance(10)
			assert.equal(c4b, fired)
			assert.equal(consumer2.C4, c4b)
			-- the pair goes on: the provider reaches the restarted consumer, and the consumer the provider
			local to_consumer, to_provider = {}, {}
			consumer2.ExecuteCommand = function(command) to_consumer[#to_consumer + 1] = command end
			provider.ExecuteCommand = function(command) to_provider[#to_provider + 1] = command end
			provider.C4:SendToDevice(consumer_id, "HELLO", {})
			c4b:SendToDevice(provider.C4:GetDeviceID(), "BACK", {})
			assert.equal(2, fake.pump())
			assert.same({ "HELLO" }, to_consumer, "the old consumer's id now belongs to the new runtime")
			assert.same({ "BACK" }, to_provider)
		end)

		it("keeps the messages fake.delay still owes: a BYE from OnDriverDestroyed arrives after the restart", function()
			local provider, consumer, consumer_id = pair_up({})
			local provider_id = provider.C4:GetDeviceID()
			local got = {}
			provider.ExecuteCommand = function(command, params) got[#got + 1] = { command, params.from } end
			consumer.OnDriverDestroyed = function()
				consumer.C4:SendToDevice(provider_id, "AWOL_BYE", { from = consumer_id })
			end
			fake.delay(100)
			fake.restart(consumer, { init = false })
			assert.same({}, got, "not due at the restart")
			fake.run(99)
			assert.same({}, got)
			fake.run(1)
			assert.same({ { "AWOL_BYE", tostring(consumer_id) } }, got, "delivered once, when it falls due")
			fake.run(500)
			assert.equal(1, #got)
		end)

		it("delivers what the old runtime had queued at a Director restart, and loses it in a power loss", function()
			local provider, consumer, consumer_id = pair_up({})
			local provider_id = provider.C4:GetDeviceID()
			local got = {}
			provider.ExecuteCommand = function(command) got[#got + 1] = command end
			consumer.C4:SendToDevice(provider_id, "QUEUED", { from = consumer_id })
			local consumer2 = fake.restart(consumer, { init = false })
			assert.same({ "QUEUED" }, got, "a Director restart pumps the old runtime's outbox")
			clear(got)
			consumer2.C4:SendToDevice(provider_id, "QUEUED_2", { from = consumer_id })
			fake.restart(consumer2, { how = "power", init = false })
			assert.equal(0, fake.pump())
			fake.run(1000)
			assert.same({}, got, "after a power loss nothing the old runtime sent arrives")
		end)

		it("loses a delayed message too in a power loss", function()
			local provider, consumer, consumer_id = pair_up({})
			local got = {}
			provider.ExecuteCommand = function(command) got[#got + 1] = command end
			fake.delay(100)
			consumer.C4:SendToDevice(provider.C4:GetDeviceID(), "LOST", { from = consumer_id })
			fake.restart(consumer, { how = "power", init = false })
			fake.run(1000)
			assert.same({}, got)
		end)

		it("lets the gap pass for the other runtimes too, so every clock stays in step", function()
			local provider, consumer = pair_up({})
			local fired = {}
			local p0, c0 = provider.C4.now_ms, consumer.C4.now_ms
			provider.C4:SetTimer(300, function() fired[#fired + 1] = provider.C4.now_ms - p0 end)
			local consumer2, c4b = fake.restart(consumer, { init = false, gap_ms = 700 })
			assert.same({ 300 }, fired, "the provider's timer fell due in the gap")
			assert.equal(p0 + 700, provider.C4.now_ms)
			assert.equal(c0 + 700, c4b.now_ms)
			assert.equal(consumer2.C4, c4b)
			-- one fake.run moves both on together from there
			fake.run(50)
			assert.equal(provider.C4.now_ms, c4b.now_ms)
		end)

		it("a gap of 0 moves no clock", function()
			local provider, consumer = pair_up({})
			local p0, c0 = provider.C4.now_ms, consumer.C4.now_ms
			local _, c4b = fake.restart(consumer, { init = false })
			assert.equal(p0, provider.C4.now_ms)
			assert.equal(c0, c4b.now_ms)
		end)

		it("empties the ARP table after a power loss, and keeps it for a Director restart", function()
			local env = fake.load_driver(DRIVER, {})
			fake.arp("10.0.2.160", "00:00:5e:00:53:01", { cached = true })
			local env2, c4b = fake.restart(env, { init = false })
			assert.same({ ["10.0.2.160"] = "00:00:5e:00:53:01" }, fake.arp_table(c4b))
			local env3, c4c = fake.restart(env2, { how = "power", init = false })
			assert.same({}, fake.arp_table(c4c), "a controller boot starts with an empty table")
			fake.identify_network(env3, 6001, "10.0.2.160")
			c4c.arp_mode = "tracks"
			c4c:CreateTCPClient():Connect("10.0.2.160", 4352)
			assert.equal("00:00:5e:00:53:01", c4c:GetDeviceMAC(6001), "the host is still there: traffic teaches it again")
		end)

		it("opts.properties overrides a property of the new runtime, and only a declared one", function()
			local env = fake.load_driver(DRIVER, {})
			assert.not_equal("On", env.Properties["Debug Mode"])
			local env2 = fake.restart(env, { init = false, properties = { ["Debug Mode"] = "On" } })
			assert.equal("On", env2.Properties["Debug Mode"])
			assert.has_error(function()
				fake.restart(env2, { init = false, properties = { ["No Such Property"] = "x" } })
			end)
			assert.is_nil(env2.C4.removed, "refused before the runtime was torn down")
			assert.equal("On", fake.restart(env2, { init = false }).Properties["Debug Mode"], "and the value is kept after")
		end)

		it("refuses a way it does not know, and a runtime that was already restarted", function()
			local env = fake.load_driver(DRIVER, {})
			assert.has_error(function() fake.restart(env, { how = "reboot" }) end)
			fake.restart(env, { init = false })
			assert.has_error(function() fake.restart(env, { init = false }) end)
		end)
	end)

	describe("ARP by address (K3b): fake.arp and c4.arp_mode", function()
		local HOST_A, HOST_B, HOST_C = "10.0.2.160", "10.0.2.161", "10.0.2.162"
		local MAC_A, MAC_B = "00:00:5E:00:53:01", "00:00:5E:00:53:02"
		local c4, env

		-- The controller talks to an address: a connect creates the entry.
		local function touch(address)
			c4:CreateTCPClient():Connect(address, 4352)
		end

		before_each(function()
			c4, env = fake.install_c4()
			fake.identify_network(env, 6001, HOST_A, MAC_A)
		end)

		it("is the static device-keyed answer until a spec declares a host", function()
			assert.equal(MAC_A, c4:GetDeviceMAC(6001))
			c4:SetBindingAddress(6001, HOST_B)
			assert.equal(MAC_A, c4:GetDeviceMAC(6001), "the old behaviour: one value per binding")
			fake.set_device_mac(env, 6001, nil)
			assert.is_nil(c4:GetDeviceMAC(6001))
		end)

		it("tracks: the entry for the binding's address, learned by a connect, nil for an address with no host", function()
			fake.arp(HOST_A, MAC_A)
			fake.arp(HOST_B, MAC_B)
			assert.is_nil(c4:GetDeviceMAC(6001), "nothing has connected yet: no entry")
			touch(HOST_A)
			assert.equal(MAC_A, c4:GetDeviceMAC(6001))
			c4:SetBindingAddress(6001, HOST_B)
			assert.is_nil(c4:GetDeviceMAC(6001), "no entry for the new address yet")
			touch(HOST_B)
			assert.equal(MAC_B, c4:GetDeviceMAC(6001))
			c4:SetBindingAddress(6001, HOST_C)
			touch(HOST_C)
			assert.is_nil(c4:GetDeviceMAC(6001), "nobody lives at the third address")
			assert.same({ [HOST_A] = MAC_A, [HOST_B] = MAC_B }, fake.arp_table(c4))
		end)

		it("an entry expires after fake.arp_ttl_ms and traffic refreshes it", function()
			fake.arp_ttl_ms = 10000
			fake.arp(HOST_A, MAC_A)
			touch(HOST_A)
			c4.advance(9000)
			touch(HOST_A)
			c4.advance(9000)
			assert.equal(MAC_A, c4:GetDeviceMAC(6001), "refreshed at 9 s")
			c4.advance(1001)
			assert.is_nil(c4:GetDeviceMAC(6001))
			fake.arp(HOST_A, MAC_A, { cached = true, ttl_ms = 2000 })
			assert.equal(MAC_A, c4:GetDeviceMAC(6001), "cached: there at once")
			c4.advance(2001)
			assert.is_nil(c4:GetDeviceMAC(6001))
		end)

		it("an entry lives to the last millisecond of its lifetime and is gone at the lifetime exactly", function()
			fake.arp_ttl_ms = 10000
			fake.arp(HOST_A, MAC_A)
			touch(HOST_A)
			c4.advance(9999)
			assert.equal(MAC_A, c4:GetDeviceMAC(6001), "1 ms short of the lifetime")
			assert.same({ [HOST_A] = MAC_A }, fake.arp_table(c4))
			c4.advance(1)
			assert.is_nil(c4:GetDeviceMAC(6001), "exactly the lifetime: expired")
			assert.same({}, fake.arp_table(c4))
		end)

		it("fake.set_device_mac, once a host is declared, caches the entry for the address or flushes it", function()
			fake.arp(HOST_A, MAC_A)
			fake.set_device_mac(env, 6001, MAC_B)
			assert.same({ [HOST_A] = MAC_B }, fake.arp_table(c4))
			assert.equal(MAC_B, c4:GetDeviceMAC(6001))
			fake.set_device_mac(env, 6001, nil)
			assert.same({}, fake.arp_table(c4))
			assert.is_nil(c4:GetDeviceMAC(6001), "the entry is gone until traffic teaches it again")
		end)

		it("fake.arp_flush empties the table or one entry; fake.arp(address, nil) removes the host", function()
			fake.arp(HOST_A, MAC_A, { cached = true })
			fake.arp(HOST_B, MAC_B, { cached = true })
			fake.arp_flush(HOST_A)
			assert.same({ [HOST_B] = MAC_B }, fake.arp_table(c4))
			fake.arp_flush()
			assert.same({}, fake.arp_table(c4))
			fake.arp(HOST_A, nil)
			touch(HOST_A)
			assert.is_nil(c4:GetDeviceMAC(6001), "nobody answers there")
		end)

		it("a live entry keeps its MAC when another host takes the address (a stale cache)", function()
			fake.arp(HOST_A, MAC_A)
			touch(HOST_A)
			fake.arp(HOST_A, MAC_B)
			touch(HOST_A)
			assert.equal(MAC_A, c4:GetDeviceMAC(6001), "the old entry is still live")
			c4.advance(fake.arp_ttl_ms + 1)
			touch(HOST_A)
			assert.equal(MAC_B, c4:GetDeviceMAC(6001), "after it expired the new host is learned")
		end)

		it("lags(ms): the previous address answers for that long after the change", function()
			fake.arp(HOST_A, MAC_A, { cached = true })
			fake.arp(HOST_B, MAC_B, { cached = true })
			c4.arp_mode = fake.lags(1500)
			c4:SetBindingAddress(6001, HOST_B)
			assert.equal(MAC_A, c4:GetDeviceMAC(6001))
			c4.advance(1499)
			assert.equal(MAC_A, c4:GetDeviceMAC(6001))
			c4.advance(1)
			assert.equal(MAC_B, c4:GetDeviceMAC(6001))
		end)

		it("stale: the address the device was identified at answers for ever, entry expiry included", function()
			fake.arp(HOST_A, MAC_A, { cached = true })
			fake.arp(HOST_B, MAC_B, { cached = true })
			c4.arp_mode = "stale"
			c4:SetBindingAddress(6001, HOST_B)
			c4.advance(fake.arp_ttl_ms * 5)
			assert.equal(MAC_A, c4:GetDeviceMAC(6001))
			assert.equal(HOST_B, c4:GetBindingAddress(6001))
		end)

		it("nil: the controller never has an entry; device_keyed: the static value whatever the host table says", function()
			fake.arp(HOST_A, MAC_A, { cached = true })
			c4.arp_mode = "nil"
			assert.is_nil(c4:GetDeviceMAC(6001))
			c4.arp_mode = "device_keyed"
			assert.equal(MAC_A, c4:GetDeviceMAC(6001))
			c4:SetBindingAddress(6001, HOST_B)
			assert.equal(MAC_A, c4:GetDeviceMAC(6001))
		end)

		it("the transport's own arp(host) answers for a host nothing declared", function()
			local t = { listening = {} }
			function t:tcp_connect() return true end
			function t:tcp_send() return true end
			function t:tcp_close() return true end
			function t:udp_send() return true end
			function t:udp_listen() return true end
			function t:udp_unlisten() return true end
			function t:next_due() return nil end
			function t:take_due() return {} end
			function t:arp(host) return host == HOST_B and MAC_B or nil end
			fake.set_net_transport(t)
			c4.arp_mode = "tracks"
			c4:SetBindingAddress(6001, HOST_B)
			touch(HOST_B)
			assert.equal(MAC_B, c4:GetDeviceMAC(6001))
			c4:SetBindingAddress(6001, HOST_A)
			touch(HOST_A)
			assert.is_nil(c4:GetDeviceMAC(6001))
			fake.set_net_transport(nil)
		end)

		it("a NetConnect and a unicast datagram also teach the controller the host", function()
			fake.arp(HOST_B, MAC_B)
			c4.arp_mode = "tracks"
			c4:CreateNetworkConnection(6002, HOST_B, "UDP")
			c4:NetConnect(6002, 4352, "UDP")
			assert.same({ [HOST_B] = MAC_B }, fake.arp_table(c4))
		end)
	end)

	describe("the controller-wide UDP table (K9)", function()
		local function two_runtimes()
			local a = fake.load_driver(DRIVER, {})
			local b = fake.load_driver(DRIVER, {})
			fake.pair(a, b, {})
			return a, b
		end

		it("holds a bound port across runtimes with no transport: a second bind fails", function()
			local a, b = two_runtimes()
			assert.is_true(a.C4:CreateServer(4352, "", true))
			local ok, err = b.C4:CreateServer(4352, "", true)
			assert.is_false(ok)
			assert.equal("string", type(err))
			a.C4:DestroyServer(4352)
			assert.is_true(b.C4:CreateServer(4352, "", true), "freed by DestroyServer")
		end)

		it("delivers a datagram to the holder with no transport attached", function()
			local a = two_runtimes()
			local got = {}
			a.OnServerDataIn = function(handle, data, from, port) got[#got + 1] = { data, from, port, handle } end
			a.C4:CreateServer(4352, "", true)
			fake.net_deliver({ kind = "datagram", port = 4352, data = "%2LKUP=\r", from_host = "10.0.2.160", from_port = 5000 })
			assert.same({ { "%2LKUP=\r", "10.0.2.160", 5000, a.C4.servers[4352].handle } }, got)
		end)

		it("fake.udp_reuse lets a second bind succeed and says who a datagram reaches", function()
			local a, b = two_runtimes()
			local got = {}
			a.OnServerDataIn = function() got[#got + 1] = "a" end
			b.OnServerDataIn = function() got[#got + 1] = "b" end
			fake.udp_reuse = true
			assert.is_true(a.C4:CreateServer(4352, "", true))
			assert.is_true(b.C4:CreateServer(4352, "", true))
			local function send()
				fake.net_deliver({ kind = "datagram", port = 4352, data = "x", from_host = "10.0.2.160", from_port = 1 })
			end
			send()
			assert.same({ "a", "b" }, got, "true: every holder")
			clear(got)
			fake.udp_reuse = "first"
			send()
			assert.same({ "a" }, got)
			clear(got)
			fake.udp_reuse = "last"
			send()
			assert.same({ "b" }, got)
			a.C4:DestroyServer(4352)
			clear(got)
			send()
			assert.same({ "b" }, got, "the other bind still holds the port after the first lets go")
			b.C4:DestroyServer(4352)
			clear(got)
			send()
			assert.same({}, got)
			fake.udp_reuse = nil
		end)

		it("the second holder of a shared port can let go while the first still holds it", function()
			local a, b = two_runtimes()
			local got = {}
			a.OnServerDataIn = function() got[#got + 1] = "a" end
			b.OnServerDataIn = function() got[#got + 1] = "b" end
			fake.udp_reuse = true
			assert.is_true(a.C4:CreateServer(4352, "", true))
			assert.is_true(b.C4:CreateServer(4352, "", true))
			b.C4:DestroyServer(4352)
			fake.net_deliver({ kind = "datagram", port = 4352, data = "x", from_host = "10.0.2.160", from_port = 1 })
			assert.same({ "a" }, got, "the first holder keeps the port")
			fake.udp_reuse = nil
			assert.is_false((b.C4:CreateServer(4352, "", true)), "with the reuse switch off the port is still a's")
			fake.udp_reuse = true
			assert.is_true(b.C4:CreateServer(4352, "", true), "and with it on, b binds again")
			clear(got)
			fake.net_deliver({ kind = "datagram", port = 4352, data = "x", from_host = "10.0.2.160", from_port = 1 })
			assert.same({ "a", "b" }, got)
			fake.udp_reuse = nil
		end)

		it("a restart closes the second holder's bind and leaves the first one's", function()
			local a, b = two_runtimes()
			local got = {}
			a.OnServerDataIn = function() got[#got + 1] = "a" end
			b.OnServerDataIn = function() got[#got + 1] = "b" end
			fake.udp_reuse = true
			a.C4:CreateServer(4352, "", true)
			b.C4:CreateServer(4352, "", true)
			local b2 = fake.restart(b, { init = false })
			b2.OnServerDataIn = function() got[#got + 1] = "b2" end
			fake.net_deliver({ kind = "datagram", port = 4352, data = "x", from_host = "10.0.2.160", from_port = 1 })
			assert.same({ "a" }, got, "the old bind of b is gone, the new b has not bound yet")
			assert.is_true(b2.C4:CreateServer(4352, "", true))
			clear(got)
			fake.net_deliver({ kind = "datagram", port = 4352, data = "x", from_host = "10.0.2.160", from_port = 1 })
			assert.same({ "a", "b2" }, got)
			fake.udp_reuse = nil
		end)

		it("c4.udp_reuse lets that runtime's bind succeed", function()
			local a, b = two_runtimes()
			assert.is_true(a.C4:CreateServer(4352, "", true))
			b.C4.udp_reuse = true
			assert.is_true(b.C4:CreateServer(4352, "", true))
		end)

		it("a harness run starts clean: the reuse switch and the table are gone with the run", function()
			fake.udp_reuse = true
			local a = fake.load_driver(DRIVER, {})
			assert.is_nil(fake.udp_reuse)
			assert.is_true(a.C4:CreateServer(4352, "", true))
		end)
	end)

	describe("time and messages (AFK1): fake.run, fake.delay, loss and empty parameters", function()
		local a, b, a_id, b_id, got

		before_each(function()
			a = fake.load_driver(DRIVER, {})
			b = fake.load_driver(DRIVER, {})
			b_id = fake.pair(a, b, {})
			a_id = a.C4:GetDeviceID()
			got = {}
			b.ExecuteCommand = function(command, params) got[#got + 1] = { command, params, b.C4.now_ms } end
			a.ExecuteCommand = function(command, params) got[#got + 1] = { "a:" .. command, params, a.C4.now_ms } end
		end)

		it("delivers a message by fake.pump as before, every value a string", function()
			a.C4:SendToDevice(b_id, "AWOL_PING", { from = a_id, n = 3 })
			assert.same({}, got, "nothing before the pump")
			assert.equal(1, fake.pump())
			assert.same({ "AWOL_PING", { from = tostring(a_id), n = "3" } }, { got[1][1], got[1][2] })
		end)

		it("fake.run moves every runtime's clock and pumps the messages", function()
			local t0a, t0b = a.C4.now_ms, b.C4.now_ms
			local fired = {}
			a.C4:SetTimer(300, function()
				fired[#fired + 1] = a.C4.now_ms - t0a
				a.C4:SendToDevice(b_id, "AT_300", {})
			end)
			b.C4:SetTimer(500, function() fired[#fired + 1] = "b" .. (b.C4.now_ms - t0b) end)
			fake.run(1000)
			assert.same({ 300, "b500" }, fired)
			assert.equal(t0a + 1000, a.C4.now_ms)
			assert.equal(t0b + 1000, b.C4.now_ms)
			assert.equal(1, #got)
			assert.equal(t0b + 300, got[1][3], "delivered when sent: at 300 ms")
		end)

		it("fake.run chains reactions: a reply to a message goes back within the same run", function()
			b.ExecuteCommand = function(_, params) b.C4:SendToDevice(tonumber(params.from), "REPLY", { from = b_id }) end
			a.C4:SendToDevice(b_id, "ASK", { from = a_id })
			fake.run(0)
			assert.equal(1, #got)
			assert.equal("a:REPLY", got[1][1])
		end)

		it("fake.delay(ms): a message is due ms after it was sent, by fake.run or a later pump", function()
			fake.delay(250)
			a.C4:SendToDevice(b_id, "LATER", {})
			assert.equal(0, fake.pump(), "not due yet")
			fake.run(249)
			assert.equal(0, #got)
			fake.run(1)
			assert.equal(1, #got)
			assert.equal("LATER", got[1][1])
			fake.delay(nil)
			a.C4:SendToDevice(b_id, "NOW", {})
			assert.equal(1, fake.pump())
		end)

		it("fake.delay(0) is asynchronous too: delivered by fake.run(0), not at the send", function()
			fake.delay(0)
			a.C4:SendToDevice(b_id, "ASYNC", {})
			assert.same({}, got)
			fake.run(0)
			assert.equal(1, #got)
		end)

		it("keeps a deleted runtime's messages, BYE included, deliverable", function()
			fake.delay(100)
			a.OnDriverDestroyed = function() a.C4:SendToDevice(b_id, "AWOL_BYE", { from = a_id }) end
			fake.delete_device(a_id)
			assert.equal(0, #got)
			fake.run(100)
			assert.equal(1, #got)
			assert.equal("AWOL_BYE", got[1][1])
		end)

		it("fake.lose_messages: all, the next n, by a function, by command name; the lost ones are in c4.lost", function()
			fake.lose_messages(true)
			a.C4:SendToDevice(b_id, "X", {})
			assert.equal(0, fake.pump())
			assert.equal(1, #a.C4.lost)
			assert.equal(1, #a.C4.sent, "it was sent all the same")
			fake.lose_messages(2)
			a.C4:SendToDevice(b_id, "N1", {})
			a.C4:SendToDevice(b_id, "N2", {})
			a.C4:SendToDevice(b_id, "N3", {})
			fake.pump()
			assert.same({ "N3" }, { got[1][1] })
			clear(got)
			fake.lose_messages(function(m) return m.params.drop == "yes" end)
			a.C4:SendToDevice(b_id, "F1", { drop = "yes" })
			a.C4:SendToDevice(b_id, "F2", { drop = "no" })
			fake.pump()
			assert.same({ "F2" }, { got[1][1] })
			clear(got)
			fake.lose_messages({ AWOL_DGRAM = true })
			a.C4:SendToDevice(b_id, "AWOL_DGRAM", {})
			a.C4:SendToDevice(b_id, "AWOL_HUB", {})
			fake.pump()
			assert.same({ "AWOL_HUB" }, { got[1][1] })
			fake.lose_messages(nil)
			clear(got)
			a.C4:SendToDevice(b_id, "BACK", {})
			fake.pump()
			assert.equal(1, #got)
		end)

		it("fake.drop_empty_params drops empty values unless allowEmpty, as the SDK says Director does", function()
			a.C4:SendToDevice(b_id, "KEPT", { from = a_id, c = "" })
			fake.pump()
			assert.same({ from = tostring(a_id), c = "" }, got[1][2], "off by default: values arrive as sent")
			clear(got)
			fake.drop_empty_params(true)
			a.C4:SendToDevice(b_id, "DROPPED", { from = a_id, c = "", d = "x" })
			a.C4:SendToDevice(b_id, "ALLOWED", { c = "" }, true)
			fake.pump()
			assert.same({ from = tostring(a_id), d = "x" }, got[1][2])
			assert.same({ c = "" }, got[2][2])
			fake.drop_empty_params(false)
		end)

		it("a harness run starts clean: delay, loss and the empty-parameter mode are gone with the run", function()
			fake.delay(500)
			fake.lose_messages(true)
			fake.drop_empty_params(true)
			local x = fake.load_driver(DRIVER, {})
			local y = fake.load_driver(DRIVER, {})
			local y_id = fake.pair(x, y, {})
			local heard
			y.ExecuteCommand = function(_, params) heard = params end
			x.C4:SendToDevice(y_id, "FRESH", { e = "" })
			assert.equal(1, fake.pump())
			assert.same({ e = "" }, heard)
		end)

		it("c4.next_due_in answers the milliseconds to the next timer, 0 when due, nil when idle", function()
			local c4 = fake.install_c4()
			assert.is_nil(c4.next_due_in())
			c4:SetTimer(300, function() end)
			c4.advance(100)
			assert.equal(200, c4.next_due_in())
			c4.advance(200)
			assert.is_nil(c4.next_due_in())
		end)
	end)

	describe("enumeration (K8): c4.enumeration, siblings, fake.add_device, the version alias", function()
		local FILE = "awol_ltv3500.c4z"
		local c4, env

		before_each(function()
			env = fake.load_driver(DRIVER, {})
			c4 = env.C4
		end)

		it("GetDevices lists this driver's own device with the protocol-keyed proxies shape, siblings included", function()
			local sibling = fake.add_device(FILE, { name = "Second Projector" })
			assert.equal(1201, sibling)
			local got = c4:GetDevices({ C4iNames = c4:GetDriverFileName() })
			assert.same({ 15, 1201 }, keys(got))
			assert.same({ [OWN_PROXY] = { deviceName = NAME, driverFileName = "projector.c4i" } }, got[15].proxies)
			assert.same({ deviceName = "Second Projector", roomId = 7, roomName = "Example Room", driverFileName = FILE,
				proxies = { [NEXT_PROXY] = { deviceName = "Second Projector", driverFileName = "projector.c4i" } } }, got[1201])
			assert.equal(1202, fake.add_device(FILE, { room_id = 7 }), "ids count up from 1201")
		end)

		it("either spelling of the file name finds the devices of a driver", function()
			fake.add_device(FILE)
			assert.same({ 15, 1201 }, keys(c4:GetDevices({ C4iNames = "awol_ltv3500.c4i" })))
			assert.same({ 15, 1201 }, keys(c4:GetDevices({ C4iNames = "awol_ltv3500.c4z" })))
			assert.same({ 15, 1201 }, keys(c4:GetDevicesByC4iName("awol_ltv3500.c4i")))
		end)

		it("a sibling can sit in another room and appears in the room's own filter", function()
			fake.add_room(8, "Second Room")
			local sibling = fake.add_device(FILE, { room_id = 8 })
			assert.same({ sibling }, keys(c4:GetDevices({ C4iNames = FILE }, "8")))
			assert.equal("Second Room", c4:GetDevices({ C4iNames = FILE })[sibling].roomName)
			assert.has_error(function() fake.add_device(FILE, { room_id = 99 }) end)
			assert.has_error(function() fake.add_device(FILE, { id = sibling }) end)
		end)

		it("c4.enumeration answers nil, an empty table or raises, for both lookups", function()
			fake.add_device(FILE)
			c4.enumeration = "nil"
			assert.is_nil(c4:GetDevices({ C4iNames = FILE }))
			assert.is_nil(c4:GetDevicesByC4iName(FILE))
			c4.enumeration = "empty"
			assert.same({}, c4:GetDevices({ C4iNames = FILE }))
			assert.same({}, c4:GetDevicesByC4iName(FILE))
			c4.enumeration = "fail"
			assert.has_error(function() c4:GetDevices({ C4iNames = FILE }) end)
			assert.has_error(function() c4:GetDevicesByC4iName(FILE) end)
			c4.enumeration = "ok"
			assert.same({ 15, 1201 }, keys(c4:GetDevices({ C4iNames = FILE })))
		end)

		it("c4.enumeration_omit leaves a device out of every answer, this one's own id included", function()
			fake.add_device(FILE)
			c4.enumeration_omit = { [15] = true }
			assert.same({ 1201 }, keys(c4:GetDevices({ C4iNames = FILE })), "a lookup that lacks this device")
			assert.same({ 1201 }, keys(c4:GetDevicesByC4iName(FILE)))
			c4.enumeration_omit = { [OWN_PROXY] = true }
			assert.is_nil(c4:GetDevices({})[OWN_PROXY])
		end)

		it("by_c4i_shape = values answers a list of ids", function()
			fake.add_device(FILE)
			c4.by_c4i_shape = "values"
			assert.same({ 15, 1201 }, c4:GetDevicesByC4iName(FILE))
		end)

		it("c4.os_version is the same field as c4.director_version", function()
			c4.os_version = "3.4.3.1"
			assert.equal("3.4.3.1", c4.director_version)
			assert.same({ version = "3.4.3.1" }, c4:GetVersionInfo())
			c4.director_version = "4.0.0.1"
			assert.equal("4.0.0.1", c4.os_version)
			c4.os_version = nil
			assert.is_nil(c4:GetVersionInfo())
			c4.os_version = "4.1.0.1"
			c4:SendBroadcast("x", 4352, 4352)
			assert.equal("4.1.0.1", c4:GetVersionInfo().version)
		end)
	end)
end)
