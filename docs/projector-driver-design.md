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
| F3 | capabilities | 1.0's fallback frame, item for item, under the TV capability names. The `projector` proxy has no capability pages, and the community driver uses the TV names (09 §2.4). | ASSUMED accepted; the beta's Composer read checks it. Amended 2026-12-06: beta 5 lowers `audio_consumer_count` to 1 (F6) |
| F4 | Navigator icons | inside `<capabilities>`: `<navigator_display_option proxybindingid="5001"><display_icons>` with one `<Icon width="N" height="N">controller://driver/awol_ltv3500/icons/device/experience_N.png</Icon>` for N = 70, 90, 300, 512, 1024 | 12 §7 (documented for UI Button; Snap One's icon guide asks every driver for these sizes; public AV drivers declare it, REPORTED). In the package's first build, so it costs no reboot (12 §5, v1 V64). |
| F5 | every connection, command, event, variable and LIST item | as in 1.0, ids unchanged | the ledger (`tests/fixtures/ledger.lua`) holds them. From the first device of this package on, the frame is frozen as 1.0's was. Amended 2026-12-06: beta 5 removes the three HDMI audio inputs (F6, the one exception). |
| F6 | the HDMI inputs' audio inputs | 3000 to 3002 (class HDMI) removed and `audio_consumer_count` 4 → 1 in beta 5; 3003 (AV In, STEREO) stays; SET_INPUT keeps 3000–3002 as aliases of HDMI 1–3 | owner's decision 2026-12-06, #68, departure D7 ([hdmi-audio-design.md](hdmi-audio-design.md)); a capabilities change, so the install needs a controller reboot from System Manager |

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

## 12. Beta 4 (2026-12-05): #61, with #55's beta 3 findings

Issue #61; branch `fix/beta4-61`, from `main` at build 57 (v2.0-beta.3, on the house). The evidence is #55's last
comment (build 57 on the house, 2026-12-05: Composer's log with Debug Mode Off and three property readings) and
the owner's decisions of 2026-12-05 in #61. Every item was root-caused on both fakes and then challenged by a
second, independent pass; where the two disagreed, this section takes the challenge's fix and says so. Beta 4
changes no `<capabilities>` and no connection, so it is an update in place with no reboot. The pull request closes
#61 and refers to #55 ("Refs #55"): H6 says why #55 stays open.

| # | Item | Rule, in one line |
| --- | --- | --- |
| H1 | The boot "held by another client" and the 17 G2 warns | A connect still pending is never a hold and runs no own-connection check; a cancelled connect is logged at debug; the Attention waits for a second rest. |
| H2 | "Instant updates off" after a Control4 Off | A missed datagram counts only for an HDMI/AV-to-HDMI/AV change seen while steady On. |
| H3 | `picture: blank Off …` warns at power-on, and the lost unblank | Normal results log at info; an unblank that could not run waits for PJLink, at most 120 s, and runs once. |
| H4 | Every property value fits a 1280-px Composer window (D1) | 40 characters at the longest, with a short-text rule per row; the detail goes to the Documentation tab and the log. |
| H5 | Three labels renamed, typed values carried across (D2) | New labels of at most 18 characters; the old properties stay, hidden and kept in step; one copy at the first start. |
| H6 | What stays for K14 | The cause of #55, the controller's cancel, the boot's cause, the late `AVMT 10`. |

### H1. The boot "held by another client" and the 17 G2 warns (#55)

**Evidence.** On the house, G2's own-connection warn fired 17 times: "1 connection(s) of the driver's own may still
have been open with nothing sent (the oldest from N s ago); closed again, trying once more before blaming another
system", with N = 3, 5 and 24 around the wakes and offs, and N = 120 every few minutes while the projector was off.
During the 18:46 wake, which came 35 s after an Off, Attention read "PJLink held by another client" for 36 s and
Status "On, Android home or app (PJLink busy)"; it cleared by itself after one 30 s rest and a try, and the 19:30
wake, after a long standby, showed none of it.

**Cause (verified on the fakes; the hardware part inferred).** In standby the projector is silent, and the OFF poll
still sends a PJLink read every 120 s. Its connect never completes; tcp_tx's connect deadline closes it, and the
transport lists it as "a connect cancelled" until the `OnError` that confirms the cancel. `T:usable` treats an
exchange not greeted `slow_ms` (500 ms) after it **started** as a held thread, so 0.5 s into each pending standby
connect the routing's check reached G2's own check, found the connect listed at the previous poll, 120 s earlier,
and warned. The same path ran during the 2 s BOOTING polls, and before the refusals a booting projector gives first.
With the scratch switch that delivers the cancel's `OnError` late (127 s), build 57 gives exactly the house pattern:
a warn every 120 s, each "from 120 s ago"; with the fake's default (the `OnError` at once) it gives none, which is
why no spec saw it. So on OS 3.4.3 the `OnError` of a cancelled connect does not reach the driver within 120 s, or
never does (inferred; the hardware cannot tell the two apart). The boot text reproduces with the fake's
`boot_silent` (the port listens before it serves, itself [assumed] in
[`fake-projector-design.md`](fake-projector-design.md)) on a wake 35 s after an Off: a greeting later than
`GREETING_MS` after `OnConnect` is a busy, two busies make a rest, and the rest raises the Attention. That the
house's busy was the projector starting, and not another client, is [assumed].

**Rule** (the challenge's fix A, B and C; the first investigation's boot gate and its change to G2's trigger are
not taken):

- **A1.** While the driver's own PJLink connect is still pending (the client exists and has no `connected_at`),
  `usable("pjlink")` returns `false` with reason `pjlink_slow` and the detail "PJLink: no connection yet after N ms".
  It runs no own-connection check and blames no other system. Routing beside to 4660 (AC3) is unchanged, so an Off
  whose 4660 frame needs that route still goes out behind a pending PJLink connect. Every caller already got
  `false` there; only the reason changes (it was `in_flight`).
- **A2.** Once connected, the hold threshold counts `slow_ms` from `connected_at`, not from the start; until then the
  verdict stays `pjlink_slow`, with no blame. A pump between `OnConnect` and a normal greeting runs no check.
- **A3.** G2's own check logs at **warn** only when one of the clients it found had been established
  (`connected_at` set, a cancelled connect that connected late included); a list of cancelled connects alone logs
  the same text at **debug**. It still closes them again and retries once. This amends §11 G2 ("logs it once at
  warn"). G2's trigger is unchanged: busy, refused, greeting timeout and "another system" (`refused` stays; dropping
  it rested on an [assumed] backlog and saved one reset round trip).
- **A4.** The routing's info line, printed while the PJLink exchange is not usable during a pending connect, reads
  "PJLink not connected yet; 4660 used meanwhile" (it read "PJLink is held by another client").
- **B. The Attention waits for a second rest.** `health` counts the rests of the current run of busies
  (`rests`: incremented when a rest starts, reset to 0 by any reply and by a refusal or a silent connect, which
  show PJLink is not up, together with the rest's back-off; exposed in `copy()`). The rows add the
  `pjlink_held` Attention item only when `rests >= 2`: the try after the first rest was still busy. Status keeps
  "(PJLink busy)", which is true, and Last Action keeps the reason `pjlink_held`. A real holder's Attention appears
  about 40 to 60 s later than in beta 3 (verified: 93 s for a holder from the boot, 111 s for one after an answered
  boot); a starting projector raises none. No new reason, no boot window, no change to rests or readiness.
- **C. A cancelled connect that completes after all.** When `OnConnect` arrives for a client already closed at its
  connect deadline (the case K14 may show: Director's Close did not stop the kernel's connect), the transport logs
  once at warn "a connect cancelled at its deadline completed after all; tried a harmless read; kept on G2's list",
  tries the harmless `%1CLSS ?` once and closes with flush, as §11 asks of every established connection it closes. It
  does not wait for the next busy. The try proves nothing: once a client is closed no data can be written on it
  (`_2-Close.md` documents no error for that, so a `Write` that returns may have sent nothing), so the client stays on
  G2's list, as established, until Director ends its socket: the next busy still runs G2's check (at warn, A3) and
  retries once instead of blaming another system.

The fake runtime gets two switches, both off by default so every existing spec runs as before:
`c4.tcp_cancel_error_ms` (the `OnError` of a connect cancelled by Close arrives that many ms after the connect
started; `"never"` drops it), and `c4.tcp_ignore_cancel` (a Close of a connecting client is ignored, and the connect
completes later with `OnConnect`). Its comment that the cancel's `OnError` fires (seen on OS 3.4.2) gains the house's
3.4.3 evidence that it comes late or never.

### H2. "Instant updates off" after a Control4 Off

**Evidence.** After the 19:31:45 Off, which Control4 sent, Attention read "Instant updates off: set its PJLink remote
IP to <addr>", and it stayed while the projector was off. The projector's remote IP is set to the controller.

**Cause (verified on the Lua fake, read by read).** The count of missed `%2INPT=` datagrams goes up in the driver's
`on_input` for any input change a read sees while no input sequence runs, whatever the power state and whatever the
values; only a datagram resets it, and none comes in standby. A Control4 Off reads `INPT ?` on purpose to find the
power-off dialog (`power_confirm.lua`), gets `ERR3`, and the input becomes "android": a false miss at every Control4
Off. A boot read that finds a different row than before the Off is another. Two make the item. The firmware sends
`%2INPT=3x` only when the TV app announces an input change, nothing for `ERR3` and nothing at an off
([`research/08-firmware-reread.md`](research/08-firmware-reread.md) R2.4; [`v1-design.md`](v1-design.md) V18, G7).
The house's two counts came from Control4 Off dialog reads, with either a boot read or a third dialog read
([assumed]: Debug Mode was Off; a resume may send no `%2LKUP` or `%2POWR=1` to reset the count, 08). A remote-key Off
does not raise the item, even on build 57.

**Rule** (the challenge's correction of the first fix). A change counts as a missed datagram only when all hold:
the read came from outside an input sequence (as before), the listener can hear (as before), the power state is
steadily On (observed `ON` and no power intent running), and both the previous and the new value are inputs (rows
of HDMI 1 to 3 or AV, not "android" or "other"). Both gates stay: the power gate covers the dialog and boot reads,
the kind gate an excursion to Android while On. The count is **not** reset when the projector leaves On: two real
misses while On are a true finding, and they stay until a datagram arrives. The first read of each On is not made a
baseline (one residual miss after a remote wake is not enough for the item). This amends the S4 row of
[`v1-design.md`](v1-design.md): "two changes from one input to another, seen by reads while On".

### H3. The `picture: blank Off` warns at power-on, and the lost unblank

**Evidence.** "picture: blank Off failed: pjlink_held" at 18:47:55 and "picture: blank Off unchanged: nil" at
19:30:56.

**Cause (verified by reading and a scratch spec).** Both lines come from one statement in `picture.lua`, which logs
every result but "landed" at warn with the result's reason. "unchanged: nil" is the normal case: the unblank read
`AVMT ?`, found the picture shown and had no reason to give. "failed: pjlink_held" is the unblank at ready while
PJLink was resting: the read can go only over PJLink, the queue ended it unusable and wrote nothing, and nothing ever
tries the unblank again (`after_power_on` has one caller and the power sequence ignores its result). A picture left
blanked before such a boot stays blanked, which is the case the unblank exists for. Ready while PJLink is not usable
is intended (readiness rule (c)), so this recurs whenever a boot meets a held or slow PJLink.

**Rule** (the challenge's fix; the first investigation deferred on too few reasons and cancelled from the wrong
places):

- **Log.** Info for landed, unchanged, superseded and deferred, and for accepted on the power-on path; warn for
  failed and refused, and for accepted on a user's command. The text is the reason, or when there is none what the
  projector stores: "blank Off unchanged: stores Off".
- **Defer.** When the power-on read fails for any reason except `stopped`, `cancelled` and `identity_held` (a read
  writes nothing, so no reason is unsafe), `after_power_on` ends at once with the new result `deferred` (so the input
  step over 4660 is not delayed) and logs at info "unblank waits for PJLink (<reason phrase>)". It keeps the
  deferral and a `still()` function from the power sequence.
- **`still()`** returns `true` (may run now), `nil` (wait: the input step of that power-on is still running) or
  `false` (drop: the power state is no longer On, or a newer power intent has started since that power-on's steps
  began, whether it still runs or has ended already: power counts every intent it creates or begins). So no list of
  cancel points
  has to stay complete, and the deferred read never interleaves the input step's sets and read-backs
  ([`power-timing-design.md`](power-timing-design.md) §7.2).
- **Run once.** On the first PJLink result with outcome replied that `note()` sees after its de-duplication (the
  30 s ON poll is one, a Test Connection another), while `still()` is `true` and within `BOOT_WINDOW_MS` (120 s) of
  the deferral: one `AVMT ?`, then at most one `AVMT 10` (resent = true, priority "seq", not recorded), through the
  AVMT lane. Logged at info "unblank after PJLink came free". A late read of a `2x` code writes nothing, and the late
  run asks `still()` again between its read and its set ("unblank dropped: power changed before its set").
- **Drop.** A Control4 blank command (On, Off or Toggle: last command wins), `still()` false, or the 120 s limit
  ends the deferral, logged at info "unblank dropped: a Control4 blank command", "… power changed" or "… past
  120 s". The limit is mandatory: a password fixed or PJLink switched back on hours later must not undo an
  `AVMT 11` another client set on purpose. The coordinator files the number as a `question`; the build does not
  wait for it.
- **Amends** [`power-timing-design.md`](power-timing-design.md) §4.4 and PTA5 and [`v1-design.md`](v1-design.md)
  PTA5: after ready, besides the `POLL_ON_MS` polls, the one deferred unblank pair may run, after the input step and
  within `BOOT_WINDOW_MS`; PTA5 counts it as the unblank pair. §7.2's order (unblank before the input step) holds
  whenever PJLink is usable at ready.

### H4. Every property value fits a 1280-px Composer window (D1)

**Evidence.** The owner's decision (2026-12-05, #61): in a Composer window 1280 px wide, the value field is 243 px,
about 41 characters of its font. Beta 3 fitted a wider window (§11 G3). On the house these were cut: Control Ports
(52 characters), Projector (54), MAC Address (49), Inputs (48); Last Action and Power-On Timing were tight.

**Rule.**

- `texts_reasons.WIDTH` becomes **40** characters. `FIELD` becomes **1850** hundredths of an em: beta 3's field held
  about 72 characters of the cut rows in 3340 (46 a character), 41 characters are about 1900, less about 3 % for the
  difference between the Arial metrics and Composer's own font ([derived]; the beta 4 install's screenshot at
  1280 px checks it). `PHRASE_MAX` becomes **20**, so "HH:MM " (6) + a subject with its colon (at most 14) + a phrase
  fits 40. `row_width_spec` pins the three numbers and renders every text the Lua can produce against them, as in
  beta 3, each variable part at its longest (the placeholders 255.255.255.255, device 99999, 999 s, names in capitals
  and wide letters).
- The reason **codes** do not change, only their phrases (at most 20 characters): for example `pjlink_held` "PJLink
  in use", `pjlink_slow` "PJLink no greeting", `identity_held` "other device answers", `address_switched_off`
  "Follow Address is Off".
- Each row says what happened, why and what to do in short words; what a short word means is in a table of the
  Documentation tab, and the full detail (times, ids, the whole firmware string, every port) goes to the log at
  info when it changes. The last-resort cut stays, for values nobody foresaw.

| Row | Short-text rule | Beta 3 (longest seen or rendered) | Beta 4 |
| --- | --- | --- | --- |
| Control Ports | `PJLink <state>, 4660 <state>, UDP <udp>`. A port's state is one word of at most 7 (ok, off, busy for busy and resting, pw set, bad pw, not PJ, refused, silent, mute, unknown); the rest time and the "since" go to the log. UDP is at most 7: hub, via hub, listen, yielded, held, off, in use, none; the device id and the time go to the log. | `PJLink: answering · 4660: answering · UDP: hub of 2, 23:59` (58) | `PJLink ok, 4660 ok, UDP hub` (27); longest `PJLink silent, 4660 silent, UDP yielded` (39) |
| Projector | `<model> · fw <firmware>`, then ` · <name>` only when at least 6 characters of it fit. The model is cut at 16; the firmware shows its 8-digit build date when the version string holds one (the whole string goes to the log). | `LTV-3500Pro, firmware V1.00.1A.20250506, name Example Room Projector` (68) | `LTV-3500Pro · fw 20250506` (25); with a name `LTV-3500Pro · fw 20250506 · Example…` (36) |
| MAC Address | `<mac> · <source> <date>`: the source is one word of at most 8 (ARP, reported, 4660, accepted) followed by the date; typed and project have no date. A mismatch: `stored …:53:01, ARP …:53:02, own …:53:02` (own = the projector's own report; none when absent). | `00:00:5e:00:53:01 (learned 2026-12-03 from the controller's ARP)` (64) | `00:00:5e:00:53:01 · ARP 2026-12-03` (34); longest `00:00:5e:00:53:01 · accepted 2026-12-03` (39); `00:00:5e:00:53:01 · typed` (25) |
| Inputs | One input bound: `HDMI 2: <device> · N free`, the device name cut to what is left. Two or more bound: short labels `H1:`, `H2:`, `H3:`, `AV:`, the names sharing the room by width, then ` · N free` only while it fits. Nothing bound: `Nothing bound (4 free)`. Which inputs are free is in the log. | `HDMI 1: Apple… · HDMI 2: AV Rec… · HDMI 3: Xbox S… · free: AV In` (64) | `HDMI 2: Example AV Receiver · 3 free` (36); `H1: Apple TV · H2: AV Rec… · H3: Xbox…` (38) |
| Last Action | `HH:MM <subject>: <phrase>`: subjects of at most 14 with the colon (`Blank:` not `Picture blank:`), phrases of at most 20. Test Connection names only what is not fine, worst first, then `, +N more`. The update line keeps the build and what resumes. | `23:59 Test: PJLink password set, 4660 answering, MAC no ARP entry` (65); `23:59 Volume down: cancelled (a later command replaced it)` (58) | `23:59 Test: PJLink password set, +1 more` (40); `23:59 Volume down: replaced by newer` (36); `23:59 Build 99999-dev; On resumes` (33) |
| Power-On Timing | `HH:MM <kind> up Ns ready Ns <input> Ns`: kind `C4` (a power-on Control4 started) or `ext` (outside Control4); `told Ns` replaces `ready Ns` when a Power On Delay made them differ; the input's time becomes `failed` or `undone` when it did not land or was not kept. The notes (TV app not seen, PJLink's own time) go to the log. | `23:59 wake: answer 999 s, ready 999 s, told 999 s, HDMI 3 999 s` (63) | `23:59 C4 up 31s ready 41s HDMI 2 42s` (36); longest `23:59 ext up 999s ready 999s HDMI 3 999s` (40) |

The other rows follow the same rule, for example: Status `On, Android home (PJLink password)` (the moment Control4
was told moves to Power-On Timing); Attention `Set PJLink remote IP to 10.0.2.10`, `MAC unknown: remote on, or MAC
Override`, the first item's short form followed by ` (+N)` when there are several; Found Projectors
`10.0.2.160 …:53:01 LTV-3500Pro`; Projector Address `10.0.2.160 (not followed)`; Picture `Blanked by projector (last
known)`; Driver Version `99999-dev: needs OS 3.3.0.12345+`. The texts that name a renamed property use the new label
(H5). The Documentation tab, `CHANGELOG.md` and the docs that quote a row text quote the beta 4 text.

### H5. Three labels renamed, each typed value carried across (D2)

**Evidence.** Composer's label column is 122 px, about 18 characters; three labels were cut on the house (owner,
2026-12-05, #61).

**Rule.**

- **The labels.** `MAC Address Override` becomes **`MAC Override`**, `Find And Follow Address` becomes **`Follow
  Address`**, `Input Switch Delay (s)` becomes **`Input Delay (s)`**. Each new property takes the old one's place in
  `driver.xml`, with the same type, items, range, default and tooltip meaning. No other property label is over 18
  characters (`Power On Delay (s)` is 18); a spec reads `driver.xml` and fails on any shown label over 18.
- **The old properties stay** in `driver.xml`, after `Power-On Timing` and before the development-only block, with
  their beta 3 type, items, range and default, so that Director keeps each value across the update in place
  ([assumed]: a property whose name and type stay keeps its value on an update, which every in-place update of
  this project has shown). They are hidden with `C4:SetPropertyAttribs(name, 1)` (API
  `24_properties/_4-SetPropertyAttribs.md`; not allowed in `OnDriverInit`) at every `OnDriverLateInit`, and again
  400 ms and 1.5 s later, because Composer drops attribute changes that arrive in the same burst as row updates (the
  Hue project's hardware finding of 2026-10-24). A missing `SetPropertyAttribs` is logged at debug and left alone.
- **Defaults** (an empty value reads as the default, as before): `MAC Override` empty after trimming; `Follow
  Address` anything but `Off`; `Input Delay (s)` whatever `delays.input_ms` reads as 0.
- **The copy.** At `OnDriverLateInit` (any `DIT`), for each pair, before anything reads the setting: when the new
  property is at its default and the old one is not, and the old value is not the record's `stale` value, the driver
  writes the old value into the new property with `C4:UpdateProperty` (API `24_properties/_5-UpdateProperty.md`)
  and applies it as a dealer's change of the new property would be applied. It logs at info "properties: carried
  <old> to <new> (<value>)". When the new property is not at its default, it wins and nothing is copied. The three
  settings are read through one accessor, which applies the same rule, so no module can read a setting before the
  copy (a `Find And Follow Address` set to Off must never let a first start search).
- **The record.** A new persisted key, **`awol.renamed`** (added to [`v1-design.md`](v1-design.md) §3.11 by this item;
  a record of what the driver did, never a desired state), holds one entry per pair, under `mac`, `follow` and
  `input_delay`: `{ at = <epoch>, build = <text>, copied = <the value copied, or absent>, stale = <text, or
  absent> }`. It is written for every pair at the first start of a build with the new labels, copied or not.
- **Kept in step.** Whenever the new property changes, and once after the copy at each start, the driver writes the
  same value into the hidden old property and reads it back from `Properties` (API
  `24_properties/_1-Properties_table.md`). If the read-back differs, it logs at warn "properties: could not keep
  <old> in step with <new>; a downgrade to beta 3 would show <value>" and records that value as `stale`, so a later
  start never takes it for a dealer's choice. `OnPropertyChanged` for an old name is logged at info "properties:
  <old> is replaced by <new>; ignored" and changes nothing.

| Case | Decision |
| --- | --- |
| First start after the update (a beta 1, 2 or 3 device updated in place) | Copy each non-default old value into its new property, apply it, log it, write the record. The house's typed MAC override and any delay or switch reach the new rows with no click. |
| Already copied (any later start) | Nothing to copy: the new property holds the value and the old one is kept in step. A new property the dealer later set back to its default stays at it, because the old one was set to the default too. |
| Default values | Nothing copied; the record is written with no `copied`. |
| A new device added with beta 4 | The old properties are at their defaults: nothing copied, the record written. |
| Downgrade to beta 3 | Beta 3 knows only the old labels and shows them again, holding the value the dealer last set in beta 4 (kept in step), so nothing is lost. The new properties leave with beta 4's `driver.xml` ([assumed]); beta 3 leaves `awol.renamed` untouched (its store keeps keys it does not know). |
| Back to beta 4 after a downgrade | The new properties come back at their defaults ([assumed]: no Director documentation says a property missing from an intermediate `driver.xml` is dropped; checklist step 74 checks it) and the old ones hold what was set in beta 3, so the copy runs again: what the dealer set last wins. Only a value recorded `stale` is not carried. If Director kept a new property's non-default value instead, that value wins over a different beta 3 value and the old row is put back in step; the start logs it at info ("kept <new> (<value>); its hidden old row read <value>"), so the dropped beta 3 value is not lost silently. |
| A value typed into an old property later | Not possible from Composer while it is hidden. If Director reports one anyway, it is ignored at once; at the next start the new property wins unless it is at its default, in which case the old value is carried (unless `stale`). |
| Reinstall in place (the same or a later build with the new labels) | Director keeps both values and the record: nothing copied. |
| A project restored from a backup | The backup carries the properties and the persisted keys together: a beta 3 backup is the downgrade case, a beta 4 backup the reinstall case. |
| A 1.0 device (`awol_projector.c4z`) | Untouched: that package stays at build 40 (O2) with its own labels. The cutover (§7) is a new device, and its brief types the values into the new labels by hand; the driver never reads another device's properties. |

### H6. What stays for K14

#55 stays open after beta 4. K14's variant ([`composer-checklist.md`](composer-checklist.md) step 69,
[`../tools/probes/README.md`](../tools/probes/README.md)) still has to show: whether a controller `Close` made from a
timer keeps a socket (§11, G1's "find the path"); whether the `OnError` of a cancelled connect comes late or never
on OS 3.4.3, and whether such a connect can still complete (H1 C covers it either way); whether the boot's busy was
the server listening before it serves or a cancelled connect completing (H1 B stops it being blamed on someone else
either way); and whether a refusal can ever come from a held thread (the backlog, [assumed] in
[`edge-cases-projector.md`](edge-cases-projector.md) T1). A wake with Debug Mode on would settle the boot's cause
sooner. Whether the projector keeps an `AVMT 10` sent after a boot (PTH2) stays open for H3's late unblank. None of
these blocks beta 4.

### Files

Three owners build at once, each only in its own files; the coordinator integrates (and fixes anything in a file
nobody owns), runs `tools/check.sh` and `tools/build.sh`, and commits. The shared strings are the ones written above:
the labels and defaults of H5, `awol.renamed`, `health:copy().rests`, the picture result `deferred`, WIDTH 40,
FIELD 1850, PHRASE_MAX 20, and the reason codes, which do not change.

| Owner | Files | Changes |
| --- | --- | --- |
| NET | `src/awol_ltv3500/projector/transport.lua`, `health.lua`, `queue.lua`, `queue_route.lua`, `picture.lua`, `power_seq.lua`, `power_confirm.lua`, `config.lua`; `tests/spec/transport_spec.lua`, `health_spec.lua`, `queue_spec.lua`, `picture_spec.lua`, `power_spec.lua`, `power_bounce_spec.lua`, `pjlink_leak_spec.lua`; `tests/helpers/fake_c4.lua`; `tests/e2e/projector_e2e.lua` | H1 A1 to A4 and C (transport, queue_route), H1 B's counter (`health`: `rests` in `copy()`), H3 (picture's log, deferral and once-only run; `power_seq` passes `still()`), the two fake switches and the comment, and the old label in `config.lua`'s comment. Specs: a pending connect past `slow_ms` with a listed cancel returns `pjlink_slow`, leaves the list and warns nothing (fails on build 57); `_own_check` at debug for cancels alone and at warn with an established client, a late-connecting cancel included; C's late `OnConnect` is written to and closed; `rests` counts and resets; 20 min of standby under `tcp_cancel_error_ms` gives no G2 warn and `w:check` passes; a wake 35 s after an Off with `boot_silent` still lands HDMI 2; H3's list (deferral for `pjlink_held`, `pjlink_slow`, `in_flight`, `no_reply`; none for `identity_held`, `stopped`; `still()` nil and false; past 120 s; a `2x` code late; once only; the log levels); the 18:47 sequence (ready while held, an Off 1 s later, no `AVMT` set ever); an outside Off during the deferral; a PTA5 count with PJLink held at ready. `queue.lua`, `power_confirm.lua`, `queue_spec` and `power_spec` change only if the above needs it. |
| DRIVER | `src/awol_ltv3500/driver.lua`, `driver.xml`, `projector/inputs.lua`, `projector/store.lua`, and the old labels in the comments and log lines of `projector/finder.lua`, `identity.lua`, `address.lua`, `delays.lua`, `inputs_seq.lua`; new specs `tests/spec/property_rename_spec.lua` and `tests/spec/notify_miss_spec.lua`; `tests/spec/awol_ltv3500_driver_spec.lua`, `store_spec.lua`, `identity_spec.lua`, `delays_spec.lua`, `ledger_spec.lua`, `tests/fixtures/ledger.lua` | H2 (the gates in `on_input`); H5 (the labels, the hidden old properties, the accessor, the copy, the record, keeping in step, the hide at late init and again; `awol.renamed` in the store). `property_rename_spec`: every case of H5's table that a fake can run, and the label check (every shown label at most 18 characters). `notify_miss_spec`: the house sequence (SET_INPUT, OFF, ON, SET_INPUT, OFF, then over 2 min in standby: no item at any step), a Control4 Off's dialog read never counts, Off/On/Off with notifications off raises nothing, Android excursions do not count, a remote-key Off stays clean, and the true positive still raises it. The other specs take the new labels. |
| TEXTS | `src/awol_ltv3500/projector/texts.lua`, `texts_address.lua`, `texts_audio.lua`, `texts_reasons.lua`, `texts_records.lua`, `texts_timing.lua`, `rows.lua`, `family.lua`, `proxy.lua`; `tests/spec/texts_spec.lua`, `rows_spec.lua`, `row_width_spec.lua`, `family_spec.lua`, `proxy_spec.lua`, and the specs outside the other two lists that assert row texts: `cutover_spec.lua`, `lifecycle_spec.lua`, `complaint_spec.lua`, `actions_spec.lua`, `surface_spec.lua`, `inputs_spec.lua` (with the new labels where they set a property); `src/awol_ltv3500/www/documentation.html`; `CHANGELOG.md` (`## Unreleased`); `docs/status.md`; `docs/composer-checklist.md`; `tools/deploy.py`, `tools/tests/test_deploy.py` | H4 (WIDTH, FIELD, PHRASE_MAX, every row's short texts, the reason phrases, the Documentation tab's table of short texts); H1 B in `rows.lua` (`pjlink_held` only when `rests >= 2`; `rows_spec` updated); the new labels in every text, the Documentation tab and the cutover brief (C4 types into `MAC Override`, `Follow Address`, `Input Delay (s)`; C0 still records the 1.0 device's own labels). CHANGELOG lines (#55, #61) for H1 to H5; `status.md` for beta 4; the checklist: the rows at 1280 px (screenshot), the carried values on the house's rows with the old rows hidden, and the "carried" and "keep in step" log lines. |
