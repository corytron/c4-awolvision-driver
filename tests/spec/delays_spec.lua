-- projector/delays.lua: the two delay properties as milliseconds (docs/v1-design.md §4.20, decision V33;
-- docs/power-timing-design.md §5.1, §10.3, §10.7, case PE1). Pure: no fake runtime. Every row of the table
-- the contract names is pinned (empty, 'abc', negative, '7.9', '7,9', nil, over range, exactly the
-- maximum) for both functions, then the neighbours of each boundary.

local delays = require("projector.delays")
local config = require("projector.config")

local NAN, INF = 0 / 0, math.huge

-- The two functions share one reading and differ only in the maximum they clamp at.
local FUNCTIONS = {
	{ name = "report_ms", fn = delays.report_ms, max = "REPORT_DELAY_MAX_S", max_s = 120 },
	{ name = "input_ms", fn = delays.input_ms, max = "INPUT_DELAY_MAX_S", max_s = 60 },
}

describe("projector.delays", function()
	it("the config holds the XML's two maxima (0 to 120 and 0 to 60)", function()
		assert.equal(120, config.REPORT_DELAY_MAX_S)
		assert.equal(60, config.INPUT_DELAY_MAX_S)
	end)

	for _, f in ipairs(FUNCTIONS) do
		describe(f.name, function()
			local fn = f.fn

			it("reads an empty property, a non-number and nil as 0", function()
				assert.equal(0, fn(""))
				assert.equal(0, fn("   "))
				assert.equal(0, fn("abc"))
				assert.equal(0, fn("7 s"))
				assert.equal(0, fn("s7"))
				assert.equal(0, fn("-"))
				assert.equal(0, fn("+"))
				assert.equal(0, fn("."))
				assert.equal(0, fn(","))
				assert.equal(0, fn("nan"))
				assert.equal(0, fn("inf"))
				assert.equal(0, fn(nil))
			end)

			it("reads a value of another type as 0", function()
				assert.equal(0, fn(true))
				assert.equal(0, fn(false))
				assert.equal(0, fn({}))
				assert.equal(0, fn({ 7 }))
				assert.equal(0, fn(function() return 7 end))
			end)

			it("reads a text that tonumber would take but a ranged integer never holds as 0", function()
				assert.equal(0, fn("0x10"))
				assert.equal(0, fn("1e2"))
				assert.equal(0, fn("1E1"))
				assert.equal(0, fn("7e0"))
			end)

			it("reads malformed digits as 0", function()
				assert.equal(0, fn("7.9.1"))
				assert.equal(0, fn("7,9,1"))
				assert.equal(0, fn("7.,9"))
				assert.equal(0, fn("1 000"))
				assert.equal(0, fn("7 9"))
				assert.equal(0, fn("--7"))
				assert.equal(0, fn("+-7"))
				assert.equal(0, fn("7-"))
				assert.equal(0, fn("(7)"))
			end)

			it("reads a negative as 0", function()
				assert.equal(0, fn("-1"))
				assert.equal(0, fn("-7"))
				assert.equal(0, fn("-0.5"))
				assert.equal(0, fn("-7,9"))
				assert.equal(0, fn("-0"))
				assert.equal(0, fn(-1))
				assert.equal(0, fn(-0.5))
				assert.equal(0, fn(-INF))
				assert.equal(0, fn(-1e300))
			end)

			it("reads whole seconds and returns milliseconds", function()
				assert.equal(0, fn("0"))
				assert.equal(1000, fn("1"))
				assert.equal(7000, fn("7"))
				assert.equal(7000, fn(" 7 "))
				assert.equal(7000, fn("\t7\n"))
				assert.equal(7000, fn("+7"))
				assert.equal(7000, fn("007"))
				assert.equal(30000, fn("30"))
				assert.equal(60000, fn("60"))
			end)

			it("floors a decimal written with a point or a comma, never rounds it", function()
				assert.equal(7000, fn("7.9"))
				assert.equal(7000, fn("7,9"))
				assert.equal(7000, fn("7.99999"))
				assert.equal(7000, fn("7,01"))
				assert.equal(7000, fn("7."))
				assert.equal(7000, fn("7,"))
				assert.equal(7000, fn(" 7,9 "))
				assert.equal(0, fn("0.9"))
				assert.equal(0, fn("0,9"))
				assert.equal(0, fn(".9"))
				assert.equal(0, fn(",9"))
				assert.equal(1000, fn("1.0"))
				assert.equal(1000, fn("1,000")) -- the comma is a decimal mark, not a thousands separator
			end)

			it("takes a number as it is, flooring it", function()
				assert.equal(0, fn(0))
				assert.equal(7000, fn(7))
				assert.equal(7000, fn(7.9))
				assert.equal(0, fn(0.999))
				assert.equal(0, fn(NAN))
			end)

			it("clamps above the maximum and keeps exactly the maximum", function()
				local max = f.max_s
				assert.equal((max - 1) * 1000, fn(tostring(max - 1)))
				assert.equal(max * 1000, fn(tostring(max)))
				assert.equal(max * 1000, fn(tostring(max) .. ".0"))
				assert.equal(max * 1000, fn(tostring(max) .. ",9"))
				assert.equal(max * 1000, fn(tostring(max + 1)))
				assert.equal(max * 1000, fn(tostring(max) .. ".9999"))
				assert.equal(max * 1000, fn(tostring(max * 10)))
				assert.equal(max * 1000, fn("99999"))
				assert.equal(max * 1000, fn(max))
				assert.equal(max * 1000, fn(max + 0.5))
				assert.equal(max * 1000, fn(max + 1))
				assert.equal(max * 1000, fn(1e9))
				assert.equal(max * 1000, fn(INF))
			end)

			it("clamps a very long run of digits instead of reading it as no number", function()
				assert.equal(f.max_s * 1000, fn("99999999999999999999999999999999"))
				assert.equal(f.max_s * 1000, fn(string.rep("9", 400)))
				assert.equal(f.max_s * 1000, fn("1" .. string.rep("0", 400) .. ".5"))
			end)

			it("reads a long run of zeros as 0", function()
				assert.equal(0, fn(string.rep("0", 400)))
				assert.equal(7000, fn(string.rep("0", 400) .. "7"))
			end)

			it("is monotonic over every whole second from -2 to the maximum + 2", function()
				local last = 0
				for s = -2, f.max_s + 2 do
					local ms = fn(tostring(s))
					assert.is_true(ms >= last)
					assert.equal(0, ms % 1000)
					last = ms
				end
				assert.equal(f.max_s * 1000, last)
			end)

			it("reads the maximum from the cfg it is given", function()
				local cfg = { [f.max] = 10 }
				assert.equal(10000, fn("10", cfg))
				assert.equal(10000, fn("11", cfg))
				assert.equal(10000, fn("99999", cfg))
				assert.equal(9000, fn("9", cfg))
				assert.equal(0, fn("-1", cfg))
				cfg[f.max] = 0
				assert.equal(0, fn("5", cfg))
				cfg[f.max] = 2.9 -- a fractional maximum floors too
				assert.equal(2000, fn("5", cfg))
			end)

			it("falls back to the real config for a cfg that is nil, empty or has a bad field", function()
				assert.equal(f.max_s * 1000, fn("99999", nil))
				assert.equal(f.max_s * 1000, fn("99999", {}))
				assert.equal(f.max_s * 1000, fn("99999", { [f.max] = "ten" }))
				assert.equal(f.max_s * 1000, fn("99999", { [f.max] = NAN }))
				assert.equal(f.max_s * 1000, fn("99999", "not a table"))
				assert.equal(f.max_s * 1000, fn("99999", config))
			end)

			it("falls back to the real config for a maximum that is infinite, so the result stays within 0..max", function()
				for _, bad in ipairs({ INF, -INF }) do
					local cfg = { [f.max] = bad }
					assert.equal(f.max_s * 1000, fn("99999", cfg))
					assert.equal(f.max_s * 1000, fn(INF, cfg))
					assert.equal(f.max_s * 1000, fn(string.rep("9", 400), cfg))
					assert.equal(7000, fn("7", cfg))
					assert.equal(0, fn("-1", cfg))
				end
			end)

			it("changes nothing in the cfg it reads", function()
				local cfg = { [f.max] = 10, OTHER = { 1, 2 } }
				fn("99", cfg)
				assert.same({ [f.max] = 10, OTHER = { 1, 2 } }, cfg)
			end)

			it("always returns a whole number of milliseconds that is a multiple of 1000", function()
				local raws = { "", "abc", "7.9", "7,9", "-3", "999", nil, 7.5, NAN, INF, -INF, "1,5", "0" }
				for i = 1, 13 do
					local ms = fn(raws[i])
					assert.equal("number", type(ms))
					assert.equal(math.floor(ms), ms)
					assert.equal(0, ms % 1000)
					assert.is_true(ms >= 0 and ms <= f.max_s * 1000)
				end
			end)
		end)
	end

	it("each function clamps at its own maximum", function()
		assert.equal(120000, delays.report_ms("500"))
		assert.equal(60000, delays.input_ms("500"))
		assert.equal(90000, delays.report_ms("90"))
		assert.equal(60000, delays.input_ms("90"))
		assert.equal(60000, delays.report_ms("60"))
		assert.equal(60000, delays.input_ms("60"))
		assert.equal(61000, delays.report_ms("61"))
	end)

	it("reads the two properties independently (one call never changes the other)", function()
		assert.equal(15000, delays.report_ms("15"))
		assert.equal(0, delays.input_ms(""))
		assert.equal(15000, delays.report_ms("15"))
		assert.equal(0, delays.input_ms("abc"))
		assert.equal(20000, delays.input_ms("20"))
		assert.equal(15000, delays.report_ms("15"))
	end)

	it("keeps the two maxima apart in one cfg", function()
		local cfg = { REPORT_DELAY_MAX_S = 5, INPUT_DELAY_MAX_S = 3 }
		assert.equal(5000, delays.report_ms("9", cfg))
		assert.equal(3000, delays.input_ms("9", cfg))
		assert.equal(4000, delays.report_ms("4", cfg))
		assert.equal(3000, delays.input_ms("4", cfg))
	end)

	it("reads a fresh device's empty property table as the defaults of 0 (case PE1)", function()
		local props = {}
		assert.equal(0, delays.report_ms(props["Power On Delay (s)"]))
		assert.equal(0, delays.input_ms(props["Input Switch Delay (s)"]))
		props["Power On Delay (s)"], props["Input Switch Delay (s)"] = "", ""
		assert.equal(0, delays.report_ms(props["Power On Delay (s)"]))
		assert.equal(0, delays.input_ms(props["Input Switch Delay (s)"]))
	end)
end)
