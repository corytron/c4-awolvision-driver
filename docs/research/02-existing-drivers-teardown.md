# 02: Teardown of the existing AWOL Vision drivers

Research for the custom Control4 driver for the AWOL Vision LTV-3500 Pro. Scope: what the drivers and modules that already exist for AWOL projectors send on the wire, and what is wrong with AWOL's own Control4 driver. Research done 2026-12-02. All downloads were kept outside this repository. Nothing from them is reproduced here beyond command strings and the names of properties, commands and functions.

**Legend.** **VERIFIED**: read in the artifact itself. **REPORTED**: someone says so (owner, forum, README), not checked against hardware. **ASSUMED**: my inference.

## Summary

- **AWOL's Control4 driver is a one-off from 2023.** It is `AWOL Control 4.c4z`, version 1, written by the integrator "Innovo", created 2023-04-26 and last modified 2023-05-29. It is linked from AWOL's dealer site (`awolvisionpro.com/pages/drivers`) as a Google Drive file. It is not in Control4's online driver database. Its Lua is encrypted (DriverWorks encryption V2), so only `driver.xml` and the short documentation can be read. **VERIFIED**
- **Transport: PJLink class 1 and 2 over TCP 4352, with no authentication, plus Wake-on-LAN for power on.** There is no IR, no serial and no UDP binding. The driver uses a TCP 4352 binding that Director keeps open (`keep_connection`, `auto_connect`, `monitor_connection` and `keep_alive` all on, no delimiter). The setup notes require the projector's PJLink password to be empty and tell the installer to factory-reset the projector if one was ever set. Power on is a WOL magic packet to a MAC address typed in by hand. **VERIFIED**
- **The same integrator's ELAN driver for the same projector is plain-text Lua.** It is `AWOL.EDRVC`, version 23.05.15.00, from the same month, with the same setup text, the same settings (MAC address, 90 s startup delay, a "send WOL" test button, a 175 ms volume ramp, polling) and the same inputs. It shows the whole design: one reconnect per command, no reply check, no retry, no queue, optimistic state, and power on that relies on a single WOL packet. That the Control4 Lua shares this design is **ASSUMED**, but on strong fingerprints.
- **AWOL's own PJLink capability sheet for the LTV family** lists POWR, INPT 31–34 (HDMI 1–3, AV), AVMT, INST, NAME, INF1, INF2, INFO and CLSS (class 1), and SRCH, LKUP, POWR, INPT, SVER, IRES, RRES and SVOL step up or down (class 2). It has **no navigation keys and no absolute volume**, and it says "%1POWR 1 works only through Wake-on-LAN". **VERIFIED**
- **Strongest explanation for the owner's "press once, nothing; press again, it works".** Director holds a persistent socket open to a projector whose PJLink server is reported to hang up after every command it executes (**REPORTED** by an independent developer on an AWOL LTV, 2025-04-20). The first press is written into a socket that is already dead. Director then notices and reconnects, and the second press goes over the fresh socket. The ranked candidates follow below.
- **IR.** The LTV remote is NEC at 38 kHz, address bytes `00 CE`, with full navigation codes. AWOL's V03 key list also gives **discrete power on `0x1D` and power off `0x1C` under system code `0x00CD`**. There are no discrete input codes for the LTV. **VERIFIED** in AWOL's files; untested on hardware.

## Artifacts examined

