# 04 — What the LTV-3500 Pro is underneath, and what the community knows

Research note for the AWOL Vision LTV-3500 Pro Control4 driver. Read-only research, 2026-12-02.
Confidence marks: **VERIFIED** (primary evidence read: firmware files, bytecode, source code),
**REPORTED** (reviews, forum posts, vendor marketing), **ASSUMED** (inference).
Details of the firmware's debugging and security configuration, which the driver does not need, were left
out of this public copy.

## Summary

- **The platform.** The LTV-3500 Pro runs AOSP **Android 9** (API 28) on a MediaTek TV SoC with the
  MStar-lineage board name **`m7642`**. AWOL itself says the chip is the **MT9669** with 3 GB RAM. The TV
  middleware is MediaTek's own: "TwoWorlds", the MStar MI/Supernova `tvservice`, and the LiveTV app
  `com.mediatek.wwtv.tvcenter`. On top of that sits an ODM layer from **"Kingboard"** (package
  `com.kingboard.*`, whose settings app is called `vavatvsettings`, a sign it is shared with VAVA's
  projectors), with "jbd" and "hgt" tags. "hgt" probably stands for Haigaote (Shenzhen Haigao Te), AWOL's
  Shenzhen R&D company. All of this comes from AWOL's own public LTV-series firmware image (build
  2025-05-06, `V1.00.1A`) (VERIFIED). The image's PJLink resources name the **LTV-2500 and LTV-3500**, so
  those models share it.
- **Four network control surfaces are built into the firmware** (VERIFIED from the APK bytecode):
  1. **PJLink server on TCP 4352** (`com.kingboard.pjlinkserver`). It runs only when the PJLink menu switch is
     on. It has an optional MD5 password and answers UDP 4352 searches. It sends unsolicited UDP 4352
     notifications to the "remote IP" setting. That field is a notification target, not an access list: no
     source-address check exists.
  2. **A vendor command on that same PJLink port, `%2RCNC n`, that injects remote keys.** n runs 0–8: up, down,
     left, right, OK, back, menu, settings, home. **This is how navigation travels over "PJLink".** The newer
     AWOL/Valerion "AWOL Link" firmware uses the same key numbers (REPORTED from community code).
  3. **A second, always-on TCP server on port 4660** (`com.fanzc`, "NetControlCommand"). It speaks a
     commercial-display style ASCII protocol, `k01s<letter><3 chars>\r`, defined in `/vendor/customer.prop`.
     It covers power, inputs, ten keypad keys, absolute volume, mute, picture modes and queries, and answers
     `k01y\r` or `k01n\r`.
  4. **Android's developer debugging service.** It was closed on the owner's unit (TCP 5555 did not accept
     a connection), and this driver does not use it (section 2.3).
- **The likely cause of "works on the second press".** AWOL's PJLink server is a **single thread**. It accepts
  one connection, reads **exactly one line**, executes it, **closes the socket**, and only then accepts the
  next connection (VERIFIED bytecode). Any client that keeps a connection open and sends a second command
  on it loses that command. A client that opens a connection and idles **blocks every other PJLink client**,
  because no read timeout is set. Port 4660 has a different trap: it matches each TCP `read()` chunk
  exactly against its table, so commands that arrive together in one segment are silently dropped. Whether
  AWOL's own driver falls into either trap is for the driver-teardown research. The firmware side is
  certain.
- **Power cannot come from PJLink.** `POWR 1` changes nothing, because the server only runs while Android is
  up, and `POWR ?` always answers `1`. `POWR 0` performs a **full Android shutdown** (`sys.powerctl=shutdown`),
  not the remote's standby. Power-on therefore has to come from **Wake-on-LAN** (a menu setting; the 4660
  app also re-enables Ethernet WOL at every boot), **IR** or **CEC**. Which standby states answer WOL is the
  main open hardware question.
- **The community has almost nothing on this model.** I found no Home Assistant component, no Control4
  forum thread and no reverse engineering for the LTV-3500 Pro. I also found no other report of commands
  being dropped, which is consistent with how few owners integrate it. The one community codebase is an
  Unfolded Circle integration for AWOL's newer Valerion and Aetherion "AWOL Link" firmware. It opens one
  connection per command, and it independently confirms the RCNC key numbers.
- **Recommendation in one line.** Use WOL for power-on and PJLink for power-off, input, AV-mute and the nine
  navigation keys, always **one TCP connection per command, serialised**. Treat 4660 as an optional second
  channel for absolute volume and picture modes, and as the fallback for keys. Use IR as the fallback for
  power. Do not build the driver on the debugging service.

---

## 1. Platform identity

### 1.1 Primary evidence: AWOL's own firmware image

This note is based on AWOL's publicly downloadable LTV-series firmware (build 20250506) and on reading
the control apps' behaviour in it. AWOL's support article "How to Update AWOL Vision LTV Series Firmware"
recommends a manual update when *Settings > About > Information > System Version* is earlier than
**20250506** (REPORTED: vendor article). What the firmware shows:

