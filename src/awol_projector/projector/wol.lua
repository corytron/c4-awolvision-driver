-- Wake-on-LAN bursts (docs/v1-design.md §4.9, §5.5).
--
--   local w = wol.new(ctx)    -- ctx: now, timer, log, config, send = fn(mac, port) (C4:SendWOL)
--   w:start(mac) -> true | nil, why
--   w:stop(why)               -- ends the burst; a timer of a stopped burst never sends
--   w:running() -> bool
--   w:count() -> packets sent by the current (or the last) burst
--
-- A round is one ctx.send(mac, port) for each port of config.WOL_PORTS. The
-- first round goes at once, then WOL_BURST rounds in all WOL_BURST_GAP_MS
-- apart, then one round every WOL_REPEAT_MS until stop() or, as a safety
-- cap, WAKE_WINDOW_MS after the start.
--
-- C4:SendWOL [API 32_serial_network_device/_22-SendWOL.md] takes the MAC
-- colon-separated or as twelve hex digits and an optional port (9 when left
-- out), returns nothing, and confirms nothing: the packet is a broadcast on
-- the local network only and does not cross Wi-Fi. So a burst proves
-- nothing; a server answering does, which is the power machine's business
-- (projector/power.lua).
--
-- Never: sends without a well-formed MAC; runs two bursts at once; sends from
-- a timer after stop().

local M = {}

local W = {}
W.__index = W

-- "00:00:5e:00:53:01", "00-00-5E-00-53-01" or "00005e005301" -> the lower-case
-- colon form; anything else (an all-zero MAC included) -> nil.
function M.mac(text)
	if type(text) ~= "string" then
		return nil
	end
	local hex = text:lower():gsub("^%s+", ""):gsub("%s+$", "")
	if hex:match("^%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x[:%-]%x%x$") then
		hex = hex:gsub("[:%-]", "")
	end
	if not hex:match("^" .. string.rep("%x", 12) .. "$") or hex == "000000000000" then
		return nil
	end
	return (hex:gsub("(%x%x)", "%1:"):sub(1, 17))
end

-- The last two octets, for the log (§4.1).
local function short(mac)
	return "…:" .. mac:sub(-5)
end

function M.new(ctx)
	local self = setmetatable({}, W)
	self.ctx = ctx
	self.cfg = ctx.config
	self.log = ctx.log
	self.burst = nil   -- { mac, started, rounds, gen }
	self.sent = 0
	self.gen = 0
	return self
end

local function positive(n, default)
	n = tonumber(n)
	if n == nil or n < 1 then
		return default
	end
	return math.floor(n)
end

function W:arm(ms, fn)
	local gen = self.gen
	local ok, handle = pcall(self.ctx.timer, math.max(1, math.floor(ms)), function()
		if self.gen ~= gen or not self.burst then
			return
		end
		fn(self)
	end)
	if not ok then
		self.log.error("wol: timer failed: %s", tostring(handle))
		return nil
	end
	return handle
end

function W:round()
	local b = self.burst
	b.rounds = b.rounds + 1
	for _, port in ipairs(self.cfg.WOL_PORTS or {}) do
		local ok, err = pcall(self.ctx.send, b.mac, port)
		if ok then
			self.sent = self.sent + 1
		else
			self.log.error("wol: SendWOL to port %s failed: %s", tostring(port), tostring(err))
		end
	end
	self.log.debug("wol: round %d to %s (%d packets so far)", b.rounds, short(b.mac), self.sent)
end

-- The delay before the round after `rounds` rounds were sent.
function W:gap(rounds)
	if rounds < positive(self.cfg.WOL_BURST, 1) then
		return positive(self.cfg.WOL_BURST_GAP_MS, 500)
	end
	return positive(self.cfg.WOL_REPEAT_MS, 2000)
end

function W:next_round()
	local b = self.burst
	local delay = self:gap(b.rounds)
	local window = positive(self.cfg.WAKE_WINDOW_MS, 180000)
	if self.ctx.now() + delay - b.started >= window then
		return   -- the cap timer ends the burst
	end
	b.timer = self:arm(delay, function()
		b.timer = nil
		self:round()
		self:next_round()
	end)
end

function W:start(mac)
	local norm = M.mac(mac)
	if not norm then
		self.log.warn("wol: no burst: no MAC known")
		return nil, "no MAC"
	end
	if self.burst then
		self.log.debug("wol: a burst is already running")
		return nil, "already running"
	end
	if #(self.cfg.WOL_PORTS or {}) == 0 then
		self.log.error("wol: no burst: WOL_PORTS is empty")
		return nil, "no port"
	end
	self.gen = self.gen + 1
	self.sent = 0
	self.burst = { mac = norm, started = self.ctx.now(), rounds = 0 }
	local b = self.burst
	self.log.info("wol: burst to %s on port(s) %s", short(norm), table.concat(self.cfg.WOL_PORTS, ", "))
	b.cap = self:arm(positive(self.cfg.WAKE_WINDOW_MS, 180000), function()
		self:stop("the wake window ended")
	end)
	self:round()
	self:next_round()
	return true
end

function W:stop(why)
	local b = self.burst
	if not b then
		return
	end
	self.burst = nil
	self.gen = self.gen + 1
	for _, h in ipairs({ b.timer, b.cap }) do
		if h and h.cancel then
			pcall(h.cancel, h)
		end
	end
	self.log.info("wol: burst stopped after %d packets (%s)", self.sent, tostring(why or "stopped"))
end

function W:running()
	return self.burst ~= nil
end

function W:count()
	return self.sent
end

return M
