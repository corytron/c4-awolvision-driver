-- #55 Monte Carlo on the whole driver (driver.lua and every module, in the fake runtime) against the Lua fake
-- projector: a fast off and on, then PJLink stalls (accepts, greets no one: the fake's `hung` on PJLink) for D, while
-- 4660 opens k01_after_s after PJLink in the boot, and a Control4 Off comes at a random time; sometimes a Control4 On
-- follows during the stall. Not part of `busted tests` (no _spec suffix); run it as
--   MC_SEED=1 MC_N=200 busted --pattern=_mc tests/mc
-- or across cores with tools/mc_off55.sh. Each trial prints one line: ok or FAIL with its parameters, so a failure
-- replays alone with MC_ONLY=<seed>:<trial>; MC_TRACE=1 prints the driver's log at debug level.
-- Pinned regressions (each failed before its fix): MC_ONLY=1:1 (an Off waiting for 4660 when PJLink stalls) and
-- MC_ONLY=307:138 (an Off exactly FRESH_READ_MS after the last answer: its standby expired unsent: fresh()).
local fake = require("helpers.fake_c4")
local fake_projector = require("helpers.fake_projector")
local log = require("common.log")
local config = require("projector.config")

local DRIVER = "awol_ltv3500"
local HOST, CONTROLLER, MAC = "10.0.2.160", "10.0.2.10", "00:00:5e:00:53:01"
local PROXY, NET = 5001, 6001
local HDMI2 = 1001
local EXCHANGE_MS = config.CONNECT_MS + config.GREETING_MS + config.REPLY_MS

local seed = tonumber(os.getenv("MC_SEED") or "1")
local N = tonumber(os.getenv("MC_N") or "20")
local only = os.getenv("MC_ONLY")

local function rng(s)   -- a small LCG: the trial's own stream, independent of math.random
	local x = s % 2147483647
	if x <= 0 then x = x + 2147483646 end
	return function(lo, hi)
		x = (x * 48271) % 2147483647
		return lo + (hi - lo) * (x / 2147483647)
	end
end

local World = {}
World.__index = World

local function world(set)
	local w = setmetatable({ held_ms = 0 }, World)
	log.sink = function(...)
		if os.getenv("MC_TRACE") and w.c4 then
			local parts = {}
			for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
			io.stdout:write(string.format("%9.1f ", w.c4.now_ms / 1000), table.concat(parts, " "), "\n")
		end
	end
	local s = { ["settings.notify_ip"] = CONTROLLER }
	for k, v in pairs(set or {}) do s[k] = v end
	w.pj = fake_projector.new({ set = s, start = "on", host = HOST, controller = CONTROLLER })
	w.env, w.c4 = fake.load_driver(DRIVER, {})
	w.c4.network[NET] = { address = HOST, ports = {} }
	w.c4.device_macs[NET] = MAC
	w.pj:attach(fake, w.c4)
	fake.as(w.env, w.env.OnDriverInit, "DIT_ADDING")
	fake.as(w.env, w.env.OnDriverLateInit, "DIT_ADDING")
	if os.getenv("MC_TRACE") then log.set_debug(true) end
	w.c4.advance(0)
	return w
end

function World:power() return self.pj:state().power end

function World:run(ms, each)
	local left = ms
	while left > 0 do
		local step = math.min(250, left)
		self.c4.advance(step)
		left = left - step
		local th = self.pj:pjlink_thread()
		if th and th.id and th.since then self.held_ms = math.max(self.held_ms, self.c4.now_ms - th.since) end
		if each then each(self) end
	end
end

function World:proxy(cmd, params) return fake.as(self.env, self.env.ReceivedFromProxy, PROXY, cmd, params or {}) end
function World:row(name) return tostring(self.env.Properties[name]) end

-- run until cond() or ms, in 250 ms steps; returns the time it took or nil
function World:until_(cond, ms, each)
	local t0 = self.c4.now_ms
	while self.c4.now_ms - t0 < ms do
		self:run(250, each)
		if cond(self) then return self.c4.now_ms - t0 end
	end
	return nil
end

local function trial(s, i)
	local r = rng(s * 1000003 + i * 7919 + 17)
	local p = {
		gap = math.floor(r(5000, 60000)),          -- the On this long after the Off landed (a fast off and on)
		k01 = math.floor(r(15, 300)),              -- 4660 opens this many s after PJLink in the boot [assumed]
		stall_at = math.floor(r(0, 60000)),        -- the stall begins this long after the On landed
		stall = math.floor(r(30000, 420000)),      -- and lasts
		off_at = 0,                                -- the Control4 Off: set below, mostly inside the stall
		on_again = r(0, 1) < 0.2,                  -- a Control4 On during the stall, after the Off
		on_after = math.floor(r(5000, 120000)),
		-- what stalls PJLink: the projector itself (accepts, greets no one) or a real other client holding it
		kind = r(0, 1) < 0.75 and "hung" or "holder",
	}
	-- 80 % inside the stall (from 10 s before it to its end), 20 % anywhere in the first 2 min
	if r(0, 1) < 0.8 then p.off_at = math.max(0, math.floor(p.stall_at - 10000 + r(0, p.stall + 10000)))
	else p.off_at = math.floor(r(0, 120000)) end
	local w = world({ ["timing.resume.k01_after_s"] = p.k01, ["timing.cold.k01_after_s"] = p.k01 })
	local problems = {}
	local function bad(fmt, ...) problems[#problems + 1] = string.format(fmt, ...) end
	-- the toggle: the projector must never come back on by itself after it went to standby, unless an On was asked
	local asked_on, went_off_at, back_on = false, nil, false
	local standby_at_on
	local function standbys() return w.pj:count({ kind = "rx", server = "k01", cmd = "power_off" }) end
	local function watch(x)
		local pw = x:power()
		if pw == "standby" or pw == "off" or pw == "shutting_down" then went_off_at = went_off_at or x.c4.now_ms
		elseif went_off_at and not asked_on and (pw == "booting" or pw == "on") then back_on = true end
	end
	w:run(60000)
	w:proxy("OFF")
	if not w:until_(function(x) return x:row("Power State") == "Off" end, 120000) then
		bad("the first Off never landed")
	end
	w:run(p.gap)
	w:proxy("ON")
	w:proxy("SET_INPUT", { INPUT = HDMI2 })
	if not w:until_(function(x) return x:row("Power State") == "On" end, 180000) then
		bad("the On never landed")
		return p, problems
	end
	-- from here, times are from the On's landing
	local t_on = w.c4.now_ms
	local events = {
		{ t = p.stall_at, f = function()
			if p.kind == "hung" then w.pj:fault("hung", { server = "pjlink" })
			else w.pj:fault("holder", { hold_s = 30, gap_s = 0.1 }) end
		end },
		{ t = p.stall_at + p.stall, f = function() w.pj:clear(p.kind) end },
		{ t = p.off_at, f = function()
			went_off_at = nil
			back_on = false
			w:proxy("OFF")
		end },
	}
	if p.on_again then
		events[#events + 1] = { t = p.off_at + p.on_after, f = function()
			asked_on = true
			standby_at_on = standbys()
			w:proxy("ON")
		end }
	end
	table.sort(events, function(a, b) return a.t < b.t end)
	for _, e in ipairs(events) do
		local dt = t_on + e.t - w.c4.now_ms
		if dt > 0 then w:run(dt, watch) end
		e.f()
	end
	w:run(15 * 60000, watch)
	w.pj:clear()
	w:run(60000, watch)
	local la = w:row("Last Action")
	local power, state = w:power(), w:row("Power State")
	if p.on_again then
		-- the newest command wins: on, and no standby after the On
		if power ~= "on" then bad("an On came last, the projector is %s (Power State %s, %s)", power, state, la) end
		if state ~= "On" then bad("an On came last, Power State %s", state) end
		if standbys() ~= standby_at_on then bad("a standby went after the On (%d -> %d)", standby_at_on, standbys()) end
	else
		if power ~= "standby" and power ~= "off" then
			bad("the Off did not land: projector %s, Power State %s, Last Action %s", power, state, la)
		end
		if state ~= "Off" then bad("Power State %s with the projector %s", state, power) end
		if back_on then bad("the projector came back on after the Off (a second toggle?)") end
		if not la:find("Off") or la:find("not sent") or la:find("failed") then bad("Last Action %s", la) end
	end
	if w.held_ms > EXCHANGE_MS + 1000 then bad("the PJLink thread served one connection %d ms", w.held_ms) end
	return p, problems
end

describe("#55 Monte Carlo (seed " .. seed .. ", " .. N .. " trials)", function()
	it("every Off lands, or the newest On wins; no second toggle; no PJLink connection held", function()
		local fails = {}
		local lo, hi = 1, N
		if only then
			local s2, i2 = only:match("(%d+):(%d+)")
			seed, lo, hi = tonumber(s2), tonumber(i2), tonumber(i2)
		end
		for i = lo, hi do
			local ok, p, problems = pcall(trial, seed, i)
			if not ok then problems, p = { "error: " .. tostring(p) }, {} end
			local desc = string.format("kind=%s gap=%s k01=%s stall_at=%s stall=%s off_at=%s on_again=%s on_after=%s",
				tostring(p.kind), tostring(p.gap), tostring(p.k01), tostring(p.stall_at), tostring(p.stall), tostring(p.off_at),
				tostring(p.on_again), tostring(p.on_after))
			if #problems > 0 then
				fails[#fails + 1] = seed .. ":" .. i
				io.stdout:write(string.format("MC FAIL %d:%d %s :: %s\n", seed, i, desc, table.concat(problems, " | ")))
			else
				io.stdout:write(string.format("MC ok %d:%d %s\n", seed, i, desc))
			end
			io.stdout:flush()
		end
		assert.same({}, fails)
	end)
end)
