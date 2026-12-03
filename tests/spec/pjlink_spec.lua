-- projector/pjlink.lua (docs/v1-design.md §4.3, §5.2, V23), table-driven
-- over tests/fixtures/pjlink_lines.lua. The never-send property is proven by
-- trying: every name and parameter a broad enumeration can produce, and every
-- V23 form by name, build nothing outside §5.2, and every line built passes a
-- V23 rule written here independently of the module.
local pjlink = require("projector.pjlink")
local F = require("fixtures.pjlink_lines")

-- Printable bytes, for failure messages.
local function show(s)
	return (tostring(s):gsub("%c", function(c) return string.format("\\%d", c:byte()) end))
end

-- V23, as this spec states it on bytes (not the module's check()).
local function v23_ok(b)
	if type(b) ~= "string" then return false, "not text" end
	if b:sub(1, 1) ~= "%" then return false, "no % first" end
	if select(2, b:gsub("%%", "")) ~= 1 then return false, "not exactly one %" end
	if b:sub(-1) ~= "\r" or b:sub(1, -2):find("[%z\r\n]") then return false, "not one line ending in CR" end
	local cmd = b:sub(3, 6)
	if cmd == "SVOL" or cmd == "MVOL" then return false, "volume" end
	if cmd == "POWR" and b ~= "%1POWR ?\r" and b ~= "%1POWR 0\r" then return false, "POWR" end
	if cmd == "INPT" and b ~= "%1INPT ?\r" and not b:match("^%%1INPT 3[1-4]\r$") then return false, "INPT" end
	-- V23 amended (V52): the blank's 11 and 10 and the audio mute's 21 and 20; 31 and 30 never
	if cmd == "AVMT" and b ~= "%1AVMT ?\r" and not b:match("^%%1AVMT 1[01]\r$")
		and not b:match("^%%1AVMT 2[01]\r$") then
		return false, "AVMT"
	end
	if cmd == "RCNC" and not b:match("^%%2RCNC [0-8]\r$") then return false, "RCNC" end
	return true
end

local function expected_set()
	local set, n = {}, 0
	for _, row in ipairs(F.lines) do
		set[row.bytes] = row.name
		n = n + 1
	end
	return set, n
end

-- Every name the enumeration tries: the module's own, V23's, variants and junk.
local function names_to_try()
	local names = { "POWR", "POWR_ON", "POWR_SET", "POWR_1", "SVOL", "SVOL_Q", "SVOL_UP", "SVOL_DOWN", "MVOL_Q",
		"INPT", "AVMT", "LAMP_Q", "ERST_Q", "INST_Q", "IRES_Q", "RRES_Q", "FREZ", "RAW", "LINE", "",
		"%1POWR 1\r", "PJLINK 2", "#1NAME ?", "__index", 1, 0, true, false, {}, print }
	for _, row in ipairs(F.refused) do
		if row.name ~= nil then names[#names + 1] = row.name end
	end
	for name in pairs(pjlink.LINES) do
		names[#names + 1] = name
		names[#names + 1] = name:lower()
		names[#names + 1] = name .. " "
		names[#names + 1] = " " .. name
		names[#names + 1] = name:sub(1, -2)
		names[#names + 1] = name .. "\r"
	end
	return names
end

-- Every parameter the enumeration tries: none, numbers, every text of one or two
-- characters over an alphabet that holds every code §5.2 uses, every three-digit
-- text, texts with line ends, "%" and NULs, and values of the other types.
local function params_to_try()
	local params = { n = 0 }
	local function add(v)
		params.n = params.n + 1
		params[params.n] = v
	end
	add(nil)
	for i = -20, 120 do add(i) end
	for _, v in ipairs({ 0.5, 4.5, 31.5, -0.0, 1e15, math.huge, -math.huge, 0 / 0 }) do add(v) end
	local alphabet = "0123456789?A %"
	for i = 1, #alphabet do
		local a = alphabet:sub(i, i)
		add(a)
		for j = 1, #alphabet do add(a .. alphabet:sub(j, j)) end
	end
	for i = 0, 999 do add(string.format("%03d", i)) end
	for _, v in ipairs({ "31\r", "31\n", "31\r%1POWR 1", "\0" .. "31", "1\r", "?\r", "0 ", " 0", "OK", "ON", "OFF",
		"on", "off", "HDMI 1", "hdmi1", "1000", string.rep("3", 300), true, false, {}, print }) do
		add(v)
	end
	return params
end

describe("projector.pjlink", function()
	describe("line()", function()
		it("builds every line of §5.2 byte for byte", function()
			local _, n = expected_set()
			-- POWR_Q, 4 INPT_SET, INPT_Q, 2 AVMT_SET, 2 AVMT_MUTE, AVMT_Q, 9 RCNC, 5 identity queries,
			-- SVER_Q, POWR_OFF_FULL, SRCH
			assert.equal(28, n)
			for _, row in ipairs(F.lines) do
				local got, why = pjlink.line(row.name, row.param)
				assert.equal(row.bytes, got, row.name .. " " .. tostring(row.param) .. ": " .. tostring(why))
			end
		end)

		it("takes a parameter as a number or as its digits", function()
			for _, row in ipairs(F.param_forms) do
				assert.equal(row.bytes, pjlink.line(row.name, row.param), row.name .. " " .. tostring(row.param))
			end
		end)

		it("refuses every V23 form it is asked for by name, with 'not allowed'", function()
			for _, row in ipairs(F.refused) do
				local got, why = pjlink.line(row.name, row.param)
				assert.is_nil(got, show(row.name) .. " " .. show(row.param) .. " (" .. row.why .. ") built " .. show(got))
				assert.equal("not allowed", why)
			end
		end)

		it("builds nothing outside §5.2, whatever name and parameter it is given", function()
			local expected = expected_set()
			local seen, built, tried, bad = {}, 0, 0, {}
			local params = params_to_try()
			for _, name in ipairs(names_to_try()) do
				for i = 1, params.n do
					tried = tried + 1
					local got, why = pjlink.line(name, params[i])
					local what = show(name) .. ", " .. show(params[i])
					if got == nil then
						if why ~= "not allowed" then bad[#bad + 1] = what .. ": why " .. show(why) end
					else
						built = built + 1
						seen[got] = true
						if not expected[got] then bad[#bad + 1] = what .. ": built " .. show(got) end
						if not v23_ok(got) then bad[#bad + 1] = what .. ": breaks V23: " .. show(got) end
					end
				end
			end
			assert.same({}, bad)
			assert.is_true(tried > 100000)
			assert.is_true(built > 0)
			for bytes in pairs(expected) do assert.truthy(seen[bytes], "never reached " .. show(bytes)) end
		end)

		it("never copies the caller's text into a line", function()
			for _, param in ipairs({ "31\r%1POWR 1", "?\r%2SVOL ?", "31%", "31 ", "\0" }) do
				for name in pairs(pjlink.LINES) do assert.is_nil(pjlink.line(name, param)) end
			end
		end)

		it("cannot be widened by changing LINES", function()
			local saved = {}
			for name, entry in pairs(pjlink.LINES) do saved[name] = entry end
			pjlink.LINES.SVOL_Q = { cmd = "SVOL", class = "2", lines = { "%2SVOL ?\r" } }
			pjlink.LINES.POWR_Q.lines[1] = "%1POWR 1\r"
			pjlink.LINES.INPT_SET.params[#pjlink.LINES.INPT_SET.params + 1] = "35"
			pjlink.LINES.INPT_SET.lines[#pjlink.LINES.INPT_SET.lines + 1] = "%1INPT 35\r"
			pjlink.LINES.RCNC = nil
			local ok, err = pcall(function()
				assert.is_nil(pjlink.line("SVOL_Q"))
				assert.equal("%1POWR ?\r", pjlink.line("POWR_Q"))
				assert.is_nil(pjlink.line("INPT_SET", "35"))
				assert.equal("%2RCNC 4\r", pjlink.line("RCNC", 4))
			end)
			pjlink.LINES.SVOL_Q = nil
			for name, entry in pairs(saved) do pjlink.LINES[name] = entry end
			pjlink.LINES.POWR_Q.lines[1] = "%1POWR ?\r"
			table.remove(pjlink.LINES.INPT_SET.params)
			table.remove(pjlink.LINES.INPT_SET.lines)
			assert(ok, err)
		end)

		it("lists in LINES exactly the lines it builds, with each one's command and class", function()
			local by_name = {}
			for _, row in ipairs(F.lines) do
				by_name[row.name] = by_name[row.name] or { lines = {}, params = {} }
				table.insert(by_name[row.name].lines, row.bytes)
				if row.param then table.insert(by_name[row.name].params, row.param) end
			end
			local count = 0
			for name, entry in pairs(pjlink.LINES) do
				count = count + 1
				local want = assert(by_name[name], "LINES has " .. name .. ", which §5.2 has not")
				table.sort(want.lines)
				table.sort(want.params)
				assert.same(want.lines, entry.lines, name)
				if #want.params == 0 then assert.is_nil(entry.params, name) else assert.same(want.params, entry.params) end
				assert.equal(entry.lines[1]:sub(3, 6), entry.cmd)
				assert.equal(entry.lines[1]:sub(2, 2), entry.class)
			end
			local names = 0
			for _ in pairs(by_name) do names = names + 1 end
			assert.equal(names, count)
			assert.equal(15, count)
		end)

		it("builds the audio mute under its own name and keeps the two AVMT families apart (V52)", function()
			assert.equal("%1AVMT 21\r", pjlink.line("AVMT_MUTE", "21"))
			assert.equal("%1AVMT 20\r", pjlink.line("AVMT_MUTE", 20))
			assert.same({ "20", "21" }, pjlink.LINES.AVMT_MUTE.params)
			assert.same({ "10", "11" }, pjlink.LINES.AVMT_SET.params)
			assert.same({ "%1AVMT 20\r", "%1AVMT 21\r" }, pjlink.LINES.AVMT_MUTE.lines)
			assert.same({ "AVMT", "1" }, { pjlink.LINES.AVMT_MUTE.cmd, pjlink.LINES.AVMT_MUTE.class })
			assert.equal("AVMT_MUTE", pjlink.allowed("%1AVMT 21\r"))
			assert.equal("AVMT_MUTE", pjlink.allowed("%1AVMT 20\r"))
			assert.equal("AVMT_SET", pjlink.allowed("%1AVMT 11\r"))
			assert.equal("AVMT", pjlink.command("AVMT_MUTE"))
			assert.equal("AVMT", pjlink.command("%1AVMT 21\r"))
			-- no caller of one family reaches the other, and the combined codes never exist
			for _, code in ipairs({ "11", "10" }) do assert.is_nil(pjlink.line("AVMT_MUTE", code), code) end
			for _, code in ipairs({ "21", "20" }) do assert.is_nil(pjlink.line("AVMT_SET", code), code) end
			for _, name in ipairs({ "AVMT_SET", "AVMT_MUTE", "AVMT_Q" }) do
				for _, code in ipairs({ "31", "30", 31, 30 }) do assert.is_nil(pjlink.line(name, code), name .. code) end
			end
			-- no volume line is built, and the AVMT lines are the five V23 allows
			local avmt = {}
			for name, entry in pairs(pjlink.LINES) do
				assert.not_equal("SVOL", entry.cmd, name)
				assert.not_equal("MVOL", entry.cmd, name)
				if entry.cmd == "AVMT" then
					for _, bytes in ipairs(entry.lines) do avmt[bytes] = true end
				end
			end
			assert.same({ ["%1AVMT 10\r"] = true, ["%1AVMT 11\r"] = true, ["%1AVMT 20\r"] = true,
				["%1AVMT 21\r"] = true, ["%1AVMT ?\r"] = true }, avmt)
		end)
	end)

	describe("check()", function()
		it("passes every line of §5.2", function()
			for _, row in ipairs(F.lines) do assert.is_true(pjlink.check(row.bytes), show(row.bytes)) end
		end)

		it("refuses every V23 form written as bytes, and agrees with the spec's own rule", function()
			for _, row in ipairs(F.unsafe_bytes) do
				local ok, why = pjlink.check(row.bytes)
				assert.is_nil(ok, show(row.bytes) .. " (" .. row.why .. ")")
				assert.is_string(why)
				assert.is_nil(pjlink.allowed(row.bytes))
				if row.v23 then assert.is_false((v23_ok(row.bytes)), show(row.bytes)) end
			end
			assert.is_nil(pjlink.check(nil))
		end)
	end)

	describe("allowed() and command()", function()
		it("name the line for its exact bytes, and give its command", function()
			for _, row in ipairs(F.lines) do
				assert.equal(row.name, pjlink.allowed(row.bytes))
				assert.equal(row.bytes:sub(3, 6), pjlink.command(row.bytes))
				assert.equal(row.bytes:sub(3, 6), pjlink.command(row.name))
			end
			assert.is_nil(pjlink.allowed("%1INPT ?"))
			assert.is_nil(pjlink.allowed("x%1INPT ?\r"))
			assert.is_nil(pjlink.allowed({}))
			assert.is_nil(pjlink.command("INPT"))
			assert.is_nil(pjlink.command("%1POWR 1\r"))
			assert.is_nil(pjlink.command(nil))
		end)
	end)

	describe("greeting()", function()
		it("reads every greeting form", function()
			for _, row in ipairs(F.greetings) do
				assert.same(row.expect, pjlink.greeting(row.raw), show(row.raw) .. " (" .. row.src .. ")")
			end
		end)

		it("refuses anything else", function()
			for _, row in ipairs(F.bad_greetings) do
				local got, why = pjlink.greeting(row.raw)
				assert.is_nil(got, show(row.raw))
				assert.equal(row.why, why, show(row.raw))
			end
		end)
	end)

	describe("auth_prefix()", function()
		local digests = {}
		for _, row in ipairs(F.auth) do digests[row.seed .. row.password] = row.digest end
		local calls
		local function md5(text)
			calls[#calls + 1] = text
			return digests[text]
		end

		before_each(function() calls = {} end)

		it("is the MD5 of the seed with the password appended, nothing between", function()
			for _, row in ipairs(F.auth) do
				calls = {}
				assert.equal(row.digest, pjlink.auth_prefix(row.seed, row.password, md5))
				assert.same({ row.seed .. row.password }, calls)
			end
		end)

		it("gives lower case whatever case the digest came in", function()
			local row = F.auth[1]
			assert.equal(row.digest, pjlink.auth_prefix(row.seed, row.password, function() return row.digest:upper() end))
		end)

		it("goes in front of a line, which keeps its one % first", function()
			local row = F.auth[1]
			local out = pjlink.auth_prefix(row.seed, row.password, md5) .. pjlink.line("POWR_Q")
			assert.equal(row.digest .. "%1POWR ?\r", out)
			assert.equal(33, out:find("%", 1, true))
			assert.is_true(pjlink.check(out:sub(33)))
		end)

		it("refuses a bad seed, no password, no md5 and a bad digest, and never says either secret", function()
			local row = F.auth[1]
			local cases = {
				{ { "498e4a6", row.password, md5 }, "bad seed" },
				{ { "498e4a6g", row.password, md5 }, "bad seed" },
				{ { nil, row.password, md5 }, "bad seed" },
				{ { row.seed, "", md5 }, "no password" },
				{ { row.seed, nil, md5 }, "no password" },
				{ { row.seed, row.password, nil }, "no md5" },
				{ { row.seed, row.password, function() return row.digest:sub(2) end }, "bad digest" },
				{ { row.seed, row.password, function() return row.digest:sub(2) .. "g" end }, "bad digest" },
				{ { row.seed, row.password, function() return nil end }, "bad digest" },
				{ { row.seed, row.password, function() error(row.password) end }, "bad digest" },
			}
			for _, case in ipairs(cases) do
				local got, why = pjlink.auth_prefix(case[1][1], case[1][2], case[1][3])
				assert.is_nil(got)
				assert.equal(case[2], why)
				assert.is_nil(why:find(row.password, 1, true))
				assert.is_nil(why:find(row.digest, 1, true))
			end
		end)
	end)

	describe("reply()", function()
		it("reads every reply form of 08 R2.2 and the line forms of §4.3", function()
			for _, row in ipairs(F.replies) do
				assert.same(row.expect, pjlink.reply(row.raw, row.cmd), show(row.raw) .. " (" .. row.src .. ")")
			end
		end)

		it("takes the class as it comes, whatever the request's was", function()
			assert.equal("2", pjlink.reply("%2INPT=OK\r", "INPT").class)
			assert.equal("1", pjlink.reply("%1AVMT=OK\r", "AVMT").class)
		end)

		it("takes the expected command as four letters, a line's name, its bytes, or none", function()
			local want = { class = "1", cmd = "INPT", value = "31" }
			assert.same(want, pjlink.reply("%1INPT=31\r", "INPT"))
			assert.same(want, pjlink.reply("%1INPT=31\r", "INPT_Q"))
			assert.same(want, pjlink.reply("%1INPT=31\r", "%1INPT ?\r"))
			assert.same(want, pjlink.reply("%1INPT=31\r"))
			assert.same({ class = "2", cmd = "RCNC", value = "OK" }, pjlink.reply("%2RCNC=OK\r\r", pjlink.line("RCNC", 4)))
			assert.same({ class = "1", cmd = "POWR", value = "OK" }, pjlink.reply("%1POWR=OK\r", "POWR_OFF_FULL"))
		end)

		it("refuses another command's reply and anything that is not a reply", function()
			for _, row in ipairs(F.bad_replies) do
				local got, why = pjlink.reply(row.raw, row.cmd)
				assert.is_nil(got, show(row.raw) .. " for " .. show(row.cmd))
				assert.equal(row.why, why, show(row.raw) .. " for " .. show(row.cmd))
			end
		end)

		it("has nothing to read for a command that never answers, and cannot build one", function()
			for _, cmd in ipairs(F.silent) do
				for name, entry in pairs(pjlink.LINES) do assert.not_equal(cmd, entry.cmd, name) end
			end
		end)
	end)

	describe("datagram()", function()
		it("reads every datagram form of 08 R2.4, each item of a datagram", function()
			for _, row in ipairs(F.datagrams) do
				local got, why = pjlink.datagram(row.raw)
				assert.same(row.expect, got, show(row.raw) .. " (" .. row.src .. ")")
				assert.is_nil(why)
			end
		end)

		it("gives an empty list for anything else, the driver's own search included", function()
			for _, row in ipairs(F.empty_datagrams) do
				local got, why = pjlink.datagram(row.raw)
				assert.same({}, got, show(row.raw) .. " (" .. row.src .. ")")
				assert.equal("no item", why)
			end
			local got, why = pjlink.datagram(nil)
			assert.same({}, got)
			assert.equal("not text", why)
		end)
	end)

	describe("mac()", function()
		it("normalises a MAC to lower case with colons, and refuses what is not a unit's own", function()
			for _, row in ipairs(F.macs) do
				assert.equal(row.expect, pjlink.mac(row.text), show(row.text))
			end
			assert.is_nil(pjlink.mac(nil))
			assert.is_nil(pjlink.mac(5))
		end)
	end)

	describe("input()", function()
		it("maps an INPT ? value to §3.4's code, other or android", function()
			for _, row in ipairs(F.inputs) do
				assert.equal(row.expect, pjlink.input(row.value), show(row.value))
			end
		end)

		it("takes the reply itself", function()
			assert.equal("33", pjlink.input(pjlink.reply("%1INPT=33\r", "INPT")))
			assert.equal("android", pjlink.input(pjlink.reply("%1INPT=ERR3\r", "INPT")))
			assert.equal("other", pjlink.input(pjlink.reply("%2INPT=0\r", "INPT")))
			assert.is_nil(pjlink.input(pjlink.reply("%1INPT=OK\r", "INPT")))
			assert.is_nil(pjlink.input(pjlink.reply("%1AVMT=31\r", "AVMT")))
		end)
	end)

	describe("purity", function()
		it("loads and runs with no C4, sets no global, and answers the same every time", function()
			local before = {}
			for k in pairs(_G) do before[k] = true end
			local saved_c4 = rawget(_G, "C4")
			_G.C4 = setmetatable({}, { __index = function(_, k) error("C4." .. tostring(k) .. " used") end })
			package.loaded["projector.pjlink"] = nil
			local ok, err = pcall(function()
				local fresh = require("projector.pjlink")
				for _ = 1, 2 do
					for _, row in ipairs(F.lines) do assert.equal(row.bytes, fresh.line(row.name, row.param)) end
					for _, row in ipairs(F.refused) do assert.is_nil(fresh.line(row.name, row.param)) end
					for _, row in ipairs(F.greetings) do assert.same(row.expect, fresh.greeting(row.raw)) end
					for _, row in ipairs(F.replies) do assert.same(row.expect, fresh.reply(row.raw, row.cmd)) end
					for _, row in ipairs(F.datagrams) do assert.same(row.expect, (fresh.datagram(row.raw))) end
					for _, row in ipairs(F.macs) do assert.equal(row.expect, fresh.mac(row.text)) end
					for _, row in ipairs(F.inputs) do assert.equal(row.expect, fresh.input(row.value)) end
					assert.equal(F.auth[1].digest, fresh.auth_prefix(F.auth[1].seed, F.auth[1].password,
						function() return F.auth[1].digest end))
					assert.is_true(fresh.check("%1INPT ?\r"))
					assert.equal("INPT_Q", fresh.allowed("%1INPT ?\r"))
					assert.equal("INPT", fresh.command("INPT_Q"))
				end
			end)
			_G.C4 = saved_c4
			package.loaded["projector.pjlink"] = pjlink
			assert(ok, err)
			for k in pairs(_G) do assert.truthy(before[k], "new global " .. tostring(k)) end
		end)
	end)
end)
