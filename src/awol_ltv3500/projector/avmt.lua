-- The AVMT lane: one set-then-read sequence at a time (docs/v1-design.md
-- §4.25, §1.3 ARA3, decision V52; docs/av-compliance-review.md section 5.5).
--
-- The laser blank (AVMT 11 and 10) and the audio mute (AVMT 21 and 20) share
-- the projector's one stored value, and each confirms itself by reading that
-- value back with `AVMT ?` (08 R2.2, R2.3). If a mute's set landed between a
-- blank's set and its read-back, the blank would read the mute's code and fail
-- (or the reverse), and both records would be wrong. So a sequence takes the
-- lane before its first AVMT exchange and gives it back when its read-back
-- ends; the next one starts then, in arrival order. They are not coalesced by
-- queue key: a mute never supersedes a queued blank, nor the reverse (the
-- queue's own `key` replacement happens only between jobs of one key, and a
-- sequence of one name waits here, not in the queue, until the lane is its).
--
-- The lane knows nothing of PJLink, of the queue or of what a sequence does
-- with its turn; picture.lua and volume.lua call it, and driver.lua hands both
-- the same object. It starts a caller synchronously when the lane is free, so
-- a sequence that finds the lane free behaves exactly as if there were none.
--
--   local av = avmt.new(ctx)       -- ctx: now, timer, log, config; [lease_ms]
--   local h, why = av:acquire(name, start)
--                                  -- name "blank" | "mute"; start(release) runs when the lane is the
--                                  --   caller's; release() gives it back (once; a second call is
--                                  --   ignored); nil, why when stopped or the arguments are wrong
--   h:cancel() -> bool             -- the caller still waited: it is dropped and its start never runs
--                                  --   (true); false once it started or ended (release is its way out)
--   h:release() -> bool            -- the same as the release start was given
--   h:state() -> "waiting" | "running" | "done" | "cancelled"
--   av:busy() -> bool              -- a sequence holds the lane
--   av:holder() -> name | nil      -- whose turn it is
--   av:queued() -> n               -- callers waiting
--   av:stop()                      -- waiting callers are dropped silently (their start never runs);
--                                  --   a late release of the holder is ignored
--   avmt.lease_ms(config) -> ms    -- the lease: twice the worst sequence, from the config's CONNECT_MS,
--                                  --   GREETING_MS, REPLY_MS and SETTLE_MAX_MS (avmt.LEASE_MS without them)
--
-- A lane that is never given back would stop every blank and mute until the
-- Director restarts, so a holder that has not released within its lease (a
-- sequence is a handful of exchanges, each ended by the queue's own deadline
-- or watchdog, so this is a margin over the worst case, never a timing the
-- driver relies on; avmt.lease_ms(config) says how it is worked out) loses it
-- with a warning in the log, and a start that raises loses it at once.
-- Whatever the old holder does afterwards is ignored.

local M = {}

-- The worst sequence is a blank's Toggle: its read, a set and its read-back, and
-- the one re-send with its read-back again, five exchanges (a mute is four). Each
-- is bounded by CONNECT_MS + GREETING_MS + REPLY_MS (11 s with the defaults), and
-- each of the two sets may also be parked by the queue while an address is being
-- confirmed, up to SETTLE_MAX_MS (v1 §4.7, amended: a state-changing job is parked,
-- never refused), 30 s by default: 2 * 30 + 5 * 11 = 115 s, before the queue's own
-- watchdog margin. The lease is twice that, so a holder that is only slow keeps the
-- lane; lease_ms(config) works it out from the config's own rows, and LEASE_MS is
-- what the lane uses when it was given no config (the same sum at the defaults).
M.LEASE_MS = 230000

