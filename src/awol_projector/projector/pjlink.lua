-- The PJLink codec (docs/v1-design.md §4.3, §5.2, V23, V52): the exact bytes of
-- every line the driver may send to TCP or UDP 4352, and the parsers for
-- what the projector's PJLink server answers there. The driver speaks the
-- PJLink protocol as this firmware implements it; the forms below are the
-- firmware's, read in AWOL's public firmware build 20250506
-- (docs/research/08-firmware-reread.md, cited "08"), with the PJLink
-- specification's forms (docs/research/03-pjlink-wol.md, cited "03") where a
-- firmware that follows it would differ.
--
-- The safety property (V23, amended 2026-12-03 by V52): line() cannot build
-- anything on the never-send list, whatever it is given. It only looks bytes
-- up in BUILT, where every line is written out in full; nothing a caller
-- passes is ever copied into a line. LINES is a copy for reading: changing it
-- changes nothing here. Every line of BUILT must also pass check(), V23 stated
-- as a rule on bytes, or this module refuses to load.
--
-- AVMT carries two families of codes, built under two names so that no caller
-- of one can reach the other: AVMT_SET is the laser blank (11 off, 10 on;
-- picture.lua) and AVMT_MUTE the audio mute (21 mute, 20 unmute; volume.lua,
-- V52). The projector keeps one stored value for both (08 R2.2, R2.3), which is
-- why avmt.lua lets one set-then-read sequence run at a time. The combined
-- codes 31 and 30 blank the picture as well and are never built; nor is SVOL.
-- Both families are built whatever AUDIO_FRAME says: nothing sends the mute
-- lines until the audio modules are wired and the frame is true.
--
-- Pure: no C4 call, no state between calls.
--
--   pjlink.LINES                     name -> { cmd, class, params = { ... } | nil, lines = { ... } }
--   pjlink.line(name, param)         -> bytes | nil, "not allowed"
--   pjlink.check(bytes)              -> true | nil, why   (V23 as a rule)
--   pjlink.allowed(bytes)            -> name | nil         (bytes exactly a line of BUILT)
--   pjlink.command(line_or_name)     -> "INPT" | nil
--   pjlink.greeting(raw)             -> { auth = false } | { auth = true, seed } | { erra = true } | nil, why
--   pjlink.auth_prefix(seed, password, md5hex) -> 32 lower-case hex | nil, why
--   pjlink.reply(raw, cmd)           -> { class, cmd, value, err } | { erra = true } | nil, why
--   pjlink.datagram(raw)             -> list of { cmd, value, mac }   (empty, "no item" when none)
--   pjlink.mac(text)                 -> "00:00:5e:00:53:01" | nil
--   pjlink.input(value)              -> "31".."34" | "other" | "android" | nil

local M = {}

-- The key of a line that takes no parameter. Private, so no caller can pass it.
local BARE = {}

