-- The socket bridge's end-to-end self-test (docs/fake-projector-design.md
-- §7.6): Lua in lua5.1, on the fake runtime's clock (tests/helpers/fake_c4.lua),
-- reaches the Python fake projector's real loopback sockets through the
-- bridge (tests/helpers/real_net.lua, tools/fakepj/bridge.py) and does what a
-- driver does: a PJLink exchange, a 4660 command and its ACK, a search, a
-- standby and a wake by magic packet with the notifications that follow, and,
-- for the address-following contract (docs/address-follow-design.md), an
-- adoption (a search, one answer, the reads) and a follow (the `address`
-- event moves the fake; its %2LKUP comes from the new address; the old one
-- goes silent), two projectors in one session, a dual-homed one, a search the
-- network filters and a forged datagram. It is not a busted spec (it needs
-- curl and a running fake); tools/e2e_projector.sh runs it.
--
-- The adoption and the follow here are the bridge's own proof, done by small
-- stand-ins in this file (a finder that reads the search's answers, a binding
-- that is a Lua table), over real TCP and UDP: they prove the bridge and the
-- plumbing, not the driver. The driver's own modules (projector/finder.lua,
-- address.lua and address_follow.lua) exist now; agent P18 replaces the
-- stand-ins with them in tests/e2e/projector_e2e.lua, on the same plumbing
-- (the settings below, T:move_projector, T:inject_datagram, T:wait, the search
-- window), and this file stays the bridge's proof.
--
-- Settings, read by tools/e2e_projector.sh from the two kinds of line below
-- (see its header): the first is the fake, the second the hosts this script's
-- bridge session routes at its start (10.0.2.160 the first projector; the
-- second one's 10.0.2.162 and the moved address 10.0.2.161 are routed by the
-- checks that need them).
-- e2e:fake --pj ltv3500pro,id=pj1,host=10.0.2.160,pjlink=0,k01=0,udp=0,wol=0
-- e2e:fake --pj ltv3500pro,id=pj2,mac=00:00:5e:00:53:02,host=10.0.2.162,pjlink=0,k01=0,udp=0,wol=0
-- e2e:routes 10.0.2.160=pj1
--
-- Environment (set by tools/e2e_projector.sh):
--   E2E_STATE_DIR   the running fake's state directory (its server.json)
--   E2E_TIME_SCALE  the fake's --time-scale (the bridge session takes it too)
--   E2E_ROUTES      HOST=PJ,... from the e2e:routes line (real_net applies it)
--   E2E_TRACE       non-empty: print every bridge call
--
-- Parts. "transport": the transport's own methods, its events handed to
-- the script (T.on_event) while real_net:run_until moves the runtime's clock
-- to each event's time, firing the runtime's timers on the way. "hook": the
-- same through the fake runtime's network hook (fake.set_net_transport, agent
-- F5's), with the C4 network calls a driver makes; skipped while the runtime
-- has no hook. "address": the contract's flows (above), in the transport.
--
-- Output: PASS, FAIL or SKIP and the check's name per check, then
-- "e2e: N passed, N failed, N skipped". Exit 1 when a check failed.

package.path = "tests/?.lua;src/?.lua;" .. package.path

local fake = require("helpers.fake_c4")
local real_net = require("helpers.real_net")

local HOST = "10.0.2.160"         -- the placeholder projector (docs/scaffold-design.md)
local HOST2 = "10.0.2.161"        -- where it moves to (a moved or second unit)
local HOST3 = "10.0.2.162"        -- the second unit's address
local PJ1, PJ2 = "pj1", "pj2"     -- the two projectors of the fake (the e2e:fake lines)
local MAC = "00:00:5e:00:53:01"
local MAC2 = "00:00:5e:00:53:02"
local MAC_BYTES = string.char(0x00, 0x00, 0x5e, 0x00, 0x53, 0x01)
local GREETING = "PJLINK 0 \r"
local WAIT_MS = 120000            -- the longest any one wait may take, in fake ms (a wake: 42 s to PJLink, 58 to 4660)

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
-- The session routes HOST to pj1 by itself: the e2e:routes line above.
local T = real_net.new({ state_dir = os.getenv("E2E_STATE_DIR") or "build/fakepj", trace = trace, c4 = c4 })
local silent_supported = T:control_get("state", { pj = PJ1, path = "silent_supported" }).value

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

