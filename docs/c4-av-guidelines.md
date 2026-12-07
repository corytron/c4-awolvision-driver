# Control4 AV guidelines: the checklist for a display driver

Rule (CLAUDE.md, "Control4 AV guidelines"; the coordinator's default of
2026-12-02, until the owner says otherwise): the projector behaves in
Control4 the way Control4's own displays do, and follows Control4's
published guidance for function and UI. This file is the checklist that rule
points to. Every row paraphrases one expectation, cites where it comes from,
says why an owner or dealer would notice, applies it to the AWOL Vision
LTV-3500 Pro as the research found it, and gives a status.

It is the AV counterpart of the Hue project's lighting checklist
(`~/projects/c4-hue-driver/docs/c4-lighting-guidelines.md`) and follows its
shape. It was written on 2026-12-02, before any driver code. The same day
the v1 contract ([`v1-design.md`](v1-design.md), section 8) answered every
row, and the statuses now follow it: **Designed** (how the contract meets
the row), **Designed, pending** a named check or owner question, a
**Departure** (section 7), or "Not applicable, because …". Section 2 and
the "This projector" column were corrected the same day by the firmware
re-read (R08), which wins over R00 and R04 where they differ. Section 6
says how the statuses change once there is code.

**Amended on 2026-12-03.** The owner asked for a driver "fully AV compliant
to C4 best practices" (his reply 17) and replied to a numbered list of twenty
questions; [`v1-design.md`](v1-design.md) section 13.1 gives each reply and
matches it by number to the contract's questions. His replies answer Q1, Q2,
Q4 to Q7, Q9 to Q12 and Q20. Q3 (the laser at a power-on) got a reply that is a
reading and not an answer: he wrote that he did not understand the question
(reply 9); it was explained again in chat at 06:22 and put again in plain words
at 10:41 UTC, and he has not replied. Q8 (volume) and Q13 (picture presets) were
not on the list: reply 17 is read as yes to volume, and the confirmation was put
to him in chat at 10:08 UTC with no reply, and presets were decided without
asking (v1 section 13.2). Q14 to Q16 were put to him in chat the same day, in
part (Q14, and the Default Source and CEC question of Q16 (a), at 09:29 and
10:08 UTC; the look at which receiver output feeds the projector, Q16 (b), at
10:08), no reply; Q16 (c), Q17, Q18, Q19, the rest of Q16 (a) and (b) (Default
Source to HDMI 2, told to him as a plan only; the receiver's ARC or eARC
naming) and the final Q15 look at the committed icon sheet have not been asked
(Q20 was answered by his reply 4).
Four documents of that day ([`power-timing-design.md`](power-timing-design.md),
[`address-follow-design.md`](address-follow-design.md),
[`av-compliance-review.md`](av-compliance-review.md) and
[`icons-design.md`](icons-design.md)) each take part of it, and this file
now carries their verdicts: the checklist has 92 rows (A91 and A92 are new),
every status below is the one decided that day, D3 is narrowed, D4 and AF-D1
are new, and the totals are recomputed. Section 8 lists every row that
changed, with its old status and the reason; the rows themselves, as the
rule of section 6 says, carry the status in force. Nothing has been
installed on the house, and no
status here is "Meets" yet: that word waits for merged code and a spec, or a
hardware record (section 6).

**A second pass the same day** (the writers' open items and the completeness
critic's gaps) changed six things, all listed in section 8: the icon rows
(A57, A58) and departure D4 follow the owner's later decision that the icon
closely resembles the film prop; section 7 now records D2 and D4 as his
choices, with his words, which the contract records as departures from the
rule (he was not asked to call them exceptions); the receiver claim
behind the eARC output 4001 (A38) is marked assumed, and A31 says what
`driver.xml` holds today; the undocumented proxy command `PASSTHROUGH` is
marked assumed (A10, K4); the totals are counted from the rows' statuses, with
A13 and A29 under the audio gate (section 3.9); and the audio criteria ARA1 to
ARA4 are tied to the contract that defines them.

**A third pass the same day** matched the owner's replies to his numbered
list, which was recovered (v1 section 13.1), and changed three things here,
all listed in section 8: departure D2 now rests on his reply 4, "yes", to the
question whether the driver should ignore an `ON` in the first 30 s after a
controller restart while the projector is off, so v1's Q20 (keep or drop the
guard) is answered: keep (the words "not apparent to me why this is needed
though" were his reply 12, about refusing other AWOL lines, and are no longer
quoted for D2); the totals are counted from the rows' statuses, one reading
only; and his replies are cited by number.

**The settling pass of 2026-12-03 (afternoon)** changed two things here, both listed in section 8: the
icon rows (A57, A58) and departure D4 follow the owner's choice of the look at 13:05 EST (the projector
itself as a faceted figurine in its real grey, `icons-design.md` §9; Q15 answered; the film-prop
likeness of the first and second passes is withdrawn), and rows A3 and A76 record that the hardware
check H7 ran (v1 V68: the off is the standby with one OK on its dialog, and Wake-on-LAN wakes the unit
from every off). The totals do not change.

**Amended on 2026-12-04 for release 2.0** (the contract [`projector-driver-design.md`](projector-driver-design.md), issues #42, #43 and #40, and its
research notes 09 to 12 under [`research/`](research/09-projector-proxy.md)). The owner chose the `projector`
proxy, in a new package, `awol_ltv3500.c4z`, "AWOL Vision LTV-3500 Pro Projector (community)", with
Composer's IP tag and the driver's own Navigator, app and Halo pictures; 1.0's `awol_projector.c4z` stays on
`tv` and gets no further build. That changes twelve rows (A1, A11, A23, A33, A34, A46, A57, A58, A60, A84, A85,
A86), adds the departures D5 (the d-pad hold, A11) and D6 (the TV capability names under the `projector`
proxy, A23) in section 7, the checks B1 to B4 in section 5.2, and the totals of section 3.9. Section 9 lists
every change, with the old status. Release 1.0 runs on the house since 2026-12-03; no status here is "Meets"
yet, since the checks that would show it have not run.

