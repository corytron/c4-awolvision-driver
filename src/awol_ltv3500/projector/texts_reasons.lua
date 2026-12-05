-- The words every text module shares (docs/v1-design.md section 10.2, 10.6, 3.14): one plain phrase per
-- reason key that ends a Last Action line, the key as the modules emit it, and the small formatting
-- functions and the separator the other texts_*.lua files and texts.lua build on (hhmm, hhmmss, seconds,
-- elapsed, short_mac, firmware, address, phrase, paren, count; SEP) and the width every row text keeps (WIDTH,
-- FIELD, PHRASE_MAX, len, width, fits, clip, name, fit, join_fit: G3, docs/projector-driver-design.md §11). texts.lua
-- requires this file and exposes the tables unchanged as texts.REASONS, texts.FAULTS and texts.GENERIC, and the
-- functions under their own names.
--
-- The layers, so that no file requires one above it: texts_reasons (this file) <- texts_timing <-
-- texts_records; texts_address and texts_audio need only this file; texts.lua requires all of them.
--
-- The keys come from: projector/queue.lua's and projector/transport.lua's REASONS (the closed list
-- beside every `why`); the outcome reasons in the header of projector/power.lua (emitted by it and
-- projector/power_seq.lua); projector/inputs.lua, keys.lua, picture.lua, volume.lua and avmt.lua (their
-- generic not_sent and not_read included); and this driver's own proxy.lua, actions.lua and
-- actions_address.lua (the latter also for identity's refusals, which name no key). A phrase never
-- carries an underscore; tests/spec/texts_spec.lua derives the keys from those modules at run time and
-- fails on a key without a phrase here.
--
-- Pure: no C4 call, no state between calls. Times are the controller's local hh:mm of an epoch in
-- seconds (common/num.lua refuses an absurd one).

local num = require("common.num")

local M = {}

M.SEP = " · "

-- G3 (docs/projector-driver-design.md §11, #55): Composer's read-only property field cuts its value at a fixed
-- width in pixels, in a proportional font. Measured on the owner's screenshot of 2026-12-04 (kept privately, Composer's
-- own font): 75 characters of Last Action and 74 of Attention show before the cut, and 69 of the Inputs row, whose
-- text is heavier in capitals and digits (input names and a receiver's model name). Two limits hold every row text,
-- with each variable part at its longest (a device id of 5 digits, an IPv4 address of 15 characters, times in the
-- hundreds of seconds, the longest input and reason words, names in capitals), and tests/spec/row_width_spec.lua
-- renders and checks both:
--   WIDTH  characters (not bytes: "·", "▸", "…" are one each): the narrowest count seen, 69, less a margin of 4. It
--          bounds a text of narrow letters, which a small screen font draws wider than their metrics say.
--   FIELD  the width the field shows, in hundredths of an em of an Arial-metric font (M.width; the beta 3 review's
--          calibration): the five cut-off rows of the screenshot measure 3305 to 3363 in it, so the field is about
--          3340; FIELD leaves about 4 % (two capitals) for the difference between those metrics and Composer's own
--          font. It bounds a text heavy in capitals, digits and wide letters, which 65 characters alone do not.
M.WIDTH = 65
M.FIELD = 3200
M.PHRASE_MAX = 26

-- The outcome reasons as the phrase a Last Action line ends with (at most PHRASE_MAX characters each; the manual's
-- table of reasons says what each means and what to do).
M.REASONS = {
	-- projector/queue.lua, projector/transport.lua
	pjlink_held = "PJLink in use elsewhere", pjlink_off = "PJLink switched off",
	pjlink_slow = "PJLink busy (no greeting)",
	pjlink_password_required = "PJLink password needed", pjlink_password_rejected = "PJLink password refused",
	not_pjlink = "not PJLink at the address", k01_mute = "port 4660 not responding",
	refused = "connection refused", unreachable = "no answer on the network",
	closed = "connection closed", no_reply = "projector did not reply",
	bad_reply = "unreadable reply", error = "driver error (see Lua log)",
	no_result = "no result (network layer)", address_unset = "no address",
	in_flight = "another exchange under way", never_send = "never sent by this driver",
	cancelled = "cancelled", stopped = "the driver was stopping",
	identity_held = "a different device answers", unsupported = "not supported by projector",
	superseded = "later command replaced it", expired = "not sent in time",
	no_route = "no port can carry it now", bad_job = "driver error (see Lua log)",
	key_in_flight = "another key in flight", not_contacted = "not contacted yet",
	answered = "the projector answered",
	unverified = "address not confirmed yet",
	-- projector/power.lua and power_seq.lua
	ready = "woke and ready", already_on = "already on",
	input_not_confirmed = "input not confirmed", no_answer = "no answer to Wake-on-LAN",
	input_failed = "the input failed", turned_off_again = "turned off before ready",
	not_answering = "projector not answering", window = "its time ran out",
	wake_not_sent = "Wake-on-LAN not sent", no_mac = "MAC not known yet",
	no_address = "no address", startup_guard = "no power-on at a restart",
	unknown_input = "no such input", projector_off = "the projector is off",
	dropped_at_start = "Director restarted", superseded_by_off = "cancelled by Off",
	superseded_by_on = "cancelled by On", silence = "the projector went quiet",
	already_off = "already off", stayed_off = "the projector stayed off",
	still_answering = "still answering after off",
	refusing = "refusing, not going quiet",
	path_unusable = "off's port unusable now",
	no_fresh_answer = "no fresh answer before off",
	never_ready = "answered, never ready", not_sent = "nothing reached projector",
	outside = "changed outside Control4", found_on = "found on at the start", found_off = "found off at the start",
	input_reverted = "the input did not stay",
	-- projector/inputs.lua, keys.lua, picture.lua, volume.lua, avmt.lua
	projector_error = "the projector said error", no_input_given = "the command named no input",
	not_read = "could not be read back", unknown_key = "not a key of the projector",
	projector_starting = "the projector is starting", stored_other = "another value is stored",
	bad_state = "not On, Off or Toggle", stored = "the projector stores it",
	switch_off = "switched off in settings", not_blanked = "picture not blanked",
	blank_unknown = "state unknown: pick On/Off",
	-- this driver's proxy.lua, actions.lua and actions_address.lua
	no_input = "no such input", volume = "volume is the receiver's",
	steps_only = "volume in steps only",
	choose_input = "choose an input", testing = "a test is already running",
	searching = "a search is running", not_listening = "UDP 4352 not listening",
	search_failed = "the search was not sent", nothing_answers = "nothing answers there",
	nothing_previous = "no previous projector",
	other_line = "another AWOL line answers",
	-- Use This Address and the Attention item `moved` (address-follow section 12.5, v1 section 3.14): the
	-- clauses of a click that has nothing to take, and of the gates that hold a candidate back
	nothing_to_use = "run Find Projector first",
	offer_stale = "stale: run Find Projector",
	other_mac = "another unit: type its IP",
	claimed = "another device uses it",
	address_switched_off = "Find And Follow is Off",
	build_not_measured = "auto-follow off on this OS",
	write_refused = "address could not be set",
	-- the click's own cap (actions_address.lua): the address module gave no result in the longest it can take, a
	-- reason of its own so it is not read as the network layer's `no_result`; the page may show the change
	use_no_result = "no result in time",
	-- 2.0, the proxy guard (docs/projector-driver-design.md L3): proxy.lua and actions.lua refuse every command
	wrong_proxy = "wrong proxy: see Attention",
}

-- A reason key no module above emits: shown with this phrase, never as the key.
M.GENERIC = "unknown reason (see log)"

-- Refusals for a fault, not a rule (section 1.2): only these make a refused
-- command fire Power On Failed, Power Off Failed or Command Failed.
M.FAULTS = {}
for key in ([[no_mac no_address address_unset identity_held other_line pjlink_held pjlink_slow pjlink_off
	pjlink_password_required pjlink_password_rejected not_pjlink k01_mute refused unreachable closed bad_reply
	no_result never_send no_route bad_job unsupported expired error unverified wrong_proxy]]):gmatch("%S+") do
	M.FAULTS[key] = true
end

-- Widths ------------------------------------------------------------------------------------------

-- One character of UTF-8 text (a lead byte and its continuation bytes).
local CHAR = "[%z\1-\127\194-\244][\128-\191]*"

-- The advance width of each printable ASCII character, in hundredths of an em of an Arial-metric sans (Liberation
-- Sans's metrics, rounded), grouped by width; "·", "…" and "▸" as the texts use them. Any other character counts as
-- WIDE, wider than every letter but `@`, so an accented or foreign name is never measured short.
local UNITS = {}
for units, chars in pairs({
	[19] = "'", [22] = "ijl", [26] = "|", [28] = " !,./:;I[\\]ft", [33] = "()-`r{}", [35] = "\"", [39] = "*",
	[47] = "^", [50] = "Jcksvxyz", [56] = "#$0123456789?L_abdeghnopqu", [58] = "+<=>~", [61] = "FTZ",
	[67] = "&ABEKPSVXY", [72] = "CDHNRUw", [78] = "GOQ", [83] = "Mm", [89] = "%", [94] = "W", [102] = "@",
}) do
	for ch in chars:gmatch(".") do
		UNITS[ch] = units
	end
end
UNITS["·"], UNITS["…"], UNITS["▸"] = 33, 100, 100
M.WIDE = 100
local ELLIPSIS = UNITS["…"]

local function units_of(ch)
	return UNITS[ch] or M.WIDE
end

-- The number of characters of a text (UTF-8: a continuation byte is not a character).
function M.len(text)
	local _, n = tostring(text):gsub("[^\128-\191]", "")
	return n
end

-- The width of a text as Composer's field draws it, in the units of FIELD.
function M.width(text)
	local total = 0
	for ch in tostring(text):gmatch(CHAR) do
		total = total + units_of(ch)
	end
	return total
end

-- Whether a text keeps both limits of a row: at most `n` characters (WIDTH by default) and `units` wide (FIELD).
function M.fits(text, n, units)
	return M.len(text) <= (n or M.WIDTH) and M.width(text) <= (units or M.FIELD)
end

-- A text cut to at most n characters and, when `units` is given, at most that wide (M.width), its last one "…" when
-- it was cut (never inside a UTF-8 sequence). For a variable part a text cannot bound (a room or a device's name, a
-- model string): the fixed words around it stay.
function M.clip(text, n, units)
	text = tostring(text)
	units = units or math.huge
	if M.len(text) <= n and M.width(text) <= units then
		return text
	elseif n < 1 then
		return ""
	end
	local out, count, used = {}, 0, ELLIPSIS
	for ch in text:gmatch(CHAR) do
		used = used + units_of(ch)
		if count + 1 > n - 1 or used > units then
			break
		end
		count = count + 1
		out[count] = ch
	end
	return (table.concat(out):gsub("[%s,;:]+$", "")) .. "…"
end

-- A free-form name in a text (a device's or a room's name, a model string, a proxy's or a command's name nobody
-- foresaw): at most n characters and n lower-case letters wide (NAME_UNITS each, the width of `a`, `e`, `n` or `o`),
-- so a name in mixed case keeps about all its n characters and one in capitals is cut shorter, and the row around it
-- keeps its width. Bounded words (an address, an input of the table, a build number) are cut by characters alone
-- (M.clip): row_width_spec renders their longest form.
M.NAME_UNITS = 56
function M.name(text, n)
	return M.clip(text, n, n * M.NAME_UNITS)
end

-- The last resort of every row: a text over WIDTH characters or FIELD units is cut there. The texts are written so
-- that it never cuts (row_width_spec renders them unfitted); it holds the row inside the field for a value nobody
-- foresaw (a name all in wide capitals, say).
function M.fit(text)
	return M.clip(text, M.WIDTH, M.FIELD)
end

-- As many of `parts` as fit in `room` characters (and `units`, FIELD by default), joined by `sep`, in order; the ones
-- left out are counted as " +N more" (which fits too). Every part is kept when they all fit.
function M.join_fit(parts, sep, room, units)
	local n = #parts
	for k = n, 1, -1 do
		local text = table.concat(parts, sep, 1, k) .. (k < n and (" +" .. (n - k) .. " more") or "")
		if M.fits(text, room, units) then
			return text
		end
	end
	return n > 0 and M.clip(parts[1], room, units or M.FIELD) or ""
end

-- Formatting helpers ------------------------------------------------------------------------------

-- The controller's local hh:mm of an epoch in seconds ("--:--" for one that is not a time).
function M.hhmm(epoch)
	return num.date("%H:%M", epoch, "--:--")
end

-- hh:mm:ss, for the moment Control4 is told (it never goes stale as a countdown would).
function M.hhmmss(epoch)
	return num.date("%H:%M:%S", epoch, "--:--:--")
end

-- "…:53:01": the last two octets, whatever the case or separator.
function M.short_mac(mac)
	local hex = tostring(mac or ""):lower():gsub("[^0-9a-f]", "")
	if #hex ~= 12 then
		return "…"
	end
	return "…:" .. hex:sub(9, 10) .. ":" .. hex:sub(11, 12)
end

-- An address as text. Where a text names an address, a value shaped like a MAC (a careless caller's mistake)
-- reads as its last two octets, so no text can show a whole MAC by accident.
function M.address(value, fallback)
	if value == nil then
		return fallback
	end
	local text = tostring(value)
	if text:match("^%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x$") then
		return M.short_mac(text)
	end
	return text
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
function M.elapsed(ms)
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
function M.phrase(key)
	if key == nil then
		return nil
	end
	return M.REASONS[key] or M.GENERIC
end

-- " (text)", or nothing for a missing text.
function M.paren(text)
	return text and (" (" .. text .. ")") or ""
end

-- A count from outside as a whole number within lo..hi (floored), else nil: a NaN, an infinity or an absurd
-- value never reaches a text as "-nan", "inf" or ten digits (the rule of common/num.lua), and a caller falls
-- back to a word ("several", "several tries") instead.
function M.count(value, lo, hi)
	local n = num.within(value, lo, hi)
	return n and math.floor(n) or nil
end

return M
