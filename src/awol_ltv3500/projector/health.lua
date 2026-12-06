-- projector/health.lua: the health of the two control servers, the table of
-- docs/v1-design.md §6.2 and the rules by which each outcome moves it. Cut out
-- of projector/transport.lua (the seam of V61); transport.lua decides what
-- happened to an exchange, this object decides what that says about the server.
--
--   local hl = health.new(ctx)
--   -- ctx: now, timer, log, config, on_health = fn(server, health, why),
--   --      link_open = fn() -> bool (the kept 4660 link is open)
--   hl:copy(server) -> { state, since, rest_until, detail, reason, last, audio_noreply, rests } | nil
--   hl:has(server) -> bool   hl:state(server) -> state | nil
--   hl:note(server, result, opts)   -- one outcome of that server's exchange (§6.2); opts.audio: the
--                             -- frame is a volume step or the mute key (ARA4, below)
--   hl:gate(server, op) -> true | false, why, reason   -- may a call go to it now
--   hl:before_send(server)    -- an "off" PJLink or a "mute" 4660 that lets one call through
--   hl:lazy()                 -- a rest whose timer has not run yet (same millisecond)
--   hl:k01_up()               -- a 4660 connect succeeded
--   hl:reset(why)             -- the address changed: both servers unknown
--   hl:host_gate(host) -> true | false, why, reason   -- may tr:pjlink_at call that host (the busy rests)
--   hl:host_note(host, result)
--   hl:host_info(host) -> { state = "busy" | "resting", busy, rest_until } | nil   -- nil: no busy run, no rest
--   hl:password_changed()     hl:stop()
--   health.AUDIO_FRAMES       -- { vol_up, vol_down, mute_key = true }: the frame ids counted apart (ARA4)
--   health.is_audio(id) -> bool
--
-- Amended 2026-12-03 (V46, V53). Two additions, neither of which touches the table of the bound address:
--  * The no_reply of the new 4660 frames (volume steps, the mute key) is counted apart, as audio_noreply
--    on the 4660 copy: it never feeds K01_MUTE_LIMIT while K01_AUDIO_COUNTS_TOWARD_MUTE is false (ARA4),
--    because their acknowledgements are FW-only until H30 and H31 have recorded them. An answer to such
--    a frame is an answer like any other, and ends audio_noreply's run.
--  * A host that is not the bound address (a candidate being verified, tr:pjlink_at) has its own small
--    table of busy rests, §6.2's rules per host, cleared VERIFY_MS after its last use (and not before a
--    rest in progress ends), so a candidate that holds the PJLink thread is not asked again and again.
--
-- Amended 2026-12-05 (#55, #61; docs/projector-driver-design.md §12, H1 B): the copy of PJLink carries `rests`, the
-- number of rests in the current run of busies: one more each time a rest starts, back to 0 at any reply, refusal or
-- silent connect (PJLink is not up: standby or a boot; the backed-off rest starts again too, #61) and at an address
-- change. The rows raise the "PJLink held" Attention only from the second rest on (the try after the first
-- rest was busy too), so a projector that is still starting, whose first greetings come late, raises none. It changes
-- no rest, no readiness and no reason: Status keeps "(PJLink busy)" and results keep pjlink_held.
--
-- Beside every health text goes a stable key of the closed list
-- (projector/queue.lua M.REASONS): STATE_REASON below, one per state.
--
-- Pure of the C4 API: time and timers come through ctx, so specs fake them.

local M = {}

-- Fallbacks for config.lua's K01_MUTE_SPAN_MS and K01_MUTE_RETRY_MS: "K01_MUTE_LIMIT
-- no_reply ... a minute apart" (§6.2), and how often a mute 4660 port gets one
-- more frame, without which mute could never end.
local MUTE_SPAN_MS, MUTE_RETRY_MS = 60000, 60000

local NAMES = { pjlink = "PJLink", k01 = "4660" }

-- The 4660 frames whose acknowledgement is FW-only until H30 and H31 (V52, V53): the volume steps and the
-- mute key. Their no_reply is counted apart here (ARA4) and is no evidence of "unsupported" in the queue
-- (queue_route.lua asks is_audio): one list, read by transport.lua and the queue.
M.AUDIO_FRAMES = { vol_up = true, vol_down = true, mute_key = true }

function M.is_audio(id) return M.AUDIO_FRAMES[id] == true end

-- The reason key of each health state.
M.STATE_REASON = {
	unknown = "not_contacted", ok = "answered", busy = "pjlink_held", resting = "pjlink_held", off = "pjlink_off",
	auth_required = "pjlink_password_required", auth_rejected = "pjlink_password_rejected", not_pjlink = "not_pjlink",
	refused = "refused", silent = "unreachable", mute = "k01_mute",
}
local STATE_REASON = M.STATE_REASON

-- The states in which PJLink is not tried, with the dealer-facing text of each
-- (a rest and "off" have texts of their own, made when they begin).
M.STATE_WHY = {
	auth_required = "the projector asks for a PJLink password and none is set",
	auth_rejected = "the projector rejected the PJLink password",
	not_pjlink = "the address answers port 4352, but not as PJLink",
}
local STATE_WHY = M.STATE_WHY

M.REASONS = {}
for _, key in pairs(STATE_REASON) do M.REASONS[key] = true end

local H = {}
H.__index = H

local function fresh(now)
	return { state = "unknown", since = now, text = "not contacted yet", key = STATE_REASON.unknown, busy = 0,
		noreply = 0 }
end

local function detail_of(r)
	return r.msg and (tostring(r.outcome) .. ": " .. tostring(r.msg)) or tostring(r.outcome)
end

function M.new(ctx)
	assert(type(ctx) == "table" and type(ctx.now) == "function" and type(ctx.timer) == "function",
		"health.new: ctx needs now and timer")
	local self = setmetatable({
		ctx = ctx, cfg = ctx.config or require("projector.config"), log = ctx.log or require("common.log"),
		timers = {}, stopped = false, hosts = {},
	}, H)
	self.mute_span = self.cfg.K01_MUTE_SPAN_MS or MUTE_SPAN_MS
	self.mute_retry = self.cfg.K01_MUTE_RETRY_MS or MUTE_RETRY_MS
	self.hs = { pjlink = fresh(ctx.now()), k01 = fresh(ctx.now()) }
	return self
end

function H:_now() return self.ctx.now() end

function H:_after(ms, fn)
	local entry = {}
	self.timers[entry] = true
	entry.h = self.ctx.timer(math.max(1, math.floor(ms)), function()
		if self.stopped or not self.timers[entry] then return end
		self.timers[entry] = nil
		fn()
	end)
	return entry
end

function H:_cancel(entry)
	if not entry then return end
	self.timers[entry] = nil
	if entry.h and entry.h.cancel then pcall(entry.h.cancel, entry.h) end
end

function H:has(server) return self.hs[server] ~= nil end

function H:state(server)
	local h = self.hs[server]
	return h and h.state or nil
end

function H:copy(server)
	local h = self.hs[server]
	if not h then return nil end
	return { state = h.state, since = h.since, rest_until = h.rest_until, detail = h.text, reason = h.key,
		last = h.last, audio_noreply = h.audio_noreply, rests = h.rests or 0 }
end

function H:_set(server, state, why)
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
		local ok, err = pcall(cb, server, self:copy(server), why)
		if not ok then self.log.error("transport: on_health failed: %s", tostring(err)) end
	end
end

-- The rest's end, when its timer has not run yet (same millisecond).
function H:lazy()
	local h = self.hs.pjlink
	if h.state == "resting" and h.rest_until and self:_now() >= h.rest_until then self:_rest_over() end
end

function H:_rest()
	local h, cfg = self.hs.pjlink, self.cfg
	local ms = h.rest_ms or cfg.PJLINK_REST_MS
	h.rest_ms = math.min(ms * 2, cfg.PJLINK_REST_MAX_MS)
	h.rests = (h.rests or 0) + 1   -- H1 B: before _set, so on_health's copy has it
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

function H:_rest_over()
	local h = self.hs.pjlink
	if h.state ~= "resting" then return end
	self:_cancel(self.rest_timer)
	self.rest_timer = nil
	-- one try: one more busy starts the next, longer rest (§6.2)
	h.busy = self.cfg.PJLINK_BUSY_LIMIT - 1
	self:_set("pjlink", "busy", "rest over: one try")
end

function H:_k01_answering(since)
	local open = type(self.ctx.link_open) == "function" and self.ctx.link_open() == true
	return (self.k01_up_at ~= nil and self.k01_up_at >= since) or open
end

function H:_note_pjlink(r)
	local h, cfg, now, o = self.hs.pjlink, self.cfg, self:_now(), r.outcome
	h.last = detail_of(r)
	if o ~= "refused" then h.refused_since = nil end
	-- H1 B (#61): a refusal or a silent connect is evidence that PJLink is not up (standby, a boot): it breaks the run
	-- of busies, so its rests and backed-off rest start again (before _set, so on_health's copy has it)
	if o == "refused" or o == "connect_timeout" or o == "unreachable" then h.rests, h.rest_ms = 0, nil end
	if o == "replied" then
		h.busy, h.rest_ms, h.rests = 0, nil, 0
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

function H:_note_k01(r, opts)
	local h, cfg, now, o = self.hs.k01, self.cfg, self:_now(), r.outcome
	local audio = type(opts) == "table" and opts.audio == true
	h.last = detail_of(r)
	if o == "replied" then
		h.noreply, h.first = 0, nil
		if audio then h.audio_noreply = 0 end
		self.k01_up_at = now
		self:_set("k01", "ok", "answered")
	elseif o == "connected" then
		self.k01_up_at = now
	elseif o == "no_reply" then
		if audio then h.audio_noreply = (h.audio_noreply or 0) + 1 end
		-- ARA4: a new frame's lost reply is no evidence that the server is mute
		if audio and not cfg.K01_AUDIO_COUNTS_TOWARD_MUTE then return end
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

-- One outcome of an exchange or a frame at the bound address.
function H:note(server, r, opts)
	if self.stopped or type(r) ~= "table" then return end
	if server == "pjlink" then self:_note_pjlink(r) elseif server == "k01" then self:_note_k01(r, opts) end
end

-- A 4660 connect succeeded: it only marks 4660 up (§6.2).
function H:k01_up() self.k01_up_at = self:_now() end

-- The address changed (or start): both servers unknown (§6.2).
function H:reset(why)
	self:_cancel(self.rest_timer)
	self.rest_timer = nil
	self.k01_up_at = nil
	for _, server in ipairs({ "pjlink", "k01" }) do
		local h = self.hs[server]
		h.busy, h.noreply, h.first, h.rest_ms, h.refused_since, h.retry_at, h.last = 0, 0, nil, nil, nil, nil, nil
		h.audio_noreply, h.rests = nil, 0
		self:_set(server, "unknown", why)
	end
end

-- May a call go to this server now? The health half of transport:usable.
function H:gate(server, op)
	local h, now = self.hs[server], self:_now()
	if not h then return false, "no such server: " .. tostring(server), "error" end
	if server == "pjlink" then
		self:lazy()
		local s = h.state
		if s == "resting" or STATE_WHY[s] or (s == "off" and now < (h.retry_at or 0)) then return false, h.text, h.key end
	elseif h.state == "mute" and op ~= "probe" and now < (h.retry_at or 0) then
		return false, h.text, h.key
	end
	return true
end

-- A call is about to go to a server that is "off" or "mute": it is the one
-- that is let through, and the next waits a period (§6.2).
function H:before_send(server)
	local h, cfg = self.hs[server], self.cfg
	if not h then return end
	if server == "pjlink" and h.state == "off" then
		h.retry_at = self:_now() + cfg.PJLINK_OFF_RETRY_MS
	elseif server == "k01" and h.state == "mute" then
		h.retry_at = self:_now() + self.mute_retry
	end
end

-- Hosts that are not the bound address ------------------------------------------

-- The outcomes after which a host's busy streak is over (§6.2: "in a row"); the others leave it.
local STREAK_ENDS = { refused = true, connect_timeout = true, unreachable = true, auth_required = true,
	auth_rejected = true, not_pjlink = true }

-- A host's record is dropped VERIFY_MS after its last use, unless a rest is still running.
function H:_sweep()
	local now, ttl = self:_now(), self.cfg.VERIFY_MS or 120000
	for host, rec in pairs(self.hosts) do
		if now - rec.touched >= ttl and not (rec.rest_until and now < rec.rest_until) then self.hosts[host] = nil end
	end
end

-- A rest whose time has come: one try, and one more busy starts the next, longer rest.
function H:_host_lazy(rec)
	if rec.rest_until and self:_now() >= rec.rest_until then
		rec.rest_until = nil
		rec.busy = self.cfg.PJLINK_BUSY_LIMIT - 1
	end
end

function H:host_gate(host)
	if self.stopped then return false, "stopped", "stopped" end
	self:_sweep()
	local rec = self.hosts[host]
	if not rec then return true end
	self:_host_lazy(rec)
	if rec.rest_until then
		return false, string.format("another system holds PJLink at %s (no greeting); resting %d s more", tostring(host),
			math.ceil((rec.rest_until - self:_now()) / 1000)), STATE_REASON.resting
	end
	return true
end

function H:host_note(host, r)
	if self.stopped or type(host) ~= "string" or type(r) ~= "table" then return end
	local o, cfg, now = r.outcome, self.cfg, self:_now()
	self:_sweep()
	local rec = self.hosts[host]
	if o == "busy" then
		if not rec then
			rec = { busy = 0 }
			self.hosts[host] = rec
		end
		self:_host_lazy(rec)
		rec.touched = now
		rec.busy = rec.busy + 1
		if rec.busy >= cfg.PJLINK_BUSY_LIMIT then
			local ms = rec.rest_ms or cfg.PJLINK_REST_MS
			rec.rest_ms = math.min(ms * 2, cfg.PJLINK_REST_MAX_MS)
			rec.busy = 0
			rec.rest_until = now + ms
			self.log.info("transport: %s holds PJLink; not asked for %d s", tostring(host), math.floor(ms / 1000))
		end
	elseif o == "replied" then
		self.hosts[host] = nil
	elseif STREAK_ENDS[o] and rec then
		rec.busy, rec.touched = 0, now
	end
end

-- What is known of one host: "busy" while a run of busy greetings is going (busy > 0), "resting" during a
-- rest; nil when the record holds neither (a streak that another outcome ended, or a rest that is over with
-- no try yet counted), so a consumer never reads a quiet host as busy.
function H:host_info(host)
	self:_sweep()
	local rec = self.hosts[host]
	if not rec then return nil end
	self:_host_lazy(rec)
	if not rec.rest_until and rec.busy == 0 then return nil end
	return { state = rec.rest_until and "resting" or "busy", busy = rec.busy, rest_until = rec.rest_until }
end

function H:password_changed()
	if self.stopped then return end
	local s = self.hs.pjlink.state
	if s == "auth_required" or s == "auth_rejected" then self:_set("pjlink", "unknown", "the PJLink password changed") end
end

function H:stop()
	if self.stopped then return end
	self.stopped = true
	for entry in pairs(self.timers) do
		if entry.h and entry.h.cancel then pcall(entry.h.cancel, entry.h) end
	end
	self.timers, self.hosts = {}, {}
end

return M
