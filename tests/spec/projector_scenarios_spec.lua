-- Runs every scenario of tests/fixtures/projector_scenarios.json against the
-- Lua fake projector (tests/helpers/fake_projector.lua), one `it` each
-- (docs/fake-projector-design.md §7.7). The Python model and servers run the
-- same file (tools/tests/test_fakepj_scenarios.py, whose docstring is the
-- file's format): the two fakes keep one behaviour. A scenario the fake fails
-- fails here, with every mismatch of the step named; nothing is skipped.
--
-- The fake runs on its own clock (pj:advance), and this runner plays the
-- client through the fake's transport (§7.5): tcp_connect, tcp_send,
-- tcp_close, udp_send, udp_listen, then next_due and take_due for the events,
-- in time order. Each wire step costs the fake time a client waits (a silent
-- connect 1 s, no greeting 2 s, no end 2 s with nothing new, no 4660 reply
-- 1 s); key, event, set, fault, clear and release are followed by a 30 ms
-- settle, as in the Python runners. An expected `end` may be a list: any one
-- of its ends passes. Placeholders only: projector 10.0.2.160,
-- controller 10.0.2.10, MAC 00:00:5e:00:53:01, password
-- TEST-PASSWORD-NOT-REAL (a wrong one is that text reversed).
--
-- Amended 2026-12-03 (docs/fake-projector-design.md §7.7, ID4): a scenario may name `units`, other
-- projectors on the same network (each { host, profile, start, set }; the scenario's own `set` is the main
-- projector's), and `also_at`, further addresses the main projector answers at (a dual-homed unit). A
-- wire step (pjlink, pjlink_lines, pjlink_hold, k01, k01_writes, udp) may name a `host` (default the main
-- projector's current address; an address nobody holds is silent), a udp step may be a `broadcast`, a
-- `unit` (1 the main projector, 2 the first of `units`, ...) aims event, set, key, fault, clear and
-- expect_state at another projector, and `inject` (with `from`, and `from_port`) delivers a forged
-- datagram to the controller's UDP 4352.

local json = require("dkjson")

local SCENARIOS = "tests/fixtures/projector_scenarios.json"
local HOST = "10.0.2.160"
local CONTROLLER = "10.0.2.10"
local PASSWORD = "TEST-PASSWORD-NOT-REAL"
local WRONG_PASSWORD = PASSWORD:reverse()   -- a wrong one: the placeholder reversed
local PJLINK_PORT, K01_PORT, UDP_PORT, WOL_PORT = 4352, 4660, 4352, 9
local SEARCH_SOURCE_PORT = 50000
local CONNECT_MS, GREETING_MS, COLLECT_MS, K01_MS, UDP_MS, SETTLE_MS = 1000, 2000, 2000, 1000, 200, 30
local NOTIFY_WAIT_MS = 200
local SETTLE_AFTER = { key = true, event = true, set = true, fault = true, clear = true, release = true }
local BROADCAST = "10.0.2.255"
local ACTIONS = {
	"pjlink", "pjlink_lines", "pjlink_hold", "release", "k01", "k01_writes", "udp", "wol", "key", "event", "set",
	"fault", "clear", "advance_s", "inject", "expect_state", "expect_actions", "expect_notifications",
	"expect_count",
}

local loaded, fake_projector = pcall(require, "helpers.fake_projector")

local function read_scenarios()
	local file = assert(io.open(SCENARIOS, "rb"), "cannot open " .. SCENARIOS)
	local text = file:read("*a")
	file:close()
	local decoded, _, err = json.decode(text, 1, json.null)
	assert(type(decoded) == "table", SCENARIOS .. " is not JSON: " .. tostring(err))
	return decoded
end

local function is_null(v)
	return v == nil or v == json.null or (loaded and v == fake_projector.NULL)
end

-- JSON null becomes the fake's NULL (a run's `set`), everything else as it is.
local function to_fake(v)
	if v == json.null then
		return fake_projector.NULL
	end
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in pairs(v) do
		out[k] = to_fake(x)
	end
	return out
end

-- JSON null becomes nil (args of events, faults and keys).
local function plain(v)
	if v == json.null then
		return nil
	end
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in pairs(v) do
		out[k] = plain(x)
	end
	return out
end

local function show(v)
	if is_null(v) then
		return "null"
	end
	if type(v) == "table" then
		return json.encode(plain(v))
	end
	if type(v) == "string" then
		return (string.format("%q", v):gsub("\\\r", "\\r"):gsub("\\\n", "\\n"))
	end
	return tostring(v)
end

local function same(a, b)
	if is_null(a) or is_null(b) then
		return is_null(a) and is_null(b)
	end
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for k, v in pairs(a) do
		if not same(v, b[k]) then
			return false
		end
	end
	for k, v in pairs(b) do
		if a[k] == nil and not is_null(v) then
			return false
		end
	end
	return true
end

local function lookup(node, path)
	for part in tostring(path):gmatch("[^%.]+") do
		if type(node) ~= "table" then
			return nil
		end
		local nxt = node[part]
		if nxt == nil and tonumber(part) then
			nxt = node[tonumber(part) + 1]
		end
		node = nxt
	end
	return node
end

local function action_kind(step)
	local found
	for _, name in ipairs(ACTIONS) do
		if step[name] ~= nil then
			if found then
				return nil
			end
			found = name
		end
	end
	return found
end

local function describe_step(step)
	local kind = action_kind(step)
	local value = step[kind]
	if value == nil or value == json.null then
		return tostring(kind)
	end
	return kind .. " " .. show(value)
end

local function mac_packet(mac)
	local raw = {}
	for hex in mac:gmatch("%x%x") do
		raw[#raw + 1] = string.char(tonumber(hex, 16))
	end
	return string.rep("\255", 6) .. string.rep(table.concat(raw), 16)
end

-- PJLINK 1 + 8 hex digits of `case` + CR.
local function seed_shape(greeting, case)
	if type(greeting) ~= "string" then
		return false
	end
	local seed = greeting:match("^PJLINK 1 (%x%x%x%x%x%x%x%x)\r$")
	if not seed then
		return false
	end
	return seed == (case == "lower" and seed:lower() or seed:upper())
end

local function notify_configured(scenario)
	if scenario.set and type(scenario.set["settings.notify_ip"]) == "string"
		and scenario.set["settings.notify_ip"] ~= "" then
		return true
	end
	for _, step in ipairs(scenario.steps) do
		if step.set == "settings.notify_ip" and type(step.value) == "string" and step.value ~= "" then
			return true
		end
	end
	return false
end

-- One scenario's run: the fake, the client's connections and what arrived.
local Run = {}
Run.__index = Run

local function new_run(scenario)
	local self = setmetatable({}, Run)
	self.scenario = scenario
	local also_at
	for _, host in ipairs(scenario.also_at or {}) do
		also_at = also_at or {}
		also_at[host] = {}
	end
	self.pj = fake_projector.new({
		profile = scenario.profile, set = to_fake(scenario.set or {}), start = scenario.start,
		host = HOST, controller = CONTROLLER, also_at = also_at,
	})
	self.units = { self.pj }
	for i, unit in ipairs(scenario.units or {}) do
		self.units[#self.units + 1] = fake_projector.new({
			profile = unit.profile or scenario.profile, set = to_fake(unit.set or {}),
			start = unit.start or scenario.start, host = unit.host, controller = CONTROLLER, id = "pj" .. (i + 1),
		})
	end
	self.net = #self.units > 1 and fake_projector.network(self.units) or self.pj
	self.listen_4352 = notify_configured(scenario)
	if self.listen_4352 then
		assert(self.net:udp_listen(UDP_PORT))
	end
	assert(self.net:udp_listen(SEARCH_SOURCE_PORT))
	self.conns = {}      -- by transport id: { connect, data, ended }
	self.k01_conns = {}  -- by scenario name: the 4660 connection
	self.holds = {}      -- by scenario name: transport id
	self.queue = {}
	self.next_id = 0
	self.notes = {}
	self.window = nil    -- a udp step's datagrams while it collects
	local acts = self.pj:actions()
	self.seen_seq = #acts > 0 and acts[#acts].seq or 0
	return self
end

function Run:now()
	return self.net:now_ms()
end

-- The projector a step aims at: `unit` (1 the main projector), else the main one.
function Run:target(step)
	if is_null(step.unit) then
		return self.pj
	end
	return assert(self.units[step.unit], "no unit " .. tostring(step.unit))
end

function Run:handle(ev)
	if ev.kind == "datagram" then
		local wanted = ev.port == SEARCH_SOURCE_PORT or (ev.port == UDP_PORT and self.listen_4352)
		if wanted then
			local list = self.window or self.notes
			list[#list + 1] = ev.data
		end
		return
	end
	local conn = self.conns[ev.id]
	if not conn then
		return
	end
	if ev.kind == "connected" or ev.kind == "refused" then
		conn.connect = conn.connect or (ev.kind == "connected" and "ok" or "refused")
		if ev.kind == "refused" then
			conn.ended = conn.ended or "refused"
		end
	elseif ev.kind == "data" then
		conn.data = conn.data .. tostring(ev.data)
		conn.last_data = self:now()
	elseif ev.kind == "closed" then
		conn.ended = conn.ended or "fin"
	elseif ev.kind == "reset" then
		conn.ended = conn.ended or "rst"
	end
end

-- Deliver every event due by until_ms, in time order, the clock following them; returns true as soon as
-- stop() holds (the clock then at that event's time), else moves the clock to until_ms.
function Run:pump(until_ms, stop)
	for _ = 1, 100000 do
		while #self.queue > 0 do
			self:handle(table.remove(self.queue, 1))
			if stop and stop() then
				return true
			end
		end
		if stop and stop() then
			return true
		end
		local now = self:now()
		local due = self.net:next_due()
		if due == nil or due > until_ms then
			if until_ms > now then
				self.net:advance(until_ms - now)
			end
			local events = self.net:take_due(until_ms)
			if #events == 0 then
				return stop ~= nil and stop() or false
			end
			for _, ev in ipairs(events) do
				self.queue[#self.queue + 1] = ev
			end
		else
			if due > now then
				self.net:advance(due - now)
			end
			for _, ev in ipairs(self.net:take_due(math.max(due, now))) do
				self.queue[#self.queue + 1] = ev
			end
		end
	end
	error("the scenario runner pumped 100000 rounds without the clock moving")
end

function Run:wait(ms)
	self:pump(self:now() + ms)
end

function Run:open(port, host)
	self.next_id = self.next_id + 1
	local id = "s" .. self.next_id
	local conn = { id = id, data = "" }
	self.conns[id] = conn
	self.net:tcp_connect({ id = id, host = host or self.pj.host, port = port })
	self:pump(self:now() + CONNECT_MS, function() return conn.connect ~= nil end)
	if not conn.connect then
		conn.connect = "silent"
		self.net:tcp_close(id)
		self.conns[id] = nil
	end
	return conn
end

function Run:close(conn)
	if self.conns[conn.id] then
		self.net:tcp_close(conn.id)
		self.conns[conn.id] = nil
	end
end

-- The greeting: up to its CR, within 2 s.
function Run:greeting(conn)
	self:pump(self:now() + GREETING_MS, function()
		return conn.data:find("\r", 1, true) ~= nil or conn.ended ~= nil
	end)
	local cut = conn.data:find("\r", 1, true)
	if not cut then
		return nil
	end
	local greeting = conn.data:sub(1, cut)
	conn.data = conn.data:sub(cut + 1)
	return greeting
end

function Run:pjlink(lines, same_write, how, host)
	local conn = self:open(PJLINK_PORT, host)
	if conn.connect ~= "ok" then
		return { connect = conn.connect }
	end
	local got = { connect = "ok" }
	got.greeting = self:greeting(conn)
	if not got.greeting then
		got.greeting = conn.data ~= "" and conn.data or nil
		got["end"] = conn.ended or "open"
		self:close(conn)
		return got
	end
	local prefix = ""
	local seed = got.greeting:match("^PJLINK 1 (%S+)\r$")
	if seed and (how == "good" or how == "bad") then
		prefix = fake_projector.md5_hex(seed .. (how == "good" and PASSWORD or WRONG_PASSWORD))
	end
	local first = prefix .. lines[1]
	local pending = lines[2]
	if pending and same_write then
		first, pending = first .. pending, nil
	end
	self.net:tcp_send(conn.id, first)
	-- Collect until the end, or until 2 s pass with nothing new; the second line goes after the first CR of
	-- the reply (or when none came in time, as a client that gave up waiting would).
	local deadline = self:now() + COLLECT_MS
	local seen = #conn.data
	while true do
		local stopped = self:pump(deadline, function()
			return conn.ended ~= nil or #conn.data > seen or (pending ~= nil and conn.data:find("\r", 1, true) ~= nil)
		end)
		if conn.ended then
			break
		end
		if pending and (conn.data:find("\r", 1, true) or not stopped) then
			self.net:tcp_send(conn.id, pending)
			pending = nil
			deadline = self:now() + COLLECT_MS
		elseif #conn.data > seen then
			seen = #conn.data
			deadline = self:now() + COLLECT_MS
		elseif not stopped then
			break
		end
	end
	got.reply = conn.data ~= "" and conn.data or nil
	got["end"] = conn.ended or "open"
	self:close(conn)
	return got
end

function Run:hold(name, host)
	local conn = self:open(PJLINK_PORT, host)
	if conn.connect ~= "ok" then
		return { connect = conn.connect }
	end
	self.holds[name] = conn
	local greeting = self:greeting(conn)
	return { connect = "ok", greeting = greeting or (conn.data ~= "" and conn.data or nil) }
end

function Run:release(name)
	local conn = self.holds[name]
	self.holds[name] = nil
	if conn then
		self:close(conn)
	end
end

-- One or more writes on the kept 4660 connection `name`, then what arrives within 1 s (until the expected
-- reply's length when one is expected). A connection that ended while its step waited is dropped at the
-- end of that step; one found ended by a later step gives that step nothing, then is dropped.
function Run:k01(name, writes, gap_ms, want, host)
	local conn = self.k01_conns[name]
	if conn and conn.ended then
		self.k01_conns[name] = nil
		self:close(conn)
		self:wait(K01_MS)
		return nil
	end
	if not conn then
		conn = self:open(K01_PORT, host)
		if conn.connect ~= "ok" then
			self:close(conn)
			return nil
		end
		self.k01_conns[name] = conn
	end
	local start = #conn.data
	for i, chunk in ipairs(writes) do
		if i > 1 then
			self:wait(gap_ms)
		end
		self.net:tcp_send(conn.id, chunk)
	end
	self:pump(self:now() + K01_MS, function()
		if conn.ended then
			return true
		end
		return want ~= nil and #conn.data - start >= #want and conn.data:find(want, 1, true) ~= nil
	end)
	local got = conn.data
	conn.data = ""
	if conn.ended then
		self.k01_conns[name] = nil
		self:close(conn)
	end
	return got ~= "" and got or nil
end

function Run:udp(data, expected, host, broadcast)
	self.window = {}
	self.net:udp_send(broadcast and BROADCAST or host or self.pj.host, UDP_PORT, data,
		{ source_port = SEARCH_SOURCE_PORT, broadcast = broadcast or nil })
	local window = self.window
	self:pump(self:now() + UDP_MS, function() return expected > 0 and #window >= expected end)
	self.window = nil
	return window
end

function Run:wol(mac)
	local _, verdict = self.net:udp_send("255.255.255.255", WOL_PORT, mac_packet(mac), { broadcast = true })
	return verdict
end

function Run:control(kind, step)
	local pj = self:target(step)
	if kind == "key" then
		pj:key(step.key, not is_null(step["repeat"]) and step["repeat"] or nil)
	elseif kind == "event" then
		pj:event(step.event, plain(step.args) or {})
	elseif kind == "set" then
		pj:set(step.set, to_fake(step.value))
	elseif kind == "fault" then
		pj:fault(step.fault, {
			server = plain(step.server), count = plain(step.count), match = plain(step.match),
			params = plain(step.params) or {},
		})
	elseif kind == "clear" then
		pj:clear(plain(step.clear))
	elseif kind == "inject" then
		self.pj:inject_datagram(step.from, step.inject, not is_null(step.from_port) and step.from_port or nil)
		self:wait(0)
	end
end

function Run:actions_since()
	local out = {}
	for _, a in ipairs(self.pj:actions(self.seen_seq)) do
		out[#out + 1] = a.action
		self.seen_seq = a.seq
	end
	return out
end

function Run:notifications_since(expected)
	if #self.notes < expected then
		self:pump(self:now() + NOTIFY_WAIT_MS, function() return #self.notes >= expected end)
	end
	local got = self.notes
	self.notes = {}
	return got
end

local function compare_exchange(expect, got)
	local out = {}
	for _, key in ipairs({ "connect", "greeting", "reply", "end" }) do
		local want = expect[key]
		if want ~= nil then
			-- An end may be a list of ends, any one of which passes (PJ5's second line, the format).
			local accepted = (key == "end" and type(want) == "table" and want ~= json.null) and want or { want }
			local ok = false
			for _, w in ipairs(accepted) do
				ok = ok or same(w, got[key])
			end
			if not ok then
				local text = {}
				for i, w in ipairs(accepted) do
					text[i] = show(w)
				end
				out[#out + 1] = key .. ": expected " .. table.concat(text, " or ") .. ", got " .. show(got[key])
			end
		end
	end
	if expect.greeting_seed ~= nil and not seed_shape(got.greeting, expect.greeting_seed) then
		out[#out + 1] = "greeting: expected PJLINK 1 with a " .. expect.greeting_seed .. "-case seed, got "
			.. show(got.greeting)
	end
	if expect.replies ~= nil then
		local want = table.concat(expect.replies)
		local have = got.reply or ""
		if have ~= want then
			out[#out + 1] = "replies: expected " .. show(expect.replies) .. ", got " .. show(have)
		end
	end
	return out
end

local function sorted_copy(list)
	local out = {}
	for i, v in ipairs(list) do
		out[i] = v
	end
	table.sort(out)
	return out
end

function Run:step(step)
	local kind = action_kind(step)
	assert(kind, "a step needs exactly one action: " .. show(step))
	local expect = (step.expect ~= nil and step.expect ~= json.null) and step.expect or {}
	local auth = not is_null(step.auth) and step.auth or "none"
	local found = {}
	if kind == "pjlink" then
		found = compare_exchange(expect, self:pjlink({ step.pjlink }, false, auth, plain(step.host)))
	elseif kind == "pjlink_lines" then
		found = compare_exchange(expect, self:pjlink(step.pjlink_lines, step.same_write == true, auth, plain(step.host)))
	elseif kind == "pjlink_hold" then
		found = compare_exchange(expect, self:hold(step.pjlink_hold, plain(step.host)))
	elseif kind == "release" then
		self:release(step.release)
	elseif kind == "k01" or kind == "k01_writes" then
		local writes = kind == "k01" and { step.k01 } or step.k01_writes
		local want = expect.reply
		local got = self:k01(not is_null(step.conn) and step.conn or "a", writes, step.gap_ms or 0,
			type(want) == "string" and want or nil, plain(step.host))
		if expect.reply ~= nil and not same(want, got) then
			found[#found + 1] = "reply: expected " .. show(want) .. ", got " .. show(got)
		end
	elseif kind == "udp" then
		local want = expect.datagrams
		local got = self:udp(step.udp, type(want) == "table" and #want or 0, plain(step.host), step.broadcast == true)
		if type(want) == "table" and not same(sorted_copy(want), sorted_copy(got)) then
			found[#found + 1] = "datagrams: expected " .. show(want) .. ", got " .. show(got)
		end
	elseif kind == "wol" then
		local got = self:wol(step.wol)
		if expect.verdict ~= nil and not same(expect.verdict, got) then
			found[#found + 1] = "verdict: expected " .. show(expect.verdict) .. ", got " .. show(got)
		end
	elseif kind == "advance_s" then
		self:wait(step.advance_s * 1000)
	elseif kind == "expect_state" then
		local state = self:target(step):state()
		local paths = {}
		for path in pairs(step.expect_state) do
			paths[#paths + 1] = path
		end
		table.sort(paths)
		for _, path in ipairs(paths) do
			local want, got = step.expect_state[path], lookup(state, path)
			if not same(want, got) then
				found[#found + 1] = "state " .. path .. ": expected " .. show(want) .. ", got " .. show(got)
			end
		end
	elseif kind == "expect_actions" then
		local got = self:actions_since()
		if not same(step.expect_actions, got) then
			found[#found + 1] = "actions: expected " .. show(step.expect_actions) .. ", got " .. show(got)
		end
	elseif kind == "expect_notifications" then
		local want = step.expect_notifications
		local got = self:notifications_since(#want)
		if not same(want, got) then
			found[#found + 1] = "notifications: expected " .. show(want) .. ", got " .. show(got)
		end
	elseif kind == "expect_count" then
		local spec = step.expect_count
		local got = self.pj:count(plain(spec.filter))
		if got ~= spec.equals then
			found[#found + 1] = "count " .. show(spec.filter) .. ": expected " .. tostring(spec.equals) .. ", got "
				.. tostring(got)
		end
	else
		self:control(kind, step)
	end
	if SETTLE_AFTER[kind] then
		self:wait(SETTLE_MS)
	end
	return found
end

function Run:run()
	for number, step in ipairs(self.scenario.steps) do
		local found = self:step(step)
		assert.is_true(#found == 0, string.format("%s step %d (%s):\n  %s", self.scenario.id, number,
			describe_step(step), table.concat(found, "\n  ")))
	end
end

describe("the shared projector scenarios against the Lua fake (§7.7)", function()
	local file = read_scenarios()

	it("is version 1 with at least 90 scenarios", function()
		assert.are.equal(1, file.version)
		assert.is_true(#file.scenarios >= 90)
	end)

	if not loaded then
		pending("tests/helpers/fake_projector.lua (agent F5) cannot be loaded yet: " .. tostring(fake_projector))
		return
	end

	it("computes a PJLink digest the way the client must (RFC 1321's vectors)", function()
		assert.are.equal("d41d8cd98f00b204e9800998ecf8427e", fake_projector.md5_hex(""))
		assert.are.equal("900150983cd24fb0d6963f7d28e17f72", fake_projector.md5_hex("abc"))
		assert.are.equal("57edf4a22be3c955ac49da2e2107b67a",
			fake_projector.md5_hex(string.rep("1234567890", 8)))
	end)

	for _, scenario in ipairs(file.scenarios) do
		it(scenario.id .. " (" .. table.concat(scenario.rules, ", ") .. ")", function()
			new_run(scenario):run()
		end)
	end
end)
