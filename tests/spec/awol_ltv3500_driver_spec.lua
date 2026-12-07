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
local fake_projector = require("helpers.fake_projector")
local log = require("common.log")
local config = require("projector.config")

local DRIVER = "awol_ltv3500"
local NAME = "AWOL Vision LTV-3500 Pro Projector (community)"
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

-- Every outcome record the driver's surfaces keep (projector/surface.lua sf:history()): fake.load_driver has just
-- loaded the module afresh, and the driver calls surface.new at late init. Returns last(cmd): the latest record of
-- that command (beta 4's short Last Action leaves out what the record still holds: its result, reason, detail).
local function watch_records()
	local sm = package.loaded["projector.surface"]
	local got, orig = {}, sm.new
	sm.new = function(ctx)
		local sf = orig(ctx)
		got[#got + 1] = sf
		return sf
	end
	return function(cmd)
		local sf = got[#got]
		local h = sf and sf:history() or {}
		for i = #h, 1, -1 do
			if cmd == nil or h[i].cmd == cmd then return h[i] end
		end
		return nil
	end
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

-- The delays of the timers armed, sorted. The address module's standing compare of the page with its record
-- (config.SYNC_MS, address-follow section 5.2) is left out: it is there in every late init, and the specs that count
-- timers are about something else. With the switch Off (QUIET below) it is the only timer the address feature arms.
-- So are the two later hides of the renamed properties' old rows (400 ms and 1.5 s after each late init, the 2.0
-- contract's section 12 H5; property_rename_spec.lua checks them).
local HIDE_AGAIN = { [400] = true, [1500] = true }

local function delays(c4)
	local out, skipped, hides = {}, false, {}
	for _, timer in ipairs(c4.active_timers()) do
		if timer.delay == config.SYNC_MS and not skipped then
			skipped = true
		elseif HIDE_AGAIN[timer.delay] and not hides[timer.delay] then
			hides[timer.delay] = true
		else
			out[#out + 1] = timer.delay
		end
	end
	table.sort(out)
	return out
end

-- `Follow Address` Off: a device with no address does not search, so its late init arms no ladder.
local QUIET = { ["Follow Address"] = "Off" }

local function quiet_props(extra)
	local props = {}
	for k, v in pairs(QUIET) do props[k] = v end
	for k, v in pairs(extra or {}) do props[k] = v end
	return props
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
		fake.set_net_transport(nil) -- a fake projector attached by a spec does not outlive it
	end)

	describe("driver.xml", function()
		local xml = read("src/" .. DRIVER .. "/driver.xml")
		local bare = xml:gsub("<!%-%-.-%-%->", "")

		it("is the 2.0 frame: the projector proxy on 5001 with the icon pair, ip, no combo, 3.3.0 (contract P2, P4, F1)",
			function()
				assert.equal(NAME, field(bare, "name"))
				assert.equal("AWOL Vision", field(bare, "manufacturer"))
				assert.equal("ip", field(bare, "controlmethod"), "lower case, as Composer knows it (P4, #43)")
				assert.is_nil(field(bare, "combo"), "the scaffold's combo element is removed")
				assert.truthy(bare:find('<proxy proxybindingid="5001" primary="True" name="AWOL LTV-3500 Pro"'
					.. ' image_source="c4z" small_image="images/devices_sm/awol_ltv3500_16.png"'
					.. ' large_image="images/devices_lg/awol_ltv3500_32.png">projector</proxy>', 1, true))
				assert.equal("3.3.0", field(bare, "minimum_os_version"))
				assert.equal("Audio/Video", field(field(bare, "composer_categories") or "", "category"))
				assert.truthy(bare:find("<id>6001</id>", 1, true))
			end)

		it("declares Navigator's five icons at this package's own file name (contract F4)", function()
			local icons = {}
			local block = field(field(bare, "capabilities") or "", "navigator_display_option") or ""
			if block == "" then block = bare:match("<navigator_display_option.-</navigator_display_option>") or "" end
			for w, h, url in block:gmatch('<Icon width="(%d+)" height="(%d+)">(.-)</Icon>') do
				assert.equal(w, h)
				icons[#icons + 1] = url
			end
			local want = {}
			for i, n in ipairs({ 70, 90, 300, 512, 1024 }) do
				want[i] = "controller://driver/" .. DRIVER .. "/icons/device/experience_" .. n .. ".png"
			end
			assert.same(want, icons)
		end)

		it("marks every row a check must still settle with PENDING and the check's name", function()
			-- Section 3.14: the checks the frame waits for; the Q11 marker went with the "no icons" comment.
			-- A check is named as a whole token: "PENDING K1" is not "PENDING K13" or "PENDING K19", so
			-- deleting the real K1 marker on connection 6001 fails this case. K12 (the proxy) and K17
			-- (Navigator's icons) are settled by the 2.0 contract (O1, F4), so their markers may go. K3 is
			-- settled by Round 1 (#77, follow-enable-design.md section 4.2 row 1): its two markers, on
			-- connection 6001 (the driver's own write of the address) and on Follow Address (V46), are gone.
			for _, row in ipairs({ { "K1" }, { "K13" }, { "K19" }, { "K20" },
				{ "G1" }, { "H7" }, { "PTK1" }, { "PTK2" } }) do
				local check, least = row[1], row[2] or 1
				local count = 0
				for _ in xml:gmatch("PENDING " .. check .. "[^%w]") do count = count + 1 end
				assert.is_true(count >= least, check .. ": " .. count .. " marker(s), " .. least .. " wanted")
			end
			assert.is_nil(xml:find("PENDING Q11", 1, true), "the Q11 marker is removed")
			assert.is_nil(xml:find("PENDING K3[^%w]"), "K3 is settled (#77)")
		end)

		it("declares the 20 rows of section 3.5 in order, beta 3's three old rows after them, and Dev Server in"
			.. " development builds only (contract §12 H5)", function()
			local names = {}
			for body in bare:gmatch("<property>(.-)</property>") do names[#names + 1] = field(body, "name") end
			assert.same({ "Driver Version", "Debug Mode", "Status", "Last Action", "Attention", "Power State",
				"Current Input", "Picture", "Control Ports", "Projector", "Projector Address", "MAC Address",
				"MAC Override", "PJLink Password", "Found Projectors", "Inputs", "Follow Address",
				"Power On Delay (s)", "Input Delay (s)", "Power-On Timing",
				"MAC Address Override", "Find And Follow Address", "Input Switch Delay (s)", "Dev Server" }, names)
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
			assert.equal("No address: searching the network", env.Properties["Status"])
			assert.equal("Unknown", env.Properties["Power State"])
			assert.equal("Unknown", env.Properties["Current Input"])
			assert.equal("None", env.Properties["Attention"])
			assert.equal("Not known yet", env.Properties["MAC Address"])
			assert.equal("none", env.Properties["Projector Address"], "the address module's row (AF28)")
			assert.equal(require("projector.texts").TIMING_NONE, env.Properties["Power-On Timing"],
				"every late init writes the none text (PTA6)")
			assert.equal("Nothing bound (4 free)", env.Properties["Inputs"])
			assert.is_false(log.enabled("debug"))
			-- Armed with the switch On (V46): the address module's compare, the ladder's first search and the refresh
			-- of the rows at it are the only timers, and nothing has been sent.
			local armed = {}
			for _, timer in ipairs(c4.active_timers()) do
				-- the two later hides of the old rows (§12 H5) aside
				if timer.delay ~= 400 and timer.delay ~= 1500 then armed[#armed + 1] = timer.delay end
			end
			table.sort(armed)
			assert.equal(3, #armed, "the ladder, the rows' refresh at it, the compare")
			assert.truthy(armed[1] >= config.DISCOVER_LADDER_MS[1], "the first search is not before the ladder's first step")
			assert.equal(config.SYNC_MS, armed[3])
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

		it("searches by one broadcast at the ladder's first step, and touches nothing else (EC L1, V46)", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			env.OnDriverInit("DIT_ADDING")
			env.OnDriverLateInit("DIT_ADDING")
			c4.advance(config.DISCOVER_LADDER_MS[1] + 8 * 2000 * 1.2)
			local sent = c4.calls_to("SendBroadcast")
			assert.equal(1, #sent, "one search")
			assert.same({ "%2SRCH\r", 4352 }, { sent[1][1], sent[1][2] })
			for _, name in ipairs({ "CreateTCPClient", "SendWOL", "SendToProxy", "NetConnect", "SetBindingAddress" }) do
				assert.same({}, c4.calls_to(name), name)
			end
		end)

		it("stands off with Follow Address Off: no ladder, no search", function()
			local env, c4 = fake.load_driver(DRIVER, quiet_props())
			env.OnDriverInit("DIT_ADDING")
			env.OnDriverLateInit("DIT_ADDING")
			assert.equal("No address: Connections ▸ Network", env.Properties["Status"])
			assert.same({}, delays(c4))
			c4.advance(config.DISCOVER_REPEAT_MS)
			assert.same({}, c4.calls_to("SendBroadcast"))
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
			local env, c4 = fake.load_driver(DRIVER, quiet_props())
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
			local env, c4 = fake.load_driver(DRIVER, quiet_props())
			c4.config_info.version = ""
			env.OnDriverLateInit("DIT_ADDING")
			c4.fire_timers()
			c4.fire_timers()
			assert.same({}, delays(c4))
			assert.equal("", env.Properties["Driver Version"])
			local looks = 0
			for _, args in ipairs(c4.calls_to("GetDriverConfigInfo")) do
				if args[1] == "version" then looks = looks + 1 end
			end
			-- the fourth is awol.renamed's first record (§12 H5), which names the build
			assert.equal(4, looks, "three looks at the version and the record's (the proxy guard reads \"proxies\" once"
				.. " besides)")
		end)

		it("shows the build's own stamp when Director answers the lookup with nothing", function()
			with_module("common.build_version", function() return "196" end, function()
				local env, c4 = fake.load_driver(DRIVER, quiet_props())
				c4.config_info.version = ""
				env.OnDriverLateInit("DIT_ADDING")
				assert.equal("196", env.Properties["Driver Version"])
				assert.same({}, delays(c4))
			end)
		end)

		it("keeps one look pending when late init runs again, and stops it on destroy", function()
			local env, c4 = fake.load_driver(DRIVER, quiet_props())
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
			assert.equal("1: needs OS 3.3.0+", env.Properties["Driver Version"])
			assert.equal("Needs OS 3.3.0 or later", env.Properties["Status"])
			c4.director_version = table.concat({ 4, 0, 0, 1 }, ".") -- an OS version, not an address
			env.OnDriverLateInit("DIT_UPDATING")
			assert.equal("1", env.Properties["Driver Version"])
		end)

		it("ignores commands and messages no handler knows, and never logs the PJLink password", function()
			local env, c4 = fake.load_driver(DRIVER, quiet_props({ ["Debug Mode"] = "On" }))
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
			-- the callback only tells the address module, which compares the page with its record after
			-- EDIT_SETTLE_MS and runs v1's handler for an edit that is the dealer's (address-follow section 5.2)
			assert.same({}, c4.calls_to("CreateTCPClient"), "nothing is read before the edit has settled")
			c4.advance(config.EDIT_SETTLE_MS + 10)
			assert.equal("10.0.2.160 (not followed)", env.Properties["Projector Address"])
			assert.equal("Reading 10.0.2.160…", env.Properties["Status"])
			c4.advance(10)
			assert.truthy(#c4.calls_to("CreateTCPClient") >= 1, "a read at the new address")
			fake.identify_network(env, 6001, nil)
			c4.advance(config.EDIT_SETTLE_MS + 10)
			assert.equal("none (stopped)", env.Properties["Projector Address"], "a cleared address stops the device (AF4)")
			assert.equal("No address: Connections ▸ Network", env.Properties["Status"])
			assert.equal("offline", c4.binding_status[6001])
			assert.same({}, c4.calls_to("SendWOL"))
			assert.same({}, c4.calls_to("SetBindingAddress"), "the driver never writes the page's address by itself")
		end)

		-- The queue's ctx as the driver gave it, taken from the queue.new call: on_result is the driver's own callback
		-- for every exchange's result, which a spec can then call with a result it makes up.
		local function with_queue_ctx(fn)
			local real = require("projector.queue")
			local captured = {}
			local wrapped = setmetatable({ new = function(ctx)
				captured.ctx = ctx
				return real.new(ctx)
			end }, { __index = real })
			return with_module("projector.queue", function() return wrapped end, function() return fn(captured) end)
		end

		local function input_result(host, code)
			return { server = "pjlink", op = "input_read", outcome = "replied", host = host, written = false,
				reply = { class = "1", cmd = "INPT", value = code } }
		end

		it("a result read at another address is no evidence: no Current Input, no binding online (AF21, AF26)", function()
			with_queue_ctx(function(captured)
				local env, c4 = fake.load_driver(DRIVER, quiet_props())
				c4.network[6001] = { address = "10.0.2.160", ports = {} }
				env.OnDriverInit("DIT_ADDING")
				env.OnDriverLateInit("DIT_ADDING")
				local texts = require("projector.texts")
				local none = texts.input(nil)
				assert.equal(none, env.Properties["Current Input"])
				local statuses = #c4.calls_to("SetBindingStatus")
				-- the late answer of an address a dealer has left, and a result that names a host while another is bound
				captured.ctx.on_result(nil, input_result("10.0.2.99", "32"))
				assert.equal(none, env.Properties["Current Input"], "an input read somewhere else is not the projector's")
				assert.equal(statuses, #c4.calls_to("SetBindingStatus"), "and the binding is not set online by it")
				-- the bound address's own result is evidence, and a result with no host is the bound one's
				captured.ctx.on_result(nil, input_result("10.0.2.160", "32"))
				assert.truthy(env.Properties["Current Input"]:find("HDMI 2", 1, true), env.Properties["Current Input"])
				assert.is_true(#c4.calls_to("SetBindingStatus") > statuses, "the binding goes online at the answer")
				captured.ctx.on_result(nil, input_result(nil, "33"))
				assert.truthy(env.Properties["Current Input"]:find("HDMI 3", 1, true), env.Properties["Current Input"])
			end)
		end)

		-- S4's count of input changes a read saw with no %2INPT= datagram before them: only on a device that can hear
		-- UDP 4352, which is what `receiving` says (by its own socket or through the hub), not `bound` alone.
		local function missed_world(status)
			local real = require("projector.listener")
			local wrapped = setmetatable({ new = function(ctx)
				local listener = real.new(ctx)
				local real_status = listener.status
				listener.status = function(self)
					local st = real_status(self)
					for k, v in pairs(status) do st[k] = v end
					return st
				end
				return listener
			end }, { __index = real })
			return with_module("projector.listener", function() return wrapped end, function()
				-- the projector sends no datagram at all (no notify address), so every change of the input is "outside"
				local pj = fake_projector.new({ start = "on", host = "10.0.2.160", controller = "10.0.2.10" })
				local env, c4 = fake.load_driver(DRIVER, quiet_props({ ["MAC Override"] = "00:00:5e:00:53:01" }))
				c4.network[6001] = { address = "10.0.2.160", ports = {} }
				pj:attach(fake, c4)
				env.OnDriverInit("DIT_ADDING")
				env.OnDriverLateInit("DIT_ADDING")
				c4.advance(40000)
				for _, key in ipairs({ "pick_hdmi2", "pick_hdmi3" }) do
					pj:key(key)
					c4.advance(config.POLL_ON_MS + 5000)
				end
				return env
			end)
		end

		it("counts missed input datagrams on a device that hears through the hub, as on one with its own socket (S4)",
			function()
				-- the item: beta 3's "Instant updates off: set its PJLink remote IP to …" or beta 4's short "Set PJLink
				-- remote IP to …" (§12 H4), in the row or the ATTENTION variable, which is not cut
				local function notice(env)
					local var = env.C4.variables.ATTENTION and tostring(env.C4.variables.ATTENTION.value) or ""
					for _, text in ipairs({ tostring(env.Properties["Attention"]), var }) do
						if text:find("Instant updates", 1, true) or text:find("remote IP", 1, true) then return true end
					end
					return false
				end
				assert.is_true(notice(missed_world({ bound = true, receiving = true })))
				local env = missed_world({ bound = false, receiving = true })
				assert.is_true(notice(env), env.Properties["Attention"])
				env = missed_world({ bound = false, receiving = false })
				assert.is_false(notice(env), "a device that hears nothing says nothing of it")
			end)

		it("routes the proxy, actions, commands, TestCondition and OnServerDataIn to the modules", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			local last = watch_records()
			c4.persist["awol.seen"] = { power = "on" }
			env.OnDriverInit("DIT_STARTUP")
			env.OnDriverLateInit("DIT_STARTUP")
			assert.is_true(env.TestCondition("IS_ON", { VALUE = "True" }))
			assert.is_true(env.TestCondition("POWER_STATE", { LOGIC = "EQUAL", VALUE = "On" }))
			assert.is_false(env.TestCondition("NO_SUCH", {}))
			env.ReceivedFromProxy(5001, "PULSE_VOL_UP", {})
			c4.advance(10)
			assert.truthy(env.Properties["Last Action"]:find("volume: receiver's", 1, true), env.Properties["Last Action"])
			assert.equal("volume", (last() or {}).reason)
			env.ExecuteCommand("Send Key", { Key = "Nope" })
			assert.truthy(env.Properties["Last Action"]:find("Key Nope: not a projector key$"), env.Properties["Last Action"])
			assert.same({ "key", "refused", "unknown_key" }, { last().cmd, last().result, last().reason })
			env.ExecuteCommand("LUA_ACTION", { ACTION = "TestConnection" })
			assert.truthy(env.Properties["Last Action"]:find("Test: no address$"), env.Properties["Last Action"])
			assert.equal("Test Connection", last().what)
			assert.has_no.errors(function() env.OnServerDataIn(101, "%2INPT=31\r", "10.0.2.160", 40321) end)
		end)

		it("turns Debug Mode off after DEBUG_HOURS, keeping the deadline across a restart (V28, EC T7)", function()
			local env, c4 = fake.load_driver(DRIVER, quiet_props())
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
			assert.truthy(env.Properties["Last Action"]:find("Debug Mode off after 8 h$"), env.Properties["Last Action"])
			-- a deadline already past at late init turns it off at once
			c4.persist["awol.debug_until"] = os.time() - 1
			env.Properties["Debug Mode"] = "On"
			env.OnDriverLateInit("DIT_STARTUP")
			assert.is_false(log.enabled("debug"))
			assert.equal("Off", env.Properties["Debug Mode"])
		end)

		-- A driver on a projector in standby at the house's address, its MAC typed (the override), one Control4 command
		-- at a time; the fake clock is c4's. Returns env, c4, pj, and the times the proxy was sent each command at.
		local function standby_world(props)
			local pj = fake_projector.new({ set = { ["settings.notify_ip"] = "10.0.2.10" }, start = "standby",
				host = "10.0.2.160", controller = "10.0.2.10" })
			local all = quiet_props({ ["MAC Override"] = "00:00:5e:00:53:01" })
			for k, v in pairs(props or {}) do all[k] = v end
			local env, c4 = fake.load_driver(DRIVER, all)
			local last = watch_records()
			c4.network[6001] = { address = "10.0.2.160", ports = {} }
			pj:attach(fake, c4)
			local sent = {}
			local send = c4.SendToProxy
			function c4.SendToProxy(me, binding, command, params, kind)
				sent[#sent + 1] = { command = command, t = c4.now_ms }
				return send(me, binding, command, params, kind)
			end
			env.OnDriverInit("DIT_ADDING")
			env.OnDriverLateInit("DIT_ADDING")
			c4.advance(1000)
			return env, c4, pj, sent, last
		end

		it("reads Power On Delay (s) when an On arrives: the proxy ON waits, the rows say so (V38, PTA1)", function()
			local env, c4, _, sent, last = standby_world({ ["Power On Delay (s)"] = "20" })
			assert.equal(require("projector.texts").TIMING_NONE, env.Properties["Power-On Timing"])
			env.ReceivedFromProxy(5001, "ON", {})
			c4.advance(120000)
			local told
			for _, m in ipairs(sent) do
				if m.command == "ON" then told = m end
			end
			assert.truthy(told, "the proxy was told")
			local timing = env.Properties["Power-On Timing"]
			-- H4: "hh:mm C4 up 46s told 66s": told shown because the delay held it past ready
			local answers = tonumber(timing:match(" up (%d+)s"))
			local told_at = tonumber(timing:match(" told (%d+)s"))
			assert.truthy(answers and told_at, timing)
			assert.equal(20, told_at - answers, "the report waited the delay from the first contact: " .. timing)
			assert.truthy(env.Properties["Last Action"]:find("On: landed", 1, true), env.Properties["Last Action"])
			local rec = last("on")
			assert.same({ "landed", 20 }, { rec.result, (rec.detail or {}).report_s }, "Control4 told after the delay")
		end)

		it("reads Input Delay (s) when an On arrives: the input waits that long more (V39, PTA4)", function()
			local function input_set_at(delay)
				local env, c4, pj = standby_world({ ["Input Delay (s)"] = tostring(delay) })
				env.ReceivedFromProxy(5001, "SET_INPUT", { INPUT = 1001 })
				env.ReceivedFromProxy(5001, "ON", {})
				c4.advance(120000)
				for _, a in ipairs(pj:actions()) do
					if a.action == "source:hdmi2" then return a.t_ms end
				end
			end
			local at0, at10 = input_set_at(0), input_set_at(10)
			assert.truthy(at0 and at10, "HDMI 2 was selected in both runs")
			assert.equal(10000, at10 - at0)
		end)

		it("Follow Address Off stops the search and On starts it again, with no restart (AF13)", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			env.OnDriverInit("DIT_ADDING")
			env.OnDriverLateInit("DIT_ADDING")
			env.Properties["Follow Address"] = "Off"
			env.OnPropertyChanged("Follow Address")
			c4.advance(config.DISCOVER_REPEAT_MS)
			assert.same({}, c4.calls_to("SendBroadcast"), "switched Off before the first step: nothing is sent")
			assert.equal("No address: Connections ▸ Network", env.Properties["Status"])
			env.Properties["Follow Address"] = "On"
			env.OnPropertyChanged("Follow Address")
			assert.equal("No address: searching the network", env.Properties["Status"])
			c4.advance(config.DISCOVER_LADDER_MS[1] + 8 * 2000 * 1.2)
			assert.equal(1, #c4.calls_to("SendBroadcast"), "switched On: the ladder starts over")
		end)

		it("the dev window may arm the address module's flags, a release build has no such door (section 13.7)", function()
			local stub = stub_devloop()
			with_devloop(function() return stub end, function()
				local env, c4 = fake.load_driver(DRIVER, quiet_props())
				env.OnDriverLateInit("DIT_STARTUP")
				assert.equal("function", type(env.AwolDevAddressFlags))
				local lines = capture_log()
				env.AwolDevAddressFlags(true, true, true)
				assert.truthy(lines[1] and lines[1]:find("runtime flags adopt=true follow=true measured=true", 1, true),
					tostring(lines[1]))
				assert.same({}, c4.calls_to("SetBindingAddress"), "arming writes nothing by itself")
			end)
			with_build_kind("release", function()
				local env = fake.load_driver(DRIVER, quiet_props())
				env.OnDriverLateInit("DIT_STARTUP")
				assert.is_nil(env.AwolDevAddressFlags)
			end)
		end)

		it("with AUDIO_FRAME true volume and mute go to volume.lua and the routes of config.lua (V52, ARA1, ARA2)", function()
			local pj = fake_projector.new({ set = { ["settings.notify_ip"] = "10.0.2.10" }, start = "on",
				host = "10.0.2.160", controller = "10.0.2.10" })
			local env, c4 = fake.load_driver(DRIVER, quiet_props({ ["MAC Override"] = "00:00:5e:00:53:01" }))
			local last = watch_records()
			local frame = require("projector.config") -- the table the driver just loaded
			frame.AUDIO_FRAME = true
			c4.network[6001] = { address = "10.0.2.160", ports = {} }
			pj:attach(fake, c4)
			env.OnDriverInit("DIT_ADDING")
			env.OnDriverLateInit("DIT_ADDING")
			c4.advance(20000)
			assert.equal("On, HDMI 1", env.Properties["Status"])
			env.ReceivedFromProxy(5001, "PULSE_VOL_UP", { OUTPUT = 4000 })
			c4.advance(5000)
			env.ReceivedFromProxy(5001, "MUTE_ON", { OUTPUT = 4000 })
			c4.advance(10000)
			frame.AUDIO_FRAME = false
			assert.equal(1, pj:count({ action = "key:vol_up" }), "one step, over 4660, where vol_step is routed")
			assert.equal(1, pj:count({ action = "mute:on" }), "one discrete mute, over PJLink")
			assert.truthy(env.Properties["Last Action"]:find("Mute on: stored, sound not read$"), env.Properties["Last Action"])
			assert.equal("accepted", last("mute").result)
			local told
			for _, m in ipairs(c4.proxy_messages(5001)) do
				if m[1] == "MUTE_CHANGED" then told = m end
			end
			assert.truthy(told, "MUTE_CHANGED, after a discrete mute written and read back equal (ARA2)")
		end)

		it("armed by the dev window it adopts the one projector that answers: the page's address only (AFA1, V46)", function()
			local stub = stub_devloop()
			with_devloop(function() return stub end, function()
				local pj = fake_projector.new({ set = { ["settings.notify_ip"] = "10.0.2.10" }, start = "on",
					host = "10.0.2.160", controller = "10.0.2.10" })
				local env, c4 = fake.load_driver(DRIVER, {})
				pj:attach(fake, c4)
				fake.arp("10.0.2.160", "00:00:5e:00:53:01", { cached = true, ttl_ms = 3600000 })
				env.OnDriverInit("DIT_ADDING")
				env.OnDriverLateInit("DIT_ADDING")
				c4.advance(10000)
				assert.same({}, c4.calls_to("SetBindingAddress"), "off by default: it only searches and offers")
				env.AwolDevAddressFlags(true, true, true)
				c4.advance(40000)
				local writes = c4.calls_to("SetBindingAddress")
				assert.equal(1, #writes, "one write, never a NetConnect after it (AF-D1)")
				assert.same({ 6001, "10.0.2.160" }, { writes[1][1], writes[1][2] })
				assert.same({}, c4.calls_to("NetConnect"))
				assert.equal("10.0.2.160", env.Properties["Projector Address"])
				assert.equal("On, HDMI 1", env.Properties["Status"])
				assert.truthy(env.Properties["Last Action"]:find("Found at 10.0.2.160, …:53:01$"), env.Properties["Last Action"])
				assert.same({}, pj:actions(), "nothing was done to the projector: reads and the Network page only")
				assert.same({}, c4.calls_to("SendWOL"))
				assert.equal("None", env.Properties["Attention"])
			end)
		end)

		it("takes the seven AWOL_* messages at load, and ignores them while SHARE_UDP is false (V49)", function()
			local env, c4 = fake.load_driver(DRIVER, quiet_props())
			local commands = require("common.dispatch").commands
			for _, name in ipairs(require("projector.hub").COMMANDS) do
				assert.equal("function", type(commands[name]), name)
			end
			assert.has_no.errors(function() env.ExecuteCommand("AWOL_HUB_ASK", { from = "1204" }) end,
				"one that comes before late init is held for the hub")
			env.OnDriverInit("DIT_STARTUP")
			env.OnDriverLateInit("DIT_STARTUP")
			assert.has_no.errors(function()
				env.ExecuteCommand("AWOL_HUB_ASK", { from = "1204" })
				env.ExecuteCommand("AWOL_DGRAM", { from = "1204", cmd = "INPT", ip = "10.0.2.160", value = "31" })
			end)
			c4.advance(config.SUB_REFRESH_MS)
			assert.same({}, c4.calls_to("SendToDevice"), "dormant: the hub says nothing")
			env.OnDriverDestroyed("DIT_UPDATING")
			assert.same({}, c4.calls_to("SendToDevice"), "and no goodbye")
		end)

		it("closes every socket and the listener at destroy and stops every timer, sending nothing", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			env.OnDriverInit("DIT_ADDING")
			env.OnDriverLateInit("DIT_ADDING")
			fake.identify_network(env, 6001, "10.0.2.160")
			c4.advance(config.EDIT_SETTLE_MS + 10)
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
					local env, c4 = fake.load_driver(DRIVER, quiet_props({ ["Dev Server"] = DEV_SERVER }))
					assert.is_nil(require("common.dispatch").properties["Dev_Server"])
					env.OnDriverLateInit("DIT_STARTUP")
					env.Properties["Dev Server"] = ""
					env.OnPropertyChanged("Dev Server")
					assert.equal("1", env.Properties["Driver Version"])
					assert.same({}, c4.transfers, "no loop, no request")
					assert.same({}, delays(c4))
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
				local env, c4 = fake.load_driver(DRIVER, quiet_props({ ["Dev Server"] = DEV_SERVER }))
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
