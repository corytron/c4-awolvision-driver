-- The socket bridge's end-to-end self-test (docs/fake-projector-design.md
-- §7.6): Lua in lua5.1, on the fake runtime's clock (tests/helpers/fake_c4.lua),
-- reaches the Python fake projector's real loopback sockets through the
-- bridge (tests/helpers/real_net.lua, tools/fakepj/bridge.py) and does what a
-- driver does: a PJLink exchange, a 4660 command and its ACK, a search, a
-- standby and a wake by magic packet with the notifications that follow.
-- Until the driver exists this is what tools/e2e_projector.sh runs; it is not
-- a busted spec (it needs curl and a running fake).
--
-- Environment (set by tools/e2e_projector.sh):
--   E2E_STATE_DIR   the running fake's state directory (its server.json)
--   E2E_TIME_SCALE  the fake's --time-scale (the bridge session takes it too)
--   E2E_TRACE       non-empty: print every bridge call
--
-- Two parts. "transport": the transport's own methods, its events handed to
-- the script (T.on_event) while real_net:run_until moves the runtime's clock
-- to each event's time, firing the runtime's timers on the way. "hook": the
-- same through the fake runtime's network hook (fake.set_net_transport, agent
-- F5's), with the C4 network calls a driver makes; skipped while the runtime
-- has no hook.
--
-- Output: PASS, FAIL or SKIP and the check's name per check, then
-- "e2e: N passed, N failed, N skipped". Exit 1 when a check failed.

package.path = "tests/?.lua;src/?.lua;" .. package.path

local fake = require("helpers.fake_c4")
local real_net = require("helpers.real_net")

local HOST = "10.0.2.160"         -- the placeholder projector (docs/scaffold-design.md)
local MAC = "00:00:5e:00:53:01"
local MAC_BYTES = string.char(0x00, 0x00, 0x5e, 0x00, 0x53, 0x01)
local GREETING = "PJLINK 0 \r"
local WAIT_MS = 20000             -- the longest any one wait may take, in fake ms

local counts = { pass = 0, fail = 0, skip = 0 }

local function check(name, fn)
	local ok, err = pcall(fn)
	if ok and err == "skip" then
		counts.skip = counts.skip + 1
		print("SKIP " .. name)
	elseif ok then
		counts.pass = counts.pass + 1
		print("PASS " .. name)
	else
		counts.fail = counts.fail + 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

local function expect(cond, ...)
	if not cond then
		error(table.concat({ ... }, ""), 2)
	end
end

local function show(s)
	return (tostring(s):gsub("\r", "\\r"):gsub("\n", "\\n"))
end

