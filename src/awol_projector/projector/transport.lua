-- projector/transport.lua: one PJLink exchange per call on TCP 4352, one frame
-- per call on the kept TCP 4660 link, and the health of each server
-- (docs/v1-design.md §4.6, §5.1, §5.3, §6.2).
--
--   local tr = transport.new(ctx)
--   -- ctx: now, timer, log, config, tx (a common.tcp_tx), address = fn() -> host | nil,
--   --      password = fn() -> text, md5 = fn(text) -> hex, on_health = fn(server, health, why),
--   --      verified = fn() -> bool (the bound address is a confirmed projector; absent: true)
--   tr:pjlink(line, opts, done)   opts = { reply_ms, op }; done(result) once
--   tr:pjlink_at(host, line, opts, done)   one read at a host that is not the bound address
--   tr:k01(id, opts, done)        opts = { reply_ms, op }; opens the link if needed, sends one frame
--   tr:probe(done)                opens the 4660 link if it is not open: "connected" or a failure
--   tr:k01_close(why)             the projector went off, the address changed, or stop
--   tr:health(server) -> { state, since, rest_until, detail, reason, last, audio_noreply }
--   tr:host_health(host) -> { state = "busy" | "resting", busy, rest_until } | nil   -- one host's busy rest
--   tr:usable(server, op) -> true | false, why, reason
--   tr:password_changed()  tr:stop()
--   transport.evidence(result) -> "answer" | "up" | "refused" | "silent" | "none"
--   result = { server, op, outcome, written, reply, at, t, code, msg, kept, reason, host }
--     host: the address the call went to (the bound one for pjlink, k01 and probe), so a consumer
--     can drop a result that arrives after the address moved (address-follow §12.3)
--
-- What holds whatever the callers do:
--  * TCP 4352 is opened only with a line in hand, and carries that one line:
--    it is written in the callback that read the greeting, and a second
--    greeting on the same connection gets nothing (V5, EP T1, T2).
--  * Never two of the driver's own connections to one server at once: a call
--    while one of that server's is in flight ends "unusable" with no socket.
--  * Nothing is sent while address() is nil; a resting or unusable server is
--    not contacted (§5.1).
--  * PJLink is occupied while an exchange of the driver's own has waited more
--    than GREETING_SLOW_MS for its greeting (an idle projector greets at
--    once): usable("pjlink") is then false ("pjlink_slow"), so a command with
--    a second route goes to 4660 at once instead of queuing behind, or trying,
--    a held thread (AC3); the exchange in flight runs on to its own deadline.
--  * No retry here: each call is one exchange or one frame; the queue decides.
--  * done(result) runs exactly once per call, never inside the call itself and
--    never after stop(); a watchdog ends a call that tcp_tx never answers, with
--    written = true when the bytes had been handed over.
--  * The password and the digest are never logged: lines are logged without
--    the authentication prefix.
--
-- Amended 2026-12-03 (V46, V49, V52, V53; address-follow AF21, §12.3; av-compliance §5.5):
--  * tr:pjlink_at asks a host that is not the bound address: it never answers a seed (a
--    "PJLINK 1" greeting ends "auth_required", nothing written), sends one of the three standard reads
--    (CLSS ?, SVER ?, INF2 ?, AF21) and nothing else, never touches health, never uses the bound address's
--    one slot, and runs at most one exchange per host, across both calls: a bound tr:pjlink to a host that
--    a pjlink_at read is still asking (the follow wrote that candidate as the binding), or a pjlink_at to
--    the host an old bound exchange still waits on, ends "unusable" ("in_flight"), so the driver never has
--    two connections to one projector's one PJLink thread (§4.6). A host that holds the thread rests by
--    §6.2's rules (health.lua keeps that small table). Same deadlines and evidence as tr:pjlink.
--  * ctx.verified gates the digest at the bound address: a "PJLINK 1" greeting is answered only
--    while it returns true (from the write of a followed address until its ARP confirmation it does
--    not); otherwise the exchange ends "unverified", nothing written, no health note.
--  * Nothing goes out of an exchange whose address was left: when its greeting arrives (the line, and with
--    it a digest, are written in that callback) the live address() is read, and a bound exchange that was
--    started at another host ends "cancelled", nothing written, no health note (AF8, AF21: a dealer edit,
--    a click or an undo can move the binding while a call waits, with verified() already true). The
--    exchange itself is not torn down when the binding moves; it ends at that greeting or at its deadlines.
--  * Every result carries host. The no_reply of a volume step or the mute key is counted apart in
--    health.lua and never feeds K01_MUTE_LIMIT while K01_AUDIO_COUNTS_TOWARD_MUTE is false (ARA4).
--
-- Beside every human text (a result's msg, usable's why, health.detail) goes a
-- stable key from a closed list: result.reason on every result that is not
-- "replied" or "connected", usable's third value, health.reason. M.REASONS is
-- this module's list; projector/queue.lua documents the whole one.

