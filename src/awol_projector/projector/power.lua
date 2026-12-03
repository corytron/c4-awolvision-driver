-- The power state machine and its sequences (docs/v1-design.md §4.8, §6.1, §6.5, §6.6;
-- decisions V8, V9, V10, V20, V21, V31; docs/edge-cases-projector.md P1 to P16). The state, the
-- intents and the entry points are here; the wake, the off, the evidence and the polling are in
-- projector/power_seq.lua, which extends this object.
--
--   local pw = power.new(ctx)
--   -- ctx: now, epoch, timer, log, config, queue, transport, wol, identity, inputs, picture, store,
--   --      address = fn() -> host | nil,
--   --      on_state = fn(new, old, why), on_outcome = fn(record)
--   pw:request_on({ input = binding | nil, from = "proxy" | "programming" | "resume" })
--   pw:request_off({ from = "proxy" | "programming" })
--   pw:note(result)    every exchange result (the queue's on_result), whoever sent it
--   pw:hint(kind)      "datagram" | "address" | "identity" | "password"
--   pw:start(dit)      late init: reads only; resumes awol.intent after "DIT_UPDATING"
--   pw:stop()
--   pw:state() -> { observed, desired, since, intent = { kind, input, deadline, started } | nil, outside,
--                   word, since_epoch, will_wake, wake_failed_at, off_path }
--   pw:ready() -> observed == "ON"
--
-- The projector cannot say whether it is on (V10): PJLink's POWR ? always answers 1 and 4660 has
-- no query (08 R1.1, R2.2). Power truth is reachability: a reply line is an "answer", an accepted
-- connection "up", a refused connect "refused", a timeout "silent" (§4.1). Two silent contacts at
-- least CONFIRM_SILENCE_MS apart with no answer or up between are "silence confirmed"
-- (STANDBY_LOOKS = "refused" makes refused contacts count as silent). Datagrams only trigger a read.
--
-- on_state(new, old, why): new and old are the internal names of §6.1 (M.WORDS gives the Composer
-- words). why = { reason, proxy = "ON" | "OFF" | nil, events = { §3.7 ids }, outside = bool,
-- start = bool, dit }. why.proxy is what §6.5 says to tell the proxy now; it is never the same
-- twice in a row (the first one after pw:start always goes). why.events are the power events of
-- §3.7 due at this change (1 Powered On, 2 Powered Off, 3 and 4 the outside ones); at the first
-- settled state after a start (why.start) or an address change they follow awol.seen (EC L12,
-- L14). Called with new == old only when something Status shows changed (why.reason
-- "will_wake").
--
-- on_outcome(record): §4.15's record, one per Control4 command (cmd "on" or "off"), plus
-- record.event = 5 (Power On Failed) or 6 (Power Off Failed) when §6.1 says one fires, and records
-- with from = "outside" for changes made outside Control4 (reason "outside", "found_on",
-- "found_off"). A command folded into a running one of the same kind (EC R1) shares its record.
-- record.reason, for texts.REASONS:
--   on   landed: ready (woken), already_on · accepted: input_not_confirmed · failed: no_answer,
--        input_failed, turned_off_again, not_answering, window, wake_not_sent · refused: no_mac,
--        no_address, identity_held, startup_guard (no event: a rule), unknown_input,
--        projector_off, dropped_at_start, expired · superseded: superseded_by_off
--   off  landed: silence, already_off, stayed_off · failed: still_answering, refusing,
--        path_unusable, no_fresh_answer, never_ready, not_sent, not_answering · refused:
--        identity_held, no_address · superseded: superseded_by_on
--
-- Never: sends Wake-on-LAN, an off or an input outside a sequence a Control4 command started;
-- sends anything at start-up but reads (V20); sends POWR 1 (V8: no line for it exists); sends the
-- 4660 standby without an answer from the projector in the last FRESH_READ_MS, or twice for one
-- request (a toggle, EP P16); repeats an off whose bytes were written; acts on a datagram other
-- than by reading; fights a change made outside Control4 (EP rule 11).

local seq = require("projector.power_seq")
local transport = require("projector.transport")

local M = {}

M.WORDS = {
	UNKNOWN = "Unknown", OFF = "Off", WAKING = "Waking", BOOTING = "Starting", ON = "On",
	SHUTTING_DOWN = "Turning Off", UNREACHABLE = "Not Answering",
}

-- §3.7's power events.
M.EVENT = seq.EVENT
local EV = M.EVENT

-- awol.seen.power for each observed state (§3.11); UNKNOWN writes nothing. "on" means last seen
-- ready: BOOTING persists "off", so Powered On still fires when a boot interrupted by an update or a
-- Director restart completes (§6.1).
local SEEN = { ON = "on", BOOTING = "off", SHUTTING_DOWN = "on", OFF = "off", WAKING = "off",
	UNREACHABLE = "unreachable" }

-- The closed list of the record reasons this machine emits (§4.8; the header above lists them by
-- command and result): texts.REASONS has a phrase for each.
M.REASONS = {}
for key in ([[ready already_on input_not_confirmed no_answer input_failed turned_off_again not_answering
	window wake_not_sent no_mac no_address identity_held startup_guard unknown_input projector_off
	dropped_at_start expired superseded_by_off silence already_off stayed_off still_answering refusing
	path_unusable no_fresh_answer never_ready not_sent superseded_by_on outside found_on
	found_off]]):gmatch("%S+") do
	M.REASONS[key] = true
end


local P = {}
P.__index = P
seq.install(P)   -- the wake, the off, the evidence and the polling

local TIMERS = { "poll", "settle", "boot", "wake", "deadline", "offwin", "hold" }

function M.new(ctx)
	local self = setmetatable({ ctx = ctx, cfg = ctx.config, log = ctx.log }, P)
	self.obs, self.since, self.since_epoch = "UNKNOWN", ctx.now(), self:epoch()
	self.timers, self.tokens, self.waiters = {}, {}, {}
	self.started, self.stopped, self.announced = false, false, false
	self:forget()
	self.classify = transport.evidence   -- §4.1
	return self
end

-- Plumbing ---------------------------------------------------------------------------------

function P:now() return self.ctx.now() end

function P:epoch()
	local fn = self.ctx.epoch
	return fn and fn() or os.time()
end

function P:address()
	local fn = self.ctx.address
	return fn and self:try("address", fn) or nil
end

-- Another object's callback or method, under pcall (§4.1).
function P:try(what, fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b = pcall(fn, ...)
	if not ok then
		self.log.error("power: %s failed: %s", what, tostring(a))
		return nil
	end
	return a, b
end

function P:obj(name, method, ...)
	local o = self.ctx[name]
	if not o then return nil end
	return self:try(name .. ":" .. method, o[method], o, ...)
end

function P:arm(name, ms, fn)
	self:disarm(name)
	local token = {}
	self.tokens[name] = token
	self.timers[name] = self:try("timer", self.ctx.timer, math.max(1, math.floor(ms)), function()
		if self.stopped or self.tokens[name] ~= token then return end
		self.tokens[name], self.timers[name] = nil, nil
		self:try("timer " .. name, fn, self)
	end)
end

function P:disarm(name)
	local h = self.timers[name]
	self.tokens[name], self.timers[name] = nil, nil
	if name == "poll" then self.poll_due = nil end
	if type(h) == "table" and h.cancel then pcall(h.cancel, h) end
end

function P:usable(server, op)
	local tr = self.ctx.transport
	if not tr then return true end
	local ok, yes, why = pcall(tr.usable, tr, server, op)
	if not ok then
		self.log.error("power: transport:usable failed: %s", tostring(yes))
		return true
	end
	return yes and true or false, why
end

-- One job to the queue; a refusal comes back through job.done as "unusable" with the reason.
function P:submit(job)
	local q, done, called = self.ctx.queue, job.done, false
	job.done = function(...)   -- once, whether the queue or this refusal calls it
		if called then return end
		called = true
		if done then return done(...) end
	end
	local id, why = self:try("queue:submit", q and q.submit, q, job)
	if id == nil and not called then
		self.log.debug("power: %s not queued: %s", tostring(job.op), tostring(why))
		self:try("done", job.done, { op = job.op, outcome = "unusable", written = false, msg = why }, { why = why })
	end
	return id
end

function P:off_op()
	if self.cfg.POWER_OFF_PATH == "shutdown" then return "power_off_full", "pjlink" end
	return "power_off", "k01"
end

function P:kind_of(op)
	local route = self.cfg.ROUTES and self.cfg.ROUTES[op]
	return route and route.kind or nil
end

-- What is known of the projector since the last confirmed silence.
function P:forget()
	self.first_up, self.quiet, self.confirmed, self.refused_since = nil, nil, false, nil
	self.last_answer, self.last_pj_answer, self.last_up = nil, nil, nil
	self.k01_up, self.pj_refused, self.strings_done, self.alt = false, false, false, false
end

function P:fresh()
	return self.last_answer ~= nil and self:now() - self.last_answer <= self.cfg.FRESH_READ_MS
end

-- Ready (§6.1): BOOT_SETTLE_MS since the first up and a PJLink answer since then, or, while PJLink
-- cannot be used (§6.2), the 4660 link up.
function P:ready_now()
	if self.first_up and self.last_pj_answer and self.last_pj_answer >= self.first_up then return true end
	return self.k01_up and not self:usable("pjlink", "input_read")
end

-- State, records, persistence ---------------------------------------------------------------

function P:set_state(new, why)
	local old = self.obs
	if new == old then return end
	why = why or {}
	why.events = why.events or {}
	self.obs, self.since, self.since_epoch = new, self:now(), self:epoch()
	local tell = (new == "BOOTING" or new == "ON") and "ON" or (new == "OFF" and "OFF") or nil
	if tell and tell ~= self.told then
		self.told, why.proxy = tell, tell
	end
	local r = self.resolve
	if r and (new == "ON" or new == "OFF" or new == "UNREACHABLE") then
		why.start, why.dit, self.resolve = r.start or false, r.dit, nil
	end
	if new == "UNREACHABLE" then self.backoff = self.cfg.POLL_BACKOFF_MS end
	if new == "BOOTING" then self:arm("boot", self.cfg.BOOT_WINDOW_MS, P.boot_window_end) end
	if new ~= "BOOTING" then self:disarm("boot") self:disarm("settle") end
	self:persist_seen()
	self.log.info("power: %s -> %s (%s)", old, new, tostring(why.reason))
	self:try("on_state", self.ctx.on_state, new, old, why)
	self:schedule_poll()
end

function P:refresh(reason)
	self:try("on_state", self.ctx.on_state, self.obs, self.obs, { reason = reason, events = {} })
end

function P:persist_seen()
	local p = SEEN[self.obs]
	if not p or not self.ctx.store then return end
	local seen = self:obj("store", "get", "awol.seen")
	seen = type(seen) == "table" and seen or {}
	if seen.power == p then return end
	seen.power, seen.at = p, self:epoch()
	self:obj("store", "put", "awol.seen", seen)
end

function P:bump_wake(field)
	local w = self:obj("store", "get", "awol.wake_seen")
	w = type(w) == "table" and w or {}
	w[field] = (tonumber(w[field]) or 0) + 1
	if field == "ok" then w.last_ok = self:epoch() end
	self:obj("store", "put", "awol.wake_seen", w)
	return w
end

function P:persist_intent(it)
	local secs = math.ceil((it.deadline - it.started) / 1000)
	self:obj("store", "put", "awol.intent", { kind = "on", input = tonumber(it.input), received = it.received,
		deadline = it.received + secs })
end

function P:record(it, result, reason, detail, event)
	local now = self:now()
	self:try("on_outcome", self.ctx.on_outcome, { cmd = it.kind == "off" and "off" or "on", what = it.what,
		result = result, reason = reason, detail = detail or {}, ms = now - (it.started or now), at = self:epoch(),
		from = it.from, event = event })
end

-- Intents -----------------------------------------------------------------------------------

function P:new_intent(kind, opts, row)
	local c, now = self.cfg, self:now()
	local span = kind == "off" and c.LATE_ADOPT_MS or (c.WAKE_WINDOW_MS + c.BOOT_WINDOW_MS + c.INPUT_WINDOW_MS)
	return { kind = kind, input = opts.input, what = row and row.name or nil, from = opts.from or "proxy",
		started = now, received = self:epoch(), deadline = now + span }
end

function P:begin_intent(it)
	self.intent = it
	if it.kind == "on" then self:persist_intent(it) end
	self:arm("deadline", it.deadline - self:now(), P.intent_deadline)
end

-- The running intent ends with its one record; an On waiting for the shutdown moves in.
function P:end_intent(result, reason, detail, event)
	local it = self.intent
	if not it then return end
	self.intent = nil
	for _, name in ipairs({ "deadline", "wake", "offwin", "hold" }) do self:disarm(name) end
	if it.kind == "on" then self:obj("store", "delete", "awol.intent") end
	self.log.info("power: %s %s (%s)", it.kind, result, tostring(reason))
	self:record(it, result, reason, detail, event)
	local nx = self.next
	self.next = nil
	if nx then
		self:begin_intent(nx)
		self:drive()
	end
	self:schedule_poll()
end

function P:request_on(opts)
	if self.stopped then return end
	opts = type(opts) == "table" and opts or {}
	local row
	if opts.input ~= nil then
		local why
		row, why = self:obj("inputs", "want", opts.input)
		if not row then
			return self:record({ kind = "on", from = opts.from or "proxy" }, "refused", "unknown_input",
				{ input = opts.input, why = why })
		end
	end
	self.desired = "on"
	local cur = self.intent
	local target = (cur and cur.kind == "on" and cur) or self.next
	if target then   -- duplicates fold (EC R1)
		if row then target.input, target.what = opts.input, row.name end
		self:persist_intent(target)
		self.log.info("power: On folded into the running On")
		if target == cur and self.obs == "ON" and row and not cur.applying then self:apply_on() end
		return
	end
	local it = self:new_intent("on", opts, row)
	if self.obs == "BOOTING" then self.outside = false end
	if cur then   -- an Off runs: the last command wins
		if cur.written or cur.job then
			-- the off may have reached the projector: wake once it is off (EC R7), or once the
			-- queue says the off was never sent
			self.next = it
			self:persist_intent(it)
			if not cur.written then
				cur.cancel_requested = true
				self:obj("queue", "cancel", cur.job, "superseded by On")
			end
			return self:refresh("will_wake")
		end
		self.intent = nil
		self:record(cur, "superseded", "superseded_by_on")
	end
	self:begin_intent(it)
	self:drive()
end

function P:request_off(opts)
	if self.stopped then return end
	opts = type(opts) == "table" and opts or {}
	self.desired = "off"
	if self.next then
		local nx = self.next
		self.next = nil
		self:obj("store", "delete", "awol.intent")
		self:record(nx, "superseded", "superseded_by_off")
	end
	local cur = self.intent
	if cur and cur.kind == "off" then
		cur.cancel_requested = false
		self.log.info("power: Off folded into the running Off")
		return self:refresh("off")
	end
	local it = self:new_intent("off", opts)
	if cur then
		self.intent = nil
		self:disarm("wake")
		if self.obs == "WAKING" then
			self:obj("wol", "stop", "superseded by Off")
			it.guard = true   -- if the projector comes up within LATE_ADOPT_MS: the off once ready (EC R6, R8)
			self:set_state("OFF", { reason = "wake_stopped" })
		end
		if cur.applying then self:obj("inputs", "cancel", "superseded by Off") end
		self:obj("store", "delete", "awol.intent")
		self:record(cur, "superseded", "superseded_by_off")
	elseif self.obs == "OFF" then
		it.r9 = true   -- EC R9: one read; if it answers, the off; else nothing
	end
	self:begin_intent(it)
	self:drive()
	if self.obs == "OFF" then self:poll_soon() end
end

-- What the running intent needs now, given the observed state.
function P:drive()
	local it = self.intent
	if not it or self.stopped or not self.started then return end
	local obs = self.obs
	if not self:address() then
		return self:end_intent("refused", "no_address", nil, it.kind == "off" and EV.OFF_FAILED or EV.ON_FAILED)
	end
	if it.kind == "off" then
		if obs == "ON" and not it.busy and not it.written then return self:begin_off() end
		if obs == "UNREACHABLE" then return self:end_intent("failed", "not_answering", nil, EV.OFF_FAILED) end
		return
	end
	if (obs == "OFF" or obs == "UNREACHABLE") and not it.woke then
		if it.no_wake then return self:end_intent("refused", "projector_off") end
		return self:begin_wake()
	end
	if obs == "ON" and not it.applying then return self:apply_on() end
end

function P:intent_deadline()
	local it = self.intent
	if not it then return end
	if it.kind == "off" then
		if it.written then return end
		if self.obs == "OFF" then return self:end_intent("landed", "stayed_off") end
		return self:end_intent("failed", self.obs == "BOOTING" and "never_ready" or "no_fresh_answer",
			nil, EV.OFF_FAILED)
	end
	if self.obs == "WAKING" then
		self:obj("wol", "stop", "the On's deadline passed")
		self:set_state("OFF", { reason = "wake_failed" })
	end
	if it.applying then self:obj("inputs", "cancel", "the On's deadline passed") end
	self:end_intent("failed", "window", nil, EV.ON_FAILED)
end

-- V31: an On received within STARTUP_REPLAY_MS of a Director start does not wake the projector.
function P:guarded(it)
	return self.cfg.GUARD_STARTUP_ON and self.dit == "DIT_STARTUP" and it.from ~= "resume"
		and it.started - (self.start_at or it.started) < self.cfg.STARTUP_REPLAY_MS
end

-- Entry points -------------------------------------------------------------------------------

function P:start(dit)
	if self.stopped or self.started then return end
	self.started, self.dit, self.start_at, self.told = true, dit, self:now(), nil
	local seen = self:obj("store", "get", "awol.seen")
	local saved = self:obj("store", "get", "awol.intent")
	-- intent: an awol.intent was found, so a Control4 On was running: a boot found now is not an
	-- outside change (§6.1, §6.5)
	self.resolve = { before = type(seen) == "table" and seen.power or nil, start = true, dit = dit,
		intent = type(saved) == "table" }
	if type(saved) == "table" and saved.received and saved.deadline then
		local now_e = self:epoch()
		if dit == "DIT_UPDATING" and saved.deadline > now_e then   -- V20: resumed until its deadline
			local row = saved.input and self:obj("inputs", "want", saved.input) or nil
			local now = self:now()
			self.desired = "on"
			self:begin_intent({ kind = "on", input = saved.input, what = row and row.name or nil, from = "resume",
				started = now - (now_e - saved.received) * 1000, received = saved.received,
				deadline = now + (saved.deadline - now_e) * 1000, no_wake = saved.kind == "input" })
			self.log.info("power: resuming the On received before the update")
		else   -- dropped after a Director start, or past its deadline (EC T3)
			self:obj("store", "delete", "awol.intent")
			self:record({ kind = "on", from = "resume", what = nil }, "refused",
				dit == "DIT_UPDATING" and "expired" or "dropped_at_start")
		end
	end
	if not self:address() then return self.log.info("power: no address: nothing read") end
	self:poll_now()
	self:submit({ op = "probe", kind = "probe", prio = "poll", key = "power_start_probe", k01 = "probe",
		changes_state = false })
end

function P:hint(kind)
	if self.stopped or not self.started then return end
	if kind == "address" then return self:address_changed() end
	if kind == "identity" then return self:drive() end
	self:poll_soon()
end

function P:address_changed()
	self:obj("identity", "reset")
	self:forget()
	local before = SEEN[self.obs] or (self.resolve and self.resolve.before)
	if not self:address() then
		self:obj("wol", "stop", "no address")
		if self.intent then self:drive() end
		self.resolve = { before = before, start = false }
		self:set_state("UNKNOWN", { reason = "no_address" })
		return self:disarm("poll")
	end
	if self.obs ~= "WAKING" and self.obs ~= "SHUTTING_DOWN" then
		self.resolve = { before = before, start = false }
		self:set_state("UNKNOWN", { reason = "address" })
	end
	self:poll_now()
end

function P:stop()
	if self.stopped then return end
	self.stopped = true
	for _, name in ipairs(TIMERS) do self:disarm(name) end
	self:obj("wol", "stop", "the driver stopped")
end

function P:state()
	local it = self.intent
	return {
		observed = self.obs, desired = self.desired, since = self.since, since_epoch = self.since_epoch,
		word = M.WORDS[self.obs], outside = self.outside, will_wake = self.next ~= nil,
		wake_failed_at = self.wake_failed_at, off_path = self.cfg.POWER_OFF_PATH,
		intent = it and { kind = it.kind, input = it.input, deadline = it.deadline, started = it.started } or nil,
	}
end

function P:ready()
	return self.obs == "ON"
end

return M
