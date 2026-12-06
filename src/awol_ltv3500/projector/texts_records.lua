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
-- Beta 3 (G3, docs/projector-driver-design.md §11) and beta 4 (H4, §12): every line fits Composer's field
-- (texts_reasons.WIDTH, 40 characters, and FIELD) with its time, its variable parts at their longest (a name nobody
-- foresaw cut by texts_reasons.name, so one in capitals is cut shorter) and any reason phrase (PHRASE_MAX). The form
-- is "HH:MM <subject>: <phrase>": a subject of at most 14 characters with its colon (`Blank On:`, `HDMI 3:`, `Use
-- Address:`) and the reason's phrase, which says by itself that the command was not done (a refusal and a failure
-- read alike; the log line keeps the result and the reason key). An accepted command says `sent` where its subject
-- leaves room; a part that is only useful (how long an On waited for the Power On Delay, what a failed input showed)
-- is added only when it fits. The causes and the advice the lines once carried are the manual's (its Last Action
-- table), and each line is logged with its reason key.
--
-- Pure: no C4 call, no state between calls (layers: texts_reasons <- texts_timing <- this file).

local num = require("common.num")
local words = require("projector.texts_reasons")
local timing = require("projector.texts_timing")

local M = {}

local hhmm, seconds, short_mac = words.hhmm, words.seconds, words.short_mac
local phrase, count, clip, name_of = words.phrase, words.count, words.clip, words.name
local input_name = timing.input_name

M.KEY_NAMES = {
	up = "Up", down = "Down", left = "Left", right = "Right", ok = "OK", back = "Back",
	menu = "Menu", settings = "Settings", home = "Home",
}

-- The room a line leaves after "HH:MM " (the time comes before every line).
local TIME = "00:00 "

-- `text` .. `extra` when the line still fits with its time, else `text` alone.
local function plus(text, extra)
	if type(extra) ~= "string" or extra == "" then
		return text
	end
	return words.fits(TIME .. text .. extra) and (text .. extra) or text
end

local function in_secs(r)
	local secs = seconds(r.ms)
	return secs and (" in " .. secs) or ""
end

-- "<subject>: <phrase>" (the subject carries its colon): the phrase of the reason, or `none` when there is none.
local function why(subject, reason, none)
	return subject .. " " .. (phrase(reason) or none)
end

-- What the projector showed when an input was not confirmed (added only when it fits).
local function seen_hint(seen)
	if seen == "android" then
		return " (Android)"
	elseif seen == "other" then
		return " (other source)"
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

local function not_confirmed(head, d)
	return plus(head .. " unconfirmed" .. tries_of(d), seen_hint(d.seen))
end

-- An On's input step: projector/power.lua passes the input sequence's detail
-- as d.input_detail (its reason, tries and what was seen).
local function on_text(r, d)
	local result, reason = r.result, r.reason
	local step = type(d.input_detail) == "table" and d.input_detail or d
	local told = timing.told_after(d)
	local with = d.input and (", " .. input_name(d.input)) or ""
	if result == "landed" and reason == "already_on" then
		return plus("On: already on" .. with, told and (", " .. told))
	elseif result == "landed" then
		return plus("On: landed" .. in_secs(r) .. with, told and (", " .. told))
	elseif result == "accepted" then
		local because = (reason == "input_not_confirmed" and step.reason) or reason
		return why("On" .. with .. ":", because ~= "input_not_confirmed" and because or nil, "no read-back")
	elseif result == "superseded" then
		return why("On:", reason or "superseded_by_off")
	elseif result == "refused" then
		return why("On:", reason, "refused")
	elseif reason == "input_reverted" then
		return "On: " .. timing.reverted_text(d.input, d.reverted or step.reverted)
	elseif reason == "input_not_confirmed" or (reason == "input_failed" and step.reason == "input_not_confirmed") then
		return not_confirmed("On: " .. input_name(d.input), step)
	elseif reason == "input_failed" then
		return why("On, " .. input_name(d.input) .. ":", step.reason, "input failed")
	elseif reason == "no_answer" then
		return "On: no answer " .. (seconds(d.after_ms or r.ms) or "long") .. " after WOL"
	end
	return why("On:", reason, "failed")
end

-- The off's detail says whether the OK that confirms the projector's power-off screen was pressed (detail.ok, set
-- by power_confirm.lua; absent when the off never reached it): only a pressed OK is worth a word.
local function off_text(r, d)
	local result, reason = r.result, r.reason
	if result == "landed" and reason == "already_off" then
		return "Off: already off"
	elseif result == "landed" or result == "accepted" then
		return plus("Off: " .. (result == "landed" and "landed" or "sent") .. in_secs(r), d.ok == true and ", OK pressed")
	elseif result == "superseded" then
		return why("Off:", reason or "superseded_by_on")
	elseif result == "refused" then
		return why("Off:", reason, "refused")
	elseif reason == "still_answering" then
		-- never repeated: a second standby could turn the projector back on (the manual says so)
		return "Off: on after " .. (seconds(d.after_ms or r.ms) or "long") .. ", not resent"
	elseif reason == "not_sent" and tonumber(d.waited_ms) then
		-- the standby is a 4660 frame and 4660 stayed closed for OFF_K01_WAIT_MS (power_seq.lua off_waits_for_k01)
		return "Off: 4660 shut " .. (seconds(d.waited_ms) or "too long") .. ", not sent"
	elseif reason == "no_fresh_answer" then
		-- d.cause: why the reads before the off gave no answer (a key of texts.REASONS); the standby (or the
		-- shutdown) was not sent
		return "Off not sent: " .. (phrase(d.cause) or phrase(reason))
	end
	return why("Off:", reason, "failed")
