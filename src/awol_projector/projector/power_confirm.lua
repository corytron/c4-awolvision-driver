-- The confirming OK of the projector's power-off dialog (the settling contract of 2026-12-03, issue #30;
-- docs/v1-design.md §6.6; hardware session of 2026-12-03, C9). 4660 Power_Off (k01s`000) is the remote's
-- power key: the projector raises its own power-off dialog, which counts down and turns the unit off by itself
-- 23 s after the key (UNIT). The same frame followed by the OK key (k01sU004, the existing key_enter row) on the
-- same link turned it off 5.6 s after the key (UNIT). This file is the driver's half of that: install(P) adds
-- these methods to power's object (projector/power.lua holds the contract and the interface), and
-- power_seq.lua's off_done calls confirm_begin when the Power_Off was written.
--
-- The rules, all of them fixed by the contract:
--  * Only the standby path (the 4660 Power_Off) raises the dialog; the shutdown path (PJLink `POWR 0`) is an
--    immediate off with no dialog and never reaches this file. The switch is OFF_CONFIRM_OK.
--  * Only after Power_Off was acknowledged (k01y). A nak, a lost reply or a reply that timed out leaves the
--    countdown to turn the unit off by itself, as before.
--  * OFF_CONFIRM_READ_MS after the acknowledgement, ONE fresh `%1INPT ?` read (user priority, key
--    power_off_dialog). Only an ERR3 (the dialog is an Android screen) sends the OK; any other answer (an
--    input number, `0`, another error) and no answer at all (busy, silent, refused, an error, expired, cancelled)
--    send nothing more.
--  * The OK is exactly one 4660 key_enter frame (route power_off_ok: 4660 only, never PJLink), written at most
--    once per off, never repeated and never retried, whatever becomes of its reply (the queue never repeats a key
--    after a write, and nothing here asks it to).
--  * It is part of the same off request: no outcome record of its own (it is no new command for AC1 or AC10), the
--    off window (OFF_WINDOW_MS) and the minimum hold keep running from the acknowledgement, and it is skipped when
--    a newer command (a Control4 On) has arrived since, when the address changed or was followed since, or when
--    the off has ended.
--  * The off's own record says whether the OK was sent: detail.ok (true when the frame was written) and, when it
--    was not, detail.ok_why, one of
--      no_ack          Power_Off was not acknowledged
--      newer_command   an On arrived after the off
--      address_moved   the address changed or followed since the acknowledgement
--      no_read         the one read had no PJLink answer (busy, silent, an error, expired, cancelled)
--      not_dialog      the read answered, and not ERR3
--      not_sent        the OK's own exchange wrote nothing (identity held, a key in flight, 4660 unusable, expired)
--      ended           the off ended before the OK went
--    A record of an off that never reached this file (the shutdown path, OFF_CONFIRM_OK off) has neither field.
--
-- The OK carries a deadline of FRESH_READ_MS, like the toggle: a key that has not started within that long after
-- the read that showed the dialog is not sent. Nothing here sends on a clock of its own beyond the one read.

local pjlink = require("projector.pjlink")

local M = {}

local C = {}

-- Called when the off was written. `result` is the off's own exchange result.
function C:confirm_begin(it, result)
	if not self.cfg.OFF_CONFIRM_OK or self:off_op() ~= "power_off" then return end
	if it.ok_state ~= nil then return end   -- once per off
	local reply = type(result) == "table" and result.outcome == "replied" and type(result.reply) == "table"
		and result.reply or nil
	if not (reply and reply.ack == true) then
		return self:confirm_end(it, "no_ack")
	end
	it.ok_state, it.ok_gen = "waiting", self.gen
	if self:confirm_skip(it) then return end
	self:arm("offok", self.cfg.OFF_CONFIRM_READ_MS, C.confirm_read)
end

-- The OK is over before it began, or never will be: say why (the first reason wins).
function C:confirm_end(it, why)
	if it.ok_state == "sent" or it.ok_why then return end
	it.ok_state, it.ok_why = "skipped", why
	self.log.info("power: no OK for the power-off dialog (%s)", why)
end

-- True (the OK is skipped, its reason set) when it may no longer go.
function C:confirm_skip(it)
	if self.next ~= nil or self.desired ~= "off" then
		self:confirm_end(it, "newer_command")
		return true
	end
	if it.ok_gen ~= self.gen then
		self:confirm_end(it, "address_moved")
		return true
	end
	if self.obs ~= "SHUTTING_DOWN" then
		self:confirm_end(it, "ended")
		return true
	end
	return false
end

-- The timer: the one fresh read.
function C:confirm_read()
	local it = self.intent
	if not it or it.kind ~= "off" or it.ok_state ~= "waiting" then return end
	if self:confirm_skip(it) then return end
	it.ok_state = "reading"
	self:submit({ op = "input_read", kind = "query", prio = "user", key = "power_off_dialog",
		pjlink = pjlink.line("INPT_Q"), changes_state = false, deadline = self:now() + self.cfg.REPLY_MS,
		done = function(result) self:confirm_answer(it, result) end })
end

-- The read's answer: ERR3 and nothing else sends the OK.
function C:confirm_answer(it, result)
	if self.stopped or self.intent ~= it or it.ok_state ~= "reading" then return end
	local reply = type(result) == "table" and result.outcome == "replied" and type(result.reply) == "table"
		and result.reply or nil
	if not reply then return self:confirm_end(it, "no_read") end
	if not (reply.cmd == "INPT" and reply.err == "ERR3") then return self:confirm_end(it, "not_dialog") end
	if self:confirm_skip(it) then return end
	self:confirm_press(it)
end

-- The OK: one 4660 key_enter frame, once.
function C:confirm_press(it)
	it.ok_state = "pressing"
	self:submit({ op = "power_off_ok", kind = "key", prio = "user", key = "power_off_ok", k01 = "key_enter",
		changes_state = true, deadline = self:now() + self.cfg.FRESH_READ_MS,
		done = function(result) self:confirm_done(it, result) end })
end

function C:confirm_done(it, result)
	if self.stopped or self.intent ~= it or it.ok_state ~= "pressing" then return end
	if type(result) == "table" and result.written then
		it.ok_state, it.ok_reply = "sent", result.outcome
		self.log.info("power: OK sent to the power-off dialog (%s)", tostring(result.outcome))
	else
		self:confirm_end(it, "not_sent")
	end
end

-- The off's record detail with the OK's part: nothing when the off never reached this file. An OK that had not
-- been written when the off ended was never sent.
function C.off_detail(_, it, detail)
	local st = it.ok_state
	if st == nil then return detail end
	if st == "sent" then
		detail.ok = true
	else
		detail.ok, detail.ok_why = false, it.ok_why or "ended"
	end
	return detail
end

-- The off ended, or the machine stopped: what is queued for the OK goes with it (an exchange already in flight
-- keeps going, bytes cannot be unsent, and nothing is tried after it).
function C:confirm_cancel(it)
	if it.ok_state == nil then return end
	if it.ok_state == "waiting" or it.ok_state == "reading" or it.ok_state == "pressing" then
		self:confirm_end(it, "ended")
	end
	self:disarm("offok")
	self:obj("queue", "cancel", "power_off_dialog", "the off ended")
	self:obj("queue", "cancel", "power_off_ok", "the off ended")
end

function M.install(P)
	for name, fn in pairs(C) do
		assert(P[name] == nil, "power_confirm: " .. name .. " twice")
		P[name] = fn
	end
end

return M
