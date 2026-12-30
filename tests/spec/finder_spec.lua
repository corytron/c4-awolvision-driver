-- projector/finder.lua (docs/address-follow-design.md §6, §7.4, §12.3, AF3, AF5, AF11, AF20, AF21;
-- docs/v1-design.md §4.23): the search window, the heard list, the three standard reads at a candidate (never
-- a digest), the classes, the decision, the offer and the discovery ladder. The transport, the listener and the hub
-- are doubles built from their contracts (transport:pjlink_at, listener:search(owner), hub:who); nothing here
-- touches a socket. Placeholders only.
local finder = require("projector.finder")
local config = require("projector.config")
local pjlink = require("projector.pjlink")

local CONTROLLER = "10.0.2.10"
local HOST, HOST2, HOST3, HOST4 = "10.0.2.160", "10.0.2.161", "10.0.2.162", "10.0.2.170"
local FAR = "10.0.7.20"
local MAC, MAC2, MAC3 = "00:00:5e:00:53:01", "00:00:5e:00:53:02", "00:00:5e:00:53:03"
local MAC4 = "00:00:5e:00:53:04"

local function new_log()
	local log = { lines = {} }
	for _, level in ipairs({ "error", "warn", "info", "debug" }) do
		log[level] = function(fmt, ...)
			local ok, msg = pcall(string.format, fmt, ...)
			log.lines[#log.lines + 1] = level .. ": " .. (ok and msg or tostring(fmt))
		end
	end
	log.always = log.info
	function log.has(text)
		for _, line in ipairs(log.lines) do
			if line:find(text, 1, true) then return true end
		end
		return false
	end
	return log
end

local function with(overrides)
	return setmetatable(overrides or {}, { __index = config })
end

-- The values beta 6 ships (docs/follow-enable-design.md §4.2 row 1). The finder reads none of these flags (the address
-- module's gates do); the cases of G-1 run with them so that they hold as shipped.
local function shipped(extra)
	local t = { ADDRESS_FOLLOW = true, ADDRESS_ADOPT = true, MEASURED_OS = { "3.4.3" } }
	for k, v in pairs(extra or {}) do t[k] = v end
	return t
end

-- The measured boot (v1-design.md §11, C8 to C12; tests/fixtures/fake_projector.json, timing): the `%2LKUP` 25.6 s
-- after the Wake-on-LAN, PJLink accepting at about 42 s.
local LKUP_MS, ACCEPT_MS = 25600, 42000

local function new_clock()
	local clock = { ms = 1764720000000, timers = {} }
	function clock.now() return clock.ms end
	function clock.timer(ms, fn)
		local t = { due = clock.ms + ms, fn = fn, active = true }
		function t:cancel() self.active = false end
		clock.timers[#clock.timers + 1] = t
		return t
	end
	function clock.advance(ms)
		local target = clock.ms + ms
		while true do
			local next_t
			for _, t in ipairs(clock.timers) do
				if t.active and t.due <= target and (not next_t or t.due < next_t.due) then next_t = t end
			end
			if not next_t then break end
			clock.ms = next_t.due
			next_t.active = false
			next_t.fn()
		end
		clock.ms = target
	end
	return clock
end

local LINE_KEY = {}
for name, key in pairs({ CLSS_Q = "clss", SVER_Q = "sver", INF2_Q = "model" }) do LINE_KEY[pjlink.line(name)] = key end
local CMD = { clss = "CLSS", sver = "SVER", model = "INF2" }

-- The world the finder sees: the clock, a transport double whose hosts answer as scripted, a listener, a hub.
local function new_world(opts)
	opts = opts or {}
	local w = {
		clock = new_clock(), log = new_log(), calls = {}, searches = {}, hosts = opts.hosts or {},
		anchor = opts.anchor == nil and CONTROLLER or opts.anchor, mac = opts.mac, override = opts.override,
		bound = opts.bound, search_result = true, iams = opts.iams or {}, iams_complete = opts.iams_complete ~= false,
		who_calls = 0, id = opts.id,
	}
	w.config = with(opts.config)
	w.transport = {
		pjlink_at = function(_, host, line, o, done)
			local key = LINE_KEY[line]
			assert(key, "the finder sent a line that is not one of the three standard queries: " .. tostring(line))
			local call = { host = host, line = line, key = key, opts = o, at = w.clock.ms }
			w.calls[#w.calls + 1] = call
			if w.bound ~= nil and host == w.bound then
				-- transport.lua: pjlink_at is for hosts other than the bound address (outcome error, nothing sent)
				w.clock.timer(1, function() done({ server = "pjlink", outcome = "error", host = host }) end)
				return
			end
			local spec = w.hosts[host] or {}
			w.hosts[host] = spec
			spec.seen = (spec.seen or 0) + 1
			local result = { server = "pjlink", outcome = spec.outcome or "replied", host = host, written = true }
			-- a connection that is not accepted: one scripted outcome a try (past the list the host answers), or a
			-- projector still booting whose PJLink port accepts nothing before closed_until (G-1)
			local closed = spec.script and spec.script[spec.seen]
			if not closed and spec.closed_until and w.clock.ms < spec.closed_until then closed = spec.closed_as or "refused" end
			if closed or spec.script or spec.closed_until then result.outcome = closed or "replied" end
			if closed then
				result.written = false
			elseif spec.busy and spec.seen <= spec.busy then
				result.outcome = "busy"
			elseif spec.refuse then
				result.outcome = "refused"
			elseif spec.password then
				result.outcome = "auth_required"
			elseif spec.not_pjlink then
				result.outcome = "not_pjlink"
			elseif result.outcome == "replied" then
				local value = spec[key]
				if value == nil then value = ({ clss = "CLASS2", sver = "V1.00.1A.20250506", model = "LTV-3500Pro" })[key] end
				result.reply = { class = "2", cmd = CMD[key], value = value }
			end
			call.outcome = result.outcome
			w.clock.timer(1, function() done(result) end)
		end,
	}
	w.listener = {
		search = function(_, owner)
			w.searches[#w.searches + 1] = owner
			return w.search_result, w.search_why
		end,
	}
	w.hub = {
		who = function(_, done)
			w.who_calls = w.who_calls + 1
			w.clock.timer(1, function() done(w.iams, w.iams_complete) end)
		end,
	}
	function w.new()
		local hub
		if not opts.no_hub then hub = w.hub end
		return finder.new({
			log = w.log, now = w.clock.now, timer = w.clock.timer, config = w.config,
			listener = function() return w.listener end, transport = w.transport, hub = hub,
			anchor = function() return w.anchor end, mac = function() return w.mac end,
			override = function() return w.override end, bound = function() return w.bound end,
			id = function() return w.id end,
		})
	end
	w.fd = w.new()
	return w
end

local function ackn(ip, mac) return { cmd = "ACKN", mac = mac, ip = ip, port = 4352 } end

-- One window with the replies heard 100 ms in; returns the list, the meta and whether done ran.
local function run_window(w, replies, opts)
	local out = {}
	local started = w.fd:window(function(list, meta)
		out.list, out.meta = list, meta
	end, opts or {})
	w.clock.advance(100)
	for _, r in ipairs(replies or {}) do w.fd:heard(r) end
	w.clock.advance(w.config.SEARCH_WINDOW_MS + 200)
	-- the reads of a classification run on 1 ms timers; a busy candidate keeps its window up to VERIFY_MS
	w.clock.advance(w.config.VERIFY_MS + 15000)
	out.started = started
	return out
end

local function classes(list)
	local out = {}
	for _, e in ipairs(list) do out[e.address] = e.class end
	return out
end

describe("projector.finder", function()
	describe("the pure helpers", function()
		it("reads dotted quads strictly and nothing else", function()
			assert.same({ 10, 0, 2, 160 }, finder.ipv4("10.0.2.160"))
			for _, bad in ipairs({ "", "10.0.2", "10.0.2.256", "010.0.2.1", "10.0.2.1.5", "host.local", " 10.0.2.1", 7 }) do
				assert.is_nil(finder.ipv4(bad), tostring(bad))
			end
		end)

		it("calls only 10/8, 172.16/12 and 192.168/16 private, and 169.254/16 link-local (AF20)", function()
			for _, ok in ipairs({ "10.0.2.160", "172.16.0.1", "172.31.255.1", "192.168.1.9" }) do
				assert.is_true(finder.private(ok), ok)
			end
			for _, bad in ipairs({ "172.15.0.1", "172.32.0.1", "192.169.0.1", "192.0.2.7", "8.8.8.8", "169.254.1.1" }) do
				assert.is_false(finder.private(bad), bad)
			end
			assert.is_true(finder.link_local("169.254.7.7"))
			assert.is_false(finder.link_local("10.0.2.1"))
		end)

		it("shares a /24 with the anchor, and link-local only against a link-local anchor", function()
			assert.is_true(finder.in_network("10.0.2.161", "10.0.2.10", 24))
			assert.same({ false, "outside" }, { finder.in_network("10.0.3.161", "10.0.2.10", 24) })
			assert.same({ false, "not_private" }, { finder.in_network("8.8.8.8", "10.0.2.10", 24) })
			assert.same({ false, "not_ipv4" }, { finder.in_network("projector.local", "10.0.2.10", 24) })
			assert.same({ false, "no_anchor" }, { finder.in_network("10.0.2.161", nil, 24) })
			assert.same({ false, "outside" }, { finder.in_network("169.254.3.4", "10.0.2.10", 24) })
			assert.is_true(finder.in_network("169.254.3.4", "169.254.3.9", 24))
			assert.is_true(finder.in_network("10.0.3.161", "10.0.2.10", 16), "a /16 mask is a constant, not a guess")
		end)

		it("finds the sibling that holds an address or a MAC, unless its own verdict is mismatch (AF3, MD8)", function()
			local list = {
				{ from = 1204, address = HOST2, mac = MAC2, verdict = "same" },
				{ from = 1205, address = HOST3, mac = MAC3, verdict = "mismatch" },
			}
			assert.equal(1204, finder.claimant(list, HOST2, MAC4).from)
			assert.equal(1204, finder.claimant(list, HOST4, MAC2).from)
			assert.is_nil(finder.claimant(list, HOST3, MAC3), "a sibling that is at a wrong address holds nothing")
			assert.is_nil(finder.claimant({}, HOST2, MAC2))
			assert.is_nil(finder.claimant(nil, HOST2, MAC2))
		end)
	end)

	describe("the heard list", function()
		it("takes only %2ACKN and %2LKUP with a valid MAC and an address, once per address and MAC", function()
			local w = new_world()
			assert.is_true(w.fd:heard(ackn(HOST, "00:00:5E:00:53:01")))
			assert.is_true(w.fd:heard({ cmd = "lkup", mac = MAC2, ip = HOST2 }))
			assert.is_true(w.fd:heard(ackn(HOST, MAC)), "the same address and MAC again is one entry")
			assert.is_false(w.fd:heard({ cmd = "POWR", value = "1", ip = HOST3 }))
			assert.is_false(w.fd:heard({ cmd = "INPT", value = "31", ip = HOST3 }))
			assert.is_false(w.fd:heard(ackn(HOST3, "00:00:00:00:00:00")))
			assert.is_false(w.fd:heard(ackn(HOST3, "not a mac")))
			assert.is_false(w.fd:heard(ackn(nil, MAC3)))
			assert.is_false(w.fd:heard("text"))
			local list = w.fd:list(true)
			assert.equal(2, #list)
			assert.equal(HOST, list[1].address)
			assert.equal(MAC, list[1].mac)
		end)

		it("lists at most LISTED_MAX and counts the rest, so a flood costs nothing (§11)", function()
			local w = new_world()
			for i = 1, 100 do w.fd:heard(ackn("10.0.2." .. (20 + i), string.format("00:00:5e:00:54:%02x", i))) end
			assert.equal(w.config.LISTED_MAX, #w.fd:list(true))
			assert.is_true(w.fd:more() > 0)
		end)
	end)

	describe("one window", function()
		it("sends one search through listener:search(owner), listens SEARCH_WINDOW_MS, then reads and classifies", function()
			local w = new_world()
			local got = run_window(w, { ackn(HOST, MAC) }, { owner = "ladder" })
			assert.is_true(got.started)
			assert.same({ "ladder" }, w.searches)
			assert.is_true(got.meta.sent)
			assert.same({ [HOST] = "eligible" }, classes(got.list))
			assert.equal(3, #w.calls, "CLSS ?, SVER ?, INF2 ?")
			assert.equal("LTV-3500Pro", got.list[1].model)
		end)

		it("calls done only after the window's five seconds, never before", function()
			local w = new_world({ hosts = { [HOST] = {} } })
			local ran = false
			w.fd:window(function() ran = true end, { classify = false })
			w.fd:heard(ackn(HOST, MAC))
			w.clock.advance(w.config.SEARCH_WINDOW_MS - 1)
			assert.is_false(ran)
			w.clock.advance(2)
			assert.is_true(ran)
		end)

		it("returns the unclassified list without a read when classify is false (a search for the stored MAC)", function()
			local w = new_world()
			local got = run_window(w, { ackn(HOST, MAC), ackn(HOST2, MAC2) }, { owner = "wake", classify = false })
			assert.equal(2, #got.list)
			assert.is_nil(got.list[1].class)
			assert.equal(0, #w.calls)
		end)

		it("refuses with the listener's reason, sends nothing, and still calls done (gap, hour, not listening)", function()
			for _, why in ipairs({ "gap", "hour", "not listening" }) do
				local w = new_world()
				w.search_result, w.search_why = false, why
				local got = run_window(w, { ackn(HOST, MAC) })
				assert.is_false(got.started)
				assert.is_false(got.meta.sent)
				assert.equal(why, got.meta.why)
				assert.equal(0, #w.calls)
			end
			local w = new_world()
			w.listener = nil
			local got = run_window(w, {})
			assert.equal("not listening", got.meta.why)
		end)

		it("joins a window that is already open instead of sending a second search", function()
			local w = new_world()
			local n = 0
			w.fd:window(function() n = n + 1 end, { classify = false })
			assert.same({ true, "joined" }, { w.fd:window(function() n = n + 1 end, { classify = false }) })
			w.clock.advance(w.config.SEARCH_WINDOW_MS + 10)
			assert.equal(2, n)
			assert.equal(1, #w.searches)
		end)

		it("starts each window with a fresh list", function()
			local w = new_world()
			run_window(w, { ackn(HOST, MAC) })
			local got = run_window(w, { ackn(HOST2, MAC2) })
			assert.same({ [HOST2] = "eligible" }, classes(got.list), "the first window's entry is gone")
		end)

		it("records the last window: when, whether it was sent, how many answered", function()
			local w = new_world()
			run_window(w, { ackn(HOST, MAC), ackn(HOST2, MAC2) }, { classify = false })
			local last = w.fd:last()
			assert.is_true(last.sent)
			assert.equal(2, last.found)
		end)
	end)

	describe("the reads at a candidate (AF21)", function()
		it("sends only the three standard queries, one at a time, with no digest and no password anywhere", function()
			local w = new_world()
			run_window(w, { ackn(HOST, MAC) })
			assert.same({ "clss", "sver", "model" }, { w.calls[1].key, w.calls[2].key, w.calls[3].key })
			for _, c in ipairs(w.calls) do
				assert.is_true(c.line:match("^%%[12](%w%w%w%w) %?\r$") ~= nil, c.line)
				assert.is_nil(c.opts.password)
				assert.is_nil(c.opts.digest)
			end
		end)

		it("stops at the first answer that decides: another brand costs one read", function()
			local w = new_world({ hosts = { [HOST] = { clss = "2" } } })
			local got = run_window(w, { ackn(HOST, MAC) })
			assert.same({ [HOST] = "not_ltv" }, classes(got.list))
			assert.equal(1, #w.calls)
		end)

		it("stops after SVER ? when the firmware is not the family's", function()
			local w = new_world({ hosts = { [HOST] = { sver = "X9.1" } } })
			local got = run_window(w, { ackn(HOST, MAC) })
			assert.same({ [HOST] = "not_ltv" }, classes(got.list))
			assert.equal(2, #w.calls)
		end)

		it("reads again at VERIFY_RETRY_MS after the start while the answer is busy (FW11, DS7)", function()
			local w = new_world({ hosts = { [HOST] = { busy = 2 } } })
			local out, at = nil, {}
			w.fd:read(HOST, {}, function(status, strings) out = { status, strings } end)
			local base = w.clock.ms
			for _ = 1, 100 do
				w.clock.advance(1000)
				if #w.calls > #at then at[#w.calls] = w.clock.ms - base end
				if out then break end
			end
			assert.equal("ok", out[1])
			assert.equal("CLASS2", out[2].clss)
			assert.equal(1, at[1] <= 1000 and 1 or 0)
			assert.is_true(at[2] >= 10000 and at[2] <= 11000, "the first retry at +10 s: " .. tostring(at[2]))
			assert.is_true(at[3] >= 30000 and at[3] <= 31000, "the second retry at +30 s: " .. tostring(at[3]))
		end)

		it("gives up after the retries and reports busy, which is neither eligible nor a stranger", function()
			local w = new_world({ hosts = { [HOST] = { busy = 99 } } })
			local got = run_window(w, { ackn(HOST, MAC) })
			assert.same({ [HOST] = "busy" }, classes(got.list))
			assert.is_true(#w.calls >= 3 and #w.calls <= 4, "the first read and at most the retries within VERIFY_MS")
		end)

		it("ends the whole window at VERIFY_MS", function()
			local w = new_world({ hosts = { [HOST] = { busy = 99 } }, config = { VERIFY_RETRY_MS = { 10000, 30000, 200000 } } })
			local out
			w.fd:read(HOST, {}, function(status) out = status end)
			w.clock.advance(w.config.VERIFY_MS + 2000)
			assert.equal("busy", out)
		end)

		it("ends a PJLINK 1 greeting as a password, without going on", function()
			local w = new_world({ hosts = { [HOST] = { password = true } } })
			local got = run_window(w, { ackn(HOST, MAC) })
			assert.same({ [HOST] = "password" }, classes(got.list))
			assert.equal(1, #w.calls)
		end)

		it("calls a refused or silent TCP connection unreachable at a click, and a non-PJLink greeting not an LTV", function()
			local w = new_world({ hosts = { [HOST] = { refuse = true }, [HOST2] = { outcome = "connect_timeout" },
				[HOST3] = { not_pjlink = true } } })
			local got = run_window(w, { ackn(HOST, MAC), ackn(HOST2, MAC2), ackn(HOST3, MAC3) }, { owner = "click" })
			assert.same({ [HOST] = "unreachable", [HOST2] = "unreachable", [HOST3] = "not_ltv" }, classes(got.list))
			assert.equal(3, #w.calls, "one try each: a click's reads are not retried (G-1)")
		end)

		it("allows VERIFY_PER_HOUR windows of one address an hour, then says when the next try is (AF11)", function()
			local w = new_world()
			local statuses, meta = {}, nil
			for i = 1, w.config.VERIFY_PER_HOUR + 1 do
				w.fd:read(HOST, {}, function(status, _, m) statuses[i], meta = status, m end)
				w.clock.advance(1000)
			end
			assert.equal("ok", statuses[w.config.VERIFY_PER_HOUR])
			assert.equal("capped", statuses[w.config.VERIFY_PER_HOUR + 1])
			assert.is_true(meta.next_at > w.clock.ms)
			w.clock.advance(3600000)
			local again
			w.fd:read(HOST, {}, function(status) again = status end)
			w.clock.advance(1000)
			assert.equal("ok", again, "the hour passed")
		end)

		it("lets a click read past the hourly cap", function()
			local w = new_world()
			local last
			for _ = 1, w.config.VERIFY_PER_HOUR + 2 do
				w.fd:read(HOST, { force = true }, function(status) last = status end)
				w.clock.advance(1000)
			end
			assert.equal("ok", last)
		end)
	end)

	describe("a candidate still booting (G-1, docs/follow-enable-design.md §2.4)", function()
		-- { offset from start, outcome } of every try at host
		local function tries(w, host, start)
			local out = {}
			for _, c in ipairs(w.calls) do
				if c.host == host then out[#out + 1] = { c.at - start, c.outcome } end
			end
			return out
		end

		local function read(w, host, opts)
			local out = {}
			w.fd:read(host, opts or {}, function(status, strings, meta)
				out.status, out.strings, out.meta, out.at = status, strings, meta, w.clock.ms
			end)
			return out
		end

		it("reads a refused candidate again at +10 and +30 s, and reads it once PJLink accepts at 42 s", function()
			local w = new_world({ config = shipped() })
			local wake = w.clock.ms
			w.hosts[HOST] = { closed_until = wake + ACCEPT_MS }
			w.clock.advance(LKUP_MS)   -- the `%2LKUP`: the reads start here
			local start = w.clock.ms
			local out = read(w, HOST)
			w.clock.advance(60000)
			assert.equal("ok", out.status)
			assert.same({ clss = "CLASS2", sver = "V1.00.1A.20250506", model = "LTV-3500Pro" }, out.strings)
			assert.same({ { 0, "refused" }, { 10000, "refused" }, { 30000, "replied" }, { 30001, "replied" },
				{ 30002, "replied" } }, tries(w, HOST, start))
			assert.is_true(out.at - wake > ACCEPT_MS and out.at - wake < ACCEPT_MS + 15000, tostring(out.at - wake))
			assert.is_true(w.log.has("info: finder: " .. HOST .. " answered refused: reading again in"),
				"the retry of a refused read is logged where a dealer with Debug Mode on reads it")
		end)

		it("reads a connection that is not answered (connect_timeout) again the same way", function()
			local w = new_world({ config = shipped() })
			local start = w.clock.ms
			w.hosts[HOST] = { closed_until = start + 20000, closed_as = "connect_timeout" }
			local out = read(w, HOST)
			w.clock.advance(60000)
			assert.equal("ok", out.status)
			assert.same({ { 0, "connect_timeout" }, { 10000, "connect_timeout" }, { 30000, "replied" } },
				{ tries(w, HOST, start)[1], tries(w, HOST, start)[2], tries(w, HOST, start)[3] })
		end)

		it("says unreachable after the last try when the port never accepts: four tries, at 0, 10, 30 and 90 s", function()
			local w = new_world({ config = shipped() })
			local start = w.clock.ms
			w.hosts[HOST] = { refuse = true }
			local out = read(w, HOST)
			w.clock.advance(89000)
			assert.is_nil(out.status, "still waiting for the +90 s try")
			w.clock.advance(w.config.VERIFY_MS)
			assert.equal("unreachable", out.status)
			assert.equal("refused", out.meta.outcome)
			assert.same({ { 0, "refused" }, { 10000, "refused" }, { 30000, "refused" }, { 90000, "refused" } },
				tries(w, HOST, start))
			assert.equal(90001, out.at - start, "it ends at the last try's answer, inside VERIFY_MS")
		end)

		it("does not retry a click's reads: one try, unreachable at once (Find Projector, Use This Address)", function()
			for _, how in ipairs({ "refused", "connect_timeout" }) do
				local w = new_world({ config = shipped() })
				w.hosts[HOST] = { closed_until = w.clock.ms + 20000, closed_as = how }
				local out = read(w, HOST, { click = true })
				w.clock.advance(1000)
				assert.equal("unreachable", out.status, how)
				assert.equal(how, out.meta.outcome)
				w.clock.advance(w.config.VERIFY_MS)
				assert.equal(1, #w.calls, how)
			end
		end)

		it("ends at once for any other connect error (no route to the host), as before", function()
			local w = new_world({ config = shipped(), hosts = { [HOST] = { outcome = "unreachable" } } })
			local out = read(w, HOST)
			w.clock.advance(1000)
			assert.same({ "unreachable", "unreachable" }, { out.status, out.meta.outcome })
			w.clock.advance(w.config.VERIFY_MS)
			assert.equal(1, #w.calls)
		end)

		it("goes by the last try: unreachable when it was not accepted, busy when it was busy", function()
			local w = new_world({ config = shipped(), hosts = { [HOST] = { script = { "busy", "busy", "busy", "refused" } } } })
			local out = read(w, HOST)
			w.clock.advance(w.config.VERIFY_MS + 1000)
			assert.same({ "unreachable", 4 }, { out.status, #w.calls })
			w = new_world({ config = shipped(), hosts = { [HOST] = { script = { "refused", "refused", "refused", "busy" } } } })
			out = read(w, HOST)
			w.clock.advance(w.config.VERIFY_MS + 1000)
			assert.same({ "busy", 4 }, { out.status, #w.calls })
			w = new_world({ config = shipped(), hosts = { [HOST] = { script = { "refused", "busy" } } } })
			out = read(w, HOST)
			w.clock.advance(w.config.VERIFY_MS + 1000)
			assert.same({ "ok", 5 }, { out.status, #w.calls }, "refused, busy, then the three reads")
		end)

		it("ends with the last answer when the next retry would fall past VERIFY_MS", function()
			local w = new_world({ config = shipped({ VERIFY_RETRY_MS = { 10000, 30000, 200000 } }) })
			local start = w.clock.ms
			w.hosts[HOST] = { refuse = true }
			local out = read(w, HOST)
			w.clock.advance(w.config.VERIFY_MS + 1000)
			assert.equal("unreachable", out.status)
			assert.equal(3, #w.calls)
			assert.equal(30001, out.at - start)
		end)

		it("counts one read window for VERIFY_PER_HOUR, however many tries the boot took", function()
			local w = new_world({ config = shipped() })
			w.hosts[HOST] = { closed_until = w.clock.ms + 20000 }
			read(w, HOST)
			w.clock.advance(60000)
			assert.equal(1, #w.fd.windows[HOST])
		end)

		it("classifies a candidate still booting in a ladder window: eligible once PJLink accepts (DS2)", function()
			local w = new_world({ config = shipped() })
			w.hosts[HOST] = { closed_until = w.clock.ms + 20000 }
			local got = run_window(w, { ackn(HOST, MAC) }, { owner = "ladder" })
			assert.same({ [HOST] = "eligible" }, classes(got.list))
			assert.same({ "refused", "refused", "replied", "replied", "replied" },
				{ w.calls[1].outcome, w.calls[2].outcome, w.calls[3].outcome, w.calls[4].outcome, w.calls[5].outcome })
			assert.equal("adopt", (w.fd:decide(got.list, { can_adopt = true, alone = true })))
		end)

		it("calls the same candidate unreachable at once in a click's window (Find Projector)", function()
			local w = new_world({ config = shipped() })
			w.hosts[HOST] = { closed_until = w.clock.ms + 20000 }
			local got = run_window(w, { ackn(HOST, MAC) }, { owner = "click" })
			assert.same({ [HOST] = "unreachable" }, classes(got.list))
			assert.equal(1, #w.calls)
		end)

		it("reads again on the passive path: fd:evaluate without options, an armed device's `%2LKUP` (DS2)", function()
			local w = new_world({ config = shipped() })
			w.hosts[HOST] = { closed_until = w.clock.ms + LKUP_MS + 16400 }   -- the `%2LKUP` at 25.6 s, PJLink at 42 s
			w.clock.advance(LKUP_MS)
			w.fd:heard({ cmd = "LKUP", mac = MAC, ip = HOST, port = 4352 })
			local list
			w.fd:evaluate(function(l) list = l end)
			w.clock.advance(60000)
			assert.same({ [HOST] = "eligible" }, classes(list))
			assert.equal(5, #w.calls, "refused at 0 and 10 s, then the three reads at 30 s")
		end)

		it("lets a click that joined a window that classifies nothing classify it as a click: no retry", function()
			local w = new_world({ config = shipped(), hosts = { [HOST] = { refuse = true }, [HOST2] = { refuse = true } } })
			local theirs, mine
			w.fd:window(function(list) theirs = list end, { owner = "wake", classify = false })
			assert.same({ true, "joined" }, { w.fd:window(function()
				-- actions_address.lua: the click classifies the answers itself, from inside this done
				w.fd:evaluate(function(list) mine = list end)
			end, { owner = "click", classify = true }) })
			w.clock.advance(100)
			w.fd:heard(ackn(HOST, MAC))
			w.clock.advance(w.config.SEARCH_WINDOW_MS + 1000)
			assert.is_nil(theirs[1].class, "the wake's search classifies nothing")
			assert.same({ [HOST] = "unreachable" }, classes(mine))
			w.clock.advance(w.config.VERIFY_MS)
			assert.equal(1, #w.calls, "one try: the click's")
			-- outside that done the same call is the passive path's again, and its reads are retried
			w.fd:heard(ackn(HOST2, MAC2))
			w.fd:evaluate(function() end)
			w.clock.advance(w.config.VERIFY_MS)
			assert.equal(4, #tries(w, HOST2, 0))
		end)

		it("makes the reads of a window that classifies (the ladder's) a click's when a click joins it: no retry", function()
			local w = new_world({ config = shipped() })
			w.hosts[HOST] = { closed_until = w.clock.ms + 20000 }
			local ladder, click
			w.fd:window(function(list) ladder = list end, { owner = "ladder" })
			w.fd:window(function(list) click = list end, { owner = "click" })
			w.clock.advance(100)
			w.fd:heard(ackn(HOST, MAC))
			w.clock.advance(w.config.SEARCH_WINDOW_MS + 1000)
			assert.same({ [HOST] = "unreachable" }, classes(click), "the dealer is not kept waiting for the boot")
			assert.same(classes(click), classes(ladder), "the ladder's next step reads it again")
			w.clock.advance(w.config.VERIFY_MS)
			assert.equal(1, #w.calls, "one try")
			assert.same({ "ladder" }, w.searches, "one search")
		end)

		it("makes a pass the passive path starts while a click's window is open the click's (an armed device)", function()
			-- address.lua: an armed device hands every ACKN of the click's search to fd:heard and, 500 ms later, calls
			-- fd:evaluate with no options (passive_round); those are the click's answers
			local w = new_world({ config = shipped() })
			w.hosts[HOST] = { closed_until = w.clock.ms + 20000 }
			local passive, click
			w.fd:window(function(list) click = list end, { owner = "click" })
			w.clock.advance(100)
			w.fd:heard(ackn(HOST, MAC))
			w.clock.advance(500)
			w.fd:evaluate(function(list) passive = list end)
			w.clock.advance(w.config.SEARCH_WINDOW_MS + 1000)
			assert.same({ [HOST] = "unreachable" }, classes(click))
			assert.same(classes(click), classes(passive))
			w.clock.advance(w.config.VERIFY_MS)
			assert.equal(1, #w.calls, "one try")
		end)

		it("makes the rest of a pass under way a click's as soon as a click joins the window it classifies", function()
			-- a long window, so that the pass starts its next entry after the click joined and before the window ends
			local w = new_world({ config = shipped({ SEARCH_WINDOW_MS = 20000 }),
				hosts = { [HOST] = { busy = 1 }, [HOST2] = { refuse = true } } })
			w.fd:window(function() end, { owner = "ladder" })
			w.clock.advance(100)
			w.fd:heard(ackn(HOST, MAC))
			w.fd:heard(ackn(HOST2, MAC2))
			w.fd:evaluate(function() end)   -- the passive path, during the ladder's window: patient
			w.clock.advance(1000)
			w.fd:window(function() end, { owner = "click" })
			w.clock.advance(12000)   -- HOST answers at its +10 s retry; HOST2's reads start inside the window
			assert.is_not_nil(w.fd.window_, "the window is still open")
			w.clock.advance(w.config.VERIFY_MS + 30000)
			assert.equal(4, #tries(w, HOST, 0), "busy once, then the three reads")
			assert.equal(1, #tries(w, HOST2, 0), "the click's: one try")
		end)

		it("makes the entries a pass has not started a click's when a click waits on that pass", function()
			local w = new_world({ config = shipped(), hosts = { [HOST] = { refuse = true }, [HOST2] = { refuse = true } } })
			w.fd:heard(ackn(HOST, MAC))
			w.fd:heard(ackn(HOST2, MAC2))
			local passive, click
			w.fd:evaluate(function(list) passive = list end)
			w.clock.advance(5000)   -- HOST was refused once; its retry waits
			w.fd:evaluate(function(list) click = list end, { click = true })
			w.clock.advance(w.config.VERIFY_MS + 10000)
			assert.equal(4, #tries(w, HOST, 0), "the read under way keeps its retries")
			assert.equal(1, #tries(w, HOST2, 0), "the click's: one try")
			assert.same({ [HOST] = "unreachable", [HOST2] = "unreachable" }, classes(passive))
			assert.same(classes(passive), classes(click))
			-- the pass is over: the next one is patient again
			w.hosts[HOST3] = { refuse = true }
			w.fd:heard(ackn(HOST3, MAC3))
			w.fd:evaluate(function() end)
			w.clock.advance(w.config.VERIFY_MS)
			assert.equal(4, #tries(w, HOST3, 0))
		end)
	end)

	describe("abort_pass (#79)", function()
		local function tries(w, host)
			local n = 0
			for _, c in ipairs(w.calls) do
				if c.host == host then n = n + 1 end
			end
			return n
		end

		it("ends a passive pass at once: the refusing candidate is not read again, and the dones run", function()
			local w = new_world({ config = shipped(), hosts = { [HOST] = { refuse = true } } })
			w.fd:heard(ackn(HOST, MAC))
			local got
			w.fd:evaluate(function(list) got = list end)
			w.clock.advance(5000)   -- refused once; the +10 s retry waits
			assert.is_nil(got)
			assert.is_true(w.fd:abort_pass("test"))
			assert.is_table(got, "the waiting done runs with what is known")
			assert.is_false(w.fd.evaluating)
			w.clock.advance(w.config.VERIFY_MS + 10000)
			assert.equal(1, tries(w, HOST), "no retry at 10, 30 or 90 s")
			assert.is_nil(next(w.fd.timers), "no timer is left behind")
			-- a later pass starts normally and is patient again
			w.fd:heard(ackn(HOST, MAC))
			w.fd:evaluate(function() end)
			w.clock.advance(w.config.VERIFY_MS)
			assert.equal(5, tries(w, HOST), "one try before, four in the new pass")
		end)

		it("closes a ladder window that would classify, without reading", function()
			local w = new_world({ config = shipped(), hosts = { [HOST] = { refuse = true } } })
			local got
			assert.is_true(w.fd:window(function(list) got = list end, { owner = "ladder" }))
			w.clock.advance(100)
			w.fd:heard(ackn(HOST, MAC))
			assert.is_true(w.fd:abort_pass("test"))
			assert.is_table(got)
			assert.is_nil(w.fd.window_)
			w.clock.advance(w.config.SEARCH_WINDOW_MS + w.config.VERIFY_MS)
			assert.equal(0, tries(w, HOST))
			assert.is_nil(next(w.fd.timers))
		end)

		it("does not abort a pass a click waits on, and the click still gets its result", function()
			local w = new_world({ config = shipped(), hosts = { [HOST] = { refuse = true } } })
			w.fd:heard(ackn(HOST, MAC))
			local click
			w.fd:evaluate(function(list) click = list end, { click = true })
			w.clock.advance(100)
			assert.is_false(w.fd:abort_pass("test"))
			w.clock.advance(w.config.VERIFY_MS)
			assert.same({ [HOST] = "unreachable" }, classes(click))
			-- and a window a click joined
			local w2 = new_world({ config = shipped() })
			w2.fd:window(function() end, { owner = "ladder" })
			local got
			w2.fd:window(function(list) got = list end, { owner = "click" })
			assert.is_false(w2.fd:abort_pass("test"))
			w2.clock.advance(100)
			w2.fd:heard(ackn(HOST, MAC))
			w2.clock.advance(w2.config.SEARCH_WINDOW_MS + w2.config.VERIFY_MS)
			assert.same({ [HOST] = "eligible" }, classes(got))
		end)

		it("does not abort the pass Find Projector starts for a window it joined that classified nothing", function()
			local w = new_world({ config = shipped(), hosts = { [HOST] = { refuse = true } } })
			w.fd:window(function() end, { owner = "outage", classify = false })
			local got
			w.fd:window(function()
				w.fd:evaluate(function(list) got = list end)   -- actions_address.lua finish_find: no options
			end, { owner = "click", classify = true })
			w.clock.advance(100)
			w.fd:heard(ackn(HOST, MAC))
			assert.is_false(w.fd:abort_pass("test"), "the window")
			w.clock.advance(w.config.SEARCH_WINDOW_MS - 100)
			assert.is_true(w.fd.evaluating)
			assert.is_nil(got)
			assert.is_false(w.fd:abort_pass("test"), "the pass")
			w.clock.advance(5000)
			assert.same({ [HOST] = "unreachable" }, classes(got))
		end)

		it("does nothing when no pass runs", function()
			local w = new_world({ config = shipped() })
			assert.is_false(w.fd:abort_pass("test"))
		end)
	end)

	describe("the classes (§6.2)", function()
		it("is `eligible` for an LTV-3500Pro in the anchor's /24 that nobody holds", function()
			local w = new_world()
			local got = run_window(w, { ackn(HOST, MAC) })
			assert.same({ [HOST] = "eligible" }, classes(got.list))
		end)

		it("is `other_model` for another LTV and for the bare LTV a factory reset leaves (DS9)", function()
			local w = new_world({ hosts = { [HOST] = { model = "LTV-2500" }, [HOST2] = { model = "LTV" } } })
			local got = run_window(w, { ackn(HOST, MAC), ackn(HOST2, MAC2) })
			assert.same({ [HOST] = "other_model", [HOST2] = "other_model" }, classes(got.list))
		end)

		it("is `this` for the MAC in use at the bound address, and reads nothing there", function()
			local w = new_world({ mac = MAC, bound = HOST })
			local got = run_window(w, { ackn(HOST, MAC) })
			assert.same({ [HOST] = "this" }, classes(got.list))
			assert.equal(0, #w.calls)
			assert.equal(HOST, got.list[1].address)
		end)

		it("never reads the bound address, which the transport refuses: this projector (no MAC yet), another unit", function()
			local w = new_world({ bound = HOST })    -- a typed address, no MAC learned yet
			local got = run_window(w, { ackn(HOST, MAC) })
			assert.same({ [HOST] = "this" }, classes(got.list))
			assert.equal(0, #w.calls, "no read, so no `PJLink busy: not checked` after the retries of a refusal")
			local o = new_world({ bound = HOST, mac = MAC2 })
			local seen = run_window(o, { ackn(HOST, MAC) })
			assert.same({ [HOST] = "other_unit" }, classes(seen.list))
			assert.equal(0, #o.calls)
			assert.equal(0, #o.fd:list()[1].strings and 0 or 1, "its strings are unread")
		end)

		it("is `other_unit` for another LTV while this device has a MAC", function()
			local w = new_world({ mac = MAC, bound = HOST })
			local got = run_window(w, { ackn(HOST2, MAC2) })
			assert.same({ [HOST2] = "other_unit" }, classes(got.list))
		end)

		it("is `outside` for another /24 or a public address, and never reads them (DS10)", function()
			local w = new_world()
			local got = run_window(w, { ackn(FAR, MAC), ackn("8.8.8.8", MAC2) })
			assert.same({ [FAR] = "outside", ["8.8.8.8"] = "outside" }, classes(got.list))
			assert.equal(0, #w.calls)
			local by = {}
			for _, e in ipairs(got.list) do by[e.address] = e end
			assert.is_true(by[FAR].private, "a private address outside the /24 may be offered")
			assert.is_false(by["8.8.8.8"].private)
		end)

		it("is `outside` when the anchor is unknown", function()
			local w = new_world({ anchor = false })
			w.anchor = nil
			local got = run_window(w, { ackn(HOST, MAC) })
			assert.same({ [HOST] = "outside" }, classes(got.list))
		end)

		it("is `claimed` when a sibling holds the address or the MAC, and reads nothing (AF3, DS6)", function()
			local w = new_world({ iams = { { from = 1204, address = HOST2, mac = MAC2, verdict = "same" } } })
			local got = run_window(w, { ackn(HOST2, MAC2), ackn(HOST3, MAC2) })
			assert.same({ [HOST2] = "claimed", [HOST3] = "claimed" }, classes(got.list))
			assert.equal(0, #w.calls)
			assert.equal(1204, got.list[1].claimed_by)
		end)

		it("does not call an address claimed when the sibling's own verdict is mismatch (MD8)", function()
			local w = new_world({ iams = { { from = 1204, address = HOST2, mac = MAC2, verdict = "mismatch" } } })
			local got = run_window(w, { ackn(HOST2, MAC2) })
			assert.same({ [HOST2] = "eligible" }, classes(got.list))
		end)

		it("asks the siblings once per window, however many candidates answered", function()
			local w = new_world()
			run_window(w, { ackn(HOST, MAC), ackn(HOST2, MAC2), ackn(HOST3, MAC3) })
			assert.equal(1, w.who_calls)
		end)

		it("goes on without a hub: the claims are unknown, not none, and nothing fails", function()
			local w = new_world({ no_hub = true })
			local done
			w.fd:claims(function(list, complete) done = { list, complete } end)
			w.clock.advance(10)
			assert.same({ {}, false }, done)
			local got = run_window(w, { ackn(HOST, MAC) })
			assert.same({ [HOST] = "eligible" }, classes(got.list))
		end)

		it("puts this projector first, then the rest by address, numerically", function()
			local w = new_world({ mac = MAC2, bound = HOST2, hosts = { [HOST] = { clss = "2" }, [HOST4] = { clss = "2" } } })
			w.fd:heard(ackn(HOST4, MAC4))
			w.fd:heard(ackn("10.0.2.9", MAC3))
			w.fd:heard(ackn(HOST2, MAC2))
			w.fd:heard(ackn(HOST, MAC))
			w.hosts["10.0.2.9"] = { clss = "2" }
			local out
			w.fd:evaluate(function(list) out = list end)
			w.clock.advance(5000)
			local order = {}
			for _, e in ipairs(out) do order[#order + 1] = e.address end
			assert.same({ HOST2, "10.0.2.9", HOST, HOST4 }, order)
		end)
	end)

	describe("one candidate, and the odd answers", function()
		it("classifies a candidate handed in directly, keeping it in the list", function()
			local w = new_world()
			local got
			w.fd:classify({ address = HOST, mac = MAC }, function(class, strings, entry) got = { class, strings, entry } end)
			w.clock.advance(1000)
			assert.equal("eligible", got[1])
			assert.equal("LTV-3500Pro", got[2].model)
			assert.equal(HOST, got[3].address)
			assert.equal(1, #w.fd:list())
			local again
			w.fd:classify({ address = HOST, mac = MAC }, function(class) again = class end)
			w.clock.advance(10)
			assert.equal("eligible", again)
			assert.equal(3, #w.calls, "a class already known is not read again")
		end)

		it("calls an ERR answer to a query not an LTV (the firmware answers CLSS and SVER)", function()
			local w = new_world({ hosts = { [HOST] = { clss = "ERR3" } } })
			local out
			w.fd:read(HOST, {}, function(status, strings) out = { status, strings } end)
			w.clock.advance(1000)
			assert.equal("ok", out[1])
			assert.equal("ERR3", out[2].clss)
		end)

		it("shares one sibling round between the candidates of a window", function()
			local w = new_world()
			local n = 0
			w.fd:claims(function() n = n + 1 end)
			w.fd:claims(function() n = n + 1 end)
			w.clock.advance(10)
			assert.equal(2, n)
			assert.equal(1, w.who_calls)
		end)

		it("does not let a hub that never answers hold a window for ever", function()
			local w = new_world()
			w.hub.who = function() end
			local done
			w.fd:claims(function(list, complete) done = { list, complete } end)
			w.clock.advance(w.config.WHO_WAIT_MS + 1500)
			assert.same({ {}, false }, done)
		end)

		it("forgets the read windows of hosts long past, so a flood of addresses stays bounded", function()
			local w = new_world()
			for i = 1, 40 do w.fd:read("10.0.2." .. (20 + i), {}, function() end) end
			w.clock.advance(1000)
			w.clock.advance(3700000)
			w.fd:read("10.0.2.99", {}, function() end)
			local n = 0
			for _ in pairs(w.fd.windows) do n = n + 1 end
			assert.is_true(n <= 33, tostring(n))
		end)

		it("says why a typed MAC found nothing usable when its unit is busy, asks a password or is unreachable", function()
			for _, spec in ipairs({ { busy = 99 }, { password = true }, { refuse = true } }) do
				local w = new_world({ override = MAC, mac = MAC, hosts = { [HOST] = spec } })
				local got = run_window(w, { ackn(HOST, MAC) })
				local kind, why = w.fd:decide(got.list, { can_adopt = true, alone = true })
				assert.same({ "none", (spec.busy and "busy") or (spec.password and "password") or "unreachable" }, { kind, why })
			end
		end)
	end)

	describe("the decision (§6.3)", function()
		local function decide_for(opts, replies, ctl)
			local w = new_world(opts)
			local got = run_window(w, replies)
			return { w.fd:decide(got.list, ctl) }, w, got
		end

		it("adopts exactly one eligible candidate when the device is alone and adoption is allowed", function()
			local d = decide_for({}, { ackn(HOST, MAC) }, { can_adopt = true, alone = true })
			assert.equal("adopt", d[1])
			assert.equal(HOST, d[2].address)
		end)

		it("offers it, with the reason, when adoption is off, other devices exist or the lookup is unknown", function()
			local replies = { ackn(HOST, MAC) }
			assert.same({ "offer", "build_not_measured" },
				{ decide_for({}, replies, { can_adopt = false, why = "build_not_measured", alone = true })[1],
					decide_for({}, replies, { can_adopt = false, why = "build_not_measured", alone = true })[3] })
			local d = decide_for({}, replies, { can_adopt = true, alone = false })
			assert.same({ "offer", "other_devices" }, { d[1], d[3] })
			d = decide_for({}, replies, { can_adopt = true, alone = nil })
			assert.same({ "offer", "devices_unknown" }, { d[1], d[3] })
			d = decide_for({}, replies, {})
			assert.same({ "offer", "adopt_off" }, { d[1], d[3] })
		end)

		it("offers, and does not adopt, while another candidate is unresolved or asks for a password (DS7)", function()
			local replies = { ackn(HOST, MAC), ackn(HOST2, MAC2) }
			local d = decide_for({ hosts = { [HOST2] = { busy = 99 } } }, replies, { can_adopt = true, alone = true })
			assert.same({ "offer", "unresolved" }, { d[1], d[3] })
			d = decide_for({ hosts = { [HOST2] = { refuse = true } } }, replies, { can_adopt = true, alone = true })
			assert.same({ "offer", "unresolved" }, { d[1], d[3] })
			d = decide_for({ hosts = { [HOST2] = { password = true } } }, replies, { can_adopt = true, alone = true })
			assert.same({ "offer", "password" }, { d[1], d[3] })
		end)

		it("lists two eligible candidates and picks neither (DS4)", function()
			local d = decide_for({}, { ackn(HOST, MAC), ackn(HOST2, MAC2) }, { can_adopt = true, alone = true })
			assert.equal("offers", d[1])
			assert.equal(2, #d[2])
		end)

		it("is not misled by strangers: one LTV and four other PJLink devices still adopt that one (DS1, §6.5)", function()
			local strangers = {}
			local hosts = { [HOST] = {} }
			for i = 1, 4 do
				local ip = "10.0.2." .. (170 + i)
				hosts[ip] = { clss = "2" }
				strangers[#strangers + 1] = ackn(ip, string.format("00:00:5e:00:55:%02x", i))
			end
			table.insert(strangers, ackn(HOST, MAC))
			local d, w = decide_for({ hosts = hosts }, strangers, { can_adopt = true, alone = true })
			assert.equal("adopt", d[1])
			assert.equal(HOST, d[2].address)
			assert.equal(5, #w.fd:list())
		end)

		it("lets a typed MAC override pick the unit among several and waive the one-device rule (DS5)", function()
			local replies = { ackn(HOST, MAC), ackn(HOST2, MAC2) }
			local d = decide_for({ override = MAC2, mac = MAC2 }, replies, { can_adopt = true, alone = false })
			assert.equal("adopt", d[1])
			assert.equal(HOST2, d[2].address)
			d = decide_for({ override = MAC2, mac = MAC2 }, replies, { can_adopt = false, why = "address_switched_off" })
			assert.same({ "offer", "address_switched_off" }, { d[1], d[3] })
		end)

		it("adopts none of two eligible candidates that both carry the typed MAC (wired and Wi-Fi)", function()
			local replies = { ackn(HOST, MAC), ackn(HOST2, MAC) }
			local d = decide_for({ override = MAC, mac = MAC }, replies, { can_adopt = true, alone = true })
			assert.equal("offers", d[1])
			assert.equal(2, #d[2])
			local one = decide_for({ override = MAC, mac = MAC, hosts = { [HOST2] = { clss = "2" } } }, replies,
				{ can_adopt = true, alone = true })
			assert.same({ "adopt", HOST }, { one[1], one[2].address },
				"one eligible beside one that is not an LTV is still exactly one")
		end)

		it("names the class of an entry that carries the typed MAC and answered, not `override_missing`", function()
			local function why(hosts, replies, opts)
				opts = opts or {}
				opts.override, opts.mac, opts.hosts = MAC, MAC, hosts
				local d = decide_for(opts, replies, { can_adopt = true, alone = true })
				return d[1], d[2]
			end
			assert.same({ "none", "claimed" }, { why({}, { ackn(HOST, MAC) },
				{ iams = { { from = 1204, address = HOST, mac = MAC, verdict = "same" } } }) })
			assert.same({ "none", "other_model" }, { why({ [HOST] = { model = "LTV-2500" } }, { ackn(HOST, MAC) }) })
			assert.same({ "none", "not_ltv" }, { why({ [HOST] = { clss = "2" } }, { ackn(HOST, MAC) }) })
			assert.same({ "none", "outside" }, { why({}, { ackn(FAR, MAC) }) })
			assert.same({ "none", "override_missing" }, { why({}, { ackn(HOST, MAC2) }) })
		end)

		it("says so when no projector carries the typed MAC, and never adopts another (DS5)", function()
			local d = decide_for({ override = MAC3, mac = MAC3 }, { ackn(HOST, MAC) }, { can_adopt = true, alone = true })
			assert.same({ "none", "override_missing", MAC3 }, d)
		end)

		it("names the most informative class when nothing is eligible", function()
			local function why(hosts, replies, opts)
				opts = opts or {}
				opts.hosts = hosts
				local d = decide_for(opts, replies, { can_adopt = true, alone = true })
				return d[1], d[2]
			end
			assert.same({ "none", "nothing" }, { why({}, {}) })
			assert.same({ "none", "not_ltv" }, { why({ [HOST] = { clss = "2" } }, { ackn(HOST, MAC) }) })
			assert.same({ "none", "other_model" }, { why({ [HOST] = { model = "LTV-2500" } }, { ackn(HOST, MAC) }) })
			assert.same({ "none", "outside" }, { why({}, { ackn(FAR, MAC) }) })
			assert.same({ "none", "password" }, { why({ [HOST] = { password = true } }, { ackn(HOST, MAC) }) })
			assert.same({ "none", "busy" }, { why({ [HOST] = { busy = 99 } }, { ackn(HOST, MAC) }) })
			assert.same({ "none", "unreachable" }, { why({ [HOST] = { refuse = true } }, { ackn(HOST, MAC) }) })
			assert.same({ "none", "other_unit" }, { why({}, { ackn(HOST2, MAC2) }, { mac = MAC, bound = HOST }) })
		end)

		it("says the only projector found is claimed (DS6) and that a check was capped", function()
			local iams = { { from = 1204, address = HOST, mac = MAC, verdict = "same" } }
			local d = decide_for({ iams = iams }, { ackn(HOST, MAC) }, { can_adopt = true, alone = true })
			assert.same({ "none", "claimed" }, { d[1], d[2] })
			local w = new_world()
			for _ = 1, w.config.VERIFY_PER_HOUR do w.fd:read(HOST, {}, function() end) w.clock.advance(1000) end
			local got = run_window(w, { ackn(HOST, MAC) })
			local kind, why = w.fd:decide(got.list, { can_adopt = true, alone = true })
			assert.same({ "none", "capped" }, { kind, why })
		end)

		it("leaves a rejected candidate out for REJECT_MS (AF11)", function()
			local w = new_world()
			local got = run_window(w, { ackn(HOST, MAC) })
			w.fd:reject(HOST, MAC)
			assert.is_true(w.fd:rejected(HOST, MAC))
			local kind = w.fd:decide(w.fd:list(), { can_adopt = true, alone = true })
			assert.equal("none", kind)
			assert.is_true(got.list[1].class == "eligible")
			w.clock.advance(w.config.REJECT_MS + 1)
			assert.is_false(w.fd:rejected(HOST, MAC))
			-- heard again after the rejection ended: the same entry is a live candidate again, not stuck rejected
			w.fd:heard(ackn(HOST, MAC))
			assert.is_false(w.fd:list()[1].rejected)
			assert.equal("adopt", (w.fd:decide(w.fd:list(), { can_adopt = true, alone = true })))
		end)

		it("rejects an address with no MAC for every MAC heard there", function()
			local w = new_world()
			run_window(w, { ackn(HOST, MAC) })
			w.fd:reject(HOST, nil)
			assert.is_true(w.fd:rejected(HOST, MAC))
			assert.is_true(w.fd:list()[1].rejected)
			assert.is_false(w.fd:rejected(HOST2, MAC))
		end)
	end)

	describe("the offer `Use This Address` takes (AF14)", function()
		it("is the one eligible candidate, and goes stale after OFFER_MS", function()
			local w = new_world()
			run_window(w, { ackn(HOST, MAC) })
			local o = w.fd:offer()
			assert.equal(HOST, o.address)
			assert.equal(MAC, o.mac)
			assert.equal("eligible", o.class)
			w.clock.advance(w.config.OFFER_MS + 1000)
			assert.same({ nil, true }, { w.fd:offer() })
			w.fd:clear_offer()
			assert.same({ nil, false }, { w.fd:offer() })
		end)

		it("is none when two are eligible, and the one that can explain a refusal when none is", function()
			local w = new_world()
			run_window(w, { ackn(HOST, MAC), ackn(HOST2, MAC2) })
			assert.is_nil(w.fd:offer())
			w = new_world({ mac = MAC, bound = HOST })
			run_window(w, { ackn(HOST2, MAC2) })
			assert.equal("other_unit", w.fd:offer().class)
			w = new_world({ iams = { { from = 1204, address = HOST2, mac = MAC2, verdict = "same" } } })
			run_window(w, { ackn(HOST2, MAC2) })
			assert.equal("claimed", w.fd:offer().class)
			w = new_world()
			run_window(w, { ackn(FAR, MAC) })
			assert.equal("outside", w.fd:offer().class)
			w = new_world()
			run_window(w, { ackn("8.8.8.8", MAC) })
			assert.is_nil(w.fd:offer(), "a public address is never offered")
		end)

		it("takes the eligible one even beside another unit", function()
			local w = new_world({ mac = MAC, bound = HOST })
			run_window(w, { ackn(HOST2, MAC2), ackn(HOST3, MAC) })
			-- MAC in use at another address (this projector away from the bound address) and another unit: two to explain
			assert.is_nil(w.fd:offer())
		end)

		it("is the projector itself when it answers away from the bound address (a stopped device)", function()
			local w = new_world({ mac = MAC, bound = nil })
			run_window(w, { ackn(HOST2, MAC) })
			assert.equal("this", w.fd:offer().class)
		end)
	end)

	describe("the ladder (§6.1)", function()
		local function fires(w, minutes)
			local at = {}
			local base = w.clock.ms
			w.fd:ladder_start(function(n) at[#at + 1] = { n = n, t = w.clock.ms - base } end)
			w.clock.advance(minutes * 60000)
			return at
		end

		it("steps at 5 s, 60 s, 2, 5 and 10 minutes after the one before, then every 15 minutes", function()
			local w = new_world({ id = 0 })
			local at = fires(w, 120)
			local nominal, t = { 5000, 60000, 120000, 300000, 600000, 900000, 900000 }, 0
			for i, step in ipairs(nominal) do
				t = t + step
				assert.is_true(at[i].t >= t, "step " .. i .. " is never early: " .. at[i].t .. " < " .. t)
			end
			for i = 2, #at do
				local gap = at[i].t - at[i - 1].t
				local want = nominal[i] or 900000
				assert.is_true(gap >= want and gap <= want * 1.1 + 1, "gap " .. i .. " is " .. gap .. ", want " .. want)
			end
			assert.is_true(#at >= 10, "every 15 minutes after the fifth step, over two hours")
		end)

		it("is seven broadcasts in the first hour (EP N8)", function()
			for _, id in ipairs({ 0, 3, 7, 1201 }) do
				local w = new_world({ id = id })
				local at = fires(w, 60)
				assert.equal(7, #at, "device " .. id)
			end
		end)

		it("gives each device a two-second slot of its id modulo 8, so devices do not search together", function()
			local firsts = {}
			for id = 0, 7 do
				local w = new_world({ id = id })
				firsts[id] = fires(w, 1)[1].t
				assert.is_true(firsts[id] >= 5000 + id * 2000, "device " .. id)
				assert.is_true(firsts[id] <= (5000 + id * 2000) * 1.1 + 1, "device " .. id)
			end
			assert.is_true(firsts[7] > firsts[0])
		end)

		it("moves each step later only, from a generator seeded with the id: the same id steps the same way", function()
			local a = fires(new_world({ id = 1201 }), 40)
			local b = fires(new_world({ id = 1201 }), 40)
			assert.same(a, b)
			local c = fires(new_world({ id = 1202 }), 40)
			assert.is_true(#a > 0 and #c > 0)
		end)

		it("stops, and reports whether it is running and when it is next due", function()
			local w = new_world({ id = 0 })
			assert.is_false(w.fd:ladder_active())
			local n = 0
			w.fd:ladder_start(function() n = n + 1 end)
			assert.is_true(w.fd:ladder_active())
			assert.is_true(w.fd:ladder_next_at() >= w.clock.ms + 5000)
			w.fd:ladder_stop()
			assert.is_false(w.fd:ladder_active())
			w.clock.advance(3600000)
			assert.equal(0, n)
			assert.is_nil(w.fd:ladder_next_at())
		end)

		it("restarts from its first step when started again", function()
			local w = new_world({ id = 0 })
			local seen = {}
			w.fd:ladder_start(function(n) seen[#seen + 1] = n end)
			w.clock.advance(100000)
			w.fd:ladder_start(function(n) seen[#seen + 1] = -n end)
			w.clock.advance(7000)
			assert.same({ 1, 2, -1 }, seen)
		end)

		it("survives a step that raises", function()
			local w = new_world({ id = 0 })
			local n = 0
			w.fd:ladder_start(function() n = n + 1 error("boom") end)
			w.clock.advance(200000)
			assert.is_true(n >= 2)
			assert.is_true(w.log.has("a callback failed"))
		end)
	end)

	describe("stopping", function()
		it("cancels every timer and ignores what arrives later", function()
			local w = new_world({ hosts = { [HOST] = { busy = 99 } } })
			local called = false
			w.fd:window(function() called = true end)
			w.fd:ladder_start(function() called = true end)
			w.fd:stop()
			w.clock.advance(3600000)
			assert.is_false(called)
			assert.is_false(w.fd:heard(ackn(HOST, MAC)))
		end)
	end)
end)
