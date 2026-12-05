-- The Last Action builders (docs/v1-design.md section 10.2; cut out of texts.lua as a pure move first, V61, then
-- amended by section 10.6): one line for each outcome record of section 4.15, "hh:mm <what>: <outcome>[ in <n>
-- s][ (<detail>)]". texts.lua exposes `last_action` over this file.
--
--   records.last_action(record, plug) -> text
--       record = { cmd, what, result, reason, detail, ms, at, from } (section 4.15); plug(r, d) is the optional
--       hook of texts.lua for the records of the address, audio and Use This Address texts (texts_address.lua and
--       texts_audio.lua): it returns a text or nil, and an error in it is ignored, so a record always ends in text.
--   records.KEY_NAMES                     the key words of Send Key (texts.KEY_NAMES)
--
-- The 2026-12-03 amendments live here as three changes of the On line: a landed On that waited names the Power
-- On Delay (detail.report_s), an input that did not stay says what it switched to (reason input_reverted,
-- detail.reverted), and the count of a failed input is the number of sets made (detail.sets, up to 12).
--
-- Beta 3 (G3, docs/projector-driver-design.md §11): every line fits Composer's field (texts_reasons.WIDTH and FIELD)
-- with its time, its variable parts at their longest (a name nobody foresaw cut by texts_reasons.name, so one in
-- capitals is cut shorter) and any reason phrase (PHRASE_MAX); the causes and the advice the lines
-- once carried in parentheses are the manual's (its Last Action table), and each line is logged with its reason key.
--
-- Pure: no C4 call, no state between calls (layers: texts_reasons <- texts_timing <- this file).

local num = require("common.num")
local words = require("projector.texts_reasons")
local timing = require("projector.texts_timing")

local M = {}

local hhmm, seconds, short_mac = words.hhmm, words.seconds, words.short_mac
local phrase, paren, count, clip, name_of = words.phrase, words.paren, words.count, words.clip, words.name
local input_name = timing.input_name

M.KEY_NAMES = {
	up = "Up", down = "Down", left = "Left", right = "Right", ok = "OK", back = "Back",
	menu = "Menu", settings = "Settings", home = "Home",
}

local function in_secs(r)
	local secs = seconds(r.ms)
	return secs and (" in " .. secs) or ""
end

-- What the projector showed when an input was not confirmed.
local function seen_hint(seen)
	if seen == "android" then
		return " (Android in front?)"
	elseif seen == "other" then
		return " (shows another source)"
	end
	return (type(seen) == "string" and seen ~= "") and (" (shows " .. input_name(seen) .. ")") or ""
end

-- ", 3 tries": the sets made (detail.sets, up to 12; the older detail.tries is the same number). A count that is not
-- a number, or is out of range, is not shown.
local function tries_of(d)
	local n = count(d.sets, 1, 99) or count(d.tries, 1, 99)
	if n == nil then
		return ""
	end
	return n == 1 and ", 1 try" or (", " .. n .. " tries")
end

local function not_confirmed(d)
	return " not confirmed" .. tries_of(d) .. seen_hint(d.seen)
end

