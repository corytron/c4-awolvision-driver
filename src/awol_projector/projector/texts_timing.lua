-- The texts of the power-on timing work (docs/v1-design.md section 10.6, V33, V66; docs/power-timing-design.md
-- sections 6 and 10.5): the Power-On Timing row, the Status suffix that says when Control4 is told the projector
-- is on, and the two Last Action details of an On that waited or whose input did not stay.
--
--   timing.none                           the row's text before any boot was watched (written at every late init)
--   timing.timing_row(list, kind, at, info) -> text
--       list = readiness:list() (stages in time order: { name, ms }), kind = "wake" | "first_answer",
--       at = the epoch of the record's start, info = the power machine's stage_info:
--       { input = name, input_result = "landed" | "accepted" | ..., reverted = "android" | "other" | name }
--   timing.told_suffix(report_epoch) -> "Control4 told it is on at 21:02:18" | nil
--   timing.told_after(detail) -> "Control4 told after the 20 s Power On Delay" | nil   (detail.report_s)
--   timing.reverted_text(input, reverted) -> "the projector is on, HDMI 2 did not stay: it switched to ..."
--
-- Pure: no C4 call, no state between calls (layers: texts_reasons <- this file <- texts_records).

local num = require("common.num")
local words = require("projector.texts_reasons")

local M = {}

M.none = "No power-on seen since the driver started"

-- The stages the row names, as the dealer reads them (the ladder of power-timing section 4.2). `wake` is the
-- origin the times count from and is not listed; `input_landed` is built with the input's name.
local STAGE = { up = "port answers", pjlink = "PJLink", tvapp = "TV app", ready = "ready", told = "Control4 told" }

local FROM = {
	wake = "from Wake-on-LAN",
	first_answer = "from the first answer (turned on outside Control4)",
}

-- What an input reverted to, in words: the Android screen, a source outside the table, or an input's name.
local function seen_name(reverted)
	if reverted == "android" then
		return "Android home or app"
	elseif reverted == "other" then
		return "another source"
	elseif type(reverted) == "string" and reverted ~= "" then
		return reverted
	end
	return "another input"
end

-- Status suffix: as a clock time, so it never goes stale as a countdown would. nil for a time that is not one.
function M.told_suffix(report_epoch)
	if not num.timestamp(report_epoch) then
		return nil
	end
	return "Control4 told it is on at " .. words.hhmmss(report_epoch)
end

-- The detail of a landed On that waited for the Power On Delay: power.lua's detail.report_s is the delay in
-- seconds that held the proxy ON back (nil or 0: nothing waited).
function M.told_after(detail)
	-- a sanity bound only: the delay's own maximum is 120 s (config.REPORT_DELAY_MAX_S)
	local secs = type(detail) == "table" and num.within(detail.report_s, 0, 3600) or nil
	if secs == nil or secs <= 0 then
		return nil
	end
	return "Control4 told after the " .. words.seconds(secs * 1000) .. " Power On Delay"
end

-- An On whose input landed and then did not stay (V43): said once, never sent again.
function M.reverted_text(input, reverted)
	return "the projector is on, " .. (input or "the input") .. " did not stay: it switched to "
		.. seen_name(reverted) .. " (not switched back; its Default Source, or someone's remote?)"
end

-- The Power-On Timing row (power-timing section 6): "21:02 from Wake-on-LAN: port answers 8 s · PJLink 9 s ·
-- ready 13 s · HDMI 2 landed 16 s · Control4 told 18 s · TV app 19 s". Only the stages reached are listed, in
-- the order of the list (time order); a stage that did not come says so once the input step has ended (the
-- input's result is in info): `HDMI 2 not confirmed`, `TV app not seen`. A boot with no input step (one the
-- driver did not start, or an On with no input) has neither note. The row is written again as each stage is
-- reached, so a note is dropped when its stage comes later (the TV app can arrive after the input step: the
-- poll that sees it runs every 30 s); `TV app not seen` does not mean the app was not up.
function M.timing_row(list, kind, at, info)
	info = type(info) == "table" and info or {}
	local parts, reached = {}, {}
	for _, stage in ipairs(type(list) == "table" and list or {}) do
		local secs = words.seconds(stage.ms)
		reached[stage.name] = true
		if secs ~= nil then
			if stage.name == "input_landed" then
				local text = (info.input or "the input") .. " landed " .. secs
				if info.reverted ~= nil then
					text = text .. ", then " .. seen_name(info.reverted) .. " (not switched back)"
				end
				parts[#parts + 1] = text
			elseif STAGE[stage.name] then
				parts[#parts + 1] = STAGE[stage.name] .. " " .. secs
			end
		end
	end
	if info.input_result ~= nil then
		if info.input and not reached.input_landed then
			parts[#parts + 1] = info.input .. " not confirmed"
		end
		if not reached.tvapp then
			parts[#parts + 1] = "TV app not seen"
		end
	end
	return words.hhmm(at) .. " " .. (FROM[kind] or FROM.wake) .. ": "
		.. (#parts == 0 and "no answer yet" or table.concat(parts, words.SEP))
end

return M
