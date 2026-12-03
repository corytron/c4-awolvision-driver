-- projector/keys.lua: the navigation keys of docs/v1-design.md §4.11 (§5.2,
-- §5.3, §5.7; decision V12). The presses run against a queue double built
-- from §4.7's interface (jobs wait until the spec starts and answers one), the
-- real PJLink codec and the real texts; the last block runs them on the real
-- queue, transport and tcp_tx against the Lua fake projector and counts, from
-- its log, the lines it received for each press.

local fake = require("helpers.fake_c4")
local log = require("common.log")
local config = require("projector.config")
local pjlink = require("projector.pjlink")
local texts = require("projector.texts")
local keys = require("projector.keys")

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

-- §4.7's queue as a double: one job in flight, one key in flight (a key job
-- while another is queued or in flight is refused), refusals by rule, and
-- beside every why a key of queue.REASONS, as the real queue gives it. The
-- spec starts the next job with q:start() and answers it with q:finish().
local function new_queue()
	local q = { waiting = {}, inflight = nil, submitted = {}, next_id = 0, refuse = nil }
	function q:submit(job)
		if self.refuse then
			local why, reason = self.refuse(job)
			if why then return nil, why, reason end
		end
		if job.kind == "key" then
			if self.inflight and self.inflight.kind == "key" then return nil, "one key in flight", "key_in_flight" end
			for _, j in ipairs(self.waiting) do
				if j.kind == "key" then return nil, "one key in flight", "key_in_flight" end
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
		return self.inflight
	end
	function q:finish(result, info)
		local job = assert(self.inflight, "nothing in flight")
		self.inflight = nil
		result.op = result.op or job.op
		job.done(result, info or { attempts = 1, server = result.server })
		return job
	end
	function q:cancel() end
	function q:idle() return self.inflight == nil and #self.waiting == 0 end
	return q
end

local function rcnc_ok(job)
	return { server = "pjlink", op = job.op, outcome = "replied", written = true,
		reply = assert(pjlink.reply("%2RCNC=OK\r\r")) }
end
local function k01_ack(job)
	return { server = "k01", op = job.op, outcome = "replied", written = true, reply = { ack = true } }
end
local function no_reply(job)
	return { server = "pjlink", op = job.op, outcome = "reply_timeout", written = true, reason = "no_reply" }
end

local function text(rec)
	return texts.last_action({ cmd = rec.cmd, what = rec.what, result = rec.result, reason = rec.reason,
		detail = rec.detail, ms = rec.ms })
end

