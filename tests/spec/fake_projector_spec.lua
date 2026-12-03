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
	local pj = FP.new(opts)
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
			local pj = FP.new()
			local r = pjlink(pj, "%1POWR ?\r")
			assert.same({ "ok", "PJLINK 0 \r", "%1POWR=1\r", "fin" }, { r.connect, r.greeting, r.reply, r["end"] })
			assert.equal("%2POWR=1\r", pjlink(pj, "%2POWR ?\r").reply, "POWR: class 1 only when asked in class 1")
			assert.equal(2, pj:count({ kind = "rx", cmd = "POWR ?" }))
		end)

		it("gives each command its fixed reply class (08 R2.2)", function()
			local pj = FP.new()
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
			local pj = FP.new()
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
			local pj = FP.new()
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
			local pj = FP.new()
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
			local pj = FP.new()
			assert.equal("%1NAME=AWOL\r", pjlink(pj, "\0\0junk%1NAME ?\r").reply)
			for _, line in ipairs({ "NAME ?\r", "%1NAME\r", "%1name ?\r" }) do
				local r = pjlink(pj, line)
				assert.same({ "", "fin" }, { r.reply, r["end"] }, line)
			end
			assert.equal("%1NAME=AWOL\r", pjlink(pj, "%1NAME ?\n").reply, "LF ends a line")
			assert.equal("%1NAME=AWOL\r", pjlink(pj, "%1NAME ?\r\n").reply, "so does CR LF")
		end)

		it("reads one line: a second in the same write is discarded (FIN), one sent after the read an RST (PJ5)", function()
			local pj = FP.new()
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
			local pj = FP.new()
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
			local pj = FP.new({ profile = "fixed" })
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
			local pj = FP.new()
			assert.equal("%1AVMT=OK\r", pjlink(pj, "%2AVMT 31\r").reply)
			assert.same({ false, true }, { pj:get("laser"), pj:get("muted") })
			assert.equal("%1AVMT=31\r", pjlink(pj, "%1AVMT ?\r").reply)
			pj:key("mute")
			assert.equal("%1AVMT=31\r", pjlink(pj, "%1AVMT ?\r").reply, "the remote does not change it")
			assert.same({ "", "fin" }, { pjlink(pj, "%1AVMT 12\r").reply, "fin" })
		end)
	end)

	describe("power, sources and settings (§1)", function()
		it("goes to standby on the 4660 power key, wakes on a magic packet, and only LKUPs (PW2, PW4, PW6)", function()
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
			assert.same({ "%2LKUP=" .. MAC_UPPER .. "\r" }, notified(pj), "POWR=1 once per process (08 R2.4)")
			drive(pj, 1000)
			assert.equal("serve", pj:get("ports.pjlink"))
			assert.equal("boot", pj:get("foreground"))
			drive(pj, 1000)
			assert.same({ "on", "livetv" }, { pj:get("power"), pj:get("foreground") })
			assert.equal("ignored", (pj:wol_in(FP.magic_packet(MAC))))
		end)

		it("shuts down in full on POWR 0, ignores Wake-on-LAN from off, cold-boots on the remote (PW3, PW5)", function()
			local pj = noisy()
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
			local pj = FP.new({ set = { ["switches.mains.after"] = "boot" } })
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
			local pj = FP.new()
			pj:event("firmware_update", { sver = "V1.00.1B.20260101" })
			drive(pj, 10000 + 120000 + 45000)
			assert.equal("on", pj:get("power"))
			assert.equal("V1.00.1B.20260101", pj:get("identity.sver"))
			assert.same({ false, false }, { pj:get("settings.pjlink"), pj:get("settings.wol") })
			assert.same({ pjlink = "refused", k01 = "serve", udp = "silent" }, pj:get("ports"))
			assert.has_error(function() FP.new({ start = "standby" }):event("factory_reset") end)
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
			local pj = FP.new()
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
			local pj = FP.new({ start = "standby" })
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
			local pj = FP.new()
			local got = datagram(pj, 4352, "x%2SRCHy")
			assert.equal(1, #got)
			assert.same({ 4352, "%2ACKN=" .. MAC_UPPER, HOST, 4352 }, { got[1].port, got[1].data, got[1].from_host,
				got[1].from_port })
			assert.same({}, datagram(pj, 4352, "%2LKUP?"), "anything else is ignored")
			local fixed = FP.new({ profile = "fixed" })
			local reply = datagram(fixed, 4352, "%2SRCH\r", { source_port = 50123 })
			assert.same({ 50123, "%2ACKN=" .. MAC .. "\r" }, { reply[1].port, reply[1].data }, "the design's form")
			local asleep = FP.new({ start = "standby" })
			assert.same({}, datagram(asleep, 4352, "%2SRCH"))
		end)
	end)

	describe("the 4660 server (§3, 08 R1, R3)", function()
		it("ACKs a frame on a kept connection and matches each read whole (K2, K3, K5)", function()
			local pj = FP.new()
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
			local pj = FP.new()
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
			local pj = FP.new({ set = { ["switches.k01.wildcard"] = "strict", ["switches.k01.out_of_range"] = "nak" } })
			local k = k01(pj)
			k:write("k01sP050\r")
			assert.equal("k01y\r", k:wait())
			assert.equal(50, pj:get("volume"))
			k:write("k01sP150\r")
			assert.equal("k01n\r", k:wait())
			k:write("k01sP050\rk01sP060\r")
			assert.equal("", k:wait(), "strict: two value frames in one chunk match nothing")
			local clamp = FP.new({ set = { ["switches.k01.out_of_range"] = "clamp" } })
			local c = k01(clamp)
			c:write("k01sP150\r")
			assert.equal("k01y\r", c:wait())
			assert.equal(100, clamp:get("volume"))
		end)

		it("accepts a burst of connections 100 ms apart and leaves a closed peer's socket open (08 R3.3)", function()
			local pj = FP.new()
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
			local pj = FP.new({ set = { ["k01_queries.power.frame"] = "TEST-ONLY-POWER?\r" } })
			local k = k01(pj)
			k:write("TEST-ONLY-POWER?\r")
			assert.equal("Now ON\n", k:wait())
		end)
	end)

	describe("Wake-on-LAN (§4)", function()
		it("finds the MAC anywhere, ignores another's, and starts one boot per burst (WL2, WL3, WL5)", function()
			local pj = FP.new({ start = "standby" })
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
			local pj = FP.new()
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
			local pj = FP.new()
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
			local pj = FP.new()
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
				local p = FP.new()
				p:fault(fault[1], fault[2])
				local r = pjlink(p, "%1POWR 0\r", { wait_ms = 5000 })
				assert.equal(1, p:count({ kind = "exec", action = "power:shutdown" }), fault[1])
				assert.equal("rst", r["end"], fault[1])
				assert.not_equal("%1POWR=OK\r", r.reply, fault[1])
			end
			-- before_action holds the whole command: nothing ran, so nothing is logged, until it runs.
			local held = FP.new()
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
			local pj = FP.new()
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
			local pj = FP.new({ start = "standby" })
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
			local pj = FP.new()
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
			local asleep = FP.new({ start = "standby" })
			asleep:fault("wol_ignore")
			assert.same({ "ignored", "lost (wol_ignore)" }, { asleep:wol_in(FP.magic_packet(MAC)) })
			assert.equal("woke", (asleep:wol_in(FP.magic_packet(MAC))))
		end)
	end)

	describe("the log and state (§1.1, §6.4, §6.5)", function()
		it("counts what was received and what ran, by filter and since a mark; reset keeps the log", function()
			local pj = FP.new()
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
			local pj = FP.new({ start = "standby", set = { ["settings.notify_ip"] = CONTROLLER } }):attach(fake)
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
			assert.same({ "%2LKUP=" .. MAC_UPPER .. "\r<" .. HOST }, data)
			local talk = {}
			tracked_client(c4, talk, { read = "\r", on_read = function(c, d)
				if d:find("^PJLINK") then
					c:Write("%1INPT 33\r")
					c:ReadUntil("\r")
				end
			end }):Connect(HOST, 4352)
			c4.advance(100)
			assert.same({ "connect@8000", "read PJLINK 0 \r@8000", "read %1INPT=OK\r@8000", "disconnect 0 " }, talk)
			assert.same({ "%2LKUP=" .. MAC_UPPER .. "\r<" .. HOST, "%2INPT=33\r<" .. HOST }, data)
			assert.equal("hdmi3", pj:get("source"))
			c4:SendBroadcast("%2SRCH\r", 4352)
			c4.advance(10)
			assert.equal("%2ACKN=" .. MAC_UPPER .. "<" .. HOST, data[3])
			assert.equal(8.11, math.floor(pj:get("clock_s") * 100 + 0.5) / 100, "the fake runs on the runtime's clock")
		end)

		it("makes two writes of one timer callback one 4660 chunk, and writes a millisecond apart two", function()
			local c4 = fake.install_c4()
			local pj = FP.new():attach(fake)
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
end)