-- The parenthesis of a landed On: the input read back, and the delay Control4's notification waited for.
local function landed_detail(d)
	local parts = {}
	if d.input then
		parts[1] = input_name(d.input) .. " confirmed"
	end
	local told = timing.told_after(d)
	if told then
		parts[#parts + 1] = told
	end
	return #parts > 0 and table.concat(parts, "; ") or nil
end

-- An On's input step: projector/power.lua passes the input sequence's detail
-- as d.input_detail (its reason, tries and what was seen).
local function on_text(r, d)
	local result, reason = r.result, r.reason
	local step = type(d.input_detail) == "table" and d.input_detail or d
	if result == "landed" and reason == "already_on" then
		return "On: already on" .. paren(landed_detail(d))
	elseif result == "landed" then
		return "On: landed" .. in_secs(r) .. paren(landed_detail(d))
	elseif result == "accepted" then
		local why = (reason == "input_not_confirmed" and step.reason) or reason
		return "On: accepted (" .. (d.input and (input_name(d.input) .. ": ") or "")
			.. (phrase(why ~= "input_not_confirmed" and why or nil) or "no read-back") .. ")"
	elseif result == "superseded" then
		return (reason == nil or reason == "superseded_by_off") and "On cancelled by Off"
			or ("On: cancelled (" .. phrase(reason) .. ")")
	elseif result == "refused" and reason == "startup_guard" then
		return "On at Director start: not acted on"
	elseif result == "refused" and reason == "dropped_at_start" then
		return "On: dropped (Director restarted)"
	elseif result == "refused" then
		return "On: not sent: " .. (phrase(reason) or "refused")
	elseif reason == "input_reverted" then
		return "On: " .. timing.reverted_text(d.input, d.reverted or step.reverted)
	elseif reason == "input_not_confirmed" or (reason == "input_failed" and step.reason == "input_not_confirmed") then
		return "On: " .. input_name(d.input) .. not_confirmed(step)
	elseif reason == "input_failed" then
		return "On: " .. input_name(d.input) .. " failed (" .. (phrase(step.reason) or "no detail") .. ")"
	elseif reason == "no_answer" then
		return "On: failed: no answer " .. (seconds(d.after_ms or r.ms) or "long") .. " after Wake-on-LAN"
	end
	return "On: failed: " .. (phrase(reason) or "no detail")
end

-- The off's detail says whether the OK that confirms the projector's power-off screen was pressed (detail.ok, set
-- by power_confirm.lua; absent when the off never reached it): only a pressed OK is worth a word.
local function off_text(r, d)
	local result, reason = r.result, r.reason
	if result == "landed" and reason == "already_off" then
		return "Off: already off"
	elseif result == "landed" or result == "accepted" then
		return "Off: " .. result .. in_secs(r) .. (d.ok == true and " (power-off screen: OK pressed)" or "")
	elseif result == "superseded" then
		return (reason == nil or reason == "superseded_by_on") and "Off cancelled by On"
			or ("Off: cancelled (" .. phrase(reason) .. ")")
	elseif result == "refused" then
		return "Off: not sent: " .. (phrase(reason) or "refused")
	elseif reason == "still_answering" then
		-- never repeated: a second standby could turn the projector back on (the manual says so)
		return "Off: failed: answers " .. (seconds(d.after_ms or r.ms) or "long") .. " after "
			.. (d.path == "shutdown" and "shutdown" or ("standby" .. (d.ok == true and "+OK" or ""))) .. "; not repeated"
	elseif reason == "not_sent" and tonumber(d.waited_ms) then
		-- the standby is a 4660 frame and 4660 stayed closed for OFF_K01_WAIT_MS (power_seq.lua off_waits_for_k01)
		return "Off: failed: 4660 did not open in " .. (seconds(d.waited_ms) or "time") .. "; nothing sent"
	elseif reason == "no_fresh_answer" then
		-- d.cause: why the reads before the off gave no answer (a key of texts.REASONS); the standby (or the
		-- shutdown) was not sent
		return "Off: failed, nothing sent (" .. (phrase(d.cause) or phrase(reason)) .. ")"
	end
	return "Off: failed: " .. (phrase(reason) or "no detail")
end

local function input_text(r, d)
	local name, result, reason = input_name(r.what or d.input or "Input"), r.result, r.reason
	if result == "refused" and reason == "no_input" and d.id ~= nil then
		return "Not switched: no input " .. clip(d.id, 5) .. " on this projector"
	elseif result == "refused" and (reason == "no_input" or reason == "no_input_given") then
		return "Not switched: the command named no input"
	elseif result == "landed" then
		return name .. ": landed" .. in_secs(r)
	elseif result == "accepted" then
		return name .. ": accepted (" .. (phrase(reason) or "no read-back") .. ")"
	elseif result == "superseded" then
		return name .. ": cancelled (a later input replaced it)"
	elseif result == "refused" then
		return name .. ": not sent: " .. (phrase(reason) or "refused")
	elseif reason == "input_not_confirmed" then
		return name .. ":" .. not_confirmed(d)
	end
	return name .. ": failed: " .. (phrase(reason) or "no detail")
end

local function blank_text(r, d)
	-- a Toggle is named as asked; its record's what is the state it set (section 4.12)
	local head = "Blank " .. (d.toggle and "Toggle" or clip(r.what or "?", 6)) .. ": "
	local stored = d.stored and paren("stores " .. clip(d.stored, 6)
		.. (r.reason == "stored_other" and " after a re-send" or "")) or nil
	local result = r.result
	if result == "landed" then
		return head .. result .. (stored or "")
	elseif result == "accepted" then
		return head .. "accepted" .. paren(phrase(r.reason) or "no read-back")
	elseif result == "refused" then
		return head .. "not sent" .. paren(phrase(r.reason) or "refused")
	elseif result == "superseded" then
		return head .. "cancelled (a later command replaced it)"
	elseif d.toggle and r.reason == "not_read" then
		return head .. "failed (stored value not read)"
	end
	return head .. "failed" .. (stored or paren(phrase(r.reason) or "no detail"))
end

local HOLD_ENDED = { released = "released", cap = "hold limit", another_key = "another key" }

local function key_text(r, d)
	local head = "Key " .. (M.KEY_NAMES[r.what] or name_of(r.what or "?", 8))
	if d.hold then
		head = head .. " held"
	end
	local result, reason = r.result, r.reason
	if reason == "no_reply" then
		-- it may have been pressed, so it is never repeated (the manual says so)
		return head .. ": no answer in " .. (seconds(d.ms or r.ms) or "time") .. ", not repeated"
	elseif d.hold and (result == "accepted" or result == "landed") then
		local n = count(d.presses, 0, 9999) or 0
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
		return "Not supported: " .. phrase(r.reason)
	end
	return "Not supported by the projector: " .. name_of(r.what or "?", 26)
end

-- A change outside Control4: cmd "outside" with what "on" | "off", or
-- projector/power.lua's record with cmd "on" | "off" and from "outside"
-- (reason "outside", or "found_on" / "found_off" at a start).
local OUTSIDE = {
	on = { "Turned on outside Control4", found_on = "found on at the start", answering_again = "answering again" },
	off = { "Turned off outside Control4", default = "remote, timer or power", found_off = "found off at the start",
		not_answering = "stopped answering" },
}

local function outside_text(r)
	local t = OUTSIDE[tostring((r.cmd == "outside" and r.what) or r.cmd or "off"):lower()] or OUTSIDE.off
	return t[1] .. paren(t[r.reason or "default"] or t.default)
end

local START = { DIT_STARTUP = "Director started", DIT_ADDING = "Added", DIT_LOADED = "Loaded" }
local START_POWER = { on = "on", off = "projector off", unreachable = "not answering" }

-- "Updated to build 51; on, HDMI 2": the input is cut to what is left of the field after the rest.
local function start_text(r, d)
	local head = START[r.what] or "Started"
	if r.what == "DIT_UPDATING" then
		head = d.build and ("Updated to build " .. clip(d.build, 9)) or "Updated"
	end
	local power = d.power and tostring(d.power):lower()
	local tail = START_POWER[power] or "not read yet"
	local resumed = d.resumed and "; On resumes" or ""
	if power == "on" and d.input then
		-- "hh:mm " comes before the line
		local frame = "00:00 " .. head .. "; on, " .. resumed
		tail = tail .. ", " .. clip(d.input, words.WIDTH - words.len(frame), words.FIELD - words.width(frame))
	end
	return head .. "; " .. tail .. resumed
end

-- Test Connection's parts: PJLink, 4660, the MAC check, in the words of Control Ports (texts.lua's PORT_WORDS) where
-- they are the same; the firmware is the Projector row's.
local PJLINK_SEEN = {
	busy = "busy", resting = "resting", auth_required = "password set", auth_rejected = "bad password",
	not_pjlink = "not PJLink", refused = "refused", silent = "silent", off = "switched off", none = "not tried",
	unusable = "unusable",
}
local K01_SEEN = {
	refused = "refused", silent = "silent", none = "not tried", mute = "no reply", unusable = "unusable",
}
local VERDICTS = {
	same = "same", learned = "learned", unverified = "no ARP entry", mismatch = "other device", unknown = "not checked",
}