local function harness(opts)
	opts = opts or {}
	local c4 = fake.install_c4()
	local h = { c4 = c4, records = {}, ready = true, ready_why = nil }
	h.q = new_queue()
	h.k = keys.new({
		now = function() return c4:GetTime() end, epoch = function() return 1796000000 end,
		timer = timer, log = log, config = opts.config or config, queue = h.q,
		ready = function() return h.ready, h.ready_why end,
		on_outcome = function(rec) h.records[#h.records + 1] = rec end,
	})
	function h.serve(answer)
		local job = h.q:start()
		h.q:finish(answer(job))
		return job
	end
	function h.keyjobs()
		local n = 0
		for _, j in ipairs(h.q.submitted) do
			if j.op == "key" then n = n + 1 end
		end
		return n
	end
	return h
end

describe("projector.keys", function()
	before_each(quiet)

	it("maps the nine keys to RCNC 0-8 and their 4660 rows, and the proxy's commands to keys", function()
		local want = {
			up = { 0, "key_up" }, down = { 1, "key_down" }, left = { 2, "key_left" }, right = { 3, "key_right" },
			ok = { 4, "key_enter" }, back = { 5, "key_back" }, menu = { 6, "key_menu" },
			settings = { 7, "key_settings" }, home = { 8 },
		}
		local n = 0
		for key, def in pairs(keys.KEYS) do
			n = n + 1
			assert.same(want[key], { def.rcnc, def.k01 }, key)
			assert.equal(texts.KEY_NAMES[key], def.name)
		end
		assert.equal(9, n)
		local proxy = {
			UP = "up", DOWN = "down", LEFT = "left", RIGHT = "right", ENTER = "ok", BACK = "back", CANCEL = "back",
			EXIT = "back", MENU = "menu", SETTINGS = "settings", HOME = "home",
		}
		for cmd, key in pairs(proxy) do
			assert.equal(key, keys.PROXY[cmd], cmd)
			assert.same({ key, "press" }, { keys.proxy(cmd) })
		end
		for _, cmd in ipairs({ "UP", "DOWN", "LEFT", "RIGHT", "ENTER", "MENU", "SETTINGS", "HOME" }) do
			assert.same({ proxy[cmd], "hold" }, { keys.proxy("START_" .. cmd) })
			assert.same({ proxy[cmd], "release" }, { keys.proxy("STOP_" .. cmd) })
		end
		assert.is_nil(keys.proxy("PULSE_VOL_UP"))
		assert.is_nil(keys.proxy(nil))
	end)

	it("keeps one key in flight and drops an extra press with the reason", function()
		local h = harness()
		assert.is_true(h.k:press("up", "proxy"))
		assert.is_true(h.k:busy())
		local ok, why = h.k:press("down", "proxy")
		assert.is_nil(ok)
		assert.equal("key_in_flight", why)
		assert.equal(1, h.keyjobs())
		assert.equal(1, #h.records)
		assert.same({ "key", "down", "refused", "key_in_flight" },
			{ h.records[1].cmd, h.records[1].what, h.records[1].result, h.records[1].reason })
		assert.equal("Key Down: dropped (another key was still in flight)", text(h.records[1]))
		h.serve(rcnc_ok)
		assert.equal("Key Up: accepted", text(h.records[2]))
		assert.is_false(h.k:busy())
		-- the next press goes once the reply came, never queued behind the first
		assert.is_true(h.k:press("down"))
		assert.equal(2, h.keyjobs())
	end)

	it("never writes a key twice for one press: a press with no reply is reported and not repeated", function()
		local h = harness()
		h.k:press("ok", "proxy")
		local job = h.q:start()
		assert.same({ "key", "key", "user", true, "ok" }, { job.op, job.kind, job.prio, job.changes_state, job.name })
		assert.equal("%2RCNC 4\r", job.pjlink)
		assert.equal("key_enter", job.k01)
		assert.equal(config.KEY_REPLY_MS, job.reply_ms)
		h.q:finish(no_reply(job))
		h.c4.advance(config.KEY_HOLD_MAX_MS * 2)
		assert.equal(1, h.keyjobs())
		assert.is_true(h.q:idle())
		local rec = h.records[1]
		assert.same({ "failed", "no_reply" }, { rec.result, rec.reason })
		assert.equal("Key OK: no answer in 5 s: it may have been pressed; not repeated", text(rec))
		-- nothing written: failed with the cause, and still one job for the press
		h = harness()
		h.k:press("up")
		h.serve(function(j)
			return { op = j.op, outcome = "unusable", written = false, reason = "pjlink_held" },
				{ attempts = 0, why = "another system holds PJLink (no greeting); resting 30 s", reason = "pjlink_held" }
		end)
		h.c4.advance(config.KEY_HOLD_MAX_MS)
		assert.equal(1, h.keyjobs())
		assert.same({ "failed", "pjlink_held" }, { h.records[1].result, h.records[1].reason })
		-- a 4660 acknowledgement (the queue's fallback) is a receipt like PJLink's
		h = harness()
		h.k:press("left")
		h.serve(k01_ack)
		assert.same({ "accepted", "k01" }, { h.records[1].result, h.records[1].detail.server })
	end)

	it("repeats a held key one press at a time after each reply, until it is released", function()
		local h = harness()
		assert.is_true(h.k:hold("up"))
		h.serve(rcnc_ok)
		assert.is_true(h.q:idle())                -- nothing before KEY_REPEAT_MS
		h.c4.advance(config.KEY_REPEAT_MS - 1)
		assert.is_true(h.q:idle())
		h.c4.advance(1)
		local second = h.serve(rcnc_ok)
		assert.equal("%2RCNC 0\r", second.pjlink)
		h.c4.advance(config.KEY_REPEAT_MS)
		assert.equal(1, #h.q.waiting)
		h.q:start()                               -- the third press is in flight
		h.k:release("up")
		assert.same({}, h.records)                -- the hold ends with that press's reply
		h.q:finish(rcnc_ok({ op = "key" }))
		h.c4.advance(config.KEY_HOLD_MAX_MS)
		assert.equal(3, h.keyjobs())
		assert.equal(1, #h.records)
		local rec = h.records[1]
		assert.same({ "up", "accepted", 3, "released", true },
			{ rec.what, rec.result, rec.detail.presses, rec.detail.ended, rec.detail.hold })
		-- released between two presses: it ends at once
		h = harness()
		h.k:hold("down")
		h.serve(rcnc_ok)
		h.k:release("down")
		h.c4.advance(config.KEY_HOLD_MAX_MS)
		assert.equal(1, h.keyjobs())
		assert.same({ 1, "released" }, { h.records[1].detail.presses, h.records[1].detail.ended })
	end)

	it("stops a held key at KEY_HOLD_MAX_MS when no release comes", function()
		local h = harness(copy(config, {}))
		h.k:hold("right")
		local presses = 0
		for _ = 1, 1000 do
			if h.q:idle() then break end
			h.serve(rcnc_ok)
			presses = presses + 1
			h.c4.advance(config.KEY_REPEAT_MS)
		end
		assert.equal(math.ceil(config.KEY_HOLD_MAX_MS / config.KEY_REPEAT_MS), presses)
		assert.equal(1, #h.records)
		assert.same({ "accepted", "cap", presses }, { h.records[1].result, h.records[1].detail.ended,
			h.records[1].detail.presses })
		h.c4.advance(config.KEY_HOLD_MAX_MS)
		assert.equal(presses, h.keyjobs())
	end)

	it("ends a hold at a late reply and does not repeat that press", function()
		local h = harness()
		h.k:hold("menu")
		h.serve(rcnc_ok)
		h.c4.advance(config.KEY_REPEAT_MS)
		h.serve(no_reply)
		h.c4.advance(config.KEY_HOLD_MAX_MS)
		assert.equal(2, h.keyjobs())
		assert.equal(1, #h.records)
		local rec = h.records[1]
		assert.same({ "failed", "no_reply", 1 }, { rec.result, rec.reason, rec.detail.presses })
		assert.is_false(h.k:busy())
	end)

	it("refuses a key while the projector is not ready, with the reason, and sends nothing", function()
		local h = harness()
		h.ready = false
		local ok, why = h.k:press("up", "programming")
		assert.is_nil(ok)
		assert.equal("projector_off", why)
		assert.same({ "refused", "projector_off", "programming" },
			{ h.records[1].result, h.records[1].reason, h.records[1].from })
		assert.equal("Key Up: not sent (the projector is off)", text(h.records[1]))
		h.ready_why = "projector_starting"
		h.k:hold("down")
		assert.same({ "down", "refused", "projector_starting", true },
			{ h.records[2].what, h.records[2].result, h.records[2].reason, h.records[2].detail.hold })
		assert.equal(0, h.keyjobs())
		h.ready = true
		h.q.refuse = function(job)
			if job.changes_state then return "identity held", "identity_held" end
		end
		h.k:press("back")
		assert.same({ "refused", "identity_held" }, { h.records[3].result, h.records[3].reason })
		h.k:press("select")
		assert.same({ "select", "refused", "unknown_key" }, { h.records[4].what, h.records[4].result, h.records[4].reason })
		assert.equal(0, h.keyjobs())
	end)

	it("reads the queue's reason key, never its words: a reworded why gives the same outcome and key", function()
		local function run(info)
			local h = harness()
			h.k:press("up")
			h.serve(function(j) return { op = j.op, outcome = "unusable", written = false }, info end)
			return h.records[1]
		end
		local a = run({ why = "another system holds PJLink (no greeting); resting 30 s", reason = "pjlink_held" })
		local b = run({ why = "PJLink: some other client has the port", reason = "pjlink_held" })
		assert.same({ "failed", "pjlink_held" }, { a.result, a.reason })
		assert.same({ a.result, a.reason }, { b.result, b.reason })
		assert.equal(text(a), text(b))
		-- the key decides a refusal too: identity_held is refused whatever the words
		local c = run({ why = "the identity check holds every command", reason = "identity_held" })
		assert.same({ "refused", "identity_held" }, { c.result, c.reason })
		-- a key outside queue.REASONS, or none, falls back to a generic key, never "error"
		local d = run({ why = "something new", reason = "made_up" })
		assert.same({ "failed", "not_sent", "something new" }, { d.result, d.reason, d.detail.why })
		assert.equal("not_sent", run({ why = "no key at all" }).reason)
		-- submit's third value is the key when the queue refuses at once
		local h = harness()
		h.q.refuse = function() return "refused, in new words", "identity_held" end
		h.k:press("down")
		assert.same({ "refused", "identity_held" }, { h.records[1].result, h.records[1].reason })
		h.q.refuse = function() return "refused, in new words" end
		h.k:press("down")
		assert.same({ "failed", "not_sent" }, { h.records[2].result, h.records[2].reason })
	end)

	it("sends Home on PJLink only: its job carries no 4660 frame", function()
		local h = harness()
		h.k:press("home")
		local job = h.q:start()
		assert.equal("%2RCNC 8\r", job.pjlink)
		assert.is_nil(job.k01)
		assert.equal("home", job.name)
		for key, def in pairs(keys.KEYS) do
			if key ~= "home" then assert.is_string(def.k01, key) end
		end
	end)

	it("stops: no repeat of a stopped hold fires", function()
		local h = harness()
		h.k:hold("up")
		h.serve(rcnc_ok)
		h.k:stop()
		h.c4.advance(config.KEY_HOLD_MAX_MS)
		assert.equal(1, h.keyjobs())
		assert.same({}, h.records)
		assert.is_nil(h.k:press("up"))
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
	local pj = fake_projector.new({ start = "on" })
	pj:attach(fake)
	local h = { c4 = c4, pj = pj, records = {} }
	local now = function() return c4:GetTime() end
	local tx = tcp_tx.new({ client = function() return C4:CreateTCPClient() end, timer = timer, now = now,
		log = log, config = config })
	local tr = transport.new({ now = now, timer = timer, log = log, config = config, tx = tx,
		address = function() return fake_projector.HOST end, password = function() return "" end,
		md5 = function(t) return fake_projector.md5_hex(t) end })
	local q = queue.new({ now = now, timer = timer, log = log, config = config, transport = tr,
		identity = { held = function() return false end } })
	h.k = keys.new({ now = now, timer = timer, log = log, config = config, queue = q,
		ready = function() return true end, on_outcome = function(rec) h.records[#h.records + 1] = rec end })
	-- the lines the fake received from the driver, on either server
	function h.lines(filter)
		local n = 0
		for _, e in ipairs(pj:log(filter or { kind = "rx" })) do
			if not e.holder then n = n + 1 end
		end
		return n
	end
	return h
end

describe("projector.keys against the Lua fake projector", function()
	before_each(quiet)

	it("receives exactly one line for each key press", function()
		if not have_stack then return pending("projector.queue, projector.transport or common.tcp_tx not there yet") end
		local h = stack()
		local order = { "up", "down", "left", "right", "ok", "back", "menu", "settings", "home" }
		for i, key in ipairs(order) do
			assert.is_true(h.k:press(key))
			h.c4.advance(3000)
			assert.equal(i, h.lines(), key)
			assert.equal(1, h.pj:count({ kind = "rx", cmd = "RCNC " .. keys.KEYS[key].rcnc }), key)
		end
		assert.equal(#order, #h.records)
		for _, rec in ipairs(h.records) do assert.equal("accepted", rec.result) end
	end)

	it("receives one line for a press whose reply is lost or late, and the press is not repeated", function()
		if not have_stack then return pending("projector.queue, projector.transport or common.tcp_tx not there yet") end
		local h = stack()
		h.pj:fault("lose_reply", { server = "pjlink", count = 1 })
		h.k:press("ok")
		h.c4.advance(30000)
		assert.equal(1, h.lines())
		assert.same({ "failed", "no_reply" }, { h.records[1].result, h.records[1].reason })
		h = stack()
		h.pj:fault("reply_delay", { server = "pjlink", count = 1, ms = 8000 })
		h.k:press("back")
		h.c4.advance(30000)
		assert.equal(1, h.lines())
		assert.equal(1, #h.records)
	end)

	it("receives one line per accepted press of a held key", function()
		if not have_stack then return pending("projector.queue, projector.transport or common.tcp_tx not there yet") end
		local h = stack()
		h.k:hold("down")
		h.c4.advance(2000)
		h.k:release("down")
		h.c4.advance(10000)
		local rec = h.records[1]
		assert.equal("accepted", rec.result)
		assert.is_true(rec.detail.presses >= 2)
		assert.equal(rec.detail.presses, h.lines())
	end)
end)