| # | Artifact | Where from | Version, date | SHA-256 (size) | Readable? |
|---|---|---|---|---|---|
| A1 | `AWOL Control 4.c4z`: AWOL's Control4 driver | Google Drive file `196Hb2k_lNqqYIOkg_O1-0P-n3Q4hVZZB`, linked from the Control4 icon on https://awolvisionpro.com/pages/drivers; downloaded 2026-12-02 | `<version>1</version>`, created 04/26/2023, modified 05/29/2023, creator Innovo; zip entries dated 2023-05-29 | `00d17ab943a46e0781b6c6ccb5fe25867380656fb0a1443b616c62b19315cf93` (36,563 B) | `driver.xml` (sha256 `29674d88…4535`) and `Documentation.rtf` (`c93bfb10…3954`) in clear; `driver.lua.encrypted` (`14d22cc1…8611`, 24,873 B) is a PKCS#7 envelope titled "DriverWorks Encryption V2", entropy 7.99 bits/byte, no clear strings. Not decrypted. |
| A2 | `AWOL.EDRVC`: AWOL's ELAN driver | SharePoint folder "Control Drivers/ELAN", anonymous share linked from the ELAN icon on the same page; downloaded 2026-12-02 | 23.05.15.00, Innovo; folder date 2024-05-16 | `02fc00b4e657fa69f8f088c9298e18ae57238f72cf12ab10058ba6d4a71107be` (4,283 B) | Header plus zlib streams; the main stream (16,348 B, `6b36730b…12f7`) holds plain-text Lua and the settings UI strings |
| A3 | `Integration Note AWOL Nice.docx` (ELAN setup note) | same ELAN folder | driver 23.05.15.00, "Driver Date May 11, 2023", "Core 8.7.605 or higher"; docx saved 2024-02-21 | `37a1cddb7842fb8caa4433843d6be8e22e09fe99147210895a7fbc1c61a69c74` (178,041 B) | yes |
| A4 | `AWOL-IR-Commands-Complete.txt` | SharePoint folder "Control Drivers/IR codes" (icon "IP Hex Codes" on the page) | 2024-05-16 | `15a229c107e57e8670208775457bc0d2e7dbd9c042c7a588b9a6b04748a34544` (7,622 B) | yes: 18 Pronto codes |
| A5 | `AWOL VISION IR&BT Remote Key Value List V03.xlsx` | same IR folder | V03, 2024-07-05 | `91c7a38c2e3626f0342d63fd182e7d50d87ba232f3d0f9a43d13822cc71a5d2b` (119,569 B) | yes |
| A6 | `AWOL VISION Projectors PJLink Commands Integration Evaluation V01.xlsx` | SharePoint folder "Control Drivers/IP control API" (icon "IP Control API") | V01, folder date 2026-06-28 | `a50521bfffccb2e8a58c1c9cbd73a89be3660acba1e03a2b80b795ad5135990d` (12,177 B) | yes |
| A7 | "AWOL Aetherion IR & IP & RS232 Control" (Google Sheets export), for the **Aetherion**, not the LTV | linked from AWOL help-center articles 18152451291407 ("IR Key Value List") and 18152503264911 ("What is AWOL Link?") | initial release 20260801, firmware 20260929+ | `40b8f67bbd291ef2c95ba055052a52165b6080a87c717f4c36b1af73db3ef71e` (38,423 B) | yes; used only for comparison |
| A8 | Post by the developer Sprite_tm about an AWOL LTV and PJLink | https://social.spritesmods.com/item/5f6fb593-39d4-4776-9815-e8de8e824ea5 (ActivityPub JSON) | published 2025-04-20 | n/a | yes |
| A9 | Community integrations for the newer "AWOL Link" protocol (Aetherion and Valerion, not the LTV): `skynet01/ha-awol-aetherion` (MIT), `bruint/hacs-awol-link` (MIT), `The-HBA/ha-valerion` (MIT), `tinogo/uc-intg-awol-valerion` (MPL-2.0, Unfolded Circle), `amasolov/ha-awol-aetherion-ir` (MIT) | GitHub, read through `gh api` | pushed 2026-06 to 2026-12 | n/a | READMEs read; the `ir_codes.py` of the last one decoded |
| A10 | Control4 online driver database | `drivers.control4.com/solr/drivers/browse`, queried on manufacturer, name, filename, creator and model for AWOL, awolvision, LTV and 3500 | n/a | n/a | no AWOL entry at all |
| A11 | Archived versions of the drivers page | Wayback CDX, captures 2024-08-05 to 2025-06-20 | n/a | n/a | In 2024-08 the Control4 icon pointed to a SharePoint folder "Control Drivers/Control 4" that was **not** shared publicly (not accessed). By 2025-06 it pointed to the A1 Google Drive file. |

Not found or not downloadable, and what was tried:

- **Crestron, Savant, URC.** AWOL's drivers page links only to `crestron.com`, `savant.com` and the URC dealer login, with no AWOL file behind them (**VERIFIED**). Searches of the Crestron Application Market found no AWOL module. Savant profiles and URC need dealer logins, which were not attempted.
- **RTI, Josh.ai, Hubitat, openHAB, Homebridge, Node-RED, Harmony, Global Caché, Roomie.** Web and GitHub searches found no AWOL-specific driver. GitHub repository search for "awol vision", "awol projector", "awol ltv" and "ltv-3500" returned only the Aetherion and Valerion projects in A9.
- **Home Assistant for the LTV.** Sprite_tm wrote that he would have to build one; no published code was found.
- **Forums.** AVS Forum threads (LTV-3000 Pro, LTV-3500 Pro review) are behind a pay-per-crawl redirect for automated clients, and only search-engine snippets were seen. Reddit's search API refused anonymous access (HTTP 403). No c4forums thread on AWOL was found. There is no public complaint thread about AWOL's Control4 driver beyond the owner's own report.
- **Other copies of AWOL's Control4 driver.** No other version surfaced on drivercentral, Chowmain, Blackwire, Cinegration, Janus, GitHub or the Control4 database.

