-- When a booting projector counts as ready, and the recorder of the stages of a boot (docs/v1-design.md
-- §4.20, §6.1, decisions V33 and V41; docs/power-timing-design.md §4.2, §4.3, §10.3, §10.7, decision PT5).
--
--   readiness.decide(f, cfg) -> "ready", reason | "wait", ms | "wait", nil   (always two values)
--   readiness.stages()       -> a recorder: st:reset(kind, at)  st:mark(name, at)  st:since(name)
--                               st:list()  st:clear()  (and two read-only helpers: st:kind(), st:t0_ms())
--
-- Pure: no C4 call, no timer, no clock of its own, no state between calls to `decide`. The recorder is a
-- small object the caller owns (power keeps one per device); it reads no clock either, every time comes in
-- as `at` in milliseconds (the caller's clock is C4:GetTime(), epoch milliseconds, O.S. 3.2.3 and later:
-- ~/c4-tools/reference/docs-driverworks-api/source/includes/34_timer/_2-GetTime.md). `cfg` is
-- projector/config.lua's table (or a spec's own: a field it leaves out, or holds a value of the wrong type
-- in, is read from the real config; a switch a spec double names as `false` stays false); nil means the real
-- config.
--
-- The rule (power-timing §4.3). Nothing reports readiness (`POWR ?` is always 1, 4660 has no query), so
-- "ready" is an estimate from what answered, and the input step's read-back loop makes a ready that is early
-- harmless. BOOTING ends at the first of:
--
--   (a) evidence   TVAPP_EVIDENCE is true (shipped false until PTH2) and the last TVAPP_CONFIRMS INPT ?
--                  answers are all 31 to 34 (`f.tv_run`, a count the caller keeps: an answer 31 to 34
--                  extends it, anything else resets it to 0), with a PJLink answer since the first contact;
--   (b) settle     a PJLink answer since the first contact and BOOT_SETTLE_MS since the first contact (v1);
--   (c) 4660 only  PJLink unusable (busy, resting, switched off, password: §6.2), the 4660 link up and
--                  BOOT_SETTLE_MS since the first contact ("k01_settle"); or BOOT_WINDOW_MS since the first
--                  contact with the 4660 link up and PJLink never answering ("ready_4660", v1's
--                  boot-window rule, PE16).
--
-- "Since the first contact" is `f.first_up`, the first of any server's answer or accepted connection since
-- the last confirmed silence: the count starts there and not at the first PJLink answer (the specification
-- allows about ten seconds of unreliable answers from power-on, so counting from the earliest contact is
-- the cautious one, and v1's 5 s default is unchanged without a measurement).
--
-- A projector found already answering (UNKNOWN to ON) is ready at once, which is the power machine's own
-- path (v1's `came_up`, reason "found") and not a rule of this function: it has no settle to wait out.
--
-- Two things this function does not know, both the power machine's to keep (they were v1's `boot_window_end`
-- in power_seq.lua): the contract's facts have no "a silent contact is pending" flag, so rule (c)'s window
-- ends here even while a silent contact waits to be confirmed (v1's timer required that none was); and the
-- window counts from `first_up` here, where v1's timer counts from the BOOTING entry. Whoever asks must
-- hold back a "ready_4660" while a silent contact is pending, if that guard is still wanted.
--
-- Facts (`f`, all read, none changed):
--   now              ms, the caller's clock (C4:GetTime through ctx.now)
--   first_up         ms of the first contact, nil when there was none since the last confirmed silence
--   last_pj_answer   ms of the last PJLink reply line (ERR3 included), nil when none
--   tv_run           how many INPT ? answers in a row were 31 to 34 (nil is 0)
--   pj_unusable      true when PJLink cannot be used for a reason of §6.2
--   k01_up           true while the 4660 link is up
--                    (both are read as booleans: only `true` counts, any other value is false)
--
-- Result, and the order of the reasons when several rules hold at one instant (the order above):
--   "ready", "evidence" | "settle" | "k01_settle" | "ready_4660"
--   "wait", ms    the time until the rule can change by itself (the settle's or the window's end), never 0
--                 or negative: at 0 the answer is "ready"
--   "wait", nil   only a new fact can change it (a first contact, a PJLink answer, a 4660 up)
-- Facts that are not finite numbers (nil, NaN, infinity, a table, text that tonumber cannot read) read as
-- absent, so a bad fact only ever waits: the function never raises and never answers ready on what it cannot
-- read. Text that tonumber can read ("1500", and also "0x1770") reads as that number, the way every number
-- from outside goes through common.num; the facts come from the driver's own clock, so none is expected.

local num = require("common.num")
local config = require("projector.config")

local M = {}

-- One field of cfg as it is written, nil when cfg is not a table. Not `cfg and cfg[name] or nil`: that idiom
-- turns a field that is false into nil, and a switch a spec names as false would read as the real config's.
local function field(cfg, name)
	if type(cfg) == "table" then
		return cfg[name]
	end
	return nil
end

-- One of cfg's fields as a finite number, else the real config's.
local function setting(cfg, name)
	local v = num.finite(field(cfg, name))
	if v == nil then
		v = config[name]
	end
	return v
end

-- A boolean switch of cfg (true and false both count), else the real config's: only a value that is not a
-- boolean falls back, so a cfg that says `false` stays false whatever config.lua ships.
local function switch(cfg, name)
	local v = field(cfg, name)
	if type(v) ~= "boolean" then
		v = config[name]
	end
	return v == true
end

function M.decide(f, cfg)
	f = type(f) == "table" and f or {}
	local now, first_up = num.finite(f.now), num.finite(f.first_up)
	if now == nil or first_up == nil then
		return "wait", nil
	end
	local elapsed = math.max(0, now - first_up)
	local pj = num.finite(f.last_pj_answer)
	local answered = pj ~= nil and pj >= first_up

	-- (a) evidence: at least one answer is always required, whatever TVAPP_CONFIRMS says
	if answered and switch(cfg, "TVAPP_EVIDENCE") then
		local confirms = math.max(1, setting(cfg, "TVAPP_CONFIRMS"))
		if (num.finite(f.tv_run) or 0) >= confirms then
			return "ready", "evidence"
		end
	end

	local settle = setting(cfg, "BOOT_SETTLE_MS")

	-- (b) settle
	if answered then
		if elapsed >= settle then
			return "ready", "settle"
		end
		return "wait", settle - elapsed
	end

	-- (c) PJLink has not answered since the first contact: the 4660 link is the only way to tell
	if f.k01_up == true then
		local due, reason = setting(cfg, "BOOT_WINDOW_MS"), "ready_4660"
		if f.pj_unusable == true and settle <= due then
			due, reason = settle, "k01_settle"
		end
		if elapsed >= due then
			return "ready", reason
		end
		return "wait", due - elapsed
	end
	return "wait", nil
end

-- The stage recorder ----------------------------------------------------------------------------

-- The stages of a boot, in the order of the ladder (power-timing §4.2). The order breaks a tie between two
-- stages marked in the same millisecond.
local ORDER = { "wake", "up", "pjlink", "tvapp", "ready", "told", "input_landed" }
local RANK = {}
for i, name in ipairs(ORDER) do
	RANK[name] = i
end

-- Where the times of a boot count from: the first Wake-on-LAN packet, or the first contact of a boot the
-- driver did not start.
local KINDS = { wake = true, first_answer = true }

local Stages = {}
Stages.__index = Stages

-- A new, idle recorder: marks are ignored until `reset`.
function M.stages()
	return setmetatable({ marks = {}, t0 = nil, how = nil }, Stages)
end

-- Starts a new record at `at`, discarding every mark of the one before. `kind` is "wake" (at = the first
-- Wake-on-LAN packet) or "first_answer" (at = the first contact of a boot the driver did not start). An
-- unknown kind or a time that is not a number leaves the recorder idle, as `clear` does, and returns
-- false: a stale record must never read as the new boot's. Returns true otherwise.
function Stages:reset(kind, at)
	self:clear()
	at = num.finite(at)
	if not KINDS[kind] or at == nil then
		return false
	end
	self.how, self.t0 = kind, at
	return true
end

-- Marks `name` (one of the ladder's) at `at`. The first mark of a name wins: a later one is ignored. Returns
-- true when this call recorded it, else false and a reason (`idle`, `unknown_stage`, `bad_time`, `already`);
-- it never raises, because the power machine calls it from the evidence path.
function Stages:mark(name, at)
	if self.t0 == nil then
		return false, "idle"
	end
	if type(name) ~= "string" or not RANK[name] then
		return false, "unknown_stage"
	end
	at = num.finite(at)
	if at == nil then
		return false, "bad_time"
	end
	if self.marks[name] ~= nil then
		return false, "already"
	end
	self.marks[name] = at
	return true
end

-- Milliseconds from the start of the record to the mark; nil while the stage has not been marked (or the
-- recorder is idle). A mark before the start reads 0.
function Stages:since(name)
	local at = self.marks[name]
	if at == nil or self.t0 == nil then
		return nil
	end
	return math.max(0, at - self.t0)
end

-- The marks so far, in time order (a tie in ladder order), as a new list of { name = , ms = } each:
-- changing it changes nothing in the recorder. Empty while idle.
function Stages:list()
	local out = {}
	for _, name in ipairs(ORDER) do
		local ms = self:since(name)
		if ms ~= nil then
			out[#out + 1] = { name = name, ms = ms }
		end
	end
	table.sort(out, function(a, b)
		if a.ms ~= b.ms then
			return a.ms < b.ms
		end
		return RANK[a.name] < RANK[b.name]
	end)
	return out
end

-- Back to idle: no marks, no start, no kind. Marks are ignored until the next `reset`.
function Stages:clear()
	self.marks, self.t0, self.how = {}, nil, nil
end

-- "wake", "first_answer", or nil while idle: what the times count from.
function Stages:kind()
	return self.how
end

-- The start of the record in the caller's milliseconds, or nil while idle.
function Stages:t0_ms()
	return self.t0
end

return M
