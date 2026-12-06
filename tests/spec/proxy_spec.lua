-- projector/proxy.lua: every proxy command of docs/v1-design.md section 4.16
-- reaches the module its interface names (power, inputs, keys, and with
-- AUDIO_FRAME true volume) or ends refused or logged with a trace; the union
-- of the tv and projector proxies' commands is handled, so nothing depends on
-- which proxy driver.xml declares; the proxy is told ON, OFF and
-- INPUT_CHANGED only from evidence (section 6.5, AC7), never twice in a row,
-- and MUTE_CHANGED only after a discrete mute read back equal (ARA2), never
-- VOLUME_LEVEL_CHANGED; the proxy never drives a room.
--
-- The amendments of 2026-12-03 (V38, V45, V52; power-timing PT12, TR4;
-- av-compliance section 5.4 and section 9 findings 5 and 6):
--   the SET_INPUT key spellings and CONNECT_OUTPUT in LOG_ONLY;
--   SET_INPUT asks power:takes_input(), never ready() (PT12);
--   INPUT_CHANGED held while power:state().report_at is set, sent right after
--   the ON that releases it, dropped on report_cancelled and on leaving
--   BOOTING and ON (TR2, TR4); the ON of report_released;
--   volume and mute routed to volume.lua under AUDIO_FRAME true, refused
--   with the reason "volume" under false; MUTE_CHANGED the one notification added;
--   a Control4 OFF ends a running volume ramp through volume:halt (ARA1), under
--   AUDIO_FRAME true only; K19's log line for the parameters of an audio command;
--   a hold that ended with no call to the proxy (power's silent cancel) is treated
--   as report_cancelled, so no INPUT_CHANGED goes before the boot's ON (TR4).
-- 2.0 beta 2 (docs/projector-driver-design.md §10, #48): a SET_DEFAULT_INPUT naming no input is logged only (E2),
-- and BINDING_CHANGE_ACTION goes to ctx.on_bindings (E5); neither makes a record.
-- Spec doubles stand for power, inputs, keys and volume as sections 4.8, 4.10,
-- 4.11 and 4.25 state them.

local proxy = require("projector.proxy")
local texts = require("projector.texts")

-- As inputs.TABLE: AV In has an audio input (3003); an HDMI input only its old audio id, as an alias (#68).
local ROWS = {
	[1000] = { video = 1000, alias = 3000, name = "HDMI 1" }, [1001] = { video = 1001, alias = 3001, name = "HDMI 2" },
	[1002] = { video = 1002, alias = 3002, name = "HDMI 3" }, [1003] = { video = 1003, audio = 3003, name = "AV In" },
}
for id = 1000, 1003 do ROWS[ROWS[id].audio or ROWS[id].alias] = ROWS[id] end

-- calls: every call into the doubles; sent: every notification; records: every outcome; lines: every
-- log line, "level: text"; ready, takes, report_at: what the power double answers (ready_calls counts
-- the calls to power:ready(), which the proxy no longer makes).
local calls, sent, records, lines, ready, takes, report_at, ready_calls

local function capture_log()
	local function at(level)
		return function(fmt, ...)
			lines[#lines + 1] = level .. ": " .. string.format(fmt, ...)
		end
	end
	return { error = at("error"), warn = at("warn"), info = at("info"), debug = at("debug"), always = at("always") }
end

-- opts: ready (observed ON, default false), takes (power:takes_input(), default ready), report_at (epoch
-- of a held ON, default nil), audio (AUDIO_FRAME, default false), kind (ctx.kind: "projector" for 2.0's
-- single presses, default nil, v1's holds), blocked (ctx.blocked, the proxy guard), no_volume (leave volume
-- out of ctx),
-- no_halt (leave halt out of the volume double), halt_returns (what volume:halt answers: true when a run
-- ended), no_state / no_takes (leave a method out of the power double), fail_send (a table of notification
-- names whose send raises). Every call of ctx.on_bindings (beta 2's E5: BINDING_CHANGE_ACTION, and Composer's page
-- load) is a call too: { "on_bindings", id, why }. Returns the proxy, the power double, the volume double.
local function world(opts)
	opts = opts or {}
	calls, sent, records, lines = {}, {}, {}, {}
	ready, report_at, ready_calls = opts.ready or false, opts.report_at, 0
	takes = opts.takes
	if takes == nil then takes = ready end
	local power = {}
	function power.ready()
		ready_calls = ready_calls + 1
		return ready
	end
	if not opts.no_takes then
		function power.takes_input() return takes end
	end
	if not opts.no_state then
		function power.state() return { observed = ready and "ON" or "OFF", report_at = report_at } end
	end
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
	-- volume.lua of section 4.25, as far as the proxy calls it.
	local volume = {}
	function volume.step(_, dir, from) calls[#calls + 1] = { "volume:step", dir, from } end
	function volume.hold(_, dir) calls[#calls + 1] = { "volume:hold", dir } end
	function volume.release(_, dir) calls[#calls + 1] = { "volume:release", dir } end
	function volume.mute(_, state, from, output) calls[#calls + 1] = { "volume:mute", state, from, output } end
	if not opts.no_halt then
		function volume.halt(_, why)
			calls[#calls + 1] = { "volume:halt", why }
			return opts.halt_returns
		end
	end
	return proxy.new({
		log = capture_log(),
		send = function(cmd, params)
			if opts.fail_send and opts.fail_send[cmd] then error("send " .. cmd .. " failed") end
			sent[#sent + 1] = { cmd, params }
		end,
		power = power, inputs = inputs, keys = keys, volume = (not opts.no_volume) and volume or nil,
		config = { AUDIO_FRAME = opts.audio == true },
		on_outcome = function(r) records[#records + 1] = r end,
		by_binding = function(id) return ROWS[tonumber(id)] end,
		epoch = function() return os.time({ year = 2026, month = 12, day = 3, hour = 21, min = 9 }) end,
		kind = opts.kind, blocked = opts.blocked,
		on_bindings = function(id, why) calls[#calls + 1] = { "on_bindings", id, why } end,
	}), power, volume
end

local function names_sent()
	local names = {}
	for _, s in ipairs(sent) do names[#names + 1] = s[1] end
	return names
end

local function logged(level, needle)
	for _, line in ipairs(lines) do
		if line:sub(1, #level + 1) == level .. ":" and line:find(needle, 1, true) then return true end
	end
	return false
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
-- CONNECT_OUTPUT is on no page (only DISCONNECT_OUTPUT is), so it is here: AR section 9 finding 6.
local UNLISTED = {
	"UP", "DOWN", "LEFT", "RIGHT", "ENTER", "MENU", "SETTINGS", "HOME", "EXIT", "GUIDE", "START_ENTER", "STOP_ENTER",
	"START_MENU", "STOP_MENU", "START_SETTINGS", "STOP_SETTINGS", "START_HOME", "STOP_HOME", "STOP_VOL_UP",
	"STOP_VOL_DOWN", "INPUT_TOGGLE", "PLAY", "PAUSE", "STOP", "PROGRAM_A", "SKIP_FWD", "CONNECT_OUTPUT",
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
local LOGGED = { GET_DEFAULT_INPUT = true, DISCONNECT_OUTPUT = true, CONNECT_OUTPUT = true }

-- Under AUDIO_FRAME true (section 4.16, amended): what volume.lua is called with, and which names are
-- refused as steps only. Everything else of VOLUME stays out of this table and falls to the oracle above.
local ROUTED = {
	PULSE_VOL_UP = { "volume:step", "up", "proxy" }, PULSE_VOL_DOWN = { "volume:step", "down", "proxy" },
	START_VOL_UP = { "volume:hold", "up" }, START_VOL_DOWN = { "volume:hold", "down" },
	SET_VOL_UP = { "volume:hold", "up" },
	STOP_VOL_UP = { "volume:release", "up" }, STOP_VOL_DOWN = { "volume:release", "down" },
	MUTE_ON = { "volume:mute", "On", "proxy" }, MUTE_OFF = { "volume:mute", "Off", "proxy" },
	MUTE_TOGGLE = { "volume:mute", "Toggle", "proxy" },
}
local LEVEL_OR_TONE = {
	"SET_VOLUME_LEVEL", "SET_BALANCE", "SET_BALANCE_UP", "SET_BASS_LEVEL", "SET_TREBLE_LEVEL", "SET_LOUDNESS",
	"LOUDNESS_OFF", "LOUDNESS_ON", "LOUDNESS_TOGGLE", "PULSE_BALANCE_DOWN", "PULSE_BALANCE_UP", "PULSE_BASS_DOWN",
	"PULSE_BASS_UP", "PULSE_TREBLE_DOWN", "PULSE_TREBLE_UP", "START_BALANCE_DOWN", "START_BALANCE_UP",
	"START_BASS_DOWN", "START_BASS_UP", "START_TREBLE_DOWN", "START_TREBLE_UP", "STOP_BALANCE_DOWN",
	"STOP_BALANCE_UP", "STOP_BASS_DOWN", "STOP_BASS_UP", "STOP_TREBLE_DOWN", "STOP_TREBLE_UP",
}
local IS_LEVEL_OR_TONE = {}
for _, n in ipairs(LEVEL_OR_TONE) do IS_LEVEL_OR_TONE[n] = true end

-- What section 4.16 says one command does, as { calls, records }, while AUDIO_FRAME is false, for a command with no
-- parameters. Beta 2's E2: a SET_DEFAULT_INPUT that names no input is Composer's page load, logged only; it and a
-- GET_DEFAULT_INPUT (the proxy's start, PP 18/_7: no page load) read the Inputs row again (E5), with no binding id.
-- H4 (docs/projector-driver-design.md §12): a command nobody foresaw is named in 40 characters with the time, its
-- name cut as a name (texts_reasons.name, 16)
local function unsupported(name)
	return "21:09 Unsupported: " .. require("projector.texts_reasons").name(name, 16)
end

local function expected(name)
	if name == "SET_DEFAULT_INPUT" or name == "GET_DEFAULT_INPUT" then return { { "on_bindings", nil, name } }, {} end
	if name == "ON" then return { { "power:request_on", { from = "proxy" } } }, {} end
	if name == "OFF" then return { { "power:request_off", { from = "proxy" } } }, {} end
	if KEY[name] then return { { "keys:press", KEY[name], "proxy" } }, {} end
	local start, stop = name:match("^START_(.+)$"), name:match("^STOP_(.+)$")
	if start and HELD[start] then return { { "keys:hold", HELD[start] } }, {} end
	if stop and HELD[stop] then return { { "keys:release", HELD[stop] } }, {} end
	if LOGGED[name] then return {}, {} end
	if VOLUME[name] then
		return {}, { "21:09 Unsupported: volume: receiver's" }
	end
	if CHOOSE[name] then return {}, { "21:09 Unsupported: choose an input" } end
	return {}, { unsupported(name) }
end

local function texts_of(list)
	local out = {}
	for _, r in ipairs(list) do out[#out + 1] = texts.last_action(r) end
	return out
end

local function all_names()
	local all = {}
	for _, n in ipairs(DOCUMENTED) do all[#all + 1] = n end
	for _, n in ipairs(UNLISTED) do all[#all + 1] = n end
	return all
end

describe("projector.proxy", function()
	describe("commands (section 4.16), AUDIO_FRAME false", function()
		for _, name in ipairs(all_names()) do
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
			assert.same({ unsupported("SOMETHING_NEW") }, texts_of(records))
		end)

		it("refuses volume and mute: the room's receiver or soundbar owns them (V15)", function()
			local px = world({ ready = true })
			for name in pairs(VOLUME) do
				px:command(name, { OUTPUT = 4000, LEVEL = 50 })
			end
			assert.same({}, calls, "not even a volume object that is present is called")
			assert.same({}, sent)
			for _, r in ipairs(records) do
				assert.equal("refused", r.result)
				assert.equal("volume", r.reason)
				assert.equal("proxy", r.from)
			end
		end)

		it("CONNECT_OUTPUT is logged and nothing else: no record, no call, no notification (AR section 9 finding 6)",
			function()
				for _, on in ipairs({ true, false }) do
					local px = world({ ready = on })
					assert.equal("logged", px:command("CONNECT_OUTPUT", { ["Output Binding ID"] = 2000 }))
					assert.same({}, calls)
					assert.same({}, records)
					assert.same({}, sent)
					assert.is_true(proxy.LOG_ONLY.CONNECT_OUTPUT)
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

	-- 2.0 (docs/projector-driver-design.md L3, L5, L6; research 09 section 4.1): the package declares the projector
	-- proxy, and the driver passes kind = "projector" and the proxy guard.
	describe("on the projector proxy (2.0)", function()
		-- Every command of PP 18_projector_proxy_commands/, by the pages' headings and, where they differ, the
		-- names their signatures spell (PULSE_BALNCE_*, SET_DEAFULT_INPUT, START_RIGHT under START_PAGE_RIGHT).
		local PROJECTOR_PAGES = {
			"BACK", "CANCEL", "DASH", "DISCONNECT_OUTPUT", "EMIT_CODE", "EMIT_MACRO", "GET_DEFAULT_INPUT", "HYPHEN",
			"INFO", "LOUDNESS_OFF", "LOUDNESS_ON", "LOUDNESS_TOGGLE", "MUTE_OFF", "MUTE_ON", "MUTE_TOGGLE", "NUMBER_0",
			"NUMBER_1", "NUMBER_2", "NUMBER_3", "NUMBER_4", "NUMBER_5", "NUMBER_6", "NUMBER_7", "NUMBER_8", "NUMBER_9",
			"OFF", "ON", "PAGE_DOWN", "PAGE_UP", "PIP", "POUND", "PRESET_DOWN", "PRESET_UP", "PULSE_ASPECT_RATIO",
			"PULSE_BALANCE_DOWN", "PULSE_BALANCE_UP", "PULSE_BALNCE_DOWN", "PULSE_BALNCE_UP", "PULSE_BASS_DOWN",
			"PULSE_BASS_UP", "PULSE_CHANNEL_DOWN", "PULSE_CHANNEL_UP", "PULSE_INPUT", "PULSE_TREBLE_DOWN",
			"PULSE_TREBLE_UP", "PULSE_VOL_DOWN", "PULSE_VOL_UP", "PVR", "RECALL", "SEARCH_DOWN", "SEARCH_UP",
			"SET_BALANCE", "SET_BALANCE_UP", "SET_BASS_LEVEL", "SET_DEFAULT_INPUT", "SET_DEAFULT_INPUT", "SET_INPUT",
			"SET_LOUDNESS", "SET_PRESET", "SET_TREBLE_LEVEL", "SET_UP_DOWN_SWAP", "SET_VOLUME_LEVEL", "SET_VOL_UP",
			"STAR", "START_BALANCE_DOWN", "START_BALANCE_UP", "START_BASS_UP", "START_CH_DOWN", "START_PAGE_DOWN",
			"START_PAGE_UP", "START_PAGE_RIGHT", "START_RIGHT", "START_SCAN_FWD", "START_SCAN_REV", "START_SEARCH_DOWN",
			"START_SEARCH_UP", "START_UP", "START_VOL_DOWN", "STOP_BALANCE_DOWN", "STOP_BALANCE_UP", "STOP_BASS_DOWN",
			"STOP_PAGE_DOWN", "STOP_PAGE_UP", "TV_VIDEO",
		}
		local DID = { power = true, input = true, key = true, refused = true, logged = true, unsupported = true }

		it("gives every command of the projector pages one defined outcome, and never a hold (L6)", function()
			for _, name in ipairs(PROJECTOR_PAGES) do
				local px = world({ kind = "projector", ready = true })
				local did = px:command(name, { INPUT = 1001 })
				assert.truthy(DID[did], name .. " did " .. tostring(did))
				assert.truthy(#calls + #records + (did == "logged" and 1 or 0) >= 1, name .. ": a trace")
				assert.truthy(#records <= 1, name .. ": at most one record")
				for _, c in ipairs(calls) do
					assert.is_true(c[1] ~= "keys:hold" and c[1] ~= "keys:release", name)
				end
				assert.same({}, sent, name)
			end
		end)

		it("ends START_SCAN_FWD and START_SCAN_REV as not supported: the projector has no transport (L6)", function()
			for _, name in ipairs({ "START_SCAN_FWD", "START_SCAN_REV" }) do
				local px = world({ kind = "projector" })
				assert.equal("unsupported", px:command(name, {}))
				assert.same({ unsupported(name) }, texts_of(records))
				assert.equal("unsupported", records[1].reason)
			end
		end)

		it("makes START_<dir> one press, never a repeating hold (L5, departure D5)", function()
			for start, key in pairs(HELD) do
				local px = world({ kind = "projector" })
				assert.equal("key", px:command("START_" .. start, {}))
				assert.same({ { "keys:press", key, "proxy" } }, calls, "START_" .. start)
			end
		end)

		it("logs every STOP_<dir> it receives, whatever Debug Mode says, and releases nothing (L5, K4)", function()
			for stop in pairs(HELD) do
				local px = world({ kind = "projector" })
				assert.equal("logged", px:command("STOP_" .. stop, {}))
				assert.same({}, calls)
				assert.same({}, records, "no Last Action for a STOP_")
				assert.is_true(logged("always", "STOP_" .. stop .. " received from the projector proxy"), stop)
			end
		end)

		it("keeps v1's holds for any other kind, logging the STOP_ at debug", function()
			for _, kind in ipairs({ "tv", false }) do
				local px = world({ kind = kind or nil })
				assert.equal("hold", px:command("START_UP", {}))
				assert.equal("release", px:command("STOP_UP", {}))
				assert.same({ { "keys:hold", "up" }, { "keys:release", "up" } }, calls)
				assert.is_true(logged("debug", "STOP_UP received"))
			end
		end)

		describe("under the proxy guard (L3)", function()
			local function guarded()
				return world({ kind = "projector", ready = true, blocked = function() return "the device has the tv proxy" end })
			end

			it("refuses every command with wrong_proxy, one record each, and calls nothing", function()
				local cases = {
					{ "ON", "on" }, { "OFF", "off" }, { "SET_INPUT", "input" }, { "UP", "key", "up" },
					{ "START_UP", "key", "up" }, { "BACK", "key", "back" }, { "PULSE_VOL_UP", "unsupported", "PULSE_VOL_UP" },
					{ "START_SCAN_FWD", "unsupported", "START_SCAN_FWD" }, { "SOMETHING_NEW", "unsupported", "SOMETHING_NEW" },
				}
				for _, case in ipairs(cases) do
					local px = guarded()
					assert.equal("refused", px:command(case[1], { INPUT = 1001 }), case[1])
					assert.same({}, calls, case[1])
					assert.same({}, sent, case[1])
					assert.equal(1, #records, case[1])
					assert.same({ case[2], case[3], "refused", "wrong_proxy", "proxy" }, { records[1].cmd, records[1].what,
						records[1].result, records[1].reason, records[1].from }, case[1])
					assert.is_true(logged("warn", case[1] .. " refused: the device has the tv proxy"), case[1])
				end
			end)

			it("keeps a STOP_<dir> and the logged-only commands logged only, and runs PASSTHROUGH's command once", function()
				for _, name in ipairs({ "STOP_UP", "GET_DEFAULT_INPUT", "DISCONNECT_OUTPUT", "CONNECT_OUTPUT" }) do
					local px = guarded()
					assert.equal("logged", px:command(name, {}))
					assert.same({}, records, name)
				end
				local px = guarded()
				assert.equal("refused", px:command("PASSTHROUGH", { PASSTHROUGH_COMMAND = "ON" }))
				assert.equal(1, #records)
				assert.equal("on", records[1].cmd)
			end)

			it("says why in Last Action, and the refusal is a fault (Power On Failed and the like fire)", function()
				local px = guarded()
				px:command("ON", {})
				assert.same({ "21:09 On: wrong proxy" },
					texts_of(records))
				assert.is_true(texts.FAULTS.wrong_proxy)
			end)
		end)
	end)

	-- Beta 2 (docs/projector-driver-design.md §10, #48): Composer's page load (E2) and a binding change (E5) make no
	-- record, so Last Action keeps the real last action.
	describe("commands that make no record (beta 2: E2, E5)", function()
		-- What the house saw (BINDING_ID 0), the pages' key (InputBindingID), and none at all (the last: no table).
		local NO_INPUT = { { BINDING_ID = "0" }, { BINDING_ID = 0 }, { InputBindingID = "0" }, { ["Input Binding ID"] = "" },
			{ BINDING_ID = " 0 " }, {} }

		it("E2: a SET_DEFAULT_INPUT naming no input is logged at debug, with no record and nothing sent", function()
			for i = 1, #NO_INPUT + 1 do
				local params = NO_INPUT[i]
				for _, opts in ipairs({ {}, { kind = "projector", ready = true }, { audio = true } }) do
					local px = world(opts)
					assert.equal("logged", px:command("SET_DEFAULT_INPUT", params), tostring(i))
					assert.same({}, records, tostring(i))
					assert.same({ { "on_bindings", nil, "SET_DEFAULT_INPUT" } }, calls, tostring(i) .. ": E5, read again")
					assert.same({}, sent, tostring(i))
					assert.is_true(logged("debug", "SET_DEFAULT_INPUT naming no input logged, nothing sent"), tostring(i))
					for _, line in ipairs(lines) do
						assert.equal("debug:", line:sub(1, 6), "at debug only: " .. line)
					end
				end
			end
		end)

		it("E2: one that names an input is still refused \"choose an input\" (AV A15), whatever key carries it", function()
			for _, params in ipairs({ { BINDING_ID = "1001" }, { InputBindingID = 1000 }, { INPUT = "3001" },
				{ BINDING_ID = "x" } }) do
				local px = world({ ready = true })
				assert.equal("refused", px:command("SET_DEFAULT_INPUT", params))
				assert.same({ "21:09 Unsupported: choose an input" }, texts_of(records))
				assert.same({}, calls)
			end
		end)

		it("E2: the same under the proxy guard, and through PASSTHROUGH", function()
			local px = world({ kind = "tv", blocked = function() return "the device has the tv proxy" end })
			assert.equal("logged", px:command("SET_DEFAULT_INPUT", { BINDING_ID = "0" }))
			assert.same({}, records)
			px = world()
			assert.equal("logged", px:command("PASSTHROUGH", { PASSTHROUGH_COMMAND = "SET_DEFAULT_INPUT", BINDING_ID = "0" }))
			assert.same({}, records)
		end)

		it("E5: BINDING_CHANGE_ACTION hands the binding to on_bindings and makes no record, under the guard too",
			function()
				for _, opts in ipairs({ {}, { kind = "projector" }, { blocked = function() return "tv" end } }) do
					local px = world(opts)
					assert.equal("logged", px:command("BINDING_CHANGE_ACTION", { ["BINDING ID"] = "1001" }))
					assert.same({ { "on_bindings", 1001, "BINDING_CHANGE_ACTION" } }, calls)
					assert.same({}, records)
					assert.same({}, sent)
				end
				local px = world()
				assert.equal("logged", px:command("BINDING_CHANGE_ACTION", {}))
				assert.same({ { "on_bindings", nil, "BINDING_CHANGE_ACTION" } }, calls)
			end)

		-- E5's "read at the next page refresh": Composer's page load, which E2 recognises, reads the row again, so a
		-- dealer who changes a connection and opens the device's page sees it then, the blocked device too (it polls
		-- nothing, so its once-a-minute read never comes). The proxy's GET_DEFAULT_INPUT, which it sends at its
		-- initialization (PP 18_projector_proxy_commands/_7-GETDEFAULTINPUT.md) and is no page load, reads it too.
		it("E5: a page load (SET_DEFAULT_INPUT naming no input) and the proxy's start (GET_DEFAULT_INPUT) read the "
			.. "Inputs row again, under the guard too", function()
			for _, opts in ipairs({ {}, { kind = "projector", ready = true }, { audio = true },
				{ kind = "tv", blocked = function() return "the device has the tv proxy" end } }) do
				for _, case in ipairs({ { "SET_DEFAULT_INPUT", { BINDING_ID = "0" } }, { "SET_DEFAULT_INPUT", {} },
					{ "GET_DEFAULT_INPUT", {} } }) do
					local px = world(opts)
					assert.equal("logged", px:command(case[1], case[2]), case[1])
					assert.same({ { "on_bindings", nil, case[1] } }, calls, case[1])
					assert.same({}, records, case[1])
					assert.same({}, sent, case[1])
					for _, line in ipairs(lines) do
						assert.equal("debug:", line:sub(1, 6), "at debug only: " .. line)
					end
				end
			end
			-- through PASSTHROUGH as well; a SET_DEFAULT_INPUT that names an input is refused and reads nothing
			local px = world()
			assert.equal("logged", px:command("PASSTHROUGH", { PASSTHROUGH_COMMAND = "SET_DEFAULT_INPUT", BINDING_ID = "0" }))
			assert.same({ { "on_bindings", nil, "SET_DEFAULT_INPUT" } }, calls)
			px = world({ ready = true })
			assert.equal("refused", px:command("SET_DEFAULT_INPUT", { BINDING_ID = "1001" }))
			assert.same({}, calls)
		end)

		it("E5: a page load or the proxy's start whose on_bindings raises is logged, never raised, and makes no record",
			function()
			for _, name in ipairs({ "SET_DEFAULT_INPUT", "GET_DEFAULT_INPUT" }) do
				records, lines = {}, {}
				local px = proxy.new({ log = capture_log(), on_outcome = function(r) records[#records + 1] = r end,
					on_bindings = function() error("boom") end })
				assert.equal("logged", px:command(name, { BINDING_ID = "0" }), name)
				assert.same({}, records, name)
				assert.is_true(logged("error", "on_bindings failed"), name)
			end
			-- and a proxy built with no on_bindings at all still logs the proxy's GET_DEFAULT_INPUT only
			records, lines = {}, {}
			local px = proxy.new({ log = capture_log(), on_outcome = function(r) records[#records + 1] = r end })
			assert.equal("logged", px:command("GET_DEFAULT_INPUT", {}))
			assert.same({}, records)
			assert.is_false(logged("error", "on_bindings"))
		end)

		it("E5: an on_bindings that raises is logged, never raised", function()
			records, lines = {}, {}
			local px = proxy.new({ log = capture_log(), on_outcome = function(r) records[#records + 1] = r end,
				on_bindings = function() error("boom") end })
			assert.equal("logged", px:command("BINDING_CHANGE_ACTION", { BINDING_ID = "2000" }))
			assert.same({}, records)
			assert.is_true(logged("error", "on_bindings failed"))
		end)

		it("registers BINDING_CHANGE_ACTION by name", function()
			local handlers = {}
			local px = world()
			px:register({ binding = function() return handlers end })
			assert.equal("function", type(rawget(handlers, "BINDING_CHANGE_ACTION")))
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

		it("takes AV In's audio binding, and an HDMI input's old audio id (#68)", function()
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
				assert.same({ "21:09 Input 1005: no such input" }, texts_of(records))
				assert.same({}, sent)
			end
		end)

		it("refuses a SET_INPUT that names no input", function()
			local px = world({ ready = true })
			px:command("SET_INPUT", {})
			px:command("SET_INPUT", { INPUT = "HDMI" })
			px:command("SET_INPUT", nil)
			assert.same({}, calls)
			assert.same({ "21:09 Input: no input named", "21:09 Input: no input named",
				"21:09 Input: no input named" }, texts_of(records))
		end)

		it("without by_binding, inputs:want decides while on, and power while off", function()
			local px = world({ ready = true })
			px.by_binding = nil
			px:command("SET_INPUT", { INPUT = 1005 })
			assert.same({ { "inputs:want", 1005 } }, calls)
			assert.same({ "21:09 Input 1005: no such input" }, texts_of(records))
			ready, takes = false, false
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

		describe("the key's spelling (V45, AR section 9 finding 5)", function()
			-- Upper-cased with spaces and underscores removed, a key reads INPUT or INPUTBINDINGID.
			local SPELLINGS = { "INPUT", "Input", "input", "iNpUt", "Input Binding ID", "INPUT_BINDING_ID", "InputBindingID",
				"input binding id", "Input_Binding ID", "INPUTBINDINGID", "input_binding_id", "INPUT BINDING ID",
				"Input  Binding  ID", "_Input_" }
			for _, key in ipairs(SPELLINGS) do
				it("reads " .. string.format("%q", key), function()
					local px = world({ ready = true })
					px:command("SET_INPUT", { [key] = 1001 })
					assert.same({ { "inputs:want", 1001 }, { "inputs:apply", "proxy", "function" } }, calls)
					assert.same({}, records)
					-- and while the projector is off the same key wakes it with that input
					px = world({ ready = false })
					px:command("SET_INPUT", { [key] = "1002" })
					assert.same({ { "power:request_on", { input = 1002, from = "proxy" } } }, calls)
				end)
			end

			it("ignores PREV DEV LIST and Output Binding ID, whatever they hold", function()
				local px = world({ ready = true })
				px:command("SET_INPUT", { ["Input Binding ID"] = 1001, ["PREV DEV LIST"] = "1000", ["Output Binding ID"] = 1002 })
				assert.same({ { "inputs:want", 1001 }, { "inputs:apply", "proxy", "function" } }, calls)
				calls = {}
				px:command("SET_INPUT", { ["PREV DEV LIST"] = "1000", ["Output Binding ID"] = 1002, PREV_DEV_LIST = 1003,
					OutputBindingID = 1000 })
				assert.same({}, calls, "neither of them is an input")
				assert.same({ "21:09 Input: no input named" }, texts_of(records))
			end)

			it("takes INPUT before Input Binding ID when both come, and the same key spelled twice the same way", function()
				for _ = 1, 20 do
					local px = world({ ready = true })
					px:command("SET_INPUT", { ["Input Binding ID"] = 1000, INPUT = 1002, Input = 1003, ["input binding id"] = 1001 })
					assert.same({ { "inputs:want", 1002 }, { "inputs:apply", "proxy", "function" } }, calls)
				end
			end)

			it("takes the key that is there, and no near miss", function()
				local px = world({ ready = true })
				for _, key in ipairs({ "INPUT_ID", "INPUTBINDING", "BindingID", "Binding", "IN PUT X", "Inputs", "" }) do
					px:command("SET_INPUT", { [key] = 1001 })
				end
				px:command("SET_INPUT", { 1001, 1002 })
				assert.same({}, calls)
				assert.equal(8, #records)
				for _, r in ipairs(records) do
					assert.equal("no_input_given", r.reason)
				end
			end)

			it("logs the names of the parameters, never their values (K4)", function()
				local px = world({ ready = true })
				px:command("SET_INPUT", { ["Input Binding ID"] = 1001, ["PREV DEV LIST"] = "UPSTREAM-VALUE" })
				assert.is_true(logged("debug", "SET_INPUT parameters: Input Binding ID, PREV DEV LIST"))
				for _, line in ipairs(lines) do
					assert.is_nil(line:find("UPSTREAM-VALUE", 1, true), line)
				end
			end)

			it("PASSTHROUGH keeps its own read (the name in any case), and the inner SET_INPUT the new spellings", function()
				local px = world({ ready = true })
				px:command("PASSTHROUGH", { ["Passthrough Command"] = "UP" })
				px:command("PASSTHROUGH", { Passthrough_Command = "SET_INPUT", ["Input Binding ID"] = 1002 })
				assert.same({ { "inputs:want", 1002 }, { "inputs:apply", "proxy", "function" } }, calls,
					"a spaced name is not PASSTHROUGH_COMMAND: only the second, spelled in any case, runs")
			end)
		end)

		describe("power:takes_input(), not ready() (PT12)", function()
			it("while a Control4 ON runs and its input step has not finished it folds into the ON", function()
				-- The projector is observed on (ready true) and the ON's pre-set wait is running: takes_input is false.
				local px = world({ ready = true, takes = false })
				px:command("SET_INPUT", { INPUT = 1001 })
				assert.same({ { "power:request_on", { input = 1001, from = "proxy" } } }, calls)
				assert.same({}, records)
			end)

			it("once the step has finished it is a lone command with its own sequence", function()
				local px = world({ ready = true, takes = false })
				px:command("SET_INPUT", { INPUT = 1001 })
				takes = true
				px:command("SET_INPUT", { INPUT = 1001 })
				assert.same({ { "power:request_on", { input = 1001, from = "proxy" } }, { "inputs:want", 1001 },
					{ "inputs:apply", "proxy", "function" } }, calls)
			end)

			it("a lone SET_INPUT while the projector is not ready still wakes it (A92)", function()
				local px = world({ ready = false, takes = false })
				px:command("SET_INPUT", { INPUT = 1000 })
				assert.same({ { "power:request_on", { input = 1000, from = "proxy" } } }, calls)
			end)

			it("takes_input decides, whatever ready says", function()
				local px = world({ ready = false, takes = true })
				px:command("SET_INPUT", { INPUT = 1001 })
				assert.same({ { "inputs:want", 1001 }, { "inputs:apply", "proxy", "function" } }, calls)
			end)

			it("the proxy never asks ready() for a SET_INPUT", function()
				for _, case in ipairs({ { true, true }, { true, false }, { false, false } }) do
					local px = world({ ready = case[1], takes = case[2] })
					px:command("SET_INPUT", { INPUT = 1001 })
					px:command("SET_INPUT", { INPUT = 1005 })
					px:command("SET_INPUT", {})
					assert.equal(0, ready_calls)
				end
			end)

			it("a power object with no takes_input, or one that raises, wakes: logged, never silent", function()
				local px = world({ ready = true, no_takes = true })
				px:command("SET_INPUT", { INPUT = 1001 })
				assert.same({ { "power:request_on", { input = 1001, from = "proxy" } } }, calls)
				assert.is_true(logged("error", "power:takes_input"))
				px = world({ ready = true })
				px.power_obj.takes_input = function() error("boom") end
				px:command("SET_INPUT", { INPUT = 1001 })
				assert.same({ { "power:request_on", { input = 1001, from = "proxy" } } }, calls)
				assert.is_true(logged("error", "boom"))
			end)

			it("a refusal and a failure still end in their record", function()
				local px = world({ ready = true })
				px.inputs.want = function() error("boom") end
				px:command("SET_INPUT", { INPUT = 1001 })
				assert.equal(1, #records)
				assert.equal("failed", records[1].result)
				assert.equal("error", records[1].reason)
			end)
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
		dispatch.received_from_proxy(5001, "CONNECT_OUTPUT", { ["Output Binding ID"] = 2000 })
		assert.same({ { "keys:press", "ok", "proxy" }, { "inputs:want", 1000 }, { "inputs:apply", "proxy", "function" } },
			calls)
		assert.same({ unsupported("SOMETHING_NEW") }, texts_of(records))
		-- The table also answers every other name through its __index fallback, so a plain lookup proves
		-- nothing: rawget asks whether the name itself was registered.
		local handlers = dispatch.binding(5001)
		local explicit = { "ON", "OFF", "SET_INPUT", "PASSTHROUGH" }
		for name in pairs(KEY) do explicit[#explicit + 1] = name end
		for name in pairs(HELD) do
			explicit[#explicit + 1] = "START_" .. name
			explicit[#explicit + 1] = "STOP_" .. name
		end
		for name in pairs(CHOOSE) do explicit[#explicit + 1] = name end
		for name in pairs(LOGGED) do explicit[#explicit + 1] = name end
		for name in pairs(ROUTED) do explicit[#explicit + 1] = name end
		for _, name in ipairs(explicit) do
			assert.is_function(rawget(handlers, name), name .. " is registered by name")
		end
		assert.is_nil(rawget(handlers, "SOMETHING_NEW"))
		assert.is_function(handlers.SOMETHING_NEW, "and any other name still has a handler")
		package.loaded["common.dispatch"] = nil
	end)

	it("a module that raises is logged; the proxy goes on", function()
		local px, power = world()
		power.request_on = function() error("boom") end
		assert.equal("power", px:command("ON", {}))
		px:command("UP", {})
		assert.same({ { "keys:press", "up", "proxy" } }, calls)
		assert.is_true(logged("error", "boom"))
	end)

	it("does nothing after stop", function()
		local px = world({ ready = true, audio = true })
		px:stop()
		px:command("ON", {})
		px:command("PULSE_VOL_UP", {})
		px:command("MUTE_ON", {})
		assert.is_false(px:power(true))
		assert.is_false(px:input(ROWS[1000]))
		assert.is_false(px:mute_changed(true, 4000))
		assert.is_false(px:state("ON", "BOOTING", { reason = "report_released", proxy = "ON", events = {} }))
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
			assert.is_false(px:input(ROWS[3000]), "the old audio id of the same port is the same input (#68)")
			assert.is_false(px:input("android"))
			assert.is_false(px:input("other"))
			assert.is_false(px:input(nil))
			assert.is_true(px:input(ROWS[1001]))
			assert.is_true(px:input(ROWS[1000]))
			assert.same({ { "INPUT_CHANGED", { INPUT = 1000 } }, { "INPUT_CHANGED", { INPUT = 1001 } },
				{ "INPUT_CHANGED", { INPUT = 1000 } } }, sent)
		end)

		it("sends no other notification, MUTE_CHANGED and VOLUME_LEVEL_CHANGED included, with AUDIO_FRAME false (AC7, V15)",
			function()
				local px = world({ ready = true })
				for _, name in ipairs(DOCUMENTED) do
					px:command(name, { INPUT = 1000, LEVEL = 10, OUTPUT = 4000 })
				end
				for _, name in ipairs(UNLISTED) do
					px:command(name, {})
				end
				px:state("BOOTING")
				px:input(ROWS[1002])
				assert.is_false(px:mute_changed(true, 4000), "the frame is off: nothing says a mute was read back")
				px:state("OFF")
				assert.same({ "ON", "INPUT_CHANGED", "OFF" }, names_sent())
			end)

		it("the closed set of notifications: ON, OFF, INPUT_CHANGED and MUTE_CHANGED (ARA2)", function()
			assert.same({ ON = true, OFF = true, INPUT_CHANGED = true, MUTE_CHANGED = true }, proxy.NOTIFICATIONS)
			-- a command named like a notification is a command nobody sent: unsupported, nothing notified
			local px = world({ ready = true, audio = true })
			px:command("VOLUME_LEVEL_CHANGED", { LEVEL = 10 })
			px:command("MUTE_CHANGED", { MUTE = true })
			assert.same({}, sent)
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
			assert.same({ "OFF", "ON", "INPUT_CHANGED", "INPUT_CHANGED", "OFF", "ON", "OFF" }, names_sent())
		end)
	end)

	-- Power-timing PT3, PT4, TR2, TR4: while power:state().report_at is set the ON of a boot a Control4 ON
	-- started is held, and so is INPUT_CHANGED, which goes right after the ON.
	describe("the report hold: ON and INPUT_CHANGED in order (TR4)", function()
		local RELEASED = { reason = "report_released", proxy = "ON", events = {} }
		local CANCELLED = { reason = "report_cancelled", events = {} }
		local HOLDING = 1796000030

		-- A boot whose ON is held: the machine enters BOOTING with no proxy to tell, the hold is pending.
		local function boot_held(px)
			report_at = HOLDING
			assert.is_false(px:state("BOOTING", "WAKING", { reason = "up", events = {} }))
		end
		local function release(px)
			report_at = nil
			return px:state("ON", "ON", RELEASED)
		end

		it("holds INPUT_CHANGED while the ON waits, and sends ON then INPUT_CHANGED at the release, in one call", function()
			local px = world({ ready = true })
			boot_held(px)
			local r1, why = px:input(ROWS[1001])
			assert.is_false(r1)
			assert.equal("held", why)
			assert.same({}, sent, "neither the ON nor the input before the release")
			assert.is_true(release(px))
			assert.same({ { "ON", {} }, { "INPUT_CHANGED", { INPUT = 1001 } } }, sent)
		end)

		it("the ON of the BOOTING call and of the ready call both wait; the ready call keeps the input held", function()
			local px = world({ ready = true })
			boot_held(px)
			px:input(ROWS[1000])
			assert.is_false(px:state("ON", "BOOTING", { reason = "ready", events = { 1 } }))
			assert.is_false(px:input(ROWS[1001]))
			assert.same({}, sent)
			release(px)
			assert.same({ { "ON", {} }, { "INPUT_CHANGED", { INPUT = 1001 } } }, sent)
		end)

		it("the latest input wins; the ones before it are never sent", function()
			local px = world({ ready = true })
			boot_held(px)
			px:input(ROWS[1000])
			px:input(ROWS[1001])
			px:input(ROWS[1002])
			release(px)
			assert.same({ { "ON", {} }, { "INPUT_CHANGED", { INPUT = 1002 } } }, sent)
		end)

		it("an input that equals the last one sent is not sent again after the ON", function()
			local px = world({ ready = true })
			assert.is_true(px:input(ROWS[1000]))
			boot_held(px)
			px:input(ROWS[1001])
			px:input(ROWS[1000])
			release(px)
			assert.same({ "INPUT_CHANGED", "ON" }, names_sent())
		end)

		it("sends only the ON when no input was read during the hold, and the next input goes at once", function()
			local px = world({ ready = true })
			boot_held(px)
			release(px)
			assert.same({ { "ON", {} } }, sent)
			assert.is_true(px:input(ROWS[1002]))
			assert.same({ "ON", "INPUT_CHANGED" }, names_sent())
		end)

		it("keeps an input held by one boot from reaching the next boot's ON", function()
			local px = world({ ready = true })
			assert.is_true(px:power(true))
			boot_held(px)
			px:input(ROWS[1001])
			px:state("SHUTTING_DOWN", "ON", { reason = "off", events = {} })
			px:state("OFF", "SHUTTING_DOWN", { reason = "silence", events = { 2 }, proxy = "OFF" })
			boot_held(px)
			release(px)
			assert.same({ "ON", "OFF", "ON" }, names_sent(), "the input of the first boot is gone")
		end)

		-- power_hold.lua ends a hold with no on_state call at a desired off that finds it armed (notify is not
		-- passed there). The proxy sees only that report_at went nil with an input still held: the ON of that
		-- boot was never told, so it ends as report_cancelled does (TR2, TR4). Real power does not reach this
		-- today (request_off cancels with notify at receipt); these cases pin the proxy's own defence.
		describe("a hold that ended with no call to the proxy (power's silent cancel)", function()
			it("drops the input that waited, sends none, and holds back the boot's later inputs", function()
				local px = world({ ready = true })
				boot_held(px)
				px:input(ROWS[1001])
				report_at = nil -- the hold is over, and nothing told the proxy how
				local r, why = px:input(ROWS[1002])
				assert.is_false(r)
				assert.equal("unreported", why)
				assert.same({}, sent, "no INPUT_CHANGED goes before this boot's ON")
				assert.is_true(logged("warn", "the report hold ended without a call"))
				r, why = px:input(ROWS[1000])
				assert.is_false(r)
				assert.equal("unreported", why, "the boot's later inputs wait for its end too")
			end)

			it("sends nothing stale at the next ON, and that ON lifts the latch", function()
				local px = world({ ready = true })
				boot_held(px)
				px:input(ROWS[1001])
				report_at = nil
				px:input(ROWS[1002])
				assert.is_true(px:state("ON", "ON", { reason = "ready", proxy = "ON", events = {} }))
				assert.same({ "ON" }, names_sent(), "neither the input that waited nor the one after it")
				assert.is_true(px:input(ROWS[1002]))
				assert.same({ "ON", "INPUT_CHANGED" }, names_sent())
				assert.same({ INPUT = 1002 }, sent[2][2])
			end)

			it("the boot's end lifts it as well: the next input goes, nothing of the dropped one with it", function()
				local px = world({ ready = true })
				assert.is_true(px:power(true))
				boot_held(px)
				px:input(ROWS[1001])
				report_at = nil
				assert.is_false(px:input(ROWS[1002]))
				px:state("SHUTTING_DOWN", "BOOTING", { reason = "off", events = {} })
				assert.is_true(px:input(ROWS[1000]))
				assert.same({ "ON", "INPUT_CHANGED" }, names_sent())
				assert.same({ INPUT = 1000 }, sent[2][2])
			end)

			it("an ON the proxy could not send at the release is an ON never told: the next input waits for it", function()
				local fail = { ON = true }
				local px = world({ ready = true, fail_send = fail })
				boot_held(px)
				px:input(ROWS[1001])
				assert.is_false(release(px))
				assert.same({}, sent)
				local r, why = px:input(ROWS[1002])
				assert.is_false(r)
				assert.equal("unreported", why)
				fail.ON = nil -- the send works again, at the next ON
				assert.is_true(px:state("ON", "ON", { reason = "ready", proxy = "ON", events = {} }))
				assert.same({ "ON" }, names_sent())
				assert.is_true(px:input(ROWS[1000]))
				assert.same({ "ON", "INPUT_CHANGED" }, names_sent())
			end)

			it("is not a silent cancel when no input waited, or when the hold is still pending", function()
				local px = world({ ready = true })
				boot_held(px)
				report_at = nil -- ended, but nothing was held: the next input is an ordinary one
				assert.is_true(px:power(true))
				assert.is_true(px:input(ROWS[1000]))
				px = world({ ready = true })
				boot_held(px)
				px:input(ROWS[1001])
				local _, why = px:input(ROWS[1002])
				assert.equal("held", why, "still pending: held, not dropped")
				release(px)
				assert.same({ { "ON", {} }, { "INPUT_CHANGED", { INPUT = 1002 } } }, sent)
			end)
		end)

		describe("power cannot say whether a hold is pending (no state() answer): the input goes now, fail open", function()
			it("and an input that waited is dropped, not sent late behind it", function()
				local px, power = world({ ready = true })
				assert.is_true(px:power(true))
				boot_held(px)
				px:input(ROWS[1001])
				power.state = function() error("boom") end
				assert.is_true(px:input(ROWS[1002]))
				assert.is_true(logged("error", "power:state"))
				power.state = function() return { observed = "ON", report_at = HOLDING } end
				assert.is_false(release(px), "the ON is told already: not twice")
				assert.same({ "ON", "INPUT_CHANGED" }, names_sent(), "the input that waited (1001) is not sent late")
				assert.same({ INPUT = 1002 }, sent[2][2])
			end)
		end)

		it("a release with no why.proxy still tells ON (report_released acts like any why.proxy)", function()
			local px = world({ ready = true })
			boot_held(px)
			px:input(ROWS[1001])
			report_at = nil
			assert.is_true(px:state("ON", "ON", { reason = "report_released", events = {} }))
			assert.same({ { "ON", {} }, { "INPUT_CHANGED", { INPUT = 1001 } } }, sent)
		end)

		it("holds nothing when power holds nothing: no report_at, a power with no state(), a state() that raises", function()
			local px = world({ ready = true })
			assert.is_true(px:input(ROWS[1000]))
			px = world({ ready = true, no_state = true })
			assert.is_true(px:input(ROWS[1000]))
			assert.is_false(logged("error", ""), "a power with no state() is not an error: v1's power holds nothing")
			px = world({ ready = true })
			px.power_obj.state = function() error("boom") end
			assert.is_true(px:input(ROWS[1000]))
			assert.is_true(logged("error", "power:state"))
			px = world({ ready = true })
			px.power_obj.state = function() return nil end
			assert.is_true(px:input(ROWS[1000]))
		end)

		it("an ON that cannot be sent leaves the input unsent: INPUT_CHANGED never goes before its ON", function()
			local px = world({ ready = true, fail_send = { ON = true } })
			boot_held(px)
			px:input(ROWS[1001])
			assert.is_false(release(px))
			assert.same({}, sent)
			assert.is_true(logged("error", "send ON"))
		end)

		it("an ON told before the hold (the proxy deduplicates it) still sends the input that waited", function()
			local px = world({ ready = true })
			assert.is_true(px:power(true))
			boot_held(px)
			px:input(ROWS[1001])
			assert.is_false(release(px), "the ON is not told twice in a row")
			assert.same({ "ON", "INPUT_CHANGED" }, names_sent())
		end)

		describe("dropped when the hold is cancelled (TR2)", function()
			it("report_cancelled drops the held input, tells nothing, and holds back the boot's later inputs", function()
				local px = world({ ready = true })
				boot_held(px)
				px:input(ROWS[1001])
				report_at = nil
				assert.is_false(px:state("BOOTING", "BOOTING", CANCELLED))
				assert.same({}, sent)
				local r, why = px:input(ROWS[1000])
				assert.is_false(r)
				assert.equal("unreported", why)
				assert.same({}, sent, "Control4 was never told this projector is on: no INPUT_CHANGED for it")
			end)

			it("the boot's end (an off at the receipt) lifts that: the next boot's ON and input go", function()
				local px = world({ ready = true })
				boot_held(px)
				px:input(ROWS[1001])
				report_at = nil
				px:state("BOOTING", "BOOTING", CANCELLED)
				px:state("SHUTTING_DOWN", "BOOTING", { reason = "off", events = {} })
				px:state("OFF", "SHUTTING_DOWN", { reason = "silence", events = { 2 }, proxy = "OFF" })
				px:state("WAKING", "OFF", { reason = "wake", events = {} })
				px:state("BOOTING", "WAKING", { reason = "up", events = {}, proxy = "ON" })
				assert.is_true(px:input(ROWS[1002]))
				assert.same({ "OFF", "ON", "INPUT_CHANGED" }, names_sent())
				assert.same({ INPUT = 1002 }, sent[3][2])
			end)

			it("leaving BOOTING and ON lifts it on its own: the next input goes before any later ON is told", function()
				local px = world({ ready = true })
				assert.is_true(px:power(true))
				boot_held(px)
				px:input(ROWS[1001])
				report_at = nil
				px:state("BOOTING", "BOOTING", CANCELLED)
				assert.is_false(px:input(ROWS[1002]), "the latch holds while the boot goes on")
				px:state("SHUTTING_DOWN", "BOOTING", { reason = "off", events = {} })
				assert.is_true(px:input(ROWS[1000]), "the boot is over: Control4 was told ON at an earlier boot")
				assert.same({ "ON", "INPUT_CHANGED" }, names_sent())
				assert.same({ INPUT = 1000 }, sent[2][2], "and the input the cancelled hold held is gone")
			end)

			it("an ON told afterwards lifts it too (a fresh Control4 ON while the projector is still up), and "
				.. "sends nothing of the cancelled boot's held input", function()
				local px = world({ ready = true })
				boot_held(px)
				px:input(ROWS[1001])
				report_at = nil
				px:state("ON", "ON", CANCELLED)
				assert.is_false(px:input(ROWS[1000]))
				assert.is_true(px:state("ON", "ON", { reason = "ready", proxy = "ON", events = {} }))
				assert.same({ { "ON", {} } }, sent, "the input held when the hold was cancelled is gone")
				assert.is_true(px:input(ROWS[1000]))
				assert.same({ "ON", "INPUT_CHANGED" }, names_sent())
				assert.same({ INPUT = 1000 }, sent[2][2])
			end)
		end)

		it("an ON the proxy had told before (so it is not sent twice) lifts a cancelled boot's latch as well", function()
			local px = world({ ready = true })
			assert.is_true(px:power(true))
			boot_held(px)
			report_at = nil
			px:state("ON", "ON", CANCELLED)
			assert.is_false(px:input(ROWS[1000]))
			assert.is_false(px:state("ON", "ON", { reason = "ready", proxy = "ON", events = {} }))
			assert.is_true(px:input(ROWS[1000]))
			assert.same({ "ON", "INPUT_CHANGED" }, names_sent())
		end)

		describe("dropped on leaving BOOTING and ON (TR4)", function()
			for _, new in ipairs({ "WAKING", "OFF", "UNREACHABLE", "SHUTTING_DOWN", "UNKNOWN" }) do
				it("a held input does not survive " .. new, function()
					local px = world({ ready = true })
					boot_held(px)
					px:input(ROWS[1001])
					report_at = nil
					px:state(new, "BOOTING", { reason = "x", events = {}, proxy = new == "OFF" and "OFF" or nil })
					sent = {}
					-- the next boot's ON goes with nothing stale behind it
					px:state("BOOTING", new, { reason = "up", events = {}, proxy = "ON" })
					assert.same({ "ON" }, names_sent())
				end)
			end

			it("staying in BOOTING and ON keeps it", function()
				local px = world({ ready = true })
				boot_held(px)
				px:input(ROWS[1001])
				px:state("ON", "BOOTING", { reason = "ready", events = { 1 } })
				px:state("ON", "ON", { reason = "will_wake", events = {} })
				release(px)
				assert.same({ "ON", "INPUT_CHANGED" }, names_sent())
			end)

			it("the legacy call (no why) drops it on the same states", function()
				local px = world({ ready = true })
				boot_held(px)
				px:input(ROWS[1001])
				report_at = nil
				px:state("UNREACHABLE")
				assert.is_true(px:state("ON"))
				assert.same({ "ON" }, names_sent())
			end)
		end)

		-- AC7 and PTA2 with a hold: the trace pairs every notification with the evidence before it, and
		-- an INPUT_CHANGED of a boot comes after that boot's ON (TR4).
		it("pairs ON and INPUT_CHANGED with their evidence over two boots, one released and one cancelled", function()
			local px = world({ ready = true })
			local trace = {}
			local real_send = px.send_fn
			px.send_fn = function(cmd, params)
				trace[#trace + 1] = { "notify", cmd, params }
				real_send(cmd, params)
			end
			local function evidence(kind, fn)
				trace[#trace + 1] = { "evidence", kind }
				fn(px)
			end
			local day = {
				{ "silence", function(p) p:state("OFF", "ON", { reason = "silence", events = { 2 }, proxy = "OFF" }) end },
				{ "wol", function(p) p:state("WAKING", "OFF", { reason = "wake", events = {} }) end },
				{ "up", function(p)
					report_at = HOLDING
					p:state("BOOTING", "WAKING", { reason = "up", events = {} })
				end },
				{ "readback", function(p) p:input(ROWS[1001]) end },
				{ "released", function(p)
					report_at = nil
					p:state("ON", "ON", RELEASED)
				end },
				{ "readback", function(p) p:input(ROWS[1000]) end },
				{ "receipt", function(p) p:state("SHUTTING_DOWN", "ON", { reason = "off", events = {} }) end },
				{ "silence", function(p)
					p:state("OFF", "SHUTTING_DOWN", { reason = "silence", events = { 2 }, proxy = "OFF" })
				end },
				{ "wol", function(p) p:state("WAKING", "OFF", { reason = "wake", events = {} }) end },
				{ "up", function(p)
					report_at = HOLDING
					p:state("BOOTING", "WAKING", { reason = "up", events = {} })
				end },
				{ "readback", function(p) p:input(ROWS[1001]) end },
				{ "cancelled", function(p)
					report_at = nil
					p:state("BOOTING", "BOOTING", CANCELLED)
				end },
				{ "readback", function(p) p:input(ROWS[1002]) end },
				{ "receipt", function(p) p:state("SHUTTING_DOWN", "BOOTING", { reason = "off", events = {} }) end },
				{ "silence", function(p)
					p:state("OFF", "SHUTTING_DOWN", { reason = "silence", events = { 2 }, proxy = "OFF" })
				end },
			}
			for _, step in ipairs(day) do evidence(step[1], step[2]) end
			local NEEDS = { ON = { released = true }, OFF = { silence = true },
				INPUT_CHANGED = { readback = true, released = true } }
			local told_on = false
			for i, entry in ipairs(trace) do
				if entry[1] == "notify" then
					-- the evidence of one step may be followed by two notifications (the release's ON, then
					-- the input that waited for it): each is paired with the last evidence before it
					local j = i - 1
					while trace[j][1] ~= "evidence" do j = j - 1 end
					local before = trace[j]
					assert.is_true(NEEDS[entry[2]][before[2]] == true, entry[2] .. " after " .. before[2])
					if entry[2] == "ON" then told_on = true end
					if entry[2] == "OFF" then told_on = false end
					if entry[2] == "INPUT_CHANGED" then
						assert.is_true(told_on, "INPUT_CHANGED before its boot's ON (TR4)")
					end
				end
			end
			assert.same({ "OFF", "ON", "INPUT_CHANGED", "INPUT_CHANGED", "OFF" }, names_sent())
			assert.same({ INPUT = 1001 }, sent[3][2])
			assert.same({ INPUT = 1000 }, sent[4][2])
		end)
	end)

	-- V51, V52; av-compliance section 5.4; v1 section 4.16 as amended.
	describe("volume and mute with AUDIO_FRAME true", function()
		it("every command of the union: the audio table's names go to volume, the level and tone names are refused as "
			.. "steps only, the rest is as with the frame off", function()
			local seen_routed, seen_refused = 0, 0
			for _, name in ipairs(all_names()) do
				if name ~= "SET_INPUT" then
					local px = world({ audio = true, ready = true })
					px:command(name, {})
					if ROUTED[name] then
						seen_routed = seen_routed + 1
						assert.same({ ROUTED[name] }, calls, name)
						assert.same({}, records, name .. ": volume.lua writes the record, not the proxy")
					elseif IS_LEVEL_OR_TONE[name] then
						seen_refused = seen_refused + 1
						assert.same({}, calls, name)
						assert.equal(1, #records, name)
						assert.same({ cmd = "unsupported", what = name, result = "refused", reason = "steps_only", from = "proxy",
							at = records[1].at }, records[1], name)
					else
						local want_calls, want_texts = expected(name)
						if name == "OFF" then
							-- the one command outside the audio table that reaches volume: it ends a ramp first (ARA1)
							table.insert(want_calls, 1, { "volume:halt", "off" })
						end
						assert.same(want_calls, calls, name)
						assert.same(want_texts, texts_of(records), name)
					end
					assert.same({}, sent, name .. ": a command never notifies the proxy")
				end
			end
			assert.equal(10, seen_routed)
			assert.equal(#LEVEL_OR_TONE, seen_refused)
		end)

		it("the level and tone names are all among the documented ones, and the routed ones too", function()
			local known = {}
			for _, n in ipairs(all_names()) do known[n] = true end
			for _, n in ipairs(LEVEL_OR_TONE) do assert.is_true(known[n], n) end
			for n in pairs(ROUTED) do assert.is_true(known[n], n) end
		end)

		it("returns what it did", function()
			local px = world({ audio = true, ready = true })
			assert.equal("volume", px:command("PULSE_VOL_UP", {}))
			assert.equal("hold", px:command("START_VOL_DOWN", {}))
			assert.equal("release", px:command("STOP_VOL_DOWN", {}))
			assert.equal("mute", px:command("MUTE_TOGGLE", {}))
			assert.equal("refused", px:command("SET_VOLUME_LEVEL", { LEVEL = 30 }))
		end)

		it("a volume or mute command carries its output; one that is no audio output carries none", function()
			local cases = {
				{ { OutputBindingID = 4001 }, 4001 }, { { OutputBindingID = "4001" }, 4001 },
				{ { ["Output Binding ID"] = 4000 }, 4000 },
				{ { OUTPUT = 4002 }, 4002 }, { { output = "4999" }, 4999 }, { { OutputID = 4001 }, 4001 },
				{ { OutputBindingID = 2000 }, nil }, { { OutputBindingID = 5000 }, nil }, { { OutputBindingID = 3999 }, nil },
				{ { OutputBindingID = "abc" }, nil }, { { OutputBindingID = 4000.5 }, nil }, { {}, nil },
				{ { INPUT = 4001 }, nil },
			}
			for i, case in ipairs(cases) do
				local px = world({ audio = true, ready = true })
				px:command("MUTE_ON", case[1])
				assert.same({ { "volume:mute", "On", "proxy", case[2] } }, calls, "case " .. i)
			end
			local px = world({ audio = true, ready = true })
			px:command("MUTE_ON", nil)
			assert.same({ { "volume:mute", "On", "proxy", nil } }, calls)
		end)

		it("volume's own refusals are its own: the proxy routes even while the projector is off", function()
			local px = world({ audio = true, ready = false, takes = false })
			px:command("PULSE_VOL_UP", {})
			px:command("MUTE_OFF", {})
			assert.same({ ROUTED.PULSE_VOL_UP, ROUTED.MUTE_OFF }, calls)
			assert.same({}, records)
		end)

		it("a name of the volume family that no page lists ends unsupported, never routed", function()
			local px = world({ audio = true, ready = true })
			for _, name in ipairs({ "SET_VOL_DOWN", "MUTE_SIDEWAYS", "START_VOL_SIDEWAYS", "PULSE_VOL_UPWARDS" }) do
				assert.equal("unsupported", px:command(name, {}))
			end
			assert.same({}, calls)
			assert.same({ unsupported("SET_VOL_DOWN"),
				unsupported("MUTE_SIDEWAYS"),
				unsupported("START_VOL_SIDEWAYS"),
				unsupported("PULSE_VOL_UPWARDS") }, texts_of(records))
		end)

		it("the frame is read when a command arrives: the same proxy refuses with it off and routes with it on", function()
			local px = world({ audio = false, ready = true })
			px:command("PULSE_VOL_UP", {})
			assert.same({}, calls)
			assert.equal("volume", records[1].reason)
			px.config.AUDIO_FRAME = true
			px:command("PULSE_VOL_UP", {})
			assert.same({ ROUTED.PULSE_VOL_UP }, calls)
			assert.equal(1, #records)
			px.config.AUDIO_FRAME = false
			px:command("MUTE_ON", {})
			assert.equal(2, #records)
		end)

		it("with AUDIO_FRAME false a volume object is never called, whatever the command, an OFF included", function()
			local px = world({ audio = false, ready = true })
			for name in pairs(ROUTED) do px:command(name, { OutputBindingID = 4000 }) end
			for _, name in ipairs(LEVEL_OR_TONE) do px:command(name, {}) end
			for _, name in ipairs(all_names()) do px:command(name, { OutputBindingID = 4000, INPUT = 1000 }) end
			px:command("PASSTHROUGH", { PASSTHROUGH_COMMAND = "OFF" })
			assert.is_true(#calls > 0, "the commands that are not volume's still reach their modules")
			for _, c in ipairs(calls) do assert.is_nil(tostring(c[1]):match("^volume:"), c[1]) end
		end)

		it("the level and tone names are refused steps only whatever the power state: nothing about the refusal "
			.. "depends on the projector, and section 10.6 has one text for it", function()
			for _, state in ipairs({ { ready = true }, { ready = false }, { ready = false, takes = false },
				{ ready = false, no_state = true } }) do
				state.audio = true
				local px = world(state)
				for _, name in ipairs(LEVEL_OR_TONE) do
					assert.equal("refused", px:command(name, { LEVEL = 30 }), name)
				end
				assert.same({}, calls, "nothing reaches volume.lua, which would answer projector_off")
				assert.equal(#LEVEL_OR_TONE, #records)
				for _, r in ipairs(records) do
					assert.equal("steps_only", r.reason)
				end
			end
		end)

		describe("the default config is projector.config (what production runs until driver.lua passes one)", function()
			local config = require("projector.config")
			local function bare()
				local list = {}
				local px = proxy.new({
					log = capture_log(), send = function() end, power = {}, volume = {
						step = function(_, dir, from) list[#list + 1] = { "volume:step", dir, from } end,
					},
					on_outcome = function(r) list[#list + 1] = r end, epoch = function() return 0 end,
				})
				return px, list
			end

			it("is the module's own table, and ships with the audio frame off: a volume step is refused volume", function()
				lines = {}
				local px, list = bare()
				assert.equal(config, px.config)
				assert.is_false(config.AUDIO_FRAME, "the audio gate ships closed (V51)")
				assert.equal("refused", px:command("PULSE_VOL_UP", {}))
				assert.equal(1, #list)
				assert.equal("unsupported", list[1].cmd)
				assert.equal("volume", list[1].reason)
			end)

			it("is read when a command arrives: the audio frame of projector.config routes the same proxy", function()
				lines = {}
				local px, list = bare()
				local saved = config.AUDIO_FRAME
				config.AUDIO_FRAME = true
				local ok, err = pcall(function()
					assert.equal("volume", px:command("PULSE_VOL_UP", {}))
				end)
				config.AUDIO_FRAME = saved
				assert.is_true(ok, err)
				assert.same({ { "volume:step", "up", "proxy" } }, list)
				assert.is_false(config.AUDIO_FRAME)
			end)
		end)

		describe("a Control4 OFF ends a running volume run first (ARA1, AR section 5.4)", function()
			it("calls volume:halt with \"off\" before power:request_off", function()
				local px = world({ audio = true, ready = true })
				assert.equal("power", px:command("OFF", {}))
				assert.same({ { "volume:halt", "off" }, { "power:request_off", { from = "proxy" } } }, calls)
				assert.same({}, records, "volume.lua writes the run's record, not the proxy")
				assert.same({}, sent, "a command never notifies the proxy")
			end)

			it("logs when a run was ended, and says nothing of it when none ran", function()
				local px = world({ audio = true, ready = true, halt_returns = true })
				px:command("OFF", {})
				assert.is_true(logged("debug", "OFF ended a volume run"))
				px = world({ audio = true, ready = true, halt_returns = false })
				px:command("OFF", {})
				assert.is_false(logged("debug", "OFF ended a volume run"))
			end)

			it("halts for the OFF a PASSTHROUGH carries, too, and never for an ON", function()
				local px = world({ audio = true, ready = true })
				px:command("PASSTHROUGH", { PASSTHROUGH_COMMAND = "OFF" })
				assert.same({ { "volume:halt", "off" }, { "power:request_off", { from = "proxy" } } }, calls)
				calls = {}
				px:command("ON", {})
				px:command("SET_INPUT", { INPUT = 1000 })
				px:command("UP", {})
				for _, c in ipairs(calls) do assert.is_nil(tostring(c[1]):match("^volume:"), c[1]) end
			end)

			it("is logged and goes on to the OFF when volume has no halt, no volume object, or one that raises", function()
				local px = world({ audio = true, ready = true, no_halt = true })
				px:command("OFF", {})
				assert.same({ { "power:request_off", { from = "proxy" } } }, calls)
				assert.is_true(logged("error", "volume:halt is not available"))
				px = world({ audio = true, ready = true, no_volume = true })
				px:command("OFF", {})
				assert.same({ { "power:request_off", { from = "proxy" } } }, calls)
				assert.is_true(logged("error", "volume:halt is not available"))
				local raising, _, volume = world({ audio = true, ready = true })
				volume.halt = function() error("boom") end
				assert.equal("power", raising:command("OFF", {}))
				assert.same({ { "power:request_off", { from = "proxy" } } }, calls)
				assert.is_true(logged("error", "boom"))
			end)

			it("is not asked with the audio frame off, even by a volume object that has halt", function()
				local px = world({ audio = false, ready = true, halt_returns = true })
				px:command("OFF", {})
				assert.same({ { "power:request_off", { from = "proxy" } } }, calls)
				assert.is_false(logged("error", "volume"))
			end)
		end)

		describe("K19: the parameters of an audio command are logged", function()
			it("the names of the parameters and the output parameter as it came, accepted or not", function()
				local px = world({ audio = true, ready = true })
				px:command("MUTE_ON", { ["Output Binding ID"] = 4001, LEVEL = "SECRET-LEVEL" })
				assert.is_true(logged("debug", "MUTE_ON parameters: LEVEL, Output Binding ID; output parameter: 4001"))
				px:command("MUTE_TOGGLE", { OUTPUT = 2000 })
				assert.is_true(logged("debug", "MUTE_TOGGLE parameters: OUTPUT; output parameter: 2000"),
					"a video output id is logged too, though the mute is sent with none")
				assert.same({ "volume:mute", "Toggle", "proxy", nil }, calls[2])
				px:command("PULSE_VOL_UP", {})
				px:command("START_VOL_DOWN", nil)
				px:command("STOP_VOL_DOWN", { OutputBindingID = "4000" })
				assert.is_true(logged("debug", "PULSE_VOL_UP parameters: ; output parameter: none"))
				assert.is_true(logged("debug", "START_VOL_DOWN parameters: ; output parameter: none"))
				assert.is_true(logged("debug", "STOP_VOL_DOWN parameters: OutputBindingID; output parameter: 4000"))
				for _, line in ipairs(lines) do
					assert.is_nil(line:find("SECRET-LEVEL", 1, true), "only the output parameter's value is logged: " .. line)
				end
			end)

			it("cuts a long output parameter, and never fails on one that is no number", function()
				local px = world({ audio = true, ready = true })
				px:command("MUTE_OFF", { OUTPUT = string.rep("x", 100) })
				assert.is_true(logged("debug", "output parameter: " .. string.rep("x", 32)))
				assert.is_false(logged("debug", string.rep("x", 33)))
				px:command("MUTE_OFF", { OUTPUT = { 1 } })
				assert.same({ "volume:mute", "Off", "proxy", nil }, calls[2])
			end)

			it("is written only for the commands volume takes, and only with the audio frame on", function()
				local px = world({ audio = false, ready = true })
				px:command("MUTE_ON", { OutputBindingID = 4000 })
				px:command("PULSE_VOL_UP", {})
				assert.is_false(logged("debug", "parameters:"))
				px = world({ audio = true, ready = true })
				px:command("SET_VOLUME_LEVEL", { OutputBindingID = 4000 })
				px:command("UP", { OutputBindingID = 4000 })
				assert.is_false(logged("debug", "output parameter"))
			end)
		end)

		it("a texts phrase for steps_only is in texts.REASONS and says steps only (pending texts_reasons.lua)", function()
			local phrase = texts.REASONS.steps_only
			if phrase == nil then
				pending("texts_reasons.lua has no steps_only phrase yet (agent P10): the reason key proxy.lua emits")
			else
				assert.matches("only volume steps", phrase)
				local px = world({ audio = true, ready = true })
				px:command("SET_VOLUME_LEVEL", { LEVEL = 30 })
				assert.matches("only volume steps", texts.last_action(records[1]))
			end
		end)

		describe("a volume object that is missing or raises: logged, the proxy goes on, no notification", function()
			it("missing", function()
				local px = world({ audio = true, ready = true, no_volume = true })
				assert.equal("volume", px:command("PULSE_VOL_UP", {}))
				assert.equal("mute", px:command("MUTE_ON", {}))
				assert.is_true(logged("error", "volume:step is not available"))
				assert.is_true(logged("error", "volume:mute is not available"))
				assert.same({}, sent)
				assert.same({}, records)
				assert.equal("up", px:command("UP", {}) == "key" and "up")
			end)

			it("raising", function()
				local px, _, volume = world({ audio = true, ready = true })
				volume.step = function() error("boom") end
				volume.mute = function() error("bang") end
				px:command("PULSE_VOL_DOWN", {})
				px:command("MUTE_TOGGLE", {})
				px:command("UP", {})
				assert.is_true(logged("error", "boom"))
				assert.is_true(logged("error", "bang"))
				assert.same({ { "keys:press", "up", "proxy" } }, calls)
			end)
		end)
	end)

	-- ARA2, A91 (v1 section 1.3, section 6.5): MUTE_CHANGED { output, MUTE }, and only that notification is
	-- added; volume.lua calls on_mute only after a discrete mute was written and read back equal.
	describe("MUTE_CHANGED (V52, ARA2)", function()
		it("sends { output, MUTE } with the output id, else 4000", function()
			local px = world({ audio = true })
			assert.is_true(px:mute_changed(true, 4001))
			assert.is_true(px:mute_changed(false, 4001))
			assert.is_true(px:mute_changed(true))
			assert.is_true(px:mute_changed(false, nil))
			assert.same({ { "MUTE_CHANGED", { output = 4001, MUTE = true } },
				{ "MUTE_CHANGED", { output = 4001, MUTE = false } },
				{ "MUTE_CHANGED", { output = 4000, MUTE = true } },
				{ "MUTE_CHANGED", { output = 4000, MUTE = false } } }, sent)
		end)

		it("an output that is not an audio output is 4000; a number in a string is read", function()
			local px = world({ audio = true })
			for _, out in ipairs({ 2000, 3000, 5000, "abc", 4000.5, -1, 0, true }) do
				px:mute_changed(true, out)
			end
			px:mute_changed(true, "4002")
			for i = 1, 8 do assert.same({ output = 4000, MUTE = true }, sent[i][2], i) end
			assert.same({ output = 4002, MUTE = true }, sent[9][2])
		end)

		it("is not deduplicated: Control4 is told after each command (A91)", function()
			local px = world({ audio = true })
			px:mute_changed(true, 4000)
			px:mute_changed(true, 4000)
			assert.same({ "MUTE_CHANGED", "MUTE_CHANGED" }, names_sent())
		end)

		it("is never sent with AUDIO_FRAME false", function()
			local px = world({ audio = false })
			assert.is_false(px:mute_changed(true, 4000))
			assert.is_false(px:mute_changed(false))
			assert.same({}, sent)
		end)

		it("follows volume's on_mute exactly: a discrete write read back equal, never the toggle or a mismatch", function()
			local px, _, volume = world({ audio = true, ready = true })
			-- volume.lua of section 4.25 as the driver wires it: on_mute = fn(muted, output)
			local function on_mute(muted, output) px:mute_changed(muted, output) end
			local readback_equal = true
			volume.mute = function(_, state, from, output)
				calls[#calls + 1] = { "volume:mute", state, from, output }
				if (state == "On" or state == "Off") and readback_equal then on_mute(state == "On", output) end
			end
			px:command("MUTE_ON", { OutputBindingID = 4001 })
			px:command("MUTE_OFF", {})
			px:command("MUTE_TOGGLE", { OutputBindingID = 4000 })
			readback_equal = false
			px:command("MUTE_ON", {})
			assert.same({ { "MUTE_CHANGED", { output = 4001, MUTE = true } },
				{ "MUTE_CHANGED", { output = 4000, MUTE = false } } }, sent)
			assert.equal(4, #calls)
		end)

		it("is the only notification added: no command sends one of its own, VOLUME_LEVEL_CHANGED never", function()
			local px = world({ audio = true, ready = true })
			for _, name in ipairs(all_names()) do
				px:command(name, { INPUT = 1000, LEVEL = 10, OutputBindingID = 4000 })
			end
			px:state("BOOTING")
			px:input(ROWS[1002])
			px:mute_changed(true, 4000)
			px:state("OFF")
			assert.same({ "ON", "INPUT_CHANGED", "MUTE_CHANGED", "OFF" }, names_sent())
		end)

		it("pairs with its evidence: a command that was routed, then a read-back, then the notification (ARA2)", function()
			local px, _, volume = world({ audio = true, ready = true })
			local trace = {}
			local real_send = px.send_fn
			px.send_fn = function(cmd, params)
				trace[#trace + 1] = { "notify", cmd }
				real_send(cmd, params)
			end
			volume.mute = function(_, state, _, output)
				trace[#trace + 1] = { "evidence", "write" }
				if state ~= "Toggle" then
					trace[#trace + 1] = { "evidence", "readback_equal" }
					px:mute_changed(state == "On", output)
				end
			end
			px:command("MUTE_TOGGLE", {})
			px:command("MUTE_ON", {})
			px:command("MUTE_OFF", {})
			for i, entry in ipairs(trace) do
				if entry[1] == "notify" then
					assert.equal("MUTE_CHANGED", entry[2])
					assert.same({ "evidence", "readback_equal" }, trace[i - 1])
				end
			end
			assert.equal(2, #sent)
		end)
	end)
end)
