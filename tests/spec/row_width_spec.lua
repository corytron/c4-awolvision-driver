-- G3 (docs/projector-driver-design.md §11, #55) and H4 (§12, #61, the owner's decision D1 of 2026-12-05): every
-- read-only property text the Lua can produce fits Composer's field in a window 1280 px wide (243 px, about 41
-- characters). texts_reasons.lua says how the limits were derived (WIDTH, 40 characters; FIELD, 1850, the width in an
-- Arial-metric font, which a row heavy in capitals reaches first; PHRASE_MAX, 20, a reason phrase), and this spec pins
-- the three numbers. Each row's text is rendered here with every
-- variable part at its longest (an IPv4 address of 15 characters, a device id of 5 digits, times in the hundreds of
-- seconds, the longest input, reason, room and model words, every state and class), and every free-form name both
-- long in mixed case and in wide capitals, through texts.raw, the functions without the last-resort cut, so a text
-- that fits only because it was cut fails. The cut itself is checked on values nobody foresaw. Placeholders only: the
-- longest address is 255.255.255.255, the MACs 00:00:5e:00:53:0x, the names invented.

local texts = require("projector.texts")
local words = require("projector.texts_reasons")

local raw = texts.raw
local WIDTH = texts.WIDTH
local FIELD = texts.FIELD
local W = string.rep("W", 70)

-- the longest values of each variable part
local IP = "255.255.255.255"
local MAC1, MAC2 = "00:00:5e:00:53:01", "00:00:5e:00:53:02"
local DEVICE = 99999
local MS = 999000          -- 999 s, the longest time a row shows
local ROOM = "A Room With A Very Long Name Indeed"
local MODEL = "LTV-3500Pro-With-A-Model-String-Of-32"
local SVER = "V1.00.1A.20250506.1234.5678"
local NAME = string.rep("N", 64)
local BOUND = "A Device With A Name Far Longer Than Any Field Shows"
local PROXY = "a-proxy-with-a-long-name"
-- the free-form names again, in capitals and wide letters (a name in capitals is what reaches FIELD first)
local CAPS = "AV RECEIVER WMX-9900 HDMI MAIN ZONE OUT"
local ROOMS, MODELS, BOUNDS, PROXIES = { ROOM, CAPS, W }, { MODEL, "LTV-3500PRO-WMW-MODEL-STRING", W },
	{ BOUND, CAPS, W }, { PROXY, "WIDE-PROXY", W }
local SVERS, NAMES = { SVER, "WMW.1A.20250506" .. W }, { NAME, string.rep("M", 64), W }
local INPUT_NAMES = { "HDMI 1", "HDMI 2", "HDMI 3", "AV In" }
local LONGEST_INPUT = "HDMI 3"
local SEEN = { "android", "other", "HDMI 3", "AV In", "a source nobody named" }

local function at(h, m, s)
	return os.time({ year = 2026, month = 12, day = 3, hour = h, min = m, sec = s or 0 })
end
local EPOCH = at(23, 59, 59)

