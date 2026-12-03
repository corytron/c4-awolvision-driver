# Research 03: PJLink and Wake-on-LAN, a wire-protocol reference

Research for the AWOL Vision LTV-3500 Pro Control4 driver. Written 2026-12-02 by a read-only research agent. This
document covers the PJLink protocol (Class 1 and Class 2) and Wake-on-LAN as standards that the driver's PJLink
client module is built against. It does not cover AWOL's own command set beyond PJLink, the Android platform, the
Control4 proxy side or the probe of the real unit: sibling documents in this folder cover those.

Everything here is written in our own words. No passage of the JBMIA documents is reproduced. Command names,
numeric codes and message formats are quoted because they are the protocol. The worked authentication examples
in section 3.3 were recomputed independently (Python `hashlib`) and match the specification.

**Marks used for every claim**

| Mark | Meaning |
| --- | --- |
| **VERIFIED** | Read in the specification, a vendor manual, the DriverWorks SDK docs or the source code of an implementation, or computed here. |
| **REPORTED** | Seen in an issue, forum post, commit message or code comment written by someone who tested a device. Not reproduced by us. |
| **ASSUMED** | Our inference or engineering judgment. Must be confirmed, mostly by the LAN probe of the real unit (its sibling document in this folder). |

Source tags like [S2] refer to the list in section 14.

---

## 0. Summary

1. **PJLink is a line protocol over TCP 4352.** The projector greets every new connection with `PJLINK 0` (no
   password) or `PJLINK 1 <8 hex>` (password). Commands are `%<class><CMD> <param>` + CR, replies
   `%<class><CMD>=<value>` + CR, at most 136 bytes a line, one command in flight at a time, reply within about
   2 s, and the projector hangs up after 30 s of silence. **VERIFIED** [S1][S2]
2. **Authentication changed in 2024.** Up to spec 2.0x the first command carries `md5(random8 + password)` as 32
   hex characters. Spec 2.10 (2024) adds a SHA256 handshake (`PJLINK 2` inquiry, 16-byte nonces, XOR, SHA256)
   with an explicit fallback to MD5. An MD5-only client still works with every projector; a SHA256 client must
   be ready for seven different reactions from MD5-only projectors, including silence and a 30 s lock-up.
   **VERIFIED** [S2][S3]
3. **AWOL's PJLink is known to deviate.** On an AWOL LTV (non-Pro, PJLink force-enabled) the projector closes the
   TCP connection after the first command it executes, so stock PJLink clients fail; AWOL support said PJLink
   is only supported on the "-Pro" models **REPORTED** [S31]. A 2025 fork of a Python library switched to "one
   connection per command due to AWOL projector implementation" **REPORTED** [S23]. A 2026 Home Assistant
   integration for AWOL's newer Aetherion line describes AWOL's IP control as "PJLink with AWOL extensions"
   (class `%3` commands), with the control port closed in standby, Wake-on-LAN working only on the **Wi-Fi** MAC,
   `%2ACKN` carrying a model name instead of a MAC, `INPT 30` for the Google TV home screen, and a unicast
   `%2SRCH` registering the sender as the notification target **REPORTED** [S29]. Which of these hold on the
   LTV-3500 Pro is the probe's job.
4. **The "remote IP" field is most likely the Class 2 status-notification destination.** The spec has the
   projector send UDP notifications (`%2LKUP`, `%2ERST`, `%2POWR`, `%2INPT`) to "an address registered in
   advance" and leaves the registration method to the vendor; JBMIA's own projector emulator and Epson both
   expose a "Notification IP address" field **VERIFIED** [S2][S4][S40]. An allow-list (as Sony does for PJ Talk
   [S42]) is the main alternative. Section 7.3 gives a wire test that tells them apart.
5. **PJLink cannot do** picture modes, absolute volume or a volume query, navigation keys, app launch, laser
   level, eARC/audio routing or any setting. Those need AWOL's extensions, IR or CEC (section 8).
6. **Wake-on-LAN** is a 102-byte payload (6 x `FF` + 16 x MAC), usually UDP to port 9 (or 7) at the broadcast
   address. Send broadcast, repeat it, and expect that only some standby modes keep a NIC listening; on AWOL's
   Aetherion only the Wi-Fi interface wakes, and only for a few hours **VERIFIED** (format) [S50][S51] /
   **REPORTED** (AWOL) [S29]. The right power-on sequence is WOL burst, poll TCP 4352 until it answers, then
   `POWR ?` / `POWR 1` / poll until `1` (section 11.6).
7. **Test tooling:** JBMIA's TEST4CNT (a projector emulator) is Windows-only and may not be redistributed. Open
   emulators exist (Go, C++, Python mocks) but none models AWOL's quirks. Recommendation: our own small Python
   fake projector with quirk switches, plus recorded transcripts for busted specs (section 12).

**Confidence:** high for the protocol (two current JBMIA specs and the application guideline read in full);
medium for AWOL behaviour (three independent community sources, but two different product lines and none on
the LTV-3500 Pro itself).

---

## 1. The documents

| Document | Version, date | What it is | Tag |
| --- | --- | --- | --- |
| PJLink Specifications (Class 1) | 1.04, 2013-12-10 | Class 1 commands, MD5 auth, TCP session | [S1] |
| PJLink Specifications (Class 2) | 2.10, cover 2024-02-29, change log 2024-03-22 | Superset: Class 1 + Class 2 commands, UDP search and notification, SHA256 auth | [S2] |
| PJLink Class2 Application Guideline | 2.10, 2024-03-22 | JBMIA's advice to controller writers; authentication compatibility matrix | [S3] |
| PJLinkTEST4CNT operating instructions | 2.1.0, 2024-08-20 | JBMIA's projector emulator (tests a controller) | [S4] |
| PJLinkTEST4PJ operating instructions | 2.1.0, 2024-08-20 | JBMIA's controller (tests a projector) | [S5] |
| PJLink Test Software License Agreement | 1.00, 2024-05-22 | Terms for the two tools | [S6] |
| Guidelines for Input Terminals | 2.00 | Which physical inputs map to which input class | [S8] |
| PJLink TestSheet manual | 2.00, 2024-09-13 | Conformance test procedure | [S9] |
| Operational Rules, Procedures, Trademark rules, licence agreements | various | Licensing (section 2) | [S10]-[S14] |

