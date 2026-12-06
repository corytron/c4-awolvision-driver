-- projector/queue_route.lua: which entry starts next (and which waits, parked, while an address is
-- confirmed), which server it goes to, the fallback that only an unwritten attempt may take, the one
-- retry of a query, and AC3's exception (docs/v1-design.md §4.7, §5.7, AC3, address-follow AF26).
-- Cut out of projector/queue.lua (the seam of V61): queue.lua's header holds the contract and the
-- interface, and install(Q, env) adds these methods to the queue's object. Nothing here is called from
-- outside projector/queue.lua.

local health = require("projector.health")

local M = {}

local env = {}

local function servers_of(e)
	local route, name = e.route, e.job.name
	if type(route.except) == "table" and name ~= nil and type(route.except[name]) == "table" then
		return route.except[name]
	end
	return type(route.servers) == "table" and route.servers or {}
end

local function has(e, server)
	if e.kind == "probe" then return server == "k01" end
	if server == "pjlink" then return e.job.pjlink ~= nil end
	if server == "k01" then return e.job.k01 ~= nil end
	return false
end

local R = {}

-- Parking (AF26) -----------------------------------------------------------------------
--
-- The clock is per window. A window is a stretch in which ctx.settling() says true; an entry that waits in
-- it is parked and gets SETTLE_MAX_MS from the moment it was first parked in that window (park_until), and
-- not more, so a window that never closes cannot wedge a command. The queue looks at settling once at the
-- top of every pump pass (self.settle_now, which _eligible reads, so one pass sees one answer); a pass that
-- finds it false ends the window for every entry that holds a clock, so a later window (a second follow)
-- parks the entry again for its own SETTLE_MAX_MS, whether or not the entry was examined in between. A
-- flap shorter than the pump's looks (SETTLE_POLL_MS while something is parked) is one window.

function R:_park(e, now)
	e.park_until = now + (self.cfg.SETTLE_MAX_MS or 30000)
	self.log.debug("queue: %s parked while an address is confirmed", e.op)
end

-- The top of a pump pass: one look at settling; false closes the window, and every clock is forgotten.
function R:_look()
	local settling = self:_settling()
	self.settle_now = settling
	if settling then return end
	for _, name in ipairs(env.LANES) do
		for _, e in ipairs(self.lanes[name]) do e.park_until = nil end
	end
end

-- May this entry start now? A state-changing one waits (parked) while settling is true: it keeps its place
-- in its lane and goes when the window closes, or when its clock (SETTLE_MAX_MS from its first parking in
-- this window) has run out, whichever comes first.
function R:_eligible(e)
	if not e.job.changes_state or not self.settle_now then return true end
	local now = self:_now()
	if not e.park_until then
		self:_park(e, now)
		return false
	end
	return now >= e.park_until
end

-- The next entry to start: user, then seq, then poll, first in first out, parked ones passed over.
function R:_pop()
	for _, name in ipairs(env.LANES) do
		local list = self.lanes[name]
		for i, e in ipairs(list) do
			if self:_eligible(e) then return table.remove(list, i) end
		end
	end
	return nil
end

-- Nothing announces that settling turned false, so while an entry waits on a clock that has not run out (and
-- only then) the pump looks again: in SETTLE_POLL_MS, or when the soonest clock ends if that comes first, so
-- a release lands at SETTLE_MAX_MS and not up to a poll after it. One one-shot timer at a time, never a fast
-- repeating one (AV A69).
function R:_park_watch()
	if self.park_timer or self.stopped then return end
	local now, soonest = self:_now(), nil
	for _, name in ipairs(env.LANES) do
		for _, e in ipairs(self.lanes[name]) do
			if e.park_until and now < e.park_until then
				soonest = math.min(soonest or math.huge, e.park_until - now)
			end
		end
	end
	if not soonest then return end
	self.park_timer = self:_after(math.min(self.cfg.SETTLE_POLL_MS or 250, soonest), function()
		self.park_timer = nil
		self:_kick()
	end)
end

