-- projector/avmt.lua: the one AVMT set-then-read sequence at a time
-- (docs/v1-design.md §4.25, §1.3 ARA3, V52; docs/av-compliance-review.md
-- section 5.5). The lane is tested alone with fake time, then with the real
-- picture.lua and volume.lua sharing it, on a queue double built from §4.7's
-- interface: a mute inside a blank's set-to-read-back window and a blank inside
-- a mute's each end with both records right and the projector's lines in
-- arrival order, and the two never coalesce by queue key.

local fake = require("helpers.fake_c4")
local log = require("common.log")
local config = require("projector.config")
local pjlink = require("projector.pjlink")
local avmt = require("projector.avmt")
local picture = require("projector.picture")
local volume = require("projector.volume")

local EPOCH0 = 1796000000

local function copy(t, over)
	local out = {}
	for k, v in pairs(t) do out[k] = v end
	for k, v in pairs(over or {}) do out[k] = v end
	return out
end

local lines
local function capture()
	lines = {}
	log.sink = function(line) lines[#lines + 1] = line end
end

local function timer(ms, fn)
	local t = C4:SetTimer(ms, function() fn() end)
	return { cancel = function() t:Cancel() end }
end

local function new_lane(over)
	local c4 = fake.install_c4()
	local ctx = { now = function() return c4:GetTime() end, timer = timer, log = log, config = config }
	for k, v in pairs(over or {}) do ctx[k] = v end
	return avmt.new(ctx), c4
end

describe("projector.avmt", function()
	before_each(capture)

	describe("the lane", function()
		it("starts a caller at once when it is free, and is busy until it releases", function()
			local av = new_lane()
			assert.is_false(av:busy())
			local got
			local h = assert(av:acquire("blank", function(release) got = release end))
			assert.is_function(got)
			assert.is_true(av:busy())
			assert.equal("blank", av:holder())
			assert.equal("running", h:state())
			assert.equal(0, av:queued())
			assert.is_true(got())
			assert.is_false(av:busy())
			assert.is_nil(av:holder())
			assert.equal("done", h:state())
		end)

		it("releases once: a second release changes nothing, and does not free another's turn", function()
			local av = new_lane()
			local first, second
			av:acquire("blank", function(release) first = release end)
			av:acquire("mute", function(release) second = release end)
			assert.is_nil(second)
			assert.is_true(first())
			assert.is_false(first())
			assert.equal("mute", av:holder())
			-- the old holder's release is not the new holder's
			assert.is_false(first())
			assert.is_true(av:busy())
			assert.is_true(second())
			assert.is_false(av:busy())
		end)

		it("serves callers in arrival order, whatever their names, one at a time", function()
			local av = new_lane()
			local order, releases = {}, {}
			for i, name in ipairs({ "blank", "mute", "mute", "blank", "mute" }) do
				av:acquire(name, function(release)
					order[#order + 1] = i
					releases[i] = release
				end)
			end
			assert.same({ 1 }, order)
			assert.equal(4, av:queued())
			for i = 1, 4 do
				assert.is_true(releases[i]())
				assert.same(i + 1, order[#order])
				assert.equal(4 - i, av:queued())
			end
			assert.same({ 1, 2, 3, 4, 5 }, order)
			assert.equal("mute", av:holder())
			releases[5]()
			assert.is_false(av:busy())
		end)

		it("a caller waiting does not start before its turn, even if it calls its release", function()
			local av = new_lane()
			local first
			av:acquire("blank", function(release) first = release end)
			local started = false
			local h = av:acquire("mute", function() started = true end)
			assert.is_false(h.release())
			assert.is_false(started)
			assert.equal("waiting", h:state())
			first()
			assert.is_true(started)
		end)

		it("refuses an unknown name, a start that is not a function, and anything once stopped", function()
			local av = new_lane()
			assert.same({ nil, "unknown name" }, { av:acquire("laser", function() end) })
			assert.same({ nil, "unknown name" }, { av:acquire(nil, function() end) })
			assert.same({ nil, "unknown name" }, { av:acquire(5, function() end) })
			assert.same({ nil, "start is not a function" }, { av:acquire("blank", nil) })
			assert.same({ nil, "start is not a function" }, { av:acquire("mute", "go") })
			assert.is_false(av:busy())
			av:stop()
			assert.same({ nil, "stopped" }, { av:acquire("blank", function() end) })
		end)

		it("drops a caller that is still waiting, and only one that is", function()
			local av = new_lane()
			local first
			local a = av:acquire("blank", function(release) first = release end)
			local ran = {}
			local b = av:acquire("mute", function() ran.b = true end)
			local c = av:acquire("blank", function(release)
				ran.c = true
				release()
			end)
			assert.is_false(a:cancel())          -- it has the lane: it must release
			assert.equal("running", a:state())   -- and a refused cancel leaves it running, its turn untouched
			assert.equal("blank", av:holder())
			assert.is_true(b:cancel())
			assert.equal("cancelled", b:state())
			assert.is_false(b:cancel())
			assert.equal(1, av:queued())
			first()
			assert.is_nil(ran.b)
			assert.is_true(ran.c)
			assert.is_false(av:busy())
			assert.equal("done", c:state())
			assert.is_false(c:cancel())          -- a caller that is over cannot be cancelled either
			assert.equal("done", c:state())
		end)

		it("goes on with the next caller when one ends inside its own start, with no deep recursion", function()
			local av = new_lane()
			local first
			av:acquire("blank", function(release) first = release end)
			local n, count = 2000, 0
			for _ = 1, n do
				av:acquire("mute", function(release)
					count = count + 1
					release()
				end)
			end
			assert.equal(0, count)
			first()
			assert.equal(n, count)
			assert.is_false(av:busy())
			assert.equal(0, av:queued())
		end)

		it("takes the lane back from a start that raises, logs it, and starts the next one", function()
			local av = new_lane()
			local ran
			av:acquire("blank", function() error("boom") end)
			assert.is_false(av:busy())
			local found = false
			for _, line in ipairs(lines) do
				if line:find("boom", 1, true) then found = true end
			end
			assert.is_true(found)
			-- and one raising while others wait
			local first
			av:acquire("mute", function(release) first = release end)
			av:acquire("blank", function() error("again") end)
			av:acquire("mute", function(release)
				ran = true
				release()
			end)
			first()
			assert.is_true(ran)
			assert.is_false(av:busy())
		end)

		it("takes the lane from a holder that never releases it, with a warning, after the lease", function()
			local av, c4 = new_lane()
			local first
			av:acquire("blank", function(release) first = release end)
			local second
			av:acquire("mute", function(release) second = release end)
			local lease = avmt.lease_ms(config)
			c4.advance(lease - 1)
			assert.is_nil(second)
			assert.equal("blank", av:holder())
			c4.advance(1)
			assert.is_function(second)
			assert.equal("mute", av:holder())
			local warned = false
			for _, line in ipairs(lines) do
				if line:find("WARN", 1, true) and line:find("avmt", 1, true) then warned = true end
			end
			assert.is_true(warned)
			-- the old holder's late release is ignored and does not end the new holder's turn
			assert.is_false(first())
			assert.equal("mute", av:holder())
			second()
			assert.is_false(av:busy())
		end)

		it("works the lease out from the config: twice the worst sequence, parking by the queue counted", function()
			-- a Toggle: its read, a set with its read-back, one re-send with its read-back: five exchanges, and each
			-- of the two sets may be parked up to SETTLE_MAX_MS while an address is being confirmed (v1 section 4.7)
			local exchange = config.CONNECT_MS + config.GREETING_MS + config.REPLY_MS
			local worst = 2 * config.SETTLE_MAX_MS + 5 * exchange
			assert.equal(2 * worst, avmt.lease_ms(config))
			assert.equal(avmt.LEASE_MS, avmt.lease_ms(config))     -- the fallback is the same sum at the defaults
			assert.is_true(avmt.lease_ms(config) >= 180000)
			-- it follows the rows: a longer parking, or a slower exchange, a longer lease
			assert.equal(2 * (2 * 60000 + 5 * exchange), avmt.lease_ms(copy(config, { SETTLE_MAX_MS = 60000 })))
			assert.equal(2 * (2 * config.SETTLE_MAX_MS + 5 * (exchange + 1000)),
				avmt.lease_ms(copy(config, { REPLY_MS = config.REPLY_MS + 1000 })))
			-- without the rows, or without a config, the constant; an explicit lease_ms wins
			assert.equal(avmt.LEASE_MS, avmt.lease_ms(nil))
			assert.equal(avmt.LEASE_MS, avmt.lease_ms({}))
			assert.equal(avmt.LEASE_MS, avmt.lease_ms({ CONNECT_MS = 3000 }))
			-- a holder that is only slow keeps the lane for the whole worst case, parking included
			local av, c4 = new_lane()
			local first
			av:acquire("blank", function(release) first = release end)
			c4.advance(worst + exchange)
			assert.equal("blank", av:holder())
			assert.is_true(first())
			assert.same({}, lines)
			-- and the lane's own lease is the derived one
			local derived, c42 = new_lane({ config = copy(config, { SETTLE_MAX_MS = 60000 }) })
			derived:acquire("mute", function() end)
			c42.advance(avmt.lease_ms(config) + 1)
			assert.equal("mute", derived:holder())                  -- 60 s of parking: the longer lease is still running
			c42.advance(avmt.lease_ms(copy(config, { SETTLE_MAX_MS = 60000 })) - avmt.lease_ms(config))
			assert.is_false(derived:busy())
		end)

		it("the lease starts afresh for each holder and ends with its release", function()
			local av, c4 = new_lane({ lease_ms = 5000 })
			local first, second
			av:acquire("blank", function(release) first = release end)
			c4.advance(4000)
			first()
			av:acquire("mute", function(release) second = release end)
			c4.advance(4999)
			assert.equal("mute", av:holder())
			c4.advance(1)
			assert.is_false(av:busy())
			assert.is_false(second())
			-- one warning only, for the holder that never released: the first one's lease ended with its release
			assert.equal(1, #lines)
			assert.truthy(lines[1]:find("mute held the lane", 1, true))
			-- and no timer is left behind by a holder that released
			lines = {}
			av:acquire("blank", function(release) release() end)
			c4.advance(60000)
			assert.is_false(av:busy())
			assert.same({}, lines)
		end)

		it("stops: waiting callers never start, a late release is ignored, nothing is left running", function()
			local av, c4 = new_lane()
			local first, ran
			av:acquire("blank", function(release) first = release end)
			local w = av:acquire("mute", function() ran = true end)
			av:stop()
			assert.is_false(av:busy())
			assert.equal(0, av:queued())
			assert.equal("cancelled", w:state())
			assert.is_false(first())
			c4.advance(avmt.lease_ms(config) * 2)
			assert.is_nil(ran)
			assert.same({}, lines)
		end)

		it("is pure of C4: only its own context's timer is used", function()
			local saved = rawget(_G, "C4")
			_G.C4 = setmetatable({}, { __index = function(_, k) error("C4." .. tostring(k) .. " used") end })
			package.loaded["projector.avmt"] = nil
			local ok, err = pcall(function()
				local fresh = require("projector.avmt")
				local made = {}
				local av = fresh.new({ timer = function(ms, fn)
					made[#made + 1] = { ms = ms, fn = fn }
					return { cancel = function() made[#made].cancelled = true end }
				end })
				local got
				av:acquire("blank", function(release) got = release end)
				assert.equal(fresh.LEASE_MS, made[1].ms)
				got()
				assert.is_true(made[1].cancelled)
				-- no timer at all: no lease, still a lane
				local plain = fresh.new({})
				local g2
				plain:acquire("mute", function(release) g2 = release end)
				assert.is_true(plain:busy())
				g2()
				assert.is_false(plain:busy())
			end)
			_G.C4 = saved
			package.loaded["projector.avmt"] = avmt
			assert(ok, err)
		end)
	end)
end)

-- The lane shared by the real picture and volume, on §4.7's queue as a double.
local function new_queue(on_result)
	local q = { waiting = {}, inflight = nil, submitted = {}, started = {}, next_id = 0 }
	function q:submit(job)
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

-- the shared block runs in the audio frame (V52): the last known blank state and the Toggle's refusal are its
local AUDIO = copy(config, { AUDIO_FRAME = true })

local function pair(cfg)
	cfg = cfg or AUDIO
	local c4 = fake.install_c4()
	local h = { c4 = c4, records = {}, mutes = {}, blanks = {} }
	local p
	h.q = new_queue(function(_, result) p:note(result) end)
	h.av = avmt.new({ now = function() return c4:GetTime() end, timer = timer, log = log, config = cfg })
	local function base()
		return { now = function() return c4:GetTime() end,
			epoch = function() return EPOCH0 + math.floor(c4.now_ms / 1000) end,
			timer = timer, log = log, config = cfg, queue = h.q, avmt = h.av,
			on_outcome = function(rec) h.records[#h.records + 1] = rec end }
	end
	local pctx = base()
	pctx.on_blank = function(blanked, how) h.blanks[#h.blanks + 1] = { blanked, how } end
	p = picture.new(pctx)
	local vctx = base()
	vctx.ready = function() return true end
	vctx.on_mute = function(muted, output) h.mutes[#h.mutes + 1] = { muted, output } end
	h.p, h.vo = p, volume.new(vctx)
	function h.serve(answer)
		local job = h.q:start()
		h.q:finish(answer(job))
		return job
	end
	-- the projector's lines, in the order they were started
	function h.ops()
		local out = {}
		for _, j in ipairs(h.q.started) do out[#out + 1] = j.op end
		return out
	end
	function h.by(cmd)
		local out = {}
		for _, r in ipairs(h.records) do
			if r.cmd == cmd then out[#out + 1] = r end
		end
		return out
	end
	return h
end

describe("projector.avmt shared by picture and volume (ARA3)", function()
	before_each(capture)

	it("holds a mute that arrives inside a blank's set-to-read-back window until the blank has read back", function()
		local h = pair()
		h.p:blank("On")
		h.serve(ok)                                  -- the blank's set is written; its read-back is next
		assert.is_true(h.vo:mute("On", "proxy", 4000))
		assert.is_true(h.av:busy())
		assert.equal("blank", h.av:holder())
		-- the mute's set does not reach the queue while the blank has the lane
		assert.same({ "blank_set", "blank_read" }, (function()
			local ops = {}
			for _, j in ipairs(h.q.submitted) do ops[#ops + 1] = j.op end
			return ops
		end)())
		h.serve(stores("11"))                        -- the blank's read-back: the blank landed
		assert.same({ "blank" }, { h.records[1].cmd })
		assert.same({ "landed", "On" }, { h.records[1].result, h.records[1].what })
		assert.equal("mute", h.av:holder())
		h.serve(ok)                                  -- the mute's set
		h.serve(stores("21"))                        -- and its read-back
		assert.same({ "blank_set", "blank_read", "mute_set", "mute_read" }, h.ops())
		assert.same({ "blank", "mute" }, { h.records[1].cmd, h.records[2].cmd })
		assert.same({ "accepted", "On", "21" },
			{ h.records[2].result, h.records[2].detail.stored, h.records[2].detail.code })
		assert.same({ { true, 4000 } }, h.mutes)
		assert.is_false(h.av:busy())
		-- the blank is still the last known: the mute's 21 says nothing of the laser
		local st = h.p:state()
		assert.same({ true, "set", "21", true }, { st.blanked, st.how, st.code, st.last_known })
	end)

	it("holds a blank that arrives inside a mute's set-to-read-back window until the mute has read back", function()
		local h = pair()
		h.vo:mute("On")
		h.serve(ok)                                  -- the mute's set is written
		h.p:blank("On")
		assert.equal("mute", h.av:holder())
		assert.equal(1, #h.q.waiting)                -- the mute's read-back, and no blank_set
		assert.equal("mute_read", h.q.waiting[1].op)
		h.serve(stores("21"))                        -- the mute's read-back
		assert.same({ "mute" }, { h.records[1].cmd })
		assert.same({ { true, 4000 } }, h.mutes)
		assert.equal("blank", h.av:holder())
		h.serve(ok)
		h.serve(stores("11"))
		assert.same({ "mute_set", "mute_read", "blank_set", "blank_read" }, h.ops())
		assert.same({ "blank", "On", "landed" }, { h.records[2].cmd, h.records[2].what, h.records[2].result })
		assert.same({ true, "set", false }, { h.p:state().blanked, h.p:state().how, h.p:state().last_known or false })
		assert.is_false(h.av:busy())
	end)

	it("never coalesces the two by queue key: a mute never replaces a queued blank, nor the reverse", function()
		local h = pair()
		h.p:blank("On")
		h.vo:mute("On")
		h.p:blank("Off")      -- supersedes the first blank only (its set was queued); the mute, which came before
		                      -- this blank, takes the lane when the first blank ends
		h.serve(ok)
		h.serve(stores("21"))
		h.serve(ok)
		h.serve(stores("10"))
		local keys = {}
		for _, j in ipairs(h.q.submitted) do
			if j.op == "blank_set" then keys.blank = j.key end
			if j.op == "mute_set" then keys.mute = j.key end
		end
		assert.same({ blank = "blank", mute = "mute" }, keys)
		assert.is_not_equal(keys.blank, keys.mute)
		-- arrival order: blank On (superseded before it was sent), mute, blank Off
		assert.same({ "mute_set", "mute_read", "blank_set", "blank_read" }, h.ops())
		local blank, mute = h.by("blank"), h.by("mute")
		assert.same({ "On", "superseded" }, { blank[1].what, blank[1].result })
		assert.same({ "Off", "landed" }, { blank[2].what, blank[2].result })
		assert.same({ "On", "accepted" }, { mute[1].what, mute[1].result })
	end)

	it("a later blank replaces one that waits for the lane, and only the later one reaches the projector", function()
		local h = pair()
		h.vo:mute("On")                               -- holds the lane
		h.p:blank("On")                               -- waits
		assert.equal(1, h.av:queued())
		h.p:blank("Off")                              -- replaces it: the first is cancelled, not sent
		assert.equal(1, h.av:queued())                -- and it left the lane's line: one caller waits, not two
		assert.same({ "On", "superseded" }, { h.records[1].what, h.records[1].result })
		assert.same({ "blank", "On", "superseded" }, { h.records[1].cmd, h.records[1].what, h.records[1].result })
		h.serve(ok)
		h.serve(stores("21"))                         -- the mute is over
		assert.equal("blank", h.av:holder())
		h.serve(ok)
		h.serve(stores("10"))
		local sets = {}
		for _, j in ipairs(h.q.started) do
			if j.op == "blank_set" then sets[#sets + 1] = j.pjlink end
		end
		assert.same({ "%1AVMT 10\r" }, sets)
		assert.same({ "blank", "Off", "landed" }, { h.records[3].cmd, h.records[3].what, h.records[3].result })
	end)

	it("a later mute replaces one that waits for the lane, and only the later one reaches the projector", function()
		local h = pair()
		h.p:blank("On")                               -- holds the lane
		h.vo:mute("On")                               -- waits
		assert.equal(1, h.av:queued())
		h.vo:mute("Off")                              -- replaces it
		assert.equal(1, h.av:queued())                -- and it left the lane's line: one caller waits, not two
		assert.same({ "mute", "On", "superseded" }, { h.records[1].cmd, h.records[1].what, h.records[1].result })
		h.serve(ok)
		h.serve(stores("11"))
		h.serve(ok)
		h.serve(stores("20"))
		local sets = {}
		for _, j in ipairs(h.q.started) do
			if j.op == "mute_set" then sets[#sets + 1] = j.pjlink end
		end
		assert.same({ "%1AVMT 20\r" }, sets)
		assert.same({ { false, 4000 } }, h.mutes)
		assert.same({ "landed", "accepted" }, { h.by("blank")[1].result, h.by("mute")[2].result })
	end)

	it("a Toggle of the laser inside a mute's window reads after the mute's read-back, not between", function()
		local h = pair()
		h.p:blank("On")
		h.serve(ok)
		h.serve(stores("11"))                         -- blanked, set by this driver
		h.vo:mute("On")
		h.serve(ok)                                   -- the mute's set is written
		h.p:blank("Toggle")
		assert.same({ "mute_read" }, { h.q.waiting[1].op })
		h.serve(stores("21"))                         -- the mute's read-back, then the Toggle's own read
		h.serve(stores("21"))                         -- it reads the stored 21: the last known state decides
		local set = h.q:start()
		assert.same({ "blank_set", "%1AVMT 10\r" }, { set.op, set.pjlink })   -- blanked, so Toggle shows
		h.q:finish(ok(set))
		h.serve(stores("10"))
		assert.same({ "blank_set", "blank_read", "mute_set", "mute_read", "blank_read", "blank_set", "blank_read" },
			h.ops())
		local blanks = h.by("blank")
		assert.same({ "Off", "landed", true }, { blanks[2].what, blanks[2].result, blanks[2].detail.toggle })
	end)

	it("gives the lane back at every ending, so nothing waits on a sequence that is over", function()
		local h = pair()
		-- failed: the set was not written
		h.p:blank("On")
		h.serve(function(job) return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
			{ why = "held", reason = "pjlink_held" } end)
		assert.is_false(h.av:busy())
		-- refused: a Toggle with nothing known
		h.p:blank("Toggle")
		h.serve(stores("21"))
		assert.same({ "refused", "blank_unknown" }, { h.records[2].result, h.records[2].reason })
		assert.is_false(h.av:busy())
		-- accepted: the read-back could not be made
		h.vo:mute("On")
		h.serve(ok)
		h.serve(function(job) return { op = job.op, outcome = "unusable", written = false, reason = "pjlink_held" },
			{ why = "held", reason = "pjlink_held" } end)
		assert.same({ "accepted", "pjlink_held" }, { h.records[3].result, h.records[3].reason })
		assert.is_false(h.av:busy())
		-- and the lane is free for the next one at once
		h.p:blank("Off")
		assert.equal("blank", h.av:holder())
		assert.is_true(h.q:start().op == "blank_set")
	end)

	it("stopping either object hands the lane back, and a stopped lane refuses with 'stopped'", function()
		local h = pair()
		h.vo:mute("On")
		h.p:blank("On")                               -- waits behind the mute
		assert.equal("mute", h.av:holder())
		h.vo:stop()
		assert.equal("blank", h.av:holder())          -- the stopped mute gave the lane back; the blank starts
		h.p:stop()
		assert.is_false(h.av:busy())
		-- a stopped lane: a new sequence fails with the reason, and nothing is sent
		local h2 = pair()
		h2.av:stop()
		h2.p:blank("On")
		assert.same({ "failed", "stopped" }, { h2.records[1].result, h2.records[1].reason })
		h2.vo:mute("Off")
		assert.same({ "mute", "failed", "stopped" }, { h2.records[2].cmd, h2.records[2].result, h2.records[2].reason })
		assert.same({}, h2.q.submitted)
	end)

	it("without a lane in the context both objects run at once, as before", function()
		local c4 = fake.install_c4()
		local records = {}
		local q = new_queue()
		local base = { now = function() return c4:GetTime() end, timer = timer, log = log, config = config, queue = q,
			on_outcome = function(rec) records[#records + 1] = rec end }
		local p = picture.new(setmetatable({ on_blank = function() end }, { __index = base }))
		local vo = volume.new(setmetatable({ ready = function() return true end }, { __index = base }))
		p:blank("On")
		vo:mute("On")
		-- both sets are queued with no lane between them: the double shows the interleaving the lane prevents
		assert.same({ "blank_set", "mute_set" }, { q.waiting[1].op, q.waiting[2].op })
	end)
end)
