# Control4-side edge cases: the AWOL projector driver

> **Research for the v1 contract, 2026-12-02. Read-only desk research:** no
> packet was sent to any device and nothing in the owner's project was
> touched. This note covers what Director, Composer Pro, the project, the
> rooms and the Navigators do around the driver over the life of the system,
> and the move from AWOL's own driver. The projector and network side (the
> unit's standby states, its address, factory reset, firmware, its menu
> switches) is a sibling document written in parallel. Every decision here is
> a proposal; the v1 contract decides.

> **Decided on 2026-12-03.** The owner replied to a numbered list of twenty
> questions (`v1-design.md` section 13.1 gives each reply and matches it by
> number to the contract's questions Q1, Q2, Q4 to Q7, Q9 to Q12 and Q20; Q3,
> the laser at a power-on, got a reply he began with "I don't understand this
> question", which is a reading and not an answer, and which was explained again
> at 06:22 and put again in plain words at 10:41 UTC without a reply; Q8,
> volume, and Q13, picture presets, were not on the numbered list: Q8 was put to
> him in chat at 10:08 UTC with no reply, and Q13 was decided without asking;
> Q14 to Q16 were put to him in chat on 2026-12-03, in part (Q14, and the
> Default Source and CEC question of Q16 (a), at 09:29 and 10:08 UTC; the look
> at which receiver output feeds the projector, Q16 (b), at 10:08), no reply, and
> Q16 (c), Q17, Q18, Q19, the rest of Q16 (a) and (b) (Default Source to HDMI 2,
> told to him as a plan only; the receiver's ARC or eARC naming) and the final
> Q15 look at the committed icon sheet have not been asked). It
> answered two of the questions of section 9 (Q1 by his reply 4, Q2 by his
> replies 10 and 20), and he said yes to finding and following the projector's
> address (reply 11), asked for a way to set a delay by hand on the power-on
> (reply 3; what that delay holds back is v1's Q14, put to him in chat on
> 2026-12-03, no reply), and asked
> for a driver that is "fully AV compliant to C4 best practices" (reply 17).
> Four contracts of that day decide the cases
> they own, and **where this note's proposals differ, the contract wins**: the
> address cases (L1, L8 to L11, N1 to N12, X3, X4, rules 2 and 11) by
> [`address-follow-design.md`](address-follow-design.md); the power-on
> notification, the input sequence and the delays (R1 to R10, "What is safe to
> tell Director") by [`power-timing-design.md`](power-timing-design.md);
> volume, mute and the capability frame by
> [`av-compliance-review.md`](av-compliance-review.md); the icon (F28,
> section 11) by [`icons-design.md`](icons-design.md). Sections 1 to 8 keep
> the research of 2026-12-02 as written, with dated lines where a decision
> changed them; **section 9's questions carry the owner's answers, sections
> 10, 11 and 13 are amended in place, and section 14 carries the decision for
> every case that changed and an index of the cases the contracts added.**

> **Moving from this project's own 1.0 device (2026-12-04).** The cases of
> moving a device of release 1.0 (`awol_projector.c4z`, the `tv` proxy) to the
> projector driver of 2.0 (`awol_ltv3500.c4z`), and of the two packages living
> side by side, are in
> [`research/10-projector-migration-edge-cases.md`](research/10-projector-migration-edge-cases.md)
> (PX1 to PX45); [`projector-driver-design.md`](projector-driver-design.md)
> decides them and wins where they differ from this note.

> **Amended 2026-12-06 by #68, the owner's decision** ([`hdmi-audio-design.md`](hdmi-audio-design.md)). 2.0 beta 5
> removes the three HDMI audio inputs 3000 to 3002 from the house's device in an update in place and lowers
> `audio_consumer_count` from 4 to 1, although F4 says an update only adds connections: the owner's choice,
> recorded as departure D7 in [`c4-av-guidelines.md`](c4-av-guidelines.md), once. F4, the frame paragraph of
> section 11, its item 3 and section 14.5 carry dated notes; section 14.6 decides the cases.

The owner's rule: before anything acts on its own, every lifecycle corner
case gets a decision. **A** = automatic (the driver does it by itself).
**O** = offered (one click: an action, or a property the dealer sets in
Composer). **F** = forbidden without a click (some rows: never). Automation
that makes a later manual fix harder is wrong, and Control4 is the source of
truth.

## Sources and markers

- **KNOWN** claims carry their source:
  - `[API x/_y]`, `[FUND x/_y]`, `[XML x/_y]`, `[PP x/_y]`: Snap One's
    DriverWorks references under `~/c4-tools/reference/`, in this order
    `docs-driverworks-api/source/includes/`,
    `docs-driverworks-fundamentals/source/includes/`,
    `docs-driverworks-xml/source/includes/`,
    `docs-driverworks-proxyprotocol/source/includes/`; the folder and the
    file follow the abbreviation. Paraphrased, never quoted.
  - `[HUE <file> "<section>"]`: **measured in the Hue project** on this
    house's controller (OS 3.4.2, later 3.4.3; Composer Pro 3.4.2), in
    `~/projects/c4-hue-driver/docs/`. `[HUE #557 P9]` is the record of the
    Hue project's house probes P9 to P12 (2026-11-17), in the comments of
    issue #557 of `corytron/c4-hue-driver`.
  - `[MF <file> <row>]`: the Modern Forms project,
    `~/projects/c4-modernforms-driver/docs/`, the precedent for replacing a
    stock driver.
  - `[R00]`, `[R02]`, `[R05]`: this repository's research notes,
    [`research/00-summary.md`](research/00-summary.md),
    [`research/02-existing-drivers-teardown.md`](research/02-existing-drivers-teardown.md),
    [`research/05-control4-side.md`](research/05-control4-side.md).
  - `[COMMON <file>]`: Snap One's helper library
    `~/c4-tools/drivers-common-public/`, read for practice only.
  - `[C4DOC]`: Control4's Composer Pro dealer help (docs.control4.com).
    `[community]`: dealer forum threads, seen only as search summaries
    (c4forums refuses automated reads); weak evidence.
- **UNKNOWN (Kn)**: nothing settles it; check Kn of section 11 does.
- **ASSUMED**: our reading, not confirmed anywhere.

Placeholders, as everywhere in this repository: projector 10.0.2.160,
controller 10.0.2.10, receiver 10.0.2.170, the VM 192.0.2.7, MAC
00:00:5e:00:53:01, "Example Room", device ids 1201 and up.

Words: *our device* runs this driver (`awol_projector.c4z`); *the stock
device* runs AWOL's `AWOL Control 4.c4z`; *WS* is the Windows Composer
session; *a transaction* is one connection to TCP 4352: greeting, one line,
one answer, close.

## 1. The facts everything below rests on

| # | Fact | Source |
| --- | --- | --- |
| F1 | Adding a driver runs OnDriverInit then OnDriverLateInit. A project load (Director start, a project loaded) runs every driver's OnDriverInit, then every driver's OnDriverLateInit, so bindings are complete at late init. An update runs OnDriverDestroyed, then OnDriverInit and OnDriverLateInit. The DIT argument (3.2.0+) is `DIT_ADDING`, `DIT_STARTUP` or `DIT_UPDATING`; OnDriverDestroyed gets `DIT_UPDATING` or `DIT_LOADED`. | [FUND 28_api_specific_info/_3-DRIVERINIANDDESTRUCT.md; API 22_miscellaneous/_25.1-OnDriverLateInit.md] |
| F2 | OnDriverDestroyed runs on a delete, an update and a Director shutdown, and all the driver's timers are killed within it. OnDriverRemovedFromProject runs when the device is deleted (the doc even invites final commands to the device there). | [API 22_miscellaneous/_24-OnDriverDestroyed.md, _26-OnDriverRemovedFromProject.md] |
| F3 | Not before late init: NetConnect, GetBindingAddress, SendToNetwork, SendToProxy, SetTimer, CreateServer, FireEvent, SetVariable. AddVariable belongs in OnDriverInit, or programming on the variable may fail after a Director restart. | [FUND 28_api_specific_info/_2-DRIVERINIT.md] |
| F4 | An update may not add, remove or retype a proxy (project corruption; a new driver file instead); connections may only be added, never removed or redefined; events and commands are never removed and event ids never change; variables are never removed, renamed, retyped or renumbered; properties may be added and removed but not retyped. PUC Lua to LuaJIT (or back) loses properties and state for a while; LuaJIT to LuaJIT tries to reuse the same driver instance. | [FUND 14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md]. **Departed from once, 2026-12-06 (#68, the owner's decision):** 2.0 beta 5 removes the connections 3000 to 3002 in an update (section 14.6, [`hdmi-audio-design.md`](hdmi-audio-design.md)) |
| F5 | Lua and connection changes take effect at once on update. A `<capabilities>` change makes Composer ask "Restart Director?"; Yes does not load it, and the devices keep the old capabilities until the owner reboots the controller from System Manager (WS cannot). A reboot took Director 7.5 min back to idle once, under 3 min another time. | [HUE `composer-remote.md` rules 9, 10; `design.md` "Composer Pro 3.4.2 UI"; `composer-checklist.md` step "If Composer asked Restart Director?"] |
| F6 | `PersistSetValue` writes through a database thread that starts just before late init (a read right after a write may miss it); values survive an update in place and a controller reboot; the store is per device id, so a delete and re-add loses it. The `PersistData` table is saved with the project, in backups, across expected Director restarts and updates. Whether the `PersistSetValue` store is in a project backup is not documented. | [API 26.5_persistence/_4-PersistSetValue.md; FUND 24_persisting_driver_data/_1-PERSISTINGDRIVERDATA.md; HUE `design.md` "Storage"] |
| F7 | A static connection's port flags: `auto_connect` (Director creates and connects the socket when the driver starts), `monitor_connection` (Director polls the connection and calls it down when no data comes back), `keep_connection` (Director reconnects when it drops), `keep_alive` (TCP keepalive), `delimiter` (data is held until the delimiter arrives). The XML reference places them under `<connection>` in one chapter and under `<port>` in another; the API's sample puts them under `<port>`. | [XML 50_connections_xml/_95-autoconnect.md, _100-monitorconnection.md, _105-keepconnection.md, _110-delimiter.md; XML 15_common_xml/_49 to _51; FUND 11_connections/_1-OVERVIEW.md; API 32_serial_network_device/_25-NetPortOptions.md, _29-SampleTCPConnection.md] |
| F8 | `suppress_connection_events` decides whether Director fires OnDeviceOnline and OnDeviceOffline for a connection; when they fire, the room driver clears its media cache. Connections made with NetConnect suppress them by default. | [API 7_event/_8-SupressingSystemEvents.md; API 32_serial_network_device/_23-NetConnect.md] |
| F9 | OnConnectionStatusChanged reports ONLINE or OFFLINE per binding and port. OnNetworkBindingChanged reports a network connection addressed ("identified" on Composer's Network page) or unaddressed. SetBindingAddress moves a static or dynamic connection to another address (NetConnect recommended after). SetBindingStatus sets the connected state Composer's Network Tools show for connections that are not held open (otherwise yellow, Offline). | [API 32_serial_network_device/_27, _28, _16, _17] |
| F10 | Measured on dynamic SSL bindings (OS 3.4.3): a refused handshake is silent (neither ONLINE nor OFFLINE); a reused binding id inherits the old connection or does nothing; a close made inside `ReceivedFromNetwork` took effect only when the binding was next created; `RemoveDynamicBinding` removes a `CreateNetworkConnection` binding. | [HUE `raw-stream-design.md` §0.2; `tls-probe-bindings-research.md` §2 finding 2, §7] |
| F11 | `C4:CreateTCPClient()`: `Close` ends an established connection or cancels a pending resolve or connect; the object stays alive during an asynchronous operation until its callback. | [API 14_lua_tcp_client/_1-Overview.md, _2-Close.md] |
| F12 | `GetDeviceMAC(binding)` looks the address up in the controller's ARP table and returns nil when absent; a connection usually creates the entry, a sleeping device usually has none. `SendWOL` (2.10.0) broadcasts on the local network only, not over Wi-Fi, without confirmation. | [API 32_serial_network_device/_7-GetDeviceMAC.md, _22-SendWOL.md] |
| F13 | `CreateServer(port, delimiter, useUDP)` returns false and an error text on failure; `OnServerDataIn` carries the sender's address and port; not in OnDriverInit. `PortInUse` (3.3.1, above our 3.3.0 minimum) answers with a race. `DestroyServer(port)` closes it. | [API 33_server_sockets/_2-CreateServer.md, _3-DestroyServer.md; API 9_helper/_13.5-Portinuse.md] |
| F14 | Control4 owns AV source and endpoint selection: drivers on the path get on/off, source and input commands and answer with the documented notifications; rooms ignore unsolicited notifications and never run pathing backwards; drivers should not select sources or rooms themselves, and if one does, it must be dealer-selectable, not forced. The restriction is for AV drivers only. | [PP 116_proxy_and_protocol_best_practices/_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md] |
| F15 | The display proxies' ON and OFF only set the power state Composer and Navigator's Devices list show; everything else is the driver's. `SET_INPUT` names an input binding id (video 1000–1099, audio 3000–3099), an optional output, and the device upstream. `DISCONNECT_OUTPUT` "turns off" an output. `GET_DEFAULT_INPUT` comes at proxy start. | [PP 28_tv_proxy_commands/_26-OFF_.md, _27-ON_.md, "_55 SETINPUT.md", _4-DISCONNECTOUTPUT.md, _7-GETDEFAULTINPUT.md] |
| F16 | Measured for an `avswitch` device on a room path (generic sources, dev build 704, OS 3.4.3): a selection brought `ON {CONNECT=1}`, `CONNECT_OUTPUT` and `SET_INPUT` within about 12 ms, and in one run every burst came twice, 10–18 ms apart; a source that bypassed the device brought only `DISCONNECT_OUTPUT`; Room Off brought `DISCONNECT_OUTPUT` and, 15 ms later, `OFF`; `PATH_DEV_LIST` carried the whole path and `PREV_DEV_LIST` was not seen. A listener on the room's variables followed selections and Room Off; a renamed room kept its id; a listener on a deleted room raised no error. **Never measured for a `tv` or `projector` endpoint.** | [HUE #557 P9, P10, P12] |
| F17 | Composer's autobinding for TV drivers needs the room connection id 7000. Audio outputs must start at 4000 or the proxy's events misbehave. | [PP 116_proxy_and_protocol_best_practices/_2-AUTOBINDINGSANDTVDRIVERS.md; PP 30.5_tv_proxy_events/_0-HEADER.md] |
| F18 | A room's Video End Point defaults to the TV; its Video Audio End Point to the first applicable device, overridden by a TV, then by a receiver. | [C4DOC `room_connection_types.htm`] |
| F19 | A room's variables include the selected device, the current video device, the paths, the power state and Room Off linking; `RegisterVariableListener` follows them; the documented room commands are `CONTROL4` and `EXIT_NAVIGATION`. `ROOM_OFF` appears only in Snap One's helper code. | [API 36_variable/_12-ListofRoomVariables.md; COMMON `global/msp.lua`] |
| F20 | OnBindingChanged comes only for control bindings (serial, IR), never for AV or room bindings. | [API 9_helper/_12-OnBindingChanged.md] |
| F21 | `GetNetworkConnections()` (3.0.0) returns connections with device id, binding id, address and a state (1 active, 0 inactive in the examples). `GetDevicesByC4iName` lists a driver file's devices. On the house, `GetDevices` filters take comma-separated strings; `GetBoundProviderDevice` on an unbound input returns 0, not nil; `UpdateProperty` on an undeclared name and `SendToDevice` to a missing id are silent. | [API 32_serial_network_device/_11-GetNetworkConnections.md; API 25_proxy/_4-GetDevicesByC4iName.md; HUE `design.md` "Project APIs: verified on hardware"] |
| F22 | `GetBootID()` (3.3.0) changes at every controller boot. `GetControllerNetworkAddress()` returns the master controller's address. | [API 9_helper/_5.7-GETBOOTID.md; API 32_serial_network_device/_5-GetControllerNetworkAddress.md] |
| F23 | `<replaces>` makes Director remove the named driver from the project without warning, delete it from Composer's local store and mark it obsolete. `SINGLETON_ID` allows one device of a driver per project. | [XML 15_common_xml/_33.5-replaces.md, _72-singletonid.md] |
| F24 | AWOL's stock driver: proxy `tv` (5001); connection 6001, TCP 4352, hidden, with `suppress_connection_events`, `auto_connect`, `monitor_connection`, `keep_connection` and `keep_alive` all True and no delimiter; room 7000; video inputs 1000–1003; audio output 4000 (`DIGITAL_OPTICAL`). Properties include `IP Address`, `MAC Address` and `Polling Interval` (120 s); one action, `Send WOL`; no commands, events or conditionals; encrypted Lua; not in Control4's online database. | [R02 "AWOL's Control4 driver (A1)"] |
| F25 | On the unit: one PJLink thread, one command per connection, no timeout; something holds that thread 30.0 s at a time, almost continuously, so a new connection waits 9–30 s for its greeting. That the holder is the stock driver's Director-kept socket is the obvious reading, not proven. | [R00 "The short version", marked WIRE] |
| F26 | Programming refers to variables by the id `AddVariable` order gave them; commands arrive in `ExecuteCommand` by name with named parameters; a LIST parameter's items are plain strings; conditionals are answered by name in `TestCondition`. `GetAllCodeItems` and `GetCodeItems` (3.3.0) read programming; no API writes, disables or deletes it. | [API 36_variable/_1-AddVariable.md; API 5_director_command/_1-ExecuteCommand.md; FUND 9_commands/_1-COMMANDS.md; FUND 10_conditionals/_4-USINGTHETESTCONDITIONFUNCTION.md; MF `edge-cases-control4.md` F19] |
| F27 | `OnPropertyChanged` fires only when a user changes a property in Composer, never for the driver's own `UpdateProperty`. | [API 24_properties/_3-OnPropertyChanged.md] |
| F28 | A fresh device's property table is empty at its first init (a blank Driver Version was seen). A proxy device's tree icon is fixed when the device is created (refined 2026-12-03 from the Hue project's measurements: a device created under a build that declared the 16 and 32 px pair follows later changes of the image files, and one created without a declaration keeps Composer's default for good; so the declaration, placeholder art allowed, must be in the first build **of the real driver** that creates any device anywhere (a dev-loop scratch device, a beta or the house). A probe is a different driver whose devices do not count for this one, and of the probes only `awol_probe_icons` declares the pair, so that the two K12 probes stay the control of K17 (corrected 2026-12-03: the first text said a probe in a scratch room counted): `icons-design.md` I2, v1 V55). | [HUE `composer-remote.md` "History" (rounds 24 to 29); MF `edge-cases-control4.md` F28, from HUE `design.md` "Composer Pro 3.4.2 UI"] |

Two facts matter most. **Nothing on the owner's controller has ever been
measured about a static network connection:** neither the Hue drivers nor the
Modern Forms driver declare one (their network connections are dynamic or
absent), so every static-binding behaviour below is UNKNOWN until K1 to K3.
And **nothing has been measured for a display endpoint:** F16 is an AV switch.

## 2. Driver lifecycle

| # | Case | Director and Composer | Callbacks, in order | What survives | Driver: A / O / F | Dealer sees |
| --- | --- | --- | --- | --- | --- | --- |
| L1 | First add to a project | KNOWN: the proxy device is made once, now [FUND 14/_2]; the property table is empty at first init [F28]; Composer autobinds room connection 7000 for a TV driver [F17]. UNKNOWN (K6): whether adding a TV-proxy device to a room that already has a Video End Point (the stock projector) moves the endpoint to the new device. | OnDriverInit(`DIT_ADDING`) → OnDriverLateInit(`DIT_ADDING`) [F1]. No OnNetworkBindingChanged until 6001 is addressed; no OnBindingChanged for the room or HDMI bindings [F20]. | — | A: AddVariable in init; Driver Version and the status rows at late init; read `GetBindingAddress(6001)`; with no address, contact nothing. F: any command or Wake-on-LAN; choosing among several. **Superseded 2026-12-03 for an armed device** (AF4, AF5, CT1): a device with no address that has never held one, and is the project's only device of this driver, adopts the one eligible LTV-3500 Pro that answers (`INF2 ?` exactly `LTV-3500Pro`); several candidates, another model, a password or two devices in the project are offered, never picked. O: the projector side's discovery offer. | Status "No address: identify the projector under Connections ▸ Network (TCP 4352)" |
| L2 | Update in place, Lua only (also a release over a release) | KNOWN: Destroyed(`DIT_UPDATING`), Init, LateInit(`DIT_UPDATING`) [F1]; timers killed [F2]; properties, persisted values, bindings and programming kept [F4, F6]; takes effect at once [F5]; LuaJIT to LuaJIT reuses the instance [F4]. UNKNOWN: whether the old code's open socket or UDP server survives into the new code; ASSUMED possible, since `C4:url` transfers outlived dev-loop reloads [HUE `design.md` "Concurrent transfers"]. | OnDriverDestroyed(`DIT_UPDATING`) → OnDriverInit(`DIT_UPDATING`) → OnDriverLateInit(`DIT_UPDATING`) | properties, persisted store, bindings, programming, variable ids; not timers or Lua tables (unless the instance is reused) | A: in OnDriverDestroyed, close any open transaction (`Close`, F11), `DestroyServer(4352)`, bump a generation number so stray callbacks are ignored; at late init read the projector once and report it; resume only the bounded intent of T3. F: re-sending the last command; firing events for a state that did not change. | `Driver Version` new; Last Action "Updated to build N; projector on, HDMI 1" |
| L3 | Update adding a connection, property, event, variable or command | KNOWN: allowed, add only [F4]; new connections reach existing devices at once [F5] | as L2 | as L2 | A | new rows |
| L4 | Update changing `<capabilities>` | KNOWN: "Restart Director?", old capabilities until the owner's System Manager reboot [F5] | as L2 | as L2, with the old capabilities | O: only with the reboot named in the deploy brief. Avoided by freezing the capabilities before the first device exists on the house | Composer's prompt |
| L5 | Update adding, removing or retyping the proxy; removing or redefining a connection; removing or renumbering an event, variable or command | KNOWN: project corruption or broken programming [F4] | — | — | F, forever: a new driver file instead | — |
| L6 | Update switching PUC Lua and LuaJIT | KNOWN: properties and state lost for a while [F4] | — | — | F: the `jit` attribute is fixed in the first release | — |
| L7 | Device deleted | KNOWN: OnDriverRemovedFromProject, then OnDriverDestroyed(`DIT_LOADED`) [F2]; its bindings go; what Composer does to programming naming it is not documented [MF `edge-cases-control4.md` §2.2] | OnDriverRemovedFromProject → OnDriverDestroyed(`DIT_LOADED`) | nothing of ours | A: close sockets, `DestroyServer`, stop. **F: any command to the projector on delete,** above all a standby (the doc's invitation to send final commands is refused: deleting a device must never switch the picture off) | — |
| L8 | Deleted, then added again | KNOWN: new device id, empty store [F6]; the programming and bindings that named the old one are gone | as L1 | nothing | O: address it again, learn the MAC again. The manual: never delete to fix; update in place | as L1 |
| L9 | A second device of this driver for a **second projector** | KNOWN: allowed (no `SINGLETON_ID`, F23); each device has its own 6001 address and store | as L1 | per device | A: each runs alone; the UDP 4352 listener is shared (X3, X4). F: `SINGLETON_ID` | — |
| L10 | A second device of this driver for the **same projector** (a re-add, a typo) | Two devices make transactions to one single-threaded port: both still work, slower, and their power commands can interleave. KNOWN: our devices are listed by `GetDevicesByC4iName` and connections by `GetNetworkConnections` [F21]. UNKNOWN (K8): whether `GetNetworkConnections` shows another device's static address | — | — | A: detect (same address, or same learned MAC through a sibling message) and say so on both. F: disabling either. O: the dealer deletes one | Status "Also controlled by device 1204 (Example Room)" |
| L11 | Added while the projector is unreachable (asleep, unplugged, wrong address) | KNOWN: no ARP entry, so `GetDeviceMAC` is nil and Wake-on-LAN has no MAC [F12] | as L1, then OnNetworkBindingChanged(6001, true) when addressed | — | A: slow polling with backoff; learn the MAC at the first answer. O: a `MAC Address Override` row. F: a MAC guessed from ARP for another address, or from the stock device | Status "Waiting for 10.0.2.160 to answer once (turn the projector on with its remote to finish set-up)" |
| L12 | Director restart (no reboot) | KNOWN: `DIT_STARTUP`, all inits then all late inits, bindings restored before late init [F1]; properties and persisted values back [F6]; timers, sockets, server sockets and Lua memory gone. UNKNOWN (K10): whether Director re-sends ON or SET_INPUT to restore rooms; whether the proxy keeps its last power display; whether OnNetworkBindingChanged comes at start for an addressed binding | OnDriverInit(`DIT_STARTUP`) → OnDriverLateInit(`DIT_STARTUP`); possibly OnNetworkBindingChanged | properties, store, bindings, programming, variable ids (values start from what AddVariable gives) | A: AddVariable with the persisted last values; at late init read the address, bind UDP 4352, read the projector, send the proxy ON or OFF and INPUT_CHANGED for what was seen (display only, F15); fire an event only when the state differs from the persisted one. F: any command to the projector at start ("restore the last state"). A start-up replay from Director (if K10 shows one) is decided then (section 9, Q1) | Last Action "Director started; projector off" |
| L13 | Controller reboot | as L12, plus: the ARP table is empty, so `GetDeviceMAC` is nil until a connection [F12]; `GetBootID` changes [F22]; 3 to 7.5 min without Director [F5], and datagrams sent then are lost | as L12 | as L12 | A: as L12; the persisted MAC is what makes an ON right after the reboot work; log "controller rebooted" from the boot id | as L12 |
| L14 | Controller power loss while the projector is on | Either the projector lost power too (it comes back off or booting; projector side) or it did not (it is still on). UNKNOWN (K10): what the room believes after the restart | as L13 | as L13 | A: read and report; a projector found on while the persisted state was off fires the "outside Control4" event (P-list), so programming can act. F: switching it off by itself; switching it on to "restore" | Last Action "Controller started; projector found on (HDMI 1)" |
| L15 | Project backed up and restored on the same controller | KNOWN: properties and PersistData are in the project and its backups [F6]; Load Project replaces the controller's project [HUE `edge-cases-control4.md` §3.6, C4DOC]. UNKNOWN: whether the `PersistSetValue` store comes back; device ids ASSUMED unchanged | `DIT_STARTUP` | properties, PersistData, bindings, programming; the store perhaps | A: the learned MAC and model also live in read-only property rows (ASSUMED saved with the project), so a restore that loses the store still wakes the projector; persisted data of another shape follows T4 | Last Action "MAC taken from the saved project" when the store came back empty |
| L16 | Restored onto a replacement controller (or migrated) | The controller's address likely changes, so the projector's PJLink "remote IP" points at the old one (X2); encrypted persisted values may not decrypt there [ASSUMED, HUE `edge-cases-control4.md` §3.7] | `DIT_STARTUP` | as L15 | A: compare `GetControllerNetworkAddress()` with the persisted one and say what to set on the projector. F: n/a (the driver cannot set the projector's menu) | Status "The controller is now 192.0.2.10: set the projector's PJLink notification address to it" |
| L17 | OS upgrade 3.x to 4.x | KNOWN changes: `ReceivedFromNetwork` gains `from` [API 32_serial_network_device/_15-ReceivedFromNetwork.md]; LuaSocket is being removed [R05 §3.3]; nothing documented changes static bindings, persistence or the TV proxy [R05 §6]. ASSUMED: the upgrade reboots the controller, which also loads any pending capability change | `DIT_STARTUP` | as L13 | A: log `GetVersionInfo`; 4.x extras only behind a function test. O: re-run the Composer checklist | — |
| L18 | A `--dev` build replaced by a release build | An update in place (L2): dev-only rows leave, Debug Mode keeps its value [HUE `dev-loop.md` "Leaving the loop (production)"]; a dev build with other capabilities than the release leaves stale capabilities until a reboot [MF `edge-cases-control4.md` D27]; files of the dev package may stay in the driver's folder [ASSUMED] | as L2 | as L2 | A: a release ignores dev-only files. F: a dev build of the real file declaring capabilities the release does not | `Driver Version` from `N-dev` to `N` |

## 3. The network binding

### 3.1 Keeping Director off TCP 4352

The projector's PJLink server is one thread, one command per connection, no
timeout [R00]. Anything that holds a socket open there blocks every other
client. Director holds sockets for a driver only through the three flags of
F7:

| Flag | What Director does when True [F7] | The stock driver [F24] | Ours |
| --- | --- | --- | --- |
| `auto_connect` | connects when the driver starts | True | **False** |
| `keep_connection` | reconnects whenever the connection drops, so every time the projector closes after a command | True | **False** |
| `monitor_connection` | polls the connection (OnPoll) and calls it down when no data comes back | True | **False** |
| `keep_alive` | TCP keepalive (detects a dead peer after hours [HUE `raw-stream-design.md` §4]) | True | False: useless on a transaction that lasts a second |
| `suppress_connection_events` | no OnDeviceOnline/Offline, so the room's media cache is not cleared on every connect [F8] | True | **True** |
| `delimiter` | data held until it arrives [F7] | none | `0d` |

The stock driver's flag set is exactly what F25 shows on the unit: Director
connects at start, the projector serves one line and stops reading, Director
keeps or remakes the socket, and the thread is never free for long. **Our
driver declares all three flags False.** That is necessary; whether it is
sufficient is UNKNOWN: no document says Director connects a static binding
whose flags are all False, but nothing on this controller has been measured
(K1: at identify, at Director start, at update, from Network Tools).

Two transports fit, and K1 and K2 choose:

- **Route C (recommended): the driver owns the socket.** Static connection
  6001 is declared for the address only (the dealer's usual Network page, and
  a binding id for `GetDeviceMAC`); the driver never calls `NetConnect` on it.
  Each transaction is a `C4:CreateTCPClient()` to `GetBindingAddress(6001)`,
  port 4352, closed with `Close`, which also cancels a pending connect [F11].
  Composer's indicator comes from `SetBindingStatus` [F9]. Director has no
  socket of ours to hold, keep or reconnect. A second server (TCP 4660) needs
  no XML at all on this route: no port is added to 6001's definition, which
  could never change after release 1 [F4].
- **Route A (fallback): `NetConnect` / `NetDisconnect` per transaction on
  6001.** Director owns the socket. Measured risks on dynamic bindings: a
  failed connect can be silent, and a close made inside `ReceivedFromNetwork`
  did not take effect until the binding was re-created [F10]; whether
  `NetDisconnect` cancels a pending connect is not documented [HUE
  `tls-probe-bindings-research.md` §2 finding 3]. On this projector a close
  that does not happen blocks the port.

Either way: **one line per connection**, then close (this supersedes
[R05] §3.1 item 3, which sent several commands per connection); **close from
a timer, never inside a network callback** (F10); one transaction at a time
per projector; and a hard deadline on every step, because a connect may never
report.

### 3.2 Cases

| # | Case | Director and Composer | Callbacks, in order | Driver: A / O / F | Dealer sees |
| --- | --- | --- | --- | --- | --- |
| N1 | Address typed in Composer's Network page | KNOWN: OnNetworkBindingChanged(6001, true) [F9]; `GetBindingAddress` returns it [API 32_serial_network_device/_2-GetBindingAddress.md] | OnNetworkBindingChanged(6001, true); with route C nothing else | A: one read; identity per the projector side; learn the MAC; `SetBindingStatus`. F: any state-changing command before the identity read | Status "Online: LTV-3500Pro at 10.0.2.160, standby" |
| N2 | An address property as well as the Network page | KNOWN: OnPropertyChanged fires only on the dealer's edits [F27]; two addresses drift apart (the stock driver has both [F24], and which one its encrypted Lua uses is unknowable) | — | F: a second editable address. A: a read-only `Projector Address` row mirrors 6001 | one place to type |
| N3 | Address changed A → B in Composer, idle | UNKNOWN (K3): one OnNetworkBindingChanged(true), or false then true | ? | A: forget "online"; read B; identity check before anything else; keep the learned MAC until B answers as the same projector | Last Action "Address changed to 10.0.2.161; checking" |
| N4 | Address changed while commands are queued or in flight | as N3 | ? | A: close the transaction in flight (from a timer); keep the desired state with its deadline; aim the queue at B only after B passes the identity check; if B is another device, hold and report. F: sending a queued power command to an unverified address. O: accept the new projector (projector side) | Status "10.0.2.161 is not the projector learned (…:53:01); nothing sent" |
| N5 | Address cleared | KNOWN: OnNetworkBindingChanged(6001, false) [F9] | OnNetworkBindingChanged(6001, false) | A: stop all traffic, cancel the queue with its reason, keep the MAC, `SetBindingStatus` offline; no Offline event (this is set-up, not an outage). F: Wake-on-LAN without an address (it could not be confirmed) | Status "No address" |
| N6 | A hostname instead of an address | KNOWN: `GetBindingAddress` may return a hostname [API 32_serial_network_device/_2-GetBindingAddress.md] | — | A: accept it; resolve per transaction (`OnResolve`, [API 14_lua_tcp_client/_10-OnResolve.md]). UNKNOWN: `GetDeviceMAC` with a hostname | as N1 |
| N7 | Director connects 6001 by itself despite the flags | UNKNOWN (K1) | ONLINE, perhaps OFFLINE | If K1 shows it: F for a static 6001; fall back to no static connection (an address row and `CreateTCPClient`), and say why in the contract | — |
| N8 | Order of OnConnectionStatusChanged and OnNetworkBindingChanged | not documented; on route C, OnConnectionStatusChanged never comes | — | A: treat both as hints, never depend on their order; every transaction has its own deadlines | — |
| N9 | Composer's connection indicator | KNOWN: connections not held open show yellow (Offline) unless the driver sets the status [F9]. UNKNOWN (K2): whether `SetBindingStatus` works on a binding Director never connected | — | A: `SetBindingStatus` online after a transaction that answered, offline after the offline threshold | green or yellow row in Network Tools |
| N10 | Connection events | KNOWN: without suppression every connect clears the room's media cache [F8] | — | A: suppressed (XML True; NetConnect's default on route A) | — |
| N11 | The address answers as another device (projector replaced, address reused) | projector side decides identity | — | A: nothing sent. O: accept it (re-learn). F: adopting it by itself | as N4 |
| N12 | The driver moves the address itself (if the projector side's address-follow policy allows it) | KNOWN: allowed on a static connection [F9]. UNKNOWN (K3): whether that write is saved in the project and shown on the Network page, and survives a restart | — | **Decided 2026-12-03: yes**, under `address-follow-design.md` AF1 to AF14 and only on controller software K3 measured (AF24): after an identity match and the stored MAC twice in the controller's ARP table; Last Action names old and new; the dealer's next typed address wins. F: moving it on an announcement alone | Last Action "Followed the projector from 10.0.2.160 to 10.0.2.161" |

## 4. The room and the proxy

| # | Case | Director | Driver: A / O / F | Dealer and family see |
| --- | --- | --- | --- | --- |
| R1 | A source picked in a room whose path ends at the projector | KNOWN: the drivers on the path get the power and input commands [F14]. UNKNOWN (K4) for a display: the exact set, order and spacing. By F16, expect `ON` (perhaps with `CONNECT`), perhaps `CONNECT_OUTPUT`, and `SET_INPUT {INPUT=1000…}` within milliseconds, **possibly each twice** | A: desired power on, desired input; Wake-on-LAN if asleep and the MAC is known; wait for the control port; apply the input after the boot; confirm; notify. Duplicates fold into the desired state | the picture comes up; the proxy shows on |
| R2 | The receiver and the projector powered in either order | not documented across devices (F16 saw one device) | A: no dependency on the receiver; no waiting for it; no CEC | — |
| R3 | The driver does not answer in time | KNOWN: nothing documented waits, times out or retries on the driver's notifications [F14; R05 §4.1]; the room's power is the room's; the proxy only displays [F15]. UNKNOWN (K4): whether Director ever resends after silence | A: the driver owns retries; a command that cannot land by its deadline is reported (Status, Last Action, a failure event), never dropped silently | Last Action "Power on failed: no answer 90 s after Wake-on-LAN" |
| R4 | Another source in the same room | ASSUMED: `SET_INPUT` again, with `ON` (F16 saw `ON` with every selection) | A: in the house the input does not change (HDMI 1 from the receiver); still check it with a query, since the projector may sit on its Android home after its own remote was used; switch only if needed; `INPUT_CHANGED` after the read-back | — |
| R5 | Room Off | ASSUMED from F16: perhaps `DISCONNECT_OUTPUT`, then `OFF`; UNKNOWN (K4) for a display | A: `OFF` → desired off → standby; `DISCONNECT_OUTPUT` alone is logged and changes no power (an output of the projector is its audio out 4000) | the picture goes; the proxy shows off |
| R6 | Room Off while the projector is still waking or booting | — | A: `OFF` waits until the projector accepts a standby, then is sent; never left on after a Room Off; a deadline, then "Off failed" | Status "Waking; switching off as soon as it answers" |
| R7 | A source picked during the shutdown | ASSUMED: `ON` and `SET_INPUT` again | A: desired on; wait for standby, then wake (R05 §4.2); the last command wins | Status "Shutting down; will wake again" |
| R8 | `ON` and `OFF` seconds apart (a wake-up or goodnight scene, a double tap, a misfire) | — | A: the last command wins. A Wake-on-LAN already sent cannot be recalled, so the projector may boot and then be put back in standby once it can take it; that boot cycle is the cost. F: ignoring an `OFF` because an `ON` is in flight, or the reverse | Last Action "On cancelled by Off; standby once it finished booting" |
| R9 | Room Off with the projector already off | — | A: `OFF`: if the port answers anyway (the belief was stale), send the standby; else nothing; then `OFF` to the proxy | — |
| R10 | `ON` with the projector already on (its remote, or another room) | — | A: no Wake-on-LAN; confirm; apply the input; `ON` to the proxy | — |
| R11 | The projector switched on, off or to another input with its own remote | KNOWN: rooms ignore unsolicited notifications [F14]; the proxy's power display follows ON and OFF [F15]. UNKNOWN (K5): whether an unsolicited `OFF` changes any room variable | A: own rows, variables, and the events "Turned On Outside Control4" / "Turned Off Outside Control4"; `ON`, `OFF` and `INPUT_CHANGED` to the proxy (truthful, display only). F: driving the room (`ROOM_OFF` is undocumented in the API [F19]). O, later and off by default, the "dealer-selectable" route of F14: "Room follows projector power" naming a room; until then, programming on the events does it with documented calls | the room may show a source while the picture is dark; the device shows the truth |
| R12 | The projector is the Video End Point of two rooms | Community reports: a display shared by two rooms stays on while the other room still uses it [community]. UNKNOWN (K4b) for this driver | A: obey each command as it comes. F: pathing logic in the driver ("another room still uses it"), which F14 discourages | — |
| R13 | Linked rooms (Room Off linked) | KNOWN: a room variable exists for it [F19]; Director's matter | A: nothing | — |
| R14 | A command arriving during the projector's own transitions | — | A: queued under the desired state; refused with a reason only when its deadline passes | Status "Warming up" |
| R15 | `GET_DEFAULT_INPUT` at proxy start | KNOWN: sent [F15]; the answer is not documented | A: logged, no answer [R05] | — |
| R16 | `SET_INPUT` for an input id the driver does not map (a mini-app id, a typo in programming) | — | A: refused with Last Action; never mapped to a default input | Last Action "Not switched: no input 1005 on this projector" |
| R17 | The receiver's HDMI output rebound in Composer (to our input, or away) | KNOWN: no callback for AV bindings [F20] | A: `GetBoundProviderDevice` per input at late init and on a slow timer, 0 read as nothing [F21], for read-only rows | row "HDMI 1: AV Receiver" |
| R18 | The device moved to another room | KNOWN: `RoomGetId` follows [API 22_miscellaneous/_33-RoomGetID.md]. UNKNOWN (K6): what happens to the room connection 7000 and the old room's endpoint | A: nothing in the driver depends on its room | — |
| R19 | The device renamed | the name is the dealer's | F: the driver never renames (each `RenameDevice` refreshes the project [MF `edge-cases-control4.md` D15]) | — |

**What is safe to tell Director, and when.** `ON`, `OFF` and `INPUT_CHANGED`
change only what Composer and Navigator's Devices list show [F15] and are
ignored by rooms when no command asked for them [F14]. So the driver may
always send the truth, at the moment it knows it: after a confirming read, at
start-up (once), after a change made with the remote. It must never send a
state it hoped for ("on" before the projector answered, the input before a
read-back). When `ON` goes out during the boot (at the Wake-on-LAN, at the
first answer, or at the end of the warm-up) is the contract's choice [R05
§12 question 2]; on the Control4 side every one is safe, because only the
display follows it (K5 confirms).

**Decided 2026-12-03** (owner question Q1 of v1, his reply 3,
`power-timing-design.md` PT1 to PT4; that the delay holds only the proxy `ON`
is the design's reading of his words, v1 Q14): for a Control4 `ON` that woke the projector, `ON` goes out at the
first contact (the first answer or accepted connection) **plus the dealer's
`Power On Delay (s)`**, default 0, never earlier than the evidence, and it is
cancelled, never sent late, when the evidence goes or a Control4 `OFF`
arrives. A projector found at a start, turned on outside Control4 or adopted
after a failed wake gets no hold. Everything the driver itself says the
projector is (Power State, `IS_ON`, Powered On, Current Input, Status) is
observed and never waits, and `INPUT_CHANGED` follows the `ON` it belongs to.
**What a held `ON` does to Director is undocumented**: whether a late `ON`
counts, whether Director skips a Room Off for a device it believes off, and
whether the chain's other devices wait for it are PTK1's questions, and the
property ships only if PTK1 passes. The delay can serve what listens to this
driver (the device's power display, dealer programming on Powered On); it
cannot make the receiver or an Apple TV wait, which a dealer sequences in
Control4 programming.

## 5. Programming surface

| # | Item | What a later change breaks | Decision |
| --- | --- | --- | --- |
| P1 | Events (XML, fixed ids, `FireEvent`) | removing one or changing its id breaks programming on it [F4]; its name shows in existing lines | ids and names frozen from the first release; v1 ships few |
| P2 | Variables (`AddVariable`, id by order) | removing, renaming, retyping or reordering breaks programming [F4, F26]; adding later only at the end | added in OnDriverInit, always in the same order [F3]; frozen |
| P3 | Conditionals (answered by name in `TestCondition`) | a renamed conditional or a renamed LIST item no longer matches what programming stored [F26; ASSUMED for stored items] | names, types and LIST items frozen; dynamic conditionals are OS 4.1 only [R05 §4.5], so lists are static |
| P4 | Commands (`ExecuteCommand`, by name) and their parameters | removing a command breaks lines [F4]; a renamed command or parameter, or a renamed LIST item (items are plain strings [F26]), breaks the lines that chose it [ASSUMED] | names, parameter names and LIST item strings frozen; new items appended only |
| P5 | Properties | removing and adding is safe; retyping is not [F4]; a renamed property starts at its default, losing the dealer's value [ASSUMED: values are kept by name] | writable rows frozen in name and type; read-only rows free |
| P6 | Actions (Composer's Actions tab only) | nothing in programming | free to change |
| P7 | The proxy's own commands, events and variables in programming | fixed by the proxy type [F4] | the `tv` or `projector` choice of R05 §1 is final |
| P8 | Commands that bypass pathing (an input or power command from programming) | the room does not follow [F14] | the description says so |
| P9 | A device deleted while lines name it | not documented [MF `edge-cases-control4.md` §2.2] | the manual: never delete to fix |
| P10 | The size of v1's set | every event, variable, conditional and command is forever | v1 declares only what a dealer other than this house would use (owner's rule); more can be added later, never taken back |

## 6. Coexistence and migration

### 6.1 Cases

| # | Case | What happens | Driver: A / O / F |
| --- | --- | --- | --- |
| M1 | The stock driver and ours, both at 10.0.2.160:4352 | The stock driver's Director-kept socket occupies the PJLink thread [F24, F25]; our transactions wait 9–30 s for a greeting and miss their deadlines, and each of ours in turn delays the stock driver. On 4660 there would be no contention (threaded [R00]; untested) | A: detect (another device's connection at our address, K8) and slow our polling to a minimum while it lasts, naming the device. F: the driver touching the stock device (clearing its address, deleting it, rebinding). O: WS disarms it (M2) |
| M2 | Disarming the stock device | Clear its 6001 address on the Network page, **and** its `IP Address` and `MAC Address` properties (values kept in WS's local record). The MAC matters because its Wake-on-LAN is a broadcast that needs no address [F12]: any line or room still aimed at it would wake the projector. ASSUMED: Director never connects an unaddressed connection [HUE `tls-probe-bindings-research.md` §2 finding 4] | O (WS, standing approval). Checked by K11: the 30 s hold of F25 stops |
| M3 | Adding our device to the room where the stock device is the Video End Point | UNKNOWN (K6): whether Composer moves the endpoint to the newest TV device | O: per K6, add it to Example Room and read the room's endpoints at once (set back if moved), or stage it in a scratch room |
| M4 | The HDMI binding from the receiver | UNKNOWN (K6): whether one receiver output may feed both projectors' HDMI 1; if so, pathing could pick either | O: one at a time: Disconnect the stock input, then bind ours, in the cutover |
| M5 | Programming that names the stock device | It has no commands, events or conditionals [F24], so lines name it only through its TV proxy's actions and variables; programming on rooms (Room Off, a source) names rooms and follows the new path untouched | O: WS reads every script (Copy All) first; disables the old lines, adds new ones by drag. F: a migration report or any programming tool in the shipped driver (owner's rule: no one-off tooling; the Modern Forms report was built and then retired, [MF `migration-design.md`] header) |
| M6 | `<replaces>` naming the stock file | deletes the stock device without warning, taking the way back with it [F23] | F, forever |
| M7 | Our driver tested on the house before the cutover | M1's contention makes 4352 tests meaningless while the stock device is armed | O: per sitting, WS disarms (M2) and re-arms it afterwards (one Set each), when the owner says the room is free |
| M8 | Going back to the stock driver | — | O: restore the disarmed values, the HDMI binding, the endpoint; re-enable the old lines; clear our device's address (with no address it sends nothing, N5) or delete it |
| M9 | Removing the stock device | only when nothing enabled names it [MF `edge-cases-control4.md` rule 4, "disable before delete"] | O: a later sitting, after a backup |
| M10 | The stock driver updated by Control4 | not possible: it is not in the online database [F24; MF `edge-cases-control4.md` F32] | — |

### 6.2 The cutover, with the shortest gap

The room cannot have two working displays at once (M1), so a gap is
unavoidable; the order below keeps it to a few minutes with the room free, and
every step has a one-minute way back.

| Step | Who | What | Way back |
| --- | --- | --- | --- |
| C0 | WS | Backup; Copy All of every script naming the stock device; screenshots of its Connections (room 7000, the receiver's HDMI output, audio out 4000) and its properties, kept on the Windows machine only (house names) | — |
| C1 | WS, the VM | Our device added and addressed; identity read; MAC learned (the projector on once, by its remote or the room); its inputs unbound; not an endpoint. The stock device still serves the room (slowly, as today) | delete our device |
| C2 | WS, room free | Disarm the stock device (M2). **The gap starts:** the room's selections still go to the stock device, which can no longer reach the projector | restore the three values (Set) |
| C3 | WS | Disconnect the receiver's output from the stock HDMI 1; bind it to ours; set the room's Video End Point to our device | the reverse |
| C4 | WS; the owner's eyes once | In Example Room: pick a source (picture on HDMI 1), Room Off (standby), pick again. **The gap ends** | C3's and C2's way back |
| C5 | WS | Old lines disabled, new lines added; names; File ▸ Refresh Navigators | re-enable; names back |
| C6 | later sitting | Delete the old lines, then the stock device; backup | load C0's backup |

Rebinding first and disarming second was considered and rejected: C4 would
then test our driver against the stock driver's held socket and prove
nothing.

## 7. Timers and persistence

| # | Case | Known | Decision |
| --- | --- | --- | --- |
| T1 | What survives a Director restart | properties, the persisted store, PersistData, bindings, programming, variable ids [F1, F6]; not timers, sockets, server sockets, Lua tables; the proxy's display UNKNOWN (K10) | persist only what must survive: identity (MAC, model), the last observed state (to compare at start), the controller's address, the Debug Mode deadline; never a desired state to re-apply at start (L12) |
| T2 | Timers firing after OnDriverDestroyed | all timers are killed within it [F2]; with an instance reused across an update [F4] and sockets not covered by that sentence, a stray callback is possible [ASSUMED] | every timer and socket callback checks the generation number of L2 and returns when stale |
| T3 | A Wake-on-LAN retry, or the wait after it, interrupted by an update | killed [F2] | A: a pending ON (or input) intent is persisted when received with its deadline; after `DIT_UPDATING` it is resumed until that deadline (the update came in the middle of a person's command). After `DIT_STARTUP` it is dropped with Last Action (a restart may come minutes after the command, perhaps after a power cut). An On that ends inside the call that received it is not persisted: whether a delete right after a set lands after it is not documented (F6), and one that landed first would leave the intent behind [ASSUMED, #127]. An Off that waits leaves only a marker, `awol.off_wait`: dropped with Last Action at the next start, never resumed (#124) |
| T4 | Values persisted by an older version in another shape | — | one schema version key; known older shapes migrated forward; a failed read never crashes the driver and never deletes the learned MAC |
| T5 | A newer store read by an older version (going back to an older release) | — | from v1 on: an unknown version or unknown fields are ignored, not rewritten or deleted, so the newer driver still finds them after it returns |
| T6 | A read right after a write | may miss it [F6] | keep values in memory; read the store at start only |
| T7 | Debug Mode's automatic Off | timers cannot be made in OnDriverInit [F3] | the deadline is persisted and re-armed at late init (house convention) |
| T8 | Polling and backoff timers after a restart | gone | rebuilt at late init; `C4:SetTimer` skips missed repeats rather than catching up [API 34_timer/_1-SetTimer.md] |
| T9 | Variables after a restart | ids kept; values start from `AddVariable`'s argument [ASSUMED] | the persisted last values are passed there, so no change and no event is seen at start |

## 8. Multiple controllers and remote access

| # | Case | Known or assumed | Decision |
| --- | --- | --- | --- |
| X1 | Where the driver runs | ASSUMED: inside Director on the primary controller; the API names a "master controller" [F22] and a primary controller [API 22_miscellaneous/_18-GetSystemType.md]. Its sockets, broadcasts and the UDP listener live there | — |
| X2 | UDP 4352 notifications go to one address, the projector's PJLink "remote IP" (projector side) | it must be the primary controller's address; a replacement controller or a new address leaves it stale (L16) | A: the documentation names the expected address (`GetControllerNetworkAddress`); Status says so when polling sees changes that no datagram reported. F: n/a (the menu is the projector's) |
| X3 | Another driver already listens on UDP 4352 | KNOWN: `CreateServer` returns false and an error [F13]; `PortInUse` only from 3.3.1, with a race [F13] | A: polling only; Status names it; one bind attempt at each start and hourly (a failed bind costs nothing). F: anything that takes the port from another driver. The manual says our listener in turn keeps a later PJLink driver off the port |
| X4 | Two devices of this driver (two projectors) | one listener per controller | A: the first device to bind forwards each datagram to the sibling whose address sent it (`SendToDevice`, unconfirmed [API 32_serial_network_device/_19-SendToDevice.md]); the others poll and show which device listens. If the owner device is deleted, another binds at its next attempt. **Decided 2026-12-03** (AF18, MD1 to MD10): built as a hub with seven `AWOL_*` messages between devices, dormant (`SHARE_UDP` false) and switched on only after K8, K9a and AFK1 pass; the hub's goodbye on `OnDriverDestroyed` makes the takeover prompt |
| X5 | Wake-on-LAN from the primary controller | KNOWN: local network only [F12] | A: a wake that gets no answer by its deadline is reported with the likely causes (another subnet or VLAN, Wi-Fi, Wake-on-LAN off in the menu). O: the documentation's network requirements |
| X6 | Two Control4 projects or controllers on one LAN commanding the projector | not detectable [MF `edge-cases-control4.md` D11] | per-transaction connections keep both working; the manual warns |
| X7 | Remote access (the app away from home) | ASSUMED: commands reach Director as local ones do | nothing special; the driver itself never uses the internet |
| X8 | An IR fallback on a secondary controller's port (later, not v1) | IR bindings are control bindings [F20] | when added: an added connection, allowed by update [F4] |

## 9. Decisions that need the owner

1. **Q1 A start-up replay.** If K10 shows Director re-sending `ON` to a room's
   display after a restart: honour it (Control4 decides), or honour `OFF` and
   inputs but never wake a sleeping projector from a replay (a power cut at
   night would otherwise switch it on)? Recommended: the second, written down
   as a departure with its reason. **Answered 2026-12-03: yes** (his reply 4):
   asked whether to ignore an `ON` in the first 30 s after a controller restart
   while the projector is off, the owner said yes (departure D2,
   `GUARD_STARTUP_ON`). The guard stays, and v1's Q20 (keep or drop it) is
   answered: keep. The manual says the reason in plain words, and K10 may
   retire it (if Director never replays an `ON` at start the constant goes
   false in a later release, and he is told first, v1 V45). It stays a
   constant with no dealer property.
2. **Q2 Resuming a pending ON across a driver update (T3).** Recommended: yes,
   up to its deadline; never after a Director restart. **Answered 2026-12-03:
   yes**, the owner (his reply 10, "a very rare edge case, but yes", and his
   reply 20, "ok", to resuming only a power-on): an `ON` an update interrupted
   is finished, with both delays read again at the resume (PE2, PE7).
3. **Q3 The cutover sitting (6.2)** and **disarming per test sitting (M7)**:
   both need the room free; the gap of C2 to C4 is a few minutes. **Not
   answered by the answers of 2026-12-03; stands**: the owner says when the
   room is free, and nothing that switches the projector runs before.
4. **Q4 A projector found on after a controller start (L14):** fire the
   "Turned On Outside Control4" event (recommended: one event, the cause in
   Last Action), or a separate event? **Not asked; stands as recommended**:
   one event with the cause in Last Action; `power-timing-design.md` PE7 says
   what the build does when a start finds the projector on in the middle of a
   hold (Turned On Outside Control4 only if no `awol.intent` was found).

## 10. Case → automatic, offered, forbidden

| Case | A | O | F |
| --- | --- | --- | --- |
| L1 first add | status rows; read the address; a device with no address that is the project's only one searches and adopts the one eligible LTV-3500 Pro (2026-12-03) | `Find Projector`, `Use This Address` for several, another model or a password | choosing among several; any command |
| L2 update in place | close sockets; one read; report; resume T3's intent | — | re-sending the last command |
| L4 capability change | — | with the owner's reboot | — |
| L5, L6 proxy, connection, id, jit changes | — | — | always |
| L7 delete | close and stop | — | any command, a standby above all |
| L8 delete and re-add | the new device is armed and finds the projector again (CT5, 2026-12-03) | address, learn again, when it cannot | — |
| L9 second projector | runs alone; shared listener (X4) | — | `SINGLETON_ID` |
| L10 duplicate device | detect, report on both | the dealer deletes one | disabling either |
| L11 added while unreachable | backoff; learn MAC at first answer | MAC override | a guessed MAC |
| L12, L13 restart, reboot | one read; report; events only for a difference | — | commands at start |
| L14 power loss, projector on | report; the outside event | programming on it | switching it off or on by itself |
| L15, L16 restore, new controller | MAC from the property row; controller-address notice | — | — |
| L17 OS upgrade | log version | checklist again | — |
| L18 dev → release | ignore dev files | — | dev capabilities that differ |
| N1 address typed | identity read; MAC; status | — | commands before the identity read |
| N2 address property | read-only mirror | — | a second editable address |
| N3, N4 address changed | re-check before sending; keep the desired state; the changed address is pending until the projector answers there (persisted, 2026-12-03) | accept a new projector; `Use This Address` | queued commands to an unverified address; following or adopting while pending |
| N5 address cleared | stop, cancel with reason; the permanent stop: nothing searches or writes again (AF4, 2026-12-03) | `Find Projector`, then `Use This Address` | Wake-on-LAN without an address; re-adoption |
| N7 Director connects by itself | — | — | a static connection, if K1 shows it |
| N11 another device answers | nothing sent | accept it | adopting it |
| N12 driver moves the address | **yes** (2026-12-03): after an identity match, two ARP reads, the caps and the switch, on measured software only; logged | the dealer's typed address wins; `Use This Address` | on an announcement alone; while pending or cleared |
| R1–R10, R14 room commands | desired state; last command wins; confirm, then notify (the `ON` at the first contact plus the dealer's `Power On Delay (s)`, 2026-12-03) | — | ignoring an OFF; notifying a hoped-for state; sending `ON` before the evidence |
| R11 remote used | rows, variables, events; truthful notifications | room follows power (later, off by default) | driving rooms |
| R12 shared endpoint | obey each command | — | pathing logic in the driver |
| R16 unknown input id | refuse with reason | — | mapping to a default |
| R19 renamed | — | — | renaming |
| M1 both drivers live | detect; slow down; report | WS disarms | touching the stock device |
| M2–M4, M7–M9 cutover, going back | — | WS steps | — |
| M5 programming | — | WS re-aims | programming tools in the driver |
| M6 `<replaces>` | — | — | forever |
| T3 interrupted intent | resume after an update | — | resume after a restart |
| T4, T5 other store shapes | migrate; ignore unknown | — | deleting what is not understood |
| X3 UDP port taken | poll; retry the bind | — | taking the port |
| X4 two projectors | forward datagrams through the hub, dormant until AFK1 (2026-12-03) | `MAC Address Override` names the unit | taking another device's address or MAC |

## 11. What can never change after the first release

Fixed by the first build of the real driver that creates a device anywhere, the
house's or a scratch room's (see the paragraph that closes this section): a
later change corrupts the project, breaks the dealer's connections or
programming, or needs a reboot:

1. The driver file name `awol_projector.c4z` (Composer's update matches it
   [ASSUMED], and `GetDevicesByC4iName` keys on it [F21]).
2. The proxy type (`tv` or `projector`) and its binding id 5001 [F4].
3. Every connection's id, type, class and definition [F4]: 6001 (TCP, port
   4352, its flags; and whether 4660 is a second port, which route C makes
   unnecessary); the video inputs 1000 to 1003 (HDMI 1 to 3, AV) and any audio
   inputs paired with them (**amended 2026-12-06 by #68, the owner's decision:** 2.0 beta 5 removes the
   HDMI ones, 3000 to 3002, by an update, once, departure D7; AV In's 3003 stays; section 14.6); the audio output 4000, first at 4000 [F17]; the
   room connection 7000 [F17]. More connections may be added later, but one that changes a count in `<capabilities>` costs the reboot: the eARC output 4001 would move `audio_provider_count`, so it is declared now (decided 2026-12-03). That the projector's own audio can return to the owner's receiver through it is **ASSUMED**: only the receiver's model number is known, and nothing sourced says whether that model takes ARC or eARC or which of its outputs is the capable one; **K20** reads the receiver's side before the settling pull request (the Windows session reads the Denon driver's model string and connections in Composer; the owner reads the receiver's menu once, changing nothing) and H30 listens on that path, so a 4001 that cannot work is dropped before the first install (v1 V53; `c4-av-guidelines.md` A38). K20 and H30 also record whether the sound returns with CEC off and whether the receiver names eARC or ARC (two further points assumed from general knowledge: ARC is negotiated over CEC while the owner's rule is that nothing relies on CEC, and the AVR-X2600H may be ARC only); a return that works only with CEC on is a finding for the owner, not something the session enables (v1 V53 and section 11.5 win).
4. The table from input binding id to projector input (1000 to PJLink `INPT
   31`, and so on): programming and pathing name the binding id.
5. `<capabilities>` (in practice: each change needs the owner's reboot, F5). The audio frame (`has_audio`, the volume and mute flags, the audio counts) is chosen at the hardware session by the gate of `av-compliance-review.md` section 5.6, before the first install; so is whether the native `<power_delay>` and `<power_command_delay>` elements are declared (PTK2: adding `<config>` elements later is undocumented).
6. The tree icon of the first device [F28]: the declaration of the 16 and 32 px pair must be in the first build of the real driver that creates any device anywhere (a dev-loop scratch device, a beta or the house; **not** a probe, which is another driver: corrected 2026-12-03, `icons-design.md` I2, v1 V55), placeholder art allowed; the art itself may change by an update afterwards, so the owner's look at it (v1 Q15, open) never has to hold up the declaration.
7. The script's `jit` attribute [F4].
8. Event ids and names; variable order, names and types; conditional names,
   types and LIST items; command names, parameter names and LIST item strings;
   writable property names and types [F4, F26] (2026-12-03: three more, `Find And Follow Address`, a LIST of On and Off, and `Power On Delay (s)` and `Input Switch Delay (s)`, RANGED_INTEGERs of 0 to 120 and 0 to 60; the two delay properties ship only if PTK1 and PTK2 allow; in PTK1's third outcome, an unsafe or an unrun hold, `Power On Delay (s)` is replaced by `Powered On Delay (s)`, a RANGED_INTEGER of 0 to 120 that delays only the Powered On event, v1 V39). The ranges are frozen with the names: what a changed range does to a value already stored is undocumented. **PTK1** (can a proxy `ON` come late, up to N = 90) and **PTH2** (how long a cold boot takes, so how long the input window must be) are the checks that may still move 0 to 120 and 0 to 60 before the first install, and the settling pull request re-confirms both ranges against what they measured; `REPORT_DELAY_MAX_S` and `INPUT_DELAY_MAX_S` in `config.lua` are the same numbers and change in the same pull request.
9. The persisted keys and the schema version key, and v1's tolerance of
   unknown versions (T4, T5); `awol.address` (schema 1) joins them (decided
   2026-12-03).

**Which device freezes this frame, and what a scratch device costs**
(2026-12-03; the completeness critic's finding on the dev-loop check, settled
by v1 V55). The frame above is fixed by the first device **of the real driver**
that exists anywhere, not only the house's: the dev-loop check of v1 §11.4
creates one in a scratch room, and so would a beta. A probe never counts
(another driver). A build whose frame differs from the one a device was created
under then costs one of three things: a changed proxy is project corruption
[FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`, F4]; a
removed connection (3000 to 3003, if K13 fails after the device exists) is
forbidden [F4] (**amended 2026-12-06 by #68, the owner's decision:** 2.0 beta 5 removes 3000 to 3002 from the
house's device all the same, once, without K13, and the count change costs one reboot; section 14.6); a changed `<capabilities>` loads only after the owner's reboot
from System Manager [F5], which no Windows session can do. So **one rule
holds**, the contract's: **no build of the real driver is installed on the
controller until the settling pull request**, because everything that freezes
the frame (K12 the proxy, K13 the connections, K19 and the audio gate the
capabilities, PTK1 and PTK2 the `<config>` elements and the writable
properties, K17 the icon declaration) is measured with probe drivers, which are
separate drivers and need no reboot. The first real device, the dev-loop check's
scratch device, is therefore created under the settled frame, icon pair
included, and the same frame goes into the first beta, so no frame ever changes
under a device. That scratch device is **deleted at the end of every sitting and
never becomes the house device** (it carries the fake's MAC override and
persisted state; the house device is the first beta's, added in the cutover).
Under this rule no installed device's `<capabilities>` ever changes, so nothing
in the order needs the owner's reboot: address-follow's AQ4 ("the first
install's capability change needs one anyway") is withdrawn (v1 V55, V64), and
K3r and K10 simply ride with the owner's next reboot, whenever that is and for
whatever reason; no step of the session waits for it.

Free to change: actions, read-only rows, descriptions, the documentation.

## 12. Composer checks that remain

Each is one short sitting, nothing waits more than a minute, and nothing sends
a packet to the projector except K11's one-line reads. "Probe package" means a
throwaway driver with its own file and driver name, never the real file's
[MF `edge-cases-control4.md` D27], added to a scratch room and deleted
afterwards; WS backs the project up first and compares the item count and
bindings afterwards, as the Hue probes P11 and P12 did [HUE #557]. Standing
approval covers every step; the briefs say so.

| # | Question | Exact steps | Changes the owner's project? |
| --- | --- | --- | --- |
| K1 | Does Director ever connect a static connection whose three flags are False? | The VM runs a listener on TCP 4352 that logs every connection with its time. WS installs probe package `awol_probe_net.c4z` (static 6001, TCP 4352, flags False, suppress True; Lua prints every callback), adds it to a scratch room, sets 6001 to 192.0.2.7, waits 60 s, opens Tools ▸ Network Tools and reads the row, updates the package in place, waits 60 s, clears the address, deletes the device. Expected: the VM logs no connection at all. Also read the Lua Output pane for OnNetworkBindingChanged and OnConnectionStatusChanged | adds and deletes one device and a scratch room |
| K2 | How does a transaction close? | Same probe, actions "Route A" (`NetConnect`, send a line, `NetDisconnect` from a 1 ms timer; then once from inside `ReceivedFromNetwork`) and "Route C" (`CreateTCPClient`, write, `Close`), both at the VM listener. The VM records the time of each FIN. Then `SetBindingStatus(6001, "online")` and Network Tools read | as K1 (same sitting) |
| K3 | What does an address change send, and does a driver's own address write stick? | Same probe: change the address A → B on the Network page (log the callbacks); run "Set Address" (`SetBindingAddress` to C), then read the Network page, update in place, read again | as K1 |
| K4 | What does a display endpoint receive from a room? | Probe package `awol_probe_tv.c4z` with the chosen proxy, as Example Probe Room's Video End Point, generic IR source drivers bound to its HDMI 1 and 2 (as Hue P9). Log every `ReceivedFromProxy` with ms: pick source A, pick B, a Listen source, Room Off, Room Off again, A then Room Off within 3 s. **K4b:** a second scratch room with the same probe as its endpoint: A in room 1, B in room 2, Room Off in room 1 | adds and deletes devices and two scratch rooms |
| K5 | Does an unsolicited notification change a room? | With K4's room on, the probe sends `OFF`, then `ON`, then `INPUT_CHANGED {INPUT=1001}` from actions; it logs the room's variables 1000 and 1010 through a listener; WS reads the room and Navigator's Devices list | as K4 |
| K6 | Endpoints when a second TV device arrives; moves; one output to two inputs | In K4's room (probe as endpoint) add a second probe: read the room's Video End Point and Video Audio End Point before and after. Move the second probe to another scratch room: read its connections. Try to bind one source output to both probes' HDMI 1 (read what Composer allows; Cancel if it asks) | as K4 |
| K7 | What does the stock device look like today? | Read-only on the house: the stock device's Connections ▸ Network row (address, state), the row's right-click menu (read, Escape), Tools ▸ Network Tools (its colour), its properties, Copy All of every script that names it | no |
| K8 | Can our driver see another device's connection to the projector? | In K1's probe, action "List Connections": `GetNetworkConnections()` printed (device ids, binding ids, addresses, states), with the stock device in the project | no (the probe's own sitting) |
| K9 | Can a driver listen on UDP 4352? | In K1's probe, action "Bind 4352": `CreateServer(4352, "\r", true)` result and error, `PortInUse(4352)`; the VM sends one test datagram to the controller's 4352 (a packet to the controller, not to the projector; not on a night with the no-packet rule); the probe prints sender and data; update in place and bind again | as K1 |
| K10 | What happens at a Director start? (parked to the owner's next controller reboot; blocks nothing) | Our dev build or the K4 probe logs every `ReceivedFromProxy`, OnNetworkBindingChanged and the boot id from the first instant; afterwards WS reads the proxy's power display and the room | no |
| K11 | Does disarming the stock device free the port? | In a sitting with the room free: the VM times one greeting (connect, read, close) at 10.0.2.160:4352; WS clears the stock 6001 address; the VM times three more greetings a minute apart; WS restores the address with Set (R00 hardware test 4) | yes, reversibly (one Set each way) |
| K12 | `tv` or `projector`? (R05 probe P1) | Two probe packages, one per proxy, in the same scratch room as K4: Composer's device, programming and room views; Navigator's Watch and Devices | as K4 |

**Checks added or changed on 2026-12-03** (the list, with the rows each
settles, is in [`c4-av-guidelines.md`](c4-av-guidelines.md) section 5.1; the
steps are in the contracts' sections 13 and 10 and in
[`../tools/probes/README.md`](../tools/probes/README.md)):

- **K3 is run on two shapes**, `awol_probe_net` and the proxy-shaped
  `awol_probe_tv` (proxy 5001 plus static 6001, the real driver's shape), and
  asks (a) what an edit sends, (b) whether a driver's write on an addressed
  binding is tracked by `GetDeviceMAC` and is nil for an address with no host,
  (c) survival of an update, (d) an unaddressed binding and the
  write-clear-write cycle, (e) Composer's stale copy, (f) a dynamic binding
  for ARP before the write (parked), (g) the cost of omitting `NetConnect`;
  K3r waits for the owner's next controller reboot with K10. It sets
  `MEASURED_OS` only if both shapes agree.
- **K8 and K9a to c** are strengthened (listing the driver's devices by both
  file-name spellings; a second bind on UDP 4352, `DestroyServer` freeing it,
  a datagram arriving whole), and **K16** (does `SendBroadcast` reach UDP
  4352) is a hard dependency of every search. **AFK1** (messages between two
  devices of one file) decides the hub.
- **PTK1** (a late proxy `ON`, a Room Off inside the hold) and **PTK2** (the
  native power-delay elements) decide which delay properties ship; **K4**
  also logs the `SET_INPUT` key spelling, `CONNECT_OUTPUT` and a source pick
  while Director believes a turned-off projector on; **K12** also reads the
  room's default video end point; **K13** runs on both audio frames; **K17**
  (the icon probe) and **K19** (the audio probe against the fallback probe in
  four scratch rooms) are new, and so is **K20** (the receiver's side of the
  eARC output 4001: a read in Composer and of the receiver's menu, nothing
  changed).
- The probe packages are built as variants of one source with a declared
  difference each (the audio frame, the fallback frame, the icons, the power
  delay, the net probe). A probe is a new driver, so installing one needs no
  controller reboot; a reboot is needed only when an installed package's
  capabilities change.

## 13. Design rules that follow

1. **Director never opens TCP 4352 for us.** `auto_connect`,
   `keep_connection` and `monitor_connection` False, connection events
   suppressed; the driver opens and closes every connection itself (route C
   unless K1 and K2 say otherwise); one line per connection; close from a
   timer, never inside a network callback; a deadline on every step; at most
   one transaction per projector at a time.
2. **One place for the address:** the Network page. A read-only row mirrors
   it; the driver writes it only under the projector side's follow policy,
   logged, and the dealer's next typed value wins. (Decided 2026-12-03,
   `address-follow-design.md` AF1 to AF14: a typed address is pending until
   the projector answers there, clearing it is the permanent stop, and
   `Find And Follow Address` turns the feature off.)
3. **The device is the identity; never delete to fix.** The learned MAC is
   persisted and mirrored in a read-only row, so restores, reboots and
   updates still wake the projector.
4. **Control4 decides power and inputs; the driver makes them land.** A
   desired state, the last command wins, duplicates fold, an `OFF` during a
   boot waits until it can land, a failure past its deadline is reported.
5. **Notify the truth only.** `ON`, `OFF` and `INPUT_CHANGED` after a
   confirming read, at start-up once, and after a change at the remote; never
   a hoped-for state. (2026-12-03: the `ON` for a Control4 power-on may be held
   by the dealer's `Power On Delay (s)`, never sent early.)
6. **Nothing commands the projector by itself:** not at add, start-up,
   restore, update (beyond T3's bounded resume), address change or delete.
7. **Rooms are never driven by the driver.** Following the projector's power
   into a room is a later, opt-in, dealer-chosen setting; until then,
   programming on the driver's events.
8. **Other devices are read, never changed.** No `<replaces>`; the driver
   never clears, rebinds or deletes the stock device; it detects and reports,
   and WS does the Composer work.
9. **Freeze the release-1 frame** of section 11 before the first device of the
   real driver exists anywhere (a dev-loop scratch device included, section 11's
   closing paragraph), and keep v1's programming set small.
10. **Survive every restart quietly:** variables from persisted values,
    events only for real differences, a schema-versioned store that tolerates
    older and newer shapes, a generation number on every callback.
11. **The UDP listener is shared and fails soft:** one per controller,
    forwarding to sibling devices, polling as the baseline, never fighting
    another driver for the port. (2026-12-03: the hub is built and dormant
    until AFK1; a search also needs K16.)
12. **Every UNKNOWN above is settled by a check in section 12 before the
    contract relies on it;** K1, K2, K4 and K11 come first, because the
    transport and the cutover rest on them.

## 14. Decided on 2026-12-03, and the cases that came with it

This section says what was decided for each case of this note that the
contracts changed, and indexes the cases they added, so that this note stays
the one place that lists every Control4-side case. The contracts hold the full
rows; here only the class is kept: **A** automatic, **O** offered (one click),
**F** forbidden without a click. The projector-side cases of the same
contracts are indexed in [`edge-cases-projector.md`](edge-cases-projector.md)
section 12. Marks and short names are those of "Sources and markers"; PT,
AF, AR and IC are the four contracts (`power-timing-design.md`,
`address-follow-design.md`, `av-compliance-review.md`, `icons-design.md`),
whose rows are cited by their own ids.

### 14.1 The owner's answers that reach this note

The reply numbers are those of his twenty replies of 2026-12-03 in
[`v1-design.md`](v1-design.md) section 13.1.

| Answer of 2026-12-03 | Where it lands |
| --- | --- |
| Reply 3: the recommendation (Control4 told the projector is on at its first answer, the question's wording) is ok, "but there needs to be a way to manually set a delay to show power on in the driver in case there are sequencing issues when powering up other devices in the chain" | PT1 to PT4: the proxy `ON` at the first contact plus `Power On Delay (s)` for a Control4 `ON`; "What is safe to tell Director" above; R1, R3, R6 and R8 keep their rows with that timing. That the delay holds only that notification is the design's reading of his words, put to him in chat as v1's Q14 (on 2026-12-03 at 09:29 and 10:08 UTC; no reply) |
| Reply 9 (he began "I don't understand this question"; the question was explained again in chat at 06:22 and put again in plain words at 10:41 UTC, and he has not replied, so what follows is read, not answered): "Laser goes on when a video zone is invoked in the navigator and the chain of equipment power on is handled by normal control4 orchestration. we need to get the delays perfect or better yet poll until we know power is [on], know how long to wait after that until an HDMI switch will reliably switch" | PT5 to PT7: a readiness ladder with a recorder, the input switched only after a read says it must be, `Input Switch Delay (s)`, a timing row for dealers; the receiver's HDMI timing stays Control4 programming (R2 stands: no dependency on the receiver). Built for the first of two readings of "an HDMI switch" (the projector's own input select; the receiver's output coming up is the other, v1's Q14 (c), open) |
| Replies 4, 10 and 20: ignore an `ON` in the first 30 s after a controller restart while the projector is off: yes (4). Finish an `ON` an update interrupted: yes, "a very rare edge case" (10); only a power-on resumes: ok (20) | Q1 and Q2 of section 9 (departure D2; T3) |
| Reply 11: discover the address by itself, and "make it follow IP address if it changes" | L1, L8 to L11, N1 to N12, X3, X4 as below; CT1 to CT17 and MD1 to MD10 |
| Reply 8: the goal is never to use IR; the only emitter near the projector is on a satellite EA3 controller | X8 stands: no IR in v1; decided only if H7 shows no network power-on, and an IR connection that changes no count needs no reboot |
| Reply 13: "thats fine" to the `tv` proxy unless the Composer check shows otherwise (the question's wording; he also asked how the proxies differ). Reply 14: documented APIs only for OS 4.x. Reply 12: refuse other AWOL lines. Picture presets out of v1 is the contract's own default (not on the numbered list) | K12 still decides the proxy before the first device; L17 stands (nothing 3.3.1 or later is used); P7 stands |
| Reply 17: "should be fully AV compliant to C4 best practices"; reply 1 and its later update: the icon brief | the capability frame and its gate (section 11 above), and the icon declaration (F28, section 11) |
| Replies 5, 6 and 7, and the read-only probe: the unit showed HDMI 2 (reply 5; the probe's `INPT ?` answered 32); the receiver is a Denon AVR-X2600H (reply 6) and feeds the projector's HDMI 2 (reply 5, and his answer to the coordinator's first questions, 2026-12-02 evening, item 4, which puts the projector on the receiver's primary output); no PJLink password (reply 7: the password test is skipped; the probe's greeting was `PJLINK 0`, so none is set) | UNIT: 32 is HDMI 2; the house is a receiver room, which K19 must reproduce; the password path stays built and tested against the fake |

### 14.2 The decision for each case that changed

| EC id | Decision |
| --- | --- |
| L1 | **A**: late init reads the binding; an empty `Find And Follow Address` reads On; a device with no address that has never held one is armed and searches (the ladder: 5 s, 60 s, 2, 5, 10 min, then every 15 min); it adopts the one eligible LTV-3500 Pro that answers when it is the project's only device of the driver. **F**: any command or Wake-on-LAN at add; choosing among several (CT1, DS1, DS4, DS11) |
| L2, L12, L13 | **A**: as written, plus: `OnDriverDestroyed` cancels the searches and any open lookup of a sibling and sends the hub's goodbye first; at late init the address record is reconciled (a half-done write is confirmed or undone, the ladder restarts from its first step, the follow caps and any pending address survive). The 30 s start-up guard (D2) stands (CT2, CT3, AF9) |
| L8 | **A**: the new device is armed and finds the projector again; the loss of programming and bindings is unchanged, so the manual still says never delete to fix (CT5) |
| L9, L10 | **O**: with two or more devices nothing is adopted by itself (a typed `MAC Address Override` names the unit); **F**: adopting an address or MAC another device of the driver holds; the second device of one projector says it is claimed (DS6, MD1, MD2) |
| L11 | **A**: no address and a projector asleep: the ladder and the projector's own `%2LKUP` at its boot find it; Status says why; **O**: `MAC Address Override` (DS2) |
| L15, L16 | **A**: `ever` and `pending` are read back from the read-only `Projector Address` row when a restore loses the store, so a stopped device stays stopped and a pending address stays pending; the follow caps and the adopted mark are lost, which is benign. After a replacement controller the search and any adoption anchor on the new controller's /24 (CT6, CT7, AF28) |
| N1 | **A**, unchanged: a typed address is the dealer's edit |
| N3, N4 | **A**: an address the driver did not write is a dealer edit and is **pending** until the stored projector answers there or the dealer clicks `Use This Address` or clears it; no follow, adoption or search to find a move meanwhile; pending is persisted; a dealer who types the old address back after a follow is not followed again; the driver's decisions wait 2 s after a callback and read the binding, never the callback's argument, because the SDK does not say what an edit from one address to another sends (CT11, FW4 to FW6) |
| N5 | **F**: re-adoption and any search: clearing the address is the permanent stop; **O**: `Find Projector`, then `Use This Address` (AF4, DS13) |
| N6 | **F**: following and adoption for a hostname, which tracks a move by itself (FW28) |
| N9 | **A**: `SetBindingStatus` online after the confirming exchange; the Network page showing a driver-written address after a refresh is a condition for enabling writes (CT14) |
| N11 | **A**: nothing sent; one search for the stored MAC per held episode, and a follow if it is found elsewhere and the gates pass (FW3). **O**: accept it. **F**: adopting it |
| N12 | **A**, decided yes: one function, `write_binding`, is the only caller of `SetBindingAddress`; it re-reads the binding first, runs only at a quiet point, calls no `NetConnect` (departure AF-D1) and is confirmed by ARP, twice, equal to the stored MAC, or undone. Five outcomes for a write that does not stick or is not tracked (AF10); the automatic writes run only on controller software K3 measured and ship off until it has |
| X3, X4 | **A**: as written; X4 is the hub, dormant until AFK1 (MD3 to MD10) |

### 14.3 Cases added by `address-follow-design.md`

| Ids | Case | Class and decision |
| --- | --- | --- |
| CT1, CT5 | A device is added; deleted and added again | **A**: armed, searches, adopts under the gates; nothing that changes the projector is sent |
| CT2, CT3, CT4, CT16 | An update in place; a Director restart or controller boot; the device is deleted; stale callbacks after an update | **A**: sockets, searches and lookups closed; a generation number on every callback; the record reconciled at late init; on delete the goodbye goes to the siblings and nothing goes to the projector |
| CT6, CT7, CT9, CT10 | A backup restored; a replacement controller; `MAC Address Override` edited; the switch toggled | **A**: flags read back from the address row; the new controller's /24 anchors a search and Attention `controller_moved` stands; the follower's target MAC follows the override; Off cancels what has not been written and On re-arms from the record |
| CT8 | The stock device is armed | **A**: reads at a candidate are slow, never wrong, and nothing touches the stock device; the cutover still says to type the address |
| CT11, CT12, CT13, CT14 | An edit that arrives as false then true or not at all; the driver's own write raising `OnNetworkBindingChanged`; Composer's stale copy putting the old address back; the Network page and Network Tools | **A**: read the binding after 2 s; the driver's own write updates `known` first so its own callback does nothing; until K3e shows a revert a change back is a dealer's edit with neutral text ("the address was changed to X at 21:02", never "you typed"), and if a short-window revert is measured the write is re-applied once; `SetBindingStatus` follows the confirming exchange |
| CT15 | OS 4.x or any controller build K3 did not measure | **A**: search, reads, offers and the click work; the automatic writes are off (`MEASURED_OS`) and Status says so |
| CT17 | Programming, Navigators and rooms | **A**: nothing changes when the address does; a follow decided before silence is announced shows nothing, one that lands later shows as the outage and return the power events already show. **F**: driving a room |
| MD1, MD2, MD9 | Two devices, two projectors; two devices, one projector; a device added to a house that has a hub | **O** and **A**: both offered, nothing adopted by itself; the second device of one projector finds it claimed; the new device subscribes and only offers |
| MD3, MD4, MD10 | The hub election; the hub's device deleted, updated or restarted; two devices both binding UDP 4352 | **A**: the first successful bind is the hub; the goodbye tells subscribers at once, each retries the bind after 2 s, 10 s and 60 s; the device with the higher id gives up the role, and if K9a shows both binds succeed `SHARE_UDP` stays false |
| MD5, MD6, MD7 | A sibling silent or disabled; messages cannot be delivered (AFK1 fails); another driver holds UDP 4352 | **A**: adoption is unaffected, a follow's sibling check is skipped with a log line and ARP stands; a device that cannot bind polls and does no automatic address work (v1 behaviour); one bind attempt at each start and hourly. **F**: taking the port from another driver |
| MD8 | Two projectors swap addresses | **A**: a sibling whose own check says it is at a wrong address does not hold it, so both follow, bounded by the caps |

### 14.4 Cases added by `power-timing-design.md` (Control4 side)

The delays are properties, so the cases are about their values and about what
Director does with a held `ON`.

| Ids | Case | Class and decision |
| --- | --- | --- |
| PE1 | A fresh device's properties are empty at first init, or hold a non-number | **A**: both delays read as 0; a number out of range clamps and a decimal floors; the value is logged |
| PE2 | The dealer changes a delay during a boot | **A**: both delays are read once, when the `ON` is received, and kept in the intent; the next `ON` uses the new ones; an `ON` resumed after an update reads them at the resume |
| PE3 | An update adds these properties to a device installed earlier | **A**: allowed (F4). ASSUMED: no reboot, and the new rows read as empty or their defaults; the first update after the first install checks it and notes whether "Restart Director?" appears |
| PE4, PE5, PE6 | Silence is confirmed while a hold is pending; a Control4 `OFF` arrives during one; a second `ON` or a `SET_INPUT` arrives during one | **A**: the hold is cancelled and Control4 was never told `ON`; an `OFF` cancels it at receipt; a second `ON` or a `SET_INPUT` folds into the running `ON` (PT12). **UNKNOWN (PTK1)**: if Director believes the device off because its `ON` was held it may skip the `OFF`, leaving the projector on with the room off; that risk is why PTK1 gates the property, and a withheld property is replaced by a delay on the Powered On event alone, which cannot cause it (v1 V39) |
| PE7, PE28 | A Director start, a controller reboot or an update while a hold is pending | **A**: the timers die; at late init the projector found on gets no hold (the proxy `ON` goes at once); an update resumes the `ON` and reads the delays then; the hold is shortened by the restart, which is written down as rare |
| PE8, PE27 | The address changes or is cleared while a hold or the input sequence runs | **A**: a follow that keeps WAKING or BOOTING keeps the hold, the stage marks and the Wake-on-LAN time base; a dealer edit or a clear cancels the hold and the input sequence |
| PE22, PE23 | Two devices of the driver; a project restore | **A**: each has its own delays, stages and row; the properties come back with the project and the timing row is reset at late init |

### 14.5 Capability frame, audio and icon (Control4 side)

| Item | Decision |
| --- | --- |
| The audio frame | **Gate** (H30, H31, K19, K13): the audio frame (`has_audio`, up/down volume, toggle mute, discrete mute; never discrete volume) is built dormant and declared only if the gate passes; otherwise the fallback frame ships and volume and mute are refused as in v1. A property cannot gate a capability, and Control4's own switch is the dealer's (the room's audio end point); a soundbar, Speaker Point or amplifier room where the projector becomes the end point costs one dealer click, written in the manual (AR section 5.6) |
| Connections | Room 7000 keeps all three classes in both frames; the audio inputs 3000 to 3003 stay only if K13 shows Composer accepts and routes them on both frames (**amended 2026-12-06 by #68, the owner's decision:** 3000 to 3002 are removed in 2.0 beta 5 without K13; 3003 stays, pending K13; section 14.6); the eARC output 4001 is declared now, because the receiver feeds the projector's HDMI 2, the eARC port, and adding it later would cost a reboot; that audio can return to that receiver through it is ASSUMED (section 11, item 3), and K20 and H30 check it before the first install; they also record whether the sound returns with CEC off and whether the receiver names eARC or ARC, and a return that works only with CEC on is a finding for the owner, not something the session enables (v1 V53 and section 11.5 win) |
| The `tv` proxy | Kept; K12 may overturn it only by showing that `projector` gives Composer or Navigator something the owner values and costs nothing (AR section 4.6) |
| The icon | The 16 and 32 px pair is declared in the header and on proxy 5001 in the first build of the real driver that creates a device anywhere (a dev-loop scratch device and a beta included); of the probes only `awol_probe_icons` declares it, so the two K12 probes stay the control of K17; the Navigator set (70 to 1024 px) is designed and tested but not shipped, and `navigator_display_option` not declared, until K17 shows a display proxy uses it (declaring it later costs a reboot) |
| The frame and the first device | The frame of section 11 is fixed by the first device of the real driver anywhere, a dev-loop scratch device included. The contract's rule (v1 V55): no build of the real driver is installed before the settling pull request, the frame being measured with probe drivers; the scratch device is created under the settled frame, deleted at the end of every sitting and never becomes the house device; so no capability change ever lands on an installed device and no reboot is scheduled (AQ4's remark is withdrawn). **Amended 2026-12-06 by #68, the owner's decision:** 2.0 beta 5 lowers `audio_consumer_count` from 4 to 1 under the house's device, so its install costs one reboot from System Manager (section 14.6). The two writable delay ranges stay open to PTK1 and PTH2 until the first install |
| Documentation | The manual is rewritten once for all four contracts; every statement that waits on a check carries a `PENDING` marker removed by the pull request that settles the check |

### 14.6 The HDMI audio inputs removed (2026-12-06, #68)

The owner asked on 2026-12-06 to remove the three HDMI audio inputs, since HDMI carries the picture and the
sound, and decided to skip the probe round planned first, since nothing in the house project is bound to them.
[`hdmi-audio-design.md`](hdmi-audio-design.md) is the contract; its cases HL1 to HL7 decide each lifecycle case, and win where
they differ from this note. In short:

| Case | Decision |
| --- | --- |
| HL1 The house's device, nothing bound to 3000 to 3002, updated in place to beta 5 | **A**: the update removes them; the reboot for the count is the owner's; the install round reads Connections before and after (HK1, checklist steps 75 to 77) |
| HL2 A project elsewhere with a source's audio bound on 3000 to 3002 | **F** for the driver, which never makes or changes a binding. What Director does with the binding is undocumented [ASSUMED]; the dealer binds the video only (the HDMI input carries the sound) and removes a stale binding; `SET_INPUT` takes the old ids as HDMI 1 to 3 |
| HL3 A backup from before the update, restored | **F**: nothing automatic; either it is HL1 or HL2 again, and the aliases keep source picks working |
| HL4 A downgrade to beta 4 | Allowed, on the dealer's click: the inputs come back empty, an add, which F4 allows; the count change costs a reboot again |
| HL5 A new device of beta 5 or later | **A**: 3003 is its only audio input |
| HL6 A 1.0 device moved by the cutover, with audio bound on its HDMI audio input | **F**: that binding has no counterpart; the manual's "Moving from 1.0" step 5 moves the HDMI output only |
| HL7 A programming line or a path that names a removed id | **A**: the alias selects the HDMI input |