| Fact | Evidence | Mark |
|---|---|---|
| Board/device name **`m7642`**; build tree `.../autobuild/ltv-3m/3m`; build time 2025-05-06 16:30 | image header | VERIFIED |
| **Android 9** (`ro.build.version.release=9`, SDK 28), display id `... V1.00.1A`, 32-bit ARM userland (`armeabi-v7a`, `cortex-a73` dex variant) | `/system/build.prop` | VERIFIED |
| `ro.product.model=AWOL`, manufacturer/brand `MediaTek`, `ro.build.characteristics=tv`, `ro.config.low_ram=true` | build.prop files | VERIFIED |
| ODM properties: `ro.product.jbdproduct=LTV`, `ro.product.jbdseries=hgt`, `persist.kingboard.dovisupport=1`, MAC file name `MTK9652_hgt.txt` | `/vendor/build.prop` | VERIFIED |
| MediaTek TV middleware: `ro.vendor.mtk.twoworlds=1`, `vendor.mstar.build.mstartv=mi3`, `tvservice`, a Linux side running `dtv_svc`, `frc` (motion engine) | image + props | VERIFIED |
| Memory maps for `m7642` at 1.5/2/3/4 GB, with the 3 GB map selected for one model slot | `tvconfig/config/MMAP/`, `onebin/model_1` | VERIFIED |
| Wi-Fi/BT chip MediaTek **MT7668** (`vendor.mtk.wifi.driver=mt7668`) | `/vendor/build.prop` | VERIFIED |
| Netflix model group `MEDIATEKATVREFPLUST22` (MediaTek ATV reference) | `/vendor/build.prop` | VERIFIED |
| PJLink identity resources: INF1 `AWOL VISION`, INF2 resource `LTV-2500/LTV-3500`, INFO `Tri-Chroma Laser`, NAME default `AWOL` | `PjLink.apk` resources | VERIFIED |
| Input method "Android Keyboard (AOSP)" is `LatinIME` in `/system/app` | file listing | VERIFIED (matches the owner's report) |

**SoC.** AWOL's blog comparing the LTV-3500 Pro with the Aetherion gives the 3500 Pro as **MT9669**, 3 GB RAM,
128 GB storage, Wi-Fi 5, BT 5.2 and 100 Mbps Ethernet (REPORTED, vendor). An AVS Forum post lists "AWOL
LTV-2500, 3000 & 3500/Pro (MediaTek MT9669)" (REPORTED; I saw only the search snippet, because AVS Forum
returned a paywall to automated fetches). The firmware calls the chip only `m7642`. I found no public
source mapping MStar's `m7642` to a marketing part number, so **m7642 = MT9669 is ASSUMED**. It is
consistent with the 3 GB memory map and with MT9669's 120 Hz MEMC block (the `frc` motion engine and the
FHD120 panel files). The ODM libraries also carry an `impl_9652` package name and the `MTK9652` MAC file
name. That is probably code inherited from an earlier MT9652 project, but it leaves a small doubt. A German
retailer lists the LTV-3000 as "MT9618, Android 9" (REPORTED, for a different model).