function M.lease_ms(config)
	local c = type(config) == "table" and config or {}
	local connect, greeting, reply, settle =
		tonumber(c.CONNECT_MS), tonumber(c.GREETING_MS), tonumber(c.REPLY_MS), tonumber(c.SETTLE_MAX_MS)
	if not (connect and greeting and reply and settle) then return M.LEASE_MS end
	return 2 * (2 * settle + 5 * (connect + greeting + reply))
end

local NAMES = { blank = true, mute = true }

local Avmt = {}
Avmt.__index = Avmt

local Handle = {}
Handle.__index = Handle

function M.new(ctx)
	ctx = type(ctx) == "table" and ctx or {}
	return setmetatable({
		ctx = ctx, holder_w = nil, waiting = {}, stopped = false, pumping = false,
		lease_ms = tonumber(ctx.lease_ms) or M.lease_ms(ctx.config),
	}, Avmt)
end

local function log(self, level, fmt, ...)
	local l = self.ctx.log
	if l and l[level] then l[level]("avmt: " .. fmt, ...) end
end

local function cancel_lease(w)
	local t = w.lease
	w.lease = nil
	if t then pcall(function() t:cancel() end) end
end

local function remove_waiting(self, w)
	for i, x in ipairs(self.waiting) do
		if x == w then
			table.remove(self.waiting, i)
			return true
		end
	end
	return false
end

local pump

-- The holder gives the lane back: the next waiting caller starts at once.
local function release(self, w)
	if self.holder_w ~= w then return false end
	self.holder_w = nil
	w.st = "done"
	cancel_lease(w)
	pump(self)
	return true
end

pump = function(self)
	-- a release inside a start (a sequence that ends at once) comes back here: the outer loop goes on
	if self.pumping then return end
	self.pumping = true
	while not self.stopped and self.holder_w == nil and self.waiting[1] do
		local w = table.remove(self.waiting, 1)
		self.holder_w = w
		w.st = "running"
		if type(self.ctx.timer) == "function" and self.lease_ms > 0 then
			local ok, t = pcall(self.ctx.timer, self.lease_ms, function()
				w.lease = nil
				if self.holder_w == w and not self.stopped then
					log(self, "warn", "%s held the lane for %d ms without giving it back; taken from it", w.name,
						self.lease_ms)
					release(self, w)
				end
			end)
			if ok then w.lease = t end
		end
		log(self, "debug", "%s has the lane", w.name)
		local ok, err = pcall(w.start, w.release)
		if not ok then
			log(self, "error", "%s failed on its first step: %s", w.name, tostring(err))
			release(self, w)
		end
	end
	self.pumping = false
end

function Avmt:acquire(name, start)
	if self.stopped then return nil, "stopped" end
	if type(name) ~= "string" or not NAMES[name] then return nil, "unknown name" end
	if type(start) ~= "function" then return nil, "start is not a function" end
	local w = setmetatable({ name = name, start = start, st = "waiting", avmt = self }, Handle)
	w.release = function() return release(self, w) end
	if self.holder_w or self.waiting[1] then
		log(self, "debug", "%s waits for the lane (%s has it, %d ahead)", name,
			self.holder_w and self.holder_w.name or "nobody", #self.waiting)
	end
	self.waiting[#self.waiting + 1] = w
	pump(self)
	return w
end

-- `h.release` is the function `start` is given: it takes no argument, so `h:release()` and
-- `release()` are the same call.
function Handle:cancel()
	if self.st ~= "waiting" then return false end
	self.st = "cancelled"
	return remove_waiting(self.avmt, self)
end

function Handle:state()
	return self.st
end

function Avmt:busy()
	return self.holder_w ~= nil
end

function Avmt:holder()
	return self.holder_w and self.holder_w.name or nil
end

function Avmt:queued()
	return #self.waiting
end

function Avmt:stop()
	self.stopped = true
	for _, w in ipairs(self.waiting) do w.st = "cancelled" end
	self.waiting = {}
	local w = self.holder_w
	self.holder_w = nil
	if w then
		cancel_lease(w)
		w.st = "done"
	end
end

return M
