-- projector/address_follow.lua (docs/address-follow-design.md §5.4, §7.4, §7.5, AF7, AF8, AF12, AF21, AF26;
-- docs/v1-design.md §4.22): the reads at a candidate, write_binding (the ONE caller of C4:SetBindingAddress), the
-- ARP confirmation and the undo. The controller is a double with the switches of the fake runtime's plan
-- (docs/address-follow-design.md §12.7: how a write sticks, how GetDeviceMAC tracks it); the address object is a
-- recorder; the transport answers the three standard reads as scripted. Nothing here touches a socket.
-- Placeholders only.
local follower = require("projector.address_follow")
local config = require("projector.config")
local pjlink = require("projector.pjlink")

local HOST, HOST2, HOST3 = "10.0.2.160", "10.0.2.161", "10.0.2.162"
local MAC, MAC2, MAC_WIFI = "00:00:5e:00:53:01", "00:00:5e:00:53:02", "00:00:5e:00:53:99"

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

-- The values Round 1 measures into config.lua (docs/follow-enable-design.md §4.1: K3a to K3e), at the defaults the
-- cases are written for: a measured value in config.lua (ADOPT_UNDO_CLEARS true, a longer ARP_LAG_MS or
-- WRITE_READBACK_MS) does not change what a case means; a case that means another value sets it.
local MEASURED = { ARP_LAG_MS = 1000, WRITE_READBACK_MS = 2000, EDIT_SETTLE_MS = 2000, REVERT_MS = 0,
	WRITE_SURVIVES = true, ADOPT_UNDO_CLEARS = false }

local function with(overrides)
	overrides = overrides or {}
	for k, v in pairs(MEASURED) do
		if overrides[k] == nil then overrides[k] = v end
	end
	return setmetatable(overrides, { __index = config })
end