**Who builds the software.** All ASSUMED from names in the firmware:
- **MediaTek** reference TV stack: LiveTV, TV settings, the factory menu, and the "TwoWorlds" HAL.
- **"Kingboard"**: the PJLink server (`com.kingboard.pjlinkserver`), the settings app
  (`com.kingboard.vavatvsettings`, which suggests the same software house built VAVA's projector settings), and
  `persist.kingboard.*` properties. `KingVersion.txt` in AWOL's update download fits too. I could not identify
  the company; a search turned up nothing definite.
- **"jbd"**: ODM tag on `Factoryjbd`, `HotKeyDispatcherjbd`, `LiveTVjbd`, the `ro.product.jbd*` properties,
  the `com.jbd.laserapicore` library and "jbd patch" comments in the IR keymap. Probably the board or
  software ODM. I could not resolve the name.
- **"hgt"**: the series tag, and `com.hgt.wirecontrolaudiomenu`, shipped as "AwolLink.apk". Tracxn and press
  coverage name *Shenzhen Haigao Te Technology* as AWOL's Shenzhen R&D and marketing centre (REPORTED).
- **"fanzc"**: the author tag of the port-4660 NetControl app (`com.fanzc.MDA`).
- Also on board: a **Crestron XiO Cloud** client (`com.crestron.xio.sample`, shipped as
  "XioConnectedSDK.apk"), eShare, AirPlay and DLNA receivers (`EShareServer`, `EAirPlay`, `EDLNA`), and a
  MediaTek BT auto-pair app (`MTvAutoPair`).

**FCC.** I found no FCC grant for the projector. Its manual carries a supplier's declaration of conformity,
naming Elevation Technology Partners LLC as the responsible party (REPORTED, manual snippet). The radio is
presumably a pre-certified MT7668 module with its own ID (ASSUMED). No FCC internal photos exist to read.

**Siblings.** The firmware image covers the LTV-2500 and LTV-3500 (PJLink INF2 resource, update article
"LTV Series"). AVS owners REPORT that the Pro differs from the plain 3500 only by PJLink. The image ships
the PJLink app whatever the model, gated by a menu switch, so the Pro likely just exposes the menu (ASSUMED).
The **Aetherion** (MT9655, 8 GB) and AWOL's sister brand **Valerion** run a different, newer firmware
line (Q-series builds). It brings "AWOL Link", an extended PJLink with `%3` commands for picture settings
(REPORTED: Valerion support article, community code). None of that applies to the LTV-3500 Pro firmware.

## 2. Control APIs the platform exposes

### 2.1 PJLink server — TCP 4352 (and UDP 4352)

All VERIFIED from the `PjLink.apk` bytecode unless marked otherwise. The package is
`com.kingboard.pjlinkserver`.

- **Enabled by** the system property `persist.kingboard.PJLINK_SWITCH=1`, which the menu switch sets
  (*Settings › … › PJLink*, `CurrencyPJLinkFragment`). It starts on boot and on every connectivity change.
- **Password**: `Settings.System PJLINK_PWD`. When set, the greeting is `PJLINK 1 <8 hex>` and the
  first line must carry the MD5 of seed+password, compared case-insensitively, followed by the command.
  A wrong digest gets `PJLINK ERRA` and the socket is closed, and so does a 30 s auth timeout. Without a
  password the greeting is **`PJLINK 0 \r`, with a stray space before the CR**.
- **Connection model**, the key finding: a single thread loops through `accept()`, sends the greeting,
  makes **one `readLine()`**, parses and executes, then **`close()`**. It then accepts the next connection.
  No socket timeout is set. Consequences:
  - **One command per TCP connection.** A second command on the same socket is never read; the peer is
    closed.
  - **Only one client at a time.** A client that connects and sends nothing holds the only thread,
    indefinitely: every other connection waits in the listen backlog. If the client closes without sending
    a line, the server goes back to `accept()` without closing that socket.
  - A remote key is injected with `Instrumentation.sendKeyDownUpSync`, which is **synchronous**, so a busy
    UI delays the reply and the next accept.
- **No source-IP filtering anywhere.** The "remote IP" field (`Settings.System PJLINK_NOTIFICATION_IP`) is
  used only as the **destination of UDP notifications** to port 4352:
  - `%2LKUP=<MAC>` when the network comes up,
  - `%2POWR=1` once after the network comes up,
  - `%2INPT=3x` when LiveTV changes source (from a `com.kingboard.CHANNEL_TUNE` broadcast).
  
  So the owner's controller already receives these datagrams. Whether a Control4 driver can bind UDP 4352
  on the controller is a question for the Control4-side research.
- **Discovery**: UDP 4352 answers `%2SRCH` with `%2ACKN=<MAC>`.
- **Commands parsed** (the four letters after the class digit; the class digit only changes some reply
  prefixes):

| Command | Behaviour in this firmware | Mark |
|---|---|---|
| `POWR ?` | Always answers `%1POWR=1`: the value is hard-coded, because the server only runs while the unit is up | VERIFIED |
| `POWR 1` | Replies and stores "1"; **does nothing** | VERIFIED |
| `POWR 0` | Replies, then `SystemProperties.set("sys.powerctl","shutdown")`: a **full Android shutdown**, not the remote's standby | VERIFIED (code); effect on wake ASSUMED |
| `INPT 31/32/33/34` | Broadcasts `com.kingboard.switch_source_ACTION` with source index 5/6/7/2. Presumably HDMI1/HDMI2/HDMI3/AV (ASSUMED labels); replies `%2INPT=OK` | VERIFIED |
| `INPT ?` | `31`–`34` from LiveTV's stored source when LiveTV is in the foreground; **`ERR3` when any other app (home screen, settings) is on top**; `0` for other sources | VERIFIED |
| `INST ?` | `31 32 33 34` | VERIFIED |
| `AVMT 10/11/20/21/30/31` | Video mute = **laser panel off/on** (`LaserPanelOff`/`LaserPanelOn` TV command). Audio mute = Android `ADJUST_MUTE`/`ADJUST_UNMUTE` | VERIFIED actions; code-to-action pairing ASSUMED per the PJLink convention |
| `AVMT ?` | Stored value | VERIFIED |
| `SVOL 1` / `SVOL 0` | Android music-stream volume one step up/down (a class-2 command) | VERIFIED |
| **`RCNC n`** (vendor) | n = a **single digit** at character 7; mapped to the Android keys UP(0), DOWN(1), LEFT(2), RIGHT(3), DPAD_CENTER/OK(4), BACK(5), MENU(6), SETTINGS(7), HOME(8). Reply `%2RCNC=OK` or `%2RCNC=ERR2` | VERIFIED |
| `NAME ?`, `INF1 ?`, `INF2 ?`, `INFO ?` | Device name or `AWOL`; `AWOL VISION`; product name from the eMMC environment or `ro.product.jbdproduct` (`LTV`); `Tri-Chroma Laser` | VERIFIED |
| `CLSS ?` | **`CLASS2`**, not the `2` the PJLink spec expects | VERIFIED |
| `SVER ?`, `IRES ?`, `RRES ?` | Software/MCU/DLP versions; input timing `w h` (+rate); `3840 2160` | VERIFIED |
| Not implemented | `LAMP`, `ERST`, `FREZ`, `FILT`, `INNM`, `SNUM`, `MVOL`, … An unknown command gets **no reply at all**: the dispatcher falls through and the socket is closed. No `ERR1` is sent | VERIFIED |

### 2.2 NetControlCommand — TCP 4660 (the "k01s" protocol)

> **Superseded in part (2026-12-02)** by the second read of the same firmware,
> [`08-firmware-reread.md`](08-firmware-reread.md), which wins where the two
> differ: **no query is reachable** (none of the query handlers has a frame in
> `customer.prop`, R1.1), so the "Queries" row and the "text plus LF" replies
> below never occur; **absolute volume (`k01sP###`) and mute on/off
> (`Q001`/`Q000`) are empty stubs** with no reply; **the picture-mode frames
> `M@00`–`M@09` have no handler**, and the SDR mode command acts but always
> answers `k01n` (R1.2); the key-202 rows send no reply and are assumed to do
> nothing (R1.3); the 5-byte lookup is a pure prefix with no digit, length or
> CR check (R3.1); and the handler behind each name, assumed below, was read
> and verified (R1.2). `Power_Off` is a short press of the power key,
> configured as "sleep" (R1.4).

VERIFIED from `NetControlCommand.apk`: package `com.fanzc`.

- Starts on `BOOT_COMPLETED` and on every connectivity change, **unconditionally**: I found no menu switch.
  **Each start also calls `MtkTvNetwork.setEthernetWolCtl(1)`, turning Ethernet WOL on at every boot.**
- `ServerSocket(4660)` with **one thread per connection**, so persistent connections work. Each thread loops
  on `read(100 bytes)`, converts **that chunk** to upper-case hex and looks it up in `/vendor/customer.prop`.
  The lookup tries the exact chunk first, then the first 5 bytes plus a `3x3x3x0D` wildcard (3-digit value
  commands), then the first 6 bytes plus `xxxx0D`. **Two commands in one TCP segment, or one command split
  over two, match nothing and are silently ignored.** One command per write, and a wait for the reply before
  the next, are mandatory.
- Frame: ASCII `k01s` + function letter + 3 characters + CR. The ACK is `k01y\r`, the NAK `k01n\r`; queries
  answer text plus LF (for example `Now ON`).
- Selected entries (bytes shown as ASCII; the table in `customer.prop` keys them in hex):

| Function | Command | Action in code |
|---|---|---|
| "HDTV_Power_STBY" | `k01sA000\r` | `setPowerStandby`: injects key code 202 (not a standard Android power key; purpose unverified) |
| "HDTV_Power_ON" | `k01sA001\r` | `setPowerOn`: also key code 202. Only meaningful when already up, because the app is not running in standby |
| "Power_Off" | ``k01s`000\r`` (`k01s` + 0x60 + `000`) | `setPowerOff`: ACK, then `KEYCODE_POWER` (26), the same as the remote's power key |
| Input HDMI1/2/3, AV, Android | `k01sB014`, `B024`, `B034`, `B001`, `B00A` (+CR) | `com.kingboard.switch_source_ACTION` broadcast |
| Keys up/down/left/right/enter | `k01sU000` … `U004` | Android keys 19/20/21/22/**66 (ENTER)** |
| Keys input/menu/exit/settings/mute | `k01sU005` … `U009` | 178 (TV_INPUT) / 82 / 4 (BACK) / 176 / 164 |
| Volume absolute / down / up | `k01sP###`, `k01sP200`, `k01sP201` | AudioManager / keys 25 / 24 |
| Mute on/off | `k01sQ001` / `k01sQ000` | |
| Picture mode | `k01sM@00`…`M@09`, SDR/HDR mode `k01s\###`/`k01s]###` | `PictureApiManager.setPictureMode` |
| Queries | power status, input, volume, mute, MAC, device name, temperature | text replies |
| Also present; the driver never sends them | button, menu, remote and power locks, restore defaults, OSD language, date/time, setup-wizard toggle | — |

The command bytes and names come from `customer.prop` (VERIFIED). Which handler each name reaches I read
from the dispatcher's string and call order, which match one to one by name (ASSUMED at that level of
detail). What key 202 does on this platform is unknown: on stock Android it is a gamepad button. A hardware
check settles it. Until then, only "Power_Off" (key 26) is known to act like the remote's power key.

