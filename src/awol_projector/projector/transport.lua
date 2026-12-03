-- projector/transport.lua: one PJLink exchange per call on TCP 4352, one frame
-- per call on the kept TCP 4660 link, and the health of each server
-- (docs/v1-design.md §4.6, §5.1, §5.3, §6.2).
--
--   local tr = transport.new(ctx)
--   -- ctx: now, timer, log, config, tx (a common.tcp_tx), address = fn() -> host | nil,
--   --      password = fn() -> text, md5 = fn(text) -> hex, on_health = fn(server, health, why)
--   tr:pjlink(line, opts, done)   opts = { reply_ms, op }; done(result) once
--   tr:k01(id, opts, done)        opts = { reply_ms, op }; opens the link if needed, sends one frame
--   tr:probe(done)                opens the 4660 link if it is not open: "connected" or a failure
--   tr:k01_close(why)             the projector went off, the address changed, or stop
--   tr:health(server) -> { state, since, rest_until, detail, reason, last }
--   tr:usable(server, op) -> true | false, why, reason
--   tr:password_changed()  tr:stop()
--   transport.evidence(result) -> "answer" | "up" | "refused" | "silent" | "none"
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
-- Beside every human text (a result's msg, usable's why, health.detail) goes a
-- stable key from a closed list: result.reason on every result that is not
-- "replied" or "connected", usable's third value, health.reason. M.REASONS is
-- this module's list; projector/queue.lua documents the whole one.

local pjlink = require("projector.pjlink")
local k01 = require("projector.k01")

local M = {}

local PJLINK_PORT, K01_PORT = 4352, 4660
local GREETING_MAX, REPLY_MAX, K01_MAX = 64, 256, 128
local WATCH_MARGIN_MS = 2000
-- Fallbacks for config.lua's K01_MUTE_SPAN_MS and K01_MUTE_RETRY_MS: "K01_MUTE_LIMIT
-- no_reply ... a minute apart" (§6.2), and how often a mute 4660 port gets one
-- more frame, without which mute could never end.
local MUTE_SPAN_MS, MUTE_RETRY_MS = 60000, 60000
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

-- The reason key of each health state, and of each outcome that is not a
-- success (an explicit key given with a refusal wins).
local STATE_REASON = {
	unknown = "not_contacted", ok = "answered", busy = "pjlink_held", resting = "pjlink_held", off = "pjlink_off",
	auth_required = "pjlink_password_required", auth_rejected = "pjlink_password_rejected", not_pjlink = "not_pjlink",
	refused = "refused", silent = "unreachable", mute = "k01_mute",
}
local OUTCOME_REASON = {
	busy = "pjlink_held", resting = "pjlink_held", auth_required = "pjlink_password_required",
	auth_rejected = "pjlink_password_rejected", not_pjlink = "not_pjlink", refused = "refused",
	connect_timeout = "unreachable", unreachable = "unreachable", no_reply = "no_reply", reply_timeout = "no_reply",
	reply_closed = "no_reply", greeting_closed = "closed", overflow = "bad_reply", cancelled = "cancelled",
	error = "error", unusable = "error",
}
M.REASONS = { address_unset = true, in_flight = true, never_send = true, no_result = true, stopped = true,
	pjlink_slow = true }
for _, map in ipairs({ STATE_REASON, OUTCOME_REASON }) do
	for _, key in pairs(map) do M.REASONS[key] = true end
end
local STATE_WHY = {
	auth_required = "the projector asks for a PJLink password and none is set",
	auth_rejected = "the projector rejected the PJLink password",
	not_pjlink = "the address answers port 4352, but not as PJLink",
}

local T = {}
T.__index = T

local function fresh(now)
	return { state = "unknown", since = now, text = "not contacted yet", key = STATE_REASON.unknown, busy = 0,
		noreply = 0 }
end

local function show(line)
	return (tostring(line):gsub("[\r\n]", ""))
