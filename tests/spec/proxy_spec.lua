-- projector/proxy.lua: every proxy command of docs/v1-design.md section 4.16
-- reaches the module its interface names (power, inputs, keys) or ends
-- refused or logged with a trace; the union of the tv and projector proxies'
-- commands is handled, so nothing depends on which proxy driver.xml
-- declares; the proxy is told ON, OFF and INPUT_CHANGED only from evidence
-- (section 6.5, AC7), never twice in a row, never MUTE_CHANGED or
-- VOLUME_LEVEL_CHANGED; the proxy never drives a room. Spec doubles stand for
-- power, inputs and keys as sections 4.8, 4.10 and 4.11 state them.

local proxy = require("projector.proxy")
local texts = require("projector.texts")

local quiet = { error = function() end, warn = function() end, info = function() end, debug = function() end }

local ROWS = {
	[1000] = { video = 1000, audio = 3000, name = "HDMI 1" }, [1001] = { video = 1001, audio = 3001, name = "HDMI 2" },
	[1002] = { video = 1002, audio = 3002, name = "HDMI 3" }, [1003] = { video = 1003, audio = 3003, name = "AV In" },
}
for _, row in pairs(ROWS) do ROWS[row.audio] = row end

-- calls: every call into the doubles; sent: every notification; records: every outcome.
local calls, sent, records, ready
local function world(opts)
	opts = opts or {}
	calls, sent, records, ready = {}, {}, {}, opts.ready or false
	local power = {}
	function power.ready() return ready end
	function power.request_on(_, o) calls[#calls + 1] = { "power:request_on", o } end
	function power.request_off(_, o) calls[#calls + 1] = { "power:request_off", o } end
	local inputs = {}
	function inputs.want(_, id)
		calls[#calls + 1] = { "inputs:want", id }
		return ROWS[id], ROWS[id] == nil and ("no input " .. tostring(id) .. " on this projector") or nil
	end
	function inputs.apply(_, from, done)
		calls[#calls + 1] = { "inputs:apply", from, type(done) }
	end
	local keys = {}
	for _, m in ipairs({ "press", "hold", "release" }) do
		keys[m] = function(_, key, from) calls[#calls + 1] = { "keys:" .. m, key, from } end
	end
	return proxy.new({
		log = quiet,
		send = function(cmd, params) sent[#sent + 1] = { cmd, params } end,
		power = power, inputs = inputs, keys = keys,
		on_outcome = function(r) records[#records + 1] = r end,
		by_binding = function(id) return ROWS[tonumber(id)] end,
		epoch = function() return os.time({ year = 2026, month = 12, day = 3, hour = 21, min = 9 }) end,
	}), power
end

-- The union of the proxies' commands (PP 28_tv_proxy_commands/ and
-- 18_projector_proxy_commands/, the names of their "Name" sections, the
-- pages' misspellings written right), and the names neither page lists that
-- section 4.16 and AV A10 handle anyway.
local DOCUMENTED = {
	"BACK", "CANCEL", "CLOSED_CAPTION", "DASH", "DISCONNECT_OUTPUT", "EMIT_CODE", "EMIT_MACRO", "GET_DEFAULT_INPUT",
	"HYPHEN", "INFO", "LOUDNESS_OFF", "LOUDNESS_ON", "LOUDNESS_TOGGLE", "MUTE_OFF", "MUTE_ON", "MUTE_TOGGLE",
	"NUMBER_0", "NUMBER_1", "NUMBER_2", "NUMBER_3", "NUMBER_4", "NUMBER_5", "NUMBER_6", "NUMBER_7", "NUMBER_8",
	"NUMBER_9", "OFF", "ON", "PAGE_DOWN", "PAGE_UP", "PIP", "POUND", "PRESET_DOWN", "PRESET_UP", "PULSE_ASPECT_RATIO",
	"PULSE_BALANCE_DOWN", "PULSE_BALANCE_UP", "PULSE_BASS_DOWN", "PULSE_BASS_UP", "PULSE_CHANNEL_DOWN",
	"PULSE_CHANNEL_UP", "PULSE_INPUT", "PULSE_TREBLE_DOWN", "PULSE_TREBLE_UP", "PULSE_VOL_DOWN", "PULSE_VOL_UP", "PVR",
	"RECALL", "SEARCH_DOWN", "SEARCH_UP", "SET_BALANCE", "SET_BALANCE_UP", "SET_BASS_LEVEL", "SET_CHANNEL",
	"SET_DEFAULT_INPUT", "SET_INPUT", "SET_LOUDNESS", "SET_PRESET", "SET_TREBLE_LEVEL", "SET_UP_DOWN_SWAP",
	"SET_VOLUME_LEVEL", "SET_VOL_UP", "STAR", "START_BALANCE_DOWN", "START_BALANCE_UP", "START_BASS_DOWN",
	"START_BASS_UP", "START_CH_DOWN", "START_CH_UP", "START_DOWN", "START_LEFT", "START_PAGE_DOWN", "START_PAGE_UP",
	"START_RIGHT", "START_SCAN_FWD", "START_SCAN_REV", "START_SEARCH_DOWN", "START_SEARCH_UP", "START_TREBLE_DOWN",
	"START_TREBLE_UP", "START_UP", "START_VOL_DOWN", "START_VOL_UP", "STOP_BALANCE_DOWN", "STOP_BALANCE_UP",
	"STOP_BASS_DOWN", "STOP_BASS_UP", "STOP_CH_DOWN", "STOP_CH_UP", "STOP_DOWN", "STOP_LEFT", "STOP_PAGE_DOWN",
	"STOP_PAGE_UP", "STOP_RIGHT", "STOP_SEARCH_DOWN", "STOP_SEARCH_UP", "STOP_TREBLE_DOWN", "STOP_TREBLE_UP", "STOP_UP",
	"TUNE_DOWN", "TUNE_UP", "TV_VIDEO",
}
local UNLISTED = {
	"UP", "DOWN", "LEFT", "RIGHT", "ENTER", "MENU", "SETTINGS", "HOME", "EXIT", "GUIDE", "START_ENTER", "STOP_ENTER",
	"START_MENU", "STOP_MENU", "START_SETTINGS", "STOP_SETTINGS", "START_HOME", "STOP_HOME", "STOP_VOL_UP",
	"STOP_VOL_DOWN", "INPUT_TOGGLE", "PLAY", "PAUSE", "STOP", "PROGRAM_A", "SKIP_FWD",
}

-- Section 4.16, written out on its own, as the spec's oracle.
local KEY = { UP = "up", DOWN = "down", LEFT = "left", RIGHT = "right", ENTER = "ok", BACK = "back", CANCEL = "back",
	EXIT = "back", MENU = "menu", SETTINGS = "settings", HOME = "home" }
local HELD = { UP = "up", DOWN = "down", LEFT = "left", RIGHT = "right", ENTER = "ok", MENU = "menu",
	SETTINGS = "settings", HOME = "home" }
local VOLUME = { PULSE_VOL_UP = true, PULSE_VOL_DOWN = true, START_VOL_UP = true, START_VOL_DOWN = true,
	STOP_VOL_UP = true, STOP_VOL_DOWN = true, SET_VOLUME_LEVEL = true, SET_VOL_UP = true, MUTE_ON = true,
	MUTE_OFF = true, MUTE_TOGGLE = true }
local CHOOSE = { PULSE_INPUT = true, INPUT_TOGGLE = true, TV_VIDEO = true, SET_DEFAULT_INPUT = true }
local LOGGED = { GET_DEFAULT_INPUT = true, DISCONNECT_OUTPUT = true }

-- What section 4.16 says one command does, as { calls, records }.
local function expected(name)
	if name == "ON" then return { { "power:request_on", { from = "proxy" } } }, {} end
	if name == "OFF" then return { { "power:request_off", { from = "proxy" } } }, {} end
	if KEY[name] then return { { "keys:press", KEY[name], "proxy" } }, {} end
	local start, stop = name:match("^START_(.+)$"), name:match("^STOP_(.+)$")
	if start and HELD[start] then return { { "keys:hold", HELD[start] } }, {} end
	if stop and HELD[stop] then return { { "keys:release", HELD[stop] } }, {} end
	if LOGGED[name] then return {}, {} end
	if VOLUME[name] then
		return {}, { "21:09 Not supported by the projector: the room's receiver or soundbar controls volume" }
	end
	if CHOOSE[name] then return {}, { "21:09 Not supported: choose an input" } end
	return {}, { "21:09 Not supported by the projector: " .. name }
end

local function texts_of(list)
	local out = {}
	for _, r in ipairs(list) do out[#out + 1] = texts.last_action(r) end
	return out
end

describe("projector.proxy", function()
	describe("commands (section 4.16)", function()
		local all = {}
		for _, n in ipairs(DOCUMENTED) do all[#all + 1] = n end
		for _, n in ipairs(UNLISTED) do all[#all + 1] = n end

		for _, name in ipairs(all) do
			if name ~= "SET_INPUT" then
				it(name, function()
					local px = world()
					px:command(name, {})
					local want_calls, want_texts = expected(name)
					assert.same(want_calls, calls)
					assert.same(want_texts, texts_of(records))
					assert.same({}, sent, "a command never notifies the proxy")
				end)
			end
		end

		it("takes any name, a name no page lists included, and never raises", function()
			local px = world()
			assert.equal("unsupported", px:command("SOMETHING_NEW", { X = "1" }))
			assert.equal("logged", px:command(nil, {}))
			assert.equal("logged", px:command("", {}))
			assert.same({ "21:09 Not supported by the projector: SOMETHING_NEW" }, texts_of(records))
		end)

		it("refuses volume and mute: the room's receiver or soundbar owns them (V15)", function()
			local px = world({ ready = true })
			for name in pairs(VOLUME) do
				px:command(name, { OUTPUT = 4000, LEVEL = 50 })
			end
			assert.same({}, calls)
			assert.same({}, sent)
			for _, r in ipairs(records) do
				assert.equal("refused", r.result)
				assert.equal("volume", r.reason)
				assert.equal("proxy", r.from)
			end
		end)

		it("reaches each command of the union when the SDK's pages are on this machine", function()
			local root = (os.getenv("HOME") or "") .. "/c4-tools/reference/docs-driverworks-proxyprotocol/source/includes/"
			local found = 0
			for _, dir in ipairs({ "28_tv_proxy_commands", "18_projector_proxy_commands" }) do
				local list = io.popen("ls '" .. root .. dir .. "' 2>/dev/null")
				for file in (list and list:read("*a") or ""):gmatch("[^\n]+") do
					local f = io.open(root .. dir .. "/" .. file)
					local body = f and f:read("*a") or ""
					if f then f:close() end
					local name = body:match("### Name%s+`([%w_ ]+)%s*%(")
					if name then
						found = found + 1
						local px = world()
						local did = px:command(name, {})
						assert.truthy(({ power = true, input = true, key = true, hold = true, release = true, refused = true,
							logged = true, unsupported = true })[did], name)
						assert.equal(1, #calls + #records + (did == "logged" and 1 or 0), name)
					end
				end
				if list then list:close() end
			end
			if found == 0 then
				pending("the SDK's proxy pages are not on this machine (~/c4-tools/reference): the list above stands")
			end
		end)
	end)

	describe("SET_INPUT", function()
		it("while the projector is not on: one power-on with the input (section 4.19)", function()
			local px = world({ ready = false })
			px:command("SET_INPUT", { INPUT = 1000 })
			assert.same({ { "power:request_on", { input = 1000, from = "proxy" } } }, calls)
			assert.same({}, records)
		end)

		it("while the projector is on: inputs:want, then inputs:apply, which reports", function()
			local px = world({ ready = true })
			px:command("SET_INPUT", { INPUT = "1001", OUTPUT = 2000, PREV_DEV_LIST = "12" })
			assert.same({ { "inputs:want", 1001 }, { "inputs:apply", "proxy", "function" } }, calls)
			assert.same({}, records)
		end)

		it("reads its parameter in any case, and takes the audio binding of an input", function()
			local px = world({ ready = true })
			px:command("SET_INPUT", { Input = 3002 })
			px:command("SET_INPUT", { input = "1003" })
			assert.same({ { "inputs:want", 3002 }, { "inputs:apply", "proxy", "function" },
				{ "inputs:want", 1003 }, { "inputs:apply", "proxy", "function" } }, calls)
		end)

		it("refuses an id outside section 3.4 before anything moves (EC R16)", function()
			for _, on in ipairs({ true, false }) do
				local px = world({ ready = on })
				px:command("SET_INPUT", { INPUT = 1005 })
				assert.same({}, calls)
				assert.same({ "21:09 Not switched: no input 1005 on this projector" }, texts_of(records))
				assert.same({}, sent)
			end
		end)

		it("refuses a SET_INPUT that names no input", function()
			local px = world({ ready = true })
			px:command("SET_INPUT", {})
			px:command("SET_INPUT", { INPUT = "HDMI" })
			assert.same({}, calls)
			assert.same({ "21:09 Not switched: the command named no input", "21:09 Not switched: the command named no input" },
				texts_of(records))
		end)

		it("without by_binding, inputs:want decides while on, and power while off", function()
			local px = world({ ready = true })
			px.by_binding = nil
			px:command("SET_INPUT", { INPUT = 1005 })
			assert.same({ { "inputs:want", 1005 } }, calls)
			assert.same({ "21:09 Not switched: no input 1005 on this projector" }, texts_of(records))
			ready = false
			calls = {}
			px:command("SET_INPUT", { INPUT = 1005 })
			assert.same({ { "power:request_on", { input = 1005, from = "proxy" } } }, calls)
		end)

		it("SET_INPUT before ON, and each twice, reach power as they come (power folds them, EC R1)", function()
			local px = world({ ready = false })
			px:command("SET_INPUT", { INPUT = 1000 })
			px:command("ON", {})
			px:command("SET_INPUT", { INPUT = 1000 })
			px:command("ON", {})
			assert.same({ { "power:request_on", { input = 1000, from = "proxy" } }, { "power:request_on", { from = "proxy" } },
				{ "power:request_on", { input = 1000, from = "proxy" } }, { "power:request_on", { from = "proxy" } } }, calls)
		end)
	end)

	it("PASSTHROUGH runs the named command through the same table, once", function()
		local px = world({ ready = true })
		px:command("PASSTHROUGH", { PASSTHROUGH_COMMAND = "UP" })
		px:command("PASSTHROUGH", { passthrough_command = "SET_INPUT", INPUT = 1002 })
		px:command("PASSTHROUGH", { PASSTHROUGH_COMMAND = "PASSTHROUGH" })
		px:command("PASSTHROUGH", {})
		assert.same({ { "keys:press", "up", "proxy" }, { "inputs:want", 1002 }, { "inputs:apply", "proxy", "function" } },
			calls)
		assert.same({}, records)
	end)

	it("registers on dispatch.binding(5001), every name reaching it, another binding not", function()
		package.loaded["common.dispatch"] = nil
		local dispatch = require("common.dispatch")
		local px = world({ ready = true })
		px:register(dispatch)
		dispatch.received_from_proxy(5001, "ENTER", {})
		dispatch.received_from_proxy("5001", "SET_INPUT", { INPUT = "1000" })
		dispatch.received_from_proxy(5001, "SOMETHING_NEW", nil)
		dispatch.received_from_proxy(5002, "OFF", {})
		assert.same({ { "keys:press", "ok", "proxy" }, { "inputs:want", 1000 }, { "inputs:apply", "proxy", "function" } },
			calls)
		assert.same({ "21:09 Not supported by the projector: SOMETHING_NEW" }, texts_of(records))
		assert.is_function(dispatch.binding(5001).ON)
		assert.is_function(dispatch.binding(5001).START_HOME)
		package.loaded["common.dispatch"] = nil
	end)

	it("a module that raises is logged; the proxy goes on", function()
		local px, power = world()
		power.request_on = function() error("boom") end
		assert.equal("power", px:command("ON", {}))
		px:command("UP", {})
		assert.same({ { "keys:press", "up", "proxy" } }, calls)
	end)

	it("does nothing after stop", function()
		local px = world({ ready = true })
		px:stop()
		px:command("ON", {})
		px:command("PULSE_VOL_UP", {})
		assert.is_false(px:power(true))
		assert.is_false(px:input(ROWS[1000]))
		assert.same({}, calls)
		assert.same({}, records)
		assert.same({}, sent)
	end)

	describe("notifications (section 6.5)", function()
		it("ON and OFF only when they differ from the last sent; the first after start always goes", function()
			local px = world()
			assert.is_true(px:power(false))
			assert.is_false(px:power(false))
			assert.is_true(px:power(true))
			assert.is_false(px:power(true))
			assert.is_true(px:power(false))
			assert.same({ { "OFF", {} }, { "ON", {} }, { "OFF", {} } }, sent)
		end)

		it("from the power machine's transitions: ON at the first answer, OFF at confirmed silence", function()
			local px = world()
			for _, step in ipairs({ { "UNKNOWN" }, { "WAKING" }, { "BOOTING", "ON" }, { "ON" }, { "SHUTTING_DOWN" },
				{ "ON" }, { "SHUTTING_DOWN" }, { "OFF", "OFF" }, { "UNREACHABLE" }, { "OFF" }, { "ON", "ON" } }) do
				local before = #sent
				px:state(step[1], nil)
				assert.equal(step[2], sent[before + 1] and sent[before + 1][1] or nil, step[1])
				assert.is_true(#sent <= before + 1)
			end
		end)

		it("follows projector/power.lua's why.proxy when its on_state passes one", function()
			local px = world()
			px:state("BOOTING", "OFF", { reason = "up", events = {}, proxy = "ON" })
			px:state("ON", "BOOTING", { reason = "ready", events = { 1 } })
			px:state("OFF", "ON", { reason = "silence", events = { 2 }, proxy = "OFF" })
			px:state("WAKING", "OFF", { reason = "wake", events = {} })
			assert.same({ { "ON", {} }, { "OFF", {} } }, sent)
		end)

		it("INPUT_CHANGED with the video binding id, only for a new input of section 3.4; never Android or other", function()
			local px = world()
			assert.is_true(px:input(ROWS[1000]))
			assert.is_false(px:input(ROWS[1000]))
			assert.is_false(px:input(ROWS[3000]), "the audio id of the same port is the same input")
			assert.is_false(px:input("android"))
			assert.is_false(px:input("other"))
			assert.is_false(px:input(nil))
			assert.is_true(px:input(ROWS[1001]))
			assert.is_true(px:input(ROWS[1000]))
			assert.same({ { "INPUT_CHANGED", { INPUT = 1000 } }, { "INPUT_CHANGED", { INPUT = 1001 } },
				{ "INPUT_CHANGED", { INPUT = 1000 } } }, sent)
		end)

		it("sends no other notification, MUTE_CHANGED and VOLUME_LEVEL_CHANGED included (AC7, V15)", function()
			local px = world({ ready = true })
			for _, name in ipairs(DOCUMENTED) do
				px:command(name, { INPUT = 1000, LEVEL = 10, OUTPUT = 4000 })
			end
			for _, name in ipairs(UNLISTED) do
				px:command(name, {})
			end
			px:state("BOOTING")
			px:input(ROWS[1002])
			px:state("OFF")
			local names = {}
			for _, s in ipairs(sent) do names[#names + 1] = s[1] end
			assert.same({ "ON", "INPUT_CHANGED", "OFF" }, names)
		end)

		-- AC7: every notification follows the evidence that shows it. The
		-- trace pairs each notification with the record before it.
		it("pairs every notification with its evidence over a day of changes (AC7)", function()
			local px = world()
			local trace = {}
			local real_send = px.send_fn
			px.send_fn = function(cmd, params)
				trace[#trace + 1] = { "notify", cmd }
				real_send(cmd, params)
			end
			local function evidence(kind, fn, ...)
				trace[#trace + 1] = { "evidence", kind }
				fn(px, ...)
			end
			local day = {
				{ "silence", px.state, "OFF" }, { "wol", px.state, "WAKING" }, { "up", px.state, "BOOTING" },
				{ "ready", px.state, "ON" }, { "readback", px.input, ROWS[1001] }, { "readback", px.input, ROWS[1001] },
				{ "readback", px.input, "android" }, { "readback", px.input, ROWS[1000] }, { "receipt", px.state, "SHUTTING_DOWN" },
				{ "silence", px.state, "OFF" }, { "refused", px.state, "UNREACHABLE" }, { "up", px.state, "ON" },
				{ "readback", px.input, ROWS[1000] }, { "silence", px.state, "OFF" },
			}
			for _, step in ipairs(day) do evidence(step[1], step[2], step[3]) end
			local NEEDS = { ON = { up = true, ready = true }, OFF = { silence = true }, INPUT_CHANGED = { readback = true } }
			local last
			for i, entry in ipairs(trace) do
				if entry[1] == "notify" then
					local before = trace[i - 1]
					assert.equal("evidence", before[1], entry[2])
					assert.is_true(NEEDS[entry[2]][before[2]] == true, entry[2] .. " after " .. before[2])
					if entry[2] ~= "INPUT_CHANGED" then
						assert.are_not.equal(last, entry[2], "never twice in a row")
						last = entry[2]
					end
				end
			end
			local names = {}
			for _, s in ipairs(sent) do names[#names + 1] = s[1] end
			assert.same({ "OFF", "ON", "INPUT_CHANGED", "INPUT_CHANGED", "OFF", "ON", "OFF" }, names)
		end)
	end)
end)
