-- projector/store.lua (docs/v1-design.md §3.11, §4.15, V26; docs/edge-cases-control4.md T1 to T9):
-- schema 1, tolerant reads, strict writes, writes only on change, values in memory, and no key
-- that could hold a desired state to re-apply at start-up.
local store = require("projector.store")
local fake = require("helpers.fake_c4")

local MAC = "00:00:5e:00:53:01"

-- A captured logger with common.log's functions.
local function new_log()
	local log = { lines = {} }
	for _, level in ipairs({ "error", "warn", "info", "debug" }) do
		log[level] = function(fmt, ...)
			local ok, msg = pcall(string.format, fmt, ...)
			log.lines[#log.lines + 1] = level .. ": " .. (ok and msg or tostring(fmt))
		end
	end
	function log.has(pattern)
		for _, line in ipairs(log.lines) do
			if line:find(pattern) then return true end
		end
		return false
	end
	return log
end

-- The persistence calls as a spec double: a database and a record of every call.
local function new_db(initial)
	local db = { values = {}, calls = {} }
	for k, v in pairs(initial or {}) do db.values[k] = v end
	db.ctx = {
		get = function(key)
			db.calls[#db.calls + 1] = { "get", key }
			return db.values[key]
		end,
		set = function(key, value)
			db.calls[#db.calls + 1] = { "set", key, value }
			db.values[key] = value
		end,
		delete = function(key)
			db.calls[#db.calls + 1] = { "delete", key }
			db.values[key] = nil
		end,
	}
	function db.count(op, key)
		local n = 0
		for _, c in ipairs(db.calls) do
			if c[1] == op and (key == nil or c[2] == key) then n = n + 1 end
		end
		return n
	end
	return db
end

local function new_store(initial)
	local db, log = new_db(initial), new_log()
	db.ctx.log = log
	return store.new(db.ctx), db, log
end

local IDENTITY = {
	mac = MAC, how = "arp", at = 1764720000, model = "LTV-3500Pro", sver = "V1.00.1A.20250506", name = "AWOL",
	history = { { ["until"] = 1764720000 } },
}

describe("projector.store", function()
	it("writes schema 1 on a fresh store and reads every key of §3.11 once", function()
		local s, db = new_store()
		local values = s:load()
		assert.equal(1, values["awol.schema"])
		assert.equal(1, db.values["awol.schema"])
		for _, key in ipairs(store.KEYS) do
			assert.equal(1, db.count("get", key), key)
		end
		s:load()
		s:get("awol.identity")
		assert.equal(#store.KEYS, db.count("get"), "read once, at start (EC T6)")
		assert.same({ 1, false }, { s:schema() })
	end)

	it("round-trips every key of §3.11 in the shape the modules write it", function()
		local values = {
			["awol.identity"] = IDENTITY,
			["awol.seen"] = { power = "unreachable", input = "34", blank = "11", at = 1764720000 },
			["awol.controller"] = "10.0.2.10",
			["awol.intent"] = { kind = "on", input = 1001, received = 1764720000, deadline = 1764720180 },
			["awol.unsupported"] = { sver = "V1.00.1A.20250506", pjlink = { blank_read = true }, k01 = {} },
			["awol.debug_until"] = 1764748800,
			["awol.wake_seen"] = { ok = 3, failed = 1, last_ok = 1764720000 },
		}
		local s, db = new_store()
		for key, value in pairs(values) do assert.is_true(s:put(key, value), key) end
		local again = store.new(db.ctx):load()
		for key, value in pairs(values) do assert.same(value, again[key], key) end
		assert.equal(1, again["awol.schema"])
	end)

	it("reads an unknown higher schema for the keys it knows and never rewrites or deletes it", function()
		local s, db, log = new_store({
			["awol.schema"] = 2,
			["awol.identity"] = { mac = MAC, how = "arp", at = 5, colour = "blue" },
			["awol.newer_key"] = { anything = true },
		})
		local values = s:load()
		assert.same({ 2, true }, { s:schema() })
		assert.equal(MAC, values["awol.identity"].mac)
		assert.is_true(log.has("schema 2 is a newer driver's"))
		assert.equal(0, db.count("set", "awol.schema"))
		assert.is_nil(s:put("awol.schema", 1))
		assert.is_nil(s:delete("awol.schema"))
		assert.is_nil(s:delete("awol.newer_key"), "a key this version does not know is never deleted")
		assert.is_true(s:put("awol.identity", { mac = MAC, how = "accepted", at = 9 }))
		assert.equal(2, db.values["awol.schema"])
		assert.same({ mac = MAC, how = "accepted", at = 9, colour = "blue" }, db.values["awol.identity"])
		assert.same({ anything = true }, db.values["awol.newer_key"])
		assert.equal(0, db.count("delete"))
	end)

	it("tolerates missing fields: a value with only some of its fields loads", function()
		local s = new_store({
			["awol.schema"] = 1,
			["awol.identity"] = { mac = MAC },
			["awol.seen"] = { power = "off" },
			["awol.wake_seen"] = {},
		})
		local values = s:load()
		assert.same({ mac = MAC }, values["awol.identity"])
		assert.same({ power = "off" }, values["awol.seen"])
		assert.same({}, values["awol.wake_seen"])
	end)

	it("tolerates extra fields: get leaves them out, the store keeps them and every put carries them over", function()
		local s, db = new_store({
			["awol.schema"] = 1,
			["awol.seen"] = { power = "on", input = "31", at = 100, laser_hours = 812 },
		})
		assert.same({ power = "on", input = "31", at = 100 }, s:get("awol.seen"))
		assert.is_false(s:put("awol.seen", { power = "on", input = "31", at = 100 }), "unchanged: nothing written")
		assert.is_true(s:put("awol.seen", { power = "off", input = "31", at = 200 }))
		assert.same({ power = "off", input = "31", at = 200, laser_hours = 812 }, db.values["awol.seen"])
	end)

	it("logs and ignores a malformed value, never deletes it, and never raises", function()
		local s, db, log
		assert.has_no.errors(function()
			s, db, log = new_store({
				["awol.schema"] = "one",
				["awol.identity"] = "garbage",
				["awol.seen"] = 42,
				["awol.controller"] = { "10.0.2.10" },
				["awol.intent"] = { kind = "on" },
				["awol.unsupported"] = true,
				["awol.debug_until"] = "soon",
				["awol.wake_seen"] = { ok = -1, failed = "many", last_ok = 0 / 0 },
			})
			s:load()
		end)
		for _, key in ipairs({ "awol.schema", "awol.identity", "awol.seen", "awol.controller", "awol.intent",
			"awol.unsupported", "awol.debug_until" }) do
			assert.is_nil(s:get(key), key)
			assert.is_true(log.has(key .. " ignored"), key)
		end
		assert.same({}, s:get("awol.wake_seen"), "each malformed field dropped, the value kept")
		assert.equal(0, db.count("delete"))
		assert.equal(0, db.count("set"), "a malformed schema is not rewritten either")
		assert.equal("garbage", db.values["awol.identity"])
	end)

	it("drops a malformed field and keeps the rest of the value", function()
		local s = new_store({
			["awol.schema"] = 1,
			["awol.identity"] = {
				mac = "not a mac", how = "arp", at = 7, model = { "x" },
				history = { { mac = "00:00:5E:00:53:02", ["until"] = 3 }, { mac = "bad", ["until"] = 4 }, "junk" },
			},
		})
		assert.same({ how = "arp", at = 7, history = { { mac = "00:00:5e:00:53:02", ["until"] = 3 } } },
			s:get("awol.identity"))
	end)

	it("never holds a desired state that would be re-applied at start-up", function()
		local s, db = new_store({
			["awol.schema"] = 1,
			["awol.intent"] = { kind = "on", received = 1000 },                           -- no deadline
			["awol.desired"] = { power = "on" },
		})
		local values = s:load()
		assert.is_nil(values["awol.intent"], "an intent without a deadline is ignored: it cannot be resumed")
		assert.is_nil(values["awol.desired"], "only the keys of §3.11 are read")
		for _, key in ipairs({ "awol.desired", "awol.last_command", "awol.power", "awol.input" }) do
			assert.is_nil(s:put(key, { power = "on" }), key)
		end
		assert.is_nil(s:put("awol.intent", { kind = "on", received = 1000 }), "no deadline")
		assert.is_nil(s:put("awol.intent", { kind = "on", received = 1000, deadline = 1000 + store.MAX_INTENT_S + 1 }),
			"a deadline beyond the bound")
		assert.is_nil(s:put("awol.intent", { kind = "on", received = 1000, deadline = 999 }), "a deadline before it")
		assert.is_nil(s:put("awol.intent", { kind = "input", received = 1000, deadline = 1180 }), "an input intent needs one")
		assert.is_nil(s:put("awol.intent", { kind = "standby", received = 1000, deadline = 1180 }))
		assert.equal(0, db.count("set", "awol.intent"))
		assert.is_true(s:put("awol.intent", { kind = "input", input = 1000, received = 1000, deadline = 1180 }))
		assert.is_nil(s:put("awol.seen", { power = "waking" }), "awol.seen holds an observed state only")
		assert.is_nil(s:put("awol.seen", { power = "on", blank = "on" }))
	end)

	it("writes only on change and keeps values in memory, away from the caller's tables", function()
		local s, db = new_store()
		local value = { mac = MAC, how = "arp", at = 1, history = {} }
		assert.is_true(s:put("awol.identity", value))
		value.mac = "00:00:5e:00:53:02"
		assert.equal(MAC, s:get("awol.identity").mac, "the caller's table is not the store's")
		local got = s:get("awol.identity")
		got.how = "changed by the caller"
		assert.equal("arp", s:get("awol.identity").how)
		assert.is_false(s:put("awol.identity", { mac = MAC, how = "arp", at = 1, history = {} }))
		assert.is_false(s:put("awol.controller", nil), "deleting an absent key writes nothing")
		assert.is_true(s:put("awol.controller", "10.0.2.10"))
		assert.is_false(s:put("awol.controller", "10.0.2.10"))
		assert.is_true(s:put("awol.debug_until", 1764748800))
		assert.equal(1, db.count("set", "awol.identity"))
		assert.equal(1, db.count("set", "awol.controller"))
		assert.equal("10.0.2.10", s:get("awol.controller"))
		assert.equal(#store.KEYS, db.count("get"), "never read again after a write (EC T6)")
	end)

	it("deletes with put(nil) or delete, once, and refuses the schema", function()
		local s, db = new_store({ ["awol.schema"] = 1, ["awol.intent"] = { kind = "on", received = 1, deadline = 181 } })
		assert.is_true(s:put("awol.intent", nil))
		assert.is_false(s:delete("awol.intent"))
		assert.is_nil(s:get("awol.intent"))
		assert.equal(1, db.count("delete", "awol.intent"))
		assert.is_nil(s:delete("awol.schema"))
		assert.is_nil(s:put("awol.schema", 1))
		assert.equal(1, db.values["awol.schema"])
	end)

	it("refuses a write whose known fields are malformed, or that is not plain data", function()
		local s, db, log = new_store()
		assert.is_nil(s:put("awol.identity", { mac = "00:00:5e:00:53" }))
		assert.is_nil(s:put("awol.wake_seen", { ok = "two" }))
		assert.is_nil(s:put("awol.debug_until", 0 / 0))
		assert.is_nil(s:put("awol.unsupported", { sver = "x", pjlink = { input_read = print } }))
		assert.is_nil(s:put("awol.identity", { mac = MAC, how = "arp", at = math.huge }))
		assert.equal(1, db.count("set"), "the schema only")
		assert.is_true(log.has("refused a write of awol.identity"))
	end)

	it("logs a failing get, set or delete and never raises", function()
		local log = new_log()
		local ctx = {
			log = log,
			get = function(key)
				if key == "awol.debug_until" then return 1764748800 end
				error("database gone")
			end,
			set = function() error("database gone") end,
			delete = function() error("database gone") end,
		}
		local s = store.new(ctx)
		assert.has_no.errors(function()
			assert.same({ ["awol.debug_until"] = 1764748800 }, s:load())
			assert.is_nil(s:put("awol.controller", "10.0.2.10"))
			assert.is_nil(s:get("awol.controller"))
			assert.is_nil(s:delete("awol.debug_until"))
		end)
		assert.equal(1764748800, s:get("awol.debug_until"), "a failed delete keeps the value")
		assert.is_true(log.has("get awol.identity failed"))
		assert.is_true(log.has("set awol.controller failed"))
		assert.is_true(log.has("delete awol.debug_until failed"))
	end)

	it("drops writes after stop and keeps answering reads", function()
		local s, db = new_store()
		assert.is_true(s:put("awol.controller", "10.0.2.10"))
		s:stop()
		assert.is_nil(s:put("awol.controller", "10.0.2.170"))
		assert.is_nil(s:delete("awol.controller"))
		assert.equal("10.0.2.10", s:get("awol.controller"))
		assert.equal("10.0.2.10", db.values["awol.controller"])
	end)

	it("persists through the controller's Persist calls (API 26.5_persistence) in the fake runtime", function()
		local c4 = fake.install_c4()
		c4.persist["awol.seen"] = { power = "on", input = "31", at = 10 }
		local s = store.new({
			get = function(key) return C4:PersistGetValue(key) end,
			set = function(key, value) C4:PersistSetValue(key, value) end,
			delete = function(key) C4:PersistDeleteValue(key) end,
			log = new_log(),
		})
		assert.same({ power = "on", input = "31", at = 10 }, s:load()["awol.seen"])
		assert.is_true(s:put("awol.controller", "10.0.2.10"))
		assert.is_true(s:delete("awol.seen"))
		assert.equal(1, c4.persist["awol.schema"])
		assert.equal("10.0.2.10", c4.persist["awol.controller"])
		assert.is_nil(c4.persist["awol.seen"])
		assert.same({ { "awol.seen" } }, c4.calls_to("PersistDeleteValue"))
		assert.equal(#store.KEYS, #c4.calls_to("PersistGetValue"))
	end)
end)
