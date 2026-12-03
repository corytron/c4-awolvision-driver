-- The two delay properties as milliseconds (docs/v1-design.md §4.20, decision V33; power-timing-design.md
-- §5.1 and §10.3, cases PE1 and PE2).
--
--   delays.report_ms(raw, cfg) -> ms   -- raw = Properties["Power On Delay (s)"]
--   delays.input_ms(raw, cfg)  -> ms   -- raw = Properties["Input Switch Delay (s)"]
--
-- Pure: no C4 call, no state. `cfg` is projector/config.lua's table (or a spec's own: any field it leaves out,
-- or holds as anything but a finite number, is read from the real config, so a double only names what it
-- changes); nil means the real config.
--
-- What `raw` may be, and what each reads as. A fresh device's property table is empty at its first init
-- (docs/edge-cases-control4.md F28), and a restored project can carry anything, so nothing here raises:
--
--   nil, "", "abc", "7 s", "1e2", "0x10", "7.9.1", a boolean or a table   -> 0 (not a number)
--   a negative number, "-3", "-0.5"                                     -> 0
--   "7", " 7 ", "+7", "007"                                             -> 7 s
--   "7.9" and "7,9" (a point or a comma as the decimal mark)            -> 7 s (a decimal floors, never rounds)
--   above the maximum (REPORT_DELAY_MAX_S or INPUT_DELAY_MAX_S)         -> the maximum
--   exactly the maximum                                                 -> the maximum
--
-- The text is read by pattern, not by tonumber: tonumber would read "0x10" and "1e2" as numbers, which a
-- ranged-integer property in Composer never holds. A number (not a string) is taken as it is; NaN and a
-- negative read 0 and +infinity reads the maximum. The maxima repeat the XML ranges (0 to 120 and 0 to 60);
-- the ledger spec pairs them.
--
-- Both properties are read once, when a Control4 ON is received (PT2, PT7, PE2): the result is kept in the
-- intent and a later change of the property moves nothing already running.

local config = require("projector.config")

local M = {}

local INF = math.huge

-- One of cfg's fields as a finite number, else the real config's: a maximum that is NaN or infinite would
-- let a delay through unclamped (math.floor of infinity is infinity), so only a spec double could reach it.
local function setting(cfg, name)
	local v = type(cfg) == "table" and cfg[name] or nil
	if type(v) ~= "number" or v ~= v or v == INF or v == -INF then
		v = config[name]
	end
	return v
end

-- raw -> whole seconds, 0 to max_s.
local function seconds(raw, max_s)
	local v
	if type(raw) == "number" then
		v = raw
	elseif type(raw) == "string" then
		local sign, int, frac = raw:match("^%s*([+-]?)(%d*)[.,]?(%d*)%s*$")
		if sign == nil or (int == "" and frac == "") then
			return 0
		end
		if sign == "-" then
			return 0
		end
		-- the integer part alone: for a positive number it is the floor, and the fraction needs no reading;
		-- it is all digits, so a runtime that cannot read it back (a run of hundreds of digits) means "huge"
		v = tonumber(int ~= "" and int or "0") or INF
	else
		return 0
	end
	if v ~= v or v <= 0 then
		return 0
	end
	v = math.floor(v)
	max_s = math.max(0, math.floor(max_s))
	if v > max_s then
		v = max_s
	end
	return v
end

-- Power On Delay (s) as milliseconds: how long after the first contact a Control4 ON is told back.
function M.report_ms(raw, cfg)
	return seconds(raw, setting(cfg, "REPORT_DELAY_MAX_S")) * 1000
end

-- Input Switch Delay (s) as milliseconds: extra wait before the first input set of a power-on.
function M.input_ms(raw, cfg)
	return seconds(raw, setting(cfg, "INPUT_DELAY_MAX_S")) * 1000
end

return M
