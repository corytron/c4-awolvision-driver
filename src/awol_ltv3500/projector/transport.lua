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
--   tr:health(server) -> { state, since, rest_until, detail, reason, last, audio_noreply, rests }
--   tr:reached_at() -> ms | nil   when the bound host was last shown to be there: an answer, or a connection it took
--                                (never the kept 4660 link standing open, which a host that left does not close)
--   tr:host_health(host) -> { state = "busy" | "resting", busy, rest_until } | nil   -- one host's busy rest
--   tr:usable(server, op) -> true | false, why, reason
--   tr:pjlink_wait() -> "connecting" | "greeting" | "held" | nil   -- what the bound exchange waits for (H1 A4)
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
-- Amended 2026-12-05 (#55; docs/projector-driver-design.md §11, G1 and G2):
--  * No PJLink connection is given up at its greeting with nothing on it. The house's held session (#55) is thought
--    to be a connection the driver closed from its greeting deadline before the projector had greeted it:
--    if the controller keeps such a socket ([assumed]: K14 has not run, and no other path of build 50 is known), the
--    projector greets it later and waits for its line for ever (FW 08 R2.1), and the driver, which has forgotten it,
--    blames "another system". So the transport no longer leaves that close to tcp_tx. It gives up on the greeting
--    itself, GREETING_MS after OnConnect, and before anything can close the socket it writes one harmless read on it
--    (HARMLESS: `%1CLSS ?`, one of the three standard reads, no digest), so whenever the projector's thread reaches
--    that connection it reads a line, answers and closes it itself, whatever the controller's Close does. The caller
--    gets "busy" then, exactly as before. The connection drains: it stays open, in no slot, until its greeting (then
--    tcp_tx closes it inside OnRead, with no second line), the next exchange to that host (which closes it first), or
--    the hard cap. The transport runs its PJLink exchanges on a tcp_tx of its own whose client factory (ctx.client,
--    else the factory of ctx.tx) hands it each client, and gives tcp_tx that client through a thin watch (_watched):
--    every call goes to the controller's client, and the transport sees OnConnect, OnError, OnDisconnect and Close.
--    The give-up counts from OnConnect, never from the start of the exchange: a connect that fails is tcp_tx's to
--    report (connect_timeout, unreachable, refused, "silent" or "refused" evidence), however late Director serves
--    the deadline that ends it (34_timer/_1-SetTimer.md: a timer may be served late), so a projector that does not
--    answer is never taken for a busy one. A tx without a factory (a spec's double, which has no connect step) counts
--    from the start, and gets the harmless read at the late greeting instead (on_line). The caller's own line is
--    never written once its greeting was given up.
--  * The same line ends every greeted connection whose greeting ends the exchange with the caller's line unsent:
--    "PJLINK 1" with no password to answer (auth_required), at an unconfirmed address (unverified), at a host
--    pjlink_at reads (auth_required), a greeting that is not PJLink's (not_pjlink), and a greeting at an address the
--    binding has left (cancelled). The harmless read carries no digest, so nothing of the password goes anywhere;
--    with a password set, the firmware answers it PJLINK ERRA and closes (FW 08 R2.1). The caller hears the verdict at
--    once; the connection drains. At a left address (AF8) nothing of the caller's goes out, its line and any digest
--    alike, but the connection carries the harmless read: it is one of the three standard reads AF21 lets go to any
--    host, unconfirmed ones included, and a greeted connection closed with nothing on it is exactly the one the
--    driver can no longer end if the controller keeps it (no Write after Close, _2-Close.md). Only a greeting of
--    PJLINK ERRA stays unlined: the server refused the session itself, and nothing waits for a line on it.
--  * No PJLink connection is closed with nothing on it, and none loses its line to its own Close. Every Close of a
--    PJLink client goes through the watch (_watched), the one place that sees it: an established connection (OnConnect
--    seen, the socket not ended by Director) that carries no line of the driver's gets the harmless read first, and a
--    connection that carries one (the caller's line or the harmless read) is closed with flush, because Close(false)
--    does not send a write that is still queued (_2-Close.md: flush), and a Write made in the same Lua turn is still
--    under way (it completes later, with OnWrite or OnError: _1-Overview.md). This covers every path at once: the
--    give-up's retry (G2), the hard cap, a drain closed before the next exchange, the watchdog, tcp_tx's own
--    deadlines, a greeting that overflows, stop() and tcp_tx.invalidate(). A connect still pending has nothing to
--    write on and is cancelled as before.
--  * G2, the safety net. One PJLink client per host at a time: the active exchange or one draining connection,
--    never both (a new exchange closes the drain, lined, first); the bound exchange and a pjlink_at read of another
--    host may run at once. Every client ends on its reply, its error or the hard cap: PJLINK_CAP_MS (CAP_MS when
--    config.lua has none), and never less than the longest exchange (connect, greeting, reply) plus CAP_MARGIN_MS,
--    counted from the start of the exchange. The cap is the transport's own (_cap), and it lines a drain that is still
--    unlined before it closes it; tcp_tx's greeting deadline is set past it (cap + CAP_MARGIN_MS from OnConnect), a
--    backstop that never comes first. The projector drops no idle connection of its own (FW 08 R2.1: its 30 s timer
--    never fires), so the cap is what ends one that nothing answers. G2's list (self.unlined) holds every connection
--    of the driver's own that may still be open on the controller with nothing on it: a connect cancelled at its
--    deadline (until the OnError that confirms the cancel, _2-Close.md), an established connection whose harmless
--    write raised at every try (the give-up, the late greeting, the cap and the Close itself), and an unlined client
--    whose Close raised; without a factory, a drain that ended unlined. Before a busy or refused result, and before
--    usable() says "pjlink_slow" (another system), the transport looks for such a client to that host. If it finds
--    one it closes it again (flush), logs once at warn, and retries once: the request starts again on a new connection
--    (busy, refused); usable() answers in_flight instead of blaming another system. Nothing is written on a listed
--    client: once a client is closed no data can be written on it (_2-Close.md), so a second Close is the only call
--    left, and the SDK says nothing of what it does. What G2 can recover is therefore a listed client that was not
--    what held the thread (a cancel Director did confirm, only late; a socket that is gone); one the controller kept
--    open with nothing on it holds the thread until the Lua is torn down, and the retry then ends busy. A path that
--    closes nothing is beyond this check; a socket the controller keeps after a Close with a line on it needs none
--    (the projector answers that line and closes it).
--
-- Amended 2026-12-05 (#55, #61; docs/projector-driver-design.md §12, H1). On the house (build 57, OS 3.4.3) the
-- OnError that confirms a connect cancelled at its deadline did not reach the driver within 120 s, or never did
-- ([inferred]), so every standby poll's connect stayed on G2's list and the next poll's usable() warned about it:
--  * A1. While the bound exchange's own connect is still pending (its client exists, no OnConnect yet),
--    usable("pjlink") is false with reason pjlink_slow, "PJLink: no connection yet after N ms": no own-connection
--    check, no blame. The beside route to 4660 (AC3) is unchanged; every caller already had false there, only the
--    reason was in_flight.
--  * A2. Once connected, the hold counts slow_ms from OnConnect, not from the start; until then the verdict stays
--    pjlink_slow with no blame, so a pump between OnConnect and a normal greeting runs no check.
--  * A3. G2's own check logs at warn only when one of the clients it found had been established (a cancelled connect
--    that connected late included); a list of connects cancelled before they connected logs the same text at debug.
--    It still closes them again and retries once; its trigger is unchanged (busy, refused, greeting timeout and
--    "another system"). This amends "logs once at warn" above.
--  * C. OnConnect for a client the driver had closed at its connect deadline (the controller's Close did not stop the
--    kernel's connect): one warn, "a connect cancelled at its deadline completed after all; tried a harmless read;
--    kept on G2's list", one try of the harmless read and a Close with flush at once (_late_connect), without waiting
--    for the next busy. A Write after Close may send nothing (_2-Close.md), so the client stays on G2's list.
--  * tr:pjlink_wait() says what the bound exchange in flight waits for ("connecting", "greeting", "held" or nil),
--    for the queue's info line (A4).
--
-- Beside every human text (a result's msg, usable's why, health.detail) goes a
-- stable key from a closed list: result.reason on every result that is not
-- "replied" or "connected", usable's third value, health.reason. M.REASONS is
-- this module's list; projector/queue.lua documents the whole one.

local pjlink = require("projector.pjlink")
local k01 = require("projector.k01")
local health = require("projector.health")
local tcp_tx = require("common.tcp_tx")

local M = {}

local PJLINK_PORT, K01_PORT = 4352, 4660
local GREETING_MAX, REPLY_MAX, K01_MAX = 64, 256, 128
local WATCH_MARGIN_MS = 2000
local GREETING_SLOW_MS = 500   -- fallback for config.lua's
local CAP_MS, CAP_MARGIN_MS = 15000, 1000   -- CAP_MS: fallback for config.lua's PJLINK_CAP_MS (G2)
local UNLINED_MAX = 8   -- connections remembered as possibly open with nothing on them (G2); the oldest dropped
-- G1: the line that ends a connection given up before its greeting. A standard read, no digest, no effect.
local HARMLESS = pjlink.line("CLSS_Q")
M.HARMLESS = HARMLESS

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
		tx = ctx.tx, timers = {}, stopped = false, seen = false, at = {}, drains = {}, unlined = {},
	}, T)
	self.slow_ms = self.cfg.GREETING_SLOW_MS or GREETING_SLOW_MS
	self.cap_ms = tonumber(self.cfg.PJLINK_CAP_MS) or CAP_MS
	-- G1: PJLink runs on a tcp_tx of the transport's own, whose factory hands over each client (self.making), so a
	-- connection given up before its greeting can be lined, and tcp_tx gets that client through the watch (_watched).
	-- The factory: ctx.client, else ctx.tx's (common.tcp_tx keeps its ctx). Without one (a spec's double of tcp_tx),
	-- ctx.tx itself and no client.
	self.ptx = ctx.tx
	local base = ctx.client
	if type(base) ~= "function" and type(ctx.tx) == "table" and type(rawget(ctx.tx, "ctx")) == "table" then
		base = ctx.tx.ctx.client
	end
	if type(base) == "function" then
		self.ptx = tcp_tx.new({ now = ctx.now, timer = ctx.timer, log = self.log, config = self.cfg,
			collect = ctx.collect or (type(ctx.tx) == "table" and type(rawget(ctx.tx, "ctx")) == "table"
				and ctx.tx.ctx.collect) or nil,
			client = function()
				local c, req = base(), self.making
				if c == nil or req == nil then return c end
				req.client, req.watched = c, true
				return self:_watched(req, c)
			end })
		self.own_ptx = true
	end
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

function T:reached_at()
	self:_check_address()
	return self.reached
end

-- The bound host was there at `at`: a result of one that is no longer bound says nothing.
function T:_reached(req, at)
	if at and not req.at and req.host == self:_check_address() then self.reached = math.max(self.reached or at, at) end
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
		self.reached = nil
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
			-- H1 A1, A2 (#55, §12): a connect still pending is no hold, and neither is a connection greeted less than
			-- slow_ms after its OnConnect: the exchange is slow (a command with a second route goes beside it, AC3),
			-- blamed on nobody, and no own-connection check runs. Only a tx without a factory (a spec's double, which
			-- has no connect step) counts from the start.
			if self.own_ptx and not pj.connected_at then
				return false, string.format("PJLink: no connection yet after %d ms", now - pj.started), "pjlink_slow"
			end
			if pj.connected_at and now - pj.connected_at <= self.slow_ms then
				return false, string.format("PJLink: connected %d ms ago, no greeting yet", now - pj.connected_at),
					"pjlink_slow"
			end
			-- G2: unless a connection of the driver's own, open with nothing on it, may be what holds it: that one is
			-- lined and closed now, and the exchange in flight waits on, blamed on nobody
			if not pj.at and self:_own_check(pj.host, pj) then
				return false, "a PJLink connection of the driver's own may still have been open: closed", "in_flight"
			end
			return false, string.format("another system holds PJLink: no greeting in %d ms",
				now - (pj.connected_at or pj.started)), "pjlink_slow"
		end
	end
	return true
end

-- What the bound PJLink exchange in flight waits for, for the queue's log line (H1 A4): "connecting" (its connect
-- is still pending), "greeting" (connected less than slow_ms ago, its greeting not due yet), "held" (no greeting
-- slow_ms after OnConnect, or after the start without a factory) or nil (no exchange, or greeted).
function T:pjlink_wait()
	local pj = self.pj
	if self.stopped or not pj or not pj.started or pj.greeted or pj.ended then return nil end
	if self.own_ptx and not pj.connected_at then return "connecting" end
	if pj.connected_at and self:_now() - pj.connected_at <= self.slow_ms then return "greeting" end
	return "held"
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
	-- an exchange that ended without its reply shows the host at its connect only: it may have left since (#94)
	if r.outcome == "replied" then self:_reached(req, self:_now()) else self:_reached(req, req.connected_at) end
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
	self:_drain_close(host, "a new exchange")   -- G2: one client per host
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
	self:_drain_close(host, "a new exchange")   -- G2: one client per host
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
	req.line, req.cmd, req.opts = line, pjlink.command(line), opts
	local reply_ms = tonumber(opts.reply_ms) or (req.cmd == "RCNC" and cfg.KEY_REPLY_MS or cfg.REPLY_MS)
	local connect_ms, greeting_ms = cfg.CONNECT_MS, cfg.GREETING_MS
	-- G2's hard cap on the connection, from its start (_cap), which lines a drain still unlined before it closes it.
	-- tcp_tx's own greeting deadline counts from OnConnect and is set past the cap: a backstop that never comes first
	local cap = math.max(self.cap_ms, connect_ms + greeting_ms + reply_ms + CAP_MARGIN_MS)
	local spec = {
		host = host, port = PJLINK_PORT, connect_ms = connect_ms, nodelay = true,
		greeting = { ms = cap + CAP_MARGIN_MS, max = GREETING_MAX,
			on_line = function(raw) return self:_greeted(req, raw) end },
		reply = { ms = reply_ms, max = REPLY_MAX },
	}
	req.started = self:_now()
	self:_watch(req, connect_ms + greeting_ms + reply_ms)
	-- G1: the greeting is given up here, not by tcp_tx's deadline (which would close the socket with nothing on it),
	-- GREETING_MS after OnConnect (_sock_connected arms it). A double of tcp_tx has no connect step: from the start.
	if not self.own_ptx then self:_arm_give_up(req) end
	req.capt = self:_after(cap, function()
		req.capt = nil
		self:_cap(req)
	end)
	self.making = req
	local okx, run = pcall(self.ptx.exchange, self.ptx, spec, function(r) self:_pj_done(req, r) end)
	self.making = nil
	if not okx then
		self:_pj_end_timers(req)
		self:_pj_free(req)
		return self:_refuse(req, "error", "tcp_tx: " .. tostring(run))
	end
	req.run = run
end

function T:_pj_free(req)
	if self.pj == req then self.pj = nil end
	if req.at and self.at[req.host] == req then self.at[req.host] = nil end
end

function T:_pj_end_timers(req)
	self:_cancel(req.give_up)
	self:_cancel(req.capt)
	req.give_up, req.capt = nil, nil
end

-- G1: the give-up of a greeting that has not come, GREETING_MS from now.
function T:_arm_give_up(req)
	req.give_up = self:_after(self.cfg.GREETING_MS, function()
		req.give_up = nil
		self:_give_up(req)
	end)
end

-- G1, G2: the client one PJLink connection (req) runs on, as tcp_tx gets it. Every call goes to the controller's own
-- client (`real`, whose methods tcp_tx names as it always did); the transport watches four of them, API
-- 14_lua_tcp_client: OnConnect (_6-OnConnect.md), from which the greeting's give-up counts; OnError (_8-OnError.md)
-- and OnDisconnect (_7-OnDisconnect.md), after which the socket is Director's to end; and Close (_2-Close.md), which
-- every Close of the connection goes through, whoever asks for it: an established connection with no line of the
-- driver's on it gets the harmless read first (_line), one that carries a line is closed with flush (Close(false)
-- drops a write still queued, as a Write of the same turn is), and one closed with nothing on it is remembered (G2's
-- list). A note runs before tcp_tx's own callback, under pcall.
function T:_watched(req, real)
	local w = {}
	local function watch(name, note)
		w[name] = function(_, fn)
			-- tcp_tx letting the client go (#110): its no-op as is, so nothing of this request stays reachable from the
			-- controller's client and both can be collected
			if fn == tcp_tx.NOP then
				real[name](real, fn)
				return w
			end
			real[name](real, function(...)
				local ok, err = pcall(note, req)
				if not ok then self.log.error("transport: a PJLink %s note failed: %s", name, tostring(err)) end
				return fn(...)
			end)
			return w   -- each setter returns a reference to the client itself
		end
	end
	watch("OnConnect", function(r) self:_sock_connected(r) end)
	watch("OnError", function(r) self:_sock_ended(r) end)
	watch("OnDisconnect", function(r) self:_sock_ended(r) end)
	function w.Close(_, flush)
		local okl, lerr = pcall(self._line, self, req)
		if not okl then self.log.error("transport: a PJLink line before Close failed: %s", tostring(lerr)) end
		local ok, err = pcall(real.Close, real, flush == true or req.lined == true or req.handed == true)
		local okn, nerr = pcall(self._sock_closed, self, req)
		if not okn then self.log.error("transport: a PJLink Close note failed: %s", tostring(nerr)) end
		if not ok then error(err, 0) end
		return err
	end
	return setmetatable(w, { __index = function(_, key)
		local v = real[key]
		if type(v) ~= "function" then return v end
		return function(me, ...)
			if me == w then me = real end
			return v(me, ...)
		end
	end })
end

-- OnConnect: the greeting's give-up starts now (G1). Not for a run that is over, or closed while it connected.
function T:_sock_connected(req)
	req.connected_at = self:_now()
	if req.closed and not self.stopped then return self:_late_connect(req) end
	if self.stopped or req.ended or req.tx_done or req.closed or req.sock_ended or req.give_up then return end
	self:_arm_give_up(req)
end

-- H1 C (#55, §12): OnConnect for a client the driver already closed, a connect cancelled at its deadline whose
-- connect the controller did not stop (K14 may show it on OS 3.4.3). The socket may be established and carry nothing
-- of the driver's: it gets one try of the harmless read and a Close with flush at once, without waiting for the next
-- busy. The try proves nothing: once a client is closed no data can be written on it (_2-Close.md documents no error
-- for it, and the fake drops such a write silently), so a Write that returns may have sent nothing. The client stays
-- on G2's list (connected_at is set, so the next check warns, A3) until Director ends its socket; late_lined only
-- stops a second try. Not one that carries a line already, that Director ended, or that ended its session itself.
-- The controller's own client (req.client), not the watch: this Close is listed nowhere. Write: API
-- 14_lua_tcp_client/_1-Overview.md (its example); Close: _2-Close.md.
function T:_late_connect(req)
	if req.sock_ended or req.lined or req.handed or req.peer_done or req.late_lined then return end
	local c = req.client
	if c == nil or pjlink.allowed(HARMLESS) == nil then return end   -- the last check before Write (V23)
	req.late_lined = true
	self:_unlined_add(req)
	local ok, err = pcall(c.Write, c, HARMLESS)
	if ok then
		self.log.warn("transport: PJLink at %s: a connect cancelled at its deadline completed after all; tried a "
			.. "harmless read; kept on G2's list", tostring(req.host))
	else
		self.log.warn("transport: PJLink at %s: a connect cancelled at its deadline completed after all; the harmless "
			.. "read could not be written (%s), closed it again; kept on G2's list", tostring(req.host), tostring(err))
	end
	pcall(c.Close, c, true)
end

-- OnError or OnDisconnect: the socket ended on Director's side (a failed or cancelled connect, a reset, the
-- projector's close). tcp_tx reports it; the give-up stops, and a cancel Director has now confirmed leaves G2's list.
function T:_sock_ended(req)
	req.sock_ended = true
	self:_cancel(req.give_up)
	req.give_up = nil
	if req.listed then self:_unlist(req) end
end

-- Close (G2): a connection closed with nothing on it (no line of the caller's, no harmless read) whose socket
-- Director had not ended goes on G2's list, whether its Close returned or raised; a connect cancelled at its deadline
-- leaves the list again at the OnError that confirms the cancel (_2-Close.md). A greeting of PJLINK ERRA ended its
-- session itself.
function T:_sock_closed(req)
	req.closed = true
	if self.stopped or req.sock_ended or req.handed or req.lined or req.peer_done then return end
	self:_unlined_add(req)
	self.log.debug("transport: PJLink at %s: closed with nothing on it (%s); kept on G2's list", tostring(req.host),
		req.greeted and "greeted" or (req.connected_at and "not greeted" or "a connect cancelled"))
end

-- G1: write the harmless read on a connection whose own line will never go (its greeting given up, or a Close on its
-- way), so the projector's thread ends it itself whenever it reaches it. Only on the client tcp_tx made for it, only
-- while it is established (OnConnect seen; not ended by Director, not closed: no Write after Close, _2-Close.md, and
-- none on a connect still pending), never after a PJLINK ERRA greeting (nothing waits for a line there); once.
function T:_line(req)
	if req.lined or req.handed then return true end
	local c = req.client
	if c == nil or not req.connected_at or req.sock_ended or req.closed or req.peer_done then return false end
	if pjlink.allowed(HARMLESS) == nil then return false end   -- the last check before Write (V23)
	local ok, err = pcall(c.Write, c, HARMLESS)   -- Write: API 14_lua_tcp_client/_1-Overview.md (its example)
	if not ok then
		-- one warn a connection; the next tries (the late greeting, the cap, the Close) log at debug
		local say = req.line_failed and self.log.debug or self.log.warn
		req.line_failed = true
		say("transport: PJLink at %s: the harmless read could not be written: %s", tostring(req.host), tostring(err))
		return false
	end
	req.lined = true
	self.log.debug("transport: PJLink at %s: the connection carries %s (%d ms after its start)", tostring(req.host),
		show(HARMLESS), self:_now() - (req.started or self:_now()))
	return true
end

-- The greeting did not come in time (G1): the caller hears "busy" now, as tcp_tx's deadline said before; the
-- connection is lined and drains (one per host, the slot is free). The give-up is armed at OnConnect (a double's at
-- the start) and stopped by the greeting and by any end of the socket, so the connection is open and un-greeted.
function T:_give_up(req)
	if self.stopped or req.ended or req.greeted or req.tx_done or req.sock_ended or req.closed then return end
	req.gave_up, req.over = true, true
	self:_line(req)
	-- G2: a connection of the driver's own, open with nothing on it, may be what holds the thread: one more try
	if not req.retried and self:_own_check(req.host, req) then return self:_retry(req) end
	self:_pj_free(req)
	self.drains[req.host], req.draining = req, true
	self:_deliver(req, { outcome = "busy", written = false,
		t = { greeting = self:_now() - (req.connected_at or req.started) } }, true)
end

-- A greeting that ends the exchange with the caller's line unsent (G2): the connection still carries one line, the
-- harmless read (no digest, so nothing of the password goes anywhere; AF21's own read, allowed to any host), so the
-- projector's thread answers it and closes the connection itself, whatever the controller's Close does (FW 08 R2.1:
-- a thread whose connection sends nothing waits for ever, password or not; with a password set, a line without the
-- digest draws PJLINK ERRA, then the close). The caller hears the verdict at once (from a timer: never inside a socket
-- callback); the connection drains, as one given up at its greeting does. Inside OnRead. Also a greeting at an address
-- the binding has left (outcome "cancelled", AF8): nothing of the caller's goes there, the harmless read does.
function T:_decline(req, outcome, msg)
	req.decided, req.decided_msg = outcome, msg
	if pjlink.allowed(HARMLESS) == nil then return nil, outcome end   -- the last check before Write (V23)
	req.lined, req.over = true, true
	self:_cancel(req.give_up)
	req.give_up = nil
	self:_pj_free(req)
	self.drains[req.host], req.draining = req, true
	self.log.debug("transport: PJLink at %s: %s at the greeting; the connection carries %s and drains",
		tostring(req.host), outcome, show(HARMLESS))
	self:_later(req, { outcome = outcome, written = false, msg = msg,
		t = { greeting = self:_now() - (req.connected_at or req.started) } }, true)
	return HARMLESS
end

-- A drain's end: its greeting came (and was answered, or the connection closed in that callback), its harmless read
-- was answered, tcp_tx's deadline (the cap), or it was closed. Without the watch (a double), one that never carried a
-- line and was never greeted may still be open (G2's list); with it, the watched Close decides.
function T:_drained(req, r)
	if self.drains[req.host] == req then self.drains[req.host] = nil end
	req.draining = false
	if req.drain_over then return end   -- closed by the transport, then tcp_tx's answer to that close
	req.drain_over = true
	if not req.watched and not req.lined and not req.greeted and type(r) == "table" and not r.greeting then
		self:_unlined_add(req)
	end
	self.log.debug("transport: PJLink at %s: the connection given up at its greeting ended (%s)", tostring(req.host),
		type(r) == "table" and tostring(r.outcome) or "closed")
end

-- Close the draining connection to `host`, if any, before another (G2: one client per host). It is lined first
-- when it can be (a spec's double cannot), and the watch closes it with flush, so a line written just now goes before
-- the Close: then its Close is a courtesy, not what ends it on the projector.
function T:_drain_close(host, why)
	local d = self.drains[host]
	if not d then return end
	self:_line(d)
	self:_pj_end_timers(d)
	if d.run and d.run.cancel then pcall(d.run.cancel, d.run, why) end
	-- tcp_tx answers the cancel from a timer: the drain is over for the transport now
	if self.drains[host] == d then self:_drained(d, { outcome = "cancelled" }) end
end

-- The hard cap (G2): whatever is still open of this request's connection ends now, lined first (here, and again in
-- the watch's Close) and closed with flush. A connection in its normal exchange never gets here (the cap is longer
-- than the exchange, and the watchdog comes first).
function T:_cap(req)
	if req.tx_done then return end
	if self.drains[req.host] == req then return self:_drain_close(req.host, "the hard cap") end
	self:_line(req)
	if req.run and req.run.cancel then pcall(req.run.cancel, req.run, "the hard cap") end
end

-- G2's list: connections of the driver's own closed with nothing on them (see the header), any of which the
-- controller may have kept open. Once each; the oldest goes past UNLINED_MAX.
function T:_unlined_add(req)
	if req.listed then return end
	req.listed = true
	local list = self.unlined
	list[#list + 1] = { host = req.host, at = req.started or self:_now(), client = req.client, req = req }
	if #list > UNLINED_MAX then table.remove(list, 1).req.listed = nil end
end

function T:_unlist(req)
	req.listed = nil
	for i = #self.unlined, 1, -1 do
		if self.unlined[i].req == req then table.remove(self.unlined, i) end
	end
end

-- G2's check before a busy, refused or "another system" verdict about `host`: any connection of the driver's own
-- that may still be open with nothing on it is closed again, with one warn. Nothing is written on it: it is closed
-- already, and once a client is closed no data can be written on it (API 14_lua_tcp_client/_2-Close.md); a second
-- Close is the only call left (the SDK says nothing of what it does), a no-op on a socket that is gone. True when
-- there was one: the caller retries once instead of blaming another system.
function T:_own_check(host, except)
	local found, oldest, established = 0, nil, false
	-- a drain with nothing on it (a tx without a factory) is closed first, and so listed below
	local d = self.drains[host]
	if d and d ~= except and not d.lined then self:_drain_close(host, "G2: closed before a verdict") end
	for i = #self.unlined, 1, -1 do
		local u = self.unlined[i]
		if u.host == host then
			table.remove(self.unlined, i)
			u.req.listed = nil
			found = found + 1
			if u.req.connected_at then established = true end
			oldest = math.min(oldest or u.at, u.at)
			local c = u.client   -- the controller's own client, not the watch: this Close is listed nowhere
			if c ~= nil then pcall(c.Close, c, true) end   -- API 14_lua_tcp_client/_2-Close.md
		end
	end
	if found == 0 then return false end
	-- H1 A3 (#55, §12): at warn only when one of them had been established (OnConnect seen, a cancelled connect that
	-- connected late included); connects cancelled before they connected alone log the same text at debug
	local say = established and self.log.warn or self.log.debug
	say("transport: PJLink at %s: %d connection(s) of the driver's own may still have been open with "
		.. "nothing sent (the oldest from %d s ago); closed again, trying once more before blaming another system",
		tostring(host), found, math.floor((self:_now() - oldest) / 1000))
	return true
end

-- G2's one retry: this connection ends now (lined; the watch closes it with flush, so the line written in this same
-- turn goes before the Close), and the request starts again on a new one, in its slot.
function T:_retry(req)
	local again = { server = req.server, op = req.op, done = req.done, host = req.host, what = req.what, at = req.at,
		retried = true }
	req.ended = true   -- silently: `again` carries its done
	self:_cancel(req.watch)
	self:_pj_end_timers(req)
	self:_pj_free(req)
	if req.run and req.run.cancel and not req.tx_done then
		pcall(req.run.cancel, req.run, "G2: retried on a new connection")
	end
	if again.at then self.at[again.host] = again else self.pj = again end
	self:_pj_start(again, again.host, req.line, req.opts or {})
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
	if self.stopped then return nil, "cancelled" end
	if req.greeted then return nil, "a second greeting" end
	if req.gave_up then return self:_greeted_late(req) end
	if req.ended then return nil, "cancelled" end
	req.greeted = true
	self:_cancel(req.give_up)
	req.give_up = nil
	-- the binding moved while this exchange waited for its greeting: nothing of the caller's goes to an address the
	-- driver has left (it may be another device now), its line and any digest alike, whatever the greeting says (AF8,
	-- AF21); the connection carries the harmless read, a standard read AF21 lets go to any host, so the server there
	-- answers and closes it, and none is closed with nothing on it (G2)
	if not req.at then
		local live = self.ctx.address and self.ctx.address() or nil
		if live == "" then live = nil end
		if live ~= req.host then
			return self:_decline(req, "cancelled", "the address moved while the exchange waited")
		end
	end
	-- G2: every other greeting that ends the exchange with the caller's line unsent gets the harmless read (_decline)
	local ok, g = pcall(pjlink.greeting, raw)
	if not ok or type(g) ~= "table" then return self:_decline(req, "not_pjlink") end
	if g.erra then
		-- the server refused the session itself (03 §3.2): nothing waits for a line on it
		req.decided, req.peer_done = "auth_rejected", true
		return nil, "auth_rejected"
	end
	local bytes = req.line
	if g.auth then
		-- a host that is not the bound address is never answered (AF21); the bound address only while
		-- it is verified: no digest of the stored password goes to a host that may be a forgery
		if req.at then return self:_decline(req, "auth_required") end
		if not self:_verified() then return self:_decline(req, "unverified") end
		local pw = self.ctx.password and self.ctx.password() or nil
		if type(pw) ~= "string" or pw == "" then return self:_decline(req, "auth_required") end
		-- nil for a bad seed, no md5 or a bad digest: no digest is sent
		local okp, prefix = pcall(pjlink.auth_prefix, g.seed, pw, self.ctx.md5)
		if not okp or type(prefix) ~= "string" then return self:_decline(req, "auth_required") end
		bytes = prefix .. req.line
	end
	-- the last check before Write: only a line the codec builds goes out
	if pjlink.allowed(req.line) == nil then return self:_decline(req, "error") end
	req.handed = true
	return bytes
end

-- The greeting of a connection already given up (G1): the caller has had "busy". Its own line never goes. Lined
-- already: nothing more (one line per connection), and tcp_tx closes it in this callback while the projector answers
-- the harmless read and closes its side. Not lined (no client to write on, or its write raised): the harmless read
-- goes now, its reply is read and the projector closes the connection; at an address the binding has left as well
-- (AF8: nothing of the caller's goes there; the harmless read is AF21's, allowed to any host).
function T:_greeted_late(req)
	req.greeted = true
	if req.lined then return nil, "drained" end
	if pjlink.allowed(HARMLESS) == nil then return nil, "error" end   -- the last check before Write (V23)
	req.lined = true
	self.log.debug("transport: PJLink at %s: a late greeting gets %s", tostring(req.host), show(HARMLESS))
	return HARMLESS
end

function T:_pj_done(req, r)
	req.tx_done = true
	self:_pj_end_timers(req)
	if req.over then return self:_drained(req, r) end
	if self.stopped or req.ended then return end
	r = type(r) == "table" and r or {}
	-- G2: before a refused (or tcp_tx's own busy) verdict, a connection of the driver's own with nothing on it may be
	-- the cause: once, the request starts again on a new connection
	if (r.outcome == "refused" or r.outcome == "busy" or r.outcome == "greeting_timeout") and not req.retried
		and not req.decided and self:_own_check(req.host, req) then
		return self:_retry(req)
	end
	self:_pj_free(req)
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
		self:_reached(req, self:_now())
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
	local pj, lk, at, drains = self.pj, self.lk, self.at, self.drains
	self.pj, self.k, self.lk, self.at, self.drains = nil, nil, nil, {}, {}
	if pj and pj.run and pj.run.cancel then pcall(pj.run.cancel, pj.run, "stopped") end
	for _, req in pairs(at) do
		if req.run and req.run.cancel then pcall(req.run.cancel, req.run, "stopped") end
	end
	-- a draining connection is lined already (G1): its Close is the last thing the driver does with it
	for _, req in pairs(drains) do
		if req.run and req.run.cancel then pcall(req.run.cancel, req.run, "stopped") end
	end
	if lk and lk.link and lk.link.close then pcall(lk.link.close, lk.link, "stopped") end
	if self.own_ptx then pcall(self.ptx.stop, self.ptx) end
end

return M
