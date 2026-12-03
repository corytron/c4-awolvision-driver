# 05 · The Control4 side: building a first-class projector driver in DriverWorks

Research note for the AWOL Vision LTV-3500 Pro driver, written 2026-12-02. It is
read-only research: no code, no packets sent to any device. It covers the Control4
side only. The device protocols (PJLink, Wake-on-LAN, Android) and the real unit
are covered by the sibling notes in this folder. Where this note depends on one of
them, it says so and marks the claim **REPORTED** or **ASSUMED**.

## Summary

- **Proxy.** Control4 has two current display proxies, `tv` and `projector`.
  Each got its own documentation repository on 2026-11-30, and neither is
  deprecated anywhere. Their command and notification sets are almost the same.
  The `tv` proxy is the better-supported one: its capabilities are documented,
  and Snap One's maintained template code and JumpStart tool generate it. The
  `projector` proxy has no capability pages and no template in the current public
  template repository. **Recommendation:** `tv`, unless a two-skeleton probe on
  the house (P1) shows that `projector` gives Navigator or Composer something
  `tv` lacks. This choice is **permanent**: a released driver can never add,
  remove or change a proxy (FUND 14/_2). It is the first decision for the owner.
- **Commands and notifications.** Director sends `ON`, `OFF`, `SET_INPUT`
  (`INPUT` = the input binding id) and the volume, mute, navigation, number and
  transport commands to `ReceivedFromProxy`. The driver answers with `ON`, `OFF`,
  `INPUT_CHANGED {INPUT}`, `MUTE_CHANGED {MUTE}` and `VOLUME_LEVEL_CHANGED
  {LEVEL}` through `C4:SendToProxy(5001, ...)`. The proxy documentation is
  incomplete: plain `UP`/`DOWN`/`ENTER`/`MENU` are missing from both display
  proxies, but they exist in the other AV proxies, in the room's navigation set
  and in Snap One's TV template. The driver should handle the union and log
  anything unknown.
- **Unsolicited AV changes are ignored by the room** (PP 116/_1). A projector
  switched on, off or to another input with its own remote does not change the
  room. The driver tracks such changes in its own properties, variables and
  events. Any "room follows the projector" behaviour must be opt-in.
- **Networking, all documented and available on OS 3.x:**
  - PJLink over TCP 4352, on a static network binding 6001 that the dealer
    addresses in Composer's Network tab. The driver connects on demand
    (`C4:NetConnect`/`SendToNetwork`/`ReceivedFromNetwork`, delimiter CR) rather
    than holding the connection: PJLink projectors drop idle sockets
    (**REPORTED**). `C4:CreateTCPClient` is the fallback.
  - Wake-on-LAN with **`C4:SendWOL(mac, port)`**, a built-in call since 2.10.0
    (API 32/_22).
  - The MAC is learned with `C4:GetDeviceMAC(6001)` while the projector is awake
    (API 32/_7) and persisted.
  - Listening on UDP 4352 for PJLink Class 2 notifications with
    `C4:CreateServer(4352, "\r", true)` (API 33/_2). Only one driver on the
    controller can hold that port.
  - MD5 for PJLink authentication with `C4:Hash("MD5", ...)` (API 6/_9). That
    "MD5" is an accepted digest name is **ASSUMED**: the driver checks
    `GetSupportedDigests` at run time and keeps a pure-Lua fallback.
  - Do not use LuaSocket: Snap One is removing it (API 3/_7).
- **Power.** The driver owns the warm-up and cool-down sequencing. Snap One's
  template retries power (4 s × 3) and input (2 s, then 4 s, × 4), and notifies
  only once the device confirms. For a projector, the driver should keep a
  desired state (power and input), apply `SET_INPUT` once the projector is on,
  queue `ON` during cool-down, and expose Warming Up and Cooling Down as events,
  variables and conditionals.
- **Volume.** When an AVR or soundbar on eARC is the room's Video Audio End
  Point, the room sends volume there (C4DOC room connection types), not to the
  projector. Declare volume and mute capabilities only for what the projector's
  control channel can really do.
- **Minimum OS: 3.3.0**, the floor of the owner's other drivers. Every API above
  is 2.10.0 or older. OS 4.0 adds optional extras: the `from` argument of
  `ReceivedFromNetwork`, the source port of `SendBroadcast`, and the address
  argument of the UDP `ServerSend`. Nothing is required of 4.x.
- **Quality bar.**
  - The house set of properties (Driver Version, Debug Mode, Status, Online,
    Last Action), a documentation tab, and network status through
    `C4:SetBindingStatus`.
  - Stable ids for events, variables, conditionals and commands.
  - Retries and confirmations, discovery and MAC learning.
  - Snap One certification requires SDDP for IP devices. SDDP is on the device
    side, so this driver cannot be certified, but it can do better than SDDP with
    PJLink search.

**Confidence.** High on what the SDK documents: names, signatures and OS
versions, all cited. Medium on Director's run-time behaviour, the order and
spacing of `ON`/`SET_INPUT`, Room Off, and the Navigator differences between the
two proxies. Those are undocumented and need the probes of §10.

## Sources and markers

