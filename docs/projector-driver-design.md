# The projector driver: `awol_ltv3500.c4z` (contract, 2026-12-04)

Issues #42 (projector proxy), #43 (Composer's IP tag) and #40 (Navigator and
Halo icons). One branch, `feature/projector-proxy-42`, and one PR, #44. The
evidence is in four research records, and this contract cites them rather
than repeating them:
[`research/09-projector-proxy.md`](research/09-projector-proxy.md) (09),
[`research/10-projector-migration-edge-cases.md`](research/10-projector-migration-edge-cases.md)
(10),
[`research/11-composer-ip-tag.md`](research/11-composer-ip-tag.md) (11) and
[`research/12-navigator-halo-icons.md`](research/12-navigator-halo-icons.md)
(12). Where this contract and a research record disagree, this contract wins.
It amends [`v1-design.md`](v1-design.md) (V2, V55, V56, V64) and
[`icons-design.md`](icons-design.md) (I4, I11, §7.6, K17).

## 1. The owner's decisions (2026-12-04)

| # | Decision | Source |
| --- | --- | --- |
| O1 | The driver becomes a **projector** driver: the `projector` proxy, not `tv`. | the owner, #42 |
| O2 | **Projector only.** There is no further build of the tv package. `awol_projector.c4z` stays at 1.0, build 40, in its GitHub release. Every release from 2.0 on ships one package, the projector one. | the owner's answer, #42 comment |
| O3 | The new package's permanent identity: the file `awol_ltv3500.c4z` and the Composer name "AWOL Vision LTV-3500 Pro Projector (community)". | the owner's answer, #42 comment |
| O4 | Composer's driver search tags it **IP**. | the owner, #43 |
| O5 | Navigators, the Control4 app and Halo remotes show the driver's own picture of the projector, not the stock glyph. Each size is a native render, at the quality of the stock art next to it in the Watch list: smooth edges, soft shadow, transparent background, the device filling the frame. | the owner, #40 and the 2026-12-04 screenshot (kept in `local/`) |

A released driver can never change its proxy (FUND 14/_2, 09 §3.1), and
Composer ties devices to a driver's file name (09 §3.2). So O1 means a new
package, and the house moves to it by a cutover (§7): a new device, then the
tv device deleted. This is the supported path, not an update that deletes and
re-adds.

## 2. Identity and header (`src/awol_ltv3500/driver.xml`)

| # | Element | Value | Why |
| --- | --- | --- | --- |
| P1 | file name | `awol_ltv3500.c4z`, from the directory `src/awol_ltv3500/` | O3. `tools/build.sh` names a package after its directory. |
| P2 | `<name>` | `AWOL Vision LTV-3500 Pro Projector (community)` | O3. It must differ from 1.0's "AWOL Vision LTV-3500 Pro (community)" (09 §3.2). |
| P3 | `<manufacturer>`, `<creator>`, `<model>` | unchanged from 1.0 | 09 §3.2, 11 rec 3: nothing gains from a change. |
| P4 | `<controlmethod>` | `ip`, lower case | #43: the Windows census of about 80 packages (issue comment, 2026-12-04). Composer shows the Control word only for a value it knows, and every known value is lower case. It is a header element, so no reboot. |
| P5 | no `<search_type>`, no `<replaces>` | — | 11: not what decides the tag. 10 §2: `<replaces>` would mark 1.0 obsolete for every dealer, and delete devices. |
| P6 | Composer icons | the round-2 pair renamed `images/devices_sm/awol_ltv3500_16.png` and `images/devices_lg/awol_ltv3500_32.png`, on the header and on the proxy as in 1.0 | icons-design §3. A device's tree icon is fixed when the device is created (edge-cases-control4 F28), so the first build carries it. |

## 3. The frame (proxy, connections, capabilities)

