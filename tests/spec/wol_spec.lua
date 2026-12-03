-- projector/wol.lua: Wake-on-LAN bursts (docs/v1-design.md §4.9, §5.5). Fake time only; the
-- packets go to a recording send() in place of C4:SendWOL. Placeholders only.

local wol = require("projector.wol")
local config = require("projector.config")

local MAC = "00:00:5e:00:53:01"

local function clock()
	local c = { t = 1000000, timers = {}, seq = 0 }
	function c.now() return c.t end
	function c.timer(ms, fn)
		assert(ms >= 1, "a timer of at least 1 ms")
		c.seq = c.seq + 1
		local h = { due = c.t + ms, fn = fn, seq = c.seq, live = true }
		function h.cancel(self) self.live = false end
		c.timers[#c.timers + 1] = h
		return h
	end
	function c.advance(ms)
		local target = c.t + ms
		for _ = 1, 100000 do
			local best
			for _, h in ipairs(c.timers) do
				if h.live and h.due <= target and (not best or h.due < best.due or (h.due == best.due and h.seq < best.seq)) then
					best = h
				end
			end
			if not best then break end
			best.live = false
			if best.due > c.t then c.t = best.due end
			best.fn()
		end
		c.t = target
	end
	function c.live()
		local n = 0
		for _, h in ipairs(c.timers) do if h.live then n = n + 1 end end
		return n
	end
	return c
end

local function quiet_log(errors)
	local function none() end
	return { debug = none, info = none, warn = none, always = none,
		error = function(fmt, ...) errors[#errors + 1] = string.format(fmt, ...) end }
end

local function new(cfg_over)
	local clk, sent, errors = clock(), {}, {}
	local cfg = setmetatable(cfg_over or {}, { __index = config })
	local w = wol.new({ now = clk.now, timer = clk.timer, log = quiet_log(errors), config = cfg,
		send = function(mac, port) sent[#sent + 1] = { mac = mac, port = port, at = clk.t - 1000000 } end })
	return w, clk, sent, errors
end

local function times(sent)
	local out, last = {}, nil
	for _, p in ipairs(sent) do
		if p.at ~= last then out[#out + 1] = p.at end
		last = p.at
	end
	return out
end

describe("projector.wol", function()
	it("sends the first round at once, WOL_BURST rounds WOL_BURST_GAP_MS apart, then one every WOL_REPEAT_MS", function()
		local w, clk, sent = new()
		assert.is_true(w:start(MAC))
		assert.is_true(w:running())
		assert.equal(2, #sent, "one packet per port of WOL_PORTS, at once")
		clk.advance(9000)
		assert.same({ 0, 500, 1000, 3000, 5000, 7000, 9000 }, times(sent))
	end)

	it("sends one packet per port of WOL_PORTS each round, to ports 9 and 7 by default, with the MAC", function()
		local w, clk, sent = new()
		w:start(MAC)
		clk.advance(500)
		assert.same({ 9, 7, 9, 7 }, { sent[1].port, sent[2].port, sent[3].port, sent[4].port })
		for _, p in ipairs(sent) do assert.equal(MAC, p.mac) end
		assert.equal(4, w:count())
	end)

	it("takes its ports from the config (a dev build's live fake port)", function()
		local w, _, sent = new({ WOL_PORTS = { 8096 } })
		w:start(MAC)
		assert.same({ { mac = MAC, port = 8096, at = 0 } }, sent)
	end)

	it("never sends without a well-formed MAC", function()
		local cases = { n = 7, nil, "", "00:00:5e:00:53", "zz:00:5e:00:53:01", "00:00:00:00:00:00", 42, {} }
		for i = 1, cases.n do
			local bad = cases[i]
			local w, clk, sent = new()
			local ok, why = w:start(bad)
			assert.is_nil(ok)
			assert.equal("no MAC", why)
			assert.is_false(w:running())
			clk.advance(10000)
			assert.same({}, sent)
		end
	end)

	it("accepts both forms of C4:SendWOL's MAC, and dashes, and sends the lower-case colon form", function()
		for _, form in ipairs({ "00:00:5E:00:53:01", "00005e005301", "00-00-5e-00-53-01" }) do
			local w, _, sent = new()
			assert.is_true(w:start(form))
			assert.equal(MAC, sent[1].mac)
		end
		assert.equal(MAC, wol.mac("00005E005301"))
		assert.is_nil(wol.mac("00:00:00:00:00:00"))
	end)

	it("never runs two bursts: a second start while one runs is refused and changes nothing", function()
		local w, clk, sent = new()
		w:start(MAC)
		clk.advance(1000)
		local before = #sent
		local ok, why = w:start(MAC)
		assert.is_nil(ok)
		assert.equal("already running", why)
		assert.equal(before, #sent)
		clk.advance(2000)
		assert.same({ 0, 500, 1000, 3000 }, times(sent), "the pacing of the first burst, unchanged")
	end)

	it("stops at once: no packet from a timer after stop, and a later start is a new burst", function()
		local w, clk, sent = new()
		w:start(MAC)
		clk.advance(600)
		w:stop("a server answered")
		assert.is_false(w:running())
		local n = #sent
		clk.advance(60000)
		assert.equal(n, #sent)
		assert.equal(0, clk.live(), "every timer of the burst is cancelled")
		assert.equal(4, w:count(), "count() still says what the last burst sent")
		w:start(MAC)
		assert.equal(2, w:count(), "count() is per burst")
		w:stop()
		w:stop("twice is harmless")
	end)

	it("stops itself at WAKE_WINDOW_MS, the safety cap, with no packet at or after it", function()
		local w, clk, sent = new()
		w:start(MAC)
		clk.advance(config.WAKE_WINDOW_MS + 60000)
		assert.is_false(w:running())
		local last = sent[#sent].at
		assert.is_true(last < config.WAKE_WINDOW_MS)
		assert.equal(config.WAKE_WINDOW_MS - 1000, last)
		-- 3 burst rounds, then one round every 2 s from 3 s to one second before the window ends
		local repeats = math.floor((config.WAKE_WINDOW_MS - 1000 - 3000) / config.WOL_REPEAT_MS) + 1
		assert.equal((3 + repeats) * 2, w:count())
	end)

	it("logs a failing send and carries on with the other ports and rounds", function()
		local clk, errors, sent = clock(), {}, {}
		local w = wol.new({ now = clk.now, timer = clk.timer, log = quiet_log(errors), config = config,
			send = function(mac, port)
				if port == 9 then error("boom") end
				sent[#sent + 1] = { mac = mac, port = port }
			end })
		w:start(MAC)
		clk.advance(500)
		assert.equal(2, #sent)
		assert.equal(2, #errors)
		assert.equal(2, w:count(), "only the packets handed over count")
	end)

	it("refuses to start with no port configured", function()
		local w, _, sent, errors = new({ WOL_PORTS = {} })
		local ok, why = w:start(MAC)
		assert.is_nil(ok)
		assert.equal("no port", why)
		assert.same({}, sent)
		assert.equal(1, #errors)
	end)

	it("sends nothing when created", function()
		local _, clk, sent = new()
		clk.advance(60000)
		assert.same({}, sent)
	end)
end)
