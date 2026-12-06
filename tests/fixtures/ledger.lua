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
-- Amended 2026-12-03 (V59): the frame as the build carries it before the
-- checks: the fallback audio frame with the eARC output 4001 declared, the
-- icon pair, properties 17 to 20 (their range and default compared with the
-- XML) and Use This Address among the actions. Second pass of the same
-- commit: each connection also carries its proxy binding, its three
-- audio/video/line flags and, for 6001, its ports' flags, all held to the XML.
-- Rows marked proposed = true are this ledger's proposal where the contract
-- names no value (conditional ids, the XML texts of events, conditionals and
-- commands): driver.xml takes them as written here.
--
-- Release 2.0 (docs/projector-driver-design.md, the contract of 2026-12-04,
-- #42, #43, #40): the frame of the new package awol_ltv3500.c4z, a new driver
-- on the projector proxy, since a released driver can never change its proxy
-- (O1 to O3; FUND 14_updating_released_drivers/_2). It is 1.0's frame item
-- for item (F3, F5), but for the rows that contract amends, which this ledger
-- lists in ledger.release_2_amends: the file (P1), the <name> (P2), the
-- control method, lower case (P4), the Composer icon pair, renamed after the
-- file (P6), the proxy (F1), the class of 5001, now reported (F2), and the
-- Navigator icons, declared (F4). An amended row holds
-- 2.0's value where 1.0's stood, and 1.0's value in ledger.release_1: the
-- spec holds the first to the 2.0 contract and driver.xml, and the second to
-- docs/v1-design.md section 3, which stays 1.0's contract, as does every row
-- 2.0 does not amend. From the first device of this package on, the frame is
-- frozen as 1.0's was (F5).
--
-- Amended 2026-12-06 (#68), beta 5: the one departure from F5. HDMI carries
-- both picture and sound, so the HDMI inputs' audio inputs 3000 to 3002 are
-- removed and audio_consumer_count goes from 4 to 1, although an update should
-- only add connections (FUND 14_updating_released_drivers/_2): the owner
-- accepted the risk, since nothing in the house project was bound to them.
-- The three rows are 1.0's (and betas 1 to 4's) in ledger.release_1.connections,
-- the count's 1.0 value is its row's release_1, the amendment is F6 of
-- ledger.release_2_amends, and inputs.lua keeps each old id as its HDMI row's
-- alias, which SET_INPUT still takes.

local ledger = {}

-- Section 3.1, with 2.0's file (P1), name (P2), control method (P4) and icon
-- pair (P6).
ledger.header = {
	file = "awol_ltv3500.c4z",
	name = "AWOL Vision LTV-3500 Pro Projector (community)",
	model = "LTV-3500 Pro (community driver, local network)",
	manufacturer = "AWOL Vision",
	creator = "c4-awolvision-driver",
	control = "lua_gen",
	-- Lower case: Composer shows the Control word only for a value it knows,
	-- and every value it knows is lower case (P4, #43).
	controlmethod = "ip",
	driver = "DriverWorks",
	composer_categories = "Audio/Video",
	minimum_os_version = "3.3.0",
	jit = "1",
	script = "driver.lua",
	documentation = "www/documentation.html",
	combo = false, -- removed (section 3.1)
	-- The icon pair (section 3.1, V55; docs/icons-design.md section 3): the
	-- header's <small> and <large> and the proxy's three attributes name the
	-- same two files under www/, renamed after 2.0's file (P6; 1.0's names
	-- are release_1's).
	image_source = "c4z",
	small = "images/devices_sm/awol_ltv3500_16.png",
	large = "images/devices_lg/awol_ltv3500_32.png",
}
-- Elements of <config> that are not declared (pending PTK2: the native
-- power delay).
ledger.config_absent = { "power_delay", "power_command_delay" }
-- Header elements 2.0 does not declare (P5): <search_type> does not decide
-- Composer's tag (research 11), and <replaces> would mark 1.0 obsolete for
-- every dealer (research 10 section 2).
ledger.header_absent = { "search_type", "replaces" }

-- F1: the projector proxy on 5001 (O1). Its binding, name and icon
-- attributes are 1.0's.
ledger.proxy = { binding = 5001, primary = "True", name = "AWOL LTV-3500 Pro", proxy = "projector",
	status = "final (O1, F1)", image_source = "c4z", small_image = ledger.header.small,
	large_image = ledger.header.large }

-- F4 (N1): the Navigator icons, declared inside <capabilities> in the
-- package's first build, so they cost no reboot. One <Icon> a size, in this
-- order, each a controller://driver/<the package's own file name>/ address
-- of a file under www/ (UI Button proxy capabilities, docs-driverworks-
-- proxyprotocol 104_ui_button_proxy_capabilities; research 12 section 3.3),
-- whose width and height are the PNG's.
ledger.navigator = {
	binding = 5001,
	element = "navigator_display_option",
	group = "display_icons",
	prefix = "controller://driver/awol_ltv3500/",
	icons = {
		{ size = 70, path = "icons/device/experience_70.png" },
		{ size = 90, path = "icons/device/experience_90.png" },
		{ size = 300, path = "icons/device/experience_300.png" },
		{ size = 512, path = "icons/device/experience_512.png" },
		{ size = 1024, path = "icons/device/experience_1024.png" },
	},
	status = "final (F4)",
}

-- 1.0's values of the rows 2.0 amends (docs/v1-design.md section 3, the 1.0
-- contract, says these), and the 2.0 contract's row for each amendment.
ledger.release_1 = {
	file = "awol_projector.c4z",
	name = "AWOL Vision LTV-3500 Pro (community)",
	controlmethod = "IP",
	proxy = "tv",
	proxy_status = "pending K12",
	-- 1.0's Composer icon pair (v1 section 3.1, V35 I3), on the header and the
	-- proxy as in 2.0; 2.0 renames both files after its own (P6).
	small = "images/devices_sm/awol_projector_16.png",
	large = "images/devices_lg/awol_projector_32.png",
	-- 1.0 declared no Navigator capability (pending K17, v1 V56).
	navigator_absent = { "navigator_display_option", "display_icons" },
	-- The audio inputs of the HDMI inputs, declared by 1.0 and by 2.0 betas 1
	-- to 4 (v1 section 3.3) and removed in beta 5 (#68, F6): with the
	-- ledger.connections columns, held to docs/v1-design.md section 3.3.
	connections = {
		{ id = 3000, type = 6, name = "HDMI 1", classes = { "HDMI" }, consumer = true, binding = 5001,
			audiosource = false, videosource = false, linelevel = true, status = "pending K13" },
		{ id = 3001, type = 6, name = "HDMI 2", classes = { "HDMI" }, consumer = true, binding = 5001,
			audiosource = false, videosource = false, linelevel = true, status = "pending K13" },
		{ id = 3002, type = 6, name = "HDMI 3", classes = { "HDMI" }, consumer = true, binding = 5001,
			audiosource = false, videosource = false, linelevel = true, status = "pending K13" },
	},
}
ledger.release_2_amends = {
	{ row = "P1", what = "file", from = ledger.release_1.file, to = ledger.header.file },
	{ row = "P2", what = "<name>", from = ledger.release_1.name, to = ledger.header.name },
	{ row = "P4", what = "<controlmethod>", from = ledger.release_1.controlmethod, to = ledger.header.controlmethod },
	{ row = "P6", what = "the Composer icon pair",
		from = ledger.release_1.small .. " and " .. ledger.release_1.large,
		to = ledger.header.small .. " and " .. ledger.header.large },
	{ row = "F1", what = "the proxy on 5001", from = ledger.release_1.proxy, to = ledger.proxy.proxy },
	{ row = "F2", what = "the status of 5001's class TV", from = "pending K12", to = "reported" },
	{ row = "F4", what = "navigator_display_option", from = "not declared", to = "declared" },
	-- After the contract (beta 5): `issue` marks an amendment the 2.0 contract may not carry yet; the spec
	-- reports it pending, not failed, until docs/projector-driver-design.md has its row.
	{ row = "F6", what = "the HDMI audio inputs 3000 to 3002, and audio_consumer_count",
		from = "declared, 4", to = "removed, 1", issue = 68 },
}

-- Section 3.2: declared with these values (the fallback audio frame of section
-- 3.12, which the build carries until the gate passes); `absent` ones never
-- declared.
ledger.capabilities = {
	{ name = "has_discrete_input_select", value = "True", status = "final" },
	{ name = "has_toad_input_select", value = "False", status = "final" },
	{ name = "has_audio", value = "False", status = "pending H30, H31, K19, K13" },
	{ name = "has_up_down_volume_control", value = "False", status = "pending H30, K19" },
	{ name = "has_discrete_mute_control", value = "False", status = "pending H31, K19" },
	{ name = "has_toggle_mute_control", value = "False", status = "pending H31, K19" },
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
	-- 3003 only (#68, F6); 1.0's 4 (3000 to 3003) is release_1's.
	{ name = "audio_consumer_count", value = "1", status = "final (#68)",
		release_1 = { value = "4", status = "pending K13" } },
	{ name = "audio_provider_count", value = "2", status = "pending K13" },
	{ name = "video_provider_count", value = "0", status = "final" },
}
ledger.capabilities_absent = { "throttled_vol_ms_rate", "has_feedback", "transports" }

-- Section 3.3. classes in the order the contract lists them; 4001 is declared
-- now (V53: adding it later changes a capability count and costs a reboot),
-- a 4001 that K20 shows cannot work being dropped before the first install.
-- Columns beyond the contract's table, all frozen with the connection (a
-- connection can be added later but never changed, FUND
-- 14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md):
--   binding       the `proxybindingid` attribute of the <connection> element, the
--                 proxy the connection belongs to (5001 on every connection but
--                 the proxy's own and the network's; section 3.3 Notes, "1000");
--   audiosource, videosource, linelevel
--                 the three flags every <connection> carries (XML 15_common_xml/
--                 _41-audiosouorce.md, _42-videosouorce.md, _43-linelevel.md). The
--                 contract's table names none, so these are this ledger's, set as
--                 the TV example of _34-connections.md sets them (an input is a
--                 line-level consumer, an output an audio source, the room output
--                 both) and held to the XML;
--   ports, port_flags
--                 6001's ports, in order, and the five flags of each (section 3.3:
--                 "each with auto_connect, monitor_connection, keep_connection and
--                 keep_alive False and suppress_connection_events True"), held to
--                 the contract's cell and to the XML.
ledger.connections = {
	-- F2: the class TV, as Control4's certified projector drivers declare it
	-- (REPORTED; the projector pages document none), read in Composer at B2.
	-- 1.0's status, pending K12, is release_1's.
	{ id = 5001, type = 2, name = "AWOL LTV-3500 Pro", classes = { "TV" }, consumer = false,
		audiosource = false, videosource = false, linelevel = false, status = "reported (F2; read at B2)",
		release_1 = { status = "pending K12" } },
	{ id = 6001, type = 4, name = "Projector Network", classes = { "TCP" }, consumer = true,
		audiosource = false, videosource = false, linelevel = true, ports = { 4352, 4660 },
		port_flags = { auto_connect = false, monitor_connection = false, keep_connection = false,
			keep_alive = false, suppress_connection_events = true },
		status = "pending K1" },
	{ id = 1000, type = 5, name = "HDMI 1", classes = { "HDMI" }, consumer = true, binding = 5001,
		audiosource = false, videosource = false, linelevel = true, status = "final" },
	{ id = 1001, type = 5, name = "HDMI 2", classes = { "HDMI" }, consumer = true, binding = 5001,
		audiosource = false, videosource = false, linelevel = true, status = "final" },
	{ id = 1002, type = 5, name = "HDMI 3", classes = { "HDMI" }, consumer = true, binding = 5001,
		audiosource = false, videosource = false, linelevel = true, status = "final" },
	{ id = 1003, type = 5, name = "AV In", classes = { "COMPOSITE" }, consumer = true, binding = 5001,
		audiosource = false, videosource = false, linelevel = true, status = "final" },
	-- No audio input of class HDMI: 3000 to 3002 went in beta 5 (#68, F6; release_1.connections).
	{ id = 3003, type = 6, name = "AV In", classes = { "STEREO" }, consumer = true, binding = 5001,
		audiosource = false, videosource = false, linelevel = true, status = "pending K13" },
	{ id = 4000, type = 6, name = "Optical Out", classes = { "DIGITAL_OPTICAL" }, consumer = false, binding = 5001,
		audiosource = true, videosource = false, linelevel = true, status = "pending K13" },
	{ id = 4001, type = 6, name = "HDMI 2 eARC Out", classes = { "HDMI" }, consumer = false, binding = 5001,
		audiosource = true, videosource = false, linelevel = true, status = "pending K13, K20" },
	{ id = 7000, type = 7, name = "Room Selection - Output", classes = { "VIDEO_SELECTION", "AUDIO_SELECTION",
		"AUDIO_VOLUME" }, consumer = false, binding = 5001,
		audiosource = true, videosource = true, linelevel = true, status = "final" },
}
-- A connection the contract marks "left out" (none now: 4001 is declared).
ledger.connections_absent = {}

-- Section 3.4: the binding ids and names never move; the codes are pending H23.
-- `audio`: the input's declared audio input (AV In's 3003 only, #68); `alias`:
-- 1.0's audio id of an HDMI input, no longer a connection, which SET_INPUT
-- still takes as that input (section 3.4's Audio id column is 1.0's).
ledger.inputs = {
	{ video = 1000, alias = 3000, name = "HDMI 1", pj = "31" },
	{ video = 1001, alias = 3001, name = "HDMI 2", pj = "32" },
	{ video = 1002, alias = 3002, name = "HDMI 3", pj = "33" },
	{ video = 1003, audio = 3003, name = "AV In", pj = "34" },
}

-- Section 3.5, in this order. Writable rows are frozen in name, type and range
-- (V60). A row may carry the columns the contract gives it and the XML is
-- compared with: `default`, `min` and `max` (RANGED_INTEGER) and `tooltip`
-- (the contract's text, section 3.5). Rows 13, 17 and 19 carry beta 4's labels (section 12 H5); 21 to 23 are
-- their hidden beta 3 rows. `v1_name` and `v1_default`: what docs/v1-design.md section 3.5 still says (H5 and H4
-- amend it there; the contract checks map the rows back), `tooltip_h5`: a tooltip H5 added that section 3.5 lacks.
-- Rows 18 and 19 are marked PENDING PTK1
-- and PTK2 in the XML and in the contract's Writable cell (`status`).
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
	{ n = 13, name = "MAC Override", type = "STRING", writable = true, v1_name = "MAC Address Override",
		tooltip_h5 = "Empty, or the projector's wired MAC address (00:00:5e:00:53:01), used for Wake-on-LAN instead of "
			.. "the learned one" },
	{ n = 14, name = "PJLink Password", type = "STRING", writable = true, password = true },
	{ n = 15, name = "Found Projectors", type = "STRING", writable = false },
	{ n = 16, name = "Inputs", type = "STRING", writable = false },
	-- `marker`: a check the XML marks beside the row though the contract's table has no pending cell
	-- for it. V46 ships the address flags off until K3 (and K8, K16, AFK1) set them, so this tooltip
	-- describes what the driver does only once they are on, and the XML says PENDING K3 here for the
	-- settling pull request to find. Rows 18 and 19 are found through `status` instead.
	{ n = 17, name = "Follow Address", type = "LIST", writable = true, items = { "On", "Off" },
		default = "On", marker = "K3", v1_name = "Find And Follow Address",
		tooltip = "On: the driver looks for the projector on the network when this device has no address, and "
			.. "follows it to a new address. Off: no search, no check and no change of the address. An address "
			.. "changed here under Connections is never overwritten." },
	{ n = 18, name = "Power On Delay (s)", type = "RANGED_INTEGER", writable = true, min = 0, max = 120, default = 0,
		status = "pending PTK1",
		tooltip = "Seconds after the projector first answers, in a power-on Control4 started, before Control4 is "
			.. "told it is on. 0 tells Control4 at once. Raise it only if something in the room needs the "
			.. "projector to count as on later. The Power State row and the Powered On event do not wait." },
	{ n = 19, name = "Input Delay (s)", type = "RANGED_INTEGER", writable = true, min = 0, max = 60,
		default = 0, status = "pending PTK2", v1_name = "Input Switch Delay (s)",
		tooltip = "Extra seconds to wait, after the projector takes commands, before the driver switches its "
			.. "input in a power-on. 0 switches as soon as a read shows the switch is needed." },
	{ n = 20, name = "Power-On Timing", type = "STRING", writable = false, default = "No power-on seen yet",
		v1_default = "No power-on seen since the driver started" },
	-- Beta 4 (the 2.0 contract's section 12 H5): beta 3's three writable rows under their old labels, with beta 3's
	-- type, items, range and default, declared after Power-On Timing so Director keeps each value across the update
	-- in place; hidden by the driver at every late init (`hidden`), carried into rows 13, 17 and 19 and kept in step.
	{ n = 21, name = "MAC Address Override", type = "STRING", writable = true, hidden = true,
		replaced_by = "MAC Override", tooltip = "Replaced by MAC Override; hidden, kept in step with it" },
	{ n = 22, name = "Find And Follow Address", type = "LIST", writable = true, items = { "On", "Off" },
		default = "On", hidden = true, replaced_by = "Follow Address",
		tooltip = "Replaced by Follow Address; hidden, kept in step with it" },
	{ n = 23, name = "Input Switch Delay (s)", type = "RANGED_INTEGER", writable = true, min = 0, max = 60,
		default = 0, hidden = true, replaced_by = "Input Delay (s)",
		tooltip = "Replaced by Input Delay (s); hidden, kept in step with it" },
}
-- Only if H7 shows a wake from both offs (V24); dev builds only.
ledger.properties_optional = {
	{ name = "Power Off Method", type = "LIST", writable = true,
		items = { "Standby (like the remote)", "Full shutdown (PJLink)" }, status = "pending H7" },
	{ name = "Dev Server", type = "STRING", writable = true, dev = true },
}

-- Section 3.6 (free to change later; sort_order on all, each unique). Amended
-- 2026-12-03: Use This Address is order 2 and the two after it move up.
ledger.actions = {
	{ order = 0, name = "Test Connection", command = "TestConnection" },
	{ order = 1, name = "Find Projector", command = "FindProjector" },
	{ order = 2, name = "Use This Address", command = "UseThisAddress" },
	{ order = 3, name = "Use This Projector", command = "UseThisProjector" },
	{ order = 4, name = "Use Previous Projector", command = "UsePreviousProjector" },
}
-- Actions declared in the frame whose handler is not in projector/actions.lua
-- yet, by command, with the reason. The spec holds actions.lua to the other
-- rows and reports these as pending; once actions.lua carries every row of
-- the ledger the entry is dead weight and the spec compares the whole list.
ledger.actions_dormant = {
	UseThisAddress = "its handler (ac:use_this_address, v1 section 4.17) lands with the address feature, agent P9, "
		.. "which adds the M.ACTIONS row, RUN.UseThisAddress and the handler together; until then a click is "
		.. "one debug line and no record, so no build of the frame alone is installed (V55, V67)",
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
