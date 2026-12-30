-- The sequences of the power machine and its polling (docs/v1-design.md §6.1, §6.6; power-timing-design.md
-- §4, §7), split from projector/power.lua, whose object they extend: power.lua's header holds the
-- contract, the rules and the interface. The evidence is in power_evidence.lua and the hold of the
-- proxy ON in power_hold.lua. install(P) adds these methods to power's object; nothing here is called
-- from outside power.lua.

local pjlink = require("projector.pjlink")

local M = {}

-- §3.7's power events.
M.EVENT = { POWERED_ON = 1, POWERED_OFF = 2, ON_OUTSIDE = 3, OFF_OUTSIDE = 4, ON_FAILED = 5, OFF_FAILED = 6 }
local EV = M.EVENT

local S = {}

-- The wake ----------------------------------------------------------------------------------

function S:begin_wake()
	local it = self.intent
	it.woke = true
	local mac = self:obj("identity", "mac")
	if not mac then return self:end_intent("refused", "no_mac", nil, EV.ON_FAILED) end
	if self:obj("identity", "held") then return self:end_intent("refused", "identity_held", nil, EV.ON_FAILED) end
	if self:guarded(it) then
		return self:end_intent("refused", "startup_guard", { after_start_ms = it.started - self.start_at })
	end
	-- An On resumed after an update keeps the wake window counted from its receipt, not from the
	-- update (V20: until its deadline); one whose window has passed sends nothing more.
	local window = self.cfg.WAKE_WINDOW_MS - (it.from == "resume" and self:now() - it.started or 0)
	if window < 1 then
		return self:end_intent("failed", "no_answer", { after_ms = self:now() - it.started, packets = 0 }, EV.ON_FAILED)
	end
	local ok, why = self:obj("wol", "start", mac)
	if not ok and not self:obj("wol", "running") then
		return self:end_intent("failed", "wake_not_sent", { why = why }, EV.ON_FAILED)
	end
	self.wake_failed_at, self.wake_started = nil, self:now()
	self:stage_reset("wake")   -- the timeline of the Power-On Timing row runs from the first packet
	self:stage_mark("wake")
	self.wake_open = true
	self:addr("proven")        -- a state-changing line goes out (AF4)
	self:addr("wake_started")  -- T2's two searches
	self:set_state("WAKING", { reason = "wake" })
	self:arm("wake", math.min(window, it.deadline - self:now()), S.wake_window_end)
	self:poll_now()
end

function S:wake_window_end()
	local it = self.intent
	if self.obs ~= "WAKING" or not it or it.kind ~= "on" then return end
	local packets = self:obj("wol", "count")
	self:wake_over("no answer in the wake window")   -- also ends the address module's wake searches
	local seen = self:bump_wake("failed")
	self.wake_failed_at = self:epoch()
	-- the command ends now; a boot within LATE_ADOPT_MS is still taken as this On's (§6.1)
	self.late = { until_ms = self:now() + self.cfg.LATE_ADOPT_MS, intent = it }
	self:set_state("OFF", { reason = "wake_failed" })
	self:end_intent("failed", "no_answer", { after_ms = self:now() - self.wake_started, packets = packets,
		woke_before = (tonumber(seen.ok) or 0) > 0 }, EV.ON_FAILED)
end

-- The projector answers after a silence (or at a start).
function S:came_up(from, pj_answered)
	if from == "WAKING" then
		self:wake_over("a server answered")
		self:bump_wake("ok")
	end
	local it = self.intent
	if it and it.kind == "off" then return self:off_met_answer(from) end
	-- #95: Not Answering because the projector had moved (power_evidence silence_confirmed): it answers again, at the
	-- bound address or at the one the dealer's click followed, and it was on all along: On, with no power event
	if from == "UNREACHABLE" and self.moved_away and not it then
		self.moved_away = nil
		return self:back_on("moved")
	end
	local ours = it ~= nil or from == "WAKING"
	local late = self.late
	self.late, self.adopted = nil, nil   -- an adoption whose boot went off before ready is not this boot's
	if not ours and late and self:now() <= late.until_ms then
		self.adopted, ours = late.intent, true
		self.log.info("power: the projector came up after the failed wake: taken as that On's")
	end
	self.outside = not ours
	if from == "UNKNOWN" and self:found_now() then return self:become_ready("found") end
	-- the timeline: a wake keeps its own start; any other boot is timed from its first answer (§4.2)
	if not (from == "WAKING" and self.stage_kind == "wake") then self:stage_reset("first_answer") end
	self:stage_mark("up")
	if pj_answered then self:stage_mark("pjlink") end
	self:set_state("BOOTING", { reason = from == "WAKING" and "answer" or "came_up", outside = self.outside })
	self:check_ready()
end

