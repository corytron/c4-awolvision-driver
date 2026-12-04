# 09 · The `projector` proxy: what changes if the driver becomes a projector

Research note for the AWOL Vision LTV-3500 Pro driver, written 2026-12-04, after
the owner's request: "I'd like it to be a projector driver if workable". It is
read-only research: no code changed, nothing installed, no packet sent to any
device. It settles five things: (1) every documented difference between the
`tv` and `projector` proxies; (2) what Composer, Navigator and Halo remotes show
for each; (3) whether a released driver can change its proxy, and what
identifies a driver for an update in place; (4) what the Lua must change; (5) a
recommendation.

## Summary of findings

- **The documented difference is small.** Both proxies take the same family of
  commands and send the same eleven notifications. The `projector` pages list 80
  commands, the `tv` pages 100: the `tv` pages add channel, caption, tuning and
  both halves of several holds (the missing d-pad, volume-up and tone starts
  and stops); the `projector` pages add only `START_SCAN_FWD` and
  `START_SCAN_REV`. Neither proxy documents warm-up, cool-down, lamp hours,
  laser hours, lens, picture mode or a projector screen. Snap One's new
  per-proxy repositories (both pushed 2026-11-30) change the wording of four
  pages and add or remove nothing. **VERIFIED** (§1).
- **What only `tv` has is documentation:** ten capability pages, the note that
  audio outputs start at 4000, the room's automatic connection (binding 7000),
  the room's default Video End Point, the proxy binding's class `TV`, a current
  Snap One template (the 3.1.0 SDK shipped one for projectors too; the current
  public repository has none) and JumpStart. For `projector` all of these are
  undocumented; one community projector driver uses the `tv` capability names
  and class `TV` with the `projector` proxy (**REPORTED**). **VERIFIED** for
  what each page says (§1.4 to §1.9). That the difference is documentation and
  not function is **ASSUMED** until K12: §2 shows that what Composer and
  Navigator draw is undocumented.
