-- MD5 (RFC 1321) in pure Lua 5.1 arithmetic: no bit library, no C module,
-- nothing from Snap One. The PJLink password digest is the lower-case hex
-- MD5 of the greeting's seed followed by the password, with nothing between
-- them (docs/research/03-pjlink-wol.md section 3.3.1). docs/v1-design.md V22
-- takes MD5 from C4:Hash when C4:GetSupportedDigests() lists it, and from
-- this module otherwise; the driver makes that choice, not this module.
--
-- Pure (docs/v1-design.md section 4.1): no C4 call, no state between calls.
-- The tables below are constants, built once when the module loads.
--
--   local md5 = require("common.md5")
--   md5.hex(text)     -> 32 lower-case hex characters
--   md5.digest(text)  -> the 16 raw bytes
--
-- Words are Lua numbers holding 32-bit unsigned values (doubles carry them
-- exactly); AND and XOR go four bits at a time through 16 x 16 tables.

local M = {}

local byte, char, format, rep = string.byte, string.char, string.format, string.rep
local floor = math.floor
local concat = table.concat

local TWO32 = 4294967296
local MASK = TWO32 - 1

-- AND and XOR of two 4-bit values, index a * 16 + b + 1, computed bit by bit.
local AND4, XOR4 = {}, {}
for a = 0, 15 do
	for b = 0, 15 do
		local x, y, r_and, r_xor, bit = a, b, 0, 0, 1
		for _ = 1, 4 do
			local p, q = x % 2, y % 2
			if p == 1 and q == 1 then r_and = r_and + bit end
			if p ~= q then r_xor = r_xor + bit end
			x, y, bit = (x - p) / 2, (y - q) / 2, bit * 2
		end
		AND4[a * 16 + b + 1] = r_and
		XOR4[a * 16 + b + 1] = r_xor
	end
end

-- A bitwise operation on two 32-bit words, through one of the 4-bit tables.
local function op(t, x, y)
	local r, place = 0, 1
	for _ = 1, 8 do
		local p, q = x % 16, y % 16
		r = r + t[p * 16 + q + 1] * place
		x, y, place = (x - p) / 16, (y - q) / 16, place * 16
	end
	return r
end

local function band(x, y) return op(AND4, x, y) end
local function bxor(x, y) return op(XOR4, x, y) end
local function bor(x, y) return x + y - band(x, y) end
local function bnot(x) return MASK - x end

-- Left rotation by s bits; no intermediate value reaches 2^32.
local function rotl(x, s)
	local hi = 2 ^ (32 - s)
	return (x % hi) * 2 ^ s + floor(x / hi)
end

-- RFC 1321 section 3.4: the shift amounts, and T[i] = floor(2^32 * abs(sin(i)))
-- written out rather than computed, so no platform's sin can change a bit.
local S = {
	7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
	5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
	4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
	6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
}
local T = {
	0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
	0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
	0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
	0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
	0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
	0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
	0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
	0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
}

-- One 64-byte block of `msg`, starting at byte `at`, into the state h.
local function block(h, msg, at)
	local X = {}
	for i = 0, 15 do
		local b1, b2, b3, b4 = byte(msg, at + i * 4, at + i * 4 + 3)
		X[i] = b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
	end
	local a, b, c, d = h[1], h[2], h[3], h[4]
	for i = 0, 63 do
		local f, g
		if i < 16 then
			f, g = bxor(d, band(b, bxor(c, d))), i                 -- F = (b and c) or (not b and d)
		elseif i < 32 then
			f, g = bxor(c, band(d, bxor(b, c))), (5 * i + 1) % 16  -- G = (b and d) or (c and not d)
		elseif i < 48 then
			f, g = bxor(bxor(b, c), d), (3 * i + 5) % 16           -- H = b xor c xor d
		else
			f, g = bxor(c, bor(b, bnot(d))), (7 * i) % 16          -- I = c xor (b or not d)
		end
		local sum = (a + f + T[i + 1] + X[g]) % TWO32
		a, d, c = d, c, b
		b = (b + rotl(sum, S[i + 1])) % TWO32
	end
	h[1] = (h[1] + a) % TWO32
	h[2] = (h[2] + b) % TWO32
	h[3] = (h[3] + c) % TWO32
	h[4] = (h[4] + d) % TWO32
end

-- RFC 1321 sections 3.1 and 3.2: a 1 bit, zeros to 56 bytes modulo 64, then
-- the length in bits as 64 bits, low byte first.
local function padded(msg)
	local bits = #msg * 8
	local len = {}
	for i = 1, 8 do
		local b = bits % 256
		len[i] = char(b)
		bits = (bits - b) / 256
	end
	return msg .. "\128" .. rep("\0", (55 - #msg) % 64) .. concat(len)
end

-- The four state words of the digest of `text`.
local function words(text)
	if type(text) ~= "string" then
		error("md5: a string is needed, got " .. type(text), 3)
	end
	local msg = padded(text)
	local h = { 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476 }
	for at = 1, #msg, 64 do
		block(h, msg, at)
	end
	return h
end

-- Each word's bytes, low byte first (RFC 1321 section 3.5).
local function each_byte(h, fn)
	for i = 1, 4 do
		local w = h[i]
		for _ = 1, 4 do
			local b = w % 256
			fn(b)
			w = (w - b) / 256
		end
	end
end

function M.hex(text)
	local out = {}
	each_byte(words(text), function(b) out[#out + 1] = format("%02x", b) end)
	return concat(out)
end

function M.digest(text)
	local out = {}
	each_byte(words(text), function(b) out[#out + 1] = char(b) end)
	return concat(out)
end

return M
