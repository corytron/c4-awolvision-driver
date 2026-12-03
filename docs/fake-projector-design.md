# A fake LTV-3500 Pro: testing the projector driver without the projector

> **Contract, 2026-12-02. Design only: no code exists yet.** The builders of
> `tools/fakepj.py`, `tools/fakepj/` and the Lua side work against this text;
> a change to it goes through the coordinator. It is also the normative list
> of what the fake does: every behaviour has a rule id (`PW3`, `PJ10`, `K4`,
> …) that tests and scenarios cite.

The projector serves the house while the driver is written, and most of the
time no packet may reach it. So the project gets **a fake LTV-3500 Pro on the
VM**: it behaves like the firmware the research read and the unit showed,
quirks included, and it has a switch for every fault the driver must survive.

It follows the owner's Hue project, which built the same kind of tool for a
Hue Play HDMI Sync Box (`~/projects/c4-hue-driver`: `docs/fakebox-design.md`,
`tools/fakebox.py`, `tools/fakebox/`, `tools/tests/test_fakebox_*.py`): a pure
state model, real network servers around it, a control API on 127.0.0.1 with a
per-run token, a Lua fake for the busted specs held to the same behaviour by
shared scenarios, an end-to-end harness that runs the driver's Lua against the
Python fake, and a conformance probe against the real device. What differs
here is the transport: plain TCP and UDP instead of HTTPS, two servers with
opposite traps, and Wake-on-LAN.

The fake is test tooling. It ships in no package, and the Control4 AV
guidelines (`CLAUDE.md`) do not apply to it: what Director does is the fake
runtime's business (`tests/helpers/fake_c4.lua`), never this fake's.

> **Corrected by the firmware re-read** (`docs/research/08-firmware-reread.md`,
> the same night). Where that note differs from this design, the note wins for
> the `ltv3500pro` profile: its last table gives the value of every switch of
> section 1.7 it settles and names the new switches (the reply class per
> command, replies that never come, the search reply's port and form, what the
> 4660 rows really do, that no 4660 status query is reachable). The `fixed`
> profile keeps this design's values. This file's sections are brought into
> line with the note when the implementation lands.

## 0. The main choices

1. **One model, written twice, held together by data.** A pure Python state
   machine (`tools/fakepj/model.py`) and a Lua fake for busted
   (`tests/helpers/fake_projector.lua`) implement the same rules, read the same
   profiles and 4660 table (`tests/fixtures/fake_projector.json`) and must pass
   the same scenarios (`tests/fixtures/projector_scenarios.json`).
2. **Faithful by construction where the kernel can do it.** The Python PJLink
   server is really one thread with a real listen backlog; the 4660 server
   really matches each `recv` of up to 100 bytes; the line reader really reads
   ahead. Queueing, coalesced segments and the FIN-or-RST at close then come
   from Linux, not from code that imitates them.
3. **Four port modes** per server: `serve`, `backlog` (connects complete,
   nothing is served), `refused`, `silent` (connects time out). `silent` needs
   no privilege: a listener whose accept queue is kept full makes Linux drop
   new SYNs (§7.1).
4. **Everything unknown is a profile switch** with a stated default and the
   check that will settle it (§1.7). The default is the reading of the research
   that best protects the driver, and it says so.
5. **No invented commands.** The 4660 status queries exist in the firmware but
   their frames are not in the research; the table carries them as `null`
   (unanswerable) until a firmware re-read or the unit fills them in (§3.4,
   §8.4). Tests of the driver's query path use stand-in frames named as such.
6. **Control** through HTTP on 127.0.0.1 with a token (port 8095 in a live
   session, any free port in tests), a CLI over it, and a log of every
   connection, line, chunk, datagram and executed action with timestamps and
   connection ids, so a test can assert "exactly one shutdown was received".
7. **Parallel by default:** every test binds 127.0.0.1 on ports the system
   picks; many fakes run at once, each with its own state directory.
8. **Lua to real TCP through an HTTP socket bridge** inside the fake's control
   server, called with `curl` through `io.popen` as the Hue project's
   `tests/helpers/real_url.lua` does (§7.6). No socket rock.
9. **Conformance is read-only by construction:** an allow-list refuses every
   line that could change the projector before a socket opens (§8).
10. **Nothing leaves loopback** unless `serve --live` is given, and no builder
    runs it.

## Marks and sources

Every modelled behaviour carries one mark:

| Mark | Meaning |
| --- | --- |
| **UNIT** | Seen on the owner's unit (`00`'s WIRE, and `CLAUDE.md` "Environment") |
| **FW** | Read in AWOL's public firmware, build 20250506, the build the unit runs (`00`'s CODE, `04`'s VERIFIED) |
| **DOC** | AWOL's own documents or AWOL's drivers (`01`, `02`) |
| **REPORTED** | A third party says so (reviews, community code) |
| **SPEC** | The PJLink specification as `03` describes it; used only by the `fixed` profile |
| **ASSUMED** | Our choice; where it matters to the driver it is a profile switch (§1.7) |

| Key | Source |
| --- | --- |
| `00` | [`research/00-summary.md`](research/00-summary.md) |
| `01 §n` | [`research/01-vendor-docs.md`](research/01-vendor-docs.md) |
| `02` | [`research/02-existing-drivers-teardown.md`](research/02-existing-drivers-teardown.md) |
| `03 §n` | [`research/03-pjlink-wol.md`](research/03-pjlink-wol.md) |
| `04 §n` | [`research/04-platform-community.md`](research/04-platform-community.md) (`04 Qn`: its open question n) |
| `05 §n` | [`research/05-control4-side.md`](research/05-control4-side.md) |
| `EC` | [`edge-cases-projector.md`](edge-cases-projector.md) (its cases A1, S5, T1 … and checks H1 to H20) |
| `SC` | [`scaffold-design.md`](scaffold-design.md) §2 (ports and placeholders) |

Checks named below: **H1 to H20** are `EC` §9's hardware checks; **C1 to
C14** are this design's read-only conformance probes (§8.2); **G1 to G9** the
state-changing checks this design adds (§8.3); **R1 to R3** research that
needs no projector (§8.4).

Placeholders only (`SC` §2.2): projector 10.0.2.160 (moved: 10.0.2.161),
controller 10.0.2.10, VM 192.0.2.7, MAC `00:00:5e:00:53:01` (a second unit
`00:00:5e:00:53:02`), password `TEST-PASSWORD-NOT-REAL`. Nothing here is taken
from AWOL's files or the firmware: behaviours are described in our words,
command bytes are the protocol. JBMIA's own projector emulator is not used, not
imitated and not redistributed (`03 §12.1`).

---

## 1. The model

### 1.1 State

| Field | Values | Start | Rule |
| --- | --- | --- | --- |
| `power` | `on`, `standby`, `off`, `booting`, `shutting_down`, `updating`, `mains_off` | `on` | §1.2 |
| `phase` | inside a transition: `{kind, step, since_s, next_s}`; kind `resume`, `cold`, `to_standby`, `to_off`, `update` | null | PW6 |
| `ports` | per server (`pjlink`, `k01`, `udp`): `serve`, `backlog`, `refused`, `silent` | from `power` | §1.2 |
| `source` | LiveTV's stored source: `hdmi1`, `hdmi2`, `hdmi3`, `av` | `hdmi1` | AV1 |
| `foreground` | `livetv`, `home` (the Android home screen), `settings`, `app`; `boot` while a boot has not reached `picture_s` | `livetv` | AV2, PW6 |
| `laser` | true (lit), false (blanked) | true | AV3 |
| `avmt_stored` | text | `pjlink.avmt_initial` | AV4 |
| `volume`, `muted` | 0 to `volume.max`; bool | 20, false | AV5 |
| `picture_mode`, `sdr_mode`, `hdr_mode` | integers | 0, 0, 0 | AV6 |
| `signal` | per source: the timing text, or `""` for none | `hdmi1`: `3840 2160`, others `""` | AV7 |
| `settings` | `pjlink`, `password`, `wol`, `notify_ip`, `notify_port`, `name`, `default_source` | profile `settings` | §1.4 |
| `wol_armed` | bool: what decides a wake | `settings.wol`, or true when `wol.rearm_at_network_up` (as if the projector had booted before the run) | ST3 |
| `identity` | `mac`, `inf1`, `inf2`, `info`, `clss`, `sver`, `rres`, `inst` | profile `identity` | §1.5 |
| `keys` | every Android key injected, in order, with its channel (`remote`, `pjlink`, `k01`) | [] | §1.6 |

`state()` (both fakes) returns these keys with `settings.password` replaced by
`password_set` (bool), plus `profile`, `switches` and `clock_s`. Scenarios and
tests address them by dotted path (`settings.pjlink`, `ports.k01`).

### 1.2 Power states and the timeline

Port modes per state (what a client sees; `serve` and `backlog` complete the
TCP handshake, `refused` answers it with a reset, `silent` answers nothing):

| State, phase | TCP 4352 (PJLink) | TCP 4660 | UDP 4352 | Mark |
| --- | --- | --- | --- | --- |
| `on` | `serve`; `refused` when `settings.pjlink` is off | `serve` | answers (silent when PJLink is off) | UNIT (both ports open on the unit), FW (the switch, 04 §2.1; 4660 always on, 04 §2.2) |
| booting, before `network_s` | `silent` | `silent` | silent | ASSUMED (EC §0 table) |
| booting, `network_s` to `listen_s` | `refused` | `refused` | silent | ASSUMED |
| booting, `listen_s` to `accept_s` | `backlog` | `backlog` | silent | ASSUMED (the `boot_silent` window, §5) |
| booting, from `accept_s` | as `on` | as `on` | as `on` | FW (both start at boot, 04 §2.1, §2.2) |
| shutting down, before `ports_close_s` | as `on` | as `on` | as `on` | ASSUMED |
| shutting down, `ports_close_s` to `done_s` | `refused` | `refused` | silent | ASSUMED |
| `standby` | `standby.ports` (`silent`) | the same | silent | ASSUMED: the servers are Android apps and cannot answer in a suspend (04 §5); H7 |
| `off` | `off.ports` (`silent`) | the same | silent | ASSUMED; H7c |
| `updating`, `mains_off` | `silent` | `silent` | silent | ASSUMED |

Rules:

- **PW1 Start.** `start` = `on` (default), `standby` or `off`, with the
  profile's `start` values. A test shortcut, logged as such. ASSUMED.
- **PW2 The remote's standby.** In `on`, the remote's `power` key or 4660's
  `power_off` (Android key 26) starts `shutting_down` (`to_standby`), which
  ends in `standby`. FW: key 26 is the remote's power key (04 §2.2); suspend
  to RAM is on and the power key does not shut down (04 §5). That it is a
  suspend is ASSUMED (04 §5); the durations are ASSUMED (H7).
- **PW3 Full shutdown.** In `on`, PJLink `POWR 0` sends its reply, then starts
  `shutting_down` (`to_off`), which ends in `off`. FW (04 §2.1); durations
  ASSUMED (H7c).
- **PW4 Resume.** In `standby`, the remote's `power` key, or a magic packet
  that wakes (§4), starts `booting` (`resume`). DOC: Wake-on-LAN is the
  documented network power-on (01 §1.2); the resume itself ASSUMED (H7).
- **PW5 Cold boot.** In `off`, the remote's `power` key starts `booting`
  (`cold`); a magic packet does only when `wol.from_off` is true (default
  false: UNKNOWN in 04 §5; H7c).
- **PW6 The boot timeline**, offsets from the start of the boot
  (`timing.resume` or `timing.cold`):
  - at `network_s` the network is up: the 4660 app re-arms Ethernet
    Wake-on-LAN (ST3; FW 04 §2.2) and the PJLink service, when switched on,
    sends `%2LKUP=<mac>` then `%2POWR=1` (PU5; FW 04 §2.1);
  - at `listen_s` both servers listen (PJLink only when switched on), at
    `accept_s` they serve (FW that both start at boot; offsets and order
    ASSUMED);
  - from the start of the boot until `picture_s` the foreground is `boot`, so
    a port that already serves answers `INPT ?` with ERR3 (ASSUMED: no TV app
    in front yet);
  - at `picture_s` the picture: LiveTV in front on the source
    `settings.default_source` names (`last`: the stored source; `home`: the
    home screen in front), after a resume as after a cold boot (AWOL calls it
    the power-on source; DOC 01 §2, "Default Source"; that a resume obeys it
    ASSUMED), laser lit;
  - the boot ends, `power` = `on`, at the later of `accept_s` and `picture_s`.
  Reference points for the defaults: about 30 s to the HDMI picture
  (REPORTED, 04 §5); about 90 s on average until it is controllable over the
  network (DOC, 01 §3).
