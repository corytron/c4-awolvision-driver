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
-- Pure: no C4 call, no state between calls (layers: texts_reasons <- texts_timing <- this file).

local num = require("common.num")
local words = require("projector.texts_reasons")
local timing = require("projector.texts_timing")

local M = {}

local hhmm, seconds, short_mac, firmware = words.hhmm, words.seconds, words.short_mac, words.firmware
local phrase, paren, count = words.phrase, words.paren, words.count

M.KEY_NAMES = {
	up = "Up", down = "Down", left = "Left", right = "Right", ok = "OK", back = "Back",
	menu = "Menu", settings = "Settings", home = "Home",
}

local NO_ANSWER_CAUSES = "Wake-on-LAN off in the projector's menu, power, cable, another network segment, "
	.. "or it was shut down fully"

local function in_secs(r)
	local secs = seconds(r.ms)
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

-- "3 tries": the sets made (detail.sets, up to 12; the older detail.tries is the same number), else "several".
-- A count that is not a number, or is out of range, is not shown.
local function tries_of(d)
	local n = count(d.sets, 1, 99) or count(d.tries, 1, 99)
	if n == nil then
		return "several tries"
	end
	return n == 1 and "1 try" or (n .. " tries")
end

local function not_confirmed(d)
	return " not confirmed after " .. tries_of(d) .. seen_hint(d.seen)
end

-- The parenthesis of a landed On: the input read back, and the delay Control4's notification waited for.
local function landed_detail(d)
	local parts = {}
	if d.input then
		parts[1] = d.input .. " confirmed"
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
	elseif reason == "input_reverted" then
		return "On: " .. timing.reverted_text(d.input, d.reverted or step.reverted)
	elseif reason == "input_not_confirmed" or (reason == "input_failed" and step.reason == "input_not_confirmed") then
		return "On: the projector is on, " .. (d.input or "the input") .. not_confirmed(step)
	elseif reason == "input_failed" then
		return "On: the projector is on, " .. (d.input or "the input") .. " failed: " .. (phrase(step.reason) or "no detail")
	elseif reason == "no_answer" then
		return "On: failed: no answer " .. (seconds(d.after_ms or r.ms) or "long") .. " after Wake-on-LAN ("
			.. NO_ANSWER_CAUSES .. ")"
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
		return "Off: " .. result .. in_secs(r) .. (d.ok == true and " (OK pressed on the projector's power-off screen)" or "")
	elseif result == "superseded" then
		return (reason == nil or reason == "superseded_by_on") and "Off cancelled by On"
			or ("Off: cancelled (" .. phrase(reason) .. ")")
	elseif result == "refused" then
		return "Off: not sent: " .. (phrase(reason) or "refused")
	elseif reason == "still_answering" then
		local head = "Off: failed: still answering " .. (seconds(d.after_ms or r.ms) or "long")
		if d.path == "shutdown" then
			return head .. " after the shutdown; not repeated"
		end
		return head .. " after the standby" .. (d.ok == true and " and OK" or "")
			.. "; not repeated (a second press could turn it back on)"
	elseif reason == "not_sent" and tonumber(d.waited_ms) then
		-- the standby is a 4660 frame and 4660 stayed closed for OFF_K01_WAIT_MS (power_seq.lua off_waits_for_k01)
		return "Off: failed: nothing reached the projector (4660 did not open in " .. (seconds(d.waited_ms) or "time") .. ")"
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
		return head .. ": no answer in " .. (seconds(d.ms or r.ms) or "time") .. ": it may have been pressed; not repeated"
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
		pj.seen == "answer" and ("PJLink answers" .. paren(seconds(pj.ms)))
			or PJLINK_SEEN[pj.seen or "none"] or ("PJLink " .. tostring(pj.seen)),
		k.seen == "answer" and "4660 answers" or K01_SEEN[k.seen or "none"] or ("4660 " .. tostring(k.seen)),
		d.mac and ("MAC " .. short_mac(d.mac) .. paren(VERDICTS[d.verdict or "unknown"] or tostring(d.verdict)))
			or "MAC not known",
	}
	if d.sver and d.sver ~= "" then
		parts[#parts + 1] = "firmware " .. firmware(d.sver)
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
		local n = count(d.count, 0, 9999) or 0
		if n == 0 then
			return "Find Projector: no answers in " .. (seconds(d.window_ms or 5000) or "5 s")
		end
		return "Find Projector: " .. n .. (n == 1 and " answer" or " answers")
	elseif what == "Use This Projector" and d.was ~= nil and d.was == d.mac then
		return "Use This Projector: still " .. short_mac(d.mac) .. " (the same projector answers)"
	elseif what == "Use This Projector" then
		return "Use This Projector: now " .. short_mac(d.mac) .. " ("
			.. (d.was and ("was " .. short_mac(d.was) .. "; ") or "") .. "Use Previous Projector undoes it)"
	elseif what == "Use Previous Projector" then
		return "Use Previous Projector: now " .. short_mac(d.mac) .. paren(d.was and ("was " .. short_mac(d.was)))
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
		text = fn and fn(r, d) or (tostring(r.what or r.cmd or "Command") .. ": " .. tostring(r.result or "done")
			.. in_secs(r) .. paren(phrase(r.reason)))
	end
	return num.timestamp(r.at) and (hhmm(r.at) .. " " .. text) or text
end

return M
