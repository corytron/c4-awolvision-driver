-- The texts of the power-on timing work (docs/v1-design.md section 10.6, V33, V66; docs/power-timing-design.md
-- sections 6 and 10.5): the Power-On Timing row, the Status suffix that says when Control4 is told the projector
-- is on, and the two Last Action details of an On that waited or whose input did not stay.
--
--   timing.none                           the row's text before any boot was watched (written at every late init)
--   timing.timing_row(list, kind, at, info) -> text
--       list = readiness:list() (stages in time order: { name, ms }), kind = "wake" | "first_answer",
--       at = the epoch of the record's start, info = the power machine's stage_info:
--       { input = name, input_result = "landed" | "accepted" | ..., reverted = "android" | "other" | name }
--   timing.told_suffix(report_epoch) -> "Control4 told 21:02:18" | nil
--   timing.told_after(detail) -> "told after 20 s" | nil   (detail.report_s, the Power On Delay that held it)
--   timing.reverted_text(input, reverted) -> "HDMI 2 did not stay, now Android home or app"
--   timing.input_name(input) -> "HDMI 2" (cut to six characters), "input" for none
--
-- Pure: no C4 call, no state between calls (layers: texts_reasons <- this file <- texts_records).

local num = require("common.num")
local words = require("projector.texts_reasons")

local M = {}

M.none = "No power-on seen since the driver started"

-- The stages the row names, as the dealer reads them (the ladder of power-timing section 4.2), and which ones the
-- row keeps first when they do not all fit Composer's field (G3): the first answer, ready, the input and the moment
-- Control4 was told are what the two delays are set from; the TV app and PJLink's own answer come after. `wake` is
-- the origin the times count from and is not listed; `input_landed` is built with the input's name. The debug log
-- carries every stage with its milliseconds.
local STAGE = { up = "answer", pjlink = "PJLink", tvapp = "TV app", ready = "ready", told = "told" }
local RANK = { up = 1, ready = 2, input_landed = 3, told = 4, tvapp = 5, pjlink = 6 }

local FROM = {
	wake = "wake",
	first_answer = "outside Control4",
}

-- What an input reverted to, in words: the Android screen, a source outside the table, or an input's name.
local function seen_name(reverted)
	if reverted == "android" then
		return "Android home or app"
	elseif reverted == "other" then
		return "another source"
	elseif type(reverted) == "string" and reverted ~= "" then
		return words.clip(reverted, 19)
	end
	return "another input"
end

-- An input's name in a text: the table's names are six characters at most; anything else is cut there.
local function input_name(input)
	return input and words.clip(input, 6) or "input"
end
M.input_name = input_name

-- Status suffix: as a clock time, so it never goes stale as a countdown would. nil for a time that is not one.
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
	return "told after " .. words.seconds(secs * 1000)
end

-- An On whose input landed and then did not stay (V43): said once, never sent again. Why (its Default Source, or
-- someone's remote) is the manual's.
function M.reverted_text(input, reverted)
	return input_name(input) .. " did not stay, now " .. seen_name(reverted)
end

-- The Power-On Timing row (power-timing section 6, G3): "21:02 wake: answer 8 s, PJLink 9 s, ready 13 s, HDMI 2 16 s,
-- told 18 s, TV app 19 s" (its parts joined by ", ", one list). Only the stages reached are listed, in the order of the
-- list (time order), and as many as fit the field, kept by RANK; a stage that did not come says so once the input step
-- has ended (the input's result is in info): `HDMI 2 not confirmed`, `TV app not seen`. A boot with no input step (one
-- the driver did not start, or an On with no input) has neither note. The row is written again as each stage is
-- reached, so a note is dropped when its stage comes later (the TV app can arrive after the input step: the poll that
-- sees it runs every 30 s); `TV app not seen` does not mean the app was not up.
function M.timing_row(list, kind, at, info)
	info = type(info) == "table" and info or {}
	local parts, reached = {}, {}
	local name = input_name(info.input)
	for _, stage in ipairs(type(list) == "table" and list or {}) do
		local secs = words.seconds(stage.ms)
		reached[stage.name] = true
		if secs ~= nil then
			if stage.name == "input_landed" then
				parts[#parts + 1] = { rank = RANK.input_landed, text = name .. " " .. secs
					.. (info.reverted ~= nil and ", not kept" or "") }
			elseif STAGE[stage.name] then
				parts[#parts + 1] = { rank = RANK[stage.name] or 9, text = STAGE[stage.name] .. " " .. secs }
			end
		end
	end
	if info.input_result ~= nil then
		if info.input and not reached.input_landed then
			parts[#parts + 1] = { rank = RANK.input_landed, text = name .. " not confirmed" }
		end
		if not reached.tvapp then
			parts[#parts + 1] = { rank = RANK.tvapp, text = "TV app not seen" }
		end
	end
	local head = words.hhmm(at) .. " " .. (FROM[kind] or FROM.wake) .. ": "
	if #parts == 0 then
		return head .. "no answer yet"
	end
	-- the parts by rank, as many as fit; then shown in the list's order
	local order = {}
	for i, part in ipairs(parts) do
		part.at = i
		order[i] = part
	end
	table.sort(order, function(a, b)
		if a.rank ~= b.rank then return a.rank < b.rank end
		return a.at < b.at
	end)
	-- in characters and in width (texts_reasons WIDTH and FIELD); ", " between the parts
	local room, units, used, wide, keep = words.WIDTH - words.len(head), words.FIELD - words.width(head), 0, 0, {}
	for _, part in ipairs(order) do
		local add = words.len(part.text) + (used > 0 and 2 or 0)
		local add_units = words.width(part.text) + (used > 0 and words.width(", ") or 0)
		if used + add <= room and wide + add_units <= units then
			used, wide = used + add, wide + add_units
			keep[part.at] = true
		end
	end
	local shown = {}
	for i, part in ipairs(parts) do
		if keep[i] then shown[#shown + 1] = part.text end
	end
	return head .. table.concat(shown, ", ")
end

return M
