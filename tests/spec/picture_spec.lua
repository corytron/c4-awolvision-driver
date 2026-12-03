-- projector/picture.lua: the laser blank of docs/v1-design.md §4.12 (§5.2,
-- §5.7; decisions V13, V23). The blank runs against a queue double built from
-- §4.7's interface (jobs wait until the spec starts and answers one), the real
-- PJLink codec and the real texts; the last block runs it on the real queue,
-- transport and tcp_tx against the Lua fake projector.

local fake = require("helpers.fake_c4")
local log = require("common.log")
local config = require("projector.config")
local pjlink = require("projector.pjlink")
local texts = require("projector.texts")
local picture = require("projector.picture")

local EPOCH0 = 1796000000
local HOLDER_WHY = "another system holds PJLink (no greeting); resting 30 s"
local ALLOWED = { ["%1AVMT 11\r"] = true, ["%1AVMT 10\r"] = true, ["%1AVMT ?\r"] = true }

local function quiet()
	log.sink = function() end
end

local function copy(t, over)
	local out = {}
	for k, v in pairs(t) do out[k] = v end
	for k, v in pairs(over or {}) do out[k] = v end
	return out
end

local function timer(ms, fn)
	local t = C4:SetTimer(ms, function() fn() end)
	return { cancel = function() t:Cancel() end }
end