local function state(path, pj)
	return T:control_get("state", { pj = pj or PJ1, path = path }).value
end

-- The fake's power state reaches `want` while the runtime's clock follows.
local function until_power(want)
	return T:run_until(function() return state("power") == want end, WAIT_MS)
end

-- One PJLink exchange as the house rule says: open, read the greeting, send
-- one line, read the reply, and the projector closes.
local function pjlink_exchange(id, line, host)
	T:tcp_connect({ id = id, host = host or HOST, port = 4352 })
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
	local n = T:control_get("count", { pj = PJ1, kind = "rx", cmd = "POWR ?", since = seq }).count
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
	T:control("profile", { pj = PJ1, set = { ["udp.srch_reply_to"] = "source" } })
	local first = #datagrams()
	assert(T:udp_send(HOST, 4352, "%2SRCH\r", {}))
	expect(T:run_until(function() return #datagrams() > first end, WAIT_MS), "no reply")
	local reply = datagrams()[first + 1]
	expect(reply.data:upper():find("%2ACKN=" .. MAC:upper(), 1, true) == 1, "reply ", show(reply.data))
	expect(reply.from_host == HOST, "from ", tostring(reply.from_host))
	expect(reply.from_port == 4352, "from port ", tostring(reply.from_port))
end)

-- The standby through the power-off dialog (PW14, PW15), the silent ports, the wake and its notifications. The
-- check holds the driver's notification port and a 4660 connection, and gives both back whatever happened in it,
-- so that a failure here is not followed by the failures of every check that listens on UDP 4352.
check("transport: standby by 4660 and the dialog's OK, silent ports, a wake by magic packet and its notifications",
	function()
	assert(T:udp_listen(4352))  -- the driver's notification port: the projector's notifications point here
	local ok, err = pcall(function()
		local _, again = T:udp_listen(4352)
		expect(again, "a second listener on one port was taken")
		T:tcp_connect({ id = "k2", host = HOST, port = 4660 })
		expect(T:run_until(function() return of("k2").last == "connected" end, WAIT_MS), "no connect")
		assert(T:tcp_send("k2", "k01s`000\r"))  -- power_off: the remote's power key, which raises the dialog (PW14)
		expect(T:run_until(function() return of("k2").data:find("k01y\r", 1, true) end, WAIT_MS), "no ACK")
		expect(state("foreground") == "dialog", "the power-off dialog is not up: ", tostring(state("foreground")))
		-- The OK of the settling contract: the dialog's countdown (20 s) ends at once and the unit is off in about 9 s.
		assert(T:tcp_send("k2", "k01sU004\r"))
		expect(T:run_until(function() return #of("k2").data >= 10 end, WAIT_MS), "no ACK of the OK")
		expect(of("k2").data == "k01y\rk01y\r", "got ", show(of("k2").data))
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
		local sent_ok, delivered = T:udp_send("255.255.255.255", 9, magic_packet(), { broadcast = true })
		expect(sent_ok and delivered == 1, "the magic packet reached ", tostring(delivered), " projectors")
		expect(until_power("on"), "not on after the wake: ", tostring(state("power")))
		-- Every notification the fake sent (which ones is its model's business, PU5) arrives, in order, from the
		-- projector's address to the driver's port: a resume sends %2POWR=1, then the network-up %2LKUP with the MAC.
		local sent = {}
		for _, e in ipairs(T:control_get("log", { pj = PJ1, kind = "datagram_out", server = "udp", since = seq, n = 100 })
			.entries) do
			if tostring(e.note or ""):find("^notify") then
				sent[#sent + 1] = unescape(e.bytes)
			end
		end
		expect(#sent >= 2, "the fake sent ", #sent, " notifications")
		expect(sent[1] == "%2POWR=1\r", "first notification ", show(sent[1]))
		expect(sent[2]:upper():find("%2LKUP=" .. MAC:upper(), 1, true) == 1, "second notification ", show(sent[2]))
		expect(T:run_until(function() return #datagrams() >= first + #sent end, WAIT_MS), "the notifications were lost")
		for i, payload in ipairs(sent) do
			local d = datagrams()[first + i]
			expect(d.data == payload, "notification ", i, ": ", show(d.data), ", sent ", show(payload))
			expect(d.from_host == HOST and d.port == 4352, "a notification from ", tostring(d.from_host), " to ",
				tostring(d.port))
		end
		local packets = T:control_get("count", { pj = PJ1, kind = "wol", server = "wol" }).count
		expect(packets == 1, "the fake logged ", packets, " magic packets")
		local after = pjlink_exchange("p3", "%1POWR ?\r")
		expect(after.data == GREETING .. "%1POWR=1\r", "after the wake: ", show(after.data))
	end)
	pcall(T.tcp_close, T, "k2")
	pcall(T.tcp_close, T, "p2")
	T:udp_unlisten(4352)
	if not ok then
		error(err, 0)
	end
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
		H:route(HOST, PJ1, "fake")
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

-- The address contract (docs/address-follow-design.md), in the transport -----------

-- The stand-ins of this file, over real TCP and UDP: a finder (a broadcast search, a window for the answers,
-- the reads that say it is an LTV) and a binding (a Lua table). The real driver's modules do the same work in
-- tests/e2e/projector_e2e.lua (P18's), on the same plumbing.

-- The state every address check starts from and leaves behind, whatever happened in it (so a failed check does
-- not fail the ones after it for its leftovers): the switches the checks toggle at their defaults, the first
-- projector at its own address with the only fake route to it, the other labels silent. The checks do not depend
-- on one another's end state.
local function baseline(settle_ms)
	T:control("profile", { pj = PJ1, set = { ["udp.srch_filtered"] = false, ["udp.lkup_on_address_change"] = true,
		["udp.srch_reply_to"] = "4352" } })
	for _, label in ipairs({ HOST2, HOST3 }) do
		T:route(label, nil, "silent")
	end
	if state("host") ~= HOST then
		T:move_projector(PJ1, HOST)  -- an instant, silent move: the bridge's routes follow it
	end
	T:route(HOST, PJ1, "fake")
	T:control("clear", { pj = PJ1 })
	if settle_ms then
		T:wait(settle_ms)  -- a link bounce that a failed check left running ends
	end
end

-- A check that has the driver listening on UDP 4352, as the real one does, and stops listening whatever happens,
-- from the baseline above and back to it.
local function address_check(name, fn)
	check(name, function()
		baseline()
		assert(T:udp_listen(4352))
		local ok, err = pcall(fn)
		T:udp_unlisten(4352)
		baseline(not ok and 3000 or nil)
		if not ok then
			error(err, 0)
		end
	end)
end

local SEARCH_WINDOW_MS = 1500   -- how long the answers to a search are collected, in fake ms
local CONNECT_MS = 5000         -- the connect timer of a read at a silent address

local function heard(first, pattern)
	for i = first + 1, #datagrams() do
		if tostring(datagrams()[i].data):find(pattern) then
			return datagrams()[i]
		end
	end
end

-- A broadcast search and the %2ACKN answers heard in the window: {host, mac, port} for each.
local function search()
	local first = #datagrams()
	local ok, delivered = T:udp_send("255.255.255.255", 4352, "%2SRCH\r", { broadcast = true })
	expect(ok, "the search was not sent")
	T:wait(SEARCH_WINDOW_MS)
	local found = {}
	for i = first + 1, #datagrams() do
		local d = datagrams()[i]
		local mac = tostring(d.data):match("^%%2ACKN=(%x%x:%x%x:%x%x:%x%x:%x%x:%x%x)")
		if mac then
			found[#found + 1] = { host = d.from_host, mac = mac, port = d.port, from_port = d.from_port }
		end
	end
	return found, delivered
end

-- What a read at `host` says: the text after the value sign of a PJLink query's reply.
local function ask(id, command, host)
	local got = pjlink_exchange(id, command, host)
	expect(got.data:sub(1, #GREETING) == GREETING, "the greeting at ", host, ": ", show(got.data))
	return got.data:sub(#GREETING + 1):match("=([^\r]*)\r$"), got
end

-- The reads that say a candidate is an LTV (address-follow §6.2): the class, the model, the firmware.
local function is_an_ltv(prefix, host)
	local clss = ask(prefix .. "a", "%1CLSS ?\r", host)
	local inf2 = ask(prefix .. "b", "%1INF2 ?\r", host)
	local sver = ask(prefix .. "c", "%2SVER ?\r", host)
	return clss ~= nil and clss:find("CLASS2", 1, true) ~= nil and inf2 == "LTV-3500Pro" and sver ~= nil
end

-- The decision of AF5: exactly one candidate that reads as an LTV is adopted; two or none are only offered.
local function decide(found, prefix)
	local macs, count = {}, 0
	for _, f in ipairs(found) do
		if not macs[f.mac:upper()] then
			macs[f.mac:upper()] = f
			count = count + 1
		end
	end
	if count ~= 1 then
		return nil, count .. " answered: offered, not adopted"
	end
	local only = found[1]
	if not is_an_ltv(prefix, only.host) then
		return nil, only.host .. " is not an LTV"
	end
	return { host = only.host, mac = only.mac }
end

address_check("address: a search finds the projector, the reads say it is an LTV, and one answer is adopted", function()
	T:control("profile", { pj = PJ1, set = { ["udp.srch_reply_to"] = "4352" } })  -- the firmware's: to port 4352
	local seq = T:control("mark", { label = "adoption" }).seq
	local found, delivered = search()
	expect(delivered == 1, "the broadcast reached ", tostring(delivered), " projectors")
	expect(#found == 1, #found, " answers to the search")
	expect(found[1].host == HOST, "the answer came from ", tostring(found[1].host))
	expect(found[1].port == 4352, "the answer went to port ", tostring(found[1].port), ", not the driver's 4352")
	expect(found[1].from_port == 4352, "the answer came from port ", tostring(found[1].from_port))
	expect(found[1].mac:upper() == MAC:upper(), "the MAC ", found[1].mac)
	local binding, why = decide(found, "ad")
	expect(binding, why)
	expect(binding.host == HOST and binding.mac:upper() == MAC:upper(), "adopted ", tostring(binding.host))
	-- Reads only: nothing the search or the reads did changed the projector.
	local changed = T:control_get("count", { pj = PJ1, kind = "exec", since = seq }).count
	expect(state("power") == "on" and changed == 0, "the adoption changed the projector (", changed, " actions)")
end)

check("address: with no listener on UDP 4352 the search's answer is lost, as on the network", function()
	local found = search()
	expect(#found == 0, #found, " answers reached a driver that listens on nothing")
end)

address_check("address: two projectors answer, and neither is adopted (they are offered)", function()
	T:route(HOST3, PJ2, "fake")
	local found, delivered = search()
	expect(delivered == 2, "the broadcast reached ", tostring(delivered), " projectors")
	expect(#found == 2, #found, " answers to the search")
	local seen = {}
	for _, f in ipairs(found) do
		seen[f.host] = f.mac:upper()
	end
	expect(seen[HOST] == MAC:upper() and seen[HOST3] == MAC2:upper(), "answers ", show(seen[HOST]), " and ",
		show(seen[HOST3]))
	local binding, why = decide(found, "tw")
	expect(binding == nil, "adopted ", tostring(binding and binding.host), " among two")
	expect(why:find("offered", 1, true), why)
	-- Each is its own projector: its own MAC at its own address, the second one's notifications from its own.
	local reply = ask("tw2", "%2SVER ?\r", HOST3)
	expect(reply and reply ~= "", "the second projector's firmware ", tostring(reply))
	T:route(HOST3, nil, "silent")
end)

address_check("address: a search the network filters finds nobody, a unicast one still answers", function()
	T:control("profile", { pj = PJ1, set = { ["udp.srch_filtered"] = true } })
	local found, delivered = search()
	expect(delivered == 0 and #found == 0, "a filtered broadcast reached ", tostring(delivered), " projectors, ",
		#found, " answered")
	local first = #datagrams()
	assert(T:udp_send(HOST, 4352, "%2SRCH\r", {}))
	T:run_until(function() return heard(first, "^%%2ACKN=") ~= nil end, WAIT_MS)
	local d = heard(first, "^%%2ACKN=")
	expect(d and d.from_host == HOST, "no unicast answer from ", HOST)
	T:control("profile", { pj = PJ1, set = { ["udp.srch_filtered"] = false } })
end)

address_check("address: the address event moves the projector; it notifies from the new address; followed", function()
	local binding = { host = HOST, mac = MAC }
	local before = pjlink_exchange("fw0", "%1POWR ?\r", binding.host)
	expect(before.data == GREETING .. "%1POWR=1\r", "before the move: ", show(before.data))
	local first = #datagrams()
	expect(state("host") == HOST, "the projector's own address is ", tostring(state("host")))
	T:move_projector(PJ1, HOST2, { down_s = 2 })
	expect(state("host") == HOST2, "after the move it is ", tostring(state("host")))
	-- The old address is gone at once: a read there gets nothing within the driver's own connect timer.
	T:tcp_connect({ id = "fw1", host = binding.host, port = 4352 })
	-- The projector's network-up, from its new address: %2LKUP with the MAC the driver holds.
	expect(T:run_until(function() return heard(first, "^%%2LKUP=") ~= nil end, WAIT_MS), "no %2LKUP after the move")
	local lkup = heard(first, "^%%2LKUP=")
	expect(lkup.from_host == HOST2, "the %2LKUP came from ", tostring(lkup.from_host), ", not ", HOST2)
	-- Each notification leaves a socket of its own (udp.notify_from = ephemeral, FW 08 R2.4): to port 4352.
	expect(lkup.port == 4352, "the %2LKUP went to port ", tostring(lkup.port))
	expect(lkup.data:upper() == "%2LKUP=" .. MAC:upper() .. "\r", "the %2LKUP carried ", show(lkup.data))
	expect(heard(first, "^%%2POWR=") == nil, "the process sent %2POWR=1 again")
	-- The driver's first check (AF-G11): the bound address answers nobody.
	T:wait(CONNECT_MS)
	expect(#of("fw1").kinds == 0, "the old address answered: ", table.concat(of("fw1").kinds, ","))
	T:tcp_close("fw1")
	-- The candidate reads as an LTV with the MAC in use; follow: the binding takes the new address.
	expect(is_an_ltv("fw", lkup.from_host), "the candidate did not read as an LTV")
	binding.host = lkup.from_host
	local after = pjlink_exchange("fw5", "%1POWR ?\r", binding.host)
	expect(after.data == GREETING .. "%1POWR=1\r", "after the follow: ", show(after.data))
	-- The old address stays silent.
	T:tcp_connect({ id = "fw6", host = HOST, port = 4352 })
	T:wait(1000)
	expect(#of("fw6").kinds == 0, "the old address answers again")
	T:tcp_close("fw6")
	-- A search is answered from the new address now.
	local found = search()
	expect(#found == 1 and found[1].host == HOST2, "the search found ", #found, " at ",
		tostring(found[1] and found[1].host))
	expect(state("power") == "on", "the follow changed the projector")
end)

address_check("address: an address event with no notification, and one the firmware would not announce", function()
	local first = #datagrams()
	T:move_projector(PJ1, HOST2, { down_s = 1, notify = false })
	T:wait(4000)
	expect(state("host") == HOST2, "the projector's address is ", tostring(state("host")))
	expect(heard(first, "^%%2LKUP=") == nil, "a notification came though notify was false")
	local there = pjlink_exchange("nn0", "%1POWR ?\r", HOST2)
	expect(there.data == GREETING .. "%1POWR=1\r", "the projector does not answer at ", HOST2, ": ", show(there.data))
	first = #datagrams()
	T:control("profile", { pj = PJ1, set = { ["udp.lkup_on_address_change"] = false } })
	T:move_projector(PJ1, HOST, { down_s = 1 })
	T:wait(4000)
	expect(heard(first, "^%%2LKUP=") == nil, "a notification came though udp.lkup_on_address_change was off")
	T:control("profile", { pj = PJ1, set = { ["udp.lkup_on_address_change"] = true } })
	local after = pjlink_exchange("nn1", "%1POWR ?\r", HOST)
	expect(after.data == GREETING .. "%1POWR=1\r", "the projector does not answer at its new address: ",
		show(after.data))
end)

address_check("address: one projector at two hosts (dual-homed) answers at both, from the address asked", function()
	T:route(HOST2, PJ1, "fake")  -- HOST routes to pj1 already: two labels, one projector
	local found, delivered = search()
	expect(delivered == 2, "the broadcast reached ", tostring(delivered), " addresses")
	local seen = {}
	for _, f in ipairs(found) do
		seen[f.host] = f.mac:upper()
	end
	expect(seen[HOST] == MAC:upper() and seen[HOST2] == MAC:upper(), "answers ", show(seen[HOST]), " and ",
		show(seen[HOST2]))
	local first = #datagrams()
	assert(T:udp_send(HOST, 4352, "%2SRCH\r", {}))
	T:run_until(function() return heard(first, "^%%2ACKN=") ~= nil end, WAIT_MS)
	local d = heard(first, "^%%2ACKN=")
	expect(d and d.from_host == HOST, "a search to ", HOST, " was answered from ", tostring(d and d.from_host))
	for index, host in ipairs({ HOST, HOST2 }) do
		local got = pjlink_exchange("dh" .. index, "%1POWR ?\r", host)
		expect(got.data == GREETING .. "%1POWR=1\r", "at ", host, ": ", show(got.data))
	end
end)

address_check("address: a move onto another projector's address is refused; a reset puts the fake back", function()
	T:route(HOST3, PJ2, "fake")
	for _, label in ipairs({ HOST3, "127.0.0.1", "10.0.2.255" }) do
		local ok, err = pcall(T.move_projector, T, PJ1, label)
		expect(not ok, "the move to ", label, " was taken")
		expect(tostring(err):find("already routed", 1, true) or tostring(err):find("not a projector", 1, true),
			"refused for another reason: ", tostring(err))
	end
	expect(state("host") == HOST, "a refused move changed the address to ", tostring(state("host")))
	T:move_projector(PJ1, HOST2)
	expect(state("host") == HOST2, "the move did not happen")
	T:control("reset", { pj = PJ1 })
	expect(state("host") == HOST, "after a reset the projector reports ", tostring(state("host")))
	-- ... and is reachable there, not at the address it left
	local back = pjlink_exchange("rs1", "%1POWR ?\r", HOST)
	expect(back.data == GREETING .. "%1POWR=1\r", "after the reset, at ", HOST, ": ", show(back.data))
	T:tcp_connect({ id = "rs2", host = HOST2, port = 4352 })
	T:wait(CONNECT_MS)
	expect(#of("rs2").kinds == 0, "the address it left answers: ", table.concat(of("rs2").kinds, ","))
	T:tcp_close("rs2")
end)

address_check("address: a forged datagram from a host nobody routed is heard as such", function()
	local first = #datagrams()
	local seq = T:control("mark", { label = "forgery" }).seq
	local n = T:inject_datagram(HOST3, "%2LKUP=" .. MAC:upper() .. "\r", { pj = PJ1 })
	expect(n == 1, "the forged datagram reached ", tostring(n), " sessions")
	expect(T:run_until(function() return heard(first, "^%%2LKUP=") ~= nil end, WAIT_MS), "the forgery was not heard")
	local d = heard(first, "^%%2LKUP=")
	expect(d.from_host == HOST3 and d.port == 4352 and d.from_port == 4352, "heard from ", tostring(d.from_host),
		":", tostring(d.from_port), " to ", tostring(d.port))
	-- PU8: the projector took no part: one control entry says so, and it sent nothing (no datagram_out)
	local sent = T:control_get("count", { pj = PJ1, kind = "datagram_out", since = seq }).count
	expect(sent == 0, "the log counts ", sent, " datagrams the projector sent")
	local logged = 0
	for _, e in ipairs(T:control_get("log", { pj = PJ1, kind = "control", since = seq, n = 50 }).entries) do
		if tostring(e.note or ""):find("^inject from " .. HOST3) then
			logged = logged + 1
		end
	end
	expect(logged == 1, "the log holds ", logged, " entries of the forgery")
	T:udp_unlisten(4352)
	expect(T:inject_datagram(HOST3, "%2LKUP=" .. MAC:upper() .. "\r", { pj = PJ1 }) == 0,
		"a forgery reached a driver that listens on nothing")
end)

T:close()
print(string.format("e2e: %d passed, %d failed, %d skipped", counts.pass, counts.fail, counts.skip))
os.exit(counts.fail == 0 and 0 or 1)