end

local function input_text(r, d)
	local name, result, reason = input_name(r.what or d.input or "Input"), r.result, r.reason
	if result == "refused" and reason == "no_input" and d.id ~= nil then
		return "Input " .. clip(d.id, 5) .. ": no such input"
	elseif result == "refused" and (reason == "no_input" or reason == "no_input_given") then
		return "Input: no input named"
	elseif result == "landed" then
		return name .. ": landed" .. in_secs(r)
	elseif result == "accepted" then
		return why(name .. " sent:", reason, "no read-back")
	elseif result == "superseded" then
		return why(name .. ":", "superseded")
	elseif reason == "input_not_confirmed" then
		return not_confirmed(name .. ":", d)
	end
	return why(name .. ":", reason, result == "refused" and "refused" or "failed")
end

local function blank_text(r, d)
	-- a Toggle is named as asked; its record's what is the state it set (section 4.12)
	local what = r.what or "?"
	local head = "Blank " .. ((d.toggle or what == "Toggle") and "Toggle" or (what == "On" or what == "Off") and what
		or name_of(what, 5))
	local result = r.result
	if result == "landed" then
		if r.reason == "stored_other" then
			return head .. ": landed on re-send"
		end
		return plus(head .. ": landed", d.stored and (", stores " .. clip(d.stored, 6)))
	elseif result == "accepted" then
		return why(head .. ":", r.reason, "no read-back")
	elseif result == "refused" then
		return why(head .. ":", r.reason, "refused")
	elseif result == "superseded" then
		return why(head .. ":", "superseded")
	elseif d.toggle and r.reason == "not_read" then
		return head .. ": stored value unread"
	elseif d.stored then
		return plus(head .. ": failed", ", stores " .. clip(d.stored, 6))
	end
	return why(head .. ":", r.reason, "failed")
end

local HOLD_ENDED = { released = "released", cap = "limit", another_key = "next key" }

local function key_text(r, d)
	local key = M.KEY_NAMES[r.what] or name_of(r.what or "?", 6)
	local head = (d.hold and "Hold " or "Key ") .. key
	local result, reason = r.result, r.reason
	if reason == "no_reply" then
		-- it may have been pressed, so it is never repeated (the manual says so)
		return head .. ": no reply; no resend"
	elseif d.hold and (result == "accepted" or result == "landed") then
		local n = count(d.presses, 0, 9999) or 0
		return plus(head .. ": " .. n .. " sent", HOLD_ENDED[d.ended] and (", " .. HOLD_ENDED[d.ended]))
	elseif result == "accepted" or result == "landed" then
		return head .. ": sent"
	elseif result == "superseded" then
		return why(head .. ":", "superseded")
	end
	return why(head .. ":", reason, result == "refused" and "refused" or "failed")
end

-- Section 10.2 for volume, section 4.16 for input cycling.
local function unsupported_text(r)
	if r.reason == "choose_input" or r.reason == "volume" then
		return why("Unsupported:", r.reason)
	end
	return "Unsupported: " .. name_of(r.what or "?", 16)
end

-- A change outside Control4: cmd "outside" with what "on" | "off", or
-- projector/power.lua's record with cmd "on" | "off" and from "outside"
-- (reason "outside", or "found_on" / "found_off" at a start).
local OUTSIDE = {
	on = { "On outside Control4", found_on = "Found on at start", answering_again = "Answering again, on" },
	off = { "Off outside Control4", found_off = "Found off at start", not_answering = "Stopped answering" },
}

local function outside_text(r)
	local t = OUTSIDE[tostring((r.cmd == "outside" and r.what) or r.cmd or "off"):lower()] or OUTSIDE.off
	return t[r.reason or ""] or t[1]
end

local START = { DIT_STARTUP = "Director started", DIT_ADDING = "Added", DIT_LOADED = "Loaded" }
local START_POWER = { on = "on", off = "projector off", unreachable = "not answering" }

