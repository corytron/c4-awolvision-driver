# Edge cases and lifecycle policy: the projector and the network

> **Research (2026-12-02), written before the v1 contract.** Read-only desk
> research: no packet was sent to any device for it. It lists what an AWOL
> Vision LTV-3500 Pro and the network around it do over the years a driver
> lives with them, and recommends per case what the driver does **on its
> own**, what it only **offers** (one click in Composer), and what is
> **forbidden without a click**. The Control4 side (Director, Composer, the
> project, the move from AWOL's own driver) is a sibling note,
> `docs/edge-cases-control4.md`, written at the same time; where the two
> disagree on a Control4 fact, that note wins. The v1 contract decides; until
> it does, the recommendations here are proposals.

The projector differs from the owner's other devices in four ways, and most
rows below follow from them:

1. **It cannot be asked whether it is on.** PJLink's power query always
   answers "on" and only proves that the PJLink app is running; nothing
   answers in standby. Power truth is "which ports answer", plus the second
   server's power query once it is tested.
2. **It has two control servers with opposite traps.** PJLink on TCP 4352 is
   one thread with no timeout: one idle client blocks everyone. The second
   server on TCP 4660 is threaded but drops two commands that arrive in one
   read, answers nothing to what it does not know, and has no command ids.
3. **Its only network power-on is Wake-on-LAN**, which is fire-and-forget, and
   its two power-off paths are different things: the remote's standby
   (reached through a key that Android treats as a toggle) and a full
   shutdown from which a wake is not proven.
4. **It is an Android box that forgets.** Firmware updates are reported to
   reset it to factory settings, which most likely switches PJLink off again, and the
   setting that makes notifications reach the controller cannot be read or
   written over the network.

## Rules behind every row

The Hue and Modern Forms projects' three rules hold (the project is the
owner's; nothing is lost by waiting; the Control4 device is the identity and
the physical unit is re-pointable). For a projector they read, with the rest
that this note adds:

1. **Control4 is the source of truth.** The driver changes the projector only
   when Control4 asks (a proxy command, programming, an action), or as a step
   of a sequence such a request started. A poll that finds the projector
   different from what Control4 believes is reported, never "corrected".
2. **The projector is known by its MAC, never by its address, name or model
   strings.** Every first answer after a silence is checked against the stored
   identity before any command that changes state.
3. **A command lands only when a read says so.** `OK`, `k01y` and a clean TCP
   close are receipts, not results.
4. **A command whose bytes were written may have run.** Non-idempotent
   commands (keys, steps, toggles) are never retried once written.
5. **Nothing destructive, ever, without a click**: no full shutdown by
   default, no factory reset, locks, language or clock commands at all.
6. **Every degradation has one plain `Status` line** that names the likely
   cause and the fix in the projector's own menu, and a programming event.
7. **Private data stays private.** The MAC and the PJLink password are
   configuration; the password and any digest are never logged.

## Marks and sources

Every claim carries one mark:

- **KNOWN** with its source and kind: **WIRE** (seen on the owner's unit,
  `00`), **CODE** (read in AWOL's public firmware, build 20250506, the build
  the unit runs, `04`), **DOC** (AWOL's or the PJLink specification's own
  text, as summarised in `01` and `03`), **SDK** (the DriverWorks reference),
  **REPORTED** (a third party says so).
- **UNKNOWN** with the hardware check (H1 to H20, section 9) that settles it.
- **ASSUMED** for an inference nobody has shown.

| Key | Source |
| --- | --- |
| `00` | [`research/00-summary.md`](research/00-summary.md), the cross-check and the read-only probe of the unit |
| `01 §n` | [`research/01-vendor-docs.md`](research/01-vendor-docs.md), what AWOL publishes |
| `02` | [`research/02-existing-drivers-teardown.md`](research/02-existing-drivers-teardown.md), AWOL's drivers |
| `03 §n` | [`research/03-pjlink-wol.md`](research/03-pjlink-wol.md), PJLink and Wake-on-LAN as standards |
| `04 §n` | [`research/04-platform-community.md`](research/04-platform-community.md), the firmware analysis |
| `05 §n` | [`research/05-control4-side.md`](research/05-control4-side.md), the Control4 side |
| `API x/y` | `~/c4-tools/reference/docs-driverworks-api/source/includes/x/y.md` |
| PC-2024 | projection.center, LTV firmware update of 2024-11-15 (resets to factory, USB/HDMI auto-detection switches): https://projection.center/blog/news/new-features-and-improvements-in-the-firmware-update-for-awol-vision-ltv-models.html |
| HKW-2024 | heimkinowelten.de, 2024-10-30 (resets to factory, PJLink fault fixed on the Pro models): https://en.heimkinowelten.de/neues-performance-update-fuer-awol-vision-laser-tvs/ |

## Names used below (proposals; the v1 contract fixes them)

Property names follow `05 §4.5` where it has one.

| Name | Kind | What it shows or does |
| --- | --- | --- |
| `Status` | property | One line: what the driver is doing, or what is wrong and how to fix it. |
| `Power State` | property | Standby / Waking / On / Turning Off / Not Answering. |
| `Control Ports` | property | Per server: answering, switched off, busy, password required, password rejected, not answering. |
| `Projector Identity` | property | The MAC the driver keys on, how it was learned, the model strings, the projector's own name. |
| `Firmware` | property | The version strings and the date the driver last saw them change. |
| `Current Input` | property | The input as read back, or "Android (home or app)". |
| `Picture` | property | Laser blank as Control4 last set it (no true read-back exists, R6). |
| `PJLink Password` | property, password | Empty unless the owner set one on the projector (S3). |
| `MAC Address Override` | property, editable | The dealer's typed wired MAC; wins over a learned one. |
| `Last Action` | property | The result of the last action clicked, including what can undo it. |
| `Attention` | property | Items that need the owner, one per line; each clears itself when its cause goes. |
| Events | programming | Turned On Outside Control4, Turned Off Outside Control4, Power On Failed, Projector Not Answering, Projector Answering, Projector Settings Reset, Projector Changed. |
| Actions | Composer | `Find Projector`, `Use This Address`, `Use This Projector`, `Use Previous Projector`. |

## 0. Facts the policy rests on

