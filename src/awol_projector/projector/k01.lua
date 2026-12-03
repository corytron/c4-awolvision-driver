-- The codec of the projector's second control server, TCP 4660
-- (docs/v1-design.md §4.4, §5.3, V23): the exact bytes of the frames v1 may
-- send there, and the parser of its one-line replies. The frames are those of
-- the server's own table in AWOL's public firmware build 20250506
-- (docs/research/08-firmware-reread.md R1.2, cited "08"); the ids are the
-- fake projector's (tests/fixtures/fake_projector.json, k01_table).
--
-- v1's rows: the power key, four inputs and eight keys, and (V52, built dormant
-- until the audio gate, v1 §3.12) the two volume steps and the mute key. There
-- is no query row: no frame sent to 4660 reaches a status query in this build
-- (08 R1.1). The safety property (V23): frame() cannot build anything else,
-- whatever it is given. It only looks bytes up in FRAMES, a closed table of
-- named ops; an unknown name is refused, so a frame of the never-send list
-- (key 202, the stubs that never reply: every `P` frame with a value but the
-- two steps, `Q001` and `Q000`; the rows without a handler, the inputs this
-- model lacks, and every lock, restore-defaults, language, clock and
-- setup-wizard function, whose bytes appear nowhere in this repository)
-- cannot be asked for. ROWS is a copy for reading: changing it changes
-- nothing here. Every frame must also pass check(), or this module refuses to
-- load.
--
-- Pure: no C4 call, no state between calls.
--
--   k01.ROWS              id -> { frame, kind }   kind: "toggle" | "absolute" | "key"
--                         (vol_up, vol_down: key; mute_key: toggle; all three audio frame only)
--   k01.frame(id)         -> bytes | nil, "never send"
--   k01.check(bytes)      -> true | nil, why       (V23 as a rule)
--   k01.allowed(bytes)    -> id | nil              (bytes exactly a frame of FRAMES)
--   k01.reply(raw)        -> { ack = true } | { nak = true } | nil, why

local M = {}

-- 08 R1.2: each frame ends in CR, which the exact match includes; the server
-- matches each read whole (08 R3.1), so a frame goes in one write and never
-- gets an LF.
local FRAMES = {
	-- Power_Off: ACK first, then Android's power key as a short press, set to sleep: a toggle
	-- (08 R1.2, R1.4). 0x60 is the grave accent.
	power_off = { frame = "k01s`000\r", kind = "toggle" },
	-- Input_HDMI1 to _HDMI3 and Input_AV: the source broadcast (indexes 5, 6, 7, 2), then the ACK,
	-- before the switch (08 R1.2, R3.2). Read back over PJLink only (08 R1.1).
	input_hdmi1 = { frame = "k01sB014\r", kind = "absolute" },
	input_hdmi2 = { frame = "k01sB024\r", kind = "absolute" },
	input_hdmi3 = { frame = "k01sB034\r", kind = "absolute" },
	input_av = { frame = "k01sB001\r", kind = "absolute" },
	-- Key_Pad_UP, DOWN, LEFT, RIGHT, ENTER (Android keys 19 to 22 and 66): the ACK comes while the key
	-- is still in flight (08 R1.2, R3.2).
	key_up = { frame = "k01sU000\r", kind = "key" },
	key_down = { frame = "k01sU001\r", kind = "key" },
	key_left = { frame = "k01sU002\r", kind = "key" },
	key_right = { frame = "k01sU003\r", kind = "key" },
	key_enter = { frame = "k01sU004\r", kind = "key" },
	-- Key_Pad_MENU, EXIT (BACK) and SETTING (Android keys 82, 4, 176), as above.
	key_menu = { frame = "k01sU006\r", kind = "key" },
	key_back = { frame = "k01sU007\r", kind = "key" },
	key_settings = { frame = "k01sU008\r", kind = "key" },
	-- Android's volume keys 24 and 25 (the fake's volume_up and volume_down), acknowledged while
	-- the key is in flight (08 R1.2, R3.2; the acknowledgements are FW only until H30). One index
	-- a key, so a step is a key: written at most once per request, never repeated (V52, §5.7).
	vol_up = { frame = "k01sP201\r", kind = "key" },
	vol_down = { frame = "k01sP200\r", kind = "key" },
	-- Android's volume-mute key (the fake's key_mute): a toggle, acknowledged (08 R1.2). Written at
	-- most once per request. Whether it flips the same mute as AVMT 21 is H31's question (V52).
	mute_key = { frame = "k01sU009\r", kind = "toggle" },
}

-- V23 as a rule on bytes, stated apart from FRAMES, which must pass it: the
-- shapes of the power key, the four inputs this model has (§3.4), the eight
-- keys, the two volume steps and the mute key, each exactly 9 bytes with its
-- CR. Everything else, U005 (the input key), every other U and B row, the
-- `P` stubs with any other value (the absolute volume, 08 R1.2) and every
-- other letter after "k01s", is outside them.
local SHAPES = {
	"^k01s`000\r$",
	"^k01sB0[123]4\r$",
	"^k01sB001\r$",
	"^k01sU00[0-4]\r$",
	"^k01sU00[6-9]\r$",
	"^k01sP20[01]\r$",
}

function M.check(bytes)
	if type(bytes) ~= "string" then return nil, "not text" end
	if #bytes ~= 9 then return nil, "not one frame" end
	for _, shape in ipairs(SHAPES) do
		if bytes:match(shape) then return true end
	end
	return nil, "never send"
end

local BY_BYTES = {}
M.ROWS = {}
for id, row in pairs(FRAMES) do
	assert(M.check(row.frame), "projector.k01: " .. id .. " breaks V23")
	assert(not BY_BYTES[row.frame], "projector.k01: a frame listed twice")
	BY_BYTES[row.frame] = id
	M.ROWS[id] = { frame = row.frame, kind = row.kind }
end

function M.frame(id)
	local row = type(id) == "string" and FRAMES[id] or nil
	if not row then return nil, "never send" end
	return row.frame
end

function M.allowed(bytes)
	return type(bytes) == "string" and BY_BYTES[bytes] or nil
end

-- 08 R1.2: ACK is "k01y" + CR and NAK "k01n" + CR, with no LF. The line is
-- read as §4.3 reads PJLink's: leading NULs, spaces, CRs and LFs dropped, the
-- line ends at the first CR or LF, trailing NULs and spaces dropped.
function M.reply(raw)
	if type(raw) ~= "string" then return nil, "not text" end
	local s = raw:gsub("^[%z \r\n]+", "")
	local stop = s:find("[\r\n]")
	if stop then s = s:sub(1, stop - 1) end
	s = s:gsub("[%z ]+$", "")
	if s == "k01y" then return { ack = true } end
	if s == "k01n" then return { nak = true } end
	if s == "" then return nil, "empty" end
	return nil, "unknown reply"
end

return M
