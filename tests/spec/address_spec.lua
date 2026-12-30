-- projector/address.lua with the real finder.lua and address_follow.lua (docs/address-follow-design.md §3 to §7, §12.3,
-- §12.6; docs/v1-design.md §4.22, V34, V46): the record `awol.address`, the dealer's edits (§5.2), the reconcile at
-- every late init (§5.3), the gates G1 to G11, the caps, the offer, Use This Address, the discovery decisions,
-- adoption, following, the undo, the settle primitives and the runtime flags. The controller is a double with the
-- switches of the fake runtime's plan (how a write sticks, whether OnNetworkBindingChanged fires, how GetDeviceMAC
-- tracks a write); identity, power, queue, listener, hub and transport are doubles built from their contracts.
-- Nothing here touches a socket. Placeholders only.
local address = require("projector.address")
local finder = require("projector.finder")
local follower = require("projector.address_follow")
local config = require("projector.config")
local pjlink = require("projector.pjlink")
local fake = require("helpers.fake_c4")

local CONTROLLER = "10.0.2.10"
local HOST, HOST2, HOST3, HOST4 = "10.0.2.160", "10.0.2.161", "10.0.2.162", "10.0.2.170"
local MAC, MAC2, MAC_WIFI = "00:00:5e:00:53:01", "00:00:5e:00:53:02", "00:00:5e:00:53:99"
local T0 = 1764720000

-- The values beta 6 ships when Round 1 passes everything (docs/follow-enable-design.md §4.2 row 1). They are set
-- here, over config.lua, which the coordinator settles from Round 1's results.
local SHIPPED = { ADDRESS_ADOPT = true, ADDRESS_FOLLOW = true, MEASURED_OS = { "3.4.3" } }

-- The values Round 1 measures into config.lua (§4.1: K3a to K3e), at the defaults the cases are written for, pinned
-- here so that a measured value in config.lua (ADOPT_UNDO_CLEARS true, a longer ARP_LAG_MS or EDIT_SETTLE_MS) does
-- not change what a case means; only "config.lua ships §4.2 row 1" reads config.lua as it is.
local MEASURED = { ARP_LAG_MS = 1000, WRITE_READBACK_MS = 2000, EDIT_SETTLE_MS = 2000, REVERT_MS = 0,
	WRITE_SURVIVES = true, ADOPT_UNDO_CLEARS = false }

-- driver.lua's os_measured (AF24): the controller's version, whole or its first three numbers, is in MEASURED_OS. The
-- driver's own spec checks the driver's copy; this one feeds the module's `measured` closure the same answer.
local function os_measured(version, list)
	if type(version) ~= "string" then return false end
	local triple = version:match("^(%d+%.%d+%.%d+)")
	for _, m in ipairs(list or {}) do
		if m == version or m == triple then return true end
	end
	return false
end