## AWOL's Control4 driver (A1)

### Identity (VERIFIED, driver.xml)

- Manufacturer `AWOL`, model `AWOL`, name "AWOL Projector", creator and copyright Innovo. `search_type` is `c4:av_gen`, `control` is `lua_gen`, `controlmethod` is `ip`. The icons are Control4's generic `devices_sm/C4.gif` and `devices_lg/C4.gif`.
- One proxy: `tv` (binding 5001).
- `<script file="driver.lua" encryption="2">`: encrypted.
- There is no `<minimum_os_version>`. The documentation header says "Core 3.3". There is no auto-update element and no SDDP or identify section.

### Connections (VERIFIED)

| id | name | type | notes |
|---|---|---|---|
| 5001 | TV | control (2) | proxy binding, class `TV` |
| 6001 | TCP | network (4), hidden | port **4352**, `suppress_connection_events`, `auto_connect`, `monitor_connection`, `keep_connection` and `keep_alive` all True, **no `<delimiter>`**. This flag set matches Snap One's sample TCP connection exactly. |
| 7000 | Room Selection - Output | room (7) | AUDIO_SELECTION, AUDIO_VOLUME, VIDEO_SELECTION |
| 1000, 1001, 1002 | HDMI 1, HDMI 2, HDMI 3 | video input (5) | consumers |
| 1003 | Composite | video input (5) | consumer |
| 4000 | Output | audio output (6) | DIGITAL_OPTICAL |

There is no IR output binding, no serial binding, no UDP binding and no input for the projector's own Android home or apps.

### Properties and actions (VERIFIED)

The properties are `Status`, `Polling Interval` (0–65535, default **120**), `Debug Level` (0 Alert to 5 Trace), `Debug Mode` (Off, Print, Log, Print and Log), `Driver Version` (read-only), `IP Address` (string, a placeholder default), `Port` (an editable *string*, default `4352`), `MAC Address`, `Connection Status`, `Startup Delay Seconds` (10–300, default **90**), `Power Off Delay Seconds` (0–60, default **15**) and `Volume Ramp Delay Milliseconds` (150–500, default **175**).

The only action is `Send WOL` (command `SendWOL`). There are no `<commands>` for programming, no `<events>` and no conditionals.

### Capabilities (VERIFIED)

`has_up_down_volume_control`, `has_discrete_mute_control`, `has_feedback`, `has_discrete_input_select`, `has_discrete_channel_select`, `has_audio` and `requires_channel_after_input` are all True. `has_discrete_volume_control` is False. `video_consumer_count` is 5, although only 4 video inputs are declared. `audio_consumer_count` and `audio_provider_count` are 1. The projector has no tuner, so the two channel capabilities do not apply to it.

### Documentation (VERIFIED, my paraphrase)

- On the projector, enable WOL under Network settings and the PJLink switch under General settings. The PJLink password must be empty, and if one was ever set the projector has to be factory-reset first.
- In the driver, enter the projector's MAC address and IP address and choose a polling interval, "120 s" being the suggested middle ground. Polling is described as the way the driver learns about changes made outside it.
- The default startup delay of 90 s is longer than the projector needs to light up. It is described as the average time until the projector is reachable and controllable on the network.
- The power-off delay is the time the projector needs to reach a full off state.
- Volume ramp values below about 125 ms "might cause issues".
- "Send WOL" is for testing only.

## The clear-text sibling: AWOL's ELAN driver (A2, A3)

**Why it stands in for the encrypted Lua (ASSUMED, on these VERIFIED fingerprints):**

- It comes from the same integrator (Innovo) in the same month (ELAN 2023-05-11 to 15, Control4 2023-05-29).
- The setup text is word for word the same apart from platform paths.
- It has the same settings: a MAC address, a startup time with 90 among its choices, a WOL test procedure, and a volume ramp that is hard-coded at 175 ms in ELAN and is the Control4 default.
- It has the same inputs: HDMI 1–3 and Composite.

