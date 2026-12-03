-- The AWOL Vision LTV-3500 Pro driver's own entry points and wiring
-- (docs/v1-design.md section 4.18): its driver.xml as the release-1 frame
-- leaves it (the ledger, tests/spec/ledger_spec.lua, holds every id), late
-- init, Debug Mode's automatic Off, the address, the routing to the modules
-- and the teardown; the build kind (the Hue project's I-4 to I-6) and the dev
-- loop's hook, which has the Modern Forms fan driver's shape. The checks every
-- driver passes are in drivers_spec.lua; the driver end to end against the
-- fake projector in complaint_spec.lua and lifecycle_spec.lua. Ported from the
-- owner's Modern Forms project's scaffold spec
-- (corytron/c4-modernforms-driver, tests/spec/fan_driver_spec.lua at 8c47453).

local fake = require("helpers.fake_c4")
local log = require("common.log")

local DRIVER = "awol_projector"
local NAME = "AWOL Vision LTV-3500 Pro (community)"
local PREFIX = "AWOL Projector"
-- tools/devserver.py on the development VM (placeholder address, the
-- project's dev-server port), and a second one.
local DEV_SERVER = "192.0.2.7:8082"
local OTHER_SERVER = "192.0.2.9:8082"

local function quiet()
	log.sink = function() end
end

local function capture_log()
	local lines = {}
	log.sink = function(line) lines[#lines + 1] = line end
	return lines
end

local function read(path)
	local file = assert(io.open(path))
	local text = file:read("*a")
	file:close()
	return text
end

local function field(body, tag)
	return body and body:match("<" .. tag .. ">(.-)</" .. tag .. ">")
end

local function delays(c4)
	local out = {}
	for _, timer in ipairs(c4.active_timers()) do out[#out + 1] = timer.delay end
	table.sort(out)
	return out
end

-- `fn()` with the package module `name` answered by `loader` (a function
-- returning the module, or raising as a missing or broken one does; nil:
-- whatever the search path finds); the real module comes back afterwards.
-- Returns what `fn` returns.
local function with_module(name, loader, fn)
	package.loaded[name] = nil
	package.preload[name] = loader
	local ok, result = pcall(fn)
	package.preload[name] = nil
	package.loaded[name] = nil
	assert(ok, result)
	return result
end

local function with_devloop(loader, fn)
	return with_module("common.devloop", loader, fn)
end

-- `fn()` in a package of the given kind: tools/build.sh writes
-- common/build_kind.lua, "dev" or "release", into every package.
local function with_build_kind(kind, fn)
	return with_module("common.build_kind", function() return kind end, fn)
end

-- A stand-in dev loop recording the calls the driver makes, in order.
local function stub_devloop()
	local stub = { calls = {} }
	function stub.start(host)
		stub.calls[#stub.calls + 1] = { "start", host }
		return true
	end
	function stub.stop()
		stub.calls[#stub.calls + 1] = { "stop" }
	end
	return stub
end

-- `fn()` with print replaced by a recorder; returns the lines printed.
local function with_print(fn)
	local printed = {}
	local real_print = _G.print
	_G.print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
	local ok, err = pcall(fn)
	_G.print = real_print
	assert(ok, err)
	return printed
end

describe("AWOL Vision LTV-3500 Pro driver", function()
	before_each(quiet)
	after_each(function()
		log.set_debug(false)
		log.set_prefix(nil)
	end)

	describe("driver.xml", function()
		local xml = read("src/" .. DRIVER .. "/driver.xml")
		local bare = xml:gsub("<!%-%-.-%-%->", "")

		it("is the release-1 frame: tv proxy on 5001 with the icon pair, no combo, 3.3.0 (v1 section 3.1)", function()
			assert.equal(NAME, field(bare, "name"))
			assert.equal("AWOL Vision", field(bare, "manufacturer"))
			assert.equal("IP", field(bare, "controlmethod"))
			assert.is_nil(field(bare, "combo"), "the scaffold's combo element is removed")
			assert.truthy(bare:find('<proxy proxybindingid="5001" primary="True" name="AWOL LTV-3500 Pro"'
				.. ' image_source="c4z" small_image="images/devices_sm/awol_projector_16.png"'
				.. ' large_image="images/devices_lg/awol_projector_32.png">tv</proxy>', 1, true))
			assert.equal("3.3.0", field(bare, "minimum_os_version"))
			assert.equal("Audio/Video", field(field(bare, "composer_categories") or "", "category"))
			assert.truthy(bare:find("<id>6001</id>", 1, true))
		end)

		it("marks every row a check must still settle with PENDING and the check's name", function()
			-- Section 3.14: the checks the frame waits for; the Q11 marker went with the "no icons" comment.
			-- A check is named as a whole token: "PENDING K1" is not "PENDING K13" or "PENDING K19", so
			-- deleting the real K1 marker on connection 6001 fails this case. K3 is marked twice, on
			-- connection 6001 (the driver's own write of the address) and on Find And Follow Address (its
			-- tooltip describes what the driver does only once the address flags are on, V46).
			for _, row in ipairs({ { "K12" }, { "K1" }, { "K3", 2 }, { "K13" }, { "K17" }, { "K19" }, { "K20" },
				{ "G1" }, { "H7" }, { "PTK1" }, { "PTK2" } }) do
				local check, least = row[1], row[2] or 1
				local count = 0
				for _ in xml:gmatch("PENDING " .. check .. "[^%w]") do count = count + 1 end
				assert.is_true(count >= least, check .. ": " .. count .. " marker(s), " .. least .. " wanted")
			end
			assert.is_nil(xml:find("PENDING Q11", 1, true), "the Q11 marker is removed")
		end)

		it("declares the 20 rows of section 3.5 in order, and Dev Server in development builds only", function()
			local names = {}
			for body in bare:gmatch("<property>(.-)</property>") do names[#names + 1] = field(body, "name") end
			assert.same({ "Driver Version", "Debug Mode", "Status", "Last Action", "Attention", "Power State",
				"Current Input", "Picture", "Control Ports", "Projector", "Projector Address", "MAC Address",
				"MAC Address Override", "PJLink Password", "Found Projectors", "Inputs", "Find And Follow Address",
				"Power On Delay (s)", "Input Switch Delay (s)", "Power-On Timing", "Dev Server" }, names)
			local block = xml:match("<!%-%- DEV%-ONLY BEGIN.-<!%-%- DEV%-ONLY END %-%->")
			assert.truthy(block and block:find("<name>Dev Server</name>", 1, true))
			local password = bare:match("<property>%s*<name>PJLink Password</name>(.-)</property>")
			assert.equal("true", field(password, "password"))
		end)
	end)

	describe("startup", function()
		it("adds the five variables in OnDriverInit, seeded from awol.seen, and nothing else", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			c4.persist["awol.seen"] = { power = "on", input = "32", blank = "11" }
			env.OnDriverInit("DIT_STARTUP")
			local names = {}
			for _, call in ipairs(c4.calls) do
				assert.truthy(call.name == "AddVariable" or call.name == "PersistGetValue", call.name)
				if call.name == "AddVariable" then names[#names + 1] = call.args[1] end
			end
			assert.same({ "POWER_STATE", "IS_ON", "CURRENT_INPUT", "PICTURE_BLANKED", "ATTENTION" }, names)
			assert.same({ "On", "1", "HDMI 2", "1", "" }, { c4.variables.POWER_STATE.value, c4.variables.IS_ON.value,
				c4.variables.CURRENT_INPUT.value, c4.variables.PICTURE_BLANKED.value, c4.variables.ATTENTION.value })
			assert.same({}, c4.calls_to("PersistSetValue"), "OnDriverInit writes nothing")
		end)

		it("shows its version and its rows at late init with no address, and contacts nothing", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			env.OnDriverInit("DIT_ADDING")
			env.OnDriverLateInit("DIT_ADDING")
			assert.equal("1", env.Properties["Driver Version"])
			assert.equal("No address: identify the projector under Connections ▸ Network", env.Properties["Status"])
			assert.equal("Unknown", env.Properties["Power State"])
			assert.equal("Unknown", env.Properties["Current Input"])
			assert.equal("None", env.Properties["Attention"])
			assert.equal("Not known yet", env.Properties["MAC Address"])
			assert.equal("", env.Properties["Projector Address"])
			assert.equal("HDMI 1: nothing bound · HDMI 2: nothing bound · HDMI 3: nothing bound · AV In: nothing bound",
				env.Properties["Inputs"])
			assert.is_false(log.enabled("debug"))
			assert.same({}, c4.active_timers())
			for _, name in ipairs({ "CreateTCPClient", "SendWOL", "SendBroadcast", "SendToProxy", "NetConnect" }) do
				assert.same({}, c4.calls_to(name), name)
			end
			assert.same({ { 4352, "", true } }, (function()
				local out = {}
				for _, args in ipairs(c4.calls_to("CreateServer")) do out[#out + 1] = { args[1], args[2], args[3] } end
				return out
			end)(), "UDP 4352 bound with no delimiter (V18)")
			assert.equal(1, c4.persist["awol.schema"])
			assert.equal("10.0.2.10", c4.persist["awol.controller"])
		end)

		it("applies a Debug Mode already On at late init, and follows its changes", function()
			local env = fake.load_driver(DRIVER, { ["Debug Mode"] = "On" })
			env.OnDriverLateInit("DIT_STARTUP")
			assert.is_true(log.enabled("debug"))
			env.Properties["Debug Mode"] = "Off"
			env.OnPropertyChanged("Debug Mode")
			assert.is_false(log.enabled("debug"))
		end)

		it("logs with its own prefix", function()
			local env = fake.load_driver(DRIVER, { ["Debug Mode"] = "On" })
			env.OnDriverLateInit("DIT_STARTUP")
			local lines = capture_log()
			env.ExecuteCommand("LUA_ACTION", { ACTION = "Some Action" })
			assert.same({ "[DEBUG] " .. PREFIX .. ": ExecuteCommand LUA_ACTION Some_Action",
				"[DEBUG] " .. PREFIX .. ": no command handler for Some_Action" }, lines)
		end)

		it("looks at its version again at 5 s and 10 s while Director answers nothing", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			c4.config_info.version = ""
			env.OnDriverLateInit("DIT_ADDING")
			assert.equal("", env.Properties["Driver Version"])
			assert.same({ 5000 }, delays(c4))
			c4.fire_timers()
			assert.same({ 10000 }, delays(c4))
			c4.config_info.version = "7"
			c4.fire_timers()
			assert.equal("7", env.Properties["Driver Version"])
			assert.same({}, delays(c4), "found: no third look")
		end)

		it("gives up after the third look", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			c4.config_info.version = ""
			env.OnDriverLateInit("DIT_ADDING")
			c4.fire_timers()
			c4.fire_timers()
			assert.same({}, delays(c4))
			assert.equal("", env.Properties["Driver Version"])
			assert.equal(3, #c4.calls_to("GetDriverConfigInfo"))
		end)

		it("shows the build's own stamp when Director answers the lookup with nothing", function()
			with_module("common.build_version", function() return "196" end, function()
				local env, c4 = fake.load_driver(DRIVER, {})
				c4.config_info.version = ""
				env.OnDriverLateInit("DIT_ADDING")
				assert.equal("196", env.Properties["Driver Version"])
				assert.same({}, delays(c4))
			end)
		end)

		it("keeps one look pending when late init runs again, and stops it on destroy", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			c4.config_info.version = ""
			env.OnDriverLateInit("DIT_STARTUP")
			c4.fire_timers()
			assert.same({ 10000 }, delays(c4))
			env.OnDriverLateInit("DIT_UPDATING")
			assert.same({ 5000 }, delays(c4), "the pending look was replaced")
			env.OnDriverDestroyed("DIT_UPDATING")
			assert.same({}, delays(c4))
			c4.config_info.version = "7"
			assert.equal(0, c4.fire_timers())
			assert.equal("", env.Properties["Driver Version"], "no stray write after the destroy")
			assert.has_no.errors(function() env.OnDriverDestroyed("DIT_UPDATING") end, "nothing pending is fine")
		end)

		it("says so on Driver Version and Status on a controller older than 3.3.0, and runs on (V3)", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			c4.director_version = "3.2.3.501234"
			env.OnDriverLateInit("DIT_ADDING")
			assert.equal("1: needs controller OS 3.3.0 or later", env.Properties["Driver Version"])
			assert.equal("Needs controller OS 3.3.0 or later", env.Properties["Status"])
			c4.director_version = table.concat({ 4, 0, 0, 1 }, ".") -- an OS version, not an address
			env.OnDriverLateInit("DIT_UPDATING")
			assert.equal("1", env.Properties["Driver Version"])
		end)

		it("ignores commands and messages no handler knows, and never logs the PJLink password", function()
			local env, c4 = fake.load_driver(DRIVER, { ["Debug Mode"] = "On" })
			env.OnDriverLateInit("DIT_STARTUP")
			c4.calls = {}
			local lines = capture_log()
			assert.has_no.errors(function()
				env.ExecuteCommand("DEV_RELOAD", {})
				env.ReceivedFromProxy(9999, "ON", {})
				env.OnPropertyChanged("Driver Version")
				env.Properties["PJLink Password"] = "TEST-PASSWORD-NOT-REAL"
				env.OnPropertyChanged("PJLink Password")
			end)
			for _, call in ipairs(c4.calls) do
				assert.truthy(call.name == "GetBindingAddress" or call.name == "GetTime", call.name)
			end
			for _, line in ipairs(lines) do
				assert.is_nil(line:find("TEST-PASSWORD-NOT-REAL", 1, true), line)
			end
		end)
	end)

	describe("wiring (section 4.18)", function()
		it("follows the address on the Network tab: the row, the reads, and no address at all", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			env.OnDriverInit("DIT_ADDING")
			env.OnDriverLateInit("DIT_ADDING")
			fake.identify_network(env, 6001, "10.0.2.160")
			assert.equal("10.0.2.160", env.Properties["Projector Address"])
			assert.equal("Reading the projector at 10.0.2.160…", env.Properties["Status"])
			c4.advance(10)
			assert.truthy(#c4.calls_to("CreateTCPClient") >= 1, "a read at the new address")
			fake.identify_network(env, 6001, nil)
			assert.equal("", env.Properties["Projector Address"])
			assert.equal("No address: identify the projector under Connections ▸ Network", env.Properties["Status"])
			assert.equal("offline", c4.binding_status[6001])
			assert.same({}, c4.calls_to("SendWOL"))
		end)

		it("routes the proxy, actions, commands, TestCondition and OnServerDataIn to the modules", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			c4.persist["awol.seen"] = { power = "on" }
			env.OnDriverInit("DIT_STARTUP")
			env.OnDriverLateInit("DIT_STARTUP")
			assert.is_true(env.TestCondition("IS_ON", { VALUE = "True" }))
			assert.is_true(env.TestCondition("POWER_STATE", { LOGIC = "EQUAL", VALUE = "On" }))
			assert.is_false(env.TestCondition("NO_SUCH", {}))
			env.ReceivedFromProxy(5001, "PULSE_VOL_UP", {})
			c4.advance(10)
			assert.truthy(env.Properties["Last Action"]:find("Not supported by the projector: the room's receiver", 1, true))
			env.ExecuteCommand("Send Key", { Key = "Nope" })
			assert.truthy(env.Properties["Last Action"]:find("Key Nope: not sent", 1, true))
			env.ExecuteCommand("LUA_ACTION", { ACTION = "TestConnection" })
			assert.truthy(env.Properties["Last Action"]:find("Test Connection: not done (no address)", 1, true))
			assert.has_no.errors(function() env.OnServerDataIn(101, "%2INPT=31\r", "10.0.2.160", 40321) end)
		end)

		it("turns Debug Mode off after DEBUG_HOURS, keeping the deadline across a restart (V28, EC T7)", function()
			local config = require("projector.config")
			local env, c4 = fake.load_driver(DRIVER, {})
			env.OnDriverLateInit("DIT_ADDING")
			env.Properties["Debug Mode"] = "On"
			env.OnPropertyChanged("Debug Mode")
			assert.is_true(log.enabled("debug"))
			local deadline = c4.persist["awol.debug_until"]
			assert.equal(os.time() + config.DEBUG_HOURS * 3600, deadline)
			assert.same({ config.DEBUG_HOURS * 3600000 }, delays(c4))
			-- a restart keeps the deadline
			env.OnDriverDestroyed("DIT_UPDATING")
			env.OnDriverLateInit("DIT_UPDATING")
			assert.equal(deadline, c4.persist["awol.debug_until"])
			assert.equal(1, #delays(c4))
			c4.fire_timers()
			assert.is_false(log.enabled("debug"))
			assert.equal("Off", env.Properties["Debug Mode"])
			assert.is_nil(c4.persist["awol.debug_until"])
			assert.truthy(env.Properties["Last Action"]:find("Debug Mode turned itself off after 8 hours", 1, true))
			-- a deadline already past at late init turns it off at once
			c4.persist["awol.debug_until"] = os.time() - 1
			env.Properties["Debug Mode"] = "On"
			env.OnDriverLateInit("DIT_STARTUP")
			assert.is_false(log.enabled("debug"))
			assert.equal("Off", env.Properties["Debug Mode"])
		end)

		it("closes every socket and the listener at destroy and stops every timer, sending nothing", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			env.OnDriverInit("DIT_ADDING")
			env.OnDriverLateInit("DIT_ADDING")
			fake.identify_network(env, 6001, "10.0.2.160")
			c4.advance(10)
			env.OnDriverDestroyed("DIT_UPDATING")
			assert.same({}, c4.active_timers())
			assert.same({ { 4352 } }, c4.calls_to("DestroyServer"))
			assert.truthy(#c4.calls_to("TCPClient:Close") >= 1, "the read's client closed")
			assert.same({}, c4.calls_to("SendWOL"))
		end)
	end)

	describe("build kind", function()
		it("a dev build's Driver Version reads <build>-dev, Director's number or the stamp alike", function()
			with_build_kind("dev", function()
				local env = fake.load_driver(DRIVER, {})
				env.OnDriverLateInit("DIT_ADDING")
				assert.equal("1-dev", env.Properties["Driver Version"])
				with_module("common.build_version", function() return "196" end, function()
					local again = fake.load_driver(DRIVER, {})
					again.C4.config_info.version = ""
					again.OnDriverLateInit("DIT_ADDING")
					assert.equal("196-dev", again.Properties["Driver Version"])
				end)
			end)
		end)

		it("a dev build keeps a version that says -dev already as it is", function()
			with_build_kind("dev", function()
				local env, c4 = fake.load_driver(DRIVER, {})
				c4.config_info.version = "196-dev"
				env.OnDriverLateInit("DIT_ADDING")
				assert.equal("196-dev", env.Properties["Driver Version"])
			end)
		end)

		it("a dev build leaves the Lua command window as dp3 opened it", function()
			with_build_kind("dev", function()
				local env, c4 = fake.load_driver(DRIVER, {})
				env.OnDriverInit("DIT_ADDING")
				assert.same({}, c4.calls_to("AllowExecute"))
			end)
		end)

		it("a release build locks the Lua command window in OnDriverInit and shows the bare number", function()
			with_build_kind("release", function()
				local env, c4 = fake.load_driver(DRIVER, {})
				env.OnDriverInit("DIT_ADDING")
				local first = c4.calls[1]
				assert.same({ "AllowExecute", false }, { first.name, first.args[1] }, "AllowExecute first")
				for i = 2, #c4.calls do
					local name = c4.calls[i].name
					assert.truthy(name == "AddVariable" or name == "PersistGetValue", "then only the variables: " .. name)
				end
				env.OnDriverLateInit("DIT_ADDING")
				assert.equal("1", env.Properties["Driver Version"])
			end)
		end)

		it("a release build carries on when AllowExecute fails, with a warning", function()
			with_build_kind("release", function()
				local env, c4 = fake.load_driver(DRIVER, {})
				function c4:AllowExecute() error("not here") end
				local lines = capture_log()
				assert.has_no.errors(function() env.OnDriverInit("DIT_ADDING") end)
				assert.equal(1, #lines)
				assert.truthy(lines[1]:find("^%[WARN%] " .. PREFIX .. ": C4:AllowExecute%(false%) failed: .*not here"),
					lines[1])
			end)
		end)

		it("a release build never loads the dev loop, even a copy an earlier dev build left behind", function()
			local stub = stub_devloop()
			with_devloop(function() return stub end, function()
				with_build_kind("release", function()
					local env = fake.load_driver(DRIVER, { ["Dev Server"] = DEV_SERVER })
					assert.is_nil(package.loaded["common.devloop"], "not even required")
					assert.is_nil(require("common.dispatch").properties["Dev_Server"])
					env.OnDriverInit("DIT_STARTUP")
					env.OnDriverLateInit("DIT_STARTUP")
					env.Properties["Dev Server"] = OTHER_SERVER
					env.OnPropertyChanged("Dev Server")
					assert.same({}, stub.calls)
				end)
			end)
		end)

		it("takes a build kind it does not know for a run from source: no lock, no suffix", function()
			with_build_kind("beta", function()
				local env, c4 = fake.load_driver(DRIVER, {})
				env.OnDriverInit("DIT_ADDING")
				env.OnDriverLateInit("DIT_ADDING")
				assert.same({}, c4.calls_to("AllowExecute"))
				assert.equal("1", env.Properties["Driver Version"])
			end)
		end)

		it("reads the kind afresh at every load, never an answer an earlier install left in package.loaded", function()
			local env = fake.load_driver(DRIVER, {})
			-- What a Lua state Director kept across an install might still hold.
			package.loaded["common.build_kind"] = "dev"
			local ok, err = pcall(function()
				local chunk = assert(loadfile("src/" .. DRIVER .. "/driver.lua"))
				setfenv(chunk, env)
				chunk()
				env.OnDriverLateInit("DIT_UPDATING")
				assert.equal("1", env.Properties["Driver Version"], "this package has no build_kind module")
			end)
			package.loaded["common.build_kind"] = nil
			assert(ok, err)
		end)
	end)

	describe("dev loop hook", function()
		it("starts the loop last in late init when Dev Server holds a host:port, trimmed", function()
			local stub = stub_devloop()
			with_devloop(function() return stub end, function()
				local env = fake.load_driver(DRIVER, { ["Dev Server"] = " " .. DEV_SERVER .. " " })
				local version_at_start
				stub.start = function(host)
					version_at_start = env.Properties["Driver Version"]
					stub.calls[#stub.calls + 1] = { "start", host }
				end
				env.OnDriverInit("DIT_STARTUP")
				assert.same({}, stub.calls)
				env.OnDriverLateInit("DIT_STARTUP")
				assert.same({ { "start", DEV_SERVER } }, stub.calls, "the replay of the row waits for late init")
				assert.equal("1", version_at_start, "the rest of late init ran first")
			end)
		end)

		it("follows Dev Server changes after late init: a new host starts it there, empty stops it", function()
			local stub = stub_devloop()
			with_devloop(function() return stub end, function()
				local env = fake.load_driver(DRIVER, { ["Dev Server"] = DEV_SERVER })
				env.OnDriverLateInit("DIT_STARTUP")
				local lines = capture_log()
				env.Properties["Dev Server"] = OTHER_SERVER
				env.OnPropertyChanged("Dev Server")
				env.Properties["Dev Server"] = "  "
				env.OnPropertyChanged("Dev Server")
				assert.same({ { "start", DEV_SERVER }, { "start", OTHER_SERVER }, { "stop" } }, stub.calls)
				assert.same({ PREFIX .. ": dev loop: starting against " .. OTHER_SERVER }, lines)
			end)
		end)

		it("with an empty Dev Server only passes the replay's stop on, and starts nothing", function()
			local stub = stub_devloop()
			with_devloop(function() return stub end, function()
				local env = fake.load_driver(DRIVER, {})
				env.OnDriverLateInit("DIT_STARTUP")
				assert.same({ { "stop" } }, stub.calls)
			end)
		end)

		it("a package without common.devloop has no Dev Server handler and prints nothing", function()
			local printed = with_print(function()
				with_devloop(function() error("module 'common.devloop' not found: release build") end, function()
					local env, c4 = fake.load_driver(DRIVER, { ["Dev Server"] = DEV_SERVER })
					assert.is_nil(require("common.dispatch").properties["Dev_Server"])
					env.OnDriverLateInit("DIT_STARTUP")
					env.Properties["Dev Server"] = ""
					env.OnPropertyChanged("Dev Server")
					assert.equal("1", env.Properties["Driver Version"])
					assert.same({}, c4.transfers, "no loop, no request")
					assert.same({}, c4.active_timers())
				end)
			end)
			assert.same({}, printed)
		end)

		it("takes the controller's wording for a missing module as a release build too", function()
			local printed = with_print(function()
				with_devloop(function() error("An unknown error occurred") end, function()
					fake.load_driver(DRIVER, {})
					assert.is_nil(require("common.dispatch").properties["Dev_Server"])
				end)
			end)
			assert.same({}, printed)
		end)

		it("says so through print when the dev loop fails to load for another reason", function()
			local printed = with_print(function()
				with_devloop(function() error("boom") end, function()
					fake.load_driver(DRIVER, {})
					assert.is_nil(require("common.dispatch").properties["Dev_Server"])
				end)
			end)
			assert.equal(1, #printed)
			assert.truthy(printed[1]:find("^%[ERROR%] " .. PREFIX .. ": common%.devloop failed to load: .*boom"),
				printed[1])
		end)

		it("comes through the dev loop's reload: the loop is asked for the same host again, nothing doubles", function()
			local stub = stub_devloop()
			with_devloop(function() return stub end, function()
				local env, c4 = fake.load_driver(DRIVER, { ["Dev Server"] = DEV_SERVER })
				c4.config_info.version = ""
				env.OnDriverLateInit("DIT_STARTUP")
				assert.same({ 5000 }, delays(c4), "a version look pending when the reload comes")
				-- The reload (common/devloop.lua): OnDriverDestroyed, the driver's
				-- modules cleared but the loop's own, driver.lua again, both inits.
				env.OnDriverDestroyed("DIT_UPDATING")
				for name in pairs(package.loaded) do
					if name:match("^common%.") and name ~= "common.log" and name ~= "common.devloop" then
						package.loaded[name] = nil
					end
				end
				local chunk = assert(loadfile("src/" .. DRIVER .. "/driver.lua"))
				setfenv(chunk, env)
				chunk()
				env.OnDriverInit("DIT_UPDATING")
				env.OnDriverLateInit("DIT_UPDATING")
				assert.same({ { "start", DEV_SERVER }, { "start", DEV_SERVER } }, stub.calls,
					"once per late init; start is the loop's to make idempotent for one host")
				assert.same({ 5000 }, delays(c4), "one version look, the new code's")
				env.Properties["Dev Server"] = ""
				env.OnPropertyChanged("Dev Server")
				assert.same({ "stop" }, stub.calls[3], "the new code's handler answers")
			end)
		end)

		it("drives the real common/devloop.lua: Dev Server starts it, clearing the row stops it", function()
			local env, c4 = fake.load_driver(DRIVER, { ["Dev Server"] = DEV_SERVER })
			local devloop = require("common.devloop") -- the instance the driver loaded
			local real_print = _G.print
			_G.print = function() end -- the loop's own messages bypass log.sink
			local ok, err = pcall(function()
				env.OnDriverLateInit("DIT_STARTUP")
				assert.is_true(devloop.running())
				local repeating = {}
				for _, args in ipairs(c4.calls_to("SetTimer")) do
					if args[2] == true then repeating[#repeating + 1] = args[1] end
				end
				assert.same({ devloop.INTERVAL_MS }, repeating, "one repeating poll timer")
				local to_server = 0
				for _, t in ipairs(c4.transfers) do
					if t.url:find("http://" .. DEV_SERVER .. "/", 1, true) == 1 then to_server = to_server + 1 end
				end
				assert.truthy(to_server >= 1, "the loop talks to the dev server")
				assert.equal(DRIVER, devloop.own_tree(), "it polls for this driver's tree")

				env.Properties["Dev Server"] = ""
				env.OnPropertyChanged("Dev Server")
				assert.is_false(devloop.running())
			end)
			devloop.stop()
			_G.print = real_print
			assert(ok, err)
		end)
	end)
end)
