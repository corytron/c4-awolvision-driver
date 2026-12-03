-- The Lua fake projector (tests/helpers/fake_projector.lua) and the network
-- hook it plugs into (tests/helpers/fake_c4.lua, fake.set_net_transport):
-- docs/fake-projector-design.md §7.5 and §9.3, with the firmware re-read
-- (docs/research/08-firmware-reread.md) winning for the ltv3500pro profile.
-- The hook is tested with a stub transport; the fake with its own clock, as
-- tests/spec/projector_scenarios_spec.lua drives it, and attached to a
-- runtime. Placeholders only.

local fake = require("helpers.fake_c4")
local FP = require("helpers.fake_projector")
local log = require("common.log")

-- The specs of rules that only need a short power change run on `round_timing` (the first design's round
-- timeline, no dialog: docs/fake-projector-design.md §1.8); the measured timeline of `ltv3500pro` has its own
-- group at the end ("the settling PR of 2026-12-03"), and the scenarios SC-DG and SC-MS pin it in both fakes.
local function new_pj(opts)
	local copy = {}
	for k, v in pairs(opts or {}) do copy[k] = v end
	copy.profile = copy.profile or "round_timing"
	return FP.new(copy)
end

local HOST, CONTROLLER = "10.0.2.160", "10.0.2.10"
local MAC, MAC_UPPER = "00:00:5e:00:53:01", "00:00:5E:00:53:01"
local PASSWORD = "TEST-PASSWORD-NOT-REAL"
local T0 = 1000000   -- the fake runtime's clock at the start

