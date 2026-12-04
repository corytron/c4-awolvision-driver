# 10 · From the tv-proxy device to a projector-proxy device: lifecycle edge cases

> **Research note for issue #42, 2026-12-04. Read-only desk research.** Nothing
> was sent to the projector, the controller or Composer, and no file but this one
> was written. The note lists what can go wrong when the house's tv-proxy device
> is replaced by a device of a new projector-proxy driver, and over the years in
> which both drivers exist. It covers both sides, Control4 and the projector. For
> each case it proposes what is **A** (automatic: the driver or the tooling does
> it), **O** (offered: one click, by the dealer or the Windows session) or **F**
> (forbidden without the owner's click; some rows: never). The contract for #42
> decides.
>
> It does not repeat the edge-case notes. It cites them by id and adds what is new
> because the device being replaced runs **our own** driver, not AWOL's:
> [`../edge-cases-control4.md`](../edge-cases-control4.md) (EC),
> [`../edge-cases-projector.md`](../edge-cases-projector.md) (EP),
> [`../address-follow-design.md`](../address-follow-design.md) (AF) and the
> migration from AWOL's driver in [`../v1-design.md`](../v1-design.md) §9 (V).
> The Modern Forms project's `docs/migration-design.md` (MF) is the precedent for
> the steps of a swap.

## Summary of findings

1. **The projector version has to be a second driver package.** It needs a new
   `.c4z` file name and its own `<name>`. A proxy can never change under an
   existing device, and for a change of that size Snap One advises a new driver
   with a distinct name and file name, so that existing users keep the old one
   [VERIFIED: FUND 14/_2]. Composer's "Add or Update Driver or Agent…" applies a
   package to every device of the same file. A projector package called
   `awol_projector.c4z` would therefore be pushed onto the house's tv device and
   corrupt the project [HOUSE: Hue `docs/design.md`, "Installing a new build";
   matching by file name ASSUMED, AV A85]. Its Navigator icon addresses must also
   name the new file [VERIFIED: UIB 104/_1].
2. **No device can be converted.** The swap means a new device beside the old
   one, with every connection and every programming line made again by the Windows
   session (WS). Control4's dealer help describes exactly this for any new driver
   in an existing project [REPORTED: C4DOC "Using a new device driver"].
   `<replaces>` is ruled out for good: it would silently delete the house's tv
   device and mark the tv package obsolete for every dealer [VERIFIED: XML
   15/_33.5].
3. **Build 40 treats the two packages as strangers.** A device counts as its
   siblings only the devices of its own file name [VERIFIED: `driver.lua`
   `project_devices`; AF3]. So across the two packages, the "only device of this
   driver" adoption gate, the "claimed by a sibling" check, the duplicate
   detection of EC L10 and the UDP hub all see nothing. Both packages need one
   "family" of file names. `C4:GetDevices` accepts a comma-separated list
   [VERIFIED: API 22/_9]. This is a Lua-only change.
4. **UDP 4352 stays with the old device after it is disarmed.** The listener
   binds at late init whether or not the device has an address [VERIFIED:
   `driver.lua` `OnDriverLateInit`, `config.lua` `LISTEN_UDP`]. The house device
   reports "UDP 4352: listening" [HOUSE: Discussion #41]. A device whose bind
   failed tries again only once an hour [VERIFIED: `config.lua`
   `LISTEN_RETRY_MS` = 3600000]. With build 40 on the old device, the new device
   gets no PJLink notifications for the whole overlap, and for up to an hour after
   the old device is deleted. The fix (R2) covers every device of the family, not
   only a stopped one: a device with no address gives the port up to a family
   sibling (a lone device keeps it, so Find Projector still works), any device
   binds at once when it gets an address, and a failed bind near a sibling is
   retried soon. This is also Lua only, and it must reach the tv device before
   the swap.
5. **Two armed devices on one projector is the state to forbid.** With nothing
   holding the PJLink thread, a greeting arrives in 0.01 s [HOUSE: v1 §11.5 B1
   and B2, measured from the VM with no build of the driver involved]. Our short
   transactions should not bring back the stock driver's 30-second holds
   [ASSUMED: from the design, one command per connection, CHANGELOG 1.0]. But
   the two devices' power sequences interleave. Each device reports the other's
   commands as changes made outside Control4 and fires events for them. And the
   power-off is the remote's power key, which raises a dialog [HOUSE: v1 §11.5
   C8 to C10]. What a second device's key does to that dialog has never been
   measured. So the old device is disarmed before the new one is addressed, and
   any other overlap is detected and reported.
6. **For our driver, clearing the address is a complete disarm.** With no
   address, the transport refuses every exchange (no Wake-on-LAN, power or
   input), and a stopped device makes no automatic search (AF4); a Find
   Projector click still works (EC N5; beside a family sibling, while the port
   is free, R2) [VERIFIED: `transport.lua`, `power.lua`, `listener.lua`; EC N5;
   AF4]. The stock driver also needed its MAC cleared (V §9.2 C2). A disarmed
   device that still receives a room `ON` or a programmed command refuses it and
   fires Power On Failed, Power Off Failed or Command Failed [VERIFIED:
   `power.lua`, `end_intent("refused", "no_address", …)`]. So its programming
   lines are disabled in the same step as the disarm.
7. **Settings cannot be imported cleanly.** A driver can read another device's
   variables, network binding address, bindings and `<devicedata>`. It cannot
   read another device's properties or its persisted store [VERIFIED: API 36/_5,
   32/_2.5, 32/_4, 22/_8, 24/_1, 26.5/_3]. So an "import settings" action could
   fetch only the address. Copying the learned MAC into the override would make a
   later projector replacement harder. Recommendation: no import action. WS copies
   five rows by hand, and the new device learns the MAC itself.
8. **The new device needs the projector on once.** Off means off the network
   [HOUSE: v1 §11.5], and a device with no MAC cannot wake the projector (EP A8,
   P13). So the cutover has the old device switch the projector on before the new
   device gets its address.
9. **The swap needs no controller reboot, under two conditions** [ASSUMED:
   PF7; PQ15 settles it]. First, the projector package's whole frame is settled
   before its first device exists anywhere: proxy, connections, capabilities
   (any Navigator icon declaration included) and the icon pair. Second, while
   the house moves to the projector package, the tv package's capabilities do
   not change (V55, V64; EC F5, F28). It follows that #40, Navigator icons,
   should be tried on probes first, not on the house's tv device, where it costs
   a reboot for a device that may be replaced. Since K12 may rule the projector
   proxy out (PX19), both proxies' icon probes, each declaring
   `navigator_display_option`, run in the same round (PQ2), so #40 has an answer
   whichever proxy K12 picks. If K12 picks the projector package, the result
   goes into its first build and the tv package's capabilities stay frozen. If
   it rules the projector proxy out, the house stays on the tv package, and the
   tv-proxy probe's result decides whether the tv package takes the declaration,
   at the one reboot #40's own plan expects.
10. **Whether a projector-proxy device works as the room's display has not been
    checked.** K12 has not run (V §11.5, part A). Nothing documents any of the
    following for the `projector` proxy: whether Composer offers it as the room's
    Video End Point or picks it by default, whether room connection 7000 binds by
    itself, and what Programming, Navigator and Halo show for it [VERIFIED: PP
    116/_2 names receivers and TVs only; PP 17 and 18 have no capability or event
    pages].
11. **Moving programming is mechanical, with one unknown.** The driver's own
    events, commands, conditionals and variables are identical in both packages,
    so WS drags the same item from the new device. The tv proxy's own items may
    have no counterpart on the projector proxy. K12 lists both proxies' items.
