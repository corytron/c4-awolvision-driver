-- projector/hub.lua (docs/v1-design.md §3.13, §4.24, V49; docs/address-follow-design.md AF3, AF18, §8, MD3 to MD10):
-- the UDP 4352 hub and the messages between the devices of one driver. Every case runs real hubs and real
-- listeners of several devices over one controller: one UDP port (taken or, for K9a, shared), one fake clock
-- and a SendToDevice that drops empty values as Director does and delivers from a timer, so nothing is
-- synchronous that Director would not be. The SDK does not say whether SendToDevice delivers inside the call
-- or later, so the `sync` switch delivers inside it, and the convergence cases at the end run in both modes.
local hub = require("projector.hub")
local listener = require("projector.listener")
local config = require("projector.config")

local HOST, HOST2 = "10.0.2.160", "10.0.2.161"
local MAC, MAC2 = "00:00:5e:00:53:01", "00:00:5e:00:53:02"
local MAC_UPPER, MAC2_UPPER = "00:00:5E:00:53:01", "00:00:5E:00:53:02"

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

local function with(overrides)
	return setmetatable(overrides, { __index = config })
end

-- A fake clock with one-shot timers; advance(0) runs everything due now, cascades included.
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
			clock.ms = math.max(clock.ms, next_t.due)
			next_t.active = false
			next_t.fn()
		end
		clock.ms = target
	end
	return clock
end

