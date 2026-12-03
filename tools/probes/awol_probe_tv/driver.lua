-- AWOL probe: display (awol_probe_tv.c4z and awol_probe_projector.c4z), the
-- throwaway packages for the Composer checks K4, K5, K6, K12 and K13 of
-- docs/v1-design.md section 11.5 (their steps: docs/edge-cases-control4.md
-- section 12; how the Windows session runs each: tools/probes/README.md).
-- Neither is the real driver (src/awol_projector) nor ever released:
-- tools/probes/build.sh packs them into build/probes/. This file is the same,
-- byte for byte, in tools/probes/awol_probe_tv/ and
-- tools/probes/awol_probe_projector/ (the build checks it), and their
-- driver.xml files differ only in the proxy and the names, so K12 compares
-- two drivers that differ in nothing else.
--
-- What it keeps, whatever is clicked:
-- - It controls nothing and contacts nothing: no network call at all. It
--   logs every call Director makes into it, ReceivedFromProxy above all,
--   with its parameters and times, and never answers a proxy command.
-- - It notifies the proxy (ON, OFF, INPUT_CHANGED) only when one of the K5
--   actions is clicked, and listens to room variables only after "K5 Watch
--   Room Variables" is clicked.
-- - Nothing persists (no PersistSetValue, no PersistData). OnDriverDestroyed
--   and OnDriverRemovedFromProject cancel every timer and drop every listener.
-- - Room and device names are printed as Director gives them; reports
--   replace them with the placeholders (docs/composer-remote.md, rule 4).
--
-- The log: "[AWOL probe display] <seq> <hh:mm:ss.mmm> +<s> <text>": a
-- sequence number (Composer may show print lines out of order [API
-- 9_helper/_14-print.md]), the controller's clock to the millisecond and the
-- seconds since the line before. Composer's Lua output pane shows only lines
-- that arrive while the device's Lua tab is open (docs/composer-remote.md,
-- rule 13), so the last 400 lines are kept in memory and the action "Print
-- Log (in 5 s)" prints them again.
--
-- Every Director call is documented; the page is cited beside it, as a path
-- under ~/c4-tools/reference/docs-driverworks-api/source/includes/ (PP =
-- ~/c4-tools/reference/docs-driverworks-proxyprotocol/source/includes/),
-- paraphrased, never quoted. Lua 5.1 only (LuaJIT with 5.1 semantics); no
-- Snap One code.

-- The entry points are globals Director calls by name.
-- luacheck: globals OnDriverInit OnDriverLateInit OnDriverDestroyed OnDriverRemovedFromProject
-- luacheck: globals ExecuteCommand OnPropertyChanged ReceivedFromProxy OnBindingChanged
-- luacheck: globals ReceivedFromNetwork OnConnectionStatusChanged OnNetworkBindingChanged
-- luacheck: globals OnWatchedVariableChanged

local TAG = "[AWOL probe display]"
local PROXY = 5001
-- driver.xml's AV connections (docs/v1-design.md 3.3, with 4001 for K13).
local INPUTS = { 1000, 1001, 1002, 1003, 3000, 3001, 3002, 3003 }
local OUTPUTS = { 4000, 4001, 7000 }
local BINDING_NAMES = {
	[1000] = "HDMI 1 video", [1001] = "HDMI 2 video", [1002] = "HDMI 3 video", [1003] = "AV In video",
	[3000] = "HDMI 1 audio", [3001] = "HDMI 2 audio", [3002] = "HDMI 3 audio", [3003] = "AV In audio",
	[4000] = "Optical Out", [4001] = "HDMI 2 eARC Out", [5001] = "proxy", [6001] = "Projector Network",
	[7000] = "Room Selection",
}
-- A room's variables are numbered from 1000 in the order of
-- 36_variable/_12-ListofRoomVariables.md (its example reads 1000, the
-- selected device, and 1019, In Navigation, by that order).
local ROOM_VARIABLES = {
	{ 1000, "Current_Selected_Device" }, { 1001, "Current_Audio_Device" }, { 1002, "Current_Video_Device" },
	{ 1007, "Current_Audio_Path" }, { 1009, "Current_Video_Audio_Path" }, { 1010, "Power_State" },
}
local HISTORY_MAX, LINE_MAX, PRINT_DELAY_MS = 400, 480, 5000

