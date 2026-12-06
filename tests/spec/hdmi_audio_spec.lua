-- #68 (2.0 beta 5): no audio input of class HDMI. An HDMI input carries both
-- the picture and the sound, so the projector declares its three HDMI inputs
-- as video inputs only (1000 to 1002), as the TV example of XML
-- 15_common_xml/_34-connections.md does, where only the composite input has an
-- audio input of its own. 1.0 and 2.0 betas 1 to 4 also declared 3000 to 3002,
-- audio inputs of class HDMI paired by name with HDMI 1 to 3; beta 5 removes
-- them in an update in place, although an update should only add connections
-- (Fundamentals 14_updating_released_drivers/_2): the owner accepted the risk,
-- since nothing in the house project was bound to them. AV In keeps its
-- analog audio input 3003 (STEREO), audio_consumer_count is 1, and SET_INPUT
-- still takes the old ids 3000 to 3002 as HDMI 1 to 3, for a project or a
-- persisted intent that still names one. The ledger (tests/fixtures/ledger.lua,
-- row F6) holds the same frame against the contracts; this spec holds it to
-- driver.xml and the running driver on its own.

local fake = require("helpers.fake_c4")
local fake_projector = require("helpers.fake_projector")
local log = require("common.log")

local DRIVER = "awol_ltv3500"
-- Placeholders (docs/scaffold-design.md): the projector, the controller and the MAC.
local HOST, CONTROLLER, MAC = "10.0.2.160", "10.0.2.10", "00:00:5e:00:53:01"

local function read(path)
	local file = assert(io.open(path), "cannot read " .. path)
	local text = file:read("*a")
	file:close()
	return text
end

local function field(body, tag)
	return body and body:match("<" .. tag .. ">(.-)</" .. tag .. ">")
end

-- The release build's driver.xml (what tools/build.sh ships: the dev-only block left out) and the development
-- build's, comments stripped, so a connection only described in a comment is never counted.
local SOURCE = read("src/" .. DRIVER .. "/driver.xml")
local XMLS = {
	release = SOURCE:gsub("<!%-%- DEV%-ONLY BEGIN.-<!%-%- DEV%-ONLY END %-%->", ""):gsub("<!%-%-.-%-%->", ""),
	dev = SOURCE:gsub("<!%-%-.-%-%->", ""),
}

-- Every <connection> of `xml`: id, type, name, consumer and its class names.
local function connections(xml)
	local out = {}
	local body = xml:match("<connections>(.-)</connections>")
	assert.truthy(body, "driver.xml declares <connections>")
	for conn in body:gmatch("<connection[^>]*>(.-)</connection>") do
		local classes = {}
		for class in conn:gmatch("<classname>(.-)</classname>") do classes[#classes + 1] = class end
		out[#out + 1] = { id = tonumber(field(conn, "id")), type = tonumber(field(conn, "type")),
			name = field(conn, "connectionname"), consumer = field(conn, "consumer") == "True", classes = classes }
	end
	return out
end

local function by_id(list)
	local out = {}
	for _, c in ipairs(list) do out[c.id] = c end
	return out
end

describe("#68: no HDMI audio inputs", function()
	for kind, xml in pairs(XMLS) do
		describe("driver.xml, " .. kind .. " build", function()
			local conns = connections(xml)
			local ids = by_id(conns)

			it("declares no audio input of class HDMI, and none of the old ids 3000 to 3002", function()
				for _, c in ipairs(conns) do
					if c.type == 6 and c.consumer then
						for _, class in ipairs(c.classes) do
							assert.are_not.equal("HDMI", class, "audio input " .. c.id .. " (" .. c.name .. ") is HDMI")
						end
					end
				end
				for id = 3000, 3002 do
					assert.is_nil(ids[id], "connection " .. id .. " is gone")
				end
			end)

			it("keeps AV In's analog audio input 3003 (STEREO) as the only audio input", function()
				assert.same({ id = 3003, type = 6, name = "AV In", consumer = true, classes = { "STEREO" } }, ids[3003])
				local inputs = {}
				for _, c in ipairs(conns) do
					if c.type == 6 and c.consumer then inputs[#inputs + 1] = c.id end
				end
				assert.same({ 3003 }, inputs)
			end)

			it("keeps the three HDMI video inputs, AV In's composite one, the audio outputs and the room", function()
				for id, name in pairs({ [1000] = "HDMI 1", [1001] = "HDMI 2", [1002] = "HDMI 3" }) do
					assert.same({ id = id, type = 5, name = name, consumer = true, classes = { "HDMI" } }, ids[id])
				end
				assert.same({ "COMPOSITE" }, ids[1003].classes)
				assert.same({ 6, false }, { ids[4000].type, ids[4000].consumer })
				assert.same({ 6, false }, { ids[4001].type, ids[4001].consumer })
				assert.same({ "VIDEO_SELECTION", "AUDIO_SELECTION", "AUDIO_VOLUME" }, ids[7000].classes)
			end)

			it("declares audio_consumer_count 1, the one audio input", function()
				local caps = xml:match("<capabilities>(.-)</capabilities>")
				assert.equal("1", field(caps, "audio_consumer_count"))
				assert.equal("4", field(caps, "video_consumer_count"))
				assert.equal("False", field(caps, "has_audio"))
			end)
		end)
	end

	describe("SET_INPUT", function()
		before_each(function()
			log.sink = function() end
		end)

		it("inputs.lua takes the old ids 3000 to 3002 as HDMI 1 to 3, and 3003 as AV In", function()
			local inputs = require("projector.inputs")
			for id, name in pairs({ [3000] = "HDMI 1", [3001] = "HDMI 2", [3002] = "HDMI 3", [3003] = "AV In" }) do
				local row = inputs.by_binding(id)
				assert.equal(name, row and row.name, "binding " .. id)
				assert.equal(row, inputs.by_binding(tostring(id)))
			end
		end)

		it("with INPUT 3001 selects HDMI 2 on the projector and tells the proxy HDMI 2's video id", function()
			local pj = fake_projector.new({ set = { ["settings.notify_ip"] = CONTROLLER }, start = "on",
				host = HOST, controller = CONTROLLER })
			local env, c4 = fake.load_driver(DRIVER, { ["Follow Address"] = "Off", ["MAC Override"] = MAC })
			c4.network[6001] = { address = HOST, ports = {} }
			pj:attach(fake, c4)
			env.OnDriverInit("DIT_ADDING")
			env.OnDriverLateInit("DIT_ADDING")
			c4.advance(20000)
			assert.equal("On, HDMI 1", env.Properties["Status"])
			env.ReceivedFromProxy(5001, "SET_INPUT", { INPUT = "3001" })
			c4.advance(30000)
			assert.equal(1, pj:count({ action = "source:hdmi2" }), "HDMI 2 was selected once")
			assert.equal(0, pj:count({ action = "source:hdmi1" }), "nothing else was selected")
			assert.equal("On, HDMI 2", env.Properties["Status"])
			assert.truthy(env.Properties["Last Action"]:find("HDMI 2: landed", 1, true), env.Properties["Last Action"])
			local told
			for _, m in ipairs(c4.proxy_messages(5001)) do
				if m[1] == "INPUT_CHANGED" then told = m end
			end
			assert.truthy(told, "INPUT_CHANGED was sent")
			assert.equal(1001, tonumber((told[2] or {}).INPUT), "with HDMI 2's video binding, never the old 3001")
		end)
	end)
end)