local pjlink = require("projector.pjlink")
local k01 = require("projector.k01")
local health = require("projector.health")

local M = {}

local PJLINK_PORT, K01_PORT = 4352, 4660
local GREETING_MAX, REPLY_MAX, K01_MAX = 64, 256, 128
local WATCH_MARGIN_MS = 2000
local GREETING_SLOW_MS = 500   -- fallback for config.lua's

-- §4.1: what each outcome says about the projector.
local EVIDENCE = {
	replied = "answer",
	busy = "up", greeting_closed = "up", auth_required = "up", auth_rejected = "up", not_pjlink = "up",
	no_reply = "up", reply_timeout = "up", reply_closed = "up", overflow = "up", connected = "up",
	refused = "refused",
	connect_timeout = "silent", unreachable = "silent",
}

function M.evidence(result)
	if type(result) ~= "table" then return "none" end
	local e = EVIDENCE[result.outcome]
	if e then return e end
	-- an OnError after OnConnect: a server listened (§4.2)
	if result.outcome == "error" and type(result.t) == "table" and result.t.connect then return "up" end
	return "none"
end

local NAMES = { pjlink = "PJLink", k01 = "4660" }

-- The reason key of each outcome that is not a success (an explicit key given
-- with a refusal wins); the keys of the health states are health.lua's.
local OUTCOME_REASON = {
	busy = "pjlink_held", resting = "pjlink_held", auth_required = "pjlink_password_required",
	auth_rejected = "pjlink_password_rejected", not_pjlink = "not_pjlink", refused = "refused",
	connect_timeout = "unreachable", unreachable = "unreachable", no_reply = "no_reply", reply_timeout = "no_reply",
	reply_closed = "no_reply", greeting_closed = "closed", overflow = "bad_reply", cancelled = "cancelled",
	error = "error", unusable = "error", unverified = "unverified",
}
M.REASONS = { address_unset = true, in_flight = true, never_send = true, no_result = true, stopped = true,
	pjlink_slow = true }
for key in pairs(health.REASONS) do M.REASONS[key] = true end
for _, key in pairs(OUTCOME_REASON) do M.REASONS[key] = true end

local T = {}
T.__index = T

local function show(line)
	return (tostring(line):gsub("[\r\n]", ""))
end

-- One PJLink line the codec builds, alone: "%1NAME ?" + CR, nothing after it,
-- no second line (V5, V23).
local function valid_line(line)
	return type(line) == "string" and pjlink.allowed(line) ~= nil and line:sub(-1) == "\r"
		and line:sub(1, -2):find("[\r\n]") == nil
end

-- The lines pjlink_at may send, by codec name: the three standard reads (AF21), because nothing but those goes
-- to an address the driver has not confirmed. The list is this module's, not a property of the codec.
local AT_READS = { CLSS_Q = true, SVER_Q = true, INF2_Q = true }

local function valid_query(line)
	if not valid_line(line) then return false end
	return AT_READS[pjlink.allowed(line)] == true
end