**What the ELAN driver does (VERIFIED, paraphrased from the Lua; function names are ELAN's):**

1. **Sending.** Every command goes through `SendTCPCommand`. It first disconnects the socket, then reconnects to the projector, writes the command and returns at once. It never waits for or checks the reply, never retries, and keeps no queue. If the connect fails during a user action, it sends WOL, at most twice more, and keeps only that one command, replayed after a later "powered on" reply. Every other command is lost.
2. **Receiving.** `EDRV_RecvTCP` looks for `POWR`, `AVMT` or `INPT` anywhere in the data, then reads the value at a **fixed character offset**: character 8 for power, character 9 for mute, characters 8–9 for input. It does not handle `=OK`, `ERR1` to `ERR4`, the `PJLINK 0` or `PJLINK 1` greeting, PJLink power states 2 (cooling) and 3 (warming up), or `ERRA`. Every receive also cancels the timer that checks whether the projector came on after a wake.
3. **Polling.** Timer 0 sends `%1POWR ?`, then `%1AVMT ?` from the power reply's handler, then `%2INPT ?` from the mute reply's handler. Each is its own disconnect and reconnect. It runs every 60 s while the projector is believed on and every "startup" period while believed off. All of them share one global "command type" variable with user commands.
4. **Power on** (`EDRV_ActivateDisplay`). If the driver believes the projector is off, it sends **one** WOL packet, **immediately** marks the display on, and schedules its first power check a whole startup period later (90 s by default, then up to 5 checks). It never sends `%1POWR 1`. If it believes the projector is already on, a power-on request does nothing at all.
5. **Power off** (`EDRV_DeactivateDisplay`). It sends `%1POWR 0` and reports the display off at once, whatever happened on the wire.
6. **Input** sends `%2INPT 31`, `32`, `33` or `34`. Volume holds send `%2SVOL 1` or `%2SVOL 0` and repeat every 175 ms, each repeat with its own reconnect, until release. Mute sends `%1AVMT 21` or `%1AVMT 20` (audio mute only).
7. **WOL MAC parsing** splits the typed MAC on colons and silently does nothing if there is no colon. It also strips octets with a global replace, so a MAC with a repeated octet comes out corrupted.
8. **Polling can stop for good.** The wake routine cancels the poll timer. If the post-wake check then sees "off" (or gets no reply), no timer is restarted, so polling stops until the next user action.
9. There is no PJLink authentication (no MD5 code at all), no UDP (no class 2 search or notifications), and no navigation keys.

## Recovered wire protocol (LTV family)

### TCP 4352: PJLink, no authentication

The command set comes from AWOL's capability sheet (A6) and the commands the ELAN Lua actually sends (A2). Command lines end in `\r`. The PJLink spec framing (greeting `PJLINK 0` without a password, replies `%1CMD=…`) is in the PJLink research file. Here, the sheet and the Lua agree.

| Command | Meaning | Source | Notes |
|---|---|---|---|
| `%1POWR 0` | standby | A2 sends it; A6 | the only power command either driver sends |
| `%1POWR 1` | power on | A6 | A6 says it works **only through Wake-on-LAN**, which means only once the projector is already awake on the network. **VERIFIED** (sheet) |
| `%1POWR ?` | power query, `0` or `1` | A2, A6 | A6 lists only 0 and 1. Whether 2 or 3 appear during cool-down or warm-up is unknown. |
| `%1INPT 31`/`32`/`33`/`34`, `%2INPT …` | HDMI 1, HDMI 2, HDMI 3, AV | A6; A2 uses `%2INPT` | no code for the Android home (the Aetherion has `30`) |
| `%1INPT ?`, `%2INPT ?` | input query | A2 sends `%2INPT ?`; A6 | |
| `%1AVMT 11`/`10`, `21`/`20`, `31`/`30` | video mute on/off, audio mute on/off, both on/off | A6; A2 sends 21 and 20 | A6 describes video mute as "close screen" |
| `%1AVMT ?` | mute query | A2, A6 | |
| `%1INST ?` | input list (`31 32 33 34`) | A6 | A6 also writes `%21INST ?`, **ASSUMED** a typo for `%2INST ?` |
| `%1NAME ?` | `AWOL VISION` | A6 | |
| `%1INF1 ?` | `Elevation Technology Partners LLC` | A6 | not "AWOL" |
| `%1INF2 ?` | `LTV-2500/LTV-3500` | A6 | the reply does not tell the models apart |
| `%1INFO ?` | `Laser Projector` | A6 (written `%1INF0`) | |
| `%1CLSS ?` | class 2 | A6 (written `CLASS2`) | real reply unverified |
| `%2SVER ?` | software version, `software.DLP.MCU` | A6 | |
| `%2IRES ?`, `%2RRES ?` | input and recommended resolution | A6 | |
| `%2SVOL 1` / `%2SVOL 0` | volume one step up or down | A2, A6 | no absolute volume and no volume query in A6. A2 has a disabled `%2SVOL ?`. |
| `%2SRCH` (UDP), `%2LKUP=`, `%2POWR=`, `%2INPT=` | search (reply carries the MAC), link-up, power and input notifications | A6 | A6 spells the power notification `%2POWER=`, **ASSUMED** a typo. Neither driver uses them. |

**Behaviour REPORTED by Sprite_tm (A8), on a non-Pro LTV with PJLink switched on through a hidden Android setting:** the projector closes the TCP connection after the first command it receives and executes, so every command needs a new connection, and standard PJLink clients fail against it. AWOL support told him PJLink exists only on the Pro models. Whether the LTV-3500 Pro's firmware behaves the same is the first thing to check.

### Wake-on-LAN (power on)

- Both drivers power on with a magic packet to the MAC address the installer typed in (**VERIFIED**: A1 property and documentation, A2 code). Control4's `C4:SendWOL(mac, port)` broadcasts on UDP port 9 unless told otherwise. It accepts a MAC with or without colons, gives no confirmation, and Snap One's note says it "does not work over WiFi" (**VERIFIED**: DriverWorks API doc `32_serial_network_device/_22-SendWOL.md`).
- For the newer Aetherion, only the **Wi-Fi** MAC wakes the projector, not the Ethernet MAC, and only with "network optimized standby" enabled (**REPORTED**, `skynet01/ha-awol-aetherion`). Valerion models drop off the network 20–30 s after entering standby and need WOL; one sometimes turns Wi-Fi off after a day in standby (**REPORTED**, `The-HBA/ha-valerion`). How the LTV-3500 Pro behaves, especially when wired, is unknown.

### The newer "AWOL Link" protocol (Aetherion and Valerion), for comparison only

AWOL's Aetherion sheet (A7) describes the same framing on TCP 4352, with UDP 4352 for search and status notifications, plus:

- PJLink MD5 authentication. The sheet's worked example uses `AWOLLink` as the password.
- Class 3 extensions: `%3RCNC 0`–`8` for the navigation keys up, down, left, right, OK, return, menu, settings and home; `%3VOLM` for absolute volume (0–100, speaker output only); and picture mode, laser level, gamma, signal-information, fan and temperature queries.
- `%1POWR 1` that works directly, and RS-232 at 38400 baud.

Per the community READMEs (**REPORTED**): it allows **only one control connection at a time**, it rejects locked settings with `ERR3`, and `%1POWR 2` gives a full power off. **None of this is confirmed on the LTV-3500 Pro.** If the Pro's firmware accepts any of the `%3…` commands, that would give navigation over IP. This is an open question for the LAN probe.

### Other transports

No serial, IR or UDP traffic appears in either AWOL driver (**VERIFIED**). Neither driver uses ADB or any Android remote protocol (**VERIFIED** for ELAN; for Control4 only "nothing declared in the XML", since Lua can open undeclared sockets).

## IR code findings

- **Format (VERIFIED, A4 decoded and matched against A5).** NEC, 38.0 kHz, address bytes `00 CE` (AWOL writes "system code 0x00CE"), command byte followed by its inverse. The Pronto codes in A4 are full frames plus one repeat.
- **Commands on address `00 CE`** (A4 and A5): power toggle `1A`, volume up `0A`, volume down `0B`, mute `1B`, source `12`, settings `0F`, up `26`, down `27`, left `24`, right `25`, OK/select `28`, return/back `5C`, menu `5A`, home `5B`, sound `9E`, file `50`, cast/"screen" `D7`, light mode/"brightness" `7D`.
- **Discrete power (VERIFIED in A5 V03 only, not in the A4 Pronto file):** power on `1D` and power off `1C` on **system code `0x00CD`**. If they work, they give a discrete IR fallback for power. Untested.
- **No discrete input codes for the LTV** (A5 lists only "Source").
- The **Aetherion remote uses the same address `00 CE`** and the same command bytes for the keys the two remotes share. This is **VERIFIED** by decoding the learned Broadlink codes in `amasolov/ha-awol-aetherion-ir`, and agrees with A7. AWOL's Aetherion sheet adds discrete power on `E5`, power off `E6`, HDMI 1–3 `E7`–`E9`, DP `EA` and composite `EB`, for Aetherion firmware Q1015 and later. Whether any of these work on the LTV is unknown (**ASSUMED** not).
- A5 also lists Bluetooth HID usage codes (pages 07 and 0C) for the BT remote. They are not useful to a Control4 driver.
- **AWOL's Control4 driver contains no IR at all** (**VERIFIED**: no `<irsection>`, no IR binding).

## Why commands are dropped

The owner's report (**REPORTED**, owner via coordinator, 2026-12-02): commands often do nothing on the first press and work on the second. This happens for nearly every function, power on and power off included, with no consistent pattern. The projector is on Ethernet, with its PJLink "remote IP" field set to the controller's address. The candidates are ranked by how well they fit the symptom and how much evidence each has.

1. **A persistent socket meets a projector that hangs up after each command, or when idle.** This fits best: a first press fails, the second works, and the timing looks random.
   - Evidence: the Control4 binding is a Director-managed persistent socket on 4352 (**VERIFIED**, XML). In Snap One's docs, `keep_connection` makes Director reconnect once it sees the link down, and `monitor_connection` declares the link down when no data comes back (**VERIFIED**, `docs-driverworks-xml/50_connections_xml/_100`, `_105`). The projector closes the connection after each executed command (**REPORTED**, A8, on a non-Pro LTV). The PJLink spec also lets a projector drop idle sessions (**ASSUMED** here, see the PJLink research file). `C4:SendToNetwork` returns nothing (**VERIFIED**, API doc `_20-SendToNetwork.md`), so a write into a dead socket goes unnoticed.
   - Mechanism: the first press after a quiet spell is written into a socket the projector already closed. Director only then marks it down and reconnects, and the second press rides the new socket. Whether a press fails depends on how long ago the last command or poll ran, which is why there is no pattern.
   - Confirmed or not: the XML side is confirmed. That the Lua sends through binding 6001 with `C4:SendToNetwork` is **ASSUMED**. The hang-up on the Pro model is **REPORTED** for a sibling model only.
2. **Fire-and-forget sends: no reply check, no retry, no queue.**
   - Evidence: **VERIFIED** in the ELAN sibling, where the send returns immediately and only POWR, AVMT and INPT replies are parsed; `OK` and `ERRx` are never looked at. In the Control4 driver it is **ASSUMED**, because the Lua is encrypted. The XML has no delimiter, so the Lua receives raw packets and must split lines itself. The documentation warns installers that volume ramps below about 125 ms cause trouble, which points to commands sent faster than the projector takes them, with nothing pacing them (**VERIFIED** text, **ASSUMED** meaning).
   - Effect: any lost or refused command, whether on a dead socket, refused with `ERR3`, or sent during boot, is gone. The user's second press is the retry.
3. **Polling collides with user commands.**
   - Evidence: the Control4 driver polls every 120 s by default (**VERIFIED** property). The ELAN sibling polls as a chain of three queries, each on its own connection, and they share a global state variable with user commands. Its receive handler cancels the post-wake check (**VERIFIED**).
   - Effect: if the projector serves one command per connection (**REPORTED**) or one session at a time (**REPORTED** for AWOL Link), a press that lands while a poll chain is in flight loses the race (**ASSUMED**). Every reconnect also brings a new `PJLINK 0` greeting, which a fixed-offset parser can read as a power value (candidate 6).
4. **Power on with a single WOL packet, state flipped optimistically, then a long blind window.**
   - Evidence: power on is WOL only (**VERIFIED**: A1 documentation, A3, and A6's statement that `%1POWR 1` works only through WOL). The Control4 driver waits 90 s by default before treating the projector as controllable (**VERIFIED** property and documentation). The ELAN sibling sends one packet, marks the projector on at once, checks only a whole startup period later, and does nothing on a power-on request while it believes the projector is on (**VERIFIED**). WOL gives no confirmation, and Snap One documents that it fails over Wi-Fi (**VERIFIED**, API doc). On the Aetherion only the Wi-Fi MAC wakes the projector (**REPORTED**).
   - Effect: if the packet is missed, or the typed MAC is the interface that does not wake it, the first press does nothing. Further presses also do nothing until a poll corrects the believed state. A later press then sends a fresh WOL and works.
   - Confirmed or not: the ELAN mechanism is confirmed. That the Control4 driver behaves the same is **ASSUMED**.
5. **Commands during warm-up, cool-down or boot (`ERR3`, power states 2 and 3).**
   - Evidence: the ELAN sibling handles none of these (**VERIFIED**). The Control4 driver's `Startup Delay Seconds` (90) and `Power Off Delay Seconds` (15) suggest it ignores or defers commands inside those windows (**VERIFIED** properties, **ASSUMED** behaviour).
   - Effect: a press inside a window is dropped, and the next one outside it works.
6. **State drift from fragile parsing makes the driver skip a send.**
   - Evidence: the ELAN sibling reads values at fixed offsets after a substring match and ignores greetings, `=OK` and errors (**VERIFIED**). With a reconnect per command, the `PJLINK 0` greeting and the reply can arrive in one packet, and power would then read as `0` (**ASSUMED**).
   - Effect: a driver that believes it is already in the requested state, on or off, sends nothing. This is the "nothing happens" case.
7. **Navigation keys go over a channel that does not exist, or one we cannot see.**
   - Evidence: the Control4 XML declares only TCP 4352 and no IR (**VERIFIED**). AWOL's PJLink sheet for the LTV has no key commands (**VERIFIED**). The ELAN sibling has no navigation (**VERIFIED**).
   - So either the Control4 driver has no OK or arrow support and the presses that "work" reach another device, the selected source (**ASSUMED**), or its Lua opens an undeclared socket, such as ADB on 5555 or an undocumented `%3RCNC`-style command (cannot confirm).
   - This is still a hypothesis. A Lua trace with the driver's own `Debug Level 5 - Trace` and `Print and Log` would settle it.
8. **Session contention.** AWOL Link allows one control connection at a time (**REPORTED**, newer models). Anything else that holds the session while a command is due makes the command fail: an AWOL app, a second driver instance, a test tool, or Director's own churn of reconnects. This is unverified on the LTV.
9. **Unlikely for an intermittent symptom.** The driver does not support PJLink authentication (**VERIFIED**), and the projector's "remote IP" field may be an allow-list. Either would fail every time, not on alternate presses.

## Defects of AWOL's Control4 driver

| # | Defect | Status, source |
|---|---|---|
| 1 | Commands often ignored on the first press and work on the second, power included | REPORTED (owner) |
| 2 | Encrypted Lua, version 1, unchanged since 2023-05-29; the dealer page still links the same file | VERIFIED (A1, A11) |
| 3 | Not in Control4's online database, so no search in Composer and no auto-update; installed by hand from a Google Drive link | VERIFIED (A10) |
| 4 | Generic identity: model `AWOL`, `c4:av_gen`, the generic C4 icon, no SDDP or identify | VERIFIED (XML) |
| 5 | The IP address is a typed property with no discovery, so the driver breaks whenever DHCP moves the projector | VERIFIED (no discovery); breakage ASSUMED |
| 6 | The `Port` property is an editable string, but the binding is fixed at 4352 | VERIFIED |
| 7 | No PJLink authentication: the password must be empty, and the installer is told to factory-reset a projector that ever had one; anyone on the LAN can control it | VERIFIED (documentation) |
| 8 | Power on is WOL only, to a hand-typed MAC, with no fallback (no IR, no retry setting) and 90 s before it is treated as controllable | VERIFIED (XML, documentation); the single packet is VERIFIED in the ELAN sibling |
| 9 | Feedback by polling only, 120 s by default, with no class 2 notifications (no UDP binding); changes from the IR remote appear late | VERIFIED (property, XML); lateness ASSUMED |
| 10 | No navigation, menu or home over any declared channel, and no IR fallback | VERIFIED (XML, A6) |
| 11 | No Android home or app input: only HDMI 1–3 and Composite, so built-in apps cannot be a Control4 source | VERIFIED (XML, A6) |
| 12 | Capabilities claim channel select and channel-after-input, tuner features the projector lacks; video consumer count 5 against 4 inputs | VERIFIED |
| 13 | Volume only in steps; no absolute volume, no volume feedback | VERIFIED (capabilities, A6) |
| 14 | No programming commands, events or conditionals; the only action is the "Send WOL" test | VERIFIED |
| 15 | No warm-up or cool-down states exposed, so programming cannot wait for "ready" | VERIFIED (absence) |
| 16 | No minimum OS declared; the documentation says "Core 3.3"; support for OS 4 unknown | VERIFIED; OS 4 open |
| 17 | `Status` and `Connection Status` can be edited by the installer | VERIFIED (cosmetic) |
| 18 | Installers must tune the volume ramp so it does not "cause issues", a sign that nothing paces commands | VERIFIED text; meaning ASSUMED |
| 19 | Power-state drift: the driver believes on or off without confirmation, and polling can stall | VERIFIED in the ELAN sibling; ASSUMED for Control4 |
| 20 | Minimal documentation: no troubleshooting, no list of what works | VERIFIED |

## Benchmark: how good projector drivers behave (short)

From the PJLink spec (see the PJLink research file) and the community AWOL Link integrations (**REPORTED**, A9):

- **One transaction at a time.** Send one command, wait for its reply or a timeout, treat `ERR3` as "busy, try again", and retry on a dropped connection. `bruint/hacs-awol-link` handles `ERR1`–`ERR4`, reconnects and serializes commands. `The-HBA/ha-valerion` connects, does its work and disconnects for every poll and command, because the projector allows only one session.
- **Power as a state machine.** Off, waking, warming up, on, cooling, off, with input selection queued until the projector is ready and power on deferred during cool-down. Polling runs faster during transitions and slower in standby (`bruint`: a slower poll in standby; `ha-valerion`: 10 s on, 30 s standby).
- **Repeated WOL.** `ha-valerion` sends to every MAC entered, both broadcast and unicast to the projector's IP, for up to 45 s. `skynet01` offers a power-on switch, relay or IR fallback and reports a failed power-on instead of failing silently.
- **Instant feedback** from the class 2 UDP notifications, with polling kept because UDP is best effort.
- **The rest:** discrete power and input, real input names, discovery (`%2SRCH`), and PJLink MD5 authentication. Generic Control4 PJLink drivers exist (Chowmain), but the RTI listing of Chowmain's says it does not support authorization (**REPORTED**, search snippet; the store page is behind a login). Control4-certified IP drivers exist for Hisense laser TVs (`hisense_tv_PX3NU.c4z`, `hisense_tv_PL2NU.c4z`, `tv` proxy; **VERIFIED** in the database, not torn down).

## Open questions

1. Does the **LTV-3500 Pro**'s PJLink server close the socket after each command, as A8 saw on a non-Pro? After how long idle does it drop a session, and does it allow only one session? (LAN probe.)
2. What does the projector's PJLink "remote IP" field do: an allow-list, or the destination for class 2 UDP notifications? Does it send `%2POWR=` or `%2INPT=` notifications there?
3. Which MAC wakes it, Ethernet or Wi-Fi, from which standby mode, and after how long in standby? Does `%1POWR 1` work while it is in network standby but awake?
4. Does the Pro firmware accept any AWOL Link class 3 commands (`%3RCNC` keys, `%3VOLM`) or `%1POWR 2`? That would give navigation and absolute volume over IP.
5. Through which channel, if any, does AWOL's Control4 driver send OK, arrows and menu? A Lua trace from the existing driver would show it; we cannot read its code.
6. Does `%1POWR ?` ever return `2` or `3` on this model, and does it answer `ERR3` while booting?
7. Are the sheet's `%1INF0`, `%2POWER=` and `%21INST` only typos? What exactly does `%2SRCH` return?
8. Do the discrete IR codes `0x1D` (on) and `0x1C` (off) on system `0x00CD` work on the LTV-3500 Pro?
9. Is there a newer AWOL Control4 driver than version 1? The 2024 page pointed to a SharePoint folder that is not shared publicly.
10. Does the encrypted version 1 driver load and run on OS 4.x?

## Sources

- AWOL dealer drivers page: https://awolvisionpro.com/pages/drivers (fetched 2026-12-02; Wayback captures 2024-08-05 and 2025-06-20)
- AWOL help center: https://support.awolvision.com/hc/en-us/articles/18152451291407 and https://support.awolvision.com/hc/en-us/articles/18152503264911 (Aetherion only)
- Sprite_tm, 2025-04-20: https://social.spritesmods.com/item/5f6fb593-39d4-4776-9815-e8de8e824ea5
- Community integrations: https://github.com/skynet01/ha-awol-aetherion, https://github.com/bruint/hacs-awol-link, https://github.com/The-HBA/ha-valerion, https://github.com/tinogo/uc-intg-awol-valerion, https://github.com/amasolov/ha-awol-aetherion-ir
- Control4 driver database: https://drivers.control4.com/solr/drivers/browse
- CEDIA 2023 announcement of the LTV-3500 Pro and LTV-3000 Pro with Control4 support (marketing only): https://www.ecoustics.com/products/awol-ltv-3000-3500-pro/
- DriverWorks docs, read locally: `docs-driverworks-xml/source/includes/50_connections_xml/_95-autoconnect.md`, `_100-monitorconnection.md`, `_105-keepconnection.md`; `docs-driverworks-api/source/includes/32_serial_network_device/_20-SendToNetwork.md`, `_22-SendWOL.md`, `_25-NetPortOptions.md`, `_29-SampleTCPConnection.md`; `docs-driverworks-proxyprotocol/source/includes/30_tv_capabilities/`
