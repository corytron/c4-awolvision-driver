-- AWOL probe: network (awol_probe_net.c4z), a throwaway package for the
-- controller checks K1, K2, K3 (a to g and the parked f), K8, K9 (a to c), K14,
-- K15 and K16 of docs/v1-design.md section 11.5 (their steps:
-- docs/edge-cases-control4.md section 12 and docs/address-follow-design.md
-- section 13; how the Windows session runs each: tools/probes/README.md). It
-- is never the real driver (src/awol_ltv3500) and never released:
-- tools/probes/build.sh packs it into build/probes/.
--
-- What it keeps, whatever is clicked:
-- - It sends nothing to the projector's own address. An action that sends a
--   packet takes its target from the device's own network binding 6001, which
--   the session points at this VM's listener, and refuses while 6001 has no
--   address. The only packets that can reach the projector are K16's
--   click-gated %2SRCH broadcast (a read it answers, sent to the whole
--   subnet) and, if 6001 is aimed at the projector by mistake, one read line:
--   on TCP 4352 it goes past the greeting only when the greeting is the VM
--   listener's marker line, and should a PJLink server greet instead it sends
--   the one read line the house rule on 4352 asks for (open, one line, read,
--   close: %1CLSS ?) and stops.
--   Wake-on-LAN goes to the documentation MAC 00:00:5e:00:53:01. K3g's
--   one-shot connect is made on TCP 4660, the port the VM listener accepts on
--   and never answers, and nothing is written to it: aimed at the projector
--   by mistake, 6001 would meet a connection that sends it nothing.
-- - Nothing runs by itself: adding, starting and updating the device only
--   log; every experiment is an action someone clicks, one at a time, each
--   with a deadline under a minute.
-- - Nothing persists (no PersistSetValue, no PersistData). OnDriverDestroyed
--   and OnDriverRemovedFromProject cancel every timer, close every socket,
--   NetDisconnect 6001 if route A or K3g used it and destroy the UDP 4352 server.
-- - Private data: MAC-like text is cut to its last two octets in every line
--   (docs/v1-design.md 4.1, Logs), the documentation range excepted.
--   Addresses are printed as they are, marked "(6001)" or "(controller)";
--   reports replace them with the placeholders (docs/composer-remote.md,
--   rule 4).
--
-- The log: "[AWOL probe net] <seq> <hh:mm:ss.mmm> +<s> <text>": a sequence
-- number (Composer may show print lines out of order [API 9_helper/_14-print.md]),
-- the controller's clock to the millisecond and the seconds since the line
-- before; an experiment's lines also carry "+<ms>" since it started.
-- Composer's Lua output pane shows only lines that arrive while the device's
-- Lua tab is open (docs/composer-remote.md, rule 13), so the last 400 lines
-- are kept in memory and the action "Print Log (in 5 s)" prints them again.
--
-- Every Director call is documented; the page is cited beside it, as a path
-- under ~/c4-tools/reference/docs-driverworks-api/source/includes/
-- (paraphrased, never quoted). Write on a TCP client has no page of its own:
-- it is the call of the example in 14_lua_tcp_client/_1-Overview.md. Lua 5.1
-- only (LuaJIT with 5.1 semantics); no Snap One code.

-- The entry points are globals Director calls by name.
-- luacheck: globals OnDriverInit OnDriverLateInit OnDriverDestroyed OnDriverRemovedFromProject
-- luacheck: globals ExecuteCommand OnPropertyChanged ReceivedFromProxy OnBindingChanged
-- luacheck: globals ReceivedFromNetwork OnConnectionStatusChanged OnNetworkBindingChanged
-- luacheck: globals OnServerStatusChanged OnServerConnectionStatusChanged OnServerDataIn

local TAG = "[AWOL probe net]"
local NET = 6001 -- driver.xml's static connection: TCP 4352 and 4660, every flag False
local DYN = 6900 -- K3f's dynamic binding (CreateNetworkConnection), in the network range 6000 to 6999
local K3_OFFSETS = { 0, 500, 1000, 2000, 3000, 6000 } -- address-follow 13.1, K3b: ms after a write
local K3F_OFFSETS = { 0, 1000, 3000 } -- K3f: GetDeviceMAC(6900) at 0, 1 and 3 s
local REBIND_GAPS_MS = { 0, 250, 500, 1000, 2000 } -- K9b: when to try CreateServer again after DestroyServer
local PJLINK_PORT, UDP_PORT = 4352, 4352
local REFUSED_PORT, SILENT_PORT = 4361, 4362 -- on the VM: nothing listens; SYNs dropped (README)
local LATE_PORT = 4363 -- on the VM: accepts, stays silent, greets 6 s after the accept (README, K14 late close)
local LATE_CLOSE_MS, LATE_TAIL_MS = 3000, 7000 -- K14 late close: the Close's timer, then how long callbacks are logged
local WOL_PORT = 8096 -- the VM listener's Wake-on-LAN port (9 and 7 need a privilege there)
local DOC_MAC = "00:00:5e:00:53:01" -- RFC 7042's documentation range (docs/scaffold-design.md 2.2)
local MARKER = "AWOL-PROBE-LISTENER" -- the VM listener's greeting on TCP 4352
local COURTESY_LINE = "%1CLSS ?\r" -- a read (docs/v1-design.md 5.2), only if a PJLink server greets
local HISTORY_MAX, LINE_MAX, LIST_MAX, DATAGRAMS_MAX = 400, 480, 300, 100
local PRINT_DELAY_MS, TAIL_MS, EXCHANGE_MS = 5000, 1500, 10000

local history, seq, last_ms = {}, 0, nil
local life = 0 -- bumped on destroy: callbacks of an older life return at once
local late = false -- OnDriverLateInit has run: UpdateProperty and SetTimer are allowed

-- Helpers ----------------------------------------------------------------------

-- A method call under pcall: true and its results, or false and the error.
-- obj is C4 or a TCP client; C4.X(C4, ...) is C4:X(...).
local function call(obj, method, ...)
	local fn = obj and obj[method]
	if type(fn) ~= "function" then
		return false, method .. " is not available"
	end
	return pcall(fn, obj, ...)
end

-- Milliseconds since the epoch [34_timer/_2-GetTime.md, from 3.2.3], else os.time.
local function now()
	local ok, t = call(C4, "GetTime")
	return (ok and type(t) == "number") and t or os.time() * 1000
end

