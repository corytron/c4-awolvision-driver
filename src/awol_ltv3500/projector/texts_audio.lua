-- The Last Action texts of volume and mute (docs/v1-design.md section 10.6, V36, V51, V52, ARA1, ARA2;
-- docs/av-compliance-review.md sections 5.4 and 5.5). Built and tested with the audio frame off: the
-- records exist only when `AUDIO_FRAME` is true (projector/volume.lua is dormant until the gate passes), and
-- the refusals of today (the `volume` reason) stay until it ships. The wording is this file's; the content
-- is the review's: a step is a key, acknowledged and never repeated; a discrete mute is stored by the
-- projector and the sound is not read, so it ends accepted and never landed.
--
--   audio.volume_text(r, d) -> "Volume up: 7 steps accepted" | ...     r.cmd == "volume", what "up" | "down"
--   audio.mute_text(r, d)   -> "Mute on: stored, sound not read" | ...
--                                                                      r.cmd == "mute", what "On" | "Off" | "Toggle"
--   audio.level_text(r)     -> "Unsupported: only volume steps"
--                                                                      r.cmd == "unsupported", reason "steps_only"
--
-- r is a record of section 4.15 and d its detail table ({} when it has none); the line's time is texts_records'.
-- Beta 4 (H4): "<subject>: <phrase>" in 40 characters with the time, as texts_records' lines are.
-- volume.lua's detail: steps (accepted), failed, refused, ramp, ended; mute's: stored "On" | "Off", code.
--
-- Pure: no C4 call, no state between calls (layer: texts_reasons <- this file).

local words = require("projector.texts_reasons")

local M = {}

local phrase, count = words.phrase, words.count

local function plural(n, one, many)
	return n .. " " .. (n == 1 and one or many)
end

-- What a step or a mute that was not accepted says: the same wording as the keys of Send Key. A key (a step,
-- the toggle) that got no answer may have been pressed and is never repeated; a discrete mute is not a key.
local function trouble(r, key)
	local result, reason = r.result, r.reason
	if reason == "no_reply" and key then
		return "no reply; no resend"
	elseif result == "superseded" then
		return phrase("superseded")
	end
	return phrase(reason) or (result == "refused" and "refused" or "failed")
end

-- The words of a run that stopped part way: what stopped it, without its reason (the log line has the key).
local function stopped(r)
	if r.reason == "no_reply" then
		return "no reply"
	elseif r.result == "refused" then
		return r.reason == "key_in_flight" and "dropped" or "not sent"
	elseif r.result == "superseded" then
		return "cancelled"
	end
	return "failed"
end

-- One record for a run of steps (one direction, one request or one bounded ramp, ARA1).
function M.volume_text(r, d)
	local dir = (r.what == "up" or r.what == "down") and r.what or words.name(r.what or "?", 4)
	local steps = count(d.steps, 0, 9999) or 0   -- a count that is not a number or is absurd reads as none
	if r.result == "accepted" or r.result == "landed" then
		return "Vol " .. dir .. ": " .. plural(steps, "step", "steps") .. " accepted"
	elseif steps > 0 then
		-- some steps went before the one that did not
		return "Vol " .. dir .. ": " .. stopped(r) .. " after " .. steps
	end
	return "Vol " .. dir .. ": " .. trouble(r, true)
end

-- The mute: discrete On and Off are stored by the projector and read back (accepted, `stored`), the toggle
-- key is sent once and not confirmed.
function M.mute_text(r, d)
	local what = r.what or "?"
	what = (what == "On" or what == "Off" or what == "Toggle") and what or words.name(what, 5)
	local head = "Mute " .. what:lower() .. ": "
	local result, reason = r.result, r.reason
	if result == "accepted" or result == "landed" then
		if what == "Toggle" then
			return head .. "sent, unconfirmed"
		elseif d.stored ~= nil then
			return head .. "stored, sound not read"
		end
		return head .. (phrase(reason) or "no read-back")
	elseif reason == "stored_other" then
		return head .. phrase(reason)
	end
	return head .. trouble(r, what == "Toggle")
end

-- Level, tone, balance and loudness: the projector sets volume in steps only (a refusal of the audio frame).
function M.level_text(r)
	return "Unsupported: " .. phrase(r.reason or "steps_only")
end

return M
