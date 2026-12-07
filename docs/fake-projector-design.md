# A fake LTV-3500 Pro: testing the projector driver without the projector

> **Contract of 2026-12-02, revised on 2026-12-03 to describe the fake as
> built.** The fake is merged (#8, #9, #12), and version 1 of the driver is
> tested against it. This text describes `tools/fakepj.py`, `tools/fakepj/`
> and the Lua side as they are; a change to any of them, or to this text,
> goes through the coordinator. It is also the normative list of what the
> fake does: every behaviour has a rule id (`PW3`, `PJ10`, `K4`, …) that
> tests and scenarios cite, and `tools/tests/test_fakepj_scenarios.py` parses
> those ids and the switch table of §1.7 from this file.
>
> **Amended 2026-12-03 (V63, agent P12 for the Lua side, P13 for the Python
> side; `v1-design.md` §11.1, `address-follow-design.md` §12.7,
> `power-timing-design.md` §10.8, `av-compliance-review.md` §5.5).** New
> switches, two profiles, the `address` event with a link bounce and the
> network-up it causes, several projectors on one network, a dual-homed unit,
> forged datagrams, the audio switches, the fake runtime's address, ARP,
> UDP-port and message switches, new scenario facets, and G9 retired. The
> names below are the contract between the two twins: a spelling is never
> changed on one side. What is **Lua-only** says so (ARP and the runtime's
> Director behaviour: loopback cannot show them, §1.9). New rules:
> PW13, AV9, ID4, PU7, PU8, PJ18.
>
> **Second pass, 2026-12-03 (the reviewer's findings on the Lua side).**
> `fake.restart` hands an attached transport to the new runtime (the optional
> `t:rebind`), keeps the messages `fake.delay` still owes, lets a gap pass for
> the other runtimes and empties the ARP table after a power loss; a
> string-valued runtime switch raises on a spelling it does not know; a write
> or an edit in the gap of a `false_then_true` callback stands; a `memory_only`
> write into a binding that held no address reverts to none; SC-AD-009's range
> starts at 300 ms (§7.5 has each).
>
> **Settled 2026-12-03 (the settling PR, issue #30; the hardware session of that
> day, §8.5).** The defaults of the fixture follow what the session measured, in
> both twins through the shared scenarios: the power key (the remote's, 4660's
> Power_Off) first raises a confirmation dialog with a 20 s countdown, `INPT ?`
> reads `ERR3` under it, and an OK (`k01sU004`) ends it at once (new rules PW14
> and PW15, switches `power_off.dialog` and `power_off.ok_keys`, the foreground
> `dialog`, the actions `power:dialog_ok` and `power:dialog_timeout`); `POWR 0`
> raises none; a standby is about 5 s of refused ports and then nothing, ARP
> included; a wake shows the card at 18 s, the PJLink service's notifications at
> 25.6 s, the picture at 31 s, PJLink at 42 s and 4660 16 s later (timing keys
> `notify_s` and `k01_after_s`, PW6; the 16 s is ASSUMED, one answer of nine
> wakes, and the profile `k01_late` and SC-MS-006 and SC-MS-007 are the late
> worlds), and a wake works from `POWR 0`'s off
> (`wol.from_off` true); a wake from standby sends `%2POWR=1` as well as
> `%2LKUP=` (`notify.powr_at_resume`); `IRES` reads `null` with no signal. The
> scenarios that only use a power change as a set-up moved to the new profile
> `round_timing` (§1.8, §8.5 says which and why). The Lua side is
> `tests/helpers/fake_projector.lua`, the Python side `tools/fakepj/model.py` and
> `profiles.py`.
>
> **Amended 2026-12-06 ([`follow-enable-design.md`](follow-enable-design.md) §6.2
> G-17, #77).** From 2.0 beta 6 the house device follows its projector by itself:
> a datagram that carries the projector's MAC from another address is a move to
> it (trigger T1). A live fake that announced the house projector's MAC would be a
> forged move. §7.2 gains the rule: **a live fake never carries the house
> projector's MAC** while a build with following on is installed on the
> controller. Nothing in the fake changes; the rule binds whoever starts it.

The projector serves the house while the driver is written, and most of the
time no packet may reach it. So the project has **a fake LTV-3500 Pro on the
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

The firmware re-read of the same night (`08`, which answered §8.4's R1 to R3)
settled most of what the first version of this text had to assume. Its values
are the `ltv3500pro` profile's, and this text now gives them; the `fixed`
profile keeps the specification's behaviour (§2.5).

The fake is test tooling. It ships in no package, and the Control4 AV
guidelines (`CLAUDE.md`) do not apply to it: what Director does is the fake
runtime's business (`tests/helpers/fake_c4.lua`), never this fake's.

## 0. The main choices

1. **One model, written twice, held together by data.** A pure Python state
   machine (`tools/fakepj/model.py`) and a Lua fake for busted
   (`tests/helpers/fake_projector.lua`) implement the same rules, read the same
   profiles and 4660 table (`tests/fixtures/fake_projector.json`) and pass the
   same 242 scenarios (`tests/fixtures/projector_scenarios.json`).
2. **Faithful by construction where the kernel can do it.** The Python PJLink
   server is really one thread with a real listen backlog; the 4660 server
   really matches each `recv` of up to 100 bytes; the line reader really reads
   ahead. Queueing, coalesced segments and the FIN-or-RST at close then come
   from Linux, not from code that imitates them.
3. **Four port modes** per server: `serve`, `backlog` (connects complete,
   nothing is served), `refused`, `silent` (connects time out). `silent` needs
   no privilege: a listener whose accept queue is kept full makes Linux drop
   new SYNs (§7.1).
4. **Everything the firmware does not say is a profile switch** with a stated
   default and the check that settles it (§1.7, §8.5). Where `08` read the
   firmware, the default is the firmware's and the mark is FW.
5. **No invented commands.** The firmware has 4660 status-query handlers but
   no frame reaches any of them (`08` R1.1), so the table carries the queries
   with `frame: null` and nothing answers them (§3.4). Tests of a query path
   use stand-in frames set by the run and named as such.
6. **Control** through HTTP on 127.0.0.1 with a token (port 8095 by default,
   any free port in tests), a CLI over it, and a log of every connection, line,
   chunk, datagram and executed action with timestamps and connection ids, so
   a test can assert "exactly one shutdown was received". An action is logged
   when it runs, its reply separately when it is sent (§6.4).
7. **Parallel by default:** every test binds 127.0.0.1 on ports the system
   picks; many fakes run at once, each with its own state directory. Every
   wait of a server runs on the fake clock, so `--time-scale` and `advance`
   shorten all of them.
8. **Lua to real TCP through an HTTP socket bridge** inside the fake's control
   server, called with `curl` through `io.popen` as the Hue project's
   `tests/helpers/real_url.lua` does (§7.6). No socket rock.
9. **Conformance is read-only by construction:** a closed allow-list refuses
   every line that could change the projector before a socket opens (§8).
10. **Nothing leaves loopback** unless `serve --live` is given, and nothing of
    the fake binds the wildcard address except the two live listeners that
    must hear broadcasts (§7.1).

## Marks and sources

Every modelled behaviour carries one mark:

| Mark | Meaning |
| --- | --- |
| **UNIT** | Seen on the owner's unit (`00`'s WIRE, and `CLAUDE.md` "Environment") |
| **FW** | Read in AWOL's public firmware, build 20250506, the build the unit runs (`00`'s CODE, `04`'s and `08`'s VERIFIED) |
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
| `08 Rn.m` | [`research/08-firmware-reread.md`](research/08-firmware-reread.md), the firmware re-read (R1 the 4660 queries and rows, R2 PJLink's replies, R3 4660's edges and start-up) |
| `EC` | [`edge-cases-projector.md`](edge-cases-projector.md) (its cases A1, S5, T1 … and checks H1 to H20) |
| `V1` | [`v1-design.md`](v1-design.md), the driver's contract (§11: how its specs use the fake; §11.5: the hardware session) |
| `SC` | [`scaffold-design.md`](scaffold-design.md) §2 (ports and placeholders) |

Checks named below: **H1 to H20** are `EC` §9's hardware checks; **H21 to
H25**, **H30**, **H31**, **PTH1 to PTH3**, **AFH1**, **AFC1** and **K13 to K16**
are `V1` §11.5's; **C1 to C14** are this design's read-only conformance probes
(§8.2); **G1 to G8** the state-changing checks this design adds (§8.3; **G9 is
retired**: the volume path is the 4660 step, H30); **R1 to R3** the research
that needed no projector, done in `08` (§8.4). Three more keys name the 2026-12-03
contracts: `PT` (`power-timing-design.md`), `AF` (`address-follow-design.md`) and
`AR` (`av-compliance-review.md`).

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
| `source` | LiveTV's stored source: `hdmi1`, `hdmi2`, `hdmi3`, `av`; `other` (a source outside the four, which `INPT ?` answers with `0`) only through the control API | `hdmi1` | AV1 |
| `foreground` | `livetv`, `home` (the Android home screen), `settings`, `app`; `boot` while a boot has not reached `picture_s`; `dialog` while the power-off dialog is up | `livetv` | AV2, PW6, PW14 |
| `laser` | true (lit), false (blanked) | true | AV3 |
| `avmt_stored` | text: what `AVMT ?` answers | `pjlink.avmt_initial` | AV4 |
| `volume`, `muted` | 0 to `volume.max`; bool (the sound is muted: the key's mute or AVMT's) | 20, false | AV5, AV9 |
| `muted_key`, `muted_avmt` | bool each: the remote's and 4660's mute, and PJLink's `AVMT 2x`/`3x`; with `mute.shared` they are always equal to `muted` | false, false | AV9 |
| `host`, `hosts` | the projector's own address (what a connect or datagram must name to reach it); every address it answers at (a dual-homed unit has two), sorted. **New keys of `state()`** | the run's address (10.0.2.160) | PW13, ID4 |
| `picture_mode`, `sdr_mode`, `hdr_mode` | integers | 0, 0, 0 | AV6 |
| `signal` | per source: the timing text, or `""` for none | `hdmi1`: `3840 2160`, others `""` | AV7 |
| `settings` | `pjlink`, `password`, `wol`, `notify_ip`, `notify_port`, `name`, `default_source` | profile `settings` | §1.4 |
| `wol_armed` | bool: what decides a wake | `settings.wol`, or true when the 4660 app re-arms (`wol.rearm_at_network_up` and `k01.enabled`), as if the projector had booted before the run | ST3 |
| `identity` | `mac`, `inf1`, `inf2`, `info`, `clss`, `sver`, `rres`, `inst` | profile `identity` | §1.5 |
| `keys` | every Android key injected, in order, with its channel (`remote`, `pjlink`, `k01`) | [] | §1.6 |

`state()` (both fakes) returns these keys with `settings.password` replaced by
`settings.password_set` (bool), plus `profile`, `switches` and `clock_s` (and,
since 2026-12-03, `host`, `hosts`, `muted_key` and `muted_avmt`).
Scenarios and tests address them by dotted path (`settings.pjlink`,
`ports.k01`, `switches.wol.from_off`, `keys.0.key`).

The model also keeps what the PJLink service's process knows (§2.6): whether
its server died (PJ10), whether it has sent `%2POWR=1` and `%2LKUP=` yet, and
whether it registered its input listener. A cold boot starts a new process,
and so does a dead server's service re-created at the next network-up; a run
that starts `on` or in `standby` is a process that has already sent both
notifications.

### 1.2 Power states and the timeline

Port modes per state (what a client sees; `serve` and `backlog` complete the
TCP handshake, `refused` answers it with a reset, `silent` answers nothing):

| State, phase | TCP 4352 (PJLink) | TCP 4660 | UDP 4352 | Mark |
| --- | --- | --- | --- | --- |
| `on` | `serve`; `refused` when `settings.pjlink` is off or its server died | `serve` | answers (silent when the PJLink server does not run) | UNIT (both ports open on the unit), FW (the switch, 08 R3.4; 4660 always on, 04 §2.2) |
| booting, before `network_s` | `silent` | `silent` | silent | UNIT (C8, C10: nothing answers before the network is up) |
| booting, `network_s` to `listen_s` | `refused` | `refused` until 4660's own `listen_s` + `k01_after_s` | silent | ASSUMED for the refusal; the ping at `network_s` UNIT |
| booting, `listen_s` to `accept_s` | `backlog` | `backlog` between 4660's `listen_s` + `k01_after_s` and its `accept_s` + `k01_after_s` | silent | ASSUMED (the `boot_silent` window, §5) |
| booting, from `accept_s` | as `on` | as `on` from `accept_s` + `k01_after_s` | as `on` | UNIT for PJLink's first answer (C8, C10, C13); 4660's own start is ASSUMED at 58 s from one answer of nine wakes (the other eight showed 4660 nowhere in the 60 s window): `k01_late` and SC-MS-006 and SC-MS-007 hold the late worlds; FW that neither waits for anything (08 R3.4) |
| shutting down, before `ports_close_s` | as `on` | as `on` | as `on` | UNIT (the dialog's countdown is served, PW14) |
| shutting down, `ports_close_s` to `done_s` | `refused` | `refused` | silent | UNIT (C8, C9, C10: about 5 s refused, then nothing, ARP included) |
| `standby` | `standby.ports` (`silent`) | the same | silent | UNIT (C8, C9: silent from 5 s after the ports closed, for 3 minutes; no ping, no ARP, no port) |
| `off` | `off.ports` (`silent`) | the same | silent | UNIT (C10: the same) |
| `updating`, `mains_off` | `silent` | `silent` | silent | ASSUMED |

`08` R3.4 found that both servers start with no delay at the first boot
broadcast and bind every address before the network is up. The hardware
session of 2026-12-03 measured what a client sees (nine wakes, §8.5): the card
answers ping and ARP at `network_s` (18 s), the PJLink service's notifications
leave at `notify_s` (25.6 s), PJLink answers at `accept_s` (42 s) and 4660
`k01_after_s` (16 s, ASSUMED: see PW6) later, and nothing answers before. The separate
`network_s`, `notify_s`, `listen_s`, `accept_s` and `k01_after_s` offsets stay,
and in the default timing `listen_s` equals `accept_s`, so there is no
`backlog` window unless `boot_silent` asks for one.

Rules:

- **PW1 Start.** `start` = `on` (default), `standby` or `off`, with the
  profile's `start` values. A test shortcut, logged as such. ASSUMED.
- **PW2 The remote's standby.** In `on`, the remote's `power` key or 4660's
  `power_off` (Android key 26) starts `shutting_down` (`to_standby`), which
  ends in `standby`, after the confirmation dialog of PW14 while
  `power_off.dialog` is on. FW: key 26 is Android's power key, a short press,
  and this firmware configures a short press to put the device to sleep (08
  R1.4); the 4660 server runs only while the device is awake, so from the port
  it means standby. UNIT (C9, 2026-12-03): 4660's `power_off` raises the same
  dialog the remote's key does, the ports close 23 s after it and the unit is
  silent 5 s later; that the remote's own key does just the same is ASSUMED
  (same key code; C8 started from it and its off took the same 23 s).
- **PW3 Full shutdown.** In `on` (or `booting`), PJLink `POWR 0` sends its
  reply, then starts `shutting_down` (`to_off`), which ends in `off`, with **no
  dialog**. FW (04 §2.1, 08 R2.2: reply first, then the full Android
  shutdown); UNIT (C10, 2026-12-03): the ports close 0.3 s after the reply and
  the unit is silent 5 s later. The first boot after such an off once came up
  with a squashed picture (zoom Auto, the signal still read as 3840 by 2160,
  cured by selecting Auto again; a second one was normal): the fake does not
  model it.
- **PW4 Resume.** In `standby`, the remote's `power` key, or a magic packet
  that wakes (§4), starts `booting` (`resume`). DOC: Wake-on-LAN is the
  documented network power-on (01 §1.2); the resume itself ASSUMED (H7).
- **PW5 Cold boot.** In `off`, the remote's `power` key starts `booting`
  (`cold`); a magic packet does when `wol.from_off` is true (default true since
  2026-12-03: UNIT, C10 and C10b woke the unit from a `POWR 0` off, C8 and C9
  from the other two). A cold boot starts a new PJLink process (§1.1).
- **PW6 The boot timeline**, offsets from the start of the boot
  (`timing.resume` or `timing.cold`, the same numbers since 2026-12-03:
  UNIT, nine wakes of C8 to C13 from standby and from `POWR 0`'s off):
  - from the start of the boot until `picture_s` the foreground is `boot`, so
    a port that already serves answers `INPT ?` with ERR3 (ASSUMED: no TV app
    in front yet; at the default offsets the picture, at 31 s, comes before
    PJLink answers, at 42 s, so the first answer already reads the Default
    Source: UNIT, C13);
  - at `network_s` (18 s) the network is up: the card answers ping and ARP,
    the 4660 app re-arms Ethernet Wake-on-LAN (ST3; FW 08 R3.4) and a dead
    PJLink service is re-created (PJ10); the TCP ports refuse (ASSUMED);
  - at `notify_s` (25.6 s: UNIT, C12, 17 s before PJLink accepts) the PJLink
    service, when switched on, notifies (PU5: `%2POWR=1` once per process, at
    every resume while `notify.powr_at_resume`, `%2LKUP=` at every network-up; a
    resume counts as a network-up while `notify.at_resume` is true);
  - at `listen_s` PJLink listens (only when switched on), at `accept_s` it
    serves (42 s: UNIT, PJLink's first answer at 41.2 to 42.6 s); 4660 does the
    same `k01_after_s` later (16 s, so 58 s: **ASSUMED**, from one answer at 58 s
    among nine wakes, none inside the 60 s window of the other eight; FW says
    neither server waits, 08 R3.4, which the unit did not show). The honest
    reading is that 4660's start is late and not predictable, so no test may
    take it for the moment the unit is ready: the 58 s is the one world of the
    default, `k01_after_s` 58 (4660 at 100 s, SC-MS-006) and the profile
    `k01_late` (4660 at 132 s, after every window a driver waits in, 120 s,
    SC-MS-007) are the others, and `switches.k01.enabled` false is a unit with
    no 4660 app at all;
  - at `picture_s` (31 s: UNIT, the source picture at 30.1 to 32.6 s) the
    picture: LiveTV in front on the source `settings.default_source` names
    (`last`: the stored source; `home`: the home screen in front), after a
    resume as after a cold boot (AWOL calls it the power-on source; DOC 01 §2,
    "Default Source"; that a resume obeys it ASSUMED), laser lit
    (`av.laser_after_resume` for a resume). When that changes the stored source
    and the PJLink service has notified by then, it is a source change (AV8);
  - the boot ends, `power` = `on`, at the latest of `picture_s`, `accept_s` and
    (with a 4660 app) 4660's accept.
  Reference points the numbers replace: about 30 s to the HDMI picture
  (REPORTED, 04 §5); about 90 s on average until it is controllable over the
  network (DOC, 01 §3).
- **PW7 Transitions ignore power requests.** During `booting`,
  `shutting_down` (the dialog of PW14 included) and `updating`, the remote's
  `power` key and magic packets do nothing (ASSUMED; H7; UNIT for a wake burst
  while on, C7). A port that serves during a transition answers as
  in `on`: `POWR ?` still says 1 (FW).
- **PW8 Mains.** `mains_off` (any state): every port silent at once, open
  connections abandoned (§7.1), pending notifications dropped, magic packets
  ignored. `mains_on`: `off`, or `booting` (`cold`) when `mains.after` =
  `boot` (default `off`; ASSUMED; H10).
- **PW9 Firmware update** (event, `sver`, `reset` default true; needs `on`):
  `shutting_down` (`to_off`), then `updating` for `timing.update_s` (silent),
  then `booting` (`cold`) with the new `identity.sver`; with `reset`, the
  settings take their factory values (ST7) as the boot starts. REPORTED (EC
  F12); everything else ASSUMED.
- **PW10 Factory reset** (event; needs `on`): the settings take their factory
  values, then a `to_off` shutdown and a cold boot. DOC (01 §2: About,
  Restore); effects ASSUMED (EC S7).
- **PW11 Link drop** (event `connectivity_change`, `down_s` default 2): every
  port `silent` for `down_s`; established connections kept, notifications
  falling due meanwhile dropped (ASSUMED). At link up, while Android is up, it
  is a network-up of PW6: Wake-on-LAN re-armed, notifications per PU5. A
  running PJLink service is not restarted, so a held thread stays held
  (`pjlink.restart_on_connectivity` = `noop`, FW 08 R3.4; `restart` starts a
  second thread for the next client while the old one keeps its connection).
- **PW12 Direct jump.** The control API's `set power <state>` (`on`,
  `standby`, `off`, `mains_off`) changes `power` with no timeline and no
  notification, for test setup; logged as `control`.
- **PW13 Address change** (event `address`, args `host`, `down_s`, `notify`;
  2026-12-03, `AF` FW1, FW2, FW23, FW30, AFH1). The projector answers at
  `host` from now on and not at the old address: a connect or a datagram to the
  old address gets nothing (a `silent` connect). With **only `host`** the move
  is instant and silent: a test shortcut, as the event always was. With
  **`down_s` or `notify`** (a number of seconds, default 0; a boolean, default
  true) it is a change of IP address the way a DHCP renewal or a static address
  makes one: the link is down for `down_s` (every port `silent`, as PW11),
  connections open to the old address are abandoned (an RST at the next wake,
  PJ8), and at the new address the unit comes back as a network-up
  (PW6, PW11): Wake-on-LAN re-armed, a dead PJLink service created again, and
  the notifications of PU5 **from the new address**: `%2POWR=1` only the first
  time of the process (`notify.powr_once_per_process`) and `%2LKUP=<mac>`
  (`notify.lkup_each_network_up`). With **`udp.lkup_on_address_change` false**
  an IP change is no connectivity change at all: no network-up, no
  notification, no restart of the service; with `notify` false the move and
  the outage happen and nothing is sent. The event may repeat (a flapping
  address): every move is its own network-up. ASSUMED: whether an IP change
  with the link kept up sends `%2LKUP` (AFH1, C12b settles the switch's
  default).
- **PW14 The power-off dialog** (2026-12-03, #30; UNIT, C8, C9). In `on`, the
  power key of PW2 (the remote's, 4660's `power_off`, key 202 when `k01.key202`
  says so) with `power_off.dialog` true (the default) raises a confirmation
  dialog first: `shutting_down` (`to_standby`) starts with the foreground
  `dialog` while every port still serves. PJLink's `INPT ?` reads `ERR3` (the
  foreground is not LiveTV, AV2) and `IRES` answers its no-signal text (AV7).
  A countdown of `timing.to_standby.dialog_s` (20 s, UNIT) runs; when it ends
  (`phase.step` `dialog_end`, the action `power:dialog_timeout`) the shutdown goes
  on by itself: the ports close `ports_close_s` (3 s) later, 23 s after the key
  (UNIT), stay `refused` until `done_s` (8 s after the end of the dialog: the 5 s
  of refusal are UNIT), then the unit is in `standby` (silent, and the foreground
  is LiveTV again for the next boot). With `power_off.dialog` false (a firmware
  with no dialog, ASSUMED) there is none, and `ports_close_s` and `done_s` count
  from the key. The power key's action `power:standby_key` is logged when the
  dialog is raised. Nothing is notified at the off, a dialog included (UNIT,
  C12).
- **PW15 Confirming the dialog** (2026-12-03, #30; UNIT, C9). While the dialog
  is up, an OK ends the countdown: Android's `enter` (4660's `key_enter`,
  `k01sU004`: UNIT, Power_Off and the OK 1.5 s later on the same link were both
  acknowledged and the ports closed 5.6 s after the key) and, as
  `power_off.ok_keys` (`enter_center`, the default, or `enter`) says,
  `dpad_center` (the remote's `ok`, PJLink's `RCNC 4`; ASSUMED, nothing sent
  it). `phase.step` becomes `dialog_ok`, the action `power:dialog_ok` is logged,
  and the ports close `ok_ports_close_s` (4 s) after the OK, the unit being in
  `standby` `ok_done_s` (9 s) after it. The dialog is modal (ASSUMED: nothing
  was sent under it): any other key, the second power key included, a source
  set or pick and the foreground changes (the remote's `home`, `back`,
  `settings`, 4660's `B00A`) are recorded in `keys` and change nothing, while
  the keys the window manager takes (volume and mute) still act; a wake burst is
  `ignored: in a transition` and `POWR 0` replies and does nothing (PW7). An OK
  after the countdown ended, or with no dialog, is only the Enter key. Whether
  Back or any other action cancels the dialog is UNKNOWN and not modelled (no
  check is planned: the driver sends OK only).

### 1.3 Source, foreground and picture

- **AV1 Sources.** LiveTV keeps one source, `hdmi1`, `hdmi2`, `hdmi3` or
  `av`. PJLink `INPT 31`, `32`, `33`, `34` and 4660 `B014`, `B024`, `B034`,
  `B001` select them (FW: both apps pass source indexes 5, 6, 7, 2, 04 §2.1,
  08 R1.2; which physical port is which ASSUMED, H23). Under 08's reading
  (`pjlink.reply_class` = `firmware`, PJ15) any other `INPT` pair that passes
  the firmware's pattern check selects `hdmi1` (FW 08 R2.2).
- **AV2 Foreground.** `home`: PJLink `RCNC 8`, 4660 `B00A` ("Android", index
  −1, the home screen ASSUMED, 08 R1.2), the remote's `home`. `settings`:
  `RCNC 7`, 4660 `U008`, the remote's `settings`. `app`: only through the
  event `foreground` (an app the user opened). `back` (`RCNC 5`, 4660
  `U007`, the remote's `back`) brings LiveTV back from `home`, `settings` or
  `app` (ASSUMED). Selecting a source from any foreground brings LiveTV to the
  front on it (`input.from_android` = `switches`, ASSUMED; `ignored` leaves an
  Android screen in front; H15). The power-off dialog (PW14) is a screen
  of its own, the foreground `dialog`: `INPT ?` reads `ERR3` there, and it is modal
  (PW15). UNIT (C3, 2026-12-03): the Android home screen reads `ERR3`.
- **AV3 Laser.** `AVMT 11` and `31` blank it, `10` and `30` light it (FW 08
  R2.2, the pairing included). A source change keeps it as it is
  (`av.laser_after_source_change` = `keep`, ASSUMED; the specification lets a
  projector cancel a mute on a signal change, 03 §5; G4). A resume lights it
  (`av.laser_after_resume` = `on`, ASSUMED; H16); a cold boot lights it.
- **AV4 Stored AV mute.** `AVMT ?` answers the code of the last `AVMT` set the
  PJLink app received, as received (`10` stays `10`; it is never normalised
  to `30`), whatever the laser or the remote did since (FW 08 R2.3). The value
  lives in the app's database, which survives reboots (FW); a never-used
  database answers `11` (`pjlink.avmt_initial` = `11`, FW 08 R2.3), so a
  fresh unit says "blanked" while its picture is lit. A factory reset, an
  update with reset and another unit with factory settings start it again at
  `pjlink.avmt_initial` (ASSUMED). `fixed` starts at `30`. UNIT (C11,
  2026-12-03): the stored code still reads `11` after an off and a wake.
- **AV5 Audio.** `volume` 0 to `volume.max` (100: the music stream's 100
  steps, FW 08 R1.5), `muted`. PJLink `SVOL`: a line ending in `1` is one step
  up, any other line one step down, `?` included (FW 08 R2.2), and no reply
  (PJ16). `AVMT 21`/`31` mute, `20`/`30` unmute (FW). 4660 `P201`/`P200` are
  one step up/down (keys 24/25), `U009` toggles mute (key 164); 4660's
  absolute volume (`P` + three bytes) and `Q001`/`Q000` are empty stubs that
  change nothing and send nothing (FW 08 R1.2). The remote's `vol_up`,
  `vol_down`, `mute`. One step is `volume.step` (1; one index per key ASSUMED,
  08 R1.5); steps stop at the ends (ASSUMED). No channel reads the volume
  back (FW 08 R1.5).
- **AV6 Picture.** `picture_mode` (0 to 9), `sdr_mode` and `hdr_mode` are
  numbers only; which number is which preset is UNKNOWN (the 2022 menu lists
  six presets, DOC 01 §4). 4660's `M@` frames have no handler: they change
  nothing and send nothing (FW 08 R1.2), so `picture_mode` changes only
  through the control API (or the `nak` and `clamp` values of
  `k01.out_of_range`, §3.3). `k01s\###` sets `sdr_mode` and answers NAK even
  when it succeeded; `k01s]###` answers NAK and does nothing (FW 08 R1.2).
- **AV7 Signal.** `signal[source]` is the timing text `IRES ?` gives
  (`3840 2160` on `hdmi1` at start); `""` means no signal. Event `signal`
  (`source`, `timing`). With a signal the reply is `w h` (FW 08 R2.2);
  without one, or with another screen in front, the firmware answers the TV
  banner's video-information text: UNIT (C0, C4, 2026-12-03) the reply is
  `null` on a LiveTV screen with no signal, and the fake answers
  `pjlink.ires_unavailable` (`null`) there; with another screen in front the text
  is ASSUMED the same (PTH3, step C13b, reads the no-signal form once more:
  H19 is that step now, V44).
- **AV8** Every change of LiveTV's source, by any channel, the remote or a
  boot's power-on source, is a notification `%2INPT=3x` (PU5).
- **AV9 Mute states and the audio switches** (2026-12-03, `AR` §5.5; H30, H31
  settle them, all ASSUMED until then). Whether the 4660 mute key (`U009`, the
  remote's `mute`) and PJLink's `AVMT 21`/`20` are one state or two is unknown:
  **`mute.shared`** (default true: one, as AV5 first modelled it) or false: the
  key toggles `muted_key`, `AVMT 2x`/`3x` sets `muted_avmt`, and the sound is
  muted (`muted`) while either is, so `AVMT 20` leaves a key mute standing. Each
  change still logs `mute:on` or `mute:off` (the state that changed, with its
  channel). **`avmt10.unmutes`** (default false: `AVMT 10` leaves the mute
  alone): true makes `AVMT 10` also clear the AVMT mute (the shared one with
  `mute.shared`), logging `mute:off` only when there was a mute to clear.
  **`volume.reachable_while_muted`** (default true): false makes a volume step
  (the remote's keys, 4660's `P201`/`P200`, PJLink's `SVOL`) do nothing while the
  sound is muted, and a `control` entry says so. **`k01.ack_volume`** (default
  true): false leaves 4660's two volume-step frames unacknowledged (the step
  still happens; every other frame keeps its acknowledgement). Nothing reads
  the volume back (AV5).

### 1.4 Settings

- **ST1 `settings.pjlink`** (the menu's PJLink switch, DOC 01 §2; on in the
  house, UNIT). Off: no PJLink server, so TCP 4352 is `refused` while Android
  is up, UDP 4352 answers nothing and no notification is sent (FW 08 R3.4: the
  listening socket is closed and the server stops). A change takes effect at
  once (FW for off; on: the server starts, ASSUMED at once). Switched on at
  runtime, the server answers but sends no `%2INPT=` until the next cold boot,
  because the input listener is registered only when the service is created
  with the switch already on (`notify.inpt_needs_boot_after_enable` = true,
  FW 08 R2.4). Refused rather than silent: H13.
- **ST2 `settings.password`** (empty in the house, UNIT). Not empty: the
  next greeting asks for a digest (PJ10). Takes effect at the next connection
  (ASSUMED; H14).
- **ST3 `settings.wol` and `wol_armed`.** The menu's Wake-on-LAN switch (DOC
  01 §2; on in the house, UNIT). Changing it sets `wol_armed` to its value
  (FW 04 §5). At every network-up (PW6, PW11) the 4660 app sets `wol_armed`
  to true, whatever the menu says, when `wol.rearm_at_network_up` is true
  (default; FW 08 R3.4); with `k01.enabled` false there is no 4660 app and no
  re-arm. Which wins on the unit is UNKNOWN (H12).
- **ST4 `settings.notify_ip`** (the PJLink "remote IP"; the controller in the
  house, UNIT). Where notifications go, to UDP port 4352 (FW).
  `settings.notify_port` exists only so a test can listen unprivileged on
  loopback; the firmware's port is fixed. It is not an access list: nothing
  checks a client's address (FW 04 §2.1; UNIT 00). The fake's default is
  empty, so nothing is sent unless a test or `--notify` asks; with it empty
  the firmware sends nothing either (FW 08 R2.4).
- **ST5 `settings.name`** (About, Local Name, DOC 01 §2): what `NAME ?`
  answers; `AWOL` by default (FW 08 R2.2).
- **ST6 `settings.default_source`**: `last`, `home`, `av`, `hdmi1`,
  `hdmi2`, `hdmi3` (DOC 01 §2); default `last` (ASSUMED; H18 reads the
  house's).
- **ST7 Factory values** (profile `factory`), applied by `factory_reset`, by
  `firmware_update` with `reset` and by `replace_unit` with factory settings:
  PJLink off, no password, Wake-on-LAN off (and `wol_armed` with it until the
  next re-arm), no notification address, name `AWOL`, default source `last`,
  volume and picture mode at the profile's factory values, `AVMT ?` back at
  `pjlink.avmt_initial`. ASSUMED (`CLAUDE.md` scope: an update switches PJLink
  and Wake-on-LAN off again; EC S5).

### 1.5 Identity

- **ID1 MAC** `00:00:5e:00:53:01` (`SC` §2.2), the only interface modelled
  (Ethernet). The search reply and `%2LKUP=` render it with colons in
  `udp.mac_case` (upper case on this firmware, which also reports the wired
  MAC on Wi-Fi, FW 08 R2.4).
- **ID2 Strings** (profile `identity`): `inf1` `AWOL VISION`, `info`
  `Tri-Chroma Laser`, `clss` `CLASS2`, `inst` `31 32 33 34`, `rres`
  `3840 2160` (all FW 08 R2.2; `CLASS2` also UNIT); `inf2` `LTV-3500Pro`
  (UNIT: the model string read from the unit, `CLAUDE.md` "Environment"; FW:
  a product name stored on the unit, falling back to `LTV`); `sver`
  `V1.00.1A.20250506`. The firmware's `SVER` is
  `<incremental>.<yyyyMMdd>.<DLP hex>.<MCU hex>` (FW 08 R2.2), so the unit's
  answer has two more fields, UNKNOWN until C3; the fake keeps the shorter
  text until then. AWOL's PJLink sheet gives other maker, name and info
  strings (02); the firmware's are the defaults because the unit runs that
  build.
- **ID3 Another unit at the address** (event `replace_unit`: `mac`, default
  `00:00:5e:00:53:02`; any `identity.*`; `settings` = `factory` (default) or
  `same`). The new unit's process counts as booted (§1.1). EC A2, A3.
- **ID4 Several units, several addresses** (2026-12-03, `AF` DS4, DS6, DS11,
  DS18, DS21, FW13, FW20, FW25, MD1, MD8). Four constructs, none of them a
  switch: a **network** of several projectors (`fake_projector.network`, Lua;
  a fleet on the Python side, `§7.4`), each its own model, address, MAC and
  log, reached by the address a connect or datagram names, a broadcast
  reaching all of them and an address nobody holds staying `silent`; a
  **dual-homed** unit (one model, one wired MAC, two addresses: it answers
  TCP and UDP at both, reports the wired MAC in every search reply and
  `%2LKUP`, and a broadcast reaches both interfaces, so it answers twice,
  once from each address); the profiles **`other_brand`** (a standard Class 2
  projector: `fixed`'s PJLink with `CLSS ?` = `2`, other strings, no 4660 app,
  and a search reply after a seeded random 0 to 10 s, `udp.srch_delay_ms` =
  `[0, 10000]`: a number is one fixed delay, a pair is drawn per search from
  a generator that a seed fixes) and **`imitator`** (a host that passes for
  an LTV: the `ltv3500pro` strings and PJLink, its own MAC `…:53:02`, no 4660
  app); and the **ARP** each address gives the controller (Lua only: the MAC
  it learns from a connect; the wired one or the address's own, nothing
  while the unit is off, in standby, updating, at the mains off, with the
  link down or before a boot's `network_s`, and the answer goes on through a
  shutdown until it is done: UNIT, C8 to C10). The scenario file reaches the first of these through its
  `units` key and the steps `host`, `broadcast`, `unit` and `inject` (§7.7).

### 1.6 Remote keys and house events

Remote keys (`POST /key`): `power`, `up`, `down`, `left`, `right`, `ok`,
`back`, `menu`, `settings`, `home`, `input`, `vol_up`, `vol_down`, `mute`, and
`pick_hdmi1`, `pick_hdmi2`, `pick_hdmi3`, `pick_av` (a source chosen in the
source menu the `input` key opens, as one step).

| Key | `on` | `standby` | `off` | transitions, `mains_off` |
| --- | --- | --- | --- | --- |
| `power` | PW2, PW14 | PW4 | PW5 | nothing (PW7) |
| `ok` | recorded in `keys` only; PW15 while the dialog is up | nothing | nothing | nothing |
| `home`, `settings`, `back` | AV2 | nothing | nothing | nothing |
| `vol_up`, `vol_down`, `mute` | AV5 | nothing | nothing | nothing |
| `pick_*` | AV1, AV8 | nothing | nothing | nothing |
| the others | recorded in `keys` only | nothing | nothing | nothing |

While the power-off dialog is up (PW14) the remote's keys reach the unit as in `on`
and PW15 says what each does under it.

The keys' existence: REPORTED and DOC (04 §6, 01 §1.5); their effects
ASSUMED, except `power` (PW2).

Every Android key injected by any channel is appended to `keys` with its
channel, under Android's name for it: PJLink `RCNC 4` and the remote's `ok`
are `dpad_center`, 4660 `U004` is `enter` (FW: two different Android keys, 04
§2.1, §2.2). 4660's key 202 (`A000`, `A001`) is `key202`: a gamepad button no
part of the window manager handles, so it does nothing (`k01.key202` =
`none`, ASSUMED from 08 R1.3; G5); `standby` and `toggle` make it act as the
power key.

Events (`POST /event`): `mains_off`, `mains_on`, `firmware_update` (`sver`,
`reset`), `factory_reset`, `connectivity_change` (`down_s`), `signal`
(`source`, `timing`), `foreground` (`app`), `replace_unit` (ID3), `address`
(§6.2), `advance` (`s`: the fake clock jumps ahead, firing what falls due on
the way).

### 1.7 Profile switches

Every switch, its default in `ltv3500pro`, and what settles it. Values in
brackets are the alternatives. Rows starting `timing.` or `k01_queries.` are
those sections of the profile (§1.8); every other row is a key of the
profile's flat `switches` object. "08 R2" in the last column means the
firmware re-read settled the default (the fixture's `sources` records it);
a hardware check named after it confirms on the wire. The switches `08`
added are marked "new in 08".

| Switch | Default [others] | Mark | Settled by |
| --- | --- | --- | --- |
| `standby.ports` | `silent` [`refused`] | UNIT, measured 2026-12-03: about 5 s of refusal (the tail of the shutdown), then nothing, ARP included, for 3 minutes (08 R3.4 had assumed the sockets stay) | C8, C9 |
| `off.ports` | `silent` [`refused`] | UNIT, measured 2026-12-03: as standby | C10 |
| `wol.from_standby` | true [false] | UNIT, measured 2026-12-03 (DOC 01 §1.2): the wake works from the remote's off and from Power_Off | C8, C9 |
| `wol.from_off` | true [false] | UNIT, measured 2026-12-03: the wake works from `POWR 0`'s off (it was false, the pessimistic case, while UNKNOWN, 04 §5) | C10, C10b |
| `wol.rearm_at_network_up` | true [false] | FW (08 R3.4) | H12 |
| `mains.after` | `off` [`boot`] | ASSUMED | H10 |
| `timing.*` | §1.8 | UNIT for `timing.resume.*`, `timing.cold.*`, `timing.to_standby.*` and `timing.to_off.*`, measured 2026-12-03 (§8.5); ASSUMED for the rest | C8 to C10b, C12, C13 |
| `timing.key_inject_ms` | 50 | ASSUMED (FW: PJLink's injection is synchronous, 08 R2.2) | G1, G6 timings |
| `pjlink.sessions` | `one_line` [`kept`] | UNIT, FW | — (`fixed` uses `kept`) |
| `pjlink.session_idle_s` | null [30] | FW (no socket timeout, 08 R3.3) | — (`fixed` uses 30) |
| `pjlink.errors` | `silent` [`spec`] | UNIT, FW (only `RCNC 9` gets ERR2 and `INPT ?` ERR3) | 08 R2 |
| `pjlink.powr_query` | `always_1` [`state`] | UNIT, FW | 08 R2 |
| `pjlink.reply_class` | `firmware` [`research`, `echo`] | FW: 08 R2.2's class per command, parameter rules and order (PJ15, PJ16); `research` is this design's first reading, `echo` the specification's | 08 R2; C4, G3 confirm |
| `pjlink.command_case` | `exact` [`insensitive`] | FW | 08 R2; C9 |
| `pjlink.header` | `loose` [`strict`] | FW: text before the first `%` dropped, class and separator unchecked (PJ12); `strict` is the specification's; UNIT (C9, 2026-12-03): `%9NAME`, `NAME?` with no space and lines ending LF or CR LF are answered | 08 R2; C9 |
| `pjlink.undescribed_param` | `close` [`err2`] | FW, with 08 R2.2's per-command exceptions (PJ15) | 08 R2 |
| `pjlink.avmt_initial` | `11` [`30`] | FW: a fresh database (08 R2.3) | 08 R2; C6 |
| `pjlink.close_on_eof` | false [true] | FW (08 R2.1) | — |
| `pjlink.seed_case` | `lower` [`upper`] | FW (08 R2.1) | 08 R2; H14 |
| `pjlink.auth_timeout_s` | null [30] | FW: the 30 s timer starts only once a line arrived, so it never fires (08 R2.1) | 08 R2 |
| `pjlink.ires_unavailable` | `null` | UNIT, measured 2026-12-03 (C0, C4): the reply on a screen with no signal is `null`; with another screen in front ASSUMED the same (the firmware answers the banner's text, 08 R2.2) | PTH3 (C13b, required: it is H19, V44) reads it once more |
| `pjlink.restart_on_connectivity` | `noop` [`restart`] | FW (08 R3.4) | 08 R3; H11 |
| `pjlink.rcnc_terminator` | CR CR [CR] | FW, new in 08: an `RCNC` reply ends in two CRs (08 R2.2) | 08 R2; G1 |
| `pjlink.svol_reply` | `none` [`ok`] | FW, new in 08: `SVOL` never replies (08 R2.2) | 08 R2 |
| `pjlink.malformed_with_password` | `server_dies` [`erra`] | FW, new in 08: with a password set, a line with no `%` kills the PJLink thread (08 R2.1; PJ10); never sent to the unit | 08 R2 |
| `input.from_android` | `switches` [`ignored`] | ASSUMED | H15, G2 |
| `input.boot_stale_source` | false [true] | UNIT for false, measured 2026-12-03 (PJ18: at its first answer the unit already reads the Default Source, and every earliest set landed first time; `INPT ?` answering a stale code during a boot was never seen) | C8 to C10b, C13 |
| `udp.srch_reply_to` | `4352` [`source`] | FW (08 R2.4); the Python fake also takes `notify_port`, the notification port standing in for 4352 on loopback in tests | 08 R2; C12 |
| `udp.srch_delay_ms` | 0 | FW (08 R2.4); a number, or a `[lo, hi]` pair of milliseconds for `other_brand` (PU7: a seeded random delay per search, standard projectors' 0 to 10 s) | 08 R2 |
| `udp.lkup_on_address_change` | true [false] | ASSUMED, new 2026-12-03 (PW13: whether an IP change with the link kept up is a connectivity change that sends `%2LKUP=`, `AF` F12) | AFH1 (C12b) |
| `udp.srch_filtered` | false [true] | ASSUMED, new 2026-12-03 (PU7: a network that filters broadcasts, `AF` FM1) | AFC1 (B3) and the dealer's network |
| `udp.mac_case` | `upper` [`lower`] | FW (08 R2.4) | 08 R2; C12 |
| `udp.ackn_terminator` | none [CR] | FW, new in 08: the search reply has no terminator (08 R2.4) | 08 R2; C12 |
| `udp.notify_from` | `ephemeral` [`4352`] | FW: a new socket per notification (08 R2.4) | 08 R2; G7 |
| `notify.at_resume` | true [false] | UNIT, measured 2026-12-03: a wake from standby notifies, 25.6 s after it (08 R3.4 left it UNKNOWN) | C12 |
| `notify.powr_at_resume` | true [false] | UNIT, new 2026-12-03 (PU5, PW6): a wake from standby sends `%2POWR=1` as well as `%2LKUP=`, though the process sent POWR before (`notify.powr_once_per_process`, FW, holds for every other network-up) | C12 |
| `notify.lkup_each_network_up` | true [false] | FW, new in 08 (08 R2.4) | 08 R2; G7 |
| `notify.powr_once_per_process` | true [false] | FW, new in 08: `%2POWR=1` only the first time in a process's life (08 R2.4) | 08 R2; G7 |
| `notify.inpt_on_return` | true [false] | ASSUMED: the PJLink side forwards every broadcast; whether the TV app sends one is UNKNOWN (08 R2.4) | G7 |
| `notify.inpt_same_source` | false [true] | ASSUMED, as above | G7, G3, H15 |
| `notify.inpt_needs_boot_after_enable` | true [false] | FW, new in 08 (08 R2.4; ST1) | 08 R2 |
| `k01.enabled` | true [false] | FW (no switch, 04 §2.2) | — (`other_line` uses false) |
| `k01.wildcard` | `prefix` [`strict`] | FW: the 5 or 6 fixed bytes only (08 R3.1; K4) | 08 R3; G6 |
| `k01.out_of_range` | `ignore` [`nak`, `clamp`] | FW: the volume and `M@` rows are stubs whatever the value (08 R3.1; K6) | 08 R3 |
| `k01.query_ack` | `none` [`before`] | FW, moot: no query is reachable (08 R1.1) | 08 R1 |
| `k01.key202` | `none` [`standby`, `toggle`] | ASSUMED from FW: nothing handles key 202 (08 R1.3); the rows send no reply whatever the value | G5 |
| `k01.idle_timeout_s` | null | FW (08 R3.3); UNIT (H21, 2026-12-03): a connection kept idle for 5 minutes stays open, and an unmatched line on it changes nothing | 08 R3; H21 |
| `k01.accept_pause_ms` | 100 [0] | FW, new in 08: the accept loop sleeps 100 ms after each connection (08 R3.3; K2) | 08 R3; H21 |
| `k01.ack_before_effect` | true [false] | FW, new in 08: keys, volume steps, inputs and `power_off` ACK before their effect (08 R3.2; K6) | 08 R3 |
| `k01.ack_volume` | true [false] | FW for the table's ACK; UNIT (H30, 2026-12-03): each volume step is acknowledged `k01y` in 25 to 35 ms, and moves the unit's own volume by exactly one level | H30 (C5a) |
| `power_off.dialog` | true [false] | UNIT, new 2026-12-03 (PW14: the power key, the remote's or 4660's Power_Off, raises a confirmation dialog with a 20 s countdown first; `false` is a firmware with none, ASSUMED) | C8, C9 |
| `power_off.ok_keys` | `enter_center` [`enter`] | UNIT for `enter` (PW15: 4660's OK `k01sU004` confirms the dialog), ASSUMED for `dpad_center` (the remote's ok, `RCNC 4`) | C9; none planned for the center key (the driver sends `enter` only) |
| `mute.shared` | true [false] | ASSUMED, new 2026-12-03 (AV9: the 4660 mute key and `AVMT 21` are one state, or two) | H31 (C5b) |
| `avmt10.unmutes` | false [true] | ASSUMED, new 2026-12-03 (AV9: `AVMT 10` also clears a mute) | H31 (C5b) |
| `volume.reachable_while_muted` | true [false] | ASSUMED, new 2026-12-03 (AV9: a volume step while the sound is muted) | H30 (C5a) |
| `k01_queries.<name>.frame` | null, `"source": "R1"` | FW: no frame exists in build 20250506 (08 R1.1; §3.4) | 08 R1 |
| `k01_queries.<name>.reply` | `power`: `Now ON` + LF; others null | FW (08 R1.1): unreachable either way | 08 R1 |
| `av.laser_after_source_change` | `keep` [`on`] | UNIT, measured 2026-12-03: the blank survives a source change | G4 (C5) |
| `av.laser_after_resume` | `on` [`keep`] | ASSUMED | H16 |
| `volume.max`, `volume.step` | 100, 1 | FW for the range (08 R1.5); UNIT for one index a step (H30, 2026-12-03: 5 to 6, 5 up to 10, 5 down to 5) | 08 R1; H30 (C5a): G9 is retired, the volume path is the 4660 step |

### 1.8 Profiles and the fixture file

`tests/fixtures/fake_projector.json`, read by both fakes
(`tools/fakepj/profiles.py`, `tests/helpers/fake_projector.lua`), shaped so:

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
        "resume":     {"network_s": 18, "notify_s": 25.6, "listen_s": 42, "accept_s": 42, "k01_after_s": 16, "picture_s": 31},
        "cold":       {"network_s": 18, "notify_s": 25.6, "listen_s": 42, "accept_s": 42, "k01_after_s": 16, "picture_s": 31},
        "to_standby": {"dialog_s": 20, "ports_close_s": 3, "done_s": 8, "ok_ports_close_s": 4, "ok_done_s": 9},
        "to_off":     {"ports_close_s": 0.3, "done_s": 5.3},
        "update_s": 120, "reply_ms": 5, "key_inject_ms": 50
      },
      "switches": {"standby.ports": "silent", "...": "every switch of §1.7 at its default, flat dotted keys"},
      "k01_queries": {"power": {"frame": null, "reply": "Now ON\n", "source": "R1"},
                      "input": {"frame": null, "reply": null, "source": "R1"},
                      "...": "volume, mute, mac, name and temperature alike"},
      "sources": {"switches.pjlink.reply_class": "R2", "...": "every value a research round settled"}
    },
    "fixed":       {"base": "ltv3500pro", "set": {"switches.pjlink.sessions": "kept", "...": "§2.5"}},
    "round_timing": {"base": "ltv3500pro", "set": {"timing.resume.network_s": 3, "...": "the first design's round timeline",
                     "switches.power_off.dialog": false}},
    "k01_late":    {"base": "ltv3500pro", "set": {"timing.resume.k01_after_s": 90, "timing.cold.k01_after_s": 90}},
    "other_model": {"base": "ltv3500pro", "set": {"identity.inf2": "LTV-2500"}},
    "other_line":  {"base": "fixed", "set": {"identity.inf2": "Aetherion", "switches.k01.enabled": false}},
    "other_brand": {"base": "fixed", "set": {"identity.mac": "00:00:5e:00:53:02", "identity.inf1": "OTHERBRAND",
                    "identity.inf2": "OB-1000", "switches.k01.enabled": false, "switches.udp.srch_delay_ms": [0, 10000]}},
    "imitator":    {"base": "ltv3500pro", "set": {"identity.mac": "00:00:5e:00:53:02", "switches.k01.enabled": false}}
  },
  "k01_table": ["§3.2, one object a row"]
}
```

- The timing offsets (seconds from the start of a boot, or from the key that
  starts a standby): `network_s` the card is up (ping, ARP), `notify_s` the
  PJLink service notifies (PW6), `listen_s` and `accept_s` PJLink listens and
  serves, `k01_after_s` 4660 does the same that much later than PJLink,
  `picture_s` the picture; `dialog_s` the power-off dialog's countdown, then
  `ports_close_s` and `done_s` from its end (from the key with no dialog) and
  `ok_ports_close_s`, `ok_done_s` from an OK that ends it (PW14, PW15). Both
  loaders refuse a profile that lacks one of them and a `ports_close_s` after its
  `done_s`.
- The root profile is complete: every section and every key of each. `base`
  chains resolve first; then `set` applies dotted paths. `switches` is flat:
  in a path that starts with `switches.`, the rest is one key
  (`switches.wol.from_off` sets the key `wol.from_off`); every other section
  nests (`identity.inf2`, `k01_queries.power.frame`, `timing.cold.network_s`).
  Both loaders refuse an unknown key, a value of the wrong type, a switch
  value outside its list, an unknown base, a cycle, a fixture that is not
  version 1, and a non-null query frame in the file without `"source"` `R1`
  or `H1`. A run adds its own `set` on top (`--set`, `set=`, the model's
  `overrides`).
- `sources` marks the values a research round or a check settled (`R1`,
  `R2`, `R3`, `H<n>`, `C<n>`, `G<n>`); a `set` that changes a marked path
  drops its mark. A 4660 row may carry its own `source`.
- **Named profiles.** `ltv3500pro` (the default: the firmware as `08` read
  it); `fixed` (a hypothetical firmware that follows the specification for
  PJLink, SPEC, §2.5, so the driver's detection of the connection model is
  tested both ways); `other_model` (a sibling sharing the firmware image, FW
  04 §1.1: a different model string); `other_line` (another AWOL firmware
  line: `fixed`'s PJLink, no 4660; REPORTED 03 §9.1; for EC A4's refusal);
  `other_brand` (a standard PJLink Class 2 projector of another maker: `fixed`'s
  specification PJLink, `CLSS ?` = `2`, its own strings and MAC `…:53:02`, no
  4660 app, a search reply after a random 0 to 10 s; SPEC `03` §7.1, `AF` F14,
  DS8) and `imitator` (a host that passes for an LTV-3500 Pro with the MAC
  `…:53:02`, no 4660 app; `AF` DS21). ID4. The scenario file's `profile`
  takes every name. **`round_timing`** (2026-12-03, the settling PR) is
  `ltv3500pro` with the first version's round timeline (a resume in 5 s, a cold
  boot in 45 s, a standby in 2 s with no dialog, an off in 10 s, notifications at
  the network and 4660 with PJLink): the many scenarios that use a power change
  only as a set-up, and the rules of PW6 and PW7 that are about order rather
  than seconds, run on it and read as they always did; the measured numbers
  are `ltv3500pro`'s own, pinned by the scenarios `SC-DG-*` and `SC-MS-*`
  (§7.7), and the model tests of the timeline run on it too. **`k01_late`**
  (2026-12-03, the second pass of the settling PR) is `ltv3500pro` whose 4660
  comes up 90 s after PJLink, 132 s after the wake: PJLink is the only port for
  the whole of a driver's wake window, so a driver that waits for 4660 (to call
  the projector ready, to send the first input) never gets what it waits for.
  The default's 16 s is a single observation (PW6); a spec or an e2e script that
  needs the late world takes this profile (`--pj k01_late`), or sets
  `timing.resume.k01_after_s` itself.
- The factory settings are not a profile; they are what ST7 applies.

### 1.9 Not modelled

IR and the remote's own radio; HDMI-CEC; ADB on 5555 (the driver must not use
it, 04 §3); the 4660 app's other sockets (UDP 55954, a UDP sender, the
registration client, 04 §2.2, 08 R3.4); Wi-Fi, its MAC and WoWLAN (the house
is wired; EC A6 parks it); ping (loopback cannot show it); ARP in the Python
fake (loopback cannot show it; the bridge's routes stand in, §7.6), while the
Lua side models it: what the controller's ARP table learns for each address of
a unit, through the fake runtime (§7.5, ID4); the meaning of the picture presets; lamp or
laser hours (no command anywhere, 00). Of the 2026-12-03 session: whether Back or
any other action cancels the power-off dialog, and how long the dialog takes to
show (it is up at once); the AWOL boot video at 8.4 to 12.5 s; the squashed
picture once seen after `POWR 0`; the no-signal moment of a receiver switched
off, which lasted a few seconds (PTH3).

4660 rows the firmware acts on that the table leaves out, because the driver
never sends them: the inputs this model lacks (`B044`, `B004` and thirteen
more), the digit keys (`k01sT###`), the laser "power light" (`k01s_###`),
the sound mode (`k01s^###`), the information screen (`k01s[000`), the clock,
locks, OSD language, setup wizard and restore defaults (08 R1.2; the last
group is on the driver's never-send list, EC §7). The fake answers none of
them, where the firmware would act or reply.

PJLink details with no effect a client sees: the UDP socket closed and
re-opened after every datagram (08 R2.4); a server that fails to bind 4352 at
start and is never retried (08 R3.4, rare).

---

## 2. The PJLink server (TCP and UDP 4352)

### 2.1 Connection model

- **PJ1 One thread.** Per projector one server thread loops: accept a
  connection, send the greeting, read one line, parse it, execute it, reply,
  close, and only then accept the next. UNIT (one command per connection,
  00), FW (04 §2.1, 08 R2).
- **PJ2 Backlog.** The listening socket's backlog is 50; waiting clients
  complete the TCP handshake and wait, in arrival order, for their greeting.
  The value 50 is ASSUMED (Java's default); the waiting is UNIT (00: 9 to 30 s
  for a greeting while another client held the thread).
- **PJ3 No timeout.** A client that sends nothing holds the thread, and
  every other client waits, for as long as it stays connected, with or
  without a password (FW 08 R2.1: the authentication timer starts only once a
  line arrived). Only `fixed` (`pjlink.auth_timeout_s` = 30,
  `pjlink.session_idle_s` = 30) ends silent connections.
- **PJ4 End of file before a line.** The thread goes back to accept and does
  not close that socket (`pjlink.close_on_eof` = false; FW 08 R2.1). The fake
  keeps it open until it stops and logs `end how=leak`; past 256 leaked
  sockets it closes the oldest (housekeeping, ASSUMED, so a long `holder` run
  cannot exhaust descriptors).
- **PJ5 The line reader** is a buffered line reader (FW 08 R2.1): it reads up
  to 8192 bytes at a time until its buffer holds a line end (CR, LF or CR
  LF); the first line is the command; bytes after it in the buffer are
  dropped (logged `rx verdict=discarded`); an end of file after a partial line
  makes the partial line the command (ASSUMED, the reader's usual behaviour).
  A second line that arrived with the first is lost and the close is a FIN; a
  second line that arrives after the first was read is still unread when the
  socket closes, so Linux sends an RST. Which of the two a client sees for a
  line sent right after the reply depends on the kernel's timing, so **either
  end is correct** for a second line on a PJLink connection: the scenarios
  accept both (`end: ["fin", "rst"]`, §7.7), and the driver must treat both
  the same. C10 and C11 record what the unit does.
- **PJ6 After the reply** the socket is closed; a command that sends no reply
  (`SVOL`) closes it with nothing sent. With `pjlink.sessions` = `kept`
  (`fixed`) the thread keeps the buffer and reads the next line instead,
  until `pjlink.session_idle_s` passes with none, then closes.
- **PJ7 Time.** Each line costs `timing.reply_ms` plus what the command needs
  (PJ17); every delay, a fault's included, keeps the one thread busy, so later
  clients wait (PJ1). Delays are fake time, anchored to when the line was
  read, so a thread that gets there late still ends where it should (§7.3).
- **PJ8 Port modes** (§1.2). From `serve` to `refused`: the listener closes;
  the connection being served and those waiting get an RST (ASSUMED). From
  `serve` to `silent` while the projector is not on (standby, off, mains off,
  a boot before the network is up): they are abandoned (nothing more is read
  or written, no FIN) and get an RST when the port next leaves `silent`, or at
  stop (ASSUMED; §7.1). To `silent` while it is on (a link drop, PW11, or the
  `blackhole` fault) and to `backlog`: they are paused and go on when the port
  serves again. From `backlog` to `serve`: the waiting connections are served
  in order.

### 2.2 Greeting and password

- **PJ9** Without a password the greeting is `PJLINK 0 ` + CR, with the space
  before the CR, sent as soon as the connection is accepted. UNIT (00), FW
  (08 R2.1).
- **PJ10** With a password the greeting is `PJLINK 1 ` + 8 lower-case hex
  digits (a new seed per connection) + CR, with no space after the seed (FW
  08 R2.1; `pjlink.seed_case`). Under `pjlink.header` = `loose` (FW) the text
  before the first `%` of the line is the digest: it must equal the hex MD5
  of the seed followed by the password, compared ignoring case, and the line
  from its `%` is the command; under `strict` the digest is the first 32
  characters (DOC 03 §3.3.1). A mismatch: `PJLINK ERRA` + CR, then close (FW).
  **A line with no `%` at all while a password is set kills the PJLink server
  thread** (`pjlink.malformed_with_password` = `server_dies`, FW 08 R2.1): its
  socket is never closed (logged `end how=leak`), TCP 4352 is `refused` and
  UDP 4352 silent from then on, until the service is re-created at the next
  network-up or cold boot (ASSUMED: the app dies with the thread). With `erra`
  (`fixed`) such a line is a mismatch. This is a behaviour the driver and the
  conformance script must never trigger (§8.1), not a fault one sets. The log
  shows `digest ok` or `digest wrong`, never the password or the digest.
- **PJ11** The `fixed` profile authenticates as the specification says: on a
  mismatch `PJLINK ERRA`, then it waits for the client to close and closes
  itself after `pjlink.session_idle_s`; a session that authenticated keeps that
  for its later lines; no line within `pjlink.auth_timeout_s` (30 s) gets
  `PJLINK ERRA` and a close (SPEC 03 §3.3.1, §3.3.3).

### 2.3 Parsing a line

- **PJ12 Fixed positions.** Under `pjlink.header` = `loose` (FW 08 R2.1): the
  text before the first `%` is dropped (the digest, with a password), a line
  with no `%` is closed with no reply, the class character (position 1) and
  the separator (position 6) are not checked, and a line shorter than 7
  characters from its `%` is closed. Under `strict` (`fixed`): `%` and a digit
  at positions 0 and 1, at least 6 characters. Either way characters 2 to 5
  are the command and character 7 onward the parameter. The class character
  does not change which handler runs (FW 04 §2.1); it changes some reply
  prefixes (PJ16).
- **PJ13** Command letters are compared exactly with upper-case names
  (`pjlink.command_case` = `exact`, FW 08 R2.1): `%1name ?` is an unknown
  command.
- **PJ14 Unknown lines get no reply:** an unknown command, one the firmware
  does not implement (`LAMP`, `ERST`, `FREZ`, `FILT`, `INNM`, `SNUM`, `MVOL`,
  `RLMP`, `RFIL`, any other), or an unparseable line: nothing is sent and the
  socket is closed. Never `ERR1`. UNIT (00), FW (04 §2.1, 08 R2.1). In
  `fixed`: `%<class><CMD>=ERR1` (SPEC).
- **PJ15 Parameters.** With `pjlink.reply_class` = `firmware` (FW 08 R2.2) each
  command reads its line as the firmware does: `POWR` looks only at the line's
  last character (`?` a query, `1` on, `0` off, so `%1POWR 21` is on and
  `%1POWR 10` off); an `INPT` set is a line of exactly 9 characters whose pair
  passes the check (first character 1 to 6; second 1 to 9 with class `1`,
  else 1 to 9 or A to Z), and any passing pair other than 31 to 34 selects
  `hdmi1`; an `AVMT` set is exactly 9 characters, first 1 to 3, second 0 or 1;
  `SVOL` is up on a final `1` and down on anything else; `RCNC` takes
  character 7 only (a non-digit or no character 7 is closed); `NAME`, `INF1`,
  `INF2`, `INFO`, `CLSS`, `SVER`, `IRES`, `RRES` and `INST` ignore their
  parameter and answer. With `research` or `echo`, each command takes only
  the parameters §2.4 names, and the query commands only `?`. A line its
  rules do not take is "undescribed": closed with no reply
  (`pjlink.undescribed_param` = `close`), or ERR2 under `err2` or
  `pjlink.errors` = `spec`.

### 2.4 Commands and replies

- **PJ16 Reply form:** `%` + class + command + `=` + value + CR (FW 08 R2.2).
  The class with `pjlink.reply_class` = `firmware` (FW 08 R2.2):

  | Command | Reply class |
  | --- | --- |
  | `POWR`, `INPT` | `1` when the request's class is `1`, else `2` |
  | `AVMT`, `NAME`, `INF1`, `INF2`, `INFO`, `CLSS` | always `1` |
  | `SVER`, `IRES`, `RRES`, `RCNC` | always `2` |
  | `INST` | the request's character, echoed |
  | `SVOL` | no reply (`pjlink.svol_reply` = `none`) |

  `research` (this design's first reading: `1` for `POWR`, `2` for an `INPT`
  set and `RCNC`, the request's otherwise) and `echo` (always the request's,
  the specification) remain for tests. An `RCNC` reply ends in two CRs
  (`pjlink.rcnc_terminator`, FW 08 R2.2); every other reply in one.
- **PJ17 Order.** `POWR 0` replies, then shuts down (FW). Under `firmware`,
  `INPT` and `AVMT` sets reply before they act (FW 08 R2.2: `OK` is sent
  before the switch). `RCNC` injects its key and waits for the injection
  (`timing.key_inject_ms`, more under `ui_busy`), then replies (FW:
  synchronous injection, 08 R2.2). Every other command acts, then replies.
- **PJ18 `INPT ?` during a boot** (2026-12-03, `PT` §10.8, PTH2): while a boot has
  not reached `picture_s` (the foreground is `boot`) and the port already
  serves, `INPT ?` answers `ERR3` (PW6). With **`input.boot_stale_source`**
  (default false, ASSUMED: PTH2 decides) it answers the code of the stored
  source instead, from the first answer of the boot: the failure that would make
  an evidence rule declare the projector ready too early while sets are still
  lost (`input.from_android` = `ignored`, which drops a set while the foreground
  is not LiveTV, `boot` included). After `picture_s` it answers as always.

The commands in `ltv3500pro` (every reply ends in CR, `RCNC`'s in two;
"close" means close with nothing sent; `c` is the request's class character):

| Line | Reply | Effect | Mark |
| --- | --- | --- | --- |
| `%cPOWR ?` (any line ending in `?`) | `%1POWR=1` when c is `1`, else `%2POWR=1` | none | UNIT, FW (hard-coded) |
| `%cPOWR 1` (any line ending in `1`) | `%1POWR=OK` / `%2POWR=OK` | stores 1; nothing else | FW 08 R2.2 |
| `%cPOWR 0` (any line ending in `0`) | `%1POWR=OK` / `%2POWR=OK`, sent before the effect | PW3 | FW 08 R2.2 |
| `%cINPT ?` (ending in `?`) | LiveTV in front: `%1INPT=31` to `34` (`%2INPT=` when c is not `1`); LiveTV on another source: `0`; anything else in front: `ERR3` | none | FW |
| `%cINPT xy`, 9 characters, the pair passing PJ15's check | `%1INPT=OK` / `%2INPT=OK`, sent before the switch | AV1 (31 to 34; any other passing pair `hdmi1`), AV2, AV8 | FW 08 R2.2 |
| `%cAVMT ?` | `%1AVMT=<avmt_stored>` | none | FW 08 R2.2, R2.3 |
| `%cAVMT xy`, 9 characters, x 1 to 3, y 0 or 1 | `%1AVMT=OK`, sent before the action | AV3, AV5; stores xy (AV4) | FW 08 R2.2 |
| `%cSVOL …` | none, ever | a final `1` one step up, anything else one step down (AV5); then close | FW 08 R2.2 |
| `%cRCNC n`, n at character 7 is `0` to `8` | `%2RCNC=OK` + CR + CR, after the key | injects up, down, left, right, dpad_center, back, menu, settings, home; AV2 for 5, 7, 8 | FW 08 R2.2 |
| `%cRCNC 9` | `%2RCNC=ERR2` + CR + CR | none | FW 08 R2.2 |
| `%cRCNC` with a non-digit, or no character 7 | close | none | FW 08 R2.2 |
| `%cNAME …` (7 characters or more) | `%1NAME=<settings.name>` | none | FW 08 R2.2 |
| `%cINF1 …`, `INF2 …`, `INFO …`, `CLSS …` | `%1INF1=<identity.inf1>` and so on | none | FW 08 R2.2; `inf2` and `CLASS2` UNIT |
| `%cSVER …` | `%2SVER=<identity.sver>` | none | FW 08 R2.2 (the form, ID2) |
| `%cIRES …` | LiveTV in front with a signal: `%2IRES=<signal[source]>`; else `%2IRES=<pjlink.ires_unavailable>` (`null`) | none | UNIT (`3840 2160` with a picture, `null` with none: C0, C4, 2026-12-03; the other screens' text ASSUMED the same, AV7) |
| `%cRRES …` | `%2RRES=<identity.rres>` | none | FW 08 R2.2 |
| `%cINST …` | `%` + c + `INST=<identity.inst>`, c echoed whatever it is | none | FW 08 R2.2 |
| anything else, or a line PJ15 does not take | close | none | UNIT, FW (PJ14, PJ15) |

Only character 7 of an `RCNC` line counts: `%2RCNC 45` is the `dpad_center`
key (FW 08 R2.2).

### 2.5 The `fixed` profile

A hypothetical firmware whose PJLink follows the specification (SPEC), so the
driver's detection of the connection model and its error handling are tested
both ways. On top of `ltv3500pro` it sets: `pjlink.sessions` = `kept`,
`pjlink.session_idle_s` = 30, `pjlink.errors` = `spec` (ERR1 for unknown
commands, ERR2 for parameters, PJ14, PJ15; ERR3 where `ltv3500pro` has it),
`identity.clss` = `2`, `pjlink.powr_query` = `state` (1 when on; 3 while
booting and 2 while shutting down, whenever the port serves then),
`pjlink.reply_class` = `echo`, `pjlink.header` = `strict`,
`pjlink.avmt_initial` = `30`, `pjlink.auth_timeout_s` = 30,
`pjlink.rcnc_terminator` = one CR, `pjlink.svol_reply` = `ok`,
`pjlink.malformed_with_password` = `erra` (PJ11), and for UDP and the
notifications `udp.srch_reply_to` = `source`, `udp.mac_case` = `lower`,
`udp.ackn_terminator` = one CR, `notify.powr_once_per_process` = false and
`notify.inpt_needs_boot_after_enable` = false. Still one connection served at
a time (the specification allows that, 03 §3.6), still no server in standby,
still `POWR 0` = PW3, and the 4660 switches stay `ltv3500pro`'s.

### 2.6 UDP 4352: search and notifications

- **PU1** The UDP socket belongs to the PJLink service (FW 04 §2.1): it
  answers only while the PJLink server runs (`settings.pjlink` on, not dead)
  and the TCP port mode is `serve`. In a live run it binds the wildcard
  address, one of the fake's two wildcard binds, because a broadcast search
  reaches only such a socket (§7.1).
- **PU2 Search.** Any datagram that contains `%2SRCH` (FW 08 R2.4) gets
  `%2ACKN=<mac>` (UNIT 00: the reply carries the MAC) with no terminator
  (`udp.ackn_terminator`), the MAC in upper case with colons
  (`udp.mac_case`), sent from the server's own socket (source port 4352 on
  the unit) to the sender's address, port 4352 (`udp.srch_reply_to`), with no
  delay (all FW 08 R2.4). On loopback a test cannot bind every program's 4352,
  so the Python server's `search_reply_port` option (and the `notify_port`
  value) redirects a reply meant for port 4352 to a port the test holds. A
  search does not register its sender for notifications (FW: the destination
  is the setting only; the newer firmware line's registration, 03 §7.2, is not
  this one's).
- **PU3** Anything else that arrives is ignored (FW 08 R2.4).
- **PU4 Notifications** go to `settings.notify_ip`, port 4352
  (`settings.notify_port` in tests), each from a new socket on an ephemeral
  port (`udp.notify_from`, FW 08 R2.4). None when the address is empty or the
  PJLink server does not run (FW), and none while the link is down (PW11).
- **PU5 What is sent** (FW 08 R2.4, EC F6), each payload + CR:
  - at a network-up (PW6, PW11; a resume while `notify.at_resume` is true):
    `%2POWR=1` only at the first network-up of the process
    (`notify.powr_once_per_process`), then `%2LKUP=<mac>` at every one
    (`notify.lkup_each_network_up`). The firmware starts them in that order
    from separate threads, so the order on the wire is not guaranteed (FW);
    the fake sends them in that order;
  - `%2INPT=3x` for every input-change broadcast of the TV app, with no
    de-duplication on the PJLink side (FW): on every change of LiveTV's source
    (AV8); when LiveTV comes back to the front on the same source
    (`notify.inpt_on_return`, ASSUMED); and on re-selecting the source already
    shown (`notify.inpt_same_source` = false, ASSUMED); whether the TV app
    broadcasts in the last two cases is UNKNOWN (G7, H15). Only from a process
    that registered its input listener (ST1);
  - never `%2POWR=0` and never `%2ERST` (FW: not in the code).
- **PU6** The model queues notifications; the server sends them as they fall
  due, within a tick (§7.1). The `udp_drop` fault loses them.
- **PU7 Search delay and the filtered network** (2026-12-03, `AF` FM1, F14).
  `udp.srch_delay_ms` is a number of milliseconds (0 on this firmware) or a pair
  `[lo, hi]`, a delay drawn per search between the two from a seeded generator
  (`other_brand`'s standard 0 to 10 s). **`udp.srch_filtered`** (default false):
  a *broadcast* datagram to UDP 4352 (the subnet's broadcast or
  255.255.255.255) never arrives, as on a network that filters broadcasts
  (FM1); a unicast datagram to the unit's address arrives as before, and a
  magic packet (WL) is not affected. A filtered datagram leaves no trace in the
  log: the projector never saw it.
- **PU8 Forged datagrams** (2026-12-03, `AF` FW14, DS21; Lua
  `pj:inject_datagram(from_host, data [, from_port])`, Python control route
  `POST /inject`). A datagram from any host reaches the controller's UDP 4352
  as if that host had sent it (a forged `%2LKUP=` or `%2ACKN=`); the fake takes
  no part: it counts no notification, changes no state and logs one `control`
  entry, and nothing is delivered unless the runner or the runtime listens on
  4352.

---

## 3. The 4660 server

### 3.1 Connections and reads

- **K1** It runs while Android is up, with no menu switch (FW 04 §2.2, 08
  R3.4); its port follows §1.2. `k01.enabled` = false (only `other_line`)
  makes it `refused` while up and leaves Wake-on-LAN un-armed (ST3).
- **K2** One thread per connection; connections are kept; no greeting; no
  idle timeout (`k01.idle_timeout_s` = null); all FW 08 R3.3. After each
  accepted connection the accept loop pauses `k01.accept_pause_ms` (100 ms,
  fake time; FW 08 R3.3), so a burst is accepted about ten a second and the
  rest wait in the backlog. When the peer closes, the connection's thread
  returns without closing its socket (FW 08 R3.3); the fake keeps it until it
  stops (at most 256, the oldest closed first).
- **K3 One read, one chunk.** Each `recv` of at most 100 bytes is matched as
  a whole (FW 04 §2.2, 08 R3.1). The fake reads exactly so, whatever has
  arrived, so the client's writes and TCP's segments reach the matching
  unchanged: two frames in one segment are one chunk, a frame split across two
  segments is two.
- **K4 Matching**, in this order (FW 08 R3.1):
  1. a frame of kind `exact` equal to the chunk, its CR included (so
     `k01sU004` + CR + LF matches nothing);
  2. a frame of kind `digits3` (5 fixed bytes, 3 value bytes) whose 5 fixed
     bytes start a chunk of at least 5 bytes;
  3. a frame of kind `any2` (6 fixed bytes, 2 value bytes) whose 6 fixed
     bytes start a chunk of at least 6 bytes.

  With `k01.wildcard` = `prefix` (FW) steps 2 and 3 check nothing else: no
  length, digit or CR. The value bytes are parsed as a decimal integer, a sign
  accepted; anything else, or a chunk too short, is 0 (`digits3`) or −1
  (`any2`). So two `P201` frames in one chunk are the `volume_set` stub
  (nothing), and `k01s\` alone sets SDR picture mode 0 and answers NAK.
  `strict` (this design's first reading) also requires the chunk to be
  exactly 9 bytes ending in CR, and step 2 three digits.
- **K5 Unmatched:** nothing is sent; the connection stays open (FW).

### 3.2 The command table

`k01_table` in the fixture file, one object per row: `id`, `frame` (the bytes
as JSON text; `#` marks a value position of a `digits3` row, `*` of an `any2`
row), `match` (`exact`, `digits3`, `any2`), `action`, `ack`, `mark`, and
`source` (`R1` where `08` checked the row). In the JSON the backslash of
`sdr_mode`'s frame is escaped (`"k01s\\###\r"`). The frames are the
research's (FW 04 §2.2, 08 R1.2); the ids are our own names.

`action` is `key:<android name>` (inject that key with its effect: §1.6, AV2,
AV5, PW2, K8), `source:<source>` (AV1, AV2, AV8), `foreground:home` (AV2),
`volume:set`, `sdr_mode:set`, `hdr_mode:set` (a `digits3` row's value),
`picture_mode:set` (an `any2` row's value), or `none` (an empty stub or a
frame with no handler). `ack` is `after` (`k01y` after the action), `before`
(`k01y`, then the action), `none` (no reply) or `nak` (`k01n` after the
action, even on success).

| id | Frame (CR at the end) | Match | Action | Reply | Mark |
| --- | --- | --- | --- | --- | --- |
| `power_off` | `k01s` + 0x60 + `000` (``k01s`000``) | exact | key 26: PW2, PW14 | ACK, then the key (the dialog of PW14 follows) | FW 08 R1.2, R1.4; UNIT (C9) |
| `key202_a`, `key202_b` | `k01sA000`, `k01sA001` | exact | key 202 (K8) | none | FW 08 R1.2 |
| `input_hdmi1`, `_hdmi2`, `_hdmi3`, `_av` | `k01sB014`, `k01sB024`, `k01sB034`, `k01sB001` | exact | AV1, AV2, AV8 | ACK (before the switch, K6) | FW 08 R1.2 |
| `input_android` | `k01sB00A` | exact | foreground `home` (AV2) | ACK (before, K6) | FW 08 R1.2 |
| `key_up`, `_down`, `_left`, `_right`, `_enter` | `k01sU000` to `k01sU004` | exact | keys up, down, left, right, enter (`enter` confirms the power-off dialog, PW15) | ACK (before, K6) | FW 08 R1.2; UNIT for `enter` on the dialog (C9) |
| `key_input`, `key_menu` | `k01sU005`, `k01sU006` | exact | keys input, menu | ACK (before) | FW 08 R1.2 |
| `key_back` | `k01sU007` | exact | key back (AV2) | ACK (before) | FW 08 R1.2 |
| `key_settings` | `k01sU008` | exact | key settings (AV2) | ACK (before) | FW 08 R1.2 |
| `key_mute` | `k01sU009` | exact | key mute: toggles `muted` | ACK (before) | FW 08 R1.2 |
| `volume_down`, `volume_up` | `k01sP200`, `k01sP201` | exact (wins over `volume_set`) | one step (AV5) | ACK (before) | FW 08 R1.2 |
| `volume_set` | `k01sP###` | digits3 | `volume:set`; a stub under `k01.out_of_range` = `ignore` | none (`ignore`) | FW 08 R1.2 |
| `mute_on`, `mute_off` | `k01sQ001`, `k01sQ000` | exact | none (stubs) | none | FW 08 R1.2 |
| `picture_mode` | `k01sM@**` | any2 | `picture_mode:set`; a stub under `ignore` | none (`ignore`) | FW (no handler, 08 R1.2) |
| `sdr_mode` | `k01s\###` | digits3 | `sdr_mode` = the value | NAK, after the action | FW 08 R1.2 |
| `hdr_mode` | `k01s]###` | digits3 | none | NAK | FW 08 R1.2 |

The firmware's `M@00` to `M@09` are exact frames with no handler; the fixture
keeps one `any2` row on `k01sM@`, a stub under `ignore`, which a client
cannot tell apart (nothing changes and nothing is sent, whatever follows
`k01sM@`). Under `nak` and `clamp` the `volume_set` and `picture_mode` rows
take this design's first reading (K6) and ACK after the action.

### 3.3 Replies

- **K6 ACK and NAK.** `k01y` + CR is the ACK and `k01n` + CR the NAK, with no
  LF (FW 08 R1.2). A matched row runs its action and sends what its `ack`
  says. Rows that inject a key, select a source or bring the home screen in
  front ACK before their effect when `k01.ack_before_effect` is true (FW 08
  R3.2: key injection runs on its own thread, inputs are a broadcast); the
  thread then stays busy for the injection after the ACK. `power_off` always
  ACKs first, then injects key 26. With `ack_before_effect` false, key rows
  wait for the injection (`timing.key_inject_ms`) before the ACK. With
  `k01.out_of_range` = `ignore` (FW) the `volume_set` and `picture_mode` rows
  do nothing and send nothing, whatever the value; `nak` answers a value out of
  range (above `volume.max`, or a picture mode outside 0 to 9) with a NAK and
  changes nothing; `clamp` sets the nearest value and ACKs.
- **K7 Queries** would answer their text + LF, with no ACK before it
  (`k01.query_ack` = `none`, FW 08 R1.1), but no frame reaches any of them in
  this build (§3.4).
- **K8 Key 202** (`key202_a`, `key202_b`): the key is injected and no reply
  is sent (FW 08 R1.2). Its effect is `k01.key202` = `none` (ASSUMED from FW
  08 R1.3; G5); `standby` and `toggle` make it the power key (PW2).

### 3.4 Queries

The firmware has seven query handlers (power status, input, volume, mute,
MAC, device name, temperature), but a frame reaches a handler only through
the table in `/vendor/customer.prop`, and that table names none of them: no
byte sequence sent to port 4660 triggers a query in build 20250506 (FW 08
R1.1). Even if one did, only the power query would answer (`Now ON` + LF,
always). So the fixture's `k01_queries` lists the seven with `frame: null`
and `"source": "R1"`, nothing matches them and nothing answers them, and the
driver reads no state over 4660.

The reply templates take `{volume}`, `{muted}`, `{mac}`, `{name}`,
`{source}`, `{temperature}`; only `power` has one. A test of a query path
sets a stand-in through the run's overrides (`k01_queries.power.frame`),
says so in its name, and never in a scenario (the scenario test refuses such
a `set`). No shipped profile, scenario or fixture carries an invented frame;
the profile loader refuses a non-null query frame in the fixture file without
its source (`R1` or `H1`).

---

## 4. Wake-on-LAN

- **WL1 Listener.** UDP on each Wake-on-LAN port (default 8096; 9 and 7 need a
  privilege the VM's user does not have, §7.2): in a live run on the wildcard
  address, the other of the fake's two wildcard binds, because a magic packet
  is a broadcast and Linux delivers a datagram sent to 255.255.255.255 only to
  a socket bound to the wildcard address; in tests on 127.0.0.1. It runs in
  every state; in `mains_off` packets are ignored. It stands for the network
  card (03 §10.1; that the card listens in standby ASSUMED).
- **WL2 Recognition.** Anywhere in the datagram, six `FF` bytes followed by
  the MAC sixteen times; bytes after that (a SecureOn password) are ignored;
  the port does not matter (03 §10.1). Verdicts: `woke`, `ignored` (with the
  reason), `other_mac`, `not_magic`.
- **WL3 Effect**, checked in this order:

  | Condition | Effect | Mark |
  | --- | --- | --- |
  | `mains_off` | ignored: mains off | ASSUMED |
  | `wol_armed` false | ignored: not armed | FW (ST3) |
  | `on` | ignored: already on | ASSUMED (EC P7; H9) |
  | `booting`, `shutting_down`, `updating` | ignored: in a transition (PW7) | ASSUMED |
  | `standby` | `booting` (`resume`) when `wol.from_standby`, else ignored | DOC (01 §1.2); H7 |
  | `off` | `booting` (`cold`) when `wol.from_off` (default false), else ignored | UNKNOWN (04 §5); H7c |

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
`wol`; left out, every server the kind applies to), `count`, `match` (a
PJLink command such as `POWR`, or `POWR 0` with its parameter, or a 4660 row
id). A use is a connection for the connection faults (`holder`, `wedged`,
`greeting_delay`), a line or a chunk for the command faults (`reply_delay`,
`lose_reply`, `reset_mid_reply`), a boot for `boot_silent`, a datagram for
`udp_drop`, a packet for `wol_ignore`. The port faults (`hung`, `refuse`,
`blackhole`) last until cleared and refuse a count; `k01_close` acts once, when
it is added. `boot_hang`, `slow_boot` and `ui_busy` belong to the model
(`model_fault`): a boot fault defaults to the next boot, `ui_busy` counts
injections.

| Kind | Server | Parameters (default) | What happens | What the driver must survive |
| --- | --- | --- | --- | --- |
| `holder` | pjlink | `hold_s` 30, `gap_s` 0.1, `repeat` (null: until cleared), `ends_with` `close` (or a line to send) | A client inside the fake connects to its own PJLink port, reads the greeting, sends nothing for `hold_s`, closes (or sends `ends_with`), waits `gap_s`, and again. Its connections are logged with `holder: true`. The defaults are what the unit showed: 30.0 s holds, almost back to back (UNIT 00). | EC T1: greeting waits of 0 to 30 s, giving up without wedging, moving to 4660 |
| `wedged` | pjlink | — | A `holder` that never lets go: the thread is held until the fault clears or that connection ends (the projector restarted), which ends the fault. | EC T2 |
| `greeting_delay` | pjlink | `ms` 3000 | The greeting goes out `ms` after accept; the thread is busy meanwhile. | greeting limits |
| `reply_delay` | pjlink, k01 | `ms` 8000, `phase` `after_action` (or `before_action`) | The command runs on time and its reply waits `ms` (or the whole command waits); the late reply is sent if the socket still takes it. On PJLink the one thread is busy all along. | replies past the client's timeout; a written command may have run (EC §7) |
| `lose_reply` | pjlink, k01 | `then`: pjlink `fin` (or `rst`, `hold` with `hold_s` 30); k01 `keep` (or `fin`, `rst`) | The command runs; no reply; then the socket ends as `then` says. | EC T8 |
| `reset_mid_reply` | pjlink, k01 | `bytes` (half the reply) | The first `bytes` of the reply, then an RST. | partial lines |
| `boot_silent` | pjlink, k01 | `s` 10, `then` `serve` (or `reset`) | In the next boot the ports listen `s` before they serve; connections made meanwhile wait, then are served in order (or reset). | "the port is open but says nothing" |
| `boot_hang` | model | — | The next boot reaches `network_s` (notifications go out) and never `listen_s`: the ports refuse. | the wake window, Not Answering |
| `slow_boot` | model | `factor` 3 | The next boot's offsets times `factor`. | long boots |
| `hung` | pjlink, k01 | — | The port completes connects and serves nothing (`backlog` while on): Android hung (EC P12). | mute ports |
| `refuse` | pjlink, k01 | — | The port refuses while on, the setting unchanged. | |
| `blackhole` | pjlink, k01 | — | The port is `silent` while on (connections paused, PJ8). | |
| `ui_busy` | model | `ms` 2000 | Each key injection takes `ms` (PJ17, K6): late replies, a late next accept. | EC T3 |
| `k01_close` | k01 | — | The 4660 server closes every open connection now (FIN), as an app restart would. | reconnecting |
| `udp_drop` | udp | `what` `notify` (or `ackn`, `all`) | Datagrams the fake would send are dropped. | datagrams are hints |
| `wol_ignore` | wol | `count` 1 | The next magic packets for the MAC are ignored. | the burst |

The other cases the driver must survive are events, profiles or switches:
**settings reset as after a firmware update**: `firmware_update` (PW9) or
`factory_reset` (PW10); **a fixed firmware**: profile `fixed` (§2.5); **an
address change**: event `address` (§6.2); **a different model string**:
profile `other_model`, or `replace_unit` (ID3) for another unit at the same
address; **the PJLink server killed** by a line with no `%` while a password
is set: `pjlink.malformed_with_password` (PJ10), reached by sending such a
line, never by the driver.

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
(the Hue fake's rules, `tools/fakebox/control.py`). The token is never printed
or logged. `server.json` is removed when the fake stops (only if it is still
that process's).

### 6.2 HTTP API

`pj` may be left out when one projector runs. Errors: 400 `{"error": text}`;
404 for an unknown route; 413 for a body over 1 MiB.

| Request | Body or query | Answer |
| --- | --- | --- |
| `GET /projectors` | | `{"projectors": [{id, profile, mac, bind, ports, notify}]}` |
| `GET /state` | `pj`, `path` | `state()` (§1.1) plus `faults`, `silent_supported`; with `path`, `{path, value}` |
| `GET /log` | `pj`, `n` (50), `since` (a seq), `server`, `kind`, `conn` | `{"entries": [...]}`, oldest first (§6.4) |
| `GET /count` | `pj`, `kind`, `server`, `cmd`, `frame`, `action`, `since` | `{"count": n}` |
| `GET /actions` | `pj`, `since` | `{"actions": [{seq, t_ms, channel, conn, action}]}` |
| `POST /key` | `{pj, key, repeat}` (at most 100) | `{ok, state}` |
| `POST /event` | `{pj, name, args}` | `{ok, state}`; `address` with `args.host` moves the bridge's routes to that address (§7.6), with `args.ports` moves the listeners; `args.down_s` and `args.notify` make it PW13's change of IP address (link down, a network-up from the new address) |
| `POST /inject` | `{pj, from, data, from_port}` | `{ok}`: PU8's forged datagram, `data` text (`\r`-escaped as the scenario file does), delivered to the 4352 listener a client holds, as if from the host `from` (the bridge's label, never a real address) |
| `POST /set` | `{pj, path, value}` | `{ok}`; settings, AV fields, `power` (PW12), `identity.*`, `signal.*`, and the profile paths `switches.*`, `timing.*`, `k01_queries.*` |
| `POST /profile` | `{pj, name, set}` | `{ok, profile, switches}`: another profile, or switches patched, the state kept |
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
`serve` and `conform` talks to the running fake through `server.json`;
`--state-dir` may come before or after the command.

```
serve [--pj SPEC]... [--live] [--bind ADDRESS] [--control-port 8095] [--state-dir DIR]
      [--time-scale X] [--start on|standby|off] [--set SWITCH=VALUE]... [--notify HOST:PORT]
      [--wol-port N]... [--quiet]
    SPEC: PROFILE[,id=ID][,mac=MAC][,pjlink=PORT][,k01=PORT][,udp=PORT][,wol=PORT]
    Without --live everything binds 127.0.0.1: one ltv3500pro on 4352 (TCP), 4660, 4352 (UDP) and
    Wake-on-LAN 8096 unless SPEC gives ports (0: any free one). --wol-port gives the Wake-on-LAN
    ports of every projector whose SPEC has none.
state [--pj ID] [--path DOTTED]          key NAME [--pj ID] [--repeat N]
inject FROM DATA [--from-port N] [--pj ID]   (PU8: a forged datagram to the controller's 4352)
set PATH VALUE [--pj ID]                 event NAME [KEY=VALUE]... [--pj ID]
fault KIND [KEY=VALUE]... [--server S] [--count N] [--match M] [--pj ID]
fault clear [KIND] [--pj ID]             profile [NAME] [--set SWITCH=VALUE]... [--pj ID]
log [--pj ID] [-n 50] [--since SEQ] [--server S] [--kind K] [--json] [--follow]
count [--pj ID] [--kind K] [--server S] [--cmd C] [--frame F] [--action A] [--since SEQ]
wait PATH VALUE [--timeout 30] [--pj ID]   mark LABEL   projectors   stop
conform record|diff ...                  (§8; forwards to fakepj.conformance.main)
```

VALUE and KEY=VALUE values are JSON when they parse, else text. Exit 0 on
success, 1 on a refusal or an unreachable fake (the message says which), 2 on
usage.

### 6.4 The log

One entry per thing that happened, kept in memory (the last 20000) and, when
the run has a state directory, appended to `<state-dir>/log.jsonl`. One log
serves a whole process (every projector of a fleet):

| Field | Meaning |
| --- | --- |
| `seq` | monotonic per process, from 1 |
| `t_ms` | fake milliseconds since the run started (of the projector that logged it); `wall` the local time `HH:MM:SS.mmm` |
| `pj`, `server` | the projector's id; `pjlink`, `k01`, `udp`, `wol`, `model`, `control` |
| `conn` | `p<n>` (PJLink TCP, in accept order), `k<n>` (4660), `u<n>` (datagram), `w<n>` (magic packet); `holder: true` on the holder's |
| `peer` | `host:port` of the other end |
| `kind` | `mode` (a port mode change), `accept`, `greeting`, `rx`, `tx`, `exec`, `end`, `datagram_in`, `datagram_out`, `wol`, `transition`, `fault`, `control`, `mark` |
| `bytes` | the bytes, escaped (`\r`, `\n`, `\\`, `\xNN`); a password digest replaced by `<digest ok>` or `<digest wrong>` |
| `cmd`, `class` | PJLink: command and parameter (`POWR 0`) and the class character; 4660: the row id or null (also in `frame`, the field `GET /count`'s `frame` filter reads) |
| `verdict` | on `rx`: `ok`, `unknown`, `undescribed`, `unmatched`, `discarded`, `auth_failed`, `auth_timeout`, `server_died`; on `wol`: WL2's |
| `action`, `channel` | on `exec`: §6.5's vocabulary, and the channel that caused it (`pjlink`, `k01`, `wol`, `remote`, `control`, `model`) |
| `how` | on `end`: `fin`, `rst`, `leak`, `abandon`, `peer_fin`, `peer_rst` |
| `fault`, `note` | the fault that altered it; free text |

**The order rule** (#16): a line or chunk is logged as `rx` when it is read,
before any fault acts; what it did is logged as `exec` entries when it runs,
right after that `rx`, with the line's connection; its reply is logged as
`tx` when it is sent, or never. A held, lost or cut reply never delays the
`exec` entries, so a test can tell "received, executed, reply lost" from
"never received", and a count of actions does not depend on what happened to
the reply. The Lua fake logs so, and the Python servers are brought to the
same rule in #16.

### 6.5 Actions

What the model did, one string each, the same in both fakes:
`power:standby_key` (the power key came in, a dialog raised unless
`power_off.dialog` is off), `power:dialog_ok` (PW15), `power:dialog_timeout`
(PW14), `power:shutdown`, `power:store_1`, `power:resume`, `power:cold_boot`, `key:<android name>` (`up`, `down`, `left`, `right`,
`dpad_center`, `enter`, `back`, `menu`, `settings`, `home`, `input`, `mute`,
`vol_up`, `vol_down`, `key202`), `source:<source>`, `foreground:<value>`,
`laser:on`, `laser:off`, `avmt_store:<code>`, `mute:on`, `mute:off`,
`volume:<n>`, `picture_mode:<n>`, `sdr_mode:<n>`, `hdr_mode:<n>`,
`notify:<payload>` (the payload without its CR). "Exactly one power-off was
received" is `count(kind=rx, cmd="POWR 0") == 1`; "exactly one shutdown ran"
is `count(action="power:shutdown") == 1`.

---

## 7. Process model and parallelism

### 7.1 Inside the process

Per projector: the PJLink thread (PJ1), a PJLink UDP thread, a 4660 accept
thread plus one thread per connection, one thread per Wake-on-LAN port, the
holder's client thread when that fault is on, and a ticker. The ticker calls
`model.sync()`, applies the port modes, sends the notifications and search
replies that fell due and starts holder rounds; it wakes at the model's next
timeline step (`next_due`), at most every 10 ms, so a transition is applied
as it falls due even at a high time scale. One `threading.RLock` per
projector guards the model and its faults; no thread sleeps or does network
I/O while holding it. The model is pure: it says what to send and when; the
servers do the I/O.

**The fake clock.** Every wait of a server (a reply delay, a fault's hold,
the accept pause, a session's idle time) is a deadline in fake time, anchored
to the event it follows (the accept, the line read, the last bytes written),
and ends when the fake clock passes it, so `--time-scale` and the `advance`
event shorten every one of them. Each server thread says whether it is
waiting (and until when), acting or idle; an `advance` returns only once no
thread is acting or has a wait whose end has passed (`settle`), so what the
jump made due has been done when the caller looks.

Port modes (`tools/fakepj/net.py`):

- `serve`: a listening socket (backlog 50, `SO_REUSEADDR`), accept running.
- `backlog`: the same socket, accept paused.
- `refused`: the port held by a bound socket that does not listen, so SYNs get
  an RST and no other process takes the port. Going there from a listening
  socket closes it and binds the non-listening one at once; a failed bind is
  retried at the next tick and logged.
- `silent`: the listening socket's backlog set to 0 (`listen(0)` again) and
  its accept queue kept full, by the connections already waiting or else by
  one filler connection the port opens to itself, accept paused: Linux then
  drops new SYNs, and clients' connects time out, with no privilege and no
  firewall rule. **Nothing waits for the filler's handshake** (the race of
  #11): the mode is set on the ticker, which everything else waits on, so the
  ticker checks the filler at every round instead (a client that took the one
  place in the queue first fills it just as well, and a filler still
  connecting after 0.5 s is replaced). Leaving `silent`: `listen(50)`, accept
  the filler and close it (one still connecting is only aborted), and reset
  (`SO_LINGER` 0) the connections that were waiting when the projector was
  not on (they predate the wake, PJ8). At start the fake checks the technique
  once per process (a connect to a silent listener must time out within
  300 ms); where it does not, `silent` falls back to `refused`,
  `silent_supported` is false in `server.json` and `/state`, and the tests
  that need it skip with that reason.
- Abandoned connections (`silent` while not on, `mains_off`): kept, never
  written, reset at the next wake or at stop.
- UDP: while the port does not answer, datagrams are read, logged and dropped.

**The binding rule.** Nothing of the fake binds the wildcard address (`''` or
`0.0.0.0`) except the two live listeners that must hear broadcasts: UDP 4352
(PU1) and the Wake-on-LAN ports (WL1), because Linux delivers a datagram sent
to 255.255.255.255 only to a socket bound to the wildcard. Every other bind
goes through one check (`net.bind_address`), which refuses the wildcard
always and anything but 127.0.0.1 without `--live`. A sender binds the one
local address that routes to its peer (`net.source_address`, which asks the
routing table through a connected UDP socket and sends nothing), or nothing
at all. So a run without `--live` cannot accept or send on any interface but
loopback, and a live run listens on the one address it was given, except
where a broadcast makes the wildcard the only way to hear it.

### 7.2 Ports: tests and a live session

**Tests**: everything on 127.0.0.1, every port `0` (the system's pick), the
control port too, each fake with its own temporary state directory, so any
number run at once (`tools/parallel.py` runs one process per test file). The
tests assert that nothing binds another address.

**A live session** (with the room's go-ahead, never by a builder; `V1` §11.4):

```
tools/fakepj.py serve --live --bind 192.0.2.7 --notify 10.0.2.10:4352 --wol-port 8096
```

- TCP 4352 and 4660 and UDP 4352 are the real numbers (unprivileged), so a
  `--dev` driver on the controller reaches the fake by setting the device's
  address to 192.0.2.7 in Composer's Network tab: no hook needed for TCP. UDP
  4352 binds the wildcard so a broadcast `%2SRCH` arrives.
- Wake-on-LAN: `C4:SendWOL` sends to port 9 by default (`API 32/_22`), and
  ports 9 and 7 need a privilege the VM's user does not have. So the live run
  listens on 8096, and the dev build sends its packets there through its
  `WOL_PORTS` setting, changed with `tools/devctl.py set` in the dev build only
  (`V1` §11.4).
- Guards: `--live` is required for any address but 127.0.0.1; the fake sends
  only to `--notify` and to the senders of searches (a reply or notification
  to anything else without `--live` is dropped and logged); it refuses to
  start when 4352 or 4660 is taken; it prints every address it will send to.
- The real projector also answers searches and sends its notifications to the
  controller: the dev driver must tell them apart by sender, which is part of
  what the session tests.
- Afterwards: the dev driver has learned the fake's MAC. The session ends with
  Use Previous Projector (or the override cleared) and the address cleared,
  as the Hue project's ends with Forget Pairing, before the release build
  goes back (`V1` §11.4).
- **The house projector's MAC never goes live** (2026-12-06,
  [`follow-enable-design.md`](follow-enable-design.md) §6.2 G-17). While a
  build with following on (2.0 beta 6 or later) is installed on the
  controller, a live run never carries the house projector's real MAC: not in
  a `--pj` SPEC's `mac=`, not in a `replace_unit` event, not in the data of an
  `inject` (PU8). Each would reach the controller's UDP 4352 as the house
  projector announcing itself at the VM's address, a forged T1
  (`address-follow-design.md` §7.1, FW14). While the house projector is silent
  (in standby) such a datagram passes the gates and the three reads, so the
  house device writes the VM's address on its Network tab; the controller's ARP
  table then shows the VM's MAC, so the write is undone within `CONFIRM_MS`
  (AF7, AF12), and two such undos in a row stop its automatic following until
  it restarts (G-10). Only the documentation MACs (`00:00:5e:00:53:xx`, ID1)
  go live. The fake cannot enforce this, since the house projector's MAC lives
  only in `local/`: whoever starts a live run does. The probe listener never
  runs beside the live fake anyway (`tools/probes/README.md`, "The VM
  listener").

### 7.3 Time

All durations in profiles and faults are fake time. The model takes a clock:
`ManualClock` (moves only by `advance`; the model tests and the scenarios'
model runs use it) or `ScaledClock(scale)` (wall time times `--time-scale`,
plus whatever `advance` added; the servers use it). The Lua fake runs on the
fake runtime's clock once attached, else on its own (§7.5). Kernel timings
(SYN retransmissions, the `silent` technique) do not scale. A 45 s cold boot
at `--time-scale 20` takes 2.25 s.

### 7.4 Python tests: the in-process API

```python
from fakepj import server, wire
with server.start(profile="ltv3500pro", set={"switches.wol.from_off": True},
                  time_scale=20, start="on", notify=("127.0.0.1", port)) as pj:
    pj.ports                      # {"pjlink": 41234, "k01": 41235, "udp": 41236, "wol": [41237]}
    t = wire.pjlink_exchange("127.0.0.1", pj.ports["pjlink"], b"%1POWR ?\r")
    pj.key("power")
    pj.wait("power", "standby", timeout_s=5)
    assert pj.count(kind="rx", cmd="POWR 0") == 0
```

- **Model** (`tools/fakepj/model.py`, §9.1's API) with, beyond it:
  `p.profile` and `p.switches` (in force), `p.model_faults`,
  `p.load_profile(profile, overrides=None)` (another profile, the state kept),
  `set()` of a profile path, and actions that carry `.seq`, `.t_s` and
  `.channel`; history and actions share one sequence.
- **Server** (`tools/fakepj/server.py`): `start(profile="ltv3500pro",
  **options)` returns a started `ProjectorServer`, a context manager. Options:
  `set`, `pj_id`, `start`, `time_scale`, `notify` (host, port), `bind`, `live`,
  `ports` (`pjlink`, `k01`, `udp`; 0 each by default), `wol_ports` (`[0]`),
  `mac`, `log` (a shared `log.Log`), `state_dir`, `quiet`, `model_factory`,
  `clock`, `search_reply_port` (PU2). Methods: `.ports`, `.info()`,
  `.call(fn, channel="control")` (fn(model) under the lock, its actions logged,
  then the port modes and notifications applied), `.key(name, repeat=1)`,
  `.event(name, **args)`, `.set(path, value)`, `.get(path)`, `.state()`,
  `.wait(path, value, *, within=None, timeout_s=5)` (a `WaitTimeout`, a
  `TimeoutError` with `.value` and `.waited_s`, when it does not come),
  `.fault(kind, server=None, count=None, match=None, **params)`,
  `.clear_faults(kind=None)` (also `.clear`), `.set_profile(name=None,
  set=None)`, `.reset()`, `.move(ports)`, `.set_notify(target)`,
  `.count(**filters)`, `.entries(**filters)`, `.actions(since=None)`,
  `.mark(label)`, `.inject(from_host, data, from_port=None)` (PU8's forged
  datagram), `.t_ms()`, `.applied_ports()` (what each TCP port shows now,
  after faults and the silent fallback), `.control(**options)` (the HTTP
  control on a free port, stopped with the server). `Fleet([...])` runs several
  projectors with one log, from servers or dicts of their options.
- **Clients** (`tools/fakepj/wire.py`), what every test, the scenario runner
  and the conformance script use; they send exactly what they are given, one
  write per call, `TCP_NODELAY` on: `pjlink_exchange(host, port, line, *,
  password=None, digest=None, then_send=None, same_write=False,
  connect_timeout=1, greeting_timeout=2, reply_timeout=2, probe=None)` returns
  a transcript (§8.1's fields plus `replies`, the reply cut after each CR, and
  `seed`); `K01Conn(host, port, *, timeout=1, bind_host=None)` with
  `.write(data)`, `.read(timeout=1, until=None)` (None when nothing came, `b""`
  at the end, `.end` then `fin` or `rst`), `.close(rst=False)`;
  `udp_exchange(host, port, data, timeout=1, bind_port=0, *, bind_host=None,
  count=None)`; `magic_packet(mac)`, `send_magic(host, port, mac, *,
  bind_host=None)`; `digest(seed, password)`. No client binds the wildcard: to
  a loopback host they bind 127.0.0.1; to another host the TCP clients and
  `send_magic` bind nothing and `udp_exchange` binds the address that routes
  there.
- Python tests use `unittest`, one file per area (§9.3), each running in a few
  seconds: short holds (`hold_s` 0.3), scaled clocks, `advance`.

### 7.5 Lua specs: the Lua fake and the transport hook

Busted specs never open a socket. They use the Lua fake,
`tests/helpers/fake_projector.lua`, plugged into the fake runtime through its
network hook in `tests/helpers/fake_c4.lua`. The driver's own specs use them
as `V1` §11.1 to §11.3 say.

**The hook.** `fake.set_net_transport(t)` (nil restores the record-only
behaviour: every call recorded in `c4.calls`, nothing connects, nothing
answers). With a transport set, the runtime's network calls go through it:
the `C4:CreateTCPClient()` object the driver uses (route C, `05 §3.1`; API
`14_lua_tcp_client/`: `Connect`, `OnConnect`, `OnError`, `OnDisconnect`,
`OnRead`, `ReadUntil`, `ReadUpTo`, `Write`, `Option`, `Close`), the dynamic
connection calls (`CreateNetworkConnection`, `NetPortOptions`, `NetConnect`,
`NetDisconnect`, `SendToNetwork`; API `32/_1, _25, _23, _24, _20`),
`C4:SendWOL` (the 102-byte packet to 255.255.255.255 on its port, default 9;
API `32/_22`), `C4:SendBroadcast` (API `32/_18`) and UDP `C4:CreateServer`,
`C4:DestroyServer` with `OnServerDataIn` (API `33/_2, _3, _5`). What Director
reports to the driver for each transport event is the fake runtime's model,
marked `[assumed]` there where no SDK file or hardware note shows it.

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
t:arp(host)                 -- optional: the MAC the controller's ARP table would learn for that address,
                            -- nil when nobody answers there (the Lua fake projector and network have it)
t:rebind(new_c4, old_c4)    -- optional: fake.restart ended the runtime old_c4 and started the same device as
                            -- new_c4 (the clock carries on from old_c4's, plus the gap): a transport that read
                            -- old_c4's clock reads new_c4's from now on, and runs through the gap; one attached
                            -- to another runtime does nothing (the Lua fake projector and network have it)
-- events: {at_ms, kind = "connected" | "refused" | "timeout" | "data" | "closed" | "reset" | "datagram",
--          id, data, port, from_host, from_port}
```

**The ordering rule.** Director calls back asynchronously: an `OnConnect`,
`OnRead`, ONLINE, OFFLINE or datagram that a call causes is delivered by the
next `c4.advance` (`advance(0)` included), never inside the call.
`c4.advance(ms)` steps through the runtime's timers, Director's own
deliveries and the transport's events in time order, and at one millisecond
**timers first, then Director's deliveries, then the transport's events** (the
pessimistic order: a deadline goes before the answer that meets it, `[assumed]`
in the runtime). `fake.net_deliver(ev)` delivers one event as `c4.advance`
would, for a harness that takes the events itself. A `silent` port produces
no event: the runtime's own connect timeout (`c4.net_connect_timeout_ms` for
the binding route) decides.

The hook's test helpers: `fake.net_transport()`, `fake.net_record()`
(everything handed to the network since the transport was set, `{op, args}`,
with or without a transport: an empty list means nothing was sent),
`fake.identify_network(env, binding, address[, mac])` (the dealer's Network
tab), `fake.set_device_mac(env, binding, mac)` (the ARP entry
`C4:GetDeviceMAC` reads), `c4.net_never_report` (true, or a function of host
and port: a connect gets no callback and never reaches the transport),
`c4.tcp_errors` (what `OnError` and `OnDisconnect` report), `c4.digests`,
`c4.controller_address`, `c4.net_connect_timeout_ms`.

**The runtime's additions of 2026-12-03** (`tests/helpers/fake_c4.lua`, agent
P12; `V1` §11.1; `AF` §12.7; Lua only, and per harness run: `fake.install_c4`
and `fake.load_driver` start a run with every one of them at its default, the
controller's UDP table empty). Each is a switch, with the Composer check that
settles it, or a helper; where the SDK says nothing the fake says `[assumed]`
in its comments.

| Name | What it is | Default |
| --- | --- | --- |
| `c4.binding_write` | what `C4:SetBindingAddress` does (K3b, K3c, K3d): `"sticks"`, `"memory_only"` (read back, but the project file keeps the old one, or none when the binding held none: `fake.restart` brings it back; `fake.network_page(env, binding)` is the project's), `"ignored"`, `fake.late(ms)` | `"sticks"` |
| `c4.binding_write_callback` | whether the driver's own write raises `OnNetworkBindingChanged` (K3a, K3b): `"never"`, `"once"`, `"false_then_true"` (false with the address read as empty, then true `c4.binding_callback_gap_ms` later, default 100; `c4.binding_transient_empty = false` keeps the address readable), `fake.late(ms)`. Always by the next `c4.advance`, never inside the call. **A write or a dealer's edit in the gap stands**: the true callback then only reports the address that stands and puts the old one back only if nothing wrote one meanwhile (the follower's "react to the unaddressed callback" path of K3a); a `memory_only` write in the gap keeps the dealer's address as the project's | `"never"` |
| `c4.binding_edit_callback` | the same for a dealer's edit (`fake.identify_network`): `"once"` (inside the call, as v1's specs expect), `"none"`, `"false_then_true"`, `fake.late(ms)` | `"once"` |
| `c4.binding_write_unaddressed` | a write into a binding with no address (K3d): `"takes"`, `"ignored"` | `"takes"` |
| `c4.binding_clear_empty` | a write of `""` or nil (K3d, `AF` F2): `"empty_string"` (reads `""`), `"nil"` (reads nil), `"ignored"`, `"cycle_ignored"` (cleared, the next write does nothing), `"cycle_inherits"` (cleared, the next write brings back the old address) | `"empty_string"` |
| `c4.composer_revert` | Composer's stale copy (K3e): ms after each driver write the old address comes back, as a dealer's edit; `c4.composer_revert_times` bounds it, `c4.composer_reverts` counts | off |
| `fake.arp(address, mac [, {cached, ttl_ms}])`, `fake.arp_flush([address])`, `fake.arp_table()`, `fake.arp_ttl_ms` | ARP **by address** (K3b): a host answers at `address` (nil: nobody), the controller learns it by a connect, `NetConnect` or unicast datagram to that address and forgets it `fake.arp_ttl_ms` later (60 s) unless traffic refreshes it; a live entry keeps its MAC when another host takes the address; a transport's optional `arp(host)` method answers for a host nothing declared | no host declared |
| `c4.arp_mode` | what `C4:GetDeviceMAC(binding)` answers (K3b): `"tracks"` (the binding's current address, in the table), `fake.lags(ms)` (the previous address's for that long after a change), `"stale"` (the address the device was identified at, for ever), `"device_keyed"` (`c4.device_macs[binding]`, one static value: v1's), `"nil"` (never an entry) | unset: `"device_keyed"` until the first `fake.arp` of the run, then `"tracks"` |
| UDP servers | one controller-wide table with or without a transport: a second bind on a taken port fails with a text; `fake.udp_reuse` = `true`/`"all"`, `"first"`, `"last"` (or `c4.udp_reuse` for one runtime's binds) lets it succeed and says which holder a datagram reaches (K9a); `DestroyServer` frees one holder | no reuse |
| `fake.run(ms)`, `fake.delay(ms)` | time and messages (AFK1): `fake.run` moves every loaded runtime's clock together, in time order, and pumps `SendToDevice` as messages fall due; `fake.delay(ms)` makes a message due `ms` after the send (and a binding callback `ms` late); `c4.next_due_in()` is the milliseconds to a runtime's next due thing | `fake.pump()` delivers all |
| `fake.lose_messages(rule)`, `fake.drop_empty_params(on)` | `true`, a count, a function or `{ COMMAND = true }` swallows messages (in `c4.lost`, still in `c4.sent`); empty values dropped unless `allowEmpty`, as the SDK says Director does (AFK1a) | none lost, values kept |
| `c4.enumeration`, `c4.enumeration_omit`, `c4.by_c4i_shape`, `fake.add_device(file [, {name, room_id, id}])` | enumeration (K8): `GetDevices` and `GetDevicesByC4iName` answer `"ok"`, `"nil"`, `"empty"` or raise (`"fail"`); a set of ids left out; ids as keys or `"values"`; either suffix names a file; a device the project holds with no runtime (ids 1201 up) keeps its protocol-keyed `proxies` shape beside the own device's | `"ok"` |
| `c4.os_version` | the same field as `c4.director_version`, what `GetVersionInfo` answers (K3's `MEASURED_OS`, `AF` AF24) | `"3.4.2.746094"` |
| `fake.restart(env [, {how, gap_ms, dit, properties, init}])` | Director ends one runtime (`"director"`, `"update"`, `"power"`) and starts the same device with the properties (`properties` overrides some, only declared ones, refused before anything is torn down), `c4.persist`, files, device id, clock, **project-file** binding addresses and these switches; connections, servers and timers of the old one are closed; `OnDriverInit` and `OnDriverLateInit` follow unless `init = false`. **The messages** the old runtime had queued are delivered at a Director or update restart; those `fake.delay` still holds back stay owed and arrive when due (a BYE from `OnDriverDestroyed` included); after `"power"` none arrive. **The gap** (`gap_ms`) passes for the other loaded runtimes too (they run through it, firing timers and taking what the transport holds, so every clock stays in step) and for an attached transport, which the optional `t:rebind` hands to the new runtime: the fake projector then reads the new runtime's clock, runs through the gap and moves the new runtime when advanced. **`"power"` also empties the ARP table** (address-follow CT3); a spec need not call `fake.arp_flush()` | |
| the string-valued switches (`c4.binding_write`, `binding_write_callback`, `binding_edit_callback`, `binding_write_unaddressed`, `binding_clear_empty`, `arp_mode`, `enumeration`, `c4.udp_reuse`, `fake.udp_reuse`) | a spelling the fake does not know **raises** at the assignment (where `fake.udp_reuse` is used, for that run-wide one), naming the valid values; `nil` is the default; a hyphen reads as an underscore (`"memory-only"`, `"false-then-true"`) and is read back in the underscore spelling; a table is `fake.late(ms)` (`binding_write`, the two callbacks) or `fake.lags(ms)` (`arp_mode`) and nothing else | |

**The Lua fake** implements every rule of this document on that interface,
with the same profiles, 4660 table, actions and log fields, on the runtime's
clock (`attach`) or its own (`advance`):

```lua
local fake_projector = require("helpers.fake_projector")
local pj = fake_projector.new({profile = "ltv3500pro", set = {...}, start = "on",
                               host = "10.0.2.160", controller = "10.0.2.10", id = "pj1",
                               wol_ports = {9, 7, 8096}})   -- also opts.fixture
pj:attach(fake [, c4])      -- fake.set_net_transport(pj), on the clock of c4 (default the global C4)
pj:key(name [, repeat]); pj:event(name [, args]); pj:set(path, value); pj:get(path)
pj:profile(name [, set])    -- another profile in force, the state kept (POST /profile)
pj:fault(kind [, opts]); pj:clear([kind]); pj:faults()
pj:state(); pj:log(filter); pj:count(filter); pj:actions([since]); pj:mark(label)
pj:notifications([since])   -- the notification payloads sent, with their CR
pj:advance(ms); pj:now_ms(); pj:reset(); pj:wol_in(data)
pj:rebind(new_c4, old_c4)   -- the transport's optional method; fake.restart calls it, a spec need not
fake_projector.NULL, .md5_hex(text), .magic_packet(mac), .resolve(...)
```

Added 2026-12-03: `opts.also_at` (`{ [host] = { arp_mac } }`: a dual-homed unit,
ID4), `opts.arp_mac`, `opts.arp_standby` (the card answers ARP in standby and off:
ASSUMED, H7 shows it; Lua only) and `opts.seed` (PU7's generator);
`pj:inject_datagram(from_host, data [, from_port])` (PU8); `pj:answers_at(host)`
and `pj:arp(host)` (the transport method the runtime's ARP model asks: the wired
MAC, or the address's own, in lower case, while the unit is up); and
**`fake_projector.network({ pj1, pj2, … })`**, one transport over several
projectors (ID4): a connect goes to the unit that answers at the address it
names (the first, if two claim it), a unicast datagram to that unit, a broadcast
to every unit (a dual-homed unit hears it once per address), an address nobody
holds stays `silent`, a UDP listener is every unit's, and the object has the
projector's transport methods (`attach`, `advance`, `now_ms`, `next_due`,
`take_due`, `tcp_*`, `udp_*`, `arp`) and `net:unit(i)`.

A filter names log fields (§6.4) that must be equal, plus `since` (a seq) and
`n` (the last n). A search reply goes to `controller` (port 4352 or the
search's source port, per `udp.srch_reply_to`); a notification is delivered
when `settings.notify_ip` names `controller` and a `udp_listen(4352)` exists.

Where Linux decides in Python, the Lua fake decides by rule: a write is one
segment, and a server reads what has arrived at the end of the millisecond in
which it arrived, so two `tcp_send` calls at the same fake millisecond with
no event between them are one segment and one read (the K3 trap); for PJ5,
bytes that arrived before the server read the first line are dropped with it
(then a FIN) and bytes that arrive after it make the end an RST; the
`holder` is a client on the same FIFO as everyone else; a `silent` port gives
no event at all (so the Lua fake never sends `timeout`). Its deviations from
the Python servers, by construction: the backlog of 50 is a count, not a
kernel queue; a connection the port drops while `silent` never connects later
(no SYN retries); peers are the controller's address with invented ports; it
has no `search_reply_port` and no `notify_port` value (it delivers to
`controller` itself).

### 7.6 End to end: Lua to real TCP

The driver's Lua runs in `lua5.1` with the fake runtime; its connections must
reach the Python fake's real sockets. Lua 5.1 has no sockets, and the owner's
rule is no socket rock. The options weighed:

| Option | How | For | Against |
| --- | --- | --- | --- |
| A. HTTP bridge through `curl` | the fake's control server holds real client sockets; Lua asks it `connect`, `send`, `poll` with `curl` through `io.popen` | the Hue precedent (`real_url.lua` runs `curl` the same way); synchronous and simple; Python's selectors do the I/O; time-coupled through the bridge's clock; the bridge can refuse any non-loopback target | a process per call (about 10 ms): ample for a projector's few lines a second |
| B. FIFO pair with a coprocess | a Python process reads requests from one named pipe and writes events to another | lower latency | a blocking read on a pipe stalls the whole harness; pipe clean-up; framing by hand |
| C. A one-shot client per exchange | `io.popen("python3 oneshot.py --send LINE")` | trivial | cannot do the greeting-then-send interplay, held connections or 4660's kept connection; the driver's transport is bypassed |
| D. `io.popen(cmd, "w")` plus a polled output file | write requests to a child's stdin, read its events from a file | no HTTP | two channels to synchronise, partial reads of the file |
| E. A socket rock (LuaSocket, luaposix) for the tests only | | real sockets in Lua | ruled out by the owner; Snap One is removing LuaSocket from drivers (05 §3.3) |

**Built: A.** The bridge is `tools/fakepj/bridge.py`, mounted under
`/bridge/` on the control server, with the same token and loopback rules. Its
rule above all: **every socket it opens or sends from goes to 127.0.0.1**; a
host the driver names (10.0.2.160) is only a label a route maps to a fake
projector's loopback ports, and an unrouted host behaves as `silent`, so
nothing can leave the VM through it.

| Request | Body | Answer |
| --- | --- | --- |
| `POST /bridge/open` | `{scale}` (default the fake's) | `{session, now_ms}` |
| `POST /bridge/route` | `{session, host, pj, kind}`: kind `fake`, `silent` or `refused` | `{ok}` |
| `POST /bridge/connect` | `{session, host, port}` | `{id}`; the outcome comes as an event |
| `POST /bridge/send` | `{session, id, data_b64}` | `{ok}` (one `sendall`, `TCP_NODELAY` on) |
| `POST /bridge/close` | `{session, id, rst}` | `{ok}` |
| `POST /bridge/udp_send` | `{session, host, port, data_b64, broadcast, source_port}` | `{ok, delivered}` |
| `POST /bridge/udp_listen` | `{session, port}` | `{ok}` |
| `POST /bridge/udp_unlisten` | `{session, port}` | `{ok}` |
| `POST /bridge/poll` | `{session, wait_ms}` (at most 1000) | `{now_ms, events: [{at_ms, kind, id, data_b64, port, from_host, from_port}]}` |
| `POST /bridge/close_session` | `{session}` | `{ok}` (closes its sockets) |

- **Routes.** `fake` maps the host's TCP 4352 to the projector's PJLink port,
  TCP 4660 to its 4660 port, UDP 4352 to its UDP port, and UDP 9, 7 and 8096 to
  its first Wake-on-LAN port. Any other TCP port of that host is `refused`
  while the projector's 4660 port is not silent (its network answers) and
  `silent` otherwise, as the Lua fake does; a datagram to any other port is
  lost. The ports are looked up at each connect and datagram, so listeners
  that moved are followed; the `address` event with a host moves a
  projector's routes to its new address in every session (the old address
  goes silent).
- **Events** as §7.5's. `at_ms` and `now_ms` are the session's fake time
  (real milliseconds since `open` times its scale). A connect that never
  completes is reported as `timeout` after 120 fake seconds; shorter connect
  timeouts are the fake runtime's. `from_host` is the routed host, never
  127.0.0.1; `from_port` is the projector-side port the driver would see
  (4352 for the projector's UDP socket), or the real port of an ephemeral
  source.
- **UDP.** `udp_listen` makes, per host routed to a fake, a loopback socket
  that stands for the driver's port; for 4352 the projector's notification
  target is pointed at it, and back when the listener goes. A datagram sent
  with a `source_port` the session listens on leaves from that socket,
  otherwise from an ephemeral socket of the session. A datagram to
  255.255.255.255, or to a.b.c.255, goes to the matching port of every host the
  session routes to a fake (within a.b.c.0/24 for the latter). With
  `udp.srch_reply_to` = `4352` (FW) the search reply goes to port 4352 of the
  sender's address, which on loopback is no socket a session can stand for,
  so a search reply reaches the bridge only with `source` or through the
  notification port.

**Amended 2026-12-03 (agent P13; the names are `V1` §11.1's, with this file's
semantics).** The `address` event with `down_s` or `notify` runs PW13's link
bounce and network-up and moves the unit's routes in every session; with only a
host it is the instant, silent move it was. A projector may have a second address
(a second loopback address as its label, no address literal in the files: ID4's
dual-homed unit), several projectors share one session (`Fleet`), a broadcast
datagram to 4352 is dropped when the projector has `udp.srch_filtered`, and
`POST /inject` (PU8) delivers a forged datagram to a session's 4352 listener from
a host label. ARP is not modelled here (loopback cannot show it, §1.9). The scenario
runners implement §7.7's new facets (`units`, `also_at`, `host`, `broadcast`,
`unit`, `inject`), and `tools/e2e_projector.sh` runs a follow and an adoption over
real TCP and UDP in `bridge_selftest.lua`.

`tests/helpers/real_net.lua` is the Lua side, a transport for §7.5's hook:
`real_net.new({state_dir, curl = "curl", trace, scale, c4})` reads
`server.json`, writes the token into a curl config file of mode 0600 in a
private temporary directory (`curl -K`, so it never appears in a process
listing; request bodies go through a file of that directory too), and
implements the transport methods with one `curl` call each. `T:route(host,
pj, kind)`, `T:install(fake)` and `T:uninstall(fake)`, `T:run_until(pred,
max_ms)` (moves the runtime's clock to each event's `at_ms`, firing the timers
due before it, then delivers the event, until `pred()` holds or the time runs
out), `T.on_event` (where events go without the hook), `T:control(route,
body)` and `T:control_get(route, query)` (the rest of §6.2), `T:close()`. The
runtime's clock is mapped onto the session's once, by an offset; `take_due(t)`
long-polls until the session's clock has reached `t`, so the runtime is never
ahead of the real sockets; `next_due()` is now plus 20 ms.

`tools/e2e_projector.sh` runs, in a private temporary directory, one fake per
script (`tools/fakepj.py serve`: one `ltv3500pro`, every port 0,
`--time-scale` from `E2E_FAKEPJ_TIME_SCALE`, default 20, its own state
directory), all started at once, then each script in a `lua5.1` of its own
(`JOBS` at a time) with `E2E_STATE_DIR`, `E2E_TIME_SCALE` and `E2E_TRACE` set,
and stops the fakes at the end. The scripts are `tests/e2e/bridge_selftest.lua`
(a PJLink exchange, a 4660 ACK, a search, a standby through the power-off
dialog and its OK, a wake and its notifications, `%2POWR=1` then `%2LKUP=`,
through the fake runtime and the bridge; the check that holds UDP 4352 gives
it back whatever happens, so that one failure cannot fail every check that
listens, and its waits are long enough for the measured timeline, 120 fake s) and `tests/e2e/projector_e2e.lua`
(the real driver's own flows: a start that only reads, an input, a key, a
laser blank, an off, a wake with its input read back and a round of the held
PJLink thread; `V1` §11.3). Options `--script FILE` (repeatable), `--trace`,
`--keep`. Each check prints PASS, FAIL or SKIP; exit 0 when all passed, 1 on
a failure, 2 when the run could not start. Neither runs under `busted tests`
or in CI; `tools/check.sh --only e2e` runs them on the VM (§9.4).

### 7.7 Shared scenarios

`tests/fixtures/projector_scenarios.json` turns the rules into steps both
fakes must pass: 244 scenarios today (203 at level `model`, 41 at `server`;
181 on `ltv3500pro`, 49 on `round_timing`, one on `k01_late`, 8 on `fixed`, two on
`other_brand`, one each on `other_model`, `other_line` and `imitator`).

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
     {"expect_notifications": ["%2LKUP=00:00:5E:00:53:01\r"]}
   ]}
]}
```

Scenario fields: `id` (`SC-<AREA>-<nnn>`), `rules` (the rule ids it covers),
`profile`, `set` (dotted overrides as in §1.8), `start`, `level`, `steps`,
and an optional `note` (an ambiguity of the design, or where `08` changed it).
**Added 2026-12-03 (ID4, PW13, PU7, PU8), the scenario vocabulary for several
projectors and addresses; both runners implement it, the Lua one is
`tests/spec/projector_scenarios_spec.lua`:**

| Facet | Meaning |
| --- | --- |
| scenario key `units` | other projectors on the same network, each `{host, profile, start, set}` (profile and start default to the scenario's; the scenario's own `set` is the main projector's only, and a unit that must have another MAC sets `identity.mac` itself); the main projector is unit 1, the first of `units` unit 2; a unit that must notify names its notification address in its own `set` |
| scenario key `also_at` | a list of further addresses the main projector answers at: a dual-homed unit |
| step modifier `host` | on `pjlink`, `pjlink_lines`, `pjlink_hold`, `k01`, `k01_writes` and `udp`: the address the step's packets go to (default: the main projector's address **now**, which the event `address` changes). A projector answers only at its own addresses: a connect to another is `silent` (1 s), a datagram to it is lost |
| step modifier `broadcast` | on `udp`: the datagram goes to the subnet's broadcast address, to every unit (a dual-homed unit hears it once per address and answers twice); the expected `datagrams` are the replies of all of them, compared as a multiset |
| step modifier `unit` | on `event`, `set`, `key`, `fault`, `clear` and `expect_state`: aims the step at another projector (1 is the main one, the default) |
| step `inject` (`from`, `from_port`) | PU8: a forged datagram, the value its data, delivered to the controller's UDP 4352 as if sent from the host `from`; it is collected like a notification (so the scenario has a notification address and an `expect_notifications` step follows), counted as none of the projector's, and not followed by a settle |
| state keys `host`, `hosts`, `muted_key`, `muted_avmt` | new `expect_state` paths (§1.1) |
| `expect_state` on a path whose value is a list | compared whole (`hosts`) |
| event `address` args | `host`, and, for PW13's network-up, `down_s` and `notify` |

The twins draw a random search delay (`udp.srch_delay_ms` = `[lo, hi]`) from
different generators, so a scenario asserts only the bound (a reply by `hi`) or
uses a pair with equal ends.

| Step | Meaning |
| --- | --- |
| `pjlink` (`auth`: `none`, `good`, `bad`) | one whole exchange on a new connection: connect (1 s), wait for the greeting (2 s), send the line (with a digest of `TEST-PASSWORD-NOT-REAL`, or of a wrong one, if `auth` says so), collect until the server ends the connection or 2 s pass. Expect `connect` (`ok`, `refused`, `silent`), `greeting` (text, or null for none), `greeting_seed` (`lower` or `upper`: `PJLINK 1 ` + 8 hex digits of that case + CR, since the seed is random), `reply` (everything after the greeting, or null), `end` (`fin`, `rst`, `open`, **or a list of them**: any one passes, for an end the kernel's timing decides, as PJ5's second line) |
| `pjlink_lines` (`same_write`) | two lines on one connection, the second after the first reply or in the same write. Expect `connect`, `greeting`, `greeting_seed`, `replies` (compared joined), `end` |
| `pjlink_hold` / `release` | open a connection named by the value, read the greeting (2 s at most), keep it idle; `release` closes it (level `server`) |
| `k01` (`conn`) | one write on a kept connection (opened on first use); expect `reply` (bytes or null) within 1 s |
| `k01_writes` (`gap_ms`, at least 50) | several writes: a split frame, or two frames in one write |
| `udp` | a datagram to UDP 4352; expect `datagrams`: what comes back within 0.2 s to the sending port, or to the 4352 listener a runner keeps when the scenario has a notification address (PU2), compared as a multiset |
| `wol` | a magic packet for a MAC; expect `verdict` (no expect: whatever happens, for a lost packet) |
| `key` (`repeat`), `event` (`args`), `set` (`value`), `fault` (`server`, `params`, `count`, `match`), `clear`, `advance_s` | as the control API; `advance_s` is the `advance` event |
| `expect_state`, `expect_actions`, `expect_notifications`, `expect_count` | dotted paths of `state()`; actions and notification payloads since the previous step of their kind; `expect_count` is `{filter, equals}` where the filter names log fields (§6.4: `action`, `kind`, `cmd`, `how`, `verdict`, `server`, `holder`, …) that must be equal; a `model` scenario may filter on `action` only |

Time: each wire step costs the fake time a client waits (a silent connect
1 s, no greeting 2 s, no end 2 s, no 4660 reply 1 s); `key`, `event`, `set`,
`fault`, `clear` and `release` are followed by a 30 ms settle in every runner.

`level` `model` scenarios run against the pure model (Python, `ManualClock`)
and the Lua fake; `level` `server` ones (holds, backlog order, kernel ends,
server faults) against the Python servers and the Lua fake. Every scenario
also runs once against the Python servers (time scale 1, every port the
system's pick); a server runner points the notification address at its own
loopback socket whenever the scenario sets one, compares payloads only, and
redirects a search reply meant for port 4352 to its listener
(`search_reply_port`). A scenario one fake fails is a bug in that fake (or in
this design, which its `note` says), never a skipped test; the only skip is
§7.1's, a server run that needs a `silent` port where the kernel cannot make
one.

`tools/tests/test_fakepj_scenarios.py` also checks the file itself: its
format, at least 90 scenarios, every rule id of this document (parsed from its
bold list items) in at least one scenario and every scenario's rules here,
every switch of §1.7 and of `08`'s last table with two or more values set
explicitly at each value by some scenario, only known switches set,
placeholders only, and no query frame set (§3.4).

---

## 8. Conformance against the real projector

### 8.1 The script

`tools/fakepj/conformance.py`, run as `tools/fakepj.py conform` (or alone,
`python3 -I tools/fakepj/conformance.py`):

```
conform record --target real --host 10.0.2.160 --out build/conformance/real.json
               [--only C2,C3] [--budget 120] [--pace-ms 250] [--greeting-wait 35] [--confirm 10.0.2.160]
conform record --target fake [--profile ltv3500pro] [--seed build/conformance/real.json]
               --out build/conformance/fake.json [--only ...] [--budget ...]
conform diff build/conformance/real.json build/conformance/fake.json [--report build/conformance/report.md]
```

- **Confirmation.** `--target real` first prints what it will send, where and
  for how long (every line, every port, the limits), then stops unless
  `--confirm` repeats the address. Confirmed, it runs C2 to C13 in that order;
  C1 (the greeting) and C14 (the timings) come from them.
- **Read-only by construction.** `tools/fakepj/safety.py` holds a closed
  allow-list, not a deny-list: byte for byte the writes of every TCP 4352
  connection the probes make (35 exchanges in all), the one UDP datagram
  (C12's unicast search) and the 4660 frames, each with the check that
  recorded it (none today). The whole plan is checked before any socket
  exists and each exchange again before it runs; anything else is refused and
  the run stops. The tables are checked against what the firmware acts on
  when the module loads (`08` R2): every PJLink line starts with its only `%`;
  a command with a set form (`POWR`, `INPT`, `AVMT`, `RCNC`, `FREZ`, `ERST`,
  `FILT`, `LAMP`) appears only as exactly `%cCMD ?`, because `POWR` acts on a
  line's last character and `INPT` and `AVMT` on any 9-character line; never
  `SVOL` or `MVOL` (`SVOL` turns the volume down on anything but `1`, `?`
  included); no 4660 frame without a recorded source or with the shape of a
  §3.2 command; no Wake-on-LAN packet anywhere. Limits a real run cannot pass:
  at least 250 ms between exchanges, a budget of at most 300 s and 48
  exchanges, a greeting wait of at most 60 s.
- **Two probes dropped.** §8.2's C9 first named `#1NAME ?` and `PJLINK 2`.
  Both are lines with no `%`, and with a password set such a line kills the
  PJLink server thread (PJ10, `08` R2.1). The client sends its line as soon as
  the greeting is in, so no check could see `PJLINK 1` in time: they are out
  of the allow-list, and `08` R2.1 already says what they would show (closed
  with no reply).
- **The house rule on 4352** (`CLAUDE.md`): each connection reads the
  greeting, sends its one line at once, reads the reply and is closed when the
  projector closes it or after a short silence; one connection at a time
  across every channel. C10 sends its second line after the reply and C11 its
  two lines in one write, as the probes themselves.
- **A held thread**: a greeting slower than 5 s is reported as "PJLink held
  by another client" (UNIT 00) with its wait; probes go on, each waiting up to
  `--greeting-wait`, and no new probe starts once `--budget` seconds have
  passed (the probes are ordered by value). Pausing AWOL's driver first (H4,
  `V1` §11.5 step B2) makes the run take seconds.
- **Binding.** The script's sockets bind one local address, the one the
  system routes to the target (read from a connected UDP socket, which sends
  nothing), 127.0.0.1 for the fake, never the wildcard. A real target is an
  IPv4 literal on a private network, never loopback, multicast, reserved or
  broadcast, and never a name (no DNS packet). C12 also listens on UDP 4352 of
  that local address, where the unit sends its search reply (PU2); when that
  port is taken, the transcript says the listener was unavailable.
- **Transcript** (JSON `{format, version, meta, exchanges, summary}`): per
  exchange `id` (`C3.2`), `probe`, `channel`, `line`, `sent`, `connect`,
  `t_connect_ms`, `greeting`, `t_greeting_ms`, `reply`, `t_reply_ms`, `end`,
  `t_end_ms` (bytes as escaped text), `held`, and for C12 the replies with
  their source and time.
- **Seeding** (`--seed`): the fake target first takes the state the real
  transcript shows (source or Android in front, name, `AVMT ?`, `IRES ?`), so
  value probes compare exactly; without a seed they compare by shape.
- **Diff**: bytes and ends exactly; timings reported, never a difference; each
  difference names the rules and switches (§1.7) it bears on, from a
  probe-to-switch map in the script.
- **Privacy**: the projector's address becomes 10.0.2.160 and every MAC
  `00:00:5e:00:53:01` in the letter case it arrived in (that case is itself a
  finding); a `NAME` other than `AWOL` becomes `<name>`; firmware strings stay
  (AWOL's public versions). Text that still holds the address or a MAC is
  never written; files go only to the path named, and inside the repository
  only under `build/`. Findings go to the issue with placeholders.
- Exit codes: `record` 0 written (a projector that does not answer is a
  finding), 1 refused, not confirmed or the fake could not start; `diff` 0 no
  difference, 1 differences; 2 usage; 130 interrupted. Results never change a
  default by themselves (§8.5).

### 8.2 Read-only probes

Each is a query or a line the firmware cannot act on. Parse probes use only
`NAME`, never a command that can change anything.

| # | Probe | Settles |
| --- | --- | --- |
| C1 | greeting bytes and time (every PJLink probe records it) | PJ9, a holder (H4) |
| C2 | `%1POWR ?` | PJ16, the hard-coded 1 |
| C3 | `%1NAME ?`, `%1INF1 ?`, `%1INF2 ?`, `%1INFO ?`, `%1CLSS ?`, `%2SVER ?` | ID2 (the unit's `SVER` fields) |
| C4 | `%2POWR ?`, `%2NAME ?`, `%2CLSS ?`, `%2INF2 ?` | PJ16's classes |
| C5 | `%1INPT ?`, `%2INPT ?`, `%1INST ?`, `%2INST ?` | AV1, PJ16 (`INST` echoes) |
| C6 | `%1AVMT ?` | AV4 |
| C7 | `%2IRES ?`, `%2RRES ?` | AV7 |
| C8 | `%1LAMP ?`, `%1ERST ?`, `%2FILT ?`, `%2SNUM ?`, `%2FREZ ?`, `%2INNM ?31`, `%2RLMP ?`, `%1ZZZZ ?` | PJ14 |
| C9 | `%1name ?`, `%1NAME?`, `%9NAME ?`, `%1NAME ?` + LF, `%1NAME ?` + CR LF | PJ5, PJ12, PJ13 |
| C10 | `%1POWR ?`, and after its reply `%1NAME ?` on the same socket | PJ5, PJ6: no second reply; FIN or RST |
| C11 | `%1NAME ?` + CR + `%1INF1 ?` + CR in one write | PJ5: one reply; the end |
| C12 | unicast `%2SRCH` from an ephemeral port, while also listening on the VM's UDP 4352 for 3 s | PU2: reply, ports, MAC case, terminator, delay |
| C13 | 4660: connect, wait 2 s (nothing expected), check the connection is still open, close. Its line `ZZZZZZZZ` + CR (its first bytes start no frame) is sent only once the allow-list lists it with a source; `tools/hwcheck.py` sends it in H21 under its own allow-list | K2, K5 |
| C14 | the timings of C1 to C13 | `timing.reply_ms`, greeting waits |

No 4660 query exists (`08` R1.1), so H1 and H5 are moot, and H21 replaces H6
(`V1` §11.5).

### 8.3 Checks that need the owner's go-ahead

These change what the projector does, or hold the controller's driver out, so
they run only when the owner says the room is free, and each restores what it
found. From `EC` §9: H1 to H20 (H7, the standby matrix, settles most power and
timing switches; H12 the re-arm; H13 PJLink off; H14 the password; H15 an
input from the home screen; H16 the laser across a standby; H10 the mains);
from `V1` §11.5: H21 to H25. Added by this design:

| # | Check | Settles | Restores by |
| --- | --- | --- | --- |
| G1 | `%2RCNC 7` (settings opens), then `%1RCNC 5` (back, class character 1), then `%2RCNC 9`; reply bytes (two CRs) and times | PJ16, PJ17, AV2, `timing.key_inject_ms` | the back key |
| G2 | `%2RCNC 8` (home), `%1INPT ?` (expect ERR3), then `%1INPT 3x` to the input found before | `INPT ?` outside LiveTV, `input.from_android` | that `INPT` |
| G3 | `%1INPT 3x` and `%2INPT 3x` for the input already shown | PJ16's `INPT` classes, `notify.inpt_same_source` | nothing changes |
| G4 | `%1AVMT 11`, `%1AVMT ?`, `%1AVMT 10`, `%1AVMT ?`; a source change while blanked | AV3, AV4, `av.laser_after_source_change` | `%1AVMT 10` |
| G5 | 4660 `k01sA000` once (no reply expected, `08` R1.2) | `k01.key202` | per what it did (the remote) |
| G6 | 4660 `k01sU008` alone (ACK), then `U008` and `U007` in one write (expect nothing), then `U008` in two writes 200 ms apart (expect nothing) | K3, K4, K6 | `k01sU007` |
| G7 | the PJLink remote IP pointed at the VM (the owner's hands in the menu), then a standby and wake and one input change, capturing UDP on the VM | PU4, PU5, `notify.at_resume`, `notify.inpt_on_return` | the field set back |
| G8 | 04 Q3: one connection kept idle 2 s while a second waits | PJ2, PJ3 (holds every other client out for 2 s) | nothing changes |
| ~~G9~~ | **retired 2026-12-03** (`V1` §11.5): it asked `%2SVOL 1` then `%2SVOL 0`, which PJLink never answers and `AR` §5 puts on the never-send list | `volume.step` is read by **H30** (step C5a) through the 4660 volume step, and H31 (C5b) reads the mute | — |

`08` also leaves the laser "power light" command (`k01s_###`) unexplained;
version 1 does not use it, and no check is planned for it.

### 8.4 Research that needed no projector

Done in `08` from AWOL's public firmware image (range requests; nothing sent
to any device; nothing extracted committed):

- **R1** The 4660 queries: no frame reaches any query handler in build
  20250506 (§3.4); what every row of the table does (§3.2, AV5, AV6, K8); key
  202 handled by nothing (K8); the volume range 0 to 100 (AV5); the
  never-send rows by name only (§1.9).
- **R2** PJLink: the buffered reader and its line ends (PJ5); the header,
  case and minimum length (PJ12, PJ13); the parameter rules per command
  (PJ15); the reply class per command, the two CRs of `RCNC` and the silent
  `SVOL` (PJ16); the order (PJ17); the authentication timer that never fires
  and the line that kills the server (PJ3, PJ10); the stored `AVMT` value
  (AV4); the search reply's form, port and source, and the notifications'
  sockets and timing (PU2 to PU5).
- **R3** 4660: the prefix-only wildcard and its value parsing (K4); no NAK
  for the modelled rows' values (K6); the ACK before the effect (K6); the
  accept pause and the sockets left open (K2); no start-up delay, socket
  timeout or suspend handling in either server (§1.2, PW11).

What `08` left UNKNOWN, with its check, and what the session of 2026-12-03 found
(§8.5): whether key 202 does anything (G5: not run); the `IRES` text without a
signal (PTH3, step C13b: H19 is that step now: `null`, C0 and C4); whether a resume
is a network change and so sends `%2LKUP=` (H7, G7: it does, with `%2POWR=1` too,
C12); whether the TV app broadcasts an input change on re-selecting a source or on
returning to the front (G7, H15: not recorded); the DLP and MCU fields of `SVER`
(C3: not recorded); what the ports show during a suspend (H7: about 5 s of refusal,
then silence, ARP included); whether the remote's key and 4660's `power_off` reach
the same standby (H7: the same dialog and the same standby, C8 and C9).

### 8.5 From results to defaults

After a conformance run, a hardware session or a research round, the
coordinator changes the defaults in `tests/fixtures/fake_projector.json`
(and their `sources`), and the marks in this document (ASSUMED to UNIT or FW),
in one pull request; updates the scenarios whose expectations change in the
same pull request; and both fakes must still pass. The run's report goes to
the issue and to Discussions with placeholders.

**The first application: the session of 2026-12-03** (issue #30, the settling
PR; run from the VM with `tools/hwcheck.py` against the LTV-3500 Pro, firmware
`V1.00.1A.20250506`, the owner in the room; the transcripts stay in his private
folder, the findings are the issue's comments, placeholders only). Part A, the
Composer probes, had not run yet. What it changed, in the fixture and in both
fakes, and what it left:

| Switch, rule or value | Before | Result (2026-12-03) | Check (`V1` §11.5 step) |
| --- | --- | --- | --- |
| `standby.ports`, `off.ports` | `silent` | `silent`, **UNIT**: the ports refuse for about 5 s at the end of the shutdown, then nothing answers (no ping, ARP or port) for the 3 minutes watched | H7 (C8 to C10) |
| `wol.from_standby` | true | true, **UNIT**: the wake works from the remote's off and from Power_Off | H7 (a), (b) (C8, C9) |
| `wol.from_off` | false | **true**, UNIT: the wake works from `POWR 0`'s off (C10, C10b) | H7 (c) (C10) |
| `timing.resume.*`, `timing.cold.*` | 3 / 4 / 4 / 5 and 40 / 45 / 45 / 30 | **one timeline, UNIT (nine wakes)**: `network_s` 18 (ping, ARP), `notify_s` 25.6, `listen_s` and `accept_s` 42 (PJLink's first answer at 41.2 to 42.6 s), `k01_after_s` 16 (**ASSUMED**: 4660 answered once, at 58 s, and not at all inside the 60 s window of the other eight; the late worlds are `k01_late` and SC-MS-006, SC-MS-007), `picture_s` 31 (the source picture at 30.1 to 32.6 s; the AWOL boot video at 8.4 to 12.5 s is not modelled); the first answer already reads the Default Source with its signal | H7 (C8 to C10b), H25 (C13) |
| `timing.to_standby.*` | `ports_close_s` 0.5, `done_s` 2 | **UNIT**: `dialog_s` 20, `ports_close_s` 3 and `done_s` 8 after it (23 s and 28 s after the key), `ok_ports_close_s` 4 and `ok_done_s` 9 after an OK (5.6 s after a key and an OK 1.5 s later) | H7 (C9) |
| `timing.to_off.*` | `ports_close_s` 1, `done_s` 10 | **UNIT**: 0.3 and 5.3 | H7 (C10) |
| PW2: the remote's standby and 4660's `power_off` the same | ASSUMED | the same dialog, **UNIT** (C9; the remote's own off took the same time, C8) | H7 (a), (b) |
| PW14, PW15 and `power_off.dialog`, `power_off.ok_keys` | none | **new, UNIT**: Power_Off raises a dialog (`INPT ?` reads `ERR3` under it, 20 s countdown); an OK, 4660's `k01sU004`, ends it at once; the center key's effect and the modal rule are ASSUMED | C9 |
| `notify.at_resume` | true | true, **UNIT**: a wake notifies, 25.6 s after it | H7 with G7 (C12) |
| `notify.powr_at_resume` | none | **new, UNIT**: a wake from standby sends `%2POWR=1` as well as `%2LKUP=<mac>`; nothing arrives at the off; `%2INPT=<n>` at each input change | C12 |
| `notify.inpt_on_return`, `notify.inpt_same_source` | true, false | not settled: C12 saw `%2INPT=31` and `%2INPT=32` at each change only | G7 (C12), G3 (C3), H15 (C4) |
| `input.from_android` | `switches` | not settled by the findings | G2 (C3), H15 (C4) |
| AV1's port labels | 31 to 34 = HDMI 1 to 3, AV | **UNIT** for 31 and 32 (HDMI 1 and 2; `k01sB014` and `B024` select them and the selection reads back); 33 and 34 not read; `%1INST=31 32 33 34` | H23, H24 (C4) |
| `av.laser_after_source_change` | `keep` | `keep`, **UNIT** (C5: the blank survives a source change); `AVMT 11` blanks and `10` restores | G4 (C5) |
| `av.laser_after_resume` | `on` | not settled: C11 read `AVMT ?` (it still says `11` after an off and a wake, AV4) but not the laser | H16 (C11) |
| `k01.key202` | `none` | not run | G5 (C6, optional) |
| `timing.key_inject_ms`, `pjlink.rcnc_terminator` on the wire | 50, CR CR | `%2RCNC 9` answers `ERR2`; the settings, back and home keys work through PJLink and 4660; the terminator and the time are not recorded | G1 (C1), G6 (C2) |
| K3, K4 (two frames in one write, a split frame) | FW | **UNIT**: merged or split 4660 frames are ignored (G6) | G6 (C2) |
| WL3's `on` row | ignored | ignored, **UNIT** (C7: a wake while on does nothing) | H9 (C7) |
| K2 (no idle timeout, sockets kept, accept pause), K5 | FW | **UNIT** for the kept link and K5: a connection kept idle for 5 minutes stays open and an unmatched line on it changes nothing (H21); the accept pause is not recorded | H21 (B3) |
| the `holder` defaults (`hold_s` 30, `gap_s` 0.1) | UNIT | consistent: with the stock driver armed a PJLink greeting took 13.0 s and 27.5 s, and 0.01 s with its address cleared; the unit serves one PJLink client at a time | H4 (B1, B2) |
| `identity.sver` (the DLP and MCU fields) | `V1.00.1A.20250506` | not recorded | C3 (B3) |
| R2's PJLink values (classes, terminators, case, parsing, the end of a second line), R2.4's search reply | FW | **UNIT**: `%9NAME`, `NAME?` with no space and lines ending LF or CR LF are answered as `%1NAME`; `LAMP`, `ERST`, `FILT`, `SNUM`, `FREZ`, `INNM` and `RLMP` get no reply; a unicast `%2SRCH` and the directed broadcast each get one `%2ACKN` with the wired MAC; the MAC's letter case and the rest are not recorded | C1 to C12 (B3) |
| `pjlink.ires_unavailable` | `ERR3` placeholder | **`null`**, UNIT: `%2IRES ?` answers `3840 2160` with a picture and `null` on a no-signal screen, and the first read (C0) drew nothing | **PTH3** (step C13b, required since V44: H19 is that step now); C0, C4 |
| `wol.rearm_at_network_up` | true | not run | H12 (optional, C14) |
| ST1's `refused` | ASSUMED | not run | H13 (optional, C14) |
| `mains.after` | `off` | not run | H10 (not in this session) |
| `udp.lkup_on_address_change` | true | not run | AFH1 (C12b, optional) |
| `udp.srch_filtered` | false | false, **UNIT** on the house segment (AFC1: the directed broadcast got its one `%2ACKN`, no other device answered) | AFC1 (B3) |
| `input.boot_stale_source` | false | false, **UNIT**: at its first answer the unit already reads the Default Source, and every earliest `%1INPT 31` landed on the first try (read back at 2.1 to 2.3 s, no revert in 15 s) | PTH2 (C8 to C10b, C13) |
| `mute.shared`, `avmt10.unmutes` | true, false | not run (H31: the sound bypasses the projector in this room) | H31 (C5b) |
| `volume.reachable_while_muted`, `k01.ack_volume`, `volume.step` | true, true, 1 | `k01.ack_volume` true and `volume.step` 1, **UNIT** (H30: each step is exactly one level and is acknowledged `k01y` in 25 to 35 ms); `volume.reachable_while_muted` not run | H30 (C5a); G9 is retired |
| `pjlink.seed_case`, PJ10's password path (never the line with no `%`) | FW | not run | H14 (not in this session) |

Also recorded, and not modelled: the first boot after `POWR 0` came up with a
squashed picture once (zoom Auto, the signal still `3840 2160`, cured by
selecting Auto; a second one was normal); when the receiver is switched off its
source passes through in standby and the no-signal moment lasted a few seconds
(PTH3 reads it); re-selecting the input already in front draws nothing; with
the output set to eARC the 4660 volume steps show an overlay and the receiver
does not move with CEC off.

**What the scenarios did.** The rules that only use a power change as a set-up
(49 scenarios, most of PW4 to PW13, PU, PT and FLT) moved to the profile
`round_timing` (§1.8) without any other change, since their expectations are about
order, not seconds; seven of them that spoke of a resume's notifications gained the
`%2POWR=1` the unit sends (UNIT, C12), two pin `notify.powr_at_resume` false
because their subject is the once-per-process rule, one `fixed` scenario pins the
round timeline in its own `set`, and SC-AV-024's note was corrected. New:
SC-DG-001 to SC-DG-009 (the dialog, its countdown, an OK, the keys that confirm
it, no dialog, modality, an OK outside it, POWR 0 and the wake after it, and the
driver's own off, a second after the acknowledgement) and
SC-MS-001 to SC-MS-005 (the measured boot from standby and from off, IRES `null`,
the notifications at each change and none at the off, `notify.powr_at_resume`),
on `ltv3500pro`, in both fakes. The second pass added SC-MS-006 (4660 at 100 s:
PJLink alone for 58 s, the earliest set landing at its first answer) and SC-MS-007
(the profile `k01_late`, 4660 at 132 s, after every window a driver waits in), because
every other scenario and profile had 4660 up exactly 16 s after PJLink, one
observation, and a driver that waited for 4660 alone passed all of them.

---

## 9. Files, agents, tests

### 9.1 Layout

```
tools/fakepj.py                       the CLI (§6.3)
tools/fakepj/__init__.py              package marker, version
tools/fakepj/model.py                 the pure model: Projector, ManualClock, ScaledClock
tools/fakepj/profiles.py              loading, resolving and validating profiles and the 4660 table
tools/fakepj/server.py                ProjectorServer, Fleet, start(); the ticker
tools/fakepj/pjlink.py                the PJLink thread, the holder client, UDP 4352
tools/fakepj/k01.py                   the 4660 server
tools/fakepj/wol.py                   the magic-packet listener and parser
tools/fakepj/net.py                   port modes, the silent technique, the binding rule (§7.1)
tools/fakepj/faults.py                fault records, matching, counting
tools/fakepj/log.py                   the log (§6.4), queries and counts
tools/fakepj/wire.py                  test clients (§7.4)
tools/fakepj/control.py               the HTTP control API and its client
tools/fakepj/bridge.py                the socket bridge (§7.6)
tools/fakepj/conformance.py           the conformance script (§8)
tools/fakepj/safety.py                the read-only allow-list and its guards (§8.1)
tools/e2e_projector.sh                the end-to-end runner (§7.6)
tests/fixtures/fake_projector.json    profiles and the 4660 table (§1.8, §3.2)
tests/fixtures/projector_scenarios.json
tests/helpers/fake_projector.lua      the Lua fake (§7.5)
tests/helpers/fake_c4.lua             the fake runtime, with the network hook (§7.5)
tests/helpers/real_net.lua            the bridge's Lua side (§7.6)
tests/spec/fake_projector_spec.lua    the Lua fake and the hook
tests/spec/fake_harness_spec.lua      the fake runtime itself, with the 2026-12-03 additions (§7.5)
tests/spec/projector_scenarios_spec.lua
tests/e2e/bridge_selftest.lua         the bridge's self-test
tests/e2e/projector_e2e.lua           the driver's flows end to end (V1 §11.3)
tools/tests/test_fakepj_*.py          §9.3
```

Model API (`tools/fakepj/model.py`):

```python
Projector(profile, clock, *, pj_id="pj1", start=None, overrides=None)
    # profile: a resolved dict or a profile's name; start: on, standby, off (None: the profile's)
p.sync()                                  # apply every timeline step due by clock.now(), each at its time
p.next_due() -> float | None              # fake time of the next step or pending notification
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
p.key(name); p.event(name, **args); p.set(path, value); p.get(path)   # key and event return their actions
p.model_fault(kind, **params); p.clear_model_fault(kind=None)   # boot_hang, slow_boot, ui_busy
p.load_profile(profile, overrides=None)   # another profile in force, the state kept
p.state() -> dict;  p.actions (newest last);  p.history (transitions, newest last)
p.profile; p.switches; p.model_faults
```

Every method calls `sync()` first. `conn` is the server's object for one
connection; the model keeps the session on it (a greeting starts a new one).
`LineResult.close` is `keep` only with `pjlink.sessions` = `kept`. A line's
verdict is `ok`, `unknown`, `undescribed`, `auth_failed` or `server_died`; a
chunk's `ok` (a row matched, whatever it replied) or `unmatched`, its row the
table row's id or `query:<name>`. Faults stay in the server layer, except
`boot_hang`, `slow_boot` and `ui_busy`, which the server hands to the model
through `model_fault`.

### 9.2 Writers

The fake was built by six agents at once, one writer per file, against the
first version of this text; the coordinator integrated it. Changes now go
through the coordinator, one pull request per change, with the same
conventions: Python on the VM's `python3`, standard library only, safe under
`python3 -I`, `unittest`, parallel-safe (ports 0, temporary directories);
Lua 5.1, tabs, `.luacheckrc`, busted style, the fake runtime; nothing sent
off 127.0.0.1 by any test, no `serve --live` and no `conform --target real`
without the owner's go-ahead.

| Agent | Files |
| --- | --- |
| **F1** model | `tools/fakepj/__init__.py`, `model.py`, `profiles.py`; `tests/fixtures/fake_projector.json`; `tools/tests/test_fakepj_model.py`, `test_fakepj_profiles.py` |
| **F2** servers | `tools/fakepj/server.py`, `pjlink.py`, `k01.py`, `wol.py`, `net.py`, `faults.py`, `log.py`, `wire.py`; `tools/tests/test_fakepj_pjlink.py`, `test_fakepj_k01.py`, `test_fakepj_udp.py`, `test_fakepj_wol.py`, `test_fakepj_net.py`, `test_fakepj_faults.py` |
| **F3** control, CLI, bridge | `tools/fakepj.py`, `tools/fakepj/control.py`, `bridge.py`; `tests/helpers/real_net.lua`; `tests/e2e/bridge_selftest.lua`; `tools/e2e_projector.sh`; `tools/tests/test_fakepj_control.py`, `test_fakepj_bridge.py`, `test_fakepj_cli.py` |
| **F4** scenarios | `tests/fixtures/projector_scenarios.json`; `tests/spec/projector_scenarios_spec.lua`; `tools/tests/test_fakepj_scenarios.py` |
| **F5** Lua fake | `tests/helpers/fake_projector.lua`; `tests/helpers/fake_c4.lua` (the hook); `tests/spec/fake_projector_spec.lua` |
| **F6** conformance | `tools/fakepj/conformance.py`, `safety.py`; `tools/tests/test_fakepj_conformance.py` |
| **P12** (2026-12-03) | the Lua side of the amendments: `tests/helpers/fake_c4.lua`, `fake_projector.lua`; `tests/fixtures/fake_projector.json`, `projector_scenarios.json`; this file; `tests/spec/fake_projector_spec.lua`, `fake_harness_spec.lua`, `projector_scenarios_spec.lua` |
| **P13** (2026-12-03) | the Python side of the same: `tools/fakepj/` (model, profiles, control, server, pjlink, k01, net, bridge, conformance), `tools/fakepj.py`, `tests/helpers/real_net.lua`, `tests/e2e/bridge_selftest.lua`, `tools/e2e_projector.sh`, every `tools/tests/test_fakepj_*.py`, with the names of this file |
| **Settling** (2026-12-03, #30) | both twins for the measured results of §8.5: `tests/helpers/fake_projector.lua`, `tools/fakepj/model.py`, `profiles.py`, `tests/fixtures/fake_projector.json`, `projector_scenarios.json`, `tests/spec/fake_projector_spec.lua`, `projector_scenarios_spec.lua`, `tools/tests/test_fakepj_*.py` and this file; `tests/e2e/bridge_selftest.lua` followed in the second pass (its waits are 120 fake s, its standby goes through the dialog and its OK, its first notification is `%2POWR=1`, and the check that holds UDP 4352 gives it back whatever happens), with `tools/hwcheck.py`'s mirrors of `config.lua` (`BOOT_SETTLE_S`, `INPUT_AFTER_READY_S`, `WAKE_WINDOW_S`) and `tools/tests/test_hwcheck.py` (the scenarios that need PJLink to answer before the picture or the marks run on `round_timing`, the wake that must fail sets `wol.from_off` false, `IRES` with no signal reads `null`); the late worlds of 4660 are the profile `k01_late` and SC-MS-006 and SC-MS-007 |
| Coordinator | this file; `tools/check.sh` (the `e2e` check), `.luacheckrc` (`tests/e2e`), `docs/README.md`, `CLAUDE.md`, `docs/status.md`; `tests/e2e/projector_e2e.lua` and the driver's use of the hook came with version 1 (`V1` §11, §12) |

### 9.3 Tests

**`test_fakepj_profiles.py`**: every named profile resolves and validates
(`round_timing` differs from `ltv3500pro` in exactly the timing paths and
`power_off.dialog`); `base` chains and dotted `set`; `sources` and their marks dropped by a
`set`; refusals (unknown key, wrong type, value outside a switch's list, a
cycle, a non-null query frame without a source); `fixed` differs from
`ltv3500pro` in exactly §2.5's paths.

**`test_fakepj_model.py`** (`ManualClock`, no sockets):
- power: PW1 to PW12, each transition and its port modes at every timeline
  step (on `round_timing`, the first design's round numbers; since 2026-12-03 the
  class `SettledHardwareTests` runs PW14, PW15 and the measured boot, notification
  and shutdown times on `ltv3500pro` itself); `default_source` values; `mains.after` both ways; `firmware_update`
  with and without `reset`; `factory_reset`; `connectivity_change`;
- Wake-on-LAN: WL2's parser (valid, embedded in a longer datagram, SecureOn
  tail, another MAC, too short, upper- and lower-case MAC input); WL3's table
  with `wol_armed` true and false; ST3's re-arm with
  `wol.rearm_at_network_up` both ways; `wol.from_off` both ways;
- PJLink lines: every row of §2.4 with exact bytes under `firmware`, and the
  first reading's under `research` and `echo`; the class character ignored for
  dispatch; PJ15's parameter rules (`POWR 21`, `POWR 10`, `INPT 35`, `SVOL ?`,
  `RCNC 45`, `RCNC 9`, `RCNC x`); PJ14's list; `command_case` and `header`
  both ways; `INPT ?` for LiveTV, another source, home, settings, app, a boot;
  AV4 including drift after a remote change and the stored value across a
  reboot; the password: seed form, a digest from `TEST-PASSWORD-NOT-REAL`
  computed in the test, an upper-case digest accepted, wrong and missing
  digests, `seed_case`, and the line with no `%` under both values of
  `malformed_with_password`;
- `fixed`: ERR1, ERR2, `CLSS` 2, `POWR ?` 1, 2, 3, kept sessions;
- 4660 chunks: every row of §3.2; `P200` and `P201` win over `volume_set`;
  two frames in one chunk and half a frame under `prefix` and `strict`; value
  parsing (a sign, non-digits, a short chunk); `ignore`, `nak` and `clamp`;
  `ack_before_effect` both ways; `power_off`'s ACK before its effect; key 202
  with no reply at each value; queries with null frames unanswered; a stand-in
  query answered with its template;
- UDP: PU2 with each switch; PU3; nothing in standby, with PJLink off or after
  the server died;
- notifications: PU5 for a cold boot, a resume (both values of
  `notify.at_resume`), a link-up, `powr_once_per_process` and
  `lkup_each_network_up` both ways, a source change by each channel and the
  remote, the return to LiveTV, the same source, the listener after PJLink was
  switched on; none without an address; never `%2POWR=0`;
- AV1 to AV8 and the remote-key table of §1.6; `state()`'s keys.

**`test_fakepj_net.py`**: each port mode seen by a real client (`serve`:
greeting; `backlog`: connect succeeds, nothing arrives; `refused`:
`ConnectionRefusedError`; `silent`: a connect timeout); every transition
between modes, including the RST to connections waiting when `silent` ends and
the filler never waited for (#11); the start-up self-test and its fallback;
the binding rule (the wildcard refused, another address only live).

**`test_fakepj_pjlink.py`** (real sockets): the greeting's exact bytes at
once; one line, one reply, FIN; a second line after the reply: no reply and
an RST or end of file; two lines in one write: one reply, FIN; a line split
over two writes: answered; LF and CR LF ends; an idle client blocks the next
(ordering, not durations); the holder leaving without a line, the next client
served, the leaked socket logged; unknown command closed with no bytes; the
password path (good, bad, the server-killing line); PJLink switched off and
on; `fixed` sessions and their idle close; a port change by `address`.

**`test_fakepj_k01.py`**: three commands on one kept connection, three
ACKs; two frames in one `sendall`: nothing, nothing executed, logged
`unmatched`; one frame in two writes 50 ms apart: nothing; two connections
served at once; the accept pause; steps, stubs and NAKs; standby and boot port
modes; 4660 serving while the PJLink holder is on.

**`test_fakepj_udp.py`**: search replies with each switch (port, terminator,
case); notifications to a test socket at boot, resume, link-up and source
changes; `udp_drop`.

**`test_fakepj_wol.py`**: a magic packet to the listener from standby starts
the resume; another MAC ignored; the menu off with and without the re-arm;
several ports; a burst starts one boot.

**`test_fakepj_faults.py`**: every kind of §5, with `count`, `match`,
`server`, clearing, and the `fault` mark on the entries it altered.

**`test_fakepj_control.py`**: the token, a wrong `Host`, a missing token
(403); every route of §6.2; `wait` bounded; `count` and `actions` filters;
`server.json` mode 0600 and its removal on stop; two fakes with separate
state directories at once.

**`test_fakepj_cli.py`**: each subcommand through `python3 -I
tools/fakepj.py` against a fake on free ports; exit codes.

**`test_fakepj_bridge.py`**: connect, send, poll, close against a fake; the
`refused`, `silent`, `timeout`, `reset` and `closed` outcomes; UDP send,
broadcast routing, listen and unlisten, `source_port`; `from_host`
translation; `move_host`; a non-loopback target refused; the scaled `now_ms`.

**`test_fakepj_scenarios.py`**: every scenario against the model and against
the servers, and the file's own checks (§7.7). **`projector_scenarios_spec.lua`**:
every scenario against the Lua fake.

**`fake_projector_spec.lua`**: the hook (record-only without a transport;
asynchronous delivery, ordering against timers and Director's deliveries,
`SendWOL`'s packet bytes, `CreateServer` UDP with one listener per port) and
the Lua fake's rules by group; since 2026-12-03 also the new switches and their
domains, the profiles `other_brand` and `imitator` (the seeded search delay), the
`address` event in both of its forms and its network-up (PW13), the filtered
network and forged datagrams (PU7, PU8), a dual-homed unit, the projector's ARP
answer, several projectors on one network, `INPT ?` during a boot (PJ18) and the
mute and volume switches (AV9). **`fake_harness_spec.lua`**: the fake runtime, and
its 2026-12-03 additions switch by switch: the binding writes and callbacks (K3),
`fake.restart`, ARP by address in every mode, the controller-wide UDP table and
its reuse switch (K9), `fake.run`, `fake.delay`, message loss and empty
parameters (AFK1), the enumeration switches, `fake.add_device` and the
`c4.os_version` alias (K8).

**`test_fakepj_conformance.py`**: two fakes of the same profile give no
difference; `fixed` against `ltv3500pro` gives exactly the expected ones;
seeding; the allow-list refuses every line outside it before a socket opens
(the test replaces the socket module and asserts it was never called) and its
load-time checks reject lines without `%`, set forms and `SVOL`; the
confirmation step; a loopback host refused for `--target real`; the binding
rule; redaction keeps the MAC's case; the budget stops new probes.

**`tests/e2e/bridge_selftest.lua`** and **`tests/e2e/projector_e2e.lua`**,
run by `tools/e2e_projector.sh` (§7.6).

The driver's own specs (1331 Lua tests with the fake's, `V1` §11.3) use the
Lua fake through the hook.

### 9.4 Done

- `tools/check.sh` passes: `lua-lint`, `lua-test` (the Lua fake's spec, the
  scenarios against the Lua fake and the driver's specs), `python-test` (the
  `test_fakepj_*` modules, the scenarios against both Python fakes), `links`.
  CI's jobs run the same checks except `e2e`.
- The `e2e` check (`tools/check.sh --only e2e`, `tools/e2e_projector.sh`)
  passes on the VM. It needs `curl`, `lua5.1`, `python3` and listening
  sockets, so it runs on the VM and not among CI's jobs.
- Every rule id of this document appears in at least one scenario; every
  switch of §1.7 and of `08`'s table with two or more values is set at each
  value; every fault of §5 has a test.
- No test binds an address other than 127.0.0.1, nothing of the fake binds
  the wildcard outside a live run, and no file holds anything but the
  placeholders.
- After the hardware session (`V1` §11.5), §8.5 is applied: the defaults,
  the marks and the scenarios in one pull request.
