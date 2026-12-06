-- AWOL probe: display (the Lua of awol_probe_tv.c4z and of every display probe
-- built from it: awol_probe_projector, awol_probe_fallback, awol_probe_icons,
-- awol_probe_powerdelay and awol_probe_avswitch), the throwaway packages for
-- the Composer checks K3, K4, K5, K6, K8, K12, K13, K19, AFK1 and PTK1 of
-- docs/v1-design.md section 11.5 (their steps: docs/edge-cases-control4.md
-- section 12, docs/address-follow-design.md section 13, docs/power-timing-design.md
-- section 10.9, docs/av-compliance-review.md section 10; how the Windows
-- session runs each: tools/probes/README.md). None is the real driver
-- (src/awol_ltv3500) nor ever released: tools/probes/build.sh packs them
-- into build/probes/. This is the only driver.lua of the display probes: the
-- builder copies it into each package, so two display probes differ in their
-- driver.xml delta (V64) and in nothing else.
--
-- What it keeps, whatever is clicked:
-- - It never contacts the projector or any other device on the LAN: no
--   network call at all (6001 is only ever written, read and cleared, never
--   connected). The only messages it sends are to its own driver's other
--   devices (AFK1: the ids the lookups return for its own file name, and a
--   GetDevices entry only when its driverFileName is that file's; never a list
--   longer than a probe can have) and to its own proxy (the notifications of
--   K5, K19 and PTK1).
-- - It notifies the proxy only when a K5 action is clicked, when a mute echo
--   was turned on (K19) or when its ON Answer Delay property is not "Never
--   answer" (PTK1); the default is the silent display K4 needs. It listens to
--   room variables only after "K5 Watch Room Variables" is clicked.
-- - Nothing persists (no PersistSetValue, no PersistData). OnDriverDestroyed
--   and OnDriverRemovedFromProject cancel every timer and drop every listener.
-- - Room and device names are printed as Director gives them; reports
--   replace them with the placeholders (docs/composer-remote.md, rule 4).
--   MAC-like text is cut to its last two octets in every line.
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
local NET = 6001 -- driver.xml's static connection, written by the K3 actions and never connected
local CHECKS = "K3 K4 K5 K6 K8 K12 K13 K19 AFK1 PTK1"
-- driver.xml's AV connections (docs/v1-design.md 3.3, with 4001 for K13). 3000 to 3002 are
-- only on the avswitch probe, which runs this file too: the display probes, like the real
-- driver since 2.0 beta 5, have no HDMI audio inputs (#68, docs/hdmi-audio-design.md).
local INPUTS = { 1000, 1001, 1002, 1003, 3000, 3001, 3002, 3003 }
local OUTPUTS = { 2000, 4000, 4001, 7000 } -- 2000 only on the avswitch probe
local BINDING_NAMES = {
	[1000] = "HDMI 1 video", [1001] = "HDMI 2 video", [1002] = "HDMI 3 video", [1003] = "AV In video",
	[3000] = "HDMI 1 audio (avswitch)", [3001] = "HDMI 2 audio (avswitch)", [3002] = "HDMI 3 audio (avswitch)",
	[3003] = "AV In audio",
	[2000] = "HDMI Out (avswitch)", [4000] = "Optical Out", [4001] = "HDMI 2 eARC Out", [5001] = "proxy",
	[6001] = "Projector Network",
	[7000] = "Room Selection",
}
-- A room's variables are numbered from 1000 in the order of
-- 36_variable/_12-ListofRoomVariables.md (its example reads 1000, the
-- selected device, and 1019, In Navigation, by that order).
local ROOM_VARIABLES = {
	{ 1000, "Current_Selected_Device" }, { 1001, "Current_Audio_Device" }, { 1002, "Current_Video_Device" },
	{ 1007, "Current_Audio_Path" }, { 1009, "Current_Video_Audio_Path" }, { 1010, "Power_State" },
}
local HISTORY_MAX, LINE_MAX, PRINT_DELAY_MS, COMMANDS_MAX = 400, 480, 5000, 2000
local K3_OFFSETS = { 0, 500, 1000, 2000, 3000, 6000 } -- address-follow 13.1, K3b: ms after a write
local AFK_BURST, AFK_BURST_GAP_MS, AFK_IDS_MAX = 20, 50, 24
local BURST_GAP_MS, BURST_WINDOW_MS = 3000, 10000 -- K4 summary: a gap that starts a burst; K19's "in 10 s"

local history, seq, last_ms = {}, 0, nil
local life = 0 -- bumped on destroy: callbacks of an older life return at once
local late = false -- OnDriverLateInit has run: UpdateProperty and SetTimer are allowed
-- What the proxy has sent, what this device has answered, and the late-init times (AFK1c).
local S = { proxy_messages = 0, proxy_last = nil, commands = {}, on_timer = nil, on_t0 = nil, input_pending = nil,
	late_begin = nil, late_end = nil }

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

-- MAC-like text cut to its last two octets: six hex pairs with colons or
-- dashes, and a bare run of twelve hex digits standing alone (a device uuid
-- ends in one). The documentation range 00:00:5e:00:53:xx stays.
local function redact(text)
	text = text:gsub("%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x", function(mac)
		return (mac:lower():gsub("%-", ":")):match("^00:00:5e:00:53:") and mac or ("xx:xx:xx:xx:" .. mac:sub(13))
	end)
	return (text:gsub("%f[%x]%x%x%x%x%x%x%x%x%x%x%x%x%f[%X]", function(run)
		return run:lower():match("^00005e0053") and run or ("xxxxxxxx" .. run:sub(9))
	end))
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

-- A value as text: strings quoted (so their type shows), tables inline, sorted,
-- nested down to limit levels (4 by default; K8 prints whole answers).
local function show(value, depth, limit)
	depth, limit = depth or 0, limit or 4
	if type(value) == "string" then
		return '"' .. escape(value) .. '"'
	elseif type(value) ~= "table" then
		return tostring(value)
	elseif depth >= limit then
		return "{...}"
	end
	local parts = {}
	for _, k in ipairs(sorted_keys(value)) do
		parts[#parts + 1] = (type(k) == "string" and k or ("[" .. tostring(k) .. "]")) .. "="
			.. show(value[k], depth + 1, limit)
	end
	return "{" .. table.concat(parts, ", ") .. "}"
end

local function outcome_to(limit, ok, ...)
	if not ok then
		return "error " .. tostring((...))
	end
	local values = {}
	for i = 1, select("#", ...) do
		values[i] = show((select(i, ...)), 0, limit)
	end
	return "returned " .. (#values > 0 and table.concat(values, ", ") or "nothing")
end

local function outcome(ok, ...)
	return outcome_to(4, ok, ...)
end

local function emit(text)
	text = redact(tostring(text))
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
	text = redact(tostring(text))
	emit("RESULT " .. text)
	prop("Last Result", text)
end

local function guarded(name, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		say("ERROR in %s: %s", name, tostring(err))
	end
end

-- A property's text, trimmed; "" when absent.
local function setting(name)
	return (tostring(Properties and Properties[name] or ""):match("^%s*(.-)%s*$"))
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

local function cancel(handle)
	if handle then
		timers[handle] = nil
		pcall(function()
			handle:Cancel()
		end)
	end
end

local function count(t)
	local n = 0
	for _ in pairs(t) do
		n = n + 1
	end
	return n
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

-- [22_miscellaneous/_11-GetDeviceID.md]
local function own_id()
	local ok, id = call("GetDeviceID")
	return ok and tonumber(id) or nil
end

-- A root-level tag of this package's own driver.xml, as inner XML
-- [22_miscellaneous/_13-GetDriverConfigInfo.md], nil when it cannot be read.
local function config_text(tag)
	local ok, xml = call("GetDriverConfigInfo", tag)
	return (ok and xml ~= nil) and tostring(xml) or nil
end

-- The proxy this package declares.
local function proxy_kind()
	return (config_text("proxies") or ""):match(">%s*([%w_]+)%s*</proxy>") or "unknown"
end

-- What the package declares beyond the proxy: its frame, its icon and its power elements.
local function frame_text()
	local caps = config_text("capabilities") or ""
	local audio = caps:match("<has_audio>%s*(%a+)%s*</has_audio>")
	local frame = audio == "True" and "audio frame" or (audio == "False" and "fallback frame" or "frame unread")
	local icon = config_text("small")
	local config = config_text("config")
	local power = config and (config:match("<power_delay>%s*(%d+)%s*</power_delay>") or "none") or "unread"
	return string.format("%s, icon %s, power_delay %s", frame, (icon and icon ~= "") and "declared" or "none", power)
end

-- K5: notifications, only from the actions [25_proxy/_6-SendToProxy.md, NOTIFY
-- said explicitly; PP 29_tv_protocol_notifications/_9-ON.md, _8-OFF.md,
-- _5-INPUTCHANGED.md; PP 17_projector_protocol_notifications/ has the same three].
local function notify(command, params)
	report("K5 " .. command .. " " .. show(params) .. " to the proxy: "
		.. outcome(call("SendToProxy", PROXY, command, params, "NOTIFY")) .. "; read the room and the Navigator")
end

-- A notification the probe answers with (PTK1 and K19): logged with its tag.
local function answer_with(tag, command, params)
	say("%s: SendToProxy(%d, %s, %s, NOTIFY) %s", tag, PROXY, command, show(params), outcome(call("SendToProxy", PROXY,
		command, params, "NOTIFY")))
end

-- K5: listeners on the room's variables [36_variable/_10-RegisterVariableListener.md:
-- the callback comes at once with the value; _11-UnregisterVariableListener.md].
local watched = {} -- { room, variable } pairs this life registered

local function rooms_to_watch()
	local rooms, own = {}, room_id()
	if own then
		rooms[#rooms + 1] = own
	end
	local second = tonumber(setting("Second Room ID"):match("^(%d+)$"))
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

-- K3: the write of 6001's address, read back over time ---------------------------

local K3 = {}

-- 6001's address [32_serial_network_device/_2-GetBindingAddress.md], nil when empty.
function K3.address(id)
	local ok, address = call("GetBindingAddress", id or NET)
	return (ok and type(address) == "string" and address ~= "") and address or nil
end

-- [32_serial_network_device/_7-GetDeviceMAC.md: from the controller's ARP table, nil when absent]
function K3.mac(id)
	local ok, mac = call("GetDeviceMAC", id or NET)
	return ok and (mac ~= nil and tostring(mac) or "nil") or ("error " .. tostring(mac))
end

function K3.is_ipv4(text)
	local parts = { text:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$") }
	for _, n in ipairs(parts) do
		if tonumber(n) > 255 then
			return false
		end
	end
	return #parts == 4
end

-- The reads of address-follow 13.1 K3b: GetBindingAddress and GetDeviceMAC at
-- 0, 0.5, 1, 2, 3 and 6 s after a write, a line each and one line in Last Result.
function K3.sample(label, summary)
	local series = {}
	for _, offset in ipairs(K3_OFFSETS) do
		local function read()
			local address, mac = tostring(K3.address()), K3.mac()
			say("%s +%d ms: GetBindingAddress(%d) %s; GetDeviceMAC(%d) %s", label, offset, NET, address, NET, mac)
			series[#series + 1] = string.format("%.1fs %s/%s", offset / 1000, address, mac)
			if offset == K3_OFFSETS[#K3_OFFSETS] then
				report(summary .. "; reads " .. table.concat(series, "  "))
			end
		end
		if offset == 0 then
			read()
		else
			after(offset, read)
		end
	end
end

-- [32_serial_network_device/_16-SetBindingAddress.md: static connections too;
-- NetConnect is recommended after it, and never made here]
function K3.set()
	local new = setting("K3 New Address")
	if not K3.is_ipv4(new) then
		return report("K3 refused: K3 New Address is not an IPv4 address (" .. (new == "" and "empty" or new) .. ")")
	end
	local before = tostring(K3.address())
	say("K3 SetBindingAddress(%d, %s) %s; 6001 was %s", NET, new, outcome(call("SetBindingAddress", NET, new)), before)
	K3.sample("K3-set", "K3 6001 was " .. before .. ", wrote " .. new)
end

function K3.clear()
	local before = tostring(K3.address())
	say("K3 SetBindingAddress(%d, \"\") %s; 6001 was %s", NET, outcome(call("SetBindingAddress", NET, "")), before)
	K3.sample("K3-clear", "K3 6001 was " .. before .. ", cleared")
end

function K3.read()
	report(string.format("K3 6001 reads %s; GetDeviceMAC(%d) %s", tostring(K3.address()), NET, K3.mac()))
end

-- K8: the devices of a driver, whole -----------------------------------------------

local K8 = {}

-- Both spellings of a driver file name [22_miscellaneous/_13.5-GetDriverFileName.md
-- says .c4i or .c4z; the lookups below take either].
function K8.spellings(file)
	local base = file:gsub("%.[Cc]4[zZiI]$", "")
	return { base .. ".c4z", base .. ".c4i" }
end

-- Device ids in a GetDevices answer [22_miscellaneous/_9-GetDevices.md: keys are
-- device ids, a sub-table keyed by ids holds the protocol or proxy devices]:
-- numeric keys only, at any depth, never the fields (roomId and the like).
function K8.ids_of_devices(t, out, depth)
	if type(t) ~= "table" or depth > 3 then
		return
	end
	for k, v in pairs(t) do
		if tonumber(k) then
			out[tonumber(k)] = true
		end
		K8.ids_of_devices(v, out, depth + 1)
	end
end

-- Device ids in a GetDevicesByC4iName answer [25_proxy/_4-GetDevicesByC4iName.md:
-- "a table of device IDs", its example iterates it as pairs]: a plain list
-- (keys 1 to n) holds the ids as its values; any other table holds them as
-- its keys. The keys of a list are positions and never ids.
function K8.ids_of_names(t, out)
	if type(t) ~= "table" then
		return
	end
	local n, is_list = 0, true
	for k in pairs(t) do
		n = n + 1
		is_list = is_list and type(k) == "number" and k >= 1 and k <= #t
	end
	is_list = is_list and n == #t
	for k, v in pairs(t) do
		local id = tonumber(is_list and v or k)
		if id then
			out[id] = true
		end
	end
end

-- The ids of a GetDevices answer that are the devices of one driver file: a
-- top-level entry (its key is the device id) whose driverFileName is one of the
-- spellings, and the ids in that entry's proxies and protocol sub-tables
-- [22_miscellaneous/_9-GetDevices.md: every entry has a driverFileName; the
-- page says an empty filter returns every device, so an answer may hold more
-- than the filter asked for]. An entry of another driver, or with no
-- driverFileName, is counted in the result and its id is never returned. This
-- is what AFK1 sends to: it never sends to a device it cannot show is this
-- driver's.
function K8.ids_of_file(t, out, spellings)
	local wanted, skipped = {}, 0
	for _, spelling in ipairs(spellings) do
		wanted[spelling:lower()] = true
	end
	if type(t) ~= "table" then
		return 0
	end
	for k, v in pairs(t) do
		if tonumber(k) then
			local named = type(v) == "table" and type(v.driverFileName) == "string" and v.driverFileName:lower()
			if named and wanted[named] then
				out[tonumber(k)] = true
				K8.ids_of_devices(v, out, 1)
			else
				skipped = skipped + 1
			end
		end
	end
	return skipped
end

-- The two lookups for both spellings of file; the ids they return (a set), the
-- whole answers printed when verbose. With only_this the ids of GetDevices are
-- kept only through K8.ids_of_file; those of GetDevicesByC4iName, a lookup by
-- driver name, are all kept [25_proxy/_4-GetDevicesByC4iName.md]. The second
-- result counts the GetDevices entries left out.
function K8.lookup(file, label, verbose, only_this)
	local ids, skipped = {}, 0
	local spellings = K8.spellings(file)
	for _, spelling in ipairs(spellings) do
		local ok, t = call("GetDevices", { C4iNames = spelling })
		if verbose then
			say("K8 %s GetDevices({C4iNames=%q}) %s", label, spelling, outcome_to(9, ok, t))
		end
		if ok and only_this then
			skipped = skipped + K8.ids_of_file(t, ids, spellings)
		elseif ok then
			K8.ids_of_devices(t, ids, 0)
		end
		local ok2, t2 = call("GetDevicesByC4iName", spelling)
		if verbose then
			say("K8 %s GetDevicesByC4iName(%q) %s", label, spelling, outcome_to(9, ok2, t2))
		end
		if ok2 then
			K8.ids_of_names(t2, ids)
		end
	end
	return ids, skipped
end

-- This device's own ids: protocol device, proxy device, and 0 (this device, in the SDK's words).
function K8.own_ids()
	local own = { [0] = true }
	for _, id in ipairs({ own_id() or -1, proxy_device() or -1 }) do
		own[id] = true
	end
	return own
end

local function this_file()
	local ok, file = call("GetDriverFileName") -- [22_miscellaneous/_13.5-GetDriverFileName.md, from 3.3.0]
	return ok and tostring(file) or nil
end

-- The bindings of every id a lookup returned [32_serial_network_device/_2.5-GetBindingsByDevice.md,
-- _10-GetNetworkBindingsByDevice.md: the proxy's id for a protocol/proxy pair, 0 is this device].
function K8.bindings(ids)
	for _, id in ipairs(sorted_keys(ids)) do
		say("K8 GetBindingsByDevice(%d) %s", id, outcome_to(9, call("GetBindingsByDevice", id)))
		say("K8 GetNetworkBindingsByDevice(%d) %s", id, outcome_to(9, call("GetNetworkBindingsByDevice", id)))
	end
end

-- Lists this driver's devices (the file name from GetDriverFileName and both
-- spellings) and remembers the ids for AFK1.
function K8.list_this()
	local file = this_file()
	if not file then
		return report("K8 refused: GetDriverFileName gave nothing (it needs OS 3.3.0)")
	end
	local ids = K8.lookup(file, "this driver", true)
	say("K8 this device: id %s, proxy %s, GetBoundConsumerDevices(0, %d) %s; GetBoundProviderDevice(0, %d) %s",
		tostring(own_id()), tostring(proxy_device()), PROXY, outcome_to(9, call("GetBoundConsumerDevices", 0, PROXY)),
		PROXY, outcome_to(9, call("GetBoundProviderDevice", 0, PROXY)))
	ids[0] = true
	K8.bindings(ids)
	local own, siblings = K8.own_ids(), 0
	for id in pairs(ids) do
		if not own[id] then
			siblings = siblings + 1
		end
	end
	report(string.format("K8 %s: %d id(s) returned, %d not this device's own; Print Log to read them whole", file,
		count(ids) - 1, siblings))
end

-- The same two lookups for another driver's file name (K8's last step: the stock
-- device, found as K7 does).
function K8.list_other()
	local file = setting("K8 Other Driver File")
	if file == "" then
		return report("K8 refused: K8 Other Driver File is empty")
	end
	local ids = K8.lookup(file, "other driver", true)
	K8.bindings(ids)
	report(string.format("K8 %s: %d id(s) returned; Print Log to read them whole", file, count(ids)))
end

-- AFK1: messages between two devices of one driver ----------------------------------

local AFK = { cache = {}, working = {}, arrivals = {}, burst = nil, armed = false, handlers = {} }

-- Where an arrival stands against this device's own late init (AFK1c, receive side).
function AFK.late_state()
	if not S.late_begin then
		return "before this device's late init began"
	elseif not S.late_end then
		return "inside this device's late init"
	end
	return string.format("after this device's late init (it ended %d ms ago)", math.floor(now() - S.late_end))
end

-- Every id the lookups return for this driver, other than this device's own,
-- joined with the ids remembered from earlier (a destroyed sibling's too: the
-- send to it must raise nothing and deliver nothing). Only ids that are this
-- driver's: an entry of GetDevices counts only when its driverFileName is this
-- file's (K8.ids_of_file), so another driver's devices are never sent to even
-- if the lookup returns more than it was asked for; and more ids than
-- AFK_IDS_MAX is not taken as a list of siblings at all (no probe has that many)
-- and nothing is sent.
function AFK.targets()
	local file = this_file()
	local found, skipped = {}, 0
	if file then
		found, skipped = K8.lookup(file, "afk1", false, true)
	end
	if skipped > 0 then
		say("AFK1 targets: %d GetDevices entr%s of another driver (or without a driverFileName) left out", skipped,
			skipped == 1 and "y" or "ies")
	end
	local own, list = K8.own_ids(), {}
	for _, source in ipairs({ found, AFK.cache }) do
		for id in pairs(source) do
			if not own[id] then
				list[id] = true
			end
		end
	end
	local ids = sorted_keys(list)
	if #ids > AFK_IDS_MAX then
		-- nothing from this answer is remembered either: it would be sent to at the next click
		say("AFK1 targets refused: %d ids for this driver, more than %d; no probe has that many siblings, so the lookup"
			.. " is not trusted and nothing is sent (read K8's printout)", #ids, AFK_IDS_MAX)
		return {}
	end
	for _, id in ipairs(ids) do
		AFK.cache[id] = true
	end
	return ids
end

-- AFK1a: AWOL_PING to every candidate id, once as sent (an empty value is
-- dropped by default) and once with allowEmptyValues true
-- [32_serial_network_device/_19-SendToDevice.md: from 1.6.0, not in OnDriverInit].
function AFK.ping(why)
	local ids = AFK.targets()
	if #ids == 0 then
		return report("AFK1 refused: no other device of this driver was found (add a second one, then K8 first)")
	end
	local me = tostring(own_id())
	for _, id in ipairs(ids) do
		local params = { from = me, via = tostring(id), sent = tostring(now()), a = "x", b = "", c = "10.0.2.160" }
		say("AFK1a SendToDevice(%d, AWOL_PING, %s) %s", id, show(params), outcome(call("SendToDevice", id, "AWOL_PING",
			params)))
		say("AFK1a SendToDevice(%d, AWOL_PING_EMPTY, ..., allowEmpty true) %s", id, outcome(call("SendToDevice", id,
			"AWOL_PING_EMPTY", { from = me, via = tostring(id), sent = tostring(now()), b = "" }, true)))
	end
	report(string.format("AFK1 %s: AWOL_PING sent to %d id(s) (%s); read the other device's log, and this one's for the"
		.. " AWOL_PONG replies", why or "ping", #ids, table.concat(ids, " ")))
end

-- AFK1e: twenty AWOL_BURST messages, 50 ms apart (about a second), to the ids
-- that answered a ping, else to every candidate.
function AFK.send_burst()
	local ids = {}
	for _, id in ipairs(AFK.targets()) do
		if count(AFK.working) == 0 or AFK.working[id] then
			ids[#ids + 1] = id
		end
	end
	if #ids == 0 then
		return report("AFK1 refused: no other device of this driver was found")
	end
	local me = tostring(own_id())
	for i = 1, AFK_BURST do
		after(i * AFK_BURST_GAP_MS, function()
			for _, id in ipairs(ids) do
				call("SendToDevice", id, "AWOL_BURST", { from = me, n = tostring(i), of = tostring(AFK_BURST),
					sent = tostring(now()) })
			end
			if i == AFK_BURST then
				report(string.format("AFK1e burst of %d sent to %d id(s) (%s); read the other device's log", AFK_BURST,
					#ids, table.concat(ids, " ")))
			end
		end)
	end
end

-- Receive side: every AWOL_* message logs its keys as they arrived and where this
-- device was in its late init; a ping is answered, a pong is credited to the id
-- the ping used, a burst is counted in order, a BYE is just logged.
local function note_arrival(command, params)
	local t = now()
	local a = AFK.arrivals[command] or { n = 0, first = t }
	a.n, a.last = a.n + 1, t
	AFK.arrivals[command] = a
	local sent = type(params) == "table" and tonumber(params.sent) or nil
	say("AFK1 arrived %s %s; %s ms after the sender's clock read it; %s", command, show(params),
		sent and tostring(math.floor(t - sent)) or "?", AFK.late_state())
end

function AFK.handlers.AWOL_PING(params)
	note_arrival("AWOL_PING", params)
	local from = type(params) == "table" and tonumber(params.from) or nil
	if not from then
		return say("AFK1b no usable from= key in the ping: no reply")
	end
	local reply = { from = tostring(own_id()), via = tostring(params.via), ping_sent = tostring(params.sent),
		sent = tostring(now()) }
	say("AFK1b reply: SendToDevice(%d, AWOL_PONG) %s", from, outcome(call("SendToDevice", from, "AWOL_PONG", reply)))
end

function AFK.handlers.AWOL_PING_EMPTY(params)
	note_arrival("AWOL_PING_EMPTY", params)
end

function AFK.handlers.AWOL_PONG(params)
	note_arrival("AWOL_PONG", params)
	local via = type(params) == "table" and tonumber(params.via) or nil
	if via then
		AFK.working[via] = true
	end
	local ping_sent = type(params) == "table" and tonumber(params.ping_sent) or nil
	say("AFK1b the reply to my ping via id %s came from device %s%s", tostring(via),
		tostring(type(params) == "table" and params.from), ping_sent and (", " .. math.floor(now() - ping_sent)
			.. " ms after the ping") or "")
end

function AFK.handlers.AWOL_BURST(params)
	note_arrival("AWOL_BURST", params)
	local n = type(params) == "table" and tonumber(params.n) or nil
	local of = type(params) == "table" and tonumber(params.of) or AFK_BURST
	local b = AFK.burst or { seen = 0, last = 0, in_order = true, t0 = now() }
	AFK.burst = b
	b.seen = b.seen + 1
	if n ~= b.last + 1 then
		b.in_order = false
	end
	b.last = n or b.last
	if b.seen >= (of or AFK_BURST) then
		say("AFK1e burst complete: %d of %d arrived, in order: %s, %d ms from the first to the last", b.seen, of,
			b.in_order and "yes" or "NO", math.floor(now() - b.t0))
		AFK.burst = nil
	end
end

function AFK.handlers.AWOL_BYE(params)
	note_arrival("AWOL_BYE", params)
end

-- AFK1d: sent from OnDriverDestroyed, once armed by the action (delete or update
-- this device, and read the sibling's log).
function AFK.farewell(why)
	if not AFK.armed then
		return
	end
	AFK.armed = false
	for _, id in ipairs(AFK.targets()) do
		say("AFK1d %s: SendToDevice(%d, AWOL_BYE) %s", why, id, outcome(call("SendToDevice", id, "AWOL_BYE",
			{ from = tostring(own_id()), via = tostring(id), sent = tostring(now()) })))
	end
end

function AFK.show()
	local names = {}
	for _, command in ipairs(sorted_keys(AFK.arrivals)) do
		local a = AFK.arrivals[command]
		names[#names + 1] = string.format("%s x%d (first %s, last %s)", command, a.n, clock(a.first), clock(a.last))
	end
	say("AFK1 arrivals: %s", #names > 0 and table.concat(names, "; ") or "none")
	say("AFK1 remembered ids: %s; ids that answered a ping: %s; send on destroy %s",
		table.concat(sorted_keys(AFK.cache), " "), table.concat(sorted_keys(AFK.working), " "),
		AFK.armed and "armed" or "not armed")
	report("AFK1 state printed; Print Log to read it")
end

-- PTK1: what an ON, an OFF and a SET_INPUT are answered with -----------------------

-- The delay in seconds, nil for "Never answer" (the silent display of K4).
local function answer_delay()
	return tonumber(setting("ON Answer Delay (s)"):match("^(%d+)$"))
end

local function input_of(params)
	if type(params) == "table" then
		for _, key in ipairs({ "INPUT", "Input Binding ID", "InputBindingID", "input" }) do
			local v = tonumber(params[key])
			if v then
				return v
			end
		end
	end
	return nil
end

local function send_pending_input()
	local input = S.input_pending
	S.input_pending = nil
	if input then
		answer_with("PTK1", "INPUT_CHANGED", { INPUT = input })
	end
end

local function send_on_answer()
	S.on_timer = nil
	local late_by = S.on_t0 and math.floor(now() - S.on_t0) or "?"
	answer_with("PTK1 ON answer +" .. tostring(late_by) .. " ms after the command", "ON", {})
	S.on_t0 = nil
	send_pending_input()
end

-- A real display's driver sends the documented notification for each command it
-- receives (docs/av-compliance-review.md A91): ON after N s unless one is
-- already pending, OFF at once and cancelling a pending ON, INPUT_CHANGED right
-- after the ON. Only when ON Answer Delay (s) is not "Never answer".
local function answer(command, params)
	local delay = answer_delay()
	if not delay then
		return
	end
	if command == "ON" then
		if S.on_timer then
			return say("PTK1 ON while an answer is pending: the first wait stands")
		end
		S.on_t0 = now()
		say("PTK1 ON received: the ON notification follows in %d s", delay)
		if delay == 0 then
			send_on_answer()
		else
			S.on_timer = after(delay * 1000, send_on_answer)
		end
	elseif command == "OFF" then
		if S.on_timer then
			cancel(S.on_timer)
			S.on_timer, S.input_pending = nil, nil
			say("PTK1 OFF received %d ms after the ON: the pending ON answer is cancelled",
				S.on_t0 and math.floor(now() - S.on_t0) or -1)
		else
			say("PTK1 OFF received with no ON answer pending")
		end
		S.on_t0 = nil
		answer_with("PTK1", "OFF", {})
	elseif command == "SET_INPUT" then
		local input = input_of(params)
		if not input then
			return say("PTK1 SET_INPUT carries no input id I can read: not answered")
		end
		if S.on_timer then
			S.input_pending = input
			say("PTK1 SET_INPUT %d held until after the ON answer", input)
		else
			answer_with("PTK1", "INPUT_CHANGED", { INPUT = input })
		end
	end
end

-- K19: MUTE_CHANGED after a discrete mute command, in one of the two spellings ----

local function output_of(params)
	if type(params) == "table" then
		for _, key in ipairs({ "OutputBindingID", "OUTPUT", "output", "Output Binding ID" }) do
			local v = tonumber(params[key])
			if v then
				return v
			end
		end
	end
	return 4000 -- the first audio output (docs/av-compliance-review.md 5.4)
end

local function mute_changed(tag, on, params)
	local mode = setting("K19 Mute Echo")
	if mode == "On (MUTE only)" then
		answer_with(tag, "MUTE_CHANGED", { MUTE = on })
	else
		answer_with(tag, "MUTE_CHANGED", { output = output_of(params), MUTE = on })
	end
end

local function echo_mute(command, params)
	local mode = setting("K19 Mute Echo")
	if mode ~= "On (output and MUTE)" and mode ~= "On (MUTE only)" then
		return
	end
	if command == "MUTE_ON" or command == "MUTE_OFF" then
		mute_changed("K19", command == "MUTE_ON", params)
	elseif command == "MUTE_TOGGLE" then
		say("K19 MUTE_TOGGLE is never answered with MUTE_CHANGED (the result would be a guess)")
	end
end

-- K4: the commands the proxy sent, as a summary ---------------------------------

-- Per command name: how many, and the parameter keys with their types (the
-- SET_INPUT key spelling is K4's question); then the bursts (a gap of over 3 s
-- starts one) with their counts, their length and the commands in their first
-- 10 s (K19's "how many commands in 10 s", and whether a STOP_* ever comes).
local function summarize_commands()
	local commands = S.commands
	if #commands == 0 then
		return report("K4: no proxy command received yet")
	end
	local per = {}
	for _, c in ipairs(commands) do
		local p = per[c.name] or { n = 0, keys = {} }
		p.n = p.n + 1
		for key in pairs(c.keys) do
			p.keys[key] = true
		end
		per[c.name] = p
	end
	for _, name in ipairs(sorted_keys(per)) do
		say("K4 command %s: %d time(s); parameter keys %s", name, per[name].n,
			#sorted_keys(per[name].keys) > 0 and table.concat(sorted_keys(per[name].keys), ", ") or "none")
	end
	local bursts, current = {}, nil
	for _, c in ipairs(commands) do
		if not current or c.t - current.last > BURST_GAP_MS then
			current = { t0 = c.t, last = c.t, n = 0, in_window = 0, names = {}, stop = false }
			bursts[#bursts + 1] = current
		end
		current.last, current.n = c.t, current.n + 1
		current.names[c.name] = (current.names[c.name] or 0) + 1
		if c.t - current.t0 <= BURST_WINDOW_MS then
			current.in_window = current.in_window + 1
		end
		current.stop = current.stop or c.name:find("^STOP_") ~= nil
	end
	for i, b in ipairs(bursts) do
		local names = {}
		for _, name in ipairs(sorted_keys(b.names)) do
			names[#names + 1] = name .. " x" .. b.names[name]
		end
		say("K4 burst %d at %s: %d command(s) over %d ms (%d in the first 10 s), %s; a STOP_* came: %s", i, clock(b.t0),
			b.n, math.floor(b.last - b.t0), b.in_window, table.concat(names, ", "), b.stop and "yes" or "no")
	end
	local function times(name)
		return per[name] and per[name].n or 0
	end
	report(string.format("K4 %d command(s) in %d burst(s); PASSTHROUGH %d, CONNECT_OUTPUT %d, SET_INPUT %d, ON %d, "
		.. "OFF %d; Print Log to read the rest", #commands, #bursts, times("PASSTHROUGH"), times("CONNECT_OUTPUT"),
		times("SET_INPUT"), times("ON"), times("OFF")))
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
	for i = #S.commands, 1, -1 do
		S.commands[i] = nil
	end
	report("log and command list cleared")
end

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
	say("state: package %s", frame_text())
	for _, b in ipairs(INPUTS) do
		say("state: input %s: provider %s (proxy device), %s (device 0)", binding_text(b),
			outcome(call("GetBoundProviderDevice", proxy or 0, b)), outcome(call("GetBoundProviderDevice", 0, b)))
	end
	for _, b in ipairs(OUTPUTS) do
		say("state: output %s: consumers %s (proxy device), %s (device 0)", binding_text(b),
			outcome(call("GetBoundConsumerDevices", proxy or 0, b)), outcome(call("GetBoundConsumerDevices", 0, b)))
	end
	say("state: 6001 address %s; GetDeviceMAC(6001) %s; %d proxy message(s) so far; %d room listener(s); %d kept line(s)",
		tostring(K3.address()), K3.mac(), S.proxy_messages, count(watched), #history)
	say("state: ON Answer Delay (s) %q, K19 Mute Echo %q, AFK1 send at late init %q, spin %q ms; ON answer %s",
		setting("ON Answer Delay (s)"), setting("K19 Mute Echo"), setting("AFK1 Send At Late Init"),
		setting("AFK1 Late Init Spin (ms)"), S.on_timer and "pending" or "none pending")
	report("state printed; Print Log to read it")
end

local ACTIONS = {
	PRINT_LOG = print_log,
	CLEAR_LOG = clear_log,
	SHOW_STATE = show_state,
	K4_SUMMARY = summarize_commands,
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
	K19_MUTE_ON = function()
		mute_changed("K19 action", true, nil)
		report("K19 MUTE_CHANGED on sent; read Navigator's mute indicator and the Devices row")
	end,
	K19_MUTE_OFF = function()
		mute_changed("K19 action", false, nil)
		report("K19 MUTE_CHANGED off sent; read Navigator's mute indicator and the Devices row")
	end,
	K3_SET_ADDRESS = K3.set,
	K3_CLEAR_ADDRESS = K3.clear,
	K3_READ = K3.read,
	K8_LIST = K8.list_this,
	K8_LIST_OTHER = K8.list_other,
	AFK1_PING = function()
		AFK.ping("ping")
	end,
	AFK1_BURST = AFK.send_burst,
	AFK1_ARM_DESTROY = function()
		AFK.armed = true
		report("AFK1d armed: when this device is destroyed (deleted or updated), it sends AWOL_BYE to every sibling id")
	end,
	AFK1_SHOW = AFK.show,
}

-- Releases everything this life holds; sends only the one AFK1d farewell, if armed.
local function release(why)
	local pending = count(timers)
	AFK.farewell(why)
	life = life + 1
	for handle in pairs(timers) do
		cancel(handle)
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

-- [22_miscellaneous/_25.1-OnDriverLateInit.md]: reads and logs; sends only if the
-- AFK1 property says so, and waits only if the spin property says so.
function OnDriverLateInit(dit)
	guarded("OnDriverLateInit", function()
		late = true
		S.late_begin = now()
		local file = this_file()
		local vok, version = call("GetDriverConfigInfo", "version")
		say("OnDriverLateInit %s begins; %s with the %s proxy (%s); proxy device %s; room %s; 6001 address %s; nothing is"
			.. " sent unless AFK1 Send At Late Init is Yes (it is %q)", tostring(dit), file or "?", proxy_kind(),
			frame_text(), tostring(proxy_device()), tostring(room_id()), tostring(K3.address()),
			setting("AFK1 Send At Late Init"))
		prop("Probe", (file or "?") .. " version " .. (vok and tostring(version) or "?") .. ", the " .. proxy_kind()
			.. " proxy, " .. frame_text() .. ": checks " .. CHECKS .. "; delete it after the session")
		prop("Last Result", "")
		if setting("AFK1 Send At Late Init") == "Yes" then
			AFK.ping("late init")
		end
		local spin = tonumber(setting("AFK1 Late Init Spin (ms)")) or 0
		if spin > 0 then
			say("OnDriverLateInit waits %d ms (AFK1c)", spin)
			local t0 = now()
			while now() - t0 < spin do -- a busy wait on purpose: the Lua of this device does nothing else meanwhile
				local _ = t0
			end
		end
		S.late_end = now()
		say("OnDriverLateInit ended %d ms after it began", math.floor(S.late_end - S.late_begin))
	end)
end

-- [22_miscellaneous/_24-OnDriverDestroyed.md]
function OnDriverDestroyed(dit)
	guarded("OnDriverDestroyed", release, "OnDriverDestroyed " .. tostring(dit))
end

-- [22_miscellaneous/_26-OnDriverRemovedFromProject.md]: no final command to anyone but AFK1d's.
function OnDriverRemovedFromProject()
	guarded("OnDriverRemovedFromProject", release, "OnDriverRemovedFromProject")
end

-- K4, K19, PTK1: every proxy command, with its parameters (types show: strings
-- quoted) and the gap since the proxy's previous one; answered only as the
-- two properties say [25_proxy/_5-ReceivedFromProxy.md; the commands: PP
-- 28_tv_proxy_commands/, PP 18_projector_proxy_commands/].
function ReceivedFromProxy(id, command, params)
	guarded("ReceivedFromProxy", function()
		S.proxy_messages = S.proxy_messages + 1
		local t = now()
		local gap = S.proxy_last and ("+" .. math.floor(t - S.proxy_last) .. " ms after the previous one") or "the first"
		S.proxy_last = t
		say("ReceivedFromProxy #%d binding=%s cmd=%s %s (%s)", S.proxy_messages, binding_text(id), tostring(command),
			show(params), gap)
		if command == "PASSTHROUGH" then
			say("K4 PASSTHROUGH received: Director does send it to this proxy (docs/v1-design.md 4.16)")
		end
		local keys = {}
		if type(params) == "table" then
			for key, value in pairs(params) do
				keys[tostring(key) .. ":" .. type(value)] = true
			end
		end
		if #S.commands < COMMANDS_MAX then
			S.commands[#S.commands + 1] = { name = tostring(command), t = t, keys = keys }
		end
		command = tostring(command)
		answer(command, params)
		echo_mute(command, params)
	end)
end

-- [5_director_command/_1-ExecuteCommand.md: an action arrives as LUA_ACTION; any
-- other command is a message from a sibling, AFK1]
function ExecuteCommand(command, params)
	guarded("ExecuteCommand", function()
		local handler = AFK.handlers[command]
		if handler then
			return handler(params)
		end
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

-- K3a: every callback of 6001, with the address and the MAC read in it and the
-- same reads 2 s later [32_serial_network_device/_28-OnNetworkBindingChanged.md,
-- _27-OnConnectionStatusChanged.md, _15-ReceivedFromNetwork.md].
function OnNetworkBindingChanged(id, bound)
	guarded("OnNetworkBindingChanged", function()
		say("OnNetworkBindingChanged binding=%s bound=%s; reads %s, GetDeviceMAC %s", binding_text(id), tostring(bound),
			tostring(K3.address(tonumber(id))), K3.mac(tonumber(id)))
		after(2000, function()
			say("OnNetworkBindingChanged +2 s: GetBindingAddress(%s) %s; GetDeviceMAC %s", tostring(id),
				tostring(K3.address(tonumber(id))), K3.mac(tonumber(id)))
		end)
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