The same APK also has a UDP listener on **55954**, a UDP sender, and an idle "remote control and register"
client (TCP 6555, UDP 7555/8555, HTTP registration to a configurable server). They look like a
central-management feature. I did not analyse them further and found no sign that they start by default.

### 2.3 Android's developer debugging service

The firmware has Android's developer debugging service. It was closed on the owner's unit: TCP 5555 did
not accept a connection (VERIFIED by the LAN probe). This driver does not use it (section 3).

### 2.4 Other surfaces

- **CEC**: enabled per HDMI port in `Customer_1.ini` (`bCECEnabled=1`, physical addresses 0x1000–0x3000).
  `ro.hdmi.device_type=0` (TV) and the MediaTek CEC HAL are on (VERIFIED). The TV settings app has CEC menus
  (`inputs_cec_settings`). Behaviour: see section 4.
- **DIAL/UPnP/DLNA/AirPlay/screen mirroring**: `EDLNA`, `EAirPlay` and `EShareServer` are installed
  (VERIFIED presence; ports not analysed). Media receivers only. They do not control the projector.
- **Crestron XiO Cloud**: a cloud client, not a LAN API (VERIFIED presence). Excluded, because a driver must
  not rely on the internet.
- **Serial**: the 4660 app's protocol and a "Get_RS232_Version" query look like a commercial-display RS-232
  heritage. I found no external RS-232 jack in any review (REPORTED absence).
