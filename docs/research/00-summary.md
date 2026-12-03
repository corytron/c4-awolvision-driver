# Research summary: how the AWOL Vision LTV-3500 Pro is controlled

2026-12-02. The coordinator's cross-check of the research notes in this folder, plus a read-only
probe of the owner's unit (its raw report holds LAN addresses and stays out of the repository).
Marks: **WIRE** = seen on the owner's unit, **CODE** = read in AWOL's public firmware (build 20250506,
the build the unit runs, WIRE), **DOC** = AWOL's or Control4's own documents, **OPEN** = needs a test.

**Corrected the same night** by a second read of the firmware (`08-firmware-reread.md`): the second
control server can do much less than `04` first said. Where `08` and `04` differ, `08` wins, and this
summary now follows it.

## The short version

- The projector is an Android 9 device on a MediaTek TV chip. It has **two LAN control servers** and
  takes **Wake-on-LAN**. There is no RS-232 and no trigger. IR (NEC) is the only other path.
- **PJLink, TCP 4352** (menu switch): one thread, **one command per connection**, no timeout. A client
  that keeps its socket open, or sends a second line, loses commands and blocks every other client
  (WIRE and CODE). No password is set; the greeting has a stray space (`PJLINK 0 ` + CR).
- **A second server, TCP 4660** (always on, undocumented by AWOL): one thread per connection, so a
  kept connection works and no other client can block it; a fixed-length line protocol. It has one
  thing PJLink lacks here: a power-off that equals the remote's power key (a standby, and a toggle).
  It also takes inputs, ten keys and volume steps. **It can read nothing back:** no status query is
  reachable in this build, and its absolute-volume, mute and picture-preset commands do nothing
  (CODE, `08`; the port is open on the unit, WIRE; **no command has been sent to it yet**, OPEN).
- **The PJLink "remote IP" setting is not an allow-list.** It is only the address the projector sends
  its UDP 4352 status datagrams to (CODE; the unit answers a host that is not that address, WIRE).
- **Why the vendor's Control4 driver drops commands** (`02`, `04`, probe): the driver holds a
  Director-managed socket to 4352 (its `driver.xml`), while the projector serves one line per
  connection and then closes. On the unit, something holds the single PJLink thread for 30.0 s at a
  time, almost continuously, so a new connection waits 9–30 s for its greeting (WIRE; that the holder
  is the vendor driver is the obvious reading, not yet proven).

## What each channel can do on this firmware

| Need | PJLink 4352 | Server 4660 | Other |
|---|---|---|---|
| Power on | `POWR 1` does nothing (CODE) | only when already up (CODE) | **Wake-on-LAN** to the Ethernet MAC (DOC); IR discrete on (DOC, untested) |
| Power off | `POWR 0` = full Android shutdown (CODE) | "Power_Off" = the remote's power key, a suspend (CODE) | IR |
| Power state | `POWR ?` is hard-coded to 1 (CODE; 1 on every try, WIRE) | no query reachable (CODE, `08`) | port reachable or not; UDP `%2LKUP=` at every network-up, `%2POWR=1` once after boot (CODE) |
| Input | `INPT 31`–`34` = HDMI 1–3, AV; `INPT ?` answers ERR3 outside the input app; an unknown input number answers OK and selects HDMI 1 (CODE) | inputs and the Android home, no read-back (CODE) | IR discrete inputs in the firmware keymap (CODE, untested) |
| Navigation | vendor `%2RCNC 0`–`8`: up, down, left, right, OK, back, menu, settings, home (CODE) | ten keys incl. input, exit, mute (CODE) | IR full set (DOC) |
| Blank the picture | `AVMT 11/10` = laser off/on (CODE) | — | — |
| Volume, mute | steps, with no reply (DOC, CODE) | steps and a mute toggle key; the absolute and on/off commands are empty (CODE, `08`) | no channel reads the volume back; not needed in the house: the receiver owns audio |
| Picture mode | no | the preset commands have no handler; one SDR mode value command works (CODE, `08`) | — |
| Identity | maker, model, name, firmware (WIRE) | none reachable (CODE, `08`) | `%2SRCH` → `%2ACKN=<MAC>` (WIRE) |
| Not available anywhere found | error status, laser hours, input names, laser brightness | | |