12. **The wrong package can reach a device by a right-click.** Right-click ▸
    Update Driver opens a file picker [HOUSE: Hue `docs/design.md`]. Whether
    Composer then lets a device take a different file is not documented. If it
    does, the proxy mismatch corrupts the project (FUND 14/_2). A cheap guard:
    each package checks at late init that its device's proxy is the one it
    declares (the proxy sub-table of `C4:GetDevices`, API 22/_9). On a mismatch it
    sends nothing and says why.
13. **Both packages live on.** No documented way exists to retire a driver except
    `<replaces>` (item 2). The tv package stays in every release and keeps getting
    Lua updates, for the other dealers and for the way back.

## Recommendation

1. **Frame first.** Settle the projector package's frame with probes, which are
   separate drivers whose devices do not count (V55, V64). That means K12 (the
   `projector` proxy against `tv`) and two variants of K17, one per proxy, that
   declare `navigator_display_option`, in the same round (PQ1, PQ2). No device of the projector
   package is created anywhere before that, the dev-loop scratch device included.
2. **Two packages from one source, in every release.** The same Lua, the same
   build number and the same frame, but for the proxy and what the projector
   proxy forces. The projector package gets a new file name, a new `<name>` and
   its own Documentation tab. Once K12 has chosen the projector package, the tv
   package's capabilities stay frozen as 1.0 shipped them. If K12 rules the
   projector proxy out, there is no second package and no swap, and #40 is
   decided on the tv-proxy icon probe (PQ2, R7).
3. **Changes in both packages, before any swap**, all Lua only (section 10):
   (a) one family of file names for siblings, claims, duplicates and the hub;
   (b) a device with no address gives UDP 4352 up to a family sibling (a lone
   device keeps it, for Find Projector), any device binds at once when it gets
   an address, and a failed bind is retried soon while a family sibling exists
   (R2); (c) the proxy guard; (d) "Also controlled by device
   N" on both devices when two family devices share an address or a MAC.
4. **The swap is the Windows session's**, in three sittings (section 6): prepare,
   cut over with the room free, remove later. The order is: disarm before arming,
   and disable the old lines in the same step as the disarm. The new device
   learns the MAC itself, and five settings are copied by hand. There is no import
   action and no `<replaces>`, and nothing in the driver touches the other device.
5. **The way back.** Keep the old device, disarmed, until the owner's checks
   pass, and delete it in a later sitting. Keep the tv package in Composer's
   store and in every release.
6. **The manual gets a chapter for dealers:** "Moving a tv-proxy device to the
   projector driver", with the order, the way back and three rules: never update
   a device with the other package, never `<replaces>`, never delete and re-add
   to fix anything.

## Sources and marks

| Mark | Meaning |
| --- | --- |
| **VERIFIED** | Read for this note: a Snap One reference page under `~/c4-tools/reference/` (abbreviated as below), or this repository's source at the path given (as checked out on 2026-12-04) |
| **HOUSE** | Measured on the owner's house, with the record that keeps it: this repository's `v1-design.md` §11.5 "Results" or its GitHub Discussion #41; the Hue project's `docs/design.md` or `docs/composer-remote.md` (in `~/projects/c4-hue-driver`); the Modern Forms project's `docs/status.md` and its Discussion #93 (in `~/projects/c4-modernforms-driver`) |
| **REPORTED** | A web page or a third party, with its URL |
| **ASSUMED** | Our inference; an open question at the end settles it |

| Short form | Path under `~/c4-tools/reference/` |
| --- | --- |
| `API x/_y` | `docs-driverworks-api/source/includes/x…/_y….md` |
| `FUND x/_y` | `docs-driverworks-fundamentals/source/includes/x…/_y….md` |
| `XML x/_y` | `docs-driverworks-xml/source/includes/x…/_y….md` |
| `PP x/_y` | `docs-driverworks-proxyprotocol/source/includes/x…/_y….md` |
| `UIB x/_y` | `docs-driverworks-proxyprotocol-uibutton/source/includes/x…/_y….md` |

Placeholders, as everywhere in this repository: projector 10.0.2.160 (moved,
10.0.2.161), controller 10.0.2.10, receiver 10.0.2.170, VM 192.0.2.7, MAC
00:00:5e:00:53:01, room "Example Room", device ids 1201 (the tv device) and 1204
(the projector device). **Words:** the **tv package** is `awol_projector.c4z`
(proxy `tv`, the house runs build 40); the **projector package** is the new
driver, written `awol_pj.c4z` here as a stand-in (the contract names it); the
**old device** and the **new device** are their devices in Example Room; the
**stock device** runs AWOL's own driver; **armed** means the device has an
address on Connections ▸ Network; **stopped** means it has none after having
held one (AF4).

## 1. The facts this note rests on

