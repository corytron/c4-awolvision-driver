# v1 contract: the AWOL Vision LTV-3500 Pro driver

> **Contract, 2026-12-02. Design only: no driver code exists yet.** Every
> agent that builds v1 works against this text; a change goes through the
> coordinator. It is written from the research in [`research/`](research/00-summary.md),
> the two edge-case notes ([`edge-cases-projector.md`](edge-cases-projector.md),
> [`edge-cases-control4.md`](edge-cases-control4.md)), the AV guidelines
> checklist ([`c4-av-guidelines.md`](c4-av-guidelines.md)) and the fake
> projector's contract ([`fake-projector-design.md`](fake-projector-design.md)).
> The research issue is #2, the fake projector #8; the coordinator files the
> v1 issue from this text.
>
> **Corrected in place, 2026-12-02**, after the first build of the modules:
> the record and its history (§1.2, §4.15), the closed list of reasons
> (§4.7), the interfaces as built (§4.2, §4.6–§4.18), the missing rows of
> §6.1, §6.2's mute retry, departure D3, the texts of §10, and the test
> tooling's facts (§11.1). Section and decision numbers are unchanged.

The hardware has been read, never switched. The state-changing checks run on
2026-12-03, when the owner frees the room. So this contract separates three
kinds of statement:

- **Settled**: built tonight as written.
- **Pending**: built tonight behind a **named switch or constant** in
  `src/awol_projector/projector/config.lua` with a stated default; the check
  that settles it is named, and so is what changes if it goes the other way.
- **Left out of release 1 unless settled**: anything that would be frozen
  forever by the first device on the house (a capability, a connection, a
  programming LIST item) and that a check has not settled by then is left
  out, because connections, commands, events and LIST items can be added in
  a later release but never changed or removed (FUND
  `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`).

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
| `EP` | [`edge-cases-projector.md`](edge-cases-projector.md): cases A1–A9, S1–S7, P1–P16, T1–T12, N1–N8, R1–R6; checks H1–H20; questions Q1–Q6 |
| `EC` | [`edge-cases-control4.md`](edge-cases-control4.md): cases L1–L18, N1–N12, R1–R19, P1–P10, M1–M10, T1–T9, X1–X8; checks K1–K12; questions Q1–Q4 |
| `AV` | [`c4-av-guidelines.md`](c4-av-guidelines.md): items A1–A90 |
| `FP` | [`fake-projector-design.md`](fake-projector-design.md): rules (PJ1, K3, PW2 …), switches (§1.7), faults (§5), read-only probes C1–C14, state-changing checks G1–G9, firmware research R1–R3 |
| `SC` | [`scaffold-design.md`](scaffold-design.md) |
| `API x/y`, `FUND x/y`, `XML x/y`, `PP x/y` | `~/c4-tools/reference/docs-driverworks-{api,fundamentals,xml,proxyprotocol}/source/includes/x/y.md` |

**Checks.** H1–H20 are `EP` §9's; K1–K12 are `EC` §12's; C1–C14, G1–G9 and
R1–R3 are `FP` §8's. This contract adds **H21–H25** (projector) and
**K13–K16** (Composer and controller), defined in §11.5. One numbering only:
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

---

## 1. Purpose, acceptance criteria, non-goals

### 1.1 Purpose

AWOL's own driver drops commands: a press often lands only on the second try,
power included, with no pattern (owner, `CLAUDE.md`). The cause is on the
wire: Director holds a socket to a PJLink server that serves one line per
connection on one thread with no timeout, so a press goes into a dead socket
or waits behind a held thread (`00`, `02` "Why commands are dropped", `04`
§2.1; UNIT for the 30 s holds). v1 is a driver whose **every command lands
the first time, every time, and which knows whether it did**, for every
configuration the projector allows, with the house (projector behind a Denon
receiver's main output, one HDMI input, the receiver owning audio and
switching, OS 3.4.3) as the configuration it is tested in.

### 1.2 What "lands" means

Every Control4 command ends in exactly one **outcome**, kept as one outcome
record (§4.15): in the surface's history, in one log line, and in Last
Action.

| Outcome | Meaning | Event |
| --- | --- | --- |
| **landed** | a read of the projector shows the effect, within the command's window | Powered On / Powered Off / Input Changed as they apply |
| **accepted** | the projector acknowledged it, and either no read exists that could show the effect (a key) or the read that would show it could not be made (an input or a blank while PJLink cannot be read); the text says which | none |
| **failed** | the window ended without the read showing the effect, or nothing could be sent; the text names what was seen and the likely cause | Power On Failed, Power Off Failed or Command Failed |
| **refused** | not sent, with the reason. A **fault** (no MAC, no address, the identity held, another device or AWOL line at the address) fires the command's failure event; a **rule** (V31's guard, an input the projector lacks, a key while the projector is off or starting, a key while another is in flight, a command the projector does not support, a parameter outside its LIST) fires none | as said |
| **superseded** | a later Control4 command replaced it before it was sent (the last command wins) | none |

What counts as the read for each command is §5.7's table. A receipt (`OK`,
`k01y`, a clean close) is never reported as landed (`EP` rule 3).

**Which commands make a record.** Every programming command of §3.10, every
Composer action of §3.6 and every proxy command that acts or is refused
(§4.16) makes exactly one. A command folded into a running one of the same
kind shares its record (`EC` R1): `ON` and `SET_INPUT` in either order, each
possibly twice, while the projector is off or turning off, make one `on`
record naming the input; `SET_INPUT` while on makes one `input` record; a
second `OFF` while turning off joins the running one and writes nothing
again. A held key (`START_x` … `STOP_x`) makes one `key` record when the hold
ends, with the number of presses; a plain press makes one. **Informational**
proxy commands make none: `GET_DEFAULT_INPUT`, `DISCONNECT_OUTPUT`, a `STOP_`
of a key with nothing held, and `PASSTHROUGH` itself (the command it carries is
counted). Changes seen outside Control4 make records with `from = "outside"`
(§4.8); they are not command outcomes and AC1 does not count them.

**Windows** (the latest an outcome may come; specs use these):

| Command | Window |
| --- | --- |
| `ON`, with or without an input | `WAKE_WINDOW_MS` + `BOOT_WINDOW_MS` + `INPUT_WINDOW_MS` from receipt |
| `OFF` | `OFF_WINDOW_MS` after the off is written; an `OFF` received while waking ends when the late boot is put back off, or `LATE_ADOPT_MS` after receipt (`stayed_off`) |
| `SET_INPUT` while on | `INPUT_WINDOW_MS` |
| Picture Blank | its exchanges (a read for Toggle, the set, its read-back, one re-send and its read-back), each at most `CONNECT_MS` + `GREETING_MS` + `REPLY_MS`, plus its wait in the queue |
| a key | `CONNECT_MS` + `GREETING_MS` + `KEY_REPLY_MS`, plus its wait in the queue |
| a held key | `KEY_HOLD_MAX_MS` after the hold began, plus one key's window |
| a refusal | the next 1 ms timer |
| Test Connection | its exchanges |
| Find Projector | 5 s after the search |

### 1.3 Acceptance criteria

Each is a test (§11) or a hardware record (§11.5).

| # | Criterion | How it is tested |
| --- | --- | --- |
| AC1 | One Control4 command, one outcome record, within its window (§1.2); never silence. | Specs over every command of §3.10, every action of §3.6 and every acting proxy command of §4.16, reading the surface's history (§4.15) before and after: exactly one new record each, sequence numbers without a gap. |
| AC2 | **The owner's complaint, as cases.** From standby, after an idle gap of 0 s, 31 s, 5 min and 1 h (fake time), one `ON` with one `SET_INPUT` lands on the first press: the projector boots and the input is confirmed by read-back. The same for one `OFF` from on, one `SET_INPUT` while on, one key while on. | `complaint_spec.lua` against the Lua fake (`FP` §7.5), profile `ltv3500pro`; the fake's log counts exactly one wake sequence, one standby, one input line, one key. |
| AC3 | **The held thread.** With `FP` fault `holder` (30 s holds, back to back, as the unit showed): once the driver's own PJLink exchange has waited `GREETING_SLOW_MS` for its greeting, the first queued input or key (but Home) starts on 4660 at once, beside it, never tries PJLink, and ends accepted (an input says it could not be confirmed: every read-back needs PJLink, `08` R1.1); a PJLink-only command (laser blank, Home) and the driver's reads wait and end with "PJLink held by another system" within their window. The driver abandons a PJLink connection only on a `busy` outcome, one per such outcome, never more than `PJLINK_BUSY_LIMIT` in a row before a rest; a try the holder happens to let through is served normally and counts as an answer. | Spec with the fault on; the fake log shows every driver connection on 4352 either carrying its line or ending in a `busy` outcome, never two of the driver's own connections to 4352 at once, and no third abandoned one without a rest between. |
| AC4 | **Never twice.** A key and the 4660 standby are injected at most once per Control4 request, even when the reply is late (`reply_delay` 8 s) or lost (`lose_reply`). | Fake log counts. |
| AC5 | **4660 never merges two commands.** | Fake log: no `unmatched` chunk from the driver in any spec. |
| AC6 | **Nothing commands the projector unbidden**: zero state-changing lines from the driver at add, start-up, Director restart, update, address change, identity change and delete; at most the bounded resume of an `ON` interrupted by an update (V20). | Specs per lifecycle path, asserting the fake's executed actions are empty. |
| AC7 | **Notify the truth only**: every `ON`, `OFF` and `INPUT_CHANGED` sent to the proxy follows a read that shows it; v1 sends no `MUTE_CHANGED` or `VOLUME_LEVEL_CHANGED` (no channel reads them back, `08` R1.5). | Spec helper that pairs each notification with the evidence record before it. |
| AC8 | **Survives restart and update**: after `DIT_UPDATING` in the middle of a wake, the `ON` resumes until its deadline; after `DIT_STARTUP`, nothing is sent and the proxy is told what a read shows. | Specs. |
| AC9 | **On the house**: in the cutover sitting (§9.2, step C4) three cycles of a source pick and Room Off, with random gaps, need no second press, and Last Action shows each landed. | Hardware record in the issue. |
| AC10 | **Afterwards**: the driver counts, in Last Action history and the log, every outcome other than landed or accepted. A long-horizon soak is not a release gate (`CLAUDE.md` "No long test waits"); `docs/status.md` reports the count after the first weeks. | Status note. |

### 1.4 Non-goals (v1)

- No HDMI-CEC reliance; no internet; no cloud endpoint, update check or
  lookup (`CLAUDE.md`).
- No Android apps, mini-app inputs (`RF_MINI_APP`) or app launch (`AV` A43);
  the Android home is reachable only as the Home key.
- No IR binding (`AV` A42: a connection can be added later).
- No other AWOL line: an Aetherion or Valerion at the address is refused
  (`EP` A4, Q6); other LTV models that share the firmware (LTV-2500,
  LTV-3000 Pro) are driven the same way, not claimed as tested.
- No automatic move of the address in v1 (V17; owner question Q2).
- No room driving: the driver never selects sources or turns rooms off (`AV`
  A18; `EC` R11).
- None of 4660's settings commands: locks, restore defaults, language, clock,
  setup wizard (`EP` §7). No `POWR 1` ever.
- No volume or mute in v1: no channel reads either back, absolute volume
  and discrete mute over 4660 are empty stubs, PJLink `SVOL` never replies,
  and PJLink's audio mute shares one stored value with the laser blank
  (`08` R1.2, R1.5, R2.2, R2.3). The room's receiver or soundbar owns
  volume. A later release can add steps and a mute toggle (§13 Q8).
- No picture presets in v1: the 4660 preset rows have no handler, and the
  one working picture-mode command answers `k01n` even when it works (`08`
  R1.2). No laser-level control either (the 4660 "power light" row is
  unexplored, `08` "Still unknown").
- No PJLink SHA-256 authentication: the firmware has MD5 only (`EP` S3, FW).
- No lamp hours or error status: the projector reports neither (`00`).
- No sharing of the UDP 4352 listener between two devices of this driver in
  v1: the second device polls (V18).
- No PJLink compliance claim, no logo, no certification claim (`AV` A90).

---

## 2. Decisions

Numbered V1 … (V for v1). "Pending" rows name the check, the default the
code is built with, and what changes if the check goes the other way. The
switch and constant names are those of §6.4.