Unknown PJLink commands get no error: the projector just closes the connection (WIRE). `CLSS ?`
answers `CLASS2` instead of `2` (WIRE).

## Where the notes disagree, and which one wins

- `03` (the generic PJLink reference) says to follow Wake-on-LAN with `POWR 1` and to poll `POWR ?`.
  On this firmware `POWR 1` does nothing and `POWR ?` is always 1 (`04`, WIRE). **Wins: `04`.** Power
  state is "is the control port answering", plus the 4660 status query once tested.
- `05` proposes a static network binding that Director keeps connected. That is exactly what breaks
  the vendor's driver on 4352. **For 4352: one connection per command**, opened and closed by the
  driver. A kept connection is only an option for 4660.
- AWOL's PJLink sheet (`01`) lists no navigation; the firmware has `RCNC` (`04`). **Wins: the
  firmware**, pending one key press on the unit.
- AWOL's newer protocol with `%3` commands (`02`, `03`) belongs to the Aetherion and Valerion, not to
  this firmware (`01`, `04`).

## Direction for the driver (to be settled in the design contract)

1. **Proxy:** `tv` (`05`), after a two-skeleton check in Composer and Navigator; it cannot change later.
2. **Transport:** a serialized command queue; a command counts as landed when a read-back shows it;
   set-to-value commands may be retried, key presses, steps and toggles never. Every read-back comes
   from PJLink, which is therefore the primary channel, one line per connection. 4660 is the second
   channel for what it alone offers (the standby power-off) and for commands when the PJLink thread is
   held by another client. The main open choice is the power-off path: the 4660 standby (a toggle,
   sent only right after a read says the projector is up) or the PJLink shutdown (idempotent, but
   whether Wake-on-LAN wakes from it is unknown), decided by the standby matrix below.
3. **Power on:** a burst of Wake-on-LAN packets (`C4:SendWOL`, in the SDK docs), then wait for the
   control port, then select the input. The MAC is learned from the projector, never typed.
4. **Power off:** the suspend (remote-equivalent) path, so that Wake-on-LAN keeps working; never the
   PJLink shutdown unless tests show wake works from it.
5. **Feedback:** poll lightly, and listen on UDP 4352 for the projector's own notifications if the
   controller allows it (`05`: one driver per controller can hold that port).
6. **Scope in the owner's house:** power, one HDMI input, laser blank, navigation of the projector's
   own menus; no volume (the receiver has it, and the projector reports none); picture presets only
   if a hardware check finds a working path.
7. **Tests:** our own fake projector in Python with switches for every quirk above (`03`).

## Hardware tests still needed

These change the projector's state, so they run when the owner says the room is free.

1. Port 4660: "Power_Off", and what the unit does (suspend or shutdown, and whether it is a toggle).
2. Standby matrix: after remote-off, 4660-off and PJLink-off: ping, do 4352/4660 answer, does
   Wake-on-LAN wake it, seconds until the control port answers, is the address kept.
3. One `%2RCNC` key press, one `INPT`, one `AVMT 11/10` (laser off/on).
4. With the vendor driver's network connection paused in Composer: does the 30 s hold on 4352 stop?
5. Whether a Control4 driver can bind UDP 4352 on the controller and receives the notifications.
6. The `tv` versus `projector` proxy skeletons in Composer and Navigator.

## The notes

| File | Subject |
|---|---|
| `01-vendor-docs.md` | What AWOL publishes: PJLink sheet, IR codes, setup notes, where its drivers live |
| `02-existing-drivers-teardown.md` | AWOL's Control4 driver and its ELAN sibling: transport, defects, why commands drop |
| `03-pjlink-wol.md` | PJLink Class 1 and 2 and Wake-on-LAN reference, quirks, client state machine, test tooling |
| `04-platform-community.md` | The firmware: both control servers, power behaviour, IR keymap, channel ranking |
| `05-control4-side.md` | Proxy, `driver.xml`, networking API, power sequencing, minimum OS |
| `08-firmware-reread.md` | The second read of the firmware: what port 4660 really does, PJLink reply details, timing |
| `07-devops-port-plan.md` | What to port from the owner's two other driver projects, and the setup sequence |

(`06` was the LAN probe. Its report holds addresses and is kept outside the repository.)
