-- projector/actions.lua: the Composer actions of docs/v1-design.md section
-- 3.6 and the programming commands of section 3.10. Test Connection and Find
-- Projector only read; Use This Projector and Use Previous Projector change
-- only the driver's own identity; Picture Blank and Send Key go through the
-- same modules as the proxy (AV A2); each action and command ends in exactly
-- one outcome (AC1). Spec doubles stand for the queue, identity, listener,
-- power, picture and keys as sections 4.7 to 4.14 state them.

local actions = require("projector.actions")
local texts = require("projector.texts")

local quiet = { error = function() end, warn = function() end, info = function() end, debug = function() end }
local MAC1, MAC2, MAC3 = "00:00:5e:00:53:01", "00:00:5e:00:53:02", "00:00:5e:00:53:03"

-- A clock with timers (ctx.now, ctx.timer).
local function clock()
	local c = { ms = 0, list = {} }
	local Handle = { cancel = function(self) self.cancelled = true end }
	Handle.__index = Handle
	function c.now() return c.ms end
	function c.timer(ms, fn)
		local h = setmetatable({ due = c.ms + ms, fn = fn }, Handle)
		c.list[#c.list + 1] = h
		return h
	end
	function c.advance(ms)
		local stop = c.ms + ms
		while true do
			local next_h
			for _, h in ipairs(c.list) do
				if not h.cancelled and not h.fired and h.due <= stop and (next_h == nil or h.due < next_h.due) then next_h = h end
			end
			if not next_h then break end
			c.ms = next_h.due
			next_h.fired = true
			next_h.fn()
		end
		c.ms = stop
	end
	function c.pending()
		local n = 0
		for _, h in ipairs(c.list) do
			if not h.cancelled and not h.fired then n = n + 1 end
		end
		return n
	end
	return c
end

local function world(opts)
	opts = opts or {}
	local w = { jobs = {}, records = {}, rows = {}, calls = {}, clock = clock(),
		epoch = os.time({ year = 2026, month = 12, day = 3, hour = 21, min = 10 }) }
	local c = w.clock
	-- the queue answers each job after `delay` ms with answers[op](job), or never
	w.answers = opts.answers or {
		identity_read = function() return { outcome = "replied", server = "pjlink", written = true,
			reply = { class = "2", cmd = "SVER", value = "V1.00.1A.20250506.0101.0202" } } end,
		probe = function() return { outcome = "connected", server = "k01", written = false } end,
	}
	w.queue = {
		submit = function(_, job)
			w.jobs[#w.jobs + 1] = job
			if opts.refuse_jobs then return nil, "identity held" end
			local answer = w.answers[job.op]
			if answer then
				c.timer(opts.delay or 100, function() job.done(answer(job), { attempts = 1 }) end)
			end
			return #w.jobs
		end,
	}
	w.identity = {
		current = opts.mac == nil and MAC1 or opts.mac or nil,
		verdict_ = opts.verdict or "same",
		mac = function(self) return self.current, "arp" end,
		verdict = function(self) return self.verdict_ end,
		check = function(self, done)
			w.calls[#w.calls + 1] = "identity:check"
			if opts.check_never then return end
			c.timer(10, function() done(self.verdict_) end)
		end,
		accept_current = function(self)
			w.calls[#w.calls + 1] = "identity:accept_current"
			if opts.accept_fails then return nil, "nothing answers at the address" end
			local previous = self.current
			self.current = opts.candidate or MAC2
			return { mac = self.current, previous = previous }
		end,
		use_previous = function(self)
			w.calls[#w.calls + 1] = "identity:use_previous"
			if opts.no_previous then return nil, "no previous projector" end
			local previous = self.current
			self.current = MAC1
			return { mac = MAC1, previous = previous }
		end,
	}
	w.listener = {
		status = function() return { bound = opts.bound ~= false, err = opts.bound == false and "in use" or nil } end,
		search = function() w.calls[#w.calls + 1] = "listener:search"; return true end,
	}
	w.power = { hint = function(_, kind) w.calls[#w.calls + 1] = "power:hint " .. kind end }
	local function emit(r) w.records[#w.records + 1] = r end
	w.picture = { blank = function(_, state, from)
		w.calls[#w.calls + 1] = "picture:blank " .. state .. " " .. from
		emit({ cmd = "blank", what = state, result = "landed", detail = { stored = state }, from = from })
	end }
	w.keys = { press = function(_, key, from)
		w.calls[#w.calls + 1] = "keys:press " .. key .. " " .. from
		emit({ cmd = "key", what = key, result = "accepted", from = from })
	end }
	w.surface = { row = function(_, name, text) w.rows[name] = text end }
	w.transport = { health = function(_, server) return { state = (opts.health or {})[server] or "ok" } end }
	w.ac = actions.new({
		log = quiet, now = c.now, epoch = function() return w.epoch end, timer = c.timer,
		transport = w.transport, queue = w.queue, identity = w.identity, listener = w.listener, power = w.power,
		picture = w.picture, keys = w.keys, surface = w.surface, texts = texts,
		on_outcome = emit,
		address = function() return opts.address == nil and "10.0.2.160" or opts.address or nil end,
		pjlink = { line = function(name) return name == "SVER_Q" and "%2SVER ?\r" or nil end },
	})
	-- the Last Action texts, without the "21:10 " every record of this world carries
	function w.texts()
		local out = {}
		for _, r in ipairs(w.records) do
			local text = texts.last_action(r)
			assert.equal("21:10 ", text:sub(1, 6))
			out[#out + 1] = text:sub(7)
		end
		return out
	end
	return w
end

local function no_state_changes(w)
	for _, job in ipairs(w.jobs) do
		assert.is_false(job.changes_state, job.op)
		assert.equal("user", job.prio, job.op)
	end
end

describe("projector.actions", function()
	describe("registration", function()
		it("registers the four actions and the two commands in common/dispatch.lua", function()
			package.loaded["common.dispatch"] = nil
			local dispatch = require("common.dispatch")
			local w = world()
			w.ac:register(dispatch)
			for _, name in ipairs({ "TestConnection", "FindProjector", "UseThisProjector", "UsePreviousProjector" }) do
				assert.is_function(dispatch.actions[name], name)
			end
			assert.is_function(dispatch.commands.Picture_Blank)
			assert.is_function(dispatch.commands.Send_Key)
			dispatch.execute_command("LUA_ACTION", { ACTION = "UsePreviousProjector" })
			dispatch.execute_command("Send Key", { Key = "Home" })
			dispatch.execute_command("Picture Blank", { State = "Toggle" })
			assert.same({ "identity:use_previous", "power:hint identity", "keys:press home programming",
				"picture:blank Toggle programming" }, w.calls)
			package.loaded["common.dispatch"] = nil
		end)

		it("lists the actions and commands of sections 3.6 and 3.10 with unique sort orders", function()
			local seen = {}
			for _, a in ipairs(actions.ACTIONS) do
				assert.is_nil(seen[a.order])
				seen[a.order] = true
			end
			assert.same({ "Picture Blank", "Send Key" }, { actions.COMMANDS[1].name, actions.COMMANDS[2].name })
			assert.same({ 0, 1 }, { actions.COMMANDS[1].order, actions.COMMANDS[2].order })
		end)
	end)

	describe("Test Connection", function()
		it("reads each server once, checks the identity, and writes one summary", function()
			local w = world()
			w.ac:test_connection()
			w.clock.advance(1000)
			assert.same({ "Test Connection: PJLink answers (0.1 s), 4660 answers, MAC …:53:01 (same), "
				.. "firmware V1.00.1A.20250506" }, w.texts())
			assert.same({ "identity_read", "probe" }, { w.jobs[1].op, w.jobs[2].op })
			assert.equal("%2SVER ?\r", w.jobs[1].pjlink)
			assert.equal("query", w.jobs[1].kind)
			assert.equal("probe", w.jobs[2].kind)
			assert.same({ "identity:check" }, w.calls)
			no_state_changes(w)
			assert.equal("landed", w.records[1].result)
			assert.equal(0, w.clock.pending())
		end)

		it("reports what did not answer, and checks no identity when nothing answered", function()
			local w = world({ verdict = "unknown", answers = {
				identity_read = function() return { outcome = "busy", server = "pjlink", written = false } end,
				probe = function() return { outcome = "connect_timeout", server = "k01", written = false } end,
			} })
			w.ac:test_connection()
			w.clock.advance(1000)
			assert.same({ "Test Connection: PJLink busy (another system), 4660 not answering, MAC …:53:01 (not checked)" },
				w.texts())
			assert.same({}, w.calls)
			assert.equal("failed", w.records[1].result)
		end)

		it("names PJLink switched off when the queue finds no usable route", function()
			local w = world({ health = { pjlink = "off" }, answers = {
				identity_read = function() return { outcome = "unusable", written = false } end,
				probe = function() return { outcome = "connected", written = false } end,
			} })
			w.ac:test_connection()
			w.clock.advance(1000)
			assert.same({ "Test Connection: PJLink switched off, 4660 answers, MAC …:53:01 (same)" }, w.texts())
		end)

		it("words what PJLink showed from the result's reason key", function()
			local w = world({ answers = {
				identity_read = function()
					return { outcome = "unusable", reason = "pjlink_password_required", written = false }
				end,
				probe = function() return { outcome = "error", reason = "k01_mute", written = false } end,
			} })
			w.ac:test_connection()
			w.clock.advance(1000)
			assert.same({ "Test Connection: PJLink asks for a password, 4660 not responding, MAC …:53:01 (same)" },
				w.texts())
		end)

		it("ends in one outcome when the queue refuses at once", function()
			local w = world({ refuse_jobs = true, verdict = "unknown" })
			w.ac:test_connection()
			w.clock.advance(1000)
			assert.equal(1, #w.records)
			assert.same({ "Test Connection: PJLink not usable now, 4660 not usable now, MAC …:53:01 (not checked)" },
				w.texts())
		end)

		it("ends in one outcome by its cap when nothing ever answers", function()
			local w = world({ answers = {} })
			w.ac:test_connection()
			w.clock.advance(actions.TEST_MAX_MS - 1)
			assert.same({}, w.records)
			w.clock.advance(1)
			assert.equal(1, #w.records)
			w.clock.advance(60000)
			assert.equal(1, #w.records)
		end)

		it("ends in one outcome when the identity check never answers", function()
			local w = world({ check_never = true })
			w.ac:test_connection()
			w.clock.advance(actions.CHECK_MAX_MS + 1000)
			assert.same({ "Test Connection: PJLink answers (0.1 s), 4660 answers, MAC …:53:01 (not checked), "
				.. "firmware V1.00.1A.20250506" }, w.texts())
		end)

		it("is refused without an address, and while a test runs", function()
			local w = world({ address = false })
			w.ac:test_connection()
			assert.same({ "Test Connection: not done (no address)" }, w.texts())
			assert.same({}, w.jobs)
			w = world()
			w.ac:test_connection()
			w.ac:test_connection()
			w.clock.advance(1000)
			assert.same({ "Test Connection: not done (a test is already running)", "Test Connection: PJLink answers "
				.. "(0.1 s), 4660 answers, MAC …:53:01 (same), firmware V1.00.1A.20250506" }, w.texts())
		end)
	end)

	describe("Find Projector", function()
		it("one search, 5 s of answers, the list in Found Projectors with this projector marked", function()
			local w = world()
			w.ac:find_projector()
			w.ac:ackn("10.0.2.162", MAC2:upper())
			w.ac:ackn("10.0.2.160", MAC1)
			w.ac:ackn("10.0.2.160", MAC1)
			w.clock.advance(actions.FIND_MS - 1)
			assert.same({}, w.records)
			w.clock.advance(1)
			assert.same({ "listener:search" }, w.calls)
			assert.equal("10.0.2.160 00:00:5e:00:53:01 (this projector) · 10.0.2.162 00:00:5e:00:53:02",
				w.rows["Found Projectors"])
			assert.same({ "Find Projector: 2 answers" }, w.texts())
			assert.same({}, w.jobs, "nothing sent to the projector but the search")
			w.ac:ackn("10.0.2.161", MAC3)
			assert.equal(1, #w.records, "an answer after the window is not collected")
		end)

		it("reports no answers, and never moves the address", function()
			local w = world()
			w.ac:find_projector()
			w.clock.advance(actions.FIND_MS)
			assert.equal("No answers in 5 s", w.rows["Found Projectors"])
			assert.same({ "Find Projector: no answers in 5 s" }, w.texts())
		end)

		it("is refused while UDP 4352 is not listening, and while a search runs", function()
			local w = world({ bound = false })
			w.ac:find_projector()
			assert.same({}, w.calls)
			assert.same({ "Find Projector: not done (UDP 4352 is not listening on this controller)" }, w.texts())
			w = world()
			w.ac:find_projector()
			w.ac:find_projector()
			w.clock.advance(actions.FIND_MS)
			assert.same({ "Find Projector: not done (a search is already running)", "Find Projector: no answers in 5 s" },
				w.texts())
			assert.same({ "listener:search" }, w.calls)
		end)
	end)

	describe("Use This Projector and Use Previous Projector", function()
		it("Use This Projector learns the projector at the address and says how to undo it", function()
			local w = world()
			w.ac:use_this()
			assert.same({ "Use This Projector: now …:53:02 (was …:53:01; Use Previous Projector undoes it)" }, w.texts())
			assert.same({ "identity:accept_current", "power:hint identity" }, w.calls)
			assert.same({}, w.jobs)
		end)

		it("Use This Projector refused with identity's reason, and no hint", function()
			local w = world({ accept_fails = true })
			w.ac:use_this()
			assert.same({ "Use This Projector: not done (nothing answers at the address)" }, w.texts())
			assert.same({ "identity:accept_current" }, w.calls)
		end)

		it("Use Previous Projector puts the previous MAC back", function()
			local w = world({ mac = MAC2 })
			w.ac:use_previous()
			assert.same({ "Use Previous Projector: now …:53:01 (was …:53:02)" }, w.texts())
			w = world({ no_previous = true })
			w.ac:use_previous()
			assert.same({ "Use Previous Projector: not done (no previous projector is stored)" }, w.texts())
		end)

		it("a refusal's text comes from a reason key, never from identity's wording", function()
			local w = world({ accept_fails = true })
			w.identity.info = function() return { family = "other" } end
			w.ac:use_this()
			assert.same({ "Use This Projector: not done (another AWOL projector line answers at the address)" }, w.texts())
		end)
	end)

	describe("programming commands", function()
		it("Picture Blank: On, Off and Toggle reach picture:blank, which reports once", function()
			local w = world()
			w.ac:picture_blank({ State = "On" })
			w.ac:picture_blank({ state = "off" })
			w.ac:picture_blank({ State = "Toggle" })
			assert.same({ "picture:blank On programming", "picture:blank Off programming", "picture:blank Toggle programming" },
				w.calls)
			assert.equal(3, #w.records)
		end)

		it("Picture Blank refuses a state outside its LIST, once", function()
			local w = world()
			w.ac:picture_blank({ State = "Maybe" })
			w.ac:picture_blank({})
			assert.same({}, w.calls)
			assert.same({ "Picture blank Maybe: not sent (not On, Off or Toggle)", "Picture blank ?: not sent (not On, Off or "
				.. "Toggle)" }, w.texts())
		end)

		it("Send Key: every item of its LIST reaches keys:press, which reports once", function()
			local w = world()
			for _, item in ipairs(actions.COMMANDS[2].items) do
				w.ac:send_key({ Key = item })
			end
			assert.same({ "keys:press up programming", "keys:press down programming", "keys:press left programming",
				"keys:press right programming", "keys:press ok programming", "keys:press back programming",
				"keys:press menu programming", "keys:press settings programming", "keys:press home programming" }, w.calls)
			assert.equal(9, #w.records)
		end)

		it("Send Key refuses a key outside its LIST, once", function()
			local w = world()
			w.ac:send_key({ Key = "Mute" })
			assert.same({}, w.calls)
			assert.same({ "Key Mute: not sent (not a key of this projector)" }, w.texts())
			assert.equal("programming", w.records[1].from)
		end)

		it("a module that raises ends the command failed, once", function()
			local w = world()
			w.keys.press = function() error("boom") end
			w.ac:send_key({ Key = "OK" })
			assert.same({ "Key OK: failed (an error in the driver (see the Lua log))" }, w.texts())
		end)
	end)

	it("stop cancels the timers: no outcome after it", function()
		local w = world()
		w.ac:test_connection()
		w.ac:find_projector()
		w.ac:stop()
		w.clock.advance(60000)
		assert.same({}, w.records)
		w.ac:ackn("10.0.2.160", MAC1)
		assert.same({}, w.records)
	end)
end)
