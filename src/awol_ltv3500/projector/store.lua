-- The driver's persisted keys, schema 1 (docs/v1-design.md §3.11, §4.15;
-- docs/address-follow-design.md §5.1; docs/edge-cases-control4.md T1 to T9).
--
--   local s = store.new({ get = fn(key), set = fn(key, value), delete = fn(key), log = log })
--   s:load() -> { [key] = value }   every key of §3.11, read once; a malformed value is logged and
--                                    ignored, never deleted
--   s:get(key) -> value | nil        a copy of the value in memory (EC T6: never re-read)
--   s:put(key, value) -> true | false | nil, why   true written, false unchanged (nothing written),
--                                    nil refused (not a key of §3.11, or a value of the wrong shape)
--   s:delete(key) -> true | false | nil, why   the whole key, whatever it holds
--   s:schema() -> n | nil, newer     the stored schema version; newer = true when it is above 1
--   s:stop()
--
-- The DriverWorks calls come through ctx, wrapped by the driver:
--   get    = C4:PersistGetValue(key)         (API 26.5_persistence/_3-PersistGetValue.md)
--   set    = C4:PersistSetValue(key, value)  (API 26.5_persistence/_4-PersistSetValue.md)
--   delete = C4:PersistDeleteValue(key)      (API 26.5_persistence/_2-PersistDeleteValue.md)
-- PersistSetValue takes numbers, strings, booleans and tables of those; it does not remove a
-- value when given an empty one, so put(key, nil) deletes instead (same page): the known fields go, and a
-- table that also holds fields this version does not know (a newer driver's) is rewritten with those alone,
-- the key itself going only when there are none. s:delete(key) always removes the whole key.
--
-- Rules:
-- * Only the keys of §3.11 exist. Nothing else can be written, so no desired state (a last
--   command, a wanted power or input) can ever be persisted to be re-applied at start-up (AV A74,
--   EC T1, L12). The one key that carries something to do, `awol.intent` (V20's update resume),
--   is refused unless it has a kind, the time it was received and a deadline at most
--   MAX_INTENT_S after it, and a stored one that lacks them is ignored: an intent can never
--   outlive its deadline by shape.
-- * `awol.schema` is the store's own: written as 1 when absent, never rewritten or deleted when it
--   holds a higher (a newer driver's) or a malformed value (EC T4, T5). Under a newer schema the
--   keys this version knows are read and written as usual.
-- * Tolerant reads: a field of the wrong type is dropped from what get returns (the rest of the
--   value is kept), a value of the wrong type is ignored, a field this version does not know is
--   kept in the store and carried over on every put of that key, never rewritten or deleted.
-- * Strict writes: a put whose known fields are malformed is refused and logged (a bug, not data).
-- * Writes only on change (deep compare); values kept in memory, the store read once (EC T6).
-- * Never raises: a failing get, set or delete is logged.
-- * `awol.off_wait` (#124) is `{ at = <epoch> }`: a Control4 Off is waiting for the projector (power_seq.lua). A
--   marker, never a desired state: the next start deletes it and records the Off as dropped, never resumes it. It is a
--   key of its own because an older driver never touches a key it does not know, while an "off" in awol.intent would be
--   taken by one as malformed and stay there.
-- * `awol.address` (address-follow §5.1, V46) records what the driver did and what the dealer did with the
--   Network page's address, never a desired state: every field is optional, `{ ever = true,
--   pending = { address, at }, wrote = { address, from, mac, at, how, confirmed },
--   adopted = { address, mac, at, proven }, last_seen = { address, at }, follows = { epoch, ... } }`.
--   A nested record is read and written as a whole: one without its address (an adopted one without its
--   MAC too) is dropped on a read and refused on a write; a malformed optional field of it is dropped on
--   a read and refused on a write. `ever` is `true` or absent (never `false`); `follows` holds at most
--   FOLLOWS_MAX epochs. Unknown top-level fields are kept and carried over by every put, as for the other
--   keys; the nested records are the address module's to rewrite whole.
-- * `awol.renamed` (docs/projector-driver-design.md §12 H5, beta 4) records what the driver did with the three
--   renamed properties, never a desired state: one entry per pair, under `mac`, `follow` and `input_delay`,
--   `{ at = <epoch>, build = <text>, copied = <the value copied, or absent>, stale = <text, or absent> }`. An
--   entry without its `at` is dropped on a read and refused on a write, as the nested records of awol.address.
--
-- Persists nothing of its own but the schema version.

local num = require("common.num")

local M = {}

M.SCHEMA = 1
M.SCHEMA_KEY = "awol.schema"
M.KEYS = {
	"awol.schema", "awol.identity", "awol.seen", "awol.controller", "awol.intent",
	"awol.unsupported", "awol.debug_until", "awol.wake_seen", "awol.address", "awol.renamed", "awol.off_wait",
}

-- The longest an update resume may last after the command was received (seconds). V20's
-- deadlines are WAKE_WINDOW_MS plus the input window, a few minutes; this bounds a value that
-- is wrong by construction, not by tuning.
M.MAX_INTENT_S = 3600

local MAX_DEPTH = 6        -- nesting accepted in a persisted value
local EPOCH_MAX = 1e10     -- seconds; far beyond any controller clock
local HISTORY_MAX = 3      -- awol.identity's history (§3.11)
local ADDRESS_MAX = 255    -- the longest address or host name accepted in awol.address
local FOLLOWS_MAX = 100    -- awol.address's follows: the caps hold a handful (FOLLOW_MAX_PER_DAY), this bounds a bug
local RENAMED_MAX = 255    -- the longest property value awol.renamed keeps (driver.lua cuts it there)

-- Field checks: value -> cleaned value | nil (malformed) ------------------------------

local function text(max)
	return function(v)
		if type(v) == "number" then v = tostring(v) end
		if type(v) ~= "string" or #v > max then return nil end
		return v
	end
end

local function oneof(list)
	local set = {}
	for _, v in ipairs(list) do set[v] = true end
	return function(v)
		if set[v] then return v end
		return nil
	end
end

local function epoch(v)
	return num.within(v, 0, EPOCH_MAX)
end

local function count(v)
	return num.int(v, 0, nil)
end

local function binding(v)
	return num.int(v, 1, 99999)
end

-- A MAC in the form identity.lua writes: lower case, colons.
local function mac(v)
	if type(v) ~= "string" then return nil end
	v = v:lower()
	if not v:match("^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$") then return nil end
	return v
end

local function history(v)
	if type(v) ~= "table" then return nil end
	local out = {}
	for _, entry in ipairs(v) do
		if #out >= HISTORY_MAX then break end
		if type(entry) == "table" then
			local m, t = mac(entry.mac), epoch(entry["until"])
			if (entry.mac == nil or m) and t then out[#out + 1] = { mac = m, ["until"] = t } end
		end
	end
	return out
end

-- awol.address (address-follow §5.1) ----------------------------------------------------

-- A host as the Network page holds it: a dotted address or a host name, never empty.
local function host(v)
	if type(v) ~= "string" or v == "" or #v > ADDRESS_MAX or v:find("%c") then return nil end
	return v
end

local function only_true(v)
	if v == true then return true end
	return nil
end

local function boolean(v)
	if type(v) == "boolean" then return v end
	return nil
end

local ADDRESS_HOW = oneof({ "adopt", "follow", "click", "reapply" })

-- A nested record: fields = { name = check }, required = { name, ... }. Returns the cleaned record, or nil
-- when `v` is not a table or lacks a required field. Lenient (a read) drops a malformed optional field;
-- strict (a write) refuses the whole record for one.
local function record(fields, required)
	return function(v, strict)
		if type(v) ~= "table" then return nil end
		local out = {}
		for name, check in pairs(fields) do
			local raw = v[name]
			if raw ~= nil then
				local c = check(raw)
				if c == nil then
					if strict then return nil end
				else
					out[name] = c
				end
			end
		end
		for _, name in ipairs(required) do
			if out[name] == nil then return nil end
		end
		return out
	end
end

-- The epochs of the follows of the last 24 hours (the flap guard, AF11): a list of times.
local function follows(v, strict)
	if type(v) ~= "table" then return nil end
	local out = {}
	for _, e in ipairs(v) do
		local t = epoch(e)
		if t == nil then
			if strict then return nil end
		else
			out[#out + 1] = t
		end
	end
	if #out > FOLLOWS_MAX then
		if strict then return nil end
		-- a read keeps the newest: the list is in time order
		local keep = {}
		for i = #out - FOLLOWS_MAX + 1, #out do keep[#keep + 1] = out[i] end
		out = keep
	end
	return out
end

local function opset(v)
	if type(v) ~= "table" then return nil end
	local out = {}
	for op, flag in pairs(v) do
		if type(op) == "string" and flag == true then out[op] = true end
	end
	return out
end

-- Per key: kind of the value; for a table, its known fields and the required ones.
local SPECS = {
	["awol.schema"] = { kind = "number", check = function(v) return num.int(v, 1, nil) end },
	["awol.identity"] = { kind = "table", fields = {
		mac = mac, how = text(32), at = epoch, model = text(128), sver = text(128), name = text(128),
		history = history,
	} },
	["awol.seen"] = { kind = "table", fields = {
		power = oneof({ "on", "off", "unreachable" }), input = text(16), blank = oneof({ "11", "10" }), at = epoch,
	} },
	["awol.controller"] = { kind = "string", check = text(64) },
	["awol.intent"] = { kind = "table", required = { "kind", "received", "deadline" }, fields = {
		kind = oneof({ "on", "input" }), input = binding, received = epoch, deadline = epoch,
	} },
	["awol.off_wait"] = { kind = "table", required = { "at" }, fields = { at = epoch } },
	["awol.unsupported"] = { kind = "table", fields = { sver = text(128), pjlink = opset, k01 = opset } },
	["awol.debug_until"] = { kind = "number", check = epoch },
	["awol.wake_seen"] = { kind = "table", fields = { ok = count, failed = count, last_ok = epoch } },
	["awol.address"] = { kind = "table", fields = {
		ever = only_true,
		pending = record({ address = host, at = epoch }, { "address" }),
		wrote = record({ address = host, from = host, mac = mac, at = epoch, how = ADDRESS_HOW, confirmed = boolean },
			{ "address" }),
		adopted = record({ address = host, mac = mac, at = epoch, proven = boolean }, { "address", "mac" }),
		last_seen = record({ address = host, at = epoch }, { "address" }),
		follows = follows,
	} },
}

-- awol.renamed's entry for one pair of renamed properties (§12 H5).
local RENAMED_ENTRY = record({ at = epoch, build = text(64), copied = text(RENAMED_MAX), stale = text(RENAMED_MAX) },
	{ "at" })
SPECS["awol.renamed"] = { kind = "table", fields = {
	mac = RENAMED_ENTRY, follow = RENAMED_ENTRY, input_delay = RENAMED_ENTRY,
} }

local function is_key(key)
	return type(key) == "string" and SPECS[key] ~= nil
end

-- Plain data only (what PersistSetValue takes), no cycles, bounded depth.
local function plain(v, depth)
	local t = type(v)
	if t == "string" or t == "boolean" then return true end
	if t == "number" then return num.finite(v) ~= nil end
	if t ~= "table" or depth > MAX_DEPTH then return false end
	for k, x in pairs(v) do
		local kt = type(k)
		if (kt ~= "string" and kt ~= "number") or not plain(x, depth + 1) then return false end
	end
	return true
end

local function copy(v, depth)
	depth = depth or 0
	if type(v) ~= "table" or depth > MAX_DEPTH then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = copy(x, depth + 1) end
	return out
end

local function equal(a, b, depth)
	depth = depth or 0
	if type(a) ~= "table" or type(b) ~= "table" then return a == b end
	if depth > MAX_DEPTH then return false end
	for k, x in pairs(a) do
		if not equal(x, b[k], depth + 1) then return false end
	end
	for k in pairs(b) do
		if a[k] == nil then return false end
	end
	return true
end

-- value -> cleaned value (known fields only) | nil, why. Lenient (a read) drops a malformed
-- field; strict (a write) refuses the whole value for one.
local function validate(key, value, strict)
	local spec = SPECS[key]
	if spec.kind ~= "table" then
		local v = (type(value) == spec.kind or (spec.kind == "number" and type(value) == "string"))
			and spec.check(value) or nil
		if v == nil then return nil, "not a valid " .. spec.kind end
		return v
	end
	if type(value) ~= "table" then return nil, "not a table" end
	local out, bad = {}, nil
	for field, check in pairs(spec.fields) do
		local raw = value[field]
		if raw ~= nil then
			local v = check(raw, strict)
			if v == nil then
				bad = bad or field
			else
				out[field] = v
			end
		end
	end
	if bad and strict then return nil, "field " .. bad .. " is malformed" end
	for _, field in ipairs(spec.required or {}) do
		if out[field] == nil then return nil, "field " .. field .. " is missing or malformed" end
	end
	if key == "awol.intent" then
		if out.deadline < out.received or out.deadline - out.received > M.MAX_INTENT_S then
			return nil, "deadline out of range"
		end
		if out.kind == "input" and out.input == nil then return nil, "an input intent without an input" end
	end
	return out, bad and ("field " .. bad .. " ignored") or nil
end

-- The store -----------------------------------------------------------------------------

local S = {}
S.__index = S

function M.new(ctx)
	assert(type(ctx) == "table" and type(ctx.get) == "function" and type(ctx.set) == "function"
		and type(ctx.delete) == "function", "store.new: ctx needs get, set and delete")
	return setmetatable({
		ctx = ctx,
		log = ctx.log or require("common.log"),
		raw = {},       -- key -> the value as stored (unknown fields included)
		clean = {},     -- key -> the value as get returns it (known fields only)
		loaded = false,
		stopped = false,
	}, S)
end

function S:call(what, ...)
	local ok, result = pcall(self.ctx[what], ...)
	if not ok then
		self.log.warn("store: %s %s failed: %s", what, tostring((...)), tostring(result))
		return false
	end
	return true, result
end

function S:load()
	if self.loaded then return copy(self.clean) end
	self.loaded = true
	for _, key in ipairs(M.KEYS) do
		local ok, value = self:call("get", key)
		if ok and value ~= nil then
			self.raw[key] = value
			local clean, why = validate(key, value, false)
			if clean == nil then
				self.log.warn("store: %s ignored (%s); left as stored", key, why)
			else
				if why then self.log.warn("store: %s: %s", key, why) end
				self.clean[key] = clean
			end
		end
	end
	local schema = self.clean[M.SCHEMA_KEY]
	if self.raw[M.SCHEMA_KEY] == nil then
		if self:call("set", M.SCHEMA_KEY, M.SCHEMA) then
			self.raw[M.SCHEMA_KEY], self.clean[M.SCHEMA_KEY] = M.SCHEMA, M.SCHEMA
		end
	elseif schema and schema > M.SCHEMA then
		self.log.info("store: schema %d is a newer driver's: reading the keys of schema %d, keeping the rest",
			schema, M.SCHEMA)
	end
	return copy(self.clean)
end

function S:schema()
	if not self.loaded then self:load() end
	local v = self.clean[M.SCHEMA_KEY]
	return v, (v ~= nil and v > M.SCHEMA) or false
end

function S:get(key)
	if not self.loaded then self:load() end
	return copy(self.clean[key])
end

function S:put(key, value)
	if not self.loaded then self:load() end
	if self.stopped then return nil, "stopped" end
	if not is_key(key) then
		self.log.warn("store: refused a write of %s: not a key of schema %d", tostring(key), M.SCHEMA)
		return nil, "unknown key"
	end
	if key == M.SCHEMA_KEY then return nil, "the schema version is the store's own" end
	if value == nil then return self:clear(key) end
	if not plain(value, 0) then
		self.log.warn("store: refused a write of %s: not plain data", key)
		return nil, "not plain data"
	end
	local clean, why = validate(key, value, true)
	if clean == nil then
		self.log.warn("store: refused a write of %s: %s", key, why)
		return nil, why
	end
	local merged = copy(value)
	local old = self.raw[key]
	if type(merged) == "table" and type(old) == "table" then
		local known = SPECS[key].fields
		for field, x in pairs(old) do
			if merged[field] == nil and known[field] == nil then merged[field] = copy(x) end
		end
	end
	if equal(merged, old) then return false end
	if not self:call("set", key, merged) then return nil, "write failed" end
	self.raw[key], self.clean[key] = merged, clean
	return true
end

-- put(key, nil): the known fields go. A table that holds fields this version does not know keeps them (a
-- newer driver's data survives an older driver emptying the record; the same rule as every other put); get then
-- answers what a restart would read of them, an empty record for a key whose fields are all optional. Anything
-- else is deleted.
function S:clear(key)
	local old = self.raw[key]
	local known = SPECS[key].fields
	if known ~= nil and type(old) == "table" then
		local rest = {}
		for field, x in pairs(old) do
			if known[field] == nil then rest[field] = copy(x) end
		end
		if next(rest) ~= nil then
			if equal(rest, old) then return false end
			if not self:call("set", key, rest) then return nil, "write failed" end
			self.raw[key], self.clean[key] = rest, (validate(key, rest, false))
			return true
		end
	end
	return self:delete(key)
end

function S:delete(key)
	if not self.loaded then self:load() end
	if self.stopped then return nil, "stopped" end
	if not is_key(key) or key == M.SCHEMA_KEY then
		self.log.warn("store: refused to delete %s", tostring(key))
		return nil, "not deletable"
	end
	if self.raw[key] == nil then return false end
	if not self:call("delete", key) then return nil, "delete failed" end
	self.raw[key], self.clean[key] = nil, nil
	return true
end

-- Nothing to cancel; later writes are dropped, so a stale instance cannot overwrite a newer
-- one's values (EC T2). Reads keep working.
function S:stop()
	self.stopped = true
end

M.validate = validate

return M