local function clock(ms)
	return os.date("%H:%M:%S", math.floor(ms / 1000)) .. string.format(".%03d", math.floor(ms % 1000))
end

-- MAC-like text cut to its last two octets; bare twelve hex digits only after
-- ACKN= or LKUP= (the projector's datagrams). The documentation range stays.
local function redact(text)
	text = text:gsub("%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x", function(mac)
		return (mac:lower():gsub("%-", ":")):match("^00:00:5e:00:53:") and mac or ("xx:xx:xx:xx:" .. mac:sub(13))
	end)
	for _, key in ipairs({ "ACKN=", "LKUP=" }) do
		text = text:gsub(key .. "(%x%x%x%x%x%x%x%x%x%x%x%x)", function(mac)
			return key .. (mac:lower():match("^00005e0053") and mac or ("xxxxxxxx" .. mac:sub(9)))
		end)
	end
	return text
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
		call(C4, "UpdateProperty", name, tostring(value))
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

local function count(t)
	local n = 0
	for _ in pairs(t) do
		n = n + 1
	end
	return n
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
		call(handle, "Cancel")
	end
end

-- Director's view -------------------------------------------------------------

-- 6001's address [32_serial_network_device/_2-GetBindingAddress.md], nil when empty.
local function bound_address()
	local ok, address = call(C4, "GetBindingAddress", NET)
	return (ok and type(address) == "string" and address ~= "") and address or nil
end

-- [32_serial_network_device/_5-GetControllerNetworkAddress.md]
local function controller_address()
	local ok, address = call(C4, "GetControllerNetworkAddress")
	return ok and address or nil
end

local function mark(address)
	address = tostring(address)
	if address == bound_address() then
		return address .. " (6001)"
	end
	return address == controller_address() and (address .. " (controller)") or address
end

-- [32_serial_network_device/_7-GetDeviceMAC.md: from the controller's ARP table, nil when absent]
local function mac_text()
	return "GetDeviceMAC(6001) " .. outcome(call(C4, "GetDeviceMAC", NET))
end

-- Experiments, one at a time -------------------------------------------------

local current = nil -- the running experiment
local clients = {} -- every TCP client of this life not yet closed
local routed = nil -- the running route A experiment, for the network callbacks
local netconnect_port = nil -- the port route A (4352) or K3g (4660) called NetConnect on in this life
local udp = { bound = false, count = 0 }

local function ms_in(e)
	return math.floor(now() - e.t0)
end

local function step(e, text)
	emit(string.format("%s +%d ms %s%s", e.name, ms_in(e), text, e.ended and " (after the end)" or ""))
end

-- What a client method returned: "the client" for itself, the chaining the
-- SDK's pages document (each returns a reference to itself).
local function client_outcome(cl, ok, r, ...)
	if ok and rawequal(r, cl.obj) then
		return "returned the client"
	end
	return outcome(ok, r, ...)
end

-- [14_lua_tcp_client/_2-Close.md: false, so nothing queued is sent first;
-- Close also cancels a pending connect, which then calls OnError]
local function close_client(e, cl, why)
	if not cl.closed then
		cl.closed, clients[cl] = true, nil
		step(e, "Close(false) " .. why .. ": " .. client_outcome(cl, call(cl.obj, "Close", false)))
	end
end

-- [32_serial_network_device/_24-NetDisconnect.md]
local function net_disconnect(e, why)
	local port = e.route.port
	e.route.disconnected, e.route.disconnected_at = true, now()
	step(e, "NetDisconnect(6001, " .. port .. ") " .. why .. ": " .. outcome(call(C4, "NetDisconnect", NET, port)))
end

-- Ends an experiment once: done stops its handlers at once (a Close below may
-- call back), ended marks the lines that still come afterwards.
local function finish(e, verdict)
	if e.done then
		return
	end
	e.done = true
	cancel(e.deadline)
	cancel(e.cancel)
	for _, cl in ipairs(e.clients) do
		close_client(e, cl, "at the end")
	end
	if e.route and not e.route.disconnected then
		net_disconnect(e, "at the end")
	end
	e.ended = true
	routed = routed ~= e and routed or nil
	current = current ~= e and current or nil
	report(string.format("%s: %s (%d ms)", e.name, verdict, ms_in(e)))
end

-- An experiment that sends packets: refused while another runs or while 6001
-- has no address; ended by its deadline whatever happens.
local function begin(name, deadline_ms)
	if current then
		report(name .. " refused: " .. current.name .. " is still running")
		return nil
	end
	local address = bound_address()
	if not address then
		report(name .. " refused: 6001 has no address (Connections > Network: the VM's listener)")
		return nil
	end
	local e = { name = name, t0 = now(), address = address, clients = {} }
	current = e
	step(e, "start; target " .. address .. ", 6001's address")
	e.deadline = after(deadline_ms, function()
		finish(e, "deadline of " .. deadline_ms .. " ms, at step " .. tostring(e.route and e.route.state or e.state))
	end)
	return e
end

-- TCP clients [14_lua_tcp_client/] ----------------------------------------------

local function endpoint(obj, method)
	local ok, t = call(obj, method)
	if ok and type(t) == "table" and t.ip then
		return mark(t.ip) .. ":" .. tostring(t.port)
	end
	return outcome(ok, t)
end

-- What each callback is given [_6-OnConnect.md, _9-OnRead.md, _8-OnError.md,
-- _7-OnDisconnect.md; the addresses: _5-GetRemoteAddress.md, _4-GetLocalAddress.md].
local DESCRIBE = {
	OnConnect = function(obj)
		return "remote " .. endpoint(obj, "GetRemoteAddress") .. ", local " .. endpoint(obj, "GetLocalAddress")
	end,
	OnRead = function(_, data)
		return string.format('%d byte(s) "%s"', #tostring(data), escape(data))
	end,
	OnError = function(_, code, msg)
		return "code " .. tostring(code) .. ": " .. tostring(msg)
	end,
	OnDisconnect = function(_, code, msg)
		return "code " .. tostring(code) .. ": " .. tostring(msg)
	end,
}

-- A client [_1-Overview.md] whose four callbacks each log, then call
-- handlers[name](cl, ...) while the experiment runs.
local function new_client(e, handlers)
	local ok, obj = call(C4, "CreateTCPClient")
	if not ok or not obj then
		finish(e, "C4:CreateTCPClient() " .. outcome(ok, obj))
		return nil
	end
	local cl, my_life = { obj = obj }, life
	e.clients[#e.clients + 1], clients[cl] = cl, true
	for name, describe in pairs(DESCRIBE) do
		obj[name](obj, function(_, ...)
			if my_life == life then
				step(e, name .. " " .. describe(obj, ...))
				if handlers[name] and not e.done then
					guarded(e.name .. " " .. name, handlers[name], cl, ...)
				end
			end
		end)
	end
	return cl
end

-- [_11-Option.md]
local function nodelay(e, cl, when)
	step(e, 'Option("nodelay", true) ' .. when .. ": " .. client_outcome(cl, call(cl.obj, "Option", "nodelay", true)))
end

-- [_3-Connect.md: nil on an error or while a request is in progress]
local function connect(e, cl, port)
	local ok, r = call(cl.obj, "Connect", e.address, port)
	step(e, "Connect(" .. e.address .. ", " .. port .. "): " .. client_outcome(cl, ok, r))
	if not ok or r == nil then
		finish(e, "Connect failed")
	end
end

-- Write: the call of _1-Overview.md's example (no page of its own).
local function write(e, cl, bytes)
	step(e, 'Write("' .. escape(bytes) .. '"): ' .. client_outcome(cl, call(cl.obj, "Write", bytes)))
end

-- One line, by ReadUntil("\r") or by ReadUntil's function form [_13-ReadUntil.md]:
-- called with the buffer, it answers true, the bytes to consume and what
-- OnRead gets once a CR or LF is in it, else false and 0 (consume nothing).
local function read_line(e, cl, mode)
	local arg = "\r"
	if mode == "function" then
		local calls = 0
		arg = function(data)
			calls = calls + 1
			local at = data:find("[\r\n]")
			step(e, string.format("ReadUntil function, call %d: %d byte(s) buffered%s", calls, #data,
				at and (", line end at byte " .. at) or ""))
			if at then
				return true, at, data:sub(1, at)
			end
			return false, 0
		end
	end
	local ok, err = call(cl.obj, "ReadUntil", arg)
	if not ok then
		step(e, "ReadUntil error " .. tostring(err))
	end
end

local function trim_line(data)
	return (tostring(data):gsub("^[\r\n%z]+", ""):gsub("[\r\n%z]+$", ""))
end

local NOT_THE_VM = "refused: a PJLink server (the projector?) answers at 6001's address, not the VM listener;"
	.. " one read line was sent, as the house rule on 4352 asks; point 6001 at the VM"

-- K2 route C and K14: connect to 4352, read the listener's greeting, make the
-- writes ({ delay_ms, line }), read one reply per write, then Close inside
-- OnRead or from a 1 ms timer, wait TAIL_MS for late callbacks, read ARP.
local function exchange(spec)
	local e = begin(spec.name, EXCHANGE_MS)
	if not e then
		return
	end
	e.state = "greeting"
	local replies, handlers = 0, {}
	function handlers.OnConnect(cl)
		if spec.nodelay then
			nodelay(e, cl, "after OnConnect")
		end
		read_line(e, cl, spec.read)
	end
	function handlers.OnRead(cl, data)
		local line = trim_line(data)
		if e.state == "greeting" and line == MARKER then
			e.state = "replies"
			for _, w in ipairs(spec.writes) do
				if w[1] == 0 then
					write(e, cl, w[2])
				else
					after(w[1], function()
						if not cl.closed then
							write(e, cl, w[2])
						end
					end)
				end
			end
			read_line(e, cl, spec.read)
		elseif e.state == "greeting" and line:sub(1, 6) == "PJLINK" then
			e.state = "courtesy"
			write(e, cl, COURTESY_LINE)
			read_line(e, cl, "string")
		elseif e.state == "greeting" then
			finish(e, "refused: the greeting is not the VM listener's " .. MARKER)
		elseif e.state == "courtesy" then
			close_client(e, cl, "after the one read line")
			finish(e, NOT_THE_VM)
		elseif e.state == "replies" then
			replies = replies + 1
			if replies < #spec.writes then
				return read_line(e, cl, spec.read)
			end
			e.state = "closing"
			if spec.close == "inside" then
				close_client(e, cl, "inside OnRead")
			else
				after(1, function()
					close_client(e, cl, "from a 1 ms timer")
				end)
			end
			e.cancel = after(TAIL_MS, function()
				finish(e, string.format("done: %d write(s), %d reply line(s); %s", #spec.writes, replies, mac_text()))
			end)
		end
	end
	function handlers.OnError(_, code, msg)
		if e.state ~= "closing" then
			finish(e, "OnError " .. tostring(code) .. " (" .. tostring(msg) .. ") at step " .. e.state)
		end
	end
	function handlers.OnDisconnect(_, code)
		if e.state ~= "closing" then
			finish(e, "disconnected (code " .. tostring(code) .. ") at step " .. e.state)
		end
	end
	local cl = new_client(e, handlers)
	if cl and spec.nodelay then
		nodelay(e, cl, "before Connect")
	end
	if cl then
		connect(e, cl, PJLINK_PORT)
	end
end

-- K14 refused and silent ports: a connect nothing should answer, closed
-- (cancelled) after cancel_ms if nothing came; what OnError says, and when.
local function connect_only(name, port, cancel_ms)
	local e = begin(name, cancel_ms + 5000)
	if not e then
		return
	end
	e.state = "connecting"
	local closed_at, handlers = nil, {}
	function handlers.OnConnect(cl)
		close_client(e, cl, "after an unexpected OnConnect")
		finish(e, "connected: something listens on " .. port .. " (see the README's port plan)")
	end
	function handlers.OnError(_, code, msg)
		local what = "OnError " .. tostring(code) .. " (" .. tostring(msg) .. ")"
		if not closed_at then
			finish(e, what .. " " .. ms_in(e) .. " ms after Connect, before any Close")
		else
			e.after_close = what .. " " .. math.floor(now() - closed_at) .. " ms after the Close"
		end
	end
	local cl = new_client(e, handlers)
	if cl then
		connect(e, cl, port)
	end
	if e.done then
		return
	end
	e.cancel = after(cancel_ms, function()
		closed_at, e.state = now(), "cancelled"
		close_client(e, cl, "after " .. cancel_ms .. " ms with nothing")
		e.cancel = after(TAIL_MS, function()
			finish(e, "nothing in " .. cancel_ms .. " ms; " .. (e.after_close or "no OnError within 1.5 s of the Close"))
		end)
	end)
end

-- K14 late close (#55): the Close the driver's greeting deadline made in build 50, on an established connection that
-- has read nothing. Connect to the VM listener's late port, which accepts and sends nothing; in OnConnect a ReadUntil
-- with a function (as common/tcp_tx.lua reads), and a timer: LATE_CLOSE_MS later, Close(flush) from that timer, the
-- read still pending. Nothing is written, before or after. The listener logs whether a FIN follows the Close, then
-- greets the connection 6 s after its accept and logs whether this controller answers with a reset (the socket is
-- gone) or an ACK (Director kept it open). Here: what Close returned and every callback that comes after it, for
-- LATE_TAIL_MS. Never on 4352: a projector at 6001's address by mistake has nothing on 4363 (refused).
local function late_close(name, flush)
	local e = begin(name, LATE_CLOSE_MS + LATE_TAIL_MS + 5000)
	if not e then
		return
	end
	e.state = "connecting"
	local closed_at, after_close, handlers = nil, {}, {}
	local function note(what)
		if closed_at then
			after_close[#after_close + 1] = what .. " " .. math.floor(now() - closed_at) .. " ms after the Close"
		end
		return closed_at ~= nil
	end
	function handlers.OnConnect(cl)
		e.state = "open"
		read_line(e, cl, "function")
		e.cancel = after(LATE_CLOSE_MS, function()
			closed_at, e.state = now(), "closed"
			cl.closed, clients[cl] = true, nil -- one Close only: finish() must not close it again
			step(e, "Close(" .. tostring(flush) .. ") from a timer, a ReadUntil pending, nothing read: "
				.. client_outcome(cl, call(cl.obj, "Close", flush)))
			e.cancel = after(LATE_TAIL_MS, function()
				finish(e, string.format("Close(%s) %d ms after OnConnect; %s; read the listener's fin and late "
					.. "greeting lines (4363)", tostring(flush), LATE_CLOSE_MS,
					#after_close > 0 and table.concat(after_close, ", ") or "no callback after the Close"))
			end)
		end)
	end
	function handlers.OnRead(_, data)
		note(string.format('OnRead %d byte(s) "%s"', #tostring(data), escape(data)))
	end
	function handlers.OnError(_, code, msg)
		local what = "OnError " .. tostring(code) .. " (" .. tostring(msg) .. ")"
		if not note(what) then
			finish(e, what .. " at step " .. e.state .. ", before the Close (is the listener's late port up?)")
		end
	end
	function handlers.OnDisconnect(_, code, msg)
		local what = "OnDisconnect " .. tostring(code) .. " (" .. tostring(msg) .. ")"
		if not note(what) then
			finish(e, what .. " at step " .. e.state .. ", before the Close")
		end
	end
	local cl = new_client(e, handlers)
	if cl then
		connect(e, cl, LATE_PORT)
	end
end

-- K2 route A: NetConnect on 6001 [32_serial_network_device/_23-NetConnect.md;
-- the port's options come from driver.xml], the greeting and the reply in
-- ReceivedFromNetwork, SendToNetwork [_20-SendToNetwork.md], NetDisconnect
-- from a 1 ms timer or inside ReceivedFromNetwork, OFFLINE timed against the reply.
local function send(e, bytes)
	step(e, 'SendToNetwork(6001, 4352, "' .. escape(bytes) .. '"): '
		.. outcome(call(C4, "SendToNetwork", NET, PJLINK_PORT, bytes)))
end

local function route_a_line(e, line)
	local r = e.route
	local greeting = r.state == "connecting" or r.state == "greeting"
	if greeting and line == MARKER then
		r.state = "reply"
		send(e, "AWOL-PROBE " .. e.name .. " 1\r")
	elseif greeting and line:sub(1, 6) == "PJLINK" then
		r.state = "courtesy"
		send(e, COURTESY_LINE)
	elseif greeting then
		finish(e, "refused: the greeting is not the VM listener's " .. MARKER)
	elseif r.state == "courtesy" then
		finish(e, NOT_THE_VM)
	elseif r.state == "reply" then
		r.state, r.replied_at = "closing", now()
		if r.variant == "inside" then
			net_disconnect(e, "inside ReceivedFromNetwork")
		else
			after(1, function()
				net_disconnect(e, "from a 1 ms timer")
			end)
		end
		e.cancel = after(2500, function()
			finish(e, "done; " .. (r.offline and ("OFFLINE " .. r.offline .. " ms after the reply")
				or "no OFFLINE within 2.5 s of the reply") .. "; " .. mac_text())
		end)
	end
end

local function route_a(variant, name)
	local e = begin(name or (variant == "inside" and "K2-route-A-inside" or "K2-route-A-timer"), EXCHANGE_MS)
	if not e then
		return
	end
	e.route, routed, netconnect_port = { variant = variant, state = "connecting", buf = "", port = PJLINK_PORT }, e,
		PJLINK_PORT
	local ok, err = call(C4, "NetConnect", NET, PJLINK_PORT)
	step(e, "NetConnect(6001, 4352): " .. outcome(ok, err))
	if not ok then
		finish(e, "NetConnect failed")
	end
end

-- The other checks ------------------------------------------------------------

-- K2: Composer's indicator [32_serial_network_device/_17-SetBindingStatus.md].
local function binding_status(status)
	report('K2 SetBindingStatus(6001, "' .. status .. '") ' .. outcome(call(C4, "SetBindingStatus", NET, status))
		.. "; read Tools > Network Tools")
end

local function is_ipv4(text)
	local parts = { text:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$") }
	for _, n in ipairs(parts) do
		if tonumber(n) > 255 then
			return false
		end
	end
	return #parts == 4
end

-- K3: the driver's own address write on 6001 and on a dynamic binding, read back
-- over time. GetBindingAddress and GetDeviceMAC [32_serial_network_device/_7-GetDeviceMAC.md:
-- the controller's ARP table, nil when absent] are read at each offset after
-- a write, one line each and one line in Last Result.
local K3 = { dynamic = false }

function K3.mac(id)
	local ok, mac = call(C4, "GetDeviceMAC", id)
	return ok and (mac ~= nil and tostring(mac) or "nil") or ("error " .. tostring(mac))
end

function K3.address(id)
	local ok, address = call(C4, "GetBindingAddress", id)
	return (ok and type(address) == "string" and address ~= "") and address or nil
end

function K3.sample(label, id, offsets, summary)
	local series = {}
	for _, offset in ipairs(offsets) do
		local function read()
			local address, mac = tostring(K3.address(id)), K3.mac(id)
			say("%s +%d ms: GetBindingAddress(%d) %s; GetDeviceMAC(%d) %s", label, offset, id, address, id, mac)
			series[#series + 1] = string.format("%.1fs %s/%s", offset / 1000, address, mac)
			if offset == offsets[#offsets] then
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

-- The new address from the property; nil, with the refusal reported, when it is not one.
function K3.new_address(what)
	local new = tostring(Properties["K3 New Address"] or ""):match("^%s*(.-)%s*$")
	if not is_ipv4(new) then
		report(what .. " refused: K3 New Address is not an IPv4 address (" .. (new == "" and "empty" or new) .. ")")
		return nil
	end
	return new
end

-- [32_serial_network_device/_16-SetBindingAddress.md: static connections too;
-- NetConnect is recommended after it, and not made here (K3b), or made once (K3g)]
function K3.set(with_connect)
	local new = K3.new_address(with_connect and "K3g" or "K3")
	if not new then
		return false
	end
	local before = tostring(bound_address())
	local label = with_connect and "K3g-set" or "K3-set"
	say("%s SetBindingAddress(%d, %s) %s; 6001 was %s", label, NET, new, outcome(call(C4, "SetBindingAddress", NET, new)),
		before)
	K3.sample(label, NET, K3_OFFSETS, string.format("%s 6001 was %s, wrote %s", label, before, new))
	return true
end

-- K3d: SetBindingAddress(6001, "") clears the binding.
function K3.clear()
	local before = tostring(bound_address())
	say('K3-clear SetBindingAddress(%d, "") %s; 6001 was %s', NET, outcome(call(C4, "SetBindingAddress", NET, "")), before)
	K3.sample("K3-clear", NET, K3_OFFSETS, "K3-clear 6001 was " .. before .. ", cleared")
end

function K3.read()
	report("K3 6001 reads " .. tostring(bound_address()) .. "; " .. mac_text())
end

-- K3g: what the omitted NetConnect costs [docs/address-follow-design.md 13.1]. The
-- K3b write (its reads at 0, 0.5, 1, 2, 3 and 6 s go on underneath), then a
-- one-shot NetConnect and NetDisconnect [32_serial_network_device/_23-NetConnect.md,
-- _24-NetDisconnect.md] on TCP 4660, the second port 6001 declares: the VM
-- listener accepts there, logs and sends nothing. Nothing is written to it,
-- so a 6001 aimed at the projector by mistake would meet its K01 port with a
-- connection that sends it nothing (4352, which wants a PJLink line, is not
-- touched). What is read: the connect's status callbacks, GetDeviceMAC and the
-- page, against K3b's. The disconnect comes 1 s after ONLINE, or at 5 s if
-- no ONLINE came [_27-OnConnectionStatusChanged.md].
local K3G_PORT, K3G_ONLINE_MS, K3G_HOLD_MS, K3G_TAIL_MS = 4660, 5000, 1000, 2500

local function k3g_end(e)
	e.cancel = after(K3G_TAIL_MS, function()
		local r = e.route
		finish(e, string.format("done; ONLINE %s; OFFLINE %s; %s; compare the page and the callbacks with K3b's",
			r.online and ("+" .. r.online .. " ms") or "never seen",
			r.offline and (r.offline .. " ms after the NetDisconnect") or "not seen", mac_text()))
	end)
end

local function k3g_status(e, status)
	local r = e.route
	if status == "ONLINE" and r.state == "connecting" then
		r.state, r.online = "online", ms_in(e)
		cancel(e.cancel)
		e.cancel = after(K3G_HOLD_MS, function()
			net_disconnect(e, K3G_HOLD_MS .. " ms after ONLINE")
			k3g_end(e)
		end)
	elseif status == "OFFLINE" and r.disconnected_at then
		r.offline = math.floor(now() - r.disconnected_at)
	end
end

function K3.set_connect()
	if current then
		return report("K3g refused: " .. current.name .. " is still running")
	end
	if not K3.set(true) then
		return
	end
	local e = begin("K3g-connect", EXCHANGE_MS)
	if not e then
		return
	end
	e.route, routed, netconnect_port = { variant = "k3g", state = "connecting", port = K3G_PORT, status = k3g_status }, e,
		K3G_PORT
	local ok, err = call(C4, "NetConnect", NET, K3G_PORT)
	step(e, "NetConnect(6001, " .. K3G_PORT .. "): " .. outcome(ok, err))
	if not ok then
		return finish(e, "NetConnect failed")
	end
	e.cancel = after(K3G_ONLINE_MS, function()
		net_disconnect(e, "no ONLINE in " .. K3G_ONLINE_MS .. " ms")
		k3g_end(e)
	end)
end

-- K3f (parked): a dynamic binding [32_serial_network_device/_1-CreateNetworkConnection.md:
-- no connection is made by it; 22_miscellaneous/_31-RemoveDynamicBinding.md].
function K3.create_dynamic()
	local new = K3.new_address("K3f")
	if not new then
		return
	end
	if K3.dynamic then
		return report("K3f refused: the dynamic binding " .. DYN .. " exists already; remove it first")
	end
	local ok, err = call(C4, "CreateNetworkConnection", DYN, new)
	K3.dynamic = ok
	say("K3f CreateNetworkConnection(%d, %s) %s", DYN, new, outcome(ok, err))
	K3.sample("K3f-create", DYN, K3F_OFFSETS, "K3f created " .. DYN .. " at " .. new)
end

function K3.set_dynamic()
	if not K3.dynamic then
		return report("K3f refused: no dynamic binding yet (K3f Create Dynamic Binding first)")
	end
	local new = K3.new_address("K3f")
	if new then
		local before = tostring(K3.address(DYN))
		say("K3f SetBindingAddress(%d, %s) %s; it was %s", DYN, new, outcome(call(C4, "SetBindingAddress", DYN, new)),
			before)
		K3.sample("K3f-set", DYN, K3F_OFFSETS, string.format("K3f %d was %s, wrote %s", DYN, before, new))
	end
end

function K3.remove_dynamic()
	if not K3.dynamic then
		return report("K3f: no dynamic binding to remove")
	end
	K3.dynamic = false
	report("K3f RemoveDynamicBinding(" .. DYN .. ") " .. outcome(call(C4, "RemoveDynamicBinding", DYN)))
end

-- K8 [32_serial_network_device/_11-GetNetworkConnections.md, from 3.0.0;
-- 22_miscellaneous/_11-GetDeviceID.md].
local function list_connections()
	local ok, t = call(C4, "GetNetworkConnections")
	if not ok or type(t) ~= "table" then
		return report("K8 GetNetworkConnections() " .. outcome(ok, t))
	end
	local _, own = call(C4, "GetDeviceID")
	local address, entries = bound_address(), 0
	for _, k in ipairs(sorted_keys(t)) do
		entries = entries + 1
		local entry, notes = t[k], {}
		if type(entry) == "table" and tonumber(entry.deviceid) == tonumber(own) then
			notes[#notes + 1] = "this probe"
		end
		if type(entry) == "table" and address and entry.address == address then
			notes[#notes + 1] = "6001's address"
		end
		if entries <= LIST_MAX then
			say("K8 [%s] %s%s", tostring(k), show(entry), #notes > 0 and ("  <- " .. table.concat(notes, ", ")) or "")
		end
	end
	report(string.format("K8 GetNetworkConnections(): %d entries, %d printed; Print Log to read them", entries,
		math.min(entries, LIST_MAX)))
end

-- K9 [9_helper/_13.5-Portinuse.md, from 3.3.1; 33_server_sockets/_2-CreateServer.md:
-- UDP, no delimiter, so each datagram comes as it arrives; _3-DestroyServer.md].
local function in_use()
	return "PortInUse(4352) " .. outcome(call(C4, "PortInUse", UDP_PORT))
end

local function udp_bind()
	if udp.bound then
		return report("K9 refused: this probe holds UDP 4352 already")
	end
	local before = in_use()
	local ok, done, err = call(C4, "CreateServer", UDP_PORT, "", true)
	if ok and done then
		udp.bound, udp.count = true, 0
		prop("UDP 4352 Listener", "bound at " .. clock(now()))
	end
	report("K9 before: " .. before .. '; CreateServer(4352, "", true) ' .. outcome(ok, done, err) .. "; after: "
		.. in_use())
end

local function udp_release()
	local was = udp.bound
	udp.bound = false
	return outcome(call(C4, "DestroyServer", UDP_PORT)) .. (was and "" or " (this probe had not bound it)")
end

-- K9b: does DestroyServer free a UDP port at once? Release, then try CreateServer
-- again at 0, 250, 500, 1000 and 2000 ms (the first success ends it, bound),
-- the answer and PortInUse each time. The same question with a second device
-- is the Windows session's two clicks (README); this one has no click latency.
local function udp_rebind()
	if not udp.bound then
		return report("K9b refused: this probe does not hold UDP 4352 (K9 Bind first)")
	end
	local t0 = now()
	say("K9b DestroyServer(4352) %s; %s", udp_release(), in_use())
	local function try(index)
		local gap = REBIND_GAPS_MS[index]
		local function attempt()
			local ok, done, err = call(C4, "CreateServer", UDP_PORT, "", true)
			say("K9b +%d ms: CreateServer(4352, \"\", true) %s; %s", math.floor(now() - t0), outcome(ok, done, err), in_use())
			if ok and done then
				udp.bound, udp.count = true, 0
				prop("UDP 4352 Listener", "bound at " .. clock(now()))
				return report(string.format("K9b DestroyServer freed UDP 4352: CreateServer succeeded %d ms later",
					math.floor(now() - t0)))
			end
			if index < #REBIND_GAPS_MS then
				try(index + 1)
			else
				prop("UDP 4352 Listener", "not bound")
				report("K9b DestroyServer did NOT free UDP 4352 within " .. REBIND_GAPS_MS[#REBIND_GAPS_MS] .. " ms")
			end
		end
		if gap == 0 then
			attempt()
		else
			after(gap - (index > 1 and REBIND_GAPS_MS[index - 1] or 0), attempt)
		end
	end
	try(1)
end

-- K15 [6_encryption/_8-GetSupportedDigests.md, _9-Hash.md]; the vectors are
-- RFC 1321's test suite (its appendix A.5).
local RFC1321 = {
	{ "", "d41d8cd98f00b204e9800998ecf8427e" },
	{ "a", "0cc175b9c0f1b6a831c399e269772661" },
	{ "abc", "900150983cd24fb0d6963f7d28e17f72" },
	{ "message digest", "f96b697d7cb7938d525a2f31aaf161d0" },
	{ "abcdefghijklmnopqrstuvwxyz", "c3fcd3d76192e4007dfb496cca67e13b" },
	{ "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789", "d174ab98d277d9f5a5611c2c9f419d9f" },
	{ string.rep("1234567890", 8), "57edf4a22be3c955ac49da2e2107b67a" },
}

local function md5_check()
	local ok, digests = call(C4, "GetSupportedDigests")
	local listed = ok and type(digests) == "table" and digests.MD5 ~= nil
	say("K15 GetSupportedDigests() %s", outcome(ok, digests))
	local passed, case = 0, "no"
	for i, v in ipairs(RFC1321) do
		local hok, digest, err = call(C4, "Hash", "MD5", v[1], { return_encoding = "HEX", data_encoding = "NONE" })
		local same = hok and type(digest) == "string" and digest:lower() == v[2]
		if same then
			passed = passed + 1
			case = digest == v[2] and "lower-case" or (digest == v[2]:upper() and "upper-case" or "mixed-case")
		end
		say('K15 Hash("MD5", vector %d of %d byte(s), HEX) %s: %s', i, #v[1], outcome(hok, digest, err),
			same and "as RFC 1321" or ("RFC 1321 says " .. v[2]))
	end
	local rok, raw = call(C4, "Hash", "MD5", "")
	say('K15 Hash("MD5", "") without options %s', (rok and type(raw) == "string")
		and (#raw .. " byte(s), as hex " .. (raw:gsub(".", function(c)
			return string.format("%02x", c:byte())
		end))) or outcome(rok, raw))
	report(string.format("K15 MD5 %s in GetSupportedDigests; %d of %d RFC 1321 vectors right, %s HEX",
		listed and "listed" or "NOT listed", passed, #RFC1321, case))
end

-- K16 [32_serial_network_device/_22-SendWOL.md: either MAC spelling, the port
-- optional; _18-SendBroadcast.md: the directed broadcast, else 255.255.255.255;
-- its source port argument is 4.0+ and not used].
local function wake()
	local e = begin("K16-WOL", 5000)
	if e then
		step(e, "SendWOL(" .. DOC_MAC .. ", " .. WOL_PORT .. "): " .. outcome(call(C4, "SendWOL", DOC_MAC, WOL_PORT)))
		after(500, function()
			local bare = (DOC_MAC:gsub(":", ""))
			step(e, "SendWOL(" .. bare .. ", " .. WOL_PORT .. "): " .. outcome(call(C4, "SendWOL", bare, WOL_PORT)))
			finish(e, "two magic packets sent, with and without colons; read the VM listener's UDP 8096 lines")
		end)
	end
end

local function search()
	local e = begin("K16-SRCH", 5000)
	if e then
		local payload = "%2SRCH\r"
		step(e, 'SendBroadcast("' .. escape(payload) .. '", 4352): ' .. outcome(call(C4, "SendBroadcast", payload, UDP_PORT)))
		e.cancel = after(3000, function()
			finish(e, "sent; read the VM listener's UDP 4352 lines; " .. (udp.bound
				and "answers to the controller's 4352 show here as OnServerDataIn"
				or "K9's listener is not bound, so answers to the controller are not seen"))
		end)
	end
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

-- [5_director_command/_2-GetVersionInfo.md; 22_miscellaneous/_13-GetDriverConfigInfo.md,
-- _11-GetDeviceID.md; 9_helper/_5.7-GETBOOTID.md, from 3.3.0;
-- 32_serial_network_device/_10-GetNetworkBindingsByDevice.md: 0 is this device]
local function show_state()
	local vok, info = call(C4, "GetVersionInfo")
	say("state: Director %s; probe version %s; device %s; boot id %s",
		(vok and type(info) == "table") and tostring(info.version) or outcome(vok, info),
		outcome(call(C4, "GetDriverConfigInfo", "version")), outcome(call(C4, "GetDeviceID")),
		outcome(call(C4, "GetBootID")))
	say("state: 6001 address %s; %s; controller %s", tostring(bound_address()), mac_text(), tostring(controller_address()))
	say("state: GetNetworkBindingsByDevice(0) %s", outcome(call(C4, "GetNetworkBindingsByDevice", 0)))
	say("state: K3f dynamic binding %d %s", DYN,
		K3.dynamic and ("exists, reads " .. tostring(K3.address(DYN))) or "not created")
	say("state: experiment %s; UDP 4352 %s, %d datagram(s); %d timer(s), %d client(s) open; %d kept line(s)",
		current and current.name or "none", udp.bound and "bound" or "not bound", udp.count, count(timers),
		count(clients), #history)
	report("state printed; Print Log to read it")
end

local ACTIONS = {
	PRINT_LOG = print_log,
	CLEAR_LOG = clear_log,
	SHOW_STATE = show_state,
	K2_ROUTE_A_TIMER = function()
		route_a("timer")
	end,
	K2_ROUTE_A_INSIDE = function()
		route_a("inside")
	end,
	K2_ROUTE_C = function()
		exchange({ name = "K2-route-C", close = "timer", read = "string", writes = { { 0, "AWOL-PROBE K2-route-C 1\r" } } })
	end,
	K2_STATUS_ONLINE = function()
		binding_status("online")
	end,
	K2_STATUS_OFFLINE = function()
		binding_status("offline")
	end,
	K3_SET_ADDRESS = function()
		K3.set(false)
	end,
	K3_CLEAR_ADDRESS = K3.clear,
	K3_READ = K3.read,
	K3_SET_CONNECT = K3.set_connect,
	K3F_CREATE = K3.create_dynamic,
	K3F_SET = K3.set_dynamic,
	K3F_REMOVE = K3.remove_dynamic,
	K8_LIST = list_connections,
	K9_BIND = udp_bind,
	K9B_REBIND = udp_rebind,
	K9_RELEASE = function()
		local result = udp_release()
		prop("UDP 4352 Listener", "not bound")
		report("K9 DestroyServer(4352) " .. result .. "; " .. udp.count .. " datagram(s) since the bind; " .. in_use())
	end,
	K14_CLOSE_IN_READ = function()
		exchange({ name = "K14-close-in-OnRead", close = "inside", read = "function", nodelay = true,
			writes = { { 0, "AWOL-PROBE K14-close-in-OnRead 1\r" } } })
	end,
	K14_TWO_WRITES = function()
		exchange({ name = "K14-two-writes", close = "timer", read = "function", nodelay = true,
			writes = { { 0, "AWOL-PROBE K14-two-writes 1\r" }, { 1000, "AWOL-PROBE K14-two-writes 2\r" } } })
	end,
	K14_REFUSED = function()
		connect_only("K14-refused-4361", REFUSED_PORT, 10000)
	end,
	K14_SILENT = function()
		connect_only("K14-silent-4362", SILENT_PORT, 3000)
	end,
	K14_SILENT_LONG = function()
		connect_only("K14-silent-4362-45s", SILENT_PORT, 45000)
	end,
	K14_LATE_CLOSE_FALSE = function()
		late_close("K14-late-close-false", false)
	end,
	K14_LATE_CLOSE_TRUE = function()
		late_close("K14-late-close-true", true)
	end,
	K15_MD5 = md5_check,
	K16_WOL = wake,
	K16_SRCH = search,
}

-- Releases everything this life holds; sends nothing to anyone.
local function release(why)
	say("%s: releasing %d timer(s), %d client(s)%s%s%s", why, count(timers), count(clients),
		netconnect_port and (", NetDisconnect(6001, " .. netconnect_port .. ")") or "",
		udp.bound and ", DestroyServer(4352)" or "", K3.dynamic and ", RemoveDynamicBinding(6900)" or "")
	life = life + 1
	for handle in pairs(timers) do
		cancel(handle)
	end
	for cl in pairs(clients) do
		cl.closed, clients[cl] = true, nil
		call(cl.obj, "Close", false)
	end
	if netconnect_port then
		local port = netconnect_port
		netconnect_port = nil
		call(C4, "NetDisconnect", NET, port)
	end
	if udp.bound then
		udp_release()
	end
	if K3.dynamic then
		K3.dynamic = false
		call(C4, "RemoveDynamicBinding", DYN)
	end
	current, routed = nil, nil
end

-- Entry points ------------------------------------------------------------------

-- [22_miscellaneous/_25-OnDriverInit.md]. Release-style: the Lua command window
-- stays locked [22_miscellaneous/_2-AllowExecute.md, safe in OnDriverInit].
function OnDriverInit(dit)
	guarded("OnDriverInit", function()
		say("OnDriverInit %s", tostring(dit))
		call(C4, "AllowExecute", false)
	end)
end

-- [22_miscellaneous/_25.1-OnDriverLateInit.md]: reads and logs only.
function OnDriverLateInit(dit)
	guarded("OnDriverLateInit", function()
		late = true
		say("OnDriverLateInit %s; 6001 address %s; %s; nothing is sent until an action is clicked", tostring(dit),
			tostring(bound_address()), mac_text())
		local ok, version = call(C4, "GetDriverConfigInfo", "version")
		prop("Probe", "awol_probe_net version " .. (ok and tostring(version) or "?")
			.. ": checks K1 K2 K3 K8 K9 K14 K15 K16; delete it after the session")
		prop("Last Result", "")
		prop("UDP 4352 Listener", "not bound")
	end)
end

-- [22_miscellaneous/_24-OnDriverDestroyed.md]
function OnDriverDestroyed(dit)
	guarded("OnDriverDestroyed", function()
		release("OnDriverDestroyed " .. tostring(dit))
	end)
end

-- [22_miscellaneous/_26-OnDriverRemovedFromProject.md]: no final command to anyone.
function OnDriverRemovedFromProject()
	guarded("OnDriverRemovedFromProject", release, "OnDriverRemovedFromProject")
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

-- [24_properties/_3-OnPropertyChanged.md]
function OnPropertyChanged(name)
	guarded("OnPropertyChanged", function()
		say("OnPropertyChanged %s = %s", tostring(name), show(Properties[name]))
	end)
end

-- [25_proxy/_5-ReceivedFromProxy.md]: a combo driver's own proxy; logged only.
function ReceivedFromProxy(id, command, params)
	guarded("ReceivedFromProxy", function()
		say("ReceivedFromProxy binding=%s cmd=%s %s", tostring(id), tostring(command), show(params))
	end)
end

-- [22_miscellaneous/_23-OnBindingChanged.md]: control bindings only; logged.
function OnBindingChanged(id, class, bound, other_device, other_binding)
	guarded("OnBindingChanged", function()
		say("OnBindingChanged binding=%s class=%s bound=%s other device %s binding %s", tostring(id), tostring(class),
			tostring(bound), tostring(other_device), tostring(other_binding))
	end)
end

-- K1, K3a [32_serial_network_device/_28-OnNetworkBindingChanged.md]: every callback
-- with the reads made in it and the same reads 2 s later
function OnNetworkBindingChanged(id, bound)
	guarded("OnNetworkBindingChanged", function()
		local binding = tonumber(id) or NET
		say("OnNetworkBindingChanged binding=%s bound=%s; %d reads %s, GetDeviceMAC %s", tostring(id), tostring(bound),
			binding, tostring(K3.address(binding)), K3.mac(binding))
		after(2000, function()
			say("OnNetworkBindingChanged +2 s: GetBindingAddress(%d) %s; GetDeviceMAC %s", binding,
				tostring(K3.address(binding)), K3.mac(binding))
		end)
	end)
end

-- K1, K2 [32_serial_network_device/_27-OnConnectionStatusChanged.md]
function OnConnectionStatusChanged(id, port, status)
	guarded("OnConnectionStatusChanged", function()
		say("OnConnectionStatusChanged binding=%s port=%s status=%s", tostring(id), tostring(port), tostring(status))
		local e = routed
		if e and not e.done and tonumber(id) == NET and tonumber(port) == e.route.port then
			step(e, "status " .. tostring(status))
			if e.route.status then
				e.route.status(e, status)
			elseif status == "ONLINE" and e.route.state == "connecting" then
				e.route.state = "greeting"
			elseif status == "OFFLINE" and e.route.replied_at then
				e.route.offline = math.floor(now() - e.route.replied_at)
			end
		end
	end)
end

-- K1, K2 [32_serial_network_device/_15-ReceivedFromNetwork.md; "from" is 4.0+]
function ReceivedFromNetwork(id, port, data, from)
	guarded("ReceivedFromNetwork", function()
		data = tostring(data)
		say('ReceivedFromNetwork binding=%s port=%s %d byte(s) "%s"%s', tostring(id), tostring(port), #data,
			escape(data), from and (" from " .. mark(from)) or "")
		local e = routed
		if not e or e.done or tonumber(id) ~= NET or tonumber(port) ~= e.route.port then
			return
		end
		local r = e.route
		if r.variant == "k3g" then
			return step(e, "a reply on 4660, where nothing was written: not read")
		end
		r.buf = r.buf .. data
		while not e.done and r.state ~= "closing" and r.buf:find("[\r\n]") do
			local at = r.buf:find("[\r\n]")
			local line = r.buf:sub(1, at - 1)
			r.buf = r.buf:sub(at + 1)
			if line ~= "" then
				route_a_line(e, line)
			end
		end
	end)
end

-- K9 [33_server_sockets/_2-CreateServer.md names three callbacks]
function OnServerStatusChanged(port, status, identifier)
	guarded("OnServerStatusChanged", function()
		say("OnServerStatusChanged port=%s status=%s identifier=%s", tostring(port), tostring(status), show(identifier))
	end)
end

function OnServerConnectionStatusChanged(handle, port, status, address, identifier)
	guarded("OnServerConnectionStatusChanged", function()
		say("OnServerConnectionStatusChanged handle=%s port=%s status=%s from %s identifier=%s", tostring(handle),
			tostring(port), tostring(status), mark(address), show(identifier))
	end)
end

-- [33_server_sockets/_5-OnServerDataIn.md: for UDP, the sender's address and port]
function OnServerDataIn(handle, data, address, port, identifier)
	guarded("OnServerDataIn", function()
		udp.count = udp.count + 1
		data = tostring(data)
		if udp.count <= DATAGRAMS_MAX then
			say('OnServerDataIn #%d handle=%s from %s port %s, %d byte(s) "%s"%s', udp.count, tostring(handle),
				mark(address), tostring(port), #data, escape(data),
				identifier ~= nil and (" identifier " .. show(identifier)) or "")
		elseif udp.count == DATAGRAMS_MAX + 1 then
			say("OnServerDataIn: more than %d datagrams; the rest are only counted (Show State)", DATAGRAMS_MAX)
		end
	end)
end
