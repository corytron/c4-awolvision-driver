-- projector/listener.lua (docs/v1-design.md §4.14, §5.6, V18; docs/research/08-firmware-reread.md
-- R2.4; docs/edge-cases-projector.md A1, S4, N8, rule 12; docs/edge-cases-control4.md X3, X4):
-- UDP 4352 with no delimiter, datagrams as rate-limited hints from the bound address or carrying
-- the MAC in use, a failed bind reported and retried, never fought over, and the search.
local listener = require("projector.listener")
local config = require("projector.config")
local fake = require("helpers.fake_c4")
local fake_projector = require("helpers.fake_projector")

local HOST, HOST2, CONTROLLER = "10.0.2.160", "10.0.2.161", "10.0.2.10"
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

-- A fake clock with one-shot timers.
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

-- The listener over spec doubles of §4.14's ctx. opts: address, mac, bind, config, armed, subscribed, and the
-- optional ctx functions of the hub: forward (true), role (a table { role, hub }), retry_ms (a function).
local function new_rig(opts)
	opts = opts or {}
	local r = {
		clock = new_clock(), log = new_log(), creates = {}, destroys = {}, broadcasts = {},
		hints = {}, ackns = {}, ackn_full = {}, statuses = {}, candidates = {}, forwards = {}, events = {},
		address = (opts.address ~= false) and (opts.address or HOST) or nil,    -- address = false: none
		mac = opts.mac, armed = opts.armed, subscribed = opts.subscribed,
		role = opts.role, broadcast_ok = true,
		bind = opts.bind or function() return true end,
	}
	local ctx = {
		log = r.log, timer = r.clock.timer, now = r.clock.now, config = opts.config or config,
		create = function(port, delim, udp)
			r.creates[#r.creates + 1] = { port, delim, udp }
			return r.bind(#r.creates)
		end,
		destroy = function(port) r.destroys[#r.destroys + 1] = port end,
		broadcast = function(payload, port)
			if not r.broadcast_ok then error("the broadcast failed") end
			r.broadcasts[#r.broadcasts + 1] = { payload, port }
		end,
		address = function() return r.address end,
		mac = function() return r.mac end,
		on_hint = function(dg) r.hints[#r.hints + 1] = dg end,
		on_ackn = function(ip, mac, port, at)
			r.ackns[#r.ackns + 1] = { ip, mac }
			r.ackn_full[#r.ackn_full + 1] = { ip, mac, port, at }
		end,
		on_status = function(s) r.statuses[#r.statuses + 1] = s end,
		armed = function() return r.armed end,
		on_candidate = function(c) r.candidates[#r.candidates + 1] = c end,
		subscribed = function() return r.subscribed end,
	}
	if opts.forward then
		ctx.forward = function(item, ip, port) r.forwards[#r.forwards + 1] = { item, ip, port } end
	end
	if opts.role then ctx.role = function() return r.role[1], r.role[2] end end
	if opts.retry_ms then ctx.retry_ms = opts.retry_ms end
	r.l = listener.new(ctx)
	r.l:watch(function(event) r.events[#r.events + 1] = event end)
	return r
end

local function cmds(hints)
	local out = {}
	for i, h in ipairs(hints) do out[i] = h.cmd end
	return out
end

describe("projector.listener", function()
	it("binds UDP 4352 as a UDP server with no delimiter, once", function()
		local r = new_rig()
		r.l:start()
		r.l:start()
		assert.same({ { 4352, "", true } }, r.creates)
		local s = r.l:status()
		assert.is_true(s.bound)
		assert.is_nil(s.err)
		assert.equal(1, #r.statuses)
	end)

	it("reports a failed bind, tries again every LISTEN_RETRY_MS, and never fights over the port (X3, X4)", function()
		local r = new_rig({ bind = function(n)
			if n < 3 then return false, "port 4352 is in use" end
			return true
		end })
		r.l:start()
		local s = r.l:status()
		assert.is_false(s.bound)
		assert.equal("port 4352 is in use", s.err)
		assert.equal(r.clock.ms + config.LISTEN_RETRY_MS, s.retry_at)
		assert.is_true(r.log.has("UDP 4352 not bound (port 4352 is in use): polling only"))
		r.l:start()
		assert.equal(1, #r.creates, "start again while a retry waits: nothing")
		r.clock.advance(config.LISTEN_RETRY_MS - 1)
		assert.equal(1, #r.creates)
		r.clock.advance(1)
		assert.equal(2, #r.creates)
		r.clock.advance(config.LISTEN_RETRY_MS)
		assert.equal(3, #r.creates)
		assert.is_true(r.l:status().bound)
		assert.same({}, r.destroys, "never destroys a server it does not hold")
		r.clock.advance(10 * config.LISTEN_RETRY_MS)
		assert.equal(3, #r.creates)
		assert.equal(2, #r.statuses, "told when it failed and when it bound")
	end)

	-- 2.0 (docs/projector-driver-design.md L2 (a), (b)): the driver's ctx.yield is family:yield_to(address())
	it("leaves the port to the device ctx.yield names, says so, and looks again on the schedule", function()
		local r = new_rig({ address = false, retry_ms = function(n) return ({ 2000, 10000, 60000 })[n] or 60000 end })
		local to = 1201
		r.l.ctx.yield = function() return to end
		r.l:start()
		assert.same({}, r.creates, "no server while the port is that device's")
		local s = r.l:status()
		assert.same({ false, false, nil, 1201 }, { s.bound, s.receiving, s.err, s.yielded })
		assert.equal(r.clock.ms + 2000, s.retry_at)
		assert.is_true(r.log.has("info: listener: UDP 4352 left to device 1201, which has an address"))
		assert.same({ "failed" }, r.events, "the hub hears a bind that did not happen")
		assert.same({ false, "not listening" }, { r.l:search() }, "nothing could be heard")
		r.clock.advance(2000 + 10000)
		assert.same({}, r.creates)
		assert.is_false(r.log.has("info: listener: UDP 4352 left to device 1201, which has an address (this device has "
			.. "none); looking again in 1 min"), "said once at info, then at debug")
		to = nil   -- that device is gone, or lost its address
		r.clock.advance(60000)
		assert.same({ { 4352, "", true } }, r.creates)
		assert.same({ true, nil }, { r.l:status().bound, r.l:status().yielded })
	end)

	it("binds at once on rebind when the device gets an address, and keeps a server it holds", function()
		local r = new_rig({ address = false })
		r.l.ctx.yield = function() return r.address == nil and 1201 or nil end
		r.l:start()
		assert.same({}, r.creates)
		r.address = HOST
		assert.is_true(r.l:rebind())
		assert.same({ { 4352, "", true } }, r.creates)
		assert.is_nil(r.l:status().retry_at, "the schedule is over")
		r.address = nil   -- cleared while bound: the server is kept (no release with no address)
		r.clock.advance(10 * config.LISTEN_RETRY_MS)
		assert.same({}, r.destroys)
		assert.is_true(r.l:status().bound)
	end)

	it("warns at the first failed bind of a schedule and repeats it at debug", function()
		local r = new_rig({ bind = function() return false, "port 4352 is in use" end,
			retry_ms = function(n) return ({ 2000, 10000, 60000 })[n] or 60000 end })
		local function count()
			local warns, debugs = 0, 0
			for _, line in ipairs(r.log.lines) do
				if line:find("UDP 4352 not bound", 1, true) then
					if line:find("^warn") then warns = warns + 1 elseif line:find("^debug") then debugs = debugs + 1 end
				end
			end
			return { warns, debugs }
		end
		r.l:start()
		r.clock.advance(2000 + 10000 + 60000 + 60000)
		assert.same({ 1, 4 }, count())
		assert.equal(5, #r.creates, "at 0, 2 s, 12 s, 72 s and 132 s")
		r.l:rebind()
		assert.same({ 2, 4 }, count(), "a rebind starts a schedule: its first failure warns again")
	end)

	it("binds nothing while LISTEN_UDP is off", function()
		local r = new_rig({ config = with({ LISTEN_UDP = false }) })
		r.l:start()
		assert.same({}, r.creates)
		assert.same({ false, "switched off" }, { r.l:status().bound, r.l:status().err })
		assert.same({ false, "not listening" }, { r.l:search() })
	end)

	it("turns a datagram into a hint that triggers a read, never into a state", function()
		local r = new_rig({ mac = MAC })
		r.l:start()
		r.l:data_in(101, "%2INPT=32\r", HOST, 41000)
		assert.equal(1, #r.hints)
		local h = r.hints[1]
		assert.same({ "INPT", "32", HOST, 41000 }, { h.cmd, h.value, h.ip, h.port })
		assert.equal(r.clock.ms, h.at)
		assert.same({}, r.ackns)
		assert.same({ at = r.clock.ms, cmd = "INPT", ip = HOST }, r.l:status().last)
		assert.is_nil(r.l.power, "the listener keeps no projector state")
	end)

	it("accepts a datagram only from the bound address or carrying the MAC in use", function()
		local r = new_rig({ mac = MAC })
		r.l:start()
		r.l:data_in(1, "%2POWR=1\r", HOST, 41001)
		r.l:data_in(1, "%2INPT=31\r", HOST2, 41002)                -- another projector's input
		r.l:data_in(1, "%2LKUP=" .. MAC_UPPER .. "\r", HOST2, 41003) -- this projector, at a new address (A1)
		r.l:data_in(1, "%2LKUP=" .. MAC2_UPPER .. "\r", HOST2, 41004)
		r.l:data_in(1, "%2ACKN=" .. MAC2_UPPER, HOST2, 4352)
		r.l:data_in(1, "%2ACKN=" .. MAC_UPPER, HOST2, 4352)
		assert.same({ "POWR", "LKUP", "ACKN" }, cmds(r.hints))
		assert.same({ HOST, HOST2, HOST2 }, { r.hints[1].ip, r.hints[2].ip, r.hints[3].ip })
		assert.equal(MAC, r.hints[2].mac)
		assert.same({ { HOST2, MAC2 }, { HOST2, MAC } }, r.ackns, "every search reply reaches on_ackn")
		assert.equal(3, r.l:status().dropped)
		r.address = nil
		r.mac = nil
		r.l:data_in(1, "%2POWR=1\r", HOST, 41005)
		assert.equal(3, #r.hints, "no address and no MAC: nothing is this projector's")
	end)

	it("gives at most HINTS_PER_MIN hints a minute", function()
		local r = new_rig()
		r.l:start()
		for i = 1, config.HINTS_PER_MIN + 5 do
			r.l:data_in(1, "%2INPT=3" .. (i % 4 + 1) .. "\r", HOST, 41000 + i)
			r.clock.advance(1000)
		end
		assert.equal(config.HINTS_PER_MIN, #r.hints)
		assert.equal(5, r.l:status().limited)
		r.clock.advance(60000)
		r.l:data_in(1, "%2INPT=31\r", HOST, 42000)
		assert.equal(config.HINTS_PER_MIN + 1, #r.hints)
	end)

	it("parses each item of a datagram, ended by CR or by nothing (08 R2.4)", function()
		local r = new_rig({ mac = MAC })
		r.l:start()
		r.l:data_in(1, "%2LKUP=" .. MAC_UPPER .. "\r%2POWR=1\r", HOST, 41000)
		r.l:data_in(1, "%2ACKN=" .. MAC_UPPER, HOST, 4352)
		assert.same({ "LKUP", "POWR", "ACKN" }, cmds(r.hints))
		assert.same({ { HOST, MAC } }, r.ackns)
	end)

	it("drops what is not the projector's: noise, an oversized datagram's tail, this controller's own search", function()
		local r = new_rig({ mac = MAC })
		r.l:start()
		r.l:data_in(1, "%2SRCH\r", CONTROLLER, 50000)
		r.l:data_in(1, "hello", HOST, 41000)
		r.l:data_in(1, nil, HOST, 41000)
		r.l:data_in(1, string.rep("x", 5000) .. "%2INPT=31\r", HOST, 41000)
		assert.same({}, r.hints)
		assert.same({}, r.ackns)
		assert.equal(3, r.l:status().dropped)
	end)

	it("sends the search as one %2SRCH CR broadcast to port 4352, only while listening", function()
		local r = new_rig({ bind = function() return false, "in use" end })
		assert.same({ false, "not listening" }, { r.l:search() })
		r.l:start()
		assert.same({ false, "not listening" }, { r.l:search() }, "no reply could be heard (N8)")
		assert.same({}, r.broadcasts)
		r.bind = function() return true end
		r.clock.advance(config.LISTEN_RETRY_MS)
		assert.is_true(r.l:search())
		assert.same({ { "%2SRCH\r", 4352 } }, r.broadcasts)
		assert.equal(r.clock.ms, r.l:status().searched)
	end)

	it("stops: destroys only its own server, cancels the retry, ignores later datagrams", function()
		local r = new_rig()
		r.l:start()
		r.l:stop()
		assert.same({ 4352 }, r.destroys)
		r.l:data_in(1, "%2INPT=31\r", HOST, 41000)
		assert.same({}, r.hints)
		assert.same({ false, "stopped" }, { r.l:search() })
		local failed = new_rig({ bind = function() return false, "in use" end })
		failed.l:start()
		failed.l:stop()
		failed.clock.advance(config.LISTEN_RETRY_MS * 2)
		assert.equal(1, #failed.creates, "the retry is cancelled")
		assert.same({}, failed.destroys, "the port it never held is left alone")
	end)

	describe("candidates for the address module (V46, address-follow §6.1, §7.1)", function()
		local MAC3_UPPER, MAC3 = "00:00:5E:00:53:03", "00:00:5e:00:53:03"

		it("hands an LKUP or ACKN from an unknown address to an armed device, as a candidate and not as a hint",
			function()
			local r = new_rig({ armed = true, address = false })
			r.l:start()
			r.l:data_in(1, "%2LKUP=" .. MAC2_UPPER .. "\r", HOST2, 41000)
			r.l:data_in(1, "%2ACKN=" .. MAC3_UPPER, HOST, 4352)
			assert.same({}, r.hints, "a datagram of a projector this device does not know is never a hint")
			assert.equal(2, #r.candidates)
			local c = r.candidates[1]
			assert.same({ "LKUP", MAC2_UPPER:lower(), HOST2, 41000 }, { c.cmd, c.mac, c.ip, c.port })
			assert.same({ HOST2, "lkup", r.clock.ms }, { c.address, c.source, c.at }, "the candidate's own fields too")
			assert.same({ "ackn", HOST, MAC3 }, { r.candidates[2].source, r.candidates[2].address, r.candidates[2].mac })
			assert.equal(2, r.l:status().candidates)
			assert.same({ { HOST, MAC3, 4352, r.clock.ms } }, r.ackn_full, "every ACKN also reaches on_ackn, port and time too")
		end)

		it("hands nothing to a device that is not armed, and never a POWR or INPT", function()
			local r = new_rig({ armed = false, address = HOST, mac = MAC })
			r.l:start()
			r.l:data_in(1, "%2LKUP=" .. MAC2_UPPER .. "\r", HOST2, 41000)
			r.l:data_in(1, "%2ACKN=" .. MAC2_UPPER, HOST2, 4352)
			assert.same({}, r.candidates)
			r.armed = true
			r.l:data_in(1, "%2POWR=1\r%2INPT=32\r", HOST2, 41000)
			assert.same({}, r.candidates, "only an LKUP or ACKN carries a MAC")
			assert.equal(4, r.l:status().dropped, "and every item was dropped")
		end)

		it("raises nothing when the optional functions of the ctx are absent", function()
			local bare = listener.new({ log = new_log(), timer = new_clock().timer, now = function() return 0 end,
				config = config })
			bare:start()
			assert.is_false(bare:status().bound, "no create function: nothing bound, nothing raised")
			assert.same({ false, "not listening" }, { bare:search("finder") })
			bare:data_in(1, "%2LKUP=" .. MAC_UPPER .. "\r", HOST, 41000)
			bare:stop()
		end)

		it("keeps at most LKUP_ANY_PER_MIN candidates of an unknown MAC a minute", function()
			local r = new_rig({ armed = true, address = false })
			r.l:start()
			for i = 1, config.LKUP_ANY_PER_MIN + 4 do
				r.l:data_in(1, string.format("%%2LKUP=00:00:5E:00:53:%02X\r", 16 + i), "198.51.100." .. (10 + i), 41000)
				r.clock.advance(1000)
			end
			assert.equal(config.LKUP_ANY_PER_MIN, #r.candidates)
			assert.equal(4, r.l:status().limited)
			r.clock.advance(60000)
			r.l:data_in(1, "%2LKUP=" .. MAC2_UPPER .. "\r", HOST2, 41000)
			assert.equal(config.LKUP_ANY_PER_MIN + 1, #r.candidates, "the minute slides")
		end)

		it("makes the projector at another address a hint and a candidate (T1), within HINTS_PER_MIN", function()
			local r = new_rig({ armed = false, address = HOST, mac = MAC })
			r.l:start()
			r.l:data_in(1, "%2LKUP=" .. MAC_UPPER .. "\r", HOST2, 41000)
			assert.same({ "LKUP" }, cmds(r.hints))
			assert.equal(1, #r.candidates)
			assert.same({ HOST2, MAC, "lkup" }, { r.candidates[1].address, r.candidates[1].mac, r.candidates[1].source })
			r.l:data_in(1, "%2ACKN=" .. MAC_UPPER, HOST2, 4352)
			assert.same({ "ackn" }, { r.candidates[2].source }, "a search reply too")
			for i = 1, config.HINTS_PER_MIN + 3 do
				r.l:data_in(1, "%2LKUP=" .. MAC_UPPER .. "\r", HOST2, 41000 + i)
			end
			assert.equal(config.HINTS_PER_MIN, #r.hints, "the same cap as every hint")
			assert.equal(config.HINTS_PER_MIN, #r.candidates, "and no candidate beyond it")
		end)

		it("makes nothing a candidate that comes from the bound address or carries another MAC while not armed",
			function()
			local r = new_rig({ armed = false, address = HOST, mac = MAC })
			r.l:start()
			r.l:data_in(1, "%2LKUP=" .. MAC_UPPER .. "\r", HOST, 41000)     -- the bound address, the MAC in use
			r.l:data_in(1, "%2ACKN=" .. MAC2_UPPER, HOST, 4352)             -- the bound address, another MAC
			r.l:data_in(1, "%2INPT=32\r", HOST, 41000)
			assert.same({ "LKUP", "ACKN", "INPT" }, cmds(r.hints), "all are hints")
			assert.same({}, r.candidates, "none is a candidate")
		end)
	end)

	describe("the hub's side: forwarding and receiving (V49, address-follow §8)", function()
		it("gives every parsed item to forward while it holds the socket and SHARE_UDP is true", function()
			local r = new_rig({ forward = true, mac = MAC, config = with({ SHARE_UDP = true }) })
			r.l:start()
			r.l:data_in(1, "%2LKUP=" .. MAC2_UPPER .. "\r%2INPT=33\r", HOST2, 41000)
			r.l:data_in(1, "%2ACKN=" .. MAC_UPPER, HOST, 4352)
			assert.equal(3, #r.forwards)
			local first = r.forwards[1]
			assert.same({ "LKUP", MAC2, HOST2, 41000 }, { first[1].cmd, first[1].mac, first[2], first[3] })
			assert.same({ "INPT", "33" }, { r.forwards[2][1].cmd, r.forwards[2][1].value })
			assert.same({ "ACKN", MAC }, { r.forwards[3][1].cmd, r.forwards[3][1].mac })
			assert.same({ "ACKN" }, cmds(r.hints), "its own acceptance ran too: only the ACKN from the bound address")
		end)

		it("forwards nothing with SHARE_UDP false, without the socket, or without a forward function", function()
			local off = new_rig({ forward = true })
			off.l:start()
			off.l:data_in(1, "%2INPT=33\r", HOST, 41000)
			assert.same({}, off.forwards, "SHARE_UDP is false by default")
			local held = new_rig({ forward = true, config = with({ SHARE_UDP = true }),
				bind = function() return false, "in use" end })
			held.l:start()
			held.l:data_in(1, "%2INPT=33\r", HOST, 41000)
			assert.same({}, held.forwards, "a device that does not hold the socket hears nothing it could forward")
			local bare = new_rig({ config = with({ SHARE_UDP = true }) })
			bare.l:start()
			bare.l:data_in(1, "%2INPT=33\r", HOST, 41000)
			assert.equal(1, #bare.hints)
		end)

		it("runs the same acceptance on an item the hub forwarded, and never forwards it again", function()
			local r = new_rig({ forward = true, mac = MAC, config = with({ SHARE_UDP = true }),
				bind = function() return false, "in use" end, armed = false })
			r.l:start()
			assert.is_true(r.l:forwarded({ cmd = "INPT", value = "32" }, HOST, 41000))
			assert.is_true(r.l:forwarded({ cmd = "LKUP", value = MAC_UPPER, mac = MAC_UPPER }, HOST2, "41001"))
			assert.is_true(r.l:forwarded({ cmd = "ACKN", value = MAC2_UPPER, mac = MAC2_UPPER }, HOST2, 4352))
			assert.same({ "INPT", "LKUP" }, cmds(r.hints), "from the bound address, or carrying the MAC in use")
			assert.same({ HOST2, MAC }, { r.hints[2].ip, r.hints[2].mac })
			assert.equal(41001, r.hints[2].port, "a port that came as text is a number again")
			assert.same({ { HOST2, MAC2 } }, r.ackns, "an ACKN reaches on_ackn however it arrived")
			assert.equal(1, #r.candidates, "the LKUP carrying the MAC in use is a candidate")
			assert.same({}, r.forwards, "a forwarded item is never forwarded again")
			assert.equal(3, r.l:status().forwarded)
		end)

		it("refuses what is no item: a bad command, no sender, an LKUP or ACKN without a MAC", function()
			local r = new_rig({ mac = MAC })
			r.l:start()
			assert.is_false(r.l:forwarded(nil, HOST, 1))
			assert.is_false(r.l:forwarded({ cmd = "SRCH" }, HOST, 1))
			assert.is_false(r.l:forwarded({ cmd = "INPT" }, nil, 1))
			assert.is_false(r.l:forwarded({ cmd = "LKUP", mac = "nonsense" }, HOST, 1))
			assert.is_false(r.l:forwarded({ cmd = "ACKN" }, HOST, 1))
			assert.same({}, r.hints)
			r.l:stop()
			assert.is_false(r.l:forwarded({ cmd = "INPT", value = "31" }, HOST, 1))
		end)

		it("is receiving when it holds the socket, or (SHARE_UDP true) a hub confirmed its subscription", function()
			local sub = new_rig({ config = with({ SHARE_UDP = true }), subscribed = true,
				bind = function() return false, "in use" end })
			sub.l:start()
			local s = sub.l:status()
			assert.same({ false, true }, { s.bound, s.receiving }, "a subscriber: not bound, but it can hear")
			assert.equal("in use", s.err, "the bind error stays for the log and Control Ports")
			assert.same({ "subscriber", nil }, { s.role, s.hub }, "without a hub object the role is read from the state")
			sub.subscribed = false
			assert.is_false(sub.l:status().receiving, "the refresh was not confirmed")
			local off = new_rig({ subscribed = true, bind = function() return false, "in use" end })
			off.l:start()
			assert.is_false(off.l:status().receiving, "SHARE_UDP false: receiving equals bound")
			local own = new_rig({})
			own.l:start()
			assert.same({ true, true }, { own.l:status().bound, own.l:status().receiving })
		end)

		it("searches while it is only receiving, because the hub forwards the replies", function()
			local sub = new_rig({ config = with({ SHARE_UDP = true }), subscribed = true,
				bind = function() return false, "in use" end })
			sub.l:start()
			assert.is_true(sub.l:search("finder"))
			assert.same({ { "%2SRCH\r", 4352 } }, sub.broadcasts)
			sub.subscribed = false
			sub.clock.advance(120000)
			assert.same({ false, "not listening" }, { sub.l:search("finder") }, "no reply could be heard (N8)")
		end)

		it("says its role and hub from the hub object, and tells on_status when they change", function()
			local r = new_rig({ config = with({ SHARE_UDP = true }), role = { "subscriber", 1204 }, subscribed = true,
				bind = function() return false, "in use" end })
			r.l:start()
			local s = r.l:status()
			assert.same({ "subscriber", 1204 }, { s.role, s.hub })
			local told = #r.statuses
			r.l:refresh()
			assert.equal(told, #r.statuses, "nothing changed: nobody is told")
			r.role = { "none", nil }
			r.subscribed = false
			r.l:refresh()
			assert.equal(told + 1, #r.statuses)
			assert.same({ "none", false }, { r.statuses[#r.statuses].role, r.statuses[#r.statuses].receiving })
			assert.equal("changed", r.events[#r.events], "the watchers hear it too")
		end)

		it("falls back to role none when SHARE_UDP is false and hub when it holds the socket with it true", function()
			local off = new_rig({})
			off.l:start()
			assert.same({ "none", nil }, { off.l:status().role, off.l:status().hub })
			local on = new_rig({ config = with({ SHARE_UDP = true }) })
			on.l:start()
			assert.equal("hub", on.l:status().role)
		end)
	end)

	describe("binding again: retry_ms, rebind and release (V49, address-follow §8.2)", function()
		local steps = function(n) return ({ 2000, 10000, 60000 })[n] end

		it("retries at the hub's schedule, then at LISTEN_RETRY_MS, and starts it over after a bind", function()
			local failing = true
			local r = new_rig({ retry_ms = steps, bind = function()
				if failing then return false, "in use" end
				return true
			end })
			r.l:start()
			assert.equal(r.clock.ms + 2000, r.l:status().retry_at)
			assert.is_true(r.log.has("trying again in 2 s"))
			r.clock.advance(2000)
			assert.equal(r.clock.ms + 10000, r.l:status().retry_at)
			r.clock.advance(10000)
			assert.equal(r.clock.ms + 60000, r.l:status().retry_at)
			assert.is_true(r.log.has("trying again in 1 min"))
			r.clock.advance(60000)
			assert.equal(r.clock.ms + config.LISTEN_RETRY_MS, r.l:status().retry_at, "past the schedule: the hourly retry")
			failing = false
			r.clock.advance(config.LISTEN_RETRY_MS)
			assert.is_true(r.l:status().bound)
			assert.same({ "failed", "failed", "failed", "failed", "bound" }, r.events)
		end)

		it("falls back to LISTEN_RETRY_MS when the schedule answers nothing usable", function()
			for _, bad in ipairs({ function() return nil end, function() return 0 end, function() return "soon" end,
				function() error("boom") end }) do
				local r = new_rig({ retry_ms = bad, bind = function() return false, "in use" end })
				r.l:start()
				assert.equal(r.clock.ms + config.LISTEN_RETRY_MS, r.l:status().retry_at)
			end
		end)

		it("rebinds at once, cancels the pending retry and starts the schedule over", function()
			local ok = false
			local r = new_rig({ retry_ms = steps, bind = function()
				if ok then return true end
				return false, "in use"
			end })
			r.l:start()
			r.clock.advance(2000)
			assert.equal(r.clock.ms + 10000, r.l:status().retry_at)
			assert.same({ false, "in use" }, { r.l:rebind() })
			assert.equal(r.clock.ms + 2000, r.l:status().retry_at, "the schedule starts over: 2 s again")
			assert.equal(3, #r.creates)
			r.clock.advance(1999)
			assert.equal(3, #r.creates, "one timer, not two")
			ok = true
			assert.is_true(r.l:rebind())
			assert.is_true(r.l:status().bound)
			assert.is_nil(r.l:status().retry_at)
			r.clock.advance(120000)
			assert.equal(4, #r.creates, "the cancelled retry never fires and never rebinds a bound socket")
			assert.is_true(r.l:rebind(), "already bound: nothing to do")
			assert.equal(4, #r.creates)
		end)

		it("rebinds nothing when stopped or switched off", function()
			local off = new_rig({ config = with({ LISTEN_UDP = false }) })
			off.l:start()
			assert.same({ false, "switched off" }, { off.l:rebind() })
			local r = new_rig({})
			r.l:start()
			r.l:stop()
			assert.same({ false, "stopped" }, { r.l:rebind() })
			assert.same({ false, "stopped" }, { r.l:search("click") })
		end)

		it("gives the socket up for a hub with a lower id, retries nothing, and binds again only on rebind", function()
			local r = new_rig({ retry_ms = steps })
			assert.is_false(r.l:release(), "nothing held, nothing to give")
			r.l:start()
			assert.is_true(r.l:release())
			assert.same({ 4352 }, r.destroys)
			local s = r.l:status()
			assert.same({ false, false }, { s.bound, s.receiving })
			assert.is_nil(s.err)
			assert.is_nil(s.retry_at)
			r.clock.advance(10 * config.LISTEN_RETRY_MS)
			assert.equal(1, #r.creates, "no retry after a release: the socket is the hub's now")
			assert.same({ "bound", "released" }, r.events)
			assert.is_true(r.l:rebind())
			assert.is_true(r.l:status().bound)
			r.l:stop()
			assert.same({ 4352, 4352 }, r.destroys)
		end)

		it("tells a watcher about every attempt, and survives a watcher that raises", function()
			local r = new_rig({ bind = function() return false, "in use" end })
			r.l:watch(function() error("boom") end)
			r.l:start()
			r.clock.advance(config.LISTEN_RETRY_MS)
			assert.same({ "failed", "failed" }, r.events, "the second attempt changed nothing and is still an event")
			assert.equal(1, #r.statuses, "on_status only when something changed")
			assert.is_true(r.log.has("a watcher failed"))
		end)
	end)

	describe("search(owner): the one place that keeps the gap and the hourly cap (AF11)", function()
		local GAP, CAP, HOUR = config.FOLLOW_SEARCH_GAP_MS, config.SEARCHES_PER_HOUR, listener.HOUR_MS

		-- search()'s answer without its third value.
		local function ask(r, owner)
			local ok, why = r.l:search(owner)
			return { ok, why }
		end

		it("refuses a non-click search inside the gap, whoever asked, and says when it may go", function()
			local r = new_rig({})
			r.l:start()
			assert.is_true(r.l:search("finder"))
			local sent_at = r.clock.ms
			assert.same({ false, "gap", sent_at + GAP }, { r.l:search("address") })
			assert.same({ false, "gap" }, ask(r, "identity"))
			assert.equal(1, #r.broadcasts)
			assert.equal(2, r.l:status().refused)
			r.clock.advance(GAP - 1)
			assert.same({ false, "gap" }, ask(r, "identity"))
			r.clock.advance(1)
			assert.is_true(r.l:search("identity"))
			assert.equal(2, #r.broadcasts)
		end)

		it("takes a search with no owner for a non-click, so a caller that forgets is capped, not free", function()
			local r = new_rig({})
			r.l:start()
			assert.is_true(r.l:search())
			assert.same({ false, "gap" }, ask(r, nil))
			assert.same({ false, "gap" }, ask(r, ""))
			assert.same({ false, "gap" }, ask(r, 42))
		end)

		it("lets a click through the gap, and counts it", function()
			local r = new_rig({})
			r.l:start()
			assert.is_true(r.l:search("address"))
			assert.is_true(r.l:search("click"))
			assert.is_true(r.l:search({ owner = "finder", click = true }))
			assert.is_true(r.l:search("find_projector"))
			assert.equal(4, #r.broadcasts)
			assert.equal(4, r.l:status().searches)
			assert.same({ false, "gap" }, ask(r, "finder"), "a click does not reset the gap: the address search set it")
			assert.same({ false, "gap" }, ask(r, { owner = "finder", click = false }))
			r.clock.advance(GAP)
			assert.is_true(r.l:search("finder"))
		end)

		it("gives a click no gap of its own either: the automatic ones wait for the last of their own", function()
			local r = new_rig({})
			r.l:start()
			assert.is_true(r.l:search("click"))
			assert.is_true(r.l:search("address"), "a click is not a non-click search: it opened no gap")
			assert.same({ false, "gap" }, ask(r, "address"))
		end)

		it("refuses the search after SEARCHES_PER_HOUR in an hour, the clicks counting toward it", function()
			local r = new_rig({})
			r.l:start()
			local t0 = r.clock.ms
			for _ = 1, CAP - 2 do
				assert.is_true(r.l:search("finder"))
				r.clock.advance(GAP)
			end
			r.clock.advance(-GAP)                     -- the last gap is the one the clicks do not need
			assert.is_true(r.l:search("click"))
			assert.is_true(r.l:search("click"))
			r.clock.advance(GAP)
			assert.equal(CAP, r.l:status().searches)
			assert.same({ false, "hour", t0 + HOUR }, { r.l:search("address") })
			assert.same({ false, "hour" }, ask(r, "identity"))
			assert.is_true(r.l:search("click"), "a click is never refused: the dealer is looking")
			local free = r.l:status().search_next
			assert.equal(t0 + GAP + HOUR, free, "the second search is the one that leaves the hour next")
			r.clock.advance(free - r.clock.ms - 1)
			assert.same({ false, "hour" }, ask(r, "address"))
			r.clock.advance(1)
			assert.is_true(r.l:search("address"), "the hour slides")
		end)

		it("names the limit whose end it reports when both hold: the later of the two", function()
			local r = new_rig({})
			r.l:start()
			local t0 = r.clock.ms
			for _ = 1, CAP do
				assert.is_true(r.l:search("finder"))
				r.clock.advance(GAP)
			end
			-- one second before the last search's gap ends: the gap is nearly over, the hour ends in about 48 minutes
			r.clock.advance(-GAP)
			local last = r.clock.ms
			r.clock.advance(GAP - 1000)
			assert.same({ false, "hour", t0 + HOUR }, { r.l:search("address") }, "not 'gap': a caller would say a minute")
			assert.is_true(t0 + HOUR > last + GAP + 40 * 60000)
			-- and the other way round: the hour is full of clicks that leave it first, the last automatic one is recent
			local q = new_rig({})
			q.l:start()
			local u0 = q.clock.ms
			for _ = 1, CAP - 1 do assert.is_true(q.l:search("click")) end
			q.clock.advance(HOUR - 30000)
			assert.is_true(q.l:search("address"))
			local gap_ends = q.clock.ms + GAP
			q.clock.advance(20000)
			assert.same({ false, "gap", gap_ends }, { q.l:search("address") })
			assert.is_true(u0 + HOUR < gap_ends, "the hour frees first: the gap is the later limit")
		end)

		it("does not count a search that was not sent, and sends nothing while it cannot hear", function()
			local r = new_rig({})
			r.l:start()
			r.broadcast_ok = false
			assert.same({ false, "the broadcast failed" }, ask(r, "finder"))
			r.broadcast_ok = true
			assert.is_true(r.l:search("finder"), "a failed broadcast opened no gap")
			assert.equal(1, r.l:status().searches)
			local deaf = new_rig({ bind = function() return false, "in use" end })
			deaf.l:start()
			assert.same({ false, "not listening" }, ask(deaf, "click"))
			assert.same({ false, "not listening" }, ask(deaf, "finder"))
			assert.equal(0, deaf.l:status().searches)
			assert.equal(0, deaf.l:status().refused, "not listening is not a refusal of the cap")
		end)

		it("reports its counters and the next time a non-click search may go", function()
			local r = new_rig({})
			r.l:start()
			assert.is_nil(r.l:status().search_next)
			assert.is_true(r.l:search("identity"))
			local s = r.l:status()
			assert.same({ r.clock.ms, 1, r.clock.ms + GAP, 0 }, { s.searched, s.searches, s.search_next, s.refused })
			r.l:search("finder")
			r.l:search("finder")
			assert.equal(2, r.l:status().refused)
			r.clock.advance(HOUR + 1)
			s = r.l:status()
			assert.same({ 0, nil }, { s.searches, s.search_next })
		end)
	end)

	describe("through the fake runtime and the fake projector", function()
		local c4, env, pj, l, hints, ackns

		local function attach(pj_opts, ctx_extra)
			c4, env = fake.install_c4()
			pj = fake_projector.new(pj_opts or {})
			pj:attach(fake)
			hints, ackns = {}, {}
			local ctx = {
				log = new_log(), config = config,
				timer = function(ms, fn)
					local t = C4:SetTimer(ms, function() fn() end)
					return { cancel = function() t:Cancel() end }
				end,
				now = function() return C4:GetTime() end,
				-- API 33_server_sockets/_2-CreateServer.md, _3-DestroyServer.md
				create = function(port, delim, udp) return C4:CreateServer(port, delim, udp) end,
				destroy = function(port) C4:DestroyServer(port) end,
				-- API 32_serial_network_device/_18-SendBroadcast.md
				broadcast = function(payload, port) C4:SendBroadcast(payload, port) end,
				address = function() return HOST end,
				mac = function() return MAC end,
				on_hint = function(dg) hints[#hints + 1] = dg end,
				on_ackn = function(ip, mac) ackns[#ackns + 1] = { ip, mac } end,
			}
			for k, v in pairs(ctx_extra or {}) do ctx[k] = v end
			l = listener.new(ctx)
			-- API 33_server_sockets/_5-OnServerDataIn.md
			env.OnServerDataIn = function(handle, data, ip, port) l:data_in(handle, data, ip, port) end
		end

		after_each(function()
			fake.set_net_transport(nil)
		end)

		it("binds through C4:CreateServer(4352, \"\", true)", function()
			attach()
			l:start()
			assert.same({ { 4352, "", true } }, c4.calls_to("CreateServer"))
			assert.is_true(l:status().bound)
			l:stop()
			assert.same({ { 4352 } }, c4.calls_to("DestroyServer"))
		end)

		it("gets the search reply on port 4352, unterminated, with an upper-case MAC (08 R2.4)", function()
			attach()
			l:start()
			c4.advance(0)
			assert.is_true(l:search())
			c4.advance(10)
			assert.same({ { "%2SRCH\r", 4352 } }, c4.calls_to("SendBroadcast"))
			assert.same({ { HOST, MAC } }, ackns)
			local out = pj:log({ server = "udp", kind = "datagram_out" })
			assert.equal(1, #out)
			assert.equal(CONTROLLER .. ":4352", out[1].peer, "to port 4352, not the search's source port")
			assert.equal("%2ACKN=" .. MAC_UPPER, out[1].bytes, "no terminator, upper case")
			assert.same({ "ACKN" }, cmds(hints), "from the bound address: a hint too")
		end)

		it("hears the projector's notifications: LKUP at a network-up, INPT at a source change", function()
			attach({ set = { ["settings.notify_ip"] = CONTROLLER } })
			l:start()
			c4.advance(0)
			pj:event("connectivity_change", { down_s = 2 })
			c4.advance(3000)
			pj:key("pick_hdmi2")
			c4.advance(1000)
			local got = cmds(hints)
			assert.equal("LKUP", got[1])
			assert.equal("INPT", got[#got])
			assert.equal("32", hints[#hints].value)
			assert.equal(MAC, hints[1].mac)
			for _, h in ipairs(hints) do
				assert.equal(HOST, h.ip)
				assert.not_equal(4352, h.port, "notifications come from an ephemeral port")
			end
		end)

		it("leaves the port to the device that holds it: a second device finds it taken and polls (X4)", function()
			attach()
			l:start()
			local first = l
			local _, env2 = fake.install_c4()
			local creates = 0
			local second = listener.new({
				log = new_log(), config = config, now = function() return 0 end,
				timer = function() return { cancel = function() end } end,
				create = function(port, delim, udp)
					creates = creates + 1
					return fake.as(env2, function() return C4:CreateServer(port, delim, udp) end)
				end,
				destroy = function() error("never called") end,
				broadcast = function() end,
			})
			second:start()
			assert.equal(1, creates)
			assert.is_false(second:status().bound)
			assert.matches("in use", second:status().err)
			second:stop()
			assert.is_true(first:status().bound)
		end)
	end)
end)
