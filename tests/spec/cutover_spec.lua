-- 2.0's family of packages, in the whole driver (src/awol_ltv3500/driver.lua in the fake runtime): the contract's
-- L1 to L5 (docs/projector-driver-design.md section 5) and the steps of its house cutover (section 7) that the
-- driver takes part in. A 1.0 device (awol_projector.c4z, build 40, the tv proxy) is a project device no runtime
-- runs (fake.add_v1_device): it holds UDP 4352 from its late init until it is deleted, as build 40 does (research
-- 10 PF10), and its Network page is what C4:GetBindingsByDevice reports. No transport is attached: the projector
-- is not what these cases are about, and everything the driver hands to the network stays in the fake's record.

local fake = require("helpers.fake_c4")
local log = require("common.log")
local config = require("projector.config")

local DRIVER = "awol_ltv3500"
local HOST, HOST2 = "10.0.2.160", "10.0.2.161"
local OLD = 1201          -- the 1.0 device (the contract's placeholder ids: 1201 the tv device)
local PROXY = 5001
-- The package by its identity, never by the file it runs as (L3), and the way back with its release.
local GUARD_TEXT = "This device has the tv proxy and this driver's 2.0 package, awol_ltv3500, drives only "
	.. "projector-proxy devices: nothing is sent to the projector. Load the project backup from before the change, "
	.. "or update this device back to awol_projector.c4z from the v1.0 release"
-- Neutral words (L2 (a)): the device the port is left to may drive another projector.
local LEFT_TO = "left to device 1201 of this driver, which has an address"

local function quiet()
	log.sink = function() end
end

local function capture_log()
	local lines = {}
	log.sink = function(line) lines[#lines + 1] = line end
	return lines
end

local function has(lines, needle)
	for _, line in ipairs(lines) do
		if line:find(needle, 1, true) then return true end
	end
	return false
end

-- A device of this package added to the project and started as Director starts it.
local function added(props, before)
	local env, c4 = fake.load_driver(DRIVER, props or {})
	if before then before(env, c4) end
	env.OnDriverInit("DIT_ADDING")
	env.OnDriverLateInit("DIT_ADDING")
	c4.advance(0)
	return env, c4
end

local function binds(c4)
	local n = 0
	for _, args in ipairs(c4.calls_to("CreateServer")) do
		if args[1] == 4352 then n = n + 1 end
	end
	return n
end

local function udp_row(env)
	return tostring(env.Properties["Control Ports"]):match("UDP 4352: (.*)$")
end

-- The calls that would reach the projector, the network or another device.
local SENDS = { "CreateServer", "CreateTCPClient", "SendWOL", "SendBroadcast", "SetBindingAddress", "SendToDevice",
	"NetConnect", "Bind", "Unbind", "RenameDevice", "AddDevice" }

local function nothing_sent(c4, what)
	for _, name in ipairs(SENDS) do
		assert.same({}, c4.calls_to(name), (what or "") .. name)
	end
end

describe("the cutover from a 1.0 device (docs/projector-driver-design.md L1 to L5, section 7)", function()
	before_each(quiet)
	after_each(function()
		log.set_debug(false)
		log.set_prefix(nil)
		fake.define_driver("awol_projector", nil)
	end)

	describe("L1: one family of file names", function()
		it("asks GetDevices for both packages at once, its own file first, never for its own file alone", function()
			local _, c4 = added(nil, function() fake.add_v1_device({ address = HOST2 }) end)
			local filters = {}
			for _, args in ipairs(c4.calls_to("GetDevices")) do
				filters[type(args[1]) == "table" and tostring(args[1].C4iNames) or "?"] = true
			end
			assert.same({ ["awol_ltv3500.c4z,awol_projector.c4z"] = true }, filters)
			assert.same({}, c4.calls_to("GetDevicesByC4iName"))
		end)

		it("sees the 1.0 device as a sibling: its address and its id reach this device's rows", function()
			local env = added(nil, function() fake.add_v1_device({ address = HOST }) end)
			assert.equal(LEFT_TO, udp_row(env))
		end)

		it("reads a failed lookup as unknown, never as alone: it binds, as v1 did, and names nobody", function()
			local env, c4 = added(nil, function(_, c4)
				fake.add_v1_device({ address = HOST, udp = {} })
				c4.enumeration = "fail"
			end)
			assert.equal(1, binds(c4))
			assert.equal("listening", udp_row(env))
			assert.is_nil(env.Properties["Attention"]:find("Also controlled", 1, true))
		end)
	end)

	describe("L2: UDP 4352 follows the device that needs it", function()
		it("C1: a device added with no address leaves the port to the 1.0 device that has one", function()
			local env, c4 = added(nil, function() fake.add_v1_device({ address = HOST }) end)
			assert.equal(0, binds(c4), "no bind while device 1201 has the address")
			assert.equal(LEFT_TO, udp_row(env))
			assert.equal("No address: type this projector's address under Connections ▸ Network (UDP 4352 is left to "
				.. "device 1201 of this driver, which has an address; if it drives this same projector, clear its "
				.. "address first)", env.Properties["Status"])
			assert.is_nil(env.Properties["Attention"]:find("UDP 4352", 1, true), "leaving the port is no fault")
			c4.advance(config.DISCOVER_LADDER_MS[1] + 20000)
			assert.same({}, c4.calls_to("SendBroadcast"), "no search: nothing could hear its answers")
			assert.equal(0, binds(c4))
		end)

		it("binds as v1 did when it is alone, when the sibling has no address, or the page cannot be read", function()
			local _, alone = added()
			assert.equal(1, binds(alone), "alone (PX30a)")
			local _, beside = added(nil, function() fake.add_v1_device({ address = "", udp = {} }) end)
			assert.equal(1, binds(beside), "the sibling has no address either")
			local _, unread = added(nil, function(_, c4)
				fake.add_v1_device({ address = HOST, udp = {} })
				c4.bindings_by = "nil"
			end)
			assert.equal(1, binds(unread), "nothing says the sibling has an address")
		end)

		it("C3 to C9: binds at once on its address, retries at 2 s, 10 s, 60 s, then every minute, and takes the "
			.. "port within a minute of the 1.0 device's deletion", function()
			local env, c4 = added(nil, function() fake.add_v1_device({ address = HOST }) end)
			assert.equal(0, binds(c4))
			fake.set_device_address(OLD, "")                -- C3: the old device's address cleared
			fake.identify_network(env, 6001, HOST)          -- C4: typed on the new device
			assert.equal(1, binds(c4), "at once (L2 (b)), not at the next look")
			assert.equal("held by another driver", udp_row(env), "the 1.0 device still holds the port")
			c4.advance(0)
			assert.truthy(env.Properties["Attention"]:find("device 1201 of this driver, or another driver, holds it",
				1, true), env.Properties["Attention"])
			c4.advance(1999)
			assert.equal(1, binds(c4))
			c4.advance(1)
			assert.equal(2, binds(c4), "2 s")
			c4.advance(9999)
			assert.equal(2, binds(c4))
			c4.advance(1)
			assert.equal(3, binds(c4), "10 s later")
			c4.advance(60000)
			assert.equal(4, binds(c4), "60 s later")
			c4.advance(60000 * 10)
			assert.equal(14, binds(c4), "then every minute, never hourly (L2 (c))")
			fake.delete_device(OLD)                         -- C9
			c4.advance(60000)
			assert.equal(15, binds(c4))
			assert.equal("listening", udp_row(env), "within a minute of the deletion")
			assert.is_nil(env.Properties["Attention"]:find("UDP 4352", 1, true))
		end)

		it("binds at once on an address the dealer types while the old device keeps its own (no port to take)",
			function()
				local env, c4 = added(nil, function() fake.add_v1_device({ address = HOST, udp = {} }) end)
				assert.equal(0, binds(c4))
				fake.identify_network(env, 6001, HOST2)
				assert.equal(1, binds(c4))
				assert.equal("listening", udp_row(env))
			end)

		it("a restart with both devices (PX17): the one with the address keeps the port, whatever the order", function()
			local env, c4 = added(nil, function() fake.add_v1_device({ address = HOST, udp = {} }) end)
			assert.equal(0, binds(c4))
			local _, c4b = fake.restart(env)
			assert.equal(0, binds(c4b), "still no bind at the next late init")
		end)

		it("keeps a port it holds when its address is cleared beside a sibling that has one", function()
			local env, c4 = added(nil, function() fake.add_v1_device({ address = "", udp = {} }) end)
			fake.identify_network(env, 6001, HOST)
			assert.equal(1, binds(c4))
			fake.set_device_address(OLD, HOST2)
			fake.identify_network(env, 6001, nil)
			c4.advance(config.EDIT_SETTLE_MS + 10)
			assert.same({}, c4.calls_to("DestroyServer"), "releasing it could leave nobody listening")
			assert.equal("listening", udp_row(env))
		end)
	end)

	describe("L3: the proxy guard", function()
		local function guarded(how)
			return added(nil, function(env, c4)
				if how == "declared" then
					c4.config_info.proxies = '<proxy proxybindingid="5001" primary="True" name="AWOL LTV-3500 Pro">tv</proxy>'
				else
					fake.project.devices[fake.proxy_id(env, PROXY)].c4i = "tv.c4i"
				end
				fake.identify_network(env, 6001, HOST)   -- the address the tv device already had
				c4.calls = {}
			end)
		end

		for _, how in ipairs({ "declared", "device" }) do
			it("a tv-proxy device (" .. how .. ") is driven by nothing: no read, no wake, no bind, no write", function()
				local env, c4 = guarded(how)
				assert.equal("Stopped: this package does not drive a device with the tv proxy; nothing is sent (see "
					.. "Attention)", env.Properties["Status"])
				assert.equal(GUARD_TEXT, env.Properties["Attention"]:match("^[^·]+"):gsub("%s+$", ""))
				c4.advance(config.DISCOVER_REPEAT_MS)
				fake.identify_network(env, 6001, HOST2)
				c4.advance(config.EDIT_SETTLE_MS + 10)
				nothing_sent(c4)
				assert.is_nil(c4.persist["awol.controller"], "the device's store is another package's: not written")
			end)
		end

		-- A copy of this package renamed awol_projector.c4z, so that Update Driver takes it on a 1.0 device (the manual
		-- says never to): the device keeps its tv proxy, and Attention names this package by its identity, never by
		-- the file it runs as, which is the very file the way back names.
		it("names this package by its identity when it runs as awol_projector.c4z on a tv device", function()
			local env, c4 = added(nil, function(e, c4)
				c4.driver_file = "awol_projector.c4z"
				fake.project.devices[c4.device_id].c4i = "awol_projector.c4z"
				fake.project.devices[fake.proxy_id(e, PROXY)].c4i = "tv.c4i"
				-- what this package's own driver.xml declares, whatever its file is called
				c4.config_info.proxies = '<proxy proxybindingid="5001" primary="True" name="AWOL LTV-3500 Pro">projector'
					.. '</proxy>'
				fake.identify_network(e, 6001, HOST)
				c4.calls = {}
			end)
			assert.equal("awol_projector.c4z", c4:GetDriverFileName())
			assert.equal("Stopped: this package does not drive a device with the tv proxy; nothing is sent (see "
				.. "Attention)", env.Properties["Status"])
			assert.equal(GUARD_TEXT, env.Properties["Attention"]:match("^[^·]+"):gsub("%s+$", ""))
			assert.is_nil(env.Properties["Attention"]:find("awol_projector.c4z drives", 1, true))
			c4.advance(config.DISCOVER_REPEAT_MS)
			nothing_sent(c4)
		end)

		it("refuses every command and action with its reason, one record each, and fires the failed events", function()
			local env, c4 = guarded("declared")
			c4.calls = {}
			local function events()
				local out = {}
				for _, args in ipairs(c4.calls_to("FireEventByID")) do out[#out + 1] = args[1] end
				c4.calls = {}
				return out
			end
			env.ReceivedFromProxy(PROXY, "ON", {})
			assert.truthy(env.Properties["Last Action"]:find("On: not sent: this package does not drive this device's "
				.. "proxy (see Attention)", 1, true), env.Properties["Last Action"])
			assert.same({ 5 }, events(), "Power On Failed")
			env.ReceivedFromProxy(PROXY, "OFF", {})
			assert.same({ 6 }, events(), "Power Off Failed")
			env.ReceivedFromProxy(PROXY, "SET_INPUT", { INPUT = "1001" })
			assert.same({ 8 }, events(), "Command Failed")
			env.ReceivedFromProxy(PROXY, "START_UP", {})
			assert.same({ 8 }, events())
			env.ReceivedFromProxy(PROXY, "STOP_UP", {})
			assert.same({}, events(), "a STOP_ is logged only")
			env.ExecuteCommand("LUA_ACTION", { ACTION = "TestConnection" })
			assert.truthy(env.Properties["Last Action"]:find("Test Connection", 1, true), env.Properties["Last Action"])
			env.ExecuteCommand("LUA_ACTION", { ACTION = "FindProjector" })
			env.ExecuteCommand("Send Key", { Key = "Up" })
			assert.truthy(env.Properties["Last Action"]:find("Key Up: not sent (this package does not drive this device's "
				.. "proxy (see Attention))", 1, true), env.Properties["Last Action"])
			c4.advance(60000)
			nothing_sent(c4)
		end)

		it("is read at late init and never in OnDriverInit [API 22_miscellaneous/_13-GetDriverConfigInfo.md]", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			env.OnDriverInit("DIT_ADDING")
			assert.same({}, c4.calls_to("GetDriverConfigInfo"))
			assert.same({}, c4.calls_to("GetDevices"))
			env.OnDriverLateInit("DIT_ADDING")
			local proxies = 0
			for _, args in ipairs(c4.calls_to("GetDriverConfigInfo")) do
				if args[1] == "proxies" then proxies = proxies + 1 end
			end
			assert.equal(1, proxies)
		end)

		it("lets this package's own device run, and a proxy name nobody knows too", function()
			local env, c4 = added(nil, function(e)
				fake.project.devices[fake.proxy_id(e, PROXY)].c4i = "projector_v2.c4i"
			end)
			assert.equal(1, binds(c4))
			assert.is_nil(env.Properties["Status"]:find("Stopped", 1, true))
		end)
	end)

	describe("L4: also controlled by", function()
		it("names the 1.0 device on the same address, with its package and room, and changes nothing of it", function()
			local env, c4 = added(nil, function(e)
				fake.add_room(9, "Example Room")
				fake.add_v1_device({ address = HOST, udp = {}, room_id = 9 })
				fake.identify_network(e, 6001, HOST)
			end)
			c4.advance(config.EDIT_SETTLE_MS + 10)
			assert.truthy(env.Properties["Attention"]:find("Also controlled by device 1201 (awol_projector.c4z, Example "
				.. "Room): two devices drive this projector; clear the address of the one not in use", 1, true),
				env.Properties["Attention"])
			for _, name in ipairs({ "SetBindingAddress", "Bind", "Unbind", "RenameDevice", "AddDevice" }) do
				assert.same({}, c4.calls_to(name), name)
			end
			-- the old device's address cleared (C3): the item goes at the next lookup
			fake.set_device_address(OLD, "")
			c4.advance(config.SYNC_MS + 1000)
			env.OnPropertyChanged("MAC Address Override")
			assert.is_nil(env.Properties["Attention"]:find("Also controlled", 1, true), env.Properties["Attention"])
		end)

		it("says nothing for a 1.0 device at another address, or under the proxy guard", function()
			local env = added(nil, function(e)
				fake.add_v1_device({ address = HOST2, udp = {} })
				fake.identify_network(e, 6001, HOST)
			end)
			assert.is_nil(env.Properties["Attention"]:find("Also controlled", 1, true))
			local blocked = added(nil, function(e, c4)
				c4.config_info.proxies = "<proxy>tv</proxy>"
				fake.add_v1_device({ address = HOST, udp = {} })
				fake.identify_network(e, 6001, HOST)
			end)
			assert.equal(GUARD_TEXT, blocked.Properties["Attention"], "the guard's item alone")
		end)
	end)

	describe("L5: a d-pad hold on the projector proxy", function()
		it("is one press, and its STOP_ is logged whatever Debug Mode says (B4)", function()
			local env = added(nil, function(e) fake.identify_network(e, 6001, HOST) end)
			local lines = capture_log()
			env.ReceivedFromProxy(PROXY, "STOP_DOWN", {})
			assert.is_true(has(lines, "STOP_DOWN received from the projector proxy"), table.concat(lines, "\n"))
			assert.is_false(log.enabled("debug"), "Debug Mode is Off")
		end)
	end)
end)