| # | Fact | Mark |
| --- | --- | --- |
| F1 | **PJLink, TCP 4352**, runs only while the menu switch is on. One thread: accept, greeting, one line read, execute, reply, close, then the next accept. No read timeout when no password is set. With a password, a wrong digest or 30 s without one gets `PJLINK ERRA` and a close. A client that closes without sending a line sends the server back to `accept()` without closing that socket. | KNOWN, CODE `04 §2.1`; one command per connection and the greeting with its stray space WIRE `00` |
| F2 | **A second server, TCP 4660**, starts at every boot and every connectivity change, with no menu switch. One thread per connection, so a kept connection works. Each read of up to 100 bytes is matched as a whole against a table: two commands in one read, or one split over two, match nothing and get no answer. Answers are `k01y` (accepted), `k01n` (refused) or query text; an unknown command gets silence. "Power_Off" answers `k01y` first and then injects Android's power key. | KNOWN, CODE `04 §2.2`; the port is open on the unit, WIRE `00`; **no command has been sent to it yet**, so every 4660 behaviour below is CODE, not WIRE |
| F3 | `POWR ?` is hard-coded to 1; `POWR 1` does nothing; `POWR 0` is a full Android shutdown. | KNOWN, CODE `04 §2.1`; `POWR ?` = 1 on every try, WIRE `00` |
| F4 | **Power-on over the network is Wake-on-LAN only.** The 4660 app switches Ethernet WOL on at every start of its own; Wi-Fi wake is a separate control. `C4:SendWOL` broadcasts to the MAC, gives no confirmation, works on the local network only and is documented as not working over Wi-Fi. | KNOWN, DOC `01 §1.2`; CODE `04 §2.2`, `§5`; SDK `API 32_serial_network_device/_22-SendWOL` |
| F5 | Suspend-to-RAM is enabled and the power key does not shut down, so the remote's standby is most likely a suspend. Which standby states Wake-on-LAN wakes, and how fast, is the main open question. | KNOWN props, CODE `04 §5`; behaviour ASSUMED; UNKNOWN H7 |
| F6 | **UDP 4352, outbound**: the PJLink app sends `%2LKUP=<MAC>` when the network comes up, `%2POWR=1` once after that, and `%2INPT=3x` when the TV app changes source, all to the "remote IP" setting. **It sends no `%2POWR=0`.** The setting is not an access list. **UDP 4352, inbound**: `%2SRCH` is answered with `%2ACKN=<MAC>`. | KNOWN, CODE `04 §2.1`; the unit answers a host that is not the remote IP, and `ACKN` carries a MAC, WIRE `00` |
| F7 | **Identity over the network.** `INF1`, `INF2`, `INFO` are fixed strings for the whole LTV family; `NAME` is the projector's own name or `AWOL`; `SNUM` is not implemented; `SVER` gives software, MCU and DLP versions; `CLSS ?` answers `CLASS2`. 4660 has a MAC query. So **the only per-unit identity the network offers is a MAC.** | KNOWN, CODE `04 §2.1`, `§2.2`; `CLASS2` and the identity strings WIRE `00`; the conclusion ASSUMED from those |
| F8 | `INPT 3x` answers `OK` after broadcasting a source change, not after the change; `INPT ?` answers `ERR3` whenever an Android screen (home, settings, an app) is in front, and `0` for other sources. AV mute `AVMT ?` returns a stored value, not the laser's state. | KNOWN, CODE `04 §2.1` |
| F9 | An unknown PJLink command gets no reply: the connection is just closed. | KNOWN, WIRE `00`, CODE `04 §2.1` |
| F10 | Something holds the single PJLink thread for 30.0 s at a time, almost continuously; a new connection waits 9 to 30 s for its greeting. Since the server has no timeout without a password (F1), the 30 s is the other client's. | KNOWN, WIRE `00`; that the holder is AWOL's driver ASSUMED; check H4 |
| F11 | Remote key presses over PJLink (`%2RCNC n`) are injected synchronously, so a busy screen delays the reply and the next accept. | KNOWN, CODE `04 §2.1` |
| F12 | Firmware updates are reported to reset the projector to factory settings. The factory reset itself is in the menu (About, Restore). AWOL's integration note tells installers to factory-reset a projector that ever had a PJLink password. A late-2024 update fixed a PJLink fault on the Pro models whose recovery was toggling the PJLink switch. | REPORTED PC-2024, HKW-2024, `01 §5`; DOC `01 §1.1`, `§2`; the fault REPORTED `01 §3` |
| F13 | Boot: AWOL's ELAN note says about 90 s until the projector is controllable over the network; one review says about 30 s to the HDMI picture. | DOC `01 §3`; REPORTED `04 §5` |
| F14 | The projector is a CEC "TV" with CEC on every HDMI port. | KNOWN, CODE `04 §2.4`; behaviour UNKNOWN, H17 |
| F15 | Menu items that act on their own: Default Source (last time, home, an input), a sleep timer, a standby light; late-2024 switches for USB and HDMI auto-detection. | DOC `01 §2` (2022 menu guide); the switches REPORTED PC-2024, what they do UNKNOWN, H18 |
| F16 | Control4 tools the detection relies on: `C4:GetDeviceMAC(binding)` reads the controller's ARP table and returns nil when the device sleeps; `C4:CreatePingClient` (OS 3.3.1+) pings in 5 s rounds; a UDP `C4:CreateServer` reports the sender's address, and one controller port has one listener; `C4:SetBindingAddress` moves a binding; the TCP client's `OnError` gives a system error code and message, and `Close` cancels a pending connect. | KNOWN, SDK `API 32_serial_network_device/_7-GetDeviceMAC`, `API 23.5_ping/_1-CREATEPINGCLIENT`, `_2-C4PING`, `API 33_server_sockets/_2-CreateServer`, `_5-OnServerDataIn`, `API 32_serial_network_device/_16-SetBindingAddress`, `API 14_lua_tcp_client/_8-OnError`, `_1-Overview` |

### What each state looks like from the controller

The detection in every section uses this table. Only the ports of the
"On" row are WIRE; the rest is CODE plus inference, and H7 fills it in.

