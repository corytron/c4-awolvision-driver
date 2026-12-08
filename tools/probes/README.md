# Composer probes: the checks of parts A2 and A3 on the controller

Seven throwaway drivers whose only job is to answer questions about what
Director and Composer do, for part A of the hardware session of
[`v1-design.md` §11.5](../../docs/archive/v1-design-history.md#115-the-hardware-session-of-2026-12-03)
(steps A2 and A3). Each check's question comes from
[`edge-cases-control4.md` §12](../../docs/edge-cases-control4.md#12-composer-checks-that-remain)
(K1 to K12), §11.5 (K13 to K17, K19, PTK1, PTK2, K3's lettered steps, K8, K9
and AFK1) and the three contracts it folds in
([`address-follow-design.md` §13](../../docs/address-follow-design.md#13-checks),
[`power-timing-design.md` §10.9](../../docs/power-timing-design.md#109-checks-115),
[`av-compliance-review.md` §10](../../docs/av-compliance-review.md#10-checks-added-or-changed),
[`icons-design.md` §10](../../docs/icons-design.md#10-the-composer-check-k17)).
This page says, for each one, which probe, action and property serve it, what to
read, and what the answer changes in the contract. Its check sections are written
to be pasted into a brief for the Windows session
([`composer-remote.md`](../../docs/composer-remote.md)).

The probes are separate packages, never part of the real driver: the rule "No
one-off tooling in the driver" ([`CLAUDE.md`](../../CLAUDE.md)). They live
here, outside `src/`, so `tools/build.sh`, `build/manifest.json` and the
Release workflow never see them. Each is installed in a scratch room, used for
one sitting and deleted. **Build every variant before installing any** (V64):
the probes are new drivers, so installing them needs no controller reboot; a
reboot is needed only if an installed package's capabilities change, and no
step of this page changes one.

**Amended 2026-12-06 for 2.0 beta 6's Round 1**
([`follow-enable-design.md`](../../docs/follow-enable-design.md) §3, #77). Two
rules hold for every round on a controller where a device of the real driver
runs, as the house's has since 2.0 beta 1:

- **No K9 bind while a device of the real driver holds UDP 4352.** On such a
  controller never click **K9 Bind UDP 4352** or **K9b Release And Rebind**:
  that device listens on the port for the projector's status messages and a
  moved projector's announcement, and a second bind that succeeded would take
  its datagrams. So K9 (a to c) and AFK1 do not run there (R-b); K16's search
  runs with no probe bound, and its answer reaches the device's own socket,
  which takes an `%2ACKN` from its own projector's address as the projector's
  report, never as a candidate; K3c is an update in place of the net probe of
  its own, not K9's step 5; K8 runs as route 1 on one device (R-c); and the
  live fake does not run (the listener refuses to start beside it anyway).
  Read **Control Ports** on the real device before the round: it ends `UDP
  listen` while it holds the port.
- **K3's second shape is `awol_probe_projector` (R-a).** V48 named
  `awol_probe_tv`; 2.0 ships the `projector` proxy, and the projector probe's
  6001 and connections are the shipped driver's (`build.sh` refuses any drift).
  It runs the base `driver.lua`, so it carries the same K3 and K8 actions. It
  has no refused-port action: warm the controller's ARP entries for A and B from
  the net probe right before (K3's set-up), and if a write to A or B reads `nil`
  throughout its series, warm again and repeat that write once.

## The seven packages

| Package | Composer name (device) | Proxy | Checks | What makes it different |
| --- | --- | --- | --- | --- |
| `awol_probe_net.c4z` | AWOL probe: network (AWOL Probe Network) | none: a combo driver | K1, K2, K3 a to g (and the parked f), K8 (connection list), K9 a to c, K14, K15, K16 | its own `driver.xml` and `driver.lua`; declares the static connection 6001 of [§3.3](../../docs/v1-design.md#33-connections): TCP 4352 and 4660, `auto_connect`, `monitor_connection`, `keep_connection` and `keep_alive` False, `suppress_connection_events` True, no delimiter |
| `awol_probe_tv.c4z` | AWOL probe: tv proxy (AWOL Probe TV) | `tv` on 5001 | K3 b and d, K4, K5, K6, K8, K12, K13, K19, AFK1, PTK1 | **the base display probe**: the audio frame of [§3.12](../../docs/v1-design.md#312-the-audio-frames-v51-to-v53) (`has_audio`, up/down volume and both mutes True, no level), §3.3's connections (5001, 6001, video 1000 to 1003, audio 3003 (AV In; HDMI 1 to 3 have no audio input since 2.0 beta 5, [#68](../../docs/hdmi-audio-design.md)), Optical Out 4000, room 7000) plus HDMI 2 eARC Out 4001 (class `HDMI`), no icon; the only `driver.lua` of the display probes |
| `awol_probe_projector.c4z` | AWOL probe: projector proxy (AWOL Probe Projector) | `projector` on 5001 | K12, and K3 to K6, K13, K19 if K12 favours it; since 2.0, K3 b and d and K8 route 1 (R-a, above) | the base with the `<proxy>` text `projector` |
| `awol_probe_fallback.c4z` | AWOL probe: fallback frame (AWOL Probe Fallback) | `tv` on 5001 | K13, K19 | the base with `has_audio`, `has_up_down_volume_control`, `has_discrete_mute_control` and `has_toggle_mute_control` False: the fallback frame of §3.12, beside the audio frame |
| `awol_probe_icons.c4z` | AWOL probe: icons (AWOL Probe Icons) | `tv` on 5001 | K17 | the base with the icon pair declared (header and proxy) and `www/` holding the pair and the Navigator group; no `navigator_display_option` |
| `awol_probe_powerdelay.c4z` | AWOL probe: power delay (AWOL Probe Power Delay) | `tv` on 5001 | PTK2 | the base with `<power_command_delay>` and `<power_delay>` 10 in `<config>` |
| `awol_probe_avswitch.c4z` | AWOL probe: AV switch (AWOL Probe AV Switch) | `avswitch` on 5001 | PTK1 (the other device on the path) | an avswitch-proxy device that only logs what Director sends it; four HDMI inputs, one HDMI output and their audio, as the Hue Sync Box driver that runs on this controller declares them |

**Declared deltas.** Every display variant is
[`awol_probe_tv/driver.xml`](awol_probe_tv/driver.xml) with **one** declared
delta (V64), and every display probe runs the base's
[`awol_probe_tv/driver.lua`](awol_probe_tv/driver.lua), which the builder copies
into each package (the net probe has its own). `tools/probes/build.sh` holds the
delta table and refuses a `driver.xml` that differs from the base in anything
else (comments, `<name>`, `<model>`, `<created>`, `<modified>` and `<version>`
aside), a display folder with a `driver.lua` of its own, and an icon declaration
in any probe but `awol_probe_icons` (V55: the other probes are K17's control);
`tools/probes/build.sh --list` prints each probe and its delta. So K12 compares
the proxy and nothing else, K13 and K19 compare the two frames and nothing else,
and K17 compares the icon pair and nothing else. The base itself keeps the real
driver's frame: the builder compares its `<capabilities>` and `<connections>` with
`src/awol_ltv3500/driver.xml`'s and refuses a drift (the four audio flags, the
proxy connection's name and the driver's own `navigator_display_option` of 2.0
aside, which no probe declares:
[`projector-driver-design.md`](../../docs/projector-driver-design.md) F4), so
what K12, K13 and K19 measure is what the driver declares. The projector proxy documents
no capabilities and no binding class, so the tv capabilities and class `TV`
stand in both, as in the one projector driver research note 05 found
([`05-control4-side.md`](../../docs/research/05-control4-side.md) §1.1,
REPORTED).

`awol_probe_avswitch` is the one probe no contract row names. PTK1 asks for "at
least two other devices on the path whose commands are logged with timestamps";
the sources of K4 are Composer's IR-only generic drivers, which log nothing, and
the only avswitch measurement ([`edge-cases-control4.md`](../../docs/edge-cases-control4.md#1-the-facts-everything-below-rests-on)
F16) was of another project's driver. It logs and never answers, and its XML is
the only file of it.

### What every probe keeps

- **It sends nothing to the projector's own address.** Every action that sends a
  packet takes its target from the device's own network binding 6001, which the
  session points at this VM, and refuses while 6001 has no address. The only
  packets that can reach the projector are K16's click-gated `%2SRCH` broadcast
  (a read it answers; it goes to every host of the subnet, the projector among
  them) and, if 6001 is pointed at the projector by mistake, one `%1CLSS ?` read:
  on TCP 4352 the net probe goes past the greeting only when the greeting is the
  VM listener's marker line `AWOL-PROBE-LISTENER`, and if a PJLink server greets
  instead it sends the one read line the house rule on 4352 allows (open, one
  line, read, close), stops and says so in Last Result. K3g's one-shot connect
  is made on TCP 4660 and writes nothing, so a misaimed 6001 gets a connection
  that sends it nothing. Wake-on-LAN goes to the documentation MAC
  `00:00:5e:00:53:01` on port 8096. The display probes make no network call at
  all: on their 6001 they only write, read and clear the address, and never
  connect it. Nothing else of theirs leaves the controller: their only
  messages go to their own proxy (the notifications) and, for AFK1, to the
  other devices of their own driver (only ids the lookups return for their own
  file name: a `GetDevices` entry counts only when its `driverFileName` is that
  file's, and a list longer than 24 ids is refused, nothing sent).
- **Nothing runs by itself.** Adding, starting and updating a probe only log
  what Director calls and says. Every experiment is an action someone clicks,
  one at a time, each with a deadline under a minute. The display probes
  notify the proxy only when a K5 or K19 action is clicked, or when a property
  the session set says so: **ON Answer Delay (s)** (default `Never answer`, the
  silent display K4 needs) and **K19 Mute Echo** (default `Off`). Two
  properties are read at the next late init (AFK1 Send At Late Init, default
  `No`, and AFK1 Late Init Spin (ms), default 0).
- **Nothing persists**: no `PersistSetValue`, no `PersistData`. On
  `OnDriverDestroyed` and `OnDriverRemovedFromProject` every timer is
  cancelled, every socket closed, 6001 disconnected if route A or K3g used it, the
  UDP 4352 server destroyed, the dynamic binding of K3f removed and every room
  listener removed. The one thing sent on destroy is AFK1d's `AWOL_BYE`, and
  only after "AFK1 Arm Send On Destroy" was clicked.
- **Release-style**: packed without `--allowexecute`, the Lua command window
  locked as the real driver locks it, no dev loop, no dev key.
- **Documented calls only.** Each Director call cites its SDK page in a
  comment beside it (the list is in "Calls used" below).

## Building

```
tools/probes/build.sh                 # every probe: build/probes/awol_probe_*.c4z (build all before installing any)
tools/probes/build.sh net icons       # only those (the update-in-place builds)
tools/probes/build.sh --list          # each probe and its declared delta
```

- It packs each probe with the dp3 packager `tools/build.sh` uses (`$DP3`,
  default `~/c4-tools/drivers-driverpackager/dp3/driverpackager.py`), without
  `--allowexecute`; each package holds `driver.xml`, `driver.lua`, `LICENSE`
  and `NOTICE` (the icons probe also `www/`: the Composer pair from
  `src/awol_ltv3500/www`, so it is the pair the real driver ships, and the
  Navigator group from `tools/make_icons.py --navigator --out <scratch>`, never
  a second copy under `tools/probes/`), and is opened again and checked against
  its stage. Hashes go to `build/probes/SHA256SUMS.txt`.
- `<version>` is the number of minutes since 2026-01-01 UTC (or
  `PROBE_VERSION`), so a rebuild **a minute or more later** is newer and
  "Add or Update Driver or Agent…" updates an installed probe in place. K1, K3,
  K9, K17 (steps 3 and 4), PTK2 and AFK1c need such an update; the coordinator
  rebuilds the probe each needs.
- **Update-in-place options** (environment): `PROBE_ICONS=none` builds
  `awol_probe_icons` without its icon declaration (no `<small>`, `<large>` or
  proxy image attributes; `www/` still holds the files: K17 step 4's first build,
  installed before the declaring one and then updated in place with it);
  `PROBE_ICONS_INVERT=1` builds it with its 16 and 32 px palette inverted (K17
  step 3: a visibly different icon over the first build);
  `PROBE_POWERDELAY=none` builds `awol_probe_powerdelay` without its two elements
  and `PROBE_POWERDELAY=N` (0 to 120) with another N (PTK2: install `none`
  first, then update in place with the default 10). The builder proves that each
  option changed that and nothing else: the edited file must parse to the base,
  the declared delta and the option.
- It refuses, **before it stages or packs anything** (so a refusal changes
  nothing under `build/probes/`): a probe name the release uses, a probe under
  `src/`, a `<name>` or `<model>` that is a release driver's or another probe's,
  a `<name>` not starting "AWOL probe: ", a creator other than
  `c4-awolvision-driver`, a symbolic link among its inputs, a probe `driver.lua`
  that names `AllowExecute` with anything but `false` after it, in any spelling
  of the call (`AllowExecute(true)`, `call("AllowExecute", true)`,
  `call(C4, "AllowExecute", true)`, a variable; a check of the text, so a name
  assembled at run time is not found, and no probe builds one), a
  `navigator_display_option` in any probe, an icon declaration outside
  `awol_probe_icons`, a display variant that differs from the base beyond its
  declared delta, a base display probe whose `<capabilities>` or `<connections>`
  differ from `src/awol_ltv3500/driver.xml`'s (but for the four audio flags, the
  proxy connection's name and the driver's `navigator_display_option`: K12, K13
  and K19 are read on that frame), an icons
  probe whose Composer pair is not in `src/awol_ltv3500/www` at 16 and 32 px
  or whose Navigator group `make_icons.py` does not draw at its sizes, and
  **in every package a declared `image_source="c4z"` icon path that is not under
  `www/` in the package**
  ([`icons-design.md` §8.5](../../docs/icons-design.md#85-beside-the-tool): a
  missing icon is silent in Composer and cannot be put right for a device that
  exists; this last one is checked on the packed file, the others on the sources).
  Once staging starts the run removes the packages it is about to build and the
  last `SHA256SUMS.txt`, and if a package then fails (the packager, the check of
  the packed file) it **removes every package of the run**: a failed run leaves
  nothing stale or partial to be served. The probes build at the same time
  (`JOBS` caps it; `JOBS=1` builds one after the other).
- **The variants are checked copies of the base, not generated from it** (V64's
  "generated variants of one source" is met by the check): each variant folder
  holds its own `driver.xml`, and an edit of the base's `driver.xml` is made in
  each of them, or the build names the first difference and refuses.

## Installing

The route of a feature-branch test build ([`CLAUDE.md`](../../CLAUDE.md),
Deploy):

1. The coordinator builds all seven and serves exactly these files:
   `python3 -I tools/serve_install.py --label probes build/probes/awol_probe_net.c4z build/probes/awol_probe_tv.c4z build/probes/awol_probe_projector.c4z build/probes/awol_probe_fallback.c4z build/probes/awol_probe_icons.c4z build/probes/awol_probe_powerdelay.c4z build/probes/awol_probe_avswitch.c4z`
   (the last line `tools/probes/build.sh` prints is this command). It prints the
   URLs, the hashes and the PowerShell for the brief, and stops once each file
   was fetched. The update-in-place builds are served the same way, with their
   own files.
2. The Windows session fetches them into `C:\c4-awol\drivers\probes\`, checks
   every hash and stops on a mismatch.
3. Driver ▸ "Add or Update Driver or Agent…" adds each package to Composer
   (hard to undo; covered by the standing approval). Devices are added from
   the Items pane (search "AWOL probe").
4. A probe is a new driver, so its capabilities load when its device is
   created. No round changes a probe's capabilities: a change would need the
   owner's controller reboot from System Manager
   ([rule 10](../../docs/composer-remote.md#rules-for-the-windows-session)). The
   two frames are two packages for exactly that reason. K3r, the long saves of
   K3e and K10 (a Director start) ride with the owner's next reboot, whenever
   it is, and block nothing.
5. Recording the install with `tools/deploy.py record` is the coordinator's
   call; a probe is not the project's driver.

## The VM listener

K1, K2, K3g, K9, K14 and K16 talk to [`listener.py`](listener.py), on this VM
(standard library; its tests are
[`tools/tests/test_probe_listener.py`](../tests/test_probe_listener.py)).
The coordinator runs it for part A2 only:

```
python3 -I tools/probes/listener.py serve --bind 192.0.2.7 --log-dir local/probes --controller 10.0.2.10
#   ... part A2 ...  then Ctrl-C (or SIGTERM): every socket closed, a count per port logged
python3 -I tools/probes/listener.py send-k9 --to 10.0.2.10        # K9, step 2 (from a second terminal)
```

with the VM's own LAN address for `--bind` and the controller's for
`--controller` and `--to` (the placeholders stand for them here). Every port
has an option (`--pjlink-port`, `--k01-port`, `--refused-port`,
`--silent-port`, `--late-port`, `--search-port`, `--wol-port`) for the tests,
which use 127.0.0.1 and ports the system picks; a real run keeps the defaults
below (and `--late-greeting 6`, but for K14's step 9).

**Ports**:

| Port | Protocol | Behaviour | For |
| --- | --- | --- | --- |
| 4352 | TCP | On accept, sends `AWOL-PROBE-LISTENER` + CR at once. For every line received (ended by CR or LF; empty lines skipped), replies `AWOL-PROBE-REPLY <n>` + CR, `n` counting that connection's lines. Never closes first: closes after the peer's FIN or reset, or after 120 s idle (`--idle`, logged as such). Serves many connections at once. | K1, K2, K14 |
| 4660 | TCP | Accepts, reads and logs; sends nothing; never closes first (120 s idle). | K1, K3g |
| 4361 | TCP | Nothing listens there, so a SYN gets a reset (a refused port). Checked once at start: a connect from the VM must be refused, or the listener does not start. | K14 refused, and the ARP warm-up of K3 |
| 4363 | TCP | Accepts and stays silent, so the client's read waits with nothing read. A FIN or reset from the client is logged with its delays (`fin ... kept for the late greeting`); the socket is kept. `--late-greeting` seconds (6) after the accept it sends `AWOL-PROBE-LISTENER` + CR once and records how the client's stack answers, read each round of the loop (50 ms): `late greeting acked` (nothing of it left unacknowledged, SIOCOUTQ: the client's socket is still open), `late greeting reset` (TCP_INFO's state TCP_CLOSE, or a recv's ECONNRESET: the socket is gone) or `late greeting no answer` within 2 s; then it closes its side. | K14 late close (#55) |
| 4362 | TCP | Listening with backlog 0 and its queue kept full by one connection the listener makes to itself and never accepts, so the kernel drops new SYNs and a connect gets no answer, the technique of [`fake-projector-design.md` §0](../../docs/fake-projector-design.md#0-the-main-choices), item 3. Nothing waits for that filler's handshake: the loop follows it, drops it when another connection took the queue's one place first, and starts another when its SYN was lost. Checked once at start: a connect from the VM must time out within 0.3 s. | K14 silent |
| 4352 | UDP | Logs each datagram with its source and destination; answers nothing. | K9, K16 search |
| 8096 | UDP | The same, and recognises a magic packet (six `FF` bytes, then one MAC sixteen times: 102 bytes), whose MAC it prints with only its last two octets. | K16 Wake-on-LAN |

**Addresses.** Every TCP socket binds the one address `--bind` gives; `''`
and `0.0.0.0` are refused. The two UDP sockets alone bind the wildcard, and
only when `--bind` is not loopback: a datagram sent to the limited broadcast
address reaches only a socket bound to `INADDR_ANY`, and both checks of K16
are broadcasts. They only receive. With a loopback `--bind` they bind
127.0.0.1.

**What it logs**, one line per event, to the terminal and to two new files
under `--log-dir` (the owner's private `local/`, which git ignores), each
created 0600: `probe-listener-<time>-<pid>.log` with the lines as they are,
and `probe-listener-<time>-<pid>-redacted.log` with every address replaced by
a placeholder (`--bind` by 192.0.2.7, `--controller` by 10.0.2.10, any other
by 198.51.100.`<n>`), ready to paste into a public issue. MAC-like text is cut
to its last two octets in both. The form is
`<UTC time to the ms> <proto>/<port> <connection id> <event> <details>`:

- TCP: `accept from <ip>:<port>`; `sent <n> bytes "<text>"` for the greeting
  and each reply; `recv <n> bytes "<text>"` **once per `recv()` call**, so two
  writes a second apart show as two lines and a merged pair as one;
  `line "<text>"`; `fin` or `reset` with the milliseconds since the accept,
  since the listener's last send and since the last byte received (the FIN
  delay K2 and K14 read); `closed`, or `closed by the listener after 120 s
  idle`.
- UDP: `datagram from <ip>:<port> <n> bytes "<text>" to <destination>` (the
  destination tells a directed from a limited broadcast); on 8096
  `magic packet for xx:xx:xx:xx:53:01` or `not a magic packet`.
- `start` with every port bound; `stop` with a count per port; `refused` with
  the reason when it does not start.
- Text escaped: printable ASCII as it is, `\r`, `\n`, other bytes `\xNN`.

**The K9 datagrams**: `send-k9 --to <controller>` sends to that address, UDP
port 4352, from an ephemeral port as the projector's notifications come
(research note 08, R2.4), exactly two datagrams two seconds apart:
`%2LKUP=00:00:5E:00:53:01` + CR, then `%2ACKN=00:00:5E:00:53:01` with no
terminator (the documentation MAC, upper case as the projector writes it).
It prints both. It refuses a target that is not one private IPv4 address,
and any port but 4352 (another only for a loopback target: the tests).

**Guards**: it refuses to start when anything holds one of its ports, and
names the port; the live fake (`tools/fakepj.py serve --live`) holds TCP 4352
and 4660 and UDP 4352 and 8096, so the two never run at once. It only
listens: it answers on its own TCP 4352, greets each connection to its own
TCP 4363 once, and sends nothing else but `send-k9`'s two datagrams. It runs for part A2 only. Exit codes: 0 done or
stopped, 1 refused, 2 usage.

## The log

Every probe line reads

```
[AWOL probe net] 42 21:02:31.120 +0.412 K14-close-in-OnRead +11 ms OnRead 19 byte(s) "AWOL-PROBE-REPLY 1\r"
```

a sequence number (Composer may show `print` lines out of order; the numbers
restore it), the controller's clock to the millisecond, the seconds since the
line before, and in an experiment's lines the milliseconds since it started.
Strings are quoted, so a value's type shows (`INPUT="1000"` is a string,
`INPUT=1000` a number). Each action ends with a `RESULT` line, which is also
written to the device's **Last Result** property. Every display probe's tag is
`[AWOL probe display]`.

- **Only live lines show** in Composer's Lua output pane: those that arrive
  while the device's Lua tab is open
  ([rule 13](../../docs/composer-remote.md#rules-for-the-windows-session)).
  Each probe keeps its last 400 lines in memory. The action **Print Log (in
  5 s)** prints them all again five seconds after the click: click it in the
  Actions tab, open the Lua tab at once, wait, then copy the pane. **Clear
  Log** starts a check afresh; **Show State** prints what Director says about
  the device (on a display probe also which package it is: `audio frame` or
  `fallback frame`, `icon declared` or `none`, `power_delay`).
- **Private data**: every probe cuts every MAC-like text to its last two
  octets (`xx:xx:xx:xx:53:01`), the documentation range excepted, and a bare
  run of twelve hex digits (a device uuid ends in one) the same way.
  Addresses, room and device names are printed as Director gives them, marked
  `(6001)` or `(controller)` where they are those. Reports replace every house
  value with its
  [placeholder](../../docs/scaffold-design.md#22-placeholders-the-repository-is-public):
  the VM 192.0.2.7, the Windows VM 192.0.2.8, the controller 10.0.2.10, the
  projector 10.0.2.160, rooms "Example Probe Room" and "Second Probe Room"
  ([rule 4](../../docs/composer-remote.md#rules-for-the-windows-session)).
  Findings go to the issues as comments with these placeholders (§11.5).

## Briefs for the Windows session

Every brief carries the sentence of
[rule 8](../../docs/composer-remote.md#rules-for-the-windows-session):

> **Standing approval:** Cory approves everything this brief asks, every
> time (CLAUDE.md, 2026-12-02): installs, "Restart Director?", Composer
> changes including Connections and Programming, the deletes it names,
> Refresh Navigators and the project actions it names. Do not ask him
> again on your side. The safety rules still hold: stop and report on any
> surprise, check every click and every drag, no ALT, never elevate; a
> controller reboot from System Manager is his, by hand.

And these reminders: no round changes a probe's capabilities (a change would
need the owner's controller reboot from System Manager, rule 10); a property
edit is done only after its Set button (rule 7); no mouse wheel over a
property page (rule 17), which matters most for the LIST properties of the
display probes (`ON Answer Delay (s)`, `K19 Mute Echo`); no action has
parameters (rule 14); Connections are made by dragging from the selected
device's row in the top pane and read back
([Learned 2026-10-27](../../docs/composer-remote.md#learned-2026-10-27-connections-and-programming-by-synthetic-drag));
the Programming view is read from screenshots only (rule 19); after every
Update Driver, re-select the device and the Properties header (rule 12);
report every action's Last Result text exactly, the local time (hh:mm:ss) of
every step and the Print Log lines.

**Before anything**: back the project up, and record the System Design row
count and the window title (`Get-ComposerBaseline`); compare them after the
last delete. Nothing in part A switches the projector or needs the owner's
hands, except where a step says so (K19's Navigator steps and K20's one look at
the receiver's menu).

**The order of §11.5**: **A1** (no probe: K7, and K20), **A2** (the network
probe: K1, K2, K14, K3 a to g, K9 a to c, K8's connection list, K15, K16; about
40 minutes, estimated), **A3** (the display probes, in this order: K12, K4,
PTK1, PTK2, K5, K6, K13 on both frames, K17, K19, then K8 and AFK1 with two tv
devices, and K3 on the tv probe's 6001; about 90 minutes, estimated). PTK1 cannot
run before K4 has.

## Part A1: no probe

- **K7** ([`edge-cases-control4.md` §12](../../docs/edge-cases-control4.md#12-composer-checks-that-remain)):
  read the stock device on the house, nothing changed: its Connections ▸ Network
  row (address, state), the row's right-click menu (read, Escape), Tools ▸
  Network Tools (its colour), its properties, and Copy All of every script that
  names it. Note its **driver file name**: K8's last step needs it.
- **K20** ([§11.5](../../docs/archive/v1-design-history.md#115-the-hardware-session-of-2026-12-03)):
  read the Denon driver's model string and its connections (which receiver HDMI
  output is bound to the projector's input) in Composer. One look by the owner
  at the receiver's menu for the HDMI output set for ARC or eARC, changing
  nothing; the session also records whether the menu or the Denon driver's
  connection names its HDMI as eARC or as ARC only. This is not a probe check:
  it reads what the eARC output 4001 of the display probes (K13) would meet.

## Part A2: AWOL Probe Network

**Set-up.** The coordinator starts the VM listener (`listener.py serve`, above), then serves the packages.
The session installs them, creates the room **Example Probe Room**, adds
**AWOL Probe Network** to it, opens its Lua tab and reads its properties:
Probe says `awol_probe_net version <n>: checks K1 K2 K3 K8 K9 K14 K15 K16`,
UDP 4352 Listener says `not bound`. It also has three addresses ready, from
the brief: **A** the VM (192.0.2.7), **B** the Windows VM (192.0.2.8, nothing
listens there) and **C** an address no host holds (the brief says which), and
**the MAC of A and of B** (the last two octets are enough: the probe prints
`xx:xx:xx:xx:..:..`).

### K1: does Director connect a static connection whose flags are all False?

1. Note the time. Connections ▸ Network: set the probe's **Projector
   Network** (6001) address to the VM (192.0.2.7). Note the time again.
2. Wait 60 s with the Lua tab open. Tools ▸ Network Tools: read the probe's
   rows (ports 4352 and 4660: state and colour); screenshot.
3. **Update in place**: the coordinator serves a rebuild
   (`tools/probes/build.sh net`, a minute or more after the first build);
   install it with "Add or Update Driver or Agent…" (hard to undo). Note the
   time; re-select the device (rule 12).
4. Wait 60 s. Network Tools again.
5. **Print Log (in 5 s)**; copy the pane.

**Read**: the probe's `OnNetworkBindingChanged`, any `OnConnectionStatusChanged`
or `ReceivedFromNetwork`, the `OnDriverDestroyed` / `OnDriverInit` /
`OnDriverLateInit DIT_UPDATING` lines; the Network Tools rows; and, on the
VM, the listener's TCP 4352 and 4660 lines at the noted times. Expected: no
connection at all.

**Means** ([V4](../../docs/v1-decisions-a.md#2-decisions), 6001's row of §3.3): no
connection, so route C stands and 6001 declares 4352 and 4660 as written. A
connection to 4352 that the probe did not make (EC N7): 6001 declares TCP
4660 only, decided before release, and the driver still never uses
Director's socket. A connection to 4660 alone is harmless (4660 serves each
client on its own thread) and is recorded.

### K2: how does a transaction close?

6001 stays at the VM. For each action, wait until Last Result changes and
copy it.

1. **Clear Log**.
2. **K2 Route A: NetDisconnect from a timer** (`NetConnect`, the greeting,
   one line, the reply, `NetDisconnect` from a 1 ms timer).
3. **K2 Route A: NetDisconnect inside ReceivedFromNetwork** (the same, the
   disconnect made inside the callback that read the reply).
4. **K2 Route C: CreateTCPClient, Close from a timer** (connect, greeting,
   one line, reply, `Close` from a 1 ms timer).
5. **Print Log (in 5 s)**; copy.
6. **K2 Binding Status: online**; Network Tools: the row's state and
   colour. **K2 Binding Status: offline**; Network Tools again.

**Read**: for each route, `ONLINE` and `OFFLINE` with their times, the bytes
in each direction, the line `OFFLINE <n> ms after the reply` in Last Result;
on the VM, each connection's `line`, and its `fin` (or `reset`) delay after
the listener's reply. The Network Tools row after each `SetBindingStatus`.

**Means** (V4, [EC §3.1](../../docs/edge-cases-control4.md#31-keeping-director-off-tcp-4352)):
- Route A connects with the flags False, `ONLINE` comes and the FIN follows
  the timer's `NetDisconnect` within about 100 ms: route A is a usable
  second back end for `common/tcp_tx.lua` should K14 fail. No connect, no
  `ONLINE`, or no FIN: route C only.
- The FIN after `NetDisconnect` inside the callback comes late or only with
  the next connection (as on the Hue project's dynamic bindings, EC F10):
  "close from a timer, never inside a network callback" holds for route A.
- Route C's FIN follows its `Close` within about 100 ms: it closes as
  `tcp_tx` expects.
- `SetBindingStatus` changes the row on a binding Director never connected
  (EC N9): the driver drives Composer's indicator. It does not: the Status
  property is the only indicator, and the manual says so.

### K14: the TCP client on OS 3.4.3

*(2026-12-06: the owner dropped #55, closed as not planned before steps 7 to 9 ran. Those steps, checklist step
69, are optional from then on: they stay here for anyone who wants to measure whether a `Close(false)` from a
timer keeps the socket, and no release waits on them. #55's cause stays assumed until they run.)*

1. **Clear Log**.
2. **K14 Close inside OnRead (ReadUntil with a function)**: `nodelay` set
   before `Connect` and again after `OnConnect`, each line read through
   `ReadUntil` with a function, `Close` called inside `OnRead`.
3. **K14 Two Writes 1 s Apart**: after the greeting, one line at once and a
   second 1000 ms later, each read back.
4. **K14 Refused Port (4361)**: a connect to the VM's refused port.
5. **K14 Silent Port (4362), cancel at 3 s**: a connect nothing answers,
   closed (cancelled) after 3000 ms, the `CONNECT_MS` of §6.4.
6. **K14 Silent Port (4362), wait 45 s**: the same, cancelled only after
   45 s, to see whether the stack gives up first.
7. **K14 Late Port (4363), Close(false) at 3 s** (#55, the leading
   hypothesis of the held PJLink session; optional since 2026-12-06,
   above): a connection the VM listener
   accepts and leaves silent; `ReadUntil` with a function pending and nothing
   read, the client is closed with `Close(false)` from a timer 3000 ms after
   `OnConnect`, as build 50's greeting deadline closed it. Nothing is written.
   The listener greets the connection 6 s after its accept and records how
   the controller answers. Wait for the `RESULT` line (about 10 s).
8. **K14 Late Port (4363), Close(true) at 3 s**: the same with `Close(true)`.
9. Only if step 7 shows no FIN: the coordinator restarts the listener with
   `--late-greeting 3` and the session clicks step 7 again, so the Close and the
   greeting land at the same moment.
10. **Print Log (in 5 s)**; copy.

**Read**: what `Option("nodelay", true)` returned before `Connect` and after
`OnConnect`; what `Write` returned; each `ReadUntil function, call <n>: <m>
byte(s) buffered` line; the `Close` line and every callback after it;
`GetDeviceMAC(6001)` at the end of each exchange; for 4361 the `OnError` code,
message and milliseconds; for 4362, anything before the cancel and the
`OnError` after it. On the VM: the FIN delay after the reply for step 2
(compare K2 route C, closed from a timer), and for step 3 two `recv` lines
about 1000 ms apart, never one holding both lines. For steps 7 to 9: what
`Close` returned and every callback after it (the `RESULT` line lists them),
and on the VM, for each 4363 connection, the `fin` line (with its delay after
the accept, about 3000 ms if the Close took effect) or none, then
`late greeting acked`, `late greeting reset` or `late greeting no answer`.

**Means** (V4, [§6.4](../../docs/v1-wire-state.md#64-constants-and-switches-configlua)):
- `Write`, `ReadUntil` with a function and `Close` work: route C is settled
  for OS 3.4.3 and `common/tcp_tx.lua` stands as built. The client cannot
  write or read: the route A back end of `tcp_tx` (V4), if K2 allows it.
- The FIN after a `Close` inside `OnRead` is as prompt as after the timer's:
  `CLOSE_FROM_TIMER` stays false. Later: it becomes true.
- 4361 brings `OnError 111` at once: `refused` as `tcp_tx` maps it. 4362
  brings nothing before the cancel: the `CONNECT_MS` deadline is the only
  signal and 3000 stays; the code after the cancel is the late `OnError`
  `tcp_tx` ignores. If the stack reports by itself before 45 s, its code and
  time are recorded and `unreachable`'s mapping checked against them.
- `Option` answers before `Connect`: `tcp_tx` sets `nodelay` there, as
  written. It fails there but works after `OnConnect`: `tcp_tx` moves it
  into `OnConnect`.
- Two `recv` lines: one frame per `Write` holds (V6, AC5).
- `GetDeviceMAC(6001)` answers right after an exchange: V16's learning by
  ARP works as designed (the VM's MAC here, cut to two octets).
- Steps 7 and 8, the late port (#55, [`projector-driver-design.md` §11](../../docs/archive/projector-driver-design-betas.md#11-beta-3-2026-12-05-55-then-52)
  G1): a `fin` about 3000 ms after the accept, then `late greeting reset`:
  that `Close` releases the socket, the assumed cause of #55 is ruled out and
  the path that held the session is still unknown (#55 stayed open for it
  until the owner dropped it on 2026-12-06). No
  `fin`, then `late greeting acked`: the controller kept the socket, the
  hypothesis holds for that `Close`, and the beta 3 transport (which never
  closes a PJLink connection with nothing on it, and closes a lined one with
  flush) is the fix. A `fin` but `late greeting acked`: the controller only
  half-closed; a projector reads the FIN as the end, so the thread is freed.
  Step 8 against step 7 says whether flush changes any of it. A callback after
  the `Close` (an `OnRead` of the greeting, an `OnDisconnect` at the listener's
  close) means Director still serves a client Lua closed.

A silent *address* (no host at all, as an unplugged projector may look) is
not served: the probe aims only at the binding's address, which is the VM.

### K3: an address change, and the driver's own address write (a to g)

The steps of
[`address-follow-design.md` §13.1](../../docs/address-follow-design.md#131-k3-strengthened-what-a-drivers-address-write-does-awol_probe_net).
The probe's actions: **K3 Set Address** (`SetBindingAddress(6001, K3 New
Address)` with no `NetConnect`, as the driver will), **K3 Clear Address**
(`SetBindingAddress(6001, "")`), **K3 Read Address** (one read of 6001's
address and MAC into Last Result), **K3 Set Address + Connect** (K3g) and the
property **K3 New Address** (the address to write; set it, then Set, rule 7).
After every write the probe prints `GetBindingAddress(6001)` and
`GetDeviceMAC(6001)` at **0, 0.5, 1, 2, 3 and 6 s** and puts the series in Last
Result (`reads 0.0s <address>/<mac> 0.5s ...`); every
`OnNetworkBindingChanged` is logged with its reads and again 2 s later.

**Set-up.** The controller must have an ARP entry for A and for B, or
`GetDeviceMAC` has nothing to answer with: with 6001 at A click **K14 Refused
Port (4361)** (a connect nothing answers, harmless), then with 6001 at B the
same click, then set 6001 to A again. (C has no host and must stay without an
entry. On B the click may end at its 10 s deadline, nothing answers there: the ARP
entry is what is wanted.) Click **Clear Log** before each lettered step.

| Step | What to do | What to read |
| --- | --- | --- |
| **K3a** what an edit sends, and whether it always sends one | Connections ▸ Network: edit 6001 from A to B, back to A, then to C, then clear it. Wait 3 s after each edit, noting the time | each `OnNetworkBindingChanged` (none, one, or `false` then `true`) with its `GetBindingAddress` read and the read 2 s later |
| **K3b** a write on an addressed binding, and whether `GetDeviceMAC` tracks it | Set 6001 to A. Then **K3 New Address** = A, B, A, B, then C, then A, each with Set and a click of **K3 Set Address**, waiting for the Last Result series (6 s) each time. After the sequence, reselect the device and read Connections ▸ Network; close and reopen the page and read it again | the series after each write. **The tracking condition**: at about 1.5 s after the write (the `ARP_LAG_MS` to be measured, so also at 0.5, 1, 2, 3 and 6 s) the MAC read equals the new host's MAC at every write to A or B, and is `nil` after the write to C; a stale answer shows the old host's MAC. What Connections ▸ Network shows, after a refresh |
| **K3c** survival of an update | The update in place that K9 asks for (step 5) is this step's; where K9 does not run (the rule at the top), an update in place of its own: a new `tools/probes/build.sh net` at least a minute after the last, served alone, then re-select the device and **Print Log (in 5 s)** | the address afterwards, and the `OnDriverLateInit DIT_UPDATING` line's `6001 address` |
| **K3d** a write on an unaddressed binding, clearing, and the cycle | Clear 6001 on Connections ▸ Network. **K3 Set Address** (A) into the empty binding; read the series and the page. **K3 Clear Address**; read the series (`nil` or empty) and the page. Then the **cycle**: write A, **K3 Clear Address**, write B, **K3 Clear Address**, write A, each with its series and the page | whether the empty binding takes a write, whether `""` clears it, and whether a write after a clear works or inherits the old address, its MAC or its connection (the Hue project saw a cleared dynamic id, addressed again, inherit or ignore, EC F10) |
| **K3e** Composer's stale copy | After a driver write (A, say), set **another property** of the probe (K3 New Address is the only writable one: Set it to another value) and save the project (File ▸ Save only, no project load); open and close the Network page with Cancel; **K3 Read Address** after each. Added: a Composer session opened before the write saves 1, 5 and 30 minutes later (the 5 and 30 minute saves ride with K3r; do the 1 minute one) | whether the address reverts, and how long after the save |
| **K3f** (parked, blocks nothing) a dynamic binding for ARP before the write | **K3 New Address** = A, **K3f Create Dynamic Binding** (`CreateNetworkConnection(6900, A)`; no connection is made); then **K3f Set Dynamic Address** with B, A, C in turn. Never cleared. At the end **K3f Remove Dynamic Binding** | `GetDeviceMAC(6900)` at 0, 1 and 3 s after each |
| **K3g** what the omitted `NetConnect` costs | 6001 at A (the VM, so the connect meets the listener). **K3 New Address** = A (or B), then **K3 Set Address + Connect**: the write of K3b followed by one `NetConnect(6001, 4660)` and one `NetDisconnect` 1 s after `ONLINE` (5 s after the connect if none came). **Nothing is written on 4660** (the listener accepts there and sends nothing; 4352 is not touched, so a misaimed 6001 gets a connection that sends nothing) | compare the page, `GetDeviceMAC` and the callbacks with K3b's; Last Result says when `ONLINE` and `OFFLINE` came and what `GetDeviceMAC` read at the end; on the VM the listener's `accept` and `fin` lines on 4660. Use A: B and C have no listener, so there is no `ONLINE` and the exchange ends at its 5 s |
| **K3r** (parked with K10) a Director restart or a boot | after the owner's next controller reboot | the address, and the `DIT_STARTUP` late-init line |

**Means** (the table of address-follow §13.1, abridged):

| K3 shows | The contract does |
| --- | --- |
| the write reads back, the page shows it after a refresh, **and `GetDeviceMAC` tracks** (the read at `ARP_LAG_MS` is the new host's MAC at every write and `nil` for an address with no host) | `ADDRESS_FOLLOW` may be true; `ARP_LAG_MS` and `WRITE_READBACK_MS` are set from the measured lag; this controller software goes into `MEASURED_OS` (only if the tv probe's 6001 agrees, below) |
| the write reads back but the page does not show it (even after a refresh), or has no effect | `ADDRESS_FOLLOW` and `ADDRESS_ADOPT` false (AF10(c)) |
| `GetDeviceMAC` answers the old address's MAC for N seconds, then the new one | `ARP_LAG_MS` is 1.5 times N; N above 4 s is the next row |
| `GetDeviceMAC` never follows the write, or answers stale | AF10(d): `ADDRESS_FOLLOW` and `ADDRESS_ADOPT` false; K3f names a later route |
| the write reverts at an update or a restart | `WRITE_SURVIVES` false (AF10(b)); the reconcile re-applies after re-verification |
| the empty binding takes a write, `""` clears it **and the cycle works** | `ADDRESS_ADOPT` may be true; the adoption undo is the clear |
| the empty binding takes a write, but `""` does not clear, or a write after a clear does nothing or inherits | the undo never clears; a stopped device is re-addressed by the dealer only |
| the empty binding does not take a write | `ADDRESS_ADOPT` false; following stays |
| Composer reverts the address within seconds of a save | `REVERT_MS` is the shortest window that covers it, at most 30 s; no revert: 0 |
| K3g shows the page or `GetDeviceMAC` need a `NetConnect` | every write ends with the one-shot `NetConnect` and `NetDisconnect`; V4 is amended; departure AF-D1 is withdrawn |
| K3a shows no callback, one, or false then true | no change: the compare of AF2 and the re-read before a write cover all three |

### K8: can the driver see another device's connection?

1. **Clear Log**; **K8 List Network Connections**; **Print Log (in 5 s)**;
   copy (names and addresses replaced by placeholders).

**Read**: the entries (device id, binding id, address, state, type), the one
marked `this probe`, and whether the stock AWOL device's 6001 appears with
the projector's address and a state (1 while Director holds its socket).

**Means** (EC L10, M1): it appears with address and state: the driver can
detect another device at its address and report it, as EC M1 decides. It
does not: no detection in v1, and the manual says to disarm the stock
device first (EC M2). The strengthened K8 (which devices of one driver a
driver can list) is the tv probe's, in part A3.

### K9: can a driver listen on UDP 4352, and what does a second device meet? (a to c)

**Not on a controller where a device of the real driver holds UDP 4352** (the
house, since 2.0 beta 1): the rule at the top of this page. There no step of
this section runs.

1. **Clear Log**; **K9 Bind UDP 4352**. Read Last Result (`PortInUse(4352)`
   before, `CreateServer`'s answer, `PortInUse` after) and the UDP 4352
   Listener row.
2. On the VM, the coordinator runs `python3 -I tools/probes/listener.py send-k9 --to <controller>`.
3. **Print Log (in 5 s)**: two `OnServerDataIn` lines, from the VM's
   address and an ephemeral port, the first ending `\r`, the second with no
   terminator (**K9c**: each arrives whole, with the sender's address and port).
4. Leave it bound for K16, and for **K9a** and **K9b**:
   - **K9a**: add a **second** AWOL Probe Network in Example Probe Room while
     the first holds UDP 4352. On the second **K9 Bind UDP 4352**: read
     `PortInUse` before and after and `CreateServer`'s answer (the failure text
     MD3 relies on), and **whether a second bind succeeds anyway**. Then the
     coordinator runs `send-k9` again: which of the two devices' logs holds the
     two datagrams (MD10).
   - **K9b**: on the first device **K9b Release And Rebind**: `DestroyServer`, then
     `CreateServer` again at 0, 250, 500, 1000 and 2000 ms, `PortInUse` each
     time, ending bound if one works; Last Result says how long the port took
     to come free, or that it did not within 2 s. (The two-device form of the
     same question: click **K9 Release UDP 4352** on the first device and **K9 Bind
     UDP 4352** on the second as quickly as the session can, and record the
     seconds between the clicks.) Delete the second device afterwards.
5. **Update in place** (a new `tools/probes/build.sh net` a minute after the
   last; hard to undo). Re-select the device. The UDP 4352 Listener row reads
   `not bound`; Connections ▸ Network shows 6001's address (K3c's reading).
   **Print Log**: `OnDriverDestroyed DIT_UPDATING: releasing … DestroyServer(4352)`
   and `OnDriverLateInit DIT_UPDATING; 6001 address …`.
6. **K9 Bind UDP 4352** again, then **K9 Release UDP 4352**.

**Means** ([V18](../../docs/v1-decisions-a.md#2-decisions)): `CreateServer` true and
both datagrams delivered whole, with the sender: `LISTEN_UDP` stays true and
no delimiter is right. `CreateServer` false (and `PortInUse` true before: the
port is another driver's, EC X3): `LISTEN_UDP` false, polling only, Status
says so. K9a: a second device's bind fails with a text the driver can read, and
only the first device hears the datagrams: the hub of
[`address-follow-design.md` §8](../../docs/address-follow-design.md#8-several-devices-and-the-one-udp-4352-port)
is needed and its election is right; the second bind succeeds and both hear, or
only one does, which one: two hubs can happen and the election yields (MD10).
K9b: `DestroyServer` frees the port at once (the first try works): the hub's
`HUB_RETRY_MS` can be short; it frees it only after some seconds, or never: the
retry schedule is that long, and the finding goes to the issue. The second bind
fails after the update: `DestroyServer` in `OnDriverDestroyed` did not free the
port; the driver's hourly retry covers it.

### K15: MD5 on OS 3.4.3

1. **K15 Digests and MD5**; read Last Result; **Print Log (in 5 s)**.

**Read**: `GetSupportedDigests()` (names and sizes), the seven RFC 1321
vectors through `C4:Hash("MD5", …, HEX)`, each `as RFC 1321` or not, the case
of the hex, and the call without options.

**Means** (V22): MD5 listed and seven of seven right: the driver uses
`C4:Hash` on this controller (`common/md5.lua` stays as the fallback, and is
tested). Not listed, or wrong: `common/md5.lua`. Upper-case hex: the driver
lower-cases the digest (PJLink wants lower case), which it does in any case.

### K16: Wake-on-LAN and the search broadcast leave the controller

UDP 4352 is still bound from K9 (bind it again if not), except on a
controller where a device of the real driver holds the port (the rule at the
top): there no probe binds the port, before or for this check. The VM's
listener sees the search all the same; an answer goes to that device's socket,
not to the probe, so step 2's probe log stays empty, and step 3 is skipped.

1. **K16 Wake-on-LAN to port 8096**: two magic packets for
   `00:00:5e:00:53:01`, with and without colons, 500 ms apart. On the VM: two
   `magic packet for 00:00:5e:00:53:01` lines on UDP 8096, from the
   controller, and their destination address.
2. **K16 Broadcast SRCH to port 4352**: one `%2SRCH` + CR. On the VM: one
   datagram on UDP 4352 from the controller and an ephemeral port. In the
   probe (**Print Log (in 5 s)**): any `OnServerDataIn` that answers it, from
   the projector (`%2ACKN=xx:xx:xx:xx:..:..`, the projector's address shown as
   10.0.2.160 in the report) or from anything else.
3. **K9 Release UDP 4352**.

This search is the one packet of part A that is meant to reach the projector: a
read it answers (§11.5; the other, a `%1CLSS ?` read, only if 6001 is misaimed). The magic packets reach every device on the LAN and wake
none: no device has the documentation MAC.

**Means** ([§5.5, §5.6](../../docs/v1-wire-state.md#55-wake-on-lan)):
`SendWOL` with a port argument sends the 102-byte packet on 3.4.3, in both
MAC spellings: `projector/wol.lua` as built (ports 9 and 7 in a release).
Nothing reaches the VM: the finding goes to the issue before any wake test.
`SendBroadcast` reaches the LAN: Find Projector as built; the projector's
`%2ACKN=` reaching the probe's 4352 listener shows the search reply's path
to the controller (C12 and H2 then read it on the unit). **K16 is a hard
dependency of every search (V50):** if the datagram does not reach the VM, the
discovery ladder and its triggers T2 to T5 are off and discovery rests on the
passive `%2LKUP` alone.

### After part A2

1. Connections ▸ Network: clear 6001's address. **Print Log (in 5 s)**: one
   `OnNetworkBindingChanged … bound=false`; the VM shows no connection.
2. Delete **AWOL Probe Network** (hard to undo).
3. The coordinator stops the listener (Ctrl-C) and posts its redacted log to the issue.

## Part A3: the display probes

**Set-up** (Connections changes and new devices, all hard to undo and all
deleted at the end). Install every display package first (all seven were fetched
together). Three scratch rooms: **Example Probe Room**, **Second Probe Room** and
**Projector Probe Room**.

1. In **Example Probe Room**, read the room's Video End Point and Video
   Audio End Point.
2. Add **AWOL Probe TV**. Read the room's two end points again (K6 and K12:
   does a `tv`-proxy device take them by itself?). If it is not the Video End
   Point, make it so; note how.
3. In **Projector Probe Room**, read the two end points, add **AWOL Probe
   Projector** and read them again (**K12: the room's default video end point
   for each proxy**, the room holding nothing else).
4. Add two generic video sources from Composer's database (IR-only Blu-ray
   or media-player drivers), renamed **Probe Source A** and **Probe Source
   B**, to Example Probe Room. Bind A's HDMI out to AWOL Probe TV's **HDMI 1**
   and B's to **HDMI 2**, from the sources' rows in the top pane; read both
   back.
5. Open AWOL Probe TV's Lua tab and keep it open while sources are picked.
   Then **Print Log (in 5 s)**: the lines since the add, among them anything
   the proxy sent at start (`GET_DEFAULT_INPUT`, say).

Sources are picked on a Navigator the session can reach, as in the Hue
project's P9; if it has none, it says so and the coordinator asks the owner
for that step (K19 above all needs one).

### K12: `tv` or `projector`?

1. Screenshot and read, for each probe: its item and icon in the System
   Design tree, its tabs and Properties rows (beyond the probe's own rows
   (Probe, Last Result, Second Room ID, ON Answer Delay (s), K19 Mute Echo, K3
   New Address, K8 Other Driver File, AFK1 Send At Late Init, AFK1 Late Init Spin
   (ms): any page or row the proxy adds), its Connections (the top pane), the
   room's end-point lists (are both offered?), and in Programming (screenshots
   only, rule 19) its events, commands, conditionals and variables.
2. **Show State** on each, then **Print Log (in 5 s)**: the first line names
   the package and its proxy (`proxy tv` or `proxy projector`).
3. On the Navigator: Example Probe Room's Watch list and Devices list, and
   each probe's control screen (which buttons it offers, with no
   `<transports>` declared). What the volume and mute controls look like (they
   are declared in the audio frame: K19 reads them in detail).
4. **The default end points** (set-up steps 2 and 3): what the room's Video End
   Point and Video Audio End Point became for each proxy.

**Means** ([V2](../../docs/v1-decisions-a.md#2-decisions), V30, owner question Q10):
`tv` stays unless `projector` shows something the owner values and costs
nothing `tv` gives; the differences go to Q10 for his answer, before the
first device exists on the house. A projector probe that Composer shows
broken (its `TV`-class binding refused) settles it for `tv`. Buttons either
proxy shows without `<transports>` feed V30 with G1. A room whose video end
point does not default to the new device for one proxy is a finding for A1 and
A34.

### K4: what a display endpoint receives from a room

AWOL Probe TV is the Video End Point (**ON Answer Delay (s)** stays `Never
answer`: the probe never answers, so this shows what a room sends a display that
stays silent). **Clear Log**; then each step, 20 s apart, noting the time and
how it was picked:

- **a.** Watch Probe Source A. **b.** Watch Probe Source B.
- **c.** Listen: a source the room's Listen list offers, if any (skip and say
  so if none).
- **d.** Room Off. **e.** Room Off again.
- **f.** Watch Probe Source A, then Room Off within 3 s.

**K4 Summarize Proxy Commands**; **Print Log (in 5 s)**; copy.

**K4b.** Create **Second Probe Room**; make AWOL Probe TV its Video End
Point too (read what Composer allows). Set AWOL Probe TV's **Second Room
ID** to that room's Device ID (Composer's tooltip, rule 11), with Set;
**K5 Watch Room Variables**. Then: Watch A in Example Probe Room, Watch B in
Second Probe Room, Room Off in Example Probe Room, Room Off in Second Probe
Room. **Print Log (in 5 s)**.

**K4c (the extension: a display turned off outside Control4).** Set **ON Answer
Delay (s)** to `0` (the probe now answers an `ON` at once), Watch Probe Source A
(the room is on and the probe has told Director so), then **K5 Notify OFF** (the
projector turned itself off outside Control4), wait 10 s, then Watch Probe
Source B. **K4 Summarize Proxy Commands**; **Print Log (in 5 s)**. Set **ON
Answer Delay (s)** back to `Never answer`.

**Read**: every `ReceivedFromProxy` line in order with its gap (`+<n> ms
after the previous one`) and its parameters: `ON`, `OFF`, `SET_INPUT`
(`INPUT`, `OUTPUT`, `PREV_DEV_LIST` and their types: **the key spelling is the
point**), `CONNECT_OUTPUT`, `DISCONNECT_OUTPUT`, **whether `PASSTHROUGH` is ever
sent to a `tv` device** (the summary counts it and the log says `K4 PASSTHROUGH
received`), anything else; whether a burst comes twice; and, for K4b, the room
variable lines. **For K4c**: after the source pick, does the probe receive `ON`
again with `SET_INPUT`, or `SET_INPUT` alone (a lone `SET_INPUT` is A92's case)?

**Means** ([EC §4](../../docs/edge-cases-control4.md#4-the-room-and-the-proxy),
R1, R3, R5, R12; A92): the commands, their order (`ON` before or after
`SET_INPUT`) and duplicates become the cases of `power_spec.lua` and
`proxy.lua` (one `SET_INPUT` per path or two, for video and audio); the second
`SET_INPUT` key spelling; `CONNECT_OUTPUT` in `LOG_ONLY` or not; `PASSTHROUGH`
inert or removed (§4.16). Room Off's sequence decides how `DISCONNECT_OUTPUT`
and `OFF` are read. Nothing resent while the display stays silent confirms that
the driver owns every retry (R3). K4b shows what a display shared by two rooms
receives; the driver obeys each command and adds no pathing logic either way
(R12). K4c: a lone `SET_INPUT` arriving while the display is off is the case
A92's "keep the wake" covers.

### PTK1: what a held ON moves, and whether a Room Off still reaches the others

[`power-timing-design.md` §10.9](../../docs/power-timing-design.md#109-checks-115):
**it cannot run before K4 has.** The device under test is AWOL Probe TV; its
property **ON Answer Delay (s)** (`Never answer`, `0`, `15`, `45`, `90`) makes it
answer a Director-sent `ON` with the `ON` notification after N seconds, an
`INPUT_CHANGED` after it for a `SET_INPUT` (held until after the `ON`, as the
real driver will), and an `OFF` notification at once for an `OFF`, which also
cancels a wait in progress. Never an action click.

**Set-up** (a fresh scratch room, **Example Probe Room** emptied of the K4 sources
or a new **Path Probe Room**): AWOL Probe TV is the Video End Point; **AWOL Probe
AV Switch** sits between Probe Source A and the TV (A's HDMI out to the switch's
**HDMI 1**, the switch's **HDMI Out** to the TV probe's **HDMI 1**); **AWOL Probe
Projector** is a second logging device: the room's Video Audio End Point if
Composer will make it one (if it will not, the session says so and runs with the
switch alone, and the finding records that only one other device was observed).
All three only log, with timestamps; each keeps its Lua tab open.
**K5 Watch Room Variables** on the TV probe (variables 1000 and 1010 and the
others). A throwaway programming line on each power-looking event K12 listed
(screenshot only, rule 19), deleted afterwards.

For each N in **0, 15, 45, 90**, in this order (set the property with Set,
rule 7, and note the time):

1. **Clear Log** on the three devices. Room off. Pick Probe Source A on the
   Navigator (note the second). **Record**: Navigator's Watch screen, the Devices
   list row of the TV probe, room variables 1000 and 1010 (do they follow the
   `ON` notification or the pick?), whether the throwaway lines fire, and the
   time the TV probe's `ON` notification went (its log says `PTK1 ON answer +N
   ms after the command`).
2. After N + 10 s: **K4 Summarize Proxy Commands** and **Print Log (in 5 s)** on
   all three.
3. **For N = 15, 45 and 90 only, a second run: Room Off at N/2 seconds** (7.5,
   22.5 and 45 s after the pick): Clear Log, room off, pick Source A, and at N/2
   Room Off from the Navigator. Record: does the TV probe receive an `OFF`? Do
   the switch and the projector probe? Does the room's state, and what the TV
   probe says (`PTK1 OFF received … the pending ON answer is cancelled`), agree?
   Wait N + 10 s: no late `ON` must come. Print Log on all three.
4. Set **ON Answer Delay (s)** back to `Never answer`.

**Read**: the timestamps of every command the TV probe, the switch and the
projector probe received (does Director send the others `ON`, `CONNECT_OUTPUT`
and `SET_INPUT` at once, or wait for the TV probe's `ON`?), what Navigator and
Composer show during the hold, and whether the `OFF` of the second run arrives
everywhere.

**Means** (V39, whose three outcomes decide what ships): the `ON` notification
arrives N s after its command **and** a Room Off at N/2 delivers `OFF` to the
probe and to the other devices: `Power On Delay (s)` is safe; if the hold also
moves nothing (the others did not wait, the room did not follow the late `ON`)
it ships as display-only, if it moves the chain it ships as built (outcome 1 or
2 of the table after V67); an `OFF` skipped for a device Director believes off,
a late `ON` that breaks the room, or this check not run: outcome 3, the property
is withheld and the fallback `Powered On Delay (s)` ships. The maximum of 120 s,
PE5 (what Director does with a Room Off while an `ON` is held) and the manual's
Sequencing wording are read from the same logs.

### PTK2: does Director honour `<power_delay>` and `<power_command_delay>`?

**The separate probe `awol_probe_powerdelay`** (a display variant whose delta is
the two elements, N = 10). Its Lua is the base's, so **ON Answer Delay (s)**
works here too.

1. The coordinator builds the **plain** package first:
   `PROBE_POWERDELAY=none tools/probes/build.sh powerdelay`. The session installs
   it and adds **AWOL Probe Power Delay** to a scratch room as the Video End
   Point with Probe Source A bound to its **HDMI 1**. Show State prints `power_delay
   none` (`unread` would mean Director does not return `<config>` to the driver:
   the package's XML is then the only proof of which build is installed).
2. Set **ON Answer Delay (s)** to `0`. **Clear Log**; Watch Probe Source A; **K4
   Summarize Proxy Commands**: the gap between `ON` and `SET_INPUT` is the
   baseline (about 12 ms on an avswitch, EC F16). Room Off; note whether Composer
   or Navigator shows any power-delay setting (Edit Driver, the device's
   properties, Navigator).
3. **Update in place** with the elements: the coordinator rebuilds a minute or
   more later (`tools/probes/build.sh powerdelay`, N = 10) and the session
   installs it over the first. **Does Composer ask to restart Director?** (Yes
   does not load anything: rule 10; if it asks, the elements changed capabilities
   of an installed device and the owner's reboot is needed to measure them.) Note
   the time; re-select the device; Show State now prints `power_delay 10`.
4. Repeat step 2: **Clear Log**, Watch Probe Source A, **K4 Summarize Proxy
   Commands**. Does Director space `SET_INPUT` (or any later command) after the
   `ON` by 10 s? Does Composer or Navigator show a setting now?
5. Delete the device.

**Means** (V39; [`power-timing-design.md` §3.1 fact 10](../../docs/power-timing-design.md#31-what-is-known)):
Director spaces later commands after `ON` by N s: the native element is the best
practice, it is declared (decided before the first install, since adding
`<config>` elements to an installed device is undocumented) and `Input Switch
Delay (s)` is dropped. It spaces nothing and shows nothing: `Input Switch Delay
(s)` stays, documented as an addition (a negative answer is for these two
elements alone, see the note below). Composer asks to restart on the update:
the elements cannot be added to an installed driver without a reboot, which
settles it for "before the first install".

**What a negative answer covers.** The XML reference's example
(`15_common_xml/_53-powermanagementmethod.md` to `_56-powercommandneeded.md`,
from a TV driver that sends IR and serial codes) shows the two delay elements in
a `<config>` beside `<power_management_method>` (its value there is
`DiscreteCodes`) and `<power_command_needed>`; the pages of the two delay
elements themselves are unfinished and say nothing of when Director reads them.
This probe declares the two delays alone, as V39 and the contract do, so
"spaces nothing, shows nothing" says Director ignores **these two elements as
declared here**, not that it would ignore them beside their siblings. Adding
`<power_management_method>` or `<power_command_needed>` was considered and left
out: the four pages read document no value of either for a network driver (the
example's is for IR and serial), and a second
variable would leave a negative answer unreadable in the other direction
(ignored, or ignored without a method). If the answer is negative, one more
declared delta (one more entry in the builder's table, the same elements plus
`<power_management_method>`) is the follow-up the coordinator may ask for before
the delays are given up; it is not built.

### K5: does an unsolicited notification change a room?

Back in Example Probe Room with the K4 sources, **ON Answer Delay (s)** `Never
answer`. Watch Probe Source A first, so the room is on.

1. **K5 Watch Room Variables** (the current values come at once: 1000
   selected device, 1001 audio device, 1002 video device, 1007 audio path,
   1009 video audio path, 1010 power state).
2. **K5 Notify OFF**; after 10 s, read the room in Composer and on the
   Navigator (is the room still on, the source still selected; what does the
   Devices list show for AWOL Probe TV?).
3. **K5 Notify ON**; the same readings.
4. **K5 Notify INPUT_CHANGED 1001 (HDMI 2)**; the same.
   **K5 Notify INPUT_CHANGED 1000 (HDMI 1)** to go back.
5. Room Off; **K5 Stop Watching**; **Print Log (in 5 s)**.

**Read**: the `OnWatchedVariableChanged` lines after each notification, or
none; what Composer and the Navigator show.

**Means** (EC R11; [V21](../../docs/v1-decisions-a.md#2-decisions)): no room
variable moves and only the device's power display follows: "notify the
truth only" is safe at any moment, as designed. An unsolicited `OFF` (or
`INPUT_CHANGED`) changes 1000, 1002 or 1010: the notifications are not
display-only, and V21's timing (`ON` at the first answer, `OFF` after
confirmed silence) and R11's notifications after a change at the remote go
back to the owner (Q1) before the first install.

### K6: second displays, moves, one output to two inputs

The first two readings came in the set-up (steps 2 and 3).

1. Move AWOL Probe Projector from Projector Probe Room to Example Probe Room.
   Read its Connections (where its room connection 7000 points) and Example
   Probe Room's end points (does the newer display take over?). Set them back
   to AWOL Probe TV if they moved; note it. Then move it to Second Probe Room and
   read again.
2. Try to bind Probe Source A's HDMI out to AWOL Probe Projector's HDMI 1
   while it is bound to AWOL Probe TV's HDMI 1: read what Composer offers or
   says; Cancel if it asks. If a second binding was made, read both lists and
   Disconnect it.

**Means** (EC M3, M4, R18): whether a new display moves a room's end point
decides how the cutover adds the driver's device beside the stock one (in
Example Room with the end point set back, or staged in a scratch room);
whether one output may feed two inputs decides whether the cutover must
Disconnect the stock input before binding ours; the move shows what happens
to room connection 7000.

### K13: audio routing through the display, on both frames

Run it twice: with **AWOL Probe TV** (the audio frame) and with **AWOL Probe
Fallback** (`has_audio` False, the same connections), each in a room of its
own, to read what Composer accepts with `has_audio` True **and** False.

1. Add a generic receiver from Composer's database (IR-only), renamed
   **Probe Receiver**, in the room: never the house's receiver.
2. Bind Probe Source A's analog (stereo) audio out to the probe's audio input
   **AV In** (3003), and the probe's **HDMI 2 eARC Out** (4001) to Probe
   Receiver's HDMI audio input; read what Composer offers for 4001's class
   `HDMI`, and whether it accepts the binding. Read whether the three room
   classes of 7000 (`VIDEO_SELECTION`, `AUDIO_SELECTION`, `AUDIO_VOLUME`) are
   accepted. (The probes no longer carry the HDMI-class audio inputs 3000 to
   3002: 2.0 beta 5 removed them from the real driver, and the HDMI half of
   K13 is withdrawn, [#68](../../docs/hdmi-audio-design.md).)
3. Make Probe Receiver the room's audio end point (Video Audio End Point) if
   Composer offers it. **K5 Watch Room Variables**; **Clear Log**; Watch
   Probe Source A; **Print Log (in 5 s)**.
4. Disconnect 4001; bind **Optical Out** (4000) to Probe Receiver's optical
   input instead; Room Off, Watch Probe Source A again; **Print Log (in 5 s)**.

**Read**: which bindings Composer accepts; the room's audio path (Composer,
and variable 1009); the `SET_INPUT` lines (`INPUT` 1000, A's video on
HDMI 1, or 3003, its audio on AV In; `OUTPUT` 4000 or 4001); and, for
each of the two frames, whether anything differs.

**Means** ([V29, V53](../../docs/v1-decisions-a.md#2-decisions), §3.3): Composer routes a
source's audio through 3003 and out of 4000 on **both** frames: the audio
connections stay in release 1, as the default says. It refuses or never routes
on either: they are left out (they can be added later). 4001 binds and routes
with class `HDMI`: it ships; otherwise it is dropped before the first install,
since a connection is never removed afterwards, but for 2.0 beta 5's one
exception ([#68](../../docs/hdmi-audio-design.md), D7) (K20 reads the
receiver's side). A room class refused on one frame is a finding for §3.12.

### K19: the audio frame in four rooms, beside the fallback probe

[`av-compliance-review.md` §10](../../docs/av-compliance-review.md#10-checks-added-or-changed)
(the gate of §5.6). **Needs a Navigator** (taps, a hold, the slider): if the
session has none, it says so and the coordinator asks the owner for those
steps. Four scratch rooms, each once with **AWOL Probe TV** (the audio frame) and
once, in a copy of the room, with **AWOL Probe Fallback**:

1. **Projector alone.** 2. **With a receiver**, the house's configuration (a
generic receiver from Composer's database, renamed Probe Receiver). 3. **With a
soundbar or a Speaker Point** (a generic audio device or a Speaker Point from
the database) on Optical Out. 4. **With a Control4 amplifier** (a Control4 amp
from the database).

For each room and each frame:

1. Read what Composer makes the room's **video and audio end points**, and what
   a dealer must click to change them (the number of clicks).
2. On the Navigator: what is shown for volume and mute; with **K19 Mute Echo**
   `Off` (the default): a tap on volume up three times, **a hold of volume up
   for 10 s** (does a stop ever come? how many commands in 10 s?), the slider
   dragged slowly and quickly, a tap on mute, a tap on unmute (names,
   parameters, spelling and timing of every command: the probe logs them all).
   **K4 Summarize Proxy Commands** prints the bursts with the counts in the first
   10 s and whether a `STOP_*` came; **Print Log (in 5 s)** the rest.
3. **K19 Mute Echo** = `On (output and MUTE)`: mute tap then unmute tap; the
   probe answers each discrete command with `MUTE_CHANGED`. Does Navigator's
   indicator follow, and **does it ever block the opposite command** (the mute
   button sending only `MUTE_ON` again)? Then `On (MUTE only)`: the same, to see
   **which parameter spelling Director takes** (the tv page's `output` and `MUTE`,
   or the projector page's `MUTE`). **K19 Notify MUTE_CHANGED on** and **off**
   send the notification by hand. Never answered: `MUTE_TOGGLE`.
4. Whether the `tv` proxy honours the up/down and toggle flags at all (a missing
   control on the audio frame means the flag is not read, and the audio frame
   loses its point), and what the fallback frame shows instead.

**Read / Means** (the gate of §5.6): (a) the receiver stays the room's audio end
point; (b) in a soundbar or Speaker Point room and in an amplifier room the
default end point is known and a dealer fix is one click, with the manual's step
written; (c) a tap on mute and then unmute both work, with `MUTE_CHANGED` after
each discrete command, and the indicator never blocks the opposite (if it does,
declare toggle only and re-run: the coordinator builds the variant); (d) a held
volume button either sends a stop or is harmless without one (a 10 s hold with
no stop moves the volume by at most `VOL_HOLD_MAX_STEPS`); (e) the Navigator
slider produces steps the driver can pace, with no backlog; the interval between
slider commands feeds `throttled_vol_ms_rate`; (f) the `tv` proxy honours the
flags at all. If the house's receiver room is affected, or the dealer needs more
than one click, the build falls back automatically to the fallback frame (V51).

### K17: the icon pair in Composer and Navigator

[`icons-design.md` §10](../../docs/icons-design.md#10-the-composer-check-k17).
**AWOL Probe Icons** is the base display probe with the icon pair declared and
the Navigator group in `www/icons/device/` (no `navigator_display_option`);
AWOL Probe TV and AWOL Probe Projector are its control and **never** declare the
pair.

1. Add **AWOL Probe Icons** to the scratch room beside the two K12 probes (if
   step 4 was done first, add its second device: the one created under the
   declaring build). For all three, with screenshots at 100 % and the pixels
   read, not described:
   - **Tree:** is the 16 px row icon the proxy's own (the two K12 probes) or the
     art (AWOL Probe Icons)?
   - **List View:** a status tile (a name line, state text or a state mark,
     Composer's own picture) or a plain icon tile, and which picture each shows.
   - **Items pane:** My Drivers and Search for the probes' driver names: our 16 px,
     or a placeholder.
2. **Navigator:** the room's Watch list and device list: the picture beside each
   probe's name. Does AWOL Probe Icons differ from AWOL Probe TV, and does either
   show a projector or a TV picture of Navigator's own? Note which Navigator
   (model, OS) was looked at.
3. **Update in place:** the coordinator rebuilds the icons probe with an inverted
   palette (`PROBE_ICONS_INVERT=1 tools/probes/build.sh icons`, a minute or more
   after the first build) and the session updates it in place: does the tree icon
   follow? (The Hue rule for a device created under a build that declared an
   icon, I2, held for a `tv` proxy or not.)
4. Optional, if time allows: the other half of the Hue rule (a device created
   under a build that declared nothing, then updated in place to one that does:
   does it keep Composer's default?). Do **not** change `awol_probe_tv` or
   `awol_probe_projector`: they are K17's control. It is done with the icons
   probe itself, **first**, before step 1 (so the sitting's order is 4, then 1 to
   3): the coordinator builds `PROBE_ICONS=none tools/probes/build.sh icons` (the
   same package, `www/` included, with no icon declaration) and the session
   installs it and adds **AWOL Probe Icons** to the scratch room, renamed
   **AWOL Probe Icons (no pair at creation)**: its tree icon is Composer's
   default, like the two K12 probes'. The coordinator then builds the normal
   package (`tools/probes/build.sh icons`, a minute or more later) and the
   session updates it in place: does the first device's tree icon change to the
   art (the declaration reaches an existing device) or stay Composer's default
   (it does not: the Hue rule holds for a `tv` proxy)? Then add a second device,
   created under the declaring build: it is step 1's subject, and the pair of
   devices is the comparison. Step 3's inverted build, if done, goes over both.

**Means** (icons-design §10): the tree shows the art for the new device and
follows step 3: ship the pair as designed (I2, I3), the expected answer. The
tree shows the proxy's own icon: the `<proxy>` image attributes do not take for
this proxy, record it and ask the owner. List View is a status tile: the 16 px is
the priority. Navigator shows the `experience_*` art of the probe that has them
and not the other: ship the Navigator group (`SHIPPED` in `tools/make_icons.py`)
and consider `display_icons` (K17b, one reboot) only if Navigator needs it.
Navigator shows the same picture for both: the files do nothing and stay out of
the package (I4).

### K8 and AFK1 with two devices of `awol_probe_tv`, and K3 on its 6001

`awol_probe_tv` has the proxy 5001 and the static 6001 together, as the real
driver will (the net probe is a combo driver with no proxy, which cannot ask the
proxy-versus-protocol question). In a scratch room add **two** devices of it:
**AWOL Probe TV** (device 1) and a second, renamed **AWOL Probe TV 2** (device 2).
Type 6001's address on device 1 (A, the VM, on Connections ▸ Network) and leave
device 2's empty. Open both Lua tabs.

**K8, strengthened** ([`address-follow-design.md` §13.2](../../docs/address-follow-design.md#132-k8-strengthened-can-a-driver-see-its-siblings-two-devices-of-awol_probe_tv)).
On each device **K8 List Devices Of This Driver**, then **Print Log (in 5 s)**: for
both spellings of the file name (`awol_probe_tv.c4z` and `awol_probe_tv.c4i`)
`GetDevices({C4iNames = <spelling>})` whole as the controller returns it (keys,
the `proxies` or protocol sub-table, `roomName`) and `GetDevicesByC4iName(<spelling>)`
whole (ids as keys or as values, protocol or proxy ids), this device's id, its
proxy and `GetBoundConsumerDevices(0, 5001)`, and `GetBindingsByDevice(id)` and
`GetNetworkBindingsByDevice(id)` for every id the lookups returned and for `0`,
whole. Then on device 2 write an address (**K3 New Address** = A, Set, **K3 Set
Address**) and click **K8 List Devices Of This Driver** on device 1 again. Last,
set **K8 Other Driver File** to the stock device's file name that K7 read (Set)
and click **K8 List Devices Of Another Driver**: the same two lookups for it
(**read-only**, for M1's detection).

**Read**: which route and spelling lists both devices; whether the keys are the
ids that reach `ExecuteCommand` (AFK1 sends to each); which id carries `addr`
for 6001 and its value for a typed address, an empty one and a driver-written
one; whether the two calls' examples are swapped (F7). **Settles** AF3's routes
and what a failed or empty lookup means ("unknown"), the second route and what
MD6's fallback can still claim.

**AFK1** ([§13.4](../../docs/address-follow-design.md#134-afk1-new-messages-between-two-devices-of-one-driver-two-devices-of-awol_probe_tv)).
The probe's messages are `AWOL_PING`, `AWOL_PING_EMPTY`, `AWOL_PONG`,
`AWOL_BURST` and `AWOL_BYE`, **none declared in `driver.xml`** (the Hue project's
are not either; whether `ExecuteCommand` gets an undeclared name at all is part
of the check).

- **AFK1a, which id works:** on device 1 **AFK1 Ping Sibling**. It finds every id
  the lookups return for this driver except its own and sends two messages to
  each (a `GetDevices` entry counts only when its `driverFileName` is this
  file's, in either spelling and either case, with the ids of its proxy and
  protocol sub-tables; the ids `GetDevicesByC4iName` returns are all taken; an
  answer that lists devices of other drivers is logged as `left out` and never
  sent to; more than 24 ids refuses the whole send, because no probe has that
  many siblings): `AWOL_PING` as the contract writes it (`from`, `a`, an empty `b`, `c`) and
  `AWOL_PING_EMPTY` with `allowEmptyValues` true. On device 2, **Print Log**:
  which ids' messages reached its `ExecuteCommand` (each carries `via=<the id it
  was sent to>`), with which keys (is the empty `b` dropped unless
  `allowEmptyValues`?), and the time it took (`ms after the sender's clock read
  it`). The answer is **which id the hub must use**.
- **AFK1b, the reply:** device 2 answers each ping with `AWOL_PONG` to `from`;
  device 1's Print Log shows `AFK1b the reply to my ping via id <n> came from
  device <m>`, which credits the id that works.
- **AFK1e, twenty in a second:** on device 1 **AFK1 Burst** (twenty
  `AWOL_BURST` messages 50 ms apart to the ids that answered); device 2's log says
  `AFK1e burst complete: 20 of 20 arrived, in order: yes` or what was lost or
  reordered; **AFK1 Show Arrivals** on device 2 prints the counts.
- **AFK1c, a send during late init, and the receive side:** set device 1's **AFK1
  Send At Late Init** to `Yes` and device 2's **AFK1 Late Init Spin (ms)** to
  3000 (each with Set), then the coordinator rebuilds (`tools/probes/build.sh tv`,
  a minute or more after the first build) and the session updates the tv probe in
  place (both devices re-run their late init). Print Log on both: the line
  `AFK1 arrived AWOL_PING … before this device's late init began` or `after this
  device's late init (it ended <n> ms ago)` says whether a message that comes
  while the receiver's late init has not run (or is busy) is **handled, held or
  dropped**; swap the two properties and repeat. Then a send **to a device that
  was just destroyed**: on device 1 **AFK1 Ping Sibling** (the ids are
  remembered), delete device 2, then **AFK1 Ping Sibling** again: no error, nothing
  delivered.
- **AFK1d, a send from `OnDriverDestroyed`:** re-add device 2; on device 1 click
  **AFK1 Arm Send On Destroy**, then delete device 1 (or update it): device 2's
  log shows `AFK1 arrived AWOL_BYE`. This is the BYE.

**Means** (AF18; V49): a message arrives at the sibling's `ExecuteCommand` by one
of the ids, with the keys as sent, undeclared and in order: the hub of §8 is
built on that id; `SHARE_UDP` may be turned on after K8, K9a and AFK1 pass, and
`WHO_WAIT_MS` and `SETTLE_MAX_MS` are set from the measured times. A message
that meets a receiver in late init is dropped or held: the receive side defers
the handlers until late init is done (§3.13). Nothing arrives, or only by a
proxy id: the hub stays dormant (`SHARE_UDP` false) and each device does its
own thing.

**K3 on the tv probe's 6001** (V48: K3b and K3d run on **both** probe shapes; `MEASURED_OS` is set only if the net
probe and this one agree; **since 2.0 the second shape is `awol_probe_projector`'s 6001, R-a at the top**, run on one
device of it in the net probe's room, with the warm-up and the one repeat that rule names): on device 1 repeat K3b's sequence (**K3 Set
Address** with A, B, A, B, C, A, the series after each) and K3d's (clear, write,
clear, the cycle) with **K3 Set Address**, **K3 Clear Address** and **K3 Read
Address**; the ARP warm-up is not available here (no refused-port action), so
connect to A and B first from the net probe's part or accept that a missing ARP
entry reads `nil`. Compare with the net probe's results.

## Deleting everything

1. Disconnect every binding made in part A3; read each list back.
2. Delete every probe device (hard to undo): AWOL Probe TV (both), AWOL Probe
   Projector, AWOL Probe Fallback, AWOL Probe Icons, AWOL Probe Power Delay, AWOL
   Probe AV Switch, Probe Source A, Probe Source B and Probe Receiver (and the K19
   rooms' receiver, soundbar and amplifier), then Second Probe Room, Projector
   Probe Room, Path Probe Room and Example Probe Room.
3. Remove the seven `awol_probe_*.c4z` files from `C:\c4-awol\drivers\probes\`
   and from Composer's driver store (`Documents\Control4\Drivers`).
4. Check: a tree search for "AWOL Probe" and "Probe Source" finds nothing,
   and the System Design row count and title equal the baseline
   (`Assert-ComposerUnchanged`). The coordinator stops any server still
   running.

## Calls used

Every call is documented; each probe's `driver.lua` cites the page beside
it, under `~/c4-tools/reference/docs-driverworks-api/source/includes/`:

| Calls | SDK page |
| --- | --- |
| `C4:CreateTCPClient()`, `Connect`, `OnConnect`, `OnRead`, `OnError`, `OnDisconnect`, `ReadUntil` (string and function), `Option("nodelay")`, `Close(false)` and `Close(true)`, `GetRemoteAddress`, `GetLocalAddress`; `Write` | `14_lua_tcp_client/` (`_1-Overview.md` to `_13-ReadUntil.md`); `Write` has no page: it is the call of `_1-Overview.md`'s example |
| `NetConnect`, `NetDisconnect`, `SendToNetwork`, `ReceivedFromNetwork`, `OnConnectionStatusChanged`, `OnNetworkBindingChanged`, `GetBindingAddress`, `SetBindingAddress`, `SetBindingStatus`, `CreateNetworkConnection`, `GetNetworkConnections`, `GetBindingsByDevice`, `GetNetworkBindingsByDevice`, `GetDeviceMAC`, `GetControllerNetworkAddress`, `SendWOL`, `SendBroadcast`, `SendToDevice`, `GetBoundProviderDevice`, `GetBoundConsumerDevices` | `32_serial_network_device/` (`_23`, `_24`, `_20`, `_15`, `_27`, `_28`, `_2`, `_16`, `_17`, `_1`, `_11`, `_2.5`, `_10`, `_7`, `_5`, `_22`, `_18`, `_19`, `_4`, `_3`) |
| `CreateServer`, `DestroyServer`, `OnServerDataIn`, `OnServerStatusChanged`, `OnServerConnectionStatusChanged` | `33_server_sockets/` (`_2`, `_3`, `_5`) |
| `PortInUse` (3.3.1), `GetBootID` (3.3.0), `print` | `9_helper/_13.5-Portinuse.md`, `_5.7-GETBOOTID.md`, `_14-print.md` |
| `GetSupportedDigests`, `Hash` | `6_encryption/_8-GetSupportedDigests.md`, `_9-Hash.md` |
| `SetTimer` (and the handle's `Cancel`), `GetTime` | `34_timer/_1-SetTimer.md`, `_2-GetTime.md` |
| `SendToProxy`, `ReceivedFromProxy`, `GetProxyDevices`, `GetDevicesByC4iName` | `25_proxy/_6`, `_5`, `_1`, `_4` |
| `RegisterVariableListener`, `UnregisterVariableListener`, `OnWatchedVariableChanged`, the room's variable ids | `36_variable/_10`, `_11`, `_9`, `_12-ListofRoomVariables.md` |
| `UpdateProperty`, `OnPropertyChanged` | `24_properties/_5`, `_3` |
| `ExecuteCommand`, `GetVersionInfo` | `5_director_command/_1`, `_2` |
| `GetDeviceID`, `GetDevices`, `GetDriverConfigInfo`, `GetDriverFileName` (3.3.0), `RoomGetId`, `RemoveDynamicBinding`, `AllowExecute`, `OnDriverInit`, `OnDriverLateInit`, `OnDriverDestroyed`, `OnDriverRemovedFromProject`, `OnBindingChanged` | `22_miscellaneous/` (`_11`, `_9`, `_13`, `_13.5`, `_33`, `_31`, `_2`, `_25`, `_25.1`, `_24`, `_26`, `_23`) |
| The notifications `ON`, `OFF`, `INPUT_CHANGED`, `MUTE_CHANGED`; the proxy commands logged | `docs-driverworks-proxyprotocol/…/29_tv_protocol_notifications/` (`_9`, `_8`, `_5`, `_7`), `17_projector_protocol_notifications/`; `28_tv_proxy_commands/`, `18_projector_proxy_commands/`, `8_audio_video_switch_proxy_commands/` |

The XML elements are cited in each `driver.xml` (`docs-driverworks-xml`: the
TV example's connections and capabilities, ports and their flags, actions,
properties (LIST, RANGED_INTEGER, minimum, maximum, items), proxies, the
header's small and large icon elements and the `<config>` power elements; the
combo driver in the Fundamentals; the icon attributes in Fundamentals 19).

**Not served by a documented call**: none of the questions needs an
undocumented call. Three parts are left out on purpose: a silent *address* for
K14 (the probe aims only at the VM; a connect to an address with no host would
put ARP traffic on the house LAN), K10, a Director start, which is parked to the
owner's next controller reboot (EC §12) and needs no action: any probe present
then logs its start-up lines, which Print Log shows, and K3r and the long saves
of K3e, parked with it.

## References

- [`v1-design.md` §11.5](../../docs/archive/v1-design-history.md#115-the-hardware-session-of-2026-12-03):
  the session and its checks; [§2](../../docs/v1-decisions-a.md#2-decisions)
  (V64: the variants) and [§3](../../docs/v1-design.md#3-the-release-1-frame): the
  decisions and the frame they settle.
- [`edge-cases-control4.md` §12](../../docs/edge-cases-control4.md#12-composer-checks-that-remain):
  checks K1 to K12; [§3.1](../../docs/edge-cases-control4.md#31-keeping-director-off-tcp-4352)
  and [§4](../../docs/edge-cases-control4.md#4-the-room-and-the-proxy): why.
- [`address-follow-design.md` §13](../../docs/address-follow-design.md#13-checks):
  K3 a to g, K8, K9 a to c and AFK1;
  [`power-timing-design.md` §10.9](../../docs/power-timing-design.md#109-checks-115):
  PTK1 and PTK2;
  [`av-compliance-review.md` §10](../../docs/av-compliance-review.md#10-checks-added-or-changed):
  K13 and K19; [`icons-design.md` §10](../../docs/icons-design.md#10-the-composer-check-k17):
  K17.
- [`05-control4-side.md`](../../docs/research/05-control4-side.md) §10: the
  probes P1 to P9 these continue.
- [`composer-remote.md`](../../docs/composer-remote.md): how the Windows
  session works.
- The Modern Forms project's `probes/README.md` and `probes/build_probe.sh`
  (`corytron/c4-modernforms-driver`): the precedent for a throwaway probe
  package.