-- Every line the driver can build (§5.2), by name, then by parameter. Each
-- ends in one CR, the end of line the firmware's reader takes (08 R2.1).
local BUILT = {
	-- 08 R2.2: any POWR line ending in "?" is the query; the answer is always 1 while PJLink runs.
	POWR_Q = { [BARE] = "%1POWR ?\r" },
	-- 08 R2.2: a POWR line ending in "0" replies, then shuts Android down. Only when POWER_OFF_PATH
	-- is "shutdown" (V9). No line ending in "1" exists here: POWR 1 does nothing (V8, V23).
	POWR_OFF_FULL = { [BARE] = "%1POWR 0\r" },
	-- 08 R2.2: a 9-character INPT line; any other valid-looking pair answers OK and switches to
	-- HDMI 1, so only the four codes of §3.4 exist (V11, V23).
	INPT_SET = {
		["31"] = "%1INPT 31\r",
		["32"] = "%1INPT 32\r",
		["33"] = "%1INPT 33\r",
		["34"] = "%1INPT 34\r",
	},
	INPT_Q = { [BARE] = "%1INPT ?\r" },
	-- 08 R2.2: 11 laser off, 10 laser on (V13). The 3x codes blank and mute at once and are
	-- not built (V23).
	AVMT_SET = {
		["11"] = "%1AVMT 11\r",
		["10"] = "%1AVMT 10\r",
	},
	-- 08 R2.2: 21 audio mute, 20 audio unmute, replied OK before the action; the projector stores
	-- the code (V52, av-compliance section 5.1). Audio frame only: nothing sends these before it.
	AVMT_MUTE = {
		["21"] = "%1AVMT 21\r",
		["20"] = "%1AVMT 20\r",
	},
	AVMT_Q = { [BARE] = "%1AVMT ?\r" },
	-- 08 R2.2: character 7 only, 0 to 8: up, down, left, right, dpad-centre, back, menu, settings,
	-- home. 9 answers ERR2 and is not built.
	RCNC = {
		["0"] = "%2RCNC 0\r",
		["1"] = "%2RCNC 1\r",
		["2"] = "%2RCNC 2\r",
		["3"] = "%2RCNC 3\r",
		["4"] = "%2RCNC 4\r",
		["5"] = "%2RCNC 5\r",
		["6"] = "%2RCNC 6\r",
		["7"] = "%2RCNC 7\r",
		["8"] = "%2RCNC 8\r",
	},
	-- 08 R2.2: the parameter is ignored and these answer; the driver sends "?".
	NAME_Q = { [BARE] = "%1NAME ?\r" },
	INF1_Q = { [BARE] = "%1INF1 ?\r" },
	INF2_Q = { [BARE] = "%1INF2 ?\r" },
	INFO_Q = { [BARE] = "%1INFO ?\r" },
	CLSS_Q = { [BARE] = "%1CLSS ?\r" },
	SVER_Q = { [BARE] = "%2SVER ?\r" },
	-- 08 R2.4: any datagram to UDP 4352 containing %2SRCH is a search (a broadcast, §5.6).
	SRCH = { [BARE] = "%2SRCH\r" },
}

-- V23 as a rule on bytes, stated apart from BUILT, which must pass it. The
-- parameters each command may carry, after its space; every other command is
-- a query (" ?") or, for SRCH, nothing.
local SETS = {
	POWR = { [" ?"] = true, [" 0"] = true }, -- 08 R2.2: the last character decides; never "1" (V8)
	INPT = { [" ?"] = true, [" 31"] = true, [" 32"] = true, [" 33"] = true, [" 34"] = true }, -- §3.4
	-- V13 (the blank: 11, 10) and V52 (the audio mute: 21, 20); the 3x codes blank the picture too
	AVMT = { [" ?"] = true, [" 11"] = true, [" 10"] = true, [" 21"] = true, [" 20"] = true },
	RCNC = {
		[" 0"] = true, [" 1"] = true, [" 2"] = true, [" 3"] = true, [" 4"] = true,
		[" 5"] = true, [" 6"] = true, [" 7"] = true, [" 8"] = true,
	},
	SRCH = { [""] = true },
}
local QUERIES = { NAME = true, INF1 = true, INF2 = true, INFO = true, CLSS = true, SVER = true }
local NEVER = { SVOL = true, MVOL = true } -- 08 R2.2: SVOL never replies, and "SVOL ?" turns the volume down

function M.check(bytes)
	if type(bytes) ~= "string" then return nil, "not text" end
	-- 08 R2.1: with a password set, a line with no "%" kills the server thread; the "%" comes first,
	-- and only once, so the firmware's "text from the first %" is the whole line.
	if bytes:sub(1, 1) ~= "%" then return nil, "no % first" end
	if bytes:find("%", 2, true) then return nil, "a second %" end
	-- One line: one CR at the end, no other line end, printable text before it (08 R2.1: CR, LF and
	-- CR LF each end a line; bytes after the first line are discarded).
	if bytes:sub(-1) ~= "\r" then return nil, "no CR at the end" end
	local body = bytes:sub(1, -2)
	if body:find("[^ -~]") then return nil, "not one printable line" end
	local class, cmd, rest = body:match("^%%([12])([A-Z][A-Z][A-Z][A-Z0-9])(.*)$")
	if not class then return nil, "malformed" end
	if NEVER[cmd] then return nil, "never send " .. cmd end
	local set = SETS[cmd]
	if set then
		if not set[rest] then return nil, "never send this " .. cmd end
		return true
	end
	if QUERIES[cmd] and rest == " ?" then return true end
	return nil, "not a line of v1"
end