local function test_text(d)
	local pj, k = d.pjlink or {}, d.k01 or {}
	local parts = {
		"PJLink " .. (pj.seen == "answer" and ("ok " .. (seconds(pj.ms) or "")):gsub("%s+$", "")
			or PJLINK_SEEN[pj.seen or "none"] or name_of(pj.seen, 10)),
		"4660 " .. (k.seen == "answer" and "answering" or K01_SEEN[k.seen or "none"] or name_of(k.seen, 8)),
		d.mac and ("MAC " .. (VERDICTS[d.verdict or "unknown"] or name_of(d.verdict, 12))) or "MAC not known",
	}
	return "Test: " .. table.concat(parts, ", ")
end

local function action_text(r, d)
	-- the actions are named as driver.xml names them; one nobody foresaw is cut as a name (texts_reasons.name)
	local raw = r.what or "Action"
	local what = name_of(raw, 22)
	if raw == "Test Connection" and r.result ~= "refused" then
		return test_text(d)
	elseif r.result == "refused" or r.result == "failed" then
		-- an action has nothing to land: a reason after its name says it was not done
		return what .. ": " .. (phrase(r.reason) or "not done")
	elseif raw == "Find Projector" then
		local n = count(d.count, 0, 9999) or 0
		if n == 0 then
			return "Find Projector: no answers in " .. (seconds(d.window_ms or 5000) or "5 s")
		end
		return "Find Projector: " .. n .. (n == 1 and " answer" or " answers")
	elseif raw == "Use This Projector" and d.was ~= nil and d.was == d.mac then
		return "Use This Projector: still " .. short_mac(d.mac) .. " (the same one answers)"
	elseif raw == "Use This Projector" then
		return "Use This Projector: now " .. short_mac(d.mac) .. paren(d.was and ("was " .. short_mac(d.was)))
	elseif raw == "Use Previous Projector" then
		return "Use Previous Projector: now " .. short_mac(d.mac) .. paren(d.was and ("was " .. short_mac(d.was)))
	end
	return name_of(raw, 16) .. ": " .. clip(r.result or "done", 10) .. paren(phrase(r.reason))
end

local BY_CMD = {
	on = on_text, off = off_text, input = input_text, blank = blank_text, key = key_text,
	unsupported = unsupported_text, outside = outside_text, start = start_text, action = action_text,
	debug = function(_, d)
		return "Debug Mode turned itself off after " .. (count(d.hours, 0, 999) or 8) .. " hours"
	end,
}

-- record = { cmd, what, result, reason, detail, ms, at, from } (section 4.15).
function M.last_action(record, plug)
	local r = type(record) == "table" and record or {}
	local d = type(r.detail) == "table" and r.detail or {}
	local text
	if type(plug) == "function" then
		local ok, plugged = pcall(plug, r, d)
		text = ok and plugged or nil
	end
	if text == nil then
		local fn = r.from == "outside" and outside_text or BY_CMD[r.cmd]
		text = fn and fn(r, d) or (name_of(r.what or r.cmd or "Command", 8) .. ": " .. clip(r.result or "done", 10)
			.. in_secs(r) .. paren(phrase(r.reason)))
	end
	return num.timestamp(r.at) and (hhmm(r.at) .. " " .. text) or text
end

return M