local history, seq, last_ms = {}, 0, nil
local life = 0 -- bumped on destroy: callbacks of an older life return at once
local late = false -- OnDriverLateInit has run: UpdateProperty and SetTimer are allowed

-- Helpers ------------------------------------------------------------------------

-- A Director call under pcall: true and its results, or false and the error;
-- C4.X(C4, ...) is C4:X(...).
local function call(method, ...)
	local fn = C4 and C4[method]
	if type(fn) ~= "function" then
		return false, "C4:" .. method .. " is not available"
	end
	return pcall(fn, C4, ...)
end

-- Milliseconds since the epoch [34_timer/_2-GetTime.md, from 3.2.3], else os.time.
local function now()
	local ok, t = call("GetTime")
	return (ok and type(t) == "number") and t or os.time() * 1000
end

local function clock(ms)
	return os.date("%H:%M:%S", math.floor(ms / 1000)) .. string.format(".%03d", math.floor(ms % 1000))
end

local function escape(text)
	return (tostring(text):gsub('[%c"\\\128-\255]', function(c)
		local named = { ["\r"] = "\\r", ["\n"] = "\\n", ['"'] = '\\"', ["\\"] = "\\\\" }
		return named[c] or string.format("\\%03d", c:byte())
	end))
end

local function sorted_keys(t)
	local keys = {}
	for k in pairs(t) do
		keys[#keys + 1] = k
	end
	table.sort(keys, function(a, b)
		if type(a) ~= type(b) then
			return type(a) < type(b)
		elseif type(a) == "number" or type(a) == "string" then
			return a < b
		end
		return tostring(a) < tostring(b)
	end)
	return keys
end

-- A value as text: strings quoted (so their type shows), tables inline, sorted.
local function show(value, depth)
	depth = depth or 0
	if type(value) == "string" then
		return '"' .. escape(value) .. '"'
	elseif type(value) ~= "table" then
		return tostring(value)
	elseif depth >= 4 then
		return "{...}"
	end
	local parts = {}
	for _, k in ipairs(sorted_keys(value)) do
		parts[#parts + 1] = (type(k) == "string" and k or ("[" .. tostring(k) .. "]")) .. "=" .. show(value[k], depth + 1)
	end
	return "{" .. table.concat(parts, ", ") .. "}"
end

local function outcome(ok, ...)
	if not ok then
		return "error " .. tostring((...))
	end
	local values = {}
	for i = 1, select("#", ...) do
		values[i] = show((select(i, ...)))
	end
	return "returned " .. (#values > 0 and table.concat(values, ", ") or "nothing")
end

local function emit(text)
	text = tostring(text)
	local pieces = math.max(1, math.ceil(#text / LINE_MAX))
	for i = 1, pieces do
		local piece = text:sub((i - 1) * LINE_MAX + 1, i * LINE_MAX)
		piece = pieces > 1 and string.format("(%d/%d) %s", i, pieces, piece) or piece
		seq = seq + 1
		local ms = now()
		local line = string.format("%s %d %s +%.3f %s", TAG, seq, clock(ms), last_ms and (ms - last_ms) / 1000 or 0, piece)
		last_ms = ms
		history[#history + 1] = line
		if #history > HISTORY_MAX then
			table.remove(history, 1)
		end
		print(line) -- [9_helper/_14-print.md]
	end
end

local function say(fmt, ...)
	local ok, text = pcall(string.format, fmt, ...)
	emit(ok and text or tostring(fmt))
end

-- [24_properties/_5-UpdateProperty.md: not before OnDriverLateInit]
local function prop(name, value)
	if late then
		call("UpdateProperty", name, tostring(value))
	end
end

-- The Last Result row, and a RESULT line.
local function report(text)
	emit("RESULT " .. tostring(text))
	prop("Last Result", text)
end

local function guarded(name, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		say("ERROR in %s: %s", name, tostring(err))
	end
end

local function binding_text(id)
	local name = BINDING_NAMES[tonumber(id)]
	return tostring(id) .. (name and (" (" .. name .. ")") or "")
end

-- Timers [34_timer/_1-SetTimer.md: one-shot, delay above 0, a handle with
-- :Cancel(), not before late init]; a timer of an older life does nothing.
local timers = {}

local function after(ms, fn)
	local my_life, handle = life, nil
	handle = C4:SetTimer(math.max(1, math.floor(ms)), function()
		if handle then
			timers[handle] = nil
		end
		if my_life == life then
			guarded("a timer", fn)
		end
	end)
	if handle then
		timers[handle] = true
	end
	return handle
end

-- The proxy, its device and its room -------------------------------------------

-- [25_proxy/_1-GetProxyDevices.md]
local function proxy_device()
	local ok, id = call("GetProxyDevices")
	return ok and tonumber(id) or nil
end

-- [22_miscellaneous/_33-RoomGetID.md]
local function room_id()
	local ok, id = call("RoomGetId")
	return ok and tonumber(id) or nil
end

-- The proxy this package declares, from its own driver.xml
-- [22_miscellaneous/_13-GetDriverConfigInfo.md: a root-level tag's inner XML].
local function proxy_kind()
	local ok, xml = call("GetDriverConfigInfo", "proxies")
	return ok and tostring(xml):match(">%s*([%w_]+)%s*</proxy>") or "unknown"
end

-- K5: notifications, only from the actions [25_proxy/_6-SendToProxy.md, NOTIFY
-- said explicitly; PP 29_tv_protocol_notifications/_9-ON.md, _8-OFF.md,
-- _5-INPUTCHANGED.md; PP 17_projector_protocol_notifications/ has the same three].
local function notify(command, params)
	report("K5 " .. command .. " " .. show(params) .. " to the proxy: "
		.. outcome(call("SendToProxy", PROXY, command, params, "NOTIFY")) .. "; read the room and the Navigator")
end

-- K5: listeners on the room's variables [36_variable/_10-RegisterVariableListener.md:
-- the callback comes at once with the value; _11-UnregisterVariableListener.md].
local watched = {} -- { room, variable } pairs this life registered

local function rooms_to_watch()
	local rooms, own = {}, room_id()
	if own then
		rooms[#rooms + 1] = own
	end
	local second = tonumber(tostring(Properties["Second Room ID"] or ""):match("^%s*(%d+)%s*$"))
	if second and second ~= own then
		rooms[#rooms + 1] = second
	end
	return rooms
end

local function watch()
	local rooms, added, failed = rooms_to_watch(), 0, 0
	if #rooms == 0 then
		return report("K5 refused: RoomGetId gave no room and Second Room ID is empty")
	end
	for _, room in ipairs(rooms) do
		for _, v in ipairs(ROOM_VARIABLES) do
			local key = room .. "/" .. v[1]
			if not watched[key] then
				local ok, err = call("RegisterVariableListener", room, v[1])
				if ok then
					watched[key], added = { room, v[1] }, added + 1
				else
					failed = failed + 1
					say("K5 RegisterVariableListener(%d, %d) %s: error %s", room, v[1], v[2], tostring(err))
				end
			end
		end
	end
	report(string.format("K5 watching room(s) %s: %d listener(s) added, %d failed", table.concat(rooms, " and "), added,
		failed))
end

local function unwatch()
	local removed = 0
	for key, pair in pairs(watched) do
		watched[key] = nil
		if call("UnregisterVariableListener", pair[1], pair[2]) then
			removed = removed + 1
		end
	end
	return removed
end

local function variable_name(id)
	for _, v in ipairs(ROOM_VARIABLES) do
		if v[1] == tonumber(id) then
			return v[2]
		end
	end
	return "?"
end

-- The log and the state ----------------------------------------------------------

local function print_log()
	report("printing the kept lines in " .. PRINT_DELAY_MS / 1000 .. " s: open the Lua tab now")
	after(PRINT_DELAY_MS, function()
		print(string.format("%s ===== %d kept line(s), oldest first =====", TAG, #history))
		for _, line in ipairs(history) do
			print(line)
		end
		print(TAG .. " ===== end of the kept lines =====")
	end)
end

local function clear_log()
	for i = #history, 1, -1 do
		history[i] = nil
	end
	report("log cleared")
end

local proxy_messages, proxy_last = 0, nil

-- [5_director_command/_2-GetVersionInfo.md; 22_miscellaneous/_11-GetDeviceID.md,
-- _13.5-GetDriverFileName.md (3.3.0); 32_serial_network_device/_4-GetBoundProviderDevice.md
-- and _3-GetBoundConsumerDevices.md, asked of the proxy's device and of 0 (this device);
-- _2-GetBindingAddress.md]
local function show_state()
	local vok, info = call("GetVersionInfo")
	local proxy = proxy_device()
	say("state: %s, proxy %s; Director %s; device %s, proxy device %s, room %s", outcome(call("GetDriverFileName")),
		proxy_kind(), (vok and type(info) == "table") and tostring(info.version) or outcome(vok, info),
		outcome(call("GetDeviceID")), tostring(proxy), tostring(room_id()))
	for _, b in ipairs(INPUTS) do
		say("state: input %s: provider %s (proxy device), %s (device 0)", binding_text(b),
			outcome(call("GetBoundProviderDevice", proxy or 0, b)), outcome(call("GetBoundProviderDevice", 0, b)))
	end
	for _, b in ipairs(OUTPUTS) do
		say("state: output %s: consumers %s (proxy device), %s (device 0)", binding_text(b),
			outcome(call("GetBoundConsumerDevices", proxy or 0, b)), outcome(call("GetBoundConsumerDevices", 0, b)))
	end
	local listeners = 0
	for _ in pairs(watched) do
		listeners = listeners + 1
	end
	say("state: 6001 address %s; %d proxy message(s) so far; %d room listener(s); %d kept line(s)",
		outcome(call("GetBindingAddress", 6001)), proxy_messages, listeners, #history)
	report("state printed; Print Log to read it")
end

local ACTIONS = {
	PRINT_LOG = print_log,
	CLEAR_LOG = clear_log,
	SHOW_STATE = show_state,
	K5_ON = function()
		notify("ON", {})
	end,
	K5_OFF = function()
		notify("OFF", {})
	end,
	K5_INPUT_1000 = function()
		notify("INPUT_CHANGED", { INPUT = 1000 })
	end,
	K5_INPUT_1001 = function()
		notify("INPUT_CHANGED", { INPUT = 1001 })
	end,
	K5_WATCH = watch,
	K5_UNWATCH = function()
		report("K5 " .. unwatch() .. " room listener(s) removed")
	end,
}

-- Releases everything this life holds; sends nothing to anyone.
local function release(why)
	local pending = 0
	for _ in pairs(timers) do
		pending = pending + 1
	end
	life = life + 1
	for handle in pairs(timers) do
		timers[handle] = nil
		pcall(function()
			handle:Cancel()
		end)
	end
	say("%s: %d timer(s) cancelled, %d room listener(s) removed", why, pending, unwatch())
end

-- Entry points ------------------------------------------------------------------

-- [22_miscellaneous/_25-OnDriverInit.md]. Release-style: the Lua command window
-- stays locked [22_miscellaneous/_2-AllowExecute.md, safe in OnDriverInit].
function OnDriverInit(dit)
	guarded("OnDriverInit", function()
		say("OnDriverInit %s", tostring(dit))
		call("AllowExecute", false)
	end)
end

-- [22_miscellaneous/_25.1-OnDriverLateInit.md]: reads and logs only.
function OnDriverLateInit(dit)
	guarded("OnDriverLateInit", function()
		late = true
		local ok, file = call("GetDriverFileName")
		local vok, version = call("GetDriverConfigInfo", "version")
		say("OnDriverLateInit %s; %s with the %s proxy; proxy device %s; room %s; nothing is sent until an action"
			.. " is clicked", tostring(dit), ok and tostring(file) or "?", proxy_kind(), tostring(proxy_device()),
			tostring(room_id()))
		prop("Probe", (ok and tostring(file) or "?") .. " version " .. (vok and tostring(version) or "?") .. ", the "
			.. proxy_kind() .. " proxy: checks K4 K5 K6 K12 K13; delete it after the session")
		prop("Last Result", "")
	end)
end

-- [22_miscellaneous/_24-OnDriverDestroyed.md]
function OnDriverDestroyed(dit)
	guarded("OnDriverDestroyed", release, "OnDriverDestroyed " .. tostring(dit))
end

-- [22_miscellaneous/_26-OnDriverRemovedFromProject.md]: no final command to anyone.
function OnDriverRemovedFromProject()
	guarded("OnDriverRemovedFromProject", release, "OnDriverRemovedFromProject")
end

-- K4: every proxy command, with its parameters (types show: strings quoted)
-- and the gap since the proxy's previous one; never answered
-- [25_proxy/_5-ReceivedFromProxy.md; the commands: PP 28_tv_proxy_commands/,
-- PP 18_projector_proxy_commands/].
function ReceivedFromProxy(id, command, params)
	guarded("ReceivedFromProxy", function()
		proxy_messages = proxy_messages + 1
		local t = now()
		local gap = proxy_last and ("+" .. math.floor(t - proxy_last) .. " ms after the previous one") or "the first"
		proxy_last = t
		say("ReceivedFromProxy #%d binding=%s cmd=%s %s (%s)", proxy_messages, binding_text(id), tostring(command),
			show(params), gap)
	end)
end

-- [5_director_command/_1-ExecuteCommand.md: an action arrives as LUA_ACTION]
function ExecuteCommand(command, params)
	guarded("ExecuteCommand", function()
		say("ExecuteCommand %s %s", tostring(command), show(params))
		local action = command == "LUA_ACTION" and type(params) == "table" and ACTIONS[params.ACTION]
		if action then
			action()
		elseif command == "LUA_ACTION" then
			say("no such action")
		end
	end)
end

-- [36_variable/_9-OnWatchedVariableChanged.md]
function OnWatchedVariableChanged(device, variable, value)
	guarded("OnWatchedVariableChanged", function()
		say("OnWatchedVariableChanged room %s variable %s (%s) = %s", tostring(device), tostring(variable),
			variable_name(variable), show(value))
	end)
end

-- [24_properties/_3-OnPropertyChanged.md]
function OnPropertyChanged(name)
	guarded("OnPropertyChanged", function()
		say("OnPropertyChanged %s = %s", tostring(name), show(Properties[name]))
	end)
end

-- [22_miscellaneous/_23-OnBindingChanged.md]: control bindings only (none
-- here), so not expected for the AV and room bindings; logged if it comes.
function OnBindingChanged(id, class, bound, other_device, other_binding)
	guarded("OnBindingChanged", function()
		say("OnBindingChanged binding=%s class=%s bound=%s other device %s binding %s", binding_text(id),
			tostring(class), tostring(bound), tostring(other_device), tostring(other_binding))
	end)
end

-- 6001 is declared as the real driver's (docs/v1-design.md 3.3); nothing uses
-- it, these only log [32_serial_network_device/_28-OnNetworkBindingChanged.md,
-- _27-OnConnectionStatusChanged.md, _15-ReceivedFromNetwork.md].
function OnNetworkBindingChanged(id, bound)
	guarded("OnNetworkBindingChanged", function()
		say("OnNetworkBindingChanged binding=%s bound=%s", binding_text(id), tostring(bound))
	end)
end

function OnConnectionStatusChanged(id, port, status)
	guarded("OnConnectionStatusChanged", function()
		say("OnConnectionStatusChanged binding=%s port=%s status=%s", binding_text(id), tostring(port), tostring(status))
	end)
end

function ReceivedFromNetwork(id, port, data)
	guarded("ReceivedFromNetwork", function()
		say('ReceivedFromNetwork binding=%s port=%s "%s"', binding_text(id), tostring(port), escape(data))
	end)
end