end

local function detail_of(r)
	return r.msg and (tostring(r.outcome) .. ": " .. tostring(r.msg)) or tostring(r.outcome)
end

-- One PJLink line the codec builds, alone: "%1NAME ?" + CR, nothing after it,
-- no second line (V5, V23).
local function valid_line(line)
	return type(line) == "string" and pjlink.allowed(line) ~= nil and line:sub(-1) == "\r"
		and line:sub(1, -2):find("[\r\n]") == nil
end

function M.new(ctx)
	assert(type(ctx) == "table" and type(ctx.now) == "function" and type(ctx.timer) == "function" and ctx.tx,
		"transport.new: ctx needs now, timer and tx")
	local self = setmetatable({
		ctx = ctx, cfg = ctx.config or require("projector.config"), log = ctx.log or require("common.log"),
		tx = ctx.tx, timers = {}, stopped = false, seen = false,
	}, T)
	self.mute_span = self.cfg.K01_MUTE_SPAN_MS or MUTE_SPAN_MS
	self.mute_retry = self.cfg.K01_MUTE_RETRY_MS or MUTE_RETRY_MS
	self.slow_ms = self.cfg.GREETING_SLOW_MS or GREETING_SLOW_MS
	self.hs = { pjlink = fresh(ctx.now()), k01 = fresh(ctx.now()) }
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

-- Health -------------------------------------------------------------------

function T:_copy(server)
	local h = self.hs[server]
	return { state = h.state, since = h.since, rest_until = h.rest_until, detail = h.text, reason = h.key,
		last = h.last }
end

function T:health(server)
	if not self.hs[server] then return nil end
	if not self.stopped then
		self:_check_address()
		self:_lazy()
	end
	return self:_copy(server)
end

function T:_set(server, state, why)
	local h = self.hs[server]
	if h.state == state then
		if why then h.text = why end
		return
	end
	h.state, h.since, h.text, h.key = state, self:_now(), why or state, STATE_REASON[state] or "error"
	if state ~= "resting" then h.rest_until = nil end
	self.log.info("transport: %s %s (%s)", NAMES[server], state, tostring(why))
	local cb = self.ctx.on_health
	if type(cb) == "function" then
		local ok, err = pcall(cb, server, self:_copy(server), why)
		if not ok then self.log.error("transport: on_health failed: %s", tostring(err)) end
	end
end

-- The rest's end, when its timer has not run yet (same millisecond).
function T:_lazy()
	local h = self.hs.pjlink
	if h.state == "resting" and h.rest_until and self:_now() >= h.rest_until then self:_rest_over() end
end

function T:_rest()
	local h, cfg = self.hs.pjlink, self.cfg
	local ms = h.rest_ms or cfg.PJLINK_REST_MS
	h.rest_ms = math.min(ms * 2, cfg.PJLINK_REST_MAX_MS)
	h.busy = 0
	h.rest_until = self:_now() + ms
	self:_cancel(self.rest_timer)
	self.rest_timer = self:_after(ms, function()
		self.rest_timer = nil
		self:_rest_over()
	end)
	self:_set("pjlink", "resting",
		string.format("another system holds PJLink (no greeting); resting %d s", math.floor(ms / 1000)))
end

function T:_rest_over()
	local h = self.hs.pjlink
	if h.state ~= "resting" then return end
	self:_cancel(self.rest_timer)
	self.rest_timer = nil
	-- one try: one more busy starts the next, longer rest (§6.2)
	h.busy = self.cfg.PJLINK_BUSY_LIMIT - 1
	self:_set("pjlink", "busy", "rest over: one try")
end

function T:_k01_answering(since)
	return (self.k01_up_at ~= nil and self.k01_up_at >= since) or (self.lk ~= nil and self.lk.open == true)
end