- **PW7 Transitions ignore power requests.** During `booting`,
  `shutting_down` and `updating`, the remote's `power` key and magic packets
  do nothing (ASSUMED; H7). A port that serves during a transition answers as
  in `on`: `POWR ?` still says 1 (FW).
- **PW8 Mains.** `mains_off` (any state): every port silent at once, open
  connections abandoned (§7.1), magic packets ignored. `mains_on`: `off`, or
  `booting` (`cold`) when `mains.after` = `boot` (default `off`; ASSUMED; H10).
- **PW9 Firmware update** (event, `sver`, `reset` default true): from `on`,
  `shutting_down` (`to_off`), then `updating` for `timing.update_s` (silent),
  then `booting` (`cold`) with the new `identity.sver`; with `reset`, the
  settings take their factory values (ST7) as the boot starts. REPORTED (EC
  F12); everything else ASSUMED.
- **PW10 Factory reset** (event): the settings take their factory values,
  then a short `to_off` shutdown and a cold boot. DOC (01 §2: About, Restore);
  effects ASSUMED (EC S7).
- **PW11 Link drop** (event `connectivity_change`, `down_s` default 2): every
  port `silent` for `down_s`; established connections kept (ASSUMED). At link
  up it is a "network up" of PW6: Wake-on-LAN re-armed, `%2LKUP` and
  `%2POWR=1` sent again (FW 04 §2.1, §2.2: both apps start on every
  connectivity change). A held PJLink thread stays held
  (`pjlink.restart_on_connectivity` = `noop`, ASSUMED; H11).
- **PW12 Direct jump.** The control API's `set power <state>` changes `power`
  with no timeline and no notification, for test setup; logged as `control`.

### 1.3 Source, foreground and picture

- **AV1 Sources.** LiveTV keeps one source, `hdmi1`, `hdmi2`, `hdmi3` or
  `av`. PJLink `INPT 31`, `32`, `33`, `34` and 4660 `B014`, `B024`, `B034`,
  `B001` select them (FW: the PJLink app passes source indexes 5, 6, 7, 2, 04
  §2.1; which port is which ASSUMED, 04 Q12).
