-- The report hold of the proxy ON, and the power machine's hooks to the address module
-- (docs/v1-design.md §4.8, §4.21, V33, V38 to V40, V47; docs/power-timing-design.md PT1 to PT4, PT12,
-- TR1 to TR6, PE1 to PE28, §4.5, §10.3; docs/address-follow-design.md AF26, AF27, §12.3).
-- projector/power.lua's header holds the contract and the interface; install(P) adds these methods
-- to power's object and nothing here is called from outside power.lua.
--
-- The hold. Truth and notification are kept apart and only the notification may lag: when a Control4
-- ON woke the projector and the dealer's Power On Delay is above 0, the proxy ON goes at the first
-- contact plus the delay, and only if a contact no older than FRESH_READ_MS then shows the projector
-- still up (a PJLink reply, or a new 4660 connection, never the kept link's probe, whose "connected"
-- proves nothing). It is cancelled, never sent late, the moment the observed state leaves BOOTING and
-- ON, when a Control4 OFF is received, and at a stop. Power State, IS_ON, Powered On, Status and every
-- other row follow the observed state and never wait; an ON record that landed waits for the release,
-- while accepted and failed ones end at once. A boot whose hold was cancelled never tells ON (tell_blocked,
-- TR2): the block ends when the projector is off, unknown, not answering or woken again, or when a new
-- Control4 ON arrives; an Off the projector ignores (SHUTTING_DOWN and back to ON) is not the end of that
-- boot. The release closes the kept 4660 link for its new connection only when the queue is quiet.
--
-- The address module (a late-bound ctx.address_object() -> object | nil, dormant until it is built:
-- every call below is nil-safe) is told when a wake begins and ends, when a state-changing line was
-- written, and at the first silent contact of an outage; silence confirmed and an Off's failed fresh
-- read wait on its when_settled; a confirmed follow reaches power as hint("address", "follow").

local pjlink = require("projector.pjlink")

local M = {}

local H = {}

-- The release closes the kept 4660 link only at a quiet moment of the queue: a key or an input frame in flight
-- on it would lose its reply, and keys are never retried. It looks again this often, and goes on without waiting
-- after QUIET_TRIES looks (a queue that is never quiet must not hold the notification back for good).
local QUIET_RETRY_MS, QUIET_TRIES = 250, 40

