-- projector/queue.lua: one exchange in flight, priorities, coalescing,
-- routing by op, the fallback that only an unwritten attempt may take, and
-- the one retry of a query (docs/v1-design.md §4.7, §5.7, §6.3, AC3).
--
--   local q = queue.new(ctx)  -- ctx: now, timer, log, config, transport, identity,
--                             --      on_result = fn(job, result), on_unsupported = fn(op, server, map)
--   local id = q:submit(job)  -- nil, why, reason when refused at once (done is then never called)
--   job = { op, kind, prio = "user" | "seq" | "poll", key, pjlink = line, k01 = id, name,
--           changes_state, reply_ms, deadline = ms (ctx.now's clock), done = fn(result, info) }
--   q:cancel(key_or_id, why) -> n   q:clear(why)   q:idle() -> bool   q:stop()
--   q:unsupported() -> { ["op:server"] = true }   q:set_unsupported(map)   q:forget_unsupported(why)
--
-- What holds whatever the callers do:
--  * One exchange in flight per server, and normally one across both (EP
--    T12). Order: user, seq, poll; first in, first out within one. The one
--    exception is AC3's: while the driver's own PJLink exchange waits for a
--    greeting longer than GREETING_SLOW_MS (another client holds the thread,
--    usable() says "pjlink_slow"), the first queued user job that has a 4660
--    frame and a 4660 route (an input, a key but Home) starts on 4660 at once,
--    beside it; it never tries the occupied PJLink. Everything else waits.
--  * A job with a `key` replaces the queued, not yet started job of that key,
--    whose done gets "superseded"; a query whose key is queued joins it (one
--    exchange, each request gets its result) instead of being added again.
--  * A toggle, a key, an absolute setting or a one-way command is handed to
--    the transport again only after an attempt that wrote nothing, and only on
--    the next server of its route: never twice on one server, never after
--    written = true (§5.7, EP T8). Only a query is retried after its write,
--    once.
--  * Every accepted request ends in exactly one outcome through its done:
--    the exchange's result, or "superseded", "expired", "cancelled",
--    "refused" (identity held) or "unusable" (no route). A watchdog ends an
--    attempt the transport never answers, as written (the safe assumption).
--  * After stop() nothing is reported and nothing is sent.
--
-- Every exchange result goes to on_result(job, result) as it arrives (each
-- attempt's, the fallback's first included, for the evidence it carries),
-- then the final one to done(result, info), info = { attempts, server, why,
-- reason }. An ending without an exchange goes to both, from a 1 ms timer.
--
-- Reasons. Wherever a text says why (info.why, a result's msg, submit's
-- second value, usable's why, health.detail), a stable key from this closed
-- list goes beside it (info.reason, result.reason, submit's third value,
-- usable's third value, health.reason); M.REASONS is the list. The texts may
-- be reworded; the keys stay.
--   PJLink (4352)   pjlink_held (busy, or resting after busy: another client holds the thread),
--                   pjlink_slow (our own exchange waits for its greeting past GREETING_SLOW_MS;
--                   usable's reason only),
--                   pjlink_off (refuses while 4660 answers), pjlink_password_required,
--                   pjlink_password_rejected, not_pjlink (the greeting is not PJLink's)
--   4660            k01_mute (no reply to K01_MUTE_LIMIT frames over a minute)
--   the network     refused (connection refused), unreachable (connect timeout, no route),
--                   closed (closed before the greeting), no_reply (written, no answer: a
--                   deadline or a close), bad_reply (an overflow or a line no codec reads),
--                   error (any other socket error), no_result (the layer below never answered)
--   the driver      address_unset, in_flight (one of that server's is in flight),
--                   never_send (a line or frame the codecs do not build), cancelled, stopped
--   the queue       identity_held, unsupported (op marked unsupported on that server),
--                   superseded, expired, no_route (nothing to send on any usable server),
--                   bad_job (malformed at submit), key_in_flight
--   health only     not_contacted (unknown: start, address or password change), answered (ok)

local M = {}

local LANES = { "user", "seq", "poll" }
local RANK = { user = 1, seq = 2, poll = 3 }
local KINDS = { query = true, absolute = true, key = true, toggle = true, one_way = true, probe = true }
local WATCH_MARGIN_MS = 5000

M.REASONS = {}
for key in ([[pjlink_held pjlink_off pjlink_password_required pjlink_password_rejected not_pjlink k01_mute
	refused unreachable closed no_reply bad_reply error no_result address_unset in_flight never_send cancelled
	stopped identity_held unsupported superseded expired no_route bad_job key_in_flight not_contacted
	answered pjlink_slow]]):gmatch("%S+") do
	M.REASONS[key] = true
end

-- For a result that carries no reason of its own (the transport gives one).
local OUTCOME_REASON = {
	busy = "pjlink_held", resting = "pjlink_held", auth_required = "pjlink_password_required",
	auth_rejected = "pjlink_password_rejected", not_pjlink = "not_pjlink", refused = "refused",
	connect_timeout = "unreachable", unreachable = "unreachable", no_reply = "no_reply", reply_timeout = "no_reply",
	reply_closed = "no_reply", greeting_closed = "closed", overflow = "bad_reply", cancelled = "cancelled",
	superseded = "superseded", expired = "expired",
}

local Q = {}
Q.__index = Q

function M.new(ctx)
	assert(type(ctx) == "table" and type(ctx.now) == "function" and type(ctx.timer) == "function" and ctx.transport,
		"queue.new: ctx needs now, timer and transport")
	return setmetatable({
		ctx = ctx, cfg = ctx.config or require("projector.config"), log = ctx.log or require("common.log"),
		tr = ctx.transport, lanes = { user = {}, seq = {}, poll = {} }, byid = {}, nextid = 0,
		outbox = {}, timers = {}, unsup = {}, nr = {}, stopped = false,
	}, Q)
end

function Q:_now() return self.ctx.now() end

function Q:_after(ms, fn)
	local entry = {}
	self.timers[entry] = true
	entry.h = self.ctx.timer(math.max(1, math.floor(ms)), function()
		if self.stopped or not self.timers[entry] then return end
		self.timers[entry] = nil
		fn()
	end)
	return entry
end

function Q:_cancel(entry)
	if not entry then return end
	self.timers[entry] = nil
	if entry.h and entry.h.cancel then pcall(entry.h.cancel, entry.h) end
end

function Q:_held()
	local id = self.ctx.identity
	if not (id and id.held) then return false end
	local ok, held = pcall(id.held, id)
	return ok and held == true
end

local function lane_of(e) return e.prio end

-- Checks ---------------------------------------------------------------------

function Q:_check(job)
	if type(job) ~= "table" then return nil, "not a job" end
	local route = type(job.op) == "string" and type(self.cfg.ROUTES) == "table" and self.cfg.ROUTES[job.op] or nil
	if type(route) ~= "table" then return nil, "unknown op " .. tostring(job.op) end
	local kind = job.kind or route.kind
	if job.kind ~= nil and route.kind ~= nil and job.kind ~= route.kind then
		return nil, string.format("kind %s is not the route's %s", tostring(job.kind), tostring(route.kind))
	end
	if not KINDS[kind] then return nil, "unknown kind " .. tostring(kind) end
	if job.prio ~= nil and not RANK[job.prio] then return nil, "unknown priority " .. tostring(job.prio) end
	if job.pjlink ~= nil and type(job.pjlink) ~= "string" then return nil, "pjlink is not a line" end
	if job.k01 ~= nil and type(job.k01) ~= "string" then return nil, "k01 is not a frame id" end
	if kind ~= "probe" and job.pjlink == nil and job.k01 == nil then return nil, "nothing to send" end
	if job.done ~= nil and type(job.done) ~= "function" then return nil, "done is not a function" end
	if job.deadline ~= nil and type(job.deadline) ~= "number" then return nil, "deadline is not a time" end
	return route, kind
end

function Q:_key_busy()
	if self.flight and self.flight.kind == "key" then return true end
	if self.side and self.side.kind == "key" then return true end
	for _, name in ipairs(LANES) do
		for _, e in ipairs(self.lanes[name]) do
			if e.kind == "key" then return true end
		end
	end
	return false
end

function Q:_queued_key(key)
	for _, name in ipairs(LANES) do
		for _, e in ipairs(self.lanes[name]) do
			if e.key == key then return e end
		end
	end
	return nil
end

function Q:_unqueue(e)
	local list = self.lanes[lane_of(e)]
	for i, x in ipairs(list) do
		if x == e then
			table.remove(list, i)
			return
		end
	end
end

-- Submit ---------------------------------------------------------------------

-- An entry is one exchange to make; a request is one caller's job waiting on
-- it (a query joined by another has two requests).
function Q:submit(job)
	if self.stopped then return nil, "stopped", "stopped" end
	local route, kind = self:_check(job)
	if not route then return nil, kind, "bad_job" end
	if job.changes_state and self:_held() then return nil, "identity held", "identity_held" end
	if kind == "key" and self:_key_busy() then return nil, "one key in flight", "key_in_flight" end
	self.nextid = self.nextid + 1
	local req = { id = self.nextid, job = job }
	self.byid[req.id] = req
	local old = job.key ~= nil and self:_queued_key(job.key) or nil
	if old and kind == "query" and old.kind == "query" then
		req.entry = old
		old.reqs[#old.reqs + 1] = req
		local prio = job.prio or "seq"
		if RANK[prio] < RANK[old.prio] then
			self:_unqueue(old)
			old.prio = prio
			table.insert(self.lanes[prio], old)
		end
		self.log.debug("queue: %s #%d joins #%d", job.op, req.id, old.reqs[1].id)
	else
		if old then self:_end_entry(old, "superseded", "replaced by a later command", "superseded") end
		local e = { op = job.op, kind = kind, prio = job.prio or "seq", key = job.key, job = job, route = route,
			reqs = { req }, state = "queued", attempts = 0 }
		req.entry = e
		table.insert(self.lanes[e.prio], e)
		self.log.debug("queue: %s #%d queued (%s, %s)", job.op, req.id, kind, e.prio)
	end
	if job.deadline then
		req.dl = self:_after(job.deadline - self:_now(), function()
			req.dl = nil
			self:_expire(req)
		end)
	end
	self:_kick()
	return req.id
end

-- Endings without an exchange ------------------------------------------------

-- One request ends with an outcome of the queue's own, delivered from the
-- pump (on_result, then done).
function Q:_end_req(req, outcome, why, reason)
	if req.over then return end
	req.over = true
	self.byid[req.id] = nil
	self:_cancel(req.dl)
	local e = req.entry
	local r = { server = nil, op = e.op, outcome = outcome, written = false, at = self:_now(), t = {}, msg = why,
		reason = reason }
	self.outbox[#self.outbox + 1] = { req = req, r = r, info = { attempts = 0, why = why, reason = reason } }
	self.log.debug("queue: %s #%d %s (%s)", e.op, req.id, outcome, tostring(why))
	self:_kick()
end

function Q:_end_entry(e, outcome, why, reason)
	if e.state == "queued" then self:_unqueue(e) end
	e.state = "over"
	for _, req in ipairs(e.reqs) do self:_end_req(req, outcome, why, reason) end
end

-- A request whose deadline came before its entry started.
function Q:_expire(req)
	local e = req.entry
	if req.over or e.state ~= "queued" then return end
	self:_detach(req)
	self:_end_req(req, "expired", "not started before its deadline", "expired")
end

function Q:_detach(req)
	local e = req.entry
	for i, x in ipairs(e.reqs) do
		if x == req then
			table.remove(e.reqs, i)
			break
		end
	end
	if #e.reqs == 0 and e.state == "queued" then
		self:_unqueue(e)
		e.state = "over"
	end
end

-- The pump: deliver endings, then start the next entry when nothing is in flight.
function Q:_kick()
	if self.stopped or self.kicked then return end
	self.kicked = self:_after(1, function()
		self.kicked = nil
		self:_pump()
	end)
end

function Q:_pump()
	local box = self.outbox
	self.outbox = {}
	for _, item in ipairs(box) do
		if self.stopped then return end
		self:_report(item.req.entry, item.r)
		self:_done(item.req, item.r, item.info)
	end
	while not self.stopped and not self.flight and not self.side do
		local e = self:_pop()
		if not e then break end
		local now = self:_now()
		for i = #e.reqs, 1, -1 do
			local req = e.reqs[i]
			if req.job.deadline and now >= req.job.deadline then
				table.remove(e.reqs, i)
				self:_end_req(req, "expired", "not started before its deadline", "expired")
			end
		end
		if #e.reqs == 0 then
			e.state = "over"
		elseif e.job.changes_state and self:_held() then
			e.state = "over"
			for _, req in ipairs(e.reqs) do self:_end_req(req, "refused", "identity held", "identity_held") end
		else
			self:_start(e, "flight")
		end
	end
	if not self.stopped and self.flight and not self.side then self:_beside() end
end

function Q:_pop()
	for _, name in ipairs(LANES) do
		local list = self.lanes[name]
		if #list > 0 then return table.remove(list, 1) end
	end
	return nil
end

function Q:_report(e, r)
	local fn = self.ctx.on_result
	if type(fn) ~= "function" then return end
	local ok, err = pcall(fn, e.job, r)
	if not ok then self.log.error("queue: on_result failed: %s", tostring(err)) end
end

function Q:_done(req, r, info)
	if self.stopped or req.reported then return end
	req.reported = true
	local fn = req.job.done
	if type(fn) ~= "function" then return end
	local ok, err = pcall(fn, r, info)
	if not ok then self.log.error("queue: done of %s failed: %s", tostring(req.job.op), tostring(err)) end
end

-- Attempts -------------------------------------------------------------------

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

-- AC3: the flight is our PJLink exchange stuck before its greeting; the first
-- queued user job that can go to 4660 goes there now. Its routing skips
-- PJLink by itself (usable says "pjlink_slow"), so it never touches the held
-- thread; nothing else starts beside it.
function Q:_beside()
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
			and not (e.job.changes_state and self:_held()) and self.tr:usable("k01", e.op) then
			table.remove(self.lanes.user, i)
			self.log.info("queue: PJLink is held by another client; %s goes to 4660 beside it", e.op)
			return self:_start(e, "side")
		end
	end
end

function Q:_start(e, slot)
	e.state, e.servers, e.index, e.slot = "flight", servers_of(e), 0, slot
	self[slot] = e
	for _, req in ipairs(e.reqs) do
		self:_cancel(req.dl)
		req.dl = nil
	end
	self:_attempt(e)
end

-- The next server of the route that has something to send and is usable.
function Q:_attempt(e)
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
				if not why then why, reason = uwhy or (s .. " is not usable"), M.REASONS[ureason] and ureason or "error" end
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

function Q:_send(e, s)
	e.attempts = e.attempts + 1
	e.server = s
	local token = {}
	e.token = token
	local cfg, job = self.cfg, e.job
	local reply = math.max(cfg.REPLY_MS or 0, cfg.KEY_REPLY_MS or 0, tonumber(job.reply_ms) or 0)
	e.watch = self:_after((cfg.CONNECT_MS or 0) + (cfg.GREETING_MS or 0) + reply + WATCH_MARGIN_MS, function()
		e.watch = nil
		self.log.warn("queue: no result from the transport for %s on %s", e.op, s)
		self:_back(e, token, s, { outcome = "error", written = true, msg = "no result from the transport",
			reason = "no_result" })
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
			self:_back(e, token, s, { outcome = "error", written = true, msg = "transport: " .. tostring(err),
				reason = "error" })
		end)
	end
end

function Q:_back(e, token, s, r)
	if self.stopped or e.token ~= token then return end
	e.token = nil
	self:_cancel(e.watch)
	self:_cancel(e.slow)
	e.watch, e.slow = nil, nil
	r = type(r) == "table" and r or { outcome = "error", written = false, msg = "no result" }
	if r.server == nil then r.server = s end
	if r.op == nil then r.op = e.op end
	if r.written then e.written = true end
	self:_learn(e.op, s, r)
	self:_report(e, r)
	if self.stopped then return end
	local ok = r.outcome == "replied" or (e.kind == "probe" and r.outcome == "connected")
	if ok or e.cancelled then return self:_final(e, r) end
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

local function failure_why(r)
	if r.outcome == "replied" or r.outcome == "connected" then return nil end
	return r.msg or r.outcome
end

function Q:_final(e, r, why, reason)
	if e.slot and self[e.slot] == e then self[e.slot] = nil end
	e.state = "over"
	self:_cancel(e.watch)
	self:_cancel(e.slow)
	e.watch, e.slow, e.token = nil, nil, nil
	local info = { attempts = e.attempts, server = e.server, why = why or failure_why(r) }
	if info.why then
		info.reason = (why and reason) or (M.REASONS[r.reason] and r.reason) or OUTCOME_REASON[r.outcome] or "error"
	end
	self.log.debug("queue: %s ends %s after %d attempt(s)", e.op, tostring(r.outcome), e.attempts)
	for _, req in ipairs(e.reqs) do
		if not req.over then
			req.over = true
			self.byid[req.id] = nil
			self:_done(req, r, info)
		end
	end
	self:_kick()
end

-- Unsupported (EP S6, T7): no reply for one op on one server twice in a row,
-- while that server answered something else in between.
function Q:_learn(op, s, r)
	local key = op .. ":" .. s
	if r.outcome == "no_reply" then
		local rec = self.nr[key]
		if rec and rec.between then
			self.nr[key] = nil
			self:_mark(op, s)
		elseif not rec then
			self.nr[key] = { between = false }
		end
	elseif r.outcome == "replied" then
		self.nr[key] = nil
		local suffix = ":" .. s
		for k, rec in pairs(self.nr) do
			if k:sub(-#suffix) == suffix then rec.between = true end
		end
	end
end

function Q:_mark(op, s)
	local key = op .. ":" .. s
	if self.unsup[key] then return end
	self.unsup[key] = true
	self.log.warn("queue: %s gave no reply to %s twice while it answered others: marked unsupported", s, op)
	local fn = self.ctx.on_unsupported
	if type(fn) == "function" then
		local ok, err = pcall(fn, op, s, self:unsupported())
		if not ok then self.log.error("queue: on_unsupported failed: %s", tostring(err)) end
	end
end

function Q:unsupported()
	local out = {}
	for k in pairs(self.unsup) do out[k] = true end
	return out
end

-- The driver's persisted awol.unsupported, at start.
function Q:set_unsupported(map)
	self.unsup = {}
	if type(map) ~= "table" then return end
	for k, v in pairs(map) do
		if v == true and type(k) == "string" and k:match("^[%w_]+:[%w_]+$") then self.unsup[k] = true end
	end
end

-- A new firmware (sver changed): every pair is tried again.
function Q:forget_unsupported(why)
	if next(self.unsup) ~= nil then
		self.log.info("queue: unsupported pairs forgotten (%s)", tostring(why))
	end
	self.unsup, self.nr = {}, {}
end

-- Control ----------------------------------------------------------------------

-- Queued requests with that id or key end "cancelled"; an entry in flight
-- keeps its exchange (bytes cannot be unsent) but tries nothing more once
-- none of its requests wants it. Returns how many requests it touched.
function Q:cancel(key_or_id, why)
	if self.stopped or key_or_id == nil then return 0 end
	why = why or "cancelled"
	local n, hits = 0, {}
	for _, name in ipairs(LANES) do
		for _, e in ipairs(self.lanes[name]) do
			for _, req in ipairs(e.reqs) do
				if req.id == key_or_id or (e.key ~= nil and e.key == key_or_id) then hits[#hits + 1] = req end
			end
		end
	end
	for _, req in ipairs(hits) do
		self:_detach(req)
		self:_end_req(req, "cancelled", why, "cancelled")
		n = n + 1
	end
	for _, f in ipairs({ self.flight or false, self.side or false }) do
		if f then
			local all = true
			for _, req in ipairs(f.reqs) do
				if req.id == key_or_id or (f.key ~= nil and f.key == key_or_id) then
					req.cancelled = true
					n = n + 1
				end
				if not req.cancelled then all = false end
			end
			if all then f.cancelled = why end
		end
	end
	return n
end

-- Every queued request ends "cancelled"; the exchange in flight finishes
-- with nothing more tried (the address was cleared, EC N3-N5).
function Q:clear(why)
	if self.stopped then return end
	why = why or "cleared"
	for _, name in ipairs(LANES) do
		local list = self.lanes[name]
		self.lanes[name] = {}
		for _, e in ipairs(list) do
			e.state = "over"
			for _, req in ipairs(e.reqs) do self:_end_req(req, "cancelled", why, "cancelled") end
		end
	end
	if self.flight then self.flight.cancelled = why end
	if self.side then self.side.cancelled = why end
end

function Q:idle()
	if self.flight or self.side then return false end
	for _, name in ipairs(LANES) do
		if #self.lanes[name] > 0 then return false end
	end
	return true
end

function Q:stop()
	if self.stopped then return end
	self.stopped = true
	for entry in pairs(self.timers) do
		if entry.h and entry.h.cancel then pcall(entry.h.cancel, entry.h) end
	end
	self.timers, self.outbox, self.flight, self.side = {}, {}, nil, nil
	self.lanes = { user = {}, seq = {}, poll = {} }
end

return M
