-- Beta 4, the 2.0 contract's §12 H5 (#61, the owner's D2 of 2026-12-05): three labels renamed to fit Composer's
-- 122-px label column (at most 18 characters), MAC Address Override -> MAC Override, Find And Follow Address ->
-- Follow Address, Input Switch Delay (s) -> Input Delay (s). The old properties stay in driver.xml, hidden with
-- C4:SetPropertyAttribs at every late init and again 400 ms and 1.5 s later; a value typed into an old one is carried
-- into the new one once, at a start where the new one is at its default; the old one is kept in step with the new one;
-- awol.renamed records what was done. Every case of H5's table a fake can run, through the driver and the fake runtime
-- (tests/helpers/fake_c4.lua); placeholders only.

local fake = require("helpers.fake_c4")
local log = require("common.log")
local config = require("projector.config")
local store = require("projector.store")

local DRIVER = "awol_ltv3500"
local MAC = "00:00:5e:00:53:01"
local MAC2 = "00:00:5e:00:53:02"

local PAIRS = {
	{ key = "mac", old = "MAC Address Override", new = "MAC Override", value = MAC, default = "" },
	{ key = "follow", old = "Find And Follow Address", new = "Follow Address", value = "Off", default = "On" },
	{ key = "input_delay", old = "Input Switch Delay (s)", new = "Input Delay (s)", value = "10", default = "0" },
}

local function read(path)
	local file = assert(io.open(path))
	local text = file:read("*a")
	file:close()
	return text
end

local function field(body, tag)
	return body and body:match("<" .. tag .. ">(.-)</" .. tag .. ">")
end

