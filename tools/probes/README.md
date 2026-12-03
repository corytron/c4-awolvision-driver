# Composer probes: checks K1 to K16 on the controller

Three throwaway drivers whose only job is to answer questions about what
Director and Composer do, for part A of the hardware session of
[`v1-design.md` §11.5](../../docs/v1-design.md#115-the-hardware-session-of-2026-12-03)
(steps A2 and A3). Each check's question and steps come from
[`edge-cases-control4.md` §12](../../docs/edge-cases-control4.md#12-composer-checks-that-remain)
(K1 to K12) and §11.5 (K13 to K16); this page says, for each one, which probe
and action serve it, what to read, and what the answer changes in the
contract. Its check sections are written to be pasted into a brief for the
Windows session ([`composer-remote.md`](../../docs/composer-remote.md)).

They are separate packages, never part of the real driver: the rule "No
one-off tooling in the driver" ([`CLAUDE.md`](../../CLAUDE.md)). They live
here, outside `src/`, so `tools/build.sh`, `build/manifest.json` and the
Release workflow never see them. Each is installed in a scratch room,
used for one sitting and deleted.

## The three packages

| Package | Composer name (device) | Proxy | Checks | Declares |
| --- | --- | --- | --- | --- |
| `awol_probe_net.c4z` | AWOL probe: network (AWOL Probe Network) | none: a combo driver | K1, K2, K3, K8, K9, K14, K15, K16 | the static connection 6001 of [§3.3](../../docs/v1-design.md#33-connections): TCP 4352 and 4660, `auto_connect`, `monitor_connection`, `keep_connection` and `keep_alive` False, `suppress_connection_events` True, no delimiter |
| `awol_probe_tv.c4z` | AWOL probe: tv proxy (AWOL Probe TV) | `tv` on 5001 | K4, K5, K6, K12, K13 | §3.2's capabilities and §3.3's connections (5001, 6001, video 1000 to 1003, audio 3000 to 3003, Optical Out 4000, room 7000), plus HDMI 2 eARC Out 4001 (class `HDMI`) for K13 |
| `awol_probe_projector.c4z` | AWOL probe: projector proxy (AWOL Probe Projector) | `projector` on 5001 | K12 (and K4 to K6 if K12 favours it) | the same as the tv probe |

The two display probes run the same `driver.lua`, byte for byte, and their
`driver.xml` files differ only in `<name>`, `<model>` and the `<proxy>`
element; `build.sh` refuses to build them otherwise, so K12 compares the
proxy and nothing else. The projector proxy documents no capabilities and no
binding class, so the tv capabilities and class `TV` stand in both, as in the
one projector driver research note 05 found
([`05-control4-side.md`](../../docs/research/05-control4-side.md) §1.1,
REPORTED).

### What every probe keeps

- **It never contacts the projector.** Every action that sends a packet
  takes its target from the device's own network binding 6001, which the
  session points at this VM, and refuses while 6001 has no address. On TCP
  4352 it goes past the greeting only when the greeting is the VM listener's
  marker line `AWOL-PROBE-LISTENER`. If a PJLink server greets instead (6001
  pointed at the projector by mistake), it sends the one read line the house
  rule on 4352 allows (`%1CLSS ?`: open, one line, read, close), stops and
  says so in Last Result. Wake-on-LAN goes to the documentation MAC
  `00:00:5e:00:53:01` on port 8096. The display probes make no network call
  at all.
- **Nothing runs by itself.** Adding, starting and updating a probe only log
  what Director calls and says. Every experiment is an action someone clicks,
  one at a time; each has a deadline under a minute. The display probes
  notify the proxy only when a K5 action is clicked and never answer a proxy
  command.
- **Nothing persists**: no `PersistSetValue`, no `PersistData`. On
  `OnDriverDestroyed` and `OnDriverRemovedFromProject` every timer is
  cancelled, every socket closed, 6001 disconnected if route A used it, the
  UDP 4352 server destroyed and every room listener removed.
- **Release-style**: packed without `--allowexecute`, the Lua command window
  locked as the real driver locks it, no dev loop, no dev key.
- **Documented calls only.** Each Director call cites its SDK page in a
  comment beside it (the list is in "Calls used" below).

## Building

```
tools/probes/build.sh                 # build/probes/awol_probe_{net,tv,projector}.c4z
tools/probes/build.sh net             # awol_probe_net only (the update-in-place builds)
```

- It packs each probe with the dp3 packager `tools/build.sh` uses (`$DP3`,
  default `~/c4-tools/drivers-driverpackager/dp3/driverpackager.py`), without
  `--allowexecute`; each package holds `driver.xml`, `driver.lua`, `LICENSE`
  and `NOTICE`, and is opened again and checked. Hashes go to
  `build/probes/SHA256SUMS.txt`.
- `<version>` is the number of minutes since 2026-01-01 UTC (or
  `PROBE_VERSION`), so a rebuild **a minute or more later** is newer and
  "Add or Update Driver or Agent…" updates an installed probe in place. K1,
  K3 and K9 need such an update; the coordinator rebuilds `net` for each.
- It refuses a probe name the release uses, a probe under `src/`, a `<name>`
  or `<model>` that is a release driver's, a symbolic link among its inputs,
  `AllowExecute(true)` in a probe, and display probes that differ beyond
  their proxy. The probes build at the same time (`JOBS` caps it; `JOBS=1`
  builds one after the other).

## Installing

The route of a feature-branch test build ([`CLAUDE.md`](../../CLAUDE.md),
Deploy):

1. The coordinator builds and serves exactly these files:
   `python3 -I tools/serve_install.py --label probes build/probes/awol_probe_net.c4z build/probes/awol_probe_tv.c4z build/probes/awol_probe_projector.c4z`.
   It prints the URLs, the hashes and the PowerShell for the brief, and stops
   once each file was fetched.
2. The Windows session fetches them into `C:\c4-awol\drivers\probes\`, checks
   every hash and stops on a mismatch.
3. Driver ▸ "Add or Update Driver or Agent…" adds each package to Composer
   (hard to undo; covered by the standing approval). Devices are added from
   the Items pane (search "AWOL probe").
4. A probe is a new driver, so its capabilities load when its device is
   created. No round changes a probe's capabilities: a change would need the
   owner's controller reboot from System Manager
   ([rule 10](../../docs/composer-remote.md#rules-for-the-windows-session)).
5. Recording the install with `tools/deploy.py record` is the coordinator's
   call; a probe is not the project's driver.

## The VM listener

K1, K2, K14 and K16 talk to [`listener.py`](listener.py), on this VM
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
`--silent-port`, `--search-port`, `--wol-port`) for the tests, which use
127.0.0.1 and ports the system picks; a real run keeps the defaults below.

**Ports**:

| Port | Protocol | Behaviour | For |
| --- | --- | --- | --- |
| 4352 | TCP | On accept, sends `AWOL-PROBE-LISTENER` + CR at once. For every line received (ended by CR or LF; empty lines skipped), replies `AWOL-PROBE-REPLY <n>` + CR, `n` counting that connection's lines. Never closes first: closes after the peer's FIN or reset, or after 120 s idle (`--idle`, logged as such). Serves many connections at once. | K1, K2, K14 |
| 4660 | TCP | Accepts, reads and logs; sends nothing; never closes first (120 s idle). | K1 |
| 4361 | TCP | Nothing listens there, so a SYN gets a reset (a refused port). Checked once at start: a connect from the VM must be refused, or the listener does not start. | K14 refused |
| 4362 | TCP | Listening with backlog 0 and its queue kept full by one connection the listener makes to itself and never accepts, so the kernel drops new SYNs and a connect gets no answer, the technique of [`fake-projector-design.md` §0](../../docs/fake-projector-design.md#0-the-main-choices), item 3. Nothing waits for that filler's handshake: the loop follows it, drops it when another connection took the queue's one place first, and starts another when its SYN was lost. Checked once at start: a connect from the VM must time out within 0.3 s. | K14 silent |
| 4352 | UDP | Logs each datagram with its source and destination; answers nothing. | K16 search |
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
listens: it answers on its own TCP 4352 and sends nothing else but
`send-k9`'s two datagrams. It runs for part A2 only. Exit codes: 0 done or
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
written to the device's **Last Result** property.

- **Only live lines show** in Composer's Lua output pane: those that arrive
  while the device's Lua tab is open
  ([rule 13](../../docs/composer-remote.md#rules-for-the-windows-session)).
  Each probe keeps its last 400 lines in memory. The action **Print Log (in
  5 s)** prints them all again five seconds after the click: click it in the
  Actions tab, open the Lua tab at once, wait, then copy the pane. **Clear
  Log** starts a check afresh; **Show State** prints what Director says about
  the device.
- **Private data**: the network probe cuts every MAC-like text to its last
  two octets (`xx:xx:xx:xx:53:01`), the documentation range excepted.
  Addresses, room and device names are printed as Director gives them, marked
  `(6001)` or `(controller)` where they are those. Reports replace every house
  value with its
  [placeholder](../../docs/scaffold-design.md#22-placeholders-the-repository-is-public):
  the VM 192.0.2.7, the Windows VM 192.0.2.8, the controller 10.0.2.10, the
  projector 10.0.2.160, rooms "Example Probe Room" and "Second Probe Room"
  ([rule 4](../../docs/composer-remote.md#rules-for-the-windows-session)).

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
property page (rule 17); Connections are made by dragging from the selected
device's row in the top pane and read back
([Learned 2026-10-27](../../docs/composer-remote.md#learned-2026-10-27-connections-and-programming-by-synthetic-drag));
the Programming view is read from screenshots only (rule 19); after every
Update Driver, re-select the device and the Properties header (rule 12);
report every action's Last Result text exactly, the local time (hh:mm:ss) of
every step and the Print Log lines.

**Before anything**: back the project up, and record the System Design row
count and the window title (`Get-ComposerBaseline`); compare them after the
last delete. Nothing in part A switches the projector or needs the owner's
hands, except where a step says so.

**Part A2** (about 30 minutes) is the network probe: K1, K2, K14, K3, K8, K9,
K15, K16, in that order. **Part A3** (about 40 minutes) is the display
probes: K6 (its first reading comes as they are added), K12, K4, K5, K6, K13.

## Part A2: AWOL Probe Network

**Set-up.** The coordinator starts the VM listener (`listener.py serve`, above), then serves the packages.
The session installs them, creates the room **Example Probe Room**, adds
**AWOL Probe Network** to it, opens its Lua tab and reads its properties:
Probe says `awol_probe_net version <n>: checks K1 K2 K3 K8 K9 K14 K15 K16`,
UDP 4352 Listener says `not bound`.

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

**Means** ([V4](../../docs/v1-design.md#2-decisions), 6001's row of §3.3): no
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
7. **Print Log (in 5 s)**; copy.

**Read**: what `Option("nodelay", true)` returned before `Connect` and after
`OnConnect`; what `Write` returned; each `ReadUntil function, call <n>: <m>
byte(s) buffered` line; the `Close` line and every callback after it;
`GetDeviceMAC(6001)` at the end of each exchange; for 4361 the `OnError` code,
message and milliseconds; for 4362, anything before the cancel and the
`OnError` after it. On the VM: the FIN delay after the reply for step 2
(compare K2 route C, closed from a timer), and for step 3 two `recv` lines
about 1000 ms apart, never one holding both lines.

**Means** (V4, [§6.4](../../docs/v1-design.md#64-constants-and-switches-configlua)):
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

A silent *address* (no host at all, as an unplugged projector may look) is
not served: the probe aims only at the binding's address, which is the VM.

### K3: an address change, and the driver's own address write

1. **Clear Log**. Connections ▸ Network: change 6001 from the VM (A) to the
   Windows VM (B, 192.0.2.8; nothing listens there and nothing connects).
   Note the time.
2. Set the property **K3 New Address** to the VM's address A, with Set
   (rule 7). Click **K3 Set Address** (`SetBindingAddress(6001, A)`). After a
   second, read Last Result; read Connections ▸ Network: which address the
   row shows.
3. Leave it; the update in place after K9 is K3's last reading (step 5 of K9).

**Read**: the `OnNetworkBindingChanged` lines of step 1 (one `bound=true`,
or `false` then `true`), the Last Result of step 2, and the Network page.

**Means** (EC N3, N12; V17 and owner question Q2): the callbacks an address
change brings settle EC N3's unknown, against which the driver's handling of
`OnNetworkBindingChanged` (§4.18) is checked. `SetBindingAddress` shows on
the Network page and survives the update: an automatic, guarded follow of
the projector (Q2) is possible in a later release. It does not stick or does
not show: Find Projector stays manual for good. If the row still reads B,
set it back to A before K9.

### K8: can the driver see another device's connection?

1. **Clear Log**; **K8 List Network Connections**; **Print Log (in 5 s)**;
   copy (names and addresses replaced by placeholders).

**Read**: the entries (device id, binding id, address, state, type), the one
marked `this probe`, and whether the stock AWOL device's 6001 appears with
the projector's address and a state (1 while Director holds its socket).

**Means** (EC L10, M1): it appears with address and state: the driver can
detect another device at its address and report it, as EC M1 decides. It
does not: no detection in v1, and the manual says to disarm the stock
device first (EC M2).

### K9: can a driver listen on UDP 4352?

1. **Clear Log**; **K9 Bind UDP 4352**. Read Last Result (`PortInUse(4352)`
   before, `CreateServer`'s answer, `PortInUse` after) and the UDP 4352
   Listener row.
2. On the VM, the coordinator runs `python3 -I tools/probes/listener.py send-k9 --to <controller>`.
3. **Print Log (in 5 s)**: two `OnServerDataIn` lines, from the VM's
   address and an ephemeral port, the first ending `\r`, the second with no
   terminator.
4. Leave it bound for K16, then do steps 5 and 6.
5. **Update in place** (a new `tools/probes/build.sh net` a minute after the
   last; hard to undo). Re-select the device. The UDP 4352 Listener row reads
   `not bound`; Connections ▸ Network shows 6001's address (K3's reading).
   **Print Log**: `OnDriverDestroyed DIT_UPDATING: releasing … DestroyServer(4352)`
   and `OnDriverLateInit DIT_UPDATING; 6001 address …`.
6. **K9 Bind UDP 4352** again, then **K9 Release UDP 4352**.

**Means** ([V18](../../docs/v1-design.md#2-decisions)): `CreateServer` true and
both datagrams delivered whole, with the sender: `LISTEN_UDP` stays true and
no delimiter is right. `CreateServer` false (and `PortInUse` true before: the
port is another driver's, EC X3): `LISTEN_UDP` false, polling only, Status
says so. The second bind fails after the update: `DestroyServer` in
`OnDriverDestroyed` did not free the port; the driver's hourly retry covers
it, and the finding goes to the issue.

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

UDP 4352 is still bound from K9 (bind it again if not).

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

This search is the one packet of part A that reaches the projector: a read it
answers (§11.5). The magic packets reach every device on the LAN and wake
none: no device has the documentation MAC.

**Means** ([§5.5, §5.6](../../docs/v1-design.md#55-wake-on-lan)):
`SendWOL` with a port argument sends the 102-byte packet on 3.4.3, in both
MAC spellings: `projector/wol.lua` as built (ports 9 and 7 in a release).
Nothing reaches the VM: the finding goes to the issue before any wake test.
`SendBroadcast` reaches the LAN: Find Projector as built; the projector's
`%2ACKN=` reaching the probe's 4352 listener shows the search reply's path
to the controller (C12 and H2 then read it on the unit).

### After part A2

1. Connections ▸ Network: clear 6001's address. **Print Log (in 5 s)**: one
   `OnNetworkBindingChanged … bound=false`; the VM shows no connection.
2. Delete **AWOL Probe Network** (hard to undo).
3. The coordinator stops the listener (Ctrl-C) and posts its redacted log to the issue.

## Part A3: AWOL Probe TV and AWOL Probe Projector

**Set-up** (Connections changes and new devices, all hard to undo and all
deleted at the end):

1. In **Example Probe Room**, read the room's Video End Point and Video
   Audio End Point.
2. Add **AWOL Probe TV**. Read the room's two end points again (K6: does a
   TV-proxy device take them by itself?). If it is not the Video End Point,
   make it so; note how.
3. Add **AWOL Probe Projector**. Read the end points once more (K6: does
   the newer display take over?). Set them back to AWOL Probe TV if they
   moved; note it.
4. Add two generic video sources from Composer's database (IR-only Blu-ray
   or media-player drivers), renamed **Probe Source A** and **Probe Source
   B**. Bind A's HDMI out to AWOL Probe TV's **HDMI 1** and B's to **HDMI 2**,
   from the sources' rows in the top pane; read both back.
5. Open AWOL Probe TV's Lua tab and keep it open while sources are picked.
   Then **Print Log (in 5 s)**: the lines since the add, among them anything
   the proxy sent at start (`GET_DEFAULT_INPUT`, say).

Sources are picked on a Navigator the session can reach, as in the Hue
project's P9; if it has none, it says so and the coordinator asks the owner
for that step.

### K12: `tv` or `projector`?

1. Screenshot and read, for each probe: its item and icon in the System
   Design tree, its tabs and Properties rows (beyond Probe, Last Result and
   Second Room ID: any page or row the proxy adds), its Connections (the top
   pane), the room's end-point lists (are both offered?), and in
   Programming (screenshots only, rule 19) its events, commands, conditionals
   and variables.
2. **Show State** on each, then **Print Log (in 5 s)**: the first line names
   the package and its proxy (`proxy tv` or `proxy projector`).
3. On the Navigator: Example Probe Room's Watch list and Devices list, and
   each probe's control screen (which buttons it offers, with no
   `<transports>` declared).

**Means** ([V2](../../docs/v1-design.md#2-decisions), V30, owner question Q10):
`tv` stays unless `projector` shows something the owner values and costs
nothing `tv` gives; the differences go to Q10 for his answer, before the
first device exists on the house. A projector probe that Composer shows
broken (its `TV`-class binding refused) settles it for `tv`. Buttons either
proxy shows without `<transports>` feed V30 with G1.

### K4: what a display endpoint receives from a room

AWOL Probe TV is the Video End Point (the probe never answers, so this shows
what a room sends a display that stays silent). **Clear Log**; then each
step, 20 s apart, noting the time and how it was picked:

- **a.** Watch Probe Source A. **b.** Watch Probe Source B.
- **c.** Listen: a source the room's Listen list offers, if any (skip and say
  so if none).
- **d.** Room Off. **e.** Room Off again.
- **f.** Watch Probe Source A, then Room Off within 3 s.

**Print Log (in 5 s)**; copy.

**K4b.** Create **Second Probe Room**; make AWOL Probe TV its Video End
Point too (read what Composer allows). Set AWOL Probe TV's **Second Room
ID** to that room's Device ID (Composer's tooltip, rule 11), with Set;
**K5 Watch Room Variables**. Then: Watch A in Example Probe Room, Watch B in
Second Probe Room, Room Off in Example Probe Room, Room Off in Second Probe
Room. **Print Log (in 5 s)**.

**Read**: every `ReceivedFromProxy` line in order with its gap (`+<n> ms
after the previous one`) and its parameters: `ON`, `OFF`, `SET_INPUT`
(`INPUT`, `OUTPUT`, `PREV_DEV_LIST` and their types), `CONNECT_OUTPUT`,
`DISCONNECT_OUTPUT`, anything else; whether a burst comes twice; and, for
K4b, the room variable lines.

**Means** ([EC §4](../../docs/edge-cases-control4.md#4-the-room-and-the-proxy),
R1, R3, R5, R12): the commands, their order (`ON` before or after
`SET_INPUT`) and duplicates become the cases of `power_spec.lua` and
`proxy.lua` (one `SET_INPUT` per path or two, for video and audio); Room
Off's sequence decides how `DISCONNECT_OUTPUT` and `OFF` are read. Nothing
resent while the display stays silent confirms that the driver owns every
retry (R3). K4b shows what a display shared by two rooms receives; the
driver obeys each command and adds no pathing logic either way (R12).

### K5: does an unsolicited notification change a room?

Watch Probe Source A in Example Probe Room first, so the room is on.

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

**Means** (EC R11; [V21](../../docs/v1-design.md#2-decisions)): no room
variable moves and only the device's power display follows: "notify the
truth only" is safe at any moment, as designed. An unsolicited `OFF` (or
`INPUT_CHANGED`) changes 1000, 1002 or 1010: the notifications are not
display-only, and V21's timing (`ON` at the first answer, `OFF` after
confirmed silence) and R11's notifications after a change at the remote go
back to the owner (Q1) before the first install.

### K6: second displays, moves, one output to two inputs

The first two readings came in the set-up (steps 2 and 3).

1. Move AWOL Probe Projector to Second Probe Room. Read its Connections
   (where its room connection 7000 points) and Example Probe Room's end
   points.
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

### K13: audio routing through the display

1. Add a generic receiver from Composer's database (IR-only), renamed
   **Probe Receiver**, in Example Probe Room: never the house's receiver.
2. Bind Probe Source A's audio out to AWOL Probe TV's audio input **HDMI 1**
   (3000), and AWOL Probe TV's **HDMI 2 eARC Out** (4001) to Probe
   Receiver's HDMI audio input; read what Composer offers for 4001's class
   `HDMI`, and whether it accepts the binding.
3. Make Probe Receiver the room's audio end point (Video Audio End Point) if
   Composer offers it. **K5 Watch Room Variables**; **Clear Log**; Watch
   Probe Source A; **Print Log (in 5 s)**.
4. Disconnect 4001; bind **Optical Out** (4000) to Probe Receiver's optical
   input instead; Room Off, Watch Probe Source A again; **Print Log (in 5 s)**.

**Read**: which bindings Composer accepts; the room's audio path (Composer,
and variable 1009); the `SET_INPUT` lines (`INPUT` 1000 or 3000, `OUTPUT`
4000 or 4001).

**Means** ([V29](../../docs/v1-design.md#2-decisions), §3.3): Composer routes a
source's audio through 3000 and out of 4000 with `has_audio` False: the
audio connections stay in release 1, as the default says. It refuses or never
routes: they are left out (they can be added later). 4001 binds and routes
with class `HDMI`: it ships; otherwise it stays out of release 1.

## Deleting everything

1. Disconnect every binding made in part A3; read each list back.
2. Delete Probe Source A, Probe Source B, Probe Receiver, AWOL Probe TV and
   AWOL Probe Projector (hard to undo), then Second Probe Room and Example
   Probe Room.
3. Remove `awol_probe_net.c4z`, `awol_probe_tv.c4z` and
   `awol_probe_projector.c4z` from `C:\c4-awol\drivers\probes\` and from
   Composer's driver store (`Documents\Control4\Drivers`).
4. Check: a tree search for "AWOL Probe" and "Probe Source" finds nothing,
   and the System Design row count and title equal the baseline
   (`Assert-ComposerUnchanged`). The coordinator stops any server still
   running.

## Calls used

Every call is documented; each probe's `driver.lua` cites the page beside
it, under `~/c4-tools/reference/docs-driverworks-api/source/includes/`:

| Calls | SDK page |
| --- | --- |
| `C4:CreateTCPClient()`, `Connect`, `OnConnect`, `OnRead`, `OnError`, `OnDisconnect`, `ReadUntil` (string and function), `Option("nodelay")`, `Close(false)`, `GetRemoteAddress`, `GetLocalAddress`; `Write` | `14_lua_tcp_client/` (`_1-Overview.md` to `_13-ReadUntil.md`); `Write` has no page: it is the call of `_1-Overview.md`'s example |
| `NetConnect`, `NetDisconnect`, `SendToNetwork`, `ReceivedFromNetwork`, `OnConnectionStatusChanged`, `OnNetworkBindingChanged`, `GetBindingAddress`, `SetBindingAddress`, `SetBindingStatus`, `GetNetworkConnections`, `GetNetworkBindingsByDevice`, `GetDeviceMAC`, `GetControllerNetworkAddress`, `SendWOL`, `SendBroadcast`, `GetBoundProviderDevice`, `GetBoundConsumerDevices` | `32_serial_network_device/` (`_23`, `_24`, `_20`, `_15`, `_27`, `_28`, `_2`, `_16`, `_17`, `_11`, `_10`, `_7`, `_5`, `_22`, `_18`, `_4`, `_3`) |
| `CreateServer`, `DestroyServer`, `OnServerDataIn`, `OnServerStatusChanged`, `OnServerConnectionStatusChanged` | `33_server_sockets/` (`_2`, `_3`, `_5`) |
| `PortInUse` (3.3.1), `GetBootID` (3.3.0), `print` | `9_helper/_13.5-Portinuse.md`, `_5.7-GETBOOTID.md`, `_14-print.md` |
| `GetSupportedDigests`, `Hash` | `6_encryption/_8-GetSupportedDigests.md`, `_9-Hash.md` |
| `SetTimer` (and the handle's `Cancel`), `GetTime` | `34_timer/_1-SetTimer.md`, `_2-GetTime.md` |
| `SendToProxy`, `ReceivedFromProxy`, `GetProxyDevices` | `25_proxy/_6`, `_5`, `_1` |
| `RegisterVariableListener`, `UnregisterVariableListener`, `OnWatchedVariableChanged`, the room's variable ids | `36_variable/_10`, `_11`, `_9`, `_12-ListofRoomVariables.md` |
| `UpdateProperty`, `OnPropertyChanged` | `24_properties/_5`, `_3` |
| `ExecuteCommand`, `GetVersionInfo` | `5_director_command/_1`, `_2` |
| `GetDeviceID`, `GetDriverConfigInfo`, `GetDriverFileName` (3.3.0), `RoomGetId`, `AllowExecute`, `OnDriverInit`, `OnDriverLateInit`, `OnDriverDestroyed`, `OnDriverRemovedFromProject`, `OnBindingChanged` | `22_miscellaneous/` (`_11`, `_13`, `_13.5`, `_33`, `_2`, `_25`, `_25.1`, `_24`, `_26`, `_23`) |
| The notifications `ON`, `OFF`, `INPUT_CHANGED`; the proxy commands logged | `docs-driverworks-proxyprotocol/…/29_tv_protocol_notifications/`, `17_projector_protocol_notifications/`; `28_tv_proxy_commands/`, `18_projector_proxy_commands/` |

The XML elements are cited in each `driver.xml` (`docs-driverworks-xml`: the
TV example's connections and capabilities, ports and their flags, actions,
properties, proxies; the combo driver in the Fundamentals).

**Not served by a documented call**: none of K1 to K16's questions needs an
undocumented call. Two parts are left out on purpose: a silent *address* for
K14 (the probe aims only at the VM; a connect to an address with no host
would put ARP traffic on the house LAN), and K10, a Director start, which is
parked to the owner's next controller reboot (EC §12) and needs no action:
any probe present then logs its start-up lines, which Print Log shows.

## References

- [`v1-design.md` §11.5](../../docs/v1-design.md#115-the-hardware-session-of-2026-12-03):
  the session and checks K13 to K16; [§2](../../docs/v1-design.md#2-decisions)
  and [§3](../../docs/v1-design.md#3-the-release-1-frame): the decisions and
  the frame they settle.
- [`edge-cases-control4.md` §12](../../docs/edge-cases-control4.md#12-composer-checks-that-remain):
  checks K1 to K12; [§3.1](../../docs/edge-cases-control4.md#31-keeping-director-off-tcp-4352)
  and [§4](../../docs/edge-cases-control4.md#4-the-room-and-the-proxy): why.
- [`05-control4-side.md`](../../docs/research/05-control4-side.md) §10: the
  probes P1 to P9 these continue.
- [`composer-remote.md`](../../docs/composer-remote.md): how the Windows
  session works.
- The Modern Forms project's `probes/README.md` and `probes/build_probe.sh`
  (`corytron/c4-modernforms-driver`): the precedent for a throwaway probe
  package.
