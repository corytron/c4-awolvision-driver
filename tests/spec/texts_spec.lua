-- projector/texts.lua: every Composer text of docs/v1-design.md section 10,
-- compared exactly, with the coordinator's decisions of 2026-12-02 (the
-- Android source "Android home or app", an input not read "Unknown", "no
-- command is sent" while the identity is held). Placeholders only: 10.0.2.160,
-- 10.0.2.10, 00:00:5e:00:53:0x.

local texts = require("projector.texts")

-- An epoch whose local hh:mm is h:m, so the texts read the same in any time zone.
local function at(h, m, day)
	return os.time({ year = 2026, month = 12, day = day or 3, hour = h, min = m, sec = 0 })
end

local MAC1, MAC2 = "00:00:5e:00:53:01", "00:00:5e:00:53:02"
local HDMI1 = { video = 1000, audio = 3000, name = "HDMI 1", pj = "31", var = "HDMI 1" }

-- Every reason key the modules emit, found at run time (the coordinator's
-- rule of 2026-12-02), so a key added later without a phrase fails here:
-- the closed lists of projector/queue.lua, transport.lua and power.lua
-- (power.REASONS), the literals on the lines where power.lua and
-- power_seq.lua end an intent or write a record; and the reason literals
-- of inputs.lua, keys.lua, picture.lua, proxy.lua and actions.lua.
local DIR = "src/awol_projector/projector/"

local function source(file)
	local f = assert(io.open(DIR .. file), "cannot read " .. DIR .. file)
	local text = f:read("*a")
	f:close()
	return text
end

-- Words on a record line that are not reasons: results, kinds, senders.
local NOT_REASONS = { landed = true, accepted = true, failed = true, refused = true, superseded = true,
	unchanged = true, on = true, off = true, proxy = true, programming = true, resume = true }

local function EMITTED()
	local keys = {}
	local function add(key, where)
		if key and key:match("^[a-z][a-z0-9_]*$") and not NOT_REASONS[key] then
			keys[key] = keys[key] or where
		end
	end
	for _, name in ipairs({ "queue", "transport", "power" }) do
		for key in pairs(require("projector." .. name).REASONS) do add(key, name .. ".REASONS") end
	end
	-- the reason argument: the second of end_intent(result, reason, ...), the third of
	-- record(it, result, reason, ...), a literal or an expression of literals
	for _, file in ipairs({ "power.lua", "power_seq.lua" }) do
		local text = source(file)
		for _, pattern in ipairs({ 'end_intent%("%a+", ([^,)\n]+)', ':record%([^\n]-, "%a+", ([^,)\n]+)' }) do
			for argument in text:gmatch(pattern) do
				for literal in argument:gmatch('"([a-z_]+)"') do add(literal, file) end
			end
		end
	end
	for _, file in ipairs({ "inputs.lua", "keys.lua", "picture.lua", "proxy.lua", "actions.lua" }) do
		local text = source(file)
		for _, pattern in ipairs({ 'reason = "([a-z_]+)"', 'reason = [^,\n]-"([a-z_]+)"', 'cause%([^)]-"([a-z_]+)"%)',
			'failure%([^)]-"([a-z_]+)"%)', 'refuse%("[a-z]+", "([a-z_]+)"', '"failed", "([a-z_]+)"',
			'"refused", "([a-z_]+)"', 'use%(self, "[^"]+", "[a-z_]+", "([a-z_]+)"%)' }) do
			for key in text:gmatch(pattern) do add(key, file) end
		end
	end
	return keys
end