| # | Decision | Reason and source | Status |
| --- | --- | --- | --- |
| V1 | **One driver**, `src/awol_projector/` → `awol_projector.c4z`, Composer name and creator as `SC` §2.1. | `SC` §2.1; `EC` §11 item 1. | Settled. |
| V2 | **Proxy `tv` on binding 5001**, `primary`, connection class `TV`. Nothing in the Lua depends on the proxy type: the proxy glue handles the union of both proxies' commands (§4.16). | `05` §1.2 (documented capabilities, maintained template); `AV` A1, A34; stock driver uses `tv` (`02`). | **Pending K12.** Default `tv`. If K12 shows `projector` gives Composer or Navigator something the owner values and costs nothing `tv` gives: `driver.xml`'s `<proxy>` text and 5001's class change to what K12 records; no Lua changes. Must be settled before the first device exists on the house. |
| V3 | **Minimum OS 3.3.0**, and a run-time check of `C4:GetVersionInfo()` (API `5_director_command/_2-GetVersionInfo.md`): on an older controller Driver Version says so and the driver runs on. Nothing from 3.3.1 or 4.x is required: no `CreateServer` identifier, no `PortInUse`, no ping, no `PREV_DEV_LIST`, no 4.0 UDP extras. | Every call used is 2.10.0 or older except `sort_order` (3.3.0); `05` §6; `AV` A83. | Settled. OS 4.x: documented calls only, no 4.x test controller (owner question Q12). |
| V4 | **The driver owns every connection** with `C4:CreateTCPClient()` (API `14_lua_tcp_client/`, "route C"). Static connection 6001 exists only so the dealer types the address on Connections ▸ Network and `C4:GetDeviceMAC(6001)` has a binding to look up; the driver never calls `C4:NetConnect` on it, and its port flags are all False. | `EC` §3.1, rule 1; `05` §3.1 (route A superseded on 4352); HOUSE: the Hue project's `bridge/sweep.lua` ran `CreateTCPClient` connects on this controller (OS 3.4.2): refused at once with error 111, `Close` cancels a pending connect and `OnError` follows. `Write` and the reads have not run on the house; `Write` has no page of its own and appears in the SDK's example in `14_lua_tcp_client/_1-Overview.md`. | **Pending K1, K2, K14.** Default route C. If K1 shows Director connects a static port whose flags are False: 6001 declares TCP 4660 only (a Director-held 4660 socket blocks no one, FW `04` §2.2), decided before release. If K14 shows the client unusable for a write and a read on 3.4.3: a second back end of `common/tcp_tx.lua` on `NetConnect`/`NetDisconnect` per exchange on 6001 (route A, `EC` §3.1), same interface. |
| V5 | **TCP 4352: one line per connection.** Connect only with the line ready; read the greeting; write the line in the same callback that read the greeting; read one reply; close. Never a connection that might not carry a line. Never a second line on a connection. | UNIT (one command per connection, `00`); FW (one thread, no timeout without a password, `04` §2.1); `EP` T1, T2; `FP` PJ1–PJ5. | Settled. |
| V6 | **TCP 4660: one kept connection**, opened on first use (or kept from the first probe the projector accepts), one frame per `Write` with `TCP_NODELAY` on, the next frame only after the previous one's reply or deadline, closed and reopened after any timeout, and closed when the projector goes off. | FW: each read of up to 100 bytes is matched whole, value rows by a pure 5-byte prefix; one thread per connection, no idle timeout, and a thread whose peer closes returns **without closing its socket**, so a connection per command would leave a socket behind on the projector each time (`08` R3.1, R3.3); `EP` T6, T11; `FP` K3. | **Pending H6, H21.** Switch `K01_KEEP` (default true). If H6 shows a kept connection dies while the projector stays on: one connection per command, and H21 measures what that leaves behind. |
| V7 | **Reads come from PJLink only; actions follow a route table** (§4.5). Every read-back (`INPT ?`, `AVMT ?`, identity) and the liveness poll while on use PJLink, because 4660 has no reachable query (`08` R1.1). Input and keys go to PJLink first, with 4660 as fallback **only when nothing was written on PJLink**; laser blank and Home are PJLink only; the off path is V9's; while off, the probe is a 4660 connect. **A command with a second route never queues behind an occupied PJLink**: once one of the driver's own PJLink exchanges has waited `GREETING_SLOW_MS` for its greeting, PJLink is not usable (`pjlink_slow`) and the first queued user input or key (but Home) starts on 4660 beside it (§4.7). | `08` R1.1, R1.2; `00` "What each channel can do" as corrected by `08`; `EP` S1, T1, rule 9 ("a fallback across servers is automatic only where the meaning is the same"). | **Pending H4/K11, G1, G6, H21** (and H4 tunes `GREETING_SLOW_MS`). If PJLink is still held by another client after the stock device is disarmed, or G1 shows `RCNC` slow: `ROUTES` puts 4660 first for input and the eight shared keys (a table change in `config.lua`). Reads stay on PJLink whatever happens. |
| V8 | **Power-on = Wake-on-LAN, then readiness, then the input.** Burst, probe, first answer, boot settle, input with read-back (§6.1). `POWR 1` is never sent. | FW: `POWR 1` does nothing (`04` §2.1); DOC: power-on only by Wake-on-LAN (`01` §1.2); `EP` P5, rule 7; `AV` A3. | Settled; the timings are pending H7 (§6.4). |
| V9 | **Power-off: the central pending decision. Both paths are built**, behind switch `POWER_OFF_PATH`: **`standby`** (default) = 4660 `Power_Off` (``k01s`000``), Android's power key as a short press, configured to sleep; a toggle; acknowledged before it acts; sent only right after a fresh answer from the projector and **never repeated** once written. **`shutdown`** = PJLink `%1POWR 0`: reply, then a full Android shutdown; not a toggle; but whether Wake-on-LAN wakes the projector from it is unknown. Either way the off is confirmed by silence and never retried blindly. | FW: `Power_Off` ACK first, then key 26; short press = "go to sleep" (`08` R1.4); `POWR 0` replies first, then shuts down (`08` R2.2, `04` §2.1). DOC: AWOL's ELAN driver powers off with `POWR 0` and on with Wake-on-LAN (`02`), so AWOL's own integration relies on a wake from it. `EP` rule 5 (no full shutdown by default), P3, P16, §7; `AV` A3. | **Pending H7** (a, b, c: what each off looks like on the wire and whether Wake-on-LAN undoes it), **H7a/H8** (a dark-but-awake window). The table of §6.6 says which path H7's outcomes choose and whether the dealer gets the `Power Off Method` property (V24). Key 202 (`k01sA000`/`A001`) is not a path: it sends no reply and is ASSUMED to do nothing (`08` R1.3; G5 may confirm). |
| V10 | **Power truth is reachability plus the projector's own datagrams.** Neither server can say whether the projector is on: `POWR ?` is always 1 while PJLink runs and 4660 has no query. A port that answers means awake; silence confirmed twice means off (or gone); `%2LKUP=` (every network-up) and `%2POWR=1` (once per process life) only trigger a read. | UNIT and FW: `POWR ?` hard-coded to 1 (`00`, `08` R2.2); no 4660 query (`08` R1.1); notifications (`08` R2.4); `EP` rule 1. | Settled. What "off" looks like on the wire (silent or refused) is **pending H7** and only tunes `CONFIRM_SILENCE_MS` and the refused-means-what rule of §6.1. |
| V11 | **Input** by `%1INPT 3x`, confirmed by `%1INPT ?` after a settle; retried once per try only when the read-back disagrees, at most `INPUT_TRIES` within `INPUT_WINDOW_MS`. Only the four codes of §3.4 are ever built: the firmware answers `OK` to any well-formed unknown pair and switches to HDMI 1 (`08` R2.2). `ERR3` on the read means an Android screen is in front: not an error. | FW (`OK` before the switch, `ERR3` outside LiveTV, `04` §2.1, `08` R2.2); `EP` T4, T5, R2. | Settled. **Pending H23** (which physical port each code is; default 31 HDMI 1, 32 HDMI 2, 33 HDMI 3, 34 AV In, FW for the source indexes 5, 6, 7, 2) and **H15, G2** (`INPUT_SETTLE_MS`, whether repeating the current input flashes). |
| V12 | **Navigation keys**: one key in flight, extra presses dropped with a reason, never retried once written; held keys repeat one at a time after each reply. PJLink `RCNC` replies only after the key was injected (a firm receipt); 4660 acknowledges before the key runs (`08` R2.2, R3.2). | FW (`04` §2.1, `08` R2.2); `EP` T3, §7; `AV` A10, A11. | Settled. **Pending G1** (the keys on the unit, `KEY_REPLY_MS`). The `Send Key` LIST ships only with the keys G1 saw work. |
| V13 | **Laser blank** by `%1AVMT 11` (laser off) and `%1AVMT 10` (laser on). The only read-back is the projector's stored value: the last code set over PJLink by anyone, kept across reboots, `11` on a never-used unit while the picture is on. So the Picture row says what was set and when, never "observed". | FW, pairing included (`08` R2.2, R2.3); `EP` R6. | Settled. **Pending G4, H16** (it blanks as expected; whether the laser stays off across a standby). |
| V14 | **No picture presets in v1.** The 4660 preset frames (`k01sM@00`–`M@09`) have no handler; the SDR picture-mode command (`k01s\` + 3 digits) acts but always answers `k01n`, so a driver could never tell it worked; PJLink has none. | `08` R1.2, R3.2. | Settled. H22 (optional) checks the SDR command with the owner's eyes; a later release may add a `Set Picture Mode` command if it maps cleanly. |
| V15 | **No volume or mute in v1.** No channel reads volume or mute back; 4660's absolute volume and mute on/off are stubs that never reply; PJLink `SVOL` never replies and `SVOL ?` would turn the volume **down**; PJLink's audio mute shares one stored value with the laser blank; only steps and a mute toggle key remain (`08` R1.2, R1.5, R2.2, R2.3). `has_audio` and every volume and mute capability are False; the proxy's volume and mute commands are refused with a trace. The room's receiver or soundbar owns audio, as in the house. | `AV` A12, A13, A23, A26–A29 (declare only what works, notify only from answers). | Settled for v1. A later release may declare `has_audio` and up/down volume over 4660's steps with a mute toggle (a capability change, so one controller reboot), owner question Q8. |
| V16 | **Identity is the MAC.** Learned with `C4:GetDeviceMAC(6001)` (API `32_serial_network_device/_7-GetDeviceMAC.md`) after an exchange at the dealer's address; the projector's own report is its `%2ACKN=` answer to a search, which goes to UDP port 4352 with the wired MAC in upper case (`08` R2.4). A typed `MAC Address Override` wins. Checked after every silence before any state-changing command; a mismatch holds every such command until a click. | `EP` A1–A9, rules 2, 4; `EC` L11, N1, N11; UNIT: `%2ACKN` carries the MAC (`00`). 4660 has no MAC query (`08` R1.1). | Settled. The second source needs the listener: **pending K9** (the bind) and **C12, H2, H3** (the reply on the unit). Without a listener the second source is missing, and an ARP mismatch alone holds (§4.13). |
| V17 | **One place for the address**: the Network page. A read-only `Projector Address` row mirrors it. **Find Projector** (an action) lists what answers a PJLink search, with MACs, for the dealer to copy into the Network page. The driver never moves the address in v1. | `EC` N2, rule 2; `AV` A59, A77. | Settled for v1; automatic, guarded following is owner question Q2 (recommended for a later release, after K3 and K9). |
| V18 | **UDP 4352 listener**: `C4:CreateServer(4352, "", true)` at late init (API `33_server_sockets/_2-CreateServer.md`), **with no delimiter**, so each datagram arrives as it comes: the search reply has no terminator (`08` R2.4). Datagrams are hints that trigger a read; accepted only from the bound address or carrying the stored MAC; a failed bind is reported and retried hourly; never fought over. No forwarding to a second device in v1. | FW: `LKUP` at every network-up, `POWR=1` once per process, `INPT=` per source change, each from an ephemeral port to the remote IP's port 4352 (`08` R2.4); `EP` S4, rule 12; `EC` X3, X4. | **Pending K9** (the bind and a datagram arriving) and **G7** (the projector's datagrams reaching it). Switch `LISTEN_UDP` (default true). If K9 shows no driver can bind it: false, polling only, and Status says so. |
| V19 | **Polling**: one PJLink `%1INPT ?` every 30 s while on (liveness and input in one line); one 4660 connect probe every 60 s while off; every 2 s inside a transition; backing off to 5 min while unreachable; an immediate read after a datagram. | `EP` §7 limits; `AV` A68, A69; `03` §11.4 (scaled down for one thread). | Settled; values pending H7 (§6.4). |
| V20 | **Start-up is silent.** Add, Director start, controller boot and update read the projector and report; they send nothing that changes it. One exception: an `ON` (with the input that came with it) received less than its deadline before an **update** is resumed until that deadline, its window still counted from receipt. A lone `SET_INPUT` interrupted by an update is not resumed: nothing is sent for it, and the start record says what the projector shows ("Updated to build N; projector on, HDMI 2"). | `EC` L2, L12, T3, rule 6; `EP` N4, rule 10; `AV` A72. | Settled (owner question Q6 confirms the update resume). |
| V21 | **Notify the truth only.** Proxy `ON` when a server first answers after silence (the projector is on, booting); proxy `OFF` when silence is confirmed; `INPUT_CHANGED` after a read-back; the **Powered On** event when the projector is ready, not at the first answer. | `EC` §4 "What is safe to tell Director"; `AV` A4, A5, A7. | Settled, with owner question Q1 on the `ON` moment. **Departure D1** (§8): standby cannot be told from unreachable, so `OFF` follows confirmed silence. |
| V22 | **PJLink password** in a password property; MD5 through `C4:Hash("MD5", …)` when `C4:GetSupportedDigests()` lists it (API `6_encryption/_9-Hash.md`, `_8-GetSupportedDigests.md`), else `common/md5.lua` (pure Lua, arithmetic only). One rejected attempt stops PJLink until the property changes. Never logged, nor any digest. | FW: MD5 only, wrong digest gets `ERRA` and a close (`04` §2.1); `03` §3.3.1 (the digest rule and test vector); `EP` S3. | Settled. **Pending K15** for which MD5 path runs on 3.4.3 (both are tested). |
| V23 | **The never-send list**, which the codecs cannot build: `POWR 1` and any `POWR` line but `%1POWR ?` and V9's `%1POWR 0` (the firmware reads only the line's last character: `%1POWR 10` is an off, `08` R2.2); any `SVOL` (no reply; `SVOL ?` turns the volume down); an `INPT` pair outside §3.4; a PJLink line without `%` (with a password set it kills the server thread, `08` R2.1); 4660 key 202 (`A000`, `A001`); the 4660 stubs (`P` + value, `Q001`, `Q000`) and handler-less rows (`M@0n`, `M00n`, `H00n`, `C`–`G`); inputs the model lacks; `B00A`, `U005`, `U009`, `T###`, `[000`, `_###`, the SDR and HDR mode and sound-mode frames; every lock, restore-defaults, language, clock and setup-wizard frame. | `EP` §7; `08` R1.2, R2.1, R2.2; `FP` §1.9. | Settled. |
| V24 | **`Power Off Method`** property (`Standby (like the remote)` / `Full shutdown (PJLink)`), shipped only if H7 shows Wake-on-LAN wakes the projector from **both** offs; then the dealer chooses, default per §6.6. | `EP` P3, Q5; properties may be added later (FUND `14/_2`). | **Pending H7.** Default: not shipped; `POWER_OFF_PATH` alone decides. |
| V25 | **A small programming surface**: 10 events, 5 variables, 4 conditionals, 2 commands (§3.7–§3.10). | `EC` P10; `AV` A60–A65. | Settled, except the LIST items of V12. |
| V26 | **Persistence**: schema 1, one key per concern, tolerant of unknown versions and fields; never a desired state to re-apply at start (§3.11). | `EC` T1–T9; `AV` A74. | Settled. |
| V27 | **Migration** by hand, through the Windows session: the stock device disarmed first, then rebound, with a one-minute way back at every step; no `<replaces>` (§9). | `EC` §6; `AV` A86. | Settled; K6, K7, K11 decide details. |
| V28 | **Debug Mode** Off/On, Off by default, turning itself off after 8 hours (persisted deadline). | House convention (`AV` A50). | Settled. |
| V29 | **Connections**: proxy 5001, network 6001, video inputs 1000–1003, room 7000 with all three room classes (they can never be added to 7000 later), audio inputs 3000–3003 and audio output 4000 (optical), so a source's audio can be routed through the projector to a soundbar or receiver even though v1 offers no projector volume. An eARC output 4001 only if K13 settles its class. | `AV` A34–A41; `EC` §11 item 3; a connection's classes cannot change after release (FUND `14/_2`). | Settled except the audio connections (**pending K13**: whether Composer routes a source's audio through them with `has_audio` False; default included) and 4001 (**pending K13**, default left out; it can be added later). |
| V30 | **Navigator transports** (`DPAD`) are declared only if K12 shows a display proxy honours `<transports>` and G1 shows the keys work. | `AV` A33; PP `31.5_dynamic_transport_controls/_1-INTRO.md`. | **Pending K12, G1.** Default not declared. |
| V31 | **An `ON` in the first `STARTUP_REPLAY_MS` after a Director start, while the projector is off, does not wake it** (a power cut at night must not switch the projector on); `OFF` and inputs are obeyed. Logged with its reason. | `EC` Q1 (recommended), L12, K10 (parked). | **Pending the owner (Q5) and K10.** Switch `GUARD_STARTUP_ON` default true. **Departure D2** (§8) while true. |
| V32 | **The icon**: the `tv` proxy's own icon in v1 (no custom art); the tree icon is fixed when the first device is created. | `AV` A57, A58; `EC` §11 item 6. | Owner question Q11 before the first install. |

---

## 3. The release-1 frame

What the first device on the house freezes (`EC` §11). **Final** = written
as below; **pending** = its check must settle it before the first install,
or it is left out (where adding later is possible) as the row says.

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
| `<proxies>` | `<proxy proxybindingid="5001" primary="True" name="AWOL LTV-3500 Pro">tv</proxy>` | pending K12 (V2); the name is short and differs from the stock driver's "AWOL Projector" (`AV` A46) |
| icons | none (V32) | pending Q11 |

### 3.2 Capabilities

| Capability | Value | Status |
| --- | --- | --- |
| `has_discrete_input_select` | True | final (FW `INPT`) |
| `has_toad_input_select` | False | final (`AV` A32) |
| `has_audio` | False | final for v1 (V15; a later release may change it, with a reboot) |
| `has_up_down_volume_control` | False | final for v1 (V15) |
| `has_discrete_mute_control`, `has_toggle_mute_control` | False | final for v1 (V15) |
| `has_discrete_volume_control` | False | final (no channel sets or reads a level, `08` R1.5) |
| `throttled_vol_ms_rate` | not declared | final for v1 |
| `has_discrete_channel_select`, `has_channel_up_down`, `requires_channel_after_input`, every bass, treble, balance and loudness flag | False | final (`AV` A30) |
| `video_consumer_count` | 4 | final |
| `audio_consumer_count` | 4 | pending K13 (V29) |
| `audio_provider_count` | 1 (2 with 4001) | pending K13 |
| `video_provider_count` | 0 | final |
| `has_feedback` | not declared | final (`AV` A32) |
| `<transports>` | not declared | pending K12 + G1 (V30) |

### 3.3 Connections

| Id | Type | Name | Class | Consumer | Notes | Status |
| --- | --- | --- | --- | --- | --- | --- |
| 5001 | 2 proxy | AWOL LTV-3500 Pro | `TV` | False | | pending K12 |
| 6001 | 4 network | Projector Network | `TCP`, ports 4352 and 4660, each with `auto_connect`, `monitor_connection`, `keep_connection` and `keep_alive` False and `suppress_connection_events` True; no delimiter | True | the address only (V4) | pending K1 |
| 1000 | 5 video | HDMI 1 | `HDMI` | True | `proxybindingid="5001"` | final |
| 1001 | 5 video | HDMI 2 | `HDMI` | True | the eARC port (DOC `01` §1.4) | final |
| 1002 | 5 video | HDMI 3 | `HDMI` | True | | final |
| 1003 | 5 video | AV In | `COMPOSITE` | True | | final |
| 3000–3002 | 6 audio | HDMI 1, HDMI 2, HDMI 3 | `HDMI` | True | paired by name with 1000–1002 (`AV` A37); routing only, no projector volume in v1 | pending K13, default included |
| 3003 | 6 audio | AV In | `STEREO` | True | paired with 1003 | pending K13, default included |
| 4000 | 6 audio | Optical Out | `DIGITAL_OPTICAL` | False | first audio output at 4000 (PP `30.5_tv_proxy_events/_0-HEADER.md`) | pending K13, default included |
| 4001 | 6 audio | HDMI 2 eARC Out | `HDMI` [assumed] | False | | pending K13; left out unless settled |
| 7000 | 7 room | Room Selection - Output | `VIDEO_SELECTION`, `AUDIO_SELECTION`, `AUDIO_VOLUME` | False | id 7000 for auto-binding (PP `116_proxy_and_protocol_best_practices/_2-AUTOBINDINGSANDTVDRIVERS.md`) | final |

The class names `HDMI`, `COMPOSITE`, `STEREO`, `DIGITAL_OPTICAL`, `TCP` and
the room classes are those of the TV example in XML
`15_common_xml/_34-connections.md`.

### 3.4 The input table

Programming and pathing name inputs by binding id, so this table is frozen.

| Video id | Audio id | Name | PJLink code | 4660 frame id | Status |
| --- | --- | --- | --- | --- | --- |
| 1000 | 3000 | HDMI 1 | `31` | `input_hdmi1` (`k01sB014`) | pending H23 (FW codes; the port labels ASSUMED, `04` Q11) |
| 1001 | 3001 | HDMI 2 | `32` | `input_hdmi2` (`k01sB024`) | pending H23 |
| 1002 | 3002 | HDMI 3 | `33` | `input_hdmi3` (`k01sB034`) | pending H23 |
| 1003 | 3003 | AV In | `34` | `input_av` (`k01sB001`) | pending H23 |

If H23 shows another order, the codes move between rows; the binding ids and
names never move (they follow the back panel). `INPT ?` answers outside this
table: `0` (LiveTV on another source) reads "Other source" (variable
`Other`), `ERR3` reads "Android home or app". An input that could not be read
is "Unknown" on the Current Input row and in the variable; the reason goes to
Last Action.

### 3.5 Properties, in this order

Writable rows are frozen in name and type; read-only rows may change later
(`EC` P5). Exact texts in §10.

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
| 11 | Projector Address | STRING | mirror of 6001's address | no |
| 12 | MAC Address | STRING | the MAC in use, and how it was learned | no |
| 13 | MAC Address Override | STRING | empty, or a typed wired MAC | yes |
| 14 | PJLink Password | STRING with `<password>true</password>` (FUND `15_composerpro_interface_into_the_sdk/_1-PROPERTIES.md`) | empty by default | yes |
| 15 | Found Projectors | STRING | Find Projector's result | no |
| 16 | Inputs | STRING | `HDMI 1: <bound source> · HDMI 2: nothing bound …` from `C4:GetBoundProviderDevice` (API `32_serial_network_device/_4-GetBoundProviderDevice.md`) | no |
| — | Power Off Method | LIST | `Standby (like the remote)`, `Full shutdown (PJLink)` | yes; only if H7 shows a wake from both offs (V24) |
| — | Dev Server | STRING | the dev loop (DEV-ONLY block) | dev builds only |

### 3.6 Actions (free to change later)

All with `sort_order`, each unique (`AV` A54).

| Order | Name | Command | What it does |
| --- | --- | --- | --- |
| 0 | Test Connection | `TestConnection` | One read on each server, the identity check, and a summary in Last Action; reads only. |
| 1 | Find Projector | `FindProjector` | One broadcast `%2SRCH`; for 5 s collects `%2ACKN` replies; writes Found Projectors (address and MAC each, this device's MAC marked). Never moves the address. |
| 2 | Use This Projector | `UseThisProjector` | Accepts the projector answering at the address as this device's: learns its MAC, keeps the old one in history, clears the hold. |
| 3 | Use Previous Projector | `UsePreviousProjector` | Restores the previous MAC from history (undoes the action above, or a first learning). |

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
`EC` P8); one can be added later.

### 3.11 Persisted keys (schema 1)

Written with `C4:PersistSetValue` (API `26.5_persistence/_4-PersistSetValue.md`),
only when the value changed; read once at start (`EC` T6).

| Key | Value | Purpose |
| --- | --- | --- |
| `awol.schema` | `1` | the schema version; an unknown higher version is read for the keys it knows and never rewritten or deleted (`EC` T4, T5) |
| `awol.identity` | `{ mac, how = "arp" \| "ackn" \| "k01" \| "override" \| "project" \| "accepted", at = epoch, model, sver, name, history = { { mac, until = epoch }, … up to 3 } }` | the projector this device is; survives update and reboot |
| `awol.seen` | `{ power = "on" \| "off" \| "unreachable", input = "31" \| …, blank = "11" \| "10" \| nil, at = epoch }`; `on` means last seen **ready**: ON and SHUTTING_DOWN persist `on`, OFF, WAKING and BOOTING `off`, UNREACHABLE `unreachable` | **only** to seed variables and to decide whether a start fires an event; never re-applied (`AV` A74) |
| `awol.controller` | the controller's address at the last start (`C4:GetControllerNetworkAddress()`, API `32_serial_network_device/_5-GetControllerNetworkAddress.md`) | `EC` L16 |
| `awol.intent` | `{ kind = "on", input = binding id \| nil, received = epoch, deadline = epoch }`, both in whole seconds of `ctx.epoch()` (the driver's only use of `os.time`; specs fake it). Only power writes it, only for an `ON` | the update resume of V20; deleted when the intent ends; refused by the store unless `deadline` is not before `received` and at most `store.MAX_INTENT_S` (3600 s) after it |
| `awol.unsupported` | `{ sver = text, pjlink = { op = true }, k01 = { op = true } }` | features a firmware stopped answering (`EP` S6); cleared when `sver` changes |
| `awol.debug_until` | epoch or nil | Debug Mode's automatic Off (`EC` T7) |
| `awol.wake_seen` | `{ ok = n, failed = n, last_ok = epoch }` | whether a wake ever succeeded here (`EP` N3) |

The MAC is also mirrored in the read-only MAC Address row, which the project
file keeps: a restore that loses the store reads it back from there (how
`"project"`, `EC` L15).

---

## 4. Architecture

### 4.1 Layout and conventions

```
src/common/tcp_tx.lua                 one TCP exchange, or a kept link, over C4:CreateTCPClient (new)
src/common/md5.lua                    MD5 in pure Lua, arithmetic only (new)
src/awol_projector/driver.lua         entry points and wiring (coordinator)
src/awol_projector/driver.xml         §3 (coordinator)
src/awol_projector/projector/
  config.lua      constants, switches, routes (§6.4; coordinator)
  pjlink.lua      PJLink codec (pure)
  k01.lua         the 4660 codec and its frame table (pure)
  transport.lua   PJLink exchanges, the 4660 link, per-server health
  queue.lua       one command in flight, priorities, coalescing, routing, query retry
  power.lua       the power state machine: state, intents, entry points
  power_seq.lua   power's wake, off, evidence and polling (methods installed on power's object)
  wol.lua         Wake-on-LAN bursts
  inputs.lua      the input table and the input sequence
  keys.lua        navigation keys, held keys
  picture.lua     laser blank
  identity.lua    the MAC, the identity check, the hold, history
  listener.lua    UDP 4352: datagrams, the search
  store.lua       persistence with the schema version
  texts.lua       every Composer text (pure)
  texts_reasons.lua  the phrase of every reason key (texts' data)
  surface.lua     properties, variables, events, conditionals
  proxy.lua       the proxy's commands and notifications
  actions.lua     Composer actions and programming commands
```

Rules for every module:

- Lua 5.1, tabs, `.luacheckrc` clean, no globals, `local M = {} … return M`,
  `require("projector.<name>")` or `require("common.<name>")`, nothing outside
  the package, no LuaSocket (API `3_whats_new/_7-WhatsNewin400.md`), no Snap
  One code. Each function stays far under Lua 5.1's 180 locals and 50
  upvalues (`tools/lua_limits.py`); each module aims under 500 lines.
  Four files stand above it for v1, each with its next seam named:
  `transport.lua` (664: the health table and its outcome rules move to
  `projector/health.lua`), `queue.lua` (634: routing, the fallback and AC3's
  exception move to `projector/queue_route.lua`), `texts.lua` (615, with
  `texts_reasons.lua` already split out: the Last Action builders move to
  `projector/texts_records.lua`), `driver.lua` (820: the Status, Attention,
  Control Ports and start-record computation moves to `projector/rows.lua`).
- **Pure modules** (`pjlink`, `k01`, `texts`, `config`, `common/md5`) call no
  C4 function and keep no state between calls.
- **Stateful modules** are `M.new(ctx)` objects. Every DriverWorks call they
  need comes through `ctx`, so specs inject fakes. Shared `ctx` fields:

  | Field | What the driver passes |
  | --- | --- |
  | `now()` | milliseconds, `C4:GetTime()` (API `34_timer/_2-GetTime.md`) |
  | `epoch()` | `os.time()`: the driver's only call of it; every module takes seconds from `ctx.epoch`, so specs fake the clock (the fake runtime does not fake `os.time` or `os.date`) |
  | `timer(ms, fn)` | `C4:SetTimer(ms, fn)` (API `34_timer/_1-SetTimer.md`, `ms` ≥ 1), returning a handle with `:cancel()` |
  | `log` | `common/log.lua` |
  | `config` | `projector/config.lua` |

- Every object has `:stop()`: it cancels its timers and sets `stopped`, and
  every timer or socket callback of the object returns at once when
  `stopped` is set. Calls into another object's callbacks run under `pcall`,
  with the error logged.
- No module reads another's fields; it calls the methods given here.
- Logs: the address is logged; a MAC only as its last two octets
  (`…:53:01`); the PJLink password and any digest never (`EP` rule 7).

**The exchange result** every transport call returns, and every module that
reads evidence takes:

```lua
result = {
  server   = "pjlink" | "k01",
  op       = "input_read",         -- the route key of §4.5
  outcome  = "replied" | "connected" | "refused" | "unreachable" | "connect_timeout"
           | "busy" | "greeting_closed" | "not_pjlink" | "auth_required" | "auth_rejected"
           | "no_reply" | "reply_timeout" | "reply_closed" | "overflow" | "error" | "cancelled"
           | "resting" | "unusable",     -- §5.1, §5.3
  written  = true | false,         -- the command's bytes were handed to Write
  reply    = <pjlink.reply()> | <k01.reply()> | nil,
  at       = ms, t = { connect = ms, greeting = ms, reply = ms },
  code     = n | nil, msg = text | nil,
}
transport.evidence(result) -> "answer" | "up" | "refused" | "silent" | "none"
```

`answer`: a reply line was read (any value, `ERR3` included; `k01y` or
`k01n`). `up`: TCP was accepted, so a server listens, but no answer came
(`busy`, `greeting_closed`, `auth_required`, `auth_rejected`, `no_reply`,
`reply_timeout`, `reply_closed`, a 4660 connect `connected`). `refused`: the
address refused. `silent`: `connect_timeout` or `unreachable`. `none`: not
attempted (`resting`, `unusable`, `cancelled`).

### 4.2 `common/tcp_tx.lua`

TCP over `C4:CreateTCPClient()` (API `14_lua_tcp_client/`: `_1-Overview.md`,
`_2-Close.md`, `_3-Connect.md`, `_6-OnConnect.md`, `_7-OnDisconnect.md`,
`_8-OnError.md`, `_9-OnRead.md`, `_11-Option.md`, `_13-ReadUntil.md`; `Write`
from the example in `_1-Overview.md`, which has no page of its own). Generic:
it knows no projector. Two shapes: a one-shot **exchange** (PJLink) and a
kept **link** (4660).

```lua
local tcp_tx = require("common.tcp_tx")
local tx = tcp_tx.new({ client = fn() -> C4:CreateTCPClient(), timer = fn(ms, fn) -> handle,
                        now = fn() -> ms, log = common.log, config = projector.config })
local run = tx:exchange({
  host = "10.0.2.160", port = 4352, connect_ms = 3000, nodelay = true,
  greeting = nil | { ms = 3000, max = 64, on_line = fn(line) -> bytes | nil, reason },
  write = nil | bytes,                  -- written in OnConnect when there is no greeting
  reply = nil | { ms = 5000, max = 256 },
}, done)                                -- done(result) once, from a 1 ms timer
run:cancel(reason)
local link = tx:open({ host, port = 4660, connect_ms, nodelay = true }, on_open, on_closed)
link:send(bytes, { ms = 3000, max = 128 }, done)
link:is_open() -> bool    link:close(why)
tx:stop()                 -- this instance's runs and links end; nothing more is reported
tcp_tx.invalidate()       -- OnDriverDestroyed: every run and link of the Lua state ends
result = { outcome, written, line, greeting, at, t = { connect, greeting, reply }, code, msg }
```

| Step | Outcomes |
| --- | --- |
| connect | `connected` (a link, or a run with nothing to write); `refused` (`OnError` code 111 before `OnConnect`, HOUSE, the only code relied on); `unreachable` (any other code before `OnConnect`); `connect_timeout`; `error` (`Connect` returned nil) |
| greeting | `greeting_timeout` (its deadline; the transport calls it `busy`); `greeting_closed` (closed before a line); `overflow` |
| after the write | `replied`; `no_reply` (closed with nothing); `reply_closed` (closed after part of a line); `reply_timeout`; `overflow`; `error` (`OnError` after `OnConnect`) |
| a link's send | `replied`; `reply_timeout` (the link then closes); `reply_closed` (the peer closed: the link ends `disconnected`); `error` when bytes arrive while no send waits (the link ends `unexpected_data`); `overflow` |
| any | `cancelled` |

- `line` and `greeting` hold the raw bytes with their terminators; the
  codecs strip and parse. `t` holds each step's time, or the time it had
  taken when the connection ended in it.
- `written` is true as soon as the bytes are handed to `Write`.
- `on_open(result)` and `on_closed(why)` fire once each. A link is single-use:
  once closed, a new one is opened.
- A line ends at the first CR or LF (a `ReadUntil` function); lines empty
  after stripping CR, LF, NUL and spaces are skipped (so `RCNC`'s second CR is
  harmless).
- `on_line` runs synchronously inside `OnRead` and its bytes are written in
  the same callback: no PJLink connection ever waits on the driver.
- `nodelay` sets `client:Option("nodelay", true)` before `Connect`.
- Every step has its deadline; a deadline closes the client (`Close(false)`)
  and its late `OnError` is ignored; generation numbers keep every callback
  of a closed connection, and every timer of a finished step, from acting.
- `done` runs from a 1 ms timer, never inside a socket callback. Whether a
  `Close` made inside `OnRead` takes effect at once is K14's question;
  `CLOSE_FROM_TIMER` (default false) moves it to that timer.
- `new()` makes no C4 call; the driver starts no exchange or link before
  `OnDriverLateInit` (`_1-Overview.md`). Persists nothing. **Never**: connects
  twice in one connection; writes after a deadline; logs a byte written or
  read (a line may carry a digest).

**MD5** (V22): `common/md5.lua` gives `md5.hex(text)` (32 lower-case hex
characters) and `md5.digest(text)` (16 bytes), arithmetic only. The driver
passes the transport `C4:Hash("MD5", text, { return_encoding = "HEX" })`,
lower-cased, when `C4:GetSupportedDigests()` lists MD5, else `md5.hex`.

### 4.3 `projector/pjlink.lua` (pure)

```lua
pjlink.LINES            -- the only lines the driver can build (§5.2), by name
pjlink.line(name, param) -> "%1INPT 31\r" | nil, "not allowed"
pjlink.greeting(raw) -> { auth = false } | { auth = true, seed = "498e4a67" } | { erra = true } | nil, why
pjlink.auth_prefix(seed, password, md5hex) -> 32 lower-case hex           -- md5hex(seed .. password)
pjlink.reply(raw, cmd) -> { class = "1" | "2", cmd = "INPT", value = "31" | "OK" | ..., err = nil | "ERR1".."ERR4" }
                        | { erra = true } | nil, why
pjlink.datagram(raw) -> list of { cmd = "LKUP" | "POWR" | "INPT" | "ACKN", value = text, mac = mac | nil }
pjlink.mac(text) -> "00:00:5e:00:53:01" (lower case, colons) | nil
pjlink.input(value) -> "31".."34" | "other" (value "0") | "android" (err "ERR3") | nil
```

Parsing follows `08` R2: CR, LF and CR LF end a line; leading NULs and
spaces stripped; text before the first `%` ignored; command letters compared
exactly (upper case); the reply class taken as it comes (it is fixed per
command and not always the request's, §5.2); `PJLINK 0 ` with its stray
space; a datagram may have no terminator; a MAC is accepted in either case
and normalised to lower case. A reply for another command is
`nil, "other command"`. `line()` refuses everything V23 lists.

### 4.4 `projector/k01.lua` (pure)

```lua
k01.ROWS                  -- §5.3's table: id -> { frame, kind }
k01.frame(id) -> bytes | nil, "never send"
k01.reply(raw) -> { ack = true } | { nak = true } | nil, why     -- "k01y" / "k01n", CR (08 R1.2)
```

v1's rows only (§5.3): `power_off`, the four inputs and eight keys. There are
no query rows: 4660 has no reachable query in build 20250506 (`08` R1.1).

### 4.5 `projector/config.lua` (the coordinator's)

Every constant, switch and the route table of §6.4, one place, so a check's
result is a one-file change. Agents read it and never edit it; a needed
change goes to the coordinator. Routes, by op (first usable server first):

| Op | Default route | Kind |
| --- | --- | --- |
| `power_off` | `k01` (`POWER_OFF_PATH` = `standby`) | toggle |
| `power_off_full` | `pjlink` (`POWER_OFF_PATH` = `shutdown`) | one-way |
| `input_set` | `pjlink`, `k01` | absolute |
| `input_read` | `pjlink` | query |
| `blank_set`, `blank_read` | `pjlink` | absolute / query |
| `key` | `pjlink`, `k01` (not Home) | key |
| `identity_read` | `pjlink` (`NAME`, `INF2`, `SVER`, `CLSS`) | query |
| `probe` | `k01` (a connect: opens the kept link) | probe |

### 4.6 `projector/transport.lua`

One exchange per call on PJLink; one frame per call on the kept 4660 link;
owns each server's health (§6.2).

```lua
local tr = transport.new(ctx)
-- ctx: now, timer, log, config, tx (a common.tcp_tx), address = fn() -> host | nil,
--      password = fn() -> text, md5 = fn(text) -> hex, on_health = fn(server, health, why)
tr:pjlink(line, opts, done)    -- opts = { reply_ms, op }; done(result) once
tr:k01(id, opts, done)         -- opts = { reply_ms, op }; opens the link if needed, sends one frame
tr:probe(done)                 -- opens the 4660 link if it is not open
tr:k01_close(why)              -- the projector went off, the address changed, or stop
tr:health(server) -> { state, since, rest_until, detail, reason, last }
tr:usable(server, op) -> true | false, why, reason
tr:password_changed()   tr:stop()
transport.evidence(result) -> "answer" | "up" | "refused" | "silent" | "none"
transport.REASONS        -- this module's part of queue.REASONS (§4.7)
```

- PJLink: §5.1's steps; tcp_tx's `greeting_timeout` becomes `busy`; its
  `no_reply` (a close after the line with nothing) stays `no_reply`, the
  firmware's answer to a line it does not know.
- 4660: §5.3; a reply deadline is `no_reply` and the link closes itself.
- **A probe on an open link** answers `connected` with `kept = true` at
  once, without a connect. So a caller that must see whether the projector
  still accepts (power, after a written off) calls `k01_close` first.
- **PJLink occupied**: while one of the driver's own PJLink exchanges has
  waited more than `GREETING_SLOW_MS` for its greeting (an idle projector
  greets at once), `usable("pjlink", op)` is false with `pjlink_slow`; the
  exchange in flight runs on to its own deadline. So a command with a second
  route goes to 4660 at once instead of queuing behind, or trying, a held
  thread (AC3).
- A call while one of that server's own exchanges is in flight ends
  `unusable` (reason `in_flight`) with no socket; no address: `unusable`
  (`address_unset`); a resting or unusable server: `resting` or `unusable`
  with the health's reason. A watchdog ends a call tcp_tx never answers,
  with `written = true` when the bytes had been handed over.
- Every result that is not `replied` or `connected` carries `reason`, a key
  of the closed list (§4.7); `usable`'s third value and `health.reason` are
  keys of the same list.
- Evidence (§4.1): `replied` is an answer; `busy`, `greeting_closed`,
  `auth_required`, `auth_rejected`, `not_pjlink`, `no_reply`,
  `reply_timeout`, `reply_closed`, `overflow` and `connected` are up (a
  server listened); `error` is up when it came after a connect, else none;
  `refused` is refused; `connect_timeout` and `unreachable` are silent;
  `resting`, `unusable` and `cancelled` are none.
- How each outcome moves health is §6.2's table; the outcomes it names leave
  health as it is.
- Lines are logged without the authentication prefix; the password and the
  digest never.
- **Never**: retries (the queue's job); opens 4352 without a line; opens a
  second connection to a server while one of its own is open; sends while
  `address()` is nil.

### 4.7 `projector/queue.lua`

```lua
local q = queue.new(ctx)   -- ctx: now, timer, log, config, transport, identity,
                           --      on_result = fn(job, result), on_unsupported = fn(op, server, map)
local id, why, reason = q:submit(job)   -- nil, why, reason when refused at once: done is then never called
job = { op, kind = "query" | "absolute" | "key" | "toggle" | "one_way" | "probe",
        prio = "user" | "seq" | "poll", key, pjlink = line, k01 = id, name,   -- name: a label for logs
        changes_state, reply_ms, deadline = ms (ctx.now's clock), done = fn(result, info) }
-- info = { attempts, server, why, reason }
q:cancel(key_or_id, why) -> n   -- queued jobs end "cancelled"; an exchange in flight finishes, its done says cancelled
q:clear(why)   q:idle() -> bool   q:stop()
q:unsupported() -> { ["op:server"] = true }   q:set_unsupported(map)   q:forget_unsupported(why)
queue.REASONS            -- the closed list below
```

- **One exchange in flight per server, and normally one across both**
  (`EP` T12); never two of the driver's own connections to 4352. Jobs start
  from a 1 ms timer, never inside `submit`. Order: `user`, then `seq`, then
  `poll`; first in, first out within one. **The one exception** (AC3): while
  the driver's own PJLink exchange waits past `GREETING_SLOW_MS` for its
  greeting (`usable` says `pjlink_slow`), the first queued `user` job that has
  a 4660 frame and a 4660 route (an input, a key but Home) starts on 4660 at
  once, beside it; it never tries PJLink and ends accepted (an input: not
  confirmed). PJLink-only jobs and `seq` or `poll` jobs wait as before and
  end `pjlink_held` when the exchange in flight ends `busy`.
- **Coalescing**: a job with a `key` replaces the queued, not yet started job
  of that key, whose `done` gets `superseded`. A **query** whose key is queued
  or in flight joins it: one exchange, and each request gets its result.
- **Keys**: a `key` job while another key job is queued or in flight is
  refused at submit (`key_in_flight`).
- **Routing**: the first server of `config.ROUTES[op]` for which the job has
  something to send and `transport:usable()` allows; none: `unusable`
  (`no_route`, or the health's reason).
- **Fallback**: only after an attempt that wrote nothing, only to the next
  server of the route, never twice on one server.
- **Retry**: only a `query`, once, after its write, on a new connection.
- **Deadline**: a job not started by `deadline` ends `expired`.
- **Identity**: a `changes_state` job while `identity:held()` ends `refused`
  (`identity_held`).
- **Unsupported** (`EP` S6, T7): `no_reply` for one op on one server twice in
  a row, with an answer from that server in between, marks the pair; routing
  skips it; `on_unsupported(op, server, map)` lets the driver persist the map
  in `awol.unsupported`; `set_unsupported` restores it at start and
  `forget_unsupported` clears it when `sver` changes.
- A watchdog ends an attempt the transport never answers, as written.
- **Every attempt's result** goes to `on_result(job, result)` as it arrives
  (the fallback's first attempt included, for its evidence); the final one
  then goes to `done(result, info)`. An ending without an exchange goes to
  both, from a 1 ms timer. After `stop()` nothing is reported or sent.

**The closed list of reasons.** Every `why` text has a stable key beside it:
`info.reason`, `result.reason`, `submit`'s third value, `usable`'s third
value, `health.reason`. Dealer-facing texts are chosen by key (`texts.lua`
has a phrase for each); the `why` texts are only logged. `queue.REASONS`:

| Group | Keys |
| --- | --- |
| PJLink | `pjlink_held` (busy, or resting after busy), `pjlink_slow` (the driver's own exchange waits past `GREETING_SLOW_MS` for its greeting; a fault like `pjlink_held`; phrase "PJLink held by another system (no greeting yet)"), `pjlink_off` (refuses while 4660 answers), `pjlink_password_required`, `pjlink_password_rejected`, `not_pjlink` |
| 4660 | `k01_mute` |
| the network | `refused`, `unreachable` (connect timeout, no route), `closed` (closed before the greeting), `no_reply` (written, no answer: a deadline or a close), `bad_reply` (an overflow or a line no codec reads), `error`, `no_result` (the layer below never answered) |
| the driver | `address_unset`, `in_flight`, `never_send`, `cancelled`, `stopped` |
| the queue | `identity_held`, `unsupported`, `superseded`, `expired`, `no_route`, `bad_job`, `key_in_flight` |
| health only | `not_contacted` (unknown: start, address or password change), `answered` (ok) |

The outcome records' own reasons (§4.8, §4.10–§4.12, §4.17) are further keys
of `texts.REASONS`; a reason a record takes from an exchange is one of the
list above.

### 4.8 `projector/power.lua` and `projector/power_seq.lua`

The state machine of §6.1. `power.lua` holds the state, the intents and the
entry points; `power_seq.lua` installs the wake, the off, the evidence and
the polling on the same object (nothing calls it from outside). It sends
nothing except inside its own sequences, which only Control4 commands start.

```lua
local pw = power.new(ctx)
-- ctx: now, epoch, timer, log, config, queue, transport, wol, identity, inputs, picture, store,
--      address = fn() -> host | nil, on_state = fn(new, old, why), on_outcome = fn(record)
pw:request_on({ input = binding | nil, from = "proxy" | "programming" | "resume" })
pw:request_off({ from = "proxy" | "programming" })
pw:note(result)    pw:hint(kind)    pw:start(dit)    pw:stop()
pw:state() -> { observed, desired, since, intent = { kind, input, deadline, started } | nil, outside,
                word, since_epoch, will_wake, wake_failed_at, off_path }
pw:ready() -> bool -- observed == "ON"
power.REASONS      -- the record reasons below
```

**`on_state(new, old, why)`**: `new` and `old` are §6.1's internal names
(`power.WORDS` gives the Composer words); `why = { reason, proxy, events,
outside, start, dit }`. `why.proxy` is `"ON"` or `"OFF"` when §6.5 says to
tell the proxy now, never the same twice in a row within one runtime start
(the first after `pw:start` always goes). `why.events` lists the power events
of §3.7 due at this change (1, 2, 3, 4); at the first settled state after a
start or an address change they follow `awol.seen` (`EC` L12, L14). A call
with `new == old` only refreshes Status (`why.reason` `"will_wake"` or
`"off"`).

**`on_outcome(record)`**: one record per Control4 command (`cmd` `"on"` or
`"off"`, §4.15), with `record.event` = 5 or 6 when Power On Failed or Power
Off Failed fires; records with `from = "outside"` for changes made outside
Control4 (`outside`, `found_on`, `found_off`). A command folded into a
running one of the same kind shares its record. Reasons:

| Cmd | Result | Reasons |
| --- | --- | --- |
| on | landed | `ready` (woken), `already_on` |
| on | accepted | `input_not_confirmed` |
| on | failed (event 5) | `no_answer`, `input_failed`, `turned_off_again`, `not_answering`, `window`, `wake_not_sent` |
| on | refused | `no_mac`, `no_address`, `identity_held` (faults: event 5); `startup_guard`, `unknown_input`, `projector_off`, `dropped_at_start`, `expired` (rules: no event) |
| on | superseded | `superseded_by_off` |
| off | landed | `silence`, `already_off`, `stayed_off` |
| off | failed (event 6) | `still_answering`, `refusing`, `path_unusable`, `no_fresh_answer`, `never_ready`, `not_sent`, `not_answering` |
| off | refused (event 6) | `identity_held`, `no_address` |
| off | superseded | `superseded_by_on` |

What the code does, as §6.1 records: a fresh answer is a **reply line** within
`FRESH_READ_MS`; a 4660 connect is not one, so with PJLink held or switched
off a standby off ends failed `no_fresh_answer` after two reads (the
coordinator's decision), and the path is never switched. An `OFF` received
while waking stops the burst and gets its one record later: when the late
boot is put back off, or at `LATE_ADOPT_MS` (`stayed_off`). A late boot after
a failed wake applies the asked input with no second record. At start a
PJLink answer goes straight to ON with no settle wait. BOOTING with 4660 up
and PJLink never answering becomes ON when `BOOT_WINDOW_MS` ends
(`ready_4660`). A written off whose ports then refuse while `STANDBY_LOOKS` is
`silent` ends failed `refusing`, observed UNREACHABLE. An off that wrote
nothing is retried once. A resumed `ON` keeps its window from receipt and lands
`ready`; `no_fresh_answer`'s detail names `cause` (why the reads failed) and
`path`. The identity strings are read once per session (from
start-up, an address change or a silence to the next), at the first PJLink
answer, so a factory reset is caught when PJLink answers again.

- **Persists** `awol.intent` (on receipt; deleted when the intent ends),
  `awol.seen` (on each change of the observed power), `awol.wake_seen`.
- **Never**: sends Wake-on-LAN, an off or an input outside a sequence a
  Control4 command started; sends anything at start-up but reads; sends the
  4660 standby without a reply line in the last `FRESH_READ_MS`, or twice for
  one request; repeats an off whose bytes were written; acts on a datagram
  other than by reading; fights a change made outside Control4.

### 4.9 `projector/wol.lua`

```lua
local w = wol.new(ctx)     -- ctx: now, timer, log, config, send = fn(mac, port) (C4:SendWOL)
w:start(mac)               -- WOL_BURST rounds WOL_BURST_GAP_MS apart, then one round every WOL_REPEAT_MS
w:stop(why)  w:running() -> bool  w:count() -> packets sent
```

A round is one `C4:SendWOL(mac, port)` (API `32_serial_network_device/_22-SendWOL.md`)
per port of `WOL_PORTS`. Stops itself at `WAKE_WINDOW_MS` as a safety cap.
**Never**: sends without a MAC; runs two bursts; sends from a timer after
`stop`.

### 4.10 `projector/inputs.lua`

```lua
inputs.TABLE                -- §3.4 rows: { video, audio, name, pj, k01, var }, in back-panel order
inputs.by_binding(id) -> row | nil      -- a video or an audio id
inputs.by_code(code) -> row | "android" | "other" | nil   -- an INPT ? answer
inputs.cause(result, info, generic) -> a key of queue.REASONS, or generic
local s = inputs.new(ctx)   -- ctx: now, timer, log, config, queue, on_input, on_outcome [, epoch]
s:want(binding) -> row | nil, "no input <id> on this projector"
s:apply(from, done)         -- done("landed" | "accepted" | "failed" | "superseded", detail), once
s:note(result)              -- every input_read result: updates the current input
s:current() -> row | "android" | "other" | nil, since (epoch), since_ms
s:wanted() -> row | nil     s:cancel(why)    s:stop()
```

The sequence: when the last read already shows the input wanted, it reads
first and switches only if needed (so an input already shown is not re-sent,
`EC` R4); else `input_set`, then after `INPUT_SETTLE_MS` an `input_read`;
equal: landed; `android` or another input: `input_set` again, up to
`INPUT_TRIES` within `INPUT_WINDOW_MS`; then failed `input_not_confirmed`.
When PJLink cannot be read the sequence ends **accepted** with the queue's
reason (`not_read` when it gave none): there is no other read-back (`08`
R1.1).

- `from` `"proxy"` or `"programming"`: an outcome record of its own (cmd
  `"input"`); `"power"` or `"resume"`: the input step of a power-on, no
  record here (power reports the whole `ON`). `want()` with an unknown id
  records nothing: its caller refuses.
- A newer `want()` replaces the older and restarts a running sequence: the
  older command's record and `done` say superseded, or accepted when its set
  was already written; a power-on waiting for the input step follows the new
  sequence. A second `apply()` for the input in progress joins it.
- `cancel(why)` ends a running sequence (its `done` says superseded) and
  writes nothing more.
- Record reasons: `input_not_confirmed` (with `seen`), a key of
  `queue.REASONS` when nothing was written or nothing could be read,
  `not_sent`, `not_read`, `no_reply`, `projector_error` (an `ERRn`),
  `unsupported` (a 4660 `k01n`), `superseded`, `identity_held`.
- **Never** selects an input because a poll saw another one (`EP` R2); never
  builds a code outside §3.4.

### 4.11 `projector/keys.lua`

```lua
keys.KEYS     -- up, down, left, right, ok, back, menu, settings, home -> { rcnc = 0..8, k01 = id | nil, name }
keys.PROXY    -- proxy command -> key, e.g. UP, START_UP and STOP_UP -> "up"
keys.proxy(cmd) -> key, "press" | "hold" | "release"   -- nil for a command that is not a key
local k = keys.new(ctx)   -- ctx: now, timer, log, config, queue, ready = fn() -> bool[, reason], on_outcome [, epoch]
k:press(key, from) -> true | nil, reason
k:hold(key[, from]) -> true | nil, reason
k:release(key)    k:busy() -> bool    k:stop()
```

- One key in flight; extra presses refused (`key_in_flight`), never queued,
  never retried. A hold presses once now, then once `KEY_REPEAT_MS` after each
  reply, until released or `KEY_HOLD_MAX_MS` has passed since it began; a
  press with no reply in `KEY_REPLY_MS` "may have been pressed" and ends the
  hold, unrepeated.
- `ready()` returns false with a reason while the projector is not ON:
  `projector_off`, or `projector_starting` while it boots.
- Records (cmd `"key"`, what the key): one per press; one per hold, when it
  ends (`detail.hold`, `detail.presses` accepted, `detail.ended` =
  `released`, `cap`, `another_key` or a failure's reason). accepted (no
  reason); refused `projector_off`, `projector_starting`, `key_in_flight`,
  `unknown_key`, `identity_held`; failed `no_reply`, a key of
  `queue.REASONS` when nothing was written (`pjlink_held`, `no_route`,
  `expired` …; `not_sent` otherwise), `projector_error`, `unsupported` (a
  4660 `k01n`). Home has no 4660 row, so with PJLink unusable it fails with
  PJLink's reason.

### 4.12 `projector/picture.lua`

```lua
local p = picture.new(ctx)   -- ctx: now, timer, log, config, queue, on_outcome, on_blank = fn(blanked, how) [, epoch]
p:blank(state, from)         -- "On" | "Off" | "Toggle"
p:after_power_on(done)       -- done("landed" | "accepted" | "failed" | "unchanged" | "superseded", detail)
p:note(result)               -- every blank_read result
p:state() -> { blanked = bool | nil, how = "set" | "stored" | nil, at = epoch | nil, code = "11" | ... }
p:stop()
```

- Only `%1AVMT 11` and `%1AVMT 10` are built (never 2x or 3x: they share the
  one stored value, `08` R2.2). A set lands when `AVMT ?` returns the value
  set ("the projector stores On"); it is sent again once when the read-back
  disagrees.
- **Toggle** reads first: a stored `11` or `31` (blanked) sets Off, anything
  else (`10`, `30`, a 2x code) sets On, since a 2x code says nothing of the
  laser and the picture is taken as shown; a read that fails ends the Toggle
  failed `not_read`, with nothing set.
- `after_power_on`: `UNBLANK_ON_POWER_ON` off: `unchanged` (`switch_off`);
  a stored value other than `11`: `unchanged`; `11`: one `AVMT 10`, then
  landed, accepted or failed as for a set; it makes no record (power
  reports).
- Records (cmd `"blank"`, what `On`, `Off`, or `Toggle` when it could not
  read): landed (`detail.stored`, `detail.set_at`); accepted (the projector
  said `OK` and no read followed: the queue's reason, or `not_read`); failed
  `stored_other`, `no_reply`, the queue's reason when nothing was written
  (`not_sent` otherwise), `not_read`, `projector_error`; refused `bad_state`,
  `identity_held`; superseded (a later blank before this one's set was
  written; accepted when it was).
- A stored `11` that this driver did not set (a never-used unit, another
  PJLink client) is shown as "stored by the projector" (`how = "stored"`),
  never as blanked by Control4.

### 4.13 `projector/identity.lua`

```lua
local id = identity.new(ctx)
-- ctx: log, epoch, timer, config, store,
--      arp = fn() -> mac | nil       C4:GetDeviceMAC(6001) (API 32_serial_network_device/_7-GetDeviceMAC.md)
--      override = fn() -> text       the MAC Address Override property
--      search = fn() -> false | other   listener:search(); false when nothing was sent
--      listening = fn() -> bool      listener:status().bound
--      on_change = fn(verdict, info) info as id:info()
--    optional: address = fn() -> host | nil   (the bound address: where a report must come from)
--              project = fn() -> text         (the MAC Address row as the project kept it, EC L15)
id:mac() -> mac | nil, how    id:reset()    id:check(done)    id:report(ip, mac)
id:strings(t) -> "changed" | nil    id:held() -> bool    id:verdict()
id:accept_current() -> info | nil, why    id:use_previous() -> info | nil, why
id:locate() -> bool           -- a wake got no answer (EP A1): one search, if allowed
id:info() -> { mac, how, at, stored, override, arp, reported, verdict, held, checking, wifi,
               moved = ip | nil, family = "ltv" | "other" | nil, model, sver, name, clss, history }
id:stop()
```

Verdicts: **learned** (nothing stored and no override: the ARP MAC at the
dealer's address, `EP` A8); **same** (ARP equals the MAC in use, or ARP
differs and the `ACKN` from the bound address within `IDENTITY_REPORT_MS`
equals it: another interface, `EP` A6; an ARP MAC a report once vouched for is
accepted again without a search); **unverified** (no ARP entry: another
segment, `EP` N3; not a hold); **mismatch** (ARP differs and the report differs
or does not come, or no listener is bound, or no search may be sent).

- `held()` is true from a mismatch until a click (Use This Projector, Use
  Previous Projector) or a later check that finds the MAC in use again;
  **while a doubt waits for the report**; and **while the identity strings
  show another AWOL line** (`CLSS ?` other than `CLASS2`, or a firmware not
  starting `V1.`: `family = "other"`, `EP` A4). A missing ARP entry, a
  silence, time or a reset never releases a hold. Reads are never held.
- Searches: at most one per `SRCH_MIN_GAP_MS` from this module; Find
  Projector's searches are the listener's and do not count.
- A report of the stored MAC from another address only sets `info.moved`
  (Attention, §10.3); the address never moves (V17).
- **Persists** `awol.identity`. **Never** overwrites the stored MAC except on
  first learning or a click; never learns from a report or another address;
  logs a MAC only as its last two octets.

### 4.14 `projector/listener.lua`

```lua
local l = listener.new(ctx)
-- ctx: log, timer, now, config,
--      create = fn(port, delim, udp) -> ok, err   C4:CreateServer (API 33_server_sockets/_2-CreateServer.md)
--      destroy = fn(port)                         C4:DestroyServer (API 33_server_sockets/_3-DestroyServer.md)
--      broadcast = fn(payload, port)              C4:SendBroadcast (API 32_serial_network_device/_18-SendBroadcast.md)
--      address = fn() -> host | nil, mac = fn() -> mac | nil (identity:mac),
--      on_hint = fn(dg), on_ackn = fn(ip, mac)    dg = { cmd, value, mac, ip, port, at }
--    optional: epoch = fn(), on_status = fn(status)   (when bound or err changes)
l:start()            -- create(4352, "", true): no delimiter; on failure one more try per LISTEN_RETRY_MS
l:data_in(handle, data, ip, port)   -- from the global OnServerDataIn (API 33_server_sockets/_5-OnServerDataIn.md)
l:search() -> true | false, why     -- one "%2SRCH" CR broadcast to 4352; false when not bound
l:status() -> { bound, err, last = { at, cmd, ip, epoch } | nil, seen, retry_at, hints, limited, dropped, searched }
l:stop()             -- destroys only a server this object holds
```

- Each `%2…` item of a datagram is parsed (it may end with CR or with
  nothing, `08` R2.4); anything else, this controller's own search echo
  included, is logged at debug and dropped.
- An item from the bound address, or an `LKUP` or `ACKN` carrying the MAC in
  use, becomes `on_hint`, at most `HINTS_PER_MIN` a minute; every `ACKN` also
  goes to `on_ackn`.
- `search()` sends on every call while bound (a Find Projector click is one
  search); the identity check limits its own (§4.13). Without the listener
  bound no reply can be heard, so nothing is sent.
- A failed bind is reported in `status()` and the log and retried every
  `LISTEN_RETRY_MS`; the port is never fought over. `LISTEN_UDP` false: nothing
  is bound.
- Persists nothing. **Never** treats a datagram as a state.

### 4.15 `projector/store.lua`, `projector/texts.lua`, `projector/surface.lua`

```lua
local s = store.new({ get = fn(key), set = fn(key, value), delete = fn(key), log = log })
-- the driver wraps C4:PersistGetValue(key), C4:PersistSetValue(key, value), C4:PersistDeleteValue(key)
-- (API 26.5_persistence/_3-PersistGetValue.md, _4-PersistSetValue.md, _2-PersistDeleteValue.md)
s:load() -> { [key] = value }      -- every key of §3.11, read once
s:get(key) -> a copy | nil
s:put(key, value) -> true | false | nil, why   -- true written, false unchanged, nil refused (unknown key, bad shape)
s:delete(key) -> true | false | nil, why       -- put(key, nil) deletes too
s:schema() -> n | nil, newer       s:stop()
```

Only §3.11's keys exist, so no desired state can be persisted. `awol.schema`
is written as 1 when absent and never rewritten when higher or malformed;
under a newer schema the known keys are used as usual. Reads are tolerant (a
field of the wrong type dropped, an unknown field kept and carried over on
every put), writes strict (a malformed put refused and logged), only on
change; it never raises.

**`texts.lua`** (pure) turns state into the words of §10: `texts.status(s)`,
`texts.last_action(record)`, `texts.attention(items)`, `texts.power(state)`,
`texts.ports(health)`, `texts.input(current)`, `texts.picture(state)`,
`texts.projector(identity)`, `texts.found(list)`, `texts.seconds(ms)`.
`texts.REASONS` has a phrase for every key of `queue.REASONS`, of
`power.REASONS` and of the record reasons of §4.10–§4.12 and §4.17;
`texts.FAULTS` marks the refusal reasons that are faults (§1.2). Every
dealer-facing text is chosen by key; a spec checks that no key lacks a
phrase.

**The outcome record**:

```lua
record = {
  seq = n,            -- set by the surface: 1, 2, … per runtime start, no gaps
  cmd = "on" | "off" | "input" | "blank" | "key" | "action" | "unsupported",
  what = "HDMI 1" | "OK" | "Test Connection" | ...,   -- with cmd and from, which command it was
  result = "landed" | "accepted" | "failed" | "refused" | "superseded",
  reason = <a key of texts.REASONS> | nil,      -- nil only for landed or accepted with nothing to add
  detail = { ... }, ms = elapsed, at = epoch,
  from = "proxy" | "programming" | "action" | "resume" | "outside",
  event = 5 | 6 | nil,                          -- set by power for its two failure events
}
```

The module that ends a command makes its record (power for `ON` and `OFF`,
inputs, picture and keys for theirs, the proxy for the refusals of §4.16,
actions for the actions and a command with a bad parameter) and passes it to
`on_outcome`; the driver hands it to `surface:outcome`.

**`surface.lua`** writes Composer and programming, every C4 call under
`pcall`:

```lua
surface.add_variables(c4, seen, by_code)   -- OnDriverInit: §3.8 in order, seeded from awol.seen
local sf = surface.new({ c4 = C4, log = log, seen = <awol.seen>, by_code = inputs.by_code })
sf:row(name, text)   sf:var(name, value)   sf:event(id)   sf:binding_status(online)
sf:test_condition(name, params) -> bool
sf:power(new, old, why)   sf:input(current, since)   sf:picture(state)   sf:attention(items)
sf:outcome(record) -> text   sf:status(s)   sf:counts()   sf:history() -> { record, ... }   sf:stop()
```

`sf:outcome(record)` numbers the record (`seq`), keeps the last `HISTORY_MAX`
records (`sf:history()` returns copies, oldest first), logs **one line per
record**, `Outcome #<seq> <cmd> <result> <reason>: <Last Action text>` (warn
for failed, info otherwise), writes Last Action (only when the text changes:
the history, not the row, is what counts), and fires event 5, 6 or 8 as §1.2
says (`record.event` first). Rows and variables are written only on change;
events fire only for real changes, at start-up only when the state differs
from `awol.seen`.

### 4.16 `projector/proxy.lua`

Registers `dispatch.binding(5001)` handlers (`common/dispatch.lua`) and sends
notifications with `C4:SendToProxy(5001, name, params)` (API
`25_proxy/_5-ReceivedFromProxy.md`, `_6-SendToProxy.md`).

```lua
local px = proxy.new({ log, send = fn(cmd, params), power, inputs, keys, on_outcome,
                       by_binding = inputs.by_binding, epoch })
px:register(dispatch)
px:power(on)          -- ON or OFF, only when it differs from the last sent (the first after a start always goes)
px:state(new, old)    -- power's transition, as §6.5 says
px:input(row)         -- INPUT_CHANGED { INPUT = row.video }, only for a new input of §3.4
px:command(name, params)   px:stop()
```

| Proxy command | Does | Record |
| --- | --- | --- |
| `ON` | `power:request_on({ from = "proxy" })` | power's |
| `OFF` | `power:request_off({ from = "proxy" })` | power's |
| `SET_INPUT` (`INPUT`, case-tolerant) | `power:request_on({ input = id })` when off or turning off; `inputs:want` + `inputs:apply("proxy")` when on; an id outside §3.4 refused (`EC` R16) | power's or inputs'; a refusal: the proxy's (`no_input`, or `no_input_given`) |
| `UP`, `DOWN`, `LEFT`, `RIGHT`, `ENTER` | `keys:press` | keys' |
| `MENU`, `SETTINGS`, `HOME`; the `START_`/`STOP_` form of every key | `keys:press`; `keys:hold` / `keys:release` | keys' (one per press, one per hold) |
| `BACK`, `CANCEL`, `EXIT` | key back | keys' |
| volume and mute (`PULSE_VOL_*`, `START_VOL_*`, `STOP_VOL_*`, `SET_VOLUME_LEVEL`, `MUTE_*`) | refused (V15), each one | `unsupported`, reason `volume`: "Not supported by the projector: the room's receiver or soundbar controls volume" |
| `PULSE_INPUT`, `INPUT_TOGGLE`, `TV_VIDEO`, `SET_DEFAULT_INPUT` | refused (`AV` A14, A15) | `unsupported`, reason `choose_input`: "Not supported: choose an input" |
| `PASSTHROUGH` (`PASSTHROUGH_COMMAND`) | the named command, through this table | the named command's |
| `GET_DEFAULT_INPUT`, `DISCONNECT_OUTPUT` | logged, nothing sent (`AV` A15, A16) | none (informational) |
| anything else (channel, tone, number, transport, `INFO`, `GUIDE`, `RECALL`, `PAGE_*`, `PIP`, `CLOSED_CAPTION`, `PULSE_ASPECT_RATIO`, `EMIT_*`, unknown names) | logged at debug (`AV` A9, A10, A17) | `unsupported`, reason `unsupported`: "Not supported by the projector: <name>" |

Command names come from PP `28_tv_proxy_commands/` and
`18_projector_proxy_commands/`; the plain d-pad names that neither page lists
are handled anyway (`AV` A10).

### 4.17 `projector/actions.lua`

```lua
local ac = actions.new({ log, now, epoch, timer, transport, queue, identity, listener, power, picture, keys,
                         surface, texts, on_outcome, address = fn() -> host | nil,
                         pjlink = <projector.pjlink>, evidence = <transport.evidence> })
ac:register(dispatch)   ac:ackn(ip, mac)   ac:stop()
```

Registers `dispatch.actions` for §3.6 and `dispatch.commands` for §3.10.
Test Connection and Find Projector only read (`ac:ackn` collects Find
Projector's replies); Use This Projector and Use Previous Projector change
only the driver's own identity. Picture Blank goes to `picture:blank`, Send
Key to `keys:press`, which make their own record; a parameter outside the
command's LIST is refused here (`bad_state` or `unknown_key`). Every action
and command ends in exactly one record (cmd `"action"` for the actions).

### 4.18 `driver.lua` (the coordinator's)

| Entry point | Does |
| --- | --- |
| `OnDriverInit(dit)` | `surface.add_variables` from the persisted `awol.seen`; `C4:AllowExecute(false)` in a release build (as the scaffold); nothing else (FUND `28_api_specific_info/_2-DRIVERINIT.md`) |
| `OnDriverLateInit(dit)` | build the objects in dependency order (store, tcp_tx, transport, queue, identity, wol, inputs, picture, keys, listener, power, proxy, actions); replay the properties; the OS check; Debug Mode's deadline; `queue:set_unsupported` from `awol.unsupported`; `listener:start()`; `power:start(dit)`; `C4:GetBoundProviderDevice` for the Inputs row at late init and at each power-on (API `32/_4`; 0 means nothing bound, HOUSE) |
| `OnDriverDestroyed` | every object's `stop()`, the listener's (which destroys only the UDP server it holds) and the store's last; `tcp_tx.invalidate()`, which closes every TCP client and link the driver holds (`AV` A73); nothing sent to the projector |
| `OnDriverRemovedFromProject` | the same; **no** command to the projector (`EC` L7) |
| `OnNetworkBindingChanged(6001, bound)` | `power:hint("address")` and `transport:k01_close`; with no address: the queue cleared with its reason, binding offline, Status "No address" (`EC` N3–N5) |
| `OnConnectionStatusChanged` | logged only (route C never connects 6001) |
| `OnServerDataIn` | `listener:data_in` |
| `ReceivedFromProxy`, `ExecuteCommand`, `OnPropertyChanged` | `common/dispatch.lua` |
| `TestCondition(name, params)` | `surface:test_condition` |

**What `driver.lua` computes itself**: the Status row (`texts.status`), the
Attention items, the Control Ports row, the start record ("Director started;
projector off", "Updated to build N; projector on, HDMI 2"), Debug Mode's
automatic Off after `DEBUG_HOURS`, `awol.controller` and `awol.unsupported`.
The proxy device's id, for the Inputs row, comes from
`C4:GetBoundConsumerDevices(C4:GetDeviceID(), 5001)` (API
`32_serial_network_device/_3-GetBoundConsumerDevices.md`,
`22_miscellaneous/_11-GetDeviceID.md`). The PJLink Password property bypasses
`common/dispatch.lua`'s debug line, so the password never reaches the log.

**Wiring**: the queue's `on_result` feeds `power:note`, `inputs:note` and
`picture:note` (power passes the identity strings to `identity:strings`
itself); `on_unsupported` persists `awol.unsupported`; every `on_outcome`
goes to `surface:outcome`; power's `on_state` goes to `surface:power` (with
`why`), `proxy:state` and the Status row; the listener's `on_hint` to
`power:hint("datagram")`, `on_ackn` to `identity:report` and `actions:ackn`;
`ctx.epoch` is `os.time`; wol's `send` is `C4:SendWOL`; identity's
`listening` is `listener:status().bound`. `OnServerDataIn` joins the globals
of `.luacheckrc`. The coordinator also writes `config.lua`, `driver.xml` and
the fake runtime's additions (§11.1).

### 4.19 Two flows

**A source picked while the projector is in standby** (`EC` R1; possibly
`SET_INPUT` before `ON`, possibly each twice):

1. `SET_INPUT {INPUT=1000}`: `power:request_on({ input = 1000 })` (the
   projector is off). `ON`: the same intent, no second sequence.
2. `power`: MAC known, identity not held: WAKING; `wol:start(mac)`; a probe
   (a 4660 connect) every 2 s through the queue.
3. A probe is accepted (the link stays open): BOOTING; `wol:stop`;
   `identity:check`; proxy `ON`.
4. PJLink answers and `BOOT_SETTLE_MS` passed: ON; event Powered On;
   `picture:after_power_on`; `inputs:apply`: `%1INPT 31`, settle,
   `%1INPT ?` = `31`: landed; proxy `INPUT_CHANGED {INPUT=1000}`; Last Action
   "On: landed in 41 s (HDMI 1 confirmed)".

**Room Off while on** (`EC` R5): `OFF`: the last reply line is younger
than `FRESH_READ_MS`, or an `input_read` is queued first (two at most). Then the off path:
`standby`, 4660 `Power_Off`, `k01y`; or `shutdown`, `%1POWR 0`,
`%1POWR=OK`. SHUTTING_DOWN; probes every 2 s; two silent contacts at least
`CONFIRM_SILENCE_MS` apart after `OFF_MIN_HOLD_MS`: OFF; proxy `OFF`; event
Powered Off; Last Action "Off: landed in 7 s".

---

## 5. Wire contracts

All projector facts in this section are FW from `08` unless marked.

### 5.1 The PJLink exchange (TCP 4352)

| Step | Action | Deadline | Outcomes |
| --- | --- | --- | --- |
| 1 | connect to the binding's address, port 4352 | `CONNECT_MS` (3 s) | `refused`, `unreachable`, `connect_timeout`, `error` |
| 2 | read the greeting line | `GREETING_MS` (3 s) | `busy` (accepted, no greeting: another client holds the one thread, UNIT; the server has no timeout, with or without a password, `08` R2.1), `greeting_closed`, `overflow` |
| 3 | the greeting decides, inside the same callback: `PJLINK 0 ` writes the line; `PJLINK 1 <8 lower-case hex>` writes `auth_prefix .. line` when a password is set, else closes as `auth_required`; `PJLINK ERRA` closes as `auth_rejected`; anything else closes as `not_pjlink` | — | as listed; nothing written in the last three |
| 4 | read one reply line | `REPLY_MS` (5 s); `KEY_REPLY_MS` (5 s) for `RCNC`, which replies after the key was injected | `replied`; `no_reply` (closed after the write with nothing: the firmware's answer to a line it does not know, UNIT); `reply_timeout`; `auth_rejected` (`PJLINK ERRA` after a wrong digest) |
| 5 | close | — | — |

A server that rests (§6.2) is not contacted: `resting`. An abandoned `busy`
connection is later accepted by the projector, which reads end-of-file and
goes back to `accept()` **without closing it** (`08` R2.1): each costs the
projector a socket. So after `PJLINK_BUSY_LIMIT` (2) busy outcomes in a row
PJLink rests `PJLINK_REST_MS`, doubling to `PJLINK_REST_MAX_MS`.

### 5.2 PJLink lines

Every line the driver can build (V23 lists what it cannot). "Reply (class)"
is the firmware's, fixed per command (`08` R2.2); the codec accepts any.

| Name | Line | Reply (class) | What it proves | Retry after the write |
| --- | --- | --- | --- | --- |
| `POWR_Q` | `%1POWR ?` | `%1POWR=1` (1), always | the PJLink app runs; **never** power | once |
| `INPT_SET` | `%1INPT 31`, `32`, `33`, `34` only | `%1INPT=OK` (1), sent **before** the switch | receipt only | by `inputs`, after a read-back |
| `INPT_Q` | `%1INPT ?` | `%1INPT=31`–`34` (an input), `=0` (another source), `=ERR3` (an Android screen in front) | the input LiveTV shows | once |
| `AVMT_SET` | `%1AVMT 11` (laser off), `%1AVMT 10` (laser on) | `%1AVMT=OK` (1), sent before the action | receipt | by `picture`, after a read-back |
| `AVMT_Q` | `%1AVMT ?` | `%1AVMT=<stored>` (1): the last code set over PJLink; `11` on a never-used unit | the stored value, not the laser | once |
| `RCNC` | `%2RCNC 0` … `8` | `%2RCNC=OK` (2), **ending CR CR**, after the key was injected; `=ERR2` for `9` | receipt (firm) | **never** |
| `NAME_Q`, `INF1_Q`, `INF2_Q`, `INFO_Q`, `CLSS_Q` | `%1NAME ?` … `%1CLSS ?` | text (1): the device name or `AWOL`, `AWOL VISION`, the stored product name (`LTV-3500Pro` on the unit, UNIT), `Tri-Chroma Laser`, `CLASS2` | identity strings | once |
| `SVER_Q` | `%2SVER ?` | `%2SVER=V1.00.1A.20250506.<dlp>.<mcu>` (2) | the firmware | once |
| `POWR_OFF_FULL` | `%1POWR 0` | `%1POWR=OK` (1), then a full Android shutdown | receipt | **never**; only when `POWER_OFF_PATH` = `shutdown` |
| `SRCH` (UDP) | `%2SRCH` + CR, broadcast to 4352 | `%2ACKN=<MAC>`, upper case, no terminator, to port 4352 | who answers, and their wired MAC | — |

The firmware sends `ERR3` only for `INPT ?` and `ERR2` only for `RCNC 9`;
`ERR1`–`ERR4` are still parsed: `ERR3` elsewhere is "not now", `ERR4` is
logged as a projector fault, `ERR1`/`ERR2` end the job failed.

### 5.3 The 4660 link and frames

| Step | Action | Deadline | Outcomes |
| --- | --- | --- | --- |
| open | connect to port 4660 with `nodelay` (no greeting, `08` R3.3); the accept loop sleeps 100 ms after each accept | `CONNECT_MS`; `PROBE_CONNECT_MS` (1.5 s) for a probe | `connected`; as §5.1 step 1 |
| send | one frame in one `Write`; nothing else until its reply or deadline | — | — |
| reply | one line: `k01y` (ack) or `k01n` (nak), CR | `K01_REPLY_MS` (3 s); `KEY_REPLY_MS` for keys | `replied`; `no_reply` (deadline: the link closes itself); `reply_closed` |
| close | after a timeout, an error, an address change, when the projector goes off, at stop | — | — |

v1's frames (each ends in CR; ids as `FP` §3.2):

| Id | Frame | Kind | Reply and order | Confirmed by |
| --- | --- | --- | --- | --- |
| `power_off` | ``k01s`000`` (`k01s`, 0x60, `000`) | toggle | `k01y` **first**, then Android's power key on its own thread (short press: sleep) | two silent contacts (§6.1) |
| `input_hdmi1`, `_hdmi2`, `_hdmi3`, `_av` | `k01sB014`, `k01sB024`, `k01sB034`, `k01sB001` | absolute | `k01y` after the source broadcast, before the switch | PJLink `INPT ?` |
| `key_up`, `_down`, `_left`, `_right`, `_enter` | `k01sU000`–`U004` (Android keys 19–22, 66 ENTER) | key | `k01y` while the key is still in flight | receipt only |
| `key_menu`, `key_back`, `key_settings` | `k01sU006`, `U007` (BACK), `U008` | key | as above | receipt only |

Matching is exact for these rows (`08` R3.1): `k01sU004` followed by LF
matches nothing, so the driver never adds an LF. 4660's ENTER (key 66) is
not PJLink's OK (DPAD_CENTER): the same in most screens, ASSUMED; G1 and G6
compare.

### 5.4 What `08` settled, and what is still pending

| Value | Now | Was | Still pending |
| --- | --- | --- | --- |
| 4660 query frames | none exist | expected seven | — (H1 may confirm a guess gets no reply) |
| 4660 volume set, mute on/off | stubs, no reply: never sent | absolute volume, discrete mute | — |
| 4660 picture presets | no handler: never sent | ten presets | H22 for the SDR command (out of v1) |
| 4660 key 202 | no reply; ASSUMED no effect: never sent | possible discrete standby | G5 (optional) |
| 4660 matching | pure prefix for value rows; exact rows exact | strict | H5, G6 confirm |
| PJLink reply class | per command (§5.2) | echoed | C4 confirms |
| PJLink reply end | CR; `RCNC` CR CR | CR assumed | C2 confirms |
| PJLink auth | MD5, lower-case seed, no timeout in practice | 30 s timeout | H14 (see Q7) |
| PJLink `INPT` with an unknown valid pair | `OK` and HDMI 1 | ERR2 | — |
| `AVMT ?` | last code set over PJLink, kept across reboots; `11` fresh | stored value | G4, H16 (the laser across a standby) |
| UDP search reply | port 4352, no terminator, upper case | unknown | C12 confirms |
| Notifications | `LKUP` at every network-up, `POWR=1` once per process, `INPT` per broadcast, from ephemeral ports | after boot | G7, H7 (does a resume count as a network-up) |
| Input notifications after PJLink is switched on in the menu | only after the next reboot | — | — |
| What the ports show in standby | — | — | **H7** |
| Whether the remote's standby and 4660's are the same | ASSUMED yes (same key) | — | **H7** |
| Wake-on-LAN from each off | — | — | **H7**, H7c |
| SVER's last two fields | — | — | C3 |

### 5.5 Wake-on-LAN

`C4:SendWOL(mac, port)` (API `32_serial_network_device/_22-SendWOL.md`): a
broadcast magic packet, no confirmation, local network only, "does not work
over WiFi". A round sends one packet per port of `WOL_PORTS` (9 and 7: the
card ignores the port, `03` §10.1; a firmware filter might not, ASSUMED).
`WOL_BURST` (3) rounds `WOL_BURST_GAP_MS` (500) apart, then one round every
`WOL_REPEAT_MS` (2000) until a server answers or `WAKE_WINDOW_MS` ends.
Confirmed only by a server answering. The 4660 app re-arms Ethernet
Wake-on-LAN at every boot and connectivity change (`08` R3.4). A packet to a
projector that is on is ignored (ASSUMED, H9). Never two bursts; a new burst
only for a new Control4 `ON` after a failed one.

### 5.6 UDP 4352

In (the listener, `LISTEN_UDP`, no delimiter): `%2LKUP=<MAC>` at every
network-up of the projector, `%2POWR=1` once per process life, `%2INPT=3x`
per input-change broadcast with no de-duplication, each + CR from an
ephemeral port to the remote IP's port 4352; `%2ACKN=<MAC>` with no
terminator, to port 4352, in answer to a search (`08` R2.4). Never
`%2POWR=0`. Each becomes a read, never a state (`EP` rule 12). A resume from
standby may send nothing (no new process, perhaps no network change: H7,
G7), so the probe, not a datagram, ends a wake.

Out: `%2SRCH` + CR by `C4:SendBroadcast(payload, 4352)` on Find Projector,
and at most once per `SRCH_MIN_GAP_MS` (5 min) for the identity check
(V16). The reply comes to the listener's port whatever the source port, so
OS 3.x's ephemeral source port (the argument is 4.0+, API `32/_18`) does not
matter.

### 5.7 Idempotency and what counts as confirmed

| Command | Server | Kind | Confirmed by | After its bytes were written |
| --- | --- | --- | --- | --- |
| every query | PJLink | read | the reply | retried once, new connection (queue) |
| `INPT 3x`, 4660 input | both | absolute | `INPT ?` equals it after `INPUT_SETTLE_MS` | re-sent only after a read-back disagrees, ≤ `INPUT_TRIES` in `INPUT_WINDOW_MS` (`inputs`) |
| `AVMT 11`/`10` | PJLink | absolute | `AVMT ?` equals it (stored value) | re-sent once if the read-back disagrees (`picture`) |
| `RCNC n`; 4660 keys | both | key | `OK`/`k01y` (accepted) | **never** |
| 4660 `power_off` | 4660 | toggle | two silent contacts | **never** (a second press may turn it back on, `EP` P16); a new attempt only for a new Control4 `OFF`, after a fresh answer |
| `POWR 0` | PJLink | one-way | two silent contacts | never (the next Control4 `OFF` may send it again: harmless) |
| Wake-on-LAN | UDP | harmless when on | a server answering | repeated in the bounded burst |
| `%2SRCH` | UDP | read, network-wide | `ACKN` | rate-capped |

Fallback to the other server happens only when nothing was written (§4.7).
For a 4660 frame, a missing ACK never means "not executed": the ACK comes
before the effect, and a lost ACK may follow an executed command (`08`
R3.2).

---

## 6. State machines

### 6.1 Power

Observed states (internal name, Composer word): **UNKNOWN** (Unknown),
**OFF** (Off), **WAKING** (Waking), **BOOTING** (Starting), **ON** (On),
**SHUTTING_DOWN** (Turning Off), **UNREACHABLE** (Not Answering). The desired
state (`on`, `off`, none) and the **intent** (a running Control4 command with
its deadline) are kept apart from it (`EP` rule 2).

Evidence (§4.1): **answer**, **up**, **refused**, **silent**. "Silence
confirmed" means two `silent` contacts at least `CONFIRM_SILENCE_MS` apart
with no answer or up between; if H7 shows that standby refuses instead,
`STANDBY_LOOKS` = `refused` makes two `refused` contacts count the same.
"Ready" means a PJLink `answer` (or, while PJLink is unusable for a reason of
§6.2, a 4660 `answer`) and `BOOT_SETTLE_MS` since the first `up`.

| From | Event | Guard | To | Actions | Control4 is told |
| --- | --- | --- | --- | --- | --- |
| UNKNOWN | start (`pw:start`) | — | UNKNOWN | one `input_read`, one probe; no command | — |
| UNKNOWN | answer or up | — | ON when PJLink answered, with no settle wait; else BOOTING | `identity:check`; the identity strings at the first PJLink answer | proxy `ON` and `INPUT_CHANGED` once; events only if `awol.seen` said otherwise (`EC` L12, L14), and Turned On Outside Control4 only if no `awol.intent` was found at start |
| UNKNOWN | silence confirmed | — | OFF | — | proxy `OFF` once; event as above |
| UNKNOWN | Control4 `ON` or `OFF` | — | UNKNOWN | the intent waits for the first read, its deadline running; then as from the state found | — |
| UNKNOWN, OFF, BOOTING | refused on both servers beyond `BOOT_WINDOW_MS`, with `STANDBY_LOOKS` = `silent` | — | UNREACHABLE | backoff polling | Status, Attention |
| OFF | Control4 `ON` | address, MAC, identity not held, not V31's guard | WAKING | `wol:start`; probe every `POLL_TRANSITION_MS`; deadline `WAKE_WINDOW_MS` | Status "Waking …" |
| OFF | Control4 `ON` | no MAC, no address, or held; or V31's guard | OFF | outcome refused with the reason | Power On Failed for a fault (`no_mac`, `no_address`, `identity_held`), none for the guard (`startup_guard`); Last Action |
| OFF | answer or up, no intent | — | BOOTING (outside) | `identity:check` | proxy `ON` |
| WAKING | answer or up | — | BOOTING | `wol:stop`; `identity:check` | proxy `ON` |
| WAKING | `WAKE_WINDOW_MS` ends | — | OFF | `wol:stop`; outcome failed `no_answer`; a boot within `LATE_ADOPT_MS` is adopted: it applies the asked input with no second record | Power On Failed; Last Action with the likely causes (`EP` S2, N3, N7) |
| WAKING | Control4 `OFF` | — | OFF | `wol:stop`; the `ON` superseded; the `OFF`'s record comes later: when a boot within `LATE_ADOPT_MS` is put back off once ready (`silence`, `EC` R8), or at `LATE_ADOPT_MS` (`stayed_off`) | Last Action "On cancelled by Off" |
| BOOTING | ready | — | ON | with an intent: `picture:after_power_on`, then `inputs:apply`; with desired off: the off sequence | event Powered On (and Turned On Outside Control4 without an intent); `INPUT_CHANGED` after the read-back |
| BOOTING | `BOOT_WINDOW_MS` ends with 4660 up and PJLink never answering | — | ON (`ready_4660`) | as ready | as ready |
| BOOTING | silence confirmed | — | OFF | — | proxy `OFF` (turned off again, `EP` R3) |
| ON | Control4 `OFF` | a reply line within `FRESH_READ_MS` (else up to two `input_read`s first), identity not held | SHUTTING_DOWN | the off path (§6.6) | Status "Turning off …" |
| ON | Control4 `OFF` | the off path's server unusable | ON | outcome failed with the reason; no switch to the other path (a different meaning, `EP` rule 9) | Power Off Failed |
| ON | Control4 `OFF` | no reply line after the two reads (PJLink held, switched off, or asking a password) | ON | outcome failed `no_fresh_answer`; the standby toggle is never sent without a fresh answer, and the path is never switched to the shutdown (the coordinator's decision) | Power Off Failed |
| ON | silence confirmed, no intent | — | OFF | `transport:k01_close` | proxy `OFF`; events Powered Off, Turned Off Outside Control4 |
| ON | Control4 `ON` | — | ON | `inputs:apply` when an input came | — |
| SHUTTING_DOWN | the off failed with `written = false` | — | ON | one more attempt allowed (nothing reached the projector) | — |
| SHUTTING_DOWN | the off answered `nak`, `no_reply` or `reply_timeout` | — | SHUTTING_DOWN | watch for silence; **no** second off | — |
| SHUTTING_DOWN | silence confirmed, `OFF_MIN_HOLD_MS` passed | — | OFF | `transport:k01_close` | proxy `OFF`; event Powered Off; outcome landed |
| SHUTTING_DOWN | `OFF_WINDOW_MS` ends, still answering | — | ON | outcome failed; **no** retry | Power Off Failed: "still answering 60 s after the off; not repeated" |
| SHUTTING_DOWN | Control4 `ON` | — | SHUTTING_DOWN | desired on; at OFF the wake sequence starts (`EC` R7) | Status "Turning off; will wake again" |
| SHUTTING_DOWN | Control4 `OFF` | — | SHUTTING_DOWN | joins the running off: no second record and **nothing written again**, even when the first off's acknowledgement is late (the standby is a toggle) | — |
| SHUTTING_DOWN | refused contacts after a written off, with `STANDBY_LOOKS` = `silent` | — | UNREACHABLE | outcome failed `refusing` | Power Off Failed |
| UNREACHABLE | answer or up | — | ON or BOOTING | `identity:check` | as from OFF |
| UNREACHABLE | silence confirmed | — | OFF | — | proxy `OFF` |
| any | identity mismatch | — | (kept) | the queue refuses state-changing jobs | Attention; Needs Attention |
| any | address cleared | — | UNKNOWN | queue cleared with its reason; binding offline | Status "No address" |

An `ON` sequence lands when the projector is ready and, if an input was
asked, the input is confirmed; **Power On Failed** fires when either part
fails. A sequence interrupted by an update resumes at late init with
`DIT_UPDATING` until its deadline (V20); one interrupted by a Director start
is dropped with Last Action (`dropped_at_start`). After an update or a
Director start during WAKING or BOOTING, **Powered On fires when the
projector becomes ready**: `awol.seen` holds `off` for both states (§3.11);
Turned On Outside Control4 joins it only when no `awol.intent` was found at
start (none persisted means no Control4 `ON` was running).

**Polling** (§6.4 values): OFF, one probe (a 4660 connect) every
`POLL_OFF_MS`; WAKING, BOOTING, SHUTTING_DOWN, every `POLL_TRANSITION_MS` (a
probe while the link is closed, a PJLink `input_read` once it is open); ON,
one `input_read` every `POLL_ON_MS`, and when PJLink is not usable a 4660
probe instead (the link open and a connect accepted is all 4660 can tell);
UNREACHABLE, from `POLL_BACKOFF_MS` doubling to `POLL_BACKOFF_MAX_MS`; a
hint polls at once (rate-capped).

### 6.2 Server health

| Server | State | Entered by | Left by | Usable |
| --- | --- | --- | --- | --- |
| both | `unknown` | start, address change | any outcome | yes |
| both | `ok` | an `answer` | any failure below | yes |
| PJLink | `busy` | one `busy` | an answer | yes (`busy` once more starts the rest) |
| PJLink | (occupied) | one of the driver's own exchanges has waited `GREETING_SLOW_MS` for its greeting | that exchange's end | no (`pjlink_slow`); the state shown stays as it was |
| PJLink | `resting` | `PJLINK_BUSY_LIMIT` busy in a row; rest `PJLINK_REST_MS`, doubling to `PJLINK_REST_MAX_MS` | the rest's end (then one try) | no |
| PJLink | `off` | refused while 4660 answers, beyond `BOOT_WINDOW_MS` (`EP` S1) | an answer; one try every `PJLINK_OFF_RETRY_MS` | no |
| PJLink | `auth_required` / `auth_rejected` | the greeting asks, no password / `ERRA` | `password_changed()` | no |
| PJLink | `not_pjlink` | a greeting that is not PJLink's | address change | no |
| both | `refused` / `silent` | that outcome | any answer | yes (the power machine decides what it means) |
| 4660 | `mute` | `K01_MUTE_LIMIT` (3) `no_reply` in a row to v1's frames, which always answer, over at least `K01_MUTE_SPAN_MS` (`EP` P12) | an answer; one frame is let through every `K01_MUTE_RETRY_MS`, without which mute could never end | no (except that frame) |

Outcomes that leave health as it is: on PJLink `greeting_closed`,
`no_reply`, `reply_timeout`, `reply_closed`, `overflow`, `error`,
`cancelled`; on 4660 `connected` (it only marks 4660 up), `reply_closed`,
`overflow`, `error`, `cancelled` (a `no_reply` counts toward `mute`); and
`resting` or `unusable`, which were not attempted. Each health state carries
its reason key: `not_contacted`, `answered`, `pjlink_held`, `pjlink_off`,
`pjlink_password_required`, `pjlink_password_rejected`, `not_pjlink`,
`refused`, `unreachable`, `k01_mute`.

**Busy and hung told apart**: PJLink `busy` while 4660 answers is another
client (`EP` T1); PJLink `busy` and 4660 `mute` together, three times over
more than a minute, is a hung Android (`EP` P12): Attention "the projector's
software is not responding".

### 6.3 Command lifecycle

`received` → `refused` (with the reason) | `queued` → `superseded` |
`expired` | `in flight` → `receipt` (a reply) or `failed` (no route, `nak`,
`ERR1`/`ERR2`, a write with no reply) → for absolute commands `confirming`
(the read-back) → `landed` | `failed`; for keys the receipt ends as
`accepted`. Power commands are the sequences of §6.1. Each end produces one
outcome record (§4.15).

### 6.4 Constants and switches (`config.lua`)

| Name | Default | Tuned or settled by |
| --- | --- | --- |
| `CONNECT_MS` | 3000 | K14, C14 |
| `PROBE_CONNECT_MS` | 1500 | HOUSE (`bridge/sweep.lua`: 1.5 s on this LAN) |
| `GREETING_MS` | 3000 | H4, C1 (an idle unit greets at once) |
| `GREETING_SLOW_MS` | 500 | H4 (an idle unit greets at once) |
| `REPLY_MS` | 5000 | C14 |
| `KEY_REPLY_MS` | 5000 | G1 (`FP` `ui_busy`) |
| `K01_REPLY_MS` | 3000 | G6 |
| `PJLINK_BUSY_LIMIT`, `PJLINK_REST_MS`, `PJLINK_REST_MAX_MS` | 2, 30000, 300000 | `EP` §7 |
| `PJLINK_OFF_RETRY_MS` | 300000 | `EP` S1 |
| `K01_MUTE_LIMIT`, `K01_MUTE_SPAN_MS`, `K01_MUTE_RETRY_MS` | 3, 60000, 60000 | `EP` P12 |
| `POLL_ON_MS`, `POLL_OFF_MS`, `POLL_TRANSITION_MS` | 30000, 60000, 2000 | `EP` §7; H7 |
| `POLL_BACKOFF_MS`, `POLL_BACKOFF_MAX_MS` | 60000, 300000 | `EP` P12 |
| `CONFIRM_SILENCE_MS` | 5000 | H7 |
| `STANDBY_LOOKS` | `silent` (or `refused`) | H7 |
| `FRESH_READ_MS` | 3000 | `EP` §7 |
| `WOL_PORTS` | `{ 9, 7 }` | H7 (a dev build may use the live fake's port, `FP` §7.2) |
| `WOL_BURST`, `WOL_BURST_GAP_MS`, `WOL_REPEAT_MS` | 3, 500, 2000 | `EP` §7 |
| `WAKE_WINDOW_MS`, `BOOT_WINDOW_MS` | 180000, 180000 | H7 (DOC: about 90 s to controllable, `01` §3) |
| `BOOT_SETTLE_MS` | 5000 | H7, H15 (SPEC: about 10 s unreliable after power-on, `03` §3.5; the read-back covers the rest) |
| `LATE_ADOPT_MS` | 300000 | — |
| `INPUT_SETTLE_MS`, `INPUT_TRIES`, `INPUT_WINDOW_MS` | 2000, 3, 30000 | H15, G2 |
| `OFF_MIN_HOLD_MS`, `OFF_WINDOW_MS` | 5000, 60000 | H7 |
| `KEY_REPEAT_MS`, `KEY_HOLD_MAX_MS` | 250, 10000 | G1 |
| `HINTS_PER_MIN`, `LISTEN_RETRY_MS`, `SRCH_MIN_GAP_MS` | 10, 3600000, 300000 | K9, C12 |
| `IDENTITY_REPORT_MS` | 3000 | C12, H2 (the reply has no delay, `08` R2.4) |
| `STARTUP_REPLAY_MS` | 30000 | K10 (parked) |
| `DEBUG_HOURS` | 8 | house convention |
| `HISTORY_MAX` | 50 | — (the surface's record history, §4.15) |
| `POWER_OFF_PATH` | `standby` (or `shutdown`) | **H7**, §6.6 |
| `K01_KEEP` | true | H6, H21 (V6) |
| `CLOSE_FROM_TIMER` | false | K14 |
| `LISTEN_UDP` | true | K9, G7 (V18) |
| `UNBLANK_ON_POWER_ON` | true | H16, owner Q3 |
| `GUARD_STARTUP_ON` | true | owner Q5, K10 (V31) |
| `ROUTES` | §4.5 | V7's checks |

### 6.5 What Control4 is told, and when

| Message | Sent when | Never |
| --- | --- | --- |
| proxy `ON` | first answer or up after OFF, UNKNOWN or UNREACHABLE (V21; owner Q1); the first after each runtime start always goes | at the Wake-on-LAN; twice in a row within one runtime start |
| proxy `OFF` | silence confirmed (departure D1); the first after each runtime start always goes | at the off's receipt; twice in a row within one runtime start |
| `INPUT_CHANGED {INPUT = video id}` | a read-back shows an input of §3.4 different from the last sent; once at start | on `OK` alone; for Android or "other" |
| `MUTE_CHANGED`, `VOLUME_LEVEL_CHANGED` | never in v1 (V15) | — |
| `SetBindingStatus(6001)` | `online` after an answer; `offline` when silence is confirmed or the address is cleared | — |
| events | §3.7; 1 to 4 through `why.events`, 5 and 6 through `record.event`, 7 to 10 from the surface | at start unless `awol.seen` differs (`EC` L12); Turned On Outside Control4 at start only without an `awol.intent` found |

### 6.6 The off path: what H7 decides

H7 runs the standby matrix for (a) the remote's power key, (b) 4660
`Power_Off`, (c) PJLink `%1POWR 0`: what the ports show for 3 minutes, then
whether a Wake-on-LAN burst wakes the projector and how long until the ports
answer. H7a looks for a window where the ports answer while the screen is
dark.

| H7 finds | `POWER_OFF_PATH` | `Power Off Method` (V24) | Note |
| --- | --- | --- | --- |
| Wake-on-LAN undoes (b), no dark window | `standby` | shipped only if it undoes (c) too, default `Standby (like the remote)` | fast resume; the toggle guarded by `FRESH_READ_MS` |
| Wake-on-LAN undoes (b), and a dark window exists | `shutdown` if it undoes (c); else `standby` only if H8 shows the key in the window does not light the picture | not shipped | the toggle hazard (`EP` P16) |
| Wake-on-LAN undoes (c) only | `shutdown` | not shipped | AWOL's own pattern (`02`) |
| Wake-on-LAN undoes neither | `standby` (the off works) | not shipped | network power-on is impossible: Power On Failed says so; owner question Q4 (IR later) |
| (b) is not the same state as (a) | the path whose off Wake-on-LAN undoes; the remote's own off is reported as it is | — | `08` R1.4 assumed them equal |

The choice is a `config.lua` value set before the first install; it is not a
release-1 frame item (it changes no XML) unless the property ships.

---

## 7. Failure and lifecycle behaviour

Every case of the two edge-case notes, by id: A = automatic, O = offered (a
click), F = forbidden without a click. "Where" names the section that
implements it.

### 7.1 The projector and the network (`EP`)

| Case | Decision | Where |
| --- | --- | --- |
| A1 new address | A: report; Wake-on-LAN still goes by MAC; after a wake that gets no answer, one search; an `ACKN` with the stored MAC from another address puts "the projector now answers at 10.0.2.161: type it in Connections ▸ Network" in Attention. F: moving the address (v1, V17, Q2) | §4.13, §4.14, §10.3 |
| A2 another device at the address | A: hold every state-changing command, report; reads only | §4.13 (mismatch) |
| A3 same model replaced | A: hold, report. O: Use This Projector | §3.6, §4.13 |
| A4 another AWOL model or line | A: the LTV family (`CLSS ?` = `CLASS2`, `SVER` starting `V1.00.`) is offered Use This Projector; another line is refused with Status (Q9). F: LTV-only commands to it | §4.13, §10.1 |
| A5 two projectors | A: each device keys on its own MAC; the first device binds UDP 4352, the second polls | V18 |
| A6 Ethernet to Wi-Fi | A: ARP shows another MAC while `ACKN` still reports the wired one (the firmware always reports the wired MAC, `08` R2.4): verdict same, Attention "the projector seems to be on Wi-Fi: Wake-on-LAN is not confirmed there". F: replacing the wake MAC | §4.13, §10.3 |
| A7 MAC mismatch | A: hold, each source shown in the MAC Address row. O: Use This Projector | §4.13 |
| A8 first contact | A: learn at the dealer's address. O: MAC Address Override | §4.13 |
| A9 renamed | A: shown in the Projector row. F: keying on it, renaming the device | §10.4 |
| S1 PJLink switched off | A: PJLink health `off`; input and the eight shared keys go to 4660 (same meaning); laser blank, Home and every read-back are lost, so inputs end accepted, not confirmed; Attention names the menu path; one PJLink try every 5 min. The input notifications return only after the projector's next reboot (`08` R2.4) | §6.2, §10.3 |
| S2 Wake-on-LAN off in the menu | A: the burst ends at its window; Power On Failed; Attention. (The 4660 app re-arms Ethernet Wake-on-LAN at each boot, `08` R3.4; H12.) F: endless packets | §6.1 |
| S3 PJLink password | A: MD5 with the property; one `ERRA` stops PJLink until the property changes; 4660 carries what it can. F: advising a factory reset; logging the password or a digest | V22, §6.2 |
| S4 remote IP empty or elsewhere | A: polling is the baseline; when two input changes seen by polls came with no `%2INPT=` datagram while the listener is bound, Attention "instant updates off: set the projector's PJLink remote IP to 10.0.2.10". F: trusting datagrams | §4.14, §10.3 |
| S5 firmware update resets settings | A: the reset switches PJLink off, so it shows in two steps. First S1's signature (PJLink refuses while 4660 answers, beyond `BOOT_WINDOW_MS`): Status `On (PJLink switched off)`, Attention's PJLink item, inputs accepted but not confirmed, laser blank and Home failing with that reason. Then, once the owner switches PJLink on and it answers, the identity strings of that session show `SVER` changed or the name back to `AWOL`: the settings-reset item, Needs Attention, `awol.unsupported` cleared. F: re-applying settings | §4.8, §4.13, §10.3 |
| S6 firmware changes behaviour | A: unsupported marking; same-meaning fallback only. O: none in v1. F: switching the off path by itself | §4.7 |
| S7 factory reset | as S5 without the version change | as S5 |
| P1 on | A: one `input_read` every 30 s | §6.1 |
| P2 remote's standby | A: silence confirmed: OFF, Powered Off, Turned Off Outside Control4. F: waking it again; driving the room | §6.1 |
| P3 full shutdown by another system | as P2; a later failed wake names it among the causes | §10.2 |
| P4 mains cut and back | A: report what is seen (P2, then P8 if it boots). F: waking or switching it off to match Director | §6.1 |
| P5 booting | A: commands wait with deadlines; keys refused ("the projector is starting") | §4.11, §6.1 |
| P6 turning off | A: SHUTTING_DOWN until silence; an `ON` waits for OFF, then wakes | §6.1 |
| P7 Wake-on-LAN while on | A: allowed only when the observed state is stale (harmless, ASSUMED, H9). F: a toggle to power on | §5.5 |
| P8 turned on outside Control4 | A: BOOTING (outside), Powered On and Turned On Outside Control4. F: selecting an input, turning a room on or the projector off | §6.1 |
| P9 turned off outside | as P2 | §6.1 |
| P10 auto-off | as P2; the manual advises switching such timers off | §10.5 |
| P11 overheating or a fault | as P2. F: waking it again by itself | §6.1 |
| P12 Android hung | A: PJLink `busy` with 4660 `mute`: Attention, backoff. F: connection storms | §6.2 |
| P13 no MAC | A: `ON` refused with the reason, Attention. O: MAC Address Override | §6.1, §10.3 |
| P14 off while waking | A: the last command wins; the off once the projector is ready | §6.1 |
| P15 on while turning off | A: the wake after OFF | §6.1 |
| P16 dark-but-awake window | A: decided by H7a/H8 (§6.6); the standby only after a fresh answer. F: the 4660 power key without one | §6.6 |
| T1 another client holds PJLink | A: past `GREETING_SLOW_MS` the first queued input or key (but Home) goes to 4660 beside the waiting exchange (`pjlink_slow`); `busy` after `GREETING_MS`; rest 30 s growing to 5 min; Control Ports and Attention name the likely holders. F: waiting with the connection open; two of the driver's own connections to 4352 | §4.6, §4.7, §5.1, §6.2 |
| T2 the driver wedges PJLink | A: prevented (the line is written in the greeting's callback); if it happens anyway it looks like T1 and is reported the same way, with the restart advice | §4.2, §10.3 |
| T3 commands while Android is busy | A: `KEY_REPLY_MS`; one key in flight; extras dropped with a reason. F: keys pressed by the driver itself | §4.11 |
| T4 `INPT ?` = `ERR3` | A: "Android home or app", never an error, never a trigger | §4.10 |
| T5 `INPT` `OK` before the switch | A: confirmed by read-back | §4.10 |
| T6 two frames in one 4660 segment | A: one frame in flight, `nodelay`, the link closes after any timeout | §4.2, §5.3 |
| T7 no reply to unknown commands | A: unsupported marking after two | §4.7 |
| T8 late reply after a retry | A: keys and offs never retried; a link closes after a timeout | §5.7 |
| T9 the 30 s holds are a client's | H4 and K11 measure | §11.5 |
| T10 non-standard answers | A: tolerant parsing per `08` R2 | §4.3 |
| T11 a kept 4660 connection half-open | A: closed on any error or timeout and reopened | §4.2 |
| T12 both servers at once | A: one queue; one exchange in flight per server and normally one across both, the only exception AC3's (an input or key on 4660 beside a PJLink exchange stuck before its greeting) | §4.7 |
| N1 link drop while on | as P2 and P8, with the identity check after; labelled "not answering" and "answering again" | §6.1, §10.2 |
| N2 ARP expires | A: the MAC is persisted; Wake-on-LAN is a broadcast. F: unicast wake only | §3.11, §5.5 |
| N3 another broadcast domain | A: ARP has no entry after a read: verdict unverified; after a failed wake, Attention "another network segment" | §4.13, §10.3 |
| N4 controller reboot, Director restart, update | A: start silent; read and report. F: re-sending the last state | V20 |
| N5 DHCP lease changes | as A1, A2 | — |
| N6 clocks | F: setting the projector's clock (never-send) | V23 |
| N7 a path that drops the link in standby | as S2 | — |
| N8 broadcast cost | A: bursts and searches capped | §5.5, §5.6 |
| R1 the receiver switches outputs or goes off | A: a different input on a poll: Input Changed. F: power or input commands | §6.1 |
| R2 boots to the Android home | A: inside a Control4 `ON` the input sequence fixes it (3 tries in 30 s). O: the manual's Default Source step. F: selecting an input outside a sequence | §4.10, §10.5 |
| R3 the remote pressed during a sequence | A: the sequence stops at its first confirmation or its window | §6.1 |
| R4 the stick in the HDMI bay (CEC) | as P8, R1 | — |
| R5 CEC from the projector | O: the manual says CEC off; nothing in the driver | §10.5 |
| R6 laser blank across standby | A: `UNBLANK_ON_POWER_ON` inside a Control4 `ON`; the Picture row says "set", never "observed" (H16) | §4.12 |

### 7.2 Control4 (`EC`)

| Case | Decision | Where |
| --- | --- | --- |
| L1 first add | A: variables at init; rows at late init; no address, no contact. F: choosing a projector, any command | §4.18, §10.1 |
| L2 update in place | A: `OnDriverDestroyed` closes every socket and the listener, `tcp_tx.invalidate()`; late init reads once, resumes an interrupted `ON` until its deadline. F: re-sending the last command | V20, §4.18 |
| L3 update adding things | A | §3 |
| L4 capability change | O: only with the reboot named in the deploy brief; avoided by freezing §3.2 | §3.2 |
| L5 proxy or connection change, id renumbering | F, forever | §3 |
| L6 PUC Lua and LuaJIT switch | F: `jit="1"` for good | §3.1 |
| L7 device deleted | A: close and stop. F: any command, a standby above all | §4.18 |
| L8 deleted and added again | O: address it, learn again; the manual says never delete to fix | §10.5 |
| L9 a second projector | A: each device alone; the listener is the first device's | V18 |
| L10 two devices for one projector | A: detection only if K8 shows other devices' addresses; otherwise the manual warns | §11.5 (K8) |
| L11 added while unreachable | A: slow polling; the MAC at the first answer. O: override. F: a guessed MAC | §4.13 |
| L12 Director restart | A: variables from `awol.seen`; one read; proxy told once; events only for a difference. F: commands at start; an `ON` replay waking the projector (V31) | §6.1, V31 |
| L13 controller reboot | as L12; the persisted MAC makes the first `ON` work | §3.11 |
| L14 controller power loss, projector on | A: Turned On Outside Control4 when `awol.seen` said off, the cause in Last Action (EC Q4). F: switching it off or on | §6.1 |
| L15 project restored | A: the MAC from the MAC Address row when the store came back empty | §3.11 |
| L16 restored on a new controller | A: `GetControllerNetworkAddress()` against `awol.controller`: Attention "set the projector's PJLink remote IP to <new>" | §10.3 |
| L17 OS upgrade to 4.x | A: log the version; nothing in v1 depends on 4.x | V3 |
| L18 dev build to release | A: dev-only rows leave; nothing else depends on them | `SC` §8 |
| N1 address typed | A: one read, identity, MAC, binding status. F: commands before the identity read | §6.1 |
| N2 an address property too | F: a second editable address; a read-only mirror instead | §3.5 |
| N3, N4 address changed | A: `k01_close`, cancel the in-flight exchange, keep the desired state, identity check at the new address before anything. F: queued commands to an unverified address | §4.18 |
| N5 address cleared | A: stop, clear the queue with its reason, keep the MAC, binding offline; no event. F: Wake-on-LAN without an address | §4.18 |
| N6 a hostname | A: accepted; `Connect` resolves it (`_3-Connect.md`); `GetDeviceMAC` with a hostname is UNKNOWN (K3) | §4.2 |
| N7 Director connects 6001 by itself | per K1: 6001 declares 4660 only | V4 |
| N8 callback order | A: hints only; every step has its own deadline | §4.2 |
| N9 the connection indicator | A: `SetBindingStatus` (K2) | §6.5 |
| N10 connection events | A: suppressed in the XML | §3.3 |
| N11 another device answers | A: nothing sent. O: Use This Projector | §4.13 |
| N12 the driver moves the address | F in v1 (V17) | — |
| R1 a source picked | A: §4.19's flow; duplicates fold | §4.19 |
| R2 receiver and projector in either order | A: no dependency on the receiver | — |
| R3 the driver does not answer in time | A: every command ends in an outcome; failures are reported | §1.2 |
| R4 another source in the same room | A: `SET_INPUT` with a read-back; switch only if needed | §4.10 |
| R5 Room Off | A: `OFF` → the off path; `DISCONNECT_OUTPUT` logged only | §4.16 |
| R6 Room Off while waking | A: the off once ready, within `LATE_ADOPT_MS` | §6.1 |
| R7 a source during the shutdown | A: wake after OFF | §6.1 |
| R8 `ON` and `OFF` seconds apart | A: the last command wins; a boot already started is put back off. F: ignoring either | §6.1 |
| R9 Room Off already off | A: if a read answers, the off; else nothing; proxy `OFF` | §6.1 |
| R10 `ON` already on | A: no Wake-on-LAN; the input | §6.1 |
| R11 the remote used | A: own rows, variables, events; truthful proxy messages. F: driving rooms | §6.5 |
| R12 the endpoint of two rooms | A: obey each command. F: pathing logic in the driver | — |
| R13 linked rooms | A: nothing | — |
| R14 a command during a transition | A: queued under the desired state; refused only at its deadline | §6.1 |
| R15 `GET_DEFAULT_INPUT` | A: logged | §4.16 |
| R16 an unknown input id | A: refused with Last Action | §4.16 |
| R17 the receiver rebound | A: the Inputs row from `GetBoundProviderDevice` at late init and at each power-on | §4.18 |
| R18 moved to another room | A: nothing depends on the room | — |
| R19 renamed | F: renaming | — |
| P1–P5 events, variables, conditionals, commands, properties | frozen as §3.5–§3.10; a ledger spec guards them | §11.3 |
| P6 actions | free | §3.6 |
| P7 the proxy's own items | fixed with the proxy (K12) | V2 |
| P8 commands that bypass pathing | none in v1 but keys and blank, whose descriptions say they act on the projector directly | §3.10 |
| P9 a device deleted while programming names it | the manual: never delete to fix | §10.5 |
| P10 the size of v1's set | small: §3.7–§3.10 | V25 |
| M1 both drivers live | A: PJLink `busy` names AWOL's driver among the likely holders; detection of the other device only if K8 allows. F: touching the stock device | §6.2, §9 |
| M2–M4, M7–M9 cutover, going back | O: the Windows session's steps | §9 |
| M5 programming that names the stock device | O: the Windows session re-aims it. F: migration tooling in the driver | §9 |
| M6 `<replaces>` | F, forever | §9 |
| M10 the stock driver updated by Control4 | not possible | — |
| T1 what survives a restart | §3.11; never a desired state to re-apply | §3.11 |
| T2 timers after `OnDriverDestroyed` | `stopped` flags and `tcp_tx.invalidate()` | §4.1 |
| T3 an interrupted Wake-on-LAN | resumed after an update until its deadline; dropped after a Director start | V20 |
| T4, T5 other store shapes | migrate known, ignore unknown, never delete | §4.15 |
| T6 a read right after a write | values kept in memory | §4.15 |
| T7 Debug Mode's automatic Off | deadline persisted, re-armed at late init | V28 |
| T8 polling after a restart | rebuilt at late init | §4.18 |
| T9 variables after a restart | seeded from `awol.seen` | §3.8 |
| X1 where the driver runs | the primary controller | — |
| X2 notifications go to one address | as S4 and L16 | §10.3 |
| X3 another driver holds UDP 4352 | A: polling; Status names it; one bind try an hour. F: taking the port | V18 |
| X4 two devices of this driver | A: the second polls; forwarding later | V18 |
| X5 Wake-on-LAN from the primary only | A: a failed wake names the likely causes | §10.2 |
| X6 two Control4 systems on one LAN | per-exchange connections keep both working; the manual warns | §10.5 |
| X7 remote access | nothing special | — |
| X8 IR on a secondary controller | later (V29 note) | — |

### 7.3 The owner questions of the edge-case notes

| Question | Recommendation | Until the owner answers |
| --- | --- | --- |
| `EP` Q1 follow a new address automatically? | Offer it only in v1 (Find Projector, then the dealer types it); add the guarded automatic follow in a later release once K3 and K9 have shown a driver's address write sticks and the search reply arrives | offered only (V17) |
| `EP` Q2 turned on outside Control4 while the room is off | report only | report only |
| `EP` Q3 IR power-on after a failed wake | no IR in v1; plan an IR binding as an added connection if H7 shows a standby Wake-on-LAN cannot undo | no IR |
| `EP` Q4 laser on after a Control4 power-on | yes, once, inside the sequence (`AVMT ?` = `11` then `AVMT 10`) | `UNBLANK_ON_POWER_ON` true |
| `EP` Q5 power-off by full shutdown | H7 decides (§6.6); a dealer setting only when both offs wake | `standby` |
| `EP` Q6 another AWOL line at the address | refuse in v1 | refused |
| `EC` Q1 Director restart replaying `ON` | never wake a sleeping projector from an `ON` in the first 30 s after a Director start; obey `OFF` and inputs | guard on (V31) |
| `EC` Q2 resume a pending `ON` across an update | yes, until its deadline | resume |
| `EC` Q3 the cutover sitting and per-test disarming | §9; each needs the room free | as §9 |
| `EC` Q4 a projector found on after a controller start | one event, Turned On Outside Control4, the cause in Last Action | that |

---

## 8. Control4 guidelines

Each item of [`c4-av-guidelines.md`](c4-av-guidelines.md) A1–A90: how v1
meets it, or why not. Three departures, to be added to that file's
"Departures" section as D1, D2 and D3:

- **D1 (A4, A21): `OFF` follows confirmed silence.** The projector cannot say
  it is off: nothing answers in standby, and nothing tells standby from
  unplugged. The driver sends `OFF` after two silent contacts, the most
  likely truth; Status reads §10.1's `Off since <time>`.
- **D2 (A3, A72): an `ON` right after a Director start does not wake a
  sleeping projector** (V31, owner question Q5), so a power cut at night
  never switches it on. The owner's decision; written down with its reason.
- **D3 (A12, A26, A27, A28): no volume or mute, though the projector has
  speakers.** No channel reads volume or mute back; 4660's absolute volume
  and mute on/off are stubs that never reply; PJLink's `SVOL` never replies;
  PJLink's audio mute shares one stored value with the laser blank (`08`
  R1.2, R1.5, R2.2, R2.3). A control whose effect the driver can never
  confirm is not offered (A13, A23): `has_audio` and every volume and mute
  capability are False, and the proxy's volume and mute commands are refused
  with a trace (V15).

| Id | How v1 meets it |
| --- | --- |
| A1 | one proxy, `tv`, binding 5001, pending K12 (V2) |
| A2 | proxy commands, programming commands and actions reach the same modules and one queue (§4.7, §4.17) |
| A3 | `ON` = Wake-on-LAN, readiness, input; `OFF` = the off path of §6.6 (V8, V9) |
| A4 | `ON` at the first answer, `OFF` at confirmed silence (D1), never at a receipt (§6.5) |
| A5 | Waking, Starting and Turning Off on the Power State row, variable and conditional; Powered On at ready (§3.7–§3.9) |
| A6 | fixed table §3.4; video and audio ids of one port are one input (§4.10) |
| A7 | `INPUT_CHANGED` after a read-back only; none for Android or an unconfirmed input (§6.5) |
| A8 | desired state with deadlines; `SET_INPUT` during boot applied at ready; `ON` during the off after OFF (§6.1) |
| A9 | unsupported commands change nothing, log, and leave Last Action (§4.16) |
| A10 | any name accepted; the plain d-pad names handled; unknown ones logged (§4.16) |
| A11 | held keys: one press after each reply, until `STOP_` or `KEY_HOLD_MAX_MS` (§4.11) |
| A12 | departure D3: no volume capability, so volume commands are refused with a trace (V15) |
| A13 | no `MUTE_CHANGED` or `VOLUME_LEVEL_CHANGED`: no read-back exists (`08` R1.5) |
| A14 | discrete inputs; `PULSE_INPUT` and `TV_VIDEO` refused with a trace |
| A15 | `GET_DEFAULT_INPUT` logged; `SET_DEFAULT_INPUT` refused; the projector's Default Source never written |
| A16 | `DISCONNECT_OUTPUT` logged, no power change |
| A17 | not applicable (no tuner, no tone) |
| A18 | outside changes update the driver's own surfaces and events; rooms never driven (§6.5) |
| A19 | the proxy is told the truth after outside changes; K5 shows whether the device row follows |
| A20 | `C4:SendToProxy(5001, …)` with parameter tables, empty when none (§4.16) |
| A21 | reachability on Status, Power State, `IS_ON`, Attention and the binding status (D1) |
| A22 | the queue works in any order; specs cover `ON` before and after `SET_INPUT` and duplicates (§11.3) |
| A23 | only what works: no volume, mute, transports or eARC until proven (§3.2) |
| A24 | capabilities frozen before the first device (§3.2) |
| A25 | `has_discrete_input_select` True |
| A26 | departure D3: `has_audio` False in v1 (V15) |
| A27 | departure D3: `has_discrete_volume_control` False: nothing sets or reads a level |
| A28 | departure D3: up/down volume and mute flags False in v1 |
| A29 | no `throttled_vol_ms_rate` (no volume) |
| A30 | not applicable: all False |
| A31 | counts equal §3.3's connections |
| A32 | `has_toad_input_select` False, `has_feedback` not declared |
| A33 | no `<transports>` unless K12 and G1 (V30) |
| A34 | 5001, type 2, class `TV` (K12 for `projector`) |
| A35 | ids in their ranges; real inputs 1000–1003 and 3000–3003 |
| A36 | HDMI 1–3 and AV In, classes `HDMI` and `COMPOSITE` |
| A37 | audio inputs paired by name, pending K13 |
| A38 | first audio output 4000 (optical); 4001 eARC pending K13 |
| A39 | 7000 with `VIDEO_SELECTION`, `AUDIO_SELECTION`, `AUDIO_VOLUME` |
| A40 | 6001 TCP, flags False, the driver opens and closes its own connections (V4, K1) |
| A41 | `suppress_connection_events` True |
| A42 | no IR in v1; an added connection later |
| A43 | no mini-app inputs in v1 |
| A44 | not applicable |
| A45 | header per `SC` §2.1; PJLink named as a protocol only |
| A46 | proxy name "AWOL LTV-3500 Pro", short and unlike the stock "AWOL Projector" |
| A47 | `lua_gen`, `IP`, `DriverWorks`, `Audio/Video`, frozen |
| A48 | read-only rows read-only; editable rows with tooltips (§3.5) |
| A49 | Driver Version; the OS check writes there (V3) |
| A50 | Debug Mode Off/On, 8 hours (V28) |
| A51 | Status texts of §10.1; `SetBindingStatus(6001)` |
| A52 | the password property is visible to anyone who prints properties; the manual says so; never logged (V22) |
| A53 | whole seconds and milliseconds as integers; the driver's own `UpdateProperty` never relied on to call `OnPropertyChanged` |
| A54 | set-up actions only, all with `sort_order` (§3.6) |
| A55 | the Documentation tab of §10.5 |
| A56 | debug lines only with Debug Mode; errors always |
| A57 | the `tv` proxy's icon in v1 (V32, Q11) |
| A58 | as A57 |
| A59 | the Network page; Find Projector lists addresses to copy |
| A60 | K12 lists the proxy's own events; the driver's (§3.7) do not repeat them |
| A61 | events with fixed ids from 1, `NAME` in descriptions, `sort_order` |
| A62 | §3.7: power and progress, input, attention, outside changes |
| A63 | §3.8 in fixed order, BOOL as "1"/"0", set only after init |
| A64 | §3.9 static lists; the manual warns that Loops on Power State run long |
| A65 | §3.10, stable names, `sort_order`, descriptions with `NAME` and `PARAM1` |
| A66 | not applicable (no lamp hours or errors anywhere) |
| A67 | the same words in rows, events, variables, conditionals and the manual |
| A68 | the poll is the heartbeat; silence confirmed twice before off |
| A69 | one exchange in flight per server, normally one in all (§4.7's one exception); one poll every 30 s on; faster only in transitions |
| A70 | timers and asynchronous callbacks only; the boot is a state, never a wait |
| A71 | variables in `OnDriverInit`, everything else at late init (§4.18) |
| A72 | start-up reads, never acts (V20); D2 |
| A73 | `OnDriverDestroyed` closes sockets, the link and the listener |
| A74 | settings and the MAC persisted; the last state only to seed variables and decide events, never re-applied |
| A75 | kept commands expire with a reason; Status, events, the binding say so |
| A76 | `C4:SendWOL` with the learned MAC; confirmed by an answer |
| A77 | `OnNetworkBindingChanged` handled; `SetBindingAddress` not used in v1 |
| A78 | every physical connection in release 1 except eARC, which can be added |
| A79 | ids fixed in §3; the ledger spec guards them |
| A80 | writable properties frozen in name and type |
| A81 | `jit="1"` for good |
| A82 | `<version>` from the build; changelog in the manual |
| A83 | 3.3.0 and the run-time check (V3) |
| A84 | other AWOL lines refused; a separate driver later |
| A85 | the manual says update in place, same file name |
| A86 | not applicable (no `<replaces>`) |
| A87 | not applicable (not in the online database) |
| A88 | not applicable (no SDDP); Find Projector instead |
| A89 | not applicable (certification) |
| A90 | no certification or affiliation claim; NOTICE's lines kept |

---

## 9. Migration from AWOL's driver

### 9.1 Rules

- By hand, through the Windows session (WS), with the owner's standing
  approval written into every brief so WS acts without asking again; the
  room free for every step that switches the projector.
- **The stock device is disarmed before ours is tested**: while its
  Director-kept socket holds the PJLink thread (UNIT: 30 s holds), every test
  of ours on 4352 measures the stock driver, not ours (`EC` M1, M7).
- No `<replaces>` (`EC` M6, `AV` A86); the driver never touches the stock
  device (`EC` rule 8); no migration report or tool in the driver (`EC` M5).
- Every step has a way back that takes a minute.

### 9.2 The cutover sitting

After a beta of v1 is installed (the device added, not yet in a room's path):

| Step | Who | What | Way back |
| --- | --- | --- | --- |
| C0 | WS | Project backup; Copy All of every script naming the stock device; screenshots of its Connections (room 7000, the receiver's HDMI output, audio out 4000) and properties, kept on the Windows machine only | — |
| C1 | WS, the VM | Our device added and addressed on the Network page; Test Connection; MAC learned (the projector on once); its inputs unbound; not an endpoint | delete our device |
| C2 | WS, room free | Disarm the stock device: clear its 6001 address, its `IP Address` and `MAC Address` properties (values kept in WS's local record). **The gap starts** | restore the three values (Set) |
| C3 | WS | Disconnect the receiver's output from the stock HDMI input; bind it to ours (the input H23 named); set Example Room's Video End Point to our device (K6 says whether Composer moved it already) | the reverse |
| C4 | WS; the owner's eyes once | In Example Room: pick a source (picture on the receiver's input), Room Off (standby), pick again, three times with random gaps: AC9. **The gap ends** | C3's and C2's way back |
| C5 | WS | Old lines disabled, new lines added on our events where the owner had any; File ▸ Refresh Navigators | re-enable; names back |
| C6 | a later sitting | Delete the old lines, then the stock device; backup | load C0's backup |

### 9.3 The way back after a release

Restore the stock device's three values, its HDMI binding and the room's
end point; re-enable the old lines; clear our device's address (with no
address it sends nothing, `EC` N5) or delete it. Before 1.0 the prerelease
notes already promise this (`.github/prerelease-notes.md`: the way back is
AWOL's own driver).

### 9.4 What the manual says

A chapter "Replacing AWOL's driver": why both cannot run at once (the one
PJLink thread), the order above in dealer words, the way back, that
`<replaces>` is not used on purpose, and that deleting and re-adding our
device loses its bindings and programming (`EC` L8).

---

## 10. Composer surface

Times are the controller's local `hh:mm`. Texts are `texts.lua`'s; specs
compare them exactly. Addresses and MACs below are placeholders.

### 10.1 Status (one line; the first that applies)

| When | Text |
| --- | --- |
| OS older than 3.3.0 | `Needs controller OS 3.3.0 or later` (also in Driver Version) |
| no address | `No address: identify the projector under Connections ▸ Network` |
| identity held | `10.0.2.160 answers as another device: no command is sent (reads continue)` |
| another AWOL line | `Another AWOL projector line answers at 10.0.2.160: this driver controls the LTV series` |
| UNKNOWN | `Reading the projector at 10.0.2.160…` |
| WAKING | `Waking the projector (35 s)` |
| BOOTING | `Projector starting (12 s)` |
| ON | `On, HDMI 1` · `On, Android home or app` · `On, other source` · `On, input not read` |
| SHUTTING_DOWN | `Turning off (8 s)` · with a pending `ON`: `Turning off; will wake again` |
| OFF | `Off since 21:14` (after a failed wake too: the failure is in Last Action and Attention) |
| UNREACHABLE | `Not answering as a projector at 10.0.2.160 since 14:02` |
| a degradation while on | the state, then ` (PJLink busy)`, ` (PJLink switched off)`, ` (PJLink password needed)` |

### 10.2 Last Action

`hh:mm <what>: <outcome>[ in <n> s][ (<detail>)]`, every record with its
time, actions included. Durations: tenths under 10 s (`2.1 s`, `7 s`), whole
seconds from 10 s (`41 s`) (`texts.seconds`). The outcomes and their standard
details:

| Record | Text |
| --- | --- |
| on, landed | `21:02 On: landed in 41 s (HDMI 1 confirmed)` · without an input: `21:02 On: landed in 41 s` |
| on, already on | `21:02 On: already on` · with an input: `21:02 On: already on (HDMI 1 confirmed)` |
| on, accepted | `21:02 On: accepted in 41 s (HDMI 1 not confirmed: PJLink held by another system)` |
| on, failed (no answer) | `21:02 On: failed: no answer 180 s after Wake-on-LAN (Wake-on-LAN off in the projector's menu, power, cable, another network segment, or it was shut down fully)` |
| on, failed (input) | `21:02 On: the projector is on, HDMI 1 not confirmed after 3 tries (Android home in front?)` · `… (the projector shows another source)` · `21:02 On: the projector is on, HDMI 1 failed: <phrase>` |
| on, failed (other) | `21:02 On: failed: <phrase>` |
| on, refused | `21:02 On: not sent: the projector's MAC is not known yet` · `…: no address` · `…: another device answers at the address` |
| on, guarded | `21:02 On at Director start: not acted on (a restart must not switch the projector on)` |
| on, dropped | `21:00 On: dropped (interrupted by a Director start)` |
| on, superseded | `21:02 On cancelled by Off` |
| off, landed | `21:06 Off: landed in 7 s` |
| off, already off | `21:06 Off: already off` |
| off, failed | `21:06 Off: failed: still answering 60 s after the standby; not repeated (a second press could turn it back on)` · `21:06 Off: failed: still answering 60 s after the shutdown; not repeated` |
| off, no fresh answer | `21:06 Off: failed: the projector gave no answer to confirm it is on (PJLink held by another system); the standby was not sent` · `…; the shutdown was not sent` |
| off, failed (other), refused | `21:06 Off: failed: <phrase>` · `21:06 Off: not sent: <phrase>` |
| off, superseded | `21:06 Off cancelled by On` |
| input, landed | `21:05 HDMI 1: landed in 2.1 s` |
| input, accepted | `21:05 HDMI 1: accepted by the projector, not confirmed (PJLink held by another system)` |
| input, failed | `21:05 HDMI 1: failed: not confirmed after 3 tries (Android home in front?)` · `21:05 HDMI 1: failed: <phrase>` |
| input, refused | `21:05 Not switched: no input 1005 on this projector` · `21:05 Not switched: the command named no input` · `21:05 HDMI 1: not sent: <phrase>` |
| input, superseded | `21:05 HDMI 1: cancelled (a later input replaced it)` |
| blank, landed | `21:07 Picture blank On: landed (the projector stores On)` |
| blank, Toggle | `21:07 Picture blank Toggle: landed (the projector stores On)` · `21:07 Picture blank Toggle: failed (the stored value could not be read)` |
| blank, accepted | `21:07 Picture blank On: accepted, not confirmed (PJLink held by another system)` |
| blank, failed | `21:07 Picture blank On: failed (the projector stores Off after one re-send)` · `21:07 Picture blank On: failed (the projector does not answer on the network)` (while off) · `21:07 Picture blank On: failed (PJLink held by another system)` |
| blank, refused, superseded | `21:07 Picture blank On: not sent (<phrase>)` · `21:07 Picture blank On: cancelled (a later command replaced it)` |
| key, accepted | `21:08 Key OK: accepted` |
| key, dropped or refused | `21:08 Key Up: dropped (another key was still in flight)` · `21:08 Key Up: not sent (the projector is off)` · `21:08 Key OK: not sent (the projector is starting)` |
| key, late | `21:08 Key OK: no answer in 5 s: it may have been pressed; not repeated` |
| key, failed | `21:08 Key Home: failed (PJLink held by another system)` |
| key, held | `21:08 Key Up held: 6 presses accepted (released)` · `21:08 Key Up held: 1 press accepted (released)` · `… (stopped at the hold limit)` · `… (another key was pressed)` |
| key, superseded | `21:08 Key Up: cancelled (a later key replaced it)` |
| unsupported | `21:09 Not supported by the projector: PULSE_ASPECT_RATIO` · `21:09 Not supported by the projector: the room's receiver or soundbar controls volume` · `21:09 Not supported: choose an input` |
| outside | `19:02 Turned on outside Control4` · `19:02 Turned on outside Control4 (found on at the start, after being off)` · `19:02 Turned on outside Control4 (answering again)` · `21:14 Turned off outside Control4 (remote, timer or power)` · `21:14 Turned off outside Control4 (found off at the start, after being on)` · `21:14 Turned off outside Control4 (not answering: remote, timer, power or network)` |
| start | `21:00 Director started; projector off` · `21:00 Updated to build 41; projector on, HDMI 1` · `21:00 Updated to build 41; projector off (an interrupted On resumes)` · `21:00 Added; projector not read yet` · `21:00 Started; projector not answering` |
| Test Connection | `21:10 Test Connection: PJLink answers (0.1 s), 4660 answers, MAC …:53:01 (same), firmware V1.00.1A.20250506`; the PJLink part may read `PJLink busy (another system)`, `PJLink not tried (resting after busy answers)`, `PJLink asks for a password`, `PJLink password refused`, `PJLink not answering as PJLink`, `PJLink refused`, `PJLink not answering`, `PJLink switched off`, `PJLink not tried`, `PJLink not usable now`; the 4660 part `4660 refused`, `4660 not answering`, `4660 not tried`, `4660 not responding`, `4660 not usable now`; the MAC part `MAC not known`, or a verdict `(learned)`, `(not verified: no ARP entry)`, `(another device)`, `(not checked)` |
| other actions | `21:10 Find Projector: 1 answer` · `21:10 Find Projector: 2 answers` · `21:10 Find Projector: no answers in 5 s` · `21:10 Use This Projector: now …:53:02 (was …:53:01; Use Previous Projector undoes it)` · `21:10 Use This Projector: still …:53:01 (the same projector answers)` · `21:10 Use Previous Projector: now …:53:01 (was …:53:02)` · `21:10 <action>: not done (<phrase>)` |
| Debug Mode | `05:00 Debug Mode turned itself off after 8 hours` |

`<phrase>` is the reason's phrase from `texts_reasons.lua` (for example
`pjlink_held` "PJLink held by another system", `pjlink_slow` "PJLink held by
another system (no greeting yet)", `unreachable` "the projector does not answer
on the network", `no_reply` "no answer from the projector"); a record with no
known phrase ends "(no detail)".
### 10.3 Attention (one item per line, joined by ` · `; `None` when empty)

| Item | Text | Clears when |
| --- | --- | --- |
| PJLink switched off | `PJLink is switched off on the projector: switch it on in Settings ▸ General ▸ PJLink (laser blank, Home and every read-back need it)` | PJLink answers |
| password needed | `The projector asks for a PJLink password: enter it in PJLink Password` | the property changes and PJLink answers |
| password refused | `The PJLink password was refused: correct PJLink Password, or clear the password in the projector's PJLink menu` | as above |
| PJLink held | `The projector's PJLink port is held by another system (AWOL's driver, Home Assistant or a scanner?); commands use its second port meanwhile` | PJLink answers twice |
| hung | `The projector's software is not responding; AWOL's manual says to unplug it for a minute` | an answer |
| another device | `Another device answers at 10.0.2.160 (MAC …:53:02, not …:53:01): if the projector was replaced, Use This Projector; else correct the address` | a click, or the right device answers |
| moved | `The projector now answers at 10.0.2.161: type that address in Connections ▸ Network (and reserve it in the router)` | the address changes |
| settings reset | `The projector's settings look reset (firmware V1.00.1A.20250506 → <new>): switch PJLink on, set its PJLink remote IP to 10.0.2.10, check Wake-on-LAN, Default Source and CEC` | PJLink answers and a datagram arrives, or a click on Test Connection |
| wake failed | `Wake-on-LAN got no answer: check Settings ▸ Network ▸ WOL, the projector's power and its cable` | a wake succeeds |
| no MAC | `Switch the projector on once with its remote so the driver learns its MAC, or type its wired MAC in MAC Address Override` | a MAC |
| other segment | `The projector is on another network segment: Wake-on-LAN cannot reach it unless the router relays it` | ARP has an entry |
| Wi-Fi | `The projector seems to be on Wi-Fi: Wake-on-LAN is not confirmed there; use its wired network` | ARP shows the wired MAC |
| notifications | `Instant updates off: set the projector's PJLink remote IP to 10.0.2.10` | a datagram arrives |
| UDP port taken | `Instant updates off: another driver holds UDP 4352 on this controller` | the bind succeeds |
| controller moved | `This controller is now 10.0.2.10: set the projector's PJLink remote IP to it` | a datagram arrives |
| an item this driver does not describe | `Something needs attention that this driver does not describe: see the Lua log` | its cause clears |

### 10.4 The other rows

| Row | Examples |
| --- | --- |
| Power State | the words of §3.5 |
| Current Input | `HDMI 1 (since 21:05)` · `Android home or app (since 21:07)` · `Other source` · `Unknown` |
| Picture | `Shown (set 21:02)` · `Shown` · `Blanked by Control4 at 21:02` · `Stored by the projector as blanked; not set by this driver` · `Not read` |
| Control Ports | `PJLink: answering · 4660: answering · UDP 4352: listening (last 21:02)` · PJLink or 4660 `not tried yet`, `busy (another system, 28 s)` (PJLink), `switched off`, `password needed`, `password refused`, `answers, but not as PJLink`, `refused`, `not answering`, `not responding` (4660) · UDP 4352 `held by another driver`, `switched off (polling only)`, `not listening`, `off` |
| Projector | `LTV-3500Pro, firmware V1.00.1A.20250506, name AWOL` · `Not read yet` |
| Projector Address | `10.0.2.160` |
| MAC Address | `00:00:5e:00:53:01 (learned 2026-12-03 from the controller's ARP table)` · `… (learned 2026-12-03 from the projector's own report)` · `… (accepted 2026-12-03 with Use This Projector)` · `… (typed in MAC Address Override)` · `… (from the saved project)` · `Not known yet` · on a mismatch: `stored …:53:01 · ARP …:53:02 · projector reports …:53:02` (`none`, `nothing` when absent) |
| Found Projectors | `10.0.2.160 00:00:5e:00:53:01 (this projector) · 10.0.2.162 00:00:5e:00:53:02` · `No answers in 5 s` |
| Inputs | `HDMI 1: AV Receiver · HDMI 2: nothing bound · HDMI 3: nothing bound · AV In: nothing bound` |
| Driver Version | `41` · `41-dev` · `41: needs controller OS 3.3.0 or later` |

### 10.5 Debug Mode and the Documentation tab

**Debug Mode** `Off` (default) or `On`; On logs debug lines (every exchange
with its outcome and times, never the password or a digest, MACs shortened)
and turns itself Off after `DEBUG_HOURS`, with Last Action `Debug Mode
turned itself off after 8 hours`.

**The Documentation tab** (`src/awol_projector/www/documentation.html`,
rendered with `CHANGELOG.md` at the bottom by `tools/build.sh`):

1. What the driver does, and what it does not (volume, picture presets,
   apps); an independent driver, not AWOL's; it speaks the PJLink protocol.
2. Setting up the projector: wired Ethernet; Settings ▸ Network ▸ WOL on;
   Settings ▸ General ▸ PJLink on, its remote IP set to the controller, no
   password unless wanted; Default Source set to the input the room uses;
   CEC off; sleep and auto-off timers off (Control4 owns power); a DHCP
   reservation.
3. Adding it in Composer: the Network page, Test Connection, learning the
   MAC, Find Projector.
4. Wiring examples: behind a receiver (the house), sources on the projector
   with a soundbar on its outputs.
5. Replacing AWOL's driver (§9.4).
6. What "landed" means, Last Action and Attention.
7. Properties, actions, events, variables, conditionals, commands; a note
   that a Loop on Power State can run for minutes.
8. Troubleshooting: each Attention item and what to do.
9. Limits: power state from reachability only; laser blank shown as set;
   keys accepted, not confirmed; one projector per UDP listener.
10. The changelog.

---

## 11. Testing

### 11.1 What the fake runtime gains

The fake projector's hook (`FP` §7.5, agent F5, `fake.set_net_transport`)
already covers `C4:SendWOL` (API `32/_22`), `C4:SendBroadcast` (`32/_18`),
UDP `C4:CreateServer`, `C4:DestroyServer` and the delivery of
`OnServerDataIn` (`33/_2`, `_3`, `_5`). This driver chooses route C, so the
hook must also carry **the `C4:CreateTCPClient()` object** (API
`14_lua_tcp_client/`): `Connect`, `OnConnect`, `OnError` (code 111 for a
refused port, HOUSE), `OnDisconnect`, `OnRead`, `ReadUntil` with a string and
with a function, `ReadUpTo`, `Write` (one call, one write), `Option`, `Close`
(cancelling a pending connect raises `OnError`, `_2-Close.md`). The
coordinator adds these with F5's hook, together with record-and-answer fakes
for:

| Call | SDK file | Fake |
| --- | --- | --- |
| `C4:GetDeviceMAC(binding)` | `32_serial_network_device/_7-GetDeviceMAC.md` | answers a spec-set MAC per binding, or nil |
| `C4:GetBindingAddress(binding)` | `_2-GetBindingAddress.md` | the spec's address; nil before late init |
| `C4:SetBindingStatus(binding, status)` | `_17-SetBindingStatus.md` | recorded |
| `C4:SetBindingAddress(binding, ip)` | `_16-SetBindingAddress.md` | recorded (unused in v1) |
| `C4:GetControllerNetworkAddress()` | `_5-GetControllerNetworkAddress.md` | `10.0.2.10` |
| `C4:Hash(digest, data, options)`, `C4:GetSupportedDigests()` | `6_encryption/_9-Hash.md`, `_8-GetSupportedDigests.md` | MD5 through `common/md5.lua`; a switch removes MD5 from the list |

`FireEventByID`, `AddVariable`, `SetVariable`, `UpdateProperty`, the
persistence calls, `SendToProxy`, timers and `GetBoundProviderDevice` exist
already.

Facts of the tooling the specs rely on: the fake runtime does not fake
`os.time` or `os.date` (the end-to-end harness does), so every module takes
seconds from `ctx.epoch` and the driver calls `os.time` nowhere else; the
network hook delivers socket and datagram callbacks asynchronously, on the
next `c4.advance`, timers first; error codes other than 111 are the fake's
assumption until K14 records the controller's. The end-to-end specs' `holder`
set-ups use holds of three poll intervals back to back and assert PJLink's
resting state before the command under test.

### 11.2 The fake projector

Specs use `tests/helpers/fake_projector.lua` (`FP` §7.5) attached to the fake
runtime, with the profiles of `FP` §1.8 as `08` corrected them: `ltv3500pro`
for nearly everything; `fixed` to show the driver is not tied to one
connection model; `other_model` and `other_line` for `EP` A4. Faults (`FP`
§5) drive the hard cases: `holder`, `wedged`, `greeting_delay`,
`reply_delay`, `lose_reply`, `reset_mid_reply`, `boot_silent`, `boot_hang`,
`slow_boot`, `hung`, `refuse`, `blackhole`, `ui_busy`, `k01_close`,
`udp_drop`, `wol_ignore`; events `firmware_update`, `factory_reset`,
`connectivity_change`, `replace_unit`, `address`, `mains_off`. End to end,
`tests/e2e/projector_e2e.lua` runs the driver's own flows against the Python
fake through `tests/helpers/real_net.lua` (`FP` §7.6). No other fake is
written.

### 11.3 Specs, per module

| Spec | Cases that matter |
| --- | --- |
| `common_tcp_tx_spec.lua` | every outcome of §4.1 with a stub client; the line ends (CR, LF, CR LF, CR CR); empty lines skipped; overflow; `on_line` writes inside the callback; deadlines close the client and ignore the late `OnError`; `done` once, from a timer; `invalidate()` silences late callbacks; the link: one send at a time, closes itself after a timeout and on unsolicited bytes |
| `common_md5_spec.lua` | RFC 1321's vectors; the PJLink specification's vector (`03` §3.3.1, `JBMIAProjectorLink`, `498e4a67`); the placeholder password |
| `pjlink_spec.lua` | every line of §5.2 byte for byte; V23's refusals (`POWR 1`, `POWR 10`, `SVOL`, `INPT 35`, a line without `%`); every reply form of `08` R2.2 with its class; `PJLINK 0 ` with the space; `PJLINK 1` with a lower-case seed; `ERRA`; leading NULs; datagrams with and without CR, upper-case MACs, two items in one datagram |
| `k01_spec.lua` | the v1 frames byte for byte (``k01s`000`` with 0x60); no query rows; never-send ids refused; `k01y`/`k01n` |
| `transport_spec.lua` | greeting → line in one callback; `busy` and the rest doubling; auth required, rejected, cleared by `password_changed`; `not_pjlink`; `no_reply`; the 4660 link opened by a probe and kept; reopened after a timeout; closed on `k01_close`; health states of §6.2 |
| `queue_spec.lua` | one in flight per server and across both, and AC3's exception (`pjlink_slow`: a user input or key on 4660 beside the stuck read, PJLink-only and poll jobs waiting); priorities; coalescing and `superseded`; one key in flight; fallback only when `written = false` (`holder` fault: input via 4660; a key on PJLink that timed out after the write never goes to 4660); query retried once; deadlines; held identity refuses; unsupported marking and its reset on a new `sver` |
| `power_spec.lua` | every row of §6.1; the owner's complaint (AC2) at each idle gap; `ON` before and after `SET_INPUT`, each twice (`EC` R1); `ON`/`OFF` seconds apart (R8); `OFF` while waking; `ON` while turning off; a failed wake and a late boot within `LATE_ADOPT_MS`; both off paths; **the toggle hazard**: `lose_reply` and `reply_delay` on `power_off` never produce a second one, and `OFF_WINDOW_MS` ends in Power Off Failed; no standby without a fresh answer; outside on and off; `boot_silent`, `boot_hang`, `slow_boot`; `STANDBY_LOOKS` both ways; start silent for each `dit`; the update resume and the Director-start drop; V31's guard |
| `wol_spec.lua` | burst pacing, ports 9 and 7, the cap, never without a MAC, stop |
| `inputs_spec.lua` | the table both ways; `INPT ?` `0` and `ERR3`; landed, retried, failed; accepted not confirmed under `holder`; a newer `want` restarts; no input chosen by a poll |
| `keys_spec.lua` | the proxy map; one in flight, extras dropped; holds paced by replies and stopped by `STOP_` or the cap; a late reply (`reply_delay`) ends the hold and is not repeated; `ui_busy`; refused while not ON |
| `picture_spec.lua` | On, Off, Toggle with read-backs; a fresh unit's stored `11`; `UNBLANK_ON_POWER_ON` |
| `identity_spec.lua` | learned, same, unverified, mismatch; the `ACKN` second source; no listener means mismatch holds; override wins; history and Use Previous Projector; Wi-Fi (ARP another MAC, `ACKN` the wired one); `sver` change |
| `listener_spec.lua` | the bind and its failure; the hourly retry; filtering by address and MAC; the flood cap; the search; datagrams without a terminator |
| `store_spec.lua` | schema 1; an unknown higher schema read and never rewritten; malformed values ignored, never deleted; writes only on change |
| `texts_spec.lua` | every text of §10 exactly |
| `surface_spec.lua`, `proxy_spec.lua`, `actions_spec.lua` | variables in order and seeded; rows and variables written only on change; events by id; `TestCondition`; every proxy command of §4.16; notifications only after evidence (AC7); Find Projector, Use This Projector, Use Previous Projector, Test Connection reads only |
| `ledger_spec.lua` (with `tests/fixtures/ledger.lua`) | the frozen frame of §3 against `driver.xml`: proxy, connection ids and classes, capabilities, event ids and names, variable order, conditional and command names and LIST items, writable properties and types (the Hue project's ledger, `HOUSE` `tests/fixtures/ledger.lua`, as the pattern) |
| `complaint_spec.lua` | AC1–AC6 end to end through `driver.lua` and the Lua fake, counting outcomes in `surface:history()` (§4.15) |
| `lifecycle_spec.lua` | add, update in the middle of a wake, Director start, controller boot, delete, address change, address cleared, restore with an empty store (`EC` L1–L18) |
| `tests/e2e/projector_e2e.lua` | a wake, an input, a key, a blank, an off and a `holder` round against the Python fake over real TCP |

### 11.4 Dev-loop checks

On the house controller, a `--dev` build of the real driver in a scratch
room (never the stock device's room), addressed to the VM's live fake
(`FP` §7.2: `tools/fakepj.py serve --live --bind 192.0.2.7 --notify
10.0.2.10:4352 --wol-port 8096`, with `WOL_PORTS` set to `{ 8096 }` through
`tools/devctl.py set` in the dev build only). MAC Address Override is set to
the fake's MAC, so the ARP mismatch path (ARP: the VM's MAC; `ACKN`: the
fake's) is exercised. Runs: a source pick and Room Off on the scratch room;
`holder` on and off; a factory reset event; a Director restart. The session
ends with Use Previous Projector (or the override cleared) and the address
cleared before the release build returns (`FP` §7.2). No packet goes to the
projector in this check, but the live fake answers searches, so it runs
with the room free.

### 11.5 The hardware session of 2026-12-03

Checks this contract adds:

| # | Check | Settles | Changes the projector? |
| --- | --- | --- | --- |
| H21 | 4660 connections: five connect-and-close cycles a second apart, then `FP` C13 (a connection that stays open after an unmatched line); then one connection kept idle 5 minutes and C13's line on it (replaces H6, which needed a query) | V6 | no |
| H22 | optional: the SDR picture-mode command `k01s\00n` for n = the current mode (read from the menu first), the owner reads the mode; restore | V14 (later release) | yes |
| H23 | `%1INPT 32`, `33`, `34` in turn, about 5 s each, the owner reads the source name shown; back to the receiver's input | §3.4 | yes |
| H24 | 4660 `k01sB024`, `%1INPT ?`, then `k01sB014` (or the receiver's input) and `%1INPT ?` | V7 (4660 inputs and their read-back) | yes |
| H25 | the dress rehearsal: from the VM, the driver's own sequence twice (off by the path H7 chose, Wake-on-LAN burst, readiness, input with read-back), timing each phase | §6.1 constants | yes |
| K13 | a probe with audio inputs 3000–3003, optical 4000 and an `HDMI`-class 4001, `has_audio` False: can a source's audio reach a receiver bound to 4001 (and to 4000), and does Composer accept the binding | V29 | no (scratch room) |
| K14 | probe `awol_probe_net` against a listener on the VM: `Write`, `ReadUntil` with a function, `Close` inside `OnRead` (the VM times the FIN), `OnError` codes for a refused port and for a silent address, `Option("nodelay")`, two writes a second apart arriving as two segments | V4, `CLOSE_FROM_TIMER`, `CONNECT_MS` | no |
| K15 | in the probe: `C4:GetSupportedDigests()` lists MD5; `C4:Hash("MD5", "", {return_encoding = "HEX"})` gives RFC 1321's empty digest | V22 | no |
| K16 | in the probe: `C4:SendWOL(<fake MAC>, 8096)` reaches the VM's listener with the 102-byte packet; `C4:SendBroadcast("%2SRCH\r", 4352)` reaches the VM | §5.5, §5.6 | no (a broadcast the projector also answers: a read) |

Moot after `08`: H1 and H5 (no 4660 query exists; G6 covers merged frames)
and G9 (no volume in v1). Not in this session: H14 (Q7), H10, H11, H17,
H19 (need hands or several devices; optional if time allows), H12 and H13
(the owner's menu; optional at the end).

**Order.** Part A touches only the controller; part B only reads the
projector; part C switches it, with the room free. Every probe package is a
throwaway driver with its own file name, in a scratch room, deleted
afterwards; WS backs the project up first and compares item counts after
(`EC` §12). The VM's steps run with `tools/hwcheck.py` (§12, agent I),
which refuses any line outside the step's allow-list, keeps the house rule on
4352 (open, one line, read, close), and records transcripts with
placeholders.

| # | Step | The projector visibly does | Time | Restored by |
| --- | --- | --- | --- | --- |
| A1 | K7: read the stock device (Connections, Network Tools, properties, scripts) | nothing | 5 min | read-only |
| A2 | K1, K2, K14, K3, K8, K9, K15, K16 with `awol_probe_net` | nothing | 30 min | probe deleted |
| A3 | K12, K4, K5, K6, K13 with `awol_probe_tv` and `awol_probe_projector` in scratch rooms; Navigator looked at | nothing | 40 min | probes and scratch rooms deleted |
| B1 | H4 first half: ten `%1POWR ?` 30 s apart, greeting times, the stock device armed | nothing | 5 min | read-only |
| B2 | K11: WS clears the stock device's address, IP and MAC properties; three greetings a minute apart | nothing (the room loses the stock driver until C-end) | 4 min | re-armed at C-end |
| B3 | `FP` C1–C14 (`tools/fakepj.py conform --target real`), H2, H3 (C12), H20, H21; the owner reads H18's menu items | nothing | 15 min | read-only |
| C1 | `FP` G1: `%2RCNC 7` (settings opens), `%1RCNC 5` (back), `%2RCNC 9` | the settings screen opens and closes | 10 s | the back key |
| C2 | `FP` G6: `k01sU008` (settings), then `U008` + `U007` in one write (nothing), `U008` split over two writes (nothing), then `k01sU007` | settings opens and closes | 15 s | `k01sU007` |
| C3 | `FP` G2 and G3: `%2RCNC 8` (home), `%1INPT ?` (`ERR3`), `%1INPT 3x` back; the same input again in both classes | the home screen for a few seconds, then the receiver's picture | 15 s | `INPT` to the input found first |
| C4 | H15, H23, H24 | the home screen, then each input for about 5 s (no-signal screens), then the receiver's picture | 1 min | `INPT` back |
| C5 | `FP` G4: `%1AVMT 11`, `%1AVMT ?`, `%1AVMT 10`, `%1AVMT ?`; a source change while blanked | the picture goes dark for 5 s, twice | 30 s | `%1AVMT 10` |
| C6 | `FP` G5 (optional): `k01sA000` once | nothing expected (`08` R1.3) | 10 s | per what it did |
| C7 | H9: a wake burst while on | nothing | 10 s | — |
| C8 | H7 (a): the owner's remote power key; 3 minutes of ping, 4352 and 4660 every 5 s; then a wake burst until the ports answer; H7a noted | standby, then the boot | about 6 min | the wake (or the remote) |
| C9 | H7 (b): 4660 `Power_Off`, as C8; H8 only if C8 or C9 found a dark window | as C8 | about 6 min | as C8 |
| C10 | H7 (c): `%1POWR 0`, as C8; if no wake in 3 minutes, the owner's remote | a full shutdown, then a cold boot | about 8 min | the wake or the remote |
| C11 | H16: `%1AVMT 11`, the off chosen from C8–C10, a wake, then `%1AVMT ?` and a look | dark, standby, boot; lit or not | about 4 min | `%1AVMT 10` |
| C12 | `FP` G7: the owner points the PJLink remote IP at the VM; a standby and wake and one input change, UDP captured on the VM | standby, boot, an input change | about 5 min | the owner sets the remote IP back to the controller |
| C13 | H25: the dress rehearsal, twice, random gaps | off, boot, the receiver's picture | about 8 min | ends on |
| C14 | optional: H13 (PJLink off and on in the menu), H12 (Wake-on-LAN off, a standby and a wake, on again), H22, H19 | as each says | as time allows | as each says |
| C-end | WS re-arms the stock device (the three values Set back); one greeting from the VM to see the hold return | nothing | 3 min | — |

Findings go to the v1 issue as comments (placeholders only); `FP` §8.5 then
updates the fixture's defaults; the coordinator sets `config.lua` and the
pending rows of §2 and §3 in one pull request.

---

## 12. Work split

Tonight, ten agents at once, one writer per file; everyone else edits the
rest of the checkout at the same time; no agent runs `git`. Every brief: Lua
5.1, tabs, `.luacheckrc`, busted style, the fake runtime
(`tests/helpers/fake_c4.lua`) and the fake projector (`FP` §7.5); this
contract's sections for its modules; the guidelines rows its module touches
(§8) with the instruction to read [`c4-av-guidelines.md`](c4-av-guidelines.md)
and the proxy sources it cites; `research/08-firmware-reread.md` wins over
`00` and `04`; done means its specs pass, `luacheck` is clean and
`python3 tools/lua_limits.py` passes. A module that needs another agent's
object builds against §4's interface with a spec double; it never waits.

| Agent | Files | Reads first |
| --- | --- | --- |
| **A** transport core | `src/common/tcp_tx.lua`, `src/common/md5.lua`; `tests/spec/common_tcp_tx_spec.lua`, `common_md5_spec.lua` | §4.2, §5.1, §5.3; API `14_lua_tcp_client/`; `03` §3.3.1 |
| **B** codecs | `src/awol_projector/projector/pjlink.lua`, `k01.lua`; `tests/spec/pjlink_spec.lua`, `k01_spec.lua`; `tests/fixtures/pjlink_lines.lua` | §4.3, §4.4, §5.2, §5.3, V23; `08` R1.2, R2 |
| **C** transport and queue | `projector/transport.lua`, `projector/queue.lua`; their specs | §4.5–§4.7, §5.1, §5.3, §6.2 |
| **D** power | `projector/power.lua`, `projector/power_seq.lua`, `projector/wol.lua`; `power_spec.lua`, `wol_spec.lua` | §4.8, §4.9, §5.5, §6.1, §6.5, §6.6 |
| **E** features | `projector/inputs.lua`, `keys.lua`, `picture.lua`; their specs | §4.10–§4.12, §5.7 |
| **F** identity and UDP | `projector/identity.lua`, `listener.lua`, `store.lua`; their specs | §3.11, §4.13–§4.15, §5.6 |
| **G** Control4 surface | `projector/texts.lua`, `surface.lua`, `proxy.lua`, `actions.lua`; their specs; `tests/fixtures/ledger.lua`, `tests/spec/ledger_spec.lua` | §3, §4.15–§4.17, §6.5, §10 |
| **H** documentation | `src/awol_projector/www/documentation.html`; `CHANGELOG.md` (the `Unreleased` line); `docs/composer-checklist.md` and `docs/release-checklist.md` (the projector's sections); `docs/c4-av-guidelines.md` (departures D1, D2; its §2 table corrected by `08`) | §9, §10, §8 |
| **I** hardware tool | `tools/hwcheck.py`, `tools/tests/test_hwcheck.py` (run against the Python fake) | §11.5; `FP` §7.4, §8 |
| **J** Composer probes | `tools/probes/awol_probe_net/`, `tools/probes/awol_probe_tv/`, `tools/probes/awol_probe_projector/` (each `driver.xml`, `driver.lua`), `tools/probes/build.sh` | §11.5 (K1–K16), `EC` §12 |
| **K** end-to-end specs | `tests/spec/complaint_spec.lua`, `tests/spec/lifecycle_spec.lua`, `tests/e2e/projector_e2e.lua` (green once `driver.lua` is integrated) | §1.3, §6, §7, §11.3 |
| Coordinator | this file; `src/awol_projector/driver.lua`, `driver.xml`, `projector/config.lua` (written **before** the agents start, from §4.5 and §6.4); `tests/helpers/fake_c4.lua` (§11.1, with F5's hook); `tests/spec/awol_projector_driver_spec.lua`; `.luacheckrc`; `tools/build.sh` if needed; `CLAUDE.md`, `docs/README.md`, `docs/status.md`, the corrections `08` makes to `00` | — |

**Integration order**: `config.lua`, then A and B, then C, then D, E and F,
then G, then `driver.lua` and `driver.xml`, then K's specs and the e2e run.

**Before the hardware checks** everything above can be built, reviewed and
merged: every pending value is a switch or constant with its default, and
nothing is installed on the house. **After them**: `config.lua`'s values
(§6.4), `POWER_OFF_PATH` (§6.6), the `driver.xml` items marked pending in §3
(proxy K12, 6001 K1, audio and eARC K13, `Send Key` items G1, transports
K12 + G1), and the first beta, which waits for all of §3's pending rows.

---

## 13. Open questions for the owner

| # | Question | Recommendation |
| --- | --- | --- |
| Q1 | When does Control4 show the projector on: at its first answer (booting), or only when it is ready? | At the first answer; the Powered On event waits for ready |
| Q2 | Follow a new address by itself? | Not in v1: Find Projector shows it and you type it; a guarded automatic follow later |
| Q3 | Turn the laser on as part of every Control4 power-on, if it was left blanked? | Yes, once, inside the power-on |
| Q4 | If H7 shows Wake-on-LAN undoes neither off, what then? | Keep the standby off, report power-on as impossible over the network, and plan an IR emitter for a later release |
| Q5 | Ignore an `ON` that arrives in the first 30 s after a Director start while the projector is off? | Yes (a power cut at night must not switch it on) |
| Q6 | Finish a power-on interrupted by a driver update? | Yes, until its deadline |
| Q7 | Skip H14 (a PJLink password test) on the house unit? | Yes: a malformed line with a password set kills the projector's PJLink server, and AWOL says clearing a password may need a factory reset; the fake covers MD5 |
| Q8 | Projector volume in a later release (steps and a mute toggle, nothing read back)? | Only if a room without a receiver needs it; not for the house |
| Q9 | Refuse other AWOL lines (Aetherion, Valerion) at the address? | Yes; they would get their own driver |
| Q10 | `tv` or `projector` proxy, after K12? | `tv`, unless K12 shows `projector` gives you something |
| Q11 | The device icon: Control4's TV icon, or a drawn projector icon, before the first install (it cannot change on that device afterwards)? | Control4's TV icon in v1 |
| Q12 | Is "documented APIs only" enough for OS 4.x, with no 4.x controller to test on? | Yes |
| Q13 | Picture presets: leave them out of v1? | Yes; H22 may find a path for later |
