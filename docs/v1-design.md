# v1 contract: the AWOL Vision LTV-3500 Pro driver (index)

> **Contract of version 1** (written 2026-12-02, amended 2026-12-03; built and merged; the hardware session ran
> 2026-12-03 and V68 settles what it measured). **This contract stays 1.0's:** `awol_projector.c4z` (build 40,
> the `tv` proxy). 2.0, the `projector` proxy, is [`projector-driver-design.md`](projector-driver-design.md), and
> where it differs it wins. **Amended 2026-12-06 by #68** ([`hdmi-audio-design.md`](hdmi-audio-design.md)): 2.0, from
> beta 5, declares no audio inputs 3000 to 3002 and `audio_consumer_count` 1 (departure D7 in
> [`c4-av-guidelines.md`](c4-av-guidelines.md)); the tables of section 3 below stay 1.0's, which the ledger spec reads.
> Every agent that builds against v1 works from this text; a change goes through the coordinator.
> The research is in [`research/00-summary.md`](research/00-summary.md); the issues are #2 (research), #8 (fake
> projector), #10 (v1).

Cut on 2026-12-08 (#85): the contract was one 467 KB file. It is now these files, each read on its own;
**read the index below, then only the file that holds the section you need.** The amendment passes, the hardware
session (11.5), the work split (12) and the owner's questions (13) are history in
[`archive/v1-design-history.md`](archive/v1-design-history.md), which agents do not read unless a brief says so.

## File map

| Sections | File |
| --- | --- |
| index, order of precedence, marks, section 3 (the release-1 frame: the tables `tests/spec/ledger_spec.lua` reads) | this file |
| 1 purpose, what "lands" means, acceptance criteria AC1 to AC9 and PTA/AFA/ARA, non-goals | [`v1-acceptance.md`](v1-acceptance.md) |
| 2 decisions V1 to V32 (with every amendment line) | [`v1-decisions-a.md`](v1-decisions-a.md) |
| 2 decisions V33 to V50 | [`v1-decisions-b.md`](v1-decisions-b.md) |
| 2 decisions V51 to V68 | [`v1-decisions-c.md`](v1-decisions-c.md) |
| 4.1 to 4.8 layout, tcp_tx, pjlink, k01, config, transport, queue, power | [`v1-modules-a.md`](v1-modules-a.md) |
| 4.9 to 4.19 wol, inputs, keys, picture, identity, listener, store/texts/surface, proxy, actions, driver.lua, flows | [`v1-modules-b.md`](v1-modules-b.md) |
| 4.20 to 4.26 delays, readiness, power_hold, address, finder, hub, avmt/volume, icons | [`v1-modules-c.md`](v1-modules-c.md) |
| 5 wire contracts, 6 state machines (6.4 constants and switches) | [`v1-wire-state.md`](v1-wire-state.md) |
| 7 failure and lifecycle (7.1, 7.2, 7.4), 8 Control4 guidelines, 9 migration | [`v1-failures.md`](v1-failures.md) |
| 10 the Composer surface (status, Last Action, Attention, texts) | [`v1-surface.md`](v1-surface.md) |
| 11.1 to 11.4 testing (fake runtime, fake projector, specs, dev-loop checks) | [`v1-testing.md`](v1-testing.md) |
| 7.3, 11.5 hardware session and its results (H, K, C checks), 12 work split, 13 owner questions and answers, the passes | [`archive/v1-design-history.md`](archive/v1-design-history.md) |

Three kinds of statement: **Settled** (built as written); **Pending** (built behind a named switch or constant in
`src/awol_ltv3500/projector/config.lua` with a stated default; the check that settles it and what changes either
way are named); **left out of release 1 unless settled** (anything a first device on the house would freeze for good:
a capability, a connection, a programming LIST item).

## Decision index

The letter in brackets is the file that holds the row, in full, with its reason, source and status.

- **V1** One driver (Settled) [a]
- **V2** Proxy `tv` on binding 5001 (Pending K12) [a]
- **V3** Minimum OS 3.3.0 (Settled) [a]
- **V4** The driver owns every connection (Pending K1, K2, K14) [a]
- **V5** TCP 4352: one line per connection (Settled) [a]
- **V6** TCP 4660: one kept connection (Pending H6, H21) [a]
- **V7** Reads come from PJLink only; actions follow a route table (Pending H4/K11, G1, G6, H21 ) [a]
- **V8** Power-on = Wake-on-LAN, then readiness, then the input (Settled) [a]
- **V9** Power-off: the central pending decision. Both paths are built (Settled by H7 on 2026-12-03 ) [a]
- **V10** Power truth is reachability plus the projector's own datagrams (Settled) [a]
- **V11** Input (Settled) [a]
- **V12** Navigation keys (Settled) [a]
- **V13** Laser blank (Settled) [a]
- **V14** No picture presets in v1 (Settled) [a]
- **V15** No volume or mute in v1 (Settled for v1) [a]
- **V16** Identity is the MAC (Settled) [a]
- **V17** One place for the address (Settled for v1) [a]
- **V18** UDP 4352 listener (G7 ran on 2026-12-03 (C12, t) [a]
- **V19** Polling (Settled) [a]
- **V20** Start-up is silent (Settled (owner question Q6 c) [a]
- **V21** Notify the truth only (Settled, with owner question) [a]
- **V22** PJLink password (Settled) [a]
- **V23** The never-send list (Settled) [a]
- **V24** `Power Off Method` (H7 ran on 2026-12-03 and its) [a]
- **V25** A small programming surface (Settled, except the LIST ite) [a]
- **V26** Persistence (Settled) [a]
- **V27** Migration (Settled) [a]
- **V28** Debug Mode (Settled) [a]
- **V29** Connections (Settled except the audio con) [a]
- **V30** Navigator transports (Pending K12, G1) [a]
- **V31** An `ON` in the first `STARTUP_REPLAY_MS` after a Director start, while the projector is off, does no (Answered by the owner (his a) [a]
- **V32** The icon (Owner question Q11 before th) [a]
- **V33** Power-on timing is `power-timing-design.md` (Settled as V38 to V44 amend ) [b]
- **V34** Finding and following the address is `address-follow-design.md` (Settled as V46 to V50 amend ) [b]
- **V35** The icon is `icons-design.md` (Settled as V55, V57 and V58 ) [b]
- **V36** Audio is `av-compliance-review.md` section 5 (Gated by V51) [b]
- **V37** Acceptance criteria (Settled) [b]
- **V38** The report delay holds only the proxy `ON` that answers a Control4 `ON` that woke the projector (Answered 2026-12-03, about 0) [b]
- **V39** Which delay properties ship (Pending PTK1, PTK2 (part A, ) [b]
- **V40** Release, cancel, and what the proxy is told after a cancelled hold (Settled) [b]
- **V41** Readiness (Settled by PTH2 on 2026-12-0) [b]
- **V42** The input step (Settled by PTH2 on 2026-12-0) [b]
- **V43** A revert after a landing (PTQ5) (Settled) [b]
- **V44** Signal and the timing row (Settled) [b]
- **V45** Start-up guard D2 and the lone `SET_INPUT` (A92) (Kept as his choice (his answ) [b]
- **V46** Address, adoption and following (Settled) [b]
- **V47** How follow and the hold meet (AF27, PE8) (Settled) [b]
- **V48** K3 is measured on both probe shapes (Settled) [b]
- **V49** The hub and the 4352 listener (AF18) (Settled) [b]
- **V50** Search dependency and ownership (Settled) [b]
- **V51** The audio gate and the frame (Pending H30 (ran in part: on) [c]
- **V52** Volume, mute and the shared AVMT value (Settled) [c]
- **V53** Audio connections, eARC and transport health (Settled) [c]
- **V54** The Control4 guidelines (§8) (Settled) [c]
- **V55** The icon pair is declared in the first build of the real driver installed anywhere (Settled) [c]
- **V56** The Navigator set (Settled) [c]
- **V57** Superseded in part the afternoon of 2026-12-03 (`icons-design.md` §8, I8) (Settled) [c]
- **V58** Likeness, hand-authoring and naming: withdrawn the afternoon of 2026-12-03 (Withdrawn) [c]
- **V59** The frame lands in one coordinator commit, the first code commit of pull request 1, right after the (Settled) [c]
- **V60** Property order (Settled) [c]
- **V61** Architecture: files and seams (Settled) [c]
- **V62** `driver.lua` wiring (§4.18) (Settled) [c]
- **V63** The fakes (Settled) [c]
- **V64** The probes (Settled) [c]
- **V65** The session (Settled) [c]
- **V66** Texts and the Documentation tab (Settled) [c]
- **V67** GitHub, pull requests, changelog and agents (Settled) [c]
- **V68** The settling contract (2026-12-03, issue #30), from the hardware session of 09:31 to 11:20 EST (§11 (Settled for the checks that ) [c]

## Precedence, numbering and the fold (2026-12-03)

Four documents of 2026-12-03 sit beside this contract. They **stay the
contracts for their topics**; this file is amended **by reference**: it says
what they decide, folds in place only the tables that machines read, and gives
each document a pointer row in §2.

| Document | Topic | What it adds | Pointer row |
| --- | --- | --- | --- |
| [`power-timing-design.md`](power-timing-design.md) (`PT`) | the report delay, readiness, the input step, the timing row | PT1 to PT13, TR1 to TR6, PE1 to PE28, PTA1 to PTA7, PTH1 to PTH3, PTK1, PTK2, PTQ1 to PTQ5 | V33 = PT1 to PT13 |
| [`address-follow-design.md`](address-follow-design.md) (`AF`) | finding the address, adoption, following, the switch, the action, the record, the hub | AF1 to AF28, the cases DS, FW, CT, MD and FM, AFA1 to AFA6, AFK1, AFH1, AFC1, AQ1 to AQ8, departure AF-D1 | V34 = AF1 to AF28 |
| [`icons-design.md`](icons-design.md) (`IC`) | the device icon | I1 to I11, O1 to O5, K17, departure D4 | V35 = I1 to I11 + K17 + D4 |
| [`av-compliance-review.md`](av-compliance-review.md) (`AR`) | audio (volume and mute), the pass over the build, the verdicts on the A rows | its section 5, findings 1 to 14 of its section 9, A91, A92, H30, H31, K19, Q-A to Q-G | V36 = audio (review section 5, A91, A92, H30, H31, K19) |

**Where texts differ, the order is:**

1. the decision set of 2026-12-03 as recorded in §2 (V37 to V67), in §11.5 (the
   hardware session, whose rules V41 and V65 fix) and in §13;
2. for the report delay, readiness, the input sequence and the timing row,
   `power-timing-design.md`; for the address, the switch, the record and the
   hub, `address-follow-design.md`; for audio and for its A-row verdicts,
   `av-compliance-review.md` section 5 and its verdicts; for the icon,
   `icons-design.md`;
3. this file's earlier text.

**Numbering.** Every id a sibling document adds carries its prefix and is
permanent: it is never renumbered, here or there. v1's own numbers (V, AC, H,
K, C, Q and A) stay as they were. `P<n>` on its own is a work part of §12.2
("agent P17"); a case of `edge-cases-projector.md` is always written "EP P17" and
an art rule of `icons-design.md` §6 "IC P14", so the three never meet bare. This
file adds V33 to V67 (§2), ARA1 to ARA4
(§1.3), H30, H31, K17, K19 and K20 (§11.5) and Q14 to Q20 (§13; Q20 is answered, by his answer 4). The first drafts'
collisions (V33 to V37, AC11 to AC14, H26 and K17, each claimed more than once)
are gone, because the revised contracts prefix everything they add; the
"ledger the coordinator must resolve" of `av-compliance-review.md` section 10
is **stale**: K17 is the icon check alone, and H30, H31, K19, A91 and A92 are
final as that review defined them (A91 and A92 as redefined there). Renumbering
would rewrite four documents, the specs, the code comments and the issues for
nothing.

**What is edited in place.** Only the tables that machines read: §3.1 to §3.10
(`tests/spec/ledger_spec.lua` parses them by heading, so the frame must live in
this file), §6.4 and §11.5. Everywhere else this file keeps its earlier text and
marks the change **Amended 2026-12-03**, with the V-number; the amendment wins
by the order above. Nothing is deleted, so section numbers and the citations in
code, specs and the manual stay valid.

## Marks, sources and check names

Projector facts carry the fake projector's marks: **UNIT** (seen on the
owner's unit), **FW** (read in AWOL's public firmware, build 20250506, the
build the unit runs), **DOC** (AWOL's own documents and drivers), **SPEC**
(the PJLink specification as `03` describes it), **REPORTED** (a third
party), **ASSUMED** (our inference). Control4 facts carry **SDK** with the
reference file, or **HOUSE** (measured on this controller by the owner's Hue
or Modern Forms project).

| Key | Source |
| --- | --- |
| `00` … `05` | [`research/00-summary.md`](research/00-summary.md), [`01-vendor-docs.md`](research/01-vendor-docs.md), [`02-existing-drivers-teardown.md`](research/02-existing-drivers-teardown.md), [`03-pjlink-wol.md`](research/03-pjlink-wol.md), [`04-platform-community.md`](research/04-platform-community.md), [`05-control4-side.md`](research/05-control4-side.md) |
| `08` | [`research/08-firmware-reread.md`](research/08-firmware-reread.md), the firmware re-read of 2026-12-02 (`FP` R1–R3). **Where it differs from `00` or `04`, `08` wins**: port 4660 has no reachable query, its absolute volume and mute on/off rows are stubs, its picture-preset rows have no handler, and key 202 does nothing |
| `EP` | [`edge-cases-projector.md`](edge-cases-projector.md): cases A1–A9, S1–S7, P1–P18, T1–T12, N1–N8, R1–R7, AU1–AU8 (P17, P18, R7 and AU1–AU8 added 2026-12-03; cited as "EP P17", never bare, because agent P17 of §12.2 is a work part); checks H1–H20; questions Q1–Q6 |
| `EC` | [`edge-cases-control4.md`](edge-cases-control4.md): cases L1–L18, N1–N12, R1–R19, P1–P10, M1–M10, T1–T9, X1–X8; checks K1–K12; questions Q1–Q4; its section 14 (added 2026-12-03) gives the decision for every case that changed and indexes the cases the sibling contracts added (CT, MD, PE) |
| `AV` | [`c4-av-guidelines.md`](c4-av-guidelines.md): items A1–A92 (A91 and A92 added 2026-12-03) |
| `FP` | [`fake-projector-design.md`](fake-projector-design.md): rules (PJ1, K3, PW2 …), switches (§1.7), faults (§5), read-only probes C1–C14, state-changing checks G1–G9, firmware research R1–R3 |
| `PT` | [`power-timing-design.md`](power-timing-design.md): decisions PT1 to PT13, truth rules TR1 to TR6, cases PE1 to PE28, criteria PTA1 to PTA7, hardware checks PTH1 to PTH3, Composer checks PTK1 and PTK2, questions PTQ1 to PTQ5 |
| `AF` | [`address-follow-design.md`](address-follow-design.md): decisions AF1 to AF28, the cases DS, FW, CT, MD and FM, criteria AFA1 to AFA6, checks AFK1, AFH1, AFC1 and K3a to K3g, questions AQ1 to AQ8, departure AF-D1 |
| `AR` | [`av-compliance-review.md`](av-compliance-review.md): section 5 (audio), findings 1 to 14 (§9), the A-row verdicts (§11), checks H30, H31 and K19, questions Q-A to Q-G |
| `IC` | [`icons-design.md`](icons-design.md): decisions I1 to I11, the art rules O1 to O5 (their old "original, never a copy" wording is superseded by V58 and already rewritten in that document), the Composer check K17, departure D4 |
| `SC` | [`scaffold-design.md`](scaffold-design.md) |
| `API x/y`, `FUND x/y`, `XML x/y`, `PP x/y` | `~/c4-tools/reference/docs-driverworks-{api,fundamentals,xml,proxyprotocol}/source/includes/x/y.md` |

**Checks.** H1–H20 are `EP` §9's; K1–K12 are `EC` §12's; C1–C14, G1–G9 and
R1–R3 are `FP` §8's. This contract adds **H21–H25** (projector) and
**K13–K16** (Composer and controller), defined in §11.5. The amendments of
2026-12-03 add **H30** and **H31** (volume and mute on the unit), **K17** (the
icon in Composer), **K19** (audio in Composer), **K20** (the receiver's side of the eARC output), **PTH1–PTH3** and **PTK1,
PTK2** (power timing), **AFK1**, **AFH1**, **AFC1** and the lettered steps
K3a–K3g and K3r (the address; K3, K8 and K9 are strengthened), also defined in
§11.5. K18 is withdrawn, H26–H29 are not used, and `FP`'s G9 (`%2SVOL`) is
retired: the volume path is the 4660 step. One numbering only:
the guidelines' own probe table (`AV` §5) numbers R00's list H1–H5; those map
to this numbering as AV-H1 = H1 + H7b, AV-H2 = H7, AV-H3 = G1 + H15 + G4 +
H22, AV-H4 = H4, AV-H5 = K9.

**Placeholders only** (`SC` §2.2): projector 10.0.2.160 (moved 10.0.2.161),
controller 10.0.2.10, receiver 10.0.2.170, VM 192.0.2.7, MAC
`00:00:5e:00:53:01` (another unit `00:00:5e:00:53:02`), password
`TEST-PASSWORD-NOT-REAL`, "Example Room". The driver's texts say it speaks
the PJLink protocol; they never claim compliance or use the logo. The
firmware's debugging service is not a control channel and appears nowhere in
the driver.

## 3. The release-1 frame

What the first device on the house freezes (`EC` §11). **Final** = written
as below; **pending** = its check must settle it before the first install,
or it is left out (where adding later is possible) as the row says.

**Amended 2026-12-03 (V59):** the tables of §3.1 to §3.10 are the release-1
frame as the build carries it before the checks, edited in place; each changed
row says which pending check decides it. The two audio frames are in §3.12,
the messages between devices in §3.13, and the new reason keys, the pending
markers and what is unchanged in §3.14. The frame lands in one commit with
`driver.xml`, the ledger fixture and the two specs (V59), or the ledger stays
red.

### 3.1 Header (`driver.xml`)

| Element | Value | Status |
| --- | --- | --- |
| file | `awol_projector.c4z` | final |
| `<name>`, `<model>`, `<manufacturer>`, `<creator>`, `<copyright>` | as the scaffold (`SC` §2.1): "AWOL Vision LTV-3500 Pro (community)", "LTV-3500 Pro (community driver, local network)", "AWOL Vision", `c4-awolvision-driver`, the owner's Apache line with "Not affiliated with AWOL Vision or Snap One" | final |
| `<control>` / `<controlmethod>` / `<driver>` | `lua_gen` / `IP` / `DriverWorks` | final |
| `<composer_categories>` | `Audio/Video` (XML `15_common_xml/_100-composercatagories.md`) | final |
| `<combo>` | removed (the scaffold's combo driver was never installed) | final |
| `<minimum_os_version>` | `3.3.0` | final |
| `<script jit="1" file="driver.lua"/>` | jit stays 1 for good (FUND `7_driverworks_and_luajit/_1-OS3LUAJIT.md`) | final |
| `<documentation file="www/documentation.html"/>` | | final |
| `<proxies>` | `<proxy proxybindingid="5001" primary="True" name="AWOL LTV-3500 Pro">tv</proxy>` | pending K12 (V2); the name is short and differs from the stock driver's "AWOL Projector" (`AV` A46) The proxy element also carries the icon attributes of the next row (V55). |
| icons | `<small image_source="c4z">images/devices_sm/awol_projector_16.png</small>` and `<large image_source="c4z">images/devices_lg/awol_projector_32.png</large>` right after `<version>`; on proxy 5001 the three attributes `image_source="c4z"`, `small_image="images/devices_sm/awol_projector_16.png"` and `large_image="images/devices_lg/awol_projector_32.png"`, written after `name` (the `<proxies>` row above keeps the form the ledger parses). Replaces the comment "No icons in v1 … PENDING Q11" | final in what is declared (V55: in the first build of the real driver installed anywhere, placeholder art allowed for the first merge; no controller reboot); the art is the owner's choice of 13:05 EST (Q15 answered: round 2 of the renders, the projector itself) |
| `navigator_display_option`, `display_icons` | not declared; added inside `<capabilities>` only if K17 shows Navigator uses the Navigator set (costs one reboot); the five `experience_<size>.png` files ship only then | pending K17 (V56) |
| `<config>` | `<power_delay>` and `<power_command_delay>` not declared, unless PTK2 shows Director honours them for this device type; decided before the first install | pending PTK2 (V39) |

### 3.2 Capabilities

| Capability | Value | Status |
| --- | --- | --- |
| `has_discrete_input_select` | True | final (FW `INPT`) |
| `has_toad_input_select` | False | final (`AV` A32) |
| `has_audio` | False | pending H30, H31, K19, K13 (V51): False is the fallback frame the build carries; True in the audio frame of §3.12 if the gate passes |
| `has_up_down_volume_control` | False | pending H30, K19 (V51): True in the audio frame |
| `has_discrete_mute_control`, `has_toggle_mute_control` | False | pending H31, K19 (V51): True in the audio frame (discrete False if K19 picks toggle only) |
| `has_discrete_volume_control` | False | final (no channel sets or reads a level, `08` R1.5; D3's level half, forced) |
| `throttled_vol_ms_rate` | not declared | pending H30 (V51): the value H30 measures, never below 200, else undeclared |
| `has_discrete_channel_select`, `has_channel_up_down`, `requires_channel_after_input`, every bass, treble, balance and loudness flag | False | final (`AV` A30) |
| `video_consumer_count` | 4 | final |
| `audio_consumer_count` | 4 | pending K13 (V29, V53) |
| `audio_provider_count` | 2 | pending K13 (V53): 4001 is declared now, so 2; K13 checks its class |
| `video_provider_count` | 0 | final |
| `has_feedback` | not declared | final (`AV` A32) |
| `<transports>` | not declared | pending K12 + G1 (V30) |

**Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** this table stays 1.0's. 2.0 from beta 5 declares
`audio_consumer_count` 1 (AV In's 3003 only), its other capabilities as above.

### 3.3 Connections

| Id | Type | Name | Class | Consumer | Notes | Status |
| --- | --- | --- | --- | --- | --- | --- |
| 5001 | 2 proxy | AWOL LTV-3500 Pro | `TV` | False | | pending K12 |
| 6001 | 4 network | Projector Network | `TCP`, ports 4352 and 4660, each with `auto_connect`, `monitor_connection`, `keep_connection` and `keep_alive` False and `suppress_connection_events` True; no delimiter | True | the address only (V4) | pending K1 |
| 1000 | 5 video | HDMI 1 | `HDMI` | True | `proxybindingid="5001"` | final |
| 1001 | 5 video | HDMI 2 | `HDMI` | True | the eARC port (DOC `01` §1.4) | final |
| 1002 | 5 video | HDMI 3 | `HDMI` | True | | final |
| 1003 | 5 video | AV In | `COMPOSITE` | True | | final |
| 3000–3002 | 6 audio | HDMI 1, HDMI 2, HDMI 3 | `HDMI` | True | paired by name with 1000–1002 (`AV` A37); routing only, no projector volume in v1 | pending K13, default included on both audio frames (V53) |
| 3003 | 6 audio | AV In | `STEREO` | True | paired with 1003 | pending K13, default included on both audio frames (V53) |
| 4000 | 6 audio | Optical Out | `DIGITAL_OPTICAL` | False | first audio output at 4000 (PP `30.5_tv_proxy_events/_0-HEADER.md`) | pending K13, default included on both audio frames (V53) |
| 4001 | 6 audio | HDMI 2 eARC Out | `HDMI` [assumed] | False | the projector's HDMI 2 is its eARC port (DOC); that the receiver's output feeding it can carry the return is ASSUMED (K20); declared now because adding it later changes a capability count and costs a reboot (V53); a 4001 that K20 shows cannot work is dropped before the first install | pending K13: the class; pending K20: the receiver's side |
| 7000 | 7 room | Room Selection - Output | `VIDEO_SELECTION`, `AUDIO_SELECTION`, `AUDIO_VOLUME` | False | id 7000 for auto-binding (PP `116_proxy_and_protocol_best_practices/_2-AUTOBINDINGSANDTVDRIVERS.md`); keeps all three classes in both audio frames (V53) | final |

The class names `HDMI`, `COMPOSITE`, `STEREO`, `DIGITAL_OPTICAL`, `TCP` and
the room classes are those of the TV example in XML
`15_common_xml/_34-connections.md`.

**Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** this table stays 1.0's. 2.0 from beta 5 declares no
3000 to 3002: the example cited above gives its HDMI inputs no audio input of their own and pairs one only
with its composite input, as 3003 is here. Every other row is 2.0's too.

### 3.4 The input table

Programming and pathing name inputs by binding id, so this table is frozen.

| Video id | Audio id | Name | PJLink code | 4660 frame id | Status |
| --- | --- | --- | --- | --- | --- |
| 1000 | 3000 | HDMI 1 | `31` | `input_hdmi1` (`k01sB014`) | 31 was set over PJLink and read back, and `k01sB014` selects HDMI 1 and reads back (UNIT, 2026-12-03, V68); the port label is the firmware's (FW, `04` Q11) |
| 1001 | 3001 | HDMI 2 | `32` | `input_hdmi2` (`k01sB024`) | 32 is HDMI 2 on this unit (UNIT: `INPT ?` answered 32 every time while the receiver's input was showing, and, with Default Source on HDMI 2, at the first answer of the timed wakes, C8 to C10; in the earliest-set boots the first PJLink line was already a set, so that read was not made in every wake); `k01sB024` selects it and reads back (UNIT, 2026-12-03) |
| 1002 | 3002 | HDMI 3 | `33` | `input_hdmi3` (`k01sB034`) | `%1INST` lists 33 (UNIT); the port label stays ASSUMED (FW) until the session record says it was read, H23 |
| 1003 | 3003 | AV In | `34` | `input_av` (`k01sB001`) | `%1INST` lists 34 (UNIT); the port label stays ASSUMED (FW) until the session record says it was read, H23 |

If H23 shows another order, the codes move between rows; the binding ids and
names never move (they follow the back panel). `INPT ?` answers outside this
table: `0` (LiveTV on another source) reads "Other source" (variable
`Other`), `ERR3` reads "Android home or app". An input that could not be read
is "Unknown" on the Current Input row and in the variable; the reason goes to
Last Action.

**Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** this table stays 1.0's. In 2.0 from beta 5 the Audio
id of HDMI 1 to 3 (3000 to 3002) is no connection: `projector/inputs.lua` keeps each as its row's `alias`,
which a `SET_INPUT` may still name and which selects that HDMI input; AV In keeps 3003 as a declared audio
input. The binding ids, names and codes do not move.

### 3.5 Properties, in this order

Writable rows are frozen in name and type; read-only rows may change later
(`EC` P5). Exact texts in §10. **Amended 2026-12-03 (V60):** rows 17 to 20 are
appended after Inputs and before the DEV-ONLY row, none of v1's rows moves,
and the writable rows are frozen in name, type **and range** at the first
install.

| # | Name | Type | Values | Writable |
| --- | --- | --- | --- | --- |
| 1 | Driver Version | STRING | `<build>`, `<build>-dev`, or the OS refusal text | no |
| 2 | Debug Mode | LIST | `Off` (default), `On` | yes |
| 3 | Status | STRING | §10.1 | no |
| 4 | Last Action | STRING | §10.2 | no |
| 5 | Attention | STRING | §10.3; `None` when nothing needs the owner | no |
| 6 | Power State | STRING | `Unknown`, `Off`, `Waking`, `Starting`, `On`, `Turning Off`, `Not Answering` | no |
| 7 | Current Input | STRING | `HDMI 1` … `AV In`, `Android home or app`, `Other source`, `Unknown`, with "(since hh:mm)" | no |
| 8 | Picture | STRING | `Shown`, `Blanked by Control4 at 21:02`, … (§10.4) | no |
| 9 | Control Ports | STRING | per server: PJLink, 4660, UDP 4352 (§10.4) | no |
| 10 | Projector | STRING | model, firmware, the projector's own name | no |
| 11 | Projector Address | STRING | mirror of 6001's address, which stays its first token; then `(not moved automatically)` for a pending address, or the whole text `none` (armed) or `none (stopped)` (AF28) | no |
| 12 | MAC Address | STRING | the MAC in use, and how it was learned | no |
| 13 | MAC Address Override | STRING | empty, or a typed wired MAC | yes |
| 14 | PJLink Password | STRING with `<password>true</password>` (FUND `15_composerpro_interface_into_the_sdk/_1-PROPERTIES.md`) | empty by default | yes |
| 15 | Found Projectors | STRING | Find Projector's result, each answer with its class (§10.4) | no |
| 16 | Inputs | STRING | `HDMI 1: <bound source> · HDMI 2: nothing bound …` from `C4:GetBoundProviderDevice` (API `32_serial_network_device/_4-GetBoundProviderDevice.md`) | no |
| 17 | Find And Follow Address | LIST | `On` (default; an empty value reads On), `Off` | yes |
| 18 | Power On Delay (s) | RANGED_INTEGER | 0 to 120, default 0, whole seconds | yes; pending PTK1 (V39); the range too (§6.4) |
| 19 | Input Switch Delay (s) | RANGED_INTEGER | 0 to 60, default 0, whole seconds | yes; pending PTK2 (V39); the range too, PTH2 (§6.4) |
| 20 | Power-On Timing | STRING | default `No power-on seen since the driver started`; then the stage times of the last boot watched (§10.4) | no |
| — | Power Off Method | LIST | `Standby (like the remote)`, `Full shutdown (PJLink)` | yes; only if H7 shows a wake from both offs (V24) |
| — | Dev Server | STRING | the dev loop (DEV-ONLY block) | dev builds only |

**Amended 2026-12-03 (V39, V46, V60).** The two delays are whole seconds, read
**once**, when a Control4 `ON` is received, and kept in the intent; an empty or
non-numeric value (a fresh device's table at its first init, `EC` F28) reads as
0, a number outside the range clamps to it and a decimal floors
(`delays.lua`, §4.20); neither delay has a property handler. The properties
carry a `<tooltip>` (the XML reference has no `<description>` for a property or
an action, address-follow F21). The delay tooltips are those of power-timing
§5.1: for `Power On Delay (s)`, "Seconds after the projector first answers, in a
power-on Control4 started, before Control4 is told it is on. 0 tells Control4
at once. Raise it only if something in the room needs the projector to count as
on later. The Power State row and the Powered On event do not wait."; for
`Input Switch Delay (s)`, "Extra seconds to wait, after the projector takes
commands, before the driver switches its input in a power-on. 0 switches as soon
as a read shows the switch is needed." The tooltip of `Find And Follow Address`
says what it switches (proposed wording: "On: the driver looks for the projector
on the network when this device has no address, and follows it to a new address.
Off: no search, no check and no change of the address. An address changed here
under Connections is never overwritten."). **The ledger reads rows 1 to 20
above; rows 18 and 19 are in the XML from the first build, marked PENDING PTK1
and PTK2 there, so the ledger compares their type, range and default** (V59). **Their ranges stay open until the settling PR:** PTK1 (its longest N is 90) and PTH2 (the measured boots and landings) may still change the maxima, the settling PR re-confirms them, and only then are the rows frozen (§6.4). If PTK1 lands in outcome 3 (V39), row 18 becomes `Powered On Delay (s)` with the same type, range and default.

### 3.6 Actions (free to change later)

All with `sort_order`, each unique (`AV` A54).

| Order | Name | Command | What it does |
| --- | --- | --- | --- |
| 0 | Test Connection | `TestConnection` | One read on each server, the identity check, and a summary in Last Action; reads only. |
| 1 | Find Projector | `FindProjector` | One broadcast `%2SRCH`; for 5 s collects `%2ACKN` replies, reads each unclaimed one (`CLSS ?`, `SVER ?`, `INF2 ?`, never a digest), writes Found Projectors (address, MAC and class of each, this device's MAC marked) and sets the offer for Use This Address. Never writes the address. |
| 2 | Use This Address | `UseThisAddress` | Writes the address of the offer (the projector that announced itself with the MAC in use and was held back by a gate, or the one eligible candidate of the last Find Projector, younger than 10 minutes) after reading it again; refuses another projector's MAC and another device's address. No ARP confirmation and no automatic undo: it is the dealer's decision. |
| 3 | Use This Projector | `UseThisProjector` | Accepts the projector answering at the address as this device's: learns its MAC, keeps the old one in history, clears the hold. |
| 4 | Use Previous Projector | `UsePreviousProjector` | Restores the previous MAC from history (undoes the action above, or a first learning). |

### 3.7 Events (ids final)

Each description carries `NAME`; ids from 1, `sort_order` equal to the id
(XML `40_events_xml/`, FUND `12.5_Events/_10-SORTINGEVENTSINCOMPOSERPRO.md`).
Fired with `C4:FireEventByID` (API `7_event/_4-FireEventByID.md`).

| Id | Name | Fires when |
| --- | --- | --- |
| 1 | Powered On | the projector became ready (state On) after being off, by any cause |
| 2 | Powered Off | silence confirmed after the projector was on, by any cause |
| 3 | Turned On Outside Control4 | with 1, when no Control4 `ON` was being carried out |
| 4 | Turned Off Outside Control4 | with 2, when no Control4 `OFF` was being carried out |
| 5 | Power On Failed | a Control4 `ON` ended without the projector answering, or without its input confirmed |
| 6 | Power Off Failed | a Control4 `OFF` ended with the projector still answering |
| 7 | Input Changed | a read-back shows a different input than the last one shown (by any cause) |
| 8 | Command Failed | any other Control4 command ended failed, or was refused for a fault (§1.2): an input outside a power-on, a Picture Blank, a key |
| 9 | Needs Attention | a line was added to the Attention row |
| 10 | Attention Cleared | the Attention row became `None` |

### 3.8 Variables (order final)

Added in `OnDriverInit` in this order (API `36_variable/_1-AddVariable.md`;
FUND `28_api_specific_info/_2-DRIVERINIT.md`), read-only, seeded from the
persisted last values so a start shows no change (`EC` T9).

| Order | Name | Type | Values |
| --- | --- | --- | --- |
| 1 | POWER_STATE | STRING | the Power State words of §3.5 |
| 2 | IS_ON | BOOL | `1` in Starting and On, else `0` |
| 3 | CURRENT_INPUT | STRING | `HDMI 1`, `HDMI 2`, `HDMI 3`, `AV In`, `Android home or app`, `Other`, `Unknown` |
| 4 | PICTURE_BLANKED | BOOL | the stored blank as Control4 last set and the projector last reported |
| 5 | ATTENTION | STRING | the Attention row's text, empty when none |

### 3.9 Conditionals (names, types and LIST items final)

Answered in `TestCondition` (FUND `10_conditionals/_4-USINGTHETESTCONDITIONFUNCTION.md`).
Lists are static: dynamic conditionals are OS 4.1 only (FUND
`10_conditionals/_2.5-DYNAMICCONDITIONAL.md`).

| Name | Type | Items |
| --- | --- | --- |
| IS_ON | BOOL | |
| POWER_STATE | LIST | `Off`, `Waking`, `Starting`, `On`, `Turning Off`, `Not Answering`, `Unknown` |
| CURRENT_INPUT | LIST | `HDMI 1`, `HDMI 2`, `HDMI 3`, `AV In`, `Android home or app` |
| PICTURE_BLANKED | BOOL | |

### 3.10 Programming commands (names, parameters and LIST items final)

`sort_order` on all (FUND `9_commands/_1-COMMANDS.md`). Each description says
it acts on the projector directly.

| Order | Command | Parameter | Items | Status |
| --- | --- | --- | --- | --- |
| 0 | Picture Blank | State (LIST) | `On`, `Off`, `Toggle` | final (V13) |
| 1 | Send Key | Key (LIST) | `Up`, `Down`, `Left`, `Right`, `OK`, `Back`, `Menu`, `Settings`, `Home` | pending G1: only the keys G1 saw work ship |

No Select Input command: inputs come from Control4's pathing (`AV` A18,
`EC` P8); one can be added later. **Amended 2026-12-03:** §3.7 to §3.10 are
unchanged (PT11, AF15): volume and mute are proxy commands and add no
programming command, and `IS_ON`'s statement stays "Projector is on or
starting".

### 3.11 Persisted keys (schema 1)

Written with `C4:PersistSetValue` (API `26.5_persistence/_4-PersistSetValue.md`),
only when the value changed; read once at start (`EC` T6).

| Key | Value | Purpose |
| --- | --- | --- |
| `awol.schema` | `1` | the schema version; an unknown higher version is read for the keys it knows and never rewritten or deleted (`EC` T4, T5) |
| `awol.identity` | `{ mac, how = "arp" \| "ackn" \| "k01" \| "override" \| "project" \| "accepted", at = epoch, model, sver, name, history = { { mac, until = epoch }, … up to 3 } }` | the projector this device is; survives update and reboot |
| `awol.seen` | `{ power = "on" \| "off" \| "unreachable", input = "31" \| …, blank = "11" \| "10" \| nil, at = epoch }`; `on` means last seen **ready**: ON and SHUTTING_DOWN persist `on`, OFF, WAKING and BOOTING `off`, UNREACHABLE `unreachable` | **only** to seed variables and to decide whether a start fires an event; never re-applied (`AV` A74) |
| `awol.controller` | the controller's address at the last start (`C4:GetControllerNetworkAddress()`, API `32_serial_network_device/_5-GetControllerNetworkAddress.md`) | `EC` L16 |
| `awol.intent` | `{ kind = "on", input = binding id \| nil, received = epoch, deadline = epoch }`, both in whole seconds of `ctx.epoch()` (the driver's only use of `os.time`; specs fake it). Only power writes it, only for an `ON` | the update resume of V20; deleted when the intent ends; refused by the store unless `deadline` is not before `received` and at most `store.MAX_INTENT_S` (3600 s) after it. Since #127 an On is written when it outlives the call that received it (one that ends at once is never written), and an Off that begins deletes it |
| `awol.off_wait` | `{ at = epoch }`, while a Control4 Off awaits PJLink or 4660 (#124) | a marker, never resumed: the next start deletes it and records the Off as dropped (`dropped_at_start`, or `expired` after an update; no record when it is over an hour old). An older build does not know the key and leaves it |
| `awol.unsupported` | `{ sver = text, pjlink = { op = true }, k01 = { op = true } }` | features a firmware stopped answering (`EP` S6); cleared when `sver` changes |
| `awol.debug_until` | epoch or nil | Debug Mode's automatic Off (`EC` T7) |
| `awol.wake_seen` | `{ ok = n, failed = n, last_ok = epoch }` | whether a wake ever succeeded here (`EP` N3) |
| `awol.address` | schema 1, every field optional: `{ ever = true, pending = { address, at }, wrote = { address, from, mac, at, how = "adopt" or "follow" or "click" or "reapply", confirmed }, adopted = { address, mac, at, proven }, last_seen = { address, at }, follows = { epoch, … } }` (address-follow §5.1) | what the driver did and what the dealer did with the address, never a desired state; written only on change, read once at start; unknown fields kept (`EC` T5) |

The MAC is also mirrored in the read-only MAC Address row, which the project
file keeps: a restore that loses the store reads it back from there (how
`"project"`, `EC` L15). **Amended 2026-12-03 (V46):** the Projector Address row
carries `ever` and `pending` the same way (§3.5, AF28). Nothing is persisted
for the delays, readiness, the hold, the timing row or audio; `awol.seen` is
unchanged and still follows the observed state.

### 3.12 The audio frames (V51 to V53)

Declared in `driver.xml` before the first device exists (a capability change
costs a controller reboot afterwards). The build carries the **fallback frame**
until the gate passes; both frames are built and tested, and `AUDIO_FRAME`
(§6.4) mirrors the XML's `has_audio`, a check the ledger spec makes.

| | Fallback frame (the build default) | Audio frame (only if the gate passes) |
| --- | --- | --- |
| `has_audio` | False | True |
| `has_up_down_volume_control` | False | True |
| `has_toggle_mute_control` | False | True |
| `has_discrete_mute_control` | False | True (False if K19 picks toggle only) |
| `has_discrete_volume_control` | False | False (no level exists) |
| `throttled_vol_ms_rate` | not declared | the value H30 measures, never below 200, else not declared |
| `audio_provider_count`, `audio_consumer_count` | 2, 4 | 2, 4 |
| connections of §3.3, room 7000's three classes | as §3.3 | as §3.3 |
| `AUDIO_FRAME` | false | true |
| proxy volume and mute commands | refused with a trace (§4.16) | routed to `volume.lua` and `avmt.lua` |
| the `volume` reason | kept | goes (the level refusal "steps only" and `blank_unknown` come) |

**The gate** (V51): H30, H31, K19 (a receiver room, a soundbar or Speaker Point
room, an amplifier room, the fallback probe beside it) and K13 on both frames.
**Pass:** the audio frame above. **Fail:** the fallback frame ships and D3 stays
whole. If K19 shows the house's receiver room affected, or more than one dealer
click, the build falls back automatically (the review's own rule) and no owner
question is needed unless that happens. The audio frame costs nothing before the
first install and a reboot after it.

**Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** in 2.0 from beta 5 the row `audio_provider_count`,
`audio_consumer_count` reads 2, 1 in both frames, and the connections are §3.3's without 3000 to 3002.

### 3.13 Messages between devices (V49)

Seven commands, routed by `dispatch.commands` and **not declared in
`driver.xml`**: `AWOL_HUB_ASK`, `AWOL_HUB`, `AWOL_SUB`, `AWOL_DGRAM`,
`AWOL_WHO`, `AWOL_IAM`, `AWOL_BYE` (address-follow §8.3). Dormant while
`SHARE_UDP` is false; registered at load (wave 2: the handler calls
`hub:command` when the device's hub object exists and `hub.hold` otherwise, so
a message that comes before this device's late init is held and handled first
when `hub:start()` runs, which is the safer reading of "held until late init
is done"); whether `ExecuteCommand` receives a command whose name the XML does
not declare is AFK1's question.

### 3.14 New reason keys, the pending markers, and what is unchanged

**New reason keys** (`texts.REASONS`, §4.15): `input_reverted`, `blank_unknown`,
`nothing_to_use`, `offer_stale`, `other_mac`, `claimed`, `address_switched_off`,
`build_not_measured`, `write_refused`, and the audio level refusal ("steps
only"). The `volume` reason ("the receiver or soundbar controls volume") goes
only when the audio frame ships. Power's `why.reason` values `report_released`
and `report_cancelled` are internal to `on_state`, not texts.

**Pending markers.** `driver.xml` carries a `PENDING` comment for PTK1, PTK2,
K17, K19, K20 and K3, and the Q11 marker is removed; the manual's Sequencing
paragraph carries `PENDING PTK1, PTK2`; the ledger spec pairs `AUDIO_FRAME`
with `has_audio`. The pull request that settles the checks removes them.

**Unchanged:** the file name, `<name>`, `<model>`, `<minimum_os_version>` 3.3.0,
`jit="1"`, `lua_gen`, `IP`, `DriverWorks`, `Audio/Video`, the four video inputs
1000 to 1003 and the input table, the ten events, the five variables, the four
conditionals and the two programming commands.

---