-- §4.7's queue as a double: one job in flight, coalescing by key (the
-- replaced job's done gets "superseded"), cancel by key (done gets
-- "cancelled"), refusals by rule, and beside every why a key of
-- queue.REASONS, as the real queue gives it. q:start() starts the next
-- job, q:finish() answers it: on_result first, then the job's done, as the
-- driver wires it.
local function new_queue(on_result)
	local q = { waiting = {}, inflight = nil, submitted = {}, started = {}, next_id = 0, refuse = nil }
	function q:submit(job)
		if self.refuse then
			local why, reason = self.refuse(job)
			if why then return nil, why, reason end
		end
		if job.key then
			for i, j in ipairs(self.waiting) do
				if j.key == job.key then
					table.remove(self.waiting, i)
					j.done({ op = j.op, outcome = "superseded", written = false, reason = "superseded" },
						{ attempts = 0, why = "replaced by a later command", reason = "superseded" })
					break
				end
			end
		end
		self.next_id = self.next_id + 1
		job.id = self.next_id
		self.submitted[#self.submitted + 1] = job
		self.waiting[#self.waiting + 1] = job
		return job.id
	end
	function q:start()
		assert(not self.inflight, "a job is in flight")
		self.inflight = assert(table.remove(self.waiting, 1), "nothing queued")
		self.started[#self.started + 1] = self.inflight
		return self.inflight
	end
	function q:finish(result, info)
		local job = assert(self.inflight, "nothing in flight")
		self.inflight = nil
		result.op = result.op or job.op
		if on_result then on_result(job, result) end
		job.done(result, info or { attempts = 1, server = result.server })
		return job
	end
	function q:cancel(key_or_id, why)
		for i = #self.waiting, 1, -1 do
			local j = self.waiting[i]
			if j.key == key_or_id or j.id == key_or_id then
				table.remove(self.waiting, i)
				j.done({ op = j.op, outcome = "cancelled", written = false, reason = "cancelled" },
					{ attempts = 0, why = why, reason = "cancelled" })
			end
		end
	end
	function q:idle() return self.inflight == nil and #self.waiting == 0 end
	return q
end

local function pj(job, raw)
	return { server = "pjlink", op = job.op, outcome = "replied", written = true, reply = assert(pjlink.reply(raw)) }
end
local function ok(job) return pj(job, "%1AVMT=OK\r") end
local function stores(code)
	return function(job) return pj(job, "%1AVMT=" .. code .. "\r") end
end

local function harness(cfg)
	local c4 = fake.install_c4()
	local h = { c4 = c4, records = {}, blanks = {}, dones = {} }
	local p
	h.q = new_queue(function(_, result) p:note(result) end)
	p = picture.new({
		now = function() return c4:GetTime() end,
		epoch = function() return EPOCH0 + math.floor(c4.now_ms / 1000) end,
		timer = timer, log = log, config = cfg or config, queue = h.q,
		on_outcome = function(rec) h.records[#h.records + 1] = rec end,
		on_blank = function(blanked, how) h.blanks[#h.blanks + 1] = { blanked, how } end,
	})
	h.p = p
	function h.serve(answer)
		local job = h.q:start()
		h.q:finish(answer(job))
		return job
	end
	function h.done(result, detail) h.dones[#h.dones + 1] = { result = result, detail = detail } end
	function h.sets()
		local out = {}
		for _, j in ipairs(h.q.submitted) do
			if j.op == "blank_set" then out[#out + 1] = j.pjlink end
		end
		return out
	end
	function h.only_allowed()
		for _, j in ipairs(h.q.submitted) do assert.is_true(ALLOWED[j.pjlink], tostring(j.pjlink)) end
	end
	return h
end

local function text(rec)
	return texts.last_action({ cmd = rec.cmd, what = rec.what, result = rec.result, reason = rec.reason,
		detail = rec.detail, ms = rec.ms })
end

describe("projector.picture", function()
	before_each(quiet)

	it("builds AVMT 11 and AVMT 10 only, on PJLink only; the other AVMT codes never", function()
		assert.same({ On = "11", Off = "10" }, picture.CODES)
		local h = harness()
		h.p:blank("On", "proxy")
		local set = h.q:start()
		assert.same({ "blank_set", "absolute", "blank", true }, { set.op, set.kind, set.key, set.changes_state })
		assert.equal("%1AVMT 11\r", set.pjlink)
		assert.is_nil(set.k01)
		h.q:finish(ok(set))
		local read = h.q:start()
		assert.same({ "blank_read", "query", false, "%1AVMT ?\r" }, { read.op, read.kind, read.changes_state, read.pjlink })
		assert.is_nil(read.k01)
		h.q:finish(stores("11")(read))
		h.p:blank("off")
		h.serve(ok)
		h.serve(stores("10"))
		h.p:blank("Toggle")
		h.serve(stores("10"))
		h.serve(ok)
		h.serve(stores("11"))
		assert.same({ "%1AVMT 11\r", "%1AVMT 10\r", "%1AVMT 11\r" }, h.sets())
		h.only_allowed()
		-- a stored audio-mute code is read, never built
		h.p:blank("Toggle")
		h.serve(stores("21"))
		h.serve(ok)
		h.serve(stores("11"))
		h.only_allowed()
	end)

	it("lands when the read-back returns the value set, saying what was set and when, never observed", function()
		local h = harness()
		h.p:blank("On", "programming")
		h.serve(ok)
		assert.same({}, h.records)          -- an OK is a receipt, not the blank
		h.serve(stores("11"))
		local rec = h.records[1]
		assert.same({ "blank", "On", "landed", "programming" }, { rec.cmd, rec.what, rec.result, rec.from })
		assert.same({ "On", "11" }, { rec.detail.stored, rec.detail.code })
		assert.equal(EPOCH0 + 1000, rec.detail.set_at)
		assert.equal("Picture blank On: landed (the projector stores On)", text(rec))
		local st = h.p:state()
		assert.same({ true, "set", EPOCH0 + 1000, "11" }, { st.blanked, st.how, st.at, st.code })
		assert.equal("Blanked by Control4 at " .. texts.hhmm(EPOCH0 + 1000), texts.picture(st))
		assert.same({ { true, "set" } }, h.blanks)
		for k in pairs(st) do assert.is_nil(k:find("observ"), k) end
		for k in pairs(rec.detail) do assert.is_nil(k:find("observ"), k) end
		h.c4.advance(60000)
		h.p:blank("Off")
		h.serve(ok)
		h.serve(stores("10"))
		assert.equal("Shown (set " .. texts.hhmm(EPOCH0 + 1060) .. ")", texts.picture(h.p:state()))
	end)

	it("sends a set once more when the read-back disagrees, then fails with what the projector stores", function()
		local h = harness()
		h.p:blank("On")
		h.serve(ok)
		h.serve(stores("10"))
		assert.same({}, h.records)
		h.serve(ok)
		h.serve(stores("10"))
		assert.is_true(h.q:idle())
		assert.same({ "%1AVMT 11\r", "%1AVMT 11\r" }, h.sets())
		local rec = h.records[1]
		assert.same({ "failed", "stored_other", "Off" }, { rec.result, rec.reason, rec.detail.stored })
		-- disagreeing once, then agreeing: landed after the one re-send
		h = harness()
		h.p:blank("Off")
		h.serve(ok)
		h.serve(stores("11"))
		h.serve(ok)
		h.serve(stores("10"))
		assert.equal("landed", h.records[1].result)
		assert.equal(2, #h.sets())
	end)

	it("Toggle reads the stored value first and sets the other one; an unread value sets nothing", function()
		local h = harness()
		h.p:blank("Toggle", "proxy")
		local read = h.q:start()
		assert.equal("blank_read", read.op)
		h.q:finish(stores("11")(read))
		local set = h.q:start()
		assert.equal("%1AVMT 10\r", set.pjlink)
		h.q:finish(ok(set))
		h.serve(stores("10"))
		assert.same({ "Off", "landed", true }, { h.records[1].what, h.records[1].result, h.records[1].detail.toggle })
		h = harness()
		h.p:blank("Toggle")
		h.serve(function(job) return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
			{ why = HOLDER_WHY, reason = "pjlink_held" } end)
		assert.same({ "Toggle", "failed", "pjlink_held" },
			{ h.records[1].what, h.records[1].result, h.records[1].reason })
		assert.same({}, h.sets())
	end)

	it("shows a stored 11 it did not set as stored by the projector, never as blanked by Control4", function()
		local h = harness()
		-- a never-used unit stores 11 while the picture is on (08 R2.3)
		h.q:submit({ op = "blank_read", kind = "query", prio = "poll", pjlink = pjlink.line("AVMT_Q"),
			done = function() end })
		h.serve(stores("11"))
		local st = h.p:state()
		assert.same({ true, "stored" }, { st.blanked, st.how })
		assert.equal("Stored by the projector as blanked; not set by this driver", texts.picture(st))
		assert.same({ { true, "stored" } }, h.blanks)
		assert.same({}, h.records)
		-- this driver sets 11: now it is Control4's
		h.p:blank("On")
		h.serve(ok)
		h.serve(stores("11"))
		assert.same({ true, "set" }, { h.p:state().blanked, h.p:state().how })
		-- another PJLink client sets 10 and then 11 again: stored, not ours
		h.p:note(stores("10")({ op = "blank_read" }))
		h.p:note(stores("11")({ op = "blank_read" }))
		assert.same({ true, "stored" }, { h.p:state().blanked, h.p:state().how })
		assert.same({ { true, "stored" }, { true, "set" }, { false, "stored" }, { true, "stored" } }, h.blanks)
	end)

	it("after a power-on, reads the blank and sets 10 once when the projector stores 11", function()
		local h = harness()
		h.p:after_power_on(h.done)
		local read = h.q:start()
		assert.equal("seq", read.prio)
		h.q:finish(stores("11")(read))
		local set = h.q:start()
		assert.equal("%1AVMT 10\r", set.pjlink)
		h.q:finish(ok(set))
		h.serve(stores("10"))
		assert.same({ "landed" }, { h.dones[1].result })
		assert.same({}, h.records)          -- the power sequence reports
		-- 11 again after the one set: failed, never sent twice
		h = harness()
		h.p:after_power_on(h.done)
		h.serve(stores("11"))
		h.serve(ok)
		h.serve(stores("11"))
		assert.same({ "failed", "stored_other" }, { h.dones[1].result, h.dones[1].detail.reason })
		assert.equal(1, #h.sets())
		-- not blanked: nothing set
		h = harness()
		h.p:after_power_on(h.done)
		h.serve(stores("10"))
		assert.same({ "unchanged" }, { h.dones[1].result })
		assert.same({}, h.sets())
		-- UNBLANK_ON_POWER_ON off: nothing read, nothing set
		h = harness(copy(config, { UNBLANK_ON_POWER_ON = false }))
		h.p:after_power_on(h.done)
		assert.same({ "unchanged", "switch_off" }, { h.dones[1].result, h.dones[1].detail.reason })
		assert.same({}, h.q.submitted)
	end)

	it("ends accepted, not confirmed, when PJLink cannot be read after the projector's OK", function()
		local h = harness()
		h.p:blank("On")
		h.serve(ok)
		h.serve(function(job) return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
			{ why = HOLDER_WHY, reason = "pjlink_held" } end)
		assert.same({ "accepted", "pjlink_held" }, { h.records[1].result, h.records[1].reason })
		assert.is_nil(h.p:state().blanked)
		-- nothing written: failed with the cause; the identity held: refused
		h = harness()
		h.p:blank("Off")
		h.serve(function(job)
			return { op = job.op, outcome = "busy", written = false, reason = "pjlink_held" },
				{ why = "no greeting: another system holds PJLink", reason = "pjlink_held" }
		end)
		assert.same({ "failed", "pjlink_held" }, { h.records[1].result, h.records[1].reason })
		h = harness()
		h.q.refuse = function(job)
			if job.changes_state then return "identity held", "identity_held" end
		end
		h.p:blank("On")
		assert.same({ "refused", "identity_held" }, { h.records[1].result, h.records[1].reason })
	end)

	it("reads the queue's reason key, never its words: a reworded why gives the same outcome and key", function()
		local function run(read_info, set_info)
			local h = harness()
			h.p:blank("On")
			if set_info then
				h.serve(function(job) return { op = job.op, outcome = "unusable", written = false }, set_info end)
				return h.records[1]
			end
			h.serve(ok)
			h.serve(function(job) return { op = job.op, outcome = "unusable", written = false }, read_info end)
			return h.records[1]
		end
		local a = run({ why = HOLDER_WHY, reason = "pjlink_held" })
		local b = run({ why = "PJLink: some other client has the port", reason = "pjlink_held" })
		assert.same({ "accepted", "pjlink_held" }, { a.result, a.reason })
		assert.same({ a.result, a.reason }, { b.result, b.reason })
		assert.equal(text(a), text(b))
		local c = run(nil, { why = "PJLink wants a password, said differently", reason = "pjlink_password_required" })
		assert.same({ "failed", "pjlink_password_required" }, { c.result, c.reason })
		-- a key outside queue.REASONS, or none, falls back to a generic key, never "error"
		assert.equal("not_read", run({ why = HOLDER_WHY, reason = "made_up" }).reason)
		assert.equal("not_read", run({ why = HOLDER_WHY }).reason)
		local d = run(nil, { why = "something new", reason = "made_up" })
		assert.same({ "failed", "not_sent", "something new" }, { d.result, d.reason, d.detail.why })
		-- submit's third value is the key when the queue refuses at once
		local h = harness()
		h.q.refuse = function() return "the identity, in other words", "identity_held" end
		h.p:blank("Off")
		assert.same({ "refused", "identity_held" }, { h.records[1].result, h.records[1].reason })
	end)

	it("lets a later blank supersede one not yet written: only the later one reaches the projector", function()
		local h = harness()
		h.p:blank("On")
		h.p:blank("Off")
		assert.same({ "On", "superseded" }, { h.records[1].what, h.records[1].result })
		h.serve(ok)
		h.serve(stores("10"))
		assert.same({ "Off", "landed" }, { h.records[2].what, h.records[2].result })
		for _, job in ipairs(h.q.started) do assert.is_not_equal("%1AVMT 11\r", job.pjlink) end
		-- refused: a state that is not On, Off or Toggle
		h.p:blank("Blink")
		assert.same({ "refused", "bad_state" }, { h.records[3].result, h.records[3].reason })
	end)

	it("stops: no reply of a stopped object acts", function()
		local h = harness()
		h.p:blank("On")
		local set = h.q:start()
		h.p:stop()
		h.q:finish(ok(set))
		assert.is_true(h.q:idle())
		assert.same({}, h.records)
		assert.is_nil(h.p:blank("Off"))
	end)
end)

-- Against the real queue, transport and tcp_tx, with the Lua fake projector
-- attached to the fake runtime (docs/fake-projector-design.md §7.5).
local have_stack = pcall(require, "projector.queue") and pcall(require, "projector.transport")
	and pcall(require, "common.tcp_tx")

local function stack()
	local fake_projector = require("helpers.fake_projector")
	local tcp_tx = require("common.tcp_tx")
	local transport = require("projector.transport")
	local queue = require("projector.queue")
	local c4 = fake.install_c4()
	local fp = fake_projector.new({ start = "on" })
	fp:attach(fake)
	local h = { c4 = c4, pj = fp, records = {} }
	local now = function() return c4:GetTime() end
	local tx = tcp_tx.new({ client = function() return C4:CreateTCPClient() end, timer = timer, now = now,
		log = log, config = config })
	local tr = transport.new({ now = now, timer = timer, log = log, config = config, tx = tx,
		address = function() return fake_projector.HOST end, password = function() return "" end,
		md5 = function(t) return fake_projector.md5_hex(t) end })
	local p
	local q = queue.new({ now = now, timer = timer, log = log, config = config, transport = tr,
		identity = { held = function() return false end },
		on_result = function(_, result) if p then p:note(result) end end })
	p = picture.new({ now = now, timer = timer, log = log, config = config, queue = q,
		epoch = function() return EPOCH0 end,
		on_outcome = function(rec) h.records[#h.records + 1] = rec end, on_blank = function() end })
	h.p = p
	return h
end

describe("projector.picture against the Lua fake projector", function()
	before_each(quiet)

	it("blanks the laser with one AVMT 11 and shows it back with one AVMT 10", function()
		if not have_stack then return pending("projector.queue, projector.transport or common.tcp_tx not there yet") end
		local h = stack()
		h.p:blank("On")
		h.c4.advance(10000)
		assert.same({ "landed", "On" }, { h.records[1].result, h.records[1].detail.stored })
		assert.equal(1, h.pj:count({ kind = "rx", cmd = "AVMT 11" }))
		assert.equal(1, h.pj:count({ action = "laser:off" }))
		h.p:blank("Off")
		h.c4.advance(10000)
		assert.equal("landed", h.records[2].result)
		assert.equal(1, h.pj:count({ kind = "rx", cmd = "AVMT 10" }))
		assert.equal(1, h.pj:count({ action = "laser:on" }))
		for _, e in ipairs(h.pj:log({ kind = "rx", server = "pjlink" })) do
			assert.is_true(ALLOWED[(e.bytes or ""):gsub("\\r", "\r")] ~= nil or e.holder == true, tostring(e.bytes))
		end
	end)

	it("Toggle on a never-used unit reads its stored 11 and sets 10", function()
		if not have_stack then return pending("projector.queue, projector.transport or common.tcp_tx not there yet") end
		local h = stack()
		h.p:blank("Toggle")
		h.c4.advance(10000)
		assert.same({ "Off", "landed" }, { h.records[1].what, h.records[1].result })
		assert.equal(2, h.pj:count({ kind = "rx", cmd = "AVMT ?" }))   -- the toggle's read and the read-back
		assert.equal(1, h.pj:count({ kind = "rx", cmd = "AVMT 10" }))
		assert.equal(0, h.pj:count({ kind = "rx", cmd = "AVMT 11" }))
	end)
end)
