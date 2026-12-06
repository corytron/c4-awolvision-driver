# AV compliance review: from v1 to "fully AV compliant to C4 best practices"

> **Review, 2026-12-03, revised the same day after three adversarial
> reviews. Read-only: this file is the only change.** The owner wants the
> driver "fully AV compliant to C4 best practices" (his words, with the
> answers of the same day). This note takes every row of the checklist
> ([`c4-av-guidelines.md`](c4-av-guidelines.md); 90 rows and departures D1 to
> D3 **as the review read it: the checklist now has 92 rows, 51 Designed and 26
> pending, with departures D1 to D4 and the conditional AF-D1, its
> section 3.9**) that is not a plain "Designed", asks whether it is forced by
> the projector, chosen by the owner or avoidable, and gives the compliant
> design where it is avoidable. It then checks the rows marked met against what
> is built. Nothing has met the real projector yet: where this note says "seen
> on the unit" it means the project's read-only probe of the owner's unit on
> 2026-12-02 and his answers of 2026-12-03; everything else about the projector
> is read in the firmware or assumed, and says so.
>
> **Ids are provisional.** Three sibling contracts written the same day
> ([`power-timing-design.md`](power-timing-design.md),
> [`address-follow-design.md`](address-follow-design.md),
> [`icons-design.md`](icons-design.md)) already use some of the check and
> decision numbers that the first draft of this review took. The ledger in
> [section 10](#10-checks-added-or-changed) lists every collision; the new ids
> of this review (H30, H31, K19, A91, A92) are free in all four documents as
> written, and the coordinator allocates the final numbers once, across all of
> them, before any is folded into [`v1-design.md`](v1-design.md).
>
> **Authority after the fold, 2026-12-03 (later the same day).** The ids are
> now final: `v1-design.md` carries the fold (V36 = section 5, A91, A92, H30,
> H31 and K19), and its precedence block orders the texts as the decision set
> (V37 to V67) and its §13 first, this review for audio (section 5) and for its
> A-row verdicts second, v1's earlier text third. The "ids are provisional"
> paragraph above and the ledger of [section 10](#10-checks-added-or-changed)
> are stale (K17 is the icon check alone). Five statements of this review are
> **superseded** and are marked where they stand, each pointing at the v1
> decision that replaces it: **section 6.3**, its property `Power On Report
> Delay (s)` and its scope (V33, V38, V39, V40; the contract is
> `power-timing-design.md`); its check **K18** (PTK1 and PTK2, V39); **the
> delay meaning of A91**, which is now "send the documented notification for
> each command received" (V36, V54; the delay has no row); its rule that
> **every probe declares the icon pair**, and its "one controller reboot for
> all the probes" (V55, V64); and its wording that the icon is **original** art
> that **evokes** the film's machine (the owner's decision of 2026-12-03, section
> 8; `icons-design.md`'s I7 and its art rules O1 to O5 were already rewritten to
> say so, and this entry is the record). Its owner questions are in [section 13](#13-questions-only-the-owner-can-answer),
> where their status is stated.
>
> **Amended 2026-12-06 by #68, the owner's decision** ([`hdmi-audio-design.md`](hdmi-audio-design.md)).
> The verdicts below that keep the HDMI-class audio inputs 3000 to 3002 "only if K13 shows Composer accepts
> and routes them", because they "can never be removed", are **superseded**: 2.0 beta 5 removes them in an
> update in place, without K13, since an HDMI input carries the picture and the sound in one connection and
> nothing in the house project was bound to them. AV In's 3003 stays; `audio_consumer_count` goes from 4 to
> 1. Control4's update guide asks that an update only add connections, so the checklist records the removal
> as departure D7, the owner's, once. Each row this touches carries a dated note where it stands.

## Contents

- [1. The verdict on one page](#1-the-verdict-on-one-page)
- [2. Sources, marks, and what the owner's answers change](#2-sources-marks-and-what-the-owners-answers-change)
- [3. What a change costs now and after the first install](#3-what-a-change-costs-now-and-after-the-first-install)
- [4. Departures, not-applicable rows and pending rows](#4-departures-not-applicable-rows-and-pending-rows)
- [5. Volume and mute](#5-volume-and-mute)
- [6. D1, D2 and the owner's power-on delay](#6-d1-d2-and-the-owners-power-on-delay)
- [7. Following the address (A59, A77)](#7-following-the-address-a59-a77)
- [8. The icon (A57, A58)](#8-the-icon-a57-a58)
- [9. The pass over what is built](#9-the-pass-over-what-is-built)
- [10. Checks added or changed](#10-checks-added-or-changed)
- [11. The table](#11-the-table)
- [12. Recommended changes, in order](#12-recommended-changes-in-order)
- [13. Questions only the owner can answer](#13-questions-only-the-owner-can-answer)

## 1. The verdict on one page

**Nothing is installed**, so the whole release-1 frame (proxy, capabilities,
connections and their classes, ids, LIST items, the icon declaration) can
still change at no cost (`deploy/house.yaml` reads `release: none`). An
avoidable departure is cheapest to remove now, and dearest after the first
device exists (a capability change then costs a controller reboot; a proxy
change costs a new driver).

| Question | Answer |
|---|---|
| Which departures are forced by the projector? | **D1** (`OFF` only after confirmed silence): forced. **D3's level half** (no discrete volume, no volume level or state reported): forced. |
| Which are the owner's? | **D2** (an `ON` in the first 30 s after a Director start does not wake the projector): his choice, "yes" on 2026-12-03 (reply 4); it stays a constant, and a dealer property waits for K10 (section 6.2). The icon's pixel-art style (**D4**, from `icons-design.md`, final in v1 §8): his art direction (his reply 1 and his later message of 06:33 UTC the same day). The contract records both as departures from the rule; he was not asked to call them exceptions to it. One more departure is conditional, **AF-D1** (no `NetConnect` after `SetBindingAddress`, section 7). |
| Which are avoidable? | **D3's other half**: the projector has speakers, and Control4's capability model has separate flags for volume steps and for mute, none of which asks for a read-back. v1 declared no audio because it treated "no read-back" as "no control". Section 5 gives the compliant frame and a **gate** on three checks, because several Control4 behaviours that decide it are undocumented. |
| Does the mute need a toggle key? | No. The firmware's PJLink `AVMT 21` and `20` are a discrete audio mute (R04 and R08 R2.2); the 4660 mute key is a second, blind, toggle form. Control4's best practice also asks the driver to send the documented notification for each command it receives; section 5.4 decides what that means here. |
| What does the owner's delay become? | Not a second property: the delay is `Power On Report Delay (s)` of `power-timing-design.md` (V33, V34). This review gives its compliance verdict and says plainly what a delay can and cannot move (section 6.3). **Superseded 2026-12-03 (V33, V38, V39):** the property is `Power On Delay (s)` and it holds only the proxy `ON` that answers a Control4 `ON` that woke the projector; `IS_ON`, the Power State word and Powered On never wait, and it ships only if PTK1 passes. |
| Does "follow the address if it changes" fit the checklist? | Yes, and `address-follow-design.md` is its contract; it also covers the first-time discovery the owner assumed in his answer. A77 changes from "not used in v1" to "used" (section 7). Both rows are designed, pending K3, K8, AFK1 and K16, with one conditional departure, AF-D1. |
| Does a lone `SET_INPUT` still wake a projector that is off? | **Yes, and it should.** The first draft proposed a 5 s hold that never wakes; the reviewers showed that it rests on a premise nobody measured for a display and would lose a real press. D2 already covers the restart case. K4 gains the case that would justify a change (section 9, finding 4). |
| What did the pass over the build find? | Fourteen items (section 9). The ones that matter: the Documentation tab contradicts or lags the owner's answers in five places; the room connection 7000 and the audio connections are declared while `has_audio` is False, a combination no Control4 page shows, and the **fallback frame the gate leaves behind has never been planned for a test** (fixed here: it gets its own probe); specs assert the refusals audio would remove; two statements of the checklist itself are wrong. |

The ordered list of changes is in [section 12](#12-recommended-changes-in-order);
the questions that are the owner's are in
[section 13](#13-questions-only-the-owner-can-answer), each with a
recommendation.

## 2. Sources, marks, and what the owner's answers change

Short names are those of [`c4-av-guidelines.md`](c4-av-guidelines.md) section
1 (PP, FUND, API, XML, SDK, HOUSE, R00 to R08, v1), plus **BP** for
`docs-driverworks-proxyprotocol/source/includes/116_proxy_and_protocol_best_practices/`
(`_1` AV pathing and unsolicited notifications, `_2` auto-bindings and TV
drivers, `_4` OS 3 Navigator volume). Two Control4 dealer pages were read for
the first draft on 2026-12-03 and are cited as **C4-ROOM** (room connection
types) and **C4-POWER** (power management options); this revision did not
re-read them, and where a claim leans on a page it says so. Projector claims
are marked **UNIT** (seen on the owner's unit), **FW** (read in AWOL's
firmware: `research/04` and [`research/08`](research/08-firmware-reread.md)),
**DOC** (documented) or **ASSUMED**. Nothing here is copied from Snap One's,
AWOL's or JBMIA's documents: names of commands, capabilities and elements are
spelled as they are, and every other statement is a paraphrase.

**Who owns which topic.** Four documents were written in the same run. Where
a sibling contract owns a topic, this review keeps only the compliance
verdict and points at it; it does not redefine the feature.

| Topic | Owner of the design | This review keeps |
|---|---|---|
| Report delay, readiness, input retries, the timing row | [`power-timing-design.md`](power-timing-design.md) (PT1 to PT13, PTA1 to PTA7; v1's V33 and V38 to V44, the first draft's "V33 to V42, AC11 to AC17" being renamed) | the verdict on A4, A5, A22; what the delay can and cannot move; the probe cases it still needs (section 6.3) |
| Finding and following the address, the hub, the switch | [`address-follow-design.md`](address-follow-design.md) (AF1 to AF28, AFA1 to AFA6; v1's V34 and V46 to V50) | the verdict on A59, A77, A88; what the owner's yes covers (section 7) |
| The icon: art, files, the Navigator question | [`icons-design.md`](icons-design.md) (I1 to I11) | the verdict on A57, A58 and D4; one correction to the first draft (section 8) |
| Audio: volume, mute, the speakers as an end point | **this review**, section 5 | the whole design; the coordinator folds it into `v1-design.md` after the gate |

What the owner's answers of 2026-12-03 touch. **The numbers are his replies by number**, the order of the twenty he sent, matched to the numbered list he was sent (`v1-design.md` §13.1 has the table; the first draft of this review matched some of them by topic):

| Answer | Rows | Effect |
|---|---|---|
| Reply 3: `ON` told at the first answer, "but there needs to be a way to manually set a delay to show power on" | A4, A5, A22 | `power-timing-design.md` PT2 and v1's V33, V38 and V39 (the first draft's "V33 and V34"). Settles v1 Q1; what the delay holds is **not** settled by his words alone and is the open question v1 §13 Q14 (PTQ1 to PTQ3). |
| Reply 9: he said he did not understand the laser question: "I don't understand this question. Laser goes on when a video zone is invoked in the navigator and the chain of equipment power on is handled by normal control4 orchestration. we need to get the delays perfect or better yet poll until we know power is, know how long to wait after that until an HDMI switch will reliably switch etc etc." It was explained again in chat at 06:22 and put again in plain words at 10:41 UTC, and he has not replied | A3, A8, A68 | **Not an answer to the laser question (v1 Q3).** `UNBLANK_ON_POWER_ON` stays true and **conditional** on a read: the recommendation, built, and **not confirmed by him** (section 5.5). The polling and the measured delays are `power-timing-design.md`'s ladder and PTH2. |
| Reply 11: "I assume then that the plan is to discover the IP address of the projector automatically? ... go ahead and make it follow IP address if it changes" | A59, A77, A88 | His yes covers **first-time discovery and following**, both in `address-follow-design.md`. The first draft of this review covered following only, and the owner should be told that his assumption is now true for a device added with no address (section 7). |
| Reply 8: "the goal is to never use IR"; the only emitter is on a satellite controller | A42 | Unchanged: no IR connection. If H7 shows Wake-on-LAN cannot wake the projector, it is decided then (v1 Q4). |
| Reply 4: "yes" to ignoring an `ON` in the first 30 s after a controller restart while the projector is off (this is the guard question, so v1 Q20, keep or drop, is answered: keep it). Reply 10: "very rare edge case, but yes" to finishing an `ON` an update interrupted; reply 20: "ok" to only a power-on resuming after an update | A3, A72 | D2 stays (section 6.2). V20 stays. |
| Reply 12: "sure thats fine" to refusing AWOL's other lines (he remarked that it was not apparent why it is needed, and was told in chat: a different platform and command set). Reply 13: `tv` proxy unless the Composer check shows otherwise (he asked how the proxies differ). Reply 14: "ok" to documented APIs only for OS 4.x. **Picture presets out of v1 is not one of his replies**: it was never put to him, and V14 decides it from the firmware | A1, A34, A83, A84 | Confirmed; no change. Section 4.6 answers his question about the difference between the proxies. |
| Reply 1: Icon: "cyberpunk pizel [sic] art of the voight kampf [sic] device from blade runner but it still conveys a sense of a projector" | A57, A58 | `icons-design.md`; D4 (section 8). **Later the same day (06:33 UTC)** the owner decided three things: the icon resembles the film's prop very closely, it is neo-noir pixel art, and he takes the copyright risk himself (section 8). "Cyberpunk" and "still conveys a sense of a projector" stand from reply 1, which that message did not withdraw. Two more lines are the coordinator's, told to him in chat at 06:33 with no objection since: the pixels are hand-authored, and no title or logo appears. |
| Reply 5: "it was on and on hdmi 2 at that time". Reply 6: "avr-x2600H" (the model only). That the receiver feeds the projector's HDMI 2 comes from reply 5 and his answer to the coordinator's first questions (2026-12-02 evening, item 4: the projector on the receiver's primary output, the Sync Box on its mirror output), not from reply 6 | A6, A26, A38 | **UNIT**: the read-only probe's `INPT ?` answered 32 every time (a probe result, not a reply), and his reply 5 puts the projector on HDMI 2 then: code 32 is HDMI 2. The house is a **receiver room**: the receiver is the audio end point, which is the configuration K19 must reproduce. HDMI 2 is the port the research labels eARC; that the receiver's own side can carry the return is **ASSUMED** (K20), and whether the projector's own audio should return to the receiver is Q-F, which v1 decided without asking (V53). |
| Reply 7: "yes skip the password" (H14 is skipped); the read-only probe found no PJLink password (the greeting was `PJLINK 0`) | A52 | Nothing changes: the password path stays built and tested against the fake (v1 Q7). |
| Reply 17: "should be fully AV compliant to C4 best practices" | all | This note. It names no topic but the AV checklist: v1 reads it as yes to volume (Q8, never on the numbered list; put to him in plain words in chat at 10:08 UTC, no reply), and Q-A stays a recommendation (section 13). |

## 3. What a change costs now and after the first install

Sources: FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`
(what may change); HOUSE through [`edge-cases-control4.md`](edge-cases-control4.md)
F5 (a capability change loads only after a controller reboot from System
Manager); R05 section 2.6.

| Frame item | Before the first device exists | After it |
|---|---|---|
| Proxy and connection 5001 | free | a new driver, and every binding and programming line lost |
| `<capabilities>` (including `<transports>`, every `*_count`, and any `display_icons`) | free | one controller reboot by the owner, then Refresh Navigators |
| A connection | free | may be added, never removed, retyped or given other classes. **A connection that changes a count in `<capabilities>` also costs the reboot**: adding the eARC output 4001 later moves `audio_provider_count` from 1 to 2 (A31). R05 section 2.6's "no reboot" is for a connection that changes no count |
| Room connection 7000's classes | free | cannot be added later |
| Events, commands, variables, LIST items | free | may be added, never removed or renumbered |
| Properties | free | may be added and removed; a writable one is frozen in name and type (A80) |
| The device icon | the **declaration** (the 16 and 32 px pair in the header and on the proxy) must exist in the first build **of the real driver** that creates a device anywhere (a dev-loop scratch device, a beta or the house; a probe is a different driver and does not count, V55), placeholder art allowed | a device created under a build that declared it follows later changes of the image files; a device created without a declaration keeps Composer's default for good (HOUSE: the Hue project's icon research, `docs/icons-research.md` section 1; `icons-design.md` I2). The art need not be final first |
| Lua | free | takes effect at once |

So the order of work is: settle the frame at the hardware session, declare
the icon pair before any device of the real driver is created anywhere (a
dev-loop scratch device counts; **a probe does not: V55 supersedes this
paragraph's earlier "a probe in a scratch room counts"**, see section 8), then
add the first real device.

## 4. Departures, not-applicable rows and pending rows

### 4.1 How each row was judged

- **Forced**: the projector cannot do what Control4 expects, shown by evidence
  from [`research/08`](research/08-firmware-reread.md), `research/04` or the
  unit. This is the only kind of departure the checklist's own rule allows
  (section 6 of the checklist).
- **Owner's**: the owner decided it. It stays a departure and says so.
- **Avoidable**: the projector can do it, or Control4's model does not ask for
  what the row demands. Each gets a compliant design in this note.
- **Settled by a check**: Control4's documentation is silent or contradicts
  itself, and a named Composer or hardware check decides.

### 4.2 The three departures

| Departure | Rows | Judgement | Where |
|---|---|---|---|
| D1 `OFF` follows confirmed silence | A4, A21 | **Forced.** `POWR ?` is hard-coded to 1 while PJLink runs; port 4660 has no reachable query; nothing on the projector answers in standby, and nothing tells standby from unplugged (R08 R1.1, R2.2; seen on the unit for the PJLink answer). Keep. | section 6.1 |
| D2 start-up guard | A3, A72 | **Owner's.** Not a limit of the projector. Keep as the v1 constant; a dealer property waits for K10. | section 6.2 |
| D3 no volume, no mute | A12, A26, A27, A28 | **Half forced, half avoidable.** Forced: no level can be set or read, and no volume or mute state is reported on any channel (R08 R1.2, R1.5). Avoidable: steps and mute need no read-back in Control4's capability model. Narrow D3 to the forced half and offer the rest behind the gate. | section 5 |

These are the departures v1 had when the review began. The same day added
**D4** (the icon's style, section 8) and the conditional **AF-D1** (no
`NetConnect` after `SetBindingAddress`, section 7); `c4-av-guidelines.md`
section 7 has all five.

### 4.3 The rows marked not applicable

| Row | Reason given | Judgement |
|---|---|---|
| A17 channel, tone, loudness commands | no tuner, no tone control | **Confirmed.** No network path exists (R01 section 4, R08). Unknown names are still logged and answered with a trace (A9, A10), which the build does. |
| A30 channel and tone capabilities | same | **Confirmed.** All False in `driver.xml`. |
| A44 non-binding connections, on-screen binding, favoured classes | the projector is none of those | **Confirmed.** |
| A66 lamp hours, error status, laser warnings | not reported on any channel found | **Confirmed.** R08 "Not available anywhere": the `%3` class that would carry them belongs to AWOL's other lines (R01). |
| A86 `<replaces>` | would silently delete AWOL's device and the way back | **Confirmed** (XML `15_common_xml/_33.5-replaces.md`). |
| A87 automatic updates | not in Control4's online database | **Confirmed** (FUND `14_updating_released_drivers/_1-UPDATINGRELEASEDDRIVERS.md`); also the owner's no-internet rule. |
| A88 SDDP | lives in the device's firmware | **Confirmed.** The driver's own discovery (the PJLink search, `address-follow-design.md` section 6) is the substitute. |
| A89 certification | a manufacturer programme with an unpublished list | **Confirmed.** |

### 4.4 The rows "Designed, pending" (19 as the review read it; now 26)

"What waits" is the check or question the row is pending on. The count is the
review's first reading; the checklist now has 26 pending rows, with A59, A77
and A91 among them (`c4-av-guidelines.md` section 3.9), and the table below
keeps the rows this review judged.

| Row | What waits | Forced, owner's, avoidable | Verdict |
|---|---|---|---|
| A1, A34 proxy `tv`, class `TV` | K12 | A choice between two documented proxies, neither forced. | **Keep `tv`** (reply 13: "thats fine" to `tv` unless the Composer check shows otherwise, which is the question's wording, not his). K12 must run before the first device. Section 4.6 answers the owner's question about the difference. |
| A6 `SET_INPUT` table | H23 | The pairing of codes and ports is a hardware fact. | **Keep.** 32 is HDMI 2 on the unit (UNIT); H23 checks 31, 33 and 34. The key spelling of the command's parameter is fixed in section 9, finding 5. |
| A11 held keys | G1 | **Forced**: `RCNC` injects one key per PJLink connection (R08 R2.2), so a hold can only be a paced repeat. | **Keep.** The 10 s cap protects against a lost `STOP_`. |
| A19 does an unsolicited `ON` or `OFF` move the device row | K5 | Settled by a check (PP `28_tv_proxy_commands/_27-ON_.md` against BP `_1`). | **Keep.** The driver tells the truth either way. |
| A24 capabilities static | K13, K19 | Not a choice: no dynamic-capability notification is documented for `tv` or `projector`. | **Settle the frame before the first install**; the audio frame and its fallback are both tested (section 5.6). |
| A31 counts equal connections | K13 (audio side) | Met in the build today: 4 video consumers (1000 to 1003), 4 audio consumers (3000 to 3003), 1 audio provider (4000), 0 video providers. | **Keep, and re-count with the 4001 decision** (section 4.4, A38). The probes already count 4001 (2 providers); `driver.xml` says 1. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** from beta 5, 1 audio consumer (3003), 2 audio providers (4000, 4001). |
| A33 transports (`DPAD`) | K12, G1 | Avoidable: the keys exist (FW), only the proof of the keys and of the proxy's honouring `<transports>` is missing. | **Keep the default (none), decide before the first install.** Declared later it costs a reboot. If K12 and G1 are both positive, declare `DPAD` now (v1 V30). |
| A37 audio inputs paired by name | K13 | Avoidable, but **undocumented either way**. Snap One's connections example pairs audio only for its composite input (3005, STEREO); its HDMI video inputs have no audio inputs, and `audio_consumer_count` there is 1. The pairing of an HDMI input with an HDMI-class audio input is REPORTED for Snap One's template (R05 section 2.2) and shown on no Control4 page read. | **Keep 3000 to 3003 only if K13 shows Composer accepts and routes them**, on both frames; connections can be added later but never removed, so the HDMI-class ones (3000 to 3002) are the ones to prove before the first install. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** superseded. 2.0 beta 5 removes 3000 to 3002 in an update, without K13 (departure D7 on A78, the owner's); the composite input's 3003 is the pairing the connections example shows, and it stays, pending K13 for its routing. |
| A38 audio outputs; eARC 4001 | K13, K20 | The eARC output exists in the projector's hardware (DOC); only its class is assumed. **The receiver's side of the return path is ASSUMED too**: that a Denon AVR-X2600H (the owner's model, reply 6) supports ARC or eARC at all, which of its HDMI outputs is the ARC-capable one, and that the output feeding the projector is that one all rest on his model number alone (V53). | **Decide now, not later**: declaring 4001 afterwards changes `audio_provider_count` and costs a controller reboot. K13 settles the class before the first install and **K20** reads the receiver's side (v1 §11.5); a 4001 that either shows cannot work is dropped then, because a connection can never be removed afterwards. **Two more points are ASSUMED from general knowledge, not checked in the SDK or any Denon document**: that standard ARC is negotiated over HDMI-CEC (the owner's rule is that nothing relies on CEC), and that the AVR-X2600H may be ARC only and not eARC. K20 and H30 also record whether the sound returns with CEC off and whether the receiver's menu or the Denon driver's connection names eARC or ARC; a return that works only with CEC on is a finding for the owner, not something the session enables (v1 §11.5 and V53 win). Q-F asks the owner whether the projector's own audio should return to the receiver; v1 declared 4001 without asking it (V53, §13.2). (The first draft said an added output costs nothing, and that the house does not use it: both were wrong or unsupported.) |
| A40 network connection, per-command sockets | K1, K14 | **Forced** by the projector's one-command-per-connection PJLink thread (FW). | **Keep.** If K1 shows Director connects the static port, 6001 declares TCP 4660 only before the first install, since a port cannot be removed later. |
| A46 proxy name | K12 | Cosmetic. | **Keep** "AWOL LTV-3500 Pro". |
| A51 Status texts, `SetBindingStatus` | K2 | Settled by a check. | **Keep.** Met in the build (`surface.lua`). |
| A52 password row | K15 | The Fundamentals write `<type>STRING</type>` with `<password>true</password>`; the XML type table lists a "String Password" type (checklist section 4.2, item 16). | **Keep**, and read the row at the first install: asterisks or not decides which spelling stays. |
| A57, A58 icon | `icons-design.md` | Owner's. | **Section 8**: D4. |
| A60 the proxy's own events | K12 | Settled by a check. | **Keep.** |
| A65 programming commands | G1 | Only `Send Key`'s LIST waits. | **Keep.** Audio adds no programming command (volume and mute are the proxy's). |
| A76 Wake-on-LAN | H7, K16 | **Forced**: the only network power-on (DOC; FW: `POWR 1` does nothing). | **Keep.** |

### 4.5 Chosen or deferred rows that are not departures

| Row | State | Judgement |
|---|---|---|
| A14 `PULSE_INPUT`, `INPUT_TOGGLE`, `TV_VIDEO` refused | discrete selection is Control4's own preference (C4-DRVGUIDE) | **Keep.** The cost is a silent "next input" button; refusing with a trace is allowed (A9). If K4 shows Director or Navigator sends `PULSE_INPUT` in normal use, stepping through the four inputs in order is a later, free change. |
| A15 `SET_DEFAULT_INPUT` refused | writing the projector's Default Source would change its own behaviour, and no network path to that setting is in the firmware's tables | **Keep.** Forced and owner's rule (Control4 is the source of truth). |
| A42 no IR | owner: never IR | **Keep.** An IR connection can be added later (a connection that changes no count), so the way stays open without a reboot. |
| A43 no mini-app inputs | no app-launch channel is known (R04); the owner's scope puts apps in a later release | **Keep.** Connections can be added later. |

### 4.6 `tv` against `projector`: the difference (the owner asked)

In plain words: both are Control4's own device types for something that
shows a picture. For the `tv` type Control4 documents more: the capability
switches (`has_audio` and the rest), the room's automatic connection of the
device, and a default for which device is a room's video end point. For the
`projector` type it documents a shorter list of commands and nothing else. What
Composer and Navigator draw differently is not documented, and K12 is the
check. Everything below is from Control4's published pages; where they are
silent it says so.

| Aspect | `tv` | `projector` |
|---|---|---|
| Command pages | about 100 in PP `28_tv_proxy_commands/` | about 80 in PP `18_projector_proxy_commands/`: the same family of power, input and mute commands, **not the same volume set**: the projector page has `START_VOL_DOWN` and `SET_VOL_UP` but no `START_VOL_UP`; neither page has `STOP_VOL_UP`, `STOP_VOL_DOWN` or a `SET_VOL_DOWN` (the stop commands exist only for the amplifier, audio-video switch, receiver and satellite receiver proxies) |
| Capability pages | ten (PP `30_tv_capabilities/`), including `has_audio`, `has_discrete_input_select`, `has_discrete_volume_control`, `has_discrete_mute_control`; no tv page lists the up/down volume or toggle mute flags | none |
| Events note | the audio-output note (PP `30.5_tv_proxy_events/_0-HEADER.md`) | none |
| Best practices | auto-binding of the room connection is written for receiver and TV drivers (BP `_2-AUTOBINDINGSANDTVDRIVERS.md`) | not mentioned |
| Room defaults | C4-ROOM: a room's video end point defaults to a television, and a television outranks the first applicable audio device | the page does not mention projectors |
| Snap One's templates | the TV template exists; JumpStart supports TV (R05 section 1.1) | none current |

Reading: `tv` is the only proxy whose capabilities, auto-binding and
end-point defaults are documented, and the driver's own code does not depend
on the choice (`proxy.lua` handles both command sets). That is the reason to
keep `tv`. K12 can overturn it only by showing that `projector` gives
Composer or Navigator something the owner values and costs nothing `tv`
gives. It must run before the first device exists.

## 5. Volume and mute

This section is the only design of audio. It is a recommendation behind a
gate (section 5.6): if the gate fails, v1 ships with D3 whole and the
fallback frame of section 5.6.

### 5.1 What the projector does

| Need | Path | Mark |
|---|---|---|
| A volume step | 4660 `k01sP201` (up) and `k01sP200` (down): Android keys 24 and 25, acknowledged `k01y` while the key is in flight, on the kept connection | FW (R08 R1.2, R3.2); not yet sent on the unit |
| A volume step | PJLink `%2SVOL 1` (up) or `0` (down): no reply, ever; `SVOL ?` also turns the volume down | FW (R08 R2.2); AWOL's own sheet and driver use it (R01, R02) |
| A level, or a level read back | none: `k01sP` plus a value is an empty stub; nothing reads the volume | FW (R08 R1.2, R1.5) |
| Mute, discrete | PJLink `%1AVMT 21` (mute) and `20` (unmute): Android's mute and unmute actions, replied `OK` before the action; the projector stores the code | FW (R04 section 2.1, R08 R2.2); AWOL's own driver sends it (R02) |
| Mute, toggle | 4660 `k01sU009`: Android's volume-mute key, a toggle, acknowledged | FW (R08 R1.2) |
| Mute state read back | `AVMT ?` answers the last code set over PJLink "whatever the remote has done since": a receipt, not the state | FW (R08 R2.3) |
| Steps per range | `ro.config.media_vol_steps` = 100; one index a key | FW for the range, ASSUMED for the step (R08 R1.5) |

The correction to v1's D3, which lists the mute as "only a toggle key would
remain": the firmware has a **discrete** mute on PJLink. It shares one stored
value with the laser blank (`11` and `10`), which is a problem for the blank's
read-back (section 5.5), not a reason to withhold the mute.

### 5.2 What Control4 documents

| Source | What it says (paraphrased) |
|---|---|
| XML `15_common_xml/_33-capabilities.md` | A capabilities example headed as a TV driver's lists the four volume and mute flags (up/down volume, discrete volume, discrete mute, toggle mute) as separate switches. It sets the discrete volume flag True as well, so it shows the flag names, not what Control4 expects of a display that reads nothing back. |
| XML `15_common_xml/_34-connections.md` | The connections example pairs an audio input with the composite video input only (3005, STEREO). Its four HDMI inputs (1001 to 1004) have no audio inputs, `audio_consumer_count` there is 1, the audio output 4000 carries two classes (DIGITAL_OPTICAL and STEREO), and the room connection 7000 carries all three room classes with no condition. |
| PP `19_receiver_capabilities/_19-HASUPDOWNVOLUMECONTROL.md`, `_15-HASTOGGLEMUTECONTROL.md`, `_11-HASDISCRETEMUTECONTROL.md`, `_13-HASDISCRETEVOLUMECONTROL.md` | Each flag is defined alone: steps, toggle mute, discrete mute, discrete level. None says it needs another or needs feedback. These are the receiver's pages: no `tv` page lists the up/down or toggle flags, so **whether the `tv` proxy reads them is undocumented** (K19). |
| PP `30_tv_capabilities/_1-HASAUDIO.md`, `_7-HASDISCRETEMUTECONTROL.md`, `_9-HASDISCRETEVOLUMECONTROL.md` | `has_audio` says the television can produce sound and mentions no end point; the page for discrete mute exists on the TV side. |
| PP `28_tv_proxy_commands/` volume and mute pages (`_13` to `_15`, `_44`, `_45`, `_60`, `_61`, `_80`, `_81`) and PP `18_projector_proxy_commands/` (`_13` to `_15`, `_44`, `_45`, `_59`, `_60`, `_70`) | Commands carry an output binding id and return nothing. Ramps are `START_VOL_UP` and `START_VOL_DOWN` on the TV page, `START_VOL_DOWN` alone on the projector page, `SET_VOL_UP` on both ("begin ramping up", with no down partner). **No page ends a ramp for either proxy**: `STOP_VOL_*` is documented for other proxies only. |
| PP `29_tv_protocol_notifications/_7-MUTECHANGED.md`, `_11-VOLUMELEVELCHANGED.md`; the projector's pages of the same names | Notifications a driver may send; `MUTE_CHANGED` carries `output` (INT) and `MUTE` (BOOL). |
| BP `_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md` | Director sends the commands; a driver receiving one **should send the proper notification for each command received**; notifications for which no command was sent are ignored. The first draft of this review skipped the first half and designed "no `MUTE_CHANGED` at all". |
| BP `_4-OS3NAVIGATORUIANDVOLUMECONTROL.md` | The OS 3 volume slider sends volume adjustments every 750 ms by default; `throttled_vol_ms_rate` changes the rate, and below 200 ms is not recommended. The page does not say what the slider sends to a device that has steps only. |
| C4-ROOM (dealer page, read for the first draft) | A room's audio end point defaults to the first applicable device; a television outranks it, and a receiver outranks a television. The Video Volume and Audio Volume slots let a dealer give volume to a device that is not an end point. The page, as recorded, names no other device that outranks a television and does not mention a television or projector with speakers. |

**Silent**, so a check and not a guess (all in K19, section 10): which mute
command Director sends when a device declares one form or both, and what
Navigator's mute indicator does without a notification; what Navigator and the
OS 3 slider send to a device that declares steps only; **whether a held volume
button ever sends a stop**; what `has_audio` False with audio connections
declared does; whether `has_audio` has any bearing on a room's default end
point; and what the default end point is in a room with a soundbar, a Speaker
Point or a Control4 amplifier (the dealer page names only a receiver as
outranking a television).

### 5.3 The answer

**Yes: Control4's model allows a display to offer steps and mute without a
level or a state read back.** The capability flags are separate; no page read
asks for a read-back; the checklist's A13 (a notification only from the
device's own answer) is met by a display that sends a notification only where
it has one. What v1 added on top (A23, "a control whose effect the driver can
never confirm is not offered") is the checklist's own wording, not a Control4
rule, and it is what makes D3 avoidable. No Control4 page says that Navigator
copes well with a step-only, feedback-less display; that is what the gate
checks. (The first draft called Snap One's own sample driver an IR driver and
a precedent; the pages only say it is a sample TV driver, so it is dropped as
evidence.)

### 5.4 The compliant frame, if the gate passes

Declared in `driver.xml` before the first device exists:

| Capability | v1 now | Audio frame | Why |
|---|---|---|---|
| `has_audio` | False | **True** | The projector has 36 W speakers (DOC). A room without a receiver then has a video audio end point that can take volume (C4-ROOM). With a receiver in the room the receiver outranks the television by Composer's defaults (C4-ROOM), so the house is unchanged: K6 and K19 confirm it on the controller. Soundbar and amplifier rooms are **not** covered by that rule, and K19 reads them. |
| `has_up_down_volume_control` | False | **True** | 4660 steps (FW). Undocumented for the `tv` proxy: K19 shows whether it is honoured. |
| `has_discrete_volume_control` | False | **False** | No level can be set or read (FW). Forced. |
| `has_discrete_mute_control` | False | **True**, unless K19 picks toggle only (below) | `AVMT 21` and `20` (FW), idempotent and safe to retry. |
| `has_toggle_mute_control` | False | **True** | `k01sU009` (FW), written at most once per request, like the standby. |
| `throttled_vol_ms_rate` | not declared | the value H30 measures (never below 200) | Each step is a frame on the kept link with its acknowledgement; the rate must not outrun it (BP `_4`). What the slider sends is K19's. If H30 cannot run, leave it undeclared: 750 ms is the default. |
| `audio_consumer_count`, `audio_provider_count` | 4, 1 | 4, and 2 with 4001 declared now (V53; 1 if K13 or K20 drops it before the first install) | Equal to the connections (A31). **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** `audio_consumer_count` 1 from 2.0 beta 5 (3003 only), in both frames. |

**What the driver does with each proxy command**

| Command | Does | Kind and route | Record |
|---|---|---|---|
| `PULSE_VOL_UP`, `PULSE_VOL_DOWN` | one step | `key`: 4660 `P201` or `P200`, once per request, never repeated after a lost reply | one record per **run** of same-direction steps each within `VOL_BURST_MS` of the last, written when the run ends, with its count ("Volume: 7 steps up accepted"). A fold of this kind is new: it needs the amendment to v1 section 1.2 and AC1 of section 9, finding 13 |
| `START_VOL_UP` (tv only), `START_VOL_DOWN`, `SET_VOL_UP` | a **bounded run** of steps, paced at `VOL_REPEAT_MS` after each acknowledgement, ending at the first of `VOL_HOLD_MAX_MS`, `VOL_HOLD_MAX_STEPS`, a `STOP_VOL_*` if one ever arrives, or an `OFF` | as keys (v1 section 4.11) | one record when the run ends, with its step count |
| `STOP_VOL_UP`, `STOP_VOL_DOWN` | not documented for these proxies; accepted by name (A10) and ends a running ramp if one arrives | | informational (no record) when nothing runs |
| `MUTE_ON`, `MUTE_OFF` | `%1AVMT 21` or `20` through the shared AVMT sequencer (section 5.5) | `absolute` on PJLink; one retry; read-back `AVMT ?` equal to the code just written | **accepted** with `stored` in the detail, never `landed`: the stored code is a receipt of what was set, and no read shows the sound (v1 section 1.2, EP rule 3). Text: "Mute on at 21:02 (the projector stored it; the sound is not read)" |
| `MUTE_TOGGLE` | `k01sU009` once | `toggle`; sent only while the projector is on; never retried | accepted, not confirmed |
| `SET_VOLUME_LEVEL`, tone, balance, loudness | refused | | `unsupported`, "the projector sets volume in steps only" |
| any of the above while the projector is off or starting | refused, as keys are | | `projector_off` or `projector_starting` |

The ramp ends only by the driver's own caps because Control4 documents no
end for these two proxies. `VOL_HOLD_MAX_MS` and `VOL_HOLD_MAX_STEPS` are
built **short** (provisionally 2000 ms and 8 steps, against the 10 s of the
navigation keys: a runaway ramp on the speakers at night is worse than a
menu scrolling too long) and K19 sets them from what Navigator really sends.

The commands carry an output binding id; the projector has one volume, so the
driver accepts the command with any id or none. The audio output 4000 is the
optical output, not the speakers; whether Android's volume reaches the
optical, eARC or Bluetooth output is unknown and the manual says so.

**What it notifies.**

- `VOLUME_LEVEL_CHANGED`: never (no level exists).
- `MUTE_CHANGED { output, MUTE }`: **after a `MUTE_ON` or `MUTE_OFF` the
  driver wrote and read back equal**, for the state it wrote, with the output
  id the command carried (else 4000, the first audio output). This is the
  notification for a command received that BP `_1` asks for. It says what the
  projector stored, not what the sound is; the record says the same.
  Never after `MUTE_TOGGLE` (the result is unknown), never for a mute the
  remote made, never from an outside change. The parameter spelling is the
  tv page's; the pages differ and A13 records it, so K19 logs which one
  Director takes.
- Why not none at all (the first draft): a Navigator mute button that never
  learns it is muted may keep sending the discrete `MUTE_ON` and never
  unmute. If K19 shows that this happens even with the notification, the
  fallback is to declare **toggle only**, so `MUTE_TOGGLE` stays usable blind,
  as it is on a display that reads nothing back.
- This amends AC7 of v1 (section 9, finding 13): "every `ON`, `OFF` and
  `INPUT_CHANGED` follows a read that shows it; `MUTE_CHANGED` follows only a
  discrete mute command that was written and read back equal".

### 5.5 What the frame costs in code

- `pjlink.lua`: build `%1AVMT 21` and `%1AVMT 20`; V23 changes from "the 2x
  and 3x codes are not built" to "21 and 20 only; 31 and 30 never (they blank
  the picture too); `SVOL` still never". `pjlink_spec.lua` (lines 24 and 89
  pin the closed set of AVMT lines and their count) changes with it.
- `k01.lua`: add `vol_up` (`k01sP201`), `vol_down` (`k01sP200`) and
  `mute_key` (`k01sU009`, kind `toggle`) to the frame table **and** to the
  shape rule (`SHAPES` today excludes U009 and the `P` family); the `P` stub
  family with a value and every other volume frame stay in the never-send
  list. `k01_spec.lua` pins the shapes.
- `config.lua`: routes `mute_set`, `mute_read` (PJLink) and `vol_step` (4660
  only: PJLink's `SVOL` never replies, so it is not a second route), and the
  constants `VOL_REPEAT_MS`, `VOL_HOLD_MAX_MS`, `VOL_HOLD_MAX_STEPS` and
  `VOL_BURST_MS`.
- A new `projector/volume.lua` and its spec, wired by `driver.lua`; it owns
  the steps and ramps with their own pacing and leaves `keys.lua` untouched
  (so `keys_spec.lua` line 141, `keys.proxy("PULSE_VOL_UP")` is nil, stays
  true). `proxy.lua` routes the commands of the table above instead of
  refusing them. New audio texts go to a new `projector/texts_audio.lua`
  (`texts.lua` is at 615 lines, over v1 section 4.1's aim; power-timing adds
  `texts_timing.lua` for the same reason).
- **One AVMT sequence at a time.** Mute and the laser blank share the one
  stored value, and both confirm by reading it. A new `projector/avmt.lua` (or
  a lock in `picture.lua` that `volume.lua` calls; `driver.lua` hands the same
  object to both) lets one set-then-read sequence finish before another
  starts; a later one waits in arrival order inside its own window. They are
  **not** coalesced by queue key (a mute must never supersede a queued blank
  or the reverse). Specs: a mute inside a blank's set-to-read-back window and
  a blank inside a mute's, each ending with both records right.
- **`picture.lua`** (the first draft's fix named no place for its record, and
  its unconditional `AVMT 10` replaced the conditional that v1 recommended and
  built, which the owner has not confirmed: his reply 9 said he did not
  understand the question):
  - After `%1AVMT 21` the projector answers `21` to `AVMT ?`, which says
    nothing about the laser. `Picture:note` keeps the last known blank state
    across a 2x code instead of setting it to unknown (today `blanked_of` of a
    2x code is nil and the state is overwritten), and the row shows it as
    "last known".
  - `Toggle` works from a known state (a stored `10`, `11`, `30` or `31`, or
    the in-memory last known state). From an unknown one (a 2x code and no
    in-memory state, as after a Director restart: `awol.seen.blank` only seeds
    variables and is never re-applied, v1 section 3.11) it **refuses** with a
    new reason `blank_unknown` ("the laser state is not known: choose Blank On
    or Off") rather than guessing and possibly blanking a picture the owner
    wanted shown. No new persisted key.
  - `UNBLANK_ON_POWER_ON` stays **conditional**, as recommended and built, not
    confirmed by the owner (v1 Q3, "if it was left blanked"; his reply 9 said he
    did not understand the question): the power-on reads `AVMT ?` and writes one
    `AVMT 10` only when it reads `11` (or `31`). A 2x code writes nothing and
    is logged. Whether a blank can hide behind a stored 2x is what H31 reads;
    only if it can does the owner get the question of Q-G.
- **Transport health.** v1 section 6.2 marks the 4660 server mute after
  `K01_MUTE_LIMIT` unanswered frames, on the premise that v1's frames always
  answer, and a mute server refuses the standby off (`path_unusable`,
  `k01_mute`). The new frames' acknowledgements are FW-only. Their
  `no_reply` is counted **apart** from the power path's evidence (a separate
  counter in `transport.lua`, not feeding `K01_MUTE_LIMIT` until H30 and H31
  record that every step and the mute key are acknowledged). A transport spec
  covers it.
- `texts_reasons.lua`, `texts.lua`: the `volume` reason ("the room's receiver
  or soundbar controls volume") goes; the refusal for a level, `blank_unknown`
  and the new Last Action phrases come. `texts_spec.lua` (line 224) and
  `awol_ltv3500_driver_spec.lua` (line 310) assert the old refusal text and
  change with them.
- The fake (`tests/helpers/fake_projector.lua`, `tools/fakepj/`) already
  models `vol_up`, `vol_down`, `mute` and `avmt_stored`, but with **answers
  that H31 is meant to find out** (the 4660 mute key and `AVMT 21` are one
  `muted`; `AVMT 10` leaves the mute alone). Per the project's rule an unknown
  is a profile switch with a default that a hardware check sets: add
  `mute.shared` (the key and `AVMT` mute are one state or two), `avmt10.unmutes`,
  `volume.reachable_while_muted` and `k01.ack_volume`. The shared scenarios
  (`tests/fixtures/projector_scenarios.json`, `fake_projector.json`) and the
  Python twin change with it.
- **Specs that assert the refusals** and flip with the gate:
  `lifecycle_spec.lua` (the AC1 table, lines 1120 to 1124 and 1171),
  `complaint_spec.lua` (line 1528: volume and mute send nothing),
  `awol_ltv3500_driver_spec.lua` (line 310), `texts_spec.lua` (line 224),
  `pjlink_spec.lua` (24, 89), `k01_spec.lua`; `keys_spec.lua` (141) stays.

### 5.6 Should the speakers be offered as an end point "behind a property"?

**Decision: offer them, gated, and do not put the declaration behind a
property.**

- A property cannot gate a capability. Capabilities are read when the device
  loads and no dynamic-capability notification is documented for `tv` or
  `projector` (A24); changing one is a reboot. A property could only make the
  driver refuse volume commands it has declared, which puts dead controls in
  front of the owner (the checklist's own warning, A23).
- Control4 already has the switch, and it is the dealer's: the room's Video
  Audio End Point and the Volume slots (C4-ROOM). A room with a receiver
  keeps the receiver as the end point by Composer's defaults; a room without
  one gets the projector's speakers. This is the spirit of BP `_1`: the
  dealer selects, the driver does not select rooms or sources by itself.
- **Soundbar and amplifier rooms are the open risk.** The dealer page, as
  recorded, says a receiver outranks a television and says nothing of a
  soundbar, a Speaker Point or a Control4 amplifier. The Documentation tab's
  own second wiring example is the projector with a soundbar on Optical Out
  and says the soundbar is the room's audio end point. With `has_audio` True
  Composer may make the projector that end point, and the dealer page does
  not say whether `has_audio` False avoids it. K19 reads both, in scratch
  rooms with a receiver, a soundbar or Speaker Point and an amplifier,
  with the audio frame and with the fallback frame side by side.

**The frame in both settings** (the fallback is stated now so that it is
tested, not assumed):

| Item | Audio frame | Fallback frame (gate fails) | Evidence |
|---|---|---|---|
| `has_audio`, `has_up_down_volume_control`, both mute flags | True (discrete mute False if K19 picks toggle only) | False | section 5.4 |
| `has_discrete_volume_control` | False | False | forced (FW) |
| Audio inputs 3000 to 3003 | declared | declared (as v1) | the pairing is shown on no Control4 page for HDMI; K13 on **both** frames decides whether 3000 to 3002 stay, because they can never be removed. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** superseded: 2.0 beta 5 removes 3000 to 3002 in both frames (departure D7); 3003 stays |
| Audio output 4000 (DIGITAL_OPTICAL) | declared | declared | XML connections example (4000 with that class) |
| Audio output 4001 (eARC, HDMI class assumed; **the receiver's side of the return path ASSUMED, K20**) | declared now (V53, Q-F's recommendation built; its own question has not been put to him, section 13); dropped at the settling PR if K13 or K20 shows it cannot work; K20 and H30 also record whether the sound returns with CEC off and whether the receiver names eARC or ARC (both ASSUMED; a return that works only with CEC on is a finding for the owner, not something the session enables) | same decision | counts, A31; K13 (the class), K20 (the receiver's side) |
| Room 7000 classes | `VIDEO_SELECTION`, `AUDIO_SELECTION`, `AUDIO_VOLUME` | the same three | BP `_2` and the XML connections example list all three with no condition; only the project's R05 table conditions the audio two on `has_audio`. They can never be added later, so the fallback keeps them and K13 confirms nothing breaks with `has_audio` False |
| `throttled_vol_ms_rate` | H30's value or undeclared | undeclared | BP `_4` |

**The gate.** Declare audio in 1.0 only if all of these hold:

1. **H30**: the 4660 steps move the volume by one index, in order, at a pace
   the link holds, and every step is acknowledged (or the unacknowledged ones
   are counted and understood).
2. **H31**: `AVMT 21` and `20` mute and unmute; the 4660 mute key flips the
   same mute or a different one (recorded either way); `21` leaves the laser
   as it was, or what it does is known.
3. **K19**, in the house's own configuration (a receiver room) and the others:
   (a) the receiver stays the room's audio end point; (b) in a soundbar or
   Speaker Point room and an amplifier room the default end point is known and
   a dealer fix is one click, with the manual's step written; (c) from
   Navigator, a tap on mute then a tap on unmute both work, with
   `MUTE_CHANGED` after each discrete command, and the indicator never blocks
   the opposite command (if it does, declare toggle only and re-run); (d) a
   held volume button either sends a stop or is harmless without one: a 10 s
   hold with no stop moves the volume by at most `VOL_HOLD_MAX_STEPS`; (e) the
   OS 3 slider produces steps the driver can pace, with no backlog; (f) the
   `tv` proxy honours the up/down and toggle flags at all (a missing control
   means the flag is not read, and the audio frame loses its point).
4. **K13**, on both frames: Composer accepts the audio connections and the
   room classes with `has_audio` True and with `has_audio` False.

If any fails, v1 ships on the fallback frame (D3 whole, with its reasons
updated), and audio becomes a later release with one reboot. The result is
recorded in the v1 issue and settles A12, A26, A28 and A29 in the same pull
request that sets the other pending rows.

| Risk | Cover |
|---|---|
| A wrong capability cannot be corrected without a reboot | the gate above, before the first install |
| Composer makes the projector the audio end point in a room that has a receiver | C4-ROOM (receiver outranks television); K19 (a) in the house's configuration |
| ... or in a soundbar or amplifier room | K19 (b); the manual says how to set the end point back |
| Navigator shows controls that behave differently from a receiver's | K19 (c) to (e); the manual says what each does |
| Blind steps drift from the real level; a 0-to-50 move is 50 steps | `throttled_vol_ms_rate` and `VOL_REPEAT_MS` from H30; the manual says the projector reports no level |
| A mute toggle and a mute made with the remote disagree | `MUTE_ON` and `MUTE_OFF` are discrete and win; the toggle says "accepted" |
| Android volume may not reach the optical, eARC or Bluetooth output | H30 asks the owner to listen on the output in use; the manual says what was found |
| CEC system audio could redirect the keys (R08 R1.5, ASSUMED): H30 would then move the **receiver's** volume | H30 begins with the owner reading the projector's CEC setting; with system audio on, the step stops and asks. The owner's rule is that nothing relies on CEC (it does not say CEC is switched off in his house, which is why H30 asks him to read the setting), and the manual already asks for it off |
| Shared `AVMT` slot confuses the blank, or two sequences interleave | section 5.5: one sequencer, `picture.lua`'s known-state rule |
| New frames unanswered mark the 4660 server mute and refuse the standby off | section 5.5: counted apart until H30 and H31 record the acknowledgements |

## 6. D1, D2 and the owner's power-on delay

### 6.1 D1: keep

`OFF` at confirmed silence is the most truthful `OFF` the projector allows,
and the surfaces say what it means (Status, Power State, `IS_ON`, Attention,
the binding status, and the manual's "Off means not answering"). Control4
documents no deadline for any notification and no rule on what Director waits
for (checklist section 4.1, item 1); HOUSE F16 saw `ON` and `SET_INPUT` reach
an AV switch within about 12 ms of each other, so Director did not wait for a
notification before the next command there. Nothing in the sources asks for
more. One refinement: H7 may find a window where the ports answer while the
screen is dark (H7a): the projector would then look on while its picture is
gone, and `OFF` would come later than the picture; v1 section 6.6 already
says what each finding changes.

### 6.2 D2: keep as the v1 constant; the dealer property waits for K10

Sources: BP `_1` (AV commands come from Control4's UI; a driver that does
something outside that should let the dealer select it); FUND
`24_persisting_driver_data/_1-PERSISTINGDRIVERDATA.md` (it names a light's
last power state as an example of data not worth keeping in the project, and a
display's power state is the same kind of runtime state, which is an
inference); [`edge-cases-control4.md`](edge-cases-control4.md) L12 and Q1
(whether Director replays `ON` at start is unknown; K10 is parked until the
owner's next controller reboot).

The guard is not a limit of the projector, so it is the owner's decision, and
he has confirmed it: his reply 4, "yes", to the question whether an `ON` in the
first 30 s after a controller restart, while the projector is off, should be
ignored. That reply is the answer to keep or drop (v1 Q20): keep it. It refuses, with a Last Action, an `ON` that reaches the
driver in the first 30 s after a Director start while the projector is off;
`OFF` and inputs are obeyed. As built it covers **every** wake a request
starts, a `SET_INPUT` that wakes included: `power_seq.lua` `begin_wake` calls
`guarded(it)` for any intent not resumed after an update. That is what makes
the first draft's lone-`SET_INPUT` hold unnecessary (section 9, finding 4).
Its price is a genuine press in those 30 s that does not land, which is the
thing this driver exists to prevent; the window is short (ASSUMED: rooms and
Navigators take about that long to come back after a Director start; K10
would show it) and the refusal says why.

**Verdict: keep it on, as `GUARD_STARTUP_ON` in `config.lua`, and ship no
property now.** The first draft added a LIST property `Start-Up Power-On
Guard`. It is dropped for now: the draft's own argument ("it can be added at
any release, A80, and K10 may show it is unnecessary") is a reason to wait,
BP `_1`'s dealer-selectable rule is written for drivers that choose sources or
rooms and only fits by analogy, and `CLAUDE.md` asks whether a dealer other
than this house would use a new property after the first install, which has no
answer until K10 says whether Director replays anything. If K10 shows it does,
or a dealer who needs it turns up, the property is added in a later release
with no reboot, written for the dealer who would turn it off and when. If K10
instead shows that Director never replays an `ON` at start, the constant would
go false in a later release, and **the owner is told first**, since he approved
the guard (his reply 4; v1 V45).

### 6.3 The power-on delay

> **Superseded 2026-12-03 by `v1-design.md` V33, V38, V39 and V40; the contract
> is `power-timing-design.md` (PT1 to PT4, PTK1, PTK2).** This section reviewed
> a first draft of that contract, and the final one differs from what it
> describes in four places, so read what follows as the review's compliance
> reading only. (1) **Name and scope:** the property is `Power On Delay (s)`
> (0 to 120, default 0, read once at receipt) and it holds **only the proxy
> `ON`** that answers a Control4 `ON` that woke the projector, counted from the
> first contact plus the delay; `IS_ON`, the Power State word and the Powered On
> event **never wait** (V38). The first draft's `Power On Delay`, which this
> section calls "withdrawn" below, is therefore the design that stands, under
> that name, and the scope this section describes (all four held) is the one
> withdrawn. (2) **K18 and the "ship or drop" probe are PTK1 and PTK2** (V39):
> PTK1 tests a late `ON` and a Room Off at N/2 for N = 0, 15, 45 and 90 and the
> property ships only if the Room Off's `OFF` is delivered; PTK2 tests the native
> `<power_delay>` and `<power_command_delay>`. (3) **After a cancelled hold the
> proxy `OFF` follows v1's dedupe on what was told** (sent unless `OFF` was
> already told), so "silence confirmed before the timer fires sends no `OFF`"
> below is superseded (V40). (4) **There is no row A91 for the delay**: A91 is
> now "send the documented notification for each command received" (V36, V54),
> and the delay's verdict stays on A4, A5 and A22. Whether the owner meant
> Powered On to wait too, and which "HDMI switch" he meant, are **open**
> questions (PTQ1 to PTQ3, v1 §13 Q14), not answered by his words.

The owner's words (reply 3): the recommendation, which was to tell Control4
the projector is on at its first answer (the question's wording, not his), "is
ok", "but there needs to be a way to manually set a delay to show power on in
the driver in case there are sequencing issues when powering up other devices
in the chain".

**The contract is `power-timing-design.md`.** It defines one property,
`Power On Report Delay (s)` (RANGED_INTEGER, 0 to 120, default 0, counted from
the first answer), and holds the proxy `ON`, `IS_ON`, the Power State word and
the Powered On event (V33, V34); a pending report is dropped when the evidence
goes (T2); a projector found by the first read gets no delay (V35); an update
or a Director start in the middle of a hold shortens it (E7, written down as
rare). This review defines no second property and no different scope: the
first draft's `Power On Delay` (the proxy `ON` only, everything else
untouched) is withdrawn, and its Q-B is answered by the owner's own words
(**withdrawn: Q-B is open, v1 Q14**, and the banner above says why): the delay
holds what dealer programming can key on (**superseded: V38 narrows the hold to
the proxy `ON`**).

**Compliance verdict.**

- **A4** (never tell Director something that is not true): met, since the
  delay only moves the report later and never earlier, and a pending report is
  cancelled, never sent late, when silence is confirmed, an address changes, a
  stop comes or an `OFF` lands (T1, T2).
- **A5** (no warm-up notification exists for display proxies): the moment that
  counts as on is the driver's, and here the dealer's, which BP `_1` allows as
  a dealer-selectable behaviour.
- **A22** (any order of `ON` and `SET_INPUT`): met; the delay does not touch
  the input sequence.

**What a delay can and cannot do, stated plainly** (the owner, the manual and
the property's tooltip should all say it). Control4's page for `ON` and `OFF`
says the notifications show the power state in Composer and Navigator's device
list and that anything built on the state is the driver's job. Nothing
documented makes Director wait for a display's notification, and HOUSE F16
(for an AV switch) saw `ON`, `CONNECT_OUTPUT` and `SET_INPUT` within about 12
ms, so Director does not wait for it there. So the delay can serve only what
listens to this driver: dealer programming on **Powered On**, `POWER_STATE`,
`IS_ON` and their conditionals, and the device's power display. It **cannot**
make the receiver, an Apple TV or the HDMI chain wait: a dealer whose trouble
is the chain's timing sequences it in Control4 programming (a delay line after
the receiver's power-on). `power-timing-design.md` section 3.2 says the same.
The one element of the chain this driver sequences itself is the projector's
own input switch (its `Input Switch Delay (s)`).

**Hazards the probe must settle** before the property's scope is final (they
extend that contract's K17-style probe, "Notify ON in 15 s"; its number is
among those the coordinator must renumber, section 10; **it is PTK1 and PTK2,
V39**):

1. **Does a delayed `ON` still count?** BP `_1` says notifications nobody
   asked for are ignored, and no page says how late a reply may come. A proxy
   `ON` held up to 120 s may be ignored, leaving the row off. Test a 15 s hold
   and a 90 s hold.
2. **Room Off during a hold.** While the `ON` is held, Director's last notice
   is `OFF`, and Control4 may not send `OFF` to a device it believes off. A
   Room Off inside the hold could leave the projector booting with nothing to
   turn it off: the failure the driver exists to prevent. Test a Room Off
   inside the hold. Until it is known, the default stays 0 and the manual
   warns about any other value.
3. **The documented delay elements.** `<power_command_delay>` and
   `<power_delay>` exist in `<config>` with empty descriptions (XML
   `15_common_xml/_54-powercommanddelay.md`, `_55-powerdelay.md`), and C4-POWER
   mentions two delays only for a device on a controlled outlet. They are
   Control4's own dealer-visible way to say how long Director waits after `ON`
   and cost no frozen property. Add a variant to the probe that declares
   `<power_delay>` with a value and reads what Director does to the next
   command.
4. **Ship or drop.** The probe's result decides whether the property ships at
   all and with which scope. The first draft's "K18, not a gate" is replaced:
   this is a pre-beta check whose answer can remove a property before it is
   frozen (A80). **K18 is superseded by PTK1 and PTK2 (V39).**

**What the build must keep true** (the specs are `power-timing-design.md`
AC11, with two cases made explicit): one authority for "what Control4 was
told" (power's `reported`; the proxy's `last_power` stays a last-sent dedupe
only), and silence confirmed before the timer fires sends **no** `OFF` (the
proxy never had an `ON`); the timer lives in `power_report.lua`, as that
contract names it. **Superseded 2026-12-03:** the specs are PTA1 and PTA2 of
`power-timing-design.md` (AC11 was the first draft's number); the "sends no
`OFF`" case is replaced by V40 (after a cancelled hold the proxy `OFF` follows
v1's dedupe on `told`: sent unless `OFF` was already told, and the first after a
runtime start always goes); and the timer lives in `power_hold.lua`
(`power-timing-design.md` §10.3), not `power_report.lua`.

## 7. Following the address (A59, A77)

**The contract is [`address-follow-design.md`](address-follow-design.md)**
(AF1 to AF28, sections 4 to 8), written for the owner's answer. The first
draft's section 7 was a short rule list; the reviewers showed it thinner than
the owner's edge-cases rule asks and different from the contract on every
point that mattered. It is replaced by the verdict below and a map of where
each of its rules went.

**What the owner's yes covers.** He assumed the driver would discover the
projector's address by itself and said yes to following it. That is now two
things, both designed in the contract: **adoption** (a device added with no
address finds its projector, takes the one unclaimed LTV-3500 Pro that
answers, offers and never picks among several, AF4, AF5) and **following** a
moved projector (AF6 to AF12). The first draft covered following only and left
the first-time case open: the owner should be told that his assumption is true
for a new device, with the dealer's click only where the driver cannot be
sure.

**Compliance verdict.**

- **A59** (the address lives on Connections ▸ Network): designed, pending K3,
  K8, AFK1 and K16, not yet met; AF1 keeps the Network page the only place, the
  read-only `Projector Address` row mirrors it, and the driver never uses an
  address the page does not show.
- **A77** (follow an address change): designed, pending the same checks, not yet
  met; it goes through `C4:SetBindingAddress` under the contract's gates; the
  dealer's typed address wins and **pending is persisted** (AF2, `awol.address`,
  section 5.1), so a restart does not undo a deliberate repoint.
- **A88** (SDDP): not applicable; the driver's own search is the substitute.
- One conditional departure, **AF-D1** (no `NetConnect` after
  `SetBindingAddress`; AF8, v1 V54, `c4-av-guidelines.md` section 7), withdrawn
  if K3g shows the omission matters. A59 and A77 are designed, pending K3, K8,
  AFK1 and K16, not yet met.

**Where the first draft's rules went** (so nothing is lost):

| First-draft rule | In the contract |
|---|---|
| follow only after an identity match | AF7: gates, reads without a digest, then the write, then the ARP confirmation |
| write with `SetBindingAddress` and nothing else | AF1, AF8 (no `NetConnect`, the driver owns every connection) |
| the dealer's typed address wins; remember what was written | AF2 and section 5.1: a **persisted** record, a dealer edit detected by comparing `GetBindingAddress` with it at each read and at every late init (section 5.3), never from `OnNetworkBindingChanged`, which carries no address (API `32_serial_network_device/_28-OnNetworkBindingChanged.md`: its signature is the binding and whether it is bound) |
| follow only when awake, at moments already read | AF6 and section 7.1: a datagram, a search **during the wake** (30 s and 100 s in, AF11), after confirmed silence, at a held mismatch |
| Last Action names old and new | AF16, section 12.5 |
| a hostname is left alone | G4 of section 7.3 |

**What the contract has that the draft lacked:** the caps (3 follows an hour,
6 a day, AF11) and a switch (`Find And Follow Address`, AF13); an undo when
the ARP check disagrees after the write (AF12); the search schedule that makes
"the lease changed while the projector slept" land on the first press (AF11:
the Wake-on-LAN goes by MAC, so the projector boots at its new address, and a
search 30 s and 100 s into the wake finds it); the shared UDP 4352 port
between two devices (AF18, the hub); the fakes' additions (an ARP table by
address, switches for what K3 will show, two instances, section 12.7); and the
persisted key's place in `store.lua` (section 12.3).

**What this review adds to that contract:** nothing to build. For the checks:
K3 asks, among its variants (K3a to K3g, K3r parked with K10), the one the reviewers named, "a
dealer's edit after the driver's own write: which callbacks", and K3d asks
whether a write into an unaddressed binding works at all, which discovery
needs. If K3 shows the write does not stick, the contract's AF10 fallback
applies. `docs/edge-cases-projector.md` A1 and Q1 and `docs/edge-cases-control4.md`
N12 are decided by that file (its section 12.9 adds the pointers).

## 8. The icon (A57, A58)

**The contract is [`icons-design.md`](icons-design.md)** (I1 to I11): pixel
art in two hand-drawn sizes (and, as I11, an optional hand-drawn 64x64 master
for the Navigator sizes, with the K17 gate unchanged), the files, the
`driver.xml` lines, the generator, the Navigator question. This review keeps its
compliance verdict and corrects the first draft in three places.

**The look, as decided 2026-12-03 (the owner, later the same day, 06:33 UTC,
and the coordinator's two rules).** The owner decided three things: the icon
**resembles the film's Voight-Kampff prop very closely**, it is **neo-noir
pixel art**, and he has **accepted the copyright risk** of a close likeness
himself. "Cyberpunk" and "it still conveys a sense of a projector" stand from
his reply 1, which that message did not withdraw. Two lines are the coordinator's,
told to him in chat at 06:33 with no objection since, and are not his words: the
pixels are **hand-authored** (drawn cell by cell, not converted from an image),
and the images carry **no title, lettering or logo**. This replaces the first
draft's "original design" and "evokes".
`icons-design.md` has **already rewritten** its I1, I7 and art rules (O1 to O5)
to say so, and `v1-design.md`'s V35 and V58 carry the record of the change (this
paragraph is a record too); wherever any of them still says the art is original,
never a copy of the prop, or only evokes it, the
owner's decision wins; the art is still the owner's to approve from the
`--inspect` sheet (v1 Q15, open: the drafts sent to him at 09:43 UTC are not
that sheet, and his look gates the release or a follow-up art commit, never the
merge of the first pull request, which carries placeholder art under the final
names and sizes, v1 V55).

**D4, the owner's** (the number `icons-design.md` gave it and v1 and the
checklist keep; this review takes none of its own): A58 asks for simplified art of the device's recognisable
shape in Control4's style (SDK `icon_templates/OS3/README.md`, `OS4/README.md`,
as the checklist cites them). The owner's direction is neo-noir pixel art that
resembles the interrogation device of a film closely and still reads as a
projector: a choice, not a limit of the projector. It meets the
functional rules (recognisable shape, simplified, centred, no photo) and none
of the style, and it does not break what Control4 requires of icon files.

Corrections to the first draft:

1. **What must exist before the first device is the declaration, not the final
   art.** The first draft said the icon is "stamped when a device is created"
   and "the art must be final before the first device". The source it cited
   (the Hue project's `docs/icons-research.md`, verified on the house) says a
   device created under a build that declared the pair follows later changes
   of the file; only a device created before the declaration keeps Composer's
   default. So declare the 16 and 32 px pair, placeholder art allowed, in the
   first build that creates any device anywhere (including a probe in a
   scratch room: the probes' own devices are exactly the case), and the art
   may be replaced by an update afterwards (`icons-design.md` I2).
   **Superseded 2026-12-03 by V55 for the probes:** the pair is declared in the
   first build **of the real driver** that creates a device anywhere (a dev-loop
   scratch device, a beta or the house), and **of the probes only
   `awol_probe_icons` declares it**; `awol_probe_tv`, `awol_probe_projector` and
   the others must not, because they are the control of the Navigator check
   (K17) and a probe's devices do not decide the real driver's icon. The
   parenthesis "including a probe in a scratch room" above is withdrawn.
2. **No film name, only in the artwork.** The first draft said no film title,
   name or mark in any file, file name or text of the driver. That is broader
   than A58 and contradicts the project's own rule that every release's notes
   open with the codename's meaning: the 1.0 codename is "Deckard", and its
   blurb in `.github/codename-notes.json` names the character and his work. The
   rule is: **no film title, mark, logo or lettering in the icon images, their
   file names or any text drawn in them**, and the art is hand-authored (I7's
   "no text" stands; its "original" is replaced by the owner's decision at the
   top of this section: a close likeness of the prop, with the copyright risk
   accepted).
3. **Navigator pictures.** The sizes 70, 90, 300, 512 and 1024 px and the OS 4
   vector come from the SDK's `icon_templates` READMEs, which are not in the
   local reference and which `icons-design.md` re-read only as summaries: they
   are "from the SDK README, unchecked locally". The only local page for
   `display_icons`, the UI Button capabilities page (PP
   `104_ui_button_proxy_capabilities/_1-UIBUTTONCAPABILITIES.md`), lists 300,
   90 and 70 px for drivers that are not media services and documents the
   capability for the UI Button proxy only. `icons-design.md` I4 already holds
   that the Navigator set is not shipped, and `display_icons` not declared,
   until its own Navigator check (proposed K17 there) shows a display proxy
   uses it, since declaring it later costs a reboot. The first draft's Q-E
   (should the icon reach Navigator) is therefore that contract's, and is not
   asked here.

## 9. The pass over what is built

Read: `driver.xml`, `driver.lua`, `proxy.lua`, `surface.lua`, `power.lua`
(where the proxy `ON` is decided), `power_seq.lua`, `k01.lua`, `pjlink.lua`,
`picture.lua`, `config.lua`, `transport.lua`, `dispatch.lua`,
`texts_reasons.lua`, the specs named below and the Documentation tab.
Everything else the checklist marks "Designed" that these files carry matches
its row (checked against the files, not run on a controller): the ids, order
and types of properties, events, variables and conditionals; `sort_order` on
actions, commands and events; variables only in `OnDriverInit` and BOOL as
"1" and "0"; `OnDriverDestroyed` and `OnDriverRemovedFromProject` tearing
down and sending nothing; the password never logged; `<minimum_os_version>`
with the run-time check; the connection ids in their ranges and the counts
equal to them; `suppress_connection_events` on the network ports; the
notifications limited to `ON`, `OFF` and `INPUT_CHANGED`; `C4:SendToProxy`
with a table; one record per command.

| # | Finding | Where | Fix |
|---|---|---|---|
| 1 | The Documentation tab contradicts or lags the owner's answers in five places and omits one: it says the driver does not follow the address (section 2's "A fixed address", line 92; the "moved" Attention row, line 408, which tells the dealer to type the new address; the limit "The address is not followed", line 438), that Control4 is told "on" at the first answer pending Q1 (line 205), and that the device shows Control4's own icon pending Q11 (line 111); and it says nothing of the dealer's report delay | `documentation.html` | each is rewritten, **once for all four contracts, by P17 in PR 2** (v1 V66 and V67; the text comes from `address-follow-design.md` section 12.9, `power-timing-design.md` section 10.5 and `icons-design.md`); remove the PENDING Q1 and Q11 comments with them |
| 2 | The manual says "No volume or mute" and every refusal text says the receiver owns volume (lines 67, 288, 439); and its second wiring example (line 159, projector with a soundbar on Optical Out) says the soundbar is the room's audio end point, which `has_audio` True may contradict | `documentation.html` sections 1, 4, 7, 12; `texts_reasons.lua` | follows the gate of section 5.6: rewrite if audio ships, keep with updated reasons if not; **if audio ships, the soundbar example gains the step "set the room's Audio End Point back to the soundbar if Composer chose the projector"** |
| 3 | `driver.xml` declares audio inputs 3000 to 3003, the optical output 4000 and the room classes `AUDIO_SELECTION` and `AUDIO_VOLUME` while `has_audio` is False. **No Control4 page shows that combination, and none shows the opposite either**: the connections example lists all three room classes with no condition (so does BP `_2`), and pairs audio only for its composite input. Only the project's R05 table conditions the room classes on `has_audio`, so this is "undocumented", not "inconsistent". The classes cannot be added later | `driver.xml` | the audio frame makes it consistent; if the gate fails, the fallback frame keeps all of it and **the fallback probe tests exactly that** (section 5.6, section 10 K13). **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** from 2.0 beta 5 the audio inputs are 3003 alone; the HDMI-class 3000 to 3002 are removed |
| 4 | **A lone `SET_INPUT` while the projector is not ready wakes it.** `proxy.lua` `set_input` calls `power:request_on({ input = id })` for every non-ready state (OFF, UNREACHABLE, WAKING, BOOTING, SHUTTING_DOWN, UNKNOWN). The first draft proposed A92: hold it 5 s and wake only if an `ON` follows, resting on "Director sends `ON` with every selection". That premise was measured for an AV switch only (`edge-cases-control4.md` F16: "never measured for a tv or projector endpoint"; R4 is ASSUMED), and the cases that matter are the ones where it fails: Director believes the projector is on while it sleeps (after the remote or a timer turned it off, since a room ignores unsolicited notifications, BP `_1`; or inside D1's up-to-about-35-second window), so a source pick sends `SET_INPUT` with no `ON`, and the hold would silently drop a real press, the stock driver's failure. The restart case the draft feared is already covered by D2 (section 6.2) | `proxy.lua`, `power.lua`, `power_seq.lua` | **A92 (provisional): keep the wake.** Do not build the hold. K4 gains the case that could justify one (section 10): a scratch room whose probe projector is turned off outside Control4 while Director believes it on, then a source pick, to see whether `ON` accompanies `SET_INPUT` for a display. **If it ever were built**, a revision of this review must first specify it per state (OFF, UNREACHABLE, WAKING with and without an intent, BOOTING, SHUTTING_DOWN, UNKNOWN), give the expiry a record and a reason (`input_held_expired`, in `texts_reasons.lua`) so that AC1's one record per command holds with no gap in the sequence numbers, name the window as a constant K4 sets, and carry specs for either order, each twice, a hold plus `OFF`, and a hold across `DIT_STARTUP` (`complaint_spec.lua`) |
| 5 | `SET_INPUT` reads only the key `INPUT`; the page names the parameter "Input Binding ID" (PP `28_tv_proxy_commands/_55 SETINPUT.md`), with `PREV DEV LIST` and an optional `Output Binding ID`; the checklist records that the real key is unproven (section 4.2, item 3) | `proxy.lua` `param` | match a key after upper-casing it and removing spaces and underscores, against `INPUT` and `INPUTBINDINGID` (so `INPUT`, `Input Binding ID`, `INPUT_BINDING_ID`, `InputBindingID` all work); ignore `PREV DEV LIST` and `Output Binding ID`; cases in `proxy_spec.lua` for each spelling and for none; K4 logs the raw key names |
| 6 | An unknown command, such as `CONNECT_OUTPUT` (seen on an AV switch path, never measured for a display; no tv or projector page documents it, only `DISCONNECT_OUTPUT`), writes a Last Action "Not supported ..." and counts as a command. If Director sends it with every selection it would overwrite the "On: landed" line for the length of a power-on | `proxy.lua` (`LOG_ONLY`) | add `CONNECT_OUTPUT` to `LOG_ONLY` until K4 shows the real set |
| 7 | The proxy `ON` is told at BOOTING, so `IS_ON` is true while Starting. That is honest and documented, but a dealer reading "If IS_ON" may expect ready | `surface.lua`, `driver.xml` | keep; the conditional's statement reads "Projector is on or starting"; the manual says to use `Powered On` for "ready" (it does). `power-timing-design.md` section 5.2 holds `IS_ON` with the report |
| 8 | `OnBindingChanged` would refresh the Inputs row when a dealer binds a source, but a protocol driver gets it only for control-type bindings (API `22_miscellaneous/_23-OnBindingChanged.md`) | `driver.lua` | none: the row is read at start and at each power-on, and the manual says so. Not a defect |
| 9 | The checklist's A28 says discrete mute is not on the TV capability pages, and its section 4.2 item 17 repeats it. PP `30_tv_capabilities/_7-HASDISCRETEMUTECONTROL.md` exists: the missing tv pages are `has_up_down_volume_control` and `has_toggle_mute_control` | `c4-av-guidelines.md` | correct both |
| 10 | The checklist's statuses are still the design-time words ("Designed") and its totals still read 55, 19, 8 and 8; its section 6 says a row becomes Meets when the code and its spec are merged | `c4-av-guidelines.md` | update the rows in the same pull request that settles the pending ones |
| 11 | The two probe packages `awol_probe_tv` and `awol_probe_projector` declare v1's capabilities (`has_audio` False, 4001 counted: `audio_provider_count` 2), so K12 and K13 would test only the fallback frame that section 5.6 says may be replaced, and a probe's capabilities cannot change without a reboot | `tools/probes/*/driver.xml` | change the two to the **audio frame** and add `awol_probe_fallback`, a display probe beside them that keeps `has_audio` False with the same connections, so both settings are tested in one session (one reboot for the whole session; batch it with the other contracts' probes; **superseded 2026-12-03 by V64: probes are new drivers, so installing them needs no controller reboot, and one is needed only if an installed package's capabilities change**) |
| 12 | **Specs assert the refusals audio would remove**, and the shared fixtures and the Python twin carry the same answers | `lifecycle_spec.lua`, `complaint_spec.lua`, `awol_ltv3500_driver_spec.lua`, `texts_spec.lua`, `pjlink_spec.lua`, `k01_spec.lua`, `tests/fixtures/*`, `tools/fakepj/` | listed with their lines in section 5.5; "assertions flip" in the audio pull request |
| 13 | **A run of volume steps as one record, a mute that ends accepted, and `MUTE_CHANGED` after a discrete command** each depart from v1 text: section 1.2 says a plain press makes one record and folds only `ON`/`SET_INPUT` and held keys, AC1 says exactly one new record per command, and AC7 says v1 sends no `MUTE_CHANGED` | `v1-design.md` | amend section 1.2 ("a run of same-direction volume steps within `VOL_BURST_MS` shares one record, written when it ends, carrying the count"), AC1 ("one record per command, or per such run; sequence numbers without a gap, one per run"), AC7 (section 5.4) and V15, V23, section 1.4 and section 3.2 in the audio pull request |
| 14 | The 4660 server is marked mute after `K01_MUTE_LIMIT` unanswered frames, which would count the new, never-sent frames | `transport.lua` | counted apart (section 5.5) |

## 10. Checks added or changed

Numbering continues v1 section 11.5 (H21 to H25, K13 to K16) **where it is
free**; the siblings already took the rest. FP's G9 (`%2SVOL`) is retired: the
volume path is the 4660 step, not PJLink's.

**The ledger the coordinator must resolve** before any of the four documents
is folded (**stale 2026-12-03: `v1-design.md`'s precedence block resolved it,
each sibling keeping its prefix, K17 being the icon check alone, and H30, H31,
K19, A91 and A92 final as this review defines them; the table is kept for
history**):

| Id | Claimed by | Note |
|---|---|---|
| K17 | `power-timing-design.md` (the delay probe, "Notify ON in 15 s"); `address-follow-design.md` (messages between two devices of one driver); `icons-design.md` (the Navigator-icons probe) | three documents, three different checks; each says the coordinator renumbers. This review names them by topic, never by number |
| H26 | `power-timing-design.md` (the IRES read); `address-follow-design.md` (what the projector sends when its address changes) | two different hardware checks |
| V33 to V37 | `power-timing-design.md` (V33 to V42); `address-follow-design.md` section 12.1 (V33 to V37 for the address, its property, its action, the hub, the record) | the two siblings collide with each other |
| D4 | `icons-design.md` proposes it for the icon style | this review agrees; one D4 |
| H30, H31, K19, A91, A92 | this review (provisional) | free in all four documents as written |
| A91, A92 meaning | the first draft used A91 for the delay and A92 for the hold | **redefined**: A91 is "send the documented notification for each command received" (BP `_1`; section 5.4); A92 is "a source command alone while the display is not ready" (keep the wake). The delay's verdict sits on A4, A5, A22 and needs no row |

The new and changed checks of this review:

| # | Check | Settles | Changes the projector? |
|---|---|---|---|
| **H30** (new, replaces FP G9) | The owner first reads the on-screen volume and the projector's CEC setting (with system audio on, stop and ask) and says the room is free. Start in the direction **away from the nearer end**. 4660 `k01sP201` (or `P200`) once, expecting `k01y`; the owner reads the on-screen volume; the opposite step to restore. Then five steps and five opposite on the kept link at the proposed `VOL_REPEAT_MS`, timing each acknowledgement and counting the steps the owner sees; the owner listens on the output the room uses (speakers, optical, eARC). Volume clamps at its ends and cannot be read back, so "restored by the opposite steps" is not enough: the owner reads the level again, and the runner corrects by steps until it matches what he first read | A12, A26, A28, A29; `throttled_vol_ms_rate`, `VOL_REPEAT_MS`; whether every step is acknowledged (the counter of section 5.5) | yes (volume) |
| **H31** (new) | `%1AVMT ?`; `%1AVMT 21`, `%1AVMT ?` (expect `21`), the owner confirms the sound is muted and the picture unchanged; 4660 `k01sU009` once (does it unmute? are the two one mute?); `%1AVMT 20`, `%1AVMT ?` (expect `20`); with the laser blanked by `%1AVMT 11` first, does `21` leave it blanked, and does `%1AVMT 10` afterwards also unmute; once, the owner mutes with the remote and `AVMT ?` is read (R08 R2.3 says it does not follow); each 4660 frame's acknowledgement recorded. **The runner always ends with an explicit `AVMT 20` and `AVMT 10`**, also when a step failed, and the owner confirms sound and picture | A28; section 5.5's picture rule and Q-G; the mute-key counter; G4 and H16 gain "`%1AVMT 10` on a lit laser does nothing visible" | yes (audio, the laser once) |
| **K19** (new) | The audio probe (the audio frame), in scratch rooms: (1) projector alone; (2) with a receiver (the house's configuration); (3) with a soundbar or Speaker Point; (4) with a Control4 amplifier, and the same rooms with the **fallback probe** beside it. For each: what Composer makes the room's video and audio end points, and what a dealer must click to change them. In room 2 Navigator and the device page: what is shown for volume and mute; the commands Navigator sends for a tap, a **hold (does a stop ever come, and how many commands in 10 s)** and the slider, and for mute (names, parameters, spelling, timing), through the probe's `ReceivedFromProxy` log; mute then unmute from a tap with `MUTE_CHANGED` after each discrete command, and whether the indicator blocks the opposite; whether the up/down and toggle flags are honoured by the `tv` proxy | A12, A26, A28, A37; the silent points of section 5.2; section 5.6's gate | no |
| K13 (reworded) | the probes of both frames: can a source's audio reach a receiver or soundbar bound to 4000 and to 4001; does Composer accept the HDMI-class audio inputs 3000 to 3002 and the room classes with `has_audio` True **and** False. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** the HDMI-class half is withdrawn (3000 to 3002 removed in 2.0 beta 5); K13 asks the rest of 3003 and the outputs | V29, A37, A38 | no |
| K12 (extended) | adds: does the room's video end point default to the new device for each proxy | A1, A34; section 4.6 | no |
| K4 (extended) | adds: the spelling of the `SET_INPUT` key; whether `CONNECT_OUTPUT` is ever sent; **the order of `ON` and `SET_INPUT` for a display path, including a scratch room whose probe projector is turned off outside Control4 while Director believes it on, then a source pick** | findings 4, 5, 6; A92 | no |
| K3 (a gate) | the follow is built only if the driver's own `SetBindingAddress` sticks; the variants K3a to K3g (K3r parked with K10) and the unaddressed binding are `address-follow-design.md` section 13.1's | A59, A77 | no |
| The delay probe (the `power-timing-design.md` check, number to be allocated) | gains the four cases of section 6.3: a late `ON` (15 s and 90 s), a Room Off inside the hold, the `<power_delay>` and `<power_command_delay>` variant, and a ship-or-drop decision | A4, A5, A22; V34 | the scratch room, as AC9 |
| H23, H25 | unchanged from v1's text; H25's extension of the first draft is dropped, since `power-timing-design.md`'s readiness timeline owns it | A6 | yes |

> **Superseded 2026-12-03 (V39, V64):** the delay probe row above is **PTK1** (a
> probe property `ON Answer Delay (s)`; N = 0, 15, 45 and 90 with a Room Off at
> N/2) and **PTK2** (the separate probe `awol_probe_powerdelay` with
> `<power_delay>` and `<power_command_delay>`); its "V34" is V33, V38 and V39 in
> v1's numbers.

> **Added 2026-12-03 (V53, v1 §11.5):** **K20**, which this table does not
> have, reads the receiver's side of the eARC output 4001 in Composer (part A)
> plus one look: WS reads the Denon driver's model string and connections (which
> receiver HDMI output is bound to the projector's input) and the owner reads the
> receiver's menu once for the HDMI output set for ARC or eARC, changing
> nothing; it changes nothing on the projector. What it settles is **ASSUMED** in
> this review's other sections until it runs: that a Denon AVR-X2600H supports
> ARC or eARC at all, which of its outputs is the ARC-capable one, and that the
> output feeding the projector is that one. Two further points are **ASSUMED from
> general knowledge**, not checked in the SDK or any Denon document: that
> standard ARC is negotiated over HDMI-CEC (and the owner's rule is that nothing
> relies on CEC), and that the AVR-X2600H may be ARC only and not eARC. **H30**
> gains a sound-return step that confirms it by ear: with the owner starting a
> sound on the projector's own home screen or an app, he says whether it plays
> from the receiver or from the projector's speakers. **K20 and H30 also record
> whether the sound returns with CEC off and whether the receiver's menu or the
> Denon driver's connection names eARC or ARC**; a return that works only with
> CEC on is a finding for the owner, not something the session enables (v1 §11.5
> and V53 win). A 4001 that K13 or K20 shows cannot work is dropped before the
> first install.

## 11. The table

Verdicts: **keep** (as designed), **change** (a change to the contract or the
build), **gate** (changes only if the named check passes), **check** (waits on
a named check, no change expected), **elsewhere** (a sibling contract owns
the design; this review gives the verdict).

| Item | Current status | Verdict | Change |
|---|---|---|---|
| D1 (A4, A21) | departure, forced | keep | none |
| D2 (A3, A72) | departure, owner's | keep as constant | no property now; revisit after K10 (section 6.2) |
| D3 level half (A27, A13, A29) | departure, forced | keep | narrowed to: no level, no volume state reported |
| D3 audio half (A12, A26, A28) | departure, avoidable | **gate** (H30, H31, K19, K13) | declare audio, steps and mute; section 5 |
| D4 icon style (A57, A58) | Q11 answered 2026-12-03 (its own icon); the look awaits his approval (v1 Q15, open) | elsewhere | `icons-design.md`; the declaration in the first build of the real driver that creates a device (V55); no title, lettering or logo in the images (section 8) |
| A1, A34, A46, A60 proxy, class, name, events | pending K12 | keep `tv`, check | none unless K12 overturns it |
| A6 input table | pending H23 | keep | 32 = HDMI 2 is seen; accept the page's key spelling (finding 5) |
| A11 held keys | pending G1 | keep, check | none |
| A19 unsolicited `ON` or `OFF` | pending K5 | keep, check | none |
| A24, A31, A37 audio frame and counts | pending K13 | change (with the gate) | probes first (finding 11), then `driver.xml`; test both frames. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** 3000 to 3002 removed in 2.0 beta 5 without the probes, `audio_consumer_count` 1; A24 and A78 carry departure D7 for that one update |
| A33 transports | pending K12, G1 | keep, check | decide before the first install |
| A38 eARC output 4001 | pending K13 (the class) and K20 (the receiver's side, **ASSUMED**) | change: declared now (V53; Q-F is a recommendation built, not an answer) | declaring it later costs a reboot; K13 settles its class and K20 the receiver's side first, and a 4001 that either shows cannot work is dropped before the first install; K20 and H30 also record whether the sound returns with CEC off and whether the receiver names eARC or ARC (a return that works only with CEC on is a finding for the owner, not something the session enables; v1 §11.5 and V53 win) |
| A40 per-command sockets | pending K1, K14 | keep, check | 6001 may lose TCP 4352 before release only if K1 says so |
| A51 Status texts, binding status | pending K2 | keep, check | none |
| A52 password row | pending K15 | keep, check | read the row at the first install |
| A65 commands | pending G1 | keep, check | `Send Key` LIST by G1 |
| A76 Wake-on-LAN | pending H7, K16 | keep, check | none |
| A59, A77 address | designed, pending K3, K8, AFK1, K16 (first read: designed, follow not used in v1) | elsewhere (owner) | `address-follow-design.md`: adoption and follow, gate K3; conditional departure AF-D1 (no `NetConnect` after `SetBindingAddress`) |
| A14, A15 | designed | keep | none |
| A42, A43 | designed, deferred | keep | none |
| A17, A30, A44, A66, A86, A87, A88, A89 | not applicable | keep | none |
| A4, A5, A22 and the owner's delay | designed | elsewhere | `power-timing-design.md` PT2 and v1's V33, V38, V39; probe cases PTK1 and PTK2 (section 6.3 is superseded; the delay has no A91) |
| New A91 (final, V36 and V54) a notification for each command received | none | add | `MUTE_CHANGED` after a discrete mute written and read back (section 5.4) |
| New A92 (final, V36 and V54) a source command alone while the display is not ready | none (the build wakes) | add, **keep the wake** | K4's case; no hold (finding 4) |
| Room 7000 classes, audio connections against `has_audio` | undocumented combination | change (with the gate) | finding 3, fallback probe |
| `proxy.lua`: `CONNECT_OUTPUT`, key spelling | unhandled | change | findings 5, 6 |
| Picture and mute, one stored value | v1 picture rule | change (with the gate) | section 5.5: one sequencer, conditional unblank kept, `blank_unknown` |
| Documentation tab | contradicts the answers | change (rewritten once by P17, V66, in PR 2) | findings 1, 2 |
| Checklist text | A28 and section 4.2 item 17 wrong; statuses stale | change | findings 9, 10 |
| Probe packages | v1 capabilities, one frame | change | finding 11 |
| Specs and fixtures asserting the refusals | v1 | change (with the gate) | finding 12 |

## 12. Recommended changes, in order

1. **The coordinator allocates the ids once**, across this review and the
   three sibling contracts (section 10's ledger), and the review's provisional
   ones (H30, H31, K19, A91, A92) are replaced in the same pass. Files:
   `docs/v1-design.md` (section 11.5 and the decisions it numbers), and the
   four documents themselves. **Done 2026-12-03:** v1's precedence block
   allocated them, and H30, H31, K19, A91 and A92 stand as this review defines
   them (V36, V54).
2. **Before the hardware session: amend the probes and the session plan.**
   Change the capabilities of `awol_probe_tv` and `awol_probe_projector` to
   section 5.4's audio frame (4001 stays counted, as it is), and add
   `awol_probe_fallback`, a display probe on the fallback frame (`has_audio`
   False, the same connections); reword K13; add K19; add H30 and H31 to `hwcheck.py` (steps in
   part C, with the room free, each restoring what it found as section 10
   says); retire G9; extend K12 and K4 as in section 10; give the delay probe
   its four cases. Declare the icon pair in every probe that creates a device
   (section 8). All probe installs of the four contracts share **one
   controller reboot**. **Both sentences are superseded 2026-12-03:** only
   `awol_probe_icons` declares the icon pair (V55), and probe installs need no
   controller reboot, a reboot being needed only if an installed package's
   capabilities change (V64). Files: `tools/probes/awol_probe_tv/driver.xml`,
   `tools/probes/awol_probe_projector/driver.xml`, the new
   `tools/probes/awol_probe_fallback/driver.xml`, `tools/probes/README.md`, `tools/probes/build.sh`,
   `tools/hwcheck.py` and `tools/tests/test_hwcheck.py`,
   `docs/fake-projector-design.md` (G9 at its lines 105, 455 and 1624),
   `docs/v1-design.md` (section 11.5).
3. **Changes that need no hardware, built now.** Only the two that stand
   alone: the second `SET_INPUT` key spelling and `CONNECT_OUTPUT` in
   `LOG_ONLY` (findings 5 and 6), and the checklist corrections (findings 9
   and 10's text). Files: `src/awol_ltv3500/projector/proxy.lua`,
   `tests/spec/proxy_spec.lua`; `docs/c4-av-guidelines.md`. Not built now:
   the lone-`SET_INPUT` hold (finding 4, A92: waits on K4 and is probably
   never built), and the start-up guard property (section 6.2: waits on K10).
4. **The three sibling contracts build in their own pull requests**, each
   with its own contract, issue and changelog line: `power-timing-design.md`
   (the delay, readiness, the timing row), `address-follow-design.md` (adoption
   and following, behind K3), `icons-design.md` (the declaration and the art).
   This review's requests to them: the four probe cases of section 6.3 for the
   delay (and the property's ship-or-drop decision before it is frozen), the
   K3 variant for a dealer's edit after the driver's write, and the
   declaration before any device exists. **Superseded 2026-12-03 (V59, V61,
   V67): two pull requests, not one per contract.** **PR 1, "frame and
   icons"**, is the one frame commit (the §3 tables of `v1-design.md`,
   `driver.xml`, the ledger fixture and spec, the pinned driver spec, `config.lua`
   at its defaults) plus `icons-design.md`'s files and declaration; it merges
   first (V67; v1 §12.2 gives the order), so that everything after it is cut
   from a main whose ledger is green: PR 2 is branched from the main that PR 1
   leaves. **PR 2** carries the three features
   together: power timing, address, and this review's audio (built dormant, V51),
   with `Closes` for each feature's issue and a line under `## Unreleased` for
   each (the audio line only if the gate passes); the icon's line is P17's, written
   with the others, and rides in PR 2 (v1 V67 is the rule). It is one pull request
   because the files the features share each have one writer (V61) and no agent
   runs git, so no per-feature cut of the history exists; that is an exception
   to `CLAUDE.md`'s one pull request per feature, recorded in PR 2's body with a
   table of feature, agent and files. Each feature still has its own contract
   and issue, and the requests above stand.
5. **At the session, record H30 (with its sound-return step), H31, K19, K13
   (both frames), K20, K4's case, K12 and K3.** Then the audio gate decision,
   in the same pull request that sets the other pending rows. **Superseded
   2026-12-03 (V51, V53, V67):** audio is **built before the session**, dormant
   behind `AUDIO_FRAME` (default false, mirroring the XML's `has_audio`, and the
   ledger checks the two agree), so the session adds no code: the files this
   item used to list for a passing gate (`pjlink.lua`, `k01.lua`, `picture.lua`,
   `proxy.lua`, `transport.lua`, `texts*.lua`, the new `volume.lua`, `avmt.lua`
   and `texts_audio.lua`, the fakes, the specs of section 5.5, the manual's
   markers) are v1 §12.2's wave 1 driver code (P4, P7, P8, P10, P12, P13, P17); the
   audio checks and criteria sit with P14 (H30 and H31), P15 (the K19 probes)
   and P18 (ARA1 to ARA4). **The 4001
   output is not part of the session's decision**: V53 declares it in the frame
   now, and K13 (its class) and K20 (the receiver's side, ASSUMED) can only drop
   it at the settling PR, since a connection can never be removed after the
   first install. If the gate passes, the settling PR sets `has_audio` and the
   volume and mute flags in `driver.xml` (discrete mute False if K19 picks
   toggle only, discrete volume False), `AUDIO_FRAME` true in `config.lua`,
   `throttled_vol_ms_rate` and `VOL_REPEAT_MS` from H30, the ledger rows and the
   manual's markers, and settles the pending audio rows of `docs/v1-design.md`
   (section 1.2, AC1, AC7, section 1.4, V15, V23, section 3.2, section 4.16,
   section 8's D3). If it fails: keep D3 with its reasons updated and the
   fallback frame (`AUDIO_FRAME` false); no code change beyond the texts.
6. **Bring the checklist up to date**: statuses to Meets or the pending
   check, D3 narrowed, D4 added (from `icons-design.md`), A28 and section 4.2
   item 17 corrected, rows A91 and A92 added, the totals recomputed. File:
   `docs/c4-av-guidelines.md`.
7. **Housekeeping the process asks for.** The four new documents (this review
   and the three contracts) go in the index of `docs/README.md`; none is for
   the front page, since design contracts and reviews belong in the index, not
   on the README's Documents line (decide once more with
   `python3 tools/check_links.py --unlinked` after they are tracked). Each
   user-visible item gets a line under `## Unreleased` in `CHANGELOG.md` with
   its issue number: the delay property, the address search and follow, the
   icon, and audio if the gate passes. `CLAUDE.md` (the coordinator's file)
   changes in two places if audio ships: the Scope line "No volume in v1: the
   receiver owns audio in the house" and the Environment text that says audio
   belongs to the receiver. New code goes in new modules rather than the files
   at the 500-line aim (`volume.lua`, `avmt.lua`, `texts_audio.lua` here;
   `power_hold.lua` (`power-timing-design.md` §10.3; the first draft said
   `power_report.lua`) and `address.lua` in the siblings). **Not taken:** the
   reviewer's request to put the `rows.lua` split of `driver.lua` (820 lines)
   into the first work item: this review adds only a few lines of wiring to
   it, the aim is not a check (`tools/lua_limits.py` passes), and the split
   belongs to whichever contract adds the most there. **Superseded 2026-12-03
   by V61 and V62:** the `driver.lua` to `rows.lua` split is taken, as the
   coordinator's step 0 before its wiring.

## 13. Questions only the owner can answer

**Status, 2026-12-03: put to the owner in chat where said below, and none is
answered; he has not replied since his message of 06:33 UTC.** Q-A (volume, as
v1 Q8) was put to him in plain words at 10:08 UTC, asking whether his reply 17
was meant as yes to volume; Q-B (the delay's scope, as v1 Q14 a and b) at 09:29
and again at 10:08. Q-F's own question (should the projector's audio return to
the receiver) has **not** been put in these words; its premise, which Denon
output feeds the projector (v1 Q16 b), was put at 10:08. Q-G (v1 Q19) is **not
yet asked**: it waits for H31. `v1-design.md` decided Q-A (V51: his reply 17,
"fully AV compliant to C4 best practices", is read as yes to volume, built
dormant and declared only if the gate passes) and Q-F (V53: output 4001 is
declared now, the receiver's side of its return path being ASSUMED and read by
K20) without asking (v1 §13.2), so they are **recommendations built,
not answers**, and he can still overrule them. Q-B is **open**, as PTQ2 inside
v1 §13 Q14. Q-G is **open** as v1 Q19, asked only after H31. Q-C, Q-D and Q-E
are withdrawn or not asked.

| # | Question | Recommendation |
|---|---|---|
| Q-A | Offer the projector's speakers as an audio end point in 1.0 (volume steps and mute, nothing read back) if H30, H31, K19 and K13 pass? It changes nothing in the house while the receiver is the end point. **New:** if K19 shows Composer makes the projector the default audio end point in a soundbar or amplifier room, is "one click for the dealer, written in the manual" acceptable? | **Yes, gated**, and yes to the one click. Rooms without a receiver are a configuration the projector allows, and "fully AV compliant" includes volume. If the click is more than one, or the house is affected, ship the fallback frame and keep audio for a later release. |
| Q-B | (First draft: should the delay also hold `Powered On` and `IS_ON`?) | **Not asked in this review; put to him in chat as v1 Q14 (a and b) at 09:29 and 10:08 UTC, no reply, so not answered: open as PTQ2 of `power-timing-design.md` (v1 §13 Q14).** The first revision said it was "answered by V34 and the owner's own words"; that is withdrawn, since his words ask for a delay to "show power on" and V38 only reads that as the proxy `ON`. The build follows the recommendation (Powered On and `IS_ON` never wait). |
| Q-C | (First draft: a lone `SET_INPUT` never wakes?) | **Withdrawn.** Keep the wake; K4 shows whether anything would justify a change, and the owner is asked only then. |
| Q-D | (First draft: ship `Start-Up Power-On Guard`?) | **The property is not asked now.** D2 stays a constant; revisit after K10. (The guard itself, keep or drop, is answered: his reply 4, "yes", kept it; v1 Q20.) |
| Q-E | (First draft: Navigator icons?) | **Not asked here.** `icons-design.md` I4 decides it after its Navigator check. |
| Q-F | The projector's HDMI 2 is its eARC port, and your receiver (an AVR-X2600H, your reply 6) is, as far as we know, what feeds it; whether that receiver output can carry the return is **ASSUMED** and read by K20. Should the projector's own audio (its apps) be able to return to the receiver or a soundbar over eARC? If yes, or if you cannot say, declare the eARC output 4001 now. | **Declare it now.** Leaving it out and adding it later costs a controller reboot (it moves `audio_provider_count` from 1 to 2); declaring it costs one connection nobody has to use. K13 settles its class and K20 the receiver's side before the first install, and a 4001 that either shows cannot work is dropped then (V53). |
| Q-G | Only if H31 shows a blank can hide behind a stored mute code: may a Control4 power-on then write `AVMT 10` unconditionally to be sure the picture is shown? | **Ask only after H31.** Until then the power-on unblank stays what v1 recommended and built, which you have not confirmed (your reply 9 said the laser question was not clear): conditional on reading a blank. |
