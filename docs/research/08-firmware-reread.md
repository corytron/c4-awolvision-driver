# 08 — Firmware re-read: the 4660 queries, PJLink reply details, 4660 edge behaviour

A second, narrower reading of AWOL's publicly downloadable LTV-series firmware, build 20250506. It is the
same material as `04-platform-community.md`. Nothing was sent to the projector or to any device on the LAN.
It answers items **R1, R2 and R3** of `docs/fake-projector-design.md` §8.4.

The two programs read are the PJLink server (`com.kingboard.pjlinkserver`) and the 4660 server
(`com.fanzc`, with its command table `/vendor/customer.prop`). Two framework files were also read: the
window manager's key policy and its global-key list, to answer what key code 202 does.

Marks:
- **VERIFIED**: read in the firmware's bytecode, resources or properties. This is what the design calls FW.
- **ASSUMED**: an inference, with its reason.
- **UNKNOWN**: the firmware does not say. Each one names the design's hardware check (§8.2, §8.3) that
  settles it.

## Summary

- **R1: the 4660 server has no reachable status query in this build.** The dispatcher has handlers named
  `Get_Power_Status`, `Get_Input_Source`, `Get_Volume`, `Get_Mute`, `Get_MAC_Addr`, `Get_Device_Name` and
  `Get_Temperature`, and more. But a frame reaches a handler only through `/vendor/customer.prop`, and that
  file has **no entry for any of them**. No byte sequence sent to port 4660 can trigger a query (VERIFIED).
  Even if one could:
  - four of the seven handlers are empty (input, mute, MAC);
  - two need reply templates that are also missing from the file (volume, device name, temperature);
  - only the power query would answer, always `Now ON` + LF.
  
  All seven `k01_queries.*.frame` stay `null`, now marked `"source": "R1"`. The driver can read no state
  over 4660.
- **R1: what port 4660 can and cannot set.** Several rows the design lists do nothing:
  - **`Volume` (absolute) and `Mute_ON`/`Mute_OFF` are empty stubs.** They do nothing and send no reply.
  - **`Picture_Model_*` (`k01sM@0x`) has no handler** at all: no action, no reply.
  - `HDTV_Power_STBY`/`HDTV_Power_ON` inject key code 202 and **send no reply**. Key 202 is Android's
    gamepad `BUTTON_15`, which neither the window-manager policy nor the global-key list handles, so it
    almost certainly does nothing (ASSUMED; G5 settles).
  - `Power_Off` (key 26) is Android's power key, a toggle. On this firmware a short press is configured to
    put the projector to sleep, and the 4660 server only runs while it is awake, so in practice it means
    "standby".
  - What does work: the ten keypad keys, volume up/down as single key steps, a mute *toggle* key, the
    inputs, and the SDR picture-mode value command. That last one replies `k01n` even when it succeeds.
- **R2: PJLink detail.** The reply class is fixed per command, not echoed:
  - `1` for AVMT, NAME, INF1, INF2, INFO and CLSS;
  - `2` for SVER, IRES, RRES and RCNC;
  - POWR and INPT answer `1` only when the request's class is `1`, otherwise `2`;
  - INST echoes the request's class character.
  
  **SVOL never replies.** **RCNC replies end in two CRs.** The UDP search reply has no terminator and the
  MAC in upper case, and goes to port 4352, not to the sender's port. There is **no authentication
  timeout in practice**. A valid-looking but unknown `INPT` (for example `35`) answers `OK` and switches to
  HDMI1. Command letters are case-sensitive. Text before the first `%` is ignored. CR, LF and CR LF all end
  a line. `AVMT ?` on a fresh database answers `11`.
- **R3: 4660 edges.**
  - The wildcard match is a **pure prefix** (5 or 6 bytes): no length, digit or CR check. Non-digit values
    become 0.
  - There is no NAK for out-of-range values on the rows the driver would use: those rows are stubs or have
    no handler.
  - Key and input replies are sent while the action is still in flight (key injection runs on its own
    thread; inputs are a broadcast).
  - The accept loop pauses 100 ms after every accepted connection.
  - Neither server has any start-up delay, socket timeout or suspend handling.
  - PJLink sends `%2POWR=1` once per process lifetime and `%2LKUP=` at every network-up.

---

## R1 — the 4660 status queries, key 202, Power_Off, volume

### R1.1 The seven queries

