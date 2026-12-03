-- common/md5.lua: MD5 in pure Lua 5.1 arithmetic (docs/v1-design.md V22).
-- The vectors are RFC 1321's test suite (appendix A.5), the PJLink digest
-- example of docs/research/03-pjlink-wol.md section 3.3.1 (recomputed there),
-- and digests at every padding boundary, computed with Python's hashlib.
local md5 = require("common.md5")

describe("common.md5", function()
	it("gives RFC 1321's test suite", function()
		assert.equal("d41d8cd98f00b204e9800998ecf8427e", md5.hex(""))
		assert.equal("0cc175b9c0f1b6a831c399e269772661", md5.hex("a"))
		assert.equal("900150983cd24fb0d6963f7d28e17f72", md5.hex("abc"))
		assert.equal("f96b697d7cb7938d525a2f31aaf161d0", md5.hex("message digest"))
		assert.equal("c3fcd3d76192e4007dfb496cca67e13b", md5.hex("abcdefghijklmnopqrstuvwxyz"))
		assert.equal("d174ab98d277d9f5a5611c2c9f419d9f",
			md5.hex("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"))
		assert.equal("57edf4a22be3c955ac49da2e2107b67a", md5.hex(string.rep("1234567890", 8)))
	end)

	it("gives the PJLink digest of the research note: seed then password, nothing between", function()
		-- 03 section 3.3.1: random 498e4a67, password JBMIAProjectorLink.
		assert.equal("5d8409bc1c3fa39749434aa3a5c38682", md5.hex("498e4a67" .. "JBMIAProjectorLink"))
		-- The spec's typo (a space between them) gives another digest: the trap the note names.
		local spaced = md5.hex("498e4a67 JBMIAProjectorLink")
		assert.equal("41ed21a57e44243acdae9ca55e2b8f1a", spaced)
		-- The placeholder password, with a seed of the fake projector's form.
		assert.equal("cfc4d49e399a0babaef496f1aa80aac6", md5.hex("1a2b3c4d" .. "TEST-PASSWORD-NOT-REAL"))
	end)

	it("is right at every padding boundary (one, two and three blocks)", function()
		local cases = {
			{ 55, "04364420e25c512fd958a70738aa8f72" },
			{ 56, "668a72d5ba17f08e62dabcafad6db14b" },
			{ 57, "693037871c4a9d3d8685018905cb530a" },
			{ 63, "7dc2ca208106a2f703567bdff99d8981" },
			{ 64, "c1bb4f81d892b2d57947682aeb252456" },
			{ 65, "1bc932052302d074bdec39795fe00cf6" },
			{ 119, "ab347a5f68c8a443cfcddc633f12c24f" },
			{ 120, "fb98667f98096de92620b64f46e1c5b5" },
			{ 127, "a0b28c1da68705c2ff883fe279b72753" },
			{ 128, "d69cb61a6ee87200676eb0d4b90edbcb" },
			{ 129, "3926841d393c00c3f36260e5ace10dc1" },
			{ 1000, "398533d48111e9f664b1f64cb10c4b63" },
		}
		for _, case in ipairs(cases) do
			assert.equal(case[2], md5.hex(string.rep("x", case[1])), case[1] .. " bytes")
		end
	end)

	it("hashes bytes, not text: NUL, high bytes and every byte value", function()
		assert.equal("693e9af84d3dfcc71e640e005bdc5e2e", md5.hex("\0\0\0"))
		assert.equal("aabd2b2a451504e119a243d8e775fdad", md5.hex(string.rep("\255", 64)))
		local all = {}
		for b = 0, 255 do all[#all + 1] = string.char(b) end
		assert.equal("e2c865db4162bed963bfaa9ef6ac18f0", md5.hex(table.concat(all)))
	end)

	it("answers 32 lower-case hex characters, and digest the same 16 bytes raw", function()
		local hex = md5.hex("498e4a67JBMIAProjectorLink")
		assert.equal(32, #hex)
		assert.is_nil(hex:find("[^0-9a-f]"))
		local raw = md5.digest("498e4a67JBMIAProjectorLink")
		assert.equal(16, #raw)
		assert.equal(hex, (raw:gsub(".", function(c) return string.format("%02x", c:byte()) end)))
	end)

	it("keeps no state between calls", function()
		local first = md5.hex("abc")
		md5.hex(string.rep("y", 300))
		md5.digest("message digest")
		assert.equal(first, md5.hex("abc"))
	end)

	it("refuses anything but a string", function()
		assert.has_error(function() md5.hex(nil) end)
		assert.has_error(function() md5.hex(12345) end)
		assert.has_error(function() md5.digest({}) end)
	end)
end)