| Projector state | Ping | TCP 4352 | TCP 4660 | UDP from the projector |
| --- | --- | --- | --- | --- |
| On, PJLink switched on | answers (ASSUMED) | greeting at once if no other client holds it (WIRE) | accepts (WIRE) | `%2INPT=` on source changes (CODE) |
| On, PJLink switched off | answers (ASSUMED) | refused (ASSUMED: no listener, F1) | accepts (CODE) | none (CODE: the PJLink app sends them) |
| On, Android hung | answers (ASSUMED) | accepts, no greeting (ASSUMED) | accepts, no reply (ASSUMED) | none |
| Screen dark but Android awake (if this state exists) | answers | as "On" | as "On"; its power query may tell (UNKNOWN, H1, H7) | none |
| Booting | answers once the network is up | refused until the app starts (ASSUMED) | refused until boot completes (ASSUMED from CODE `04 §2.2`) | `%2LKUP`, then `%2POWR=1` (CODE) |
| Suspend (the remote's standby, F5) | silent (ASSUMED) | timeout or host unreachable (ASSUMED) | same | none (CODE: no `%2POWR=0`) |
| Full shutdown, or mains just restored | silent (ASSUMED) | same | same | none |
| Unplugged, cable out, address moved | silent | same | same | none |

The driver cannot tell the last three rows apart from outside. It can tell a
host that answers ping or refuses (it is there) from one that is silent (it is
not), if `OnError`'s system codes separate "refused" from "timed out" and
"unreachable" (ASSUMED from F16; the dev loop shows it without touching the
projector).

## 1. Address and identity

Columns in every section: the case; what happens on the wire; how the driver
detects it; what it does (**auto** / **offered** / **forbidden** without a
click); what Composer shows; how it is undone.

| # | Case | On the wire | Detection | Driver | Composer shows | Undo |
| --- | --- | --- | --- | --- | --- | --- |
| A1 | **The projector gets a new DHCP address** (no reservation; a lease that expired while it slept; a new router) | The old address goes silent. At the new address it answers as before. It sends `%2LKUP=<MAC>` and `%2POWR=1` from the new address only when its network comes up (boot, resume, link up) (KNOWN, CODE `04 §2.1`); a lease renewal that keeps the link up is not such an event (ASSUMED). It answers a broadcast `%2SRCH` with its MAC (KNOWN, WIRE `00`). That a lease expires during a long suspend and the address changes on wake is ASSUMED (ordinary DHCP). | Silence at the bound address past the confirm window; then, if the controller can listen on UDP 4352 (a Control4-side question, `05 §3.3`), a datagram from another address carrying the stored MAC; or a search reply with the stored MAC. Wake-on-LAN still wakes it (it goes by MAC), so the typical sign is **a wake that "fails" while the projector actually came on elsewhere**. | **Auto:** report; keep Wake-on-LAN working; on a power-on that gets no answer, send one `%2SRCH` and look for the stored MAC. **Recommended for the contract (decision Q1):** an automatic, guarded follow, as the Modern Forms project settled for its fans: move the binding (`C4:SetBindingAddress`, F16) only when the new address came from the projector itself (a datagram or search reply with the stored MAC), a TCP read there succeeds, and the controller's ARP entry for it (`GetDeviceMAC` after that read) shows the stored MAC; at most a few follows a day; logged in `Last Action` with the old address. **Offered:** `Find Projector` (search, list what answers, stored MAC first) and `Use This Address`. **Forbidden:** following on a name, a model string or an unconfirmed datagram; scanning addresses. | `Status` "Projector not answering at 10.0.2.160 since 14:02 (standby, power, cable, or a new address; reserve its address in the router)". After a follow: `Last Action` "Same projector (MAC 00:00:5e:00:53:01) now at 10.0.2.161; was 10.0.2.160". | `Use This Address` with the old address, or retype it in Composer's Network tab. The manual recommends a DHCP reservation for the wired MAC. |
| A2 | **Another device takes the old address** | Something else answers there, or refuses: a host without 4352 and 4660 (refused), another brand's PJLink projector (greeting, different `INF1`/`INF2`), or another LTV (identical strings, F7). | The identity check on the first contact after any silence: the ARP MAC after the contact differs from the stored one; a 4660 MAC query or a search reply, when available, confirms. Two sources must agree before "another device" is declared, because ARP can mislead (A6, N3). | **Auto:** from then on, only identification reads go to that address; every command that changes state is held back. **Offered:** `Find Projector`, `Use This Address`. **Forbidden:** any control command (power, keys, input) to a device whose identity does not match; adopting it. | `Status` "10.0.2.160 now answers as another device (MAC 00:00:5e:00:53:02), not this projector (00:00:5e:00:53:01): nothing is sent there". `Attention` at once. Event Projector Changed. | Nothing to undo: the driver sent nothing. |
| A3 | **Replaced by another unit of the same model** | Identical model strings, a new MAC, factory settings: PJLink most likely off, so 4352 refused while 4660 answers (ASSUMED: AWOL's setup asks installers to switch PJLink on, `01 §2`); its own DHCP lease, so probably a new address too. | As A2 (MAC mismatch), or as A1 plus A2 when the address changed as well. | **Auto:** nothing is sent but reads; report. **Offered:** `Use This Projector`: learn the new MAC, keep the old one in history, re-measure what the new unit offers, and list what its menu needs (PJLink switch, remote IP, WOL). **Forbidden:** adopting it by itself: in a house with two projectors, that steals the other room's. | `Status` "A different AWOL projector answers at 10.0.2.160 (MAC 00:00:5e:00:53:02). If it replaces this one: Use This Projector". | `Use Previous Projector` restores the stored MAC (the driver keeps the last few identities). |
| A4 | **Replaced by a different AWOL model** | The LTV-2500 and LTV-3000 Pro share this firmware image (KNOWN, CODE `04 §1.1`) and should behave the same (ASSUMED); the plain LTV-3500 hides PJLink (REPORTED `03 §9.1`). The Aetherion and Valerion run another firmware line: sessions kept, a working `POWR 1`, `%3` commands, wake only on the Wi-Fi MAC (REPORTED `03 §9.1`, `02`). | MAC mismatch first (A2). Then a fingerprint: `CLSS ?` text (`CLASS2` here, WIRE), the `SVER` format, `INST ?`, whether 4660 answers. | **Auto:** as A3. **Offered:** `Use This Projector` only for an LTV-family fingerprint. **Forbidden:** sending the LTV's quirk commands (4660, `RCNC`, the WOL-only power sequence) to another firmware line; v1 supports the LTV family (`CLAUDE.md` scope). | `Status` "An AWOL projector of another line answers at 10.0.2.160; this driver controls the LTV series only". | As A3. |
| A5 | **Two projectors in one project** | Identical model strings; one MAC each; a magic packet wakes only the MAC it carries (KNOWN, DOC `03 §10.1`). Each sends notifications to its own remote IP, both possibly this controller; both answer a search. | Each Control4 device keys on its own MAC. Datagrams are dispatched by sender address and the MAC they carry. One UDP 4352 listener per controller (F16) is the Control4 side's design. | **Auto:** key everything on MAC. **Forbidden:** one device following an address (A1) to a projector whose MAC another device of this driver owns. | `Projector Identity` shows each MAC and the projector's own name, so the dealer can tell them apart (rename them in their menus if needed). | — |
| A6 | **The projector moves from Ethernet to Wi-Fi** | The Wi-Fi interface has its own MAC (KNOWN, DOC `01 §2`: About shows both) and most likely its own DHCP lease (ASSUMED). Wi-Fi wake is a separate control the 4660 app does not arm (KNOWN, CODE `04 §5`), `C4:SendWOL` is documented not to work over Wi-Fi (KNOWN, SDK), and on AWOL's newer line only the Wi-Fi MAC wakes it (REPORTED `03 §9.1`). Whether this model wakes over Wi-Fi at all is UNKNOWN (parked: the house is wired). Android 9 does not randomise the Wi-Fi MAC by default (ASSUMED; a developer option there). Which MAC `%2ACKN`, `%2LKUP` and the 4660 MAC query report on Wi-Fi is UNKNOWN (H2 covers the wired case). | At the new address (A1) the ARP MAC is not the stored wired MAC. If the projector's own report still names the stored MAC, it is the same unit on another interface; if not, the driver cannot tell a move from a replacement. | **Auto:** report; keep the wired MAC as the wake MAC. **Offered:** add the Wi-Fi MAC as a second wake MAC (both get the packet); `Use This Projector` if it really is another unit. **Forbidden:** replacing the wired wake MAC by itself; treating it as a new projector by itself; claiming network power-on works over Wi-Fi before one wake has succeeded. | `Status` "Projector answers on another network interface (Wi-Fi?) with MAC 00:00:5e:00:53:02; power-on from standby over Wi-Fi is not confirmed: use the wired network, or an IR power-on". | Remove the second wake MAC; `Use Previous Projector`. |
| A7 | **The learned MAC no longer matches what answers** (the general case behind A2, A3, A6) | Causes: another device (A2), a new unit (A3), another interface (A6), a Wi-Fi bridge or extender that answers ARP with its own MAC (ASSUMED, ordinary networking), a stale ARP entry. | Two sources disagree with the stored MAC: the controller's ARP after a TCP read, and the projector's own report (4660 MAC query, or `%2ACKN`). | **Auto:** hold back every state-changing command; report which sources say what. **Offered:** `Use This Projector`. **Forbidden:** overwriting the stored wake MAC; it changes only on first learning (A8) or a click. | `Projector Identity` shows each source: "learned 00:00:5e:00:53:01 (ARP, 2026-12-02); now ARP 00:00:5e:00:53:02, projector reports 00:00:5e:00:53:02". | `Use Previous Projector`. |
| A8 | **First contact** (no identity stored) | Only what the dealer's address answers. In standby nothing is learnable: ARP has no entry (KNOWN, SDK `GetDeviceMAC`) and the ports are silent. | The first successful read at the dealer-set address. | **Auto:** learn the identity (MAC by ARP after the read, cross-checked by the projector's own report when available; model strings; firmware; which ports answer and how). **Offered:** `MAC Address Override` for a projector that is never on during setup (the wired MAC from About, Information). **Forbidden:** learning from anything but the dealer's address (for example the first search reply). | `Status` "Learned the projector at 10.0.2.160 (MAC 00:00:5e:00:53:01, firmware 20250506)", or "Waiting to see the projector switched on once to learn its MAC; or type its wired MAC". | Clear the override; a typed MAC always wins over a learned one, and a disagreement is shown. |
| A9 | **The projector is renamed** in its menu | `NAME ?` changes (KNOWN, CODE `04 §2.1`). | The next identity read. | **Auto:** show it. **Forbidden:** keying on it; renaming the Control4 device after it (the project is the owner's). | `Projector Identity` "Example Projector". | — |

## 2. Settings the driver depends on

| # | Case | On the wire | Detection | Driver | Composer shows | Undo |
| --- | --- | --- | --- | --- | --- | --- |
| S1 | **PJLink switched off in the menu** (by hand, a factory reset, a firmware update) | No PJLink server, so 4352 is closed (KNOWN, CODE `04 §2.1`; refused rather than silent ASSUMED, H13); 4660 still answers (KNOWN, CODE `04 §2.2`); no notifications and no search replies (ASSUMED: the same app sends them). No network command switches PJLink on (KNOWN by absence from both command tables, `04 §2.1`, `§2.2`). | 4352 refused while 4660 answers. Without 4660 the same signature is "booting", so it counts only once it lasts beyond the boot window. | **Auto:** move every function 4660 does the same way (input, the keys it has, power-off, power status) to 4660; report what is lost: laser blank (`AVMT` has no 4660 equivalent, `04 §2.2`), the Home key (4660's ten keys have none, `04 §2.2`; whether its "Android" input stands in is UNKNOWN), notifications; re-try 4352 every few minutes and move back when it answers. **Forbidden:** switching it on through ADB or anything undocumented. | `Control Ports` "PJLink: switched off on the projector". `Status` "PJLink is switched off on the projector (after a firmware update or reset?): laser blank and Home unavailable. Switch it on in the projector's Settings, General, PJLink". `Attention`. | The owner switches it on; the driver notices by itself. |
| S2 | **Wake-on-LAN switched off in the menu** | No difference while on: no network query reads the setting (KNOWN by absence, `04 §2.2`). In standby a magic packet may not wake it. But the 4660 app re-arms Ethernet WOL at each of its starts (KNOWN, CODE `04 §2.2`), so the menu switch may lose to it after the next boot; which wins is UNKNOWN (H12). | Only a failed wake: a burst sent, nothing answers within the wake window, after the projector had gone to standby normally. Indistinguishable from mains off, a cable out or a path that drops the link in standby (N8). | **Auto:** stop the burst at the window's end; report; fire Power On Failed; an IR power-on runs only if the dealer configured one in advance (decision Q3). **Forbidden:** sending Wake-on-LAN without end; marking the projector on. | `Status` "Wake-on-LAN got no answer: check the projector's Settings, Network, WOL, its power and its cable". `Power State` Standby. | — |
| S3 | **A PJLink password is set** | The greeting becomes `PJLINK 1 <8 hex>`; the first line must carry the MD5 of seed and password; a wrong one gets `PJLINK ERRA` and a close (KNOWN, CODE `04 §2.1`; DOC `03 §3.3`). MD5 only: the firmware reading shows no SHA-256 path (KNOWN, CODE `04 §2.1`). 4660 has no authentication (KNOWN, CODE). Whether a password can be cleared in the menu without a factory reset is UNKNOWN (`01 §1.1`; H14). | `PJLINK 1` with no password configured: "required". `ERRA` with one configured: "rejected". | **Auto:** authenticate with the `PJLink Password` property (MD5); with none or a rejected one, make no further attempts with it, run on 4660, report; one rejected attempt is enough (no lock-out is known, and the firmware's check is a plain comparison, so the same password cannot succeed on a retry: ASSUMED from `04 §2.1`). **Forbidden:** advising a factory reset, as AWOL's own note does: it costs the owner every picture setting and switches PJLink and possibly WOL off again; logging the password or a digest. | `Control Ports` "PJLink: password required" / "password rejected". `Status` "The projector asks for a PJLink password: enter it in the driver's PJLink Password, or clear it in the projector's PJLink menu". | Change the property; the next command tries again. |
| S4 | **The "remote IP" setting is empty, points elsewhere, or the controller's own address changed** | Notifications go only to that address; control is unaffected (KNOWN, CODE `04 §2.1`; WIRE `00`). Empty: whether it sends anything is UNKNOWN (ASSUMED nothing; H18 reads the field). The field cannot be read or written over the network (KNOWN by absence). Whether a unicast `%2SRCH` registers the sender, as AWOL's newer line does (REPORTED `03 §7.2`), is UNKNOWN for this firmware (H3). | Only with a UDP listener: no `%2LKUP`/`%2POWR=1` within a minute of two wakes the driver saw over TCP. | **Auto:** polling is the baseline anyway; report once. **Offered:** nothing in v1; a "Register This Controller" action only if H3 shows a unicast search registers the sender, and never automatic, because the field may point at another system on purpose. **Forbidden:** taking a datagram as truth (any host can forge one, `03 §7.2`): it only triggers a TCP read, and only from the bound address or with the stored MAC. | `Status` adds "(instant updates off: set the projector's PJLink remote IP to 10.0.2.10, this controller)". | — |
| S5 | **A firmware update that resets everything to factory** | During it, a reboot and a long silence (REPORTED PC-2024; length UNKNOWN). Afterwards, most likely: same MAC and, if reserved, same address; PJLink off (S1); remote IP empty and password cleared (ASSUMED); WOL at its default but re-armed by the 4660 app (ASSUMED from F4; H12); Default Source, CEC and sleep timer at defaults (ASSUMED); the projector's name back to `AWOL` (ASSUMED from F7). Updates come over the air or from USB (DOC `01 §5`); whether they install without a prompt is UNKNOWN. | A firmware version change (`SVER`, or a 4660 version query if one is verified: the table has one named for RS-232, `04 §2.4`, content UNKNOWN), with the S1 signature and the name change, after an unexplained outage. | **Auto:** an `Attention` checklist; re-measure the ports (read-only); carry on through 4660. **Forbidden:** re-applying settings by itself: none of them is network-settable except through 4660 commands this note forbids (section 7), and the menu is the owner's. | `Attention` "Projector settings were reset (firmware 20250506 → <new>, seen 2026-12-02): switch PJLink on, set its remote IP to 10.0.2.10, check WOL, Default Source and CEC". Event Projector Settings Reset. | The owner restores the settings. |
| S6 | **A firmware update that changes behaviour** | Possible: (a) PJLink keeps sessions or gets a timeout; (b) `POWR ?` starts telling the truth; (c) a command disappears; (d) 4660 is closed or changed; (e) new commands. All UNKNOWN until it happens. | A version change triggers a read-only re-measure: `CLSS ?`, one PJLink query, one 4660 query, and, the first time a feature is used, its reply shape. A known-supported PJLink command that gets the unknown-command close (F9) twice, or a 4660 command that gets silence or `k01n` twice, marks that feature unavailable. | **Auto:** (a) nothing: one command per connection stays correct under the specification (DOC `03 §3.6`); (b) log and show, but `POWR ?` stays a hint until the contract changes; (c, d) move the function to the other server **only where the meaning is the same** (input, keys, queries); (e) nothing: the driver uses only commands it knows, and a new one waits for a release. **Offered:** a fallback that changes meaning, above all power-off by PJLink's full shutdown when 4660 is gone (P3). **Forbidden:** switching to that full shutdown by itself. | `Firmware` "20250506 → <new>, 2026-12-02". `Status` "After the firmware change: <feature> no longer answers on <port>; using <other port>". | Automatic moves reverse by themselves when the feature answers again. |
| S7 | **A factory reset from the menu** | As S5 without the version change; Wi-Fi credentials are lost (a wired unit is unaffected, ASSUMED); the setup wizard may run again (UNKNOWN). | S1 signature plus the name change, no version change. | As S5. **Forbidden:** the 4660 "restore defaults" command (KNOWN to exist, CODE `04 §2.2`) is never sent and never exposed, as an action or a programming command. | As S5. | As S5. |

## 3. Power states

| # | Case | On the wire | Detection | Driver | Composer shows | Undo |
| --- | --- | --- | --- | --- | --- | --- |
| P1 | **On** | Both servers answer (WIRE for the ports). `POWR ?` proves only that PJLink runs (F3). | A light poll: the 4660 power query once H1 verifies it, else a one-line PJLink read; one query per poll. | **Auto:** poll; nothing else. | `Power State` On. | — |
| P2 | **The remote's standby**, unasked by Control4 | The ports stop answering within seconds (ASSUMED; H7 measures). No `%2POWR=0` (KNOWN, CODE `04 §2.1`). | Two failed contacts at least 5 s apart outside any transition, with ping silent where available. A link drop (N1) shorter than that window is not reported. | **Auto:** `Power State` Standby; the proxy's OFF notification per the Control4 note; event Turned Off Outside Control4. **Forbidden:** waking it again; turning the room off (an opt-in for the Control4 side). | `Status` "Turned off outside Control4 at 21:14 (remote, timer, or power)". | — |
| P3 | **Full shutdown** (PJLink `POWR 0`, sent by another system: AWOL's driver still in a room's path, Home Assistant's PJLink integration, a test tool) | A reply, then `sys.powerctl=shutdown` (KNOWN, CODE `04 §2.1`). Whether Wake-on-LAN wakes it from there is UNKNOWN (H7c). | Looks like P2 from outside. Only a later wake that fails points to it. | **Auto:** as P2; if the next wake fails, `Status` names this cause too. **Offered:** a dealer setting "Power off by full shutdown", default off, explained (decision Q5). **Forbidden:** sending `POWR 0` by default or as a fallback. | `Status` on a failed wake: "… or it was shut down fully (a PJLink power-off from another system?): switch it on with its remote". | — |
| P4 | **Mains power cut, then restored** | Silence. On restore it either boots by itself (then `%2LKUP`, `%2POWR=1`, ports) or stays in standby (UNKNOWN, H10). Whether Wake-on-LAN works from that cold standby before any boot has re-armed it is UNKNOWN (H10). AWOL's manual says to switch off with the power button, never by cutting the mains while it runs, and to unplug for a minute if Android hangs (DOC `01 §3`). | P2 signature; then either P8 (it came on) or nothing until a wake. | **Auto:** report both. **Offered (decision for the contract):** "If the projector turns on by itself while its room is off: leave it on (default) / put it back in standby after N minutes". **Forbidden:** waking it to match Director's belief after power returns; powering it off because it came on, unless the owner chose that. | As P2, then as P8. | — |
| P5 | **Booting** (after a wake or the remote) | Ping first, then the ports; which server first and how long is UNKNOWN (H7); ~90 s to controllable per AWOL (DOC `01 §3`); a suspend resume should be faster (ASSUMED). The specification allows about 10 s of unreliable answers after power-on (DOC `03 §3.5`). `INPT ?` answers `ERR3` until the TV app is in front (KNOWN, CODE). | The driver's own WAKING state, or a datagram (P8). | **Auto:** queue with deadlines: the latest input wins; a power-off becomes the desired state (P14); key presses are dropped with a reason, never queued. `Status` counts the seconds. **Forbidden:** replaying key presses later. | `Power State` Waking; `Status` "Waking the projector (35 s)…". | — |
| P6 | **Turning off** (after the driver's own standby) | The ports go away over some seconds (UNKNOWN, H7). AWOL's driver has a 15 s power-off delay by default, described as the time to reach a full off (KNOWN, `02`). An "on" sent before a shutdown completes fails (KNOWN for the full shutdown, `04 §4`; ASSUMED for the suspend). | The driver's own TURNING_OFF state. | **Auto:** hold TURNING_OFF until two silent contacts and a minimum hold; a power-on during it is kept, and Wake-on-LAN bursts run through the window and beyond (a packet to a projector still on is harmless, P7). **Forbidden:** reading "on" from a port that still answers during the window. | `Power State` Turning Off. | — |
| P7 | **A wake packet while already on** | A network card in normal operation ignores magic packets (ASSUMED from `03 §10.1`; H9). | — | **Auto:** allowed; the driver's power-on always reads first when the projector answers, so this happens only when its state is stale. **Forbidden:** using a toggle to power on (P16, section 7). | — | — |
| P8 | **Turned on outside Control4** (remote, CEC, the streaming stick, a timer) | `%2LKUP` and `%2POWR=1` when the network comes up (KNOWN, CODE `04 §2.1`; that resume counts as "comes up" ASSUMED); the ports answer. | A datagram at once, or the standby poll: one connect attempt or one ping round every 30 to 60 s. | **Auto:** `Power State` On; ON notification per the Control4 note; event Turned On Outside Control4. **Forbidden:** selecting an input, turning a room on, or turning it back off. | `Status` "Turned on outside Control4 at 19:02". | — |
| P9 | **Turned off outside Control4** (remote, CEC, the sleep timer, an auto-off) | As P2. The menu has a sleep timer (DOC `01 §2`). | As P2. | As P2. | As P2, naming the sleep timer among the causes. | — |
| P10 | **Auto-off with no signal** | Whether this model has one is UNKNOWN (AWOL documents none; the USB/HDMI auto-detection switches are REPORTED, purpose UNKNOWN, H18, H19). | As P2. | As P2. **Offered:** nothing on the projector (no network command reaches these settings); the manual recommends switching such timers off, since Control4 owns power. | As P2. | — |
| P11 | **Overheating or a fault** | No error status over the network: `ERST` is not implemented (KNOWN, CODE `04 §2.1`). A blocked laser outlet blinks the power LED red five times (DOC `01 §3`). 4660 has a temperature query (CODE; untested, units UNKNOWN). | As P2. | **Auto:** as P2; if the temperature query is verified, log the last reading before the silence. **Forbidden:** waking it again by itself after an unexpected off: it may be protecting itself. | As P2, "(…, a fault, or power)". | — |
| P12 | **Android hung** | Ping answers; TCP accepts (the kernel does that); no greeting, no 4660 reply (ASSUMED). AWOL's fix is a minute unplugged (DOC `01 §3`). | Both servers accept but stay mute across three attempts a minute apart. | **Auto:** report, back off to one attempt every few minutes. **Forbidden:** connection storms. | `Status` "The projector's software is not responding; AWOL's manual says to unplug it for a minute". | — |
| P13 | **Power-on with no MAC known** | Nothing can wake it over the network (KNOWN, SDK `SendWOL`). | No stored MAC. | **Auto:** report; IR power-on if configured. **Offered:** `MAC Address Override`. | `Status` "Cannot switch the projector on: its MAC is not known yet (switch it on once with its remote, or type its wired MAC)". | — |
| P14 | **Power-off while waking or booting** | The projector keeps booting whatever the driver does (ASSUMED). | Desired state flips. | **Auto:** the last command wins: stop the wake bursts; if the projector comes up anyway, put it to standby once a fresh read says it is on (section 7's rule for the toggle). | `Power State` Waking, then Turning Off. | — |
| P15 | **Power-on while turning off** | See P6. | Desired state flips. | **Auto:** as P6. | `Power State` Turning Off, then Waking. | — |
| P16 | **A screen-dark state with Android awake**, if it exists (some Android TVs go dark before they suspend) | UNKNOWN (H7a). The ports would answer; `POWR ?` says 1 anyway (F3); the 4660 power query may or may not tell (H1). Android's power key, which 4660's "Power_Off" injects (KNOWN, CODE `04 §2.2`), wakes a dark screen instead of darkening it (ASSUMED: standard Android behaviour). | Only the 4660 power query, if it distinguishes it. | **Auto:** if H7 finds this state and the power query tells it apart, treat it as Turning Off. **Forbidden:** sending 4660's power key unless a read just said the projector is on and lit. | — | — |

## 4. The control servers' own traps

| # | Case | On the wire | Detection | Driver | Composer shows | Undo |
| --- | --- | --- | --- | --- | --- | --- |
| T1 | **Another client holds the single PJLink thread**: AWOL's driver during the move (F10), Home Assistant's PJLink integration (it keeps a session up to 25 s idle, `03 §9.3`), a network scanner, a second Control4 device for the same projector, a PJLink test tool | TCP completes in the backlog (ASSUMED); the greeting comes only when the other client lets go (KNOWN, WIRE `00`). If the driver gives up and closes first, the server later accepts a dead socket, reads end-of-file and returns to `accept()` without closing it (KNOWN, CODE `04 §2.1`; that Android's garbage collector frees it later ASSUMED). | Greeting latency over a short limit (3 s proposed). Repeated delays mean "busy". | **Auto:** give up that attempt after the limit; send the command through 4660 if 4660 has a command with the same meaning; otherwise retry an idempotent command once after a back-off and drop a non-idempotent one with a reason; after two busy attempts in a row, rest PJLink for 30 s, growing to 5 min. **Forbidden:** waiting with the connection open (the driver would become the blocker); opening several connections to queue up (each abandoned one costs the projector a socket). | `Control Ports` "PJLink: busy (another system holds it, 28 s)". `Status` "The projector's PJLink port is held by another system (AWOL's driver? Home Assistant? a network scanner?); commands use its second control port meanwhile". | — |
| T2 | **The driver itself wedges PJLink**: a connection opened but no line sent, because the controller rebooted or the network dropped in between | Without a password the thread then waits forever (KNOWN, CODE `04 §2.1`: no timeout); recovery needs a restart of the PJLink app (a network change or boot, KNOWN CODE `04 §2.1`, whether a second start can rebind the port UNKNOWN, H11) or the switch toggled (REPORTED fix, `01 §3`). | Greeting never comes across three attempts over more than a minute, with nothing else plausible. | **Auto:** prevent it: connect only with the line ready, and write it the moment the greeting arrives. If it happens anyway: run on 4660, report. **Forbidden:** "pinging" PJLink with connections that carry no line. | `Status` "The projector's PJLink port is stuck; it recovers when the projector restarts (standby and on) or PJLink is switched off and on in its menu". | — |
| T3 | **Commands while Android is busy** (just booted, an app launching, a dialog) | Key injection is synchronous (F11): late replies, a late next accept. A key lands on whatever has focus, including a system dialog such as an update prompt (ASSUMED). | Reply latency. | **Auto:** a generous reply limit for keys (proposal: 5 s); one key in flight, further presses dropped while it is (a backlog of arrows moves the cursor late and unpredictably); never resend a written key. **Forbidden:** the driver pressing keys on its own (to dismiss a dialog, to "get to" an input): it could accept a firmware update prompt, which resets the projector (S5). Inputs go by `INPT` or 4660's input command, never by key sequences. | Log "key 'OK' took 3.8 s". | — |
| T4 | **`INPT ?` answers `ERR3` outside the TV app** | KNOWN, CODE `04 §2.1` (F8). | `ERR3` on `INPT ?`. | **Auto:** read it as "an Android screen is in front": `Current Input` "Android (home or app)", not an error, never a failed command, never a trigger to select an input outside a sequence (R2). | `Current Input` "Android (home or app)". | — |
| T5 | **`INPT 3x` answers `OK` before the switch** | `OK` follows the broadcast, not the change (KNOWN, CODE `04 §2.1`). | Read-back by `INPT ?` after a short settle, or the `%2INPT=` datagram followed by a read. | **Auto:** confirm by read-back; within a sequence the driver started, retry once (absolute, safe) if the read-back disagrees. **Forbidden:** reporting the input changed on `OK` alone. | `Last Action` or log "HDMI 2 selected (confirmed 1.2 s)". | — |
| T6 | **Two commands in one TCP segment on 4660** | Both dropped silently (KNOWN, CODE `04 §2.2`). A TCP retransmission can merge two writes into one segment even when they were sent apart (ASSUMED, ordinary TCP). Replies carry no command id (KNOWN, CODE). | Silence. | **Auto:** one write per command; the next only after the reply, so never two unanswered commands on a connection and nothing to merge; after any timeout, close and reopen before the next command, so a late reply cannot be taken as the next one's. | — | — |
| T7 | **No reply to unknown commands** | PJLink: a close without reply (F9). 4660: silence (KNOWN, CODE `04 §2.2`). | As said. | **Auto:** the same answer twice for a command the driver believes supported marks it unsupported on that port (S6) and moves it to the other port where the meaning is the same. | `Control Ports` names the feature. | Re-measured after a firmware change. |
| T8 | **A late reply after the retry was sent** (a toggle or key run twice) | PJLink reads the line and executes it even if the client has given up and closed (KNOWN, CODE `04 §2.1`: read, execute, then reply); 4660's "Power_Off" acknowledges before it acts (KNOWN, CODE `04 §2.2`). | — | **Auto:** rule 4: once written, a non-idempotent command is never retried; an idempotent one is retried only after a read shows the target is not reached (section 7). | — | — |
| T9 | **The 30 s holds are a client's** | With no password the server has no timeout (F1), so the 30.0 s seen on the unit (F10) is the other client closing; with a password the server itself drops a silent client at 30 s (KNOWN, CODE `04 §2.1`). | — | — (input for H4 and the move from AWOL's driver.) | — | — |
| T10 | **Non-standard but harmless answers**: `CLASS2` for `CLSS ?`, a stray space in the greeting | KNOWN, WIRE `00`. | — | **Auto:** tolerant parsing (`03 §3.2`, `§9.2`). | — | — |
| T11 | **A kept 4660 connection goes half-open** (controller reboot, link drop) | One thread per connection (KNOWN, CODE), so the stale one does not block others; whether 4660 ever times a connection out is UNKNOWN (H6). | `OnError`/`OnDisconnect` or a reply timeout. | **Auto:** reconnect on any error; one connection at a time from the driver. | — | — |
| T12 | **Both servers in use at once** | Both inject into the same Android input system (ASSUMED from `04 §2.1`, `§2.2`). | — | **Auto:** one queue across both servers, one command in flight per projector. | — | — |

## 5. The network

| # | Case | On the wire | Detection | Driver | Composer shows | Undo |
| --- | --- | --- | --- | --- | --- | --- |
| N1 | **The switch port or cable drops** while the projector is on | Silence; at link-up both servers start again and `%2LKUP`, `%2POWR=1` are sent (KNOWN, CODE `04 §2.1`, `§2.2`); a new address is possible (A1). Whether a restarted server can rebind its port while an old one exists is UNKNOWN (H11; a plausible cause of the late-2024 PJLink fault, `01 §3`). | Short drops are absorbed by P2's confirm window; longer ones look like an off and an on. | **Auto:** as P2 and P8; after it comes back, the identity check (rule 2). The two events are labelled by what the driver knows ("not answering", "answering again"), not as a remote press. | `Status` "Projector answering again at 10.0.2.160 after 2 min". | — |
| N2 | **The controller's ARP entry expires** | Expected after seconds of silence (`03 §10.2`); `GetDeviceMAC` then returns nil (KNOWN, SDK). | — | **Auto:** persist the MAC; Wake-on-LAN is a broadcast (KNOWN, SDK), so ARP does not matter to it. **Forbidden:** unicast Wake-on-LAN as the only path (`03 §10.2`). | — | — |
| N3 | **Projector and controller in different broadcast domains** (VLANs, a routed IoT network, Wi-Fi broadcast filtering) | Wake-on-LAN and the search do not cross a router (KNOWN, SDK `SendWOL`, `SendBroadcast`); TCP and the unicast notifications do (ASSUMED: unless a firewall blocks them). | The projector answers TCP but the controller has no ARP entry for it after a read (ASSUMED: an off-subnet host has none). | **Auto:** report at first contact; Wake-on-LAN marked unconfirmed until one wake succeeds. **Offered:** nothing in the driver; the manual describes a directed-broadcast relay on the router. | `Status` "The projector is on another network segment (no ARP entry): Wake-on-LAN cannot reach it unless the router relays it". | — |
| N4 | **The controller reboots while the projector is on** (also a Director restart or a driver update) | The projector notices nothing; datagrams sent meanwhile are lost (UDP, DOC `03 §7.2`); ARP is empty at start (KNOWN, SDK); a PJLink exchange cut mid-way can wedge the thread (T2); a kept 4660 connection goes half-open (T11). | Driver start. | **Auto:** read before anything: identity, ports, power; take the observed state. **Forbidden:** sending anything that changes the projector at start, including re-sending the last desired state. | `Status` "Started; projector on at 10.0.2.160". | — |
| N5 | **DHCP lease changes** | See A1; the old address may go to another device while the projector sleeps (ASSUMED, ordinary DHCP), so a wake succeeds and TCP reaches the wrong host (A2). | Rule 2's identity check. | As A1, A2. | As A1, A2. | — |
| N6 | **Clocks** | Neither protocol uses the projector's clock (KNOWN by absence, `04 §2.1`, `§2.2`). 4660 can set the date and time (KNOWN, CODE). | — | **Forbidden:** setting the projector's clock. The driver's own timers use Control4 timers, not wall-clock differences (the Control4 note). | — | — |
| N7 | **A network path that drops the link in standby** (energy-saving switch ports, powerline adapters, a Wi-Fi bridge) | A standby network card keeps a slow link only if the far end keeps it (ASSUMED, ordinary networking). | As S2: a failed wake. | As S2. | As S2, plus "(or a network device between them that sleeps)". | — |
| N8 | **Broadcast cost** | Every broadcast reaches every host on the segment (KNOWN, SDK `SendBroadcast`). | — | **Auto:** bursts and searches are capped (section 7). | — | — |

## 6. The room around it

| # | Case | On the wire | Detection | Driver | Composer shows | Undo |
| --- | --- | --- | --- | --- | --- | --- |
| R1 | **The receiver switches outputs or goes off** while the projector stays on | The projector loses its signal and stays on unless a timer or auto-off acts (UNKNOWN, P10, H19). `IRES ?` may show no signal (its no-signal answer UNKNOWN, H19). The USB/HDMI auto-detection switches might jump to another input when a signal appears there (UNKNOWN, F15). | A read, or `%2INPT=` when the TV app changes source (KNOWN, CODE). | **Auto:** report a change of input as Input Changed Outside Control4. **Forbidden:** powering off or switching back by itself. | `Current Input` as read. | — |
| R2 | **The projector boots to its Android home instead of an HDMI input** (Default Source set to home or "last time", F15) | `INPT ?` `ERR3` (F8). | After a wake, the read-back. | **Auto:** when the wake was Control4's and Control4 asked for an input, select it once the projector answers, confirm by read-back, retry within a bounded window (proposal: 3 tries in 30 s). **Offered:** the manual's setup step: set Default Source to the receiver's HDMI input. **Forbidden:** selecting an input because a poll found the home screen outside such a sequence: someone may be using the projector's own apps or menu. | `Status` "Projector shows its Android home; HDMI 2 not confirmed" if the window runs out. | — |
| R3 | **Someone presses the factory remote during a driver sequence** | Whatever the key does (KNOWN: the projector obeys its remote). A power press during a wake turns it back off; Home during the input settle leaves the home screen. | Read-back. | **Auto:** the sequence's retries stop at its first confirmed success or its window; after that, the remote wins. A projector that goes silent during a wake is P9, not a failed wake to repeat. | — | — |
| R4 | **The streaming stick in the projector's own HDMI bay** (HDMI 1 inside the compartment, with its own USB power, `04 §6`, REPORTED) | Through CEC it may wake the projector or switch it to HDMI 1 (UNKNOWN, H17; the stick needs a CEC prompt to be accepted, REPORTED `04 §4`). | P8, R1. | As P8, R1. **Forbidden:** switching back. | As P8, R1. | — |
| R5 | **CEC from the projector to the room** | As a CEC TV (F14) it may put the receiver and sources in standby when it goes to standby, or wake them (UNKNOWN, H17). Control4 owns power (`CLAUDE.md`: nothing relies on CEC). | The other devices' drivers see it, not this one. | **Offered:** the manual's setup step: CEC off in the projector's menu (DOC `01 §1.6`: General, CEC Enable); no network command reaches it (KNOWN by absence). | — | — |
| R6 | **Laser blank across standby, power-on or a signal change** | `AVMT ?` is a stored value (F8); whether the laser stays off after a resume is UNKNOWN (H16); the specification lets a projector cancel AV mute on a signal change (DOC `03 §5`). | No true read-back exists. | **Auto:** show the blank as "set by Control4 at 21:02", not as observed. **Decision Q4:** whether a Control4 power-on sends `AVMT 10` once (absolute and harmless) so a picture always follows ON. | `Picture` "Blanked by Control4 at 21:02". | Control4 sends the unblank. |

## 7. Idempotency and safety

| Command | Server | Kind | Retry after its bytes were written | Used by the driver on its own |
| --- | --- | --- | --- | --- |
| Every query (`POWR ?`, `INPT ?`, `AVMT ?`, `NAME ?`, `INF1 ?`, `INF2 ?`, `SVER ?`, `CLSS ?`, the 4660 queries) | both | read | once, on a fresh connection | yes: polls, identity checks, read-backs |
| `INPT 31` to `34`; 4660's input command | both | absolute | once, only after a read-back says the target is not reached (selecting the current input again may re-trigger a switch: UNKNOWN, H15) | only inside a sequence Control4 started |
| `AVMT 10`, `AVMT 11` (laser on, off) | PJLink | absolute | once (the read-back is only a stored value) | only on a Control4 command (and Q4) |
| 4660 absolute volume, mute on, mute off | 4660 | absolute, with a query | once, after a read-back | only on a Control4 command; not exposed in the house (the receiver owns audio) |
| 4660 picture mode | 4660 | absolute, no query known | only if never written | only on a Control4 command |
| `%2RCNC 0` to `8`; 4660's ten keys | both | **key press** | **never** | **never**; only as a direct pass-through of a press, one in flight, extras dropped |
| `SVOL 0`/`1`; 4660 volume steps | both | **step** | **never** | **never** |
| 4660 "Power_Off" (Android's power key) | 4660 | **toggle** (ASSUMED: Android's power key wakes a dark screen) | **never** without a fresh read showing the projector still on after the confirm window | only for a Control4 off, right after a read says on (P16) |
| 4660 "HDTV_Power_STBY", "HDTV_Power_ON" (key 202) | 4660 | unknown (`04 §2.2`) | — | **not used** until tested |
| `POWR 1` | PJLink | does nothing (F3) | — | **never** |
| `POWR 0` (full shutdown) | PJLink | one-way: the wake from it is unproven | — | **never by default**; only with the dealer's setting (Q5) |
| Wake-on-LAN | UDP broadcast | harmless when on (P7, ASSUMED) | repeated in bounded bursts | yes, for a Control4 power-on |
| `%2SRCH` | UDP broadcast | read, network-wide cost | — | on `Find Projector`, and at most once a few minutes on the address-lost path (A1) |
| 4660 restore defaults, button lock, menu lock, remote lock, power lock, OSD language, date and time, setup-wizard toggle (all KNOWN to exist, CODE `04 §2.2`) | 4660 | destructive or hard to undo from the projector itself | — | **never; not exposed** as actions or programming commands in v1 |
| ADB on TCP 5555 (`04 §2.3`) | — | — | — | **never** (`04 §3`) |

**Self-imposed limits** (proposals for the contract; none is a measured
projector limit):

- One command in flight per projector, across both servers.
- PJLink: one connection at a time; greeting limit 3 s, reply limit 5 s
  (keys 5 s too, F11); after two failed greetings in a row, rest 30 s,
  growing to 5 min; never more than one abandoned connection per rest period.
- 4660: one write per command, the next only after its reply; reconnect after
  any timeout.
- Keys: at most about four a second while a button is held, each after the
  previous reply; nothing queued behind the one in flight.
- Polls: one query every 30 s when on; one connect attempt or one ping round
  every 60 s in standby; every 2 s during a transition, for at most its window.
- Wake-on-LAN: three packets half a second apart, then one every 2 s until a
  port answers or the wake window ends (proposal: 180 s, the projector's own
  boot time plus margin, F13); no new burst for a projector that has just
  failed one unless Control4 asks again.
- `%2SRCH`: on a click, or at most once every 5 min on the address-lost path.

## 8. Case → class

| Case | Automatic | Offered (one click) | Forbidden without a click |
| --- | --- | --- | --- |
| A1 New address | report; keep waking by MAC; one search after a failed wake; guarded follow (Q1) | `Find Projector`, `Use This Address` | following without the projector's own MAC and an ARP match |
| A2 Old address taken | hold every command; report | `Find Projector`, `Use This Address` | any command to an unverified device |
| A3 Same model replaced | report | `Use This Projector` | adopting it |
| A4 Other AWOL model | report | adoption only for the LTV family | LTV-specific commands to it |
| A5 Two projectors | key on MAC, dispatch by MAC | — | following onto another device's MAC |
| A6 Ethernet to Wi-Fi | report; keep the wired wake MAC | add the Wi-Fi MAC; `Use This Projector` | replacing the wake MAC |
| A7 MAC mismatch | hold commands; show the sources | `Use This Projector` | overwriting the stored MAC |
| A8 First contact | learn at the dealer's address | `MAC Address Override` | learning from elsewhere |
| A9 Renamed | show | — | keying or renaming on it |
| S1 PJLink off | move what 4660 does the same; re-try 4352 | — | switching it on by undocumented means |
| S2 WOL off | stop the burst; report; IR if configured | — | endless wake packets |
| S3 Password | authenticate; report | — | advising a factory reset; logging it |
| S4 Remote IP | poll; report | registration only if H3 allows | trusting datagrams |
| S5, S7 Reset | `Attention` checklist; re-measure | — | re-applying settings; restore defaults |
| S6 Behaviour change | re-measure; same-meaning fallbacks | meaning-changing fallbacks (full shutdown) | those fallbacks by itself |
| P1 to P16 Power | read, report, events, bounded sequences | full-shutdown power-off (Q5); "back to standby" after a self-power-on (P4) | waking or switching off to match Control4; `POWR 0`; blind toggles |
| T1 to T12 Servers | short limits, 4660 fallback, one queue | — | holding PJLink; retrying written keys |
| N1 to N8 Network | report; persist the MAC; caps | — | unicast-only wake; setting the clock |
| R1 to R6 Room | report; input only inside Control4's sequence | the manual's setup steps | correcting the projector on a poll; key sequences |

## 9. Hardware checks that remain

Each is the smallest test that settles its rows. "Read-only" checks follow
`CLAUDE.md`'s rule on 4352 (open, one line, read, close) and change nothing;
the rest run only when the owner says the room is free, and restore what they
found. None is for tonight.

| # | Check | Settles | Changes the projector? |
| --- | --- | --- | --- |
| H1 | Port 4660: one connection, the power status query from the firmware's table, read, close; record the exact answer while on. | P1, P16, F2 on the wire | No |
| H2 | Compare three MACs: 4660's MAC query, the answer to one broadcast `%2SRCH` from the VM, and the VM's neighbour entry after a one-line 4352 read. | A6, A7, A8 | No |
| H3 | One unicast `%2SRCH` from the VM to 10.0.2.160: is it answered, from and to which ports? Then the owner reads the PJLink remote IP field: unchanged? | S4, A1 (the search path) | No (a look at the menu) |
| H4 | Ten one-line `%1POWR ?` reads at least 30 s apart, recording connect-to-greeting time; again with AWOL's driver's network binding paused in Composer. | T1, T9, F10 | No (Composer change on the Control4 side) |
| H5 | Two 4660 power queries in one write: expect no answer; then one alone: expect one. | T6 | No |
| H6 | 4660: one query, keep the connection idle 5 min, query again on it. | T11 | No |
| H7 | **Standby matrix**: for (a) the remote's power key, (b) 4660 "Power_Off", (c) `%1POWR 0`, in that order: every 5 s for 3 min record ping, 4352 and 4660 (refused, timeout, accepted) and the 4660 power query when it answers (H7a: is there a window where the ports answer but the screen is dark?); then a three-packet wake burst: seconds to ping, to 4660, to 4352; picture or not; same address. | F5, P2, P3, P5, P6, P16, the wake window | Yes |
| H8 | Only if H7a finds a dark window: send 4660 "Power_Off" once inside it; does the picture come back? | P16, section 7's toggle row | Yes |
| H9 | One wake burst while the projector is on and showing a picture: expect nothing. | P7 | Yes (a control packet) |
| H10 | With the projector in standby, switch it off at the wall for 60 s and back on; for 3 min record whether it boots, ping and ports, datagrams at the controller; if it stays off, a wake burst. | P4 | Yes; needs hands |
| H11 | With the projector on, unplug its Ethernet for 10 s (or disable the switch port); record the time until 4352 and 4660 answer, the address, the datagrams, and whether 4352 still serves a second connection afterwards. | N1, T2 | Network only; needs hands or a managed switch |
| H12 | WOL off in the menu; standby by the remote; wake burst: wakes? Then switch on by the remote, standby again, wake burst again (does the 4660 app's re-arm win after a boot?). WOL back on. | S2, S5 | Yes, and a setting (restored) |
| H13 | PJLink switch off in the menu: 4352 refused or silent, 4660 answering? Switch on again: seconds until 4352 answers. | S1 | A setting (restored) |
| H14 | Set a PJLink password in the menu: the greeting, one MD5-authenticated `%1POWR ?`, one wrong digest (expect `ERRA`); then clear it in the menu: is the greeting `PJLINK 0` again without a factory reset? | S3 | A setting (restored) |
| H15 | From the Android home, `%1INPT 3x` for the receiver's input: reply, the switch, `%1INPT ?`; then the same command again while on that input: any flash? | T5, R2, section 7 | Yes |
| H16 | `%1AVMT 11`, standby by the remote, wake: is the picture lit, and what does `%1AVMT ?` say? | R6, Q4 | Yes |
| H17 | Projector CEC on: standby by the remote with the receiver on (does the receiver go off?); the stick's remote while the projector is in standby (does it wake or switch to HDMI 1?). | R4, R5, P8 | Yes, several devices |
| H18 | The owner reads, without changing: Default Source, sleep timer, USB and HDMI auto-detection, CEC Enable, any power-mode or fast-boot item, PJLink remote IP, WOL, System Version. | F15, P10, R2, S4 | No |
| H19 | With the projector on its HDMI input, switch the receiver's output away for one minute: `%2IRES ?`, what the screen shows. (Whether a no-signal timer acts later is parked: it is a long wait.) | R1, P10 | The receiver only |
| H20 | Ten times, a second apart: connect to 4352, read the greeting, close without a line; then one normal query: answered at once? | T1, T2 (the dead-socket path) | No AV change; it loads the server, so with the room free |

Parked, not deliberate tests: a factory reset (never on the house unit; at
the next firmware update, record PJLink switch, WOL, remote IP, Default
Source and name before and after, which settles S5 and S7); Wi-Fi wake (the
house is wired; A6); two projectors (A5); another AWOL model (A4).

## 10. Design rules for the driver's state machine

1. **Power truth comes from a ladder of evidence**: the 4660 power query once
   H1 and H7 verify it, then "which ports answer" (section 0's table), then
   datagrams as hints that trigger a read. `POWR ?` is never power evidence.
2. **Desired and observed state are kept apart.** Control4's commands set the
   desired state; reads set the observed state; the driver works to bring
   observed to desired only inside a sequence a Control4 command started, and
   each sequence has a deadline (wake 180 s, input settle 30 s, turning off 60
   s; proposals to be measured by H7).
3. **States:** Standby, Waking, Settling, On, Turning Off, Not Answering, plus
   the degraded flags (PJLink off, busy, password, another device). A command
   that arrives during a transition updates the desired state and never
   interrupts the sequence with a toggle; the last command wins.
4. **Identity before action.** After any silence, start-up included, the
   first contact checks the MAC (ARP after the read, plus the projector's own
   report where available) before any state-changing command. A mismatch
   holds every such command until a click.
5. **Receipts are not results.** A command is "landed" only when a read shows
   it; the driver says which it knows (`Status`, `Last Action`, the log).
6. **Bytes written means maybe executed.** Retries follow section 7: queries
   once, absolute settings once after a read-back, keys, steps and toggles
   never.
7. **No toggle powers the projector on.** Power-on is Wake-on-LAN (and an IR
   discrete code if the dealer configured one). Power-off uses the
   remote-equivalent standby only right after a read says the projector is on.
8. **One queue for both servers**, one command in flight, latest-wins
   coalescing for absolute settings and power, drop for keys, and the
   self-imposed limits of section 7.
9. **Capabilities are measured, per server, not assumed**: at first contact,
   after a firmware change, after a failure signature, and every few minutes
   while degraded. A fallback across servers is automatic only where the
   meaning is the same; one that changes meaning needs a click.
10. **Start-up is silent.** A driver start reads and reports; it sends nothing
    that changes the projector.
11. **Outside changes are adopted, never corrected.** A poll or datagram that
    shows a change Control4 did not ask for updates the observed state and
    fires an event; it never triggers a command.
12. **Datagrams are hints.** UDP 4352 from the bound address or carrying the
    stored MAC triggers a TCP read; nothing else.
13. **Stored identity and address change only on first learning or a click**
    (with the guarded follow of A1 as the one exception if Q1 says so), and
    the previous ones are kept so a click undoes the change.
14. **Every degradation has one `Status` line and one event**, naming the
    cause and the fix in the projector's own menu; none of them advises a
    factory reset.

## 11. Decisions for the owner (proposed defaults)

| # | Question | Proposed default |
| --- | --- | --- |
| Q1 | Follow a new address automatically when the projector's own datagram or search reply carries the stored MAC and the controller's ARP confirms it, or only offer `Use This Address`? | Automatic with those guards and a daily cap, logged and undoable, as the Modern Forms project settled; a DHCP reservation still recommended. |
| Q2 | When the projector is turned on outside Control4 while its room is off: report only? | Report only (P4 offers "back to standby after N minutes" as an opt-in). |
| Q3 | When Wake-on-LAN fails and an IR power-on is configured: use it automatically? | Yes, but only when the dealer configured IR; never a guessed IR toggle. |
| Q4 | Should a Control4 power-on send "laser on" once, so a picture always follows ON? | Yes, once, inside the wake sequence (absolute and harmless); settle with H16. |
| Q5 | Offer power-off by PJLink's full shutdown at all? | Only as a dealer setting, default off, explained; H7c decides whether it is ever safe. |
| Q6 | Another AWOL line (Aetherion, Valerion) at the address: refuse, or control with standard PJLink only? | Refuse in v1, with a clear `Status`. |