-- E1 (#47): the projector answers while an Off runs (the boot of the wake the Off cancelled, in its window or after
-- it, from Turning Off: contact_up; a projector found answering at a start, or by EC R9's read of one believed off).
-- That answer is evidence for the off, never On: no BOOTING, no proxy ON, no Powered On, no boot timed "from the first
-- answer" (turned on outside Control4). Turning Off, and the off once the projector is ready by the rule (a projector
-- found already answering: at once).
function S:off_met_answer(from)
	local it = self.intent
	self.late, self.outside = nil, false
	it.boot = not (from == "UNKNOWN" and self:found_now())
	it.await = nil
	-- a boot met late in the Off's span (a slow boot of the wake it cancelled, near the Off's deadline) keeps the time
	-- to be ready by the rule and to take the standby once 4660 opens; ended never_ready before, it would be left on (R6)
	local need = self:now() + self.cfg.BOOT_WINDOW_MS + (tonumber(self.cfg.OFF_K01_WAIT_MS) or 0)
	if it.boot and it.deadline < need then
		it.deadline = need
		self:arm("deadline", need - self:now(), self.intent_deadline)
	end
	self:set_state("SHUTTING_DOWN", { reason = "off" })
	self:off_ready()
end

-- An Off in Turning Off whose standby (or shutdown) is not written yet goes on when the projector can take it (E1):
-- once something answered since the last silence and, after a boot the Off met, once readiness.decide says ready
-- (the rule that would have made that boot On, §4.20); the settle timer asks again when the rule can change by itself,
-- a contact (contact_up) when only evidence can. A wait for 4660 or a read in flight (busy) is left alone.
function S:off_ready()
	local it = self.intent
	if not it or it.kind ~= "off" or self.obs ~= "SHUTTING_DOWN" or it.written or it.busy then return end
	if not self.first_up then return end   -- the boot is awaited: nothing answers yet
	if it.boot then
		local ready, x = self:ready_now()
		if not ready then
			if x and x > 0 then self:arm("settle", x, S.off_ready) end
			return
		end
		it.boot = nil
		self:disarm("settle")
		self.log.info("power: the projector is ready: the off goes")
	end
	self:begin_off()
end

-- The wake window of the wake an Off cancelled ended with no answer (E1). Power State stays Turning Off and the Off
-- runs on to its deadline (LATE_ADOPT_MS from its receipt, as the late window of a failed wake, §6.1): a slow boot of
-- that Wake-on-LAN is still turned off through the normal off path (contact_up, off_met_answer), never reported as
-- turned on outside Control4 nor left on after a Room Off (EC R6), and Power State never goes back to Off before the
-- Off's record (the review of beta 2: Off here, then Turning Off again at the boot's answer). With no boot the Off
-- lands stayed_off at its deadline, Turning Off and then Off (power.lua intent_deadline).
function S:off_await_end()
	local it = self.intent
	if not it or it.kind ~= "off" or not it.await or self.obs ~= "SHUTTING_DOWN" then return end
	self.log.info("power: no answer in the wake window the Off cancelled: Turning Off until the Off's deadline, for a "
		.. "late boot of that Wake-on-LAN")
end

-- Power State back to what the projector is when an Off ends without writing its off (E1): failed, refused, or
-- superseded by a newer On, never landed. An awaited boot that never answered: Off, as before the wake (a newer On
-- wakes it again). A boot the Off met and never let be On: Starting, and ready by the rule as any boot. Else On. With
-- no address the caller says Unknown itself; an off that was written sets its own state (off_window_end).
function S:off_undo(it)
	if it.written or self.obs ~= "SHUTTING_DOWN" or not self:address() then return end
	if it.await then return self:set_state("OFF", { reason = "off_not_sent" }) end
	if not self.first_up then   -- the contact record restarted under the Off (a follow): read again, as at a start
		self.resolve = { before = self.announced and "on" or "off", start = false }
		return self:set_state("UNKNOWN", { reason = "off_not_sent" })
	end
	if it.boot then
		self:set_state("BOOTING", { reason = "off_not_sent", outside = self.outside })
		return self:check_ready()
	end
	self:back_on("off_not_sent")
end

-- On again after an Off that did not land. Powered On fires when the projector had not been announced On since it
-- was last off (a boot the Off met, which Turning Off kept from being On), as become_ready would have; at a start, as
-- awol.seen says (§6.1). The proxy follows set_state's rules (a cancelled hold's block included, TR2).
function S:back_on(reason)
	local r, evs = self.resolve, {}
	if r then
		if r.before ~= nil and r.before ~= "on" then evs[1] = EV.POWERED_ON end
	elseif not self.announced then
		evs[1] = EV.POWERED_ON
	end
	self.announced = true
	self:set_state("ON", { reason = reason, events = evs })
end