| # | Fact | Mark |
| --- | --- | --- |
| PF1 | A proxy is created, with its internal bindings, only when a device is added. An update that adds, removes or retypes a proxy corrupts the project. Connections may only be added. Events, commands and variables are never removed or renumbered. | VERIFIED: FUND 14/_2 |
| PF2 | For new hardware or a new protocol, Snap One advises a new driver with a distinct driver name and file name, so the existing users keep the old one and new users take the new one. | VERIFIED: FUND 14/_2 |
| PF3 | `<replaces>` makes Director remove the named driver's devices from the project without warning. It deletes the file from Composer's local driver store and marks it Obsolete in driver searches, and an obsolete driver cannot be loaded. | VERIFIED: XML 15/_33.5 |
| PF4 | "Add or Update Driver or Agent…" takes several files. It reports a file it did not know as "added" and a known one as "updated", and pushes the new version to every existing device of that file at once. That it matches by file name is the natural reading. | HOUSE: Hue `docs/design.md` "Installing a new build" (verified 2026-10-21); the matching ASSUMED, as in `../c4-av-guidelines.md` A85 |
| PF5 | Right-click ▸ Update Driver opens a picker for any file. Composer's help says the item updates a driver already in the project, and that connections must be checked again when connection ids change. Whether it lets a device take another file is not stated. | HOUSE: Hue `docs/design.md` (same paragraph); REPORTED: [Composer Pro menu options](https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_gettingstarted/composer_pro_menu_options.htm) |
| PF6 | Control4's help for using a new driver in an existing project: delete the old device, add the new one, then remake its connections and update the programming that used it. | REPORTED: [Using a new device driver in an existing project](https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/using_a_new_device_driver.htm) |
| PF7 | A proxy device's tree icon is fixed when the device is created. A `<capabilities>` change under an existing device asks "Restart Director?" and loads only after the owner reboots from System Manager. That a new driver's capabilities load at its first device without a reboot is the contract's reading. | HOUSE: EC F28, F5; ASSUMED: V V64 (no record says whether beta.1's first install, issue #35, asked) |
| PF8 | A `controller://driver/<name>/` address must use the driver's file name. `navigator_display_option` and `display_icons` are documented for the UI Button proxy only. | VERIFIED: UIB 104/_1; `../icons-design.md` §3 |
| PF9 | A device's siblings are the devices of **its own** driver file. A failed or empty lookup counts as "unknown". `C4:GetDevices` takes a comma-separated list of file names. | VERIFIED: `src/awol_projector/driver.lua` `project_devices`; AF3; API 22/_9 |
| PF10 | The UDP listener binds at every late init whether or not there is an address (`LISTEN_UDP` true). A failed bind is retried after `LISTEN_RETRY_MS`, which is 1 hour. The house device's Control Ports reads "UDP 4352: listening". | VERIFIED: `src/awol_projector/driver.lua` `OnDriverLateInit`, [`listener.lua`](../../src/awol_projector/projector/listener.lua), [`config.lua`](../../src/awol_projector/projector/config.lua); HOUSE: Discussion #41 |
| PF11 | `C4:CreateServer` returns false and an error text when it fails. That a second bind of a UDP port already held fails is ASSUMED, and K9a checks it. | VERIFIED: API 33/_2; ASSUMED |
| PF12 | With no address, every exchange is refused (`no address`). A power command then ends as refused with Power On Failed or Power Off Failed, and a device that held an address before is stopped: it searches and writes nothing. | VERIFIED: [`transport.lua`](../../src/awol_projector/projector/transport.lua), [`power.lua`](../../src/awol_projector/projector/power.lua); AF4; EC N5 |
| PF13 | The hub is dormant (`SHARE_UDP` false) and then ignores every message. Even when active, it takes subscribers only from the sibling lookup of PF9. `ADDRESS_ADOPT` and `ADDRESS_FOLLOW` are false, so the shipped driver offers an address and never writes one by itself. | VERIFIED: [`hub.lua`](../../src/awol_projector/projector/hub.lua) header, `config.lua`; [`../../CHANGELOG.md`](../../CHANGELOG.md) 1.0 |
| PF14 | A Director start runs every driver's init, then every driver's late init (EC F1). The order between devices is not given. | EC F1 (FUND 28/_3); the order ASSUMED undocumented |
| PF15 | With nothing holding the PJLink thread, a greeting arrives in 0.01 s. The stock driver's kept socket held it for 30 s at a time. A wake packet while the projector is on does nothing. `Power_Off` raises the remote's power-off dialog, which one OK ends. | HOUSE: V §11.5 Results (B1, B2, C7, C8 to C10) |
| PF16 | No API writes, disables or deletes programming; `GetAllCodeItems` and `GetCodeItems` only read it. `C4:Bind` and `C4:Unbind` can bind other devices, `C4:AddDevice` can add a device on a user's action, and `C4:RenameDevice` can rename another driver's device. | VERIFIED: API 9/_5.5, 9/_5.9, 9/_1, 9/_19, 9/_0.1, 22/_32 |
| PF17 | What a driver can read about another device: its variables (`GetDeviceVariable`, `GetDeviceVariables`), its network binding with the address (`GetBindingsByDevice`), the project's network connections (`GetNetworkConnections`), what is bound to its inputs (`GetBoundProviderDevice` takes a device id), and its `<devicedata>` (first two levels). The `Properties` table holds the driver's own properties only, and no API reads another device's. `PersistGetValue` and `PersistSetValue` take no device id. | VERIFIED: API 36/_5, 22/_12, 32/_2.5, 32/_11, 32/_4, 22/_8, 24/_1, 24/_2, 26.5/_3, 26.5/_4 |
| PF18 | `GetDevices` lists a protocol driver's proxies with each proxy's file name. That the display proxies' files are named `tv.c4i` and `projector.c4i` is ASSUMED. | VERIFIED: API 22/_9 (example 3); ASSUMED |
| PF19 | Room connection 7000 binds itself for receiver and TV drivers. The `projector` proxy has command and notification pages only: no capability, event or binding-class page. Its `ON` and `OFF` only set the power state Composer and Navigator's Devices list show. | VERIFIED: PP 116/_2; the listing of PP 17 and 18; PP 18/_26, _27; `05-control4-side.md` §1.1 |
| PF20 | A room's Video End Point defaults to the television. | REPORTED: [Room connection types](https://www.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/room_connection_types.htm) |
| PF21 | OS 3 lets users make Navigator screens favourites. Where favourites are kept is not documented. No page of the reference mentions Halo remotes. | VERIFIED: PP 3/_20 (What was new in OS 3); a search of `~/c4-tools/reference/` |
| PF22 | The house today: the old device was updated in place to build 40 and reads Status "On, HDMI 2" (the projector's own input) and Control Ports with "UDP 4352: listening". The stock device stays in the project, switched off and unchanged. That the old device is Example Room's Video End Point and is fed by the receiver into its HDMI 2 is the owner's word only: no issue (#10, #35, #38) or discussion records the cutover of V §9.2 C3, and S1 reads both first. ([`../status.md`](../status.md) still says nothing is installed, and the project's `CLAUDE.md` still says the projector is on AWOL's driver: both are stale.) | HOUSE: Discussion #41 (the update, Status, Control Ports, the stock device); ASSUMED, the owner's word: the end point and the receiver's binding |
| PF23 | Precedent: the Modern Forms project re-created a device of its own driver to get the driver's icons. WS copied every setting, moved seven bindings and two lines, then deleted the old device, all in about 70 minutes. | HOUSE: Modern Forms `docs/status.md` and its Discussion #93 |
| PF24 | WS makes Connections and Script lines by synthetic drag, reads a Script back with Copy All, sets properties with Set, and deletes through a prompt it confirms. Composer's combo boxes refuse their texts across processes, though MSAA reads a list that has been dropped. | HOUSE: [`../composer-remote.md`](../composer-remote.md) ("Learned 2026-10-27", the helper module) |

## 2. Two packages of one driver

| # | Case | What happens | Decision |
| --- | --- | --- | --- |
| PX1 | The projector proxy shipped under the old file name `awol_projector.c4z` | The next install pushes it onto the old device (PF4): a proxy changed under a device, which is project corruption (PF1) | **F, forever.** A new file name, checked by the build (R5) |
| PX2 | A new file name with the same `<name>` and `<model>` | Composer's driver search shows two identical entries, and a dealer adds the wrong one | **A**: a distinct `<name>`, and each package's `<model>` and Documentation tab say which proxy it has and point to the other (PF2) |
| PX3 | The projector package's Navigator icons point at `controller://driver/awol_projector/…` | They point at the other package's folder (PF8): wrong or missing pictures, and gone entirely once the tv package leaves the store | **A**: the build writes the package's own file name into each address and refuses a mismatch (R5) |
| PX4 | `<replaces>` naming `awol_projector.c4z` in the projector package | Director deletes the house's old device without warning, with its bindings and programming, before anything has moved, and the tv package becomes Obsolete for every dealer (PF3) | **F, forever** (as EC M6 and AV A86 decided for AWOL's driver) |
| PX5 | Retiring the tv package | Nothing but PX4 can do it (PF3). A package left out of a release simply stops getting fixes | **O, text only**: the tv package stays in every release; its `<name>` and Documentation tab say it is for devices added before the projector package existed |
| PX6 | Both packages installed in one pass | The tv devices are updated in place (Lua only, no prompt, like build 36 to 40: Discussion #41), and the projector package is added to the store. No device changes proxy | **A** (the deploy brief): both files, every release |
| PX7 | The two frames drift (an event, a LIST item or a connection added to one package only) | A line moved from an old device finds nothing to drag on the new one, and the packages diverge for good | **A** (tooling): one ledger checks both frames, which are identical but for the proxy and what it forces; an addition lands in both in the same release (R5) |

## 3. Both devices present at once

Both devices exist from sitting 1 to sitting 3 of section 6. The same state comes
back after a restore or a mistake. **Armed** means the device has an address.

| # | Case | What happens | Decision |
| --- | --- | --- | --- |
| PX8 | **Both armed at one projector** (an overlap, a restore of a mid-swap backup, a dealer's mistake) | Each polls the projector and runs its own power sequences. EC L10 asks each to detect the other and say so, but with PF9 neither one sees the other across the packages | **A**: with the family of R1, each device detects another family device with the same address (`GetBindingsByDevice`, PF17; K8 checks it on a static binding) or the same MAC (the `WHO`/`IAM` messages, once family-aware). Status and Attention on both read "Also controlled by device 1201 (Example Room)". **F**: disabling, clearing or rebinding the other device. **O**: the dealer clears one address |
| PX9 | **The single PJLink thread with two of our devices** | Each exchange is short by design (one command per connection), so a greeting rarely waits behind the other device's exchange. How long it waits then is not measured [ASSUMED]: a quick exchange holds the thread for milliseconds (PF15), but one that waits for a slow reply is bounded only by the transport's deadlines (`GREETING_MS` 3 s, `REPLY_MS` 5 s, `config.lua`), so seconds. Under the busy rules (EP T1), a read retries, and a key press that meets a busy greeting is **dropped with a reason**. A rare, mild form of the "second press" can come back while two armed devices poll | Covered by the rule against two armed devices (PX8, section 6); the busy rules stay as built |
| PX10 | **The 4660 power key from two devices** (a Room Off reaching both: the old device still the end point of a second room, or a programmed line still naming it) | The first `Power_Off` raises the dialog (PF15). What a second press does to that dialog is unmeasured: it might cancel the off [ASSUMED]. The off path presses OK only when its own read shows the dialog (CHANGELOG 1.0), so two devices can disagree | **F**: two armed devices on one projector, as the cutover order of section 6 ensures. PQ13 measures the second press only if the contract wants the evidence |
| PX11 | **Wake-on-LAN and power from both** | Two wake bursts do no harm (PF15). An `ON` from one device and an `OFF` from the other leave the projector in whichever came last. Each device reports the other's as made outside Control4 and fires Turned On or Turned Off Outside Control4 (EP P8, P9; EC R11), so lines on those events run on both devices | Covered by PX8. Lines are added on the new device's events only after the old device is disarmed (section 6, C7) |
| PX12 | **UDP 4352 has one holder** | The first device to bind it keeps it (PF11). With build 40, the old device keeps it after its address is cleared (PF10), so the new device runs on polling alone: Control Ports shows the port not bound, and changes made with the projector's remote are seen at the next poll, not at once. After the old device is deleted, the new device binds only at its hourly retry, or when an update in place re-runs its late init | **A** (R2, for every device of the family): a device with no address gives the port up to a family sibling (a stopped one whenever a sibling exists, an armed one while a sibling has an address), and a lone device keeps it (PX30a). Any device binds at once when it gets an address, typed or set by a click. A device that releases the port tells its siblings, and while a sibling exists a failed bind keeps retrying at the hub's steps of 2 s, 10 s and 60 s, then every 60 s, not hourly. **F**: taking the port from another driver (EC X3) |
| PX13 | **Find Projector, or an armed device's own search, on the device without the port** | With the listener not receiving, nothing is sent: "not listening" [VERIFIED: `listener.lua`, the search rule]. In build 40 the new device cannot search during the overlap | **A**: Status says which family device listens (R1). The cutover types the address (V §9.2 C1 did the same) |
| PX14 | **The new device is added with no address** | It is armed for adoption (AF4: no address, never held one), not stopped, and searches once it can bind; with R2 it holds no UDP server while the old device has an address. Build 40 only offers (PF13). With adoption switched on, the "only device of this driver" gate (AF5 (b)) would see its own file only, and adopt the projector the old device still controls | **F**: adoption while any family device exists (R1 makes AF5 (b) count both files). **O**: Find Projector, then Use This Address. The swap types the address at C3 |
| PX15 | **Address following on two devices** | A stopped device never follows (AF4). Two armed devices would each follow and write only their own binding (AF MD2): harmless in itself, but that is PX8 | Covered by PX8 |
| PX16 | **A room command or a programmed line reaches the disarmed old device** | It refuses with `no_address`, and Power On Failed, Power Off Failed or Command Failed fires on it (PF12) | **O** (WS): the old device's lines are disabled in the same step as the disarm (C2), and the room's end point moves at C5. **A**: the refusal and its event, as built |
| PX17 | **A Director restart or a controller reboot with both devices** | Each device reads the projector once at late init. Which one binds UDP 4352 first is not documented (PF14). Between sittings 1 and 2 neither device is stopped: the old one has an address and the new one is armed (AF4). A rule for stopped devices alone would let the empty new device win the port, and the working old device would fall back to polling and fail every retry | **A** (R2): a device with no address does not bind while a family sibling has an address, and a stopped one not while any sibling exists, so the addressed device gets the port whatever the order: the old device until C2, the new device from C3. The armed device's rule needs the sibling's address at late init (`GetBindingsByDevice`, PF17; PQ4) |
| PX18 | **Adding the new device to Example Room moves the Video End Point by itself** | Not documented for any display, and not measured (EC K6, M3). Composer's default end point is "the television" (PF20) | **O** (WS): read the room's end points right after the add, and set them back if they moved. Or, if PQ3 shows the move, add the device in a scratch room and move it at the cutover (EC R18) |
| PX19 | **Room connection 7000 does not bind itself for a projector proxy** | Documented for receiver and TV drivers only (PF19). Without the room binding, pathing has no end point to reach [ASSUMED] | **O**: PQ1 reads it on the probe. If it does not bind, WS binds it by hand at C5 and the manual says so. If it cannot be bound at all, the projector proxy does not work for this driver, and K12 says so before anything is built |
| PX20 | **Navigator lists two devices** | Navigator's Devices list shows each proxy's power state (PF19); the old device shows Off or a stale state | **O** (WS): rename the old device "(old)" before adding the new one, hide it from the Navigators at C8, then File ▸ Refresh Navigators (MF G14) |
| PX21 | **The stock AWOL device as a third device** | It is disarmed today (PF22). A restore that re-arms it brings back the 30-second holds for every device of ours; our busy rules report it as "held by another system" (EP T1; EC M1) | **F**: the swap does not touch it (EC rule 8). Whether to delete it is the owner's call (PQ16) |
| PX22 | **The Hue sync box follows Example Room** (the owner's other driver) | It reads the room's path variables and keys on the receiver's id (Hue `docs/syncbox-wirings-research.md`), not on the display's id [ASSUMED unaffected] | **O** (WS): read the box's Status after the cutover (PQ14); never a message to the Hue session |

## 4. What moves and what does not

"WS" means the Windows Composer session acts under the owner's standing approval,
written into every brief. Nothing in the driver moves any of these (EC rule 8;
F14 of EC, from PP 116/_1).

| Item | Where it lives | Moves? | How | Class |
| --- | --- | --- | --- | --- |
| The receiver's HDMI output into HDMI 2 (1001) | the binding, on both devices | yes | WS: Disconnect on the old device, then a drag onto the new device's HDMI 2 (PF24). The binding ids are the same in both packages (1000 to 1003, 3000 to 3003, 4000, 4001, 7000), so pathing's `SET_INPUT 1001` means the same input | O |
| Other AV rows of the old device (audio inputs 3000 to 3003, Optical Out 4000, eARC Out 4001), if any is bound | the bindings | yes, one by one | WS, as above, from S1's screenshots | O |
| Room connection 7000 | made when the device is added to the room | made again | Automatic for a TV (PF19); for the projector proxy PQ1 says (PX19) | A or O |
| The address (6001) | the old device's Network page | typed again | WS types it on the new device after the old one is disarmed. It is the dealer's edit, pending until the projector answers there (AF, EC N3) | O |
| Example Room's Video End Point | the room | yes | WS, in the room's properties, then reads the setting back (PQ8) | O |
| Video Audio End Point, Audio End Points | the room | no | WS reads them before and after: the receiver should stay (PF20; EC F18) | — |
| The room's Watch list: which sources show, and in what order | the room | should not | Sources stay sources. Whether a source's place survives the minute in which no path reaches it is unknown (PQ7): WS records it first and puts it back | O |
| Lines on the driver's events 1 to 10, commands Picture Blank and Send Key, conditionals IS_ON, POWER_STATE, CURRENT_INPUT, PICTURE_BLANKED, variables 1 to 5 | Programming, by device id | re-pointed | The new device offers the same names, in the same order. WS uses Copy All, then Disable Item on the old line, then drags the same item from the new device (PF16, PF24; MF G6, G7) | O |
| Lines on the tv proxy's own events, commands, conditionals and variables (power, input, the proxy's volume commands) | Programming | re-pointed where a counterpart exists | PQ1 lists both proxies' items. A tv-only item goes on a list for the owner | O |
| Scheduler, Timer, Macros, Media Scenes and other agents' lines naming the old device | the agents' programming | as above | WS reads each agent's scripts in sitting 1 | O |
| Room-level programming (Room Off, a source pick) | names rooms and sources | no | Follows the new path untouched (EC M5) | — |
| Navigator favourites | not documented (PF21) | made again if any names the old device | The owner, on his phone or touch screen (MF's precedent, `[owner]`) | O |
| Halo remote favourites and Watch | not documented (PF21) | Watch follows the room [ASSUMED]; favourites made again if any names the device | WS reads the Halo device's pages in Composer, and the owner looks at a Halo (PQ9) | O |
| Voice assistant lists and routines | the assistant's cloud | made again if any names the device [ASSUMED] | The owner, only if any | O |
| Lighting scenes | the lighting agent | no | They hold no AV device [ASSUMED] | — |
| Power On Delay (s), Input Switch Delay (s), Find And Follow Address | the old device's properties | copied | WS reads each row and sets it with Set. Nothing can read them across devices (PF17) | O |
| MAC Address Override | property | **only if typed** on the old device | WS copies a typed one. A learned MAC is never typed into the override (section 5) | O |
| PJLink Password | property, shown masked | typed again **only if** the projector has one | WS cannot read it. The house has none (V §13.1, reply 7); a dealer elsewhere types it | O |
| Debug Mode | property | no | New devices start Off | — |
| The learned MAC and its history (`awol.identity`) | the old device's store | **not moved** | The new device learns it at its first answer (EP A8). WS compares the two MAC rows on its own side and reports only "match". The history of earlier MACs is lost (Use Previous Projector starts empty) | A |
| `awol.address` (`ever`, pending, follows), `awol.wake_seen`, `awol.unsupported`, `awol.controller`, `awol.debug_until` | per device (PF17) | not moved | The new device starts empty, which is benign: no follow history, "wake not yet seen" until its first wake, unsupported features measured again | A |
| The device's name and room; its device id | the project | name carried, id new | WS names the old device "(old)" first; the new device gets the name at C8 (MF G14). Anything keyed on the old id (the deploy record's device count, a brief's `-DeviceId`) is updated | O |

## 5. Reading another device's settings, and the import question

**What a driver may do** (PF16, PF17):

| Want | Possible? | Source |
| --- | --- | --- |
| The old device's address | Yes: `GetBindingsByDevice(1201)` gives its network binding with the address, and `GetNetworkConnections()` lists the project's connections. Whether a **static** binding's address shows is K8's question | API 32/_2.5, 32/_11 |
| Its variables (POWER_STATE and the others) | Yes, `GetDeviceVariable(1201, id)` | API 36/_5 |
| Its properties (the delays, the override, the password) | **No**: `Properties` is the driver's own, and nothing reads another device's | API 24/_1, 24/_2 |
| Its persisted store (the MAC, the address record) | **No**: the store calls take no device id | API 26.5/_3, _4 |
| The source bound to its HDMI 2 | Yes, `GetBoundProviderDevice(1201, 1001)` | API 32/_4 |
| Whether it is a tv-proxy device of our family | Yes: `GetDevices` gives its file name and its proxy's file (PF18), and `GetDeviceData(1201, "version")` its build | API 22/_9, 22/_8 |
| Anything else, by asking it | Only if the old device's Lua answers a message: `SendToDevice` (with `logCommand` false for a secret) reaches its `ExecuteCommand`. Build 40's hub ignores every message (PF13), so the tv package would need an update first | API 32/_19; PF13 |
| Moving its bindings, renaming it, adding devices | Technically yes (`Bind`, `Unbind`, `RenameDevice`, `AddDevice`) | PF16 |

**Is an "Import settings from the tv device" action allowed and wise?** It is
allowed only in part, and it is not wise. The recommendation is: **not built,
neither automatic nor as an action (F)**. The reasons:

1. **It can read almost nothing directly.** The address yes, the five settings
   no (PF17). To get the rest, the tv package would need a new message handler
   first, and the password would have to cross devices: a secret path built for
   one use.
2. **It makes later fixes harder** (the owner's rule). A learned MAC copied into
   `MAC Address Override` becomes a typed MAC on a device where nobody typed it.
   A typed MAC wins over learning (EP A8), so after the next projector
   replacement the new unit's MAC would never be learned, and the dealer would
   first have to find and clear an override he never set. An imported address
   would be a write of the driver's, with AF's adopt-and-confirm meaning, where
   the swap wants a dealer's edit, pending until answered (AF4, EC N3).
3. **It is one-off tooling**, used once per house. EC M5 already forbids a
   migration tool in the shipped driver, and the Modern Forms report was built
   and then retired (MF, header). WS copies five rows in under a minute.
4. **Rebinding, renaming or adding devices from the driver** is forbidden (EC
   rule 8, R19; PP 116/_1 through EC F14): Control4 is the source of truth, and
   Composer does the Composer work.

**What is offered instead, and is useful to every dealer** (R4): read-only
detection. The new device sees a family device in the project, with its id,
room, package and whether it has an address, and says so. For example, Attention
reads "Device 1201 (Example Room, tv package) still has an address: clear it
before relying on this one". It never changes that device.

## 6. The swap, step by step

**Before any sitting:**

- **G0.** The projector package exists and its frame is settled by probes: K12,
  both proxies' K17 variants (PQ1, PQ2), and K13 and K19 only where the frame
  differs from the tv package's. No device of the projector package exists
  anywhere yet (V V55, extended to the new file).
- **G1.** The release ships both packages with R1 to R4 (section 10), and the tv
  package's capabilities are unchanged.
- **G2.** Sitting 2 needs the room free, one look from the owner, and a Navigator
  and Halo glance at the end.

**Sitting 1, prepare** (nothing the house uses changes):

| Step | Who | What | Check | Way back |
| --- | --- | --- | --- | --- |
| S1 | WS | First, record Example Room's three end points and the old device's Connections (top pane): they confirm or correct PF22, which no record keeps. Back up the project. Make a Copy All of every script and agent script that names the old device, and take screenshots of its properties, the Watch list and its order, the device's Navigator visibility, and every Halo device's pages. All of it stays on the Windows VM | the end points and Connections against PF22 (if they differ, the round stops there and the plan is redone); the backup's path and size; the number of scripts | — |
| S2 | WS | Install the release, both files, through "Add or Update Driver or Agent…" (PX6) | the old device reads the new Driver Version, `Status` is unchanged, the projector package is in the store; **no "Restart Director?"** (if it appears, the round stops there) | install the previous release in place |
| S3 | WS | Rename the old device "AWOL LTV-3500 Pro (old)" | the tree | rename back |
| S4 | WS | Add the projector device to Example Room (or to a scratch room, if PQ3 shows that adding moves the end point), and read the room's end points at once; if they moved, set them back. Name it "(new)". Copy the rows of section 4 with Set. **Leave its address empty.** | Status reads "no address"; the end points are as S1 recorded them; nothing is bound to the new device | delete the new device |

Stopping point: the house runs on the old device, and the new device sits idle
beside it.

**Sitting 2, cutover** (the room free; about the length of the Modern Forms
swap, PF23; no wait longer than the projector's own boot, about 45 to 50 s,
CHANGELOG 1.0):

| Step | Who | What | Check | Way back |
| --- | --- | --- | --- | --- |
| C1 | WS, or the owner | With the old device, pick a source in Example Room so the projector is **on** (PX36) | the old device: Power State On, Current Input HDMI 2 | Room Off |
| C2 | WS | **Disable** the old device's lines (Copy All before and after), then **clear its address**. It is now stopped beside a family sibling and, with R2, gives up UDP 4352 and tells its siblings. **The gap starts** | Status reads "no address"; Control Ports no longer listening | Set the address again; enable the lines |
| C3 | WS | Type the address on the new device | within seconds: Status On, HDMI 2; Control Ports "PJLink: answering · UDP 4352: listening" (with R2 it binds at once when it gets the address, and the port is free since C2; without R2 it is not listening until D2); the MAC Address row matches the old device's (WS reports "match" only); Test Connection. On a mismatch or "PJLink: switched off", stop and go back (PX37, PX39) | clear it (the new device is then stopped, AF4) |
| C4 | WS | Disconnect the receiver's output from the old HDMI 2 (where S1 found it) and drag it onto the new HDMI 2. Move any other AV row S1 recorded the same way | both Connections lists | the reverse |
| C5 | WS | Set Example Room's Video End Point to the new device. Read the Video Audio End Point and the Audio End Points, and bind 7000 by hand only if PQ1 said it is needed | the end points; the Watch list against S1's | the reverse |
| C6 | the owner's eyes once; WS reads | Pick, Room Off, pick, three times with random gaps (V §9.2 C4, AC9). After each, WS reads Power-On Timing, Last Action and Power State. **The gap ends** | the picture each time; the rows | C5 to C2 in reverse |
| C7 | WS | For each disabled old line, drag the same item from the new device. Agents too | Copy All of each script: every old line disabled, every new one enabled | Delete the new lines |
| C8 | WS; the owner | The new device takes the name "AWOL LTV-3500 Pro". Hide the old device from the Navigators, then File ▸ Refresh Navigators. The owner looks at a Navigator and a Halo, and remakes any favourite or voice routine that named the old device | one display in the room's lists; the owner's word | names and visibility back |
| C9 | WS | Back up the project; report with placeholders | — | load S1's backup |

Stopping point: everything runs on the new device, and the old device is stopped
beside it. **The way back, whole:** clear the new device's address, then C8 to C2
in reverse, the old device's address last. There are never two armed devices,
and each step takes a minute.

**Sitting 3, removal** (any later day, with no minimum wait, MF G2; or at the end
of sitting 2 if the owner says so, as the Modern Forms house did, PF23):

| Step | Who | What | Check |
| --- | --- | --- | --- |
| D1 | WS | Back up. Copy All shows that no enabled line names the old device. Delete the disabled old lines script by script (MF G15), then the old device (the prompt names it). Refresh Navigators. Back up again | the tree lost exactly one device; each script's Copy All |
| D2 | WS | Read the new device: Control Ports "UDP 4352: listening" (with R2 it has been since C3, where it bound on getting its address; without R2, update it in place to bind at once, or it binds within the hour) | the row |

The tv package stays in Composer's store and in every release.

**What needs the owner:** the room free in sitting 2, one look at C6, a
Navigator and Halo look at C8, his favourites and voice routines if any, and
the decisions of PQ16. **No controller reboot**, given G0 and G1 [ASSUMED:
PF7; PQ15 settles it]. A reboot comes
back in two cases: the projector package's capabilities change after its first
device exists, or any update in this sequence changes the tv package's
capabilities. WS cannot reboot (System Manager runs elevated), so in either case
the round stops and the owner is asked.

**What WS can do:** every step above, with drags for Connections and Programming,
Set, rename, Disconnect and delete (PF24). Its untested parts are setting the
room's end point combo box (PQ8) and whether Find and Replace can swap a line's
device, which would be a shortcut for C7 (PQ10).

## 7. After the swap: two packages over the years

| # | Case | What happens | Decision |
| --- | --- | --- | --- |
| PX23 | **The way back before sitting 3** | The old device still exists, stopped. Re-arming it while the new device is armed would be PX8 | **O** (WS): clear the new device's address first, then reverse C8 to C2. With R2, the cleared new device (stopped beside a sibling) gives the port up, and the old device binds UDP 4352 the moment its address is set |
| PX24 | **The way back after sitting 3** | The old device is gone with its id. A new tv device would be a fresh device: new id, empty store, the MAC learned again, everything rebound | **O**: load the backup made just before D1 (losing changes made since), or add a fresh tv device and run section 6 in reverse. The tv package stays in the release for this (PX5) |
| PX25 | **A backup from before the swap is restored** | The old device comes back armed; the new device is gone, or present (if the backup is from the overlap) | **A**: nothing special when only one device is armed. With two, PX8's report. The `ever` flag and a pending address come back from the read-only Projector Address row if the store did not (EC L15, AF28) |
| PX26 | **A restore brings back the stock device armed** | The 30-second holds return (PF15) | **A**: our busy rules report "held by another system" (EP T1). Nothing new |
| PX27 | **Right-click ▸ Update Driver on the old device with the projector package, or the reverse** | Undocumented (PF5). If Composer applies it, the device runs a package whose proxy is not the one it was created with: project corruption (PF1) | **A** (R3): at late init the package compares its device's proxy file (PF18) with its own. On a mismatch it sends nothing to the projector, and Attention says which package created the device and which one now runs. **O**: load the backup, or update back with the right file. **F**: the manual says never. PQ6 only reads what the picker offers on a probe and cancels there: no file is chosen |
| PX28 | **A renamed `.c4z`** (a dealer installs the projector package under the tv package's name, or the reverse) | It is applied to every device of that name (PF4), as in PX1 | **A**: R3's guard on every such device; the manual warns |
| PX29 | **A build that puts the wrong proxy into a package** (a tooling slip) | It would reach every device of that file at the next install | **A** (R5): the build and `deploy.py start` refuse a package whose proxy is not its file's |
| PX30 | **Another house on 1.0 (tv)** | Its devices keep working. Updates keep arriving in the tv package | **A**: the tv package is maintained, Lua only, the same build as the projector package. **O**: the manual's chapter for a dealer who wants to move (he does WS's steps by hand), and it says to update the tv device to the release first, so R1 to R4 hold on both sides |
| PX30a | **A lone stopped device** (another dealer's house with one device whose address was cleared; or the house after sitting 3, if the new device's address is cleared) | A rule that took the port from every stopped device would leave it with no UDP server, and Find Projector sends nothing then ("not listening": `listener.lua`, the search rule). The one remedy AF4, DS13 and EC N5 offer a stopped device would stop working, which is the kind of automation that makes a later manual fix harder | **A** (R2 (a)): with no family sibling, the device keeps the port as today. **O**: Find Projector, then Use This Address (AF4). Beside a sibling, a click binds for its own length when the port is free and releases it after |
| PX31 | **A new install elsewhere** | The dealer picks either package from the store | **O**: the projector package's Documentation tab and `<name>` recommend it (once K12 favours it); a wrong pick on a fresh install costs nothing: delete it and add the other |
| PX32 | **Two projectors in one project, one device of each package** (one room moved, one not) | A legitimate set-up. Without R1 the hub, the claims and the adoption gate treat them as strangers | **A** (R1): the family makes them siblings; each keys on its own MAC (EP A5) |
| PX33 | **Future updates of both packages** | Both are built from one Lua source with the same build number; frozen items (events, commands, LIST items, connections) are added to both in the same release; the projector package's capabilities are frozen at its first release and the tv package's at 1.0's (a change costs every tv house a reboot) | **A** (tooling, R5); CHANGELOG stays one list, each line saying when it applies to one package only |
| PX34 | **Projects that still run AWOL's driver** | V §9 applies unchanged, with the projector package as the target; a project with all three devices disarms the stock device first (EC M1, M7) | as V §9 |
| PX35 | **GitOps and the tools** | `deploy/house.yaml`'s `drivers:` lists both during the overlap; `deploy.py done --devices N` counts the devices of both; the dev loop picks its source tree by file name (VERIFIED: `src/common/devloop.lua`), so the dev server needs both trees or one alias; the Windows helper's `Get-ComposerProjectorStatus` defaults to the tv package's name; the probe builder compares its base with `src/awol_projector/driver.xml` only | **A**, by the coordinator: each tool learns the second package (R5) |

## 8. The projector side, during and after the swap

EP holds the projector's cases. Only what the swap changes is listed here.

| # | Case | What happens | Decision |
| --- | --- | --- | --- |
| PX36 | **The projector is off when the new device is addressed** | The new device has no MAC, so it cannot wake the projector (EP P13), and off means silent on the network (PF15). The first cutover test would fail | **O**: C1 switches it on with the old device first. If that was missed, the owner switches it on with its remote once. A MAC typed into the override as a rescue is cleared once the MAC is learned (EP A8: a typed MAC wins over learning) |
| PX37 | **The projector was replaced before or during the swap** | The new device learns the unit that answers (correct for the new device); WS's comparison at C3 shows a mismatch | **O**: stop at C3; decide with EP A3 (Use This Projector on whichever device stays); never copy the old device's MAC |
| PX38 | **Replaced after the swap** | EP A3 as before, on the new device. The MAC history from before the swap is gone, so Use Previous Projector cannot bring back a MAC this device never held | **A**: as built; benign |
| PX39 | **A factory reset or a firmware reset during the overlap** (PJLink off, remote IP empty: EP S5, S7) | The new device cannot read the identity strings without PJLink and learns its MAC only by ARP after a 4660 exchange; Attention shows the reset checklist | **O**: C3 stops when Control Ports shows PJLink switched off; the owner switches it on in the menu first |
| PX40 | **A DHCP move during the swap** | The address typed at C3 stays pending, never followed (AF, EC N3). Finding the projector needs UDP 4352: with R2 the new device holds it from C3, so Find Projector works; without R2 only the old device can search (a click works on a stopped device, EC N5) | **O**: Find Projector, then Use This Address, on whichever device listens; a DHCP reservation stays the manual's advice |
| PX41 | **A firmware update afterwards** | EP S5 and S6 as before; the new device's list of unsupported features starts empty and is measured again | **A**: as built |
| PX42 | **Wake-on-LAN switched off in the menu** | EP S2 as before; until the new device's first wake, its failure text cannot say that a wake once worked here | **A**: as built |
| PX43 | **The projector's PJLink remote IP** | Still the controller: the swap changes no controller. Datagrams reach whichever device holds UDP 4352 (PX12) | **A** (R2) |
| PX44 | **The network changes during the swap** (a switch port, a VLAN) | EP N1 to N8 as before | **O**: the cutover stops at the first failed check and goes back |
| PX45 | **The projector's own settings** (Default Source HDMI 2, CEC off) | Untouched by the swap; Default Source is what makes the earliest input set land (HOUSE: V §11.5 C10b, C13) | — |

## 9. Case → automatic, offered, forbidden

| Case | A | O | F |
| --- | --- | --- | --- |
| PX1, PX4 file name, `<replaces>` | build checks | — | forever |
| PX2, PX3, PX5 names, icon paths, retiring | distinct names; icon addresses per file | the Documentation tab's advice | — |
| PX6, PX7 one release, two frames | both files; one ledger | — | a frozen item in one package only |
| PX8 two armed devices | detect and report on both (R1, R4) | the dealer clears one address | changing the other device |
| PX9 to PX11 the thread, the power key, power fights | — | — | two armed devices on one projector |
| PX12, PX17, PX30a UDP 4352 | a device with no address yields it to a family sibling, a lone device keeps it; any device binds on getting an address; the releasing device tells its siblings; fast retries near a sibling (R2) | Find Projector on a stopped device | taking the port from another driver |
| PX13, PX14 search, adoption | Status names the listener | Find Projector, Use This Address | adoption while a family device exists |
| PX16 commands to the disarmed device | refusal and its event | disable its lines at C2 | — |
| PX18, PX19 the room's end point, 7000 | — | WS sets them, after PQ1 and PQ3 | — |
| PX20 two devices on Navigators | — | rename, hide, refresh | — |
| PX21 the stock device | — | the owner's call (PQ16) | the swap touching it |
| Section 4 settings | the MAC learned again | WS copies five rows | importing the MAC into the override; an import action |
| Section 5 reading the old device | read-only detection (R4) | — | binding, renaming, adding devices from the driver |
| PX23, PX24 the way back | — | WS's steps; a backup | re-arming the old device while the new one is armed |
| PX27 to PX29 the wrong package | the proxy guard (R3); build refusal | load the backup | the manual says never |
| PX30 to PX33 other houses, future updates | both packages maintained | the manual's chapter | a capability change to the tv package |
| PX36 to PX40 the projector during the swap | — | C1 first; stop at C3 on a mismatch | copying the old device's MAC |

## 10. What this asks of the driver, the tooling and the manual

For the #42 contract; these are requirements, not code.

- **R1. A family of file names** (one constant, both packages): the sibling
  lookup of AF3, AF5 (b), the hub's subscriber check, the "used by device"
  marks of Find Projector and the duplicate detection all use
  `GetDevices({ C4iNames = "<tv file>,<projector file>" })` (PF9). An unknown or
  failed lookup stays "unknown", never "no siblings" (AF3).
- **R2. UDP 4352 follows the device that needs it**, for every device of the
  family (R1), armed, stopped or addressed:
  (a) **who yields.** A device with no address holds no UDP server while a
  family sibling with an address exists, whether it is armed (never held one)
  or stopped (`ever` set, AF4). A stopped device also yields while any sibling
  exists, and binds for the length of a Find Projector click when the port is
  free, releasing it after. A device with no sibling keeps the port as today,
  so a lone stopped device keeps the remedy AF4, DS13 and EC N5 offer (PX30a).
  An armed device's rule needs the sibling's address: `GetBindingsByDevice`
  (PF17), which K8 checks on a static binding (PQ4). (b) **Binding on an
  address.** Any device binds at once when it gets an address, typed or set by
  a click, and starts the retry schedule over (as `listener:rebind` does).
  (c) **No hourly wait near a sibling.** A device that releases the port tells
  its siblings, which bind at once (as a hub's `AWOL_BYE` leads to
  `listener:rebind`; build 40's dormant hub ignores every message, PF13, and
  PQ5 checks that a message crosses the two file names). While a sibling
  exists, a failed bind keeps retrying at the hub's 2 s, 10 s and 60 s steps,
  then every 60 s, never hourly. Without R2 the swap still works, but the new
  device lacks notifications until step D2 of section 6.
- **R3. The proxy guard.** At late init each package compares its device's
  proxy file (PF18) with the proxy it declares. On a mismatch it stops sending,
  and Attention names both packages and the way back. PQ12 gives the proxies'
  file names first.
- **R4. Read-only detection of the other family device**: its id, room,
  package and whether it has an address, shown on the device being set up, and
  "Also controlled by device N" on both devices when two family devices share an
  address or a MAC (EC L10 made family-aware). Never a change to that device.
- **R5. Tooling.** `tools/build.sh` builds both packages from one source and
  refuses a package whose proxy, Navigator icon addresses or file name disagree.
  The ledger spec checks both frames. `deploy.py`, the manifest, the devloop
  trees, the probe builder and the Windows helper each learn the second package
  (PX35).
- **R6. The manual.** Each package's Documentation tab says which proxy it has
  and points at the other. A chapter covers the swap of section 6, the way back,
  and "never Update Driver a device with the other package; never `<replaces>`;
  never delete and re-add to fix".
- **R7. Frames.** The projector package's frame is settled before its first
  device anywhere (G0), its first build carries the icon pair and whatever K17
  decides for Navigator, and, once K12 has chosen the projector package, the tv
  package's capabilities never change again. If K12 rules the projector proxy
  out, the house stays on the tv package, and #40's declaration goes into it
  only on the tv-proxy icon probe's result, at the one reboot #40 plans for
  (PQ2).
- **R8. Not built:** an import action, `<replaces>`, and any call that binds,
  unbinds, renames or adds another device (section 5).
- **R9. Records.** [`../status.md`](../status.md) still says nothing is
  installed, and the project's `CLAUDE.md` still says the projector is on
  AWOL's driver, while the house runs build 40 (PF22): bring both up to date
  before the contract cites them.

## 11. Control4 guidelines

Checked against [`../c4-av-guidelines.md`](../c4-av-guidelines.md):

- **A1** (one display proxy, kept for the life of the driver): met by making
  the projector proxy a second driver (PF1, PF2), not by changing the first.
- **A34** (proxy connection 5001, class `TV`): the projector proxy's class is
  undocumented (PF19). The probe uses `TV`, as the one community projector
  driver does ([`05-control4-side.md`](05-control4-side.md) §2.2, the 5001 row, REPORTED);
  PQ1 shows whether Composer accepts it.
- **A46** (the proxy's `name` is the device's default name): both packages may
  keep "AWOL LTV-3500 Pro", which is why section 6 renames the old device first.
- **A85** (update in place, the file name unchanged): each package keeps its
  own file name for ever (PX1), and the manual's update rule is per package.
- **A86** (`<replaces>`): not used, now for our own tv package as well (PX4).
- **PP 116/_1, through EC F14** (Control4 owns sources and paths, and a driver
  does not select them): every binding and end-point change is the Windows
  session's, never the driver's (section 5, R8).

No departure from the guidelines is needed for the swap itself.

## Open questions

Each question is a read or a test that would settle a point, with who can run it
and whether it needs a controller reboot. None of them sends anything to the
projector, except PQ13.

| # | Question | Settled by | Who | Reboot? |
| --- | --- | --- | --- | --- |
| PQ1 | **K12 for this purpose.** With `awol_probe_tv` and `awol_probe_projector` in scratch rooms: is the projector probe offered and defaulted as the Video End Point; does 7000 bind itself; which proxy events, commands, conditionals and variables does each show in Programming; how does each look in Navigator (Watch, Devices, its control screen) and on a Halo | the K12 steps of [`../../tools/probes/README.md`](../../tools/probes/README.md), plus the Halo | WS reads Composer; the owner looks at a Navigator and a Halo | no: probes are new drivers (V64 reading; if Composer asks "Restart Director?" at the probe install, PF7 is answered the other way and the round stops) |
| PQ2 | **K17 on both proxies, Navigator icons included (#40).** The current `awol_probe_icons` is tv-based and declares no `navigator_display_option`, so no probe tests it on either proxy. Two variants in the same round, a tv-proxy one and a projector-proxy one, each declaring it with the Navigator set at its own file name's address, so #40 has an answer whichever proxy K12 picks | two new probe variants | the VM builds them; WS installs them; the owner looks at a Navigator and a Halo | none expected for a new driver (as PQ1) |
| PQ3 | **K6 for the projector proxy.** Does adding a projector-proxy device to a room whose end point is a tv device move the end point; can one receiver output feed two devices' HDMI 2 at once (a move with no gap) | the probes in a scratch room | WS | no |
| PQ4 | **K8 and K9a across two file names.** `GetDevices` with both probes' file names in one filter; `GetBindingsByDevice` on the other probe's static 6001; a second `CreateServer` on 4352 failing; `DestroyServer` freeing it | the probe actions, with their Lua Output | WS; the VM reads the log | no |
| PQ5 | **AFK1 across files.** Does `SendToDevice` from a device of one probe file reach the other file's `ExecuteCommand`, undeclared names included | two probe devices | WS | no |
| PQ6 | **What right-click ▸ Update Driver offers.** On an `awol_probe_tv` device, open the picker, record what it lists and how (any filter by driver or proxy), and Cancel in the picker. **No file is chosen:** whether a Cancel comes before the apply can be learnt only after choosing, when the file may already be applied; the Hue record shows only the same-file "Versions are equal… overwrite?" prompt; and the recovery would be a restore of the whole house project (Hue, Modern Forms and everything else), after which EC L15 leaves unknown for every driver whether the `PersistSetValue` store comes back. R3's guard and the manual cover the case, so a test with the wrong file is not worth that risk | a read of the picker, on a probe in a scratch room | WS | no (nothing is applied) |
| PQ7 | **The Watch list across a path gap.** Does a source keep its visibility and its place when its only path to the room's end point is broken for a minute and then made again | a probe source and two probe end points in a scratch room | WS | no |
| PQ8 | **The room's end point combo box.** Can WS read and set the Video End Point through UI Automation and MSAA (PF24) | a read-only look first | WS | no |
| PQ9 | **Favourites and Halo.** Where the house's Navigator favourites and Halo favourites live, and whether any names the display device | the owner's phone, touch screen and Halo; WS reads each Halo device's pages | the owner; WS | no |
| PQ10 | **Find and Replace in a Script.** Can it swap a line's device (a shortcut for C7; MF's open H9) | a scratch script | WS | no |
| PQ11 | **The house's own lines.** Which scripts, agents and conditions name the old device today | S1's Copy All files | WS | no |
| PQ12 | **The display proxies' file names** as `GetDevices` reports them, for R3 | a probe prints its own entry | WS; the VM reads the log | no |
| PQ13 | **A second 4660 `Power_Off` on the open power-off dialog** (PX10): does it cancel the off. Only if the contract wants the evidence, since the swap forbids two armed devices anyway | `tools/hwcheck.py`, one step added to its allow-list | the VM, after the owner says the room is free; the owner watches the screen | no |
| PQ14 | **The Hue sync box after the cutover.** Does its Status still follow Example Room (PX22) | a read in Composer, never a message to the Hue session | WS | no |
| PQ15 | **A new driver's first install.** Does installing a package whose capabilities no installed driver has ask "Restart Director?" (PF7). PQ1's first probe install answers it | the probe install | WS | it would answer whether one is needed |
| PQ16 | **For the owner, in an issue labelled `question`:** (a) delete the stock device in sitting 3, or keep it as the way back to AWOL's driver; (b) keep the tv package maintained for other dealers (recommended: yes); (c) the projector package's file name and `<name>`; (d) any minimum time between sittings 2 and 3 (recommended: none) | his answers | the owner | no |