function T:_note_pjlink(r)
	local h, cfg, now, o = self.hs.pjlink, self.cfg, self:_now(), r.outcome
	h.last = detail_of(r)
	if o ~= "refused" then h.refused_since = nil end
	if o == "replied" then
		h.busy, h.rest_ms = 0, nil
		self:_set("pjlink", "ok", "answered")
	elseif o == "busy" then
		h.busy = (h.state == "busy") and (h.busy + 1) or 1
		if h.busy >= cfg.PJLINK_BUSY_LIMIT then return self:_rest() end
		self:_set("pjlink", "busy", "no greeting: another system holds PJLink")
	elseif o == "refused" then
		h.refused_since = h.refused_since or now
		if h.state == "off" then return end
		if now - h.refused_since >= cfg.BOOT_WINDOW_MS and self:_k01_answering(h.refused_since) then
			h.retry_at = now + cfg.PJLINK_OFF_RETRY_MS
			return self:_set("pjlink", "off", "PJLink refuses while the 4660 port answers (switched off in the menu?)")
		end
		self:_set("pjlink", "refused", "connection refused")
	elseif o == "connect_timeout" or o == "unreachable" then
		if h.state ~= "off" then self:_set("pjlink", "silent", "no answer to a connect") end
	elseif STATE_WHY[o] then
		self:_set("pjlink", o, STATE_WHY[o])
	end
	if h.state ~= "busy" then h.busy = 0 end
end

function T:_note_k01(r)
	local h, cfg, now, o = self.hs.k01, self.cfg, self:_now(), r.outcome
	h.last = detail_of(r)
	if o == "replied" then
		h.noreply, h.first = 0, nil
		self.k01_up_at = now
		self:_set("k01", "ok", "answered")
	elseif o == "connected" then
		self.k01_up_at = now
	elseif o == "no_reply" then
		h.noreply = h.noreply + 1
		h.first = h.first or now
		if h.noreply >= cfg.K01_MUTE_LIMIT and now - h.first >= self.mute_span then
			h.retry_at = now + self.mute_retry
			self:_set("k01", "mute", string.format("no reply to %d frames in a row", h.noreply))
		end
	elseif o == "refused" or o == "connect_timeout" or o == "unreachable" then
		h.noreply, h.first = 0, nil
		self:_set("k01", o == "refused" and "refused" or "silent",
			o == "refused" and "connection refused" or "no answer to a connect")
	end
end

function T:_reset_health(why)
	self:_cancel(self.rest_timer)
	self.rest_timer = nil
	self.k01_up_at = nil
	for _, server in ipairs({ "pjlink", "k01" }) do
		local h = self.hs[server]
		h.busy, h.noreply, h.first, h.rest_ms, h.refused_since, h.retry_at, h.last = 0, 0, nil, nil, nil, nil, nil
		self:_set(server, "unknown", why)
	end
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
		self:_reset_health("address changed")
	end
	return host
end

function T:usable(server, op)
	if self.stopped then return false, "stopped", "stopped" end
	if not self:_check_address() then return false, "no address", "address_unset" end
	local h, now = self.hs[server], self:_now()
	if not h then return false, "no such server: " .. tostring(server), "error" end
	if server == "pjlink" then
		self:_lazy()
		local s = h.state
		if s == "resting" or STATE_WHY[s] or (s == "off" and now < (h.retry_at or 0)) then return false, h.text, h.key end
		-- our own exchange still waits for its greeting: another client holds the thread
		local pj = self.pj
		if pj and pj.started and not pj.greeted and now - pj.started > self.slow_ms then
			return false, string.format("another system holds PJLink: no greeting in %d ms", now - pj.started),
				"pjlink_slow"
		end
	elseif h.state == "mute" and op ~= "probe" and now < (h.retry_at or 0) then
		return false, h.text, h.key
	end
	return true
end