function M.new(ctx)
	assert(type(ctx) == "table" and type(ctx.now) == "function" and type(ctx.timer) == "function" and ctx.tx,
		"transport.new: ctx needs now, timer and tx")
	local self = setmetatable({
		ctx = ctx, cfg = ctx.config or require("projector.config"), log = ctx.log or require("common.log"),
		tx = ctx.tx, timers = {}, stopped = false, seen = false, at = {},
	}, T)
	self.slow_ms = self.cfg.GREETING_SLOW_MS or GREETING_SLOW_MS
	self.hl = health.new({
		now = ctx.now, timer = ctx.timer, log = self.log, config = self.cfg, on_health = ctx.on_health,
		link_open = function() return self.lk ~= nil and self.lk.open == true end,
	})
	return self
end

function T:_now() return self.ctx.now() end

function T:_after(ms, fn)
	local entry = {}
	self.timers[entry] = true
	entry.h = self.ctx.timer(math.max(1, math.floor(ms)), function()
		if self.stopped or not self.timers[entry] then return end
		self.timers[entry] = nil
		fn()
	end)
	return entry
end

function T:_cancel(entry)
	if not entry then return end
	self.timers[entry] = nil
	if entry.h and entry.h.cancel then pcall(entry.h.cancel, entry.h) end
end

-- Health (health.lua holds the table and its rules) -----------------------------

function T:health(server)
	if not self.hl:has(server) then return nil end
	if not self.stopped then
		self:_check_address()
		self.hl:lazy()
	end
	return self.hl:copy(server)
end

