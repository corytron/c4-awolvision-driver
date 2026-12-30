-- The power state machine and its sequences (docs/v1-design.md §4.8, §6.1, §6.5, §6.6, §4.20, §4.21;
-- decisions V8, V9, V10, V20, V21, V31, V33, V38 to V43, V47; docs/edge-cases-projector.md P1 to P18;
-- docs/power-timing-design.md; docs/address-follow-design.md AF26, AF27). The state, the intents and the
-- entry points are here; the wake, the off and the polling are in projector/power_seq.lua, the evidence
-- (what a result says, readiness, the stage recorder) in power_evidence.lua, the hold of the proxy ON and
-- the hooks of the address module in power_hold.lua, the OK that confirms the projector's power-off dialog
-- in power_confirm.lua; all extend this object.
--
--   local pw = power.new(ctx)
--   -- ctx: now, epoch, timer, log, config, queue, transport, wol, identity, inputs, picture, store,
--   --      address = fn() -> host | nil,
--   --      on_state = fn(new, old, why), on_outcome = fn(record),
--   --      delays = { report_ms = fn() -> ms, input_ms = fn() -> ms }   the dealer's two delays (delays.lua over
--   --               the properties), read when an On is received or resumed and kept in its intent; none: 0,
--   --      on_timing = fn(list, kind, at_epoch, info)   the Power-On Timing row's data, at each stage reached,
--   --      address_object = fn() -> the address module | nil   late-bound; nil while it is dormant (every call to it
--   --               is nil-safe: outage, when_settled, wake_started, wake_ended, proven, verified),
--   --      readiness = a double of projector/readiness.lua (specs only; default: the module)
--   pw:request_on({ input = binding | nil, from = "proxy" | "programming" | "resume" })
--   pw:request_off({ from = "proxy" | "programming" })
--   pw:note(result)    every exchange result (the queue's on_result), whoever sent it
--   pw:hint(kind, how) "datagram" | "address" | "identity" | "password"; ("address", "follow") is a confirmed
--                      follow or its undo: the same projector, every state kept (V47); ("address") is a dealer's
--                      edit or a clear: UNKNOWN
--   pw:start(dit)      late init: reads only; resumes awol.intent after "DIT_UPDATING"
--   pw:stop()
--   pw:state() -> { observed, desired, since, intent = { kind, input, deadline, started } | nil, outside,
--                   word, since_epoch, will_wake, wake_failed_at, off_path,
--                   report_at = epoch the proxy ON will go | nil, reported = told == "ON",
--                   stages = readiness:list(), stage_kind = "wake" | "first_answer" | nil }
--   pw:ready() -> observed == "ON"
--   pw:takes_input() -> bool   observed ON and no `on` intent whose input step has not finished (PT12: a
--                              SET_INPUT folds into such an On; proxy.lua asks this in place of ready())
--   pw:probe_now(done) -> true | false, why   one read of the bound address for the address module's G11;
--                              done(evidence, result) once, evidence = transport.evidence's word
--
-- The projector cannot say whether it is on (V10): PJLink's POWR ? always answers 1 and 4660 has
-- no query (08 R1.1, R2.2). Power truth is reachability: a reply line is an "answer", an accepted
-- connection "up", a refused connect "refused", a timeout "silent" (§4.1). While nothing is known to answer
-- (UNKNOWN, OFF, WAKING, UNREACHABLE) the poll reads PJLink's INPT ? and the 4660 probe in turn, because PJLink
-- answers first in a boot (41 to 43 s after the wake, 4660 later or not at all in the reads of 2026-12-03) and
-- its answer ends WAKING (power_seq.lua poll_job); probe_now keeps the probe alone there. Two silent contacts at
-- least CONFIRM_SILENCE_MS apart with no answer or up between are "silence confirmed"
-- (STANDBY_LOOKS = "refused" makes refused contacts count as silent). Datagrams only trigger a read.
--
-- on_state(new, old, why): new and old are the internal names of §6.1 (M.WORDS gives the Composer
-- words). why = { reason, proxy = "ON" | "OFF" | nil, events = { §3.7 ids }, outside = bool,
-- start = bool, dit }. why.proxy is what §6.5 says to tell the proxy now; it is never the same
-- twice in a row (the first one after pw:start always goes), and for a boot a Control4 ON caused it is
-- held for the Power On Delay: then the call comes later with new == old and why = { reason =
-- "report_released", proxy = "ON", events = {} }, or { reason = "report_cancelled", events = {} } when a
-- Control4 OFF cancels the hold at receipt (a cancel by a state change is that change's own call).
-- why.events are the power events of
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
--   on   landed: ready (woken), already_on, with detail.report_s (whole seconds of the Power On Delay) once the
--        proxy was told after it, whichever came last, the release or the input (a landed record waits for the
--        release; accepted and failed end at once) · accepted:
--        input_not_confirmed · failed: no_answer, input_failed, input_reverted (the hold read saw another
--        input, nothing sent again; detail.reverted), turned_off_again, not_answering, window,
--        wake_not_sent · refused: no_mac,
--        no_address, identity_held, startup_guard (no event: a rule), unknown_input,
--        projector_off, dropped_at_start, expired · superseded: superseded_by_off
--   off  landed: silence, already_off, stayed_off · failed: still_answering, refusing,
--        path_unusable, no_fresh_answer, never_ready, not_sent, not_answering · refused:
--        identity_held, no_address · superseded: superseded_by_on
--        An off written on the standby path with OFF_CONFIRM_OK on says in its detail whether the confirming OK
--        was sent: detail.ok (true or false) and, when false, detail.ok_why (power_confirm.lua).
--        An off whose 4660 connect was refused (the standby wrote nothing: 4660 opens after PJLink in a boot) waits for
--        the port, OFF_K01_WAIT_MS at most, and then fails not_sent with detail.waited_ms (power_seq.lua).
--
-- Beta 2, E1 (#47, docs/projector-driver-design.md §10): from a Control4 Off until it lands, Power State reads only
-- Turning Off and then Off. An Off that meets a wake (its Wake-on-LAN cannot be recalled, EC R6, R8) or a boot shows
-- Turning Off from its receipt; the boot is awaited, inside what is left of the wake window, and the off goes once the
-- projector is ready by the readiness rule that would have made it On (power_seq.lua off_ready), through the normal
-- off path. A read that the projector answers during an Off is evidence for the off, never On: it neither starts a boot
-- nor times one "from the first answer" (power_seq.lua came_up). A standby whose connect wrote nothing (4660 not open
-- yet, a queue that expired it) keeps Turning Off while the off tries again or waits for 4660. Power State goes back to
-- what the projector is only when the Off ends without landing (failed, refused, superseded by an On: off_undo), and an
-- On that comes back after a boot the Off met fires Powered On then (back_on). An Off that cancelled a wake keeps
-- Turning Off after the wake window too, to its deadline (LATE_ADOPT_MS from its receipt, as a failed wake's late
-- window): a slow boot of that Wake-on-LAN is turned off through the normal off path and never reported outside, and
-- with none the Off lands stayed_off then, Turning Off and then Off (power_seq.lua off_await_end). An Off received in
-- Off is EC R9's one read, also inside a failed wake's late window: it only ends the late adoption, so a boot after it
-- is turned on outside Control4 and left on (the projector's own remote, say). Every Control4 command ends a late
-- boot's adoption and cancels its input step if it still runs (power_seq.lua drop_adopted). A boot an Off meets keeps
-- BOOT_WINDOW_MS + OFF_K01_WAIT_MS of the Off's span to be ready and take the standby. A standby whose own connect went
-- silent is not a projector going quiet: one retry, then not_sent (power_seq.lua off_done).
--
-- Never: sends Wake-on-LAN, an off or an input outside a sequence a Control4 command started;
-- sends anything at start-up but reads (V20); sends POWR 1 (V8: no line for it exists); sends the
-- 4660 standby without an answer from the projector in the last FRESH_READ_MS, or twice for one
-- request (a toggle, EP P16); repeats an off whose bytes were written; presses the OK of the power-off dialog
-- more than once per off, on anything but 4660, or without an ERR3 read after the off's acknowledgement
-- (power_confirm.lua); acts on a datagram other than by reading; fights a change made outside Control4 (EP rule 11).

local seq = require("projector.power_seq")
local evidence = require("projector.power_evidence")
local hold = require("projector.power_hold")
local confirm = require("projector.power_confirm")
local transport = require("projector.transport")

local M = {}

M.WORDS = {
	UNKNOWN = "Unknown", OFF = "Off", WAKING = "Waking", BOOTING = "Starting", ON = "On",
	SHUTTING_DOWN = "Turning Off", UNREACHABLE = "Not Answering",
}

-- §3.7's power events.
M.EVENT = seq.EVENT
local EV = M.EVENT

-- The closed list of the record reasons this machine emits (§4.8; the header above lists them by
-- command and result): texts.REASONS has a phrase for each.
M.REASONS = {}
for key in ([[ready already_on input_not_confirmed no_answer input_failed turned_off_again not_answering
	window wake_not_sent no_mac no_address identity_held startup_guard unknown_input projector_off
	dropped_at_start expired superseded_by_off silence already_off stayed_off still_answering refusing
	path_unusable no_fresh_answer never_ready not_sent superseded_by_on outside found_on
	found_off input_reverted]]):gmatch("%S+") do
	M.REASONS[key] = true
end


local P = {}
P.__index = P
seq.install(P)        -- the wake, the off and the polling
evidence.install(P)   -- what an exchange result says, the readiness facts and the stage recorder
hold.install(P)       -- the report hold, takes_input, probe_now and the hooks of the address module
confirm.install(P)    -- the OK that confirms the projector's power-off dialog

local MARK_MAX_S = 3600   -- how old a waiting Off's marker may be and still be told at a start (#124)

local TIMERS = { "poll", "settle", "boot", "wake", "deadline", "offwin", "offhold", "offok", "offretry", "report" }

function M.new(ctx)
	local self = setmetatable({ ctx = ctx, cfg = ctx.config, log = ctx.log }, P)
	self.obs, self.since, self.since_epoch = "UNKNOWN", ctx.now(), self:epoch()
	self.timers, self.tokens, self.waiters = {}, {}, {}
	self.started, self.stopped, self.announced = false, false, false
	self.poll_gen = 0
	self.readiness = ctx.readiness or require("projector.readiness")   -- §4.20 (pure; a double may be passed)
	self.stages = self.readiness.stages()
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

-- State, records, persistence ---------------------------------------------------------------

function P:set_state(new, why)
	local old = self.obs
	if new == old then return end
	why = why or {}
	why.events = why.events or {}
	self.obs, self.since, self.since_epoch = new, self:now(), self:epoch()
	self.moved_away = nil   -- #95: only a silence_confirmed that leads to UNREACHABLE sets it, after this
	-- V38: the hold is decided before what Control4 is told. A boot a Control4 ON caused holds the proxy ON
	-- for the dealer's delay; the observed state leaving BOOTING and ON cancels a hold, never sends it late.
	if new == "BOOTING" then
		local ms = self:hold_wanted(old, self.intent)
		if ms then self:hold_arm(ms) end
	elseif new ~= "ON" and self.hold then
		self:hold_cancel("the observed state is " .. new)
	end
	local tell = (new == "BOOTING" or new == "ON") and "ON" or (new == "OFF" and "OFF") or nil
	-- the boot is over when the projector is off, unknown, not answering or being woken again: SHUTTING_DOWN is
	-- not the end of it (an Off the projector ignores comes back to ON, and Control4 is still not told ON, TR2)
	if new == "OFF" or new == "UNKNOWN" or new == "UNREACHABLE" or new == "WAKING" then self.tell_blocked = nil end
	if tell == "ON" and (self.hold or self.tell_blocked) then tell = nil end   -- held, or cancelled: never late
	if tell and tell ~= self.told then
		self.told, why.proxy = tell, tell
		if tell == "ON" then self:stage_mark("told") end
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

function P:record(it, result, reason, detail, event)
	local now = self:now()
	self:try("on_outcome", self.ctx.on_outcome, { cmd = it.kind == "off" and "off" or "on", what = it.what,
		result = result, reason = reason, detail = detail or {}, ms = now - (it.started or now), at = self:epoch(),
		from = it.from, event = event })
end

-- Intents -----------------------------------------------------------------------------------

-- An ON's span: both windows, the dealer's two delays (read now, once: PE2), the input step's margin and
-- window and the hold read (§10.4); an Off's is LATE_ADOPT_MS (how long one that cancelled a wake waits for its boot).
function P:new_intent(kind, opts, row)
	local c, now = self.cfg, self:now()
	local it = { kind = kind, input = opts.input, what = row and row.name or nil, from = opts.from or "proxy",
		started = now, received = self:epoch() }
	local span = c.LATE_ADOPT_MS
	if kind == "on" then
		it.report_ms, it.input_ms = self:read_delays()
		span = c.WAKE_WINDOW_MS + c.BOOT_WINDOW_MS + it.report_ms + c.INPUT_AFTER_READY_MS + it.input_ms
			+ c.INPUT_WINDOW_ON_MS + c.INPUT_HOLD_MS
	end
	it.deadline = now + span
	self.intent_gen = (self.intent_gen or 0) + 1   -- H3: a newer power intent drops a deferred unblank (power_seq)
	return it
end

function P:begin_intent(it)
	self.intent = it
	self.intent_gen = (self.intent_gen or 0) + 1
	-- #127: an Off leaves no On to resume, whatever a callback asked for while this one was being taken
	if it.kind == "off" then self:obj("store", "delete", "awol.intent") end
	self:arm("deadline", it.deadline - self:now(), P.intent_deadline)
end

-- The running intent ends with its one record; an On waiting for the shutdown moves in.
function P:end_intent(result, reason, detail, event)
	local it = self.intent
	if not it then return end
	self.intent = nil
	-- not "report": the hold belongs to the boot, not to the intent (power-timing §10.3)
	for _, name in ipairs({ "deadline", "wake", "offwin", "offhold", "offretry" }) do self:disarm(name) end
	if it.kind == "off" then self:confirm_cancel(it) end   -- the OK's own timer and queued exchanges go with the off
	-- E1: an Off that ends without landing gives Power State back to what the projector is, before its record (one
	-- whose standby was written sets its own state: off_window_end)
	if it.kind == "off" and result ~= "landed" then self:off_undo(it) end
	if it.kind == "on" then self:obj("store", "delete", "awol.intent") end
	if it.kind == "off" then self:off_unmark() end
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
	-- the last command wins: a late boot is no longer the failed On's to adopt, and its input step ends if it still
	-- runs; inputs:cancel forgets the wanted input, so this On's is named again
	if self:drop_adopted("superseded by On") and row then self:obj("inputs", "want", opts.input) end
	self.desired = "on"
	local cur = self.intent
	local target = (cur and cur.kind == "on" and cur) or self.next
	if target then   -- duplicates fold (EC R1)
		if row then target.input, target.what = opts.input, row.name end
		-- landed and waiting for the release (PE9), then another input asked: the step runs again, as a new On would
		if row and target == cur and cur.landed_wait then
			cur.landed_wait, cur.applying, cur.step_done = nil, nil, nil
		end
		self.log.info("power: On folded into the running On")
		if target == cur and self.obs == "ON" and row and not cur.applying then self:apply_on() end
		if self.intent == target or self.next == target then self:persist_intent(target) end
		return
	end
	local it = self:new_intent("on", opts, row)
	self.tell_blocked = nil   -- a new command: the proxy is told ON at ready as v1 does, the last command wins
	-- a boot this On takes over is its own (also one an Off met, which Turning Off hides)
	if self.obs == "BOOTING" or self.obs == "SHUTTING_DOWN" then self.outside = false end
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
		-- nothing of the off is out (a fresh read, the wait for 4660, a boot awaited): withdrawn, its timers with it
		self.intent = nil
		self:off_unmark()
		for _, name in ipairs({ "wake", "offretry", "settle" }) do self:disarm(name) end
		self:record(cur, "superseded", "superseded_by_on")
	end
	self:begin_intent(it)
	-- E1: Turning Off ends with the Off; this On meets the projector as it is (an awaited boot: Off, so it wakes; a boot
	-- the Off met: Starting, the On's own power-on at ready)
	if cur then self:off_undo(cur) end
	self:drive()
	-- #127: kept for the update resume only when it outlives this call. An On that ends at once (the projector is on
	-- already, no MAC) was a PersistSetValue and a PersistDeleteValue in one turn, and the SDK promises no order
	-- between the two: values are set from a thread of their own (EC F6), so the set could land last and stay
	if self.intent == it then self:persist_intent(it) end
end

function P:request_off(opts)
	if self.stopped then return end
	opts = type(opts) == "table" and opts or {}
	self.desired = "off"
	self:hold_cancel("a Control4 OFF was received", true)   -- at receipt, not at ready (PE5)
	-- the last command is an Off: a late boot after a failed wake is no longer that On's to adopt (§6.1), so one that
	-- still comes is turned on outside Control4 and nothing turns it off; an adopted input step still running ends
	self.late = nil
	self:drop_adopted("superseded by Off")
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
		self:off_wait_restart(cur)
		return self:refresh("off")
	end
	local it = self:new_intent("off", opts)
	local obs = self.obs
	if cur then
		self.intent = nil
		self:disarm("wake")
		if cur.applying then self:inputs_cancel(cur, "superseded by Off") end
		self:obj("store", "delete", "awol.intent")
	elseif obs == "OFF" then
		-- EC R9: one read; if it answers, the off; else nothing. Also inside a failed wake's late window: Power State
		-- already reads Off, and an Off kept open there would turn off any boot in the next minutes, the remote's too
		it.r9 = true
	end
	-- E1: Turning Off from the receipt when the Off meets a wake or a boot. The Wake-on-LAN that went out cannot be
	-- recalled (EC R6, R8): its boot is awaited for what is left of the wake window and turned off once it is ready; a
	-- boot under way is turned off once it is ready. Nothing is sent before (the normal off path, off_ready).
	if obs == "WAKING" then
		self:wake_over("superseded by Off")
		it.boot, it.await = true, true
	elseif obs == "BOOTING" then
		it.boot = true
	end
	if it.boot then self:set_state("SHUTTING_DOWN", { reason = "off" }) end
	if cur then self:record(cur, "superseded", "superseded_by_off") end
	self:begin_intent(it)
	if it.await then
		local left = (self.wake_started or self:now()) + self.cfg.WAKE_WINDOW_MS - self:now()
		self:arm("wake", math.max(1, left), P.off_await_end)
	end
	self:drive()
	if self.obs == "OFF" then self:poll_soon() end
end

-- What the running intent needs now, given the observed state.
function P:drive()
	local it = self.intent
	if not it or self.stopped or not self.started then return end
	local obs = self.obs
	if not self:address() then
		if it.applying then self:inputs_cancel(it, "no address") end
		return self:end_intent("refused", "no_address", nil, it.kind == "off" and EV.OFF_FAILED or EV.ON_FAILED)
	end
	if it.kind == "off" then
		if obs == "ON" and not it.busy and not it.written then return self:begin_off() end
		if obs == "SHUTTING_DOWN" then return self:off_ready() end   -- E1: the off once the projector can take it
		if obs == "UNREACHABLE" then return self:end_intent("failed", "not_answering", nil, EV.OFF_FAILED) end
		return
	end
	if obs == "UNREACHABLE" and self.moved_away and not it.woke then
		-- #95: the projector is on at an address the driver did not follow; a wake at the bound address would fail
		-- and end Off. Refused, naming the way out (Use This Address); the proxy keeps what it was told
		if it.applying then self:inputs_cancel(it, "the projector moved") end
		return self:end_intent("refused", "moved")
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
		if it.await then   -- E1: the wake this Off cancelled never booted the projector: Turning Off, then Off
			self:set_state("OFF", { reason = "stayed_off" })
			return self:end_intent("landed", "stayed_off")
		end
		-- a boot the Off met (E1) that never became ready by the rule is never_ready, as a BOOTING one
		local never = self.obs == "BOOTING" or it.boot
		return self:end_intent("failed", never and "never_ready" or "no_fresh_answer",
			not never and self:off_waiting() and self:no_answer_detail(it) or nil, EV.OFF_FAILED)
	end
	if self.obs == "WAKING" then
		self:wake_over("the On's deadline passed")
		self:set_state("OFF", { reason = "wake_failed" })
	end
	if it.applying then self:inputs_cancel(it, "the On's deadline passed") end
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
	-- #124: an Off was waiting when the driver stopped: recorded as dropped, never resumed. A marker past MARK_MAX_S
	-- (an older build ran meanwhile, which leaves the key alone) is no news and only goes
	local mark = self:obj("store", "get", "awol.off_wait")
	if mark ~= nil then
		self:off_unmark()
		if type(mark) == "table" and self:epoch() - (tonumber(mark.at) or 0) <= MARK_MAX_S then
			self:record({ kind = "off", from = "resume" }, "refused",
				dit == "DIT_UPDATING" and "expired" or "dropped_at_start")
		end
	end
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
			local report_ms, input_ms = self:read_delays()   -- PE2, PE7: read when the On is resumed
			self:begin_intent({ kind = "on", input = saved.input, what = row and row.name or nil, from = "resume",
				started = now - (now_e - saved.received) * 1000, received = saved.received,
				deadline = now + (saved.deadline - now_e) * 1000, no_wake = saved.kind == "input",
				report_ms = report_ms, input_ms = input_ms })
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

function P:hint(kind, how)
	if self.stopped or not self.started then return end
	if kind == "address" then
		if how == "follow" then return self:address_followed() end   -- V47: the same projector, the state is kept
		return self:address_changed()
	end
	if kind == "identity" then return self:drive() end
	self:poll_soon()
end

function P:stop()
	if self.stopped then return end
	self.stopped = true
	for _, name in ipairs(TIMERS) do self:disarm(name) end
	self.hold = nil
	self:wake_over("the driver stopped")
end

function P:state()
	local it = self.intent
	return self:state_extras({
		observed = self.obs, desired = self.desired, since = self.since, since_epoch = self.since_epoch,
		word = M.WORDS[self.obs], outside = self.outside, will_wake = self.next ~= nil,
		wake_failed_at = self.wake_failed_at, off_path = self.cfg.POWER_OFF_PATH,
		intent = it and { kind = it.kind, input = it.input, deadline = it.deadline, started = it.started } or nil,
		off_waits = self:off_waiting() or nil,   -- #124: an Off is waiting for the projector (Status says so)
	})
end

function P:ready()
	return self.obs == "ON"
end

return M
