# Automatic finding and following on: the beta 6 contract

> **Contract, 2026-12-06, issue #77 (it holds release 2.0, #75).** Round 1
> (§3) ran on 2026-12-06 and every check passed: §4.2 row 1 (Discussion #80);
> Rounds 2 and 3 have not run yet. The design of the feature is
> [`address-follow-design.md`](address-follow-design.md) (AF1 to AF28, its
> cases DS, FW, CT, MD and FM, its checks in §13), folded into
> [`v1-design.md`](v1-design.md) as V46 to V50. This file does not redesign
> it. It says what beta 6 switches on, which checks must pass on the house
> controller first, what each result writes into
> [`config.lua`](../src/awol_ltv3500/projector/config.lua), how the owner
> tests a real address change, and how the gaps found since the betas are
> closed. Where this file and those two differ about **which check gates
> which switch, or how a check is run on this house**, this file wins for
> beta 6 and later.
>
> Code is cited as `file:line` on branch `release/2.0-75`. DriverWorks calls
> are cited by their page under
> `~/c4-tools/reference/docs-driverworks-api/source/includes/` (written `API
> x/y`). Placeholders only ([`scaffold-design.md`](scaffold-design.md)
> §2.2): the projector's address before the test **O** = 10.0.2.160, the
> new address **N** = 10.0.2.161, the controller 10.0.2.10, the VM **A** =
> 192.0.2.7, the Windows VM **B** = 192.0.2.8, **C** = an unused LAN address
> the brief names, the MAC `00:00:5e:00:53:01`.

## 1. Decision

- **Owner, 2026-12-06 (#77).** The question said that the driver ships with
  automatic address finding and following switched off in its code (the
  controller-side checks for writing the address never ran), so `Follow
  Address = On` does nothing yet. His answer: **"Turn it on, then ship."**
  2.0 waits for a beta 6 that has automatic finding and following on and
  has been tested on the controller.
- **Owner, 2026-12-03, still standing:** find the projector by itself and
  follow its address ([`CLAUDE.md`](../CLAUDE.md) "Scope"); no IR; no
  internet; local-only discovery; Control4 is the source of truth
  (`CLAUDE.md:12-15`).
- **How this file reads "on"** (the coordinator's reading, not the owner's
  words): on where the controller software has been measured. AF24 and V46
  ("automatic writes only on measured software", `v1-design.md:554`) are
  safe-side rules, and turning the feature on does not lift them, or any
  other guard of AF1 to AF28. So turning it on means two things. The
  checks of §3 measure OS 3.4.3, and `config.lua` then lists it. If the
  checks show that a write, or the ARP read that confirms it, cannot be
  trusted on 3.4.3, then "turn it on" cannot be met honestly, and the
  question goes back to the owner (§4.3).

## 2. What switches on, and what stays off

### 2.1 Why nothing moves today

`A:block(kind)` (`address.lua:428-435`) turns every automatic write into an
offer (`build_not_measured`) unless four things hold:

- the flag holds (`address.lua:180-181`, copied from `config.lua:147-148`);
- the controller is measured (`address.lua:404-406`). That comes from
  `os_measured` (`driver.lua:486-495`), which compares
  `C4:GetVersionInfo().version` or its first three numbers with
  `MEASURED_OS` (`config.lua:149`). The page is `API
  5_director_command/_2-GetVersionInfo.md`;
- `ARP_LAG_MS` is at most 4000 (`address.lua:408-410`);
- `write_ok` is still true (`address.lua:433`).

Follow gate G1 calls it (`address.lua:1148-1152`), and so do adoption
(`address.lua:1448`, `:1470`) and `prepare_write` (`address.lua:861-866`).

Two parts of the feature are **already live in beta 5** without that gate:

- The searches: `search_for_mine` (`address.lua:1358-1391`) and the
  discovery ladder (`address.lua:1395-1425`). So the controller's
  `C4:SendBroadcast` is already in use (`driver.lua:978-981`; `API
  32_serial_network_device/_18-SendBroadcast.md`).
- The `Use This Address` click (`address.lua:1517-1565`, AF14).

Neither has been tried on a controller (`CHANGELOG.md:205-213`).

### 2.2 What beta 6 turns on

| Switch | Beta 5 | Beta 6 (when §4 passes) | What it does | Set by |
| --- | --- | --- | --- | --- |
| `ADDRESS_FOLLOW` (`config.lua:148`) | false | **true** | follows a moved projector: triggers T1 to T5, then gates G1 to G11, three reads at the candidate, the write, and the ARP confirmation or the undo (address-follow §7) | K3b on both probe shapes |
| `MEASURED_OS` (`config.lua:149`) | `{}` | **`{ "3.4.3" }`** | passes AF24 on any version string whose first three numbers are 3.4.3 (`driver.lua:486-495`; the SDK page shows four numbers, and the Hue project read `3.4.3.<build>-res` on this controller, `~/projects/c4-hue-driver/docs/status.md:227`) | K3b on both probe shapes |
| `ADDRESS_ADOPT` (`config.lua:147`) | false | **true** | finding: an armed device (empty binding, never addressed) that is the project's only device of this driver adopts the one `LTV-3500Pro` that answers (AF5) | K3d on both shapes, K8 route 1, K16 |
| `ARP_LAG_MS`, `WRITE_READBACK_MS`, `EDIT_SETTLE_MS`, `REVERT_MS`, `WRITE_SURVIVES`, `ADOPT_UNDO_CLEARS` (`config.lua:169`, `:172`, `:179`, `:151`, `:152`, `:154`) | defaults | measured | §4.1 | K3a to K3e |

**On the house device only following applies.** It has an address, and
`ever` is set (`address.lua:389-394`). Adoption runs only from the state
"armed", so `ADDRESS_ADOPT` changes nothing there (AF4). It acts on a new
device in a project where it is the only device of this driver.

### 2.3 DriverWorks calls that an automatic act makes for the first time

| Call | Where | Page | What is new |
| --- | --- | --- | --- |
| `C4:SetBindingAddress(6001, X)` | `driver.lua:1008-1011`, called only from the follower (`address_follow.lua:260`; the undo writes back at `:390`) | `API 32_serial_network_device/_16-SetBindingAddress.md` | the driver writes the binding without a click. Never in `OnDriverInit`: the module starts at late init |
| `C4:GetBindingAddress(6001)` right after a write | `address_follow.lua:274-286`, every 250 ms until `WRITE_READBACK_MS` | `API 32_serial_network_device/_2-GetBindingAddress.md` | the read-back |
| `C4:GetDeviceMAC(6001)` right after a write | `driver.lua:932`; `address_follow.lua:292-341`, read at `ARP_LAG_MS` + 0, 1, 3 and 6 s; it needs two equal reads at least 1 s apart within `CONFIRM_MS` | `API 32_serial_network_device/_7-GetDeviceMAC.md` | whether this read follows the write is K3b |
| `OnNetworkBindingChanged` for the driver's own write | `driver.lua:1409`; ignored by the compare with `known` (`address.lua:581-584`) | `API 32_serial_network_device/_28-OnNetworkBindingChanged.md` | it may now fire (K3a, CT12) |

**Not new:**

- `SendBroadcast` (above).
- The TCP reads (`API 14_lua_tcp_client/_1-Overview.md`), now also to the
  candidate host.
- `SetBindingStatus` (`API 32_serial_network_device/_17-SetBindingStatus.md`).

**Never called:** `NetConnect` and `NetDisconnect` (`API
32_serial_network_device/_23-NetConnect.md`, `_24-NetDisconnect.md`). This is
departure AF-D1 (address-follow §10). It is withdrawn only by the K3g
outcome of §4.2.

### 2.4 Code that beta 6 adds

These are the gaps of §6.2 that beta 6 closes. Each is small, and each
amends the contract as stated:

- **G-1, reads at a booting candidate.** Reads that end `refused` or
  `connect_timeout` are retried at `VERIFY_RETRY_MS` (10, 30 and 90 s
  from the start of the window), the same as `busy` is today. This covers
  the reads for a follow, a re-apply or an adoption; a click's reads are
  not retried. DS7 already says that an unreachable candidate is retried;
  the code ends it at once (`finder.lua:451-452`).
  - Without the fix, the owner's real case (FW2: the address changed
    while the projector was in standby, then a Control4 `ON`) follows only
    from T2's 100 s search, and the `ON` lands at about 117 s against a
    120 s window (`config.lua:63`).
  - The cause: `%2LKUP` comes 25.6 s into the boot, about 17 s before
    PJLink accepts (`v1-design.md:3566`). The e2e's FW2 case follows from
    the 100 s search, and its window had to be widened
    (`tests/e2e/projector_e2e.lua:671-679`).
  - G-1 also made the ladder's and the passive path's classification go on
    for up to 90 s after Follow Address went Off (#79; its results were
    already discarded). `finder:abort_pass(why)` ends such a pass: the read
    under way and its retries stop, the candidates not yet classified are
    forgotten, an open window that would classify closes, and the dones
    waiting run with what is known. A pass that a Find Projector click
    opened or joined goes on. The address module calls it wherever it
    abandons the follower's reads: the switch, a dealer's edit and a clear
    (§5.2 of the address-follow contract: every verification cancelled).
- **G-10, AF10(d) at run time (amends AF10).** After two follows in a row
  are undone because ARP did not confirm them, automatic following stops
  for the run. A new block reason, `arp_unconfirmed`, turns candidates into
  offers; the click still works. A restart, an update or the dev window
  clears it.
  - Today only a write that does nothing stops the writes
    (`address.lua:946-951`).
  - An unconfirmable candidate is otherwise tried again every `REJECT_MS`:
    up to about six writes and undos an hour (`address.lua:1022`,
    `config.lua:173`).
- **G-9, clearing is the stop switch, also before `ever` (amends AF4 with
  a rule (c)).** When the dealer clears an address that the driver wrote
  and that is not confirmed (`rec.wrote` set: an adoption being confirmed,
  or one whose address was kept), `ever` is set and the device is stopped.
  Today that branch re-arms the device (`address.lua:585-602`) against
  AF4 and DS13. It matters only while `ADDRESS_ADOPT` is on.
- **One start line** (not new tooling: the log line a dealer reads when a
  move was not followed). At late init and at every change of `Follow
  Address`, log `address: automatic writes: follow <on|off>, adopt
  <on|off>, controller OS <version> <measured|not measured>` at
  `log.always`. The version comes from `os_ok()` (`driver.lua:468-481`),
  passed to the module by the coordinator as `ctx.os_version`.

### 2.5 What stays off, and why

- **`SHARE_UDP` stays false** (`config.lua:150`).
  - It needs K8 with two devices, K9a, K9b and AFK1 (V49,
    `v1-design.md:557`).
  - The house has one projector. The house device holds UDP 4352
    (`docs/status.md:44`), so a probe that bound that port could take its
    datagrams.
  - With the hub dormant, sibling check G7 rests on the ARP check
    (`address.lua:1214-1224`, `:1276`).
- **Measured software only.** OS 4.x and every other 3.x build search,
  read and offer (AF24, CT15).
- **Parked:**
  - AF25, the ARP check before the write through a dynamic binding (K3f).
  - K3r, the 5 and 30 minute saves of K3e, and K10. All three ride with
    the owner's next controller reboot and block nothing
    (`address-follow-design.md:1430-1433`).
- **The frame is unchanged.** No capability, connection, property, event,
  variable or command is added (AF15). Beta 6 is Lua, texts and a comment
  in `driver.xml` (`driver.xml:404-408`). So it is an update in place with
  **no controller reboot**.
- **Never** (AF22): a scan, the internet, IR, a write while an address is
  pending, stopped or switched Off, or a state-changing line to an
  unverified address.

## 3. The hardware checks first (Round 1: probes only)

**Round 1 at a glance:**

- **Who:** the Windows Composer session (WS, [`composer-remote.md`](composer-remote.md)), briefed by the coordinator. The VM runs the listener.
- **Packages:** two throwaway probes, `awol_probe_net` and `awol_probe_projector`, in a scratch room, deleted at the end.
- **Time:** about 70 minutes.
- **The owner:** no hands.
- **Reboot:** none. No step changes a probe's capabilities ([`tools/probes/README.md`](../tools/probes/README.md) "Installing", item 4).
- **The projector:** untouched except K16's one `%2SRCH` broadcast, a read it answers only while on. The room need not be free.

**What the brief must carry:**

- The standing-approval sentence and the reminders of [the probe runbook's briefs section](../tools/probes/README.md#briefs-for-the-windows-session).
- Set every property with its Set button.
- No mouse wheel over property pages.
- Re-select the device after every update.
- Use "Print Log (in 5 s)" for the Lua lines.

**Rules for this round, on top of the runbook:**

- **Never "K9 Bind UDP 4352".** The house device holds the port, and a
  second bind that succeeded would take its datagrams.
- **A probe's 6001 holds only A, B or C**, never the projector's address.
- **The live fake does not run** (G-17; the listener refuses to start
  beside it anyway, `tools/probes/README.md:270-273`).

**Departures from the runbooks, recorded here:**

- **(R-a)** K3's second shape is `awol_probe_projector`, not
  `awol_probe_tv` as V48 says (`v1-design.md:556`). 2.0 ships the
  `projector` proxy, and that probe's 6001 and connections are the
  shipped driver's (`tools/probes/README.md:33-34`; `build.sh` refuses any
  drift).
- **(R-b)** K9 and AFK1 are not run (§2.5). K16's search runs with no probe
  bound, so a reply goes to the house device's socket. That device takes an
  `%2ACKN` from its own address as the projector's report, never as a
  candidate (`listener.lua:360-379`).
- **(R-c)** K8 runs as route 1 only, on one device.
- **(R-d)** The dev-loop check (address-follow §13.7, `v1-design.md`
  §11.4, checklist steps 43 to 47) cannot run on this house: §6.2 G-2
  explains why. Round 3's live test on the house device stands in for it.

| Step | Who | What to do | What to read |
| --- | --- | --- | --- |
| R1-1 | VM | Rebuild the two probes with `tools/probes/build.sh net projector`: `build/probes/` predates the last change to `tools/probes/` (0dda000). Start `python3 -I tools/probes/listener.py serve --bind <VM> --log-dir local/probes --controller <controller>`. Serve only the two packages with `python3 -I tools/serve_install.py --label probes build/probes/awol_probe_net.c4z build/probes/awol_probe_projector.c4z`. Pick C. Give the WS the last two octets of A's MAC; the WS reads B's itself | the listener's `start` line |
| R1-2 | WS | Back up the project and run `Get-ComposerBaseline`. Fetch the packages, check the hashes, then Driver ▸ "Add or Update Driver or Agent…". Create "Example Probe Room" and add **AWOL Probe Network**. Open its Lua tab. **Show State** | the `Director <version>` string, exactly: §4.1 matches `MEASURED_OS` against it |
| R1-3 | WS | ARP warm-up, as in the runbook's K3 set-up: 6001 at A, then **K14 Refused Port (4361)**; 6001 at B, the same click; 6001 back to A | both clicks end (B's may end at its 10 s deadline) |
| R1-4 | WS | **K3a**: on the Network page, edit 6001 from A to B, back to A, then to C, then clear it, waiting 3 s after each | each `OnNetworkBindingChanged` (none, one, or false then true), with the time between a false and its true |
| R1-5 | WS | **K3b, the gate.** Type 6001 = A. Then **K3 New Address** = A, B, A, B, C, A, each time Set, then **K3 Set Address**, and wait for the 6 s series. Afterwards re-select the device and read Connections ▸ Network; close and reopen the page and read it again | each series (`GetBindingAddress` and `GetDeviceMAC` at 0, 0.5, 1, 2, 3 and 6 s), the callbacks, and what the page shows |
| R1-6 | WS | **K3g**: 6001 at A, **K3 New Address** = A, then **K3 Set Address + Connect** | Last Result (`ONLINE`, `OFFLINE`, the final `GetDeviceMAC`); on the VM, the listener's `accept` and `fin` on 4660 |
| R1-7 | WS | **K3d**: clear 6001 on the page. **K3 Set Address** A into the empty binding. **K3 Clear Address**. Then the cycle: A, clear, B, clear, A | each series and the page: whether the empty binding takes a write, whether `""` clears it, and whether a write after a clear reads back with the new host's MAC |
| R1-8 | WS | **K3e, the 1-minute part**: after a driver write (B), Set **K3 New Address** to another value and File ▸ Save. Open the Network page and Cancel. **K3 Read Address** after each. Wait 1 minute after the write, File ▸ Save, **K3 Read Address** | whether 6001 reverts, and how long after a save |
| R1-9 | WS, VM | **K16**: **K16 Broadcast SRCH to port 4352**. Optional, since the house's wakes already show `SendWOL` (`docs/status.md:41`): **K16 Wake-on-LAN to port 8096** | on the VM, one `%2SRCH` datagram on UDP 4352 from the controller and its destination (a directed or the limited broadcast) |
| R1-10 | VM, WS | **K3c**: at least a minute after R1-1, the VM runs `tools/probes/build.sh net` and serves that one package. The WS updates the probe in place, re-selects it and runs **Print Log (in 5 s)** | the Network page, and the `OnDriverLateInit DIT_UPDATING; 6001 address …` line: is it still B, the driver's last write? |
| R1-11 | WS | Add **AWOL Probe Projector** to the same room and run its **Show State**. Warm ARP again from the net probe (R1-3), right before. Then on the projector probe, type 6001 = A and run K3b's sequence (A, B, A, B, C, A), with the page read afterwards. If a write to A or B reads nil throughout, warm again and repeat that write once | as R1-5 |
| R1-12 | WS | **K3d** on the projector probe (as R1-7) | as R1-7 |
| R1-13 | WS | **K8 route 1** on the projector probe: **K8 List Devices Of This Driver**, then **Print Log (in 5 s)** | `GetDevices({ C4iNames = … })` whole: how many entries, their keys, and whether one key equals the device id the probe prints |
| R1-14 | WS, VM | Clear both 6001 addresses. Delete both probe devices and the room, and remove the two packages ([runbook "Deleting everything"](../tools/probes/README.md#deleting-everything)). Run `Assert-ComposerUnchanged`. The VM stops the listener (Ctrl-C) | the baseline matches; the redacted listener log, with placeholders, goes to #77 and to Discussions |

The detail of every probe step is in the runbook's
[K3](../tools/probes/README.md#k3-an-address-change-and-the-drivers-own-address-write-a-to-g)
and [K16](../tools/probes/README.md#k16-wake-on-lan-and-the-search-broadcast-leave-the-controller)
sections.

## 4. Pass and fail rules, and what each result writes

### 4.1 Per check

Two definitions for K3b. **N** is the first sampled offset (0, 0.5, 1, 2, 3
or 6 s) from which every later `GetDeviceMAC` read equals the new host's
MAC. **R** is the first offset at which `GetBindingAddress` equals the
written value.

| Check | Pass | Writes into `config.lua` | Fail |
| --- | --- | --- | --- |
| **K3b**, `awol_probe_net` | All four hold, at every write: (1) R ≤ 3 s; (2) the page shows the last value after re-selecting the device and after reopening the page; (3) at writes to A or B, N ≤ 2 s; (4) at the write to C, nil or empty from N on, never the old host's MAC | together with the second shape: `MEASURED_OS = { "3.4.3" }`; `ADDRESS_FOLLOW = true`; `ARP_LAG_MS` = max(1000, 1.5 × N) (N = 2 s gives 3000); `WRITE_READBACK_MS` = 2000 if R ≤ 1 s, else 2 × R. Write the exact Director string into #77 | (1) or (2) fails: AF10(c). (3) or (4) fails: AF10(d), meaning stale, nil at A or B, keyed to the device, or N = 3 or 6 s (1.5 × N would exceed the 4000 cap of `address.lua:408-410`). In each case both flags stay false (§4.2) |
| **K3b**, `awol_probe_projector` | the same four, and both shapes pass | `ARP_LAG_MS` takes the larger N of the two shapes | the shapes disagree: `MEASURED_OS` stays `{}` (V48) |
| **K3d**, both shapes | (a) the empty binding takes a write (R ≤ 3 s, the page shows it); (b) `""` clears it, and in the cycle each write reads back and its MAC is the new host's | (a) and K8 and K16 pass: `ADDRESS_ADOPT = true`. (b) also passes: `ADOPT_UNDO_CLEARS = true` (`address_follow.lua:371-383`) | (a) fails: `ADDRESS_ADOPT` stays false, and following is unaffected (DS16). (b) fails: `ADOPT_UNDO_CLEARS` stays false, adoption is still allowed, and a failed adoption keeps the address and holds (AF12) |
| **K8**, route 1 | one entry for the device, keyed by the id that `GetDeviceID` returns (`API 22_miscellaneous/_9-GetDevices.md`, `_11-GetDeviceID.md`) | none (a condition of `ADDRESS_ADOPT`) | no entry, only a proxy id, or two entries for one device: `alone()` (`address.lua:447-461`) could never be true, so `ADDRESS_ADOPT` stays false and adoption stays offered. A fix to `family.lua` goes to a later release |
| **K16** | the VM logs the controller's `%2SRCH` on UDP 4352 | none | §4.2, row 3 |
| **K3a** | any callback pattern (CT11) | if a false and its true came more than 1.5 s apart: `EDIT_SETTLE_MS` = that gap + 1000, at most 5000 (otherwise an edit could read as a clear, `address.lua:585`) | none |
| **K3c** | the address survives the update | `WRITE_SURVIVES` stays true | it reverts: `WRITE_SURVIVES = false` (AF10(b)) |
| **K3e** | no revert | `REVERT_MS` stays 0 | a revert within seconds of a save: `REVERT_MS` = the shortest window that covers it, at most 30000 (AF10(e)) |
| **K3g** | (recorded) | none if K3b passed: AF-D1 stands, with K3g's result written beside it | see §4.2, row 6 |

The header of `config.lua` says that a check's result is a change to that
file and nothing else (`config.lua:1-9`). Each changed line names its check
and the date. The comment at `config.lua:145-150` is corrected to name its
checks: K3b and K3d for the flags, K8 route 1 and K16 for adoption, and
AFK1, K8 and K9a for `SHARE_UDP`.

### 4.2 What ships, by outcome

| # | Round 1 shows | Beta 6 ships | Rounds |
| --- | --- | --- | --- |
| 1 | everything in §4.1 passes | **following and finding on**, as the owner asked | 3 |
| 2 | K3b passes; K3d (a) or K8 fails | following on; finding stays offered (`ADDRESS_ADOPT` false). The house loses nothing: its device has an address | 3 |
| 3 | K3b passes; K16 fails | following on. Adoption off. The searches T2 to T5 and the ladder send nothing: V50 asks for that, and no switch exists today, so the address owner adds `SEARCHES` (default true; false then) to `search_for_mine` and the ladder, read from `config.lua`. A move is followed from the projector's own `%2LKUP` (T1). The manual says so | 3 |
| 4 | K3b fails on either shape (AF10(c) or (d), or the shapes disagree) | **no beta 6 with following.** An issue labelled `question` gives the owner AQ5's answer (`v1-design.md:554`): nothing can move the address safely on this controller. 2.0 then ships as beta 5 does (search, offer, click), unless he chooses row 6 | 1 |
| 5 | K3e or K3c shows a revert | only the values of §4.1 change; following is still on, and a revert costs one click (AF10(b), (e)) | 3 |
| 6 | K3b fails with stale or nil ARP, but K3g shows that `NetConnect` fixes it | a code change: every write ends with a one-shot `NetConnect(6001, 4660)` and `NetDisconnect` (`API 32_serial_network_device/_23-NetConnect.md`, `_24-NetDisconnect.md`). V4 is amended and AF-D1 withdrawn. The display probes need the K3g action for V48, which means a probe change and K3b-with-connect again on both shapes | 3 + 1 |

### 4.3 If following cannot be turned on

A fallback that only looked like "on" would break AF1: an address the
Network page does not show, or a follow confirmed by a stale ARP read. So
in row 4 the flags stay false in every build. The findings go to #77 as
comments with placeholders, and the owner decides.

## 5. Beta 6: the install, and the owner's test of a real address change

### 5.1 Build and release (VM, coordinator)

1. Settle `config.lua` per §4. Integrate §8's work. Run `tools/check.sh`,
   `tools/e2e_projector.sh` (CI does not run e2e) and `tools/build.sh`.
   Merge the pull request that closes #77.
2. Release `2.0-beta.6`. The codename and blurb of 2.0 stay
   ([`prerelease-design.md`](prerelease-design.md)). The changelog's
   `Unreleased` entry gains the beta 6 lines, and "Known limits"
   (`CHANGELOG.md:205-213`) is rewritten.
3. Open the desired-state pull request (`deploy/house.yaml`); on merge, run
   `python3 tools/deploy.py start`. Its `BRIEF.md` is Round 2's brief
   ([`cicd-gitops-design.md`](cicd-gitops-design.md)).

### 5.2 Round 2: the install (WS, about 15 minutes, no owner, no reboot)

1. Install from `BRIEF.md`: fetch, check the hashes, Driver ▸ "Add or
   Update Driver or Agent…", **an update in place**. No `<capabilities>`
   change, so "Restart Director?" is not expected. If Composer asks, answer
   Yes and report it; nothing waits on a reboot.
2. Re-select the device. Read Driver Version (beta 6's build), Status,
   Attention (None), Control Ports (ends `UDP listen`), Follow Address
   (`On`), MAC Override (unchanged; report its last two octets only) and
   **Projector Address**.
   - Projector Address must be the bare address O. If it ends in
     ` (not followed)` (`texts_address.lua:401`), stop and report: a pending
     address blocks every follow (G3, AF2).
3. Set Debug Mode `On` (it turns itself off after 8 hours,
   `config.lua:111`). Open the Lua tab. Set Follow Address `Off`, then
   `On`.
   - Read the start line of §2.4: `follow on, adopt on|off, controller OS
     <version> measured`.
   - `not measured` means the version string does not match `MEASURED_OS`:
     stop, and the coordinator corrects the list.
4. Only if the projector is already on: **Find Projector**. `Found
   Projectors` lists O as `(this projector)`, and the address does not
   change (checklist step 6, `composer-checklist.md:192-200`). This is K16
   end to end. If the projector is off, the step moves to Round 3.
5. `python3 tools/deploy.py done --devices 1`.

### 5.3 Round 3: a real address change (the owner and the WS, the room free, about 30 minutes)

**Set-up:**

- The house device is the only test subject.
- The owner's hands are asked for **one step at a time**: one ask, then
  wait for his "done".
- The WS keeps the Lua tab open (only live lines show), reads Last Action,
  Status, Attention, Power State and Projector Address every 10 s, and
  copies every `address:`, `follower:`, `finder:` and `listener:` line
  with its time.
- **Before the round**, the coordinator picks N. It must be in O's /24 (G6)
  and outside the router's DHCP pool (from the owner's notes in `local/`),
  and one ping from the VM must get no answer. This is one address, not a
  scan; the no-scan rule binds the driver.
- The projector's remote IP stays the controller.
- **Reboot: none.**

| Step | Who | Ask or action | Expected (fail: §5.4) |
| --- | --- | --- | --- |
| F0 | **OWNER (ask 1)** | "Is the room free for about 30 minutes? If the projector is off, pick its source on a Navigator so that it comes on." | Power State `On` |
| F0b | WS | If Round 2 skipped it: **Find Projector** | O `(this projector)` (K16 end to end) |
| F1 | **OWNER (ask 2)** | "In the projector's network settings, change the IP setting from automatic to manual: address N. Keep the mask, gateway and DNS as shown. Save, and tell me the time." | Within about 60 s: Last Action `Followed to N`; Projector Address N; Connections ▸ Network shows N after re-selecting the device and again after reopening the page (AF1 on the real shape). Power State stays `On`, never Off (AF27), and Attention stays None. Then the WS clicks **Test Connection** (a read): `PJLink ok …, MAC same`. The log says what triggered the follow: a `%2LKUP` from N (T1, AFH1's open question F12) or T3's search after the next poll (at most `POLL_ON_MS`, 30 s, `config.lua:44`) |
| F2a | WS | Set Follow Address `Off` | `Follow is Off` |
| F2b | **OWNER (ask 3)** | "Set the projector's IP setting back to automatic, as it was, and save. Then put it in standby with the remote's power key, and tell me when it is off." | The projector returns to its DHCP address (O). An announced address may show as an offer (`moved`, unverified). Power State `Off`, reported as turned off outside Control4 (true: the remote did it). Nothing is written |
| F2c | WS | After Power State has read `Off` for a minute, set Follow Address `On` | nothing is written: the projector is silent |
| F3 | **OWNER (ask 4)** | "Pick the projector's source on a Navigator or the Halo, and tell me when the picture shows." | Wake-on-LAN by MAC, then a `%2LKUP` from O at about 26 s. The reads at O are retried until PJLink answers (about 42 s; the G-1 fix). Then the write and the ARP confirmation: Last Action `Followed to O`, then the `On` lands with HDMI 2 about 55 to 75 s after the press (an unmoved projector: 42 and 43 s in beta 5, `docs/status.md:41`). No Power On Failed. Projector Address O, and the page shows O |

**Results:**

- F1 and F3 passing means FW1 and FW2 work on the house.
- The round makes two follows, within the cap of 3 an hour
  (`config.lua:182`).
- It ends where it started: the projector on its own DHCP setting at O,
  and the binding at O. Nothing needs putting back.
- The findings go to #77 and Discussions with placeholders: the time of
  each follow, which trigger moved it, and whether `%2LKUP` came at an IP
  change with the link up. AFH1 asks that last one, and it sets the default
  of the fakes' `udp.lkup_on_address_change`.

### 5.4 Undo, and putting the projector back

At any surprise, in this order:

1. **WS: Follow Address `Off`.** Searches, reads and writes stop at once
   (AF13; `address.lua:429`, `:1360`). A follow still waiting for its ARP
   confirmation undoes itself within `CONFIRM_MS`, 10 s (AF12).
2. **The owner, one ask:** "Set the projector's IP setting back to
   automatic, as it was." If it is in standby, he turns it on with its
   remote first.
3. **WS:** if Connections ▸ Network does not hold the projector's address,
   type it there. The address comes from Find Projector or the
   coordinator. It is pending until the projector answers there, then the
   row reads bare. If the follow caps hold (`flapping`), **Use This
   Address** bypasses them (AF11).
4. **Beta 6 itself:**
   - Either leave Follow Address `Off` on the device until a fix,
   - or go back to beta 5: a desired-state pull request naming
     `v2.0-beta.5` build 65, then `deploy.py start`. That is an update in
     place, with no capability change since beta 5 and no reboot.

## 6. Lifecycle in beta 6

### 6.1 The cases (A automatic, O offered with one click, F forbidden without a click)

| Case | Beta 6 | Source |
| --- | --- | --- |
| The projector's address changes while it is on (FW1) | **A**: T1, or T3 at the first silent poll; gates, reads, write, ARP twice | AF6, AF7; F1 above |
| The address changes while it is in standby, then a Control4 `ON` (FW2) | **A** inside the wake: the `ON` lands at about 60 s thanks to G-1 | AF27, FW2; F3 above |
| Moved in standby, then switched on by its remote, and no `%2LKUP` reaches the controller (FW30) | **O**: Find Projector, then Use This Address; or the next `ON` (T2) | AF6 |
| Old address taken by another host (FW3) | **A** with the projector on (one search per held episode); **O** with it asleep (G-6) | `edge-cases-projector.md:187` |
| The dealer types an address (FW4, FW5, FW6) | **F** until the projector answers there (pending, persisted) | AF2 |
| The dealer clears the address (FW27, DS13) | **F**: stopped. With G-9 this holds during an adoption's confirmation too | AF4 (c) |
| `Follow Address` Off (FW7, DS14) | **F** search, read and write; **O** an announced address | AF13 |
| 3 follows in an hour or 6 in a day (FW12) | **F** until the guard clears; **O** the click | AF11 |
| Two unconfirmed follows in a row | **F** for the run; **O** the click (new, G-10) | AF10 (d) |
| Wi-Fi interface, outside the /24, a hostname, no stored MAC (FW25, FW8, FW28, FW22) | **O**, **O**, **F**, **F** | AF19, AF20 |
| A forged `%2LKUP` or `%2ACKN` (FW14) | **A** read-only checks; written only with ARP equal to the stored MAC twice, undone otherwise | AF7, AF12 |
| Replaced unit, another MAC (FW20) | **F**; **O** `Use This Projector`. With MAC Override typed, the dealer must change MAC Override too (G-4) | `edge-cases-projector.md:188` |
| Update in place or Director restart during a follow (CT2, CT3, FW18) | **A**: the reconcile confirms or undoes | AF9 |
| Composer's saved copy puts the old address back (CT13) | **O**: pending, one click (`REVERT_MS` per K3e) | AF10 (e) |
| A project backup restored (CT6, G-7) | **A** as CT6 with an empty store; **O** (pending) when the store survives and the backup is older than the last follow | AF28 |
| A controller on unmeasured software (CT15) | **O** | AF24 |
| A new device, the project's only one, projector on (DS1) | **A** if `ADDRESS_ADOPT` ships on | AF5 |
| A new device, projector in standby (DS2) | **A** at its boot from `%2LKUP` (with G-1's retries); the ladder otherwise | DS2 |
| Two devices or two projectors (DS4, DS11, MD) | **O**; with the hub off only the device holding UDP 4352 finds or follows (G-8) | AF5, MD6 |

### 6.2 The gaps found after the betas, and how each is closed

| Gap | Severity | Closed by |
| --- | --- | --- |
| **G-1**: a follow inside a wake waits for the 100 s search (`finder.lua:451-452`) | high | **beta 6 code** (§2.4); FW2's spec and e2e get a timing bound (§8) |
| **G-2**: no on-controller path for the dev-loop check. The house device holds UDP 4352, so a scratch device cannot hear (`address.lua:438-443`), is not alone (`:1471`), and fails ARP against the VM's MAC | high | **this contract**: probes for Director's half (§3), Round 3 on the house device for the driver's half, departure (R-d) recorded. Adoption is not shown live on this controller: its evidence is K3d, K8, K16, the specs and the e2e |
| **G-3**: no gate has run, and V48 names a stale shape | high | **Round 1** (§3, R-a) |
| **G-4**: a replaced unit with MAC Override typed: Use This Projector says it landed, but the override keeps the old MAC (`identity_clicks.lua:131-147`, `actions.lua:384-405`) | medium | **beta 6 manual**: change MAC Override to the new unit's. A refusal text follows in a later release (an issue) |
| **G-5**: Attention `other_unit` never comes from T2 to T5 (`address.lua:1383`) | medium | later (an issue); Find Projector lists `another unit` now |
| **G-6**: asleep, old address taken by another PJLink host: `ON` refused before Wake-on-LAN (`power_seq.lua:24`) | medium | later (an issue: Wake-on-LAN plus T2 in a held episode). Manual: turn it on with its remote, Find Projector, Use This Address |
| **G-7**: an older backup restored while the store survives leaves the address pending | medium | **documented** (manual, CT6 above); the click clears it |
| **G-8**: two projectors with the hub off | medium | **documented** (manual): with two projectors, type each address or MAC Override. Not this house |
| **G-9**: a clear before `ever` re-arms (`address.lua:585-602`) | medium-low | **beta 6 code** (§2.4) |
| **G-10**: failed follows are not capped | medium-low | **beta 6 code** (§2.4) |
| **G-11**: an edit inside the write window is taken at the next compare (≤ `SYNC_MS`, 30 s) | low | accepted. The next compare makes the edit pending; nothing is overwritten |
| **G-12**: firmware `V2.` would never be followed (`address_follow.lua:188`) | low | later, when such firmware exists. The safe side: it is held, never moved |
| **G-13**: a whole-house power cut | low | **documented** (manual): the next `ON` finds it (T2), or Find Projector |
| **G-14**: a datagram without a MAC from an unknown address is dropped (`listener.lua:392-393`) | low | later (optional) |
| **G-15**: the contract, the manual and the checklist predate betas 3 to 5 | low | **beta 6 docs** (§8, P4) |
| **G-16**: Use This Address during a follow says `nothing_to_use` (`address.lua:1532`) | low | later (a text) |
| **G-17**: the live VM fake announcing the real MAC is a forged T1 | low | **rule** in [`fake-projector-design.md`](fake-projector-design.md) (P4): the live fake never carries the house projector's MAC while a build with following on is installed |

## 7. Control4 guidelines

The items of [`c4-av-guidelines.md`](c4-av-guidelines.md) that apply, as
address-follow §10 meets them. Beta 6 changes only the status column of
that checklist (P4).

| Item | How beta 6 meets it |
| --- | --- |
| A59, A77 (the address on the Network page; following a change) | The page stays the one place, and the typed address wins (AF1, AF2). The driver moves 6001 with `SetBindingAddress` (`API 32_serial_network_device/_16-SetBindingAddress.md`), and only on software that K3b measured (AF24). Round 3 checks that the page shows the address in force on the house. Status: "Built; measured on OS 3.4.3 (K3b, both shapes); shown on the house (Round 3)". A77 remains this project's reading of the SDK (AF23) |
| A40, A41 (the network connection; suppressed connection events) | 6001 keeps every port flag False and its events suppressed. Departure **AF-D1** (no `NetConnect` after the write) stands, with K3b and K3g as its evidence, or is withdrawn in §4.2 row 6 |
| A51, A75 (texts; `SetBindingStatus`) | Every new reason (`arp_unconfirmed`) has a Status or Attention text that fits the field (`row_width_spec`). `SetBindingStatus(6001, "online")` follows the first answer at the new address (`API 32_serial_network_device/_17-SetBindingStatus.md`) |
| A70 | the retries of G-1 are timers; nothing waits in a loop |
| A72 (start-up does not act) | start-up only reads and searches. It may write the address of an armed device after AF5's checks, never a command to the projector (AFA4) |
| A73 | `OnDriverDestroyed` cancels searches, retries and the confirmation (unchanged) |
| A24, A78 to A80 (the frame) | no capability, connection, property, event, variable or command added. Update in place, no reboot |
| A83 (OS versions) | every call is 3.3.0 or older (address-follow §10); the automatic writes run on 3.4.3 only |
| A84, A88 | another AWOL line or brand is never adopted or followed; SDDP does not apply, and the PJLink search stands in for it |

No new departure is proposed.

## 8. Files

**How the work is split:**

- Four writers work in parallel with Round 1. None of their work depends
  on its results.
- `config.lua` waits for Round 1, and it is the coordinator's.
- No agent runs git. Each brief names these files as the only ones the
  agent may edit, and says that others are editing the rest of the
  checkout.

**Conventions for every brief:**

- Lua 5.1, tabs, `.luacheckrc`, busted style, the fake runtime in
  `tests/helpers/fake_c4.lua`.
- Every brief tells its agent to read the Control4 AV guideline sources
  (`CLAUDE.md:13`) and this file's §7.
- **Specs that need the shipped values** are written against §4.2 row 1:
  `ADDRESS_FOLLOW` and `ADDRESS_ADOPT` true, `MEASURED_OS = { "3.4.3" }`.
  The coordinator lands `config.lua` in the same commit, or adjusts both
  if Round 1 ends in another row.

| Owner | Files (create or edit) | Work | Done when |
| --- | --- | --- | --- |
| **P1** finder | `src/awol_ltv3500/projector/finder.lua`, `src/awol_ltv3500/projector/address_follow.lua`, `tests/spec/finder_spec.lua`, `tests/spec/follower_spec.lua` | G-1: retry `refused` and `connect_timeout` at `VERIFY_RETRY_MS` for follow, re-apply and adoption reads, but not for a click's reads (Find Projector's classification, Use This Address). The status after the last try is `unreachable` | `busted tests/spec/finder_spec.lua tests/spec/follower_spec.lua` and `luacheck src tests` pass. A spec shows a candidate refused until 42 s being written after the +30 s retry |
| **P2** address | `src/awol_ltv3500/projector/address.lua`, `src/awol_ltv3500/projector/texts_address.lua`, `src/awol_ltv3500/projector/texts_reasons.lua`, `tests/spec/address_spec.lua`, `tests/spec/texts_spec.lua`, `tests/spec/row_width_spec.lua` | G-9, G-10 (reason key `arp_unconfirmed`; `WHY` text `ARP failed`, reasons text `auto-follow stopped`), the start line of §2.4. If §4.2 row 3 holds, the `SEARCHES` switch. Rewrite `address_spec.lua:361-382` ("every flag defaults off") for the shipped values: it follows on 3.4.3 and offers on 3.4.2 | its specs, `luacheck`, and `python3 tools/lua_limits.py` pass |
| **P3** end-to-end specs | `tests/spec/lifecycle_spec.lua`, `tests/spec/complaint_spec.lua`, `tests/e2e/projector_e2e.lua`, and any other file under `tests/spec/` that relies on the flags-off defaults, except P1's and P2's | Pin `MEASURED_OS = {}` where a case means "unmeasured" (`lifecycle_spec.lua:2850`, and `:1641`'s "off until K3"). Add a four-part version string (`3.4.3.12345`) that matches, and `3.4.30.1` that does not. FW2: the `ON` lands within 75 s on the measured boot timeline (`complaint_spec.lua:2936`, `tests/fixtures/fake_projector.json:48-49`). The e2e's FW2 follow comes from T1 or T2's first search, not the 100 s one (`projector_e2e.lua:671-679`) | `busted tests` passes; the coordinator runs `tools/e2e_projector.sh` |
| **P4** docs | `src/awol_ltv3500/www/documentation.html`, `docs/composer-checklist.md`, `docs/address-follow-design.md` (a dated amendment block at the top only), `docs/v1-design.md` (V46, V48 and V50 status cells, and a note at §11.4), `docs/c4-av-guidelines.md` (A59, A77, A40 status), `tools/probes/README.md` (R-a, and the rule "no K9 bind while a house device holds UDP 4352"), `docs/fake-projector-design.md` (the G-17 rule) | The manual drops "in this release" and "switched off" (`documentation.html:94`, `:131`, `:137`, `:373`, `:375`, `:376`, `:401`), and adds the `arp_unconfirmed` texts and the G-4, G-7, G-8 and G-13 lines. The checklist gets a section for beta 6 (Round 2 and Round 3 as §5) and marks steps 43 to 47 "cannot run on this house" (R-d) | `python3 tools/check_links.py` passes, and every text matches P2's words |
| **Coordinator** | `src/awol_ltv3500/projector/config.lua`, `src/awol_ltv3500/driver.lua` (`ctx.os_version` for the start line, `driver.lua:1036-1046`), `src/awol_ltv3500/driver.xml` (the PENDING comment at `:404-408` only; the tooltip already describes on), `CHANGELOG.md`, `docs/status.md`, `docs/README.md` (an index line for this file: a contract, not the front page), `deploy/house.yaml` (the desired-state pull request) | §4 into `config.lua`; integration; `tools/check.sh`, `tools/build.sh`, the e2e; the release and both rounds' briefs | §5 done; #77 closed with the build; #75 continues from beta 6 |
