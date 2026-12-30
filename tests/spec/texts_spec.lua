-- projector/texts.lua and the files under it: every Composer text of docs/v1-design.md sections 10 and 10.6,
-- compared exactly, with the coordinator's decisions of 2026-12-02 (the
-- Android source "Android home or app", an input not read "Unknown", "no
-- command is sent" while the identity is held) and the texts the 2026-12-03 amendments add (the Power On
-- Delay, the address states, the Attention items of finding and following, the audio records). Placeholders
-- only: 10.0.2.160, 10.0.2.10, 00:00:5e:00:53:0x.

local texts = require("projector.texts")

-- An epoch whose local hh:mm:ss is h:m:s, so the texts read the same in any time zone.
local function at(h, m, day, s)
	return os.time({ year = 2026, month = 12, day = day or 3, hour = h, min = m, sec = s or 0 })
end

local MAC1, MAC2 = "00:00:5e:00:53:01", "00:00:5e:00:53:02"
local HDMI1 = { video = 1000, alias = 3000, name = "HDMI 1", pj = "31", var = "HDMI 1" }

-- Every reason key the modules emit, found at run time (the coordinator's
-- rule of 2026-12-02), so a key added later without a phrase fails here:
-- the closed lists of projector/queue.lua, transport.lua and power.lua
-- (power.REASONS), the literals on the lines where power.lua and
-- power_seq.lua end an intent or write a record; and the reason literals
-- of inputs.lua, keys.lua, picture.lua, proxy.lua, actions.lua, volume.lua, avmt.lua and actions_address.lua.
local DIR = "src/awol_ltv3500/projector/"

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
	for _, file in ipairs({ "inputs.lua", "keys.lua", "picture.lua", "proxy.lua", "actions.lua", "volume.lua",
		"avmt.lua", "actions_address.lua" }) do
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
			{ { os_old = true, address = ip }, "Needs OS 3.3.0 or later" },
			{ { address = nil, power = "ON" }, "No address: Connections ▸ Network" },
			{ { address = "" }, "No address: Connections ▸ Network" },
			{ { address = ip, held = true, power = "ON" },
				"Another device at 10.0.2.160" },
			{ { address = ip, other_line = true, power = "ON" },
				"Other AWOL line at 10.0.2.160" },
			{ { address = ip, power = "UNKNOWN" }, "Reading 10.0.2.160…" },
			{ { address = ip }, "Reading 10.0.2.160…" },
			{ { address = ip, power = "WAKING", elapsed_ms = 35400 }, "Waking the projector (35 s)" },
			{ { address = ip, power = "BOOTING", elapsed_ms = 12000 }, "Projector starting (12 s)" },
			{ { address = ip, power = "ON", input = HDMI1 }, "On, HDMI 1" },
			{ { address = ip, power = "ON", input = "android" }, "On, Android home" },
			{ { address = ip, power = "ON", input = "other" }, "On, other source" },
			{ { address = ip, power = "ON", pjlink = "busy" }, "On, input not read (PJLink busy)" },
			{ { address = ip, power = "ON", input = HDMI1, pjlink = "resting" }, "On, HDMI 1 (PJLink busy)" },
			{ { address = ip, power = "ON", input = HDMI1, pjlink = "off" }, "On, HDMI 1 (PJLink off)" },
			{ { address = ip, power = "ON", input = HDMI1, pjlink = "auth_required" }, "On, HDMI 1 (PJLink password)" },
			{ { address = ip, power = "ON", input = HDMI1, pjlink = "auth_rejected" }, "On, HDMI 1 (PJLink password)" },
			{ { address = ip, power = "ON", input = HDMI1, pjlink = "ok" }, "On, HDMI 1" },
			{ { address = ip, power = "SHUTTING_DOWN", elapsed_ms = 8000 }, "Turning off (8 s)" },
			{ { address = ip, power = "SHUTTING_DOWN", elapsed_ms = 8000, wake_again = true }, "Turning off; will wake again" },
			{ { address = ip, power = "ON", input = HDMI1, pjlink = "busy", off_waits = true },
				"On, HDMI 1; Off awaits PJLink" },
			{ { address = ip, power = "SHUTTING_DOWN", elapsed_ms = 8000, off_waits = true },
				"Turning off; projector not ready" },
			{ { address = ip, power = "OFF", since = at(21, 14) }, "Off since 21:14" },
			{ { address = ip, power = "OFF", since = at(20, 0), wake_failed_at = at(21, 14) }, "Off since 20:00" },
			{ { address = ip, power = "UNREACHABLE", since = at(14, 2) },
				"Not answering since 14:02" },
		}
		for i, case in ipairs(cases) do
			it("case " .. i .. ": " .. case[2], function()
				assert.equal(case[2], texts.status(case[1]))
			end)
		end

		it("takes the first case that applies", function()
			assert.equal("Needs OS 3.3.0 or later", texts.status({ os_old = true, held = true }))
			assert.equal("Another device at 10.0.2.160",
				texts.status({ address = "10.0.2.160", held = true, other_line = true, power = "WAKING" }))
		end)
	end)

	describe("Last Action (section 10.2)", function()
		local function la(record)
			return texts.last_action(record)
		end

		it("On", function()
			assert.equal("21:02 On: landed in 41 s, HDMI 1",
				la({ cmd = "on", result = "landed", ms = 41000, at = at(21, 2), detail = { input = "HDMI 1" } }))
			assert.equal("21:02 On: landed in 41 s", la({ cmd = "on", result = "landed", ms = 40600, at = at(21, 2) }))
			assert.equal("21:02 On: already on, HDMI 1", la({ cmd = "on", result = "landed",
				reason = "already_on", ms = 2300, at = at(21, 2), detail = { input = "HDMI 1" } }))
			-- the causes (Wake-on-LAN off in the projector's menu, power, cable, another network segment, a full shutdown)
			-- are the manual's
			assert.equal("21:02 On: no answer 180 s after WOL",
				la({ cmd = "on", result = "failed", reason = "no_answer", ms = 180000, at = at(21, 2) }))
			assert.equal("21:02 On: HDMI 1 unconfirmed, 3 tries",
				la({ cmd = "on", result = "failed", reason = "input_not_confirmed", at = at(21, 2),
					detail = { input = "HDMI 1", tries = 3, seen = "android" } }))
			assert.equal("21:02 On: MAC not known yet",
				la({ cmd = "on", result = "refused", reason = "no_mac", at = at(21, 2) }))
			assert.equal("21:02 On: no address",
				la({ cmd = "on", result = "refused", reason = "no_address", at = at(21, 2) }))
			assert.equal("21:02 On: other unit answers",
				la({ cmd = "on", result = "refused", reason = "identity_held", at = at(21, 2) }))
			assert.equal("21:02 On: no On at a restart",
				la({ cmd = "on", result = "refused", reason = "startup_guard", at = at(21, 2) }))
			assert.equal("21:02 On: cancelled by Off",
				la({ cmd = "on", result = "superseded", reason = "superseded_by_off", at = at(21, 2) }))
			assert.equal("21:02 On: cancelled by Off", la({ cmd = "on", result = "superseded", at = at(21, 2) }))
			assert.equal("21:02 On, HDMI 1: PJLink in use",
				la({ cmd = "on", result = "accepted", reason = "pjlink_held", ms = 41000, at = at(21, 2),
					detail = { input = "HDMI 1" } }))
		end)

		it("Off", function()
			assert.equal("21:06 Off: landed in 7 s", la({ cmd = "off", result = "landed", ms = 7000, at = at(21, 6) }))
			-- never repeated: a second press could turn it back on (the manual says so)
			assert.equal("21:06 Off: on after 60 s, not resent",
				la({ cmd = "off", result = "failed", reason = "still_answering", ms = 60000, at = at(21, 6),
					detail = { path = "standby" } }))
			assert.equal("21:06 Off: on after 60 s, not resent",
				la({ cmd = "off", result = "failed", reason = "still_answering", ms = 60000, at = at(21, 6),
					detail = { path = "shutdown" } }))
			assert.equal("21:06 Off: cancelled by On", la({ cmd = "off", result = "superseded", at = at(21, 6) }))
			-- the confirming OK of the power-off screen (the settling contract, 2026-12-03): a pressed OK is named,
			-- an OK that was not pressed (or that the off never reached) changes no word
			assert.equal("21:06 Off: landed in 11 s, OK pressed",
				la({ cmd = "off", result = "landed", reason = "silence", ms = 11000, at = at(21, 6),
					detail = { path = "standby", ok = true } }))
			assert.equal("21:06 Off: landed in 28 s", la({ cmd = "off", result = "landed", reason = "silence", ms = 28000,
				at = at(21, 6), detail = { path = "standby", ok = false, ok_why = "not_dialog" } }))
			assert.equal("21:06 Off: landed in 7 s", la({ cmd = "off", result = "landed", reason = "silence", ms = 7000,
				at = at(21, 6), detail = { path = "shutdown" } }))
			assert.equal("21:06 Off: on after 60 s, not resent",
				la({ cmd = "off", result = "failed", reason = "still_answering", ms = 60000, at = at(21, 6),
					detail = { path = "standby", ok = true } }))
			assert.equal("21:06 Off: on after 60 s, not resent",
				la({ cmd = "off", result = "failed", reason = "still_answering", ms = 60000, at = at(21, 6),
					detail = { path = "standby", ok = false, ok_why = "no_read" } }))
			assert.equal("21:06 Off: already off", la({ cmd = "off", result = "landed", reason = "already_off",
				ms = 3000, at = at(21, 6) }))
			assert.equal("21:06 Off not sent: PJLink in use",
				la({ cmd = "off", result = "failed", reason = "no_fresh_answer",
				at = at(21, 6), detail = { reads = 2, cause = "pjlink_held", path = "standby" } }))
			assert.equal("21:06 Off: 4660 shut 90 s, not sent",
				la({ cmd = "off", result = "failed", reason = "not_sent", ms = 91000, at = at(21, 6),
					detail = { waited_ms = 90000, outcome = "refused" } }))
			assert.equal("21:06 Off: nothing reached it",
				la({ cmd = "off", result = "failed", reason = "not_sent", ms = 1000, at = at(21, 6),
					detail = { outcome = "refused" } }))
			assert.equal("21:06 Off not sent: no fresh answer",
				la({ cmd = "off", result = "failed", reason = "no_fresh_answer", at = at(21, 6),
					detail = { reads = 2, path = "shutdown" } }))
		end)

		it("an input", function()
			assert.equal("21:05 HDMI 1: landed in 2.1 s", la({ cmd = "input", what = "HDMI 1", result = "landed", ms = 2100,
				at = at(21, 5) }))
			assert.equal("21:05 HDMI 1 sent: PJLink in use",
				la({ cmd = "input", what = "HDMI 1", result = "accepted", reason = "pjlink_held", at = at(21, 5) }))
			assert.equal("21:05 Input 1005: no such input",
				la({ cmd = "input", what = "1005", result = "refused", reason = "no_input", detail = { id = 1005 },
					at = at(21, 5) }))
			assert.equal("21:05 Input: no input named",
				la({ cmd = "input", result = "refused", reason = "no_input_given", at = at(21, 5) }))
			assert.equal("21:05 HDMI 1: replaced by newer",
				la({ cmd = "input", what = "HDMI 1", result = "superseded", reason = "superseded", at = at(21, 5) }))
			assert.equal("21:05 HDMI 2: unconfirmed, 3 tries",
				la({ cmd = "input", what = "HDMI 2", result = "failed", reason = "input_not_confirmed",
					detail = { tries = 3, seen = "android" }, at = at(21, 5) }))
		end)

		it("the picture blank", function()
			assert.equal("21:07 Blank On: landed, stores On",
				la({ cmd = "blank", what = "On", result = "landed", detail = { stored = "On" }, at = at(21, 7) }))
			assert.equal("21:07 Blank Off: failed, stores On",
				la({ cmd = "blank", what = "Off", result = "failed", reason = "stored_other", detail = { stored = "On" },
					at = at(21, 7) }))
			assert.equal("21:07 Blank On: other unit answers",
				la({ cmd = "blank", what = "On", result = "refused", reason = "identity_held", at = at(21, 7) }))
			assert.equal("21:07 Blank On: PJLink in use",
				la({ cmd = "blank", what = "On", result = "accepted", reason = "pjlink_held", at = at(21, 7) }))
			assert.equal("21:07 Blank Toggle: landed, stores On",
				la({ cmd = "blank", what = "On", result = "landed", detail = { stored = "On", toggle = true }, at = at(21, 7) }))
			assert.equal("21:07 Blank Toggle: stored value unread",
				la({ cmd = "blank", what = "Toggle", result = "failed", reason = "not_read", detail = { toggle = true },
					at = at(21, 7) }))
			assert.equal("21:07 Blank On: PJLink in use",
				la({ cmd = "blank", what = "On", result = "failed", reason = "pjlink_held", at = at(21, 7) }))
		end)

		it("keys", function()
			assert.equal("21:08 Key OK: sent", la({ cmd = "key", what = "ok", result = "accepted", at = at(21, 8) }))
			assert.equal("21:08 Key Up: key still pending",
				la({ cmd = "key", what = "up", result = "refused", reason = "key_in_flight", at = at(21, 8) }))
			assert.equal("21:08 Key Up: projector is off",
				la({ cmd = "key", what = "up", result = "refused", reason = "projector_off", at = at(21, 8) }))
			assert.equal("21:08 Key Up: projector starting",
				la({ cmd = "key", what = "up", result = "refused", reason = "projector_starting", at = at(21, 8) }))
			-- it may have been pressed, so it is never repeated (the manual says so)
			assert.equal("21:08 Key OK: no reply; no resend",
				la({ cmd = "key", what = "ok", result = "failed", reason = "no_reply", detail = { ms = 5000 }, at = at(21, 8) }))
			assert.equal("21:08 Key Home: PJLink in use",
				la({ cmd = "key", what = "home", result = "failed", reason = "pjlink_held", at = at(21, 8) }))
			assert.equal("21:08 Hold Down: 4 sent, released",
				la({ cmd = "key", what = "down", result = "accepted", at = at(21, 8),
					detail = { hold = true, presses = 4, ended = "released" } }))
			assert.equal("21:08 Hold Down: 1 sent, limit",
				la({ cmd = "key", what = "down", result = "accepted", at = at(21, 8),
					detail = { hold = true, presses = 1, ended = "cap" } }))
		end)

		it("what the projector or this driver does not support", function()
			assert.equal("21:09 Unsupported: PULSE_ASPECT…",
				la({ cmd = "unsupported", what = "PULSE_ASPECT_RATIO", result = "refused", reason = "unsupported",
					at = at(21, 9) }))
			assert.equal("21:09 Unsupported: volume: receiver's",
				la({ cmd = "unsupported", what = "PULSE_VOL_UP", result = "refused", reason = "volume", at = at(21, 9) }))
			assert.equal("21:09 Unsupported: choose an input",
				la({ cmd = "unsupported", what = "PULSE_INPUT", result = "refused", reason = "choose_input", at = at(21, 9) }))
		end)

		it("changes outside Control4 and starts", function()
			assert.equal("19:02 On outside Control4", la({ cmd = "outside", what = "on", at = at(19, 2) }))
			assert.equal("21:14 Off outside Control4",
				la({ cmd = "outside", what = "off", at = at(21, 14) }))
			assert.equal("21:00 Director started; projector off",
				la({ cmd = "start", what = "DIT_STARTUP", detail = { power = "off" }, at = at(21, 0) }))
			assert.equal("21:00 Build 41; on, HDMI 1",
				la({ cmd = "start", what = "DIT_UPDATING", detail = { build = 41, power = "on", input = "HDMI 1" },
					at = at(21, 0) }))
		end)

		it("the actions", function()
			-- the firmware is the Projector row's; the MAC's last octets are the MAC Address row's
			assert.equal("Test: all ok, PJLink 0.1 s",
				la({ cmd = "action", what = "Test Connection", result = "landed", detail = {
					pjlink = { seen = "answer", ms = 100 }, k01 = { seen = "answer" }, mac = MAC1, verdict = "same",
					sver = "V1.00.1A.20250506.0101.0202" } }))
			assert.equal("21:10 Test: PJLink busy, +2 more",
				la({ cmd = "action", what = "Test Connection", result = "failed", at = at(21, 10), detail = {
					pjlink = { seen = "busy" }, k01 = { seen = "silent" } } }))
			assert.equal("Test: no address",
				la({ cmd = "action", what = "Test Connection", result = "refused", reason = "no_address" }))
			assert.equal("Find: 1 answer", la({ cmd = "action", what = "Find Projector", result = "landed",
				detail = { count = 1 } }))
			assert.equal("Find: 2 answers", la({ cmd = "action", what = "Find Projector", result = "landed",
				detail = { count = 2 } }))
			assert.equal("Find: no answers in 5 s", la({ cmd = "action", what = "Find Projector",
				result = "landed", detail = { count = 0, window_ms = 5000 } }))
			assert.equal("Use Projector: …:53:01 to …:53:02",
				la({ cmd = "action", what = "Use This Projector", result = "landed", detail = { mac = MAC2, was = MAC1 } }))
			assert.equal("Use Projector: nothing answers",
				la({ cmd = "action", what = "Use This Projector", result = "refused", reason = "nothing_answers" }))
			assert.equal("Use Previous: …:53:02 to …:53:01",
				la({ cmd = "action", what = "Use Previous Projector", result = "landed", detail = { mac = MAC1, was = MAC2 } }))
			assert.equal("Debug Mode off after 8 h", la({ cmd = "debug", detail = { hours = 8 } }))
		end)

		it("every record ends in a text, a reason this file does not know included", function()
			assert.equal("21:02 On: unknown reason",
				la({ cmd = "on", result = "refused", reason = "some_new_reason", at = at(21, 2) }))
			-- a name nobody foresaw is cut by characters and by width (texts_reasons.name)
			assert.equal("Someth…: no reply", la({ cmd = "mystery", what = "Something", result = "failed",
				reason = "no_reply" }):gsub("projector did not reply", "no reply"))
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
		-- beta 3 (G3): each line says what, why and what to do within Composer's field; the manual's Attention table
		-- gives the rest of the advice (the menu path of WOL, the other clients that hold PJLink, the router)
		local items = {
			{ { key = "pjlink_off" }, "PJLink off: Settings ▸ General ▸ PJLink" },
			{ { key = "password_needed" }, "PJLink wants a password: enter it" },
			{ { key = "password_refused" }, "PJLink password refused: correct it" },
			{ { key = "pjlink_held" }, "PJLink held: other client or stalled" },
			{ { key = "hung" }, "Projector hangs: unplug it a minute" },
			{ { key = "another_device", address = "10.0.2.160", seen = MAC2, stored = MAC1 },
				"Other unit at 10.0.2.160" },
			-- rewritten 2026-12-03 (section 10.6): announced, not verified, held back
			{ { key = "moved", address = "10.0.2.161", was = "10.0.2.160", why = "address_switched_off" },
				"Now at 10.0.2.161? Follow is Off" },
			{ { key = "settings_reset", old = "V1.00.1A.20250506.0101.0202", new = "<new>", controller = "10.0.2.10" },
				"Settings reset after update: redo setup" },
			{ { key = "wake_failed" }, "WOL got no answer: check WOL, cable" },
			{ { key = "no_mac" }, "No MAC: remote on, or MAC Override" },
			{ { key = "other_segment" }, "Other subnet: WOL needs a relay" },
			{ { key = "wifi" }, "On Wi-Fi? Wire it for Wake-on-LAN" },
			{ { key = "notifications", controller = "10.0.2.10" }, "Set PJLink remote IP to 10.0.2.10" },
			-- changed 2026-12-03 (section 10.6)
			{ { key = "udp_taken" }, "UDP 4352 held by another driver" },
			{ { key = "several_found", n = 2 }, "2 projectors found: type its IP" },
			{ { key = "flapping", n = 3, time = at(22, 5) }, "3 moves/hour: reserve IP (to 22:05)" },
			{ { key = "follow_failed", address = "10.0.2.161", seen = MAC2 }, "Not followed to 10.0.2.161: no ARP" },
			{ { key = "other_unit", address = "10.0.2.160", seen = MAC2, stored = MAC1 }, "Other LTV at 10.0.2.160: type it" },
			{ { key = "wifi_offer", address = "10.0.2.161", seen = MAC2 }, "Other interface at 10.0.2.161" },
			{ { key = "controller_moved", controller = "10.0.2.10" }, "Controller moved: set remote IP" },
			-- 2.0 (docs/projector-driver-design.md L4, L3)
			-- beta 2's E3 (section 10), shortened by G3: a 1.0 device by its release, a device of 2.0 or later by its id
			{ { key = "also_controlled", device = 1201, package = "awol_projector.c4z", room = "Example Room" },
				"1.0 device 1201 runs it too: clear one" },
			{ { key = "also_controlled", device = 1205, package = "awol_ltv3500.c4z", room = "Example Room" },
				"device 1205 runs it too: clear one" },
			{ { key = "udp_family", device = 1201, package = "awol_projector.c4z" }, "UDP 4352 held by 1.0 device 1201?" },
			{ { key = "udp_family", device = 1205, package = "awol_ltv3500.c4z" }, "UDP 4352 held by device 1205?" },
			-- the way back by its file, as projector/family.lua's proxy_check gives it (a stray `file` is not read); the
			-- release that carries it is the manual's
			{ { key = "wrong_proxy", proxy = "tv", file = "awol_projector.c4z",
				way_back = "awol_projector.c4z from the v1.0 release" },
				"Wrong proxy: use awol_projector.c4z" },
		}
		for _, case in ipairs(items) do
			it(case[1].key, function()
				assert.equal(case[2], texts.attention_item(case[1]))
				assert.equal(case[2], texts.attention({ case[1] }))
				assert.is_true(texts.ATTENTION_KEYS[case[1].key])
				assert.is_string(texts.TITLES[case[1].key], "a title for " .. case[1].key)
			end)
		end

		it("`moved` keeps a clause the caller already worded, and never shows a key", function()
			local text = texts.attention_item({ key = "moved", address = "10.0.2.161", was = "10.0.2.160",
				why = "typed by hand" })
			assert.equal("Now at 10.0.2.161? typed by…", text)
			assert.is_nil(texts.attention_item({ key = "moved", why = "write_refused_again" }):find("_", 1, true))
		end)

		it("has one text for each item of sections 10.3 and 10.6, and no other", function()
			local n = 0
			for _ in pairs(texts.ATTENTION_KEYS) do n = n + 1 end
			local keys, distinct = {}, 0
			for _, case in ipairs(items) do
				if not keys[case[1].key] then distinct = distinct + 1 end
				keys[case[1].key] = true
			end
			assert.equal(distinct, n)
			assert.equal(23, n)
			local titles = 0
			for key in pairs(texts.TITLES) do
				assert.is_true(texts.ATTENTION_KEYS[key], key)
				titles = titles + 1
			end
			assert.equal(n, titles, "a title for each item")
		end)

		it("`moved` says why the candidate was held back, with every clause of section 10.6", function()
			local function why(clause, extra)
				local item = { key = "moved", address = "10.0.2.161", was = "10.0.2.160", why = clause }
				for k, v in pairs(extra or {}) do item[k] = v end
				return texts.attention_item(item)
			end
			local head = "Now at 10.0.2.161? "
			assert.equal(head .. "Follow is Off", why("address_switched_off"))
			assert.equal(head .. "not measured", why("build_not_measured"))
			assert.equal(head .. "changed 21:02", why("pending", { typed = "10.0.2.162", time = at(21, 2) }))
			assert.equal(head .. "outside /24", why("outside"))
			assert.equal(head .. "flapping", why("flapping", { n = 3 }))
			assert.equal(head .. "write refused", why("write_refused"))
			-- docs/follow-enable-design.md §2.4 G-10: two follows in a row ARP did not confirm stopped them for the run
			assert.equal(head .. "ARP failed", why("arp_unconfirmed"))
			-- a clause nobody describes, or none, is a plain one, never the key
			assert.equal(head .. "held back", why("some_new_why"))
			assert.equal(head .. "held back", texts.attention_item({ key = "moved", address = "10.0.2.161" }))
		end)

		it("has a `moved` clause for every clause the address module holds a candidate back with", function()
			-- the literals of address.lua: what A:block returns, what A:offer is given and what a held offer is set to.
			-- `wifi` has an item of its own (wifi_offer); a clause with no text would read "held back"
			local text = source("address.lua")
			local body = assert(text:match("function A:block%(kind%)(.-)\nend\n"), "A:block in address.lua")
			local gates, clauses = {}, {}
			for key in body:gmatch('return "([a-z_]+)"') do gates[#gates + 1] = key end
			for key in text:gmatch('self:offer%(c, "([a-z_]+)"') do clauses[#clauses + 1] = key end
			for key in text:gmatch('held_offer = {[^}]-why = "([a-z_]+)"') do clauses[#clauses + 1] = key end
			assert.same({ "address_switched_off", "build_not_measured", "write_refused", "arp_unconfirmed" }, gates)
			for _, key in ipairs(gates) do
				clauses[#clauses + 1] = key
				-- a gate's key is also a reason (Use This Address passes address_switched_off and write_refused on)
				assert.is_string(texts.REASONS[key], key)
			end
			assert.is_true(#clauses >= 8, "found " .. #clauses)
			for _, key in ipairs(clauses) do
				if key ~= "wifi" then
					assert.not_equal("held back", texts.attention_item({ key = "moved", address = "10.0.2.161", why = key,
						n = 3 }):match("%? (.*)$"), key)
				end
			end
			assert.equal("auto-follow stopped", texts.REASONS.arp_unconfirmed)
		end)

		-- beta 3 (G3): one item is its line; several are named by their titles, a repeat once, as many as fit, then
		-- "+N more"; every line goes to the log (texts.attention_log)
		it("names several items by their titles, drops repeats, and reads None when empty", function()
			assert.equal("None", texts.attention({}))
			assert.equal("None", texts.attention(nil))
			assert.equal(texts.attention_item("hung"), texts.attention({ "hung", "hung" }))
			assert.equal("Projector hung · UDP 4352 held", texts.attention({ "hung", { key = "udp_taken" }, "hung" }))
			-- two items under one title read as the first one's line
			assert.equal(texts.attention_item("udp_taken"),
				texts.attention({ "udp_taken", { key = "udp_family", device = 1201 } }))
			local all = {}
			for key in pairs(texts.ATTENTION_KEYS) do all[#all + 1] = key end
			table.sort(all)
			local row = texts.attention(all)
			assert.truthy(row:find("^Two devices · Another device ") and row:find(" %+%d+ more$"), row)
			assert.is_true(texts.len(row) <= texts.WIDTH, row)
			assert.equal("None", texts.attention_log({}))
			assert.equal(texts.attention_item("hung") .. " | " .. texts.attention_item("udp_taken"),
				texts.attention_log({ "hung", { key = "udp_taken" }, "hung" }))
			assert.equal("Unknown item · Projector hung", texts.attention({ "a_key_nobody_builds", "hung" }))
		end)

		it("a settings reset without a version change says only that the settings look reset", function()
			assert.equal("Settings reset: redo setup",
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
			assert.equal("Blanked by C4 at 21:02", texts.picture({ blanked = true, how = "set", at = at(21, 2) }))
			assert.equal("Blanked by projector",
				texts.picture({ blanked = true, how = "stored" }))
			assert.equal("Shown", texts.picture({ blanked = false, how = "stored" }))
			assert.equal("Not read", texts.picture({}))
		end)

		it("Picture, the laser state last known across a mute code (V52)", function()
			assert.equal("Blanked by C4 at 21:02 (last known)",
				texts.picture({ blanked = true, how = "set", at = at(21, 2), last_known = true }))
			assert.equal("Blanked by projector (last known)",
				texts.picture({ blanked = true, how = "stored", last_known = true }))
			assert.equal("Shown (set 21:02; last known)",
				texts.picture({ blanked = false, how = "set", at = at(21, 2), last_known = true }))
			assert.equal("Shown (last known)", texts.picture({ blanked = false, how = "stored", last_known = true }))
			-- only a true last_known says so; the rest of the state is read as before
			assert.equal("Blanked by C4 at 21:02", texts.picture({ blanked = true, how = "set", at = at(21, 2),
				last_known = false }))
			assert.equal("Shown (set 21:02)", texts.picture({ blanked = false, how = "set", at = at(21, 2),
				last_known = "yes" }))
			assert.equal("Not read", texts.picture({ last_known = true }))
		end)

		it("Control Ports", function()
			local now = 1000000
			-- beta 3 (G3): a word for each port, the time of the last datagram after the UDP word
			assert.equal("PJLink ok, 4660 ok, UDP listen",
				texts.ports({ pjlink = { state = "ok" }, k01 = { state = "ok" },
					udp = { bound = true, last = { at = now - 60000, epoch = at(21, 2) } }, now = now, epoch = at(21, 3) }))
			assert.equal("PJLink ok, 4660 ok, UDP listen",
				texts.ports({ pjlink = { state = "ok" }, k01 = { state = "ok" },
					udp = { bound = true, last = { at = now - 60000 } }, now = now, epoch = at(21, 3) }))
			assert.equal("PJLink busy, 4660 ok, UDP listen",
				texts.ports({ pjlink = { state = "busy", since = now - 28000 }, k01 = { state = "ok" }, udp = { bound = true },
					now = now }))
			assert.equal("PJLink off, 4660 ok, UDP taken",
				texts.ports({ pjlink = { state = "off" }, k01 = { state = "ok" }, udp = { bound = false, err = "in use" } }))
			assert.equal("PJLink pw set, 4660 silent, UDP off",
				texts.ports({ pjlink = { state = "auth_required" }, k01 = { state = "silent" },
					udp = { bound = false, err = "switched off" } }))
			assert.equal("PJLink untried, 4660 untried, UDP off", texts.ports({}))
			assert.equal("PJLink bad pw, 4660 mute, UDP none",
				texts.ports({ pjlink = { state = "auth_rejected" }, k01 = { state = "mute" }, udp = { bound = false } }))
		end)

		it("Projector", function()
			assert.equal("LTV-3500Pro · fw 20250506 · AWOL",
				texts.projector({ model = "LTV-3500Pro", sver = "V1.00.1A.20250506.0101.0202", name = "AWOL" }))
			assert.equal("LTV-3500Pro", texts.projector({ model = "LTV-3500Pro" }))
			-- beta 3 (G3): the model and the firmware cut to 16 and 20 characters, the name to what is left of the
			-- field, in characters and in width
			assert.equal("LTV-3500Pro · fw 20250506 · A Very L…",
				texts.projector({ model = "LTV-3500Pro", sver = "V1.00.1A.20250506", name = "A Very Long Name Indeed" }))
			assert.equal("Not read yet", texts.projector(nil))
		end)

		it("MAC Address", function()
			assert.equal("00:00:5e:00:53:01 ARP 2026-12-03",
				texts.mac({ mac = MAC1, how = "arp", at = at(12, 0) }))
			assert.equal("00:00:5e:00:53:01 typed", texts.mac({ mac = MAC1, how = "override" }))
			assert.equal("00:00:5e:00:53:01 project", texts.mac({ mac = MAC1, how = "project" }))
			assert.equal("…:53:01 vs ARP …:53:02, own …:53:02",
				texts.mac({ verdict = "mismatch", stored = MAC1, mac = MAC1, arp = MAC2, reported = MAC2 }))
			assert.equal("Not known yet", texts.mac({}))
		end)

		it("Found Projectors", function()
			-- beta 3 (G3): one answer whole, its MAC with it; several as their addresses and a word each
			assert.equal("10.0.2.160 00:00:5e:00:53:01 this",
				texts.found({ { ip = "10.0.2.160", mac = MAC1, this = true } }))
			assert.equal("10.0.2.160 (this) · 10.0.2.162",
				texts.found({ { ip = "10.0.2.160", mac = MAC1, this = true }, { ip = "10.0.2.162", mac = MAC2 } }))
			assert.equal("No answers in 5 s", texts.found({}, 5000))
		end)

		it("Inputs", function()
			-- beta 3 (G3): the inputs with a device first, then the free ones in one list
			assert.equal("HDMI 1: AV Receiver · 3 free",
				texts.inputs({ { name = "HDMI 1", bound = "AV Receiver" }, { name = "HDMI 2" }, { name = "HDMI 3", bound = "" },
					{ name = "AV In" } }))
			assert.equal("Nothing bound (4 free)",
				texts.inputs({ { name = "HDMI 1" }, { name = "HDMI 2" }, { name = "HDMI 3" }, { name = "AV In" } }))
			-- the device names share what the rest leaves, in characters and in width; the shortest keep their whole
			-- name
			assert.equal("H1: App… · H2: A… · H3: Xb… · AV: V…",
				texts.inputs({ { name = "HDMI 1", bound = "Apple TV Example Room" }, { name = "HDMI 2", bound = "AV Receiver X1" },
					{ name = "HDMI 3", bound = "Xbox" }, { name = "AV In", bound = "VCR" } }))
			-- names in capitals are wider: they are cut shorter, and the row still fits the field (row_width_spec)
			local caps = texts.inputs({ { name = "HDMI 1" }, { name = "HDMI 2", bound = "AV RECEIVER WMX-9900 HDMI MAIN" },
				{ name = "HDMI 3" }, { name = "AV In" } })
			assert.equal("HDMI 2: AV RECEIVER WMX-… · 3 free", caps)
			assert.is_true(texts.fits(caps))
			assert.equal("HDMI 2: An Audio Video Recei… · 3 free",
				texts.inputs({ { name = "HDMI 1" }, { name = "HDMI 2", bound = "An Audio Video Receiver In The Theater" },
					{ name = "HDMI 3" }, { name = "AV In" } }))
		end)

		it("Driver Version", function()
			assert.equal("41", texts.driver_version(41))
			assert.equal("41-dev", texts.driver_version("41-dev", true))
			assert.equal("41: needs OS 3.3.0+", texts.driver_version("41", false))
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

	describe("Status of the 2026-12-03 amendments (section 10.6)", function()
		local ip = "10.0.2.160"
		local function find(f)
			return texts.status({ find = f })
		end

		-- beta 3 (G3): each fits Composer's field; why a projector answers only while on with PJLink switched on, and
		-- where Found Projectors lists the answers, is the manual's
		it("a device with no address that is armed says what the search found", function()
			assert.equal("No address: searching the network", find({ kind = "looking" }))
			assert.equal("None found 21:02; next search 21:17",
				find({ kind = "none_found", at = at(21, 2), next_at = at(21, 17) }))
			assert.equal("None found; searching later", find({ kind = "none_found" }))
			assert.equal("10.0.2.160 busy; retry 21:05",
				find({ kind = "unchecked", address = ip, status = "busy", next_at = at(21, 5) }))
			assert.equal("10.0.2.160 silent; retry 21:05",
				find({ kind = "unchecked", address = ip, status = "unreachable", next_at = at(21, 5) }))
			assert.equal("10.0.2.160 not PJLink; retry later",
				find({ kind = "unchecked", address = ip, status = "not_pjlink" }))
			assert.equal("10.0.2.160 capped; retry 22:05",
				find({ kind = "capped", address = ip, next_at = at(22, 5) }))
			assert.equal("10.0.2.162 has a password: type it",
				find({ kind = "password", address = "10.0.2.162" }))
			assert.equal("2 projectors found: type its IP", find({ kind = "several", n = 2 }))
			assert.equal("Used by device 1204 (Example Room)",
				find({ kind = "claimed", device = 1204, room = "Example Room" }))
		end)

		it("a count that is not one, and a device that is not an id, are not shown", function()
			local several = "Several projectors found: type its IP"
			for _, n in ipairs({ 0 / 0, math.huge, -math.huge, -1, 0, 1, "many", 10000 }) do
				assert.equal(several, find({ kind = "several", n = n }), tostring(n))
			end
			assert.equal("3 projectors found: type its IP", find({ kind = "several", n = "3" }))
			local other = "Used by another device"
			assert.equal(other, find({ kind = "claimed" }))
			assert.equal(other, find({ kind = "claimed", device = "Example Room" }))
			assert.equal(other, find({ kind = "claimed", device = 0 / 0 }))
			assert.equal(other, find({ kind = "claimed", device = {} }))
			assert.equal(other .. " (Example Room)", find({ kind = "claimed", device = {}, room = "Example Room" }))
			assert.equal(other, find({ kind = "claimed", room = "" }))
			assert.equal(other, find({ kind = "claimed", room = {} }))
			assert.equal("Used by device 1204", find({ kind = "claimed", device = "1204" }))
		end)

		it("one eligible projector that is not taken by itself says what to do, and the log says why", function()
			-- H4: the action in the row; why it was not taken by itself in the log (texts.status_log)
			local function find_of(key)
				return { kind = "not_picked", address = ip, model = "LTV-3500Pro", why = key, version = "4.0.1" }
			end
			for _, key in ipairs({ "other_devices", "build_not_measured", "adopt_off", "password", "devices_unknown",
				"unresolved", "write_refused", "arp_unconfirmed", "some_new_gate" }) do
				assert.equal("10.0.2.160: Use This Address", find(find_of(key)), key)
			end
			local function why(key)
				return texts.status_log({ find = find_of(key) }):match("not taken by itself: (.*)$")
			end
			assert.equal("other devices", why("other_devices"))
			-- automatic address finding is off on this controller software until it has been checked here
			assert.equal("not on this OS", why("build_not_measured"))
			assert.equal("not on this OS", why("adopt_off"))
			assert.equal("password seen", why("password"))
			assert.equal("devices unread", why("devices_unknown"))
			assert.equal("unchecked", why("unresolved"))
			assert.equal("write refused", why("write_refused"))
			-- follow-enable G-10: two follows in a row ARP did not confirm, not the controller's software
			assert.equal("ARP failed", why("arp_unconfirmed"))
			-- no key, a key nobody describes: the gate that is off, never the key
			assert.equal("not on this OS", why(nil))
			assert.equal("not on this OS", why("some_new_gate"))
		end)

		it("a typed MAC Address Override that nothing answered says so in the contract's words", function()
			-- address-follow DS5 and 6.3
			assert.equal("No projector with MAC …:53:01 seen", find({ kind = "override_missing", mac = MAC1 }))
			assert.equal("No projector with MAC … seen", find({ kind = "override_missing" }))
		end)

		it("the one found projector that is not eligible says what it is", function()
			assert.equal("10.0.2.162: LTV-2500, type IP", find({ kind = "not_eligible",
				address = "10.0.2.162", class = "other_model", model = "LTV-2500" }))
			assert.equal("10.0.2.162: an unnamed LTV, type IP", find({ kind = "not_eligible",
				address = "10.0.2.162", class = "other_model" }))
			assert.equal("10.0.2.162: not an AWOL LTV, type IP", find({ kind = "not_eligible",
				address = "10.0.2.162", class = "not_ltv" }))
			assert.equal("10.0.2.162: other unit, type IP", find({ kind = "not_eligible",
				address = "10.0.2.162", class = "other_unit" }))
			assert.equal("10.0.2.162: other subnet, type IP", find({ kind = "not_eligible",
				address = "10.0.2.162", class = "outside" }))
		end)

		it("nothing can be heard, stopped, and the switch Off", function()
			assert.equal("No address: type it (UDP 4352 held)", find({ kind = "no_listener" }))
			-- beta 2's E4 (section 10): another device of the family is in the project, its address read or not;
			-- Attention's udp_family names it, hedged, since another driver may hold the port all the same
			assert.equal("No address: type it (see Attention)",
				find({ kind = "no_listener", family = true }))
			assert.equal("No address: Connections ▸ Network", find({ kind = "stopped" }))
			assert.equal("No address: Connections ▸ Network", find(nil))
			assert.equal("No address: Connections ▸ Network",
				texts.status({ address = "", find = { kind = "something_new" } }))
		end)

		it("a follow under way, and a changed address waiting", function()
			assert.equal("Moving to 10.0.2.161, checking",
				texts.status({ address = "10.0.2.160", following = "10.0.2.161", power = "ON" }))
			-- changed on the Network page: not moved automatically until the projector answers there
			assert.equal("Not answering since 14:02; IP changed",
				texts.status({ address = ip, power = "UNREACHABLE", since = at(14, 2), changed_at = at(21, 2) }))
			assert.equal("Not answering since 14:02",
				texts.status({ address = ip, power = "UNREACHABLE", since = at(14, 2) }))
			-- a follow that names no address (a flag, not the address)
			assert.equal("Moving to new address, checking",
				texts.status({ address = ip, following = true, power = "ON" }))
			-- the pending clause belongs to Not Answering alone
			assert.equal("On, HDMI 1", texts.status({ address = ip, power = "ON", input = HDMI1, changed_at = at(21, 2) }))
			assert.equal("Off since 21:14", texts.status({ address = ip, power = "OFF", since = at(21, 14),
				changed_at = at(21, 2) }))
			assert.equal("Not answering since 14:02; IP changed", texts.status({ address = ip,
				power = "UNREACHABLE", since = at(14, 2), changed_at = "nonsense" }))
		end)

		-- H4 (docs/projector-driver-design.md §12): the moment Control4 is told moved to Power-On Timing and the log
		it("a held ON keeps the row short; the log names the clock time Control4 will be told", function()
			local told = at(21, 2, 3, 18)
			assert.equal("Projector starting (12 s)",
				texts.status({ address = ip, power = "BOOTING", elapsed_ms = 12000, report_at = told }))
			assert.equal("On, Android home",
				texts.status({ address = ip, power = "ON", input = "android", report_at = told }))
			assert.equal("On, HDMI 1 (PJLink busy)",
				texts.status({ address = ip, power = "ON", input = HDMI1, pjlink = "busy", report_at = told }))
			assert.equal("Waking the projector (35 s)", texts.status({ address = ip, power = "WAKING",
				elapsed_ms = 35400, report_at = told }))
			assert.equal("Turning off (8 s)", texts.status({ address = ip, power = "SHUTTING_DOWN", elapsed_ms = 8000,
				report_at = told }))
			assert.equal("On, HDMI 1", texts.status({ address = ip, power = "ON", input = HDMI1, report_at = "nonsense" }))
			assert.equal("Control4 told 21:02:18", texts.told_suffix(told))
			assert.is_nil(texts.told_suffix(nil))
			assert.equal("Status: Projector starting (12 s); address 10.0.2.160; Control4 told 21:02:18",
				texts.status_log({ address = ip, power = "BOOTING", elapsed_ms = 12000, report_at = told }))
		end)

		it("takes the first case that applies", function()
			assert.equal("Needs OS 3.3.0 or later", texts.status({ os_old = true, find = { kind = "looking" } }))
			assert.equal("No address: searching the network",
				texts.status({ find = { kind = "looking" }, following = "10.0.2.161", held = true }))
			assert.equal("Moving to 10.0.2.161, checking",
				texts.status({ address = ip, following = "10.0.2.161", held = true, power = "ON" }))
		end)
	end)

	describe("Last Action of the 2026-12-03 amendments (section 10.6)", function()
		local function la(record)
			return texts.last_action(record)
		end

		it("a landed On that waited names the Power On Delay", function()
			assert.equal("21:02 On: landed in 48 s, HDMI 2",
				la({ cmd = "on", result = "landed", reason = "ready", ms = 48000, at = at(21, 2),
					detail = { input = "HDMI 2", report_s = 20 } }))
			assert.equal("21:02 On: landed in 48 s, told +5 s",
				la({ cmd = "on", result = "landed", ms = 48000, at = at(21, 2), detail = { report_s = 5 } }))
			assert.equal("21:02 On: landed in 48 s, HDMI 2",
				la({ cmd = "on", result = "landed", ms = 48000, at = at(21, 2), detail = { input = "HDMI 2", report_s = 0 } }))
			assert.equal("21:02 On: landed in 48 s", la({ cmd = "on", result = "landed", ms = 48000, at = at(21, 2) }))
		end)

		-- not switched back; why (its Default Source, or someone's remote) is the manual's
		it("an input that did not stay says what it switched to", function()
			assert.equal("21:02 On: HDMI 2 not kept, now Android",
				la({ cmd = "on", result = "failed", reason = "input_reverted", at = at(21, 2),
					detail = { input = "HDMI 2", reverted = "android" } }))
			assert.equal("21:02 On: HDMI 2 not kept, now other",
				la({ cmd = "on", result = "failed", reason = "input_reverted", at = at(21, 2),
					detail = { input = "HDMI 2", reverted = "other" } }))
			assert.equal("21:02 On: HDMI 2 not kept, now HDMI 3",
				la({ cmd = "on", result = "failed", reason = "input_reverted", at = at(21, 2),
					detail = { input = "HDMI 2", input_detail = { reverted = "HDMI 3" } } }))
		end)

		it("an input_reverted reason on an On that did not fail still ends in a sentence", function()
			assert.equal("21:02 On, HDMI 1: input did not stay",
				la({ cmd = "on", result = "accepted", reason = "input_reverted", ms = 41000, at = at(21, 2),
					detail = { input = "HDMI 1" } }))
			assert.equal("21:02 On: landed in 41 s, HDMI 1",
				la({ cmd = "on", result = "landed", reason = "input_reverted", ms = 41000, at = at(21, 2),
					detail = { input = "HDMI 1" } }))
			assert.equal("21:02 On: input did not stay",
				la({ cmd = "on", result = "refused", reason = "input_reverted", at = at(21, 2) }))
		end)

		it("a number that is not a count is not shown: nan, infinity and the absurd read as none", function()
			local nan, inf = 0 / 0, math.huge
			-- the sets made, with the older `tries` as the second choice
			local function sets(d)
				return la({ cmd = "input", what = "HDMI 2", result = "failed", reason = "input_not_confirmed", detail = d,
					at = at(21, 5) })
			end
			local none = "21:05 HDMI 2: unconfirmed"
			assert.equal(none, sets({ sets = nan }))
			assert.equal(none, sets({ sets = inf }))
			assert.equal(none, sets({ sets = -inf }))
			assert.equal(none, sets({ sets = 0 }))
			assert.equal(none, sets({ sets = 1e10 }))
			assert.equal(none, sets({ tries = nan }))
			assert.equal("21:05 HDMI 2: unconfirmed, 3 tries", sets({ sets = nan, tries = 3 }))
			assert.equal("21:05 HDMI 2: unconfirmed, 1 try", sets({ sets = 1.5 }))
			-- the steps of a volume run
			assert.equal("21:07 Vol up: 0 steps accepted", la({ cmd = "volume", what = "up", result = "accepted",
				detail = { steps = nan }, at = at(21, 7) }))
			assert.equal("21:07 Vol up: PJLink in use", la({ cmd = "volume", what = "up",
				result = "failed", reason = "pjlink_held", detail = { steps = inf }, at = at(21, 7) }))
			assert.equal("21:07 Vol up: 3 steps accepted", la({ cmd = "volume", what = "up", result = "accepted",
				detail = { steps = 3.7 }, at = at(21, 7) }))
			-- the Power On Delay a landed On waited for
			for _, secs in ipairs({ nan, inf, -5, 0, 1e10 }) do
				assert.equal("21:02 On: landed in 48 s", la({ cmd = "on", result = "landed", ms = 48000, at = at(21, 2),
					detail = { report_s = secs } }), tostring(secs))
			end
			assert.equal("21:02 On: landed in 48 s, told +120 s",
				la({ cmd = "on", result = "landed", ms = 48000, at = at(21, 2), detail = { report_s = 120 } }))
			-- held key presses and the answers Find Projector counted
			assert.equal("21:08 Hold Down: 0 sent, released", la({ cmd = "key", what = "down",
				result = "accepted", detail = { hold = true, presses = nan, ended = "released" }, at = at(21, 8) }))
			assert.equal("21:10 Find: no answers in 5 s", la({ cmd = "action", what = "Find Projector",
				result = "landed", detail = { count = nan }, at = at(21, 10) }))
			assert.equal("21:10 Find: no answers in 5 s", la({ cmd = "action", what = "Find Projector",
				result = "landed", detail = { count = inf }, at = at(21, 10) }))
		end)

		it("a failed input counts the sets made, up to 12", function()
			assert.equal("21:02 On: HDMI 1 unconfirmed, 12 tries",
				la({ cmd = "on", result = "failed", reason = "input_not_confirmed", at = at(21, 2),
					detail = { input = "HDMI 1", sets = 12, seen = "other" } }))
			assert.equal("21:02 On: HDMI 1 unconfirmed, 1 try",
				la({ cmd = "on", result = "failed", reason = "input_failed", at = at(21, 2),
					detail = { input = "HDMI 1", input_detail = { reason = "input_not_confirmed", sets = 1, seen = "android" } } }))
			assert.equal("21:05 HDMI 2: unconfirmed, 12 tries",
				la({ cmd = "input", what = "HDMI 2", result = "failed", reason = "input_not_confirmed",
					detail = { sets = 12, seen = "android" }, at = at(21, 5) }))
			assert.equal("21:05 HDMI 2: unconfirmed, 2 tries",
				la({ cmd = "input", what = "HDMI 2", result = "failed", reason = "input_not_confirmed",
					detail = { sets = 2, seen = "HDMI 3" }, at = at(21, 5) }))
			assert.equal("21:05 HDMI 2: unconfirmed",
				la({ cmd = "input", what = "HDMI 2", result = "failed", reason = "input_not_confirmed", at = at(21, 5) }))
		end)

		-- beta 3 (G3): what each means is the manual's (its Last Action table); the log line of each record says it in
		-- full (projector/address.lua)
		it("the six address records", function()
			assert.equal("21:02 Found at 10.0.2.160, …:53:01", la({ cmd = "address",
				from = "driver", what = "adopted", address = "10.0.2.160", mac = MAC1, at = at(21, 2) }))
			assert.equal("21:02 Followed to 10.0.2.161",
				la({ cmd = "address", from = "driver", what = "followed", address = "10.0.2.161", was = "10.0.2.160",
					mac = MAC1, at = at(21, 2) }))
			assert.equal("21:02 Kept 10.0.2.160 (no ARP)", la({ cmd = "address", from = "driver",
				what = "undone", address = "10.0.2.161", was = "10.0.2.160", mac = MAC1, at = at(21, 2) }))
			assert.equal("21:02 Address now 10.0.2.162",
				la({ cmd = "address", from = "driver", what = "edit", address = "10.0.2.162", was = "10.0.2.160",
					at = at(21, 2) }))
			assert.equal("21:02 New address; forgot …:53:01", la({ cmd = "address", from = "driver",
				what = "forgotten", address = "10.0.2.161", mac = MAC1, was = "10.0.2.160", at = at(21, 2) }))
			assert.equal("21:02 Wrote 10.0.2.161 again", la({ cmd = "address", from = "driver",
				what = "reapplied", address = "10.0.2.161", was = "10.0.2.160", mac = MAC1, at = at(21, 2) }))
			assert.equal("21:02 Address: something new", la({ cmd = "address", what = "something new", at = at(21, 2) }))
		end)

		it("describes every kind of address record the address module writes", function()
			-- the `what` of each `self:record("<what>"` of address.lua: one that no text describes would show Composer
			-- the raw key as "Address: <key>"
			local seen, n = {}, 0
			for what in source("address.lua"):gmatch('self:record%("([%w_]+)"') do
				if not seen[what] then
					seen[what] = true
					n = n + 1
					assert.not_equal("21:02 Address: " .. what, la({ cmd = "address", from = "driver", what = what,
						address = "10.0.2.161", was = "10.0.2.160", mac = MAC1, at = at(21, 2) }), what)
				end
			end
			assert.is_true(n >= 6, "found " .. n .. " kinds of address record")
			for _, what in ipairs({ "adopted", "followed", "undone", "edit", "forgotten", "reapplied" }) do
				assert.is_true(seen[what], what .. " is no longer written by address.lua")
			end
		end)

		-- an action has nothing to land: a reason after its name says it was not done
		it("Use This Address, an action's counted record", function()
			local function use(result, reason, detail)
				return la({ cmd = "action", what = "Use This Address", result = result, reason = reason, detail = detail,
					at = at(21, 2) })
			end
			assert.equal("21:02 Use Address: 10.0.2.161",
				use("landed", nil, { address = "10.0.2.161", was = "10.0.2.160" }))
			assert.equal("21:02 Use Address: 10.0.2.161", use("landed", nil, { address = "10.0.2.161" }))
			assert.equal("21:02 Use Address: run Find Projector", use("refused", "nothing_to_use"))
			assert.equal("21:02 Use Address: other unit: type IP", use("refused", "other_mac"))
			assert.equal("21:02 Use Address: device 1204 has it", use("refused", "claimed", { device = 1204 }))
			assert.equal("21:02 Use Address: another device's", use("refused", "claimed"))
			assert.equal("21:02 Use Address: stale: Find again", use("refused", "offer_stale"))
			assert.equal("21:02 Use Address: address not set", use("failed", "write_refused"))
		end)

		it("Use This Address reads a record it was not built for as plainly as it can", function()
			local function use(result, reason, detail)
				return la({ cmd = "action", what = "Use This Address", result = result, reason = reason, detail = detail,
					at = at(21, 2) })
			end
			-- an outcome the action does not write today: the generic action line, never an error
			assert.equal("21:02 Use Address: accepted", use("accepted"))
			assert.equal("21:02 Use Address: superseded", use("superseded"))
			assert.equal("21:02 Use Address: not done", use("refused"))
			assert.equal("21:02 Use Address: not done", use("failed"))
			assert.equal("21:02 Use Address: unknown reason", use("failed", "some_new_reason"))
			assert.equal("21:02 Use Address: new address", use("landed"))
			-- a device that is not an id names no device
			assert.equal("21:02 Use Address: another device's",
				use("refused", "claimed", { device = "Example Room" }))
			assert.equal("21:02 Use Address: another device's", use("refused", "claimed", { device = 0 / 0 }))
			assert.equal("21:02 Use Address: device 1204 has it", use("refused", "claimed", { device = "1204" }))
		end)

		it("Find Projector reads the answers it counted, the dropped ones included", function()
			assert.equal("21:10 Find: 3 answers", la({ cmd = "action", what = "Find Projector", result = "landed",
				detail = { count = 3, more = 1, pending = 0 }, at = at(21, 10) }))
		end)

		it("a Toggle of the laser from a state not known is not sent", function()
			assert.equal("21:07 Blank Toggle: pick On or Off",
				la({ cmd = "blank", what = "Toggle", result = "refused", reason = "blank_unknown", detail = { toggle = true },
					at = at(21, 7) }))
		end)

		it("volume and mute, in the audio frame", function()
			assert.equal("21:07 Vol up: 7 steps accepted", la({ cmd = "volume", what = "up", result = "accepted",
				detail = { steps = 7, failed = 0, refused = 0 }, at = at(21, 7) }))
			assert.equal("21:07 Vol down: 1 step accepted", la({ cmd = "volume", what = "down", result = "accepted",
				detail = { steps = 1 }, at = at(21, 7) }))
			assert.equal("21:07 Vol up: 8 steps accepted", la({ cmd = "volume", what = "up", result = "accepted",
				detail = { steps = 8, ramp = true, ended = "cap", cap = "steps" }, at = at(21, 7) }))
			assert.equal("21:07 Vol up: projector is off", la({ cmd = "volume", what = "up",
				result = "refused", reason = "projector_off", detail = { steps = 0, refused = 1 }, at = at(21, 7) }))
			assert.equal("21:07 Vol down: key still pending", la({ cmd = "volume", what = "down",
				result = "refused", reason = "key_in_flight", detail = { steps = 0 }, at = at(21, 7) }))
			-- it may have been pressed, so it is never repeated (the manual says so)
			assert.equal("21:07 Vol up: no reply; no resend", la({ cmd = "volume",
				what = "up", result = "failed", reason = "no_reply", detail = { steps = 0 }, at = at(21, 7) }))
			-- the reason of a run that stopped part way is in the log line (its key)
			assert.equal("21:07 Vol up: failed after 3",
				la({ cmd = "volume", what = "up", result = "failed", reason = "pjlink_held", detail = { steps = 3 },
					at = at(21, 7) }))
			assert.equal("21:02 Mute on: stored, sound not read",
				la({ cmd = "mute", what = "On", result = "accepted", detail = { stored = "On", code = "21" }, at = at(21, 2) }))
			assert.equal("21:02 Mute off: stored, sound not read",
				la({ cmd = "mute", what = "Off", result = "accepted", detail = { stored = "Off", code = "20" },
					at = at(21, 2) }))
			assert.equal("21:02 Mute toggle: sent, unconfirmed",
				la({ cmd = "mute", what = "Toggle", result = "accepted", detail = {}, at = at(21, 2) }))
			assert.equal("21:02 Mute on: not read back",
				la({ cmd = "mute", what = "On", result = "accepted", reason = "not_read", detail = {}, at = at(21, 2) }))
			assert.equal("21:02 Mute on: projector is off",
				la({ cmd = "mute", what = "On", result = "refused", reason = "projector_off", at = at(21, 2) }))
			assert.equal("21:02 Mute on: other value stored",
				la({ cmd = "mute", what = "On", result = "failed", reason = "stored_other", detail = { stored = "20" },
					at = at(21, 2) }))
			assert.equal("21:02 Mute on: no reply",
				la({ cmd = "mute", what = "On", result = "failed", reason = "no_reply", at = at(21, 2) }))
			assert.equal("21:02 Mute toggle: no reply; no resend",
				la({ cmd = "mute", what = "Toggle", result = "failed", reason = "no_reply", at = at(21, 2) }))
			assert.equal("21:02 Mute on: replaced by newer",
				la({ cmd = "mute", what = "On", result = "superseded", at = at(21, 2) }))
			assert.equal("21:09 Unsupported: only volume steps",
				la({ cmd = "unsupported", what = "SET_VOLUME_LEVEL", result = "refused", reason = "steps_only", at = at(21, 9) }))
		end)

		it("the `volume` reason stays until the audio frame ships", function()
			assert.equal("21:09 Unsupported: volume: receiver's",
				la({ cmd = "unsupported", what = "PULSE_VOL_UP", result = "refused", reason = "volume", at = at(21, 9) }))
		end)
	end)

	describe("reason keys of section 3.14", function()
		-- beta 3 (G3): each phrase fits the room every frame leaves for it (texts.PHRASE_MAX); the manual's table of
		-- reasons says what each means and what to do
		it("has a phrase for each new key, and the old ones stay", function()
			local want = {
				input_reverted = "input did not stay",
				blank_unknown = "pick On or Off",
				nothing_to_use = "run Find Projector",
				offer_stale = "stale: Find again",
				other_mac = "other unit: type IP",
				claimed = "another device's",
				address_switched_off = "Follow Address Off",
				build_not_measured = "no auto-follow here",
				write_refused = "address not set",
				use_no_result = "no result in time",
				steps_only = "only volume steps",
				unverified = "not verified yet",
				volume = "volume: receiver's",
			}
			for key, phrase in pairs(want) do
				assert.equal(phrase, texts.REASONS[key], key)
			end
		end)

		it("makes a refusal for a fault fire the event, and a rule not", function()
			assert.is_true(texts.FAULTS.unverified)
			assert.is_nil(texts.FAULTS.blank_unknown)
			assert.is_nil(texts.FAULTS.steps_only)
			assert.is_nil(texts.FAULTS.projector_off)
		end)
	end)

	describe("Power-On Timing (power-timing section 6, section 10.6)", function()
		local function stages(...)
			local out = {}
			for _, pair in ipairs({ ... }) do out[#out + 1] = { name = pair[1], ms = pair[2] } end
			return out
		end
		local FULL = { { "wake", 0 }, { "up", 8000 }, { "pjlink", 9000 }, { "ready", 13000 }, { "input_landed", 16000 },
			{ "told", 18000 }, { "tvapp", 19000 } }

		it("says nothing was seen until a boot is watched", function()
			assert.equal("No power-on seen yet", texts.TIMING_NONE)
		end)

		-- beta 3 (G3): as many stages as fit, kept in the order answer, ready, the input, told, TV app, PJLink and shown in
		-- time order; the debug log has them all with their milliseconds
		it("lists the stages reached, in time order, from the Wake-on-LAN", function()
			assert.equal("21:02 C4 up 8s told 18s HDMI 2 16s", texts.timing_row(stages(unpack(FULL)),
				"wake", at(21, 2), { input = "HDMI 2", input_result = "landed" }))
			assert.equal("21:02 C4 up 8s told 18s", texts.timing_row(stages({ "wake", 0 },
				{ "up", 8000 }, { "pjlink", 9000 }, { "ready", 13000 }, { "told", 18000 }), "wake", at(21, 2), {}))
			assert.equal("21:02 C4 up 8s", texts.timing_row(stages({ "wake", 0 }, { "up", 8000 }), "wake", at(21, 2),
				{}))
			assert.equal("21:02 C4 no answer yet", texts.timing_row(stages({ "wake", 0 }), "wake", at(21, 2)))
			assert.equal("21:02 C4 no answer yet", texts.timing_row({}, "wake", at(21, 2)))
			assert.equal("21:02 C4 up 0s", texts.timing_row(stages({ "up", 400 }), "wake", at(21, 2)))
		end)

		it("says so when a stage did not come", function()
			-- the input's note ranks above the moment Control4 was told, which no longer fits
			assert.equal("21:02 C4 up 8s told 18s HDMI 2 failed",
				texts.timing_row(stages({ "wake", 0 }, { "up", 8000 }, { "pjlink", 9000 }, { "ready", 13000 },
				{ "told", 18000 }), "wake", at(21, 2), { input = "HDMI 2", input_result = "accepted" }))
			assert.equal("21:02 C4 up 8s ready 13s", texts.timing_row(stages({ "wake", 0 },
				{ "up", 8000 }, { "ready", 13000 }), "wake", at(21, 2), { input_result = "landed" }))
		end)

		it("says when the input came and then went", function()
			assert.equal("21:02 C4 up 8s told 18s HDMI 2 undone",
				texts.timing_row(stages(unpack(FULL)), "wake", at(21, 2),
					{ input = "HDMI 2", input_result = "landed", reverted = "android" }))
			assert.equal("21:02 C4 HDMI 2 undone", texts.timing_row(stages({ "input_landed",
				16000 }), "wake", at(21, 2), { input = "HDMI 2", input_result = "landed", reverted = "other" }))
		end)

		it("reads a kind it does not know as a Wake-on-LAN, and needs no info", function()
			local up = stages({ "up", 8000 })
			assert.equal("21:02 C4 up 8s", texts.timing_row(up, "mystery", at(21, 2)))
			assert.equal("21:02 C4 up 8s", texts.timing_row(up, nil, at(21, 2), nil))
		end)

		it("notes a stage that did not come only once the input step has ended, and drops the note when it does", function()
			local early = { { "wake", 0 }, { "up", 8000 }, { "ready", 13000 } }
			local with_tvapp = { { "wake", 0 }, { "up", 8000 }, { "ready", 13000 }, { "tvapp", 40000 } }
			-- no input step (an outside boot, an On with no input): no notes, whatever came
			assert.equal("21:02 C4 up 8s ready 13s", texts.timing_row(stages(unpack(early)), "wake", at(21, 2), {}))
			-- the step ended and the TV app has not been seen yet; the row is written again when it is
			assert.equal("21:02 C4 up 8s ready 13s HDMI 2 failed",
				texts.timing_row(stages(unpack(early)), "wake", at(21, 2), { input = "HDMI 2", input_result = "failed" }))
			assert.equal("21:02 C4 up 8s ready 13s",
				texts.timing_row(stages(unpack(early)), "wake", at(21, 2), { input_result = "failed" }))
			assert.equal("21:02 C4 up 8s ready 13s",
				texts.timing_row(stages(unpack(with_tvapp)), "wake", at(21, 2), {}))
		end)

		it("reads a boot the driver did not start from the first answer, with no input stage", function()
			assert.equal("19:02 ext told 1s", texts.timing_row(stages({ "pjlink",
				1000 }, { "told", 1000 }, { "ready", 6000 }), "first_answer", at(19, 2), {}))
		end)
	end)

	describe("the other rows of section 10.6", function()
		it("Projector Address", function()
			assert.equal("10.0.2.160", texts.address_row({ address = "10.0.2.160" }))
			assert.equal("10.0.2.160 (not followed)", texts.address_row({ address = "10.0.2.160", pending = true }))
			assert.equal("none", texts.address_row({}))
			assert.equal("none", texts.address_row({ address = "" }))
			assert.equal("none (stopped)", texts.address_row({ stopped = true }))
			assert.equal("none", texts.address_row(nil))
		end)

		it("Projector Address is the text address.lua writes to its row, in each of its states", function()
			-- address.lua builds the same row itself (A:row_text) and parses it back (A:from_row): the two are one text
			local address = require("projector.address")
			local a = address.new({ store = {}, config = {}, timer = function() end, now = function() return 0 end,
				get = function() end })
			local function written(known, ever, pending)
				a.known, a.rec = known, { ever = ever, pending = pending }
				return a:row_text()
			end
			assert.equal(texts.address_row({ address = "10.0.2.160" }), written("10.0.2.160"))
			-- H4 renames the pending state "(not followed)": address.lua writes the same words (and reads back both forms)
			assert.equal("10.0.2.160 (not followed)", written("10.0.2.160", true, { address = "10.0.2.160", at = 0 }))
			assert.equal(texts.address_row({ address = "10.0.2.160", pending = true }),
				written("10.0.2.160", true, { address = "10.0.2.160", at = 0 }))
			assert.is_true(#written("255.255.255.255", true, { address = "255.255.255.255", at = 0 }) <= 40,
				"the widest IPv4 address fits WIDTH")
			assert.equal(texts.address_row({}), written(nil))
			assert.equal(texts.address_row({ stopped = true }), written(nil, true))
		end)

		-- beta 3 (G3): one answer whole, its MAC with it (the dealer copies it); several as their addresses and a word
		-- each, as many as fit, then "+N more" (the dropped ones included)
		it("Found Projectors, with the class of each answer", function()
			local list = {
				{ address = "10.0.2.160", mac = MAC1, class = "this" },
				{ address = "10.0.2.162", mac = MAC2, class = "eligible", model = "LTV-3500Pro" },
				{ address = "10.0.2.161", mac = "00:00:5e:00:53:03", class = "claimed", claimed_by = 1204 },
				{ address = "10.0.2.170", mac = "00:00:5e:00:53:04", class = "not_ltv" },
			}
			assert.equal("10.0.2.160 (this) +3 more",
				texts.found(list, 5000))
			local function one(entry)
				entry.address, entry.mac = "10.0.2.171", "00:00:5e:00:53:05"
				return texts.found({ entry }, 5000)
			end
			local base = "10.0.2.171 00:00:5e:00:53:05"
			-- the MAC whole when the line fits with it (the dealer copies it), else its last two octets
			local function form(word)
				local long = base .. " " .. word
				return texts.fits(long) and long or ("10.0.2.171 …:53:05 " .. word)
			end
			assert.equal("10.0.2.171 …:53:05 other model", form("other model"))
			-- H4: one answer is "<address> <MAC> <word>", the MAC whole when it fits, the model for an eligible one
			assert.equal(form("other unit"), one({ class = "other_unit" }))
			assert.equal(form("LTV-2500"), one({ class = "other_model", model = "LTV-2500" }))
			assert.equal(form("other model"), one({ class = "other_model" }))
			assert.equal(form("other model"), one({ class = "other_model", model = "LTV" }))
			assert.equal(form("outside"), one({ class = "outside" }))
			assert.equal(form("busy"), one({ class = "busy" }))
			assert.equal(form("password"), one({ class = "password" }))
			assert.equal(form("silent"), one({ class = "unreachable" }))
			assert.equal(form("claimed"), one({ class = "claimed" }))
			assert.equal(form("device 1204"), one({ class = "claimed", claimed_by = 1204 }))
			assert.equal(form("free"), one({ class = "eligible" }))
			assert.equal(form("LTV-3500Pro"), one({ class = "eligible", model = "LTV-3500Pro" }))
			assert.equal(form("this"), one({ class = "this" }))
			assert.equal(base, one({}))
			assert.equal("255.255.255.255 …:53:05 LTV-3500Pro", texts.found({ { address = "255.255.255.255",
				mac = "00:00:5e:00:53:05", class = "eligible", model = "LTV-3500Pro" } }))
			assert.equal("10.0.2.171 ? this", texts.found({ { address = "10.0.2.171", this = true } }))
			assert.equal("10.0.2.160 (this) +3 more", texts.found({ list[1] }, 5000, 3))
			assert.equal("10.0.2.162 (free) · 10.0.2.170 (not LTV)", texts.found({ list[2], list[4] }, 5000))
			assert.equal("No answers in 5 s", texts.found({}, 5000, 0))
		end)

		it("a count of answers or devices that is not one adds nothing", function()
			local list = { { address = "10.0.2.160", mac = MAC1, class = "this" } }
			local one = "10.0.2.160 00:00:5e:00:53:01 this"
			for _, more in ipairs({ 0 / 0, math.huge, -math.huge, -1, 0, "many", 1e9 }) do
				assert.equal(one, texts.found(list, 5000, more), tostring(more))
			end
			assert.equal("10.0.2.160 (this) +3 more", texts.found(list, 5000, "3"))
			local function ports(devices)
				return texts.ports({ pjlink = { state = "ok" }, k01 = { state = "ok" }, udp = { bound = true, role = "hub" },
					devices = devices })
			end
			for _, devices in ipairs({ 0 / 0, math.huge, -1, 0, 1, "many", 1e9 }) do
				assert.equal("PJLink ok, 4660 ok, UDP listen", ports(devices), tostring(devices))
			end
			assert.equal("PJLink ok, 4660 ok, UDP hub", ports("2"))
			assert.equal("PJLink ok, 4660 ok, UDP hub", ports(12))
		end)

		-- H4: the UDP part in one word of at most 6; the manual's Control Ports table says what each means, and the log
		-- (texts.ports_log) has the devices and the last datagram
		it("Control Ports, the UDP part: the hub, a device behind it, and the port held", function()
			local now = 1000000
			local last = { at = now - 60000, epoch = at(21, 2) }
			local function health(udp, devices)
				return { pjlink = { state = "ok" }, k01 = { state = "ok" }, udp = udp, devices = devices, now = now,
					epoch = at(21, 3) }
			end
			local function ports(udp, devices)
				return texts.ports(health(udp, devices))
			end
			local head = "PJLink ok, 4660 ok, UDP "
			assert.equal(head .. "hub", ports({ bound = true, receiving = true, role = "hub", hub = 1203, last = last }, 2))
			-- a hub nobody subscribed to, or one that says nothing of its devices, is one device with its own port
			assert.equal(head .. "listen", ports({ bound = true, receiving = true, role = "hub", last = last }, 1))
			assert.equal(head .. "listen", ports({ bound = true, receiving = true, role = "hub", last = last }))
			assert.equal(head .. "hub", ports({ bound = true, role = "hub" }, 3))
			assert.equal(head .. "relay", ports({ bound = false, receiving = true, role = "subscriber", hub = 1204,
				last = last }))
			assert.equal(head .. "relay", ports({ bound = false, receiving = true, role = "subscriber" }))
			assert.equal(head .. "taken", ports({ bound = false, receiving = false, role = "none", err = "in use" }))
			assert.equal(head .. "none", ports({ bound = false }))
			assert.equal("PJLink ok, 4660 ok, UDP off", texts.ports({ pjlink = { state = "ok" }, k01 = { state = "ok" } }))
			-- 2.0 (docs/projector-driver-design.md L2 (a)): left to a device of the family that has an address
			assert.equal(head .. "left", ports({ bound = false, yielded = 1201 }))
			assert.equal(head .. "left", ports({ bound = false, yielded = "x" }))
			-- beta 2's E4: a failed bind beside a device of the family
			assert.equal(head .. "held", ports({ bound = false, receiving = false, role = "none", err = "in use",
				family = true }))
			assert.equal(head .. "off", ports({ bound = false, err = "switched off", family = true }), "switched off wins")
			assert.equal(head .. "none", ports({ bound = false, family = true }), "no bind failed: nothing held")
			assert.equal(head .. "relay", ports({ bound = false, receiving = true, role = "subscriber",
				hub = 1204, yielded = 1201 }), "a device that hears the hub says so first")
			-- every port word, busy and resting alike
			for state, word in pairs({ unknown = "untried", ok = "ok", off = "off", auth_required = "pw set",
				auth_rejected = "bad pw", not_pjlink = "not PJ", refused = "refused", silent = "silent", mute = "mute",
				busy = "busy", resting = "busy" }) do
				assert.equal("PJLink " .. word .. ", 4660 ok, UDP off", texts.ports({ pjlink = { state = state },
					k01 = { state = "ok" } }), state)
			end
			-- the log says it in full
			assert.equal("Control Ports: PJLink ok; 4660 ok; UDP 4352: hub for 2 devices, last datagram 21:02",
				texts.ports_log(health({ bound = true, role = "hub", last = last }, 2)))
			assert.equal("Control Ports: PJLink busy for 30 s, resting 20 s; 4660 mute; UDP 4352: via the hub, device 1204, "
				.. "no datagram yet", texts.ports_log({ pjlink = { state = "busy", since = now - 30000, rest_until = now + 20000 },
				k01 = { state = "mute" }, udp = { role = "subscriber", receiving = true, hub = 1204 }, now = now }))
			assert.equal("Control Ports: PJLink ok; 4660 ok; UDP 4352: left to 1.0 device 1201",
				texts.ports_log(health({ bound = false, yielded = 1201, yielded_package = "awol_projector.c4z" })))
		end)
	end)

	describe("the 2.0 texts (docs/projector-driver-design.md L2 to L4)", function()
		it("Status under the proxy guard comes before everything else", function()
			assert.equal("Stopped: wrong proxy (tv)",
				texts.status({ wrong_proxy = "tv", os_old = true, address = "10.0.2.160", power = "ON" }))
			assert.equal("Stopped: wrong proxy (another)", texts.status({ wrong_proxy = true }))
		end)

		-- Neutral: in a project with two projectors, the device UDP 4352 is left to drives the other one, and clearing
		-- its address would break it (the manual says to clear it only when it drives this same projector).
		it("a device with no address that left UDP 4352 to a device that has one", function()
			assert.equal("UDP left to device 1201: type IP",
				texts.status({ address = nil, find = { kind = "yielded", device = 1201 } }))
			assert.equal("UDP left to another device: type IP",
				texts.status({ find = { kind = "yielded" } }))
			-- beta 2's E3: a 1.0 device by its release
			assert.equal("UDP left to 1.0 device 1201: type IP",
				texts.status({ find = { kind = "yielded", device = 1201, package = "awol_projector.c4z" } }))
			for _, text in ipairs({ texts.status({ find = { kind = "yielded", device = 1201 } }),
				texts.udp_text({ yielded = 1201 }), texts.status({ find = { kind = "no_listener", family = true } }) }) do
				assert.is_nil(text:find("the projector's address", 1, true), "never says it is this projector's: " .. text)
			end
		end)

		-- Beta 2's E3 (docs/projector-driver-design.md section 10, #48.2), shortened by G3 (section 11): one wording for
		-- a device of the family; the manual says a 1.0 device is a device of awol_projector.c4z.
		it("names a 1.0 device by its release, whatever the file's case or suffix", function()
			local family = require("projector.family")
			local addr = require("projector.texts_address")
			assert.equal(family.V1, addr.V1_PACKAGE, "the 1.0 package is the family's")
			for _, file in ipairs({ "awol_projector.c4z", "AWOL_PROJECTOR.C4Z", "awol_projector.c4i", "awol_projector",
				" awol_projector.c4z " }) do
				assert.equal("1.0 device 1201", addr.family_device(1201, file), file)
			end
			assert.equal("a 1.0 device", addr.family_device(nil, "awol_projector.c4z"))
			for _, file in ipairs({ "awol_ltv3500.c4z", "my_copy.c4z", "", 42 }) do
				assert.equal("device 1201", addr.family_device("1201", file), tostring(file))
			end
			assert.equal("device 1201", addr.family_device(1201))
			assert.equal("another device", addr.family_device("x", "awol_ltv3500.c4z"))
			assert.equal("another device", addr.family_device())
			assert.equal("1.0 device 99999", addr.family_device(99999, "awol_projector.c4z"))
		end)

		-- The manual (src/awol_ltv3500/www/documentation.html) quotes these texts as the driver writes them, and its
		-- tables give the meaning of each short text (G3); it is the docs' file, so a difference is read here and fixed
		-- there.
		local function manual()
			local f = io.open("src/awol_ltv3500/www/documentation.html")
			local text = f and f:read("*a") or ""
			if f then f:close() end
			return text
		end
		local V1 = "awol_projector.c4z"
		local QUOTED = {
			{ "the guard's Status", function() return texts.status({ wrong_proxy = "tv" }) end },
			{ "the yielded Status", function()
				return texts.status({ find = { kind = "yielded", device = 1201, package = V1 } })
			end },
			{ "the family's Status (E4)", function() return texts.status({ find = { kind = "no_listener", family = true } })
			end },
			{ "Control Ports' UDP part", function() return texts.udp_text({ yielded = 1201, yielded_package = V1 }) end },
			{ "Control Ports' family part (E4)", function() return texts.udp_text({ err = "in use", family = true }) end },
		}
		-- every Attention item, rendered with the manual's example values, and its title
		local EXAMPLE = { address = "10.0.2.161", was = "10.0.2.160", seen = "00:00:5e:00:53:02",
			stored = "00:00:5e:00:53:01", controller = "10.0.2.10", why = "address_switched_off", n = 3, time = at(21, 2),
			typed = "10.0.2.162", device = 1201, package = V1, room = "Example Room", proxy = "tv",
			way_back = "awol_projector.c4z from the v1.0 release", old = "V1.00.1A.20250506", new = "V1.00.1A.20250601" }
		local keys = {}
		for key in pairs(texts.ATTENTION_KEYS) do keys[#keys + 1] = key end
		table.sort(keys)
		for _, key in ipairs(keys) do
			QUOTED[#QUOTED + 1] = { "the Attention item " .. key, function()
				local item = { key = key }
				for k, v in pairs(EXAMPLE) do item[k] = v end
				return texts.attention_item(item)
			end }
			QUOTED[#QUOTED + 1] = { "the Attention title of " .. key, function() return texts.TITLES[key] end }
		end
		-- every reason phrase, and every word of a control port
		local reasons = {}
		for key in pairs(texts.REASONS) do reasons[#reasons + 1] = key end
		table.sort(reasons)
		for _, key in ipairs(reasons) do
			QUOTED[#QUOTED + 1] = { "the reason " .. key, function() return texts.REASONS[key] end }
		end
		QUOTED[#QUOTED + 1] = { "the generic reason", function() return texts.GENERIC end }
		for state, word in pairs(texts.PORT_WORDS) do
			QUOTED[#QUOTED + 1] = { "the port word of " .. state, function() return word end }
		end
		for _, q in ipairs(QUOTED) do
			it("the manual quotes " .. q[1] .. " word for word", function()
				local text = q[2]()
				assert.truthy(manual():find(text, 1, true), text)
			end)
		end

		it("the two Attention items render without their fields", function()
			assert.equal("another device runs it too: clear one", texts.attention_item("also_controlled"))
			assert.equal("UDP 4352 held by another device?", texts.attention_item("udp_family"))
			assert.equal("Wrong proxy: use its own package", texts.attention_item("wrong_proxy"))
		end)
	end)

	-- H4: what no longer fits a row is said in full in the log, by one function per row, for the driver to log at info
	-- when it changes
	describe("the detail of the rows, for the log (H4)", function()
		it("Projector, MAC Address, Inputs and Found Projectors in full", function()
			assert.equal("Projector: model LTV-3500Pro, firmware V1.00.1A.20250506.0101.0202, name Example Room",
				texts.projector_log({ model = "LTV-3500Pro", sver = "V1.00.1A.20250506.0101.0202", name = "Example Room" }))
			assert.equal("LTV-3500Pro · fw 20250506 · Example…", texts.projector({ model = "LTV-3500Pro",
				sver = "V1.00.1A.20250506.0101.0202", name = "Example Room" }))
			assert.equal("LTV-3500Pro · fw V1.00.1A", texts.projector({ model = "LTV-3500Pro", sver = "V1.00.1A" }))
			local log = texts.mac_log({ mac = MAC1, how = "arp", at = 1764763200, verdict = "same" })
			assert.truthy(log:find("MAC Address: " .. MAC1 .. " (source arp", 1, true), log)
			assert.equal("Inputs: HDMI 2: AV Receiver; free: HDMI 1, HDMI 3, AV In", texts.inputs_log({ { name = "HDMI 1" },
				{ name = "HDMI 2", bound = "AV Receiver" }, { name = "HDMI 3" }, { name = "AV In" } }))
			assert.equal("Inputs: nothing bound; free: HDMI 1", texts.inputs_log({ { name = "HDMI 1" } }))
			assert.equal("Found Projectors: 10.0.2.160 " .. MAC1 .. " eligible LTV-3500Pro | 10.0.2.162 " .. MAC2
				.. " busy | +2 not listed", texts.found_log({ { address = "10.0.2.160", mac = MAC1, class = "eligible",
				model = "LTV-3500Pro" }, { ip = "10.0.2.162", mac = MAC2, class = "busy" } }, 2))
			assert.equal("Found Projectors: none", texts.found_log({}))
			assert.equal("address followed: 10.0.2.161 (was 10.0.2.160, MAC " .. MAC1 .. ")", texts.address_log({
				what = "followed", address = "10.0.2.161", was = "10.0.2.160", mac = MAC1 }))
		end)

		it("Power-On Timing with every stage and note", function()
			local list = { { name = "wake", ms = 0 }, { name = "up", ms = 8000 }, { name = "pjlink", ms = 9000 },
				{ name = "ready", ms = 13000 }, { name = "input_landed", ms = 16000 }, { name = "told", ms = 18000 } }
			assert.equal("21:02 C4 up 8s told 18s HDMI 2 16s", texts.timing_row(list, "wake", at(21, 2),
				{ input = "HDMI 2", input_result = "landed" }))
			assert.equal("Power-On Timing: 21:02 wake: answer 8 s, PJLink 9 s, ready 13 s, HDMI 2 16 s, told 18 s, TV app "
				.. "not seen", texts.timing_log(list, "wake", at(21, 2), { input = "HDMI 2", input_result = "landed" }))
			assert.equal("Power-On Timing: 19:02 outside Control4: no answer yet", texts.timing_log({}, "first_answer",
				at(19, 2)))
		end)
	end)

	describe("templates and their fields", function()
		it("renders a placeholder that has no field as ?, and never raises", function()
			assert.equal("a ? b ?", texts.render("a {nothing_known} b {other}", {}))
			assert.equal("?", texts.render("{whatever}", nil))
			local saved = texts.FIELDS.address
			texts.FIELDS.address = function() error("a field that raises") end
			assert.equal("at ?", texts.render("at {address}", {}))
			texts.FIELDS.address = saved
			assert.equal("at 10.0.2.160", texts.render("at {address}", { address = "10.0.2.160" }))
		end)

		it("walks every template: each placeholder has a field", function()
			local templates, n = texts.templates(), 0
			for name, template in pairs(templates) do
				for placeholder in template:gmatch("{([%w_]+)}") do
					n = n + 1
					assert.is_function(texts.FIELDS[placeholder], placeholder .. " in " .. name)
				end
			end
			assert.is_true(n > 12, "found " .. n .. " placeholders")
			-- the five fields of 2026-12-03
			for _, name in ipairs({ "was", "why", "n", "time", "typed" }) do
				assert.is_function(texts.FIELDS[name], name)
			end
		end)

		it("fills the new fields from what an item carries", function()
			assert.equal("3", texts.FIELDS.n({ n = 3.4 }))
			assert.equal("?", texts.FIELDS.n({ n = "many" }))
			-- beta 3 (G3): three characters at most
			assert.equal("99", texts.FIELDS.n({ n = 99 }))
			assert.equal("99+", texts.FIELDS.n({ n = 100 }))
			assert.equal("21:02", texts.FIELDS.time({ time = at(21, 2) }))
			assert.equal("21:02", texts.FIELDS.time({ time = "21:02" }))
			assert.equal("?", texts.FIELDS.time({ time = 0 / 0 }))
			assert.equal("?", texts.FIELDS.time({}))
			assert.equal("10.0.2.162", texts.FIELDS.typed({ typed = "10.0.2.162" }))
			assert.equal("10.0.2.160", texts.FIELDS.was({ was = "10.0.2.160" }))
		end)

		it("renders every Attention template with no field at all without raising", function()
			for key in pairs(texts.ATTENTION_KEYS) do
				assert.is_string(texts.attention_item({ key = key }), key)
			end
			assert.equal("2 projectors found: type its IP",
				texts.attention_item({ key = "several_found", n = 2 }))
			assert.equal("? projectors found: type its IP",
				texts.attention_item({ key = "several_found" }))
		end)
	end)

	describe("the files under texts.lua", function()
		it("texts_records builds a Last Action line alone, and a record its plug does not know falls back", function()
			local records = require("projector.texts_records")
			assert.equal("21:07 Blank On: landed, stores On",
				records.last_action({ cmd = "blank", what = "On", result = "landed", detail = { stored = "On" }, at = at(21, 7) }))
			assert.equal("21:02 followed: followed", records.last_action({ cmd = "address", what = "followed",
				result = "followed", at = at(21, 2) }))
			assert.equal("21:02 mystery: done", records.last_action({ cmd = "mystery", at = at(21, 2) }))
			assert.equal("21:02 plugged", records.last_action({ cmd = "x", at = at(21, 2) }, function() return "plugged" end))
			assert.equal("21:02 mystery: failed", records.last_action({ cmd = "mystery", what = "mystery", result = "failed",
				at = at(21, 2) }, function() error("a plug that raises") end))
			assert.equal("21:02 mystery: failed", records.last_action({ cmd = "mystery", what = "mystery", result = "failed",
				at = at(21, 2) }, function() return nil end))
		end)

		it("texts_timing, texts_address and texts_audio load alone", function()
			assert.is_function(require("projector.texts_timing").timing_row)
			assert.is_function(require("projector.texts_address").find_status)
			assert.is_function(require("projector.texts_audio").volume_text)
			assert.equal("No address: Connections ▸ Network",
				require("projector.texts_address").find_status())
			assert.equal("Unsupported: only volume steps", require("projector.texts_audio").level_text({}))
		end)
	end)

	describe("rules every text keeps", function()
		-- the placeholder password, and a digest-shaped value built at run time (32 hex digits)
		local SECRET, DIGEST = "TEST-PASSWORD-NOT-REAL", string.rep("d1", 16)
		local REASON_KEYS

		-- Every text texts.lua can make, from records and states that carry full
		-- MACs, a password and a digest where a careless text could pick them up.
		local function build_texts()
			local d = { password = SECRET, digest = DIGEST, mac = MAC2, was = MAC1, seen = "android", input = "HDMI 1",
				pjlink = { seen = "answer", ms = 100 }, k01 = { seen = "answer" }, sver = "V1.00.1A.20250506" }
			local out = {}
			REASON_KEYS = REASON_KEYS or EMITTED()
			for key in pairs(texts.REASONS) do REASON_KEYS[key] = true end
			REASON_KEYS.some_key_nobody_emits = true
			local WHATS = { "Test Connection", "Find Projector", "Use This Projector", "Use This Address",
				"Use Previous Projector", "HDMI 1", "ok", "adopted", "followed", "undone", "edit", "forgotten", "reapplied", "up",
					"On",
				"Toggle" }
			local KEYS = {}
			for key in pairs(REASON_KEYS) do KEYS[#KEYS + 1] = key end
			table.sort(KEYS)
			local function record(cmd, what, result, key)
				out[#out + 1] = texts.last_action({ cmd = cmd, what = what, result = result, reason = key, detail = d, ms = 1234,
					at = at(21, 0), password = SECRET, address = "10.0.2.161", was = "10.0.2.160", mac = MAC2 })
			end
			for _, cmd in ipairs({ "on", "off", "input", "blank", "key", "unsupported", "outside", "start", "action",
				"debug", "address", "volume", "mute", "other" }) do
				for _, result in ipairs({ "landed", "accepted", "failed", "refused", "superseded" }) do
					for i, key in ipairs(KEYS) do
						-- every reason key with each command and result; the `what`s turn with the keys, and a few keys meet all
						record(cmd, WHATS[i % #WHATS + 1], result, key)
						if key == "pjlink_held" or key == "no_reply" or key == "some_key_nobody_emits" then
							for _, what in ipairs(WHATS) do record(cmd, what, result, key) end
						end
					end
				end
			end
			for key in pairs(texts.ATTENTION_KEYS) do
				for _, why in ipairs({ "address_switched_off", "build_not_measured", "pending", "outside", "flapping",
					"write_refused", "some_new_why" }) do
					out[#out + 1] = texts.attention_item({ key = key, address = "10.0.2.160", seen = MAC2, stored = MAC1,
						controller = "10.0.2.10", password = SECRET, digest = DIGEST, was = "10.0.2.159", why = why, n = 3,
						time = at(21, 2), typed = "10.0.2.162", device = 1201, package = "awol_projector.c4z",
						room = "Example Room" })
				end
			end
			for _, kind in ipairs({ "looking", "none_found", "unchecked", "capped", "password", "several", "claimed",
				"not_picked", "not_eligible", "no_listener", "yielded", "override_missing", "stopped", "other" }) do
				for _, why in ipairs({ "other_devices", "build_not_measured", "password", "unresolved" }) do
					out[#out + 1] = texts.status({ address = nil, find = { kind = kind, address = "10.0.2.160", mac = MAC2,
						n = 2, device = 1204, room = "Example Room", why = why, version = "4.0.1", model = "LTV-3500Pro",
						class = "other_model", status = "busy", at = at(21, 2), next_at = at(21, 17), password = SECRET } })
				end
			end
			-- beta 2 (E3, E4): the family's words
			out[#out + 1] = texts.status({ find = { kind = "no_listener", family = true, mac = MAC2 } })
			out[#out + 1] = texts.status({ find = { kind = "yielded", device = 1201, package = "awol_projector.c4z" } })
			out[#out + 1] = texts.udp_text({ bound = false, err = "in use", family = true })
			out[#out + 1] = texts.udp_text({ bound = false, yielded = 1201, yielded_package = "awol_projector.c4z" })
			out[#out + 1] = texts.status({ address = "10.0.2.160", following = "10.0.2.161", mac = MAC2 })
			out[#out + 1] = texts.status({ address = "10.0.2.160", power = "UNREACHABLE", since = at(14, 2),
				changed_at = at(21, 2) })
			out[#out + 1] = texts.status({ address = "10.0.2.160", power = "ON", input = "android", report_at = at(21, 2) })
			out[#out + 1] = texts.timing_row({ { name = "up", ms = 8000 }, { name = "input_landed", ms = 16000 } }, "wake",
				at(21, 2), { input = "HDMI 2", input_result = "landed", reverted = "android", password = SECRET, mac = MAC2 })
			out[#out + 1] = texts.TIMING_NONE
			out[#out + 1] = texts.address_row({ address = "10.0.2.160", pending = true })
			out[#out + 1] = texts.ports({ pjlink = { state = "ok" }, k01 = { state = "ok" },
				udp = { bound = true, role = "hub", last = { epoch = at(21, 2) } }, devices = 2 })
			for _, power in ipairs({ "UNKNOWN", "OFF", "WAKING", "BOOTING", "ON", "SHUTTING_DOWN", "UNREACHABLE" }) do
				out[#out + 1] = texts.status({ address = "10.0.2.160", power = power, password = SECRET, mac = MAC1 })
			end
			out[#out + 1] = texts.mac({ verdict = "mismatch", stored = MAC1, arp = MAC2, reported = MAC2 })
			out[#out + 1] = texts.ports({ pjlink = { state = "ok", detail = SECRET }, k01 = { state = "ok" } })
			return out
		end

		-- built once for the rules that only read the texts; the purity rule builds them again
		local CACHED
		local function every_text()
			CACHED = CACHED or build_texts()
			return CACHED
		end

		it("never shows a whole MAC outside the MAC Address and Found Projectors rows", function()
			for _, text in ipairs(every_text()) do
				assert.is_nil(text:lower():find("%x%x:%x%x:%x%x:%x%x:%x%x:%x%x"), text)
			end
		end)

		it("never shows an underscore: no reason key, known or not, reaches Composer as a key", function()
			-- the family's package names (projector/family.lua's FILES; wrong_proxy names this package by its identity,
			-- docs/projector-driver-design.md L3) are names a dealer reads in Composer's driver list, not keys
			local packages = require("projector.family").FILES
			for _, text in ipairs(every_text()) do
				local shown = text
				for _, name in ipairs(packages) do shown = shown:gsub(name, "") end
				assert.is_nil(shown:find("_", 1, true), text)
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
			local first = build_texts()
			local second = build_texts()
			rawset(_G, "C4", saved)
			assert.same(first, second)
		end)
	end)
end)