-- The dealer's two delays, read once, when an ON is received (PE2) or resumed (V20): whole
-- milliseconds, 0 when the closure is missing or says nothing usable (PE1; the clamp is delays.lua's).
function H:read_delays()
	local d = self.ctx.delays
	local function one(name)
		if type(d) ~= "table" then return 0 end
		local v = self:try("delays." .. name, d[name])
		v = tonumber(v)
		if not v or v ~= v or v < 0 then return 0 end
		return math.floor(v)
	end
	return one("report_ms"), one("input_ms")
end

-- The address module and the hooks ----------------------------------------------------------------

-- A method of the address module, under pcall; nil while it is not built or has no such method.
function H:addr(method, ...)
	local get = self.ctx.address_object
	local o = type(get) == "function" and self:try("address_object", get) or nil
	if type(o) ~= "table" or type(o[method]) ~= "function" then return nil end
	return self:try("address:" .. method, o[method], o, ...)
end

-- fn once, when nothing settles at once or when the follow under way has ended (AF26); at once when
-- the address module is not built.
function H:settled_then(fn)
	local get = self.ctx.address_object
	local o = type(get) == "function" and self:try("address_object", get) or nil
	if type(o) ~= "table" or type(o.when_settled) ~= "function" then return fn() end
	local called = false
	local function once()
		if called or self.stopped then return end
		called = true
		self:try("when_settled waiter", fn)
	end
	local ok, err = pcall(o.when_settled, o, once)
	if not ok then
		self.log.error("power: address:when_settled failed: %s", tostring(err))
		once()
	end
end

-- A wake ends, for any reason: the burst stops and the address module's two search timers with it.
function H:wake_over(why)
	self:obj("wol", "stop", why)
	if self.wake_open then
		self.wake_open = false
		self:addr("wake_ended")
	end
end

-- An On that had landed and only waits for the release, which cannot come now (the hold went with the state):
-- it ends landed, naming the cancelled hold. True when there was one.
function H:landed_cancelled()
	local it = self.intent
	local w = it and it.landed_wait
	if not w then return false end
	it.landed_wait = nil
	w.detail.hold = "cancelled"
	self:end_intent("landed", w.reason, w.detail)
	return true
end

-- A dealer's edit or a clear of the address (v1's rule, with PE8's hold): identity and the contact record start
-- again and the state goes UNKNOWN, which cancels a hold; a wake or a shutdown in progress stays. An On that
-- had landed ends landed in both cases, after the state change, never as the failure a cleared address is to
-- an On that was still running.
function H:address_changed()
	self:obj("identity", "reset")
	self:forget()
	local before = self.SEEN[self.obs] or (self.resolve and self.resolve.before)
	if self.obs == "UNREACHABLE" and self.moved_away then before = "on" end   -- #95: it moved, it was not off
	if not self:address() then
		self:wake_over("no address")
		local waiting = self.intent and self.intent.landed_wait
		if self.intent and not waiting then self:drive() end
		self.resolve = { before = before, start = false }
		self:set_state("UNKNOWN", { reason = "no_address" })
		if waiting then self:landed_cancelled() end
		return self:disarm("poll")
	end
	if self.obs ~= "WAKING" and self.obs ~= "SHUTTING_DOWN" then
		self.resolve = { before = before, start = false }
		self:set_state("UNKNOWN", { reason = "address" })   -- a hold is cancelled with it (PE8)
		local it = self.intent
		if not self:landed_cancelled() and it and it.kind == "on" and it.applying then
			-- the input step dies with the address (PE27); the On, still running, applies it again when the
			-- projector is found at the new one
			self:inputs_cancel(it, "the address changed")
			it.applying = nil
		end
	end
	self.poll_gen, self.poll_busy = self.poll_gen + 1, false
	self:poll_now()
end

-- A confirmed follow, or its undo (AF27, V47): the same projector. The contact record restarts and
-- identity is read again at the new address; the state, the intent and its deadline, resolve, the wake,
-- the hold, the stage marks and the Wake-on-LAN time base stay; no power event fires and awol.seen is
-- not written. A dealer edit, a clear and a click are address_changed's, which sends UNKNOWN.
function H:address_followed()
	self:obj("identity", "reset")
	self:forget(true)
	self.poll_gen, self.poll_busy = self.poll_gen + 1, false   -- an exchange to the old address is dropped
	self.log.info("power: the address followed: the state %s is kept, the projector is read again", self.obs)
	if not self:address() then return self:disarm("poll") end
	self:poll_now()
end

-- One read of the bound address for the address module's gate G11 (a read that changes nothing, at
-- seq priority): done(evidence, result) once, evidence being transport.evidence's word. Returns true
-- when the read was queued, false and a reason when it was not (done is then not called).
function H:probe_now(done)
	if self.stopped or not self.started then return false, "stopped" end
	if not self:address() then return false, "no_address" end
	-- the poll's read, built without the poll's side effects (UNKNOWN's alternation, the PJLink refusal flag,
	-- the kept link's close in SHUTTING_DOWN): G11's read changes nothing in the machine
	local job = self:read_job(self:read_pjlink(), "seq")
	job.key = "power_probe_now"
	local sync = true   -- a refusal ends the job inside submit: that is no read, and done is not called for it
	job.done = function(result)
		if sync or self.stopped then return end
		if type(done) == "function" then
			local ok, e = pcall(self.classify, result)
			self:try("probe_now done", done, ok and e or "none", result)
		end
	end
	local id = self:submit(job)
	sync = false
	if id == nil then return false, "not_queued" end
	return true
end

-- The hold ---------------------------------------------------------------------------------------

-- ms of hold for a state change to BOOTING, or nil (PT3): only a boot a Control4 ON caused (the wake,
-- or OFF or UNREACHABLE with an `on` intent running), only while the proxy has not been told ON, only
-- with a delay above 0; never for a projector found (UNKNOWN), an outside boot or a late adoption (no
-- intent then).
function H:hold_wanted(old, it)
	if self.hold or self.told == "ON" then return nil end
	if old ~= "WAKING" and old ~= "OFF" and old ~= "UNREACHABLE" then return nil end
	if type(it) ~= "table" or it.kind ~= "on" then return nil end
	local ms = tonumber(it.report_ms) or 0
	if ms <= 0 then return nil end
	return ms
end

-- The timer runs from the first contact, which is now.
function H:hold_arm(ms)
	self.hold = { due = self:now() + ms, due_epoch = self:epoch() + math.ceil(ms / 1000), ms = ms, intent = self.intent }
	self:arm("report", ms, H.hold_release)
	self.log.info("power: Control4 will be told the projector is on in %d s (Power On Delay)", math.ceil(ms / 1000))
end

-- The last PJLink reply, or a new 4660 connection, within FRESH_READ_MS (§4.5); never the kept link's
-- probe, which answers "connected" without a connect.
function H:contact_fresh()
	local now, span = self:now(), self.cfg.FRESH_READ_MS
	if self.last_pj_answer and now - self.last_pj_answer <= span then return true end
	return self.last_k01_new ~= nil and now - self.last_k01_new <= span
end

-- The release waits (for a fresh contact, or for a quiet queue) and looks again after ms: the time Status
-- names moves with it, so it is never one that has already passed.
function H:hold_wait(ms)
	local hold = self.hold
	hold.due_epoch = self:epoch() + math.ceil(ms / 1000)
	self:arm("report", ms, H.hold_release)
end

-- The read that gets the release its fresh contact: PJLink's INPT ? while PJLink is usable and has not just
-- refused (a refusal of the poll or of this hold's own read says PJLink is switched off: from then on the
-- release asks 4660 instead), else a new 4660 connection, which the kept link's probe is not.
function H:hold_job(hold)
	if self:usable("pjlink", "input_read") and not self.pj_refused and not hold.pj_refused then
		return { op = "input_read", kind = "query", prio = "seq", key = "power_hold_read", pjlink = pjlink.line("INPT_Q"),
			changes_state = false }
	end
	return { op = "probe", kind = "probe", prio = "seq", key = "power_hold_probe", k01 = "probe", changes_state = false }
end

-- The timer ended, or a contact came while one was still wanted: PT4's checks, then the refresh read
-- of §4.5 when the last contact is too old, then the ON. A Control4 OFF cancels the hold at receipt
-- (request_off), so the last command is an On whenever a hold is here.
function H:hold_release()
	local hold = self.hold
	if not hold or self.stopped then return end
	hold.due_passed = true
	local obs = self.obs
	if obs ~= "BOOTING" and obs ~= "ON" then
		return self:hold_cancel("the projector is " .. tostring(obs))
	end
	if self:contact_fresh() then return self:hold_tell(hold) end
	if hold.reading then return end
	local job = self:hold_job(hold)
	if job.op == "probe" then
		-- the kept link is closed so the probe has to connect, but not while an exchange of the queue may be using it
		local q = self.ctx.queue
		local quiet = type(q) ~= "table" or type(q.quiet) ~= "function" or self:try("queue:quiet", q.quiet, q)
		if quiet == false and (hold.quiet_tries or 0) < QUIET_TRIES then
			hold.quiet_tries = (hold.quiet_tries or 0) + 1
			return self:hold_wait(QUIET_RETRY_MS)
		end
		hold.quiet_tries = nil
		self:obj("transport", "k01_close", "a new connection for the release")
	end
	hold.reading = true
	local token = {}
	hold.token = token
	hold.due_epoch = self:epoch() + math.ceil(self.cfg.POLL_TRANSITION_MS / 1000)   -- the read is under way
	job.done = function(result)
		if self.stopped or self.hold ~= hold or hold.token ~= token then return end   -- cancelled or released
		hold.reading, hold.token = nil, nil
		if job.op == "input_read" and self.classify(result) == "refused" then hold.pj_refused = true end
		if self:contact_fresh() then return self:hold_tell(hold) end
		-- no answer to tell it by: one more try a transition poll later, until the projector answers or silence
		-- is confirmed, which cancels the hold
		self:hold_wait(self.cfg.POLL_TRANSITION_MS)
	end
	self:submit(job)
end

-- A contact came after the timer ended: the release looks again.
function H:hold_retry()
	local hold = self.hold
	if hold and hold.due_passed and not hold.reading then self:hold_release() end
end

function H:hold_tell(hold)
	self.hold = nil
	self:disarm("report")
	self.told = "ON"
	self:stage_mark("told")
	local secs = math.ceil(hold.ms / 1000)
	self.log.info("power: Control4 is told the projector is on, %d s after its first answer", secs)
	self:try("on_state", self.ctx.on_state, self.obs, self.obs, { reason = "report_released", proxy = "ON", events = {} })
	local it = self.intent
	if it and it.landed_wait then   -- the ON that waited for this
		local w = it.landed_wait
		it.landed_wait = nil
		w.detail.report_s = secs
		self:end_intent("landed", w.reason, w.detail)
	elseif it and it == hold.intent then
		it.report_s = secs   -- released before the input landed (PE10): its record names the delay when it lands
	end
end

-- Cancelled, never sent late (TR2). notify: tell on_state, for the cancel that no state change follows
-- (a Control4 OFF received), so the proxy drops a held INPUT_CHANGED.
function H:hold_cancel(why, notify)
	local hold = self.hold
	if not hold then return end
	self.hold = nil
	hold.token = nil
	-- this boot never tells ON late (TR2); the block ends with the boot (set_state)
	if self.obs == "BOOTING" or self.obs == "ON" then self.tell_blocked = true end
	self:disarm("report")
	self.log.info("power: the report hold was cancelled (%s): Control4 is not told ON now", tostring(why))
	if notify then
		self:try("on_state", self.ctx.on_state, self.obs, self.obs, { reason = "report_cancelled", events = {} })
	end
end

-- SET_INPUT folds into an ON whose input step has not finished (PT12); any other time it is a lone one.
function H:takes_input()
	if self.obs ~= "ON" then return false end
	local it = self.intent
	if it and it.kind == "on" and not it.step_done then return false end
	return true
end

-- What state() adds (§4.21): when the proxy ON will go, whether it went, and the stage marks. A time that has
-- passed is never named: while the release waits for a contact the next try is (hold_wait), and at the least
-- it is now.
function H:state_extras(s)
	s.report_at = self.hold and math.max(self.hold.due_epoch, self:epoch()) or nil
	s.reported = self.told == "ON"
	s.stage_kind = self.stage_kind
	s.stages = self.stages:list()
	return s
end

function M.install(P)
	for name, fn in pairs(H) do
		assert(P[name] == nil, "power_hold: " .. name .. " twice")
		P[name] = fn
	end
end

return M