How a frame reaches a handler (VERIFIED):
1. The connection thread converts each read chunk to upper-case hex.
2. It looks that hex up as a key in `/vendor/customer.prop`, first exactly, then as a 5-byte prefix plus
   a 3-digit wildcard, then as a 6-byte prefix plus a 2-character wildcard (R3.1).
3. It passes the **value** of the matching line, a function name, to the dispatcher.

The dispatcher compares that name against its handler names. No other input path exists: the protocol
constant `k01s` defined in the app is never read.

`/vendor/customer.prop` holds 96 entries. None of them names a `Get_*` function or a `Return_*` reply
template.

| Query (design name) | Handler | Frame in the table | Reply it would write if reachable | Reachable in 20250506 | Mark |
|---|---|---|---|---|---|
| `power` | `Get_Power_Status` | **none** | `Now ON` + LF (0x0A), always; no ACK before it | no | VERIFIED |
| `input` | `Get_Input_Source` | **none** | nothing: the handler is empty | no | VERIFIED |
| `volume` | `Get_Volume` | **none** | reads template `Return_Volume` from the table (absent) → nothing. With a template: current music-stream volume substituted into it, + LF | no | VERIFIED |
| `mute` | `Get_Mute` | **none** | nothing: empty handler | no | VERIFIED |
| `mac` | `Get_MAC_Addr` | **none** | nothing: empty handler | no | VERIFIED |
| `name` | `Get_Device_Name` | **none** | needs template `Return_Device_Name` (absent) and a model property (absent; falls back to a reference-design default). It would fail before replying | no | VERIFIED |
| `temperature` | `Get_Temperature` | **none** | needs template `Return_Temperature` (absent) → nothing | no | VERIFIED |

Consequences:
- The fake's `k01_queries` keep `frame: null` for all seven. Nothing on port 4660 answers a query.
- The driver cannot poll power, input, volume or mute over 4660. Port 4660 being reachable means awake.
  State comes from PJLink (`INPT ?`, `AVMT ?`) or not at all. The firmware also has **no volume query on
  any channel**: PJLink here has no `MVOL` and no volume read-back.
- H1 cannot find query frames, because there are none. It can still confirm that a plausible guess such as
  `k01sGetPower` gets no reply (UNKNOWN only in the sense of a cross-check).

### R1.2 What every 4660 row does

Every row of the table and its handler (VERIFIED).
- **ACK** is `k01y` + CR and **NAK** is `k01n` + CR. They are written with no LF.
- "Async" means the action runs on a thread the handler starts, and the reply is written without waiting
  for it.
- For lock, restore-defaults, language, clock and setup-wizard functions, the publication rules allow
  names only.

