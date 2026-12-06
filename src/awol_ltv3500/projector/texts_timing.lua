-- The texts of the power-on timing work (docs/v1-design.md section 10.6, V33, V66; docs/power-timing-design.md
-- sections 6 and 10.5): the Power-On Timing row, the Status suffix that says when Control4 is told the projector
-- is on, and the two Last Action details of an On that waited or whose input did not stay.
--
--   timing.none                           the row's text before any boot was watched (written at every late init)
--   timing.timing_row(list, kind, at, info) -> text
--       list = readiness:list() (stages in time order: { name, ms }), kind = "wake" | "first_answer",
--       at = the epoch of the record's start, info = the power machine's stage_info:
--       { input = name, input_result = "landed" | "accepted" | ..., reverted = "android" | "other" | name }
--   timing.timing_log(list, kind, at, info) -> the same boot in full, every stage and note, for the log (H4)
--   timing.told_suffix(report_epoch) -> "Control4 told 21:02:18" | nil   (the log's; Status no longer shows it, H4)
--   timing.told_after(detail) -> "told +20 s" | nil   (detail.report_s, the Power On Delay that held it)
--   timing.reverted_text(input, reverted) -> "HDMI 2 not kept, now Android"
--   timing.input_name(input) -> "HDMI 2" (cut to six characters), "input" for none
--
-- Pure: no C4 call, no state between calls (layers: texts_reasons <- this file <- texts_records).

local num = require("common.num")
local words = require("projector.texts_reasons")

local M = {}

M.none = "No power-on seen yet"

-- H4 (docs/projector-driver-design.md §12): "HH:MM <kind> up Ns ready Ns <input> Ns". The kind is `C4` (a power-on
-- Control4 started, from the Wake-on-LAN) or `ext` (outside Control4, from the first answer); `told Ns` replaces
-- `ready Ns` when a Power On Delay made them differ; the input's time becomes `failed` or `undone` when it did not
-- land or was not kept. The notes (TV app not seen, PJLink's own time) go to the log (timing_log). When a row at the
-- longest times does not fit, the input goes first, then `ready`/`told`: `up` stays.
local KIND = { wake = "C4", first_answer = "ext" }
local LONG = { wake = "wake", first_answer = "outside Control4" }

-- What an input reverted to, in words: the Android screen, a source outside the table, or an input's name.
local function seen_name(reverted)
	if reverted == "android" then
		return "Android"
	elseif reverted == "other" then
		return "other"
	elseif type(reverted) == "string" and reverted ~= "" then
		return words.clip(reverted, 6)
	end
	return "other"
end

-- An input's name in a text: the table's names are six characters at most; anything else is cut there, and to the
-- width of "HDMI 3" (a name in capitals or wide letters is cut shorter).
local function input_name(input)
	return input and words.clip(input, 6, 340) or "input"
end
M.input_name = input_name

-- Status suffix of 1.0 and betas 1 to 3 (the log's now): as a clock time. nil for a time that is not one.
function M.told_suffix(report_epoch)
	if not num.timestamp(report_epoch) then
		return nil
	end
	return "Control4 told " .. words.hhmmss(report_epoch)
end

-- The detail of a landed On that waited for the Power On Delay: power.lua's detail.report_s is the delay in
-- seconds that held the proxy ON back (nil or 0: nothing waited).
function M.told_after(detail)
	-- a sanity bound only: the delay's own maximum is 120 s (config.REPORT_DELAY_MAX_S)
	local secs = type(detail) == "table" and num.within(detail.report_s, 0, 3600) or nil
	if secs == nil or secs <= 0 then
		return nil
	end
	return "told +" .. words.seconds(secs * 1000)
end

-- An On whose input landed and then did not stay (V43): said once, never sent again. Why (its Default Source, or
-- someone's remote) is the manual's.
function M.reverted_text(input, reverted)
	return input_name(input) .. " not kept, now " .. seen_name(reverted)
end

local function stages(list)
	local at = {}
	for _, stage in ipairs(type(list) == "table" and list or {}) do
		if type(stage) == "table" and stage.name ~= nil and at[stage.name] == nil then
			at[stage.name] = num.finite(stage.ms)
		end
	end
	return at
end

-- The Power-On Timing row (above). Only the stages reached are named; `ready` before Control4 was told, `told` once
-- it was told later than ready.
function M.timing_row(list, kind, at, info)
	info = type(info) == "table" and info or {}
	local ms = stages(list)
	local head = words.hhmm(at) .. " " .. (KIND[kind] or KIND.wake)
	local parts = {}
	if ms.up then
		parts[#parts + 1] = { rank = 1, text = "up " .. words.secs(ms.up) }
	end
	if ms.told and ms.ready and ms.told ~= ms.ready then
		parts[#parts + 1] = { rank = 2, text = "told " .. words.secs(ms.told) }
	elseif ms.ready then
		parts[#parts + 1] = { rank = 2, text = "ready " .. words.secs(ms.ready) }
	elseif ms.told then
		parts[#parts + 1] = { rank = 2, text = "told " .. words.secs(ms.told) }
	end
	local name = input_name(info.input)
	if ms.input_landed then
		local landed = info.reverted ~= nil and "undone" or words.secs(ms.input_landed)
		parts[#parts + 1] = { rank = 3, text = name .. " " .. landed }
	elseif info.input_result ~= nil and info.input then
		parts[#parts + 1] = { rank = 3, text = name .. " failed" }
	end
	if #parts == 0 then
		return head .. " no answer yet"
	end
	-- as many as fit, by rank (they are in rank order already)
	local text = head
	for _, part in ipairs(parts) do
		if words.fits(text .. " " .. part.text) then
			text = text .. " " .. part.text
		end
	end
	return text
end

-- The same boot in full, for the log: every stage reached with its time, in the list's order, and the notes of a
-- stage that did not come once the input step has ended (`TV app not seen`, `HDMI 2 not confirmed`).
local STAGE = { up = "answer", pjlink = "PJLink", tvapp = "TV app", ready = "ready", told = "told" }
function M.timing_log(list, kind, at, info)
	info = type(info) == "table" and info or {}
	local parts, reached = {}, {}
	local name = input_name(info.input)
	for _, stage in ipairs(type(list) == "table" and list or {}) do
		local secs = type(stage) == "table" and words.seconds(stage.ms) or nil
		if secs ~= nil then
			reached[stage.name] = true
			if stage.name == "input_landed" then
				parts[#parts + 1] = name .. " " .. secs .. (info.reverted ~= nil and ", not kept" or "")
			elseif STAGE[stage.name] then
				parts[#parts + 1] = STAGE[stage.name] .. " " .. secs
			end
		end
	end
	if info.input_result ~= nil then
		if info.input and not reached.input_landed then
			parts[#parts + 1] = name .. " not confirmed"
		end
		if not reached.tvapp then
			parts[#parts + 1] = "TV app not seen"
		end
	end
	return "Power-On Timing: " .. words.hhmm(at) .. " " .. (LONG[kind] or LONG.wake) .. ": "
		.. (#parts > 0 and table.concat(parts, ", ") or "no answer yet")
end

return M