**Amended on 2026-12-04 for 2.0 beta 2** (the contract's §10, E1 to E6; issues #47, #48 and #50). The house
cutover to `v2.0-beta.1` (Discussion #49) passed B1 and B3; B4 could not run, since the projector proxy's d-pad is
not reachable from a Navigator or a Halo, so D5 stays as written. Beta 2 changes rows A4 (the power state from an
`OFF` until it lands, #47), A15 (Composer's page-load `SET_DEFAULT_INPUT`, #48) and A58 (the icon redrawn, #50),
and records under A67 that a 1.0 device is named by its package and that no text depends on Director reporting
another device's address (#48). Section 10 lists them. No status, departure or total changes.

**Amended on 2026-12-05 for 2.0 beta 3** (the contract's §11, G1 to G4; issues #55 and #52). The house showed the
property values cut off at Composer's field (#55): beta 3 fits every read-only row to it, which rows A51 (status
texts short enough for Composer's column) and A67 (the same words everywhere; a 1.0 device now "1.0 device N")
record, and the manual gives the meaning of each short text (A55). For #55's held PJLink session (G1, G2), section
2's transport rules add the harmless read on a connection given up before its greeting or greeted with its line unsent, and the close with flush (v1 V5; [assumed] that the
projector reads it, not yet seen on the unit). Section 11 lists them. No status, departure or total changes.

**Amended on 2026-12-06 for 2.0 beta 5** ([`hdmi-audio-design.md`](hdmi-audio-design.md), issue #68; the owner's
decision). Beta 5 removes the three HDMI audio inputs (3000 to 3002), since an HDMI input carries the picture and
the sound in one connection, and lowers `audio_consumer_count` from 4 to 1, in an update in place. Control4's update
guide allows an update only to add connections, so this is a new departure, **D7**, the owner's, on rows A24 and
A78 (section 7). Rows A6, A31, A35 and A37 and the check K13 are amended in place; A37's requirement is read again,
since Snap One's TV example gives an HDMI input no audio input of its own. The totals move: A24 from pending and
A78 from Designed to Departure. Section 12 lists them.

**Amended on 2026-12-06 for 2.0 beta 6** ([`follow-enable-design.md`](follow-enable-design.md), issue #77; the
owner: "Turn it on, then ship"). Beta 6 switches automatic address finding and following on, on controller OS
3.4.3, which Round 1's probe checks on the house controller measured the same day (every check passed,
Discussion #80). Rows A40, A59 and A77 are amended in place; A76 moves from pending to Designed, since K16 passed; departure
AF-D1 is settled: K3b passed without `NetConnect`, so it stands, with K3g recorded beside it. Section 13 lists them.

Everything here is in our own words. Only the names of commands,
notifications, capabilities, properties and XML elements are taken from the
sources as they are spelled there.

## Contents

- [1. Sources and short names](#1-sources-and-short-names)
- [2. What the projector can and cannot do](#2-what-the-projector-can-and-cannot-do)
- [3. The checklist](#3-the-checklist)
- [4. Where the documentation is silent or contradicts itself](#4-where-the-documentation-is-silent-or-contradicts-itself)
- [5. Probes the checklist waits on](#5-probes-the-checklist-waits-on)
- [6. How to use this checklist](#6-how-to-use-this-checklist)
- [7. Departures](#7-departures)
- [8. What changed on 2026-12-03](#8-what-changed-on-2026-12-03)
- [9. What changed on 2026-12-04 (release 2.0)](#9-what-changed-on-2026-12-04-release-20)
- [10. What changed for 2.0 beta 2 (2026-12-04)](#10-what-changed-for-20-beta-2-2026-12-04)
- [11. What changed for 2.0 beta 3 (2026-12-05)](#11-what-changed-for-20-beta-3-2026-12-05)
- [12. What changed for 2.0 beta 5 (2026-12-06)](#12-what-changed-for-20-beta-5-2026-12-06)
- [13. What changed for 2.0 beta 6 (2026-12-06)](#13-what-changed-for-20-beta-6-2026-12-06)

## 1. Sources and short names

The local copies under `~/c4-tools/reference/` are Snap One's DriverWorks
SDK reference, cloned on 2026-10-22. They are for reading only and never
copied into this repository.

| Short name | Path or URL |
|---|---|
| PP | `~/c4-tools/reference/docs-driverworks-proxyprotocol/source/includes/`. Its own introduction now calls the combined guide deprecated in favour of one repository per proxy (`2_introduction/_1-INTRODUCTION.md`). Sub-folders: **TVC** `28_tv_proxy_commands/`, **TVN** `29_tv_protocol_notifications/`, **TVCAP** `30_tv_capabilities/`, **TVEV** `30.5_tv_proxy_events/`, **PJN** `17_projector_protocol_notifications/`, **PJC** `18_projector_proxy_commands/`, **BP** `116_proxy_and_protocol_best_practices/`, **DTC** `31.5_dynamic_transport_controls/`, **RXC** `19_receiver_capabilities/`, **NEW** `3_whats_new/` |
| PPTV, PPPJ | The per-proxy repositories <https://github.com/snap-one/docs-driverworks-proxyprotocol-tv> (909377f) and <https://github.com/snap-one/docs-driverworks-proxyprotocol-projector> (0d86019), both pushed 2026-11-30. Besides copyright, introduction and what's-new pages they hold only the TV and projector folders of PP (listed 2026-12-02); R05 diffed them against PP and found only wording changes. The best practices (BP) and dynamic transports (DTC) exist only in the combined, deprecated guide. |
| FUND | `~/c4-tools/reference/docs-driverworks-fundamentals/source/includes/` |
| API | `~/c4-tools/reference/docs-driverworks-api/source/includes/` |
| XML | `~/c4-tools/reference/docs-driverworks-xml/source/includes/` |
| SDK | Snap One's SDK repository, <https://github.com/snap-one/docs-driverworks> (read 2026-12-02): `driver_certification/`, `sddp/README.md`, `icon_templates/OS3/README.md`, `icon_templates/OS4/README.md`, `driver_development_training/` |
| CERT | "Connects with Control4 Certified Overview" (PDF, 2020), <https://github.com/snap-one/docs-driverworks/tree/master/driver_certification> |
| TPL | Snap One's template code, <https://github.com/snap-one/drivers-template-code-public> (read for patterns only; never copied) |
| COMMON | `~/c4-tools/drivers-common-public/` (Snap One's helper library; read for patterns only; never vendored) |
| C4-ROOM | <https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/room_connection_types.htm> (room end points and their defaults) |
| C4-POWER | <https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/editing_power_management_options.htm> (power management options in Edit Driver) |
| C4-DRVGUIDE | <https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/guidelines_for_creating_device.htm> (Control4's guidelines for device drivers, written for the Driver Wizard) |
| C4-SEARCH | <https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/using_the_search_tab.htm> (the Items pane's Search tab) |
| C4-NETTAB | <https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/using_the_network_tab.htm> (Connections ▸ Network ▸ IP Network) |
| HOUSE | The owner's Hue project, `~/projects/c4-hue-driver`: its `CLAUDE.md`, `docs/c4-lighting-guidelines.md`, `docs/icons-research.md`, `src/common/device.lua`, `src/hue_syncbox/driver.xml`. What it records was measured on the house controller (OS 3.4.2 and 3.4.3, Composer Pro 3.4.x). |
| R00 to R05 | This project's research notes: `docs/research/00-summary.md`, `01-vendor-docs.md`, `02-existing-drivers-teardown.md`, `03-pjlink-wol.md`, `04-platform-community.md`, `05-control4-side.md` |
| R08 | [`research/08-firmware-reread.md`](research/08-firmware-reread.md), the second read of the firmware (2026-12-02): what port 4660 really does, and PJLink's reply details. Where it differs from R00 or R04, R08 wins |
| v1 | [`v1-design.md`](v1-design.md), the v1 contract (#10): "v1 §8" is its section 8, "v1 V15" its decision V15, "v1 AC7" its acceptance criterion AC7. Its check names (H7, K12, G1 …) are those of its section 11.5, and its owner questions (Q1 …) those of its section 13. Its acceptance criteria are AC1 to AC10, PTA1 to PTA7, AFA1 to AFA6 and the audio criteria **ARA1 to ARA4**, all in its section 1.3 (V37): ARA1 one record per volume run or mute with ramps ended by their bounds, ARA2 `MUTE_CHANGED` only after a discrete mute written and read back equal, ARA3 mute and blank never interleaving, ARA4 the new 4660 frames' `no_reply` never marking the server mute. Its section numbers are cited here by number only: it was amended on 2026-12-03 (its precedence block says which text wins) |
| PT | [`power-timing-design.md`](power-timing-design.md) (2026-12-03): the owner's report delay, readiness, the input sequence and the timing row. Its decisions are PT1 to PT13, criteria PTA1 to PTA7, cases PE1 to PE28, truth rules TR1 to TR6, hardware checks PTH1 to PTH3, Composer checks PTK1 and PTK2, questions PTQ1 to PTQ5. Wins over AR section 6.3 for the delay |
| AF | [`address-follow-design.md`](address-follow-design.md) (2026-12-03): finding and following the address, the hub, the switch. Decisions AF1 to AF28, criteria AFA1 to AFA6, cases DS, FW, CT, MD, FM, checks K3 (strengthened), K8, K9, AFK1, AFH1, AFC1, questions AQ1 to AQ8 |
| AR | [`av-compliance-review.md`](av-compliance-review.md) (2026-12-03): the review this file's totals follow: departures, audio (volume and mute), the pass over what is built, the checks H30, H31 and K19 |
| IC | [`icons-design.md`](icons-design.md) (2026-12-03): the icon, its files, the Navigator question, decisions I1 to I11, check K17 |

The Control4 dealer pages were read on 2026-12-02. None of them is specific
to projectors, and none gives timings for display power or input changes.

Markers used in the rows:

- **REPORTED**: taken from a template, a third-party driver or a sibling
  note, not from Control4's documentation.
- **[assumed]**: an inference that a probe (section 5) or a hardware test
  must settle.
- WIRE, CODE, DOC: R00's marks for projector facts (seen on the unit, read in
  AWOL's firmware, AWOL's or Control4's documents).

## 2. What the projector can and cannot do

The facts every row's "This projector" column applies. Firmware build
20250506, the build the house unit runs. **Corrected on 2026-12-02 by the
firmware re-read (R08):** port 4660 reads nothing back (no status query is
reachable), its absolute volume and discrete mute are empty stubs, its
picture-preset frames have no handler, and nothing anywhere reads the
volume back. Where this table differs from R00 or R04, R08 wins. Nothing has
been sent to port 4660 on the unit yet.

| Need | What the LTV-3500 Pro offers | Mark, source |
|---|---|---|
| Power on | Wake-on-LAN only. PJLink `POWR 1` does nothing. The 4660 "power on" and "standby" frames inject an Android key (202) that nothing handles and send no reply: assumed to do nothing. IR discrete on is untested. | CODE, DOC; R00, R08 R1.3 |
| Power off | 4660 "Power_Off" sends Android's power key as a short press, configured as "go to sleep": a standby, and a toggle (pressed while asleep it wakes the projector); it acknowledges before the key acts. PJLink `POWR 0` replies, then shuts Android down fully; whether Wake-on-LAN wakes the projector from that is unknown. IR. | CODE; R04, R08 R1.4, R2.2 |
| Power state | Nothing reports it. PJLink `POWR ?` always answers 1 while PJLink runs, and port 4660 has no reachable query. Only whether a control port answers, plus UDP `%2LKUP=` at every network-up and `%2POWR=1` once per start of the PJLink app (never a `%2POWR=0`). | WIRE, CODE; R00, R08 R1.1, R2.2, R2.4 |
| Warm-up, cool-down | No state is reported on any channel. AWOL's own integration note gives about 90 s from power-on until the projector is controllable. Cool-down is undocumented. | DOC; R01 §3 |
| Inputs | HDMI 1 (in the stick compartment), HDMI 2 (eARC), HDMI 3, AV In (composite). PJLink `INPT 31`–`34` (a well-formed unknown pair answers OK and selects HDMI 1); 4660 has frames for the same four. USB media and the Android home screen have no PJLink input code. | DOC, CODE; R01, R04, R08 R1.2, R2.2 |
| Input read-back | PJLink `INPT ?` only: it answers `ERR3` whenever another Android app is on top. Port 4660 has no input query. PJLink's `INPT` answers OK before the switch, 4660's acknowledges before it. | CODE; R04, R08 R1.1, R2.2, R3.2 |
| Audio | 36 W stereo speakers, Bluetooth, eARC out on HDMI 2, optical S/PDIF out. | DOC; R01 §4 |
| Volume, mute | Steps only, and nothing reads the volume or the mute back on any channel. 4660: volume up and down as single key steps and a mute toggle key; its absolute volume and mute on/off are empty stubs with no reply. PJLink `SVOL` never replies, and `SVOL ?` turns the volume down; `AVMT 21/20` audio mute shares one stored value with the laser blank. | CODE; R08 R1.2, R1.5, R2.2, R2.3 |
| Navigation | Vendor PJLink command `%2RCNC 0`–`8`: up, down, left, right, OK, back, menu, settings, home; one key per connection, replying after the key was injected. The 4660 server has ten keys, including input, exit and a mute toggle, acknowledged while the key is still in flight. IR has the full remote. | CODE, DOC; R00, R04, R08 R1.2, R2.2 |
| Picture | `AVMT 11/10` turns the laser off and on (picture blank). `AVMT ?` answers the last value set over PJLink, kept across reboots, and `11` on a never-used unit while the picture is on, so no read shows the laser itself. No picture presets: the 4660 preset frames have no handler, and the one working picture-mode command always answers `k01n`. | CODE; R08 R1.2, R2.2, R2.3 |
| Identity | Maker, model, name and firmware over PJLink; the wired MAC, upper case, from a PJLink search (`%2SRCH` answered by `%2ACKN`, with no terminator, to port 4352), even when the projector is on Wi-Fi. Port 4660 has no identity query. | WIRE, CODE; R00, R08 R1.1, R2.4 |
| Not available anywhere | Error status, laser hours, input names, laser brightness, a volume or mute read-back, picture presets. | R00, R08 |
| Unsolicited reports | UDP 4352 datagrams to the address in the projector's "remote IP" setting (not an access list): `%2LKUP=` at every network-up, `%2POWR=1` once per start of the PJLink app, `%2INPT=3x` per input change, each from an ephemeral port. After PJLink is switched on in the menu, the input reports start only after the next reboot. | CODE, WIRE; R00, R08 R2.4 |
| Transport rules | PJLink on TCP 4352: one thread, one command per connection, no time-out (with or without a password); an idle open connection blocks every other client, and an abandoned connection costs the projector a socket. The 4660 server: one thread per connection, so a kept connection works; each read is matched whole, so two frames in one TCP segment, or one split over two, do nothing; a connection whose peer closes leaves its socket open on the projector (no command sent to it on the unit yet). Amended for 2.0 beta 3 ([`projector-driver-design.md`](projector-driver-design.md) §11, G1, #55; v1 V5): a PJLink connection the driver gives up on before its greeting carries the harmless `%1CLSS ?`, written before its greeting, so the projector's thread reads a line, answers and closes it whenever it reaches it, whatever the controller's Close does. A connection whose greeting ends the exchange with the driver's line unsent (a password the driver does not send there, a greeting that is not PJLink's, an address the binding has left) carries the same harmless read and nothing of the caller's (AF8, AF21). Every PJLink connection that carries a line is closed with flush, because `Close(false)` drops a write still queued and nothing can be written after a Close (SDK `14_lua_tcp_client/_2-Close.md`). That the projector reads a line written before its greeting is [assumed] from R08 R2.1 and holds in both fakes; it is not yet seen on the unit. | WIRE, CODE; R00, R08 R2.1, R3.1, R3.3 |
| Other paths | IR (NEC). No RS-232, no trigger. | DOC; R01 §1.4 |
| The house | A receiver switches the sources and feeds the projector's one used HDMI input; it owns audio and volume. The projector is the room's video end point, the receiver its video audio end point. The unit was showing HDMI 2 when it was read (`INPT ?` answered 32 every time, so 32 is HDMI 2 on this unit); the projector's HDMI 2 is the eARC port, and the Denon receiver feeds it. No PJLink password is set (the greeting was `PJLINK 0`). | CLAUDE.md "Environment"; WIRE, the project's read-only probe of the owner's unit, 2026-12-02, and his facts of 2026-12-03 |

## 3. The checklist

Columns: **Id** (never reused or renumbered); **Requirement** (our words);
**Source**; **Why it matters** (to an owner or a dealer); **This projector**
(how it applies, given section 2); **Status**.

### 3.1 Proxy contract: commands, notifications, power and input

| Id | Requirement | Source | Why it matters | This projector | Status |
|---|---|---|---|---|---|
| A1 | Declare exactly one display proxy, `tv` or `projector`, on proxy binding 5001, and keep it for the life of the driver. Director creates the proxy device and its internal bindings only when a device is added, so adding, removing or changing a proxy in an update corrupts the projects that take it. | FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`; XML `15_common_xml/_31-proxies.md`, `_32-proxy.md` | A wrong choice can only be fixed with a second driver and a re-install, which loses every binding and programming line. | The two proxies share almost all commands and notifications (PP TVC against PJC). Only `tv` has capability pages (TVCAP) and Snap One template support (R05 §1.2). AWOL's own driver uses `tv` (R02). What each looks like in Composer and Navigator is undocumented (P1). | **Designed, pending B2** (amended 2026-12-04, [`projector-driver-design.md`](projector-driver-design.md) O1, O2, F1): one proxy, `projector`, on binding 5001, in a new package, `awol_ltv3500.c4z`, from 2.0; 1.0's `awol_projector.c4z` keeps `tv` for the life of its devices and gets no further build, and a 1.0 device moves by the contract's cutover (§7), a new device, never by an update. The owner chose the `projector` proxy on 2026-12-04 (#42) without K12; the 2.0 beta's Composer read B2 checks the frame. Before: `tv`, pending K12 (v1 V2), which the owner had called fine on 2026-12-03 (his reply 13) unless the Composer check showed otherwise; AR section 4.6 answered his question how the proxies differ |
| A2 | Take proxy commands in `ReceivedFromProxy` on the proxy binding, and programming commands and Composer actions in `ExecuteCommand` (actions arrive as `LUA_ACTION` with the action's name). | API `25_proxy/_5-ReceivedFromProxy.md`; API `5_director_command/_1-ExecuteCommand.md` | Navigator, programming and Composer must reach the projector by one path, or their commands race each other. | One queue for all three sources is the first fix for the vendor driver's lost presses (R02). | **Designed**: proxy commands, programming commands and actions reach the same modules and one queue (v1 §4.7, §4.17) |
| A3 | Handle `ON` and `OFF`. The proxy pages say these exist so that the device's power state shows in Composer and in Navigator's device list; everything the device itself needs is the driver's job. | PP TVC `_26-OFF_.md`, `_27-ON_.md`; PP PJC `_26-OFF_.md`, `_27-ON_.md` (usage notes) | Room power-up and Room Off reach the display only through these two commands. | `ON`: Wake-on-LAN, wait for the control port, then apply the pending input. `OFF`: the remote-equivalent standby that Wake-on-LAN can undo, not PJLink `POWR 0`, unless the standby matrix shows a wake from it (H1, H2). | **Departure D2** (section 7) for an `ON` right after a Director start; otherwise designed (H7 ran on 2026-12-03, v1 V68): `ON` = Wake-on-LAN, readiness, then the input; `OFF` = the off path of v1 §6.6, the 4660 standby, confirmed with one OK on the projector's own power-off dialog so that it is off in about 6 s (v1 V8, V9, V68). D2 was confirmed by the owner on 2026-12-03 (his reply 4); an `ON` that an update interrupted is finished, which he also confirmed (replies 10 and 20: only a power-on resumes) (v1 V20, `edge-cases-control4.md` T3) |
| A4 | Send the `ON` and `OFF` notifications for the state the device is in, once the device has shown it; never echo a command as if it were done. Snap One's TV template retries power a few seconds apart and notifies only on confirmation (REPORTED, R05 summary and §4.3). | PP TVN `_8-OFF.md`, `_9-ON.md`; PP PJN `_8-OFF.md`, `_9-ON.md` | A device shown on while the screen stays dark is exactly the vendor driver's failure (CLAUDE.md, "The goal"). | `POWR ?` always answers on (R00), so confirmation is the control port answering; port 4660 has no reachable query (R08 R1.1). | **Departure D1** (section 7): `OFF` at confirmed silence, never at a receipt (v1 §6.5). `ON` (decided 2026-12-03, owner question Q1 answered by his reply 3): at the first contact plus the dealer's `Power On Delay (s)` for a Control4 `ON` that woke the projector, default 0; never earlier than the evidence, and cancelled, never sent late, when the evidence goes (PT1 to PT4, TR1 to TR3). Power State, `IS_ON` and Powered On never wait: that is the design's reading of his words, and whether he meant Powered On to wait too is Q14 (v1 §13), **open**: put to him in chat on 2026-12-03 (09:29 and 10:08 UTC), no reply. Amended for 2.0 beta 2 ([`projector-driver-design.md`](projector-driver-design.md) E1, #47): from an `OFF` until it lands the state reads only Turning Off and then Off, and a read that the projector is on during an off the driver is already running is evidence for that off, never an `ON`; an `OFF` that cancels a wake after Wake-on-LAN went out finishes through the normal off path once the projector can take the standby (its 4660 port open, which comes after the first answer), and is not reported as a change outside Control4 |
| A5 | Neither display proxy has a warming-up or cooling-down notification, only `ON` and `OFF`. The driver decides which moment counts as on (committed to waking, or picture up) and shows warm-up and cool-down on its own surfaces (A62 to A64). | PP TVN and PJN (complete lists; no such notification) | A projector takes tens of seconds to come up. The dealer needs "when it is ready" for programming; the owner needs to see the press was taken. | About 90 s until controllable (R01 §3); no channel reports either state (R00). Proposed states: Unreachable, Standby, Waking, On, Shutting down. R05 §12 question 2, when `ON` goes out, was answered on 2026-12-03: at the first contact plus the dealer's delay (PT2). | **Designed, pending PTK1, PTK2 (and PTH2 for the numbers)**: Waking, Starting and Turning Off on the Power State row, variable and conditional; Powered On at ready (v1 §3.5, §3.7–§3.9). The moment the proxy is told `ON` is the driver's, and for a Control4 `ON` the dealer's, through `Power On Delay (s)` (PT2): it ships only if PTK1 passes, and PTK1 has three outcomes (v1 V39): safe and the hold moves the chain, the property ships as built; safe but it moves nothing, the native `<power_delay>` and `<power_command_delay>` are declared if PTK2 shows they work, else the property ships documented as display-only; unsafe or not run, it is withheld and `Powered On Delay (s)` takes its place, delaying only the Powered On event, so the owner keeps a delay in the driver in every outcome. Whether the delay he asked for is this one at all is Q14, open. The delay rests on the owner's request and on the possible native `<power_delay>`, not on the dealer-selectable clause of PP BP `_1`, which is written for drivers that select other devices (power-timing section 9) |
| A6 | `SET_INPUT` names the input by its binding id (video 1000–1099, audio 3000–3099), may name an output, and from OS 3.4.2 carries the upstream device list (`PREV_DEV_LIST`). The driver keeps a fixed table from binding id to device input; the video id and the audio id of one port mean the same input. | PP TVC `_55 SETINPUT.md`; PP PJC `_54 SETINPUT.md`; PP NEW `_7-WHATSNEWIN342.md` | Every source pick in a room ends in this command; a wrong table shows the wrong source. | HDMI 1–3 and AV map to `INPT 31`–`34` (R01, R04). The page calls the parameter "Input Binding ID"; Snap One's template reads `INPUT` (REPORTED, R05 §1.3). Whether a path brings one `SET_INPUT` or two (audio and video) is unknown (P2). | **Designed, pending H23**: the fixed table of v1 §3.4; the video and audio ids of one port are one input (v1 §4.10). Code 32 is HDMI 2 on the unit (WIRE, 2026-12-03); H23 checks 31, 33 and 34. The command's key is read after upper-casing it and removing spaces and underscores, against `INPUT` and `INPUTBINDINGID`, and `PREV DEV LIST` and `Output Binding ID` are ignored (AR section 9, finding 5); K4 logs the raw key names. **Amended 2026-12-06 (#68, the owner's decision):** from 2.0 beta 5 only AV In has a video and an audio id (1003, 3003); the HDMI rows' old audio ids 3000 to 3002 are no longer connections and stay in the table as aliases, so a `SET_INPUT` naming one still selects that HDMI input ([`hdmi-audio-design.md`](hdmi-audio-design.md) §3) |
| A7 | Send `INPUT_CHANGED` with `INPUT` set to the input's binding id once the device reports that input. | PP TVN `_5-INPUTCHANGED.md`; PP PJN `_5-INPUTCHANGED_.md` | The room and programming learn the current input from it. | `INPT ?` answers `ERR3` while another app is on top (R04), and port 4660 has no input query (R08 R1.1), so PJLink's `INPT ?` is the only read-back; without it an input is accepted, not confirmed, and Last Action says so. | **Designed**: `INPUT_CHANGED` after a read-back only; none for an Android screen or an unconfirmed input (v1 §6.5). Inside a power-on it is held until after the `ON` it belongs to and dropped when the observed state leaves BOOTING and ON (TR4) |
| A8 | Do not lose a command that arrives while the device cannot take it: keep the wanted state and apply it when the device can, for a bounded time. Control4's guidance: a command sent while the device is unreachable fails unless the driver handles it. | FUND `23_command_handling_and_dropped_connections/_1-COMMANDHANDLINGANDDROPPEDCONNECTIONS.md` | Director sends `ON` and `SET_INPUT` together when a source is picked; an input dropped during boot leaves the room on the wrong input. | The owner's goal: every command lands the first time and the driver knows it did (CLAUDE.md). `SET_INPUT` during boot is applied when the port answers; `ON` during shut-down after it ends; a newer command replaces one not yet sent (R05 §4.2). After the time-out it says so (A75). | **Designed**: a desired state with deadlines; `SET_INPUT` during the boot applied at ready; `ON` during the off applied after it (v1 §6.1). The deadline now includes both delays and the longer input window of a power-on (PT6); a `SET_INPUT` that arrives during a running Control4 `ON` folds into it (PT12) |
| A9 | Control4 documents no reply to a proxy command (every page returns nothing) and no rule for one the device cannot carry out. Accept it, change nothing, send no notification that claims a change, and leave a trace (debug log, Last Action). | PP TVC and PJC (no return values); docs silent (section 4.1) | A no-op that says why is better than a faked state; the dealer learns why a button did nothing. | Channel, tuner, tone, loudness, `PIP`, `CLOSED_CAPTION`, `PULSE_ASPECT_RATIO`, `PVR`, the number keys and `EMIT_CODE`/`EMIT_MACRO` have no network counterpart on the projector (R00, R01 §4). | **Designed**: unsupported commands change nothing, are logged and leave a Last Action (v1 §4.16) |
| A10 | Accept any command name, including names the proxy pages leave out, and log unknown ones at debug level instead of failing. The display pages lack plain `UP`, `DOWN`, `LEFT`, `RIGHT`, `ENTER`, `MENU` and `STOP_VOL_UP`/`STOP_VOL_DOWN`, which other AV proxies and the room's navigation set use; the projector page also lacks several d-pad `START_`/`STOP_` forms that the TV page has. | PP TVC against PJC (compared 2026-12-02); PP `16_dvd_player_proxy_commands/` (`_63-UP.md`, `_8-ENTER.md`, `_16-MENU.md`) and `21_receiver_proxy_commands/_77-STOPVOLDOWN.md`; API `22_miscellaneous/_6-Exit_Navigation.md` | Navigators can send names no page lists; a driver that errors on them breaks buttons. | The projector's keys (section 2) cover the d-pad, `ENTER`, `BACK`, `MENU`, `HOME` and `SETTINGS`; `EXIT`, `HOME` and `SETTINGS` are known only from Snap One's template (REPORTED, R05 §1.3). | **Designed**: any name accepted; the plain d-pad names handled; unknown ones logged (v1 §4.16). `CONNECT_OUTPUT`, seen on an AV switch path and documented for no display, is logged only (`LOG_ONLY`) until K4 shows the real set (AR section 9, finding 6). **`PASSTHROUGH` (parameter `PASSTHROUGH_COMMAND`) is ASSUMED**: `proxy.lua` handles it (its `NAMED` list), but it is on no page of `28_tv_proxy_commands/` or `18_projector_proxy_commands/`; the only SDK hit under `~/c4-tools/reference/` for the word is `PASSTHROUGH_PROXY` in the universal minidrivers overview (FUND `21_universal_minidrivers/_1-OVERVIEW.md`), a different mechanism, and the template-code reading that put it in the table is REPORTED (R05 §1.3), where it belongs to mini-app inputs in passthrough mode, which v1 declares none of (A43), so nothing is expected to send it. K4 logs whether a `tv` device is ever sent it; until it is, the handler is a guess, and the contract (v1 §4.16) may drop it from `NAMED` |
| A11 | Navigation comes as a pulse (`UP`, `ENTER`, …) and as a held pair (`START_UP` … `STOP_UP`); a held key repeats until its stop. | PP TVC `_69-STARTDOWN.md` to `_97-STOPUP.md`; API `22_miscellaneous/_6-Exit_Navigation.md` | Holding an arrow should scroll a menu, not move one step. | `RCNC` injects one key per PJLink connection (R04), so a hold can only be a paced repeat of single keys, stopped by `STOP_*` or a time limit. | **Departure D5** (section 7; amended 2026-12-04, [`projector-driver-design.md`](projector-driver-design.md) L5): on the `projector` proxy a `START_<direction>` (and the `START_` of every other held key) is one press, never a repeating hold, because its pages document no `STOP_`; every `STOP_<direction>` received is logged, and the 2.0 beta's B4 shows whether the proxy sends one. Which keys work is still G1's. Before (1.0, on `tv`): held keys pressed once after each reply, until `STOP_` or 10 s (v1 §4.11) |
| A12 | Volume and mute commands carry the audio output's binding id; ramps come as `START_VOL_*`/`STOP_VOL_*`, steps as `PULSE_VOL_*`, a level as `SET_VOLUME_LEVEL`, mute as `MUTE_ON`/`MUTE_OFF`/`MUTE_TOGGLE`. Handle only what the capabilities claim (A26 to A29). | PP TVC `_13-MUTEOFF.md` to `_15-MUTETOGGLE.md`, `_44-PULSEVOLDOWN.md`, `_45-PULSEVOLUP.md`, `_60-SETVOLUMELEVEL_.md`, `_80-STARTVOLDOWN.md`, `_81-STARTVOLUP.md`; PP PJC `_13` to `_15`, `_44`, `_45`, `_59`, `_70` | Volume is a room's most used control; a half-working one is worse than none. | The house sends no volume to the projector: the receiver is the audio end point. Where the speakers are the room's audio, only steps remain: 4660's volume keys and its mute toggle key. PJLink `SVOL` never replies (and `SVOL ?` turns the volume down), PJLink's audio mute shares one stored value with the laser blank, and 4660's absolute volume and mute on/off are empty stubs (R08 R1.2, R2.2, R2.3). | **Designed, pending the audio gate** (H30, H31, K19, K13; decided 2026-12-03): volume steps (the 4660 keys, run in bounded runs) and mute (discrete `AVMT 21` and `20`, plus the 4660 toggle key) are built dormant (`AUDIO_FRAME` false) and declared only if the gate passes (AR section 5.6). Until it does, the build ships the fallback frame and D3 holds whole: volume and mute are refused with a trace in Last Action (v1 V15). Level, tone and balance commands are refused either way (steps only). Criteria ARA1, ARA3 and ARA4 of v1 §1.3 test the run record, the mute and blank sequencing and the 4660 `no_reply` rule |
| A13 | Send `MUTE_CHANGED` and `VOLUME_LEVEL_CHANGED` only from the device's own answer. The pages disagree on their parameter names and case (section 4.2). | PP TVN `_7-MUTECHANGED.md`, `_11-VOLUMELEVELCHANGED.md`; PP PJN `_7-MUTECHANGED.md`, `_11-VOLUMELEVELCHANGED.md` | The Navigator slider and mute icon follow these. | No channel reads the volume or the mute back (R08 R1.1, R1.5). Without a read-back, no `VOLUME_LEVEL_CHANGED` and no `MUTE_CHANGED`. | **Designed, pending the audio gate** (amended 2026-12-03): `VOLUME_LEVEL_CHANGED` never (no level exists, R08 R1.5); `MUTE_CHANGED` only after a discrete mute the driver wrote and read back equal, never after the toggle key and never for a mute made outside Control4 (criterion ARA2 of v1 §1.3, A91). With the fallback frame neither is sent (v1 AC7 as before). Never sending `VOLUME_LEVEL_CHANGED` meets this row: it asks that the notifications come only from the device's answer, not that a level be sent, so this row is counted with the gate, as its Status says, and not as a departure (section 3.9, "How A13 and A29 are counted") |
| A14 | Prefer discrete input selection to cycling; `PULSE_INPUT` and `TV_VIDEO` still exist and may arrive. | PP TVC `_41-PULSEINPUT.md`, `_100-TVVIDEO.md`; C4-DRVGUIDE (discrete selection over a toggle) | A cycling command lands on an input nobody can predict. | Inputs are discrete (`INPT`). A pulse can step through the declared inputs in order, or be refused with a trace (A9). | **Designed**: discrete inputs; `PULSE_INPUT`, `INPUT_TOGGLE` and `TV_VIDEO` refused with a trace (v1 §4.16) |
| A15 | `GET_DEFAULT_INPUT` arrives when the proxy starts, and `SET_DEFAULT_INPUT` names a default input; neither page says how to answer or what the device should do. | PP TVC `_7-GETDEFAULTINPUT.md`, `_54 SETDEFAULTINPUT.md`; PP PJC `_7-GETDEFAULTINPUT.md`, `_53 SETDEFAULTINPUT.md` | An unanswered request must not hold anything up. | The projector has a menu setting, Default Source (R01 §3). Writing it from Control4 would change the projector's own behaviour unasked (CLAUDE.md, "Control4 is the source of truth": report, offer, click-gated). | **Designed**: `GET_DEFAULT_INPUT` logged; `SET_DEFAULT_INPUT` refused; the projector's Default Source never written (v1 §4.16). Amended for 2.0 beta 2 ([`projector-driver-design.md`](projector-driver-design.md) E2, #48): Composer sends a `SET_DEFAULT_INPUT` with `BINDING_ID 0` each time it loads the device's page (HOUSE, the cutover of 2026-12-04); one that names no input (0, empty or no binding id) is logged at debug only, leaves Last Action alone and reads the Inputs row again (E5, as a `GET_DEFAULT_INPUT` does), and one that names an input is still refused |
| A16 | `DISCONNECT_OUTPUT` (an output id and the upstream list) tells a device that a path through one of its outputs ended. | PP TVC `_4-DISCONNECTOUTPUT.md`; PP PJC `_4-DISCONNECTOUTPUT.md` | Acting on it wrongly could cut a soundbar's eARC audio. | Relevant only to the audio outputs (A38); what Director sends a display is unknown (P2). | **Designed**: `DISCONNECT_OUTPUT` logged, no power change (v1 §4.16) |
| A17 | Channel, preset, search, tuning, tone and loudness commands and the matching notifications. | PP TVC (channel, preset, search, tune, bass, treble, balance and loudness pages); PP TVN `_1-AUDIOPARAMETERCHANGED.md` to `_4-CHANNELCHANGED.md`, `_6-LOUDNESSCHANGED.md`, `_10-TREBLELEVELCHANGED.md` | Declared, they put dead controls on Navigator (A24). | No tuner; no tone control over the network (R01 §4, R04). Logged if one arrives (A9). | Not applicable, because the projector has no tuner and exposes no tone controls |
| A18 | Changes made outside Control4 (the AWOL remote, the projector's own apps, its auto power-off, a power cut) do not move the room: Director ignores AV notifications it did not ask for and never runs its pathing backwards. Control4 wants source selection to stay in its UI, discourages a driver selecting rooms or sources by itself, and says that if one does, a dealer setting picks the room and the behaviour is never forced. | PP BP `_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md` | An owner who uses the AWOL remote sees the room out of step; a driver that "fixes" it by itself fights the dealer's programming. | The driver updates its own state and fires "outside Control4" events (A62) for dealer programming. A "room follows the projector" option is off by default and click-gated, and the room command it would need is undocumented (P7, R05 §4.4). | **Designed**: outside changes update the driver's own rows, variables and events (Turned On and Off Outside Control4, Input Changed); rooms never driven (v1 §1.4, §6.5) |
| A19 | Whether an `ON` or `OFF` notification sent for an unsolicited change still moves the device's power state in Composer and Navigator's device list is undocumented: the `ON`/`OFF` pages say those notifications drive that display, the best practice says unsolicited ones are ignored. | PP TVC `_27-ON_.md` usage note; PP BP `_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md` | Decides whether the device row tells the truth after the remote was used. | Settled on the house by P3. | **Designed, pending K5 and PTK1**: the proxy is told the truth after outside changes; K5 shows whether the device row follows, and PTK1 whether a late `ON` still counts and what a Room Off inside the hold does |
| A20 | Send notifications with `C4:SendToProxy` on the proxy binding. On a binding of 1000 or more the default is a notify; a notification without parameters still passes an empty table. | API `25_proxy/_6-SendToProxy.md` | A malformed notification is dropped without a word. | Generic. | **Designed**: `C4:SendToProxy(5001, …)` with parameter tables, empty when none (v1 §4.16) |
| A21 | Display proxies have no online/offline notification (light_v2 has `ONLINE_CHANGED`; the TV and projector lists have none). Reachability goes on the driver's own surfaces and the network binding's status (A51, A75). | PP TVN and PJN (complete lists) | The dealer must still see at a glance that the projector does not answer. | In standby the projector may not answer at all (H2), so standby and unreachable can look alike; the contract says how the driver tells them apart (for example, an off it ordered itself, then a Wake-on-LAN answer). | **Departure D1** (section 7): reachability on Status, Power State, `IS_ON`, Attention and the binding status |
| A22 | What Director sends, in which order and how far apart, when a source is picked, another source is picked, Room Off is pressed or Director restarts is undocumented; so is any time-out or retry on Director's side when a notification is missing. | PP BP `_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md` (pathing in outline only); R05 §4.1; section 4.1 | The queue must work whatever the order. `SET_INPUT` before `ON` is plausible: Snap One's template expects it (REPORTED, R05 §4.1). | P2 logs the sequences on the house; specs cover every order. | **Designed**: the queue works in any order; specs cover `ON` before and after `SET_INPUT`, and duplicates (v1 §11.3). K4 gains the case of a projector turned off outside Control4 while Director believes it on, then a source pick (see A92) |

### 3.2 Capabilities and what they change in Navigator and Composer

| Id | Requirement | Source | Why it matters | This projector | Status |
|---|---|---|---|---|---|
| A23 | Capabilities tell the proxy, and through it Composer and Navigator, what the device can do. Declare only what the driver can really do over its control channel; leave out anything unproven. The wording of that second sentence is the checklist's own, not Control4's: no Control4 capability page asks for a read-back (AR section 5.3). | FUND `12_capabilities/_1-CAPABILITIES.md`; XML `45_capabilities_xml/_1-INTRODUCTION.md` | Each claimed capability puts a control in front of the owner; if it does nothing, the system looks broken. | Most of the 4660 channel is unverified on the unit (R00), and the firmware re-read found that much of it does nothing (R08 R1.2); nothing that depends on it is claimed before a hardware test confirms it. | **Departure D6** (section 7; amended 2026-12-04, [`projector-driver-design.md`](projector-driver-design.md) F3): the projector package declares 1.0's fallback frame item for item under the TV capability names, since the `projector` proxy has no capability pages; ASSUMED accepted until the 2.0 beta's Composer read B2. Otherwise as designed: only what was measured, the fallback audio frame (all volume and mute flags False) by default, the audio frame only if the gate of A12 passes, and no `<transports>` (v1 §3.2; A33) |
| A24 | Display capabilities are static: no dynamic-capability notification is documented for `tv` or `projector`. On the house a changed `<capabilities>` loads only after a controller reboot from System Manager; answering Yes to "Restart Director?" is not enough. | PP TVN and PJN (no such notification); HOUSE `CLAUDE.md` "Environment"; HOUSE `docs/c4-lighting-guidelines.md` section 6 | Every correction costs the owner a reboot, done by hand. | Freeze the set at the first release with the proxy and the connections (R05 §2.6). The template's `CAPABILITIES_CHANGED` is undocumented (R05 §1.4) and not used. | **Departure D7** (amended 2026-12-06, #68, the owner's decision), once: 2.0 beta 5 lowers `audio_consumer_count` from 4 to 1 under the house's existing device, so its install costs one controller reboot from System Manager ([`hdmi-audio-design.md`](hdmi-audio-design.md) HA2, §7). Otherwise as before: **Designed, pending K13 and K19**: capabilities frozen before the first device, which means the first device of the real driver anywhere (a dev-loop scratch device and a beta included; a probe is another driver and does not count; no build of the real driver is installed before the settling pull request, so that no frame changes under a device and nothing needs a reboot: v1 V55, `edge-cases-control4.md` section 11); the audio frame and its fallback are both tested (K13 and K19 on both frames) and the frame is chosen at the hardware session, before the first install (v1 §3.2; AR section 5.6) |
| A25 | `has_discrete_input_select`: the device takes a named input directly. Control4's driver guidance prefers it to an input toggle. | PP TVCAP `_5-HASDISCRETEINPUTSELECT.md`; C4-DRVGUIDE | Without it, input changes fall back to toggling [assumed]. | True to the hardware: `INPT 31`–`34`. | **Designed**: `has_discrete_input_select` True (v1 §3.2) |
| A26 | `has_audio`: the display produces sound. A TV can then be a room's Video Audio End Point; by Composer's defaults a receiver in the room takes that role over a TV. | PP TVCAP `_1-HASAUDIO.md`; C4-ROOM | Wrongly False: rooms with no receiver lose volume. Wrongly True: audio routed to a silent device. | True to the hardware (speakers, R01 §4). In the house the receiver stays the end point, so nothing changes there. | **Designed, pending the audio gate** (decided 2026-12-03; owner question Q8 read as yes): `has_audio` True only if the gate of A12 passes; until then the fallback frame keeps it False and D3 holds whole (v1 V15). In a room with a receiver the receiver outranks the television by Composer's defaults (C4-ROOM), which K6 and K19 confirm for the house; soundbar, Speaker Point and amplifier rooms are the open risk K19 reads, with one dealer click and a step in the manual if the projector becomes the end point (AR section 5.6). A property cannot gate a capability, so none is offered |
| A27 | `has_discrete_volume_control`: a level can be set. Pair it with a level that can be read back (A13). | PP TVCAP `_9-HASDISCRETEVOLUMECONTROL.md` | The Navigator volume slider depends on it; without a read-back the slider lies. | No channel sets or reads a level: PJLink has steps only, with no reply, and 4660's absolute volume is a stub with no query (R08 R1.2, R1.5). | **Departure D3** (section 7, narrowed 2026-12-03 to this half): False under either audio frame: nothing sets or reads a level (R08 R1.5); the departure is forced by the projector |
| A28 | `has_up_down_volume_control`, `has_discrete_mute_control`, `has_toggle_mute_control`: the discrete mute flag has a TV capability page; the up/down volume and toggle mute flags have none (corrected 2026-12-03: the first text said discrete mute was missing too); all are in the XML guide's TV example and the receiver pages. | XML `15_common_xml/_33-capabilities.md` (TV example); PP TVCAP `_7-HASDISCRETEMUTECONTROL.md`; PP RXC `_19-HASUPDOWNVOLUMECONTROL.md`, `_11-HASDISCRETEMUTECONTROL.md`, `_15-HASTOGGLEMUTECONTROL.md` | They decide whether volume buttons and mute appear. | Only 4660's volume-step keys and its mute toggle key work (R08 R1.2); `SVOL` never replies, and `AVMT 21/20` shares its stored value with the laser blank (R08 R2.2, R2.3). That the TV proxy reads these names is [assumed] (P1). | **Designed, pending the audio gate** (decided 2026-12-03): under the audio frame `has_up_down_volume_control` True, `has_toggle_mute_control` True (`k01sU009`) and `has_discrete_mute_control` True (`AVMT 21` and `20`; False if K19 picks toggle only); under the fallback frame all three False and D3 holds whole (v1 V15; AR section 5.4). Whether the `tv` proxy reads the up/down and toggle names is undocumented: K19 |
| A29 | `throttled_vol_ms_rate`: how often the OS 3 volume slider sends while it is dragged (750 ms by default; below 200 ms is not recommended). Set it to what the device can absorb. | PP BP `_4-OS3NAVIGATORUIANDVOLUMECONTROL.md` | Too fast queues stale volume commands, and the volume keeps moving after the finger stops. | One PJLink connection per step (R00) is slow; the value comes from a measured round trip, and only if volume is offered. | **Designed, pending H30**: under the audio frame declared at the pace H30 measures from the acknowledgement of each step (never below 200 ms), or left undeclared if H30 cannot run (the 750 ms default stands); under the fallback frame not declared. What the OS 3 slider sends to a device that has steps only is K19's |
| A30 | Channel, tuner and tone capabilities (`has_discrete_channel_select`, `has_channel_up_down`, `requires_channel_after_input`, the bass, treble, balance and loudness flags in their discrete, up/down and toggle forms) are declared False. The TV page recommends `requires_channel_after_input` True, a tuner-TV recommendation; the XML guide's TV example sets it False. | PP TVCAP `_2-HASDISCRETEBALANCECONTROL.md`, `_3-HASDISCRETEBASSCONTROL.md`, `_4-HASDISCRETECHANNELSELECT.md`, `_6-HASDISCRETELOUDNESSCONTROL.md`, `_8-HASDISCRETETREBLECONTROL.md`, `_10-REQUIRESCHANNELAFTERINPUT.md`; XML `15_common_xml/_33-capabilities.md` | AWOL's driver claims channel select and channel-after-input (R02, defect 12): channel controls that do nothing. | No tuner and no tone controls over the network. | Not applicable, because the projector has no tuner or tone control: all False |
| A31 | The connection counts (`video_consumer_count`, `audio_consumer_count`, `video_provider_count`, `audio_provider_count`) equal the connections the driver declares. | PP RXC `_1-AUDIOCONSUMERCOUNT.md`, `_2-AUDIOPROVIDERCOUNT.md`, `_21-VIDEOCONSUMERCOUNT.md`, `_22-VIDEOPROVIDERCOUNT.md` (written for receivers); XML `15_common_xml/_33-capabilities.md` (TV example) | A mismatch is one more thing for pathing to get wrong [assumed]. AWOL's driver declares 5 video consumers for 4 inputs (R02, defect 12). | The counts follow the connections of section 3.3 (A36 to A38). | **Designed, pending K13**: the counts equal the declared connections: 4 video consumers, 4 audio consumers (pending K13), 2 audio providers (4000 optical, 4001 eARC), 0 video providers. Checked against `driver.xml` on 2026-12-03: it still counts 1 audio provider and declares no 4001 (its comment reads "PENDING K13"); the frame commit of v1 V59 makes the change, and until it lands this row describes the contract, not the file. **Amended 2026-12-06 (#68):** from 2.0 beta 5 the counts are 4 video consumers (1000 to 1003), **1 audio consumer** (3003), 2 audio providers (4000, 4001) and 0 video providers, equal to `driver.xml`'s connections; 1.0's package keeps its 4 audio consumers ([`hdmi-audio-design.md`](hdmi-audio-design.md) HA2) |
| A32 | `has_toad_input_select` and `has_feedback` appear in Snap One's examples but are defined nowhere; `has_feedback` is mentioned only in tuner text copied into the display pages. | XML `15_common_xml/_33-capabilities.md`; FUND `12_capabilities/_1-CAPABILITIES.md`; PP TVN `_5-INPUTCHANGED.md` usage note | An undefined flag can change behaviour nobody can predict. | Omit both, or `has_toad_input_select` False as the TV example does. | **Designed**: `has_toad_input_select` False, `has_feedback` not declared |
| A33 | Transport controls (OS 3.2.3 and later): `<transports>` in the capabilities lists what Navigator offers for the device (`supported`), its button bar and its media dashboard; `UPDATE_TRANSPORTS_*` notifications change the lists at run time without a capability change. | PP DTC `_1-INTRO.md` to `_6-Proxyvariabvles.md` | The buttons an owner sees on the device's screen in Navigator. | `DPAD` only once the navigation keys are verified (H3); no play or pause channel is known. That display proxies honour `<transports>` is [assumed] (P1). | **Designed, pending G1**: no `<transports>` (v1 V30); the projector package's first build declares none either (amended 2026-12-04, [`projector-driver-design.md`](projector-driver-design.md) F3), K12 did not run, and declaring them later would be a capabilities change, one controller reboot, and needs a check that the `projector` proxy honours them and G1 that the keys work |

What a wrong declaration costs. Every fix of a capability is a controller
reboot (A24); a proxy cannot be fixed at all (A1).

| Declaration | If wrongly True | If wrongly False |
|---|---|---|
| `has_discrete_input_select` | Discrete input commands that the device ignores. | Composer and pathing fall back to toggling [assumed]. |
| `has_audio` | Rooms without a receiver send video audio and volume to a silent device. | Rooms that rely on the projector's speakers have no volume. |
| Volume and mute flags | Dead slider or buttons. | No volume where the speakers are the room's audio. |
| Channel and tone flags | Dead channel and tone controls (AWOL's driver today, R02). | Nothing lost. |
| Connection counts | Pathing confusion [assumed]. | Pathing confusion [assumed]. |
| `<transports>` | Dead Navigator buttons; `UPDATE_TRANSPORTS_SUPPORTED` can hide them until the reboot (PP DTC `_5-Proxyinterface.md`). | Missing buttons. |

### 3.3 Connections

| Id | Requirement | Source | Why it matters | This projector | Status |
|---|---|---|---|---|---|
| A34 | The proxy connection: id 5001, type 2, class `TV`, not a consumer. | FUND `11_connections/_6-PROXYBINDINGSINGLE.md`; XML `15_common_xml/_34-connections.md` | Fixed with the proxy (A1). | For the `projector` proxy the class is undocumented; a community projector driver uses `TV` (REPORTED, R05 §2.2). | **Designed, pending B2**: 5001, type 2, class `TV` (v1 §3.3), kept under the `projector` proxy (amended 2026-12-04, [`projector-driver-design.md`](projector-driver-design.md) F2), as Control4's certified Epson projector drivers declare it (REPORTED, [`research/12-navigator-halo-icons.md`](research/12-navigator-halo-icons.md) §6) and one community projector-proxy driver does (REPORTED, [`research/09-projector-proxy.md`](research/09-projector-proxy.md) §1.5); the 2.0 beta's Composer read B2 checks it |
| A35 | Binding ids stay in their documented ranges: control 1–999, video in 1000–1099, video out 2000–2999, audio in 3000–3099, audio out 4000–4999, proxy 5000–5999, network 6000–6999, room 7000–7999 (a power manager range 8000–8999 is listed and never explained). Types: 1 control, 2 proxy, 3 audio/video, 4 network, 5 video, 6 audio, 7 room. | FUND `11_connections/_1-OVERVIEW.md`; PP TVC `_55 SETINPUT.md` usage note | Director infers what a binding is from its range. | Inputs above x099 fire no events, variables or conditionals for TV and receiver proxies (REPORTED, a comment in Snap One's minidriver sample, R05 §2.2), so the real inputs use 1000–1003 and 3000–3003. | **Designed**: ids in their ranges; the real inputs 1000–1003 and 3000–3003 (v1 §3.3). **Amended 2026-12-06 (#68):** from 2.0 beta 5 the real inputs are 1000–1003 and 3003; 3000–3002 are removed and live on only as `SET_INPUT` aliases ([`hdmi-audio-design.md`](hdmi-audio-design.md)) |
| A36 | One video input per physical input, named as the device names it, with the class of its signal (`HDMI`, `COMPOSITE`), consumer True, tied to the proxy with `proxybindingid`. Control4's guidance asks for every connection option so that every input can be selected. | FUND `11_connections/_1-OVERVIEW.md`; XML `15_common_xml/_34-connections.md` (TV example); C4-DRVGUIDE | The dealer binds sources to inputs; a missing input cannot be used, a misnamed one gets bound wrong. | HDMI 1, HDMI 2 (eARC), HDMI 3, AV In (R01 §1.4, §4). USB media and the Android home are not inputs (A43). In the house only one HDMI input is bound, from the receiver. | **Designed**: HDMI 1–3 and AV In, classes `HDMI` and `COMPOSITE` (v1 §3.3) |
| A37 | An audio input for each input that carries sound, named like its video input, so that a source's audio can reach the display's speakers or outputs. **Read again 2026-12-06 (#68):** an audio input for each input whose sound arrives on a connection of its own; an HDMI input carries its sound in the same connection and takes none, as the TV example cited here shows. | XML `15_common_xml/_34-connections.md` (the TV example pairs "Video1 (Composite)" as 1005 and 3005); Snap One's template pairs inputs by name (REPORTED, R05 §2.2) | Without them the projector cannot be a source's audio end point. | HDMI 1–3 (class `HDMI`) and AV In (class `STEREO`). Video and audio ids of one port map to one device input (A6). | **Designed, pending K13**: audio inputs 3000–3003 paired by name with 1000–1003, included by default (v1 V29); they stay only if K13 shows Composer accepts and routes them on both audio frames, and the HDMI-class ones (3000 to 3002) are the ones to prove, since a connection can never be removed. No Control4 page shows an HDMI input paired with an audio input (AR section 4.4). **Amended 2026-12-06 (#68, the owner's decision):** the HDMI-class inputs 3000 to 3002 are removed in 2.0 beta 5, by an update (departure D7 on A78), without K13; AV In's 3003 (`STEREO`) stays, still pending K13 for its routing. That a connection can never be removed holds for every update but that one ([`hdmi-audio-design.md`](hdmi-audio-design.md) §4, §6) |
| A38 | Audio outputs start at 4000; if the first is not 4000 the proxy's events misbehave. | PP TVEV `_0-HEADER.md` | eARC and optical out are how a soundbar or receiver gets the projector's sound. | HDMI 2 (eARC) and optical S/PDIF out (R01 §1.4). Class `HDMI` for eARC [assumed]; `DIGITAL_OPTICAL` for optical, as in the TV example. The house's receiver feeds HDMI 2, the eARC port (the owner's fact of 2026-12-03, and the projector side is DOC, R01); **that the projector's own audio can therefore return to the receiver is ASSUMED**: the owner gave only the receiver's model number, and nothing sourced says whether that model takes ARC or eARC at all, which of its HDMI outputs is the ARC-capable one, or whether the output feeding the projector is that one. **K20** reads it before the settling pull request (the Windows session reads the Denon driver's model string and connections in Composer; the owner reads the receiver's menu once for the output set for ARC or eARC, changing nothing) and H30 gains a sound-return step, so a wrong guess is caught before the first install and a 4001 that cannot work is dropped then, since a connection can never be removed afterwards (v1 V53). Two further points are assumed from general knowledge, not checked in the SDK or in any Denon document: that standard ARC is negotiated over CEC (the owner's rule is that nothing relies on CEC, so the return may not come up with CEC off) and that the AVR-X2600H may be ARC only; K20 and H30 record whether the sound returns with CEC off and whether the receiver names eARC or ARC, and a return that works only with CEC on is a finding for the owner, not something the session enables. The outputs also describe the hardware for other installs (CLAUDE.md, "the driver is for every configuration"). | **Designed, pending K13**: the first audio output is 4000 (optical); the eARC output 4001 is **declared now**, class `HDMI` assumed until K13 settles it, because adding it after the first install would move `audio_provider_count` from 1 to 2 and cost a controller reboot (AR sections 3 and 4.4; the earlier text, that it can be added later at no cost, was wrong) (v1 V29, V53). Declaring it is the cheaper error whichever way the assumed return path turns out: an output nobody binds does nothing (though it can never be removed), while a missing one costs a reboot |
| A39 | A room connection with id 7000 (type 7, a provider) and the class `VIDEO_SELECTION`, plus `AUDIO_SELECTION` and `AUDIO_VOLUME` when the display has audio. Composer's auto-binding of TV and receiver drivers into the room works only with id 7000. | PP BP `_2-AUTOBINDINGSANDTVDRIVERS.md`; XML `15_common_xml/_34-connections.md` | Without it the dealer cannot make the projector the room's video end point the usual way. | AWOL's driver declares 7000 with all three classes (R02). | **Designed**: 7000 with `VIDEO_SELECTION`, `AUDIO_SELECTION` and `AUDIO_VOLUME` (v1 §3.3), the same three under both audio frames, since the classes can never be added later; no Control4 page conditions them on `has_audio`, and K13 confirms nothing breaks with `has_audio` False (AR section 9, finding 3) |
| A40 | A network connection: type 4, consumer, class `TCP` with a ports block, addressed by the dealer on Connections ▸ Network. One connection may list several ports and a UDP port. Director's port options: auto connect, monitor, keep connection, keep-alive, delimiter, suppress connection events. | FUND `11_connections/_1-OVERVIEW.md`; API `32_serial_network_device/_29-SampleTCPConnection.md`; XML `15_common_xml/_34-connections.md` (TCP 20060, TCP 80 and UDP 9 on one connection); C4-NETTAB | The Network tab is where a dealer expects to type the projector's address. | PJLink serves one command per connection on one thread; a Director-held socket on 4352 is the vendor driver's main defect (R00, R02). So auto connect, monitor and keep connection are off and the driver opens and closes per command (P4). 4660 can be a second port. | **Designed, pending K1, K14**: 6001, TCP 4352 and 4660, every port flag False; the driver opens and closes its own connections with `C4:CreateTCPClient` (v1 V4). The same rule is why the driver calls no `NetConnect` after `SetBindingAddress` (departure AF-D1, section 7). **2.0 beta 6** ([`follow-enable-design.md`](follow-enable-design.md) §7, #77): 6001 keeps every port flag False and its events suppressed while the driver now writes the address itself; AF-D1 stands, settled by Round 1 on OS 3.4.3 (2026-12-06, Discussion #80): K3b passed without `NetConnect` (the Network page showed every written address and `GetDeviceMAC` read the new host's MAC from the first read at 0.0 s, on both probe shapes), and K3g (a one-shot `NetConnect` read `ONLINE` 7 ms later) is recorded beside it, not needed (that file's §4.1) |
| A41 | Suppress connection events, so that Director does not fire its device online and offline events, which make rooms clear their media cache; `NetConnect` suppresses them by default. | API `7_event/_8-SupressingSystemEvents.md`; API `32_serial_network_device/_23-NetConnect.md` | A device that opens and closes connections all day would otherwise churn every room's media. | Per-command connections make this essential. | **Designed**: `suppress_connection_events` True (v1 §3.3) |
| A42 | An IR control binding (class `IR_OUT`, consumer) is optional and can come in any later release, since connections may be added (A78). | XML `15_common_xml/_34-connections.md` (TV example, id 2); API `11_ir/` | IR is how dealers reach keys the network cannot send. | NEC IR is the projector's only other path; no RS-232, no trigger (R01 §1.4). | **Designed**: no IR in v1; an IR connection can be added later. The owner (2026-12-03, his reply 8): the goal is never to use IR; the only emitter near the projector is on a satellite EA3 controller; if Wake-on-LAN proves unable to wake the projector (H7) it is decided then, and a connection that changes no count can be added without a reboot |
| A43 | Universal minidriver inputs (class `RF_MINI_APP`, from 3101) let Control4's app drivers (Netflix and the like) appear for a TV and launch on it. Snap One's guide has drivers paste its switcher code, and each device type needs a launch key registered with Snap One. | FUND `21_universal_minidrivers/_1-OVERVIEW.md` | The only Control4-native way to show the projector's built-in apps on Navigator. | This project may not copy Snap One code (CLAUDE.md "Licensing"), so it would be our own code; no verified app-launch channel exists (R04); the ids lie outside the documented audio input range (section 4.2). The inputs can be added later. | **Designed**: no mini-app inputs in v1 (later, by R05 §5.4) |
| A44 | Non-binding connections, the on-screen binding (7500) and favoured or blocked connection classes. | FUND `11_connections/_4-NONBINDINGCONNECTION.md`, `_8-FAVOREDBLOCKEDCLASSES.md`; R05 §2.2 (on-screen binding) | They model media over IP, the legacy on-screen Navigator and multi-zone receivers. | None of these is a projector. | Not applicable, because the projector is none of those devices |

### 3.4 Composer surface

| Id | Requirement | Source | Why it matters | This projector | Status |
|---|---|---|---|---|---|
| A45 | Fill the header: `<name>`, `<manufacturer>`, `<model>`, `<creator>`, `<copyright>`, `<created>`, `<modified>`, `<version>`. Composer's Search tab shows manufacturer, model and where the driver lives; dealers filter by device type and manufacturer, and choose Local, Online or Certified Only. | XML `15_common_xml/_20-manufacturer.md`, `_20.1-name.md`, `_20.2-model.md`, `_15-creator.md`, `_10-copyright.md`, `_21.1-created.md`, `_24-modified.md`, `_25-version.md`; C4-SEARCH | Dealers find a driver by brand or model; a generic identity hides it (AWOL's driver: model `AWOL`, R02 defect 4). | Manufacturer AWOL Vision, model LTV-3500 Pro; the copyright line carries the owner and the non-affiliation note (NOTICE). PJLink is named as a protocol only (CLAUDE.md "Licensing"). Never under Certified Only (A90). | **Designed**: the header of the scaffold (`scaffold-design.md` §2.1); PJLink named as a protocol only (v1 §3.1) |
| A46 | The proxy's `name` attribute is the device's default name in Composer and on Navigators. | FUND `19_driver_icon_management/_1-DRIVERICONMANAGEMENT.md`; XML `15_common_xml/_32-proxy.md` (which calls it the model name, section 4.2) | It is what the owner reads on every screen until the dealer renames the device. | Short and plain; the contract picks it. | **Designed, pending B3**: the proxy's name "AWOL LTV-3500 Pro", short and unlike the stock driver's "AWOL Projector" (v1 §3.1), unchanged in the projector package (amended 2026-12-04, [`projector-driver-design.md`](projector-driver-design.md) F1); while a 1.0 device and the new one both exist, the cutover names the new device "(new)" and gives it the name at C8, and the owner's look at a Navigator, the app and a Halo is B3 |
| A47 | `composer_categories` Audio/Video, `controlmethod` IP, `driver` DriverWorks; `control` is `av_gen` or `lua_gen`. The XML guide says AV devices typically use `av_gen`; Snap One's own DriverWorks receiver example and the house's AV driver use `lua_gen`. | XML `15_common_xml/_100-composercatagories.md`, `_29-controlmethod.md`, `_30-driver.md`, `_28-control.md`; FUND `19_driver_icon_management/_1-DRIVERICONMANAGEMENT.md` (receiver example); HOUSE `src/hue_syncbox/driver.xml` | Where the driver sits in Composer's lists. | AWOL's driver uses `av_gen` (R02). Frozen at release [assumed: the docs do not say whether `control` may change in an update]. | **Designed**: `lua_gen`, `IP`, `DriverWorks`, `Audio/Video`, frozen (v1 §3.1) |
| A48 | Information rows are read-only; editable rows carry a tooltip and may carry a description. Driver Version is Snap One's own example of a read-only row. | XML `20_properties/_10-property.md`, `_25-readonly.md`, `_30-tooltip.md`; FUND `15_composerpro_interface_into_the_sdk/_1-PROPERTIES.md` | An editable status row invites the dealer to type into it (AWOL's driver, R02 defect 17). | The house set first (Driver Version, Debug Mode, Status, Online, Last Action; HOUSE, R05 §7), then the projector's identity (model, firmware, learned MAC) and the settings. | **Designed**: read-only rows read-only; the three editable rows with tooltips (v1 §3.5) |
| A49 | Driver Version shows the build. When the controller's OS is older than the driver needs, Snap One's own library writes the reason into Driver Version and hides the other rows. | XML `20_properties/_10-property.md`; COMMON `global/msp.lua` (pattern only) | The first thing support asks for, and where a dealer looks when nothing works. | The house prints `<build>` or `<build>-dev` (CLAUDE.md "Deploy"); the OS check of A83 reports there. | **Designed**: Driver Version; the OS check writes there (v1 V3) |
| A50 | A logging switch. Control4 prescribes none for Composer. Snap One's examples use a Log Level list (0 Fatal to 5 Trace, default 2 Warning) in one guide and another level order in another (section 4.2); Snap One's own library uses Debug Mode Off/On that turns itself off after 10 hours. | FUND `15_composerpro_interface_into_the_sdk/_1-PROPERTIES.md` (Log Level example); API `13_log/_1-Debuglog.md`; COMMON `global/msp.lua` | Debug output left on fills the controller's logs and costs Director time. | House convention: Debug Mode Off/On, Off by default, turning itself off after 8 hours with a Last Action that says so (HOUSE `src/common/device.lua`). AWOL's driver has a Debug Level and a four-way Debug Mode (R02). | **Designed**: Debug Mode Off/On, back to Off after 8 hours (v1 V28) |
| A51 | Status texts say what is wrong and what to do, short enough for Composer's column. The network state also goes to the binding with `C4:SetBindingStatus`; Composer's Network Tools otherwise shows a connection that is not held open as offline. | API `32_serial_network_device/_17-SetBindingStatus.md`; XML `20_properties/_25-readonly.md`; HOUSE `docs/c4-lighting-guidelines.md` L73, L88 | The dealer's first diagnosis happens on the Properties tab and in Network Tools. | Standby, waking, on, unreachable, password needed, another device at this address, PJLink switched off in the menu (R00; CLAUDE.md "Scope"). | **Designed, pending K2**: the Status texts of v1 §10.1; `SetBindingStatus(6001)` for Network Tools. Amended for 2.0 beta 3 ([`projector-driver-design.md`](projector-driver-design.md) G3, #55): every read-only row fits Composer's field, measured on the house's screenshot of 2026-12-04 (65 characters, `texts_reasons.WIDTH`, and a width of 3200 in an Arial-metric table, `texts_reasons.FIELD`, which a row heavy in capitals reaches first; checked by `tests/spec/row_width_spec.lua` with every variable part at its longest, free-form names also in wide capitals); the manual's tables give the meaning of each short text |
| A52 | A password property shows asterisks but is not protected: anyone who can print the driver's properties can read it. Control4 advises encrypting a driver that uses one. | FUND `15_composerpro_interface_into_the_sdk/_1-PROPERTIES.md` (password note); XML `20_properties/_20-type.md` | A dealer may think the field is safe. | PJLink can have a password (none on the house unit, R00). Releases are public and unencrypted, so the contract either keeps it with `C4:PersistSetValue(…, true)` (encrypted at rest, API `26.5_persistence/_4-PersistSetValue.md`) or says plainly that it is visible; MD5 for PJLink is checked at run time (P6). | **Designed, pending K15**: the manual says the password property is visible to anyone who prints the properties; never logged; MD5 through `C4:Hash` or the driver's own MD5 (v1 V22) |
| A53 | Property mechanics: the driver's own `C4:UpdateProperty` does not call `OnPropertyChanged`; `C4:SetPropertyAttribs` hides a row; a ranged float can arrive with a decimal comma under some locales. | API `24_properties/_3-OnPropertyChanged.md`, `_4-SetPropertyAttribs.md`, `_5-UpdateProperty.md`; FUND `15_composerpro_interface_into_the_sdk/_1-PROPERTIES.md` (ranged float note) | Settings that silently do not apply, or apply twice. | Times in whole seconds, never floats. | **Designed**: whole seconds and milliseconds as integers; the driver's own `UpdateProperty` never relied on to call `OnPropertyChanged` |
| A54 | Actions are for installation and set-up, not daily use. If any action has a `sort_order`, all need one, each unique, or the order is lost (a repeated number hides the second action). | FUND `15_composerpro_interface_into_the_sdk/_6-ACTIONS.md`; XML `30_actions/_45-sortorder.md` | Daily controls belong where owners and programming reach them. | Set-up actions: test the connection, find the projector (PJLink search), learn the MAC, check the projector's settings (R05 §4.5). Blanking the picture is a command (A65), not an action. | **Designed**: five set-up actions, all with `sort_order`: Test Connection (0), Find Projector (1), Use This Address (2, new 2026-12-03), Use This Projector (3) and Use Previous Projector (4) (v1 §3.6; AF14) |
| A55 | The Documentation tab: a `.c4z` ships its documentation under `www/` and points `<documentation file=…>` at it (RTF, or HTML; Snap One's Markdown route needs its React bundle). Control4 prescribes no sections. Its update guidance suggests a changelog, and the certification overview credits better documentation with faster installs. | FUND `26_markdown_driver_documentation/_0-Header.md`; XML `15_common_xml/_70-documentation.md`; FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`; CERT; TPL `jumpstart_files/FileBlanks/www/documentation.md` (placeholder text only) | It is the dealer's manual; nothing else explains the projector's own menu settings. | The house renders its own HTML and appends `CHANGELOG.md` (CLAUDE.md "A changelog"); never Snap One's bundle. Sections for the contract: what it does; projector set-up (PJLink switch, Wake-on-LAN, wired Ethernet, an address reservation); Composer steps; wiring examples (direct, behind a receiver); replacing AWOL's driver (A86); limits; properties, events, commands; troubleshooting; changelog. | **Designed**: the Documentation tab of v1 §10.5 (`src/awol_ltv3500/www/documentation.html`), with the changelog appended by `tools/build.sh`. It is rewritten once for the four contracts of 2026-12-03: the five places that lag the owner's answers, the two delay properties and a Sequencing paragraph (marked pending PTK1 and PTK2), the Default Source set-up step, the address sections and limits, a line on houses with more than one projector, the reason for the 30 s start-up guard in plain words, and, only if audio ships, the soundbar step (AR section 9, findings 1 and 2) |
| A56 | The Lua tab: `print` goes to the Lua Output window, not necessarily in order, and is lost when the dealer selects another device; use the Director log (`C4:DebugLog`, `C4:ErrorLog`) when order or a record matters. | API `9_helper/_14-print.md`; FUND `15_composerpro_interface_into_the_sdk/_7-LUA.md`; API `13_log/_1-Debuglog.md`, `_2-Errorlog.md`; SDK `driver_development_training/Fast Prototyping and Debugging with Composer.md` | Support asks for the Lua output; a flood makes it useless. | Debug lines only while Debug Mode is on; errors always reach the log. The Lua command window is in `--dev` builds only (CLAUDE.md "Commands"). | **Designed**: debug lines only with Debug Mode on; errors always |
| A57 | Icons: a 16×16 small and a 32×32 large icon at 96 DPI, shipped in the `.c4z` under `www/` with `image_source="c4z"`. A proxy's own `small_image`/`large_image` override the header's for the device; without any, the proxy's default icon shows. | FUND `19_driver_icon_management/_1-DRIVERICONMANAGEMENT.md`; XML `15_common_xml/_26-small.md`, `_27-large.md` | The icon is how a dealer spots the device in the tree and the List View. | AWOL's driver ships the generic icon (R02 defect 4). HOUSE `docs/icons-research.md` records what Composer really shows for each declaration. | **Designed, with departure D4** (the look only; owner question Q11 answered 2026-12-03): the device's own icon, the 16 and 32 px pair `awol_ltv3500_16.png` and `awol_ltv3500_32.png`, declared in the header and on proxy 5001 in the first build of the real driver that creates a device anywhere, placeholder art allowed (I1 to I3; v1 V32 amended); the art may change by an update afterwards; **Q15 is answered** (the owner chose round 2 of the renders at 13:05 EST on 2026-12-03, "go with round 2 icons", `icons-design.md` §7.1), so the art is the projector itself as a faceted figurine in its real grey; K17 shows what Composer's tree, List View and Items pane draw. Only `awol_probe_icons` declares the pair among the probes: the two K12 probes are K17's control. **Amended 2026-12-04** ([`projector-driver-design.md`](projector-driver-design.md) P6): the same pair is declared in the projector package's first build, before its first device anywhere, since a device's tree icon is fixed when it is created; K17 did not run, and the 2.0 beta's B2 and B3 read what Composer and the Navigators draw |
| A58 | Icon artwork: simplified vector art of the device's recognisable shape and colour, not a photo, with no added text or logo beyond what is on the device. Drivers that declare Navigator icons (`display_icons`) ship 70, 90, 300, 512 and 1024 px; OS 4 (X4) wants one 1024 px vector SVG on a solid background. | SDK `icon_templates/OS3/README.md`; SDK `icon_templates/OS4/README.md` | Icons in Control4's style look native. | The projector itself, an ultra-short-throw projector in its real grey, rendered as a faceted low-poly figurine from numbers, nothing traced or sampled from a picture (IC I1, I7; the owner's choice of 2026-12-03, 13:05 EST, after four rounds, `icons-design.md` §7.1). The images carry no title, lettering or logo of anyone (IC R11; the earlier question whether AWOL's logo appears is closed by that). Whether a display proxy uses `display_icons` is [assumed] (P1), and K17 checks it. | **Designed, with departure D4 (narrowed to the style)**: a render of the projector itself, a faceted figurine in its real grey (icons-design §9): the device's own recognisable shape and colours, simplified into facets, centred with a soft shadow, rendered from numbers and not a photo, with no text or logo (I6, I7; the art brief is `icons-design.md` section 7). **Amended 2026-12-04** ([`projector-driver-design.md`](projector-driver-design.md) F4, N1 to N5): the Navigator set (70, 90, 300, 512 and 1024 px), each size a native render in Snap One's template box with a soft contact shadow, is declared with `navigator_display_option` and `display_icons` on binding 5001 in the projector package's first build, where a new driver's capabilities cost no reboot; the element is documented for the UI Button proxy and Snap One's icon guide asks every driver that uses `display_icons` for these sizes ([`research/12-navigator-halo-icons.md`](research/12-navigator-halo-icons.md) §7); whether the Navigators, the app and the Halo draw it is the owner's look, B3. Before 2.0 the set was designed and tested but not shipped, until K17. No OS 4 vector (I4, I5). Amended for 2.0 beta 2 ([`projector-driver-design.md`](projector-driver-design.md) E6, #50): every size redrawn, the 16 and 32 px pair and the five Navigator sizes, as a crisp, symmetric low-poly drawing of the LTV-3500 Pro in two tones of dark grey, each size native in the template box of N1 to N4, with R8 contrast on light and dark backgrounds; the file names and the `display_icons` declaration are unchanged, so it is an update with no reboot, and the owner sees the sheets first (N5) |
| A59 | The address: without SDDP, the dealer enters the projector's address on Connections ▸ Network ▸ IP Network, where every line should show one. | C4-NETTAB; API `32_serial_network_device/_2-GetBindingAddress.md`, `_28-OnNetworkBindingChanged.md` | A device without an address does nothing. | The PJLink search (R00) is the discovery, and since the owner's answer of 2026-12-03 ("make it follow IP address if it changes") the driver may write the binding itself, after identity checks, with the dealer's typed address always winning (AF1 to AF14). The earlier rule that it never moves the binding by itself was this project's research rule (CLAUDE.md "Edge cases before automation", `edge-cases-projector.md` A1), which that answer replaced; the edge-case research behind the guards is in `address-follow-design.md` section 4. | **Built, pending Round 3** (2.0 beta 6, 2026-12-06, [`follow-enable-design.md`](follow-enable-design.md) §7, #77): finding and following are on; the controller's side was measured on OS 3.4.3 by Round 1 on 2026-12-06, every check passed (K3b on both probe shapes, K3d, K8 route 1, K16; Discussion #80), and Round 3 shows on the house that the Network page holds the address in force after a real move (checklist steps 82 to 85). Designed 2026-12-03: the address stays on the Network page only, and the driver finds it and follows it under the gates of AF1 to AF14: a device with no address that is the project's only one adopts the one eligible LTV-3500 Pro that answers (several, another model or a password: offered, never picked), a moved projector is followed, the dealer's typed address always wins, clearing the address stops everything, and `Find And Follow Address` turns it off; `Find Projector` and `Use This Address` remain the click. The automatic writes run only on controller software K3 measured (AF24). Replaces v1 V17 |

### 3.5 Programming surface

| Id | Requirement | Source | Why it matters | This projector | Status |
|---|---|---|---|---|---|
| A60 | The proxy brings its own programming events and conditionals, but neither display guide lists them (the TV events page holds only the audio-output note). The driver's own events must not duplicate them. | PP TVEV `_0-HEADER.md`; section 4.1 | Two events with one meaning confuse dealers and fire programming twice. | P1 lists what Composer offers for each proxy. | **Designed, pending B2**: the 2.0 beta's Composer read lists the `projector` proxy's own events (K12, which was to list them, did not run; amended 2026-12-04); the driver's (v1 §3.7) do not repeat them |
| A61 | Events are declared in the XML with fixed ids (from 0), a description containing `NAME` (Composer shows it as "Room->Device"), and `sort_order` (OS 3.3.0); a driver stays well under 1000; they fire with `C4:FireEvent` or `C4:FireEventByID`, never in `OnDriverInit`. | XML `40_events_xml/_1-INTRODUCTION.md`, `_15-id.md`, `_25-description.md`, `_30-sortorder.md`; FUND `12.5_Events/_10-SORTINGEVENTSINCOMPOSERPRO.md`; FUND `15_composerpro_interface_into_the_sdk/_7-PROGRAMMING.md`; API `7_event/_3-FireEvent.md`, `_4-FireEventByID.md` | Dealer programming hangs on event ids; changing one breaks it without a warning. | See A62. | **Designed**: events with fixed ids from 1, `NAME` in their descriptions, `sort_order` (v1 §3.7) |
| A62 | The display's events: power and progress, input, reachability, and changes made outside Control4, so that dealers can program "when the projector is ready" and react to the remote. | R05 §4.5 (proposal, with a commercial projector driver as benchmark, REPORTED); PP BP `_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md` (outside changes are the driver's to report) | Lowering the lights when the picture is up is the most common projector programming. | Proposed: Powered On, Powered Off, Waking, Shutting Down, Input Changed, Went Offline, Came Online, Turned On Outside Control4, Turned Off Outside Control4, Wake Failed, Command Failed, Picture Blanked, Picture Shown. No lamp-hour or error events (A66). | **Designed**: ten events: power and its progress, input, attention, outside changes (v1 §3.7); waking and reachability are on Power State and its variable rather than separate events |
| A63 | Variables are added in `OnDriverInit`, always in the same order (ids are handed out in order and programming refers to ids); BOOL values are "1" and "0"; `C4:SetVariable` is used only after init. | API `36_variable/_1-AddVariable.md`, `_7-SetVariable.md`; FUND `28_api_specific_info/_2-DRIVERINIT.md` | A reordered list re-points every dealer's programming at the wrong variable. | Proposed: POWER_STATE, IS_ON, IS_WAKING, CURRENT_INPUT, ONLINE, PICTURE_BLANKED; AUDIO_MUTED and VOLUME only if audio is offered. | **Designed**: five variables in fixed order, BOOL as "1"/"0", set only after init (v1 §3.8) |
| A64 | Conditionals: ids from 0, `NAME` in the description, `TestCondition` returning a boolean; types SIMPLE, BOOL, NUMBER, STRING, LIST, ROOM, DEVICE. Composer offers each conditional again as a Loop ("while"), which can run long. Dynamic conditionals need OS 4.1. | FUND `10_conditionals/_1-OVERVIEW.md`, `_2-SIMPLECONDITIONAL.md`, `_2.5-DYNAMICCONDITIONAL.md`, `_4-USINGTHETESTCONDITIONFUNCTION.md`, `_11-SORTINGCONDITIONALS.md`; FUND `3_what's_new/_5-WhatsNewin400.md` (4.1.0) | "If the projector is on" is the most used display condition. | Is On, Power State (LIST), Current Input (LIST of the declared inputs), Online, Picture Blanked; static lists only, since OS 3 has no dynamic ones. The Documentation tab warns about Loops on Power State. | **Designed**: four conditionals with static lists (v1 §3.9); the manual warns that a Loop on Power State can run for minutes |
| A65 | Device-specific commands keep stable names and parameters; descriptions use `NAME` and `PARAM1` placeholders; parameters use LIST, RANGED_INTEGER and the like (DYNAMIC_LIST from OS 3.3.0, dynamic commands only on OS 4.1); `sort_order` on all commands or none, each number once. | FUND `9_commands/_1-COMMANDS.md`; XML `35_commands_xml/_20-description.md`, `_40-type.md`; FUND `15_composerpro_interface_into_the_sdk/_7-PROGRAMMING.md` | Programming refers to commands by name; renaming one breaks it. | Proposed: Blank Picture (On, Off, Toggle; `AVMT 11/10`), Send Key (LIST of verified keys), no Picture Mode (the 4660 preset frames have no handler and the one working picture-mode command always answers `k01n`, R08 R1.2), Wake, Refresh Status. A Select Input command bypasses Control4's pathing (A18) and says so in its description. | **Designed, pending G1**: two commands, Picture Blank and Send Key, with stable names, `sort_order` and descriptions with `NAME` and `PARAM1`; no Select Input and no picture mode in v1 (v1 §3.10) |
| A66 | Light-source hours, error status and laser warnings, which dealers expect from a projector driver (a commercial projector driver offers them, REPORTED, R05 §4.5). | R05 §4.5 | Service reminders and fault alerts. | The projector reports none of them on any channel found (R00, "Not available anywhere"). | Not applicable, because the projector does not report them |
| A67 | Programming text reads as a sentence after "When" or "If" and uses Control4's words: On, Off, and input names as on the back panel. | XML `40_events_xml/_25-description.md`; FUND `10_conditionals/_2-SIMPLECONDITIONAL.md` (the `NAME` macro) | Dealers scan long programming lists; consistent words are how they find things. | The same words in properties, events, variables, conditionals and the Documentation tab. | **Designed**: the same words in rows, events, variables, conditionals and the manual (v1 §10). Amended for 2.0 beta 2 ([`projector-driver-design.md`](projector-driver-design.md) E3, E4, #48): Status, Control Ports and Attention name a 1.0 device "the 1.0 device N (awol_projector)" and any other device of the family "device N of this driver"; no text depends on Director reporting another device's address, and while another device of the family is in the project and UDP 4352 cannot be bound, Status and Control Ports say that another device of this driver family, or another driver, holds it. Amended for 2.0 beta 3 (G3, #55): to fit Composer's field, Status and Attention say "1.0 device N" and "device N", Control Ports "left to N" and "held (family?)", and the manual says what each means |

### 3.6 Behaviour

| Id | Requirement | Source | Why it matters | This projector | Status |
|---|---|---|---|---|---|
| A68 | Detect a dead link with a light heartbeat; after several missed answers treat the device as unreachable and reconnect; commands sent meanwhile fail unless the driver keeps and resends them. | FUND `23_command_handling_and_dropped_connections/_1-COMMANDHANDLINGANDDROPPEDCONNECTIONS.md` | An owner's press during a network blip must not vanish. | The heartbeat is a PJLink connect-and-query; port 4660 has no query, only a connection that is accepted while the projector is awake (R08 R1.1). AWOL's driver polls every 120 s on a held socket (R02). | **Designed**: the PJLink input poll every 30 s while on is the heartbeat; silence confirmed twice before off (v1 V19) |
| A69 | Be polite to the device: one command in flight, each waiting for its answer or a time-out; poll no more than needed; avoid fast repeating timers, which Director skips when it falls behind. | FUND `23_command_handling_and_dropped_connections/_1-COMMANDHANDLINGANDDROPPEDCONNECTIONS.md`; API `34_timer/_1-SetTimer.md` (usage note) | The projector serves one PJLink client at a time; a greedy poll blocks the owner's own presses. | R00: one command per connection, and an idle open connection blocks every other client; CLAUDE.md "The projector serves the house while you test". Faster polling only during a transition. | **Designed**: one exchange in flight across both ports; one poll every 30 s while on; faster only in transitions (v1 §4.7, V19) |
| A70 | Never block Director: network I/O through the asynchronous callbacks (`C4:NetConnect` with `ReceivedFromNetwork`, or a TCP client object's callbacks), waits through timers, never a loop that spins or sleeps. The docs say this only indirectly: Director skips timers when busy, and SQLite writes block it. Use the native network calls, not LuaSocket, which Snap One is removing. | API `34_timer/_1-SetTimer.md`; FUND `3_what's_new/_17-WHATWASNEWIN313.md` (SQLite note); API `9_helper/_4-CallAsync.md`; API `14_lua_tcp_client/`; API `3_whats_new/_7-WhatsNewin400.md` | A driver that blocks freezes every device and every Navigator in the house. | The boot of up to about 90 s is a timer-driven state, never a wait (R01 §3). | **Designed**: timers and asynchronous callbacks only; the boot is a state, never a wait (v1 §4.1) |
| A71 | Initialise in two steps: `OnDriverInit` only for what the safe-usage table allows (variables yes; timers, `C4:SendToProxy`, `C4:NetConnect`, `C4:UpdateProperty` and `C4:FireEvent` no), the rest in `OnDriverLateInit`; use the init type (`DIT_ADDING`, `DIT_STARTUP`, `DIT_UPDATING`). | FUND `28_api_specific_info/_2-DRIVERINIT.md`, `_3-DRIVERINIANDDESTRUCT.md` | Calls made too early behave unpredictably after a Director restart. | Generic. | **Designed**: variables in `OnDriverInit`, everything else at late init (v1 §4.18) |
| A72 | After a start-up or an update, learn the projector's state from the projector and do not act on it: starting never sends a power or input command. Control4 expects AV commands to come from its UI, and treats runtime state such as power as something not to keep in the project. | PP BP `_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md`; FUND `24_persisting_driver_data/_1-PERSISTINGDRIVERDATA.md` | A Director restart must never turn the projector on in an empty room, or off in the middle of a film. | The first poll after `OnDriverLateInit` sets the state; notifications follow from it (A4, A7). Commands kept for a bounded time (A8) end with a reason when the time is up. | **Departure D2** (section 7); otherwise designed: start-up reads and never acts (v1 V20). Start-up may now also write the Network page's address of an armed device, after the checks of AF5; that is never a command to the projector (AF A72 row; AFA4) |
| A73 | Clean up in `OnDriverDestroyed` (update, removal, shutdown): cancel timers, close connections and any server socket. The API page says Director kills the timers itself; the Fundamentals samples cancel them explicitly (section 4.2). | API `22_miscellaneous/_24-OnDriverDestroyed.md`; FUND `28_api_specific_info/_3-DRIVERINIANDDESTRUCT.md`; FUND `23_command_handling_and_dropped_connections/_1-COMMANDHANDLINGANDDROPPEDCONNECTIONS.md` (sample); API `33_server_sockets/_3-DestroyServer.md` | A leftover timer or listener runs twice after an update; a held UDP port blocks the next instance. | Includes a UDP 4352 listener if one is used (R05 §3.3, P5) and the per-command sockets. | **Designed**: `OnDriverDestroyed` closes the sockets, the 4660 link and the UDP listener (v1 §4.18), cancels the address searches and any open lookup of a sibling device, and sends the hub's goodbye to the other devices of the driver first (AF18) |
| A74 | Persist settings, not runtime state: properties and `C4:PersistSetValue` survive restarts, project backups and driver updates; do not write persisted values for nothing; the last power state is Control4's own example of what not to keep. | FUND `24_persisting_driver_data/_1-PERSISTINGDRIVERDATA.md`; API `26.5_persistence/_4-PersistSetValue.md` | Settings that vanish in an update cost a visit. | Keep the learned MAC (needed to wake a projector that is off) and the set-up choices; never the power or input state. | **Designed**: the settings and the MAC persisted; the last state only to seed variables and decide events, never re-applied (v1 §3.11). The new key `awol.address` records what happened to the address (that it was ever set, a pending dealer edit, what the driver wrote and the MAC it was checked against), never a desired state; the two flags a restore could lose are also mirrored in the read-only `Projector Address` row (AF28). The timing row is not persisted |
| A75 | While the device is offline: kept commands expire with a reason (A8); Status, Online, a variable and an event say so; the network binding reads offline (A51). | FUND `23_command_handling_and_dropped_connections/_1-COMMANDHANDLINGANDDROPPEDCONNECTIONS.md`; API `32_serial_network_device/_17-SetBindingStatus.md` | The dealer sees at once that the projector is off the network, not that the driver is broken. | Standby and unreachable told apart as far as the hardware allows (A21). | **Designed**: kept commands expire with a reason; Status, the events and the binding say so (v1 §6.1, §10) |
| A76 | Wake-on-LAN: `C4:SendWOL` broadcasts a magic packet. The MAC must be known; it does not work over Wi-Fi or beyond the local network; nothing confirms it arrived. `C4:GetDeviceMAC` reads the MAC from the controller's ARP table, which is likely only while the device is awake. | API `32_serial_network_device/_22-SendWOL.md`, `_7-GetDeviceMAC.md` | The only network power-on this projector has (R00). | Confirmed by the control port answering; MAC learned while awake (`C4:GetDeviceMAC`, the PJLink search reply) and kept (A74); wired Ethernet only (P8, P9, H2). | **Designed** (H7 ran on 2026-12-03: the packet wakes the unit from the remote's off, the 4660 standby and PJLink's shutdown alike, v1 V68): `C4:SendWOL` with the learned MAC, confirmed by an answer (v1 §5.5). K16 (does `SendBroadcast` reach UDP 4352) is also a hard dependency of every address search: if it fails, the search ladder is off and discovery rests on the projector's own `%2LKUP` (AF section 2, F6). **K16 passed in Round 1** (2026-12-06, [`follow-enable-design.md`](follow-enable-design.md) §3, Discussion #80): the VM logged the controller's `%2SRCH` on UDP 4352, so the searches stay on |
| A77 | Follow an address change: `C4:SetBindingAddress` moves a static binding, and `OnNetworkBindingChanged` tells the driver the dealer changed it. | API `32_serial_network_device/_16-SetBindingAddress.md`, `_28-OnNetworkBindingChanged.md` | A DHCP change otherwise leaves a dead device. | The edge-case research (CLAUDE.md; R05 §3.5; `edge-cases-projector.md` A1, Q1) proposed a guarded automatic follow and left it to the owner; he said yes on 2026-12-03. The follow runs only while the old address has stopped answering as the stored projector, only to an address from which the projector itself announced the stored MAC, within caps of 3 an hour and 6 a day, and only on controller software K3 measured (AF6 to AF12, AF24). Where K3 shows a write does not stick or the ARP table does not track it, 1.0 ships the search, the list and the click with no automatic move (AF10). | **Built, pending Round 3** (2.0 beta 6, 2026-12-06, [`follow-enable-design.md`](follow-enable-design.md) §7, #77; the owner: "Turn it on, then ship"): following is on, on controller software K3b measured, OS 3.4.3, on both probe shapes (Round 1, 2026-12-06); Round 3 shows it on the house with a real address change (checklist steps 83 and 85). Designed 2026-12-03 (owner question Q2 answered yes): `C4:SetBindingAddress` on binding 6001 is used, through one function, only after the checks of AF7 and with the ARP confirmation of the stored MAC twice; `OnNetworkBindingChanged` is handled and never relied on, since the SDK documents it only as "addressed or unaddressed" and a dealer's edit is found by comparing the binding (AF2). **This row is this project's reading of two SDK pages, not Control4 text**: neither says that `SetBindingAddress` is the way to follow an address change (AF23). Departure AF-D1 (no `NetConnect` after it), section 7 |

### 3.7 Updating a released driver

| Id | Requirement | Source | Why it matters | This projector | Status |
|---|---|---|---|---|---|
| A78 | Connections may only be added in an update, never removed, retyped or redefined. | FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md` | A removed connection breaks every project that bound it. | The full set of physical connections ships in release 1 (A34 to A41); IR and minidriver inputs may come later. | **Departure D7** (amended 2026-12-06, #68, the owner's decision), once: 2.0 beta 5 removes the audio inputs 3000 to 3002 in an update in place; every other update adds only ([`hdmi-audio-design.md`](hdmi-audio-design.md) §4). Before: **Designed**: every physical connection in release 1, the eARC output 4001 included (v1 V29; corrected 2026-12-03: an output added later would move a count in `<capabilities>` and cost a controller reboot, so it is declared now) |
| A79 | Never remove, renumber, rename or retype events, commands or variables; adding is safe. Variables keep their creation order (A63). | FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`; API `36_variable/_1-AddVariable.md` | Dealer programming refers to them by id or name. | Ids fixed in the contract's tables; a ledger spec guards them, as the Hue project's does (HOUSE `tests/fixtures/ledger.lua`). | **Designed**: ids fixed in v1 §3; the ledger spec guards them |
| A80 | Properties may be added and removed between versions; retype them with care. | FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md` | A retyped property can lose its stored value [assumed]. | Generic. | **Designed**: writable properties frozen in name and type (v1 §3.5). Three more writable rows join them, appended after Inputs and before the dev-only row: `Find And Follow Address` (AF13), `Power On Delay (s)` (ships only if PTK1 shows the hold safe and moving the chain; in PTK1's third outcome `Powered On Delay (s)`, 0 to 120 s, joins in its place, V39) and `Input Switch Delay (s)` (ships unless PTK2 shows the native element covers it), none with a property handler; the read-only `Power-On Timing` row is free to change |
| A81 | Keep the Lua engine (the `jit` attribute) the same in every update; a switch between PUC Lua and LuaJIT reloads the driver and loses its state for a while. | FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`; FUND `7_driverworks_and_luajit/_1-OS3LUAJIT.md`; XML `15_common_xml/_71-script.md` | An update that drops state looks like a broken driver. | The owner's drivers use `jit="1"` (HOUSE). | **Designed**: `jit="1"` for good (v1 §3.1) |
| A82 | Raise `<version>` and the modified date with every build, and keep a changelog in the documentation. | FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`; XML `15_common_xml/_24-modified.md`, `_25-version.md` | A dealer compares versions to know what is installed. | `<version>` is the git commit count and releases are listed in `CHANGELOG.md` (CLAUDE.md "Commands", "A changelog"). | **Designed**: `<version>` from the build; the changelog in the manual |
| A83 | Declare `<minimum_os_version>`. The docs describe it only as a gate for automatic updates, so check the OS at run time as well, as Snap One's own library does. Know which features are newer than the minimum: `sort_order` for conditionals 3.2.0; transports 3.2.3; `sort_order` for events and actions, and DYNAMIC_LIST command parameters, 3.3.0 (the commands page gives no version for its `sort_order`); `PREV_DEV_LIST` 3.4.2; dynamic commands and conditionals 4.1. | FUND `14_updating_released_drivers/_1-UPDATINGRELEASEDDRIVERS.md`; PP DTC `_1-INTRO.md`; FUND `9_commands/_1-COMMANDS.md`; PP NEW `_7-WHATSNEWIN342.md`; COMMON `global/msp.lua` | A driver on a controller that is too old should say so instead of half-working. | 3.3.0 stands in (CLAUDE.md "Targets"); R05 §6 lists the version of every API the design uses. | **Designed**: 3.3.0 and the run-time check (v1 V3) |
| A84 | New hardware or a new control protocol gets a new driver with its own name and file name, not an update. | FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md` | Existing installs keep working untouched. | AWOL models with the newer `%3` protocol (Aetherion, Valerion; R00) would be a separate driver. | **Designed**: other AWOL lines refused; a separate driver later (v1 §1.4). Amended 2026-12-04: a change of proxy is treated the same way, so 2.0's projector driver is a new package, `awol_ltv3500.c4z`, with its own `<name>` ([`projector-driver-design.md`](projector-driver-design.md) O1 to O3, P1, P2) |
| A85 | Update in place: every binding, property and programming line is kept; deleting and re-adding loses them. | FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md` (why updates are preferred); HOUSE `CLAUDE.md` "Environment" | A re-add means re-binding and re-programming the room. | The Documentation tab says to update through Driver ▸ Add or Update Driver or Agent. The `.c4z` file name stays the same in every release [assumed: Composer matches an update by file name; Snap One's training asks for the exact file name when updating, SDK `driver_development_training/Fast Prototyping and Debugging with Composer.md`]. | **Designed**: the manual says to update in place, with the same file name. Amended 2026-12-04: each package keeps its own file name for good (`awol_projector.c4z` for 1.0, `awol_ltv3500.c4z` from 2.0); the move from 1.0 is a cutover to a new device, and the manual says never to Update Driver a 1.0 device with the new file and never to delete and re-add a device to fix it ([`projector-driver-design.md`](projector-driver-design.md) T3, §7) |
| A86 | `<replaces>` makes Director remove the named driver from the project without warning, delete it from Composer's local database and mark it obsolete. | XML `15_common_xml/_33.5-replaces.md` | It would silently delete AWOL's driver, with its bindings and programming, from a dealer's project. | Replacing AWOL's driver is a manual step the Documentation tab describes; the Modern Forms project's `docs/migration-design.md` is the precedent. | Not applicable, because the project does not use `<replaces>` (CLAUDE.md "Scope"): not for AWOL's driver and, from 2.0, not for its own 1.0 package either ([`projector-driver-design.md`](projector-driver-design.md) P5) |
| A87 | Automatic driver updates (`auto_update`, `minimum_auto_update_version`, `force_auto_update`) work only for drivers hosted in Control4's online database. | FUND `14_updating_released_drivers/_1-UPDATINGRELEASEDDRIVERS.md` | Dealers of certified drivers get fixes without a visit. | The driver ships as GitHub releases installed by hand (CLAUDE.md "Deploy"), with no internet reliance. | Not applicable, because the driver is not in Control4's online database |

### 3.8 What Control4 certifies and this driver cannot meet

| Id | Requirement | Source | Why it matters | This projector | Status |
|---|---|---|---|---|---|
| A88 | Certified IP-controlled drivers must implement SDDP, Snap One's discovery protocol, which the device itself speaks under Snap One's licensed SDK. | CERT; SDK `sddp/README.md` | A certified device identifies itself on the Network tab without an address being typed. | The projector does not speak SDDP, and its firmware is AWOL's. The driver offers a PJLink search instead (A59). | Not applicable, because SDDP lives in the device's firmware; Find Projector instead (v1 §3.6), and since 2026-12-03 the PJLink search also finds the projector by itself for a device added with no address that is the project's only one (AF5) |
| A89 | Certification also needs an agreement whose product-specific requirement list is not public, two or three hardware samples per product family, and an unencrypted, pre-tested driver submitted to Snap One. | CERT | The certification mark, the Certified Only filter, the online database and Control4 support coverage come with it. | The owner is not the manufacturer and the requirement list is unpublished; this checklist covers what Control4 publishes, not the programme. | Not applicable, because certification is a manufacturer programme with unpublished requirements |
| A90 | Never claim certification, the "Connects with Control4" mark or any affiliation; the driver does not appear under Certified Only. | CERT (the mark belongs to the programme); C4-SEARCH | A false claim misleads dealers and owners. | Texts say what the driver is, an independent driver for the projector, and keep NOTICE's trademark and non-affiliation lines (CLAUDE.md "Licensing"). | **Designed**: no certification or affiliation claim; NOTICE's lines kept in the manual |

### 3.9 Rows added on 2026-12-03

Two rows that the review of that day (AR section 9) found missing. Numbers
are never reused; the first draft of the review used A91 and A92 for the
report delay and a hold on a lone source command, and both uses were
withdrawn (the delay is PT2 of `power-timing-design.md` and needs no row; the
hold is not built).

| Id | Requirement | Source | Why it matters | This projector | Status |
|---|---|---|---|---|---|
| A91 | For a proxy command it receives, the driver sends the documented notification for what happened, from the device's own answer. Director sends the commands and ignores a notification for which no command was sent. | PP BP `_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md` (its first half; the first draft of the review had skipped it); PP TVN `_7-MUTECHANGED.md` | A Navigator mute button that never learns it is muted may keep sending the discrete mute-on and never unmute (AR section 5.4). | `MUTE_CHANGED { output, MUTE }` only after a discrete `MUTE_ON` or `MUTE_OFF` that the driver wrote and read back equal, for the state it wrote, with the output id the command carried (else 4000); never after `MUTE_TOGGLE`, never for a mute made at the remote, never from an outside change; `VOLUME_LEVEL_CHANGED` never; `ON`, `OFF` and `INPUT_CHANGED` as A4 and A7. The notification says what the projector stored, not what the sound is. If K19 shows the indicator blocks the opposite command even with the notification, `has_discrete_mute_control` goes False and the toggle stays usable blind | **Designed, pending the audio gate** (H30, H31, K19, K13): dormant under the fallback frame, where nothing here is sent |
| A92 | A source command that reaches a display alone (a `SET_INPUT` with no `ON`) while the display is not ready is carried out, waking the display if it must, instead of being held or dropped. No Control4 page says what Director sends with a source pick for a display, so this row is this project's reading, not Control4 text. | PP TVC `_55 SETINPUT.md` and BP `_1` (silent on a lone source command); `edge-cases-control4.md` F16 (measured for an AV switch only); AR section 9, finding 4 | Director may believe the projector is on while it sleeps (a remote or a timer turned it off, and a room ignores unsolicited notifications), so a source pick can reach the driver as a `SET_INPUT` with no `ON`. A hold would silently drop a real press, which is the stock driver's failure. | `proxy.lua` asks the power module to wake for every state that is not ready; the restart case is covered by D2; a `SET_INPUT` that arrives during a running Control4 `ON` folds into it (PT12). K4 gains the case that could justify a change: a scratch room whose probe projector is turned off outside Control4 while Director believes it on, then a source pick. A hold, if it were ever built, needs the review revised first, with a rule per power state | **Designed**: the build wakes; K4's extra case may revisit it |

**Totals (92 rows).** A row is counted once: under Departure when its Status
names a firm departure (D1 to D7, even where the rest of the row is met, as
A3 always was), otherwise under Designed, pending when it waits on a named
check or owner question, otherwise under Designed. AF-D1 was conditional on K3g
and is settled (Round 1, 2026-12-06: K3b passed without `NetConnect`); it does not
move a row.

| Status | Rows |
|---|---|
| Designed | 50 |
| Designed, pending a check or an owner question | 23 (A1, A5, A6, A12, A13, A19, A26, A28, A29, A31, A33, A34, A37, A38, A40, A46, A51, A52, A59, A60, A65, A77, A91) |
| Departure | 11 (A4 and A21: D1; A3 and A72: D2; A27: D3; A57 and A58: D4; A11: D5; A23: D6; A24 and A78: D7) |
| Not applicable | 8 (A17, A30, A44, A66, A86, A87, A88, A89) |

**Since 2026-12-04** (section 9): A11 moved from pending to Departure with D5 and A23 from Designed to
Departure with D6; A1, A34, A46 and A60 stay pending, now on the 2.0 beta's checks B2 and B3 instead of K12;
the rest of the twelve rows changed in text only. Before, the 92 rows read 51, 26, 7 and 8.

**Since 2026-12-06** (section 12): A24 moved from pending and A78 from Designed to Departure with D7; A6, A31,
A35 and A37 changed in text only. Before, the 92 rows read 50, 25, 9 and 8.

**Since 2.0 beta 6** (section 13, 2026-12-06): A76 moved from pending to Designed, since K16 passed in Round 1;
A40, A59 and A77 changed in text only, and AF-D1 is settled. Before, the 92 rows read 49, 24, 11 and 8.

Before the pass of 2026-12-03 the 90 rows read 55, 19, 8 and 8. A12, A26 and A28 moved
from Departure to pending because the review found them avoidable behind a
gate (section 8); A57 and A58 moved from pending to Departure with D4; A5,
A13, A29, A59 and A77 moved from Designed to pending; A91 is new and pending
and A92 is new and Designed. If the audio gate fails, A12, A26 and A28 return
to Departure under D3 whole, and A13, A29 and A91 read Designed again, since
the frame that ships then sends nothing for them to answer: the totals would
then read 52, 18, 14 and 8 (still 92; 53, 19, 12 and 8 before 2026-12-06, and 54, 20, 10 and 8 before 2026-12-04).

**How A13 and A29 are counted.** The totals follow each row's Status, as the
rule above says, and the table of Departures (section 7) names A27 alone
under D3 (A12, A26 and A28 as well only if the audio gate fails). A13's Status
is "pending the audio gate" and A29's is "pending H30", so both are counted
under pending, and the figures above are the only ones this file gives.
`av-compliance-review.md` section 11 lists A13 and A29 beside A27 as the rows
D3's level half touches (A13 because it never sends `VOLUME_LEVEL_CHANGED`,
A29 because it paces a slider that has no level to move). That is a grouping
of what the departure covers in behaviour, not a Status, and the review states
no total for the amended checklist (its finding 10 quotes only the old 55, 19,
8 and 8), so no figure differs between the two documents. Neither row is a
departure in its own right: A13 asks that `MUTE_CHANGED` and
`VOLUME_LEVEL_CHANGED` come only from the device's own answer, which never
sending the level satisfies, and A29 sets how fast the OS 3 slider sends and
involves no level; the missing level is already the departure of A27. A row
moves to Departure only when its Status names a firm departure.

## 4. Where the documentation is silent or contradicts itself

### 4.1 Silent

1. **Timing.** No page gives a deadline for any notification, and none says
   Director waits for, retries or times out on one. The only timings known
   come from Snap One's template (power and input retries a few seconds
   apart, REPORTED in R05). Rows A4, A8, A22.
2. **Commands the device cannot perform.** No reply, error or notification
   is defined (A9).
3. **`GET_DEFAULT_INPUT`.** Sent when the proxy starts, to learn the
   device's default input, with no documented way to answer (A15).
4. **Warm-up and cool-down.** No notification, capability or event exists
   for either in the display proxies (A5).
5. **Director's sequences** for a source pick, a source change, Room Off and
   a Director restart (A22). Control4's dealer pages describe the end points
   but not the commands sent to them (C4-ROOM).
6. **The `projector` proxy** has no capability, event or best-practice pages
   at all, in the combined guide or its own repository (A1, A28).
7. **The proxy's own events and conditionals** for displays are listed
   nowhere (A60).
8. **The Documentation tab's contents.** Control4 prescribes no sections;
   Snap One's template is placeholder text (A55).
9. **Logging properties.** No standard name or behaviour for Debug Mode or a
   log level in Composer (A50).
10. **Capability changes on an installed device.** The docs do not say a
    reboot is needed; the house found that it is (A24).
11. **Whether `<control>` may change in an update**, and which device-type
    filter of the Search tab a `projector`-proxy driver falls under (A47,
    C4-SEARCH).
12. **Where the AV best practices live now.** The per-proxy repositories of
    2026-11-30 carry no best-practice or transport-control sections; those
    stay only in the combined guide that calls itself deprecated (PPTV,
    PPPJ, PP `2_introduction/_1-INTRODUCTION.md`).
13. **A single Director thread.** No page states that drivers share
    Director's thread; it is implied by the timer and SQLite notes (A70).

Added on 2026-12-03 by the review (AR sections 5.2, 6.3 and 9):

14. **Volume and mute for a display that reads nothing back.** Which mute
    command Director sends when a device declares one form or both; what
    Navigator's mute indicator does without a notification; what Navigator and
    the OS 3 slider send to a device that declares steps only; whether a held
    volume button ever sends a stop (no page ends a volume ramp for the `tv` or
    `projector` proxy); what `has_audio` False with audio connections declared
    does; and which end point Composer picks in a room with a soundbar, a
    Speaker Point or a Control4 amplifier (the dealer page read names only a
    receiver as outranking a television). A12, A26, A28, A91; K19.
15. **Whether the `tv` proxy reads the up/down volume and toggle mute flags.**
    Only the receiver pages define them (A28). K19.
16. **How late a proxy `ON` may come.** BP `_1` says notifications nobody
    asked for are ignored and no page says how late a reply may be; whether
    Director skips an `OFF` for a device it believes off (a Room Off inside a
    held `ON`); and whether the native `<power_delay>` and
    `<power_command_delay>` elements, whose descriptions are empty, change
    anything for a display (A4, A5, A19; PTK1, PTK2).
17. **What a driver's `SetBindingAddress` does.** What the Network page shows
    afterwards, whether `GetBindingAddress` and `GetDeviceMAC` follow it,
    which callbacks fire, whether it works on a binding with no address,
    whether it survives an update or a restart, and whether Composer's own
    copy can put the old value back (A59, A77; K3).
18. **What Director sends with a lone source pick** for a display: `SET_INPUT`
    alone or with an `ON`, and whether it sends `CONNECT_OUTPUT` (measured for
    an AV switch only) (A6, A10, A92; K4).

Added on 2026-12-03 by the second pass (the completeness critic):

19. **`PASSTHROUGH`.** Neither display command list names it. The only SDK
    mention of the word is `PASSTHROUGH_PROXY` in the universal minidrivers
    overview, another mechanism; the command and its `PASSTHROUGH_COMMAND`
    parameter come from Snap One's template code (REPORTED, R05 §1.3) and
    concern mini-app inputs in passthrough mode. Whether Director or
    Navigator ever sends it to a display with none (A10; K4).
20. **Whether the receiver that feeds the projector can return audio to
    it.** No source says that the owner's receiver model takes ARC or eARC, or
    which output is the capable one (A38; K20, H30). Two more points are
    **assumed from general knowledge** and checked neither in the SDK nor in
    any Denon document: that standard ARC is negotiated over HDMI-CEC (the
    owner's rule is that nothing relies on CEC, so the return may not come up
    with CEC off) and that the AVR-X2600H may be ARC only, with no eARC.
    K20 and H30 record whether the sound returns with CEC off and whether the
    receiver names eARC or ARC; a return that works only with CEC on is a
    finding for the owner, not something the session enables (v1 V53 and
    section 11.5 win).

### 4.2 Contradictions

1. **`INPUT_CHANGED` usage notes** on both display pages are the tuner's:
   they talk about `BANDTYPE` and require a `CHANNEL_CHANGED` right after
   `INPUT_CHANGED`. For a display without channels this does not apply
   (PP TVN `_5-INPUTCHANGED.md`, PP PJN `_5-INPUTCHANGED_.md`).
2. **`requires_channel_after_input`:** the TV page recommends True; the XML
   guide's TV example sets False (A30).
3. **Parameter names and case:** `SET_INPUT`'s table says "Input Binding
   ID" where Snap One's template reads `INPUT`; `VOLUME_LEVEL_CHANGED` is
   documented with `Level` where the template sends `LEVEL`; `MUTE_CHANGED`
   has an output parameter on the TV page and none on the projector page;
   `SET_VOLUME_LEVEL` and `SET_BALANCE_UP` list types without names (A6,
   A13).
4. **`PREV_DEV_LIST`:** "the device directly upstream" on the `SET_INPUT`
   pages, "an ordered array of all upstream devices" in What's New 3.4.2;
   `DISCONNECT_OUTPUT` spells it `PATH DEV LIST` (PP TVC `_55 SETINPUT.md`,
   PP NEW `_7-WHATSNEWIN342.md`, PP TVC `_4-DISCONNECTOUTPUT.md`).
5. **The two command lists:** the projector page lacks `START_DOWN`,
   `START_LEFT`, `START_VOL_UP` and the `STOP_` d-pad forms the TV page has,
   but adds `START_SCAN_FWD` and `START_SCAN_REV`; both lack plain `UP`,
   `DOWN`, `LEFT`, `RIGHT`, `ENTER`, `MENU` and `STOP_VOL_*`; `SET_VOL_UP` is
   described as starting a ramp; `PULSE_BALNCE_*` is misspelt (A10).
6. **`<control>`:** `av_gen` is "typical" for AV devices in the XML guide;
   Snap One's own DriverWorks receiver example uses `lua_gen` (A47).
7. **Log levels:** the Fundamentals' Log Level example runs 0 Fatal,
   1 Error, 2 Warning, 3 Info, 4 Debug, 5 Trace; the API's `DebugLog`
   example runs Alert, Error, Warn, Info, then Trace at 4 and Debug at 5
   (A50).
8. **When sort order arrived:** conditionals "before 3.2.0", events and
   actions "before 3.3.0"; the events page places the sorted list both in
   Programming and in Properties (FUND `10_conditionals/_11-SORTINGCONDITIONALS.md`,
   FUND `12.5_Events/_10-SORTINGEVENTSINCOMPOSERPRO.md`, FUND
   `15_composerpro_interface_into_the_sdk/_6-ACTIONS.md`).
9. **`OnDriverDestroyed`:** the API page says Director kills the driver's
   timers; the Fundamentals samples cancel them; the two pages describe
   `DIT_LOADED` differently (API `22_miscellaneous/_24-OnDriverDestroyed.md`,
   FUND `28_api_specific_info/_3-DRIVERINIANDDESTRUCT.md`) (A73).
10. **The room connection example** in the auto-binding best practice ties
    id 7000 to proxy binding 5000, where every other example uses the
    proxy's 5001 (PP BP `_2-AUTOBINDINGSANDTVDRIVERS.md`) (A39).
11. **`name`:** the XML guide calls both `<name>` and the proxy's `name`
    attribute the model name; the icon page says the proxy's `name` is the
    device name shown in Composer and on Navigators (A46).
12. **Minidriver inputs** are numbered from 3101, outside the documented
    audio input range 3000–3099 (FUND `21_universal_minidrivers/_1-OVERVIEW.md`,
    FUND `11_connections/_1-OVERVIEW.md`) (A43).
13. **`ON`/`OFF` notifications against unsolicited changes:** the command
    pages say the notifications drive the device's power display; the best
    practice says unsolicited notifications are ignored (A19).
14. **`TRANSPORTS_DEFINITION`** is said to refresh from the capabilities at
    init or on a driver update; on the house, changed capabilities load only
    after a controller reboot (PP DTC `_6-Proxyvariabvles.md`; A24, A33).
15. **Conditional type names:** BOOLEAN in the overview, BOOL in the XML and
    in `TestCondition` (FUND `10_conditionals/_1-OVERVIEW.md`,
    `_4-USINGTHETESTCONDITIONFUNCTION.md`).
16. **Password properties:** the Fundamentals write a STRING with
    `<password>true</password>`; the XML type table lists a "String
    Password" type (A52).
17. **The volume slider rate** (`throttled_vol_ms_rate`) is documented only
    in the best practices, not on the TV capability pages, and no TV
    capability page lists the up/down volume or toggle mute flags that the
    XML guide's TV example uses; the discrete mute and discrete volume flags
    do have TV pages (PP TVCAP `_7-HASDISCRETEMUTECONTROL.md`,
    `_9-HASDISCRETEVOLUMECONTROL.md`), and no projector capability page
    exists (A28, A29). Corrected 2026-12-03: the first text of this item and
    of A28 said discrete mute was missing from the TV pages too.
18. **The volume ramp commands:** the TV page has `START_VOL_DOWN`,
    `START_VOL_UP` and `SET_VOL_UP` ("begin ramping up", no down partner); the
    projector page has `START_VOL_DOWN` and `SET_VOL_UP` but no
    `START_VOL_UP`; neither has `STOP_VOL_UP`, `STOP_VOL_DOWN` or a
    `SET_VOL_DOWN`, which are documented for the amplifier, audio-video
    switch, receiver and satellite receiver proxies only, so no page ends a
    ramp for either display proxy (A12, A28; AR section 5.2).

## 5. Probes the checklist waits on

The probes are R05 §10's (P1 to P9) and R00's hardware tests (H1 to H6,
numbered as in R00 "Hardware tests still needed"). Anything that switches
the projector waits until the owner says the room is free (CLAUDE.md).

**Since the v1 contract** these run under its numbering (v1 "Checks" and
§11.5), and the status column above uses that numbering. The table's
H-probes map as the contract gives them: H1 = the contract's H1 and H7b
(R08 settled that port 4660 has no power query, so only the "Power_Off"
half remains, as H7b), H2 = H7, H3 = G1, H15, G4 and H22, H4 = H4, H5 = K9.
P1 is the contract's K12, P3 its K5, P5 its K9, P6 its K15 and P9 its H7.

| Probe | Question | Rows |
|---|---|---|
| P1 (= H6) | Two skeletons, `tv` and `projector`: what Composer and Navigator show for each, the proxy's own events and conditionals, transports, icons | A1, A28, A33, A34, A58, A60 |
| P2 | Every `ReceivedFromProxy` with parameters and times: source pick, source change, Room Off, Director restart, volume | A6, A16, A22 |
| P3 | Does a late, missing or unsolicited `ON`, `OFF` or `INPUT_CHANGED` change what Director or the device row shows | A19 |
| P4 | Per-command connections on the static binding against the projector; Network Tools display | A40, A51 |
| P5 | A UDP 4352 listener on the controller | A73 |
| P6 | MD5 through `C4:Hash` on OS 3.4.3 | A52 |
| P7 | A documented room command for "room follows the projector" | A18 |
| P8 | `C4:GetDeviceMAC` while awake and in standby | A76 |
| P9 | `C4:SendWOL` waking the unit from each standby | A3, A76 |
| H1 | The 4660 power query (none exists, R08 R1.1) and "Power_Off" | A3, A4, A27 |
| H2 | The standby matrix: what answers, what wakes, how long | A3, A21, A76 |
| H3 | One `RCNC` key, one `INPT`, `AVMT 11/10`, one picture mode (out of v1, R08 R1.2) | A7, A10, A11, A33, A65 |
| H4 | The 30 s hold on 4352 with AWOL's driver paused | A40 |
| H5 | Binding UDP 4352 on the controller (as P5) | A73 |

### 5.1 Checks added or changed on 2026-12-03

The four contracts of that day add these, all under the v1 numbering of
section 11.5 (the prefixed names PTH, PTK, AFK, AFH and AFC are the
contracts' own, so that nothing collides). Anything that switches the
projector still waits until the owner says the room is free; the Composer
checks need no packet to the projector.

| Check | Question | Rows |
|---|---|---|
| K3 (a to g, r), strengthened | What a driver's `SetBindingAddress` does, on `awol_probe_net` and on the proxy-shaped `awol_probe_tv` (binding 6001): the callbacks of an edit, a write on an addressed and on an empty binding, whether `GetDeviceMAC` tracks it, survival of an update, the write-clear-write cycle, Composer's stale copy, the cost of omitting `NetConnect`. Sets `ADDRESS_ADOPT`, `ADDRESS_FOLLOW` and `MEASURED_OS` only if both shapes agree. K3r and the long saves of K3e wait for the owner's next controller reboot | A59, A77 |
| K8, K9 (a to c), strengthened | Can a driver list its own devices by both file-name spellings and read their bindings; does a second bind on UDP 4352 fail, does `DestroyServer` free the port, does a datagram arrive whole | A59, A73, A77 |
| K16, a hard dependency | Does `SendBroadcast` reach UDP 4352 of the projector (the SDK says the destination port is generally ignored); without it every address search is off | A59, A76 |
| AFK1 | Messages between two devices of one driver file with `SendToDevice` (arrival, reply, send during late init, from `OnDriverDestroyed`, twenty in a second); settles whether the hub may ship on (`SHARE_UDP`) | A59 |
| AFH1, optional, owner at the projector | The projector's address changed (static and back to DHCP, with a 10 s cable pull shared with H11): does it send `%2LKUP` from the new address; a wake with a changed address and a search 30 s and 100 s in | A59, A77 |
| AFC1, read-only | One broadcast `%2SRCH` on the real segment: how many devices answer, with what delay | A59 |
| PTK1 | The probe answers a Director-sent `ON` after N s (0, 15, 45, 90) with other devices on the path logging times, then a Room Off at N/2: does a late `ON` count, does Director skip the `OFF`, and does anything else move with N; decides whether `Power On Delay (s)` ships and which of the three outcomes of v1 V39 applies, and may still change the property's maximum of 120 | A4, A5, A19, A22 |
| PTK2 | `<power_delay>` and `<power_command_delay>` in `<config>` of a probe: does Composer show them, does Director space later commands; decides whether `Input Switch Delay (s)` stays, or the native element is declared instead, before the first install | A5, A8 |
| PTH1, PTH2, PTH3 | PTH1: `%2IRES ?` read once, with the owner watching, at the start of the changing part of the session (C0); its verdict gates every other IRES read. PTH2: the 60 s timeline of every wake (`INPT ?` every 2 s, `AVMT ?` every 10 s and, if PTH1 found the read harmless, `IRES ?` every 5 s) over a stated sample, four earliest-set boots (after 31 s, 5 min and a random gap in standby, and the cold boot of C10b) beside one observation cycle, the owner's marks `picture visible` and `laser lit` stamped on the same clock, and a decision rule fixed before the session (v1 V41); the cutover's `Power-On Timing` rows add samples. PTH3, required (C13b): the receiver's output away for a minute and back. Set the readiness numbers, the input sequence's limits and the maximum of `Input Switch Delay (s)` | A5, A8 |
| H30, H31 | Volume steps (the owner reads the on-screen level and the projector's CEC setting first; always restored by steps) and mute (`AVMT 21` and `20`, the 4660 mute key, the laser blank beside it; always ends with explicit `AVMT 20` and `AVMT 10`). H30 ends with a sound-return step: the owner starts a sound on the projector's own home screen or an app and says whether it plays from the receiver (the eARC return of 4001) or from the projector's speakers (the read of the receiver's side is K20), so the assumption behind 4001 is checked before the first install. The step runs with CEC off on the projector and on the receiver and records the answer either way; a return that works only with CEC on is a finding for the owner, not something the session enables (K20 lists the two further assumptions; v1 V53 and section 11.5 win) | A12, A13, A26, A28, A29, A38, A91 |
| K19 | The audio probe against the fallback probe in four scratch rooms (projector alone, with a receiver, a soundbar or Speaker Point, an amplifier): default end points, dealer clicks, what Navigator sends for tap, hold, slider and mute, whether the `tv` proxy honours the flags | A12, A26, A28, A37, A91 |
| K20 (new in the second pass) | The receiver's side of the eARC output 4001, read before the settling pull request and changing nothing: the Windows session reads the Denon driver's model string and its connections in Composer; the owner reads the receiver's menu once for the output set for ARC or eARC. It also records two points taken from general knowledge, not checked in the SDK or in any Denon document: whether the receiver's menu or the Denon driver's connection names its HDMI as eARC or as ARC only (the AVR-X2600H may be ARC only), and, with H30, whether the sound returns with CEC off (standard ARC is negotiated over CEC, and the owner's rule is that nothing relies on CEC); a return that works only with CEC on is a finding for the owner, not something the session enables. Decides whether 4001 stays (v1 V53 and section 11.5 win) | A31, A38 |
| K13, on both frames | Does Composer accept the HDMI-class audio inputs 3000 to 3002 and route a source's audio to a receiver or soundbar on 4000 and 4001, with `has_audio` True and with False. **Amended 2026-12-06 (#68):** the HDMI-class half is withdrawn, since 2.0 beta 5 removes 3000 to 3002 ([`hdmi-audio-design.md`](hdmi-audio-design.md)); K13 asks the rest of AV In's 3003 and the outputs | A24, A31, A37, A38, A39 |
| K12, K4, extended | K12: does the room's video end point default to the new device for each proxy. K4: the spelling of the `SET_INPUT` key, whether `CONNECT_OUTPUT` is sent, whether `PASSTHROUGH` is ever sent to a `tv` device, and the order of `ON` and `SET_INPUT`, including a projector turned off outside Control4 while Director believes it on | A1, A6, A10, A22, A34, A92 |
| K17 | The icon probe beside the two K12 probes: the tree icon, List View, Items pane and Navigator picture, and an update in place with an inverted palette | A57, A58 |

### 5.2 Checks of release 2.0 (2026-12-04)

The 2.0 contract ([`projector-driver-design.md`](projector-driver-design.md) §9) replaces K12 and K17 for the projector package with
four checks in the 2.0 beta, read during the house cutover (its §7) with no extra sitting. None sends
anything to the projector beyond the cutover's own steps.

| Check | Question | Rows |
|---|---|---|
| B1 | Does Composer's search for "AWOL" show the projector package as a projector and tagged IP (#43)? The Windows session reads it at C1 | A1 |
| B2 | Do the new device's Properties, Connections and Programming events match 1.0's; does Composer accept the TV capability names under the `projector` proxy (D6); can the room's end point be set to it? The Windows session, C1 to C5 | A1, A23, A34, A60 |
| B3 | Do the Navigator, the app and the Halo show the driver's own art, at the quality of the stock art next to it; does the projector still appear in Watch? The owner, at C8 | A46, A57, A58 |
| B4 | Does a `STOP_<direction>` arrive on a d-pad hold (the driver logs it)? The owner holds a direction once; the session reads the log | A11 (D5) |

## 6. How to use this checklist

- **Every feature contract** under `docs/` (the v1 contract first) has a
  section headed "Control4 guidelines". It lists the row ids the feature
  touches and says for each one either how the feature meets it, that the
  feature leaves it unchanged, or that the feature departs from it.
- **A departure is allowed only where the projector cannot do what Control4
  expects.** It is written down with its reason (a fact from section 2 with
  its source) in a "Departures" section that the first contract to need one
  adds to this file, numbered D1, D2 and so on, never reused. A departure for
  any other reason is the owner's decision and says so.
- **Every brief** for work on the driver's Control4 surface names the rows
  that apply and tells its agent to read this file and the sources in
  section 1.
- **Status values** change once code exists: Meets (with evidence: a
  `file:line`, a spec or a hardware record), Partial, Gap, Projector cannot
  (with its departure) and Not applicable. Until then a row reads Designed
  (the v1 contract says how it is met), Designed, pending (a named check or
  owner question may change how), or Departure (section 7); a Designed row
  becomes Meets when the code and its spec that carry it are merged, and a
  pending one first takes its check's result. The PR that changes a row's
  status updates the row in the same PR. Hardware findings move an
  [assumed] to verified, with the date and where they are recorded
  (`docs/status.md` or the issue).
- **Ids are never reused or renumbered.** A new row takes the next free
  number; a row that stops applying stays, marked Not applicable with the
  reason. When Snap One updates the TV or projector proxy repositories,
  re-read them and add rows for new guidance.

## 7. Departures

D1 to D3 were added by the v1 contract ([`v1-design.md`](v1-design.md), section 8)
and D4 and AF-D1 by the contracts of 2026-12-03 (`icons-design.md` section 9,
`address-follow-design.md` section 10), D5 and D6 by the 2.0 contract of 2026-12-04
([`projector-driver-design.md`](projector-driver-design.md) §8, where D6 is its "undocumented support"), and D7 by
[`hdmi-audio-design.md`](hdmi-audio-design.md) §4 (2026-12-06, #68). Numbers are never reused; AF-D1's
prefix keeps it clear of the numbers the other contracts take.

**D5 and D6** follow from the owner's choice of the `projector` proxy (O1 of the 2.0 contract) and from
what Control4 documents for it, not from a limit of the projector: the proxy's pages list no `STOP_` for the
d-pad and no capabilities at all. Each goes when a check shows it can: D5 if the 2.0 beta's log shows that
`STOP_` arrives (B4), D6 if Composer is seen to refuse the TV names, in which case the contract is revisited
before the release (B2).

**The rule and the table agree as follows.** `CLAUDE.md` allows a departure
only where the projector cannot do what Control4 expects. D1 and D3 (its level
half) meet that: the projector forces them. **D2 and D4 do not**: the start-up
guard and the icon's style are not limits of the projector. They stand only
as the **owner's choices**, each with his words in its row (his replies 4 and
1 of 2026-12-03, and his later message about the icon, v1 §13.1), which the
contract records as departures from the rule, as section 6's last sentence on
departures for "any other reason" requires; he was not asked to call them
exceptions. If he withdraws one, its departure goes. His reply 17, "yes, should
be fully AV compliant to C4 best practices", was read as closing every
avoidable departure; these two survive it because he chose them, and they are
the only avoidable ones left until D7.
**D7** (2026-12-06) is a third choice of his, of the same kind: removing the three HDMI audio inputs in an update
is not forced by the projector, and Control4's update guide asks for the opposite. It stands on his words of
2026-12-06 (in its row) and on the fact that nothing in the house project was bound to them, which the beta 5
install round reads before and after the update; it covers that one update, and every later update adds only.
AF-D1 is inside the rule: it is forced by the projector's one-thread PJLink
server, and Round 1 (2026-12-06) showed that omitting `NetConnect` costs nothing
on OS 3.4.3 (K3b passed without it). D2's justification rests on a Director behaviour nobody
has measured (K10), but the question was put to him and he answered it: asked
whether the driver should ignore an `ON` in the first 30 s after a controller
restart while the projector is off, he said "yes" (his reply 4). The guard
stays, and v1's Q20 (keep or drop it) is **answered: keep**; nothing about it
is left to ask. K10 may still retire it in a later release (below), and he is
told before it goes (v1 V45).

| Id | Rows | What the driver does instead | Why | Decided by |
|---|---|---|---|---|
| D1 | A4, A21 | **`OFF` follows confirmed silence.** The driver tells the proxy `OFF` after two contacts at least 5 s apart get no answer (v1 §6.1, §6.5), the most likely truth, and shows the projector's reachability on Status, Power State, `IS_ON`, Attention and the binding status; the Documentation tab says that Off means "does not answer". | The projector cannot say it is off: in standby nothing on it answers, and nothing tells standby from unplugged. PJLink `POWR ?` always answers 1 while PJLink runs, and port 4660 has no reachable query (section 2, "Power state"; R00, R08 R1.1, R2.2). | The projector's limits; kept on 2026-12-03 (AR section 4.2) |
| D2 | A3, A72 | **An `ON` right after a Director start does not wake a sleeping projector.** An `ON` that arrives in the first 30 s after a Director start, while the projector is off, is logged with its reason and not carried out; `OFF` and inputs are obeyed (v1 V31, switch `GUARD_STARTUP_ON`). | A power cut at night, or a Director restart, must never switch the projector on in an empty room; whether Director replays a room's `ON` at start is not documented and the check that would show it (K10) waits for the owner's next controller reboot (`edge-cases-control4.md` Q1). Not a limit of the projector, so the owner's decision. | The owner, 2026-12-03 (v1 owner question Q5, his reply 4): "yes", to ignoring an `ON` in the first 30 s after a controller restart while the projector is off. Kept; his yes also answers v1's Q20 (keep or drop it: keep). The manual says the reason in plain words, and K10 (parked to the owner's next controller reboot) may retire it: if Director never replays an `ON` at start, `GUARD_STARTUP_ON` goes false in a later release, and he is told first, since he approved it (v1 V45). It stays a constant; no dealer property ships for it (AR section 6.2) |
| D3 | A27 (and A12, A26, A28 only if the audio gate fails) | **No discrete volume and no volume level or state, whatever the audio frame.** `has_discrete_volume_control` is False, `VOLUME_LEVEL_CHANGED` is never sent, and level, tone and balance commands are refused with a trace (the projector sets volume in steps only). **Narrowed on 2026-12-03:** the other half of the first D3, no volume or mute at all, is avoidable and moved behind a gate (A12, A26, A28, A29, A91): the build ships the fallback frame (every volume and mute flag False, volume and mute refused, the receiver or soundbar owns the sound) until H30, H31, K19 and K13 pass, and the audio frame (steps and mute) after. If the gate fails, D3 is whole again, as v1 had it. | No channel sets or reads a level: port 4660's absolute volume and mute on/off are empty stubs and it has no query; PJLink `SVOL` never replies (and `SVOL ?` turns the volume down); PJLink's audio mute shares one stored value with the laser blank (section 2, "Volume, mute"; R08 R1.1, R1.2, R1.5, R2.2, R2.3). The step half is forced by none of this: Control4's capability flags are separate and none asks for a read-back (AR section 5.3). | The projector's limits for the level half; the review (AR sections 4.2 and 5) for the narrowing, and the owner's "fully AV compliant to C4 best practices" together with the contract's reading of his reply 17 as yes to volume (Q8: a reading, not his reply; put to him in chat at 10:08 UTC, no reply) |
| D4 | A57, A58 | **The icon's style is not Control4's, narrowed on 2026-12-03.** The SDK asks for icons in Control4's house look, simplified vector artwork, so that they appear native. This driver's icon meets the template's rules in subject and function (the device's own shape and colours, simplified, centred, with a soft shadow, no text or logo, not a photo) and departs only in its style: a faceted low-poly figurine rendered as a raster, rather than Control4's smooth vector illustration. No title, lettering or logo of anyone appears in the images or their file names, in `driver.xml` or in any text the driver shows. | Not a limit of the projector: the owner's choice of the look (his choice of 13:05 EST, 2026-12-03, "go with round 2 icons", after four rounds, `icons-design.md` §7.1). The first D4, neo-noir pixel art in the likeness of a film's prop, which he asked for and for which he accepted the copyright risk, is withdrawn with that art, which he turned down. | The owner's choice (IC I10), recorded by the contract as a departure from the rule (see above); he was not asked to call it an exception |
| AF-D1 | A77, with A40 and A41 whose rule it follows | **No `NetConnect` after `SetBindingAddress`.** The SDK page recommends calling `NetConnect` after `SetBindingAddress`, without condition. This driver holds no Director connection on binding 6001: its own clients read `GetBindingAddress` at each exchange and every port flag is False, and a `NetConnect` would open exactly the connection v1 V4 forbids. | The projector's PJLink server is one thread with one command per connection and no timeout, so a socket Director holds there blocks every other client (section 2, "Transport rules"; R00, R08 R2.1, R3.1); the address-follow contract states the departure through v1 V4, and V4 rests on that same fact, so the two reasons are one (checked in the second pass). The cost of omitting the call was measured by Round 1 on OS 3.4.3 (2026-12-06, [`follow-enable-design.md`](follow-enable-design.md) §3 and §4.1, Discussion #80): K3b, without it, saw the Network page show every written address and `GetDeviceMAC` read the new host's MAC from the first read at 0.0 s, on both probe shapes; K3g, with a one-shot `NetConnect` and `NetDisconnect` on a harmless port, read `ONLINE` 7 ms after the call, and Composer showed no offline event after `NetDisconnect`. Had K3b needed the call, every write would end with that pair, v1 V4 would be amended and the departure withdrawn. | The contract (AF8, AF-D1); settled by Round 1 (2026-12-06, #77): K3b passed without `NetConnect`, so it stands, with K3g recorded beside it |
| D5 | A11 | **A d-pad hold on the `projector` proxy is a single press.** A `START_UP`, `START_DOWN`, `START_LEFT` or `START_RIGHT`, and the `START_` of every other held key, presses the key once and never starts a repeat; every `STOP_<direction>` the driver receives is logged ([`projector-driver-design.md`](projector-driver-design.md) L5). The manual says so in plain words. | The `projector` pages list `START_UP` and `START_RIGHT` and no `STOP_` for any direction (PP PJC; [`research/09-projector-proxy.md`](research/09-projector-proxy.md) §1.2, §4.1). A repeat started on a `START_` could then end only at the 10 s cap (`KEY_HOLD_MAX_MS`), up to 40 cursor moves in the projector's menu after the owner let go. | The 2.0 contract (§8, L5), from the owner's choice of the proxy; withdrawn in a later release if B4 shows `STOP_` arrives |
| D6 | A23 (the TV capability pages that A25 to A32 cite are read for the `projector` proxy by analogy) | **The TV capability names under the `projector` proxy.** The projector package declares 1.0's fallback frame item for item, with the capability names of the TV proxy's pages, and class `TV` on binding 5001 (A34) ([`projector-driver-design.md`](projector-driver-design.md) F2, F3). | The `projector` proxy has command and notification pages only, no capability pages (PP PJC, PJN; [`research/09-projector-proxy.md`](research/09-projector-proxy.md) §1.4, §2.4), so there is no documented name to use instead; one community projector-proxy driver uses the TV names (REPORTED, research 09 §2.4), and Control4's certified Epson projector drivers declare class `TV` (REPORTED, [`research/12-navigator-halo-icons.md`](research/12-navigator-halo-icons.md) §6). That Composer accepts them is ASSUMED. | The 2.0 contract (§8, "undocumented support"); the 2.0 beta's Composer read B2 is the check |
| D7 | A78, A24 | **The three HDMI audio inputs removed in an update, once.** 2.0 beta 5 removes the audio inputs 3000 to 3002 (class `HDMI`, named HDMI 1 to 3) from a device updated in place, and lowers `audio_consumer_count` from 4 to 1, which costs one controller reboot on the house. AV In's 3003 stays, and `SET_INPUT` still takes the old ids as HDMI 1 to 3 ([`hdmi-audio-design.md`](hdmi-audio-design.md) §2, §3). Every later update adds only. | Not a limit of the projector. An HDMI input carries the picture and the sound in one connection, and Snap One's own TV example (XML `15_common_xml/_34-connections.md`) gives its HDMI inputs no audio input; the update guide (FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`) says an update should only add connections, since a removal can break the project of an updated driver. Nothing in the house project was bound to them; a project elsewhere with a binding on them is the risk ([`hdmi-audio-design.md`](hdmi-audio-design.md) HL2). | The owner, 2026-12-06 (#68): "eliminate the 3 hdmi audio inputs, it is not usual to have that. hdmi is assumed to be both video and audio"; then, of the probe round planned first, "we don't use those": skipped, the install round reads Connections before and after. Recorded by the contract as a departure from the rule, as D2 and D4 are |

## 8. What changed on 2026-12-03

The owner's answers of that day and the four contracts that carry them
(sources: AR sections 4 to 9 and 11; PT sections 2 and 9; AF section 10; IC
section 9). Every row whose status or text changed is here once; the rows
that are not listed are as they were. "Pending" names the check the status
waits on. Entries marked "second pass" were changed after the first folding of
the same day, by the writers' open items and the completeness critic's gaps;
entries marked "third pass", by the recovery of the owner's numbered list and
the verifier's report.

| Row | Was | Is now | Why |
|---|---|---|---|
| A1 | Designed, pending K12 | same; the owner's confirmation added | He said `tv` unless the Composer check shows otherwise (his reply 13); AR section 4.6 answers his question about the two proxies |
| A3 | Departure D2 | same; D2 confirmed | The owner said yes to the guard (his reply 4) and to finishing an `ON` an update interrupted (replies 10 and 20: only a power-on resumes) |
| A4 | Departure D1, `ON` at the first answer pending Q1 | Departure D1; `ON` at the first contact plus `Power On Delay (s)`, cancelled never sent late | Q1 answered with the delay he asked for (his reply 3; PT2 to PT4) |
| A5 | Designed | Designed, pending PTK1, PTK2 (PTH2 for the numbers) | The moment `ON` counts is now the dealer's too; the delay no longer leans on the dealer-selectable clause of PP BP `_1` (PT section 9) |
| A6 | Designed, pending H23 | same; 32 = HDMI 2 seen; key spelling decided | The unit's answer of 2026-12-03; AR finding 5 |
| A7, A8 | Designed | same; held `INPUT_CHANGED`, longer deadline, `SET_INPUT` folds into a running `ON` | PT6, PT12, TR4 |
| A10 | Designed | same; `CONNECT_OUTPUT` logged only; `PASSTHROUGH` marked ASSUMED, K4 logs it (second pass) | AR finding 6; the completeness critic: no SDK page documents the command |
| A12 | Departure D3 | Designed, pending the audio gate (H30, H31, K19, K13) | Avoidable: Control4's flags are separate and ask for no read-back (AR section 5.3) |
| A13 | Designed (no `MUTE_CHANGED`) | Designed, pending the audio gate: `MUTE_CHANGED` after a discrete mute read back equal; `VOLUME_LEVEL_CHANGED` never | BP `_1` asks for a notification for each command received (A91); the audio criteria ARA1 to ARA4 of the amended v1 section 1.3 are one record per volume run or mute, `MUTE_CHANGED` only after a discrete mute written and read back equal, mute and blank never interleaving, and the new frames' `no_reply` never marking the 4660 server mute (defined in v1 section 1.3, V37, and checked against it in the second pass); counted with the gate, as its Status says; AR section 11's table groups it beside A27 as a row D3's level half touches, which is a grouping and not a Status (section 3.9) |
| A19 | Designed, pending K5 | pending K5 and PTK1 | A held `ON` may be ignored or may stop Director sending an `OFF` |
| A22 | Designed | same; K4 gains a case | A92 |
| A23 | Designed; "a control the driver can never confirm is not offered" read as Control4's | Designed; the wording is the checklist's own | AR section 5.3 |
| A24 | Designed, pending K13 | pending K13, K19; "first device" defined | The audio frame and its fallback are both tested; the frame is chosen before the first install; the first device is the first of the real driver anywhere, a dev-loop scratch device included (second pass) |
| A26 | Departure D3 | Designed, pending the audio gate | As A12; the receiver outranks the television in a receiver room, soundbar and amplifier rooms are K19's |
| A27 | Departure D3 | Departure D3, narrowed to the level half | Forced by the projector (R08 R1.5) |
| A28 | Departure D3; text said discrete mute is not on the TV pages | Designed, pending the audio gate; text corrected | PP TVCAP `_7-HASDISCRETEMUTECONTROL.md` exists; the missing TV pages are up/down volume and toggle mute (AR finding 9) |
| A29 | Designed (not declared) | Designed, pending H30 | The slider's pace is a step matter measured by H30. The review's table groups A29 beside A27 under D3's level half; its Status follows the gate, since no level is involved (section 3.9, "How A13 and A29 are counted") |
| A31 | Designed, pending K13, 1 audio provider | pending K13, 2 audio providers | 4001 declared now; `driver.xml` of 2026-12-03 still counts 1 and has no 4001, so the row describes the frame commit of V59, not yet the file (second pass) |
| A37 | Designed, pending K13 | same; HDMI-class inputs 3000 to 3002 to be proven first | A connection can never be removed |
| A38 | Designed, pending K13, 4001 left out | pending K13, 4001 declared now; the return path ASSUMED | Adding it later moves a count and costs a reboot; the receiver feeds the eARC port (AR section 4.4, Q-F); that audio can return to that model of receiver is assumed, and K20 reads the receiver's side, H30 listens (second pass). Two further points are assumed from general knowledge (ARC is negotiated over CEC while the owner's rule is that nothing relies on CEC; the AVR-X2600H may be ARC only); K20 and H30 record whether the sound returns with CEC off and whether the receiver names eARC or ARC, and a return that works only with CEC on is a finding for the owner, not something the session enables (v1 V53 wins) |
| A39 | Designed | same; the three classes kept under both frames | AR finding 3 |
| A40 | Designed, pending K1, K14 | same; names AF-D1 | AF section 10 |
| A42 | Designed | same; the owner's words added | Never IR (his reply 8); the only emitter is on a satellite EA3; decided only if H7 shows no network power-on |
| A54 | Designed, four actions | Designed, five actions | `Use This Address` (AF14) |
| A55 | Designed | same; one rewrite for four contracts | AR findings 1 and 2 |
| A57, A58 | Designed, pending Q11 | Designed, with departure D4 | The owner's art brief (IC); the declaration before any device exists; Navigator set held for K17. Second pass: the art follows his later decision, an icon that closely resembles the film's Voight-Kampff machine, neo-noir pixel art, the copyright risk his, with the coordinator's two rules (hand-authored pixels, no title or logo; told to him in chat at 06:33, no objection); "original, evoking, never a copy" is withdrawn; Q15 (his look) is open and never holds up the declaration (**superseded by the settling-pass rows below: Q15 is answered and the film likeness withdrawn**) |
| A57, A58 (settling pass) | as above, with D4 as a pixel-art likeness | Designed, with D4 narrowed to the faceted style; Q15 answered | The owner turned down the pixel art and chose round 2 of the renders on 2026-12-03 at 13:05 EST (`icons-design.md` §7.1, §9); the film likeness, its copyright risk and the coordinator's two pixel rules are withdrawn |
| A3, A76 (settling pass) | Designed, pending H7 (A76 also K16) | A3 designed; A76 pending K16 | H7 ran on 2026-12-03 (v1 V68): the off is the standby with one OK on its dialog, and Wake-on-LAN wakes the unit from every off |
| A59 | Designed (address by hand, never moved) | Designed, pending K3, K8, AFK1, K16 | The owner's yes to discovery and following; the contract AF1 to AF28 |
| A72 | Departure D2 | same; start-up may write the address of an armed device | Never a command to the projector (AFA4) |
| A73, A74 | Designed | same; hub goodbye, `awol.address` | AF18, AF28 |
| A76 | Designed, pending H7, K16 | same; K16 is a hard dependency of every search | AF section 2, F6 |
| A77 | Designed (not used in v1) | Designed, pending K3, K8, AFK1, K16, marked this project's reading | AF23; departure AF-D1 proposed |
| A78 | Designed, 4001 can be added | Designed, 4001 declared | Correction of the earlier claim |
| A80 | Designed | same; three more writable properties | PT2, PT7, AF13 |
| A88 | Not applicable | same; the search is now automatic | AF5 |
| A91 (new) | none | Designed, pending the audio gate | BP `_1`, first half |
| A92 (new) | none | Designed | Keep the wake for a lone `SET_INPUT`; K4's case may revisit it (AR finding 4) |
| D2 | Departure on rows A3 and A72, resting on his "answer 12" (words that were about refusing other AWOL lines); keep or drop open as Q20 | Departure on A3 and A72, resting on his reply 4, "yes", to ignoring an `ON` in the first 30 s after a controller restart while the projector is off; Q20 answered: keep | The numbered list of his questions was recovered (v1 section 13.1): reply 12 answered the refusal of other AWOL lines, reply 4 the guard (third pass) |
| D3 | A12, A26, A27, A28 | A27, and A12, A26 and A28 only if the gate fails | Narrowed |
| D4 (settling pass) | pixel-art likeness of a film's prop | the faceted style, narrowed | The owner's choice of 13:05 EST (see the A57, A58 row of the settling pass) |
| D4, AF-D1 | none | new | The icon style (the owner's); no `NetConnect` after `SetBindingAddress` (conditional). Second pass: D4 now says "closely resembles the prop", and section 7 records D2 and D4 as the owner's choices, with his words, which the contract records as departures from the rule (he was not asked to call them exceptions), D2 as still open to a plain keep-or-drop question, Q20 (third pass: D2 is answered, see the D2 row above) |
| Section 4.2, item 17 | said discrete mute is missing from the TV pages | corrected; item 18 added | AR finding 9 |
| Section 4.1, items 14 to 18 | none | new | The silent points the review found |
| Section 4.1, items 19 and 20 | none | new (second pass) | `PASSTHROUGH` is documented nowhere for a display; the receiver's return path for 4001 is unsourced |
| Sections 1, 3.9 and 7 | no ARA definition; D2 and D4 stated as decided | the ARA criteria named with their contract; the rule and the table reconciled; the counting of A13 and A29 recorded (second pass) and settled from the rows' statuses (third pass) | The writers' open items and the critic's gaps |
| Totals | 90 rows: 55, 19, 8, 8 | 92 rows: 51, 26, 7, 8, counted from the rows' statuses | See section 3.9 and the note under its totals |

## 9. What changed on 2026-12-04 (release 2.0)

The contract [`projector-driver-design.md`](projector-driver-design.md) (O1 to O5, P1 to P6, F1 to F5, N1 to N5, L1 to L7, §8) and its research notes 09
to 12. Every row whose status or text changed is here once.

| Row | Was | Is now | Why |
|---|---|---|---|
| A1 | Designed, pending K12: `tv` | Designed, pending B2: `projector`, in the new package `awol_ltv3500.c4z`; 1.0 keeps `tv` | The owner's decisions O1 to O3; a released driver can never change its proxy (FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`) |
| A11 | Designed, pending G1: holds repeat until `STOP_` or 10 s | Departure D5 on the `projector` proxy: one press | The projector pages document no `STOP_` (L5) |
| A23 | Designed | Departure D6: the TV capability names under `projector` | The projector proxy has no capability pages (F3) |
| A33 | Designed, pending K12, G1 | Designed, pending G1; no `<transports>` in 2.0's first build | K12 did not run; the frame is 1.0's (F3) |
| A34 | Designed, pending K12 | Designed, pending B2; class `TV` kept | F2, REPORTED from Control4's certified projector drivers |
| A46 | Designed, pending K12 | Designed, pending B3; the name unchanged | F1; the cutover's naming (§7, C1 and C8) |
| A57 | Designed, with D4 | same; the pair in the new package's first build | P6 |
| A58 | Designed, with D4; the Navigator set not shipped until K17 | same D4; the Navigator set declared in the new package's first build | F4, N1 to N5; a new driver's capabilities cost no reboot (research 12) |
| A60 | Designed, pending K12 | Designed, pending B2 | K12 did not run |
| A84 | Designed | same; a change of proxy is a new package too | O1 to O3, P1, P2 |
| A85 | Designed | same; each package keeps its file name, and the move from 1.0 is a cutover | T3, §7 |
| A86 | Not applicable | same; not for the project's own 1.0 package either | P5 |
| D5, D6 | none | new | §8 of the 2.0 contract |
| Section 5.2 | none | new: B1 to B4 | §9 of the 2.0 contract |
| Totals | 92 rows: 51, 26, 7, 8 | 92 rows: 50, 25, 9, 8 | A11 and A23 to Departure |

## 10. What changed for 2.0 beta 2 (2026-12-04)

The contract [`projector-driver-design.md`](projector-driver-design.md) §10 (E1 to E6), from the findings of the house
cutover to `v2.0-beta.1` (Discussion #49). Every row whose text changed is here once; no status changes.

| Row | Was | Is now | Why |
|---|---|---|---|
| A4 | Departure D1; `ON` at the first contact plus `Power On Delay (s)` | same, and from an `OFF` until it lands no `ON` is sent and the state reads only Turning Off and then Off | #47: an Off during or just after a power-on made Power State alternate between Turning Off and On (E1) |
| A15 | Designed: `SET_DEFAULT_INPUT` refused | same for one that names an input; one that names none (Composer's page load, `BINDING_ID 0`) logged at debug only, with no Last Action, and the Inputs row read again (E5) | #48.1: the refusal hid the real last action at every page load (E2) |
| A58 | Designed, with D4; the round-2 figurine | same D4; every size redrawn as a crisp, symmetric low-poly figure in two tones of dark grey | #50 (E6) |
| A67 | Designed | same; a 1.0 device named by its package, and no text that depends on Director reporting another device's address | #48.2 and #48.3 (E3, E4) |

## 11. What changed for 2.0 beta 3 (2026-12-05)

The contract [`projector-driver-design.md`](projector-driver-design.md) §11 (G1 to G4), from the house's issue #55
(build 50 held the projector's only PJLink session, and its property values were cut off at Composer's field) and
beta 2's review leftovers (#52). Every row whose text changed is here once; no status changes.

| Row | Was | Is now | Why |
|---|---|---|---|
| A51 | Designed, pending K2 | same; every read-only row fits Composer's field (65 characters and a width in an Arial-metric table, so a row in capitals is held too, both measured on the house's screenshot), checked by a spec with every variable part at its longest and every free-form name also in wide capitals, and the manual's tables give the meaning of each short text | #55: Last Action, Attention, Control Ports, Power-On Timing and Inputs were cut off (G3) |
| A67 | Designed | same; a 1.0 device is "1.0 device N" in Status and Attention, and Control Ports names a device by its id alone, to fit the field | #55 (G3) |
| Section 2, transport rules | (a fact table, no status) | same; a PJLink connection given up before its greeting carries `%1CLSS ?`, written before the greeting, so the projector answers and closes it itself ([assumed] from R08 R2.1, true of both fakes, not yet seen on the unit); a connection greeted at an address the binding has left carries only that read (AF8); every PJLink connection that carries a line is closed with flush (`Close(false)` drops a queued write, SDK `14_lua_tcp_client/_2-Close.md`) | #55 (G1, G2): the cause of the held session is [assumed] (a controller Close from a timer on a connection that read nothing keeping the socket) until K14's variant has run; beta 3 no longer depends on that Close |

## 12. What changed for 2.0 beta 5 (2026-12-06)

The contract [`hdmi-audio-design.md`](hdmi-audio-design.md) (HA1 to HA5, HL1 to HL7, HK1), issue #68, the owner's decision of
2026-12-06. Every row whose status or text changed is here once.

| Row | Was | Is now | Why |
|---|---|---|---|
| A6 | Designed, pending H23; the video and audio ids of each port one input | same; AV In has both ids, the HDMI rows a video id and an alias (3000 to 3002) that `SET_INPUT` still takes | HA4 |
| A24 | Designed, pending K13 and K19 | Departure D7, once: the count change under the house's device costs one reboot | HA2 |
| A31 | Designed, pending K13; 4 audio consumers | same; 1 audio consumer (3003) from beta 5 | HA2 |
| A35 | Designed; inputs 1000–1003 and 3000–3003 | same; inputs 1000–1003 and 3003 | HA1 |
| A37 | Designed, pending K13; 3000 to 3003 paired by name, the HDMI ones to be proven | same; the requirement read again (an HDMI input takes no audio input), 3003 only, pending K13 | HA1, HA3; XML `15_common_xml/_34-connections.md` |
| A78 | Designed | Departure D7, once | HA1; FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md` |
| K13 | the HDMI-class inputs 3000 to 3002 and the outputs, on both frames | AV In's 3003 and the outputs; the HDMI half withdrawn | HA1 |
| D7 | none | new | §4 of the contract |
| Totals | 92 rows: 50, 25, 9, 8 | 92 rows: 49, 24, 11, 8 | A24 and A78 to Departure |

## 13. What changed for 2.0 beta 6 (2026-12-06)

The contract [`follow-enable-design.md`](follow-enable-design.md) (its §7), issue #77, the owner's decision of
2026-12-06 ("Turn it on, then ship"): automatic address finding and following switched on, on controller software
Round 1 measured (2026-12-06, Discussion #80: every check passed). Only the status column of the rows below
changed, and departure AF-D1 is settled; the contract proposes no new departure.

| Row | Was | Is now | Why |
|---|---|---|---|
| A40 | Designed, pending K1, K14; names AF-D1 | same; AF-D1 stands: K3b passed without `NetConnect`, K3g recorded beside it | 6001 keeps every port flag False while the driver writes the address itself |
| A59 | Designed, pending K3, K8, AFK1, K16 | Built, pending Round 3: measured on OS 3.4.3 by Round 1 (K3b on both probe shapes, K3d, K8 route 1, K16, all passed); shown on the house by Round 3 | The flags ship on (`follow-enable-design.md` §4.2 row 1, the row Round 1 ended in) |
| A76 | Designed, pending K16 | Designed | K16 passed: the VM logged the controller's `%2SRCH` on UDP 4352 |
| A77 | Designed, pending K3, K8, AFK1, K16, marked this project's reading | Built, pending Round 3, on the same evidence; still this project's reading of the SDK (AF23) | As A59 |
| AF-D1 | proposed, conditional on K3g | settled: stands | K3b passed without `NetConnect`; K3g's one-shot call read `ONLINE` in 7 ms and was not needed |
| Totals | 92 rows: 49, 24, 11, 8 | 92 rows: 50, 23, 11, 8; A59 and A77 still wait on a named check (Round 3) | A76 to Designed; section 3.9's rule |
