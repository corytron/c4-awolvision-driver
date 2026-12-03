-- projector/k01.lua (docs/v1-design.md §4.4, §5.3, V23), table-driven over
-- the k01 section of tests/fixtures/pjlink_lines.lua, and held to the fake
-- projector's own table (tests/fixtures/fake_projector.json, k01_table) so the
-- driver and the fake cannot drift. The never-send property is proven by
-- trying: every id a broad enumeration can produce builds one of §5.3's
-- sixteen frames (thirteen of v1 and, V52, the two volume steps and the mute
-- key, dormant until the audio gate) or nothing, and every V23 row is refused
-- by its name. The lock, restore-defaults, language, clock and setup-wizard
-- functions are tried by name only: their bytes appear nowhere in the
-- repository.
local k01 = require("projector.k01")
local json = require("dkjson")
local F = require("fixtures.pjlink_lines").k01

local FAKE = "tests/fixtures/fake_projector.json"

local function show(s)
	return (tostring(s):gsub("%c", function(c) return string.format("\\%d", c:byte()) end))
end

-- The fake projector's 4660 table, by id, and its query frames.
local function fake_table()
	local file = assert(io.open(FAKE, "rb"))
	local doc = assert(json.decode(file:read("*a")))
	file:close()
	local rows = {}
	for _, row in ipairs(doc.k01_table) do rows[row.id] = row end
	return rows, doc.profiles.ltv3500pro.k01_queries
end