- **What Composer, Navigator and Halo draw for a projector device is not
  documented anywhere.** The one documented visible difference is Composer's
  driver search, whose Device Types filter is by proxy, so today's driver is
  filed as a television (**REPORTED**, Control4's dealer help); that is the
  likely place the owner saw "television". The device's tree icon is the
  driver's own with either proxy (it declares its own pair). No document puts a
  lens, aspect or picture-mode page on a projector device: certified and
  community projector drivers expose such things as their own properties,
  commands and events (**REPORTED**) (§2).
- **A released driver cannot change its proxy.** An update that changes the
  proxy leaves every existing device without its proxy driver and internal
  binding, which corrupts the project; Snap One says such a change "must create
  a new driver", and asks for a distinct driver name and file name when the
  hardware or protocol changes, a rule applied here by analogy. Director keys
  devices to their driver's **file name**, so the projector driver must be a
  **new `.c4z` file**, with a new `<name>` too. One package cannot offer either
  proxy, and there is no API to add or change a proxy at run time. **VERIFIED**
  (§3).
- **The Lua's claim holds for the proxy glue, not for the whole driver.**
  `projector/proxy.lua` already gives every command on the `projector` pages a
  defined outcome, and `START_SCAN_*` correctly ends as "not supported". Five
  things change: the sibling lookups in `driver.lua` (the UDP 4352 hub,
  address adoption) must count devices of both file names; the d-pad holds
  depend on a `STOP_` the `projector` pages do not list, and the Lua can read
  its own proxy at run time to treat them differently; the Documentation
  tab's wording; the ledger, which knows one file, one proxy and one
  driver.xml; and the build and release tooling, which stages one complete
  directory per package. **VERIFIED** against the files (§3.5, §4).
- **The house would need a second cutover.** The house device (v1.0, build 40,
  `tv` proxy; **HOUSE**: the Deployment on the environment `house`, result
  success, one device, and the install round in Discussion #41;
  `deploy/house.yaml` is only the desired state, and `docs/status.md`, which
  still says nothing of this project runs on the house, is stale) cannot
  become a projector device. A new device is added, its bindings, address and
  room end point are moved by hand with a way back at every step, the old
  programming lines are disabled and new ones added on the new device (no API
  writes programming), and the `tv` device is deleted only in a later sitting,
  after a backup. Clearing the old device's address does not free UDP 4352 in
  build 40, so the new device runs on polling alone until the old one releases
  the port or is deleted (§4.2). Installing a new driver and adding its device
  raised no "Restart Director?" on this controller, and the device worked
  without a reboot (**HOUSE**: MF Discussion #132, the 1.3 install round) (§5).

## Recommendation

1. **Run K12 now, before anything is designed.** `awol_probe_projector.c4z` and
   `awol_probe_tv.c4z` are already built (`build/probes/`, 2026-12-03, from
   `tools/probes/`); they are new drivers, so the Windows session can install
   them in scratch rooms without a reboot. Add three reads to K12: Composer's
   Device Types bucket for each probe, one Control4-certified IP projector
   driver's proxy and binding class (read only), and on the projector probe
   K4's d-pad hold (does `STOP_UP` follow `START_UP`?) (Open questions 1 to 4).
   Both display probes declare the audio frame, not the fallback frame the
   driver ships, so K12's projector probe cannot show whether `has_audio`
   False is honoured under `projector`: before deciding, add a projector-proxy
   fallback variant (one more declared delta), and a projector-proxy
   power-delay variant if the projector package would declare `<power_delay>`
   or `<power_command_delay>` (§1.7, §2.4).
2. **If K12 shows the `projector` proxy is at least as good as `tv`** (its
   binding accepted, the room's end point settable, the input list and d-pad on
   Navigator, nothing lost), **make the projector driver a new package built
   from the same source tree**: one Lua tree and one driver.xml; the second
   package is generated with a declared delta (file name, `<name>`, `<model>`,
   the `<proxy>` text, whatever K12 says about binding 5001's class, the
   manual's sentences, and the frame items the icon work adds). This is the
   pattern `tools/probes/build.sh` already uses; `tools/build.sh`, the Release
   workflow's package check, `tools/devserver.py`, `drivers_spec.lua` and
   `tools/deploy.py` learn it (§3.5, §4.5). The projector package becomes the
   one the README, the manual and the house use.
3. **Keep building the `tv` package from that source, with its frame frozen at
   1.0** (Lua fixes only, never a `<capabilities>` change, so no 1.0 install
   ever needs a reboot for it), until the owner retires it. Retiring it means
   its last build stays on its GitHub release, as the Modern Forms project did
   with its 1.2 Breeze switch (MF `docs/breeze-design.md` BF-D7). This is the
   brief's option A, made cheap by the frozen frame.
   **Option B** (replace outright, ship only the projector package from the
   next release) is the simpler alternative and the owner's own precedent. It
   costs only anyone who installed 1.0 in its first days and does not
   re-cut over: their device keeps working and gets no fixes. If the owner
   prefers one package, B is sound; the Lua work of §4.2 is needed either way
   for the cutover window. One cost differs: under A the house's 1.0 device
   can first be updated in place to Lua that frees UDP 4352 when it is
   stopped, while under B it keeps build 40, which holds the port until it is
   deleted, so the new device polls until the later sitting of §5 deletes it.
4. **Do the projector package together with the Navigator and Halo icon work.**
   A new driver's `<capabilities>` are read when its first device is created.
   So a `navigator_display_option` declaration, if the icon research decides
   for it, costs no reboot in the new package. It would cost the owner one
   reboot on today's device (`docs/edge-cases-control4.md` F5,
   `icons-design.md` §3). Under v1 V55 every frame item of the new package
   is settled by probes before its first device exists, so the two pieces of
   work share one settling pull request.
5. **If K12 shows the `projector` proxy loses something** (a refused `TV`-class
   binding, no input list, no d-pad, a broken room end point), stay on `tv`,
   tell the owner what K12 saw, and write the reason down as the answer to his
   request (A1 of `docs/c4-av-guidelines.md`).

The owner's decisions (an issue labelled `question`): A or B; the new file name
and `<name>` (a suggestion is in §3.5); and whether the cutover sitting of §5 is
held together with the icon work.

## Sources and markers

| Marker | Meaning |
|---|---|
| `PP` | `~/c4-tools/reference/docs-driverworks-proxyprotocol/source/includes/` (its introduction now points to the per-proxy repositories) |
| `PPPJ`, `PPTV` | `github.com/snap-one/docs-driverworks-proxyprotocol-projector` at commit 0d86019 and `-tv` at 909377f, both pushed 2026-11-30, downloaded and diffed against `PP` for this note |
| `FUND` | `~/c4-tools/reference/docs-driverworks-fundamentals/source/includes/` |
| `XML` | `~/c4-tools/reference/docs-driverworks-xml/source/includes/` |
| `API` | `~/c4-tools/reference/docs-driverworks-api/source/includes/` |
| `C4DOC` | Control4's Composer Pro dealer help at `docs.control4.com` (web) |
| `R05`, `R02`, `EC`, `AR`, `IC`, `v1` | this repository: `docs/research/05-control4-side.md`, `docs/research/02-existing-drivers-teardown.md`, `docs/edge-cases-control4.md`, `docs/av-compliance-review.md`, `docs/icons-design.md`, `docs/v1-design.md` |
| `HUE`, `MF` | the owner's Hue and Modern Forms projects (`~/projects/c4-hue-driver`, `~/projects/c4-modernforms-driver`), which record measurements on the same controller |
| **VERIFIED** | read in the cited SDK file or source file |
| **HOUSE** | measured on the owner's house; the repository document, Deployment or Discussion that records it is cited |
| **REPORTED** | a web or third-party source, URL given; not confirmed here |
| **ASSUMED** | an inference; a check in the Open questions settles it |

Paths are shortened as `PP 18/_27`, meaning `PP 18_projector_proxy_commands/_27-ON_.md`.

---

## 1. The two proxies, side by side

### 1.1 Where the documentation is

| What | `tv` | `projector` | Source |
|---|---|---|---|
| Commands | `PP 28_tv_proxy_commands/`, 100 pages | `PP 18_projector_proxy_commands/`, 80 pages | **VERIFIED** (folder listings) |
| Notifications | `PP 29_tv_protocol_notifications/`, 11 | `PP 17_projector_protocol_notifications/`, 11 | **VERIFIED** |
| Capabilities | `PP 30_tv_capabilities/`, 10 pages | none | **VERIFIED** |
| Events | `PP 30.5_tv_proxy_events/_0-HEADER.md` (one note: audio outputs start at 4000) | none | **VERIFIED** |
| Per-proxy repositories | `PPTV`: the same 100, 11, 10 and 1 pages | `PPPJ`: the same 80 and 11 pages, no capability or event folder | **VERIFIED** (file trees and a recursive diff) |

The diff of `PPPJ` and `PPTV` against `PP` found wording changes on four pages
only: `PP 18/_58-SETUPDOWNSWAP.md` (a shorter description),
`PP 17/_5-INPUTCHANGED_.md` (whose new text speaks of "the TV's" input, the
local `tv` page's wording), `PP 29/_5-INPUTCHANGED.md` (whose new text reads
as the local `projector` page did, and which drops the whole usage note on
`BANDTYPE` and `CHANNEL_CHANGED`: the two proxies' `INPUT_CHANGED`
descriptions were in effect swapped), and `PP 28/_4-DISCONNECTOUTPUT.md` (the
label of the upstream-device parameter). No command, notification or
capability was added or removed. **VERIFIED**; this agrees with R05's own diff,
which found wording changes only (R05 "Sources and markers"). The README of
`PPPJ` says only that it is the projector proxy's SDK documentation; its
introduction (`PPPJ 2_introduction/_1-INTRODUCTION.md`) says the proxy gives
every projector a common user interface. **VERIFIED** (paraphrased).

### 1.2 Commands

Compared by page heading, with the pages' own typos read through (the
`PULSE_BALANCE_UP` pages show `PULSE_BALNCE_UP` and `PULSE_BALNCE_RIGHT` as
signatures, and the `projector` page for `SET_UP_DOWN_SWAP` shows `POUND`).
**VERIFIED** for every row:

| Group | On both pages | `tv` pages only | `projector` pages only |
|---|---|---|---|
| Power | `ON`, `OFF` (`PP 18/_26`, `_27`; `PP 28/_26`, `_27`; identical text) | | |
| Input | `SET_INPUT` (identical pages: `PP "18/_54 SETINPUT.md"`, `PP "28/_55 SETINPUT.md"`), `PULSE_INPUT`, `SET_DEFAULT_INPUT`, `GET_DEFAULT_INPUT`, `TV_VIDEO`, `DISCONNECT_OUTPUT` | | |
| Volume | `PULSE_VOL_UP`, `PULSE_VOL_DOWN`, `START_VOL_DOWN`, `SET_VOL_UP`, `SET_VOLUME_LEVEL`, `MUTE_ON`, `MUTE_OFF`, `MUTE_TOGGLE` | `START_VOL_UP` (`PP 28/_81`) | |
| Tone | the `PULSE_` and `SET_` forms of bass, treble and balance, `START_BASS_UP`, `START_BALANCE_*`, `STOP_BALANCE_*`, `STOP_BASS_DOWN`, `LOUDNESS_*`, `SET_LOUDNESS` | `START_BASS_DOWN`, `STOP_BASS_UP`, `START_TREBLE_*`, `STOP_TREBLE_*` | |
| D-pad | `START_UP`, `START_RIGHT` (headed `START_PAGE_RIGHT`) | `START_DOWN`, `START_LEFT`, `STOP_UP`, `STOP_DOWN`, `STOP_LEFT`, `STOP_RIGHT` (`PP 28/_69`, `_70`, `_97`, `_88`, `_89`, `_92`) | |
| Menu and pages | `BACK`, `CANCEL`, `INFO`, `RECALL`, `PAGE_UP`, `PAGE_DOWN`, `START_PAGE_*`, `STOP_PAGE_*` | | |
| Numbers | `NUMBER_0` to `NUMBER_9`, `STAR`, `POUND`, `DASH`, `HYPHEN` | | |
| Channel and tuning | `PULSE_CH_UP`, `PULSE_CH_DOWN`, `START_CH_DOWN`, `PRESET_*`, `SET_PRESET`, `SEARCH_*`, `START_SEARCH_*`, `PVR` | `SET_CHANNEL`, `START_CH_UP`, `STOP_CH_*`, `STOP_SEARCH_*`, `TUNE_UP`, `TUNE_DOWN` | |
| Picture | `PIP`, `PULSE_ASPECT_RATIO` | `CLOSED_CAPTION` | |
| Transport | | | `START_SCAN_FWD`, `START_SCAN_REV` (`PP 18/_72`, `_73`) |
| Leftovers | `EMIT_CODE`, `EMIT_MACRO`, `SET_UP_DOWN_SWAP` | | |

Neither page lists the plain d-pad pulses (`UP`, `DOWN`, `LEFT`, `RIGHT`,
`ENTER`) or `MENU`, `HOME`, `SETTINGS` or `EXIT`. They exist for other AV
proxies and in a room's navigation set (R05 §1.3). The `tv` proxy's own
command list in a public capture of Director's item list includes them
(**REPORTED**: `https://github.com/The1TrueJoe/control4-fake-navigator/blob/main/backend/demo/items.json`,
a third-party file, the device `tv.c4i`). No such capture of a `projector`
device was found. The `projector` list reads as truncated, not as a
deliberately smaller proxy: it has `START_UP` and `START_RIGHT` but neither
`START_DOWN` nor `START_LEFT`, and `START_VOL_DOWN` without `START_VOL_UP`
(**ASSUMED**; R05 §1.2 calls the list "visibly truncated", and AR §4.6
records the same volume gaps without interpreting them).

### 1.3 Notifications

The same eleven names on both: `ON`, `OFF`, `INPUT_CHANGED`, `MUTE_CHANGED`,
`VOLUME_LEVEL_CHANGED`, `CHANNEL_CHANGED`, the bass, treble, balance and
loudness changes, and `AUDIO_PARAMETER_CHANGED`. **VERIFIED** (`PP 17/`,
`PP 29/`). The parameter tables differ in layout only, with two exceptions.
The one that matters to this driver: `MUTE_CHANGED` lists an `output` and
`MUTE` on the `tv` page (`PP 29/_7-MUTECHANGED.md`) and `MUTE` alone on the
`projector` page (`PP 17/_7-MUTECHANGED.md`). The other, irrelevant here since
the driver never sends it: `CHANNEL_CHANGED` lists a channel number and an
`OutputBindingID` on the `projector` page (`PP 17/_4-CHANNELCHANGED.md`, which
spells the first `ChannelNumnber`) and the channel number alone on the `tv`
page (`PP 29/_4-CHANNELCHANGED.md`). **VERIFIED.** The usage note of `ON` and `OFF`
is the same on both: the proxy uses them only to show the power state in
Composer and in Navigator's Devices list, and everything else is the driver's
(`PP 18/_27-ON_.md`, `PP 28/_27-ON_.md`). **VERIFIED.**

### 1.4 Capabilities, events and variables

- `tv`: ten capability pages (`has_audio`, the discrete input, volume, mute,
  channel, bass, treble, balance and loudness flags, and
  `requires_channel_after_input`; `PP 30/_1` to `_10`); the TV example in
  `XML 15_common_xml/_33-capabilities.md` adds the up/down and toggle flags and
  the counts. **VERIFIED.**
- `projector`: no capability page and no example. **VERIFIED** (absence, local
  and `PPPJ`). That the `projector` proxy reads the `tv` capability names is
  **ASSUMED**. The one community projector driver found declares them with the
  `projector` proxy: `has_discrete_input_select`, `has_up_down_volume_control`,
  `has_discrete_mute_control`, `has_audio` and the rest (**REPORTED**:
  `https://github.com/scruzals/Berto`, `src/Berto_BenQ/driver.xml`, the driver
  R05 §1.1 found). Two capabilities are documented with no proxy named:
  `<transports>` from OS 3.2.3, which the page says AV drivers have the
  ability to define (`PP 31.5_dynamic_transport_controls/_1-INTRO.md`), and
  `throttled_vol_ms_rate`
  (`PP 116_proxy_and_protocol_best_practices/_4-OS3NAVIGATORUIANDVOLUMECONTROL.md`).
  **VERIFIED** for what the pages say; that the display proxies honour
  `<transports>` is **ASSUMED** (v1 V30, §2.2).
- Events: the `tv` events page holds only the audio-output note
  (`PP 30.5/_0-HEADER.md`); there is no `projector` page. **VERIFIED.** The
  `tv` proxy's own programming events in the third-party capture are: turns
  on, turns off, channel changes, input changes, volume changes, the four tone
  changes, audio parameter changes and mute changes (**REPORTED**, the capture
  above). For `projector` they are unknown; K12 lists them.
- Variables: neither proxy documents any. **VERIFIED** (absence).

### 1.5 The proxy binding's class

Every documented example of a `tv` proxy binding uses class `TV`
(`XML 15_common_xml/_34-connections.md`, line 33, and 13 more examples
across the reference). No page names a class for a `projector` binding, and
the string `PROJECTOR` occurs nowhere under `~/c4-tools/reference/`.
**VERIFIED.** Other proxies' bindings carry their proxy's name as class
(`TUNER`, `RECEIVER`, `THERMOSTAT`, `LIGHT`, `POOL`, `UIBUTTON`; the same
search), but a value no page documents is not used here. The community driver
declares class `TV` with the `projector` proxy (on binding 5000), and AWOL's
own driver declares `TV` with the `tv` proxy (R02 "Connections"). Both are
**REPORTED**. The probes use `TV` for both proxies (`tools/probes/README.md`,
"Declared deltas"). Open question 4 reads what a Control4-certified projector
driver uses, which settles it.

### 1.6 The room: inputs, outputs, end points

| Item | `tv` | `projector` | Source |
|---|---|---|---|
| Video inputs 1000–1099, audio 3000–3099, `SET_INPUT` naming the binding id | yes | yes (identical pages) | `PP "18/_54 SETINPUT.md"`, `PP "28/_55 SETINPUT.md"`; FUND `11_connections/_1-OVERVIEW.md`. **VERIFIED** |
| Audio outputs must start at 4000 | written for `tv` | not written | `PP 30.5/_0-HEADER.md`. **VERIFIED**; keeping 4000 in both packages costs nothing |
| Room connection 7000 for Composer's auto-binding | written for "Receiver and TV" drivers | not mentioned | `PP 116_proxy_and_protocol_best_practices/_2-AUTOBINDINGSANDTVDRIVERS.md`. **VERIFIED**; whether a `projector` device auto-binds is K12's |
| Default Video End Point | the room's Video End Point defaults to the television; a television outranks the first audio device as Video Audio End Point | projectors are not mentioned | C4DOC `room_connection_types.htm` and `get_room_connections.htm` (`https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/`). **REPORTED**; EC F18 |
| Rooms ignore unsolicited notifications | applies to AV drivers | same | `PP 116/_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md`. **VERIFIED** |

In the house the end point is set by hand at the cutover, so a missing default
changes nothing there. A dealer adding a fresh projector device would set it by
hand if the default does not follow the projector type (**ASSUMED**; K12 step 4
of `tools/probes/README.md` reads it).

### 1.7 Power sequencing: warm-up and cool-down

No display-proxy page mentions warm-up, cool-down, a power delay or a busy
state; in the proxy guide "warm" appears only for light_v2 colour behaviour
(Dim to Warm, warm dim) and "cool" only for thermostats and the name of a pool
light show. **VERIFIED** (a search of `PP`; no page of `PP`, `FUND`, `XML` or
`API` says warm-up or cool-down in any spelling). The `ON` and `OFF` usage
note (§1.3) leaves all sequencing to the driver, for both proxies. The power
elements of `<config>` (`XML 15_common_xml/_53-powermanagementmethod.md` to
`_56-powercommandneeded.md`) have a one-line description on the first page
and a cut-off one on the other three, and the only context any of the four
gives is an example from a sample TV driver written for the TV proxy
(**VERIFIED**). That they are not tied to a proxy is **ASSUMED**. PTK2 asks
what Director does with them, but its probe, `awol_probe_powerdelay`, uses the
`tv` proxy (`tools/probes/README.md`, "The seven packages"), so its result
does not carry over: a projector package that declares `<power_delay>` or
`<power_command_delay>` needs a projector-proxy variant of that probe. The
driver's own sequencing (Waking, Starting, Turning Off; v1 §6.1) is the same
under either proxy, since it runs in the Lua and the `ON` and `OFF` note leaves
it there. Third-party projector drivers show warm-up and cool-down
as their own events and say that over IP the states are often too short to
fire (**REPORTED**: the JVC LX-NZ30 driver's documentation,
`https://drivercentral.io/images/companies/1/JVC/documentation.pdf`). What a
room sends a `projector` endpoint, in what order and spacing, has never been
measured (EC F16 measured an `avswitch`). Whether Director spaces `SET_INPUT`
after `ON` for a projector type is unknown, and K4 on the projector probe
reads it (Open question 3).

### 1.8 Lamp and laser hours

Neither proxy has a lamp or laser-hour command, notification, capability or
variable. **VERIFIED** (absence in `PP 17/`, `18/`, `28/` to `30.5/`).
Projector drivers that show hours do it as their own property and event (the
JVC driver above; Chowmain's BenQ and Optoma listings on DriverCentral,
**REPORTED**). On this projector the PJLink `LAMP` query gets no reply
(**HOUSE**: v1 §11.5 "Results", B3), so no hours exist to show under either
proxy.

### 1.9 Templates, tools and other drivers

| Fact | Source |
|---|---|
| The 3.1.0 SDK shipped templates for both TV and Projector | FUND `3_what's_new/_19-WHATWASNEWIN310.md`. **VERIFIED** |
| Snap One's current public template repository has `proxies/tv_proxy` and no projector template | `github.com/snap-one/drivers-template-code-public`, its tree read 2026-12-04. **VERIFIED** |
| JumpStart generates TV drivers, not projector ones | FUND `26.5_jumpstart/_2.5-DriverDesignation.md` (the supported proxy list). **VERIFIED** |
| Director names a proxy device by its proxy file: `tv.c4i`, `projector.c4i` | `tv.c4i` in the capture above; `projector.c4i` listed among the media proxies of a public driver (`https://github.com/finitelabs/control4-finite-labs-essentials`, `drivers/device_programmer/driver.xml`). **REPORTED** |
| A `DEVICE_SELECTOR` property lists proxy or protocol file names | FUND `15_composerpro_interface_into_the_sdk/_3.1-DEVICESELECTOR.md`. **VERIFIED**. So another driver that selects displays by `tv.c4i` would not offer a `projector` device (a compatibility cost of the type, **ASSUMED** small) |
| AWOL's driver and Control4-certified Hisense laser-TV drivers use `tv` | R02 ("Identity", "Benchmark"). **VERIFIED** there |

---

## 2. What Composer, Navigator and Halo show

No SDK page, dealer page or forum thread read for this note says what Composer,
Navigator or a Halo draws differently for a `projector` device. This section
separates what is known from what K12 must look at.

### 2.1 Composer

| Where | `tv` (today's device) | `projector` | Marker |
|---|---|---|---|
| **Items ▸ Search, Device Types filter** | the filter chooses by proxy, so the driver is listed among televisions | it would be listed under the projector type, if the filter offers one (the page's list says "and more") | C4DOC `using_the_search_tab.htm`. **REPORTED**; the entry is **ASSUMED**; Open question 5 |
| System Design tree, 16 px | the driver's own `awol_projector_16.png` (the proxy declares `small_image`) | the same: the icon is the driver's, not the proxy's | FUND `19_driver_icon_management/_1-DRIVERICONMANAGEMENT.md` **VERIFIED**; the tree icon is fixed at the device's creation, **HOUSE** EC F28 (light_v2); for `tv` pending K17 |
| The proxy's default pictures | Composer's `devices_sm/tv.gif` and `devices_lg/tv.gif` | presumably a projector picture | the capture above, **REPORTED**; projector **ASSUMED** |
| List View, 32 px | maybe a status tile with Composer's own picture, as a light is | unknown | IC §4, **ASSUMED**; K17 |
| Programming | the proxy's own events and commands (§1.4) beside the driver's ten events and two commands | the proxy's own (unknown) beside the same driver's | K12 step 1 |
| Properties, Connections, Documentation | the driver's | the driver's | the driver declares them; **VERIFIED** `src/awol_projector/driver.xml` |

A note for the agent working on the "IP" tag in the driver search:
`src/awol_projector/driver.xml` declares `<controlmethod>IP</controlmethod>`.
The XML reference's example is lower case `ip` (`XML
15_common_xml/_29-controlmethod.md`, **VERIFIED**). AWOL's own driver declares
`ip` with `search_type` `c4:av_gen` (R02 "Identity"), and the community
projector driver declares `ip` (**REPORTED**, above). Header elements are not
on Snap One's list of things an update must not change (FUND
`14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`), so that fix
does not need the new package. A new package would carry the fix from its
first device.

### 2.2 Navigator (T3, T4, T5 touch screens and the Control4 app)

| Where | What is known | Marker |
|---|---|---|
| Device name | the proxy's `name` attribute ("AWOL LTV-3500 Pro") is shown on Navigators, for either proxy | FUND 19, **VERIFIED** |
| Devices list, power state | `ON` and `OFF` set it, the same for both proxies | `PP 18/_27`, `PP 28/_27`, **VERIFIED** |
| Watch menu | it lists sources; whether a display end point appears in it (as a TV can for its own tuner) is undocumented for both | **ASSUMED**; K12 step 3 |
| The device's control page (input list, d-pad, volume) | undocumented for display proxies; `<transports>` choose button bars and dashboards for AV drivers from OS 3.2.3 | `PP 31.5/_1-INTRO.md` **VERIFIED**; that display proxies honour it is **ASSUMED** (v1 V30) |
| Icons | Navigator icons are documented only through `navigator_display_option` and `display_icons`, for the UI Button proxy and for media drivers; nothing documents them for `tv` or `projector` | IC §3; `PP 104_ui_button_proxy_capabilities/`; **VERIFIED** absence for display proxies |
| A projector-specific page (lens, aspect, picture mode, screen) | no command for lens memory, picture mode or a screen exists on either proxy; `PULSE_ASPECT_RATIO` and `PIP` exist on both | §1.2, **VERIFIED**. Certified and community projector drivers put aspect, colour mode, light source mode and lens items in their own properties, actions and programming commands (the JVC documentation above, **REPORTED**) |

### 2.3 Halo remotes

The SDK says nothing about Halo remotes (**VERIFIED**: the word occurs in no
DriverWorks page under `~/c4-tools/reference/` except inside "halogen"). Dealer
pages found describe the Halo's Watch and Listen sessions and, from firmware
1.7, custom button menus (**REPORTED**: Snap One's "What's new: Halo" page,
`https://snapav.com/shop/en/snapav/whats-new-halo`; the Halo quick reference
at `https://control4.com/docs/product/halo-remote/quick-reference/english/latest`).
Nothing says whether a Halo shows the room's display device at all, or with
which icon. That is the owner's read on a Halo (Open question 6), and it bears
on the icon work more than on the proxy.

### 2.4 What capability XML the `projector` proxy accepts

Undocumented (§1.4). The defensible frame for a projector package is today's
frame unchanged: the same capability names and values, the same connections
(1000–1003, 3000–3003, 4000, 4001, 6001, 7000), class `TV` on 5001 unless
Open question 4 shows a certified projector driver using another class.
`awol_probe_projector` does **not** declare exactly this frame. Every display
probe is the base `awol_probe_tv` with one delta, and the base declares the
audio frame (`has_audio`, `has_up_down_volume_control` and both mute flags
True; `tools/probes/awol_probe_tv/driver.xml`), while the real driver declares
all four False (`src/awol_projector/driver.xml`); the probe builder's drift
check sets exactly those four flags aside (`tools/probes/README.md`, "The seven
packages" and "Declared deltas"). The only fallback-frame probe,
`awol_probe_fallback`, uses the `tv` proxy. **VERIFIED.** So K12's projector
probe measures the audio frame under `projector`, and no probe measures the
`projector` proxy with the frame the driver ships. What K12 must watch for on
it: the 5001 binding shown as broken or refused, the input list missing on
Navigator (`has_discrete_input_select` ignored), or a room that will not take
it as Video End Point. Whether volume controls appear although `has_audio` is
False cannot be read from a probe that declares it True: since the projector
package would ship the fallback frame, add a projector-proxy fallback variant
(one more declared delta) and read it before deciding.

---

## 3. Can a released driver change its proxy?

### 3.1 What the SDK says

- Each proxy a driver declares makes Director load a proxy driver and create
  its internal binding **when the device is added, and only then**. An update
  that adds a proxy, removes one or changes its type leaves the existing device
  without the proxy driver and binding it now needs, and the project is
  corrupted. A changed proxy needs a new driver. FUND
  `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`. **VERIFIED.**
- The proxy paragraph says only that such a change "must create a new
  driver". The distinct driver name and file name, so the users of the old
  driver keep it, are the same page's rule for hardware or protocol changes,
  applied here by analogy. **VERIFIED** (paraphrased, but for the quoted
  words).
- Connections may only be added, never removed or redefined; events,
  commands and variables are never removed. Same page. **VERIFIED.**
- There is no call to add, remove or change a proxy at run time: the proxy
  calls are the device lookups, `ReceivedFromProxy` and `SendToProxy`
  (`API 25_proxy/`, the whole folder). **VERIFIED.**

### 3.2 What identifies a driver for "update in place"

- Director keys devices to their driver's **file name**:
  `GetDevicesByC4iName` (`API 25_proxy/_4-GetDevicesByC4iName.md`),
  `GetDevices` with its `C4iNames` filter, a comma-separated list of `.c4i` or
  `.c4z` names (`API 22_miscellaneous/_9-GetDevices.md`), and
  `GetDriverFileName` (`API 22_miscellaneous/_13.5-GetDriverFileName.md`,
  3.3.0). **VERIFIED.**
- Composer's "Add or Update Driver or Agent…" updated every existing device of
  each package in place, and asked "Overwrite Driver or Agent?" for a package
  whose installed build was newer (**HOUSE**: HUE `docs/composer-remote.md`,
  "Installing a release"). That it matches packages by file name is
  **ASSUMED**, as EC §11 item 1 and HUE `docs/simplify-research-compat.md` §7
  already record it. Installing a package that no device uses only adds it to
  Composer's library and raises no "Restart Director?" (**HOUSE**: MF
  Discussion #132, the 1.3 install round: the new package was reported
  "successfully added" with no "Restart Director?", and its first device
  appeared only when an action added it later in the round; MF
  `docs/status.md` "1.3" records the install but not these facts, and
  `docs/breeze-design.md` BF-D12 is the plan, not a measurement).
- `<name>`, `<model>`, `<manufacturer>` and `<creator>` are what the search
  shows (`src/awol_projector/driver.xml` header comment; R02). No page says
  Composer matches on them. **ASSUMED** not the update key; what Composer does
  when they change under the same file name is undocumented, so the `tv`
  package keeps its `<name>` as it is.

### 3.3 If `awol_projector.c4z` changed its proxy in an update

Every installed device of it, the house's included, would be updated in place
to a driver whose proxy no longer matches the proxy device Director created.
That is the corruption of §3.1, and nothing documented repairs it short of
deleting the device, which loses its connections, programming and stored
state. Composer's local library would also hold only one `awol_projector.c4z`,
so a `tv` and a `projector` build could not coexist under one file name.
Whether Composer refuses such an update or applies it silently is
undocumented; nobody needs to find out, and it must never be tried on the
house project. **The projector driver is therefore a new file.**

### 3.4 One package that offers either proxy

Not possible. `<proxies>` is static XML read at the device's creation (§3.1).
A driver may declare several proxies (FUND
`8_proxies_and_proxy_types/_1-SINGLEANDMULTIPROXIES.md`, **VERIFIED**), but
declaring both `tv` and `projector` would give every install two display
devices, one of them dead in the room's end-point lists, and the dealer could
not remove it. That is not a choice for the dealer, so it is rejected.

### 3.5 Two packages from one source tree

`tools/build.sh` already builds one package per `src/*/driver.xml`, and the
manifest, the Release workflow, `tools/deploy.py`, `tools/devserver.py` and
`tests/spec/drivers_spec.lua` pick up a second **complete** directory by
themselves (**VERIFIED**: the header comments of `tools/build.sh`,
`.github/workflows/release.yml` and `tools/devserver.py`, and
`drivers_spec.lua`'s driver list). They do not pick up the directory proposed
below, which holds no Lua. `drivers_spec.lua` asserts that every
`src/<driver>/` has its own `driver.lua` and `www/documentation.html`.
`tools/build.sh` stages one directory plus `src/common/`, so that package
would carry no Lua. The Release workflow compares every file of a package
with the commit's `src/<driver>/` or `src/common/` and refuses any other file
(as "not a file of" the commit "that the package carries"), so a package that
stages `awol_projector`'s Lua under another name fails. `tools/devserver.py`
serves one tree per directory, exactly what `build.sh` stages for it.
**VERIFIED** (`drivers_spec.lua`, the test of `driver.lua` and the manual;
`build.sh`'s header; `release.yml`'s package-against-source step;
`devserver.py`'s docstring). So `build.sh`'s staging, the Release workflow's
package check, `devserver.py`'s trees, `drivers_spec.lua` and `deploy.py`
(§4.5) all need variant support, as `tools/probes/build.sh` has it. The clean
form is the probes' form (`tools/probes/README.md`, "Declared deltas";
`tools/tests/test_probe_build.py`):

- One Lua tree, `src/awol_projector/` (its `driver.lua`, `projector/` and
  `www/`), staged into both packages. The Lua is identical in both: where it
  must behave differently (the d-pad holds of §4.1), it reads its own proxy
  at run time, so no Lua file needs a delta.
- The second package's directory holds only its `driver.xml`, or a delta
  table that generates it, and the build refuses any difference from the base
  outside the declared delta: the file name, `<name>`, `<model>`, the
  `<proxy>` text, 5001's class if Open question 4 changes it, the
  Documentation tab's few proxy sentences, and any frame item the projector
  package adds and the frozen `tv` package must not (a Navigator icon
  declaration, say).
- Suggested names, for the owner: file `awol_projector_pj.c4z` (the brief's
  example) or a name that says the type more plainly; `<name>` "AWOL Vision
  LTV-3500 Pro projector (community)", so the two search rows differ at a
  glance. The proxy's `name` "AWOL LTV-3500 Pro" can stay, so the device in
  the room reads the same after a cutover. If the icon work declares Navigator
  icons, their `controller://driver/<file name>/` addresses use the new name
  (IC §3).

---

## 4. What the Lua must change

### 4.1 `projector/proxy.lua` against the `projector` pages

The file's claim (its header and v1 V2) is that it handles the union of both
proxies' commands. Read against the `projector` pages, that holds: every name
gets a defined outcome, by name or through the registered fallback that ends
as "not supported" (`Proxy:register`). **VERIFIED**, row by row:

| `projector` page commands | What `proxy.lua` does | Change for a projector package |
|---|---|---|
| `ON`, `OFF` | `power:request_on` / `request_off` | none |
| `SET_INPUT` | `set_input`; the page is identical to the `tv` page | none |
| `BACK`, `CANCEL` | the Back key (`M.KEYS`) | none |
| `START_UP`, `START_RIGHT` | `keys:hold`; released by `STOP_UP`, `STOP_RIGHT` | **depends on K4** (below) |
| `PULSE_VOL_*`, `START_VOL_DOWN`, `SET_VOL_UP`, `MUTE_*`, `SET_VOLUME_LEVEL` | refused "volume" while `AUDIO_FRAME` is false (`M.is_volume` matches `^SET_VOL`, so `SET_VOLUME_LEVEL` too); when it is true, routed to `volume.lua`, but for `SET_VOLUME_LEVEL`, refused "steps only" | none (the absent `START_VOL_UP` is still accepted by name) |
| tone, balance, loudness | "not supported", or "steps only" with `AUDIO_FRAME` | none |
| `PULSE_INPUT`, `TV_VIDEO`, `SET_DEFAULT_INPUT` | refused "choose an input" | none |
| `GET_DEFAULT_INPUT`, `DISCONNECT_OUTPUT` | logged, nothing sent | none |
| `START_SCAN_FWD`, `START_SCAN_REV` (projector only) | "not supported" | none: the projector has no transport |
| numbers, `INFO`, `RECALL`, `PVR`, `PIP`, `PULSE_ASPECT_RATIO`, pages, presets, search, channel, `EMIT_*`, `SET_UP_DOWN_SWAP` | "not supported" | none |
| `UP`, `DOWN`, `LEFT`, `RIGHT`, `ENTER`, `MENU`, `HOME`, `SETTINGS`, `EXIT` (on neither page) | keys | none |

| Notification | What `proxy.lua` sends | Change |
|---|---|---|
| `ON`, `OFF`, `INPUT_CHANGED { INPUT }` | as the pages say | none |
| `MUTE_CHANGED` | `{ output, MUTE }`, the `tv` page's shape, only with `AUDIO_FRAME` true | none now (the frame is off); the `projector` page lists `MUTE` alone, and K19 on the projector probe would log whether the extra `output` matters (**ASSUMED** harmless) |

**The d-pad holds.** The `projector` pages list `START_UP` and `START_RIGHT` and
no `STOP_` for any direction (§1.2). If the `projector` proxy forwards a
Navigator hold's `START_UP` but never a `STOP_UP`, `keys.lua` repeats the key,
one press `KEY_REPEAT_MS` (250 ms) after each reply, until `KEY_HOLD_MAX_MS`
(10 s) ends the hold (`projector/config.lua`; `projector/keys.lua` header).
Every PJLink key waits for its reply, so that is at most 40 cursor moves in
the projector's menu, fewer in practice. It is bounded but wrong. K4 on the
projector probe reads whether every `START_` brings its `STOP_` (Open
question 3). If one does not, the projector package maps that `START_` to a
single press. The mapping is a branch on the proxy at run time: the Lua can
read its own proxy with `C4:GetDriverConfigInfo("proxies")`, which returns the
package's own `<proxies>` XML (`API 22_miscellaneous/_13-GetDriverConfigInfo.md`,
from 2.8.0, not during `OnDriverInit`), as `awol_probe_tv`'s `proxy_kind()`
already does (`tools/probes/awol_probe_tv/driver.lua`). `C4:GetProxyDevices()`
with `C4:GetDevices` also gives the proxy device's `driverFileName`, such as
`light_v2.c4i` (`API 25_proxy/_1-GetProxyDevices.md`;
`API 22_miscellaneous/_9-GetDevices.md`, Examples 2 and 3), and
`C4:GetDriverFileName()` differs between the two packages anyway
(`API 22_miscellaneous/_13.5-GetDriverFileName.md`). **VERIFIED.** A constant
in the shared `config.lua` would not do: §3.5 stages one Lua tree into both
packages, and its declared delta names no Lua file.

### 4.2 `driver.lua`: the devices of "this driver"

`project_devices()` lists the project's devices with
`C4:GetDevices({ C4iNames = C4:GetDriverFileName() })`, its own file name only
(`src/awol_projector/driver.lua`, "The devices of this driver in the project").
Two modules use it: the UDP 4352 hub's siblings (`projector/hub.lua`, V49)
and address adoption's "the project's only device of this driver"
(address-follow AF4, `projector/address.lua`). Through the address module, the
finder uses it too: it makes an offer instead of a pick when the device is not
alone (`projector/finder.lua`, `ctl.alone`). With two packages, a `tv` device and a projector
device in one project would not see each other. Each could adopt the same
projector once `ADDRESS_ADOPT` is on, and the second to bind UDP 4352 fails
without the hub's help (one controller has one UDP 4352, `projector/hub.lua`
header). The change is one constant: the file names of both packages, passed as
the comma-separated `C4iNames` that `API 22_miscellaneous/_9-GetDevices.md`
documents (**VERIFIED**), with the device's own name from
`GetDriverFileName` always included. K8 already reads `GetDevices` by file name
(v1 §11.5) and should read it once with both names.

This is needed under option B too, for the cutover window. During that window
the 1.0 device (build 40) runs code that knows only its own file: there
`ADDRESS_ADOPT`, `ADDRESS_FOLLOW` and `SHARE_UDP` are false and `LISTEN_UDP` is
true (`projector/config.lua`, the same in `build/release/v1.0/awol_projector.c4z`).
So the old device holds UDP 4352, and **disarming it does not free the port**.
The listener binds at every late init whatever the address is
(`driver.lua`, `O.listener:start()` in `OnDriverLateInit`), and nothing on an
address clear destroys the server: in build 40 only the teardown of
`OnDriverDestroyed` and `OnDriverRemovedFromProject` does, and the hub's
`release()`, which is dormant (`projector/listener.lua`). A device whose bind
failed tries again only after `LISTEN_RETRY_MS`, one hour (`config.lua`).
**VERIFIED**; research note 10 records the same (its finding 4, PF10, PX12).
So from P3 to P6 of §5 the new device runs on polling alone (changes made with
the projector's own remote show at the next poll), and after the old device is
deleted it can wait up to an hour to bind. Two ways close the gap: update the
`tv` device in place to Lua that releases UDP 4352 when it is stopped (no
address, one held before) and binds it again when it gets an address (option
A; note 10's R2), or delete it. Either way the new device binds when its late
init runs again (an update in place) or at its retry. §5 lists the gap in the
P2 to P6 rows.

### 4.3 The Documentation tab and the texts

`src/awol_projector/www/documentation.html` carries four `PENDING K12`
markers: the add step (line 112), the Keys section's `PENDING K12+G1` on
Navigator DPAD transports (line 301), section 10's "proxy's own programming"
(line 423) and the closing list of what is still unchecked (line 514, a
`PENDING` marker that names K12 among other checks). Each
becomes a sentence per package: a "TV-type device" or a "projector-type
device", and what Composer lists for it. Other text names the TV type too:
the visible sentences "in place of Control4's stock TV icon" (line 113),
section 10's "Control4 TV-type device" (line 422) and the closing
paragraph's "the TV-type device and its icon" (line 513), and the comments of
K17 ("a TV-type device", line 114) and K6 ("a newly added TV device", line
196). Lines 110 to 111 and 159 name the file `awol_projector.c4z` and the
search name, which both change in a new package, as do the title and heading
(lines 6 and 27) if `<name>` changes. So lines 110 to 114, 159, 196, 301, 422
to 423 and 513 to 514 are all part of the projector package's manual delta
(§3.5). **VERIFIED** (a search of the manual). In the Lua, `tv` occurs only in
comments that cite the `tv` pages, and `projector/texts_timing.lua`'s "TV app"
names the projector's Android TV app, not the proxy, and stays (a search of
`src/awol_projector/`, **VERIFIED**).

### 4.4 The ledger and its spec

`tests/fixtures/ledger.lua` holds one frame: `header.file =
"awol_projector.c4z"`, `name`, `model`, `proxy = "tv"` with status "pending
K12", and 5001's classes `{ "TV" }`. `tests/spec/ledger_spec.lua` checks it
against v1 §3.1's `<proxies>` row (which must say `>tv<` and "pending K12")
and against `src/awol_projector/driver.xml` alone (the test "tv proxy on
5001"). **VERIFIED.** With two packages:

- v1 §3.1 settles K12 for the `tv` package (status "final", the frame frozen).
- The ledger gains a variant table: per package its file, `<name>`,
  `<model>`, proxy text, 5001 class and icon addresses. Everything else is
  shared and compared once.
- The spec checks every driver.xml against the shared frame plus its declared
  delta, and fails a difference outside it. This is the probes' rule moved into
  the real build.
- `tests/helpers/fake_c4.lua` defaults `driver_file` to `awol_projector.c4z`.
  The specs that load the driver run once per package, or once with the
  projector file name, so that the sibling lookups of §4.2 are tested with two
  file names.

### 4.5 The tooling

Every tool that finds the packages knows one complete directory per package
(§3.5), so each needs variant support, as `tools/probes/build.sh` has it:

- `tools/build.sh`'s staging: the variant's package takes the base's Lua,
  `www/` and `src/common/`, with its own generated driver.xml and manual.
- The Release workflow's package-against-source check: it must accept the
  base's files in the variant's package, and check the generated driver.xml
  and manual against the base plus the declared delta.
- `tools/devserver.py`'s trees: one per package, not one per directory.
- `tests/spec/drivers_spec.lua`, which asserts a `driver.lua` and a manual in
  every `src/<driver>/`.
- `tools/deploy.py`: `deploy/house.yaml`'s `drivers:` line names the packages
  the house runs (`awol_projector` today), and `tools/deploy.py` checks those
  names against the `src/` directories (its `drivers` check), so a generated
  variant needs a directory or a change there.

The release notes, `CHANGELOG.md` and the deploy brief name both packages.
The brief's one install of all packages adds the unused one to Composer's
library and creates no device (§3.2).

---

## 5. The house: from the `tv` device to a projector device

The house device cannot be converted (§3.3). The move is the cutover of v1
§9.2 again, with the 1.0 device in the place AWOL's driver held, and it keeps
that cutover's shape: every step has a way back, the old programming lines are
disabled and new ones added on the new device (never moved, so the old lines
are the way back), and the old device is deleted only in a later sitting,
after a backup (v1 §9.1, §9.2 C5 and C6). It costs no controller reboot:
installing a new driver and adding its device raised no "Restart Director?"
on this controller, and the device worked without a reboot (**HOUSE**: MF
Discussion #132, the 1.3 install round; v1 V64 takes the same for the probes),
and the old device's capabilities never change (under option A its update is
Lua only, with the frame frozen).

The gap in PJLink notifications runs longer than the room's gap: build 40
keeps UDP 4352 bound after its address is cleared (§4.2), so under option B
the new device runs on polling alone from P3 until P6 deletes the old device,
and then until its late init runs again or its hourly retry. Under option A,
P1 first updates the 1.0 device in place to Lua that frees the port when it is
stopped, so the gap closes at P3.

| Step | Who | What | What is lost or manual | Way back |
| --- | --- | --- | --- | --- |
| P0 | WS | Project backup; Copy All of every programming script that names the device; its Connections (the receiver's output into HDMI 2, 6001's address, room 7000), its writable properties (Find And Follow Address, Power On Delay (s), Input Switch Delay (s), MAC Address Override, PJLink Password); any other driver's property or Navigator custom button naming it; values kept in WS's local record on the Windows machine only | nothing yet | — |
| P1 | WS | Install the release (under A both packages, which also updates the 1.0 device in place to the port-freeing Lua; under B the projector one); add the projector device in the room, not yet an end point, inputs unbound | — | delete the new device |
| P2 | WS, room free | Disarm the 1.0 device: clear its 6001 address (with no address it sends nothing, EC N5). **The gap starts.** Under B the 1.0 device still holds UDP 4352 | the 1.0 device's learned MAC and stored address (it is deleted later); the new device learns its own | restore the address (Set) from P0's record |
| P3 | WS | The new device's 6001 address (typed: the dealer's address wins, AF2), its properties as P0 read them; the receiver's HDMI output unbound from the old HDMI 2 and bound to the new one (1001, and 3001 if the old one had it); the room's Video End Point set to the new device; under A, the new device's late init re-run (an update in place) or its retry awaited, so it binds UDP 4352 | done by hand; `C4:Bind` (`API 9_helper/_1-bind.md`) exists, but a driver action for one migration would be one-off tooling; under B the new device polls only (changes made with the projector's own remote show at the next poll) | the reverse: the binding and the end point back to the 1.0 device, the new device's address cleared |
| P4 | WS, the owner's eyes once | Source picks and Room Off, as v1 §9.2 C4; the rows read back. **The gap ends** for the room | under B, still polling only | P3's and P2's way back |
| P5 | WS | Old lines disabled, new lines added on the new device's events and commands where the owner had any; File ▸ Refresh Navigators | by hand: no API writes programming (EC F26); under B, still polling only | re-enable the old lines; delete the new ones |
| P6 | WS, a later sitting | Project backup; delete the old lines, then the 1.0 device; backup again. Under B, then re-run the new device's late init (an update in place) or wait for its retry (up to an hour) so it binds UDP 4352 | the 1.0 device's history and rows; under B, polling only until the new device binds | load the backup taken at the start of this step |

If it rides with the icon work, P1's package already carries the icon
declaration, and the owner reads Navigator and the Halo once after P5.

---

## 6. The recommendation, weighed

| | A: two packages, `tv` frozen | B: replace `tv` outright | Stay on `tv` |
|---|---|---|---|
| The owner's request | met | met | not met; needs K12's reason |
| Installs of 1.0 elsewhere | keep getting Lua fixes in place | keep working at build 40, no fixes; a re-cutover gets them back | unaffected |
| Each release | two `.c4z`; the manual says which to pick; two rows in Composer's search, in different Device Types | one `.c4z` | one `.c4z` |
| Frame work | one frame plus a declared delta, enforced by the spec; the `tv` frame never changes | one frame, re-settled once, cleanly | the 1.0 frame; any Navigator icon capability costs the owner one reboot |
| Code | §4.1 to §4.5, permanently | §4.1 to §4.3 and §4.5; §4.2 for the cutover | none |
| The cutover's UDP 4352 gap (§4.2, §5) | closed at P3: the 1.0 device is first updated to Lua that frees the port when stopped | polling only from P3 until P6 deletes the 1.0 device, then up to an hour or an update in place | none |
| Precedent | the probes' builder | MF BF-D7 (1.2 Breeze switch left on its release) | v1 V2, reply 13 |

A is the default here because the `tv` package costs almost nothing once its
frame is frozen and the delta is checked by a spec, and because nobody who
installed 1.0 is left without fixes. B is acceptable and simpler. The release
has been public for one day, and the house is the only install known to this
project (**HOUSE**: the Deployment on the environment `house`, result success,
build 40, one device, and the install round in Discussion #41;
`deploy/house.yaml` is only the desired state, and `docs/status.md` is stale:
it still says nothing of this project runs on the house). Both start with K12.

---

## 7. Control4 guidelines

How the recommendation meets the checklist rows of `docs/c4-av-guidelines.md`
that apply:

- **A1** (one display proxy, kept for the driver's life): each package has one
  proxy that never changes; the projector type is a new driver, as FUND
  14/_2 requires.
- **A34** (5001, type 2, the class): class `TV` unless Open question 4 shows a
  certified projector driver using another documented-in-practice class.
- **A46** (the proxy's name): "AWOL LTV-3500 Pro" in both packages.
- **A57, A58** (icons): the new package declares the 16 and 32 px pair in its
  first build (EC F28, v1 V55), plus whatever the icon work decides for
  Navigator, at no reboot.
- **A60** (the proxy's own events): K12 lists the `projector` proxy's events,
  and the driver's ten events must not duplicate them.
- **A33** (transports): unchanged; pending K12 and G1 for whichever proxy ships.
- No departure: where the `projector` proxy is undocumented (capabilities,
  class, end-point default), the package follows the documented `tv` practice,
  and K12 checks that Composer and Navigator accept it.

---

## Open questions

Each is a read or a test that settles one point. "WS" is the Windows Composer
session reading Composer through UI Automation; every step below is covered by
the owner's standing approval, and the brief says so.

1. **K12 as built, now.** Install `awol_probe_tv.c4z` and
   `awol_probe_projector.c4z` (built 2026-12-03, `build/probes/`) in scratch
   rooms and run `tools/probes/README.md` "K12" steps 1 to 4: the tree item,
   tabs and rows; the 5001 binding (accepted with class `TV`, or shown broken);
   the room's default end points and whether 7000 auto-binds; each proxy's own
   programming events, commands, conditionals and variables; then delete both.
   Both probes declare the audio frame (§2.4), so before the decision the
   coordinator adds a projector-proxy fallback variant (and a projector-proxy
   power-delay variant if PTK2 matters for the package, §1.7), and WS reads it
   the same way. **Who:** WS. **Reboot:** no (new drivers).
2. **K12 on a Navigator, for each probe.** The Watch list, the Devices list
   and the power state, the device's control screen (input list, d-pad,
   volume, aspect), the device name and icon. **Who:** the owner on the
   Control4 app and a touch screen (WS only if a Navigator is reachable from
   the Windows machine). **Reboot:** no.
3. **K4 on the projector probe, with a d-pad hold.** What a room sends a
   `projector` endpoint (`ON`, `SET_INPUT`, their order and spacing,
   `CONNECT_OUTPUT`, `PASSTHROUGH`); then each d-pad direction held for 3 s on
   a Navigator: does every `START_<dir>` bring its `STOP_<dir>` (§4.1)? Also
   PTK1 on the same probe if the projector type is chosen, since a held `ON`
   has never been measured for either proxy. **Who:** WS for the log, the
   owner for the presses. **Reboot:** no.
4. **What a Control4-certified projector driver declares.** In Composer's
   Search (Device Types: the projector entry if there is one; Online), find a
   certified IP projector driver (Epson, Sony, JVC, BenQ or Optoma), add it to
   a scratch room, read its proxy item, its proxy binding's class in
   Connections, its properties and its programming events, then delete it.
   Facts are read; nothing is copied. **Who:** WS. **Reboot:** no.
5. **Where the owner saw "television".** For the house device: the Device
   Types bucket that lists `awol_projector.c4z` in Search, the tree icon, the
   List View tile, the Properties header, and anything Navigator shows.
   **Who:** WS (Composer) and the owner (Navigator). **Reboot:** no.
6. **The Halo.** Does a Halo or Halo Touch show the room's display device
   anywhere (Watch, room controls, custom buttons), and with which picture, for
   the house device and for the two probes? This feeds the icon work. **Who:**
   the owner on a Halo. **Reboot:** no.
7. **The cutover read (§5 P0).** The programming lines, other drivers'
   properties and Navigator custom buttons that name the house device, so the
   lines the cutover disables and adds again on the new device, and the
   properties and buttons it changes, are a known list. **Who:** WS.
   **Reboot:** no.
8. **K8 with two file names.** `C4:GetDevices({ C4iNames = "<tv file>,<projector
   file>" })` from a probe in a project holding one device of each, to confirm
   §4.2's lookup before any automatic act counts on it. **Who:** WS with a
   probe build (the coordinator adds the second name to the K8 probe).
   **Reboot:** no.
9. **The owner's decision** (an issue labelled `question`): A or B, the new
   file name and `<name>`, and whether the cutover is held together with the
   icon work. **Who:** the owner. **Reboot:** no.