| # | Item | Value | Status |
| --- | --- | --- | --- |
| F1 | proxy on 5001 | `<proxy proxybindingid="5001" primary="True" name="AWOL LTV-3500 Pro" image_source="c4z" small_image=… large_image=…>projector</proxy>` | O1 |
| F2 | 5001's connection class | `TV`, as Control4's certified Epson projector drivers declare (12 §6, from Control4's database; REPORTED) and one community projector-proxy driver too (09 §1.5) | REPORTED; the `projector` pages document no class |
| F3 | capabilities | 1.0's fallback frame, item for item, under the TV capability names. The `projector` proxy has no capability pages, and the community driver uses the TV names (09 §2.4). | ASSUMED accepted; the beta's Composer read checks it |
| F4 | Navigator icons | inside `<capabilities>`: `<navigator_display_option proxybindingid="5001"><display_icons>` with one `<Icon width="N" height="N">controller://driver/awol_ltv3500/icons/device/experience_N.png</Icon>` for N = 70, 90, 300, 512, 1024 | 12 §7 (documented for UI Button; Snap One's icon guide asks every driver for these sizes; public AV drivers declare it, REPORTED). In the package's first build, so it costs no reboot (12 §5, v1 V64). |
| F5 | every connection, command, event, variable and LIST item | as in 1.0, ids unchanged | the ledger (`tests/fixtures/ledger.lua`) holds them. From the first device of this package on, the frame is frozen as 1.0's was. |

With F1 to F5 in its first build, the package needs no controller reboot to
install (HOUSE: Modern Forms 1.3 and Hue Discussion 549 added new packages to
this controller without one). If Composer still asks "Restart Director?", the
Windows session answers Yes, and the owner reboots from System Manager.

## 4. The icons (O5)

| # | Rule |
| --- | --- |
| N1 | Five files `src/awol_ltv3500/www/icons/device/experience_{70,90,300,512,1024}.png`, RGBA PNG, square, transparent background. |
| N2 | Each is rendered by `tools/icons/render_device.py` at its own size from the same faceted model as the round-2 pair (the owner's choice, icons-design §7.1), with supersampled antialiasing. Nothing is scaled up from 16 or 32 px. |
| N3 | The art sits in Snap One's template box (12 §7: about 87 % of the width, its base below the centre) with a soft contact shadow, and fills the frame as the stock Apple TV and AVR art do in the owner's Watch-list screenshot. It reads on both the light and the dark Navigator backgrounds (icons-design R8). |
| N4 | `tools/make_icons.py` checks every file's size, mode, transparency and coverage without numpy, and CI runs its tests. `tools/build.sh` refuses a package whose `display_icons` addresses name a file the package lacks, or a file name other than its own. |
| N5 | Before anything is installed, the owner sees the five renders at 100 %, on a light and a dark background next to the stock art. |

## 5. Lua (both `driver.lua` and `projector/*`)

| # | Change | Why |
| --- | --- | --- |
| L1 | **A family of file names.** One constant lists `awol_ltv3500` and `awol_projector`. `project_devices()` asks `C4:GetDevices` for both, through the comma-separated `C4iNames` (API 22/_9), and keeps the device's own `GetDriverFileName()`. A failed lookup is "unknown", never "alone". | 10 R1, 09 §4.2: during the cutover the new device must see the 1.0 device. |
| L2 | **UDP 4352.** (a) A device with no address does not bind while a family device that has one exists. (b) A device binds at once when it gets an address. (c) A failed bind retries at 2 s, 10 s and 60 s, then every 60 s, never hourly. The 1.0 device never releases the port by itself (build 40, 09 §4.2), so the new device takes it within a minute of the 1.0 device's deletion. | 10 R2, adapted to O2: there is no tv build to free the port earlier. |
| L3 | **Proxy guard.** At late init the device reads its own proxy (`C4:GetDriverConfigInfo("proxies")`, API 22/_13, as `tools/probes/awol_probe_tv` does). If it is not `projector`, the device sends nothing, and Attention names the package and the way back. | 10 R3: a projector package forced onto a tv device must not drive it. |
| L4 | **Also controlled by.** When another device of the family has the same address (the same MAC too only while the UDP hub is on, `SHARE_UDP`; a 1.0 device answers no hub message, so it is matched by address only), Attention on this device says "Also controlled by device N (package, room)". This is read-only: it never changes the other device. | 10 R4, R8 |
| L5 | **D-pad holds on the projector proxy.** The `projector` pages list `START_UP` and `START_RIGHT` and no `STOP_` (09 §4.1). On this proxy a `START_<dir>` is one press, never a repeating hold. Every `STOP_<dir>` the driver receives is logged, so the beta shows whether the proxy sends them (K4). | Holds would otherwise repeat for the 10 s cap. A departure (§8). |
| L6 | Nothing else changes in the Lua: proxy.lua already answers every `projector` command (09 §4.1). `START_SCAN_FWD` and `START_SCAN_REV` end as "not supported". | 09 §4.1 |
| L7 | **Not built:** an import of the 1.0 device's settings, `<replaces>`, any call that binds, unbinds, renames or adds another device. | 10 §5, R8 |

## 6. Tooling, docs and records

- **T1.** Every tool, spec and workflow names `awol_ltv3500`: `tools/build.sh`, the Release workflow, `tools/deploy.py`, `tools/devserver.py`, `tools/serve_install.py`, the probe builder, the fake runtime and the ledger. Past records (CHANGELOG's 1.0 entry, Discussions, deploy history) keep `awol_projector`.
- **T2.** `deploy/house.yaml` names `drivers: awol_ltv3500` in the desired-state PR of the first 2.0 build. `deploy.py`'s brief says when an install is a **cutover** (a new package, so a new device) and not an update in place, and carries §7.
- **T3.** The manual (`src/awol_ltv3500/www/documentation.html`):
  - says the driver is the projector-proxy successor of 1.0;
  - gives the move from a 1.0 device as a chapter, with §7 and the way back;
  - says never to Update Driver a 1.0 device with this package, and never to delete and re-add a device to fix one;
  - names the IP tag and the Navigator icons.
- **T4.** `CHANGELOG.md` `## Unreleased` has the lines for dealers, with #42, #43 and #40.
- **T5.** `docs/status.md`, `CLAUDE.md`, `README.md`, `docs/composer-checklist.md` and `docs/c4-av-guidelines.md` are brought up to date. `README.md`'s driver table says "projector".
- **T6.** The release is **2.0**, codename in `.github/codenames.json` and its blurb in `.github/codename-notes.json`, first as `v2.0-beta.1`.

## 7. The house cutover (the Windows session; one sitting)

The room must be free. The owner looks once at C6 and checks a Navigator and a Halo at C8.
Standing approval covers every step. In each row, the last part says how to undo it.

| Step | What | Way back |
| --- | --- | --- |
| C0 | Back up the project. Record the room's end points, the 1.0 device's Connections, every script and agent line that names it (Copy All), its properties and the Watch list. | — |
| C1 | Add `awol_ltv3500.c4z` (Add or Update Driver) and then the device to the projector's room, named "AWOL LTV-3500 Pro (new)", with the address left empty. Read the end points at once; if adding moved them, set them back. | delete the new device |
| C2 | With the 1.0 device, pick a source so the projector is **on**. | Room Off |
| C3 | Disable the 1.0 device's programming lines, then clear its address and its MAC override. | set them again |
| C4 | Type the address and the MAC override on the new device. Expect Status On, HDMI 2 and "PJLink: answering" within seconds. UDP 4352 may show not listening until C9. | clear them |
| C5 | Move the AVR's HDMI out from the old HDMI 2 to the new HDMI 2. Set the room's Video End Point (and the audio end points as C0 recorded them) to the new device. | the reverse |
| C6 | The owner: pick a source, Room Off, pick another, Room Off. The session reads Power-On Timing and Last Action after each. | C5 to C3 in reverse |
| C7 | Recreate the disabled lines on the new device, by drag. | delete them |
| C8 | Rename the new device "AWOL LTV-3500 Pro". Hide the old device on Navigators, then Refresh Navigators. The owner looks at a Navigator, the app and a Halo. | the reverse |
| C9 | Delete the 1.0 device and its disabled lines. Within about a minute the new device reads "UDP 4352: listening". Back up again. | restore C0's backup, or add a 1.0 device from the v1.0 release |

## 8. Control4 guidelines ([`c4-av-guidelines.md`](c4-av-guidelines.md))

Everything 1.0 met is unchanged: one command at a time, confirmed by the
projector; power and input sequencing; the room ignores unsolicited changes.
This release adds or changes these:

- **Display proxy.** `projector` is Control4's own proxy for a projector, so
  Composer files the driver under projectors, as it does Control4's certified
  ones (O1).
- **Icons.** Navigator icons are declared at the sizes Snap One's icon
  guidance asks for (F4, N1 to N3).
- **Departure D5 (L5).** A d-pad hold on the projector proxy is a single press,
  because the proxy's pages document no `STOP_`. If the beta's log shows that
  `STOP_` commands arrive, holds come back in a later release.
- **Departure, undocumented support.** The `projector` proxy has no capability
  pages, so F3 uses the TV capability names. The beta's Composer read is the
  check.

## 9. Checks in the beta (no extra sitting)

| # | Check | Who |
| --- | --- | --- |
| B1 | Composer's search for "AWOL" shows the new package as Projector and IP. | Windows session, at C1 |
| B2 | The device's Properties, Connections and Programming events match 1.0's. Composer accepts F3, and the end point can be set. | Windows session, C1 to C5 |
| B3 | The Navigator, the app and the Halo show the new art, at the quality of the stock art. Whether the projector still appears in Watch (it may not with this proxy; it is not a source). | the owner, C8 |
| B4 | Whether `STOP_<dir>` arrives on a d-pad hold (the driver logs it). | the owner holds a direction once; the session reads the log |

## 10. Beta 2 (2026-12-04): #47, #48, #50

The house cutover to beta 1 (Discussion #49) passed B1 and B3 and left these
items. None of them changes the frame of §3, so beta 2 is an update in place
with no reboot.

| # | Item | Rule |
| --- | --- | --- |
| E1 | **#47, the power-state bounce.** An Off that arrives while a wake is still running, or soon after an On has landed, makes Power State alternate between Turning Off and On every 2 s for 8 to 14 s. One off took 52 s, from Off to landed. | From the Off until it lands, Power State reads only Turning Off and then Off. A read that the projector is on, during an off the driver is already running, is evidence for the off sequence (still cooling down, or not yet acted on): it never sets On. An Off that cancels a wake after Wake-on-LAN went out finishes the off as soon as the projector answers, through the normal off path (standby, then OK on the dialog). It does not report "turned on outside Control4". An off from steady On still lands in about 18 s, and one during a wake lands no later than the wake's answer plus that. |
| E2 | **#48.1** Composer sends `SET_DEFAULT_INPUT` with `BINDING_ID 0` on every page load. | Logged at debug only. Last Action does not change. |
| E3 | **#48.2** A 1.0 device (`awol_projector.c4z`) is called "device N of this driver". | Texts name a 1.0 device as "the 1.0 device N (awol_projector)", in every Status, Control Ports and Attention text that names a family device. |
| E4 | **#48.3** A 1.0 device's Network address is not seen by `GetBindingsByDevice`/`GetNetworkBindingsByDevice` as read (HOUSE, the cutover). | Make no text depend on that read. When the other device's address is unknown, the texts say "another device of this driver family holds UDP 4352" and give the same advice as L2. The calls are still tried. Log once, at info, the raw shape they returned, so the house log answers K8/PQ4. |
| E5 | **#48.4** The Inputs row did not follow a binding change for about an hour. | The row follows binding changes as Director reports them, through the documented binding notifications, or failing that a read at the next page refresh. Cite the API page. The poll's cadence and its reason (the owner's rule that each poll says why): a 60 s re-read of Director's project only, nothing on the network, as a last resort because neither OnPIP nor BINDING_CHANGE_ACTION has been seen on a controller. It rides on the rows' refresh at each poll result, so a change shows within about two minutes while Power State reads On or Off, later while it reads Not Answering, and not while the device has no address. A `GET_DEFAULT_INPUT` reads the row too, but it is no page refresh: the proxy sends it at its initialization (PP `18_projector_proxy_commands/_7-GETDEFAULTINPUT.md`, `28_tv_proxy_commands/_7-GETDEFAULTINPUT.md`). |
| E6 | **#50, the icon.** | Redraw every icon (the 16/32 pair and the five Navigator sizes), following issue #50 and the reference photo in `local/refs/2026-12-03-fox-style-reference.webp`:<br>- a crisp low-poly drawing with symmetric, mirrored, flat-shaded facets and sharp edges, calm, with no grain or noise and no random triangulation;<br>- two tones, from dark grey to iron ore;<br>- very clearly the LTV-3500 Pro (its long, low body, the recessed top window and the trim line);<br>- every size native, in the template box of N1 to N4, and R8 contrast on light and dark backgrounds.<br>The owner sees the sheets before release (N5). |

## 11. Beta 3 (2026-12-05): #55, then #52

| # | Item | Rule |
| --- | --- | --- |
| G1 | **#55, the leaked PJLink session.** On the house, build 50 held the projector's only PJLink session from a power-on at 17:31 until its Lua restarted (17:46:11). It blamed "another system". A replay of the power sequence alone leaked nothing (issue comment). | Find the path in the full driver that opens a PJLink client and never closes it. Suspects: the input step at ready, the picture and health reads, the listener, and address follow, together with the beta-2 power paths. Fix it at the cause. A spec and an e2e scenario must fail on build 50 and pass after the fix. |
| G2 | **Safety net.** | One PJLink client per device at a time. Every client the driver opens is closed on its reply, its error, or a hard cap (a little longer than the longest single PJLink exchange, and under the projector's own idle drop), whichever comes first. Before a busy, refused or "another system" verdict, the driver checks for an open client of its own. If it has one, it closes it, logs it once at warn, and retries once. |
| G3 | **Property rows fit Composer's field.** On the house, the values of Last Action, Attention, Control Ports, Power-On Timing and Inputs are cut off at the field's width (screenshot kept in `local/refs`, 2026-12-04). | Every read-only property value fits within the visible width, measured from that screenshot, and a spec enforces it for every text the Lua can produce. The detail moves to the Documentation tab (the meaning of each short text) and to the log. Each row still says what happened, why, and what to do, in short form. |
| G4 | **#52's leftovers** | Items 1 to 7 of #52, as written there. |

**Where G1 and G2 stand (2026-12-05, the review of beta 3).** G1's "find the path" stays open, pending K14's
variant. The cause of #55 is [assumed]: a controller `Close(false)`, made from a timer (tcp_tx's greeting deadline)
on a connection that has read nothing, may keep the socket, and the projector, which greets it later, then waits for
its line for ever (FW `08` R2.1). `tests/spec/pjlink_leak_spec.lua` and the e2e check fail on build 50 only under
that Close, which they model; the house's sequence passes on build 50, and no path of build 50 that leaks under the
Close the SDK describes has been found. The K14 variant of [`tools/probes/README.md`](../tools/probes/README.md) (a
Close from a timer, a `ReadUntil` pending, on an established connection that has read nothing) measures it
([`composer-checklist.md`](composer-checklist.md) step 69). Until it has run, #55 stays open: pull request #56 refers
to it ("Refs #55") and closes only #52. What beta 3 builds no longer depends on that Close: a connection given up
before its greeting carries the harmless `%1CLSS ?`, written before anything can close it, so the projector answers
and closes it itself. That amends [`v1-design.md`](v1-design.md) V5; that the projector reads a line written before
its greeting is [assumed] from FW `08` R2.1 and holds in both fakes, not yet seen on the unit. G2's "one PJLink
client per device" is built as one per host: the bound exchange, or its one draining connection, and a `pjlink_at`
read of another host may be open at once; before a busy, refused or "another system" verdict, the check covers the
driver's own connections that were closed with nothing on them. Every established connection the transport closes carries a line first (the caller's or the harmless read, also one greeted at an address the binding has left, AF8), except one greeted `PJLINK ERRA`, where the projector refused the session and waits for no line (it is not on G2's list either), and is closed with flush, so that line goes before the close (`Close(false)` drops a queued write, API `14_lua_tcp_client/_2-Close.md`). G2's list therefore holds only connects cancelled before they were confirmed (until the `OnError` that confirms the cancel), connections whose every harmless write raised, and unlined clients whose Close raised. Nothing is written after a Close: the check closes a listed client again and writes nothing on it. Known edge, left unfixed: a `Write` that raises inside `OnRead` leaves that connection closed inside the callback with nothing on it and unlisted (not what #55 suspects).
