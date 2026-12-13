-- Minimal stand-in for the DriverWorks runtime: the C4 calls the drivers
-- make, recorded so specs can assert on them. Ported from the owner's Modern
-- Forms project (corytron/c4-modernforms-driver, tests/helpers/fake_c4.lua at
-- b73ec58), which took it from the Hue project (corytron/c4-hue-driver), where
-- each fake was added when a driver started using that documented API, and
-- left out the Hue project's coupling to its own drivers and fakes. Here only
-- the module prefixes, the default driver file and the comments change. Add
-- a method here when a driver starts using a new documented API, with the SDK
-- file it follows. Shapes marked [verified: hardware] were seen on the
-- owner's controller (OS 3.4.2) by the Hue project.
--
-- The project model
-- -----------------
-- fake.project is one Control4 project shared by every runtime of a harness
-- run (several drivers loaded, then fake.pair):
--
--   fake.project.rooms[id]   = { name, floor_id, floor_name }
--   fake.project.devices[id] = { name, room_id, c4i, driver_name, proxy_id, proxy_binding }  -- a protocol driver
--                            | { name, room_id, c4i, driver_name, protocol_id }              -- its proxy device
--
-- A driver.xml with several <proxy> elements (the Modern Forms fan driver:
-- the fan on 5001, the light_v2 on 5002) gets one proxy device per element,
-- in the order the xml declares them: proxy_id and proxy_binding are the first one's, and the
-- others are listed in `more_proxies = { { id, binding }, ... }`, a key only
-- a driver with two or more proxies has. fake.proxy_id(env, binding) is the
-- proxy device on one of them. GetBoundConsumerDevices(device, binding) and
-- GetBoundProviderDevice(proxy, binding) answer for each of them.
--
-- `name` is the Composer display name; `driver_name` the driver's <name>,
-- which is what GetBoundConsumerDevices reports. Shapes of the lookups
-- (numeric roomId, nested GetProjectHierarchy with numeric types, no proxies
-- key for a combo driver) follow the OS 3.4.2 hardware notes in the comments.
--
-- Reset rule: fake.install_c4 and fake.load_driver start a fresh project
-- (they already start fresh driver modules and routes) holding the default
-- room 7 "Example Room" on floor 3 "Main" and the new runtime's own device
-- (id C4:GetDeviceID(), room 7, name and proxies from src/<driver>/driver.xml).
-- fake.pair registers both drivers too, so load every driver first, then add
-- rooms or move devices, then pair. fake.reset_project() from a spec goes
-- back to the default room plus the loaded drivers' own devices.
--
-- A driver this project does not ship (a keypad, a light_v2 device in a
-- spec) is described with fake.define_driver(name, xml): AddDevice then
-- registers it with the name and proxies its xml declares.
--
-- C4:AddDevice registers the new device and, when the driver's xml declares
-- a <proxy> (one that is not the driver itself), its proxy device (ids
-- 3001, 3002, ...; the callback still gets (id, {})). The protocol <-> proxy
-- binding is implied by the project rather than listed in c4.bindings
-- (which specs count), and GetBoundConsumerDevices(protocolId, 5001)
-- answers from it [verified: hardware]. Every runtime registers its own
-- device the same way, so a runtime of a driver with proxies already holds
-- the first ids (3001, 3002, ... in the order its xml declares them) and the
-- first proxy AddDevice hands out is the next one. A combo driver (the
-- scaffold's awol_ltv3500) holds none, and AddDevice's first proxy is 3001.
--
-- C4:Bind and C4:Unbind deliver OnBindingChanged(binding, class, bound,
-- otherId, otherBinding) to both drivers when both ends of the binding are
-- loaded drivers (after fake.pair), provider first; otherwise nothing fires
-- and the spec calls OnBindingChanged itself, as single-driver specs do.
-- fake.pair's own Bind runs before the pair is routed and stays silent, like
-- a binding that already existed at project load.
--
-- fake.delete_device(id) is Composer's Delete: the driver's
-- OnDriverRemovedFromProject(), then OnDriverDestroyed("DIT_LOADED") with
-- its timers killed [verified: API 22/_26, 22/_24], its queued SendToDevice
-- messages delivered, then every binding of the device removed with
-- OnBindingChanged(..., false, ...) to the other side [assumed: that Director
-- notifies on delete], then the device and its proxies leave the project.
--
-- Added in the Modern Forms project for its fan driver's specs: several
-- proxies per driver (fake.proxy_id); c4.proxy_messages(binding) and the
-- COMMAND / NOTIFY argument SendToProxy records; c4.advance(ms), which moves
-- the clock and fires what falls due on the way; t:fail(code, msg),
-- t.finished and c4.open_transfers() for url transfers; c4.json_decode_raises;
-- fake.link_keypad / fake.unlink_keypad for a keypad button on a Button Link;
-- the dynamic network calls (CreateNetworkConnection, NetPortOptions,
-- NetConnect, NetDisconnect, SendToNetwork) and fake.network_receive.
--
-- Added for the fake projector (docs/fake-projector-design.md §7.5, and
-- docs/v1-design.md §11.1): the network transport hook,
-- fake.set_net_transport(t), described above new_c4 ("The network transport
-- hook"). Without a transport every network call stays record-only, as
-- before. With one (tests/helpers/fake_projector.lua, real_net.lua) the
-- dynamic connection calls, C4:CreateTCPClient()'s object, C4:SendWOL,
-- C4:SendBroadcast and UDP C4:CreateServer / DestroyServer reach it, and
-- c4.advance steps through its events with the timers. Also new, with or
-- without a transport: GetBindingAddress, SetBindingAddress,
-- SetBindingStatus, GetDeviceMAC, GetControllerNetworkAddress, Hash (MD5),
-- GetSupportedDigests, and the spec hooks fake.identify_network,
-- fake.set_device_mac and fake.net_record.
--
-- Added on 2026-12-03 for address finding and following, the hub and the
-- power timing (docs/address-follow-design.md §12.7, docs/v1-design.md §11.1,
-- V63). Every one is a switch or helper with a default that keeps what the
-- specs of v1 rely on; each is marked [assumed] where no SDK file or hardware
-- note shows it, and the Composer check that would settle it (K3, K8, K9,
-- AFK1) is named at the switch. They are per harness run: fake.install_c4 and
-- fake.load_driver start a run with every one at its default, so set them
-- after loading.
--
--   Binding behaviour (K3): c4.binding_write (what C4:SetBindingAddress does),
--   c4.binding_write_callback and c4.binding_edit_callback (what raises
--   OnNetworkBindingChanged), c4.binding_write_unaddressed,
--   c4.binding_clear_empty, c4.composer_revert, fake.restart, and
--   fake.network_page. See "Binding behaviour" below. The string-valued switches
--   (those, c4.arp_mode, c4.enumeration, c4.udp_reuse, fake.udp_reuse) raise on a
--   spelling they do not know, naming the valid ones; hyphens read as underscores.
--   fake.restart also hands an attached transport to the new runtime (its
--   optional t:rebind(new_c4, old_c4)), keeps the messages fake.delay still owes,
--   lets opts.gap_ms pass for the other runtimes, and after how = "power" empties
--   the ARP table.
--   ARP by address (K3b): fake.arp, fake.arp_flush, fake.arp_table,
--   c4.arp_mode (tracks, lags, stale, device_keyed, nil), fake.arp_ttl_ms.
--   The controller-wide UDP table (K9): UDP servers register in one table with
--   or without a transport, a second bind on a taken port fails unless
--   fake.udp_reuse (or c4.udp_reuse) says it succeeds.
--   Time and messages (AFK1): fake.run(ms), fake.delay(ms), fake.lose_messages,
--   fake.drop_empty_params, c4.lost, c4.next_due_in().
--   Enumeration (K8): c4.enumeration, c4.enumeration_omit, c4.by_c4i_shape,
--   fake.add_device, and c4.os_version for GetVersionInfo.
--
-- Added for 2.0 (docs/projector-driver-design.md L1 to L5, the cutover of its section 7): GetDevices
-- already takes several C4iNames; GetDriverConfigInfo answers any root-level tag from the driver's xml
-- (so "proxies" is the declared proxy; c4.config_info overrides a tag); GetBindingsByDevice answers the
-- Network page of a device, with the switches c4.bindings_by and c4.bindings_shape [assumed: K8, PQ4], and
-- GetNetworkBindingsByDevice, the family's second source, with c4.network_bindings (no addr by default);
-- fake.add_device takes opts.address and opts.udp; fake.V1_FILE, fake.V1_XML and fake.add_v1_device
-- describe 1.0's tv package, which left src/; fake.device_address, fake.set_device_address,
-- fake.hold_udp and fake.release_udp model another device's address and its hold on UDP 4352, which
-- fake.delete_device gives up.
--
-- Added for 2.0 beta 2 (docs/projector-driver-design.md §10, E5): system events. A loaded driver sees the
-- C4SystemEvents global (fake.SYSTEM_EVENTS), C4:RegisterSystemEvent and C4:UnregisterSystemEvent record
-- the registrations (c4.system_events), and fake.system_event(env, "OnPIP") fires one at a runtime that
-- registered it. Nothing fires by itself: a spec that binds or unbinds says when Director would.

local json = require("dkjson")

local fake = {}

-- Project constants: the location ids and names of the default tree
-- [assumed]; the location types GetProjectHierarchy reports are the
-- controller's numbers [verified: hardware OS 3.4.2].
local SITE_ID, SITE_NAME = 1, "Home"
local BUILDING_ID, BUILDING_NAME = 2, "House"
local DEFAULT_FLOOR_ID, DEFAULT_FLOOR_NAME = 3, "Main"
local DEFAULT_ROOM_ID, DEFAULT_ROOM_NAME = 7, "Example Room"
local FIRST_PROXY_ID = 3001
local ROOM_C4I = "roomdevice.c4i"   -- [verified: Snap One's common lib, lib.lua HideProxyInAllRooms; hardware]
fake.location_types = { site = 2, building = 3, floor = 4, room = 8 }

-- Driver xml, read once per driver directory under src/; nil when absent.
-- fake.define_driver's entries come first.
local xml_cache = {}
local defined = {}
local function driver_xml(driver)
	if defined[driver] then
		return defined[driver]
	end
	if xml_cache[driver] == nil then
		local file = io.open("src/" .. driver .. "/driver.xml")
		xml_cache[driver] = file and file:read("*a") or false
		if file then file:close() end
	end
	return xml_cache[driver] or nil
end

-- Describe a driver that has no src/<name>/driver.xml, by the xml Composer
-- would read from it (at least its <name>, and a <proxy> if it has one), so
-- AddDevice("<name>.c4z") registers it as Composer would. nil forgets it.
-- It cannot stand in for one of the project's own drivers.
function fake.define_driver(name, xml)
	assert(type(name) == "string" and name ~= "", "fake.define_driver: a driver name")
	if xml ~= nil then
		local file = io.open("src/" .. name .. "/driver.xml")
		if file then
			file:close()
			error("fake.define_driver: src/" .. name .. "/driver.xml exists; load that driver instead")
		end
	end
	defined[name] = xml
end

-- Every <proxy> a driver xml declares, in order: { { c4i = "tv.c4i",
-- binding = 5001 }, ... }. "<proxy>" or "<proxy attr=...>", never the
-- enclosing "<proxies>". A combo driver's proxy names the driver itself and
-- is no separate device: such a driver lists without a proxies key
-- [verified: hardware].
local function declared_proxies(xml, base)
	local out = {}
	local text = xml:gsub("<proxy>", "<proxy >")
	for attrs, name in text:gmatch("<proxy%s([^>]*)>(.-)</proxy>") do
		if name ~= base then
			out[#out + 1] = { c4i = name .. ".c4i", binding = tonumber(attrs:match('proxybindingid="(%d+)"')) or 5001 }
		end
	end
	return out
end

-- What Composer would take from a driver file: its display name and the
-- proxies it declares, if any. Unknown drivers get their base name, no proxy.
local function driver_info(file)
	local base = tostring(file):gsub("%.c4[iz]$", "")
	local xml = driver_xml(base)
	if not xml then
		return { name = base, proxies = {} }
	end
	return {
		name = xml:match("<name>(.-)</name>") or base,
		proxies = declared_proxies(xml, base),
	}
end

-- A device and its proxy share the Composer name AddDevice gave them, and
-- both remember the driver's <name> (driver_name), which is what
-- GetBoundConsumerDevices reports [verified: hardware].
local function add_device_entry(id, file, name, room_id)
	local info = driver_info(file)
	local rec = { name = name or info.name, room_id = room_id, c4i = file, driver_name = info.name }
	fake.project.devices[id] = rec
	for i, proxy in ipairs(info.proxies) do
		local pid = fake.project.next_proxy_id
		fake.project.next_proxy_id = pid + 1
		if i == 1 then
			rec.proxy_id, rec.proxy_binding = pid, proxy.binding
		else
			rec.more_proxies = rec.more_proxies or {}
			table.insert(rec.more_proxies, { id = pid, binding = proxy.binding })
		end
		fake.project.devices[pid] = { name = rec.name, room_id = room_id, c4i = proxy.c4i, protocol_id = id,
			driver_name = info.name }
	end
	return rec
end

-- The proxy devices of a protocol device's record, the first declared first:
-- { { id, binding }, ... }; none for a driver without a proxy, or no record.
local function proxies_of(rec)
	local out = {}
	if rec and rec.proxy_id then
		out[1] = { id = rec.proxy_id, binding = rec.proxy_binding }
		for _, proxy in ipairs(rec.more_proxies or {}) do
			out[#out + 1] = proxy
		end
	end
	return out
end

-- The protocol device behind an id that may name its proxy.
local function protocol_id_of(id)
	local rec = fake.project.devices[id]
	return rec and rec.protocol_id or id
end

local function remove_device_entry(id)
	id = protocol_id_of(id)
	local rec = fake.project.devices[id]
	if not rec then return nil end
	fake.project.devices[id] = nil
	for _, proxy in ipairs(proxies_of(rec)) do
		fake.project.devices[proxy.id] = nil
	end
	return rec, id
end

-- The name the bound-device lookups report: the driver's <name>, not the
-- Composer display name [verified: hardware]; "Device N" when unknown.
local function bound_name(id)
	local rec = fake.project.devices[id]
	return rec and rec.driver_name or ("Device " .. tostring(id))
end

-- "22,34,56" (the documented filter shape [verified: API 22/_9]) -> set.
-- A table raises, as on the controller [verified: hardware].
local function csv_set(value, what, numeric)
	assert(type(value) ~= "table", what .. " should be a string")
	local set = {}
	for item in tostring(value):gmatch("[^,%s]+") do
		set[numeric and tonumber(item) or item] = true
	end
	return set
end

-- A C4LuaUrl look-alike: records the request, and lets a spec drive the
-- response through respond_headers()/chunk()/done(), or respond() for the
-- common one-shot case, or redirect() for a 3xx.
--
-- A true returned from OnHeaders or OnBodyChunk aborts the transfer [SDK
-- 35_url/_9-OnHeaders, 35_url/_7-OnBodyChunk]: `aborted` and `cancelled`
-- are set and later chunks are not delivered (a spec clears `cancelled` to
-- model a transfer that keeps calling back). With the low-level
-- respond_headers()/chunk() the spec ends an aborted transfer itself
-- (done(-1)); respond() and redirect() end it with errCode -1, as Director
-- does for an aborted transfer [SDK 35_url/_8-OnDone], and deliver no body
-- after an aborting OnHeaders.
--
-- `finished` is set once OnDone has been delivered (by done(), respond(),
-- redirect() or fail(): the transfer is over, or would be, whether or not the
-- driver set an OnDone), and c4.open_transfers() lists the started transfers
-- that are neither finished nor cancelled.
local function new_transfer(c4)
	local t = {
		options = {},
		callbacks = {},
		cancelled = false,
		aborted = false,
		started = false,
		finished = false,
	}

	local function setter(name)
		return function(self, fn)
			self.callbacks[name] = fn
			return self
		end
	end
	t.OnDone = setter("done")
	t.OnHeaders = setter("headers")
	t.OnBody = setter("body")
	t.OnBodyChunk = setter("chunk")

	function t:SetOption(name, value)
		self.options[name] = value
		return self
	end

	function t:SetOptions(opts)
		for k, v in pairs(opts) do
			self.options[k] = v
		end
		return self
	end

	local function start(self, method, url, data, headers)
		assert(not self.started, "transfer already started")
		self.started = true
		self.method, self.url, self.data, self.headers = method, url, data, headers or {}
		table.insert(c4.transfers, self)
		return self
	end
	function t:Get(url, headers) return start(self, "GET", url, nil, headers) end
	function t:Post(url, data, headers) return start(self, "POST", url, data, headers) end
	function t:Put(url, data, headers) return start(self, "PUT", url, data, headers) end
	function t:Delete(url, headers) return start(self, "DELETE", url, nil, headers) end
	function t:Custom(url, method, data, headers) return start(self, method, url, data, headers) end

	function t:Cancel()
		self.cancelled = true
		return self
	end

	function t:TicketId()
		return self.started and 1 or 0
	end

	-- Spec-side drivers of the response.
	t.responses = {}

	function t:respond_headers(code, headers)
		local response = { code = code, headers = headers or {} }
		table.insert(self.responses, response)
		if self.callbacks.headers then
			local abort = self.callbacks.headers(self, response)
			if abort then self.cancelled, self.aborted = true, true end
		end
		return response
	end

	function t:chunk(data)
		assert(#self.responses > 0, "respond_headers() before chunk()")
		if self.callbacks.chunk and not self.cancelled then
			local abort = self.callbacks.chunk(self, self.responses[#self.responses], data)
			if abort then self.cancelled, self.aborted = true, true end
		end
	end

	function t:done(err_code, err_msg)
		self.finished = true
		if self.callbacks.done then
			self.callbacks.done(self, self.responses, err_code or 0, err_msg)
		end
	end

	-- The transfer failed before any response came (a refused connection, a
	-- timeout): OnDone gets that error and no responses [SDK 35_url/_8-OnDone:
	-- a number as errCode, the details in errMsg]. An error after headers is
	-- done(code, msg).
	function t:fail(err_code, err_msg)
		assert(type(err_code) == "number" and err_code ~= 0, "t:fail needs the error code, a number other than 0")
		self.finished = true
		if self.callbacks.done then
			self.callbacks.done(self, {}, err_code, err_msg)
		end
	end

	-- Complete the transfer with one response. Mirrors the controller: with no
	-- OnBodyChunk callback the body is aggregated into response.body. An
	-- aborted transfer (see above) gets no body after its headers and ends
	-- with errCode -1.
	function t:respond(code, body, headers)
		local response = self:respond_headers(code, headers)
		if self.aborted then
			return self:done(-1, nil)
		end
		if self.callbacks.chunk then
			self:chunk(body or "")
		else
			response.body = body or ""
			if self.callbacks.body then
				self.callbacks.body(self, response)
			end
		end
		self:done(self.aborted and -1 or 0, nil)
	end

	-- A redirect: a 3xx response (302 by default) with a Location header.
	-- C4:url follows it by itself, OnHeaders running once per response [SDK
	-- 35_url/_9-OnHeaders], so the spec answers the followed request with
	-- respond() on the same transfer and OnDone gets both responses. When
	-- OnHeaders aborts on the 3xx, the transfer ends at once with errCode -1.
	function t:redirect(code, location)
		self:respond_headers(code or 302, { Location = location })
		if self.aborted then
			self:done(-1, nil)
		end
	end

	return t
end

-- The loaded runtimes of this harness run (fake.load_driver / install_c4
-- start a new list, fake.pair adds both drivers), and lookups over them.
local envs = {}

local function add_env(env)
	for _, e in ipairs(envs) do
		if e == env then return end
	end
	table.insert(envs, env)
end

-- The loaded driver whose device id this is, or nil (deleted drivers never match).
local function env_for(id)
	for _, env in ipairs(envs) do
		if env.C4.device_id == id and not env.C4.removed then return env end
	end
	return nil
end

-- Forward declared: runs fn with env's globals in place (defined below).
local as

local function deliver_binding_changed(env, binding, class, bound, other_id, other_binding)
	if env and type(env.OnBindingChanged) == "function" then
		as(env, env.OnBindingChanged, binding, class, bound, other_id, other_binding)
	end
end

-- Both sides hear about a binding only when both are loaded drivers.
local function notify_binding(b, bound)
	local provider, consumer = env_for(b.provider), env_for(b.consumer)
	if not (provider and consumer) then return end
	deliver_binding_changed(provider, b.provider_binding, b.class, bound, b.consumer, b.consumer_binding)
	deliver_binding_changed(consumer, b.consumer_binding, b.class, bound, b.provider, b.provider_binding)
end

-- The network transport hook (docs/fake-projector-design.md §7.5) -----------
--
-- fake.set_net_transport(t) routes the runtime's network calls through a
-- transport: tests/helpers/fake_projector.lua (pj:attach(fake)) in the busted
-- specs, tests/helpers/real_net.lua end to end. nil restores the record-only
-- behaviour: every call is recorded in c4.calls, nothing connects, nothing
-- answers, no callback fires. A transport implements
--   t:tcp_connect({ id, host, port })   the outcome comes as an event
--   t:tcp_send(id, data)                one call, one write
--   t:tcp_close(id)                     FIN
--   t:udp_send(host, port, data, opts)  opts.broadcast, opts.source_port
--   t:udp_listen(port) -> true | nil, err    one listener per port
--   t:udp_unlisten(port)
--   t:next_due() -> fake ms of the next event it holds, or nil
--   t:arp(host) -> optional: the MAC the controller's ARP table would learn for that address (see
--     "ARP by address" below), nil when no host answers there
--   t:rebind(new_c4, old_c4) -> optional: fake.restart ended the runtime old_c4 and started the same device
--     as new_c4 (whose clock carries on from old_c4's plus the gap); a transport that reads old_c4's clock
--     reads new_c4's from now on and runs through the gap, one attached to another runtime does nothing
--   t:take_due(now_ms) -> the events with at_ms <= now_ms, in order:
--     { at_ms, kind = "connected" | "refused" | "timeout" | "data" | "closed" | "reset" | "datagram",
--       id, data, port, from_host, from_port }
-- and c4.advance(ms) steps through the runtime's timers, Director's own
-- deliveries (below) and the transport's events in time order: at the same
-- millisecond a timer goes first, then Director's deliveries, then the
-- transport's events [assumed: the pessimistic order, a deadline before the
-- answer that meets it]. fake.net_deliver(ev) delivers one event as c4.advance
-- would (for a harness that takes the events itself).
--
-- What Director reports for each event is this runtime's model. Director calls
-- back asynchronously: an ONLINE, OFFLINE or status that a call causes is
-- delivered by the next c4.advance (advance(0) included), never inside the
-- call. Each fake below cites its SDK file (API = ~/c4-tools/reference/
-- docs-driverworks-api/source/includes/) and marks what no SDK file or
-- hardware note shows [assumed].
--
-- Test hooks: fake.identify_network(env, binding, address[, mac]) (the
-- dealer's Network tab), fake.set_device_mac(env, binding, mac) (the ARP
-- entry C4:GetDeviceMAC reads), c4.net_never_report (true, or a function(host,
-- port) -> true: a connect gets no callback at all and never reaches the
-- transport), fake.net_record() (everything handed to the network, with or
-- without a transport: { op, args }), c4.tcp_errors, c4.digests,
-- c4.controller_address, c4.net_connect_timeout_ms (see new_c4).

local net = {}

local function net_reset(t)
	net.transport = t
	net.conns = {}       -- connection id -> { kind = "binding" | "client", env, c4, ... }
	net.udp = {}         -- the controller's UDP port -> { kind = "server" | "connection", env, c4, ... }
	net.udp_extra = {}   -- port -> the further holders of a port a reuse bind shared (fake.udp_reuse)
	net.pending = {}     -- Director's own deliveries: { at, seq, env, fn, dead }
	net.seq = 0
	net.next_id = 0
	net.next_port = 49151
	net.record = {}
end
net_reset(nil)

-- Tracking for the specs (#55; docs/projector-driver-design.md G1, G2). It changes nothing the driver sees: every
-- C4LuaTCPClient of this harness run, oldest first, with what was done to it and when. fake.load_driver and
-- fake.install_c4 start a new list (run_reset); fake.restart keeps it, so a client a runtime left open is still
-- listed after its teardown. Read with fake.tcp_clients (below new_tcp_client).
local tcp_log = {}

local TRANSPORT_METHODS = { "tcp_connect", "tcp_send", "tcp_close", "udp_send", "udp_listen", "udp_unlisten",
	"next_due", "take_due" }

function fake.set_net_transport(t)
	if t ~= nil then
		for _, name in ipairs(TRANSPORT_METHODS) do
			assert(type(t[name]) == "function", "fake.set_net_transport: the transport has no " .. name)
		end
	end
	net_reset(t)
end

function fake.net_transport()
	return net.transport
end

-- Everything handed to the network since the transport was set (or cleared),
-- in order: { op = "tcp_connect" | "tcp_send" | "tcp_close" | "udp_send" |
-- "udp_listen" | "udp_unlisten", args = { ... } }, whether or not a transport
-- took it. An empty list means nothing was sent.
function fake.net_record()
	local out = {}
	for i, r in ipairs(net.record) do out[i] = { op = r.op, args = r.args } end
	return out
end

-- Record one operation, then hand it to the transport (when there is one).
local function net_send(op, ...)
	net.record[#net.record + 1] = { op = op, args = { ... } }
	local t = net.transport
	if t then return t[op](t, ...) end
	return nil
end

local function next_port()
	net.next_port = net.next_port + 1
	return net.next_port
end

local function net_later(env, at, fn)
	net.seq = net.seq + 1
	local item = { at = at, seq = net.seq, env = env, fn = fn }
	local i = #net.pending
	while i >= 1 and (net.pending[i].at > at or (net.pending[i].at == at and net.pending[i].seq > item.seq)) do
		i = i - 1
	end
	table.insert(net.pending, i + 1, item)
	return item
end

-- A driver entry point, with its globals in place, when the driver has it.
local function call_entry(env, name, ...)
	if type(env[name]) == "function" then as(env, env[name], ...) end
end

-- Director 4.0.0 or later: ReceivedFromNetwork's `from` [API 32_serial_network_device/_15],
-- SendBroadcast's sourcePort [API 32/_18].
local function os4(c4)
	local major = tonumber(tostring(c4.director_version or ""):match("^(%d+)"))
	return major ~= nil and major >= 4
end

local function is_broadcast(address)
	return address == "255.255.255.255" or tostring(address):match("%.255$") ~= nil
end

local function never_reports(c4, host, port)
	local nr = c4.net_never_report
	if type(nr) == "function" then return nr(host, port) and true or false end
	return nr and true or false
end

-- Run-wide state of the 2026-12-03 additions ----------------------------------
--
-- Messages (AFK1, docs/address-follow-design.md §13.4): C4:SendToDevice's
-- delivery. `delay` (fake.delay): ms from the send to the delivery, nil for
-- the older mode where a message waits in the sender's outbox until
-- fake.pump(); `lose` (fake.lose_messages): which messages never arrive;
-- `drop_empty` (fake.drop_empty_params): empty values dropped unless the
-- sender passed allowEmpty, as the SDK says Director does [API
-- 32_serial_network_device/_19-SendToDevice.md; K8/AFK1 confirm on hardware].
local msgmode = { delay = nil, lose = nil, lost_n = 0, drop_empty = false }

-- ARP by address (K3b). The controller's ARP table is one table; a host on
-- the LAN is declared with fake.arp(address, mac) (or answers through the
-- transport's optional arp(host) method, tests/helpers/fake_projector.lua);
-- the controller learns it when something connects to or sends to that
-- address [API 32_serial_network_device/_7-GetDeviceMAC.md: "establishing a
-- connection is usually sufficient to create an entry"], and an entry expires
-- fake.arp_ttl_ms later unless traffic refreshes it [assumed: the lifetime].
-- A live entry keeps its MAC when another host takes the address, until it
-- expires [assumed: what a real ARP cache does; FW3 and DS17 need it].
-- `hosts[address]` is a MAC, or false for "nobody answers there".
local arp = { hosts = {}, entries = {}, used = false }
local next_sibling_id = 1201   -- fake.add_device's ids (the contract's placeholders: devices 1201 and up)

-- Every switch above a fresh run: harness runs start clean (begin_run).
local function run_reset()
	msgmode.delay, msgmode.lose, msgmode.lost_n, msgmode.drop_empty = nil, nil, 0, false
	arp.hosts, arp.entries, arp.used = {}, {}, false
	fake.arp_ttl_ms = 60000
	fake.udp_reuse = nil
	next_sibling_id = 1201
	tcp_log = {}
end

-- A switch value of the form fake.late(ms) or fake.lags(ms): a table with that field.
function fake.late(ms)
	assert(type(ms) == "number" and ms >= 0, "fake.late(ms): milliseconds, 0 or more")
	return { late = ms }
end

function fake.lags(ms)
	assert(type(ms) == "number" and ms >= 0, "fake.lags(ms): milliseconds, 0 or more")
	return { lags = ms }
end

-- The string-valued switches of a runtime (c4.<name> = ...; fake.udp_reuse) and the spellings each takes. A
-- value outside its list raises at the assignment (the runtime's metatable) and where the run-wide
-- fake.udp_reuse is used, naming the valid ones, so a typo never falls into a default branch. nil is the
-- default; hyphens read as underscores ("memory-only"); a table is fake.late(ms) or fake.lags(ms) where the
-- switch takes one; udp_reuse also takes true and false.
local SWITCH_CALLBACK = { valid = { "never", "none", "once", "false_then_true" }, table = "late",
	shape = "fake.late(ms)" }
local SWITCHES = {
	binding_write = { valid = { "sticks", "memory_only", "ignored" }, table = "late", shape = "fake.late(ms)" },
	binding_write_callback = SWITCH_CALLBACK,
	binding_edit_callback = SWITCH_CALLBACK,
	binding_write_unaddressed = { valid = { "takes", "ignored" } },
	binding_clear_empty = { valid = { "empty_string", "nil", "ignored", "cycle_ignored", "cycle_inherits" } },
	arp_mode = { valid = { "tracks", "stale", "device_keyed", "nil" }, table = "lags", shape = "fake.lags(ms)" },
	enumeration = { valid = { "ok", "nil", "empty", "fail" } },
	udp_reuse = { valid = { "all", "first", "last" }, boolean = true },
	bindings_by = { valid = { "either", "proxy", "protocol", "nil", "fail" } },
	bindings_shape = { valid = { "flat", "list", "keyed" } },
	network_bindings = { valid = { "listed", "addr", "nil", "fail" } },
}

-- The value of switch `name` in its one spelling, or an error that points at `level` counted from the
-- function that called this one (1, the default, is that function itself).
local function check_switch(name, value, level)
	local spec = SWITCHES[name]
	if value == nil or not spec then return value end
	if spec.boolean and type(value) == "boolean" then return value end
	if spec.table and type(value) == "table" and type(value[spec.table]) == "number" then return value end
	if type(value) == "string" then
		local spelled = value:gsub("-", "_")
		for _, ok in ipairs(spec.valid) do
			if spelled == ok then return ok end
		end
	end
	local names = {}
	for i, ok in ipairs(spec.valid) do names[i] = ("%q"):format(ok) end
	if spec.shape then names[#names + 1] = spec.shape end
	if spec.boolean then names[#names + 1] = "true" end
	local shown = type(value) == "string" and ("%q"):format(value) or tostring(value)
	error(("fake_c4: %s = %s is not a value of that switch; valid: %s"):format(name, shown,
		table.concat(names, ", ")), (level or 1) + 1)
end

local function addressed(address)
	return address ~= nil and address ~= ""
end

-- Who answers ARP at `address`: a declared host, else the transport's own answer.
local function arp_host_mac(address)
	local h = arp.hosts[address]
	if h ~= nil then return h or nil end
	local t = net.transport
	if t and type(t.arp) == "function" then return t:arp(address) end
	return nil
end

-- Something connected to or sent to `address`: the controller learns the host's MAC.
local function arp_touch(c4, address)
	if type(address) ~= "string" or address == "" then return end
	if not arp.used and not (net.transport and type(net.transport.arp) == "function") then return end
	local mac = arp_host_mac(address)
	if not mac then return end
	local e = arp.entries[address]
	if e and e.expires > c4.now_ms then
		e.expires = c4.now_ms + (e.ttl or fake.arp_ttl_ms)   -- traffic refreshes a live entry, the MAC kept
	else
		arp.entries[address] = { mac = mac, expires = c4.now_ms + fake.arp_ttl_ms }
	end
end

-- The controller's entry for `address` as the runtime `c4` sees it now, or nil.
local function arp_entry(c4, address, forever)
	local e = arp.entries[address]
	if e and (forever or e.expires > c4.now_ms) then return e.mac end
	return nil
end

-- A clock for helpers called from a spec: the current runtime's, else the first loaded one's.
local function any_now()
	local c = rawget(_G, "C4")
	if type(c) == "table" and type(c.now_ms) == "number" then return c.now_ms end
	local e = envs[1]
	return e and e.C4.now_ms or 0
end

-- A host answers ARP at `address` with `mac` (nil: nobody does, and the controller's entry goes). The
-- controller learns it by traffic; opts.cached = true makes the entry exist now, opts.ttl_ms its lifetime
-- (default fake.arp_ttl_ms). The first call of a run switches c4.arp_mode's default from device_keyed to
-- tracks.
function fake.arp(address, mac, opts)
	assert(type(address) == "string" and address ~= "", "fake.arp(address, mac [, opts])")
	opts = opts or {}
	arp.used = true
	if mac == nil then
		arp.hosts[address], arp.entries[address] = false, nil
		return
	end
	arp.hosts[address] = mac
	if opts.cached then
		arp.entries[address] = { mac = mac, ttl = opts.ttl_ms,
			expires = any_now() + (opts.ttl_ms or fake.arp_ttl_ms) }
	end
end

-- The controller's ARP table emptied (a reboot, CT3), or one entry of it.
function fake.arp_flush(address)
	if address == nil then
		arp.entries = {}
	else
		arp.entries[address] = nil
	end
end

-- { [address] = mac } of the entries the controller holds now (judged at c4's clock, default the current C4).
function fake.arp_table(c4)
	local now = c4 and c4.now_ms or any_now()
	local out = {}
	for address, e in pairs(arp.entries) do
		if e.expires > now then out[address] = e.mac end
	end
	return out
end

-- One OnNetworkBindingChanged, with the address the driver reads inside it written to c4.binding_events.
local function fire_binding(c4, env, binding, bound)
	local b = c4.network[binding]
	c4.binding_events[#c4.binding_events + 1] = { at = c4.now_ms, binding = binding, bound = bound,
		read = b and b.address or nil }
	call_entry(env, "OnNetworkBindingChanged", binding, bound)
end

-- Raise the callbacks of a binding change that has just happened (the new address is b.address), as
-- `mode` says: nil, "never" or "none": none; "once"; "false_then_true" (false at once with the address
-- empty meanwhile unless c4.binding_transient_empty is false, then true binding_callback_gap_ms later,
-- default 100); fake.late(ms): one, that long after. A callback comes by the next c4.advance, never
-- inside the call that caused it, unless `sync` (a dealer's edit, as v1's specs expect); fake.delay(ms)
-- makes every one late. [assumed: K3a, K3b measure whether a write or an edit raises one, once, twice or
-- late; API 32_serial_network_device/_28-OnNetworkBindingChanged.md says only "addressed or unaddressed".]
local function raise_binding(c4, env, binding, mode, sync)
	if mode == nil or mode == "never" or mode == "none" then return end
	local b = c4.network[binding]
	local value = b.address
	local at = c4.now_ms + (msgmode.delay or 0)
	if type(mode) == "table" then
		at, sync = c4.now_ms + (mode.late or 0), false
	elseif msgmode.delay then
		sync = false
	end
	local function deliver(fn)
		if sync then fn() else net_later(env, at, fn) end
	end
	if mode == "false_then_true" and addressed(value) then
		b.edit_token = (b.edit_token or 0) + 1
		local token = b.edit_token
		if c4.binding_transient_empty ~= false then b.address, b.transient = nil, value end
		deliver(function() fire_binding(c4, env, binding, false) end)
		net_later(env, at + (c4.binding_callback_gap_ms or 100), function()
			-- The true callback puts the address back only while nothing wrote one meanwhile: a write or an
			-- edit in the gap (set_address, fake.identify_network) moves edit_token, and its address stands.
			local untouched = b.edit_token == token
			if untouched then b.address, b.transient = value, nil end
			fire_binding(c4, env, binding, untouched or addressed(b.address))
		end)
		return
	end
	deliver(function()
		local now = c4.network[binding]
		fire_binding(c4, env, binding, addressed(now and now.address))
	end)
end

-- A binding's address changes to `new` (memory_only: the project file keeps what it held). Returns the old one.
local function set_address(c4, binding, b, new, memory_only)
	local old = b.address
	if memory_only then
		if b.stored == nil then
			-- What the project file holds: the address now, else the one a false_then_true callback has
			-- emptied for the moment, else none (false; a plain `old == nil and false or old` would be nil).
			local held = old
			if held == nil then held = b.transient end
			if held == nil then held = false end
			b.stored = held
		end
	else
		b.stored = nil
	end
	b.address, b.transient = new, nil
	b.edit_token = (b.edit_token or 0) + 1   -- a write: a pending false_then_true callback keeps this address
	if old ~= new then c4.arp_changes[binding] = { prev = old, at = c4.now_ms } end
	if addressed(new) and not b.anchor then b.anchor = new end
	return old
end

-- Composer's stale copy of the project puts the address the driver replaced back, `c4.composer_revert` ms
-- after the write, as a dealer's edit would arrive; c4.composer_revert_times bounds how many writes it
-- does this for (default every one); c4.composer_reverts counts them. [assumed: K3e measures it.]
local function schedule_revert(c4, env, binding, b, old, value)
	local ms = c4.composer_revert
	if type(ms) ~= "number" or old == value then return end
	local times = c4.composer_revert_times
	c4.composer_reverts = c4.composer_reverts or 0
	if times and c4.composer_reverts >= times then return end
	c4.composer_reverts = c4.composer_reverts + 1
	net_later(env, c4.now_ms + ms, function()
		if b.address ~= value then return end   -- changed meanwhile: a stale copy has nothing to restore
		set_address(c4, binding, b, old, false)
		raise_binding(c4, env, binding, c4.binding_edit_callback or "once", true)
	end)
end

-- Every holder of a UDP port, the first first: the controller-wide table of K9.
local function udp_holders(port)
	local out = {}
	if net.udp[port] then out[1] = net.udp[port] end
	for _, h in ipairs(net.udp_extra[port] or {}) do out[#out + 1] = h end
	return out
end

-- The suffix-free file name, so that "x.c4z" and "x.c4i" name the same driver [API 22_miscellaneous/
-- _9-GetDevices.md: the filter takes .c4i or .c4z names; the controller's own spelling in the answer is
-- the device's file].
local function c4_base(name)
	return (tostring(name):gsub("%.c4[iz]$", ""))
end

-- The C4LuaTCPClient object of C4:CreateTCPClient() [API 14_lua_tcp_client/,
-- each method's file beside it]. State: idle -> connecting -> connected ->
-- done (Director ended it) or closed (the driver's Close). Every method call
-- is recorded in c4.calls as "TCPClient:<Method>". Callbacks run with the
-- driver's globals in place, asynchronously (by c4.advance), and once the
-- client is done or closed none fires again, but the OnError of a connect
-- Close cancelled [API 14/_2-Close.md; verified: hardware, the Hue project's
-- bridge/sweep.lua on OS 3.4.2]. That OnError fires at once here; on the
-- house's OS 3.4.3 it did not reach the driver within 120 s, or never did
-- ([inferred] from build 57's G2 warns, #55, docs/projector-driver-design.md
-- §12 H1): c4.tcp_cancel_error_ms delays or drops it, and
-- c4.tcp_ignore_cancel lets the cancelled connect complete (below). Error
-- codes: c4.tcp_errors.
local new_tcp_client

local function tcp_fire(client, name, ...)
	if name == "read" then client.reads = client.reads + 1 end   -- tracking
	local fn = client.callbacks[name]
	if type(fn) ~= "function" then return end
	-- tracking: a Close made inside one of this client's own callbacks says which (close_from)
	local outer = client.in_callback
	client.in_callback = name
	local ok, err = pcall(as, client.env, fn, client, ...)
	client.in_callback = outer
	if not ok then error(err, 0) end
end

-- A pending read request, satisfied from the receive buffer: OnRead
-- [API 14/_9-OnRead.md] gets the data, and the request is spent (the
-- driver asks again inside OnRead to read on).
local function tcp_try_read(client)
	local req = client.read
	if not req or client.state ~= "connected" or client.buffer == "" then return end
	local buf, data = client.buffer, nil
	if req.kind == "until" and type(req.arg) == "string" then
		-- [API 14/_13-ReadUntil.md] up to and including the string
		local _, last = buf:find(req.arg, 1, true)
		if not last then return end
		data, client.buffer = buf:sub(1, last), buf:sub(last + 1)
	elseif req.kind == "until" then
		-- [API 14/_13-ReadUntil.md] the function answers fulfilled, the bytes
		-- to remove from the front, and optionally the data for OnRead; with
		-- true and no count the whole buffer goes
		local ok, n, replace = as(client.env, req.arg, buf)
		if not ok then
			if type(n) == "number" and n > 0 then client.buffer = buf:sub(n + 1) end
			return
		end
		n = type(n) == "number" and n or #buf
		data, client.buffer = buf:sub(1, n), buf:sub(n + 1)
		if replace ~= nil then data = replace end
	elseif req.kind == "upto" then
		-- [API 14/_16-ReadUpTo.md] what is there, at most max bytes
		data, client.buffer = buf:sub(1, req.arg), buf:sub(req.arg + 1)
	elseif req.kind == "atleast" then
		-- [API 14/_12-ReadAtLeast.md] all of it, once there are min bytes
		if #buf < req.arg then return end
		data, client.buffer = buf, ""
	end
	client.read = nil
	tcp_fire(client, "read", data)
end

-- Director's view of one transport event for a client.
local function tcp_event(client, ev)
	local errors = client.c4.tcp_errors
	if ev.kind == "connected" then
		if client.state ~= "connecting" then return end
		client.state, client.connected_at = "connected", client.c4.now_ms
		tcp_fire(client, "connect")   -- [API 14/_6-OnConnect.md]
		tcp_try_read(client)
	elseif ev.kind == "data" then
		if client.state ~= "connected" then return end
		client.buffer = client.buffer .. (ev.data or "")
		tcp_try_read(client)
	elseif ev.kind == "refused" or ev.kind == "timeout" or ev.kind == "closed" or ev.kind == "reset" then
		net.conns[client.id] = nil
		local was = client.state
		if was ~= "connecting" and was ~= "connected" then return end
		client.state, client.ended_at, client.end_kind = "done", client.c4.now_ms, ev.kind
		if was == "connecting" then
			-- [API 14/_8-OnError.md] fn(client, code, msg)
			local e = (ev.kind == "timeout" and errors.timeout) or errors.refused
			tcp_fire(client, "error", e[1], e[2])
		elseif ev.kind == "closed" then
			tcp_fire(client, "disconnect", 0, "")   -- [API 14/_7-OnDisconnect.md] 0: graceful
		else
			tcp_fire(client, "disconnect", errors.reset[1], errors.reset[2])
		end
	end
end

-- Two switches of a runtime (c4), both off unless a spec sets them, for the faults #55 suspects (G1, G2):
--   c4.tcp_queue_writes = true: Director's write queue. A Write while connected is queued and goes out when the
--     driver's turn ends (one of Director's deliveries at the same millisecond), so a Close made in that same turn
--     meets it still queued: Close(true) sends what is queued before it closes, Close(false) drops it [API 14/
--     _2-Close.md: flush]. Off, every Write goes at once (the model every other spec runs on).
--   c4.tcp_close_keeps = fn(client, flush) -> bool: called at the Close of an established connection, after the
--     queue was settled; true means the controller keeps that socket open ([assumed]: a spec's fault, K14 has not
--     run): the peer sees no FIN, Lua hears nothing more of the client, and nothing more is written on it (after Close
--     no data can be written, API 14/_2-Close.md), a second Close included. Only the peer's close or the runtime's
--     teardown ends it.
-- Two more, for the cancel of a pending connect (#55, docs/projector-driver-design.md §12 H1; [assumed] until K14):
--   c4.tcp_cancel_error_ms = n | "never": the OnError of a connect cancelled by Close arrives n ms after the connect
--     started (at once when that time has passed), or never. The house's build 57 log fits both: a warn every 120 s,
--     each "from 120 s ago", on OS 3.4.3. Unset, it arrives at once (the OS 3.4.2 observation above).
--   c4.tcp_ignore_cancel = true: a Close of a connecting client is ignored (the controller did not stop the kernel's
--     connect): the client stays connecting, keeps its callbacks, and the connect completes later with OnConnect when
--     the peer accepts it (or fails with OnError). The Close is still recorded (closed_at, close_state "connecting").
new_tcp_client = function(c4, env, record)
	local client = { c4 = c4, env = env, state = "idle", callbacks = {}, options = {}, buffer = "",
		created_at = c4.now_ms, closes = 0, writes = 0, reads = 0, sent = 0, dropped = 0 }   -- the last six: tracking
	tcp_log[#tcp_log + 1] = client

	-- The queued writes go out (tcp_queue_writes), in order, unless the client is no longer connected.
	local function send_queued(self)
		local queue = self.queue or {}
		if self.queue_ev then self.queue_ev.dead = true end
		self.queue, self.queue_ev = nil, nil
		for _, data in ipairs(queue) do
			if self.state == "connected" and self.id and not self.kept then
				self.sent = self.sent + 1   -- tracking
				net_send("tcp_send", self.id, data)
			else
				self.dropped = self.dropped + 1   -- tracking
			end
		end
	end

	local function setter(method, name)
		return function(self, fn)
			record("TCPClient:" .. method, fn)
			self.callbacks[name] = fn
			return self
		end
	end
	client.OnConnect = setter("OnConnect", "connect")           -- [API 14/_6-OnConnect.md]
	client.OnDisconnect = setter("OnDisconnect", "disconnect")  -- [API 14/_7-OnDisconnect.md]
	client.OnError = setter("OnError", "error")                 -- [API 14/_8-OnError.md]
	client.OnRead = setter("OnRead", "read")                    -- [API 14/_9-OnRead.md]

	-- [API 14/_3-Connect.md] a reference to itself, or nil while a connection
	-- request is in progress or on an error. Only a numeric service is resolved
	-- here, and neither "!local" nor "!loopback" [not faked].
	function client:Connect(host, service)
		record("TCPClient:Connect", host, service)
		local port = tonumber(service)
		if self.state == "connecting" or self.state == "connected" or type(host) ~= "string" or not port
			or host:sub(1, 1) == "!" then
			return nil
		end
		self.state, self.host, self.port, self.buffer = "connecting", host, port, ""
		self.connect_at = c4.now_ms   -- tracking
		arp_touch(c4, host)
		-- c4.tcp_syn_timeout_ms (#110): the kernel gives up on a SYN nothing answers after n ms (Linux: 127 s, six
		-- retries) and Director reports the failure; unset, such a connect waits until something ends it.
		local syn = c4.tcp_syn_timeout_ms
		if type(syn) == "number" then
			local at = self.connect_at
			net_later(env, at + syn, function()
				if self.state == "connecting" and self.connect_at == at then tcp_event(self, { kind = "timeout" }) end
			end)
		end
		if never_reports(c4, host, port) then return self end
		net.next_id = net.next_id + 1
		self.id = "t" .. net.next_id
		self.local_port = next_port()
		net.conns[self.id] = { kind = "client", client = self, env = env, c4 = c4 }
		net_send("tcp_connect", { id = self.id, host = host, port = port })
		return self
	end

	-- One call, one write. Write has no page of its own; it appears in the
	-- example of API 14/_1-Overview.md. It returns the client [assumed]; a
	-- write while not connected is dropped [assumed], and after Close no data
	-- can be written [API 14/_2-Close.md]. With c4.tcp_queue_writes it waits
	-- for the end of the turn (above).
	function client:Write(data)
		record("TCPClient:Write", data)
		self.writes = self.writes + 1   -- tracking
		if self.state ~= "connected" or not self.id or self.kept then
			self.dropped = self.dropped + 1   -- tracking
			return self
		end
		if c4.tcp_queue_writes then
			self.queue = self.queue or {}
			self.queue[#self.queue + 1] = tostring(data)
			if not self.queue_ev then self.queue_ev = net_later(env, c4.now_ms, function() send_queued(self) end) end
			return self
		end
		self.sent = self.sent + 1   -- tracking
		net_send("tcp_send", self.id, tostring(data))
		return self
	end

	local function read_request(self, method, kind, arg)
		record("TCPClient:" .. method, arg)
		self.read = { kind = kind, arg = arg }
		if self.state == "connected" and self.buffer ~= "" then
			net_later(env, c4.now_ms, function() tcp_try_read(self) end)
		end
		return self
	end

	-- [API 14/_13-ReadUntil.md] a string, or a function(data) -> fulfilled, count[, data]
	function client:ReadUntil(arg)
		assert(type(arg) == "string" or type(arg) == "function", "TCPClient:ReadUntil takes a string or a function")
		return read_request(self, "ReadUntil", "until", arg)
	end

	function client:ReadUpTo(max)   -- [API 14/_16-ReadUpTo.md]
		if type(max) ~= "number" or max <= 0 then return nil end
		return read_request(self, "ReadUpTo", "upto", max)
	end

	function client:ReadAtLeast(min)   -- [API 14/_12-ReadAtLeast.md]
		if type(min) ~= "number" or min <= 0 then return nil end
		return read_request(self, "ReadAtLeast", "atleast", min)
	end

	-- [API 14/_11-Option.md] "keepalive", "nodelay", "linger" (with a number of
	-- seconds); the client, or nil on an error. Recorded in client.options; the
	-- fake network does not change with them.
	function client:Option(name, value, seconds)
		record("TCPClient:Option", name, value, seconds)
		if name ~= "keepalive" and name ~= "nodelay" and name ~= "linger" then return nil end
		if name == "linger" and value and type(seconds) ~= "number" then return nil end
		self.options[name] = { value = value, seconds = seconds }
		return self
	end

	-- [API 14/_2-Close.md] closes an established connection, or cancels a
	-- pending connect, which then gets its OnError (c4.tcp_errors.canceled).
	-- Nothing else of this client fires afterwards. flush: what is still
	-- queued goes first, else it is dropped (c4.tcp_queue_writes); a socket
	-- c4.tcp_close_keeps keeps stays open (both above).
	function client:Close(flush)
		record("TCPClient:Close", flush)
		local was = self.state
		self.closes = self.closes + 1   -- tracking: the first Close's time, the state it met, and where it came from
		self.last_close_at = c4.now_ms  -- tracking: the last Close's time (#110: a Close after Director ended it)
		if self.closed_at == nil then
			self.closed_at, self.close_state = c4.now_ms, was
			self.close_from = self.in_callback or "outside its callbacks"
			self.close_flush = flush == true
		end
		if self.kept or (was ~= "connecting" and was ~= "connected") then return end
		if was == "connecting" and c4.tcp_ignore_cancel then
			self.cancel_ignored = true   -- tracking
			return
		end
		if self.queue then
			if flush then
				send_queued(self)
			else
				self.dropped = self.dropped + #self.queue   -- tracking
				if self.queue_ev then self.queue_ev.dead = true end
				self.queue, self.queue_ev = nil, nil
			end
		end
		local keeps = c4.tcp_close_keeps
		if was == "connected" and type(keeps) == "function" and keeps(self, flush) then
			self.kept, self.callbacks, self.read = true, {}, nil
			return
		end
		self.state = "closed"
		self.read = nil
		if self.id then
			net.conns[self.id] = nil
			net_send("tcp_close", self.id)
		end
		local late = c4.tcp_cancel_error_ms
		if was == "connecting" and late ~= "never" then
			local at = c4.now_ms
			if type(late) == "number" then at = math.max(at, (self.connect_at or self.created_at or at) + late) end
			net_later(env, at, function()
				local e = c4.tcp_errors.canceled
				local fn = self.callbacks.error
				if type(fn) == "function" then as(env, fn, self, e[1], e[2]) end
			end)
		end
	end

	-- [API 14/_5-GetRemoteAddress.md, _4-GetLocalAddress.md] { ip, port } (the
	-- field names of the example in API 14/_1-Overview.md); nil before a
	-- connection [assumed].
	function client:GetRemoteAddress()
		if self.state == "idle" or self.state == "connecting" then return nil end
		return { ip = self.host, port = self.port }
	end

	function client:GetLocalAddress()
		if self.state == "idle" or self.state == "connecting" then return nil end
		return { ip = c4.controller_address, port = self.local_port }
	end

	return client
end

-- The tracked clients (tcp_log above), oldest first, as copies:
--   { id, host, port, state, device_id, created_at, connect_at, connected_at, closed_at, close_state, close_from,
--     close_flush, closes, writes, sent, dropped, reads, kept, ended_at, end_kind, torn_down_at, open, leaked }
-- id is the transport's connection id ("t1"; nil before Connect). state is this file's: idle, connecting,
-- connected, closed (the driver's Close) or done (Director ended it). closed_at, close_state, close_from and
-- close_flush describe the first Close: the time, the state it met, "connect", "read", "error" or "disconnect" when it
-- came from inside that callback of the same client, else "outside its callbacks" (a timer, an entry point), and its
-- flush argument. writes counts the Write calls, sent those that reached the network, dropped those that never will
-- (not connected, after the Close, or still queued at a Close(false)). kept: c4.tcp_close_keeps kept the socket at the
-- Close (state stays connected until the peer ends it). ended_at and end_kind: Director's end (refused, timeout,
-- closed, reset). torn_down_at: fake.restart ended its runtime with the client still open. open: connecting or
-- connected, and not torn down (Director still holds a socket for it). leaked (#110): the driver lost it with its
-- descriptor still held, as the house's OS 3.4.3 did: Director ended it (ended_at) and no Close came at or after that
-- end; or it was closed while connecting, the cancel was ignored (c4.tcp_ignore_cancel), and it connected after all
-- and is still open. Neither counts once fake.restart has torn its runtime down.
-- filter (optional): { port = n, open = true | false }.
function fake.tcp_clients(filter)
	filter = filter or {}
	local out = {}
	for _, c in ipairs(tcp_log) do
		local open = (c.state == "connecting" or c.state == "connected") and c.torn_down_at == nil
		local leaked = c.torn_down_at == nil and ((c.state == "done"
			and (c.last_close_at or -1) < c.ended_at) or (c.state == "connected" and c.cancel_ignored == true))
		if (filter.port == nil or tonumber(filter.port) == c.port) and (filter.open == nil or filter.open == open) then
			out[#out + 1] = { id = c.id, host = c.host, port = c.port, state = c.state, device_id = c.c4.device_id,
				created_at = c.created_at, connect_at = c.connect_at, connected_at = c.connected_at,
				closed_at = c.closed_at, close_state = c.close_state, close_from = c.close_from,
				close_flush = c.close_flush, closes = c.closes, writes = c.writes, sent = c.sent, dropped = c.dropped,
				reads = c.reads, kept = c.kept == true, ended_at = c.ended_at, end_kind = c.end_kind,
				torn_down_at = c.torn_down_at, open = open, leaked = leaked, last_close_at = c.last_close_at,
				cancel_ignored = c.cancel_ignored == true }
		end
	end
	return out
end

-- Director's view of one transport event for a connection of a network binding
-- (C4:NetConnect): OnConnectionStatusChanged [API 32/_27] and
-- ReceivedFromNetwork [API 32/_15].
local function binding_event(conn, ev)
	local c4, env = conn.c4, conn.env
	local b = c4.network[conn.binding]
	local p = b and b.ports[conn.port]
	if not p or p.id ~= ev.id then return end
	if ev.kind == "connected" then
		if p.state ~= "connecting" then return end
		p.state = "online"
		if conn.timeout then conn.timeout.dead = true end
		call_entry(env, "OnConnectionStatusChanged", conn.binding, conn.port, "ONLINE")
	elseif ev.kind == "data" then
		if p.state ~= "online" then return end
		if os4(c4) then
			call_entry(env, "ReceivedFromNetwork", conn.binding, conn.port, ev.data, conn.address)
		else
			call_entry(env, "ReceivedFromNetwork", conn.binding, conn.port, ev.data)
		end
	elseif ev.kind == "refused" or ev.kind == "timeout" or ev.kind == "closed" or ev.kind == "reset" then
		p.state, p.id = "closed", nil
		net.conns[ev.id] = nil
		if conn.timeout then conn.timeout.dead = true end
		-- [assumed: Director reports a connection that failed or ended as OFFLINE]
		call_entry(env, "OnConnectionStatusChanged", conn.binding, conn.port, "OFFLINE")
	end
end

-- A datagram for one of the controller's UDP ports: a UDP server's
-- OnServerDataIn(handle, data, address, port[, identifier]) [API
-- 33_server_sockets/_5-OnServerDataIn.md; the identifier from OS 3.3.1, _2],
-- or a UDP connection's ReceivedFromNetwork [API 32/_15]. A port nobody holds
-- drops it.
local function datagram_to(u, ev)
	if u.kind == "device" then return end   -- a project device no runtime runs (fake.hold_udp): nothing to call
	if u.kind == "server" then
		local s = u.server
		if s.identifier ~= nil then
			call_entry(u.env, "OnServerDataIn", s.handle, ev.data, ev.from_host, ev.from_port, s.identifier)
		else
			call_entry(u.env, "OnServerDataIn", s.handle, ev.data, ev.from_host, ev.from_port)
		end
		return
	end
	local conn = u.conn
	local b = conn.c4.network[conn.binding]
	local p = b and b.ports[conn.port]
	if not p or p.id ~= conn.id or p.state ~= "online" then return end
	if os4(conn.c4) then
		call_entry(conn.env, "ReceivedFromNetwork", conn.binding, conn.port, ev.data, ev.from_host)
	else
		call_entry(conn.env, "ReceivedFromNetwork", conn.binding, conn.port, ev.data)
	end
end

-- A port two binds share (fake.udp_reuse) gives a datagram to every holder (true or "all"), the first
-- ("first") or the last ("last") [assumed: K9a measures which one a unicast datagram reaches].
local function datagram_event(ev)
	local holders = udp_holders(ev.port)
	if #holders > 1 then
		local reuse = check_switch("udp_reuse", fake.udp_reuse)
		if reuse == "first" then
			holders = { holders[1] }
		elseif reuse == "last" then
			holders = { holders[#holders] }
		end
	end
	for _, u in ipairs(holders) do datagram_to(u, ev) end
end

-- Deliver one transport event as Director would (c4.advance does it in time
-- order; a harness that takes the events itself calls this).
function fake.net_deliver(ev)
	if ev.kind == "datagram" then return datagram_event(ev) end
	local conn = net.conns[ev.id]
	if not conn then return end
	if conn.kind == "client" then return tcp_event(conn.client, ev) end
	return binding_event(conn, ev)
end

-- The earliest of Director's own deliveries still to come, or nil.
local function net_next_pending()
	while net.pending[1] and net.pending[1].dead do table.remove(net.pending, 1) end
	return net.pending[1]
end

-- A binding's record in c4.network, and one of its ports', created on first use.
local function net_binding(c4, binding)
	local b = c4.network[binding]
	if not b then
		b = { ports = {} }
		c4.network[binding] = b
	end
	return b
end

local function net_port(c4, binding, port)
	local b = net_binding(c4, binding)
	local p = b.ports[port]
	if not p then
		p = {}
		b.ports[port] = p
	end
	return b, p
end

-- TCP unless NetPortOptions, then NetConnect, then CreateNetworkConnection
-- named UDP or MULTICAST [API 32/_23: with NetPortOptions the other
-- parameters of NetConnect are ignored; the order after it is assumed].
local function net_kind(b, p, ip_type)
	local t = tostring((p.options and p.ip_type) or ip_type or b.type or "TCP"):upper()
	if t == "UDP" or t == "MULTICAST" then return "UDP" end
	return "TCP"
end

-- "00:0a:95:9d:68:16" or "000a959d6816" [API 32/_22-SendWOL.md] -> 6 bytes, or nil.
local function wol_mac(mac)
	local hex = tostring(mac or ""):lower()
	if hex:match("^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$") then hex = hex:gsub(":", "") end
	if not hex:match("^" .. string.rep("%x", 12) .. "$") then return nil end
	return (hex:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end))
end

-- C4:Hash's encodings [API 6_encryption/_9-Hash.md]: NONE, HEX, BASE64.
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local function b64_encode(data)
	return ((data:gsub(".", function(c)
		local byte, bits = c:byte(), ""
		for i = 8, 1, -1 do bits = bits .. ((byte % 2 ^ i - byte % 2 ^ (i - 1) > 0) and "1" or "0") end
		return bits
	end) .. "0000"):gsub("%d%d%d?%d?%d?%d?", function(bits)
		if #bits < 6 then return "" end
		local n = 0
		for i = 1, 6 do n = n * 2 + (bits:sub(i, i) == "1" and 1 or 0) end
		return B64:sub(n + 1, n + 1)
	end) .. ({ "", "==", "=" })[#data % 3 + 1])
end

local function b64_decode(text)
	text = text:gsub("[^%w%+/=]", "")
	return (text:gsub("=", ""):gsub(".", function(c)
		local n, bits = B64:find(c, 1, true) - 1, ""
		for i = 6, 1, -1 do bits = bits .. ((n % 2 ^ i - n % 2 ^ (i - 1) > 0) and "1" or "0") end
		return bits
	end):gsub("%d%d%d?%d?%d?%d?%d?%d?", function(bits)
		if #bits ~= 8 then return "" end
		local n = 0
		for i = 1, 8 do n = n * 2 + (bits:sub(i, i) == "1" and 1 or 0) end
		return string.char(n)
	end))
end

local function hash_decode(data, encoding)
	encoding = tostring(encoding or "NONE"):upper()
	if encoding == "NONE" then return data end
	if encoding == "HEX" then
		if #data % 2 == 1 or data:find("%X") then return nil end
		return (data:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end))
	end
	if encoding == "BASE64" then return b64_decode(data) end
	return nil
end

local function hash_encode(raw, encoding)
	encoding = tostring(encoding):upper()
	if encoding == "NONE" then return raw end
	if encoding == "HEX" then
		return (raw:gsub(".", function(c) return string.format("%02x", c:byte()) end))
	end
	if encoding == "BASE64" then return b64_encode(raw) end
	return nil
end

local function new_c4(env)
	local c4 = {
		calls = {},
		config_info = { version = "1" },
		transfers = {},
		timers = {},
		persist = {},
		property_lists = {},
		property_attribs = {},  -- name → 1 hidden, 0 shown (SetPropertyAttribs)
	}

	local function record(name, ...)
		table.insert(c4.calls, { name = name, args = { ... } })
	end

	function c4:UpdateProperty(name, value)
		record("UpdateProperty", name, value)
		env.Properties[name] = value
	end

	-- C4:UpdatePropertyList(name, "a,b,c", value): the drop-down of a
	-- DYNAMIC_LIST property (kept in c4.property_lists) and what its row shows.
	-- C4:SetPropertyAttribs(name, 1) hides a property row, 0 shows it.
	function c4:SetPropertyAttribs(name, attribs)
		record("SetPropertyAttribs", name, attribs)
		c4.property_attribs[name] = attribs
	end

	function c4:UpdatePropertyList(name, list, value)
		record("UpdatePropertyList", name, list, value)
		c4.property_lists[name] = list
		env.Properties[name] = value
	end

	-- [API 22_miscellaneous/_13-GetDriverConfigInfo.md]: the inner XML of a root-level tag of the driver's own
	-- xml. c4.config_info answers first (version = "1" by default, which tools/build.sh would stamp); any other tag
	-- comes from src/<driver>/driver.xml (or fake.define_driver's xml) as written, comments included
	-- [assumed: what Director keeps of comments and spacing], so GetDriverConfigInfo("proxies") is
	-- '<proxy proxybindingid="5001" ...>projector</proxy>' for this project's driver. A spec models a device whose
	-- package changed under it by setting c4.config_info.proxies; false there answers nil.
	function c4:GetDriverConfigInfo(tag)
		record("GetDriverConfigInfo", tag)
		local set = c4.config_info[tag]
		if set ~= nil then
			if set == false then return nil end
			return set
		end
		local xml = driver_xml((tostring(c4.driver_file):gsub("%.c4[iz]$", "")))
		if not xml or type(tag) ~= "string" or not tag:match("^[%w_]+$") then return nil end
		return xml:match("<" .. tag .. ">(.-)</" .. tag .. ">") or xml:match("<" .. tag .. "%s[^>]*>(.-)</" .. tag .. ">")
	end

	-- The fourth argument, COMMAND or NOTIFY [SDK 25_proxy/_6-SendToProxy], is
	-- recorded with the rest: nil when the driver left it out, where Director
	-- decides by the binding number (a NOTIFY from 1000 up, else a COMMAND).
	function c4:SendToProxy(binding, command, params, kind)
		record("SendToProxy", binding, command, params, kind)
	end

	-- Every SendToProxy to one binding, in order: { command, params, kind }.
	function c4.proxy_messages(binding)
		local out = {}
		for _, args in ipairs(c4.calls_to("SendToProxy")) do
			if tonumber(args[1]) == tonumber(binding) then
				out[#out + 1] = { args[2], args[3], args[4] }
			end
		end
		return out
	end

	-- The dynamic network connection calls [SDK
	-- 32_serial_network_device/_1-CreateNetworkConnection, _25-NetPortOptions,
	-- _23-NetConnect, _24-NetDisconnect, _20-SendToNetwork]. Without a network
	-- transport (fake.set_net_transport) they are recorded only: nothing
	-- connects and nothing answers, and a spec feeds the driver's
	-- ReceivedFromNetwork with fake.network_receive. With one, they reach it:
	--   c4.network[binding] = { address, type, ports = { [port] = { ip_type,
	--     options, state = "connecting" | "online" | "closed", id, local_port } } }
	-- NetConnect on an addressed binding opens a TCP connection, or a UDP
	-- "connection" (from an ephemeral source port, or the port itself with
	-- MIRROR_UDP_PORT, API 32/_25); Director then reports ONLINE when the
	-- connection is made (a UDP one at once [assumed: Snap One's
	-- module/ssdp.lua waits for it]) and OFFLINE when it fails or ends
	-- [assumed], and nothing for a connect the network never answers, unless a
	-- spec sets c4.net_connect_timeout_ms (Director's own timeout is not
	-- documented). NetConnect on a port that is connecting or online, or on a
	-- binding without an address, does nothing [assumed]. SendToNetwork on a
	-- port that is not online is lost (Fundamentals 23_command_handling_and_
	-- dropped_connections). NetDisconnect closes it, then OFFLINE [assumed].
	-- No reconnecting by Director (AUTO_CONNECT, KEEP_CONNECTION) is modelled.
	c4.network = {}
	c4.net_connect_timeout_ms = nil
	c4.arp_changes = {}      -- binding -> { prev, at }: the last change of its address (c4.arp_mode lags)
	c4.binding_events = {}   -- every OnNetworkBindingChanged delivered: { at, binding, bound, read }
	c4.lost = {}             -- the SendToDevice messages fake.lose_messages swallowed

	function c4:CreateNetworkConnection(binding, address, kind)
		record("CreateNetworkConnection", binding, address, kind)
		local b = net_binding(c4, binding)
		local old = b.address
		b.address, b.type, b.stored = address, kind, nil
		if old ~= address then c4.arp_changes[binding] = { prev = old, at = c4.now_ms } end
		if addressed(address) and not b.anchor then b.anchor = address end
	end

	function c4:NetPortOptions(binding, port, kind, options)
		record("NetPortOptions", binding, port, kind, options)
		local _, p = net_port(c4, binding, port)
		p.ip_type, p.options = kind, {}
		for k, v in pairs(options or {}) do p.options[k] = v end
	end

	function c4:NetConnect(binding, port, kind, suppress_events)
		record("NetConnect", binding, port, kind, suppress_events)
		if c4.network[binding] then arp_touch(c4, c4.network[binding].address) end
		if not net.transport then return end
		local b, p = net_port(c4, binding, port)
		if p.state == "connecting" or p.state == "online" or not b.address then return end
		net.next_id = net.next_id + 1
		local id = "c" .. net.next_id
		local conn = { kind = "binding", id = id, env = env, c4 = c4, binding = binding, port = port, address = b.address }
		p.id, p.state = id, "connecting"
		if net_kind(b, p, kind) == "UDP" then
			conn.udp = true
			conn.local_port = (p.options and p.options.MIRROR_UDP_PORT) and port or next_port()
			p.local_port = conn.local_port
			net.conns[id] = conn
			net.udp[conn.local_port] = { kind = "connection", conn = conn, env = env, c4 = c4 }
			net_later(env, c4.now_ms, function()
				if p.id == id and p.state == "connecting" then
					p.state = "online"
					call_entry(env, "OnConnectionStatusChanged", binding, port, "ONLINE")
				end
			end)
			return
		end
		if never_reports(c4, b.address, port) then return end
		net.conns[id] = conn
		net_send("tcp_connect", { id = id, host = b.address, port = port })
		if c4.net_connect_timeout_ms then
			conn.timeout = net_later(env, c4.now_ms + c4.net_connect_timeout_ms, function()
				if p.id == id and p.state == "connecting" then
					p.state, p.id = "closed", nil
					net.conns[id] = nil
					net_send("tcp_close", id)
					call_entry(env, "OnConnectionStatusChanged", binding, port, "OFFLINE")
				end
			end)
		end
	end

	function c4:NetDisconnect(binding, port)
		record("NetDisconnect", binding, port)
		local b = c4.network[binding]
		local p = b and b.ports[port]
		if not net.transport or not p or (p.state ~= "connecting" and p.state ~= "online") then return end
		local conn = net.conns[p.id]
		p.state, p.id = "closed", nil
		if conn then
			net.conns[conn.id] = nil
			if conn.timeout then conn.timeout.dead = true end
			if conn.udp then
				local u = net.udp[conn.local_port]
				if u and u.conn == conn then net.udp[conn.local_port] = nil end
			else
				net_send("tcp_close", conn.id)
			end
		end
		net_later(env, c4.now_ms, function() call_entry(env, "OnConnectionStatusChanged", binding, port, "OFFLINE") end)
	end

	function c4:SendToNetwork(binding, port, data)
		record("SendToNetwork", binding, port, data)
		local b = c4.network[binding]
		local p = b and b.ports[port]
		if not net.transport or not p or p.state ~= "online" then return end
		local conn = net.conns[p.id]
		if not conn then return end
		if conn.udp then
			if not is_broadcast(conn.address) then arp_touch(c4, conn.address) end
			net_send("udp_send", conn.address, port, data,
				{ broadcast = is_broadcast(conn.address), source_port = conn.local_port })
		else
			net_send("tcp_send", conn.id, data)
		end
	end

	-- [API 32/_16-SetBindingAddress.md]: a static or dynamic binding's address;
	-- a connection already made keeps its own [assumed]. What the write does is
	-- the K3 question, so it is a switch (docs/address-follow-design.md §13.1):
	--   c4.binding_write = "sticks" (default: GetBindingAddress answers it at once and the
	--     project file keeps it), "memory_only" (GetBindingAddress answers it, the project file
	--     keeps the old one: fake.restart brings the old one back), "ignored" (no effect at all)
	--     or fake.late(ms) (it takes effect that long after the call);
	--   c4.binding_write_unaddressed = "takes" (default) | "ignored": a write into a binding
	--     with no address (K3d);
	--   c4.binding_clear_empty: what a write of "" (or nil) does (K3d, F2): "empty_string"
	--     (default: GetBindingAddress answers ""), "nil" (answers nil), "ignored" (no effect),
	--     "cycle_ignored" (cleared, and the next write after it does nothing) or
	--     "cycle_inherits" (cleared, and the next write after it brings back the address the
	--     binding held before the clear: the Hue project's measurement on a dynamic id);
	--   c4.binding_write_callback: whether the write raises OnNetworkBindingChanged:
	--     "never" (default), "once", "false_then_true" or fake.late(ms);
	--   c4.composer_revert = ms: Composer's stale copy puts the old address back that long after
	--     each write (K3e), as a dealer's edit (c4.binding_edit_callback).
	function c4:SetBindingAddress(binding, address)
		record("SetBindingAddress", binding, address)
		local b = net_binding(c4, binding)
		local mode = c4.binding_write or "sticks"
		if mode == "ignored" then return end
		local clear = not addressed(address)
		local clear_mode = c4.binding_clear_empty or "empty_string"
		if clear and clear_mode == "ignored" then return end
		if not clear and not addressed(b.address) and (c4.binding_write_unaddressed or "takes") == "ignored" then
			return
		end
		local function apply()
			local value = address
			if clear then
				value = clear_mode == "empty_string" and "" or nil
				if clear_mode == "cycle_ignored" or clear_mode == "cycle_inherits" then
					b.after_clear = { mode = clear_mode, prev = b.address }
				end
			elseif b.after_clear then
				local after = b.after_clear
				b.after_clear = nil
				if after.mode == "cycle_ignored" then return end
				value = after.prev
			end
			local old = set_address(c4, binding, b, value, mode == "memory_only")
			raise_binding(c4, env, binding, c4.binding_write_callback, false)
			schedule_revert(c4, env, binding, b, old, value)
		end
		if type(mode) == "table" and mode.late then
			net_later(env, c4.now_ms + mode.late, apply)
		else
			apply()
		end
	end

	-- [API 32/_2-GetBindingAddress.md]: the address, nil for a binding nobody
	-- addressed [assumed].
	function c4:GetBindingAddress(binding)
		record("GetBindingAddress", binding)
		local b = c4.network[binding]
		return b and b.address or nil
	end

	-- [API 32/_17-SetBindingStatus.md]: recorded, and kept in c4.binding_status.
	c4.binding_status = {}
	function c4:SetBindingStatus(binding, status)
		record("SetBindingStatus", binding, status)
		c4.binding_status[binding] = status
	end

	-- [API 32/_7-GetDeviceMAC.md]: the MAC the ARP table holds for the
	-- binding's device, nil when it holds none. What the answer is keyed to,
	-- and whether it follows SetBindingAddress, are K3b's questions: c4.arp_mode
	--   "tracks": the binding's current address, looked up in the controller's
	--     ARP table (fake.arp; an entry the controller learned by traffic, nil for an address
	--     with no host or no entry yet);
	--   fake.lags(ms): as "tracks", but for that long after the address changed the answer is
	--     the previous address's;
	--   "stale": the address the binding had when the dealer identified the device (or first
	--     held one) answers for ever, whatever the binding holds now;
	--   "device_keyed": c4.device_macs[binding], which fake.identify_network and
	--     fake.set_device_mac set (one static value per binding: the behaviour of v1's specs);
	--   "nil": the controller never has an entry.
	-- Unset (the default): "device_keyed" until the first fake.arp of the run, then "tracks".
	c4.device_macs = {}
	function c4:GetDeviceMAC(binding)
		record("GetDeviceMAC", binding)
		local mode = c4.arp_mode
		if mode == nil then mode = arp.used and "tracks" or "device_keyed" end
		if mode == "device_keyed" then return c4.device_macs[binding] end
		if mode == "nil" then return nil end
		local b = c4.network[binding]
		local address = b and b.address
		if mode == "stale" then
			address = b and b.anchor or address
		elseif type(mode) == "table" and mode.lags then
			local change = c4.arp_changes[binding]
			if change and c4.now_ms - change.at < mode.lags then address = change.prev end
		end
		if not addressed(address) then return nil end
		return arp_entry(c4, address, mode == "stale")
	end

	-- [API 32/_5-GetControllerNetworkAddress.md]
	c4.controller_address = "10.0.2.10"
	function c4:GetControllerNetworkAddress()
		record("GetControllerNetworkAddress")
		return c4.controller_address
	end

	-- [API 32/_22-SendWOL.md]: the magic packet (six FF bytes, then the MAC
	-- sixteen times: 102 bytes) broadcast to 255.255.255.255 on the port, 9 by
	-- default. A MAC in neither documented form sends nothing [assumed].
	function c4:SendWOL(mac, port)
		record("SendWOL", mac, port)
		local raw = wol_mac(mac)
		if not raw then return end
		net_send("udp_send", "255.255.255.255", port or 9, string.rep("\255", 6) .. string.rep(raw, 16),
			{ broadcast = true, source_port = next_port() })
	end

	-- [API 32/_18-SendBroadcast.md]: to the directed broadcast address
	-- (c4.broadcast_address, the placeholder controller's /24 [assumed]); the
	-- source port from OS 4.0.0, else an ephemeral one.
	c4.broadcast_address = "10.0.2.255"
	function c4:SendBroadcast(payload, destination_port, source_port)
		record("SendBroadcast", payload, destination_port, source_port)
		net_send("udp_send", c4.broadcast_address, destination_port, payload,
			{ broadcast = true, source_port = (source_port and os4(c4)) and source_port or next_port() })
	end

	-- [API 33_server_sockets/_2-CreateServer.md]: true, or false and a
	-- description (the text is [assumed]); one listener per port. Port 0 takes
	-- an ephemeral port. A UDP server registers in the controller-wide table
	-- (every runtime of the run, with or without a transport), so a second bind on a
	-- taken port fails with its text, as the SDK implies; fake.udp_reuse (true, "all",
	-- "first" or "last", or c4.udp_reuse for this runtime's binds) lets it succeed and says
	-- which holder a datagram reaches [assumed: K9a measures whether a second bind fails and
	-- which of two a unicast datagram reaches]. With a transport the UDP server also
	-- listens through it, and its datagrams reach OnServerDataIn [_5];
	-- OnServerStatusChanged(port, "ONLINE"[, identifier]) follows [_2]. A TCP server is
	-- recorded only [not faked: nothing connects to the driver]. c4.servers[port] = { port,
	-- delimiter, udp, identifier, handle }; the handle of a UDP server is a
	-- number of the fake's [assumed: the SDK gives none for UDP].
	c4.servers = {}
	c4.next_server_handle = 100
	function c4:CreateServer(port, delimiter, use_udp, identifier)
		record("CreateServer", port, delimiter, use_udp, identifier)
		if port == 0 then port = next_port() end
		local reuse = check_switch("udp_reuse", fake.udp_reuse) or c4.udp_reuse
		local taken = use_udp and net.udp[port] ~= nil
		if c4.servers[port] or (taken and not reuse) then
			return false, "port " .. tostring(port) .. " is in use"
		end
		local server = { port = port, delimiter = delimiter, udp = use_udp and true or false, identifier = identifier }
		if use_udp and not taken then
			local ok, err = net_send("udp_listen", port)
			if net.transport and not ok then return false, tostring(err or ("port " .. tostring(port) .. " is in use")) end
		end
		c4.next_server_handle = c4.next_server_handle + 1
		server.handle = c4.next_server_handle
		c4.servers[port] = server
		if use_udp then
			local holder = { kind = "server", server = server, env = env, c4 = c4 }
			if taken then
				net.udp_extra[port] = net.udp_extra[port] or {}
				table.insert(net.udp_extra[port], holder)
			else
				net.udp[port] = holder
			end
			net_later(env, c4.now_ms, function()
				if identifier ~= nil then
					call_entry(env, "OnServerStatusChanged", port, "ONLINE", identifier)
				else
					call_entry(env, "OnServerStatusChanged", port, "ONLINE")
				end
			end)
		end
		return true
	end

	-- [API 33_server_sockets/_3-DestroyServer.md]: one port, or every one.
	function c4:DestroyServer(port)
		record("DestroyServer", port)
		local ports = {}
		if port == nil then
			for p in pairs(c4.servers) do ports[#ports + 1] = p end
			table.sort(ports)
		else
			ports[1] = port
		end
		for _, p in ipairs(ports) do
			local server = c4.servers[p]
			c4.servers[p] = nil
			local u = net.udp[p]
			local extra = net.udp_extra[p]
			if server and u and u.server == server then
				net.udp[p] = nil
				if extra and #extra > 0 then
					net.udp[p] = table.remove(extra, 1)   -- another bind still holds the port
				else
					net_send("udp_unlisten", p)
				end
			elseif server and extra then
				for i, holder in ipairs(extra) do
					if holder.server == server then
						table.remove(extra, i)
						break
					end
				end
			end
		end
	end

	-- [API 14_lua_tcp_client/_1-Overview.md]: a new C4LuaTCPClient (above).
	-- c4.tcp_errors: what OnError and OnDisconnect report, { code, message }:
	-- refused [verified: hardware, OS 3.4.2, the Hue project's
	-- bridge/sweep.lua: "111 Connection refused"]; timeout (the socket bridge's
	-- after 120 s), reset (an RST from the peer) and canceled (a pending
	-- connect closed) are not documented and not measured: Linux's errno
	-- values, as 111 is one [assumed, until hardware check K14].
	c4.tcp_errors = {
		refused = { 111, "Connection refused" },
		timeout = { 110, "Connection timed out" },
		reset = { 104, "Connection reset by peer" },
		canceled = { 125, "Operation canceled" },
	}
	function c4:CreateTCPClient()
		record("CreateTCPClient")
		return new_tcp_client(c4, env, record)
	end

	-- [API 6_encryption/_8-GetSupportedDigests.md, _9-Hash.md]: c4.digests is
	-- the list (MD5 only; a spec empties it to take MD5 away). C4:Hash answers
	-- the digest of `data` (data_encoding NONE when not given) in
	-- options.return_encoding (NONE, HEX in lower case as the SDK's example,
	-- BASE64), or nil and a description [assumed text] for a digest not in the
	-- list or an encoding the SDK does not name. Without a return_encoding it
	-- raises: the SDK does not say what C4:Hash returns then.
	c4.digests = { MD5 = { Size = 16 } }
	function c4:GetSupportedDigests()
		record("GetSupportedDigests")
		local out = {}
		for name, params in pairs(c4.digests) do out[name] = { Size = params.Size } end
		return out
	end

	function c4:Hash(digest, data, options)
		record("Hash", digest, data, options)
		options = options or {}
		assert(options.return_encoding ~= nil,
			"C4:Hash: the fake needs options.return_encoding (the SDK does not say what it answers without)")
		if digest ~= "MD5" or not c4.digests[digest] then return nil, "unsupported digest " .. tostring(digest) end
		local raw = hash_decode(tostring(data), options.data_encoding)
		if raw == nil then return nil, "bad data encoding" end
		local hex = require("helpers.fake_projector").md5_hex(raw)
		local out = hash_encode((hex:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end)),
			options.return_encoding)
		if out == nil then return nil, "bad return encoding" end
		return out
	end

	function c4:url()
		return new_transfer(c4)
	end

	-- `due` is the time (c4.now_ms) the timer falls due, for c4.advance.
	function c4:SetTimer(delay_ms, callback, repeating)
		assert(delay_ms > 0, "timer delay must be > 0")
		local timer = { delay = delay_ms, callback = callback, repeating = repeating or false, active = true,
			due = c4.now_ms + delay_ms }
		function timer:Cancel()
			self.active = false
		end
		table.insert(c4.timers, timer)
		record("SetTimer", delay_ms, repeating or false)
		return timer
	end

	function c4:PersistSetValue(name, value, encrypted)
		record("PersistSetValue", name, value, encrypted or false)
		c4.persist[name] = value
	end

	function c4:PersistGetValue(name, encrypted)
		record("PersistGetValue", name, encrypted or false)
		return c4.persist[name]
	end

	-- Director's version table [SDK 5_director_command/_2-GetVersionInfo];
	-- a spec sets c4.director_version (or its other name, c4.os_version: the
	-- same field), or nil for a controller that answers nothing.
	c4.director_version = "3.4.2.746094"
	function c4:GetVersionInfo()
		record("GetVersionInfo")
		if c4.director_version == nil then
			return nil
		end
		return { version = c4.director_version }
	end

	function c4:PersistDeleteValue(name)
		record("PersistDeleteValue", name)
		c4.persist[name] = nil
	end

	-- File API: one name -> contents table per alias directory, with the
	-- File API's current directory selectable through FileSetDir, as on the
	-- controller. c4.files is the SANDBOX directory for convenience. Handles
	-- mirror the controller: FileOpen positions at end-of-file.
	c4.sandbox_dir = "/control4/drivers/lua/sandbox/15"
	c4.dirs = { SANDBOX = {}, C4Z = {} }
	c4.files = c4.dirs.SANDBOX
	c4.cwd = "SANDBOX"
	c4.handles = {}

	local function cwd() return c4.dirs[c4.cwd] end

	-- Millisecond clock; specs advance c4.now_ms to simulate elapsed time.
	c4.now_ms = 1000000
	function c4:GetTime() return c4.now_ms end

	c4.driver_file = "awol_ltv3500.c4z"   -- fake.load_driver sets the real one
	function c4:GetSandboxDir() return c4.sandbox_dir end
	function c4:GetC4zDir() return "/opt/control4/var/drivers/c4z" end
	function c4:GetDriverFileName() return c4.driver_file end

	-- Devices, bindings and inter-driver messages. Bindings live in a table
	-- that fake.pair() shares between two loaded drivers; SendToDevice queues
	-- into an outbox that fake.pump() delivers (Director delivers
	-- asynchronously too).
	c4.device_id = 15
	c4.room_id = 7      -- the room this driver is registered in when the project does not say
	c4.next_device_id = 2001
	c4.added = {}       -- { id, driver, room, name } per AddDevice
	c4.bindings = {}    -- { provider, provider_binding, consumer, consumer_binding, class }
	c4.sent = {}        -- every SendToDevice { id, command, params }
	c4.outbox = {}      -- not yet delivered by fake.pump()
	c4.renamed = {}     -- every RenameDevice { id, name }

	function c4:GetDeviceID() return c4.device_id end

	-- The room containing this driver [verified: API 22/_33].
	function c4:RoomGetId()
		local rec = fake.project.devices[c4.device_id]
		return rec and rec.room_id or c4.room_id
	end

	-- C4:AddDevice(driver [, room [, name]], callback) [verified: API 9/_0.1];
	-- the callback gets the new device id at once (Director calls it later;
	-- specs see no difference). The room defaults to the caller's and must
	-- exist in the project; the device and its proxy are registered there.
	function c4:AddDevice(driver, a, b, cb)
		local room, name, callback
		if type(a) == "function" then
			callback = a
		elseif type(b) == "function" then
			room, callback = a, b
		else
			room, name, callback = a, b, cb
		end
		local room_id = room or c4:RoomGetId()
		assert(fake.project.rooms[room_id],
			"C4:AddDevice: unknown room " .. tostring(room_id) .. "; fake.add_room() it first")
		local id = c4.next_device_id
		c4.next_device_id = id + 1
		table.insert(c4.added, { id = id, driver = driver, room = room, name = name })
		record("AddDevice", driver, room, name)
		remove_device_entry(id)
		add_device_entry(id, driver, name, room_id)
		callback(id, {})
	end

	-- [verified: API 9/_1]; OnBindingChanged(true) to both sides when both are loaded drivers.
	function c4:Bind(provider, provider_binding, consumer, consumer_binding, class)
		record("Bind", provider, provider_binding, consumer, consumer_binding, class)
		local b = { provider = provider, provider_binding = provider_binding,
			consumer = consumer, consumer_binding = consumer_binding, class = class }
		table.insert(c4.bindings, b)
		notify_binding(b, true)
	end

	-- [verified: API 9/_19]; the mirror of Bind: removes the consumer's binding
	-- and delivers OnBindingChanged(false) to both sides when both are loaded.
	function c4:Unbind(consumer, consumer_binding)
		record("Unbind", consumer, consumer_binding)
		local removed = {}
		for i = #c4.bindings, 1, -1 do
			local b = c4.bindings[i]
			if b.consumer == consumer and b.consumer_binding == consumer_binding then
				table.remove(c4.bindings, i)
				table.insert(removed, 1, b)
			end
		end
		for _, b in ipairs(removed) do
			notify_binding(b, false)
		end
	end

	-- Returns deviceId -> driver <name>, or nil when nothing is bound
	-- [verified: API 32/_3; hardware for the name]. A protocol driver's proxy
	-- binding answers from the project. A device id of 0 is this device [API
	-- 32/_3, its usage note and example C4:GetBoundConsumerDevices(0, 5001)].
	function c4:GetBoundConsumerDevices(device, binding)
		if device == 0 then device = c4.device_id end
		local out, any = {}, false
		for _, b in ipairs(c4.bindings) do
			if b.provider == device and b.provider_binding == binding then
				out[b.consumer] = bound_name(b.consumer)
				any = true
			end
		end
		for _, proxy in ipairs(proxies_of(fake.project.devices[device])) do
			if binding == proxy.binding then
				out[proxy.id] = bound_name(proxy.id)
				any = true
			end
		end
		return any and out or nil
	end

	-- [verified: API 32/_4]; a proxy's protocol driver answers from the
	-- project [assumed: the binding reads the same way from the proxy side].
	-- Nothing bound answers nil here; OS 3.4.2 answers the number 0 [verified:
	-- hardware, the Hue project], which a spec models by replacing this.
	function c4:GetBoundProviderDevice(device, binding)
		if device == 0 then device = c4.device_id end   -- this device [API 32/_4, usage note]
		for _, b in ipairs(c4.bindings) do
			if b.consumer == device and b.consumer_binding == binding then
				return b.provider
			end
		end
		-- Each proxy of a driver is bound on its own binding only.
		local rec = fake.project.devices[device]
		if rec and rec.protocol_id then
			for _, proxy in ipairs(proxies_of(fake.project.devices[rec.protocol_id])) do
				if proxy.id == device and binding == proxy.binding then
					return rec.protocol_id
				end
			end
		end
		return nil
	end

	-- [verified: API 22/_32]; renames just the id named (a proxy rename leaves
	-- the protocol driver's own name alone [assumed]).
	function c4:RenameDevice(id, name)
		record("RenameDevice", id, name)
		table.insert(c4.renamed, { id = id, name = name })
		local rec = fake.project.devices[id]
		if rec then rec.name = name end
	end

	-- The Composer name of a device (protocol or proxy id), this one when no
	-- id is given [verified: API 32/_6; hardware]; nil for an unknown id [assumed].
	function c4:GetDeviceDisplayName(id)
		record("GetDeviceDisplayName", id)
		local rec = fake.project.devices[id or c4.device_id]
		return rec and rec.name or nil
	end

	-- The GetDevices entry for a device [verified: API 22/_9 examples 1-3;
	-- hardware: roomId is a number and a driver without proxies has no
	-- proxies key]. Rooms are devices of roomdevice.c4i [assumed].
	local function device_info(rec)
		local room = fake.project.rooms[rec.room_id]
		local out = { deviceName = rec.name, roomId = rec.room_id, roomName = room and room.name or "",
			driverFileName = rec.c4i }
		for _, p in ipairs(proxies_of(rec)) do
			local proxy = fake.project.devices[p.id]
			out.proxies = out.proxies or {}
			out.proxies[p.id] = { driverFileName = proxy.c4i, deviceName = proxy.name }
		end
		if rec.protocol_id then
			local protocol = fake.project.devices[rec.protocol_id]
			out.protocol = { [rec.protocol_id] = { driverFileName = protocol.c4i, deviceName = protocol.name } }
		end
		return out
	end

	local function room_info(id, room)
		return { deviceName = room.name, roomId = id, roomName = room.name, driverFileName = ROOM_C4I }
	end

	-- A location filter names rooms, floors, the building or the site.
	local function in_locations(room_id, locations)
		local room = fake.project.rooms[room_id]
		return locations[room_id] or (room and locations[room.floor_id]) or locations[BUILDING_ID] or locations[SITE_ID]
			or false
	end

	-- What an enumeration answers (K8: "the Hue project reads a nil, empty or failed answer as
	-- unknown, never as none"): c4.enumeration = "ok" (default), "nil" (GetDevices and
	-- GetDevicesByC4iName answer nil), "empty" (an empty table) or "fail" (they raise);
	-- c4.enumeration_omit = { [id] = true } leaves those devices (protocol or proxy ids) out of
	-- every answer, as a lookup that lacks this device would [assumed].
	local function enumeration_mode(what)
		local mode = c4.enumeration or "ok"
		if mode == "fail" then error("C4:" .. what .. " failed (c4.enumeration = \"fail\")", 3) end
		return mode
	end

	local function omitted(id)
		return c4.enumeration_omit ~= nil and c4.enumeration_omit[id] == true
	end

	-- C4:GetDevices(tFilter, locationFilter) [verified: API 22/_9; hardware]:
	-- tFilter is nil, {}, { DeviceIds = "22,34" } (proxy or device ids) or
	-- { C4iNames = "a.c4i,b.c4z" } (either suffix names a file: the SDK takes .c4i or .c4z names,
	-- and the answer keeps each device's own file name); locationFilter a comma list of location
	-- ids. A protocol device with proxies carries a `proxies` sub-table keyed by proxy id, a proxy
	-- a `protocol` sub-table keyed by its protocol device's id (own devices and siblings alike).
	function c4:GetDevices(filter, location_filter)
		record("GetDevices", filter, location_filter)
		assert(filter == nil or type(filter) == "table", "C4:GetDevices: tFilter should be a table")
		local mode = enumeration_mode("GetDevices")
		local ids, names
		for key, value in pairs(filter or {}) do
			if key == "DeviceIds" then
				ids = csv_set(value, "DeviceIds", true)
			elseif key == "C4iNames" then
				names = {}
				for name in pairs(csv_set(value, "C4iNames")) do names[c4_base(name)] = true end
			else
				error("C4:GetDevices: unknown filter key " .. tostring(key) .. " (DeviceIds or C4iNames) [API 22/_9]")
			end
		end
		if mode == "nil" then return nil end
		if mode == "empty" then return {} end
		local locations = location_filter and csv_set(location_filter, "locationFilter", true)
		local function wanted(id, c4i, room_id)
			if omitted(id) then return false end
			if ids and not ids[id] then return false end
			if names and not names[c4_base(c4i)] then return false end
			if locations and not in_locations(room_id, locations) then return false end
			return true
		end
		local out = {}
		for id, rec in pairs(fake.project.devices) do
			if wanted(id, rec.c4i, rec.room_id) then out[id] = device_info(rec) end
		end
		for id, room in pairs(fake.project.rooms) do
			if wanted(id, ROOM_C4I, id) then out[id] = room_info(id, room) end
		end
		return out
	end

	-- C4:GetBindingsByDevice(id) [API 32_serial_network_device/_2.5-GetBindingsByDevice.md, from 3.0.0]: the
	-- binding information of a device; "for devices with a protocol and one or more proxy devices, the device id
	-- should be that of the proxy"; 0 is this device. The page's example is one binding's fields (networkbindingid,
	-- addr, uuid, status, ssdptype, deviceid, addresstype), deviceid naming the protocol device when a proxy's id was
	-- asked. Here a device's Network page (6001) answers with networkbindingid, addr ("" when none), status,
	-- deviceid (the protocol device) and addresstype 1; a device with no network binding answers an empty table, an
	-- id the project does not hold nil. A loaded runtime's address is its own c4.network's, any other device's the
	-- one fake.add_device (opts.address) or fake.set_device_address gave. Which ids answer and how is K8's (PQ4):
	--   c4.bindings_by = "either" (default: the proxy's id or the protocol device's), "proxy" (the page's rule: a
	--     protocol id with proxies answers an empty table), "protocol" (the other way round), "nil" (always nil),
	--     "fail" (it raises);
	--   c4.bindings_shape = "flat" (default: the page's example, the binding's fields at the top), "list"
	--     ({ [1] = binding }) or "keyed" ({ [6001] = binding }).
	function c4:GetBindingsByDevice(id)
		record("GetBindingsByDevice", id)
		local by = check_switch("bindings_by", c4.bindings_by) or "either"
		if by == "fail" then error("C4:GetBindingsByDevice failed (c4.bindings_by = \"fail\")", 2) end
		if by == "nil" then return nil end
		if id == 0 then id = c4.device_id end
		local rec = fake.project.devices[id]
		if not rec then return nil end
		local protocol_id = rec.protocol_id or id
		local protocol = fake.project.devices[protocol_id]
		local is_proxy = rec.protocol_id ~= nil
		local has_proxies = #proxies_of(protocol) > 0
		if (by == "proxy" and not is_proxy and has_proxies) or (by == "protocol" and is_proxy) then return {} end
		local address, bound = fake.device_address(protocol_id)
		if not bound then return {} end
		local binding = { networkbindingid = 6001, addr = address or "", status = addressed(address) and "online"
			or "offline", deviceid = protocol_id, addresstype = 1 }
		local shape = check_switch("bindings_shape", c4.bindings_shape) or "flat"
		if shape == "list" then return { binding } end
		if shape == "keyed" then return { [6001] = binding } end
		return binding
	end

	-- C4:GetNetworkBindingsByDevice(id) [API 32_serial_network_device/_10-GetNetworkBindingsByDevice.md, from 3.0.0]:
	-- "network binding information for a device", with GetBindingsByDevice's usage note (the proxy's id for a
	-- protocol device with proxies; 0 is this device). The page's example is a list of bindings (deviceid, type,
	-- class, bindingid, name, provider, isbound, ...) and none of them carries an address; how a Network page (6001)
	-- shows there is not documented [assumed: K8, PQ4]. Here the proxy's id or the protocol device's answers a list
	-- with one entry for 6001 (an empty list for a device with no Network page, nil for an id the project does not
	-- hold), the switch c4.network_bindings saying how:
	--   "listed" (default: the page's example's fields, no addr), "addr" (the entry carries addr too, "" when the page
	--   has none, as GetBindingsByDevice's does), "nil" (always nil), "fail" (it raises).
	function c4:GetNetworkBindingsByDevice(id)
		record("GetNetworkBindingsByDevice", id)
		local how = check_switch("network_bindings", c4.network_bindings) or "listed"
		if how == "fail" then error("C4:GetNetworkBindingsByDevice failed (c4.network_bindings = \"fail\")", 2) end
		if how == "nil" then return nil end
		if id == 0 then id = c4.device_id end
		local rec = fake.project.devices[id]
		if not rec then return nil end
		local protocol_id = rec.protocol_id or id
		local address, bound = fake.device_address(protocol_id)
		if not bound then return {} end
		local entry = { deviceid = protocol_id, class = "TCP", bindingid = 6001, name = "Network", provider = false,
			isbound = addressed(address) }
		if how == "addr" then entry.addr = address or "" end
		return { entry }
	end

	-- Watching another device's variable [verified: API 36_variable/_10, _11]:
	-- RegisterVariableListener(id, var) on a device of the project calls the
	-- driver's OnWatchedVariableChanged(id, var, value) at once ("called
	-- immediately after the listener is successfully set"; synchronously here,
	-- inside the register call, the harder case [assumed]), then at every
	-- fake.set_variable. A device not in the project raises (the API "will fail
	-- if the variable does not exist"; how it fails is [assumed]).
	-- c4.listeners["id:var"] = true while watched.
	c4.listeners = {}
	function c4:RegisterVariableListener(id, var)
		record("RegisterVariableListener", id, var)
		assert(fake.project.devices[id], "C4:RegisterVariableListener: no device " .. tostring(id))
		c4.listeners[tostring(id) .. ":" .. tostring(var)] = true
		if type(env.OnWatchedVariableChanged) == "function" then
			env.OnWatchedVariableChanged(id, var, fake.variable_value(id, var))
		end
	end

	function c4:UnregisterVariableListener(id, var)
		record("UnregisterVariableListener", id, var)
		c4.listeners[tostring(id) .. ":" .. tostring(var)] = nil
	end

	-- id -> name of the devices using that driver file [verified: API 25/_4
	-- documents "a table of device ids"; Snap One's common lib reads it as
	-- id -> name and lists rooms with "roomdevice.c4i", as the hardware does].
	-- Empty table when none [assumed].
	-- C4:GetCodeItems(device, event) [verified: API 9_helper/_5.9; hardware,
	-- 2026-11-15, #247]: the programming of that device's event as nested
	-- codeitems; what fake.set_code_items gave, else no items.
	function c4:GetCodeItems(device, event)
		record("GetCodeItems", device, event)
		local rec = fake.project.devices[device]
		local items = rec and rec.code_items and rec.code_items[event]
		if items == nil then
			return { codeitems = {} }
		end
		return items
	end

	-- [API 25_proxy/_4-GetDevicesByC4iName.md says "a table of device ids" and shows only .c4i
	-- names: whether the ids are keys or values, protocol or proxy ids, is K8's question.] Here
	-- id -> name by default; c4.by_c4i_shape = "values" answers a list of ids; either suffix
	-- names a file; the enumeration switches above apply.
	function c4:GetDevicesByC4iName(c4i)
		record("GetDevicesByC4iName", c4i)
		local mode = enumeration_mode("GetDevicesByC4iName")
		if mode == "nil" then return nil end
		local out = {}
		if mode == "ok" then
			if c4i == ROOM_C4I then
				for id, room in pairs(fake.project.rooms) do
					if not omitted(id) then out[id] = room.name end
				end
			else
				for id, rec in pairs(fake.project.devices) do
					if c4_base(rec.c4i) == c4_base(c4i) and not omitted(id) then out[id] = rec.name end
				end
			end
		end
		if c4.by_c4i_shape == "values" then
			local ids = {}
			for id in pairs(out) do ids[#ids + 1] = id end
			table.sort(ids)
			return ids
		end
		return out
	end

	-- The project tree, nested: { [siteId] = { name, type = 2, [buildingId] =
	-- { name, type = 3, [floorId] = { name, type = 4, [roomId] = { name,
	-- type = 8 } } } } }; children are the numeric keys of a node and rooms
	-- have none [verified: hardware OS 3.4.2; API 22/_15]. With `location`,
	-- that node under its own id [assumed from the doc's "including itself"].
	function c4:GetProjectHierarchy(location)
		record("GetProjectHierarchy", location)
		local types = fake.location_types
		local nodes = {}   -- id -> node, for the location lookup
		local site = { name = SITE_NAME, type = types.site }
		local building = { name = BUILDING_NAME, type = types.building }
		site[BUILDING_ID] = building
		nodes[SITE_ID], nodes[BUILDING_ID] = site, building
		for id, room in pairs(fake.project.rooms) do
			local floor = nodes[room.floor_id]
			if not floor then
				floor = { name = room.floor_name, type = types.floor }
				nodes[room.floor_id] = floor
				building[room.floor_id] = floor
			end
			local node = { name = room.name, type = types.room }
			nodes[id] = node
			floor[id] = node
		end
		if location == nil then return { [SITE_ID] = site } end
		local id = tonumber(location)
		return nodes[id] and { [id] = nodes[id] } or {}
	end

	-- allowEmptyValues and logCommand are optional (API 32/_19); logCommand
	-- is nil when the caller left it out (Director then logs the message).
	-- The two flags, and the time a delayed message is due (m.due, fake.delay), are readable
	-- but not keys of the message, so specs comparing messages whole are unaffected. Every
	-- message is in c4.sent; one fake.lose_messages swallows is also in c4.lost and never
	-- reaches the outbox.
	local function message_lost(message)
		local rule = msgmode.lose
		if rule == nil or rule == false then return false end
		if rule == true then return true end
		if type(rule) == "number" then
			if msgmode.lost_n < rule then
				msgmode.lost_n = msgmode.lost_n + 1
				return true
			end
			return false
		end
		if type(rule) == "function" then return rule(message) and true or false end
		return rule[message.command] == true
	end

	function c4:SendToDevice(id, command, params, allow_empty, log_command)
		record("SendToDevice", id, command, params)
		local message = setmetatable({ id = id, command = command, params = params },
			{ __index = { allow_empty = allow_empty, log_command = log_command,
				due = msgmode.delay and (c4.now_ms + msgmode.delay) or nil } })
		table.insert(c4.sent, message)
		if message_lost(message) then
			table.insert(c4.lost, message)
			return
		end
		table.insert(c4.outbox, message)
	end

	-- Colour conversions, approximations of the controller's: Kim et al.
	-- for CCT -> xy (1667-25000 K), McCamy for xy -> CCT. Good to a few
	-- percent, which is what specs should assert.
	function c4:ColorCCTtoXY(k)
		k = math.max(1667, math.min(25000, k))
		local x
		if k <= 4000 then
			x = -0.2661239e9 / k ^ 3 - 0.2343589e6 / k ^ 2 + 0.8776956e3 / k + 0.179910
		else
			x = -3.0258469e9 / k ^ 3 + 2.1070379e6 / k ^ 2 + 0.2226347e3 / k + 0.240390
		end
		local y
		if k <= 2222 then
			y = -1.1063814 * x ^ 3 - 1.34811020 * x ^ 2 + 2.18555832 * x - 0.20219683
		elseif k <= 4000 then
			y = -0.9549476 * x ^ 3 - 1.37418593 * x ^ 2 + 2.09137015 * x - 0.16748867
		else
			y = 3.0817580 * x ^ 3 - 5.87338670 * x ^ 2 + 3.75112997 * x - 0.37001483
		end
		return x, y
	end

	function c4:ColorXYtoCCT(x, y)
		local n = (x - 0.3320) / (0.1858 - y)
		return 449 * n ^ 3 + 3525 * n ^ 2 + 6823.3 * n + 5520.33
	end

	function c4:FileSetDir(alias)
		record("FileSetDir", alias)
		assert(c4.dirs[alias], "unknown path alias " .. tostring(alias))
		c4.cwd = alias
		return true
	end

	function c4:FileExists(name)
		return cwd()[name] ~= nil
	end

	function c4:FileOpen(name)
		record("FileOpen", name)
		local dir = cwd()
		if dir[name] == nil then
			dir[name] = ""
		end
		local fh = #c4.handles + 1
		c4.handles[fh] = { dir = dir, name = name, pos = #dir[name] }
		return fh
	end

	function c4:FileSetPos(fh, pos)
		c4.handles[fh].pos = pos
	end

	function c4:FileGetSize(fh)
		local h = c4.handles[fh]
		return #h.dir[h.name]
	end

	function c4:FileRead(fh, count)
		local h = c4.handles[fh]
		local data = h.dir[h.name]:sub(h.pos + 1, h.pos + count)
		h.pos = h.pos + #data
		return data
	end

	function c4:FileWriteString(fh, text)
		local h = c4.handles[fh]
		h.dir[h.name] = h.dir[h.name] .. text
		h.pos = #h.dir[h.name]
		record("FileWriteString", h.name, #text)
		return #text
	end

	function c4:FileClose(fh)
		c4.handles[fh] = nil
	end

	function c4:FileDelete(name)
		record("FileDelete", name)
		cwd()[name] = nil
	end

	function c4:FileList()
		local names = {}
		for name in pairs(cwd()) do names[#names + 1] = name end
		return names
	end

	function c4:JsonEncode(value)
		return json.encode(value)
	end

	-- Invalid JSON answers nil and the message here; with
	-- c4.json_decode_raises = true it raises, as the parameter table of the
	-- SDK's 12_json/_3-JsonDecode says it does (its opening text says nil and
	-- a message: the two disagree, so a driver must survive both).
	function c4:JsonDecode(text)
		local value, _, err = json.decode(text)
		if err then
			if c4.json_decode_raises then
				error(err, 2)
			end
			return nil, err
		end
		return value
	end

	-- Driver variables [verified: API 36/_1 AddVariable, 36/_7 SetVariable]:
	-- one added by name gets the next id from 1001 in the order added and
	-- AddVariable answers true and the id; a name added twice fails (false).
	-- c4.variables[name] = { id, value, type, read_only, hidden };
	-- c4.variable_names lists the names in the order added. SetVariable on a
	-- variable never added raises, to catch a driver that skipped OnDriverInit
	-- [assumed: the controller would only log it].
	c4.variables = {}
	c4.variable_names = {}
	c4.next_variable_id = 1001

	-- [API 22_miscellaneous/_2-AllowExecute.md] recorded only.
	function c4:AllowExecute(allowed)
		record("AllowExecute", allowed)
	end

	function c4:AddVariable(name, value, var_type, read_only, hidden)
		record("AddVariable", name, value, var_type, read_only, hidden)
		if c4.variables[name] then
			return false
		end
		local id = c4.next_variable_id
		c4.next_variable_id = id + 1
		c4.variables[name] = { id = id, value = value, type = var_type, read_only = read_only or false,
			hidden = hidden or false }
		table.insert(c4.variable_names, name)
		return true, id
	end

	function c4:SetVariable(name, value)
		record("SetVariable", name, value)
		local var = assert(c4.variables[name], "C4:SetVariable: no variable " .. tostring(name)
			.. " (AddVariable it in OnDriverInit)")
		var.value = value
	end

	-- System events [verified: API 7_event/_5.5-RegisterSystemEvent.md, _6.1-UnRegisterSystemEvent.md]:
	-- RegisterSystemEvent(eventId, deviceId) and UnregisterSystemEvent(eventId, deviceId); c4.system_events
	-- holds the registrations as "event:device" = true. fake.system_event(env, name, data) fires one at a
	-- runtime that registered it (added for beta 2's E5, docs/projector-driver-design.md §10).
	c4.system_events = {}
	function c4:RegisterSystemEvent(id, device)
		record("RegisterSystemEvent", id, device)
		assert(type(id) == "number", "C4:RegisterSystemEvent: an event id, not " .. tostring(id))
		c4.system_events[tostring(id) .. ":" .. tostring(device or 0)] = true
	end
	function c4:UnregisterSystemEvent(id, device)
		record("UnregisterSystemEvent", id, device)
		c4.system_events[tostring(id) .. ":" .. tostring(device or 0)] = nil
	end

	-- [verified: API 7/_4]; c4.events_fired lists the event ids in order.
	c4.events_fired = {}
	function c4:FireEventByID(id)
		record("FireEventByID", id)
		table.insert(c4.events_fired, id)
	end

	-- [verified: API 22/_27]: "2026-10-26T14:02:31.120Z", or with an offset
	-- ("+01:00", "-0500"), answers a UTC date table (no isdst), the epoch
	-- seconds and the microseconds; anything else answers nothing. Without
	-- `strict`, surrounding whitespace is allowed.
	local function days_from_civil(y, m, d)
		y = m <= 2 and y - 1 or y
		local era = math.floor(y / 400)
		local yoe = y - era * 400
		local doy = math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1
		local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
		return era * 146097 + doe - 719468
	end

	function c4:ParseIso8601DateTime(text, strict)
		record("ParseIso8601DateTime", text, strict)
		if type(text) ~= "string" then
			return
		end
		local s = strict and text or text:match("^%s*(.-)%s*$")
		local y, mo, d, h, mi, sec, rest = s:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d):(%d%d)(.*)$")
		if not y then
			return
		end
		local frac, zone = rest:match("^%.(%d+)(.*)$")
		if not frac then
			frac, zone = "", rest
		end
		local offset
		if zone == "Z" then
			offset = 0
		else
			local sign, oh, om = zone:match("^([%+%-])(%d%d):?(%d%d)$")
			if not sign then
				return
			end
			offset = (tonumber(oh) * 3600 + tonumber(om) * 60) * (sign == "-" and -1 or 1)
		end
		local epoch = days_from_civil(tonumber(y), tonumber(mo), tonumber(d)) * 86400 + tonumber(h) * 3600
			+ tonumber(mi) * 60 + tonumber(sec) - offset
		local t = os.date("!*t", epoch)
		t.isdst = nil
		local micro = frac ~= "" and math.floor(tonumber("0." .. frac) * 1000000 + 0.5) or 0
		return t, epoch, micro
	end

	-- Every recorded call with the given name, in order.
	function c4.calls_to(name)
		local out = {}
		for _, call in ipairs(c4.calls) do
			if call.name == name then
				table.insert(out, call.args)
			end
		end
		return out
	end

	-- The most recent transfer started, or nil.
	function c4.last_transfer()
		return c4.transfers[#c4.transfers]
	end

	-- The transfers started and not over yet, in the order started: neither
	-- finished (OnDone delivered) nor cancelled.
	function c4.open_transfers()
		local out = {}
		for _, t in ipairs(c4.transfers) do
			if not t.finished and not t.cancelled then
				out[#out + 1] = t
			end
		end
		return out
	end

	-- Fire every active timer once, as if its delay had elapsed. Non-repeating
	-- timers are retired; repeating ones stay armed (their next due time moves
	-- on, so a later c4.advance does not fire them at once).
	function c4.fire_timers()
		local due = {}
		for _, timer in ipairs(c4.timers) do
			if timer.active then table.insert(due, timer) end
		end
		for _, timer in ipairs(due) do
			if timer.repeating then
				timer.due = c4.now_ms + timer.delay
			else
				timer.active = false
			end
			timer.callback(timer, 0)
		end
		return #due
	end

	-- Move the clock forward `ms` and fire the timers that fall due on the
	-- way, in due order (the one armed first goes first at the same time),
	-- including those armed by a callback during the advance. During a
	-- callback c4:GetTime() is the time the timer fell due; a repeating timer
	-- falls due again one delay later, and may fire again within the same
	-- advance. A timer a callback cancels does not fire. Errors in a callback
	-- reach the spec, as fire_timers lets them. 100000 firings in one advance
	-- are taken for a runaway and raise.
	--
	-- With a network transport (fake.set_net_transport), Director's own
	-- deliveries and the transport's events are stepped through in the same
	-- time order: at one millisecond the timers first, then Director's, then
	-- the transport's (each taken with take_due at its time and delivered as
	-- fake.net_deliver does). Without one, nothing else is pending.
	function c4.advance(ms)
		assert(type(ms) == "number" and ms >= 0, "c4.advance: milliseconds to move forward, 0 or more")
		local target = c4.now_ms + ms
		for _ = 1, 100000 do
			local next_timer
			for _, timer in ipairs(c4.timers) do
				if timer.active and timer.due <= target and (next_timer == nil or timer.due < next_timer.due) then
					next_timer = timer
				end
			end
			local when, which = next_timer and next_timer.due, next_timer and "timer"
			local pending = net_next_pending()
			if pending and pending.at <= target and (when == nil or pending.at < when) then
				when, which = pending.at, "pending"
			end
			local t = net.transport
			local due = t and t:next_due()
			if due and due <= target and (when == nil or due < when) then
				when, which = due, "net"
			end
			if which == nil then
				c4.now_ms = target
				return
			end
			if when > c4.now_ms then
				c4.now_ms = when
			end
			if which == "timer" then
				if next_timer.repeating then
					next_timer.due = next_timer.due + next_timer.delay
				else
					next_timer.active = false
				end
				next_timer.callback(next_timer, 0)
			elseif which == "pending" then
				table.remove(net.pending, 1)
				pending.fn()
			else
				for _, ev in ipairs(t:take_due(c4.now_ms)) do fake.net_deliver(ev) end
			end
		end
		error("c4.advance: more than 100000 timers fired in one advance; a repeating timer on a tiny delay?")
	end

	function c4.active_timers()
		local out = {}
		for _, timer in ipairs(c4.timers) do
			if timer.active then table.insert(out, timer) end
		end
		return out
	end

	-- Milliseconds from now until the next thing due for this runtime (an active timer, one of
	-- Director's deliveries, an event the transport holds), 0 for one already due, nil for none.
	-- fake.run steps by it. The deliveries and the transport are the controller's, shared by
	-- every runtime, so a runtime may report one that another runtime's advance will take.
	function c4.next_due_in()
		local best
		local function take(at)
			if at == nil then return end
			local d = math.max(0, at - c4.now_ms)
			if best == nil or d < best then best = d end
		end
		for _, timer in ipairs(c4.timers) do
			if timer.active then take(timer.due) end
		end
		local pending = net_next_pending()
		if pending then take(pending.at) end
		local t = net.transport
		if t then take(t:next_due()) end
		return best
	end

	-- c4.os_version is the same field as c4.director_version, the controller's software version
	-- (K3's MEASURED_OS, address-follow AF24); either name reads and writes it.
	-- The string-valued switches (SWITCHES) live outside the table so that every assignment, the first
	-- and the later ones alike, goes through __newindex and is checked: a misspelt value raises there.
	local switches = {}
	return setmetatable(c4, {
		__index = function(_, key)
			if key == "os_version" then return rawget(c4, "director_version") end
			return switches[key]
		end,
		__newindex = function(t, key, value)
			if key == "os_version" then key = "director_version" end
			if SWITCHES[key] then
				switches[key] = check_switch(key, value, 2)
				return
			end
			rawset(t, key, value)
		end,
	})
end

-- The modules a driver loads from its package: common.* (src/common) and a
-- driver's own directory (src/awol_ltv3500/projector/ loads as projector.*,
-- the layout of the owner's other drivers). Add a prefix when a driver gets
-- another one.
local DRIVER_MODULE_PREFIXES = { "common%.", "projector%." }

-- Drop cached driver modules so each load starts clean. common.log is kept so
-- a spec can silence or capture its sink before loading a driver.
local function forget_driver_modules()
	for name in pairs(package.loaded) do
		for _, prefix in ipairs(DRIVER_MODULE_PREFIXES) do
			if name ~= "common.log" and name:match("^" .. prefix) then
				package.loaded[name] = nil
			end
		end
	end
end

-- A driver's Last Action as the owner reads it: the row and its
-- continuation rows "Last Action (2)" … while they are shown, joined with
-- a space (the Hue Bridge driver word-wraps a long result onto them; a
-- driver without them reads as its one row).
function fake.last_action(env)
	local parts = { env.Properties["Last Action"] or "" }
	for i = 2, 6 do
		local name = string.format("Last Action (%d)", i)
		local value = env.Properties[name]
		-- A row with text counts (the driver hides emptied rows a moment later,
		-- so a non-empty row is what the owner reads).
		if value and value ~= "" then
			parts[#parts + 1] = value
		end
	end
	return table.concat(parts, " ")
end

-- Property names and defaults declared in a driver.xml, as Director would
-- present them in Properties. The DEV-ONLY ones are included: the source
-- driver.xml is a development build's (tools/build.sh strips them from a
-- release build).
function fake.declared_properties(driver)
	local xml = assert(driver_xml(driver), "no src/" .. driver .. "/driver.xml")
	local props = {}
	for body in xml:gmatch("<property>(.-)</property>") do
		local name = body:match("<name>(.-)</name>")
		props[name] = body:match("<default>(.-)</default>") or ""
	end
	return props
end

-- Each runtime's own project entry, so a stale one can be moved when
-- fake.pair changes the consumer's device id. Weak keys: envs come and go.
local self_registered = setmetatable({}, { __mode = "k" })

-- Drop a runtime's own entry when its device id has moved on (fake.pair
-- gave the consumer its real id) and the entry is still the placeholder.
local function drop_stale_self(env)
	local old = self_registered[env]
	if old and old.id ~= env.C4.device_id and fake.project.devices[old.id] == old.rec then
		remove_device_entry(old.id)
		-- The placeholder's proxy ids go back when they were the last ones
		-- handed out, so the consumer's proxies come next after the provider's
		-- whichever driver loaded first.
		local proxies = proxies_of(old.rec)
		if #proxies > 0 and proxies[#proxies].id + 1 == fake.project.next_proxy_id then
			fake.project.next_proxy_id = proxies[1].id
		end
		self_registered[env] = nil
	end
end

-- Register a runtime's own device in the project, unless something (an
-- AddDevice, a spec) already described that id: then that entry is adopted.
local function register_self(env)
	local c4 = env.C4
	drop_stale_self(env)
	local rec = fake.project.devices[c4.device_id]
		or add_device_entry(c4.device_id, c4.driver_file, nil, c4.room_id)
	self_registered[env] = { id = c4.device_id, rec = rec }
	return rec
end

-- Back to the default room and the loaded runtimes' own devices.
function fake.reset_project()
	fake.project = {
		rooms = { [DEFAULT_ROOM_ID] = { name = DEFAULT_ROOM_NAME, floor_id = DEFAULT_FLOOR_ID,
			floor_name = DEFAULT_FLOOR_NAME } },
		devices = {},
		next_proxy_id = FIRST_PROXY_ID,
	}
	for _, env in ipairs(envs) do register_self(env) end
end
fake.reset_project()

-- A new runtime starts a new harness run: a fresh project with the loaded
-- runtimes' own devices.
local function begin_run(env)
	envs = {}
	run_reset()
	net.udp, net.udp_extra = {}, {}   -- a new run is a new controller: no UDP port is held yet
	fake.reset_project()
	add_env(env)
	register_self(env)
end

-- A fake C4 for module-level specs that don't load a whole driver. Also
-- installs it as the global C4 so the module under test can see it.
function fake.install_c4(properties)
	local env = { Properties = properties or {} }
	env.C4 = new_c4(env)
	rawset(_G, "C4", env.C4)
	rawset(_G, "Properties", env.Properties)
	begin_run(env)
	return env.C4, env
end

-- Run `fn` with the globals C4 and Properties pointing at `env`, as they
-- are whenever Director calls into that driver. Needed when a spec holds
-- two loaded drivers: fire a driver's timers or answer its transfers inside
-- fake.as(env, ...), or use the wrapped c4.fire_timers that fake.pair installs.
function fake.as(env, fn, ...)
	local saved_c4, saved_props = rawget(_G, "C4"), rawget(_G, "Properties")
	rawset(_G, "C4", env.C4)
	rawset(_G, "Properties", env.Properties)
	local results = { pcall(fn, ...) }
	rawset(_G, "C4", saved_c4)
	rawset(_G, "Properties", saved_props)
	if not results[1] then
		error(results[2], 0)
	end
	return select(2, unpack(results))
end
as = fake.as

-- c4.fire_timers and c4.advance of a runtime that shares a harness with another one run with their
-- own globals in place.
local function wrap_for_pair(env)
	if env.C4.fire_timers_wrapped then return end
	local orig, orig_advance = env.C4.fire_timers, env.C4.advance
	env.C4.fire_timers = function() return fake.as(env, orig) end
	env.C4.advance = function(ms) return fake.as(env, orig_advance, ms) end
	env.C4.fire_timers_wrapped = true
end

-- Make two loaded drivers see each other: shared bindings, routed
-- SendToDevice, and c4.fire_timers that runs with the right globals. The
-- consumer gets opts.consumer_id, or the provider's next device id. With
-- opts.bind = { provider_binding = 1, consumer_binding = 1, class = "..." }
-- (each binding id defaults to 1) the consumer's binding is bound to the
-- provider's, as Composer or C4:Bind would; without it nothing is bound.
-- Both drivers' devices are registered in the project (an entry AddDevice
-- made is kept). Returns the consumer's device id.
function fake.pair(provider_env, consumer_env, opts)
	opts = opts or {}
	local p, c = provider_env.C4, consumer_env.C4
	c.device_id = opts.consumer_id or p.next_device_id
	if not opts.consumer_id then p.next_device_id = p.next_device_id + 1 end
	c.bindings = p.bindings
	if type(opts.bind) == "table" then
		assert(opts.bind.class, "fake.pair: opts.bind needs the binding's class")
		p:Bind(p.device_id, opts.bind.provider_binding or 1, c.device_id, opts.bind.consumer_binding or 1,
			opts.bind.class)
	end
	-- Placeholders first (the consumer may have sat on the provider's id), then both.
	drop_stale_self(provider_env)
	drop_stale_self(consumer_env)
	for _, env in ipairs({ provider_env, consumer_env }) do
		add_env(env)
		register_self(env)
		wrap_for_pair(env)
	end
	return c.device_id
end

-- Deliver the queued SendToDevice messages of one runtime that are due (fake.pump's loop body): every
-- one without fake.delay, else those whose time (the sender's clock) has come. Every value arrives as a
-- string, as Director hands them over; with fake.drop_empty_params an empty value is dropped unless the
-- sender passed allowEmpty [SDK 32_serial_network_device/_19-SendToDevice.md; K8, AFK1].
local function drain_outbox(env)
	local delivered = 0
	local c4 = env.C4
	local waiting = {}
	local outbox = c4.outbox
	c4.outbox = {}
	for _, m in ipairs(outbox) do
		if m.due ~= nil and m.due > c4.now_ms then
			waiting[#waiting + 1] = m
		else
			local target = env_for(m.id)
			if target and type(target.ExecuteCommand) == "function" then
				local params = {}
				for k, v in pairs(m.params or {}) do
					if not (msgmode.drop_empty and tostring(v) == "" and not m.allow_empty) then
						params[k] = tostring(v)
					end
				end
				fake.as(target, target.ExecuteCommand, m.command, params)
				delivered = delivered + 1
			end
		end
	end
	for _, m in ipairs(c4.outbox) do waiting[#waiting + 1] = m end   -- sent by the handlers just run
	c4.outbox = waiting
	return delivered
end

-- Deliver queued SendToDevice messages between paired drivers through the
-- receiver's ExecuteCommand, with every param value stringified as Director
-- hands them over. Repeats until nothing due is queued. Returns the count.
function fake.pump()
	local delivered = 0
	local progress = true
	while progress do
		progress = false
		for _, env in ipairs(envs) do
			local n = drain_outbox(env)
			if n > 0 then
				delivered = delivered + n
				progress = true
			end
		end
	end
	return delivered
end

-- Load a driver.lua into a fresh environment, the way Director would.
-- `driver` is a directory under src/ ("awol_ltv3500"); `properties`
-- overrides the defaults from driver.xml; opts.device_id sets
-- C4:GetDeviceID(). Returns the environment (driver globals) and the fake C4.
-- The driver's collectgarbage (#110): a full collection is counted (c4.gc_collects), not run: run for real it would
-- walk the whole spec runner's heap every second of fake time. Every other option is Lua's own.
local function gc_stub(c4)
	return function(opt, ...)
		if opt == "collect" or opt == nil then
			c4.gc_collects = (c4.gc_collects or 0) + 1
			return 0
		end
		return collectgarbage(opt, ...)
	end
end

function fake.load_driver(driver, properties, opts)
	forget_driver_modules()

	local env = setmetatable({}, { __index = _G })
	env.Properties = fake.declared_properties(driver)
	for k, v in pairs(properties or {}) do
		assert(env.Properties[k], "property not declared in driver.xml: " .. k)
		env.Properties[k] = v
	end
	env.C4 = new_c4(env)
	env.C4SystemEvents = fake.SYSTEM_EVENTS
	env.collectgarbage = gc_stub(env.C4)
	env.C4.driver_file = driver .. ".c4z"
	if opts and opts.device_id then env.C4.device_id = opts.device_id end
	env._G = env
	begin_run(env)

	-- Modules loaded with require() resolve globals through the real _G, so
	-- point C4 and Properties there too, as on the controller.
	rawset(_G, "C4", env.C4)
	rawset(_G, "Properties", env.Properties)

	local chunk = assert(loadfile("src/" .. driver .. "/driver.lua"))
	setfenv(chunk, env)
	chunk()

	return env, env.C4
end

-- The C4SystemEvents global a loaded driver sees: the event names and ids the SDK lists as useful [verified: API
-- 7_event/_1-RegisteringforSystemEvents.md and _5.5-RegisterSystemEvent.md's table]. A spec takes it away with
-- env.C4SystemEvents = nil (a runtime without system events).
fake.SYSTEM_EVENTS = {
	OnPIP = 6, OnNetworkBindingAdded = 17, OnNetworkBindingRemoved = 18, OnNetworkBindingRegistered = 19,
	OnNetworkBindingUnregistered = 20, OnDeviceOnline = 48, OnDeviceOffline = 49, OnZipcodeChanged = 52,
	OnLatitudeChanged = 53, OnLongitudeChanged = 54, OnLocaleChanged = 58, OnSDDPDeviceStatus = 78,
	OnDirectorIPAddressChanged = 90,
}

-- fake.system_event(env, name [, data]) -> bool: Director fires the system event `name` (OnPIP when bindings, device
-- names or media change, API 7_event/_1) at a runtime that registered it, for this device or for all (device 0):
-- OnSystemEvent(data) runs with that runtime's globals [API 7_event/_4.2-OnSystemEvent.md; the data is event specific
-- and undocumented, "" here unless given]. False when the runtime did not register it.
function fake.system_event(env, name, data)
	local id = fake.SYSTEM_EVENTS[name]
	assert(id, "fake.system_event: no system event named " .. tostring(name))
	local c4 = env.C4
	local registered = c4.system_events[tostring(id) .. ":0"] or c4.system_events[tostring(id) .. ":"
		.. tostring(c4.device_id)]
	if not registered or type(env.OnSystemEvent) ~= "function" then return false end
	fake.as(env, env.OnSystemEvent, data or "")
	return true
end

-- A device of another driver (or of this one) that the project holds and no runtime of this harness
-- runs: a sibling that is silent (MD5), or one a spec only needs enumerated (K8, docs/address-follow-
-- design.md §8). `driver_file` is its file ("awol_ltv3500.c4z"); opts.name its Composer name (the
-- driver's own <name> by default), opts.room_id its room (the default room), opts.id its device id
-- (1201 and up, the contract's placeholders, else). Its proxies are registered as AddDevice would, so
-- C4:GetDevices lists it with the `proxies` shape of a protocol driver. Returns its id.
--
-- Added for 2.0 (docs/projector-driver-design.md L2, L4; the cutover of its section 7): opts.address puts an
-- address on that device's Network page ("" a page with none), which C4:GetBindingsByDevice reports; opts.udp
-- lists the UDP ports it holds (fake.hold_udp), so a bind of them fails until the device is deleted.
function fake.add_device(driver_file, opts)
	opts = opts or {}
	local id = opts.id
	if not id then
		id = next_sibling_id
		while fake.project.devices[id] or fake.project.rooms[id] do id = id + 1 end
		next_sibling_id = id + 1
	end
	assert(not fake.project.devices[id], "fake.add_device: device " .. tostring(id) .. " exists")
	local room_id = opts.room_id or DEFAULT_ROOM_ID
	assert(fake.project.rooms[room_id], "fake.add_device: unknown room " .. tostring(room_id))
	local rec = add_device_entry(id, driver_file, opts.name, room_id)
	if opts.address ~= nil then rec.network_address = opts.address end
	for _, port in ipairs(opts.udp or {}) do fake.hold_udp(id, port) end
	return id
end

-- 1.0's tv-proxy package as Composer reads it (its <name> and its tv proxy on 5001; release v1.0, build 40). Its
-- directory left src/ with the rename to awol_ltv3500 (2.0), so a spec describes its devices with this.
fake.V1_FILE = "awol_projector.c4z"
fake.V1_XML = [[
<devicedata>
	<name>AWOL Vision LTV-3500 Pro (community)</name>
	<proxies>
		<proxy proxybindingid="5001" primary="True" name="AWOL LTV-3500 Pro">tv</proxy>
	</proxies>
</devicedata>]]

-- A 1.0 device (build 40) in the project, which no runtime runs: fake.add_device with fake.V1_FILE, its package
-- described by fake.V1_XML. Build 40 binds UDP 4352 at every late init and never gives it up while it exists
-- (research 10 PF10), so opts.udp defaults to { 4352 }; opts.udp = {} holds none. Returns its id.
function fake.add_v1_device(opts)
	opts = opts or {}
	fake.define_driver("awol_projector", fake.V1_XML)
	local copy = {}
	for k, v in pairs(opts) do copy[k] = v end
	if copy.udp == nil then copy.udp = { 4352 } end
	return fake.add_device(fake.V1_FILE, copy)
end

-- The address on a device's Network page (6001) as Director keeps it: a loaded runtime's own, else the one
-- fake.add_device or fake.set_device_address gave. -> address | nil, bound (whether the device has that page at
-- all: every runtime of this project's driver has; another device only once an address, "" included, was given).
function fake.device_address(id)
	local env = env_for(id)
	if env then
		local b = env.C4.network and env.C4.network[6001]
		local a = b and b.address
		return addressed(a) and a or nil, true
	end
	local rec = fake.project.devices[id]
	if not rec or rec.network_address == nil then return nil, false end
	return addressed(rec.network_address) and rec.network_address or nil, true
end

-- The dealer types or clears the address of a device no runtime runs (a 1.0 device during the cutover).
function fake.set_device_address(id, address)
	local rec = assert(fake.project.devices[id], "fake.set_device_address: unknown device " .. tostring(id))
	assert(not env_for(id), "fake.set_device_address: device " .. tostring(id) .. " is a loaded runtime; use "
		.. "fake.identify_network")
	rec.network_address = address or ""
end

-- A device no runtime runs holds a UDP port of the controller, as a 1.0 device holds 4352: a CreateServer of it
-- by any runtime fails ("in use") until fake.delete_device(id) or fake.release_udp(id, port). Nothing listens on
-- the transport for it: its datagrams go nowhere [assumed: what that device does with them is not this harness's].
function fake.hold_udp(id, port)
	assert(fake.project.devices[id], "fake.hold_udp: unknown device " .. tostring(id))
	assert(not env_for(id), "fake.hold_udp: device " .. tostring(id) .. " is a loaded runtime; it binds by itself")
	local holder = { kind = "device", id = id }
	if net.udp[port] == nil then
		net.udp[port] = holder
	else
		net.udp_extra[port] = net.udp_extra[port] or {}
		table.insert(net.udp_extra[port], holder)
	end
end

-- The device gives the port up (or every port it holds, port nil). A runtime that shared the port by reuse now
-- holds it first, and the transport starts listening for it.
function fake.release_udp(id, port)
	local ports = {}
	if port ~= nil then
		ports[1] = port
	else
		for p in pairs(net.udp) do ports[#ports + 1] = p end
		for p in pairs(net.udp_extra) do ports[#ports + 1] = p end
	end
	for _, p in ipairs(ports) do
		local extra = net.udp_extra[p] or {}
		for i = #extra, 1, -1 do
			if extra[i].kind == "device" and extra[i].id == id then table.remove(extra, i) end
		end
		local u = net.udp[p]
		if u and u.kind == "device" and u.id == id then
			net.udp[p] = nil
			if #extra > 0 then
				net.udp[p] = table.remove(extra, 1)
				if net.udp[p].kind == "server" then net_send("udp_listen", p) end
			end
		end
	end
end

-- The switches and counters Director keeps across a restart of one driver, whichever way it ends.
local CARRIED = { "binding_write", "binding_write_callback", "binding_edit_callback", "binding_write_unaddressed",
	"binding_clear_empty", "binding_transient_empty", "binding_callback_gap_ms", "composer_revert",
	"composer_revert_times", "composer_reverts", "arp_mode", "enumeration", "enumeration_omit", "by_c4i_shape",
	"udp_reuse", "bindings_by", "bindings_shape", "network_bindings", "director_version", "controller_address",
	"broadcast_address",
	"net_connect_timeout_ms",
	"net_never_report", "digests", "tcp_errors", "json_decode_raises", "room_id", "next_device_id",
	"sandbox_dir", "device_macs", "dirs" }

-- fake.restart(env [, opts]) -> env, c4: Director ends one loaded runtime and starts the same device
-- again, as the lifecycle cases need (EC L2, L12, L13; docs/address-follow-design.md CT2, CT3). opts.how:
-- "director" (the default: OnDriverDestroyed() with no argument), "update" (OnDriverDestroyed
-- ("DIT_UPDATING")) or "power" (nothing is called: the controller lost power). The old runtime's
-- timers die, its SendToDevice messages are delivered (those fake.delay still holds back stay owed and
-- arrive when they fall due, a BYE from OnDriverDestroyed included; after a power loss none arrive), and
-- whatever it left open, its connections and its UDP servers, is closed under it. What Director keeps goes
-- to the new runtime: the property values (opts.properties overrides some), c4.persist, the files, the
-- device id, the clock (opts.gap_ms later), the binding addresses **as the project file holds them**, so
-- an address written under c4.binding_write = "memory_only" is back to the old one (or none, for a
-- binding that held none), and the switches of this file (not the driver's records: calls, sent,
-- variables). Connections, servers, timers and variables are the driver's to create again. The gap passes
-- for everything else too: the other loaded runtimes run through opts.gap_ms, in time, while no runtime
-- holds the old one's ports (so a datagram sent in the gap reaches only a sibling that holds the port),
-- and the transport (a fake projector attached to the restarted runtime) is handed to the new runtime by
-- its optional t:rebind(new_c4, old_c4), which runs it through the gap and moves its clock to the new
-- runtime's. After how = "power" the controller's ARP table is empty (docs/address-follow-design.md CT3).
-- Unless opts.init == false the new runtime then gets OnDriverInit and OnDriverLateInit(opts.dit,
-- "DIT_UPDATING" after an update, else "DIT_STARTUP") and an advance(0). The harness's other runtimes and
-- the project are kept.
function fake.restart(env, opts)
	opts = opts or {}
	local how = opts.how or "director"
	assert(how == "director" or how == "update" or how == "power", "fake.restart: how is director, update or power")
	local old = env.C4
	assert(not old.removed, "fake.restart: the runtime was deleted")
	-- Refuse a property the driver does not declare before anything is torn down.
	local driver = tostring(old.driver_file):gsub("%.c4[iz]$", "")
	local declared = fake.declared_properties(driver)
	for name in pairs(opts.properties or {}) do
		assert(declared[name] ~= nil, "property not declared in driver.xml: " .. name)
	end
	if how == "update" then
		as(env, function() if type(env.OnDriverDestroyed) == "function" then env.OnDriverDestroyed("DIT_UPDATING") end end)
	elseif how == "director" then
		as(env, function() if type(env.OnDriverDestroyed) == "function" then env.OnDriverDestroyed() end end)
	end
	for _, timer in ipairs(old.timers) do timer.active = false end
	if how ~= "power" then drain_outbox(env) end
	for id, conn in pairs(net.conns) do
		if conn.env == env then
			net.conns[id] = nil
			if conn.client then conn.client.torn_down_at = old.now_ms end   -- tracking
			if not conn.udp then net_send("tcp_close", id) end
		end
	end
	for port, holder in pairs(net.udp) do
		if holder.env == env and holder.kind == "connection" then net.udp[port] = nil end
	end
	old.DestroyServer(old)
	for _, item in ipairs(net.pending) do
		if item.env == env then item.dead = true end
	end
	old.removed = true
	if how == "power" then fake.arp_flush() end   -- a boot starts with an empty ARP table (CT3)

	-- The gap: the dead runtime's clock moves on (a transport attached to it reads that clock until
	-- t:rebind), and the other runtimes run through it as well, firing their timers and taking what the
	-- transport holds for them (fake.run's way), so every clock stays in step. The old runtime's ports are
	-- already closed: a datagram sent in the gap reaches only a sibling that holds the port.
	local gap = opts.gap_ms or 0
	if gap > 0 then
		old.now_ms = old.now_ms + gap
		for _, e in ipairs(envs) do
			if e ~= env and not e.C4.removed then fake.as(e, e.C4.advance, gap) end
		end
	end

	local env2 = setmetatable({}, { __index = _G })
	env2.Properties = declared
	for name in pairs(env2.Properties) do
		if env.Properties[name] ~= nil then env2.Properties[name] = env.Properties[name] end
	end
	for name, value in pairs(opts.properties or {}) do
		assert(env2.Properties[name] ~= nil, "property not declared in driver.xml: " .. name)
		env2.Properties[name] = value
	end
	env2.C4 = new_c4(env2)
	env2.collectgarbage = gc_stub(env2.C4)
	env2.C4SystemEvents = env.C4SystemEvents
	local c4 = env2.C4
	for _, name in ipairs(CARRIED) do c4[name] = old[name] end
	c4.driver_file, c4.device_id, c4.bindings = old.driver_file, old.device_id, old.bindings
	c4.now_ms = old.now_ms   -- the gap, if any, has run
	if how ~= "power" then
		for _, m in ipairs(old.outbox) do c4.outbox[#c4.outbox + 1] = m end   -- still owed under fake.delay
	end
	for name, value in pairs(old.persist) do c4.persist[name] = value end
	for binding, b in pairs(old.network) do
		local project = b.address
		if b.stored ~= nil then project = b.stored or nil end
		if project ~= nil then
			c4.network[binding] = { address = project, ports = {}, anchor = b.anchor }
		end
	end
	env2._G = env2
	for i, e in ipairs(envs) do
		if e == env then envs[i] = env2 end
	end
	if old.fire_timers_wrapped then wrap_for_pair(env2) end
	local transport = net.transport
	if transport and type(transport.rebind) == "function" then transport:rebind(c4, old) end
	forget_driver_modules()
	register_self(env2)
	rawset(_G, "C4", c4)
	rawset(_G, "Properties", env2.Properties)
	local chunk = assert(loadfile("src/" .. driver .. "/driver.lua"))
	setfenv(chunk, env2)
	chunk()
	if opts.init ~= false then
		local dit = opts.dit or (how == "update" and "DIT_UPDATING" or "DIT_STARTUP")
		as(env2, function()
			if type(env2.OnDriverInit) == "function" then env2.OnDriverInit(dit) end
			if type(env2.OnDriverLateInit) == "function" then env2.OnDriverLateInit(dit) end
		end)
		as(env2, c4.advance, 0)
	end
	return env2, c4
end

-- Project helpers (what the dealer does in Composer) ------------------------

function fake.add_room(id, name, floor_id, floor_name)
	assert(not fake.project.rooms[id], "fake.add_room: room " .. tostring(id) .. " exists")
	local room = { name = name, floor_id = floor_id or DEFAULT_FLOOR_ID,
		floor_name = floor_name or (floor_id and ("Floor " .. tostring(floor_id))) or DEFAULT_FLOOR_NAME }
	fake.project.rooms[id] = room
	return room
end

function fake.rename_room(id, name)
	local room = assert(fake.project.rooms[id], "fake.rename_room: unknown room " .. tostring(id))
	room.name = name
end

-- Composer asks to move the devices out first; the fake insists on it.
function fake.delete_room(id)
	assert(fake.project.rooms[id], "fake.delete_room: unknown room " .. tostring(id))
	for device_id, rec in pairs(fake.project.devices) do
		assert(rec.room_id ~= id, "fake.delete_room: room " .. tostring(id) .. " still holds device " .. tostring(device_id))
	end
	fake.project.rooms[id] = nil
end

-- A light of another driver, as a light_v2 proxy device in a room (the
-- default room unless given), its Light State (variable 1000) "0". Returns
-- its id.
function fake.add_light(name, room_id)
	local id = fake.project.next_proxy_id
	fake.project.next_proxy_id = id + 1
	fake.project.devices[id] = { name = name, room_id = room_id or DEFAULT_ROOM_ID, c4i = "light_v2.c4i",
		driver_name = name, variables = { [1000] = "0" } }
	return id
end

-- The programming of a device's event, as C4:GetCodeItems returns it (#247).
function fake.set_code_items(id, event, items)
	local rec = assert(fake.project.devices[id], "fake.set_code_items: no device " .. tostring(id))
	rec.code_items = rec.code_items or {}
	rec.code_items[event] = items
end

-- A device variable's value as Director would report it: what
-- fake.set_variable set, else "0" for a light_v2 proxy's Light State (1000),
-- else "".
function fake.variable_value(id, var)
	local rec = fake.project.devices[id]
	local vars = rec and rec.variables
	if vars and vars[var] ~= nil then
		return vars[var]
	end
	if rec and rec.c4i == "light_v2.c4i" and var == 1000 then
		return "0"
	end
	return ""
end

-- Change a device variable; every loaded driver watching it hears
-- OnWatchedVariableChanged(id, var, value), with its globals in place.
function fake.set_variable(id, var, value)
	local rec = assert(fake.project.devices[id], "fake.set_variable: unknown device " .. tostring(id))
	rec.variables = rec.variables or {}
	rec.variables[var] = value
	for _, env in ipairs(envs) do
		local c4 = env.C4
		if not c4.removed and c4.listeners and c4.listeners[tostring(id) .. ":" .. tostring(var)]
			and type(env.OnWatchedVariableChanged) == "function" then
			as(env, env.OnWatchedVariableChanged, id, var, value)
		end
	end
end

-- Move a device (by its protocol or proxy id) and its other half to a room.
function fake.move_device(id, room_id)
	assert(fake.project.rooms[room_id], "fake.move_device: unknown room " .. tostring(room_id))
	local protocol_id = protocol_id_of(id)
	local rec = assert(fake.project.devices[protocol_id], "fake.move_device: unknown device " .. tostring(id))
	rec.room_id = room_id
	for _, proxy in ipairs(proxies_of(rec)) do
		fake.project.devices[proxy.id].room_id = room_id
	end
end

-- Delete a device (by its protocol or proxy id) as Composer would; see the
-- file header for the sequence. Returns the removed project entry.
function fake.delete_device(id)
	local protocol_id = protocol_id_of(id)
	local rec = assert(fake.project.devices[protocol_id], "fake.delete_device: unknown device " .. tostring(id))
	local env = env_for(protocol_id)
	if env then
		fake.as(env, function()
			if type(env.OnDriverRemovedFromProject) == "function" then env.OnDriverRemovedFromProject() end
			if type(env.OnDriverDestroyed) == "function" then env.OnDriverDestroyed("DIT_LOADED") end
		end)
		for _, timer in ipairs(env.C4.timers) do timer.active = false end
		drain_outbox(env)
		env.C4.removed = true
	end

	-- Every binding touching the device or its proxy, in every loaded
	-- runtime's table (paired runtimes share one).
	local mine = { [protocol_id] = true }
	for _, proxy in ipairs(proxies_of(rec)) do
		mine[proxy.id] = true
	end
	local seen = {}
	local tables = {}
	for _, e in ipairs(envs) do
		if not seen[e.C4.bindings] then
			seen[e.C4.bindings] = true
			table.insert(tables, e.C4.bindings)
		end
	end
	for _, bindings in ipairs(tables) do
		for i = #bindings, 1, -1 do
			local b = bindings[i]
			if mine[b.provider] or mine[b.consumer] then
				table.remove(bindings, i)
				if mine[b.provider] then
					deliver_binding_changed(env_for(b.consumer), b.consumer_binding, b.class, false,
						b.provider, b.provider_binding)
				else
					deliver_binding_changed(env_for(b.provider), b.provider_binding, b.class, false,
						b.consumer, b.consumer_binding)
				end
			end
		end
	end

	-- a device no runtime ran gives up the UDP ports it held (fake.hold_udp): a 1.0 device's 4352 at the cutover
	if not env then fake.release_udp(protocol_id) end
	remove_device_entry(protocol_id)
	return rec
end

-- Call a driver's CUSTOM_SELECT list function (a global of its env) with
-- its globals in place and return what it returns.
function fake.custom_select(env, fn_name, ...)
	local fn = env[fn_name]
	assert(type(fn) == "function", "fake.custom_select: " .. tostring(fn_name) .. " is not a function of that driver")
	return fake.as(env, fn, ...)
end

-- The proxy device (the id GetBoundConsumerDevices reports) on one of a
-- loaded driver's proxy bindings, e.g. 5001 for a driver's first proxy; the
-- first-declared proxy when no binding is given; nil when there is none.
function fake.proxy_id(env, binding)
	local proxies = proxies_of(fake.project.devices[env.C4.device_id])
	if binding == nil then
		return proxies[1] and proxies[1].id or nil
	end
	for _, proxy in ipairs(proxies) do
		if proxy.binding == tonumber(binding) then
			return proxy.id
		end
	end
	return nil
end

-- A keypad button bound to one of the driver's Button Link connections, as
-- Composer's drag in Connections makes it: the driver is the provider on
-- `link` (200, 300, ...), the keypad (a device this harness does not run, so
-- `keypad_id` is any id) the consumer on `keypad_binding`, class BUTTON_LINK.
-- Only the driver hears of it, OnBindingChanged(link, "BUTTON_LINK", true,
-- keypad_id, keypad_binding), and GetBoundConsumerDevices(driver, link) lists
-- the keypad. Its name for GetDeviceDisplayName is the spec's to give:
-- fake.project.devices[keypad_id] = { name = "Example Keypad", room_id = 7,
-- c4i = "keypad.c4i", driver_name = "Example Keypad" }; without an entry the
-- lookups answer nil (the name) and "Device N" (the bound-device lookups).
function fake.link_keypad(env, link, keypad_id, keypad_binding)
	assert(link ~= nil and keypad_id ~= nil and keypad_binding ~= nil,
		"fake.link_keypad(env, link, keypad_id, keypad_binding)")
	local c4 = env.C4
	table.insert(c4.bindings, { provider = c4.device_id, provider_binding = link, consumer = keypad_id,
		consumer_binding = keypad_binding, class = "BUTTON_LINK" })
	deliver_binding_changed(env, link, "BUTTON_LINK", true, keypad_id, keypad_binding)
end

-- The mirror of link_keypad: the keypad's button disconnected from the link
-- (any of the keypad's bindings when `keypad_binding` is left out). The driver
-- alone hears OnBindingChanged(link, "BUTTON_LINK", false, keypad_id,
-- keypad_binding) once per binding removed; a keypad that was not linked says
-- nothing.
function fake.unlink_keypad(env, link, keypad_id, keypad_binding)
	assert(link ~= nil and keypad_id ~= nil, "fake.unlink_keypad(env, link, keypad_id [, keypad_binding])")
	local c4 = env.C4
	local removed = {}
	for i = #c4.bindings, 1, -1 do
		local b = c4.bindings[i]
		if b.provider == c4.device_id and b.provider_binding == link and b.consumer == keypad_id
				and (keypad_binding == nil or b.consumer_binding == keypad_binding) then
			table.remove(c4.bindings, i)
			table.insert(removed, 1, b)
		end
	end
	for _, b in ipairs(removed) do
		deliver_binding_changed(env, link, b.class, false, b.consumer, b.consumer_binding)
	end
end

-- Data arriving on a network binding the driver connected (C4:NetConnect):
-- the driver's ReceivedFromNetwork(binding, port, data, from), with its own
-- globals in place; `from` is the sender's address, which Director passes
-- from OS 4.0.0 [SDK 32_serial_network_device/_15-ReceivedFromNetwork]. A
-- driver without that entry point hears nothing, as on the controller.
function fake.network_receive(env, binding, port, data, from)
	if type(env.ReceivedFromNetwork) == "function" then
		as(env, env.ReceivedFromNetwork, binding, port, data, from)
	end
end

-- The dealer identifies a network binding's device on Composer's Network tab
-- (a static connection of driver.xml, or a dynamic one): its address (nil
-- takes it away), and optionally the MAC the controller's ARP table then holds
-- for it (C4:GetDeviceMAC: the device-keyed answer, and, once a spec uses
-- fake.arp, the entry for that address). The project file takes the address
-- too. The driver hears OnNetworkBindingChanged(binding, addressed)
-- [API 32_serial_network_device/_28-OnNetworkBindingChanged.md], with its
-- globals in place, as c4.binding_edit_callback says: "once" (the default,
-- inside the call), "none", "false_then_true" (false at once, the address
-- empty until true follows binding_callback_gap_ms later) or fake.late(ms)
-- [assumed: K3a]. fake.delay(ms) makes the callbacks late too.
function fake.identify_network(env, binding, address, mac)
	local c4 = env.C4
	c4.network[binding] = c4.network[binding] or { ports = {} }
	local b = c4.network[binding]
	local old = b.address
	b.address, b.stored, b.transient = address, nil, nil
	b.edit_token = (b.edit_token or 0) + 1   -- an edit in the gap of a false_then_true callback stands
	if old ~= address then c4.arp_changes[binding] = { prev = old, at = c4.now_ms } end
	if addressed(address) then b.anchor = address end
	if mac ~= nil then
		c4.device_macs[binding] = mac
		if arp.used and addressed(address) then fake.arp(address, mac, { cached = true }) end
	end
	raise_binding(c4, env, binding, c4.binding_edit_callback or "once", true)
end

-- The MAC C4:GetDeviceMAC(binding) reports from now on (nil: no ARP entry,
-- API 32_serial_network_device/_7-GetDeviceMAC.md): the device-keyed answer,
-- and, once a spec uses fake.arp, the entry for the binding's current address.
function fake.set_device_mac(env, binding, mac)
	local c4 = env.C4
	c4.device_macs[binding] = mac
	local b = c4.network[binding]
	if arp.used and b and addressed(b.address) then
		if mac == nil then
			fake.arp_flush(b.address)
		else
			fake.arp(b.address, mac, { cached = true })
		end
	end
end

-- The address Composer's Network page shows for a binding: what the project
-- file holds. A driver's write under c4.binding_write = "memory_only" is not
-- in it; nil for none.
function fake.network_page(env, binding)
	local b = env.C4.network[binding]
	if not b then return nil end
	if b.stored == nil then return b.address end
	return b.stored or nil
end

-- Time and messages ----------------------------------------------------------

-- fake.delay(ms): the asynchronous mode of SendToDevice and
-- OnNetworkBindingChanged. A message is delivered ms after it was sent, by
-- fake.run or a fake.pump once the time has come, and a binding callback ms
-- after the change, by the next c4.advance past it. fake.delay() is the older
-- mode again (messages wait for fake.pump, an edit's callback comes inside the
-- call). Only messages and callbacks sent after the call are affected.
function fake.delay(ms)
	assert(ms == nil or ms == false or (type(ms) == "number" and ms >= 0), "fake.delay(ms): milliseconds, 0 or more")
	msgmode.delay = ms or nil
end

-- fake.lose_messages(rule): the SendToDevice messages sent from now on that
-- never arrive, in c4.lost: true (all), a number n (the next n), a
-- function(message) -> true, or { COMMAND = true } (those command names); nil
-- or false stops. [assumed: K8 and AFK1 measure whether messages are lost.]
function fake.lose_messages(rule)
	msgmode.lose, msgmode.lost_n = rule, 0
end

-- fake.drop_empty_params(true): a value that is the empty string is dropped
-- from a message unless the sender passed allowEmpty, so an absent parameter
-- means empty (the SDK's SendToDevice page, which AFK1a checks on the
-- controller). Off by default, as before: values arrive as sent.
function fake.drop_empty_params(on)
	msgmode.drop_empty = on and true or false
end

-- Move time forward `ms` for every loaded runtime together, firing their
-- timers, Director's deliveries and the transport's events in time order, and
-- delivering the SendToDevice messages that fall due on the way (c4.advance
-- does not pump messages, and without fake.delay a message is due as soon as it
-- is sent). The runtimes' clocks move in step; a deleted runtime's clock too, so
-- a message it sent from OnDriverDestroyed still falls due. Errors in a
-- callback reach the spec.
function fake.run(ms)
	assert(type(ms) == "number" and ms >= 0, "fake.run: milliseconds to move forward, 0 or more")
	local left = ms
	for _ = 1, 100000 do
		local step = math.max(left, 0)
		for _, env in ipairs(envs) do
			local c4 = env.C4
			if not c4.removed then
				local d = c4.next_due_in()
				if d and d < step then step = d end
			end
			for _, m in ipairs(c4.outbox) do
				if m.due ~= nil then
					local d = math.max(0, m.due - c4.now_ms)
					if d < step then step = d end
				end
			end
		end
		for _, env in ipairs(envs) do
			if env.C4.removed then
				env.C4.now_ms = env.C4.now_ms + step
			else
				fake.as(env, env.C4.advance, step)
			end
		end
		fake.pump()
		left = left - step
		if left <= 0 then
			local busy = false
			for _, env in ipairs(envs) do
				local c4 = env.C4
				if not c4.removed and c4.next_due_in() == 0 then busy = true end
				for _, m in ipairs(c4.outbox) do
					if m.due == nil or m.due <= c4.now_ms then busy = true end
				end
			end
			if not busy then return end
		end
	end
	error("fake.run: more than 100000 steps; a timer or a message that keeps coming due now?")
end

return fake
