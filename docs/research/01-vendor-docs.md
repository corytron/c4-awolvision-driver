# 01 — What AWOL Vision itself publishes about remote control of the LTV-3500 Pro

Research date: 2026-12-02. Scope: vendor-published material only (awolvision.com, the dealer site awolvisionpro.com, AWOL's help center, AWOL-published manuals and integration files, AWOL press posts). Community findings, the Control4 driver's internals, the PJLink spec and LAN probing are covered by sibling documents.

Evidence labels: **VERIFIED** = read in a primary AWOL source; **REPORTED** = secondary source, or only a search-engine snippet of an AWOL page I could not open; **ASSUMED** = my inference.

## Summary

- **AWOL publishes a real command set, but not where owners look.** The user manual (current edition 2024-12-24, shared by LTV-3500 Pro / LTV-3000 Pro / LTV-2500) says nothing about network control. The integration material is on AWOL's dealer site, **https://awolvisionpro.com/pages/drivers**, as seven icons: Control4, Crestron, ELAN, Savant, URC, "IP Hex Codes" and "IP Control API". **VERIFIED**
- **"IP Control API" is a PJLink sheet.** It is one spreadsheet, *AWOL VISION Projectors PJLink Commands Integration Evaluation V01* (last modified 2026-06-28). It says the projector supports **PJLink Class 1 and Class 2**, lists the supported commands, and notes that **power-on over PJLink works only through Wake-on-LAN**. **VERIFIED**
- **"IP Hex Codes" is in fact the IR code set.** It has a key list (*IR&BT Remote Key Value List V03*, 2024-07-05: NEC protocol, custom code 0x00CE, with **discrete Power On/Off on custom code 0x00CD**) and a Pronto hex file of 18 keys. **VERIFIED**
- **The ELAN integration note gives the menu paths.** It was distributed by AWOL and written by Innovo, the ELAN driver's author, in Feb 2024. Its setup steps: Settings → Network → enable **WOL**; Settings → General → **PJLINK** → enable the PJLink switch, with **no password**. Its driver uses port **4352**, powers on with **WOL**, and waits **90 s** by default before the projector is controllable. **VERIFIED**
- **No RS-232 port and no trigger output on the LTV series.** The back panel has HDMI 1/2(eARC)/3, AV in, optical S/PDIF, LAN, USB, and a **Micro USB (Debug)** port. RS-232 exists only on the newer **Aetherion** (Google TV platform), which is not this projector. **VERIFIED**
- **The Control4 driver** is the file "AWOL Control 4.c4z" on Google Drive, linked from the dealer drivers page since at least 2024-09-16. AWOL claims it controls "power, volume, HDMI source switching and more". No version or date is published. **VERIFIED** (location and claim)
- **The platform is Android 9.0** (spec tables). The owner's "Android Keyboard (AOSP)" setting is AWOL's documented *General → Input Method* item. **VERIFIED**
- **The "remote IP" field in the PJLink settings is not explained in any AWOL document I found.** That is an open question.

## Which documents apply to which model

| Model | Platform | Documents that apply | Notes |
|---|---|---|---|
| **LTV-3500 Pro** (our target) | Android 9.0, AWOL launcher | 2024-12-24 manual; PJLink sheet V01; IR list V03 and Pronto file; ELAN note; Control4 .c4z | Product page (archived 2026-04-20) says "Compatible with Crestron, Control4, URC, Savant, and ELAN". **VERIFIED**. AWOL help center reportedly says the LTV-3500 Pro is withdrawn from sale. **REPORTED** |
| LTV-3000 Pro | same | same manual and integration files | Product page (archived 2026-11-19) has the same Control4 claim. **VERIFIED** |
| LTV-2500 | same | same manual | Product page lists "IP Control: PJLink, Control 4, SAVANT and Crestron". **VERIFIED** |
| LTV-3500 (2022, non-Pro) | same | 2022 manual (0607V03), 2022 menu guide | The PJLink sheet's model string reads "LTV-2500/LTV-3500". **VERIFIED**. AWOL's Sept 2023 announcement names only the 3500 Pro and 3000 Pro for Control4. **VERIFIED** |
| LTV-3500 Max | probably the same family (**ASSUMED**) | — | Appears only in late-2024 firmware notes (PJLink fix, Crestron XiO Cloud). **REPORTED** |
| AWOL Theater 3500X / 3500S / 3000X (Plus) | — | — | Product names on AWOL's AU site navigation. Appear to be LTV bundles. **ASSUMED** |
| Vanish Laser TV | — | — | Product page lists "IP Control PJLink, Control 4, Savant and Crestron". **REPORTED** (search snippet) |
| Aetherion Max / Pro | **Google TV**, Wi-Fi 7 | Aetherion manual 2026-02-09 | Has an **RS232** port and lists "Control 4" under Smart Home. **VERIFIED**. Firmware Q1015 (Nov 2026) adds "AWOL Link" with the "AWOL IP Control protocol" over IP and RS-232. **REPORTED** (help-center snippet). A different platform from the LTV: do not assume it carries over. |
| Valerion (AWOL sister brand) | — | — | Firmware Q0718 (Aug 2026) adds the same AWOL Link and AWOL IP Control. **REPORTED** |

## 1. Remote-control paths AWOL documents

### 1.1 PJLink (the documented IP path)

Source: *AWOL VISION Projectors PJLink Commands Integration Evaluation V01.xlsx*, the "IP Control API" icon on https://awolvisionpro.com/pages/drivers. It sits in an AWOL OneDrive share, in the folder "Control Drivers/IP control API". The file was created 2015-06-05 (probably a template) and modified 2026-06-28. **VERIFIED**

- The sheet says the network feature supports **Class 1 and Class 2**, and that projector status can be queried and settings changed over PJLink. **VERIFIED**
- **Port.** The sheet does not state one. The ELAN driver's property page, a screenshot in AWOL's ELAN note, shows **Port 4352**. **VERIFIED**. The UDP Class 2 search and notification ports are not stated. Standard 4352 is **ASSUMED**.
- **Authentication.** AWOL's ELAN note tells the installer to make sure the **PJLink password is empty or not set**. If a password was ever set, it says to **factory-reset the projector** and start again. So a password option exists, and the vendor's own integration avoids it. **VERIFIED**. Whether it is standard PJLink MD5 authentication is **ASSUMED**. Whether a password can be cleared without a reset is unknown.
- **"Remote IP" field.** No AWOL document mentions it. **ASSUMED** to be either the Class 2 notification destination (where `%2LKUP`/`%2POWR=`/`%2INPT=` notifications are sent) or a source allowlist. The PJLink research and the LAN probe should settle it.

Commands the sheet lists as supported, in its own wording. The response strings are the sheet's literal values. **VERIFIED**

| Command | Function | Values / response (from the sheet) | Sheet's remark |
|---|---|---|---|
| `%1POWR 1` / `%1POWR 0` | Power on / off | 1 = on, 0 = off | **On: "Can only support by Wake on Lan"** |
| `%1POWR ?` | Power status | 1 = on, 0 = off | No warm-up or cool-down codes listed |
| `%1INPT 31..34` / `%1INPT ?` | Input select / query | 31 HDMI 1, 32 HDMI 2, 33 HDMI 3, **34 AV** | |
| `%1INST ?` | Input list | 31, 32, 33, 34 | |
| `%1AVMT 11/10, 21/20, 31/30` / `%1AVMT ?` | Video mute ("Close Screen"), audio mute, both | as in PJLink | |
| `%1NAME ?` | Name | `AWOL VISION` | |
| `%1INF1 ?` | Manufacturer | `Elevation Technology Partners LLC` | |
| `%1INF2 ?` | Model | `LTV-2500/LTV-3500` | May not distinguish models (**ASSUMED**) |
| `%1INF0 ?` (sic; `INFO`) | Other info | `Laser Projector` | |
| `%1CLSS ?` | Class | "CLASS2" (i.e. 2) | |
| `%2SRCH` / `%2LKUP=` | Search / link-up notification | MAC `**:**:**:**:**:**` | |
| `%2POWER=` (sic; `%2POWR=`) | Power notification | 0 / 1 | |
| `%2INPT=` | Input notification | 31..34 | |
| `%2INPT` / `%2INPT ?` / `%2INST ?` | Input select / query / list | 31..34 (HDMI 1–3, AV) | |
| `%2SVER ?` | Software version | `********.**.**` = "software ver.DLP.MCU" | |
| `%2IRES ?` | Input resolution | horizontal × vertical | |
| `%2RRES ?` | Recommended resolution | 3840 × 2160 | |
| `%2SVOL 0/1` | Speaker volume step | 0 = down one, 1 = up one | Steps only, no absolute level |

The sheet does **not list** these: `ERST?` (error status), `LAMP?` (light-source hours), `INNM?` (input names), `SNUM?`, `FILT?`/`RFIL?`/`RLMP?`, `FREZ`, `MVOL` (microphone volume), or the `%2ERST=` notification. Whether they are unsupported or just not evaluated is unknown. **VERIFIED** (absence from the sheet)

Observation: AV is mapped to **34**, the digital group. Standard PJLink would put composite video in the 2x group. A driver should take the input list from `INST?` rather than hard-code it. **ASSUMED**

### 1.2 Wake-on-LAN (the only documented network power-on)

- The PJLink sheet says power-on is only possible by WOL. **VERIFIED**
- The ELAN note's setup steps: Settings → Network → enable WOL. The driver takes the projector's **MAC address** and IP, sends a WOL packet to power on, and the network must let WOL packets through. **VERIFIED**
- Which interface WOL wakes (wired, Wi-Fi or both) is not stated. Wired only is **ASSUMED**. The About → Information screen shows both a Wired MAC and a Wireless MAC (2022 menu guide). **VERIFIED**

### 1.3 Proprietary IP protocol

- AWOL does not publish a separate IP protocol for the LTV series. The only file behind "IP Control API" is the PJLink sheet. **VERIFIED**
- Firmware V1.00.1A.20240409 reportedly added "more IP control commands … for remote navigation" on the LTV-3000 Pro and LTV-3500 Pro. These are not in the PJLink sheet, so they may be an undocumented channel. **REPORTED** (projection.center, a reseller). The driver teardown and the LAN probe should look for it.
- The "AWOL IP Control protocol" / "AWOL Link" is announced only for Aetherion and Valerion firmware from 2026. **REPORTED**

### 1.4 RS-232, USB, triggers

- **No RS-232 on the LTV series.** The back-panel legend in the 2024-12-24 manual lists: 10 Optical S/PDIF, **11 Micro USB (Debug)**, 12 USB 1, 13 RJ-45 (LAN), 14 AV Input, 15 Power, 16 HDMI 2 (eARC), 17 HDMI 3, 18 USB 3 (power only), 19 HDMI 1, 20 TV-stick compartment. USB 2 is on the side. The spec tables list no serial port. **VERIFIED**. Some retailer and review pages claim RS-232C for the LTV-3500 Pro; AWOL's own manual and spec table contradict them. **REPORTED vs VERIFIED**
- No pinout, baud rate or serial command table exists for the LTV. A Micro-USB debug port is the only service port. Whether it carries ADB or a UART is **ASSUMED** unknown; AWOL documents nothing.
- No 12 V trigger output. **VERIFIED** (back panel)
- The **Aetherion** has an RS232 port. **VERIFIED**. Its command set is not published in anything I could open.

### 1.5 IR

Source: "IP Hex Codes" icon → OneDrive folder "Control Drivers/IR codes". It holds two files. **VERIFIED**

- *AWOL VISION IR&BT Remote Key Value List V03.xlsx* (created 2021-12-20, modified 2024-07-05): NEC protocol, **system code 0x00CE**, with the Bluetooth HID usage of each key.
- *AWOL-IR-Commands-Complete.txt* (2024-05-16): Pronto hex for 18 keys. I decoded them myself: 38 kHz NEC, address bytes 00 CE, and every command byte matches the xlsx. **VERIFIED**

| Key | NEC cmd (custom 0x00CE) | BT HID (page/usage) |
|---|---|---|
| Power toggle | 1A | 07/66 |
| **Power ON (discrete)** | **1D, custom code 0x00CD** | — |
| **Power OFF (discrete)** | **1C, custom code 0x00CD** | — |
| Sound | 9E | 07/F6 |
| File | 50 | 07/3E |
| Cast (Pronto name "SCREEN") | D7 | 07/A6 |
| Source | 12 | 07/BB |
| Setting | 0F | 07/EF |
| Up / Down / Left / Right | 26 / 27 / 24 / 25 | 07/52, 51, 50, 4F |
| Select (OK) | 28 | 0C/41 |
| Return (Back) | 5C | 07/F1 |
| Menu | 5A | 0C/40 |
| Home | 5B | 0C/223 |
| Mute | 1B | 07/7F |
| Light Mode ("BRIGHTNESS") | 7D | 07/A9 |
| Volume + / − | 0A / 0B | 07/80, 07/81 |

- The discrete power codes appear only in the xlsx, not in the Pronto file. They use a different custom code (0x00CD). Whether they work on a current-firmware LTV-3500 Pro is not stated. That is a hardware test.
- Discrete input codes are **not published**. Firmware V1.00.1A.20240409 reportedly "separated" the IR commands for the HDMI and Composite ports. **REPORTED**. No codes were found.
- The remote works in IR mode (red LED) or Bluetooth mode (blue LED). Pairing is by holding Menu. **VERIFIED** (manual)

### 1.6 HDMI-CEC

- The 2022 menu guide has *General → CEC Enable*: the AWOL remote controls the supplied Fire TV Stick. The product FAQ says the same. **VERIFIED**
- AWOL documents nothing about CEC power-on or standby of the projector from a source, about CEC input switching, or about CEC control of an AVR over eARC. **VERIFIED** (absence)

### 1.7 Phone app, voice, cloud

- AWOL publishes no phone remote-control app for the LTV that I could find. "Cast" / "Screen Share" is screen mirroring. **VERIFIED** (manual) / not found
- Alexa and Google Assistant appear in AWOL marketing only through Control4. HomeKit and Google Home are Aetherion features. **REPORTED / VERIFIED** (Aetherion manual)

## 2. Network-control settings: menu paths and wording

| Setting | Path (as published) | Source | Status |
|---|---|---|---|
| Wake-on-LAN | Settings → Network → Enable **WOL** | ELAN note (Feb 2024) | **VERIFIED** |
| PJLink on/off | Settings → General → **PJLINK** → enable "PJLINK Switch" | ELAN note | **VERIFIED** |
| PJLink password | Settings → General → PJLINK (keep empty) | ELAN note | **VERIFIED** |
| PJLink "remote IP" | not documented | — | open |
| Factory reset | Settings → About → Restore → Submit | ELAN note; 2022 menu guide (7.5 Restore) | **VERIFIED** |
| Version / MACs | Settings → About → Information (Product Model, Android System, **System Version**, Wired MAC, Wireless MAC, Manufacturer) | 2022 menu guide; help-center snippet | **VERIFIED** / **REPORTED** |
| Projector name | About → Local Name (probably what `NAME?` returns; **ASSUMED**) | 2022 menu guide | **VERIFIED** |
| Power-on source | General → Power Setting → **Default Source**: Last Time, Home, Composite, HDMI 1, HDMI 2, HDMI 3 | 2022 menu guide | **VERIFIED** |
| Sleep timer, standby LED, power-on LED | General → Power Setting | 2022 menu guide | **VERIFIED** |
| USB / HDMI auto-detection switches | General → Power Settings (added late 2024) | firmware notes | **REPORTED** |
| Input method "Android Keyboard (AOSP)" | General → Input Method | 2022 menu guide | **VERIFIED** (matches the owner's report) |
| Wired / wireless network, diagnosis | Network | 2022 menu guide | **VERIFIED** |

- AWOL documents **no "network standby", "eco" or standby-mode choice** for the LTV. The 2022 menu predates WOL and PJLink, and no newer menu guide is published. The only documented prerequisite for network power-on is the WOL switch. **VERIFIED** (absence)
- The PJLink and WOL items arrived with firmware after mid-2022, probably with the 2023 "Pro" firmware (**ASSUMED**). The ELAN note of Feb 2024 is the first AWOL-distributed text that names them. **VERIFIED**

## 3. Power behaviour

- **Boot time.** No figure is published. The ELAN note says the projector "turns on much faster" than 90 s, but **90 s is the average time until it is on the network and controllable**. That is why the ELAN driver's startup delay defaults to 90 s. **VERIFIED** (as the vendor-distributed note states it)
- **Cool-down.** Not documented. The manual says to turn off with the Power button, never by cutting mains while running. If Android hangs: unplug for one minute, then power on. **VERIFIED**
- **In standby.** Standby consumption is **0.5 W** (every LTV spec table). **VERIFIED**. Power-on from standby is documented only by WOL. That PJLink TCP is **not reachable in standby** is **ASSUMED**, from "only by Wake on Lan" and the ELAN driver's WOL-then-wait design. Whether `POWR ?` answers `0` while off is not stated. The standby power with WOL enabled is not stated.
- **Indicators.** "Standby Light Effect" flashes the LED white in standby and "Power ON Lamp Effect" keeps it on while running (2022 menu guide). **VERIFIED**. The power LED blinking red 5 times means the laser outlet is blocked (manual troubleshooting). **VERIFIED**
- **Known PJLink bug.** The late-2024 firmware fixed one on the LTV-3000 Pro, 3500 Pro and 3500 Max: a PJLink connection error that needed the PJLink switch toggled to recover. **REPORTED** (heimkinowelten.de, which attributes the list to AWOL)

## 4. Inputs, picture and audio, and what AWOL says is controllable

| Area | Published options | Controllable per AWOL |
|---|---|---|
| Inputs | HDMI 1 (inside the stick compartment), HDMI 2 (eARC), HDMI 3, AV In (composite), USB media, Android home (launcher). The source menu shows Composite, HDMI 1, HDMI 2, HDMI 3, USB. All HDMI are 2.0b, 4K60. **VERIFIED** | PJLink: HDMI 1–3 and AV (31–34). No PJLink code for USB or Home. IR: Source (menu) and Home keys. Product page: "HDMI source switching". **VERIFIED** |
| Picture modes | Standard, Vivid (default), Sport, Movie, Game, User. Low Delay Mode at Settings → Image → Advanced Settings (AWOL dealer FAQ). Dolby Vision, HDR10+, HDR10, HLG on the Pro. **VERIFIED** (2022 menu, FAQ, spec). Firmware has since changed per-mode settings. **REPORTED** | No PJLink command. No discrete IR. |
| Light (laser) modes | Bright, Standard (default), Soft, High Dynamic, Low Dynamic, User. Intelligent Light Sensing. **VERIFIED** (2022). A "Bright Enhanced" switch on the Pro models (late 2024). **REPORTED** | IR "Light Mode" key (7D); whether it cycles or opens a menu is unknown |
| Aspect / zoom | Auto, 4:3, Movie Expand, 16:9 (2022). **VERIFIED**. 2.35:1, 2.40:1 and dot-by-dot added late 2024. **REPORTED** | none |
| Sound modes | Standard, Music, Sports, User; EQ; DTS Virtual:X; Dolby Atmos. **VERIFIED** | IR "Sound" key (9E) |
| Audio output | Speakers (36 W stereo), Bluetooth, HDMI eARC (HDMI 2), S/PDIF. Format Auto, PCM or Bypass. Center-speaker mode with ThunderBeat (late 2024). **VERIFIED** / **REPORTED** | Volume: PJLink `SVOL` steps only, IR Vol± and Mute, `AVMT` audio mute. Product page: "volume". **VERIFIED** |
| Focus / keystone | Settings → Light → Focus (motor lens); Settings → Light → Manual Correction (8-point). **VERIFIED** | IR navigation only |

## 5. Firmware versions and control-related changes

| Version / date | Models | Control-relevant change | Status |
|---|---|---|---|
| 2022 (launch) | LTV-2500, LTV-3500 | Android 9.0. No PJLink or WOL in the published menu (2022-03/05 menu guide) | **VERIFIED** (menu guide) |
| 2023-09 ("20230923" OTA) | LTV-3500 Pro | Dolby Vision activation and a 2.5× contrast update. AWOL announces Control4 integration for the 3500 Pro and 3000 Pro (IFA 2023 post, 2023-09-01) | **VERIFIED** (AWOL blog) / version string **REPORTED** |
| V1.00.1A.20240409 | LTV series; IP item for 3000 Pro and 3500 Pro | "More IP control commands … for remote navigation"; IR commands for HDMI and Composite separated; network settings removed from the setup wizard | **REPORTED** (projection.center) |
| ~2024-10 (V1.00.1A.20241023 per forum) | all LTV; PJLink fix on 3000 Pro, 3500 Pro, 3500 Max | PJLink connection-error fix; USB/HDMI auto-detect switches in power settings; Crestron XiO Cloud (3500 Max); **factory reset on update** | **REPORTED** (heimkinowelten.de, projection.center) |
| 20250506 | LTV series | AWOL's help article recommends a manual USB update if System Version is earlier than 20250506. Contents unknown | **REPORTED** (snippet of the AWOL help center, which blocks automated reads) |
| Q1015 (Nov 2026) | Aetherion only | AWOL Link: AWOL IP Control protocol, IP and RS-232 | **REPORTED** |

Updates go over the air or by USB (FAT32, files in the root). Settings → About → Update. **VERIFIED** (manual) / **REPORTED** (help article). Several updates reset the projector to factory settings. Each reset would clear the WOL and PJLink switches, and a driver must survive that. The effect on the switches is **ASSUMED**; the resets themselves are **REPORTED**.

## 6. AWOL's Control4 driver: where it lives and what AWOL claims

- **Location.** https://awolvisionpro.com/pages/drivers. The page asks the visitor to click the icon to get the driver file. The Control4 icon links to a Google Drive file named **"AWOL Control 4.c4z"** (`https://drive.google.com/file/d/196Hb2k_lNqqYIOkg_O1-0P-n3Q4hVZZB/view`). **VERIFIED**
- **History (Wayback Machine).** On 2024-08-05 the icon pointed at a non-public OneDrive folder, "Control Drivers/Control 4". From 2024-09-16 to today it points at the same Drive file ID. A Drive file can be replaced in place, so the ID does not pin a version. **VERIFIED**
- **Version and date.** Not stated on the page. The driver teardown should read them from `driver.xml`.
- **AWOL's claims.**
  - LTV-3500 Pro and LTV-3000 Pro product pages, "Smart Room Ready": AWOL "is now seamlessly integrated with Control4", controlling "power, volume, HDMI source switching and more". **VERIFIED**
  - The same pages say "Compatible with Crestron, Control4, URC, Savant, and ELAN". **VERIFIED**
  - AWOL's IFA 2023 post (2023-09-01, and the EU blog 2023-09-12) announces "integration of Control4 technology" into the LTV-3500 Pro and LTV-3000 Pro. **VERIFIED**
- **Not found** in a search of Control4's public driver database. **REPORTED** (search only; the database page needs JavaScript)
- **Other systems.**
  - **ELAN:** a real driver, AWOL.EDRVC by Innovo, v23.05.15.00, dated 2023-05-11, needs ELAN Core 8.7.605 or later. It uses PJLink on 4352 and WOL with the MAC, its startup delay is 90 s, and its integration note is dated 2024-02-21. **VERIFIED**
  - **Crestron, Savant, URC:** the icons only link to those vendors' home or login pages. No AWOL file. **VERIFIED**

## Sources

Primary (AWOL-published):

- AWOL manuals page: https://awolvision.com/pages/manual (archive 2026-10-14; older snapshots 2023-12 and 2024-06 list the 2022 manual and the menu guide)
- LTV-3500 Pro / LTV-3000 Pro / LTV-2500 user manual, 2024-12-24 edition: https://cdn.shopify.com/s/files/1/0554/7445/4576/files/usAWOL-LTV-2500-3000-3500_2024.12.24_compressed_edition.pdf (32 pages, image-only)
- 2022 user manual (LTV-3500/LTV-2500): https://cdn.shopify.com/s/files/1/0554/7445/4576/files/User_manual_for_AWOL_VISION_0607V03_1_-compressed.pdf
- "AWOL Menu Items" guide (2022, 16 pages): https://cdn.shopify.com/s/files/1/0554/7445/4576/files/AWOL_Menu_Items_5-27-22.pdf
- Aetherion user manual 2026-02-09: https://cdn.shopify.com/s/files/1/0554/7445/4576/files/Aetherion_User_Manual_20260209_compressed.pdf
- LTV-3500 Pro product page: https://awolvision.com/products/4k-3d-triple-laser-projector-ltv-3500-pro (read via https://web.archive.org/web/20260420141422/…; the live site rate-limits automated reads)
- LTV-3000 Pro product page: https://awolvision.com/products/4k-3d-triple-laser-projector-ltv-3000pro (archive 2026-11-19)
- LTV-2500 product page: https://awolvision.com/products/awol-vision-4k-tri-chroma-laser-projector-ltv-2500 (archive 2026-09-03)
- Dealer drivers page: https://awolvisionpro.com/pages/drivers (live 2026-12-02; Wayback 2024-08-05, 2024-09-16, 2024-12-10, 2025-03-19, 2025-06-20)
- Files behind the dealer page's icons (AWOL OneDrive shares, folder "Control Drivers"): IP control API/*AWOL VISION Projectors PJLink Commands Integration Evaluation V01.xlsx*; IR codes/*AWOL VISION IR&BT Remote Key Value List V03.xlsx* and *AWOL-IR-Commands-Complete.txt*; ELAN/*Integration Note AWOL Nice.docx* and *AWOL.EDRVC*
- Dealer FAQ: https://awolvisionpro.com/pages/faq
- IFA 2023 announcement: https://awolvision.com/blogs/news/awol-vision-to-unveil-ground-breaking-triple-laser-projectors-with-dolby-vision-and-control4-integration-at-ifa-2023 and https://awolvision.eu/blogs/awol-vision-blog/awol-vision-to-unveil-ground-breaking-triple-laser-projectors-with-dolby-vision-and-control4-integration-at-ifa-2023

AWOL help center (Cloudflare blocks automated reads; only search snippets were seen, so these count as **REPORTED**):

- https://support.awolvision.com/hc/en-us/articles/16430205003023-How-to-Update-AWOL-Vision-LTV-Series-Firmware
- https://support.awolvision.com/hc/en-us/articles/17448158129935-How-do-I-choose-between-the-AWOL-Aetherion-projector-and-AWOL-LTV-series-projector
- https://support.awolvision.com/hc/en-us/articles/18152198638479-AWOL-Aetherion-Firmware-Release-Notes-Nov-2026-Firmware-Q1015-OTA1
- https://support.valerion.com/hc/en-us/articles/17028893713167-AWOL-Valerion-Firmware-Release-Notes-Aug-2026-Firmware-Q0718-OTA3

Secondary:

- https://projection.center/blog/news/new-awol-vision-software.html (2024-04-26, V1.00.1A.20240409)
- https://projection.center/blog/news/new-features-and-improvements-in-the-firmware-update-for-awol-vision-ltv-models.html (2024-11-15)
- https://en.heimkinowelten.de/neues-performance-update-fuer-awol-vision-laser-tvs/ (2024-10-30, PJLink fix)
- FCC: grantee code 2A2S9 (Elevation Technology Partners LLC). The only ID found is **2A2S9-AWOL-RC**, the remote, granted 2022-01-04 (fccid.io / fcc.report via search; both sites block automated reads). No projector FCC ID was found. A modular radio grant is **ASSUMED**. **REPORTED**

## What I looked for and could not find

- Any AWOL page explaining the PJLink **"remote IP"** field.
- A PJLink port or password statement in AWOL's own text (the port came only from the ELAN screenshot).
- Boot-time, cool-down or standby-mode figures, or a "network standby" option.
- A current (post-2022) LTV menu guide or a manual section on network control.
- Discrete IR input codes; an RS-232 or proprietary IP command set for the LTV.
- The Control4 driver's version or date on any AWOL page; a listing in Control4's driver database.
- The full text of AWOL's help-center articles (blocked) and of the Amazon-hosted bundle guides on manuals.plus (blocked).
- A projector FCC ID (the FCC mirrors blocked; the FCC's own search is a form).

## Open questions only the owner or the hardware can answer

1. **Firmware.** What does Settings → About → Information show for System Version, Android System and the wired and wireless MAC addresses? Is it at or past 20250506, and past the late-2024 PJLink fix?
2. **"Remote IP".** What does the field do? Does PJLink refuse connections from any other address, or is it only the Class 2 notification target? What happens if it is left blank?
3. **Standby reachability.** With WOL on and the projector off, does TCP 4352 accept connections? Does `%1POWR ?` answer `0`, or is the port closed until boot? Does `%1POWR 1` do anything?
4. **WOL details.** Does it work on the wired MAC only, or over Wi-Fi too? Does it work after a mains power cut (cold start)? Do the WOL and PJLink switches survive firmware updates?
5. **Timings.** How long from the WOL packet to PJLink answering? How long from `POWR 0` until it accepts WOL again?
6. **PJLink password.** Is one set? Can it be cleared without a factory reset? If one is set, is the handshake standard MD5?
7. **IR.** Do the discrete Power On/Off codes (custom 0x00CD, 1D/1C) work on this unit? Are there discrete input codes since the April 2024 firmware?
8. **Identification.** What do `INF2 ?`, `NAME ?` and `SVER ?` return on the house unit, and is the AV input really code 34?
9. **Navigation over IP.** Do the "IP control commands for remote navigation" (April 2024 firmware) exist, and on which port or protocol? (Driver teardown and LAN probe.)
10. **Input behaviour.** How are General → Power Setting → **Default Source** and the USB/HDMI auto-detection switches set? Does HDMI-CEC activity from a source change input or power the projector, and would that fight Control4 input selection?
11. **AV mute.** Does `AVMT 11` ("Close Screen") switch the laser off or only blank the image?
12. **Model label.** Is the unit an LTV-3500 Pro and not a 3500 Max or Theater-bundle variant (rating label)?