- **No 12 V trigger** is mentioned in any review or spec I found (REPORTED absence).
- **Phone app**: "AwolLink.apk" on this firmware is `com.hgt.wirecontrolaudiomenu`, an HDMI or
  "wire-control audio menu" service, **not** the AWOL Link IP protocol of the Valerion/Aetherion line
  (VERIFIED package; purpose ASSUMED). I found no AWOL phone remote app for the LTV series.

## 3. Why the driver does not use the debugging service

This driver does not use Android's developer debugging service (section 2.3) and will not, because a
control channel that is a debugging interface is not something to build a product on.

## 4. Community integrations and reverse engineering

What I looked for: Home Assistant forum and custom components, GitHub, AVS Forum, Reddit, c4forums,
ProjectorCentral, AWOL/VAVA community sites, and reviews. I found remarkably little:

- **Home Assistant.** No AWOL component. One forum post from an LTV owner asks how to switch the projector
  on and off and notes that the specs list PJLink; I saw no resolution (REPORTED). The generic `pjlink`
  integration would mostly work, except that power-on cannot work (section 2.1) and the CLSS reply is
  non-standard (ASSUMED impact).
- **Unfolded Circle integration for AWOL Valerion/Aetherion** (`tinogo/uc-intg-awol-valerion`, MPL-2.0).
  It speaks the newer "AWOL Link" PJLink extension: `%3` commands for picture mode, gamma, laser level,
  aspect, signal info and fans, plus `%3VOLM` absolute volume. It uses **`%3RCNC 0`–`8` with the same key
  meanings as above**, `%2SVOL 0/1`, and INPT codes 30–35 including Home and DP. Its client uses **one
  short-lived TCP connection per command, serialised by a lock**, with a 4 s timeout (REPORTED; source code
  read). That is another model and firmware line. It is useful only as confirmation of the RCNC numbering and
  of the connection discipline.