-- One controller with several devices of the driver. opts: share (SHARE_UDP, default true), reuse (K9a: a
-- second bind on the taken port succeeds too), delay (ms a message takes), sync (the message is delivered inside
-- SendToDevice, before it returns), lose (fn(from, to, name) -> true drops the message).
local function new_net(opts)
	opts = opts or {}
	local net = {
		clock = new_clock(), devices = {}, order = {}, holders = {}, holder = nil, reuse = opts.reuse,
		delay = opts.delay or 0, sync = opts.sync, lose = opts.lose, sent = {}, broadcasts = {},
		cfg = with({ SHARE_UDP = opts.share ~= false }),
	}

	function net.ids()
		local out = {}
		for i, id in ipairs(net.order) do out[i] = id end
		return out
	end

	-- C4:SendToDevice: empty parameters are dropped, the message arrives in the receiver's ExecuteCommand.
	function net.deliver(from, to, name, params)
		local copy = {}
		for k, v in pairs(params) do
			if tostring(v) ~= "" then copy[k] = tostring(v) end
		end
		net.sent[#net.sent + 1] = { from = from.id, to = to, name = name, params = copy }
		if net.lose and net.lose(from.id, to, name) then return end
		local target = net.devices[tonumber(to)]
		if not target then return end
		if net.sync then
			target.hub:command(name, copy)
		else
			net.clock.timer(net.delay, function() target.hub:command(name, copy) end)
		end
	end

	-- UDP 4352 of the controller: the datagram goes to the device that holds the port (the last to bind).
	function net.udp(data, ip, port)
		if not net.holder then return false end
		net.holder.listener:data_in(1, data, ip, port or 41000)
		return true
	end

	-- The last message of that name from that device, or nil.
	function net.last(name, from)
		for i = #net.sent, 1, -1 do
			local m = net.sent[i]
			if m.name == name and (from == nil or m.from == from) then return m end
		end
		return nil
	end

	function net.count(name, from)
		local n = 0
		for _, m in ipairs(net.sent) do
			if m.name == name and (from == nil or m.from == from) then n = n + 1 end
		end
		return n
	end

	-- The AWOL_HUB messages that are an announcement or an answer, not the confirmation of a subscription.
	function net.plain_hub(from)
		local n = 0
		for _, m in ipairs(net.sent) do
			if m.name == "AWOL_HUB" and m.params.sub == nil and (from == nil or m.from == from) then n = n + 1 end
		end
		return n
	end

	function net.device(id, dopts)
		dopts = dopts or {}
		local d = {
			id = id, log = new_log(), hints = {}, candidates = {}, statuses = {}, byes = {},
			address = dopts.address, mac = dopts.mac, armed = dopts.armed, siblings = dopts.siblings,
			mine = dopts.mine or { address = dopts.address or HOST, mac = MAC, verdict = "same", state = "idle" },
		}
		d.listener = listener.new({
			log = d.log, timer = net.clock.timer, now = net.clock.now, config = net.cfg,
			create = function()
				if next(net.holders) and not net.reuse then return false, "port 4352 is in use" end
				net.holders[#net.holders + 1] = d
				net.holder = d
				return true
			end,
			destroy = function()
				for i, h in ipairs(net.holders) do
					if h == d then table.remove(net.holders, i) break end
				end
				net.holder = net.holders[#net.holders]
			end,
			broadcast = function(payload) net.broadcasts[#net.broadcasts + 1] = { d.id, payload } end,
			address = function() return d.address end,
			mac = function() return d.mac end,
			armed = function() return d.armed end,
			on_hint = function(dg) d.hints[#d.hints + 1] = dg end,
			on_candidate = function(c) d.candidates[#d.candidates + 1] = c end,
			on_status = function(s) d.statuses[#d.statuses + 1] = s end,
			forward = function(item, ip, port) return d.hub:forward(item, ip, port) end,
			subscribed = function() return d.hub:subscribed() end,
			retry_ms = function(n) return d.hub:retry_ms(n) end,
			role = function() return d.hub:role() end,
		})
		d.hub = hub.new({
			log = d.log, timer = net.clock.timer, now = net.clock.now, config = net.cfg,
			send = function(to, name, params) net.deliver(d, to, name, params) end,
			siblings = function()
				if d.siblings then return d.siblings() end
				return net.ids()
			end,
			my_id = function() return d.id end,
			listener = d.listener,
			mine = function() return d.mine end,
			on_dgram = function(item, ip, port) d.listener:forwarded(item, ip, port) end,
			on_bye = function(from) d.byes[#d.byes + 1] = from end,
		})
		function d.start()
			d.listener:start()
			d.hub:start()
		end
		net.devices[id] = d
		net.order[#net.order + 1] = id
		return d
	end

	function net.run(ms) net.clock.advance(ms or 0) end
	return net
end

-- Three devices started one after the other: 1201 holds the port, 1202 and 1203 subscribe to it.
local function three(opts)
	local net = new_net(opts)
	local a = net.device(1201, { address = HOST })
	local b = net.device(1202, { address = HOST, armed = false })
	local c = net.device(1203, { address = HOST2, armed = true })
	for _, d in ipairs({ a, b, c }) do
		d.start()
		net.run()
	end
	return net, a, b, c
end

describe("projector.hub", function()
	before_each(function() hub.clear() end)         -- the early queue is module state

	describe("dormant while SHARE_UDP is false (the shipped default)", function()
		it("elects nothing, sends nothing and refuses everything, as v1 behaved", function()
			local net = new_net({ share = false })
			local a, b = net.device(1201, { address = HOST }), net.device(1202, { address = HOST })
			a.start()
			b.start()
			net.run(60000)
			assert.same({ "none", nil }, { a.hub:role() })
			assert.same({ "none", nil }, { b.hub:role() })
			assert.same({}, net.sent, "not a single message")
			assert.is_true(a.listener:status().bound)
			assert.same({ false, false }, { b.listener:status().bound, b.listener:status().receiving })
			assert.same({ false, "not the hub" }, { a.hub:forward({ cmd = "INPT", value = "32" }, HOST, 41000) })
			a.hub:command("AWOL_HUB_ASK", { from = "1202" })
			a.hub:command("AWOL_SUB", { from = "1202" })
			net.run()
			assert.same({}, net.sent, "every message is ignored")
			assert.is_true(a.hub:info().dormant)
			assert.is_false(b.hub:subscribed())
		end)

		-- 2.0 (docs/projector-driver-design.md L2 (c)): v1's hourly retry is gone; dormant or not, a failed bind is
		-- tried again at 2 s, 10 s and 60 s, then every LISTEN_RETRY_MS, which is a minute
		it("answers an incomplete sibling round from a timer; a bind retries at 2 s, 10 s, 60 s, then a minute", function()
			local net = new_net({ share = false })
			local a = net.device(1201, { address = HOST })
			a.start()
			local got
			a.hub:who(function(list, complete) got = { list, complete } end)
			assert.is_nil(got, "never before who() returns")
			net.run(1)
			assert.same({ {}, false }, got)
			assert.equal(60000, config.LISTEN_RETRY_MS, "never hourly")
			assert.same({ 2000, 10000, 60000, 60000, 60000 }, { a.hub:retry_ms(1), a.hub:retry_ms(2),
				hub.retry_ms(net.cfg, 3), hub.retry_ms(net.cfg, 4), hub.retry_ms(with({ SHARE_UDP = false }), 40) })
		end)

		it("does nothing either while LISTEN_UDP is off", function()
			local net = new_net({})
			net.cfg = with({ SHARE_UDP = true, LISTEN_UDP = false })
			local a, b = net.device(1201, { address = HOST }), net.device(1202, { address = HOST })
			a.listener = listener.new({ log = a.log, timer = net.clock.timer, now = net.clock.now, config = net.cfg })
			a.hub = hub.new({ log = a.log, timer = net.clock.timer, now = net.clock.now, config = net.cfg,
				send = function(to, name, params) net.deliver(a, to, name, params) end,
				siblings = function() return net.ids() end, my_id = function() return 1201 end, listener = a.listener })
			a.listener:start()
			a.hub:start()
			b.start()
			net.run(1000)
			assert.same({}, net.sent, "no election: no device listens")
			a.hub:command("AWOL_HUB", { from = "1202" })
			assert.same({ "none", nil }, { a.hub:role() }, "an announcement is of no use to a device that binds nothing")
		end)
	end)

	describe("the election (MD3, MD9)", function()
		it("makes the first device to bind the hub and the others its subscribers", function()
			local net, a, b, c = three()
			assert.same({ "hub", 1201 }, { a.hub:role() })
			assert.same({ "subscriber", 1201 }, { b.hub:role() })
			assert.same({ "subscriber", 1201 }, { c.hub:role() })
			local sa, sb, sc = a.listener:status(), b.listener:status(), c.listener:status()
			assert.same({ true, true }, { sa.bound, sa.receiving })
			assert.same({ false, true }, { sb.bound, sb.receiving })
			assert.same({ false, true }, { sc.bound, sc.receiving })
			assert.same({ "hub", 1201 }, { sa.role, sa.hub })
			assert.same({ "subscriber", 1201 }, { sb.role, sb.hub }, "Control Ports names the hub")
			assert.same({ 2, 3 }, { a.hub:info().subscribers, a.hub:info().devices })
			assert.is_true(b.hub:subscribed())
			assert.equal("port 4352 is in use", sb.err, "the failed bind stays in the log and the status")
			assert.is_nil(net.devices[1201].hub.timers.announce, "announced once the lookup was known")
		end)

		it("tells the surface when a device's role changes", function()
			local _, _, b = three()
			local last = b.statuses[#b.statuses]
			assert.same({ "subscriber", true, 1201 }, { last.role, last.receiving, last.hub })
		end)

		it("sends no message to itself, and one ask to each sibling", function()
			local net = new_net({})
			local a = net.device(1201, { address = HOST })
			local b = net.device(1202, { address = HOST })
			a.start()
			net.run()
			b.start()
			net.run()
			for _, m in ipairs(net.sent) do assert.not_equal(m.from, m.to, m.name) end
			assert.equal(1, net.count("AWOL_HUB_ASK", 1202))
			assert.equal(1, net.count("AWOL_SUB", 1202))
		end)

		it("subscribes a device added to a house that already has a hub (MD9)", function()
			local net, a = three()
			local d = net.device(1204, { address = HOST, armed = true })
			d.start()
			net.run()
			assert.same({ "subscriber", 1201 }, { d.hub:role() })
			assert.equal(3, a.hub:info().subscribers)
			assert.is_true(d.listener:status().receiving)
		end)

		it("announces again at the next election step while the sibling lookup is unknown (AF3)", function()
			local known = false
			local net = new_net({})
			local a = net.device(1201, { address = HOST, siblings = function()
				if known then return { 1201, 1202 } end
				return nil
			end })
			local b = net.device(1202, { address = HOST })
			a.start()
			net.run()
			b.listener:start()                     -- b is still in its late init: its hub is not started
			assert.equal(0, net.count("AWOL_HUB", 1201), "never 'no siblings': nothing is said, and nothing is assumed")
			assert.is_true(a.log.has("sibling lookup is unknown: announcing again at the next step"))
			net.run(hub.retry_ms(net.cfg, 1))
			assert.equal(0, net.count("AWOL_HUB", 1201), "still unknown at the first step")
			known = true
			net.run(hub.retry_ms(net.cfg, 2))
			assert.equal(1, net.count("AWOL_HUB", 1201), "the next step announces")
			assert.equal(1, b.hub:info().held, "and b holds it until its late init is done")
			b.hub:start()
			net.run()
			assert.same({ "subscriber", 1201 }, { b.hub:role() })
			local plain = net.plain_hub(1201)
			net.run(3600000)
			assert.equal(plain, net.plain_hub(1201), "the announcement is not repeated once it was made")
		end)

		it("treats a lookup that failed as unknown for the sibling round too", function()
			local net = new_net({})
			local a = net.device(1201, { address = HOST, siblings = function() error("lookup failed") end })
			a.start()
			local got
			a.hub:who(function(list, complete) got = { list, complete } end)
			net.run(1)
			assert.same({ {}, false }, got)
			local alone = net.device(1202, { address = HOST, siblings = function() return { 1202 } end })
			alone.start()
			local alone_got
			alone.hub:who(function(list, complete) alone_got = { list, complete } end)
			net.run(1)
			assert.same({ {}, true }, alone_got, "a lookup that holds only this device: nobody to ask, and that is known")
		end)

		-- address-follow AF3: nil, empty, failed, or lacking this device's own id is unknown, never "no siblings";
		-- the hub applies it itself, whatever the driver's wrapper does.
		for name, lookup in pairs({
			["an empty list"] = function() return {} end,
			["a list without this device's own id"] = function() return { 1202 } end,
			["a list of ids that are not ids"] = function() return { {}, true, "" } end,
			["a table keyed by device id (C4:GetDevices, not converted)"] = function()
				return { [1201] = "Projector", [1202] = "Projector" }
			end,
			["something that is not a table"] = function() return "1201" end,
		}) do
			it("takes " .. name .. " as unknown: a round that is incomplete, an announcement that tries again", function()
				local net = new_net({})
				local a = net.device(1201, { address = HOST, siblings = lookup })
				net.device(1202, { address = HOST })
				a.start()
				net.run()
				assert.equal(0, net.count("AWOL_HUB", 1201), "never 'no siblings': nothing is said")
				assert.is_true(a.log.has("sibling lookup is unknown: announcing again at the next step"))
				assert.is_not_nil(a.hub.timers.announce, "and the announcement is tried again")
				local got
				a.hub:who(function(list, complete) got = { list, complete } end)
				net.run(1)
				assert.same({ {}, false }, got, "an incomplete round with nobody asked")
				assert.equal(0, net.count("AWOL_WHO", 1201))
				assert.is_true(a.log.has("sibling check is skipped"))
			end)
		end

		it("asks nobody while the lookup is unknown, and says so", function()
			local net = new_net({})
			net.device(1201, { address = HOST }).listener:start()          -- holds the port; its hub is not started
			local b = net.device(1202, { address = HOST, siblings = function() return {} end })
			b.start()
			net.run()
			assert.equal(0, net.count("AWOL_HUB_ASK", 1202))
			assert.is_true(b.log.has("asking again at the next step"))
			assert.same({ "none", nil }, { b.hub:role() })
		end)

		it("takes every sibling at most once and never itself, whatever the lookup returns", function()
			local net = new_net({})
			local a = net.device(1201, { address = HOST, siblings = function() return { 1201, "1202", 1202, 1203 } end })
			net.device(1202, { address = HOST })
			net.device(1203, { address = HOST })
			a.start()
			a.hub:who(function() end)
			net.run()
			assert.equal(2, net.count("AWOL_WHO", 1201))
			assert.equal(2, net.count("AWOL_HUB", 1201))
		end)
	end)

	describe("forwarding (AF18, §8.4)", function()
		it("gives every datagram to every subscriber, and each applies its own acceptance rule", function()
			local net, a, b, c = three()
			assert.is_true(net.udp("%2INPT=32\r", HOST, 41000))
			net.run()
			assert.same({ "INPT" }, { a.hints[1].cmd }, "the hub's own acceptance ran first")
			assert.equal(1, #b.hints, "from b's bound address")
			assert.same({ "INPT", "32", HOST, 41000 }, { b.hints[1].cmd, b.hints[1].value, b.hints[1].ip, b.hints[1].port })
			assert.equal(0, #c.hints, "c's address is another one: a datagram of someone else's projector")
			assert.equal(2, net.count("AWOL_DGRAM", 1201))
			assert.equal(1, b.listener:status().forwarded)
		end)

		it("keeps the real sender's address and port, not the hub's", function()
			local net, _, _, c = three()
			net.udp("%2POWR=1\r", HOST2, 43210)
			net.run()
			assert.same({ "POWR", HOST2, 43210 }, { c.hints[1].cmd, c.hints[1].ip, c.hints[1].port })
		end)

		it("lets an armed subscriber hear the replies to any device's search, as candidates", function()
			local net, a, b, c = three()
			net.udp("%2ACKN=" .. MAC2_UPPER, "10.0.2.162", 4352)
			net.run()
			assert.equal(0, #a.candidates + #b.candidates, "devices that are not armed make nothing of it")
			assert.equal(1, #c.candidates)
			assert.same({ "ackn", "10.0.2.162", MAC2 }, { c.candidates[1].source, c.candidates[1].address, c.candidates[1].mac })
		end)

		it("makes a forwarded LKUP of the MAC in use a candidate for the device that has it (T1)", function()
			local net, _, b = three()
			b.mac = MAC
			net.udp("%2LKUP=" .. MAC_UPPER .. "\r", "10.0.2.162", 41001)
			net.run()
			assert.equal(1, #b.hints)
			assert.equal(1, #b.candidates)
			assert.equal("10.0.2.162", b.candidates[1].address)
		end)

		it("forwards at most FORWARD_PER_MIN items a minute, and the minute slides", function()
			local net = three()
			for i = 1, config.FORWARD_PER_MIN + 5 do
				net.udp("%2INPT=3" .. (i % 4 + 1) .. "\r", HOST, 41000)
			end
			net.run()
			assert.equal(2 * config.FORWARD_PER_MIN, net.count("AWOL_DGRAM", 1201), "two subscribers, sixty items")
			assert.equal(5, net.devices[1201].hub:info().dropped)
			net.run(60000)
			net.udp("%2INPT=31\r", HOST, 41000)
			net.run()
			assert.equal(2 * config.FORWARD_PER_MIN + 2, net.count("AWOL_DGRAM", 1201))
		end)

		it("counts the ACKN items of a search apart: LISTED_MAX in a search window, then they wait", function()
			local net, a = three()
			for i = 1, config.LISTED_MAX + 3 do
				net.udp(string.format("%%2ACKN=00:00:5E:00:53:%02X", 16 + i), "198.51.100." .. (10 + i), 4352)
			end
			net.run()
			assert.equal(2 * config.LISTED_MAX, net.count("AWOL_DGRAM", 1201))
			assert.equal(3, a.hub:info().dropped)
			net.run(config.SEARCH_WINDOW_MS + 1)
			net.udp("%2ACKN=00:00:5E:00:53:99", "198.51.100.99", 4352)
			net.run()
			assert.equal(2 * config.LISTED_MAX + 2, net.count("AWOL_DGRAM", 1201), "the next window opens")
			local before = net.count("AWOL_DGRAM", 1201)
			for i = 1, 5 do net.udp("%2INPT=32\r", HOST, 41000 + i) end
			net.run()
			assert.equal(before + 10, net.count("AWOL_DGRAM", 1201), "ACKN and the rest do not share a count")
		end)

		it("forwards nothing when it has no subscriber or is not the hub", function()
			local net = new_net({})
			local a = net.device(1201, { address = HOST })
			a.start()
			net.run()
			assert.equal(0, a.hub:forward({ cmd = "INPT", value = "32" }, HOST, 41000))
			assert.same({ false, "not an item" }, { a.hub:forward({ cmd = "SRCH" }, HOST, 41000) })
			assert.same({ false, "not an item" }, { a.hub:forward(nil, HOST, 41000) })
			local b = net.device(1202, { address = HOST })
			b.start()
			net.run()
			assert.same({ false, "not the hub" }, { b.hub:forward({ cmd = "INPT", value = "32" }, HOST, 41000) })
		end)

		it("forgets a subscriber it has not heard from for three refreshes", function()
			local net, a = three()
			net.lose = function(from) return from == 1203 end         -- c goes quiet
			net.run(config.SUB_REFRESH_MS)                              -- the refreshes of b and c: c's is lost
			assert.equal(2, a.hub:info().subscribers, "still within three refreshes")
			net.run(3 * config.SUB_REFRESH_MS)
			assert.equal(1, a.hub:info().subscribers)
			assert.is_true(a.log.has("device 1203 forgotten"))
			net.udp("%2INPT=32\r", HOST, 41000)
			net.run()
			assert.equal(1, net.count("AWOL_DGRAM", 1201), "one subscriber is left to forward to")
		end)
	end)

	describe("what a subscriber takes from the hub (security: AWOL_DGRAM is only a hint)", function()
		it("ignores a datagram from any device but its hub, and malformed ones", function()
			local net, _, b = three()
			local function dgram(from, p)
				p.from = tostring(from)
				b.hub:command("AWOL_DGRAM", p)
				net.run()
			end
			dgram(1203, { cmd = "INPT", value = "32", ip = HOST, port = "41000" })
			dgram(1201, { cmd = "SRCH", ip = HOST, port = "41000" })
			dgram(1201, { cmd = "INPT", value = "32", ip = "not an address", port = "41000" })
			dgram(1201, { cmd = "INPT", value = "32", ip = "10.0.2.300", port = "41000" })
			dgram(1201, { cmd = "LKUP", value = "x", ip = HOST, port = "41000" })
			dgram(1201, { cmd = "ACKN", mac = "00:00:00:00:00:00", ip = HOST, port = "41000" })
			assert.equal(0, #b.hints)
			assert.equal(6, b.hub:info().dropped)
			dgram(1201, { cmd = "INPT", value = "32", ip = HOST, port = "41000" })
			assert.equal(1, #b.hints)
			assert.equal(1, b.hub:info().received)
			local alone = new_net({}).device(1301, { address = HOST })
			alone.hub:command("AWOL_DGRAM", { from = "1201", cmd = "INPT", value = "32", ip = HOST, port = "1" })
			assert.equal(0, #alone.hints, "a device with no hub takes none")
		end)

		it("takes a datagram from its hub as proof that the hub still has it", function()
			local net, _, b = three()
			net.run(2 * config.SUB_REFRESH_MS + 1)
			local before = b.hub:info().confirmed_at
			net.lose = function(from, _, name) return from == 1201 and name ~= "AWOL_DGRAM" end   -- only datagrams arrive
			net.run(3 * 60000)
			net.udp("%2INPT=32\r", HOST, 41000)
			net.run()
			assert.is_true(b.hub:info().confirmed_at > before + 3 * 60000 - 1, "the word of the hub, not a confirmation")
			assert.is_true(b.hub:subscribed())
		end)

		it("ignores messages without a sender, from itself, or of a name it does not know", function()
			local net, a, b = three()
			local sent = #net.sent
			b.hub:command("AWOL_HUB_ASK", {})
			b.hub:command("AWOL_HUB_ASK", { from = "" })
			b.hub:command("AWOL_HUB_ASK", { from = "1202" })
			b.hub:command("AWOL_NOPE", { from = "1201" })
			b.hub:command("AWOL_WHO", nil)
			a.hub:command("AWOL_HUB_ASK", { from = "1201" })
			net.run()
			assert.equal(sent, #net.sent)
		end)
	end)

	describe("the end of a hub: BYE and rebinding (MD4)", function()
		it("lets a subscriber take the socket at once when the hub says BYE and has destroyed it", function()
			local net, a, b, c = three()
			a.hub:bye()
			a.listener:stop()
			net.run()
			assert.same({ 1201 }, b.byes, "on_bye tells the driver")
			assert.same({ 1201 }, c.byes)
			assert.same({ "hub", 1202 }, { b.hub:role() })
			assert.same({ "subscriber", 1202 }, { c.hub:role() })
			assert.is_true(b.listener:status().bound)
			assert.is_true(c.listener:status().receiving)
			assert.equal(1, b.hub:info().subscribers)
			assert.is_true(b.log.has("binding UDP 4352 again"))
			net.udp("%2INPT=32\r", HOST2, 41000)
			net.run()
			assert.equal(1, #c.hints, "c still hears its projector, through b")
		end)

		it("retries on the schedule when the socket is not free yet, and the hub that succeeds announces itself", function()
			local net, a, b, c = three()
			a.hub:bye()                                 -- BYE first, the socket is destroyed a moment later
			net.run()
			assert.same({ "none", nil }, { b.hub:role() })
			assert.is_false(b.listener:status().bound)
			assert.is_false(b.listener:status().receiving)
			net.run(hub.retry_ms(net.cfg, 1) - 1)
			a.listener:stop()
			net.run(1)
			assert.same({ "hub", 1202 }, { b.hub:role() }, "the first step of the schedule: 2 s")
			assert.same({ "subscriber", 1202 }, { c.hub:role() })
			assert.is_true(c.hub:subscribed())
		end)

		it("sends BYE once, to every sibling, whatever the role, and stops forwarding", function()
			local net, a, b = three()
			b.hub:bye()
			b.hub:bye()
			net.run()
			assert.equal(2, net.count("AWOL_BYE", 1202), "once to each of the two siblings")
			assert.equal(1, a.hub:info().subscribers, "the hub forgot the subscriber that left")
			assert.same({ 1202 }, a.byes)
			assert.same({ "none", nil }, { b.hub:role() })
			a.hub:bye()
			assert.same({ false, "not the hub" }, { a.hub:forward({ cmd = "INPT", value = "32" }, HOST, 1) })
		end)

		it("says nothing when it was never started or the lookup is unknown", function()
			local net = new_net({})
			local a = net.device(1201, { address = HOST, siblings = function() return nil end })
			a.hub:bye()
			local b = net.device(1202, { address = HOST, siblings = function() return nil end })
			b.start()
			b.hub:bye()
			assert.same({}, net.sent)
		end)
	end)

	describe("a silent hub, and lost messages (MD6)", function()
		it("takes the hub for lost when nobody confirms the subscription, and binds again", function()
			local net, a, b = three()
			assert.equal(1, net.count("AWOL_SUB", 1202))
			local asks = net.count("AWOL_HUB_ASK", 1202)                 -- one to each sibling, at its start
			net.lose = function(from) return from == 1201 end           -- the hub stops answering, holds the socket
			net.run(config.SUB_REFRESH_MS)
			assert.equal(2, net.count("AWOL_SUB", 1202), "the refresh")
			assert.is_true(b.hub:subscribed(), "the old confirmation still counts")
			net.run(config.HUB_RETRY_MS[1])
			assert.equal(3, net.count("AWOL_SUB", 1202), "the first resend, 2 s on")
			net.run(config.HUB_RETRY_MS[2])
			assert.equal(4, net.count("AWOL_SUB", 1202), "the second, 10 s after that")
			assert.same({ "subscriber", 1201 }, { b.hub:role() })
			net.run(config.HUB_RETRY_MS[3])
			assert.same({ "none", nil }, { b.hub:role() })
			assert.is_false(b.hub:subscribed())
			assert.is_false(b.listener:status().receiving)
			assert.is_true(b.log.has("the hub did not confirm the subscription"))
			assert.is_true(a.listener:status().bound, "the hub still holds the socket: b could not take it")
			assert.equal(asks + 2, net.count("AWOL_HUB_ASK", 1202), "the failed rebind asks every sibling again")
			assert.equal(4, net.count("AWOL_SUB", 1202), "and no resend after that")
		end)

		it("resends a subscription that was lost, and is confirmed by the resend, not by the answer to an ask", function()
			local net = new_net({})
			local lost = false
			net.lose = function(_, to, name)
				if name == "AWOL_SUB" and to == 1201 and not lost then
					lost = true
					return true
				end
				return false
			end
			local a, b = net.device(1201, { address = HOST }), net.device(1202, { address = HOST })
			a.start()
			net.run()
			b.start()
			net.run()
			assert.same({ "subscriber", 1201 }, { b.hub:role() })
			assert.is_true(lost)
			assert.equal(0, a.hub:info().subscribers, "the hub never heard it")
			assert.is_false(b.hub:subscribed(), "the hub's answer to the ask is no confirmation")
			assert.is_false(b.listener:status().receiving)
			net.run(config.HUB_RETRY_MS[1])
			assert.is_true(b.hub:subscribed(), "the resend after 2 s was confirmed")
			assert.is_true(b.listener:status().receiving)
			assert.equal(1, a.hub:info().subscribers)
			assert.equal(2, net.count("AWOL_SUB", 1202))
		end)

		it("falls back to v1 for the device that cannot hear the hub: it asks on the schedule and never listens", function()
			local net = new_net({ lose = function(from, to) return from ~= to end })       -- every message is lost
			local a, b = net.device(1201, { address = HOST }), net.device(1202, { address = HOST })
			a.start()
			net.run()
			b.start()
			net.run()
			assert.equal(1, net.count("AWOL_HUB_ASK", 1202))
			net.run(hub.retry_ms(net.cfg, 1))
			assert.equal(2, net.count("AWOL_HUB_ASK", 1202), "a failed bind, a new ask: 2 s")
			net.run(hub.retry_ms(net.cfg, 2))
			assert.equal(3, net.count("AWOL_HUB_ASK", 1202), "10 s")
			net.run(hub.retry_ms(net.cfg, 3))
			assert.equal(4, net.count("AWOL_HUB_ASK", 1202), "60 s")
			net.run(config.LISTEN_RETRY_MS - 1)
			assert.equal(4, net.count("AWOL_HUB_ASK", 1202))
			net.run(1)
			assert.equal(5, net.count("AWOL_HUB_ASK", 1202), "then every LISTEN_RETRY_MS")
			assert.same({ "none", nil }, { b.hub:role() })
			local s = b.listener:status()
			assert.same({ false, false, "none" }, { s.bound, s.receiving, s.role })
			assert.equal("port 4352 is in use", s.err, "Status can say 'held by another driver'")
			assert.is_true(a.listener:status().bound, "the device that holds the socket still works")
			assert.equal(0, a.hub:info().subscribers)
		end)

		it("lets the device that is the hub work alone when it is the only one", function()
			local net = new_net({})
			local a = net.device(1201, { address = HOST })
			a.start()
			net.run(10 * 60000)
			assert.same({ "hub", 1201 }, { a.hub:role() })
			assert.equal(1, a.hub:info().devices)
			assert.is_true(net.udp("%2INPT=32\r", HOST, 41000))
			assert.equal(1, #a.hints)
			assert.equal(0, net.count("AWOL_DGRAM"))
		end)
	end)

	describe("two hubs (K9a, MD10)", function()
		it("lets the one with the higher id give the socket up and subscribe to the lower", function()
			local net = new_net({ reuse = true })
			local a, b = net.device(1201, { address = HOST }), net.device(1202, { address = HOST })
			a.start()
			b.start()
			assert.is_true(a.listener:status().bound and b.listener:status().bound, "both binds succeeded")
			net.run()
			assert.same({ "hub", 1201 }, { a.hub:role() })
			assert.same({ "subscriber", 1201 }, { b.hub:role() })
			assert.is_false(b.listener:status().bound, "the higher id gave the socket up")
			assert.is_true(a.listener:status().bound)
			assert.same({ a }, net.holders, "only one holds it now")
			assert.is_true(b.hub:subscribed())
			assert.equal(1, a.hub:info().subscribers)
			assert.is_true(b.log.has("holds UDP 4352 with a lower id: this device gives the socket up"))
			net.udp("%2INPT=32\r", HOST, 41000)
			net.run()
			assert.equal(1, #b.hints, "and b hears the datagram through a")
			net.run(10 * 3600000)
			assert.is_false(b.listener:status().bound, "the released device never binds again by itself")
		end)

		it("keeps the lower id as hub when the higher one announced first, and tells the other so", function()
			local net = new_net({ reuse = true })
			local a, b = net.device(1201, { address = HOST }), net.device(1202, { address = HOST })
			b.start()
			net.run()
			a.start()
			net.run()
			assert.same({ "hub", 1201 }, { a.hub:role() })
			assert.same({ "subscriber", 1201 }, { b.hub:role() })
			assert.is_true(b.log.has("this device gives the socket up"), "b learned it from a's announcement")
			assert.is_false(a.log.has("gives the socket up"), "a never yielded")
			assert.same({ a }, net.holders)
		end)

		it("follows the lowest hub id it hears and ignores a higher one", function()
			local net, _, b = three()
			local subs = net.count("AWOL_SUB", 1202)
			b.hub:command("AWOL_HUB", { from = "1203" })
			net.run()
			assert.same({ "subscriber", 1201 }, { b.hub:role() }, "1203 is higher than the hub it follows")
			assert.equal(subs, net.count("AWOL_SUB", 1202), "and it is not even subscribed to")
			net.device(1200, { address = HOST })
			b.hub:command("AWOL_HUB", { from = "1200" })
			net.run()
			assert.same({ "subscriber", 1200 }, { b.hub:role() }, "a lower id wins")
			assert.equal(subs + 1, net.count("AWOL_SUB", 1202))
			assert.equal(1200, net.last("AWOL_SUB", 1202).to, "the subscription went to the new hub")
		end)
	end)

	describe("a message before the receiver's late init (F8, AFK1c)", function()
		it("is held until start() has run, then handled in arrival order", function()
			local net = new_net({})
			local a, b = net.device(1201, { address = HOST }), net.device(1202, { address = HOST })
			a.start()                              -- the hub announces itself to b, whose late init has not finished
			net.run()
			b.listener:start()                     -- b's late init has begun: the listener is up, the hub is not
			assert.equal(1, b.hub:info().held, "the announcement waits")
			assert.same({ "none", nil }, { b.hub:role() })
			assert.is_false(b.listener:status().bound)
			b.hub:start()
			net.run()
			assert.equal(0, b.hub:info().held)
			assert.same({ "subscriber", 1201 }, { b.hub:role() })
			assert.equal(1, a.hub:info().subscribers)
		end)

		it("holds at most HELD_MAX messages", function()
			local net = new_net({})
			local b = net.device(1202, { address = HOST })
			for _ = 1, hub.HELD_MAX + 10 do b.hub:command("AWOL_HUB_ASK", { from = "1201" }) end
			assert.equal(hub.HELD_MAX, b.hub:info().held)
			b.hub:stop()
			assert.equal(0, b.hub:info().held)
		end)
	end)

	describe("a message before the hub object exists (hub.hold)", function()
		-- The receiver's late init builds every object; the driver registers the hub's commands at load and calls
		-- hub.hold while O.hub is nil.
		local function bare(sent, extra)
			local net = new_net({})
			local cfg = net.cfg
			local opts = { log = new_log(), timer = net.clock.timer, now = net.clock.now, config = cfg,
				send = function(to, name) sent[#sent + 1] = { to = to, name = name } end,
				siblings = function() return { 1201, 1202 } end, my_id = function() return 1202 end }
			for k, v in pairs(extra or {}) do opts[k] = v end
			return hub.new(opts), net
		end

		it("holds the seven names and nothing else, copies the parameters and holds at most HELD_MAX", function()
			for _, name in ipairs(hub.COMMANDS) do assert.is_true(hub.hold(name, { from = "1201" }), name) end
			assert.same({ false, "not a hub message" }, { hub.hold("AWOL_NOPE", { from = "1201" }) })
			assert.same({ false, "not a hub message" }, { hub.hold(nil, {}) })
			hub.clear()
			local params = { from = "1201" }
			assert.is_true(hub.hold("AWOL_HUB", params))
			params.from = "9999"
			local sent = {}
			local hb = bare(sent)
			assert.equal(1, hb:info().held, "the early queue counts as held")
			hb:start()
			assert.same({ "subscriber", 1201 }, { hb:role() }, "the copy still says 1201")
			hub.clear()
			for i = 1, hub.HELD_MAX + 5 do
				local ok, why = hub.hold("AWOL_HUB_ASK", { from = "1201" })
				assert.same(i <= hub.HELD_MAX, ok)
				if not ok then assert.equal("full", why) end
			end
			assert.equal(hub.HELD_MAX, bare({}):info().held)
		end)

		it("is handled by start() before the messages this object held itself, in arrival order", function()
			local sent = {}
			local hb = bare(sent)
			hub.hold("AWOL_HUB", { from = "1201" })           -- the announcement of a hub, before the object existed
			hb:command("AWOL_BYE", { from = "1201" })          -- its BYE, after the object existed and before start()
			assert.equal(2, hb:info().held)
			hb:start()
			assert.equal(0, hb:info().held)
			assert.same({ "none", nil }, { hb:role() },
				"announcement first, then BYE: no hub is left (the other order would end subscribed)")
			local subs = {}
			for _, m in ipairs(sent) do
				if m.name == "AWOL_SUB" then subs[#subs + 1] = m end
			end
			assert.equal(1, #subs, "one AWOL_SUB went to the hub that was announced")
			assert.equal(1201, subs[1].to)
		end)

		it("subscribes a device whose hub announced itself before the device's late init built the object", function()
			local net = new_net({})
			local a, b = net.device(1201, { address = HOST }), net.device(1202, { address = HOST })
			a.start()
			net.run()
			hub.hold("AWOL_HUB", { from = "1201" })            -- what the driver's early handler does with it
			b.start()
			net.run()
			assert.same({ "subscriber", 1201 }, { b.hub:role() })
			assert.is_true(b.hub:subscribed())
			assert.equal(0, b.hub:info().held)
			assert.equal(1, a.hub:info().subscribers)
		end)

		it("is dropped by a dormant start, by stop() and by hub.clear(), so a rebuilt late init replays nothing", function()
			local net = new_net({ share = false })
			local hb = hub.new({ log = new_log(), timer = net.clock.timer, now = net.clock.now, config = net.cfg,
				send = function() error("a dormant hub sends nothing") end, my_id = function() return 1202 end })
			hub.hold("AWOL_HUB", { from = "1201" })
			hb:start()
			assert.equal(0, hb:info().held, "SHARE_UDP is off: nothing is shared, nothing is replayed later")
			hub.hold("AWOL_HUB", { from = "1201" })
			assert.equal(1, hb:info().held)
			hb:stop()
			assert.equal(0, hb:info().held)
			hub.hold("AWOL_HUB", { from = "1201" })
			hub.clear()
			assert.equal(0, hb:info().held)
			local sent = {}
			local fresh = bare(sent)
			fresh:start()
			assert.same({ "AWOL_HUB_ASK" }, { sent[1].name }, "it asks, as a device that holds nothing does")
			assert.equal(1, #sent, "and the rebuilt object finds no stale announcement to subscribe to")
			assert.same({ "none", nil }, { fresh:role() })
		end)
	end)

	describe("who may subscribe (the hub's list is its own business)", function()
		it("takes AWOL_SUB only from a device the sibling lookup lists, and says so", function()
			local net, a = three()
			local before = net.count("AWOL_HUB", 1201)
			a.hub:command("AWOL_SUB", { from = "1299" })
			net.run()
			assert.equal(2, a.hub:info().subscribers, "1299 is not a device of this driver")
			assert.equal(before, net.count("AWOL_HUB", 1201), "and gets no confirmation")
			assert.equal(1, a.hub:info().dropped)
			assert.is_true(a.log.has("device 1299 asked for datagrams but is not a device of this driver"))
			net.udp("%2INPT=32\r", HOST, 41000)
			net.run()
			assert.equal(2, net.count("AWOL_DGRAM", 1201), "no datagram carrying an address and a MAC goes to it")
			for _, m in ipairs(net.sent) do assert.not_equal(1299, m.to, m.name) end
		end)

		it("keeps at most SUBS_MAX subscribers while the lookup is unknown, and a known one may always refresh", function()
			local known = true
			local net = new_net({})
			local a = net.device(1201, { address = HOST, siblings = function()
				if known then return net.ids() end
				return nil
			end })
			local b = net.device(1202, { address = HOST })
			a.start()
			b.start()
			net.run()
			assert.equal(1, a.hub:info().subscribers)
			known = false
			for i = 1, hub.SUBS_MAX + 5 do a.hub:command("AWOL_SUB", { from = tostring(3000 + i) }) end
			assert.equal(hub.SUBS_MAX, a.hub:info().subscribers, "the cap counts the one it already had")
			a.hub:command("AWOL_SUB", { from = "1202" })
			assert.equal(hub.SUBS_MAX, a.hub:info().subscribers, "a refresh of one it has is never refused")
		end)
	end)

	describe("who: the sibling round for G7 (AF3, §8.4)", function()
		it("collects what every sibling holds, and is done as soon as they all answered", function()
			local net, a, b, c = three()
			local t0 = net.clock.ms
			b.mine = { address = HOST, mac = MAC, verdict = "same", state = "idle" }
			c.mine = { address = HOST2, mac = MAC2, verdict = "mismatch", state = "armed" }
			local got
			a.hub:who(function(list, complete) got = { list, complete } end)
			assert.is_nil(got, "never before who() returns")
			net.run()
			assert.is_nil(got, "nor before the round's own timer: the replies are in, the callback is a tick later")
			net.run(1)
			assert.is_true(got[2], "complete, long before WHO_WAIT_MS")
			assert.equal(2, #got[1])
			local byid = {}
			for _, iam in ipairs(got[1]) do byid[iam.from] = iam end
			assert.same({ HOST, MAC, "same", "idle" },
				{ byid[1202].address, byid[1202].mac, byid[1202].verdict, byid[1202].state })
			assert.same({ HOST2, MAC2, "mismatch", "armed" },
				{ byid[1203].address, byid[1203].mac, byid[1203].verdict, byid[1203].state })
			assert.is_true(net.clock.ms - t0 < config.WHO_WAIT_MS, "done early")
		end)

		it("is incomplete after WHO_WAIT_MS when a sibling is silent, with the answers it has (MD5)", function()
			local net = new_net({})
			local a = net.device(1201, { address = HOST, siblings = function() return { 1201, 1202, 1203 } end })
			net.device(1202, { address = HOST2 })
			a.start()
			local got
			a.hub:who(function(list, complete) got = { list, complete } end)
			net.run(config.WHO_WAIT_MS - 1)
			assert.is_nil(got)
			net.devices[1202].start()
			net.run(1)
			assert.is_nil(got, "the timeout fires, the callback follows from its own timer")
			net.run(1)
			assert.is_false(got[2])
			assert.equal(1, #got[1], "1202 answered once its late init was over; 1203 never did")
			assert.equal(1202, got[1][1].from)
			assert.is_true(a.log.has("did not answer AWOL_WHO"))
		end)

		it("runs rounds side by side and never calls a round twice", function()
			local net, a = three()
			local first, second = 0, 0
			a.hub:who(function() first = first + 1 end)
			a.hub:who(function() second = second + 1 end)
			net.run()
			net.run(config.WHO_WAIT_MS * 2)
			assert.same({ 1, 1 }, { first, second })
			a.hub:command("AWOL_IAM", { from = "1202", address = HOST })
			net.run()
			assert.same({ 1, 1 }, { first, second }, "a late answer is nobody's")
		end)

		it("takes an answer from a device it did not ask for as nothing", function()
			local net = new_net({})
			local a = net.device(1201, { address = HOST, siblings = function() return { 1201, 1202 } end })
			net.device(1202, { address = HOST2 })
			net.device(1203, { address = HOST })
			a.start()
			local got
			a.hub:who(function(list, complete) got = { list, complete } end)
			a.hub:command("AWOL_IAM", { from = "1203", address = HOST })
			net.run(config.WHO_WAIT_MS + 1)
			assert.same({ {}, false }, got)
		end)

		it("answers AWOL_WHO from what the device holds, leaving out what it does not have", function()
			local net, a = three()
			net.devices[1202].mine = { address = HOST }
			a.hub:command("AWOL_WHO", { from = "1202" })
			net.run()
			local reply
			for _, m in ipairs(net.sent) do
				if m.name == "AWOL_IAM" and m.from == 1201 then reply = m end
			end
			assert.same({ HOST, MAC, "same", "idle", "1201" },
				{ reply.params.address, reply.params.mac, reply.params.verdict, reply.params.state, reply.params.from })
			local reply2
			net.devices[1202].hub:command("AWOL_WHO", { from = "1203" })
			net.run()
			for _, m in ipairs(net.sent) do
				if m.name == "AWOL_IAM" and m.from == 1202 then reply2 = m end
			end
			assert.same({ HOST, "1202" }, { reply2.params.address, reply2.params.from })
			assert.is_nil(reply2.params.mac, "an empty value is not sent")
		end)
	end)

	-- SendToDevice's delivery is not documented (inside the call, or later): every case that has to converge runs
	-- in both modes, for an hour of simulated time.
	for _, mode in ipairs({ "timer", "sync" }) do
		local how = mode == "sync" and "inside SendToDevice" or "later, from a timer"
		describe("convergence, messages delivered " .. how, function()
			local sync = mode == "sync"
			local HOUR = 3600000

			local function permutations(list)
				local out = {}
				local function go(rest, picked)
					if #rest == 0 then
						out[#out + 1] = picked
						return
					end
					for i = 1, #rest do
						local r, p = {}, {}
						for j, v in ipairs(rest) do
							if j ~= i then r[#r + 1] = v end
						end
						for _, v in ipairs(picked) do p[#p + 1] = v end
						p[#p + 1] = rest[i]
						go(r, p)
					end
				end
				go(list, {})
				return out
			end

			local function roles(devices)
				local out = {}
				for _, d in ipairs(devices) do out[#out + 1] = (d.hub:role()) end
				table.sort(out)
				return table.concat(out, ",")
			end

			-- Everyone is subscribed (or the hub) for the whole hour, and a datagram reaches every one of them.
			local function hold_for_an_hour(net, devices, hub_id)
				for _ = 1, 6 do
					net.run(HOUR / 6)
					for _, d in ipairs(devices) do
						assert.is_true(d.listener:status().receiving, "device " .. d.id .. " hears UDP 4352")
					end
				end
				for _, d in ipairs(devices) do
					local role, id = d.hub:role()
					assert.equal(hub_id, id, "device " .. d.id .. " names the hub")
					if d.id ~= hub_id then
						assert.same("subscriber", role)
						assert.is_true(d.hub:subscribed(), "device " .. d.id .. " is still confirmed after the hour")
					end
				end
				local hubd = net.devices[hub_id]
				assert.equal(#devices - 1, hubd.hub:info().subscribers, "the hub still lists every subscriber")
				local got = {}
				for _, d in ipairs(devices) do
					local n = #d.hints
					got[d.id] = n
				end
				net.udp("%2INPT=32\r", HOST, 41000)
				net.run()
				for _, d in ipairs(devices) do
					if d.address == HOST then
						assert.equal(got[d.id] + 1, #d.hints, "device " .. d.id .. " heard the datagram")
					end
				end
			end

			local function house(opts)
				opts = opts or {}
				opts.sync = sync
				local net = new_net(opts)
				local devices = {
					net.device(1201, { address = HOST }),
					net.device(1202, { address = HOST }),
					net.device(1203, { address = HOST }),
				}
				return net, devices
			end

			for _, order in ipairs(permutations({ 1, 2, 3 })) do
				for _, gap in ipairs({ true, false }) do
					it(string.format("elects one hub and keeps three devices subscribed: started %s%s", table.concat(order, ", "),
						gap and ", the clock running between starts" or ", all at once"), function()
						local net, devices = house()
						for _, i in ipairs(order) do
							devices[i].start()
							if gap then net.run() end
						end
						net.run()
						assert.equal("hub,subscriber,subscriber", roles(devices))
						local hub_id
						for _, d in ipairs(devices) do
							local role, id = d.hub:role()
							if role == "hub" then hub_id = id end
						end
						hold_for_an_hour(net, devices, hub_id)
					end)
				end
			end

			it("hands the socket to a subscriber when the hub says BYE, and everyone is subscribed to it for an hour", function()
				local net, devices = house()
				for _, d in ipairs(devices) do
					d.start()
					net.run()
				end
				local a, b, c = devices[1], devices[2], devices[3]
				a.hub:bye()                         -- the contract's order: BYE first, the socket is destroyed after it
				a.listener:stop()
				net.run(hub.retry_ms(net.cfg, 3))   -- a subscriber whose first bind found the socket busy retries on the schedule
				assert.equal("hub,subscriber", roles({ b, c }))
				local hub_id = (b.hub:role()) == "hub" and 1202 or 1203
				hold_for_an_hour(net, { b, c }, hub_id)
			end)

			it("resolves two hubs that both hold the socket (K9a) to the lower id, whichever started first", function()
				for _, order in ipairs({ { 1, 2 }, { 2, 1 } }) do
					for _, gap in ipairs({ true, false }) do
						local net, devices = house({ reuse = true })
						local a, b = devices[1], devices[2]
						for _, i in ipairs(order) do
							devices[i].start()
							if gap then net.run() end
						end
						net.run()
						assert.same({ "hub", 1201 }, { a.hub:role() })
						assert.same({ "subscriber", 1201 }, { b.hub:role() })
						assert.same({ a }, net.holders, "only one holds the socket")
						-- 1203's late init has not run: its messages wait, and a hub that was told nothing is not a problem
						net.run(HOUR)
						assert.is_true(b.hub:subscribed(), "b is still confirmed after the hour")
						assert.is_false(b.listener:status().bound)
						assert.equal(1, a.hub:info().subscribers)
					end
				end
			end)
		end)
	end

	describe("a delivery inside SendToDevice", function()
		it("does not let a hub that yields go on announcing itself to the rest of the list", function()
			local net = new_net({ reuse = true, sync = true })
			local a, b = net.device(1201, { address = HOST }), net.device(1202, { address = HOST })
			net.device(1203, { address = HOST })
			a.start()
			b.start()
			assert.same({ "subscriber", 1201 }, { b.hub:role() })
			assert.equal(1, net.plain_hub(1202), "one announcement, to 1201: the reply made 1202 yield before it reached 1203")
		end)

		it("keeps the refresh timer a confirmation arms: the subscription does not lapse", function()
			local net = new_net({ sync = true })
			local a, b = net.device(1201, { address = HOST }), net.device(1202, { address = HOST })
			a.start()
			b.start()
			assert.is_true(b.hub:subscribed())
			assert.is_false(b.hub:info().awaiting, "confirmed inside the send")
			local subs = net.count("AWOL_SUB", 1202)
			net.run(config.SUB_REFRESH_MS)
			assert.equal(subs + 1, net.count("AWOL_SUB", 1202), "the refresh went out on time, not a resend")
			net.run(config.SUB_REFRESH_MS * 5)
			assert.equal(subs + 6, net.count("AWOL_SUB", 1202), "one refresh every SUB_REFRESH_MS")
			assert.equal(1, a.hub:info().subscribers)
		end)
	end)

	describe("stopping", function()
		it("cancels every timer and drops waiting callers silently", function()
			local net, a, b = three()
			local called = false
			a.hub:who(function() called = true end)
			a.hub:stop()
			b.hub:stop()
			net.run(2 * 3600000)
			assert.is_false(called)
			a.hub:command("AWOL_SUB", { from = "1202" })
			a.hub:who(function() called = true end)
			net.run(10)
			assert.is_false(called)
			assert.same({ false, "not the hub" }, { b.hub:forward({ cmd = "INPT", value = "32" }, HOST, 1) })
		end)

		it("survives a send that raises and a listener that is missing", function()
			local net = new_net({})
			local log = new_log()
			local bare = hub.new({ log = log, timer = net.clock.timer, now = net.clock.now, config = net.cfg,
				send = function() error("boom") end, siblings = function() return { 1201, 1202 } end,
				my_id = function() return 1201 end })
			bare:start()
			bare:command("AWOL_HUB", { from = "1202" })
			assert.same({ "subscriber", 1202 }, { bare:role() })
			assert.is_true(log.has("AWOL_SUB to device 1202 failed: "))
			assert.is_false(bare:subscribed())
			bare:bye()
			bare:stop()
		end)
	end)

	describe("the retry schedule", function()
		it("is HUB_RETRY_MS and then LISTEN_RETRY_MS while devices share the port", function()
			local cfg = with({ SHARE_UDP = true })
			assert.same({ 2000, 10000, 60000, config.LISTEN_RETRY_MS }, {
				hub.retry_ms(cfg, 1), hub.retry_ms(cfg, 2), hub.retry_ms(cfg, 3), hub.retry_ms(cfg, 4) })
		end)

		it("drives the listener's bind retries", function()
			local net, _, b = three()
			local at = {}
			for _, e in ipairs(b.log.lines) do
				local n = e:match("trying again in (%d+) s")
				if n then at[#at + 1] = tonumber(n) end
			end
			assert.same({ 2 }, at, "the first retry of a device that failed to bind: 2 s")
			net.run(2000)
			assert.is_true(b.log.has("trying again in 10 s"))
		end)
	end)
end)
