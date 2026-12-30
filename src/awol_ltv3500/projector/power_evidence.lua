-- The evidence of the power machine (docs/v1-design.md §4.1, §4.8, §4.20, §6.1; power-timing-design.md
-- §4.2, §4.3; address-follow-design.md AF26, AF27): what an exchange result says about the projector,
-- what the machine knows of it since the last confirmed silence, the readiness rule's inputs and the
-- stage recorder behind the Power-On Timing row. Split from projector/power_seq.lua as V61's step 0
-- (a pure move) and extended after it. projector/power.lua's header holds the contract and the
-- interface; install(P) adds these methods to power's object and nothing here is called from outside
-- power.lua.
--
-- An answer is a reply line, "up" an accepted connection, "refused" a refused connect, "silent" a
-- timeout (§4.1). A result is dropped, never counted, when it was read at an address that is not the
-- bound one, or at the bound one while the address module has not yet verified it (a follow under
-- confirmation, AF26). The first silent contact of a possible outage tells the address module once
-- (T3 and T5), and silence confirmed runs through address:when_settled so that a follow lands
-- before Powered Off can fire (AF27).

local seq = require("projector.power_seq")
local inputs = require("projector.inputs")

local M = {}

local EV = seq.EVENT

-- The reason each readiness verdict puts in on_state's why.
local READY_REASON = { evidence = "ready_evidence", settle = "ready", k01_settle = "ready_k01",
	ready_4660 = "ready_4660" }

-- awol.seen.power for each observed state (§3.11); UNKNOWN writes nothing. "on" means last seen
-- ready: BOOTING persists "off", so Powered On still fires when a boot interrupted by an update or a
-- Director restart completes (§6.1).
local SEEN = { ON = "on", BOOTING = "off", SHUTTING_DOWN = "on", OFF = "off", WAKING = "off",
	UNREACHABLE = "unreachable" }


local S = {}
S.SEEN = SEEN   -- the hooks of the address module read it (power_hold.lua)

-- What is known of the projector since the last confirmed silence. The stage marks go with it
-- (power-timing §4.2: the recorder is reset wherever first_up is cleared) unless an address follow
-- keeps WAKING or BOOTING (V47), which passes keep_stages; the generation moves either way, so a
-- waiter that began before this knew nothing of what came after.
function S:forget(keep_stages)
	self.first_up, self.quiet, self.confirmed, self.refused_since = nil, nil, false, nil
	self.last_answer, self.last_pj_answer, self.last_up, self.last_k01_new = nil, nil, nil, nil
	self.k01_up, self.pj_refused, self.strings_done, self.alt = false, false, false, false
	self.tv_run, self.gen = 0, (self.gen or 0) + 1
	if not keep_stages then self:stage_clear() end
end

-- Strictly within FRESH_READ_MS: the standby's job carries the deadline last_answer + FRESH_READ_MS and the queue
-- expires a job at its deadline (now >= deadline), so an answer exactly FRESH_READ_MS old is not fresh (#55: an Off at
-- that instant passed this test, its standby expired unsent, the retry did the same, and the Off failed not_sent).
function S:fresh()
	return self.last_answer ~= nil and self:now() - self.last_answer < self.cfg.FRESH_READ_MS
end

-- The facts readiness.decide judges (§4.20).
function S:ready_facts()
	return { now = self:now(), first_up = self.first_up, last_pj_answer = self.last_pj_answer, tv_run = self.tv_run,
		pj_unusable = not self:usable("pjlink", "input_read"), k01_up = self.k01_up }
end

-- A projector found already answering (UNKNOWN to ON) is ready at once, with no settle (§6.1): a PJLink
-- answer, or the 4660 link up while PJLink cannot be used.
function S:found_now()
	if self.first_up and self.last_pj_answer and self.last_pj_answer >= self.first_up then return true end
	return self.k01_up and not self:usable("pjlink", "input_read")
end

-- Ready by the rule of §4.20 (evidence, settle, 4660 only): true and the state's reason, or false and the
-- ms until the rule can change by itself (nil when only evidence can).
function S:ready_now()
	if not self.first_up then return false end
	local ok, verdict, x = pcall(self.readiness.decide, self:ready_facts(), self.cfg)
	if not ok then
		self.log.error("power: readiness.decide failed: %s", tostring(verdict))
		return false
	end
	if verdict == "ready" then return true, READY_REASON[x] or "ready" end
	return false, type(x) == "number" and x or nil
end

-- What the machine keeps across a restart (§3.11) ----------------------------------------------

function S:persist_seen()
	local p = SEEN[self.obs]
	-- E1: Turning Off for a boot the Off met (or awaited) was never ready, so it is not "on"
	if self.obs == "SHUTTING_DOWN" and not self.announced then p = "off" end
	if not p or not self.ctx.store then return end
	local seen = self:obj("store", "get", "awol.seen")
	seen = type(seen) == "table" and seen or {}
	if seen.power == p then return end
	seen.power, seen.at = p, self:epoch()
	self:obj("store", "put", "awol.seen", seen)