-- V23 for 4660, as this spec states it on bytes (not the module's check()).
local function v23_ok(b)
	if type(b) ~= "string" or #b ~= 9 or b:sub(1, 4) ~= "k01s" or b:sub(-1) ~= "\r" then return false end
	if b:sub(1, -2):find("[%z\r\n]") then return false end
	for _, start in ipairs(F.never_shapes) do
		if b:sub(1, #start) == start then return false end
	end
	return true
end

local function expected_set()
	local set, n = {}, 0
	for _, row in ipairs(F.frames) do
		set[row.bytes] = row.id
		n = n + 1
	end
	return set, n
end

describe("projector.k01", function()
	it("builds the sixteen frames of §5.3 byte for byte, the power key with 0x60", function()
		local _, n = expected_set()
		assert.equal(16, n)
		for _, row in ipairs(F.frames) do assert.equal(row.bytes, k01.frame(row.id), row.id) end
		assert.equal(0x60, k01.frame("power_off"):byte(5))
	end)

	it("has the OK of the power-off dialog as the existing key_enter row (U004): a key, no new frame", function()
		-- power_confirm.lua presses OK once after the Power_Off (the settling contract of 2026-12-03): the frame is
		-- the enter key of §5.3, which the session of that day acknowledged on the same link, not a seventeenth row
		assert.equal("k01sU004\r", k01.frame("key_enter"))
		assert.equal("key", k01.ROWS.key_enter.kind)
		assert.equal("key_enter", k01.allowed("k01sU004\r"))
		assert.is_true(k01.check("k01sU004\r"))
		local _, n = expected_set()
		assert.equal(16, n)
	end)

	it("holds exactly §5.3's rows in ROWS, each with its frame and kind", function()
		local want = {}
		for _, row in ipairs(F.frames) do want[row.id] = { frame = row.bytes, kind = row.kind } end
		assert.same(want, k01.ROWS)
	end)

	it("has no query rows: every kind is a toggle (power, mute), an input or a key (the keys, the steps)", function()
		local kinds = { toggle = 0, absolute = 0, key = 0 }
		for id, row in pairs(k01.ROWS) do
			assert.truthy(kinds[row.kind], id .. " is a " .. tostring(row.kind))
			kinds[row.kind] = kinds[row.kind] + 1
		end
		assert.same({ toggle = 2, absolute = 4, key = 10 }, kinds)
		-- 08 R1.1: no frame reaches a query in build 20250506, and the fake agrees.
		local _, queries = fake_table()
		for name, query in pairs(queries) do assert.is_nil(query.frame, "the fake has a frame for " .. name) end
	end)

	it("sends each row as the fake projector's table has it", function()
		local rows = fake_table()
		for _, row in ipairs(F.frames) do
			local fake_id = row.fake or row.id
			local fake = assert(rows[fake_id], "the fake has no row " .. fake_id)
			assert.equal(fake.frame, k01.frame(row.id), row.id)
			assert.equal("exact", fake.match, row.id)
			assert.equal(row.ack, fake.ack, row.id)
		end
	end)

	it("refuses every other row of the fake's table, and the fake's names of the three audio rows", function()
		local rows = fake_table()
		local covered = {}
		for _, row in ipairs(F.frames) do covered[row.fake or row.id] = true end
		for _, name in ipairs(F.fake_names) do
			assert.truthy(covered[name], name)
			-- the fake's ids are not the driver's: a caller that carries one over gets nothing
			assert.is_nil(k01.ROWS[name], name)
			assert.same({ nil, "never send" }, { k01.frame(name) })
		end
		local others = 0
		for id, fake in pairs(rows) do
			if not covered[id] then
				others = others + 1
				local got, why = k01.frame(id)
				assert.is_nil(got, id)
				assert.equal("never send", why)
				assert.is_nil(k01.allowed(fake.frame), id)
			end
		end
		assert.is_true(others > 0)
	end)

	it("refuses every V23 row by name, and the settings functions by name", function()
		for _, list in ipairs({ F.refused, F.settings }) do
			for _, id in ipairs(list) do
				local got, why = k01.frame(id)
				assert.is_nil(got, id .. " built " .. show(got))
				assert.equal("never send", why)
				assert.is_nil(k01.frame(id:upper()))
			end
		end
	end)

	it("builds nothing but §5.3's frames, whatever id it is given", function()
		local expected = expected_set()
		local rows = fake_table()
		local ids = { "", " ", "k01s`000\r", "k01sU004\r", "frame", "ROWS", "__index", 0, 1, 13, -1, 0.5, math.huge,
			0 / 0, true, false, {}, print }
		for id in pairs(rows) do ids[#ids + 1] = id end
		for _, list in ipairs({ F.refused, F.settings }) do
			for _, id in ipairs(list) do ids[#ids + 1] = id end
		end
		for id in pairs(k01.ROWS) do
			for _, v in ipairs({ id, id:upper(), id .. " ", " " .. id, id .. "\r", id .. "\0", id:sub(1, -2), id .. "s",
				(id:gsub("_", "")) }) do
				ids[#ids + 1] = v
			end
		end
		for i = 0, 255 do ids[#ids + 1] = string.char(i) end
		local seen, bad = {}, {}
		local tried = 0
		for _, id in ipairs(ids) do
			tried = tried + 1
			local got, why = k01.frame(id)
			if got == nil then
				if why ~= "never send" then bad[#bad + 1] = show(id) .. ": why " .. show(why) end
			else
				seen[got] = true
				if not expected[got] then bad[#bad + 1] = show(id) .. ": built " .. show(got) end
				if not v23_ok(got) then bad[#bad + 1] = show(id) .. ": breaks V23: " .. show(got) end
			end
		end
		assert.same({}, bad)
		assert.is_true(tried > 300)
		for bytes in pairs(expected) do assert.truthy(seen[bytes], "never reached " .. show(bytes)) end
	end)

	it("never builds a frame that starts like a never-send row, nor with an LF or a second frame", function()
		for _, row in ipairs(F.frames) do
			local bytes = k01.frame(row.id)
			assert.is_true(v23_ok(bytes), row.id)
			assert.is_nil(bytes:find("\n", 1, true))
			assert.equal(1, select(2, bytes:gsub("\r", "")))
			assert.equal(1, select(2, bytes:gsub("k01s", "")))
		end
	end)

	it("cannot be widened by changing ROWS", function()
		local saved = k01.ROWS.key_up
		k01.ROWS.key202_a = { frame = "k01sA000\r", kind = "key" }
		k01.ROWS.key_up = { frame = "k01sU005\r", kind = "key" }
		k01.ROWS.vol_set = { frame = "k01sP050\r", kind = "absolute" }
		local ok, err = pcall(function()
			assert.is_nil(k01.frame("key202_a"))
			assert.equal("k01sU000\r", k01.frame("key_up"))
			assert.is_nil(k01.allowed("k01sA000\r"))
			assert.is_nil(k01.frame("vol_set"))
			assert.is_nil(k01.allowed("k01sP050\r"))
			assert.is_nil(k01.allowed("k01sU005\r"))
		end)
		k01.ROWS.key202_a = nil
		k01.ROWS.vol_set = nil
		k01.ROWS.key_up = saved
		assert(ok, err)
	end)

	describe("the audio rows (V52)", function()
		it("holds the two volume steps as keys and the mute key as a toggle", function()
			assert.same({ frame = "k01sP201\r", kind = "key" }, k01.ROWS.vol_up)
			assert.same({ frame = "k01sP200\r", kind = "key" }, k01.ROWS.vol_down)
			assert.same({ frame = "k01sU009\r", kind = "toggle" }, k01.ROWS.mute_key)
			assert.equal("vol_up", k01.allowed("k01sP201\r"))
			assert.equal("vol_down", k01.allowed("k01sP200\r"))
			assert.equal("mute_key", k01.allowed("k01sU009\r"))
		end)

		it("allows P200 and P201 and no other P value: the absolute volume is a stub that never replies", function()
			for n = 0, 999 do
				local bytes = string.format("k01sP%03d\r", n)
				local ok = k01.check(bytes)
				if n == 200 or n == 201 then
					assert.is_true(ok, bytes)
				else
					assert.is_nil(ok, bytes)
					assert.is_nil(k01.allowed(bytes), bytes)
				end
			end
			-- Q001 and Q000 (the mute on and off stubs) stay refused
			for _, bytes in ipairs({ "k01sQ001\r", "k01sQ000\r" }) do assert.is_nil(k01.check(bytes), bytes) end
		end)

		it("allows U009 beside U000 to U004 and U006 to U008, and not U005 (the input key) or beyond", function()
			for n = 0, 15 do
				local bytes = string.format("k01sU%03d\r", n)
				local ok = k01.check(bytes)
				if n == 5 or n > 9 then
					assert.is_nil(ok, bytes)
				else
					assert.is_true(ok, bytes)
				end
			end
		end)

		it("writes each frame as one 9-byte write ending in one CR, with no LF", function()
			for _, id in ipairs({ "vol_up", "vol_down", "mute_key" }) do
				local bytes = k01.frame(id)
				assert.equal(9, #bytes)
				assert.equal(1, select(2, bytes:gsub("\r", "")))
				assert.is_nil(bytes:find("\n", 1, true))
			end
		end)
	end)

	describe("check() and allowed()", function()
		it("pass every frame of §5.3 and name it", function()
			for _, row in ipairs(F.frames) do
				assert.is_true(k01.check(row.bytes), row.id)
				assert.equal(row.id, k01.allowed(row.bytes))
			end
		end)

		it("refuse every never-send shape written as bytes", function()
			for _, bytes in ipairs(F.unsafe_bytes) do
				local ok, why = k01.check(bytes)
				assert.is_nil(ok, show(bytes))
				assert.is_string(why)
				assert.is_nil(k01.allowed(bytes), show(bytes))
			end
			assert.is_nil(k01.check(nil))
			assert.is_nil(k01.allowed(nil))
		end)
	end)

	describe("reply()", function()
		it("reads k01y as an ACK and k01n as a NAK", function()
			for _, row in ipairs(F.replies) do
				assert.same(row.expect, k01.reply(row.raw), show(row.raw) .. " (" .. row.src .. ")")
			end
		end)

		it("refuses anything else", function()
			for _, row in ipairs(F.bad_replies) do
				local got, why = k01.reply(row.raw)
				assert.is_nil(got, show(row.raw))
				assert.equal(row.why, why, show(row.raw))
			end
		end)
	end)

	it("is pure: loads and runs with no C4, sets no global, and answers the same every time", function()
		local before = {}
		for k in pairs(_G) do before[k] = true end
		local saved_c4 = rawget(_G, "C4")
		_G.C4 = setmetatable({}, { __index = function(_, k) error("C4." .. tostring(k) .. " used") end })
		package.loaded["projector.k01"] = nil
		local ok, err = pcall(function()
			local fresh = require("projector.k01")
			for _ = 1, 2 do
				for _, row in ipairs(F.frames) do assert.equal(row.bytes, fresh.frame(row.id)) end
				for _, id in ipairs(F.refused) do assert.is_nil(fresh.frame(id)) end
				for _, row in ipairs(F.replies) do assert.same(row.expect, fresh.reply(row.raw)) end
				assert.is_true(fresh.check("k01sU007\r"))
				assert.equal("key_back", fresh.allowed("k01sU007\r"))
			end
		end)
		_G.C4 = saved_c4
		package.loaded["projector.k01"] = k01
		assert(ok, err)
		for k in pairs(_G) do assert.truthy(before[k], "new global " .. tostring(k)) end
	end)
end)
