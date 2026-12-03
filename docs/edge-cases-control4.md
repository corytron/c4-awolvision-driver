# Control4-side edge cases: the AWOL projector driver

> **Research for the v1 contract, 2026-12-02. Read-only desk research:** no
> packet was sent to any device and nothing in the owner's project was
> touched. This note covers what Director, Composer Pro, the project, the
> rooms and the Navigators do around the driver over the life of the system,
> and the move from AWOL's own driver. The projector and network side (the
> unit's standby states, its address, factory reset, firmware, its menu
> switches) is a sibling document written in parallel. Every decision here is
> a proposal; the v1 contract decides.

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
| F4 | An update may not add, remove or retype a proxy (project corruption; a new driver file instead); connections may only be added, never removed or redefined; events and commands are never removed and event ids never change; variables are never removed, renamed, retyped or renumbered; properties may be added and removed but not retyped. PUC Lua to LuaJIT (or back) loses properties and state for a while; LuaJIT to LuaJIT tries to reuse the same driver instance. | [FUND 14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md] |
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
| F28 | A fresh device's property table is empty at its first init (a blank Driver Version was seen). A proxy device's tree icon is fixed when the device is created. | [HUE `composer-remote.md` "History" (rounds 24 to 29); MF `edge-cases-control4.md` F28, from HUE `design.md` "Composer Pro 3.4.2 UI"] |

Two facts matter most. **Nothing on the owner's controller has ever been
measured about a static network connection:** neither the Hue drivers nor the
Modern Forms driver declare one (their network connections are dynamic or
absent), so every static-binding behaviour below is UNKNOWN until K1 to K3.
And **nothing has been measured for a display endpoint:** F16 is an AV switch.

## 2. Driver lifecycle