-- The public copy, the reverse map and each line's command.
local BY_BYTES, CMD_OF = {}, {}
M.LINES = {}
for name, set in pairs(BUILT) do
	local entry = { lines = {} }
	for key, bytes in pairs(set) do
		assert(M.check(bytes), "projector.pjlink: " .. name .. " breaks V23")
		assert(not BY_BYTES[bytes], "projector.pjlink: a line listed twice")
		BY_BYTES[bytes] = name
		entry.class, entry.cmd = bytes:sub(2, 2), bytes:sub(3, 6)
		entry.lines[#entry.lines + 1] = bytes
		if key ~= BARE then
			entry.params = entry.params or {}
			entry.params[#entry.params + 1] = key
		end
	end
	table.sort(entry.lines)
	if entry.params then table.sort(entry.params) end
	CMD_OF[name] = entry.cmd
	M.LINES[name] = entry
end

-- A parameter as BUILT keys it: none, a text, or a whole number as its digits.
local function param_key(param)
	if param == nil then return BARE end
	if type(param) == "string" then return param end
	if type(param) == "number" and param == math.floor(param) and param >= 0 and param <= 99 then
		return string.format("%d", param)
	end
	return nil
end

function M.line(name, param)
	local set = type(name) == "string" and BUILT[name] or nil
	local key = set and param_key(param)
	local bytes = key ~= nil and set[key] or nil
	if type(bytes) ~= "string" then return nil, "not allowed" end
	return bytes
end

function M.allowed(bytes)
	return type(bytes) == "string" and BY_BYTES[bytes] or nil
end

function M.command(line_or_name)
	if type(line_or_name) ~= "string" then return nil end
	local name = BY_BYTES[line_or_name] or line_or_name
	return CMD_OF[name]
end

-- One line as the projector sends it: leading NULs, spaces, CRs and LFs
-- dropped (§4.3; a leading CR is the second CR of an RCNC reply, 08 R2.2);
-- the line ends at the first CR or LF (08 R2.1); trailing NULs and spaces
-- dropped (the greeting's space before its CR, 08 R2.1).
local function one_line(raw)
	local s = raw:gsub("^[%z \r\n]+", "")
	local stop = s:find("[\r\n]")
	if stop then s = s:sub(1, stop - 1) end
	return (s:gsub("[%z ]+$", ""))
end

function M.greeting(raw)
	if type(raw) ~= "string" then return nil, "not text" end
	local s = one_line(raw)
	-- "PJLINK 0 " + CR, with the space (08 R2.1, UNIT); "PJLINK 0" + CR without it (03 §3.2).
	if s == "PJLINK 0" then return { auth = false } end
	-- "PJLINK 1 " + 8 lower-case hex + CR (08 R2.1); 03 §3.2 says 8 hex digits, and the digest takes
	-- them exactly as received (03 §3.3.1), so their case is kept.
	local seed = s:match("^PJLINK 1 (%x%x%x%x%x%x%x%x)$")
	if seed then return { auth = true, seed = seed } end
	-- 03 §3.2: not a defined greeting; one AWOL client reads it as a refused session.
	if s == "PJLINK ERRA" then return { erra = true } end
	return nil, "not pjlink"
end

function M.auth_prefix(seed, password, md5hex)
	if type(seed) ~= "string" or not seed:match("^%x%x%x%x%x%x%x%x$") then return nil, "bad seed" end
	if type(password) ~= "string" or password == "" then return nil, "no password" end
	if type(md5hex) ~= "function" then return nil, "no md5" end
	-- 03 §3.3.1: the hex MD5 of the seed with the password appended, nothing in between, in front
	-- of the line; 08 R2.1: the firmware compares it ignoring case. Neither the password nor the
	-- digest goes into a message.
	local ok, digest = pcall(md5hex, seed .. password)
	if not ok or type(digest) ~= "string" or #digest ~= 32 or digest:find("[^%x]") then
		return nil, "bad digest"
	end
	return digest:lower()
end

-- The command a reply must carry: none, a command's four letters, a name
-- of LINES or a line of BUILT.
local function wanted(cmd)
	if cmd == nil then return true, nil end
	if type(cmd) ~= "string" then return false end
	local of = M.command(cmd)
	if of then return true, of end
	if cmd:match("^[A-Z][A-Z][A-Z][A-Z0-9]$") then return true, cmd end
	return false
end

function M.reply(raw, cmd)
	if type(raw) ~= "string" then return nil, "not text" end
	local known, want = wanted(cmd)
	if not known then return nil, "bad command" end
	local s = one_line(raw)
	if s == "" then return nil, "empty" end
	local at = s:find("%", 1, true)
	if not at then
		-- 08 R2.1: "PJLINK ERRA" + CR after a wrong digest, then the close.
		if s == "PJLINK ERRA" then return { erra = true } end
		return nil, "not a reply"
	end
	-- 08 R2.2: "%" + class + four upper-case letters + "=" + value. Text before the first "%" is
	-- ignored (08 R2.1, §4.3). The class is fixed per command and is not always the request's
	-- (1 or 2), so it is taken as it comes; the letters are compared exactly (08 R2.1).
	local class, got, value = s:sub(at):match("^%%([12])([A-Z][A-Z][A-Z][A-Z0-9])=(.*)$")
	if not class then return nil, "malformed" end
	if want and got ~= want then return nil, "other command" end
	local out = { class = class, cmd = got, value = value }
	-- 08 R2.2: ERR3 for INPT ? outside LiveTV, ERR2 for RCNC 9; ERR1 to ERR4 as 03 lists them for
	-- a firmware that follows the specification (§5.2).
	if value:match("^ERR[1-4]$") then out.err = value end
	return out
end

-- 08 R2.4: what the projector sends to UDP 4352, always class 2.
local NOTIFY = { LKUP = true, POWR = true, INPT = true, ACKN = true }

function M.datagram(raw)
	local items = {}
	if type(raw) ~= "string" then return items, "not text" end
	-- 08 R2.4: "%2LKUP=<MAC>", "%2POWR=1", "%2INPT=3x", each + CR; "%2ACKN=<MAC>" with no
	-- terminator. So an item runs from its "%" to the next "%", CR, LF or NUL, and one datagram may
	-- hold several (§4.14). Anything else, the driver's own "%2SRCH" included, is dropped.
	for body in raw:gmatch("%%([^%%\r\n%z]*)") do
		local cmd, value = body:match("^2([A-Z][A-Z][A-Z][A-Z])=(.*)$")
		if cmd and NOTIFY[cmd] then
			value = value:gsub(" +$", "")
			local item = { cmd = cmd, value = value }
			if cmd == "LKUP" or cmd == "ACKN" then item.mac = M.mac(value) end
			items[#items + 1] = item
		end
	end
	if #items == 0 then return items, "no item" end
	return items
end

-- A MAC in either case (08 R2.4 sends it upper case; C4:GetDeviceMAC's example is upper case, API
-- 32_serial_network_device/_7-GetDeviceMAC.md), separated by colons or hyphens or not at all, as
-- six lower-case octets with colons. The zero address and group addresses (the low bit of the
-- first octet set, broadcast included) are never a projector's own: nil.
function M.mac(text)
	if type(text) ~= "string" then return nil end
	local s = text:match("^%s*(.-)%s*$")
	local hex
	if #s == 17 then
		local sep = s:sub(3, 3)
		if sep ~= ":" and sep ~= "-" then return nil end
		local octets = {}
		for i = 1, 6 do
			local octet = s:sub(3 * i - 2, 3 * i - 1)
			if not octet:match("^%x%x$") then return nil end
			if i < 6 and s:sub(3 * i, 3 * i) ~= sep then return nil end
			octets[i] = octet
		end
		hex = table.concat(octets)
	elseif #s == 12 and not s:find("[^%x]") then
		hex = s
	else
		return nil
	end
	hex = hex:lower()
	if hex == "000000000000" or tonumber(hex:sub(1, 2), 16) % 2 == 1 then return nil end
	return (hex:gsub("(%x%x)", "%1:"):sub(1, 17))
end

-- §3.4's codes; 08 R2.2: "0" is LiveTV on another source, "ERR3" an Android screen in front.
local INPUTS = { ["31"] = "31", ["32"] = "32", ["33"] = "33", ["34"] = "34", ["0"] = "other", ERR3 = "android" }

function M.input(value)
	if type(value) == "table" then
		if value.cmd ~= "INPT" then return nil end
		value = value.err or value.value
	end
	if type(value) ~= "string" then return nil end
	return INPUTS[value]
end

return M