describe("projector.texts", function()
	describe("Status (section 10.1)", function()
		local ip = "10.0.2.160"
		local cases = {
			{ { os_old = true, address = ip }, "Needs controller OS 3.3.0 or later" },
			{ { address = nil, power = "ON" }, "No address: identify the projector under Connections ▸ Network" },
			{ { address = "" }, "No address: identify the projector under Connections ▸ Network" },
			{ { address = ip, held = true, power = "ON" },
				"10.0.2.160 answers as another device: no command is sent (reads continue)" },
			{ { address = ip, other_line = true, power = "ON" },
				"Another AWOL projector line answers at 10.0.2.160: this driver controls the LTV series" },
			{ { address = ip, power = "UNKNOWN" }, "Reading the projector at 10.0.2.160…" },
			{ { address = ip }, "Reading the projector at 10.0.2.160…" },
			{ { address = ip, power = "WAKING", elapsed_ms = 35400 }, "Waking the projector (35 s)" },
			{ { address = ip, power = "BOOTING", elapsed_ms = 12000 }, "Projector starting (12 s)" },
			{ { address = ip, power = "ON", input = HDMI1 }, "On, HDMI 1" },
			{ { address = ip, power = "ON", input = "android" }, "On, Android home or app" },
			{ { address = ip, power = "ON", input = "other" }, "On, other source" },
			{ { address = ip, power = "ON", pjlink = "busy" }, "On, input not read (PJLink busy)" },
			{ { address = ip, power = "ON", input = HDMI1, pjlink = "resting" }, "On, HDMI 1 (PJLink busy)" },
			{ { address = ip, power = "ON", input = HDMI1, pjlink = "off" }, "On, HDMI 1 (PJLink switched off)" },
			{ { address = ip, power = "ON", input = HDMI1, pjlink = "auth_required" }, "On, HDMI 1 (PJLink password needed)" },
			{ { address = ip, power = "ON", input = HDMI1, pjlink = "auth_rejected" }, "On, HDMI 1 (PJLink password needed)" },
			{ { address = ip, power = "ON", input = HDMI1, pjlink = "ok" }, "On, HDMI 1" },
			{ { address = ip, power = "SHUTTING_DOWN", elapsed_ms = 8000 }, "Turning off (8 s)" },
			{ { address = ip, power = "SHUTTING_DOWN", elapsed_ms = 8000, wake_again = true }, "Turning off; will wake again" },
			{ { address = ip, power = "OFF", since = at(21, 14) }, "Off since 21:14" },
			{ { address = ip, power = "OFF", since = at(20, 0), wake_failed_at = at(21, 14) }, "Off since 20:00" },
			{ { address = ip, power = "UNREACHABLE", since = at(14, 2) },
				"Not answering as a projector at 10.0.2.160 since 14:02" },
		}
		for i, case in ipairs(cases) do
			it("case " .. i .. ": " .. case[2], function()
				assert.equal(case[2], texts.status(case[1]))
			end)
		end

		it("takes the first case that applies", function()
			assert.equal("Needs controller OS 3.3.0 or later", texts.status({ os_old = true, held = true }))
			assert.equal("10.0.2.160 answers as another device: no command is sent (reads continue)",
				texts.status({ address = "10.0.2.160", held = true, other_line = true, power = "WAKING" }))
		end)
	end)

	describe("Last Action (section 10.2)", function()
		local function la(record)
			return texts.last_action(record)
		end

		it("On", function()
			assert.equal("21:02 On: landed in 41 s (HDMI 1 confirmed)",
				la({ cmd = "on", result = "landed", ms = 41000, at = at(21, 2), detail = { input = "HDMI 1" } }))
			assert.equal("21:02 On: landed in 41 s", la({ cmd = "on", result = "landed", ms = 40600, at = at(21, 2) }))
			assert.equal("21:02 On: already on (HDMI 1 confirmed)", la({ cmd = "on", result = "landed",
				reason = "already_on", ms = 2300, at = at(21, 2), detail = { input = "HDMI 1" } }))
			assert.equal("21:02 On: failed: no answer 180 s after Wake-on-LAN (Wake-on-LAN off in the projector's menu, "
				.. "power, cable, another network segment, or it was shut down fully)",
				la({ cmd = "on", result = "failed", reason = "no_answer", ms = 180000, at = at(21, 2) }))
			assert.equal("21:02 On: the projector is on, HDMI 1 not confirmed after 3 tries (Android home in front?)",
				la({ cmd = "on", result = "failed", reason = "input_not_confirmed", at = at(21, 2),
					detail = { input = "HDMI 1", tries = 3, seen = "android" } }))
			assert.equal("21:02 On: not sent: the projector's MAC is not known yet",
				la({ cmd = "on", result = "refused", reason = "no_mac", at = at(21, 2) }))
			assert.equal("21:02 On: not sent: no address",
				la({ cmd = "on", result = "refused", reason = "no_address", at = at(21, 2) }))
			assert.equal("21:02 On: not sent: another device answers at the address",
				la({ cmd = "on", result = "refused", reason = "identity_held", at = at(21, 2) }))
			assert.equal("21:02 On at Director start: not acted on (a restart must not switch the projector on)",
				la({ cmd = "on", result = "refused", reason = "startup_guard", at = at(21, 2) }))
			assert.equal("21:02 On cancelled by Off",
				la({ cmd = "on", result = "superseded", reason = "superseded_by_off", at = at(21, 2) }))
			assert.equal("21:02 On cancelled by Off", la({ cmd = "on", result = "superseded", at = at(21, 2) }))
			assert.equal("21:02 On: accepted in 41 s (HDMI 1 not confirmed: PJLink held by another system)",
				la({ cmd = "on", result = "accepted", reason = "pjlink_held", ms = 41000, at = at(21, 2),
					detail = { input = "HDMI 1" } }))
		end)

		it("Off", function()
			assert.equal("21:06 Off: landed in 7 s", la({ cmd = "off", result = "landed", ms = 7000, at = at(21, 6) }))
			assert.equal("21:06 Off: failed: still answering 60 s after the standby; not repeated "
				.. "(a second press could turn it back on)",
				la({ cmd = "off", result = "failed", reason = "still_answering", ms = 60000, at = at(21, 6),
					detail = { path = "standby" } }))
			assert.equal("21:06 Off: failed: still answering 60 s after the shutdown; not repeated",
				la({ cmd = "off", result = "failed", reason = "still_answering", ms = 60000, at = at(21, 6),
					detail = { path = "shutdown" } }))
			assert.equal("21:06 Off cancelled by On", la({ cmd = "off", result = "superseded", at = at(21, 6) }))
			assert.equal("21:06 Off: already off", la({ cmd = "off", result = "landed", reason = "already_off",
				ms = 3000, at = at(21, 6) }))
			assert.equal("21:06 Off: failed: the projector gave no answer to confirm it is on (PJLink held by another "
				.. "system); the standby was not sent", la({ cmd = "off", result = "failed", reason = "no_fresh_answer",
				at = at(21, 6), detail = { reads = 2, cause = "pjlink_held", path = "standby" } }))
			assert.equal("21:06 Off: failed: the projector gave no answer to confirm it is on; the shutdown was not sent",
				la({ cmd = "off", result = "failed", reason = "no_fresh_answer", at = at(21, 6),
					detail = { reads = 2, path = "shutdown" } }))
		end)

		it("an input", function()
			assert.equal("21:05 HDMI 1: landed in 2.1 s", la({ cmd = "input", what = "HDMI 1", result = "landed", ms = 2100,
				at = at(21, 5) }))
			assert.equal("21:05 HDMI 1: accepted by the projector, not confirmed (PJLink held by another system)",
				la({ cmd = "input", what = "HDMI 1", result = "accepted", reason = "pjlink_held", at = at(21, 5) }))
			assert.equal("21:05 Not switched: no input 1005 on this projector",
				la({ cmd = "input", what = "1005", result = "refused", reason = "no_input", detail = { id = 1005 },
					at = at(21, 5) }))
			assert.equal("21:05 Not switched: the command named no input",
				la({ cmd = "input", result = "refused", reason = "no_input_given", at = at(21, 5) }))
			assert.equal("21:05 HDMI 1: cancelled (a later input replaced it)",
				la({ cmd = "input", what = "HDMI 1", result = "superseded", reason = "superseded", at = at(21, 5) }))
			assert.equal("21:05 HDMI 2: failed: not confirmed after 3 tries (Android home in front?)",
				la({ cmd = "input", what = "HDMI 2", result = "failed", reason = "input_not_confirmed",
					detail = { tries = 3, seen = "android" }, at = at(21, 5) }))
		end)

		it("the picture blank", function()
			assert.equal("21:07 Picture blank On: landed (the projector stores On)",
				la({ cmd = "blank", what = "On", result = "landed", detail = { stored = "On" }, at = at(21, 7) }))
			assert.equal("21:07 Picture blank Off: failed (the projector stores On after one re-send)",
				la({ cmd = "blank", what = "Off", result = "failed", reason = "stored_other", detail = { stored = "On" },
					at = at(21, 7) }))
			assert.equal("21:07 Picture blank On: not sent (another device answers at the address)",
				la({ cmd = "blank", what = "On", result = "refused", reason = "identity_held", at = at(21, 7) }))
			assert.equal("21:07 Picture blank On: accepted, not confirmed (PJLink held by another system)",
				la({ cmd = "blank", what = "On", result = "accepted", reason = "pjlink_held", at = at(21, 7) }))
			assert.equal("21:07 Picture blank Toggle: landed (the projector stores On)",
				la({ cmd = "blank", what = "On", result = "landed", detail = { stored = "On", toggle = true }, at = at(21, 7) }))
			assert.equal("21:07 Picture blank Toggle: failed (the stored value could not be read)",
				la({ cmd = "blank", what = "Toggle", result = "failed", reason = "not_read", detail = { toggle = true },
					at = at(21, 7) }))
			assert.equal("21:07 Picture blank On: failed (PJLink held by another system)",
				la({ cmd = "blank", what = "On", result = "failed", reason = "pjlink_held", at = at(21, 7) }))
		end)

		it("keys", function()
			assert.equal("21:08 Key OK: accepted", la({ cmd = "key", what = "ok", result = "accepted", at = at(21, 8) }))
			assert.equal("21:08 Key Up: dropped (another key was still in flight)",
				la({ cmd = "key", what = "up", result = "refused", reason = "key_in_flight", at = at(21, 8) }))
			assert.equal("21:08 Key Up: not sent (the projector is off)",
				la({ cmd = "key", what = "up", result = "refused", reason = "projector_off", at = at(21, 8) }))
			assert.equal("21:08 Key Up: not sent (the projector is starting)",
				la({ cmd = "key", what = "up", result = "refused", reason = "projector_starting", at = at(21, 8) }))
			assert.equal("21:08 Key OK: no answer in 5 s: it may have been pressed; not repeated",
				la({ cmd = "key", what = "ok", result = "failed", reason = "no_reply", detail = { ms = 5000 }, at = at(21, 8) }))
			assert.equal("21:08 Key Home: failed (PJLink held by another system)",
				la({ cmd = "key", what = "home", result = "failed", reason = "pjlink_held", at = at(21, 8) }))
			assert.equal("21:08 Key Down held: 4 presses accepted (released)",
				la({ cmd = "key", what = "down", result = "accepted", at = at(21, 8),
					detail = { hold = true, presses = 4, ended = "released" } }))
			assert.equal("21:08 Key Down held: 1 press accepted (stopped at the hold limit)",
				la({ cmd = "key", what = "down", result = "accepted", at = at(21, 8),
					detail = { hold = true, presses = 1, ended = "cap" } }))
		end)

		it("what the projector or this driver does not support", function()
			assert.equal("21:09 Not supported by the projector: PULSE_ASPECT_RATIO",
				la({ cmd = "unsupported", what = "PULSE_ASPECT_RATIO", result = "refused", reason = "unsupported",
					at = at(21, 9) }))
			assert.equal("21:09 Not supported by the projector: the room's receiver or soundbar controls volume",
				la({ cmd = "unsupported", what = "PULSE_VOL_UP", result = "refused", reason = "volume", at = at(21, 9) }))
			assert.equal("21:09 Not supported: choose an input",
				la({ cmd = "unsupported", what = "PULSE_INPUT", result = "refused", reason = "choose_input", at = at(21, 9) }))
		end)

		it("changes outside Control4 and starts", function()
			assert.equal("19:02 Turned on outside Control4", la({ cmd = "outside", what = "on", at = at(19, 2) }))
			assert.equal("21:14 Turned off outside Control4 (remote, timer or power)",
				la({ cmd = "outside", what = "off", at = at(21, 14) }))
			assert.equal("21:00 Director started; projector off",
				la({ cmd = "start", what = "DIT_STARTUP", detail = { power = "off" }, at = at(21, 0) }))
			assert.equal("21:00 Updated to build 41; projector on, HDMI 1",
				la({ cmd = "start", what = "DIT_UPDATING", detail = { build = 41, power = "on", input = "HDMI 1" },
					at = at(21, 0) }))
		end)

		it("the actions", function()
			assert.equal("Test Connection: PJLink answers (0.1 s), 4660 answers, MAC …:53:01 (same), firmware V1.00.1A.20250506",
				la({ cmd = "action", what = "Test Connection", result = "landed", detail = {
					pjlink = { seen = "answer", ms = 100 }, k01 = { seen = "answer" }, mac = MAC1, verdict = "same",
					sver = "V1.00.1A.20250506.0101.0202" } }))
			assert.equal("21:10 Test Connection: PJLink busy (another system), 4660 not answering, MAC not known",
				la({ cmd = "action", what = "Test Connection", result = "failed", at = at(21, 10), detail = {
					pjlink = { seen = "busy" }, k01 = { seen = "silent" } } }))
			assert.equal("Test Connection: not done (no address)",
				la({ cmd = "action", what = "Test Connection", result = "refused", reason = "no_address" }))
			assert.equal("Find Projector: 1 answer", la({ cmd = "action", what = "Find Projector", result = "landed",
				detail = { count = 1 } }))
			assert.equal("Find Projector: 2 answers", la({ cmd = "action", what = "Find Projector", result = "landed",
				detail = { count = 2 } }))
			assert.equal("Find Projector: no answers in 5 s", la({ cmd = "action", what = "Find Projector",
				result = "landed", detail = { count = 0, window_ms = 5000 } }))
			assert.equal("Use This Projector: now …:53:02 (was …:53:01; Use Previous Projector undoes it)",
				la({ cmd = "action", what = "Use This Projector", result = "landed", detail = { mac = MAC2, was = MAC1 } }))
			assert.equal("Use This Projector: not done (nothing answers at the address)",
				la({ cmd = "action", what = "Use This Projector", result = "refused", reason = "nothing_answers" }))
			assert.equal("Use Previous Projector: now …:53:01 (was …:53:02)",
				la({ cmd = "action", what = "Use Previous Projector", result = "landed", detail = { mac = MAC1, was = MAC2 } }))
			assert.equal("Debug Mode turned itself off after 8 hours", la({ cmd = "debug", detail = { hours = 8 } }))
		end)

		it("every record ends in a text, a reason this file does not know included", function()
			assert.equal("21:02 On: not sent: a reason this driver does not describe (see the Lua log)",
				la({ cmd = "on", result = "refused", reason = "some_new_reason", at = at(21, 2) }))
			assert.equal("Something: failed (no reply)", la({ cmd = "mystery", what = "Something", result = "failed",
				reason = "no_reply" }):gsub("no answer from the projector", "no reply"))
			assert.is_string(la(nil))
			assert.is_string(la({}))
			for key, phrase in pairs(texts.REASONS) do
				assert.is_string(phrase, key)
				assert.truthy(la({ cmd = "on", result = "refused", reason = key }):find(phrase, 1, true)
					or key == "startup_guard" or key == "dropped_at_start", key)
			end
		end)

		it("has its own phrase, with no underscore, for every reason key the modules emit", function()
			local keys = EMITTED()
			local n, missing = 0, {}
			for key, where in pairs(keys) do
				n = n + 1
				if type(texts.REASONS[key]) ~= "string" then
					missing[#missing + 1] = key .. " (" .. where .. ")"
				end
			end
			table.sort(missing)
			assert.same({}, missing, "reason keys without a phrase in projector/texts_reasons.lua")
			assert.is_true(n > 60, "found " .. n .. " keys")
			for key, phrase in pairs(texts.REASONS) do
				assert.is_nil(phrase:find("_", 1, true), key)
			end
			assert.is_nil(texts.GENERIC:find("_", 1, true))
		end)

		it("formats durations as tenths under 10 s and whole seconds above", function()
			assert.equal("2.1 s", texts.seconds(2100))
			assert.equal("7 s", texts.seconds(7000))
			assert.equal("0.1 s", texts.seconds(100))
			assert.equal("10 s", texts.seconds(9960))
			assert.equal("41 s", texts.seconds(41300))
			assert.is_nil(texts.seconds(nil))
			assert.is_nil(texts.seconds(0 / 0))
		end)
	end)

	describe("Attention (section 10.3)", function()
		local items = {
			{ { key = "pjlink_off" }, "PJLink is switched off on the projector: switch it on in Settings ▸ General ▸ PJLink "
				.. "(laser blank, Home and every read-back need it)" },
			{ { key = "password_needed" }, "The projector asks for a PJLink password: enter it in PJLink Password" },
			{ { key = "password_refused" }, "The PJLink password was refused: correct PJLink Password, or clear the "
				.. "password in the projector's PJLink menu" },
			{ { key = "pjlink_held" }, "The projector's PJLink port is held by another system (AWOL's driver, Home "
				.. "Assistant or a scanner?); commands use its second port meanwhile" },
			{ { key = "hung" }, "The projector's software is not responding; AWOL's manual says to unplug it for a minute" },
			{ { key = "another_device", address = "10.0.2.160", seen = MAC2, stored = MAC1 },
				"Another device answers at 10.0.2.160 (MAC …:53:02, not …:53:01): if the projector was replaced, Use "
				.. "This Projector; else correct the address" },
			{ { key = "moved", address = "10.0.2.161" }, "The projector now answers at 10.0.2.161: type that address in "
				.. "Connections ▸ Network (and reserve it in the router)" },
			{ { key = "settings_reset", old = "V1.00.1A.20250506.0101.0202", new = "<new>", controller = "10.0.2.10" },
				"The projector's settings look reset (firmware V1.00.1A.20250506 → <new>): switch PJLink on, set its "
				.. "PJLink remote IP to 10.0.2.10, check Wake-on-LAN, Default Source and CEC" },
			{ { key = "wake_failed" }, "Wake-on-LAN got no answer: check Settings ▸ Network ▸ WOL, the projector's power "
				.. "and its cable" },
			{ { key = "no_mac" }, "Switch the projector on once with its remote so the driver learns its MAC, or type its "
				.. "wired MAC in MAC Address Override" },
			{ { key = "other_segment" }, "The projector is on another network segment: Wake-on-LAN cannot reach it unless "
				.. "the router relays it" },
			{ { key = "wifi" }, "The projector seems to be on Wi-Fi: Wake-on-LAN is not confirmed there; use its wired "
				.. "network" },
			{ { key = "notifications", controller = "10.0.2.10" }, "Instant updates off: set the projector's PJLink remote "
				.. "IP to 10.0.2.10" },
			{ { key = "udp_taken" }, "Instant updates off: another driver holds UDP 4352 on this controller" },
			{ { key = "controller_moved", controller = "10.0.2.10" }, "This controller is now 10.0.2.10: set the "
				.. "projector's PJLink remote IP to it" },
		}
		for _, case in ipairs(items) do
			it(case[1].key, function()
				assert.equal(case[2], texts.attention_item(case[1]))
				assert.equal(case[2], texts.attention({ case[1] }))
				assert.is_true(texts.ATTENTION_KEYS[case[1].key])
			end)
		end

		it("has one text for each item of section 10.3, and no other", function()
			local n = 0
			for _ in pairs(texts.ATTENTION_KEYS) do n = n + 1 end
			assert.equal(#items, n)
		end)

		it("joins items with ' · ', drops repeats, and reads None when empty", function()
			assert.equal("None", texts.attention({}))
			assert.equal("None", texts.attention(nil))
			assert.equal(texts.attention_item("hung") .. " · " .. texts.attention_item("udp_taken"),
				texts.attention({ "hung", { key = "udp_taken" }, "hung" }))
		end)

		it("a settings reset without a version change names the firmware it read", function()
			assert.equal("The projector's settings look reset (firmware V1.00.1A.20250506): switch PJLink on, set its "
				.. "PJLink remote IP to 10.0.2.10, check Wake-on-LAN, Default Source and CEC",
				texts.attention_item({ key = "settings_reset", new = "V1.00.1A.20250506", controller = "10.0.2.10" }))
		end)
	end)

	describe("the other rows (section 10.4)", function()
		it("Power State, its variable and its conditional use the words of section 3.5", function()
			local want = { UNKNOWN = "Unknown", OFF = "Off", WAKING = "Waking", BOOTING = "Starting", ON = "On",
				SHUTTING_DOWN = "Turning Off", UNREACHABLE = "Not Answering" }
			for state, word in pairs(want) do
				assert.equal(word, texts.power(state))
			end
			assert.equal("On", texts.power("on"))
			assert.equal("Not Answering", texts.power("unreachable"))
			assert.equal("Unknown", texts.power(nil))
			assert.equal("Unknown", texts.power("NONSENSE"))
		end)

		it("Current Input and CURRENT_INPUT", function()
			assert.equal("HDMI 1 (since 21:05)", texts.input(HDMI1, at(21, 5)))
			assert.equal("Android home or app (since 21:07)", texts.input("android", at(21, 7)))
			assert.equal("Other source", texts.input("other"))
			assert.equal("Unknown", texts.input(nil))
			assert.equal("HDMI 1", texts.input_var(HDMI1))
			assert.equal("Android home or app", texts.input_var("android"))
			assert.equal("Other", texts.input_var("other"))
			assert.equal("Unknown", texts.input_var(nil))
		end)

		it("Picture", function()
			assert.equal("Shown (set 21:02)", texts.picture({ blanked = false, how = "set", at = at(21, 2) }))
			assert.equal("Blanked by Control4 at 21:02", texts.picture({ blanked = true, how = "set", at = at(21, 2) }))
			assert.equal("Stored by the projector as blanked; not set by this driver",
				texts.picture({ blanked = true, how = "stored" }))
			assert.equal("Shown", texts.picture({ blanked = false, how = "stored" }))
			assert.equal("Not read", texts.picture({}))
		end)

		it("Control Ports", function()
			local now = 1000000
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: listening (last 21:02)",
				texts.ports({ pjlink = { state = "ok" }, k01 = { state = "ok" },
					udp = { bound = true, last = { at = now - 60000, epoch = at(21, 2) } }, now = now, epoch = at(21, 3) }))
			assert.equal("PJLink: answering · 4660: answering · UDP 4352: listening (last 21:02)",
				texts.ports({ pjlink = { state = "ok" }, k01 = { state = "ok" },
					udp = { bound = true, last = { at = now - 60000 } }, now = now, epoch = at(21, 3) }))
			assert.equal("PJLink: busy (another system, 28 s) · 4660: answering · UDP 4352: listening",
				texts.ports({ pjlink = { state = "busy", since = now - 28000 }, k01 = { state = "ok" }, udp = { bound = true },
					now = now }))
			assert.equal("PJLink: switched off · 4660: answering · UDP 4352: held by another driver",
				texts.ports({ pjlink = { state = "off" }, k01 = { state = "ok" }, udp = { bound = false, err = "in use" } }))
			assert.equal("PJLink: password needed · 4660: not answering · UDP 4352: switched off (polling only)",
				texts.ports({ pjlink = { state = "auth_required" }, k01 = { state = "silent" },
					udp = { bound = false, err = "switched off" } }))
			assert.equal("PJLink: not tried yet · 4660: not tried yet · UDP 4352: off", texts.ports({}))
		end)

		it("Projector", function()
			assert.equal("LTV-3500Pro, firmware V1.00.1A.20250506, name AWOL",
				texts.projector({ model = "LTV-3500Pro", sver = "V1.00.1A.20250506.0101.0202", name = "AWOL" }))
			assert.equal("LTV-3500Pro", texts.projector({ model = "LTV-3500Pro" }))
			assert.equal("Not read yet", texts.projector(nil))
		end)

		it("MAC Address", function()
			assert.equal("00:00:5e:00:53:01 (learned 2026-12-03 from the controller's ARP table)",
				texts.mac({ mac = MAC1, how = "arp", at = at(12, 0) }))
			assert.equal("00:00:5e:00:53:01 (typed in MAC Address Override)", texts.mac({ mac = MAC1, how = "override" }))
			assert.equal("00:00:5e:00:53:01 (from the saved project)", texts.mac({ mac = MAC1, how = "project" }))
			assert.equal("stored …:53:01 · ARP …:53:02 · projector reports …:53:02",
				texts.mac({ verdict = "mismatch", stored = MAC1, mac = MAC1, arp = MAC2, reported = MAC2 }))
			assert.equal("Not known yet", texts.mac({}))
		end)

		it("Found Projectors", function()
			assert.equal("10.0.2.160 00:00:5e:00:53:01 (this projector) · 10.0.2.162 00:00:5e:00:53:02",
				texts.found({ { ip = "10.0.2.160", mac = MAC1, this = true }, { ip = "10.0.2.162", mac = MAC2 } }))
			assert.equal("No answers in 5 s", texts.found({}, 5000))
		end)

		it("Inputs", function()
			assert.equal("HDMI 1: AV Receiver · HDMI 2: nothing bound · HDMI 3: nothing bound · AV In: nothing bound",
				texts.inputs({ { name = "HDMI 1", bound = "AV Receiver" }, { name = "HDMI 2" }, { name = "HDMI 3", bound = "" },
					{ name = "AV In" } }))
		end)

		it("Driver Version", function()
			assert.equal("41", texts.driver_version(41))
			assert.equal("41-dev", texts.driver_version("41-dev", true))
			assert.equal("41: needs controller OS 3.3.0 or later", texts.driver_version("41", false))
		end)

		it("helpers: short MACs and firmware", function()
			assert.equal("…:53:01", texts.short_mac("00:00:5E:00:53:01"))
			assert.equal("…:53:01", texts.short_mac("00-00-5e-00-53-01"))
			assert.equal("…", texts.short_mac("nonsense"))
			assert.equal("V1.00.1A.20250506", texts.firmware("V1.00.1A.20250506.0101.0202"))
			assert.equal("V1.00.1A.20250506", texts.firmware("V1.00.1A.20250506"))
			assert.equal("V2", texts.firmware("V2"))
		end)
	end)

	describe("rules every text keeps", function()
		-- the placeholder password, and a digest-shaped value built at run time (32 hex digits)
		local SECRET, DIGEST = "TEST-PASSWORD-NOT-REAL", string.rep("d1", 16)
		local REASON_KEYS

		-- Every text texts.lua can make, from records and states that carry full
		-- MACs, a password and a digest where a careless text could pick them up.
		local function every_text()
			local d = { password = SECRET, digest = DIGEST, mac = MAC2, was = MAC1, seen = "android", input = "HDMI 1",
				pjlink = { seen = "answer", ms = 100 }, k01 = { seen = "answer" }, sver = "V1.00.1A.20250506" }
			local out = {}
			REASON_KEYS = REASON_KEYS or EMITTED()
			for key in pairs(texts.REASONS) do REASON_KEYS[key] = true end
			REASON_KEYS.some_key_nobody_emits = true
			for _, cmd in ipairs({ "on", "off", "input", "blank", "key", "unsupported", "outside", "start", "action",
				"debug", "other" }) do
				for _, result in ipairs({ "landed", "accepted", "failed", "refused", "superseded" }) do
					for key in pairs(REASON_KEYS) do
						for _, what in ipairs({ "Test Connection", "Find Projector", "Use This Projector",
							"Use Previous Projector", "HDMI 1", "ok" }) do
							out[#out + 1] = texts.last_action({ cmd = cmd, what = what, result = result, reason = key,
								detail = d, ms = 1234, at = at(21, 0), password = SECRET })
						end
					end
				end
			end
			for key in pairs(texts.ATTENTION_KEYS) do
				out[#out + 1] = texts.attention_item({ key = key, address = "10.0.2.160", seen = MAC2, stored = MAC1,
					controller = "10.0.2.10", password = SECRET, digest = DIGEST })
			end
			for _, power in ipairs({ "UNKNOWN", "OFF", "WAKING", "BOOTING", "ON", "SHUTTING_DOWN", "UNREACHABLE" }) do
				out[#out + 1] = texts.status({ address = "10.0.2.160", power = power, password = SECRET, mac = MAC1 })
			end
			out[#out + 1] = texts.mac({ verdict = "mismatch", stored = MAC1, arp = MAC2, reported = MAC2 })
			out[#out + 1] = texts.ports({ pjlink = { state = "ok", detail = SECRET }, k01 = { state = "ok" } })
			return out
		end

		it("never shows a whole MAC outside the MAC Address and Found Projectors rows", function()
			for _, text in ipairs(every_text()) do
				assert.is_nil(text:lower():find("%x%x:%x%x:%x%x:%x%x:%x%x:%x%x"), text)
			end
		end)

		it("never shows an underscore: no reason key, known or not, reaches Composer as a key", function()
			for _, text in ipairs(every_text()) do
				assert.is_nil(text:find("_", 1, true), text)
			end
			assert.is_nil(texts.attention_item({ key = "a_key_nobody_builds" }):find("_", 1, true))
		end)

		it("never shows the PJLink password or a digest", function()
			for _, text in ipairs(every_text()) do
				assert.is_nil(text:find(SECRET, 1, true), text)
				assert.is_nil(text:find(DIGEST, 1, true), text)
			end
		end)

		it("never claims PJLink compliance, certification or a logo", function()
			for _, text in ipairs(every_text()) do
				local lower = text:lower()
				for _, word in ipairs({ "complian", "conform", "certif", "logo", "®" }) do
					assert.is_nil(lower:find(word, 1, true), text)
				end
			end
		end)

		it("is pure: no C4 call, the same answer every time", function()
			local saved = rawget(_G, "C4")
			rawset(_G, "C4", setmetatable({}, { __index = function() error("texts.lua called C4") end }))
			local first = every_text()
			local second = every_text()
			rawset(_G, "C4", saved)
			assert.same(first, second)
		end)
	end)
end)