local function new_log()
	local log = { lines = {} }
	for _, level in ipairs({ "error", "warn", "info", "debug" }) do
		log[level] = function(fmt, ...)
			local ok, msg = pcall(string.format, fmt, ...)
			log.lines[#log.lines + 1] = level .. ": " .. (ok and msg or tostring(fmt))
		end
	end
	log.always = log.info
	function log.has(text)
		for _, line in ipairs(log.lines) do
			if line:find(text, 1, true) then return true end
		end
		return false
	end
	return log
end

local function deep(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = deep(x) end
	return out
end

local function same(a, b)
	if type(a) ~= type(b) then return false end
	if type(a) ~= "table" then return a == b end
	for k, v in pairs(a) do
		if not same(v, b[k]) then return false end
	end
	for k in pairs(b) do
		if a[k] == nil then return false end
	end
	return true
end

-- The same clock interface over the fake runtime's timers (tests/helpers/fake_c4.lua): the K3 cases run the address
-- module on C4:SetTimer, C4:GetBindingAddress, C4:SetBindingAddress and C4:GetDeviceMAC of the fake.
local function fake_clock(c4)
	local base = c4.now_ms
	local clock = setmetatable({ base = base }, { __index = function(_, k) if k == "ms" then return c4.now_ms end end })
	function clock.now() return c4.now_ms end
	function clock.epoch() return T0 + math.floor((c4.now_ms - base) / 1000) end
	function clock.timer(ms, fn)
		local t = c4:SetTimer(ms < 1 and 1 or ms, fn)
		return { cancel = function() t:Cancel() end }
	end
	function clock.advance(ms) c4.advance(ms) end
	return clock
end

local function new_clock()
	local clock = { ms = 1764720000000, base = 1764720000000, timers = {} }
	function clock.now() return clock.ms end
	function clock.epoch() return T0 + math.floor((clock.ms - clock.base) / 1000) end
	function clock.timer(ms, fn)
		local t = { due = clock.ms + ms, fn = fn, active = true }
		function t:cancel() self.active = false end
		clock.timers[#clock.timers + 1] = t
		return t
	end
	function clock.advance(ms)
		local target = clock.ms + ms
		while true do
			local next_t
			for _, t in ipairs(clock.timers) do
				if t.active and t.due <= target and (not next_t or t.due < next_t.due) then next_t = t end
			end
			if not next_t then break end
			clock.ms = next_t.due
			next_t.active = false
			next_t.fn()
		end
		clock.ms = target
	end
	return clock
end

local LINE_KEY = {}
for name, key in pairs({ CLSS_Q = "clss", SVER_Q = "sver", INF2_Q = "model" }) do LINE_KEY[pjlink.line(name)] = key end
local CMD = { clss = "CLSS", sver = "SVER", model = "INF2" }

-- The world: the clock; the controller (the binding, its callbacks, ARP); the store; identity, power, queue, listener,
-- hub and transport doubles; and the real finder, follower and address module wired through late-bound closures.
local function new_world(opts)
	opts = opts or {}
	local fc4 = opts.fake_c4   -- the fake runtime's C4: the controller, its timers and its ARP table
	local w = {
		clock = fc4 and fake_clock(fc4) or new_clock(), log = new_log(), rows = {}, edits = {}, changes = 0,
		records = {}, hints = {}, id_calls = {},
		searches = {}, puts = 0, switch = opts.switch ~= false, measured = opts.measured ~= false, probe_ev = "silent",
		power_state = "ON", quiet = true, receiving = true, search_result = true, iams = opts.iams or {},
		iams_complete = true,
		devices = opts.devices == nil and { [1201] = {} } or opts.devices, override = opts.override, pj = opts.pj or {},
		vouched = {}, reads = {}, k01_closes = 0, probes = 0, project = opts.project, dropped = 0,
		os_version = opts.os_version,
	}
	-- the flags on, and the values Round 1 measures (docs/follow-enable-design.md §4.1) at today's defaults: the cases
	-- are written against these, whatever config.lua ships; a case that means another value sets it
	local overrides = { ADDRESS_ADOPT = opts.auto ~= false, ADDRESS_FOLLOW = opts.auto ~= false }
	for k, v in pairs(MEASURED) do overrides[k] = v end
	for k, v in pairs(opts.config or {}) do overrides[k] = v end
	w.config = setmetatable(overrides, { __index = config })
	if opts.raw_config then w.config = config end
	-- the store
	local db = {}
	for k, v in pairs(opts.store or {}) do db[k] = deep(v) end
	w.db = db
	w.store = {
		get = function(_, key) return deep(db[key]) end,
		put = function(_, key, value)
			if same(db[key], value) then return false end
			w.puts = w.puts + 1
			db[key] = deep(value)
			return true
		end,
	}
	-- the controller
	local c4 = { addr = opts.address, hosts = opts.hosts or { [HOST] = MAC }, mode = "tracks", write_mode = "sticks",
		sets = {},
		persisted = opts.address }
	w.c4 = c4
	if fc4 then
		function c4.get()
			local v = fc4:GetBindingAddress(6001)
			if v == "" then return nil end
			return v
		end
		function c4.set(value)
			c4.sets[#c4.sets + 1] = { at = fc4.now_ms, value = value }
			fc4:SetBindingAddress(6001, value)
		end
		function c4.arp() return pjlink.mac(fc4:GetDeviceMAC(6001)) end
	else
		function c4.get() return c4.addr end
		function c4.set(value)
			if c4.set_throws then
				c4.throws = (c4.throws or 0) + 1
				error("SetBindingAddress: boom")
			end
			c4.sets[#c4.sets + 1] = { at = w.clock.ms, value = value }
			c4.prev_addr, c4.set_at = c4.addr, w.clock.ms
			local v = value ~= "" and value or nil
			if c4.write_mode == "sticks" then
				c4.addr, c4.persisted = v, v
			elseif c4.write_mode == "memory_only" then
				c4.addr = v
			elseif c4.write_mode == "late" then
				w.clock.timer(c4.late_ms or 1500, function() c4.addr = v end)
			end
		end
		function c4.arp()
			if c4.mode == "tracks" then return c4.hosts[c4.addr] end
			if c4.mode == "nil" then return nil end
			if c4.mode == "constant" then return c4.constant end
		end
		function w.restart()
			c4.addr = c4.persisted
		end
	end
	-- identity
	local idn = { mac_ = opts.mac, verdict_ = opts.verdict or "same", calls = {}, model = nil }
	w.idn = idn
	local function rec(name, ...) idn.calls[#idn.calls + 1] = { name, ... } end
	function idn.mac() return idn.mac_, idn.mac_ and "arp" or nil end
	function idn.adopt(_, mac) rec("adopt", mac) idn.tentative = mac end
	function idn.settle_adopted() rec("settle_adopted") idn.mac_ = idn.tentative end
	function idn.drop_adopted(_, mac) rec("drop_adopted", mac) if idn.tentative == mac then idn.tentative = nil end end
	function idn.reset() rec("reset") idn.verdict_ = "unknown" end
	function idn.check(_, done) rec("check") if done then done(idn.verdict_) end end
	function idn.verdict() return idn.verdict_ end
	function idn.arp_now() return c4.arp() end
	function idn.vouched(_, mac, arp) return w.vouched[mac .. ">" .. arp] == true end
	idn.chosen_log = {}
	function idn.set_chosen(_, flag) idn.chosen = flag idn.chosen_log[#idn.chosen_log + 1] = flag end
	function idn.info() return { model = idn.model } end
	function w.id_names()
		local out = {}
		for _, c in ipairs(idn.calls) do out[#out + 1] = c[1] end
		return out
	end
	-- power, queue, listener, hub, transport
	w.power = {
		hint = function(_, kind, sub) w.hints[#w.hints + 1] = kind .. (sub and (":" .. sub) or "") end,
		state = function() return { observed = w.power_state } end,
		probe_now = function(_, done)
			w.probes = w.probes + 1
			if w.probe_ev == "refused_to_queue" then return false, "not_queued" end
			if w.probe_ev == "never" then return true end
			w.clock.timer(w.probe_delay or 1, function() done(w.probe_ev) end)
			return true
		end,
	}
	-- power_evidence.lua S:note: a result read at the bound address is dropped while address:verified() is false; the
	-- first one taken is the first contact, which starts identity's check (check_identity on first_up) whose verdict
	-- the driver hands to address:sync(). Without a taken contact identity never decides anything.
	function w.contact()
		if not w.ad:verified() then
			w.dropped = w.dropped + 1
			return false
		end
		local arp, ref = c4.arp(), idn.mac_ or idn.tentative
		idn.verdict_ = (ref == nil or arp == nil or arp == ref) and "same" or "mismatch"
		w.reached = w.clock.now()   -- transport:reached_at, before the check
		w.ad:sync()
		return true
	end
	w.queue = { quiet = function() return w.quiet end }
	w.listener = {
		status = function() return { bound = w.receiving, receiving = w.receiving } end,
		search = function(_, owner)
			w.searches[#w.searches + 1] = owner
			return w.search_result, w.search_why
		end,
	}
	w.hub = {
		who = function(_, done)
			w.clock.timer(1, function() done(w.iams, w.iams_complete) end)
		end,
	}
	w.transport = {
		pjlink_at = function(_, host, line, _, done)
			local key = LINE_KEY[line]
			assert(key, "not one of the three standard queries: " .. tostring(line))
			w.reads[#w.reads + 1] = { host = host, key = key }
			local spec = w.pj[host] or {}
			w.pj[host] = spec
			local result = { server = "pjlink", outcome = "replied", host = host }
			if spec.busy then
				result.outcome = "busy"
			elseif spec.refuse then
				result.outcome = "refused"
			elseif spec.password then
				result.outcome = "auth_required"
			else
				local value = spec[key]
				if value == nil then value = ({ clss = "CLASS2", sver = "V1.00.1A.20250506", model = "LTV-3500Pro" })[key] end
				result.reply = { class = "2", cmd = CMD[key], value = value }
			end
			w.clock.timer(1, function() done(result) end)
		end,
		reached_at = function() return w.reached end,
		k01_close = function() w.k01_closes = w.k01_closes + 1 end,
	}
	-- the controller's software (AF24): with `by_version`, measured as driver.lua measures it, from os_version against
	-- the world's MEASURED_OS; otherwise the `measured` switch. ctx.os_version (the start line) is a function of the
	-- world's version, or `os_version_ctx` as given (a text, a function, false for none)
	local function measured()
		if opts.by_version then return os_measured(w.os_version, w.config.MEASURED_OS) end
		return w.measured
	end
	local os_version = function() return w.os_version end
	if opts.os_version_ctx ~= nil then os_version = opts.os_version_ctx or nil end
	-- the three modules under test
	w.fd = finder.new({
		log = w.log, now = w.clock.now, timer = w.clock.timer, config = w.config,
		listener = w.listener, transport = w.transport, hub = w.hub,
		anchor = function() return w.ad:anchor() end, mac = function() return idn.mac_ end,
		override = function() return w.override end, bound = c4.get, id = function() return 1201 end,
	})
	w.fl = follower.new({
		log = w.log, now = w.clock.now, timer = w.clock.timer, config = w.config, set = c4.set,
		address = function() return w.ad end, identity = idn, transport = w.transport, power = w.power, queue = w.queue,
		finder = function() return w.fd end,
	})
	w.ad = address.new({
		log = w.log, now = w.clock.now, epoch = w.clock.epoch, timer = w.clock.timer, config = w.config, store = w.store,
		get = function()
			if w.get_throws then error("GetBindingAddress: boom") end
			return c4.get()
		end,
		identity = function() return idn end, finder = function() return w.fd end,
		follower = function() return w.fl end, queue = w.queue, power = w.power, hub = w.hub, transport = w.transport,
		listener = w.listener, switch = function() return w.switch end, measured = measured, os_version = os_version,
		controller = function() return CONTROLLER end, devices = function() return w.devices end,
		row = function(text) w.rows[#w.rows + 1] = text end,
		on_edit = function(kind) w.edits[#w.edits + 1] = kind end,
		on_change = function(_, record)
			w.changes = w.changes + 1
			if record then w.records[#w.records + 1] = record end
		end,
		project = function() return w.project end,
		my_id = (not opts.no_my_id) and function() return 1201 end or nil,
	})
	if opts.start ~= false then w.ad:start("DIT_STARTUP") end
	return w
end

local function run(w, ms) w.clock.advance(ms) end

-- A world on the fake runtime (the K3 switches of tests/helpers/fake_c4.lua): the controller, its timers and its ARP
-- table are the fake's; `hosts` are the hosts that answer ARP (cached entries, so no traffic is needed to learn them).
local function fake_world(opts)
	opts = opts or {}
	local c4, env = fake.install_c4()
	opts.fake_c4 = c4
	for host, mac in pairs(opts.hosts or {}) do fake.arp(host, mac, { cached = true, ttl_ms = 24 * 3600 * 1000 }) end
	opts.hosts = nil
	if opts.address then fake.identify_network(env, 6001, opts.address) end
	opts.mac = opts.mac or MAC
	opts.store = opts.store or { ["awol.address"] = { ever = true, last_seen = { address = HOST, at = T0 - 60 } } }
	local w = new_world(opts)
	w.fc4, w.env = c4, env
	env.OnNetworkBindingChanged = function() w.ad:edited() end
	return w
end

-- What a restart of Director does to the driver's objects: they are gone, and the next late init builds new ones over
-- the same controller and the same store.
local function restarted(w, opts)
	w.ad:stop()
	w.fl:stop()
	w.fd:stop()
	opts = opts or {}
	opts.fake_c4, opts.store, opts.mac = w.fc4, deep(w.db), opts.mac or MAC
	local again = new_world(opts)
	again.fc4, again.env = w.fc4, w.env
	w.env.OnNetworkBindingChanged = function() again.ad:edited() end
	return again
end

local function stored(w) return w.db["awol.address"] end

local function offered(w)
	local o = w.ad:info().offer
	return o
end

local function record_named(w, what)
	for i = #w.records, 1, -1 do
		if w.records[i].what == what then return w.records[i] end
	end
end

-- An idle device at HOST that knows its projector's MAC, the projector having moved to HOST2.
local function moved_world(opts)
	opts = opts or {}
	opts.address = opts.address or HOST
	opts.mac = opts.mac or MAC
	opts.hosts = opts.hosts or { [HOST2] = MAC }
	opts.store = opts.store or { ["awol.address"] = { ever = true, last_seen = { address = HOST, at = T0 - 60 } } }
	local w = new_world(opts)
	return w
end

local function candidate(w, addr, mac)
	return w.ad:candidate({ address = addr or HOST2, mac = mac or MAC, source = "lkup" })
end

local function followed(w, ms)
	candidate(w)
	run(w, ms or 5000)
end

-- The options of a world with the values beta 6 ships (SHIPPED above), the controller measured as driver.lua does.
local function shipped(opts)
	opts = opts or {}
	local cfg = {}
	for k, v in pairs(SHIPPED) do cfg[k] = v end
	for k, v in pairs(opts.config or {}) do cfg[k] = v end
	opts.config, opts.by_version = cfg, true
	return opts
end

describe("projector.address", function()
	-- docs/follow-enable-design.md §4.2 row 1 (the owner's "Turn it on, then ship", #77): both flags on, MEASURED_OS
	-- { "3.4.3" }. The automatic writes run on the measured software only (AF24, V46); everything else searches, reads
	-- and offers.
	describe("the shipped values: following and finding on, on OS 3.4.3 only (V46, AF24)", function()
		it("follows a moved projector by itself on OS 3.4.3, a version with a build number included", function()
			for _, version in ipairs({ "3.4.3", "3.4.3.12345-res" }) do
				local w = moved_world(shipped({ os_version = version }))
				followed(w)
				assert.equal(HOST2, w.c4.get(), version)
				assert.same({ HOST2 }, { w.c4.sets[1].value }, version)
				assert.is_true(stored(w).wrote.confirmed, version)
				assert.equal("followed", w.records[#w.records].what, version)
				assert.is_true(w.ad:info().measured, version)
			end
		end)

		it("offers a moved projector on OS 3.4.2, and writes nothing by itself (G1)", function()
			local w = moved_world(shipped({ os_version = "3.4.2" }))
			candidate(w)
			run(w, 20000)
			assert.equal(0, #w.c4.sets)
			assert.equal(HOST, w.c4.get())
			assert.equal("build_not_measured", offered(w).why)
			assert.equal(HOST2, offered(w).address)
			assert.is_false(w.ad:info().measured)
			assert.is_true(w.ad:info().follow_on, "the flag is on: the controller's software holds it")
			-- the dealer's click is not gated by the software (AF14)
			assert.is_true(w.ad:use_this(function() end))
			run(w, 6000)
			assert.equal(HOST2, w.c4.get())
		end)

		it("offers on a controller whose version could not be read, or one that only starts like 3.4.3", function()
			-- 3.4.30.1 is the contract's example (§8); .gitleaks.toml allows it as a version string
			for _, version in ipairs({ false, "3.4.30", "3.4.30.1", "3.4.31-res", "4.0.1" }) do
				local w = moved_world(shipped({ os_version = version or nil }))
				candidate(w)
				run(w, 20000)
				assert.equal(0, #w.c4.sets, tostring(version))
				assert.equal("build_not_measured", offered(w).why, tostring(version))
			end
		end)

		it("adopts the one projector that answers on OS 3.4.3, and only offers it on OS 3.4.2 (AF5)", function()
			local w = new_world(shipped({ os_version = "3.4.3", pj = {}, hosts = { [HOST] = MAC } }))
			run(w, 8000)
			assert.same({ "ladder" }, w.searches)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			run(w, 16000)
			assert.equal(HOST, w.c4.get())
			assert.equal("adopted", w.records[#w.records].what)
			local o = new_world(shipped({ os_version = "3.4.2", pj = {}, hosts = { [HOST] = MAC } }))
			run(o, 8000)
			o.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			run(o, 16000)
			assert.equal(0, #o.c4.sets)
			assert.equal("build_not_measured", o.ad:info().discovery.why)
			assert.equal(HOST, o.ad:info().offer.address)
		end)

		-- The one case that reads config.lua as it is (every other one sets the values it means): what Round 1 writes
		-- there for row 1 (§4.1, §4.2). It fails until config.lua carries row 1; if Round 1 ends in another row, the
		-- coordinator changes this case with config.lua (§8).
		it("config.lua ships §4.2 row 1: both flags on, OS 3.4.3 measured, the hub off, and a move is followed", function()
			assert.is_true(config.ADDRESS_FOLLOW)
			assert.is_true(config.ADDRESS_ADOPT)
			assert.same({ "3.4.3" }, config.MEASURED_OS)
			assert.is_false(config.SHARE_UDP)
			assert.is_true(config.ARP_LAG_MS <= 4000, "above 4000 no automatic move runs (AF10 (d))")
			local w = moved_world({ raw_config = true, by_version = true, os_version = "3.4.3.12345-res" })
			followed(w, 15000)
			assert.equal(HOST2, w.c4.get())
			assert.is_true(stored(w).wrote.confirmed, "confirmed by ARP with the measured lag")
		end)

		it("leaves the adoption flag idle on a device with an address: adoption runs only while armed (AF4)", function()
			local w = moved_world(shipped({ os_version = "3.4.3", hosts = { [HOST2] = MAC } }))
			run(w, 200000)
			assert.equal(0, #w.searches, "an addressed device runs no ladder")
			assert.equal("idle", w.ad:info().state)
			assert.is_true(w.ad:info().adopt_on)
		end)
	end)

	describe("late init and the row (AF28)", function()
		it("is armed for a device never addressed, and writes its row `none`", function()
			local w = new_world()
			assert.equal("armed", w.ad:info().state)
			assert.same({ "none" }, w.rows)
			assert.is_nil(stored(w))
		end)

		it("takes the first address it finds on the page as the dealer's: `ever` set, no pending (row 5)", function()
			local w = new_world({ address = HOST })
			assert.equal("idle", w.ad:info().state)
			assert.is_true(stored(w).ever)
			assert.is_nil(stored(w).pending)
			assert.same({ HOST }, w.rows)
		end)

		it("is stopped when the address was cleared after it held one (row 4)", function()
			local w = new_world({ store = { ["awol.address"] = { ever = true } } })
			assert.equal("stopped", w.ad:info().state)
			assert.same({ "none (stopped)" }, w.rows)
			run(w, 3600000)
			assert.equal(0, #w.searches, "a stopped device never searches")
		end)

		it("keeps what it does not know of the record and carries it over (EC T5)", function()
			local w = new_world({ address = HOST, store = { ["awol.address"] = { ever = true, future = { x = 1 } } } })
			w.ad:proven()
			run(w, 1000)
			assert.same({ x = 1 }, stored(w).future)
		end)

		it("reads `ever` and `pending` back from the Projector Address row when the store is empty", function()
			local w = new_world({ address = HOST, project = HOST .. " (not followed)" })
			assert.equal("pending", w.ad:info().state)
			assert.equal(HOST, stored(w).pending.address)
			-- beta 3's words, kept by a project updated in place
			w = new_world({ address = HOST, project = HOST .. " (not moved automatically)" })
			assert.equal("pending", w.ad:info().state)
			assert.equal(HOST, stored(w).pending.address)
			w = new_world({ project = "none (stopped)" })
			assert.equal("stopped", w.ad:info().state)
			w = new_world({ project = "none" })
			assert.equal("armed", w.ad:info().state)
		end)

		it("writes the store only when it changes", function()
			local w = new_world({ address = HOST })
			w.ad:sync()   -- the first answer settles last_seen once
			local n = w.puts
			for _ = 1, 5 do w.ad:sync() end
			run(w, 90000)
			assert.equal(n, w.puts)
		end)
	end)

	describe("a read of the Network page that fails at late init (driver.lua's raw getter: a failed read is unknown)",
		function()
			local pending_record = { ever = true, last_seen = { address = HOST, at = T0 - 60 },
				pending = { address = HOST2, at = T0 - 30 },
				wrote = { address = HOST2, from = HOST, mac = MAC, at = T0 - 90, how = "follow", confirmed = true } }

			local function unread_world(store)
				local w = new_world({ address = HOST2, mac = MAC, hosts = { [HOST2] = MAC }, store = { ["awol.address"] = store },
					start = false })
				w.get_throws = true
				w.ad:start("DIT_STARTUP")
				return w
			end

			it("reconciles nothing, persists nothing, leaves the row alone and searches for nothing", function()
				local w = unread_world(pending_record)
				assert.same(pending_record, stored(w), "rows 3 and 4 would have wiped the pending and the write mark")
				assert.equal(0, w.puts)
				assert.same({}, w.rows, "the row stays as the project kept it")
				assert.equal("stopped", w.ad:state(), "unknown: nothing searches or writes")
				assert.is_true(w.log.has("could not be read"))
				run(w, 3600000 / 60)
				assert.same({}, w.searches)
				assert.same({}, w.c4.sets)
				assert.same({}, w.edits)
				assert.equal(0, w.puts, "still nothing persisted while every read fails")
			end)

			it("takes the first read that answers as a start, never as a dealer's edit", function()
				local w = unread_world(pending_record)
				run(w, 1000)
				w.get_throws = false   -- Director answers again
				run(w, 5000)
				assert.same({}, w.edits, "no dealer did anything: on_edit never ran")
				assert.is_nil(record_named(w, "edit"), "and no record of an edit")
				assert.equal("pending", w.ad:state(), "row 7: the page shows the pending address")
				assert.equal(HOST2, stored(w).pending.address)
				assert.truthy(stored(w).wrote.confirmed)
				assert.equal(HOST2 .. " (not followed)", w.rows[#w.rows])
			end)

			it("an address never held stays armed once the page answers empty, and not before", function()
				local w = new_world({ start = false })
				w.get_throws = true
				w.ad:start("DIT_STARTUP")
				assert.equal("stopped", w.ad:state(), "not armed while the page cannot be read: it would search and adopt")
				run(w, 120000)
				assert.same({}, w.searches)
				w.get_throws = false
				run(w, 31000)
				assert.equal("armed", w.ad:state())
				assert.same({ "none" }, w.rows)
			end)

			it("a notification of the page finishes the start at once", function()
				local w = unread_world(pending_record)
				w.get_throws = false
				w.ad:edited()
				run(w, w.config.EDIT_SETTLE_MS + 10)
				assert.equal("pending", w.ad:state())
				assert.same({}, w.edits)
			end)
		end)

	describe("a dealer's edit (§5.2)", function()
		it("is found by comparing the binding with `known`, after OnNetworkBindingChanged and EDIT_SETTLE_MS", function()
			local w = new_world({ address = HOST, mac = MAC })
			w.c4.addr = HOST3
			w.ad:edited()
			run(w, w.config.EDIT_SETTLE_MS - 100)
			assert.is_nil(stored(w).pending, "not before the settle time")
			run(w, 200)
			assert.equal(HOST3, stored(w).pending.address)
			assert.equal("pending", w.ad:info().state)
			assert.same({ "edit" }, w.edits)
			assert.equal(HOST3 .. " (not followed)", w.rows[#w.rows])
			local r = record_named(w, "edit")
			assert.same({ HOST3, HOST }, { r.address, r.was })
		end)

		it("is found without any callback, by the next compare (every SYNC_MS)", function()
			local w = new_world({ address = HOST })
			w.c4.addr = HOST3
			run(w, w.config.SYNC_MS + 100)
			assert.equal(HOST3, stored(w).pending.address)
			assert.same({ "edit" }, w.edits)
		end)

		it("is found by the compare a write makes just before it writes (§5.4 step 3)", function()
			local w = moved_world()
			w.quiet = false
			candidate(w)
			run(w, 3000)
			w.c4.addr = HOST3   -- typed while the driver waited for a quiet point; no callback
			w.quiet = true
			run(w, 3000)
			assert.equal(0, #w.c4.sets)
			assert.equal(HOST3, stored(w).pending.address)
		end)

		it("is not an edit when the callback fires and the settled read equals `known` (an empty that went back)", function()
			local w = new_world({ address = HOST })
			w.c4.addr = nil
			w.ad:edited()
			run(w, 500)
			w.c4.addr = HOST
			run(w, 2000)
			assert.same({}, w.edits)
			assert.is_nil(stored(w).pending)
		end)

		it("makes an adopted-never-used MAC forgotten, with its own record (AF4)", function()
			local w = new_world({ address = HOST, store = { ["awol.address"] = { ever = true,
				adopted = { address = HOST, mac = MAC, at = T0, proven = false } } } })
			w.c4.addr = HOST3
			w.ad:edited()
			run(w, 2500)
			assert.same({ { "drop_adopted", MAC } }, w.idn.calls)
			assert.is_nil(stored(w).adopted)
			local r = record_named(w, "forgotten")
			assert.same({ HOST3, MAC }, { r.address, r.mac })
			assert.is_nil(record_named(w, "edit"))
		end)

		it("keeps an adopted MAC a command has relied on (AF4, the click that is proven)", function()
			local w = new_world({ address = HOST, store = { ["awol.address"] = { ever = true,
				adopted = { address = HOST, mac = MAC, at = T0, proven = false } } } })
			w.ad:proven()
			w.c4.addr = HOST3
			w.ad:edited()
			run(w, 2500)
			assert.same({}, w.idn.calls)
			assert.is_true(stored(w).adopted.proven)
			assert.is_not_nil(record_named(w, "edit"))
		end)

		it("treats an empty binding as the stop switch when `ever` is set, and as nothing when it is not", function()
			local w = new_world({ address = HOST })
			w.c4.addr = nil
			w.ad:edited()
			run(w, 2500)
			assert.equal("stopped", w.ad:info().state)
			assert.same({ "cleared" }, w.edits)
			assert.same({ "none (stopped)" }, { w.rows[#w.rows] })
			local armed = new_world()
			armed.c4.addr = nil
			armed.ad:edited()
			run(armed, 2500)
			assert.equal("armed", armed.ad:info().state)
			assert.same({}, armed.edits)
		end)

		it("forgets the tentative MAC of a kept failed adoption when another address is typed (AF4, AF12)", function()
			local w = new_world({ hosts = { [HOST] = MAC_WIFI }, pj = {}, verdict = "mismatch" })
			run(w, 8000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			run(w, 30000)
			assert.equal(HOST, w.c4.get(), "kept")
			w.c4.addr = HOST3
			w.ad:edited()
			run(w, 2500)
			assert.same({ "drop_adopted", MAC }, w.idn.calls[#w.idn.calls])
			assert.equal("pending", w.ad:info().state)
		end)

		-- follow-enable G-9 (AF4 (c)): before beta 6 this went back to armed, and the ladder adopted again
		it("stops the device when the dealer clears a kept adoption the driver never confirmed (G-9, AF4 (c))", function()
			local w = new_world({ hosts = { [HOST] = MAC_WIFI }, verdict = "mismatch" })
			run(w, 8000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			run(w, 30000)
			assert.equal(HOST, w.c4.get())
			assert.is_nil(stored(w).ever, "an unconfirmed write never sets `ever`")
			assert.is_false(stored(w).wrote.confirmed)
			w.c4.addr = nil
			w.ad:edited()
			run(w, 2500)
			assert.equal("stopped", w.ad:info().state)
			assert.same({ "cleared" }, w.edits)
			assert.same({ "none (stopped)" }, { w.rows[#w.rows] })
			assert.same({ true }, { stored(w).ever })
			assert.is_nil(stored(w).wrote)
			assert.same({ "drop_adopted", MAC }, w.idn.calls[#w.idn.calls], "the tentative MAC goes with it")
			assert.is_true(w.ad:verified())
			assert.is_false(w.fd:ladder_active())
			local sets = #w.c4.sets
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			w.ad:candidate({ address = HOST, mac = MAC, source = "lkup" })
			run(w, 3600000)
			assert.equal(sets, #w.c4.sets, "a stopped device never writes")
			assert.equal(1, #w.searches, "nor searches")
			-- and it stays stopped across a restart: the record says so
			local again = new_world({ store = { ["awol.address"] = deep(stored(w)) } })
			assert.equal("stopped", again.ad:info().state)
		end)

		it("stops the device when the dealer clears an adoption during its confirmation (G-9)", function()
			local w = new_world({ hosts = { [HOST] = MAC }, pj = {} })
			w.c4.mode = "nil"   -- no ARP entry yet: the confirmation waits
			run(w, 8000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			for _ = 1, 400 do
				run(w, 50)
				if #w.c4.sets == 1 then break end
			end
			assert.equal(HOST, w.c4.get())
			run(w, 3000)   -- past the write's window, inside the confirmation
			assert.is_true(w.ad:settling())
			w.c4.addr = nil
			w.ad:edited()
			run(w, 2500)
			assert.equal("stopped", w.ad:info().state)
			assert.same({ "cleared" }, w.edits)
			run(w, 30000)
			assert.equal(1, #w.c4.sets, "nothing is written after the clear: no undo, no other adoption")
			assert.is_nil(w.c4.get())
			assert.is_false(w.ad:settling())
			assert.is_true(stored(w).ever)
		end)

		it("never undoes a follow over the dealer's clear or edit made late in the confirmation (AF4, AF2)", function()
			for _, typed in ipairs({ false, HOST3 }) do
				local w = moved_world({ hosts = {} })
				w.c4.mode = "nil"   -- ARP never shows the candidate: the follow is undone at CONFIRM_MS
				candidate(w)
				for _ = 1, 400 do
					run(w, 50)
					if #w.c4.sets == 1 then break end
				end
				run(w, w.config.ARP_LAG_MS + 6500)   -- after the last ARP read, before the end of the confirmation
				w.c4.addr = typed or nil
				w.ad:edited()
				run(w, 20000)
				assert.equal(1, #w.c4.sets, "the undo is not written: " .. tostring(typed))
				assert.equal(typed or nil, w.c4.get())
				assert.equal(typed and "pending" or "stopped", w.ad:info().state)
			end
		end)

		it("ends the pre-write steps in flight: a typed address abandons a candidate's write (AF2)", function()
			local w = moved_world()
			candidate(w)
			run(w, 3)    -- the sibling round and the read of the bound address are under way
			w.c4.addr = HOST3
			w.ad:sync()
			run(w, 10000)
			assert.equal(0, #w.c4.sets)
			assert.equal(HOST3, stored(w).pending.address)
		end)
	end)

	describe("pending (AF2, AF28)", function()
		local function pending_world()
			local w = new_world({ address = HOST, mac = MAC })
			w.c4.addr = HOST3
			w.ad:edited()
			run(w, 2500)
			return w
		end

		it("is ended only when the stored projector answers at the typed address (identity: same or learned)", function()
			local w = pending_world()
			w.idn.verdict_ = "unknown"
			run(w, 3600000 * 24)
			assert.equal("pending", w.ad:info().state, "not by time")
			w.idn.verdict_ = "same"
			w.ad:sync()
			assert.equal("idle", w.ad:info().state)
			assert.is_nil(stored(w).pending)
			assert.equal(HOST3, stored(w).last_seen.address)
		end)

		it("survives a restart: the persisted record keeps the address pending", function()
			local w = pending_world()
			local again = new_world({ address = HOST3, mac = MAC, store = { ["awol.address"] = deep(stored(w)) } })
			assert.equal("pending", again.ad:info().state)
			assert.equal(HOST3 .. " (not followed)", again.rows[#again.rows])
		end)

		it("is not ended by typing the old address back (FW6)", function()
			local w = pending_world()
			w.idn.verdict_ = "unknown"
			w.c4.addr = HOST
			w.ad:edited()
			run(w, 2500)
			assert.equal("pending", w.ad:info().state)
			assert.equal(HOST, stored(w).pending.address)
		end)

		it("blocks a follow with an unverified offer naming the typed address (G3)", function()
			local w = pending_world()
			w.c4.hosts[HOST2] = MAC
			candidate(w)
			run(w, 5000)
			assert.equal(0, #w.c4.sets)
			local o = offered(w)
			assert.same({ "pending", HOST2, HOST3 }, { o.why, o.address, o.typed })
			assert.equal(0, #w.reads, "an offer reads nothing")
		end)

		it("is ended by a click on Use This Address", function()
			local w = pending_world()
			w.c4.hosts[HOST2] = MAC
			candidate(w)
			run(w, 100)
			local ok = w.ad:use_this(function() end)
			assert.is_true(ok)
			run(w, 5000)
			assert.is_nil(stored(w).pending)
			assert.equal(HOST2, w.c4.get())
		end)
	end)

	describe("the reconcile at late init (§5.3, first match)", function()
		local function wrote(extra)
			local t = { address = HOST2, from = HOST, mac = MAC, at = T0 - 5, how = "follow", confirmed = false }
			for k, v in pairs(extra or {}) do t[k] = v end
			return t
		end

		it("row 1: a restart mid-follow runs the confirmation now; ARP equal confirms", function()
			local w = new_world({ address = HOST2, mac = MAC, hosts = { [HOST2] = MAC },
				store = { ["awol.address"] = { ever = true, wrote = wrote() } } })
			assert.is_false(w.ad:verified())
			assert.is_true(w.ad:settling())
			run(w, 4000)
			assert.is_true(stored(w).wrote.confirmed)
			assert.is_true(w.ad:verified())
			assert.is_false(w.ad:settling())
			assert.same({ "address:follow" }, w.hints)
		end)

		it("row 1: an unconfirmed adoption gets its tentative MAC back, and ARP decides", function()
			local w = new_world({ address = HOST2, hosts = { [HOST2] = MAC },
				store = { ["awol.address"] = { wrote = wrote({ how = "adopt", from = false }) } } })
			assert.same({ "adopt", MAC }, w.idn.calls[1])
			run(w, 4000)
			assert.is_true(stored(w).ever)
			assert.same({ "adopt", MAC }, w.idn.calls[1])
			assert.is_not_nil(stored(w).adopted)
			assert.is_false(stored(w).adopted.proven)
		end)

		it("row 1: no ARP entry is not a mismatch: the write stays unconfirmed and `ever` is not set", function()
			local w = new_world({ address = HOST2, hosts = {},
				store = { ["awol.address"] = { wrote = wrote({ how = "adopt", from = false }) } } })
			w.c4.mode = "nil"
			run(w, 15000)
			assert.equal(0, #w.c4.sets, "nothing is written back")
			assert.is_nil(stored(w).ever, "an unconfirmed write never sets `ever`")
			assert.is_false(w.ad:verified(), "still unverified: no digest goes there")
			assert.is_false(w.ad:settling(), "but nothing waits on it any longer")
			assert.is_false(stored(w).wrote.confirmed)
		end)

		it("row 1: the write that waited for ARP is confirmed by the first entries the table gets, by ARP alone", function()
			local w = new_world({ address = HOST2, hosts = {},
				store = { ["awol.address"] = { wrote = wrote({ how = "adopt", from = false }) } } })
			w.c4.mode = "nil"
			run(w, 15000)
			w.c4.mode = "tracks"        -- the projector comes up: the controller's table has its entry
			w.c4.hosts[HOST2] = MAC
			run(w, address.UNCONFIRMED_POLL_MS + 4000)
			assert.is_true(stored(w).ever)
			assert.is_true(stored(w).wrote.confirmed)
			assert.is_true(w.ad:verified())
			assert.is_false(w.ad:settling())
			assert.is_not_nil(stored(w).adopted)
			assert.same({ "address" }, w.hints, "an adoption is told to power as a plain address hint")
		end)

		it("row 1: power drops all evidence while the write is unconfirmed, and ARP gets it out (no deadlock)", function()
			-- restart in the middle of a follow, the projector in standby (no ARP entry); Control4 turns it on
			local w = new_world({ address = HOST2, mac = MAC, hosts = {},
				store = { ["awol.address"] = { ever = true, last_seen = { address = HOST, at = T0 - 60 }, wrote = wrote() } } })
			w.c4.mode = "nil"
			run(w, 15000)
			assert.is_false(w.ad:verified())
			w.c4.mode = "tracks"        -- the projector wakes at HOST2: its entry appears in the table
			w.c4.hosts[HOST2] = MAC
			assert.is_false(w.contact(), "power takes nothing from the bound address while it is unverified")
			assert.equal(1, w.dropped)
			run(w, address.UNCONFIRMED_POLL_MS + 4000)   -- no verdict is set by hand: only ARP
			assert.is_true(w.ad:verified())
			assert.same({ "address:follow" }, w.hints)
			assert.is_true(w.contact(), "and takes it once the write is confirmed: identity's check can run")
			assert.equal("same", w.idn.verdict_)
			assert.is_true(stored(w).wrote.confirmed)
			assert.equal(HOST2, stored(w).last_seen.address)
		end)

		it("row 1: an ARP entry of another MAC, when the table finally has one, undoes the write", function()
			local w = new_world({ address = HOST2, mac = MAC, hosts = {},
				store = { ["awol.address"] = { ever = true, wrote = wrote() } } })
			w.c4.mode = "nil"
			run(w, 15000)
			w.c4.mode = "tracks"
			w.c4.hosts[HOST2] = MAC_WIFI
			run(w, address.UNCONFIRMED_POLL_MS + 20000)
			assert.equal(HOST, w.c4.get())
			assert.is_not_nil(record_named(w, "undone"))
			assert.is_true(w.ad:verified())
		end)

		it("row 1: a report's vouch (verdict `same`, no ARP entry equal to the MAC) never confirms it (AF7)", function()
			local w = new_world({ address = HOST2, mac = MAC, hosts = {},
				store = { ["awol.address"] = { ever = true, wrote = wrote() } } })
			w.c4.mode = "nil"
			run(w, 15000)
			w.idn.verdict_ = "same"     -- a forged host reported the stored MAC and identity let it vouch
			w.ad:sync()
			run(w, 60000)
			assert.is_false(w.ad:verified())
			assert.is_false(stored(w).wrote.confirmed)
			w.c4.mode = "constant"      -- the table shows another host's MAC: not the one the write was made for
			w.c4.constant = MAC_WIFI
			w.idn.verdict_ = "same"
			w.ad:sync()
			run(w, address.UNCONFIRMED_POLL_MS + 20000)
			assert.is_false(stored(w).wrote and stored(w).wrote.confirmed or false)
			assert.equal(HOST, w.c4.get(), "undone, not confirmed")
		end)

		it("row 1: a click interrupted by the restart has no ARP confirmation and no undo (AF14)", function()
			local w = new_world({ address = HOST2, mac = MAC, hosts = { [HOST2] = MAC_WIFI },
				store = { ["awol.address"] = { wrote = wrote({ how = "click" }) } } })
			run(w, 30000)
			assert.equal(0, #w.c4.sets)
			assert.equal(0, #w.reads)
			assert.is_true(stored(w).wrote.confirmed)
			assert.is_true(stored(w).ever)
			assert.is_true(w.ad:verified())
			assert.equal(HOST2, w.c4.get(), "a dealer-chosen Wi-Fi address is not undone")
			assert.equal("idle", w.ad:info().state)
		end)

		it("row 1: ARP showing another MAC undoes an interrupted follow", function()
			local w = new_world({ address = HOST2, mac = MAC, hosts = { [HOST2] = MAC_WIFI },
				store = { ["awol.address"] = { ever = true, wrote = wrote() } } })
			run(w, 15000)
			assert.equal(HOST, w.c4.get())
			assert.is_nil(stored(w).wrote)
			assert.is_not_nil(record_named(w, "undone"))
		end)

		it("row 2 (WRITE_SURVIVES false): finds the projector at the written address and writes it again", function()
			local w = new_world({ address = HOST, mac = MAC, hosts = { [HOST2] = MAC }, config = { WRITE_SURVIVES = false },
				store = { ["awol.address"] = { ever = true, wrote = wrote({ confirmed = true }) } } })
			w.probe_ev = "silent"
			run(w, 50)   -- the read of the reverted address, then the one search
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST2 })
			run(w, 15000)
			assert.same({ HOST2 }, { w.c4.sets[1] and w.c4.sets[1].value })
			assert.is_nil(stored(w).follows, "a re-apply is not a follow")
			assert.is_true(#w.searches >= 1)
		end)

		it("row 2 (WRITE_SURVIVES false): the dealer's address stands when the stored projector answers there", function()
			local w = new_world({ address = HOST, mac = MAC, config = { WRITE_SURVIVES = false },
				store = { ["awol.address"] = { ever = true, wrote = wrote({ confirmed = true }) } } })
			w.probe_ev = "answer"
			run(w, 5000)
			assert.equal("pending", w.ad:info().state)
			assert.equal(0, #w.c4.sets)
		end)

		it("row 2 does not apply while WRITE_SURVIVES is true: the reverted address is a dealer edit (row 8)", function()
			local w = new_world({ address = HOST, mac = MAC,
				store = { ["awol.address"] = { ever = true, wrote = wrote({ confirmed = true }) } } })
			assert.equal("pending", w.ad:info().state)
			assert.same({}, w.edits, "no on_edit at late init: nothing to reset yet")
		end)

		it("rows 3 and 4: an empty binding is armed without `ever`, stopped with it (its pending is dropped)", function()
			assert.equal("armed", new_world().ad:info().state)
			local w = new_world({ store = { ["awol.address"] = { ever = true, pending = { address = HOST3, at = T0 } } } })
			assert.equal("stopped", w.ad:info().state)
			assert.is_nil(stored(w).pending)
		end)

		it("rows 6 and 7: the normal case and a continuing pending address change nothing", function()
			local w = new_world({ address = HOST2, mac = MAC, store = { ["awol.address"] = { ever = true,
				wrote = wrote({ confirmed = true }) } } })
			assert.equal("idle", w.ad:info().state)
			local n = w.puts
			assert.equal(0, #w.c4.sets)
			assert.equal(0, #w.edits)
			assert.equal(n, w.puts)
			local p = new_world({ address = HOST3, store = { ["awol.address"] = { ever = true,
				pending = { address = HOST3, at = T0 } } } })
			assert.equal("pending", p.ad:info().state)
		end)

		it("row 8: a pending address the dealer replaced while the driver was down is the pending address now", function()
			local w = new_world({ address = HOST4, store = { ["awol.address"] = { ever = true,
				pending = { address = HOST3, at = T0 - 100 } } } })
			assert.equal("pending", w.ad:info().state)
			assert.equal(HOST4, stored(w).pending.address)
			assert.equal(HOST4 .. " (not followed)", w.rows[#w.rows])
			local l = new_world({ address = HOST, store = { ["awol.address"] = { ever = true,
				pending = { address = HOST3, at = T0 - 100 }, last_seen = { address = HOST, at = T0 - 60 } } } })
			assert.equal(HOST, stored(l).pending.address, "also when the new address is where the projector was last seen")
		end)

		it("row 8: an address nobody explains is the dealer's: pending, `wrote` cleared", function()
			local w = new_world({ address = HOST3, store = { ["awol.address"] = { ever = true,
				wrote = wrote({ confirmed = true }) } } })
			assert.equal("pending", w.ad:info().state)
			assert.is_nil(stored(w).wrote)
		end)
	end)

	describe("the gates (§7.3)", function()
		it("G1: a switch Off makes the candidate an unverified offer, and nothing is read", function()
			local w = moved_world({ switch = false })
			candidate(w)
			run(w, 5000)
			assert.same({ "address_switched_off", HOST2 }, { offered(w).why, offered(w).address })
			assert.equal(0, #w.c4.sets)
			assert.equal(0, #w.reads)
		end)

		-- A Find Projector click whose one answer is `mac` at `addr`.
		local function found(w, addr, mac)
			w.fd:window(function() end, { owner = "click" })
			run(w, 100)
			w.fd:heard({ cmd = "ACKN", mac = mac or MAC, ip = addr })
			run(w, 10000)
		end

		it("#94: the standing compare with a verdict older than the offer keeps it; an answer there ends it", function()
			local w = moved_world({ switch = false })
			w.contact()   -- "same", and it stands until the silence is confirmed
			run(w, 1000)
			candidate(w)
			run(w, w.config.SYNC_MS + 1000)
			assert.equal("address_switched_off", offered(w).why)
			assert.equal(HOST2, w.ad:moved_to())
			w.c4.hosts[HOST] = MAC
			w.contact()
			assert.is_nil(offered(w))
			assert.is_true(w.log.has("is gone: the projector answers at " .. HOST))
		end)

		it("#94: another device that answers at the bound address does not end the offer", function()
			local w = moved_world({ switch = false, hosts = { [HOST] = MAC2 } })
			candidate(w)
			run(w, 1000)
			w.contact()
			assert.equal("address_switched_off", offered(w).why)
		end)

		it("#94: an offer that ends by OFFER_MS, an edit or a clear says so", function()
			for text, act in pairs({
				["older than OFFER_MS"] = function(w) run(w, w.config.OFFER_MS + 1) w.ad:info() end,
				["the address changed to " .. HOST3] = function(w) w.c4.addr = HOST3 w.ad:sync() end,
				["the address was cleared"] = function(w) w.c4.addr = nil w.ad:sync() end,
			}) do
				local w = moved_world({ switch = false })
				candidate(w)
				act(w)
				assert.is_nil(offered(w), text)
				assert.is_true(w.log.has("is gone: " .. text), text)
			end
		end)

		it("#94, #102: a newer finder offer of the same address does not hide the held one and its reason", function()
			local w = moved_world({ switch = false })
			candidate(w)
			run(w, 5000)
			found(w, HOST2)
			assert.equal("this", w.fd:offer().class)
			assert.equal("address_switched_off", offered(w).why)
			assert.equal(HOST2, w.ad:moved_to())
		end)

		it("#102: a newer finder offer of another unit does not hide the held one", function()
			local w = moved_world({ switch = false })
			candidate(w)
			run(w, 5000)
			found(w, HOST3, MAC2)
			assert.equal("other_unit", w.fd:offer().class)
			assert.same({ HOST2, "address_switched_off" }, { offered(w).address, offered(w).why })
			assert.equal(HOST2, w.ad:moved_to())
		end)

		it("#102: a newer finder offer of this projector at a third address wins, and is a move", function()
			local w = moved_world({ switch = false })
			candidate(w, HOST3)
			run(w, 5000)
			found(w, HOST2)
			assert.equal(HOST2, offered(w).address)
			assert.equal(HOST2, w.ad:moved_to())
		end)

		it("#102: a finder offer of this projector is no move any more once the bound address answered", function()
			local w = moved_world({ switch = false })
			found(w, HOST2)
			assert.equal(HOST2, w.ad:moved_to())
			w.c4.hosts[HOST] = MAC
			w.contact()
			assert.is_nil(w.ad:moved_to(), "a later silence is an Off")
			assert.is_true(w.log.has("(found) is gone: the projector answers at " .. HOST))
		end)

		it("#102: a dealer's edit or clear ends the finder's offer too", function()
			for _, to in ipairs({ HOST3, false }) do
				local w = moved_world({ switch = false })
				found(w, HOST2)
				assert.equal(HOST2, w.ad:moved_to())
				w.c4.addr = to or nil
				w.ad:sync()
				assert.is_nil(offered(w))
				assert.is_nil(w.ad:moved_to())
			end
		end)

		it("#102: a follow ends a finder offer that names the address it left", function()
			local w = moved_world()
			w.power_state = "ON"
			w.probe_ev = "answer"   -- found at HOST3 while the bound address answers: not followed
			found(w, HOST3)
			assert.equal(HOST3, w.ad:moved_to())
			w.probe_ev = "silent"
			followed(w, 15000)
			assert.equal(HOST2, w.c4.get())
			assert.is_nil(w.ad:moved_to())
		end)

		it("#102: this projector found at the bound address is not a move", function()
			local w = moved_world({ switch = false, hosts = { [HOST] = MAC } })
			found(w, HOST)
			assert.is_nil(w.ad:moved_to())
		end)

		it("G1: a controller build K3 did not measure, or flags off, say `build_not_measured`", function()
			local w = moved_world({ measured = false })
			candidate(w)
			assert.equal("build_not_measured", offered(w).why)
			w = moved_world({ auto = false })
			candidate(w)
			assert.equal("build_not_measured", offered(w).why)
			w = moved_world({ config = { ARP_LAG_MS = 5000 } })
			candidate(w)
			assert.equal("build_not_measured", offered(w).why, "a lag above 4000 ms is outcome (d): no automatic move")
		end)

		it("G2: a candidate that does not carry the MAC in use is nothing to follow", function()
			local w = moved_world()
			candidate(w, HOST2, MAC2)
			run(w, 5000)
			assert.equal(0, #w.c4.sets)
			assert.is_nil(offered(w))
			local none = moved_world({ mac = false })
			none.idn.mac_ = nil
			candidate(none)
			assert.equal(0, #none.c4.sets)
		end)

		it("G3: a stopped device is silent: clearing the address is never undone by automation (AF4)", function()
			-- a stopped device has no address (known is nil), so G4's ipv4(nil) stops it as well: the two gates cannot be
			-- told apart from outside, and both stay as defense in depth
			local w = new_world({ mac = MAC, hosts = { [HOST2] = MAC }, store = { ["awol.address"] = { ever = true } } })
			candidate(w)
			run(w, 5000)
			assert.equal(0, #w.c4.sets)
			assert.is_nil(offered(w))
			assert.equal(0, w.probes)
			assert.is_false(w.ad:gates({ address = HOST2, mac = MAC }))
		end)

		it("G4: a hostname on the Network page is never replaced by a number (FW28)", function()
			local w = moved_world({ address = "projector.example" })
			candidate(w)
			run(w, 5000)
			assert.equal(0, #w.c4.sets)
			assert.equal("projector.example", w.c4.get())
		end)

		it("G4: a hostname the projector was last seen at is idle, and a candidate is silence: no write, no offer", function()
			-- the record explains the page (row 8's last_seen), so the device is idle and G3 does not stop it: G4 does
			local w = moved_world({ address = "projector.example", store = { ["awol.address"] = { ever = true,
				last_seen = { address = "projector.example", at = T0 - 60 } } } })
			assert.equal("idle", w.ad:info().state)
			candidate(w)
			run(w, 5000)
			assert.equal(0, #w.c4.sets)
			assert.is_nil(offered(w), "nothing to follow is silence, not an offer")
			assert.equal(0, w.probes)
			assert.equal("projector.example", w.c4.get())
		end)

		it("G5: the candidate equal to the bound address is nothing", function()
			local w = moved_world()
			candidate(w, HOST, MAC)
			run(w, 5000)
			assert.equal(0, w.probes)
			assert.equal(0, #w.c4.sets)
		end)

		it("G6: a private address outside the anchor's /24 is an offer; a public one is silence (AF20)", function()
			local w = moved_world()
			candidate(w, "10.0.9.5", MAC)
			assert.same({ "outside", "10.0.9.5" }, { offered(w).why, offered(w).address })
			local p = moved_world()
			candidate(p, "8.8.8.8", MAC)
			assert.is_nil(offered(p))
			assert.equal(0, #p.c4.sets)
		end)

		it("G7: an address a sibling holds is not taken, and the Attention data names the device (AF3, FW9)", function()
			local w = moved_world({ iams = { { from = 1204, address = HOST2, mac = MAC2, verdict = "same" } } })
			candidate(w)
			run(w, 5000)
			assert.equal(0, #w.c4.sets)
			assert.same({ HOST2, 1204 }, { w.ad:info().refused.address, w.ad:info().refused.device })
		end)

		it("G7: a sibling at a wrong address holds nothing (MD8); an unknown round is skipped, ARP stands", function()
			local w = moved_world({ iams = { { from = 1204, address = HOST2, mac = MAC2, verdict = "mismatch" } } })
			followed(w)
			assert.equal(HOST2, w.c4.get())
			local u = moved_world({ iams = { { from = 1204, address = HOST2, mac = MAC2, verdict = "same" } } })
			u.iams_complete = false
			u.iams = {}
			followed(u)
			assert.equal(HOST2, u.c4.get(), "silent siblings do not stop a follow (MD5)")
			assert.is_true(u.log.has("siblings could not be asked"))
		end)

		it("G8: the caps hold a fourth follow in an hour as an offer, `flapping`", function()
			local w = moved_world({ store = { ["awol.address"] = { ever = true,
				follows = { T0 - 100, T0 - 50, T0 - 10 } } } })
			candidate(w)
			run(w, 5000)
			assert.equal(0, #w.c4.sets)
			assert.equal("flapping", offered(w).why)
			assert.equal(0, w.ad:info().follows_left)
			assert.equal(T0 - 100 + 3600, w.ad:info().flapping_until)
		end)

		it("G9: a rejected candidate is silence until REJECT_MS passes", function()
			local w = moved_world()
			w.fd:reject(HOST2, MAC)
			candidate(w)
			run(w, 5000)
			assert.equal(0, #w.c4.sets)
			run(w, w.config.REJECT_MS + 1000)
			candidate(w)
			run(w, 5000)
			assert.equal(HOST2, w.c4.get())
		end)

		it("G9: a candidate that answered from another interface waits for another address (DS18)", function()
			local w = moved_world({ hosts = { [HOST2] = MAC_WIFI, [HOST3] = MAC } })
			candidate(w)
			run(w, 20000)
			assert.equal(2, #w.c4.sets, "written, then undone")
			local hints = #w.hints
			run(w, w.config.REJECT_MS + 1000)
			candidate(w)
			run(w, 20000)
			assert.equal(2, #w.c4.sets, "not again, however long it has been")
			assert.equal(hints, #w.hints, "and the power machine is not reset by a try that did not happen")
			assert.equal("wifi", offered(w).why, "the offer stands while it keeps announcing itself")
			candidate(w, HOST3, MAC)
			run(w, 20000)
			assert.equal(HOST3, w.c4.get(), "another address is another candidate")
		end)

		it("G9: nor is an adoption candidate that answered from another interface (DS18)", function()
			local w = new_world({ pj = {}, hosts = { [HOST] = MAC_WIFI }, config = { ADOPT_UNDO_CLEARS = true } })
			run(w, 8000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			run(w, 25000)
			assert.equal(2, #w.c4.sets, "written, then cleared")
			w.fd:ladder_stop()
			run(w, w.config.REJECT_MS + 1000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			w.fd:evaluate(function() end)
			run(w, 5000)
			w.ad:discover_round(w.fd:list())
			run(w, 25000)
			assert.equal(2, #w.c4.sets)
		end)

		it("G11: a bound address that still answers as the stored projector discards the candidate", function()
			for _, ev in ipairs({ "answer", "up", "none" }) do
				local w = moved_world()
				w.probe_ev = ev
				candidate(w)
				run(w, 5000)
				assert.equal(0, #w.c4.sets, ev)
				assert.equal(1, w.probes, ev)
				assert.is_true(w.log.has("still answers"), ev)
			end
		end)

		it("G11: a read that ends silent or refused lets the follow go on", function()
			for _, ev in ipairs({ "silent", "refused" }) do
				local w = moved_world()
				w.probe_ev = ev
				followed(w)
				assert.equal(HOST2, w.c4.get(), ev)
			end
		end)

		it("G11: an answer from another host at the bound address (a mismatch) lets it go on", function()
			local w = moved_world({ verdict = "unknown" })
			w.probe_ev = "answer"
			w.idn.verdict = function() return w.probes > 0 and "mismatch" or "unknown" end
			followed(w)
			assert.equal(HOST2, w.c4.get())
		end)

		it("G11: silence already confirmed, or a mismatch hold already standing, needs no read", function()
			local w = moved_world()
			w.power_state = "UNREACHABLE"
			followed(w)
			assert.equal(0, w.probes)
			assert.equal(HOST2, w.c4.get())
			local m = moved_world({ verdict = "mismatch" })
			followed(m)
			assert.equal(0, m.probes)
			assert.equal(HOST2, m.c4.get())
		end)

		it("G11: a read that could not be queued drops the candidate at once, never moves a working address", function()
			local w = moved_world()
			w.probe_ev = "refused_to_queue"
			candidate(w)
			run(w, 3000)
			assert.equal(0, #w.c4.sets)
			assert.is_false(w.ad:settling())
		end)

		it("G11: a candidate waiting on the read is kept CANDIDATE_KEEP_MS and then dropped", function()
			local w = moved_world()
			w.probe_ev = "never"
			candidate(w)
			run(w, w.config.CANDIDATE_KEEP_MS - 1000)
			assert.is_true(w.ad:settling(), "held while the read is awaited")
			run(w, 2000)
			assert.is_false(w.ad:settling())
			assert.equal(0, #w.c4.sets)
		end)

		it("lets the first confirmed candidate win and drops the others heard meanwhile (FW13)", function()
			local w = moved_world({ hosts = { [HOST2] = MAC, [HOST3] = MAC } })
			candidate(w, HOST2, MAC)
			candidate(w, HOST3, MAC)
			run(w, 20000)
			assert.equal(HOST2, w.c4.get())
			assert.equal(1, #w.c4.sets)
			assert.equal(1, #stored(w).follows)
		end)

		it("takes one candidate at a time, in the order heard, at most CANDIDATES_MAX", function()
			local w = moved_world({ hosts = { [HOST2] = MAC, [HOST3] = MAC, [HOST4] = MAC, ["10.0.2.171"] = MAC } })
			for _, h in ipairs({ HOST2, HOST3, HOST4, "10.0.2.171" }) do candidate(w, h, MAC) end
			run(w, 200)
			assert.is_true(#w.ad.queue <= w.config.CANDIDATES_MAX)
			assert.is_false(candidate(w, HOST2, MAC), "the same candidate is not queued twice")
		end)
	end)

	describe("a follow (§7.5, AF26, AF27)", function()
		-- K3a: the driver's own write may raise OnNetworkBindingChanged false then true, the page empty for an instant;
		-- the driver's identity:reset() in the write runs address:sync() at that instant (driver.lua on_identity)
		it("an empty page inside the write's window is not applied yet: it is no clear (CT11, CT12)", function()
			local w = moved_world()
			candidate(w)
			for _ = 1, 100 do
				if #w.c4.sets > 0 then break end
				run(w, 100)
			end
			assert.equal(1, #w.c4.sets, "set-up: the follow wrote")
			w.c4.addr = nil   -- the transient empty page
			w.ad:sync()
			assert.same({}, w.edits, "no clear: v1's handler never ran")
			assert.equal(HOST2, w.ad:info().address, "what the driver wrote is still what it knows")
			assert.equal("idle", w.ad:state())
			w.c4.addr = HOST2   -- the page is back
			w.ad:sync()
			run(w, 10000)
			assert.same({}, w.edits)
			assert.is_nil(record_named(w, "edit"))
			assert.truthy(record_named(w, "followed"))
			assert.is_true(stored(w).wrote.confirmed)
			assert.is_nil(stored(w).pending)
		end)

		it("the same empty page after the follow is over is a dealer's clear", function()
			local w = moved_world()
			candidate(w)
			run(w, 10000)
			assert.truthy(record_named(w, "followed"))
			w.c4.addr = nil
			w.ad:sync()
			assert.same({ "cleared" }, w.edits)
			assert.equal("stopped", w.ad:state())
		end)

		it("writes the new address after the reads, confirms by ARP, counts the follow, tells power last", function()
			local w = moved_world()
			candidate(w)
			run(w, 100)
			assert.is_true(w.ad:settling(), "from the moment a candidate has passed its gates")
			run(w, 4900)
			assert.equal(HOST2, w.c4.get())
			assert.equal(1, #w.c4.sets)
			assert.equal(3, #w.reads, "CLSS ?, SVER ?, INF2 ? and nothing else")
			assert.is_true(stored(w).wrote.confirmed)
			assert.same({ "follow", HOST, MAC }, { stored(w).wrote.how, stored(w).wrote.from, stored(w).wrote.mac })
			assert.equal(1, #stored(w).follows)
			assert.equal(HOST2, stored(w).last_seen.address)
			assert.is_true(stored(w).ever)
			assert.same({ "address:follow" }, w.hints)
			assert.same({ "reset", "reset" }, w.id_names(), "identity starts again with the write and again at the confirmation")
			assert.equal(1, w.k01_closes)
			assert.is_false(w.ad:settling())
			assert.is_true(w.ad:verified())
			local r = record_named(w, "followed")
			assert.same({ HOST2, HOST, MAC }, { r.address, r.was, r.mac })
			assert.equal(HOST2, w.rows[#w.rows])
			assert.same({}, w.edits, "the driver's own write is not an edit (CT12)")
			assert.equal("idle", w.ad:info().state)
			assert.is_nil(offered(w))
		end)

		it("is unverified from the write to the confirmation: no digest may go to the bound address (AF21)", function()
			local w = moved_world()
			candidate(w)
			local seen = {}
			for _ = 1, 50 do
				run(w, 100)
				seen[#seen + 1] = { w.ad:verified(), #w.c4.sets }
			end
			local unverified_after_write = false
			for _, s in ipairs(seen) do
				if s[2] == 1 and not s[1] then unverified_after_write = true end
				if s[2] == 0 then assert.is_true(s[1], "nothing is unverified before the write") end
			end
			assert.is_true(unverified_after_write)
			assert.is_true(w.ad:verified())
		end)

		it("is not an edit when the callback fires for the driver's own write, early, late or never (CT12)", function()
			local w = moved_world()
			candidate(w)
			run(w, 1500)
			w.ad:edited()   -- a callback in the middle of the confirmation
			run(w, 3500)
			w.ad:edited()   -- and a late one
			run(w, 3000)
			assert.same({}, w.edits)
			assert.equal(HOST2, w.c4.get())
			assert.is_nil(stored(w).pending)
		end)

		it("holds what waits on `when_settled` until the follow has ended, exactly once (AF26)", function()
			local w = moved_world()
			local n = 0
			w.ad:when_settled(function() n = n + 1 end)
			assert.equal(1, n, "at once when nothing settles")
			candidate(w)
			run(w, 100)
			w.ad:when_settled(function() n = n + 1 end)
			assert.equal(1, n)
			run(w, 1500)
			assert.equal(1, n)
			run(w, 4000)
			assert.equal(2, n)
			run(w, 60000)
			assert.equal(2, n)
		end)

		it("releases a waiter after SETTLE_MAX_MS when the follow takes longer", function()
			local w = moved_world()
			w.probe_ev = "never"
			local n = 0
			candidate(w)
			run(w, 10)
			w.ad:when_settled(function() n = n + 1 end)
			run(w, w.config.SETTLE_MAX_MS - 1000)
			assert.equal(0, n)
			run(w, 2000)
			assert.equal(1, n)
			run(w, w.config.CANDIDATE_KEEP_MS)
			assert.equal(1, n, "and not again when the follow does end")
		end)

		it("undoes a follow the ARP table does not show, writes the old address back and rejects the candidate", function()
			local w = moved_world({ hosts = { [HOST2] = MAC_WIFI } })
			candidate(w)
			run(w, 20000)
			assert.equal(HOST, w.c4.get())
			assert.same({ HOST2, HOST }, { w.c4.sets[1].value, w.c4.sets[2].value })
			assert.is_nil(stored(w).wrote)
			assert.is_nil(stored(w).follows, "an undone follow is not counted")
			assert.is_true(w.fd:rejected(HOST2, MAC))
			local f = w.ad:info().follow_failed
			assert.same({ HOST2, MAC_WIFI }, { f.address, f.seen })
			assert.equal("wifi", offered(w).why, "a Wi-Fi interface answers: only an offer (DS18)")
			assert.same({ "address:follow" }, w.hints)
			local r = record_named(w, "undone")
			assert.same({ HOST2, HOST }, { r.address, r.was })
			assert.is_true(w.ad:verified())
			assert.is_false(w.ad:settling())
			assert.equal("idle", w.ad:info().state)
		end)

		it("does not offer a candidate whose address has no ARP entry at all, but says why it failed", function()
			local w = moved_world({ hosts = {} })
			w.c4.mode = "nil"
			candidate(w)
			run(w, 20000)
			assert.equal(HOST, w.c4.get())
			assert.is_nil(offered(w))
			assert.is_nil(w.ad:info().follow_failed.seen)
		end)

		it("gives way to an edit made during the confirmation (AF2)", function()
			local w = moved_world()
			candidate(w)
			run(w, 1500)
			w.c4.addr = HOST3
			run(w, 15000)
			assert.equal(HOST3, w.c4.get())
			assert.equal(1, #w.c4.sets)
			assert.equal(HOST3, stored(w).pending.address)
			assert.is_nil(stored(w).follows)
			assert.is_true(w.ad:verified())
		end)

		it("does not follow while pending, stopped or a hostname, and never a second time within one confirmation", function()
			local w = moved_world()
			candidate(w)
			run(w, 100)
			assert.is_false(candidate(w, HOST2, MAC), "the same candidate is already in the pipeline")
		end)
	end)

	describe("the triggers (§7.1)", function()
		it("T2: two searches in a wake window, at 30 s and 100 s, ended by wake_ended", function()
			local w = moved_world()
			w.ad:wake_started()
			run(w, 29000)
			assert.equal(0, #w.searches)
			run(w, 2000)
			assert.same({ "wake" }, w.searches)
			run(w, 80000)
			assert.same({ "wake", "wake" }, w.searches)
			local e = moved_world()
			e.ad:wake_started()
			run(e, 10000)
			e.ad:wake_ended()
			run(e, 200000)
			assert.equal(0, #e.searches)
		end)

		it("T3: the first silent contact searches at once, and settling holds until the follow has landed (AF27)", function()
			local w = moved_world()
			assert.is_true(w.ad:outage("outage"))
			assert.same({ "outage" }, w.searches)
			assert.is_true(w.ad:settling())
			local n = 0
			w.ad:when_settled(function() n = n + 1 end)
			run(w, 50)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST2 })
			run(w, 5200)
			assert.equal(0, n, "the window has ended, the candidate is in the pipeline: still settling")
			run(w, 5000)
			assert.equal(HOST2, w.c4.get())
			assert.equal(1, n)
		end)

		it("T3: nothing found (a projector really in standby) ends the settling at the window's end", function()
			local w = moved_world()
			local n = 0
			w.ad:outage("outage")
			w.ad:when_settled(function() n = n + 1 end)
			run(w, w.config.SEARCH_WINDOW_MS - 100)
			assert.equal(0, n)
			run(w, 300)
			assert.equal(1, n)
			assert.equal(0, #w.c4.sets)
		end)

		it("T3 and T5: no search without a MAC in use, a listener or the switch, nor while pending or stopped", function()
			local a = moved_world({ switch = false })
			assert.is_false(a.ad:outage("outage"))
			local b = moved_world()
			b.receiving = false
			assert.is_false(b.ad:outage("start"))
			local c = moved_world()
			c.idn.mac_ = nil
			assert.is_false(c.ad:outage("outage"))
			local d = new_world({ address = HOST, mac = MAC, store = { ["awol.address"] = { ever = true,
				pending = { address = HOST, at = T0 } } } })
			assert.is_false(d.ad:outage("outage"))
			local e = new_world({ mac = MAC, store = { ["awol.address"] = { ever = true } } })
			assert.is_false(e.ad:outage("outage"))
			assert.equal(0, #a.searches + #b.searches + #c.searches + #d.searches + #e.searches)
		end)

		it("T3: refuses when the listener's gap or hourly cap says so, and does not hold anything", function()
			local w = moved_world()
			w.search_result, w.search_why = false, "gap"
			assert.is_false(w.ad:outage("outage"))
			assert.is_false(w.ad:settling())
			run(w, 100)
			assert.is_false(w.ad:settling())
			assert.equal(0, #w.c4.sets)
		end)

		it("T4: one search per held episode of an identity mismatch", function()
			local w = moved_world({ verdict = "mismatch" })
			assert.is_true(w.ad:mismatch())
			assert.is_false(w.ad:mismatch(), "once per episode")
			run(w, 70000)
			assert.equal(1, #w.searches)
			w.idn.verdict_ = "same"
			w.ad:sync()
			assert.is_true(w.ad:mismatch(), "a new episode may search again")
		end)

		it("T1: a datagram carrying the MAC in use from another address is a candidate; another MAC is nothing", function()
			local w = moved_world()
			assert.is_true(candidate(w))
			assert.is_false(candidate(w, HOST3, MAC2))
			assert.is_false(w.ad:candidate({ address = HOST2, mac = "nope" }))
			assert.is_false(w.ad:candidate("text"))
		end)

		it("takes the replies as T1 candidates while the window is open, keeps them in the list, follows once", function()
			local w = moved_world()
			assert.is_true(w.ad:outage("outage"))
			run(w, 50)
			assert.is_true(w.ad:candidate({ address = HOST2, mac = MAC, source = "ackn" }))
			assert.equal(1, #w.fd:list(true), "the window's end walks it once more: consider() takes it once")
			run(w, 15000)
			assert.equal(HOST2, w.c4.get())
			assert.equal(1, #w.c4.sets)
			assert.equal(1, #stored(w).follows)
		end)

		it("takes identity's positional on_candidate(ip, mac, source) as well as a table", function()
			local w = moved_world()
			assert.is_true(w.ad:candidate(HOST2, MAC, "ackn"))
			run(w, 6000)
			assert.equal(HOST2, w.c4.get())
			assert.is_false(w.ad:candidate("10.0.2.9", "nope", "ackn"))
		end)

		it("takes a search's candidates in the order heard, only those carrying the MAC in use", function()
			local w = moved_world({ hosts = { [HOST2] = MAC } })
			w.ad:outage("outage")
			w.fd:heard({ cmd = "ACKN", mac = MAC2, ip = HOST3 })
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST2 })
			run(w, 15000)
			assert.equal(HOST2, w.c4.get())
			assert.equal(1, #w.c4.sets)
		end)
	end)

	describe("the caps (AF11)", function()
		local function follow_to(w, host)
			w.c4.hosts[host] = MAC
			candidate(w, host, MAC)
			run(w, 6000)
		end

		it("allows three follows an hour, then offers the fourth as `flapping` until the guard clears", function()
			local w = moved_world({ store = { ["awol.address"] = { ever = true } } })
			w.c4.hosts[HOST] = nil
			local hosts = { HOST2, HOST3, HOST4, "10.0.2.171" }
			for i = 1, 3 do
				follow_to(w, hosts[i])
				assert.equal(hosts[i], w.c4.get(), "follow " .. i)
				run(w, 1000)
			end
			assert.equal(0, w.ad:info().follows_left)
			follow_to(w, hosts[4])
			assert.equal(hosts[3], w.c4.get())
			assert.equal("flapping", offered(w).why)
			run(w, 3600000)
			assert.is_true(w.ad:info().follows_left > 0)
			follow_to(w, hosts[4])
			assert.equal(hosts[4], w.c4.get())
		end)

		it("stops at six in a day however the hours fall", function()
			local follows = {}
			for i = 1, 6 do follows[i] = T0 - 3700 * i end
			local w = moved_world({ store = { ["awol.address"] = { ever = true, follows = follows } } })
			assert.equal(0, w.ad:info().follows_left)
			assert.equal(T0 - 3700 * 6 + 86400, w.ad:info().flapping_until)
			candidate(w)
			run(w, 5000)
			assert.equal(0, #w.c4.sets)
			assert.equal("flapping", offered(w).why)
		end)

		it("lets a click on Use This Address through the guard", function()
			local w = moved_world({ store = { ["awol.address"] = { ever = true,
				follows = { T0 - 100, T0 - 50, T0 - 10 } } } })
			candidate(w)
			run(w, 100)
			assert.equal("flapping", offered(w).why)
			assert.is_true(w.ad:use_this(function() end))
			run(w, 5000)
			assert.equal(HOST2, w.c4.get())
		end)

		it("counts an entry exactly an hour old as outside the hour, and one a second younger as inside (AF11)", function()
			local older = moved_world({ store = { ["awol.address"] = { ever = true,
				follows = { T0 - 3600, T0 - 100, T0 - 50 } } } })
			assert.equal(1, older.ad:info().follows_left)
			local younger = moved_world({ store = { ["awol.address"] = { ever = true,
				follows = { T0 - 3599, T0 - 100, T0 - 50 } } } })
			assert.equal(0, younger.ad:info().follows_left)
		end)

		it("counts an entry exactly a day old as outside the day, and one a second younger as inside (AF11)", function()
			local function left(oldest)
				local w = moved_world({ store = { ["awol.address"] = { ever = true,
					follows = { oldest, T0 - 7000, T0 - 6000, T0 - 5000, T0 - 4000, T0 - 3700 } } } })
				return w.ad:info().follows_left, #stored(w).follows
			end
			assert.same({ 1, 5 }, { left(T0 - 86400) }, "dropped from the record as well")
			assert.same({ 0, 6 }, { left(T0 - 86399) })
		end)

		it("counts a future entry as inside the window (a clock set back, FM14)", function()
			local w = moved_world({ store = { ["awol.address"] = { ever = true,
				follows = { T0 + 5000, T0 + 6000, T0 + 7000 } } } })
			assert.equal(0, w.ad:info().follows_left)
		end)

		it("drops entries older than a day when the record is next written", function()
			local w = moved_world({ store = { ["awol.address"] = { ever = true, follows = { T0 - 90000, T0 - 100 } } } })
			w.ad:proven()
			w.c4.addr = HOST3
			w.ad:sync()
			assert.same({ T0 - 100 }, stored(w).follows)
		end)
	end)

	describe("a candidate still booting, and the stop switch (G-1, AF13, CT10)", function()
		local function reads_at(w, host)
			local n = 0
			for _, r in ipairs(w.reads) do
				if r.host == host then n = n + 1 end
			end
			return n
		end

		-- A follow whose candidate refuses (G-1 reads it again at +10, +30 and +90 s), 5 s into its reads.
		local function reading()
			local w = moved_world(shipped({ os_version = "3.4.3", pj = { [HOST2] = { refuse = true } } }))
			candidate(w)
			run(w, 5000)
			assert.equal(1, reads_at(w, HOST2), "refused once; the next try waits for +10 s")
			assert.is_true(w.fl:busy())
			assert.is_truthy(w.ad:settling(), "the candidate holds state-changing commands (AF26)")
			w.pj[HOST2] = {}   -- it would answer from now on
			return w
		end

		it("stops reading at once when Follow Address goes Off, and frees the pipeline and the click", function()
			local w = reading()
			w.switch = false
			w.ad:switched()
			assert.is_false(w.fl:busy())
			assert.is_falsy(w.ad:settling(), "parked commands go on")
			run(w, w.config.VERIFY_MS + 10000)
			assert.equal(1, reads_at(w, HOST2), "no read at the candidate after Off")
			assert.equal(0, #w.c4.sets)
			assert.is_nil(w.ad:info().candidate, "stopped, not refused: no notice")
			-- an announcement while Off is an offer, and Use This Address takes it (it said nothing_to_use while the
			-- abandoned reads still held the pipeline)
			candidate(w)
			assert.equal("address_switched_off", offered(w).why)
			local got
			assert.is_true(w.ad:use_this(function(ok, why) got = { ok = ok, why = why } end))
			run(w, 5000)
			assert.same({ true, HOST2 }, { got.ok, w.c4.get() })
		end)

		-- An armed device whose ladder pass reads a candidate that refused once; its retry waits (#79).
		local function ladder_reading()
			local w = new_world({ pj = { [HOST] = { refuse = true } }, hosts = { [HOST] = MAC } })
			run(w, 8000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			run(w, 6000)
			assert.equal(1, reads_at(w, HOST))
			assert.is_true(w.ad.discovering)
			return w
		end

		it("#79: Follow Address Off ends the ladder's pass; On again, the next search finds and adopts", function()
			local w = ladder_reading()
			w.switch = false
			w.ad:switched()
			assert.is_false(w.ad.discovering)
			run(w, w.config.VERIFY_MS + 10000)
			assert.equal(1, reads_at(w, HOST), "no retry at 10, 30 or 90 s after Off")
			assert.equal(0, #w.c4.sets)
			w.pj[HOST] = {}
			w.switch = true
			w.ad:switched()
			run(w, 8000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			run(w, 20000)
			assert.equal(HOST, w.c4.get())
		end)

		it("#79: an address the dealer types ends the ladder's pass too", function()
			local w = ladder_reading()
			w.c4.addr = HOST3
			w.ad:sync()
			assert.is_false(w.ad.discovering)
			run(w, w.config.VERIFY_MS + 10000)
			assert.equal(1, reads_at(w, HOST))
			assert.same({ HOST3, 0 }, { w.c4.get(), #w.c4.sets })
		end)

		it("#79: Off just after an announcement starts no passive pass", function()
			local w = new_world({ hosts = { [HOST] = MAC } })
			candidate(w, HOST)
			w.switch = false
			w.ad:switched()
			run(w, w.config.VERIFY_MS)
			assert.equal(0, #w.reads)
		end)

		it("stops reading at once when the dealer types another address, which stands (AF2, CT10)", function()
			local w = reading()
			w.c4.addr = HOST3
			w.ad:sync()
			assert.is_false(w.fl:busy())
			assert.equal("pending", w.ad:info().state)
			run(w, w.config.VERIFY_MS + 10000)
			assert.equal(1, reads_at(w, HOST2))
			assert.same({ HOST3, 0 }, { w.c4.get(), #w.c4.sets })
		end)

		it("stops reading at once when the dealer clears the address: stopped (AF4, CT10)", function()
			local w = reading()
			w.c4.addr = nil
			w.ad:sync()
			assert.is_false(w.fl:busy())
			assert.equal("stopped", w.ad:info().state)
			run(w, w.config.VERIFY_MS + 10000)
			assert.equal(1, reads_at(w, HOST2))
			assert.same({ nil, 0 }, { w.c4.get(), #w.c4.sets })
		end)

		it("with nothing in its way, follows the candidate once it answers (G-1)", function()
			local w = reading()
			run(w, 10000)
			assert.equal(HOST2, w.c4.get())
			assert.equal(4, reads_at(w, HOST2), "refused once, then the three reads at the +10 s try")
		end)
	end)

	describe("adoption (§6.4, AF4, AF5)", function()
		local function armed(opts)
			opts = opts or {}
			opts.pj = opts.pj or {}
			opts.hosts = opts.hosts or { [HOST] = MAC }
			return new_world(opts)
		end

		local function discover(w, replies)
			run(w, 8000)   -- the ladder's first step (5 s, this device's slot, up to 10 % later): the search
			for _, r in ipairs(replies or { { HOST, MAC } }) do w.fd:heard({ cmd = "ACKN", mac = r[2], ip = r[1] }) end
			run(w, 16000)
		end

		it("adopts the one projector that answers, when this is the project's only device (DS1)", function()
			local w = armed()
			discover(w)
			assert.same({ "ladder" }, w.searches)
			assert.equal(HOST, w.c4.get())
			assert.same({ "adopt", MAC }, w.idn.calls[1])
			assert.same({ "adopt", MAC }, { w.id_names()[1], w.idn.calls[1][2] })
			local st = stored(w)
			assert.is_true(st.ever)
			assert.same({ HOST, MAC, false }, { st.adopted.address, st.adopted.mac, st.adopted.proven })
			assert.same({ HOST, MAC, true, "adopt" }, { st.wrote.address, st.wrote.mac, st.wrote.confirmed, st.wrote.how })
			assert.is_nil(st.wrote.from, "an adoption has no previous address")
			assert.equal(HOST, st.last_seen.address)
			assert.is_nil(st.follows, "an adoption is not a follow")
			assert.same({ "adopt", "reset", "settle_adopted", "reset" }, w.id_names(),
				"the tentative MAC, identity starts again with the write, the MAC settles, identity starts again")
			assert.same({ "address" }, w.hints)
			assert.equal("adopted", w.records[#w.records].what)
			assert.equal(HOST, w.rows[#w.rows])
			assert.equal("idle", w.ad:info().state)
			assert.is_true(w.ad:verified())
		end)

		it("adopts through the ladder alone: nothing is sent to the projector but the three reads", function()
			local w = armed()
			discover(w)
			for _, r in ipairs(w.reads) do assert.is_true(r.key == "clss" or r.key == "sver" or r.key == "model") end
			assert.equal(1, #w.c4.sets)
		end)

		it("adopts from a %2LKUP heard at the projector's boot, with no ladder step (DS2)", function()
			local w = armed()
			w.ad:candidate({ address = HOST, mac = MAC, source = "lkup" })
			run(w, 10000)
			assert.equal(HOST, w.c4.get())
			assert.equal(0, #w.searches)
		end)

		it("only offers when other devices of the driver exist, or the lookup is unknown (DS11)", function()
			for _, devices in ipairs({ { [1201] = {}, [1202] = {} }, "unknown" }) do
				local w = armed({ devices = devices ~= "unknown" and devices or nil })
				w.devices = devices ~= "unknown" and devices or nil
				discover(w)
				assert.equal(0, #w.c4.sets)
				assert.equal(HOST, w.ad:info().offer.address)
				assert.equal("found", w.ad:info().offer.why)
				assert.equal("offer", w.ad:info().discovery.kind)
			end
			local lacking = armed({ devices = { [1300] = {} } })
			discover(lacking)
			assert.equal(0, #lacking.c4.sets, "an enumeration that lacks this device's own id is unknown, never `no siblings`")
			assert.equal("devices_unknown", lacking.ad:info().discovery.why)
			local empty = armed({ devices = {} })
			discover(empty)
			assert.equal(0, #empty.c4.sets)
		end)

		it("takes an enumeration for unknown when the driver gave no id of its own: no adoption by itself (AF3)", function()
			for _, devices in ipairs({ { [1999] = {} }, { [1201] = {} } }) do
				local w = armed({ devices = devices, no_my_id = true })
				discover(w)
				assert.equal(0, #w.c4.sets)
				assert.equal("devices_unknown", w.ad:info().discovery.why)
				assert.is_nil(w.ad:info().alone)
			end
		end)

		it("leaves an adoption that is under way alone when another round decides the same candidate", function()
			local w = armed()
			run(w, 8000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			w.quiet = false   -- the write waits for a quiet point: the adoption is in its pipeline
			run(w, 7000)
			assert.is_true(w.ad:settling())
			w.ad:discover_round(w.fd:list())   -- the ladder's next step decides the same candidate again
			assert.is_true(w.ad:settling(), "the adoption's guard and its park of the queue are not reset")
			w.quiet = true
			run(w, 10000)
			assert.equal(HOST, w.c4.get())
			assert.equal(1, #w.c4.sets)
		end)

		it("only offers with the flags off, on an unmeasured controller or with the switch Off", function()
			local w = armed({ auto = false })
			discover(w)
			assert.equal(0, #w.c4.sets)
			assert.equal("build_not_measured", w.ad:info().discovery.why)
			local m = armed({ measured = false })
			discover(m)
			assert.equal(0, #m.c4.sets)
			assert.equal(HOST, m.ad:info().offer.address)
		end)

		it("does not search at all with the switch Off, and resumes when it is turned On again (AF13)", function()
			local w = armed({ switch = false })
			run(w, 700000)
			assert.equal(0, #w.searches)
			w.switch = true
			w.ad:switched()
			run(w, 8000)
			assert.same({ "ladder" }, w.searches)
		end)

		it("lets a typed MAC Address Override name the unit among several, with other devices present (DS5)", function()
			local w = armed({ devices = { [1201] = {}, [1202] = {} }, override = MAC2, mac = MAC2,
				hosts = { [HOST] = MAC, [HOST2] = MAC2 } })
			discover(w, { { HOST, MAC }, { HOST2, MAC2 } })
			assert.equal(HOST2, w.c4.get())
		end)

		it("picks neither of two eligible projectors (DS4)", function()
			local w = armed({ hosts = { [HOST] = MAC, [HOST2] = MAC2 } })
			discover(w, { { HOST, MAC }, { HOST2, MAC2 } })
			assert.equal(0, #w.c4.sets)
			assert.equal("offers", w.ad:info().discovery.kind)
			assert.equal(2, #w.ad:info().discovery.value)
			assert.is_nil(offered(w))
		end)

		it("never adopts a projector a sibling holds (DS6)", function()
			local w = armed({ iams = { { from = 1204, address = HOST, mac = MAC, verdict = "same" } } })
			discover(w)
			assert.equal(0, #w.c4.sets)
			assert.equal("claimed", w.ad:info().discovery.why)
		end)

		it("is abandoned when the dealer types an address meanwhile (DS12)", function()
			local w = armed()
			run(w, 8000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			w.quiet = false   -- an exchange of the driver's own is in flight: the write waits for a quiet point
			run(w, 7000)   -- the window ends, the reads are done, the write waits
			assert.equal(0, #w.c4.sets)
			w.c4.addr = HOST3
			w.quiet = true
			run(w, 10000)
			assert.equal(0, #w.c4.sets)
			assert.equal(HOST3, w.c4.get())
			assert.is_true(stored(w).ever)
			assert.equal(HOST3, stored(w).pending.address)
		end)

		it("keeps the address when ARP disagrees, never sets `ever`, and holds on the tentative MAC (AF12, DS17)", function()
			local w = armed({ hosts = { [HOST] = MAC_WIFI }, verdict = "mismatch" })
			discover(w)
			run(w, 20000)
			assert.equal(HOST, w.c4.get(), "K3d has not shown that a cleared binding takes another write")
			assert.equal(1, #w.c4.sets)
			assert.is_nil((stored(w) or {}).ever)
			assert.is_nil((stored(w) or {}).adopted)
			assert.same({ "adopt" }, { w.id_names()[1] })
			assert.is_nil(w.idn.mac_, "the wrong host is never learned")
			assert.equal("wifi", offered(w).why)
			assert.is_true(w.fd:rejected(HOST, MAC))
			assert.is_false(w.ad:verified(), "no ARP entry has shown the MAC it was written for: no digest goes there (AF21)")
			assert.is_false(w.ad:settling(), "but nothing waits on it")
			assert.same("check", w.id_names()[#w.id_names()], "identity's strict check against the tentative MAC: the hold")
		end)

		it("keeps a failed adoption across a restart as an unconfirmed write: tentative MAC and hold, not row 5", function()
			local w = armed({ hosts = { [HOST] = MAC_WIFI }, verdict = "mismatch" })
			discover(w)
			run(w, 20000)
			assert.same({ false, true }, { stored(w).wrote.confirmed, stored(w).wrote.how == "adopt" })
			local again = new_world({ address = HOST, hosts = { [HOST] = MAC_WIFI }, verdict = "mismatch",
				store = { ["awol.address"] = deep(stored(w)) } })
			assert.same({ "adopt", MAC }, again.idn.calls[1], "the tentative MAC is back at once")
			assert.is_nil(stored(again).ever)
			assert.is_false(again.ad:verified())
			run(again, 30000)
			assert.is_nil(stored(again).ever, "the wrong host is never learned")
			assert.is_nil(again.idn.mac_)
			assert.is_false(again.ad:verified())
			assert.equal(HOST, again.c4.get(), "the address stays: K3d has not shown that a clear takes another write")
			assert.is_false(stored(again).wrote.confirmed)
		end)

		it("confirms a kept adoption only when ARP finally shows the MAC it was written for", function()
			local w = armed({ hosts = { [HOST] = MAC_WIFI }, verdict = "mismatch" })
			discover(w)
			run(w, 20000)
			assert.is_false(w.ad:verified())
			run(w, 120000)   -- ARP still shows the other MAC: not confirmed, not undone again
			assert.is_false(w.ad:verified())
			assert.equal(1, #w.c4.sets)
			local undone = 0
			for _, r in ipairs(w.records) do if r.what == "undone" then undone = undone + 1 end end
			assert.equal(1, undone, "reported once, not at every read")
			w.c4.hosts[HOST] = MAC   -- the right interface answers at that address now
			run(w, w.config.SYNC_MS + 6000)
			assert.is_true(w.ad:verified())
			assert.is_true(stored(w).ever)
			assert.is_true(stored(w).wrote.confirmed)
			assert.is_not_nil(stored(w).adopted)
		end)

		it("ends a kept adoption's unverified state by a dealer's edit or a clear", function()
			local w = armed({ hosts = { [HOST] = MAC_WIFI }, verdict = "mismatch" })
			discover(w)
			run(w, 20000)
			assert.is_false(w.ad:verified())
			w.c4.addr = HOST3
			w.ad:edited()
			run(w, 2500)
			assert.is_true(w.ad:verified())
			assert.is_nil(stored(w).wrote)
			local c = armed({ hosts = { [HOST] = MAC_WIFI }, verdict = "mismatch" })
			discover(c)
			run(c, 20000)
			c.c4.addr = nil
			c.ad:edited()
			run(c, 2500)
			assert.is_true(c.ad:verified())
			assert.equal("stopped", c.ad:info().state, "the clear is the stop switch (G-9)")
		end)

		it("keeps the tentative MAC when the clear of a failed adoption does not take either (AF12)", function()
			local w = armed({ hosts = { [HOST] = MAC_WIFI }, verdict = "mismatch", config = { ADOPT_UNDO_CLEARS = true } })
			local real = w.c4.set
			local n = 0
			w.fl.ctx.set = function(value)
				n = n + 1
				if n == 2 then   -- the clear: the call does nothing
					w.c4.sets[#w.c4.sets + 1] = { at = w.clock.ms, value = value }
					return
				end
				return real(value)
			end
			discover(w)
			run(w, 20000)
			assert.equal(HOST, w.c4.get(), "the clear did nothing: the address stays")
			assert.equal(MAC, w.idn.tentative, "and identity still holds the tentative MAC it is strict against")
			assert.is_false(w.ad:verified())
			assert.is_false(stored(w).wrote.confirmed)
			assert.is_nil(stored(w).ever)
		end)

		it("keeps a follow whose undo did not take unverified, with the unconfirmed record (AF12)", function()
			local w = moved_world({ hosts = { [HOST2] = MAC_WIFI } })
			local real = w.c4.set
			local n = 0
			w.fl.ctx.set = function(value)
				n = n + 1
				if n == 2 then   -- the undo: the call does nothing
					w.c4.sets[#w.c4.sets + 1] = { at = w.clock.ms, value = value }
					return
				end
				return real(value)
			end
			candidate(w)
			run(w, 25000)
			assert.equal(HOST2, w.c4.get(), "the undo did nothing: the candidate stays bound")
			assert.is_false(w.ad:verified())
			assert.is_false(stored(w).wrote.confirmed)
			assert.equal("follow", stored(w).wrote.how)
			assert.is_nil(stored(w).follows, "an undone follow is not counted")
		end)

		it("clears the address instead when K3d showed the cycle works, and is armed again", function()
			local w = armed({ hosts = { [HOST] = MAC_WIFI }, config = { ADOPT_UNDO_CLEARS = true } })
			discover(w)
			run(w, 20000)
			assert.is_nil(w.c4.get())
			assert.equal("armed", w.ad:info().state)
			assert.is_nil((stored(w) or {}).ever)
			assert.same({ "adopt", MAC }, w.idn.calls[1])
			assert.same({ "reset" }, w.idn.calls[2])
			assert.same({ "drop_adopted", MAC }, w.idn.calls[3])
			assert.is_true(w.ad:verified())
			assert.is_nil((stored(w) or {}).wrote, "a cleared adoption leaves no unconfirmed record")
		end)

		it("never confirms an adoption with a vouched ARP MAC (AF19)", function()
			local w = armed({ hosts = { [HOST] = MAC_WIFI } })
			w.vouched[MAC .. ">" .. MAC_WIFI] = true
			discover(w)
			run(w, 20000)
			assert.is_nil((stored(w) or {}).ever)
		end)

		it("forgets an unused adopted MAC when another address is typed, and keeps it after one (AF4)", function()
			local w = armed()
			discover(w)
			assert.is_false(stored(w).adopted.proven)
			w.c4.addr = HOST3
			w.ad:edited()
			run(w, 2500)
			assert.same({ "drop_adopted", MAC }, w.idn.calls[#w.idn.calls])
			assert.is_nil(stored(w).adopted)
			local p = armed()
			discover(p)
			p.ad:proven()
			p.c4.addr = HOST3
			p.ad:edited()
			run(p, 2500)
			assert.is_true(stored(p).adopted.proven)
			for _, c in ipairs(p.idn.calls) do assert.not_equal("drop_adopted", c[1]) end
		end)

		it("never adopts a stranger: another brand, another model, an address outside the /24", function()
			local w = armed({ pj = { [HOST] = { clss = "2" } } })
			discover(w)
			assert.equal(0, #w.c4.sets)
			local m = armed({ pj = { [HOST] = { model = "LTV-2500" } } })
			discover(m)
			assert.equal(0, #m.c4.sets)
			local o = armed({ hosts = { ["10.0.9.5"] = MAC } })
			discover(o, { { "10.0.9.5", MAC } })
			assert.equal(0, #o.c4.sets)
		end)

		it("does not adopt a candidate that asks for a password: it is offered, not picked (DS7)", function()
			local w = armed({ pj = { [HOST] = {}, [HOST2] = { password = true } }, hosts = { [HOST] = MAC, [HOST2] = MAC2 } })
			discover(w, { { HOST, MAC }, { HOST2, MAC2 } })
			assert.equal(0, #w.c4.sets)
			assert.equal("password", w.ad:info().discovery.why)
		end)

		it("records a search the listener refused (the gap, the hourly cap) as no answer, and goes on", function()
			local w = armed()
			w.search_result, w.search_why = false, "gap"
			run(w, 8000)
			assert.equal("none", w.ad:info().discovery.kind)
			assert.equal("search_gap", w.ad:info().discovery.why)
			assert.equal(0, #w.c4.sets)
		end)

		it("does not search with no listener to hear the answer (DS15)", function()
			local w = armed()
			w.receiving = false
			run(w, 10000)
			assert.equal(0, #w.searches)
			assert.equal("not_listening", w.ad:info().discovery.why)
		end)
	end)

	describe("Use This Address (AF14)", function()
		local function click(w)
			local out = {}
			local ok, why = w.ad:use_this(function(ok2, reason, detail)
				out.ok, out.why, out.detail, out.done = ok2, reason, detail, true
			end)
			run(w, 6000)
			return ok, why, out
		end

		it("refuses with `nothing_to_use` when no offer exists", function()
			local w = moved_world()
			assert.same({ false, "nothing_to_use" }, { w.ad:use_this(function() end) })
		end)

		it("takes a held offer without the switch, pending, caps, the /24 or G11, and clears pending", function()
			local w = moved_world({ switch = false })
			candidate(w)
			assert.equal("address_switched_off", offered(w).why)
			w.probe_ev = "answer"
			local ok, _, out = click(w)
			assert.is_true(ok)
			assert.same({ true, nil, { address = HOST2, was = HOST } }, { out.ok, out.why, out.detail })
			assert.equal(HOST2, w.c4.get())
			assert.is_nil(stored(w).pending)
			assert.same({ "click", true }, { stored(w).wrote.how, stored(w).wrote.confirmed })
			assert.same({ "address" }, w.hints)
			assert.same({ "reset", "check" }, w.id_names())
			assert.is_nil(offered(w), "the offer is used up")
			assert.equal(0, w.probes, "a click does not read the bound address (G11 skipped)")
			assert.is_nil(record_named(w, "followed"), "the click's record is an action's, written by the action")
			assert.is_nil(stored(w).follows)
			assert.equal(0, w.arp_reads or 0)
		end)

		it("re-verifies with the three reads and refuses what is not an LTV", function()
			local w = moved_world({ switch = false, pj = { [HOST2] = { clss = "2" } } })
			candidate(w)
			local ok, _, out = click(w)
			assert.is_true(ok)
			assert.same({ false, "other_mac" }, { out.ok, out.why })
			assert.equal(HOST, w.c4.get())
		end)

		it("refuses another unit (`other_mac`), a claimed address (`claimed`) and a stale answer (`offer_stale`)", function()
			local w = moved_world({ hosts = { [HOST2] = MAC2 } })
			w.fd:heard({ cmd = "ACKN", mac = MAC2, ip = HOST2 })
			w.fd:evaluate(function() end)
			run(w, 5000)
			assert.same({ false, "other_mac" }, { w.ad:use_this(function() end) })
			local c = new_world({ iams = { { from = 1204, address = HOST2, mac = MAC2, verdict = "same" } },
				store = { ["awol.address"] = { ever = true } } })
			c.fd:heard({ cmd = "ACKN", mac = MAC2, ip = HOST2 })
			c.fd:evaluate(function() end)
			run(c, 5000)
			assert.same({ false, "claimed" }, { c.ad:use_this(function() end) })
			local s = moved_world({ switch = false, verdict = "unknown" })
			candidate(s)
			run(s, s.config.OFFER_MS + 1000)
			assert.same({ false, "offer_stale" }, { s.ad:use_this(function() end) })
		end)

		it("refuses with `write_refused` once writes are known not to work here (outcome (c) of AF10)", function()
			local w = moved_world({ switch = false })
			candidate(w)
			w.ad.write_ok = false
			assert.same({ false, "write_refused" }, { w.ad:use_this(function() end) })
		end)

		it("is refused by the sibling round when a sibling holds the address (G7 is kept)", function()
			local w = moved_world({ switch = false, iams = { { from = 1204, address = HOST2, mac = MAC2, verdict = "same" } } })
			candidate(w)
			local ok, _, out = click(w)
			assert.is_true(ok)
			assert.same({ false, "claimed", { device = 1204 } }, { out.ok, out.why, out.detail })
		end)

		it("takes the one candidate of a Find Projector window into the empty binding of a stopped device", function()
			local w = new_world({ mac = MAC, store = { ["awol.address"] = { ever = true } }, hosts = { [HOST2] = MAC } })
			w.fd:window(function() end, { owner = "click" })
			run(w, 100)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST2 })
			run(w, 10000)
			assert.equal("this", offered(w).class)
			local ok, _, out = click(w)
			assert.is_true(ok)
			assert.is_true(out.ok)
			assert.equal(HOST2, w.c4.get())
			assert.is_true(stored(w).ever)
			assert.equal("idle", w.ad:info().state)
		end)

		it("keeps the private-address part of G6: a link-local offer only against a link-local anchor (AF20)", function()
			local w = moved_world({ switch = false })
			w.ad:candidate({ address = "169.254.7.7", mac = MAC, source = "lkup" })
			assert.equal("169.254.7.7", offered(w).address)
			assert.same({ false, "nothing_to_use" }, { w.ad:use_this(function() end) })
			local ll = new_world({ switch = false, address = "169.254.7.2", mac = MAC, hosts = { ["169.254.7.9"] = MAC },
				store = { ["awol.address"] = { ever = true, last_seen = { address = "169.254.7.2", at = T0 - 60 } } } })
			ll.ad:candidate({ address = "169.254.7.9", mac = MAC, source = "lkup" })
			assert.is_true(ll.ad:use_this(function() end))
			run(ll, 6000)
			assert.equal("169.254.7.9", ll.c4.get())
		end)

		it("does nothing while another write is under way", function()
			local w = moved_world()
			candidate(w)
			run(w, 3000)
			assert.same({ false, "nothing_to_use" }, { w.ad:use_this(function() end) })
		end)
	end)

	describe("what a write that does not stick does (AF10, K3)", function()
		it("counts a write that does nothing, and after two switches the automatic writes off for the run", function()
			local w = moved_world()
			w.c4.write_mode = "ignored"
			candidate(w)
			run(w, 8000)
			assert.equal(1, #w.c4.sets)
			assert.is_true(w.ad:info().write_ok)
			assert.equal("write_refused", offered(w).why)
			w.fd:reject(HOST2, MAC)   -- as if time had passed
			w.fd.rejects = {}
			candidate(w)
			run(w, 8000)
			assert.equal(2, #w.c4.sets)
			assert.is_false(w.ad:info().write_ok)
			assert.is_false(w.ad:info().adopt_on)
			assert.is_false(w.ad:info().follow_on)
			candidate(w, HOST3, MAC)
			run(w, 8000)
			assert.equal(2, #w.c4.sets, "no third try")
			assert.same({ false, "write_refused" }, { w.ad:use_this(function() end) })
			assert.equal(HOST, w.c4.get())
			assert.is_nil(stored(w).wrote)
		end)

		it("lets the dev window set the flags true again", function()
			local w = moved_world()
			w.ad.follow_on = false
			candidate(w)
			assert.equal("build_not_measured", offered(w).why)
			w.ad:flags(true, true)
			assert.is_true(w.ad:info().follow_on)
			candidate(w)
			run(w, 6000)
			assert.equal(HOST2, w.c4.get())
		end)

		it("lets the dev window pass the measured-build gate too, which MEASURED_OS cannot yet (K3b)", function()
			local w = moved_world({ measured = false })
			w.ad:flags(true, true)
			candidate(w)
			assert.equal("build_not_measured", offered(w).why, "the flags alone do not pass an unmeasured build")
			w.ad:flags(true, true, true)
			assert.is_true(w.ad:info().measured)
			candidate(w)
			run(w, 6000)
			assert.equal(HOST2, w.c4.get())
			w.ad:flags(nil, nil, false)
			assert.is_false(w.ad:info().measured)
		end)

		it("keeps a memory-only write as the dealer's after a restart while WRITE_SURVIVES is true", function()
			local w = moved_world()
			w.c4.write_mode = "memory_only"
			followed(w)
			assert.equal(HOST2, w.c4.get())
			w.restart()
			local again = new_world({ address = w.c4.get(), mac = MAC, store = { ["awol.address"] = deep(stored(w)) },
				hosts = { [HOST2] = MAC } })
			assert.equal("pending", again.ad:info().state)
		end)

		it("re-applies a write Composer reverted inside REVERT_MS once; a second revert switches following off", function()
			local w = moved_world({ config = { REVERT_MS = 20000 } })
			followed(w)
			assert.equal(HOST2, w.c4.get())
			w.c4.addr = HOST   -- Composer's copy puts the old value back
			w.ad:edited()
			run(w, 4000)
			assert.equal(HOST2, w.c4.get(), "written again")
			assert.same({}, w.edits)
			assert.is_true(w.ad:verified())
			assert.is_false(w.ad:settling())
			assert.is_true(stored(w).wrote.confirmed)
			assert.equal("reapplied", w.records[#w.records].what)
			w.c4.addr = HOST
			w.ad:edited()
			run(w, 4000)
			assert.equal("pending", w.ad:info().state)
			assert.is_false(w.ad:info().follow_on)
		end)
	end)

	describe("a SetBindingAddress that raises", function()
		it("leaves the page as it was: no spurious dealer edit, the candidate an offer", function()
			local w = moved_world()
			w.c4.set_throws = true
			candidate(w)
			run(w, 8000)
			assert.equal(1, w.c4.throws)
			assert.equal(HOST, w.ad:info().address, "the address is still the page's, not nil")
			assert.equal("idle", w.ad:info().state)
			assert.is_nil(stored(w).wrote)
			assert.equal("write_refused", offered(w).why)
			run(w, w.config.SYNC_MS + 100)
			assert.same({}, w.edits)
			assert.is_nil(stored(w).pending, "the next compare finds nothing the driver did not do")
			assert.is_true(w.ad:verified())
			assert.is_false(w.ad:settling())
			assert.equal(HOST, w.c4.get())
		end)

		it("reads the page again whatever the follower passed: write_failed(nil) is not an empty page", function()
			local w = moved_world()
			local ok = w.ad:prepare_write(HOST2, "follow", { mac = MAC })
			assert.is_true(ok)
			w.ad:write_failed(nil)
			assert.equal(HOST, w.ad:info().address)
			assert.equal("idle", w.ad:info().state)
			assert.is_nil(stored(w).wrote)
		end)

		it("counts as a write that did nothing: two switch the automatic writes off", function()
			local w = moved_world()
			w.c4.set_throws = true
			candidate(w)
			run(w, 8000)
			w.fd.rejects = {}
			candidate(w)
			run(w, 8000)
			assert.equal(2, w.c4.throws)
			assert.is_false(w.ad:info().write_ok)
		end)

		it("does not take an adoption's empty page for an edit either", function()
			local w = new_world({ hosts = { [HOST] = MAC } })
			w.c4.set_throws = true
			run(w, 8000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			run(w, 16000)
			assert.equal(1, w.c4.throws)
			assert.equal("armed", w.ad:info().state)
			assert.same({}, w.edits)
			assert.is_nil(w.idn.tentative, "the tentative MAC is dropped with the write")
		end)
	end)

	describe("who chose the bound address (identity:set_chosen, AF7, AF19)", function()
		it("says the driver after a follow, the one before after an undo, the dealer after an edit or a click", function()
			local w = moved_world()
			followed(w)
			assert.is_false(w.idn.chosen, "a followed address is the driver's: no report vouches for an ARP MAC there")
			w.c4.addr = HOST3
			w.ad:edited()
			run(w, 2500)
			assert.is_true(w.idn.chosen, "a typed address is the dealer's")
			local u = moved_world({ hosts = { [HOST2] = MAC_WIFI } })
			candidate(u)
			run(u, 4500)
			assert.is_false(u.idn.chosen, "while the write is being tested")
			run(u, 20000)
			assert.equal(HOST, u.c4.get())
			assert.is_true(u.idn.chosen, "undone: the address the dealer chose is back")
			local k = moved_world({ switch = false })
			candidate(k)
			assert.is_true(k.ad:use_this(function() end))
			run(k, 6000)
			assert.is_true(k.idn.chosen, "a click is the dealer's")
			local c = new_world({ address = HOST, mac = MAC })
			c.c4.addr = nil
			c.ad:edited()
			run(c, 2500)
			assert.is_true(c.idn.chosen)
		end)

		it("says the driver after an adoption, and tells it again at every late init from the record", function()
			local w = new_world({ hosts = { [HOST] = MAC } })
			run(w, 8000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			run(w, 16000)
			assert.is_false(w.idn.chosen)
			local again = new_world({ address = HOST, mac = MAC, store = { ["awol.address"] = deep(stored(w)) } })
			assert.is_false(again.idn.chosen, "an adopted address that the page still holds is the driver's")
			local followed_w = moved_world()
			followed(followed_w)
			local rebuilt = new_world({ address = HOST2, mac = MAC, store = { ["awol.address"] = deep(stored(followed_w)) } })
			assert.is_false(rebuilt.idn.chosen)
			local typed = new_world({ address = HOST3, mac = MAC, store = { ["awol.address"] = deep(stored(followed_w)) } })
			assert.is_true(typed.idn.chosen, "another address on the page is a dealer's edit")
			local fresh = new_world({ address = HOST, mac = MAC })
			assert.is_true(fresh.idn.chosen)
		end)
	end)

	describe("the settle primitives (AF26)", function()
		it("calls a waiter once and drops it on stop()", function()
			local w = moved_world()
			w.probe_ev = "never"
			candidate(w)
			run(w, 10)
			local n = 0
			w.ad:when_settled(function() n = n + 1 end)
			w.ad:stop()
			run(w, 600000)
			assert.equal(0, n)
		end)

		it("says whether it settles and whether the bound address is verified, in info()", function()
			local w = moved_world()
			local i = w.ad:info()
			assert.same({ false, true }, { i.settling, i.verified })
			assert.same({ false, false }, { i.searching, i.confirming })
		end)
	end)

	describe("info() for the rows", function()
		it("carries the state, the record and the discovery summary the Status and Attention computations need", function()
			local w = new_world({ hosts = { [HOST] = MAC } })
			run(w, 8000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			run(w, 16000)
			local i = w.ad:info()
			assert.equal("idle", i.state)
			assert.is_true(i.ever)
			assert.is_true(i.switch)
			assert.is_true(i.measured)
			assert.is_true(i.listening)
			assert.equal(HOST, i.address)
			assert.is_table(i.found)
			assert.equal("adopt", i.discovery.kind)
			assert.is_number(i.searched_at)
			assert.is_nil(i.next_search_at, "no ladder once addressed")
		end)

		it("counts the follows of the last hour and of the last day, which the flap items name (AF11, §12.5)", function()
			local w = new_world({ address = HOST, mac = MAC, store = { ["awol.address"] = { ever = true,
				last_seen = { address = HOST, at = T0 - 60 }, follows = { T0 - 100, T0 - 200, T0 - 5000, T0 - 80000 } } } })
			local i = w.ad:info()
			assert.equal(2, i.follows_hour)
			assert.equal(4, i.follows_day)
			assert.equal(1, i.follows_left, "three an hour: one left")
			w = new_world({ address = HOST, mac = MAC })
			assert.equal(0, w.ad:info().follows_hour)
			assert.equal(0, w.ad:info().follows_day)
		end)

		it("gives the next search time while armed", function()
			local w = new_world()
			local i = w.ad:info()
			assert.is_true(i.next_search_at >= T0 + 5)
			assert.equal("armed", i.state)
		end)
	end)

	describe("the transitions of §5.5 and the runtime behaviour", function()
		it("reads an empty Find And Follow Address property as On (AF13)", function()
			local w = moved_world()
			w.switch = nil
			followed(w)
			assert.equal(HOST2, w.c4.get())
		end)

		it("armed -> pending when the dealer types an address, and stopped -> pending the same way", function()
			local w = new_world()
			assert.is_true(w.fd:ladder_active())
			w.c4.addr = HOST3
			w.ad:edited()
			run(w, 2500)
			assert.equal("pending", w.ad:info().state)
			assert.is_false(w.fd:ladder_active(), "no search runs while an address is pending")
			assert.is_true(stored(w).ever)
			local s = new_world({ store = { ["awol.address"] = { ever = true } } })
			s.c4.addr = HOST3
			s.ad:edited()
			run(s, 2500)
			assert.equal("pending", s.ad:info().state)
		end)

		it("idle -> stopped -> (typed) pending, and the cleared device never searches again", function()
			local w = new_world({ address = HOST, mac = MAC })
			w.c4.addr = nil
			w.ad:edited()
			run(w, 2500)
			assert.equal("stopped", w.ad:info().state)
			assert.is_false(w.fd:ladder_active())
			run(w, 7200000)
			assert.equal(0, #w.searches)
		end)

		it("does not take the previous address read back inside the write window for an edit", function()
			local w = moved_world()
			w.c4.write_mode = "late"
			w.c4.late_ms = 1500
			candidate(w)
			run(w, 10)
			for _ = 1, 400 do
				run(w, 20)
				if #w.c4.sets == 1 then break end
			end
			assert.equal(1, #w.c4.sets)
			assert.equal(HOST, w.c4.get(), "the controller still reads the old address")
			w.ad:sync()
			assert.same({}, w.edits)
			assert.is_nil(stored(w).pending)
			run(w, 8000)
			assert.equal(HOST2, w.c4.get())
			assert.is_nil(stored(w).pending)
		end)

		it("keeps a candidate across a slow read of the bound address, inside CANDIDATE_KEEP_MS", function()
			local w = moved_world()
			w.probe_delay = 60000
			candidate(w)
			run(w, 50000)
			assert.equal(0, #w.c4.sets)
			assert.is_true(w.ad:settling())
			run(w, 20000)
			assert.equal(HOST2, w.c4.get())
		end)

		it("abandons the write when the switch is turned Off during the pipeline (CT10)", function()
			local w = moved_world()
			w.quiet = false
			candidate(w)
			run(w, 3000)
			w.switch = false
			w.ad:switched()
			w.quiet = true
			run(w, 15000)
			assert.equal(0, #w.c4.sets)
			assert.equal(HOST, w.c4.get())
			assert.is_false(w.ad:settling())
		end)

		it("switches only adoption off when the empty binding does not take two writes (K3d, DS16)", function()
			local w = new_world({ hosts = { [HOST] = MAC, [HOST2] = MAC } })
			w.c4.write_mode = "ignored"
			run(w, 8000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			run(w, 16000)
			assert.equal(1, #w.c4.sets)
			assert.is_true(w.ad:info().adopt_on)
			assert.equal("write_refused", offered(w).why)
			w.ad:candidate({ address = HOST, mac = MAC, source = "lkup" })
			run(w, 16000)
			assert.equal(2, #w.c4.sets)
			assert.is_false(w.ad:info().adopt_on)
			assert.is_true(w.ad:info().follow_on, "following stays")
			assert.is_true(w.ad:info().write_ok)
			w.ad:candidate({ address = HOST, mac = MAC, source = "lkup" })
			run(w, 16000)
			assert.equal(2, #w.c4.sets, "adoption is off for the run")
		end)

		it("keeps every record the surface needs: adoption, follow, undo, edit and forgotten, each one record", function()
			local w = new_world({ hosts = { [HOST] = MAC } })
			run(w, 8000)
			w.fd:heard({ cmd = "ACKN", mac = MAC, ip = HOST })
			run(w, 16000)
			assert.equal(1, #w.records)
			assert.same({ "address", "driver", "adopted" }, { w.records[1].cmd, w.records[1].from, w.records[1].what })
			w.c4.addr = HOST3
			w.ad:edited()
			run(w, 2500)
			assert.equal("forgotten", w.records[2].what)
			assert.equal(2, #w.records)
		end)
	end)

	-- docs/follow-enable-design.md §2.4 G-10 (amends AF10): before beta 6 an unconfirmable candidate was written and
	-- undone again every REJECT_MS
	describe("two follows in a row that ARP did not confirm (G-10, AF10 (d) at run time)", function()
		-- An idle device at HOST whose controller's ARP table never shows the candidates: every follow is undone.
		local function no_arp_world(opts)
			local w = moved_world(opts or { hosts = {} })
			w.c4.mode = "nil"
			return w
		end

		local function undone_follow(w, addr)
			candidate(w, addr)
			run(w, 20000)
		end

		local function count(w, what)
			local n = 0
			for _, r in ipairs(w.records) do if r.what == what then n = n + 1 end end
			return n
		end

		it("stops the automatic writes for the run after the second: candidates are offered `arp_unconfirmed`", function()
			local w = no_arp_world()
			undone_follow(w, HOST2)
			assert.equal(HOST, w.c4.get())
			assert.equal(1, w.ad:info().arp_undos)
			assert.is_false(w.ad:info().arp_stopped, "one is not enough")
			assert.is_nil(w.ad:block("follow"))
			undone_follow(w, HOST3)
			assert.equal(HOST, w.c4.get())
			assert.equal(4, #w.c4.sets, "two writes, two undos")
			assert.equal(2, count(w, "undone"))
			assert.is_true(w.ad:info().arp_stopped)
			assert.is_true(w.log.has("2 follows in a row were not confirmed by ARP"))
			assert.equal("arp_unconfirmed", w.ad:block("follow"))
			assert.equal("arp_unconfirmed", w.ad:block("adopt"), "AF10 (d): the same ARP read confirms an adoption")
			-- the next candidate is only offered, and nothing is read or written for it
			local reads = #w.reads
			candidate(w, HOST4)
			run(w, 300000)
			assert.equal(4, #w.c4.sets)
			assert.equal(reads, #w.reads)
			assert.same({ HOST4, "arp_unconfirmed" }, { offered(w).address, offered(w).why })
			-- the flags themselves are untouched: this is the run's outcome, not the controller's (AF10 (c))
			assert.is_true(w.ad:info().follow_on)
			assert.is_true(w.ad:info().write_ok)
		end)

		it("still takes the dealer's click (AF14)", function()
			local w = no_arp_world()
			undone_follow(w, HOST2)
			undone_follow(w, HOST3)
			candidate(w, HOST4)
			run(w, 100)
			assert.equal("arp_unconfirmed", offered(w).why)
			local result
			assert.is_true(w.ad:use_this(function(ok, reason) result = { ok, reason } end))
			run(w, 10000)
			assert.same({ true }, { result[1] })
			assert.equal(HOST4, w.c4.get())
			assert.equal(5, #w.c4.sets, "the click is written, with no ARP confirmation and no undo")
			assert.is_true(w.ad:info().arp_stopped, "and following stays off for the run")
		end)

		it("counts again from none after a follow ARP confirmed: only two in a row stop it", function()
			local w = no_arp_world({ hosts = { [HOST3] = MAC } })
			undone_follow(w, HOST2)
			assert.equal(1, w.ad:info().arp_undos)
			w.c4.mode = "tracks"   -- ARP shows the projector at HOST3: the follow is confirmed
			candidate(w, HOST3)
			run(w, 20000)
			assert.equal(HOST3, w.c4.get())
			assert.is_true(stored(w).wrote.confirmed)
			assert.equal(0, w.ad:info().arp_undos)
			w.c4.mode = "nil"
			undone_follow(w, HOST4)
			assert.equal(HOST3, w.c4.get())
			assert.equal(1, w.ad:info().arp_undos)
			assert.is_false(w.ad:info().arp_stopped)
			assert.is_nil(w.ad:block("follow"))
		end)

		it("counts a follow whose ARP showed another MAC too: no confirmation could be had either way", function()
			local w = moved_world({ hosts = { [HOST2] = MAC_WIFI, [HOST3] = MAC_WIFI } })
			undone_follow(w, HOST2)
			undone_follow(w, HOST3)
			assert.is_true(w.ad:info().arp_stopped)
		end)

		it("is cleared by a restart, an update (a new module) or the dev window, and by nothing else", function()
			local w = no_arp_world()
			undone_follow(w, HOST2)
			undone_follow(w, HOST3)
			assert.is_true(w.ad:info().arp_stopped)
			run(w, 24 * 3600000)
			assert.is_true(w.ad:info().arp_stopped, "not by time")
			w.switch = false
			w.ad:switched()
			w.switch = true
			w.ad:switched()
			assert.equal("arp_unconfirmed", w.ad:block("follow"), "not by the switch")
			local again = new_world({ address = HOST, mac = MAC, store = { ["awol.address"] = deep(stored(w)) } })
			assert.is_false(again.ad:info().arp_stopped)
			assert.is_nil(again.ad:block("follow"))
			w.ad:flags(true, true)
			assert.is_false(w.ad:info().arp_stopped)
			assert.equal(0, w.ad:info().arp_undos)
			assert.is_nil(w.ad:block("follow"))
		end)

		it("leaves the switch Off and the unmeasured software their own clauses, which come first", function()
			local w = no_arp_world()
			undone_follow(w, HOST2)
			undone_follow(w, HOST3)
			w.switch = false
			assert.equal("address_switched_off", w.ad:block("follow"))
			w.switch = true
			w.measured = false
			assert.equal("build_not_measured", w.ad:block("follow"))
		end)
	end)

	-- docs/follow-enable-design.md §2.4: the log line a dealer reads when a move was not followed
	describe("the start line (follow-enable §2.4)", function()
		local function lines(w)
			local out = {}
			for _, line in ipairs(w.log.lines) do
				if line:find("address: automatic writes: ", 1, true) then out[#out + 1] = line end
			end
			return out
		end

		it("says at late init what the automatic writes are and whether the controller's software is measured", function()
			local w = moved_world(shipped({ os_version = "3.4.3.12345-res" }))
			assert.same({ "info: address: automatic writes: follow on, adopt on, controller OS 3.4.3.12345-res measured" },
				lines(w))
			local o = moved_world(shipped({ os_version = "3.4.2" }))
			assert.same({ "info: address: automatic writes: follow on, adopt on, controller OS 3.4.2 not measured" },
				lines(o))
			local f = moved_world(shipped({ os_version = "3.4.3", config = { ADDRESS_ADOPT = false } }))
			assert.same({ "info: address: automatic writes: follow on, adopt off, controller OS 3.4.3 measured" }, lines(f))
		end)

		it("logs at log.always, the level no threshold hides", function()
			local w = moved_world(shipped({ os_version = "3.4.3", start = false }))
			local always = {}
			w.ad.log = setmetatable({ always = function(fmt, ...) always[#always + 1] = string.format(fmt, ...) end },
				{ __index = w.log })
			w.ad:start("DIT_UPDATING")
			assert.same({ "address: automatic writes: follow on, adopt on, controller OS 3.4.3 measured" },
				{ always[1] })
		end)

		it("logs again at every change of Follow Address, with what the switch makes of the writes", function()
			local w = moved_world(shipped({ os_version = "3.4.3" }))
			w.switch = false
			w.ad:switched()
			w.switch = true
			w.ad:switched()
			assert.same({
				"info: address: automatic writes: follow on, adopt on, controller OS 3.4.3 measured",
				"info: address: automatic writes: follow off, adopt off, controller OS 3.4.3 measured",
				"info: address: automatic writes: follow on, adopt on, controller OS 3.4.3 measured",
			}, lines(w))
		end)

		it("does not log for the replay of the properties before late init: the start logs it once", function()
			local w = moved_world(shipped({ os_version = "3.4.3", start = false }))
			w.ad:switched()
			assert.same({}, lines(w))
			w.ad:start("DIT_STARTUP")
			assert.equal(1, #lines(w))
		end)

		it("says `off` once the run has turned the writes off: two writes that did nothing, or ARP twice (G-10)", function()
			local w = moved_world(shipped({ os_version = "3.4.3" }))
			w.c4.set_throws = true
			candidate(w)
			run(w, 8000)
			w.fd.rejects = {}
			candidate(w)
			run(w, 8000)
			w.ad:switched()
			assert.equal("info: address: automatic writes: follow off, adopt off, controller OS 3.4.3 measured",
				lines(w)[#lines(w)])
			local a = moved_world(shipped({ os_version = "3.4.3", hosts = {} }))
			a.c4.mode = "nil"
			candidate(a, HOST2)
			run(a, 20000)
			candidate(a, HOST3)
			run(a, 20000)
			a.ad:switched()
			assert.equal("info: address: automatic writes: follow off, adopt off, controller OS 3.4.3 measured",
				lines(a)[#lines(a)])
		end)

		it("reads the version defensively: a text, a function, nothing, an empty text or a call that raises", function()
			local cases = {
				{ "3.4.3", "3.4.3" },
				{ function() return " 3.4.3.12345 " end, "3.4.3.12345" },
				{ false, "unknown" },
				{ "", "unknown" },
				{ function() error("GetVersionInfo: boom") end, "unknown" },
				{ function() return { version = "3.4.3" } end, "unknown" },
				{ 3.4, "3.4" },
			}
			for i, case in ipairs(cases) do
				local w = moved_world({ os_version_ctx = case[1] })
				local line = lines(w)[1]
				assert.truthy(line and line:find("controller OS " .. case[2] .. " measured", 1, true),
					i .. ": " .. tostring(line))
			end
		end)
	end)

	describe("on the fake runtime: the K3 switches of tests/helpers/fake_c4.lua", function()
		it("follows through a write that lands late and a GetDeviceMAC that lags behind it (K3a, K3b)", function()
			local w = fake_world({ address = HOST, hosts = { [HOST2] = MAC } })
			w.fc4.binding_write = fake.late(1500)
			w.fc4.arp_mode = fake.lags(2500)
			candidate(w)
			run(w, 20000)
			assert.equal(HOST2, w.c4.get())
			assert.equal(1, #w.c4.sets)
			assert.is_true(stored(w).wrote.confirmed)
			assert.is_true(w.ad:verified())
			assert.same({}, w.edits)
		end)

		it("reads a write that did nothing back as `write_refused`, and does not take it for an edit (K3a)", function()
			local w = fake_world({ address = HOST, hosts = { [HOST2] = MAC } })
			w.fc4.binding_write = "ignored"
			candidate(w)
			run(w, 8000)
			assert.equal(1, #w.c4.sets)
			assert.equal(HOST, w.c4.get())
			assert.equal("write_refused", offered(w).why)
			run(w, 2 * w.config.SYNC_MS)
			assert.same({}, w.edits)
			assert.is_nil(stored(w).pending)
		end)

		it("re-applies a write Composer's stale copy puts back inside REVERT_MS, once (K3e)", function()
			local w = fake_world({ address = HOST, hosts = { [HOST2] = MAC }, config = { REVERT_MS = 20000 } })
			w.fc4.composer_revert = 5000
			w.fc4.composer_revert_times = 1
			candidate(w)
			run(w, 4000)
			assert.equal(HOST2, w.c4.get())
			run(w, 12000)   -- Composer's copy puts HOST back after 5 s; the compare runs EDIT_SETTLE_MS after the callback
			assert.equal(HOST2, w.c4.get(), "written again")
			assert.same({}, w.edits)
			assert.equal("reapplied", w.records[#w.records].what)
			assert.equal(1, w.fc4.composer_reverts)
			assert.is_true(w.ad:verified())
			assert.is_nil(stored(w).pending)
		end)

		it("row 1: a restart in the middle of a follow confirms against the ARP table once up (§5.3)", function()
			local w = fake_world({ address = HOST, hosts = { [HOST2] = MAC } })
			candidate(w)
			run(w, 1500)   -- written; the first ARP read is due
			assert.equal(HOST2, w.c4.get())
			assert.is_false(stored(w).wrote.confirmed)
			local again = restarted(w)
			assert.is_false(again.ad:verified())
			assert.is_true(again.ad:settling())
			run(again, 8000)
			assert.is_true(again.ad:verified())
			assert.is_true(stored(again).wrote.confirmed)
			assert.same({ "address:follow" }, again.hints)
		end)

		it("row 1: a restart with the projector in standby (empty ARP table) waits, and ARP gets it out (CT3)", function()
			local w = fake_world({ address = HOST, hosts = { [HOST2] = MAC } })
			candidate(w)
			run(w, 1500)
			fake.arp_flush()   -- the controller's table is empty after the reboot
			fake.arp(HOST2, nil)
			local again = restarted(w)
			run(again, 15000)
			assert.is_false(again.ad:verified(), "no entry: not confirmed, and not a mismatch")
			assert.is_false(again.ad:settling())
			assert.equal(0, #again.c4.sets)
			fake.arp(HOST2, MAC, { cached = true, ttl_ms = 3600000 })   -- Control4 turns it on: the projector answers
			assert.is_false(again.contact())
			run(again, address.UNCONFIRMED_POLL_MS + 4000)
			assert.is_true(again.ad:verified())
			assert.is_true(again.contact())
		end)

		it("keeps a write that did not survive a restart as the dealer's while WRITE_SURVIVES is true (K3c)", function()
			local w = fake_world({ address = HOST, hosts = { [HOST2] = MAC } })
			w.fc4.binding_write = "memory_only"
			followed(w)
			assert.equal(HOST2, w.c4.get())
			assert.equal(HOST, fake.network_page(w.env, 6001), "the project file kept the old address")
			w.fc4.network[6001].address = fake.network_page(w.env, 6001)   -- Director restarts: the page's address is back
			local again = restarted(w)
			assert.equal("pending", again.ad:info().state)
		end)
	end)

	describe("lifecycle", function()
		it("stops: timers, the ladder and every callback", function()
			local w = new_world()
			w.ad:stop()
			run(w, 3600000)
			assert.equal(0, #w.searches)
			assert.is_false(w.fd:ladder_active())
			w.ad:edited()
			w.ad:sync()
			assert.is_false(candidate(w))
		end)

		it("starts once", function()
			local w = new_world()
			w.ad:start("DIT_UPDATING")
			assert.equal(1, #w.rows)
		end)

		it("restarts the ladder at every late init: a new object starts from its first step", function()
			local w = new_world()
			run(w, 8000)
			assert.equal(1, #w.searches)
			local again = new_world()
			run(again, 8000)
			assert.equal(1, #again.searches)
		end)

		it("logs addresses in full and a MAC only as its last two octets", function()
			local w = moved_world()
			followed(w)
			for _, line in ipairs(w.log.lines) do
				assert.is_nil(line:find(MAC, 1, true), line)
			end
		end)
	end)
end)