| Name in the table | Frame (+ CR unless noted) | Match | Action | Reply | Order | Mark |
|---|---|---|---|---|---|---|
| `Power_Off` | ``k01s`000`` (0x60) | exact | key 26 (POWER), async | ACK | **ACK first**, then key | VERIFIED |
| `HDTV_Power_STBY` | `k01sA000` | exact | key 202, async | **none** | — | VERIFIED |
| `HDTV_Power_ON` | `k01sA001` | exact | key 202, async | **none** | — | VERIFIED |
| `Input_HDMI1` | `k01sB014` | exact | source broadcast, index 5 | ACK | broadcast, then ACK; the source changes later | VERIFIED |
| `Input_HDMI2` | `k01sB024` | exact | index 6 | ACK | same | VERIFIED |
| `Input_HDMI3` | `k01sB034` | exact | index 7 | ACK | same | VERIFIED |
| `Input_AV` | `k01sB001` | exact | index 2 | ACK | same | VERIFIED |
| `Input_Android` | `k01sB00A` | exact | index −1 (the Android home, ASSUMED) | ACK | same | VERIFIED |
| `Input_HDMI4` | `k01sB044` | exact | index 8 (no such port on this model) | ACK | same | VERIFIED |
| `Input_HDMI` | `k01sB004` | exact | index 6 | ACK | same | VERIFIED |
| `Input_ATV`, `_DTV`, `_S_Video1`, `_S_Video2`, `_YPbPr`, `_DVI`, `_VGA`, `_OPS1`, `_OPS2`, `_USB`, `_DP`, `_SDI1`, `_SDI2` | `k01sB000`, `B010`, `B002`, `B012`, `B003`, `B005`, `B006`, `B007`, `B017`, `B008`, `B009`, `B00B`, `B01B` | exact | indices 1, 0, 2, 2, 3, 5, 4, 3, 3, 12, 4, 1, 1. Inputs this model lacks: never send | ACK | same | VERIFIED |
| `Key_Pad_UP` … `RIGHT` | `k01sU000` … `U003` | exact | keys 19, 20, 21, 22, async | ACK | ACK while the key is in flight | VERIFIED |
| `Key_Pad_ENTER` | `k01sU004` | exact | key 66 (ENTER), async | ACK | same | VERIFIED |
| `Key_Pad_INPUT` | `k01sU005` | exact | key 178 (TV_INPUT), async | ACK | same | VERIFIED |
| `Key_Pad_MENU` | `k01sU006` | exact | key 82, async | ACK | same | VERIFIED |
| `Key_Pad_EXIT` | `k01sU007` | exact | key 4 (BACK), async | ACK | same | VERIFIED |
| `Key_Pad_SETTING` | `k01sU008` | exact | key 176 (SETTINGS), async | ACK | same | VERIFIED |
| `Key_Pad_MUTE` | `k01sU009` | exact | key 164 (VOLUME_MUTE): a **toggle** | ACK | same | VERIFIED |
| `Volume_Down` | `k01sP200` | exact (checked before the wildcard) | key 25, async | ACK | same | VERIFIED |
| `Volume_Up` | `k01sP201` | exact | key 24, async | ACK | same | VERIFIED |
| `Volume` | `k01sP` + 3 characters | prefix-5 | **none: empty stub** | **none** | — | VERIFIED |
| `Mute_ON` | `k01sQ001` | exact | **none: empty stub** | **none** | — | VERIFIED |
| `Mute_OFF` | `k01sQ000` | exact | **none: empty stub** | **none** | — | VERIFIED |
| `Picture_Model_Sdr` | `k01s\` + 3 characters | prefix-5 | picture mode := the number (picture HAL, synchronous) | **NAK, always, even on success** | action, then reply | VERIFIED |
| `Picture_Model_Hdr` | `k01s]` + 3 characters | prefix-5 | **none** | NAK | — | VERIFIED |
| `Picture_Model_Dynamic` … `_Sports` (10) | `k01sM@00` … `M@09` | exact | **no handler** | **none** | — | VERIFIED |
| `Picture_Size_*` (5) | `k01sM000` … `M004` | exact | **no handler** | none | — | VERIFIED |
| `Color_Mode_*` (4) | `k01sH000` … `H003` | exact | **no handler** | none | — | VERIFIED |
| `Contrast`, `Brightness`, `Sharpness`, `Saturation`, `Hue` | `k01sC`, `D`, `E`, `F`, `G` + 3 characters | prefix-5 | **no handler** | none | — | VERIFIED |
| `Power_Light` | `k01s_` + 3 characters | prefix-5 | turns the automatic light control off, then sets the laser module's "power light" to the number | ACK | action, then ACK | VERIFIED. That this is the laser brightness level, and its range, are ASSUMED/UNKNOWN: a hardware check with the owner's go-ahead |
| `Sound_Model` | `k01s^` + 3 characters | prefix-5 | sound mode := the number | NAK, always | action, then reply | VERIFIED |
| `SRS_ON`/`SRS_OFF`, `Bass`, `Treble`, `Balance` | names only | — | empty stubs | none | — | VERIFIED |
| `Number` | `k01sT` + 3 digits | prefix-5 | digit key 0–9 (keys 7–16), async | ACK. **NAK when the value is ≥ 10 or the chunk does not end in CR** | key, then ACK | VERIFIED |
| `System_Info` | `k01s[000` | exact | opens the device-information screen | ACK | action, then ACK | VERIFIED |
| Remote-control enable/disable, button lock, menu lock, power lock (lock functions) | names only | — | power lock: empty stub; the others act | ACK (power lock: none) | — | VERIFIED; **never send** |
| `Restore_Default` | names only | — | starts a background thread named for a restart. That it resets the settings is ASSUMED from the name | none | — | VERIFIED (no reply, thread start); **never send** |
| OSD language (5 entries) | names only | — | empty stubs | none | — | VERIFIED; never send |
| Clock: year, month, day, hour, minute, second | names only | prefix-6 | sets the clock | ACK, or NAK on a bad value | — | VERIFIED; never send |
| Setup wizard enable/disable | names only | — | no-ops | none | — | VERIFIED; never send |

The design's `k01_table` (§3.2) differs from this in six rows:
- `key202_*`: no ACK.
- `volume_set`: a stub with no reply.
- `mute_on`/`mute_off`: stubs with no reply.
- `picture_mode` (`M@`): exact frames with no handler and no reply, **not** an `any2` row.
- `sdr_mode`: replies NAK after acting.
- `hdr_mode`: NAK with no action.

The only `any2` (6-byte prefix) frames in the whole table are the clock functions.

### R1.3 Key code 202

`setPowerOn` and `setPowerStandby` both inject code 202 through Android's instrumentation, asynchronously,
with no reply (VERIFIED).
- Android defines 202 as `KEYCODE_BUTTON_15`, a gamepad button.
- In this firmware's window-manager policy, none of the key-handling methods treat 202 specially:
  "before queueing", "before dispatching", "wake key" and "global key" (VERIFIED).
- The framework's global-key list routes 20 key codes to TV apps and 202 is not among them (VERIFIED).
- No vendor key layout maps a scancode to it (VERIFIED for the six vendor `.kl` files).

So 202 is delivered to whichever app has focus as an unhandled gamepad button. **ASSUMED: no visible
effect.** A native-layer hook cannot be excluded from what was read. G5 (`k01sA000` once) settles it.
Recommended `k01.key202` = `none`, with no reply.

### R1.4 `Power_Off` (key 26)

It injects `KEYCODE_POWER` as one down/up pair, which counts as a short press (VERIFIED).
- This firmware's `config_shortPressOnPowerBehavior` is **2**, "really go to sleep" (VERIFIED, framework
  resources), and the long-press and double-press settings are not involved.
- In Android, the power key is a toggle: it puts an interactive device to sleep and wakes a sleeping one.
- Port 4660 is served only while Android runs and is interactive (ASSUMED: in standby the process is
  frozen), so from the port it means **standby**.

ACK first, then the key (VERIFIED). Whether "sleep" here is the same suspend as the remote's power key:
ASSUMED yes, because it is the same key code. H7 confirms.

### R1.5 Volume range and step

- `ro.config.media_vol_steps=100` (VERIFIED, vendor properties), so the music stream runs **0–100**.
- Every volume path in both apps moves that stream by **one index**:
  - 4660 `Volume_Up`/`Volume_Down` inject keys 24/25;
  - PJLink `SVOL` calls the stream's adjust method with ±1 and shows the on-screen bar.
  
  VERIFIED calls; one index per key is ASSUMED from standard Android behaviour.
- No channel sets an absolute volume: `Volume` is a stub.
- No channel reads the volume back.
- With HDMI-CEC system audio active, the volume keys may be redirected to the receiver (ASSUMED).

---

## R2 — PJLink reply details

All VERIFIED unless marked. The server makes **one `readLine()`** on a buffered reader with UTF-8
decoding, then works on the text **from the first `%` onward**.

### R2.1 Line handling

| Topic | Behaviour | Mark |
|---|---|---|
| Line ends | CR, LF and CR LF each end the line (`BufferedReader.readLine`). Bytes after the line that arrived in the same read are buffered and discarded; the socket is then closed | VERIFIED (reader class); the FIN/RST distinction ASSUMED as in design PJ5 |
| End of file with no line | Back to `accept()` **without closing** that socket | VERIFIED |
| End of file after a partial line | The partial line is processed (standard reader behaviour) | ASSUMED |
| Header | No password: everything before the first `%` is dropped; **a line with no `%` is closed silently**. The class character (position 1) is **not** checked; the separator (position 6) is **not** checked | VERIFIED |
| Minimum length | Text from `%` shorter than 7 characters: closed with no reply | VERIFIED |
| Command letters | Positions 2–5, compared **case-sensitively** with upper-case names: `%1name ?` is unknown, so closed with no reply | VERIFIED |
| Unknown command | No reply, close. Never `ERR1` | VERIFIED |
| Password set | Greeting `PJLINK 1 ` + 8 **lower-case** hex characters (the first 8 of a random UUID) + CR, with no space after the seed. The text before the first `%` must equal the MD5 of seed+password, compared ignoring case. Wrong: `PJLINK ERRA` + CR, then close. **A line with no `%` while a password is set throws an exception the thread does not catch: the PJLink server thread dies**, and probably the app with it (ASSUMED). It is back only after the service is re-created | VERIFIED code; the app restart ASSUMED; H14 (the design must not send such a line to the unit) |
| Authentication timeout | The 30 s timer starts only **after** the line has arrived and is cancelled at once, so it never fires. A client that sends nothing holds the thread forever, with or without a password | VERIFIED |
| No password | Greeting `PJLINK 0 ` + CR (a space before the CR) | VERIFIED |

### R2.2 Replies per command

`c` is the request's class character (position 1). "Close" means the socket is closed with nothing sent.

| Line | Reply (exact) | Effect, and order | Undescribed parameter | Mark |
|---|---|---|---|---|
| `%cPOWR ?` (any line ending in `?`) | `%1POWR=1` CR if c is `1`, else `%2POWR=1` CR | none | Only the **last character** is examined: ends `?` → query; ends `1` → on; ends `0` → off; anything else → close | VERIFIED |
| `%cPOWR 1` (any line ending in `1`) | `%1POWR=OK` CR (c=`1`) / `%2POWR=OK` CR | stores "1"; nothing else | e.g. `%1POWR 21` = on | VERIFIED; `OK` is the stored reply text of a fresh database, which nothing changes |
| `%cPOWR 0` (any line ending in `0`) | `%1POWR=OK` CR / `%2POWR=OK` CR | **reply first**, then stores "0", then full Android shutdown | e.g. `%1POWR 10` = **off** | VERIFIED |
| `%cINPT ?` (ending in `?`) | `%1INPT=` (c=`1`) or `%2INPT=` + one of `31`, `32`, `33`, `34`, `0`, `ERR3` + CR | none | — | VERIFIED |
| `%cINPT xy`, line exactly 9 characters | `%1INPT=OK` CR / `%2INPT=OK` CR, **sent before** the switch | `31`→index 5, `32`→6, `33`→7, `34`→2; **any other pair that passes the check → index 5 (HDMI1)** | Check: x in 1–6; y in 1–9 when c=`1`, or 1–9 or A–Z otherwise. Failing the check, or length ≠ 9 → close | VERIFIED |
| `%cAVMT ?` | `%1AVMT=<stored>` CR, **always class 1** | none | — | VERIFIED |
| `%cAVMT xy`, exactly 9 characters, x in 1–3, y in 0–1 | `%1AVMT=OK` CR, **sent before** the action | 11 laser off; 10 laser on; 21 audio mute; 20 audio unmute; 31 laser off + mute; 30 laser on + unmute. Stores xy | Anything else → close | VERIFIED, pairing included |
| `%cSVOL …` | **none, ever** | ends `1` → volume +1; **anything else → volume −1** (including `?`), then close | — | VERIFIED |
| `%cRCNC n` | `%2RCNC=OK` CR **CR** (two CRs), always class 2, after the key has been injected **synchronously** | n (character 7 only) 0–8: up, down, left, right, dpad-centre, back, menu, settings, home | n = `9` → `%2RCNC=ERR2` CR CR. A non-digit, or a line that ends at character 6 → close | VERIFIED |
| `%cNAME …` | `%1NAME=<device name, or AWOL>` CR | none | The parameter is ignored: any line of 7 or more characters answers | VERIFIED |
| `%cINF1 …`, `INF2 …`, `INFO …`, `CLSS …` | `%1INF1=AWOL VISION`, `%1INF2=<product name>`, `%1INFO=Tri-Chroma Laser`, `%1CLSS=CLASS2`, each + CR, **always class 1** | none | parameter ignored | VERIFIED. INF2 comes from a product name stored on the unit, falling back to `LTV` |
| `%cSVER …` | `%2SVER=<incremental>.<yyyyMMdd>.<DLP hex>.<MCU hex>` CR | none | ignored | VERIFIED form. On 20250506 it starts `V1.00.1A.20250506.`; the last two fields are UNKNOWN until C3 |
| `%cIRES …` | `%2IRES=<w> <h>` CR when the input timing has a non-zero frame rate. Otherwise `%2IRES=` + the TV banner's video-info text + CR | none | ignored | VERIFIED. The no-signal text is UNKNOWN (H19), so it is **not** a literal `ERR3` |
| `%cRRES …` | `%2RRES=3840 2160` CR | none | ignored | VERIFIED |
| `%cINST …` | `%` + c + `INST=31 32 33 34` CR: **echoes c**, whatever character it is | none | ignored | VERIFIED |

What the design's `pjlink.reply_class` should become (VERIFIED). Neither existing value (`research` nor
`echo`) is right:

| Command | Reply class |
|---|---|
| POWR, INPT | `1` if the request's class is `1`, else `2` |
| AVMT, NAME, INF1, INF2, INFO, CLSS | always `1` |
| SVER, IRES, RRES, RCNC | always `2` |
| INST | the request's character, echoed |
| SVOL | no reply |

### R2.3 Stored state

The PJLink app keeps a one-row database (Room/SQLite). It survives reboots (VERIFIED: an on-device
database). A fresh database starts with these values (VERIFIED):
- POWR reply text `OK`;
- power status `0`;
- AVMT reply text `OK`;
- **AVMT status `11`**;
- every error field `0`.

So on a never-used unit, `AVMT ?` answers `11` (laser off) while the picture is on. Afterwards it answers
the last code that was **set over PJLink**, whatever the remote has done since.

### R2.4 UDP 4352

| Topic | Behaviour | Mark |
|---|---|---|
| Search match | any datagram **containing** `%2SRCH` | VERIFIED |
| Search reply | `%2ACKN=` + MAC, **with no terminator** | VERIFIED |
| MAC format | the wired interface's MAC, **upper case**, colon-separated (17 characters), even when the projector is on Wi-Fi | VERIFIED |
| Reply destination | the sender's address, **port 4352**, not the sender's source port. Sent from the server's own socket (source port 4352) | VERIFIED |
| Delay | none | VERIFIED |
| After every datagram | the socket is closed and re-opened, search or not; anything else is ignored | VERIFIED |
| Notifications | `%2LKUP=<MAC>` CR, `%2POWR=1` CR, `%2INPT=3x` CR. Each sent from a **new socket on an ephemeral port**, each on its own thread, to the stored notification address, port 4352. Nothing is sent when the address is empty | VERIFIED |
| When | at service start and at every connectivity change to "connected", while the server runs: `%2POWR=1` **only the first time in the process's life**, then `%2LKUP=` **every time**. Started in that order, from separate threads, so the order on the wire is not guaranteed | VERIFIED |
| Input notification | sent for every input-change broadcast from the TV app, with **no de-duplication**. Mapped from the last digit of the broadcast's input id: 5→`31`, 6→`32`, 7→`33`, 2→`34`; unparseable → `31`. Sent only while the network is connected | VERIFIED. Whether the TV app broadcasts on re-selecting the same source or on returning to the front is UNKNOWN (G7) |
| PJLink switched on at runtime | the server starts, but the input-change listener is registered only when the service is created with the switch already on. So after enabling PJLink in the menu, **input notifications start only after the next reboot** | VERIFIED |

---

## R3 — 4660 edge behaviour and start/stop timing

### R3.1 Matching and values

| Topic | Behaviour | Mark |
|---|---|---|
| Read | `read()` of up to 100 bytes; exactly the bytes read are converted, upper-case hex, no separators | VERIFIED |
| Step 1 | exact: the whole chunk equals a table key, **its CR included** | VERIFIED |
| Step 2 (`digits3`) | runs if the chunk is at least 5 bytes: **its first 5 bytes** + the wildcard key. No length, digit or CR check | VERIFIED |
| Step 3 (`any2`) | runs if the chunk is at least 6 bytes: first 6 bytes + the wildcard key. Only clock functions use it | VERIFIED |
| Value (step 2) | bytes 5–7 as text, parsed as a decimal integer. A sign is accepted (`-05` → −5); **anything else → 0**; a chunk shorter than 8 bytes → 0 | VERIFIED |
| Value (step 3) | bytes 6–7; anything else → −1 | VERIFIED |
| "Ends in CR" | recorded per chunk, but only `Number` and the clock functions check it | VERIFIED |
| Unmatched | nothing sent; the connection stays open | VERIFIED |
| Examples | `k01sU004` + CR + LF → unmatched (the LF breaks the exact match, and no `U` wildcard exists). Two key frames in one chunk → unmatched. Two `P201` frames in one chunk → prefix `k01sP` → the `Volume` stub → nothing. `k01s\005` with no CR → SDR picture mode 5, NAK. `k01s\` alone → picture mode **0**, NAK | VERIFIED |
| Case | `K01s…` (capital K) matches nothing | VERIFIED |

So `k01.wildcard` = **`prefix`** (VERIFIED). For `k01.out_of_range`, neither `nak` nor `clamp` describes the
rows the design models:
- `volume_set` is a stub;
- the `M@` picture rows have no handler;
- SDR picture mode passes any value through and replies NAK anyway;
- the laser "power light" passes any value through with an ACK;
- only `Number` NAKs a value ≥ 10.

Suggested new value: **`ignore`** (no reply, no change) for the modelled rows.

### R3.2 Reply order

| Kind | Order | Mark |
|---|---|---|
| Keys, volume steps, `Number` | starts the injection thread, then writes the ACK. The ACK may precede the key's effect | VERIFIED |
| `Power_Off` | ACK, then key 26 on its own thread | VERIFIED |
| Inputs | sends the source broadcast (asynchronous), then the ACK. The ACK precedes the switch | VERIFIED |
| SDR picture mode, sound mode | synchronous call into the picture/sound service, then NAK | VERIFIED |
| `Power_Light`, `System_Info` | action, then ACK | VERIFIED |
| Key 202 rows, stubs, rows without a handler | no reply | VERIFIED |

### R3.3 Connections

| Topic | Behaviour | Mark |
|---|---|---|
| Greeting | none | VERIFIED |
| Threads | one per connection; connections are kept | VERIFIED |
| Accept pace | after each accepted connection the accept loop **sleeps 100 ms**. A burst of new connections is accepted at about 10 per second; later ones wait in the backlog (Java default, 50, ASSUMED) | VERIFIED sleep |
| Idle timeout | none; no socket option is set in either app | VERIFIED |
| Peer closes | the connection thread returns **without closing** its socket | VERIFIED |
| Exceptions | the read loop catches only I/O errors. Handlers that can be reached do not throw: value parsing is guarded | VERIFIED |

### R3.4 Start-up, suspend, shutdown

| Topic | Behaviour | Mark |
|---|---|---|
| PJLink start | Its receiver has the highest priority and fires on locked-boot-completed and on every connectivity change. It starts the service. At creation the service starts the server **only if the PJLink switch is on**, with **no delay**. Both sockets (TCP and UDP 4352) bind every address, so they listen before the network is up | VERIFIED |
| 4660 start | Its receiver (priority 999) fires on locked-boot-completed, boot-completed and every connectivity change. Each time it re-arms Ethernet WOL, then starts the service, which starts the UDP 55954 listener, a UDP sender and TCP 4660, **with no delay** | VERIFIED |
| Order after boot | Both start in the same locked-boot-completed broadcast; PJLink's receiver runs first (higher priority). In practice within the same second | ASSUMED |
| Connectivity change | PJLink: no restart (`pjlink.restart_on_connectivity` = `noop`), notifications as in R2.4. 4660: WOL re-armed; the service is already running, so no new listener | VERIFIED |
| Suspend (standby) | Neither app registers for screen-off, sleep or shutdown, and neither closes anything. Their sockets stay open in a frozen process; what the network sees during suspend is the kernel's business (H7) | VERIFIED absence; the on-wire result UNKNOWN (H7) |
| Resume | No app code runs at resume itself. The same listeners continue (ASSUMED). PJLink sends `%2LKUP=` only if the network reports a change (H7, G7), and never `%2POWR=1` again in the same process life | VERIFIED code; the trigger UNKNOWN |
| Shutdown via PJLink `POWR 0` | reply, then full Android shutdown; no app-level close | VERIFIED |
| PJLink switched off in the menu | the listening socket is closed and the server stops | VERIFIED |
| Server start failure | If TCP 4352 cannot be bound when the server starts, the thread ends at once while the service still believes it runs, so it is not retried until the service is re-created | VERIFIED; rare |

---

## Values for `tests/fixtures/fake_projector.json`

Keyed by the design's switch names (§1.7, §1.8). "R" marks a value this re-read settles: the coordinator
may change the design's mark to FW and set `"source": "R1"`, `"R2"` or `"R3"`. "keep" means the design's
current default stands.

| Key | Value | Basis |
|---|---|---|
| `pjlink.sessions` | `one_line` (keep) | VERIFIED |
| `pjlink.session_idle_s` | `null` (keep) | VERIFIED: no timeout |
| `pjlink.errors` | `silent` (keep). Only RCNC `9` gets `ERR2`; INPT query `ERR3` | R2 |
| `pjlink.powr_query` | `always_1` (keep) | R2 |
| `pjlink.reply_class` | **new value `firmware`**: the table in R2.2 (POWR/INPT 1 if 1 else 2; AVMT/NAME/INF1/INF2/INFO/CLSS 1; SVER/IRES/RRES/RCNC 2; INST echo; SVOL none) | R2 |
| `pjlink.command_case` | `exact` (keep) | R2 |
| `pjlink.header` | **`loose`**, made precise: text before the first `%` dropped; class and separator unchecked; no `%` at all → close | R2 |
| `pjlink.undescribed_param` | `close`, with these exceptions modelled per command: POWR (last character decides), INPT (valid-pattern unknown pair → `OK` + HDMI1), SVOL (anything but `1` = down, no reply), NAME/INF*/CLSS/SVER/IRES/RRES/INST (parameter ignored, answer) | R2 |
| `pjlink.avmt_initial` | **`11`** on a fresh database. Afterwards the last code set over PJLink, kept across reboots | R2 |
| `pjlink.close_on_eof` | `false` (keep) | VERIFIED |
| `pjlink.seed_case` | `lower` (keep, now verified) | R2 |
| `pjlink.auth_timeout_s` | **`null`**: the timer never runs while waiting for a line | R2 |
| `pjlink.ires_unavailable` | UNKNOWN text (TV banner's video info, not `ERR3`). Keep a placeholder until H19 | R2 + H19 |
| `pjlink.restart_on_connectivity` | `noop` (keep, now verified) | R3 |
| new: `pjlink.rcnc_terminator` | `"\r\r"` | R2 |
| new: `pjlink.svol_reply` | `none` | R2 |
| new: `pjlink.malformed_with_password` | the value server_dies: a fault the fake should model, never something the driver may send | R2 |
| `input.from_android` | UNKNOWN (keep `switches`) | H15 |
| `udp.srch_reply_to` | **`4352`** | R2 |
| `udp.srch_delay_ms` | `0` (keep, now verified) | R2 |
| `udp.mac_case` | **`upper`** | R2 |
| new: `udp.ackn_terminator` | `""` (none) | R2 |
| `udp.notify_from` | `ephemeral` (keep, now verified) | R2 |
| `notify.at_resume` | split. **`notify.lkup_each_network_up` = true**; **`notify.powr_once_per_process` = true**, so at a resume within the same process only `%2LKUP=` is sent | R2 |
| `notify.inpt_on_return`, `notify.inpt_same_source` | the PJLink side forwards every broadcast; whether the TV app sends one is UNKNOWN (keep the defaults) | G7 |
| new: `notify.inpt_needs_boot_after_enable` | `true` | R2 |
| `k01.enabled` | `true` (keep) | VERIFIED |
| `k01.wildcard` | **`prefix`** | R3 |
| `k01.out_of_range` | **new value `ignore`** for `volume_set` and the `M@` rows (no reply, no change) | R3 |
| `k01.query_ack` | moot: no query is reachable. If one were, `none` (power writes `Now ON` + LF with no ACK) | R1 |
| `k01.key202` | `none`, **and no reply** | R1 (G5 confirms) |
| `k01.idle_timeout_s` | `null` (keep, now verified) | R3 |
| new: `k01.accept_pause_ms` | `100` | R3 |
| new: `k01.ack_before_effect` | `true` for keys, volume steps, inputs and `Power_Off` | R3 |
| `k01_queries.power.frame` … `temperature.frame` | **`null`, `"source": "R1"`**: no frame exists in build 20250506 | R1 |
| `k01_queries.power.reply` | `"Now ON\n"` (code fact; unreachable) | R1 |
| `k01_queries.<others>.reply` | `null` (empty handlers or missing templates) | R1 |
| `volume.max` | **100** | R1 (`ro.config.media_vol_steps`) |
| `volume.step` | 1 (per key or SVOL) | R1 (ASSUMED one index; G9 confirms) |
| `identity.sver` | `V1.00.1A.20250506.<dlp>.<mcu>`; the last two UNKNOWN until C3 | R2 |
| `identity.mac` | the placeholder, rendered **upper case** in ACKN and LKUP | R2 |
| `k01_table` rows | as in R1.2: `key202_*` no ACK; `volume_set` stub; `mute_on`/`mute_off` stubs; `picture_mode` exact `M@0x` with no handler; `sdr_mode` NAK after acting; `hdr_mode` NAK with no action. Never-send rows by name only | R1 |

## Still unknown, and the check that settles each

| Item | Check (design id) |
|---|---|
| Whether key 202 does anything at all | G5 |
| What the laser "power light" value means and its range | a go-ahead check (for example `k01s_` with the current level read from the menu first), not in the design yet |
| IRES text without a signal | H19 |
| Whether a resume produces a network change (and with it `%2LKUP=`) | H7, G7 |
| Whether the TV app broadcasts an input change on re-selecting the same source, or on returning to the front | G7, H15 |
| The DLP and MCU fields of SVER | C3 |
| What the ports show during suspend (silent, refused) | H7 |
| Whether the remote's power key and 4660 `Power_Off` reach the same standby | H7 |