-- A transport that records every call and hands back the events a spec queues.
local function stub_transport()
	local t = { calls = {}, events = {}, listening = {} }
	local function rec(...) t.calls[#t.calls + 1] = { ... } end
	function t:tcp_connect(h) rec("tcp_connect", h.id, h.host, h.port) return true end
	function t:tcp_send(id, data) rec("tcp_send", id, data) return true end
	function t:tcp_close(id) rec("tcp_close", id) return true end
	function t:udp_send(host, port, data, opts) rec("udp_send", host, port, data, opts) return true end
	function t:udp_listen(port)
		rec("udp_listen", port)
		if self.listening[port] then return nil, "port in use" end
		self.listening[port] = true
		return true
	end
	function t:udp_unlisten(port) rec("udp_unlisten", port) self.listening[port] = nil return true end
	function t:next_due() return self.events[1] and self.events[1].at_ms end
	function t:take_due(now)
		local out = {}
		while self.events[1] and self.events[1].at_ms <= now do out[#out + 1] = table.remove(self.events, 1) end
		return out
	end
	function t:push(ev)
		local i = #self.events
		while i >= 1 and self.events[i].at_ms > ev.at_ms do i = i - 1 end
		table.insert(self.events, i + 1, ev)
	end
	function t:names()
		local out = {}
		for _, c in ipairs(self.calls) do out[#out + 1] = c[1] end
		return out
	end
	return t
end

-- A TCP client of the runtime that writes down every callback it gets.
local function tracked_client(c4, seen, opts)
	opts = opts or {}
	local client = c4:CreateTCPClient()
	client:OnConnect(function(c)
		seen[#seen + 1] = "connect@" .. (c4.now_ms - T0)
		if opts.read then c:ReadUntil(opts.read) end
		if opts.on_connect then opts.on_connect(c) end
	end)
	client:OnRead(function(c, data)
		seen[#seen + 1] = "read " .. data .. "@" .. (c4.now_ms - T0)
		if opts.on_read then opts.on_read(c, data) end
	end)
	client:OnDisconnect(function(_, code, msg)
		seen[#seen + 1] = "disconnect " .. tostring(code) .. " " .. tostring(msg)
	end)
	client:OnError(function(_, code, msg) seen[#seen + 1] = "error " .. tostring(code) .. " " .. tostring(msg) end)
	return client
end

-- Own-clock driving of the fake, as a scenario runner does it: every event in time order.
local function drive(pj, ms, on_event)
	local target = pj:now_ms() + ms
	for _ = 1, 100000 do
		local due = pj:next_due()
		if not due or due > target then break end
		if due > pj:now_ms() then pj:advance(due - pj:now_ms()) end
		for _, ev in ipairs(pj:take_due(pj:now_ms())) do
			if on_event then on_event(ev) end
		end
	end
	if target > pj:now_ms() then pj:advance(target - pj:now_ms()) end
	for _, ev in ipairs(pj:take_due(pj:now_ms())) do
		if on_event then on_event(ev) end
	end
end

local next_id = 0
local function new_id()
	next_id = next_id + 1
	return "s" .. next_id
end

-- One PJLink exchange on a new connection: connect, wait for the greeting (2 s), send the line (or
-- what line(greeting) answers), collect until the server ends the connection or 2 s pass.
local function pjlink(pj, line, opts)
	opts = opts or {}
	local id = new_id()
	local out = { connect = "silent", reply = "", ["end"] = "open", id = id }
	local waiting = opts.wait_ms or 2000
	local done = false
	local function on_event(ev)
		if ev.id ~= id then return end
		if ev.kind == "connected" then
			out.connect = "ok"
		elseif ev.kind == "refused" then
			out.connect, done = "refused", true
		elseif ev.kind == "data" and out.greeting == nil then
			out.greeting = ev.data
			local send = type(line) == "function" and line(ev.data) or line
			if send then pj:tcp_send(id, send) end
		elseif ev.kind == "data" then
			out.reply = out.reply .. ev.data
		elseif ev.kind == "closed" or ev.kind == "reset" then
			out["end"], done = ev.kind == "closed" and "fin" or "rst", true
		end
	end
	pj:tcp_connect({ id = id, host = opts.host or HOST, port = 4352 })
	local start = pj:now_ms()
	while not done and pj:now_ms() - start < waiting do drive(pj, 10, on_event) end
	if out["end"] == "open" and not opts.keep then pj:tcp_close(id) end
	return out
end

-- A kept 4660 connection: k:write(bytes[, same_ms]), k:wait(ms) -> the bytes that came, k:close().
local function k01(pj)
	local k = { id = new_id(), got = "", events = {} }
	function k.on_event(ev)
		if ev.id == k.id then
			k.events[#k.events + 1] = ev.kind
			if ev.kind == "data" then k.got = k.got .. ev.data end
		end
	end
	function k:write(bytes) pj:tcp_send(self.id, bytes) end
	function k:wait(ms)
		local before = #self.got
		drive(pj, ms or 1000, self.on_event)
		return self.got:sub(before + 1)
	end
	function k:close() pj:tcp_close(self.id) end
	pj:tcp_connect({ id = k.id, host = HOST, port = 4660 })
	drive(pj, 0, k.on_event)
	return k
end

-- A datagram to the projector; the datagram events that come back within `ms`.
local function datagram(pj, port, data, opts, ms)
	local got = {}
	pj:udp_send(HOST, port, data, opts or { source_port = 50123 })
	drive(pj, ms or 100, function(ev) if ev.kind == "datagram" then got[#got + 1] = ev end end)
	return got
end

-- The notifications sent since the last call for this fake (after `ms` more of its time).
local cursors = setmetatable({}, { __mode = "k" })
local function notified(pj, ms)
	drive(pj, ms or 0)
	local all = pj:notifications()
	local from = cursors[pj] or 0
	cursors[pj] = #all
	local out = {}
	for i = from + 1, #all do out[#out + 1] = all[i] end
	return out
end

-- A fake with notifications to the controller, listened for.
local function noisy(opts)
	opts = opts or {}
	opts.set = opts.set or {}
	opts.set["settings.notify_ip"] = CONTROLLER
	local pj = new_pj(opts)
	pj:udp_listen(4352)
	return pj
end

describe("the fake projector", function()
	before_each(function()
		log.sink = function() end
		fake.set_net_transport(nil)
	end)

	after_each(function()
		fake.set_net_transport(nil)
	end)

	describe("the network hook of the fake runtime", function()
		it("is record-only without a transport: every call recorded, nothing connects, no callback", function()
			local c4, env = fake.install_c4()
			local status = {}
			env.OnConnectionStatusChanged = function(...) status[#status + 1] = { ... } end
			env.OnServerDataIn = function() error("no data without a transport") end
			c4:CreateNetworkConnection(6001, HOST, "TCP")
			c4:NetConnect(6001, 4352)
			c4:SendToNetwork(6001, 4352, "%1POWR ?\r")
			c4:SendWOL(MAC)
			c4:SendBroadcast("%2SRCH\r", 4352)
			assert.is_true(c4:CreateServer(4352, "", true))
			local ok, err = c4:CreateServer(4352, "", true)
			assert.is_false(ok)
			assert.equal("string", type(err))
			local seen = {}
			local client = tracked_client(c4, seen)
			assert.equal(client, client:Connect(HOST, 4352))
			c4.advance(200000)
			assert.same({}, seen, "a connect without a transport never reports")
			assert.same({}, status)
			assert.same({ { 6001, 4352 } }, c4.calls_to("NetConnect"))
			assert.same({ { HOST, 4352 } }, c4.calls_to("TCPClient:Connect"))
			local ops = {}
			for _, r in ipairs(fake.net_record()) do ops[#ops + 1] = r.op end
			assert.same({ "udp_send", "udp_send", "udp_listen", "tcp_connect" }, ops, "what would have left")
		end)

		it("refuses a transport that lacks a method, and set_net_transport(nil) forgets everything", function()
			assert.has_error(function() fake.set_net_transport({ tcp_connect = function() end }) end)
			local t = stub_transport()
			fake.set_net_transport(t)
			assert.equal(t, fake.net_transport())
			fake.set_net_transport(nil)
			assert.is_nil(fake.net_transport())
			assert.same({}, fake.net_record())
		end)

		it("delivers a TCP client's connect, reads and disconnect in time order with the timers", function()
			local c4 = fake.install_c4()
			local t = stub_transport()
			fake.set_net_transport(t)
			local seen = {}
			local client = tracked_client(c4, seen, { read = "\r", on_read = function(c, data)
				if data:find("PJLINK") then
					c:Write("%1POWR ?\r")
					c:ReadUntil("\r")
				end
			end })
			assert.equal(client, client:Connect(HOST, "4352"))
			assert.same({ "tcp_connect", "t1", HOST, 4352 }, t.calls[1])
			c4:SetTimer(10, function() seen[#seen + 1] = "timer@" .. (c4.now_ms - T0) end)
			t:push({ at_ms = T0 + 10, kind = "connected", id = "t1" })
			t:push({ at_ms = T0 + 10, kind = "data", id = "t1", data = "PJLINK 0 \r" })
			c4.advance(12)
			assert.same({ "timer@10", "connect@10", "read PJLINK 0 \r@10" }, seen, "the timer first at one millisecond")
			assert.same({ "tcp_send", "t1", "%1POWR ?\r" }, t.calls[2])
			t:push({ at_ms = T0 + 20, kind = "data", id = "t1", data = "%1POWR=1\r" })
			t:push({ at_ms = T0 + 20, kind = "closed", id = "t1" })
			c4.advance(20)
			assert.same({ "timer@10", "connect@10", "read PJLINK 0 \r@10", "read %1POWR=1\r@20", "disconnect 0 " }, seen)
			assert.same({ ip = HOST, port = 4352 }, client:GetRemoteAddress())
			assert.equal(CONTROLLER, client:GetLocalAddress().ip)
		end)

		it("reads with ReadUntil (a string, a function), ReadUpTo and ReadAtLeast; data waits for a request", function()
			local c4 = fake.install_c4()
			local t = stub_transport()
			fake.set_net_transport(t)
			local seen = {}
			local client = tracked_client(c4, seen)
			client:Connect(HOST, 4660)
			t:push({ at_ms = T0 + 1, kind = "connected", id = "t1" })
			t:push({ at_ms = T0 + 2, kind = "data", id = "t1", data = "abc\r\rdef" })
			c4.advance(5)
			assert.same({ "connect@1" }, seen, "no read was asked for: the data waits")
			client:ReadUntil(function(data)
				local i = data:find("[\r\n]")
				if not i then return false end
				return true, i, "<" .. data:sub(1, i - 1) .. ">"
			end)
			c4.advance(0)
			assert.equal("read <abc>@5", seen[2], "the function's count and replacement")
			client:ReadUntil(function(data)
				if data:sub(1, 1) == "\r" then return false, 1 end   -- not fulfilled, one byte dropped
				return false
			end)
			c4.advance(0)
			assert.equal(2, #seen)
			client:ReadUpTo(2)
			c4.advance(0)
			assert.equal("read de@5", seen[3])
			client:ReadAtLeast(3)
			t:push({ at_ms = T0 + 6, kind = "data", id = "t1", data = "g" })
			c4.advance(1)
			assert.equal(3, #seen, "one byte short")
			t:push({ at_ms = T0 + 7, kind = "data", id = "t1", data = "hi" })
			c4.advance(1)
			assert.equal("read fghi@7", seen[4])
			assert.is_nil(client:ReadUpTo(0))
		end)

		it("reports a refused connect as OnError 111; Close cancels a pending connect, then nothing fires", function()
			local c4 = fake.install_c4()
			local t = stub_transport()
			fake.set_net_transport(t)
			local seen = {}
			tracked_client(c4, seen):Connect(HOST, 4352)
			t:push({ at_ms = T0 + 1, kind = "refused", id = "t1" })
			c4.advance(5)
			assert.same({ "error 111 Connection refused" }, seen)
			local pending = {}
			local client = tracked_client(c4, pending)
			client:Connect(HOST, 4352)
			assert.is_nil(client:Connect(HOST, 4352), "a request already in progress")
			client:Close(false)
			assert.same({}, pending, "OnError comes later, never inside Close")
			t:push({ at_ms = T0 + 6, kind = "connected", id = "t2" })
			c4.advance(5)
			assert.same({ "error 125 Operation canceled" }, pending, "one OnError, and the late connect is ignored")
			assert.same({ "tcp_close", "t2" }, t.calls[#t.calls])
			local open = {}
			local c = tracked_client(c4, open)
			c:Connect(HOST, 4660)
			t:push({ at_ms = T0 + 11, kind = "connected", id = "t3" })
			c4.advance(1)
			c:ReadUntil("\r")
			c:Close(true)
			local sent = #t.calls
			c:Write("k01sU000\r")
			assert.equal(sent, #t.calls, "nothing is written after Close")
			t:push({ at_ms = T0 + 12, kind = "data", id = "t3", data = "k01y\r" })
			t:push({ at_ms = T0 + 12, kind = "closed", id = "t3" })
			c4.advance(5)
			assert.same({ "connect@11" }, open, "nothing fires after Close")
		end)

		it("never reports a connect c4.net_never_report names, nor one the transport never answers", function()
			local c4 = fake.install_c4()
			local t = stub_transport()
			fake.set_net_transport(t)
			c4.net_never_report = function(host) return host == HOST end
			local seen = {}
			tracked_client(c4, seen):Connect(HOST, 4352)
			tracked_client(c4, seen):Connect("10.0.2.161", 4352)
			c4.advance(300000)
			assert.same({}, seen)
			assert.same({ "tcp_connect" }, t:names(), "only the other host reached the transport")
		end)

		it("answers Connect with nil for a service name or a special host; Option takes three names", function()
			local c4 = fake.install_c4()
			local client = c4:CreateTCPClient()
			assert.is_nil(client:Connect(HOST, "http"))
			assert.is_nil(client:Connect("!loopback", 80))
			assert.equal(client, client:Option("nodelay", true))
			assert.equal(client, client:Option("keepalive", true))
			assert.equal(client, client:Option("linger", true, 0))
			assert.is_nil(client:Option("linger", true))
			assert.is_nil(client:Option("reuseaddr", true))
			assert.same({ value = true }, client.options.nodelay)
			assert.same({ { "nodelay", true }, { "keepalive", true }, { "linger", true, 0 }, { "linger", true },
				{ "reuseaddr", true } }, c4.calls_to("TCPClient:Option"))
		end)

		it("SendWOL broadcasts the 102-byte packet on port 9, or the port given, for both MAC forms", function()
			local c4 = fake.install_c4()
			local t = stub_transport()
			fake.set_net_transport(t)
			c4:SendWOL(MAC)
			c4:SendWOL("00005E005301", 7)
			c4:SendWOL("00-00-5e-00-53-01")
			local raw = "\0\0\94\0\83\1"
			local packet = string.rep("\255", 6) .. string.rep(raw, 16)
			assert.equal(2, #t.calls, "a MAC in neither documented form sends nothing")
			for i, port in ipairs({ 9, 7 }) do
				local call = t.calls[i]
				assert.equal("udp_send", call[1])
				assert.equal("255.255.255.255", call[2])
				assert.equal(port, call[3])
				assert.equal(102, #call[4])
				assert.equal(packet, call[4])
				assert.is_true(call[5].broadcast)
			end
			assert.equal(FP.magic_packet(MAC), packet)
		end)

		it("SendBroadcast sends to the directed broadcast, from its source port only on OS 4", function()
			local c4 = fake.install_c4()
			local t = stub_transport()
			fake.set_net_transport(t)
			c4:SendBroadcast("%2SRCH\r", 4352, 4352)
			c4.director_version = table.concat({ 4, 0, 0, 1 }, ".") -- an OS version, not an address
			c4:SendBroadcast("%2SRCH\r", 4352, 4352)
			assert.equal("10.0.2.255", t.calls[1][2])
			assert.not_equal(4352, t.calls[1][5].source_port, "OS 3: the sourcePort is not there yet")
			assert.equal(4352, t.calls[2][5].source_port)
		end)

		it("UDP CreateServer listens through the transport, one listener per port; OnServerDataIn; DestroyServer", function()
			local c4, env = fake.install_c4()
			local t = stub_transport()
			fake.set_net_transport(t)
			local got, status = {}, {}
			env.OnServerDataIn = function(...) got[#got + 1] = { ... } end
			env.OnServerStatusChanged = function(...) status[#status + 1] = { ... } end
			assert.is_true(c4:CreateServer(4352, "", true))
			assert.is_true(c4:CreateServer(4353, "", true, "pjlink"))
			local ok = c4:CreateServer(4352, "", true)
			assert.is_false(ok)
			t.listening[9999] = true
			assert.is_false((c4:CreateServer(9999, "", true)), "the transport's listener is taken")
			c4.advance(0)
			assert.same({ { 4352, "ONLINE" }, { 4353, "ONLINE", "pjlink" } }, status)
			local handle = c4.servers[4352].handle
			t:push({ at_ms = T0 + 5, kind = "datagram", port = 4352, data = "%2LKUP=" .. MAC_UPPER .. "\r",
				from_host = HOST, from_port = 40001 })
			t:push({ at_ms = T0 + 5, kind = "datagram", port = 4353, data = "x", from_host = HOST, from_port = 4352 })
			t:push({ at_ms = T0 + 5, kind = "datagram", port = 5000, data = "nobody", from_host = HOST, from_port = 1 })
			c4.advance(5)
			assert.same({ { handle, "%2LKUP=" .. MAC_UPPER .. "\r", HOST, 40001 },
				{ c4.servers[4353].handle, "x", HOST, 4352, "pjlink" } }, got)
			c4:DestroyServer(4352)
			assert.is_nil(t.listening[4352])
			t:push({ at_ms = T0 + 6, kind = "datagram", port = 4352, data = "late", from_host = HOST, from_port = 1 })
			c4.advance(1)
			assert.equal(2, #got)
			c4:DestroyServer()
			assert.same({}, c4.servers)
		end)

		it("NetConnect routes an identified binding: ONLINE, data (its sender from OS 4), OFFLINE", function()
			local c4, env = fake.install_c4()
			local t = stub_transport()
			fake.set_net_transport(t)
			local seen = {}
			env.OnNetworkBindingChanged = function(...) seen[#seen + 1] = { "bound", ... } end
			env.OnConnectionStatusChanged = function(...) seen[#seen + 1] = { "status", ... } end
			env.ReceivedFromNetwork = function(...) seen[#seen + 1] = { "data", ... } end
			c4:NetConnect(6001, 4352)
			assert.same({}, t.calls, "no address: nothing")
			fake.identify_network(env, 6001, HOST, MAC_UPPER)
			assert.equal(HOST, c4:GetBindingAddress(6001))
			assert.equal(MAC_UPPER, c4:GetDeviceMAC(6001))
			c4:NetConnect(6001, 4352)
			c4:SendToNetwork(6001, 4352, "lost")
			t:push({ at_ms = T0 + 3, kind = "connected", id = t.calls[1][2] })
			t:push({ at_ms = T0 + 4, kind = "data", id = t.calls[1][2], data = "PJLINK 0 \r" })
			c4.advance(5)
			c4:SendToNetwork(6001, 4352, "%1POWR ?\r")
			c4.director_version = table.concat({ 4, 1, 0, 1 }, ".") -- an OS version, not an address
			t:push({ at_ms = T0 + 6, kind = "data", id = t.calls[1][2], data = "%1POWR=1\r" })
			c4.advance(1)
			c4:NetDisconnect(6001, 4352)
			c4.advance(0)
			assert.same({ { "bound", 6001, true }, { "status", 6001, 4352, "ONLINE" }, { "data", 6001, 4352, "PJLINK 0 \r" },
				{ "data", 6001, 4352, "%1POWR=1\r", HOST }, { "status", 6001, 4352, "OFFLINE" } }, seen)
			assert.same({ "tcp_connect", "tcp_send", "tcp_close" }, t:names(), "the write before ONLINE was lost")
			assert.equal("%1POWR ?\r", t.calls[2][3])
		end)

		it("a UDP NetConnect sends from its own port and hears the replies sent there; MIRROR_UDP_PORT", function()
			local c4, env = fake.install_c4()
			local t = stub_transport()
			fake.set_net_transport(t)
			local seen = {}
			env.OnConnectionStatusChanged = function(...) seen[#seen + 1] = { ... } end
			env.ReceivedFromNetwork = function(...) seen[#seen + 1] = { ... } end
			c4:CreateNetworkConnection(6002, "255.255.255.255", "UDP")
			c4:NetConnect(6002, 4352, "UDP")
			c4.advance(0)
			c4:SendToNetwork(6002, 4352, "%2SRCH\r")
			local call = t.calls[1]
			assert.same({ "udp_send", "255.255.255.255", 4352, "%2SRCH\r" }, { call[1], call[2], call[3], call[4] })
			assert.is_true(call[5].broadcast)
			t:push({ at_ms = T0 + 1, kind = "datagram", port = call[5].source_port, data = "%2ACKN=" .. MAC_UPPER,
				from_host = HOST, from_port = 4352 })
			c4.advance(1)
			assert.same({ { 6002, 4352, "ONLINE" }, { 6002, 4352, "%2ACKN=" .. MAC_UPPER } }, seen)
			c4:CreateNetworkConnection(6003, HOST, "UDP")
			c4:NetPortOptions(6003, 4352, "UDP", { MIRROR_UDP_PORT = true })
			c4:NetConnect(6003, 4352)
			c4.advance(0)
			c4:SendToNetwork(6003, 4352, "%2SRCH")
			assert.equal(4352, t.calls[2][5].source_port)
		end)

		it("answers the binding, MAC, controller and status calls from what a spec set", function()
			local c4, env = fake.install_c4()
			assert.is_nil(c4:GetBindingAddress(6001))
			assert.is_nil(c4:GetDeviceMAC(6001))
			c4:SetBindingAddress(6001, "10.0.2.161")
			assert.equal("10.0.2.161", c4:GetBindingAddress(6001))
			fake.set_device_mac(env, 6001, MAC_UPPER)
			assert.equal(MAC_UPPER, c4:GetDeviceMAC(6001))
			fake.set_device_mac(env, 6001, nil)
			assert.is_nil(c4:GetDeviceMAC(6001))
			assert.equal(CONTROLLER, c4:GetControllerNetworkAddress())
			c4:SetBindingStatus(6001, "online")
			assert.equal("online", c4.binding_status[6001])
			assert.same({ { 6001, "online" } }, c4.calls_to("SetBindingStatus"))
			fake.identify_network(env, 6001, nil)
			assert.is_nil(c4:GetBindingAddress(6001))
		end)

		it("Hash answers MD5 in hex, base64 or raw; GetSupportedDigests lists it until a spec takes it away", function()
			local c4 = fake.install_c4()
			assert.same({ MD5 = { Size = 16 } }, c4:GetSupportedDigests())
			assert.equal("d41d8cd98f00b204e9800998ecf8427e", c4:Hash("MD5", "", { return_encoding = "HEX" }))
			-- The PJLink specification's example: seed 498e4a67, password JBMIAProjectorLink.
			assert.equal("5d8409bc1c3fa39749434aa3a5c38682",
				c4:Hash("MD5", "498e4a67JBMIAProjectorLink", { return_encoding = "HEX", data_encoding = "NONE" }))
			assert.equal("1B2M2Y8AsgTpgAmY7PhCfg==", c4:Hash("MD5", "", { return_encoding = "BASE64" }))
			assert.equal(16, #c4:Hash("MD5", "abc", { return_encoding = "NONE" }))
			assert.equal(c4:Hash("MD5", "abc", { return_encoding = "HEX" }),
				c4:Hash("MD5", "616263", { return_encoding = "HEX", data_encoding = "HEX" }))
			local none, err = c4:Hash("SHA256", "x", { return_encoding = "HEX" })
			assert.is_nil(none)
			assert.equal("string", type(err))
			assert.has_error(function() c4:Hash("MD5", "x") end)
			c4.digests = {}
			assert.same({}, c4:GetSupportedDigests())
			assert.is_nil((c4:Hash("MD5", "x", { return_encoding = "HEX" })))
		end)
	end)

	describe("profiles", function()
		it("resolves every named profile; fixed keeps the design's PJLink, the others change one string", function()
			local fixture = FP.load_fixture()
			for name in pairs(fixture.profiles) do
				assert.equal(name, FP.resolve(nil, name).name)
			end
			local ltv, fixed = FP.resolve(nil, "ltv3500pro"), FP.resolve(nil, "fixed")
			assert.equal("firmware", ltv.switches["pjlink.reply_class"])
			assert.equal("echo", fixed.switches["pjlink.reply_class"])
			assert.equal("kept", fixed.switches["pjlink.sessions"])
			assert.equal("2", fixed.identity.clss)
			assert.equal("LTV-2500", FP.resolve(nil, "other_model").identity.inf2)
			local other = FP.resolve(nil, "other_line")
			assert.equal("Aetherion", other.identity.inf2)
			assert.is_false(other.switches["k01.enabled"])
		end)

		it("knows exactly the fixture's switches, and every value the fixture gives them", function()
			local switches = FP.load_fixture().profiles.ltv3500pro.switches
			local mine, theirs = {}, {}
			for key in pairs(FP.SWITCHES) do mine[#mine + 1] = key end
			for key in pairs(switches) do theirs[#theirs + 1] = key end
			table.sort(mine)
			table.sort(theirs)
			assert.same(theirs, mine)
		end)

		it("refuses an unknown key or switch, a wrong type, a value off its list, a cycle, a frame without source", function()
			local fixture = FP.load_fixture()
			local function refuses(set)
				assert.has_error(function() FP.resolve(fixture, "ltv3500pro", set) end)
			end
			refuses({ ["identity.colour"] = "red" })
			refuses({ ["switches.pjlink.no_such"] = true })
			refuses({ ["settings.pjlink"] = "yes" })
			refuses({ ["switches.pjlink.sessions"] = "sometimes" })
			refuses({ ["switches.volume.max"] = "loud" })
			local cyclic = { version = 1, k01_table = {}, profiles = {
				a = { base = "b", set = {} }, b = { base = "a", set = {} } } }
			assert.has_error(function() FP.resolve(cyclic, "a") end)
			local stripped = FP.resolve(fixture, "ltv3500pro")
			stripped.k01_queries.power.source = nil
			local marked = { version = 1, k01_table = fixture.k01_table, profiles = {
				ltv3500pro = stripped,
				guess = { base = "ltv3500pro", set = { ["k01_queries.power.frame"] = "k01sGUESS\r" } } } }
			assert.has_error(function() FP.resolve(marked, "guess") end, nil, "a frame set in the fixture needs a source")
			-- The fixture's power query is marked R1; a frame set on a query without a source is refused.
			local unmarked = FP.resolve(fixture, "ltv3500pro")
			unmarked.k01_queries.power.source = nil
			unmarked.k01_queries.power.frame = "k01sGUESS\r"
			assert.has_error(function()
				FP.resolve({ version = 1, k01_table = {}, profiles = { ltv3500pro = unmarked } }, "ltv3500pro")
			end)
			-- A run's set may carry a stand-in, named as such.
			local p = FP.resolve(fixture, "ltv3500pro", { ["k01_queries.power.frame"] = "TEST-ONLY-POWER?\r" })
			assert.equal("TEST-ONLY-POWER?\r", p.k01_queries.power.frame)
		end)

		it("computes MD5 as RFC 1321 does", function()
			local vectors = {
				{ "", "d41d8cd98f00b204e9800998ecf8427e" },
				{ "a", "0cc175b9c0f1b6a831c399e269772661" },
				{ "abc", "900150983cd24fb0d6963f7d28e17f72" },
				{ "message digest", "f96b697d7cb7938d525a2f31aaf161d0" },
				{ "abcdefghijklmnopqrstuvwxyz", "c3fcd3d76192e4007dfb496cca67e13b" },
				{ "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789", "d174ab98d277d9f5a5611c2c9f419d9f" },
				{ string.rep("1234567890", 8), "57edf4a22be3c955ac49da2e2107b67a" },
			}
			for _, v in ipairs(vectors) do assert.equal(v[2], FP.md5_hex(v[1])) end
		end)
	end)

	describe("PJLink (08 R2 in ltv3500pro)", function()
		it("greets, answers one line and closes with a FIN (PJ1, PJ9, PJ16)", function()
			local pj = new_pj()
			local r = pjlink(pj, "%1POWR ?\r")
			assert.same({ "ok", "PJLINK 0 \r", "%1POWR=1\r", "fin" }, { r.connect, r.greeting, r.reply, r["end"] })
			assert.equal("%2POWR=1\r", pjlink(pj, "%2POWR ?\r").reply, "POWR: class 1 only when asked in class 1")
			assert.equal(2, pj:count({ kind = "rx", cmd = "POWR ?" }))
		end)

		it("gives each command its fixed reply class (08 R2.2)", function()
			local pj = new_pj()
			assert.equal("%1NAME=AWOL\r", pjlink(pj, "%2NAME ?\r").reply)
			assert.equal("%1INF2=LTV-3500Pro\r", pjlink(pj, "%2INF2 ?\r").reply)
			assert.equal("%1CLSS=CLASS2\r", pjlink(pj, "%2CLSS ?\r").reply)
			assert.equal("%1AVMT=11\r", pjlink(pj, "%2AVMT ?\r").reply, "a fresh database answers 11")
			assert.equal("%2SVER=V1.00.1A.20250506\r", pjlink(pj, "%1SVER ?\r").reply)
			assert.equal("%2RRES=3840 2160\r", pjlink(pj, "%1RRES ?\r").reply)
			assert.equal("%2IRES=3840 2160\r", pjlink(pj, "%1IRES ?\r").reply)
			assert.equal("%9INST=31 32 33 34\r", pjlink(pj, "%9INST ?\r").reply, "INST echoes the class")
			assert.equal("%1NAME=AWOL\r", pjlink(pj, "%1NAME whatever\r").reply, "the parameter is ignored")
			assert.equal("%1INPT=31\r", pjlink(pj, "%1INPT ?\r").reply)
		end)

		it("ends RCNC replies in two CRs after the injection; 9 is ERR2, a non-digit closes", function()
			local pj = new_pj()
			local t0 = pj:now_ms()
			local r = pjlink(pj, "%1RCNC 7\r")
			assert.equal("%2RCNC=OK\r\r", r.reply)
			assert.equal("settings", pj:get("foreground"))
			local tx = pj:log({ kind = "tx", conn = "p1" })[1]
			assert.equal(5 + 50, tx.t_ms - (t0 - pj.t0), "reply_ms plus key_inject_ms")
			assert.same({ key = "settings", channel = "pjlink" }, pj:get("keys")[1])
			assert.equal("%2RCNC=ERR2\r\r", pjlink(pj, "%2RCNC 9\r").reply)
			local x = pjlink(pj, "%2RCNC x\r")
			assert.same({ "", "fin" }, { x.reply, x["end"] })
			assert.equal("%2RCNC=OK\r\r", pjlink(pj, "%2RCNC 45\r").reply, "only character 7 counts: 4 is dpad_center")
		end)

		it("never answers SVOL: 1 is a step up, anything else a step down (08 R2.2)", function()
			local pj = new_pj()
			local r = pjlink(pj, "%2SVOL 1\r")
			assert.same({ "", "fin" }, { r.reply, r["end"] })
			assert.equal(21, pj:get("volume"))
			pjlink(pj, "%2SVOL ?\r")
			pjlink(pj, "%2SVOL 0\r")
			assert.equal(19, pj:get("volume"))
		end)

		it("takes INPT pairs by pattern: an unknown valid one selects HDMI 1; INPT ? outside LiveTV is ERR3", function()
			local pj = noisy()
			assert.equal("%1INPT=OK\r", pjlink(pj, "%1INPT 32\r").reply)
			assert.equal("hdmi2", pj:get("source"))
			assert.same({ "%2INPT=32\r" }, notified(pj))
			assert.equal("%2INPT=OK\r", pjlink(pj, "%2INPT 35\r").reply)
			assert.equal("hdmi1", pj:get("source"))
			assert.equal("%2INPT=OK\r", pjlink(pj, "%2INPT 3A\r").reply, "a letter after a class other than 1")
			local closed = pjlink(pj, "%1INPT 3A\r")
			assert.same({ "", "fin" }, { closed.reply, closed["end"] })
			assert.same({ "", "fin" }, { pjlink(pj, "%1INPT 71\r").reply, "fin" })
			pj:key("home")
			assert.equal("%1INPT=ERR3\r", pjlink(pj, "%1INPT ?\r").reply)
		end)

		it("reads POWR by its last character: POWR 10 shuts the projector down after the reply (PW3)", function()
			local pj = new_pj()
			assert.equal("%1POWR=OK\r", pjlink(pj, "%1POWR 21\r").reply)
			assert.equal("on", pj:get("power"))
			assert.same({ "power:store_1" }, { pj:actions()[1].action })
			local r = pjlink(pj, "%1POWR 10\r")
			assert.equal("%1POWR=OK\r", r.reply)
			assert.equal("shutting_down", pj:get("power"))
			local entries = pj:log({ conn = r.id and nil, kind = "tx" })
			assert.truthy(#entries >= 2)
			drive(pj, 10000)
			assert.equal("off", pj:get("power"))
			assert.equal(1, pj:count({ action = "power:shutdown" }))
		end)

		it("drops the text before the first %; a line with no % or shorter than 7 from it closes", function()
			local pj = new_pj()
			assert.equal("%1NAME=AWOL\r", pjlink(pj, "\0\0junk%1NAME ?\r").reply)
			for _, line in ipairs({ "NAME ?\r", "%1NAME\r", "%1name ?\r" }) do
				local r = pjlink(pj, line)
				assert.same({ "", "fin" }, { r.reply, r["end"] }, line)
			end
			assert.equal("%1NAME=AWOL\r", pjlink(pj, "%1NAME ?\n").reply, "LF ends a line")
			assert.equal("%1NAME=AWOL\r", pjlink(pj, "%1NAME ?\r\n").reply, "so does CR LF")
		end)

		it("reads one line: a second in the same write is discarded (FIN), one sent after the read an RST (PJ5)", function()
			local pj = new_pj()
			local r = pjlink(pj, "%1NAME ?\r%1INF1 ?\r")
			assert.same({ "%1NAME=AWOL\r", "fin" }, { r.reply, r["end"] })
			assert.equal(1, pj:count({ kind = "rx", verdict = "discarded" }))
			local id = new_id()
			local ended
			pj:tcp_connect({ id = id, host = HOST, port = 4352 })
			drive(pj, 0)
			pj:tcp_send(id, "%1POWR ?\r")
			drive(pj, 1)   -- the server has read the line
			pj:tcp_send(id, "%1NAME ?\r")
			drive(pj, 100, function(ev)
				if ev.id == id and (ev.kind == "closed" or ev.kind == "reset") then ended = ev.kind end
			end)
			assert.equal("reset", ended)
		end)

		it("serves one connection at a time: an idle client holds every other's greeting (PJ1 to PJ4)", function()
			local pj = new_pj()
			local idle = new_id()
			pj:tcp_connect({ id = idle, host = HOST, port = 4352 })
			drive(pj, 10)
			local waiting = pjlink(pj, "%1POWR ?\r", { wait_ms = 2000, keep = true })
			assert.same({ "ok", nil }, { waiting.connect, waiting.greeting }, "connected, no greeting while held")
			pj:tcp_close(idle)
			local got = {}
			drive(pj, 100, function(ev) if ev.id == waiting.id then got[#got + 1] = ev.kind .. ":" .. tostring(ev.data) end end)
			assert.same({ "data:PJLINK 0 \r" }, got, "served once the holder left")
			assert.equal(1, pj:count({ kind = "end", how = "leak" }), "PJ4: an end of file before a line")
		end)

		it("asks for a digest with a password: good, wrong, no timeout, and a line with no % kills the server", function()
			local pj = noisy({ set = { ["settings.password"] = PASSWORD } })
			local function digest(greeting)
				local seed = greeting:match("^PJLINK 1 (%x+)\r$")
				assert.truthy(seed and #seed == 8 and seed == seed:lower(), greeting)
				return FP.md5_hex(seed .. PASSWORD):upper() .. "%1POWR ?\r"
			end
			local good = pjlink(pj, digest)
			assert.equal("%1POWR=1\r", good.reply)
			local rx = pj:log({ kind = "rx" })
			assert.equal("<digest ok>%1POWR ?\\r", rx[#rx].bytes)
			local wrong = pjlink(pj, string.rep("0", 32) .. "%1POWR ?\r")
			assert.same({ "PJLINK ERRA\r", "fin" }, { wrong.reply, wrong["end"] })
			local quiet = pjlink(pj, nil, { wait_ms = 60000 })
			assert.same({ "ok", "open" }, { quiet.connect, quiet["end"] }, "no authentication timeout (08 R2.1)")
			local dead = pjlink(pj, "%1POWR ?\r")   -- a line with no digest before its %
			assert.equal("PJLINK ERRA\r", dead.reply)
			local fatal = pjlink(pj, "garbage\r")
			assert.same({ "", "fin" }, { fatal.reply, fatal["end"] })
			assert.equal(1, pj:count({ verdict = "server_died" }))
			assert.equal("refused", pj:get("ports.pjlink"))
			assert.equal("silent", pj:get("ports.udp"))
			pj:event("connectivity_change", { down_s = 1 })
			drive(pj, 1000)
			assert.equal("serve", pj:get("ports.pjlink"), "the service is created again at a connectivity change")
			assert.same({ "%2POWR=1\r", "%2LKUP=" .. MAC_UPPER .. "\r" }, notified(pj), "a new process")
		end)

		it("follows the specification in the fixed profile (PJ11, PJ14, PJ15, §2.5)", function()
			local pj = new_pj({ profile = "fixed" })
			assert.equal("%1ZZZZ=ERR1\r", pjlink(pj, "%1ZZZZ ?\r").reply)
			assert.equal("%1INPT=ERR2\r", pjlink(pj, "%1INPT 35\r").reply)
			assert.equal("%1CLSS=2\r", pjlink(pj, "%1CLSS ?\r").reply)
			assert.equal("%2RCNC=OK\r", pjlink(pj, "%2RCNC 1\r").reply)
			assert.equal("%1AVMT=30\r", pjlink(pj, "%1AVMT ?\r").reply)
			-- Kept sessions: two lines on one connection, closed after 30 s without one.
			local id = new_id()
			local got, ended = "", nil
			local function on_event(ev)
				if ev.id ~= id then return end
				if ev.kind == "data" then got = got .. ev.data end
				if ev.kind == "closed" or ev.kind == "reset" then ended = pj:now_ms() end
			end
			pj:tcp_connect({ id = id, host = HOST, port = 4352 })
			drive(pj, 10, on_event)
			pj:tcp_send(id, "%1POWR ?\r")
			drive(pj, 100, on_event)
			pj:tcp_send(id, "%2NAME ?\r")
			local sent = pj:now_ms()
			drive(pj, 31000, on_event)
			assert.equal("PJLINK 0 \r%1POWR=1\r%2NAME=AWOL\r", got)
			assert.truthy(ended and ended - sent >= 30000, "closed after session_idle_s")
			pj:set("settings.password", PASSWORD)
			local timeout = pjlink(pj, nil, { wait_ms = 31000 })
			assert.equal("PJLINK ERRA\r", timeout.reply, "PJ10's timeout in the design's profile")
		end)

		it("stores AVMT as received and replies before acting (AV3, AV4, AV5)", function()
			local pj = new_pj()
			assert.equal("%1AVMT=OK\r", pjlink(pj, "%2AVMT 31\r").reply)
			assert.same({ false, true }, { pj:get("laser"), pj:get("muted") })
			assert.equal("%1AVMT=31\r", pjlink(pj, "%1AVMT ?\r").reply)
			pj:key("mute")
			assert.equal("%1AVMT=31\r", pjlink(pj, "%1AVMT ?\r").reply, "the remote does not change it")
			assert.same({ "", "fin" }, { pjlink(pj, "%1AVMT 12\r").reply, "fin" })
		end)
	end)

	describe("power, sources and settings (§1)", function()
		it("goes to standby on the 4660 power key, wakes on a magic packet, and POWRs and LKUPs (PW2, PW4, PW6)", function()
			local pj = noisy()
			local k = k01(pj)
			k:write("k01s`000\r")
			assert.equal("k01y\r", k:wait(10))
			local rx = pj:log({ kind = "rx", server = "k01" })[1]
			local ack = pj:log({ kind = "tx", server = "k01" })[1]
			local exec = pj:log({ kind = "exec", action = "power:standby_key" })[1]
			assert.equal(rx.seq + 1, exec.seq, "the effect is logged as it runs, right after the read")
			assert.equal(rx.t_ms, ack.t_ms, "the ACK goes at once, before the injection's time (reply_first)")
			drive(pj, 2000, k.on_event)
			assert.equal("standby", pj:get("power"))
			assert.same({ pjlink = "silent", k01 = "silent", udp = "silent" }, pj:get("ports"))
			assert.equal("silent", pjlink(pj, "%1POWR ?\r", { wait_ms = 500 }).connect)
			assert.equal("woke", (pj:wol_in(FP.magic_packet(MAC))))
			drive(pj, 2999)
			assert.equal("silent", pj:get("ports.pjlink"))
			drive(pj, 1)
			assert.equal("refused", pj:get("ports.pjlink"))
			assert.same({ "%2POWR=1\r", "%2LKUP=" .. MAC_UPPER .. "\r" }, notified(pj),
				"a wake from standby sends both (notify.powr_at_resume: UNIT, C12)")
			drive(pj, 1000)
			assert.equal("serve", pj:get("ports.pjlink"))
			assert.equal("boot", pj:get("foreground"))
			drive(pj, 1000)
			assert.same({ "on", "livetv" }, { pj:get("power"), pj:get("foreground") })
			assert.equal("ignored", (pj:wol_in(FP.magic_packet(MAC))))
		end)

		it("a resume sends %2POWR=1 once per process when notify.powr_at_resume is off (08 R2.4)", function()
			local pj = noisy({ start = "standby", set = { ["switches.notify.powr_at_resume"] = false } })
			pj:wol_in(FP.magic_packet(MAC))
			drive(pj, 5000)
			assert.same({ "%2LKUP=" .. MAC_UPPER .. "\r" }, notified(pj))
		end)

		it("shuts down in full on POWR 0, ignores Wake-on-LAN from off, cold-boots on the remote (PW3, PW5)", function()
			local pj = noisy({ set = { ["switches.wol.from_off"] = false } })
			pjlink(pj, "%1POWR 0\r")
			drive(pj, 10000)
			assert.equal("off", pj:get("power"))
			local verdict, reason = pj:wol_in(FP.magic_packet(MAC))
			assert.same({ "ignored", "not from off" }, { verdict, reason })
			pj:key("power")
			assert.equal("booting", pj:get("power"))
			drive(pj, 40000)
			assert.same({ "%2POWR=1\r", "%2LKUP=" .. MAC_UPPER .. "\r" }, notified(pj), "a new process sends both")
			drive(pj, 5000)
			assert.equal("on", pj:get("power"))
			assert.equal(1, pj:count({ action = "power:cold_boot" }))
		end)

		it("abandons connections at mains off and resets them at the next wake (PW8, PJ8)", function()
			local pj = new_pj({ set = { ["switches.mains.after"] = "boot" } })
			local k = k01(pj)
			pj:event("mains_off")
			assert.same({ pjlink = "silent", k01 = "silent", udp = "silent" }, pj:get("ports"))
			assert.same({ "ignored", "mains off" }, { pj:wol_in(FP.magic_packet(MAC)) })
			pj:event("mains_on")
			drive(pj, 39999, k.on_event)
			assert.same({ "connected" }, k.events)
			drive(pj, 1, k.on_event)
			assert.same({ "connected", "reset" }, k.events, "reset when the network comes up")
		end)

		it("comes back from a firmware update with its settings reset and PJLink off (PW9, ST7)", function()
			local pj = new_pj()
			pj:event("firmware_update", { sver = "V1.00.1B.20260101" })
			drive(pj, 10000 + 120000 + 45000)
			assert.equal("on", pj:get("power"))
			assert.equal("V1.00.1B.20260101", pj:get("identity.sver"))
			assert.same({ false, false }, { pj:get("settings.pjlink"), pj:get("settings.wol") })
			assert.same({ pjlink = "refused", k01 = "serve", udp = "silent" }, pj:get("ports"))
			assert.has_error(function() new_pj({ start = "standby" }):event("factory_reset") end)
		end)

		it("keeps an established 4660 connection through a link drop and LKUPs after it (PW11)", function()
			local pj = noisy()
			local k = k01(pj)
			pj:event("connectivity_change", { down_s = 2 })
			assert.equal("silent", pj:get("ports.k01"))
			k:write("k01sU000\r")
			assert.equal("k01y\r", k:wait(100), "established connections are kept")
			drive(pj, 2000)
			assert.same({ "%2LKUP=" .. MAC_UPPER .. "\r" }, notified(pj))
			assert.equal("serve", pj:get("ports.k01"))
		end)

		it("jumps with set power and patches the profile in force (PW12, §6.2)", function()
			local pj = new_pj()
			pj:set("power", "standby")
			assert.same({ "standby", "silent" }, { pj:get("power"), pj:get("ports.pjlink") })
			pj:set("switches.standby.ports", "refused")
			assert.equal("refused", pj:get("ports.k01"))
			assert.has_error(function() pj:set("power", "booting") end)
			assert.has_error(function() pj:set("volume", "loud") end)
			pj:profile("other_model")
			assert.equal("LTV-2500", pj:get("identity.inf2"))
		end)

		it("follows home and back with the foreground and the return notification (AV2, PU5)", function()
			local pj = noisy()
			pj:key("home")
			assert.equal("home", pj:get("foreground"))
			pj:key("back")
			assert.equal("livetv", pj:get("foreground"))
			assert.same({ "%2INPT=31\r" }, notified(pj))
			pj:key("pick_hdmi1")
			assert.same({}, notified(pj), "the source already shown sends nothing")
			pj:event("foreground", { app = "Example" })
			assert.equal("app", pj:get("foreground"))
			local actions = pj:actions()
			assert.same({ "foreground:app", "control" }, { actions[#actions].action, actions[#actions].channel })
		end)

		it("needs a boot after PJLink is switched on before input notifications start (08 R2.4)", function()
			local pj = noisy({ set = { ["settings.pjlink"] = false } })
			pj:set("settings.pjlink", true)
			assert.equal("serve", pj:get("ports.pjlink"))
			pjlink(pj, "%1INPT 33\r")
			assert.same({}, notified(pj), "no listener since PJLink was switched on")
			pj:set("settings.pjlink", false)
			assert.same({ "refused", "silent" }, { pj:get("ports.pjlink"), pj:get("ports.udp") }, "ST1")
		end)

		it("re-arms Wake-on-LAN at network-up, and another unit at the address has its own MAC (ST3, ID3)", function()
			local pj = new_pj({ start = "standby" })
			pj:set("settings.wol", false)
			assert.same({ "ignored", "not armed" }, { pj:wol_in(FP.magic_packet(MAC)) })
			pj:key("power")
			drive(pj, 3000)
			assert.is_true(pj:get("wol_armed"))
			drive(pj, 5000)
			pj:event("replace_unit", { inf2 = "LTV-2500", settings = "same" })
			assert.same({ "00:00:5e:00:53:02", "LTV-2500" }, { pj:get("identity.mac"), pj:get("identity.inf2") })
			assert.equal("%1INF2=LTV-2500\r", pjlink(pj, "%1INF2 ?\r").reply)
			pj:event("replace_unit", {})
			assert.equal("refused", pjlink(pj, "%1INF2 ?\r").connect, "factory settings: PJLink off")
		end)
	end)

	describe("UDP 4352 (PU1 to PU3, 08 R2.4)", function()
		it("answers a search to port 4352 with no terminator and an upper-case MAC", function()
			local pj = new_pj()
			local got = datagram(pj, 4352, "x%2SRCHy")
			assert.equal(1, #got)
			assert.same({ 4352, "%2ACKN=" .. MAC_UPPER, HOST, 4352 }, { got[1].port, got[1].data, got[1].from_host,
				got[1].from_port })
			assert.same({}, datagram(pj, 4352, "%2LKUP?"), "anything else is ignored")
			local fixed = new_pj({ profile = "fixed" })
			local reply = datagram(fixed, 4352, "%2SRCH\r", { source_port = 50123 })
			assert.same({ 50123, "%2ACKN=" .. MAC .. "\r" }, { reply[1].port, reply[1].data }, "the design's form")
			local asleep = new_pj({ start = "standby" })
			assert.same({}, datagram(asleep, 4352, "%2SRCH"))
		end)
	end)

	describe("the 4660 server (§3, 08 R1, R3)", function()
		it("ACKs a frame on a kept connection and matches each read whole (K2, K3, K5)", function()
			local pj = new_pj()
			local k = k01(pj)
			k:write("k01sU008\r")
			assert.equal("k01y\r", k:wait())
			assert.equal("settings", pj:get("foreground"))
			k:write("k01sU007\r")
			k:write("k01sU008\r")
			assert.equal("", k:wait(), "two frames in one segment are one unmatched chunk")
			assert.equal(1, pj:count({ kind = "rx", verdict = "unmatched" }))
			k:write("k01sU0")
			drive(pj, 50, k.on_event)
			k:write("07\r")
			assert.equal("", k:wait(), "a frame split over two writes is two chunks")
			k:write("K01sU007\r")
			assert.equal("", k:wait())
			for _, kind in ipairs(k.events) do assert.not_equal("closed", kind) assert.not_equal("reset", kind) end
		end)

		it("gives the stub rows nothing, NAKs SDR after acting and HDR without (08 R1.2)", function()
			local pj = new_pj()
			local k = k01(pj)
			for _, frame in ipairs({ "k01sP050\r", "k01sQ001\r", "k01sM@03\r", "k01sA000\r" }) do
				k:write(frame)
				assert.equal("", k:wait(), frame)
			end
			assert.same({ 20, false, 0 }, { pj:get("volume"), pj:get("muted"), pj:get("picture_mode") })
			assert.equal("key202", pj:get("keys")[1].key, "key 202 is injected, and does nothing")
			k:write("k01s\\005\r")
			assert.equal("k01n\r", k:wait())
			assert.equal(5, pj:get("sdr_mode"))
			k:write("k01s\\")
			assert.equal("k01n\r", k:wait())
			assert.equal(0, pj:get("sdr_mode"), "a pure prefix: the missing value is 0")
			k:write("k01s]007\r")
			assert.equal("k01n\r", k:wait())
			assert.equal(0, pj:get("hdr_mode"))
			k:write("k01sP201\r")
			assert.equal("k01y\r", k:wait())
			assert.equal(21, pj:get("volume"))
		end)

		it("keeps the design's range checks when a run asks for them (K4, K6)", function()
			local pj = new_pj({ set = { ["switches.k01.wildcard"] = "strict", ["switches.k01.out_of_range"] = "nak" } })
			local k = k01(pj)
			k:write("k01sP050\r")
			assert.equal("k01y\r", k:wait())
			assert.equal(50, pj:get("volume"))
			k:write("k01sP150\r")
			assert.equal("k01n\r", k:wait())
			k:write("k01sP050\rk01sP060\r")
			assert.equal("", k:wait(), "strict: two value frames in one chunk match nothing")
			local clamp = new_pj({ set = { ["switches.k01.out_of_range"] = "clamp" } })
			local c = k01(clamp)
			c:write("k01sP150\r")
			assert.equal("k01y\r", c:wait())
			assert.equal(100, clamp:get("volume"))
		end)

		it("accepts a burst of connections 100 ms apart and leaves a closed peer's socket open (08 R3.3)", function()
			local pj = new_pj()
			local a, b = k01(pj), k01(pj)
			assert.same({ "connected" }, b.events)
			assert.equal(1, pj:count({ kind = "accept", server = "k01" }))
			drive(pj, 100)
			assert.equal(2, pj:count({ kind = "accept", server = "k01" }))
			a:close()
			drive(pj, 10)
			assert.equal(1, pj:count({ kind = "end", how = "peer_fin", server = "k01" }))
			b:write("k01sU001\r")
			assert.equal("k01y\r", b:wait())
		end)

		it("answers a stand-in query frame a run names, and no query otherwise (K7, §3.4)", function()
			local pj = new_pj({ set = { ["k01_queries.power.frame"] = "TEST-ONLY-POWER?\r" } })
			local k = k01(pj)
			k:write("TEST-ONLY-POWER?\r")
			assert.equal("Now ON\n", k:wait())
		end)
	end)

	describe("Wake-on-LAN (§4)", function()
		it("finds the MAC anywhere, ignores another's, and starts one boot per burst (WL2, WL3, WL5)", function()
			local pj = new_pj({ start = "standby" })
			assert.same({ "not_magic" }, { pj:wol_in(string.rep("\255", 6) .. "short") })
			assert.same({ "other_mac" }, { pj:wol_in(FP.magic_packet("00:00:5e:00:53:02")) })
			local verdict = pj:udp_send("255.255.255.255", 9, "junk" .. FP.magic_packet(MAC) .. "SECUREON", {})
			assert.is_true(verdict)
			assert.equal(1, pj:count({ kind = "wol", verdict = "woke" }))
			assert.same({ "ignored", "in a transition" }, { pj:wol_in(FP.magic_packet(MAC)) })
			assert.equal(1, pj:count({ action = "power:resume" }))
		end)
	end)

	describe("faults (§5)", function()
		it("holder: each greeting waits for the hold; the holder's connections are marked; clear frees it", function()
			local pj = new_pj()
			pj:fault("holder", { hold_s = 30 })
			drive(pj, 100)
			local waiting = pjlink(pj, "%1POWR ?\r", { wait_ms = 2000, keep = true })
			assert.is_nil(waiting.greeting)
			assert.truthy(pj:count({ holder = true, kind = "greeting" }) >= 1)
			assert.equal(1, pj:clear("holder"))
			local got
			drive(pj, 100, function(ev) if ev.id == waiting.id and ev.kind == "data" then got = ev.data end end)
			assert.equal("PJLINK 0 \r", got)
		end)

		it("holder rounds come back to back; wedged holds until cleared", function()
			local pj = new_pj()
			pj:fault("holder", { hold_s = 0.3, gap_s = 0.1, ["repeat"] = 2 })
			drive(pj, 2000)
			assert.equal(2, pj:count({ holder = true, kind = "accept" }))
			assert.same({}, pj:faults(), "repeat spent")
			pj:fault("wedged")
			drive(pj, 100)
			assert.equal("silent", pjlink(pj, "%1POWR ?\r", { wait_ms = 60000 }).greeting and "greeted" or "silent")
			pj:clear()
			assert.equal("%1POWR=1\r", pjlink(pj, "%1POWR ?\r").reply)
		end)

		it("logs what a command did when it ran, whatever then happens to its reply (every server and fault)", function()
			-- 4660: the power key's ACK delayed past the standby, which closes the port: no ACK, one action.
			local pj = new_pj()
			local k = k01(pj)
			pj:fault("reply_delay", { server = "k01", match = "power_off", ms = 8000 })
			k:write("k01s`000\r")
			drive(pj, 100, k.on_event)
			assert.equal(1, pj:count({ kind = "exec", action = "power:standby_key" }), "logged at once")
			assert.equal(0, pj:log({ kind = "exec", action = "power:standby_key" })[1].t_ms - pj:log({ kind = "rx",
				server = "k01" })[1].t_ms)
			drive(pj, 3000, k.on_event)
			assert.same({ "standby", "", "rst" }, { pj:get("power"), k.got, k.events[#k.events] == "reset" and "rst" })
			assert.equal(1, pj:count({ kind = "exec", action = "power:standby_key" }))
			assert.equal(0, pj:count({ kind = "tx", server = "k01" }), "and separately: nothing was sent")
			-- PJLink: POWR 0's reply delayed past the port's close; lose_reply and reset_mid_reply on a reply_first line.
			for _, fault in ipairs({ { "reply_delay", { match = "POWR", ms = 3000 } },
				{ "lose_reply", { match = "POWR", ["then"] = "rst" } }, { "reset_mid_reply", { match = "POWR", bytes = 2 } } }) do
				local p = new_pj()
				p:fault(fault[1], fault[2])
				local r = pjlink(p, "%1POWR 0\r", { wait_ms = 5000 })
				assert.equal(1, p:count({ kind = "exec", action = "power:shutdown" }), fault[1])
				assert.equal("rst", r["end"], fault[1])
				assert.not_equal("%1POWR=OK\r", r.reply, fault[1])
			end
			-- before_action holds the whole command: nothing ran, so nothing is logged, until it runs.
			local held = new_pj()
			held:fault("reply_delay", { match = "POWR", ms = 3000, phase = "before_action" })
			local id = new_id()
			held:tcp_connect({ id = id, host = HOST, port = 4352 })
			drive(held, 10)
			held:tcp_send(id, "%1POWR 0\r")
			drive(held, 2900)
			assert.same({ 0, "on" }, { held:count({ action = "power:shutdown" }), held:get("power") })
			drive(held, 200)
			assert.same({ 1, "shutting_down" }, { held:count({ action = "power:shutdown" }), held:get("power") })
			-- An input's notification is logged with the line, though its reply is lost.
			local n = noisy()
			n:fault("lose_reply", { match = "INPT" })
			pjlink(n, "%1INPT 32\r")
			assert.same({ "%2INPT=32\r" }, notified(n))
			assert.equal(1, n:count({ kind = "exec", action = "source:hdmi2" }))
		end)

		it("greeting_delay, reply_delay, lose_reply and reset_mid_reply alter one exchange each", function()
			local pj = new_pj()
			pj:fault("greeting_delay", { ms = 500, count = 1 })
			local start = pj:now_ms()
			local r = pjlink(pj, "%1POWR ?\r")
			assert.equal("%1POWR=1\r", r.reply)
			assert.truthy(pj:log({ kind = "greeting" })[1].t_ms - (start - pj.t0) >= 500)
			pj:fault("reply_delay", { ms = 1500, match = "NAME", count = 1 })
			assert.equal("%1NAME=AWOL\r", pjlink(pj, "%1NAME ?\r").reply)
			assert.equal(1, pj:count({ kind = "tx", fault = "reply_delay#2" }))
			pj:fault("lose_reply", { ["then"] = "rst", count = 1 })
			local lost = pjlink(pj, "%1POWR ?\r")
			assert.same({ "", "rst" }, { lost.reply, lost["end"] })
			pj:fault("reset_mid_reply", { bytes = 3, count = 1 })
			local cut = pjlink(pj, "%1POWR ?\r")
			assert.same({ "%1P", "rst" }, { cut.reply, cut["end"] })
			local k = k01(pj)
			pj:fault("lose_reply", { server = "k01", count = 1 })
			k:write("k01sU000\r")
			assert.equal("", k:wait())
			k:write("k01sU000\r")
			assert.equal("k01y\r", k:wait(), "kept open after the lost reply")
		end)

		it("boot_silent, boot_hang and slow_boot change the next boot", function()
			local pj = new_pj({ start = "standby" })
			pj:fault("boot_silent", { s = 10, count = 1 })
			pj:key("power")
			drive(pj, 5000)
			assert.same({ "on", "backlog" }, { pj:get("power"), pj:get("ports.pjlink") })
			drive(pj, 9000)
			assert.equal("serve", pj:get("ports.pjlink"))
			pj:set("power", "standby")
			pj:fault("boot_hang")
			pj:key("power")
			drive(pj, 60000)
			assert.same({ "booting", "refused" }, { pj:get("power"), pj:get("ports.k01") })
			pj:set("power", "standby")
			pj:fault("slow_boot", { factor = 3 })
			pj:key("power")
			drive(pj, 14999)
			assert.equal("booting", pj:get("power"))
			drive(pj, 1)
			assert.equal("on", pj:get("power"))
		end)

		it("hung, refuse and blackhole set the port; ui_busy slows keys; k01_close closes 4660", function()
			local pj = new_pj()
			pj:fault("refuse", { server = "pjlink" })
			assert.equal("refused", pjlink(pj, "%1POWR ?\r").connect)
			pj:clear()
			pj:fault("blackhole", { server = "pjlink" })
			assert.equal("silent", pjlink(pj, "%1POWR ?\r", { wait_ms = 500 }).connect)
			pj:clear()
			pj:fault("hung", { server = "pjlink" })
			local hung = pjlink(pj, "%1POWR ?\r", { wait_ms = 500 })
			assert.same({ "ok", nil }, { hung.connect, hung.greeting })
			pj:clear()
			pj:fault("ui_busy", { ms = 2000, count = 1 })
			local start = pj:now_ms()
			pjlink(pj, "%1RCNC 0\r", { wait_ms = 3000 })
			local tx = pj:log({ kind = "tx", server = "pjlink" })
			assert.truthy(tx[#tx].t_ms - (start - pj.t0) >= 2000)
			local k = k01(pj)
			pj:fault("k01_close")
			drive(pj, 0, k.on_event)
			assert.same({ "connected", "closed" }, k.events)
			assert.has_error(function() pj:fault("refuse", { count = 1 }) end)
			assert.has_error(function() pj:fault("holder", { match = "POWR" }) end)
			assert.has_error(function() pj:fault("no_such") end)
		end)

		it("udp_drop loses notifications; wol_ignore loses the next packet", function()
			local pj = noisy()
			pj:fault("udp_drop", { what = "notify" })
			pjlink(pj, "%1INPT 32\r")
			assert.same({}, notified(pj))
			assert.equal(1, pj:count({ kind = "datagram_out", fault = "udp_drop#1" }))
			local asleep = new_pj({ start = "standby" })
			asleep:fault("wol_ignore")
			assert.same({ "ignored", "lost (wol_ignore)" }, { asleep:wol_in(FP.magic_packet(MAC)) })
			assert.equal("woke", (asleep:wol_in(FP.magic_packet(MAC))))
		end)
	end)

	describe("the log and state (§1.1, §6.4, §6.5)", function()
		it("counts what was received and what ran, by filter and since a mark; reset keeps the log", function()
			local pj = new_pj()
			local mark = pj:mark("before")
			pjlink(pj, "%1POWR 0\r")
			assert.equal(1, pj:count({ kind = "rx", cmd = "POWR 0" }))
			assert.equal(1, pj:count({ action = "power:shutdown" }))
			assert.equal(0, pj:count({ kind = "rx", cmd = "POWR 0", since = pj:mark("after") }))
			assert.same({ "power:shutdown" }, { pj:actions(mark)[1].action })
			assert.equal(1, #pj:log({ kind = "rx", n = 1 }))
			local st = pj:state()
			for _, key in ipairs({ "power", "phase", "ports", "source", "foreground", "laser", "avmt_stored", "volume",
				"muted", "picture_mode", "sdr_mode", "hdr_mode", "signal", "settings", "wol_armed", "identity", "keys",
				"profile", "switches", "clock_s" }) do
				assert.is_not_nil(st[key], key)
			end
			assert.is_false(st.settings.password_set)
			assert.is_nil(st.settings.password)
			assert.equal("to_off", st.phase.kind)
			pj:reset()
			assert.equal("on", pj:get("power"))
			assert.equal(1, pj:count({ kind = "rx", cmd = "POWR 0" }))
		end)
	end)

	describe("attached to the fake runtime", function()
		it("serves the runtime's TCP clients, wakes on SendWOL and notifies a UDP server on 4352", function()
			local c4, env = fake.install_c4()
			local pj = new_pj({ start = "standby", set = { ["settings.notify_ip"] = CONTROLLER } }):attach(fake)
			local data = {}
			env.OnServerDataIn = function(_, d, from) data[#data + 1] = d .. "<" .. from end
			assert.is_true(c4:CreateServer(4352, "", true))
			assert.is_false((c4:CreateServer(4352, "", true)))
			local seen = {}
			local client = tracked_client(c4, seen)
			client:Connect(HOST, 4352)
			c4.advance(3000)
			assert.same({}, seen, "standby: the port is silent, nothing reports")
			client:Close(false)
			c4:SendWOL(MAC)
			c4.advance(5000)
			assert.same({ "%2POWR=1\r<" .. HOST, "%2LKUP=" .. MAC_UPPER .. "\r<" .. HOST }, data)
			local talk = {}
			tracked_client(c4, talk, { read = "\r", on_read = function(c, d)
				if d:find("^PJLINK") then
					c:Write("%1INPT 33\r")
					c:ReadUntil("\r")
				end
			end }):Connect(HOST, 4352)
			c4.advance(100)
			assert.same({ "connect@8000", "read PJLINK 0 \r@8000", "read %1INPT=OK\r@8000", "disconnect 0 " }, talk)
			assert.same({ "%2POWR=1\r<" .. HOST, "%2LKUP=" .. MAC_UPPER .. "\r<" .. HOST, "%2INPT=33\r<" .. HOST }, data)
			assert.equal("hdmi3", pj:get("source"))
			c4:SendBroadcast("%2SRCH\r", 4352)
			c4.advance(10)
			assert.equal("%2ACKN=" .. MAC_UPPER .. "<" .. HOST, data[4])
			assert.equal(8.11, math.floor(pj:get("clock_s") * 100 + 0.5) / 100, "the fake runs on the runtime's clock")
		end)

		it("makes two writes of one timer callback one 4660 chunk, and writes a millisecond apart two", function()
			local c4 = fake.install_c4()
			local pj = new_pj():attach(fake)
			local seen = {}
			local client = tracked_client(c4, seen, { read = "\r", on_read = function(c) c:ReadUntil("\r") end })
			client:Connect(HOST, 4660)
			c4.advance(1)
			c4:SetTimer(10, function()
				client:Write("k01sU007\r")
				client:Write("k01sU008\r")
			end)
			c4.advance(100)
			assert.same({ "connect@0" }, seen, "one chunk of two frames: nothing matches")
			c4:SetTimer(10, function() client:Write("k01sU008\r") end)
			c4:SetTimer(11, function() client:Write("k01sU007\r") end)
			c4.advance(200)
			assert.equal(3, #seen, "two chunks, two ACKs")
			assert.equal(2, pj:count({ kind = "rx", server = "k01", verdict = "ok" }))
		end)
	end)

	-- The additions of 2026-12-03 (docs/v1-design.md §11.1, V63; docs/address-follow-design.md §12.7;
	-- docs/power-timing-design.md §10.8; docs/av-compliance-review.md §5.5).
	describe("the 2026-12-03 additions", function()
		local HOST2, HOST3 = "10.0.2.161", "10.0.2.162"
		local MAC2, MAC2_UPPER = "00:00:5e:00:53:02", "00:00:5E:00:53:02"

		-- A datagram to one address of the network (or the fake), the replies within `ms`.
		local function udp_to(pj, host, data, opts, ms)
			local got = {}
			pj:udp_send(host, 4352, data, opts or { source_port = 50123 })
			drive(pj, ms or 100, function(ev) if ev.kind == "datagram" then got[#got + 1] = ev end end)
			return got
		end

		describe("new switches", function()
			it("takes the new switches at their own values, a [lo, hi] pair for the search delay, nothing else", function()
				local pj = new_pj({ set = { ["switches.udp.srch_delay_ms"] = { 100, 900 },
					["switches.udp.lkup_on_address_change"] = false, ["switches.udp.srch_filtered"] = true,
					["switches.input.boot_stale_source"] = true, ["switches.mute.shared"] = false,
					["switches.avmt10.unmutes"] = true, ["switches.volume.reachable_while_muted"] = false,
					["switches.k01.ack_volume"] = false } })
				local sw = pj:state().switches
				assert.same({ 100, 900 }, sw["udp.srch_delay_ms"])
				assert.is_false(sw["udp.lkup_on_address_change"])
				assert.is_true(sw["udp.srch_filtered"])
				assert.is_true(sw["input.boot_stale_source"])
				assert.is_false(sw["mute.shared"])
				assert.is_true(sw["avmt10.unmutes"])
				assert.is_false(sw["volume.reachable_while_muted"])
				assert.is_false(sw["k01.ack_volume"])
				local ltv = FP.resolve(nil, "ltv3500pro").switches
				assert.same({ 0, true, false, false, true, false, true, true },
					{ ltv["udp.srch_delay_ms"], ltv["udp.lkup_on_address_change"], ltv["udp.srch_filtered"],
						ltv["input.boot_stale_source"], ltv["mute.shared"], ltv["avmt10.unmutes"],
						ltv["volume.reachable_while_muted"], ltv["k01.ack_volume"] }, "the defaults")
				for _, bad in ipairs({ { 5, 1 }, { 1 }, { 1, 2, 3 }, { -1, 4 }, { "a", "b" }, "soon" }) do
					assert.has_error(function() new_pj({ set = { ["switches.udp.srch_delay_ms"] = bad } }) end)
				end
				assert.has_error(function() new_pj({ set = { ["switches.mute.shared"] = "yes" } }) end)
				assert.has_error(function() new_pj({ set = { ["switches.udp.srch_filtered"] = 1 } }) end)
			end)

			it("takes them at runtime through set and profile", function()
				local pj = new_pj()
				pj:set("switches.udp.srch_filtered", true)
				assert.is_true(pj:get("switches.udp.srch_filtered"))
				pj:profile("ltv3500pro", { ["switches.mute.shared"] = false })
				assert.is_false(pj:get("switches.mute.shared"))
				assert.has_error(function() pj:set("switches.udp.srch_delay_ms", { 9, 1 }) end)
			end)
		end)

		describe("the profiles other_brand and imitator (ID4, PU8)", function()
			it("other_brand is a standard Class 2 projector: CLSS 2, spec replies, no 4660 app", function()
				local pj = new_pj({ profile = "other_brand" })
				assert.equal("%1CLSS=2\r", pjlink(pj, "%1CLSS ?\r").reply)
				assert.equal("%1INF1=OTHERBRAND\r", pjlink(pj, "%1INF1 ?\r").reply)
				assert.equal("%1INF2=OB-1000\r", pjlink(pj, "%1INF2 ?\r").reply)
				assert.equal("%1POWR=1\r", pjlink(pj, "%1POWR ?\r").reply)
				assert.equal("%1NAME=OB\r", pjlink(pj, "%1NAME ?\r").reply)
				assert.equal(MAC2, pj:get("identity.mac"))
				assert.equal("refused", pj:get("ports.k01"), "no 4660 app")
				assert.same({ 0, 10000 }, pj:get("switches.udp.srch_delay_ms"))
			end)

			it("other_brand answers a search with its MAC in lower case and a CR, after a seeded random 0 to 10 s", function()
				local pj = new_pj({ profile = "other_brand", seed = 7 })
				local delays = {}
				for i = 1, 6 do
					local start = pj:now_ms()
					local replies = {}
					pj:udp_send(HOST, 4352, "%2SRCH\r", { source_port = 50123 })
					local waited = 0
					while #replies == 0 and waited <= 10000 do
						drive(pj, 100, function(ev) if ev.kind == "datagram" then replies[#replies + 1] = ev end end)
						waited = waited + 100
					end
					assert.equal(1, #replies, "search " .. i)
					assert.same({ 50123, "%2ACKN=" .. MAC2 .. "\r" }, { replies[1].port, replies[1].data })
					delays[#delays + 1] = pj:now_ms() - start
				end
				local distinct = {}
				for _, d in ipairs(delays) do
					assert.is_true(d >= 0 and d <= 10100, "within 0 to 10 s: " .. d)
					distinct[d] = true
				end
				local n = 0
				for _ in pairs(distinct) do n = n + 1 end
				assert.is_true(n > 1, "a random delay: not the same every time")
				local again = new_pj({ profile = "other_brand", seed = 7 })
				local start = again:now_ms()
				again:udp_send(HOST, 4352, "%2SRCH\r", { source_port = 50123 })
				local got
				while not got do
					drive(again, 100, function(ev) if ev.kind == "datagram" then got = ev end end)
				end
				assert.equal(delays[1], again:now_ms() - start, "the same seed, the same delays")
			end)

			it("a pair [lo, lo] is a fixed delay", function()
				local pj = new_pj({ set = { ["switches.udp.srch_delay_ms"] = { 400, 400 } } })
				pj:udp_send(HOST, 4352, "%2SRCH\r", { source_port = 50123 })
				local got = {}
				drive(pj, 399, function(ev) got[#got + 1] = ev end)
				assert.equal(0, #got)
				drive(pj, 1, function(ev) got[#got + 1] = ev end)
				assert.equal(1, #got)
			end)

			it("imitator passes for an LTV with its own MAC, CLASS2 and the product name, and has no 4660", function()
				local pj = new_pj({ profile = "imitator" })
				assert.equal("%1CLSS=CLASS2\r", pjlink(pj, "%1CLSS ?\r").reply)
				assert.equal("%1INF2=LTV-3500Pro\r", pjlink(pj, "%1INF2 ?\r").reply)
				assert.equal("%2SVER=V1.00.1A.20250506\r", pjlink(pj, "%2SVER ?\r").reply)
				local got = datagram(pj, 4352, "%2SRCH\r")
				assert.equal("%2ACKN=" .. MAC2_UPPER, got[1].data)
				assert.equal("refused", pj:get("ports.k01"))
			end)
		end)

		describe("the address event (PW13)", function()
			it("with only a host moves instantly and silently, as before: the old address goes silent", function()
				local pj = noisy()
				pj:event("address", { host = HOST2 })
				assert.equal(HOST2, pj:get("host"))
				assert.same({ HOST2 }, pj:get("hosts"))
				assert.equal("silent", pjlink(pj, "%1POWR ?\r", { host = HOST }).connect)
				assert.equal("ok", pjlink(pj, "%1POWR ?\r", { host = HOST2 }).connect)
				assert.same({}, notified(pj, 20000))
			end)

			it("with down_s: the link is down, then a network-up from the new address sends %2LKUP only", function()
				local pj = noisy()
				pj:event("address", { host = HOST2, down_s = 5 })
				assert.equal("silent", pj:get("ports.pjlink"))
				drive(pj, 4999)
				assert.same({}, notified(pj), "nothing while the link is down")
				assert.equal("silent", pj:get("ports.pjlink"))
				drive(pj, 1)
				assert.equal("serve", pj:get("ports.pjlink"))
				local from = {}
				drive(pj, 10, function(ev) if ev.kind == "datagram" then from[#from + 1] = ev.from_host end end)
				assert.same({ "%2LKUP=" .. MAC_UPPER .. "\r" }, notified(pj), "%2POWR=1 only the first time of a process")
				assert.equal("ok", pjlink(pj, "%1POWR ?\r", { host = HOST2 }).connect)
				assert.equal("silent", pjlink(pj, "%1POWR ?\r", { host = HOST }).connect)
			end)

			it("the notification comes from the new host", function()
				local pj = noisy()
				local from = {}
				pj:event("address", { host = HOST2, down_s = 1 })
				drive(pj, 1100, function(ev) if ev.kind == "datagram" then from[#from + 1] = ev.from_host end end)
				assert.same({ HOST2 }, from)
			end)

			it("sends %2POWR=1 as well when the process has not yet (notify.powr_once_per_process off)", function()
				local pj = noisy({ set = { ["switches.notify.powr_once_per_process"] = false } })
				pj:event("address", { host = HOST2, down_s = 0 })
				assert.same({ "%2POWR=1\r", "%2LKUP=" .. MAC_UPPER .. "\r" }, notified(pj, 100))
			end)

			it("down_s of 0 is a network-up at once, the old address already silent", function()
				local pj = noisy()
				pj:event("address", { host = HOST2, down_s = 0 })
				assert.same({ "%2LKUP=" .. MAC_UPPER .. "\r" }, notified(pj, 50))
				assert.equal("silent", pjlink(pj, "%1POWR ?\r", { host = HOST }).connect)
			end)

			it("udp.lkup_on_address_change off: an IP change is no connectivity change, nothing is sent", function()
				local pj = noisy({ set = { ["switches.udp.lkup_on_address_change"] = false } })
				pj:event("address", { host = HOST2, down_s = 2 })
				assert.same({}, notified(pj, 20000))
				assert.equal(HOST2, pj:get("host"))
				assert.equal("ok", pjlink(pj, "%1POWR ?\r", { host = HOST2 }).connect)
			end)

			it("notify = false: the move and the outage, no notification", function()
				local pj = noisy()
				pj:event("address", { host = HOST2, down_s = 1, notify = false })
				assert.same({}, notified(pj, 20000))
				pj:event("address", { host = HOST3, down_s = 1 })
				assert.same({ "%2LKUP=" .. MAC_UPPER .. "\r" }, notified(pj, 2000), "the next one notifies again")
			end)

			it("abandons the connections open to the old address, and re-arms Wake-on-LAN at the network-up", function()
				local pj = noisy()
				local k = k01(pj)
				pj:event("address", { host = HOST2, down_s = 1 })
				k:write("k01sU008\r")
				assert.equal("", k:wait(500), "nobody answers on the old connection")
				assert.equal(1, pj:count({ kind = "end", how = "abandon" }))
			end)

			it("flapping: every move is a network-up from where the unit is then", function()
				local pj = noisy()
				local from = {}
				local function seen(ev) if ev.kind == "datagram" then from[#from + 1] = ev.from_host end end
				for _, host in ipairs({ HOST2, HOST, HOST3 }) do
					pj:event("address", { host = host, down_s = 1 })
					drive(pj, 1500, seen)
				end
				assert.same({ HOST2, HOST, HOST3 }, from)
				assert.same({ "%2LKUP=" .. MAC_UPPER .. "\r", "%2LKUP=" .. MAC_UPPER .. "\r", "%2LKUP=" .. MAC_UPPER .. "\r" },
					notified(pj))
			end)

			it("a unit that is asleep moves too, and its notifications come with its next boot", function()
				local pj = noisy({ start = "standby" })
				pj:event("address", { host = HOST2 })
				assert.equal("silent", pjlink(pj, "%1POWR ?\r", { host = HOST2 }).connect)
				pj:key("power")
				drive(pj, 10000)
				assert.same({ "%2POWR=1\r", "%2LKUP=" .. MAC_UPPER .. "\r" }, notified(pj),
					"a wake from standby sends both (UNIT, C12)")
			end)
		end)

		describe("UDP 4352 across addresses (PU7, PU8)", function()
			it("udp.srch_filtered: a broadcast search never arrives, a unicast one does, a magic packet does", function()
				local pj = new_pj({ start = "standby", set = { ["switches.udp.srch_filtered"] = true } })
				pj:key("power")
				drive(pj, 6000)
				assert.same({}, udp_to(pj, "10.0.2.255", "%2SRCH\r", { broadcast = true, source_port = 50123 }))
				assert.same({}, udp_to(pj, "255.255.255.255", "%2SRCH\r", { broadcast = true, source_port = 50123 }))
				assert.equal(1, #udp_to(pj, HOST, "%2SRCH\r"))
				assert.equal(1, pj:count({ kind = "datagram_in" }), "the filtered ones left no trace")
				local asleep = new_pj({ start = "standby", set = { ["switches.udp.srch_filtered"] = true } })
				local _, verdict = asleep:udp_send("255.255.255.255", 9, FP.magic_packet(MAC), { broadcast = true })
				assert.equal("woke", verdict)
			end)

			it("without the filter a broadcast search is answered", function()
				local pj = new_pj()
				assert.equal(1, #udp_to(pj, "10.0.2.255", "%2SRCH\r", { broadcast = true, source_port = 50123 }))
			end)

			it("pj:inject_datagram sends a forged datagram from any host to the controller's UDP 4352", function()
				local pj = noisy()
				local got = {}
				pj:inject_datagram(HOST3, "%2LKUP=" .. MAC_UPPER .. "\r", 40001)
				drive(pj, 0, function(ev) got[#got + 1] = ev end)
				assert.equal(1, #got)
				assert.same({ 4352, "%2LKUP=" .. MAC_UPPER .. "\r", HOST3, 40001 },
					{ got[1].port, got[1].data, got[1].from_host, got[1].from_port })
				assert.same({}, pj:notifications(), "it is no notification of the unit's")
				local last = pj:log({ kind = "control", n = 1 })[1]
				assert.truthy(last.note:find("inject from " .. HOST3, 1, true))
				assert.has_error(function() pj:inject_datagram(nil, "x") end)
			end)
		end)

		describe("a dual-homed unit (ID4)", function()
			local function dual()
				return new_pj({ also_at = { [HOST2] = { arp_mac = "00:00:5e:00:53:99" } } })
			end

			it("answers PJLink at both addresses and reports its wired MAC in the search from each", function()
				local pj = dual()
				assert.equal("%1POWR=1\r", pjlink(pj, "%1POWR ?\r", { host = HOST }).reply)
				assert.equal("%1POWR=1\r", pjlink(pj, "%1POWR ?\r", { host = HOST2 }).reply)
				assert.equal("silent", pjlink(pj, "%1POWR ?\r", { host = HOST3 }).connect)
				local a, b = udp_to(pj, HOST, "%2SRCH\r"), udp_to(pj, HOST2, "%2SRCH\r")
				assert.same({ HOST, "%2ACKN=" .. MAC_UPPER }, { a[1].from_host, a[1].data })
				assert.same({ HOST2, "%2ACKN=" .. MAC_UPPER }, { b[1].from_host, b[1].data },
					"the wired MAC from the other address")
			end)

			it("a broadcast search is heard once per address", function()
				local pj = dual()
				local got = udp_to(pj, "10.0.2.255", "%2SRCH\r", { broadcast = true, source_port = 50123 })
				assert.equal(2, #got)
				local from = { got[1].from_host, got[2].from_host }
				table.sort(from)
				assert.same({ HOST, HOST2 }, from)
				assert.equal(got[1].data, got[2].data)
			end)

			it("has a per-address ARP MAC and answers none when the unit is not up", function()
				local pj = dual()
				assert.equal(MAC, pj:arp(HOST), "the wired MAC by default, in lower case")
				assert.equal("00:00:5e:00:53:99", pj:arp(HOST2), "the Wi-Fi MAC")
				assert.is_nil(pj:arp(HOST3))
				assert.same({ HOST, HOST2 }, pj:get("hosts"))
			end)
		end)

		describe("the projector's ARP answer (the fake runtime's transport method)", function()
			it("answers while up, not in standby, off, updating, at the mains off or with the link down", function()
				local pj = new_pj()
				assert.equal(MAC, pj:arp(HOST))
				pj:event("connectivity_change", { down_s = 5 })
				assert.is_nil(pj:arp(HOST), "link down")
				drive(pj, 5000)
				assert.equal(MAC, pj:arp(HOST))
				pj:key("power")
				drive(pj, 100)
				assert.equal(MAC, pj:arp(HOST), "the shutdown has not closed the ports yet")
				drive(pj, 5000)
				assert.is_nil(pj:arp(HOST), "standby")
				pj:key("power")
				drive(pj, 2000)
				assert.is_nil(pj:arp(HOST), "booting before network_s")
				drive(pj, 2000)
				assert.equal(MAC, pj:arp(HOST), "booting from network_s")
				pj:event("mains_off")
				assert.is_nil(pj:arp(HOST))
				local asleep = new_pj({ start = "standby", arp_standby = true })
				assert.equal(MAC, asleep:arp(HOST), "opts.arp_standby: the card answers in standby")
			end)

			it("serves the fake runtime's ARP model: a connect teaches the controller the MAC, standby teaches none", function()
				local c4, env = fake.install_c4()
				local pj = new_pj():attach(fake)
				fake.identify_network(env, 6001, HOST)
				c4.arp_mode = "tracks"
				assert.is_nil(c4:GetDeviceMAC(6001), "no traffic yet")
				c4:CreateTCPClient():Connect(HOST, 4352)
				assert.equal(MAC, c4:GetDeviceMAC(6001))
				pj:set("power", "standby")
				fake.arp_flush()
				c4:CreateTCPClient():Connect(HOST, 4352)
				assert.is_nil(c4:GetDeviceMAC(6001), "a unit in standby answers no ARP")
			end)
		end)

		describe("several projectors on one network (ID4)", function()
			local function lan(opts)
				opts = opts or {}
				local one = new_pj({ id = "pj1", set = { ["settings.notify_ip"] = CONTROLLER } })
				local two = new_pj({ id = "pj2", host = HOST2, start = opts.start2,
					set = { ["identity.mac"] = MAC2, ["settings.notify_ip"] = CONTROLLER } })
				local net = FP.network({ one, two })
				if not opts.silent_runtime then net:udp_listen(4352) end
				return net, one, two
			end

			it("routes a connect to the unit at that address; an address nobody holds stays silent", function()
				local net = lan()
				assert.equal("%1INF2=LTV-3500Pro\r", pjlink(net, "%1INF2 ?\r", { host = HOST }).reply)
				local second = pjlink(net, "%1NAME ?\r", { host = HOST2 })
				assert.equal("%1NAME=AWOL\r", second.reply)
				assert.equal("silent", pjlink(net, "%1POWR ?\r", { host = HOST3 }).connect)
				assert.equal(1, net:unit(1):count({ kind = "rx", cmd = "INF2 ?" }))
				assert.equal(0, net:unit(2):count({ kind = "rx", cmd = "INF2 ?" }))
				assert.equal(1, net:unit(2):count({ kind = "rx", cmd = "NAME ?" }))
			end)

			it("a broadcast search reaches every unit, each answers with its own MAC; a unicast one only that unit", function()
				local net = lan()
				local got = udp_to(net, "10.0.2.255", "%2SRCH\r", { broadcast = true, source_port = 50123 })
				local data = {}
				for _, ev in ipairs(got) do data[#data + 1] = ev.from_host .. " " .. ev.data end
				table.sort(data)
				assert.same({ HOST .. " %2ACKN=" .. MAC_UPPER, HOST2 .. " %2ACKN=" .. MAC2_UPPER }, data)
				local only = udp_to(net, HOST2, "%2SRCH\r")
				assert.same({ HOST2, "%2ACKN=" .. MAC2_UPPER }, { only[1].from_host, only[1].data })
				assert.equal(1, #only)
			end)

			it("a magic packet wakes the unit whose MAC it carries, the other says other_mac", function()
				local net, one, two = lan({ start2 = "standby" })
				net:udp_send("255.255.255.255", 9, FP.magic_packet(MAC2), { broadcast = true })
				assert.equal("woke", two:log({ kind = "wol" })[1].verdict)
				assert.equal("other_mac", one:log({ kind = "wol" })[1].verdict)
				drive(net, 8000)
				assert.equal("on", two:get("power"))
				assert.equal("on", one:get("power"))
			end)

			it("moves one unit away and another takes its address: the old address reaches the other unit", function()
				local net, one, two = lan()
				two:event("address", { host = HOST3 })
				one:event("address", { host = HOST2, down_s = 1 })
				two:event("address", { host = HOST })
				drive(net, 2000)
				assert.equal("%1INF2=LTV-3500Pro\r", pjlink(net, "%1INF2 ?\r", { host = HOST2 }).reply)
				assert.equal(1, #udp_to(net, HOST, "%2SRCH\r"))
				assert.equal(MAC2_UPPER, udp_to(net, HOST, "%2SRCH\r")[1].data:match("=(.+)$"), "the other unit now sits there")
			end)

			it("delivers notifications from each unit's own address to the one listener, in time order", function()
				local net, one, two = lan()
				local from = {}
				local function seen(ev) if ev.kind == "datagram" then from[#from + 1] = ev.from_host end end
				two:event("address", { host = HOST3, down_s = 0 })
				drive(net, 10, seen)
				one:event("address", { host = HOST2, down_s = 0 })
				drive(net, 10, seen)
				assert.same({ HOST3, HOST2 }, from)
				assert.is_nil(net:udp_listen(4352), "one listener per port")
			end)

			it("attached to the fake runtime: TCP, datagrams and ARP reach the right unit, on the runtime's clock", function()
				local c4, env = fake.install_c4()
				local net, one, two = lan({ silent_runtime = true })
				net:attach(fake)
				local data = {}
				env.OnServerDataIn = function(_, d, from) data[#data + 1] = d .. "<" .. from end
				assert.is_true(c4:CreateServer(4352, "", true))
				c4:SendBroadcast("%2SRCH\r", 4352)
				c4.advance(10)
				table.sort(data)
				assert.same({ "%2ACKN=" .. MAC_UPPER .. "<" .. HOST, "%2ACKN=" .. MAC2_UPPER .. "<" .. HOST2 }, data)
				c4.arp_mode = "tracks"
				fake.identify_network(env, 6001, HOST2)
				c4:CreateTCPClient():Connect(HOST2, 4352)
				assert.equal(MAC2, c4:GetDeviceMAC(6001), "the second unit's ARP MAC")
				fake.identify_network(env, 6001, HOST3)
				c4:CreateTCPClient():Connect(HOST3, 4352)
				assert.is_nil(c4:GetDeviceMAC(6001), "no unit at the third address")
				assert.equal(c4.now_ms, one.c4.now_ms)
				assert.equal(c4.now_ms, two.c4.now_ms)
			end)

			it("the same switches reach every unit through its own object", function()
				local net, _, two = lan()
				two:set("switches.udp.srch_filtered", true)
				local got = udp_to(net, "10.0.2.255", "%2SRCH\r", { broadcast = true, source_port = 50123 })
				assert.equal(1, #got, "only the unit that is not filtered")
				assert.equal(HOST, got[1].from_host)
				assert.has_error(function() FP.network({}) end)
			end)
		end)

		-- fake.restart hands the transport to the new runtime (t:rebind); without that the unit read the clock
		-- of a runtime that no longer moved (every spec of a restart with a projector attached depends on it).
		describe("a runtime restarted with the projector attached (fake.restart, t:rebind)", function()
			local DRIVER = "awol_projector"

			-- The same boot with and without a restart half-way: what the projector reports at each step.
			local function boot_timeline(restart)
				local env, c4 = fake.load_driver(DRIVER, {})
				local pj = new_pj({ start = "standby" }):attach(fake)
				c4:SendWOL(MAC)
				c4.advance(2000)
				if restart then
					c4 = select(2, fake.restart(env, { init = false, gap_ms = 1500 }))
				else
					c4.advance(1500)
				end
				local rows = {}
				for _ = 1, 30 do
					c4.advance(500)
					rows[#rows + 1] = pj:get("power") .. "@" .. pj:get("clock_s")
				end
				local actions = {}
				for _, a in ipairs(pj:actions()) do actions[#actions + 1] = a.action .. "@" .. a.t_ms end
				return rows, actions, pj, c4
			end

			it("reads the new runtime's clock, and moves it when the unit is advanced", function()
				local _, _, pj, c4 = boot_timeline(true)
				assert.equal(c4.now_ms, pj:now_ms())
				local before = c4.now_ms
				pj:advance(500)
				assert.equal(before + 500, c4.now_ms, "the unit advances the runtime it is attached to now")
				assert.equal(c4.now_ms, pj:now_ms())
			end)

			it("has the unit current through the gap at once, before anything advances", function()
				local env, c4 = fake.load_driver(DRIVER, {})
				local pj = new_pj({ start = "standby" }):attach(fake)
				c4:SendWOL(MAC)
				c4.advance(1000)
				assert.equal("booting", pj:get("power"))
				local _, c4b = fake.restart(env, { init = false, gap_ms = 6000 })
				assert.equal("on", pj:get("power"), "the boot finished in the gap, and the unit says so now")
				assert.equal(c4b.now_ms, pj:now_ms())
			end)

			it("goes on with a boot in progress exactly as it would have, timestamps included", function()
				local with_rows, with_actions = boot_timeline(true)
				local rows, actions = boot_timeline(false)
				assert.same(rows, with_rows)
				assert.same(actions, with_actions)
				assert.equal("booting", with_rows[1]:match("^(%a+)"), "the restart came in mid-boot")
				assert.equal("on", with_rows[#with_rows]:match("^(%a+)"), "and the boot finished")
			end)

			it("takes the same time to shut down after a restart as without one", function()
				local function shutdown(restart)
					local env, c4 = fake.load_driver(DRIVER, {})
					local pj = new_pj({ start = "on" }):attach(fake)
					c4.advance(30000)
					if restart then c4 = select(2, fake.restart(env, { init = false, gap_ms = 6000 })) end
					c4.advance(6000)
					pj:key("power")
					for i = 1, 400 do
						c4.advance(100)
						if pj:get("power") == "standby" then return i * 100, pj:now_ms() - c4.now_ms end
					end
				end
				local plain = shutdown(false)
				local after, skew = shutdown(true)
				assert.equal(plain, after)
				assert.equal(0, skew)
				assert.truthy(plain > 100, "a shutdown takes its time")
			end)

			it("loses a datagram the unit sends while no runtime listens, and delivers the later ones", function()
				local env, c4 = fake.load_driver(DRIVER, { })
				local pj = new_pj({ start = "standby", set = { ["settings.notify_ip"] = CONTROLLER } }):attach(fake)
				assert.is_true(c4:CreateServer(4352, "", true))
				c4:SendWOL(MAC)
				c4.advance(1000)
				local env2, c4b = fake.restart(env, { init = false, gap_ms = 6000 })
				local data = {}
				env2.OnServerDataIn = function(_, d, from) data[#data + 1] = d .. "<" .. from end
				assert.is_true(c4b:CreateServer(4352, "", true))
				c4b.advance(100)
				assert.same({}, data, "the %2LKUP of the boot was sent at 3 s, in the gap: nobody heard it")
				assert.equal("on", pj:get("power"))
				tracked_client(c4b, {}, { read = "\r", on_read = function(c, d)
					if d:find("^PJLINK") then
						c:Write("%1INPT 33\r")
						c:ReadUntil("\r")
					end
				end }):Connect(HOST, 4352)
				c4b.advance(3000)
				assert.same({ "%2INPT=33\r<" .. HOST }, data, "a datagram sent while the runtime listens arrives")
			end)

			it("hands a network of projectors to the new runtime too", function()
				local env, c4 = fake.load_driver(DRIVER, {})
				local one = new_pj({ id = "pj1" })
				local two = new_pj({ id = "pj2", host = "10.0.2.161", set = { ["identity.mac"] = "00:00:5e:00:53:02" } })
				local net = FP.network({ one, two }):attach(fake)
				c4.advance(1000)
				local _, c4b = fake.restart(env, { init = false, gap_ms = 2500 })
				assert.equal(c4b.now_ms, net:now_ms())
				assert.equal(c4b.now_ms, one:now_ms())
				assert.equal(c4b.now_ms, two:now_ms())
				local before = c4b.now_ms
				net:advance(100)
				assert.equal(before + 100, c4b.now_ms, "the network advances the new runtime")
			end)

			it("leaves a unit alone that is attached to another runtime", function()
				local a = fake.load_driver(DRIVER, {})
				local b = fake.load_driver(DRIVER, {})
				fake.pair(a, b, {})
				local pj = new_pj():attach(fake, a.C4)
				local _, c4b = fake.restart(b, { init = false })
				assert.equal(a.C4.now_ms, pj:now_ms())
				local before, b_before = a.C4.now_ms, c4b.now_ms
				pj:advance(100)
				assert.equal(before + 100, a.C4.now_ms, "still a's clock")
				assert.equal(b_before, c4b.now_ms, "b's own clock did not move with it")
			end)
		end)

		describe("a network's UDP listener and its verdicts", function()
			it("a released listener hears no notification, a taken one does again", function()
				local one = new_pj({ id = "pj1", set = { ["settings.notify_ip"] = CONTROLLER } })
				local net = FP.network({ one })
				assert.is_true(net:udp_listen(4352))
				local seen = {}
				local function see(ev) if ev.kind == "datagram" then seen[#seen + 1] = ev.data end end
				net:udp_unlisten(4352)
				one:event("address", { host = HOST, down_s = 0 })
				drive(net, 200, see)
				assert.same({}, seen, "nobody listens: the projector's network-up notifications go nowhere")
				assert.is_true(net:udp_listen(4352), "the port is free to take again")
				one:event("address", { host = HOST, down_s = 0 })
				drive(net, 200, see)
				assert.truthy(#seen >= 1, "listening again: the %2LKUP of the network-up arrives")
				assert.equal("%2LKUP=" .. MAC_UPPER .. "\r", seen[#seen])
			end)

			it("answers a datagram with the verdict of the unit that took it: woke wins, else the first", function()
				local one = new_pj({ id = "pj1" })
				local two = new_pj({ id = "pj2", host = "10.0.2.161", start = "standby",
					set = { ["identity.mac"] = "00:00:5e:00:53:02" } })
				local net = FP.network({ one, two })
				local ok, verdict = net:udp_send("255.255.255.255", 9, FP.magic_packet("00:00:5e:00:53:02"), { broadcast = true })
				assert.is_true(ok)
				assert.equal("woke", verdict)
				ok, verdict = net:udp_send("255.255.255.255", 9, FP.magic_packet("00:00:5e:00:53:99"), { broadcast = true })
				assert.is_true(ok)
				assert.equal("other_mac", verdict, "no unit has that MAC")
				ok, verdict = net:udp_send("10.0.2.250", 9, FP.magic_packet("00:00:5e:00:53:02"))
				assert.is_true(ok)
				assert.is_nil(verdict, "an address nobody holds: silent")
			end)
		end)

		describe("INPT ? at boot (PJ18, power-timing §10.8)", function()
			it("answers ERR3 until the picture by default, the stored source's code with input.boot_stale_source", function()
				local function boot(set)
					local pj = new_pj({ start = "standby", set = set })
					pj:key("power")
					drive(pj, 4500)   -- resume: serving from 4 s, the picture at 5 s
					return pj
				end
				local early = boot()
				assert.equal("boot", early:get("foreground"))
				assert.equal("%1INPT=ERR3\r", pjlink(early, "%1INPT ?\r").reply)
				local stale = boot({ ["switches.input.boot_stale_source"] = true })
				assert.equal("%1INPT=31\r", pjlink(stale, "%1INPT ?\r").reply, "the stored source: the stale answer")
				drive(stale, 1000)
				assert.equal("livetv", stale:get("foreground"))
				assert.equal("%1INPT=31\r", pjlink(stale, "%1INPT ?\r").reply)
			end)

			it("sets stay lost during the boot with input.from_android ignored, the stale answer says otherwise", function()
				local pj = new_pj({ start = "standby", set = { ["switches.input.boot_stale_source"] = true,
					["switches.input.from_android"] = "ignored", ["settings.default_source"] = "hdmi2" } })
				pj:key("power")
				drive(pj, 4500)
				assert.equal("%1INPT=OK\r", pjlink(pj, "%1INPT 33\r").reply)
				assert.equal("hdmi1", pj:get("source"), "the set was lost")
				assert.equal("%1INPT=31\r", pjlink(pj, "%1INPT ?\r").reply)
				drive(pj, 1000)
				assert.equal("hdmi2", pj:get("source"), "the picture switched to default_source")
				assert.equal("%1INPT=32\r", pjlink(pj, "%1INPT ?\r").reply)
			end)
		end)

		describe("mute and volume (AV9, av-compliance §5.5)", function()
			it("mute.shared (default): the key and AVMT are one state", function()
				local pj = new_pj()
				pj:key("mute")
				assert.same({ true, true, true }, { pj:get("muted"), pj:get("muted_key"), pj:get("muted_avmt") })
				pjlink(pj, "%1AVMT 20\r")
				assert.is_false(pj:get("muted"), "AVMT 20 unmutes what the key muted")
				pjlink(pj, "%1AVMT 21\r")
				assert.is_true(pj:get("muted"))
				pj:key("mute")
				assert.is_false(pj:get("muted"), "the key toggles the one state")
			end)

			it("mute.shared off: two states, the sound is muted while either is", function()
				local pj = new_pj({ set = { ["switches.mute.shared"] = false } })
				pj:key("mute")
				assert.same({ true, true, false }, { pj:get("muted"), pj:get("muted_key"), pj:get("muted_avmt") })
				pjlink(pj, "%1AVMT 20\r")
				assert.same({ true, true, false }, { pj:get("muted"), pj:get("muted_key"), pj:get("muted_avmt") },
					"AVMT 20 does not touch the key's mute")
				pjlink(pj, "%1AVMT 21\r")
				assert.same({ true, true, true }, { pj:get("muted"), pj:get("muted_key"), pj:get("muted_avmt") })
				pj:key("mute")
				assert.same({ true, false, true }, { pj:get("muted"), pj:get("muted_key"), pj:get("muted_avmt") },
					"the key toggles its own")
				pjlink(pj, "%1AVMT 20\r")
				assert.same({ false, false, false }, { pj:get("muted"), pj:get("muted_key"), pj:get("muted_avmt") })
			end)

			it("avmt10.unmutes: AVMT 10 also unmutes, and only a mute that is there", function()
				local pj = new_pj({ set = { ["switches.avmt10.unmutes"] = true } })
				pjlink(pj, "%1AVMT 21\r")
				local mark = pj:mark("before")
				pjlink(pj, "%1AVMT 10\r")
				assert.is_false(pj:get("muted"))
				assert.same({ "laser:on", "mute:off", "avmt_store:10" }, (function()
					local out = {}
					for _, a in ipairs(pj:actions(mark)) do out[#out + 1] = a.action end
					return out
				end)())
				mark = pj:mark("again")
				pjlink(pj, "%1AVMT 10\r")
				assert.is_false(pj:get("muted"))
				for _, a in ipairs(pj:actions(mark)) do assert.not_equal("mute:off", a.action, "nothing to unmute") end
				local keep = new_pj()
				pjlink(keep, "%1AVMT 21\r")
				pjlink(keep, "%1AVMT 10\r")
				assert.is_true(keep:get("muted"), "default: AVMT 10 leaves the mute alone")
			end)

			it("avmt10.unmutes with the two states unmutes only the AVMT one, and logs a mute:off for that one only", function()
				local pj = new_pj({ set = { ["switches.avmt10.unmutes"] = true, ["switches.mute.shared"] = false } })
				local function actions_since(mark)
					local out = {}
					for _, a in ipairs(pj:actions(mark)) do out[#out + 1] = a.action end
					return out
				end
				pj:key("mute")
				local mark = pj:mark("only the key's mute stands")
				pjlink(pj, "%1AVMT 10\r")
				assert.same({ "laser:on", "avmt_store:10" }, actions_since(mark), "no mute:off: the AVMT state is not muted")
				assert.same({ true, true, false }, { pj:get("muted"), pj:get("muted_key"), pj:get("muted_avmt") })
				pjlink(pj, "%1AVMT 21\r")
				mark = pj:mark("both stand")
				pjlink(pj, "%1AVMT 10\r")
				assert.same({ "laser:on", "mute:off", "avmt_store:10" }, actions_since(mark), "one mute:off, for the AVMT state")
				assert.same({ true, true, false }, { pj:get("muted"), pj:get("muted_key"), pj:get("muted_avmt") })
			end)

			it("volume.reachable_while_muted off: a step while muted changes nothing and is logged", function()
				local pj = new_pj({ set = { ["switches.volume.reachable_while_muted"] = false } })
				pj:key("vol_up")
				assert.equal(21, pj:get("volume"))
				pj:key("mute")
				pj:key("vol_up")
				pjlink(pj, "%2SVOL 1\r")
				assert.equal(21, pj:get("volume"), "unchanged while muted")
				local note = "ignored: a volume step while muted (volume.reachable_while_muted)"
				assert.equal(2, pj:count({ kind = "control", note = note }))
				pj:key("mute")
				pj:key("vol_up")
				assert.equal(22, pj:get("volume"))
				local reach = new_pj()
				reach:key("mute")
				reach:key("vol_up")
				assert.equal(21, reach:get("volume"), "default: reachable while muted")
			end)

			it("k01.ack_volume off: the volume steps are not acknowledged, every other frame still is", function()
				local pj = new_pj({ set = { ["switches.k01.ack_volume"] = false } })
				local k = k01(pj)
				k:write("k01sP201\r")
				assert.equal("", k:wait())
				assert.equal(21, pj:get("volume"), "the step happened")
				k:write("k01sP200\r")
				assert.equal("", k:wait())
				k:write("k01sU008\r")
				assert.equal("k01y\r", k:wait())
				local on = new_pj()
				local k2 = k01(on)
				k2:write("k01sP201\r")
				assert.equal("k01y\r", k2:wait(), "default: acknowledged")
			end)
		end)
	end)

	-- The settling PR of 2026-12-03 (#30): the numbers and behaviour the hardware session measured, on
	-- `ltv3500pro` itself (docs/fake-projector-design.md PW14, PW15, PW6, §8.5); the Python model's twin is
	-- SettledHardwareTests in tools/tests/test_fakepj_model.py, and SC-DG-* and SC-MS-* hold the two together.
	describe("the settling PR of 2026-12-03 (the measured timeline)", function()
		local ENTER, POWER_OFF = "k01sU004\r", "k01s`000\r"
		local POWR1, LKUP = "%2POWR=1\r", "%2LKUP=" .. MAC_UPPER .. "\r"

		-- The clock of the run in seconds, and a move to a given second.
		local function at(pj, seconds)
			drive(pj, math.floor(seconds * 1000 + 0.5) - pj:now_ms())
		end

		local function ports(pj)
			return pj:get("ports.pjlink"), pj:get("ports.k01"), pj:get("ports.udp")
		end

		it("holds the measured numbers and switch defaults", function()
			local prof = FP.resolve(nil, "ltv3500pro")
			local boot = { network_s = 18, notify_s = 25.6, listen_s = 42, accept_s = 42, k01_after_s = 16, picture_s = 31 }
			assert.same(boot, prof.timing.resume)
			assert.same(boot, prof.timing.cold)
			assert.same({ dialog_s = 20, ports_close_s = 3, done_s = 8, ok_ports_close_s = 4, ok_done_s = 9 },
				prof.timing.to_standby)
			assert.same({ ports_close_s = 0.3, done_s = 5.3 }, prof.timing.to_off)
			local sw = prof.switches
			assert.same({ true, "enter_center", true, true, "null" },
				{ sw["power_off.dialog"], sw["power_off.ok_keys"], sw["notify.powr_at_resume"], sw["wol.from_off"],
					sw["pjlink.ires_unavailable"] })
			local round = FP.resolve(nil, "round_timing")
			assert.same({ network_s = 3, notify_s = 3, listen_s = 4, accept_s = 4, k01_after_s = 0, picture_s = 5 },
				round.timing.resume)
			assert.is_false(round.switches["power_off.dialog"])
		end)

		it("raises the dialog on Power_Off, reads ERR3 under it, ends the unit by itself at 23 s (PW14)", function()
			local pj = new_pj({ profile = "ltv3500pro" })
			local k = k01(pj)
			k:write(POWER_OFF)
			assert.equal("k01y\r", k:wait(10))
			assert.same({ "shutting_down", "dialog", "to_standby", "start" },
				{ pj:get("power"), pj:get("foreground"), pj:get("phase.kind"), pj:get("phase.step") })
			assert.same({ "serve", "serve", "serve" }, { ports(pj) })
			assert.equal("%1INPT=ERR3\r", pjlink(pj, "%1INPT ?\r").reply)
			assert.equal("%2IRES=null\r", pjlink(pj, "%2IRES ?\r").reply)
			at(pj, 19.9)
			assert.equal("start", pj:get("phase.step"))
			at(pj, 20)
			assert.equal("dialog_end", pj:get("phase.step"))
			assert.equal(1, pj:count({ action = "power:dialog_timeout" }))
			assert.equal("dialog", pj:get("foreground"))
			at(pj, 22.9)
			assert.equal("serve", pj:get("ports.pjlink"))
			at(pj, 23)
			assert.same({ "refused", "refused", "silent" }, { ports(pj) })
			at(pj, 27.9)
			assert.same({ "shutting_down", "refused" }, { pj:get("power"), pj:get("ports.pjlink") })
			at(pj, 28)
			assert.same({ "standby", "silent", "livetv" }, { pj:get("power"), pj:get("ports.pjlink"), pj:get("foreground") })
			assert.equal(0, pj:count({ action = "power:dialog_ok" }))
		end)

		it("ends the countdown at an OK: the ports close 4 s after it, the unit is silent 5 s later (PW15)", function()
			local pj = new_pj({ profile = "ltv3500pro" })
			local k = k01(pj)
			k:write(POWER_OFF)
			assert.equal("k01y\r", k:wait(10))
			at(pj, 1.5)
			k:write(ENTER)
			assert.equal("k01y\r", k:wait(10))
			assert.same({ "dialog_ok", "dialog" }, { pj:get("phase.step"), pj:get("foreground") })
			assert.equal(1, pj:count({ action = "power:dialog_ok" }))
			assert.equal(1, pj:count({ action = "key:enter" }))
			at(pj, 5.4)
			assert.equal("serve", pj:get("ports.pjlink"))
			at(pj, 5.51)
			assert.same({ "refused", "refused", "silent" }, { ports(pj) })
			at(pj, 10.4)
			assert.equal("shutting_down", pj:get("power"))
			at(pj, 10.51)
			assert.same({ "standby", "silent" }, { pj:get("power"), pj:get("ports.pjlink") })
			at(pj, 40)
			assert.equal(0, pj:count({ action = "power:dialog_timeout" }), "the countdown never ended")
		end)

		it("confirms with enter always and with dpad_center as power_off.ok_keys says (PW15)", function()
			for _, case in ipairs({ { "enter", { enter = true } }, { "enter_center", { enter = true, dpad_center = true } } }) do
				for _, key in ipairs({ "enter", "dpad_center" }) do
					local pj = new_pj({ profile = "ltv3500pro", set = { ["switches.power_off.ok_keys"] = case[1] } })
					pj:key("power")
					assert.equal("dialog", pj:get("foreground"))
					if key == "enter" then
						local k = k01(pj)
						k:write(ENTER)
						k:wait(10)
					else
						pjlink(pj, "%2RCNC 4\r")
					end
					assert.equal(case[2][key] and "dialog_ok" or "start", pj:get("phase.step"), case[1] .. " " .. key)
				end
			end
			local pj = new_pj({ profile = "ltv3500pro" })
			pj:key("power")
			pj:key("ok")
			assert.equal("dialog_ok", pj:get("phase.step"))
		end)

		it("is modal: other keys, a source set or pick and the home screen change nothing under it (PW15)", function()
			local pj = new_pj({ profile = "ltv3500pro" })
			pj:key("power")
			pj:key("home")
			pj:key("settings")
			pj:key("back")
			assert.equal("dialog", pj:get("foreground"))
			pj:key("pick_hdmi2")
			assert.same({ "hdmi1", "dialog" }, { pj:get("source"), pj:get("foreground") })
			assert.equal("%1INPT=OK\r", pjlink(pj, "%1INPT 32\r").reply)
			local k = k01(pj)
			k:write("k01sB024\r")
			assert.equal("k01y\r", k:wait(10))
			k:write("k01sB00A\r")
			assert.equal("k01y\r", k:wait(10))
			assert.equal("%2RCNC=OK\r\r", pjlink(pj, "%2RCNC 8\r").reply)
			assert.same({ "hdmi1", "dialog" }, { pj:get("source"), pj:get("foreground") })
			pj:key("vol_up")   -- the window manager takes the volume and mute keys
			pj:key("mute")
			assert.same({ 21, true }, { pj:get("volume"), pj:get("muted") })
			assert.same({ "ignored", "in a transition" }, { pj:wol_in(FP.magic_packet(MAC)) })
			assert.equal("%1POWR=OK\r", pjlink(pj, "%1POWR 0\r").reply)
			assert.equal(0, pj:count({ action = "power:shutdown" }))
			pj:key("power")
			assert.equal(1, pj:count({ action = "power:standby_key" }))
			assert.equal("start", pj:get("phase.step"))
		end)

		it("takes an OK outside the dialog as the Enter key (PW15)", function()
			local pj = new_pj({ profile = "ltv3500pro" })
			local k = k01(pj)
			k:write(ENTER)
			assert.equal("k01y\r", k:wait(10))
			assert.same({ "on", nil }, { pj:get("power"), pj:get("phase") })
			k:write(POWER_OFF)
			k:wait(10)
			at(pj, 20.5)
			assert.equal("dialog_end", pj:get("phase.step"))
			k:write(ENTER)
			k:wait(10)
			assert.equal("dialog_end", pj:get("phase.step"), "the countdown ended: nothing to confirm")
			assert.equal(0, pj:count({ action = "power:dialog_ok" }))
			at(pj, 23.1)
			assert.equal("refused", pj:get("ports.pjlink"), "the countdown's own timing stands")
		end)

		it("goes straight to the shutdown without a dialog when power_off.dialog is off (PW14)", function()
			local pj = new_pj({ profile = "ltv3500pro", set = { ["switches.power_off.dialog"] = false } })
			local k = k01(pj)
			k:write(POWER_OFF)
			k:wait(10)
			assert.same({ "livetv", "start" }, { pj:get("foreground"), pj:get("phase.step") })
			assert.equal("%1INPT=31\r", pjlink(pj, "%1INPT ?\r").reply)
			at(pj, 2.9)
			assert.equal("serve", pj:get("ports.pjlink"))
			at(pj, 3.05)
			assert.equal("refused", pj:get("ports.pjlink"))
			at(pj, 8.05)
			assert.same({ "standby", "silent" }, { pj:get("power"), pj:get("ports.pjlink") })
			assert.equal(0, pj:count({ action = "power:dialog_ok" }) + pj:count({ action = "power:dialog_timeout" }))
		end)

		it("raises the same dialog for the remote's power key and for key 202 when it acts as power (PW14)", function()
			local pj = new_pj({ profile = "ltv3500pro" })
			pj:key("power")
			assert.equal("dialog", pj:get("foreground"))
			local other = new_pj({ profile = "ltv3500pro", set = { ["switches.k01.key202"] = "standby" } })
			local k = k01(other)
			k:write("k01sA000\r")
			k:wait(10)
			assert.same({ "dialog", "to_standby" }, { other:get("foreground"), other:get("phase.kind") })
		end)

		it("shuts down by POWR 0 with no dialog: ports closed at 0.3 s, silent 5 s later, woken by WoL (PW3)", function()
			local pj = new_pj({ profile = "ltv3500pro" })
			assert.equal("%1POWR=OK\r", pjlink(pj, "%1POWR 0\r").reply)
			assert.same({ "livetv", "to_off" }, { pj:get("foreground"), pj:get("phase.kind") })
			assert.equal("%1INPT=31\r", pjlink(pj, "%1INPT ?\r").reply)
			at(pj, 0.29)
			assert.equal("serve", pj:get("ports.pjlink"))
			at(pj, 0.31)
			assert.equal("refused", pj:get("ports.pjlink"))
			at(pj, 5.25)
			assert.equal("shutting_down", pj:get("power"))
			at(pj, 5.35)
			assert.same({ "off", "silent" }, { pj:get("power"), pj:get("ports.pjlink") })
			assert.equal("woke", (pj:wol_in(FP.magic_packet(MAC))))
			assert.equal("cold", pj:get("phase.kind"))
		end)

		it("boots as measured: ping 18 s, notifications 25.6, picture 31, PJLink 42, 4660 58 (PW6)", function()
			local pj = noisy({ profile = "ltv3500pro", start = "standby", set = {
				["settings.default_source"] = "hdmi2", ["start.source"] = "hdmi2" } })
			pj:set("signal.hdmi2", "3840 2160")
			assert.equal("woke", (pj:wol_in(FP.magic_packet(MAC))))
			at(pj, 17.9)
			assert.same({ "silent", "silent", "silent" }, { ports(pj) })
			assert.is_nil(pj:arp(HOST))
			at(pj, 18.05)   -- the card answers
			assert.same({ "refused", "refused", "silent" }, { ports(pj) })
			assert.equal(MAC, pj:arp(HOST))
			at(pj, 25.5)
			assert.same({}, notified(pj))
			at(pj, 25.65)
			assert.same({ POWR1, LKUP }, notified(pj))
			at(pj, 30.9)
			assert.equal("boot", pj:get("foreground"))
			at(pj, 31.05)
			assert.same({ "livetv", "hdmi2" }, { pj:get("foreground"), pj:get("source") })
			assert.same({}, notified(pj), "the Default Source is the stored one: no change to tell")
			at(pj, 41.9)
			assert.equal("refused", pj:get("ports.pjlink"))
			at(pj, 42.05)
			assert.same({ "serve", "refused", "serve" }, { ports(pj) })
			assert.equal("%1INPT=32\r", pjlink(pj, "%1INPT ?\r").reply)
			assert.equal("%2IRES=3840 2160\r", pjlink(pj, "%2IRES ?\r").reply)
			assert.equal("booting", pj:get("power"))
			at(pj, 57.9)
			assert.equal("refused", pj:get("ports.k01"))
			at(pj, 58.05)
			assert.same({ "on", "serve" }, { pj:get("power"), pj:get("ports.k01") })
		end)

		it("boots from the off after POWR 0 with the same times and a new process's two notifications (PW6)", function()
			local pj = noisy({ profile = "ltv3500pro", start = "off" })
			assert.equal("woke", (pj:wol_in(FP.magic_packet(MAC))))
			at(pj, 25.5)
			assert.same({}, notified(pj))
			at(pj, 25.65)
			assert.same({ POWR1, LKUP }, notified(pj))
			at(pj, 58.05)
			assert.same({ "on", "serve" }, { pj:get("power"), pj:get("ports.k01") })
		end)

		it("answers ARP until the unit is silent: through the dialog and the refused ports (UNIT, C8)", function()
			local pj = new_pj({ profile = "ltv3500pro" })
			pj:key("power")
			at(pj, 22)
			assert.equal(MAC, pj:arp(HOST))
			at(pj, 24)
			assert.equal("refused", pj:get("ports.pjlink"))
			assert.equal(MAC, pj:arp(HOST), "refused, but the card still answers")
			at(pj, 27.9)
			assert.equal(MAC, pj:arp(HOST))
			at(pj, 28.1)
			assert.is_nil(pj:arp(HOST), "standby: no ping, no ARP, no port")
		end)

		it("waits for the 4660 app at a boot only when there is one, and k01_after_s 0 starts both together", function()
			local none = new_pj({ profile = "ltv3500pro", start = "standby", set = { ["switches.k01.enabled"] = false } })
			none:wol_in(FP.magic_packet(MAC))
			at(none, 42.05)
			assert.same({ "on", "serve", "refused" }, { none:get("power"), none:get("ports.pjlink"), none:get("ports.k01") })
			local together = new_pj({ profile = "ltv3500pro", start = "standby", set = { ["timing.resume.k01_after_s"] = 0 } })
			together:wol_in(FP.magic_packet(MAC))
			at(together, 42.05)
			assert.same({ "on", "serve", "serve" },
				{ together:get("power"), together:get("ports.pjlink"), together:get("ports.k01") })
		end)

		it("k01_late: PJLink serves from 42 s alone, and 4660 only at 132 s, after every window a driver waits in", function()
			local pj = new_pj({ profile = "k01_late", start = "standby" })
			pj:wol_in(FP.magic_packet(MAC))
			at(pj, 42.05)
			assert.same({ "booting", "serve", "refused" },
				{ pj:get("power"), pj:get("ports.pjlink"), pj:get("ports.k01") })
			at(pj, 120.05)
			assert.same({ "booting", "serve", "refused" },
				{ pj:get("power"), pj:get("ports.pjlink"), pj:get("ports.k01") }, "still PJLink alone at 120 s")
			at(pj, 132.05)
			assert.same({ "on", "serve", "serve" }, { pj:get("power"), pj:get("ports.pjlink"), pj:get("ports.k01") })
			local cold = new_pj({ profile = "k01_late", start = "off", set = { ["switches.wol.from_off"] = true } })
			cold:wol_in(FP.magic_packet(MAC))
			at(cold, 131)
			assert.equal("refused", cold:get("ports.k01"), "a cold boot is as late")
			at(cold, 132.05)
			assert.equal("serve", cold:get("ports.k01"))
		end)

		it("starts boot_silent at each server's own listen point", function()
			local pj = new_pj({ profile = "ltv3500pro", start = "standby" })
			pj:fault("boot_silent", { server = "k01", s = 5 })
			pj:wol_in(FP.magic_packet(MAC))
			at(pj, 42.05)
			assert.equal("serve", pj:get("ports.pjlink"))
			at(pj, 60)
			assert.equal("backlog", pj:get("ports.k01"), "4660 listens at 58 s and waits 5 s")
			at(pj, 63.1)
			assert.equal("serve", pj:get("ports.k01"))
		end)

		it("scales every new offset with slow_boot, and lets boot_hang reach the notifications only", function()
			local slow = noisy({ profile = "ltv3500pro", start = "standby" })
			slow:fault("slow_boot", { factor = 2 })
			slow:wol_in(FP.magic_packet(MAC))
			at(slow, 51.1)
			assert.same({}, notified(slow))
			at(slow, 51.3)
			assert.same({ POWR1, LKUP }, notified(slow))
			at(slow, 115)
			assert.equal("refused", slow:get("ports.k01"))
			at(slow, 116.1)
			assert.same({ "on", "serve" }, { slow:get("power"), slow:get("ports.k01") })
			local hang = noisy({ profile = "ltv3500pro", start = "standby" })
			hang:fault("boot_hang")
			hang:wol_in(FP.magic_packet(MAC))
			at(hang, 26)
			assert.same({ POWR1, LKUP }, notified(hang))
			at(hang, 300)
			assert.same({ "booting", "refused", "refused", "silent" }, { hang:get("power"), ports(hang) })
		end)

		it("ends the dialog screen at a direct jump to on", function()
			local pj = new_pj({ profile = "ltv3500pro" })
			pj:key("power")
			assert.equal("dialog", pj:get("foreground"))
			pj:set("power", "on")
			assert.same({ "on", "livetv" }, { pj:get("power"), pj:get("foreground") })
			assert.equal("%1INPT=31\r", pjlink(pj, "%1INPT ?\r").reply)
		end)

		it("reads the new timing keys and refuses an unknown one", function()
			local pj = new_pj({ profile = "ltv3500pro" })
			pj:set("timing.to_standby.dialog_s", 5)
			pj:key("power")
			at(pj, 5.1)
			assert.equal("dialog_end", pj:get("phase.step"))
			assert.has_error(function() pj:set("timing.to_standby.dialog_x", 5) end)
		end)
	end)
end)