-- ctx.proven(job, result): a state-changing exchange was written (AF4). Not for a result the queue made from a
-- guess (assumed = true: its own watchdog, or a transport call that raised, where bytes may or may not have
-- gone); the transport's own watchdog result says exactly what it handed to tcp_tx, and counts.
function R:_proven(e, r)
	local fn = self.ctx.proven
	if type(fn) ~= "function" or r.assumed then return end
	local ok, err = pcall(fn, e.job, r)
	if not ok then self.log.error("queue: proven failed: %s", tostring(err)) end
end

-- AC3: the flight is our PJLink exchange stuck before its greeting; the first
-- queued user job that can go to 4660 goes there now. Its routing skips
-- PJLink by itself (usable says "pjlink_slow"), so it never touches the held
-- thread; nothing else starts beside it.
function R:_beside()
	local f = self.flight
	if f.server ~= "pjlink" or not f.token then return end
	local ok, _, reason = self.tr:usable("pjlink", f.op)
	if ok or reason ~= "pjlink_slow" then return end
	local now = self:_now()
	for i, e in ipairs(self.lanes.user) do
		local route_k01 = false
		for _, s in ipairs(servers_of(e)) do
			if s == "k01" then route_k01 = true end
		end
		local live = false
		for _, req in ipairs(e.reqs) do
			if not (req.job.deadline and now >= req.job.deadline) then live = true end
		end
		if route_k01 and live and e.kind ~= "probe" and has(e, "k01") and not self.unsup[e.op .. ":k01"]
			and not (e.job.changes_state and self:_held()) and self:_eligible(e) and self.tr:usable("k01", e.op) then
			table.remove(self.lanes.user, i)
			-- H1 A4 (#55, §12): a connect still pending, or a greeting not yet due, blames nobody
			local wait = type(self.tr.pjlink_wait) == "function" and self.tr:pjlink_wait() or nil
			if wait == "connecting" then
				self.log.info("queue: PJLink not connected yet; 4660 used meanwhile (%s)", e.op)
			elseif wait == "greeting" then
				self.log.info("queue: PJLink not greeted yet; 4660 used meanwhile (%s)", e.op)
			else
				self.log.info("queue: PJLink is held by another client; %s goes to 4660 beside it", e.op)
			end
			return self:_start(e, "side")
		end
	end
end

function R:_start(e, slot)
	if e.park_until and self:_now() >= e.park_until then
		self.log.info("queue: %s waited %d s for the address: released", e.op,
			math.floor((self.cfg.SETTLE_MAX_MS or 30000) / 1000))
	end
	e.state, e.servers, e.index, e.slot = "flight", servers_of(e), 0, slot
	self[slot] = e
	for _, req in ipairs(e.reqs) do
		self:_cancel(req.dl)
		req.dl = nil
	end
	self:_attempt(e)
end

-- The next server of the route that has something to send and is usable.
function R:_attempt(e)
	local why, reason
	while not e.cancelled do
		e.index = e.index + 1
		local s = e.servers[e.index]
		if not s then break end
		if has(e, s) then
			if self.unsup[e.op .. ":" .. s] then
				if not why then why, reason = s .. " does not support " .. e.op, "unsupported" end
			else
				local ok, uwhy, ureason = self.tr:usable(s, e.op)
				if ok then return self:_send(e, s) end
				if not why then why, reason = uwhy or (s .. " is not usable"), env.REASONS[ureason] and ureason or "error" end
			end
		end
	end
	if e.last then return self:_final(e, e.last, why, reason) end
	local outcome = e.cancelled and "cancelled" or "unusable"
	if e.cancelled then
		why, reason = e.cancelled, "cancelled"
	elseif not why then
		why, reason = "nothing to send on this route", "no_route"
	end
	local r = { server = nil, op = e.op, outcome = outcome, written = false, at = self:_now(), t = {}, msg = why,
		reason = reason }
	self:_report(e, r)
	self:_final(e, r, why, reason)
end

function R:_send(e, s)
	e.attempts = e.attempts + 1
	e.server = s
	local token = {}
	e.token = token
	local cfg, job = self.cfg, e.job
	local reply = math.max(cfg.REPLY_MS or 0, cfg.KEY_REPLY_MS or 0, tonumber(job.reply_ms) or 0)
	e.watch = self:_after((cfg.CONNECT_MS or 0) + (cfg.GREETING_MS or 0) + reply + env.WATCH_MARGIN_MS, function()
		e.watch = nil
		self.log.warn("queue: no result from the transport for %s on %s", e.op, s)
		self:_back(e, token, s, { outcome = "error", written = true, assumed = true,
			msg = "no result from the transport", reason = "no_result" })
	end)
	local function cb(r) self:_back(e, token, s, r) end
	local opts = { op = e.op, reply_ms = job.reply_ms }
	self.log.debug("queue: %s #%d on %s, attempt %d", e.op, e.reqs[1] and e.reqs[1].id or 0, s, e.attempts)
	local ok, err
	if e.kind == "probe" then
		ok, err = pcall(self.tr.probe, self.tr, cb)
	elseif s == "pjlink" then
		ok, err = pcall(self.tr.pjlink, self.tr, job.pjlink, opts, cb)
		-- past GREETING_SLOW_MS a user job may go to 4660 beside it (AC3)
		e.slow = self:_after((cfg.GREETING_SLOW_MS or 500) + 1, function()
			e.slow = nil
			self:_kick()
		end)
	else
		ok, err = pcall(self.tr.k01, self.tr, job.k01, opts, cb)
	end
	if not ok then
		self.log.error("queue: the transport failed: %s", tostring(err))
		-- bytes may have gone: treated as written, so nothing is sent again
		self:_after(1, function()
			self:_back(e, token, s, { outcome = "error", written = true, assumed = true,
				msg = "transport: " .. tostring(err), reason = "error" })
		end)
	end
end

function R:_back(e, token, s, r)
	if self.stopped or e.token ~= token then return end
	e.token = nil
	self:_cancel(e.watch)
	self:_cancel(e.slow)
	e.watch, e.slow = nil, nil
	r = type(r) == "table" and r or { outcome = "error", written = false, msg = "no result" }
	if r.server == nil then r.server = s end
	if r.op == nil then r.op = e.op end
	if r.written then
		e.written = true
		if e.job.changes_state then self:_proven(e, r) end
	end
	-- ARA4: the acknowledgement of a volume step or the mute key is FW-only until H30 and H31 have recorded it,
	-- so its loss is no evidence that the op is unsupported (the marking would stay until the firmware changes,
	-- and vol_step has no other route); unless the switch says the audio frames count (health.lua)
	self:_learn(e.op, s, r, s == "k01" and health.is_audio(e.job.k01) and not self.cfg.K01_AUDIO_COUNTS_TOWARD_MUTE)
	self:_report(e, r)
	if self.stopped then return end
	local ok = r.outcome == "replied" or (e.kind == "probe" and r.outcome == "connected")
	if ok or e.cancelled then return self:_final(e, r) end
	-- the bound address is not confirmed (the transport answered no digest): not a failure of this server to
	-- fall back from; no frame goes to the other port of an address nobody has vouched for (AF21)
	if r.outcome == "unverified" then return self:_final(e, r) end
	if not r.written and not e.written then
		e.last = r
		self.log.debug("queue: %s on %s: %s, nothing written; next server", e.op, s, tostring(r.outcome))
		return self:_attempt(e)
	end
	if e.kind == "query" and not e.retried then
		e.retried, e.last, e.index = true, r, 0
		self.log.debug("queue: %s on %s: %s after the write; one retry", e.op, s, tostring(r.outcome))
		return self:_attempt(e)
	end
	self:_final(e, r)
end

-- env = { REASONS = the queue's closed list, WATCH_MARGIN_MS = the watchdog's margin, LANES = the lane names }
function M.install(Q, shared)
	env = shared
	for name, fn in pairs(R) do Q[name] = fn end
end

return M