end

function S:bump_wake(field)
	local w = self:obj("store", "get", "awol.wake_seen")
	w = type(w) == "table" and w or {}
	w[field] = (tonumber(w[field]) or 0) + 1
	if field == "ok" then w.last_ok = self:epoch() end
	self:obj("store", "put", "awol.wake_seen", w)
	return w
end

function S:persist_intent(it)
	local secs = math.ceil((it.deadline - it.started) / 1000)
	self:obj("store", "put", "awol.intent", { kind = "on", input = tonumber(it.input), received = it.received,
		deadline = it.received + secs })
end

-- The stage recorder (Power-On Timing, §4.2) ----------------------------------------------------

function S:stage_reset(kind)
	self.stages:reset(kind, self:now())
	self.stage_kind, self.stage_epoch, self.stage_info = kind, self:epoch(), {}
end

function S:stage_clear()
	self.stages:clear()
	self.stage_kind, self.stage_epoch, self.stage_info = nil, nil, nil
end

-- One mark, the first of each name wins; the row is rewritten at each new one. Nothing is recorded
-- when no timeline is open (a projector found already on is no boot the driver watched). `info` adds
-- what the row's text needs beside the stage list (the input's name, the reverted note).
function S:stage_mark(name, at, info)
	if not self.stage_kind then return end
	local fresh_mark = self.stages:since(name) == nil
	if fresh_mark then self.stages:mark(name, at or self:now()) end
	if info then
		for k, v in pairs(info) do self.stage_info[k] = v end
	end
	if fresh_mark or info then self:stage_show() end
end

-- What the row says beside the marks, when no stage is reached (the input was not confirmed).
function S:stage_note(info)
	if not self.stage_kind then return end
	for k, v in pairs(info) do self.stage_info[k] = v end
	self:stage_show()
end

function S:stage_show()
	self:try("on_timing", self.ctx.on_timing, self.stages:list(), self.stage_kind, self.stage_epoch, self.stage_info)
end

-- Evidence -----------------------------------------------------------------------------------

-- TVAPP_CONFIRMS INPT ? answers 31 to 34 in a row since the boot began; any other answer starts again
-- (§4.2 stage 4). Counted before the contact is handled, so that rule (a) of §4.3 sees the run.
function S:feed_tv(result)
	if result.op ~= "input_read" or result.outcome ~= "replied" or type(result.reply) ~= "table" then return end
	local reply = result.reply
	local seen = reply.err == nil and inputs.by_code(reply.value) or nil
	if type(seen) == "table" then
		self.tv_run = (self.tv_run or 0) + 1
		if self.tv_run >= self.cfg.TVAPP_CONFIRMS and self.stages:since("up") ~= nil then self:stage_mark("tvapp") end
	else
		self.tv_run = 0
	end
end

function S:note(result)
	if self.stopped or type(result) ~= "table" then return end
	-- AF26: not the bound address (with nothing bound, no host is the bound one: the late result of an
	-- exchange that was in flight when a dealer cleared the address), or the bound one while a follow is
	-- unconfirmed: no evidence
	local bound = self:address()
	if result.host ~= nil and result.host ~= bound then return end
	if self:addr("verified") == false then return end
	local ok, e = pcall(self.classify, result)
	e = ok and e or "none"
	if e == "refused" and self.cfg.STANDBY_LOOKS == "refused" then e = "silent" end
	local now, server = self:now(), result.server
	if e == "answer" then self:feed_tv(result) end
	if e == "answer" or e == "up" then return self:contact_up(e, server, now, result) end
	if e == "silent" then return self:contact_silent(server, now) end
	if e == "refused" then return self:contact_refused(server, now) end
end

function S:contact_up(e, server, now, result)
	self.quiet, self.confirmed, self.refused_since, self.last_up = nil, false, nil, now
	if e == "answer" then self.last_answer = now end
	if server == "k01" then
		self.k01_up = true
		-- a connection that was opened for this result: the kept link's own probe proves nothing (§4.5)
		if result and result.op == "probe" and result.kept ~= true then self.last_k01_new = now end
	end
	local pj_answered = false
	if server == "pjlink" then
		self.pj_refused = false
		if e == "answer" then self.last_pj_answer, pj_answered = now, true end
	end
	if not self.first_up then
		self.first_up = now
		self:check_identity()
	end
	if pj_answered and not self.strings_done then self:read_strings() end
	local obs = self.obs
	if obs == "UNKNOWN" or obs == "OFF" or obs == "UNREACHABLE" or obs == "WAKING" then
		return self:came_up(obs, pj_answered)
	end
	if pj_answered then self:stage_mark("pjlink") end
	local it = self.intent
	if obs == "BOOTING" then
		self:check_ready()
	elseif obs == "ON" and it and it.kind == "off" and not it.busy then
		self:drive()   -- an Off that waited for an answer (its fresh read found the projector going quiet) goes on
	elseif obs == "SHUTTING_DOWN" and it and it.kind == "off" and not it.written then
		-- E1: an answer during an Off is evidence for it: the awaited boot of a cancelled wake has come (inside the wake
		-- window or after it: off_met_answer keeps it the time to be ready and take the standby), or a boot the Off met
		-- answers again; the off goes once the projector is ready (power_seq.lua off_ready)
		if it.await then self:off_met_answer(obs) else self:off_ready() end
	end
	self:hold_retry()   -- a release that waited for a fresh contact goes on (power_hold.lua)