-- The bytes of a log entry's escaped text (tools/fakepj/log.py escape()).
local function unescape(text)
	text = tostring(text or "")
	local out, i = {}, 1
	while i <= #text do
		local c = text:sub(i, i)
		local n = text:sub(i + 1, i + 1)
		if c ~= "\\" then
			out[#out + 1] = c
			i = i + 1
		elseif n == "r" or n == "n" then
			out[#out + 1] = n == "r" and "\r" or "\n"
			i = i + 2
		elseif n == "x" then
			out[#out + 1] = string.char(tonumber(text:sub(i + 2, i + 3), 16))
			i = i + 4
		else
			out[#out + 1] = n
			i = i + 2
		end
	end
	return table.concat(out)
end

local function magic_packet()
	return string.rep(string.char(0xff), 6) .. string.rep(MAC_BYTES, 16)
end

local c4 = fake.install_c4()
local trace = (os.getenv("E2E_TRACE") or "") ~= "" and function(line) print("  " .. line) end or nil
local T = real_net.new({ state_dir = os.getenv("E2E_STATE_DIR") or "build/fakepj", trace = trace, c4 = c4 })
local projector = T:control_get("projectors").projectors[1]
local silent_supported = T:control_get("state", { path = "silent_supported" }).value
T:route(HOST, projector.id, "fake")

-- What the transport delivered, per connection id and per datagram.
local events = {}
T.on_event = function(ev)
	events[#events + 1] = ev
end

local function of(id)
	local out = { kinds = {}, data = "" }
	for _, ev in ipairs(events) do
		if ev.id == id then
			out.kinds[#out.kinds + 1] = ev.kind
			if ev.kind == "data" then
				out.data = out.data .. ev.data
			end
		end
	end
	out.last = out.kinds[#out.kinds]
	return out
end

local function datagrams()
	local out = {}
	for _, ev in ipairs(events) do
		if ev.kind == "datagram" then
			out[#out + 1] = ev
		end
	end
	return out
end

local function ended(id)
	local last = of(id).last
	return last == "closed" or last == "reset" or last == "refused" or last == "timeout"
end

local function state(path)
	return T:control_get("state", { path = path }).value
end

-- The fake's power state reaches `want` while the runtime's clock follows.
local function until_power(want)
	return T:run_until(function() return state("power") == want end, WAIT_MS)
end

-- One PJLink exchange as the house rule says: open, read the greeting, send
-- one line, read the reply, and the projector closes.
local function pjlink_exchange(id, line)
	T:tcp_connect({ id = id, host = HOST, port = 4352 })
	expect(T:run_until(function() return of(id).data:find(GREETING, 1, true) or ended(id) end, WAIT_MS),
		"no greeting within ", WAIT_MS, " ms")
	expect(of(id).kinds[1] == "connected", "first event ", tostring(of(id).kinds[1]), ", not connected")
	expect(of(id).data == GREETING, "greeting ", show(of(id).data))
	assert(T:tcp_send(id, line))
	expect(T:run_until(function() return ended(id) end, WAIT_MS), "the projector did not close")
	return of(id)
end

-- The transport ---------------------------------------------------------------

check("transport: a PJLink exchange (greeting, one line, one reply, FIN)", function()
	local before = c4.now_ms
	local seq = T:control("mark", { label = "pjlink exchange" }).seq
	local got = pjlink_exchange("p1", "%1POWR ?\r")
	expect(got.data == GREETING .. "%1POWR=1\r", "got ", show(got.data))
	expect(got.last == "closed", "ended ", tostring(got.last))
	expect(c4.now_ms > before, "the runtime's clock did not move")
	for i = 2, #events do
		expect(events[i].at_ms >= events[i - 1].at_ms, "events out of order")
	end
	expect(events[#events].at_ms <= c4.now_ms, "an event after the runtime's clock")
	local n = T:control_get("count", { kind = "rx", cmd = "POWR ?", since = seq }).count
	expect(n == 1, "the fake logged ", n, " POWR ? lines")
end)

check("transport: the runtime's timers fire in order with the events", function()
	local fired = {}
	c4:SetTimer(50, function() fired[#fired + 1] = c4.now_ms end)
	local start = c4.now_ms
	T:run_until(function() return #fired > 0 end, 5000)
	expect(#fired == 1, "the timer did not fire")
	expect(fired[1] == start + 50, "the timer fired at +", fired[1] - start, " ms")
end)

check("transport: a 4660 command and its ACK on a kept connection", function()
	T:tcp_connect({ id = "k1", host = HOST, port = 4660 })
	expect(T:run_until(function() return of("k1").last == "connected" or ended("k1") end, WAIT_MS), "no connect")
	expect(of("k1").last == "connected", "ended ", tostring(of("k1").last))
	assert(T:tcp_send("k1", "k01sU008\r"))  -- the settings key
	expect(T:run_until(function() return of("k1").data:find("\r", 1, true) end, WAIT_MS), "no answer")
	expect(of("k1").data == "k01y\r", "got ", show(of("k1").data))
	expect(state("foreground") == "settings", "foreground ", tostring(state("foreground")))
	assert(T:tcp_send("k1", "k01sU007\r"))  -- back
	expect(T:run_until(function() return #of("k1").data >= 10 end, WAIT_MS), "no second answer")
	expect(of("k1").data == "k01y\rk01y\r", "got ", show(of("k1").data))
	expect(of("k1").last == "data", "the kept connection ended: ", tostring(of("k1").last))
	assert(T:tcp_close("k1"))
	expect(state("foreground") == "livetv", "foreground ", tostring(state("foreground")))
end)

check("transport: a search and its reply from the projector's address", function()
	-- The firmware answers to port 4352 of the sender (docs/research/08-firmware-reread.md R2.4), no socket
	-- of a loopback session; `source` brings the reply back to the socket the search left from.
	T:control("profile", { set = { ["udp.srch_reply_to"] = "source" } })
	local first = #datagrams()
	assert(T:udp_send(HOST, 4352, "%2SRCH\r", {}))
	expect(T:run_until(function() return #datagrams() > first end, WAIT_MS), "no reply")
	local reply = datagrams()[first + 1]
	expect(reply.data:upper():find("%2ACKN=" .. MAC:upper(), 1, true) == 1, "reply ", show(reply.data))
	expect(reply.from_host == HOST, "from ", tostring(reply.from_host))
	expect(reply.from_port == 4352, "from port ", tostring(reply.from_port))
end)

check("transport: standby by 4660, silent ports, a wake by magic packet and its notifications", function()
	assert(T:udp_listen(4352))  -- the driver's notification port: the projector's notifications point here
	local _, again = T:udp_listen(4352)
	expect(again, "a second listener on one port was taken")
	T:tcp_connect({ id = "k2", host = HOST, port = 4660 })
	expect(T:run_until(function() return of("k2").last == "connected" end, WAIT_MS), "no connect")
	assert(T:tcp_send("k2", "k01s`000\r"))  -- power_off: the remote's power key, a standby (PW2)
	expect(T:run_until(function() return of("k2").data:find("k01y\r", 1, true) end, WAIT_MS), "no ACK")
	expect(until_power("standby"), "not in standby: ", tostring(state("power")))
	-- A standby's ports are silent: a connect produces no event (refused where Linux cannot make them silent).
	T:tcp_connect({ id = "p2", host = HOST, port = 4352 })
	T:run_until(function() return ended("p2") end, 1000)
	if silent_supported then
		expect(#of("p2").kinds == 0, "a silent port answered: ", table.concat(of("p2").kinds, ","))
	else
		expect(of("p2").last == "refused", "ended ", tostring(of("p2").last))
	end
	T:tcp_close("p2")
	-- The wake: one magic packet to the broadcast address, Wake-on-LAN's port 9.
	local first = #datagrams()
	local seq = T:control("mark", { label = "wake" }).seq
	local ok, delivered = T:udp_send("255.255.255.255", 9, magic_packet(), { broadcast = true })
	expect(ok and delivered == 1, "the magic packet reached ", tostring(delivered), " projectors")
	expect(until_power("on"), "not on after the wake: ", tostring(state("power")))
	-- Every notification the fake sent (which ones is its model's business, PU5) arrives, in order, from the
	-- projector's address to the driver's port; the first is the network-up %2LKUP with the MAC.
	local sent = {}
	for _, e in ipairs(T:control_get("log", { kind = "datagram_out", server = "udp", since = seq, n = 100 }).entries) do
		if tostring(e.note or ""):find("^notify") then
			sent[#sent + 1] = unescape(e.bytes)
		end
	end
	expect(#sent >= 1, "the fake sent no notification")
	expect(sent[1]:upper():find("%2LKUP=" .. MAC:upper(), 1, true) == 1, "first notification ", show(sent[1]))
	expect(T:run_until(function() return #datagrams() >= first + #sent end, WAIT_MS), "the notifications were lost")
	for i, payload in ipairs(sent) do
		local d = datagrams()[first + i]
		expect(d.data == payload, "notification ", i, ": ", show(d.data), ", sent ", show(payload))
		expect(d.from_host == HOST and d.port == 4352, "a notification from ", tostring(d.from_host), " to ",
			tostring(d.port))
	end
	local packets = T:control_get("count", { kind = "wol", server = "wol" }).count
	expect(packets == 1, "the fake logged ", packets, " magic packets")
	local after = pjlink_exchange("p3", "%1POWR ?\r")
	expect(after.data == GREETING .. "%1POWR=1\r", "after the wake: ", show(after.data))
	T:tcp_close("k2")
	assert(T:udp_unlisten(4352))
end)

check("transport: an address nobody routed stays silent and leaves the VM untouched", function()
	T:tcp_connect({ id = "x1", host = "10.0.2.170", port = 4352 })
	local _, delivered = T:udp_send("10.0.2.170", 4352, "%2SRCH\r", {})
	expect(delivered == 0, "a datagram to an unrouted address was sent")
	T:run_until(function() return #of("x1").kinds > 0 end, 500)
	expect(#of("x1").kinds == 0, "an unrouted address answered")
	T:tcp_close("x1")
end)

-- The runtime's hook ------------------------------------------------------------

-- A driver's view: C4:CreateNetworkConnection, NetConnect and SendToNetwork
-- [SDK 32_serial_network_device/_1, _23, _20], answered through
-- ReceivedFromNetwork and OnConnectionStatusChanged as the fake runtime's
-- hook models Director (§7.5); the runtime's own c4.advance takes the events.
check("hook: a PJLink exchange through C4's network calls", function()
	if type(fake.set_net_transport) ~= "function" then
		return "skip"  -- the fake runtime has no network hook yet (agent F5's, §7.5)
	end
	local hc4, env = fake.install_c4()
	local H = real_net.new({ state_dir = os.getenv("E2E_STATE_DIR") or "build/fakepj", trace = trace, c4 = hc4 })
	local ok, err = pcall(function()
		H:route(HOST, projector.id, "fake")
		H:install(fake)
		expect(H.attached, "the runtime did not take the transport")
		local received, statuses = "", {}
		env.ReceivedFromNetwork = function(_, _, data)
			received = received .. tostring(data)
		end
		env.OnConnectionStatusChanged = function(_, _, status)
			statuses[#statuses + 1] = tostring(status)
		end
		hc4:CreateNetworkConnection(6001, HOST, "TCP")
		hc4:NetConnect(6001, 4352, "TCP")
		expect(H:run_until(function() return received:find(GREETING, 1, true) end, WAIT_MS), "no greeting")
		hc4:SendToNetwork(6001, 4352, "%1POWR ?\r")
		expect(H:run_until(function() return received:find("%1POWR=1\r", 1, true) end, WAIT_MS),
			"no reply: ", show(received))
		expect(received == GREETING .. "%1POWR=1\r", "received ", show(received))
		H:run_until(function() return statuses[#statuses] == "OFFLINE" end, WAIT_MS)
		expect(table.concat(statuses, ",") == "ONLINE,OFFLINE", "statuses ", table.concat(statuses, ","))
		hc4:NetDisconnect(6001, 4352)
	end)
	H:uninstall(fake)
	H:close()
	if not ok then
		error(err, 0)
	end
end)

T:close()
print(string.format("e2e: %d passed, %d failed, %d skipped", counts.pass, counts.fail, counts.skip))
os.exit(counts.fail == 0 and 0 or 1)
