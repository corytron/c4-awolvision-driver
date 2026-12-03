-- The release-1 frame (docs/v1-design.md, section 3): everything the first
-- device on the house freezes, with its final id, name and type, so that
-- tests/spec/ledger_spec.lua can hold three things to one text: the
-- contract's tables, driver.xml, and the Lua that answers for them
-- (projector/surface.lua, projector/actions.lua, projector/inputs.lua).
-- Connections, commands, events and LIST items can be added in a later
-- release but never changed or removed (FUND
-- 14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md): a row
-- here changes only when the contract does, never to make a spec pass.
--
-- status: "final", or "pending <check>" while a check of section 11.5 must
-- settle it before the first install (section 3). A pending row is still
-- compared with driver.xml once driver.xml has it; the spec only reports it.
-- Rows marked proposed = true are this ledger's proposal where the contract
-- names no value (conditional ids, the XML texts of events, conditionals and
-- commands): driver.xml takes them as written here.

local ledger = {}

-- Section 3.1.
ledger.header = {
	file = "awol_projector.c4z",
	name = "AWOL Vision LTV-3500 Pro (community)",
	model = "LTV-3500 Pro (community driver, local network)",
	manufacturer = "AWOL Vision",
	creator = "c4-awolvision-driver",
	control = "lua_gen",
	controlmethod = "IP",
	driver = "DriverWorks",
	composer_categories = "Audio/Video",
	minimum_os_version = "3.3.0",
	jit = "1",
	script = "driver.lua",
	documentation = "www/documentation.html",
	combo = false, -- removed (section 3.1)
}

ledger.proxy = { binding = 5001, primary = "True", name = "AWOL LTV-3500 Pro", proxy = "tv", status = "pending K12" }

-- Section 3.2: declared with these values; `absent` ones never declared.
ledger.capabilities = {
	{ name = "has_discrete_input_select", value = "True", status = "final" },
	{ name = "has_toad_input_select", value = "False", status = "final" },
	{ name = "has_audio", value = "False", status = "final" },
	{ name = "has_up_down_volume_control", value = "False", status = "final" },
	{ name = "has_discrete_mute_control", value = "False", status = "final" },
	{ name = "has_toggle_mute_control", value = "False", status = "final" },
	{ name = "has_discrete_volume_control", value = "False", status = "final" },
	{ name = "has_discrete_channel_select", value = "False", status = "final" },
	{ name = "has_channel_up_down", value = "False", status = "final" },
	{ name = "requires_channel_after_input", value = "False", status = "final" },
	-- "every bass, treble, balance and loudness flag": the names of the TV
	-- example in XML 15_common_xml/_33-capabilities.md.
	{ name = "has_discrete_bass_control", value = "False", status = "final" },
	{ name = "has_up_down_bass_control", value = "False", status = "final" },
	{ name = "has_discrete_treble_control", value = "False", status = "final" },
	{ name = "has_up_down_treble_control", value = "False", status = "final" },
	{ name = "has_discrete_balance_control", value = "False", status = "final" },
	{ name = "has_up_down_balance_control", value = "False", status = "final" },
	{ name = "has_discrete_loudness_control", value = "False", status = "final" },
	{ name = "has_toggle_loudness_control", value = "False", status = "final" },
	{ name = "video_consumer_count", value = "4", status = "final" },
	{ name = "audio_consumer_count", value = "4", status = "pending K13" },
	{ name = "audio_provider_count", value = "1", status = "pending K13" },
	{ name = "video_provider_count", value = "0", status = "final" },
}
ledger.capabilities_absent = { "throttled_vol_ms_rate", "has_feedback", "transports" }