function T:password_changed()
	if self.stopped then return end
	local s = self.hs.pjlink.state
	if s == "auth_required" or s == "auth_rejected" then self:_set("pjlink", "unknown", "the PJLink password changed") end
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
	}
	if r.outcome ~= "replied" and r.outcome ~= "connected" then
		r.reason = f.reason or OUTCOME_REASON[r.outcome] or "error"
	end
	if note and req.host == self.host then
		if req.server == "pjlink" then self:_note_pjlink(r) else self:_note_k01(r) end
	end
	self.log.debug("transport: %s %s -> %s%s%s", NAMES[req.server], req.what or tostring(req.op), r.outcome,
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
			if self.pj == req then self.pj = nil end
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
	local ok, why, reason = self:usable("pjlink", opts.op)
	if not ok then
		return self:_refuse(req, self.hs.pjlink.state == "resting" and "resting" or "unusable", why, reason)
	end
	local cfg, h = self.cfg, self.hs.pjlink
	if h.state == "off" then h.retry_at = self:_now() + cfg.PJLINK_OFF_RETRY_MS end
	req.line, req.cmd = line, pjlink.command(line)
	local reply_ms = tonumber(opts.reply_ms) or (req.cmd == "RCNC" and cfg.KEY_REPLY_MS or cfg.REPLY_MS)
	local spec = {
		host = host, port = PJLINK_PORT, connect_ms = cfg.CONNECT_MS, nodelay = true,
		greeting = { ms = cfg.GREETING_MS, max = GREETING_MAX, on_line = function(raw) return self:_greeted(req, raw) end },
		reply = { ms = reply_ms, max = REPLY_MAX },
	}
	self.pj, req.started = req, self:_now()
	self:_watch(req, cfg.CONNECT_MS + cfg.GREETING_MS + reply_ms)
	local okx, run = pcall(self.tx.exchange, self.tx, spec, function(r) self:_pj_done(req, r) end)
	if not okx then
		if self.pj == req then self.pj = nil end
		return self:_refuse(req, "error", "tcp_tx: " .. tostring(run))
	end
	req.run = run
end

-- Inside OnRead: the greeting decides, and the line goes out in this callback.
function T:_greeted(req, raw)
	if self.stopped or req.ended then return nil, "cancelled" end
	if req.greeted then return nil, "a second greeting" end
	req.greeted = true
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
	if self.pj == req then self.pj = nil end
	r = type(r) == "table" and r or {}
	local f = { written = r.written == true or req.handed == true, at = r.at, t = r.t, code = r.code, msg = r.msg }
	local o = r.outcome
	if req.decided and not req.handed then
		o = req.decided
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
		self.k01_up_at = self:_now()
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
	req.what = tostring(id)
	if not host then return self:_refuse(req, "unusable", "no address", "address_unset") end
	if self.k then return self:_refuse(req, "unusable", "a 4660 exchange is in flight", "in_flight") end
	local ok, why, reason = self:usable("k01", opts.op)
	if not ok then return self:_refuse(req, "unusable", why, reason) end
	local okf, frame, fwhy = pcall(k01.frame, id)
	if not okf or type(frame) ~= "string" or k01.allowed(frame) == nil then
		return self:_refuse(req, "error", "no 4660 frame " .. tostring(id) .. ": " .. tostring(okf and fwhy or frame),
			"never_send")
	end
	local cfg, h = self.cfg, self.hs.k01
	local row = type(k01.ROWS) == "table" and k01.ROWS[id] or nil
	local reply_ms = tonumber(opts.reply_ms)
		or ((type(row) == "table" and row.kind == "key") and cfg.KEY_REPLY_MS or cfg.K01_REPLY_MS)
	if h.state == "mute" then h.retry_at = self:_now() + self.mute_retry end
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
	local pj, lk = self.pj, self.lk
	self.pj, self.k, self.lk = nil, nil, nil
	if pj and pj.run and pj.run.cancel then pcall(pj.run.cancel, pj.run, "stopped") end
	if lk and lk.link and lk.link.close then pcall(lk.link.close, lk.link, "stopped") end
end

return M