The Class 2 specification is a superset: it restates every Class 1 command and is the document to build against.
Change history of the Class 2 spec: 2.00 (2016-07), 2.01 (2016-09, "lamp totalization time" renamed "lamp usage
time"), 2.02 (2017-01, INNM detail), 2.10 (2024-03, "enhanced authentication security"). **VERIFIED** [S2] §7.
Projectors built before 2024 implement 2.0x or 1.0x and therefore MD5 only. **ASSUMED** (follows from the dates).

---

## 2. Licensing, trademark and what we may do

* **Trademark.** "PJLink" and its logo belong to JBMIA. JBMIA's licence documents say registration was applied
  for in Japan, the US, Canada, the UK and Germany. **VERIFIED** [S13] art. 1(2), [S12] §3.
* **Who may use the mark.** Only parties that signed the PJLink Trademark and Logo Licensing Agreement may mark
  products, manuals and packaging with the trademark or logo, and only in the prescribed forms (sizes, colours,
  (R)/(TM) marking, a notice sentence in manuals). For controllers and control software the agreement is
  royalty-free; for projectors there is a one-time registration fee. **VERIFIED** [S10] §7, [S12] §5-8, [S13] art. 2.
* **Shipping a "PJLink-compliant" product** (the rules list "controllers and control software" as applicable
  products) requires: testing with JBMIA's conformity tool, signing the licence, registering each model, and
  stating in the manual the conformance, the class, the implemented (or missing) commands and the spec version.
  **VERIFIED** [S10] §3, §7, [S11].
* **The specification text** is JBMIA's copyright; modifying it is prohibited, and redistributing it to many
  people needs written permission. **VERIFIED** [S10] §5(2). So: never commit the PDFs; link to
  `https://pjlink.jbmia.or.jp/english/`; describe the protocol in our own words (this file).
* **Patents.** JBMIA's IPR policy commits subcommittee members to license essential patents on reasonable terms,
  including royalty-free, under the ISO policy. **VERIFIED** [S14]. We know of no patent that bears on a client.
  **ASSUMED**.
* **The spec forbids adding commands or parameters or using them for other purposes.** **VERIFIED** [S2] §6
  "Prohibitions", [S1] §6. AWOL's `%3` command class (section 9.1) is therefore a vendor protocol riding on the
  PJLink framing, not PJLink. Keep it in a separate module and never describe it as PJLink.
* **JBMIA test software** may not be redistributed in whole or part, may be used only to verify PJLink
  conformance, and should be run "in an independent network" with only the devices needed for the test.
  **VERIFIED** [S6] art. 3, 5. It cannot go into the repository or CI.

**Recommendation for a public, non-commercial driver (ASSUMED, not legal advice):** do not claim "PJLink
compliant" or "certified", do not show the logo, use the word only descriptively ("controls the projector over
its PJLink network interface") with a line in NOTICE and the driver documentation that PJLink is a trademark of
JBMIA and the project is not affiliated with JBMIA or AWOL. If the project ever wants a conformance claim, the
no-charge controller licence and per-model registration are the route. This is a decision for the owner: file it
as a `question` issue.

---

## 3. Transport and session

### 3.1 TCP control channel

* The projector is the TCP server on **port 4352** ("pjlink"); the controller is the client and decides when a
  session starts and ends. One TCP session per projector, identified by IP address. **VERIFIED** [S1] §3, [S2] §3.1.
* PJLink is network-only (no serial, no USB). **VERIFIED** [S2] §6.
* IPv6: when a device has several IPv6 addresses the spec points at RFC 3484 address selection. **VERIFIED** [S2] §6.
  IPv4 only is fine for this driver. **ASSUMED**.

### 3.2 Greeting

Right after the connection is accepted the projector sends one line, within 2 s (figures of [S1] and [S2]):

| Greeting | Meaning |
| --- | --- |
| `PJLINK 0` CR | Security off. Send commands as they are. **VERIFIED** [S1] §5.2, [S2] §5.2 |
| `PJLINK 1 498e4a67` CR | Security on. The 8 characters are a 4-byte random number in hex, new on every connection. **VERIFIED** [S1] §5.1 |
| `PJLINK ERRA` CR | Not a defined greeting. One AWOL client treats it as "projector rejected the session" **REPORTED** [S29] `protocol.py`. Possibly how an access list shows itself (section 7.3). **ASSUMED** |

The controller must receive and check the greeting before sending anything. If it sends nothing within 30 s
of the greeting, the projector closes the connection. **VERIFIED** [S1] §5.1 step 4, [S2] §5.1 step 6.

Real devices send the greeting in lower case (`pjlink 0`) **REPORTED** [S25] issue #59 (Acer PL6510), and
pypjlink2 had to relax its upper-case check for Optoma **VERIFIED** (code diff) [S24]. Parse it case-insensitively.

### 3.3 Authentication

#### 3.3.1 MD5 (Class 1, Class 2 up to 2.0x, and the 2.10 fallback)

* Digest = lower-case hex of `MD5(random8 + password)`, where `random8` is the 8 characters exactly as received
  and the password is appended with nothing in between. **VERIFIED** [S1] §5.1 (1-3).
* The 32 digest characters are sent **in front of the first command on the same line**: there is no separate
  login message. The projector checks the first 32 bytes, then executes the rest as a command. **VERIFIED** [S1] §5.1.
* Wrong digest: the projector answers `PJLINK ERRA` CR instead of the command's reply, ignores the command, and
  waits for the controller to hang up (it hangs up itself 30 s later). **VERIFIED** [S1] §5.1 step 5.
* Password: up to 32 ASCII alphanumeric characters. **VERIFIED** [S1] §5.1 table. Vendors allow more (Epson
  allows `@`). **VERIFIED** [S40]. Send the configured password bytes as they are.
* Test vector (from the spec, recomputed here): password `JBMIAProjectorLink`, random `498e4a67` gives
  `5d8409bc1c3fa39749434aa3a5c38682`, so the first line is
  `5d8409bc1c3fa39749434aa3a5c38682%1POWR 1` CR. **VERIFIED** (computed).
* **Spec typo trap:** one sentence of the Class 1 spec shows the concatenated string with a space between the
  random number and the password. With the space the digest is `41ed21a5...`, which is wrong; several
  implementations were broken by this. **VERIFIED** (computed) / **REPORTED** [S25] issue #4.

#### 3.3.2 SHA256 (spec 2.10)

Sequence when the greeting is `PJLINK 1 <random8>` **VERIFIED** [S2] §5.1, figures 1-2:

1. Controller sends `PJLINK 2` CR (the security-level inquiry).
2. A 2.10 projector answers `PJLINK 2 <random32>` CR: a 16-byte random number in 32 hex characters.
3. Controller makes its own 16-byte random number C, computes X = P xor C (bytewise, on the binary values),
   takes `SHA256(lowercase_hex(X) + password)` as 64 lower-case hex characters, and sends
   `<hex(C), 32 chars><digest, 64 chars>%1POWR ?` CR (first command on the same line, as with MD5).
4. Match: the projector executes the command and keeps the session. No match: it sends `PJLINK ERRA` CR **after
   2 s**, waits for the controller to hang up, and hangs up itself 30 s later.

Test vector (spec values, recomputed here): password `JBMIAProjectorLink`, P = `3db25e10f69c47a85adb24cf361897e0`,
C = `c14b279e603d8a5f17e849ba360f2dc5`, X = `fcf9798e96a1cdf74d336d750017ba25`,
digest = `70ab129eac6924d4c129c9c4fcf45be42e1e776325a66db67e5b6eee50f2a692`. The hash input is the **lower-case
hex text** of X followed by the password (upper-case hex or raw bytes give different digests). **VERIFIED** (computed).

**Fallback.** A projector that does not answer step 2 as specified (an error, a wrong reply, silence, or a
hang-up) does not support SHA256; the controller then ends the session and reconnects using the old MD5
procedure. **VERIFIED** [S2] §5.1 step 5. The guideline lists seven observed reactions of MD5-only projectors to
`PJLINK 2`: (1) `PJLINK ERR1`, (2) `PJLINK ERR2`, (3) `PJLINK ERRA`, (4) echoing `PJLINK 2`, (5) immediate
disconnect, (6) disconnect after the 30 s timeout, (7) no response at all. **VERIFIED** [S3] §6. So `ERRA` in
answer to the inquiry is **not** a wrong password. JBMIA's projector emulator can simulate behaviours 1-5.
**VERIFIED** [S4] §3.3.

A projector that supports SHA256 still accepts an MD5 controller: the guideline's matrix shows an MD5 controller
sending its digest straight after `PJLINK 1 <random8>` to an "MD5/SHA256" projector. **VERIFIED** [S3] §6.

#### 3.3.3 Per-session versus per-command digest

* Authentication happens once per TCP connection. Later commands on the same connection may omit the digest;
  repeating it is also allowed. **VERIFIED** [S1] §5.3, [S2] §5.3. For SHA256 the guideline shows the nonce and
  hash as optional on later commands. **VERIFIED** [S3] §6.
* A new connection always means a new random number and a new digest. **VERIFIED** [S1] §5.1.
* Several controllers on one projector reset each other's sessions, which can look like the projector dropping
  offline. **REPORTED** [S25] HELP.md.

#### 3.3.4 Security assessment (ASSUMED)

MD5 with a 32-bit projector nonce, sent in clear text on the LAN, protects against casual misuse only. Treat the
password as a convenience, keep it out of logs (redact the 32/96-character prefix), and store it like any other
driver secret. SHA256 mode adds a controller nonce but is downgradeable by anyone who can tamper with traffic.

### 3.4 Framing

Command line **VERIFIED** [S2] §2.1, §2.5:

| Field | Size | Value |
| --- | --- | --- |
| Header | 1 | `%` (0x25), always |
| Class | 1 | `1` or `2` (ASCII digit) |
| Command | 4 | e.g. `POWR`; case-insensitive |
| Separator | 1 | space (0x20) |
| Parameter | 0-128 | `?` for a query, else the setting |
| Terminator | 1 | CR (0x0D) |

Reply line: same header and class as the command, the 4-letter command, `=` (0x3D) instead of the space, a
parameter of up to 128 bytes, CR. **VERIFIED** [S2] §2.2.

* Maximum line: 2 + 4 + 1 + 128 + 1 = **136 bytes**. With an MD5 prefix the first command line is up to 168
  bytes; with a SHA256 prefix up to 232 bytes. **VERIFIED** (arithmetic from [S2] §2.1, §5.1).
* Query = parameter `?`, with the one exception `INNM ?<code>` (no space between `?` and the code).
  **VERIFIED** [S2] §4.17.
* Everything is ASCII except NAME and INNM (UTF-8). **VERIFIED** [S2] §2.1, §4.10, §4.17.
* The projector does **not reply at all** to a line that breaks the format, so the client needs a reply
  timeout. **VERIFIED** [S2] §6 "Response method".
* Search (`%2SRCH`) has neither separator nor parameter. **VERIFIED** [S2] §3.2.2.

Tolerant parsing that real devices require (each **REPORTED** unless noted):

| Deviation | Seen on | Source |
| --- | --- | --- |
| Lower-case replies (`%1powr=1`) | Optoma UHD50, Acer PL6510 | [S27] #6725, [S25] #59 |
| Leading NUL bytes before a reply (ten `0x00` before `%1powr=1`) | Optoma UHD50 | [S27] #6725; stripping code **VERIFIED** in [S27] `PJLinkDevice.java`, [S25] `pjlink.js` |
| Empty lines between replies | openHAB skips them | **VERIFIED** [S27] `PJLinkDevice.java` |
| LF or CRLF instead of CR | handled by [S20], [S29] | **VERIFIED** (code) |
| Unsolicited line on an idle connection (`%1powr=0` shortly after a power-on command) | unnamed | [S20] `client.py` docstring |
| Reply to the wrong command (`%1POWR=0` in answer to `%1AVMT ?`) | NEC, 2013 firmware | [S30] HA #26719 |

### 3.5 Timing rules

| Rule | Value | Status, source |
| --- | --- | --- |
| Greeting after accept | 2 s or less | **VERIFIED** [S1][S2] figures |
| Reply after a command | within 2 s, "see the projector's spec" | **VERIFIED** [S2] §6 |
| Idle disconnect by the projector | 30 s after the greeting or after its last reply | **VERIFIED** [S1] §5.4, [S2] §5.4, §6 |
| Time to send the digest after the greeting | 30 s | **VERIFIED** [S2] §5.1 |
| Wrong SHA256 digest | `ERRA` sent 2 s after the command, close 30 s later | **VERIFIED** [S2] §5.1 step 7 |
| One command at a time | next command only after the previous reply; otherwise replies and execution are not guaranteed | **VERIFIED** [S1] §5.3, [S2] §5.3 |
| "Not guaranteed" windows | about 10 s after power-on starts; while the signal switches (input change or source change); between receiving a command and replying; between end of cooling and standby | **VERIFIED** [S2] §6 "Receiving time" |
| Real-world reply times | often over 2 s; pypjlink2 raised its socket timeout from 2 s to 10 s because "most projectors" were slower | **REPORTED** [S24] PR #9 |
| BenQ after power-on | ignores all commands for 90 s; also during shutdown | **REPORTED** [S43] |
| AWOL Aetherion | control port opens 1-2 min after a cold boot; from network standby, Wi-Fi answers about 2 s after WOL, fully on about 10 s later | **REPORTED** [S29] `const.py`, README |
| Search | controller listens 30 s; each projector answers after a random 0-10 s delay | **VERIFIED** [S2] §3.2.1 |

### 3.6 Session lifecycle and concurrency

* The spec says the **controller must close the TCP connection as soon as it has finished** its commands, and
  that a projector keeps a verified session open for further commands within 30 s. **VERIFIED** [S2] §5.1 step 7,
  §5.3, §5.4. So both "one connection per command (or burst)" and "keep a session alive" are legal client styles;
  the former is what §5.4 literally asks for.
* Simultaneous connections: "two or more" in Class 1, "one or more" in 2.10; the guideline warns that some
  devices accept only one TCP connection at a time and asks controllers to disconnect promptly. **VERIFIED**
  [S1] fig. 1, [S2] fig. 1, [S3] §1-1 no. 1.
* Commands from several controllers: the last one received wins; simultaneous commands are not guaranteed.
  **VERIFIED** [S2] §6.
* A projector that **closes after every command** (AWOL LTV, section 9.1) is outside the spec but interoperates
  with a client that opens a fresh connection per command. **REPORTED** [S31][S23].

---

## 4. Reply codes

| Code | Name in spec | Meaning and client action | Status |
| --- | --- | --- | --- |
| `OK` | successful execution | Set command accepted. `POWR 1` when already on and `POWR 0` when already off also answer `OK`. | **VERIFIED** [S2] §2.3, §4.1 |
| `ERR1` | undefined command | Command not supported. Reused per command for "no lamp" (LAMP, also ERR1 for displays without lamp), "no filter" (FILT), "no speaker" (SVOL), "no microphone" (MVOL), "freeze not supported" (FREZ). A Class 2 command to a Class 1 device answers ERR1. | **VERIFIED** [S2] §2.3, §4.8, §4.20, §4.23-4.25; [S3] §1-1 no. 9 |
| `ERR2` | out of parameter | Bad parameter: nonexistent input (INPT), separate audio/video mute on a device without it (AVMT), unknown input code (INNM). | **VERIFIED** [S2] §4.3, §4.5, §4.17 |
| `ERR3` | unavailable time | Not possible right now: standby, warming, cooling, input switching, lamp igniting. Also used for queries a projector cannot answer in standby. Retry later with backoff. | **VERIFIED** [S2] §2.4, §4.x |
| `ERR4` | projector/display failure | The device cannot continue to operate properly. Query `ERST ?` for detail; surface as a fault. | **VERIFIED** [S2] §2.3 |
| `PJLINK ERRA` | authorization error | Not prefixed with `%`. In reply to a command: wrong or missing digest. In reply to the `PJLINK 2` inquiry: the projector is MD5-only (behaviour 3). | **VERIFIED** [S1] §5.1 (1-4), [S2] (1-8), [S3] §6 |

Get commands answer only ERR1, ERR3 or ERR4 as errors in Class 1 (ERR2 appears for INNM in Class 2).
**VERIFIED** [S1] §2.4, [S2] §2.4.

Defensive interpretations seen in implementations:

* `OK` in answer to a status query: some projectors do it while not ready; treat as ERR3 (not for free-text
  queries such as NAME, where `OK` could be a real value). **REPORTED** [S20] `commands/_sender.py`.
* `ERRA` from a projector with no password, after a command sent before the previous reply: Hitachi CP-WX8265
  then closed the connection. **REPORTED** [S25] #18. Never pipeline.
* `ERRA` on a session that had authenticated earlier: Companion assumes the projector "reset its own digest" and
  reconnects after 1 s instead of declaring the password wrong. **VERIFIED** (code) [S25] `pjlink.js`.
* `ERR1` to a `%2` command: Companion downgrades to Class 1. **VERIFIED** (code) [S25].
* `ERR3` while the power state is not "on": ignore (expected). **VERIFIED** (code) [S25]; [S21] treats ERR3 on
  `POWR ?` as "off but available".

---

## 5. Power states and state-legal commands

`POWR ?` returns **VERIFIED** [S1] §4.2, [S2] §4.2:

| Value | State | Notes |
| --- | --- | --- |
| `0` | power off (standby) | |
| `1` | power on (lamp on) | |
| `2` | cooling | transition from on to off |
| `3` | warming up | transition from off to on |

Normal cycle: off, warming, on, cooling, off. **VERIFIED** [S1] §4.2 note. Laser and Android projectors may skip
2 or 3 or show them only briefly. **ASSUMED** (the Aetherion integration handles 2 only "defensively" because
AWOL's own command list does not mention it, **REPORTED** [S29] `protocol.py`).

What the spec and the guideline say about each command per state, and what real devices do:

| Command | 0 standby | 3 warming | 1 on | 2 cooling | Basis |
| --- | --- | --- | --- | --- | --- |
| `POWR ?` | yes | yes | yes | yes | **VERIFIED** [S3] §4-7 (works during power off); ERR3 possible on some models **VERIFIED** [S2] §2.4 |
| `POWR 1` | yes (send only when `POWR ?` = 0) | `OK` (no-op) or ERR3 | `OK` (no-op) | ERR3 typical | **VERIFIED** [S2] §4.1, [S3] §4-3; ERR3 during cooling **ASSUMED** |
| `POWR 0` | `OK` (no-op) | ERR3 typical | yes (send only when `POWR ?` = 1) | `OK` or ERR3 | **VERIFIED** [S3] §4-4; transitions **ASSUMED** |
| `INPT <code>` | ERR3 | ERR3 | yes, but may fail under AV mute or freeze: check `AVMT ?` = 30 first; retry ERR3 with growing gaps | ERR3 | **VERIFIED** [S1] §4.3 ("standby, etc."), [S3] §4-2 |
| `INPT ?` | ERR3 | ERR3 likely | yes (ERR3 while switching) | ERR3 likely | **VERIFIED** [S1] §4.4, [S3] §4-6 |
| `AVMT <x>`, `AVMT ?` | ERR3 | ERR3 likely | yes | ERR3 likely | **VERIFIED** [S1] §4.5-4.6, [S3] §4-5 |
| `ERST ?` | yes | ERR3 possible ("lamp ignition underway") | yes | yes | **VERIFIED** [S2] §4.7 |
| `LAMP ?` | yes (hours) or ERR1 (no lamp) | yes | yes | yes | **VERIFIED** [S2] §4.8; state behaviour **ASSUMED** |
| `INST ?` | ERR3 allowed in standby | ? | yes | ? | **VERIFIED** [S1] §4.9 ("such as being on standby") |
| `NAME ?`, `INF1 ?`, `INF2 ?`, `INFO ?`, `CLSS ?`, `SNUM ?`, `SVER ?` | normally yes | yes | yes | yes | **VERIFIED** [S3] §4-7 (queries "working during power off"); per-model **ASSUMED** |
| `SVOL`, `MVOL`, `FREZ`, `IRES ?`, `INNM ?` | ERR3 | ERR3 likely | yes | ERR3 likely | **ASSUMED** (Aetherion fake answers ERR3 for everything except POWR, NAME, INF1/2, INFO, CLSS and a vendor LED query in standby, **REPORTED** [S29] `tests/fake_projector.py`) |

Two cross-cutting rules: AV mute and freeze can be cancelled by the projector itself when the input signal or
resolution changes, so their state must be re-read after input changes. **VERIFIED** [S3] §1-2 no. 4, §2.
"Projectors or displays may not be controllable for some minutes after turning on or off" is a characteristic the
guideline tells controller writers to design for. **VERIFIED** [S3] §1-2 no. 6.

---

## 6. Command reference

### 6.1 Which class header to use

* Class 1 commands are sent with `%1`, Class 2 commands with `%2`. The guideline gives `%1POWR` and `%2SNUM` as
  correct and `%2POWR`, `%1SNUM` as wrong. **VERIFIED** [S3] §1-1 no. 10.
* INPT and INST exist in both classes: with `%1` they use Class 1 numbering (11-59), with `%2` Class 2 numbering
  (11-6Z). The reply always uses the class of the command. **VERIFIED** [S2] §4.3-4.4, §4.9, [S3] §1-1 no. 10.
* The guideline's own example shows a Class 2 device answering `%1INPT ?` with `%1INPT=30` while `%2INPT ?`
  answers `%2INPT=3Z`. **VERIFIED** [S3] §1-1 no. 10. Our reading: when the active input has a letter index that
  Class 1 cannot express, the Class 1 reply carries `0` as the index. **ASSUMED**. This matters for AWOL, which
  is reported to use `30` for its Google TV home screen (section 9.1): query both `%1INPT ?` and `%2INPT ?` on the
  real unit.
* Find the class with `%1CLSS ?` first. **VERIFIED** [S3] §1-1 no. 9.

### 6.2 Class 1 commands (all with `%1`)

| Command | Send | Reply (success) | Errors | Notes |
| --- | --- | --- | --- | --- |
| Power on/off | `POWR 1` / `POWR 0` | `OK` | ERR2, ERR3, ERR4 | Idempotent: `OK` if already in that state. **VERIFIED** [S2] §4.1 |
| Power query | `POWR ?` | `0` `1` `2` `3` (section 5) | ERR3, ERR4 | **VERIFIED** [S2] §4.2 |
| Input select | `INPT <class><index>`; class `1`-`5`, index `1`-`9` | `OK` | ERR2 (no such input), ERR3, ERR4 | **VERIFIED** [S1] §4.3 |
| Input query | `INPT ?` | `11`-`59` | ERR3 (switching, standby), ERR4 | **VERIFIED** [S1] §4.4 |
| AV mute | `AVMT 11` video on, `10` video off, `21` audio on, `20` audio off, `31` both on, `30` both off | `OK` | ERR2 (device lacks separate audio or video mute), ERR3, ERR4 | **VERIFIED** [S2] §4.5 |
| Mute query | `AVMT ?` | `11` video muted, `21` audio muted, `31` both (also used by devices without audio), `30` none | ERR3, ERR4 | Optoma answers `20` (treat as `30`) **VERIFIED** (code) [S24] PR #8. Treat `10` as `30` too **ASSUMED**. Epson says it does not support `AVMT 11` and `AVMT 21` separately **VERIFIED** [S41] |
| Error status | `ERST ?` | 6 digits: fan, lamp, temperature, cover open, filter, other; each `0` none (or no detection), `1` warning, `2` error | ERR3, ERR4 | **VERIFIED** [S2] §4.7 |
| Lamp | `LAMP ?` | `<hours> <on>` per lamp, space-separated, up to 8 lamps; hours 0-99999, `0` if not counted; on = `1`/`0` | ERR1 = no lamp, ERR3, ERR4 | Laser units answer ERR1 or other errors (section 9.2) **VERIFIED** [S2] §4.8 |
| Input list | `INST ?` | space-separated 2-char codes | ERR3, ERR4 | The spec says up to 50 entries but also a 95-byte maximum; accept up to 128 bytes. **VERIFIED** (inconsistency in [S2] §4.9) |
| Name | `NAME ?` | UTF-8, 0-64 characters (bytes 0x20-0xFF); empty allowed | ERR3, ERR4 | **VERIFIED** [S2] §4.10 |
| Manufacturer | `INF1 ?` | ASCII 0x20-0x7E, 0-32 chars | ERR3, ERR4 | **VERIFIED** [S2] §4.11 |
| Product | `INF2 ?` | same | ERR3, ERR4 | **VERIFIED** [S2] §4.12 |
| Other info | `INFO ?` | same, vendor-defined | ERR3, ERR4 | AWOL Aetherion returns the case colour **REPORTED** [S29] fake |
| Class | `CLSS ?` | `1` or `2` | ERR3, ERR4 | Optoma replies `Class 1`, BenQ `Version1`: take the first digit, default to 1 **VERIFIED** (code comment) [S28] |

### 6.3 Class 2 commands (with `%2`)

| Command | Send | Reply (success) | Errors | Notes |
| --- | --- | --- | --- | --- |
| Input select | `INPT <class><index>`; class `1`-`6`, index `1`-`9`, `A`-`Z` | `OK` | ERR2, ERR3, ERR4 | **VERIFIED** [S2] §4.3 |
| Input query | `INPT ?` | `11`-`6Z` | ERR3, ERR4 | **VERIFIED** [S2] §4.4 |
| Input list | `INST ?` | codes `11`-`6Z` | ERR3, ERR4 | **VERIFIED** [S2] §4.9 |
| Input name | `INNM ?<code>` (no space after `?`) | UTF-8, up to 128 bytes | ERR2 (code not in INST), ERR3, ERR4 | Example: `%2INNM ?31` gives `%2INNM=PC` style names. Some devices do not report names; ignore INNM errors. **VERIFIED** [S2] §4.17, (code) [S25] |
| Serial number | `SNUM ?` | ASCII, 0-32; empty = none | ERR3, ERR4 | **VERIFIED** [S2] §4.15 |
| Software version | `SVER ?` | ASCII, 0-32, free format; empty = none | ERR3, ERR4 | Aetherion example `V0000.01.00E.Q0909 26` **REPORTED** [S29] fake |
| Input resolution | `IRES ?` | `<h>x<v>`; `-` = no signal; `*` = unknown signal | ERR3, ERR4 | No digit limit. **VERIFIED** [S2] §4.18 |
| Recommended resolution | `RRES ?` | `<h>x<v>` | ERR3, ERR4 | **VERIFIED** [S2] §4.19 |
| Filter hours | `FILT ?` | 0-99999, `0` if not counted | ERR1 = no filter, ERR3, ERR4 | **VERIFIED** [S2] §4.20 |
| Lamp model | `RLMP ?` | model numbers, space-separated, up to 128; empty = none | ERR3, ERR4 | Epson lasers answer ERR1 **REPORTED** [S25] #55 |
| Filter model | `RFIL ?` | same | ERR3, ERR4 | **VERIFIED** [S2] §4.22 |
| Speaker volume | `SVOL 1` up one step, `SVOL 0` down one step | `OK` (also at max or min) | ERR1 = no speaker, ERR2, ERR3, ERR4 | Relative only; there is **no volume query**. **VERIFIED** [S2] §4.23 |
| Microphone volume | `MVOL 1` / `MVOL 0` | `OK` | ERR1 = no microphone, ERR2, ERR3, ERR4 | **VERIFIED** [S2] §4.24 |
| Freeze | `FREZ 1` freeze, `FREZ 0` release | `OK` | ERR1 = not supported, ERR2, ERR3, ERR4 | **VERIFIED** [S2] §4.25 |
| Freeze query | `FREZ ?` | `1` / `0` | ERR1, ERR3, ERR4 | **VERIFIED** [S2] §4.26 |
| Search, notifications | UDP, section 7 | | | |

The spec's own command list has no lens, shutter, picture or key commands. (aiopjlink's README mentions "lens
cover" for Class 2; that is not in the specification. **VERIFIED** by reading [S2].)

### 6.4 Input numbering

Input code = class digit + index character. **VERIFIED** [S2] §4.3, [S8]:

| Class | Name | Typical terminals (JBMIA guideline) |
| --- | --- | --- |
| `1` | RGB | analog RGB: D-sub, BNC x5, DVI-I analog, SCART |
| `2` | VIDEO | composite, component, S-video, D terminal |
| `3` | DIGITAL | DVI-D, HDMI, SDI, DisplayPort, wireless HDMI |
| `4` | STORAGE | USB type A, SD and other media |
| `5` | NETWORK | wired or wireless LAN, USB type B, Bluetooth |
| `6` | INTERNAL | internal source without a terminal (Class 2 only) |

Index: `1`-`9` in Class 1; `1`-`9`, then `A`-`Z` in Class 2 (35 inputs a class). `0` is not a valid index.
**VERIFIED** [S2] §4.3. Combination RGB/VIDEO and RGB/DIGITAL terminals count as RGB. **VERIFIED** [S8]. An absent
optional board or medium should make `INPT` answer ERR2 and drop out of `INST`. **VERIFIED** [S8] §2.

Implications for an Android projector (**ASSUMED**): HDMI should be `3x`; a composite AV input should be `2x`; the
Android launcher or apps would be `5x` or `6x` if mapped at all. AWOL's Aetherion is reported to use `30` (Google
TV home, an out-of-spec index), `31`-`33` HDMI 1-3, `34` DisplayPort and `35` AV (composite filed under DIGITAL)
**REPORTED** [S29] `protocol.py`. A strict parser (aiopjlink2 rejects index `0`, **VERIFIED** (code) [S20]
`commands/sources.py`) would fail on that. The driver must build its input list from `INST ?` (and INNM where
available), allow index `0`, and let the dealer map codes to Control4 inputs rather than trusting the class digit.
Class 1 projectors do not always follow the class assignments: a Hitachi LP-WU9750B had labels and codes that
did not match **REPORTED** [S25] #44.

---

## 7. Class 2 over UDP: search and status notification

### 7.1 Search

* Controller broadcasts `%2SRCH` CR (hex `25 32 53 52 43 48 0D`) to UDP **4352** at the subnet broadcast address
  (or `ff02::1` for IPv6), then collects replies for 30 s. **VERIFIED** [S2] §3.2.
* Each projector answers after a random 0-10 s delay with `%2ACKN=xx:xx:xx:xx:xx:xx` CR, the MAC address; the
  controller uses the MAC or the datagram's source IP. **VERIFIED** [S2] §3.2.1-3.2.2.
* No authentication for search or notifications. **VERIFIED** [S2] §6.
* UDP may be lost; a projector that has just started may not answer. **VERIFIED** [S2] §6. Class 1 devices do
  not answer at all. **VERIFIED** (Class 1 has no search).
* Ports: the spec's figure has the controller send from and wait on UDP 4352, and it does not say whether a
  projector answers the source port or 4352. aiopjlink2 therefore sends from and binds 4352 (one search at a
  time per host). **VERIFIED** [S2] fig. 1, (code and README) [S20].
* **AWOL deviation:** Aetherion firmware answers `%2ACKN=` with "[model name] [device name]" (for example
  `Aetherion MAX x Projector`), not a MAC. **REPORTED** [S29] `protocol.py` `parse_ackn`. So `%2ACKN` cannot be
  relied on to learn the MAC for WOL.

### 7.2 Status notifications

* The projector sends, unprompted, to UDP 4352 of "the IP address registered in advance" **VERIFIED** [S2] §3.3:

| Datagram | Sent when | Parameter |
| --- | --- | --- |
| `%2LKUP=<mac>` CR | PJLink communication becomes ready (power cable connected) | MAC `xx:xx:xx:xx:xx:xx` |
| `%2ERST=<6 digits>` CR | error status changes | as `ERST ?` |
| `%2POWR=<0/1>` CR | warm-up starts (or on, if no warm-up): `1`; cooling starts (or standby, if no cooling): `0` | only `0` and `1`: `1` covers on and warming, `0` covers off and cooling |
| `%2INPT=<code>` CR | an input switch has completed | `11`-`6Z` |

* At least one destination address must be supported; more, and per-event destinations, are left to the vendor.
  **How the destination is registered is not specified.** **VERIFIED** [S2] §6.
* Delivery is not guaranteed (UDP). **VERIFIED** [S2] §6. Nothing authenticates the sender. **VERIFIED**
  (follows from [S2] §6) — any host can forge one, so a notification should only trigger a TCP re-query.
  [S20] README makes the same recommendation. **VERIFIED** (doc).
* How vendors expose the destination: JBMIA's emulator has "Notification IP address" in its network dialog
  **VERIFIED** [S4] §3.1; Epson has "PJLink Notify" on/off and "Notified IP Address" (not 127.x or 224.0.0.0
  upwards) **VERIFIED** [S40]; AWOL Aetherion is reported to register the sender of a **unicast** `%2SRCH` as the
  notification target **REPORTED** [S29] `__init__.py` comment.
* The Aetherion integration applies `%2POWR`, `%2INPT` and `%2ERST` notifications and then re-polls; it parses
  `%2ERST` as a single integer, which suggests AWOL may send a vendor error code there rather than six digits.
  **REPORTED** [S29] `coordinator.py`; meaning **ASSUMED**.

### 7.3 The projector's "remote IP" setting: hypotheses and a wire test

The owner reports a PJLink "remote IP" field described as "where commands will come from". Possible meanings:

| # | Hypothesis | Prior | Why |
| --- | --- | --- | --- |
| H1 | Class 2 notification destination | **most likely** | The spec needs exactly one vendor-provided address field for §3.3 and nothing else in PJLink takes an address; JBMIA's own emulator and Epson put it in the PJLink settings. **VERIFIED** [S2][S4][S40] |
| H2 | Access list: TCP 4352 accepted only from that address | plausible | Vendors do this for their own protocols (Sony PJ Talk "Host Address": only that address may send commands; empty = anyone) **VERIFIED** [S42]; the owner's wording fits it |
| H3 | Both: the one address may control and receives notifications | plausible | One field, two uses; AWOL's simplified UI **ASSUMED** |
| H4 | Search-reply target or AWOL app pairing | less likely | AWOL's reported "SRCH registers the sender" behaviour **REPORTED** [S29] would make a field redundant |
| H5 | Unused or cosmetic | possible | **ASSUMED** |

Wire test for the probe agent (needs two hosts on the LAN, A and B; A can be the VM, B any second machine or a
second address; listeners on UDP 4352 on both; **ASSUMED** procedure):

1. Field empty (or default). From A and from B: open TCP 4352, record the greeting, send `%1POWR ?`. Baseline.
2. Field = A. Repeat step 1 from both. **B refused, reset, silent, closed right after accept, or greeted with
   `PJLINK ERRA` while A works** means H2 or H3. Both work means not an access list.
3. Field = A, both UDP listeners running. Change state with the IR remote: power on, power off, switch HDMI
   inputs, Google TV home; unplug and replug mains (expect `%2LKUP`). **Datagrams `%2POWR=` / `%2INPT=` /
   `%2LKUP=` / `%2ERST=` arriving at A only** means H1 or H3. Record the source port, destination port and
   exact payloads (does `%2LKUP` carry a MAC, and which one: Ethernet or Wi-Fi?).
4. Field = B; send a unicast `%2SRCH` from A. If A now receives notifications, AWOL registers search senders
   (H4 behaviour, overriding or adding to the field).
5. Field = an unused address. Confirm that neither A nor B gets notifications and whether either can still
   control (H2 lock-out risk: the driver must detect and explain it, see section 11.9).
6. Whether the field accepts several addresses, a subnet, or 0.0.0.0, and whether it survives a reboot.

### 7.4 Control4 pointers (for the Control4 proxy agent; SDK docs **VERIFIED**, fit **ASSUMED**)

* A UDP listener on 4352: `C4:CreateServer(port, delimiter, useUDP, identifier)`; `OnServerDataIn` gives the
  sender's address and port for UDP. `docs-driverworks-api/.../33_server_sockets/_2-CreateServer.md`,
  `_5-OnServerDataIn.md`. Only one listener per controller can hold UDP 4352, so two drivers (two projectors,
  or another PJLink driver) need a shared design or must tolerate the bind failing. **ASSUMED**.
* Search: `C4:SendBroadcast(payload, port, [sourcePort])` sends to the directed broadcast (falls back to
  255.255.255.255); the source-port parameter exists only from OS 4.0.0, which matters if projectors answer to
  port 4352. `.../32_serial_network_device/_18-SendBroadcast.md`. UDP sockets can also send from the destination
  port (`MIRROR_UDP_PORT`, dynamic connections only), `_25-NetPortOptions.md`. `ServerSend` gained an address
  parameter for UDP in 4.0.0, `33_server_sockets/_6-ServerSend.md`.
* Hashes: `C4:Hash(digest, data, options)` with `HEX` return encoding; check `C4:GetSupportedDigests()` for MD5
  and SHA256 at runtime. `6_encryption/_9-Hash.md`, `_8-GetSupportedDigests.md`. The SHA256 mode also needs 16
  unpredictable bytes and a bytewise XOR in Lua 5.1 (no bit operators): find a DriverWorks random-bytes source or
  stay MD5-only. **ASSUMED**.

---

## 8. What PJLink cannot do

| Home-theater need | PJLink | Must come from |
| --- | --- | --- |
| Picture mode, HDR mode, colour temperature, gamma, motion, aspect | none | AWOL extensions (Aetherion: `%3PICT`, `%3GAMA`, `%3CLTP`, `%3ASPR`, `%3MOTN`... **REPORTED** [S29]), IR discrete codes |
| Absolute volume, volume level query | only `SVOL` up/down steps; no query **VERIFIED** [S2] §4.23 | AWOL `%3VOLM` (Aetherion, 0-100 **REPORTED** [S29]); usually the AVR owns volume |
| Navigation (up, down, left, right, OK, back, home, menu, settings) | none | AWOL `%3RCNC <key>` (Aetherion **REPORTED** [S29]), IR, CEC |
| App launch (Netflix, YouTube...) | none | Android TV remote protocol (other research) |
| Google TV home as a "source" | only if the vendor maps it to an input code (AWOL: `30`, **REPORTED** [S29]) | INPT if mapped, else home key |
| Laser level, dynamic iris, eco mode | none | AWOL `%3LASL` (Aetherion, read-only while dynamic iris is on **REPORTED** [S29]), IR |
| Signal details (timing, HDR format, audio format) | only `IRES ?` resolution **VERIFIED** [S2] §4.18 | AWOL `%3SINF` (Aetherion **REPORTED** [S29]) |
| eARC / audio output routing, speaker on/off | none (AVMT 2x mutes audio) | AWOL menu commands if any, IR, CEC |
| Focus, keystone, lens, screen fit | none | AWOL `%3FCMN` opens manual focus (Aetherion **REPORTED** [S29]), IR |
| Network standby, WOL settings | none; network-off-in-standby must be disabled by hand **VERIFIED** [S3] §4-1 | projector menu (installer step) |
| Power-on from a closed port | impossible by definition | WOL (section 10), IR, CEC, smart plug |
| Push updates over TCP | none; only Class 2 UDP notifications | polling + section 7.2 |
| Video blank | `AVMT 11` (video mute) **VERIFIED** [S2] §4.5 | effect on a laser engine **ASSUMED** |

---

## 9. Real-world behaviour

### 9.1 What is known about AWOL's PJLink

| Finding | Product | Source | Status |
| --- | --- | --- | --- |
| PJLink TCP port not open and no menu option on the non-Pro LTV; AWOL support: PJLink only on the "-Pro" version | AWOL LTV (non-Pro), 2025-04 | [S31] | **REPORTED** |
| After force-enabling it, the projector **closes the TCP connection after the first command it executes**; stock PJLink software fails | AWOL LTV (non-Pro) | [S31] | **REPORTED** |
| A Python library fork opens a new connection, re-authenticates and sends exactly one command each time, "due to AWOL projector implementation"; default timeout 4 s | AWOL, model not named, 2025-06 | [S23] commit 2cca76d, README | **VERIFIED** (code) / **REPORTED** (reason) |
| Home Assistant's PJLink integration (pypjlink, several commands per connection) did not work with "AWOL3500" owners; a Node-RED PJLink node worked for power on/off with a password; the WOL integration turned it on | LTV-3500 owners, 2024-11 | [S30] HA #118934 comments | **REPORTED** |
| AWOL's IP control = PJLink Class 1 and 2 plus AWOL class `%3` commands, TCP/UDP 4352; needs "Network control" enabled; optional password; firmware 20260929 or newer | Aetherion Max/Pro/Plus, 2026-11 | [S29] README, `protocol.py` | **REPORTED** |
| Sessions are kept and dropped by the projector after about 30 s idle (client reconnects after 20 s); digest only on the first command | Aetherion | [S29] `protocol.py` | **REPORTED** |
| In standby the control port is closed (a few seconds into standby); "unreachable" normally means "off" | Aetherion | [S29] README, `coordinator.py` | **REPORTED** |
| With "network optimized standby", a magic packet to the **Wi-Fi MAC** brings Wi-Fi up in about 2 s with `POWR=0`; `%1POWR 1` to the Wi-Fi IP boots it; Ethernet answers about 7 s later; the Ethernet MAC does not wake it; after a longer sleep it enters deep standby with Wi-Fi off and nothing answers (worked after 8.5 h once, failed after about 2 h another time) | Aetherion Max | [S29] README, `coordinator.py`, `const.py` | **REPORTED** |
| Control port opens 1-2 min after a cold boot | Aetherion | [S29] `const.py` | **REPORTED** |
| `%2ACKN` carries model and device name, not a MAC | Aetherion fw Q1015 | [S29] `protocol.py` | **REPORTED** |
| Unicast `%2SRCH` registers the sender as notification target | Aetherion | [S29] `__init__.py` | **REPORTED** |
| `INST` = `30 31 32 33 34 35`; 30 Google TV home, 31-33 HDMI, 34 DP, 35 AV; `AVMT 21/20` used for mute; `CLSS` = 2 | Aetherion | [S29] `protocol.py`, fake | **REPORTED** |

How much of this carries over to the LTV-3500 Pro is open; the two lines differ in age and probably firmware.
**ASSUMED**. The probe must establish, at minimum: one-command-per-connection or not, standby port state per
standby mode and interface, WOL MAC and timing, `CLSS`, `INST`, `LAMP`, and the remote-IP semantics.

### 9.2 Quirks table (other brands)

| Behaviour | Seen on | Source | Status | Client defence |
| --- | --- | --- | --- | --- |
| Network (and port 4352) off in standby unless "network standby" / "communication on" is enabled | Digital Projection E-Vision 8500, Eiki EK-1000LU (`POWR` answered ERR2 in eco standby), BenQ (network standby setting), Epson ("Standby Mode: Communication On") | [S25] #107, #104; JBMIA lists disabling "network off at stand-by" as a preparation step [S3] §4-1 | **REPORTED** / **VERIFIED** (guideline) | Treat refused/timeout as "off or unreachable"; document the projector setting; WOL or IR for power-on |
| ERR3 for a while after power-on; power-on "hit or miss" with old client | Epson Pro 1500U | [S25] #41 | **REPORTED** | Retry ERR3 with backoff; don't send INPT until `POWR ?` = 1 plus settling |
| No commands for 90 s after power-on, none during shutdown | BenQ | [S43] | **REPORTED** | Long warm-up timeout; queue, don't fail |
| Some commands sometimes get no reply | NEC | [S25] #119 | **REPORTED** | Reply timeout; resend queries; never resend relative steps |
| A command sent before the previous reply → `ERRA` and disconnect (no password set) | Hitachi CP-WX8265 | [S25] #18 | **REPORTED** | Strict one-in-flight queue |
| Password rejected every other connection | Epson PowerLite 99W | [S25] #48 | **REPORTED** | One immediate reconnect-and-retry on ERRA before declaring a bad password |
| PJLink service wedges after a client reconnects; fixed by toggling PJLink authentication on the projector | Sony VPL-FHZ700L | [S25] #70 | **REPORTED** | Bounded backoff; surface "not answering" status |
| A client that drops the session at 30 s idle and reconnects on a 10 s timer loses commands sent in the gap | Sony, with the Companion module | [S25] #111 | **REPORTED** (client-side design flaw) | Close at 20-25 s idle ourselves; reconnect on demand when a command is queued, not on a timer |
| Lower-case replies, leading NULs | Optoma UHD50, Acer PL6510 | [S27] #6725, [S25] #59 | **REPORTED** | Case-insensitive, strip NUL and whitespace |
| `AVMT ?` → `20` | Optoma | [S24] PR #8 | **VERIFIED** (code) | Map `x0` to "off" |
| `CLSS ?` → `Class 1` / `Version1` | Optoma / BenQ | [S28] | **VERIFIED** (code comment) | Take the first digit |
| `OK` in reply to a query when not ready | unnamed | [S20] | **REPORTED** | Treat as ERR3 for value queries |
| Unsolicited status line on an idle session | unnamed | [S20] | **REPORTED** | Drain input before each command |
| Reply to a different command than asked | NEC (2013) | [S30] HA #26719 | **REPORTED** | Match class+command; skip non-matching lines (bounded) |
| Laser: `LAMP ?` → ERR1 ("no lamp") or another error; `RLMP ?` → ERR1 | Panasonic PT-RZ470U, Epson L1500U/L510U and others | [S25] #45, #55, #87 | **REPORTED** | Treat as "no lamp counter"; optionally hide lamp hours. Spec allows `0` hours when not counted **VERIFIED** [S2] §4.8 |
| Input codes do not match labels (Class 1) | Hitachi LP-WU9750B | [S25] #44 | **REPORTED** | Dealer-editable input map |
| Works only after sending `PJLINK 0` to the projector (non-standard) | Optoma ZU1050 | [S25] #16 | **REPORTED**, low confidence | None by default; note only |
| Most projectors answer slower than 2 s | many | [S24] PR #9 | **REPORTED** | 4-5 s reply timeout, longer around power changes |
| Some accept one TCP connection at a time | many | [S3] §1-1 no. 1 | **VERIFIED** | Short sessions; don't hold the port |
| MD5-only devices react to `PJLINK 2` in 7 ways (incl. silence, 30 s hang) | MD5-only devices | [S3] §6 | **VERIFIED** | Default to MD5; probe SHA256 once with a 2 s bound and remember the answer |
| PJLink supported (Class 1/2), works with JBMIA's tool | ViewSonic LS700HD/LS800HD | [S25] #49 | **REPORTED** | — |
| No IP control at all (users ask for it) | XGIMI | [S44] | **REPORTED** | — |
| No PJLink found; network goes offline in standby | Hisense TVs (incl. laser TVs, as far as searched), Formovie | web search, Hisense HA threads | **REPORTED** (absence of evidence) | — |

### 9.3 Defensive behaviour in open implementations

| Implementation | Lang, licence | Connection model | Auth | Defences worth copying | Source |
| --- | --- | --- | --- | --- | --- |
| aiopjlink2 2.0.0 (2026-11), used by Home Assistant core | Python, MIT | persistent, released after 25 s idle; optional per-command mode; one deadline per command (default 4 s) | SHA256 with MD5 fallback; remembers the outcome; a rejected MD5 digest retried once for SHA256; ≥3 s allowed when a digest is sent | drains unsolicited data before each command; only queries retried after a dead connection; `OK`-to-query = ERR3; UDP search binds 4352; notification listener with flood caps; redacted debug log | [S20] **VERIFIED** (code) |
| Home Assistant `pjlink` | Python | via aiopjlink2 | — | ERR3 on `POWR ?` = off but available; warming = on; input list fetched once after power-on | [S21] **VERIFIED** |
| ha-awol-aetherion (2026-11) | Python, MIT | persistent, reconnect after 20 s idle; one retry for queries only | MD5 | poll 10 s on, 30 s off, 5 s while waking; 2 s connect timeout when off (0.8 s during a wake); WOL loop: packet every 2 s, probe every 0.5 s, 15 s limit; separate "Wi-Fi IP" for standby; confirms off by the port closing twice | [S29] **VERIFIED** (code) |
| aiopjlink-kw (2025-06) | Python, MIT | **one connection per command** (AWOL) | MD5 | — | [S23] **VERIFIED** |
| Companion generic-pjlink | JS, MIT | persistent, closes at 30 s idle | MD5, digest on every command | one in flight, queue, resend on no reply; strips NUL; ERRA after earlier success → reconnect in 1 s, else 15 s; LAMP ERR1 → laser; ERR1 on `%2` → downgrade to Class 1; ignore ERR3 when not on and INNM errors | [S25] **VERIFIED** (code) |
| openHAB pjLinkDevice | Java, EPL-2.0 | persistent, never reuses a socket older than 20 s | MD5 | strips leading/trailing NUL; skips empty lines; write retried up to 3 times; Class 1 only | [S27] **VERIFIED** (code) |
| OpenLP | Python/Qt, GPL | persistent, 20 s poll, 5 s socket timer | MD5 | CLSS digit extraction; `%2LKUP` can trigger a connect; UDP listener | [S28] **VERIFIED** (code) |
| node-pjlink (and node-red-contrib-pjlink) | JS, no licence | persistent until the projector closes | MD5 on the first command | queue, one in flight | [S26] **VERIFIED** (code) |
| pypjlink / pypjlink2 | Python, Apache-2.0 | one connection per `with` block | MD5 | strict asserts (source of many HA failures); pypjlink2 relaxed case and AVMT 20, timeout 10 s | [S24] **VERIFIED** (code) |

Not reviewed in depth: Rust `macoss/pjlink`, Go `byuoitav/pjlink`, PHP `multiOTP/pjlink`, C# libraries.

---

## 10. Wake-on-LAN

### 10.1 Magic packet

* Payload: 6 bytes `FF` (synchronisation stream) followed by the target's 48-bit MAC repeated 16 times: 102
  bytes. The NIC scans incoming frames for this pattern anywhere in the frame, which may be addressed to the node,
  to a multicast or to the broadcast address. **VERIFIED** [S50] (AMD white paper 20213, 1995), [S51].
* Optional "SecureOn" password: 6 bytes (some sources say 4 or 6) appended after the 16 repetitions; the NIC wakes
  only if it matches; it travels in clear text. **VERIFIED** [S51], ethtool `wol s` / `sopass xx:yy:zz:aa:bb:cc`
  (6 bytes) [S54]. Android projectors are unlikely to support it. **ASSUMED**.
* Carried in a UDP datagram, conventionally to port **9** (discard), sometimes **7** (echo) or 0; also possible
  as a raw Ethernet frame with EtherType 0x0842. Hardware detection ignores the port. **VERIFIED** [S51]. A
  software or firmware pattern filter might not, so send to 9 and 7. **ASSUMED**; the Aetherion client sends to
  both **VERIFIED** (code) [S29].

### 10.2 Addressing

* **Limited broadcast** `255.255.255.255` stays on the local segment and reaches every host on it; the usual
  choice. **VERIFIED** [S51].
* **Subnet-directed broadcast** (e.g. `x.y.z.255`) works locally and, only if every router forwards it, across
  subnets; routers do not forward directed broadcasts by default (RFC 2644). A projector on a separate IoT VLAN
  therefore needs a WOL relay or directed-broadcast forwarding on the router. **VERIFIED** [S51] / RFC 2644
  **ASSUMED** (cited from memory).
* **Unicast** to the projector's IP only works while the sender still has an ARP entry for it. On Linux an entry
  becomes stale after roughly 15-45 s (base reachable time 30 s, stale garbage collection 60 s on this VM
  [S55]); once stale, the kernel re-ARPs, the sleeping projector does not answer, and the packet is dropped. So
  unicast WOL works only shortly after the projector went to sleep, or if its NIC answers ARP while asleep (ARP
  offload). **VERIFIED** (Linux defaults) / **ASSUMED** (controller uses Linux defaults). Switch MAC-table ageing
  (typically 300 s) is less of a problem: an unknown unicast is flooded. **ASSUMED**.
* DriverWorks: `C4:SendWOL(mac, [port])` broadcasts a magic packet (default port 9; MAC with or without colons);
  its notes say it needs a known MAC, gives no confirmation, stays on the local network and "does not work over
  WiFi". `.../32_serial_network_device/_22-SendWOL.md` **VERIFIED** (SDK doc). The Wi-Fi caveat conflicts with the
  Aetherion finding that only the Wi-Fi MAC wakes it; a broadcast sent from the wired controller is bridged to
  Wi-Fi clients by the access point, so it may still work, but APs with broadcast filtering, proxy-ARP or
  multicast-to-unicast features may drop it. **ASSUMED**; test on the house network.

### 10.3 Why an Android projector may only wake on one interface

* Ethernet WOL requires the MAC/PHY to stay powered and be programmed for magic packets at suspend time; on
  Android TV-class SoCs this is driver-specific (example: an Android TV box using a Broadcom Ethernet MAC and PHY,
  where WoL is programmed in the suspend callback). **VERIFIED** [S53].
* Wi-Fi wake ("WoWLAN") keeps the wireless NIC associated to the access point while the host sleeps and wakes on
  a magic packet (or a pattern, or a disconnect); it requires driver support and can have problems with
  broadcast/multicast frames under WPA if the device cannot rekey. **VERIFIED** [S52]. Most 802.11 interfaces do not
  keep a link in low-power states. **VERIFIED** [S51].
* AWOL's Aetherion: Wi-Fi MAC wakes it in "network optimized standby"; Ethernet MAC does not; after some hours it
  drops into a deeper standby with Wi-Fi off. **REPORTED** [S29]. A projector connected by Ethernet only may then
  not be wakeable at all; connecting Wi-Fi as well (two IPs, two MACs) may be the only network wake path.
  **ASSUMED**.
* Android may randomise the Wi-Fi MAC per network; if it does, the MAC to wake is the one seen in DHCP/ARP, not
  the label. **ASSUMED** (probe should compare).
* What WOL wakes may be only the network stack: on the Aetherion the projector stays in `POWR=0` until it gets
  `POWR 1`. **REPORTED** [S29]. The power-on sequence must always follow WOL with `POWR 1`.

### 10.4 Repetition

WOL is fire-and-forget UDP with no acknowledgement. **VERIFIED** [S51][S60] (`_22-SendWOL.md`). Send a burst (for example 3
packets 0.5-1 s apart, to 255.255.255.255:9 and :7, plus the subnet broadcast), then re-send every 2 s while
polling for the TCP port, up to a wake window (the Aetherion integration: one packet every 2 s, port probe every
0.5 s, 15 s window **VERIFIED** (code) [S29]). **ASSUMED** (values).

### 10.5 Learning and keeping the MAC

| Method | Works when | Caveat | Status |
| --- | --- | --- | --- |
| Controller ARP table while the projector is on: `C4:GetDeviceMAC(binding)` | right after a successful TCP session | returns nil once the device sleeps | **VERIFIED** (SDK doc `_7-GetDeviceMAC.md`) |
| `%2LKUP=<mac>` notification | notifications configured (section 7) | which interface's MAC? | **VERIFIED** (spec) / AWOL **ASSUMED** |
| `%2ACKN=<mac>` search reply | Class 2, spec-conformant | AWOL Aetherion sends a name instead | **VERIFIED** (spec) / **REPORTED** (AWOL) |
| Typed by the installer (from the projector's network menu or the router's DHCP table) | always | must say *which* interface; may need both | **ASSUMED** |

Recommendation (**ASSUMED**): Composer properties for "Wake MAC (Wi-Fi)" and "Wake MAC (Ethernet)", auto-filled
from ARP while the projector is on and connected on that interface, never overwritten silently once typed by the
dealer, persisted; plus an optional "standby IP" (the Wi-Fi address) to which `POWR 1` is sent after a wake.

---

## 11. Recommended client design

### 11.1 Layers

1. **Transport**: one TCP connection at a time to the configured host (and optionally the standby host), line
   reassembly on CR, NUL/LF stripping, 512-byte line cap (drop and resync above it).
2. **Session**: greeting, authentication (MD5 default; SHA256 optional with fallback memory), first-command
   prefixing, idle close, per-command mode.
3. **Command queue**: one in flight, priorities, coalescing, deadlines, retry rules by idempotency.
4. **Device model**: power state machine, input map, mute, errors, info; derived "reachable" vs "on".
5. **UDP side** (optional): search and notification listener; notifications only trigger re-queries.
6. **Wake**: WOL burst + port probing + `POWR 1`.

### 11.2 Session state machine

```
                    +--------------------------- backoff elapsed / command queued ---------------------+
                    v                                                                                  |
  DISCONNECTED --> CONNECTING --(refused / timeout)--> UNREACHABLE (report "off or unreachable") ------+
                      | TCP up
                      v
                 AWAIT_GREETING --(timeout 3 s / not "PJLINK")--> close, failure++ --> DISCONNECTED
                   |            \
        "PJLINK 0" |             "PJLINK 1 <r8>" --> sha256 allowed and not known-MD5?
                   |                                   | no --> prefix = md5(r8 .. pw)
                   |                                   | yes -> send "PJLINK 2" -> AWAIT_SECURITY
                   |                                   |        | "PJLINK 2 <r32>" -> prefix = c32 .. sha256(hex(r32 xor c) .. pw)
                   |                                   |        | anything else, close or 2 s silence ->
                   |                                   |        |   remember MD5-only, close, reconnect (MD5)
                   v                                   v
                 READY  <------------------------------+
                   | dequeue: drain stray input, send prefix(once) .. line, start reply timer
                   v
                 AWAIT_REPLY --matching "%cCMD=..." --> deliver --> READY (or CLOSING if per-command mode)
                   |  "PJLINK ERRA" ------------------> AUTH_FAILED (see 11.3) --> close
                   |  reply timeout (5 s) ------------> close; retry if idempotent (11.3)
                   |  peer closed after a reply ------> set per-command mode; DISCONNECTED (next command reconnects)
                   v
                 CLOSING (idle 20 s, per-command mode, shutdown) --> DISCONNECTED
```

Rules (**ASSUMED** design, each traced to a source where it comes from one):

* **Per-command mode** is the default for AWOL until the probe proves sessions are kept ([S31][S23]). Auto-detect:
  if the projector closes the connection right after a reply twice in a row, switch to per-command mode and
  keep it; offer a Composer property to force either mode.
* **Persistent mode** closes after 20 s idle (projector closes at 30 s; [S27] and [S29] use 20 s, [S20] 25 s).
* Never send the digest on a `PJLINK 0` session. Send it on the first command of every authenticated session
  (in per-command mode, on every command).
* Drain any bytes that arrived while idle before sending ([S20]).
* Match the reply by class digit and command, case-insensitively; skip up to 5 non-matching lines, then treat
  as a protocol error ([S29] skips 5).

### 11.3 Command queue

* One command in flight per projector, FIFO with two priorities (user actions before polls). Coalesce: a queued
  query that is already queued is not added again; a newer `INPT` replaces a queued older `INPT`; `POWR 1`
  cancels a queued `POWR 0` and vice versa.
* Deadlines (defaults): connect 3 s (1 s while believed off), greeting 3 s, reply 5 s, at least 3 s for a
  command carrying a digest (a wrong SHA256 digest is answered after 2 s, [S2] §5.1).
* Retry policy by idempotency:

| Command | Idempotent | Retry after a lost reply or dead connection |
| --- | --- | --- |
| all queries (`?`) | yes | once, on a new connection |
| `POWR 0/1` | yes (`OK` if already in state, [S2] §4.1) | yes, after re-reading `POWR ?` |
| `INPT x`, `AVMT x`, `FREZ x` | yes (absolute) | yes |
| `SVOL`, `MVOL`, AWOL key presses | **no** (relative) | never; report failure |

* ERR3: retry with backoff 1, 2, 4, 8 s up to a per-command budget (30 s for INPT/AVMT after power-on, 120 s for
  `POWR 1` during cooling). ERR1: mark the feature unsupported for this device (persist; re-check after a
  firmware change seen in `SVER ?`). ERR2: report the bad value, no retry. ERR4: raise a fault, query `ERST ?`.
* `ERRA` on a command: if the session or a previous session had authenticated with this password, reconnect and
  retry once (projector digest reset, [S25] #48 and `pjlink.js`); otherwise "password wrong or missing": stop
  polling with that password, show it in a Composer property, back off 60 s.

### 11.4 Polling and keepalive

* **On** (`POWR` 1 or 3): `POWR ?` every 10 s; `INPT ?`, `AVMT ?` every 30 s and after every change; `ERST ?`
  every 60 s; `LAMP ?` / `FILT ?` hourly; identity queries (`CLSS`, `INF1`, `INF2`, `NAME`, `SNUM`, `SVER`, `INST`,
  `INNM`) once after the first successful session and after each power-on.
* **Off / unreachable**: one connect attempt every 30-60 s (a refused connection is cheap); no auth attempts.
* **After a command**: `POWR ?` every 2 s for 60 s (or until the target state), then back to normal.
* In per-command mode every poll costs a TCP handshake plus authentication, and some projectors allow one
  connection only: keep polls minimal and never hold a connection open between polls. No keepalive messages are
  needed or defined; idle connections are closed, not kept alive. **ASSUMED**.

### 11.5 Reconnect and backoff

Exponential backoff 1, 2, 5, 10, 30, 60 s (cap) on connection failures, reset on any successful reply. A
`%2LKUP` or `%2POWR` notification from the projector's address, or a user command, short-circuits the backoff.
After 3 consecutive failures while "on", report "off/unreachable" (the Aetherion integration waits for several
failures before reporting off, [S29] `OFFLINE_AFTER_FAILURES`). **ASSUMED** values.

### 11.6 Power-on sequence

```
power_on():
  1. If a session can be opened:
       POWR ?  = 1 or 3 -> already on/warming: go to 4
               = 2      -> wait (poll every 2 s, up to 120 s) until 0, then POWR 1
               = 0      -> POWR 1
               ERR3     -> retry with backoff (up to 30 s), then POWR 1
  2. If the port is refused or times out (standby port closed):
       if a wake MAC is configured:
         send WOL burst (3 packets, 0.5 s apart, 255.255.255.255:9 and :7, Wi-Fi MAC first, then Ethernet MAC)
         every 0.5-1 s: try TCP connect (1 s timeout) to the standby host (Wi-Fi IP) and the main host
         every 2 s: re-send one magic packet
         first greeting -> POWR ? ; if 0 -> POWR 1 (WOL may only wake the network stack, [S29])
         no answer within 20 s -> "projector in deep standby, cannot wake over the network"; use IR/CEC
                                   power-on if the dealer configured one; report the failure
       else: IR/CEC power-on if configured, else report "cannot power on from standby"
  3. After POWR 1 = OK: poll POWR ? every 2 s; accept 3 then 1; tolerate refused connections and ERR3
     (Android cold boot: port may close and reopen, 1-2 min on the Aetherion) up to 180 s.
  4. On POWR = 1: wait 5-10 s settling ([S2] §6 "about 10 s"), then send pending INPT/AVMT with ERR3 retries.
```

Never send `POWR 1` repeatedly while warming ([S3] §4-3: only when `POWR ?` = 0). Values are **ASSUMED**
starting points; the probe should measure the real ones.

### 11.7 Power-off sequence

`POWR ?` = 1 → `POWR 0` (`OK`) → poll every 5 s: `2` cooling, then `0`, or the port closing (AWOL closes it a
few seconds into standby, [S29]); treat two refused connects in a row after `POWR 0` as "off". Do not cut mains
power (a smart plug) until cooling is over; the Aetherion integration waits a configurable 120 s after
confirmed off **REPORTED** [S29] `const.py`. A pending wake must be cancelled by a power-off.

### 11.8 Notifications (if section 7.3 confirms them)

Bind UDP 4352 once; accept datagrams only from the projector's known addresses; parse `%2<CMD>=<param>` with or
without CR; on any notification, queue an immediate re-query of the matching state over TCP (never take the
UDP value as truth); keep polling at the normal interval as a safety net ([S20] README). If AWOL registers
search senders, send a unicast `%2SRCH` to the projector after start-up and every few minutes to stay registered.
**ASSUMED**.

### 11.9 Suggested Composer properties (for the integrator; **ASSUMED**)

Host; standby host (optional); PJLink password; connection mode (auto / per command / persistent); SHA256
(auto / off / required); wake MAC Wi-Fi; wake MAC Ethernet; IR/CEC power-on fallback; read-only status lines:
"PJLink state" (connected, refused, timeout, password rejected, access denied?), detected class, firmware
(`SVER`), input list as reported, last notification time. If the remote-IP field turns out to be an access list,
show "projector rejects this controller: set its PJLink remote IP to <controller IP>".

---

## 12. Test tooling

### 12.1 JBMIA's tools

* **PJLinkTEST4CNT** "takes the place of" a projector: Class 1 and Class 2 replies, configurable name, maker,
  model, inputs (with names), lamp and filter hours, volume ranges; authentication on/off/random, MD5 or SHA256,
  and the MD5-only reactions to `PJLINK 2` (behaviours 1-5); forced random errors (ERR1-4, ERRA); a configurable
  non-guaranteed period after power-on; answers search with a MAC; buttons that send each notification to a
  "Notification IP address"; error statistics including replies slower than 2 s; a random-state mode that
  changes the projector state every 5 s. **VERIFIED** [S4].
* **PJLinkTEST4PJ** drives a projector (single commands, scripted runs with per-command waits, search,
  notification display, out-of-range tests, disconnect-per-command option, upper/lower case option). Useful
  against the real projector as a second opinion. **VERIFIED** [S5].
* Both are Windows executables (zip v2.1.0: two `.exe`, one `.dll`, XML and `.pjf` settings; listed, not run,
  [S7]). The licence forbids redistribution and limits use to PJLink conformance checks on an independent
  network [S6]. **Usable** manually on the Windows VM for a one-off conformance pass of our driver (if the owner
  accepts the "independent network" clause); **not usable** in CI or the repository. **ASSUMED**.

### 12.2 Open-source emulators and mocks

| Project | Lang, licence | Covers | Gaps | Source |
| --- | --- | --- | --- | --- |
| go-pjlink-emulator | Go, MIT, 2024 | power with warming/cooling, name, simulated lamp hours, inputs, CLSS; Docker; checked against JBMIA's tool | no UDP, limited auth, no quirks | [S32] **VERIFIED** (README, code skim) |
| pjlinkemu | C++, Linux, 2014 (SourceForge lists Apache-2.0; no licence file on GitHub) | interactive Class 1 projector: power, input, mute, errors, lamp | old, Class 1 only, interactive | [S32] **VERIFIED** (README) |
| aiopjlink2 `tests/mock_projector.py` | Python, MIT | scripted request/response expectations incl. misbehaviour, UDP helpers | not a stateful device | [S20] **VERIFIED** |
| ha-awol-aetherion `tests/fake_projector.py` | Python, MIT | stateful AWOL-flavoured device: MD5 auth, ERR3 in standby, `%3` commands, drop/silent modes | no UDP, keeps sessions (not LTV behaviour) | [S29] **VERIFIED** |

None models a closed port in standby, WOL, close-after-command or AWOL's UDP behaviour together.

### 12.3 Recommendation: our own fake projector (ASSUMED design)

A small, dependency-free Python tool (run with `python3 -I`, binds port 0 by default so tests run in parallel)
that the Lua specs and the VM-side tooling can both use:

* TCP PJLink server with a state model (off, warming, on, cooling with configurable durations) and the Class 1 +
  Class 2 command set from section 6, including INNM and IRES.
* Authentication: none / MD5 / SHA256 with each of the seven `PJLINK 2` reactions; ERRA after 2 s.
* Quirk switches: close after each command (AWOL LTV); idle timeout (30 s, shortenable for tests); one
  connection at a time; port closed in standby; port opens N s after power-on; ERR3 window after power-on;
  `OK`-to-query; lower case; leading NULs; unsolicited line; slow replies; ignore pipelined commands or answer
  ERRA; `INPT 30` and AWOL input table; `ACKN` with MAC or with a model name.
* UDP: answer `%2SRCH` (random 0-10 s delay, shortenable); send notifications to a configured address, or to the
  last unicast `SRCH` sender (AWOL variant).
* WOL: listen on UDP 9/7 (unprivileged alternative ports in tests) and "wake" from deep/network standby only for
  the configured MAC, with a configurable delay and a "deep standby after N s" mode.
* Transcript logging, so busted specs can replay recorded sessions through the fake C4 network layer.

### 12.4 Test vectors and transcripts for unit tests

```
# Security off
S: PJLINK 0<CR>
C: %1POWR ?<CR>               S: %1POWR=0<CR>
C: %1POWR 1<CR>               S: %1POWR=OK<CR>

# MD5 (spec vector)
S: PJLINK 1 498e4a67<CR>
C: 5d8409bc1c3fa39749434aa3a5c38682%1POWR ?<CR>
S: %1POWR=1<CR>
C: %1INPT ?<CR>               S: %1INPT=31<CR>          (no digest on later commands)

# MD5, wrong password
S: PJLINK 1 498e4a67<CR>
C: <32 wrong hex>%1POWR ?<CR>
S: PJLINK ERRA<CR>            (projector waits; closes after 30 s)

# SHA256 (spec vector)
S: PJLINK 1 498e4a67<CR>
C: PJLINK 2<CR>
S: PJLINK 2 3db25e10f69c47a85adb24cf361897e0<CR>
C: c14b279e603d8a5f17e849ba360f2dc5 70ab129eac6924d4c129c9c4fcf45be42e1e776325a66db67e5b6eee50f2a692 %1POWR 1<CR>
   (sent without the two spaces shown here: 32 + 64 hex characters, then the command)
S: %1POWR=OK<CR>

# SHA256 fallback (behaviour 1)
S: PJLINK 1 1a2b3c4d<CR>
C: PJLINK 2<CR>
S: PJLINK ERR1<CR>
C: (close, reconnect, MD5 from now on)

# AWOL LTV style (reported): one command per connection
S: PJLINK 1 <r8><CR>          C: <md5>%1POWR ?<CR>      S: %1POWR=1<CR>   S: (FIN)

# Class 2 UDP
C -> broadcast:4352  %2SRCH<CR>
P -> C:4352          %2ACKN=00:11:22:33:44:55<CR>        (AWOL Aetherion: %2ACKN=<model> x <name>)
P -> registered:4352 %2POWR=1<CR> ... %2INPT=31<CR> ... %2ERST=000000<CR> ... %2LKUP=00:11:22:33:44:55<CR>
```

MAC addresses above are placeholders.

---

## 13. Open questions

For the LAN probe of the LTV-3500 Pro (research on the real unit), in priority order:

1. Does it close the TCP connection after each command (LTV non-Pro behaviour) or keep the session (Aetherion)?
   Does a second command on the same connection get a reply, an `ERRA`, or nothing?
2. Remote-IP semantics: run the test in section 7.3.
3. Is TCP 4352 open in each standby mode, on Ethernet and on Wi-Fi? How soon after power-off does it close, and
   how long after a cold power-on does it open?
4. Which MAC wakes it (Ethernet, Wi-Fi, both, neither), from which standby modes, how fast, and for how long
   after power-off? Does WOL bring it to `POWR=0` (network only) or fully on? Does a broadcast sent from the
   wired side reach the Wi-Fi interface through the house access points?
5. Greeting and auth: can a password be set, MD5 or SHA256, and what does it answer to `PJLINK 2`?
6. `CLSS ?`, `INF1/INF2/INFO/NAME/SNUM/SVER ?`, `INST ?` (both `%1` and `%2`), `INNM ?xx`, `INPT ?` on Google TV
   home (both classes), `LAMP ?` (laser hours or ERR1), `FILT ?`, `IRES ?`, `RRES ?`, `FREZ ?`, `SVOL` effect.
7. Reply times, the ERR3 window after `POWR 1`, the sequence of `POWR ?` values (does it ever report 3 or 2?).
8. Does it answer `%2SRCH`, with a MAC or a name; does a unicast `SRCH` register the sender; what do its
   notifications look like (`%2ERST` six digits or one code)?
9. Does it accept more than one TCP connection at a time (does AWOL's app or the old Control4 driver hold one)?
10. Does it implement AWOL `%3` extensions as the Aetherion does (owned by the vendor-protocol research).

For the owner: trademark wording and whether to sign the no-charge controller licence (section 2); whether
running JBMIA's test tool on the Windows VM is acceptable under its "independent network" clause.

For the Control4 agent: UDP 4352 listener ownership across drivers; OS 3.x support for sending from port 4352;
a random-bytes source and bytewise XOR in Lua 5.1 if SHA256 is wanted; whether `C4:SendWOL`'s broadcast reaches
Wi-Fi clients in practice.

---

## 14. Sources

JBMIA (downloaded 2026-12-02 from `https://pjlink.jbmia.or.jp/english/`; read with `pdftotext`; not committed):

* [S1] PJLink Specifications Version 1.04 (Class 1), 2013-12-10. `data/5-1_PJLink_eng_20131210.pdf`
* [S2] PJLink Specifications Version 2.10 (Class 2), 2024. `data_cl2/PJLink_5-1.pdf`
* [S3] PJLink Class2 Application Guideline Version 2.10, 2024-03-22. `data_cl2/PJLink_2-1.pdf`
* [S4] PJLinkTEST4CNT Operating Instructions 2.1.0, 2024-08-20. `data_cl2/PJLink_5-3.pdf`
* [S5] PJLinkTEST4PJ Operating Instructions 2.1.0, 2024-08-20. `data_cl2/PJLink_5-4.pdf`
* [S6] PJLink Test Software License Agreement 1.00, 2024-05-22. `data_cl2/PJLink_5-2-1.pdf`
* [S7] PJLink Test Application 2.1.0 (archive listed, nothing executed). `data_cl2/PJLink_TestApplication210.zip`
* [S8] Guidelines for Input Terminals 2.00. `data_cl2/PJLink_5-5.pdf`
* [S9] PJLink TestSheet Manual 2.00, 2024-09-13. `data/5-6_PJLink_TestSheet_Manual.pdf`
* [S10] PJLink Operational Rules 1.06, 2022-12-22. `data_cl2/PJLink_3-2.pdf`
* [S11] Procedures for PJLink Products 2.03, 2016-03-12. `data_cl2/PJLink_3-1.pdf`
* [S12] PJLink Specification and Handling Rules for Trademark and Logo (Annex A, 2016-09-27, and its annex).
  `data_cl2/PJLink_3-3.pdf`, `data_cl2/PJLink_3-4.pdf`
* [S13] PJLink Trademark and Logo Licensing Agreement, controller and software (non-charge) 2.07.
  `data_cl2/PJLink_1-6.pdf`
* [S14] Agreement on Handling of IPR related to the PJLink Specification (Class 2, non-members) 2.00, 2016-07-01,
  `data_cl2/PJLink_1-2.pdf`; IPR policy page `https://pjlink.jbmia.or.jp/english/iprp.html`
* [S15] Download pages `https://pjlink.jbmia.or.jp/english/dl_class2.html`, `.../dl_class1.html`

Implementations (read via the GitHub API or raw source, 2026-12-02):

* [S20] jtjart/aiopjlink (PyPI `aiopjlink2` 2.0.0, 2026-11-28, MIT): `README.md`, `src/aiopjlink2/client.py`,
  `_auth.py`, `_protocol.py`, `commands/_sender.py`, `commands/sources.py`, `commands/power.py`, `exceptions.py`,
  `tests/mock_projector.py`. https://github.com/jtjart/aiopjlink
* [S21] Home Assistant core `homeassistant/components/pjlink` (`media_player.py`, `manifest.json` requiring
  `aiopjlink2==2.0.0`). https://github.com/home-assistant/core/tree/dev/homeassistant/components/pjlink
* [S22] HEInventions/aiopjlink (2022, MIT). https://github.com/HEInventions/aiopjlink
* [S23] Kwull/aiopjlink, PyPI `aiopjlink-kw` 1.0.5 (2025-06-05), commit `2cca76d` "new connection for every pjlink
  command due to AWOL projector implementation". https://github.com/Kwull/aiopjlink, https://pypi.org/project/aiopjlink-kw/
* [S24] gaetano-guerriero/pypjlink and benoitlouy/pypjlink (pypjlink2 1.2.2), PR #8 (Optoma) and PR #9 (timeout).
  https://github.com/gaetano-guerriero/pypjlink, https://github.com/benoitlouy/pypjlink
* [S25] bitfocus/companion-module-generic-pjlink: `pjlink.js`, `companion/HELP.md`; issues #4, #5, #16, #18, #41,
  #44, #45, #48, #49, #55, #59, #70, #87, #104, #107, #111, #119, #135.
  https://github.com/bitfocus/companion-module-generic-pjlink
* [S26] sy1vain/node-pjlink `lib/pjlink.js`; natcl/node-red-contrib-pjlink. https://github.com/sy1vain/node-pjlink
* [S27] openHAB `org.openhab.binding.pjlinkdevice` (`README.md`, `PJLinkDevice.java`) and issue #6725.
  https://github.com/openhab/openhab-addons/tree/main/bundles/org.openhab.binding.pjlinkdevice,
  https://github.com/openhab/openhab-addons/issues/6725
* [S28] OpenLP `openlp/core/projectors/pjlink.py`, `pjlinkcommands.py`.
  https://gitlab.com/openlp/openlp/-/tree/master/openlp/core/projectors
* [S29] skynet01/ha-awol-aetherion (2026-11-04, MIT): `README.md`, `custom_components/aetherion/protocol.py`,
  `coordinator.py`, `const.py`, `__init__.py`, `config_flow.py`, `translations/en.json`, `tests/fake_projector.py`.
  https://github.com/skynet01/ha-awol-aetherion
* [S30] Home Assistant core issues #16606, #26719, #30826, #55507, #68056, #118934 (AWOL LTV-3500 comments,
  2024-11). https://github.com/home-assistant/core/issues/118934
* [S31] Sprite_tm, post of 2025-04-20 on AWOL LTV PJLink (fetched as HTML).
  https://social.spritesmods.com/display/7281e34d-ede6-48c2-a25e-31f2475ac381
* [S32] info4vincent/go-pjlink-emulator (MIT) https://github.com/info4vincent/go-pjlink-emulator; amclain/pjlinkemu
  https://github.com/amclain/pjlinkemu, https://sourceforge.net/projects/pjlinkemu

Vendors:

* [S40] Epson, "Projector Control Settings" (PJLink notify, Notified IP Address, PJLink password).
  https://files.support.epson.com/docid/cpd6/cpd61108/source/network/reference/network_projector_control.html
* [S41] Epson, PJLink page (Class 2, AVMT 11/21 not supported, search on UDP 4352).
  https://files.support.epson.com/docid/cpd6/cpd64112/source/network/concepts/pjlink.html
* [S42] Sony VPL-CWZ10 help guide, "Setting PJ Talk" (Host Address).
  https://helpguide.sony.net/vpl/cwz10/v1/en/contents/TP0002744288.html
* [S43] BenQ FAQ "Why does the projector not respond to any command when powering on or turning off?"
  https://www.benq.eu/en-uk/support/downloads-faq/faq/product/application/projector-faq-k-00001.html
* [S44] XGIMI feedback board, "IP control so that we can turn it on off change settings".
  https://xgimi.userjot.com/board/p/ip-control-so-that-we-can-turn-it-on-off-change-settings

Wake-on-LAN and networking:

* [S50] AMD, "Magic Packet Technology" white paper, publication 20213 rev. A, November 1995.
  https://www.amd.com/content/dam/amd/en/documents/archived-tech-docs/white-papers/20213.pdf
* [S51] Wikipedia, "Wake-on-LAN". https://en.wikipedia.org/wiki/Wake-on-LAN
* [S52] Linux wireless documentation, "Wake on Wireless LAN".
  https://wireless.docs.kernel.org/en/latest/en/users/documentation/wowlan.html
* [S53] linux-netdev, "PHY vs. MAC ethtool Wake-on-LAN selection", 2021-06-28 (Android TV box use case).
  https://lists.openwall.net/netdev/2021/06/28/152
* [S54] `ethtool(8)` manual page (`wol s`, `sopass`), Ubuntu 26.04.
* [S55] Linux neighbour defaults on the research VM: `/proc/sys/net/ipv4/neigh/default/base_reachable_time_ms`
  = 30000, `gc_stale_time` = 60.
* RFC 2644, "Changing the Default for Directed Broadcasts in Routers" (1999), cited from memory.

Control4 DriverWorks SDK (local, read-only, `~/c4-tools/reference/docs-driverworks-api/source/includes/`):

* [S60] `32_serial_network_device/_22-SendWOL.md`, `_7-GetDeviceMAC.md`, `_18-SendBroadcast.md`,
  `_25-NetPortOptions.md`; `33_server_sockets/_2-CreateServer.md`, `_5-OnServerDataIn.md`, `_6-ServerSend.md`;
  `6_encryption/_9-Hash.md`, `_8-GetSupportedDigests.md`.

PJLink is a trademark of the Japan Business Machine and Information System Industries Association (JBMIA). This
project is not affiliated with JBMIA or AWOL Vision.