-- Section 3.3. classes in the order the contract lists them; 4001 is left
-- out of release 1 unless K13 settles it.
ledger.connections = {
	{ id = 5001, type = 2, name = "AWOL LTV-3500 Pro", classes = { "TV" }, consumer = false, status = "pending K12" },
	{ id = 6001, type = 4, name = "Projector Network", classes = { "TCP" }, consumer = true, ports = { 4352, 4660 },
		status = "pending K1" },
	{ id = 1000, type = 5, name = "HDMI 1", classes = { "HDMI" }, consumer = true, status = "final" },
	{ id = 1001, type = 5, name = "HDMI 2", classes = { "HDMI" }, consumer = true, status = "final" },
	{ id = 1002, type = 5, name = "HDMI 3", classes = { "HDMI" }, consumer = true, status = "final" },
	{ id = 1003, type = 5, name = "AV In", classes = { "COMPOSITE" }, consumer = true, status = "final" },
	{ id = 3000, type = 6, name = "HDMI 1", classes = { "HDMI" }, consumer = true, status = "pending K13" },
	{ id = 3001, type = 6, name = "HDMI 2", classes = { "HDMI" }, consumer = true, status = "pending K13" },
	{ id = 3002, type = 6, name = "HDMI 3", classes = { "HDMI" }, consumer = true, status = "pending K13" },
	{ id = 3003, type = 6, name = "AV In", classes = { "STEREO" }, consumer = true, status = "pending K13" },
	{ id = 4000, type = 6, name = "Optical Out", classes = { "DIGITAL_OPTICAL" }, consumer = false,
		status = "pending K13" },
	{ id = 7000, type = 7, name = "Room Selection - Output", classes = { "VIDEO_SELECTION", "AUDIO_SELECTION",
		"AUDIO_VOLUME" }, consumer = false, status = "final" },
}
ledger.connections_absent = { 4001 }

-- Section 3.4: the binding ids and names never move; the codes are pending H23.
ledger.inputs = {
	{ video = 1000, audio = 3000, name = "HDMI 1", pj = "31" },
	{ video = 1001, audio = 3001, name = "HDMI 2", pj = "32" },
	{ video = 1002, audio = 3002, name = "HDMI 3", pj = "33" },
	{ video = 1003, audio = 3003, name = "AV In", pj = "34" },
}

-- Section 3.5, in this order. Writable rows are frozen in name and type.
ledger.properties = {
	{ n = 1, name = "Driver Version", type = "STRING", writable = false },
	{ n = 2, name = "Debug Mode", type = "LIST", writable = true, items = { "Off", "On" }, default = "Off" },
	{ n = 3, name = "Status", type = "STRING", writable = false },
	{ n = 4, name = "Last Action", type = "STRING", writable = false },
	{ n = 5, name = "Attention", type = "STRING", writable = false },
	{ n = 6, name = "Power State", type = "STRING", writable = false },
	{ n = 7, name = "Current Input", type = "STRING", writable = false },
	{ n = 8, name = "Picture", type = "STRING", writable = false },
	{ n = 9, name = "Control Ports", type = "STRING", writable = false },
	{ n = 10, name = "Projector", type = "STRING", writable = false },
	{ n = 11, name = "Projector Address", type = "STRING", writable = false },
	{ n = 12, name = "MAC Address", type = "STRING", writable = false },
	{ n = 13, name = "MAC Address Override", type = "STRING", writable = true },
	{ n = 14, name = "PJLink Password", type = "STRING", writable = true, password = true },
	{ n = 15, name = "Found Projectors", type = "STRING", writable = false },
	{ n = 16, name = "Inputs", type = "STRING", writable = false },
}
-- Only if H7 shows a wake from both offs (V24); dev builds only.
ledger.properties_optional = {
	{ name = "Power Off Method", type = "LIST", writable = true,
		items = { "Standby (like the remote)", "Full shutdown (PJLink)" }, status = "pending H7" },
	{ name = "Dev Server", type = "STRING", writable = true, dev = true },
}

-- Section 3.6 (free to change later; sort_order on all, each unique).
ledger.actions = {
	{ order = 0, name = "Test Connection", command = "TestConnection" },
	{ order = 1, name = "Find Projector", command = "FindProjector" },
	{ order = 2, name = "Use This Projector", command = "UseThisProjector" },
	{ order = 3, name = "Use Previous Projector", command = "UsePreviousProjector" },
}

