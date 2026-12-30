# Finding and following the projector's address: the contract

> **Contract, 2026-12-03, second draft (revised after three adversarial
> reviews: the SDK and the documented calls, the owner's goal, and the fit
> with the code and the sibling contracts). Design only: no code for it
> exists.** The owner's answers of 2026-12-03 reverse two rules of the v1
> contract ([`v1-design.md`](v1-design.md)): the driver finds the projector's
> address by itself, and it follows the projector when the address changes
> ("lets go ahead and make it follow IP address if it changes"). This file is
> that feature's contract, the one `CLAUDE.md` asks for before any automation:
> the lifecycle corner cases of both sides, each decided as **automatic**,
> **offered** (one click) or **forbidden without a click**, and the machinery
> that follows from them. It rests on [`edge-cases-projector.md`](edge-cases-projector.md)
> (EP: A1 to A9, its seven "rules behind every row", the 14 design rules of
> its section 10, question Q1, whose recommendation was a guarded automatic
> follow), [`edge-cases-control4.md`](edge-cases-control4.md)
> (EC: N1 to N12, section 3, section 11, rule 2, checks K1 to K12), v1-design
> V4, V16 to V18, §4.13, §4.14, §5.6 and §6.4, the code as built
> (`identity.lua`, `listener.lua`, `actions.lua`, `driver.lua`, `power.lua`,
> `power_seq.lua`, `transport.lua`, `queue.lua`), and the firmware re-read
> ([`research/08-firmware-reread.md`](research/08-firmware-reread.md)
> R2.4, which wins over `00` and `04`).
>
> **Where this file and `v1-design.md` differ, this file wins** for the rows
> named in section 12; the coordinator folds them into `v1-design.md` in the
> same pull request that builds this, together with the other contracts of
> the same day (section 12.10). No packet was sent to any device for this
> document, and nothing in it was tried on the house or on the projector:
> every claim carries its source or says what would settle it.
>
> **Authority after the fold, 2026-12-03 (later the same day).**
> `v1-design.md` now carries the fold (V34 = AF1 to AF28, with V46 to V50, V60
> to V62 and V64): its precedence block orders the texts as the decision set
> (V37 to V67) and its §13 first, this file for the address, the switch, the
> record and the hub second, v1's earlier text third. That replaces the
> sentence above that this file wins where the two differ. Four things in this
> file are **superseded** by the decision set and are marked where they stand:
> the **property order** of sections 12.1 and 12.2, now V60's (rows 17 to 20);
> the **work split and its order** of section 14 and the shared-file list and
> order of section 12.10, now `v1-design.md` §12.2 (V61, V67), which has no
> global piece 0 barrier, has the coordinator do only the wave-0 pure move of
> `rows.lua` out of `driver.lua` and then gives that file to P11 (V61, V62),
> and gives the end-to-end specs to P18; the claim in **AQ4** that the first
> install needs a controller reboot (V64); and the **record class of the Use
> This Address row** of section 12.5 (an address record that no tally counts),
> which `v1-design.md` §1.2 and §10.6 make an **action's** record, counted
> like every other action. The questions AQ1 to AQ8 were decided
> without asking (V46, v1 §13.2): they are **not** answers of the owner
> (section 15).
>
> **What the second draft changed**, so that the coordinator and the sibling
> contracts see it at once:
> 1. A follow is confirmed by ARP equal to the **stored MAC**, read only after
>    the controller has been shown to track a write (K3b); a report's "vouch"
>    (the Wi-Fi allowance) no longer confirms an automatic write, so a Wi-Fi
>    projector is an offer (AF7, AF19).
> 2. Nothing state-changing, and no PJLink digest, goes to an address that is
>    not yet confirmed; the wait is one primitive, `address:when_settled`,
>    which `power_seq` and the queue use, never `identity:held()` (AF26,
>    §7.5).
> 3. Adoption is automatic only for the **one device of this driver in the
>    project**; with several devices it is offered (AF5).
> 4. `ever`, `wrote`, `pending` and `adopted` are defined once, the reconcile
>    table is first-match, every driver write goes through one function that
>    updates `known`, and a dealer's edit is found by comparing the binding,
>    never by trusting a callback (AF2, AF8, §5).
> 5. A follow keeps the power machine's state and is decided before silence is
>    announced (AF27); a command that arrives in the gap waits instead of
>    failing (FW29).
> 6. The automatic writes are built behind switches that ship **off** until K3
>    has run, and run only on controller software K3 measured (AF24); the
>    omitted `NetConnect` is a recorded departure (AF8, AF-D1).
> 7. Every id this file adds is prefixed (AFA, AFK, AFH, AFC) and the property
>    is appended after Inputs, as `power-timing-design.md` does for its own
>    (section 12.10).
>
> **Amended 2026-12-04 by [`projector-driver-design.md`](projector-driver-design.md)
> L1, L2 and L4 (release 2.0), which win over this file where they differ.**
> (1) **"This driver" is a family of file names**: `awol_ltv3500` and 1.0's
> `awol_projector`. The sibling lookup of §8.2 passes both, comma-separated,
> as `C4iNames` (API `22_miscellaneous/_9-GetDevices.md`), and the device's
> own `GetDriverFileName()` is kept; a failed lookup is still "unknown", never
> "alone" (AF3). So AF5 (b)'s "only device of this driver" counts a 1.0
> device (adoption is then offered, never automatic), and the hub lists it
> among the siblings it asks. AF3's claims and the finder's `claimed` marks
> do **not** cover a 1.0 device: they come from the sibling round (`AWOL_WHO`
> and `AWOL_IAM`, §8.3), which a 1.0 device (build 40) never answers, so its
> silence leaves every round incomplete (G7 then rests on the ARP check, as
> AF3 says for an unknown lookup) and `Use This Address` does not refuse its
> address. The one check that sees a 1.0 device's address is L4's "Also
> controlled by": the address on its Network page (6001), read with
> `C4:GetBindingsByDevice` (API `32_serial_network_device/_2.5-GetBindingsByDevice.md`)
> or, when that carries none, `C4:GetNetworkBindingsByDevice` (API
> `32_serial_network_device/_10-GetNetworkBindingsByDevice.md`; which of the
> two carries the address is K8/PQ4), equal to this device's (L2 (a) reads
> the same address); a device of 2.0 or later is matched by that address
> and, while the hub is on (`SHARE_UDP`), by the MAC of its `AWOL_IAM`. (2) **UDP
> 4352**: a device with no address does not bind while a family device that
> has one exists; a device binds at once when it gets an address; and a failed
> bind retries at 2 s, 10 s and 60 s, then every 60 s, never hourly (in place
> of §8.2's `LISTEN_RETRY_MS` after the hub's steps). A 1.0 device (build 40)
> never releases the port while it exists, so a new device takes it within a
> minute of the 1.0 device's deletion.
>
> **Amended 2026-12-06 by [`follow-enable-design.md`](follow-enable-design.md)
> (#77, 2.0 beta 6), which wins over this file for which check gates which
> switch and how a check is run on this house.** The owner, asked whether 2.0
> should ship with the automatic writes still switched off: "Turn it on, then
> ship." (1) **The switches.** Beta 6 ships `ADDRESS_FOLLOW` and
> `ADDRESS_ADOPT` true and `MEASURED_OS = { "3.4.3" }`, set by Round 1's K3b
> on both probe shapes, K3d, K8 route 1 and K16 on the house controller, with
> `ARP_LAG_MS` and the other values of §12.4 from the same checks; `SHARE_UDP`
> stays false. **Round 1 ran on 2026-12-06 and every check passed** (that
> file's §4.2 row 1; Director `3.4.3.727848-res`; Discussion #80): at every
> write `GetBindingAddress` read the written address and `GetDeviceMAC` the
> new host's MAC from the first read at 0.0 s, and nil at an address with no
> host, on both shapes, so `ARP_LAG_MS` stays 1000 and `WRITE_READBACK_MS`
> 2000; a page edit's false and true came 3 to 5 ms apart, so
> `EDIT_SETTLE_MS` stays 2000; no revert (`REVERT_MS` 0); the write survived
> an update in place (`WRITE_SURVIVES` true); the cycle write, clear, write
> worked (`ADOPT_UNDO_CLEARS` true). K3g: a one-shot `NetConnect` read
> `ONLINE` 7 ms later, but K3b passed without it, so departure AF-D1 (§10)
> stands as written. AF24 and every other guard of AF1 to
> AF28 stand: "on" means on measured software only. (2) **The checks on this
> house** (that file's §3): K3's second shape is `awol_probe_projector`, not
> `awol_probe_tv` (R-a, since 2.0 ships the `projector` proxy); K9, K9a, K9b
> and AFK1 are not run, because the house device holds UDP 4352 and a second
> bind could take its datagrams (R-b); K8 runs as route 1 on one device
> (R-c); the dev-loop check of §13.7 cannot run on this house, and the
> owner's test of a real address change on the house device stands in for it
> (R-d). (3) **The code beta 6 adds** (that file's §2.4): reads at a
> candidate that end `refused` or `connect_timeout` are retried at
> `VERIFY_RETRY_MS`, as DS7 already said, for a follow, a re-apply or an
> adoption, never for a click (G-1); **AF10 (d) at run time**: after two
> follows in a row undone because ARP did not confirm them, automatic
> following stops for the run, under the new block reason `arp_unconfirmed`
> (the `moved` clause `ARP failed`), the click still works, and a restart, an
> update or the dev window clears it (G-10); **AF4 gains a rule (c)**:
> clearing an address the driver wrote and has not confirmed (`wrote` set: an
> adoption under confirmation, or one whose address was kept) sets `ever` and
> stops the device instead of re-arming it (G-9); and one log line, at late
> init and at every change of the switch, names the automatic writes that are
> on and whether the controller software is measured. (4) The gaps found
> after the betas (G-1 to G-17) and how each is closed are that file's §6.2;
> its §6.1 is the lifecycle table as beta 6 ships it.

The two rules that this file replaces, in the words of v1 (§1.4): "No
automatic move of the address in v1 (V17; owner question Q2)" and "No sharing
of the UDP 4352 listener between two devices of this driver in v1 (V18)".
What it keeps, because the owner's answers did not touch it and because the
manual fix must stay easy: the Network page is the one place for the address;
the dealer's typed address always wins; the MAC is the projector's identity;
no command that changes the projector is ever sent to an address whose
identity has not been checked; nothing is ever scanned, and nothing leaves
the local network.

## Marks, sources and names

Projector facts carry v1's marks: **UNIT** (seen on the owner's unit), **FW**
(read in AWOL's public firmware, build 20250506: `research/04`, and
`research/08` where it differs), **DOC** (documents), **SPEC** (the PJLink
specification as [`research/03-pjlink-wol.md`](research/03-pjlink-wol.md)
describes it), **REPORTED** (a third party), **ASSUMED** (our inference).
Control4 facts carry **SDK** with the file, or **HOUSE** (measured on the
owner's controller by his Hue or Modern Forms project). Where the SDK is
silent the text says so and names the Composer check that would settle it
(**K3**, **K8**, **K9** and **K16** of v1, strengthened, and **AFK1**, defined in section 13). Sources are written
as in v1: `API x/y`, `FUND x/y`, `PP x/y` are files under
`~/c4-tools/reference/docs-driverworks-{api,fundamentals,proxyprotocol}/source/includes/`;
`EP`, `EC`, `V`, `AV`, `FP` are the contract and notes of `docs/`. A bare "`EP` rule n" is one of EP's seven rules behind every row (1: Control4 is the source of truth; 2: the MAC is the identity; 5: nothing destructive; 6: one Status line a degradation; 7: private data); "`EP` §10 rule n" is one of its 14 design rules.

The precedent is the Modern Forms project's address follow
(`~/projects/c4-modernforms-driver/docs/address-follow-design.md`,
`edge-cases-address.md`, `auto-discovery-design.md`), which shipped and
carries a security hardening (its #214). Here it is `MF`. It differs in the
one thing that matters most: its address was a property, ours is a **static
network binding** that only `C4:SetBindingAddress` can move, and nothing of
that call has been measured on a static binding (K3).

Placeholders only (`scaffold-design.md` §2.2): projector 10.0.2.160, the same
projector moved to 10.0.2.161, a second unit 10.0.2.162, controller
10.0.2.10, receiver 10.0.2.170, VM 192.0.2.7, MAC `00:00:5e:00:53:01` (the
second unit `00:00:5e:00:53:02`), devices 1201 and up, "Example Room". Each
example text is read on its own: 10.0.2.162 may be the second unit, an LTV-2500
or a mistyped address, and 10.0.2.161 the moved projector or a third unit, as
its row says. No other host address appears in this file.

**Numbering.** Everything this file adds is prefixed, as `power-timing-design.md`
does (its `PT`, `PTK`, `PTH`): decisions `AF`, cases `DS`, `FW`, `CT`, `MD`,
`FM`, facts `F`, acceptance criteria `AFA`, Composer checks `AFK` (the
strengthened K3, K8 and K9 keep v1's numbers with letters), hardware checks
`AFH`, conformance checks `AFC`, questions `AQ`. **No number of v1 is claimed
here**: the first draft's V-33 to V-37, AC-11 to AC-14, H-26, K-17 and C-15 collided
with the sibling contracts of the same day; v1's numbers are given to all of
them once, at the fold (section 12.10).

---

## 1. What is decided, in the order the owner will meet it

1. **A new device finds its projector by itself, under three conditions**: the
   projector answers (it is on, with PJLink switched on: in standby it is
   silent, DS2); exactly one eligible LTV-3500 Pro answers; and this is the
   **only device of this driver in the project** (AF5). It searches the local
   network, checks each answer and takes that one (§6). Several answer, or
   the project holds two or more devices, or the unit is another model: it
   offers and never picks. None answers: it says so plainly and keeps
   looking, and a projector that was asleep is found when it is next switched
   on (its `%2LKUP=` at boot, DS2).
2. **A moved projector is followed** (§7), when the projector itself says
   where it is, the bound address has stopped answering as the stored
   projector, the answer checks out in two independent ways (three standard
   reads at the new address, and the controller's ARP table showing the stored
   MAC there), nothing the dealer did stands in the way, and the controller
   software is one the checks measured (AF24). The address on the Network
   page changes; Last Action says from where to where.
3. **The dealer always wins** (AF2, AF4). An address changed on the Network
   page is never overwritten by the driver until the projector has answered
   there; clearing the address is the stop switch and is never undone by
   automation; a switch property turns the whole feature off; an adopted
   projector no command has relied on is forgotten when another address is
   typed.
4. **No address of another device is ever taken** (AF3), the driver never
   scans, and a failed check changes nothing, or undoes itself (AF7, AF12).
5. **Several devices share the one UDP 4352 port** by forwarding between
   them with documented calls (§8), or fall back to v1's behaviour.
6. **What it cannot do, said plainly:** find a projector that is asleep, one
   whose PJLink is switched off, or one that moved while asleep and was then
   switched on by its remote with no notification reaching the controller
   (DS2, DS3, FW21, FW30). A DHCP reservation removes the last two and is
   still recommended (FM8).

**The manual-fix test.** The rule "automation that makes a later manual fix
harder is wrong" is applied to every automatic act, here, once:

| Automatic act | The dealer's manual fix | Why the automation does not stand in the way |
| --- | --- | --- |
| Adopting the one projector found | type another address, or clear it | adoption only writes into an empty binding of a device that has never held an address, and only for the project's one device (AF4, AF5); an address changed on the page is pending and wins (AF2); clearing is the stop switch (AF4); a MAC adopted and never relied on is dropped when another address is typed, so there is no hold to click away (AF4) |
| Following a move | type the right address; or `Find And Follow Address` Off | the changed address is pending until the projector answers there (AF2); the switch ends every search and write at once (AF13); the write re-reads the binding first and gives way to an edit made meanwhile (AF8) |
| A wrong follow (a forged or mistaken answer) | type the old address | the follow confirms through ARP equal to the stored MAC before it stays and is undone by itself otherwise (AF7, AF12); after the dealer's edit the follower stands off (AF2) |
| Repeated moves (short DHCP leases) | reserve an address in the router, or click `Use This Address` | a cap of 3 follows an hour and 6 a day stops the driver chasing (AF11); it tells the dealer why |
| The search itself | the switch, or typing an address | no search runs while an address is changed by hand and not yet answering, or the switch is Off; every search is one broadcast, capped in one place (AF11) |
| A Composer session saving an older copy of the project over a follow | click `Use This Address` | the address reads as changed, so it is pending and the driver does not fight it; the text is neutral, it never says "you typed" (AF2, AF10) |
| Sharing the UDP port | none needed | a device that cannot get the port falls back to v1's behaviour and says so (AF18) |

---

## 2. Facts the contract rests on

| # | Fact | Source |
| --- | --- | --- |
| F1 | `C4:SetBindingAddress(binding, ip)` lets a TCP/IP device "with an existing connection" use another address, for statically created (XML) and dynamic connections. **The page says, without condition: "It is recommended that the NetConnect API is called after SetBindingAddress."** It must not be called in OnDriverInit; it returns nothing. The page does not say what the Network page shows afterwards, whether `GetBindingAddress` answers the new value at once, whether `OnNetworkBindingChanged` fires for it, whether it works on a binding with **no** address yet, whether the value survives an update or a Director restart, or whether Composer's own copy of the project can put the old value back. | SDK `API 32_serial_network_device/_16-SetBindingAddress.md`; silent parts: **K3** |
| F2 | The Hue bridge driver moves a **dynamic** binding with `SetBindingAddress` when the bridge's address changes (whether its move branch has run on the house is not recorded there), and Control4's own helper modules clear a binding with an empty string, which is not on the SDK page. **Measured on this controller (OS 3.4.3) by the Hue project:** a dynamic id that was cleared with `SetBindingAddress(id, '')` and then created again with `CreateNetworkConnection` "is only renamed … and then either inherits the old connection … or does nothing at all"; its discovery therefore keeps one fixed binding and **never clears it** (#329: a dynamic binding also stays registered in Director after its close). That evidence concerns `CreateNetworkConnection` on a cleared dynamic id, not `SetBindingAddress` on a static one; the cycle write, clear, write on 6001 is K3d's question. | HOUSE `~/projects/c4-hue-driver/src/hue_bridge/bridge/netstream.lua`, `netcheck.lua` (header), `discovery.lua` (header); `~/projects/c4-hue-driver/docs/tls-probe-bindings-research.md` §1 finding 4, §2 finding 4 |
| F3 | `OnNetworkBindingChanged(binding, bIsBound)` is called when a connection "has been addressed or unaddressed". The page does not say whether a driver's own write calls it, or whether an edit from one address to another calls it once or as false then true (EC N3, K3). `C4:GetBindingAddress(binding)` returns the address or hostname; not in OnDriverInit. | SDK `API 32/_28`, `_2-GetBindingAddress.md`; EC N3 |
| F4 | `C4:GetDeviceMAC(binding)` returns "the MAC address associated with a device that has already been identified in the Control4 Project"; it looks the binding's address up in the controller's ARP table; nil when absent; "establishing a connection is usually sufficient" to create an entry. It takes a binding, not an address, so a candidate address can be ARP-checked through **6001** only after the binding holds it (AF25 weighs a second, dynamic binding). **The page does not say what the value is keyed to** (the binding's current address, the device identified earlier, the address at the time of identification), **nor whether it follows `SetBindingAddress` at once, lags, or keeps answering the old address's entry**: for a follow the old entry already equals the stored MAC, so a stale answer would pass the confirmation without having looked at the new host. K3b is therefore a **condition of enabling follows** (AF7, AF10(d)). | SDK `API 32/_7-GetDeviceMAC.md` |
| F5 | `C4:CreateServer(4352, "", true)` makes a UDP server; on failure it returns false and a text. **The page does not say that a second bind on a taken port fails** (a Director that binds with address reuse would let two devices both succeed and deliver a unicast datagram to only one): ASSUMED, K9a. `OnServerDataIn(handle, data, address, port)` gives the sender's address and port for UDP; `C4:DestroyServer(4352)` (its page calls the argument a "TCP Port"; ASSUMED to serve a UDP server, K9b). `CreateServer`'s `identifier` and `C4:PortInUse` are 3.3.1 and are not used (V3). | SDK `API 33_server_sockets/_2-CreateServer.md`, `_5-OnServerDataIn.md`, `_3-DestroyServer.md`; `API 9_helper/_13.5-Portinuse.md` |
| F6 | `C4:SendBroadcast(payload, port)` sends to the subnet's directed broadcast address, else the limited one; no confirmation; local network only; the source-port argument is 4.0+; "judiciously". **The page also says "the destination port is generally ignored because broadcasts are sent to all devices"**: the whole search (discovery, T2 to T5) depends on the datagram landing on UDP 4352 of the projector, which is what v1's **K16** shows from the controller; it is a **hard dependency** of §6 and §7 (a search is not trusted until K16 passed; section 13.1 gives the outcomes). | SDK `API 32/_18-SendBroadcast.md`; v1 §11.5 K16 |
| F7 | **Enumerating this driver's devices.** `C4:GetDevices(tFilter)` (2.10.0) returns a table keyed by device id with `driverFileName`, `deviceName`, `roomId` and `roomName`; `tFilter.C4iNames` takes ".c4i or .c4z driver names"; an entry for a proxy carries a `protocol` sub-table and an entry for a protocol driver with proxies carries a `proxies` sub-table keyed by proxy id. `C4:GetDriverFileName()` (3.3.0, the project's minimum) names this driver's own file. **HOUSE:** the Hue project calls `GetDevices({ C4iNames = "hue_light.c4z" })` in production and reads a nil, empty or failed answer as unknown, never as "none". `C4:GetDevicesByC4iName(name)` (1.6.0) is the other route: "table of device IDs", its examples are `.c4i` names, and the page does not say whether the ids are keys or values, protocol or proxy ids (no house measurement). `C4:GetBindingsByDevice(id)` (3.0.0) and `C4:GetNetworkBindingsByDevice(id)` (3.0.0) have examples that look swapped (MF `ignored-lights-sdk-research.md` §1.1), and neither is shown for another device's static, dealer-typed address; `C4:GetNetworkConnections()` takes no argument and is this device's. Which id reaches a sibling's `ExecuteCommand`, and whether a sibling's address can be read: **K8 and AFK1**. | SDK `API 22_miscellaneous/_9-GetDevices.md`, `_13.5-GetDriverFileName.md`, `API 25_proxy/_4-GetDevicesByC4iName.md`, `API 32/_2.5-GetBindingsByDevice.md`, `_10-GetNetworkBindingsByDevice.md`, `_11-GetNetworkConnections.md`; HOUSE `~/projects/c4-hue-driver/src/hue_bridge/bridge/project.lua` (`devices_of`) |
| F8 | `C4:SendToDevice(id, command, params, allowEmpty, log)` sends a command to another device's `ExecuteCommand(command, params)`, which **carries no sender**; empty values are dropped unless `allowEmpty` is true. The Hue project's lights and bridge message each other this way on this controller (HOUSE), but **the target ids there come from bindings** (`GetBoundProviderDevice`, `GetBoundConsumerDevices`) and its handlers are wrapped in `after_late_init` because a message can arrive before late init; **two devices of one driver file messaging by ids from an enumeration has no house evidence** (AFK1). `common/dispatch.lua` here already routes unknown command names to `dispatch.commands`. | SDK `API 32/_19-SendToDevice.md`, `API 5_director_command/_1-ExecuteCommand.md`; HOUSE `~/projects/c4-hue-driver/src/common/device.lua`, `src/hue_light/driver.lua`; `src/common/dispatch.lua` |
| F9 | `C4:GetControllerNetworkAddress()` returns the master controller's address (1.6.0). **No documented call gives the netmask**, so a "same subnet" rule can only be a prefix length chosen here (MF #214 chose /24). | SDK `API 32/_5-GetControllerNetworkAddress.md`; MF `address-follow-design.md` "Since 1.10" |
| F10 | `C4:SetBindingStatus(binding, "online"/"offline")` sets the state Network Tools shows for a connection that is not held open (2.10.0). | SDK `API 32/_17-SetBindingStatus.md`; v1 V4, §6.5 |
| F11 | **The search.** The projector answers a datagram that contains `%2SRCH` with `%2ACKN=` and its **wired** MAC, upper case, no terminator, no delay, to port 4352 of the sender's address; the reply comes from the PJLink service, so it exists only while PJLink is switched on and the service runs; the MAC is the wired one even when the projector is on Wi-Fi. The unit answers with a MAC. | FW `08` R2.4; UNIT `00` (the reply carries a MAC); `FP` PU1, PU2 |
| F12 | **The notifications.** `%2LKUP=<MAC>` + CR at every connectivity change to "connected" while the service runs, `%2POWR=1` once per process life, `%2INPT=3x` per input change; each from a new ephemeral-port socket to the stored notification address ("remote IP"), port 4352; nothing when that address is empty. The house projector's setting is the controller (`CLAUDE.md`, UNIT). **Whether an IP change with the link kept up counts as a connectivity change, and whether a resume does, is not known: AFH1 (new), and G7 for the resume.** A lease renewal at the same address is not such an event (ASSUMED). | FW `08` R2.4, R3.4; `EP` F6, A1 |
| F13 | **The strings.** `CLSS ?` answers `CLASS2` (UNIT; the standard answer is `2`, so this alone is a fingerprint), `SVER ?` answers `V1.00.1A.20250506.…` (UNIT, FW), `INF2 ?` answers the product name stored on the unit, `LTV-3500Pro` on the house unit (UNIT), falling back to `LTV` (FW `08` R2.2), `INF1 ?` answers `AWOL VISION` (FW). Another AWOL line answers differently (REPORTED). The firmware's LTV family shares one image (FW `04` §1.1). | UNIT `00`; FW `08` R2.2; `EP` A4; `identity.family()` as built |
| F14 | A standard PJLink Class 2 projector of another brand also answers `%2SRCH` with its MAC, after a random 0 to 10 s delay; AWOL's Aetherion and Valerion answer with a model and name instead of a MAC; Class 1 devices do not answer. Nothing authenticates a search, an answer or a notification: any host on the segment can forge any of them. | SPEC `03` §7.1, §7.2; REPORTED `03` §7.1 |
| F15 | The PJLink thread serves one client; an abandoned connection that waited for a greeting costs the projector a socket; the stock driver holds the thread in 30 s slices, so a read at the house projector waits up to 30 s for its greeting while the stock device is armed. | FW `08` R2.1; UNIT `00`; v1 §5.1 |
| F16 | **As built (v1):** `identity.report(ip, mac)` for the MAC in use from **another** address only sets `info.moved`, and the address never moves; the listener passes an item on only from the bound address or carrying the MAC in use; `actions.find_projector` searches for 5 s and lists; `power_seq` calls `identity:locate()` after a failed wake (one search); the `OnNetworkBindingChanged` handler reads `GetBindingAddress` at callback time and calls `transport:k01_close`, `power:hint("address")` and clears the queue when the address is empty; `SetBindingAddress` is unused. | `src/awol_ltv3500/projector/identity.lua`, `listener.lua`, `actions.lua`, `power_seq.lua`, `driver.lua` |
| F17 | **Precedent, measured:** MF follows a pinned fan to a new address (switch default On; a typed address is pending until the fan answers there; at most 3 follows an hour; candidates private and within one /24; the first window jittered by device id); its follow was seen on the house through a stand-in address (MF #58). Its address was a property, not a binding, so it says nothing about F1. | HOUSE MF `address-follow-design.md` F1 to F9, `edge-cases-address.md` |
| F18 | **As built, the power machine.** `power:hint("address")` (`address_changed`) resets identity and the contact record; it keeps the state only in WAKING and SHUTTING_DOWN, and otherwise sets UNKNOWN with `resolve.before` and clears `first_up`, so the boot settle counts again. Silence is confirmed at a second silent contact at least `CONFIRM_SILENCE_MS` after the first; `went_off` then fires Powered Off and Turned Off Outside Control4 when the state was on. `S:note` takes a result with no host check. ON and OFF end `refused identity_held` at **four** sites of `power_seq.lua` (`begin_wake`, `apply_on`, `begin_off` twice) whenever `identity:held()`; `identity:locate()` is called once, at the end of a failed wake window. | `src/awol_ltv3500/projector/power.lua`, `power_seq.lua` |
| F19 | **As built, the transport, the queue, the listener and the driver.** `transport` answers a `PJLINK 1` greeting with the stored password's digest at any host it is bound to, and tags a request with its host only for its own health note; `queue` refuses a state-changing job as `identity_held`; `listener:status().bound` means "this device holds the socket" and five consumers read it as "this device can hear UDP 4352" (`actions.find_projector`, the `notifications` and `udp_taken` Attention items, the missed-input count, `identity.listening`) plus Control Ports' text; `listener:bind` retries only every `LISTEN_RETRY_MS`; `OnNetworkBindingChanged` clears the queue and resets power **at callback time** and closes the kept 4660 link there and nowhere else; `config.lua`'s header says the modules never change its table. | `transport.lua`, `queue.lua`, `listener.lua`, `actions.lua`, `texts.lua`, `driver.lua`, `config.lua` |
| F20 | **As built, identity.** A report from the **bound** address that equals the MAC in use vouches for a different ARP MAC (`vouched[ref>arp]`, in memory, rebuilt at each check at the bound address) and the verdict is `same`; with no MAC in use `check` learns whatever ARP shows; `held()` is a boolean; `info.moved` is set by any `ACKN` of the MAC in use from another address and `driver.lua` raises Attention `moved` from it. | `identity.lua`, `driver.lua` |
| F21 | The XML reference documents `<tooltip>` for a property and `<sort_order>` for an action; it documents no `<description>` for either (`<description>` exists for commands, conditionals and events), and the shipped `driver.xml` uses none on its actions or properties. | XML `20_properties/` and `30_actions/` file lists; `src/awol_ltv3500/driver.xml` |

---

## 3. Decisions

| # | Decision | Reason and source | Status |
| --- | --- | --- | --- |
| AF1 | **One place for the address: the Network page.** The read-only `Projector Address` row keeps mirroring it. The driver writes it only under these rules, with `SetBindingAddress` on binding 6001. **No overlay:** the driver never uses an address that the Network page does not show. The driver cannot observe the page: it reads Director's binding table (`GetBindingAddress`), which it has just written; so this guarantee is **a measured property of the controller software**, shown by K3b, and the automatic writes run only on builds where it was shown (AF24). | `EC` N2, rule 2 ("a second editable address" is forbidden); an overlay would make `GetDeviceMAC(6001)` read the wrong host (F4), mislead Network Tools and send the dealer to debug an address that is not the one in force. | Settled; AF24 gates it |
| AF2 | **The dealer's typed address always wins.** Any change of the address that the driver did not make is a dealer edit. The driver finds one by **comparing the binding with `known`**, the address it last saw or wrote (every driver write, undo and clear updates it): after each `OnNetworkBindingChanged` and `EDIT_SETTLE_MS`, at late init, at every gate evaluation and every `SYNC_MS` (30 s). It never depends on the callback firing, because the SDK documents it only as "addressed or unaddressed" (F3). Before **any** write the binding is read again and the write is abandoned unless it still equals the address the decision was made against (§5.4 step 3). After an edit the address is **pending**: no follow, no adoption, no search to find a move, until the stored projector has been confirmed at that address (identity verdict `same`) or the dealer clicks `Use This Address` or clears the address. Pending is **persisted and mirrored** (AF28): a restart does not lapse it; typing the old address back does not lapse it (§4 FW6). The driver cannot tell a typed address from a saved copy of an older project, so its texts say "the address was changed to X at 21:02", never "you typed". | `CLAUDE.md` "automation that makes a later manual fix harder is wrong"; MF CA3; the restart case: a dealer who re-pointed the device at another unit must not find the Network page dragged back after a Director restart; F3 (a callback is not guaranteed for an edit from one address to another). | Settled |
| AF3 | **Never an address another device holds.** A candidate address that a sibling device of this driver reports as its own address (with a different MAC, and a verdict other than `mismatch`) is not taken; a candidate whose MAC a sibling holds is not adopted. A sibling whose own check says it is at a **wrong** address does not hold it (two projectors swapping, MD8). **The siblings come from `C4:GetDevices({ C4iNames = C4:GetDriverFileName() })`** (the house-verified route, F7); a nil, empty or failed answer, or one that lacks this device's own id, is **unknown, never "no siblings"**: adoption waits, and a follow's sibling check (G7) is skipped with a log line and left to the ARP check. Other drivers' devices are not asked: their claim is read, never relied on (K8, K7). | The brief's rule for this feature; `EP` A5 ("forbidden: one device following an address to a projector whose MAC another device of this driver owns"); `EC` L10; F7 (HOUSE: unknown, never "deleted"). | Settled; the id that reaches a sibling needs K8 and AFK1 |
| AF4 | **Adoption: only into an empty binding of a device that has never held an address; clearing is the stop switch.** `ever` means "the Network page has held an address, confirmed or changed by hand": it is set (a) at the **confirmation** of an adoption, follow or click, and (b) by the first non-empty address the driver finds on the page that it did not write (a typed address, a restored project); **never by an unconfirmed write**, and never cleared. With `ever` false and no address a device is **armed** and searches; with `ever` true and no address it is **stopped**: nothing searches, nothing writes, until the dealer types an address, or clicks `Find Projector` and then `Use This Address`. A failed adoption leaves `ever` false and the device armed (but see AF12 when the failure cannot be cleared). **An adopted MAC that no command has relied on** (`adopted.proven` false, §5.1: no state-changing line, Wake-on-LAN included, has gone out) **is dropped** when the dealer types another address, so the manual fix after a wrong adoption is one edit with no hold to click away; once a command went out the ordinary click (`Use This Projector`) applies. | v1 §9.3 and `EC` M8 make "clear this device's address" the way back from the cutover ("with no address it sends nothing", `EC` N5); an automatic refill would undo it. A device the dealer never touched needs no click (the design's reading of the owner's answer 11, which asked for discovery and following). The drop is what keeps a wrong adoption from making the manual fix harder (the rule of `CLAUDE.md`). | Settled |
| AF5 | **Adoption needs all of:** (a) **exactly one eligible candidate**: answered a search (or sent an `%2LKUP`); private IPv4 in the controller's /24; **not claimed** (AF3); the strings read without a password show an LTV (`CLSS ?` = `CLASS2`, `SVER ?` starting `V1.`) whose `INF2 ?` is exactly **`LTV-3500Pro`**; no other candidate still unresolved (busy, unreachable) and none asking for a password; (b) **this is the only device of this driver in the project** (AF3's lookup, known and complete): with two or more devices adoption is **offered**, never automatic, unless a typed `MAC Address Override` names the unit (DS5: the dealer's explicit, per-device choice settles both "several eligible" and "several devices"); (c) the switch On and the measured-build gate (AF24). Several eligible, another LTV model, a bare `LTV` (a unit whose product name is gone: the family shares one image, so it cannot be told from another model), a password-protected candidate, a candidate whose ARP MAC differs from its reported MAC: **offered** only. A typed `MAC Address Override` picks among candidates: the one carrying it is adopted if eligible. | The brief (adopt when exactly one unclaimed LTV-3500 Pro answers; the owner's answer 11 asked for discovery and following, not for this gate); `EP` A3 ("in a house with two projectors, that steals the other room's"), A4; `08` R2.2 (the fallback text). A projector in standby is silent (DS2), so "exactly one" cannot see a second unit that is asleep: the one-device condition bounds the wrong-room adoption, and AF4's drop makes its fix one edit. The MAC adopted is the unit's own report, confirmed by ARP equal to it (AF19). | Settled; owner questions AQ1 and AQ8 |
| AF6 | **Following needs a stored MAC** (learned, accepted or typed). The triggers, strongest first: a datagram (`%2LKUP` or `%2ACKN`) from another address **carrying the MAC in use** (passive, no search); a search reply carrying it, sent after a wake got no answer (30 s and 100 s into the wake window), at the **first silent contact** of an unexplained silence with no Control4 `OFF` behind it (once an outage; the answer is awaited before the silence is announced, AF27), after an identity mismatch at the bound address (once a held episode), and on a `Find Projector` click; at driver start the same first-silent-contact rule applies when the projector was last seen on. No periodic search runs for a device that has an address. A follow also needs the bound address to have **stopped answering as the stored projector** (G11): a datagram from a second interface or a late one does not move a working address. | `EP` A1; `FP` PU2; searches are a broadcast cost (`EP` N8) and a projector in standby is silent by design (`EP` P2), so silence alone must not search on every power-off; a working address is never moved. | Settled |
| AF7 | **Verification before anything is written; the confirmation after.** A candidate must pass, in order: the gates of §7.3 (including G11); reads at the candidate **without a digest** (`CLSS ?`, `SVER ?`, `INF2 ?`; the greeting must be `PJLINK 0`, a `PJLINK 1` greeting ends the reads); the strings must match the LTV family and, for a follow, `INF2 ?` must equal the stored model or the bare `LTV` (a name that was lost, A9). Only then the write (AF8), and after it the **ARP confirmation**: `GetDeviceMAC(6001)` must show the **stored MAC** (for an adoption, the MAC the candidate reported) in two reads at least a second apart, the first taken at least `ARP_LAG_MS` after the write. **A report's vouch never confirms an automatic write**: the vouching report comes from the very address being tested, and any host can send one (F14). The one exception is an ARP MAC that identity vouched for earlier, at an address the dealer chose, for the same stored MAC (the same projector on its Wi-Fi interface, AF19): it counts as equal. The three reads identify an LTV, not **this** LTV; the ARP read is the only independent source, so **following is enabled only when K3b showed that `GetDeviceMAC` tracks a write between hosts of different MACs, and nil for an address with no host, within `ARP_LAG_MS`** (F4, AF10(d)). A candidate held by a protective gate is at most an unverified **offer** (AF14, §7.3); one that fails the reads is listed with its reason and never offered; nothing is written without passing both. | F14 (every datagram is forgeable); `EP` A1 (the controller's ARP entry "shows the stored MAC": no exception), §10 rule 12 ("datagrams are hints that trigger a read"), rule 2; `EC` N12 ("F: moving it on an announcement alone"); v1 V22 (a digest goes only to a server that asked for one). | Settled; K3b |
| AF8 | **The write.** Every write the driver makes to 6001 (a follow, an adoption, a click, an undo, a clear, a re-apply) goes through **one function, `write_binding(value, why)`**: persist the record; read the binding and abandon unless it equals `known`; call `C4:SetBindingAddress(6001, value)`; set `known = value` at once; close the kept 4660 link and abandon the exchanges in flight to the old address (their late results are dropped, §12.3); read the binding back within `WRITE_READBACK_MS`. It runs only after late init, at a **quiet point** (none of the driver's own exchanges in flight to the bound address, at most `QUIET_MAX_MS`). **No `NetConnect` follows it, and this departs from the SDK**, whose page recommends `NetConnect` after `SetBindingAddress` without condition. The driver holds no Director connection on 6001 (V4: its own clients read `GetBindingAddress` at each exchange, and a `NetConnect` would open the connection V4 forbids), so it omits the call; whether that costs anything (the page after a refresh, `GetDeviceMAC`, the identification) is measured by K3g, and the answer "it matters" makes every write end with a one-shot `NetConnect` and `NetDisconnect` on a harmless port (a documented pair) and amends V4. Recorded as departure AF-D1 (section 10). | SDK `API 32/_16` (the recommendation, unconditional); v1 V4, §4.18; `EC` T6 (a read right after a persisted write may miss it: `known` is kept in memory). | Settled; the call's effects are K3b, K3g |
| AF9 | **Reconcile at every late init** (§5.3, a first-match table), because no document says a driver's write survives an update or a restart. The record names what the driver wrote and the MAC it was verified against; what the Network page holds is compared with it: an unconfirmed write is confirmed or undone, a write that did not survive is re-verified and re-applied (only when K3c showed that writes do not survive, `WRITE_SURVIVES` false; otherwise a reverted address is the dealer's), an address nobody explains is the dealer's. | F1, F3 (the SDK is silent); `EC` L2, L12, T1; the same code path serves every K3 outcome. | Settled |
| AF10 | **If a write does not stick, or the check that stands behind it cannot be made.** Five outcomes, each designed: **(a)** it sticks and shows on the Network page, and `GetDeviceMAC` tracks it: as written. **(b)** it holds in memory only (the address reverts at a restart or an update; `WRITE_SURVIVES` false): AF9's reconcile re-applies it after re-verification, and only when the stored projector does not answer at the reverted address. **(c)** it has no effect on `GetBindingAddress` (or on the page): `ADDRESS_FOLLOW` and `ADDRESS_ADOPT` go false (module state, §12.4), every candidate becomes an **offer** with the text "type this address in Connections ▸ Network", and the driver is v1 plus discovery's list; the switch still gates the searches and offers. **(d)** `GetDeviceMAC` does **not** track the write (it keeps the old address's value, lags past `CONFIRM_MS` minus the last read, answers nil, or is keyed to the device): the confirmation of AF7 cannot exist, so `ADDRESS_FOLLOW` and `ADDRESS_ADOPT` are false, as in (c). **(e)** Composer's own copy puts the old value back after the write (K3e): `REVERT_MS` is **0 (rule off) until K3e measures a revert**, so such a change is a dealer edit (pending, one click, neutral text). If K3e shows a revert within seconds of a save, `REVERT_MS` is the shortest window that covers it (at most 30 s) and the write is re-applied once inside it, with the text "the address was set back to X (by you, or by a saved copy of the project)"; a second revert sets `ADDRESS_FOLLOW` false for that device. A saved copy of the project older than that window is a dealer edit; K3e measures whether such stale saves occur (5 and 30 minutes). No outcome lets the driver use an address the page does not show: (c), (d) and the measured-build gate (AF24) stand behind that. | AF1; the task ("design the fallback if a driver's write does not stick"); F1, F4. Re-applying on a change back to the old address (the first draft's 120 s rule) is what the dealer's own manual undo looks like (EP A1: "retype it"), and overriding the dealer is the forbidden fight, while ignoring a real revert only costs one click. | Settled; **pending K3**, which says which row holds |
| AF11 | **Rate limits.** Searches: the discovery ladder (§6.1: 5 s, 60 s, 2, 5, 10 min, then every 15 min); after a failed wake, 30 s and 100 s into the wake window; one per outage at the first silent contact; one per held episode; one at start (the same rule); **every one of this device's non-click searches is at least `FOLLOW_SEARCH_GAP_MS` (60 s) after the last of them and at most `SEARCHES_PER_HOUR` (12) an hour, enforced in one place, `listener:search(owner)`** (§12.3); a click is exempt from the gap and counted. Verification: at most `CANDIDATES_MAX` (3) candidates a window; one classification of one candidate address is one **window** (its three reads and their retries at +10, +30, +90 s when busy), at most `VERIFY_PER_HOUR` (6) windows per candidate address an hour; when the cap holds Status says so and when the next try is; a candidate that failed confirmation is **rejected** for `REJECT_MS` (10 min). Follows: at most `FOLLOW_MAX_PER_HOUR` (3) in any hour and `FOLLOW_MAX_PER_DAY` (6) in any day, then Attention `flapping` until the guard clears; a click on `Use This Address` bypasses it. With several devices each has its own caps (the hub forwards every answer to all of them, so the broadcasts are at most N times the cap). | `EP` A1 ("at most a few follows a day"), §7 limits, N8; MF F3, L31 (3 an hour). | Settled; numbers are constants (§12.4) |
| AF12 | **Undo.** A follow whose ARP confirmation fails writes the previous address back (through `write_binding`, so `known` follows it) and says why (Attention `follow_failed`, Last Action, log). An adoption's candidate enters identity as a **tentative** MAC (the one it reported) **before** the confirmation, and a tentative MAC is never vouched for: ARP must equal it. A failed adoption **clears the address with `SetBindingAddress(6001, "")` only if K3d showed that the cycle write, clear, write works** (F2); otherwise it **keeps the address and the identity holds as `mismatch`** against the tentative MAC (every state-changing command held, reads allowed, Attention `another_device`), never learning the wrong host, until the dealer types an address (the unproven adoption is dropped, AF4) or clicks. `ever` is not set by an unconfirmed write. The dealer's manual undo of a follow is typing the old address (AF2); Last Action names it. A click has no automatic undo (AF14). | `EC` N12; `CLAUDE.md` ("reversible"); F2 (the empty string is Control4's own helper practice, not documented, and the Hue project measured a hazard with clear-then-reuse). | Settled; pending K3d for the adoption half |
| AF13 | **A switch: `Find And Follow Address`**, LIST `On` (default) / `Off`, a writable property, final in name and type. **An empty value (a fresh device's property table at its first init, `EC` F28) means On.** Off: no search, no verification read, no write, no adoption; candidates the datagrams reveal are still shown as an offer. Turned On again, an armed device resumes and a pending state is kept. In each K3 outcome (AF10) it still gates the searches, the verification reads and the offers; in outcomes (c) and (d) that is **all** it controls. | The owner asked for the feature; a dealer must be able to stop an automation without deleting the device (`CLAUDE.md`); MF F7. A dealer on a managed network, or one who wants no broadcast, uses it. It is kept in every K3 outcome because it is that stop switch. | Settled |
| AF14 | **The action `Use This Address`** (free to change later) writes the **offer**: the candidate that announced itself with the MAC in use and was held back by a gate (switch Off, pending, flap guard, outside the /24, the bound address still answering; unverified, because nothing is read while a gate holds), or the one eligible candidate of the last `Find Projector` (younger than `OFFER_MS`). When both exist the held one wins, since only it carries the reason that `moved` and power's `moved_to` need, unless the finder's is younger and names the same projector at another address (#94, #102). A finder's offer of this projector away from the bound address counts as a move for power (`moved_to`, #102). An offer of this projector ends, with a line in the log that says why, when the address changes, when `OFFER_MS` passes, or when the projector answers at the bound address: a verdict `same` **and** a contact with it after the offer on either port (`transport:reached_at()`: a reply or a new connection, never the kept 4660 link standing open), because the verdict alone is the old one until the silence is confirmed (#94). It re-verifies (the reads), skips only the gates that exist to protect the dealer from the driver (switch, pending, caps, the /24, G11), keeps the rest (not another device's address, private address, the MAC must match when one is stored), writes through `write_binding`, and clears pending. **The click has no ARP confirmation and no automatic undo**: it is the dealer's decision, and the identity check of v1 at the new address then decides (a mismatch holds; `Use This Projector` is its click). It works on any controller build (the dealer is looking at the page) except in outcome (c) of AF10, where it refuses with the reason. **`Find Projector`** also classifies each answer and sets the offer; it never writes the address. | EP's name list (`Use This Address`); `EC` N12; explicit clicks are the one thing that may override a guard. | Settled |
| AF15 | **Nothing new in the programming surface, the connections or the capabilities:** no event, variable, conditional, command, connection or capability is added. A follow is decided **before silence is announced** (AF27), so a move shows nothing to programming; a follow that lands after the silence was confirmed (a busy PJLink port, `SETTLE_MAX_MS` passed) shows as the outage and return the projector's power events already describe. The only additions to the frozen release-1 frame are the writable property of AF13 and the persisted key of §5. | `EC` P10 ("every event, variable, conditional and command is forever"; v1 declares only what a dealer other than this house would use); MF F6 (no event on a follow, owner's default). | Settled |
| AF16 | **Words.** New Status, Attention and Last Action texts in §12.5; the Attention item `moved` is rewritten (it now means "announced, **not verified**, held back") and is fed **only** from the address module's offer, never from `identity.moved` (an automatic follow raises no Attention item and no Needs Attention event); every text names the cause and the fix and none says "you typed"; none advises a factory reset. | `AV` A51; `EP` rule 6; F20. | Settled |
| AF17 | **Logs.** One line per step (`address: …`), addresses in full, a MAC only as `…:53:01`, the PJLink password and any digest never; the write, the confirmation, an undo, a rejection and each cap at `log.always` or warn; searches and datagram handling at debug. | v1 §4.1, V22; `EP` rule 7. | Settled |
| AF18 | **UDP 4352 is shared between the devices of this driver** by a hub that forwards, over `SendToDevice` (§8): the first device to bind is the hub; every other device subscribes; the hub forwards each datagram that parses to every subscriber; sibling claims are asked by message (`WHO`/`IAM`, for AF3). Switch `SHARE_UDP`. **This is a design choice of the brief's item 4, not an answer of the owner, who has one projector and needs none of it** (owner question AQ6 asks whether it ships in the first release). If a message cannot be delivered (AFK1), the second device polls and does no automatic address work, as in v1, and its Status says which device listens. | The task's item 4; `EC` X4 (the design this implements); F5, F8; the house evidence is for different drivers whose ids came from bindings (F8). | Settled; **pending K8 and AFK1** |
| AF19 | **Identity at adoption.** The MAC is learned from the projector's own report (`%2ACKN=`, wired MAC, upper case), entered as **tentative** (`how = "ackn"`, never vouched for), and the ARP MAC after the write must **equal it** (AF7): then it is settled and persisted. ARP different, whether or not the report from that address "vouches" for it: not confirmed (AF12), and a Wi-Fi projector is an **offer** (DS18). This replaces `EP` A8's "learn from anything but the dealer's address is forbidden" **for an armed device only**; for a device the dealer addressed, A8 stands. A follow to a Wi-Fi address is automatic only when identity already holds a vouch for exactly that (MAC in use, ARP MAC) pair, recorded in this run at an address the dealer chose. | F11, F20; `EP` A6, A8, rule 2 (two sources); v1 §3.11 already lists `how = "ackn"`. The first draft let a report vouch for an ARP mismatch; the report and the datagram come from the same host, so a forger would have passed. | Settled |
| AF20 | **The subnet rule.** A candidate address must be private IPv4 (10/8, 172.16/12, 192.168/16) and share its /24 with the **anchor**: the address where the projector last verified (`last_seen`), else the Network page's address, else the controller's address (for adoption). Link-local (169.254/16) only against a link-local anchor. A candidate outside it is an offer. | F9 (no netmask call); MF #214 (the same rule, adopted after its security review). The cost: a LAN with a /16 mask and the projector in another /24 of it is offered, not followed; the dealer types it. | Settled |
| AF21 | **Reads at a candidate are the three standard queries and nothing else**, one line per connection, sent only after a `PJLINK 0` greeting; the greeting's seed is never answered. **Amended 2026-12-05 (#55, [`projector-driver-design.md`](projector-driver-design.md) §11, G2):** a greeting that ends the read with its line unsent (`PJLINK 1`, not PJLink's, or at an address the binding has left) still gets one line, the harmless `%1CLSS ?` with no digest, so that no connection is closed with nothing on it; a password-protected host answers it `PJLINK ERRA` and closes. The same `%1CLSS ?` goes, before or without a greeting, on a connection given up because its greeting did not come in time (§11 G1, at any host, a candidate included), and once more at a greeting that arrives after that give-up and is never parsed (unless the give-up already wrote it); only a `PJLINK ERRA` greeting stays unlined. Every line to a password-protected candidate is therefore `%1CLSS ?` without a digest; nothing else goes there; no key, no command, no 4660 byte goes to an unverified address. **From the write until the ARP confirmation the bound address is itself unverified:** the transport answers no authentication seed there (`address:verified()` is false, §7.5), so no digest of a stored PJLink password reaches a host that may be a forgery; reads that send no digest may run. | v1 V5, V22, V23; `EP` rule 5; F14; F19 (as built, the transport would answer any seed). | Settled |
| AF22 | **Never** (each is a case of §4): a scan of addresses or a sweep of unicast searches; adoption among several; adoption of another MAC for a device that has one; matching by name, model or address alone; an address from the internet, a cache or mDNS; a write while pending, stopped, switched Off or pointing at a hostname; a write to an address a sibling holds; an automatic write on a build K3 has not measured or while ARP tracking is unproven; a state-changing command, or a digest, to an unverified address; touching the stock device; driving a room; writing anything on the projector. | `CLAUDE.md` ("no internet reliance", "Control4 is the source of truth"); `EP` rules 1, 2, 5; `EC` rule 8. | Settled |
| AF23 | **Control4 guidelines: one departure (AF-D1, no `NetConnect` after `SetBindingAddress`, section 10); the rest as section 10.** `AV` A77 is **this project's reading** of the SDK, not Control4 text: its sources are the two SDK pages, and neither says that `SetBindingAddress` is "the way" to follow an address change (the page says a device "with an existing connection" may use another address). A59's "never moves the binding by itself" was this project's research rule, which the owner's answer replaced. | `AV` A59, A77, A88; SDK `API 32/_16`, `_28`. | Settled |
| AF24 | **Measured builds only.** `ADDRESS_ADOPT` and `ADDRESS_FOLLOW` act on their own only when the controller's software version (`C4:GetVersionInfo().version`, which `os_ok()` already reads) is in `MEASURED_OS`: empty until K3b has run, then `{ "3.4.3" }`. Elsewhere the driver searches, verifies and **offers** (`Use This Address`), and says so (Status: "Automatic address finding is off on this controller software (4.0.1) until it has been checked here"); the Documentation tab says the same. A build is added by running K3 on it (a one-line change of the list); if K8 shows a call that reads the binding table independently of the write (`GetNetworkConnections`, `GetBindingsByDevice`), a runtime cross-check after every write may replace the list. | AF1: the page is unobservable from Lua, one controller (OS 3.4.3) is all that was measured, and the Targets name OS 4.x. | Settled; owner question AQ7 |
| AF25 | **Checking ARP before the write, through a second (dynamic) binding, is not used in release 1.** `GetDeviceMAC` takes any network binding id, so a fixed dynamic binding pointed at each candidate could read its ARP entry before 6001 is touched, which would turn §7.5 into a read-back and remove the write-then-undo window. Rejected for now because nothing measured supports it: the Hue project's evidence on this controller is that a dynamic id that was cleared and addressed again "either inherits the old connection or does nothing at all" (F2), so its discovery keeps **one** fixed, never-cleared binding (6008); a dynamic binding stays registered in Director after use (#329: one more dead binding in the project); the page says the call answers for "a device that has already been identified in the Control4 Project" (a dynamic binding bound to nothing may not count); and no house code reads `GetDeviceMAC` on one. **K3f measures it** (a fixed dynamic binding re-addressed A, B, A, then an address with no host; `GetDeviceMAC` each time at 0, 1 and 3 s); if it tracks, a later release moves the ARP check ahead of the write and §7.5 shrinks to a read-back. | F2, F4; SDK `API 32/_7`, `_16`, `_1-CreateNetworkConnection`; HOUSE `bridge/netcheck.lua`, `bridge/discovery.lua` (headers). | Rejected for release 1; K3f |
| AF26 | **Hold, don't refuse: one primitive, `address:when_settled(fn)`.** `settling()` is true from the moment a candidate carrying the stored MAC has passed G1 to G9 (or a search window of T2, T3 or T4 is open) until the follow ends (confirmed, undone or rejected), and during the confirmation (§7.5). `when_settled(fn)` calls `fn` at once when nothing settles, otherwise at the end of the follow or after `SETTLE_MAX_MS` (30 s), whichever comes first, exactly once. Three consumers wait on it, and nothing else: **`power_seq`'s silence confirmation** (AF27), **`power_seq`'s Off after a fresh read that failed** (instead of ending `no_fresh_answer`), and **the queue, for every state-changing job** (parked under its own deadline, never refused, never `identity_held`). **`identity:held()` is not changed**: it stays what v1 made it, a boolean for a mismatch, a doubt or another line. While the confirmation runs `address:verified()` is false, the transport answers no authentication seed (AF21), and `power` takes no evidence from answers read at the bound address (`S:note` ignores them), so an unverified host cannot drive the state machine. | The bound address is an unverified candidate until ARP confirms; `power_seq.lua` refuses ON and OFF at four sites whenever `identity:held()` (F18), so a hold placed there would fail the commands it was meant to keep; `AV` A69, A70 (nothing waits in a loop). | Settled |
| AF27 | **A follow is the same projector: the power machine keeps its state, and silence is not announced until the follow has had its chance.** (a) `power:hint("address", "follow")` (the address module's call after a confirmed follow or an undo) resets identity and the contact record (`forget()`: quiet, confirmed, last answers, `first_up`, strings) and **keeps** `obs`, the intent, its deadline, `resolve` and the wake: v1's `address_changed` rule for WAKING and SHUTTING_DOWN, extended to every state; a dealer edit, a clear and a click keep v1's behaviour (UNKNOWN). (b) The first silent contact of a possible outage (state ON or BOOTING, or UNKNOWN with `awol.seen` on; no Control4 `OFF` already sent: an Off whose fresh read meets the first silence has sent nothing yet, so that silence is a possible outage and starts the search, and the Off waits on `when_settled` as FW29 says; only a standby the driver has ordered, the Off written, is no outage, amended in wave 2) calls `address:outage()`, which sends T3's one search at once (when the gates for a search hold: switch On, a MAC in use, not pending, a listener, the caps); `silence_confirmed` then runs through `when_settled`, so a follow lands before Powered Off and Turned Off Outside Control4 can fire (their 5 s confirm time and the 5 s search window end together). (c) A projector that really went to standby answers no search: nothing is found, `when_settled` returns at the window's end, and the events fire as in v1. | F18: as built, a follow in BOOTING or ON would set UNKNOWN and restart the settle, and silence confirmed before the follow lands fires events 2 and 4 (a person's remote); `power-timing-design.md` PE8 and §4.2 already assume the state is kept in WAKING and BOOTING, which this rule makes true; `EC` T3. | Settled |
| AF28 | **What the project keeps.** The persisted store can be lost on a restore (`EC` F6, L15), so the read-only `Projector Address` row, which the project file keeps (as the MAC row does, v1 §3.11), carries the two flags after the address, which stays its first token: `10.0.2.160`; `10.0.2.160 (not moved automatically)` for a pending address; `none` for an empty binding that is armed and `none (stopped)` for one that is stopped. At a late init with an empty store the row is parsed back (`ever`, `pending`); the follow caps and the `adopted` mark are not mirrored (their loss costs a hold or a forgotten flap count, nothing worse). | `EC` F6, L15, T1; v1 §3.11 (the MAC mirror is the precedent); a lost `ever` would let a deliberately cleared device refill, a lost `pending` would let the follower drag back a dealer's re-point. | Settled |

---

## 4. The lifecycle cases

Columns: the case; what happens, on the projector's side and Control4's;
what the driver does (**A** automatic, **O** offered with one click, **F**
forbidden without a click); why, with the source. New ids: **DS** discovery
with no address, **FW** following, **CT** Control4's side, **MD** several
devices. The failure modes of section 9 (**FM**) are cases of the same kind,
kept apart because the brief named them. Cases that EP and EC
already decided are cited by their id and not repeated unless this feature
changes them.

### 4.1 Discovery: a device with no address (DS)

| # | Case | What happens | Driver | Why and source |
| --- | --- | --- | --- | --- |
| DS1 | **First add, the projector on, exactly one eligible candidate, the only device of this driver** | A search at +5 s; `%2ACKN=` from 10.0.2.160 with the wired MAC (F11); the three reads; unclaimed; same /24 as the controller; the project holds one device of this driver (the lookup of AF3, complete); the MAC enters identity as tentative; the write into the empty binding; ARP equal to the reported MAC twice; `ever` set, the MAC settled. | **A**: adopt (AF5, AF8, AF19); Last Action "Found the projector at 10.0.2.160 (MAC …:53:01; it was the only one that answered) and set the address" | The brief; owner's answer 11 (discover, follow). Supersedes `EP` A8's clause for an armed device only (AF19). |
| DS2 | **The projector off, in standby or unplugged** | Nothing answers a search: in standby the PJLink service is frozen, and the UDP search socket belongs to it (FW `08` R2.4, R3.4; the standby's wire look is H7). When it next boots it sends `%2LKUP=` from its address (FW `08` R2.4) to the remote IP, the controller (UNIT: the setting). | **A**: Status "No address yet: no projector answered at 21:02 (it answers only while on, with PJLink switched on); searching again at 21:17"; the ladder goes on (§6.1); a `%2LKUP` from a candidate address at its boot is heard at once and starts the same adoption. **F**: Wake-on-LAN (no MAC), any scan or guess. | `EP` P2, N8; the MAC is unknown until adoption (`EP` P13). With no address and no MAC nothing can wake the projector: the passive path is what makes "turn it on once with its remote" enough. |
| DS3 | **The projector on, PJLink switched off in its menu** | The search socket belongs to the PJLink service, so it does not answer; no `%2LKUP`; TCP 4352 is refused, 4660 accepts (FW `08` R2.4, R3.4; `EP` S1). | **A**: as DS2, and the Status text names PJLink: "…it answers only while on, with PJLink switched on". **F**: finding it by 4660 (no identity, no MAC there: `08` R1.1) or by a sweep. | Not discoverable by any documented, non-scanning means; the manual says to switch PJLink on first. |
| DS4 | **Two or more eligible candidates** (two LTV-3500 Pros) | Both answer; each passes the reads and is unclaimed. | **O**: nothing adopted; `Found Projectors` lists each; Attention `several_found` "2 projectors answered: type the address of this device's under Connections ▸ Network (or its wired MAC in MAC Address Override)". **F**: picking the lowest address, the first answer, the loudest. | `EP` A3 and A5 (a pick steals another room's); the driver cannot know which room a unit is in. |
| DS5 | **A typed `MAC Address Override`** | The dealer named the unit by its wired MAC. | **A**: the candidate carrying that MAC is adopted if eligible, even among several; none carries it: Status "No projector with MAC …:53:01 answered". | The override is the dealer's explicit, per-device choice (`EP` A8: "typed MAC always wins"). |
| DS6 | **The only projector found is claimed by a sibling** (this driver's other device holds its address or its MAC) | Two devices for one projector (`EC` L10), or the second device of a house with one projector. | **F**: adopting it. Status "No address: the only projector found is controlled by device 1204 (Example Room)"; listed `used by device 1204`. | AF3. A duplicate is the dealer's mistake to fix, not ours to hide. |
| DS7 | **A candidate that cannot be resolved**: its PJLink port busy (the stock driver, F15), TCP not accepted, or a password set | The reads end `busy`, `refused` or `silent`, or `auth_required` (greeting `PJLINK 1`). | **A**: busy and unreachable: wait and retry on the ladder and at +10, +30, +90 s; **no adoption while any candidate is unresolved** (it may be a second LTV); Status "A projector answered at 10.0.2.160 but could not be checked (PJLink busy); trying again at 21:05". A password: no retry can classify it, so it ends the wait and makes the adoption **offer-only** while it answers; Status "A projector at 10.0.2.162 asks for a PJLink password and was not checked: type the address of this device's projector". | A wrong "exactly one" is the one error this feature must not make (AF5); `EP` T1; v1 §6.2 (`busy` rests the port); a password-protected projector of another brand must not block the wait for ever (it must not be adopted either). The dealer can always type. |
| DS8 | **Another brand's PJLink Class 2 projector, or another AWOL line, answers** | Standard projectors answer `%2SRCH` after up to 10 s (F14); `CLSS ?` answers `2` or the Aetherion family's name (REPORTED). | **F**: adopting it; **A**: listed `not an AWOL LTV`. | `EP` A4, Q6 (v1 refuses other lines); AF5. |
| DS9 | **Another LTV model** (an LTV-2500), or a unit whose product name is gone (`INF2 ?` answers the bare `LTV`: factory reset, `EP` S5, S7) | Same firmware family (FW `04` §1.1), `INF2 ?` another text or the fallback (FW `08` R2.2). | **O**: listed `another LTV model: LTV-2500` or `an LTV with no model name`; typing its address works; not adopted. | AF5; owner question AQ1. The bare `LTV` cannot be told from another model, so adopting it would admit the whole family. v1 drives the family but does not claim it tested (`v1-design.md` §1.4). |
| DS10 | **A candidate outside the controller's /24, or the controller's address unknown** | A routed or second-segment answer; `GetControllerNetworkAddress()` nil. | **O**: listed `outside this network`; the Status says so. | AF20; F9. |
| DS11 | **Two or more devices of this driver in the project** | Every armed device's finder hears the same answers (forwarded by the hub, §8). | **O**: no device adopts by itself, whatever the candidates (AF5, unless a `MAC Address Override` names the unit, DS5). Each lists what it found; once the dealer types or clicks one device's address, the others find that projector claimed (DS6) and still only offer. | A second projector in standby is invisible to "exactly one" (DS20), and two devices already mean two projectors' worth of rooms: the case where a wrong pick is likeliest. It also removes the one race between our own devices: the only multi-device acts left are follows, each by its own MAC. |
| DS12 | **The dealer types an address while discovery runs** | `OnNetworkBindingChanged` and a non-empty `GetBindingAddress` that the driver did not write. | **A**: discovery ends; any adoption in flight is abandoned before its write (the write re-reads the binding and goes only into an empty one); `ever` is set. | AF2, AF4. |
| DS13 | **The dealer clears the address later** | The binding is empty again. | **F**: re-adoption and any search. **O**: `Find Projector`, then `Use This Address`. | AF4: the cutover's way back (v1 §9.3). |
| DS14 | **The switch is Off** | — | **A**: nothing runs; an armed device stays armed and resumes when the switch is On. | AF13. |
| DS15 | **No UDP listener anywhere** (another driver holds 4352; `LISTEN_UDP` false; no hub answers) | A search could be sent but no reply can be heard (the reply goes to port 4352 of the sender, F11). | **F**: searching (no packet is sent that cannot be answered, as `listener:search()` already does); Status "No address: type the projector's address under Connections ▸ Network (searching needs UDP 4352, which another driver holds)". | v1 §4.14; `EC` X3. |
| DS16 | **The write into an empty binding does not take** (K3d) | `GetBindingAddress` still nil after the call, or the page shows no address. | **O**: `ADDRESS_ADOPT` false; the found address is shown in Found Projectors and Attention: "type it in Connections ▸ Network". | AF10(c): the driver never runs on an address the page does not show. |
| DS17 | **ARP disagrees after the write** (a proxy-ARP network, a repeater, a forged host) | `GetDeviceMAC(6001)` returns a MAC other than the one the candidate reported, or none; a report from that address does not change that (no vouching, AF7). | **A**: not confirmed (AF12): the address is cleared when K3d shows the cycle works, otherwise it stays and the identity holds as `mismatch` against the tentative MAC; the candidate is rejected 10 min; Attention `follow_failed` ("10.0.2.160 answered as a projector but the controller's ARP table shows another MAC"). | `EP` A7 (two sources must agree). A forged host sends the report itself, which is why the report cannot be the second source. |
| DS18 | **The projector answers from its Wi-Fi address** | The reply's source is the Wi-Fi address; the MAC inside is the wired one (FW `08` R2.4); ARP shows the Wi-Fi MAC. ARP can be read only through the binding (F4), so this shows up at the confirmation, after the write. | **O**: the confirmation fails (ARP shows the Wi-Fi MAC, the report the wired one), the write is undone (AF12), and the candidate is kept as an offer, **not retried automatically** until its address or MAC changes; Attention `wifi_offer` ("answers from a different network interface; Wake-on-LAN is not confirmed there: click Use This Address if it is this projector"); the click's write is followed by v1's identity check, which may vouch (the dealer chose). | `EP` A6; SDK `SendWOL` "does not work over Wi-Fi"; AF7, AF19: the report from the address under test would vouch for a forger as well. |
| DS19 | **Another Control4 project (another controller) on the same LAN** | Its devices' claims are invisible here (only this project's siblings answer). | **A** (no way to tell); the manual says to type the address on a shared network and to keep a second project off the segment. | `EC` X6; AF3 is bounded by this project. |
| DS20 | **A second projector that is asleep** | Only the awake unit answers; with one device in the project the "exactly one" test passes for it, though it may be the other room's. | **A** (accepted residual): adopt; Last Action says it was the only projector that answered and its MAC's last two octets, so the dealer sees it at once; AF4's drop makes the fix one edit while no command has gone out. **F**: any claim to know the room. | The device cannot know which room a unit is in (`EP` A3). A house with two projectors types the first address or sets `MAC Address Override` (the manual says so beside DS4). |
| DS21 | **A host that answers the search as an LTV** (a forged adoption: its own MAC in `%2ACKN=`, `CLASS2`, `V1.…` and `LTV-3500Pro` strings, an ARP MAC equal to the MAC it reported) | It passes the three reads and the ARP check; it is the only eligible candidate while the real projector is off. | **A** (accepted residual, section 11): the adoption goes through and the device then controls that host; a PJLink password's digest would reach it. The dealer sees MAC and address in Last Action; clearing the address stops it; the switch Off removes the whole exposure. | Nothing on the wire tells an LTV from a host that imitates one; AF5's one-device rule and the measured-build gate are the bounds. |

### 4.2 Following: a device with an address (FW)

| # | Case | What happens | Driver | Why and source |
| --- | --- | --- | --- | --- |
| FW1 | **A new address while the projector is on** (a link bounce; a router change) | The old address goes silent. At its network-up the projector sends `%2LKUP=<MAC>` from the new address to the controller (FW `08` R2.4). Whether an IP change without a link event sends one is AFH1. | **A**: the datagram carries the MAC in use, so it is the trigger; G11 asks the bound address one fresh read and goes on only when that is silent, refused or another host; gates, reads, write, ARP (§7); Last Action "Followed the projector from 10.0.2.160 to 10.0.2.161 (MAC …:53:01)". | `EP` A1, §10 rule 12 (a datagram is a hint that triggers a read). |
| FW2 | **The projector moved while in standby; a Control4 `ON` wakes it** | Wake-on-LAN is a broadcast by MAC, so the projector wakes at its new address while the probe asks the old one (`EP` A1: "a wake that fails while the projector came on elsewhere"). It sends `%2LKUP` at boot; a search 30 s and 100 s into the wake window also reaches it (its PJLink service starts with the network, FW `08` R3.4). | **A**: follow **inside** the sequence; the `ON` intent, its deadline and its input are untouched; `power:hint("address", "follow")` keeps the WAKING state and moves the probe to the new address at once; the wake lands, Last Action shows both. | The point of the feature: the owner's complaint is about commands that fail, and a moved projector made every `ON` fail. `EC` T3 (the intent survives); AF27. |
| FW3 | **The old address is reassigned to another host** | A connect succeeds at 10.0.2.160, ARP shows another MAC, no report vouches: verdict `mismatch`, every state-changing command held (A2). | **A**: one search for the stored MAC (a held episode); if it is found elsewhere and the gates pass, follow, and the hold ends because the MAC now answering is the one in use; if not found, the hold stays and Attention `another_device` stands. **O**: `Use This Projector`. | `EP` A2, A7; v1 §4.13 ("a later check that finds the MAC in use again" releases a hold). |
| FW4 | **The dealer types a new address** | `OnNetworkBindingChanged`; an address the driver did not write. | **F**: following or adopting until the stored projector answers there (pending, persisted, AF2). Candidates still show as an offer. | AF2; MF CA3. |
| FW5 | **The typed address is wrong** (a typo) | Nothing answers there; the projector sits elsewhere. | **F**: following (pending). Status "Not answering at 10.0.2.162 (the address was changed to it at 21:02; not moved automatically)" (here 10.0.2.162 is the mistyped address). The dealer fixes the typo. **O**: `Use This Address` takes the offer. | AF2. The fix is one edit, or one click; the automation never fights it. |
| FW6 | **The dealer types the old address back after a follow** | The projector is at the followed address; the old one is dead. | **F**: following again (the edit is pending until the projector answers at the typed address; MF's exception for the last-seen address is **not** taken). **O**: `Use This Address`. | The dealer who retypes the old address is saying "stay"; an automatic second follow within minutes would be the fight the rule forbids. |
| FW7 | **The switch is Off** | — | **F**: search, read, write. **O**: the candidate a datagram reveals is offered (`Use This Address`). | AF13, AF14. |
| FW8 | **A candidate outside the anchor's /24** | The projector's new address is on another subnet. | **O**: Attention `moved`: "…it is outside this network's /24"; typing or `Use This Address`. | AF20. |
| FW9 | **A candidate address a sibling holds** | Another device of this driver reports it as its own address, with another MAC. | **F** (unless the sibling's own verdict is `mismatch`: MD8). Attention names the device. | AF3; `EP` A5. |
| FW10 | **A candidate fails the reads** (another model or line, PJLink off, not LTV strings) | `CLSS`, `SVER` or `INF2` differ from the family or from the stored model. | **F**: writing; listed with the reason. A different **firmware** of the same family is not a failure (an update came meanwhile, `EP` S6), nor is a lost product name (the bare `LTV` against a stored `LTV-3500Pro`, `EP` A9). | AF7; `identity.family()`; `08` R2.2. |
| FW11 | **The candidate's PJLink port is busy** (the stock driver, F15) | The reads end `busy`. | **A**: retry at +10, +30, +90 s, then wait for the next datagram or search; `PJLINK_BUSY_LIMIT` and the rest rules of v1 §6.2 apply to the candidate's host too (never more than two abandoned connections before a rest). | v1 §5.1, V5; F15. |
| FW12 | **Flapping**: more than 3 follows an hour or 6 a day | Short leases, a router that changes addresses, two units swapping and a bug. | **F**: following until the guard clears; Attention `flapping` "The projector moved 3 times in an hour: not following until 22:14. Reserve an address for it in the router, or click Use This Address". **O**: the click. | AF11; MF L31. |
| FW13 | **Two candidates carry the stored MAC** (a stale record, a forged datagram, wired and Wi-Fi) | Both claim it. | **A**: verify in the order heard, at most 3 a window; the first confirmed wins; the others are not read again for `REJECT_MS`. | MF FA10; AF11. |
| FW14 | **A forged `%2LKUP` or `%2ACKN`** with the stored MAC from another host | F14: nothing authenticates a datagram. | **A**: read-only checks only: G11, reads without a digest, the /24, **ARP equal to the stored MAC twice after the write (no vouch)**, no digest to the address until then, the caps, undo (section 11). **F**: acting on the datagram alone. | `EP` §10 rule 12; MF F4, FA11. |
| FW15 | **A follow while a Control4 command is in flight** | An input, key or blank exchange is open at the old address. | **A**: the write waits for the quiet point (at most `QUIET_MAX_MS`); at the write the exchange to the old address is abandoned and its late result dropped (§5.4 step 6), never repeated; a greeting that comes there later gets nothing of the caller's, only the harmless read `%1CLSS ?` (#55); a key or input sent afterwards goes to the new address. | v1 §5.7, V5 (keys and the standby are never retried). |
| FW16 | **A follow while WAKING, BOOTING or ON** (FW2) | The wake probes the old address; or the first answers at the old address came before the move. | **A**: a follow keeps the state (AF27): the intent, its deadline, the wake; the contact record restarts, so `first_up` is set again at the first answer at the new address and a BOOTING projector's settle counts from there (5 s). Nothing fires: no event 1 to 4, no `awol.seen` write. | `EC` T3; v1 §6.1; AF27 (as built, `address_changed` would reset BOOTING and ON to UNKNOWN, F18). |
| FW17 | **A follow during SHUTTING_DOWN** | The standby was written at an address the projector had left, so it never arrived. | **A**: the sequence goes on; at the new address the projector answers, so the off ends failed ("still answering … not repeated"), never repeated. | v1 §6.1, rule 4; the toggle is never sent twice. |
| FW18 | **A Director restart or an update in the middle of a follow or an adoption** | The record says `wrote.confirmed = false` and holds `wrote.mac`. | **A**: the first row of §5.3: the tentative MAC is restored, the ARP confirmation runs; equal confirms; different undoes (AF12); no ARP entry (the projector in standby) keeps it unconfirmed until the next answer decides, state-changing commands waiting meanwhile. | `EC` L2, L12. |
| FW19 | **The write did not survive an update or a restart** (K3c) | The Network page holds the old address; the record says the driver wrote another. | **A**: re-verify the written address (reads, a search), re-apply it, count no new follow. If it does not verify, the record is cleared and the ordinary triggers apply. | AF9, AF10(b). |
| FW20 | **A replaced unit at a new address** (another MAC, same model) | A search answer carries a different MAC; the old unit is nowhere. | **F**: following or adopting it. **O**: Attention `other_unit` "Another LTV answers at 10.0.2.162 (MAC …:53:02): if it replaces this projector, type its address and click Use This Projector". | `EP` A3. |
| FW21 | **The projector moved with PJLink switched off** | No UDP, no `%2LKUP`, 4352 refused; only 4660 listens (`EP` S1). | **F**: any scan; the driver cannot find it. Status and Attention are S1's. | AF22; `08` R1.1 (4660 has no identity). |
| FW22 | **No stored MAC yet** | A typed address, the projector never seen on. | **F**: following (nothing to match). Attention `no_mac` as v1. | AF6; `EP` A8, L11. |
| FW23 | **The remote IP is not the controller** (empty, stale after a controller replacement, reset by a firmware update) | No `%2LKUP` ever arrives; `%2ACKN` replies are unicast to the **searcher**, so they still do. | **A**: the passive trigger is gone, the active ones (a search after a failed wake, after an outage, at start) work; follow is slower, not broken. The v1 Attention `notifications` item stays. | F11, F12; `EP` S4. |
| FW24 | **No listener** (no UDP port bound, no hub) | No datagram and no reply can be heard. | **F**: following. The Status says why (`Control Ports`: `UDP 4352: held by another driver`). | DS15; `EC` X3. |
| FW25 | **The projector on Wi-Fi** | ARP shows the Wi-Fi MAC; the report names the wired one. | **O**: not followed (the vouch of a report from the address under test is forgeable, AF7): the confirmation fails, the write is undone and the candidate is kept as an offer, not retried until its address or MAC changes; Attention `wifi_offer`. **A** only when identity already holds a vouch for exactly this (MAC in use, ARP MAC) pair, recorded in this run at an address the dealer chose (AF19); the wake MAC stays the wired one. | `EP` A6; AF7, AF19. |
| FW26 | **A lease renewal at the same address** | No connectivity change (ASSUMED); no datagram. | **A**: nothing happens and nothing costs anything. | F12. |
| FW27 | **The address is cleared** | The binding is empty. | **F**: nothing; the device is stopped (AF4). | AF4; `EC` N5. |
| FW28 | **A hostname on the Network page** | `GetBindingAddress` returns text that is not an IPv4 literal (`EC` N6). | **F**: following and adoption (the dealer chose name resolution, which tracks a move by itself). No Status change. | The driver never replaces a name with a number the dealer did not choose (AF1, AF2). |
| FW29 | **A command arrives after the projector moved and before the write** | The bound address is silent or refuses; a T1 candidate is being verified, or T3's search window is open. An OFF would need a fresh answer (`no_fresh_answer`), an input would go to the dead address. | **A**: the state-changing job is parked by `when_settled` (at most `SETTLE_MAX_MS`) and then goes to the address the follow left; Off's failed fresh read waits the same way, so no Power Off Failed for a projector that is being found; the first silent contact has already started T3's search (AF27). If no follow comes within `SETTLE_MAX_MS` the command fails as in v1. | The owner's goal: the first press lands (AFA2, AFA5). |
| FW30 | **The projector moved in standby, was then switched on by its remote, and no `%2LKUP` reached the controller** (remote IP unset or stale, FW23; AFH1) | The bound address is silent; nothing was commanded, so no trigger fires, and Status reads Off while the projector is on. | **O**: `Find Projector` then `Use This Address`, or the next Control4 `ON` (T2 finds it). **The stated limit** of the manual: with the remote IP set to the controller (the house) the `%2LKUP` follows it (FW1); a DHCP reservation removes the case. No periodic search runs for it (AF6). | `EP` N8 (a broadcast costs everyone), AF6: the cost of "no search on every standby". |

### 4.3 Control4's side (CT)

| # | Case | What happens | Driver | Why and source |
| --- | --- | --- | --- | --- |
| CT1 | **A device is added** (`EC` L1) | `OnDriverLateInit(DIT_ADDING)`; no address; the property table is empty at first init (`EC` F28). | **A**: late init reads the binding; no address and no `ever` means armed, so the ladder starts (§6.1); an empty `Find And Follow Address` reads On (AF13); nothing that changes the projector is sent. **F**: choosing a projector before the checks of AF5. | v1 V20 (start-up is silent: a search and reads are not commands); AF4. |
| CT2 | **An update in place** (`EC` L2) | `DIT_UPDATING`; timers killed; properties, store and bindings kept. | **A**: `OnDriverDestroyed` closes the clients, cancels the searches and any open sibling lookup, sends the hub's BYE (§8.5) and destroys the UDP server; late init reconciles (§5.3) and resumes discovery or following from the record; a half-done write is confirmed or undone. | `EC` L2, T2 (generation numbers on every callback). |
| CT3 | **A Director restart or controller boot** (`EC` L12, L13) | `DIT_STARTUP`; ARP empty after a boot; timers, sockets and the UDP server gone. | **A**: as CT2; the ladder restarts from its first step; the follow caps (persisted epochs) and `pending` survive. **F**: any command at start. | AF9; v1 V20. |
| CT4 | **The device is deleted** (`EC` L7) | `OnDriverRemovedFromProject`, then `OnDriverDestroyed`; the binding goes with the device. | **A**: stop, BYE to siblings, nothing sent to the projector. | `EC` L7; the record is per device id and goes with it. |
| CT5 | **Deleted and added again** (`EC` L8) | A new device: empty store, `ever` false. | **A**: the new device is armed and adopts the projector as in DS1 (the old device's programming and bindings are still lost: the manual still says never delete to fix). | The loss of programming is unchanged; the loss of the address is now undone by itself. |
| CT6 | **A project backup restored on the same controller** (`EC` L15) | The Network page's address and the property rows come back with the project; the persisted store may not (`EC` F6). | **A**: the address is there, so the device is addressed; `ever` and `pending` are read back from the `Projector Address` row (AF28), so a stopped device stays stopped and a pending address stays pending; the `adopted` mark and the follow caps are lost (benign: a hold to click, a forgotten flap count). If the restore predates the first address, the device is armed. | AF4, AF9, AF28. |
| CT7 | **Restored on a replacement controller** (`EC` L16) | The controller's address changed: the projector's remote IP is stale, so no `%2LKUP`; `awol.controller` differs. | **A**: v1's Attention `controller_moved`; searches still work (FW23); adoption and following use the **new** controller's /24 as the anchor when the device is armed. | `EC` L16; F11. |
| CT8 | **The stock device is armed** (`EC` M1) | The stock driver holds the PJLink thread 30 s at a time (F15): every read at a candidate waits for its greeting. | **A**: reads at candidates follow v1's busy rules; adoption and following are slow, not wrong (DS7, FW11); nothing touches the stock device (AF22). The cutover (v1 §9.2 C1) still says to type the address, which is faster. | `EC` M1, M2, rule 8. |
| CT9 | **`MAC Address Override` is edited** | The identity's MAC in use changes. | **A**: the follower's target MAC is the one in use; discovery's pick follows the override (DS5); pending is unaffected. | v1 §4.13 ("override wins"). |
| CT10 | **The switch is toggled** (AF13) | `OnPropertyChanged`. | **A**: Off cancels a search, a verification and a write that has not happened yet (generation number) and leaves any address as it is; On re-arms from the record. | `EC` T2. |
| CT11 | **An address edit arrives as `false` then `true`, or not at all** (K3a) | `OnNetworkBindingChanged` twice; between them `GetBindingAddress` may be empty; or the edit from one address to another raises no callback. | **A**: decisions wait `EDIT_SETTLE_MS` (2 s) after a callback and read the binding, never the callback's argument, so a transient empty address is not a clear (the settled read equals `known`); an edit that raises no callback is found by the next compare (gate evaluation, `SYNC_MS`) and by the re-read before every write (AF2, AF8). | F3 (the SDK is silent on the order and on A-to-B edits); the existing handler already reads the address at callback time (F19). |
| CT12 | **The driver's own write raises `OnNetworkBindingChanged`** (K3) | Possibly one callback, possibly none, possibly late. | **A**: `write_binding` updates `known` before the call returns, so a callback whose settled read equals `known` is the driver's own and does nothing; v1's handler work (clearing the queue, UNKNOWN, `power:hint("address")`, the 4660 close) runs only when `address:edited()` says the change is a dealer's, and the address module calls `power:hint("address", "follow")` once itself. The same holds for the undo, a clear and a re-apply. | AF8, AF2, AF27. |
| CT13 | **Composer's stale copy puts the old address back** (K3e) | After the driver's write, Composer saves or refreshes its own copy of the project. Not documented. | **A**: until K3e shows a revert, a change back to the address the driver wrote **from** is a dealer edit (pending, one click, neutral text); if K3e shows a short-window revert, `REVERT_MS` re-applies once (AF10(e)); a saved copy older than that window is a dealer edit. | AF2, AF10. It is the one way a good follow could turn into a stuck "pending" state, which is why no text says "you typed" and why the click is always there. |
| CT14 | **Composer's Network page and Network Tools** | The page may need a refresh to show a driver-written address; Network Tools shows a connection not held open as offline unless `SetBindingStatus` says otherwise (F10). | **A**: `SetBindingStatus` online after the confirming exchange, offline when silence is confirmed (v1 §6.5). The page showing the written address after a refresh is a **condition for enabling writes** (AF10, K3). | `EC` N9. |
| CT15 | **OS 4.x, or any build K3 did not measure** | The same documented calls; `ReceivedFromNetwork` gains `from` (not used); `SendBroadcast` gains a source port (not used). | **A**: nothing in this feature needs 4.x, but there is no 4.x controller to test on (v1 Q12), so **the automatic writes are off on every build K3 did not measure** (AF24): the search, the reads, the offers and the click work. | V3; F1 to F8 are 2.8.0 to 3.0.0; AF24. |
| CT16 | **Stale callbacks after an update** (`EC` T2) | A LuaJIT instance may be reused across an update; a timer or socket callback of the old code may still run. | **A**: every callback of the address module, the finder and the hub checks the generation number and returns when stale. | `EC` T2, L2. |
| CT17 | **Programming, Navigators, rooms** | The device id and the proxy do not change when the address does. | **A**: nothing in programming changes; a follow decided before silence is announced shows nothing, one that lands later shows as the outage and return the power events show (AF15). **F**: driving a room. | AF15, AF27. |

### 4.4 Several devices of this driver (MD)

| # | Case | What happens | Driver | Why and source |
| --- | --- | --- | --- | --- |
| MD1 | **Two devices, two projectors, both armed** | Each finder hears both answers; each sees two eligible candidates. | **O**: both offered (DS4, DS11); nothing is adopted while two devices exist (AF5). After the dealer types or clicks one device's address, the other lists that projector as claimed (DS6) and still only offers. | DS4, DS11; AF3. |
| MD2 | **Two devices, one projector** (a re-add, a typo, `EC` L10) | Both address the same projector. | **A**: the second armed device finds it claimed (DS6) and says so; a dealer who typed the same address on both gets two devices that both follow it, each writing only its own binding (harmless, `EC` L10). | AF3. |
| MD3 | **The hub election** | The first device whose `CreateServer(4352, "", true)` succeeds is the hub; the others get false and a text (ASSUMED, K9a). | **A**: the others ask the siblings (from `GetDevices`, §8) who listens; the hub answers; a device subscribes. Retries at `HUB_RETRY_MS` (2 s, 10 s, 60 s) then every `LISTEN_RETRY_MS`. | F5, F7, F8; `EC` X4. |
| MD4 | **The hub's device is deleted, updated or restarted** | `OnDriverDestroyed` destroys the UDP server. An update or a restart restarts every device of the file together. | **A**: the hub's BYE tells subscribers at once; each then tries to bind (2 s, 10 s, 60 s); the first wins, announces itself, the rest subscribe again. | `EC` X4 ("if the owner device is deleted, another binds at its next attempt": made prompt by the BYE). Whether `DestroyServer` frees the port at once is K9b's question; the retry schedule covers either answer. |
| MD5 | **A sibling is silent or disabled** | It never answers a `WHO`. | **A**: adoption is unaffected (the devices are counted by the project lookup, not asked; with two or more it is offer-only anyway); a follow's sibling check (G7) is skipped with a log line and the ARP check stands (a silent sibling at the candidate address is caught there). **O**: the dealer types. | AF3, AF7; the safe side of an unknown. |
| MD6 | **Messages cannot be delivered** (AFK1 fails) | `SendToDevice` between devices of one driver is lost or one-way. | **A**: `SHARE_UDP` false: a device that cannot bind polls and does no automatic address work (v1 behaviour); the device that is the hub still adopts (if it is the only device) and follows; Status "UDP 4352 is held by device 1204: this device cannot find or follow addresses by itself". | AF18; v1 V18's original rule. |
| MD7 | **Another driver (not ours) holds UDP 4352** | `CreateServer` false and no sibling answers. | **A**: as DS15 and FW24 for every device; one bind attempt at each start and hourly (a failed bind costs nothing). **F**: taking the port from it. | `EC` X3. |
| MD8 | **Two projectors swap addresses** (two LTVs, each a device) | Device A's projector now sits at the address device B holds, and the reverse. Each device's identity check fails (ARP differs), each searches, each finds its own MAC at the other's address. | **A**: each device's `IAM` reply carries its verdict; a sibling whose verdict is `mismatch` at that address does not hold it (AF3), so both follow; the caps bound any ping-pong. | A deadlock otherwise: each wants the address the other holds. |
| MD9 | **A device is added to a house that already has a hub** | Its `CreateServer` fails. | **A**: it asks, finds the hub, subscribes, and its armed discovery runs from the forwarded datagrams (the search it sends is a broadcast; the replies reach the hub, which forwards them); it only offers, since two devices exist (AF5). | §8. |
| MD10 | **Two devices both bind UDP 4352** (a Director that binds with address reuse; K9a) | Both think they are the hub and announce `AWOL_HUB`; a unicast datagram reaches only one of them. | **A**: a hub that receives an `AWOL_HUB` from another device lets the one with the **higher** device id give up the role (`DestroyServer`) and subscribe; if K9a shows both binds succeed and this cannot be settled, `SHARE_UDP` is false. | F5 (a second bind failing is ASSUMED); `EC` X4. |

---

## 5. The address record, the dealer's edits and the write

### 5.1 The persisted key `awol.address` (schema 1, tolerant reads, strict writes)

Written with `C4:PersistSetValue` only when it changes, read once at start
(`EC` T6); unknown fields are kept and carried over (`EC` T5). It never holds
a desired state, only what the driver did and what the dealer did. Each field
is defined once, here; the other sections use these words.

| Field | Value | Meaning |
| --- | --- | --- |
| `ever` | `true` or absent | the Network page has held an address, confirmed or changed by hand. Set (a) at the **confirmation** of an adoption, follow or click, and (b) by the first non-empty address the driver finds on the page that it did not write; **never by an unconfirmed write**, never cleared. Absent plus an empty binding means **armed**; `ever` plus an empty binding means **stopped** (AF4). |
| `pending` | `{ address, at }` or absent | an address changed by hand that the stored projector has not yet been confirmed at (AF2). |
| `wrote` | `{ address, from, mac, at, how, confirmed }` or absent | the driver's last write: `how` is `adopt`, `follow`, `click` or `reapply`; `from` the address it replaced (absent for an adoption); `mac` the MAC the write is verified against (the stored MAC for a follow, the candidate's reported MAC for an adoption or a click); `confirmed` false until the ARP confirmation of §7.5 (a click has none: it is true when the read-back of §5.4 step 7 succeeds). |
| `adopted` | `{ address, mac, at, proven }` or absent | the last adoption: `proven` turns true when the driver first writes a state-changing line to the bound address (Wake-on-LAN included) or the dealer clicks `Use This Projector`; while false, another address typed by the dealer drops the adopted MAC (AF4). |
| `last_seen` | `{ address, at }` or absent | where the MAC in use last verified (`same` or `learned`): the anchor of the /24 rule (AF20). |
| `follows` | the epochs (whole seconds) of the follows of the last 24 h | the flap guard (AF11); older entries are dropped when the key is next written. |

`awol.identity` (§3.11 of v1) is unchanged: the MAC, how it was learned
(`ackn` now also at an adoption), the history of three, the model and the
firmware; a tentative MAC (§5.4 step 4) is held in memory and written only
when it is settled. v1's `awol.controller` still records the controller's
address. AF28 says what the `Projector Address` row keeps for a restore.

### 5.2 A dealer's edit, the driver's own write, and what pending is

The driver learns of a change of 6001's address by **comparing the binding
with `known`** (AF2): `known` is the address the driver last saw on the page or
wrote, and `write_binding` (§5.4) updates it for every write, the undo, a clear
and a re-apply included. The comparison runs after each
`OnNetworkBindingChanged` and `EDIT_SETTLE_MS` (2 s), at late init, at every
gate evaluation and every `SYNC_MS` (30 s); it uses the binding's value, never
the callback's argument (CT11), and it does not depend on a callback arriving.
The **write window** is the `WRITE_READBACK_MS` after a write: while it lasts a
read equal to the address the write replaced is "not applied yet", not an edit.
The table is first-match.

| Value read (settled) | Rule | Result |
| --- | --- | --- |
| equal to `known` | a callback with no change, the driver's own write (a late callback included), a transient empty that went back | nothing |
| the previous `known`, or empty, inside the write window | the write is not applied yet (the driver's own write may raise its callback false and then true, the page empty for an instant, K3a; the driver's `identity:reset()` in the write runs the compare in that instant, CT11, CT12; amended in wave 2) | nothing yet; the read-back of §5.4 step 7 decides at the window's end, and a dealer's clear inside the window is caught by the follower's confirmation read |
| empty, `ever` set | the dealer cleared it (a transient between two edits is told by the settled read) | `pending` and `wrote` cleared, every search and verification cancelled, `known` updated: **stopped** |
| empty, no `ever` | a device never addressed | nothing: it stays **armed** |
| equal to `wrote.from`, within `REVERT_MS` of the write, `REVERT_MS` > 0 (K3e showed Composer reverts, AF10(e)) | not an edit | the write is re-applied once; a second revert sets `ADDRESS_FOLLOW` false for the device |
| anything else | a dealer edit | `ever` set; `pending = { address, at }`; `wrote` cleared; if `adopted` exists and is not `proven`, `identity:drop_adopted(adopted.mac)` and `adopted` cleared (AF4); `known` updated; the generation number bumped (an in-flight verification or write is abandoned at its next step) |

**Pending ends** only when: the identity check at the pending address gives
`same` or `learned` (the stored projector answers there, `last_seen` is
updated); or the dealer clicks `Use This Address`; or the dealer clears the
address (stopped); or `Find And Follow Address` is turned Off (nothing runs
anyway). **It does not end** with time, a restart, or the dealer typing the
old address back (FW6). While pending, an identity `mismatch` at the typed
address is the v1 hold (`Use This Projector` is its click); the follower does
not try to cure it.

### 5.3 Reconcile at every late init

No document says that a driver's write survives an update or a restart (F1),
so the driver compares the page with its record at each late init. `bound` is
the settled `GetBindingAddress(6001)`. The table is **first-match**: the rows
about a half-done write come before the rows about `ever`.

| # | `bound` | Record | Meaning | Action |
| --- | --- | --- | --- | --- |
| 1 | = `wrote.address` | `wrote.confirmed` false | a restart in the middle of a follow or an adoption | restore the tentative MAC from `wrote.mac` (adoption) and run the confirmation of §7.5 now: ARP equal to `wrote.mac` confirms (`ever` set); a different MAC undoes (AF12); **no ARP entry (the projector in standby, or an ARP table empty after a boot, CT3) is not a mismatch**: the write stays unconfirmed, state-changing commands wait (`settling`), and the next identity check at the bound address decides |
| 2 | = `wrote.from` | `wrote` present, `WRITE_SURVIVES` false (K3c showed a write does not survive) | **the write did not survive** | one read at the reverted address: if the stored projector answers there, the dealer's address is right (row 8); otherwise re-verify `wrote.address` (the reads of §7.4 and one search) and, if it verifies, re-apply it through `write_binding` (no new follow counted); if not, clear `wrote` and let the ordinary triggers work. **With `WRITE_SURVIVES` true, or K3c not yet run, this row does not apply and the reverted address is a dealer edit (row 8)**: the driver never fights the dealer on a guess |
| 3 | empty | no `ever` | never addressed | **armed**: the discovery ladder (§6.1) |
| 4 | empty | `ever` | cleared by the dealer | **stopped**: nothing |
| 5 | set | no `ever` | typed while the driver was not running, or it came with a restored project | `ever` set; no `pending` (nothing to protect that the page does not show) |
| 6 | = `wrote.address` | `wrote.confirmed` | the normal case | nothing |
| 7 | = `pending.address` | `pending` | the changed-address rule continues | nothing |
| 8 | set | none of the above | an edit the driver missed | treated as a dealer edit (§5.2): `pending` set, `wrote` cleared |

**A read that failed is not an empty page** (wave 2). `driver.lua` hands the module the raw
`GetBindingAddress(6001)`, so that an error raised by the call reaches it as "unknown". At late init an unknown page
reconciles nothing (rows 3 and 4 would wipe `pending` and `wrote` and turn the stop on), persists nothing, leaves the
Projector Address row as the project kept it and searches and writes nothing (`state()` says `stopped`); the first read
that answers, at the next `OnNetworkBindingChanged` (after `EDIT_SETTLE_MS`) or the standing compare of `SYNC_MS`, runs
the whole reconcile above as if it were the late init, never as an edit the dealer made.

### 5.4 The write, step by step (AF8): `write_binding(value, why)`

1. Gates and verification have passed (§7.3, §7.4); the generation number is
   current; the measured-build gate of AF24 holds (a click is exempt).
2. Wait for the **quiet point**: no exchange of the driver's own is in flight
   to the bound address (`queue:quiet()`, polled every 250 ms), at most
   `QUIET_MAX_MS` (10 s); then go on regardless (an exchange to a dead
   address ends by its own deadline).
3. **Compare.** Read the binding; abandon the write unless it equals `known`
   (for an adoption, unless it is empty). A difference is an edit made while
   the driver was checking: it is handed to the rule of §5.2 and nothing is
   written. This holds for a follow, an undo, a clear and a re-apply as well
   as for an adoption.
4. Persist `wrote = { address = X, from = <bound or absent>, mac, at, how,
   confirmed = false }`. For an adoption, `identity:adopt(mac)` enters the
   candidate's reported MAC as **tentative** first (in memory; never vouched
   for, AF12).
5. `C4:SetBindingAddress(6001, X)`. No `NetConnect` (AF8, AF-D1). `known = X`;
   the write window opens.
6. At once: close the kept 4660 link and abandon the exchanges in flight to the
   old address, whether or not a callback ever arrives (a press into a dead
   socket is the owner's original complaint, and keys are never retried); their
   late results are dropped (§12.3, `result.host`), and a greeting that comes
   there later gets nothing of the caller's, only the harmless read `%1CLSS ?`
   (#55); `settling` is true and
   `verified` false (AF26, AF21).
7. `GetBindingAddress(6001)` must read X within `WRITE_READBACK_MS` (polled
   every 250 ms). If not, the write did nothing: `known` is set to what the
   binding reads, log, count; two such failures in a row set outcome (c) of
   AF10 for the run (module state: `ADDRESS_FOLLOW` and `ADDRESS_ADOPT` false)
   and the candidate becomes an offer.
8. `identity:reset()`, then the confirmation of §7.5. **The power machine is
   told only after the confirmation or the undo** (`power:hint("address",
   "follow")`; a plain `hint("address")` for an adoption), so that an unverified
   host never drives it; a click ends here instead with `power:hint("address")`
   and `identity:check()` and no confirmation.

What each K3 result changes is in section 13; the table of K3 outcomes to
`config.lua` values is there too.

### 5.5 States of the address module

`stopped`, `armed`, `idle` (addressed, the projector answering or off),
`pending`; with activities that run in any of the first three and end by
themselves: *searching*, *verifying*, *writing*, *confirming*. Each activity
carries the generation number and ends at once when it is stale.

| From | Event | Guard | To | Actions |
| --- | --- | --- | --- | --- |
| armed | ladder step or a `%2LKUP` | switch On, a listener (own or hub) | armed | one search window (§6.2), then the decision of §6.3 |
| armed | one eligible candidate | all of AF5 | idle | write, confirmation, learn the MAC (§6.4) |
| armed | the dealer types an address | — | pending | `ever` set; any adoption in flight abandoned |
| idle | a trigger of §7.1 | the gates of §7.3 pass | idle | G11 read, candidate reads, write, confirmation, Last Action |
| idle | a trigger | a protective gate (G1, G3, G6, G8) fails | idle | the candidate becomes the unverified offer (Attention `moved`); nothing is read |
| idle or armed | a dealer edit | — | pending | §5.2 |
| pending | the stored projector confirmed at the pending address | — | idle | `pending` cleared, `last_seen` set |
| pending | `Use This Address` | an offer exists | idle | §5.4 with the click's gates |
| any | the address cleared | — | stopped | §5.2 |
| stopped | the dealer types an address | — | pending | a dealer edit like any other (§5.2): the stored projector must answer there before the follower acts |
| stopped | `Find Projector`, then `Use This Address` | one eligible candidate | idle | the click's write, §5.4 |
| any | the switch Off | — | (kept) | every activity cancelled; nothing written |

---

## 6. Discovery with no address

### 6.1 When it runs, and how often

Only an **armed** device with the switch On and a listener (its own, or the
hub's, §8) searches; whether the result may be written by itself or only
offered is AF5's and AF24's decision, after the window. The ladder, from late
init: the first search at `DISCOVER_LADDER_MS[1]` (5 s) plus a slot of 2 s per
device id modulo 8 (so devices do not search in the same instant, MF F3),
then 60 s, 2, 5 and 10 min after the one before (each delay counted from the
previous search), then every `DISCOVER_REPEAT_MS` (15 min), each step shifted by
up to 10 % by a generator seeded from the device id. Every step respects the
60 s gap of AF11, enforced in `listener:search(owner)`. A search is one
`%2SRCH` + CR broadcast by `C4:SendBroadcast("%2SRCH\r", 4352)` (F6) and a
`SEARCH_WINDOW_MS` (5 s) window in which the replies are collected. Over the
first hour that is seven broadcasts (at about 5 s, 65 s, 3.1, 8.1, 18, 33 and
48 min), then four an hour: the cost of `EP` N8 kept small. The ladder
restarts at every late init. **The passive path needs no ladder**: an
`%2LKUP=` from a projector at its boot (FW `08` R2.4), heard by the listener,
makes its sender a candidate at once, subject to `LKUP_ANY_PER_MIN` (6 a
minute, the cap that stops a flood from costing a read each). **No search is
trusted until K16 has shown that the controller's `SendBroadcast` reaches UDP
4352** (F6): if it does not, the ladder is off and discovery rests on the
passive path alone.

Nothing searches while the device is stopped, switched Off, pending, or has an
address. The searches of a device that has an address are the few of §7.1.

### 6.2 One window: what is heard, read and called

1. The listener (own, or the hub's forwards) puts every `%2ACKN=<MAC>` of the
   window, and any `%2LKUP=<MAC>`, into the **heard** list: address, MAC, time,
   the command; deduplicated by address and MAC, at most `LISTED_MAX` (8), the
   rest counted ("and 3 more"). Memory only. This controller's own broadcast
   is dropped, as v1's listener does. A reply may come up to 10 s after a
   standard projector's search (F14); the LTV answers at once (F11), so the
   window is 5 s and a late stranger is simply not in this window's list.
2. A **candidate** is a heard entry whose address is private IPv4 (AF20) and
   whose MAC is a valid unicast MAC. Others are ignored and logged. One that is
   outside the anchor's /24 is listed `outside` and **never read**.
3. Each candidate in the /24 that is not already known to be claimed (AF3,
   §8.4) or this device's own (MAC equal to the one in use) is **read**, one candidate
   at a time, by `transport:pjlink_at` (§12.3): `CLSS ?`, then `SVER ?`, then
   `INF2 ?`, each on its own connection and only after a `PJLINK 0` greeting,
   never with a digest (AF21). The reads stop at the first answer that decides:
   `CLSS ?` other than `CLASS2` ends it as "not an AWOL LTV" after one read,
   which is all another brand costs. The whole classification of one
   candidate has `VERIFY_MS` (120 s: three greetings at the stock driver's 30 s
   are 90 s, F15) and the busy rules of v1 §6.2 apply to the candidate's host.
4. Every candidate then has one **class**, shown in `Found Projectors`:

| Class | Meaning | Shown as (after the address and the MAC) |
| --- | --- | --- |
| `this` | the MAC is the one in use | `(this projector)` |
| `claimed` | a sibling holds its address or MAC | `(used by device 1204)` |
| `eligible` | LTV family, `INF2` in `ADOPT_MODELS`, unclaimed, in the anchor's /24 | `(LTV-3500Pro, not used)` |
| `other_unit` | LTV family, another MAC, while this device has a MAC | `(another unit)` |
| `other_model` | LTV family, `INF2` outside `ADOPT_MODELS`, the bare `LTV` included | `(another LTV model: LTV-2500)` or `(an LTV with no model name)` |
| `not_ltv` | `CLSS ?` or `SVER ?` is not the family's | `(not an AWOL LTV)` |
| `outside` | not in the anchor's /24 | `(outside this network)` |
| `busy` | PJLink busy after the retries of §7.4 | `(PJLink busy: not checked)` |
| `password` | greeting `PJLINK 1` | `(password set: not checked)` |
| `unreachable` | TCP refused or silent | `(not answering on TCP)` |

   `Found Projectors` is the row of v1 (§3.5, STRING, read-only), written
   from the list, this device's own entry first, then by address; the row is
   written only when its text changes.

### 6.3 The decision

After a window, when no candidate is still being read:

1. If `MAC Address Override` is set: exactly one `eligible` candidate carries
   it: **adopt it** (the dealer named the unit, so the one-device condition of
   AF5 does not apply). None: Status "No projector with MAC …:53:01 answered".
2. Otherwise **adopt** only when all of AF5 holds: exactly one `eligible` and
   none `busy`, `unreachable` (unresolved, DS7) or `password`; the lookup of
   AF3 is complete and shows this device alone; `ADDRESS_ADOPT` true; the
   controller software measured (AF24).
3. Exactly one `eligible` but a condition of step 2 fails (another device of
   this driver exists, adoption is off, a candidate asks for a password):
   **offer** it: Status says why and `Use This Address` takes it (AF14).
4. Two or more `eligible`: **offer** (DS4): Attention `several_found`; no
   adoption.
5. None `eligible`: Status by the most informative class (§12.5); the ladder
   goes on.

An offer with exactly one `eligible` candidate (for instance after the
dealer's `Find Projector` on a stopped device) is what `Use This Address`
takes (AF14).

### 6.4 The adoption

1. **Re-check** the conditions of AF5: the lookup of AF3 still complete and
   alone, the candidate still `eligible`, the device still armed.
2. **Re-read the binding.** If it is not empty (the dealer typed meanwhile,
   DS12): abandon.
3. `identity:adopt(mac)` enters the candidate's reported MAC as **tentative**
   (AF12, AF19); `write_binding(address, "adopt")` into the empty binding
   (§5.4, `how = adopt`, no `from`).
4. The **confirmation** of §7.5 against that MAC: ARP must equal it, twice.
5. **Confirmed:** `identity:settle_adopted()` persists the MAC (`how = "ackn"`,
   the history gets the previous value, none); `adopted = { address, mac, at,
   proven = false }`; `ever` set; `last_seen` set; `power:hint("address")`
   makes the first read.
6. Last Action `Found the projector at 10.0.2.160 (MAC …:53:01; it was the only
   one that answered) and set the address`; Status becomes the power state's;
   Attention `several_found` clears. The first PJLink answer then reads the
   identity strings as v1 does.
7. **Not confirmed** is AF12: the address is cleared again if K3d shows that
   works, otherwise it stays and the identity holds as `mismatch` against the
   tentative MAC; `ever` stays false; the candidate is rejected for
   `REJECT_MS`.

### 6.5 Flow: a device added with no address

1. The dealer adds the device to Example Room. `OnDriverLateInit(DIT_ADDING)`:
   no address, no `ever`: armed. Status "No address yet: looking for the
   projector on the network".
2. At about 5 s the hub (the first device on the controller, or this one)
   broadcasts `%2SRCH`. The projector, on, answers from 10.0.2.160 with its
   MAC (UNIT, FW). Four other PJLink devices of the house answer too, within
   0 to 10 s: the first three are read once each and are `not_ltv`.
3. The projector is read: `CLASS2`, `V1.00.1A.20250506…`, `LTV-3500Pro`:
   `eligible`; nothing else is unresolved; the project holds this one device
   of the driver (the lookup is complete): adoption.
4. The tentative MAC, the write; `GetBindingAddress` reads 10.0.2.160; ARP gives
   the same MAC as the report, twice; the MAC is settled and persisted; Last
   Action as above; the power machine reads the projector (it sends nothing that
   changes it).
5. Had the dealer typed an address at step 2, step 4's re-read would have
   found it, and nothing would have been written.

---

## 7. Following

### 7.1 Triggers

| Trigger | Evidence of where the projector is | Needs a search? | Cap |
| --- | --- | --- | --- |
| **T1** `%2LKUP=<MAC>` or `%2ACKN=<MAC>` from an address other than the bound one, carrying the MAC in use | the datagram itself | no | the listener's `HINTS_PER_MIN` (a datagram from another address is a hint only if it carries the MAC in use) |
| **T2** a wake sequence reaches 30 s, then 100 s, with no answer at the bound address (two timers the address module owns, started by `wake_started()` and ended by `wake_ended()` from `power_seq`) | an `ACKN` to a search | one search each | `FOLLOW_WAKE_SEARCH_MS`, at most 2 a sequence |
| **T3** the **first silent contact** of a possible outage: state ON or BOOTING with no Control4 `OFF` sent behind it (an outage, not a standby the driver ordered: an Off that has not sent its line yet, whose fresh read is the one that meets the silence, is still a possible outage, wave 2); `silence_confirmed` waits for the result (AF27) | an `ACKN` to a search | one search, at once | one per outage |
| **T4** an identity `mismatch` at the bound address (FW3) | an `ACKN` to a search | one search | one per held episode |
| **T5** driver start, the projector last seen on (`awol.seen`) and silent: **the same call as T3** (`address:outage("start")`) | an `ACKN` to a search | one search | one per start |
| **T6** a `Find Projector` click | the list | the click's search | one per click |
| **T7** reconcile found `wrote` with a reverted page (§5.3 row 2) | the record | one search to confirm | one per late init |

Every search other than a click's keeps the 60 s gap and the hourly cap of
AF11, enforced by `listener:search(owner)`, which refuses (`gap` or `hour`)
and logs. A device whose projector is in standby searches **at most once an
outage**: a projector turned off by its remote is silent exactly as a moved
one is, and one broadcast answers whether it was (`EP` P2); its window ends
about when silence is confirmed, so the events of a real standby are not
delayed.

### 7.2 The candidate

A candidate is `{ address, mac, source = "lkup" | "ackn" | "memory" }` with the
MAC equal to the one in use. The same address for the same MAC is one
candidate (no queue of duplicates). At most `CANDIDATES_MAX` (3) a window,
in the order heard (FW13).

### 7.3 The gates

All must pass for an automatic follow, in this order, before any read at the
candidate. A gate that exists to protect the dealer from the driver (G1, G3,
G6, G8) turns the candidate into an **offer**, with the clause named below,
and **no read is made**: with the switch Off or an address pending the driver
reads nothing (AF13), so the offer is **unverified**, shown as "announced
itself" and not as "answers", and `Use This Address` reads it before it
writes (AF14). A gate that fails because there is nothing to follow (G2, G4,
G5, G9, G11) is silence, logged; G7 refuses and names the sibling. The reads
of §7.4 come after all of them have passed, and a candidate that fails the
reads is listed with its reason and is never an offer.

| Gate | Passes when | If it fails |
| --- | --- | --- |
| G1 | the switch is On, `ADDRESS_FOLLOW` is true and the controller software is measured (AF24) | offer, clause "Find And Follow Address is Off" or "automatic following is off on this controller software" |
| G2 | a MAC is in use (stored or override) | nothing to match (FW22) |
| G3 | not pending, not stopped | offer, clause "the address was changed to 10.0.2.160 at 21:02" |
| G4 | the bound address is an IPv4 literal (not a hostname, FW28) | nothing |
| G5 | the candidate differs from the bound address | nothing |
| G6 | the candidate is private IPv4 and in the anchor's /24 (AF20) | offer, clause "it is outside this network's /24" |
| G7 | no sibling holds the address with another MAC, unless its verdict is `mismatch` (AF3); an unknown lookup skips the gate with a log line | refuse, Attention names the device |
| G8 | the follow caps hold (AF11) | offer, Attention `flapping` |
| G9 | the candidate is not rejected and its per-hour windows are not used up | nothing (Status says so when the cap holds) |
| G11 | the bound address is **not answering as the stored projector**: the driver reads the bound address once (`power:probe_now`, a read that changes nothing) and goes on only when that read ends silent, refused or answered by another host, or when silence is already confirmed or a `mismatch` hold stands; an answer from the stored projector discards the candidate ("still answering at the bound address"); a candidate waiting on that read is kept `CANDIDATE_KEEP_MS` (120 s) | nothing: the bound address works, so there is nothing to offer |
| G10 | a quiet point is reached (§5.4 step 2) | the write waits |

G11 is evaluated before G10. A datagram from a second interface, a late
datagram or a late search reply therefore never moves a working address.

`Use This Address` skips G1, G3, the /24 part of G6, G8 and G11 (they protect
the dealer from the driver, and the dealer has just spoken) and keeps G7, the
private-address part of G6 and the MAC match (§7.4); a click into an empty
binding (a stopped device) has no G4 or G5 to meet.

### 7.4 The reads at the candidate

`transport:pjlink_at(host, …)` (§12.3): `CLSS ?`, `SVER ?`, `INF2 ?`, one line
per connection, after a `PJLINK 0` greeting only, no digest (AF21), deadline
`VERIFY_MS`, retries at +10, +30, +90 s when the answer is `busy`
(`VERIFY_RETRY_MS`), at most `VERIFY_PER_HOUR` windows an hour per candidate
address. The strings must be the LTV family's (`CLSS ?` = `CLASS2`, `SVER ?`
starting `V1.`) and, for a follow, `INF2 ?` must equal the stored model **or
be the bare `LTV`** (a changed **name** (`NAME ?`), a changed **firmware** or a
lost product name is not a mismatch: A9, S6, `08` R2.2); for an adoption
`INF2 ?` must be exactly `LTV-3500Pro` (AF5). A greeting of `PJLINK 1` ends the
reads: for a follow the candidate rests on its MAC sources alone (the
datagram's MAC, then ARP after the write), which is allowed; for an adoption it
is not (a password-protected candidate is listed and offered, DS7, FM9). These
reads create the controller's ARP entry for the candidate; the confirmation of
§7.5 does not depend on that, since it reads the table through 6001 after the
write.

### 7.5 The confirmation, and the undo

After the write (§5.4):

1. **Settle, don't refuse** (AF26). For at most `CONFIRM_MS` (10 s) the address
   module is *confirming*: `settling()` is true and `verified()` false. A
   state-changing job that arrives is **parked** in the queue under its own
   deadline (not refused, not a fault, never `identity_held`) and goes when the
   window ends; `power_seq`'s silence confirmation and Off's failed fresh read
   wait on the same primitive; the transport answers **no authentication seed**
   at the bound address, so no digest goes to a host that may be a forgery
   (AF21); `identity:check` parks and runs when the window ends, so a forged
   host's report cannot be vouched for meanwhile. Reads that send no digest are
   not held, but what they read at the bound address is **not evidence for the
   power machine** meanwhile (`S:note` ignores it while `verified()` is false).
2. **Read ARP** with `GetDeviceMAC(6001)` at `ARP_LAG_MS` plus the times of
   `CONFIRM_READS_MS` (0, 1, 3, 6 s) after the write, so that no read is taken
   before the call has had time to track the new address (K3b measured how
   long). The write is **confirmed** when two reads at least a second apart
   both equal the MAC it is verified against (`wrote.mac`: the stored MAC for a
   follow, the reported MAC for an adoption), or equal an ARP MAC that identity
   vouched for that same stored MAC earlier, at an address the dealer chose (the
   same projector on its Wi-Fi interface, AF19). **A report from the new
   address never counts** (AF7). A nil or different read keeps waiting until
   `CONFIRM_MS`.
3. **Confirmed:** `wrote.confirmed = true`, `ever` set, `last_seen`, a `follows`
   epoch (not for `how = click` or `reapply`), an adoption's MAC settled
   (§6.4), `identity:reset()` then the parked `identity:check()` (verdict
   `same`), `SetBindingStatus(6001, "online")` after the first answer,
   `Projector Address` row, Attention `moved` cleared, Last Action,
   `power:hint("address", "follow")`, the queue released, every `when_settled`
   waiter called.
4. **Not confirmed** at `CONFIRM_MS`, or ARP equal to another MAC that identity
   had not vouched for earlier, or no ARP entry at all: **undo** (AF12): for a follow
   `write_binding(wrote.from, "undo")` and the read-back, `wrote` cleared, the
   candidate rejected for `REJECT_MS`, Attention `follow_failed`, Last Action
   `Not followed to 10.0.2.161: the controller's ARP table does not show the
   projector there; the address is 10.0.2.160 again`, `power:hint("address",
   "follow")`; for an adoption the clear or the hold of AF12. The queue is
   released after the undo.

### 7.6 Flow: the projector moved while off, and Control4 turns it on

1. At 21:00 the projector is in standby; its lease then expired and the router
   gave it 10.0.2.161. The device's address is 10.0.2.160, `last_seen` the same.
2. A source is picked. `ON` and `SET_INPUT` arrive; the intent is persisted
   (`awol.intent`); Wake-on-LAN goes out by MAC (a broadcast, so the move does
   not matter to it); the probe asks 10.0.2.160 and gets silence.
3. The projector boots at 10.0.2.161 and, at its network-up, sends `%2LKUP=
   <MAC>` from 10.0.2.161 to the controller (FW; the house's remote IP).
4. The listener hands it to the address module: T1. G1 to G9 pass; G11: the
   bound address is silent (the wake's probes), so it goes on; the reads at
   10.0.2.161 give the LTV strings; the quiet point; the write; ARP, twice,
   `ARP_LAG_MS` and later, equal to the stored MAC: confirmed. Last Action
   "Followed the projector from 10.0.2.160 to 10.0.2.161 (MAC …:53:01)".
5. `power:hint("address", "follow")`: the state stays WAKING, the probe now asks
   10.0.2.161, the projector answers, the wake lands and the input is applied as
   in v1's flow (§4.19); the `ON` record ends `landed`. A job that arrived
   during steps 4 to 5 waited (AF26) and went afterwards. If the `LKUP` had not
   come (AFH1 may show it does not after an IP change without a link event; a
   stale remote IP, FW23), T2's searches at 30 s and 100 s would have found it.

### 7.7 What Composer shows afterwards

`Projector Address` and (after a refresh, K3) Connections ▸ Network show the
new address; `Last Action` the move with both addresses and the MAC's last
two octets; `Status` the power state at the new address; Network Tools the
binding online after the first answer. `Attention` shows nothing for a
successful follow: it is handled, and `identity.moved` no longer feeds it
(AF16). It shows `moved` while a candidate is held back, `flapping` while the
guard stands, `follow_failed` after an undo. There is no event of its own
(AF15). The Documentation tab says the reservation advice in section 12.9.

---

## 8. Several devices and the one UDP 4352 port

### 8.1 The decision, and what was rejected

A controller has one UDP 4352 (F5), and the search reply is sent to **port
4352 of the sender's address**, whatever the source port (FW `08` R2.4). So:

| Option | Verdict | Why |
| --- | --- | --- |
| A dynamic UDP connection (`CreateNetworkConnection`, `NetConnect`, `SendToNetwork`) per device for the search | rejected | its replies come back only on its own source port; to receive the projector's reply it would have to send from 4352 (`MIRROR_UDP_PORT`), the same port a listener holds (research `05` §3.3) |
| A listener in one device, the others polling (v1's rule) | the **fallback** | the second device never follows or discovers; fine for one projector, wrong for two |
| **A hub: the first device to bind forwards every datagram to the others over `C4:SendToDevice`; sibling lookups are asked the same way** | **chosen** | all documented (F5, F7, F8); `EC` X4 already proposed it; the lookups AF3 needs travel the same road. The house evidence for `SendToDevice` is between different drivers whose ids came from bindings (F8), so **AFK1 settles it for two devices of one file** |
| Asking Director who holds an address (`GetBindingsByDevice`) | second route only | its return shape for another device's static address is unknown (F7, K8) |

Switch `SHARE_UDP` (ships true only after AFK1 and K8 have passed, §12.4). The
hub is a design choice of the brief, not an answer of the owner's (AQ6).

### 8.2 Roles and election

Every device, at late init, tries `C4:CreateServer(4352, "", true)` (through
the listener, as v1 does). **Success: the device is the hub**: it sends
`AWOL_HUB` to every sibling the lookup returns. **Failure: the device is a
subscriber**: it sends `AWOL_HUB_ASK` to the same list and waits for an
`AWOL_HUB`; it retries at `HUB_RETRY_MS` (2 s, 10 s, 60 s), then every
`LISTEN_RETRY_MS`, and says "held by another driver" if no sibling answers
(MD7). A subscriber sends `AWOL_SUB` to the hub on that answer and every
`SUB_REFRESH_MS` (5 min); the hub forgets a subscriber it has not heard from
for three refreshes.

**The sibling lookup** is `C4:GetDevices({ C4iNames = C4:GetDriverFileName() })`
(F7: the house-verified route, with `roomName` for the texts), and
`C4:GetDevicesByC4iName(C4:GetDriverFileName())` as the fallback. Whether the
returned keys are the protocol-device ids that reach `ExecuteCommand`
(`SendToDevice`) is **ASSUMED until K8 and AFK1 show it**. A nil, empty or
failed answer, or one that lacks this device's own id, is **unknown, never "no
siblings"** (AF3): it is retried at the next election step and adoption waits.
`listener` gains a retry schedule the hub supplies and `l:rebind()` (§12.3),
because v1's `bind` retries only hourly. *(2026-12-04: the lookup names both
file names of the family, and a failed bind no longer waits hourly; see the
amendment at the top of this file, from `projector-driver-design.md` L1 and
L2.)*

**Two hubs.** If K9a shows that a second bind on the taken port also succeeds,
two devices both think they are the hub; the one that receives an `AWOL_HUB`
from a device with a **lower** id gives up the role (`DestroyServer`) and
subscribes (MD10); if that cannot be made to work `SHARE_UDP` is false.

### 8.3 The messages

All are `C4:SendToDevice(id, command, params, false, false)` to the ids the
lookup returns (their key shape is recorded by K8 and AFK1); every parameter
is a string; **empty values are dropped, so an absent parameter means empty**
(F8); `from` is the sender's device id **inside the parameters**, because
`ExecuteCommand` carries no sender. They are routed by `common/dispatch.lua`
to `dispatch.commands` and are not declared in `driver.xml`, so Composer's
programming never lists them. No message is sent before late init or inside
`OnDriverInit`, and **a message that arrives before the receiver's late init
has finished is held and handled when it has** (the Hue lights wrap their
handlers in `after_late_init` for the same reason, F8), so an
`AWOL_HUB_ASK` is not lost to a device that is still starting.

| Command | From → to | Parameters | Meaning |
| --- | --- | --- | --- |
| `AWOL_HUB_ASK` | subscriber → every sibling | `from` | who listens on UDP 4352? |
| `AWOL_HUB` | hub → the asker, or every sibling | `from` | I do |
| `AWOL_SUB` | subscriber → hub | `from` | forward datagrams to me; refreshed |
| `AWOL_DGRAM` | hub → each subscriber | `from`, `cmd`, `value`, `mac`, `ip`, `port` | one accepted datagram item: the real sender's address, port and the item |
| `AWOL_WHO` | any → every sibling | `from` | whom do you control? |
| `AWOL_IAM` | sibling → the asker | `from`, `address`, `mac`, `verdict`, `state` | what I hold: my bound address, the MAC in use, my identity verdict, `armed`, `idle`, `pending` or `stopped` |
| `AWOL_BYE` | any → every sibling | `from` | I am stopping |

Anything in the project that can call `SendToDevice` can send these: they are
Director-internal and carry no secret, the same trust as the dealer's own
programming (section 11).

### 8.4 Forwarding and sibling lookups

- **Forwarding.** The hub parses each datagram with `pjlink.datagram` as v1
  does and, for every item (`LKUP`, `POWR`, `INPT`, `ACKN`), applies its own
  device's filter and sends an `AWOL_DGRAM` to **every** subscriber, at most
  `FORWARD_PER_MIN` (60) a minute (`ACKN` items of a search window excepted,
  up to `LISTED_MAX` a window). Each subscriber then applies **its own**
  acceptance rule (v1's: from its bound address, or carrying its MAC; plus
  this file's: an `LKUP` or `ACKN` as a candidate for an armed device or a
  device whose MAC it carries), through the same code path as a datagram it
  heard itself (`listener:forwarded(item)`, §12.3). The hub is a subscriber of
  itself. Every device therefore sees the replies to any device's search.
- **Lookups.** Adoption needs only the **count** of the project's devices of
  this driver, which comes from the project lookup of §8.2, not from asking
  anyone (AF5). A follow's check of G7 sends `AWOL_WHO` to every sibling and
  waits `WHO_WAIT_MS` (3 s) for the `AWOL_IAM` replies; a sibling whose
  `address` equals the candidate's, or whose `mac` equals its MAC, and whose
  `verdict` is not `mismatch`, **claims** it (AF3). A silent sibling or a failed
  lookup skips the gate with a log line (MD5); the ARP check stands. There is no
  claim race to settle: adoption never runs with two devices (AF5).

### 8.5 Lifecycle and fallbacks

`OnDriverDestroyed` and `OnDriverRemovedFromProject` send `AWOL_BYE` to every
sibling, then destroy the UDP server the object holds. A subscriber that gets
a BYE from its hub tries to bind at once (`l:rebind()`, then `HUB_RETRY_MS`);
the one that succeeds announces itself with `AWOL_HUB`; the rest subscribe again
(MD4). An update or a restart restarts every device of the file together, and
the election runs again as at start. If AFK1 shows that a message is lost, or
that a send from inside `OnDriverDestroyed` does not arrive, the retries still
bring the hub up within the schedule above, and the case becomes MD6 only when
messages are lost in general.

**The fallback (AFK1 fails, or `SHARE_UDP` false):** the first device to bind
listens, every other device polls and its Status says "UDP 4352 is held by
device 1204: this device cannot find or follow addresses by itself". The device
that is the hub still adopts (when it is the project's only device) and
follows; a device that is not the hub can hear neither replies nor datagrams, so
it neither adopts nor follows, and its sibling check is the project lookup and
nothing more.

**What a subscriber is to the rest of the driver.** `l:status()` carries
`bound` (this device holds the socket), `receiving` (bound, or subscribed with
a refresh the hub confirmed), `role` and `hub` (§12.3). Every consumer that
means "this device can hear UDP 4352" reads `receiving`: Find Projector, the
`notifications` and `udp_taken` Attention items, the missed-input count and
`identity.listening`; Control Ports says `via device 1204`. Reading `bound`
there would refuse Find Projector, raise `udp_taken` for a device that is
being forwarded to, and stop identity from searching.

---

## 9. Failure modes

The brief named these. Each is a case of section 4 seen from the failure
side; the row says what the driver does and what it can **not** do.

| # | Failure | What happens | What the driver does | Why and source |
| --- | --- | --- | --- | --- |
| FM1 | **Broadcast filtering between VLANs or segments** | `SendBroadcast` goes to the controller's subnet only and never crosses a router (F6); so does Wake-on-LAN (v1 N3). Its destination port is "generally ignored" by the SDK's own words (F6): whether the datagram lands on 4352 at all is K16. A routed `%2LKUP` (unicast to the controller) may cross if the router allows it (ASSUMED). | Discovery finds nothing outside the controller's segment (DS2, DS10); following works through T1 alone when the projector moves inside its own /24, and the searches T2 to T6 reach only the controller's segment. Attention `other_segment` is v1's. The manual says: on a routed network reserve the projector's address and type it. **F**: a sweep of addresses, a relay, any directed-broadcast guess. | `EP` N3, N8; AF20, AF22. |
| FM2 | **The projector's remote-IP setting reset by a firmware update** (S5) | No more `%2LKUP`: the passive trigger is gone. A reset also switches PJLink off (S1), and then no `%2ACKN` either. | While PJLink is on, following continues through T2 to T5 (searches reach it: FW23); the v1 Attention `notifications` ("Instant updates off: set the projector's PJLink remote IP to 10.0.2.10") stays until a datagram arrives. With PJLink off the projector cannot be found until it is switched on (FW21). | `EP` S4, S5; FW `08` R2.4 (the search socket belongs to the PJLink service). |
| FM3 | **DHCP churn** (short leases, a router that rotates addresses) | A follow after every change. | The caps stop it at 3 an hour and 6 a day; Attention `flapping` names the time and the fix (a reservation); `Use This Address` bypasses the guard. | AF11; MF L31. |
| FM4 | **Two projectors swapping addresses** | Each device's identity check fails at its address; each finds its own MAC at the other's. | MD8: a sibling whose verdict is `mismatch` does not hold its address, so both follow; one device and a stranger LTV: T4 finds the stored MAC at the other address. The caps bound any ping-pong. | AF3, AF11; `EP` A5. |
| FM5 | **A replaced unit** (another MAC) | A search answer carries a MAC that is not the stored one. | Never adopted by a device that has a MAC (FW20); Attention `other_unit`; the dealer types its address and clicks `Use This Projector` (v1). A replaced unit that took the **same** address is v1's A3. | `EP` A3. |
| FM6 | **The Wi-Fi MAC against the Ethernet MAC** | The projector always reports its **wired** MAC in `%2ACKN` and `%2LKUP`, also when it answers from its Wi-Fi address (FW `08` R2.4); ARP shows the interface's MAC; Wake-on-LAN is documented not to work over Wi-Fi. | **O**: a projector whose ARP MAC differs from its reported wired MAC is **offered**, never adopted or followed by itself: the report that would vouch for the pair comes from the address under test, and a forger sends it too (AF7, AF19, DS18, FW25). Automatic only where identity already holds a vouch for exactly that pair from the dealer's own address. The wake MAC is the wired one in every case; Attention `wifi` says that a wake is not confirmed there. A projector answering at both addresses is FW13. | `EP` A6; SDK `SendWOL`. |
| FM7 | **The stock driver still armed** | It holds the PJLink thread (F15): every read at a candidate waits for its greeting, often to the limit. | Reads follow v1's busy rules; adoption and following are slow, never wrong (DS7, FW11, CT8); nothing touches the stock device (AF22); the cutover's step C1 still tells the dealer to type the address, which is faster. | `EC` M1; F15. |
| FM8 | **A DHCP reservation** | The address never changes. | Nothing happens and nothing is searched (FW26); the switch stays On at no cost. The manual changes from "a fixed address: a DHCP reservation" to **recommended, not required**: the driver finds a moved projector, but a reserved address avoids the minutes of searching and a wake that has to wait for it. | `EP` A1 ("the manual recommends a DHCP reservation"); MF's manual does the same. |
| FM9 | **A PJLink password is set** | The greeting is `PJLINK 1 <seed>`; the strings cannot be read without a digest. | Reads at a candidate stop at the greeting (no digest to an unverified host, AF21). A **follow** rests on the datagram's MAC and the two ARP reads, which is allowed; an **adoption** is not (no family check): the candidate is listed `(password set: not checked)` and the adoption is offer-only (DS7). After the write the transport authenticates only **after the ARP confirmation** (AF21), as in v1 (V22) from then on. | v1 V22; F14; `EP` S3. |
| FM10 | **Forged datagrams, ARP, a hostile host on the segment** | Nothing authenticates a search, an answer or a notification (F14). | Section 11. | `EP` §10 rule 12; MF F9. |
| FM11 | **A datagram or reply lost or late** (UDP) | A `%2LKUP` is sent once per network-up; a search reply may not arrive. | The passive path is best effort; the active triggers repeat within their caps (T2 twice a wake, the ladder on its steps); nothing waits on a datagram, and the wake sequence ends by its own deadline. | F6; `EP` N8. |
| FM12 | **A write that does not stick, or a check that cannot be made** | AF10. | The five outcomes of AF10; which one holds is K3 (section 13). | F1, F4. |
| FM13 | **The anchor is wrong** (a typo, a projector never seen) | `last_seen` is absent; the Network page's address is a typo. | The anchor falls back to the bound address; a candidate outside its /24 is an offer; the dealer's typed address is pending anyway (FW5). | AF20. |
| FM14 | **A clock set backwards or forwards** | The caps and the pending marker use `ctx.epoch` in whole seconds. | A `follows` entry in the future counts as inside the window (conservative); a jump forward ages entries early (benign); nothing else depends on the clock. | v1 §4.1 (`ctx.epoch`). |
| FM15 | **A controller software build K3 did not measure** (OS 4.x, another 3.x) | The same documented calls, behaviour not measured here. | Searches, reads and offers work; the automatic writes are off (AF24); Status says so; the Documentation tab says so; `Use This Address` works (the dealer is looking at the page). | AF1, AF24; CT15. |

---

## 10. Control4 guidelines

The project rule (`CLAUDE.md`, "Control4 AV guidelines") asks every feature
contract for the items of [`c4-av-guidelines.md`](c4-av-guidelines.md) that
apply. **One departure is proposed**, and the checks say what it costs:

**Departure AF-D1 (proposed): no `NetConnect` after `SetBindingAddress`.** The
SDK page says "It is recommended that the NetConnect API is called after
SetBindingAddress" without condition. This driver holds no Director
connection on 6001 (V4, route C: its own clients read `GetBindingAddress` at
each exchange; the static connection's port flags are all False), and a
`NetConnect` would open the connection V4 forbids. The cost, if any, is
unmeasured: the Network page after a refresh, `GetDeviceMAC`'s tracking and
the binding's identification. **K3b** measures the first two without
`NetConnect` and **K3g** with a one-shot `NetConnect` and `NetDisconnect` on a
harmless port; if the call matters, every write ends with that pair and V4 is
amended, and the departure is withdrawn.

`AV` A77 is this project's reading of the SDK, not Control4 text (AF23); A59's
"never moves the binding by itself" was this project's research rule, which the
owner's answer of 2026-12-03 replaced, with the guards above. The dealer still
types the address the Control4 way whenever he wants (AF2), and the SDDP route
of A88 does not exist for this projector (the PJLink search stands in, now by
itself).

| Item | How this contract meets it |
| --- | --- |
| A24, A78, A79, A80 | the release-1 frame gains one writable property (AF13) and one persisted key; no connection, capability, event, variable, conditional or command is added or changed (AF15); the ledger spec guards the property |
| A40, A41 | binding 6001 keeps every port flag False and its connection events suppressed; the driver moves the address with `SetBindingAddress`; **no `NetConnect` (departure AF-D1)** |
| A48, A54 | the property is a LIST with a **tooltip** saying what it switches (the XML reference has no `<description>` for a property or an action, F21); `Use This Address` has a `sort_order`; the action's explanation is in the Documentation tab and Last Action |
| A51, A75 | Status and Attention say what is wrong and what to do (section 12.5); `SetBindingStatus(6001)` follows the first answer at the new address |
| A53 | the driver's own `UpdateProperty` of `Projector Address` is never relied on to call `OnPropertyChanged`; the switch's changes come from the dealer only |
| A59, A77 | **the address**: the Network page stays the one place; the dealer's typed address wins; the driver writes only under AF1 to AF14 and AF24; `OnNetworkBindingChanged` is handled and never relied on (§5.2); status moves from "Designed" to "Designed, pending K3, K8, AFK1, K16" |
| A67 | the same words in rows, Attention, Last Action and the manual (section 12.9) |
| A70 | searches, reads, the confirmation and the quiet point are timer-driven and asynchronous; nothing waits in a loop |
| A71 | no variable is added; everything else happens at late init |
| A72 | start-up reads and searches (reads); it writes the **address** of an armed device after the checks of AF5, never a command to the projector; v1's V20 (nothing that changes the projector) holds, and AC6 is extended (AFA4) |
| A73 | `OnDriverDestroyed` cancels the searches and any open sibling lookup, sends `AWOL_BYE`, closes the clients and destroys the UDP server |
| A74 | the record `awol.address` holds what happened, never a desired state |
| A83 | every call used is 3.3.0 or older (`SetBindingAddress` 2.8.0, `GetDevices` 2.10.0, `GetDevicesByC4iName` 1.6.0, `GetDriverFileName` 3.3.0, `SendToDevice` 1.6.0, `CreateServer` 2.10.0, `SendBroadcast` 2.10.0, `GetDeviceMAC` 2.10.0, `SetBindingStatus` 2.10.0, `GetControllerNetworkAddress` 1.6.0, `GetVersionInfo`); nothing from 3.3.1 or 4.x |
| A84 | another AWOL line or another brand is never adopted or followed (DS8) |
| A85, A86 | an update in place keeps the record; `<replaces>` stays unused |
| A88 | SDDP is not applicable; the PJLink search finds the projector by itself |

---

## 11. Security

The new surfaces are two: the driver now **accepts an address from the
network** (a datagram or a search answer), and the devices of the driver **send
each other commands** inside Director. SECURITY.md's threat model gains a
section ("Finding and following the address"), written from this table.

| Threat | What an attacker on the segment can do | What stops or bounds it |
| --- | --- | --- |
| A forged `%2LKUP` or `%2ACKN` carrying the stored MAC (public: it is in every ARP table and every search answer) | try to move the Network page to the attacker's host, which would then receive the driver's control lines | G11 (a working address is never moved); the reads at the candidate carry no digest (AF21); the candidate must be private and in the anchor's /24 (AF20); the **ARP confirmation after the write must show the stored MAC twice, and no report from the address under test can vouch for a different one** (AF7); until then no digest goes to the bound address either; the caps, the rejection list, the undo, the switch. **What is left, honestly:** a host that can make the controller's ARP table show the projector's MAC at the attacker's address (it sets its own interface's MAC to the projector's, or poisons ARP: layer 2 on the segment, which is cheap for a host that is on it) passes every check. This exposure is **larger than a fixed address's**: with a fixed address the attacker has to displace the projector, while the follow lets a spoofed MAC pull the driver without that. It is accepted for the owner's LAN: the lines carry no secret except the optional PJLink digest (sent after the confirmation, so an exposed MD5 challenge answer could be guessed offline) and commands that power or switch the projector; the switch Off removes all of it (MF F9 says the same for its fan). |
| A forged adoption: a host that answers a search as an LTV (its own MAC in `%2ACKN=`, `CLASS2`, `V1.…`, `LTV-3500Pro`, a PJLink server that greets `PJLINK 0`) while the real projector is asleep | become the only eligible candidate and be adopted; a later PJLink password's digest would go to it | nothing on the wire tells an LTV from a host imitating one. Bounds: adoption only for the project's one device (AF5), only on measured software (AF24), the tentative MAC is never vouched for and ARP must equal it (AF12, AF19), Last Action names address and MAC at once, clearing the address stops it, the switch Off removes it. **Accepted residual**, with a line in the manual: power on every projector, or type the address, when more than one exists. |
| A flood of forged datagrams | cost the driver reads and writes | the listener's `HINTS_PER_MIN` and `LKUP_ANY_PER_MIN`, `FORWARD_PER_MIN`, at most 3 candidates a window, `VERIFY_PER_HOUR` windows of one address, the flap guard |
| A forged search answer with many fake projectors | fill the list, cost reads | `LISTED_MAX` (8) listed, one read (`CLSS ?`) rules a stranger out, a candidate in another /24 is never read for adoption |
| The driver as a read probe: it connects to an address the attacker names | make the controller send three standard PJLink queries to a host inside its own /24 | only `CLSS ?`, `SVER ?`, `INF2 ?`, port 4352, after a `PJLINK 0` greeting (any other greeting gets at most `%1CLSS ?`, no digest, #55), within the /24, capped; no write, no key, no command |
| Sibling messages spoofed | another driver in the project sends `AWOL_*` commands | not an attacker on the LAN: Director-internal, the dealer's own project (section 8.3); a message can at worst make a device re-ask or forward a datagram, and every consequence still passes the gates and the confirmation |
| The dealer's list shows other devices' MACs | none | it is the dealer's own network's data on the dealer's own Composer; logs shorten MACs, and a published report replaces them by placeholders (`CLAUDE.md`) |

What SECURITY.md says after this (to be written by the documentation piece):
the driver moves its projector's address only to an address from which the
projector itself announced the stored MAC, only while the old address has
stopped answering, and only after reading three standard identity strings and
seeing the stored MAC in the controller's ARP table twice; the checks identify,
they do not authenticate (the MAC is announced in the clear), and a host on the
segment that can make the ARP table show the projector's MAC can still steer
the driver, which a fixed address would not allow; a device with no address
adopts the one LTV-3500 Pro that answers, which a host imitating one could
also be; the switch `Find And Follow Address` Off removes the whole exposure.

---

## 12. Everything this changes

### 12.1 In `v1-design.md`

Section and row numbers are v1's. The new text is ready to paste where it is
short; where it is long this file is the text. This file claims **no** number of
v1's: the decisions it adds are named AF1 to AF28 and the fold gives them V
numbers (section 12.10).

| Where | Today | After |
| --- | --- | --- |
| §1.3 AC6 | zero state-changing lines from the driver at add, start-up, restart, update, address change, identity change and delete | unchanged for **lines to the projector**: an adoption or a follow writes the **Network page's address**, never a command to the projector, and every read it sends is one the house rule allows (AFA4 below) |
| §1.3, new | — | **AFA1** A device with no address and one eligible projector on the segment, the only device of this driver in the project, ends addressed and identified, with no click and no write while an address is present or pending. **AFA2** After the fake's `address` event, a device ends at the new address with no click: within `CONFIRM_MS` + `SETTLE_MAX_MS` (40 s) of fake time after the fake's `%2LKUP`, and within that plus `SEARCH_WINDOW_MS` without one; every command lands (the wake of FW2 included). **AFA3** An address changed by hand is never overwritten: in every case of FW4 to FW6 and CT10 to CT13 the address on the page after the sequence is the one the dealer set, **including an edit that raised no callback**. **AFA4** No state-changing line of any kind, and no PJLink digest, goes to an address whose identity has not been checked and confirmed, and a read at a candidate is one of `CLSS ?`, `SVER ?`, `INF2 ?` with no digest: the fake's log shows nothing else. **AFA5** A command that arrives between the move and the follow lands (FW29): no Power On Failed or Power Off Failed, no `identity_held` refusal, no state-changing line before the confirmation. **AFA6** A follow raises no Attention item, no Needs Attention event and none of power events 1 to 4, and writes no `awol.seen` (AF27). |
| §1.4 | "No automatic move of the address in v1 (V17; owner question Q2)"; "No sharing of the UDP 4352 listener between two devices of this driver in v1 (V18)" | both removed. Added: "no scan of addresses, no unicast sweep, no adoption among several or among several devices, no address from outside the local network, no overlay address, no automatic write on controller software that was not measured (AF22, AF24, AF1)" |
| §2 V4 | "static connection 6001 exists only so the dealer types the address…; the driver never calls `C4:NetConnect` on it" | adds: "and the driver moves its address with `C4:SetBindingAddress` under `address-follow-design.md`, without `NetConnect`: departure AF-D1, measured by K3b and K3g" |
| §2 V16 | identity learned at the dealer's address | **Identity is the MAC.** Learned (a) at the address the dealer typed, with `C4:GetDeviceMAC(6001)` after an exchange, cross-checked by the projector's own report; or (b) at an **adoption** (AF5, AF19): the MAC the projector reported in `%2ACKN=` (wired, upper case, `08` R2.4), held tentative and settled only when ARP shows the same MAC twice after the write. A typed `MAC Address Override` wins. Checked after every silence **and after every address change** before any state-changing command; a mismatch holds every such command until a click or until the MAC in use answers again. Pending K9, C12, H2, H3 as before. |
| §2 V17 | "One place for the address…; the driver never moves the address in v1" | **One place for the address: the Network page**, a read-only `Projector Address` row mirrors it (and carries AF28's two flags). The driver finds the address of a device that has never held one, when it is the project's only device, and follows the projector when it moves, under `address-follow-design.md` (AF1 to AF28): the dealer's changed address wins; clearing the address is the stop switch; the property `Find And Follow Address` turns it all off; the automatic writes run only on measured controller software. `Find Projector` lists and classifies what answers; `Use This Address` writes the offer. **Pending K3, K8, K16** (a driver's write on a static binding; ARP tracking; whether it sticks). |
| §2 V18 | "…accepted only from the bound address or carrying the stored MAC… No forwarding to a second device in v1." | **UDP 4352 listener, shared**: `C4:CreateServer(4352, "", true)` at late init, **no delimiter**; the first device to bind is the hub and forwards each parsed datagram to the others over `SendToDevice` (§8); a datagram is a hint that triggers a read and, for an armed device or one whose MAC it carries, a **candidate** (`LKUP_ANY_PER_MIN`); a failed bind is reported and tried again (`HUB_RETRY_MS`, then hourly); never fought over. Switches `LISTEN_UDP` and `SHARE_UDP`. **Pending K9, AFK1, G7.** |
| §2 V19 | polling only | adds the searches of §6.1 and §7.1 (caps in §12.4) |
| §2 V20 | start-up is silent | adds: a start may search and read, and an armed device may write its **address** after AF5's checks; it still sends nothing that changes the projector |
| §2, new | — | the decisions AF1 to AF28, which the fold numbers: the address (AF1 to AF14, AF24, AF25), the switch (AF13), the action (AF14), the hub (AF18, §8), the record (§5.1, AF28), the settle primitive and the follow's effect on power (AF26, AF27); settled, pending K3, K8, AFK1, K16, AFH1 |
| §3.5 | rows 1 to 16 | **`Find And Follow Address`, LIST `On` (default) / `Off`, writable, appended after Inputs** (**row 17, fixed by V60**: it was "row 17 if this lands first, the fold gives the numbers"; the ledger compares by name; none of v1's rows moves, section 12.10). `Found Projectors` stays a read-only STRING; its text gains the classes of §6.2. `Projector Address` stays read-only and gains AF28's flags after the address. The writable rows are frozen in name and type, so this property is final once the first device exists. |
| §3.6 | four actions | five, in this order: Test Connection (0), Find Projector (1), **Use This Address (2)**, Use This Projector (3), Use Previous Projector (4). Find Projector's text: "One broadcast `%2SRCH`; for 5 s collects the answers, reads each unclaimed one (`CLSS ?`, `SVER ?`, `INF2 ?`), writes Found Projectors, sets the offer; never writes the address." Use This Address: "Writes the address of the projector the driver found (the offer) after reading it again; refuses another projector's MAC and another device's address." |
| §3.7 to §3.10 | events, variables, conditionals, commands | **unchanged** (AF15) |
| §3.11 | eight keys | adds `awol.address` (§5.1). `awol.identity.how` gains the use of `"ackn"` at an adoption (it was already in the list) |
| §4.5 | routes | unchanged: reads at a **candidate** are not commands for the bound projector and go through `transport:pjlink_at`, not the queue |
| §4.6 transport | — | gains `tr:pjlink_at`, the digest gate and `result.host` (§12.3) |
| §4.7 queue | — | gains `q:quiet()` and the parking of state-changing jobs while `address:settling()` (§12.3) |
| §4.13 identity | `id:locate()`, `info.moved` | `locate` goes (the address module owns the searches); `moved` no longer feeds Attention; gains `arp_now`, `adopt` (tentative), `settle_adopted`, `drop_adopted`, `vouched`, `on_candidate`, and parks `check` while `address:settling()` (§12.3) |
| §4.14 listener | accepts from the bound address or carrying the MAC | also hands candidates to the address module, forwards through the hub, accepts forwarded items, enforces the search caps in `search(owner)`, reports `receiving`, `role` and `hub`, and may rebind (§12.3) |
| §4.17 actions | four | five (`ac:use_this_address`); Find Projector classifies |
| §4.18 driver | `OnNetworkBindingChanged` clears and hints | calls `address:edited()`; v1's handler body runs only for a dealer edit or a clear, after `EDIT_SETTLE_MS`; the property handler; `AWOL_*` commands into the hub; BYE first at teardown; build order with late binding (§12.3) |
| §4, new | — | **§4.20 `projector/address.lua` and `address_follow.lua`, §4.21 `projector/finder.lua`, §4.22 `projector/hub.lua`**, and `projector/texts_address.lua` (§12.3) |
| §5.6 | UDP 4352 in and out | adds: a search at the cadence of §6.1 and §7.1; an `LKUP` from another address is a candidate when it carries the MAC in use (or the device is armed) |
| §6.4 | constants | the table of §12.4 |
| §7.1 `EP` A1, A5, S4 | A1: "F: moving the address (v1, V17, Q2)"; A5: "the second polls"; S4 | A1: **A** follow (section 7); A5: the hub (section 8); S4: unchanged, with FM2 |
| §7.2 `EC` L1, L9, L10, N3 to N5, N12, X3, X4 | L1: "F: choosing a projector"; N12 "F in v1"; X4 "the second polls" | L1: **A** adoption under AF5 (still "F: choosing a projector" by any other means); L9, L10, X3, X4: section 8; N3, N4: §5.2 and §7.5 (confirmation before queued commands go); N5: stopped (AF4); N12: **A** under section 7 |
| §7.3 `EP` Q1 | "offer it only in v1" | **answered by the owner: follow it, guarded** (this file) |
| §8 A59, A77 | "Designed" | "Designed, pending K3, K8, AFK1, K16"; texts of the two rows rewritten as section 10; A77 marked as this project's reading; one departure (AF-D1) |
| §9.2 C1 | "Our device added and addressed on the Network page" | "added; the driver finds the address by itself when it is the project's only device and the stock device is not holding the PJLink port; with the stock device armed, or several devices, the dealer types it (faster)" |
| §10.1 to §10.4 | texts | the additions of §12.5 |
| §11.1 | what the fake runtime gains | the additions of §12.7 |
| §11.3 | specs | the additions of §12.6 |
| §11.5 | checks H21 to H25, K13 to K16 | adds AFK1, AFH1, AFC1; strengthens K3, K8, K9; K16 becomes a hard dependency of §6 and §7 (section 13) |
| §12 | agents A to K | adds the pieces of section 14 |
| §13 | Q2 "Follow a new address by itself?" | **Answered 2026-12-03: yes** |

### 12.2 The release-1 frame

| Item | Change | Final? |
| --- | --- | --- |
| Properties | **`Find And Follow Address`** (LIST `On`, `Off`; default `On`, an empty value reads On; writable), appended after Inputs; **together with the writable delays of `power-timing-design.md`** (`Power On Delay (s)` and `Input Switch Delay (s)`, its PT2 and PT7: PT2 follows his reply 3, PT7 his reply 9) and its read-only timing row, in the order of section 12.10; read-only rows may change: `Projector Address` gains AF28's flags, `Found Projectors`' text gains the classes | the writable rows' names and types final |
| Actions | `Use This Address` added | free to change later |
| Events, variables, conditionals, commands | none | final as v1 |
| Connections | none (no second binding for ARP checks: AF25) | final as v1 |
| Capabilities | none | final as v1 |
| Persisted keys | `awol.address` | the schema version key rules of `EC` T4, T5 apply |
| Proxy, file name, `jit`, icon | none | as v1 |

> **Order and two cells fixed 2026-12-03 (`v1-design.md` V60, V55, V53, V59).**
> The property order above ("in the order of section 12.10", and "row 17 if this
> lands first" in section 12.1) is now V60's, and is the only order: the
> properties are appended after Inputs (row 16) and before the DEV-ONLY Dev
> Server row as **17 `Find And Follow Address`, 18 `Power On Delay (s)`, 19
> `Input Switch Delay (s)`, 20 `Power-On Timing`**; none of v1's rows moves; the
> writable rows are frozen in name, type and range at the first install. Two
> cells are read with the decision set: **"icon: none"** is this feature's own,
> since the icon pair is declared in the first build of the real driver that
> creates a device anywhere (V55, `icons-design.md`), which the single frame
> commit of V59 carries; and **"Capabilities: none"** is this feature's own,
> since the audio frame's output 4001 is V53's.

### 12.3 Interfaces

New modules follow v1 §4.1's rules (Lua 5.1, tabs, `M.new(ctx)`, `:stop()`,
generation checks, calls into other objects under `pcall`, a MAC only as its
last two octets in logs). Each aims under 500 lines; **where an existing module
is already over, the work is ordered so that its seam is cut first** (section
14, piece 0), not grown.

```lua
-- projector/address.lua (§4.20): the record, the dealer's edits, the reconcile, the gates, the caps, the offer
local ad = address.new(ctx)
-- ctx: log, now, epoch, timer, config, store,
--      get = fn() -> host | nil          C4:GetBindingAddress(6001)
--      identity, finder, follower, queue, power, hub, transport, listener   the objects of the same names, LATE-BOUND:
--                                        fn() -> object (the build order has cycles; power and identity need address)
--      switch = fn() -> bool             the property Find And Follow Address (an empty property reads On)
--      measured = fn() -> bool           C4:GetVersionInfo().version is in MEASURED_OS (AF24)
--      controller = fn() -> host | nil   C4:GetControllerNetworkAddress()
--      devices = fn() -> table | nil     C4:GetDevices({ C4iNames = C4:GetDriverFileName() }); nil = unknown
--      row = fn(text)                    the Projector Address row (AF28)
--      on_edit = fn(kind)                "edit" | "cleared": after EDIT_SETTLE_MS, the driver runs v1's handler body
--      on_change = fn(info)              the surface: rows, Attention, Last Action
ad:start(dit)                -- late init: reconcile (§5.3), arm or stand off
ad:edited()                  -- OnNetworkBindingChanged: schedules sync() after EDIT_SETTLE_MS; does nothing else
ad:sync()                    -- compare the binding with `known` (§5.2); also at every gate evaluation and every SYNC_MS
ad:switched()                -- the property changed
ad:candidate(c)              -- T1: { address, mac, source }, from identity:report and the listener
ad:wake_started()  ad:wake_ended()    -- T2: the module owns the two timers (30 s, 100 s); called from power_seq
ad:outage(kind)              -- T3 and T5: "outage" | "start", from power_seq at the first silent contact
ad:mismatch()                -- T4, from identity when a mismatch holds
ad:settling() -> bool        -- AF26
ad:when_settled(fn)          -- AF26: fn() once, at the end of the follow or after SETTLE_MAX_MS
ad:verified() -> bool        -- false from the write to the confirmation (AF21)
ad:proven()                  -- a state-changing line was written to the bound address (AF4)
ad:use_this() -> true | false, reason      -- the action; reason is a key of texts.REASONS
ad:info() -> { state, ever, pending, offer = { address, mac, why } | nil, wrote, adopted, last_seen, searching,
               follows_left, follows_hour, follows_day, flapping_until, confirming }
ad:stop()                    -- cancels searches, reads, the lookup and the confirmation
-- Persists awol.address. Never: writes while pending, stopped, switched Off or on a hostname; writes to an address a
-- sibling holds; uses an address the page does not show; sends anything to the projector.
```

```lua
-- projector/address_follow.lua: the candidate pipeline (reads, write_binding, confirmation, undo)
local fl = follower.new(ctx)    -- ctx: log, now, timer, config, set = fn(host) (C4:SetBindingAddress(6001, host)),
                                --      address, identity, transport, power, queue (late-bound)
fl:run(candidate, how, done)    -- the gates have passed: the reads of §7.4, write_binding, the confirmation of §7.5; done(ok, why)
fl:write(value, why)            -- write_binding (§5.4): the ONLY caller of C4:SetBindingAddress
fl:confirming() -> bool
fl:stop()
```

```lua
-- projector/finder.lua (§4.21): searches, the heard list, the reads, the classes, the decision
local fd = finder.new(ctx)
-- ctx: log, now, timer, config, listener, transport (pjlink_at), hub (lookups),
--      anchor = fn() -> host | nil, mac = fn() -> mac | nil, override = fn() -> mac | nil
fd:window(done)              -- one search window (§6.2): the broadcast, 5 s of replies, then done(list)
fd:heard(item)               -- a datagram item: { cmd, mac, ip, port, at }
fd:classify(candidate, done) -- the reads of §6.2 step 3; done(class, strings)
fd:decide(list) -> "adopt", candidate | "offer", candidate | "offers", list | "none", why     -- §6.3
fd:list() -> { { address, mac, class, model, claimed_by }, ... }       -- Found Projectors' data
fd:stop()
```

```lua
-- projector/hub.lua (§4.22): the UDP 4352 hub and the messages between devices (§8)
local hb = hub.new(ctx)
-- ctx: log, timer, config, send = fn(id, command, params), siblings = fn() -> { id, ... } | nil, my_id = fn() -> id,
--      listener, mine = fn() -> { address, mac, verdict, state }, on_dgram = fn(item, ip, port), on_bye = fn(id)
hb:start()                   -- after listener:start(): hub or subscriber (§8.2)
hb:role() -> "hub" | "subscriber" | "none", hub_id
hb:command(name, params)     -- from dispatch.commands, held until late init is done: AWOL_HUB_ASK, AWOL_HUB, AWOL_SUB,
                             --   AWOL_DGRAM, AWOL_WHO, AWOL_IAM, AWOL_BYE
hb:forward(item, ip, port)   -- the hub: to every subscriber, capped (§8.4)
hb:who(done)                 -- the sibling round for G7: done({ iam, ... }, complete)
hb:bye()   hb:stop()
```

Changes to existing modules:

| Module | Change |
| --- | --- |
| `transport.lua` (seam first: `health.lua`, v1 §4.1) | **`tr:pjlink_at(host, line, opts, done)`**: one exchange at a host that is not the bound address; it **never authenticates** (a `PJLINK 1` greeting ends it `auth_required` with nothing of the caller's written; since 2026-12-05, #55, the connection carries the harmless `%1CLSS ?` with no digest, which a password-protected host answers `PJLINK ERRA` before it closes; a connection given up before its greeting, G1, carries the same `%1CLSS ?` before or without a greeting, at any host), never touches `health`, never uses the bound address's in-flight slot; at most one exchange per host at a time and the busy rest rules of §6.2 per host (a small table, cleared after `VERIFY_MS`); same deadlines and evidence mapping as `tr:pjlink`. **`ctx.verified = fn() -> bool`**: a `PJLINK 1` greeting at the bound address is answered with a digest only when it returns true; otherwise the exchange ends `unverified`, nothing of the caller's written (only the harmless `%1CLSS ?`, no digest, #55), no health note (AF21). `_deliver` adds `host = req.host` to the result it hands on. |
| `queue.lua` (seam first: `queue_route.lua`) | `q:quiet() -> bool` (no exchange of the driver's own in flight to the bound address); `ctx.settling`: a state-changing job that is submitted, or reaches the front, while it returns true is **parked** under its own deadline and released when it turns false or after `SETTLE_MAX_MS`, then follows the normal path (a held identity still refuses); `ctx.proven` is called when a state-changing exchange is written. |
| `identity.lua` | `id:arp_now()` (a pure read of `GetDeviceMAC(6001)`, no verdict); `id:adopt(mac)` (a **tentative** MAC, in memory, `how = "ackn"`, never vouched for: `check` against it is strict); `id:settle_adopted()` (persists it, history as `learn`); `id:drop_adopted(mac)` (forgets an adopted MAC, history kept, so `Use Previous Projector` still works); `id:vouched(mac, arp) -> bool` (a pair recorded earlier at the bound address); `id:check` **parks while `ctx.settling()`** and runs when it ends, so a forged host's report cannot be vouched for meanwhile; `id:report(ip, mac)` also calls `ctx.on_candidate(ip, mac, "ackn")` for a report of the MAC in use from another address; `id:locate()` is removed; `info.moved` stays as evidence but **no longer feeds Attention** (AF16). Seam if it passes 500 lines: its Searches and Clicks sections to `identity_clicks.lua`. |
| `listener.lua` | ctx gains `armed = fn() -> bool`, `on_candidate = fn(item)`, `forward = fn(item, ip, port)`, `subscribed = fn() -> bool`, `retry_ms = fn(attempt) -> ms` (the hub's schedule; default `LISTEN_RETRY_MS`); `l:forwarded(item, ip, port)` runs the same acceptance as a datagram heard directly; an `LKUP` or `ACKN` from an unknown address is a candidate when the device is armed or the MAC is the one in use (`LKUP_ANY_PER_MIN`); **`l:search(owner)` is the one place that enforces the 60 s gap and the hourly cap** for every non-click caller (identity, finder, address) and refuses with `gap` or `hour`; `l:rebind()` tries to bind now; **`l:status()` carries `bound` (this device holds the socket), `receiving` (bound, or subscribed with a refresh the hub confirmed), `role` and `hub`**; `search` works while `receiving`. |
| `power.lua`, `power_seq.lua` (seam first: `power_evidence.lua`, the `note` and `contact_*` functions) | `hint("address", "follow")` keeps every state (AF27); `address:outage(kind)` at the first silent contact; `silence_confirmed` and Off's failed fresh read run through `address:when_settled`; `address:wake_started()` and `wake_ended()` replace `identity:locate()` at the end of the wake window; `S:note` drops a result whose `host` is not the bound address and every result read at the bound address while `address:verified()` is false; `power:probe_now()` (G11's read); `address:proven()` when a Wake-on-LAN burst starts; the four `identity_held` sites are unchanged (`held()` is unchanged). |
| `actions.lua` (seam: `actions_address.lua` takes Find Projector, `use_this_address` and `ackn`) | `ac:use_this_address()`; Find Projector's window is the finder's and sets the offer; both write only rows and records; `Use This Projector` calls `address:proven()` (AF4). |
| `texts.lua` (seam first: `texts_records.lua`), `texts_reasons.lua`, new `texts_address.lua` | the texts of §12.5 live in `texts_address.lua`; reason keys `nothing_to_use`, `offer_stale`, `other_mac`, `claimed`, `address_switched_off`, `build_not_measured`, `write_refused`; **`FIELDS` gains `was`, `why`, `n`, `time` and `typed`**, and a template placeholder with no field renders `?` instead of raising (the Attention row refresh must never fail); `texts.found` takes the classes. |
| `surface.lua`, `store.lua`, `rows.lua` (seam first; **ownership superseded by `v1-design.md` §12.2: `surface.lua`, `store.lua` and `rows.lua` are P11's from wave 1; the coordinator does only the wave-0 pure move of `rows.lua` out of `driver.lua`, V61, V62**) | **`surface:address_outcome(record)`** writes Last Action and one log line and keeps its **own** ring of `ADDRESS_HISTORY_MAX` records; address records are **not** command outcomes: they never count in the tally of AC10 or the 50-record history, and fire no event (**superseded for one row: the `Use This Address` row of §12.5 is not an address record but an action's own counted record, `v1-design.md` §1.2 and §10.6, and does not go through `address_outcome`**); `Found Projectors` writes; the Attention items come from `address:info()` (**they are computed in `rows.lua`, as are the address Status words and the Control Ports text from `listener:status()` and `hub:role()`; `surface.lua` only receives them, so the writer is whoever `v1-design.md` §12.2 names for `rows.lua`: P11 from wave 1, after the coordinator's wave-0 pure move, by V61 and V62**); `awol.address` is a store key (validated shape, unknown fields kept). |
| `driver.lua`, `driver.xml`, `config.lua` | the coordinator's: build order `store, tcp_tx, transport, queue, identity, wol, inputs, picture, keys, listener, finder, follower, hub, address, power, proxy, actions` (**order superseded by `v1-design.md` V62, which builds `picture` with `avmt` and adds `volume` after `keys`; the rest of V62's order is this one**), with `address` reached by the others through late-bound closures (`function() return O.address end`, the pattern `listening` already uses); `OnNetworkBindingChanged` calls `address:edited()` and **nothing else**: v1's body (clear the queue, UNKNOWN, `power:hint("address")`, the 4660 close) becomes `on_address_edit(kind)`, which `address` calls after the settle for a dealer edit or a clear; the property handler `dispatch.properties["Find_And_Follow_Address"]`; `dispatch.commands` entries for the seven `AWOL_*` names, **at load** (wave 2: `hub.hold` keeps a message that arrives before this device's hub object exists and `hub:start()` handles it first; `hub.clear()` runs on the destroy paths only; `on_bye` is not wired, nothing consumes it; `on_ackn` feeds the finder through the click's window alone, `actions:ackn`, and every other window reaches the address module through its candidate path); `OnDriverDestroyed` and `OnDriverRemovedFromProject` call `hub:bye()` first; `STOP_ORDER` gains `address`, `follower`, `hub`, `finder`; every consumer of `listener:status().bound` that means "can hear" reads `receiving` (§8.5); the property in `driver.xml` with its **tooltip** (and `Use This Address` with a `sort_order`; no `<description>`, F21). |

### 12.4 Constants (`config.lua`, §6.4)

The modules read this table and never change it (its header says so): **a
runtime "off" is module state**, held by `address.lua` (`ADDRESS_ADOPT` and
`ADDRESS_FOLLOW` can only go false at run time, AF10; a dev build's command
window is the one thing that may set them true, so a dev build can be armed after
`MAC Address Override` is set, section 13.7).

| Name | Default | Settled by |
| --- | --- | --- |
| `ADDRESS_ADOPT`, `ADDRESS_FOLLOW` | **false** until K3b, K3d, K3e and K16 have set the shipped values (the feature is built behind them, section 14) | K3b, K3d, K3e, K16 |
| `MEASURED_OS` | `{}` until K3b ran, then `{ "3.4.3" }` (AF24) | K3b |
| `SHARE_UDP` | false until AFK1 and K8 pass | AFK1, K8 |
| `DISCOVER_LADDER_MS` | 5000, 60000, 120000, 300000, 600000 | `EP` N8 |
| `DISCOVER_REPEAT_MS` | 900000 | `EP` N8 |
| `SEARCH_WINDOW_MS` | 5000 | AFC1, K16 (the LTV answers at once; other brands up to 10 s, F14) |
| `FOLLOW_WAKE_SEARCH_MS` | 30000, 100000 | H7 (the boot time), AFH1 |
| `FOLLOW_SEARCH_GAP_MS`, `SEARCHES_PER_HOUR` | 60000, 12 | `EP` N8 |
| `SETTLE_MAX_MS` | 30000 | AFK1 timing |
| `VERIFY_MS` | 120000 | H4 (the stock driver's 30 s holds) |
| `VERIFY_RETRY_MS` | 10000, 30000, 90000 | MF F3 |
| `VERIFY_PER_HOUR`, `CANDIDATES_MAX`, `LISTED_MAX` | 6 (windows), 3, 8 | MF #214 |
| `ARP_LAG_MS` | 1000 (1.5 times the lag K3b measures; at most 4000, else outcome (d) of AF10) | K3b |
| `CONFIRM_MS`, `CONFIRM_READS_MS` | 10000; 0, 1000, 3000, 6000 after `ARP_LAG_MS` | K3b |
| `WRITE_READBACK_MS` | 2000 (K3b measures how long a written value takes to read back) | K3b |
| `REJECT_MS` | 600000 | — |
| `FOLLOW_MAX_PER_HOUR`, `FOLLOW_MAX_PER_DAY` | 3, 6 | MF L31; `EP` A1 |
| `EDIT_SETTLE_MS`, `QUIET_MAX_MS`, `SYNC_MS` | 2000, 10000, 30000 | K3a |
| `REVERT_MS` | **0** (the rule off); at most 30000 if K3e shows a revert in a short window | K3e |
| `WRITE_SURVIVES` | **true** (a reverted address is the dealer's) until K3c or K3r shows the write does not survive an update or a restart | K3c, K3r |
| `OFFER_MS`, `CANDIDATE_KEEP_MS` | 600000, 120000 | — |
| `SUBNET_PREFIX` | 24 | F9 |
| `ADOPT_MODELS` | `LTV-3500Pro` | owner question AQ1; the unit's `INF2 ?` |
| `LKUP_ANY_PER_MIN`, `FORWARD_PER_MIN` | 6, 60 | `EP` §10 rule 12; K9, AFK1 |
| `WHO_WAIT_MS`, `SUB_REFRESH_MS`, `HUB_RETRY_MS` | 3000, 300000, 2000, 10000, 60000 | AFK1, K9 |
| `ADDRESS_HISTORY_MAX` | 10 | — |

`SRCH_MIN_GAP_MS` keeps its v1 meaning for the identity check's own search (a
stricter gap than `FOLLOW_SEARCH_GAP_MS`, enforced in `identity` on top of
`listener:search(owner)`'s).

### 12.5 Texts (§10)

The new texts live in `texts_address.lua`. Every `{placeholder}` has a field in
`FIELDS` (`was`, `why`, `n`, `time`, `typed` are new) and the texts spec walks
every template to prove it.

**Status** (v1 §10.1, the first row that applies; these replace the single
`no address` row and add the others):

| When | Text |
| --- | --- |
| no address, armed, nothing found yet | `No address yet: looking for the projector on the network` |
| armed, the last search found none | `No address yet: no projector answered at 21:02 (it answers only while on, with PJLink switched on); searching again at 21:17` |
| armed, a candidate could not be checked | `No address yet: a projector answered at 10.0.2.160 but could not be checked (PJLink busy); trying again at 21:05` |
| armed, a candidate checked too often | `No address yet: a projector at 10.0.2.160 was checked too often this hour; next try at 22:05` |
| armed, a candidate asks for a password | `No address yet: a projector at 10.0.2.162 asks for a PJLink password and was not checked: type the address of this device's projector` |
| armed, several eligible | `No address: 2 projectors answered; type the address of this one (see Found Projectors)` |
| armed, the only one found is claimed | `No address: the only projector found is controlled by device 1204 (Example Room)` |
| armed, one eligible, not adopted by itself | `No address: a projector answered at 10.0.2.160 (LTV-3500Pro) but this driver does not pick it by itself ({why}); click Use This Address, or type the address`; `{why}` is `other devices of this driver exist`, `automatic address finding is off on this controller software (4.0.1) until it has been checked here`, or `another projector asked for a password` |
| armed, the one found is not eligible | `No address: a projector answered at 10.0.2.162 but is not an LTV-3500 Pro (LTV-2500); type its address to use it` · `…is outside this controller's network; type its address under Connections ▸ Network` |
| armed, nothing can be heard | `No address: type the projector's address under Connections ▸ Network (searching needs UDP 4352, which another driver holds)` |
| stopped, or the switch Off, no address | `No address: identify the projector under Connections ▸ Network` |
| a follow under way | `Moving to 10.0.2.161: checking that it is the same projector` |
| not answering, address changed and pending | v1's `Not answering as a projector at 10.0.2.160 since 14:02` followed by ` (the address was changed at 21:02; not moved automatically)` |

**Last Action** (§10.2, new records of `cmd = "address"`, `from = "driver"`,
written by `surface:address_outcome`: they are not command outcomes, AC1 and
AC10 do not count them and they fire no event). **Superseded in part,
2026-12-03 (`v1-design.md` §1.2, §10.6):** this holds for the first five rows
only. The **Use This Address** row (the last) is not an address record: v1 makes
it the record of an **action**, `cmd = "action"`, which AC1 and AC10 **count**
like every other action's, written by the action's own path and not by
`surface:address_outcome`, in the 50-record history and not in the address
ring. Its texts stand as written here (v1 §10.6 repeats them).

| Record | Text |
| --- | --- |
| adopted | `21:02 Found the projector at 10.0.2.160 (MAC …:53:01; it was the only one that answered) and set the address` |
| followed | `21:02 Followed the projector from 10.0.2.160 to 10.0.2.161 (MAC …:53:01)` |
| undone | `21:02 Not followed to 10.0.2.161: the controller's ARP table does not show the projector there; the address is 10.0.2.160 again` |
| dealer's edit | `21:02 Address changed to 10.0.2.162 (not moved automatically until the projector answers there)` |
| adopted MAC forgotten | `21:02 Address changed to 10.0.2.161: the projector found earlier (MAC …:53:01) had not been used yet, so it was forgotten` |
| Use This Address (**superseded: an action's counted record, v1 §1.2, §10.6**) | `21:02 Use This Address: now 10.0.2.161 (was 10.0.2.160)` · `21:02 Use This Address: not done (nothing to use: run Find Projector)` · `…(the projector found is another unit: type its address and use Use This Projector)` · `…(device 1204 uses that address)` · `…(that answer is older than 10 min: run Find Projector again)` · `…(the address could not be written on this controller)` |

**Attention** (§10.3; `moved` is rewritten, six items are new or changed):

| Item | Text | Clears when |
| --- | --- | --- |
| `moved` | `The projector announced itself at {address}, not at {was}: {why}. Click Use This Address, or type it in Connections ▸ Network (and reserve it in the router)`; `{why}` is one of `Find And Follow Address is Off`, `automatic following is off on this controller software`, `the address was changed to {typed} at {time}`, `it is outside this network's /24`, `it has moved {n} times in an hour` | the address changes, or the projector answers at the bound address again |
| `several_found` | `{n} projectors answered the search: type the address of this device's under Connections ▸ Network, or its wired MAC in MAC Address Override` | an address is set, or one answer remains |
| `flapping` | `The projector moved {n} times in an hour: not following until {time}. Reserve an address for it in the router, or click Use This Address` | the guard clears, or a click |
| `follow_failed` | `{address} answered as a projector but the controller's ARP table does not show it there (MAC {seen}): not followed` | `REJECT_MS` passes, or the address changes |
| `other_unit` | `Another LTV answers at {address} (MAC {seen}, not {stored}): if it replaces this projector, type its address and click Use This Projector` | it stops answering, or the MAC in use changes |
| `wifi_offer` | `A projector answers at {address} from a different network interface (MAC {seen}); Wake-on-LAN is not confirmed there. If it is this projector, click Use This Address` | it stops answering, or the address changes |
| `udp_taken` (changed) | `Instant updates and automatic address finding are off: another driver holds UDP 4352 on this controller` | the bind succeeds, or the device is receiving through the hub |

**Found Projectors** (§10.4): `10.0.2.160 00:00:5e:00:53:01 (this projector) ·
10.0.2.162 00:00:5e:00:53:02 (LTV-3500Pro, not used) · 10.0.2.161 … (used by
device 1204, a third unit in this example) · 10.0.2.170 … (not an AWOL LTV)`, the classes of §6.2; `No
answers in 5 s` as v1. **Control Ports** (§10.4): the UDP part reads
`UDP 4352: listening (hub for 2 devices; last 21:02)`, `UDP 4352: via device
1204 (last 21:02)` or `UDP 4352: held by another driver`.

### 12.6 Specs

| Spec | Cases that matter |
| --- | --- |
| `address_spec.lua` (new) | every row of §5.2 and §5.3 (the unconfirmed-write rows first, first-match), with the fake runtime's K3 switches (write sticks / memory only / ignored / applies late; callback fires, not at all, late, false then true; unaddressed binding takes or not; revert); **an edit that raises no callback**, found by the compare and by the re-read before a write; every driver write (follow, undo, clear, re-apply) updating `known`, each with the callback firing late and not firing; pending set, persisted, mirrored and read back from the row, ended by a confirmation, a click, a clear, and **not** by time, restart or the old address typed back; the gates G1 to G11 each failing alone; the offer for each failing gate; a candidate kept `CANDIDATE_KEEP_MS` across G11's read; the caps and `flapping`; undo of a follow and of an adoption (with the clear working, not working, and the cycle failing); **the restart during an adoption** (`wrote.mac` restored, no ARP entry keeps it unconfirmed, mismatch undoes); `ever` never set by an unconfirmed write; the adopted MAC dropped when another address is typed before a command and kept after one; a hostname; stopped versus armed; an empty `Find And Follow Address` reading On; `MEASURED_OS` and the runtime-off flags; every transition of §5.5 |
| `follower_spec.lua` (new) | the confirmation with the fake's ARP modes `tracks`, `lags`, **`stale`** (keeps answering the old address's MAC: a follow must be undone), `nil`, `device_keyed`; two reads a second apart; no read before `ARP_LAG_MS`; a vouch from the address under test never confirms; an earlier dealer-chosen vouch does; a Wi-Fi pair offered; the write window; `write_binding` closing the 4660 link and an input afterwards landing on the first press; no digest to the bound address before the confirmation, with a password set and a forged follow |
| `finder_spec.lua` (new) | the ladder (60 s gap) and its jitter; one window; the heard list's dedupe and cap; each class of §6.2; the decision of §6.3 (one, two, none, override, one unresolved among several, a password candidate offer-only, two devices offer-only, bare `LTV` offered); reads stop at `CLSS ?` for a stranger; busy retries and the per-hour window cap with its Status; no digest ever; forged and flooded datagrams |
| `hub_spec.lua` (new) | election, subscribe, forward, the forward cap, BYE and rebind, a silent sibling, the sibling round for G7, a swap with `mismatch` verdicts, the fallback with messages lost, **two hubs** (the higher id yields), a message received before late init held and handled after, an enumeration that is nil, empty or lacks this device's id treated as unknown |
| `identity_spec.lua` | `adopt` tentative and strict (ARP equal confirms; different holds as `mismatch`, never learned, never vouched); `settle_adopted`; `drop_adopted`; `check` parked while settling; `arp_now`; `vouched`; `report` from another address calls `on_candidate`; `locate` gone; `info.moved` not feeding Attention |
| `listener_spec.lua` | candidates for an armed device; `LKUP_ANY_PER_MIN`; `forwarded`; **a subscriber: `receiving` true, `bound` false, Find Projector works, no `udp_taken`, identity can search, Control Ports names the hub**; `retry_ms` and `rebind`; `search(owner)` refusing `gap` and `hour`, a click exempt from the gap |
| `transport_spec.lua` | `pjlink_at`: no digest, no health change, one at a time per host, busy rests per host, `auth_required` for `PJLINK 1`; the digest gate (`unverified`, nothing of the caller's written: only the harmless `%1CLSS ?`, no digest); `result.host` |
| `queue_spec.lua` | `quiet`; a state-changing job parked while settling and released, never refused, never `identity_held`; its own deadline |
| `power_spec.lua` | the wake sequence keeps its intent across a follow (FW16); `hint("address", "follow")` keeps WAKING, BOOTING, ON and SHUTTING_DOWN and sends none of events 1 to 4; a dealer edit still resets to UNKNOWN; `outage` only without a Control4 `OFF`, at the first silent contact; `silence_confirmed` and Off's failed fresh read waiting on `when_settled` (an On, an Off and a running `apply_on` crossing the window, each ending landed, none `identity_held`); a late result from the old address dropped; T2's two timers; FW17 |
| `actions_spec.lua`, `texts_spec.lua`, `surface_spec.lua`, `store_spec.lua`, `ledger_spec.lua` | `Use This Address` in every outcome of §12.5 (its record is an action's and **is** counted, v1 §1.2, §10.6); every new text exactly and every placeholder with a field; the five address records outside the tally and the history; `Found Projectors`; `awol.address` shapes; the new property in the ledger |
| `lifecycle_spec.lua` | CT1 to CT17: add with no address adopts (and with an empty property table); update mid-follow; restart with a reverted write; delete and add again; clear is stop; the changed address wins across a restart; a restore with an empty store reading `ever` and `pending` from the row |
| `complaint_spec.lua` | AC6 and AFA4 extended: adoption and follow send the projector nothing but the three reads; AFA2 with the wake of FW2; AFA5 (a command in the gap lands); AFA6 (a follow raises no Attention item and no event) |
| `tests/e2e/projector_e2e.lua` | a follow over real TCP against the Python fake after its `address` event, and an adoption |
| Python (`tools/tests/test_fakepj_*.py`) | the fake's additions of §12.7 |

### 12.7 What the fakes must gain

| Fake | Addition |
| --- | --- |
| Lua runtime (`fake_c4.lua`) | **Switches on the stick behaviour that exists** (`SetBindingAddress` already sets `GetBindingAddress`, a write into an unaddressed binding and the empty string stick, marked `[assumed]`): `c4.binding_write` = `sticks`, `memory_only` (reverts at `fake.restart`), `ignored` or `late(ms)`; `c4.binding_write_callback` = own writes raise `OnNetworkBindingChanged` never, once, late or false-then-true; `c4.binding_edit_callback` for a dealer's edit (none, one, false-then-true); `c4.binding_write_unaddressed`; `c4.binding_clear_empty`; `c4.composer_revert` (the stale copy puts the old value back after a delay). **ARP by address, not by binding** (today `c4.device_macs` is one static value per binding): `fake.arp(address, mac)`, an entry created by a connect to that address, expiring, and `GetDeviceMAC(binding)` answering the binding's current address, nil without an entry, with `c4.arp_mode` = `tracks`, `lags(ms)`, **`stale`** (keeps answering the old address's MAC) or `device_keyed`, so a spec can fail a follow. **A controller-wide UDP-server table that works with no network transport attached** (today `net.udp[port]` is set only with a transport, so two runtimes can both bind 4352), with a `reuse` switch for K9a's two-binds outcome. **`fake.run(ms)`** advances time and pumps `SendToDevice` together (`c4.advance` does not pump, so `WHO_WAIT_MS`, `HUB_RETRY_MS` and `SUB_REFRESH_MS` need it), an asynchronous-delivery mode (`fake.delay(ms)`) for `SendToDevice` and for `OnNetworkBindingChanged` (today the pump delivers synchronously), a message-loss mode, and a mode that drops empty parameters as Director does (today they are kept). **Enumeration**: `GetDevices` and `GetDevicesByC4iName` exist; add the protocol-keyed `proxies` shape for own and sibling devices, a nil/empty/failed switch, and `c4.os_version` for `GetVersionInfo` |
| Lua fake projector (`fake_projector.lua`) | the `address` event sends the network-up notifications from the **new** address (`%2LKUP`, and `%2POWR=1` only the first time) after `down_s`, with switches `udp.lkup_on_address_change` (default true, ASSUMED: AFH1 decides) and `udp.srch_filtered` (a broadcast search never arrives, FM1); a **network of several projectors** keyed by host with one transport (`fake_projector.network({pj1, pj2})`, `attach` once), so a second unit (10.0.2.162, MAC `…:53:02`) and a swap are possible; **a dual-homed projector** (one MAC, two hosts, a per-host ARP MAC, answering at both, reporting the wired MAC: DS18, FW13, FW25, FM6); profile `other_brand` (a standard Class 2 projector: `CLSS ?` = `2`, an `ACKN` after a **seeded random** 0 to 10 s: `udp.srch_delay_ms` becomes a range); a host that imitates an LTV (DS21); `pj:inject_datagram(from_host, data)` for forged `LKUP`/`ACKN`; reads at a host that is not routed stay `silent` |
| Python fake (`tools/fakepj/`) | `POST /event address` takes `{host, down_s, notify}` and sends the same notifications from the new host; a second projector in one session (the bridge already routes several by host, `FP` §7.6); a dual-homed projector; `other_brand`; the search filter; forged datagrams through the control interface |
| Shared scenarios (`tests/fixtures/projector_scenarios.json`) | `address-change-lkup`, `address-change-silent-old`, `search-two-units`, `search-filtered`, `other-brand-search`, `forged-lkup`, `dual-homed`, `flapping`, `stale-arp`: the Lua and Python fakes must agree on each |

### 12.8 Checks

K3, K8 and K9 are strengthened, **AFK1**, **AFH1** and **AFC1** are new, **K16
becomes a hard dependency** (F6), and the dev-loop check of v1 §11.4 gains an
address move. The steps are in section 13.

### 12.9 Documents

| Document | Change |
| --- | --- |
| `src/awol_ltv3500/www/documentation.html` | section 2's "A fixed address" becomes "recommended, not required"; section 3's steps 2 to 4 say the driver looks for the projector by itself when it is the project's only device and that typing the address is the other way (and the faster one beside an armed stock device or with several devices); "Finding the projector's address" is rewritten around the search, the classes, `Use This Address` and the stop switch; section 3 and the Properties table gain `Find And Follow Address`; the Actions table gains `Use This Address`; Troubleshooting gains the new Attention items; Limits says one UDP listener per controller is shared between the devices, that discovery works on the controller's own /24 only, that the projector is found only while it is on with PJLink switched on, that a projector that moved in standby and was switched on by its remote is found at the next Control4 power-on or `Find Projector` unless its remote IP is the controller (FW30), and that **automatic finding and following run only on controller software that has been checked** (AF24); a line on a house with more than one projector (power on every one, or type the address, DS20, DS21); the cutover (section 9) keeps "type the address" |
| `CHANGELOG.md`, `## Unreleased` | "The driver finds the projector's address by itself when a device is added with no address and it is the project's only device, and follows the projector when its address changes, as long as it can check that it is the same projector; an address changed under Connections ▸ Network is never overwritten, clearing it stops the search, and **Find And Follow Address** turns it all off (#N)." and "Several devices share the one UDP port the projector's notifications use (#N)." `#N` is this feature's own issue, which the coordinator files first (`CLAUDE.md`), not v1's #10 |
| `SECURITY.md` | the section of section 11 |
| `docs/c4-av-guidelines.md` | A59 and A77 rewritten and moved to "Designed, pending K3, K8, AFK1, K16", A77 marked as this project's reading; departure AF-D1 added; the totals follow; A88's note says the search is now automatic |
| `docs/edge-cases-projector.md`, `docs/edge-cases-control4.md` | a pointer at the top of each: EP A1, A8 (clause), Q1 and EC N12, X4 are decided by this file |
| `docs/composer-checklist.md` | steps 4, 6, 7 and 8 gain the automatic address, `Find And Follow Address` and `Use This Address`; new steps for adoption, a follow through the fake, a typed address, clearing, and two devices |
| `docs/release-checklist.md` | "four actions" becomes five; the property row |
| `tools/probes/README.md` | K3, K8 and K9 as section 13; the K3 "Means" paragraph, which says "Find Projector stays manual for good" if the write does not stick, becomes AF10 |
| `docs/status.md`, `docs/README.md` | this file in the index and the open list |

### 12.10 Merged with `power-timing-design.md` and `icons-design.md`

> **Superseded in part, 2026-12-03 (`v1-design.md` V60, V61, V35, V55, V64,
> V67; §12.2).** The fold this section proposed has happened, and the decision
> set settled it differently in three places. **Properties:** V60's order
> (17 `Find And Follow Address`, 18 `Power On Delay (s)`, 19 `Input Switch
> Delay (s)`, 20 `Power-On Timing`), as the bullet below says, with no "row 17
> if this lands first". **Shared files and order:** v1 §12.2 names exactly one
> writer for each file (P1 to P18 and the coordinator); there is no global piece
> 0 barrier, because each writer cuts its own seam as step 0 (V61); there are
> **two** pull requests (V67), not one per feature: PR 1, the frame and the
> icons (V59's wave-0 commit plus P16's icon files), merges first, and PR 2,
> branched from the main that PR 1 leaves, carries the three features (power
> timing, audio, this address feature) together, because the single-writer
> files carry the code of more than one feature and no agent runs git. The
> "Shared files" and "Order" bullets below are the earlier proposal. **Probes:**
> `awol_probe_tv` carries this file's K3, K8 and AFK1 with the audio checks and
> PTK1, and P15 alone writes it; the icon check **K17 is `awol_probe_icons`'s
> alone** (V35, V55, V64), so the "icons' AFK1" named below is not a check of
> `awol_probe_tv`, which, like `awol_probe_projector`, declares no icon pair.
> The numbering collisions of the first drafts are resolved by v1's precedence
> block (each id keeps its prefix; K17 is the icon check).

Four contracts of 2026-12-03 touch the same rows (this file,
`power-timing-design.md`, `av-compliance-review.md`, `icons-design.md`). What this
file does so that one pull request can fold them, as **proposals to the
coordinator** (the siblings are other agents' files):

- **Numbering.** Everything added here is prefixed (the note under "Marks,
  sources and names"); v1's V, AC, H, K and C numbers are given to the four
  contracts once, at the fold. The first draft's V-33 to V-37, AC-11 to AC-14, H-26,
  K-17 and C-15 are gone; K-17 is also the icons contract's Navigator check and
  H-26 and V-33 the other contracts'.
- **Properties.** This file appends `Find And Follow Address` after Inputs.
  `power-timing-design.md` §5.1 already appends its own after Inputs ("row 17 if
  this file lands first"). The order the fold should use, none of v1's rows
  moving: **17 `Find And Follow Address`, 18 `Power On Delay (s)`, 19 `Input
  Switch Delay (s)`, 20 its read-only timing row**, then the DEV-ONLY row. The
  ledger compares by name, so the numbers are the fold's.
- **What an address change does to power.** One rule, AF27: `power:hint("address",
  "follow")` keeps every state and sends none of events 1 to 4; a dealer edit, a
  clear and a click keep v1's behaviour (UNKNOWN, which cancels a held `ON`). The
  sibling's PE8 and §4.2 (the stage recorder and a hold are kept across a follow in
  WAKING or BOOTING) are right once this rule is built; **as built, `address_changed`
  resets BOOTING and ON to UNKNOWN** (F18), so the sibling's statement depends on
  this contract's `follow` argument and not on the code today.
- **Shared files, one writer for all contracts**: `power.lua`, `power_seq.lua`
  and the new `power_evidence.lua`, `surface.lua`, `texts.lua`, `texts_reasons.lua`,
  `store.lua`, the ledger fixture and spec, `driver.lua`, `driver.xml`,
  `documentation.html`, `docs/c4-av-guidelines.md`, `CHANGELOG.md`,
  `tools/hwcheck.py`, `tools/probes/awol_probe_tv/` (one probe driver carrying
  this file's K8 and AFK1 actions, the sibling's PTK1 and PTK2, and the icons'
  AFK1), `docs/status.md`, `docs/README.md`. The coordinator merges the briefs.
- **Order.** (i) piece 0 of section 14, the pure moves that cut v1's four seams
  and the new ones; (ii) `power-timing-design.md`'s readiness and delays;
  (iii) this feature's pieces, behind their switches; (iv) the icons (assets, the
  header lines of `driver.xml`, the ledger).

---

## 13. Checks

The checks this file adds are `AFK1` (Composer), `AFH1` (hardware) and `AFC1`
(conformance); v1's K3, K8 and K9 are strengthened with lettered steps, and
v1's **K16** (the controller's `SendBroadcast` reaching the VM) becomes a hard
dependency of §6 and §7 (F6). Every Composer step is covered by the standing
approval and is written into the brief for the Windows session
(`composer-remote.md`); every probe is a throwaway driver with its own file name
in a scratch room, deleted afterwards, as `tools/probes/README.md` has it.
Nothing here waits more than a minute except **K3r** and the long saves of
**K3e**, which ride with the owner's next controller reboot (K10 is parked there
too) and block nothing: the reconcile of §5.3 is right whichever way it comes
out, and the feature ships off until K3b has run (AF24, §12.4).

### 13.1 K3, strengthened: what a driver's address write does (`awol_probe_net`)

The existing steps (an edit A to B on the Network page; `K3 Set Address`; the
update in place after K9) stay. Added, each one short. The two hosts of K3b are
the VM (A, MAC a) and the Windows VM (B, MAC b), both connected to beforehand so
that both have ARP entries, and a third address C that no host holds:

| # | Question | Steps | Settles |
| --- | --- | --- | --- |
| K3a | what an edit sends, **and whether it always sends one** | WS edits 6001 from A to B and back, then to C, then clears it; the log shows every `OnNetworkBindingChanged` with its time and the `GetBindingAddress` read in it, and the same read 2 s later; for each edit: no callback, one, or false then true | CT11, `EDIT_SETTLE_MS`, AF2 (the compare covers all three) |
| K3b | a driver's write on an **addressed** static binding, **and whether `GetDeviceMAC` tracks it** | `K3 Set Address` A, B, A, B, then C, then A (no `NetConnect`, as the driver); after each write print `GetBindingAddress(6001)` and `GetDeviceMAC(6001)` at 0, 0.5, 1, 2, 3 and 6 s and every callback; WS reads Connections ▸ Network after reselecting the device and after closing and reopening the page. **The tracking condition**: at `ARP_LAG_MS` the read equals the new host's MAC at every A or B write, and is nil after the write to C (a stale answer would show the old host's MAC, or the device's earlier one) | AF7, AF8, AF10, `ARP_LAG_MS`, `WRITE_READBACK_MS`, `CONFIRM_READS_MS`, CT12, CT14, `MEASURED_OS` |
| K3c | survival of an update | the update in place after K9 (existing): the address afterwards, and the late-init lines | AF9, AF10(b), `WRITE_SURVIVES` |
| K3d | a write on an **unaddressed** binding, clearing, **and the cycle** | WS clears 6001; `K3 Set Address` into the empty binding: `GetBindingAddress`, the page, the callbacks; new action `K3 Clear Address` (`SetBindingAddress(6001, "")`): `GetBindingAddress` (nil or empty) and the page; **then the cycle write A, clear, write B, clear, write A**, reading `GetBindingAddress`, `GetDeviceMAC` and the page each time (the Hue project measured that a cleared dynamic id, addressed again, inherits or ignores, F2) | AF12, DS16, `ADDRESS_ADOPT` |
| K3e | Composer's stale copy | after a driver write, WS sets another property of the probe and saves the project; the Network page is opened and closed with Cancel; the address is read after each (File ▸ Save and the page only: no project load). **Added:** a Composer session opened **before** the write saves 1, 5 and 30 minutes later (the longer saves ride with K3r) | AF10(e), CT13, `REVERT_MS` |
| K3f | a **dynamic** binding for an ARP check before the write (AF25) | `CreateNetworkConnection(6900, A)`, then `SetBindingAddress(6900, B)`, `A`, `C`; `GetDeviceMAC(6900)` at 0, 1 and 3 s each time; never cleared; removed at the end (`RemoveDynamicBinding`, #329); parked, blocks nothing | AF25 (a later release) |
| K3g | what the omitted `NetConnect` costs | new action `K3 Set Address + Connect`: the write of K3b followed by a one-shot `NetConnect` and `NetDisconnect` on a harmless port; the page, `GetDeviceMAC` and the callbacks compared with K3b's | AF8, AF-D1 |
| K3r | a Director restart or a boot (parked with K10) | after the owner's next controller reboot: the address, the `DIT_STARTUP` late-init line | AF10(a) against (b) |

| K3 shows | The contract does |
| --- | --- |
| the write reads back, the page shows it after a refresh, **and `GetDeviceMAC` tracks (the read at `ARP_LAG_MS` is the new host's MAC at every write and nil for an address with no host)** | `ADDRESS_FOLLOW` may be true; `ARP_LAG_MS` and `WRITE_READBACK_MS` are set from the measured lag; this controller software goes into `MEASURED_OS` |
| the write reads back but the page does not show it (even after a refresh) | `ADDRESS_FOLLOW` and `ADDRESS_ADOPT` false: AF10(c); a dealer would be misled (AF1) |
| the write has no effect on `GetBindingAddress` | AF10(c) |
| `GetDeviceMAC` answers the old address's MAC for N seconds, then the new one | `ARP_LAG_MS` is 1.5 times N and the first confirming read is taken after it; N above 4 s is the next row |
| `GetDeviceMAC` **never follows the write within `CONFIRM_MS`** (stale on the old address, nil, keyed to the device) | AF10(d): `ADDRESS_FOLLOW` and `ADDRESS_ADOPT` false, since no confirmation could exist (a stale answer would pass a follow without having looked at the new host); K3f names a later route |
| the write reverts at an update or a restart | `WRITE_SURVIVES` false: AF10(b); the reconcile re-applies after re-verification, and only when the stored projector does not answer at the reverted address; otherwise (it survives) `WRITE_SURVIVES` stays true |
| the empty binding takes a write, `""` clears it **and the cycle works** | `ADDRESS_ADOPT` may be true; AF12's adoption undo is the clear |
| the empty binding takes a write, but `""` does not clear **or a write after a clear does nothing or inherits the old connection** | the undo **never clears**: a failed adoption keeps the address and the identity holds on the tentative MAC (AF12); adoption stays allowed; a stopped device is re-addressed by the dealer only |
| the empty binding does not take a write | `ADDRESS_ADOPT` false; following stays (DS16) |
| Composer reverts the address within seconds of a save | `REVERT_MS` is the shortest window that covers it, at most 30 s (AF10(e)); no revert: 0; a stale session's later save that reverts is a dealer edit, and the texts are neutral |
| K3g shows the page or `GetDeviceMAC` need a `NetConnect` | every write ends with the one-shot `NetConnect` and `NetDisconnect`; V4 is amended; departure AF-D1 is withdrawn |
| K3a shows no callback for an A-to-B edit, or one, or false then true | no change: the compare of AF2 and the re-read before a write cover all three |
| v1's **K16** shows the controller's `SendBroadcast("%2SRCH\r", 4352)` does not reach UDP 4352 | the searches (the ladder, T2 to T5) are off; discovery and following rest on the passive `%2LKUP` of T1 alone |

### 13.2 K8, strengthened: can a driver see its siblings (two devices of `awol_probe_tv`)

`awol_probe_tv` has the proxy 5001 and the static 6001 together, as the real
driver will (the net probe is a combo driver with no proxy, which cannot ask
the proxy-versus-protocol question). WS adds two devices of it to a scratch
room and types 6001's address on one (X1), leaves the other empty, then
writes one with the existing `K3 Set Address`. New action `K8 List Devices Of
This Driver` prints, **for both spellings of the file name** (`awol_probe_tv.c4z`
and `awol_probe_tv.c4i`) and for `C4:GetDriverFileName()`: `C4:GetDevices({
C4iNames = <spelling> })` **whole, as the controller returns it** (keys, the
`proxies` sub-table, `roomName`), and `C4:GetDevicesByC4iName(<spelling>)`
whole (ids as keys or as values, protocol or proxy ids); for this protocol
device, its proxy (through `GetBoundConsumerDevices` on 5001), the sibling's
protocol device and the sibling's proxy, and `0`: `C4:GetBindingsByDevice(id)`
and `C4:GetNetworkBindingsByDevice(id)` for each id the lookups returned, whole.
Read: which route and spelling lists both devices; whether the keys are the
ids that reach `ExecuteCommand` (AFK1 sends to each); which id carries `addr`
for 6001; its value for a typed address, an empty one and a driver-written one;
whether the two calls' examples are swapped (F7). A last read-only step prints
the same two calls for the stock device's id (found by `C4:GetDevices` with its
driver file name, as K7), for M1's detection. **Settles** AF3's routes and what
a failed or empty lookup means ("unknown"), the second route, and what MD6's
fallback can still claim. **It is needed for the first route too** (the first
draft said it was not).

### 13.3 K9, strengthened: the port between two devices

K9's steps stay. Added, with a second device of the net probe in the scratch
room: **K9a** while the first holds UDP 4352, the second's `CreateServer`
answer and `PortInUse` (the failure text MD3 relies on), **and whether a second
bind succeeds anyway**, and which of the two a unicast datagram from the VM
reaches (MD10); **K9b** the first releases (`K9 Release UDP 4352`), the second
binds within 2 s: whether `DestroyServer` (whose page calls its argument a "TCP
Port") frees a UDP port at once (MD4's `HUB_RETRY_MS`); **K9c** a datagram from
the VM arrives whole with the sender's address and port, as before. **Settles**
the retry schedule of §8.2 and whether two hubs can happen.

### 13.4 AFK1 (new): messages between two devices of one driver (two devices of `awol_probe_tv`)

New actions `AFK1 Ping Sibling` and `AFK1 Burst`. **AFK1a** `C4:SendToDevice(B,
"AWOL_PING", { from = "<A's id>", a = "x", b = "", c = "10.0.2.160" })`
arrives in B's `ExecuteCommand` with the keys as sent (the empty value is
dropped unless `allowEmpty` is true, F8), and the time it took, **sent to every
id the lookups of K8 return and to each device's proxy ids**, recording which
reach B's `ExecuteCommand` (the answer to which id the hub must use); **AFK1b**
B's reply reaches A; **AFK1c** a send while the receiver is in its late init,
**and the receive side: whether a message that arrives during the receiver's
late init is handled, held or dropped** (the Hue lights wrap their handlers in
`after_late_init`, F8), and a send to a device that was just destroyed (no
error, nothing delivered); **AFK1d** a send from inside A's own
`OnDriverDestroyed` arrives at B (the BYE); **AFK1e** twenty sends in one second
arrive in order and all. Also: whether `ExecuteCommand` gets the command at all
when its name is not declared in the probe's XML (the Hue project's messages are
not, F8). **Settles** AF18, MD6, `SHARE_UDP`, `WHO_WAIT_MS`, `SETTLE_MAX_MS`'s
timing and the receive-side deferral of §8.3.

### 13.5 AFH1 (new, hardware, optional): what the projector sends when its address changes

Needs the owner at the **projector's own network menu** (one of the things
`CLAUDE.md` lets this project ask for) and the room free; the projector stays
on its input. The router's DHCP page is not asked for. It is **optional and out
of the release path**: the driver is correct without it (below). The
projector's PJLink remote IP is pointed at the VM, as in C12, and set back
after. **(1)** The projector on: its network menu is set to a static address
(a new one), then the Ethernet cable is out for 10 s and back (this is H11's
cable pull too, shared only if the owner does H11); the VM records every
datagram from the projector: `%2LKUP` from the new address, how many seconds
after the link came back, and whether `%2POWR=1` follows (it should not, FW).
**(2)** The projector in standby (the remote's key) and its address changed in
the menu meanwhile; a Wake-on-LAN burst from the VM; the datagram at its boot,
and whether a broadcast `%2SRCH` 30 s and 100 s into the boot is answered, from
which address. **(3)** The settings put back (DHCP). **Settles** F12, FW1, FW2,
FW23, FW30, `FOLLOW_WAKE_SEARCH_MS` and the default of the fakes'
`udp.lkup_on_address_change`. Without it the driver is still correct: T1 may
never fire after an IP change without a link event, and T2 to T5's searches
cover the rest.

### 13.6 AFC1 (new, read-only): the projector's answer to a broadcast search on the real segment

`tools/fakepj.py conform` gains one probe after C12 (which covers the unicast
search): from the VM, listening on UDP 4352, one broadcast `%2SRCH` to the
subnet's broadcast address; for 12 s record every `%2ACKN` (source address,
source and destination port, delay, MAC case) and every other datagram. It
changes nothing, and it reaches every PJLink device on the segment, each of
which answers as a read. It tests **the projector's reply to a broadcast sent
from the VM**: it does **not** test the controller's `C4:SendBroadcast` (which
broadcast address it picks, whether the destination port is honoured, which
interface it uses), which is v1's K16 and a hard dependency. **Settles** F11 on
the broadcast path (not only the unicast), `SEARCH_WINDOW_MS`, and how many
other devices answer in a real house.

### 13.7 The dev-loop check (v1 §11.4), extended

With the VM's live fake and a second address on the VM (an alias), a `--dev`
build in a scratch room. **Dev builds ship `ADDRESS_ADOPT` and `ADDRESS_FOLLOW`
false, so a new device never searches on its own**: a fresh device's property
table is empty at its first init and a search starts within seconds, which no
Windows session can beat. The check sets `MAC Address Override` to the fake's MAC
first, then turns the module's flags on through the Lua command window (§12.4);
then: an armed device adopts the fake; the fake's `address` event moves it to
the alias and the device follows; an address changed by hand is not overwritten
when the fake moves again; a cleared address stays empty; two devices share the
port. **The real projector answers a search too**; with the override set it is
never adopted (DS5), the room is free, and the check ends as §11.4 does.

### 13.8 The session

**As placed by `v1-design.md` V65 and §11.5 (2026-12-03):** A2 (the net probe)
gains K3's a to g and K9's a to c, and AFK1 only where it fits; **A3 gains AFK1
with two `awol_probe_tv` devices** and K8, and K3 also on `awol_probe_tv`'s
binding 6001; B3 gains AFC1; a new step **C12b** (AFH1, optional) follows C12
and shares its cable pull with H11 when the owner does both; K3r and K3e's long
saves wait for the reboot. (The first draft of this paragraph put AFK1 with the
two tv devices in A2: superseded.)

---

## 14. Work split

> **Superseded 2026-12-03 by `v1-design.md` §12.2 (V61, V67): read that table,
> not this one.** It keeps the rule of one writer per file, and differs in
> these places. **No global piece 0 barrier**: each writer cuts its own seam as
> step 0 (a pure move, its existing spec unchanged and green), so piece 0 below
> is not a stage that merges before the others start. **`rows.lua` is P11's
> from wave 1**, after the coordinator's wave-0 pure move out of `driver.lua`
> (V61, V62), not piece D's and not the coordinator's, and the address Attention
> items, Status words and Control Ports text are computed there from
> `address:info()`, `listener:status()` and `hub:role()` (§12.3). **`lifecycle_spec.lua`,
> `complaint_spec.lua` and `tests/e2e/projector_e2e.lua` are P18's** (wave 2,
> after the coordinator integrates `driver.lua`), not the coordinator's. The
> pieces map to v1's agents as: A to P5; B to P6; C to P4 (transport, health,
> queue, queue_route) and P2 (power, power_seq, power_evidence, power_hold); D
> to P9 (actions, actions_address), P10 (texts files), P11 (surface, store and
> rows.lua, after the coordinator's wave-0 pure move) and the coordinator (the
> ledger fixture and spec); E to P12 (Lua) and
> P13 (Python, with AFC1 in `conformance.py`, V50); F to P14 (`hwcheck.py`, with
> AFH1) and P15 (the probes); G to P17. The order is v1's: wave 0 (the
> coordinator), wave 1 in one go (P12 writes `fake_c4.lua` first, P6 commits
> `hub.lua` last), wave 2.

One writer per file, no agent runs `git`; the coordinator integrates. Every
brief names this file, `v1-design.md`'s §4.1 conventions, the AV guidelines
and the SDK pages of section 2, and says that others edit the checkout at the
same time. **The files that more than one contract edits have one writer for
all of them** (section 12.10).

| Piece | Files | Reads first |
| --- | --- | --- |
| **0** the seams, first and alone, because it moves code | pure moves with no behaviour change, specs unchanged and green: v1's four (`transport.lua` to `health.lua`, `queue.lua` to `queue_route.lua`, `texts.lua` to `texts_records.lua`, `driver.lua` to `rows.lua`) and this file's two (`power_seq.lua` to `power_evidence.lua`, `actions.lua` to `actions_address.lua`); merged before A to G start | §12.3, v1 §4.1 |
| **A** address and finder | `projector/address.lua`, `address_follow.lua`, `finder.lua`; `tests/spec/address_spec.lua`, `follower_spec.lua`, `finder_spec.lua` | §3 to §7, §12.3, `identity.lua`, `listener.lua` |
| **B** hub, listener, identity | `projector/hub.lua`, `listener.lua`, `identity.lua`; `hub_spec.lua`, `listener_spec.lua`, `identity_spec.lua` | §8, §12.3 |
| **C** transport, queue, power | `transport.lua`, `health.lua`, `queue.lua`, `queue_route.lua`, `power.lua`, `power_seq.lua`, `power_evidence.lua`; their specs | §7.4, §7.5, §12.3, AF26, AF27, v1 §4.6, §4.7 |
| **D** surface | `actions.lua`, `actions_address.lua`, `texts.lua`, `texts_records.lua`, `texts_address.lua`, `texts_reasons.lua`, `surface.lua`, `rows.lua`, `store.lua`; their specs; `tests/fixtures/ledger.lua`, `ledger_spec.lua` | §12.5, §12.2 |
| **E** the fakes | `tests/helpers/fake_c4.lua`, `tests/helpers/fake_projector.lua`, `tools/fakepj/`, `tests/fixtures/projector_scenarios.json`, `tools/tests/test_fakepj_*.py` | §12.7, `fake-projector-design.md` |
| **F** checks | `tools/probes/awol_probe_net/`, `awol_probe_tv/`, `awol_probe_projector/` (K3, K8, K9, AFK1), `tools/probes/README.md`, `tools/hwcheck.py`, `tools/fakepj.py conform` (AFC1, AFH1) | section 13 |
| **G** documents | `documentation.html`, `CHANGELOG.md`, `SECURITY.md`, `docs/c4-av-guidelines.md`, `docs/composer-checklist.md`, `docs/release-checklist.md` | §12.9, §10, §11 |
| Coordinator | `driver.lua`, `driver.xml`, `projector/config.lua`, `tests/spec/lifecycle_spec.lua`, `complaint_spec.lua`, `tests/e2e/projector_e2e.lua`, `docs/v1-design.md` (§12.1), `CLAUDE.md`, `docs/README.md`, `docs/status.md`, this file | — |

Order: piece 0, then `config.lua`, then E (the fakes are what the specs need)
beside A and B and C, then D, then `driver.lua` and `driver.xml`, then the
end-to-end specs. **Before the hardware checks** everything is built behind
`ADDRESS_ADOPT`, `ADDRESS_FOLLOW`, `SHARE_UDP`, `MEASURED_OS` and `REVERT_MS`,
all off or empty; K3, K8, AFK1 and K16 set their values, and a feature the
controller will not allow stays off, never half-built (AF10).

---

## 15. Questions for the owner

Numbered AQ so that they are not taken for the Q1 to Q20 of `v1-design.md` §13.

**Status, 2026-12-03: none of AQ1 to AQ8 has been put to the owner, and none
is answered.** `v1-design.md` V46 and its §13.2 decided all eight without
asking, as safe-side policies that no answer of his contradicts (AQ4 is a note,
not a question; AQ3 became the optional question Q18, which is **open** (not yet asked)); each
row's "until the owner answers" column is what is built meanwhile, and the
owner can still overrule any of them.

| # | Question | Recommendation | Until the owner answers |
| --- | --- | --- | --- |
| AQ1 | Should the driver adopt, by itself, only an LTV-3500 Pro whose product name reads exactly `LTV-3500Pro`, and merely **offer** another LTV model (an LTV-2500 or LTV-3000 Pro, which share the firmware) and a unit whose name reads the bare `LTV` (it cannot be told from another model)? | Yes: adopt the 3500 Pro; offer the rest. The driver controls the family the same way but claims only the 3500 Pro tested (v1 §1.4). | as recommended (`ADOPT_MODELS`) |
| AQ2 | Is clearing the address on a device the permanent "stop" (never searched, never written again until `Find Projector` and `Use This Address`)? | Yes: it is the cutover's way back (v1 §9.3) and the only way to make the driver leave a projector alone without deleting the device. | as recommended |
| AQ3 | AFH1 needs the projector's address to change once, with the room free: the projector's own network menu set to a static address and back to DHCP, with the cable pulled for 10 s (shared with H11 if you do that one)? | Yes, but optional: it is out of the release path, nothing changes on the router, and the driver is correct without it (§13.5). | AFH1 waits |
| AQ4 | When you next reboot the controller from System Manager, whenever that is (**the earlier claim here that the first install's capability change needs one anyway is withdrawn: V64: installing a new driver, probes included, needs no controller reboot, and one is needed only when an installed package's capabilities change**), may K3r and K10 be read right after it, and the long saves of K3e with them? | Yes: a few reads, nothing to switch, and they settle whether a driver's address write survives a restart. | all stay parked; the reconcile covers either answer |
| AQ5 | If K3 shows Control4 will not let a driver write a static binding's address, or `GetDeviceMAC` will not track it (outcomes (c) and (d) of AF10), is it acceptable that 1.0 ships with the search and the offer but **no automatic move** (v1's typed address, plus `Find Projector`, plus a click)? The alternative, the driver using an address Composer does not show, or a follow nothing independent confirms, is rejected (AF1, AF7). | Yes: ship v1's behaviour with discovery's list, and retry the feature when a Control4 release changes the call. | `ADDRESS_ADOPT` and `ADDRESS_FOLLOW` off in that case only |
| AQ6 | The hub that shares UDP 4352 between several devices is a design choice of this contract (the brief's item 4), not something you asked for, and you have one projector. Should it ship in the first release? | Build it behind `SHARE_UDP` and ship it on only after AFK1 passes; a house with one device never exercises it. | `SHARE_UDP` off until AFK1 |
| AQ7 | The automatic address writes run only on controller software that K3 measured (OS 3.4.3 now); on OS 4.x and any other build the driver searches and offers and the click works, until K3 has been run there. Acceptable? | Yes: the Network page cannot be observed from Lua, and a dealer on 4.x still gets the search, the list and one click. | as recommended (`MEASURED_OS`) |
| AQ8 | Adoption is automatic only when this is the **only device of this driver** in the project (with two or more it is offered), because a second projector in standby is invisible to the search. Acceptable? | Yes: a house with one projector (this one) loses nothing, and a house with two types the first address or sets `MAC Address Override`. | as recommended (AF5) |
