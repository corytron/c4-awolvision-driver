-- The family of this driver's packages: every device of the AWOL LTV-3500 Pro driver in the project, whichever
-- package created it, what Director says of their addresses, and the check that this device's proxy is the one
-- this package drives (docs/projector-driver-design.md L1 to L4; docs/research/10-projector-migration-edge-cases.md
-- R1 to R4, PX8, PX12, PX17, PX27).
--
-- Two packages make one driver: awol_ltv3500.c4z, the projector-proxy package of 2.0 on, and awol_projector.c4z,
-- the tv-proxy package of 1.0 (build 40), whose devices stay in projects until they are deleted. During the cutover
-- (the contract's section 7) both exist at once, and each must see the other: the sibling lookup of the address
-- feature (address-follow AF3, AF5 (b)), the hub's siblings, UDP 4352 and the Attention item of two devices on one
-- projector all ask this module, never C4:GetDevices with this device's own file name alone.
--
--   local fm = family.new(ctx)
--   -- ctx: log, now, config,
--   --   file = fn() -> name | nil           C4:GetDriverFileName() (API 22_miscellaneous/_13.5-GetDriverFileName.md,
--   --                                       from 3.3.0: "the filename (i.e., .c4i, .c4z)")
--   --   get_devices = fn(filter) -> t | nil   C4:GetDevices(filter) (API 22_miscellaneous/_9-GetDevices.md:
--   --                                       C4iNames is a comma-delimited list of .c4i or .c4z names; the answer is
--   --                                       keyed by device id, each entry with driverFileName, deviceName, roomId,
--   --                                       roomName and, for a protocol driver with proxies, a proxies sub-table
--   --                                       keyed by proxy id)
--   --   bindings = fn(id) -> t | nil        C4:GetBindingsByDevice(id) (API 32_serial_network_device/
--   --                                       _2.5-GetBindingsByDevice.md, from 3.0.0: "for devices with a protocol and
--   --                                       one or more proxy devices, the device id should be that of the proxy";
--   --                                       its example answers networkbindingid, addr and deviceid)
--   --   network_bindings = fn(id) -> t | nil   C4:GetNetworkBindingsByDevice(id) (API 32_serial_network_device/
--   --                                       _10-GetNetworkBindingsByDevice.md, from 3.0.0: the same usage note on
--   --                                       the proxy's id; its example lists bindings with bindingid, class, name
--   --                                       and deviceid, and no addr): the second source of another device's
--   --                                       address, asked only when the first carries none
--   --   config_info = fn(tag) -> xml | nil  C4:GetDriverConfigInfo(tag) (API 22_miscellaneous/
--   --                                       _13-GetDriverConfigInfo.md: the inner XML of a root-level tag; never
--   --                                       during OnDriverInit)
--   --   my_id = fn() -> id                  C4:GetDeviceID()
--   fm:names() -> "awol_ltv3500.c4z,awol_projector.c4z" | nil   the C4iNames filter, in the own file's form
--   fm:devices() -> { [id] = entry } | nil  the family's devices, this one included, also when this package was
--                                           installed under a file name of its own (nil: unknown, never "alone")
--   fm:others() -> { { id, file, name, room, address, known }, ... } | nil   the other devices of the family, by
--                                           id; address is the one Director reports on their Network page (6001),
--                                           known whether a lookup answered for that page; nil when the lookup is
--                                           unknown
--   fm:yield_to(address) -> id | nil        L2 (a): a device with no address leaves UDP 4352 to the first family
--                                           device that has one; nil while this device has an address or none is
--                                           known
--   fm:also(address, mac, claims) -> list   L4: the family devices on this device's address (the only match for a
--                                           1.0 device, which answers no hub message), or, only while the hub is on
--                                           (config.SHARE_UDP), a 2.0 device on its MAC as the hub's sibling round
--                                           (`claims`, AWOL_IAM tables) reports it: { id, package, room, name, how =
--                                           "address" | "mac" }, by id; the others are looked up again at most every
--                                           SYNC_MS (fm:forget() drops the lookup)
--   fm:proxy_check() -> { ok, proxy, declared, device, file, package, way_back }   L3, at late init: the proxy
--                                           this package declares (GetDriverConfigInfo("proxies"), as
--                                           tools/probes/awol_probe_tv's proxy_kind() reads it) and the proxy device
--                                           Director lists for this device (the proxies sub-table of GetDevices); ok
--                                           false only when either names another family package's proxy, so a
--                                           spelling nobody knows never stops the driver. file is the name this
--                                           package runs under (for the log), package its identity (family.IDENTITY,
--                                           whatever the file is called), way_back the package and release that
--                                           drive the proxy found
--   family.base(name) -> "awol_ltv3500"     a file name without .c4z or .c4i, lower case
--
-- Read only: nothing here binds, unbinds, renames, adds or changes another device (the contract's L7, R8).
-- Persists nothing; logs ids and file names, never an address of another device at more than debug.

local M = {}

-- One constant for both packages (L1): the 2.0 projector package first, then 1.0's tv package.
M.FILES = { "awol_ltv3500", "awol_projector" }
-- This package's permanent identity (the contract's O3), whatever file name it was installed under, and 1.0's.
M.IDENTITY = M.FILES[1]
M.V1 = M.FILES[2]
-- The proxy this package drives, and the proxy each package of the family declares.
M.PROXY = "projector"
M.PROXY_OF = { awol_ltv3500 = "projector", awol_projector = "tv" }
-- The way back for a device created with another family package's proxy (L3): the package that declares it, and
-- the GitHub release that carries it (O2: 1.0 is the tv package's last release).
M.PACKAGE_OF = { tv = "awol_projector.c4z" }
M.RELEASE_OF = { tv = "v1.0" }

local NET_BINDING = 6001

function M.base(name)
	if type(name) ~= "string" then return nil end
	local base = name:match("^%s*(.-)%s*$"):lower():gsub("%.c4[iz]$", "")
	return base ~= "" and base or nil
end

local IN_FAMILY = {}
for _, file in ipairs(M.FILES) do IN_FAMILY[file] = true end

function M.in_family(name)
	local base = M.base(name)
	return base ~= nil and IN_FAMILY[base] == true
end

local F = {}
F.__index = F

function M.new(ctx)
	assert(type(ctx) == "table", "family.new: a ctx")
	return setmetatable({ ctx = ctx, log = ctx.log or require("common.log"), config = ctx.config or {}, cache = nil,
		no_addr_logged = {} }, F)
end

function F:call(name, ...)
	local fn = self.ctx[name]
	if type(fn) ~= "function" then return false end
	local ok, a = pcall(fn, ...)
	if not ok then
		self.log.debug("family: %s failed: %s", name, tostring(a))
		return false
	end
	return true, a
end

function F:my_id()
	local _, id = self:call("my_id")
	return id
end

function F:now()
	local _, ms = self:call("now")
	return tonumber(ms) or 0
end

-- The own file name as Director answers it, or nil.
function F:file()
	local ok, file = self:call("file")
	if not ok or type(file) ~= "string" or file == "" then return nil end
	return file
end

-- L1: the C4iNames filter. The own file comes first, as Director spelled it; every other package of the family
-- follows in the same form (.c4z, .c4i or bare), and a bare own name adds the .c4z forms the page documents.
function F:names()
	local own = self:file()
	if own == nil then return nil end
	local suffix = own:match("(%.[Cc]4[ZzIi])%s*$") or ""
	local out, seen = { own }, { [own:lower()] = true }
	local function add(name)
		if not seen[name:lower()] then
			seen[name:lower()] = true
			out[#out + 1] = name
		end
	end
	for _, base in ipairs(M.FILES) do
		add(base .. suffix)
		if suffix == "" then add(base .. ".c4z") end
	end
	return table.concat(out, ",")
end

-- L1: the family's devices, keyed by id as GetDevices answers. An entry that names a file outside the family is left
-- out (the page says an empty filter lists every device, so an answer may hold more than was asked), unless it is
-- this package's own file: a dealer may install it under another name, which names() asks for first, and the
-- device's own entry must stay in (others() reads an answer without it as unknown). One that names no file is kept,
-- since it cannot be shown to be another driver's. nil when the lookup failed or answered no table: unknown, never
-- "alone" (address-follow AF3).
function F:devices()
	local names = self:names()
	if names == nil then return nil end
	local ok, list = self:call("get_devices", { C4iNames = names })
	if not ok or type(list) ~= "table" then return nil end
	local own = M.base(self:file())
	local out = {}
	for id, entry in pairs(list) do
		local file = type(entry) == "table" and entry.driverFileName or nil
		if file == nil or M.in_family(file) or (own ~= nil and M.base(file) == own) then
			out[id] = entry
		end
	end
	return out
end

-- The ids of one entry's proxies, sorted: GetBindingsByDevice wants the proxy's id for a protocol driver.
local function proxy_ids(entry)
	local ids = {}
	if type(entry) == "table" and type(entry.proxies) == "table" then
		for pid in pairs(entry.proxies) do
			if tonumber(pid) then ids[#ids + 1] = tonumber(pid) end
		end
	end
	table.sort(ids)
	return ids
end

local function same_id(a, b)
	return a ~= nil and b ~= nil and tostring(tonumber(a) or a) == tostring(tonumber(b) or b)
end

-- One binding table of a bindings answer: (address | nil, page) where page says it is the Network page's binding
-- (6001 by networkbindingid or bindingid, or one that names no id), carries an addr field ("" a page with none) and
-- Director says it is the asked device's (`deviceid`, when it carries one, among `ids`, never this device's own). A
-- binding with no addr field says nothing of the page.
local function binding_addr(b, ids, mine)
	if type(b) ~= "table" then return nil, false end
	local bid = tonumber(b.networkbindingid or b.bindingid)
	if bid ~= nil and bid ~= NET_BINDING then return nil, false end
	if b.addr == nil and b.address == nil then return nil, false end
	if b.deviceid ~= nil then
		for _, id in ipairs(mine) do
			if same_id(b.deviceid, id) then return nil, false end   -- this device's own binding, never the sibling's
		end
		local listed = false
		for _, id in ipairs(ids) do
			if same_id(b.deviceid, id) then listed = true end
		end
		if not listed then return nil, false end
	end
	local a = b.addr or b.address
	if type(a) == "string" and a:match("%S") then return (a:match("^%s*(.-)%s*$")), true end
	return nil, true
end

-- One whole answer: the binding at its top (GetBindingsByDevice's example), else each binding it lists (the
-- list and keyed shapes, and GetNetworkBindingsByDevice's example). -> address | nil, page (a 6001 binding seen).
local function answer_addr(answer, ids, mine)
	local a, page = binding_addr(answer, ids, mine)
	if a then return a, true end
	for _, b in pairs(answer) do
		local ba, bp = binding_addr(b, ids, mine)
		if ba then return ba, true end
		page = page or bp
	end
	return nil, page
end

-- The keys whose text the shape below shows: the binding's kind and state, never an address, a MAC or a name a
-- dealer typed.
local SHOWN = { class = true, type = true, status = true, ssdptype = true, addresstype = true, provider = true,
	isbound = true }
local SHAPE_MAX = 900

-- The keys the shape below prints as they are (#52 item 6): the field names of the two calls' documented answers
-- (API 32_serial_network_device/_2.5-GetBindingsByDevice.md: networkbindingid, addr, uuid, status, ssdptype,
-- deviceid, addresstype; _10-GetNetworkBindingsByDevice.md: deviceid, type, autobind, class, rank, bindingid,
-- binding_info, flags, isbound, name, provider), whatever their case. A word that is not one of them may be a room's,
-- a device's or a project's name, so it is never printed.
local KEYS = {}
for key in ([[networkbindingid addr uuid status ssdptype deviceid addresstype type autobind class rank bindingid
	binding_info flags isbound name provider]]):gmatch("%S+") do
	KEYS[key] = true
end

-- A key of the shape below as it is only when it is a whole number of at most 9 digits (a list's index, a binding's
-- or a device's id) or one of KEYS; any other number as <key:number>, any other key as <key:len N>, so no address,
-- MAC or typed name can reach the log through a key either.
local function key_text(k)
	if type(k) == "number" then
		if k == math.floor(k) and k >= 0 and k <= 999999999 then return string.format("%d", k) end
		return "<key:number>"
	end
	local s = tostring(k)
	if type(k) == "string" and KEYS[s:lower()] then return s end
	return "<key:len " .. #s .. ">"
end

-- The raw shape of one answer, for the log (beta 2's E4, docs/projector-driver-design.md §10; K8, PQ4): its keys and
-- what each holds, nested three levels; a key by key_text; a number or a boolean as itself, a string as its length
-- (the addr field included, so no address is ever logged), "" as "", and the text of the SHOWN keys up to 24
-- characters.
local function shape(v, depth, key)
	local t = type(v)
	if t == "string" then
		if v == "" then return '""' end
		if key ~= nil and SHOWN[tostring(key):lower()] and #v <= 24 and not v:find("[^%w _%-]") then
			return '"' .. v .. '"'
		end
		return "string(" .. #v .. ")"
	elseif t == "number" or t == "boolean" then
		return tostring(v)
	elseif t ~= "table" then
		return t
	elseif depth >= 3 then
		return "{...}"
	end
	local keys = {}
	for k in pairs(v) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	local parts = {}
	for i, k in ipairs(keys) do
		if i > 16 then
			parts[#parts + 1] = "..."
			break
		end
		parts[#parts + 1] = key_text(k) .. "=" .. shape(v[k], depth + 1, k)
	end
	return "{" .. table.concat(parts, ", ") .. "}"
end
M.shape = function(v) return shape(v, 0) end

-- The address on another device's Network page: GetBindingsByDevice first, then, when no answer carries one,
-- GetNetworkBindingsByDevice; each asked for the device's proxies' ids first (both pages' usage note), then its own
-- id. -> address | nil, known: a GetBindingsByDevice answer was a table (its example is the Network page itself), or
-- a GetNetworkBindingsByDevice answer listed the 6001 binding with an addr field (its example lists bindings with
-- none, which says nothing of the page). Beta 2 (E4): the house's cutover found that neither carries a 1.0 device's
-- address as read here (#48.3), so no text depends on this read; the calls are still made, and the raw shape of
-- every answer is logged once per device and family object (each late init builds one), at info, the first time an
-- info line is shown (Debug Mode On), so the house log answers K8 and PQ4. When neither carries an address for 6001,
-- that is said in the same line.
function F:address_of(id, entry)
	local tries = proxy_ids(entry)
	tries[#tries + 1] = tonumber(id) or id
	local ids = { tonumber(id) or id }
	for _, pid in ipairs(proxy_ids(entry)) do ids[#ids + 1] = pid end
	local mine = { self:my_id() }
	local known, seen = false, false
	local key = tostring(ids[1])
	-- once it is shown: while Debug Mode is Off an info line goes nowhere, and the line waits for the next lookup
	local shown = type(self.log.enabled) ~= "function" or self.log.enabled("info")
	local shapes = (shown and not self.no_addr_logged[key]) and {} or nil
	local found = nil
	for _, source in ipairs({ "bindings", "network_bindings" }) do
		for _, try in ipairs(tries) do
			if found then break end
			local ok, answer = self:call(source, try)
			if shapes then
				shapes[#shapes + 1] = (source == "bindings" and "GetBindingsByDevice(" or "GetNetworkBindingsByDevice(")
					.. tostring(try) .. ") " .. (ok and shape(answer, 0) or "failed")
			end
			if ok and type(answer) == "table" then
				local a, page = answer_addr(answer, ids, mine)
				if a then found = a end
				known = known or source == "bindings" or page
				seen = seen or page
			end
		end
	end
	if shapes then
		self.no_addr_logged[key] = true
		local text = table.concat(shapes, "; ")
		if #text > SHAPE_MAX then text = text:sub(1, SHAPE_MAX) .. "..." end
		self.log.info("family: device %s: %s (K8, PQ4): %s", key, found and "its Network binding (6001) carries an "
			.. "address" or ("neither GetBindingsByDevice nor GetNetworkBindingsByDevice carries an address for its "
			.. "Network binding (6001), so it counts as having none; "
			.. (seen and "the binding is listed with an empty address" or "no answer gives that binding an address")), text)
	end
	if found then return found, true end
	return nil, known
end

-- The other devices of the family, by id, with their addresses. nil when the lookup is unknown, or lacks this
-- device's own id (AF3: a partial answer is no answer).
function F:others()
	local devs = self:devices()
	if devs == nil then return nil end
	local me = self:my_id()
	local found_me = false
	local out = {}
	for id, entry in pairs(devs) do
		if same_id(id, me) then
			found_me = true
		elseif tonumber(id) then
			local address, known = self:address_of(id, entry)
			out[#out + 1] = { id = tonumber(id), file = type(entry) == "table" and entry.driverFileName or nil,
				name = type(entry) == "table" and entry.deviceName or nil,
				room = type(entry) == "table" and entry.roomName or nil, address = address, known = known }
		end
	end
	if not found_me then return nil end
	table.sort(out, function(a, b) return a.id < b.id end)
	return out
end

-- L2 (a): while this device has no address, the first family device that has one keeps UDP 4352 to itself. nil when
-- this device has an address, when no other device of the family has one, or when the lookup is unknown (the device
-- then binds as v1 did: no answer is no reason to leave the port).
function F:yield_to(address)
	if address ~= nil and address ~= "" then return nil end
	local list = self:others()
	if list == nil then return nil end
	for _, o in ipairs(list) do
		if o.address ~= nil then return o.id end
	end
	return nil
end

local function norm(text)
	return type(text) == "string" and text:match("^%s*(.-)%s*$"):lower() or nil
end

-- others(), looked up again at most every SYNC_MS: also() runs at every refresh of the rows.
function F:others_cached()
	local now, c = self:now(), self.cache
	if c and now - c.at < (tonumber(self.config.SYNC_MS) or 30000) then return c.list end
	local list = self:others()
	self.cache = { at = now, list = list }
	return list
end

-- L4: the family devices that control the same projector as this one: the same address on the Network page, the
-- only match there is for a 1.0 device (it answers no hub message); and, only while the hub is on (SHARE_UDP), a
-- 2.0 device with the same MAC in the hub's sibling round (AWOL_IAM tables, `from` and `mac`). With SHARE_UDP false
-- (the shipped default) no round runs, so the MAC case is off and `claims` is not read. Read only.
function F:also(address, mac, claims)
	address, mac = norm(address), norm(mac)
	if address == "" then address = nil end
	if mac == "" then mac = nil end
	local out = {}
	if address == nil and mac == nil then return out end
	local by_id = {}
	for _, o in ipairs(self:others_cached() or {}) do
		by_id[o.id] = o
		if address and norm(o.address) == address then
			out[#out + 1] = { id = o.id, package = o.file, room = o.room, name = o.name, how = "address" }
		end
	end
	local hub_on = self.config.SHARE_UDP == true
	for _, iam in ipairs((hub_on and type(claims) == "table") and claims or {}) do
		local id = tonumber(type(iam) == "table" and iam.from)
		local o = id and by_id[id]
		if o and M.base(o.file) == M.V1 then o = nil end   -- a claim no 1.0 device can make
		if o and mac and norm(iam.mac) == mac then
			local listed = false
			for _, e in ipairs(out) do
				if e.id == id then listed = true end
			end
			if not listed then out[#out + 1] = { id = id, package = o.file, room = o.room, name = o.name, how = "mac" } end
		end
	end
	table.sort(out, function(a, b) return a.id < b.id end)
	return out
end

-- Forget the cached lookup of also(): the address changed, or a device was added or removed.
function F:forget()
	self.cache = nil
end

-- L3: this device's proxy against the one this package drives.
function F:proxy_check()
	local file = self:file()
	local _, xml = self:call("config_info", "proxies")
	local declared = type(xml) == "string" and xml:match(">%s*([%w_]+)%s*</proxy>") or nil
	declared = declared and declared:lower() or nil
	local device = nil
	local devs = self:devices()
	local me = self:my_id()
	local mine = nil
	for id, entry in pairs(devs or {}) do
		if same_id(id, me) then mine = entry end
	end
	if type(mine) == "table" and type(mine.proxies) == "table" then
		for _, p in pairs(mine.proxies) do
			local base = M.base(type(p) == "table" and p.driverFileName or nil)
			if base == M.PROXY then
				device = base
				break
			elseif base ~= nil and M.PACKAGE_OF[base] then
				device = base
			end
		end
	end
	-- Only a known other proxy stops the driver: a declared proxy that is not this package's, or a proxy device of
	-- the other package's kind. A name nobody knows, or none, is no evidence.
	local wrong = nil
	if declared ~= nil and declared ~= M.PROXY then
		wrong = declared
	elseif device ~= nil and device ~= M.PROXY then
		wrong = device
	end
	-- The package is named by its identity, never by the file it runs as: a copy renamed to awol_projector.c4z (to
	-- Update Driver a 1.0 device with it) would otherwise send the dealer back to the file that is the problem.
	local way_back = nil
	if wrong and M.PACKAGE_OF[wrong] then
		way_back = M.PACKAGE_OF[wrong] .. (M.RELEASE_OF[wrong] and (" from the " .. M.RELEASE_OF[wrong] .. " release")
			or "")
	end
	local result = { ok = wrong == nil, proxy = wrong, declared = declared, device = device, file = file,
		package = M.IDENTITY, way_back = way_back }
	if wrong then
		self.log.warn("family: this device has the %s proxy (declared %s, proxy device %s) and this driver's 2.0 "
			.. "package (%s, running as %s) drives only projector-proxy devices: nothing is sent", wrong,
			tostring(declared), tostring(device), M.IDENTITY, tostring(file))
	else
		self.log.debug("family: proxy %s (declared %s, proxy device %s)", M.PROXY, tostring(declared), tostring(device))
	end
	return result
end

return M