- **Dropped or ignored network commands** (the coordinator's question a). I found **no** owner report and no
  vendor note about it: nothing on idle timeouts, connection limits or a firmware fix. The firmware gives
  three concrete mechanisms that each produce "nothing happens, a second press works":
  1. A client that **reuses a PJLink connection**. The server closed it after the first command, so the next
     command goes nowhere, the client sees the close and reconnects, and the press after that works.
  2. A client that **holds a PJLink connection open** while idle, or a half-open connection left after a
     network blip. Every other PJLink connection then stalls until it closes. If the AWOL driver itself does
     this, its own next connection waits.
  3. A client of **port 4660 that sends two commands back to back**. They coalesce into one TCP segment, the
     table lookup fails, and both are dropped.

  Two more effects can look the same to an owner. "Power on" over PJLink cannot work from standby, so a
  driver has to WOL first and then wait out the boot. And "power off" via `POWR 0` is a full shutdown, after
  which an immediate "on" fails until the shutdown completes. Whether AWOL's driver does 1, 2 or 3 is for
  the driver teardown (agent 02) to confirm. Nothing here is a REPORT from an owner.
- **The IP channel for navigation keys** (the coordinator's question b): `%2RCNC 0`–`8` on the PJLink port
  (nine keys), and/or `k01sU000`–`U009` on TCP 4660 (ten keys). Both are VERIFIED in this firmware. The OK
  key is `%2RCNC 4` or `k01sU004`.
- **CEC.** ProjectorCentral (LTV-3500) REPORTS that the AWOL remote controls CEC devices, a Sony Blu-ray
  player and the Fire TV stick among them, and that the Fire TV stick needs a CEC prompt to be accepted.
  I found no report on CEC power-on from standby or on behaviour behind an AVR or eARC. The firmware has
  CEC enabled on every HDMI port (VERIFIED); CEC wake from standby is ASSUMED to be handled by the MStar
  PM processor and is unverified.
- **IR.** The firmware keymap (`tvconfig/config/ir_config.ini`) accepts **NEC** codes under several custom
  codes. They carry Hisense names inherited from the MediaTek reference. The ODM's set appears to be the
  map with custom code **0x00CD**. It is the one carrying the "jbd patch" lines for **discrete HDMI1, HDMI2,
  HDMI3 and AV keys (commands 0xE1–0xE4)**, with power at 0x1C, OK 0x1F, arrows 0x00–0x03, menu 0x66,
  home 0x0C, exit/back 0x5C, volume 0x58/0x5D, mute 0x0E and settings 0x98. The power-management
  processor's wake list includes custom 0x00CD with command **0x1D**, which is not in the running keymap,
  so it is possibly a **discrete power-on** (ASSUMED). The physical remote's codes are unverified: I found
  no Pronto or Global Caché set for AWOL. ProjectorCentral REPORTS direct source, navigation, volume,
  settings, menu and laser-brightness keys. Whether the remote is IR or Bluetooth is not stated anywhere I
  found. The firmware carries a MediaTek BT remote auto-pair app (ASSUMED: BT with IR fallback is possible).
- **WOL and serial.** Nothing from the community.

## 5. Power and standby behaviour

| Topic | Finding | Mark |
|---|---|---|
| Standby type | Suspend-to-RAM is enabled (`ro.vendor.mstar.str.enable=user_mode`) and the power key does not shut down (`persist.sys.powerkey_shutdown=false`). The remote's power key therefore most likely suspends (fast resume) | VERIFIED props; behaviour ASSUMED |
| Power modes in the menu | The settings app contains MediaTek's `POWER_MODE_ECO_STANDBY`, `ACTIVE_STANDBY`, `FULL_STANDBY` and `FAST_BOOT_ON/OFF` hooks; which ones the menu exposes is unknown | VERIFIED strings; UI unknown |
| WOL | Menu setting `Settings.Global network_wol` controls Ethernet WOL (`MtkTvNetwork.setEthernetWolCtl`), with a separate Wi-Fi WoWLAN control. The 4660 app forces Ethernet WOL on at every boot | VERIFIED code |
| PJLink off | Full shutdown via `sys.powerctl`. Cold boot next time; whether Ethernet WOL wakes it from that state is unknown | VERIFIED code; wake ASSUMED unknown |
| Boot time | One secondary-source review says the LTV-3500 boots to the chosen HDMI input in about 30 s and has no quick standby | REPORTED, low confidence (unattributed mirror) |
| Network in standby | No report found on ping, ARP or IP retention in standby. Because the PJLink and 4660 servers are Android apps, they cannot answer in standby | ASSUMED from architecture |
| Cool-down | No report found. Laser projectors usually run the fan briefly | — |
| Firmware changes | AWOL's notes mention picture features (EBL, Turbo, 24 fps) and Dolby Vision; nothing on standby or network | REPORTED |

## 6. Hardware facts for the driver

| Item | Finding | Mark |
|---|---|---|
| HDMI | 3 × HDMI 2.0b, one inside the stick bay (for the bundled Fire TV Stick 4K Max, which has its own USB power) | REPORTED (ProjectorCentral, Digital Trends, Notebookcheck) |
| eARC | Sources disagree: one port (ProjectorCentral, Digital Trends) or two (9to5Toys). The AWOL manual is said to name **HDMI 2** as eARC | REPORTED, conflicting |
| Firmware inputs | HDMI1–3 and AV1 enabled, HDMI4 and TV tuners disabled. The HDMI driver map swaps HDMI2 and HDMI3 internally | VERIFIED (`inputsource.ini`, `hdmi_map.ini`) |
| PJLink input ids | 31, 32, 33, 34 (ASSUMED: HDMI1, HDMI2, HDMI3, AV) | VERIFIED ids |
| Other I/O | 3.5 mm composite AV-in, optical S/PDIF out (fixed level), 2 × USB-A 2.0, micro-USB service port, RJ45 100 Mbps, Wi-Fi 5, BT 5.2 | REPORTED |
| Audio | Built-in 36 W stereo, Dolby Atmos / DTS Virtual:X | REPORTED (AWOL) |
| Remote keys | Source, navigation, volume, file playback, settings, menu, laser brightness; not backlit | REPORTED |
| Firmware remote keymap | See section 4 (NEC custom 0x00CD, discrete inputs 0xE1–0xE4) | VERIFIED file, mapping to the physical remote ASSUMED |

## Control channels at a glance

> **Superseded in part (2026-12-02)** by [`08-firmware-reread.md`](08-firmware-reread.md):
> on the 4660 row, absolute volume, mute on/off, picture modes and status
> queries do nothing (R1.1, R1.2); what works there is the standby, the
> inputs, the ten keys, volume steps and a mute toggle key, and nothing on
> 4660 reads anything back. On the PJLink rows, `SVOL` never replies (and
> `SVOL ?` turns the volume down), the audio mute shares one stored value
> with the laser blank, and `%2POWR=1` is sent once per start of the app
> while `%2LKUP=` comes at every network-up (R2.2–R2.4).

| Control channel | What it can do | Evidence | Confidence |
|---|---|---|---|
| PJLink TCP 4352 (menu switch on) | Power off (full shutdown), power query (always 1 when reachable), inputs 31–34, input query (ERR3 outside LiveTV), AV-mute incl. **laser off**, volume step, **9 nav keys via `RCNC`**, identity. One command per connection; one client at a time | `PjLink.apk` bytecode | High (VERIFIED) |
| PJLink UDP 4352 out | Notifications to the "remote IP": link up + MAC, power=1 after boot, input changes | `PjLink.apk` bytecode | High |
| PJLink UDP 4352 in | `%2SRCH` discovery → `%2ACKN=<MAC>` | bytecode | High |
| NetControl TCP 4660 (always on) | Standby, inputs, 10 keypad keys, absolute volume, mute, picture modes, locks, restore defaults, status queries; per-connection threads; one command per segment | `NetControlCommand.apk` + `/vendor/customer.prop` | High for code; Medium for real-world use |
| Wake-on-LAN (Ethernet) | Power-on from standby; re-armed at every boot | settings + 4660 code | Medium (works in which standby state is unknown) |
| Developer debugging service | Not used (section 3) | — | — |
| IR (NEC, custom 0x00CD) | Power toggle, possible discrete power-on (0x1D), **discrete HDMI1/2/3/AV**, all nav and volume keys | `ir_config.ini` | Medium (codes need learning to confirm) |
| HDMI-CEC | Projector is CEC "TV" with CEC on every port; it controls sources; wake/standby by CEC unknown | config + one review | Low–Medium |
| Crestron XiO Cloud | Cloud management | APK presence | Excluded (internet) |
| AirPlay, DLNA, eShare | Media casting only | APK presence | Not a control channel |

## Recommendation: which channel for what

> **Superseded in part (2026-12-02)** by [`08-firmware-reread.md`](08-firmware-reread.md):
> item 5's 4660 absolute volume and mute (`k01sP###`, `Q00x`) and item 6's
> picture presets (`k01sM@0x`) do nothing (R1.2), and no channel reads the
> volume back (R1.5), so the v1 driver offers neither volume nor presets;
> 4660 is kept for the standby, as a fallback for inputs and keys, and as
> the "awake" probe. The same holds for the Summary's third and last
> bullets. The v1 contract (`../v1-design.md`) records the decisions.

Ranked best first. Every TCP command uses **its own connection: open, read the greeting, send one line,
read the reply, close.** Connections are serialised per projector, with a timeout of about 3–4 s.

1. **Power on**
   1. Wake-on-LAN magic packet to the Ethernet MAC (from `%2ACKN`/`%2LKUP`, or stored), then poll for TCP 4352
      to accept and `POWR ?` to answer `1`.
   2. IR power on: the discrete 0x1D if confirmed, otherwise a toggle guarded by the network state.
   3. CEC via the AVR (`Image View On`), if the projector honours it.
   
   PJLink `POWR 1` is useless.
2. **Power off.** Prefer an action equal to the remote's power key (suspend), so that WOL and fast resume
   keep working: 4660 ``k01s`000`` ("Power_Off", key 26), or IR toggle with a state check. Use PJLink `POWR 0` (full
   shutdown) only if hardware tests show that WOL also wakes from it and the cold boot is acceptable. This
   is the main hardware test.
3. **Input.** PJLink `INPT 31–34`, with 4660 `k01sB0x4` as fallback; IR discrete inputs as a last resort.
   In the owner's house the projector sits on one HDMI input behind the receiver, so the driver mostly needs
   "go to HDMI n" after boot and when leaving the Android home screen. Note that `INPT ?` returns ERR3 there.
4. **Navigation.** PJLink `%2RCNC 0`–`8` (up, down, left, right, OK, back, menu, settings, home). Use 4660
   `k01sU00x` if INPUT, EXIT or MUTE keys are wanted, or if PJLink is busy. Use IR as the last fallback.
5. **Volume.** In the owner's house the receiver owns volume, so the driver should not expose projector
   volume by default. Otherwise: 4660 absolute `k01sP###` plus mute `Q00x`, or PJLink `SVOL` steps and
   `AVMT 21/20`.
6. **Picture.** PJLink `AVMT 11/10` for **laser off/on** (instant blank). Picture-mode presets via 4660
   `k01sM@0x`. Laser brightness had no clear network command in this firmware (ASSUMED absent).
7. **State.** "Reachable on 4352/4660" means on; unreachable means standby, booting or off. Listen for the
   UDP 4352 notifications if the controller can. Never trust `POWR ?` beyond "the server is up".

## Open questions only the hardware can answer

The coordinator assigns these between the LAN-probe agent and the owner. Each line gives the exact check.

1. **Firmware match.** Does *Settings › About › Information* show System Version **20250506** / `V1.00.1A`?
   If not, the analysis may differ in detail.
2. **PJLink one-shot.** `printf '%%1POWR ?\r' | nc <ip> 4352`: expect `PJLINK 0 ` then `%1POWR=1`, then the
   server closes. Then open one connection, send `%1POWR ?\r`, wait for the reply, and send `%1NAME ?\r` on
   the same socket: expect EOF or RST and no reply.
3. **PJLink blocking.** Open connection A and send nothing. In parallel, connect B and send `%1POWR ?\r`:
   B should get its greeting only after A closes. Measure.
4. **RCNC.** `%2RCNC 4\r` (OK) and `%2RCNC 8\r` (home) on fresh connections: expect `%2RCNC=OK` and the key
   on screen. Also try `%1RCNC 4`, since the class digit should not matter.
5. **CLSS and POWR 1 replies.** Record the exact `%1CLSS ?` and `%1POWR 1` replies (CLASS2? OK? null?).
6. **Port 4660.** `printf 'k01sU004\r' | nc <ip> 4660`: expect `k01y\r` and an OK keypress. Then send two
   commands in one write: expect both dropped.
7. **Standby matrix.** Test after (a) remote power key, (b) PJLink `POWR 0`, (c) 4660 standby, each with the
   WOL menu on and off:
   - does the IP answer ping and ARP?
   - does a WOL magic packet wake it?
   - how many seconds until TCP 4352 accepts?
   - is the DHCP lease or IP the same?
   - what does the power draw at the wall show?
8. **Power-mode menu.** Which of ECO, ACTIVE and FULL standby, and which fast-boot options, does the menu
   offer? What are the defaults?
9. **IR.** Learn the AWOL remote's power, OK and input keys (Control4 IR learning or an iLearn tool) and
   decode them: is the custom code 0x00CD? Test the candidate discrete codes 0x1D (power on) and
   0xE1–0xE4 (HDMI1–3, AV) from standby and from on. Is the remote IR, Bluetooth or both?
10. **CEC behind the receiver.** With the AVR's CEC on, does the projector wake on the Apple TV or Xbox
    turning on? Does it put the chain into standby when it turns off? Does it ever switch away from its
    HDMI input?
11. **Input labels.** Which physical port is INPT 31, 32 and 33, and which one is eARC? Check that
    `INPT 34` is AV.
12. **UDP notifications.** With the remote IP set to the controller, capture UDP 4352 on a test host (with
    the field temporarily pointed at it) during boot and an input change. Confirm `%2LKUP`, `%2POWR=1` and
    `%2INPT=`.

## Sources

Firmware (AWOL's public download, not redistributed):
- AWOL support, "How to Update AWOL Vision LTV Series Firmware": https://support.awolvision.com/hc/en-us/articles/16430205003023-How-to-Update-AWOL-Vision-LTV-Series-Firmware
- Files read inside the image: the image header; `tvconfig` (`ir_config.ini`, `apollo/*.ini`, `config/model/Customer_1.ini`, `config/sys.ini`); `/system/build.prop`; `/vendor/build.prop`; `/vendor/customer.prop`; `/system/priv-app/{PjLink,NetControlCommand,HotKeyDispatcherjbd,MTvSetting,TvSettingsPlus,AwolLink,XioConnectedSDK}` (manifests, DEX bytecode, resources)

Vendor and press:
- AWOL blog, LTV-3500 Pro vs Aetherion (MT9669, 3 GB, network specs): https://awolvision.com/blogs/awol-vision-blog/ltv-3500-pro-vs-aetherion
- Notebookcheck, LTV-3500 Pro on sale (Android 9.0, Control4): https://www.notebookcheck.net/AWOL-Vision-LTV-3500-Pro-Series-4K-Triple-Laser-Projector-now-on-sale-with-smart-home-upgrade.747304.0.html
- Notebookcheck, LTV-3500 Pro practical test (connectors): https://www.notebookcheck.com/4K-Ultrakurzdistanz-Beamer-Awol-Vision-LTV-3500-Pro-im-Praxis-Test-Brillantes-Bild-trifft-simple-Ausstattung.857252.0.html
- ProjectorCentral, LTV-3500 review (inputs, remote, CEC): https://www.projectorcentral.com/AWOL-Vision-LTV-3500-Triple-Laser-4K-UST-Review.htm
- Digital Trends, LTV-3500 Pro review (Android 9 UI, micro-USB service, Control4): https://www.digitaltrends.com/projector-reviews/awol-vision-ltv-3500-pro-review
- TechRadar, LTV-3500 Pro review: https://www.techradar.com/televisions/projectors/awol-ltv-3500-pro-review
- 9to5Toys, LTV-3500 review (two eARC claim): https://9to5toys.com/2022/03/01/awol-ltv-3500-ust-projector-review/
- HomeTheaterReview, 3000 Pro vs 3500 Pro (PJLink, Control4): https://hometheaterreview.com/vs/awol-vision-ltv-3000-pro-4k-ultra-short-throw-laser-projector-vs-awol-vision-ltv-3500-pro-ultra-short-throw-projector-comparison/
- AVS Forum, AWOL LTV-3500 Impressions (Pro = 3500 + PJLink; paywalled to automated fetch, snippets only): https://www.avsforum.com/threads/awol-ltv-3500-impressions.3236486/
- AVS Forum, best full-resolution 3D projectors (MT9669 claim, snippet only): https://www.avsforum.com/threads/best-full-resolution-3d-projectors-5k-in-2025-26.3336113/
- Blu-ray Forum, LTV-3500 Pro for integrators: https://forum.blu-ray.com/showthread.php?t=357867&page=2
- Tracxn, AWOL Vision company profile: https://tracxn.com/d/companies/awol-vision/__bu6tKMEzvTL0xPmaeSDU2AkdtlvIoouBSgYuy0Txwf4
- 36Kr, Shenzhen projector maker (Haigaote / AWOL R&D): https://eu.36kr.com/en/p/3528611660307588
- Ecoustics, CEDIA 2023 (Control4 in LTV-3500 Pro / 3000 Pro): https://www.ecoustics.com/products/awol-ltv-3000-3500-pro/
- AWOL product announcements (firmware features): https://awolvision.com/pages/important-product-announcements

Community and related code:
- tinogo, Unfolded Circle integration for AWOL Valerion/Aetherion (`pjlink.py`, `const.py`): https://github.com/tinogo/uc-intg-awol-valerion
- Valerion support, "What is AWOL Link?": https://support.valerion.com/hc/en-us/articles/17088458288143-What-is-AWOL-Link
- AWOL support, IR key value list (Aetherion only): https://support.awolvision.com/hc/en-us/articles/18152451291407-IR-Key-Value-List-for-remote-customization
- Home Assistant PJLink integration: https://www.home-assistant.io/integrations/pjlink/

Looked for and not found: an FCC grant or internal photos for the LTV series; teardown photos or videos of
the main board; posted `build.prop` dumps or Geekbench entries; any Home Assistant custom component,
Control4 forum thread, Reddit thread or Discord write-up about controlling an LTV-3500 Pro; an AWOL phone
remote app for the LTV series; Pronto or Global Caché IR codes for AWOL; owner reports on WOL, standby
networking, IP retention, boot time from standby, CEC behind an AVR, or dropped network commands.