-- Section 3.7: ids final, sort_order = id, NAME in each description.
ledger.events = {
	{ id = 1, name = "Powered On", description = "When NAME is powered on and ready" },
	{ id = 2, name = "Powered Off", description = "When NAME is powered off" },
	{ id = 3, name = "Turned On Outside Control4", description = "When NAME is turned on outside Control4" },
	{ id = 4, name = "Turned Off Outside Control4", description = "When NAME is turned off outside Control4" },
	{ id = 5, name = "Power On Failed", description = "When a power-on of NAME fails" },
	{ id = 6, name = "Power Off Failed", description = "When a power-off of NAME fails" },
	{ id = 7, name = "Input Changed", description = "When the input of NAME changes" },
	{ id = 8, name = "Command Failed", description = "When a command to NAME fails" },
	{ id = 9, name = "Needs Attention", description = "When NAME needs attention" },
	{ id = 10, name = "Attention Cleared", description = "When nothing about NAME needs attention any more" },
}

-- Section 3.8: order final (AddVariable in OnDriverInit, read-only).
ledger.variables = {
	{ order = 1, name = "POWER_STATE", type = "STRING" },
	{ order = 2, name = "IS_ON", type = "BOOL" },
	{ order = 3, name = "CURRENT_INPUT", type = "STRING" },
	{ order = 4, name = "PICTURE_BLANKED", type = "BOOL" },
	{ order = 5, name = "ATTENTION", type = "STRING" },
}
ledger.variable_values = {
	POWER_STATE = { "Unknown", "Off", "Waking", "Starting", "On", "Turning Off", "Not Answering" },
	CURRENT_INPUT = { "HDMI 1", "HDMI 2", "HDMI 3", "AV In", "Android home or app", "Other", "Unknown" },
}

-- The coordinator's decisions of 2026-12-02 that the contract is being
-- corrected to: where a table of section 3 still has the old text, the spec
-- reads it as the new one, and says which corrections are still needed.
-- (1) The Android source is "Android home or app" everywhere.
ledger.contract_corrections = {
	{ section = "3.8", from = "Android", to = "Android home or app" },
	{ section = "3.9", from = "Android", to = "Android home or app" },
}

-- Section 3.9: names, types and LIST items final. Ids, statements,
-- descriptions and the BOOL texts are proposed (the contract names none);
-- TestCondition compares a BOOL's VALUE with true_text and false_text.
ledger.conditionals = {
	{ id = 0, name = "IS_ON", type = "BOOL", proposed = true, condition_statement = "Projector is on or starting",
		description = "NAME is on or starting is STRING", true_text = "True", false_text = "False" },
	{ id = 1, name = "POWER_STATE", type = "LIST", proposed = true, condition_statement = "Power State",
		description = "NAME Power State is LOGIC STRING",
		items = { "Off", "Waking", "Starting", "On", "Turning Off", "Not Answering", "Unknown" } },
	{ id = 2, name = "CURRENT_INPUT", type = "LIST", proposed = true, condition_statement = "Current Input",
		description = "NAME Current Input is LOGIC STRING",
		items = { "HDMI 1", "HDMI 2", "HDMI 3", "AV In", "Android home or app" } },
	{ id = 3, name = "PICTURE_BLANKED", type = "BOOL", proposed = true, condition_statement = "Picture is blanked",
		description = "NAME picture blanked is STRING", true_text = "True", false_text = "False" },
}

-- Section 3.10: names, parameters and LIST items final (Send Key's items
-- pending G1: only the keys G1 saw work ship). Each description says it acts
-- on the projector directly.
ledger.commands = {
	{ order = 0, name = "Picture Blank", param = "State", type = "LIST", items = { "On", "Off", "Toggle" },
		status = "final", description = "Set the picture blank of NAME to PARAM1 (acts on the projector directly)" },
	{ order = 1, name = "Send Key", param = "Key", type = "LIST",
		items = { "Up", "Down", "Left", "Right", "OK", "Back", "Menu", "Settings", "Home" },
		status = "pending G1", description = "Press PARAM1 on NAME (acts on the projector directly)" },
}

return ledger
