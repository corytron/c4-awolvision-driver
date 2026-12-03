-- Every word the driver shows in Composer (docs/v1-design.md, section 10):
-- Status, Last Action, Attention, the other read-only rows, and the values of
-- the variables and conditionals, so the same words are used everywhere (AV
-- A67). tests/spec/texts_spec.lua compares them exactly.
--
-- Pure: no C4 call, no state between calls. Times are the controller's local
-- hh:mm of an epoch in seconds (common/num.lua refuses an absurd one).
--
-- Every text says what happened and what to do. A MAC is shown whole only on
-- the MAC Address row (the project file keeps it as the backup of the learned
-- MAC, section 3.11, EC L15) and on Found Projectors (copied by the dealer);
-- everywhere else as its last two octets. No password or digest is read from
-- any record. The driver speaks the PJLink protocol; no text claims compliance.

local num = require("common.num")

local M = {}

M.MIN_OS = "3.3.0"
local SEP = " · "

-- The outcome record's reasons (section 4.15) as the phrase a Last Action line
-- ends with, the refusals that are faults, and the phrase for a key no module
-- emits: projector/texts_reasons.lua.
local reasons = require("projector.texts_reasons")
M.REASONS = reasons.REASONS
M.FAULTS = reasons.FAULTS
M.GENERIC = reasons.GENERIC

-- The power state (section 6.1) as the Composer word (section 3.5): the row,
-- POWER_STATE and the conditional's LIST item. awol.seen's words map too.
M.POWER = {
	UNKNOWN = "Unknown", OFF = "Off", WAKING = "Waking", BOOTING = "Starting", ON = "On",
	SHUTTING_DOWN = "Turning Off", UNREACHABLE = "Not Answering",
}
local SEEN_POWER = { on = "ON", off = "OFF", unreachable = "UNREACHABLE" }

M.KEY_NAMES = {
	up = "Up", down = "Down", left = "Left", right = "Right", ok = "OK", back = "Back",
	menu = "Menu", settings = "Settings", home = "Home",
}

-- Helpers -----------------------------------------------------------------------

function M.hhmm(epoch)
	return num.date("%H:%M", epoch, "--:--")
end

-- "…:53:01": the last two octets, whatever the case or separator.
function M.short_mac(mac)
	local hex = tostring(mac or ""):lower():gsub("[^0-9a-f]", "")
	if #hex ~= 12 then
		return "…"
	end
	return "…:" .. hex:sub(9, 10) .. ":" .. hex:sub(11, 12)
end

-- A duration: tenths under 10 s ("2.1 s", "7 s"), whole seconds above ("41 s").
function M.seconds(ms)
	ms = num.finite(ms)
	if ms == nil or ms < 0 then
		return nil
	end
	if ms >= 9950 then
		return string.format("%d s", math.floor(ms / 1000 + 0.5))
	end
	local tenths = math.floor(ms / 100 + 0.5)
	return string.format(tenths % 10 == 0 and "%d s" or "%.1f s", tenths / 10)
end

-- Whole seconds of a state still running: "35 s".
local function elapsed(ms)
	ms = num.finite(ms)
	return string.format("%d s", (ms and ms > 0) and math.floor(ms / 1000) or 0)
end