-- The values beta 6 ships (docs/follow-enable-design.md §4.2 row 1). The follower reads none of these flags (the
-- address module's gates do); the cases of G-1 run with them so that they hold as shipped.
local function shipped(extra)
	local t = { ADDRESS_FOLLOW = true, ADDRESS_ADOPT = true, MEASURED_OS = { "3.4.3" } }
	for k, v in pairs(extra or {}) do t[k] = v end
	return t
end

-- The measured boot (v1-design.md §11, C8 to C12; tests/fixtures/fake_projector.json, timing): the `%2LKUP` 25.6 s
-- after the Wake-on-LAN, PJLink accepting at about 42 s.
local LKUP_MS, ACCEPT_MS = 25600, 42000

local function new_clock()
	local clock = { ms = 1764720000000, timers = {} }
	function clock.now() return clock.ms end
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

-- The world: the clock, the controller (binding and ARP), the address recorder, identity, queue, transport.
local function new_world(opts)
	opts = opts or {}
	local w = {
		clock = new_clock(), log = new_log(), config = with(opts.config), hosts = opts.hosts or {}, reads = {},
		k01_closes = 0, quiet = true, stored_model = opts.stored_model, vouched = {}, arp_log = {}, ad = { calls = {} },
	}
	local c4 = { addr = opts.address == nil and HOST or opts.address,
		hosts = { [HOST] = MAC, [HOST2] = MAC, [HOST3] = MAC2 }, mode = opts.arp_mode or "tracks",
		write_mode = opts.write_mode or "sticks", sets = {}, lag_ms = opts.lag_ms or 2500 }
	w.c4 = c4
	function c4.get() return c4.addr end
	function c4.set(value)
		if c4.set_throws then error("SetBindingAddress: boom") end
		c4.sets[#c4.sets + 1] = { at = w.clock.ms, value = value }
		c4.prev_addr = c4.addr
		c4.set_at = w.clock.ms
		local v = value ~= "" and value or nil
		if c4.write_mode == "sticks" then
			c4.addr = v
		elseif c4.write_mode == "late" then
			w.clock.timer(c4.late_ms or 1500, function() c4.addr = v end)
		end
	end
	function c4.arp()
		local m = c4.mode
		if m == "tracks" then return c4.hosts[c4.addr] end
		if m == "stale" then return c4.stale_mac end
		if m == "nil" then return nil end
		if m == "device_keyed" then return c4.device_mac end
		if m == "lags" then
			if w.clock.ms - (c4.set_at or 0) < c4.lag_ms then return c4.hosts[c4.prev_addr] end
			return c4.hosts[c4.addr]
		end
		if m == "script" then
			c4.n = (c4.n or 0) + 1
			return c4.script[c4.n]
		end
	end
	local ad = w.ad
	ad.known = c4.addr
	function ad.prepare_write(_, value, why, meta)
		ad.calls[#ad.calls + 1] = { "prepare_write", value, why, meta }
		if c4.get() ~= ad.known then return false, "edited" end
		return true, ad.known
	end
	function ad.write_applied(_, value, why)
		ad.calls[#ad.calls + 1] = { "write_applied", value, why }
		ad.known = value
	end
	function ad.write_failed(_, binding) ad.calls[#ad.calls + 1] = { "write_failed", binding } end
	function ad.binding_now() return c4.get() end
	for _, name in ipairs({ "wrote_confirmed", "wrote_undone", "wrote_aborted", "wrote_unconfirmed" }) do
		ad[name] = function(_, info) ad.calls[#ad.calls + 1] = { name, info } end
	end
	w.identity = {
		arp_now = function()
			w.arp_log[#w.arp_log + 1] = w.clock.ms - (c4.set_at or w.clock.ms)
			return c4.arp()
		end,
		vouched = function(_, mac, arp) return w.vouched[mac .. ">" .. arp] == true end,
		info = function() return { model = w.stored_model } end,
	}
	w.queue = { quiet = function() return w.quiet end }
	w.transport = {
		pjlink_at = function(_, host, line, o, done)
			local key = LINE_KEY[line]
			assert(key, "not one of the three standard queries: " .. tostring(line))
			assert.is_nil(o.password)
			local read = { host = host, key = key, at = w.clock.ms }
			w.reads[#w.reads + 1] = read
			local spec = w.hosts[host] or {}
			w.hosts[host] = spec
			spec.seen = (spec.seen or 0) + 1
			local result = { server = "pjlink", outcome = "replied", host = host }
			if spec.closed_until and w.clock.ms < spec.closed_until then
				-- a projector still booting: its PJLink port accepts no connection before closed_until (G-1)
				result.outcome = spec.closed_as or "refused"
			elseif spec.busy then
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
			read.outcome = result.outcome
			w.clock.timer(1, function() done(result) end)
		end,
		k01_close = function() w.k01_closes = w.k01_closes + 1 end,
	}
	function w.new()
		return follower.new({
			log = w.log, now = w.clock.now, timer = w.clock.timer, config = w.config, set = c4.set,
			address = w.ad, identity = w.identity, queue = w.queue, transport = w.transport,
		})
	end
	w.fl = w.new()
	return w
end

local function names(w)
	local out = {}
	for _, c in ipairs(w.ad.calls) do out[#out + 1] = c[1] end
	return out
end

local function last_call(w, name)
	for i = #w.ad.calls, 1, -1 do
		if w.ad.calls[i][1] == name then return w.ad.calls[i][2], w.ad.calls[i] end
	end
end

-- Runs a candidate to its end; returns { ok, why, detail } once done has run (or nil).
local function run(w, cand, how, ms)
	local out = {}
	local started, why = w.fl:run(cand, how, function(ok, reason, detail)
		out.ok, out.why, out.detail, out.done = ok, reason, detail, true
	end)
	out.started, out.start_why = started, why
	w.clock.advance(ms or 30000)
	return out
end

describe("projector.address_follow", function()
	describe("a follow", function()
		it("reads the three standard queries, writes once, and confirms with two ARP reads a second apart", function()
			local w = new_world()
			local out = run(w, { address = HOST2, mac = MAC }, "follow")
			assert.is_true(out.done and out.ok)
			assert.same({ "clss", "sver", "model" }, { w.reads[1].key, w.reads[2].key, w.reads[3].key })
			assert.equal(3, #w.reads)
			assert.equal(HOST2, w.reads[1].host)
			assert.equal(1, #w.c4.sets)
			assert.equal(HOST2, w.c4.sets[1].value)
			assert.same({ "prepare_write", "write_applied", "wrote_confirmed" }, names(w))
			local info = last_call(w, "wrote_confirmed")
			assert.same({ "follow", HOST2, HOST, MAC }, { info.how, info.address, info.from, info.mac })
			assert.same({ true, nil, { address = HOST2, from = HOST } }, { out.ok, out.why, out.detail })
		end)

		it("takes no ARP read before ARP_LAG_MS after the write, and the first pair is a second apart (§7.5)", function()
			local w = new_world()
			run(w, { address = HOST2, mac = MAC }, "follow")
			assert.is_true(#w.arp_log >= 2)
			assert.is_true(w.arp_log[1] >= w.config.ARP_LAG_MS, "first read at " .. w.arp_log[1])
			assert.is_true(w.arp_log[2] - w.arp_log[1] >= 1000, "the second a second later")
			assert.equal(2, #w.arp_log, "confirmed as soon as the pair is in")
		end)

		it("keeps two good reads at least a second apart even when the schedule puts them closer", function()
			local w = new_world({ config = { CONFIRM_READS_MS = { 0, 400, 1200 } } })
			run(w, { address = HOST2, mac = MAC }, "follow")
			assert.same({ 1000, 1400, 2200 }, w.arp_log, "the pair of 1000 and 1400 is too close; 1400 and 2200 is not")
		end)

		it("waits for a lagging GetDeviceMAC and confirms once it shows the stored MAC twice", function()
			local w = new_world({ arp_mode = "lags", lag_ms = 2500 })
			w.c4.hosts[HOST] = MAC2   -- the old address answered another host's MAC: the lag is visible
			local out = run(w, { address = HOST2, mac = MAC }, "follow")
			assert.is_true(out.ok)
			assert.is_true(#w.arp_log >= 3, "the early reads showed the old address's MAC and did not confirm")
		end)

		it("closes the kept 4660 link as the write is made, and tells the address object in the order of §5.4", function()
			local w = new_world()
			run(w, { address = HOST2, mac = MAC }, "follow")
			assert.equal(1, w.k01_closes)
			assert.same({ "prepare_write", "write_applied", "wrote_confirmed" }, names(w))
		end)

		it("is the ONE caller of the set function, and calls it with the candidate's address", function()
			local w = new_world()
			w.c4.hosts[HOST3] = MAC
			run(w, { address = HOST3, mac = MAC }, "follow")
			assert.same({ HOST3 }, { w.c4.sets[1].value })
			assert.equal(1, #w.c4.sets)
		end)

		it("never confirms on a nil ARP read, and undoes at CONFIRM_MS, not before", function()
			local w = new_world({ arp_mode = "nil" })
			local out = run(w, { address = HOST2, mac = MAC }, "follow", w.config.CONFIRM_MS - 100)
			assert.is_nil(out.done, "still waiting at 9.9 s")
			w.clock.advance(1500)
			assert.is_true(out.done)
			assert.equal("unconfirmed", out.why)
			assert.same({ HOST2, HOST }, { w.c4.sets[1].value, w.c4.sets[2].value }, "written back to the address it replaced")
			local info = last_call(w, "wrote_undone")
			assert.same({ "follow", HOST2, HOST }, { info.how, info.address, info.restored })
			assert.is_nil(info.seen)
		end)

		it("undoes when ARP shows another MAC, and says which (a Wi-Fi interface or a forged host, DS17, DS18)", function()
			local w = new_world()
			w.c4.hosts[HOST2] = MAC_WIFI
			local out = run(w, { address = HOST2, mac = MAC }, "follow")
			assert.equal("unconfirmed", out.why)
			assert.equal(HOST, w.c4.get(), "the address is the old one again")
			assert.equal(MAC_WIFI, last_call(w, "wrote_undone").seen)
		end)

		it("does not let a report's vouch confirm: only an ARP MAC identity vouched for earlier does (AF7, AF19)", function()
			local w = new_world()
			w.c4.hosts[HOST2] = MAC_WIFI
			assert.equal("unconfirmed", run(w, { address = HOST2, mac = MAC }, "follow").why)
			local v = new_world()
			v.c4.hosts[HOST2] = MAC_WIFI
			v.vouched[MAC .. ">" .. MAC_WIFI] = true
			local out = run(v, { address = HOST2, mac = MAC }, "follow")
			assert.is_true(out.ok, "the same projector on its Wi-Fi interface, vouched for at an address the dealer chose")
		end)

		it("needs two good reads in a row: a bad read between resets the pair", function()
			local w = new_world({ arp_mode = "script" })
			w.c4.script = { MAC, MAC_WIFI, MAC, MAC }
			local out = run(w, { address = HOST2, mac = MAC }, "follow")
			assert.is_true(out.ok)
			assert.equal(4, w.c4.n, "confirmed by the third and fourth reads, a second apart or more")
		end)

		it("cannot tell a stale answer of the same MAC from a right one: that is why K3b gates follows (AF10 (d))", function()
			local w = new_world({ arp_mode = "stale" })
			w.c4.stale_mac = MAC
			assert.is_true(run(w, { address = HOST2, mac = MAC }, "follow").ok)
		end)

		it("undoes a follow whose stale ARP still shows the host that took the old address (FW3)", function()
			local w = new_world({ arp_mode = "stale" })
			w.c4.stale_mac = MAC2
			local out = run(w, { address = HOST2, mac = MAC }, "follow")
			assert.equal("unconfirmed", out.why)
			assert.equal(HOST, w.c4.get())
		end)

		it("treats a device-keyed GetDeviceMAC the same way: only the MAC it shows decides", function()
			local w = new_world({ arp_mode = "device_keyed" })
			w.c4.device_mac = MAC2
			assert.equal("unconfirmed", run(w, { address = HOST2, mac = MAC }, "follow").why)
		end)

		it("gives way to an edit made during the confirmation: nothing is written back (AF2)", function()
			local w = new_world()
			w.c4.hosts[HOST3] = MAC
			w.fl:run({ address = HOST2, mac = MAC }, "follow", function() end)
			w.clock.advance(500)
			w.c4.addr = HOST3   -- the dealer typed another address while the confirmation waited
			w.clock.advance(20000)
			assert.same({ "prepare_write", "write_applied", "wrote_aborted" }, names(w))
			assert.equal(1, #w.c4.sets)
			assert.equal(HOST3, w.c4.get())
		end)
	end)

	describe("the reads at a candidate (§7.4)", function()
		local function why_for(hosts, how, stored_model, address)
			local w = new_world({ hosts = hosts or {}, stored_model = stored_model })
			local out = run(w, { address = address or HOST2, mac = MAC }, how or "follow", 140000)
			return out.why, out.ok, w
		end

		it("writes nothing for another brand, another firmware or a refused connection", function()
			local why, _, w = why_for({ [HOST2] = { clss = "2" } })
			assert.equal("not_ltv", why)
			assert.equal(0, #w.c4.sets)
			assert.equal("not_ltv", (why_for({ [HOST2] = { sver = "X9" } })))
			assert.equal("unreachable", (why_for({ [HOST2] = { refuse = true } })))
		end)

		it("does not write to a busy candidate, and does not count a refusal as a follow", function()
			local why, _, w = why_for({ [HOST2] = { busy = true } })
			assert.equal("busy", why)
			assert.equal(0, #w.c4.sets)
			assert.same({}, names(w))
		end)

		it("accepts a follow whose firmware, name or product name changed, never another model (A9, S6, 08 R2.2)", function()
			assert.is_true(select(2, why_for({ [HOST2] = { sver = "V1.01.0B.20260101" } }, "follow", "LTV-3500Pro")))
			assert.is_true(select(2, why_for({ [HOST2] = { model = "LTV" } }, "follow", "LTV-3500Pro")))
			assert.is_true(select(2, why_for({ [HOST2] = { model = "LTV-2500" } }, "follow", nil)), "no stored model")
			assert.equal("other_model", (why_for({ [HOST2] = { model = "LTV-2500" } }, "follow", "LTV-3500Pro")))
		end)

		it("lets a follow rest on its MAC sources alone when a password is set, never an adoption (FM9)", function()
			local why, ok = why_for({ [HOST2] = { password = true } }, "follow")
			assert.is_true(ok, tostring(why))
			why = why_for({ [HOST2] = { password = true } }, "adopt")
			assert.equal("password", why)
		end)

		it("needs INF2 to be exactly an adoptable model for an adoption", function()
			assert.is_true(select(2, why_for({ [HOST2] = {} }, "adopt")))
			assert.equal("other_model", (why_for({ [HOST2] = { model = "LTV" } }, "adopt")))
			assert.equal("other_model", (why_for({ [HOST2] = { model = "LTV-2500" } }, "adopt")))
		end)

		it("sends no password and no digest in any read (the double asserts it), and no line outside the three", function()
			local _, _, w = why_for({ [HOST2] = {} })
			for _, r in ipairs(w.reads) do assert.is_true(r.key == "clss" or r.key == "sver" or r.key == "model") end
		end)

		it("says capped when the address was checked VERIFY_PER_HOUR times this hour", function()
			local w = new_world()
			local last
			for _ = 1, w.config.VERIFY_PER_HOUR + 1 do
				last = run(w, { address = HOST2, mac = MAC }, "follow", 15000)
				w.c4.addr = HOST   -- the double starts again from the old address
				w.ad.known = HOST
			end
			assert.equal("capped", last.why)
		end)

		it("runs one candidate at a time", function()
			local w = new_world()
			assert.is_true(w.fl:run({ address = HOST2, mac = MAC }, "follow", function() end))
			assert.same({ false, "busy" }, { w.fl:run({ address = HOST3, mac = MAC }, "follow", function() end) })
			assert.is_true(w.fl:busy())
			assert.same({ false, "no candidate" }, { new_world().fl:run({}, "follow", function() end) })
		end)
	end)

	describe("a candidate still booting (G-1, docs/follow-enable-design.md §2.4)", function()
		-- { offset from start, outcome } of every read
		local function tries(w, start)
			local out = {}
			for _, r in ipairs(w.reads) do out[#out + 1] = { r.at - start, r.outcome } end
			return out
		end

		-- Runs a candidate and notes when done ran.
		local function go(w, cand, how, ms)
			local out = {}
			w.fl:run(cand, how, function(ok, reason, detail)
				out.ok, out.why, out.detail, out.done, out.at = ok, reason, detail, true, w.clock.ms
			end)
			w.clock.advance(ms)
			return out
		end

		it("follows a candidate refused until 42 s: read again at +10 and +30 s, written after the +30 s retry (FW2)",
			function()
				-- FW2: moved in standby, then a Control4 ON. The Wake-on-LAN at `wake`, the `%2LKUP` from the new address at
				-- 25.6 s, G11's read of the old address (address.lua), then the reads at the candidate; PJLink accepts at 42 s
				local w = new_world({ config = shipped() })
				local wake = w.clock.ms
				w.hosts[HOST2] = { closed_until = wake + ACCEPT_MS }
				w.clock.advance(LKUP_MS + 400)
				local start = w.clock.ms
				local out = go(w, { address = HOST2, mac = MAC }, "follow", 60000)
				assert.is_true(out.done and out.ok, tostring(out.why))
				assert.same({ { 0, "refused" }, { 10000, "refused" }, { 30000, "replied" }, { 30001, "replied" },
					{ 30002, "replied" } }, tries(w, start))
				assert.equal(1, #w.c4.sets)
				assert.equal(HOST2, w.c4.sets[1].value)
				local written = w.c4.sets[1].at - start
				assert.is_true(written >= 30000 and written < 31000, "written after the +30 s retry: " .. written)
				assert.is_true(w.c4.sets[1].at - wake > ACCEPT_MS, "never before PJLink accepts")
				assert.same({ "prepare_write", "write_applied", "wrote_confirmed" }, names(w))
				assert.same({ "follow", HOST2, HOST, MAC }, { last_call(w, "wrote_confirmed").how,
					last_call(w, "wrote_confirmed").address, last_call(w, "wrote_confirmed").from,
					last_call(w, "wrote_confirmed").mac })
				-- confirmed by the two ARP reads after the write, long before T2's second search (100 s) that beta 5
				-- waited for, which left the ON about 3 s inside its 120 s window
				assert.is_true(out.at - w.c4.sets[1].at <= w.config.ARP_LAG_MS + 1000 + 300, tostring(out.at))
				assert.is_true(out.at - wake < w.config.FOLLOW_WAKE_SEARCH_MS[2], "followed at " .. (out.at - wake) .. " ms")
			end)

		it("waits the same way for a re-apply and an adoption", function()
			for _, how in ipairs({ "reapply", "adopt" }) do
				local w = new_world({ config = shipped() })
				if how == "adopt" then w.c4.addr, w.ad.known = nil, nil end   -- an armed device: the binding is empty
				local start = w.clock.ms
				w.hosts[HOST2] = { closed_until = start + 20000 }
				local out = go(w, { address = HOST2, mac = MAC }, how, 60000)
				assert.is_true(out.ok, how .. ": " .. tostring(out.why))
				assert.same({ { 0, "refused" }, { 10000, "refused" }, { 30000, "replied" } },
					{ tries(w, start)[1], tries(w, start)[2], tries(w, start)[3] }, how)
				assert.equal(5, #w.reads, how)
				assert.same({ HOST2 }, { w.c4.sets[1].value }, how)
				assert.equal(how, last_call(w, "wrote_confirmed").how)
			end
		end)

		it("reads a connection that is not answered (connect_timeout) again too", function()
			local w = new_world({ config = shipped() })
			local start = w.clock.ms
			w.hosts[HOST2] = { closed_until = start + 20000, closed_as = "connect_timeout" }
			local out = go(w, { address = HOST2, mac = MAC }, "follow", 60000)
			assert.is_true(out.ok)
			assert.same({ 0, "connect_timeout" }, tries(w, start)[1])
			assert.same({ 30000, "replied" }, tries(w, start)[3])
		end)

		it("does not retry a click's reads: unreachable at once, one read, nothing written (Use This Address)", function()
			for _, how in ipairs({ "refused", "connect_timeout" }) do
				local w = new_world({ config = shipped() })
				w.hosts[HOST2] = { closed_until = w.clock.ms + 20000, closed_as = how }
				local out = go(w, { address = HOST2, mac = MAC }, "click", 3000)
				assert.same({ false, "unreachable" }, { out.ok, out.why }, how)
				assert.is_false(w.fl:busy())
				w.clock.advance(60000)
				assert.equal(1, #w.reads, how)
				assert.equal(0, #w.c4.sets, how)
				assert.same({}, names(w), how)
			end
		end)

		it("gives up after the last try at +90 s: unreachable, nothing written, the follower free again", function()
			local w = new_world({ config = shipped() })
			local start = w.clock.ms
			w.hosts[HOST2] = { refuse = true }
			local out = go(w, { address = HOST2, mac = MAC }, "follow", 89000)
			assert.is_nil(out.done, "still waiting for the +90 s try")
			assert.is_true(w.fl:busy())
			w.clock.advance(2000)
			assert.same({ false, "unreachable" }, { out.ok, out.why })
			assert.same({ { 0, "refused" }, { 10000, "refused" }, { 30000, "refused" }, { 90000, "refused" } },
				tries(w, start))
			assert.equal(0, #w.c4.sets)
			assert.same({}, names(w), "the address object is not told of a write")
			assert.is_false(w.fl:busy())
		end)

		it("stops the reads at once when the address module abandons the run (Off, an edit, a clear: AF13, CT10)",
			function()
				for _, how in ipairs({ "follow", "reapply", "adopt" }) do
					local w = new_world({ config = shipped() })
					if how == "adopt" then w.c4.addr, w.ad.known = nil, nil end
					local start = w.clock.ms
					w.hosts[HOST2] = { closed_until = start + 20000 }
					local out = go(w, { address = HOST2, mac = MAC }, how, 5000)
					assert.is_nil(out.done, how)
					assert.is_true(w.fl:abandon("address_switched_off"), how)
					assert.same({ false, "address_switched_off", "abandoned" }, { out.ok, out.why, out.detail.status }, how)
					assert.is_false(w.fl:busy(), how .. ": the follower is free at once")
					assert.is_false(w.fl:abandon("address_switched_off"), how .. ": nothing left to abandon")
					w.clock.advance(w.config.VERIFY_MS + 10000)
					assert.same({ { 0, "refused" } }, tries(w, start), how .. ": no read after it, though it accepts at 20 s")
					assert.equal(0, #w.c4.sets, how)
					assert.same({}, names(w), how)
					assert.is_true(w.log.has("follower: the reads at " .. HOST2 .. " stop (address_switched_off)"), how)
				end
			end)

		it("leaves a click's run, and a run past its reads, to the write and the confirmation", function()
			local w = new_world({ config = shipped() })
			local out = go(w, { address = HOST2, mac = MAC }, "click", 0)
			assert.is_false(w.fl:abandon("address_switched_off"), "a click's reads are one try")
			w.clock.advance(3000)
			assert.same({ true, HOST2 }, { out.ok, w.c4.get() })
			w = new_world({ config = shipped() })
			out = go(w, { address = HOST2, mac = MAC }, "follow", 100)
			assert.equal(1, #w.c4.sets, "written: the confirmation is under way")
			assert.is_false(w.fl:abandon("edited"))
			assert.is_true(w.fl:busy())
			w.clock.advance(15000)
			assert.is_true(out.ok, "the confirmation decides it (AF12)")
		end)
	end)

	describe("write_binding (§5.4)", function()
		it("waits for the quiet point, polling, and goes on at QUIET_MAX_MS whatever is in flight", function()
			local w = new_world()
			w.quiet = false
			local start = w.clock.ms
			w.fl:run({ address = HOST2, mac = MAC }, "follow", function() end)
			w.clock.advance(w.config.QUIET_MAX_MS - 1000)
			assert.equal(0, #w.c4.sets, "nothing written while an exchange of the driver's own is in flight")
			w.clock.advance(1500)
			assert.equal(1, #w.c4.sets)
			local waited = w.c4.sets[1].at - start
			assert.is_true(waited >= w.config.QUIET_MAX_MS and waited <= w.config.QUIET_MAX_MS + 300, tostring(waited))
		end)

		it("writes as soon as the quiet point is reached", function()
			local w = new_world()
			w.quiet = false
			w.fl:run({ address = HOST2, mac = MAC }, "follow", function() end)
			w.clock.advance(3000)
			assert.equal(0, #w.c4.sets)
			w.quiet = true
			w.clock.advance(400)
			assert.equal(1, #w.c4.sets)
		end)

		it("is abandoned when the binding no longer equals what the driver last saw (an edit meanwhile)", function()
			local w = new_world()
			w.quiet = false
			local out = {}
			w.fl:run({ address = HOST2, mac = MAC }, "follow", function(ok, why) out.ok, out.why = ok, why end)
			w.clock.advance(1500)
			w.c4.addr = HOST3
			w.quiet = true
			w.clock.advance(1000)
			assert.same({ false, "edited" }, { out.ok, out.why })
			assert.equal(0, #w.c4.sets)
		end)

		it("reads the binding back within WRITE_READBACK_MS: a write that does nothing is reported, not assumed", function()
			local w = new_world({ write_mode = "ignored" })
			local out = run(w, { address = HOST2, mac = MAC }, "follow")
			assert.same({ false, "write_refused" }, { out.ok, out.why })
			assert.equal(HOST, (last_call(w, "write_failed")))
			assert.equal(1, #w.c4.sets)
		end)

		it("hands the address object the binding it reads again when the call itself raises, never nil for it", function()
			local w = new_world()
			w.c4.set_throws = true
			local out = run(w, { address = HOST2, mac = MAC }, "follow")
			assert.same({ false, "write_refused" }, { out.ok, out.why })
			assert.equal(HOST, (last_call(w, "write_failed")), "the page still holds the old address: not an empty one")
			assert.equal(0, #w.c4.sets)
			assert.is_false(w.fl:busy())
		end)

		it("waits for a write that applies late, inside the read-back window", function()
			local w = new_world({ write_mode = "late" })
			w.c4.late_ms = 1500
			local out = run(w, { address = HOST2, mac = MAC }, "follow")
			assert.is_true(out.ok)
			w = new_world({ write_mode = "late" })
			w.c4.late_ms = 3500
			out = run(w, { address = HOST2, mac = MAC }, "follow")
			assert.equal("write_refused", out.why, "later than WRITE_READBACK_MS is a write that did nothing")
		end)

		it("clears with the empty string, and still goes through the one function", function()
			local w = new_world()
			local out = {}
			w.fl:write("", "clear", {}, function(ok) out.ok = ok end)
			w.clock.advance(2000)
			assert.is_true(out.ok)
			assert.is_nil(w.c4.get())
			assert.equal("", w.c4.sets[1].value)
			assert.is_nil(w.ad.calls[2][2], "write_applied is told nil: the address is gone")
		end)
	end)

	describe("an adoption", function()
		it("is confirmed against the MAC the candidate reported, never vouched for", function()
			local w = new_world({ address = false })
			w.c4.addr = nil
			w.ad.known = nil
			w.vouched[MAC .. ">" .. MAC_WIFI] = true
			w.c4.hosts[HOST2] = MAC_WIFI
			local out = run(w, { address = HOST2, mac = MAC }, "adopt")
			assert.equal("unconfirmed", out.why, "a vouch is never consulted for an adoption")
			local good = new_world({ address = false })
			good.c4.addr = nil
			good.ad.known = nil
			out = run(good, { address = HOST2, mac = MAC }, "adopt")
			assert.is_true(out.ok)
			assert.equal("adopt", last_call(good, "wrote_confirmed").how)
		end)

		it("keeps the address when it fails, unless K3d showed a cleared binding takes another write (AF12)", function()
			local w = new_world({ address = false })
			w.c4.addr, w.ad.known = nil, nil
			w.c4.hosts[HOST2] = MAC_WIFI
			run(w, { address = HOST2, mac = MAC }, "adopt")
			assert.equal(HOST2, w.c4.get())
			assert.is_true(last_call(w, "wrote_undone").kept)
			assert.equal(1, #w.c4.sets)

			local c = new_world({ address = false, config = { ADOPT_UNDO_CLEARS = true } })
			c.c4.addr, c.ad.known = nil, nil
			c.c4.hosts[HOST2] = MAC_WIFI
			run(c, { address = HOST2, mac = MAC }, "adopt")
			assert.is_nil(c.c4.get())
			local info = last_call(c, "wrote_undone")
			assert.is_true(info.cleared)
			assert.equal("", c.c4.sets[2].value)
		end)
	end)

	describe("a click", function()
		it("has no ARP confirmation and no automatic undo: the read-back is all (AF14)", function()
			local w = new_world()
			w.c4.hosts[HOST2] = MAC_WIFI
			local out = run(w, { address = HOST2, mac = MAC }, "click", 3000)
			assert.is_true(out.ok)
			assert.equal(0, #w.arp_log)
			assert.equal("click", last_call(w, "wrote_confirmed").how)
			assert.equal(1, #w.c4.sets)
		end)

		it("reads again past the hourly cap and rests on the datagram alone when a password is set", function()
			local w = new_world({ hosts = { [HOST2] = { password = true } } })
			assert.is_true(run(w, { address = HOST2, mac = MAC }, "click", 3000).ok)
		end)
	end)

	describe("a restart in the middle of a write (§5.3 row 1)", function()
		local function resume(w, wrote, ms)
			local out = {}
			local started = w.fl:resume(wrote, function(ok, why) out.ok, out.why, out.done = ok, why, true end)
			w.clock.advance(ms or 15000)
			out.started = started
			return out
		end

		it("confirms when ARP shows the recorded MAC twice", function()
			local w = new_world({ address = HOST2 })
			w.c4.hosts[HOST2] = MAC
			local out = resume(w, { address = HOST2, from = HOST, mac = MAC, how = "follow", confirmed = false })
			assert.is_true(out.ok)
			assert.equal("follow", last_call(w, "wrote_confirmed").how)
		end)

		it("keeps an unanswered write unconfirmed: no ARP entry is not a mismatch (standby, an empty table)", function()
			local w = new_world({ address = HOST2, arp_mode = "nil" })
			local out = resume(w, { address = HOST2, from = HOST, mac = MAC, how = "adopt", confirmed = false })
			assert.same({ false, "unconfirmed" }, { out.ok, out.why })
			assert.same({ "wrote_unconfirmed" }, names(w))
			assert.equal(0, #w.c4.sets, "nothing is written back")
		end)

		it("undoes when ARP shows another MAC", function()
			local w = new_world({ address = HOST2 })
			w.c4.hosts[HOST2] = MAC2
			local out = resume(w, { address = HOST2, from = HOST, mac = MAC, how = "follow", confirmed = false })
			assert.equal("unconfirmed", out.why)
			assert.equal(HOST, w.c4.get())
		end)

		it("refuses a record without an address or a MAC", function()
			local w = new_world()
			assert.same({ false, "no record" }, { w.fl:resume({ address = HOST2 }, nil) })
			assert.same({ false, "no record" }, { w.fl:resume(nil, nil) })
		end)
	end)

	describe("stopping", function()
		it("cancels the reads, the polls and the confirmation, and calls nothing afterwards", function()
			local w = new_world()
			local called = false
			w.fl:run({ address = HOST2, mac = MAC }, "follow", function() called = true end)
			w.clock.advance(1500)
			w.fl:stop()
			w.clock.advance(60000)
			assert.is_false(called)
			assert.is_false(w.fl:busy())
			assert.is_false(w.fl:confirming())
			assert.same({ false, "stopped" }, { w.fl:run({ address = HOST2, mac = MAC }, "follow", function() end) })
		end)
	end)
end)