end

-- The first silent contact of a possible outage tells the address module once (AF27 (b); T3, T5): the
-- projector on or starting with no standby the driver ordered behind it, or unknown at a start that last saw it on.
-- An Off behind it is a standby the driver ordered only once the Off was sent: `desired` stays "off" after a remote
-- turns the projector on, and that projector's silence is an outage, and so is the silence an Off meets at its
-- fresh read, before it has sent anything (FW29, AFA5: a projector that moved without a word is found while the
-- Off waits on when_settled, never ended "already off" at an address that stopped answering).
-- Turning Off with nothing sent yet (E1: a boot the Off met and waits to be ready) is the BOOTING it stands for; an
-- awaited boot that has not answered yet is not, its silence is the boot's own.
function S:outage_check()
	local it = self.intent
	if it and it.kind == "off" and (it.sent_at or it.written) then return end
	local obs = self.obs
	local booting_off = obs == "SHUTTING_DOWN" and it ~= nil and it.kind == "off" and not it.await
	if obs == "ON" or obs == "BOOTING" or booting_off then return self:addr("outage", "outage") end
	if obs == "UNKNOWN" and self.resolve and self.resolve.before == "on" then return self:addr("outage", "start") end
end

function S:contact_silent(server, now)
	if server == "k01" then self.k01_up = false end
	if not self.quiet then
		self.quiet = now
		return self:outage_check()
	end
	if not self.confirmed and now - self.quiet >= self.cfg.CONFIRM_SILENCE_MS then
		self.confirmed = true
		-- AF27: a follow under way lands before Powered Off and Turned Off Outside Control4 can fire; one
		-- that did lands by forget(), and what waited no longer has anything to confirm
		local gen = self.gen
		self:settled_then(function()
			if self.gen == gen and self.confirmed then self:silence_confirmed() end
		end)
	end
end

function S:contact_refused(server, now)
	if server == "k01" then self.k01_up = false else self.pj_refused = true end
	self.refused_since = self.refused_since or now
	local obs = self.obs
	if (obs == "UNKNOWN" or obs == "OFF" or obs == "BOOTING") and now - self.refused_since >= self.cfg.BOOT_WINDOW_MS then
		self:set_state("UNREACHABLE", { reason = "refused" })
		local it = self.intent
		if it then
			if it.applying then self:inputs_cancel(it, "the projector is not answering") end
			self:end_intent("failed", "not_answering", nil, it.kind == "off" and EV.OFF_FAILED or EV.ON_FAILED)
		end
	end
end

function S:silence_confirmed()
	self:obj("identity", "reset")
	self.first_up, self.strings_done, self.k01_up, self.tv_run = nil, false, false, 0
	self.last_k01_new = nil
	self:stage_clear()
	local obs = self.obs
	if obs == "SHUTTING_DOWN" then return self:check_off_done() end
	-- #95: silence at the bound address while the projector announced itself at an address the driver did not
	-- follow (Follow Address Off, a pending edit, the caps, ...) is a projector somewhere else: Not Answering, and
	-- Control4 is told nothing (no proxy OFF, no Turned Off Outside Control4). A command under way keeps v1's path.
	local fresh = obs == "UNKNOWN" or obs == "BOOTING" or obs == "ON" or (obs == "UNREACHABLE" and self.moved_away)
	if self.intent == nil and fresh then
		local moved = self:addr("moved_to")
		if moved then
			self.log.info("power: silent at the bound address, and the projector announced itself at %s: not "
				.. "answering, not off", tostring(moved))
			-- #102: set_state uses up `resolve`. At a start, a projector last seen on, or already Not Answering when the
			-- driver stopped (this same move), was on all along: announced, so back_on fires no Powered On
			local before = self.resolve and self.resolve.before
			self:set_state("UNREACHABLE", { reason = "moved", address = moved })
			self.moved_away = moved   -- came_up: the same projector, on all along (set after set_state, which clears it)
			if before == "on" or before == "unreachable" then self.announced = true end
			return
		end
	end
	if obs == "UNKNOWN" or obs == "BOOTING" or obs == "ON" or obs == "UNREACHABLE" then return self:went_off(obs) end
end

function M.install(P)
	for name, fn in pairs(S) do
		assert(P[name] == nil, "power_evidence: " .. name .. " twice")
		P[name] = fn
	end
end

return M