-- The firmware up to its build date, "V1.00.1A.20250506": the two fields after
-- it are not settled (section 5.4, C3).
function M.firmware(sver)
	sver = tostring(sver or "")
	local fields = {}
	for field in (sver .. "."):gmatch("([^.]*)%.") do
		fields[#fields + 1] = field
		if #fields > 1 and field:match("^%d%d%d%d%d%d%d%d$") then
			return table.concat(fields, ".")
		end
	end
	return sver
end

-- The phrase of a reason key; a key no module emits gets the generic phrase,
-- never the key itself.
local function phrase(key)
	if key == nil then
		return nil
	end
	return M.REASONS[key] or M.GENERIC
end

local function paren(text)
	return text and (" (" .. text .. ")") or ""
end

-- Words for the variables, conditionals and rows -------------------------------

function M.power(state)
	state = tostring(state or "UNKNOWN")
	return M.POWER[state] or M.POWER[SEEN_POWER[state:lower()] or ""] or "Unknown"
end

local function input_word(current, android, other)
	if type(current) == "table" then
		return current.name or current.var or tostring(current.video or "?")
	end
	return (current == "android" and android) or (current == "other" and other) or nil
end

-- CURRENT_INPUT (section 3.8): an input row, "android", "other" or nil. The
-- Android screen is "Android home or app" and an input not read "Unknown",
-- in the row and the variable alike (the coordinator's decisions (1) and (2)
-- of 2026-12-02, which the contract is corrected to).
function M.input_var(current)
	if type(current) == "table" then
		return current.var or current.name or "Unknown"
	end
	return input_word(current, "Android home or app", "Other") or "Unknown"
end

-- The Current Input row (section 10.4).
function M.input(current, since)
	local text = input_word(current, "Android home or app", "Other source")
	if text == nil then
		return "Unknown"
	end
	return text .. (num.timestamp(since) and (" (since " .. M.hhmm(since) .. ")") or "")
end

-- Status (section 10.1), the first case that applies. s = { os_old, min_os, address, held,
-- other_line, power = <section 6.1 state>, elapsed_ms, since, input = row | "android" |
-- "other" | nil, pjlink = <PJLink health state>, wake_failed_at = epoch, wake_again }
local DEGRADED = {
	busy = " (PJLink busy)", resting = " (PJLink busy)", off = " (PJLink switched off)",
	auth_required = " (PJLink password needed)", auth_rejected = " (PJLink password needed)",
}

function M.status(s)
	s = type(s) == "table" and s or {}
	local address, power = s.address, s.power or "UNKNOWN"
	if s.os_old then
		return "Needs controller OS " .. (s.min_os or M.MIN_OS) .. " or later"
	elseif address == nil or address == "" then
		return "No address: identify the projector under Connections ▸ Network"
	elseif s.held then
		return address .. " answers as another device: no command is sent (reads continue)"
	elseif s.other_line then
		return "Another AWOL projector line answers at " .. address .. ": this driver controls the LTV series"
	elseif power == "WAKING" then
		return "Waking the projector (" .. elapsed(s.elapsed_ms) .. ")"
	elseif power == "BOOTING" then
		return "Projector starting (" .. elapsed(s.elapsed_ms) .. ")"
	elseif power == "ON" then
		return "On, " .. (input_word(s.input, "Android home or app", "other source") or "input not read")
			.. (DEGRADED[s.pjlink or ""] or "")
	elseif power == "SHUTTING_DOWN" then
		return s.wake_again and "Turning off; will wake again" or ("Turning off (" .. elapsed(s.elapsed_ms) .. ")")
	elseif power == "OFF" then
		-- after a failed wake too: the failure is in Last Action and Attention (section 10.1)
		return "Off since " .. M.hhmm(s.since)
	elseif power == "UNREACHABLE" then
		return "Not answering as a projector at " .. address .. " since " .. M.hhmm(s.since)
	end
	return "Reading the projector at " .. address .. "…"
end

-- Last Action (section 10.2): "hh:mm <what>: <outcome>[ in <n> s][ (<detail>)]" --------

local NO_ANSWER_CAUSES = "Wake-on-LAN off in the projector's menu, power, cable, another network segment, "
	.. "or it was shut down fully"

local function in_secs(r)
	local secs = M.seconds(r.ms)
	return secs and (" in " .. secs) or ""
end

-- What the projector showed when an input was not confirmed.
local function seen_hint(seen)
	if seen == "android" then
		return " (Android home in front?)"
	elseif seen == "other" then
		return " (the projector shows another source)"
	end
	return (type(seen) == "string" and seen ~= "") and (" (the projector shows " .. seen .. ")") or ""
end

local function not_confirmed(d)
	return " not confirmed after " .. tostring(d.tries or "several") .. " tries" .. seen_hint(d.seen)
end

-- An On's input step: projector/power.lua passes the input sequence's detail
-- as d.input_detail (its reason, tries and what was seen).
local function on_text(r, d)
	local result, reason = r.result, r.reason
	local step = type(d.input_detail) == "table" and d.input_detail or d
	if result == "landed" and reason == "already_on" then
		return "On: already on" .. paren(d.input and (d.input .. " confirmed"))
	elseif result == "landed" then
		return "On: landed" .. in_secs(r) .. paren(d.input and (d.input .. " confirmed"))
	elseif result == "accepted" then
		local why = (reason == "input_not_confirmed" and step.reason) or reason
		return "On: accepted" .. in_secs(r) .. " (" .. (d.input and (d.input .. " not confirmed: ") or "")
			.. (phrase(why ~= "input_not_confirmed" and why or nil) or "no read-back") .. ")"
	elseif result == "superseded" then
		return (reason == nil or reason == "superseded_by_off") and "On cancelled by Off"
			or ("On: cancelled (" .. phrase(reason) .. ")")
	elseif result == "refused" and reason == "startup_guard" then
		return "On at Director start: not acted on (a restart must not switch the projector on)"
	elseif result == "refused" and reason == "dropped_at_start" then
		return "On: dropped (interrupted by a Director start)"
	elseif result == "refused" then
		return "On: not sent: " .. (phrase(reason) or "refused")
	elseif reason == "input_not_confirmed" or (reason == "input_failed" and step.reason == "input_not_confirmed") then
		return "On: the projector is on, " .. (d.input or "the input") .. not_confirmed(step)
	elseif reason == "input_failed" then
		return "On: the projector is on, " .. (d.input or "the input") .. " failed: " .. (phrase(step.reason) or "no detail")
	elseif reason == "no_answer" then
		return "On: failed: no answer " .. (M.seconds(d.after_ms or r.ms) or "long") .. " after Wake-on-LAN ("
			.. NO_ANSWER_CAUSES .. ")"
	end
	return "On: failed: " .. (phrase(reason) or "no detail")
end

local function off_text(r, d)
	local result, reason = r.result, r.reason
	if result == "landed" and reason == "already_off" then
		return "Off: already off"
	elseif result == "landed" or result == "accepted" then
		return "Off: " .. result .. in_secs(r)
	elseif result == "superseded" then
		return (reason == nil or reason == "superseded_by_on") and "Off cancelled by On"
			or ("Off: cancelled (" .. phrase(reason) .. ")")
	elseif result == "refused" then
		return "Off: not sent: " .. (phrase(reason) or "refused")
	elseif reason == "still_answering" then
		local head = "Off: failed: still answering " .. (M.seconds(d.after_ms or r.ms) or "long")
		if d.path == "shutdown" then
			return head .. " after the shutdown; not repeated"
		end
		return head .. " after the standby; not repeated (a second press could turn it back on)"
	elseif reason == "no_fresh_answer" then
		-- d.cause: why the reads before the off gave no answer (a key of texts.REASONS)
		return "Off: failed: the projector gave no answer to confirm it is on" .. paren(d.cause and phrase(d.cause))
			.. "; the " .. (d.path == "shutdown" and "shutdown" or "standby") .. " was not sent"
	end
	return "Off: failed: " .. (phrase(reason) or "no detail")
end

local function input_text(r, d)
	local name, result, reason = r.what or d.input or "Input", r.result, r.reason
	if result == "refused" and reason == "no_input" and d.id ~= nil then
		return "Not switched: no input " .. tostring(d.id) .. " on this projector"
	elseif result == "refused" and (reason == "no_input" or reason == "no_input_given") then
		return "Not switched: the command named no input"
	elseif result == "landed" then
		return name .. ": landed" .. in_secs(r)
	elseif result == "accepted" then
		return name .. ": accepted by the projector, not confirmed (" .. (phrase(reason) or "no read-back") .. ")"
	elseif result == "superseded" then
		return name .. ": cancelled (a later input replaced it)"
	elseif result == "refused" then
		return name .. ": not sent: " .. (phrase(reason) or "refused")
	elseif reason == "input_not_confirmed" then
		return name .. ": failed:" .. not_confirmed(d)
	end
	return name .. ": failed: " .. (phrase(reason) or "no detail")
end

local function blank_text(r, d)
	-- a Toggle is named as asked; its record's what is the state it set (section 4.12)
	local head = "Picture blank " .. (d.toggle and "Toggle" or tostring(r.what or "?")) .. ": "
	local stored = d.stored and paren("the projector stores " .. tostring(d.stored)
		.. (r.reason == "stored_other" and " after one re-send" or "")) or nil
	local result = r.result
	if result == "landed" then
		return head .. result .. (stored or "")
	elseif result == "accepted" then
		return head .. "accepted, not confirmed" .. paren(phrase(r.reason) or "no read-back")
	elseif result == "refused" then
		return head .. "not sent" .. paren(phrase(r.reason) or "refused")
	elseif result == "superseded" then
		return head .. "cancelled (a later command replaced it)"
	elseif d.toggle and r.reason == "not_read" then
		return head .. "failed (the stored value could not be read)"
	end
	return head .. "failed" .. (stored or paren(phrase(r.reason) or "no detail"))
end

local HOLD_ENDED = { released = "released", cap = "stopped at the hold limit", another_key = "another key was pressed" }

local function key_text(r, d)
	local head = "Key " .. (M.KEY_NAMES[r.what] or tostring(r.what or "?"))
	if d.hold then
		head = head .. " held"
	end
	local result, reason = r.result, r.reason
	if reason == "no_reply" then
		return head .. ": no answer in " .. (M.seconds(d.ms or r.ms) or "time") .. ": it may have been pressed; not repeated"
	elseif d.hold and (result == "accepted" or result == "landed") then
		local n = tonumber(d.presses) or 0
		return head .. ": " .. n .. (n == 1 and " press" or " presses") .. " accepted" .. paren(HOLD_ENDED[d.ended])
	elseif result == "accepted" or result == "landed" then
		return head .. ": accepted"
	elseif result == "refused" then
		return head .. ": " .. (reason == "key_in_flight" and "dropped" or "not sent") .. paren(phrase(reason) or "refused")
	elseif result == "superseded" then
		return head .. ": cancelled (a later key replaced it)"
	end
	return head .. ": failed" .. paren(phrase(reason) or "no detail")
end

-- Section 10.2 for volume (its "…" stands for "Not supported by the
-- projector", as the manual reads it), section 4.16 for input cycling.
local function unsupported_text(r)
	if r.reason == "choose_input" then
		return "Not supported: choose an input"
	elseif r.reason == "volume" then
		return "Not supported by the projector: " .. phrase(r.reason)
	end
	return "Not supported by the projector: " .. tostring(r.what or "?")
end

-- A change outside Control4: cmd "outside" with what "on" | "off", or
-- projector/power.lua's record with cmd "on" | "off" and from "outside"
-- (reason "outside", or "found_on" / "found_off" at a start).
local OUTSIDE = {
	on = { "Turned on outside Control4", found_on = "found on at the start, after being off",
		answering_again = "answering again" },
	off = { "Turned off outside Control4", default = "remote, timer or power",
		found_off = "found off at the start, after being on",
		not_answering = "not answering: remote, timer, power or network" },
}

local function outside_text(r)
	local t = OUTSIDE[tostring((r.cmd == "outside" and r.what) or r.cmd or "off"):lower()] or OUTSIDE.off
	return t[1] .. paren(t[r.reason or "default"] or t.default)
end

local START = { DIT_STARTUP = "Director started", DIT_ADDING = "Added", DIT_LOADED = "Loaded" }
local START_POWER = { on = "projector on", off = "projector off", unreachable = "projector not answering" }

local function start_text(r, d)
	local head = START[r.what] or "Started"
	if r.what == "DIT_UPDATING" then
		head = d.build and ("Updated to build " .. tostring(d.build)) or "Updated"
	end
	local power = d.power and tostring(d.power):lower()
	local tail = START_POWER[power] or "projector not read yet"
	if power == "on" and d.input then
		tail = tail .. ", " .. d.input
	end
	return head .. "; " .. tail .. (d.resumed and " (an interrupted On resumes)" or "")
end

-- Test Connection's parts: PJLink, 4660, the MAC check, the firmware.
local PJLINK_SEEN = {
	busy = "PJLink busy (another system)", resting = "PJLink not tried (resting after busy answers)",
	auth_required = "PJLink asks for a password", auth_rejected = "PJLink password refused",
	not_pjlink = "PJLink not answering as PJLink", refused = "PJLink refused", silent = "PJLink not answering",
	off = "PJLink switched off", none = "PJLink not tried", unusable = "PJLink not usable now",
}
local K01_SEEN = {
	refused = "4660 refused", silent = "4660 not answering", none = "4660 not tried",
	mute = "4660 not responding", unusable = "4660 not usable now",
}
local VERDICTS = {
	same = "same", learned = "learned", unverified = "not verified: no ARP entry",
	mismatch = "another device", unknown = "not checked",
}

local function test_text(d)
	local pj, k = d.pjlink or {}, d.k01 or {}
	local parts = {
		pj.seen == "answer" and ("PJLink answers" .. paren(M.seconds(pj.ms)))
			or PJLINK_SEEN[pj.seen or "none"] or ("PJLink " .. tostring(pj.seen)),
		k.seen == "answer" and "4660 answers" or K01_SEEN[k.seen or "none"] or ("4660 " .. tostring(k.seen)),
		d.mac and ("MAC " .. M.short_mac(d.mac) .. paren(VERDICTS[d.verdict or "unknown"] or tostring(d.verdict)))
			or "MAC not known",
	}
	if d.sver and d.sver ~= "" then
		parts[#parts + 1] = "firmware " .. M.firmware(d.sver)
	end
	return "Test Connection: " .. table.concat(parts, ", ")
end

local function action_text(r, d)
	local what = r.what or "Action"
	if what == "Test Connection" and r.result ~= "refused" then
		return test_text(d)
	elseif r.result == "refused" or r.result == "failed" then
		return what .. ": not done" .. paren(phrase(r.reason) or "refused")
	elseif what == "Find Projector" then
		local n = tonumber(d.count) or 0
		if n == 0 then
			return "Find Projector: no answers in " .. (M.seconds(d.window_ms or 5000) or "5 s")
		end
		return "Find Projector: " .. n .. (n == 1 and " answer" or " answers")
	elseif what == "Use This Projector" and d.was ~= nil and d.was == d.mac then
		return "Use This Projector: still " .. M.short_mac(d.mac) .. " (the same projector answers)"
	elseif what == "Use This Projector" then
		return "Use This Projector: now " .. M.short_mac(d.mac) .. " ("
			.. (d.was and ("was " .. M.short_mac(d.was) .. "; ") or "") .. "Use Previous Projector undoes it)"
	elseif what == "Use Previous Projector" then
		return "Use Previous Projector: now " .. M.short_mac(d.mac) .. paren(d.was and ("was " .. M.short_mac(d.was)))
	end
	return what .. ": " .. tostring(r.result or "done") .. paren(phrase(r.reason))
end

local BY_CMD = {
	on = on_text, off = off_text, input = input_text, blank = blank_text, key = key_text,
	unsupported = unsupported_text, outside = outside_text, start = start_text, action = action_text,
	debug = function(_, d)
		return "Debug Mode turned itself off after " .. tostring(d.hours or 8) .. " hours"
	end,
}

-- record = { cmd, what, result, reason, detail, ms, at, from } (section 4.15).
function M.last_action(record)
	local r = type(record) == "table" and record or {}
	local d = type(r.detail) == "table" and r.detail or {}
	local fn = r.from == "outside" and outside_text or BY_CMD[r.cmd]
	local text = fn and fn(r, d) or (tostring(r.what or r.cmd or "Command") .. ": " .. tostring(r.result or "done")
		.. in_secs(r) .. paren(phrase(r.reason)))
	return num.timestamp(r.at) and (M.hhmm(r.at) .. " " .. text) or text
end

-- Attention (section 10.3): one item per line, joined; "None" when empty --------------

local ATTENTION = {
	pjlink_off = "PJLink is switched off on the projector: switch it on in Settings ▸ General ▸ PJLink "
		.. "(laser blank, Home and every read-back need it)",
	password_needed = "The projector asks for a PJLink password: enter it in PJLink Password",
	password_refused = "The PJLink password was refused: correct PJLink Password, or clear the password in "
		.. "the projector's PJLink menu",
	pjlink_held = "The projector's PJLink port is held by another system (AWOL's driver, Home Assistant or a "
		.. "scanner?); commands use its second port meanwhile",
	hung = "The projector's software is not responding; AWOL's manual says to unplug it for a minute",
	another_device = "Another device answers at {address} (MAC {seen}, not {stored}): if the projector was "
		.. "replaced, Use This Projector; else correct the address",
	moved = "The projector now answers at {address}: type that address in Connections ▸ Network (and reserve "
		.. "it in the router)",
	settings_reset = "The projector's settings look reset{firmware}: switch PJLink on, set its PJLink remote IP "
		.. "to {controller}, check Wake-on-LAN, Default Source and CEC",
	wake_failed = "Wake-on-LAN got no answer: check Settings ▸ Network ▸ WOL, the projector's power and its cable",
	no_mac = "Switch the projector on once with its remote so the driver learns its MAC, or type its wired MAC "
		.. "in MAC Address Override",
	other_segment = "The projector is on another network segment: Wake-on-LAN cannot reach it unless the router "
		.. "relays it",
	wifi = "The projector seems to be on Wi-Fi: Wake-on-LAN is not confirmed there; use its wired network",
	notifications = "Instant updates off: set the projector's PJLink remote IP to {controller}",
	udp_taken = "Instant updates off: another driver holds UDP 4352 on this controller",
	controller_moved = "This controller is now {controller}: set the projector's PJLink remote IP to it",
}
M.ATTENTION_KEYS = {}
for key in pairs(ATTENTION) do
	M.ATTENTION_KEYS[key] = true
end

-- The placeholders of the items above, from the item's fields.
local FIELDS = {
	address = function(i) return tostring(i.address or "the address") end,
	controller = function(i) return tostring(i.controller or "this controller") end,
	seen = function(i) return M.short_mac(i.seen) end,
	stored = function(i) return M.short_mac(i.stored) end,
	firmware = function(i)
		if i.old and i.new and i.old ~= i.new then
			return " (firmware " .. M.firmware(i.old) .. " → " .. M.firmware(i.new) .. ")"
		end
		return (i.new or i.old) and (" (firmware " .. M.firmware(i.new or i.old) .. ")") or ""
	end,
}

-- One item, { key = <above>, <its fields> } or the key alone.
function M.attention_item(item)
	item = type(item) == "string" and { key = item } or item
	if type(item) ~= "table" or item.key == nil then
		return nil
	end
	local template = ATTENTION[item.key]
	if template == nil then
		return "Something needs attention that this driver does not describe: see the Lua log"
	end
	return (template:gsub("{(%w+)}", function(field)
		return FIELDS[field](item)
	end))
end

function M.attention(items)
	local lines, seen = {}, {}
	for _, item in ipairs(type(items) == "table" and items or {}) do
		local line = M.attention_item(item)
		if line and not seen[line] then
			seen[line] = true
			lines[#lines + 1] = line
		end
	end
	return #lines == 0 and "None" or table.concat(lines, SEP)
end

-- The other rows (section 10.4) ---------------------------------------------------------

local PORT_WORDS = {
	unknown = "not tried yet", ok = "answering", off = "switched off", auth_required = "password needed",
	auth_rejected = "password refused", not_pjlink = "answers, but not as PJLink", refused = "refused",
	silent = "not answering", mute = "not responding",
}

-- health = { pjlink = transport:health("pjlink"), k01 = transport:health("k01"),
--            udp = listener:status() | nil, now = ms, epoch = s }
function M.ports(health)
	health = type(health) == "table" and health or {}
	local now, epoch = num.finite(health.now), num.finite(health.epoch)
	local pj, k, udp = health.pjlink or {}, health.k01 or {}, health.udp
	local pj_text = PORT_WORDS[pj.state or "unknown"] or tostring(pj.state)
	if pj.state == "busy" or pj.state == "resting" then
		local since = num.finite(pj.since)
		pj_text = "busy (another system" .. ((now and since) and (", " .. elapsed(now - since)) or "") .. ")"
	end
	local udp_text = "off"
	if type(udp) == "table" and udp.bound then
		local last = type(udp.last) == "table" and udp.last or {}
		local at = num.finite(last.epoch)
		if at == nil and num.finite(last.at) and now and epoch then
			at = epoch - (now - last.at) / 1000
		end
		udp_text = "listening" .. paren(at and ("last " .. M.hhmm(at)))
	elseif type(udp) == "table" and udp.err == "switched off" then
		udp_text = "switched off (polling only)"
	elseif type(udp) == "table" then
		udp_text = udp.err and "held by another driver" or "not listening"
	end
	return "PJLink: " .. pj_text .. SEP .. "4660: " .. (PORT_WORDS[k.state or "unknown"] or tostring(k.state))
		.. SEP .. "UDP 4352: " .. udp_text
end

-- picture:state() = { blanked, how = "set" | "stored", at }
function M.picture(state)
	if type(state) ~= "table" or state.blanked == nil then
		return "Not read"
	elseif state.blanked and state.how == "set" then
		return "Blanked by Control4 at " .. M.hhmm(state.at)
	elseif state.blanked then
		return "Stored by the projector as blanked; not set by this driver"
	end
	return "Shown" .. paren((state.how == "set" and num.timestamp(state.at)) and ("set " .. M.hhmm(state.at)) or nil)
end

-- The Projector row from the identity strings { model, sver, name } (identity:info()).
function M.projector(t)
	t = type(t) == "table" and t or {}
	local parts = {}
	for _, part in ipairs({ { "", t.model }, { "firmware ", t.sver and M.firmware(t.sver) }, { "name ", t.name } }) do
		if part[2] and part[2] ~= "" then
			parts[#parts + 1] = part[1] .. part[2]
		end
	end
	return #parts == 0 and "Not read yet" or table.concat(parts, ", ")
end

-- The MAC Address row from identity:info() = { mac, how, at, stored, arp, reported, verdict }.
local HOW = {
	arp = "learned %s from the controller's ARP table", ackn = "learned %s from the projector's own report",
	k01 = "learned %s from the projector", accepted = "accepted %s with Use This Projector",
}
function M.mac(m)
	m = type(m) == "table" and m or {}
	if m.verdict == "mismatch" then
		return "stored " .. M.short_mac(m.stored or m.mac) .. SEP .. "ARP " .. (m.arp and M.short_mac(m.arp) or "none")
			.. SEP .. "projector reports " .. (m.reported and M.short_mac(m.reported) or "nothing")
	elseif not m.mac then
		return "Not known yet"
	elseif m.how == "override" then
		return tostring(m.mac) .. " (typed in MAC Address Override)"
	elseif m.how == "project" then
		return tostring(m.mac) .. " (from the saved project)"
	end
	return tostring(m.mac) .. paren(HOW[m.how] and string.format(HOW[m.how], num.date("%Y-%m-%d", m.at)))
end

-- Found Projectors: { { ip, mac, this = bool }, ... }
function M.found(list, window_ms)
	local parts = {}
	for _, item in ipairs(type(list) == "table" and list or {}) do
		parts[#parts + 1] = tostring(item.ip) .. " " .. tostring(item.mac) .. (item.this and " (this projector)" or "")
	end
	return #parts == 0 and ("No answers in " .. (M.seconds(window_ms or 5000) or "5 s")) or table.concat(parts, SEP)
end

-- Inputs: { { name = "HDMI 1", bound = "AV Receiver" | nil }, ... }
function M.inputs(list)
	local parts = {}
	for _, item in ipairs(type(list) == "table" and list or {}) do
		local bound = (item.bound ~= nil and item.bound ~= "") and tostring(item.bound) or "nothing bound"
		parts[#parts + 1] = tostring(item.name) .. ": " .. bound
	end
	return table.concat(parts, SEP)
end

function M.driver_version(version, os_ok, min_os)
	version = tostring(version or "")
	if os_ok == false then
		return version .. ": needs controller OS " .. (min_os or M.MIN_OS) .. " or later"
	end
	return version
end

return M
