-- projector/identity.lua (docs/v1-design.md §4.13, V16, V17, §3.11 awol.identity;
-- docs/edge-cases-projector.md A1 to A9): the MAC as the only identity, learned from ARP at the
-- dealer's address, the projector's report as the second source, the override, the check after
-- every silence, the hold until a click, the history, and MACs logged only shortened.
local identity = require("projector.identity")
local store = require("projector.store")
local config = require("projector.config")

local HOST, HOST2 = "10.0.2.160", "10.0.2.161"
local MAC, MAC2 = "00:00:5e:00:53:01", "00:00:5e:00:53:02"
local MAC_UPPER, MAC2_UPPER = "00:00:5E:00:53:01", "00:00:5E:00:53:02"
local T0 = 1764720000

local function new_log()
	local log = { lines = {} }
	for _, level in ipairs({ "error", "warn", "info", "debug" }) do
		log[level] = function(fmt, ...)
			local ok, msg = pcall(string.format, fmt, ...)
			log.lines[#log.lines + 1] = level .. ": " .. (ok and msg or tostring(fmt))
		end
	end
	function log.has(text)
		for _, line in ipairs(log.lines) do
			if line:find(text, 1, true) then return true end
		end
		return false
	end
	return log
end

local function new_db()
	local db = { values = {} }
	db.ctx = {
		get = function(key) return db.values[key] end,
		set = function(key, value) db.values[key] = value end,
		delete = function(key) db.values[key] = nil end,
		log = new_log(),
	}
	return db
end

-- A fake clock (milliseconds and epoch seconds move together) with one-shot timers.
local function new_clock()
	local clock = { ms = 0, timers = {} }
	function clock.epoch() return T0 + math.floor(clock.ms / 1000) end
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

-- The world identity sees through its ctx: the ARP table, the override row, the listener.
local function new_world(opts)
	opts = opts or {}
	local w = {
		clock = new_clock(), db = opts.db or new_db(), log = new_log(),
		arp = opts.arp, override = opts.override, address = opts.address or HOST,
		listening = opts.listening ~= false, search_result = opts.search_result,
		searches = 0, arp_reads = 0, changes = {}, project = opts.project,
		settling = false, waiters = {}, candidates = {}, owners = {},
	}
	w.store = store.new(w.db.ctx)
	w.store:load()
	function w.new()
		local ctx = {
			log = w.log, epoch = w.clock.epoch, timer = w.clock.timer, config = config, store = w.store,
			arp = function() w.arp_reads = w.arp_reads + 1 return w.arp end,
			override = function() return w.override or "" end,
			search = function(owner)
				w.searches = w.searches + 1
				w.owners[#w.owners + 1] = owner
				return w.search_result
			end,
			listening = function() return w.listening end,
			address = function() return w.address end,
			project = function() return w.project end,
			settling = function() return w.settling end,
			on_candidate = function(ip, mac, source) w.candidates[#w.candidates + 1] = { ip, mac, source } end,
			on_change = function(verdict, info) w.changes[#w.changes + 1] = { verdict = verdict, info = info } end,
		}
		-- address:when_settled(fn): fn runs once, at the end of the settle (opts.poll leaves it out, so a
		-- parked check has to poll settling()).
		if not opts.poll then
			ctx.when_settled = function(fn) w.waiters[#w.waiters + 1] = fn end
		end
		return identity.new(ctx)
	end
	-- The settle ends: settling() turns false and every waiter is called, as address:when_settled does.
	function w.release()
		w.settling = false
		local list = w.waiters
		w.waiters = {}
		for _, fn in ipairs(list) do fn() end
	end
	w.id = w.new()
	return w
end

-- check() and the verdict its done got.
local function check(w)
	local got = {}
	w.id:check(function(v) got[#got + 1] = v end)
	return got
end

-- A world whose store already knows MAC (learned on the first contact).
local function learned_world(opts)
	local w = new_world(opts)
	local arp = w.arp
	w.arp = MAC_UPPER
	assert.same({ "learned" }, check(w))
	w.arp = arp
	w.id:reset()
	return w
end

describe("projector.identity", function()
	describe("MAC text", function()
		it("normalises the forms a dealer or the controller writes, and refuses the rest", function()
			assert.equal(MAC, identity.normalize(MAC_UPPER))
			assert.equal(MAC, identity.normalize(" 00-00-5e-00-53-01 "))
			assert.equal(MAC, identity.normalize("00005E005301"))
			-- A group (multicast) address: the documentation MAC with the group bit set, built here
			-- so the text holds no address outside the documentation range.
			local group = string.format("%02x", 1) .. MAC:sub(3)
			for _, bad in ipairs({ "", "00:00:5e:00:53", "00:00:5e:00:53:01:02", "zz:00:5e:00:53:01",
				"00:00:00:00:00:00", "ff:ff:ff:ff:ff:ff", group, 42 }) do
				assert.is_nil(identity.normalize(bad), tostring(bad))
			end
			assert.equal("\226\128\166:53:01", identity.short(MAC))
		end)
	end)

	it("learns the MAC from the controller's ARP table after an exchange at the dealer's address (A8)", function()
		local w = new_world({ arp = MAC_UPPER })
		assert.is_nil(w.id:mac())
		assert.equal("unknown", w.id:verdict())
		assert.same({ "learned" }, check(w))
		assert.same({ MAC, "arp" }, { w.id:mac() })
		assert.is_false(w.id:held())
		local saved = w.store:get("awol.identity")
		assert.equal(MAC, saved.mac)
		assert.equal("arp", saved.how)
		assert.equal(T0, saved.at)
		assert.same({ { ["until"] = T0 } }, saved.history, "a first learning is undoable")
		assert.equal("learned", w.changes[#w.changes].verdict)
	end)

	it("never learns from the projector's report, nor from another address", function()
		local w = new_world({ arp = nil })
		w.id:report(HOST, MAC_UPPER)
		w.id:report(HOST2, MAC2_UPPER)
		assert.is_nil(w.id:mac())
		assert.same({ "unverified" }, check(w), "no ARP entry: nothing to learn, not a hold")
		assert.is_nil(w.id:mac())
		assert.is_false(w.id:held())
		assert.is_nil(w.store:get("awol.identity"))
	end)

	it("confirms the same projector when ARP shows the MAC in use, without a search", function()
		local w = learned_world({ arp = MAC_UPPER })
		assert.same({ "same" }, check(w))
		assert.equal(0, w.searches)
		assert.is_false(w.id:held())
	end)

	it("calls a missing ARP entry unverified and does not hold (N3)", function()
		local w = learned_world({ arp = nil })
		assert.same({ "unverified" }, check(w))
		assert.is_false(w.id:held())
		assert.same({ MAC, "arp" }, { w.id:mac() }, "the stored MAC still wakes the projector")
	end)

	it("lets a typed MAC Address Override win over the learned MAC", function()
		local w = learned_world({ arp = MAC_UPPER })
		w.override = "00-00-5E-00-53-02"
		assert.same({ MAC2, "override" }, { w.id:mac() })
		w.arp = MAC2_UPPER
		assert.same({ "same" }, check(w))
		w.id:reset()
		w.arp = MAC_UPPER
		assert.same({}, check(w), "ARP shows the learned MAC, not the typed one: a doubt")
		w.id:report(HOST, MAC_UPPER)
		assert.equal("mismatch", w.id:verdict())
		assert.is_true(w.id:held())
		assert.equal(MAC, w.store:get("awol.identity").mac, "the override is never written over the stored MAC")
		w.override = "not a MAC"
		assert.same({ MAC, "arp" }, { w.id:mac() })
		assert.is_true(w.log.has("MAC Address Override is not a MAC address"))
	end)

	it("takes the projector's own report from the bound address as the second source (Wi-Fi, A6)", function()
		local w = learned_world({ arp = MAC2_UPPER })
		local before = w.searches
		local got = check(w)
		assert.same({}, got, "waiting for the report")
		assert.equal(before + 1, w.searches)
		assert.is_true(w.id:held(), "held while in doubt")
		assert.is_true(w.id:info().checking)
		w.id:report(HOST2, MAC2_UPPER)
		assert.same({}, got, "a report from another address does not decide")
		w.id:report(HOST, MAC_UPPER)
		assert.same({ "same" }, got)
		assert.is_false(w.id:held())
		local info = w.id:info()
		assert.is_true(info.wifi)
		assert.equal(MAC2, info.arp)
		assert.equal(MAC, info.reported)
		assert.same({ MAC, "arp" }, { w.id:mac() }, "the wake MAC is kept")
		w.id:reset()
		w.clock.advance(1000)
		assert.same({ "same" }, check(w), "an ARP MAC the report vouched for needs no new search")
		assert.equal(before + 1, w.searches)
	end)

	it("holds every state-changing command when ARP and the report both show another device (A2)", function()
		local w = learned_world({ arp = MAC2_UPPER })
		local got = check(w)
		w.id:report(HOST, MAC2_UPPER)
		assert.same({ "mismatch" }, got)
		assert.is_true(w.id:held())
		local info = w.id:info()
		assert.equal(MAC, info.stored)
		assert.equal(MAC2, info.arp)
		assert.equal(MAC2, info.reported)
		assert.equal(MAC, w.store:get("awol.identity").mac, "a mismatch never overwrites the stored MAC")
	end)

	it("holds when no report comes within IDENTITY_REPORT_MS", function()
		local w = learned_world({ arp = MAC2_UPPER })
		local got = check(w)
		w.clock.advance(config.IDENTITY_REPORT_MS - 1)
		assert.same({}, got)
		w.clock.advance(1)
		assert.same({ "mismatch" }, got)
		assert.is_true(w.id:held())
	end)

	it("holds on an ARP mismatch alone when no listener is bound (V16)", function()
		local w = learned_world({ arp = MAC2_UPPER, listening = false })
		local before = w.searches
		assert.same({ "mismatch" }, check(w))
		assert.equal(before, w.searches, "no search without the listener")
		assert.is_true(w.id:held())
	end)

	it("holds when the search could not be sent", function()
		local w = learned_world({ arp = MAC2_UPPER, search_result = false })
		assert.same({ "mismatch" }, check(w))
		assert.is_true(w.id:held())
	end)

	it("checks the identity after every silence before any state-changing command, and only a click or the "
		.. "right projector releases a hold", function()
		local w = learned_world({ arp = MAC_UPPER })
		assert.same({ "same" }, check(w))
		w.id:reset()
		assert.equal("unknown", w.id:verdict(), "after a silence: not verified")
		local reads = w.arp_reads
		w.arp = MAC2_UPPER
		local got = check(w)
		assert.equal(reads + 1, w.arp_reads, "ARP read again at the first answer")
		w.clock.advance(config.IDENTITY_REPORT_MS)
		assert.same({ "mismatch" }, got)
		w.id:reset()
		assert.is_true(w.id:held(), "a silence does not release a hold")
		assert.equal("mismatch", w.id:verdict())
		w.arp = nil
		assert.same({ "mismatch" }, check(w), "an absent ARP entry does not release it")
		assert.is_true(w.id:held())
		w.clock.advance(24 * 3600 * 1000)
		assert.is_true(w.id:held(), "nor does time")
		w.id:reset()
		w.arp = MAC_UPPER
		assert.same({ "same" }, check(w), "the right projector answers again (§10.3)")
		assert.is_false(w.id:held())
	end)

	it("releases the hold on Use This Projector, keeps the old MAC in history, and Use Previous Projector "
		.. "undoes it", function()
		local w = learned_world({ arp = MAC2_UPPER })
		check(w)
		w.id:report(HOST, MAC2_UPPER)
		assert.is_true(w.id:held())
		local done = w.id:accept_current()
		assert.same({ mac = MAC2, previous = MAC }, done)
		assert.is_false(w.id:held())
		assert.equal("same", w.id:verdict())
		assert.same({ MAC2, "accepted" }, { w.id:mac() })
		local saved = w.store:get("awol.identity")
		assert.equal(MAC2, saved.mac)
		assert.equal("accepted", saved.how)
		assert.equal(MAC, saved.history[1].mac)
		local back = w.id:use_previous()
		assert.same({ mac = MAC, previous = MAC2 }, back)
		assert.same({ MAC, "accepted" }, { w.id:mac() })
		assert.equal(MAC2, w.store:get("awol.identity").history[1].mac, "undoing is undoable")
		assert.is_true(w.id:held(), "the device at the address is again not this projector")
	end)

	it("accepts the wired MAC the projector reports over its ARP MAC", function()
		local w = learned_world({ arp = "00:00:5E:00:53:03" })
		check(w)
		w.id:report(HOST, MAC2_UPPER)
		assert.equal(MAC2, w.id:accept_current().mac)
	end)

	it("refuses Use This Projector when nothing answers, and Use Previous Projector without a history", function()
		local w = new_world({ arp = nil })
		assert.same({ nil, "nothing answers at the address" }, { w.id:accept_current() })
		assert.same({ nil, "no previous projector" }, { w.id:use_previous() })
	end)

	it("undoes a first learning with Use Previous Projector", function()
		local w = learned_world({ arp = MAC_UPPER })
		assert.same({ mac = nil, previous = MAC }, w.id:use_previous())
		assert.is_nil(w.id:mac())
		assert.is_nil(w.store:get("awol.identity").mac)
		assert.equal(MAC, w.store:get("awol.identity").history[1].mac)
	end)

	it("keeps at most three previous MACs", function()
		local w = learned_world({ arp = MAC_UPPER })
		for i = 2, 6 do
			w.arp = string.format("00:00:5e:00:53:%02x", i)
			w.id:reset()
			check(w)
			w.clock.advance(config.IDENTITY_REPORT_MS)
			assert.is_table(w.id:accept_current())
		end
		local history = w.store:get("awol.identity").history
		assert.equal(3, #history)
		assert.equal("00:00:5e:00:53:05", history[1].mac)
		assert.equal("00:00:5e:00:53:03", history[3].mac)
	end)

	it("sends at most one search per SRCH_MIN_GAP_MS for its checks", function()
		local w = learned_world({ arp = MAC2_UPPER })
		local first = w.searches
		check(w)
		assert.equal(first + 1, w.searches)
		w.clock.advance(config.IDENTITY_REPORT_MS)
		w.id:reset()
		w.clock.advance(60000)
		assert.same({ "mismatch" }, check(w), "inside the gap: no search, ARP alone holds")
		assert.equal(first + 1, w.searches)
		assert.is_nil(w.id.locate, "locate is gone: the address module owns the searches after a failed wake")
		w.clock.advance(config.SRCH_MIN_GAP_MS)
		w.id:reset()
		check(w)
		assert.equal(first + 2, w.searches, "after the gap, one more")
	end)

	it("never moves the address: the MAC in use reported from another address only says where it is (A1)", function()
		local w = learned_world({ arp = nil })
		w.id:report(HOST2, MAC_UPPER)
		assert.equal(HOST2, w.id:info().moved)
		assert.equal(HOST, w.address)
		assert.is_true(w.log.has("announced itself at " .. HOST2 .. ", not at " .. HOST))
		assert.same({}, w.store:get("awol.identity").history[2] or {}, "nothing was learned from it")
		w.id:report(HOST2, MAC2_UPPER)
		assert.equal(HOST2, w.id:info().moved, "another projector's report changes nothing")
		w.address = HOST2
		assert.is_nil(w.id:info().moved, "cleared once the dealer typed the address")
	end)

	it("logs a MAC only as its last two octets", function()
		local w = learned_world({ arp = MAC2_UPPER })
		check(w)
		w.id:report(HOST, MAC2_UPPER)
		w.id:accept_current()
		w.id:use_previous()
		w.id:report(HOST2, MAC_UPPER)
		w.override = "garbage"
		w.id:mac()
		assert.is_true(w.log.has("\226\128\166:53:01"))
		assert.is_true(w.log.has("\226\128\166:53:02"))
		for _, line in ipairs(w.log.lines) do
			local lower = line:lower()
			assert.is_nil(lower:find("00:00:5e:00:53", 1, true), line)
			assert.is_nil(lower:find("00005e0053", 1, true), line)
		end
	end)

	it("keeps the identity strings and says when the firmware changed (S5)", function()
		local w = learned_world({ arp = MAC_UPPER })
		assert.is_nil(w.id:strings({ model = "LTV-3500Pro", sver = "V1.00.1A.20250506", name = "AWOL", clss = "CLASS2" }))
		assert.is_nil(w.id:strings({ model = "LTV-3500Pro", sver = "V1.00.1A.20250506", name = "Example Projector" }))
		assert.equal("changed", w.id:strings({ sver = "V1.00.1B.20260101" }))
		local saved = w.store:get("awol.identity")
		assert.same({ "LTV-3500Pro", "V1.00.1B.20260101", "Example Projector" }, { saved.model, saved.sver, saved.name })
		local info = w.id:info()
		assert.equal("ltv", info.family)
		assert.equal("Example Projector", info.name, "a rename is shown, never keyed on (A9)")
		assert.is_false(w.id:held())
	end)

	it("holds commands to another AWOL line and refuses to accept it (A4)", function()
		local w = learned_world({ arp = MAC_UPPER })
		w.id:strings({ model = "Aetherion", clss = "2" })
		assert.equal("other", w.id:info().family)
		assert.is_true(w.id:held())
		local ok, why = w.id:accept_current()
		assert.is_nil(ok)
		assert.matches("another AWOL line", why)
		w.id:strings({ clss = "CLASS2" })
		assert.is_false(w.id:held(), "the LTV answers again")
	end)

	it("keeps the learned MAC across a restart and restores it from the saved project when the store came back "
		.. "empty (L13, L15)", function()
		local w = learned_world({ arp = MAC_UPPER })
		local again = identity.new({ log = w.log, epoch = w.clock.epoch, timer = w.clock.timer, config = config,
			store = store.new(w.db.ctx) })
		assert.same({ MAC, "arp" }, { again:mac() })
		local empty = new_world({ project = MAC .. " (learned 2026-12-03 from the controller's ARP table)" })
		assert.same({ MAC, "project" }, { empty.id:mac() })
		assert.equal("project", empty.store:get("awol.identity").how)
		local short = new_world({ project = "stored \226\128\166:53:01 \194\183 ARP \226\128\166:53:02" })
		assert.is_nil(short.id:mac(), "a shortened MAC is not a MAC")
	end)

	it("holds every state-changing command until a click while reads continue (through projector/queue.lua)",
		function()
		local has_queue, queue = pcall(require, "projector.queue")
		if not has_queue then
			pending("projector/queue.lua does not load yet: " .. tostring(queue))
			return
		end
		local w = learned_world({ arp = MAC2_UPPER, listening = false })
		check(w)
		assert.is_true(w.id:held())
		local sent = {}
		local transport = {
			usable = function() return true end,
			pjlink = function(_, line, _, done)
				sent[#sent + 1] = line
				w.clock.timer(1, function()
					done({ server = "pjlink", outcome = "replied", written = true, reply = { value = "31" } })
				end)
			end,
			k01 = function() error("not used") end,
			probe = function() error("not used") end,
		}
		local q = queue.new({ now = function() return w.clock.ms end, timer = w.clock.timer, log = w.log,
			config = config, transport = transport, identity = w.id })
		local results = {}
		local function job(op, kind, line, changes)
			return { op = op, kind = kind, prio = "user", pjlink = line, changes_state = changes,
				done = function(r) results[#results + 1] = { op, r.outcome } end }
		end
		local refused = { q:submit(job("input_set", "absolute", "%1INPT 32\r", true)) }
		assert.same({ nil, "identity held", "identity_held" }, refused)
		assert.is_not_nil(q:submit(job("input_read", "query", "%1INPT ?\r", false)))
		w.clock.advance(10)
		assert.same({ "%1INPT ?\r" }, sent, "the read goes out, the input does not")
		assert.same({ { "input_read", "replied" } }, results)
		assert.is_table(w.id:accept_current())
		assert.is_not_nil(q:submit(job("input_set", "absolute", "%1INPT 32\r", true)))
		w.clock.advance(10)
		assert.same({ "%1INPT ?\r", "%1INPT 32\r" }, sent, "released by the click")
		q:stop()
	end)

	describe("end to end through the fake runtime, the listener and the fake projector", function()
		local fake = require("helpers.fake_c4")
		local fake_projector = require("helpers.fake_projector")
		local listener = require("projector.listener")
		local c4, env, pj, l, id, log, override

		local function rig()
			c4, env = fake.install_c4()
			pj = fake_projector.new({})
			pj:attach(fake)
			log, override = new_log(), ""
			local function timer(ms, fn)
				local t = C4:SetTimer(ms, function() fn() end)
				return { cancel = function() t:Cancel() end }
			end
			l = listener.new({
				log = log, config = config, timer = timer, now = function() return C4:GetTime() end,
				create = function(port, delim, udp) return C4:CreateServer(port, delim, udp) end,
				destroy = function(port) C4:DestroyServer(port) end,
				broadcast = function(payload, port) C4:SendBroadcast(payload, port) end,
				address = function() return C4:GetBindingAddress(6001) end,
				mac = function() return id:mac() end,
				on_hint = function() end,
				on_ackn = function(ip, mac) id:report(ip, mac) end,
			})
			id = identity.new({
				log = log, config = config, timer = timer,
				epoch = function() return math.floor(C4:GetTime() / 1000) end,
				store = store.new({
					get = function(key) return C4:PersistGetValue(key) end,
					set = function(key, value) C4:PersistSetValue(key, value) end,
					delete = function(key) C4:PersistDeleteValue(key) end,
					log = log,
				}),
				arp = function() return C4:GetDeviceMAC(6001) end,   -- API 32_serial_network_device/_7-GetDeviceMAC.md
				override = function() return override end,
				search = function() return l:search() end,
				listening = function() return l:status().bound end,
				address = function() return C4:GetBindingAddress(6001) end,
			})
			env.OnServerDataIn = function(handle, data, ip, port) l:data_in(handle, data, ip, port) end
			l:start()
			c4.advance(0)
		end

		after_each(function()
			fake.set_net_transport(nil)
		end)

		it("confirms the projector when ARP shows another MAC and its own search reply the one in use (§11.4)",
			function()
			rig()
			override = MAC_UPPER                                 -- the fake's MAC, typed in the override
			fake.identify_network(env, 6001, HOST, "00:00:5E:00:53:99")   -- ARP: another interface
			local got = {}
			id:check(function(v) got[#got + 1] = v end)
			assert.is_true(id:held())
			c4.advance(config.IDENTITY_REPORT_MS)
			assert.same({ "same" }, got)
			assert.is_false(id:held())
			assert.is_true(id:info().wifi)
			assert.same({ { "%2SRCH\r", 4352 } }, c4.calls_to("SendBroadcast"))
			assert.same({}, c4.calls_to("SetBindingAddress"), "the address is never moved")
		end)

		it("holds a replaced unit until Use This Projector, which learns its reported MAC (A3)", function()
			rig()
			fake.identify_network(env, 6001, HOST, MAC_UPPER)
			id:check()
			assert.equal("learned", id:verdict())
			id:reset()
			pj:event("replace_unit", { mac = MAC2, settings = "kept" })
			fake.set_device_mac(env, 6001, MAC2_UPPER)
			id:check()
			c4.advance(config.IDENTITY_REPORT_MS)
			assert.equal("mismatch", id:verdict())
			assert.is_true(id:held())
			assert.equal(MAC2, id:info().reported)
			assert.equal(MAC, C4:PersistGetValue("awol.identity").mac)
			assert.equal(MAC2, id:accept_current().mac)
			assert.equal(MAC2, C4:PersistGetValue("awol.identity").mac)
			assert.equal(MAC, C4:PersistGetValue("awol.identity").history[1].mac)
			assert.same({}, c4.calls_to("SetBindingAddress"))
			assert.same({}, pj:actions(), "nothing that changes the projector was sent")
		end)
	end)

	describe("the pieces of finding and following the address (V46, address-follow §12.3)", function()
		-- A device that has never held an address: no MAC, no ARP entry until the write.
		local function armed_world(opts)
			opts = opts or {}
			opts.address = opts.address or HOST
			return new_world(opts)
		end

		it("asks the listener for its search under the owner name identity", function()
			local w = learned_world({ arp = MAC2_UPPER })
			check(w)
			assert.same({ "identity" }, w.owners)
		end)

		it("arp_now is a pure read: normalised, no verdict, nothing recorded", function()
			local w = learned_world({ arp = MAC2_UPPER })
			local n = #w.changes
			assert.equal(MAC2, w.id:arp_now())
			assert.is_nil(w.id:info().arp, "not remembered as the last check's ARP MAC")
			assert.equal("unknown", w.id:verdict())
			assert.equal(n, #w.changes, "and nobody was told")
			w.arp = nil
			assert.is_nil(w.id:arp_now())
		end)

		it("takes an adopted MAC as tentative: in memory, how ackn, never persisted before it is settled", function()
			local w = armed_world({ arp = nil })
			assert.is_true(w.id:adopt(MAC2_UPPER))
			assert.same({ MAC2, "ackn" }, { w.id:mac() })
			local info = w.id:info()
			assert.equal(MAC2, info.tentative)
			assert.is_nil(info.stored, "nothing is stored yet")
			assert.is_nil(w.store:get("awol.identity"), "a restart in the middle loses it; the address record restores it")
			assert.is_true(w.log.has("adopting MAC \226\128\166:53:02"))
			assert.equal(MAC2, w.changes[#w.changes].info.tentative, "the surface is told")
			assert.same({ nil, "not a MAC address" }, { w.id:adopt("nonsense") })
		end)

		it("refuses to adopt another MAC for a device that has one, and accepts the same one", function()
			local w = learned_world({ arp = MAC_UPPER })
			assert.same({ nil, "this device already has a MAC" }, { w.id:adopt(MAC2) })
			assert.is_nil(w.id:info().tentative)
			assert.is_true(w.id:adopt(MAC), "the override that names the unit can be adopted")
			assert.same({ MAC, "arp" }, { w.id:mac() }, "the stored MAC still outranks it")
		end)

		it("takes back the vouches for a MAC it adopts: the Wi-Fi allowance does not apply to an adoption", function()
			local w = learned_world({ arp = MAC2_UPPER })
			check(w)
			w.id:report(HOST, MAC_UPPER)
			assert.is_true(w.id:vouched(MAC, MAC2))
			w.id:reset()
			assert.is_true(w.id:adopt(MAC))
			assert.is_false(w.id:vouched(MAC, MAC2))
			assert.same({ "mismatch" }, check(w), "ARP shows another MAC and the pair is no longer vouched for")
		end)

		it("checks a tentative MAC strictly: ARP equal confirms it, another MAC is a mismatch, never learned", function()
			local w = armed_world({ arp = MAC2_UPPER })
			w.id:adopt(MAC2)
			assert.same({ "same" }, check(w))
			assert.is_false(w.id:held())
			local other = armed_world({ arp = "00:00:5E:00:53:03" })
			other.id:adopt(MAC2)
			local searches = other.searches
			assert.same({ "mismatch" }, check(other), "decided at once: no search, no waiting for a report")
			assert.equal(searches, other.searches)
			assert.is_true(other.id:held())
			assert.is_false(other.id:info().checking)
			assert.is_nil(other.id:info().stored, "the wrong host is never learned")
			assert.is_nil(other.store:get("awol.identity"))
			assert.is_true(other.log.has("state-changing commands held"))
		end)

		it("calls a tentative MAC unverified, not a hold, while ARP has no entry (the projector in standby, CT3)",
			function()
			local w = armed_world({ arp = nil })
			w.id:adopt(MAC2)
			assert.same({ "unverified" }, check(w))
			assert.is_false(w.id:held())
			assert.same({ MAC2, "ackn" }, { w.id:mac() }, "kept, so the next check at the address decides")
		end)

		it("never vouches for a tentative MAC: the report from the address under test changes nothing (AF7, AF12)",
			function()
			local w = armed_world({ arp = "00:00:5E:00:53:03" })
			w.id:adopt(MAC2)
			w.id:report(HOST, MAC2_UPPER)             -- a forger's report: the very address being tested
			assert.same({ "mismatch" }, check(w))
			assert.is_false(w.id:vouched(MAC2, "00:00:5e:00:53:03"))
			assert.is_false(w.id:info().wifi, "it is not shown as another interface either")
			w.id:reset()
			w.id:report(HOST, MAC2_UPPER)
			assert.same({ "mismatch" }, check(w), "still strict with the report in hand")
			assert.is_true(w.id:held())
		end)

		it("settles an adopted MAC: persisted with how ackn, history as a first learning, no verdict of its own",
			function()
			local w = armed_world({ arp = MAC2_UPPER })
			assert.same({ nil, "nothing was adopted" }, { w.id:settle_adopted() })
			w.id:adopt(MAC2)
			assert.is_true(w.id:settle_adopted())
			local saved = w.store:get("awol.identity")
			assert.equal(MAC2, saved.mac)
			assert.equal("ackn", saved.how)
			assert.equal(T0, saved.at)
			assert.same({ { ["until"] = T0 } }, saved.history, "undoable like a learned MAC")
			assert.is_nil(w.id:info().tentative)
			assert.same({ MAC2, "ackn" }, { w.id:mac() })
			assert.equal("unknown", w.id:verdict(), "the address module resets and checks next")
			assert.same({ "same" }, check(w))
			assert.same({ nil, "nothing was adopted" }, { w.id:settle_adopted() }, "once only")
		end)

		it("drops a tentative MAC the dealer's own address outranks: back to no MAC, the hold gone", function()
			local w = armed_world({ arp = "00:00:5E:00:53:03" })
			w.id:adopt(MAC2)
			check(w)
			assert.is_true(w.id:held())
			assert.is_false(w.id:drop_adopted("00:00:5e:00:53:09"), "another MAC is not this adoption")
			assert.is_true(w.id:held())
			assert.is_true(w.id:drop_adopted(MAC2_UPPER))
			assert.is_nil(w.id:mac())
			assert.is_false(w.id:held())
			assert.equal("unknown", w.id:verdict())
			assert.same({ "learned" }, check(w), "the dealer's address is learned as for any device (A8)")
			assert.same({ "00:00:5e:00:53:03", "arp" }, { w.id:mac() })
		end)

		it("takes a settled adopted MAC back, keeps it in history, and Use Previous Projector brings it back", function()
			local w = armed_world({ arp = MAC2_UPPER })
			w.id:adopt(MAC2)
			w.id:settle_adopted()
			assert.is_true(w.id:drop_adopted(MAC2))
			assert.is_nil(w.id:mac())
			local saved = w.store:get("awol.identity")
			assert.is_nil(saved.mac)
			assert.equal(MAC2, saved.history[1].mac, "history is kept")
			assert.same({ mac = MAC2, previous = nil }, w.id:use_previous())
			assert.same({ MAC2, "accepted" }, { w.id:mac() })
			assert.is_false(w.id:drop_adopted(), "an accepted MAC is never dropped: only an adopted one is")
			assert.is_false(armed_world({}).id:drop_adopted(), "nothing to drop")
		end)

		it("never drops a learned MAC, and a typed override keeps the verdict it outranks", function()
			local w = learned_world({ arp = MAC_UPPER })
			assert.is_false(w.id:drop_adopted(MAC))
			assert.same({ MAC, "arp" }, { w.id:mac() })
			local o = armed_world({ arp = MAC2_UPPER })
			o.override = MAC2
			o.id:adopt(MAC2)
			assert.same({ "same" }, check(o))
			assert.is_true(o.id:drop_adopted(MAC2))
			assert.equal("same", o.id:verdict(), "the override is still the MAC in use")
			assert.same({ MAC2, "override" }, { o.id:mac() })
		end)

		it("parks a check while the address settles, and runs it when the settle ends (AF26)", function()
			local w = learned_world({ arp = MAC_UPPER })
			w.settling = true
			local reads = w.arp_reads
			local got = check(w)
			assert.same({}, got)
			assert.equal(reads, w.arp_reads, "nothing is read from the host that is not yet verified")
			assert.is_true(w.id:info().parked)
			assert.is_false(w.id:held(), "a parked check does not hold: the queue parks the jobs itself")
			local more = check(w)
			assert.equal(1, #w.waiters, "one wake-up for every check that came meanwhile")
			w.release()
			assert.same({ "same" }, got)
			assert.same({ "same" }, more)
			assert.equal(reads + 1, w.arp_reads, "one check, not two")
			assert.is_false(w.id:info().parked)
		end)

		it("keeps a parked check across reset, and runs it against what ARP shows then", function()
			local w = learned_world({ arp = MAC2_UPPER, search_result = false })
			w.settling = true
			local got = check(w)
			w.id:reset()
			assert.same({}, got)
			w.arp = MAC_UPPER                         -- the write is confirmed: ARP shows the stored MAC
			w.release()
			assert.same({ "same" }, got)
		end)

		it("polls settling() when the address module offers no when_settled, and gives up after SETTLE_MAX_MS",
			function()
			local w = learned_world({ arp = MAC_UPPER, poll = true })
			w.settling = true
			local got = check(w)
			w.clock.advance(identity.SETTLE_POLL_MS * 3)
			assert.same({}, got)
			w.settling = false
			w.clock.advance(identity.SETTLE_POLL_MS)
			assert.same({ "same" }, got)
			local stuck = learned_world({ arp = MAC_UPPER, poll = true })
			stuck.settling = true
			local late = check(stuck)
			stuck.clock.advance(config.SETTLE_MAX_MS - identity.SETTLE_POLL_MS)
			assert.same({}, late)
			stuck.clock.advance(identity.SETTLE_POLL_MS)
			assert.same({ "same" }, late, "never parked for ever")
		end)

		it("runs a parked check at once when when_settled calls back at once, and polls when it raises", function()
			local w = learned_world({ arp = MAC_UPPER })
			local id = identity.new({
				log = w.log, epoch = w.clock.epoch, timer = w.clock.timer, config = config, store = w.store,
				arp = function() return MAC_UPPER end, address = function() return HOST end,
				settling = function() return true end,
				when_settled = function(fn) fn() end,
			})
			local got = {}
			id:check(function(v) got[#got + 1] = v end)
			assert.same({ "same" }, got, "the settle had already ended")
			assert.is_false(id:info().parked)
			local broken = identity.new({
				log = w.log, epoch = w.clock.epoch, timer = w.clock.timer, config = config, store = w.store,
				arp = function() return MAC_UPPER end, address = function() return HOST end,
				settling = function() return w.settling end,
				when_settled = function() error("boom") end,
			})
			w.settling = true
			local later = {}
			broken:check(function(v) later[#later + 1] = v end)
			assert.is_true(w.log.has("when_settled failed"))
			w.settling = false
			w.clock.advance(identity.SETTLE_POLL_MS)
			assert.same({ "same" }, later, "the poll took over")
		end)

		it("drops a parked check silently when it is stopped", function()
			local w = learned_world({ arp = MAC_UPPER })
			w.settling = true
			local got = check(w)
			w.id:stop()
			w.release()
			assert.same({}, got)
			local p = learned_world({ arp = MAC_UPPER, poll = true })
			p.settling = true
			local polled = check(p)
			p.id:stop()
			p.clock.advance(60000)
			assert.same({}, polled)
		end)

		it("does not take a report from the bound address as evidence while the address settles (AF21)", function()
			local w = learned_world({ arp = MAC2_UPPER })
			w.settling = true
			w.id:report(HOST, MAC_UPPER)               -- from the host that has just been written: unverified
			assert.is_nil(w.id:info().reported)
			assert.is_true(w.log.has("ignored while the address is settling"))
			w.release()
			local before = w.searches
			assert.same({}, check(w), "no report in hand: it asks for one itself")
			assert.equal(before + 1, w.searches)
			assert.is_false(w.id:vouched(MAC, MAC2), "nothing was vouched for")
		end)

		describe("a doubt that is waiting when the address starts to settle (AF21, AF26)", function()
			-- A Wi-Fi unit: ARP shows another MAC than the one in use, the report will say it is the same one.
			local function doubt(opts)
				local w = learned_world(opts or { arp = MAC2_UPPER })
				local got = check(w)
				assert.is_true(w.id:info().checking, "a doubt is out, with its search")
				w.settling = true                          -- the address module has begun to write
				return w, got
			end

			it("is not ended as a mismatch for want of a report that could not have counted: it waits, held", function()
				local w, got = doubt()
				local searches = w.searches
				w.id:report(HOST, MAC_UPPER)               -- ignored as evidence, and kept for the end of the settle
				assert.is_nil(w.id:info().reported)
				w.clock.advance(config.IDENTITY_REPORT_MS)
				assert.same({}, got, "no verdict while the settle runs")
				assert.is_true(w.id:held(), "and the hold of a doubt stays")
				assert.is_true(w.id:info().checking)
				assert.is_true(w.log.has("the doubt about"))
				w.clock.advance(10 * 60000)
				assert.same({}, got, "it waits for the settle, not for a clock")
				w.release()
				assert.same({ "same" }, got, "the address is the one the doubt began at: the report counts now")
				assert.is_false(w.id:held())
				assert.equal(MAC, w.id:info().reported)
				assert.is_true(w.id:vouched(MAC, MAC2), "an address the dealer chose: the pair is remembered")
				assert.equal(searches, w.searches, "and no second search was needed (the 300 s gap would have refused it)")
			end)

			it("ends as the mismatch it would have been when no report came, with no new search", function()
				local w, got = doubt()
				w.clock.advance(config.IDENTITY_REPORT_MS)
				assert.same({}, got)
				local searches = w.searches
				w.release()
				assert.same({ "mismatch" }, got)
				assert.is_true(w.id:held())
				assert.equal(searches, w.searches)
			end)

			it("takes a report that is not the MAC in use, or that came from another address, as no report", function()
				local w, got = doubt()
				w.id:report(HOST, MAC2_UPPER)              -- another projector's MAC, from the bound address
				w.clock.advance(config.IDENTITY_REPORT_MS)
				w.release()
				assert.same({ "mismatch" }, got, "a report of another MAC decides: not this projector")
				local other, got2 = doubt()
				other.id:report(HOST2, MAC_UPPER)          -- from another address: a candidate, never this doubt's answer
				other.clock.advance(config.IDENTITY_REPORT_MS)
				other.release()
				assert.same({ "mismatch" }, got2)
				assert.equal(HOST2, other.candidates[1][1])
			end)

			it("makes no verdict when the address changed meanwhile: the doubt was about another host", function()
				local w, got = doubt()
				w.id:report(HOST, MAC_UPPER)
				w.clock.advance(config.IDENTITY_REPORT_MS)
				w.address = HOST2                          -- a write that stayed
				w.release()
				assert.same({ "unknown" }, got)
				assert.is_false(w.id:held(), "nothing is held for a host nobody checked")
				assert.is_nil(w.id:info().reported)
				assert.is_false(w.id:vouched(MAC, MAC2))
			end)

			it("gives up after SETTLE_MAX_MS without a when_settled, and never trusts the report then", function()
				local w, got = doubt({ arp = MAC2_UPPER, poll = true })
				w.id:report(HOST, MAC_UPPER)
				w.clock.advance(config.IDENTITY_REPORT_MS)
				assert.same({}, got)
				w.clock.advance(config.SETTLE_MAX_MS)
				assert.same({ "mismatch" }, got, "the settle never ended: the host stays unverified")
				assert.is_false(w.id:vouched(MAC, MAC2))
				local ends, got2 = doubt({ arp = MAC2_UPPER, poll = true })
				ends.id:report(HOST, MAC_UPPER)
				ends.clock.advance(config.IDENTITY_REPORT_MS)
				ends.settling = false
				ends.clock.advance(identity.SETTLE_POLL_MS)
				assert.same({ "same" }, got2, "the poll saw it end")
			end)

			it("is ended silently by reset and by stop, and a settle that ends later finds nothing to do", function()
				local w, got = doubt()
				w.clock.advance(config.IDENTITY_REPORT_MS)
				w.id:reset()
				assert.same({ "unknown" }, got, "reset ends a doubt as it always did")
				assert.is_false(w.id:info().checking)
				w.release()
				assert.same({ "unknown" }, got)
				local s, got2 = doubt({ arp = MAC2_UPPER, poll = true })
				s.clock.advance(config.IDENTITY_REPORT_MS)
				s.id:stop()
				s.clock.advance(config.SETTLE_MAX_MS + 1000)
				assert.same({}, got2)
				local t, got3 = doubt()
				t.clock.advance(config.IDENTITY_REPORT_MS)
				t.id:stop()
				t.release()
				assert.same({}, got3)
			end)

			it("keeps what a report from an address the driver wrote says to itself: no vouch is remembered", function()
				local w, got = doubt()
				w.id:set_chosen(false)
				w.id:report(HOST, MAC_UPPER)
				w.clock.advance(config.IDENTITY_REPORT_MS)
				w.release()
				assert.same({ "same" }, got)
				assert.is_false(w.id:vouched(MAC, MAC2))
				assert.is_true(w.log.has("not remembered, the address is not one the dealer chose"))
			end)
		end)

		it("remembers a vouch only while the address is one the dealer chose (address-follow AF7, AF19)", function()
			local w = learned_world({ arp = MAC2_UPPER })
			assert.is_true(w.id:info().chosen, "v1's rule until the address module says otherwise")
			w.id:set_chosen(false)
			assert.is_false(w.id:info().chosen)
			check(w)
			w.id:report(HOST, MAC_UPPER)
			assert.is_false(w.id:vouched(MAC, MAC2), "an address the driver wrote: the report decides this check only")
			assert.is_false(w.id:held())
			w.id:reset()
			w.clock.advance(config.SRCH_MIN_GAP_MS)
			local before = w.searches
			assert.same({}, check(w), "so the next check asks again")
			assert.equal(before + 1, w.searches)
			w.id:set_chosen(true)                      -- the dealer clicked Use This Address, or typed one
			w.id:report(HOST, MAC_UPPER)
			assert.is_true(w.id:vouched(MAC, MAC2))
			w.id:set_chosen(false)
			assert.is_true(w.id:vouched(MAC, MAC2), "what was recorded at an address the dealer chose stays")
			w.id:set_chosen(nil)
			assert.is_true(w.id:info().chosen, "anything but false is true")
		end)

		it("counts a search as sent only when the callback ran: a missing or raising one sent nothing", function()
			local w = learned_world({ arp = MAC2_UPPER })
			local mode, sends = "raise", 0
			local function make(search)
				return identity.new({
					log = w.log, epoch = w.clock.epoch, timer = w.clock.timer, config = config, store = w.store,
					arp = function() return MAC2_UPPER end, address = function() return HOST end,
					listening = function() return true end, search = search,
				})
			end
			local id = make(function()
				if mode == "raise" then error("boom") end
				sends = sends + 1
				if mode == "false" then return false end
			end)
			local got = {}
			id:check(function(v) got[#got + 1] = v end)
			assert.same({ "mismatch" }, got, "nothing went out: no wait for a reply that cannot come")
			assert.is_false(id:info().checking)
			assert.is_true(w.log.has("search failed"))
			local none = make(nil)
			local got2 = {}
			none:check(function(v) got2[#got2 + 1] = v end)
			assert.same({ "mismatch" }, got2, "no search callback at all: the same")
			assert.is_false(none:info().checking)
			-- the failed calls took no slot of SRCH_MIN_GAP_MS: the next check searches at once
			mode = "false"
			id:reset()
			id:check(function() end)
			assert.equal(1, sends, "the callback was asked again, at once, and said no")
			mode = "nil"                               -- a callback that answers nothing has sent it
			id:reset()
			local third = {}
			id:check(function(v) third[#third + 1] = v end)
			assert.equal(2, sends)
			assert.is_true(id:info().checking, "a doubt waits for the reply to the search that went out")
			assert.same({}, third)
		end)

		it("tells which pairs a report vouched for, and only those", function()
			local w = learned_world({ arp = MAC2_UPPER })
			assert.is_false(w.id:vouched(MAC, MAC2))
			check(w)
			w.id:report(HOST, MAC_UPPER)
			assert.is_true(w.id:vouched(MAC, MAC2))
			assert.is_true(w.id:vouched(MAC_UPPER, MAC2_UPPER), "either case")
			assert.is_false(w.id:vouched(MAC, "00:00:5e:00:53:03"))
			assert.is_false(w.id:vouched("nonsense", MAC2))
			assert.is_false(w.id:vouched(MAC, nil))
		end)

		it("reports the MAC in use from another address to the address module, and nothing else", function()
			local w = learned_world({ arp = MAC_UPPER })
			w.id:report(HOST2, MAC_UPPER)
			assert.same({ { HOST2, MAC, "ackn" } }, w.candidates)
			assert.equal(HOST2, w.id:info().moved, "info.moved stays as evidence")
			w.id:report(HOST2, MAC2_UPPER)             -- another projector's report is not this one's candidate
			w.id:report(HOST, MAC_UPPER)               -- from the bound address: not a candidate
			assert.equal(1, #w.candidates)
			local none = armed_world({ arp = nil })
			none.id:report(HOST2, MAC_UPPER)
			assert.same({}, none.candidates, "no MAC in use: nothing to match")
			none.override = MAC_UPPER
			none.id:report(HOST2, MAC_UPPER)
			assert.same({ { HOST2, MAC, "ackn" } }, none.candidates, "a typed override is a MAC in use")
		end)

		it("keeps working when the address module's callbacks fail", function()
			local w = learned_world({ arp = MAC_UPPER })
			local id = identity.new({
				log = w.log, epoch = w.clock.epoch, timer = w.clock.timer, config = config, store = w.store,
				arp = function() return MAC_UPPER end, address = function() return HOST end,
				on_candidate = function() error("boom") end,
				settling = function() error("boom") end,
			})
			id:report(HOST2, MAC_UPPER)
			local got = {}
			id:check(function(v) got[#got + 1] = v end)
			assert.same({ "same" }, got, "a callback that raises is a callback that says no")
		end)
	end)

	it("tells each change once, and nothing after stop", function()
		local w = learned_world({ arp = MAC2_UPPER })
		local n = #w.changes
		local got = check(w)
		assert.equal(n + 1, #w.changes, "held while in doubt")
		w.id:stop()
		w.clock.advance(config.IDENTITY_REPORT_MS)
		w.id:report(HOST, MAC2_UPPER)
		assert.same({}, got)
		assert.equal(n + 1, #w.changes)
	end)
end)