-- Ready by readiness.decide (§4.20): the rule says now, or says when it can change by itself; with only
-- evidence able to change it the next contact asks again.
function S:check_ready()
	if self.obs ~= "BOOTING" or not self.first_up then return end
	local ready, x = self:ready_now()
	if ready then return self:become_ready(x) end
	if x and x > 0 then self:arm("settle", x, S.check_ready) end
end

-- BOOT_WINDOW_MS in BOOTING with 4660 up and PJLink never answering: ready by 4660.
function S:boot_window_end()
	if self.obs == "BOOTING" and self.quiet == nil and self.k01_up then
		self:become_ready("ready_4660")
	end
end

function S:become_ready(reason)
	local r = self.resolve
	local it = self.intent
	local evs = {}
	if r then
		-- at a start: as awol.seen says; outside only when no awol.intent was found and no On runs
		if r.before ~= nil and r.before ~= "on" then
			evs[1] = EV.POWERED_ON
			if not r.intent and not (it and it.kind == "on") then evs[2] = EV.ON_OUTSIDE end
		end
	else
		evs[1] = EV.POWERED_ON
		if self.outside then evs[2] = EV.ON_OUTSIDE end
	end
	self.announced = true
	if it and it.kind == "on" then it.powered = not r or it.woke end
	self:stage_mark("ready")
	self:set_state("ON", { reason = reason, events = evs, outside = self.outside })
	-- the outside record goes with Turned On Outside Control4, never with a Control4 On's own change
	if evs[2] == EV.ON_OUTSIDE then
		self:record({ kind = "on", from = "outside" }, "landed", r and "found_on" or "outside")
	end
	if it then return self:drive() end
	local a = self.adopted
	self.adopted = nil
	if not a then return end
	self.adopting = a   -- the next Control4 command cancels it (drop_adopted)
	self:apply_steps(a, function(res)
		if self.adopting == a then self.adopting = nil end
		self.log.info("power: the late On's input: %s", tostring(res))
	end)
end

-- The last command wins (the review of beta 2): a Control4 On or Off ends a late boot's adoption (§6.1), whether it
-- waits for ready or its input step runs. That step is cancelled (inputs:cancel, which also forgets the wanted
-- input), and one still in its picture step never starts its input step. True when a step was cancelled.
function S:drop_adopted(why)
	self.adopted = nil
	local a = self.adopting
	if not a then return false end
	self.adopting, a.dropped = nil, true
	self.log.info("power: the late On's input step ends: %s", why)
	self:inputs_cancel(a, why)
	return true
end

