-- projector/surface.lua: the variables in order and seeded from awol.seen,
-- rows and variables written only on change, events by id and only for real
-- changes (at start-up only when the persisted state differs), TestCondition,
-- and the network binding's indicator (docs/v1-design.md sections 3.5 to
-- 3.9, 4.15 and 6.5); the amendments of 2026-12-03: the Power-On Timing and Found Projectors rows, the
-- Status row's precomputed text, the address records with their own ring (V46, V61, V66; section 10.6),
-- and Surface:power unchanged for a held ON (power-timing section 10.3). Against tests/helpers/fake_c4.lua.

local fake = require("helpers.fake_c4")
local surface = require("projector.surface")

local HDMI1 = { video = 1000, alias = 3000, name = "HDMI 1", pj = "31", var = "HDMI 1" }
local HDMI2 = { video = 1001, alias = 3001, name = "HDMI 2", pj = "32", var = "HDMI 2" }
local BY_CODE = { ["31"] = HDMI1, ["32"] = HDMI2 }
local function by_code(code)
	return BY_CODE[code] or (code == "0" and "other") or nil
end

local quiet = { error = function() end, warn = function() end, info = function() end, debug = function() end }

local c4
local function new(seen)
	return surface.new({ c4 = c4, log = quiet, seen = seen, by_code = by_code })
end

local function count(name)
	return #c4.calls_to(name)
end

local function events()
	return c4.events_fired
end

local function fresh_events()
	c4.events_fired = {}
end