-- The address: a change resets both servers and closes the link ("unknown:
-- entered by start, address change", §6.2).
function T:_check_address()
	local host = self.ctx.address and self.ctx.address() or nil
	if host == "" then host = nil end
	if self.seen and host == self.host then return host end
	local first, old = not self.seen, self.host
	self.seen, self.host = true, host
	if not first then
		self.log.info("transport: address %s -> %s", tostring(old), tostring(host))
		self:k01_close("address changed")
		self.hl:reset("address changed")
	end
	return host
end

function T:usable(server, op)
	if self.stopped then return false, "stopped", "stopped" end
	if not self:_check_address() then return false, "no address", "address_unset" end
	local ok, why, reason = self.hl:gate(server, op)
	if not ok then return false, why, reason end
	if server == "pjlink" then
		-- our own exchange still waits for its greeting: another client holds the thread
		local pj, now = self.pj, self:_now()
		if pj and pj.started and not pj.greeted and now - pj.started > self.slow_ms then
			return false, string.format("another system holds PJLink: no greeting in %d ms", now - pj.started),
				"pjlink_slow"
		end
	end
	return true
end

function T:password_changed()
	if self.stopped then return end
	self.hl:password_changed()
end

-- Requests -----------------------------------------------------------------

function T:_request(server, op, done)
	return { server = server, op = op, done = done, host = self.host }
end

function T:_deliver(req, f, note)
	if req.ended then return end
	req.ended = true
	self:_cancel(req.watch)
	local r = {
		server = req.server, op = req.op, outcome = f.outcome or "error", written = f.written == true,
		reply = f.reply, at = f.at or self:_now(), t = f.t or {}, code = f.code, msg = f.msg, kept = f.kept,
		host = req.host,
	}
	if r.outcome ~= "replied" and r.outcome ~= "connected" then
		r.reason = f.reason or OUTCOME_REASON[r.outcome] or "error"
	end
	-- no note for a host that is not the bound address (the transport notices a move first, so a result that
	-- comes after it never lands in the new address's table), nor for a gate's "unverified" (AF21)
	if note and not req.at and r.outcome ~= "unverified" then
		self:_check_address()
		if req.host == self.host then self.hl:note(req.server, r, { audio = req.audio }) end
	elseif req.at then
		self.hl:host_note(req.host, r)
	end
	local who = req.at and (NAMES[req.server] .. " at " .. tostring(req.host)) or NAMES[req.server]
	self.log.debug("transport: %s %s -> %s%s%s", who, req.what or tostring(req.op), r.outcome,
		r.written and " (written)" or "", r.msg and (": " .. tostring(r.msg)) or "")
	if type(req.done) == "function" then
		local ok, err = pcall(req.done, r)
		if not ok then self.log.error("transport: a %s callback failed: %s", NAMES[req.server], tostring(err)) end
	end
end

-- An ending decided without an exchange (or a kept link), delivered from a
-- timer: done never runs inside the call that asked.
function T:_later(req, f, note)
	self:_after(1, function() self:_deliver(req, f, note) end)
end

function T:_refuse(req, outcome, msg, reason)
	self:_later(req, { outcome = outcome, msg = msg, reason = reason })
end

function T:_watch(req, ms)
	req.watch = self:_after(ms + WATCH_MARGIN_MS, function()
		req.watch = nil
		if req.ended then return end
		self.log.warn("transport: no result from tcp_tx for %s %s; ended", NAMES[req.server], req.what or "")
		self:_deliver(req, { outcome = "error", msg = "no result from the TCP layer", written = req.handed == true,
			reason = "no_result" })
		if req.server == "pjlink" then
			self:_pj_free(req)
			if req.run and req.run.cancel then pcall(req.run.cancel, req.run, "no result") end
		else
			if self.k == req then self.k = nil end
			self:_drop_link("no result from tcp_tx")
		end
	end)
end

-- PJLink (§5.1) --------------------------------------------------------------

function T:pjlink(line, opts, done)
	if self.stopped then return end
	opts = type(opts) == "table" and opts or {}
	local host = self:_check_address()
	local req = self:_request("pjlink", opts.op, done)
	req.what = show(line)
	if not host then return self:_refuse(req, "unusable", "no address", "address_unset") end
	if not valid_line(line) then return self:_refuse(req, "error", "not a single PJLink line", "never_send") end
	if self.pj then return self:_refuse(req, "unusable", "a PJLink exchange is in flight", "in_flight") end
	-- one connection per host: a pjlink_at read still asking this host (it became the binding meanwhile)
	if self.at[host] then
		return self:_refuse(req, "unusable", "a PJLink read of " .. host .. " is in flight", "in_flight")
	end
	local ok, why, reason = self:usable("pjlink", opts.op)
	if not ok then
		return self:_refuse(req, self.hl:state("pjlink") == "resting" and "resting" or "unusable", why, reason)
	end
	self.hl:before_send("pjlink")
	self.pj = req
	self:_pj_start(req, host, line, opts)
end

-- One read at a host that is not the bound address (a candidate being verified, address-follow §6.2). It
-- never authenticates, never touches health and never uses the bound address's slot (self.pj); one
-- exchange per host at a time (across both slots), and a host that holds the thread rests by health.lua's
-- per-host rules.
function T:pjlink_at(host, line, opts, done)
	if self.stopped then return end
	opts = type(opts) == "table" and opts or {}
	local req = self:_request("pjlink", opts.op, done)
	req.what, req.at, req.host = show(line), true, host
	if type(host) ~= "string" or host == "" then
		req.host = nil
		return self:_refuse(req, "unusable", "no address", "address_unset")
	end
	local bound = self.ctx.address and self.ctx.address() or nil
	if host == bound then
		return self:_refuse(req, "error", "pjlink_at is for hosts other than the bound address", "error")
	end
	if not valid_query(line) then return self:_refuse(req, "error", "not a single PJLink query line", "never_send") end
	if self.at[host] or (self.pj and not self.pj.ended and self.pj.host == host) then
		return self:_refuse(req, "unusable", "an exchange to " .. host .. " is in flight", "in_flight")
	end
	local ok, why, reason = self.hl:host_gate(host)
	if not ok then return self:_refuse(req, "resting", why, reason) end
	self.at[host] = req
	self:_pj_start(req, host, line, opts)
end

function T:host_health(host)
	if type(host) ~= "string" then return nil end
	return self.hl:host_info(host)
end

-- The one exchange of a PJLink request: connect, the greeting, the line, the reply. The caller has taken
-- the request's slot (self.pj, or self.at[host]).
function T:_pj_start(req, host, line, opts)
	local cfg = self.cfg
	req.line, req.cmd = line, pjlink.command(line)
	local reply_ms = tonumber(opts.reply_ms) or (req.cmd == "RCNC" and cfg.KEY_REPLY_MS or cfg.REPLY_MS)
	local spec = {
		host = host, port = PJLINK_PORT, connect_ms = cfg.CONNECT_MS, nodelay = true,
		greeting = { ms = cfg.GREETING_MS, max = GREETING_MAX, on_line = function(raw) return self:_greeted(req, raw) end },
		reply = { ms = reply_ms, max = REPLY_MAX },
	}
	req.started = self:_now()
	self:_watch(req, cfg.CONNECT_MS + cfg.GREETING_MS + reply_ms)
	local okx, run = pcall(self.tx.exchange, self.tx, spec, function(r) self:_pj_done(req, r) end)
	if not okx then
		self:_pj_free(req)
		return self:_refuse(req, "error", "tcp_tx: " .. tostring(run))
	end
	req.run = run
end

function T:_pj_free(req)
	if self.pj == req then self.pj = nil end
	if req.at and self.at[req.host] == req then self.at[req.host] = nil end
end

-- ctx.verified: the bound address is a confirmed projector (absent: yes). An error counts as no.
function T:_verified()
	local fn = self.ctx.verified
	if type(fn) ~= "function" then return true end
	local ok, v = pcall(fn)
	if not ok then
		self.log.error("transport: verified failed: %s", tostring(v))
		return false
	end
	return v == true
end

-- Inside OnRead: the greeting decides, and the line goes out in this callback.
function T:_greeted(req, raw)
	if self.stopped or req.ended then return nil, "cancelled" end
	if req.greeted then return nil, "a second greeting" end
	req.greeted = true
	-- the binding moved while this exchange waited for its greeting: nothing is written to an address the
	-- driver has left (it may be another device now), whatever the greeting says (AF8, AF21)
	if not req.at then
		local live = self.ctx.address and self.ctx.address() or nil
		if live == "" then live = nil end
		if live ~= req.host then
			req.decided, req.decided_msg = "cancelled", "the address moved while the exchange waited"
			return nil, "cancelled"
		end
	end
	local ok, g = pcall(pjlink.greeting, raw)
	if not ok or type(g) ~= "table" then
		req.decided = "not_pjlink"
		return nil, "not_pjlink"
	end
	if g.erra then
		req.decided = "auth_rejected"
		return nil, "auth_rejected"
	end
	local bytes = req.line
	if g.auth then
		-- a host that is not the bound address is never answered (AF21); the bound address only while
		-- it is verified: no digest of the stored password goes to a host that may be a forgery
		if req.at then
			req.decided = "auth_required"
			return nil, "auth_required"
		end
		if not self:_verified() then
			req.decided = "unverified"
			return nil, "unverified"
		end
		local pw = self.ctx.password and self.ctx.password() or nil
		if type(pw) ~= "string" or pw == "" then
			req.decided = "auth_required"
			return nil, "auth_required"
		end
		-- nil for a bad seed, no md5 or a bad digest: nothing is sent
		local okp, prefix = pcall(pjlink.auth_prefix, g.seed, pw, self.ctx.md5)
		if not okp or type(prefix) ~= "string" then
			req.decided = "auth_required"
			return nil, "auth_required"
		end
		bytes = prefix .. req.line
	end
	-- the last check before Write: only a line the codec builds goes out
	if pjlink.allowed(req.line) == nil then
		req.decided = "error"
		return nil, "error"
	end
	req.handed = true
	return bytes
end

function T:_pj_done(req, r)
	if self.stopped or req.ended then return end
	self:_pj_free(req)
	r = type(r) == "table" and r or {}
	local f = { written = r.written == true or req.handed == true, at = r.at, t = r.t, code = r.code, msg = r.msg }
	local o = r.outcome
	if req.decided and not req.handed then
		o = req.decided
		f.msg = f.msg or req.decided_msg
	elseif o == "greeting_timeout" then
		o = "busy"
	end
	-- tcp_tx's "no_reply" is a close after the line with nothing: the
	-- firmware's answer to a line it does not know (§5.1 step 4)
	if o == "replied" then
		local ok, p, why = pcall(pjlink.reply, r.line or r.reply, req.cmd)
		if ok and type(p) == "table" and p.erra then
			o = "auth_rejected"
		elseif ok and type(p) == "table" then
			f.reply = p
		else
			o, f.msg, f.reason = "error", "unreadable reply: " .. tostring(ok and why or p), "bad_reply"
		end
	end
	f.outcome = o or "error"
	self:_deliver(req, f, true)
end

-- 4660 (§5.3) ----------------------------------------------------------------

function T:_drop_link(why)
	local lk = self.lk
	if not lk then return end
	self.lk = nil
	lk.open = false
	if lk.link and lk.link.close then pcall(lk.link.close, lk.link, why) end
end

-- Open the kept link unless it is open, then go(lk, open_result).
function T:_link_up(req, connect_ms, go)
	local lk = self.lk
	if lk and lk.open then return go(lk) end
	self:_drop_link("reopened")
	lk = { host = self.host }
	self.lk = lk
	local spec = { host = self.host, port = K01_PORT, connect_ms = connect_ms, nodelay = true }
	local ok, link = pcall(self.tx.open, self.tx, spec,
		function(r) self:_opened(lk, req, r, go) end,
		function(why) self:_link_ended(lk, why) end)
	if not ok then
		if self.lk == lk then self.lk = nil end
		if self.k == req then self.k = nil end
		return self:_refuse(req, "error", "tcp_tx: " .. tostring(link))
	end
	lk.link = link
	if lk.early then
		local r = lk.early
		lk.early = nil
		self:_after(1, function() self:_opened(lk, req, r, go) end)
	end
end

function T:_opened(lk, req, r, go)
	if self.stopped then return end
	if not lk.link then
		lk.early = r -- on_open ran inside open(): handled once open() returned
		return
	end
	r = type(r) == "table" and r or {}
	if req.ended then -- the watchdog ended the request meanwhile
		if r.outcome == "connected" and self.lk == lk and self.cfg.K01_KEEP then
			lk.open, lk.t = true, r.t
		elseif r.outcome == "connected" then
			pcall(lk.link.close, lk.link, "late")
		elseif self.lk == lk then
			self.lk = nil
		end
		return
	end
	if self.lk ~= lk then
		if self.k == req then self.k = nil end
		if r.outcome == "connected" then pcall(lk.link.close, lk.link, "closed while connecting") end
		return self:_deliver(req, { outcome = "cancelled", msg = "the link was closed while connecting" })
	end
	if r.outcome == "connected" then
		lk.open, lk.t = true, r.t
		self.hl:k01_up()
		return go(lk, r)
	end
	self.lk = nil
	if self.k == req then self.k = nil end
	self:_deliver(req, { outcome = r.outcome or "error", at = r.at, t = r.t, code = r.code, msg = r.msg }, true)
end

function T:_link_ended(lk, why)
	if self.stopped then return end
	lk.open = false
	if self.lk == lk then self.lk = nil end
	self.log.debug("transport: 4660 link closed (%s)", tostring(why))
end

function T:k01(id, opts, done)
	if self.stopped then return end
	opts = type(opts) == "table" and opts or {}
	local host = self:_check_address()
	local req = self:_request("k01", opts.op, done)
	req.what, req.audio = tostring(id), health.is_audio(id)
	if not host then return self:_refuse(req, "unusable", "no address", "address_unset") end
	if self.k then return self:_refuse(req, "unusable", "a 4660 exchange is in flight", "in_flight") end
	local ok, why, reason = self:usable("k01", opts.op)
	if not ok then return self:_refuse(req, "unusable", why, reason) end
	local okf, frame, fwhy = pcall(k01.frame, id)
	if not okf or type(frame) ~= "string" or k01.allowed(frame) == nil then
		return self:_refuse(req, "error", "no 4660 frame " .. tostring(id) .. ": " .. tostring(okf and fwhy or frame),
			"never_send")
	end
	local cfg = self.cfg
	local row = type(k01.ROWS) == "table" and k01.ROWS[id] or nil
	local reply_ms = tonumber(opts.reply_ms)
		or ((type(row) == "table" and row.kind == "key") and cfg.KEY_REPLY_MS or cfg.K01_REPLY_MS)
	self.hl:before_send("k01")
	self.k = req
	self:_watch(req, ((self.lk and self.lk.open) and 0 or cfg.CONNECT_MS) + reply_ms)
	self:_link_up(req, cfg.CONNECT_MS, function(lk) self:_send(req, lk, frame, reply_ms) end)
end

function T:_send(req, lk, frame, reply_ms)
	if k01.allowed(frame) == nil then -- the last check before Write (V23)
		if self.k == req then self.k = nil end
		return self:_refuse(req, "error", "never send", "never_send")
	end
	req.handed = true
	local ok, err = pcall(lk.link.send, lk.link, frame, { ms = reply_ms, max = K01_MAX },
		function(r) self:_sent(req, lk, r) end)
	if not ok then
		self:_after(1, function() self:_sent(req, lk, { outcome = "error", msg = "tcp_tx: " .. tostring(err) }) end)
	end
end

function T:_sent(req, lk, r)
	if self.stopped or req.ended then return end
	if self.k == req then self.k = nil end
	r = type(r) == "table" and r or {}
	local f = { written = r.written == true or req.handed == true, at = r.at, t = r.t, code = r.code, msg = r.msg }
	local o = r.outcome
	if o == "reply_timeout" then o = "no_reply" end
	if o == "replied" then
		local ok, p, why = pcall(k01.reply, r.line or r.reply)
		if ok and type(p) == "table" then
			f.reply = p
		else
			o, f.msg, f.reason = "error", "unreadable reply: " .. tostring(ok and why or p), "bad_reply"
		end
	end
	-- after anything but a reply the next frame goes on a new connection, so a
	-- late reply is never taken for the next frame's (EP T6, T8)
	if self.lk == lk and (o ~= "replied" or not self.cfg.K01_KEEP) then
		self:_drop_link(o ~= "replied" and ("after " .. tostring(o)) or "one frame per connection (K01_KEEP off)")
	end
	f.outcome = o or "error"
	self:_deliver(req, f, true)
end

function T:probe(done)
	if self.stopped then return end
	local host = self:_check_address()
	local req = self:_request("k01", "probe", done)
	req.what = "probe"
	if not host then return self:_refuse(req, "unusable", "no address", "address_unset") end
	if self.k then return self:_refuse(req, "unusable", "a 4660 exchange is in flight", "in_flight") end
	if self.lk and self.lk.open then
		return self:_later(req, { outcome = "connected", kept = true, msg = "the link is open" })
	end
	local cfg = self.cfg
	self.k = req
	self:_watch(req, cfg.PROBE_CONNECT_MS)
	self:_link_up(req, cfg.PROBE_CONNECT_MS, function(lk, r)
		if self.k == req then self.k = nil end
		if not cfg.K01_KEEP then self:_drop_link("probe only (K01_KEEP off)") end
		r = r or {}
		self:_deliver(req, { outcome = "connected", at = r.at, t = r.t or lk.t }, true)
	end)
end

function T:k01_close(why)
	if self.stopped then return end
	local req = self.k
	self:_drop_link(why or "closed")
	-- a connect still pending ends now; a frame already handed over ends with
	-- tcp_tx's answer (or the watchdog)
	if req and not req.handed and not req.ended then
		self.k = nil
		self:_refuse(req, "cancelled", why or "closed")
	end
end

function T:stop()
	if self.stopped then return end
	self.stopped = true
	for entry in pairs(self.timers) do
		if entry.h and entry.h.cancel then pcall(entry.h.cancel, entry.h) end
	end
	self.timers = {}
	self.hl:stop()
	local pj, lk, at = self.pj, self.lk, self.at
	self.pj, self.k, self.lk, self.at = nil, nil, nil, {}
	if pj and pj.run and pj.run.cancel then pcall(pj.run.cancel, pj.run, "stopped") end
	for _, req in pairs(at) do
		if req.run and req.run.cancel then pcall(req.run.cancel, req.run, "stopped") end
	end
	if lk and lk.link and lk.link.close then pcall(lk.link.close, lk.link, "stopped") end
end

return M