-- picture:after_power_on (inside a power-on only), then inputs:apply when an input was asked.
--
-- H3 (#55, #61; docs/projector-driver-design.md §12): the picture gets still(), for an unblank it deferred because
-- PJLink could not be used at ready: true (it may run now), nil (wait: this power-on's input step still runs, so the
-- deferred read never falls between the input's sets and read-backs, power-timing §7.2) or false (drop: the power
-- state is no longer On, a newer power intent started, or a newer command dropped this adopted step). So no list of
-- the places that cancel it has to stay complete. "Started" means started since these steps began, whether that intent
-- still runs or has ended already (an Off that failed path_unusable, an On met by a projector already on): the
-- generation power.lua bumps at each new or begun intent.
function S:apply_steps(it, done)
	local input_running = false
	local gen = self.intent_gen
	local function still()
		if self.stopped or it.dropped or self.obs ~= "ON" then return false end
		if self.intent_gen ~= gen then return false end
		if self.intent ~= nil and self.intent ~= it then return false end
		if input_running then return nil end
		return true
	end
	local function input_step()
		if it.dropped then return end   -- an adopted step a newer command ended in its picture step (drop_adopted)
		if it.input == nil then return done(nil) end
		-- the power-on profile of PT6 (inputs.lua); the dealer's Input Delay (s), read when the On was received,
		-- goes with it (power-timing §10.3: pre_set_ms = INPUT_AFTER_READY_MS + it.input_ms)
		input_running = true
		self:obj("inputs", "apply", it.from == "resume" and "resume" or "power", function(...)
			input_running = false
			return done(...)
		end, { input_ms = it.input_ms or 0 })
	end
	if it.powered ~= false and self.cfg.UNBLANK_ON_POWER_ON and self.ctx.picture then
		local called = false
		self:obj("picture", "after_power_on", function()
			if called then return end
			called = true
			input_step()
		end, still)
	else
		input_step()
	end
end

function S:apply_on()
	local it = self.intent
	it.applying = true
	self:when_identified(function()
		if self.intent ~= it then return end
		if self:obj("identity", "held") then return self:end_intent("refused", "identity_held", nil, EV.ON_FAILED) end
		if not it.powered then it.powered = false end
		self:apply_steps(it, function(res, detail)
			if self.intent ~= it or self.stopped or it.cancelling then return end
			it.step_done = true
			local d = { woke = it.woke or false, input = it.what, input_result = res, input_detail = detail }
			local info = { input = it.what, input_result = res }
			local landed_at
			if type(detail) == "table" then
				d.sets, d.held, d.seen = detail.sets, detail.held, detail.seen
				landed_at = tonumber(detail.landed_at)   -- the read-back's own time (inputs.lua), not the hold read's
				if detail.reverted ~= nil then d.reverted, info.reverted = detail.reverted, detail.reverted end
			end
			-- a revert landed first: the row says the input came, then went
			if res == "landed" or d.reverted ~= nil then
				self:stage_mark("input_landed", landed_at, info)
			elseif res ~= nil then
				self:stage_note(info)
			end
			if d.reverted ~= nil then   -- the hold read saw another input: nothing is sent again (V43)
				return self:end_intent("failed", "input_reverted", d, EV.ON_FAILED)
			end
			if res == nil or res == "landed" then
				-- an On resumed after an update woke the projector before it (V20): ready, not already on
				local reason = (it.woke or it.from == "resume") and "ready" or "already_on"
				d.report_s = it.report_s   -- the release came before the input did (PE10): the delay is named here
				if self.hold then   -- landed waits for the release; accepted and failed end at once
					it.landed_wait = { reason = reason, detail = d }
					return
				end
				return self:end_intent("landed", reason, d)
			end
			if res == "accepted" then return self:end_intent("accepted", "input_not_confirmed", d) end
			self:end_intent("failed", "input_failed", d, EV.ON_FAILED)
		end)
	end)
end

-- The input step ends because of what this machine decided: inputs:cancel tells the step's own caller
-- ("failed", cancelled) at once, which must not end the On with the step's reason before the reason that
-- cancelled it does.
function S:inputs_cancel(it, why)
	it.cancelling = true
	self:obj("inputs", "cancel", why)
	it.cancelling = nil
end

-- Identity before action (EP rule 4): a state-changing step waits for the check after a silence.
function S:when_identified(fn)
	if not self.ctx.identity then return fn() end
	local v = self:obj("identity", "verdict")
	if v ~= nil and v ~= "unknown" then return fn() end
	self.waiters[#self.waiters + 1] = fn
	self:check_identity()
end

function S:check_identity()
	if self.checking or not self.ctx.identity then return end
	self.checking = true
	self:obj("identity", "check", function()
		if self.stopped then return end
		self.checking = false
		local list = self.waiters
		self.waiters = {}
		for _, fn in ipairs(list) do self:try("identity waiter", fn) end
	end)
end

-- The identity strings, once per session, at the first PJLink answer (§6.1).
function S:read_strings()
	self.strings_done = true
	local want = { { "INF2_Q", "model" }, { "SVER_Q", "sver" }, { "NAME_Q", "name" }, { "CLSS_Q", "clss" } }
	local got, left = {}, #want
	for _, w in ipairs(want) do
		self:submit({ op = "identity_read", kind = "query", prio = "poll", key = "power_id_" .. w[2],
			pjlink = pjlink.line(w[1]), changes_state = false, done = function(result)
				if self.stopped then return end
				local reply = type(result) == "table" and result.reply or nil
				if type(reply) == "table" and reply.value and not reply.err then got[w[2]] = reply.value end
				left = left - 1
				if left == 0 then self:obj("identity", "strings", got) end
			end })
	end
end

-- The off (§6.6) -----------------------------------------------------------------------------

function S:begin_off()
	local it = self.intent
	local op, server = self:off_op()
	if self:obj("identity", "held") then return self:end_intent("refused", "identity_held", nil, EV.OFF_FAILED) end
	local ok, why = self:usable(server, op)
	if not ok then   -- no switch to the other path: a different meaning (EP rule 9)
		return self:end_intent("failed", "path_unusable", { server = server, why = why }, EV.OFF_FAILED)
	end
	it.busy = true
	self:when_identified(function()
		if self.intent ~= it then return end
		if self:obj("identity", "held") then return self:end_intent("refused", "identity_held", nil, EV.OFF_FAILED) end
		if self:fresh() then return self:send_off(it) end
		self:fresh_read(it)
	end)
end

function S:fresh_read(it)
	it.reads = (it.reads or 0) + 1
	if it.reads > 2 then
		-- AF26: an Off whose reads failed while a follow is under way waits for it instead of failing; the
		-- contact record then restarted (forget moved the generation), so the Off reads again once, from the start
		local gen = self.gen
		return self:settled_then(function()
			if self.stopped or self.intent ~= it then return end
			if self.gen ~= gen and not it.followed then
				it.followed, it.reads, it.busy = true, 0, false
				return self:drive()
			end
			if self:off_waits_for_pjlink(it) then return end
			-- cause: the reads' reason key (PJLink held, switched off, a password), for the text (§10.2)
			self:end_intent("failed", "no_fresh_answer", self:no_answer_detail(it), EV.OFF_FAILED)
		end)
	end
	self:submit({ op = "input_read", kind = "query", prio = "user", key = "power_fresh",
		pjlink = pjlink.line("INPT_Q"), changes_state = false, done = function(result, info)
			if self.stopped or self.intent ~= it then return end
			local reason = (type(info) == "table" and info.reason) or (type(result) == "table" and result.reason)
			if reason then it.read_reason = reason end
			-- Turning Off with nothing written (E1: a boot the Off met, the wait for 4660) reads on as On does
			if self.obs ~= "ON" and self.obs ~= "SHUTTING_DOWN" then
				it.busy = false
				return self:drive()
			end
			if self:fresh() then return self:send_off(it) end
			if self.quiet then   -- going quiet: the silence confirmation ends this Off
				it.busy = false
				return
			end
			self:fresh_read(it)
		end })
end

function S:send_off(it)
	local op, server = self:off_op()
	it.attempts, it.busy, it.sent_at = (it.attempts or 0) + 1, true, self:now()
	local job = { op = op, kind = self:kind_of(op), prio = "user", key = "power", changes_state = true,
		done = function(result, info) self:off_done(it, result, info) end }
	if server == "k01" then
		job.k01 = "power_off"
		job.deadline = self.last_answer + self.cfg.FRESH_READ_MS   -- not started by then: not sent
	else
		job.pjlink = pjlink.line("POWR_OFF_FULL")
	end
	self:set_state("SHUTTING_DOWN", { reason = "off" })
	local id = self:submit(job)
	if it.busy then it.job = id end
end

function S:off_done(it, result, info)
	if self.stopped or self.intent ~= it then return end
	it.job, it.busy = nil, false
	result = type(result) == "table" and result or { outcome = "error", written = false }
	if result.written then
		it.written, it.written_at, it.reply = true, self:now(), result.outcome
		self:off_unmark()   -- sent: no longer waiting (#124)
		self:disarm("deadline")
		self.log.info("power: the off was written (%s): watching for silence; never sent again", tostring(result.outcome))
		self:arm("offwin", self.cfg.OFF_WINDOW_MS, S.off_window_end)
		self:arm("offhold", self.cfg.OFF_MIN_HOLD_MS, S.check_off_done)
		self:confirm_begin(it, result)   -- power_confirm.lua: the OK of the power-off dialog, never a new command
		if self.next then self:refresh("will_wake") end
		return self:schedule_poll()
	end
	-- E1 (#47): nothing reached the projector, and Power State stays Turning Off while the off tries again or waits for
	-- 4660. Beta 1 set On here, and the wait for 4660 tried again every POLL_TRANSITION_MS: Turning Off and On
	-- alternated until 4660 opened. The state goes back only when the Off ends without landing (end_intent, off_undo).
	if it.cancel_requested then return self:end_intent("superseded", "superseded_by_on") end
	if self:off_waits_for_k01(it, result) then return end
	-- Going quiet (as fresh_read): the silence confirmation lands this Off already off (now, when it came while the
	-- standby was out), an answer resumes it. Only a silence another exchange saw before this result counts, and the Off
	-- waits on it once: the queue reports a result to note() before done(), in the same turn, so a standby whose own
	-- connect timed out (or was refused, with STANDBY_LOOKS refused) has just set `quiet` to now itself, and waiting on
	-- that while PJLink answers sent the standby again at every answer until the Off's deadline (review of beta 2). That
	-- silence is the connect's: the one retry below, then not_sent, as beta 1.
	if self.quiet and self.obs == "SHUTTING_DOWN"
		and (self.confirmed or (self.quiet < self:now() and not it.quiet_waited)) then
		it.busy = false
		if self.confirmed then return self:check_off_done() end
		it.quiet_waited = true
		return
	end
	if (it.attempts or 0) < 2 and self.obs == "SHUTTING_DOWN" then   -- nothing reached the projector: one more
		it.reads = 0
		return self:begin_off()
	end
	self:end_intent("failed", "not_sent", { outcome = result.outcome, why = type(info) == "table" and info.why or nil,
		waited_ms = it.k01_since and self:now() - it.k01_since or nil }, EV.OFF_FAILED)
end

-- The standby is a 4660 frame, and in a boot the 4660 app opens after PJLink does (UNIT, 2026-12-03: PJLink answers
-- 41 to 43 s after the wake; 4660 answered once, at 58 s, and not within 60 s in the other eight). A projector that
-- is ready by its first PJLink answer therefore has a stretch in which a Control4 Off meets a refused 4660. That
-- connect wrote nothing, so the toggle can be tried again with no risk (EP P16 is about a frame that was written):
-- the Off waits for 4660, trying again every POLL_TRANSITION_MS, for OFF_K01_WAIT_MS from the first refusal, and
-- then fails not_sent as before. Power State reads Turning Off meanwhile (E1: from the Off until it lands; beta 1 read
-- On between the tries, #47). Only a refused connect waits: a silent address, an expired job or another failure keeps
-- the one retry.
function S:off_waits_for_k01(it, result)
	if result.outcome ~= "refused" or self:off_op() ~= "power_off" or self.obs ~= "SHUTTING_DOWN" then return false end
	local now = self:now()
	it.k01_since = it.k01_since or now
	local wait = tonumber(self.cfg.OFF_K01_WAIT_MS) or 0
	if now - it.k01_since >= wait then return false end
	-- #55: the Off's span (LATE_ADOPT_MS) covers the whole wait and the standby after it
	local need = it.k01_since + wait + self.cfg.FRESH_READ_MS + self.cfg.POLL_TRANSITION_MS
	if it.deadline < need then
		it.deadline = need
		self:arm("deadline", need - now, self.intent_deadline)
	end
	it.busy = true   -- drive() leaves the Off alone until the timer says so
	if not it.k01_waiting then self.log.info("power: 4660 is not open yet: the off waits for it") end
	it.k01_waiting = true
	self:off_wait_began(it)
	self:arm("offretry", self.cfg.POLL_TRANSITION_MS, S.off_retry)
	return true
end

-- #55 (2026-12-14): after a fast off and on the projector's PJLink server can accept connections and greet no one for
-- minutes (01:13 to 01:18 and 01:55 to 01:57 that night), while 4660 has not opened yet. An Off in that stretch has no
-- fresh answer, and the standby is a toggle that is never sent without one, so beta 1 to 2.2 ended it failed
-- no_fresh_answer and the projector stayed on. Nothing was written, so the Off can wait with no risk: it reads again
-- every OFF_PJLINK_RETRY_MS, for OFF_PJLINK_WAIT_MS from the first failed pair of reads, and is sent at the first fresh
-- answer. Power State stays what it was (On, or Turning Off in a wait for 4660); a newer On ends it superseded, the
-- projector going off by other means lands it, and past the wait it fails no_fresh_answer as before (detail.waited_ms).
function S:off_waits_for_pjlink(it)
	local wait = tonumber(self.cfg.OFF_PJLINK_WAIT_MS) or 0
	-- On (the reads before the standby) or Turning Off with nothing written (the wait for 4660, a boot the Off met)
	if wait <= 0 or (self.obs ~= "ON" and self.obs ~= "SHUTTING_DOWN") or it.written then return false end
	local now = self:now()
	it.pj_since = it.pj_since or now
	if now - it.pj_since >= wait then return false end
	-- the Off's span covers the wait and one more pair of reads and the standby after it
	local need = it.pj_since + wait + self.cfg.FRESH_READ_MS + (tonumber(self.cfg.OFF_PJLINK_RETRY_MS) or 0)
	if it.deadline < need then
		it.deadline = need
		self:arm("deadline", need - now, self.intent_deadline)
	end
	it.busy = true   -- drive() leaves the Off alone until the timer says so
	it.k01_since = nil   -- a wait for 4660 starts again after this one: the two waits never share a budget
	if not it.pj_waiting then self.log.info("power: PJLink gives no answer: the off waits and goes at the first") end
	it.pj_waiting = true
	self:off_wait_began(it)
	self:arm("offretry", tonumber(self.cfg.OFF_PJLINK_RETRY_MS) or self.cfg.POLL_TRANSITION_MS, S.off_retry)
	return true
end

function S:off_retry()
	local it = self.intent
	if not it or it.kind ~= "off" or it.written or not (it.k01_waiting or it.pj_waiting) then return end
	it.busy, it.reads = false, 0
	self:drive()   -- begin_off in Turning Off (off_ready); in another state what that state needs
end

-- #124: an Off waits for PJLink or for 4660 and its standby is not written: Status says so.
function S:off_waiting()
	local it = self.intent
	return it ~= nil and it.kind == "off" and not it.written and (it.pj_waiting or it.k01_waiting) and true or false
end

-- A wait begins: the marker awol.off_wait, with which the next start records an Off that a restart cut off. The Off is
-- never resumed: after a restart nothing says that nobody has used the projector since, and the standby is a toggle.
-- The marker goes when the standby is written (off_done) and when the Off ends (end_intent, request_on).
function S:off_wait_began(it)
	if it.marked then return end
	it.marked = true
	self:off_mark()
	self:refresh("off_waiting")
end

function S:off_mark() self:obj("store", "put", "awol.off_wait", { at = self:epoch() }) end

function S:off_unmark() self:obj("store", "delete", "awol.off_wait") end

-- A second Off during a wait: the user asked again, so the wait's budget starts again, and the Off's span with it.
function S:off_wait_restart(it)
	if it.written or not it.marked then return end
	local c, now, need = self.cfg, self:now(), it.deadline
	if it.pj_since then
		it.pj_since = now
		need = math.max(need, now + c.OFF_PJLINK_WAIT_MS + c.FRESH_READ_MS + c.OFF_PJLINK_RETRY_MS)
	end
	if it.k01_since then
		it.k01_since = now
		need = math.max(need, now + c.OFF_K01_WAIT_MS + c.FRESH_READ_MS + c.POLL_TRANSITION_MS)
	end
	if need > it.deadline then
		it.deadline = need
		self:arm("deadline", need - now, self.intent_deadline)
	end
	self:off_mark()
	self.log.info("power: asked again: the Off's wait starts again")
end

-- What no_fresh_answer's record carries (§10.2): the pairs' reads, why they had no answer, the path and the wait.
function S:no_answer_detail(it)
	local since = it.pj_since or it.k01_since
	return { reads = math.min(it.reads or 0, 2), cause = it.read_reason, path = self.cfg.POWER_OFF_PATH,
		waited_ms = since and self:now() - since or nil }
end

function S:check_off_done()
	if self.obs ~= "SHUTTING_DOWN" or not self.confirmed then return end
	local it = self.intent
	-- E1: the boot of the wake an Off cancelled has not answered yet; its silence is the boot's, not the off's landing
	if it and it.kind == "off" and it.await then return end
	-- the hold timer comes back for a written off, and off_done for one still out; one that wrote nothing and has
	-- nothing out (Turning Off while it waits for 4660 or for a boot to be ready, E1) has nothing to hold for: the
	-- projector went off by itself
	local t0 = it and (it.written_at or (it.job and it.sent_at))
	if t0 and self:now() - t0 < self.cfg.OFF_MIN_HOLD_MS then return end
	self:went_off("SHUTTING_DOWN")
end

function S:off_window_end()
	local it = self.intent
	if not it or it.kind ~= "off" or not it.written or self.obs == "OFF" then return end
	if self.quiet and not it.grace then   -- silence has begun: give it the time to be confirmed
		it.grace = true
		return self:arm("offwin", self.cfg.CONFIRM_SILENCE_MS + self.cfg.POLL_TRANSITION_MS, S.off_window_end)
	end
	local detail = self:off_detail(it, { after_ms = self:now() - it.written_at, path = self.cfg.POWER_OFF_PATH,
		reply = it.reply })
	if self.refused_since and (not self.last_up or self.last_up < self.refused_since) then
		-- refusing, not silent (STANDBY_LOOKS says silent): not answering as a projector
		self:set_state("UNREACHABLE", { reason = "refused" })
		return self:end_intent("failed", "refusing", detail, EV.OFF_FAILED)
	end
	if self.obs == "SHUTTING_DOWN" then self:back_on("off_failed") end
	self:end_intent("failed", "still_answering", detail, EV.OFF_FAILED)
end

function S:went_off(from)
	local it = self.intent
	local ours = it ~= nil and it.kind == "off"
	self:obj("transport", "k01_close", "the projector is off")
	local r, evs = self.resolve, {}
	if r then
		if r.before == "on" then
			evs[1] = EV.POWERED_OFF
			if not ours then evs[2] = EV.OFF_OUTSIDE end
		end
	elseif self.announced then
		evs[1] = EV.POWERED_OFF
		if not ours then evs[2] = EV.OFF_OUTSIDE end
	end
	self.outside = not ours and not r and self.announced
	self.announced = false
	self:set_state("OFF", { reason = from == "SHUTTING_DOWN" and "silence" or "silent", events = evs,
		outside = self.outside })
	-- the outside record goes with Turned Off Outside Control4, never with a Control4 Off's own change
	if evs[2] == EV.OFF_OUTSIDE then
		self:record({ kind = "off", from = "outside" }, "landed", r and "found_off" or "outside")
	end
	if not it then return end
	if ours then
		if it.job then self:obj("queue", "cancel", it.job, "the projector is already off") end
		return self:end_intent("landed", it.written and "silence" or "already_off",
			self:off_detail(it, { path = it.written and self.cfg.POWER_OFF_PATH or nil }))
	end
	if from == "BOOTING" or from == "ON" then   -- EP R3: turned off again; not a wake to repeat
		if it.applying then self:inputs_cancel(it, "the projector went off") end
		return self:end_intent("failed", "turned_off_again", nil, EV.ON_FAILED)
	end
	self:drive()
end

-- Polling (§6.1) -----------------------------------------------------------------------------

function S:poll_interval()
	local c, obs = self.cfg, self.obs
	if self.quiet and not self.confirmed and obs ~= "WAKING" then return c.POLL_TRANSITION_MS end
	if obs == "ON" then return c.POLL_ON_MS end
	if obs == "OFF" then return self.intent and c.POLL_TRANSITION_MS or c.POLL_OFF_MS end
	if obs == "UNREACHABLE" then return self.backoff or c.POLL_BACKOFF_MS end
	return c.POLL_TRANSITION_MS
end

function S:schedule_poll()
	if self.stopped or not self.started or self.poll_busy then return end
	if not self:address() then return self:disarm("poll") end
	local now = self:now()
	local due = math.max(now + 1, (self.poll_started or now) + self:poll_interval())   -- every n ms, start to start
	if self.timers.poll and self.poll_due and self.poll_due <= due then return end
	self:arm("poll", due - self:now(), S.poll_now)
	self.poll_due = due
end

function S:poll_soon()
	local now = self:now()
	if self.last_soon and now - self.last_soon < self.cfg.POLL_TRANSITION_MS then return self:schedule_poll() end
	self.last_soon = now
	self:poll_now()
end

-- Which exchange reads the projector now, with no side effect: PJLink's INPT ? while the state expects it to
-- answer, usable and not refusing; else a 4660 probe. Shared by the poll and by probe_now (G11): in OFF,
-- WAKING and UNREACHABLE this says "a probe", and the poll's own alternation below does not touch it.
function S:pjlink_readable()
	return self:usable("pjlink", "input_read") and not self.pj_refused
end

function S:read_pjlink()
	local obs = self.obs
	if obs == "OFF" or obs == "WAKING" or obs == "UNREACHABLE" then return false end
	return self:pjlink_readable()
end

function S:read_job(by_pjlink, prio)
	prio = prio or (self.intent and "seq" or "poll")
	if by_pjlink then
		return { op = "input_read", kind = "query", prio = prio, key = "power_read", pjlink = pjlink.line("INPT_Q"),
			changes_state = false }
	end
	return { op = "probe", kind = "probe", prio = prio, key = "power_probe", k01 = "probe", changes_state = false }
end

-- The states in which nothing is known to answer: the poll reads PJLink's INPT ? and the 4660 probe in turn.
-- Measured 2026-12-03 (nine wakes): PJLink first answers 41 to 43 s after the wake, and 4660 answered once, at
-- 58 s, and not within 60 s in the other eight; a poll that looked at 4660 alone would end a wake at the 4660
-- time, or at the wake window with PJLink up since 42 s, and would take a projector turned on from the remote for
-- off while PJLink answers. A refused or silent PJLink costs one connect that ends at once or at CONNECT_MS and
-- sends nothing (an idle or silent unit holds no thread); "up" from either server ends the state.
local ALTERNATING = { UNKNOWN = true, OFF = true, WAKING = true, UNREACHABLE = true }

-- The poll's own read; what belongs to the poll alone is here: the alternation of the states above, a probe lets
-- the next poll try PJLink again, and a watched Off closes the kept link to see the standby.
function S:poll_job()
	local obs = self.obs
	local read
	if ALTERNATING[obs] then
		self.alt = not self.alt
		read = self.alt and self:pjlink_readable()
	else
		read = self:read_pjlink()
	end
	if read then return self:read_job(true) end
	self.pj_refused = false   -- the next poll reads PJLink again
	local it = self.intent
	if obs == "SHUTTING_DOWN" and it and it.written and not it.job then
		-- a probe on the kept link proves nothing: a fresh connect shows whether the standby took
		self:obj("transport", "k01_close", "a fresh connect to see the off")
	end
	return self:read_job(false)
end

function S:poll_now()
	if self.stopped or not self.started or self.poll_busy or not self:address() then return end
	self:disarm("poll")
	local job = self:poll_job()
	local gen = self.poll_gen
	self.poll_busy, self.poll_started = true, self:now()
	-- a read begun before an address change or a follow is over for the poll (its result is dropped as another
	-- host's by note when the transport says so)
	job.done = function(result)
		if gen == self.poll_gen then self:poll_done(result) end
	end
	self:submit(job)
end

function S:poll_done(result)
	self.poll_busy = false
	if self.stopped then return end
	if self.obs == "UNREACHABLE" then
		self.backoff = math.min((self.backoff or self.cfg.POLL_BACKOFF_MS) * 2, self.cfg.POLL_BACKOFF_MAX_MS)
	end
	if self.obs == "UNREACHABLE" and self.moved_away and self.confirmed and not self:addr("moved_to") then
		-- #95: the offer that made the silence Not Answering is gone (OFFER_MS, a clear) and the bound address is
		-- still silent: nothing says the projector is elsewhere any more, so the silence is decided again, as Off
		self.log.info("power: the projector's other address is no longer offered: the silence is decided again")
		self.moved_away = nil
		return self:silence_confirmed()
	end
	local it = self.intent
	if it and it.r9 and self.obs == "OFF" then
		local e = self.classify(result)
		if e ~= "answer" and e ~= "up" then return self:end_intent("landed", "already_off") end
	end
	self:schedule_poll()
end

function M.install(P)
	for name, fn in pairs(S) do
		assert(P[name] == nil, "power_seq: " .. name .. " twice")
		P[name] = fn
	end
end

return M