| # | Case | Director and Composer | Callbacks, in order | What survives | Driver: A / O / F | Dealer sees |
| --- | --- | --- | --- | --- | --- | --- |
| L1 | First add to a project | KNOWN: the proxy device is made once, now [FUND 14/_2]; the property table is empty at first init [F28]; Composer autobinds room connection 7000 for a TV driver [F17]. UNKNOWN (K6): whether adding a TV-proxy device to a room that already has a Video End Point (the stock projector) moves the endpoint to the new device. | OnDriverInit(`DIT_ADDING`) → OnDriverLateInit(`DIT_ADDING`) [F1]. No OnNetworkBindingChanged until 6001 is addressed; no OnBindingChanged for the room or HDMI bindings [F20]. | — | A: AddVariable in init; Driver Version and the status rows at late init; read `GetBindingAddress(6001)`; with no address, contact nothing. F: choosing a projector by itself, even the only one a search finds; any command or Wake-on-LAN. O: the projector side's discovery offer. | Status "No address: identify the projector under Connections ▸ Network (TCP 4352)" |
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
| N12 | The driver moves the address itself (if the projector side's address-follow policy allows it) | KNOWN: allowed on a static connection [F9]. UNKNOWN (K3): whether that write is saved in the project and shown on the Network page, and survives a restart | — | A only as the projector side's policy allows, after an identity match; Last Action names old and new; the dealer's next typed address wins. F: moving it on an announcement alone | Last Action "Followed the projector from 10.0.2.160 to 10.0.2.161" |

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
| T3 | A Wake-on-LAN retry, or the wait after it, interrupted by an update | killed [F2] | A: a pending ON (or input) intent is persisted when received with its deadline; after `DIT_UPDATING` it is resumed until that deadline (the update came in the middle of a person's command). After `DIT_STARTUP` it is dropped with Last Action (a restart may come minutes after the command, perhaps after a power cut) |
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
| X4 | Two devices of this driver (two projectors) | one listener per controller | A: the first device to bind forwards each datagram to the sibling whose address sent it (`SendToDevice`, unconfirmed [API 32_serial_network_device/_19-SendToDevice.md]); the others poll and show which device listens. If the owner device is deleted, another binds at its next attempt |
| X5 | Wake-on-LAN from the primary controller | KNOWN: local network only [F12] | A: a wake that gets no answer by its deadline is reported with the likely causes (another subnet or VLAN, Wi-Fi, Wake-on-LAN off in the menu). O: the documentation's network requirements |
| X6 | Two Control4 projects or controllers on one LAN commanding the projector | not detectable [MF `edge-cases-control4.md` D11] | per-transaction connections keep both working; the manual warns |
| X7 | Remote access (the app away from home) | ASSUMED: commands reach Director as local ones do | nothing special; the driver itself never uses the internet |
| X8 | An IR fallback on a secondary controller's port (later, not v1) | IR bindings are control bindings [F20] | when added: an added connection, allowed by update [F4] |

## 9. Decisions that need the owner

1. **Q1 A start-up replay.** If K10 shows Director re-sending `ON` to a room's
   display after a restart: honour it (Control4 decides), or honour `OFF` and
   inputs but never wake a sleeping projector from a replay (a power cut at
   night would otherwise switch it on)? Recommended: the second, written down
   as a departure with its reason.
2. **Q2 Resuming a pending ON across a driver update (T3).** Recommended: yes,
   up to its deadline; never after a Director restart.
3. **Q3 The cutover sitting (6.2)** and **disarming per test sitting (M7)**:
   both need the room free; the gap of C2 to C4 is a few minutes.
4. **Q4 A projector found on after a controller start (L14):** fire the
   "Turned On Outside Control4" event (recommended: one event, the cause in
   Last Action), or a separate event?

## 10. Case → automatic, offered, forbidden

| Case | A | O | F |
| --- | --- | --- | --- |
| L1 first add | status rows; read the address | discovery offer (projector side) | choosing a projector; any command |
| L2 update in place | close sockets; one read; report; resume T3's intent | — | re-sending the last command |
| L4 capability change | — | with the owner's reboot | — |
| L5, L6 proxy, connection, id, jit changes | — | — | always |
| L7 delete | close and stop | — | any command, a standby above all |
| L8 delete and re-add | — | address, learn again | — |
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
| N3, N4 address changed | re-check before sending; keep the desired state | accept a new projector | queued commands to an unverified address |
| N5 address cleared | stop, cancel with reason | — | Wake-on-LAN without an address |
| N7 Director connects by itself | — | — | a static connection, if K1 shows it |
| N11 another device answers | nothing sent | accept it | adopting it |
| N12 driver moves the address | per the projector side's policy, logged | the dealer's typed address wins | on an announcement alone |
| R1–R10, R14 room commands | desired state; last command wins; confirm, then notify | — | ignoring an OFF; notifying a hoped-for state |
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
| X4 two projectors | forward datagrams | — | — |

## 11. What can never change after the first release

Fixed by the first build that creates a device on the house (a later change
corrupts the project, breaks the dealer's connections or programming, or needs
a reboot):

1. The driver file name `awol_projector.c4z` (Composer's update matches it
   [ASSUMED], and `GetDevicesByC4iName` keys on it [F21]).
2. The proxy type (`tv` or `projector`) and its binding id 5001 [F4].
3. Every connection's id, type, class and definition [F4]: 6001 (TCP, port
   4352, its flags; and whether 4660 is a second port, which route C makes
   unnecessary); the video inputs 1000 to 1003 (HDMI 1 to 3, AV) and any audio
   inputs paired with them; the audio output 4000, first at 4000 [F17]; the
   room connection 7000 [F17]. More connections may be added later.
4. The table from input binding id to projector input (1000 to PJLink `INPT
   31`, and so on): programming and pathing name the binding id.
5. `<capabilities>` (in practice: each change needs the owner's reboot, F5).
6. The tree icon of the first device [F28].
7. The script's `jit` attribute [F4].
8. Event ids and names; variable order, names and types; conditional names,
   types and LIST items; command names, parameter names and LIST item strings;
   writable property names and types [F4, F26].
9. The persisted keys and the schema version key, and v1's tolerance of
   unknown versions (T4, T5).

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

## 13. Design rules that follow

1. **Director never opens TCP 4352 for us.** `auto_connect`,
   `keep_connection` and `monitor_connection` False, connection events
   suppressed; the driver opens and closes every connection itself (route C
   unless K1 and K2 say otherwise); one line per connection; close from a
   timer, never inside a network callback; a deadline on every step; at most
   one transaction per projector at a time.
2. **One place for the address:** the Network page. A read-only row mirrors
   it; the driver writes it only under the projector side's follow policy,
   logged, and the dealer's next typed value wins.
3. **The device is the identity; never delete to fix.** The learned MAC is
   persisted and mirrored in a read-only row, so restores, reboots and
   updates still wake the projector.
4. **Control4 decides power and inputs; the driver makes them land.** A
   desired state, the last command wins, duplicates fold, an `OFF` during a
   boot waits until it can land, a failure past its deadline is reported.
5. **Notify the truth only.** `ON`, `OFF` and `INPUT_CHANGED` after a
   confirming read, at start-up once, and after a change at the remote; never
   a hoped-for state.
6. **Nothing commands the projector by itself:** not at add, start-up,
   restore, update (beyond T3's bounded resume), address change or delete.
7. **Rooms are never driven by the driver.** Following the projector's power
   into a room is a later, opt-in, dealer-chosen setting; until then,
   programming on the driver's events.
8. **Other devices are read, never changed.** No `<replaces>`; the driver
   never clears, rebinds or deletes the stock device; it detects and reports,
   and WS does the Composer work.
9. **Freeze the release-1 frame** of section 11 before the first device
   exists on the house, and keep v1's programming set small.
10. **Survive every restart quietly:** variables from persisted values,
    events only for real differences, a schema-versioned store that tolerates
    older and newer shapes, a generation number on every callback.
11. **The UDP listener is shared and fails soft:** one per controller,
    forwarding to sibling devices, polling as the baseline, never fighting
    another driver for the port.
12. **Every UNKNOWN above is settled by a check in section 12 before the
    contract relies on it;** K1, K2, K4 and K11 come first, because the
    transport and the cutover rest on them.