| Marker | Meaning |
|---|---|
| `API` | `~/c4-tools/reference/docs-driverworks-api/source/includes/` |
| `FUND` | `~/c4-tools/reference/docs-driverworks-fundamentals/source/includes/` |
| `XML` | `~/c4-tools/reference/docs-driverworks-xml/source/includes/` |
| `PP` | `~/c4-tools/reference/docs-driverworks-proxyprotocol/source/includes/`. Its introduction now says the content is deprecated and has been split into per-proxy repositories (PP 2_introduction/_1-INTRODUCTION.md). |
| `PPTV`, `PPPJ` | The current split repositories `github.com/snap-one/docs-driverworks-proxyprotocol-tv` (commit 909377f) and `-projector` (commit 0d86019), both pushed 2026-11-30. I diffed them against `PP`: only wording differs (descriptions, a `PATH DEV LIST`/`PREV DEV LIST` typo, what's-new boilerplate). No command, notification or capability was added or removed. |
| `COMMON` | `~/c4-tools/drivers-common-public/`, read for patterns only |
| `TPL` | Snap One template code, `github.com/snap-one/drivers-template-code-public` at commit 50eee83: `proxies/tv_proxy/*.lua`, `communication/network/*.lua`, `jumpstart_files/JumpStartConfig.json`. Read for patterns only; nothing copied. |
| `SDK` | `github.com/snap-one/docs-driverworks` at commit 78d0c5b: `sample_drivers/generic_tcp`, `universal_minidrivers/um_driver.xml` and `um_driver2.lua`, `driver_certification/`, `Jumpstart/SampleDriverFiles/AcmeTv.json` |
| `C4DOC` | Control4 Composer Pro dealer help at `docs.control4.com` (pages listed under Sources) |
| `HOUSE` | The owner's Hue project, `~/projects/c4-hue-driver` (`CLAUDE.md`, `src/hue_syncbox/driver.xml`, `docs/raw-stream-design.md`, `docs/syncbox-control4-research.md`). It holds results measured on the house controller (OS 3.4.3). |
| **REPORTED** | Taken from a web page or a sibling note, with the source named; not confirmed here |
| **ASSUMED** | Inferred; nothing in the docs confirms it; a probe or a sibling note must settle it |

Paths are abbreviated as `API 32/_22`, meaning
`API 32_serial_network_device/_22-SendWOL.md`.

---

## 1. Proxy choice

### 1.1 What exists

| Fact | Source |
|---|---|
| A `tv` proxy, with commands, notifications, capabilities and an events note | PP 28_tv_proxy_commands, 29_tv_protocol_notifications, 30_tv_capabilities, 30.5_tv_proxy_events |
| A `projector` proxy, with commands and notifications only. It has no capabilities folder and no events folder | PP 17_projector_protocol_notifications, 18_projector_proxy_commands |
| Both are current, with dedicated repositories as of 2026-11-30 | PPTV, PPPJ (GitHub, `gh api`) |
| Neither appears in any deprecation list. The only proxies ever deprecated are iPod and Load Controller (3.1.2) | PP 3_whats_new/_18-WhatwasNewin312.md |
| The SDK shipped templates for both TV and Projector in 3.1.0 | FUND 3_what's_new/_19-WHATWASNEWIN310.md |
| The current public template repository has `tv_proxy` and **no** projector template | TPL `proxies/` listing |
| JumpStart supports TV but not Projector as a proxy type | FUND 26.5_jumpstart/_2.5-DriverDesignation.md (the Proxies list) |
| A community BenQ projector driver (2019) declares the `projector` proxy, uses the TV capability names, and has a room binding 7000. One data point, low weight | **REPORTED**: github.com/scruzals/Berto `src/Berto_BenQ/driver.xml` |
| The proxy name goes in `<proxies><proxy proxybindingid="5001" ...>tv</proxy></proxies>`; `primary` and `name` are attributes | XML 15_common_xml/_31-proxies.md, _32-proxy.md; FUND 8_proxies_and_proxy_types/_1, _2 |

### 1.2 `tv` versus `projector`

| Aspect | `tv` | `projector` |
|---|---|---|
| Command set | ON/OFF, SET_INPUT, PULSE_INPUT, volume, mute, number keys, navigation START/STOP, channel, tone, CLOSED_CAPTION, SET_CHANNEL, TUNE_UP/DOWN | Nearly the same minus the channel and caption extras. Its list is visibly truncated: START_UP and START_RIGHT appear without the rest of the d-pad |
| Capabilities | Documented: `has_audio`, `has_discrete_input_select`, `has_discrete_volume_control`, `has_discrete_mute_control`, the tone controls, `has_discrete_channel_select`, `requires_channel_after_input` (PP 30/_1 to _10). Fuller examples in XML 15_common_xml/_33-capabilities.md | Undocumented. That the TV capability names apply is **ASSUMED** (the BenQ driver does so) |
| Snap One code support | Template (`TPL tv_proxy`): retries, ramps, mini-app inputs, PASSTHROUGH | None current |
| Mini-app (built-in apps) inputs | Shown working in TPL `tv_device_class.lua`: inputs whose class is `RF_MINI_APP` are recognised | Should work: any proxy that handles `SET_INPUT` qualifies (FUND 21_universal_minidrivers/_1-OVERVIEW.md). Not demonstrated |
| Dealer expectation | Usual for "laser TVs" and smart displays [**ASSUMED**] | The semantically obvious type for a projector [**ASSUMED**] |
| Navigator and Composer differences | Undocumented in both guides [**ASSUMED** small; probe P1] | Same |

**Recommendation: `tv`.** It is the documented and maintained path. The
LTV-3500 Pro behaves like a smart TV, with a built-in OS, speakers and inputs.
The TV template's mini-app handling is the route to the built-in apps (§5.4).
The decision should still be confirmed before the first release by probe P1:
install two skeleton drivers with identical Lua, one with each proxy, in a test
room, and compare Composer's device and programming views and the Navigator
(Watch menu, device controls, button bar). Choose `projector` if it shows
something the owner values (for example a projector-specific icon or
treatment) and costs nothing that `tv` provides.

Whatever is chosen is permanent. A new, removed or changed proxy needs a new
driver, or the project is corrupted (FUND 14_updating_released_drivers/_2).

### 1.3 Commands the driver receives

Director delivers proxy commands to `ReceivedFromProxy(idBinding, strCommand,
tParams)`, with `idBinding` = 5001 (API 25_proxy/_5). Programming's
device-specific commands and the Actions tab arrive in `ExecuteCommand`; actions
come as `LUA_ACTION` with `tParams.ACTION` (API 5_director_command/_1).

Below is the union the driver should handle. "Doc" means the display proxy pages
list the command. "Other" means it is documented for another AV proxy or for the
room. "TPL" means Snap One's TV template handles it.

| Group | Commands | Parameters | Source |
|---|---|---|---|
| Power | `ON`, `OFF` | none | Doc: PP 28/_26-OFF_.md, _27-ON_.md; PP 18/_26, _27. Their usage note says these exist so the device's power state shows in Composer and in Navigator's Devices list; everything else is the driver's job |
| Input | `SET_INPUT` | `INPUT` (the input binding id, 1000-1099 for video, 3000-3099 for audio), optional `OUTPUT`; from 3.4.2 also `PREV_DEV_LIST` (the ordered upstream devices) | Doc: PP 28/_55 SETINPUT.md; PP 18/_54; PP 3_whats_new/_7-WHATSNEWIN342.md |
| Input | `PULSE_INPUT` (cycle), `INPUT_TOGGLE` (TPL), `TV_VIDEO` | none | Doc: PP 28/_41, _100; TPL `tv_proxy_commands.lua` |
| Input | `SET_DEFAULT_INPUT` (`InputBindingID`, optional output), `GET_DEFAULT_INPUT` (sent at proxy start-up) | | Doc: PP 28/_54, _7. How to answer GET_DEFAULT_INPUT is not documented, so ignore it [**ASSUMED**] |
| Output | `DISCONNECT_OUTPUT` | output binding id, `PREV_DEV_LIST` | Doc: PP 28/_4 |
| Volume | `PULSE_VOL_UP`, `PULSE_VOL_DOWN`, `START_VOL_UP`, `START_VOL_DOWN`, `STOP_VOL_UP`, `STOP_VOL_DOWN`, `SET_VOLUME_LEVEL` (`LEVEL`, output) | `OutputBindingID` (4000+) | Doc: PP 28/_44, _45, _60, _80, _81; STOP_VOL_* in TPL and PP 24 |
| Mute | `MUTE_ON`, `MUTE_OFF`, `MUTE_TOGGLE` | output binding | Doc: PP 28/_13 to _15 |
| Tone | `SET_BASS_LEVEL`, `SET_TREBLE_LEVEL`, `SET_BALANCE`, `LOUDNESS_*`, and their PULSE/START/STOP forms | output binding | Doc: PP 28 (the remainder). Declare them unsupported (§2.3) |
| D-pad | `UP`, `DOWN`, `LEFT`, `RIGHT`, `ENTER`, and `START_*`/`STOP_*` for each direction | none | `START_`/`STOP_` forms: Doc PP 28/_69 to _97. Plain pulses: Other (PP 16_dvd_player_proxy_commands, PP 24_satellite_receiver_proxy_commands) and TPL |
| Menu keys | `MENU`, `BACK`, `CANCEL`, `INFO`, `GUIDE`, `EXIT`, `HOME`, `SETTINGS`, `RECALL`, `PAGE_UP`, `PAGE_DOWN` and their START/STOP forms | none | BACK, CANCEL, INFO, RECALL, PAGE_*: Doc. MENU, GUIDE: Other. EXIT, HOME, SETTINGS: TPL only |
| Number pad | `NUMBER_0` to `NUMBER_9`, `STAR`, `POUND`, `DASH`, `HYPHEN` | none | Doc: PP 28/_16 to _25, _62, _31, _3, _8 |
| Transport | `PLAY`, `PAUSE`, `STOP`, `RECORD`, `SKIP_FWD`, `SKIP_REV`, `SCAN_FWD`, `SCAN_REV`, `START_SCAN_*`, `STOP_SCAN_*` | none | START_SCAN_*: PP 18/_72, _73. The rest: Other (PP 16, PP 24) and TPL |
| Colour keys | `PROGRAM_A` to `PROGRAM_D` | none | TPL only |
| Channel | `SET_CHANNEL` (`CHANNEL`, `BANDTYPE`), `PULSE_CH_UP`/`DOWN`, `START_CH_*`/`STOP_CH_*`, `TUNE_UP`/`DOWN`, `PRESET_*`, `SEARCH_*` | | Doc. Not applicable; declare no channel capability |
| Picture | `PULSE_ASPECT_RATIO`, `PIP`, `CLOSED_CAPTION` (TPL spells it `CLOSED_CAPTIONED`) | | Doc: PP 28/_34, _30, _2.5 |
| AVGen leftovers | `EMIT_CODE`, `EMIT_MACRO`, `SET_UP_DOWN_SWAP` | | Doc. Ignore |
| Pass-through | `PASSTHROUGH` with `PASSTHROUGH_COMMAND` = the original command | | TPL `PrxPassthrough`; SDK `um_driver2.lua`. Used by mini-apps in passthrough mode (§5.4) |
| Room navigation set | UP, DOWN, LEFT, RIGHT, PAGE_UP, PAGE_DOWN, CANCEL, GUIDE, ENTER, BACK, START_ and STOP_ of each | | API 22_miscellaneous/_6-Exit_Navigation.md (what a room forwards to its on-screen device) |

Rule: handle the table, log any other command at debug level, and never fail on
an unknown name. The guides are visibly incomplete, so a Navigator may send a
name that no page lists.

### 1.4 Notifications the driver sends

`C4:SendToProxy(5001, name, params)` sends a NOTIFY because the binding is 1000
or above (API 25_proxy/_6). Parameter values go as strings, as the template
does.

| Notification | Parameters | When | Source |
|---|---|---|---|
| `ON` | none | The projector is confirmed on, or committed to warming up (§4.4) | PP 29/_9; PP 17/_9 |
| `OFF` | none | The projector is confirmed in standby (or cooling, §4.4) | PP 29/_8; PP 17/_8 |
| `INPUT_CHANGED` | `INPUT` = the **binding id** of the active input | Once the device reports the input | PP 29/_5; PP 17/_5; TPL `NOTIFY.TV_INPUT_CHANGED` |
| `MUTE_CHANGED` | `MUTE` = "true"/"false" | Once confirmed | PP 29/_7; TPL |
| `VOLUME_LEVEL_CHANGED` | `LEVEL` (the doc table also names `OutputBindingID`) | Only if a level is known | PP 29/_11; TPL sends `LEVEL` only |
| `AUDIO_PARAMETER_CHANGED`, `BASS_`/`TREBLE_`/`BALANCE_LEVEL_CHANGED`, `LOUDNESS_CHANGED`, `CHANNEL_CHANGED` | | Not used | PP 29 |
| `CAPABILITIES_CHANGED` | none | Not documented in PP; the template has it | TPL `tv_proxy_notifies.lua` [treat as unsupported] |
| `UPDATE_TRANSPORTS_SUPPORTED`, `_BUTTONS`, `_DASHBOARD_SMALL`, `_DASHBOARD_LARGE` | `replace`, or `add` with `position`, or `remove` | To change the Navigator button bar at run time | PP 31.5_dynamic_transport_controls/_5 |

The doc tables and the template disagree on case: the doc writes `Level`, the
template sends `LEVEL`. Follow the template, which is Snap One's shipping code,
and record the real shapes in probe P2.

---

## 2. `driver.xml` for a display

The full skeleton is in §8. This section gives the reasoning.

### 2.1 Capabilities that matter

Names are from PP 30_tv_capabilities, XML 15_common_xml/_33-capabilities.md
(a TV example), TPL `JumpStartConfig.json` and PP 116/_4. The values are a
proposal; anything marked "(device)" waits on the PJLink/Android research.

| Capability | Proposed | Why |
|---|---|---|
| `has_discrete_input_select` | True | PJLink `INPT` selects an input directly (**REPORTED**, PJLink note) |
| `has_toad_input_select` | False | Appears in Snap One's examples, never explained [**ASSUMED**: a toggle/cycle flag] |
| `has_audio` | True if the unit has speakers (device) | Lets the projector be a Video Audio End Point when no AVR exists (§5.2) |
| `has_discrete_volume_control` | False unless a level can be set and read (device) | PJLink Class 2 offers volume steps, not levels (**REPORTED**) |
| `has_up_down_volume_control` | True if steps work (device) | |
| `has_discrete_mute_control`, `has_toggle_mute_control` | True if audio mute works (device) | PJLink `AVMT` 21/20 mutes audio only (**REPORTED**) |
| `has_discrete_channel_select`, `has_channel_up_down`, `requires_channel_after_input` | False | No tuner |
| bass, treble, balance and loudness, both forms | False | |
| `video_consumer_count`, `audio_consumer_count`, `audio_provider_count`, `video_provider_count` | equal to the connections declared (§2.2); video provider 0 | XML 15/_33 example |
| `throttled_vol_ms_rate` | 400 to 750 (probe) | The OS 3 volume slider sends every 750 ms by default; the capability changes that; below 200 is not recommended (PP 116/_4). Our volume rate is bounded by the PJLink round trip |
| `transports` (`supported`, `button_bar`, `dashboard`) | DPAD and, if the built-in OS is a source, PLAY/PAUSE etc. | Navigator buttons for AV drivers, OS 3.2.3+ (PP 31.5/_1 to _4). That display proxies honour it is [**ASSUMED**] |
| `has_feedback` | omit | Appears only in the receiver/tuner example; its meaning for TVs is undocumented |

No `has_toslink`-style capability exists for display proxies. Audio outputs
are declared as connections (type 6, ids from 4000) and counted by
`audio_provider_count` (FUND 11/_1; PP 30.5/_0; XML 15/_34).

### 2.2 Connections

Binding id ranges: control 1-999, video in 1000-1099, video out 2000-2999,
audio in 3000-3099, audio out 4000-4999, proxy 5000-5999, network 6000-6999,
room 7000-7999 (FUND 11_connections/_1-OVERVIEW.md). Connection types: 1
control, 2 proxy, 4 network, 5 video, 6 audio, 7 room (FUND 11/_1).

| Id | Type | Name | Classes | Consumer | Notes and source |
|---|---|---|---|---|---|
| 5001 | 2 | the proxy | `TV` | False | One per proxy; Director makes it when the device is added (FUND 11/_6; XML 15/_34 uses class `TV` for the TV proxy). The BenQ projector driver also uses class `TV` [**REPORTED**] |
| 6001 | 4 | PJLink (TCP 4352) | `TCP`, port 4352 | True | §3.1. The port options are in §8 |
| 1000, 1001, 1002 | 5 | HDMI 1, HDMI 2, HDMI 3 (device) | `HDMI` | True | Video inputs, `proxybindingid="5001"` (XML 15/_34) |
| 3000, 3001, 3002 | 6 | HDMI 1, HDMI 2, HDMI 3 | `HDMI` | True | Audio inputs **with the same names** as the video inputs: the template pairs an audio input to the video input of the same name (TPL `tv_device_class.lua`, `InitialSetup`) |
| 4000 | 6 | HDMI eARC Out (device) | `HDMI` [**ASSUMED**: what an AVR's ARC input matches] and possibly `DIGITAL_OPTICAL` if there is a TOSLINK port | False | Audio outputs must start at 4000 or the proxy events misbehave (PP 30.5_tv_proxy_events/_0-HEADER.md) |
| 4001 | 6 | Optical Out (device, if present) | `DIGITAL_OPTICAL` | False | Only if the hardware has one |
| 7000 | 7 | Room Selection | `VIDEO_SELECTION`, plus `AUDIO_SELECTION` and `AUDIO_VOLUME` if `has_audio` | False | Composer's auto-binding for TV and receiver drivers requires id 7000 (PP 116/_2) |
| 3101 … 31nn | 5 | Built-in App 1 … | `RF_MINI_APP` | True | Only if the built-in OS can launch apps (§5.4). The minidriver sample numbers them from 3101 (FUND 21/_1; SDK `um_driver.xml`); JumpStart starts mini-apps at 3100 (TPL JumpStartConfig) |
| 1 | 1 | IR (optional) | IR (class name **ASSUMED** `IR_OUT`, matching the controller side seen in API 32/_10) | True | §2.5 |

The on-screen binding (id 7500, class `ONSCREEN_SELECTION`) lets a receiver
carry the legacy on-screen Navigator (API 19_media_management_miscellaneous/_1).
A projector has no reason to declare it.

Inputs above x099 fire no events, variables or conditionals for receiver and
TV proxies (SDK `um_driver.xml`, a comment). So real inputs stay within
1000-1099, and the mini-app range is accepted as a binding range only.

### 2.3 How input connections map to `SET_INPUT`

`SET_INPUT` names the **binding id** of the input on the path Director chose,
not a device input code (PP 28/_55). The driver needs a fixed table from
binding id to device input, for example 1000 → PJLink `INPT 31` (**REPORTED**:
the input codes come from the PJLink note and, on the unit, from `INST?`):

- Video and audio ids of the same port map to the same device input. A
  `SET_INPUT` for 3001 and one for 1001 both mean "HDMI 2"; switch once and
  confirm each [**ASSUMED**: whether Director sends one message or two, probe P2].
- The notification reports the binding id back: `INPUT_CHANGED {INPUT = 1001}`
  (PP 29/_5).
- `C4:GetBoundProviderDevice(proxyDeviceId, 1000 + n)` gives the source bound
  to each input, for a read-only "HDMI 2: Apple TV" property
  (API 32_serial_network_device/_4). Not in OnDriverInit (FUND 28/_2).
- If the unit renames or reorders inputs across firmware versions, the table
  stays in the driver's own data, keyed by binding id; a dealer override
  property per input is offered only if the PJLink note shows codes vary.

### 2.4 Network connection: TCP 4352, and whether a second port or UDP can be declared

- A network connection is type 4, consumer True, class `TCP` with a `<ports>`
  block (FUND 11/_1; API 32/_29-SampleTCPConnection.md).
- Port options: `auto_connect`, `monitor_connection`, `keep_connection`,
  `keep_alive`, `suppress_connection_events`, and `delimiter` in hex, here
  `0d` (API 32/_29; FUND 11/_1). With a delimiter, Director holds data back until
  it arrives (FUND 11/_1).
- **A second port and UDP can be declared on the same connection.** Snap One's
  own TV example puts TCP 20060, TCP 80 and UDP 9 (the WOL port) in one
  network connection (XML 15_common_xml/_34-connections.md, _46-ports.md).
  A separate connection of class `UDP` is also documented, with
  `SendToNetwork`/`ReceivedFromNetwork` working as for TCP (FUND 11/_7).
- For this driver only TCP 4352 needs XML. WOL (`C4:SendWOL`) and the Class 2
  listener (`C4:CreateServer`) need no binding (§3.3). Dynamic UDP bindings
  for search are created in Lua (§3.3).

### 2.5 IR and serial as alternatives

- IR: codes go in `<config><irsection><ircodes><ircode>` (`id`, `name`,
  `transmit`, `repeatcount`, `delayafter`, `pattern`) and are sent with
  `C4:SendIR(binding, codeId)`, or held with `SendIRStart`/`SendIRStop`
  (XML 15/_58 to _67; API 11_ir/_1 to _3).
  - Use: a fallback for keys the network cannot send (d-pad, menu). The JVC
    driver on DriverCentral does exactly this with eight IR-only keys
    (**REPORTED**, its documentation PDF).
  - Optional: the driver works without an IR binding.
- Serial: an `RS_232` control binding with `<serialsettings>` (FUND 11/_3).
  Only if the unit has a serial port (vendor research).
- Power management elements (`power_management_method`, `power_command_delay`,
  `power_delay`, `power_command_needed`) exist in `<config>`, but their
  descriptions are empty (XML 15/_53 to _56). Composer's power management
  options (toggle, discrete, macros, power feedback, video sense, contact
  sensor, relay) are described for IR-type devices (C4DOC
  editing_power_management_options). Nothing documents Director delaying
  commands for a DriverWorks driver, so the driver does its own sequencing (§4).

### 2.6 What forces a controller restart, or a new driver, on update

| Change | Effect | Source |
|---|---|---|
| Lua only | Takes effect at once on update; best practice for fixes | FUND 14/_2; HOUSE `CLAUDE.md` |
| Add a connection | Allowed (add only); takes effect without a reboot on the house | FUND 14/_2; HOUSE |
| Remove or retype a connection | Not allowed: breaks the project | FUND 14/_2 |
| Add, remove or change a proxy | Not allowed: needs a new driver, or the project is corrupted | FUND 14/_2 |
| Any `<capabilities>` change | On the house, Composer asks to restart Director, and only a controller reboot from System Manager loads it | HOUSE `CLAUDE.md` ("Environment") |
| Switching PUC Lua and LuaJIT (`jit` attribute) | Director restart; state and properties are temporarily lost | FUND 7_driverworks_and_luajit/_1 |
| Events, variables, commands | Never remove or renumber; adding is safe | FUND 14/_2; API 36/_1 (variables keep their creation order) |
| Properties | Add and remove freely; do not retype | FUND 14/_2 |

So the proxy, the connections and the capabilities are the release-1 frame.
Probes P1 and P2 settle them before the first release, as the owner did for the
sync box (HOUSE `hue_syncbox/driver.xml`, "frozen" comments).

Do not use `<replaces>` to supersede AWOL's driver. It silently removes the
named driver from the project and marks it obsolete in Composer's database
(XML 15_common_xml/_33.5-replaces.md).

---

## 3. Networking API

### 3.1 TCP for PJLink: three documented routes

| Route | APIs | Since | Notes |
|---|---|---|---|
| **A. Static binding** in `driver.xml`, addressed by the dealer in Composer's Network tab | `C4:NetConnect(6001, 4352)`, `C4:SendToNetwork`, `ReceivedFromNetwork(binding, port, data[, from])`, `OnConnectionStatusChanged(binding, port, "ONLINE"/"OFFLINE")`, `OnNetworkBindingChanged(binding, isBound)`, `C4:GetBindingAddress(6001)` | 1.6.0 | API 32/_23, _20, _15, _27, _28, _2. The standard dealer workflow: the JVC driver asks the dealer for the IP under Connections → Network (**REPORTED**) |
| **B. Dynamic binding** made in Lua from an IP property | `C4:CreateNetworkConnection(id, ip, "TCP")`, `C4:NetPortOptions(...)`, `C4:NetConnect`, `C4:SetBindingAddress` | 1.6.0; 2.8.0 for NetPortOptions and SetBindingAddress | API 32/_1, _25, _16; SDK `generic_tcp`. Runs on the house (OS 3.4.3) for the Hue stream. Pitfalls found there: a reused binding id inherits or ignores the old connection, and a refused connect can be silent (HOUSE `docs/raw-stream-design.md` §0.2) |
| **C. Socket object** | `C4:CreateTCPClient()`, `:Connect(host, port)`, `:OnConnect`, `:OnRead`, `:ReadUntil("\r")`, `:Write`, `:OnDisconnect`, `:OnError`, `:Option("keepalive", true)`, `:Close()` | 1.6.0 | API 14_lua_tcp_client/_1 to _16. Plain TCP, which is all PJLink needs. Gives no Composer network status by itself |

PJLink shapes the choice (**REPORTED**: PJLink note; confirm there):
- the projector greets each new connection (`PJLINK 0` or `PJLINK 1 <seed>`);
- it answers one command at a time, with a CR terminator;
- it closes a connection that stays idle for about 30 s;
- in standby with network standby off, it may refuse connections or be unreachable.

Holding a Director-kept connection (`keep_connection`) against a device that
hangs up every 30 s would flap ONLINE/OFFLINE and churn reconnects. The
template's polling (every 30 s, three missed answers force a
disconnect/reconnect, TPL `network_com.lua`) suits devices that keep the
socket open.

**Recommendation.**
1. Declare the static binding 6001 (route A) so the dealer addresses the
   projector as usual, Director's network tools show it, and
   `C4:GetDeviceMAC(6001)` has a binding to ask about (§3.6).
2. Set `auto_connect`, `keep_connection` and `monitor_connection` False,
   `keep_alive` True, `suppress_connection_events` True, delimiter `0d`.
3. Connect on demand. One transaction queue: connect, read the greeting,
   authenticate, send one command, read one answer. Send the next command while
   the link is open, and let the projector close it (or `C4:NetDisconnect`)
   after idle.
4. Drive Composer's indicator with `C4:SetBindingStatus(6001, "online"/
   "offline")` from the transaction results. That API exists for connections
   that are not held open (API 32/_17); the template does the same
   (TPL `network_apis.lua`).
5. Keep route C behind the same transport interface, as a fallback if probe P4
   shows the NetConnect path misbehaving with a projector that hangs up or
   refuses. Read its address from `C4:GetBindingAddress(6001)`.

Route B would remove the Composer step, but dealers expect the Network tab.
Route B's one advantage, moving the address from Lua, is covered by
`C4:SetBindingAddress` on a static binding as well (API 32/_16: "statically
created connections (XML) as well as dynamic ones").

### 3.2 Reconnect and keepalive

- `OnConnectionStatusChanged` reports ONLINE/OFFLINE per binding and port
  (API 32/_27). `NetDisconnect` then `NetConnect` is the documented reconnect
  (FUND 23_command_handling_and_dropped_connections/_1; TPL `network_com.lua`).
- Commands sent while the device is unreachable are lost unless the driver
  queues them (FUND 23/_1). This is why §4 keeps a desired state.
- TCP keepalive: `KEEP_ALIVE`/`<keep_alive>` (API 32/_25, _29) or
  `:Option("keepalive", true)` on a socket (API 14/_11). It only detects dead
  peers, slowly: about 2 h of silence on the house (HOUSE
  `docs/offline-design.md`). PJLink's own poll (`POWR ?`) is the real liveness
  check.
- Backoff: grow from about 5 s to 60 s while unreachable, and keep polling
  slowly in standby. That WOL wakes the network side is a separate step (§4).
- `NetConnect`'s fourth argument and `SUPPRESS_CONNECTION_EVENTS` keep Director
  from firing OnDeviceOnline/Offline, which clear room media caches
  (API 32/_23; API 7_event/_8). Keep them suppressed.

### 3.3 UDP: Wake-on-LAN, broadcasts and listening

**Wake-on-LAN, built in.** `C4:SendWOL(macAddress[, port])`, available from
2.10.0, broadcasts a magic packet. The MAC may be written `00:0a:95:9d:68:16` or
`000a959d6816`, and the port defaults to 9 (API 32_serial_network_device/_22-SendWOL.md).
- Its listed limits: the device must support WOL, the MAC must be known, no
  Wi-Fi, local network only, no confirmation (API 32/_22).
- Snap One's template sends it five times in a row. Before 2.10 it fell back to
  a hand-built packet: six 0xFF bytes and the MAC repeated 16 times, sent over a
  dynamic UDP connection to 255.255.255.255 (TPL `network_com.lua`,
  `sendWOL`). That fallback is a useful second path if the unit listens on
  port 7 or needs a directed broadcast.

**Sending broadcasts.**
- `C4:SendBroadcast(payload, destinationPort[, sourcePort])`, from 2.10.0, uses
  the directed broadcast address of the subnet and falls back to
  255.255.255.255. The `sourcePort` argument is OS 4.0+ only (API 32/_18).
- Alternatively, a dynamic connection to 255.255.255.255 with
  `NetConnect(id, port, "UDP")` and `SendToNetwork`. Replies come back in
  `ReceivedFromNetwork` on that binding. This is how Snap One's SSDP module
  searches (COMMON `module/ssdp.lua`: `CreateNetworkConnection` to
  255.255.255.255, `NetConnect(..., 1900, 'UDP')`).
- For a PJLink Class 2 search (`%2SRCH`, answered by `%2ACKN=<MAC>`,
  **REPORTED** PJLink note), the second form receives replies on OS 3.x.
- If the projector answers to port 4352 rather than to the source port, set
  `MIRROR_UDP_PORT = true` in `NetPortOptions`, which makes the source port
  equal the destination port. It works on dynamic connections only (API 32/_25).
- On OS 3.x, `ReceivedFromNetwork` has no `from` argument (it was added in 4.0,
  API 32/_15), so the sender's IP must come from the payload or from the
  listener below.

**Listening on UDP 4352.** `C4:CreateServer(port, [delimiter], [useUDP],
[identifier])`, from 2.10.0, creates a UDP server socket when `useUDP` is true.
Data arrives in `OnServerDataIn(handle, data, address, port[, identifier])`
with the sender's IP and port, also on OS 3.x. The `identifier` argument was
added in 3.3.1. Close it with `C4:DestroyServer(port)`
(API 33_server_sockets/_2, _3, _5).
- That broadcast datagrams reach such a socket is **ASSUMED** (probe P5).
- `C4:ServerSend(port, payload, address)` replies over UDP; the `address` form
  is OS 4.0+ (API 33/_6).
- **Port conflict:** one controller port can be held by one listener.
  - A second instance of this driver (two projectors in one project), or another
    vendor's PJLink driver, cannot also bind 4352. `CreateServer` then returns
    false and an error string (API 33/_2).
  - Design: one listener per controller, owned by the first instance, that
    dispatches by sender IP to the instances. If that is too complex for
    release 1, Class 2 notifications are optional, polling stays the
    baseline, and a failed bind is shown in Status.
  - `C4:PortInUse(port)` (3.3.1+, API 9_helper/_13.5) can pre-check where
    available.

**No LuaSocket.** Snap One is "eliminating the use of LuaSocket" and moved UDP
features into the native APIs in 4.0 (API 3_whats_new/_7-WhatsNewin400.md).
The driver must not `require "socket"`.

### 3.4 MD5 for PJLink authentication

- `C4:Hash(digest, data, {return_encoding = "HEX", data_encoding = "NONE"})`,
  from 1.6.0, returns the hash or nil and an error (API 6_encryption/_9-Hash.md).
  The digest names come from `C4:GetSupportedDigests()`, which lists names and
  sizes (API 6/_8).
- That `"MD5"` is in that list is **ASSUMED**. The docs name MD5 among
  OpenSSL digests for `C4:Sign` (API 6/_13) and for UUID v3 (API 9/_19.5).
  The OS 4 move to OpenSSL 3.0 deprecated low-level ciphers, not hashes
  (API 3/_7).
- Plan:
  1. At start, check `GetSupportedDigests()["MD5"]`.
  2. Use `C4:Hash` when present.
  3. Otherwise use a small pure-Lua MD5. It needs 32-bit operations: the BitOp
     library is available to drivers (API 33_server_sockets/_2.5-createtlsserver.md
     says so), and under LuaJIT it is `bit` [**ASSUMED** under PUC Lua].
  4. A spec tests both against the RFC 1321 vectors.
- PJLink computes MD5 over the seed concatenated with the password, in lowercase
  hex (**REPORTED**, PJLink note).
- The password property is a PASSWORD-type property. It shows as asterisks but
  is not protected, so Snap One advises encrypting the driver
  (FUND 15_composerpro_interface_into_the_sdk/_1-PROPERTIES.md).
  - Our releases are public and unencrypted, so the password is visible to
    anyone who can print the driver's properties.
  - It could instead be kept with `C4:PersistSetValue(name, value, true)`,
    encrypted at rest (API 26.5_persistence/_4). Say so in the documentation.

### 3.5 Addressing and discovery

- **Dealer-set address.** On a static binding, the dealer identifies the device
  on Composer's Network tab. Director calls `OnNetworkBindingChanged(6001,
  true)` (API 32/_28), and `C4:GetBindingAddress(6001)` returns the address,
  not in OnDriverInit (API 32/_2; FUND 28/_2).
- **Moving the address from Lua.** `C4:SetBindingAddress(6001, ip)`, then
  `NetConnect` (API 32/_16).
- **SDDP** discovery is implemented by the device; using it requires Snap One's
  licensed SDK (SDK `sddp/README.md`). It is required for certification of
  IP-controlled drivers (SDK `driver_certification/`, overview PDF).
  - A non-SDDP projector cannot appear in Composer's SDDP discovery list
    [**ASSUMED**].
  - `C4:GetDiscoveryInfo(binding)` lists SDDP, DDDP and UPnP fields (API 32/_8).
    Director therefore keeps some UPnP discovery state. Whether Composer offers a
    UPnP-only device (an Android unit answering SSDP/DIAL) for identification is
    **ASSUMED** unknown.
- **mDNS.** There is no mDNS API. `NetConnect` accepts `MULTICAST` (API 32/_23),
  but a DNS-SD client would be our own code (HOUSE research).
- **What the driver can do itself:**
  1. A "Discover" action. It sends a PJLink `%2SRCH` broadcast (§3.3), lists
     the replies (MAC, and IP from the listener) and offers one for the dealer
     to set with a click. Never silently: the owner's rule "edge cases before
     automation" applies.
  2. Optional "re-find by MAC": after N failed contacts, search and, if the
     known MAC answers from a new IP, move the binding with
     `SetBindingAddress`. That acts on its own over the life of the system, so
     it is offered, not on by default, until the edge-case research rules on
     it.
  3. Recommend a DHCP reservation in the documentation.

### 3.6 Learning the MAC address

| Source | API or method | Limits |
|---|---|---|
| ARP while the projector is awake | `C4:GetDeviceMAC(6001)`, from 2.10.0. It returns nil when the controller's ARP table has no entry; an open connection makes an entry likely; a sleeping device makes one unlikely (API 32/_7) | Call it after each successful PJLink transaction; the template does this when it goes online (TPL `network_com.lua`, `getMAC`) |
| PJLink Class 2 | `%2ACKN=<MAC>` and `%2LKUP=<MAC>` carry the MAC (**REPORTED**, PJLink note) | Class 2 only |
| Dealer | A MAC property used when nothing is learned | Manual |

Persist the learned MAC (`C4:PersistSetValue`, API 26.5/_4) and show it
read-only. A learned MAC that changes (new unit, new Wi-Fi/Ethernet path) is
logged and shown, and the new one is used.

`C4:GetUniqueMAC()` is the controller's own MAC, not the device's (API 22/_20).

---

## 4. Power sequencing the Control4 way

### 4.1 What Director does

| Step | What is known | Source |
|---|---|---|
| A user picks a source in a room | Director's pathing finds the path from the source to the room's endpoints and sends on/off, source selection and switching commands to every driver on the path. The drivers answer with the notifications the guide gives | PP 116_proxy_and_protocol_best_practices/_1 |
| The display gets `ON` and `SET_INPUT` | Both arrive; their spacing is undocumented. The TV template expects `SET_INPUT` before the TV is on: its input retries restart the moment the TV reports power on | TPL `tv_device_class.lua` (`PowerFlagIs`); order and spacing [**ASSUMED**], probe P2 |
| Another source in the same room | A new `SET_INPUT`, no `OFF` | [**ASSUMED**] P2 |
| Room Off | `OFF` to the devices of the room's path | [**ASSUMED**] P2 |
| What Director waits for | Nothing documented: no timeout or retry on missing notifications. The template sends notifications only when the device confirms | PP 116/_1; TPL |
| Device power display | ON/OFF notifications set the power state shown in Composer and in Navigator's Devices list | PP 28/_26, _27 usage note |
| Room power and selection | The room's own variables: current selected device, current video device, power state, in-navigation, and others. `C4:RegisterVariableListener(roomId, id)` follows them | API 36_variable/_12, _10; ids by list order (1000 = selected device, per the example) |

### 4.2 The state machine

PJLink's `POWR ?` reports 0 standby, 1 on, 2 cooling, 3 warming (**REPORTED**,
PJLink note). Commands refused during warm-up or cool-down answer `ERR3`
(**REPORTED**). The driver keeps a **desired state** (power: on or off; input:
a binding id) and an **observed state**:

| Observed | Meaning | Entered by |
|---|---|---|
| `UNREACHABLE` | No TCP answer | Connect failures beyond the backoff threshold |
| `STANDBY` | `POWR=0` | Poll, or the end of cool-down |
| `WAKING` | WOL sent, waiting for the network | `ON` while unreachable and the MAC is known |
| `WARMING` | `POWR=3` | After `POWR 1` |
| `ON` | `POWR=1` | Poll |
| `COOLING` | `POWR=2` | After `POWR 0` |

Rules:
1. **ON.**
   - From `STANDBY`: send `POWR 1`.
   - From `UNREACHABLE`: send WOL (§3.3), poll fast (every 2 s) for a
     connection, then `POWR 1` if it is not already warming.
   - From `COOLING`: remember the desire and send `POWR 1` when standby is
     reached. This is the "refuse and retry" behaviour.
   - Give up after a configurable timeout (default 90 s [**ASSUMED**]): set
     Status, fire an event, and keep the desired state so that the next poll
     can still succeed.
2. **SET_INPUT.** Record the desired input at once.
   - When observed is `ON`: send `INPT` and read it back.
   - When observed is `WARMING` (or `ERR3` answers): wait, and apply when `ON`
     is first seen.
   - A newer `SET_INPUT` replaces an older one that has not been applied.
3. **OFF.**
   - From `ON`: `POWR 0`.
   - From `WARMING`: queue it (many projectors refuse off while warming,
     **ASSUMED** for this unit) and send it when `ON` is reached.
   - A later `ON` cancels a pending `OFF`, and the other way round. The last
     command wins.
4. **Duplicates.** Repeated `ON` or `SET_INPUT` (Director resends, or
   programming does) are absorbed by the desired state, so nothing is sent
   twice.
5. **Polling.**
   - Fast (2 s) during transitions.
   - Normal (15 to 30 s) when on, to catch factory-remote changes.
   - Slow (60 s) in standby, with backoff when unreachable.
   - Class 2 notifications, if bound, mark state changes at once, and polling
     confirms them. The template's own default interval is 30 s (TPL
     `network_com.lua`).

### 4.3 When to send ON, OFF and INPUT_CHANGED

- `ON`: when the projector enters `WARMING` or `ON`, so the device shows "on"
  while the picture comes up. The room's own power is the room driver's, not
  ours. The alternative, `ON` only at `POWR=1`, makes Composer show "off"
  during a warm-up that may be long. **Open question for the owner**; the
  default proposed here is "at warming".
- `OFF`: when it enters `COOLING` or `STANDBY` (same reasoning).
- `INPUT_CHANGED`: only after the device reports the input (`INPT ?`). Never
  echo the command. This follows the template's pattern (TPL `SetInput`,
  `PowerFlagIs`).
- For the device's own surfaces, the warm-up and cool-down states also go out as
  variables, properties and events (§4.5), so programming can wait for
  "projector on" before, say, lowering lights.

### 4.4 Changes made outside Control4 (factory remote, auto power-off, a power cut)

- The room ignores unsolicited AV notifications and does not run its pathing
  backwards. Snap One advises against a driver selecting sources or rooms by
  itself. If one does, the dealer must choose, through properties, which room
  it affects, and the behaviour must be opt-in (PP 116/_1).
- So by default the driver updates only its own state when the projector
  changes by itself: properties, variables, events such as "Turned Off Outside
  Control4", and the ON/OFF power display.
- Optional "Room follows projector power" (off by default). If the projector
  powers off by itself, the driver turns the chosen room off. The room command
  for that is **not documented** in the SDK: `ROOM_OFF` does not appear in any
  local doc. The only room commands documented are `CONTROL4` and
  `EXIT_NAVIGATION` (API 22/_6); `SELECT_VIDEO_DEVICE` and
  `SET_DEVICE_HIDDEN_STATE` appear in Snap One's minidriver sample (SDK
  `um_driver2.lua`). Verify the command on the house before relying on it
  (probe P7). The dealer can always do this in Composer programming with our
  "Turned Off Outside Control4" event, which needs no undocumented call.

### 4.5 What a dealer expects for programming

Ids and names are fixed at the first release (FUND 14/_2). Variables are added
in OnDriverInit, always in the same order (API 36_variable/_1; FUND 28/_2).
Events are declared in XML with fixed ids and fired with `C4:FireEvent` /
`FireEventByID` (API 7_event/_3, _4). Conditionals are answered by
`TestCondition(name, tParams)` (FUND 10_conditionals/_1, _4).

| Kind | Proposed |
|---|---|
| **Properties** (read-only unless noted) | Driver Version · Debug Mode (Off/On, writable; the house's turns itself off after 8 h) · Status · Online · Last Action (house set, HOUSE `hue_syncbox/driver.xml`) · Power State (Standby / Waking / Warming Up / On / Cooling Down / Unreachable) · Current Input · Projector Model · Firmware · PJLink Class · Light Source Hours · Error Status · MAC Address (learned) · HDMI n: <bound source> · writable: PJLink Password (PASSWORD), MAC Address Override, Wake-on-LAN (Automatic / Off), Power-On Timeout (s), Poll Interval (s), Status Notifications (Class 2) (On/Off), Room Follows Projector Power (Off / <room>) |
| **Variables** | POWER_STATE (STRING), IS_ON (BOOL), IS_WARMING (BOOL), IS_COOLING (BOOL), CURRENT_INPUT (STRING), CURRENT_INPUT_ID (INT), LIGHT_SOURCE_HOURS (INT), ERROR_STATUS (STRING), HAS_ERROR (BOOL), ONLINE (BOOL), AUDIO_MUTED (BOOL), PICTURE_MUTED (BOOL) |
| **Events** | Powered On · Powered Off · Warming Up · Cooling Down · Input Changed · Error Raised · Error Cleared · Light Source Hours Reached (threshold property) · Went Online · Went Offline · Turned On Outside Control4 · Turned Off Outside Control4 · Wake Failed |
| **Conditionals** | BOOL Is On · LIST Power State · LIST Current Input · NUMBER Light Source Hours · BOOL Has Error · BOOL Online. Dynamic conditionals are OS 4.1 only (FUND 3_what's_new/_5), so lists are static |
| **Commands** (programming) | Picture Mute On/Off/Toggle · Audio Mute On/Off/Toggle · Select Input (LIST; noted as bypassing Control4's pathing) · Wake (WOL) · Refresh Status. Sorted with `sort_order` (FUND 9_commands/_1) |
| **Actions** (Composer, set-up only) | Test Connection · Discover Projectors · Learn MAC Now · Forget Learned MAC (FUND 15/_6-ACTIONS.md) |

The JVC driver on DriverCentral, a benchmark, shows dealers expect "Warming Up"
and "Cooling Down" events, a lamp-hours threshold, and "offline after three
failed polls" (**REPORTED**, its documentation PDF). Its email notifications
are a cloud feature the house forbids ("no internet reliance"). Our equivalent
is the event, which the dealer can tie to Control4's own push notifications.

---

## 5. The pass-through pieces

### 5.1 Navigation keys: streaming stick versus projector menu

- In normal use, a room's d-pad and transport keys go to the **selected source**
  (the streaming stick's driver), not to the display. The room forwards the
  navigation set to the on-screen device only in "In Navigation" mode
  (API 22_miscellaneous/_6).
- The projector receives keys when it is itself the selected device: its
  built-in OS selected as a source (§5.4), through programming, or from the
  device's own controls in Navigator [**ASSUMED**: Navigator presents a
  display's keys; probe P1].
- With a mini-app selected and the device's "Passthrough Mode" On, the
  minidriver forwards every proxy command to the projector driver as
  `PASSTHROUGH` with `PASSTHROUGH_COMMAND` (FUND 21/_1; SDK `um_driver2.lua`;
  TPL `PrxPassthrough`).
- PJLink has no navigation keys (**REPORTED**, PJLink note). They need the
  Android channel (sibling note) or IR (§2.5). Without either, the driver must
  not advertise `DPAD` in `transports`.

### 5.2 Volume when an AVR or soundbar on eARC is the room's audio endpoint

- Composer's defaults: the Video Audio End Point is the first applicable device,
  replaced by a TV, then by a receiver. Video Volume slots can send volume to a
  device that is not an endpoint (C4DOC room_connection_types).
- So with an AVR bound from the projector's eARC output (4000 → AVR input), the
  AVR is the default audio endpoint and gets the volume. The projector driver
  receives no volume commands. Nothing in the driver needs to change for that.
- With the projector's speakers in use (no AVR), the projector is the endpoint
  and gets `PULSE_VOL_*` and `START_/STOP_VOL_*`. Implement START/STOP as a
  repeat at the PJLink step rate (as the template's ramp timers do,
  TPL `RampTimer`), bounded by `throttled_vol_ms_rate` (PP 116/_4).
- eARC: Control4 models audio one way, provider to consumer (FUND 11/_1). The
  return path is the projector's audio output bound to the AVR's input. The
  forward picture path runs from the AVR's HDMI output to a projector input if
  the AVR switches sources [**ASSUMED**, as the sync-box research did,
  HOUSE `docs/syncbox-control4-research.md` §1.6].

### 5.3 What the driver should and should not claim

| Claim | Only if |
|---|---|
| `has_audio` | The unit has speakers |
| Volume up/down | The control channel can step volume |
| Discrete volume and `VOLUME_LEVEL_CHANGED` | A level can be set **and** read back |
| Mute | Audio-only mute exists (PJLink `AVMT 21/20`, not `31`, which also blanks the picture, **REPORTED**) |
| D-pad, menu, transport in `transports` | A channel exists (Android or IR) |
| Mini-app inputs | The unit can launch an app by id |
| Channels, tone, loudness | Never |

A wrong claim puts dead controls in front of users. Capabilities cannot be
corrected without a controller reboot (§2.6), so leave out what is unproven
rather than add it hopefully.

### 5.4 The projector's built-in OS as a source

| Option | How | Cost |
|---|---|---|
| None | Sources are external only; the built-in OS is never selected | Simplest; the built-in apps are only reachable with the factory remote |
| One "Built-in" input | A video input bound to nothing. Whether a display with an unbound internal input appears in Watch is [**ASSUMED** no; probe P1] | Cheap, probably invisible |
| **Mini-app inputs** (`RF_MINI_APP`, 3101+) | Snap One's universal minidrivers (Netflix, YouTube, …) bind to these inputs. `SET_INPUT` with a mini-app input makes the driver read the minidriver's variable for this device type (`MINIAPP_TYPE`) and launch that app (FUND 21/_1; SDK `um_driver2.lua`; TPL `tv_device_class.lua`, `IsMiniAppBinding`) | Needs (a) an app-launch channel on the unit (Android research) and (b) a `SERVICE_IDS` key for this device type in Snap One's minidrivers. New keys are registered through Snap One's minidriver team (FUND 21/_1). Reusing an existing key whose values are Android package names is **ASSUMED** possible and is an open question |

This is the only route to a Watch-menu experience for the built-in apps that
matches Control4's own smart TVs. It is worth planning for in the release-1
frame, since connections can only be added later and the proxy never changes.
Until the Android research shows an app-launch channel, ship without mini-app
connections, and add them in a later release.

---

## 6. Minimum OS and compatibility

| API or feature used | Since | Source |
|---|---|---|
| `ReceivedFromProxy`, `SendToProxy`, `ExecuteCommand`, `NetConnect`/`SendToNetwork`/`ReceivedFromNetwork`, `OnConnectionStatusChanged`, `GetBindingAddress`, `CreateTCPClient`, `C4:Hash`, `SendIR`, `AddVariable`, `UpdateProperty` | 1.6.0 | API 25/_5, _6; 5/_1; 32/_23, _20, _15, _27, _2; 14/_1; 6/_9; 11/_1; 36/_1; 24/_5 |
| `OnDriverLateInit` | 2.5.0; its DIT argument 3.2.0 | API 22/_25.1 |
| `C4:SetTimer` | 2.7.0 | API 34_timer/_1 |
| `FireEvent`, `NetPortOptions`, `SetBindingAddress`, `GetDriverConfigInfo` | 2.8.0 | API 7/_3; 32/_25, _16; 22/_13 |
| `SendWOL`, `SendBroadcast`, `GetDeviceMAC`, `SetBindingStatus`, `CreateServer` (UDP), `PersistSetValue` | 2.10.0 | API 32/_22, _18, _7, _17; 33/_2; 26.5/_4 |
| `GetBindingsByDevice`, `GetNetworkBindingsByDevice` | 3.0.0 | API 32/_2.5, _10 |
| LuaJIT (`jit="1"`) | OS 3 | FUND 7/_1 |
| Dynamic transports | 3.2.3 | PP 31.5/_1 |
| DYNAMIC_LIST command parameters, `sort_order` | 3.3.0 | FUND 9/_1; HOUSE syncbox research §5 |
| `CreateServer` identifier, `PortInUse`, `C4Ping` | 3.3.1 | API 33/_2; 9/_13.5; 23.5_ping/_0 |
| lua-openssl | 3.4.1 | API 13.5_openssl/_0 |
| `PREV_DEV_LIST` | 3.4.2 | PP 3_whats_new/_7 |
| `ReceivedFromNetwork` `from`; `SendBroadcast` source port; `ServerSend` UDP address | 4.0.0 | API 32/_15, _18; 33/_6 |
| `GetBoundPartner`, `GetCapabilityById` | 4.0.0 | API 3_whats_new/_7 |
| Dynamic commands and conditionals, `GetRoomID` | 4.1.0 | FUND 9/_1, 3_what's_new/_5; API 3/_6 |

**Recommendation: `<minimum_os_version>3.3.0</minimum_os_version>`**, the same
floor as the owner's five Hue drivers (HOUSE `hue_syncbox/driver.xml`). Nothing
from 3.3.1 or later is required:
- create the server without an identifier;
- skip `PortInUse`, since a failed bind already reports an error;
- do not use `C4Ping`, since the PJLink poll is the reachability test;
- use nothing that needs `PREV_DEV_LIST`.

The few optional 4.x extras are reached through a version check
(`C4:GetVersionInfo`, API 5/_2) or by testing for the function, as the template
does for `C4.SendWOL` (TPL `network_com.lua`).

**OS 4 differences that touch this design:**
- OpenSSL 3.0, with low-level ciphers deprecated (API 3/_7). MD5 hashing is
  still expected [**ASSUMED**; checked at run time, §3.4].
- UDP gained a sender address, a source port and a reply address (API 3/_7).
- `GetText` is deprecated (API 3/_7). Not used.
- The proxy guide's what's-new pages end at 3.4.2 with nothing about display
  routing (PP 3_whats_new/). Routing on 4.x is therefore [**ASSUMED**] the same.
  The house runs 3.4.3; a 4.x test controller is an open question.

The `minimum_os_version` element is documented as part of Snap One's online
auto-update system (FUND 14/_1). Composer's handling of it for side-loaded
drivers is [**ASSUMED**] advisory, which is how the house uses it.

---

## 7. Quality bar

**What Control4 publishes:**
- Documentation tab. Either `www/documentation.rtf`, or Markdown rendered by
  Snap One's React assets (`<documentation file="www/documentation/index.html"/>`,
  `documentation.md` at the root of `www/`, images in `www/img`)
  (FUND 26_markdown_driver_documentation/_0). The house renders its own HTML
  with the changelog at the bottom (HOUSE `CLAUDE.md`).
- "Driver Version" as a read-only STRING property is Snap One's own example
  (XML 20_properties/_20-type.md).
- Initialisation discipline: what may run in OnDriverInit, and the rest in
  OnDriverLateInit, keyed on DIT_ADDING / DIT_STARTUP / DIT_UPDATING
  (FUND 28_api_specific_info/_2, _3).
- Handling dropped connections: heartbeats, re-sending commands that failed
  while offline (FUND 23/_1).
- Suppressing connection events (API 7/_8).
- Stable programming ids across updates (FUND 14/_2).
- Certification ("Connects with Control4"):
  - SDDP is required for IP-controlled devices;
  - submission of an unencrypted driver and two or three hardware samples;
  - testing against a per-product requirements agreement
  (SDK `driver_certification/`, overview PDF).
  Not reachable for a third-party driver of a non-SDDP device. The
  requirements list itself is not public.
- Icons: 16 and 32 px device icons, and for Navigator 70, 90, 300 (and 512,
  1024) px (FUND 19_driver_icon_management; FUND 21/_1; HOUSE `hue_syncbox`
  notes).

**House conventions to carry over (HOUSE):**
- the property set Driver Version / Debug Mode / Status / Online / Last
  Action;
- Debug Mode turns itself off;
- a changelog in the documentation tab;
- capabilities, proxies and connections frozen at release;
- one queue per device, confirm before notify;
- no cloud, no telemetry. Snap One's template counts metrics with
  `DataLakeMetrics` throughout (TPL); none of that belongs here.

**Concrete "visibly better than the vendor's" checklist** (the teardown note
will say which of these AWOL's driver lacks):
1. Power that really works from standby: WOL with a learned MAC, then PJLink.
2. `SET_INPUT` during warm-up is applied, not lost; `ON` during cool-down is
   retried.
3. Power and input feedback that follows the factory remote within one poll,
   with events for it.
4. Network status in Composer (`SetBindingStatus`), Status and Last Action rows
   in plain words.
5. PJLink password support (MD5), and a clear error when the password is wrong
   (`ERRA`, **REPORTED**).
6. Light-source hours and error status as properties, variables, events and
   conditionals.
7. Only the controls that work (§5.3).
8. Discovery by PJLink search as an action; a learned MAC shown.
9. A documentation tab: set-up steps for the projector's network standby and
   PJLink settings (from the vendor note), the Composer steps, and the
   changelog.
10. Parallel-safe two-instance behaviour (the UDP port, §3.3).

---

## 8. Proposed `driver.xml` skeleton (prose and tables)

**Header (`<devicedata>` children):**

| Element | Value | Source |
|---|---|---|
| `copyright`, `creator`, `manufacturer` | Owner / Apache-2.0 line with the non-affiliation note; "AWOL Vision" | HOUSE convention |
| `name`, `model` | "AWOL Vision Laser Projector"; "LTV-3500 Pro (PJLink)" | |
| `version`, `created`, `modified` | Git commit count; dates | HOUSE; FUND 14/_2 (bump version and date on every update) |
| `small`, `large` | `image_source="c4z"` icons in `www/` | FUND 19; HOUSE |
| `control` | `lua_gen` | XML 15/_28 says AV devices typically use `av_gen`. DriverWorks AV drivers in practice use `lua_gen`: the house sync box and the BenQ driver (**REPORTED**). The docs and practice disagree; follow practice |
| `controlmethod` | `IP` | XML 15/_29 |
| `driver` | `DriverWorks` | HOUSE |
| `minimum_os_version` | `3.3.0` | §6 |
| `composer_categories` | `Audio/Video` | XML 15/_100 |
| `proxies` | one: `tv` (or `projector`, §1.2), `proxybindingid="5001"`, `primary="True"`, `name` = the model name | XML 15/_31, _32 |
| `capabilities` | as in §2.1 | |
| `events`, `conditionals` (under `config`), `connections` | as in §4.5 and §2.2 | XML 7_xml_data_hierarchy |

**`<config>` children:**

| Element | Value |
|---|---|
| `script` | `file="driver.lua" jit="1"` (FUND 7/_1) |
| `documentation` | `file="www/documentation.html"` (XML 15/_70; HOUSE) |
| `properties` | §4.5 |
| `commands` | §4.5, each with `sort_order` |
| `actions` | §4.5 |
| `irsection` | only if the IR binding ships (§2.5) |

**Network connection 6001:**

| Child | Value | Why |
|---|---|---|
| `type` / `consumer` / `classname` | 4 / True / `TCP` | FUND 11/_1; API 32/_29 |
| `port/number` | 4352 | PJLink (**REPORTED**) |
| `auto_connect` | False | The driver connects on demand (§3.1) |
| `monitor_connection` | False | Director's polling would mark a closed-by-design socket down (FUND 11/_1) |
| `keep_connection` | False | No Director reconnect loop against a device that hangs up |
| `keep_alive` | True | Dead-peer detection while a transaction is open (API 32/_29) |
| `suppress_connection_events` | True | API 7/_8 |
| `delimiter` | `0d` | PJLink answers end with CR (**REPORTED**) |

**Other connections:** as in the §2.2 table. Release 1 ships 5001, 6001, the
HDMI video and audio inputs, 4000 (and 4001 if optical exists) and 7000.
Optional in release 1, each additive later: the IR binding 1 and mini-app
inputs 3101+.

---

## 9. Proposed module layout

The house layout is `src/<driver>/driver.lua` and `driver.xml`, modules in
subfolders, `src/common/` for shared ones, and busted specs against a fake C4
runtime (HOUSE `CLAUDE.md`). Each module below is pure Lua with its C4 calls
injected, so it is unit-testable.

| Module | Job | C4 APIs it may touch |
|---|---|---|
| `pjlink/codec.lua` | Build commands (`%1POWR 1\r`, `%2INPT ?`), parse answers and errors (`ERR1` to `ERR4`, `ERRA`), the greeting, the class, Class 2 notifications (`%2LKUP`, `%2POWR=`) | none |
| `pjlink/auth.lua` | Seed plus password to MD5 hex | `C4:Hash`, `C4:GetSupportedDigests`; pure-Lua MD5 fallback in `common/md5.lua` |
| `pjlink/transport.lua` | One transaction at a time: connect on demand, greeting, authentication, send, read to CR, timeout, idle close, backoff, binding status. Two back ends behind one interface: NetConnect (route A) and CreateTCPClient (route C) | `NetConnect`, `NetDisconnect`, `SendToNetwork`, `SetBindingStatus`, `GetBindingAddress`, `CreateTCPClient`, `SetTimer` |
| `pjlink/listener.lua` | Class 2 UDP on 4352: bind once per controller, dispatch by sender IP, report a bind failure | `CreateServer`, `DestroyServer` |
| `pjlink/search.lua` | `%2SRCH` broadcast and the `ACKN` collection for the Discover action | `CreateNetworkConnection` (255.255.255.255), `NetPortOptions` (`MIRROR_UDP_PORT`), `NetConnect` UDP, `SendToNetwork` |
| `wake.lua` | MAC learning, persistence, override; WOL (built-in, then a hand-built packet as fallback) | `GetDeviceMAC`, `PersistSetValue`/`PersistGetValue`, `SendWOL`, `SendBroadcast` |
| `power.lua` | The desired/observed state machine of §4.2: queueing, coalescing, timeouts, poll cadence | timers only, through injection |
| `inputs.lua` | Binding id ↔ name ↔ device input code; `INST?` results; bound-source names | `GetBoundProviderDevice` |
| `proxy.lua` | The `ReceivedFromProxy` dispatch table (§1.3), unknown commands logged; the notifications of §1.4; ramp repeat for START/STOP | `SendToProxy` |
| `surface.lua` | Properties, variables (in fixed order), events, conditionals (`TestCondition`), commands and actions | `UpdateProperty`, `SetPropertyAttribs`, `AddVariable`, `SetVariable`, `FireEvent` |
| `keys.lua` (later) | Navigation and transport keys over IR or the Android channel | `SendIR`, `SendIRStart`/`Stop` |
| `apps.lua` (later) | Mini-app `SET_INPUT` to app launch over the Android channel | `GetBoundProviderDevice`, `GetDeviceVariables` |
| `driver.lua` | Globals and glue: `OnDriverInit`/`LateInit`/`Destroyed`, `ReceivedFromProxy`, `ReceivedFromNetwork`, `OnConnectionStatusChanged`, `OnNetworkBindingChanged`, `OnServerDataIn`, `ExecuteCommand`, `OnPropertyChanged`, `TestCondition` | all of the above |
| `common/log.lua`, `common/dispatch.lua` and similar | Reuse the patterns of the owner's Hue `src/common/` where they fit; never Snap One code | |

The split follows the house rule of disjoint files per agent: codec, auth and
transport with their specs; power and inputs with their specs; proxy and
surface with their specs; wake, listener and search with their specs. The
coordinator owns `driver.lua`, `driver.xml` and the build.

---

## 10. Probes before the contract (dev loop on the house; no projector needed for P1 to P3, P6 and P7)

| Probe | Question | Settles |
|---|---|---|
| P1 | Two skeletons, `tv` and `projector` proxies, identical Lua. What do Composer (device tree, icon, programming actions, Room Navigator settings) and Navigator (Watch, device controls, button bar) show for each? | §1.2 proxy choice; §5.1 |
| P2 | Log every `ReceivedFromProxy` with parameters and times for: pick a source, switch source, Room Off, Director restart, the volume slider, mute. One `SET_INPUT` per path or two (audio and video)? Parameter case and types? | §1.3, §1.4, §2.3, §4.1 |
| P3 | Does a late or missing `INPUT_CHANGED` or `ON` change anything Director does? | §4.3 |
| P4 | Route A against the real projector: greeting, the 30 s idle close, connect refused or ignored in standby, `SetBindingStatus` display. Compare with route C | §3.1 |
| P5 | `CreateServer(4352, "\r", true)`: does it receive broadcast and unicast Class 2 notifications? `%2SRCH` replies with and without `MIRROR_UDP_PORT` | §3.3 |
| P6 | `C4:GetSupportedDigests()` on OS 3.4.3: is "MD5" listed, and does `C4:Hash("MD5", "", {return_encoding="HEX"})` give the RFC 1321 empty-string digest? | §3.4 |
| P7 | Which room command turns a room off from a driver (`ROOM_OFF`?), and is it safe? | §4.4 |
| P8 | `C4:GetDeviceMAC(6001)` right after a PJLink transaction, and an hour after standby | §3.6 |
| P9 | WOL from the controller: does `C4:SendWOL` wake the unit from its deepest standby, and on which port? (with the LAN-probe note) | §3.3, §4.2 |

---

## 11. Risks

1. **The proxy choice is irreversible** (FUND 14/_2). Choosing before P1 risks
   a second driver later.
2. **Capabilities are frozen in practice.** Each change needs a controller
   reboot from System Manager (HOUSE), so an over-claimed volume or d-pad stays
   wrong until a reboot is scheduled.
3. **Unsolicited state is ignored by rooms** (PP 116/_1). Users of the factory
   remote see a Control4 room out of step; this can only be documented and
   mitigated with opt-in programming.
4. **No network in deep standby.** If the unit kills its NIC in standby and WOL
   is off, unsupported, or the unit is on Wi-Fi, the driver cannot turn it on.
   `SendWOL` lists Wi-Fi as unsupported (API 32/_22). It needs the vendor and
   LAN notes, and an IR power fallback.
5. **MAC unknown at install** if the projector is off when the dealer adds it.
   `GetDeviceMAC` needs a live ARP entry (API 32/_7). Mitigation: a manual
   property, Discover, and learning at the first contact.
6. **UDP 4352 is single-owner per controller.** A second instance or another
   vendor's PJLink driver collides (§3.3).
7. **PJLink idle close versus Director-managed sockets.** This is why the design
   connects on demand. If route A misbehaves (P4), route C is the fallback.
8. **MD5 availability** in `C4:Hash` is unverified (P6). The pure-Lua fallback
   needs the bit library.
9. **Password exposure.** PASSWORD properties are not protected and our driver
   is not encrypted (FUND 15/_1).
10. **Incomplete proxy docs.** Commands missing from the pages (UP, ENTER, MENU…)
    may arrive. The dispatcher must tolerate any name. The projector proxy's
    capabilities are undocumented.
11. **Inputs above x099** fire no events, variables or conditionals for TV and
    receiver proxies (SDK `um_driver.xml`). Keep real inputs in 1000-1099.
12. **Mini-apps depend on Snap One.** A `SERVICE_IDS` key for this device type
    is registered through Snap One (FUND 21/_1). Without one, the built-in apps
    stay outside Control4's Watch menu.
13. **Undocumented Director behaviour.** The order and spacing of `ON` and
    `SET_INPUT` and the Room Off behaviour are inferred from the template, not
    documented (§4.1).
14. **`<replaces>` misuse** would silently delete AWOL's driver from a project
    (XML 15/_33.5).
15. **Licensing.** Snap One's template and common code may be read, never
    copied (HOUSE `CLAUDE.md`). Several patterns here (retry counts, the WOL
    packet, mini-app lookup) must be re-expressed, not transcribed.

## 12. Open questions for the owner

1. **Proxy:** `tv` (recommended) or `projector`, after probe P1? It is fixed for
   good at the first release.
2. **ON notification timing:** at warm-up start (recommended, Composer shows
   "on" at once) or only when fully on?
3. **Room follows projector power:** offer the opt-in at all? If so, is it
   acceptable to rely on a room command that the SDK does not document (P7), or
   should only the "Turned Off Outside Control4" event exist, for dealer
   programming?
4. **Built-in apps:** plan mini-app inputs for a later release (connections are
   add-only, so they can come later), or never?
5. **Audio:** in the house, does sound go to an AVR or soundbar over eARC, or to
   the projector's speakers? This decides what volume capabilities are worth
   declaring before release 1.
6. **IR:** is there an IR emitter or a controller IR port near the projector,
   for the keys PJLink cannot send?
7. **Address:** the Composer Network tab (recommended) or an IP property?
   Should "re-find by MAC" exist as an offered action only, or never?
8. **Minimum OS:** 3.3.0, as the Hue drivers (recommended), or 3.3.1 to use
   `PortInUse` and the server identifier freely?
9. **A 4.x test controller:** none is available on the house. Is a 4.x
   confirmation required before 1.0, or is "documented APIs only" enough?

## Sources

- Snap One DriverWorks SDK under `~/c4-tools/reference/` (paths in the markers).
- Snap One per-proxy guides: https://github.com/snap-one/docs-driverworks-proxyprotocol-tv
  (909377f), https://github.com/snap-one/docs-driverworks-proxyprotocol-projector (0d86019).
- Snap One template code: https://github.com/snap-one/drivers-template-code-public
  (50eee83): `proxies/tv_proxy/`, `communication/network/`,
  `jumpstart_files/JumpStartConfig.json`.
- Snap One SDK repository: https://github.com/snap-one/docs-driverworks (78d0c5b):
  `sample_drivers/generic_tcp/`, `universal_minidrivers/`, `driver_certification/`
  (Connects with Control4 Certification Overview PDF), `sddp/README.md`,
  `Jumpstart/SampleDriverFiles/AcmeTv.json`.
- Snap One common library, read only: `~/c4-tools/drivers-common-public/module/ssdp.lua`.
- Control4 Composer Pro help:
  https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/room_connection_types.htm,
  https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/editing_power_management_options.htm,
  https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/guidelines_for_creating_device.htm
  (IR and Driver Wizard guidance only; nothing projector-specific).
- Benchmarks (REPORTED): the JVC LX-NZ-30 Control4 driver documentation,
  https://drivercentral.io/images/companies/1/JVC/documentation.pdf; the community
  BenQ driver, https://github.com/scruzals/Berto (`src/Berto_BenQ/driver.xml`).
  The Chowmain PJLink, Sony and Epson projector driver pages could not be
  fetched (404 or 403).
- The owner's Hue project, read only: `CLAUDE.md`, `src/hue_syncbox/driver.xml`,
  `docs/raw-stream-design.md`, `docs/syncbox-control4-research.md`,
  `docs/offline-design.md`.
