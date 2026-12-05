-- projector/family.lua (docs/projector-driver-design.md L1 to L4; docs/research/10-projector-migration-edge-cases.md
-- R1 to R4): the devices of both packages of the driver, their Network pages as GetBindingsByDevice reports them,
-- the device UDP 4352 is left to, the devices on the same projector, and the proxy guard. Against the fake runtime's
-- project (tests/helpers/fake_c4.lua): this device is 15 in Example Room, a 1.0 device is fake.add_v1_device's.

local fake = require("helpers.fake_c4")
local family = require("projector.family")

local HOST, HOST2 = "10.0.2.160", "10.0.2.161"
local MAC, MAC2 = "00:00:5e:00:53:01", "00:00:5e:00:53:02"

local function quiet_log()
	local log = { lines = {} }
	for _, level in ipairs({ "error", "warn", "info", "debug" }) do
		log[level] = function(fmt, ...)
			local ok, msg = pcall(string.format, fmt, ...)
			log.lines[#log.lines + 1] = level .. ": " .. (ok and msg or tostring(fmt))
		end
	end
	return log
end

-- The family over the fake runtime's C4, as driver.lua builds it.
local function new_family(c4, config)
	return family.new({ log = quiet_log(), config = config or { SYNC_MS = 30000 },
		now = function() return c4:GetTime() end,
		file = function() return c4:GetDriverFileName() end,
		get_devices = function(filter) return c4:GetDevices(filter) end,
		bindings = function(id) return c4:GetBindingsByDevice(id) end,
		network_bindings = function(id) return c4:GetNetworkBindingsByDevice(id) end,
		config_info = function(tag) return c4:GetDriverConfigInfo(tag) end,
		my_id = function() return c4:GetDeviceID() end })
end

local function keys(t)
	local out = {}
	for k in pairs(t or {}) do out[#out + 1] = k end
	table.sort(out)
	return out
end

-- The lines of a family's log that hold `needle`.
local function logged(fm, needle)
	local n = 0
	for _, line in ipairs(fm.log.lines) do
		if line:find(needle, 1, true) then n = n + 1 end
	end
	return n
end

describe("projector.family", function()
	local c4
	before_each(function()
		c4 = fake.install_c4()
		c4.driver_file = "awol_ltv3500.c4z"
	end)
	after_each(function()
		fake.define_driver("awol_projector", nil)
	end)

	describe("L1: the family of file names", function()
		it("is one constant: the projector package, then 1.0's tv package", function()
			assert.same({ "awol_ltv3500", "awol_projector" }, family.FILES)
			assert.equal("projector", family.PROXY)
			assert.same({ awol_ltv3500 = "projector", awol_projector = "tv" }, family.PROXY_OF)
			assert.is_true(family.in_family("AWOL_Projector.C4Z"))
			assert.is_true(family.in_family(" awol_ltv3500.c4i "))
			assert.is_false(family.in_family("awol_probe_tv.c4z"))
			assert.is_false(family.in_family(nil))
			assert.equal("awol_ltv3500", family.base("awol_ltv3500.c4z"))
		end)

		it("names both files in the form GetDriverFileName gives, its own first as Director spells it", function()
			local fm = new_family(c4)
			assert.equal("awol_ltv3500.c4z,awol_projector.c4z", fm:names())
			c4.driver_file = "awol_ltv3500.c4i"
			assert.equal("awol_ltv3500.c4i,awol_projector.c4i", fm:names())
			c4.driver_file = "AWOL_LTV3500.C4Z"
			assert.equal("AWOL_LTV3500.C4Z,awol_projector.C4Z", fm:names(), "the own spelling is kept, once")
			-- a bare name adds the .c4z forms the page documents [API 22_miscellaneous/_9-GetDevices.md]
			c4.driver_file = "awol_ltv3500"
			assert.equal("awol_ltv3500,awol_ltv3500.c4z,awol_projector,awol_projector.c4z", fm:names())
			c4.driver_file = ""
			assert.is_nil(fm:names())
			assert.is_nil(fm:devices(), "no file name: unknown, never alone")
		end)

		it("asks GetDevices once with both names, and lists a 1.0 device beside this one", function()
			local old = fake.add_v1_device({ address = HOST })
			local devs = new_family(c4):devices()
			assert.same({ 15, old }, keys(devs))
			assert.equal("awol_projector.c4z", devs[old].driverFileName)
			assert.same({ { { C4iNames = "awol_ltv3500.c4z,awol_projector.c4z" } } }, c4.calls_to("GetDevices"))
		end)

		it("leaves out an entry of another driver the answer holds, and keeps one that names no file", function()
			local real = c4.GetDevices
			c4.GetDevices = function(self, filter)
				local out = real(self, filter)
				out[77] = { deviceName = "Some TV", driverFileName = "some_tv.c4z" }
				out[78] = { deviceName = "Unnamed" }
				return out
			end
			assert.same({ 15, 78 }, keys(new_family(c4):devices()))
		end)

		it("keeps this device's own entry when the package was installed under a file name outside the family",
			function()
				local old = fake.add_v1_device({ address = HOST })
				fake.project.devices[15].c4i = "AWOL_LTV3500_v2.c4z"
				c4.driver_file = "AWOL_LTV3500_v2.c4z"
				local real = c4.GetDevices
				c4.GetDevices = function(self, filter)
					local out = real(self, filter)
					-- Director's own spelling of the same file, in another case
					if out[15] then out[15].driverFileName = "awol_ltv3500_V2.C4Z" end
					out[77] = { deviceName = "Some TV", driverFileName = "some_tv.c4z" }
					return out
				end
				local fm = new_family(c4)
				assert.equal("AWOL_LTV3500_v2.c4z,awol_ltv3500.c4z,awol_projector.c4z", fm:names())
				assert.same({ 15, old }, keys(fm:devices()), "its own entry kept, another driver's still left out")
				local list = fm:others()
				assert.is_table(list, "not unknown: the answer holds this device")
				assert.same({ old, HOST }, { list[1].id, list[1].address })
				assert.is_true(fm:proxy_check().ok)
			end)

		it("is unknown when the lookup fails, answers nil or answers no table", function()
			for _, mode in ipairs({ "fail", "nil" }) do
				c4.enumeration = mode
				assert.is_nil(new_family(c4):devices(), mode)
				assert.is_nil(new_family(c4):others(), mode)
			end
			c4.enumeration = "ok"
			c4.GetDevices = function() return "not a table" end
			assert.is_nil(new_family(c4):devices())
		end)

		it("is unknown when the answer lacks this device's own id (AF3)", function()
			fake.add_v1_device({ address = HOST })
			c4.enumeration_omit = { [15] = true }
			local fm = new_family(c4)
			assert.is_table(fm:devices())
			assert.is_nil(fm:others(), "a partial answer is no answer")
			assert.is_nil(fm:yield_to(nil))
		end)
	end)

	describe("the other devices' Network pages (GetBindingsByDevice)", function()
		it("reads a 1.0 device's address, asking its proxy's id first", function()
			local old = fake.add_v1_device({ address = HOST })
			local list = new_family(c4):others()
			assert.same({ { id = old, file = "awol_projector.c4z", name = "AWOL Vision LTV-3500 Pro (community)",
				room = "Example Room", address = HOST, known = true } }, list)
			local proxy = fake.project.devices[old].proxy_id
			assert.equal(proxy, c4.calls_to("GetBindingsByDevice")[1][1], "the page's usage note: the proxy's id")
		end)

		it("reads it however the ids and the shape go (K8, PQ4 open)", function()
			local old = fake.add_v1_device({ address = HOST })
			for _, by in ipairs({ "either", "proxy", "protocol" }) do
				for _, shape in ipairs({ "flat", "list", "keyed" }) do
					c4.bindings_by, c4.bindings_shape = by, shape
					local list = new_family(c4):others()
					assert.equal(HOST, list[1].address, by .. " " .. shape)
					assert.equal(old, list[1].id)
				end
			end
		end)

		it("says a device has no address when the page is empty, and unknown when nothing answers", function()
			fake.add_v1_device({ address = "" })
			local list = new_family(c4):others()
			assert.same({ nil, true }, { list[1].address, list[1].known })
			c4.bindings_by = "nil"
			list = new_family(c4):others()
			assert.same({ nil, false }, { list[1].address, list[1].known })
			c4.bindings_by = "fail"
			list = new_family(c4):others()
			assert.same({ nil, false }, { list[1].address, list[1].known }, "a lookup that raises is no answer")
		end)

		it("never takes this device's own binding, or another device's, for the sibling's", function()
			local old = fake.add_v1_device({ address = HOST })
			local real = c4.GetBindingsByDevice
			c4.GetBindingsByDevice = function(self, id)
				local b = real(self, id)
				if type(b) == "table" and b.deviceid then b.deviceid = 15 end
				return b
			end
			assert.is_nil(new_family(c4):others()[1].address, "a binding that says it is device 15's")
			c4.GetBindingsByDevice = function(self, id)
				local b = real(self, id)
				if type(b) == "table" and b.deviceid then b.deviceid = 4242 end
				return b
			end
			assert.is_nil(new_family(c4):others()[1].address, "a binding of a device that is neither")
			c4.GetBindingsByDevice = function(self, id)
				local b = real(self, id)
				if type(b) == "table" then b.deviceid = nil end
				return b
			end
			assert.equal(HOST, new_family(c4):others()[1].address, "a binding that names no device")
			assert.equal(old, new_family(c4):others()[1].id)
		end)

		it("takes only the Network page's binding (6001)", function()
			fake.add_v1_device({ address = HOST })
			c4.GetBindingsByDevice = function()
				return { { networkbindingid = 6002, addr = HOST2 }, { networkbindingid = "6001", addr = " " .. HOST .. " " } }
			end
			assert.equal(HOST, new_family(c4):others()[1].address)
			c4.GetBindingsByDevice = function() return { networkbindingid = 6002, addr = HOST2 } end
			assert.same({ nil, true }, { new_family(c4):others()[1].address, new_family(c4):others()[1].known })
		end)

		-- [API 32_serial_network_device/_10-GetNetworkBindingsByDevice.md, from 3.0.0: the proxy's id for a protocol
		-- device; its example lists bindings with no addr, so how a Network page shows there is assumed (K8, PQ4)]
		it("asks GetNetworkBindingsByDevice too, its proxy's id first, when GetBindingsByDevice carries no address",
			function()
				local old = fake.add_v1_device({ address = HOST })
				c4.bindings_by, c4.network_bindings = "nil", "addr"
				local fm = new_family(c4)
				assert.same({ old, HOST, true }, { fm:others()[1].id, fm:others()[1].address, fm:others()[1].known })
				local proxy = fake.project.devices[old].proxy_id
				assert.equal(proxy, c4.calls_to("GetNetworkBindingsByDevice")[1][1])
				assert.equal(old, fm:yield_to(nil), "the second source's address counts as the first's")
				c4.bindings_by = "fail"
				assert.equal(HOST, new_family(c4):others()[1].address, "a first source that raises")
				-- the second source's empty page is an answer, one with no addr field is none
				fake.set_device_address(old, "")
				assert.same({ nil, true }, { new_family(c4):others()[1].address, new_family(c4):others()[1].known })
				c4.network_bindings = "listed"
				assert.same({ nil, false }, { new_family(c4):others()[1].address, new_family(c4):others()[1].known })
			end)

		it("never asks the second source when the first carries the address", function()
			fake.add_v1_device({ address = HOST })
			c4.network_bindings = "addr"
			assert.equal(HOST, new_family(c4):others()[1].address)
			assert.same({}, c4.calls_to("GetNetworkBindingsByDevice"))
		end)

		it("takes from the second source only the asked device's Network binding (6001)", function()
			local old = fake.add_v1_device({ address = "" })
			c4.GetNetworkBindingsByDevice = function()
				return { { deviceid = old, bindingid = 15, class = "RS_232", addr = HOST2 },
					{ deviceid = 15, bindingid = 6001, addr = HOST2 }, { deviceid = old, bindingid = 6001, addr = HOST } }
			end
			assert.equal(HOST, new_family(c4):others()[1].address)
			c4.GetNetworkBindingsByDevice = function() return { { deviceid = 15, bindingid = 6001, addr = HOST2 } } end
			assert.is_nil(new_family(c4):others()[1].address, "this device's own binding, never the sibling's")
		end)

		it("logs once, at info, when neither call carries an address for 6001", function()
			local old = fake.add_v1_device({ address = "" })
			local fm = new_family(c4)
			fm:others()
			fm:others()
			assert.equal(1, logged(fm, "info: family: device " .. old .. ": neither GetBindingsByDevice nor "
				.. "GetNetworkBindingsByDevice carries an address for its Network binding (6001)"))
			assert.equal(1, logged(fm, "the binding is listed with an empty address"))
			local other = new_family(c4)
			c4.bindings_by = "nil"
			other:others()
			assert.equal(1, logged(other, "no answer gives that binding an address"))
			fake.set_device_address(old, HOST)
			c4.bindings_by = nil
			local found = new_family(c4)
			found:others()
			assert.equal(0, logged(found, "neither"), "an address found is not logged")
		end)

		-- Beta 2's E4 (docs/projector-driver-design.md section 10, #48.3; K8, PQ4): the raw shape of every answer, once
		-- per device, at info, with no address in it, whether or not an address was found.
		it("logs the raw shape of each answer once, at info, and never an address", function()
			local old = fake.add_v1_device({ address = HOST })
			local proxy = fake.project.devices[old].proxy_id
			for _, shape in ipairs({ "flat", "list", "keyed" }) do
				c4.bindings_shape = shape
				local fm = new_family(c4)
				fm:others()
				fm:others()
				assert.equal(1, logged(fm, "(K8, PQ4)"), shape)
				assert.equal(1, logged(fm, "info: family: device " .. old .. ": its Network binding (6001) carries an "
					.. "address (K8, PQ4): GetBindingsByDevice(" .. proxy .. ") {"), shape)
				assert.equal(1, logged(fm, "addr=string(" .. #HOST .. ")"), shape)
				for _, line in ipairs(fm.log.lines) do
					assert.is_nil(line:find(HOST, 1, true), line)
				end
			end
			c4.bindings_shape = nil
			-- the house's case: neither call carries it; every call made is in the line
			c4.bindings_by = "nil"
			local fm = new_family(c4)
			fm:others()
			assert.equal(1, logged(fm, "neither GetBindingsByDevice nor GetNetworkBindingsByDevice carries an address "
				.. "for its Network binding (6001), so it counts as having none; no answer gives that binding an "
				.. "address (K8, PQ4): GetBindingsByDevice(" .. proxy .. ") nil; GetBindingsByDevice(" .. old .. ") nil; "
				.. "GetNetworkBindingsByDevice(" .. proxy .. ") {1={bindingid=6001, class=\"TCP\", deviceid=" .. old
				.. ", isbound=true, name=string(7), provider=false}}; GetNetworkBindingsByDevice(" .. old .. ") {1={"))
			c4.bindings_by = "fail"
			local failing = new_family(c4)
			failing:others()
			assert.equal(1, logged(failing, "GetBindingsByDevice(" .. proxy .. ") failed"))
		end)

		it("waits to log the shape until an info line is shown (Debug Mode On)", function()
			local old = fake.add_v1_device({ address = HOST })
			local fm = new_family(c4)
			local shown = false
			fm.log.enabled = function(level) return (level ~= "info" and level ~= "debug") or shown end
			fm:others()
			assert.equal(0, logged(fm, "(K8, PQ4)"))
			shown = true
			fm:others()
			fm:others()
			assert.equal(1, logged(fm, "info: family: device " .. old .. ": "))
		end)

		it("shapes an answer of any kind, deep or long, in bounded words", function()
			assert.equal("nil", family.shape(nil))
			assert.equal('""', family.shape(""))
			assert.equal("string(10)", family.shape(HOST))
			assert.equal('{class="TCP", status="online", type=string(31)}',
				family.shape({ class = "TCP", status = "online", type = "a type that is longer than that" }))
			assert.equal("{class={type={status={...}}}}", family.shape({ class = { type = { status = { d = 1 } } } }))
			local many = {}
			for i = 1, 20 do many[i] = i end
			assert.truthy(family.shape(many):find(", ...}$"))
			assert.equal("{addr=string(10), status=string(10)}", family.shape({ addr = HOST, status = HOST }),
				"an address in a shown key is not shown either")
		end)

		-- #52 item 6: a key is printed as it is only when it is a whole number (an index or an id) or a field name of the
		-- two calls' documented answers; any other word may be a room's or a device's name
		it("prints a key as it is only when it is a whole number or a documented field name", function()
			assert.equal("{6001={bindingid=6001}}", family.shape({ [6001] = { bindingid = 6001 } }))
			assert.equal("{1=true, <key:number>=1}", family.shape({ true, [2.5] = 1 }), "a number that is no index")
			assert.equal("{<key:number>=1}", family.shape({ [1e12] = 1 }), "a number over 9 digits")
			assert.equal("{<key:number>=1}", family.shape({ [-1] = 1 }), "a negative number")
			assert.equal("{<key:len 9>=1, <key:len 24>=1}",
				family.shape({ addr_type = 1, [string.rep("k", 24)] = 1 }), "a word that is not a documented field")
			assert.equal("{<key:len 7>=1}", family.shape({ Theater = 1 }), "a room's name as a key")
			assert.equal("{<key:len 15>=1}", family.shape({ ["Living Room Hub"] = 1 }), "a device's name as a key")
			assert.equal("{ADDR=string(10), DeviceID=1, networkBindingId=6001}",
				family.shape({ ADDR = HOST, DeviceID = 1, networkBindingId = 6001 }), "a field name in any case")
			assert.equal("{addr=string(10), addresstype=1, autobind=false, binding_info=\"\", bindingid=15, class=\"TCP\", "
				.. "deviceid=20, flags=0, isbound=true, name=string(7), networkbindingid=6001, provider=true, rank=0, "
				.. "ssdptype=string(11), status=\"online\", type=1}",
				family.shape({ networkbindingid = 6001, addr = HOST, status = "online", ssdptype = "c4:control4", deviceid = 20,
					addresstype = 1, type = 1, autobind = false, class = "TCP", rank = 0, bindingid = 15, binding_info = "",
					flags = 0, isbound = true, name = "Network", provider = true }), "every documented field")
			assert.equal("{<key:len " .. #HOST .. ">=1}", family.shape({ [HOST] = 1 }), "an address as a key")
			assert.equal("{<key:len " .. #MAC .. ">=string(5)}", family.shape({ [MAC] = "x6001" }), "a MAC as a key")
			assert.equal("{<key:len 4>=1, <key:len 8>=2}", family.shape({ ["6001"] = 1, ["Media 2!"] = 2 }),
				"digits or other signs in a string key")
			assert.equal("{<key:len 5>=1}", family.shape({ [false] = 1 }), "a key of another type")
			local nested = family.shape({ [HOST] = { [HOST] = { [MAC] = HOST } } })
			assert.is_nil(nested:find(HOST, 1, true), nested)
			assert.is_nil(nested:find(MAC, 1, true), nested)
		end)
	end)

	describe("L2 (a): the device UDP 4352 is left to", function()
		it("is the first family device that has an address, while this one has none", function()
			local a = fake.add_v1_device({ address = "" })
			local b = fake.add_device("awol_ltv3500.c4z", { address = HOST2 })
			local fm = new_family(c4)
			assert.equal(b, fm:yield_to(nil))
			assert.equal(b, fm:yield_to(""))
			assert.is_nil(fm:yield_to(HOST), "a device with an address keeps the port")
			fake.set_device_address(a, HOST)
			assert.equal(a, fm:yield_to(nil), "the lowest id first")
		end)

		it("is nobody when no other device has an address, none exists, or the lookup is unknown", function()
			local fm = new_family(c4)
			assert.is_nil(fm:yield_to(nil), "a lone device keeps the port (PX30a)")
			fake.add_v1_device({ address = "" })
			assert.is_nil(fm:yield_to(nil))
			fake.add_v1_device({ id = 1202 })
			assert.is_nil(fm:yield_to(nil), "a device whose page was never read")
			c4.enumeration = "fail"
			fake.add_v1_device({ id = 1203, address = HOST })
			assert.is_nil(fm:yield_to(nil), "unknown: bind as v1 did")
		end)
	end)

	describe("L4: the devices on the same projector", function()
		it("finds a 1.0 device with this device's address, with its package and room", function()
			fake.add_room(9, "Second Room")
			local old = fake.add_v1_device({ address = HOST, room_id = 9 })
			fake.add_device("awol_ltv3500.c4z", { address = HOST2 })
			local fm = new_family(c4)
			assert.same({ { id = old, package = "awol_projector.c4z", room = "Second Room",
				name = "AWOL Vision LTV-3500 Pro (community)", how = "address" } }, fm:also(HOST, MAC))
			assert.same({}, new_family(c4):also("10.0.2.162", MAC))
			assert.same({}, fm:also(nil, nil), "nothing to compare")
		end)

		it("finds a 2.0 device by MAC from the hub's sibling round while the hub is on (SHARE_UDP), never twice",
			function()
				local old = fake.add_v1_device({ address = HOST })
				local new = fake.add_device("awol_ltv3500.c4z", { address = HOST2 })
				local fm = new_family(c4, { SYNC_MS = 30000, SHARE_UDP = true })
				local claims = { { from = tostring(new), address = HOST2, mac = MAC:upper() },
					{ from = tostring(old), mac = MAC }, { from = "4242", mac = MAC } }
				local got = fm:also(HOST, MAC, claims)
				assert.same({ old, new }, { got[1].id, got[2].id })
				assert.same({ "address", "mac" }, { got[1].how, got[2].how })
				assert.same({}, fm:also("10.0.2.162", MAC2, claims))
			end)

		it("matches a 1.0 device by address only, and no device by MAC while the hub is off", function()
			local old = fake.add_v1_device({ address = HOST2 })
			local new = fake.add_device("awol_ltv3500.c4z", { address = "10.0.2.163" })
			local claims = { { from = tostring(old), mac = MAC }, { from = tostring(new), mac = MAC } }
			local on = new_family(c4, { SYNC_MS = 30000, SHARE_UDP = true })
			local got = on:also(HOST, MAC, claims)
			assert.same({ { new, "mac" } }, { { got[1].id, got[1].how } }, "a 1.0 device answers no hub message")
			assert.is_nil(got[2])
			assert.same({}, new_family(c4):also(HOST, MAC, claims), "SHARE_UDP unset: the MAC case is off")
			assert.same({}, new_family(c4, { SYNC_MS = 30000, SHARE_UDP = false }):also(HOST, MAC, claims))
			assert.is_false(require("projector.config").SHARE_UDP, "the shipped default, which the contract's L4 names")
			local by_address = new_family(c4):also(HOST2, MAC, claims)
			assert.same({ { old, "address" } }, { { by_address[1].id, by_address[1].how } })
		end)

		it("looks the others up at most every SYNC_MS, unless told the addresses changed", function()
			local old = fake.add_v1_device({ address = HOST })
			local fm = new_family(c4, { SYNC_MS = 30000 })
			assert.equal(1, #fm:also(HOST, nil))
			local n = #c4.calls_to("GetDevices")
			fake.set_device_address(old, "")
			assert.equal(1, #fm:also(HOST, nil), "cached")
			assert.equal(n, #c4.calls_to("GetDevices"))
			c4.advance(30000)
			assert.equal(0, #fm:also(HOST, nil))
			fake.set_device_address(old, HOST)
			fm:forget()
			assert.equal(1, #fm:also(HOST, nil))
		end)

		it("is read only: nothing but the lookups", function()
			fake.add_v1_device({ address = HOST })
			fake.add_v1_device({ address = "" })
			c4.calls = {}
			new_family(c4):also(HOST, MAC)
			local seen = {}
			for _, call in ipairs(c4.calls) do
				seen[call.name] = true
				assert.truthy(call.name == "GetDevices" or call.name == "GetBindingsByDevice"
					or call.name == "GetNetworkBindingsByDevice" or call.name == "GetDriverFileName"
					or call.name == "GetDeviceID", call.name)
			end
			assert.is_true(seen.GetNetworkBindingsByDevice, "the second source, for the device with no address")
		end)
	end)

	describe("L3: the proxy guard", function()
		it("passes this package's own device: the projector proxy declared and listed", function()
			local fm = new_family(c4)
			local g = fm:proxy_check()
			assert.same({ ok = true, declared = "projector", device = "projector", file = "awol_ltv3500.c4z",
				package = "awol_ltv3500" }, g)
			assert.same({ { "proxies" } }, c4.calls_to("GetDriverConfigInfo"))
		end)

		it("stops a device whose proxy device is the tv package's, naming the way back and its release", function()
			fake.project.devices[fake.project.devices[15].proxy_id].c4i = "tv.c4i"
			local g = new_family(c4):proxy_check()
			assert.same({ ok = false, proxy = "tv", declared = "projector", device = "tv", file = "awol_ltv3500.c4z",
				package = "awol_ltv3500", way_back = "awol_projector.c4z from the v1.0 release" }, g)
		end)

		-- A copy of this package renamed awol_projector.c4z, so that Update Driver takes it on a 1.0 device: the
		-- device keeps its tv proxy, and the guard must name this package by its identity, never by the file it runs as.
		it("names the package by its identity when it runs as awol_projector.c4z on a tv device", function()
			fake.project.devices[15].c4i = "awol_projector.c4z"
			c4.driver_file = "awol_projector.c4z"
			fake.project.devices[fake.project.devices[15].proxy_id].c4i = "tv.c4i"
			-- what this package's own driver.xml declares, whatever its file is called
			c4.config_info.proxies = '<proxy proxybindingid="5001" primary="True" name="AWOL LTV-3500 Pro">projector</proxy>'
			local fm = new_family(c4)
			assert.equal("awol_projector.c4z,awol_ltv3500.c4z", fm:names())
			local g = fm:proxy_check()
			assert.same({ ok = false, proxy = "tv", declared = "projector", device = "tv", file = "awol_projector.c4z",
				package = "awol_ltv3500", way_back = "awol_projector.c4z from the v1.0 release" }, g)
			assert.equal(1, logged(fm, "this driver's 2.0 package (awol_ltv3500, running as awol_projector.c4z)"))
			local texts = require("projector.texts")
			local text = texts.attention_item({ key = "wrong_proxy", proxy = g.proxy, way_back = g.way_back })
			-- beta 3 (G3): the line fits Composer's field; it names the way back by its file, and the manual names the
			-- release that carries it and this package by its identity
			assert.equal("Wrong proxy (tv): update back to awol_projector.c4z", text)
		end)

		it("stops a device whose declared proxy is not the projector", function()
			c4.config_info.proxies = '<proxy proxybindingid="5001" primary="True" name="AWOL LTV-3500 Pro">tv</proxy>'
			local g = new_family(c4):proxy_check()
			assert.same({ false, "tv", "tv" }, { g.ok, g.proxy, g.declared })
			c4.config_info.proxies = "<proxy>light_v2</proxy>"
			assert.same({ false, "light_v2" }, { new_family(c4):proxy_check().ok, new_family(c4):proxy_check().proxy })
		end)

		it("never stops the driver on a spelling nobody knows, or on no answer", function()
			fake.project.devices[fake.project.devices[15].proxy_id].c4i = "projector_v2.c4i"
			c4.config_info.proxies = false
			local g = new_family(c4):proxy_check()
			assert.same({ true, nil, nil }, { g.ok, g.declared, g.device })
			c4.config_info.proxies = "<proxy>???</proxy>"
			assert.is_true(new_family(c4):proxy_check().ok)
			c4.enumeration = "fail"
			c4.config_info.proxies = nil
			assert.is_true(new_family(c4):proxy_check().ok, "a failed lookup is no evidence")
		end)
	end)
end)