-- "Build 51; On resumes", "Director started; on, HDMI 2": the update line keeps the build and what resumes (a power-on
-- that resumes says nothing more: it is on its way); otherwise the power state, and the input cut to what is left.
local function start_text(r, d)
	local head = START[r.what] or "Started"
	if r.what == "DIT_UPDATING" then
		head = d.build and ("Build " .. clip(d.build, 9)) or "Updated"
	end
	local power = d.power and tostring(d.power):lower()
	local tail = START_POWER[power] or "not read yet"
	if d.resumed then
		return head .. "; On resumes"
	end
	local text = head .. "; " .. tail
	if power == "on" and d.input then
		local frame = TIME .. text .. ", "
		local left = words.WIDTH - words.len(frame)
		if left >= 4 then
			text = text .. ", " .. clip(d.input, left, words.FIELD - words.width(frame))
		end
	end
	return text
end

-- Test Connection's parts, worst first: PJLink, 4660, the MAC check, in the words of Control Ports (texts.lua's
-- PORT_WORDS) where they are the same. Only what is not fine is named; all fine reads "all ok" with PJLink's time.
local PJLINK_SEEN = {
	busy = "busy", resting = "busy", auth_required = "pw set", auth_rejected = "bad pw",
	not_pjlink = "not PJ", refused = "refused", silent = "silent", off = "off", none = "untried",
	unusable = "unusable",
}
local K01_SEEN = {
	refused = "refused", silent = "silent", none = "untried", mute = "mute", unusable = "unusable",
}
local VERDICTS = {
	unverified = "no ARP", mismatch = "mismatch", unknown = "unchecked",
}
M.TEST_WORDS = { pjlink = PJLINK_SEEN, k01 = K01_SEEN, mac = VERDICTS }

local function test_text(d)
	local pj, k = d.pjlink or {}, d.k01 or {}
	local bad = {}
	if pj.seen ~= "answer" then
		bad[#bad + 1] = "PJLink " .. (PJLINK_SEEN[pj.seen or "none"] or name_of(pj.seen, 8))
	end
	if k.seen ~= "answer" then
		bad[#bad + 1] = "4660 " .. (K01_SEEN[k.seen or "none"] or name_of(k.seen, 8))
	end
	if not d.mac then
		bad[#bad + 1] = "MAC unknown"
	elseif d.verdict ~= "same" and d.verdict ~= "learned" then
		bad[#bad + 1] = "MAC " .. (VERDICTS[d.verdict or "unknown"] or name_of(d.verdict, 8))
	end
	if #bad == 0 then
		local secs = seconds(pj.ms)
		return "Test: all ok" .. (secs and (", PJLink " .. secs) or "")
	end
	-- as many as fit, worst first, then ", +N more"
	for n = #bad, 1, -1 do
		local text = "Test: " .. table.concat(bad, ", ", 1, n) .. (n < #bad and (", +" .. (#bad - n) .. " more") or "")
		if words.fits(TIME .. text) then
			return text
		end
	end
	return "Test: " .. bad[1]
end

-- The actions as a subject (at most 14 characters with the colon): driver.xml's names, shortened.
local ACTION = {
	["Test Connection"] = "Test", ["Find Projector"] = "Find", ["Use This Address"] = "Use Address",
	["Use This Projector"] = "Use Projector", ["Use Previous Projector"] = "Use Previous",
}
M.ACTION_SUBJECTS = ACTION

local function action_text(r, d)
	-- one nobody foresaw is cut as a name (texts_reasons.name)
	local raw = r.what or "Action"
	local what = ACTION[raw] or name_of(raw, 10)
	if raw == "Test Connection" and r.result ~= "refused" then
		return test_text(d)
	elseif r.result == "refused" or r.result == "failed" then
		-- an action has nothing to land: the reason after its name says it was not done
		return why(what .. ":", r.reason, "not done")
	elseif raw == "Find Projector" then
		local n = count(d.count, 0, 9999) or 0
		if n == 0 then
			return "Find: no answers in " .. (seconds(d.window_ms or 5000) or "5 s")
		end
		return "Find: " .. n .. (n == 1 and " answer" or " answers")
	elseif raw == "Use This Projector" and d.was ~= nil and d.was == d.mac then
		return what .. ": still " .. short_mac(d.mac)
	elseif raw == "Use This Projector" or raw == "Use Previous Projector" then
		-- "…:53:01 to …:53:02": the MAC before and the MAC now (H4: "now X, was Y" does not fit)
		return what .. ": " .. (d.was and (short_mac(d.was) .. " to " .. short_mac(d.mac)) or ("now " .. short_mac(d.mac)))
	end
	return why(what .. ":", r.reason, clip(r.result or "done", 10))
end

local BY_CMD = {
	on = on_text, off = off_text, input = input_text, blank = blank_text, key = key_text,
	unsupported = unsupported_text, outside = outside_text, start = start_text, action = action_text,
	debug = function(_, d)
		return "Debug Mode off after " .. (count(d.hours, 0, 999) or 8) .. " h"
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
		text = fn and fn(r, d) or why(name_of(r.what or r.cmd or "Command", 8) .. ":", r.reason,
			clip(r.result or "done", 10) .. in_secs(r))
	end
	return num.timestamp(r.at) and (hhmm(r.at) .. " " .. text) or text
end

return M