-- The log, every level (info shows only with Debug Mode On; the late init that follows may set it back Off, so the
-- level is forced on again by the spec's own calls where it matters).
local function capture()
	local lines = {}
	log.sink = function(line) lines[#lines + 1] = line end
	log.set_debug(true)
	return lines
end

local function has(lines, text)
	for _, line in ipairs(lines) do
		if line:find(text, 1, true) then return line end
	end
	return nil
end

local function count(lines, text)
	local n = 0
	for _, line in ipairs(lines) do
		if line:find(text, 1, true) then n = n + 1 end
	end
	return n
end

-- The driver loaded with `props` (old or new names), started as Director starts a device updated in place (or one
-- just added, `dit`); persisted keys from `persist`. Returns env, c4.
local function started(props, dit, persist)
	local env, c4 = fake.load_driver(DRIVER, props or {})
	for k, v in pairs(persist or {}) do c4.persist[k] = v end
	env.OnDriverInit(dit or "DIT_UPDATING")
	env.OnDriverLateInit(dit or "DIT_UPDATING")
	return env, c4
end

local function old_values()
	local props = {}
	for _, p in ipairs(PAIRS) do props[p.old] = p.value end
	return props
end

local function hides(c4)
	local out = {}
	for _, args in ipairs(c4.calls_to("SetPropertyAttribs")) do out[#out + 1] = { args[1], args[2] } end
	return out
end

local function update_calls(c4, name)
	local out = {}
	for _, args in ipairs(c4.calls_to("UpdateProperty")) do
		if args[1] == name then out[#out + 1] = args[2] end
	end
	return out
end

describe("§12 H5: the renamed properties", function()
	before_each(function() log.sink = function() end end)
	after_each(function()
		log.set_debug(false)
		fake.set_net_transport(nil)
	end)

	describe("driver.xml", function()
		local xml = read("src/" .. DRIVER .. "/driver.xml")
		local bare = xml:gsub("<!%-%-.-%-%->", "")
		local bodies, order = {}, {}
		for body in bare:gmatch("<property>(.-)</property>") do
			local name = field(body, "name")
			bodies[name] = body
			order[#order + 1] = name
		end

		it("every shown label is at most 18 characters; only the three hidden old rows are longer", function()
			local hidden = {}
			for _, p in ipairs(PAIRS) do hidden[p.old] = true end
			for _, name in ipairs(order) do
				if not hidden[name] then
					assert.is_true(#name <= 18, name .. " is " .. #name .. " characters")
				end
			end
		end)

		it("each new row takes the old one's place with its type, items, range, default and tooltip", function()
			local function index(name)
				for i, n in ipairs(order) do
					if n == name then return i end
				end
			end
			assert.equal(13, index("MAC Override"))
			assert.equal(17, index("Follow Address"))
			assert.equal(19, index("Input Delay (s)"))
			for _, p in ipairs(PAIRS) do
				local new, old = bodies[p.new], bodies[p.old]
				assert.truthy(new and old, p.new .. " and " .. p.old .. " are declared")
				for _, tag in ipairs({ "type", "items", "minimum", "maximum", "default", "readonly" }) do
					assert.equal(field(old, tag), field(new, tag), p.new .. " " .. tag)
				end
				assert.truthy(field(new, "tooltip") and not field(new, "tooltip"):find("Replaced by", 1, true), p.new)
			end
		end)

		it("the old rows come after Power-On Timing and before the development-only block", function()
			local timing
			for i, n in ipairs(order) do
				if n == "Power-On Timing" then timing = i end
			end
			assert.same({ "MAC Address Override", "Find And Follow Address", "Input Switch Delay (s)" },
				{ order[timing + 1], order[timing + 2], order[timing + 3] })
			local dev = xml:find("DEV-ONLY BEGIN", 1, true)
			assert.truthy(xml:find("<name>Input Switch Delay (s)</name>", 1, true) < dev)
		end)
	end)

	describe("hidden", function()
		it("hides the three old rows at late init and again 400 ms and 1.5 s later, every late init", function()
			local env, c4 = started({ ["Follow Address"] = "Off" })
			local want = {}
			for _, p in ipairs(PAIRS) do want[#want + 1] = { p.old, 1 } end
			assert.same(want, hides(c4), "at late init")
			c4.advance(400)
			assert.equal(6, #hides(c4), "again at 400 ms")
			c4.advance(1100)
			assert.equal(9, #hides(c4), "again at 1.5 s")
			c4.advance(60000)
			assert.equal(9, #hides(c4), "no more")
			for _, p in ipairs(PAIRS) do assert.equal(1, c4.property_attribs[p.old]) end
			env.OnDriverLateInit("DIT_UPDATING")
			c4.advance(2000)
			assert.equal(18, #hides(c4), "at the next late init too")
		end)

		it("a runtime without SetPropertyAttribs logs it at debug and starts as usual", function()
			local env, c4 = fake.load_driver(DRIVER, { ["Follow Address"] = "Off", ["Debug Mode"] = "On" })
			c4.SetPropertyAttribs = nil
			local lines = capture()
			assert.has_no.errors(function()
				env.OnDriverInit("DIT_UPDATING")
				env.OnDriverLateInit("DIT_UPDATING")
				c4.advance(2000)
			end)
			assert.truthy(has(lines, "[DEBUG] AWOL Projector: properties: SetPropertyAttribs unavailable"))
			assert.equal("1", env.Properties["Driver Version"])
		end)

		it("nothing is hidden in OnDriverInit (API 24_properties/_4-SetPropertyAttribs.md)", function()
			local env, c4 = fake.load_driver(DRIVER, {})
			env.OnDriverInit("DIT_UPDATING")
			assert.same({}, hides(c4))
		end)
	end)

	describe("the first start after the update (a beta 1, 2 or 3 device updated in place)", function()
		it("carries each non-default old value into its new row, logs it, records it, keeps the old in step", function()
			local lines = capture()
			local env, c4 = started(old_values())
			for _, p in ipairs(PAIRS) do
				assert.equal(p.value, env.Properties[p.new], p.new)
				assert.equal(p.value, env.Properties[p.old], p.old .. " stays as it was")
				assert.truthy(has(lines, "[INFO] AWOL Projector: properties: carried " .. p.old .. " to " .. p.new
					.. " (" .. p.value .. ")"), p.new)
				assert.same({ p.value }, update_calls(c4, p.new), "one write of " .. p.new)
				assert.same({}, update_calls(c4, p.old), "already in step: " .. p.old .. " is not rewritten")
			end
			local rec = c4.persist["awol.renamed"]
			assert.truthy(rec, "awol.renamed written")
			for _, p in ipairs(PAIRS) do
				assert.equal(p.value, rec[p.key].copied, p.key)
				assert.equal(os.time(), rec[p.key].at, p.key)
				assert.equal("1", rec[p.key].build, p.key)
				assert.is_nil(rec[p.key].stale, p.key)
			end
			assert.is_nil(has(lines, "[WARN]"), has(lines, "[WARN]"))
		end)

		it("applies the carried values: Follow Off never lets the first start search, the MAC reaches its row", function()
			local env, c4 = started(old_values(), "DIT_UPDATING")
			c4.advance(config.DISCOVER_LADDER_MS[1] + 30000)
			assert.same({}, c4.calls_to("SendBroadcast"), "no search with the old switch Off")
			assert.truthy(env.Properties["Status"]:find("^No address"), env.Properties["Status"])
			assert.truthy(env.Properties["MAC Address"]:find(MAC, 1, true), env.Properties["MAC Address"])
		end)

		it("the accessor reads the old value before the copy, and a new row not at its default wins", function()
			local props = old_values()
			props["MAC Override"] = MAC2
			props["Input Delay (s)"] = "5"
			local lines = capture()
			local env, c4 = started(props)
			assert.equal(MAC2, env.Properties["MAC Override"], "the new row wins")
			assert.equal(MAC2, env.Properties["MAC Address Override"], "the old one is kept in step with it")
			assert.equal("5", env.Properties["Input Delay (s)"])
			assert.equal("5", env.Properties["Input Switch Delay (s)"])
			assert.equal("Off", env.Properties["Follow Address"], "the follow switch was still at its default: carried")
			assert.is_nil(has(lines, "carried MAC Address Override"))
			assert.is_nil(has(lines, "carried Input Switch Delay"))
			local rec = c4.persist["awol.renamed"]
			assert.is_nil(rec.mac.copied)
			assert.is_nil(rec.input_delay.copied)
			assert.equal("Off", rec.follow.copied)
		end)

		it("an empty or blank value, On, and 0 are defaults: nothing copied, the record written without copied", function()
			local lines = capture()
			local env, c4 = started({ ["MAC Address Override"] = "   ", ["Find And Follow Address"] = "On",
				["Input Switch Delay (s)"] = "0" })
			assert.is_nil(has(lines, "carried"))
			assert.equal("", env.Properties["MAC Override"])
			assert.equal("On", env.Properties["Follow Address"])
			assert.equal("0", env.Properties["Input Delay (s)"])
			local rec = c4.persist["awol.renamed"]
			for _, p in ipairs(PAIRS) do
				assert.truthy(rec[p.key], p.key)
				assert.is_nil(rec[p.key].copied, p.key)
			end
			assert.equal("", env.Properties["MAC Address Override"], "kept in step with the new row: emptied")
		end)

		it("a new device added with beta 4: nothing copied, the record written", function()
			local env, c4 = started({}, "DIT_ADDING")
			local rec = c4.persist["awol.renamed"]
			for _, p in ipairs(PAIRS) do
				assert.truthy(rec[p.key] and rec[p.key].at, p.key)
				assert.is_nil(rec[p.key].copied, p.key)
				assert.equal(p.default, env.Properties[p.new], p.new)
			end
		end)
	end)

	describe("later starts", function()
		it("already copied: nothing to copy at any later start, and the record is not rewritten", function()
			local env, c4 = started(old_values())
			local rec = c4.persist["awol.renamed"]
			local writes = #c4.calls_to("PersistSetValue")
			local lines = capture()
			env.OnDriverLateInit("DIT_STARTUP")
			env.OnDriverLateInit("DIT_UPDATING")
			assert.is_nil(has(lines, "carried"))
			assert.same(rec, c4.persist["awol.renamed"])
			local renamed_writes = 0
			for i = writes + 1, #c4.calls_to("PersistSetValue") do
				if c4.calls_to("PersistSetValue")[i][1] == "awol.renamed" then renamed_writes = renamed_writes + 1 end
			end
			assert.equal(0, renamed_writes)
		end)

		it("a new row the dealer later sets back to its default stays at it: the old one follows it", function()
			local env = started(old_values())
			for _, p in ipairs(PAIRS) do
				env.Properties[p.new] = p.default
				env.OnPropertyChanged(p.new)
				assert.equal(p.default, env.Properties[p.old], p.old .. " kept in step")
			end
			local lines = capture()
			env.OnDriverLateInit("DIT_STARTUP")
			assert.is_nil(has(lines, "carried"))
			for _, p in ipairs(PAIRS) do assert.equal(p.default, env.Properties[p.new], p.new) end
		end)

		it("a change of a new row is written into its hidden old row and read back", function()
			local env, c4 = started({ ["Follow Address"] = "Off" })
			env.Properties["MAC Override"] = MAC2
			env.OnPropertyChanged("MAC Override")
			assert.equal(MAC2, env.Properties["MAC Address Override"])
			env.Properties["Input Delay (s)"] = "7"
			env.OnPropertyChanged("Input Delay (s)")
			assert.equal("7", env.Properties["Input Switch Delay (s)"])
			env.Properties["Follow Address"] = "On"
			env.OnPropertyChanged("Follow Address")
			assert.equal("On", env.Properties["Find And Follow Address"])
			assert.is_nil(c4.persist["awol.renamed"].mac.stale)
		end)

		it("reinstall in place with the new labels: Director keeps both values and the record, nothing copied", function()
			local env, c4 = started(old_values())
			local rec = c4.persist["awol.renamed"]
			local props = {}
			for k, v in pairs(env.Properties) do props[k] = v end
			local lines = capture()
			local again = started(props, "DIT_UPDATING", { ["awol.renamed"] = rec })
			assert.is_nil(has(lines, "carried"))
			for _, p in ipairs(PAIRS) do assert.equal(p.value, again.Properties[p.new]) end
			assert.is_nil(has(lines, "properties: kept "), "both rows agree: nothing to say")
		end)
	end)

	describe("downgrade and back", function()
		it("back to beta 4 after a downgrade: what was set last in beta 3 is carried again and recorded", function()
			local env, c4 = started(old_values())
			-- beta 3 runs: it knows only the old rows, shows what beta 4 kept in step, and the dealer changes them;
			-- beta 4's rows left with its driver.xml, so they come back at their defaults
			for _, p in ipairs(PAIRS) do env.Properties[p.new] = p.default end
			env.Properties["MAC Address Override"] = MAC2
			env.Properties["Find And Follow Address"] = "On"
			env.Properties["Input Switch Delay (s)"] = "20"
			local lines = capture()
			env.OnDriverLateInit("DIT_UPDATING")
			assert.equal(MAC2, env.Properties["MAC Override"])
			assert.equal("On", env.Properties["Follow Address"], "On is the default: nothing to carry")
			assert.equal("20", env.Properties["Input Delay (s)"])
			assert.truthy(has(lines, "carried MAC Address Override to MAC Override (" .. MAC2 .. ")"))
			assert.truthy(has(lines, "carried Input Switch Delay (s) to Input Delay (s) (20)"))
			local rec = c4.persist["awol.renamed"]
			assert.equal(MAC2, rec.mac.copied)
			assert.equal("20", rec.input_delay.copied)
			assert.equal("Off", rec.follow.copied, "the follow entry is not rewritten: nothing was copied for it")
		end)

		it("a downgrade's beta 3 leaves awol.renamed as it is: the store keeps a key it does not know", function()
			-- beta 3's store had no awol.renamed; this one keeps an unknown field of a known key, as beta 3 keeps a key
			local s = store.new({ get = function() return nil end, set = function() end, delete = function() end,
				log = log })
			s:load()
			assert.is_true(s:put("awol.renamed", { mac = { at = 1, build = "60", copied = MAC } }))
			assert.same({ mac = { at = 1, build = "60", copied = MAC } }, s:get("awol.renamed"))
		end)
	end)

	describe("an old row reported changed", function()
		it("is ignored at once, logged at info; the new row keeps working", function()
			local env, c4 = started({ ["Follow Address"] = "Off" }, "DIT_ADDING")
			local lines = capture()
			env.Properties["Find And Follow Address"] = "On"
			env.OnPropertyChanged("Find And Follow Address")
			assert.truthy(has(lines, "[INFO] AWOL Projector: properties: Find And Follow Address is replaced by Follow"
				.. " Address; ignored"))
			c4.advance(config.DISCOVER_LADDER_MS[1] + 30000)
			assert.same({}, c4.calls_to("SendBroadcast"), "the old row moved nothing")
			assert.equal("Off", env.Properties["Follow Address"])
		end)

		it("is not read as a setting until the next start, even where the new row is at its default", function()
			local env = started({ ["Follow Address"] = "Off" }, "DIT_ADDING")
			local before = env.Properties["MAC Address"]
			env.Properties["MAC Address Override"] = MAC2
			env.OnPropertyChanged("MAC Address Override")
			env.OnPropertyChanged("MAC Override")   -- the MAC row read again, through the accessor
			assert.equal(before, env.Properties["MAC Address"])
			assert.is_nil(env.Properties["MAC Address"]:find("53:02", 1, true))
			assert.equal("", env.Properties["MAC Address Override"], "and the old row is put back in step")
		end)

		it("at the next start the new row wins unless it is at its default, then the old value is carried", function()
			local env = started({ ["Follow Address"] = "Off", ["MAC Override"] = MAC }, "DIT_ADDING")
			env.Properties["MAC Address Override"] = MAC2
			env.Properties["Find And Follow Address"] = "On"
			env.Properties["Input Switch Delay (s)"] = "9"
			env.OnPropertyChanged("Input Switch Delay (s)")
			local lines = capture()
			env.OnDriverLateInit("DIT_STARTUP")
			assert.equal(MAC, env.Properties["MAC Override"], "not at its default: the new row wins")
			assert.equal(MAC, env.Properties["MAC Address Override"], "and the old one is put back in step")
			assert.equal("Off", env.Properties["Follow Address"])
			assert.equal("Off", env.Properties["Find And Follow Address"])
			assert.equal("9", env.Properties["Input Delay (s)"], "at its default: the old value is carried")
			assert.truthy(has(lines, "carried Input Switch Delay (s) to Input Delay (s) (9)"))
			assert.truthy(has(lines, "[INFO] AWOL Projector: properties: kept MAC Override (" .. MAC .. "); its hidden "
				.. "old row read " .. MAC2), "the old value written over is said once")
			assert.truthy(has(lines, "kept Follow Address (Off); its hidden old row read On"))
			assert.is_nil(has(lines, "kept Input Delay (s)"), "carried, not kept")
		end)

		it("the driver's own keep-in-step write, reported back, is logged at debug only", function()
			local env = fake.load_driver(DRIVER, { ["Follow Address"] = "Off", ["Debug Mode"] = "On" })
			env.OnDriverInit("DIT_UPDATING")
			env.OnDriverLateInit("DIT_UPDATING")
			env.Properties["MAC Override"] = MAC
			env.OnPropertyChanged("MAC Override")
			local lines = capture()
			env.OnPropertyChanged("MAC Address Override")   -- Director reports the driver's own write
			assert.truthy(has(lines, "[DEBUG] AWOL Projector: properties: MAC Address Override kept in step"))
			assert.is_nil(has(lines, "ignored"))
		end)

		it("the replay of the properties at late init does not take the old rows for a change", function()
			local lines = capture()
			log.set_debug(true)
			started(old_values())
			assert.equal(0, count(lines, "is replaced by"))
		end)
	end)

	describe("an old row that cannot be kept in step", function()
		-- Director keeps the old rows' values but refuses the driver's writes to them (a stand-in for whatever could
		-- make a read-back differ).
		local function stuck(c4)
			local real = c4.UpdateProperty
			c4.UpdateProperty = function(me, name, value)
				for _, p in ipairs(PAIRS) do
					if name == p.old then return end
				end
				return real(me, name, value)
			end
		end

		it("warns, records the value a downgrade would show as stale, and never carries it later", function()
			local env, c4 = fake.load_driver(DRIVER, { ["Find And Follow Address"] = "Off" })
			stuck(c4)
			local lines = capture()
			env.OnDriverInit("DIT_UPDATING")
			env.OnDriverLateInit("DIT_UPDATING")
			assert.equal("Off", env.Properties["Follow Address"], "carried")
			-- the dealer switches the new row back On; the old row cannot follow
			env.Properties["Follow Address"] = "On"
			env.OnPropertyChanged("Follow Address")
			assert.truthy(has(lines, "[WARN] AWOL Projector: properties: could not keep Find And Follow Address in step"
				.. " with Follow Address; a downgrade to beta 3 would show Off"))
			assert.equal("Off", c4.persist["awol.renamed"].follow.stale)
			lines = capture()
			env.OnDriverLateInit("DIT_STARTUP")
			assert.equal("On", env.Properties["Follow Address"], "a stale value is never taken for a dealer's choice")
			assert.is_nil(has(lines, "carried"))
		end)

		it("clears the stale value once the old row is in step again", function()
			local env, c4 = fake.load_driver(DRIVER, { ["Find And Follow Address"] = "Off" })
			local real = c4.UpdateProperty
			stuck(c4)
			env.OnDriverInit("DIT_UPDATING")
			env.OnDriverLateInit("DIT_UPDATING")
			env.Properties["Follow Address"] = "On"
			env.OnPropertyChanged("Follow Address")
			assert.equal("Off", c4.persist["awol.renamed"].follow.stale)
			c4.UpdateProperty = real
			env.OnPropertyChanged("Follow Address")
			assert.equal("On", env.Properties["Find And Follow Address"])
			assert.is_nil(c4.persist["awol.renamed"].follow.stale)
		end)
	end)

	describe("the proxy guard (L3)", function()
		it("writes nothing: no copy, no record, no keep-in-step; the accessor still reads the old value", function()
			local env, c4 = fake.load_driver(DRIVER, old_values())
			c4.config_info.proxies = '<proxy proxybindingid="5001" primary="True" name="AWOL LTV-3500 Pro">tv</proxy>'
			env.OnDriverInit("DIT_UPDATING")
			env.OnDriverLateInit("DIT_UPDATING")
			for _, p in ipairs(PAIRS) do
				assert.same({}, update_calls(c4, p.new), p.new)
				assert.same({}, update_calls(c4, p.old), p.old)
			end
			assert.is_nil(c4.persist["awol.renamed"])
		end)
	end)

	describe("awol.renamed in the store", function()
		local function fresh(stored)
			local s = store.new({ get = function(key) return stored[key] end, set = function() end,
				delete = function() end, log = log })
			s:load()
			return s
		end

		it("is a key of the store, one entry per pair, each needing its time", function()
			local found = false
			for _, key in ipairs(store.KEYS) do found = found or key == "awol.renamed" end
			assert.is_true(found)
			local s = fresh({})
			assert.is_true(s:put("awol.renamed", { mac = { at = 5, build = "60" }, follow = { at = 5, copied = "Off" },
				input_delay = { at = 5, stale = "10" } }))
			assert.is_nil(s:put("awol.renamed", { mac = { build = "60" } }), "an entry without its time is refused")
			assert.is_nil(s:put("awol.renamed", { mac = { at = 5, copied = string.rep("x", 256) } }), "too long")
		end)

		it("drops a malformed entry on a read and keeps the rest", function()
			local s = fresh({ ["awol.renamed"] = { mac = { copied = MAC }, follow = { at = 3, copied = "Off" } } })
			assert.same({ follow = { at = 3, copied = "Off" } }, s:get("awol.renamed"))
		end)
	end)
end)