- **AV2 Foreground.** `home`: PJLink `RCNC 8`, 4660 `B00A` ("Android"), the
  remote's `home`. `settings`: `RCNC 7`, 4660 `U008`, the remote's
  `settings`. `app`: only through the control API (an app the user opened).
  `back` (`RCNC 5`, 4660 `U007`, the remote's `back`) brings LiveTV back from
  `home`, `settings` or `app` (ASSUMED). Selecting a source from any
  foreground brings LiveTV to the front on it (`input.from_android` =
  `switches`, ASSUMED; H15).
- **AV3 Laser.** `AVMT 11` and `31` blank it, `10` and `30` light it (FW: the
  laser panel off and on commands; which code does which ASSUMED from the
  PJLink convention, 04 §2.1). A source change keeps it as it is
  (`av.laser_after_source_change` = `keep`, ASSUMED; the specification lets a
  projector cancel a mute on a signal change, 03 §5). A resume lights it
  (`av.laser_after_resume` = `on`, ASSUMED; H16); a cold boot lights it.
- **AV4 Stored AV mute.** `AVMT ?` answers the parameter of the last `AVMT`
  set the PJLink app received, as received (`10` stays `10`; it is never
  normalised to `30`), whatever the laser or the remote did since (FW: "stored
  value", 04 §2.1). Before any: `pjlink.avmt_initial` (`30`, ASSUMED; C6).
  Kept across a standby, forgotten at a cold boot (ASSUMED).
- **AV5 Audio.** `volume` 0 to `volume.max` (100, ASSUMED), `muted`. PJLink
  `SVOL 1`/`0`: one step up/down (`volume.step` 1; FW: Android's music-stream
  step, 04 §2.1). `AVMT 21`/`31` mute, `20`/`30` unmute (FW). 4660 absolute
  `P###`, steps `P201`/`P200`, `Q001`/`Q000`, and `U009` toggles mute (FW 04
  §2.2). The remote's `vol_up`, `vol_down`, `mute`. Steps stop at the ends
  (ASSUMED).
- **AV6 Picture.** `picture_mode` 0 to 9 (4660 `M@00` to `M@09`), `sdr_mode`
  and `hdr_mode` (4660 `\###`, `]###`): numbers only. Which number is which
  preset is UNKNOWN (the 2022 menu lists six presets, DOC 01 §4; the 4660
  table has ten slots, FW 04 §2.2).
- **AV7 Signal.** `signal[source]` is the timing text `IRES ?` gives
  (`3840 2160` on `hdmi1` at start); `""` means no signal. Event `signal`
  (`source`, `timing`). The `w h` form FW (04 §2.1); whether a rate follows,
  and the no-signal answer, ASSUMED (C7, H19).
- **AV8** Every change of LiveTV's source, by any channel or the remote, is a
  notification `%2INPT=3x` (PU5).

### 1.4 Settings

- **ST1 `settings.pjlink`** (the menu's PJLink switch, DOC 01 §2; on in the
  house, UNIT). Off: no PJLink server, so TCP 4352 is `refused` while Android
  is up, UDP 4352 answers nothing and no notification is sent. A change takes
  effect at once (ASSUMED; FW: the service runs only while the switch is on,
  04 §2.1; H13).
- **ST2 `settings.password`** (empty in the house, UNIT). Not empty: the
  next greeting asks for a digest (PJ10). Takes effect at the next connection
  (ASSUMED; H14).
- **ST3 `settings.wol` and `wol_armed`.** The menu's Wake-on-LAN switch (DOC
  01 §2; on in the house, UNIT). Changing it sets `wol_armed` to its value
  (FW 04 §5). At every network-up (PW6, PW11) the 4660 app sets `wol_armed`
  to true, whatever the menu says, when `wol.rearm_at_network_up` is true
  (default; FW 04 §2.2, §5). Which wins on the unit is UNKNOWN (H12).
- **ST4 `settings.notify_ip`** (the PJLink "remote IP"; the controller in the
  house, UNIT). Where notifications go, to UDP port 4352 (FW).
  `settings.notify_port` exists only so a test can listen unprivileged on
  loopback; the firmware's port is fixed. It is not an access list: nothing
  checks a client's address (FW 04 §2.1; UNIT 00). The fake's default is
  empty, so nothing is sent unless a test or `--notify` asks.
- **ST5 `settings.name`** (About, Local Name, DOC 01 §2): what `NAME ?`
  answers; `AWOL` by default (FW 04 §2.1).
- **ST6 `settings.default_source`**: `last`, `home`, `av`, `hdmi1`,
  `hdmi2`, `hdmi3` (DOC 01 §2); default `last` (ASSUMED; H18 reads the
  house's).
- **ST7 Factory values** (profile `factory`), applied by `factory_reset` and
  by `firmware_update` with `reset`: PJLink off, no password, Wake-on-LAN off,
  no notification address, name `AWOL`, default source `last`, volume and
  picture mode at the profile's factory values. ASSUMED (`CLAUDE.md` scope: an
  update switches PJLink and Wake-on-LAN off again; EC S5).

### 1.5 Identity

- **ID1 MAC** `00:00:5e:00:53:01` (`SC` §2.2), the only interface modelled
  (Ethernet).
- **ID2 Strings** (profile `identity`): `inf1` `AWOL VISION` (FW), `inf2`
  `LTV-3500Pro` (UNIT: the model string read from the unit, `CLAUDE.md`
  "Environment"; FW: taken from the device's own environment), `info`
  `Tri-Chroma Laser` (FW), `clss` `CLASS2` (UNIT), `inst` `31 32 33 34` (FW),
  `rres` `3840 2160` (FW), `sver` `V1.00.1A.20250506` (FW for its content,
  software, MCU and DLP versions; this exact text ASSUMED; the build 20250506
  UNIT). AWOL's PJLink sheet gives other maker, name and info strings (02);
  the firmware's are the defaults because the unit runs that build. C3
  settles all of them.
- **ID3 Another unit at the address** (event `replace_unit`: `mac`, default
  `00:00:5e:00:53:02`; any `identity.*`; `settings` = `factory` (default) or
  `same`). EC A2, A3.

### 1.6 Remote keys and house events

Remote keys (`POST /key`): `power`, `up`, `down`, `left`, `right`, `ok`,
`back`, `menu`, `settings`, `home`, `input`, `vol_up`, `vol_down`, `mute`, and
`pick_hdmi1`, `pick_hdmi2`, `pick_hdmi3`, `pick_av` (a source chosen in the
source menu the `input` key opens, as one step).

| Key | `on` | `standby` | `off` | transitions, `mains_off` |
| --- | --- | --- | --- | --- |
| `power` | PW2 | PW4 | PW5 | nothing (PW7) |
| `home`, `settings`, `back` | AV2 | nothing | nothing | nothing |
| `vol_up`, `vol_down`, `mute` | AV5 | nothing | nothing | nothing |
| `pick_*` | AV1, AV8 | nothing | nothing | nothing |
| the others | recorded in `keys` only | nothing | nothing | nothing |

The keys' existence: REPORTED and DOC (04 §6, 01 §1.5); their effects
ASSUMED, except `power` (FW properties, PW2).

Every Android key injected by any channel is appended to `keys` with its
channel, under Android's name for it: PJLink `RCNC 4` is `dpad_center`, 4660
`U004` is `enter` (FW: two different Android keys, 04 §2.1, §2.2).

Events (`POST /event`): `mains_off`, `mains_on`, `firmware_update` (`sver`,
`reset`), `factory_reset`, `connectivity_change` (`down_s`), `signal`
(`source`, `timing`), `foreground` (`app`), `replace_unit` (ID3), `address`
(§6.2), `advance` (`s`: the fake clock jumps ahead, firing what falls due on
the way).

### 1.7 Profile switches

Every switch, its default in `ltv3500pro`, and what settles it. Values in
brackets are the alternatives. Rows starting `timing.` or `k01_queries.` are
those sections of the profile (§1.8); every other row is a key of the
profile's flat `switches` object.

| Switch | Default [others] | Mark | Settled by |
| --- | --- | --- | --- |
| `standby.ports` | `silent` [`refused`] | ASSUMED (04 §5) | H7 |
| `off.ports` | `silent` [`refused`] | ASSUMED | H7c |
| `wol.from_standby` | true [false] | DOC (01 §1.2) | H7 |
| `wol.from_off` | false [true] | UNKNOWN (04 §5); false is the pessimistic case, though AWOL's own drivers power off with `POWR 0` and on with Wake-on-LAN (02) | H7c |
| `wol.rearm_at_network_up` | true [false] | FW (04 §2.2) | H12 |
| `mains.after` | `off` [`boot`] | ASSUMED | H10 |
| `timing.*` | §1.8 | ASSUMED; REPORTED and DOC reference points in PW6 | H7 |
| `timing.key_inject_ms` | 50 | ASSUMED (FW: synchronous injection) | G1 timings |
| `pjlink.sessions` | `one_line` [`kept`] | UNIT, FW | — (`fixed` uses `kept`) |
| `pjlink.session_idle_s` | null [30] | FW (no timeout) | — |
| `pjlink.errors` | `silent` [`spec`] | UNIT, FW | — |
| `pjlink.powr_query` | `always_1` [`state`] | UNIT, FW | — |
| `pjlink.reply_class` | `research` [`echo`] | FW for the forms 04 §2.1 shows; ASSUMED otherwise | C4, G3, R2 |
| `pjlink.command_case` | `exact` [`insensitive`] | ASSUMED | C9 |
| `pjlink.header` | `strict` [`loose`] | ASSUMED | C9 |
| `pjlink.undescribed_param` | `close` [`err2`] | ASSUMED | R2 (never probed on the unit for set commands, §8.2) |
| `pjlink.avmt_initial` | `30` | ASSUMED | C6 |
| `pjlink.close_on_eof` | false [true] | FW | — |
| `pjlink.seed_case` | `lower` [`upper`] | ASSUMED | H14 |
| `pjlink.auth_timeout_s` | 30 | FW | H14 |
| `pjlink.ires_unavailable` | `ERR3` | ASSUMED | H19 |
| `pjlink.restart_on_connectivity` | `noop` [`restart`] | ASSUMED | H11 |
| `input.from_android` | `switches` [`ignored`] | ASSUMED | H15 |
| `udp.srch_reply_to` | `source` [`4352`] | ASSUMED | C12 |
| `udp.srch_delay_ms` | 0 | ASSUMED (the specification allows 0 to 10 s, 03 §7.1) | C12 |
| `udp.mac_case` | `lower` [`upper`] | ASSUMED | C12 |
| `udp.notify_from` | `ephemeral` [`4352`] | ASSUMED | G7 |
| `notify.at_resume` | true [false] | ASSUMED (EC P8) | G7 |
| `notify.inpt_on_return` | true [false] | ASSUMED | G7 |
| `notify.inpt_same_source` | false [true] | ASSUMED | G7, H15 |
| `k01.enabled` | true [false] | FW (no switch, 04 §2.2) | — (`other_line` uses false) |
| `k01.wildcard` | `strict` [`prefix`] | ASSUMED (K4) | H5, G6 |
| `k01.out_of_range` | `nak` [`clamp`] | ASSUMED | R3 |
| `k01.query_ack` | `none` [`before`] | ASSUMED (FW: text plus LF) | H1 |
| `k01.key202` | `none` [`standby`, `toggle`] | UNKNOWN (04 §2.2) | G5 |
| `k01.idle_timeout_s` | null | ASSUMED | H6 |
| `k01_queries.<name>.frame` | null | UNKNOWN (§3.4) | R1, then H1 |
| `k01_queries.<name>.reply` | `power`: `Now ON` + LF; others null | FW example (04 §2.2); others UNKNOWN | R1, H1 |
| `av.laser_after_source_change` | `keep` [`on`] | ASSUMED | G4 |
| `av.laser_after_resume` | `on` [`keep`] | ASSUMED | H16 |
| `volume.max`, `volume.step` | 100, 1 | ASSUMED | G9 (the step), R1 and H1 (the range, through the volume query) |

### 1.8 Profiles and the fixture file

`tests/fixtures/fake_projector.json`, read by both fakes, written by agent F1:

```json
{
  "version": 1,
  "profiles": {
    "ltv3500pro": {
      "identity": {"mac": "00:00:5e:00:53:01", "inf1": "AWOL VISION", "inf2": "LTV-3500Pro",
                   "info": "Tri-Chroma Laser", "clss": "CLASS2", "sver": "V1.00.1A.20250506",
                   "rres": "3840 2160", "inst": "31 32 33 34"},
      "settings": {"pjlink": true, "password": "", "wol": true, "notify_ip": "", "notify_port": 4352,
                   "name": "AWOL", "default_source": "last"},
      "factory":  {"pjlink": false, "password": "", "wol": false, "notify_ip": "", "notify_port": 4352,
                   "name": "AWOL", "default_source": "last", "volume": 20, "picture_mode": 0},
      "start":    {"power": "on", "source": "hdmi1", "foreground": "livetv", "laser": true,
                   "volume": 20, "muted": false, "picture_mode": 0, "sdr_mode": 0, "hdr_mode": 0,
                   "signal": {"hdmi1": "3840 2160", "hdmi2": "", "hdmi3": "", "av": ""}},
      "timing": {
        "resume":     {"network_s": 3,  "listen_s": 4,  "accept_s": 4,  "picture_s": 5},
        "cold":       {"network_s": 40, "listen_s": 45, "accept_s": 45, "picture_s": 30},
        "to_standby": {"ports_close_s": 0.5, "done_s": 2},
        "to_off":     {"ports_close_s": 1,   "done_s": 10},
        "update_s": 120, "reply_ms": 5, "key_inject_ms": 50
      },
      "switches": {"standby.ports": "silent", "...": "every switch of §1.7, flat dotted keys"},
      "k01_queries": {"power": {"frame": null, "reply": "Now ON\n"}, "input": {"frame": null, "reply": null},
                      "volume": {"frame": null, "reply": null}, "mute": {"frame": null, "reply": null},
                      "mac": {"frame": null, "reply": null}, "name": {"frame": null, "reply": null},
                      "temperature": {"frame": null, "reply": null}}
    },
    "fixed":       {"base": "ltv3500pro", "set": {"switches.pjlink.sessions": "kept", "...": "§2.5"}},
    "other_model": {"base": "ltv3500pro", "set": {"identity.inf2": "LTV-2500"}},
    "other_line":  {"base": "fixed", "set": {"identity.inf2": "Aetherion", "switches.k01.enabled": false}}
  },
  "k01_table": ["§3.2, one object a row"]
}
```

- `base` chains resolve first; then `set` applies dotted paths. `switches` is
  flat: in a path that starts with `switches.`, the rest is one key
  (`switches.wol.from_off` sets the key `wol.from_off`); every other section
  nests (`identity.inf2`, `k01_queries.power.frame`, `timing.cold.network_s`).
  Both loaders refuse an unknown key, a value of the wrong type, a switch
  value outside its list, and a cycle. A run adds its own `set` on top
  (`--set`, `set=`).
- **Named profiles.** `ltv3500pro` (the default: the firmware as researched);
  `fixed` (a hypothetical fixed firmware, SPEC, §2.5: the driver's detection of
  the connection model is tested both ways); `other_model` (a sibling sharing
  the firmware image, FW 04 §1.1: a different model string); `other_line`
  (another AWOL firmware line: sessions kept, no 4660; REPORTED 03 §9.1; for
  EC A4's refusal).
- The factory settings are not a profile; they are what ST7 applies.

### 1.9 Not modelled

IR and the remote's own radio; HDMI-CEC; ADB on 5555 (the driver must not use
it, 04 §3); the 4660 app's other sockets (UDP 55954, the registration client,
04 §2.2: no sign they start); Wi-Fi, its MAC and WoWLAN (the house is wired;
EC A6 parks it); ping and ARP (loopback cannot show them; the bridge's routes
stand in, §7.6); the meaning of the picture presets; lamp or laser hours (no
command anywhere, 00); the clock, locks, OSD language and restore-defaults
commands of 4660 (on the driver's never-send list, EC §7; their frames are
unknown and the fake does not answer them).

---

## 2. The PJLink server (TCP and UDP 4352)

### 2.1 Connection model

- **PJ1 One thread.** Per projector one server thread loops: accept a
  connection, send the greeting, read one line, parse it, execute it, reply,
  close, and only then accept the next. UNIT (one command per connection,
  00), FW (04 §2.1).
- **PJ2 Backlog.** The listening socket's backlog is 50; waiting clients
  complete the TCP handshake and wait, in arrival order, for their greeting.
  The value 50 is ASSUMED (Java's default); the waiting is UNIT (00: 9 to 30 s
  for a greeting while another client held the thread).
- **PJ3 No timeout without a password.** A client that sends nothing holds
  the thread, and every other client waits, for as long as it stays connected
  (FW 04 §2.1).
- **PJ4 End of file before a line.** The thread goes back to accept and does
  not close that socket (`pjlink.close_on_eof` = false; FW). The fake keeps it
  open until it stops and logs `end how=leak`; past 256 leaked sockets it
  closes the oldest (housekeeping, ASSUMED, so a long `holder` run cannot
  exhaust descriptors).
- **PJ5 The line reader** behaves like a buffered line reader (ASSUMED: 04
  §2.1 names one line read, not the class): it reads up to 8192 bytes at a
  time until its buffer holds a line end (CR, LF or CR LF); the first line is
  the command; bytes after it in the buffer are dropped (logged `rx
  verdict=discarded`); an end of file after a partial line makes the partial
  line the command. So a second line that arrived with the first is lost and
  the close is a FIN, while a second line that arrives after the first was read
  is still unread when the socket closes, so Linux sends an RST. The Python
  fake gets both from the kernel; C10 and C11 measure them on the unit.
- **PJ6 After the reply** the socket is closed. With `pjlink.sessions` =
  `kept` (`fixed`) the thread reads the next line instead, until
  `pjlink.session_idle_s` passes with none, then closes.
- **PJ7 Time.** Each line costs `timing.reply_ms` plus what the command needs
  (PJ17); every delay, a fault's included, keeps the one thread busy, so later
  clients wait (PJ1).
- **PJ8 Port modes** (§1.2). From `serve` to `refused`: the listener closes;
  the connection being served and those waiting get an RST (ASSUMED). From
  `serve` to `silent`: they are abandoned (nothing more is sent, no FIN) and
  get an RST when the projector next wakes (ASSUMED; §7.1). From `backlog` to
  `serve`: the waiting connections are served in order.

### 2.2 Greeting and password

- **PJ9** Without a password the greeting is `PJLINK 0 ` + CR, with the space
  before the CR, sent as soon as the connection is accepted. UNIT (00).
- **PJ10** With a password the greeting is `PJLINK 1 ` + 8 hex digits (a new
  random 32-bit seed per connection) + CR (FW for the form, 04 §2.1; no
  trailing space and `pjlink.seed_case` = `lower` ASSUMED; H14). The first 32
  characters of the line must equal the hex MD5 of the seed followed by the
  password, compared ignoring case; the rest of the line is the command (FW;
  the digest rule DOC 03 §3.3.1). A mismatch, a line shorter than 32
  characters, or no line within `pjlink.auth_timeout_s` (30 s): `PJLINK ERRA`
  + CR, then close (FW). The log shows `digest=ok` or `digest=wrong`, never
  the password or the digest.
- **PJ11** The `fixed` profile authenticates as the specification says: on a
  mismatch `PJLINK ERRA`, then it waits for the client to close and closes
  itself after 30 s; a session that authenticated keeps that for its later
  lines (SPEC 03 §3.3.1, §3.3.3).

### 2.3 Parsing a line

- **PJ12 Fixed positions.** Character 0 is `%`, character 1 the class digit,
  characters 2 to 5 the command, character 6 the separator (not checked),
  character 7 onward the parameter (ASSUMED, except character 7 for `RCNC`,
  FW 04 §2.1). The class digit does not change which handler runs (FW 04
  §2.1: it only changes some reply prefixes). `pjlink.header` = `strict`
  requires `%` and a digit; `loose` checks neither. A line shorter than 6
  characters, or one whose header fails, is unknown (PJ14).
- **PJ13** Command letters are compared exactly (`pjlink.command_case` =
  `exact`, ASSUMED; C9 tries a lower-case `name`).
- **PJ14 Unknown lines get no reply:** an unknown command, one the firmware
  does not implement (`LAMP`, `ERST`, `FREZ`, `FILT`, `INNM`, `SNUM`, `MVOL`,
  `RLMP`, `RFIL`, any other), or an unparseable line: nothing is sent and the
  socket is closed. UNIT (00), FW (04 §2.1). In `fixed`:
  `%<class><CMD>=ERR1` (SPEC).
- **PJ15 Parameters this design does not describe** for a known command (for
  example `INPT 35`, `AVMT 12`, `SVOL 2`, `POWR 2`, `NAME x`, `CLSS 1`):
  `pjlink.undescribed_param` = `close` (no reply, close; ASSUMED; R2). In
  `fixed`: `ERR2` (SPEC). The query commands answer only the parameter `?`.

### 2.4 Commands and replies

- **PJ16 Reply form:** `%` + class + command + `=` + value + CR (the CR
  ASSUMED, like the greeting's; C2 records it). The class:
  `pjlink.reply_class` = `research` uses `1` for every `POWR` reply and `2`
  for an `INPT` set and for `RCNC` (the forms 04 §2.1 shows, FW), and the
  request's class for everything else (ASSUMED; C4, G3, R2); `echo` always uses
  the request's.
- **PJ17 Order.** `POWR 0` replies, then shuts down (FW). `RCNC` injects its
  key and waits for the injection (`timing.key_inject_ms`, more under
  `ui_busy`), then replies (FW: synchronous injection, 04 §2.1). Every other
  command acts, then replies (ASSUMED).

The commands in `ltv3500pro` (examples with class 1; any class digit
dispatches the same, PJ12; every reply ends in CR; "close" means close with
nothing sent):

| Line | Reply | Effect | Mark |
| --- | --- | --- | --- |
| `%1POWR ?` | `%1POWR=1` | none | UNIT, FW (hard-coded) |
| `%1POWR 1` | `%1POWR=OK` | stores 1; nothing else | FW; the reply text ASSUMED |
| `%1POWR 0` | `%1POWR=OK`, sent before the effect | PW3 | FW; the reply text ASSUMED |
| `%1INPT 31` to `34` | `%2INPT=OK` | AV1, AV2, AV8 (`OK` follows the request, not the switch) | FW |
| `%1INPT ?` | LiveTV in front: `%1INPT=31` to `34`; LiveTV on another source: `%1INPT=0`; anything else in front: `%1INPT=ERR3` | none | FW |
| `%1INST ?` | `%1INST=31 32 33 34` | none | FW |
| `%1AVMT 10`, `11`, `20`, `21`, `30`, `31` | `%1AVMT=OK` | AV3, AV5; stores the parameter (AV4) | FW actions; the reply text ASSUMED |
| `%1AVMT ?` | `%1AVMT=<avmt_stored>` | none | FW |
| `%2SVOL 1`, `%2SVOL 0` | `%2SVOL=OK` | AV5 | FW action; the reply text ASSUMED |
| `%2RCNC n`, n at character 7 is `0` to `8` | `%2RCNC=OK` | injects up, down, left, right, dpad_center, back, menu, settings, home; AV2 for 5, 7, 8 | FW |
| `%2RCNC x`, character 7 anything else | `%2RCNC=ERR2` | none | FW |
| `%1NAME ?` | `%1NAME=<settings.name>` | none | FW |
| `%1INF1 ?`, `INF2 ?`, `INFO ?` | `%1INF1=<identity.inf1>` and so on | none | FW; `inf2` UNIT |
| `%1CLSS ?` | `%1CLSS=CLASS2` (`identity.clss`) | none | UNIT |
| `%2SVER ?` | `%2SVER=<identity.sver>` | none | FW (content) |
| `%2IRES ?` | LiveTV in front with a signal: `%2IRES=<signal[source]>`; else `%2IRES=<pjlink.ires_unavailable>` | none | FW (`w h`); the rest ASSUMED |
| `%2RRES ?` | `%2RRES=<identity.rres>` | none | FW |
| anything else | close | none | UNIT, FW (PJ14, PJ15) |

Only character 7 of an `RCNC` line counts: `%2RCNC 45` is the `dpad_center`
key (FW: a single digit at character 7).

### 2.5 The `fixed` profile

A hypothetical firmware that follows the specification (SPEC), so the driver's
detection of the connection model and its error handling are tested both
ways. It sets: `pjlink.sessions` = `kept`, `pjlink.session_idle_s` = 30,
`pjlink.errors` = `spec` (ERR1 for unknown commands, ERR2 for parameters, PJ14,
PJ15; ERR3 where `ltv3500pro` has it), `identity.clss` = `2`,
`pjlink.powr_query` = `state` (1 when on; 3 while booting and 2 while shutting
down, whenever the port serves then), `pjlink.reply_class` = `echo`, and the
password handling of PJ11. Still one connection served at a time (the
specification allows that, 03 §3.6), still no server in standby, still
`POWR 0` = PW3.

### 2.6 UDP 4352: search and notifications

- **PU1** The UDP socket belongs to the PJLink service (FW 04 §2.1): it
  answers only while `settings.pjlink` is on and the TCP port mode is `serve`.
- **PU2 Search.** A datagram `%2SRCH` (followed by CR, LF or nothing;
  ASSUMED) gets `%2ACKN=<mac>` + CR (UNIT 00: the reply carries the MAC), the
  MAC with colons in `udp.mac_case`, sent to the sender's address and, per
  `udp.srch_reply_to`, its source port (`source`) or 4352, after
  `udp.srch_delay_ms`. A search does not register its sender for
  notifications (FW: the destination is the setting only, 04 §2.1; the newer
  firmware line's registration, 03 §7.2, is not this one's).
- **PU3** Anything else that arrives is ignored (ASSUMED).
- **PU4 Notifications** go to `settings.notify_ip`, port 4352
  (`settings.notify_port` in tests), from `udp.notify_from`. None when the
  address is empty (ASSUMED) or PJLink is off (FW).
- **PU5 What is sent** (FW 04 §2.1, EC F6): at each network-up (PW6, PW11),
  `%2LKUP=<mac>` + CR then `%2POWR=1` + CR (after a resume too:
  `notify.at_resume`); on every change of LiveTV's source, `%2INPT=3x` + CR
  (the TV app's tune broadcast); when LiveTV comes back to the front on the
  same source, the same (`notify.inpt_on_return`); selecting the source
  already shown sends nothing (`notify.inpt_same_source` = false). Never
  `%2POWR=0` and never `%2ERST` (FW: not in the code).
- **PU6** The model queues notifications; the server sends them within 20 ms
  (real) of falling due. The `udp_drop` fault loses them.

---

## 3. The 4660 server

### 3.1 Connections and reads

- **K1** It runs while Android is up, with no menu switch (FW 04 §2.2); its
  port follows §1.2. `k01.enabled` = false (only `other_line`) makes it
  `refused` while up.
- **K2** One thread per connection; connections are kept; no greeting
  (ASSUMED; C13); no idle timeout (`k01.idle_timeout_s` = null; ASSUMED; H6).
- **K3 One read, one chunk.** Each `recv` of at most 100 bytes is matched as
  a whole (FW 04 §2.2). The fake reads exactly so, whatever has arrived, so
  the client's writes and TCP's segments reach the matching unchanged: two
  frames in one segment are one chunk, a frame split across two segments is
  two.
- **K4 Matching**, in this order (the order FW; the precise test is
  `k01.wildcard`, ASSUMED):
  1. a frame of kind `exact` equal to the chunk;
  2. a frame of kind `digits3` (5 fixed bytes, 3 digits, CR) whose 5 fixed
     bytes start the chunk;
  3. a frame of kind `any2` (6 fixed bytes, 2 bytes, CR) whose 6 fixed bytes
     start the chunk.

  With `strict` (default), steps 2 and 3 also require the chunk to be exactly
  9 bytes ending in CR, and step 2 three ASCII digits, so a chunk holding two
  frames, or part of one, never matches: the research's own conclusion (04
  §2.2). With `prefix`, steps 2 and 3 look at the fixed bytes only, as the
  research describes the key being built, so two value frames in one chunk run
  the first one's value (`P050` + `P060` sets 50). H5 and G6 decide.
- **K5 Unmatched:** nothing is sent; the connection stays open (FW).

### 3.2 The command table

`k01_table` in the fixture file, one object per row: `id`, `frame` (the bytes
as JSON text; `#` marks a digit position, `*` any byte), `match` (`exact`,
`digits3`, `any2`), `action`, `ack` (`after` or `before`), `mark`. The frames
are the research's (FW 04 §2.2); the ids are our own names. In the JSON the
backslash of `sdr_mode`'s frame is escaped (`"k01s\\###\r"`).

| id | Frame (CR at the end) | Match | Action | Mark |
| --- | --- | --- | --- | --- |
| `power_off` | `k01s` + 0x60 + `000` (``k01s`000``) | exact | ACK first, then key 26: PW2 | FW |
| `key202_a`, `key202_b` | `k01sA000`, `k01sA001` | exact | key 202 (K8) | FW (meaning UNKNOWN) |
| `input_hdmi1`, `_hdmi2`, `_hdmi3`, `_av` | `k01sB014`, `k01sB024`, `k01sB034`, `k01sB001` | exact | AV1, AV2, AV8 | FW |
| `input_android` | `k01sB00A` | exact | foreground `home` (AV2) | FW |
| `key_up`, `_down`, `_left`, `_right`, `_enter` | `k01sU000` to `k01sU004` | exact | keys up, down, left, right, enter | FW |
| `key_input`, `key_menu` | `k01sU005`, `k01sU006` | exact | keys input, menu | FW |
| `key_back` | `k01sU007` | exact | key back (AV2) | FW |
| `key_settings` | `k01sU008` | exact | key settings (AV2) | FW |
| `key_mute` | `k01sU009` | exact | key mute: toggles `muted` | FW |
| `volume_down`, `volume_up` | `k01sP200`, `k01sP201` | exact (wins over `volume_set`) | one step (AV5) | FW |
| `volume_set` | `k01sP###` | digits3 | `volume` = the number (AV5) | FW; the range ASSUMED |
| `mute_on`, `mute_off` | `k01sQ001`, `k01sQ000` | exact | `muted` | FW |
| `picture_mode` | `k01sM@**` | any2 | `picture_mode` = the two bytes as a number 00 to 09 | FW |
| `sdr_mode`, `hdr_mode` | `k01s\###`, `k01s]###` | digits3 | `sdr_mode`, `hdr_mode` | FW |

### 3.3 Replies

- **K6 ACK and NAK.** A matched row runs its action, then sends `k01y` + CR,
  except `power_off`, which sends `k01y` + CR first and then injects key 26
  (FW). Key rows wait for the injection (`timing.key_inject_ms`) before the
  ACK (ASSUMED, as PJ17). A value out of range (`volume_set` above
  `volume.max`; `picture_mode` above 09 or not two digits) sends `k01n` + CR
  and changes nothing (`k01.out_of_range` = `nak`, ASSUMED); `clamp` sets the
  nearest value and ACKs.
- **K7 Queries** answer their text + LF with no ACK before it
  (`k01.query_ack` = `none`; FW for "text plus LF", 04 §2.2; the rest
  ASSUMED).
- **K8 Key 202** (`key202_a`, `key202_b`): ACK; its effect is
  `k01.key202` = `none` (FW: injects key 202, which is not Android's power
  key; its meaning UNKNOWN, 04 §2.2; G5).

### 3.4 Queries

04 §2.2 names seven queries (power status, input, volume, mute, MAC, device
name, temperature) and one answer (`Now ON`), but not their frames. So the
fixture's `k01_queries` lists the seven with `frame: null`: nothing matches
them and nothing answers them, until R1 (a re-read of the firmware's table)
or H1 fills them in. The reply templates take `{volume}`, `{muted}`, `{mac}`,
`{name}`, `{source}`, `{temperature}`; only `power` has one (`Now ON` + LF
while the server serves, FW).

A test of the driver's 4660 query path sets a stand-in through the run's
overrides (`k01_queries.power.frame` = `TEST-ONLY…`), and says so in its
name. No shipped profile, scenario or fixture carries an invented frame; the
profile loader refuses a non-null query frame in the fixture file until the
coordinator marks it with its source (`"source": "R1"` or `"H1"`).

---

## 4. Wake-on-LAN

- **WL1 Listener.** UDP on each `--wol-port` (repeatable): in a live run on
  the wildcard address (a broadcast reaches only a socket bound to it), in
  tests on 127.0.0.1. It runs in every state but `mains_off`: it stands for the
  network card (03 §10.1; that the card listens in standby ASSUMED).
- **WL2 Recognition.** Anywhere in the datagram, six `FF` bytes followed by
  the MAC sixteen times; bytes after that (a SecureOn password) are ignored;
  the port does not matter (03 §10.1). Verdicts: `woke`, `ignored` (with the
  reason), `other_mac`, `not_magic`.
- **WL3 Effect** (with `wol_armed` true; when false every packet is
  `ignored: not armed`):

  | State | Effect | Mark |
  | --- | --- | --- |
  | `on` | ignored: already on | ASSUMED (EC P7; H9) |
  | `booting`, `shutting_down`, `updating` | ignored: in a transition (PW7) | ASSUMED |
  | `standby` | `booting` (`resume`) when `wol.from_standby` | DOC (01 §1.2); H7 |
  | `off` | `booting` (`cold`) when `wol.from_off` (default false) | UNKNOWN (04 §5); H7c |
  | `mains_off` | nothing (no listener) | ASSUMED |

- **WL4 Arming** is ST3: the menu value, re-armed at every network-up by the
  4660 app.
- **WL5** Many packets in one burst start one boot; the rest are `ignored: in
  a transition`.
- **WL6** Each packet is logged with its verdict. The `wol_ignore` fault
  drops the next N packets for the MAC (a lost packet).

---

## 5. Fault switches

A fault is added through the control API (`POST /fault`) or a scenario step,
lives until cleared or for `count` uses, and marks every log entry it altered
(`fault: "<kind>#<id>"`). Common parameters: `server` (`pjlink`, `k01`, `udp`,
`wol`), `count` (uses: connections for connection faults, lines or chunks for
command faults, datagrams, packets), `match` (a PJLink command such as `POWR`,
or a 4660 row id).

| Kind | Server | Parameters (default) | What happens | What the driver must survive |
| --- | --- | --- | --- | --- |
| `holder` | pjlink | `hold_s` 30, `gap_s` 0.1, `repeat` (null: until cleared), `ends_with` `close` (or a line to send) | A client inside the fake connects to its own PJLink port, reads the greeting, sends nothing for `hold_s`, closes (or sends `ends_with`), waits `gap_s`, and again. Its connections are logged with `holder: true`. The defaults are what the unit showed: 30.0 s holds, almost back to back (UNIT 00). | EC T1: greeting waits of 0 to 30 s, giving up without wedging, moving to 4660 |
| `wedged` | pjlink | — | A `holder` that never lets go: the thread is held until the fault clears or the projector restarts. | EC T2 |
| `greeting_delay` | pjlink | `ms` 3000 | The greeting goes out `ms` after accept; the thread is busy meanwhile. | greeting limits |
| `reply_delay` | pjlink, k01 | `ms` 8000, `phase` `after_action` (or `before_action`) | The command runs on time and its reply waits `ms` (or the whole command waits); the late reply is sent if the socket still takes it. On PJLink the one thread is busy all along. | replies past the client's timeout; a written command may have run (EC §7) |
| `lose_reply` | pjlink, k01 | `then`: pjlink `fin` (or `rst`, `hold` with `hold_s`); k01 `keep` (or `fin`, `rst`) | The command runs; no reply; then the socket ends as `then` says. | EC T8 |
| `reset_mid_reply` | pjlink, k01 | `bytes` (half the reply) | The first `bytes` of the reply, then an RST. | partial lines |
| `boot_silent` | pjlink, k01 | `s` 10, `then` `serve` (or `reset`) | In the next boot the ports listen `s` before they serve; connections made meanwhile wait, then are served in order (or reset). | "the port is open but says nothing" |
| `boot_hang` | model | — | The next boot reaches `network_s` (notifications go out) and never `listen_s`: the ports refuse. | the wake window, Not Answering |
| `slow_boot` | model | `factor` 3 | The next boot's offsets times `factor`. | long boots |
| `hung` | pjlink, k01 | — | The port completes connects and serves nothing (`backlog` while on): Android hung (EC P12). | mute ports |
| `refuse` | pjlink, k01 | — | The port refuses while on, the setting unchanged. | |
| `blackhole` | pjlink, k01 | — | The port is `silent` while on. | |
| `ui_busy` | model | `ms` 2000 | Each key injection takes `ms` (PJ17, K6): late replies, a late next accept. | EC T3 |
| `k01_close` | k01 | — | The 4660 server closes every open connection now (FIN), as an app restart would. | reconnecting |
| `udp_drop` | udp | `what` `notify` (or `ackn`, `all`) | Datagrams the fake would send are dropped. | datagrams are hints |
| `wol_ignore` | wol | `count` 1 | The next magic packets for the MAC are ignored. | the burst |

The brief's other faults are events or profiles: **settings reset as after a
firmware update**: `firmware_update` (PW9) or `factory_reset` (PW10); **a
fixed firmware**: profile `fixed` (§2.5); **an address change**: event
`address` (§6.2); **a different model string**: profile `other_model`, or
`replace_unit` (ID3) for another unit at the same address.

---

## 6. Control interface

### 6.1 Ports, state file, security

Plain HTTP with JSON on **127.0.0.1 only**: port 8095 by default (`SC` §2.1),
`--control-port 0` for any free one (what tests use). Each run makes a random
token and writes `<state-dir>/server.json` (mode 0600; default state
directory `build/fakepj/`, gitignored with `build/`):

```json
{"pid": 1234, "control_url": "http://127.0.0.1:8095", "token": "<random>", "started": "<ISO time>",
 "live": false, "silent_supported": true,
 "projectors": [{"id": "pj1", "profile": "ltv3500pro", "mac": "00:00:5e:00:53:01", "bind": "127.0.0.1",
                 "ports": {"pjlink": 4352, "k01": 4660, "udp": 4352, "wol": [8096]}, "notify": null}]}
```

Every request carries `X-Fakepj-Token`; one without it, from another address,
or with a `Host` other than `127.0.0.1:<port>` or `localhost:<port>` gets 403
(the Hue fake's rules, `tools/fakebox/control.py`). `server.json` is removed
when the fake stops (only if it is still that process's).

### 6.2 HTTP API

`pj` may be left out when one projector runs. Errors: 400 `{"error": text}`;
404 for an unknown route.

| Request | Body or query | Answer |
| --- | --- | --- |
| `GET /projectors` | | `{"projectors": [{id, profile, mac, bind, ports, notify}]}` |
| `GET /state` | `pj`, `path` | `state()` (§1.1) plus `faults`, `silent_supported`; with `path`, `{path, value}` |
| `GET /log` | `pj`, `n` (50), `since` (a seq), `server`, `kind`, `conn` | `{"entries": [...]}`, oldest first (§6.4) |
| `GET /count` | `pj`, `kind`, `server`, `cmd`, `frame`, `action`, `since` | `{"count": n}` |
| `GET /actions` | `pj`, `since` | `{"actions": [{seq, t_ms, channel, conn, action}]}` |
| `POST /key` | `{pj, key, repeat}` | `{ok, state}` |
| `POST /event` | `{pj, name, args}` | `{ok, state}`; `address` with `args.host` updates the bridge's routes (§7.6), with `args.ports` moves the listeners |
| `POST /set` | `{pj, path, value}` | `{ok}`; settings, AV fields, `power` (PW12), `identity.*` |
| `POST /profile` | `{pj, name, set}` | `{ok, profile, switches}`: switch profile or patch switches live |
| `POST /fault` | `{pj, kind, server, count, match, params}` | `{ok, fault: {id, ...}}` |
| `POST /clear` | `{pj, kind}` | `{ok, cleared: n}` (all faults when `kind` is null) |
| `POST /wait` | `{pj, path, equals \| in, timeout_s}` (at most 60) | `{ok, value, waited_s}` |
| `POST /mark` | `{label}` | `{seq}`: a marker in the log, for `since` |
| `POST /reset` | `{pj}` | `{ok}`: back to the run's start state, faults cleared, log kept |
| `POST /stop` | | `{ok}` |
| `POST /bridge/...` | §7.6 | |

### 6.3 CLI

`tools/fakepj.py`, standard library only, safe under `python3 -I` (it puts its
own directory on `sys.path`, as `tools/fakebox.py` does). Every command but
`serve` and `conform` talks to the running fake through `server.json`.

```
serve [--pj SPEC]... [--live] [--bind ADDRESS] [--control-port 8095] [--state-dir DIR]
      [--time-scale X] [--start on|standby|off] [--set SWITCH=VALUE]... [--notify HOST:PORT]
      [--wol-port N]... [--quiet]
    SPEC: PROFILE[,id=ID][,mac=MAC][,pjlink=PORT][,k01=PORT][,udp=PORT][,wol=PORT]
    Without --live everything binds 127.0.0.1: one ltv3500pro on 4352 (TCP), 4660, 4352 (UDP) and
    Wake-on-LAN 8096 unless SPEC gives ports (0: any free one).
state [--pj ID] [--path DOTTED]          key NAME [--pj ID] [--repeat N]
set PATH VALUE [--pj ID]                 event NAME [KEY=VALUE]... [--pj ID]
fault KIND [KEY=VALUE]... [--server S] [--count N] [--match M] [--pj ID]
fault clear [KIND] [--pj ID]             profile [NAME] [--set SWITCH=VALUE]... [--pj ID]
log [--pj ID] [-n 50] [--since SEQ] [--server S] [--kind K] [--json] [--follow]
count [--pj ID] [--kind K] [--server S] [--cmd C] [--frame F] [--action A] [--since SEQ]
wait PATH VALUE [--timeout 30] [--pj ID]   mark LABEL   projectors   stop
conform record|diff ...                  (§8; forwards to fakepj.conformance.main)
```

KEY=VALUE values are JSON when they parse, else text. Exit 0 on success, 1 on
a refusal or an unreachable fake (the message says which), 2 on usage.

### 6.4 The log

One entry per thing that happened, kept in memory (the last 20000) and
appended to `<state-dir>/log.jsonl`:

| Field | Meaning |
| --- | --- |
| `seq` | monotonic per process |
| `t_ms` | fake milliseconds since the run started; `wall` the local time `HH:MM:SS.mmm` |
| `pj`, `server` | `pjlink`, `k01`, `udp`, `wol`, `model`, `control` |
| `conn` | `p<n>` (PJLink TCP, in accept order), `k<n>` (4660), `u<n>` (datagram), `w<n>` (magic packet); `holder: true` on the holder's |
| `peer` | `host:port` of the other end |
| `kind` | `mode` (a port mode change), `accept`, `greeting`, `rx`, `tx`, `exec`, `end`, `datagram_in`, `datagram_out`, `wol`, `transition`, `fault`, `control`, `mark` |
| `bytes` | the bytes, escaped (`\r`, `\n`, `\xNN`); a password digest replaced by `<digest ok>` or `<digest wrong>` |
| `cmd` | PJLink: command and parameter (`POWR 0`), the class in `class`; 4660: the row `frame` id or null |
| `verdict` | on `rx`: `ok`, `unknown`, `undescribed`, `unmatched`, `discarded`, `auth_failed`, `auth_timeout`; on `wol`: WL2's |
| `action` | on `exec`: §6.5's vocabulary |
| `how` | on `end`: `fin`, `rst`, `leak`, `abandon`, `peer_fin`, `peer_rst` |
| `fault`, `note` | the fault that altered it; free text |

A line is logged as `rx` when it is read, before any fault acts, so a test can
tell "received, reply lost" from "never received".

### 6.5 Actions

What the model did, one string each, the same in both fakes:
`power:standby_key`, `power:shutdown`, `power:store_1`, `power:resume`,
`power:cold_boot`, `key:<android name>` (`up`, `down`, `left`, `right`,
`dpad_center`, `enter`, `back`, `menu`, `settings`, `home`, `input`, `mute`,
`vol_up`, `vol_down`, `key202`), `source:<source>`, `foreground:<value>`,
`laser:on`, `laser:off`, `avmt_store:<code>`, `mute:on`, `mute:off`,
`volume:<n>`, `picture_mode:<n>`, `sdr_mode:<n>`, `hdr_mode:<n>`,
`notify:<payload>`. "Exactly one power-off was received" is
`count(kind=rx, cmd="POWR 0") == 1`; "exactly one shutdown ran" is
`count(action="power:shutdown") == 1`.

---

## 7. Process model and parallelism

### 7.1 Inside the process

Per projector: the PJLink thread (PJ1), a PJLink UDP thread, a 4660 accept
thread plus one thread per connection, one thread per Wake-on-LAN port, the
holder's client thread when that fault is on, and a ticker (every 10 ms real)
that calls `model.sync()`, applies port modes, sends due notifications and
starts holder rounds. One `threading.RLock` per projector guards the model and
its faults; no thread sleeps or does I/O while holding it. The model is pure:
it says what to send and when; the servers do the I/O.

Port modes (`tools/fakepj/net.py`):

- `serve`: a listening socket (backlog 50, `SO_REUSEADDR`), accept running.
- `backlog`: the same socket, accept paused.
- `refused`: the port held by a bound socket that does not listen, so SYNs get
  an RST and no other process takes the port. Going there from a listening
  socket closes it and binds the non-listening one at once; a failed bind is
  retried every 50 ms and logged.
- `silent`: the listening socket's backlog set to 0 (`listen(0)` again) and
  its accept queue kept full with one filler connection the fake opens to
  itself, accept paused: Linux then drops new SYNs, and clients' connects time
  out, with no privilege and no firewall rule. Leaving `silent`:
  `listen(50)`, accept the queue, close the filler, and reset (`SO_LINGER` 0)
  every connection that was waiting, since they predate the wake (PJ8). At
  start the fake checks the technique once (a connect to a silent listener
  must time out within 300 ms); where it does not, `silent` falls back to
  `refused`, `silent_supported` is false in `server.json` and `/state`, and
  the tests that need it skip with that reason.
- Abandoned connections (`silent`, `mains_off`): kept, never written, reset at
  the next wake or at stop.
- UDP: while the port does not answer, datagrams are read and dropped.

### 7.2 Ports: tests and a live session

**Tests**: everything on 127.0.0.1, every port `0` (the system's pick), the
control port too, each fake with its own temporary state directory, so any
number run at once (`tools/parallel.py` runs one process per test file). The
tests assert that nothing binds another address.

**A live session** (later, with the room's go-ahead, never by a builder):

```
tools/fakepj.py serve --live --bind 192.0.2.7 --notify 10.0.2.10:4352 --wol-port 8096
```

- TCP 4352 and 4660 and UDP 4352 are the real numbers (unprivileged), so a
  `--dev` driver on the controller reaches the fake by setting the device's
  address to 192.0.2.7 in Composer's Network tab: no hook needed for TCP. UDP
  4352 binds the wildcard address so a broadcast `%2SRCH` arrives.
- Wake-on-LAN: `C4:SendWOL` sends to port 9 (`API 32/_22`), and ports 9 and 7
  need a privilege the VM's user does not have. So the live run listens on
  8096 and a `--dev` build sends its magic packets there through a dev-only
  hook, as the Hue project's `syncbox/devhooks.lua` (release builds refuse
  it). That hook is the coordinator's decision, outside this design.
- Guards: `--live` is required for any address but 127.0.0.1; the fake sends
  only to `--notify` and to the senders of searches; it refuses to start when
  4352 or 4660 is taken; it prints every address it will send to.
- The real projector also answers searches and sends its notifications to the
  controller: the dev driver must tell them apart by sender, which is part of
  what the session tests.
- Afterwards: the dev driver has learned the fake's MAC. The session's brief
  ends by clearing it (the driver's own "use previous projector" path, or its
  override property), as the Hue project's ends with Forget Pairing, before
  the release build goes back.

### 7.3 Time

All durations in profiles and faults are fake time. The model takes a clock:
`ManualClock` (moves only by `advance`; the model tests and the Lua fake use
it) or `ScaledClock(scale)` (wall time times `--time-scale`, plus whatever
`advance` added; the servers use it). Server sleeps are fake durations
divided by the scale. Kernel timings (SYN retransmissions, the `silent`
technique) do not scale. A 45 s cold boot at `--time-scale 20` takes 2.25 s.

### 7.4 Python tests: the in-process API

```python
from fakepj import server, wire
with server.start(profile="ltv3500pro", set={"switches.wol.from_off": True},
                  time_scale=20, start="on", notify=("127.0.0.1", port)) as pj:
    pj.ports                      # {"pjlink": 41234, "k01": 41235, "udp": 41236, "wol": [41237]}
    t = wire.pjlink_exchange("127.0.0.1", pj.ports["pjlink"], b"%1POWR ?\r")
    pj.call(lambda m: m.key("power"))
    pj.wait("power", "standby", timeout_s=5)
    assert pj.count(kind="rx", cmd="POWR 0") == 0
```

- `server.start(...)` returns a started `ProjectorServer` (a context manager);
  `server.Fleet([...])` runs several; `ProjectorServer.control()` starts the
  HTTP control on a free port when a test wants it.
- `wire` (agent F2) holds the clients every test, scenario runner and the
  conformance script use: `pjlink_exchange(host, port, line, *, password=None,
  digest=None, then_send=None, same_write=False, connect_timeout=1,
  greeting_timeout=2, reply_timeout=2)` returns a transcript (§8.1's fields);
  `K01Conn(host, port)` with `.write(bytes)`, `.read(timeout)`, `.close()`;
  `udp_exchange(host, port, data, timeout, bind_port=0)`;
  `magic_packet(mac)` and `send_magic(host, port, mac)`.
- Python tests use `unittest`, one file per area (§9.3), each runs in a few
  seconds: short holds (`hold_s` 0.3), scaled clocks, `advance`.

### 7.5 Lua specs: the Lua fake and the transport hook

Busted specs never open a socket. They use the Lua fake,
`tests/helpers/fake_projector.lua`, plugged into the fake runtime through a
transport hook that agent F5 adds to `tests/helpers/fake_c4.lua`.

**The hook.** `fake.set_net_transport(t)` (nil restores today's record-only
behaviour). With a transport set, the runtime's network calls go through it:
the dynamic connection calls it already fakes (`CreateNetworkConnection`,
`NetPortOptions`, `NetConnect`, `NetDisconnect`, `SendToNetwork`;
`API 32/_1, _25, _23, _24, _20`), and new fakes for `C4:SendWOL` (builds the
102-byte packet and sends it to 255.255.255.255 on its port, default 9; `API
32/_22`), `C4:SendBroadcast` (`API 32/_18`) and UDP `C4:CreateServer`,
`C4:DestroyServer` with `OnServerDataIn` (`API 33/_2, _3, _5`). The socket
object of `C4:CreateTCPClient` (`API 14`) joins the hook when the driver
chooses that route (`05 §3.1`), following the fake runtime's rule of adding a
fake when the driver first uses an API. What Director reports to the driver
for each transport event (which callback, ONLINE and OFFLINE, its own connect
timeout) is the fake runtime's model, marked `[assumed]` there where no SDK
file or hardware note shows it.

A transport implements:

```lua
t:tcp_connect(h)            -- h = {id = "c1", host = "10.0.2.160", port = 4352}; the outcome is an event
t:tcp_send(id, data)        -- one call is one write
t:tcp_close(id)             -- FIN
t:udp_send(host, port, data, opts)   -- opts.broadcast, opts.source_port
t:udp_listen(port)          -- returns true or nil, err (one listener per port)
t:udp_unlisten(port)
t:next_due()                -- fake ms of the next event it holds, or nil
t:take_due(now_ms)          -- the events with at_ms <= now_ms, in order
-- events: {at_ms, kind = "connected" | "refused" | "timeout" | "data" | "closed" | "reset" | "datagram",
--          id, data, port, from_host, from_port}
```

`c4.advance(ms)` steps through runtime timers and transport events in time
order. A `silent` port produces no event: the runtime's own connect timeout
decides.

**The Lua fake** implements every rule of this document on that interface,
with the same profiles, 4660 table, actions and log fields, on the runtime's
clock (`attach`) or its own (`advance`):

```lua
local fake_projector = require("helpers.fake_projector")
local pj = fake_projector.new({profile = "ltv3500pro", set = {...}, start = "on",
                               host = "10.0.2.160", controller = "10.0.2.10"})
pj:attach(fake)             -- fake.set_net_transport(pj): host's 4352, 4660, UDP 4352 and broadcasts
pj:key("power"); pj:event("factory_reset"); pj:set("settings.pjlink", false)
pj:fault("holder", {hold_s = 30}); pj:clear()
pj:state(); pj:log(filter); pj:count(filter); pj:actions()
pj:advance(ms)              -- own clock, when not attached (the scenario runner)
```

Where Linux decides in Python, the Lua fake decides by rule: a write is one
segment, and two `tcp_send` calls at the same fake millisecond with no event
between them are one segment (a pessimistic Nagle, so the K3 trap is
reachable); for PJ5, bytes sent before the server read the first line are
dropped (end `fin`), bytes sent after it make the end `reset`; the `holder`
is an internal connection on the same FIFO; `silent` is no event at all.
Notifications go to `controller` when `settings.notify_ip` equals it and a
`udp_listen(4352)` exists.

### 7.6 End to end: Lua to real TCP

The driver's Lua runs in `lua5.1` with the fake runtime; its connections must
reach the Python fake's real sockets. Lua 5.1 has no sockets, and the owner's
rule is no socket rock. The options:

| Option | How | For | Against |
| --- | --- | --- | --- |
| A. HTTP bridge through `curl` | the fake's control server holds real client sockets; Lua asks it `connect`, `send`, `poll` with `curl` through `io.popen` | the Hue precedent (`real_url.lua` runs `curl` the same way); synchronous and simple; Python's selectors do the I/O; time-coupled through the bridge's clock; the bridge can refuse any non-loopback target | a process per call (about 10 ms): ample for a projector's few lines a second |
| B. FIFO pair with a coprocess | a Python process reads requests from one named pipe and writes events to another | lower latency | a blocking read on a pipe stalls the whole harness; pipe clean-up; framing by hand |
| C. A one-shot client per exchange | `io.popen("python3 oneshot.py --send LINE")` | trivial | cannot do the greeting-then-send interplay, held connections or 4660's kept connection; the driver's transport is bypassed |
| D. `io.popen(cmd, "w")` plus a polled output file | write requests to a child's stdin, read its events from a file | no HTTP | two channels to synchronise, partial reads of the file |
| E. A socket rock (LuaSocket, luaposix) for the tests only | | real sockets in Lua | ruled out by the owner; Snap One is removing LuaSocket from drivers (05 §3.3) |

**Recommendation: A.** The bridge lives in `tools/fakepj/bridge.py`, mounted
under `/bridge/` on the control server, with the same token and loopback
rules. Its rule above all: **every target is 127.0.0.1**; a route to anything
else is refused, so nothing can leave the VM through it.

| Request | Body | Answer |
| --- | --- | --- |
| `POST /bridge/open` | `{scale}` (default the fake's) | `{session, now_ms}` |
| `POST /bridge/route` | `{session, host, pj, kind}`: kind `fake` maps the host's TCP 4352 to that projector's PJLink port, TCP 4660 to its 4660 port, UDP 4352 to its UDP port, and UDP 9, 7 and the dev hook's 8096 to its Wake-on-LAN port; `silent` and `refused` make the host behave so | `{ok}` |
| `POST /bridge/connect` | `{session, host, port}` | `{id}`; the outcome comes as an event |
| `POST /bridge/send` | `{session, id, data_b64}` | `{ok}` (one `sendall`, `TCP_NODELAY` on) |
| `POST /bridge/close` | `{session, id, rst}` | `{ok}` |
| `POST /bridge/udp_send` | `{session, host, port, data_b64, broadcast}` | `{ok}` (a datagram to 255.255.255.255 or 10.0.2.255 goes to the matching port of every routed fake) |
| `POST /bridge/udp_listen` | `{session, port}` | `{ok}`: a loopback socket stands for the driver's port; a routed fake's notification target is pointed at it |
| `POST /bridge/poll` | `{session, wait_ms}` (at most 1000) | `{now_ms, events: [{at_ms, kind, id, data_b64, port, from_host, from_port}]}` |
| `POST /bridge/close_session` | `{session}` | `{ok}` (closes its sockets) |

Event kinds as §7.5's. `from_host` is the routed host (10.0.2.160), never
127.0.0.1. An unrouted host behaves as `silent`. `now_ms` and `at_ms` are fake
time at the session's scale. The bridge reports `timeout` only after 120 s;
shorter connect timeouts are the fake runtime's.

`tests/helpers/real_net.lua` (agent F3) is the Lua side, a transport for §7.5's
hook: `real_net.new({state_dir, curl = "curl", trace})` reads `server.json`,
writes the token into a curl config file of mode 0600 in a private temporary
directory (`curl -K`, so it never appears in `ps`), and implements the
transport methods with one `curl` call each; `next_due()` is now plus 20 ms;
`take_due` long-polls. `real_net:run_until(pred, max_ms)` moves the runtime's
clock to each event's `at_ms`, firing timers due before it, then delivers the
event, until `pred()` holds or the time runs out.

`tools/e2e_projector.sh` starts a fake (`--time-scale` from
`E2E_FAKEPJ_TIME_SCALE`, its own temporary state directory, ports 0) and runs
`lua5.1` on an e2e script. Until the driver exists, the script is
`tests/e2e/bridge_selftest.lua`: a tiny PJLink exchange, a 4660 ACK, a wake,
a search and a notification through the fake runtime and the bridge. The
driver's own flows (`tests/e2e/projector_e2e.lua`) come with the driver.
Neither runs under `busted tests` or in CI; `tools/check.sh --only e2e` runs
it when the coordinator adds that check.

### 7.7 Shared scenarios

`tests/fixtures/projector_scenarios.json` (agent F4) turns the rules into
steps both fakes must pass:

```json
{"version": 1, "scenarios": [
  {"id": "SC-PJ-001", "rules": ["PJ1", "PJ9", "PJ16", "PW2", "WL3", "PU5"], "profile": "ltv3500pro",
   "level": "model", "start": "on", "set": {"settings.notify_ip": "10.0.2.10"}, "steps": [
     {"pjlink": "%1POWR ?\r",
      "expect": {"connect": "ok", "greeting": "PJLINK 0 \r", "reply": "%1POWR=1\r", "end": "fin"}},
     {"key": "power"}, {"advance_s": 3},
     {"expect_state": {"power": "standby", "ports.pjlink": "silent"}},
     {"pjlink": "%1POWR ?\r", "expect": {"connect": "silent"}},
     {"wol": "00:00:5e:00:53:01", "expect": {"verdict": "woke"}},
     {"advance_s": 6},
     {"expect_notifications": ["%2LKUP=00:00:5e:00:53:01\r", "%2POWR=1\r"]}
   ]}
]}
```

Steps:

| Step | Meaning |
| --- | --- |
| `pjlink` (`auth`: `none`, `good`, `bad`) | one whole exchange on a new connection: connect, wait for the greeting (2 s), send the line (with a digest if `auth` says so), collect until the server ends the connection or 2 s pass. Expect `connect` (`ok`, `refused`, `silent`), `greeting`, `reply`, `end` (`fin`, `rst`, `open`) |
| `pjlink_lines` (`same_write`) | two lines on one connection, the second after the first reply or in the same write. Expect `replies`, `end` |
| `pjlink_hold` / `release` | open a connection named `h`, read the greeting, keep it idle; `release` closes it (level `server`) |
| `k01` (`conn`) | one write on a kept connection (opened on first use); expect `reply` (bytes or null) within 1 s |
| `k01_writes` (`gap_ms`) | several writes: a split frame, or two frames in one write |
| `udp` | a datagram to the projector's UDP port; expect `datagrams` |
| `wol` | a magic packet for a MAC; expect `verdict` |
| `key`, `event` (`args`), `set`, `fault` (`params`, `count`), `clear`, `advance_s` | as the control API |
| `expect_state`, `expect_actions`, `expect_notifications`, `expect_count` | dotted paths of `state()`; actions and notifications since the previous such step; `{filter, equals}` |

Scenario fields: `id`, `rules` (the rule ids it covers), `profile`, `set`
(dotted overrides as in §1.8), `start`, `level`, `steps`. `level` `model`
scenarios run against the pure model (Python) and the Lua fake; `level`
`server` ones (holds, backlog order, kernel ends) against the Python servers
and the Lua fake. Every scenario also runs once against the Python servers.
A runner against the servers points the notification address at its own
loopback socket whenever the scenario sets one, and `expect_notifications`
compares payloads only. A scenario that one fake fails is a bug in that fake, never a
skipped test. At least 90 scenarios, and every rule id of this document in
at least one.

---

## 8. Conformance against the real projector

### 8.1 The script

`tools/fakepj/conformance.py`, run as `tools/fakepj.py conform`:

```
conform record --target real --host 10.0.2.160 --out build/conformance/real.json
               [--only C2,C3] [--budget 120] [--pace-ms 250] [--greeting-wait 35]
conform record --target fake [--profile ltv3500pro] [--seed build/conformance/real.json]
               --out build/conformance/fake.json
conform diff build/conformance/real.json build/conformance/fake.json [--report build/conformance/report.md]
```

- **Read-only by construction.** `tools/fakepj/safety.py` holds the
  allow-list of §8.2's lines and payloads; the script checks every line and
  datagram against it before the socket for a non-loopback target opens, and
  stops on the first refusal. `--target real` refuses a loopback host and has
  no option that widens the list.
- **The house rule on 4352** (`CLAUDE.md`): open, read the greeting, send one
  line, read the reply, close at once; one connection at a time; at least
  `--pace-ms` between probes. C10 and C11 send their second line only as the
  probe itself and close at once.
- **A held thread**: a greeting slower than 5 s is reported as "PJLink held by
  another client" (UNIT 00) with its wait; probes go on, each waiting up to
  `--greeting-wait`, and no new probe starts once `--budget` seconds have
  passed (the probes are ordered by value, C1 first). Pausing AWOL's driver
  first (H4) makes the run take seconds.
- **Transcript** per probe: `{probe, channel, sent, connect, t_connect_ms,
  greeting, t_greeting_ms, reply, t_reply_ms, end, t_end_ms}` (bytes as
  escaped text).
- **Seeding** (`--seed`): the fake target first takes the state the real
  transcript shows (source or Android in front, name, `AVMT ?`, `IRES ?`), so
  value probes compare exactly; without a seed they compare by shape
  (`%1INPT=3x`).
- **Diff**: bytes and ends exactly; timings reported, never failing; each
  difference names the switches (§1.7) it bears on, from a probe-to-switch map
  in the script.
- **Privacy**: the projector's address becomes 10.0.2.160 and its MAC
  `00:00:5e:00:53:01` everywhere, in the same letter case as received (C12
  needs the case); a `NAME` other than `AWOL` becomes `<name>`; firmware
  strings stay (they are AWOL's public versions). Nothing unredacted is
  written. Files go to `build/conformance/`; findings go to the issue with
  placeholders.
- Results never change a default by themselves (§8.5).

### 8.2 Read-only probes

Each is a query or a line the firmware cannot act on. Parse probes use only
`NAME`, never a command that can change anything.

| # | Probe | Settles |
| --- | --- | --- |
| C1 | greeting bytes and time (every PJLink probe records it) | PJ9, a holder (H4) |
| C2 | `%1POWR ?` | PJ16 terminator, the hard-coded 1 |
| C3 | `%1NAME ?`, `%1INF1 ?`, `%1INF2 ?`, `%1INFO ?`, `%1CLSS ?`, `%2SVER ?` | ID2 |
| C4 | `%2POWR ?`, `%2NAME ?`, `%2CLSS ?`, `%2INF2 ?` | `pjlink.reply_class` |
| C5 | `%1INPT ?`, `%2INPT ?`, `%1INST ?`, `%2INST ?` | AV1, the `INPT ?` forms |
| C6 | `%1AVMT ?` | AV4, `pjlink.avmt_initial` (only meaningful after a cold boot) |
| C7 | `%2IRES ?`, `%2RRES ?` | AV7 |
| C8 | `%1LAMP ?`, `%1ERST ?`, `%2FILT ?`, `%2SNUM ?`, `%2FREZ ?`, `%2INNM ?31`, `%2RLMP ?`, `%1ZZZZ ?` | PJ14 |
| C9 | `%1name ?`, `%1NAME?`, `%9NAME ?`, `#1NAME ?`, `PJLINK 2`, `%1NAME ?` + LF, `%1NAME ?` + CR LF | PJ5, PJ12, PJ13 |
| C10 | `%1POWR ?`, and after its reply `%1NAME ?` on the same socket | PJ5, PJ6: no second reply; FIN or RST |
| C11 | `%1NAME ?` + CR + `%1INF1 ?` + CR in one write | PJ5: one reply; the end |
| C12 | unicast `%2SRCH` from an ephemeral port, while also listening on the VM's UDP 4352 for 3 s | PU2: reply, ports, MAC case, delay |
| C13 | 4660: connect, wait 2 s (nothing expected), send `ZZZZZZZZ` + CR (its first bytes start no frame), wait 2 s (nothing expected), check the connection is still open, close | K2, K5 |
| C14 | the timings of C1 to C13 | `timing.reply_ms`, greeting waits |

Once R1 has the 4660 query frames, H1, H5 and H6 join this list (read-only:
queries only).

### 8.3 Checks that need the owner's go-ahead

These change what the projector does, or hold the controller's driver out, so
they run only when the owner says the room is free, and each restores what it
found. From `EC` §9: H1 to H20 (H7, the standby matrix, settles most power and
timing switches; H12 the re-arm; H13 PJLink off; H14 the password; H15 an
input from the home screen; H16 the laser across a standby; H10 the mains).
Added by this design:

| # | Check | Settles | Restores by |
| --- | --- | --- | --- |
| G1 | `%2RCNC 7` (settings opens), then `%1RCNC 5` (back, class digit 1), then `%2RCNC 9`; reply bytes and times | PJ16, PJ17, AV2, `timing.key_inject_ms` | the back key |
| G2 | `%2RCNC 8` (home), `%1INPT ?` (expect ERR3), then `%1INPT 3x` to the input found before | `INPT ?` outside LiveTV, `input.from_android` | that `INPT` |
| G3 | `%1INPT 3x` and `%2INPT 3x` for the input already shown | PJ16's `INPT` class, `notify.inpt_same_source` | nothing changes |
| G4 | `%1AVMT 11`, `%1AVMT ?`, `%1AVMT 10`, `%1AVMT ?`; a source change while blanked | AV3, AV4, `av.laser_after_source_change` | `%1AVMT 10` |
| G5 | 4660 `k01sA000` once | `k01.key202` | per what it did (the remote) |
| G6 | 4660 `k01sU008` alone (ACK), then `U008` and `U007` in one write (expect nothing), then `U008` in two writes 200 ms apart (expect nothing) | K3, K4, K6 | `k01sU007` |
| G7 | the PJLink remote IP pointed at the VM (the owner's hands in the menu), then a standby and wake and one input change, capturing UDP on the VM | PU4, PU5, `udp.notify_from` | the field set back |
| G8 | 04 Q3: one connection kept idle 2 s while a second waits | PJ2, PJ3 (holds every other client out for 2 s) | nothing changes |
| G9 | `%2SVOL 1` then `%2SVOL 0` | PJ16's `SVOL` reply, `volume.step` | the second step |

### 8.4 Research that needs no projector

Re-reading AWOL's public firmware image, as 04 did (range requests; the
private keys it holds are left alone, 04 §1.1; nothing extracted is
committed). This can run tonight and would turn many ASSUMED marks into FW
before the hardware session:

- **R1** The 4660 table's query frames and the form of each answer; the
  frames of the commands on the never-send list (restore defaults, locks,
  language, clock), so the fake can log them as "never send" and the driver's
  specs can assert it never does.
- **R2** The PJLink app: how the line is read (the reader class, PJ5), the
  header and separator checks (PJ12), the command comparison (PJ13), what
  each handler does with other parameters (PJ15, notably `POWR`), the reply
  prefix per command (PJ16), the reply terminator, the seed's hex case (PJ10),
  the notification socket's source port (PU4).
- **R3** The 4660 matcher: whether the wildcard keys check length and digits
  (K4), when `k01n` is sent (K6), whether queries are ACKed (K7), any socket
  timeout (K2).

### 8.5 From results to defaults

After a conformance run, a hardware session or an R round, the coordinator
changes the defaults in `tests/fixtures/fake_projector.json` and the marks
in this document (ASSUMED to UNIT or FW) in one pull request, updates the
scenarios whose expectations change in the same pull request, and both fakes
must still pass. The run's report goes to the issue and to Discussions with
placeholders.

---

## 9. Files, agents, tests

### 9.1 Layout

```
tools/fakepj.py                       the CLI (§6.3)
tools/fakepj/__init__.py              package marker, version
tools/fakepj/model.py                 the pure model: Projector, ManualClock, ScaledClock
tools/fakepj/profiles.py              loading, resolving and validating profiles and the 4660 table
tools/fakepj/server.py                ProjectorServer, Fleet, start()
tools/fakepj/pjlink.py                the PJLink thread, the holder client, UDP 4352
tools/fakepj/k01.py                   the 4660 server
tools/fakepj/wol.py                   the magic-packet listener and parser
tools/fakepj/net.py                   port modes (§7.1)
tools/fakepj/faults.py                fault records, matching, counting
tools/fakepj/log.py                   the log (§6.4), queries and counts
tools/fakepj/wire.py                  test clients (§7.4)
tools/fakepj/control.py               the HTTP control API and its client
tools/fakepj/bridge.py                the socket bridge (§7.6)
tools/fakepj/conformance.py           the conformance script (§8)
tools/fakepj/safety.py                the read-only allow-list (§8.1)
tools/e2e_projector.sh                the end-to-end runner (§7.6)
tests/fixtures/fake_projector.json    profiles and the 4660 table (§1.8, §3.2)
tests/fixtures/projector_scenarios.json
tests/helpers/fake_projector.lua      the Lua fake (§7.5)
tests/helpers/fake_c4.lua             gains the transport hook (§7.5)
tests/helpers/real_net.lua            the bridge's Lua side (§7.6)
tests/spec/fake_projector_spec.lua    the Lua fake and the hook
tests/spec/projector_scenarios_spec.lua
tests/e2e/bridge_selftest.lua
tools/tests/test_fakepj_*.py          §9.3
```

Model API (agent F1; agents F2, F4 and F6 build against it):

```python
Projector(profile, clock, *, pj_id="pj1", start="on", overrides=None)   # profile: a resolved dict
p.sync()                                  # apply every timeline step due by clock.now()
p.next_due() -> float | None              # fake time of the next step
p.ports() -> {"pjlink": mode, "k01": mode, "udp": mode}
p.pjlink_greeting(conn) -> Greeting(data: bytes, seed: str | None, auth_timeout_s: float | None)
p.pjlink_line(conn, line: bytes, seed) -> LineResult(reply: bytes | None, close: "fin" | "keep",   # line without its end
        delay_s: float, order: "act_first" | "reply_first", cmd: str | None, verdict: str,
        actions: list[str])
p.k01_chunk(conn, chunk: bytes) -> ChunkResult(reply: bytes | None, row: str | None,
        verdict: str, delay_s: float, order: "act_first" | "reply_first", actions: list[str])
p.udp_in(data: bytes, src: (host, port)) -> [(dest: (host, port), data: bytes, delay_s: float)]
p.wol_in(data: bytes) -> WolResult(verdict: str, reason: str | None)
p.take_outbox() -> [(dest: (host, port), data: bytes)]      # notifications now due
p.key(name); p.event(name, **args); p.set(path, value); p.get(path)
p.model_fault(kind, **params); p.clear_model_fault(kind=None)   # boot_hang, slow_boot, ui_busy
p.state() -> dict;  p.actions (newest last);  p.history (transitions, newest last)
```

Every method calls `sync()` first. `conn` is an opaque object the server
creates per connection; the model may keep session state on it (`fixed`).
`LineResult.close` = `keep` only with `pjlink.sessions` = `kept`. Faults stay
in the server layer, except `boot_hang`, `slow_boot` and `ui_busy`, which the
server hands to the model through `model_fault`.

### 9.2 Writers

Six agents at once, one writer per file. Everyone else is editing the rest of
the checkout at the same time. No agent runs `git`, `serve --live` or
`conform --target real`, or sends anything off 127.0.0.1. Python: the VM's
`python3`, standard library only, safe under `python3 -I`, `unittest`,
parallel-safe (ports 0, temporary directories). Lua: 5.1, tabs,
`.luacheckrc`, busted style, the fake runtime.

| Agent | Files |
| --- | --- |
| **F1** model | `tools/fakepj/__init__.py`, `model.py`, `profiles.py`; `tests/fixtures/fake_projector.json`; `tools/tests/test_fakepj_model.py`, `test_fakepj_profiles.py` |
| **F2** servers | `tools/fakepj/server.py`, `pjlink.py`, `k01.py`, `wol.py`, `net.py`, `faults.py`, `log.py`, `wire.py`; `tools/tests/test_fakepj_pjlink.py`, `test_fakepj_k01.py`, `test_fakepj_udp.py`, `test_fakepj_wol.py`, `test_fakepj_net.py`, `test_fakepj_faults.py` |
| **F3** control, CLI, bridge | `tools/fakepj.py`, `tools/fakepj/control.py`, `bridge.py`; `tests/helpers/real_net.lua`; `tests/e2e/bridge_selftest.lua`; `tools/e2e_projector.sh`; `tools/tests/test_fakepj_control.py`, `test_fakepj_bridge.py`, `test_fakepj_cli.py` |
| **F4** scenarios | `tests/fixtures/projector_scenarios.json`; `tests/spec/projector_scenarios_spec.lua`; `tools/tests/test_fakepj_scenarios.py` |
| **F5** Lua fake | `tests/helpers/fake_projector.lua`; `tests/helpers/fake_c4.lua` (the hook only); `tests/spec/fake_projector_spec.lua` |
| **F6** conformance | `tools/fakepj/conformance.py`, `safety.py`; `tools/tests/test_fakepj_conformance.py` |
| Coordinator | this file; `tools/check.sh` (an `e2e` check), `.luacheckrc` (`tests/e2e`), `docs/README.md` (index this design; not the front page), `CLAUDE.md` (commands), `docs/status.md`; later the driver's dev hook (§7.2) |

F2, F3, F4 and F6 write against §9.1's model API and §7.4's server API while
F1 builds them; F4 reports to the coordinator which scenario each fake fails,
and the coordinator relays it.

### 9.3 Tests

**`test_fakepj_profiles.py`** (F1): every named profile resolves and
validates; `base` chains and dotted `set`; refusals (unknown key, wrong type,
value outside a switch's list, a cycle, a non-null query frame without a
source); `fixed` differs from `ltv3500pro` in exactly §2.5's switches.

**`test_fakepj_model.py`** (F1, `ManualClock`, no sockets):
- power: PW1 to PW12, each transition and its port modes at every timeline
  step; `default_source` values; `mains.after` both ways; `firmware_update`
  with and without `reset`; `factory_reset`; `connectivity_change`;
- Wake-on-LAN: WL2's parser (valid, embedded in a longer datagram, SecureOn
  tail, another MAC, too short, upper- and lower-case MAC input); WL3's table
  for every state with `wol_armed` true and false; ST3's re-arm with
  `wol.rearm_at_network_up` both ways; `wol.from_off` both ways;
- PJLink lines: every row of §2.4 with exact bytes; the class digit ignored
  for dispatch; `reply_class` both ways; `RCNC 45`; `RCNC 9`; PJ14's list;
  PJ15 both ways; `command_case` and `header` both ways; `INPT ?` for LiveTV,
  another source, home, settings, app; AV4 including drift after a remote
  change; the password: seed form, a digest from `TEST-PASSWORD-NOT-REAL`
  computed in the test with `hashlib`, upper-case digest accepted, wrong and
  short digests, `seed_case`;
- `fixed`: ERR1, ERR2, `CLSS` 2, `POWR ?` 1, 2, 3, kept sessions;
- 4660 chunks: every row of §3.2; `P200` and `P201` win over `volume_set`;
  two frames in one chunk and half a frame under `strict` and `prefix`;
  out-of-range under `nak` and `clamp`; `power_off`'s ACK before its effect;
  `key202` values; queries with null frames unanswered; a stand-in query
  answered with its template;
- UDP: PU2 with each switch; PU3; nothing in standby or with PJLink off;
- notifications: PU5 for boot, resume (both values of `notify.at_resume`),
  link-up, a source change by each channel and the remote, the return to
  LiveTV, the same source; none without an address; never `%2POWR=0`;
- AV1 to AV8 and the remote-key table of §1.6; `state()`'s keys.

**`test_fakepj_net.py`** (F2): each port mode seen by a real client (`serve`:
greeting; `backlog`: connect succeeds, nothing arrives; `refused`:
`ConnectionRefusedError`; `silent`: a connect timeout); every transition
between modes, including the RST to connections waiting when `silent` ends;
the start-up self-test and its fallback.

**`test_fakepj_pjlink.py`** (F2, real sockets): the greeting's exact bytes at
once; one line, one reply, FIN; a second line after the reply: no reply and
an RST or end of file; two lines in one write: one reply, FIN; a line split
over two writes: answered; LF and CR LF ends; an idle client blocks the next
(ordering, not durations); the holder leaving without a line, the next client
served, the leaked socket logged; unknown command closed with no bytes; the
password path (good, bad, timeout scaled down); PJLink switched off and on;
`fixed` sessions and their idle close; a port change by `address`.

**`test_fakepj_k01.py`** (F2): three commands on one kept connection, three
ACKs; two frames in one `sendall`: nothing, nothing executed, logged
`unmatched`; one frame in two writes 50 ms apart: nothing; two connections
served at once; `volume_set`, steps, NAK; standby and boot port modes; 4660
serving while the PJLink holder is on.

**`test_fakepj_udp.py`** (F2): search replies with each switch; notifications
to a test socket at boot, resume, link-up and source changes; `udp_drop`.

**`test_fakepj_wol.py`** (F2): a magic packet to the listener from standby
starts the resume; another MAC ignored; the menu off with and without the
re-arm; several ports; a burst starts one boot.

**`test_fakepj_faults.py`** (F2): every kind of §5, with `count`, `match`,
`server`, clearing, and the `fault` mark on the entries it altered.

**`test_fakepj_control.py`** (F3): the token, a wrong `Host`, a missing token
(403); every route of §6.2; `wait` bounded; `count` and `actions` filters;
`server.json` mode 0600 and its removal on stop; two fakes with separate
state directories at once.

**`test_fakepj_cli.py`** (F3): each subcommand through `python3 -I
tools/fakepj.py` against a fake on free ports; exit codes.

**`test_fakepj_bridge.py`** (F3): connect, send, poll, close against a fake;
the `refused`, `silent` (no event), `reset` and `closed` outcomes; UDP send,
broadcast routing and listen; `from_host` translation; a non-loopback target
refused; the scaled `now_ms`.

**`test_fakepj_scenarios.py`** (F4): every scenario against the model and
against the servers. **`projector_scenarios_spec.lua`** (F4): every scenario
against the Lua fake.

**`fake_projector_spec.lua`** (F5): the hook (record-only without a
transport; delivery, ordering against timers, `SendWOL`'s packet bytes,
`CreateServer` UDP with one listener per port) and a sample of each rule
group through the Lua fake.

**`test_fakepj_conformance.py`** (F6): two fakes of the same profile give no
difference; `fixed` against `ltv3500pro` gives exactly the expected ones;
seeding; the allow-list refuses every line outside it before a socket opens
(the test replaces the socket module and asserts it was never called); a
loopback host refused for `--target real`; redaction keeps the MAC's case;
the budget stops new probes.

**`tests/e2e/bridge_selftest.lua`** with **`tools/e2e_projector.sh`** (F3): §7.6's
self-test, passing on the VM.

### 9.4 Done

- `tools/check.sh` passes (lint, Lua tests, Python tests, links), with the
  new tests in `lua-test` and `python-test`.
- `tools/e2e_projector.sh` passes on the VM.
- Every rule id of this document appears in at least one scenario; every
  switch of §1.7 with two or more values is tested at each value; every fault
  of §5 has a test.
- No test binds an address other than 127.0.0.1, and no file holds anything
  but the placeholders.
- After the first conformance run and hardware session, §8.5 has been
  applied.
