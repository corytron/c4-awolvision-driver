# v1 contract: history, hardware session, work split and owner questions

> Archive of `docs/v1-design.md` (cut 2026-12-08, #85): the amendment passes of 2026-12-02 to 2026-12-06, the list of what was superseded in place, section 7.3, section 11.5 (the hardware session of 2026-12-03 and its results), section 12 (the work split), section 13 (the owner's questions and answers). Nothing here is a current decision; where it disagrees with the files linked from [`../v1-design.md`](../v1-design.md), those win. Section and decision numbers are unchanged, so citations stay valid.

## A. The header and the passes

# v1 contract: the AWOL Vision LTV-3500 Pro driver

> **Contract, 2026-12-02, amended 2026-12-03.** (Written as design only: the
> code of version 1 has since been built against the fake projector and
> merged, and the amendments of 2026-12-03 after it; the settling amendment
> (V68), below the sixth pass, is the pull request that follows the hardware
> session.) Every agent that builds
> v1 works against this text; a change goes through the coordinator.
> It is written from the research in [`research/`](../research/00-summary.md),
> the two edge-case notes ([`edge-cases-projector.md`](../edge-cases-projector.md),
> [`edge-cases-control4.md`](../edge-cases-control4.md)), the AV guidelines
> checklist ([`c4-av-guidelines.md`](../c4-av-guidelines.md)) and the fake
> projector's contract ([`fake-projector-design.md`](../fake-projector-design.md)).
> The research issue is #2, the fake projector #8; the v1 issue is #10.
>
> **Corrected in place, 2026-12-02**, after the first build of the modules:
> the record and its history (§1.2, §4.15), the closed list of reasons
> (§4.7), the interfaces as built (§4.2, §4.6–§4.18), the missing rows of
> §6.1, §6.2's mute retry, departure D3, the texts of §10, and the test
> tooling's facts (§11.1). Section and decision numbers are unchanged.
>
> **Amended 2026-12-03**, from the owner's answers of that day (his words are
> recorded in §13) and the four contracts written beside this one
> ([`power-timing-design.md`](../power-timing-design.md),
> [`address-follow-design.md`](../address-follow-design.md),
> [`av-compliance-review.md`](../av-compliance-review.md),
> [`icons-design.md`](../icons-design.md)), whose decisions are folded here once
> (the precedence block below). What changed: new decisions **V33 to V67**
> (§2) and an amendment line on the rows of V2, V4, V7, V8, V11, V15 to V21,
> V23, V25 to V27, V29, V31 and V32; §1.2 and §1.3 (AC1, AC2, AC6 and AC7 amended; PTA1 to
> PTA7, AFA1 to AFA6 and ARA1 to ARA4 added); §1.4 (the non-goals); the
> frame of §3 (§3.1 to §3.6 and §3.11 changed, §3.12 to §3.14 added); §4 (the
> layout and every interface the new work touches, §4.20 to §4.26 new); §5
> (the audio frames, dormant); §6.1, §6.4 and §6.5; §7 (the rows the address
> and the power timing decide); §8 (departures D4 and AF-D1, rows A57 to A59,
> A77, A91 and A92); §9 (step C1); §10 (§10.6 holds the new texts); §11 (the
> fakes, the specs, the checks and the session of §11.5); §12 (a second work
> split, P1 to P18); §13 (the answers and the questions that remain). New
> decisions take the numbers after V32; nothing is renumbered. Nothing had
> met the real projector yet: the hardware session of §11.5 was to run when the
> owner said the room was free (**it has run since: V68**).
>
> **Second pass, 2026-12-03** (the completeness critic's gaps and the first
> writers' open items; **superseded in part by the third pass below** where it
> speaks of the replies, the guard and which questions were asked, and by the
> fifth pass where it says what was put to him). Changed:
> the icon wording follows the owner's later
> decision that the icon closely resembles the film's prop (V35, V55 to V58, D4,
> Q11, Q15, §13.1 answer 1); V38 and Q14 now say "recommended, built that way,
> **open**", V39 gains PTK1's three outcomes with an in-driver fallback, and
> §13.4 puts the delay, the 30 s guard (answered since: third pass) and the
> volume reading to the owner in plain words; PTH2 has a sample and a decision
> rule fixed before the session (V41, §11.5, §9.2 C4), with IRES reads, an owner
> mark and PTH3 promoted to a required step; one rule says when the real driver is first installed and what
> its dev-loop device is (V55, §11.4); one rule gives the frame commit and the
> pull requests (V59, V67, §12.2); `rows.lua` has a writer (V61, V62, P11); the
> test plumbing of the follow and adoption end-to-end has a writer (P13); §6.1
> gains the two UNREACHABLE rows; `PASSTHROUGH` and the receiver's side of the
> eARC output are marked ASSUMED, with checks (K4, K20); the departures are
> explained one by one against "fully AV compliant" (§8); §13.1 traces all
> twenty replies exactly and says which cannot be recovered (**superseded, third
> pass: the list was recovered and every reply is matched by its number**); Q14
> to Q20 are marked **not yet asked** (**superseded, third pass: Q20 is answered,
> by his reply 4; Q14 to Q19 are not yet asked**; **superseded again, fifth pass:
> Q14 to Q16 were put to him in chat, none answered; only Q16 (c), Q17 to Q19 and
> the final Q15 approval are not yet asked**; **corrected, sixth pass: Q16 was put
> in part, §13**).
>
> **Third pass, 2026-12-03** (the verifier's findings, and the numbered list the
> owner was sent, which has been recovered). §13.1 is rebuilt on that list: each of
> his twenty replies is matched **by its number**; nothing is "not recorded" and
> nothing is matched by topic. The numbers settle three things. His reply 4
> answered the 30 s start-up guard (**keep it**: Q20 is answered, and V45, D2, §7.3
> and §8 cite reply 4); reply 12 answered refusing other AWOL lines, which is where
> "not apparent to me why this is needed" belongs; and projector volume (Q8) and
> picture presets (Q13) were never on his list. §13.4 is cut to what is truly open
> (Q14, the Q8 confirmation, Q15, Q16). Also: V39 says that N = 0 is PTK1's
> baseline; V38's source path is spelled out; V65's "nothing waits more than a
> minute" is reworded; the receiver's return path is recorded with CEC off (V53,
> K20, H30); §9.2 says its step ids are not §11.5's; §12.2 gives the Python fake's
> other test files to P13, the probe listener's test to P15 and `README.md` to P17,
> and says when PR 1 merges; the Use This Address row joins the superseded list.
>
> **Fourth pass, 2026-12-03** (the second verifiers' findings, read against the
> owner's numbered list). Changed: his reply 9 is no longer "answered" and the
> laser unblank no longer "approved": Q3 is a **reading**, built as recommended,
> explained again in chat and waiting for his reply (V52, §6.4's
> `UNBLANK_ON_POWER_ON` row, §7.3, Q3, Q19, §13.1 row 9, §13.2); "his rule keeps CEC
> off" is now "his rule is that nothing relies on CEC", and Q16 (a) asks whether it
> is off (V53, H30, K20); §13.3 says what has and has not been relayed; his reply 1
> and PTQ3 are quoted exactly; the receiver's HDMI 2 is credited to his reply 5 and
> his answer to the coordinator's first questions, not reply 6; the state-changing checks wait for him to say the room
> is free; the entries about power-timing's second pass, icons-design (I11, the
> art rules already rewritten), the edge-case marks, the pull requests (two, one
> after the other, the icon's changelog line riding in PR 2), P12, P14 and P17 are
> corrected; power-timing §7.4 is named as the rule for the input constants.
>
> **Fifth pass, 2026-12-03** (the verifiers' findings on the amended documents,
> read against the chat and the owner's numbered list). Changed: **what was
> asked.** The questions this file called "not yet asked" were put to him in chat
> on 2026-12-03 and he has not replied to any: Q14 at 09:29 and 10:08 UTC, the
> icon drafts with "is this the right direction" (Q15, the look) at 09:43, Q8 at
> 10:08, Q3 again, in plain words, at 10:41, and Q16 in part (**the sixth pass
> splits it: what was put and what was only told**). Only Q16 (c), the unasked
> parts of Q16 (a) and (b), Q17, Q18, Q19 and the final approval of the committed
> `--inspect` sheet are still not asked, and nothing moves to "answered" (V35,
> V38, V55, V58, §3's icons row, §7.3, §13). §13.3 says that five things, not four, were relayed at
> 06:22. **Whose words.** Of the icon, only the close likeness, neo-noir pixel art
> and the accepted copyright risk are his; hand-authored pixels and no title or
> logo are the coordinator's two rules, told to him at 06:33 UTC, no objection
> (V35, V58, D4, Q11, §13.1). The guard (D2) and the icon's style (D4) are his
> choices, which the contract records as departures; he was not asked to call
> them exceptions (V45, V54, §8). "His first message" is his answer to the
> coordinator's first questions (§13.1 row 6); "confirmed in §13.4" is "whose
> confirmation is asked in §13.4"; reply 9 is a reading, not an answer (V33).
> **Icons.** The reference sprites and V57's two art fixes are withdrawn with the
> cone-and-eye maps: agent P16 hand-draws placeholder sprites (V55, V57, V67,
> §4.26, §12.2). **Also:** the power-on unblank reads 11 or 31, a blank (V52,
> §7.3, §13.2); `P<n>` is "EP P17" for a case and "agent P17" for a work part
> (Numbering); EP's R7 joins the key; agent P17's README item lists every stale
> statement; V67's remark on `docs/status.md` is brought up to date.
>
> **Sixth pass, 2026-12-03** (the verifiers' findings on the fifth pass, read
> against the chat and the owner's numbered list). Changed: **what was put and
> what was only told.** Q16 (a) and (b) are split (the Q16 row, the introduction of
> §13, §13.1's closing paragraph, §13.4). What Default Source and CEC are set to
> was put at 09:29 and 10:08 UTC; that Default Source be set to HDMI 2 after PTH2
> was announced as a plan at 09:29, never asked and not repeated at 10:08, so it is
> **not yet asked**. Q16 (b) was put at 10:08 as "a look at which Denon output
> feeds the projector"; the question which HDMI output is set for ARC or eARC and
> what the receiver names its connection (K20) was not put in those words and is
> **not yet asked**. The 06:22 message was checked against the chat: discovery
> was relayed in outline, so §13.3's "five things" stands. **Whose words.** His
> 06:33 UTC message decided three things (a very close likeness, neo-noir pixel
> art, the accepted copyright risk); "cyberpunk" and "still conveys a sense of a
> projector" stand from reply 1, which it did not withdraw (V58, §13.1). Reply 9
> is cited in V41 as "his words on delays", the laser question in it being a
> reading; his remark that it was "not apparent" why other AWOL lines are refused
> is no longer a question he "asked", and Q10 says the short version of the proxy
> comparison is what he was told. **One rule for PTH3:** it stays required whatever
> he answers to Q14 (§11.5, Q14). **Landing:** the documents round and the frame
> commit travel in one pull request, the documents commit first, because the
> amended §3 tables leave `ledger_spec.lua` red until the frame commit (V59, V67,
> §12.2). **Also:** the v1 issue is #10; AC9 pastes the Power-On Timing, Last Action
> and Power State rows; I2 and V35 say "of the real driver" (a probe does not
> count, V55); §7.4 and agent P17's row describe the two edge-case notes as they
> are now and §7.4 indexes EP P17, P18, R7 and AU1 to AU8.

> **Settling amendment, 2026-12-03 (V68; issue #30)**, after the hardware
> session of 09:31 to 11:20 EST: the checks of parts B and C ran against the
> real projector (the "Results" of §11.5); part A, the Composer probes, has not
> run. Changed: **the off** gains a confirming OK, which turns the unit off
> in about 6 s instead of the dialog's 23 s countdown (Control4 is told after the
> silence is confirmed, about 20 s after the command with the OK and about 38 s
> without it) (V68, V9, §5.3, §6.1, §6.4,
> §6.6); **the constants** the session measured (§6.4: the wake and boot windows 120 s, the
> boot settle 1 s, the input margin 0); **the pending rows** the H checks settled, each
> marked where it stands (V8 to V13, V16, V18, V19, V24, V32, V38, V39, V41, V42, V44, V52 and the
> status column of §3.4); **the owner's answers of about 09:25 EST** to Q3, Q8,
> Q14 and Q16 (§13, §13.1a), and his choice of the icon (Q15); **the icon**, which is
> now the projector itself as a faceted figurine in its real grey, after four rounds, and
> no longer the film's prop in pixel art (V32, V35, V54, V55, V57, V58, §4.26, D4, A58;
> `icons-design.md` §7.1). Where this paragraph and an earlier pass disagree, this one
> wins. Section and decision numbers are unchanged; the pending rows that name a
> Composer check of part A stay pending.
>
> **Amended 2026-12-06 by #68, the owner's decision** ([`hdmi-audio-design.md`](../hdmi-audio-design.md)). This
> contract stays 1.0's: `awol_projector.c4z`, build 40, keeps the audio inputs 3000 to 3003 and §3 its frame.
> 2.0, from beta 5, declares no audio inputs 3000 to 3002 (an HDMI input carries the picture and the sound in
> one connection) and `audio_consumer_count` 1, removed by an update in place although an update should only
> add connections: departure D7 in [`c4-av-guidelines.md`](../c4-av-guidelines.md). `SET_INPUT` still takes 3000
> to 3002 as HDMI 1 to 3. V29, V53, §3.2 to §3.4, §3.12, §4.10, the §8 rows A6, A31, A35 and A37 and K13 of
> §11.5 carry dated notes; the tables of §3 are left as 1.0's, which the ledger spec reads.

Until 2026-12-03 the hardware had been read, never switched; the session of that
day (§11.5's "Results") has now read and switched it, and what it measured is
marked **measured 2026-12-03** where it settles a row. The Composer checks of part A
have not run. So this contract separates three kinds of statement:

- **Settled**: built tonight as written.
- **Pending**: built tonight behind a **named switch or constant** in
  `src/awol_ltv3500/projector/config.lua` with a stated default; the check
  that settles it is named, and so is what changes if it goes the other way.
- **Left out of release 1 unless settled**: anything that would be frozen
  forever by the first device on the house (a capability, a connection, a
  programming LIST item) and that a check has not settled by then is left
  out, because connections, commands, events and LIST items can be added in
  a later release but never changed or removed (FUND
  `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`).


## B. Superseded in place (2026-12-03)

**Superseded in place** (the marks in the other documents are placed when they
are committed; until then this paragraph is the record):

- `av-compliance-review.md` §6.3, its `Power On Report Delay (s)`, which held
  the proxy `ON`, `IS_ON`, Power State and Powered On (from a first draft of
  `power-timing-design.md`), its check **K18**, and the delay meaning of **A91**;
  **A91** is "send the documented notification for each command received" and
  **A92** is "a source command alone while the display is not ready: keep the
  wake". The property is `Power On Delay (s)`, the checks are PTK1 and PTK2.
- `power-timing-design.md`'s remark that A91 is its PT2.
- `address-follow-design.md` §12.2's property order, replaced by V60's.
- `address-follow-design.md` §12.5's Last Action list, which puts the **Use This
  Address** row among the `cmd = "address"` records that AC1 and AC10 do not count:
  replaced by §1.2 and §10.6 (V37). The click is an **action's** record (`cmd =
  "action"`), written by the action's own path, counted like every other action's
  in AC1 and AC10 and kept in the 50-record history, not in the address ring; only
  the first five rows of that list are address records. That document carries a
  "superseded in part" mark at §12.5, and this paragraph is the record of it.
- `av-compliance-review.md`'s rule that every probe declares the icon pair,
  corrected by V55: only `awol_probe_icons` declares it.
- `icons-design.md`'s "an original design, never a copy" (I7, the wording of O1 to
  O5, §7.3; **already rewritten in `icons-design.md` itself, where I7 and the art
  rules O1 to O5 now say what V58 says, so for that file this entry is the
  record**) and every sentence of any document that says the icon only evokes the
  film's prop (`av-compliance-review.md` §8 correction 2, "evoke, never copy"):
  replaced by V58, the owner's later decision of 2026-12-03 (a close likeness,
  neo-noir pixel art, the copyright risk accepted by him) with the coordinator's
  two rules, hand-authored pixels and no title or logo.
- **V58 itself, V57's description of `tools/make_icons.py` as the generator of the art and §4.26:
  withdrawn the afternoon of 2026-12-03**, with the pixel art, which the owner turned down
  (four rounds, §13.1: pixel art, round 1 product renders, round 2 faceted figurine, round 3
  sculpted figurine; he chose round 2 at 13:05 EST, "go with round 2 icons"). The icon is the
  projector itself, a faceted low-poly figurine in its real grey, drawn by
  `tools/icons/render_device.py` (numpy, run by hand, never by CI) and checked by
  `tools/make_icons.py` (standard library only; `icons-design.md` §7.1, §8, I1 to I11, which
  win for the icon). V68 and the rows it names are the record.
- `address-follow-design.md` AQ4's parenthesis, "the first install's capability
  change needs one [reboot] anyway": withdrawn by V55 and V64. No build of the
  real driver is installed before the frame is settled, so no first install
  changes capabilities and nothing in the order needs a reboot.
- Ownership and tables: the work-split tables of `icons-design.md` §11,
  `power-timing-design.md` §10.11 and `address-follow-design.md` §14 (**§12.2
  wins**); `power-timing-design.md` §10.9 and §10.10 (**PTH1 is C0 of part C**, not
  B4; PTK1's N is 0, 15, 45 and 90; C13 runs four cycles; PTH3 is required; the
  timelines carry IRES reads and the owner's marks; C10b exists; both sections
  were brought into line with §11.5 in the second pass, and where they still
  differ, §11.5 and V41 win) and its §11, which now carries an OPEN banner
  (PTQ1 to PTQ3 are open: Q14 and V39 state them; they were put to him in chat on
  2026-12-03, no reply, and none is answered); `edge-cases-control4.md` F28 and §11 item 6 and
  `av-compliance-review.md` §3 (the icon pair is declared in the first build of
  the real driver installed anywhere, and among the probes only
  `awol_probe_icons` declares it). No brief of §12.2 points an agent at one of
  these superseded tables without saying that this file wins.


### 7.3 The owner questions of the edge-case notes

| Question | Recommendation | Until the owner answers |
| --- | --- | --- |
| `EP` Q1 follow a new address automatically? | **Answered 2026-12-03 (owner, answer 11): yes, guarded** (V46, `address-follow-design.md`); the automatic writes run only on measured controller software, and until K3 has run the build searches, lists and offers | the flags are off until K3 (V46) |
| `EP` Q2 turned on outside Control4 while the room is off | report only | report only |
| `EP` Q3 IR power-on after a failed wake | no IR in v1; plan an IR binding as an added connection if H7 shows a standby Wake-on-LAN cannot undo | no IR. **Answered 2026-12-03 (owner, answer 8): the goal is never to use IR**; the only emitter near the projector is on a satellite EA3 controller; decided only if H7 shows network power-on impossible (**H7 of 2026-12-03 shows it possible**: Wake-on-LAN wakes the unit from every off, so no IR is planned). |
| `EP` Q4 laser on after a Control4 power-on | yes, once, inside the sequence (`AVMT ?` = `11` or `31`, a blank, then `AVMT 10`) | `UNBLANK_ON_POWER_ON` true. **Answered 2026-12-03, about 09:25 EST: yes (§13.1a, V68; `UNBLANK_ON_POWER_ON` stays true).** The history, kept: his reply 9 (2026-12-03) had said he did not understand the question; his words said the laser goes on when a video zone is invoked, and Control4's orchestration powers the chain; it was read as keep `UNBLANK_ON_POWER_ON` true (the recommendation, built that way), explained again in chat at 06:22 and put again in plain words at 10:41 UTC, and confirmed by him at about 09:25 EST. |
| `EP` Q5 power-off by full shutdown | H7 decided (§6.6, V68): `standby` with the confirming OK; both offs wake, and the dealer setting is still not shipped (V24) | `standby` |
| `EP` Q6 another AWOL line at the address | refuse in v1 | refused. **Answered 2026-12-03 (owner, answer 12): yes**, "sure thats fine"; he remarked that it was not apparent why, and was told that another line is a different platform with a different command set. |
| `EC` Q1 Director restart replaying `ON` | never wake a sleeping projector from an `ON` in the first 30 s after a Director start; obey `OFF` and inputs | guard on (V31). **Answered 2026-12-03 (owner, answer 4): yes, keep it** (V45; the same reply answers Q5 and Q20 of §13); the manual says why in plain words and K10 may retire the guard, with him told first. |
| `EC` Q2 resume a pending `ON` across an update | yes, until its deadline | resume. **Answered 2026-12-03 (owner, answer 10): yes**, a very rare case; his answer 20 adds that only an `ON` resumes (V20). |
| `EC` Q3 the cutover sitting and per-test disarming | §9; each needs the room free | as §9 |
| `EC` Q4 a projector found on after a controller start | one event, Turned On Outside Control4, the cause in Last Action | that |


### 11.5 The hardware session of 2026-12-03

Checks this contract adds:

| # | Check | Settles | Changes the projector? |
| --- | --- | --- | --- |
| H21 | 4660 connections: five connect-and-close cycles a second apart, then `FP` C13 (a connection that stays open after an unmatched line); then one connection kept idle 5 minutes and C13's line on it (replaces H6, which needed a query) | V6 | no |
| H22 | optional: the SDR picture-mode command `k01s\00n` for n = the current mode (read from the menu first), the owner reads the mode; restore | V14 (later release) | yes |
| H23 | `%1INPT 32`, `33`, `34` in turn, about 5 s each, the owner reads the source name shown; back to the receiver's input | §3.4 | yes **(32 is HDMI 2 on this unit, seen; 31, 33 and 34 remain.)** |
| H24 | 4660 `k01sB024`, `%1INPT ?`, then `k01sB014` (or the receiver's input) and `%1INPT ?` | V7 (4660 inputs and their read-back) | yes |
| H25 | the dress rehearsal: from the VM, the driver's own sequence in C13's four cycles (off by the path H7 chose, Wake-on-LAN burst, readiness, input with read-back), timing each phase | §6.1 constants | yes |
| K13 | the probes of **both** audio frames (`awol_probe_tv`/`awol_probe_projector` and `awol_probe_fallback`): can a source's audio reach a receiver or soundbar bound to 4000 and to 4001 (class `HDMI` assumed); does Composer accept the HDMI-class audio inputs 3000–3002 and the room classes with `has_audio` True **and** False. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](../hdmi-audio-design.md)):** the HDMI-class half is withdrawn, since 2.0 beta 5 removes 3000 to 3002 | V29, V53 | no (scratch room) |
| K14 | probe `awol_probe_net` against a listener on the VM: `Write`, `ReadUntil` with a function, `Close` inside `OnRead` (the VM times the FIN), `OnError` codes for a refused port and for a silent address, `Option("nodelay")`, two writes a second apart arriving as two segments | V4, `CLOSE_FROM_TIMER`, `CONNECT_MS` | no |
| K15 | in the probe: `C4:GetSupportedDigests()` lists MD5; `C4:Hash("MD5", "", {return_encoding = "HEX"})` gives RFC 1321's empty digest | V22 | no |
| K16 | in the probe: `C4:SendWOL(<fake MAC>, 8096)` reaches the VM's listener with the 102-byte packet; `C4:SendBroadcast("%2SRCH\r", 4352)` reaches the VM | §5.5, §5.6 | no (a broadcast the projector also answers: a read) **A hard dependency of every search (V50):** if it fails the ladder and T2 to T5 are off and discovery rests on the passive `%2LKUP`. |
| PTH1 | `%2IRES ?` read from the VM with the picture on HDMI 2, **at the start of part C** (room free, owner watching the screen): once first (does the call draw a banner or flash anything? if so the step stops), then twice more 30 s apart, each beside `%1INPT ?` (expect `32`). **Its verdict gates every other IRES read of the session:** if the read drew nothing and answered within `REPLY_MS`, `%2IRES ?` joins PTH2's timelines and the no-signal reads of C4 and C13; if it drew anything or failed, no further IRES read is made anywhere | what a read does to the picture; the positive form (V44) | no change expected; the side effect of the read is unmeasured, so the first read is watched |
| PTH2 | after each wake of C8, C9 and C10, 60 s of `%1INPT ?` every 2 s, `%1AVMT ?` every 10 s and, if PTH1 found the IRES read harmless, `%2IRES ?` every 5 s, nothing else; **the sample**: C13 (one observation cycle, then three earliest-set cycles after 31 s, 5 min and a random gap between the two in standby, sets at least 5 s apart, a hold read for 15 s) and C10b (one earliest-set cycle on the cold path); **the owner's marks**: a keypress at `picture visible` and one at `laser lit`, stamped by `hwcheck` on the same clock as the reads; the decision rule is V41's, fixed before the session, and the cutover's `Power-On Timing` rows add samples (§9.2 C4) | `BOOT_SETTLE_MS`, `TVAPP_EVIDENCE`, `TVAPP_CONFIRMS` by V41's rule; `INPUT_AFTER_READY_MS`, `INPUT_TRIES_ON`, `INPUT_WINDOW_ON_MS`, `INPUT_RETRY_GAP_MS`, `INPUT_HOLD_MS` by the rules of power-timing §7.4 over the same four boots (the rule for these constants, V41 winning where they differ); the maximum of `Input Switch Delay (s)` (§6.4); whether a landing is ever reverted (V43) | yes |
| PTH3 | **required, promoted from optional, step C13b:** the receiver's output away for a minute and back (WS or the owner switches it), `%2IRES ?` and `%1INPT ?` every 10 s, recovery reads every 2 s, one re-select only after 30 s without the input, the owner's mark at `picture visible` | the no-signal form and PT10; the answer to "is a picture actually up" when the receiver's output is the trouble; the gate of power-timing §4.6 for any later signal look, which cannot open without it. **It stays required whatever he answers to Q14** (V44 promoted it for more than his reading of "an HDMI switch": it is the only no-signal-form evidence and the gate for any later IRES look) | yes |
| PTK1 | Composer, an extension of K4 and after it: in a scratch room with the probe as the Video End Point and at least two other devices on the path logging timestamps, the probe answers a Director-sent `ON` after N s (its property `ON Answer Delay (s)`; N = 0, 15, 45 and 90); then a Room Off at N/2: does the probe, and do the others, receive an `OFF`? Record Navigator Watch, the Devices row, room variables 1000 and 1010, a throwaway programming line, and whether any other device or the room's state or variables move with N | whether `Power On Delay (s)` ships and which of the three outcomes of V39's table applies; the maximum of 120 (§6.4); PE5; the manual's Sequencing wording | no (scratch room) |
| PTK2 | Composer, `awol_probe_powerdelay`: `<power_delay>` and `<power_command_delay>` N = 10 in `<config>`: does Composer show a setting, does Director space `SET_INPUT` or later commands after `ON` by N s, does adding the elements to an installed probe ask for a restart | whether `Input Switch Delay (s)` stays, is replaced by the native element or is documented as an addition; **before the first install** (V39) | no (scratch room) |
| AFK1 | Composer, two devices of `awol_probe_tv`: `SendToDevice` between two devices of one file (a: arrival, b: the reply, c: a send during late init and the receive side's deferral, d: a send from `OnDriverDestroyed`, e: twenty sends in a second; undeclared command names), sent to every id K8 returns | `SHARE_UDP`, `WHO_WAIT_MS`, `SETTLE_MAX_MS` (V49) | no |
| K3 (strengthened) | a to g and r, on `awol_probe_net` **and** on the proxy-shaped `awol_probe_tv`: a what an edit sends and whether it always sends; b a write on an addressed binding and whether `GetDeviceMAC` tracks it at `ARP_LAG_MS` (and is nil for an address with no host); c survival of an update; d an unaddressed binding, clearing and the write-clear-write cycle; e Composer's stale copy (the long saves ride with K3r); f a dynamic binding for ARP-before-write (parked); g the cost of omitting `NetConnect`; r a Director restart or boot (parked with K10) | `ADDRESS_ADOPT`, `ADDRESS_FOLLOW`, `MEASURED_OS` (both shapes agree), `WRITE_SURVIVES`, `REVERT_MS`, `ARP_LAG_MS`, AF-D1 (V46, V48) | no |
| K8 and K9 (strengthened) | K8: list this driver's devices by both file-name spellings and `GetDriverFileName`, `GetDevices` and `GetDevicesByC4iName` whole, `GetBindingsByDevice` and `GetNetworkBindingsByDevice` for each id; K9a a second bind on a taken port, K9b `DestroyServer` freeing a UDP port, K9c a datagram arriving whole | AF3's routes, `SHARE_UDP`, `HUB_RETRY_MS` | no |
| AFH1 | hardware, optional, the owner at the projector's network menu, room free: a static address and back to DHCP with a 10 s cable pull (shared with H11); the VM records `%2LKUP` from the new address and `%2POWR=1`; plus a wake with a changed address and a search 30 s and 100 s in | FW1, FW2, FW23, FW30, `FOLLOW_WAKE_SEARCH_MS`, the fake's `udp.lkup_on_address_change` | yes (the projector's address and back) |
| AFC1 | conformance, read-only, `tools/fakepj/conformance.py`, after C12: one broadcast `%2SRCH` on the real segment, 12 s of every `%2ACKN` with ports, delay and MAC case | the broadcast path and how many other devices answer (not the controller's `SendBroadcast`, that is K16) | no (a read every PJLink device on the segment answers) |
| H30 | hardware, volume: the owner first reads the on-screen volume and the projector's CEC setting (stop and ask if system audio is on); `k01sP201` or `P200` once expecting `k01y`, the owner reads the screen, the opposite step; then five and five at `VOL_REPEAT_MS` timing each acknowledgement; the owner listens on the output in use; restore by steps until the owner's readout matches what he first read; **then, with the owner starting a sound on the projector's own home screen or an app, he says whether it plays from the receiver (the eARC return of 4001, V53) or from the projector's speakers, with CEC off on the projector and on the receiver for this step (his rule is that nothing relies on CEC; whether it is already off is Q16 (a)), and the answer is recorded either way (a return that works only with CEC on is not enabled by the session; it goes to the issue)** | `VOL_REPEAT_MS`, `throttled_vol_ms_rate`, ARA4's counter, A12, A26, A28, A29; V53's return path (with K20) | yes (volume) |
| H31 | hardware, mute: `%1AVMT ?`; `21` then `?` (expect `21`), the owner confirms the sound is muted and the picture unchanged; 4660 `k01sU009` once (one mute or two?); `20` then `?`; with the laser blanked by `11` first, does `21` leave it blanked and does `10` also unmute; once, the owner mutes with the remote and `AVMT ?` is read; every frame's acknowledgement; **always ends with explicit `AVMT 20` and `AVMT 10`** | the picture rule, Q19, the mute-key counter, G4, H16 | yes (the sound, the laser once) |
| K19 | Composer, the audio probe against `awol_probe_fallback` in four scratch rooms (projector alone, with a receiver (the house), with a soundbar or Speaker Point, with a Control4 amplifier): the default audio and video end points and the dealer clicks to change them; Navigator's commands for a tap, a hold (does a stop ever come, how many commands in 10 s), the slider and mute (names, parameters, timing); `MUTE_CHANGED` after each discrete command and whether the indicator blocks the opposite; whether the tv proxy honours the up/down and toggle flags | the audio gate, `AUDIO_DISCRETE_MUTE`, the ramp bounds, `VOL_BURST_MS` (V51) | no |
| K17 | Composer, `awol_probe_icons` beside the two K12 probes: the tree icon, the List View tile type, the Items pane, the Navigator picture, an update in place with an inverted palette | whether the pair shows for a tv proxy, whether Navigator uses the `experience_*` files, the `navigator_display_option` reboot (V56) | no |
| K20 | Composer, part A, and one look: WS reads the Denon driver's model string and connections (which receiver HDMI output is bound to the projector's input); the owner reads the receiver's menu once for the HDMI output set for ARC or eARC, no change; **it also records two things taken from general knowledge, not checked in the SDK or in any Denon document**: whether the receiver's menu or the Denon driver's connection names its HDMI as eARC or as ARC only, and (with H30) whether the sound returns with CEC off on the projector and on the receiver (his rule is that nothing relies on CEC); H30's sound-return step confirms it by ear | V53: whether a Denon AVR-X2600H supports ARC or eARC, which of its outputs is the ARC-capable one, and that the one feeding the projector is that one (all ASSUMED); that ARC needs CEC (ASSUMED: standard ARC is negotiated over CEC, and his rule is that nothing relies on CEC, which does not say it is switched off: Q16 (a)) and that this model has eARC at all (ASSUMED); whether 4001 stays | no (reads) |
| K4 and K12 (extended) | K4 adds the `SET_INPUT` key spelling, whether `CONNECT_OUTPUT` is sent, whether `PASSTHROUGH` is ever sent to a `tv` device (§4.16), and the order of `ON` and `SET_INPUT` for a display path, including a scratch room whose probe projector is turned off outside Control4 while Director believes it on, then a source pick; K12 adds the room's default video end point for each proxy | A92, V45, A1, A34 | no |

**Still pending after 2026-12-03 (V68):** all of part A (K1, K2, K14, K15, K5, K6, K7, K10 (parked to
the owner's next controller reboot), K12, K13, K16, K17, K19, K20, the lettered steps of K3, K8, K9, PTK1,
PTK2, AFK1), C12b, C14, H31, and in part G1 (the key list: Up, Down, Left, Right and Menu) and H23 (the port
labels of 33 and 34). H7, H15, H16, H21, G2, G4, G6, G7, PTH1 to PTH3, K11 (B2) and the menu read (H18)
are settled (the "Results" below). The first update after the first install checks that the new properties read as empty or at their defaults and notes whether "Restart Director?" appears (PE3, ASSUMED not).
Moot after `08`: H1 and H5 (no 4660 query exists; G6 covers merged frames); `FP`'s
G9 is retired (the volume path is the 4660 step, H30). Not in this session: H14 (Q7), H10, H11, H17,
H12 and H13 (the owner's menu; optional at the end); H19 is C13b (PTH3, required).

**Order.** Part A touches only the controller; part B only reads the
projector; part C switches it, with the room free. Every probe package is a
throwaway driver with its own file name, in a scratch room, deleted
afterwards (**amended 2026-12-03, V64:** probes are new drivers, so installing
them needs no controller reboot; build every variant before installing any;
K3r, K3e's long saves and K10 ride with the owner's next reboot); WS backs the project up first and compares item counts after
(`EC` §12). The VM's steps run with `tools/hwcheck.py` (§12, agent I; §12.2, P14),
which refuses any line outside the step's allow-list, keeps the house rule on
4352 (open, one line, read, close), and records transcripts with
placeholders.

| # | Step | The projector visibly does | Time | Restored by |
| --- | --- | --- | --- | --- |
| A1 | K7: read the stock device (Connections, Network Tools, properties, scripts); **K20**: WS reads the Denon driver's model string and connections | nothing | 8 min | read-only |
| A2 | `awol_probe_net`: K1, K2, K14, K3a to K3g, K9a to K9c, K15, K16, AFK1 where it fits | nothing | 40 min (estimate) | probe deleted |
| A3 | `awol_probe_tv`, `awol_probe_projector`, `awol_probe_fallback`, `awol_probe_icons` and `awol_probe_powerdelay` in scratch rooms: K12, K4, then PTK1 and PTK2 (PTK1 cannot run before K4), K5, K6, K13 on both frames, K17, K19, K8 and AFK1 with two tv devices, K3 also on `awol_probe_tv`'s binding 6001; Navigator looked at | nothing | about 90 min (estimate) | probes and scratch rooms deleted |
| B1 | H4 first half: ten `%1POWR ?` 30 s apart, greeting times, the stock device armed | nothing | 5 min | read-only |
| B2 | K11: WS clears the stock device's address, IP and MAC properties; three greetings a minute apart | nothing (the room loses the stock driver until C-end) | 4 min | re-armed at C-end |
| B3 | `FP` C1–C14 (`tools/fakepj.py conform --target real`) with **AFC1** after C12, H2, H3 (C12), H20, H21; the owner reads H18's menu items (Default Source, CEC) and, on the receiver, the HDMI output set for ARC or eARC (K20; nothing changed) | nothing | 20 min | read-only |
| C0 | **PTH1**: `%2IRES ?` with the room free and the owner watching the screen; the first read is announced, and the step stops if it draws anything; **the verdict is recorded first (harmless or not), because it gates every later IRES read** | nothing expected | 2 min | read-only |
| C1 | `FP` G1: `%2RCNC 7` (settings opens), `%1RCNC 5` (back), `%2RCNC 9` | the settings screen opens and closes | 10 s | the back key |
| C2 | `FP` G6: `k01sU008` (settings), then `U008` + `U007` in one write (nothing), `U008` split over two writes (nothing), then `k01sU007` | settings opens and closes | 15 s | `k01sU007` |
| C3 | `FP` G2 and G3: `%2RCNC 8` (home), `%1INPT ?` (`ERR3`), `%1INPT 3x` back; the same input again in both classes | the home screen for a few seconds, then the receiver's picture | 15 s | `INPT` to the input found first |
| C4 | H15, H23, H24; **if PTH1 found IRES harmless, one `%2IRES ?` beside the `%1INPT ?` on each no-signal screen** | the home screen, then each input for about 5 s (no-signal screens), then the receiver's picture | 1 min | `INPT` back |
| C5 | `FP` G4: `%1AVMT 11`, `%1AVMT ?`, `%1AVMT 10`, `%1AVMT ?`; a source change while blanked | the picture goes dark for 5 s, twice | 30 s | `%1AVMT 10` |
| C5a | **H30** (volume), after C5; the owner reads the volume and the CEC setting first; **ends with the sound-return step** (V53) | the on-screen volume moves by steps | 8 min | steps until the owner's readout matches |
| C5b | **H31** (mute), after H30; always ends with explicit `AVMT 20` and `AVMT 10` | the sound mutes, the picture does not | 3 min | `%1AVMT 20`, `%1AVMT 10` |
| C6 | `FP` G5 (optional): `k01sA000` once | nothing expected (`08` R1.3) | 10 s | per what it did |
| C7 | H9: a wake burst while on | nothing | 10 s | — |
| C8 | H7 (a): the owner's remote power key; 3 minutes of ping, 4352 and 4660 every 5 s; then a wake burst until the ports answer; H7a noted; **then PTH2's 60 s timeline** (`INPT ?` every 2 s, `AVMT ?` every 10 s, `IRES ?` every 5 s if PTH1 allowed it; the owner's marks `picture visible` and `laser lit`) | standby, then the boot | about 8 min | the wake (or the remote) |
| C9 | H7 (b): 4660 `Power_Off`, as C8, with the timeline; H8 only if C8 or C9 found a dark window | as C8 | about 7 min | as C8 |
| C10 | H7 (c): `%1POWR 0`, as C8, with the timeline; if no wake in 3 minutes, the owner's remote | a full shutdown, then a cold boot | about 9 min | the wake or the remote |
| C10b | **PTH2's cold earliest-set boot** (S4): `%1POWR 0` as in C10, a wake burst (or the owner's remote if C10 showed no wake from this off), and at the first PJLink answer the earliest set of C13's cycle 2; skipped, with the reason written down, only if C10 showed that no wake from this off exists and the owner's remote is the only way back | a full shutdown, a cold boot, a no-signal screen, the receiver's picture | about 9 min | ends on, the input found first |
| C11 | H16: `%1AVMT 11`, the off chosen from C8–C10, a wake, then `%1AVMT ?` and a look | dark, standby, boot; lit or not | about 4 min | `%1AVMT 10` |
| C12 | `FP` G7: the owner points the PJLink remote IP at the VM; a standby and wake and one input change, UDP captured on the VM | standby, boot, an input change | about 5 min | the owner sets the remote IP back to the controller |
| C12b | optional: **AFH1** (the owner at the projector's network menu: a static address and back, the cable out for 10 s, shared with H11) | the network drops for 10 s | about 5 min | DHCP set back, the remote IP checked |
| C13 | H25 with **PTH2**: the dress rehearsal, **four cycles**: 1 observation (nothing sent), then 2a, 2b and 2c, the earliest switch after **31 s, 5 min and a random gap** in standby (S1 to S3 of V41); the owner's marks in every cycle; if PTH1 allowed it, one `%2IRES ?` on the other input's no-signal screen of each cycle 2 | off, boot, the receiver's picture (cycle 1); off, boot, a no-signal screen of the other input for a few seconds, then the receiver's picture (each cycle 2) | about 30 min | ends on, the input found first |
| C13b | **PTH3** (promoted from optional): the receiver's output away for a minute and back, with H19's reads as PTH3 says | the picture leaves for a minute and returns | about 4 min | the receiver's output back; `INPT` to the input found first |
| C14 | optional: H13 (PJLink off and on in the menu), H12 (Wake-on-LAN off, a standby and a wake, on again), H22; H19 is no longer here, it is C13b | as each says | as time allows | as each says |
| C-end | WS re-arms the stock device (the three values Set back); one greeting from the VM to see the hold return | nothing | 3 min | — |

Findings go to the issues as comments (placeholders only); `FP` §8.5 then
updates the fixture's defaults; the coordinator sets `config.lua`, the PENDING
rows of §2 and §3 and the manual's markers in **one** pull request (the settling PR); §11.4's
dev-loop check on the settled frame follows it, then the first beta (V55).

**Results of the session of 2026-12-03 (09:31 to 11:20 EST; V68).** Run from the VM with
`tools/hwcheck.py` against the LTV-3500 Pro, firmware `V1.00.1A.20250506`, the owner in the room. Every line is
UNIT; addresses are the placeholders; the transcripts stay in his private folder. Part A has not run.

| Step (check) | What was seen | Lands in |
| --- | --- | --- |
| B1, B2 (H4, K11) | With the stock AWOL driver armed, a PJLink greeting took 13.0 s and 27.5 s; B1's own ten reads timed out on every try, but the projector was off then. The stock device's `driver.xml` declares TCP 4352 with `keep_connection` and `keep_alive`, and while online it polled every 30 s. With its address cleared (B2) every greeting came in 0.01 s (15, 18 and 14 ms, a minute apart). The projector serves one PJLink client at a time and the stock driver held that thread: the cause of the owner's complaint, as the research assumed | V5, V7, `GREETING_MS` |
| Identity and search (B3: AFC1, H2, H3) | A unicast `%2SRCH` and the directed broadcast each got one `%2ACKN` with the wired MAC, which agrees with ARP; no other device on the segment answered. `%1INST=31 32 33 34`; `LAMP`, `ERST`, `FILT`, `SNUM`, `FREZ`, `INNM` and `RLMP` get no reply; `%9NAME` and `NAME?` without a space are answered as `%1NAME`, and so are lines ending `\n` or `\r\n` | V16, V18, §5.2 |
| H21 | A 4660 connection kept idle for 5 minutes stays open, and an unmatched line on it changes nothing | V6, `K01_KEEP` |
| C0 (PTH1) | `%2IRES ?` answers `3840 2160` with a picture and `null` on a no-signal screen; the owner saw nothing drawn by the first read, so it was harmless and joined the session's timelines | V44 |
| C1, C2 (G1, G6) | Settings, Back and Home work over PJLink, Settings and Back over 4660; `%2RCNC 9` answers `ERR2`; a merged or split 4660 frame is ignored | V12 (G1 in part: Up, Down, Left, Right and Menu were not run) |
| C3, C4 (G2, G3, H15, H23, H24) | The Android home screen reads `INPT=ERR3`; a discrete selection shows on the screen 0.3 s after the set; re-selecting the input already in front draws nothing (the owner watched twice); `k01sB014` and `B024` select HDMI 1 and HDMI 2 and the selection reads back | V11, §3.4 |
| C5, C11 (G4, H16) | `AVMT 11` blanks and `AVMT 10` restores; the blank survives a source change; the stored code still reads `11` after an off and a wake | V13, V52 |
| C5a (H30) | With the projector's own speaker each volume step is exactly one level (5 to 6, then five up to 10, then five down to 5) and every step is acknowledged `k01y` in 25 to 35 ms; sound from the projector's own apps plays from the projector. With the audio output on eARC the steps show an "eARC volume" overlay and the receiver does not move with CEC off. The owner has since set the output to S/PDIF so the speakers never engage. Whether the apps' sound returns to the receiver over eARC with CEC off is not in the findings and stays K20's | V51, V52, V53 |
| C7 (H9) | A wake while on: nothing happens | §5.5 |
| C8, C9, C10 (H7) | **Off means off the network:** after the remote's power key, after 4660 `Power_Off` and after `%1POWR 0` the unit answers no ping, ARP or port from about 5 s on, for 3 minutes. **Wake-on-LAN works from every off path.** Nine wakes: ping at 17.6 to 20.6 s, PJLink at 41.2 to 42.6 s; 4660 did not answer within the timeline's reads, except once at 58 s. The owner's marks from the wake: the projector's boot video at 8.4 to 12.5 s, the source picture at **30.1 to 32.6 s**, about 10 s before PJLink first answers; at the first answer the unit already reads `INPT=32` and `IRES=3840 2160` (Default Source HDMI 2). `Power_Off` raises the same power-off dialog as the remote (PJLink reads `INPT=ERR3` while it is up), which counts down and turns the unit off 23 s after the key. `Power_Off`, then OK (`k01sU004`) 1.5 s later on the same link: both acknowledged, the countdown ended at once and the ports closed **5.6 s** after the key (the owner's idea). `%1POWR 0` is off at once, ports closed 0.3 s after the reply, no dialog; after the first such boot the picture came up squashed with Zoom Auto (the signal still read 3840 by 2160 on input 32; re-selecting Auto fixed it), a second one (C10b) was normal | V9, V10, V24, V68, §6.6 |
| C10b, C13 (PTH2) | The earliest input set, `%1INPT 31` sent at the first PJLink reply, landed on the first try in all four boots (C10b, C13 2a, 2b and 2c, after standby gaps of 17 s, 31 s, 5 min and a random gap): read back at 2.3 s, no revert in 15 s | V41, V42, V68 |
| C12 (G7) | With the remote IP pointed at the VM: `%2POWR=1` and `%2LKUP=<MAC>` arrive 25.6 s after the wake, 17 s before PJLink accepts; `%2INPT=31` and `%2INPT=32` arrive at each input change; nothing arrives at the off | V18, V19 |
| C13b (PTH3) | With the receiver switched off, the receiver passes a source through in standby; the no-signal moment lasted only a few seconds and reads 5 s apart never caught it | V44 |
| H18 (the menu) | Default Source is HDMI 2, CEC Enable is off, HDMI Auto Detect is off, no sleep timer is set, and there is no fast-boot or power-mode item | Q16, §13.1a |

**Not run:** all of part A (K1 to K20, PTK1, PTK2, AFK1), C12b (AFH1), C14 (the optional H12, H13, H22), H31 (mute,
moot in this room: the sound bypasses the projector) and, not in the findings, C6 (G5) and C-end. **What the
session settles in this file:** V68 (§2), §6.4's rows marked measured, §6.6, and the rows of §2 and §3.4 that
name H7, H15, H16, H21, G1 (in part), G2, G4, G6, G7, H23 (in part), PTH1, PTH2 and PTH3.


**Two readings of the owner's "HDMI switch", and what the session measures for
each** (Q14 (c); §13.4 asks which he meant). *The projector's own input select*:
PTH2's sample (V41) and the cutover's timing rows measure when a set sticks, and
the read-back loop already covers the rest. *The receiver's output coming up into
the projector*: the driver cannot observe it. What the session can measure is the
projector's side: `%2IRES ?` on the no-signal screens (C4, C13) if PTH1 allows it,
the owner's time-stamped marks `picture visible` and `laser lit` set against the
same clock, and PTH3 (C13b) with the receiver's output away and back. The
`Power-On Timing` row shows when the projector was ready and when its input
landed, never when a picture arrived from the receiver; if the owner means the
second reading, the manual says so, and the dealer's tool for it is Control4
programming on the receiver's side (power-timing §3.2).

---


## 12. Work split

### 12.1 Version 1 (2026-12-02; built and merged)

Tonight, ten agents at once, one writer per file; everyone else edits the
rest of the checkout at the same time; no agent runs `git`. Every brief: Lua
5.1, tabs, `.luacheckrc`, busted style, the fake runtime
(`tests/helpers/fake_c4.lua`) and the fake projector (`FP` §7.5); this
contract's sections for its modules; the guidelines rows its module touches
(§8) with the instruction to read [`c4-av-guidelines.md`](../c4-av-guidelines.md)
and the proxy sources it cites; `research/08-firmware-reread.md` wins over
`00` and `04`; done means its specs pass, `luacheck` is clean and
`python3 tools/lua_limits.py` passes. A module that needs another agent's
object builds against §4's interface with a spec double; it never waits.

| Agent | Files | Reads first |
| --- | --- | --- |
| **A** transport core | `src/common/tcp_tx.lua`, `src/common/md5.lua`; `tests/spec/common_tcp_tx_spec.lua`, `common_md5_spec.lua` | §4.2, §5.1, §5.3; API `14_lua_tcp_client/`; `03` §3.3.1 |
| **B** codecs | `src/awol_ltv3500/projector/pjlink.lua`, `k01.lua`; `tests/spec/pjlink_spec.lua`, `k01_spec.lua`; `tests/fixtures/pjlink_lines.lua` | §4.3, §4.4, §5.2, §5.3, V23; `08` R1.2, R2 |
| **C** transport and queue | `projector/transport.lua`, `projector/queue.lua`; their specs | §4.5–§4.7, §5.1, §5.3, §6.2 |
| **D** power | `projector/power.lua`, `projector/power_seq.lua`, `projector/wol.lua`; `power_spec.lua`, `wol_spec.lua` | §4.8, §4.9, §5.5, §6.1, §6.5, §6.6 |
| **E** features | `projector/inputs.lua`, `keys.lua`, `picture.lua`; their specs | §4.10–§4.12, §5.7 |
| **F** identity and UDP | `projector/identity.lua`, `listener.lua`, `store.lua`; their specs | §3.11, §4.13–§4.15, §5.6 |
| **G** Control4 surface | `projector/texts.lua`, `surface.lua`, `proxy.lua`, `actions.lua`; their specs; `tests/fixtures/ledger.lua`, `tests/spec/ledger_spec.lua` | §3, §4.15–§4.17, §6.5, §10 |
| **H** documentation | `src/awol_ltv3500/www/documentation.html`; `CHANGELOG.md` (the `Unreleased` line); `docs/composer-checklist.md` and `docs/release-checklist.md` (the projector's sections); `docs/c4-av-guidelines.md` (departures D1, D2; its §2 table corrected by `08`) | §9, §10, §8 |
| **I** hardware tool | `tools/hwcheck.py`, `tools/tests/test_hwcheck.py` (run against the Python fake) | §11.5; `FP` §7.4, §8 |
| **J** Composer probes | `tools/probes/awol_probe_net/`, `tools/probes/awol_probe_tv/`, `tools/probes/awol_probe_projector/` (each `driver.xml`, `driver.lua`), `tools/probes/build.sh` | §11.5 (K1–K16), `EC` §12 |
| **K** end-to-end specs | `tests/spec/complaint_spec.lua`, `tests/spec/lifecycle_spec.lua`, `tests/e2e/projector_e2e.lua` (green once `driver.lua` is integrated) | §1.3, §6, §7, §11.3 |
| Coordinator | this file; `src/awol_ltv3500/driver.lua`, `driver.xml`, `projector/config.lua` (written **before** the agents start, from §4.5 and §6.4); `tests/helpers/fake_c4.lua` (§11.1, with F5's hook); `tests/spec/awol_ltv3500_driver_spec.lua`; `.luacheckrc`; `tools/build.sh` if needed; `CLAUDE.md`, `docs/README.md`, `docs/status.md`, the corrections `08` makes to `00` | — |

**Integration order**: `config.lua`, then A and B, then C, then D, E and F,
then G, then `driver.lua` and `driver.xml`, then K's specs and the e2e run.

**Before the hardware checks** everything above can be built, reviewed and
merged: every pending value is a switch or constant with its default, and
nothing is installed on the house. **After them**: `config.lua`'s values
(§6.4), `POWER_OFF_PATH` (§6.6), the `driver.xml` items marked pending in §3
(proxy K12, 6001 K1, audio and eARC K13, `Send Key` items G1, transports
K12 + G1), and the first beta, which waits for all of §3's pending rows.

### 12.2 The amendments of 2026-12-03 (V61, V67)

Seventeen agents in one wave plus one after the integration, one writer per file;
the coordinator does wave 0 before any agent starts and wave 2 after. The files
that several contracts edit (`power.lua`, `power_seq.lua`, `power_evidence.lua`,
`surface.lua`, `texts*.lua`, `store.lua`, the ledger fixture and spec,
`tools/hwcheck.py`, `tools/probes/awol_probe_tv/`) each have **exactly one
writer** (V61), and each writer cuts its own seam as step 0. In this section `P<n>`
always names a work part ("agent P17"); the power cases of
`edge-cases-projector.md` are "EP P17".

**Rules for every agent.** Lua 5.1, tabs, `.luacheckrc`, busted style, the fake
runtime and the fake projector; Opus 5.5 at effort xhigh; **no `git`**; **no packet
to any device on the local network** (the projector and the controller serve the
house; `hwcheck`, the probes and the fake tools are built and tested against
loopback only); **no reading of `local/`**; placeholders only (10.0.2.160
projector, 10.0.2.161 a second unit, 10.0.2.10 controller, 10.0.2.170 receiver,
192.0.2.7 VM, MAC `00:00:5e:00:53:01`); no passages copied from Snap One's,
AWOL's or JBMIA's documents (names of APIs, commands and XML elements are
fine); every DriverWorks API, XML element, proxy command or notification an agent
names carries the SDK file under `~/c4-tools/reference/` where it read it, and
where the docs are silent the agent says so and names the Composer check that
would settle it; every claim about the projector carries its mark (UNIT, FW,
DOC, SPEC, REPORTED or ASSUMED); other agents edit the checkout at the same time,
so an agent writes only the files its brief names; Python in `tools/` is standard
library only, `ruff check` and `ruff format --check` clean. Every brief names the
Control4 AV sources to read (`docs/c4-av-guidelines.md` and the proxy folders it
cites). **Done** = its specs pass, `luacheck` is clean and `python3
tools/lua_limits.py` passes; the coordinator runs `tools/check.sh` and
`tools/build.sh`.

| Part | Files | Task | Reads first |
| --- | --- | --- | --- |
| **P1** readiness (wave 1, pure) | `projector/readiness.lua`, `delays.lua`; `tests/spec/readiness_spec.lua`, `delays_spec.lua` | `readiness.decide(f, cfg)` returning ready and a reason (`evidence`, `settle`, `k01_settle`) or wait and ms; the stage recorder (reset, mark with first-mark-wins, since, list, clear); `delays.report_ms` and `input_ms` (empty, `'abc'`, negative, `'7.9'` floors, `'7,9'`, nil, over-range clamp); exhaustive specs at every boundary | power-timing §4, §5.1, §10.3, §10.7; v1 §6.1, §6.4 |
| **P2** power (wave 1) | `projector/power.lua`, `power_seq.lua`, `power_evidence.lua`, `power_hold.lua` (and `power_confirm.lua`, the OK of the off's dialog, added by the settling pull request, V68); `tests/spec/power_spec.lua` | step 0: `note`, `contact_*` and the evidence helpers into `power_evidence.lua`; then the hold (`hold_wanted`, arm, release with `contact_fresh`, cancel; PT1 to PT4, TR1 to TR6, PE1 to PE28), the delays read once at receipt in `new_intent` with the longer span, `set_state` deciding the hold before `tell`, the OFF-after-cancel dedupe on `told`, `TIMERS` gaining `report`, `takes_input()`, the `state()` additions, `readiness.decide` and the stage marks with their reset points (not on a follow), `apply_on` deferring a landed record to the release, `hint('address', 'follow')` (V47), nil-safe calls to the address object's `outage`, `when_settled`, `wake_started`, `wake_ended`, `proven` and `verified`; **`power:probe_now()` is P2's own method** (the address object calls it through its late-bound `power`); `S:note` dropping results whose host is not the bound address or read while unverified, no `identity:locate`; every row of §6.1, the two UNREACHABLE rows included; against spec doubles for P1 and the address objects. **Work order, so that a late address interface slips only the last part: the seam, then the hold, then readiness and the input hooks, then the address hooks; each stage's specs green before the next, and the hand-back says which stage it reached. The coordinator runs P2's specs against the real P1 as soon as P1 lands and against the real P5 when it lands, not only at wave 2.** | power-timing §3 to §5, §8, §10.3, §10.4, §10.7; address-follow AF26, AF27, §7.5, §12.3; v1 §4.8, §6.1; EP and EC |
| **P3** inputs (wave 1) | `projector/inputs.lua`, `inputs_seq.lua`; `tests/spec/inputs_spec.lua` | the two profiles (V11's and the power-on profile with tries, window, gap, hold, `pre_set_ms`, `fresh_first`): a fresh `INPT ?` first, the pre-set wait, the recheck, the window from the first set, the 5 s gap, the 12-set cap, the observation-only hold read ending `reverted`; the done detail `sets`, `landed_ms`, `held`, `reverted`; a `want()` replacement inherits the profile and its carried dones; job deadlines follow the profile; a second apply keeps the longer profile; `cancel` and `stop` kill every timer; split into `inputs_seq.lua` past 500 lines | power-timing PT6, PT12, §7, §10.3; v1 §4.10 |
| **P4** transport and queue (wave 1) | `projector/transport.lua`, `health.lua`, `queue.lua`, `queue_route.lua`; `tests/spec/transport_spec.lua`, `queue_spec.lua` | step 0: `health.lua` from `transport.lua` and `queue_route.lua` from `queue.lua`; then `tr:pjlink_at`, the `ctx.verified` digest gate, `result.host`, the separate counter for the new 4660 frames' `no_reply`, `q:quiet()`, parking of state-changing jobs while `ctx.settling()`, `ctx.proven`, generic service of the new routes | address-follow §7.5, §12.3; av-compliance §5.5; v1 §4.6, §4.7, §6.2 |
| **P5** address (wave 1, dormant behind flags) | `projector/address.lua`, `address_follow.lua`, `finder.lua`; `tests/spec/address_spec.lua`, `follower_spec.lua`, `finder_spec.lua` | the record and the compare-with-known rules, `write_binding` as the only caller of `SetBindingAddress`, gates G1 to G11, caps, the offer, Use This Address, the discovery ladder, the finder windows, classes and decision, the ARP confirmation twice and the undo, the settle primitives, late-bound ctx, runtime-off flags as module state; persists `awol.address` through the store interface of P11; every flag defaults off; cases that need `fake_c4` additions are written against that API and reported if they could not run | address-follow in full; `identity.lua`, `listener.lua` |
| **P6** identity, listener, hub (wave 1) | `projector/identity.lua`, `identity_clicks.lua`, `listener.lua`, `hub.lua`; `tests/spec/identity_spec.lua`, `listener_spec.lua`, `hub_spec.lua` | commit order: identity and listener first, `hub.lua` last (it may slip a release): `arp_now`, `adopt` (tentative, never vouched), `settle_adopted`, `drop_adopted`, `vouched`, `check` parking while settling, `report` calling `on_candidate`, `locate` removed; the listener's `armed`, `on_candidate`, `forward`, `subscribed`, `retry_ms`, `forwarded`, `search(owner)` as the one enforcement of the 60 s gap and the hourly cap, `rebind`, the status fields; the hub's election, subscribe, forward cap, WHO and IAM, BYE, two hubs resolved by the higher id yielding, messages held until late init; dormant (`SHARE_UDP` false, `receiving` equals `bound`) | address-follow §8, §12.3; v1 §4.13, §4.14 |
| **P7** audio (wave 1, dormant behind `AUDIO_FRAME`) | `projector/pjlink.lua`, `k01.lua`, `picture.lua`, `volume.lua`, `avmt.lua`; `tests/fixtures/pjlink_lines.lua`; `tests/spec/pjlink_spec.lua`, `k01_spec.lua`, `picture_spec.lua`, `volume_spec.lua`, `avmt_spec.lua` | `pjlink.lua` builds `AVMT 21` and `20` only (V23 amended); `k01.lua` adds `vol_up`, `vol_down` and `mute_key` (kind toggle) to the frame table and shape rule, the `P` stubs with a value stay refused; `volume.lua`: steps, bounded ramps, one record per run, mute with accepted and `stored`, the `MUTE_CHANGED` hook after a discrete read-back equal; `avmt.lua`: one set-then-read sequence at a time; `picture.lua`: last known blank across a 2x code, Toggle refusing `blank_unknown`, the unblank conditional; `keys.lua` untouched | av-compliance §5; ARA1 to ARA4; research `08` |
| **P8** proxy (wave 1) | `projector/proxy.lua`; `tests/spec/proxy_spec.lua` | the `SET_INPUT` key spelling, `CONNECT_OUTPUT` in `LOG_ONLY`, `INPUT_CHANGED` held until after the `ON` and dropped on `report_cancelled` or on leaving BOOTING and ON (TR4), `Proxy:state` acting on `report_released`, `takes_input()` for `SET_INPUT` (PT12), volume and mute routing to `volume.lua` and `avmt.lua` when `AUDIO_FRAME` else today's refusals, `MUTE_CHANGED` as the only added notification; `PASSTHROUGH` stays as built (inert; the settling PR keeps or removes it after K4, §4.16) | power-timing §10.3, PT12; av-compliance §5.4, §9 findings 5, 6; v1 §4.16 |
| **P9** actions (wave 1) | `projector/actions.lua`, `actions_address.lua`; `tests/spec/actions_spec.lua` | step 0: `actions_address.lua` takes Find Projector and the `ACKN` code; then `ac:use_this_address` with every outcome and reason of address-follow §12.5, Find Projector classifying each answer and setting the offer through the finder, Use This Projector calling `address:proven()`, consumers of `listener:status().bound` that mean "can hear" reading `receiving` | address-follow AF14, §12.3, §12.5; v1 §4.17 |
| **P10** texts (wave 1) | `projector/texts.lua`, `texts_records.lua`, `texts_reasons.lua`, `texts_timing.lua`, `texts_address.lua`, `texts_audio.lua`; `tests/spec/texts_spec.lua` | step 0: `texts_records.lua` takes the Last Action builders; then every text of §10.6 exactly; `FIELDS` gains `was`, `why`, `n`, `time`, `typed` and an unknown placeholder renders `?`; the reason keys of §3.14; the `volume` reason stays until the audio frame ships; the spec walks every template to prove it has a field | power-timing §10.5, §6; address-follow §12.5; av-compliance §5.4; v1 §10 |
| **P11** surface, store and rows (wave 1) | `projector/surface.lua`, `store.lua`, `rows.lua` (after the coordinator's wave-0 pure move); `tests/spec/surface_spec.lua`, `store_spec.lua`, `rows_spec.lua` (new) | `sf:timing(text)`; `surface:address_outcome(record)` with its own ring of `ADDRESS_HISTORY_MAX`, never in the AC10 tally or the 50-record history, firing no event; Found Projectors writes; **`rows.lua`: the address Status states of §10.6, the Attention items (`moved` rewritten, `several_found`, `flapping`, `follow_failed`, `other_unit`, `wifi_offer`, `udp_taken` changed) and Control Ports' UDP part (role and hub), as pure functions of `address:info()`, `listener:status()`, `hub:role()` and the power state, with exactly the texts of §10.6, so that `driver.lua` only calls them (V62)**; `awol.address` as a store key (validated shape, tolerant reads, unknown fields kept); `Surface:power` unchanged for a held `ON` | address-follow §5.1, §12.3; power-timing §10.3; v1 §4.15, §10.1 to §10.4, §10.6 |
| **P12** fakes, Lua (wave 1, `fake_c4` first) | `tests/helpers/fake_c4.lua`, `fake_projector.lua`; `tests/fixtures/fake_projector.json`, `projector_scenarios.json`; `docs/fake-projector-design.md`; `tests/spec/fake_projector_spec.lua`, `fake_harness_spec.lua`, `projector_scenarios_spec.lua` | the order and switches of §11.1; amend `fake-projector-design.md` (retire G9; and its settling-checks table, which says `pjlink.ires_unavailable` is settled by "H19 (optional, C14)": H19 is now **PTH3, step C13b, required**, V44) | address-follow §12.7; power-timing §10.8; av-compliance §5.5 |
| **P13** fakes, Python (wave 1) | `tools/fakepj/model.py`, `profiles.py`, `control.py`, `server.py`, `pjlink.py`, `k01.py`, `net.py`, `bridge.py`, `conformance.py`; `tools/fakepj.py`; **`tests/helpers/real_net.lua`, `tests/e2e/bridge_selftest.lua`, `tools/e2e_projector.sh`**; every `tools/tests/test_fakepj_*.py`: `test_fakepj_model.py`, `test_fakepj_conformance.py`, `test_fakepj_scenarios.py`, `test_fakepj_udp.py`, `test_fakepj_k01.py`, **and the eight the first draft of this table left without a writer: `test_fakepj_bridge.py`, `test_fakepj_control.py`, `test_fakepj_profiles.py`, `test_fakepj_pjlink.py`, `test_fakepj_net.py`, `test_fakepj_cli.py` (the specs of files P13 changes) and `test_fakepj_faults.py`, `test_fakepj_wol.py` (they run `server.py` and `net.py`, which P13 changes, and are edited only if those changes break them)** | the same switches, events and profiles with exactly the names of P12; `POST /event address`; a second projector in one session; AFC1 in `conformance.py`; the twins agree through the shared scenarios; **the socket bridge moves with `bridge.py`, because its Lua side must change in step (these three files had a writer in v1's F3 and have none in the first draft of this table):** a second address for one fake (a second loopback address; no address literal in the files), the `address` event, and UDP search and notify routing to the new address through the bridge, with `e2e_projector.sh` taking its fake's arguments and host routing from each script's own settings instead of hard-coding them. **Done also means** `tools/e2e_projector.sh` runs, in `bridge_selftest.lua`, a follow (the `address` event moves the fake and the driver's Lua follows) and an adoption over real TCP and UDP against the Python fake, so that P18's `projector_e2e.lua` only reuses them | as P12 |
| **P14** hardware tool (wave 1) | `tools/hwcheck.py`; `tools/tests/test_hwcheck.py` | PTH1 as C0, the first step of part C (the first read announced, stops if it draws anything), its verdict kept for the session (an IRES read anywhere else refuses to run unless it was harmless); the C8 to C10 timeline helper (`INPT ?` every 2 s, `AVMT ?` every 10 s, `IRES ?` every 5 s when allowed) and C10b; C13's four cycles (one observation, three earliest-set after 31 s, 5 min and a random gap) with the eager-set limits and the per-boot figures V41's rule reads (L, the sets sent, E); C13b, the recovery reads and one re-select after 30 s (PTH3, required); C12b (AFH1); H30 (with its sound-return prompt, which records whether the sound returned with CEC off, V53) and H31 with allow-lists, owner prompts, the CEC precondition and the restore rules (always end with `AVMT 20` and `10`); **the owner mark**: `s.owner_mark(label)` reads a keypress from the terminal while a timeline runs (labels `picture visible` and `laser lit`) and stamps it with the clock the reads use; the IRES reads on the no-signal screens of C4 and C13; `parse_ires`; new constants mirroring `config.lua`; every step refuses a line outside its allow-list before a socket opens, keeps the one-line rule on 4352 and needs `--room-is-free` for anything that changes the projector; tested only against the Python fake on loopback | **v1 §11.5 and V41 first (they win over power-timing §10.9 and §10.10, which were brought into line with §11.5 in the second pass; where they still differ, §11.5 and V41 win)**; power-timing §10.10 for the constants and §7.4 for the input constants' rules; address-follow §13.5; av-compliance §10 |
| **P15** Composer probes (wave 1) | `tools/probes/build.sh`, `README.md`, `listener.py`, `tools/tests/test_probe_listener.py` (it runs `listener.py`; no row of the first draft named it), `awol_probe_net`, `awol_probe_tv`, `awol_probe_projector`, `awol_probe_fallback`, `awol_probe_icons`, `awol_probe_powerdelay` | the builder restructured around variants with a declared delta (V64); `tv` and `projector` in the audio frame carrying K4 (also: is `PASSTHROUGH` ever received), K5, K6, K12, K13, K19 logging, the K3 actions, K8's "List Devices Of This Driver", the AFK1 actions and PTK1's `ON Answer Delay (s)`; `fallback`; `icons` (the pair from `src/awol_ltv3500/www` and the Navigator group from `make_icons.py --navigator --out`, no `navigator_display_option`; **`build.sh` checks that every `image_source="c4z"` icon path of a probe exists in that probe's package, icons-design §8.5, and done means the build refuses `awol_probe_icons` with one PNG removed from a scratch copy**); `powerdelay`; `net` gets K3 Clear Address, K3 Set Address + Connect and K9 Release UDP 4352; README runbook sections for every check, written to paste into a Windows-session brief; **`listener.py`'s changes carry their cases in `tools/tests/test_probe_listener.py`**; probes never contact the projector | **v1 §11.5 first (it wins over the three contracts' check sections)**; the three contracts' check sections; `tools/probes/README.md` |
| **P16** icons (wave 1, priority: PR 1 with the frame; PR 1 merges when P16 reports) | `tools/make_icons.py`; `tools/tests/test_make_icons.py`; `src/awol_projector/www/images/devices_sm/awol_projector_16.png`, `devices_lg/awol_projector_32.png` | icons-design §6 (the art rules) and §8; flags `--out`, `--navigator`, `--check`, `--inspect`; `SHIPPED` = composer only; standard library only, serial, deterministic; tests per icons-design §8.4; produce the `--inspect` sheet in a scratch directory for the owner; **(Superseded the afternoon of 2026-12-03: V58 is withdrawn and the art is a render, `tools/icons/render_device.py` with the checker `tools/make_icons.py`, `icons-design.md` §7.1 and §8; what follows is the task as it was given.)** **hand-authored pixels (nothing traced or generated from a picture), no title or logo, a close likeness of the film's prop as V58 says; placeholder sprites hand-drawn by P16 are enough for the first merge (V55), and the owner's look gates the release or a follow-up art commit, never the merge** | icons-design §6 (the art rules), §7 (the brief; its §7.5 holds no maps), §8 |
| **P17** documents (wave 1) | `src/awol_ltv3500/www/documentation.html`, `CHANGELOG.md`, `SECURITY.md`, `NOTICE`, `README.md`, `docs/c4-av-guidelines.md`, `docs/composer-checklist.md`, `docs/release-checklist.md`, `docs/edge-cases-projector.md`, `docs/edge-cases-control4.md` | the manual rewrite with its PENDING comments (V66); **`README.md` (the front page, which no row owned): its statements are stale against V34, V46 and §10.5 and against the state since the contract merged. Two are about the address. "What you need" asks for the projector "at a fixed IPv4 address (a DHCP reservation in your router)", which becomes: a DHCP reservation is recommended and no longer required, because the driver finds the projector and follows it (on controller software that has been checked; the dealer's typed address always wins). The Lifecycle bullet says a new address is only "detected", which becomes: found and followed, with a click where the driver cannot be sure. The rest still read as the scaffold's and are reworded to match `docs/status.md`: version 1 is built against a fake projector and has not met the real one, the manual is in the Documentation tab with `PENDING` markers (rewritten once for the 2026-12-03 amendments, V66), and nothing is installable. They are the banner ("the design that follows it, and the hardware tests it needs, are not" done; its "do not install anything" stays true), the driver table ("Today a skeleton"), "settled by the v1 design contract; until then this is the plan", the Documentation-tab paragraph ("which today says that the driver is not ready") and the layout line ("a skeleton until the v1 contract"). Check the same page against V14 (its "picture mode" is out of v1) and V51 (volume only if the audio frame ships). It links no new design document (V67); `tools/check_links.py` must pass**; `Unreleased` lines written for owners and dealers with issue numbers; `SECURITY.md`'s finding-and-following section (address-follow §11); the `NOTICE` sentence naming the film prop the icon resembles, beside the non-affiliation line (V58; icons-design O4 as rewritten; **withdrawn with V58 the afternoon of 2026-12-03: `NOTICE` no longer carries it, V68**); new Composer-checklist steps (the PE3 update check, adoption, a follow, two devices); "five actions" in the release checklist; the Unreleased line of the icon (V67). **Already in the files on 2026-12-03 (the documents round), so P17 verifies and does not redo:** the checklist rows and departures in `docs/c4-av-guidelines.md` (92 rows; D3 narrowed, D4, AF-D1, A91, A92, the corrections of §8), the top blocks, the amended tables and the new sections (EP §12, EC §14) of the two edge-case notes (§7.4), and the one-line fix of `edge-cases-control4.md` F28 and §11 item 6 (V55: the icon pair is declared in the first build of the real driver installed anywhere; among the probes only `awol_probe_icons` declares it); the files stay in P17's list for any correction a check finds. Every link working (`tools/check_links.py`, `tools/check_doc_tabs.py`) | v1 §8, §10; address-follow §12.9; power-timing §10.5; icons §11; av-compliance §9, §12 |
| **P18** end-to-end specs (wave 2, after the coordinator integrates `driver.lua`) | `tests/spec/complaint_spec.lua`, `lifecycle_spec.lua`; `tests/e2e/projector_e2e.lua` | AC2 once more with the delay at 15 s; PTA1 to PTA7, AFA1 to AFA6 and ARA1 to ARA4 end to end; CT1 to CT17; the AC1 table and the AC7 helper updated for `MUTE_CHANGED` under `AUDIO_FRAME` true while the refusals pass under false; a wake with a late TV app and lost sets, a follow and an adoption over real TCP against the Python fake | v1 §1.3, §6, §7, §11.3 |
| **Coordinator** (inline; wave 0 before spawning, wave 2 after) | `src/awol_ltv3500/driver.lua`, `driver.xml`, `projector/config.lua`, and `projector/rows.lua` only as wave 0's pure move (then it is P11's); `tests/fixtures/ledger.lua`, `tests/spec/ledger_spec.lua`, `awol_ltv3500_driver_spec.lua`, `drivers_spec.lua`; `tools/build.sh`, `tools/tests/test_build.py`; `docs/v1-design.md`, `power-timing-design.md`, `address-follow-design.md`, `av-compliance-review.md`, `icons-design.md`, `docs/status.md`, `docs/README.md`, `CLAUDE.md` | **Wave 0:** file the four issues and open the pull request; commit the documents round first on PR 1's branch (V67); fold §3.1 to §3.10, §6.4 and §11.5 into this file (done by this amendment); write `config.lua` with every new constant at its default; edit `driver.xml`, `ledger.lua`, `ledger_spec.lua` and the pinned driver spec in **one commit**; mark the supersessions in the other documents (the precedence block lists them); do the pure move of the row computations from `driver.lua` into `rows.lua` (V61); write the self-contained briefs. **Wave 2:** wire `driver.lua` through the O table (it calls `rows.lua`), run `tools/check.sh` and `tools/build.sh`, reconcile the two fake twins, merge PR 2 (the three features, V67; PR 1, frame and icons, merged in wave 1 when P16 reported), then the hardware session when the owner says the room is free, the one pull request that sets the pending rows, §11.4's dev-loop check on the settled frame and the first beta. `CLAUDE.md` changes only where audio ships (the Scope and Environment lines that say the receiver owns audio) | — |

**Order.** Wave 0 is the documents commit and then the frame commit, which open PR 1 (V67: the documents are never merged without the frame). The icon files are P16's
and so belong to wave 1: P16 has priority, and **PR 1 (the frame commit and the
icon files) merges as soon as P16 reports**, while the rest of wave 1 is still
working in the checkout; the other agents' files are committed afterwards, on PR
2's branch, cut from the main that PR 1 leaves (V67). Wave 1 runs in one go (P12
writes `fake_c4.lua` first; P6 commits `hub.lua` last; P2 works in the order seam,
hold, readiness, address hooks; each writer's step 0 is its seam), then wave 2 (PR
2, the three features, one commit per agent). Before the hardware checks everything
above is built, reviewed and merged with every pending value a switch or constant at
its default, and the real driver is installed nowhere (V55). After the hardware
session the one settling pull request sets the constants, the PENDING XML rows and
the manual's markers; then §11.4's dev-loop check runs on the settled frame; then
the first beta.

**The settling pull request (V68; issue #30).** After PR 2 and the hardware session: three agents in one go,
one writer per file, in one worktree, each told which files are its own and that the others edit the rest
concurrently: the **code** (`config.lua` and the confirming OK, the new `projector/power_confirm.lua`, with its specs), the **fakes** (both twins and
their fixtures: the off dialog, the standby silence, the wake timeline, the Class 2 notifications) and the
**documents** (this file, `power-timing-design.md`, `status.md`, the Composer checklist, the manual, `NOTICE`,
the README files, the AV checklist, `CHANGELOG.md` and the icon follow-ups). The rules for every agent above
apply; the coordinator runs `tools/check.sh` and `tools/build.sh`, commits and opens the pull request. After it
merges: part A through the Windows session, then §11.4's dev-loop check on the settled frame, then the first beta.

**Specs no part owns.** The specs `common_md5`, `common_tcp_tx`, `devloop`,
`dispatch`, `log`, `num`, `keys` and `wol` test modules that no row above changes
and have no writer. Three load `helpers.fake_c4` (P12's: `common_tcp_tx`, `devloop`
and `keys`), `keys_spec.lua` also loads `pjlink.lua` and `config.lua`, and
`wol_spec.lua` loads `config.lua`. P12 runs those three before it reports, the
coordinator runs the whole `tests/spec` directory after each hand-back, and an agent
whose change turns one of the eight red is sent the failure and does not edit the
spec.

**No research round is scheduled.** power-timing §8 once let the coordinator run
one round on the rows its table marks UNKNOWN; there is none, and the three
adversarial reviews that contract went through stood in for it. Its one UNKNOWN
row, PE5 (what Director does with a Room Off while the `ON` is held), is settled by
PTK1, which no reading of the documents can replace, and PE3's ASSUMED by the first
update after the first install.

---

## 13. Open questions for the owner

**Settling pass, 2026-12-03 (V68).** At about 09:25 EST (14:25 UTC), at the start of the hardware session,
the owner answered four questions (§13.1a; as relayed by the coordinator, in summary and not verbatim):
**Q3 (the laser at a power-on) yes; Q8 (volume) yes, offered; Q14 (the delay) hold the chain's next item
until the projector is completely online; Q16 (the menus and the marks) Default Source HDMI 2, discrete
inputs wanted, CEC off, HDMI Auto Detect off, no sleep timer, no fast boot.** Q16 (a) is answered, (c) was
done in the session (his marks), and (b), the receiver's ARC or eARC naming, is still not asked and blocks
nothing. His choice of the icon at 13:05 EST ("go with round 2 icons") answers **Q15** and the look in
**Q11**. Q17 does not arise (no revert was seen, R = 0); Q18 (AFH1 was not run) and Q19 (H31 was not run)
still wait. The paragraphs below are the state before this pass; where they say "not answered" of these
questions, this one wins.

Q1 to Q13 are the questions of the first drafts. The owner was sent a numbered
list of twenty questions on 2026-12-03 and answered by number: §13.1 has the list
and each of his replies against it. It answers Q1, Q2, Q4 to Q7 and Q9 to Q12, and
**Q20, the 30 s guard, is answered too** (his reply 4: keep it). **Q3 (the laser at
a power-on) got a reply that answers nothing**: he did not understand the question
(his reply 9); it was explained again in chat at 06:22 and put again in plain words
at 10:41 UTC, and he has not replied, so the contract builds the recommendation as
a reading (§13.2). **Q8 (volume) and Q13 (picture presets) were never on the list**:
Q8 is a reading of his reply 17, whose confirmation is asked in §13.4 (put to him
in chat at 10:08 UTC, no reply); Q13 is decided without asking (V14, §13.2).
**Q14 to Q16 were put to him in chat later on 2026-12-03, Q16 in part, and what was
put is open**: Q14 at 09:29 and 10:08 UTC; of Q16, (a)'s question what Default Source
and CEC are set to at 09:29 and 10:08, and (b) at 10:08 as "a look at which Denon
output feeds the projector"; and the icon drafts of Q15, with "is this the right
direction", at 09:43; he has not replied to any. **What was only told, not asked:**
that Default Source be set to HDMI 2 after PTH2 was announced as a plan at 09:29 and
not repeated at 10:08. **Not yet asked: Q16 (c); Q16 (a)'s question whether Default
Source may be set to HDMI 2 after PTH2 has measured the unit; Q16 (b)'s question
which HDMI output is set for ARC or eARC and whether the receiver names its
connection eARC or ARC (K20), which was not put in those words; Q17, Q18, Q19 and the
final approval of Q15** (the committed `--inspect` sheet; the drafts of 09:43 are
not that sheet). None of these is answered, and none moves to "answered" here. The contract builds what each
Recommendation says until he answers, and none of them blocks a build. §13.4
states the ones that need his word in plain words; Q17 to Q19 wait on evidence and
are asked only then.

| # | Question | Recommendation |
| --- | --- | --- |
| Q1 | When does Control4 show the projector on: at its first answer (booting), or only when it is ready? | At the first answer; the Powered On event waits for ready. **Answered 2026-12-03 (his answer 3): at its first answer, as recommended, with a way to set a delay by hand** (V38, V39). What "show power on" means is **Q14, put to him in chat on 2026-12-03, no reply**. |
| Q2 | Follow a new address by itself? | Not in v1: Find Projector shows it and you type it; a guarded automatic follow later. **Answered 2026-12-03 (his answer 11): yes** (V34, V46). |
| Q3 | Turn the laser on as part of every Control4 power-on, if it was left blanked? | Yes, once, inside the power-on. **Answered 2026-12-03, about 09:25 EST: yes** (§13.1a; V68). Before it: reply 9 of the first list, in which he said he did not understand the question (his words say the laser goes on when a video zone is invoked), was read as keep `UNBLANK_ON_POWER_ON` true (§13.2). |
| Q4 | If H7 shows Wake-on-LAN undoes neither off, what then? | Keep the standby off, report power-on as impossible over the network, and plan an IR emitter for a later release. **Answered 2026-12-03 (his answer 8): never IR**; if H7 shows network power-on impossible it is decided then, the satellite EA3 being the only candidate emitter. |
| Q5 | Ignore an `ON` that arrives in the first 30 s after a Director start while the projector is off? | Yes (a power cut at night must not switch it on). **Answered 2026-12-03 (his answer 4): yes, keep it** (V45; the same reply answers Q20). |
| Q6 | Finish a power-on interrupted by a driver update? | Yes, until its deadline. **Answered 2026-12-03 (his answer 10): yes** (a very rare case); his answer 20 adds that only an `ON` resumes, nothing else does (V20). |
| Q7 | Skip H14 (a PJLink password test) on the house unit? | Yes: a malformed line with a password set kills the projector's PJLink server, and AWOL says clearing a password may need a factory reset; the fake covers MD5. **Answered 2026-12-03 (his answer 7): yes, skip it** (a password may need a reset; none was found by the read-only probe). |
| Q8 | Projector volume in a later release (steps and a mute toggle, nothing read back)? | Only if a room without a receiver needs it; not for the house. **Answered 2026-12-03, about 09:25 EST: yes, volume is offered** (§13.1a; V68): built dormant and declared only if the audio gate passes (V51); in the first beta it ships off (K13 and K19 have not run, and the house receiver owns volume). Never on the first list: his answer 17 had been read as yes. |
| Q9 | Refuse other AWOL lines (Aetherion, Valerion) at the address? | Yes; they would get their own driver. **Answered 2026-12-03 (his answer 12): yes**, "sure thats fine"; he remarked that it was not apparent why it is needed, and was told that another AWOL line is a different platform with a different command set. |
| Q10 | `tv` or `projector` proxy, after K12? | `tv`, unless K12 shows `projector` gives you something. **Answered 2026-12-03 (his answer 13): `tv` unless K12 shows otherwise.** The owner asked how the proxies differ (the short version was told to him at 06:22, §13.3; this is the full comparison): for `tv` Control4 documents the capability switches, the room's automatic connection of the device and the default video end point; for `projector` a shorter command list and nothing else; what Composer and Navigator draw differently is not documented, and K12 checks it (av-compliance §4.6). |
| Q11 | The device icon: Control4's TV icon, or a drawn projector icon, before the first install (it cannot change on that device afterwards)? | Control4's TV icon in v1. **Answered 2026-12-03 (his answer 1): its own icon**, which should still convey a projector. His first brief was pixel art of a film's machine, and a later message of 06:33 UTC asked for a close likeness and accepted the copyright risk; **the pixel art was turned down the same day, and after four rounds he chose the look: round 2 of the renders, the projector itself as a faceted figurine in its real grey (13:05 EST, "go with round 2 icons", Q15; V35, V58 withdrawn, `icons-design.md` §7.1)**. |
| Q12 | Is "documented APIs only" enough for OS 4.x, with no 4.x controller to test on? | Yes. **Answered 2026-12-03 (his answer 14): ok.** |
| Q13 | Picture presets: leave them out of v1? | Yes; H22 may find a path for later. **Never on his list: decided without asking** (V14: the 4660 preset rows have no handler and the one working command cannot be confirmed), out of v1 (§13.2). |
| Q14 | **Answered 2026-12-03, about 09:25 EST (§13.1a; V68): the delay is to hold the chain's next item until the projector is completely online.** Taken as (a) yes; he did not answer (b) or (c) separately, so the Recommendation stands for them. Before it: put to him in chat on 2026-12-03 (09:29 and 10:08 UTC), no reply. Delay scope (PTQ1, PTQ2, PTQ3), in plain words in §13.4: is "a delay to show power on in the driver" the message that tells Control4's room the projector is on (what Composer and Navigator show), with the driver's own Power State, `IS_ON` and Powered On event staying true at once? Should the Powered On event wait too? Did "until an HDMI switch will reliably switch" mean the projector's own input select, or the receiver's output coming up into the projector? | Yes to the first; no to the second (a small separate setting if he wants it: V39's fallback); the projector's own input select for the third. The driver is built that way, the delay property ships only if PTK1 passes (V39), and PTH3 stays required and measures the receiver's side whatever he answers (V44, §11.5). Nothing else needs his answer unless he meant the Powered On event to wait. |
| Q15 | **Answered 2026-12-03, 13:05 EST (18:05 UTC): "go with round 2 icons"** (`icons-design.md` §7.1; V35, V55). Icon look. The pixel art (drafts sent at 09:43 UTC), round 1 and round 3 were turned down; the icon is the projector itself as a faceted figurine in its real grey. | Done. The look is his choice, and a later change of it is his again; the pixel-art sheet and its approval no longer exist. |
| Q16 | **Answered 2026-12-03, about 09:25 EST (§13.1a; V68).** (a) The projector's menu: Default Source is HDMI 2, CEC Enable is off, HDMI Auto Detect is off, there is no sleep timer and no fast-boot item; he wants discrete inputs (the driver offers only those, V11). (c) The marks were taken in the session: the projector's boot video at 8.4 to 12.5 s after the wake and the source picture at 30.1 to 32.6 s. (b) The receiver's menu (which HDMI output is set for ARC or eARC, and whether it names its connection eARC or ARC, K20) was **not asked** and blocks nothing: the projector's audio output is now S/PDIF. Before this answer: put to him in chat in part (09:29 and 10:08 UTC), no reply. | Done where answered. Part (b) is only K20's read by the Windows session, if K13 or K20 need it. |
| Q17 | **Not yet asked.** Revert policy (only if PTH2 shows the projector changing input by itself within seconds of a landing). Should the driver switch back? | No: report `input_reverted` and fix it in the projector's menu (Default Source, auto-detection, CEC); decide again only with the evidence (V43). |
| Q18 | **Not yet asked.** AFH1, optional and out of the release path: when the room is free, may the projector's network menu be set to a static address and back, with the cable out for 10 s (shared with H11)? | Yes if time allows; the driver is correct without it. |
| Q19 | **Not yet asked.** Q-G, only after H31 and only if a blank can hide behind a stored mute code: may a Control4 power-on write `AVMT 10` unconditionally? | Ask then; until then the unblank stays conditional, as recommended and built (he confirmed the unblank itself at about 09:25 EST, Q3 yes, V68; what is waiting is the unconditional write). |
| Q20 | The 30 s start-up guard (D2): keep it or drop it? | Keep it until K10 shows whether Director replays an `ON` at start; dropping it is one constant and needs no hardware. **Answered 2026-12-03 (his answer 4, the reply that also answers Q5): yes, keep it.** If K10 later shows it unnecessary, he is told before it goes (V45). |

### 13.1 The owner's answers of 2026-12-03

He was sent a **numbered list of twenty questions on 2026-12-03 (06:02 UTC) and
answered by number**. The list was not in the repository when the first two passes
of this section were written, so they matched his bare replies to questions by
topic and gave four up; it has since been recovered and is the source of truth, and
**every reply below is matched by its number**. The second column is the list's own
wording of each question (some entries are abbreviated, as the list is), with this
contract's Q-number where the question is one of §13's. The numbers in the first
column are the list's, his; the Q-numbers are this contract's. The numbers show
three things the earlier passes had wrong or open: his reply 4 answered the 30 s
start-up guard (so Q20 is answered); reply 12, "not apparent to me why this is
needed", is about refusing other AWOL lines and not about the guard; and the list
never asked about projector volume (Q8) or picture presets (Q13).

| # | The question on the list | His words | Taken as | Lands in |
| --- | --- | --- | --- | --- |
| 1 | The device icon: Control4's TV icon (recommended) or a drawn projector icon? (**Q11**) | "I want the icon to look like cyberpunk pizel art of the voight kampf device from blade runner but it still conveys a sense of a projector" (his spelling, verbatim) | its own icon, cyberpunk pixel art of the film's Voight-Kampff device that still conveys a projector; **first read as "an original design evoking that machine, never a copy of the prop", which his update below withdraws: a close likeness, neo-noir pixel art, the copyright risk accepted by him; hand-authored pixels and no title or logo are the coordinator's two rules, told to him at 06:33 UTC, no objection** | V35, V55 to V58, Q11, Q15, D4 |
| 2 | Is the codename of 1.0 Deckard? | "Yes deckard" | the codename of 1.0 is Deckard (already in `.github/codenames.json`) | V58 (the blurb naming Rick Deckard is unaffected) |
| 3 | When does Control4 show the projector as on: at its first answer, while it boots (recommended), or when it is ready? (**Q1**) | the recommendation is ok, "but there needs to be a way to manually set a delay to show power on in the driver in case there are sequencing issues when powering up other devices in the chain" | told at the first answer, plus a property the dealer sets; **what "show power on" means is Q14 (put to him in chat, no reply)** | V38, V39, Q14 |
| 4 | Ignore an `ON` in the first 30 s after a controller restart while the projector is off? (**Q5**) | "yes" | **keep the guard**: an `ON` in the first 30 s after a Director start, while the projector is off, does not wake it (D2); **this also answers Q20, keep or drop: keep** | V31, V45, D2 (§8), Q5, Q20 |
| 5 | Was the projector on HDMI 2 during the read-only probe? | "it was on and on hdmi 2 at that time" | the projector was on, showing HDMI 2, during the probe; `INPT ?` answered 32 every time, so 32 is HDMI 2 on this unit | §3.4 (UNIT) |
| 6 | Which Denon receiver model? | "avr-x2600H" | the receiver is a Denon AVR-X2600H and feeds the projector's HDMI 2 (the model is from this reply; that it feeds HDMI 2 is from reply 5 and his answer to the coordinator's first questions (2026-12-02 evening, item 4), where the projector sits on the receiver's primary output); that the projector's own audio can return to it over eARC, that this model has eARC and that the return works with CEC off are **ASSUMED**, K20 | V53, K20, H30 |
| 7 | Skip the PJLink password test (H14) on his unit? (**Q7**) | "yes skip the password on my unit, although we may have to reset it. I'm not sure if it was set before now" | H14 is skipped; the read-only probe found no password (the greeting was `PJLINK 0`, which he was told, §13.3) | Q7 |
| 8 | If Wake-on-LAN undoes neither off, use IR, and is there an emitter? (**Q4**) | "The only IR emitter near the projector would be a satellite EA3 controller I have. But the goal is to never use IR, if that proves impossible we'll handle it when that becomes apparent" | never IR; decided only if H7 shows network power-on impossible | §1.4, V54 |
| 9 | Turn the laser on at every Control4 power-on, if it was left blanked? (**Q3**) | "I don't understand this question. Laser goes on when a video zone is invoked in the navigator and the chain of equipment power on is handled by normal control4 orchestration. we need to get the delays perfect or better yet poll until we know power is, know how long to wait after that until an HDMI switch will reliably switch etc etc." | **Reply 9: he did not understand the question; his words say the laser goes on when a video zone is invoked. Read as keep `UNBLANK_ON_POWER_ON` true (the recommendation built); explained again in chat 06:22 and put again in plain words at 10:41 UTC, no further reply, so this is a reading and not his confirmation (§13.2).** The rest of his reply is about delays: the driver polls until it knows, and measures how long after power-on a switch to the wanted input lands (built for the first of the two readings of his "HDMI switch"). **Which "HDMI switch" he meant is Q14 (c), put to him at 09:29 and 10:08 UTC, no reply** | V41, V42, Q14, §13.2 |
| 10 | Finish a power-on that an update interrupted? (**Q6**) | "this is a very rare edge case, but yes" | finish an `ON` interrupted by a driver update | V20 |
| 11 | No automatic following of a changed address in v1 (recommended)? (**Q2**) | "I assume then that the plan is to discover the IP address of the projector automatically? which is awesome, if so then yes, lets go ahead and make it follow IP address if it changes." | discovery and following, guarded | V34, V46 |
| 12 | Refuse AWOL's other lines (Aetherion, Valerion)? (**Q9**) | "sure thats fine, not apparent to me why this is needed though" | the driver refuses another AWOL line at the address (the LTV family only); he remarked that it was not apparent why, and was told that another line is a different platform with a different command set (§13.3). **His "not apparent" is about this refusal; the earlier passes had read it as about the 30 s guard** | §4.13, §7.1 A4, §10.1 |
| 13 | Use the `tv` proxy unless the K12 comparison shows `projector` gives something? (**Q10**) | "thats fine, what's difference in the proxies?" | `tv` unless K12 shows otherwise; the short version of the difference was explained in chat (§13.3) and the full comparison is in Q10's row | Q10, K12 |
| 14 | Documented APIs only for OS 4.x, with no 4.x controller to test on? (**Q12**) | "ok" | documented calls only | V3 |
| 15 | Opus 5.5 xhigh agents | "yes" | agents run as Opus 5.5 at effort xhigh unless he names another model | `CLAUDE.md`, V67, §12.2 |
| 16 | Apache-2.0 | "yes" | the repository is under the Apache License 2.0 (public since 2026-12-02) | `LICENSE`, `NOTICE` |
| 17 | The Control4 AV guidelines rule | "yes, should be fully AV compliant to C4 best practices" | the rule of `CLAUDE.md` and `c4-av-guidelines.md`; **and a reading for Q8, which was never on the list**: yes to projector volume and to closing every avoidable departure, except the two he chose himself (D2, D4); **a reading, not his reply to Q8: the question is in §13.4 (put to him in chat at 10:08 UTC, no reply)** | V36, V51, §8 |
| 18 | The firmware note, published with its security details cut | "yep, good" | the firmware analysis is published without its debugging and security configuration, which the driver does not need; the firmware's debugging service is not a control channel and appears nowhere in the driver | `research/04-platform-community.md`, the marks block above |
| 19 | The codename rule, carried over from the owner's other projects | "great" | one codename per X.Y, the rule kept private, each release's notes opening with the name's meaning | `CLAUDE.md`, `.github/codenames.json` |
| 20 | Only a power-on resumes after an update | "ok" | an `ON` interrupted by an update resumes; nothing else does (a lone `SET_INPUT` is not resumed) | V20, Q6 |

**What the numbers settle.** All twenty replies are matched, none by topic and none
"not recorded", and no row of §2 to §8 rests on a reply read by topic. Replies 15,
16, 18 and 19 confirm what `CLAUDE.md` already holds and change no decision of this
contract. Two questions of §13 were not on his list: **Q8**, volume (a reading of
his reply 17, whose confirmation is asked in §13.4 and was put to him in chat at
10:08 UTC), and **Q13**, picture presets (decided without asking, §13.2). Q14 to
Q16 were put to him in chat later on 2026-12-03, Q16 in part (the introduction of §13);
Q16 (c), the unasked parts of Q16 (a) and (b) (§13 intro), Q17 to Q19 and the final
approval of Q15 are **not yet asked**: none of
the twenty replies is one of them (reply 4 turned out to be Q20's answer, which is
why Q20 is not on that list). One reply is a reading and no answer: **reply 9** (Q3,
the laser), where he said he did not understand the question (§13.2). What is still
open is §13.4's four items (put in chat, none answered) and, outside them, that
one question, which was explained again in chat, put again at 10:41 UTC and waits
for his reply; the contract builds its recommendation.

**Update of 2026-12-03 to reply 1** (the owner's later message the same day, 06:33 UTC,
relayed by the coordinator; it is not one of the twenty numbered replies, and his
words are quoted in `icons-design.md` §7.1): the message decided **three things**:
the icon should resemble the film's Voight-Kampff prop **very closely, not only in
spirit** ("I want it to much more resemble the movie prop. Very closely."), in
**neo-noir pixel art** ("and be neo noir and pixel arty"), and **he accepted the
copyright risk of that himself**. "Cyberpunk" and "still conveys a sense of a
projector" are not from it: they stand from reply 1, which the message did not
withdraw. That is all the message decided. Hand-authored pixels and no title or
logo are not from it either: they are the coordinator's two rules, told to him in
chat at 06:33 UTC, and he has not objected. The message withdraws the first reading of reply 1 and is what
V35, V55 to V58, D4, Q11 and `c4-av-guidelines.md` §7 now say. **Superseded the same afternoon (§13.1a): the pixel art was turned down and the icon is the projector itself; V58 is withdrawn.**

### 13.1a The owner's answers of about 09:25 EST (V68)

At about 09:25 EST (14:25 UTC) on 2026-12-03, at the start of the hardware session, the owner answered four of
the questions that had been put to him in chat. **The coordinator relayed them in summary: the words below are
that summary and not his verbatim text.**

| Question | His answer (as relayed) | Taken as | Lands in |
| --- | --- | --- | --- |
| Q3, the laser at a Control4 power-on | unblank: yes | `UNBLANK_ON_POWER_ON` stays true; the first list's reply 9, which he had not understood, is no longer a reading | V52, §6.4 |
| Q8, volume | volume offered: yes | the audio frame is built (dormant) and offered; whether the first beta ships it waits on the gate of V51, which has not run (K13, K19, H31), so it ships off | V51, V52 |
| Q14, the delay | delay: hold the chain's next item until the projector is completely online | Q14 (a), yes: the delay is on the message the chain's next item waits for, the proxy `ON` (V38, V39), held from the projector's first answer, which on the measured unit is already an online projector (the picture is up 10 s before it, the input already reads right); the dealer's seconds are on top of that; the Powered On event and the driver's own rows stay unheld, as built; (b) and (c) were not answered separately | V38, V39 |
| Q16 (a), the projector's menu | Default Source HDMI 2; discrete inputs wanted; CEC off; HDMI Auto Detect off; no sleep timer; no fast boot | all read from the menu (H18); the manual's setup steps already ask for these; the driver offers discrete inputs only | V11, the manual's section 2 |

**The icon, in four rounds** (`icons-design.md` §7.1), kept here as the record of how his reply 1 ended: the pixel
art of the film's machine (the drafts of 09:43 UTC, turned down); round 1, renders of the projector itself in a
studio look (turned down); round 2, the projector as a faceted low-poly figurine, matte and flat-shaded, in three
variants (**chosen at 13:05 EST, 18:05 UTC: "go with round 2 icons"**; the variant the round recommended, A,
"faceted, real grey", is adopted); round 3, a sculpted figurine (turned down). The likeness of the film's prop, the
copyright risk he accepted for it and the coordinator's two rules for pixel art went with the pixel art (V58).

### 13.2 Decided without asking

Safe-side policies that no answer of his contradicts, and reads the research rules
allow. **Q3, the laser at a Control4 power-on (answered yes, about 09:25 EST, V68; the rest of this entry is how it stood before):** his reply 9 said he did not
understand the question; it was explained again in chat at 06:22, put again in plain
words at 10:41 UTC, and he has not replied. `UNBLANK_ON_POWER_ON` stays true as the recommendation built (a picture
left blanked is shown again, once, inside the power-on, and only if `AVMT ?` reads
11 or 31, a blank, V52); it is **not** his confirmation, and one word from him either way changes
one constant. Also: AQ1 to AQ8 of address-follow (V46: adopt only `LTV-3500Pro`; clearing the
address is the permanent stop; AFH1 optional, hence Q18; AQ4 a note, not a
question (its premise that the first install needs a reboot is withdrawn, V64); if K3 shows writes do not stick or ARP does not track, 1.0 ships the
search, the list and the click with no automatic move; the hub built but off;
automatic writes only on measured software; adoption only for the project's one
device); the fresh read at the start of the input step and the one-read stability
check after a landing, both reads (`INPUT_HOLD_MS` 0 switches the second off, V42);
the eARC output 4001 declared now (V53, Q-F); audio gated and built dormant (V51,
Q-A); D2 a constant (V45); picture presets out of v1 (Q13, never on his list: the
4660 preset rows have no handler and the one working command cannot be confirmed,
V14).

### 13.3 To tell the owner in the hand-back, no answer needed

**Five things were relayed to him in chat at 06:22 on 2026-12-03**: the four of the
last bullet below and, in outline, his answer 11's point, that discovery and
following will now be built (the projector broadcasts its MAC; a typed address
still wins). The same message also told him the delay point (a delay the dealer
sets before "on" is reported) and the codename note. The first four bullets are
for the hand-back: the first was told only in outline, so its detail is still to
tell, and the other three were not in that message. (Projector volume, the reading
of his reply 17, is not here: it needs his confirmation, §13.4 item 2.)

- His assumption in answer 11 is now true (**relayed in outline at 06:22; the
  detail is still to tell**): a device added with no address finds its projector
  by itself when it is the project's only device, with a click only where the
  driver cannot be sure.
- The eARC output 4001 is declared now, because the receiver is an AVR-X2600H (his
  reply 6) that feeds the projector's HDMI 2; the receiver's side of the eARC path
  is assumed and K20 checks it.
- The 30 s start-up guard stays, as his answer 4 said; K10 may show it unnecessary, and he is told before it goes (V45).
- Probe installs need no controller reboot, and neither does the first install of
  the real driver (V55).
- **Already relayed to him in chat, 2026-12-03 (06:22), so not to be put again:**
  why other AWOL lines are refused (a different platform and command set; his
  answer 12); how the `tv` and `projector` proxies differ (his answer 13), **relayed
  in short**: both are current display proxies with largely the same commands, `tv`
  is fully documented, `projector` has no capability pages and an incomplete
  published command list, and the visible difference is mostly how Composer and
  Navigator present the device, which K12 checks (the full comparison is in Q10's
  row and `av-compliance-review.md` §4.6, and was not told to him); the password
  finding (the greeting was `PJLINK 0`, so none is set; his answer 7); and the laser
  question, explained again after his reply 9 (he had said he did not understand
  it; he has not replied since, and it was put again in plain words at 10:41 UTC,
  Q3, §13.2).

### 13.4 To put to the owner in plain words (put in chat, none answered)

**Settling pass (V68): items 1, 2 and 3 and item 4 (a) and (c) are answered (§13.1a); only item 4 (b), the
receiver's ARC or eARC naming, is still not asked, and it blocks nothing. The text below is kept as it was put.**

For the hand-back the coordinator relays. Each is a real choice or needs his hands;
the contract builds the recommendation until he answers, and none blocks a build.
**Put to him in chat on 2026-12-03, in plain words (times UTC), with no reply to any:**
item 1 and the first question of item 4 (a) (what Default Source and CEC are set
to) at 09:29 and 10:08, item 2 and item 4 (b) as "a look at which Denon output
feeds the projector" at 10:08, and the drafts of item 3 at 09:43. **Only told, not
asked:** that Default Source be set to HDMI 2 after PTH2 was announced as a plan at
09:29, and was not repeated at 10:08. **Not yet asked:** item 4 (c); item 4 (a)'s
question whether Default Source may be set to HDMI 2 once the timing has been
measured; item 4 (b)'s question which HDMI output is set for ARC or eARC and what
the receiver calls its connection, which was not put in those words; and the final
approval of item 3. The 30 s guard is no longer here: his answer 4 answered it (Q20). The laser
question (Q3) is not a fifth item: it was explained again in chat at 06:22, put
again in plain words at 10:41, and waits for his reply (§13.2).

1. **The power-on delay (Q14; PTQ1 to PTQ3).** You said there needs to be a way in
   the driver to set a delay to show power on, in case the other devices in the
   chain have sequencing problems. The delay I built holds back one thing only: the
   message that tells Control4's room "this projector is now on", which is what
   Composer's and Navigator's device list show, and only after Control4 itself
   started the power-on. The driver's own status (the Power State row, and the
   Powered On event your programming lines can hang on) is always true at once and
   does not wait. Three questions. (a) Is that the delay you meant? (b) Or should
   the Powered On event wait too? That is a small separate setting I would add.
   (c) By "know how long to wait after that until an HDMI switch will reliably switch", did you
   mean the projector's own input select (the driver waits until the projector can
   take the switch and checks that it landed), or the receiver's output coming up
   into the projector (the driver cannot hold the receiver back; Control4
   programming can)? One caution: holding that message back might make Control4 skip
   a Room Off for the projector. A short check in Composer (PTK1) measures that
   first, and the delay setting ships only if it is safe; if it is not, the Powered
   On event's delay of (b) ships in its place (V39).
2. **Volume (Q8).** The list never asked about it. "Fully AV compliant" (your reply
   17) I read as yes to the projector's volume up and down and mute, for rooms that
   need them: built but switched off, and declared only if every check passes and
   your receiver room is unaffected. Is that what you meant?
3. **The icon (Q15).** The drafts went to him at 09:43 UTC, with the question whether
   this is the right direction and whether he wants another round on the 16 px; no
   reply. Still to ask: one look at the committed `--inspect` sheet when it exists.
   It gates the release, not any merge.
4. **Your hands and eyes (Q16).** Three things only you can do. (a) The projector's
   menu: what Default Source is set to and whether CEC is off (your rule is that
   nothing relies on CEC; the sound-return check of H30 runs with it off; put at
   09:29 and 10:08); and, once the timing has been measured, may Default Source be
   set to HDMI 2, so the projector comes up on the receiver's input? (told as a plan
   at 09:29, **not yet asked**). (b) The receiver's menu, read once and changed in no
   way: which HDMI output is set for ARC or eARC, and whether the receiver calls its
   connection eARC or ARC (K20); the Windows session reads what Composer shows of the
   receiver's driver, but not the receiver's own menu (put at 10:08 only as "a look
   at which Denon output feeds the projector"; this question as worded is **not yet
   asked**). (c) In the hardware session, one keypress when the picture appears and
   one when the laser lights, in each boot, so the timings carry your eyes (PTH2)
   (**not yet asked**).