local function reason_keys()
	local keys = {}
	for key in pairs(texts.REASONS) do keys[#keys + 1] = key end
	table.sort(keys)
	keys[#keys + 1] = "a_reason_nobody_emits"
	return keys
end

-- Every text a check below makes, with where it came from, and the ones over the width.
local function checker()
	local c = { n = 0, over = {}, seen = {} }
	function c.add(where, text)
		if text == nil then return end
		c.n = c.n + 1
		local n, units = words.len(text), words.width(text)
		if (n > WIDTH or units > FIELD) and not c.seen[text] then
			c.seen[text] = true
			c.over[#c.over + 1] = string.format("%s (%d characters, %d units): %s", where, n, units, text)
		end
	end
	function c.assert()
		assert.is_true(c.n > 0, "nothing was rendered")
		assert.same({}, c.over, #c.over .. " of " .. c.n .. " texts are over " .. WIDTH .. " characters or "
			.. FIELD .. " units")
	end
	return c
end

describe("the read-only rows fit Composer's field (G3)", function()
	it("pins the three limits of H4: 40 characters, 1850 units, phrases of 20", function()
		assert.equal(40, WIDTH, "D1: 41 characters show in the 243 px field, less one")
		assert.equal(1850, FIELD, "D1: about 1900 for 41 characters, less 3 % for Composer's font")
		assert.equal(20, texts.PHRASE_MAX)
		assert.equal(40, words.WIDTH)
		assert.equal(1850, words.FIELD)
		assert.equal(20, words.PHRASE_MAX)
	end)

	it("measures characters, not bytes, and cuts only what is over", function()
		assert.equal(5, texts.len("a·b▸…"))
		assert.equal("Example…", texts.clip("Example Room Name", 8))
		assert.equal("short", texts.clip("short", 8))
		assert.equal(WIDTH, texts.len(texts.fit(string.rep("l", 100))))
		assert.equal("aaaa +2 more", words.join_fit({ "aaaa", "bbbb", "cccc" }, " · ", 16))
		assert.equal("aaaa · bbbb", words.join_fit({ "aaaa", "bbbb" }, " · ", 16))
	end)

	it("measures the width as the field draws it: capitals and wide letters take more of it", function()
		-- Arial metrics in hundredths of an em: `i` 22, `a` 56, `W` 94; "·" 33 and "…" 100; anything else wide
		assert.equal(22 + 56 + 94, texts.width("iaW"))
		assert.equal(56 + 33 + 56 + 100 + 100, texts.width("a·b▸…"))
		assert.equal(100, texts.width("é"))
		assert.is_true(texts.width("HDMI 2: AV RECEIVER") > texts.width("HDMI 2: av receiver"))
		-- the last resort cuts at whichever limit comes first
		assert.is_true(texts.width(texts.fit(string.rep("W", 100))) <= FIELD)
		assert.is_true(texts.len(texts.fit(string.rep("W", 100))) < WIDTH)
		assert.is_true(texts.width(texts.fit(string.rep("é", 100))) <= FIELD)
		-- a name in mixed case keeps its characters; one in capitals is cut shorter
		assert.equal("Example Room", words.name("Example Room", 14))
		local caps = words.name("AV RECEIVER WMX-9900", 14)
		assert.equal("…", caps:sub(-3))
		assert.is_true(texts.len(caps) < 14 and texts.width(caps) <= 14 * words.NAME_UNITS, caps)
		assert.is_true(words.fits(string.rep("a", 33)))
		assert.is_false(words.fits(string.rep("a", 34)))
		assert.is_false(words.fits(string.rep("W", 20)))
		-- the Inputs row shares the field by width: device names in capitals are cut, and the row still fits
		local row = texts.inputs({ { name = "HDMI 1", bound = "MEDIA STREAMER WMW" },
			{ name = "HDMI 2", bound = "AV RECEIVER WMX-9900" }, { name = "HDMI 3", bound = "GAME CONSOLE MWX" },
			{ name = "AV In", bound = "DISC PLAYER UDP-9" } })
		assert.is_true(words.fits(row), row)
		assert.truthy(row:find("^H1: M"), row)
		assert.truthy(row:find("AV: D", 1, true), row)
	end)

	it("every reason phrase fits the room each frame leaves for it", function()
		for key, text in pairs(texts.REASONS) do
			assert.is_true(words.len(text) <= texts.PHRASE_MAX, key .. ": " .. text)
			assert.is_true(words.width(text) <= words.PHRASE_UNITS, key .. ": " .. text)
		end
		assert.is_true(words.len(texts.GENERIC) <= texts.PHRASE_MAX, texts.GENERIC)
		assert.is_true(words.width(texts.GENERIC) <= words.PHRASE_UNITS, texts.GENERIC)
	end)

	-- H4's table (docs/projector-driver-design.md §12): the beta 4 form of each row the house saw cut
	it("each row of H4's table in its short form", function()
		local t = at(23, 59)
		assert.equal("PJLink ok, 4660 ok, UDP hub", texts.ports({ pjlink = { state = "ok" }, k01 = { state = "ok" },
			udp = { bound = true, role = "hub" }, devices = 2 }))
		assert.equal("PJLink silent, 4660 silent, UDP left", texts.ports({ pjlink = { state = "silent" },
			k01 = { state = "silent" }, udp = { bound = false, yielded = 1201 } }))
		assert.equal("LTV-3500Pro · fw 20250506", texts.projector({ model = "LTV-3500Pro", sver = "V1.00.1A.20250506.1.2" }))
		assert.equal("LTV-3500Pro · fw 20250506 · Example…", texts.projector({ model = "LTV-3500Pro",
			sver = "V1.00.1A.20250506", name = "Example Room Projector" }))
		assert.equal("00:00:5e:00:53:01 ARP 2026-12-03", texts.mac({ mac = MAC1, how = "arp", at = t }))
		assert.equal("00:00:5e:00:53:01 accepted 2026-12-03", texts.mac({ mac = MAC1, how = "accepted", at = t }))
		assert.equal("00:00:5e:00:53:01 typed", texts.mac({ mac = MAC1, how = "override" }))
		assert.equal("…:53:01 vs ARP …:53:02, own …:53:02", texts.mac({ verdict = "mismatch", stored = MAC1, arp = MAC2,
			reported = MAC2 }))
		assert.equal("HDMI 2: Example AV Receiver · 3 free", texts.inputs({ { name = "HDMI 1" },
			{ name = "HDMI 2", bound = "Example AV Receiver" }, { name = "HDMI 3" }, { name = "AV In" } }))
		assert.equal("H1: Apple TV · H2: AV Rec… · H3: Xbox", texts.inputs({ { name = "HDMI 1", bound = "Apple TV" },
			{ name = "HDMI 2", bound = "AV Receiver" }, { name = "HDMI 3", bound = "Xbox" } }))
		assert.equal("Nothing bound (4 free)", texts.inputs({ { name = "HDMI 1" }, { name = "HDMI 2" }, { name = "HDMI 3" },
			{ name = "AV In" } }))
		assert.equal("23:59 Test: PJLink pw set, MAC no ARP", texts.last_action({ cmd = "action", what = "Test Connection",
			result = "failed", at = t, detail = { pjlink = { seen = "auth_required" }, k01 = { seen = "answer" }, mac = MAC1,
				verdict = "unverified" } }))
		assert.equal("23:59 Vol down: replaced by newer", texts.last_action({ cmd = "volume", what = "down",
			result = "superseded", at = t, detail = {} }))
		assert.equal("23:59 Build 99999-dev; On resumes", texts.last_action({ cmd = "start", what = "DIT_UPDATING",
			at = t, detail = { build = "99999-dev", resumed = true, power = "on" } }))
		local list = { { name = "wake", ms = 0 }, { name = "up", ms = 31000 }, { name = "ready", ms = 41000 },
			{ name = "told", ms = 41000 }, { name = "input_landed", ms = 42000 } }
		assert.equal("23:59 C4 up 31s ready 41s HDMI 2 42s", texts.timing_row(list, "wake", t, { input = "HDMI 2",
			input_result = "landed" }))
		assert.equal("23:59 ext up 31s told 61s HDMI 2 42s", texts.timing_row({ { name = "up", ms = 31000 },
			{ name = "ready", ms = 41000 }, { name = "told", ms = 61000 }, { name = "input_landed", ms = 42000 } },
			"first_answer", t, { input = "HDMI 2", input_result = "landed" }))
		assert.equal("On, Android home (PJLink password)", texts.status({ address = "10.0.2.160", power = "ON",
			input = "android", pjlink = "auth_required" }))
		assert.equal("Set PJLink remote IP to 10.0.2.10", texts.attention_item({ key = "notifications",
			controller = "10.0.2.10" }))
		assert.equal("10.0.2.160 (not followed)", texts.address_row({ address = "10.0.2.160", pending = true }))
		assert.equal("Blanked by projector (last known)", texts.picture({ blanked = true, how = "stored",
			last_known = true }))
		assert.equal("99999-dev: needs OS 3.3.0.12345+", texts.driver_version("99999-dev", false, "3.3.0.12345"))
	end)

	it("Status, every case, with the address, the input and the suffixes at their longest", function()
		local c = checker()
		local inputs = { "android", "other", { name = LONGEST_INPUT }, { name = BOUND }, { name = W } }
		for _, power in ipairs({ "UNKNOWN", "OFF", "WAKING", "BOOTING", "ON", "SHUTTING_DOWN", "UNREACHABLE", "ODD" }) do
			for _, pj in ipairs({ "ok", "busy", "resting", "off", "auth_required", "auth_rejected", "silent" }) do
				for i = 1, 5 do
					for _, wake in ipairs({ false, true }) do
						c.add(power .. " " .. pj, raw.status({ address = IP, power = power, pjlink = pj, input = inputs[i],
							elapsed_ms = MS, since = EPOCH, report_at = EPOCH, wake_again = wake, changed_at = EPOCH }))
					end
					c.add(power .. " " .. pj .. ", an Off waits", raw.status({ address = IP, power = power, pjlink = pj,
						input = inputs[i], elapsed_ms = MS, since = EPOCH, off_waits = true }))
				end
			end
		end
		for _, proxy in ipairs(PROXIES) do
			c.add("wrong proxy", raw.status({ wrong_proxy = proxy, address = IP }))
		end
		c.add("on, no input", raw.status({ address = IP, power = "ON", pjlink = "auth_required", report_at = EPOCH }))
		c.add("wrong proxy, no name", raw.status({ wrong_proxy = true }))
		c.add("old OS", raw.status({ os_old = true, min_os = "3.3.0.12345" }))
		c.add("held", raw.status({ address = IP, held = true }))
		c.add("other line", raw.status({ address = IP, other_line = true }))
		c.add("following", raw.status({ address = IP, following = IP }))
		c.add("following, no address", raw.status({ address = IP, following = true }))
		for _, kind in ipairs({ "looking", "none_found", "unchecked", "capped", "password", "several", "claimed",
			"not_picked", "not_eligible", "no_listener", "yielded", "override_missing", "stopped", "other" }) do
			for _, why in ipairs({ "other_devices", "devices_unknown", "password", "unresolved", "write_refused",
				"adopt_off", "build_not_measured", "arp_unconfirmed", "a_gate_nobody_names" }) do
				for _, class in ipairs({ "outside", "other_model", "not_ltv", "other_unit", nil }) do
					for _, status in ipairs({ "busy", "unreachable", "not_pjlink", "odd" }) do
						for _, package in ipairs({ "awol_projector.c4z", "awol_ltv3500.c4z" }) do
							for _, family in ipairs({ true, false }) do
								for n = 1, #ROOMS do
									c.add("find " .. kind, raw.status({ address = nil, find = { kind = kind, address = IP,
										mac = MAC1, n = 9999, device = DEVICE, room = ROOMS[n], why = why,
										version = "4.0.1.123456", model = MODELS[n], class = class, status = status,
										at = EPOCH, next_at = EPOCH, package = package, family = family } }))
								end
								-- each optional field missing: its words in place of the value
								c.add("find " .. kind .. " bare", raw.status({ address = nil, find = { kind = kind,
									room = ROOM, why = why, class = class, status = status, package = package,
									family = family } }))
							end
						end
					end
				end
			end
		end
		c.assert()
	end)

	it("Last Action, every command, result and reason, with the longest details", function()
		local c = checker()
		local LONG = "A_COMMAND_NAME_NOBODY_SENDS_TO_THIS_DRIVER"
		local WIDE = "WMW_" .. W
		-- the `what` of each command: the names it is given, and one nobody foresaw
		local WHATS = {
			on = { false }, off = { false }, debug = { false },
			input = { "HDMI 3", "AV In", false, LONG, WIDE },
			blank = { "On", "Off", "Toggle", LONG, WIDE },
			key = { "settings", "Settings", "home", LONG, WIDE },
			unsupported = { LONG, WIDE },
			outside = { "on", "off", LONG },
			start = { "DIT_UPDATING", "DIT_STARTUP", "DIT_ADDING", "DIT_LOADED", LONG },
			action = { "Test Connection", "Find Projector", "Use This Address", "Use This Projector",
				"Use Previous Projector", LONG, WIDE },
			address = { "adopted", "followed", "undone", "edit", "forgotten", "reapplied", LONG, WIDE },
			volume = { "up", "down", LONG, WIDE }, mute = { "On", "Off", "Toggle", LONG, WIDE },
			other = { LONG, WIDE, false },
		}
		local details = {}
		for _, seen in ipairs(SEEN) do
			for _, ok in ipairs({ true, false }) do
				details[#details + 1] = { input = LONGEST_INPUT, seen = seen, sets = 12, report_s = 120, after_ms = MS,
					waited_ms = MS, ok = ok, path = ok and "shutdown" or "standby", toggle = ok, stored = "Toggle",
					hold = ok, presses = 9999, ended = ok and "another_key" or "cap", build = "99999-dev",
					power = ok and "on" or "unreachable", resumed = true, pjlink = { seen = "answer", ms = MS },
					k01 = { seen = "mute" }, mac = MAC1, was = MAC2, verdict = "unverified", sver = SVER, count = 9999,
					window_ms = MS, hours = 999, id = DEVICE, steps = 9999, address = IP, device = DEVICE,
					reverted = seen, input_detail = { reason = "input_not_confirmed", sets = 12, seen = seen,
						reverted = seen } }
			end
		end
		-- the input the start line names may be the Android screen's
		details[#details + 1] = { power = "on", input = "Android home or app", build = "99999-dev", resumed = true }
		details[#details + 1] = { mac = MAC1, was = MAC1 }
		details[#details + 1] = {}
		local keys = reason_keys()
		for cmd, whats in pairs(WHATS) do
			for _, result in ipairs({ "landed", "accepted", "failed", "refused", "superseded", "a_result" }) do
				for _, key in ipairs(keys) do
					for _, what in ipairs(whats) do
						for _, d in ipairs(details) do
							c.add(cmd .. " " .. result .. " " .. key, raw.last_action({ cmd = cmd, what = what or nil,
								result = result, reason = key, detail = d, ms = MS, at = EPOCH, from = "proxy",
								address = IP, was = IP, mac = MAC1 }))
						end
						-- a change outside Control4 reads its cmd, what and reason only (the detail is not shown)
						c.add(cmd .. " " .. result .. " " .. key .. " outside", raw.last_action({ cmd = cmd, what = what or nil,
							result = result, reason = key, detail = details[1], ms = MS, at = EPOCH, from = "outside" }))
					end
				end
				c.add(cmd .. " " .. result .. " no reason", raw.last_action({ cmd = cmd, result = result, at = EPOCH }))
			end
		end
		-- Test Connection's every port word and MAC verdict
		for _, pj in ipairs({ "answer", "busy", "resting", "auth_required", "auth_rejected", "not_pjlink", "refused",
			"silent", "off", "none", "unusable", "a_word_nobody_uses" }) do
			for _, k in ipairs({ "answer", "refused", "silent", "none", "mute", "unusable", "a_word_nobody_uses" }) do
				for _, verdict in ipairs({ "same", "learned", "unverified", "mismatch", "unknown", "a_verdict" }) do
					c.add("test " .. pj .. " " .. k, raw.last_action({ cmd = "action", what = "Test Connection",
						result = "failed", at = EPOCH, detail = { pjlink = { seen = pj, ms = MS }, k01 = { seen = k },
							mac = MAC1, verdict = verdict, sver = SVER } }))
				end
			end
		end
		-- every phrase as an input step's reason, an off's cause and a blank's stored value
		for _, key in ipairs(keys) do
			for _, result in ipairs({ "failed", "accepted" }) do
				c.add("on step " .. key, raw.last_action({ cmd = "on", result = result, reason = "input_failed", at = EPOCH,
					ms = MS, detail = { input = LONGEST_INPUT, input_detail = { reason = key, sets = 12, seen = "other" } } }))
				c.add("on accepted " .. key, raw.last_action({ cmd = "on", result = "accepted", reason = key, at = EPOCH,
					ms = MS, detail = { input = LONGEST_INPUT } }))
			end
			c.add("off cause " .. key, raw.last_action({ cmd = "off", result = "failed", reason = "no_fresh_answer",
				at = EPOCH, detail = { cause = key, path = "shutdown" } }))
			c.add("use claimed " .. key, raw.last_action({ cmd = "action", what = "Use This Address", result = "refused",
				reason = key, at = EPOCH, detail = { device = DEVICE } }))
		end
		c.assert()
	end)

	it("Attention: each item with its fields at their longest, and any number of items together", function()
		local c = checker()
		local whys = { "address_switched_off", "build_not_measured", "pending", "outside", "flapping", "write_refused",
			"arp_unconfirmed", "a_why_nobody_names", "a clause already worded by the caller, longer than the row",
			"WMW " .. W }
		local items = {}
		for key in pairs(texts.ATTENTION_KEYS) do
			for _, why in ipairs(whys) do
				for _, package in ipairs({ "awol_projector.c4z", "awol_ltv3500.c4z" }) do
					for i, n in ipairs({ 9999, 99, 3 }) do
						local item = { key = key, address = IP, seen = MAC2, stored = MAC1, controller = IP, was = IP,
							why = why, n = n, time = EPOCH, typed = IP, device = DEVICE, package = package, room = ROOMS[i],
							proxy = PROXIES[i], way_back = i == 1
								and "awol_projector_with_a_long_file_name.c4z from the v1.0 release" or W,
							old = SVER, new = SVER .. ".9" }
						c.add("attention " .. key, raw.attention_item(item))
						c.add("attention alone " .. key, raw.attention({ item }))
						items[#items + 1] = item
					end
				end
			end
			c.add("attention bare " .. key, raw.attention_item(key))
		end
		c.add("attention unknown", raw.attention_item("a_key_nobody_builds"))
		c.add("attention none", raw.attention({}))
		-- every item at once, every pair, and the unknown one among them
		c.add("attention all", raw.attention(items))
		local keys = {}
		for key in pairs(texts.ATTENTION_KEYS) do keys[#keys + 1] = key end
		table.sort(keys)
		keys[#keys + 1] = "a_key_nobody_builds"
		for _, a in ipairs(keys) do
			for _, b in ipairs(keys) do
				c.add("attention " .. a .. "+" .. b, raw.attention({ { key = a, address = IP, n = 99 },
					{ key = b, address = IP, device = DEVICE } }))
			end
		end
		c.assert()
	end)

	-- docs/follow-enable-design.md §7 (A51): every new reason has a text that fits the field
	it("the texts of beta 6's `arp_unconfirmed` fit at their longest (follow-enable G-10)", function()
		local item = raw.attention_item({ key = "moved", address = IP, was = IP, why = "arp_unconfirmed" })
		assert.equal("Now at 255.255.255.255? ARP failed", item)
		assert.is_true(words.fits(item), item)
		local phrase = texts.REASONS.arp_unconfirmed
		assert.equal("auto-follow stopped", phrase)
		assert.is_true(words.len(phrase) <= texts.PHRASE_MAX and words.width(phrase) <= words.PHRASE_UNITS, phrase)
		for _, what in ipairs({ "Use This Address", LONGEST_INPUT, W }) do
			local line = raw.last_action({ cmd = "action", what = what, result = "refused", reason = "arp_unconfirmed",
				at = EPOCH })
			assert.is_true(words.fits(line), line)
		end
		local find = raw.status({ address = nil, find = { kind = "not_picked", address = IP, why = "arp_unconfirmed",
			model = MODEL } })
		assert.is_true(words.fits(find), find)
	end)

	it("Control Ports, every state of each port, with the hub, a device id and a long busy", function()
		local c = checker()
		local pj_states = { "unknown", "ok", "off", "auth_required", "auth_rejected", "not_pjlink", "refused", "silent",
			"mute", "busy", "resting", "a_state_nobody_names" }
		local udps = {
			false,
			{ bound = true, role = "hub", last = { epoch = EPOCH } },
			{ bound = true, role = "none", last = { epoch = EPOCH } },
			{ bound = false, role = "subscriber", receiving = true, hub = DEVICE, last = { epoch = EPOCH } },
			{ bound = false, role = "subscriber", receiving = true, last = { epoch = EPOCH } },
			{ bound = false, yielded = DEVICE, yielded_package = "awol_projector.c4z" },
			{ bound = false, yielded = "x" },
			{ bound = false, err = "switched off" },
			{ bound = false, err = "in use", family = true },
			{ bound = false, err = "in use" },
			{ bound = false },
		}
		for _, pj in ipairs(pj_states) do
			for _, k in ipairs(pj_states) do
				for _, udp in ipairs(udps) do
					for _, devices in ipairs({ 99999, 2 }) do
						c.add("ports " .. pj .. " " .. k, raw.ports({ pjlink = { state = pj, since = 0 },
							k01 = { state = k, since = 0 }, udp = udp or nil, devices = devices, now = MS, epoch = EPOCH }))
					end
				end
			end
		end
		c.assert()
	end)

	it("Power-On Timing, every stage at hundreds of seconds, with the notes", function()
		local c = checker()
		local all = { { name = "wake", ms = 0 }, { name = "up", ms = MS }, { name = "pjlink", ms = MS },
			{ name = "tvapp", ms = MS }, { name = "ready", ms = MS }, { name = "told", ms = MS },
			{ name = "input_landed", ms = MS } }
		local partial = { { name = "up", ms = MS }, { name = "pjlink", ms = MS }, { name = "ready", ms = MS },
			{ name = "told", ms = MS } }
		for _, list in ipairs({ all, partial, {} }) do
			for _, kind in ipairs({ "wake", "first_answer", "odd" }) do
				for _, reverted in ipairs({ "android", "other", LONGEST_INPUT, W, false }) do
					for _, input in ipairs({ LONGEST_INPUT, BOUND, W, false }) do
						c.add("timing " .. kind, raw.timing_row(list, kind, EPOCH, { input = input or nil,
							input_result = "failed", reverted = reverted or nil }))
						c.add("timing " .. kind, raw.timing_row(list, kind, EPOCH, { input = input or nil }))
					end
				end
			end
		end
		c.add("timing none", texts.TIMING_NONE)
		-- at the longest times the row keeps `up` and `ready` first, and the input when it fits
		local row = raw.timing_row(all, "wake", EPOCH, { input = "HDMI 2" })
		for _, part in ipairs({ "C4 up 999s", "ready 999s" }) do
			assert.truthy(row:find(part, 1, true), part .. " in " .. row)
		end
		assert.truthy(raw.timing_row({ { name = "up", ms = 99000 }, { name = "ready", ms = 99000 },
			{ name = "input_landed", ms = 99000 } }, "wake", EPOCH, { input = "HDMI 3" }):find("HDMI 3 99s", 1, true))
		c.assert()
	end)

	it("Inputs, Current Input, Picture, Projector, MAC Address, Projector Address and Driver Version", function()
		local c = checker()
		-- the inputs, any of them bound to devices with long names, in mixed case, in capitals or all wide letters,
		-- and a mix of a short name and long ones (the beta 3 review's rows of names in capitals)
		for _, bound in ipairs(BOUNDS) do
			for mask = 0, 15 do
				local list = {}
				for i, name in ipairs(INPUT_NAMES) do
					local bit = math.floor(mask / 2 ^ (i - 1)) % 2 == 1
					list[i] = { name = name, bound = bit and (bound .. " " .. i) or nil }
				end
				c.add("inputs " .. mask, raw.inputs(list))
			end
			c.add("inputs, an odd name", raw.inputs({ { name = bound, bound = bound } }))
			c.add("inputs, short and long", raw.inputs({ { name = "HDMI 1", bound = "TV" },
				{ name = "HDMI 2", bound = bound }, { name = "HDMI 3", bound = "MEDIA SERVER WMW" } }))
		end
		c.add("inputs, capitals", raw.inputs({ { name = "HDMI 1", bound = "MEDIA STREAMER WMW" },
			{ name = "HDMI 2", bound = "AV RECEIVER WMX-9900" }, { name = "HDMI 3", bound = "GAME CONSOLE MWX" },
			{ name = "AV In", bound = "DISC PLAYER UDP-9" } }))
		for _, current in ipairs({ "android", "other", { name = LONGEST_INPUT }, { name = BOUND }, { var = BOUND },
			{ name = W }, nil }) do
			c.add("current input", raw.input(current, EPOCH))
		end
		for _, blanked in ipairs({ true, false }) do
			for _, how in ipairs({ "set", "stored" }) do
				for _, last in ipairs({ true, false }) do
					c.add("picture", raw.picture({ blanked = blanked, how = how, at = EPOCH, last_known = last }))
				end
			end
		end
		c.add("picture", raw.picture(nil))
		for i = 1, #MODELS do
			for j = 1, #NAMES do
				c.add("projector", raw.projector({ model = MODELS[i], sver = SVERS[math.min(i, #SVERS)], name = NAMES[j] }))
				c.add("projector", raw.projector({ name = NAMES[j] }))
			end
		end
		c.add("projector", raw.projector({}))
		for _, how in ipairs({ "arp", "ackn", "k01", "accepted", "override", "project", "odd" }) do
			c.add("mac " .. how, raw.mac({ mac = MAC1 .. " and more", how = how, at = EPOCH }))
		end
		c.add("mac mismatch", raw.mac({ verdict = "mismatch", stored = MAC1, arp = MAC2, reported = MAC2 }))
		c.add("mac mismatch", raw.mac({ verdict = "mismatch", mac = MAC1 }))
		c.add("mac none", raw.mac({}))
		c.add("address", raw.address_row({ address = IP, pending = true }))
		c.add("address", raw.address_row({ stopped = true }))
		c.add("driver version", raw.driver_version("99999-dev", false, "3.3.0.12345"))
		c.assert()
	end)

	it("Found Projectors: one answer whole, several as many as fit", function()
		local c = checker()
		local classes = { "this", "claimed", "eligible", "other_unit", "other_model", "not_ltv", "outside", "busy",
			"password", "unreachable", "odd" }
		local many = {}
		for _, class in ipairs(classes) do
			for _, model in ipairs({ MODEL, MODELS[2], W, "LTV", false }) do
				local item = { address = IP, mac = MAC1, class = class, model = model or nil, claimed_by = DEVICE,
					this = class == "odd" }
				c.add("found " .. class, raw.found({ item }, MS))
				many[#many + 1] = item
			end
		end
		c.add("found several", raw.found(many, MS, 99999))
		c.add("found two", raw.found({ many[1], many[2] }, MS))
		c.add("found none", raw.found({}, MS))
		c.assert()
		-- one answer shows its MAC whole, for the dealer to copy
		assert.truthy(raw.found({ { address = IP, mac = MAC1, class = "eligible" } }, MS):find(MAC1, 1, true))
	end)

	it("the last resort holds a row inside the field for a value nobody foresaw", function()
		local absurd = string.rep("x", 300)
		for _, text in ipairs({
			texts.status({ address = absurd, power = "UNREACHABLE", since = EPOCH }),
			texts.last_action({ cmd = "on", result = "landed", ms = 1e12, at = EPOCH }),
			texts.attention({ { key = "wrong_proxy", proxy = absurd, way_back = absurd } }),
			texts.inputs({ { name = absurd, bound = absurd } }),
			texts.projector({ model = absurd, sver = absurd, name = absurd }),
		}) do
			assert.is_true(texts.len(text) <= WIDTH, text)
		end
	end)
end)