describe("projector.surface", function()
	before_each(function()
		c4 = fake.install_c4()
	end)

	describe("add_variables (OnDriverInit)", function()
		it("adds the five variables of section 3.8 in order, read-only, seeded from awol.seen", function()
			surface.add_variables(c4, { power = "on", input = "31", blank = "11", at = 1 }, by_code)
			assert.same({ "POWER_STATE", "IS_ON", "CURRENT_INPUT", "PICTURE_BLANKED", "ATTENTION" }, c4.variable_names)
			local v = c4.variables
			assert.same({ "On", "1", "HDMI 1", "1", "" }, { v.POWER_STATE.value, v.IS_ON.value, v.CURRENT_INPUT.value,
				v.PICTURE_BLANKED.value, v.ATTENTION.value })
			assert.same({ "STRING", "BOOL", "STRING", "BOOL", "STRING" }, { v.POWER_STATE.type, v.IS_ON.type,
				v.CURRENT_INPUT.type, v.PICTURE_BLANKED.type, v.ATTENTION.type })
			for _, name in ipairs(c4.variable_names) do
				assert.is_true(v[name].read_only, name)
				assert.is_false(v[name].hidden, name)
			end
			-- the ids in creation order, as programming refers to them (API 36_variable/_1-AddVariable.md)
			assert.is_true(v.POWER_STATE.id < v.IS_ON.id and v.IS_ON.id < v.CURRENT_INPUT.id
				and v.CURRENT_INPUT.id < v.PICTURE_BLANKED.id and v.PICTURE_BLANKED.id < v.ATTENTION.id)
		end)

		it("seeds Unknown and 0 with nothing persisted, and the other seen states in their words", function()
			assert.same({ POWER_STATE = "Unknown", IS_ON = "0", CURRENT_INPUT = "Unknown", PICTURE_BLANKED = "0",
				ATTENTION = "" }, surface.seed(nil, by_code))
			assert.same({ POWER_STATE = "Off", IS_ON = "0", CURRENT_INPUT = "Other", PICTURE_BLANKED = "0",
				ATTENTION = "" }, surface.seed({ power = "off", input = "0", blank = "10" }, by_code))
			assert.equal("Not Answering", surface.seed({ power = "unreachable" }).POWER_STATE)
			-- without the input table the input is not guessed
			assert.equal("Unknown", surface.seed({ power = "on", input = "31" }).CURRENT_INPUT)
		end)

		it("reports a variable it could not add", function()
			c4.variables.IS_ON = { id = 1, value = "0" }
			local results = surface.add_variables(c4, nil, by_code)
			assert.is_true(results[1].ok)
			assert.is_false(results[2].ok)
		end)
	end)

	describe("rows, variables, events and the binding", function()
		local sf
		before_each(function()
			surface.add_variables(c4, { power = "off" }, by_code)
			sf = new({ power = "off" })
		end)

		it("writes a row only when its text changes", function()
			assert.is_true(sf:row("Status", "Off since 21:14"))
			assert.is_false(sf:row("Status", "Off since 21:14"))
			assert.is_true(sf:row("Status", "On, HDMI 1"))
			assert.equal(2, count("UpdateProperty"))
			assert.equal("On, HDMI 1", Properties["Status"])
		end)

		it("sets a variable only when its value changes; the seeded value is not set again", function()
			assert.is_false(sf:var("POWER_STATE", "Off"))
			assert.is_true(sf:var("POWER_STATE", "On"))
			assert.is_true(sf:var("IS_ON", true))
			assert.is_false(sf:var("IS_ON", "1"))
			assert.equal(2, count("SetVariable"))
			assert.equal("1", c4.variables.IS_ON.value)
		end)

		it("fires events by id, only the ten of section 3.7", function()
			assert.is_true(sf:event(1))
			assert.is_true(sf:event("10"))
			assert.is_false(sf:event(0))
			assert.is_false(sf:event(11))
			assert.same({ 1, 10 }, events())
		end)

		it("sets the network binding's status on change only (API 32/_17)", function()
			assert.is_true(sf:binding_status(true))
			assert.is_false(sf:binding_status(true))
			assert.is_true(sf:binding_status(false))
			assert.same({ { 6001, "online" }, { 6001, "offline" } }, c4.calls_to("SetBindingStatus"))
		end)

		it("a failing C4 call is logged, never raised", function()
			c4.UpdateProperty = function() error("boom") end
			assert.is_false(sf:row("Status", "x"))
			assert.is_true(sf:row("Last Action", "y") == false)
		end)

		it("writes nothing after stop", function()
			sf:stop()
			assert.is_false(sf:row("Status", "x"))
			assert.is_false(sf:var("IS_ON", "1"))
			assert.is_false(sf:event(1))
			sf:power("ON", "OFF", { outside = true })
			sf:outcome({ cmd = "on", result = "failed", reason = "no_answer" })
			assert.equal(0, count("UpdateProperty") + count("SetVariable") + count("FireEventByID"))
		end)
	end)

	describe("TestCondition (section 3.9)", function()
		local sf
		before_each(function()
			surface.add_variables(c4, nil, by_code)
			sf = new(nil)
		end)

		it("IS_ON and PICTURE_BLANKED by their true and false texts", function()
			sf:power("BOOTING", "OFF", {})
			assert.is_true(sf:test_condition("IS_ON", { VALUE = "True" }))
			assert.is_false(sf:test_condition("IS_ON", { VALUE = "False" }))
			assert.is_true(sf:test_condition("IS_ON", {}))
			assert.is_false(sf:test_condition("IS_ON", { VALUE = "True", LOGIC = "NOT_EQUAL" }))
			sf:power("OFF", "BOOTING", {})
			assert.is_false(sf:test_condition("IS_ON", { VALUE = "True" }))
			assert.is_true(sf:test_condition("IS_ON", { VALUE = "False" }))
			assert.is_false(sf:test_condition("PICTURE_BLANKED", { VALUE = "True" }))
			sf:picture({ blanked = true, how = "set", at = os.time() })
			assert.is_true(sf:test_condition("PICTURE_BLANKED", { VALUE = "True" }))
			assert.is_true(sf:test_condition("PICTURE_BLANKED", { VALUE = "1" }))
			assert.is_false(sf:test_condition("PICTURE_BLANKED", { VALUE = "maybe" }))
		end)

		it("POWER_STATE answers every item, EQUAL and NOT_EQUAL", function()
			local states = { Off = "OFF", Waking = "WAKING", Starting = "BOOTING", On = "ON", ["Turning Off"] = "SHUTTING_DOWN",
				["Not Answering"] = "UNREACHABLE", Unknown = "UNKNOWN" }
			for _, item in ipairs(surface.CONDITIONALS.POWER_STATE.items) do
				sf:power(states[item], nil, {})
				for _, other in ipairs(surface.CONDITIONALS.POWER_STATE.items) do
					assert.equal(item == other, sf:test_condition("POWER_STATE", { VALUE = other, LOGIC = "EQUAL" }), item .. other)
					assert.equal(item ~= other, sf:test_condition("POWER_STATE", { VALUE = other, LOGIC = "NOT_EQUAL" }))
				end
			end
		end)

		it("CURRENT_INPUT answers its items, the Android screen as \"Android home or app\"", function()
			sf:input(HDMI2, os.time())
			assert.is_true(sf:test_condition("CURRENT_INPUT", { VALUE = "HDMI 2", LOGIC = "EQUAL" }))
			assert.is_false(sf:test_condition("CURRENT_INPUT", { VALUE = "HDMI 1", LOGIC = "EQUAL" }))
			sf:input("android", os.time())
			assert.is_true(sf:test_condition("CURRENT_INPUT", { VALUE = "Android home or app", LOGIC = "EQUAL" }))
			sf:input("other", os.time())
			for _, item in ipairs(surface.CONDITIONALS.CURRENT_INPUT.items) do
				assert.is_false(sf:test_condition("CURRENT_INPUT", { VALUE = item, LOGIC = "EQUAL" }), item)
				assert.is_true(sf:test_condition("CURRENT_INPUT", { VALUE = item, LOGIC = "NOT_EQUAL" }), item)
			end
		end)

		it("answers false for a name or a logic it does not know", function()
			assert.is_false(sf:test_condition("NO_SUCH", {}))
			assert.is_false(sf:test_condition("POWER_STATE", { VALUE = "Unknown", LOGIC = "LESS_THAN" }))
			assert.is_true(sf:test_condition("POWER_STATE", { VALUE = "Unknown" }))
		end)
	end)

	describe("power: the Power State row, the variables and events 1 to 4", function()
		it("fires nothing for the first state when nothing was persisted, then each real change once", function()
			surface.add_variables(c4, nil, by_code)
			local sf = new(nil)
			sf:power("ON", "UNKNOWN", { outside = true })
			assert.same({}, events())
			assert.equal("On", Properties["Power State"])
			assert.equal("1", c4.variables.IS_ON.value)
			sf:power("SHUTTING_DOWN", "ON", {})
			assert.equal("0", c4.variables.IS_ON.value)
			assert.equal("Turning Off", c4.variables.POWER_STATE.value)
			sf:power("OFF", "SHUTTING_DOWN", { outside = false })
			assert.same({ 2 }, events())
			fresh_events()
			sf:power("WAKING", "OFF", {})
			sf:power("BOOTING", "WAKING", {})
			assert.same({}, events(), "nothing at the first answer: Powered On waits for ready")
			assert.equal("1", c4.variables.IS_ON.value)
			sf:power("ON", "BOOTING", { outside = false })
			assert.same({ 1 }, events())
		end)

		it("fires the outside twins with Powered On and Powered Off", function()
			surface.add_variables(c4, { power = "off" }, by_code)
			local sf = new({ power = "off" })
			sf:power("BOOTING", "OFF", { outside = true })
			sf:power("ON", "BOOTING", { outside = true })
			assert.same({ 1, 3 }, events())
			fresh_events()
			sf:power("OFF", "ON", { outside = true })
			assert.same({ 2, 4 }, events())
		end)

		it("at start-up fires only when the state differs from awol.seen (EC L12, L14)", function()
			local sf = new({ power = "on" })
			sf:power("ON", "UNKNOWN", { outside = true })
			assert.same({}, events(), "a Director restart in the middle of a film")
			sf = new({ power = "off" })
			sf:power("OFF", "UNKNOWN", { outside = true })
			assert.same({}, events())
			sf = new({ power = "off" })
			sf:power("BOOTING", "UNKNOWN", { outside = true })
			sf:power("ON", "BOOTING", { outside = true })
			assert.same({ 1, 3 }, events(), "found on after being off: one Turned On Outside Control4")
			fresh_events()
			sf = new({ power = "on" })
			sf:power("OFF", "UNKNOWN", { outside = true })
			assert.same({ 2, 4 }, events())
		end)

		it("a projector turned off again before it was ready fires nothing", function()
			local sf = new({ power = "off" })
			sf:power("BOOTING", "OFF", { outside = true })
			sf:power("OFF", "BOOTING", { outside = true })
			assert.same({}, events())
		end)

		it("Not Answering is neither on nor confirmed off", function()
			local sf = new({ power = "on" })
			sf:power("UNREACHABLE", "UNKNOWN", {})
			assert.same({}, events())
			sf:power("ON", "UNREACHABLE", {})
			assert.same({}, events(), "it was on, it is on")
			sf = new({ power = "unreachable" })
			sf:power("ON", "UNREACHABLE", { outside = true })
			assert.same({ 1, 3 }, events())
		end)
	end)

	describe("input: the Current Input row, CURRENT_INPUT and Input Changed", function()
		it("fires only for another input than the last one shown, not for the seeded one", function()
			surface.add_variables(c4, { power = "on", input = "31" }, by_code)
			local sf = new({ power = "on", input = "31" })
			local since = os.time({ year = 2026, month = 12, day = 3, hour = 21, min = 5 })
			sf:input(HDMI1, since)
			assert.same({}, events())
			assert.equal("HDMI 1 (since 21:05)", Properties["Current Input"])
			assert.equal(0, count("SetVariable"))
			sf:input(HDMI2, since)
			assert.same({ 7 }, events())
			assert.equal("HDMI 2", c4.variables.CURRENT_INPUT.value)
			sf:input("android", since)
			assert.same({ 7, 7 }, events())
			assert.equal("Android home or app", c4.variables.CURRENT_INPUT.value)
			sf:input(nil)
			assert.equal("Unknown", Properties["Current Input"])
			assert.equal("Unknown", c4.variables.CURRENT_INPUT.value)
			sf:input("android", since)
			assert.same({ 7, 7 }, events(), "Unknown in between is not a change of input")
		end)

		it("fires nothing for the first input read with nothing persisted", function()
			surface.add_variables(c4, nil, by_code)
			local sf = new(nil)
			sf:input(HDMI1, os.time())
			assert.same({}, events())
		end)
	end)

	it("picture: the Picture row and PICTURE_BLANKED", function()
		surface.add_variables(c4, nil, by_code)
		local sf = new(nil)
		local t = os.time({ year = 2026, month = 12, day = 3, hour = 21, min = 2 })
		sf:picture({ blanked = true, how = "set", at = t })
		assert.equal("Blanked by C4 at 21:02", Properties["Picture"])
		assert.equal("1", c4.variables.PICTURE_BLANKED.value)
		sf:picture({ blanked = false, how = "set", at = t })
		assert.equal("Shown (set 21:02)", Properties["Picture"])
		assert.equal("0", c4.variables.PICTURE_BLANKED.value)
		assert.same({}, events())
	end)

	it("attention: the row, ATTENTION, Needs Attention per added item, Attention Cleared at None", function()
		surface.add_variables(c4, nil, by_code)
		local sf = new(nil)
		sf:attention({})
		assert.equal("None", Properties["Attention"])
		assert.same({}, events())
		sf:attention({ { key = "no_mac" } })
		assert.same({ 9 }, events())
		assert.equal(Properties["Attention"], c4.variables.ATTENTION.value)
		sf:attention({ { key = "no_mac" } })
		assert.same({ 9 }, events(), "the same items: nothing")
		sf:attention({ "no_mac", { key = "udp_taken" } })
		assert.same({ 9, 9 }, events())
		sf:attention({ "udp_taken" })
		assert.same({ 9, 9 }, events(), "one left: not cleared")
		sf:attention({})
		assert.same({ 9, 9, 10 }, events())
		assert.equal("None", Properties["Attention"])
		assert.equal("", c4.variables.ATTENTION.value)
	end)

	describe("outcome: Last Action and events 5, 6 and 8", function()
		local sf
		local t = os.time({ year = 2026, month = 12, day = 3, hour = 21, min = 2 })
		before_each(function()
			surface.add_variables(c4, nil, by_code)
			sf = new(nil)
		end)

		local cases = {
			{ { cmd = "on", result = "landed", ms = 41000, detail = { input = "HDMI 1" } }, {} },
			{ { cmd = "on", result = "failed", reason = "no_answer", ms = 180000 }, { 5 } },
			{ { cmd = "on", result = "failed", reason = "input_not_confirmed", detail = { input = "HDMI 1", tries = 3 } },
				{ 5 } },
			{ { cmd = "on", result = "refused", reason = "no_mac" }, { 5 } },
			{ { cmd = "on", result = "refused", reason = "identity_held" }, { 5 } },
			{ { cmd = "on", result = "refused", reason = "startup_guard" }, {} },
			{ { cmd = "on", result = "superseded", reason = "superseded_by_off" }, {} },
			{ { cmd = "off", result = "landed", ms = 7000 }, {} },
			{ { cmd = "off", result = "failed", reason = "still_answering", ms = 60000 }, { 6 } },
			{ { cmd = "off", result = "refused", reason = "no_route" }, { 6 } },
			{ { cmd = "input", what = "HDMI 1", result = "failed", reason = "input_not_confirmed", from = "proxy" }, { 8 } },
			{ { cmd = "input", what = "HDMI 1", result = "failed", reason = "no_reply", from = "power" }, {} },
			{ { cmd = "input", what = "HDMI 1", result = "accepted", reason = "pjlink_held", from = "proxy" }, {} },
			{ { cmd = "input", what = "1005", result = "refused", reason = "no_input", detail = { id = 1005 },
				from = "proxy" }, {} },
			{ { cmd = "blank", what = "On", result = "failed", reason = "stored_other", from = "programming" }, { 8 } },
			{ { cmd = "blank", what = "On", result = "refused", reason = "identity_held", from = "programming" }, { 8 } },
			{ { cmd = "key", what = "ok", result = "failed", reason = "no_reply", from = "programming" }, { 8 } },
			{ { cmd = "key", what = "up", result = "refused", reason = "key_in_flight", from = "proxy" }, {} },
			{ { cmd = "key", what = "up", result = "refused", reason = "projector_off", from = "proxy" }, {} },
			{ { cmd = "unsupported", what = "PULSE_VOL_UP", result = "refused", reason = "volume", from = "proxy" }, {} },
			{ { cmd = "action", what = "Test Connection", result = "failed", detail = {} }, {} },
		}
		for i, case in ipairs(cases) do
			local r = case[1]
			it(i .. ": " .. r.cmd .. " " .. r.result .. " " .. tostring(r.reason), function()
				r.at = t
				local text = sf:outcome(r)
				assert.equal(require("projector.texts").last_action(r), text)
				assert.equal(text, Properties["Last Action"])
				assert.same(case[2], events())
			end)
		end

		it("counts the outcomes and logs one line per record in the fixed form (section 4.15)", function()
			local lines = {}
			local logger = { error = function() end, debug = function() end,
				info = function(fmt, ...) lines[#lines + 1] = "info " .. string.format(fmt, ...) end,
				warn = function(fmt, ...) lines[#lines + 1] = "warn " .. string.format(fmt, ...) end }
			local s = surface.new({ c4 = c4, log = logger })
			s:outcome({ cmd = "on", result = "landed", ms = 1000, at = t })
			s:outcome({ cmd = "off", result = "failed", reason = "still_answering", ms = 60000, at = t })
			s:outcome({ cmd = "key", what = "up", result = "refused", reason = "key_in_flight", at = t })
			assert.same({ landed = 1, failed = 1, refused = 1 }, s:counts())
			local outcomes = {}
			for _, line in ipairs(lines) do
				if line:find("Outcome #", 1, true) then outcomes[#outcomes + 1] = line end
			end
			assert.same({
				"info Outcome #1 on landed -: 21:02 On: landed in 1 s",
				"warn Outcome #2 off failed still_answering: 21:02 Off: on after 60 s, not resent",
				"info Outcome #3 key refused key_in_flight: 21:02 Key Up: key still pending",
			}, outcomes)
		end)

		it("numbers every record, keeps the last HISTORY_MAX with their texts, and history() copies them", function()
			local s = surface.new({ c4 = c4, log = { error = function() end, debug = function() end,
				info = function() end, warn = function() end }, config = { HISTORY_MAX = 3 } })
			local first = { cmd = "key", what = "up", result = "accepted", at = t }
			s:outcome(first)
			assert.equal(1, first.seq, "the surface sets seq on the record it is given")
			-- the same text twice: Last Action is written once, the history keeps both
			s:outcome({ cmd = "key", what = "up", result = "accepted", at = t })
			assert.equal(1, #c4.calls_to("UpdateProperty"))
			for _ = 1, 3 do s:outcome({ cmd = "key", what = "down", result = "accepted", at = t }) end
			local h = s:history()
			assert.equal(3, #h)
			assert.same({ 3, 4, 5 }, { h[1].seq, h[2].seq, h[3].seq })
			assert.equal("21:02 Key Down: sent", h[3].text)
			h[3].seq = 99
			assert.equal(5, s:history()[3].seq, "copies")
		end)
	end)

	it("status: texts.status on the Status row", function()
		local sf = new(nil)
		sf:status({ address = nil })
		assert.equal("No address: Connections ▸ Network", Properties["Status"])
	end)

	describe("the rows of 2026-12-03", function()
		local sf
		before_each(function()
			surface.add_variables(c4, nil, by_code)
			sf = new(nil)
		end)

		it("sf:status writes texts.status of the table rows.lua builds, the address states included, on change", function()
			local text = "No address: searching the network"
			assert.is_true(sf:status({ address = nil, find = { kind = "looking" } }))
			assert.equal(text, Properties["Status"])
			assert.is_false(sf:status({ address = nil, find = { kind = "looking" } }))
			assert.is_true(sf:status({ address = "10.0.2.161", following = "10.0.2.161" }))
			assert.equal("Moving to 10.0.2.161, checking", Properties["Status"])
			local unreachable = { address = "10.0.2.160", power = "UNREACHABLE", since = os.time({ year = 2026,
				month = 12, day = 3, hour = 14, min = 2 }), changed_at = os.time({ year = 2026, month = 12, day = 3,
				hour = 21, min = 2 }) }
			assert.is_true(sf:status(unreachable))
			assert.equal("Not answering since 14:02; IP changed", Properties["Status"])
			-- beta 4: the address and the moment it changed left the row for the log line
			local full = require("projector.texts").status_log(unreachable)
			assert.truthy(full:find("address 10.0.2.160", 1, true), full)
			assert.truthy(full:find("address changed 21:02", 1, true), full)
			assert.is_true(sf:status({ address = "10.0.2.160", power = "OFF", since = os.time({ year = 2026, month = 12,
				day = 3, hour = 21, min = 14 }) }))
			assert.equal("Off since 21:14", Properties["Status"])
			assert.equal(4, count("UpdateProperty"))
		end)

		it("sf:timing writes the Power-On Timing row on change only, and nothing after stop", function()
			local none = "No power-on seen yet"
			local line = "21:02 from Wake-on-LAN: port answers 8 s · PJLink 9 s · ready 13 s"
			assert.is_true(sf:timing(none))
			assert.is_false(sf:timing(none))
			assert.equal(none, Properties["Power-On Timing"])
			assert.is_true(sf:timing(line))
			assert.is_true(sf:timing(line .. " · Control4 told 18 s"))
			assert.equal(3, count("UpdateProperty"))
			assert.same({}, events(), "a timing row fires no event")
			sf:stop()
			assert.is_false(sf:timing("x"))
			assert.equal(3, count("UpdateProperty"))
		end)

		it("sf:timing and sf:found leave their row as it is for nil, never blanking it (rows.found answers nil)", function()
			assert.is_true(sf:timing("21:02 from Wake-on-LAN: port answers 8 s"))
			assert.is_true(sf:found("10.0.2.160 00:00:5e:00:53:01 (this projector)"))
			local writes = count("UpdateProperty")
			assert.is_false(sf:timing(nil))
			assert.is_false(sf:found(nil))
			assert.equal("21:02 from Wake-on-LAN: port answers 8 s", Properties["Power-On Timing"])
			assert.equal("10.0.2.160 00:00:5e:00:53:01 (this projector)", Properties["Found Projectors"])
			assert.equal(writes, count("UpdateProperty"), "no write for nil")
			assert.is_true(sf:found(""), "an empty text is still a text: it is written")
			assert.equal("", Properties["Found Projectors"])
			-- nil must not have been remembered as the shown text either
			assert.is_true(sf:found("No answers in 5 s"))
		end)

		it("sf:found writes the Found Projectors row on change only", function()
			local text = "10.0.2.160 00:00:5e:00:53:01 (this projector) · 10.0.2.162 00:00:5e:00:53:02 (LTV-3500Pro, not used)"
			assert.is_true(sf:found(text))
			assert.is_false(sf:found(text))
			assert.equal(text, Properties["Found Projectors"])
			assert.is_true(sf:found("No answers in 5 s"))
			sf:stop()
			assert.is_false(sf:found("x"))
			assert.equal(2, count("UpdateProperty"))
		end)
	end)

	describe("address records: Last Action and a ring of their own (section 10.6)", function()
		local t = os.time({ year = 2026, month = 12, day = 3, hour = 21, min = 2 })
		local real = require("projector.texts")
		local WHATS = { "adopted", "followed", "undone", "edit", "forgotten" }
		local lines, logger
		local function new_surface(config)
			lines = {}
			logger = { error = function() end, debug = function() end,
				info = function(fmt, ...) lines[#lines + 1] = "info " .. string.format(fmt, ...) end,
				warn = function(fmt, ...) lines[#lines + 1] = "warn " .. string.format(fmt, ...) end }
			return surface.new({ c4 = c4, log = logger, config = config })
		end
		local function record(what, fields)
			local r = { cmd = "address", from = "driver", what = what, at = t, address = "10.0.2.161", was = "10.0.2.160",
				mac = "00:00:5e:00:53:01" }
			for k, v in pairs(fields or {}) do r[k] = v end
			return r
		end
		before_each(function()
			surface.add_variables(c4, nil, by_code)
		end)

		it("writes Last Action with texts.last_action's text, returns it, and logs one line in the fixed form", function()
			local s = new_surface()
			for i, what in ipairs(WHATS) do
				local r = record(what)
				local text = s:address_outcome(r)
				assert.equal(real.last_action(r), text, what)
				assert.equal(text, Properties["Last Action"], what)
				local line = lines[#lines]
				assert.equal(string.format("warn Address #%d %s: %s", i, what, text), line)
			end
			assert.equal(#WHATS, #lines, "one line per record")
		end)

		it("logs every address record at warn, the level the default threshold lets through (undone included)", function()
			-- common/log.lua drops info unless Debug Mode is on: an adoption, a follow, an undo or a dealer's edit
			-- is the only trace of what the driver did to the address by itself, and must not vanish with it
			local s = new_surface()
			for _, what in ipairs({ "adopted", "followed", "undone", "edit", "forgotten", "reapplied" }) do
				s:address_outcome(record(what))
			end
			assert.equal(6, #lines)
			for _, line in ipairs(lines) do
				assert.is_truthy(line:find("^warn Address #%d"), line)
			end
		end)

		it("reaches the real logger at its default threshold, with Debug Mode off", function()
			local common_log = require("common.log")
			local sink, written = common_log.sink, {}
			common_log.sink = function(line) written[#written + 1] = line end
			common_log.set_debug(false)
			local ok, err = pcall(function()
				local s = surface.new({ c4 = c4, log = common_log })
				s:address_outcome(record("followed"))
				s:address_outcome(record("undone"))
			end)
			common_log.sink = sink
			assert.is_true(ok, err)
			assert.equal(2, #written, "both lines pass the default threshold")
			assert.is_truthy(written[1]:find("^%[WARN%] .*Address #1 followed: "))
			assert.is_truthy(written[2]:find("^%[WARN%] .*Address #2 undone: "))
		end)

		it("fires no event and counts nothing, whatever the record says", function()
			local s = new_surface()
			for _, what in ipairs(WHATS) do
				s:address_outcome(record(what))
			end
			-- a record that looks like a failure of a command is still not one
			s:address_outcome(record("undone", { result = "failed", reason = "no_answer", event = 5 }))
			s:address_outcome(record("followed", { result = "refused", cmd = "address", event = 6 }))
			assert.same({}, events())
			assert.same({}, s:counts())
			assert.same({}, s:history())
			assert.equal(0, count("FireEventByID"))
		end)

		it("never enters the 50-record history and never takes a number of the outcome sequence", function()
			local s = new_surface({ HISTORY_MAX = 50, ADDRESS_HISTORY_MAX = 10 })
			local first = { cmd = "key", what = "up", result = "accepted", at = t }
			s:outcome(first)
			s:address_outcome(record("followed"))
			s:address_outcome(record("undone"))
			local second = { cmd = "key", what = "down", result = "accepted", at = t }
			s:outcome(second)
			assert.same({ 1, 2 }, { first.seq, second.seq }, "no gap, no number lent to an address record")
			assert.same({ accepted = 2 }, s:counts())
			local h = s:history()
			assert.equal(2, #h)
			assert.same({ "key", "key" }, { h[1].cmd, h[2].cmd })
			local a = s:address_history()
			assert.same({ 1, 2 }, { a[1].seq, a[2].seq }, "its own numbers")
			assert.same({ "followed", "undone" }, { a[1].what, a[2].what })
			assert.equal(Properties["Last Action"], real.last_action(second), "Last Action shows the latest of either kind")
		end)

		it("keeps the last ADDRESS_HISTORY_MAX records with their texts, as copies, oldest first", function()
			local s = new_surface({ HISTORY_MAX = 50, ADDRESS_HISTORY_MAX = 3 })
			for i = 1, 5 do
				s:address_outcome(record("followed", { address = "10.0.2." .. (160 + i), was = "10.0.2." .. (159 + i) }))
			end
			local a = s:address_history()
			assert.equal(3, #a)
			assert.same({ 3, 4, 5 }, { a[1].seq, a[2].seq, a[3].seq })
			assert.equal("10.0.2.163", a[1].address)
			assert.equal(real.last_action(record("followed", { address = "10.0.2.165", was = "10.0.2.164" })), a[3].text)
			a[3].seq = 99
			a[3].address = "changed by the caller"
			assert.equal(5, s:address_history()[3].seq, "copies")
			assert.equal("10.0.2.165", s:address_history()[3].address)
			assert.equal(10, new_surface().address_history_max, "ADDRESS_HISTORY_MAX of config.lua by default")
		end)

		it("uses the contract's ring size by default", function()
			local config = require("projector.config")
			local s = new_surface()
			for _ = 1, config.ADDRESS_HISTORY_MAX + 4 do s:address_outcome(record("edit")) end
			assert.equal(config.ADDRESS_HISTORY_MAX, #s:address_history())
		end)

		it("does not change the record it is given, and writes Last Action only when the text changes", function()
			local s = new_surface()
			local r = record("followed")
			local before = { cmd = r.cmd, what = r.what, at = r.at, address = r.address, was = r.was }
			s:address_outcome(r)
			assert.is_nil(r.seq)
			assert.is_nil(r.text)
			assert.same(before, { cmd = r.cmd, what = r.what, at = r.at, address = r.address, was = r.was })
			s:address_outcome(record("followed"))
			assert.equal(1, count("UpdateProperty"), "the same text twice: the row once, the ring both")
			assert.equal(2, #s:address_history())
		end)

		it("takes the words from the texts it was given and survives a record it cannot describe", function()
			local stub = setmetatable({ last_action = function(r) return "stub " .. tostring(r.what) end },
				{ __index = real })
			local s = surface.new({ c4 = c4, log = quiet, texts = stub })
			assert.equal("stub adopted", s:address_outcome(record("adopted")))
			assert.equal("stub adopted", Properties["Last Action"])
			assert.equal("stub adopted", s:address_history()[1].text)
			assert.is_nil(s:address_outcome(nil))
			assert.is_nil(s:address_outcome("followed"))
			assert.has_no.errors(function() new_surface():address_outcome({}) end)
			assert.equal(1, #s:address_history())
		end)

		it("a failing UpdateProperty is logged and the ring still has the record", function()
			local s = new_surface()
			c4.UpdateProperty = function() error("boom") end
			assert.has_no.errors(function() s:address_outcome(record("followed")) end)
			assert.equal(1, #s:address_history())
		end)

		it("writes nothing after stop", function()
			local s = new_surface()
			s:stop()
			assert.is_nil(s:address_outcome(record("followed")))
			assert.same({}, s:address_history())
			assert.equal(0, count("UpdateProperty"))
			assert.same({}, lines)
		end)
	end)

	describe("Surface:power is unchanged for a held ON (power-timing section 10.3)", function()
		-- power.lua holds the proxy's ON back for the Power On Delay: the observed state goes on, Powered On and
		-- the variables follow it at once, and the release later calls on_state(ON, ON, { reason = "report_released",
		-- proxy = "ON", events = {} }), which writes nothing new and fires nothing.
		it("fires Powered On with the observed ON, and the release re-writes nothing and fires nothing", function()
			surface.add_variables(c4, { power = "off" }, by_code)
			local sf = new({ power = "off" })
			sf:power("WAKING", "OFF", { events = {} })
			sf:power("BOOTING", "WAKING", { events = {} })
			sf:power("ON", "BOOTING", { events = { 1 }, held = true })
			assert.same({ 1 }, events())
			assert.equal("On", Properties["Power State"])
			assert.equal("1", c4.variables.IS_ON.value)
			local writes = count("UpdateProperty") + count("SetVariable")
			sf:power("ON", "ON", { reason = "report_released", proxy = "ON", events = {} })
			assert.same({ 1 }, events(), "no event at the release")
			assert.equal(writes, count("UpdateProperty") + count("SetVariable"), "the observed word and IS_ON are unchanged")
			-- the same release without the events list (power's own table always has one) does not fire either
			sf:power("ON", "ON", { reason = "report_released", proxy = "ON" })
			assert.same({ 1 }, events())
			assert.equal(writes, count("UpdateProperty") + count("SetVariable"))
		end)

		it("a hold cancelled by an Off fires nothing and leaves the state words as the observed state says", function()
			surface.add_variables(c4, { power = "off" }, by_code)
			local sf = new({ power = "off" })
			sf:power("BOOTING", "OFF", { events = {} })
			assert.equal("Starting", Properties["Power State"])
			assert.equal("1", c4.variables.IS_ON.value, "IS_ON is 1 in Starting, held or not")
			sf:power("BOOTING", "BOOTING", { reason = "report_cancelled", events = {} })
			assert.same({}, events())
			sf:power("OFF", "BOOTING", { events = {} })
			assert.same({}, events(), "a boot turned off again before it was ready fires nothing")
			assert.equal("0", c4.variables.IS_ON.value)
		end)

		it("an ON released after the observed ON still ends the next off with Powered Off, once", function()
			surface.add_variables(c4, { power = "off" }, by_code)
			local sf = new({ power = "off" })
			sf:power("ON", "BOOTING", { events = { 1 } })
			sf:power("ON", "ON", { reason = "report_released", proxy = "ON", events = {} })
			sf:power("OFF", "ON", { events = { 2 } })
			assert.same({ 1, 2 }, events())
			assert.equal("Off", Properties["Power State"])
		end)
	end)
end)
