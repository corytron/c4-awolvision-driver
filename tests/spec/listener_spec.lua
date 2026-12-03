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

-- The listener over spec doubles of §4.14's ctx.
local function new_rig(opts)
	opts = opts or {}
	local r = {
		clock = new_clock(), log = new_log(), creates = {}, destroys = {}, broadcasts = {},
		hints = {}, ackns = {}, statuses = {}, address = opts.address or HOST, mac = opts.mac,
		bind = opts.bind or function() return true end,
	}
	r.l = listener.new({
		log = r.log, timer = r.clock.timer, now = r.clock.now, config = opts.config or config,
		create = function(port, delim, udp)
			r.creates[#r.creates + 1] = { port, delim, udp }
			return r.bind(#r.creates)
		end,
		destroy = function(port) r.destroys[#r.destroys + 1] = port end,
		broadcast = function(payload, port) r.broadcasts[#r.broadcasts + 1] = { payload, port } end,
		address = function() return r.address end,
		mac = function() return r.mac end,
		on_hint = function(dg) r.hints[#r.hints + 1] = dg end,
		on_ackn = function(ip, mac) r.ackns[#r.ackns + 1] = { ip, mac } end,
		on_status = function(s) r.statuses[#r.statuses + 1] = s end,
	})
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
