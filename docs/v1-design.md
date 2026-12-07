# v1 contract: the AWOL Vision LTV-3500 Pro driver

> **Contract, 2026-12-02, amended 2026-12-03.** (Written as design only: the
> code of version 1 has since been built against the fake projector and
> merged, and the amendments of 2026-12-03 after it; the settling amendment
> (V68), below the sixth pass, is the pull request that follows the hardware
> session.) Every agent that builds
> v1 works against this text; a change goes through the coordinator.
> It is written from the research in [`research/`](research/00-summary.md),
> the two edge-case notes ([`edge-cases-projector.md`](edge-cases-projector.md),
> [`edge-cases-control4.md`](edge-cases-control4.md)), the AV guidelines
> checklist ([`c4-av-guidelines.md`](c4-av-guidelines.md)) and the fake
> projector's contract ([`fake-projector-design.md`](fake-projector-design.md)).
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
> ([`power-timing-design.md`](power-timing-design.md),
> [`address-follow-design.md`](address-follow-design.md),
> [`av-compliance-review.md`](av-compliance-review.md),
> [`icons-design.md`](icons-design.md)), whose decisions are folded here once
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
> **Amended 2026-12-06 by #68, the owner's decision** ([`hdmi-audio-design.md`](hdmi-audio-design.md)). This
> contract stays 1.0's: `awol_projector.c4z`, build 40, keeps the audio inputs 3000 to 3003 and §3 its frame.
> 2.0, from beta 5, declares no audio inputs 3000 to 3002 (an HDMI input carries the picture and the sound in
> one connection) and `audio_consumer_count` 1, removed by an update in place although an update should only
> add connections: departure D7 in [`c4-av-guidelines.md`](c4-av-guidelines.md). `SET_INPUT` still takes 3000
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

## Precedence, numbering and the fold (2026-12-03)

Four documents of 2026-12-03 sit beside this contract. They **stay the
contracts for their topics**; this file is amended **by reference**: it says
what they decide, folds in place only the tables that machines read, and gives
each document a pointer row in §2.

| Document | Topic | What it adds | Pointer row |
| --- | --- | --- | --- |
| [`power-timing-design.md`](power-timing-design.md) (`PT`) | the report delay, readiness, the input step, the timing row | PT1 to PT13, TR1 to TR6, PE1 to PE28, PTA1 to PTA7, PTH1 to PTH3, PTK1, PTK2, PTQ1 to PTQ5 | V33 = PT1 to PT13 |
| [`address-follow-design.md`](address-follow-design.md) (`AF`) | finding the address, adoption, following, the switch, the action, the record, the hub | AF1 to AF28, the cases DS, FW, CT, MD and FM, AFA1 to AFA6, AFK1, AFH1, AFC1, AQ1 to AQ8, departure AF-D1 | V34 = AF1 to AF28 |
| [`icons-design.md`](icons-design.md) (`IC`) | the device icon | I1 to I11, O1 to O5, K17, departure D4 | V35 = I1 to I11 + K17 + D4 |
| [`av-compliance-review.md`](av-compliance-review.md) (`AR`) | audio (volume and mute), the pass over the build, the verdicts on the A rows | its section 5, findings 1 to 14 of its section 9, A91, A92, H30, H31, K19, Q-A to Q-G | V36 = audio (review section 5, A91, A92, H30, H31, K19) |

**Where texts differ, the order is:**

1. the decision set of 2026-12-03 as recorded in §2 (V37 to V67), in §11.5 (the
   hardware session, whose rules V41 and V65 fix) and in §13;
2. for the report delay, readiness, the input sequence and the timing row,
   `power-timing-design.md`; for the address, the switch, the record and the
   hub, `address-follow-design.md`; for audio and for its A-row verdicts,
   `av-compliance-review.md` section 5 and its verdicts; for the icon,
   `icons-design.md`;
3. this file's earlier text.

**Numbering.** Every id a sibling document adds carries its prefix and is
permanent: it is never renumbered, here or there. v1's own numbers (V, AC, H,
K, C, Q and A) stay as they were. `P<n>` on its own is a work part of §12.2
("agent P17"); a case of `edge-cases-projector.md` is always written "EP P17" and
an art rule of `icons-design.md` §6 "IC P14", so the three never meet bare. This
file adds V33 to V67 (§2), ARA1 to ARA4
(§1.3), H30, H31, K17, K19 and K20 (§11.5) and Q14 to Q20 (§13; Q20 is answered, by his answer 4). The first drafts'
collisions (V33 to V37, AC11 to AC14, H26 and K17, each claimed more than once)
are gone, because the revised contracts prefix everything they add; the
"ledger the coordinator must resolve" of `av-compliance-review.md` section 10
is **stale**: K17 is the icon check alone, and H30, H31, K19, A91 and A92 are
final as that review defined them (A91 and A92 as redefined there). Renumbering
would rewrite four documents, the specs, the code comments and the issues for
nothing.

**What is edited in place.** Only the tables that machines read: §3.1 to §3.10
(`tests/spec/ledger_spec.lua` parses them by heading, so the frame must live in
this file), §6.4 and §11.5. Everywhere else this file keeps its earlier text and
marks the change **Amended 2026-12-03**, with the V-number; the amendment wins
by the order above. Nothing is deleted, so section numbers and the citations in
code, specs and the manual stay valid.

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

## Marks, sources and check names

Projector facts carry the fake projector's marks: **UNIT** (seen on the
owner's unit), **FW** (read in AWOL's public firmware, build 20250506, the
build the unit runs), **DOC** (AWOL's own documents and drivers), **SPEC**
(the PJLink specification as `03` describes it), **REPORTED** (a third
party), **ASSUMED** (our inference). Control4 facts carry **SDK** with the
reference file, or **HOUSE** (measured on this controller by the owner's Hue
or Modern Forms project).

| Key | Source |
| --- | --- |
| `00` … `05` | [`research/00-summary.md`](research/00-summary.md), [`01-vendor-docs.md`](research/01-vendor-docs.md), [`02-existing-drivers-teardown.md`](research/02-existing-drivers-teardown.md), [`03-pjlink-wol.md`](research/03-pjlink-wol.md), [`04-platform-community.md`](research/04-platform-community.md), [`05-control4-side.md`](research/05-control4-side.md) |
| `08` | [`research/08-firmware-reread.md`](research/08-firmware-reread.md), the firmware re-read of 2026-12-02 (`FP` R1–R3). **Where it differs from `00` or `04`, `08` wins**: port 4660 has no reachable query, its absolute volume and mute on/off rows are stubs, its picture-preset rows have no handler, and key 202 does nothing |
| `EP` | [`edge-cases-projector.md`](edge-cases-projector.md): cases A1–A9, S1–S7, P1–P18, T1–T12, N1–N8, R1–R7, AU1–AU8 (P17, P18, R7 and AU1–AU8 added 2026-12-03; cited as "EP P17", never bare, because agent P17 of §12.2 is a work part); checks H1–H20; questions Q1–Q6 |
| `EC` | [`edge-cases-control4.md`](edge-cases-control4.md): cases L1–L18, N1–N12, R1–R19, P1–P10, M1–M10, T1–T9, X1–X8; checks K1–K12; questions Q1–Q4; its section 14 (added 2026-12-03) gives the decision for every case that changed and indexes the cases the sibling contracts added (CT, MD, PE) |
| `AV` | [`c4-av-guidelines.md`](c4-av-guidelines.md): items A1–A92 (A91 and A92 added 2026-12-03) |
| `FP` | [`fake-projector-design.md`](fake-projector-design.md): rules (PJ1, K3, PW2 …), switches (§1.7), faults (§5), read-only probes C1–C14, state-changing checks G1–G9, firmware research R1–R3 |
| `PT` | [`power-timing-design.md`](power-timing-design.md): decisions PT1 to PT13, truth rules TR1 to TR6, cases PE1 to PE28, criteria PTA1 to PTA7, hardware checks PTH1 to PTH3, Composer checks PTK1 and PTK2, questions PTQ1 to PTQ5 |
| `AF` | [`address-follow-design.md`](address-follow-design.md): decisions AF1 to AF28, the cases DS, FW, CT, MD and FM, criteria AFA1 to AFA6, checks AFK1, AFH1, AFC1 and K3a to K3g, questions AQ1 to AQ8, departure AF-D1 |
| `AR` | [`av-compliance-review.md`](av-compliance-review.md): section 5 (audio), findings 1 to 14 (§9), the A-row verdicts (§11), checks H30, H31 and K19, questions Q-A to Q-G |
| `IC` | [`icons-design.md`](icons-design.md): decisions I1 to I11, the art rules O1 to O5 (their old "original, never a copy" wording is superseded by V58 and already rewritten in that document), the Composer check K17, departure D4 |
| `SC` | [`scaffold-design.md`](scaffold-design.md) |
| `API x/y`, `FUND x/y`, `XML x/y`, `PP x/y` | `~/c4-tools/reference/docs-driverworks-{api,fundamentals,xml,proxyprotocol}/source/includes/x/y.md` |

**Checks.** H1–H20 are `EP` §9's; K1–K12 are `EC` §12's; C1–C14, G1–G9 and
R1–R3 are `FP` §8's. This contract adds **H21–H25** (projector) and
**K13–K16** (Composer and controller), defined in §11.5. The amendments of
2026-12-03 add **H30** and **H31** (volume and mute on the unit), **K17** (the
icon in Composer), **K19** (audio in Composer), **K20** (the receiver's side of the eARC output), **PTH1–PTH3** and **PTK1,
PTK2** (power timing), **AFK1**, **AFH1**, **AFC1** and the lettered steps
K3a–K3g and K3r (the address; K3, K8 and K9 are strengthened), also defined in
§11.5. K18 is withdrawn, H26–H29 are not used, and `FP`'s G9 (`%2SVOL`) is
retired: the volume path is the 4660 step. One numbering only:
the guidelines' own probe table (`AV` §5) numbers R00's list H1–H5; those map
to this numbering as AV-H1 = H1 + H7b, AV-H2 = H7, AV-H3 = G1 + H15 + G4 +
H22, AV-H4 = H4, AV-H5 = K9.

**Placeholders only** (`SC` §2.2): projector 10.0.2.160 (moved 10.0.2.161),
controller 10.0.2.10, receiver 10.0.2.170, VM 192.0.2.7, MAC
`00:00:5e:00:53:01` (another unit `00:00:5e:00:53:02`), password
`TEST-PASSWORD-NOT-REAL`, "Example Room". The driver's texts say it speaks
the PJLink protocol; they never claim compliance or use the logo. The
firmware's debugging service is not a control channel and appears nowhere in
the driver.

---

## 1. Purpose, acceptance criteria, non-goals

### 1.1 Purpose

AWOL's own driver drops commands: a press often lands only on the second try,
power included, with no pattern (owner, `CLAUDE.md`). The cause is on the
wire: Director holds a socket to a PJLink server that serves one line per
connection on one thread with no timeout, so a press goes into a dead socket
or waits behind a held thread (`00`, `02` "Why commands are dropped", `04`
§2.1; UNIT for the 30 s holds). v1 is a driver whose **every command lands
the first time, every time, and which knows whether it did**, for every
configuration the projector allows, with the house (projector behind a Denon
receiver's main output, one HDMI input, the receiver owning audio and
switching, OS 3.4.3) as the configuration it is tested in.

### 1.2 What "lands" means

Every Control4 command ends in exactly one **outcome**, kept as one outcome
record (§4.15): in the surface's history, in one log line, and in Last
Action.

| Outcome | Meaning | Event |
| --- | --- | --- |
| **landed** | a read of the projector shows the effect, within the command's window | Powered On / Powered Off / Input Changed as they apply |
| **accepted** | the projector acknowledged it, and either no read exists that could show the effect (a key) or the read that would show it could not be made (an input or a blank while PJLink cannot be read); the text says which | none |
| **failed** | the window ended without the read showing the effect, or nothing could be sent; the text names what was seen and the likely cause | Power On Failed, Power Off Failed or Command Failed |
| **refused** | not sent, with the reason. A **fault** (no MAC, no address, the identity held, another device or AWOL line at the address) fires the command's failure event; a **rule** (V31's guard, an input the projector lacks, a key while the projector is off or starting, a key while another is in flight, a command the projector does not support, a parameter outside its LIST) fires none | as said |
| **superseded** | a later Control4 command replaced it before it was sent (the last command wins) | none |

What counts as the read for each command is §5.7's table. A receipt (`OK`,
`k01y`, a clean close) is never reported as landed (`EP` rule 3).

**Which commands make a record.** Every programming command of §3.10, every
Composer action of §3.6 and every proxy command that acts or is refused
(§4.16) makes exactly one. A command folded into a running one of the same
kind shares its record (`EC` R1): `ON` and `SET_INPUT` in either order, each
possibly twice, while the projector is off or turning off, make one `on`
record naming the input; `SET_INPUT` while on makes one `input` record; a
second `OFF` while turning off joins the running one and writes nothing
again. A held key (`START_x` … `STOP_x`) makes one `key` record when the hold
ends, with the number of presses; a plain press makes one. **Informational**
proxy commands make none: `GET_DEFAULT_INPUT`, `DISCONNECT_OUTPUT`, a `STOP_`
of a key with nothing held, and `PASSTHROUGH` itself (ASSUMED, §4.16; the command it carries is
counted). Changes seen outside Control4 make records with `from = "outside"`
(§4.8); they are not command outcomes and AC1 does not count them.
**Amended 2026-12-03 (V37):** a run of same-direction volume steps, each within
`VOL_BURST_MS` of the last, shares one record, written when the run ends and
carrying its step count ("Volume: 7 steps up accepted"); a bounded volume ramp
(`START_VOL_*`) is one record the same way (ARA1). What an automatic address
act does (an adoption, a follow, an undo, a dealer's edit that forgets an
adopted MAC) is an **address record**: it goes to Last Action and to a ring of
its own, is not a command outcome, fires no event and counts neither in AC1's
tally nor in the 50-record history (§4.15). A click on the action **Use This
Address** is an action and makes its one record like every action.

**Windows** (the latest an outcome may come; specs use these):

| Command | Window |
| --- | --- |
| `ON`, with or without an input | `WAKE_WINDOW_MS` + `BOOT_WINDOW_MS` + the Power On Delay + `INPUT_AFTER_READY_MS` + the Input Switch Delay + `INPUT_WINDOW_ON_MS` + `INPUT_HOLD_MS` from receipt, the two delays being the values read at receipt (at most about 483 s with the settled windows of 120 s and the maxima, 604 s before the session measured them, under `store.MAX_INTENT_S`; V38, V42, V68). **Amended 2026-12-03:** an `ON` that waited for the report ends at the release, a failed or an accepted one at once |
| `OFF` | `OFF_WINDOW_MS` after the off is written (the confirming OK of V68 is part of it and does not restart it); an `OFF` received while waking ends when the late boot is put back off, or `LATE_ADOPT_MS` after receipt (`stayed_off`) |
| `SET_INPUT` while on | `INPUT_WINDOW_MS` |
| Picture Blank | its exchanges (a read for Toggle, the set, its read-back, one re-send and its read-back), each at most `CONNECT_MS` + `GREETING_MS` + `REPLY_MS`, plus its wait in the queue |
| a key | `CONNECT_MS` + `GREETING_MS` + `KEY_REPLY_MS`, plus its wait in the queue |
| a volume step or run (audio frame only) | the step's exchange; a run ends `VOL_BURST_MS` after its last step; a ramp at `VOL_HOLD_MAX_MS`, `VOL_HOLD_MAX_STEPS`, a stop, an `OFF` or a failure |
| mute (audio frame only) | as Picture Blank: its exchanges (the set, its read-back, one re-send and its read-back), plus its wait for the AVMT lane |
| a held key | `KEY_HOLD_MAX_MS` after the hold began, plus one key's window |
| a refusal | the next 1 ms timer |
| Test Connection | its exchanges |
| Find Projector | 5 s after the search |
| Use This Address | its three reads, the write and its read-back (§4.22) |

### 1.3 Acceptance criteria

Each is a test (§11) or a hardware record (§11.5).

| # | Criterion | How it is tested |
| --- | --- | --- |
| AC1 | One Control4 command, one outcome record, within its window (§1.2); never silence. | Specs over every command of §3.10, every action of §3.6 and every acting proxy command of §4.16, reading the surface's history (§4.15) before and after: exactly one new record each, sequence numbers without a gap. **Amended (V37):** one record per command, or per volume run (ARA1); address records are not commands and stay outside the tally and outside the 50-record history; the sequence numbers of command records still have no gap. |
| AC2 | **The owner's complaint, as cases.** From standby, after an idle gap of 0 s, 31 s, 5 min and 1 h (fake time), one `ON` with one `SET_INPUT` lands on the first press: the projector boots and the input is confirmed by read-back. The same for one `OFF` from on, one `SET_INPUT` while on, one key while on. | `complaint_spec.lua` against the Lua fake (`FP` §7.5), profile `ltv3500pro`; the fake's log counts exactly one wake sequence, one standby, one input line, one key. **Amended (V37):** the case also runs with `Power On Delay (s)` at 15 s (PTA1). |
| AC3 | **The held thread.** With `FP` fault `holder` (30 s holds, back to back, as the unit showed): once the driver's own PJLink exchange has waited `GREETING_SLOW_MS` for its greeting, the first queued input or key (but Home) starts on 4660 at once, beside it, never tries PJLink, and ends accepted (an input says it could not be confirmed: every read-back needs PJLink, `08` R1.1); a PJLink-only command (laser blank, Home) and the driver's reads wait and end with "PJLink held by another system" within their window. The driver abandons a PJLink connection only on a `busy` outcome, one per such outcome, never more than `PJLINK_BUSY_LIMIT` in a row before a rest; a try the holder happens to let through is served normally and counts as an answer. | Spec with the fault on; the fake log shows every driver connection on 4352 either carrying its line or ending in a `busy` outcome, never two of the driver's own connections to 4352 at once, and no third abandoned one without a rest between. |
| AC4 | **Never twice.** A key and the 4660 standby are injected at most once per Control4 request, even when the reply is late (`reply_delay` 8 s) or lost (`lose_reply`). | Fake log counts. |
| AC5 | **4660 never merges two commands.** | Fake log: no `unmatched` chunk from the driver in any spec. |
| AC6 | **Nothing commands the projector unbidden**: zero state-changing lines from the driver at add, start-up, Director restart, update, address change, identity change and delete; at most the bounded resume of an `ON` interrupted by an update (V20). | Specs per lifecycle path, asserting the fake's executed actions are empty. **Amended (V37):** an adoption or a follow writes the **Network page's address**, never a line to the projector; every read it sends is one the house rule allows (AFA4); adoption and follow write no projector line, and the dealer's `Use This Address` click writes none either. |
| AC7 | **Notify the truth only**: every `ON`, `OFF` and `INPUT_CHANGED` sent to the proxy follows a read that shows it; v1 sends no `MUTE_CHANGED` or `VOLUME_LEVEL_CHANGED` (no channel reads them back, `08` R1.5). | Spec helper that pairs each notification with the evidence record before it. **Amended (V37):** a proxy `ON` that waited for the delay pairs with evidence at least the delay earlier **and** a contact within `FRESH_READ_MS` before it (PTA2); `MUTE_CHANGED` follows only a discrete mute that was written and read back equal (ARA2); `VOLUME_LEVEL_CHANGED` is never sent. |
| AC8 | **Survives restart and update**: after `DIT_UPDATING` in the middle of a wake, the `ON` resumes until its deadline; after `DIT_STARTUP`, nothing is sent and the proxy is told what a read shows. | Specs. |
| AC9 | **On the house**: in the cutover sitting (§9.2, step C4) three cycles of a source pick and Room Off, with random gaps, need no second press, and Last Action shows each landed; after each cycle WS pastes the device's `Power-On Timing`, Last Action and Power State rows into the issue, which is free evidence from the real receiver chain for PTH2's rule (V41). | Hardware record in the issue, the three timing rows included. |
| AC10 | **Afterwards**: the driver counts, in Last Action history and the log, every outcome other than landed or accepted. A long-horizon soak is not a release gate (`CLAUDE.md` "No long test waits"); `docs/status.md` reports the count after the first weeks. | Status note. |

**Criteria added 2026-12-03** (V37). PTA1 to PTA7 are `power-timing-design.md`
§10.6, AFA1 to AFA6 are `address-follow-design.md` §12.1, adopted as written;
ARA1 to ARA4 are defined here. The audio criteria run with `AUDIO_FRAME` true;
with it false the refusals of §4.16 still pass.

| # | Criterion | How it is tested |
| --- | --- | --- |
| PTA1 | **The delay.** With `Power On Delay (s)` N and a Control4 `ON` that wakes the projector, the proxy `ON` follows the first contact by at least N s, and never when silence is confirmed, a Control4 `OFF`, a stop or a state change out of BOOTING and ON comes first. Power State, `POWER_STATE`, `IS_ON`, Powered On, Turned On Outside Control4, Current Input and Status's state words are identical to N = 0 at every step. With N = 0, no Control4 `ON`, a found projector, an outside boot or a late adoption the proxy `ON` is v1's. | Specs with the Lua fake, N in {0, 5, 120} and each cancelling cause; a refresh during a hold changes no row. |
| PTA2 | **Truth only, as amended.** Every proxy `ON` sent after a hold pairs with evidence at least N s earlier, a contact within `FRESH_READ_MS` before it and no confirmed silence between; every other `ON` pairs with its own evidence, as AC7; the `ON` precedes any `INPUT_CHANGED` of the boot; a cancelled hold sends no `ON` and drops a held `INPUT_CHANGED`; Powered Off never fires for a boot whose Powered On did not. | The AC7 helper, extended; power cases for PJLink busy, off and password-protected, and a slow read. |
| PTA3 | **Readiness.** With the defaults ready is v1's: a PJLink answer and 5 s since the first contact, found at once, and 4660's rule while PJLink is unusable (`ready_4660` included). With `TVAPP_EVIDENCE` on, `31` to `34` twice ends BOOTING at the second read, never before a PJLink answer, and `ERR3` or `0` resets the run. The recorder and the run are cleared wherever `first_up` is. | `readiness_spec.lua` (pure) and `power_spec.lua`. |
| PTA4 | **The input after a boot.** With a late TV app and lost sets the `ON` lands within the window by repeats; no set precedes the step's start + margin + `Input Switch Delay (s)`; none is sent when the fresh read already shows the input; a set follows a disagreeing read (rechecked after the wait); a repeat follows a disagreeing read and at least the gap after the previous set; the hold read never sends; a reverted hold read ends the `ON` failed `input_reverted`; failed and accepted end at once. | `inputs_spec.lua`, `power_spec.lua`, `complaint_spec.lua` with the fake's `timing.<kind>.picture_s` late and `input.from_android` = `ignored`. |
| PTA5 | **The PJLink thread.** In a boot never two of the driver's own exchanges at once; none before something answered; at most one `INPT ?` per `POLL_TRANSITION_MS` before ready (the four identity reads and the unblank pair aside); after ready only `POLL_ON_MS` polls; at most one refresh read at a release; no `IRES` line in the fake's log. | Fake log counts. |
| PTA6 | **The row and the frame.** `Power-On Timing` names every stage reached with its time from the Wake-on-LAN (or the first contact) and reads the none text after every late init; the ledger holds the new writable properties with types, ranges and defaults. | `texts_spec.lua`, `surface_spec.lua`, `awol_ltv3500_driver_spec.lua`, `ledger_spec.lua`. |
| PTA7 | **One writer of the input.** While a Control4 `ON` runs and its input step has not finished a `SET_INPUT` folds into it (one record) and starts no sequence; afterwards it is a lone one with V11's profile. | `proxy_spec.lua`, `power_spec.lua`. |
| AFA1 | A device with no address and one eligible projector on the segment, the only device of this driver in the project, ends addressed and identified with no click and no write while an address is present or pending. | `lifecycle_spec.lua`, `address_spec.lua` (fake runtime switches). |
| AFA2 | After the fake's `address` event a device ends at the new address with no click: within `CONFIRM_MS` + `SETTLE_MAX_MS` (40 s of fake time) of the fake's `%2LKUP`, and within that plus `SEARCH_WINDOW_MS` without one; every command lands (the wake included). | `complaint_spec.lua`, `projector_e2e.lua`. |
| AFA3 | An address changed by hand is never overwritten: in every case of FW4 to FW6 and CT10 to CT13 the address on the page after the sequence is the dealer's, **including an edit that raised no callback**. | `address_spec.lua`, `lifecycle_spec.lua`. |
| AFA4 | No state-changing line of any kind and no PJLink digest goes to an address whose identity is not checked and confirmed; a read at a candidate is one of `CLSS ?`, `SVER ?`, `INF2 ?` with no digest. | The fake's log shows nothing else. |
| AFA5 | A command that arrives between the move and the follow lands (FW29): no Power On Failed or Power Off Failed, no `identity_held` refusal, no state-changing line before the confirmation. | `complaint_spec.lua`, `power_spec.lua`. |
| AFA6 | A follow raises no Attention item, no Needs Attention event and none of power events 1 to 4, and writes no `awol.seen` (AF27). | `power_spec.lua`, `complaint_spec.lua`. |
| ARA1 | **One record per volume run or mute; ramps end by their bounds.** A run of same-direction steps within `VOL_BURST_MS` makes one record with its count; a `START_VOL_*` ramp ends at the first of `VOL_HOLD_MAX_MS`, `VOL_HOLD_MAX_STEPS`, a `STOP_VOL_*`, an `OFF` or a failure; a step is never repeated after a lost reply. | `volume_spec.lua`, `lifecycle_spec.lua`, with the fake's `lose_reply` and `reply_delay`. |
| ARA2 | **`MUTE_CHANGED` only after a discrete mute written and read back equal**, never after the toggle key or a change made outside Control4; `VOLUME_LEVEL_CHANGED` never. | The AC7 helper; `proxy_spec.lua`, `volume_spec.lua`. |
| ARA3 | **Mute and blank never interleave** (one AVMT sequence at a time, no queue-key coalescing between them), and a Toggle of the laser from an unknown stored state refuses `blank_unknown`. | `avmt_spec.lua`, `picture_spec.lua`: a mute inside a blank's set-to-read-back window and a blank inside a mute's, each ending with both records right. |
| ARA4 | **The new 4660 frames' `no_reply` never marks the server mute** (`K01_AUDIO_COUNTS_TOWARD_MUTE` false until H30 and H31 record every acknowledgement). | `transport_spec.lua`. |

### 1.4 Non-goals (v1)

- No HDMI-CEC reliance; no internet; no cloud endpoint, update check or
  lookup (`CLAUDE.md`).
- No Android apps, mini-app inputs (`RF_MINI_APP`) or app launch (`AV` A43);
  the Android home is reachable only as the Home key.
- No IR (owner, 2026-12-03: the goal is never to use IR; the only emitter near
  the projector is on a satellite EA3 controller; if H7 shows network power-on
  impossible it is decided then, `AV` A42; a connection can be added later
  with no reboot).
- No other AWOL line: an Aetherion or Valerion at the address is refused
  (`EP` A4, Q6); other LTV models that share the firmware (LTV-2500,
  LTV-3000 Pro) are driven the same way, not claimed as tested.
- **Amended 2026-12-03 (V46):** the address is found and followed under
  `address-follow-design.md`. Still out: no scan or unicast sweep, no adoption
  among several candidates or several devices, no overlay address, no
  automatic address write on controller software that was not measured (AF22,
  AF24, AF1); no IRES read in the driver (PT9); no re-select on a missing
  signal (PT10); no hold on the driver's own truth rows (PT1).
- No room driving: the driver never selects sources or turns rooms off (`AV`
  A18; `EC` R11).
- None of 4660's settings commands: locks, restore defaults, language, clock,
  setup wizard (`EP` §7). No `POWR 1` ever.
- **Amended 2026-12-03 (V51, V52):** volume steps and mute are built dormant
  and declared only if the audio gate passes. Never a volume level and never a
  read-back of volume or mute: no channel reads either back, absolute volume
  and discrete mute over 4660 are empty stubs, PJLink `SVOL` never replies, and
  PJLink's audio mute shares one stored value with the laser blank (`08` R1.2,
  R1.5, R2.2, R2.3).
- No picture presets in v1: the 4660 preset rows have no handler, and the
  one working picture-mode command answers `k01n` even when it works (`08`
  R1.2). No laser-level control either (the 4660 "power light" row is
  unexplored, `08` "Still unknown").
- No PJLink SHA-256 authentication: the firmware has MD5 only (`EP` S3, FW).
- No lamp hours or error status: the projector reports neither (`00`).
- **Amended 2026-12-03 (V49):** the hub that shares the UDP 4352 listener
  between the devices of this driver is built dormant (`SHARE_UDP` false) and
  ships on only after K8, K9a and AFK1 pass; until then the second device polls.
- No PJLink compliance claim, no logo, no certification claim (`AV` A90).

---

## 2. Decisions

Numbered V1 … (V for v1). "Pending" rows name the check, the default the
code is built with, and what changes if the check goes the other way. The
switch and constant names are those of §6.4. **V33 to V67 were added on
2026-12-03**: V33 to V36 point at the four sibling contracts (the precedence
block above), V37 to V67 record the decision set of that day, and **V68 the
settling contract that followed the hardware session**; an earlier row
that one of them changes carries an **Amended 2026-12-03** line in its Status
cell and is otherwise as it was.

| # | Decision | Reason and source | Status |
| --- | --- | --- | --- |
| V1 | **One driver**, `src/awol_projector/` → `awol_projector.c4z`, Composer name and creator as `SC` §2.1. | `SC` §2.1; `EC` §11 item 1. | Settled. |
| V2 | **Proxy `tv` on binding 5001**, `primary`, connection class `TV`. Nothing in the Lua depends on the proxy type: the proxy glue handles the union of both proxies' commands (§4.16). | `05` §1.2 (documented capabilities, maintained template); `AV` A1, A34; stock driver uses `tv` (`02`). | **Pending K12.** Default `tv`. If K12 shows `projector` gives Composer or Navigator something the owner values and costs nothing `tv` gives: `driver.xml`'s `<proxy>` text and 5001's class change to what K12 records; no Lua changes. Must be settled before the first device exists on the house. **Amended 2026-12-03 (V64, V65):** K12 and K4 are extended (§11.5). **Amended 2026-12-04 ([`projector-driver-design.md`](projector-driver-design.md) O1, O2, F1 to F3, L3, L5):** release 1.0 shipped `tv` and keeps it; from 2.0 the driver is the `projector` proxy, class `TV` on 5001, in a new package, `awol_ltv3500.c4z`, and no further build of the tv package is made. K12 did not run (the beta's B1 and B2 read the frame). The Lua now reads its own proxy: a device whose proxy is not `projector` sends nothing (L3), and a d-pad hold is one press (L5). |
| V3 | **Minimum OS 3.3.0**, and a run-time check of `C4:GetVersionInfo()` (API `5_director_command/_2-GetVersionInfo.md`): on an older controller Driver Version says so and the driver runs on. Nothing from 3.3.1 or 4.x is required: no `CreateServer` identifier, no `PortInUse`, no ping, no `PREV_DEV_LIST`, no 4.0 UDP extras. | Every call used is 2.10.0 or older except `sort_order` (3.3.0); `05` §6; `AV` A83. | Settled. OS 4.x: documented calls only, no 4.x test controller (owner question Q12). |
| V4 | **The driver owns every connection** with `C4:CreateTCPClient()` (API `14_lua_tcp_client/`, "route C"). Static connection 6001 exists only so the dealer types the address on Connections ▸ Network and `C4:GetDeviceMAC(6001)` has a binding to look up; the driver never calls `C4:NetConnect` on it, and its port flags are all False. | `EC` §3.1, rule 1; `05` §3.1 (route A superseded on 4352); HOUSE: the Hue project's `bridge/sweep.lua` ran `CreateTCPClient` connects on this controller (OS 3.4.2): refused at once with error 111, `Close` cancels a pending connect and `OnError` follows. `Write` and the reads have not run on the house; `Write` has no page of its own and appears in the SDK's example in `14_lua_tcp_client/_1-Overview.md`. | **Pending K1, K2, K14.** Default route C. If K1 shows Director connects a static port whose flags are False: 6001 declares TCP 4660 only (a Director-held 4660 socket blocks no one, FW `04` §2.2), decided before release. If K14 shows the client unusable for a write and a read on 3.4.3: a second back end of `common/tcp_tx.lua` on `NetConnect`/`NetDisconnect` per exchange on 6001 (route A, `EC` §3.1), same interface. **Amended 2026-12-03 (V46, AF-D1):** the driver moves the address of 6001 with `C4:SetBindingAddress`, without `NetConnect` (departure AF-D1, measured by K3b and K3g); it still opens no Director connection. |
| V5 | **TCP 4352: one line per connection.** Connect only with the line ready; read the greeting; write the line in the same callback that read the greeting; read one reply; close. Never a connection that might not carry a line. Never a second line on a connection. | UNIT (one command per connection, `00`); FW (one thread, no timeout without a password, `04` §2.1); `EP` T1, T2; `FP` PJ1–PJ5. | Settled. **Amended 2026-12-05 ([`projector-driver-design.md`](projector-driver-design.md) §11, G1, #55):** a connection given up before its greeting carries a line written before the greeting: the harmless `%1CLSS ?` (a standard read, no digest), written before anything can close it, so that the projector's thread, whenever it reaches that connection, reads a line, answers and closes it itself, whatever the controller's Close does. The same line ends a greeted connection whose greeting ends the exchange with the caller's line unsent, except one greeted `PJLINK ERRA`, where the projector refused the session and waits for no line. The caller's own line is never written on a connection given up, so there is still one line per connection. A greeting at an address the binding has left gets nothing of the caller's, only the harmless read (AF8, AF21), and a password-protected host answers that read `PJLINK ERRA` and closes. Every connection that carries a line (the caller's or the harmless read) is closed with flush, because `Close(false)` drops a write still queued (API `14_lua_tcp_client/_2-Close.md`), and nothing is written after a Close. That the projector reads a line written before its greeting is [assumed] from FW `08` R2.1 and holds in both fakes; it is not yet seen on the unit. |
| V6 | **TCP 4660: one kept connection**, opened on first use (or kept from the first probe the projector accepts), one frame per `Write` with `TCP_NODELAY` on, the next frame only after the previous one's reply or deadline, closed and reopened after any timeout, and closed when the projector goes off. | FW: each read of up to 100 bytes is matched whole, value rows by a pure 5-byte prefix; one thread per connection, no idle timeout, and a thread whose peer closes returns **without closing its socket**, so a connection per command would leave a socket behind on the projector each time (`08` R3.1, R3.3); `EP` T6, T11; `FP` K3. | **Pending H6, H21.** Switch `K01_KEEP` (default true). If H6 shows a kept connection dies while the projector stays on: one connection per command, and H21 measures what that leaves behind. |
| V7 | **Reads come from PJLink only; actions follow a route table** (§4.5). Every read-back (`INPT ?`, `AVMT ?`, identity) and the liveness poll while on use PJLink, because 4660 has no reachable query (`08` R1.1). Input and keys go to PJLink first, with 4660 as fallback **only when nothing was written on PJLink**; laser blank and Home are PJLink only; the off path is V9's; while off, the probe is a 4660 connect. **A command with a second route never queues behind an occupied PJLink**: once one of the driver's own PJLink exchanges has waited `GREETING_SLOW_MS` for its greeting, PJLink is not usable (`pjlink_slow`) and the first queued user input or key (but Home) starts on 4660 beside it (§4.7). | `08` R1.1, R1.2; `00` "What each channel can do" as corrected by `08`; `EP` S1, T1, rule 9 ("a fallback across servers is automatic only where the meaning is the same"). | **Pending H4/K11, G1, G6, H21** (and H4 tunes `GREETING_SLOW_MS`). If PJLink is still held by another client after the stock device is disarmed, or G1 shows `RCNC` slow: `ROUTES` puts 4660 first for input and the eight shared keys (a table change in `config.lua`). Reads stay on PJLink whatever happens. **Amended 2026-12-03 (V52):** the routes `mute_set`, `mute_read`, `mute_key` and `vol_step` are added, dormant until the audio gate (§4.5). |
| V8 | **Power-on = Wake-on-LAN, then readiness, then the input.** Burst, probe, first answer, boot settle, input with read-back (§6.1). `POWR 1` is never sent. | FW: `POWR 1` does nothing (`04` §2.1); DOC: power-on only by Wake-on-LAN (`01` §1.2); `EP` P5, rule 7; `AV` A3. | Settled; the timings are **measured 2026-12-03** (H7, PTH2; §6.4, V68): a ping answers 18 s after the wake, PJLink 41 to 43 s, and the source picture shows 30 to 33 s after it. **Amended 2026-12-03 (V33, V41):** PT5 adds the stage recorder and an evidence rule that ships off; the boot settle, counted from the first contact, is **1 s** by V68 (it was 5 s before the session). |
| V9 | **Power-off: the central pending decision. Both paths are built**, behind switch `POWER_OFF_PATH`: **`standby`** (default) = 4660 `Power_Off` (``k01s`000``), Android's power key as a short press, configured to sleep; a toggle; acknowledged before it acts; sent only right after a fresh answer from the projector and **never repeated** once written. **`shutdown`** = PJLink `%1POWR 0`: reply, then a full Android shutdown; not a toggle; but whether Wake-on-LAN wakes the projector from it is unknown. Either way the off is confirmed by silence and never retried blindly. | FW: `Power_Off` ACK first, then key 26; short press = "go to sleep" (`08` R1.4); `POWR 0` replies first, then shuts down (`08` R2.2, `04` §2.1). DOC: AWOL's ELAN driver powers off with `POWR 0` and on with Wake-on-LAN (`02`), so AWOL's own integration relies on a wake from it. `EP` rule 5 (no full shutdown by default), P3, P16, §7; `AV` A3. | **Settled by H7 on 2026-12-03 (V68, §6.6):** all three offs (the remote's power key, 4660 `Power_Off`, PJLink `%1POWR 0`) end silent on the network (no ping, ARP or port from 5 s on, for 3 minutes) and Wake-on-LAN wakes the unit from each (nine wakes); the standby stays the default path. **V68 adds a confirming OK:** `Power_Off` raises the same power-off dialog as the remote's key (PJLink reads `ERR3` while it is up), which counts down and turns the unit off 23 s after the key; one OK (`k01sU004`) 1.5 s after the key on the same link ended it at once (the ports closed 5.6 s after the key), and `%1POWR 0` is an immediate off with no dialog. No dark-but-awake window was seen (the dialog is on the screen while the ports answer), so H7a and H8 are not needed. The `Power Off Method` property: V24. Key 202 (`k01sA000`/`A001`) is not a path: it sends no reply and is ASSUMED to do nothing (`08` R1.3; G5 may confirm). |
| V10 | **Power truth is reachability plus the projector's own datagrams.** Neither server can say whether the projector is on: `POWR ?` is always 1 while PJLink runs and 4660 has no query. A port that answers means awake; silence confirmed twice means off (or gone); `%2LKUP=` (every network-up) and `%2POWR=1` (once per process life) only trigger a read. | UNIT and FW: `POWR ?` hard-coded to 1 (`00`, `08` R2.2); no 4660 query (`08` R1.1); notifications (`08` R2.4); `EP` rule 1. | Settled. What "off" looks like on the wire is **measured 2026-12-03 (H7): silent**: about 5 s of refused ports, then no ping, ARP or port for 3 minutes (`STANDBY_LOOKS` `silent`, `CONFIRM_SILENCE_MS` 5000 kept; §6.1's refused-means-off rule stays unused). |
| V11 | **Input** by `%1INPT 3x`, confirmed by `%1INPT ?` after a settle; retried once per try only when the read-back disagrees, at most `INPUT_TRIES` within `INPUT_WINDOW_MS`. Only the four codes of §3.4 are ever built: the firmware answers `OK` to any well-formed unknown pair and switches to HDMI 1 (`08` R2.2). `ERR3` on the read means an Android screen is in front: not an error. | FW (`OK` before the switch, `ERR3` outside LiveTV, `04` §2.1, `08` R2.2); `EP` T4, T5, R2. | Settled. **H23, H15 and G2 ran in part on 2026-12-03:** `%1INST=` lists 31 32 33 34; 31 was set and read back and 32 is HDMI 2 (the Default Source of the house unit); a selection shows on the screen 0.3 s after the set and the read-back agrees at 2.1 to 2.3 s (`INPUT_SETTLE_MS` 2000 kept); re-selecting the input already in front draws nothing (the owner watched twice, G2); the port labels of 33 and 34 are not in the session's findings and stay ASSUMED (FW: source indexes 7, 2). **Amended 2026-12-03 (V42):** inside a Control4 `ON` the input step runs the power-on profile (a fresh read first, a margin plus the dealer's delay, up to 12 sets in 60 s with a 5 s gap, an observation-only hold read); a lone `SET_INPUT` keeps this row's profile. |
| V12 | **Navigation keys**: one key in flight, extra presses dropped with a reason, never retried once written; held keys repeat one at a time after each reply. PJLink `RCNC` replies only after the key was injected (a firm receipt); 4660 acknowledges before the key runs (`08` R2.2, R3.2). | FW (`04` §2.1, `08` R2.2); `EP` T3, §7; `AV` A10, A11. | Settled. **G1 ran in part on 2026-12-03:** Settings, Back and Home work over PJLink (`%2RCNC 7`, `%1RCNC 5`, `%2RCNC 8`) and Settings and Back over 4660 (`k01sU008`, `U007`); `%2RCNC 9` answers `ERR2`; OK over 4660 (`k01sU004`) acts on the power-off dialog (V68); a merged or split 4660 frame is ignored (G6). **Still pending G1** for Up, Down, Left, Right and Menu (`KEY_REPLY_MS` stays). The `Send Key` LIST ships only with the keys G1 saw work. **Open in the settling pull request (second pass): `driver.xml` still lists all nine, and four were seen (Settings, Back, Home and OK, OK only on the power-off dialog).** A LIST item is frozen at the first install, so before the first beta either the other five are run (a `tools/hwcheck.py` step, room free) or they leave the XML's list; until then the CHANGELOG and the manual say which four were seen and that the other five are sent the same way and still wait for the check. |
| V13 | **Laser blank** by `%1AVMT 11` (laser off) and `%1AVMT 10` (laser on). The only read-back is the projector's stored value: the last code set over PJLink by anyone, kept across reboots, `11` on a never-used unit while the picture is on. So the Picture row says what was set and when, never "observed". | FW, pairing included (`08` R2.2, R2.3); `EP` R6. | Settled. **G4 ran on 2026-12-03:** `AVMT 11` blanks and `AVMT 10` restores, and the blank survives a source change (C5). **H16:** the stored code still reads `11` after an off and a wake (C11), so the unblank at power-on stays (V52; the owner said yes to it, Q3). |
| V14 | **No picture presets in v1.** The 4660 preset frames (`k01sM@00`–`M@09`) have no handler; the SDR picture-mode command (`k01s\` + 3 digits) acts but always answers `k01n`, so a driver could never tell it worked; PJLink has none. | `08` R1.2, R3.2. | Settled. H22 (optional) checks the SDR command with the owner's eyes; a later release may add a `Set Picture Mode` command if it maps cleanly. |
| V15 | **No volume or mute in v1.** No channel reads volume or mute back; 4660's absolute volume and mute on/off are stubs that never reply; PJLink `SVOL` never replies and `SVOL ?` would turn the volume **down**; PJLink's audio mute shares one stored value with the laser blank; only steps and a mute toggle key remain (`08` R1.2, R1.5, R2.2, R2.3). `has_audio` and every volume and mute capability are False; the proxy's volume and mute commands are refused with a trace. The room's receiver or soundbar owns audio, as in the house. | `AV` A12, A13, A23, A26–A29 (declare only what works, notify only from answers). | Settled for v1. A later release may declare `has_audio` and up/down volume over 4660's steps with a mute toggle (a capability change, so one controller reboot), owner question Q8. **Amended 2026-12-03 (V51 to V53):** volume steps and mute are built dormant and declared only if the audio gate passes (H30, H31, K19, K13); the fallback frame, all False, is the build default and keeps D3 whole. |
| V16 | **Identity is the MAC.** Learned with `C4:GetDeviceMAC(6001)` (API `32_serial_network_device/_7-GetDeviceMAC.md`) after an exchange at the dealer's address; the projector's own report is its `%2ACKN=` answer to a search, which goes to UDP port 4352 with the wired MAC in upper case (`08` R2.4). A typed `MAC Address Override` wins. Checked after every silence before any state-changing command; a mismatch holds every such command until a click. | `EP` A1–A9, rules 2, 4; `EC` L11, N1, N11; UNIT: `%2ACKN` carries the MAC (`00`). 4660 has no MAC query (`08` R1.1). | Settled. The second source needs the listener: **pending K9** (the bind); **C12, H2 and H3 ran on 2026-12-03** (AFC1): a unicast `%2SRCH` and the directed broadcast each got one `%2ACKN` carrying the wired MAC, which agrees with the ARP table, and no other device on the segment answered. Without a listener the second source is missing, and an ARP mismatch alone holds (§4.13). **Amended 2026-12-03 (V46, AF19):** at an adoption the MAC is learned from the projector's own report, held tentative and settled only when ARP shows the same MAC twice after the write. |
| V17 | **One place for the address**: the Network page. A read-only `Projector Address` row mirrors it. **Find Projector** (an action) lists what answers a PJLink search, with MACs, for the dealer to copy into the Network page. The driver never moves the address in v1. | `EC` N2, rule 2; `AV` A59, A77. | Settled for v1; automatic, guarded following is owner question Q2 (recommended for a later release, after K3 and K9). **Amended 2026-12-03 (V46):** the driver finds the address of a device that has never held one (when it is the project's only device) and follows the projector when it moves, under AF1 to AF28; the dealer's typed address wins, clearing it is the stop switch, the property `Find And Follow Address` turns it all off, and the automatic writes run only on measured controller software. Pending K3, K8, K16. |
| V18 | **UDP 4352 listener**: `C4:CreateServer(4352, "", true)` at late init (API `33_server_sockets/_2-CreateServer.md`), **with no delimiter**, so each datagram arrives as it comes: the search reply has no terminator (`08` R2.4). Datagrams are hints that trigger a read; accepted only from the bound address or carrying the stored MAC; a failed bind is reported and retried hourly; never fought over. No forwarding to a second device in v1. | FW: `LKUP` at every network-up, `POWR=1` once per process, `INPT=` per source change, each from an ephemeral port to the remote IP's port 4352 (`08` R2.4); `EP` S4, rule 12; `EC` X3, X4. | **G7 ran on 2026-12-03 (C12, the projector's remote IP pointed at the VM):** `%2POWR=1` and `%2LKUP=<MAC>` arrive 25.6 s after the wake, 17 s before PJLink accepts; `%2INPT=31` and `%2INPT=32` arrive at each input change; nothing arrives at the off. **Still pending K9** (the controller's bind and a datagram arriving). Switch `LISTEN_UDP` (default true). If K9 shows no driver can bind it: false, polling only, and Status says so. **Amended 2026-12-03 (V49):** shared between the devices of this driver by a hub over `SendToDevice`, built dormant (`SHARE_UDP` false); datagrams that name an unknown address are also taken as candidates for an armed device. |
| V19 | **Polling**: one PJLink `%1INPT ?` every 30 s while on (liveness and input in one line); one 4660 connect probe every 60 s while off; every 2 s inside a transition; backing off to 5 min while unreachable; an immediate read after a datagram. | `EP` §7 limits; `AV` A68, A69; `03` §11.4 (scaled down for one thread). | Settled; the values stand (H7 measured the wake and the off, not the poll periods; §6.4). **Amended 2026-12-03 (V46):** adds the searches of address-follow §6.1 and §7.1, enforced in one place (`listener:search(owner)`). **Amended 2026-12-03 (V68, item 5):** while the state is UNKNOWN, OFF, WAKING or UNREACHABLE the poll alternates PJLink's `INPT ?` and the 4660 probe instead of probing 4660 alone (4660 answered once in nine wakes), at the same periods. |
| V20 | **Start-up is silent.** Add, Director start, controller boot and update read the projector and report; they send nothing that changes it. One exception: an `ON` (with the input that came with it) received less than its deadline before an **update** is resumed until that deadline, its window still counted from receipt. A lone `SET_INPUT` interrupted by an update is not resumed: nothing is sent for it, and the start record says what the projector shows ("Updated to build N; projector on, HDMI 2"). | `EC` L2, L12, T3, rule 6; `EP` N4, rule 10; `AV` A72. | Settled (owner question Q6 confirms the update resume). **Amended 2026-12-03 (V46):** a start may search and read, and an armed device may write its **address** after AF5's checks (flags off until measured); it still sends nothing that changes the projector. |
| V21 | **Notify the truth only.** Proxy `ON` when a server first answers after silence (the projector is on, booting); proxy `OFF` when silence is confirmed; `INPUT_CHANGED` after a read-back; the **Powered On** event when the projector is ready, not at the first answer. | `EC` §4 "What is safe to tell Director"; `AV` A4, A5, A7. | Settled, with owner question Q1 on the `ON` moment. **Departure D1** (§8): standby cannot be told from unreachable, so `OFF` follows confirmed silence. **Amended 2026-12-03 (V38):** for a Control4 `ON` that woke the projector the proxy `ON` is the first contact **plus `Power On Delay (s)`**; Powered On stays at ready, never delayed. |
| V22 | **PJLink password** in a password property; MD5 through `C4:Hash("MD5", …)` when `C4:GetSupportedDigests()` lists it (API `6_encryption/_9-Hash.md`, `_8-GetSupportedDigests.md`), else `common/md5.lua` (pure Lua, arithmetic only). One rejected attempt stops PJLink until the property changes. Never logged, nor any digest. | FW: MD5 only, wrong digest gets `ERRA` and a close (`04` §2.1); `03` §3.3.1 (the digest rule and test vector); `EP` S3. | Settled. **Pending K15** for which MD5 path runs on 3.4.3 (both are tested). |
| V23 | **The never-send list**, which the codecs cannot build: `POWR 1` and any `POWR` line but `%1POWR ?` and V9's `%1POWR 0` (the firmware reads only the line's last character: `%1POWR 10` is an off, `08` R2.2); any `SVOL` (no reply; `SVOL ?` turns the volume down); an `INPT` pair outside §3.4; a PJLink line without `%` (with a password set it kills the server thread, `08` R2.1); 4660 key 202 (`A000`, `A001`); the 4660 stubs (`P` + value, `Q001`, `Q000`) and handler-less rows (`M@0n`, `M00n`, `H00n`, `C`–`G`); inputs the model lacks; `B00A`, `U005`, `U009`, `T###`, `[000`, `_###`, the SDR and HDR mode and sound-mode frames; every lock, restore-defaults, language, clock and setup-wizard frame. | `EP` §7; `08` R1.2, R2.1, R2.2; `FP` §1.9. | Settled. **Amended 2026-12-03 (V52):** `%1AVMT 21` and `%1AVMT 20` are built (31, 30 and `SVOL` never); the 4660 frames `k01sP201`, `k01sP200` and `k01sU009` are built, dormant until the audio gate; the stubs and the rest stay refused. |
| V24 | **`Power Off Method`** property (`Standby (like the remote)` / `Full shutdown (PJLink)`), shipped only if H7 shows Wake-on-LAN wakes the projector from **both** offs; then the dealer chooses, default per §6.6. | `EP` P3, Q5; properties may be added later (FUND `14/_2`). | **H7 ran on 2026-12-03 and its condition is met** (Wake-on-LAN wakes the unit from the remote's off, 4660 `Power_Off` and `%1POWR 0` alike), **but the settling contract does not add the property** (V68): `POWER_OFF_PATH` alone decides, the standby with its confirming OK is the default and `%1POWR 0` stays selectable through the switch. A writable property is frozen at the first install, and nothing the session found gives a dealer a reason to choose the shutdown, which came up squashed once; a later release may add it (properties can be added, FUND `14/_2`). |
| V25 | **A small programming surface**: 10 events, 5 variables, 4 conditionals, 2 commands (§3.7–§3.10). | `EC` P10; `AV` A60–A65. | Settled, except the LIST items of V12. **Unchanged by the 2026-12-03 amendments (PT11, AF15).** |
| V26 | **Persistence**: schema 1, one key per concern, tolerant of unknown versions and fields; never a desired state to re-apply at start (§3.11). | `EC` T1–T9; `AV` A74. | Settled. **Amended 2026-12-03 (V46):** adds the key `awol.address` (§3.11). |
| V27 | **Migration** by hand, through the Windows session: the stock device disarmed first, then rebound, with a one-minute way back at every step; no `<replaces>` (§9). | `EC` §6; `AV` A86. | Settled; K6, K7, K11 decide details. **Amended 2026-12-03 (V46):** step C1 of §9.2 changes (with the stock device armed, or several devices, the dealer types the address). |
| V28 | **Debug Mode** Off/On, Off by default, turning itself off after 8 hours (persisted deadline). | House convention (`AV` A50). | Settled. |
| V29 | **Connections**: proxy 5001, network 6001, video inputs 1000–1003, room 7000 with all three room classes (they can never be added to 7000 later), audio inputs 3000–3003 and audio output 4000 (optical), so a source's audio can be routed through the projector to a soundbar or receiver even though v1 offers no projector volume. An eARC output 4001 only if K13 settles its class. | `AV` A34–A41; `EC` §11 item 3; a connection's classes cannot change after release (FUND `14/_2`). | Settled except the audio connections (**pending K13**: whether Composer routes a source's audio through them with `has_audio` False; default included) and 4001 (**pending K13**, default left out; it can be added later). **Amended 2026-12-03 (V53):** 4001 is declared now (class `HDMI` assumed, `audio_provider_count` 2); the audio inputs 3000 to 3003 and 4000 stay only if K13 shows Composer accepts and routes them on both audio frames. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** 2.0 removes 3000 to 3002 in beta 5, by an update and without K13 (departure D7); 3003 and 4000 stay, pending K13; 1.0 keeps all four inputs. |
| V30 | **Navigator transports** (`DPAD`) are declared only if K12 shows a display proxy honours `<transports>` and G1 shows the keys work. | `AV` A33; PP `31.5_dynamic_transport_controls/_1-INTRO.md`. | **Pending K12, G1.** Default not declared. |
| V31 | **An `ON` in the first `STARTUP_REPLAY_MS` after a Director start, while the projector is off, does not wake it** (a power cut at night must not switch the projector on); `OFF` and inputs are obeyed. Logged with its reason. | `EC` Q1 (recommended), L12, K10 (parked). | **Answered by the owner (his answer 4: yes, keep it, §13.1); pending K10.** Switch `GUARD_STARTUP_ON` default true. **Departure D2** (§8) while true. **Amended 2026-12-03 (V45):** kept as the owner's (D2); the manual says why in plain words and K10 may retire it. |
| V32 | **The icon**: the `tv` proxy's own icon in v1 (no custom art); the tree icon is fixed when the first device is created. | `AV` A57, A58; `EC` §11 item 6. | Owner question Q11 before the first install. **Superseded 2026-12-03 (V55 to V58):** the device has its own icon, the projector itself as a faceted figurine in its real grey (V35, the owner's choice of 13:05 EST); the pair is declared in the first build of the real driver installed anywhere (V55). |
| V33 | **Power-on timing is [`power-timing-design.md`](power-timing-design.md)**, adopted as written: PT1 truth and notification kept apart, only the proxy `ON` may lag; PT2 `Power On Delay (s)`; PT3 the delay applies only to a boot a Control4 `ON` started; PT4 release and cancel; PT5 readiness keeps v1's rule, adds a recorder and an evidence rule that ships off; PT6 the power-on input step; PT7 `Input Switch Delay (s)`; PT8 the `Power-On Timing` row; PT9 no IRES read; PT10 no re-select on a missing signal; PT11 nothing added to events, variables, conditionals, commands or actions; PT12 a `SET_INPUT` during a running `ON` folds into it; PT13 polling unchanged. With the cases PE1 to PE28, the truth rules TR1 to TR6, the criteria PTA1 to PTA7, the checks PTH1 to PTH3, PTK1 and PTK2, and the questions PTQ1 to PTQ5. | `power-timing-design.md`; the owner's replies 3 and 9 of 2026-12-03 (§13; reply 9 is a reading, §13.1). Supersedes `av-compliance-review.md` §6.3, K18 and the delay meaning of A91. | Settled as V38 to V44 amend it. **Pending PTH2** (the numbers), **PTK1** and **PTK2** (whether the properties ship). |
| V34 | **Finding and following the address is [`address-follow-design.md`](address-follow-design.md)**, adopted as written: AF1 one place, the Network page; AF2 the dealer's typed address wins; AF3 never an address another device holds; AF4 adoption only into an empty binding of a device that never held an address, clearing is the stop switch; AF5 adoption needs one eligible candidate, the project's only device, the switch On and a measured build; AF6 following needs a stored MAC; AF7 verification before the write, the ARP confirmation after; AF8 the write (`write_binding`, no `NetConnect`); AF9 reconcile at every late init; AF10 if a write does not stick; AF11 rate limits; AF12 undo; AF13 the switch `Find And Follow Address`; AF14 the action `Use This Address`; AF15 nothing new in the programming surface; AF16 words; AF17 logs; AF18 the hub; AF19 identity at adoption; AF20 the /24 rule; AF21 reads at a candidate; AF22 never; AF23 guidelines, departure AF-D1; AF24 measured builds only; AF25 no ARP check before the write; AF26 hold, don't refuse (`address:when_settled`); AF27 a follow is the same projector; AF28 what the project keeps. With the cases DS, FW, CT, MD and FM, the criteria AFA1 to AFA6, the checks K3a to K3g, K3r, K8, K9a to K9c, AFK1, AFH1 and AFC1, and the questions AQ1 to AQ8. | `address-follow-design.md`; the owner's answer 11 of 2026-12-03 (§13). | Settled as V46 to V50 amend it. **Pending K3, K8, K16, AFK1**; every automatic write ships off until measured. |
| V35 | **The icon is [`icons-design.md`](icons-design.md)**, adopted as written: I1 its own icon, a render of the projector itself, a faceted low-poly figurine in its real grey, in two sizes (his choice of round 2 of the renders, 13:05 EST, §13.1; `icons-design.md` §7.1); I2 the pair declared in the first build of the real driver that creates any device (a probe does not count, V55); I3 the Composer pair `awol_projector_16.png` and `awol_projector_32.png` (renamed in 2.0, [`projector-driver-design.md`](projector-driver-design.md) P6); I4 the Navigator set designed and tested, not shipped until K17; I5 no OS 4 vector; I6 the legibility rules (R1 to R14, soft alpha allowed); I7 the art depicts the projector the driver controls, built as numbers, nothing traced or sampled, no text, title or logo; I8 the committed PNGs are the source of truth: `tools/icons/render_device.py` (numpy, run by hand) writes them and `tools/make_icons.py` (standard library only) checks their properties; I9 the art does not depend on K12; I10 the style is a departure, D4, narrowed to the faceted look; I11 withdrawn with the pixel art. The art rules O1 to O5 and the likeness of the film's prop went with the pixel art (V58); the check K17 stays. | `icons-design.md`; the owner's answer 1 of 2026-12-03 (§13). | Settled as V55, V57 and V58 (withdrawn) amend it; **Q15 answered**: the owner chose round 2 of the renders at 13:05 EST ("go with round 2 icons"). **Pending K17.** |
| V36 | **Audio is `av-compliance-review.md` section 5**, adopted as written and gated: the compliant frame, the commands, the code cost and the gate; A91 (the documented notification for each command received) and A92 (a source command alone while the display is not ready keeps the wake); the checks H30, H31 and K19; the questions Q-A to Q-G. | `av-compliance-review.md` section 5, §9 findings 4 to 6, 9 to 14, §11 and §12; the owner's answer 17 of 2026-12-03 (§13). | Gated by V51. **Pending H30, H31, K19, K13.** |
| V37 | **Acceptance criteria.** Adopt PTA1 to PTA7 and AFA1 to AFA6 as written; define four audio criteria, ARA1 to ARA4 (§1.3). Amend §1.2 (a run of same-direction steps within `VOL_BURST_MS` shares one record written at its end; the `ON` window adds both delays; an `ON` that waited for the report ends at the release), AC1 (one record per command or per run; address records outside the tally and the 50-record history), AC6 (adoption and follow write the Network address, never a projector line) and AC7 (a proxy `ON` pairs with evidence at least the delay earlier plus a contact within `FRESH_READ_MS`; the `MUTE_CHANGED` rule). | Audio has no criteria of its own in the review, so without them nothing tests the new frames. The amendments are the review's finding 13 and the power-timing and address criteria, stated once. Sources: power-timing §10.6; address-follow §12.1; av-compliance §5.4, §5.5, §9 finding 13. | Settled. |
| V38 | **The report delay holds only the proxy `ON` that answers a Control4 `ON` that woke the projector**, counted from the first contact (the first answer or accepted connection) plus D, D read once at receipt and kept in the intent. Power State, `POWER_STATE`, `IS_ON` (its statement unchanged), Powered On, Turned On Outside Control4, Current Input, Control Ports, Status, `awol.seen` and the timing row stay observed and never wait. No hold for a found projector, an outside boot, a late adoption or a proxy already told `ON`. Powered On is never delayed (PTQ2: built that way; the owner's answer to Q14 of about 09:25 EST, as relayed, is about the chain's next item and does not mention the Powered On event, V68, §13.1a): a dealer who sequences programming on it adds a Delay line, unless the owner's answer or PTK1 says otherwise (V39). The owner's "there needs to be a way to manually set a delay to show power on in the driver" is **read** as this, with two caveats his words leave open: they do not say whether "show power on" means the device's power display or the Powered On event, and nothing guarantees that the delay moves the room's chain (V39). Both are put in plain words (§13.4). | Control4's `ON` page says the notification only drives the power display in Composer and Navigator's Devices list and that anything built on the state must be handled by the driver; holding the driver's own rows made them lie and produced most of the 58 review findings. Counting from the first contact keeps the default 0 identical to what the owner accepted in his reply 3 (the recommendation, tell at the first answer, "is ok"). Sources: PP `28_tv_proxy_commands/_27-ON_.md` usage note; PP `116_proxy_and_protocol_best_practices/_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md`; power-timing PT1 to PT3, PTQ1, PTQ2; av-compliance §6.3. | **Answered 2026-12-03, about 09:25 EST (Q14; V68, §13.1a): the delay is to hold the chain's next item until the projector is completely online.** Built as the hold of the proxy `ON`, which is what the chain's next item waits for (V39 says whether Director honours it: PTK1). On the measured unit the first PJLink answer comes 41 to 43 s after the wake, about 10 s after the source picture (30 to 33 s) and with the Default Source's input already read, so with the delay at 0 Control4 is told at a moment when this projector is online; the property is the dealer's seconds on top of it. The property itself: V39. |
| V39 | **Which delay properties ship.** Both default 0, range 0 to 120 and 0 to 60 whole seconds, read at receipt, no property handler. `Power On Delay (s)` ships in the first install only if **PTK1** passes: a proxy `ON` arriving N s after its command is accepted, for N = 15, 45 and 90 (the review's 90 s case added; N = 0 runs too, as the baseline the others are compared with, and needs no Room Off, so PTK1's list is 0, 15, 45 and 90 in §11.5, V65 and `power-timing-design.md`), **and** a Room Off at N/2 delivers `OFF` to the probe and to the other devices. If PTK1 fails or has not run the property is withheld (properties can be added later, `EC` F4) and the hold code stays built and tested; the owner's lever is then the in-driver fallback of the table after V67 (a `Powered On Delay (s)` property), not only a Delay line in programming. `Input Switch Delay (s)` ships unless **PTK2** shows the native `<power_delay>` and `<power_command_delay>` elements space later commands after `ON` for this device type; then the native element is declared (decided before the first install, since adding `<config>` elements to an installed device is undocumented) and our property is dropped. Both XML rows are built now with PENDING markers. **PTK1's three outcomes, what ships in each and the pre-decided in-driver fallback are in the table after V67.** The ranges are frozen at the first install; PTK1 (its longest N is 90) and PTH2 (the measured boots) may still change them before it, and the settling PR re-confirms them (§6.4). **Re-confirmed by the settling contract (V68):** PTH2's boots (PJLink at 41 to 43 s, an input landed in 2.3 s) give no reason to change 120 and 60; PTK1 may still change the first. | The risk of a held `ON` (Director skipping an `OFF` for a device it believes off) exists only for D above 0 and is unmeasured; PTK1 is a short scratch-room check in the same session. The native Control4 element, if it works, is the best-practice mechanism and a dealer sees it in Composer. Writable names, types and ranges are frozen at the first install, so the decision is made before it. Sources: power-timing PT2, PT7, PTK1, PTK2, PE5; av-compliance §6.3 hazards 1 to 4; C4-POWER. | **Pending PTK1, PTK2** (part A, not run); the two ranges re-confirmed by PTH2 (V68). |
| V40 | **Release, cancel, and what the proxy is told after a cancelled hold.** Release needs all of: the timer ended; a contact no older than `FRESH_READ_MS` (a PJLink reply, or a **new** 4660 connection when PJLink is unusable, never the kept-link probe); the observed state BOOTING or ON; the last Control4 command not an `OFF`. Cancel, never send late: the observed state leaves BOOTING and ON, a Control4 `OFF` at receipt, a stop. After a cancelled hold the proxy `OFF` follows v1's dedupe on `told` (sent unless `told` is already OFF; the first after a runtime start always goes). Compliance's stricter "sends no OFF" is superseded. | At a Director restart Director may still believe the device on, which is why v1 always sends the first `OFF`; a no-op `OFF` to a device believed off costs nothing, a missing one could leave a stale ON. Sources: power-timing PT4, TR2, PE4, §4.5; av-compliance §6.3 "What the build must keep true"; v1 §6.5. | Settled. |
| V41 | **Readiness** keeps v1's rule and defaults: `BOOT_SETTLE_MS` 5000 counted from the first contact, a found, answering projector ready at once, the 4660-only rules unchanged. Build the pure `readiness.decide` and the stage recorder; `TVAPP_EVIDENCE` ships false. **PTH2 decides by a rule fixed here, before the session, over a stated sample (§11.5):** four earliest-set boots, S1, S2 and S3 resumes from standby after 31 s, 5 min and a random gap between the two, by the off path H7 chose, and S4 a cold boot (off by `%1POWR 0`, step C10b; skipped, with the reason written down, only if C10 shows Wake-on-LAN cannot wake the projector from that off). For each boot **L** is the time from the first contact to the first set whose read-back agrees, and **E** the time of the second consecutive `INPT ?` answer `31` to `34`. The driver's own first set goes at 6 s (`BOOT_SETTLE_MS` plus `INPUT_AFTER_READY_MS`). **(i)** L is at most 6 s in all four: keep the defaults. **(ii)** Otherwise `BOOT_SETTLE_MS` becomes the whole second above the worst L plus 4 s, so the first set goes at the worst L plus 5 s (the figure is the settle's 4 s margin plus `INPUT_AFTER_READY_MS`'s 1 s, and it equals the default `INPUT_RETRY_GAP_MS`; that gap is its own constant, which power-timing §7.4 may raise); and `TVAPP_EVIDENCE` turns on only if E is at least L in all four boots, so the typical boot ends early on two answers `31` to `34` and never before a set can land. **(iii)** If E comes before L in any boot: evidence stays off and the settle is raised as in (ii). Evidence can end the wait earlier than the settle only when the settle is above 5 s. One miss in four fails (i): four boots cannot show "every time", so the rule gives no benefit of the doubt. The cutover's cycles (§9.2 C4) add samples: a cycle whose `Power-On Timing` row shows a landing later than the settled constants re-runs the rule with that sample. The session may not change the rule after seeing the data; a boot that cannot be used is replaced, not dropped, and the reason goes into the issue before the settling PR. **The rules for the other input constants** (`INPUT_AFTER_READY_MS`, `INPUT_HOLD_MS` from the revert watch's R, `INPUT_RETRY_GAP_MS` from the slowest switch T, and `INPUT_WINDOW_ON_MS` with `INPUT_TRIES_ON` from the slowest landing W) are **power-timing §7.4's, over these same four boots and fixed there before the session; that section is the rule for them** (V41 wins where the two differ, and §11.5's PTH2 row names them). | This is the owner's "better yet poll until we know", made measurable. `INPT ?` answers in the first seconds of a boot are unmeasured, so evidence cannot be the default; the read-back loop makes an early ready harmless anyway. The first draft's rule ("sets at ready + 1 s land in every measured boot") had no sample and no threshold, and its only set was one cycle on one off path. Sources: power-timing PT5, §4.1 to §4.3, PTH2; owner reply 9 (his words on delays; the laser question in it is a reading, §13.1). | **Settled by PTH2 on 2026-12-03 (V68):** four earliest-set boots, every set landed first try (L = 0 s); V68 applies the rule. |
| V42 | **The input step** adopts the power-on profile (a fresh `INPT ?` first; the first set after `INPUT_AFTER_READY_MS` plus the Input Switch Delay and a recheck; a 5 s gap; 12 sets; a window of 60 s from the first set; a 3 s hold read). Additions the contract lacks: (a) `Inputs:want()` with a different row retires the old sequence and begins a new one at once, and that replacement must inherit the power-on profile and its carried power dones, or the pre-set wait and the recheck are bypassed; (b) the job deadline, today `seq.started + INPUT_WINDOW_MS`, must follow the profile; (c) a `SET_INPUT` during a running Control4 `ON` folds into it through `power:takes_input()` (PT12); a lone `SET_INPUT` keeps V11's profile. | The review read `inputs.lua`'s apply path but not the `want()` replacement path in the code, which has its own `begin()`; building from the text alone would leave a hole. PT12 is needed because `proxy.lua` decides by `power:ready()`, true before the input step starts. Sources: power-timing PT6, PT12, §7.1 to §7.3, §10.3; `src/awol_ltv3500/projector/inputs.lua` (want, submit, may_retry), `proxy.lua` (set_input). | **Settled by PTH2 on 2026-12-03 (V68):** `INPUT_AFTER_READY_MS` 0, every other number kept, by power-timing §7.4's rules over the same four boots (its "Result"). |
| V43 | **A revert after a landing (PTQ5).** The hold read is observation only: a different input within `INPUT_HOLD_MS` ends the `ON` failed `input_reverted` with what was seen, Power On Failed fires, nothing is re-sent. Revisit only with PTH2 evidence. | Re-sending would mask a misconfigured Default Source or auto-detection and could fight a person's remote (`EP` R1, R3, R4); the failure text names the likely sources. Sources: power-timing PT6, PE18, PTQ5. | Settled; the owner is asked only if PTH2 shows reverts (Q17). |
| V44 | **Signal and the timing row.** No IRES read in the driver and no re-select on a missing signal. The read-only `Power-On Timing` row ships, is reset at every late init by `first_rows()` and is not persisted. **PTH1 (IRES) moves out of read-only part B into the start of part C**, run with the room free and the owner watching the screen; it stays read-only on the wire. **Second pass:** its verdict gates every other IRES read of the session: if the read is harmless (nothing drawn, a reply within `REPLY_MS`), `%2IRES ?` joins PTH2's timelines every 5 s and is read on the no-signal screens the session already creates (C4, C13's cycles 2); the owner's marks (`picture visible`, `laser lit`) are time-stamped by `hwcheck` on the same clock as the reads; PTH3 is promoted to a required step (§11.5). | What a banner-building IRES read does to the picture is unmeasured; a read that may draw on the house projector's screen should not run before the owner has said the room is free. Dealers have no other evidence for choosing the two delays, and the row adds no traffic. Sources: power-timing PT8 to PT10, §4.6, PTH1, §10.9; `CLAUDE.md` (the projector serves the house). | Settled; **PTH1 and PTH3 ran on 2026-12-03 (V68, §11.5's "Results"):** the IRES read drew nothing and answers `3840 2160` with a picture and `null` on a no-signal input, so it joined the session's timelines; with the receiver switched off the projector passed a source through and the no-signal moment lasted a few seconds, never caught by reads 5 s apart. The driver still reads no IRES and re-selects nothing on a missing signal (PT9, PT10). |
| V45 | **Start-up guard D2 and the lone `SET_INPUT` (A92).** `GUARD_STARTUP_ON` stays a true constant, no property. **The owner answered the guard question with his answer 4, "yes": keep it** (§13.1; this is Q5, and Q20, keep or drop, is answered by the same reply). The manual says the reason and the cost in plain words (an `ON` pressed in those 30 s while the projector is off is refused, with a Last Action), and K10 (parked to the next controller reboot) may show the guard unnecessary: if Director never replays an `ON` at start, the constant goes false in a later release, and he is **told before it goes**, since he approved it. A lone `SET_INPUT` keeps waking a projector that is not ready (A92 as redefined); K4 gains the scratch-room case that could justify a change. Build now in `proxy.lua`: the `SET_INPUT` key spelling (upper-case, strip spaces and underscores, match `INPUT` and `INPUTBINDINGID`, ignore `PREV DEV LIST` and `Output Binding ID`) and `CONNECT_OUTPUT` in `LOG_ONLY`. | The guard is not a projector limit, so it is the owner's and he approved it; its justification rests on an unmeasured Director behaviour. A 5 s no-wake hold would drop real presses when Director's belief is stale, and D2 already covers the restart case. The `SET_INPUT` page names the parameter "Input Binding ID" and no tv or projector page documents `CONNECT_OUTPUT`. Sources: owner answer 4; av-compliance §6.2, §9 findings 4 to 6; PP `28_tv_proxy_commands/_55 SETINPUT.md`; V31. | Kept as his choice (his answer 4), a departure the contract records (he was not asked to call it an exception); pending K10 (which may retire it, with him told) and K4. |
| V46 | **Address, adoption and following.** Adopt `address-follow-design.md` as written, with the owner's AQ1 to AQ8 decided here without asking (all are safe-side policies): adopt only a unit reading exactly `LTV-3500Pro`, offer others; clearing the address is the permanent stop; AFH1 optional; AQ4 is a note, not a question; if K3 shows writes do not stick or ARP does not track, 1.0 ships the search, the list and the click with no automatic move; the hub ships built but off; automatic writes only on measured software; adoption only for the project's one device. `ADDRESS_ADOPT`, `ADDRESS_FOLLOW`, `MEASURED_OS` and `SHARE_UDP` ship false or empty until K3b, K3d, K3e, K16 and AFK1 set them; runtime "off" is module state, `config.lua` stays immutable; dev builds ship them off and the dev-loop check turns them on after `MAC Address Override` is set. | The owner said yes to discovery and following (his answer 11). None of the AQ items needs his taste; only AFH1 needs his hands. A feature the controller will not allow stays off, never half-built. Sources: address-follow AF1 to AF28, AQ1 to AQ8, §12.4, §13.7; owner answer 11. | Settled. **Amended 2026-12-06 ([`follow-enable-design.md`](follow-enable-design.md), #77; the owner: "Turn it on, then ship"): beta 6 ships `ADDRESS_FOLLOW` and `ADDRESS_ADOPT` true and `MEASURED_OS = { "3.4.3" }`**, set by Round 1 on the house controller: K3b on both probe shapes (V48), K3d, K8 route 1 and K16, all passed on 2026-12-06 (that file's §4.2 row 1; Director `3.4.3.727848-res`; Discussion #80). From K3a to K3e: `ADOPT_UNDO_CLEARS` true (K3d's cycle write, clear, write worked), `REVERT_MS` 0 (no revert), `WRITE_SURVIVES` true (the write survived an update in place), and `ARP_LAG_MS` 1000, `WRITE_READBACK_MS` 2000 and `EDIT_SETTLE_MS` 2000 unchanged (the write and the new host's MAC read back from 0.0 s; a page edit's false and true 3 to 5 ms apart). Automatic writes stay on measured software only (AF24 unchanged). `SHARE_UDP` stays false, **pending K8 with two devices, K9a, K9b and AFK1**, which this house cannot run (V49). Dev builds no longer ship the flags off: `config.lua` is the same for both, and the dev-loop check that turned them on cannot run on this house (§11.4, R-d). |
| V47 | **How follow and the hold meet (AF27, PE8).** One rule: `power:hint('address', 'follow')` keeps every state, the intent and its deadline, `resolve`, the wake, the report hold, the stage marks and the Wake-on-LAN time base, and sends none of power events 1 to 4 and no `awol.seen` write; a dealer edit, a clear and a click keep v1's UNKNOWN (which cancels a hold). The power agent builds the `'follow'` argument in the same change as the hold even though the address module is dormant, so PE8 is true the day the flags go on. The follow's power hint is sent only after the ARP confirmation or the undo. | As built, `address_changed` resets BOOTING and ON to UNKNOWN (`power.lua`), so power-timing's PE8 and §4.2 hold only if this rule exists; both contracts need the same lines of `power.lua`. Sources: address-follow AF27, FW16, §12.10; power-timing PE8, §4.2. | Settled. |
| V48 | **K3 is measured on both probe shapes.** K3b and K3d (a driver's `SetBindingAddress` on an addressed and on an empty static binding, and `GetDeviceMAC` tracking) run on `awol_probe_net` **and** on `awol_probe_tv`'s binding 6001 (proxy 5001 plus static 6001, the real driver's shape); `MEASURED_OS` is set only if both agree. `awol_probe_tv` and `awol_probe_projector` therefore carry the K3 actions too. | `GetDeviceMAC` is documented for a device "already identified in the project", and the net probe is a combo driver with no proxy, so it does not prove behaviour for the shape that ships. The extra cost is one more action set in a probe that K8 and AFK1 need anyway. Sources: address-follow F4, §13.1, §13.2. | Settled. **Amended 2026-12-06 ([`follow-enable-design.md`](follow-enable-design.md) §3, R-a): the second shape is `awol_probe_projector`, not `awol_probe_tv`**, since 2.0 ships the `projector` proxy and that probe's 6001 and connections are the shipped driver's (`tools/probes/build.sh` refuses any drift). **K3b and K3d ran on `awol_probe_net` and `awol_probe_projector` in Round 1 and agree; `MEASURED_OS` is `{ "3.4.3" }`** (Round 1, 2026-12-06): on both, at every write `GetBindingAddress` read the written address and `GetDeviceMAC` the new host's MAC from the first read at 0.0 s, and nil at an address with no host, never the old host's. |
| V49 | **The hub and the 4352 listener (AF18).** Build `hub.lua` and the seven `AWOL_*` messages, but dormant (`SHARE_UDP` false) and last in the writer's commit order so it can slip to the next release without touching anything else; ship it on only after K8, K9a and AFK1 pass. The listener changes everything else needs (`search(owner)` as the one enforcement of the 60 s gap and the hourly cap, candidates, the status fields `bound`, `receiving`, `role`, `hub`, rebind) land regardless; with `SHARE_UDP` false, `receiving` equals `bound`. AF-D1 (no `NetConnect` after `SetBindingAddress`) is recorded as a departure; K3g measures its cost. | The owner has one projector but the driver targets every configuration; there is no house evidence for `SendToDevice` between two devices of one file. Splitting the plumbing from the switch keeps the single-device path complete. Sources: address-follow AF18, AF-D1, §8, AQ6, §13.2 to §13.4. | Settled; **pending K8, K9a, AFK1**. K3g ran in Round 1 (2026-12-06, [`follow-enable-design.md`](follow-enable-design.md) §4.1): a one-shot `NetConnect` read `ONLINE` 7 ms later, but K3b passed without it, so AF-D1 stands. |
| V50 | **Search dependency and ownership.** K16 (`SendBroadcast` reaches UDP 4352) is a hard dependency of every search; if it fails, the ladder and T2 to T5 are off and discovery rests on the passive `%2LKUP`. AFC1 (conformance: a broadcast `%2SRCH` on the real segment) lives in `tools/fakepj/conformance.py`, so the fakes-Python agent owns it, not the checks agent; AFH1 stays in `hwcheck.py`. | The SDK says the broadcast destination port is generally ignored, so reaching 4352 is unproven; address-follow's work split puts `conformance.py` under two writers. Sources: address-follow F6, §13.6, §14. | Settled. **Amended 2026-12-06 ([`follow-enable-design.md`](follow-enable-design.md), #77): K16 ran in Round 1 with no probe bound to UDP 4352 (R-b), and the VM logged the controller's `%2SRCH` on UDP 4352, so the ladder and T2 to T5 stay on** (2026-12-06). Had it failed, beta 6 would add a `SEARCHES` switch, false, and follow only from the projector's own `%2LKUP` (that file's §4.2 row 3). End to end it is read by Find Projector on the house device after the install (checklist step 81, Round 2). AFC1 and AFH1 have not run. |
| V51 | **The audio gate and the frame.** The owner's answer 17 is **read** as yes to volume (Q8: a reading, whose confirmation was put to him in chat at 10:08 UTC, §13.4, no reply) and to closing every avoidable departure except the two he chose himself (D2 and D4, §8). Build audio now but dormant: a constant `AUDIO_FRAME` (default false) mirrors the XML `has_audio`; the XML ships the fallback frame (all volume and mute flags False) until the gate; `ledger_spec.lua` gains a check that `AUDIO_FRAME` equals the XML. The gate: H30, H31, K19 (receiver, soundbar or Speaker Point, amplifier rooms, the fallback probe beside it) and K13 on both frames. Pass: `has_audio`, up/down volume and toggle mute True, discrete mute True (False if K19 picks toggle only), discrete volume False, `throttled_vol_ms_rate` from H30 or undeclared. Fail: ship the fallback frame, keep D3 whole. If K19 shows the house's receiver room affected, or more than one dealer click, fall back automatically (the review's own rule); no owner question is needed unless that happens. | Capabilities are frozen and a property cannot gate them, so the gate is a decision before the first install; building dormant removes a serial tail after the hardware session and keeps both frames testable. Declaring unverified controls would break A23, so the default XML is the fallback until measured. Sources: av-compliance §5.3 to §5.6, §12; owner answer 17; V15. | **Pending H30 (ran in part: one level a step, acknowledged `k01y` in 25 to 35 ms with the projector's own speaker; the sound-return step is not in the findings), H31 (not run), K19, K13.** **Q8 answered yes by the owner (about 09:25 EST, V68, §13.1a): volume is offered**; the gate itself is unchanged and `AUDIO_FRAME` stays false in the first beta (the house receiver owns volume; K13 and K19 have not run). |
| V52 | **Volume, mute and the shared AVMT value.** Mute: discrete `%1AVMT 21` and `20` plus the 4660 toggle key `k01sU009`; ends accepted with `stored` in the detail, never landed; `MUTE_CHANGED` only after a discrete write read back equal, never after the toggle or an outside change; `VOLUME_LEVEL_CHANGED` never; level and tone commands refused. Volume: 4660 steps `k01sP201` and `k01sP200`; a hold is a bounded run (`VOL_HOLD_MAX_MS` 2000, `VOL_HOLD_MAX_STEPS` 8, provisional until K19 shows whether a stop arrives), steps in a run share one record. One AVMT sequencer (`avmt.lua`) serialises mute and blank, not queue-key coalescing; the picture module keeps its last known blank across a 2x code and Toggle refuses `blank_unknown` from an unknown state; the power-on unblank stays conditional on `AVMT ?` reading 11 or 31, a blank (Q-G only after H31). Volume and mute are state-changing: refused while off or starting, held on an identity mismatch. | No stop command is documented for these proxies and a runaway ramp on speakers is worse than a short menu scroll; mute and blank share one stored value, so interleaving corrupts both read-backs; the unblank is conditional as recommended and built (when this was written his reply 9, §13.1, had been a reading, not an answer; he answered yes at about 09:25 EST on 2026-12-03, §13.1a, V68). Sources: av-compliance §5.1, §5.4, §5.5; `08` R1.2, R2.2, R2.3. | Settled; dormant until V51's gate. **Q3 answered yes by the owner (about 09:25 EST, V68): `UNBLANK_ON_POWER_ON` stays true.** H16: the stored blank survives a standby (C11). The numbers: H30 ran in part (one level a step, each step acknowledged in 25 to 35 ms), H31 has not run, K19 is part A. |
| V53 | **Audio connections, eARC and transport health.** Declare the eARC output 4001 now (class `HDMI` assumed, `audio_provider_count` 2): the projector's HDMI 2 is its eARC port (DOC `01` §1.4, the projector's side), and adding 4001 later changes a capability count and costs a controller reboot; no owner question needed. **The receiver's side is ASSUMED**: that a Denon AVR-X2600H (the owner's model, answer 6) supports ARC or eARC at all, which of its HDMI outputs is the ARC-capable one, and that the output feeding the projector is that one all rest on his model number alone. Two more points are **ASSUMED from general knowledge, and not checked in the SDK or in any Denon document**: that standard ARC is negotiated over HDMI-CEC, and his rule is that nothing relies on CEC (it does not say CEC is switched off on the projector and the receiver; Q16 (a) asks), so the return may not come up with CEC off; and that the AVR-X2600H has eARC at all and is not ARC only. **K20 and H30 record both**: whether the sound returns to the receiver with CEC (the projector's and the receiver's HDMI control) off, and whether the receiver's menu or the Denon driver's connection names eARC or ARC. A return that works only with CEC on is a finding for the owner, whose rule is that nothing relies on CEC; it is not something the driver or the session turns on, and what it means for 4001 is decided on the finding before the settling PR. **K20 reads it before the settling PR** (WS reads the Denon driver's model string and connections in Composer; the owner reads the receiver's menu once for the output set for ARC or eARC, no change) and H30 gains a sound-return step, so a wrong guess is caught before the first install: a 4001 that cannot work is dropped then, because a connection can never be removed afterwards. The audio inputs 3000 to 3003 stay only if K13 shows Composer accepts and routes them on **both** frames; room 7000 keeps all three classes in both frames. The new 4660 frames' `no_reply` is counted apart from `K01_MUTE_LIMIT` (`K01_AUDIO_COUNTS_TOWARD_MUTE` false) until H30 and H31 record their acknowledgements. | A connection can never be removed and its classes never changed after release; the owner's receiver model (answer 6) makes the eARC path real; v1's mute rule assumed every frame answers. Sources: owner answer 6; av-compliance §3, §4.4 (A37, A38), §5.5, Q-F; v1 §6.2. | Settled; the 4001 class and the audio inputs pending K13, the receiver's side pending K20. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** the sentence that the audio inputs 3000 to 3003 stay only if K13 passes is superseded for 2.0: beta 5 removes 3000 to 3002 (departure D7) and lowers `audio_consumer_count` to 1, which costs the house one reboot; 3003 stays, pending K13. |
| V54 | **The Control4 guidelines (§8).** Departures after the fold: D1 kept; D2 kept (the owner's); D3 narrowed to the level half (no discrete volume, no level or state reported); **D4 new** = the icon's style, a faceted low-poly figurine of the projector itself rather than Control4's smooth vector look (his choice of the look, which the contract records as a departure; narrowed on the afternoon of 2026-12-03, `icons-design.md` §9); **AF-D1 new** = no `NetConnect` after `SetBindingAddress`. D1, D3's level half and AF-D1 are forced by the projector and inside `CLAUDE.md`'s rule (a departure only where the projector cannot do what Control4 expects); D2 and D4 are not, and stand only as his choices (reply 4; the icon's look, "go with round 2 icons", 13:05 EST), which the contract records as departures from the rule, each with his words (§8, `c4-av-guidelines.md` §7); he was not asked to call them exceptions. Rows: A57 and A58 designed with D4; A59 and A77 "designed, pending K3, K8, AFK1, K16" with A77 marked as this project's reading; A91 = a notification for each command received, A92 = a lone source command while not ready keeps the wake; correct A28 and §4.2 item 17 of the checklist (discrete mute **is** on the tv capability pages; the missing tv pages are the up/down volume and toggle mute flags); amend A23's wording (it is the checklist's own, not Control4's); the A5 text no longer leans on the dealer-selectable clause of PP 116 for the delay. | Each feature contract needs a "Control4 guidelines" section; this is the single set of row changes, in the same pull request that settles pending rows. Sources: av-compliance §4, §9 findings 9, 10, §11; icons §9; address-follow §10; power-timing §9. | Settled. |
| V55 | **The icon pair is declared in the first build of the real driver installed anywhere** (the dev-loop scratch device, a beta or the house), placeholder art allowed: in the header (`<small>`, `<large>`) and on proxy 5001 (`image_source`, `small_image`, `large_image`). **One rule for the frame and the dev-loop device (second pass; §11.4):** no build of the real driver is installed on the controller before the settling pull request. K12, K13, K19, PTK1, PTK2, K17 and K1, which decide the proxy, the connections, the capabilities, the `<config>` elements and the icon declaration, are all measured with probe drivers, which are separate drivers and need no reboot (V64); a proxy or a connection cannot be changed under an existing device (project corruption, FUND `14/_2`) and a capability change asks for the owner's System Manager reboot. So the first real device, §11.4's scratch device, is created under the settled frame, icon pair included, and the same frame goes into the first beta: no frame ever changes under a device. The dev-loop device is a **scratch device** in a scratch room with the VM's fake: it is **deleted at the end of every sitting and never becomes the house device** (unlike the Hue project's, whose dev device does), because it carries the fake's MAC override and persisted state; the house device is the first beta's, added at §9.2 C1. Of the probes only `awol_probe_icons` declares the pair; `awol_probe_tv` and `awol_probe_projector` must not, they are the K17 control. This corrects the review's "every probe declares". **The icon's first merge carried placeholder art under the final names and sizes** (to the legibility rules of `icons-design.md` §6 and the tests of its §8.4), so the icons work was never blocked on the owner's look; **settled the afternoon of 2026-12-03: the art is the render he chose, round 2 of the renders, and the placeholder sprites and the character maps are history** (`icons-design.md` §7.1). | A proxy device's tree icon is decided at creation, so no device may be created by a build older than the final declaration; the frame items that freeze are measured by probe drivers, whose devices do not matter for the real one, so waiting for the settling PR before installing the real driver costs only that the dev loop meets the real driver one step later (until then wave 2 verifies through the specs, the fake runtime and `tools/e2e_projector.sh`). Declaring the pair in the control probes would destroy K17's comparison. Sources: icons I2, §10; av-compliance §3, §8; `~/projects/c4-hue-driver/docs/icons-research.md`; FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`; v1 §11.4. | Settled; the art's look is the owner's choice of 13:05 EST (Q15 answered). **Amended 2026-12-04 ([`projector-driver-design.md`](projector-driver-design.md) P6, F4, §3):** the rule carries over to the new package: its first build, before its first device anywhere, declares the pair (renamed `awol_ltv3500_16.png` and `_32.png`) and the Navigator set, so no frame changes under one of its devices. |
| V56 | **The Navigator set** (70, 90, 300, 512, 1024 px) is designed and tested but not shipped, and `navigator_display_option` is not declared, until K17 shows a display proxy's Navigator uses the files (declaring it later costs a reboot, adding files is a plain update). No OS 4 vector. The Navigator sizes are "from the SDK README, unchecked locally". | Nothing documents the element for tv or projector; a reboot on a guess is not worth it. Sources: icons I4, I5, §5.4, §10; av-compliance §8 correction 3. | Settled; pending K17. **Amended 2026-12-04 ([`projector-driver-design.md`](projector-driver-design.md) F4, N1 to N5; [`research/12-navigator-halo-icons.md`](research/12-navigator-halo-icons.md)):** superseded for 2.0: the new package declares `navigator_display_option` with the five sizes, each a native render, in its first build, where a new driver's capabilities cost no reboot; K17 did not run, and the beta's B3 is the owner's look. Release 1.0's package declares none and gets no further build (O2). |
| V57 | **Superseded in part the afternoon of 2026-12-03 (`icons-design.md` §8, I8):** the renderer is `tools/icons/render_device.py` (numpy, run by hand, never by CI) and `tools/make_icons.py` is the standard-library checker of the committed files' properties, which also draws the K17 probe's Navigator group; the rest of this row (`build.sh`'s guard, `test_make_icons.py`) stands, and what it says of hand-drawn sprites and character maps is history. **`tools/make_icons.py`** stays standard library only (`struct`, `zlib`), serial (0.45 s for the whole set, looked at and left), writes the committed PNGs and is not run by `build.sh`; `build.sh`'s `check_package` gains a guard that every `image_source="c4z"` icon path exists in the package; `test_make_icons.py` compares decoded pixels and structure. **The two art fixes an earlier draft listed here are withdrawn** (the 32 px row 15 and the 16 px gauge on row 11): they were defects of the cone-and-eye reference maps, which `icons-design.md` §7.5 has dropped. Agent P16 hand-draws placeholder sprites; the rules (colour counts, one 4-connected region, an all-O outer edge, the contrast table) and the tests of `icons-design.md` §8.4 apply to whatever maps are in the tool, now or after an art commit. The owner's look at the `--inspect` sheet gates the release or a follow-up art commit, not the merge (V55, Q15). | Whatever the maps, the same rules and tests apply to them, so no hand fix of a particular map is written into the contract. Sources: icons §6, §8, §7.5, O5. | Settled. |
| V58 | **Likeness, hand-authoring and naming: withdrawn the afternoon of 2026-12-03.** The owner's decision of 06:33 UTC (the icon closely resembles the film's Voight-Kampff prop, in neo-noir pixel art, the copyright risk his) and the coordinator's two rules (hand-authored pixels; no title, lettering or logo) went with the pixel art, which he turned down the same day. The icon is now the projector itself, a faceted low-poly figurine in its real grey, round 2 of the renders, his choice at 13:05 EST (`icons-design.md` §7.1, I1, I7). What survives of the rules: no title, lettering or logo of anyone appears in the images, their file names, `driver.xml` or any string the driver shows (`icons-design.md` R11), and nothing is traced or sampled from a picture (R12). The film is named nowhere in the product, `NOTICE` and the Documentation tab no longer carry a sentence about it, and the codename blurb naming Rick Deckard is unaffected (answer 2 approved Deckard, in `.github/codenames.json`). D4 stays a departure that is his choice, narrowed to the style (§8). | The icon depicts the product the driver controls, so the exposure the first brief raised does not arise. Sources: `icons-design.md` §7.1 and §9; his answer 1 and its update (§13.1). | Withdrawn; replaced by `icons-design.md` I1 and I7. |
| V59 | **The frame lands in one coordinator commit, the first code commit of pull request 1, right after the documents commit that carries the amended tables (V67):** the §3.1 to §3.10 tables, `driver.xml`, `tests/fixtures/ledger.lua`, `ledger_spec.lua` and `awol_ltv3500_driver_spec.lua`. It is one commit and not a slice per feature or per pull request, because the ledger reads this file's tables, the fixture and the XML together and the contract already carries the whole frame: a slice with only the icon rows would leave the ledger red against every other row. `ledger_spec.lua`'s type match `cells[3]:match('^(%u+)')` becomes `'^([%u_]+)'` (RANGED_INTEGER reads as RANGED today), and the fixture gains range and default columns compared with the XML's `<minimum>`, `<maximum>` and `<default>`. The pinned proxy row of `awol_ltv3500_driver_spec.lua` gains the three image attributes and its PENDING list drops Q11. Defaults the build carries before the checks: the fallback audio frame with 4001 declared, both delay properties present marked PENDING PTK1 and PTK2, the icons declared, the flags false. | The ledger reads contract, fixture, Lua and XML together; any one of them changed alone turns it red. **Until this commit the amended §3 tables of this file are ahead of `driver.xml` and the fixture, and `ledger_spec.lua` fails four of its 28 cases (§3.2, §3.3, §3.5 and §3.6: 24 pass); so the documents commit is never merged alone (V67).** Sources: power-timing §10.7; icons §11; `tests/spec/ledger_spec.lua`. | Settled. |
| V60 | **Property order** (§3.5): appended after Inputs (row 16) and before the DEV-ONLY Dev Server row: 17 `Find And Follow Address`, 18 `Power On Delay (s)`, 19 `Input Switch Delay (s)`, 20 `Power-On Timing`. None of v1's rows moves. Writable rows are frozen in name, type and range at the first install. | Both contracts append after Inputs; this fixes one order, as address-follow §12.10 proposed. Sources: address-follow §12.2, §12.10; power-timing §5.1. | Settled. |
| V61 | **Architecture: files and seams.** Each file has exactly one writer across all contracts (the work split of §12.2), and each writer cuts its own seam as step 0 (a pure move, its existing spec unchanged and green) before adding features: `transport` to `health.lua` and `queue` to `queue_route.lua` (the transport and queue agent), `power_seq` to `power_evidence.lua` (the power agent), `actions` to `actions_address.lua` (the actions agent), `texts` to `texts_records.lua` (the texts agent), `driver.lua` to `rows.lua` (the coordinator, as wave 0's pure move; from wave 1 `rows.lua` belongs to the surface agent P11, V62). There is no global "piece 0" barrier. New logic goes in new files; `power.lua` (501 lines) and `power_seq.lua` (487) take only the few edited lines. | The seams are single-writer, so a barrier only serialises work; the 500-line aim is soft, but `power.lua` and `power_seq.lua` are the most-edited files of all four contracts. Sources: address-follow §14 piece 0; power-timing §10.3; v1 §4.1. | Settled. |
| V62 | **`driver.lua` wiring (§4.18).** The coordinator wires with the O table (74 of 180 locals used today, `lua_limits` passes), build order store, tcp_tx, transport, queue, identity, wol, inputs, picture (with avmt), keys, volume, listener, finder, follower, hub, address, power, proxy, actions, with `address` reached through late-bound closures. `OnNetworkBindingChanged` calls `address:edited()` only; v1's body becomes `on_address_edit(kind)`. The `delays` closures read `Properties['Power On Delay (s)']` and `['Input Switch Delay (s)']` at receipt; `first_rows()` resets the timing row at every late init; `status_of` passes `report_at`; the five consumers of `listener:status().bound` that mean "can hear" read `receiving`; the seven `AWOL_*` commands register in `dispatch.commands` **at load** (amended in wave 2: a sibling's late init is earlier than this device's, so one that arrives before this device's hub object exists is held by `hub.hold` and handled first when `hub:start()` runs; `hub.clear()` drops the held ones on the destroy paths only, never at a late init run again; `on_bye` is not wired, nothing consumes it); `OnDriverDestroyed` sends BYE first; the property handler for Find And Follow Address. **The coordinator wires but does not compute the rows:** `rows.lua` (the Status states, the Attention items `moved` (rewritten), `several_found`, `flapping`, `follow_failed`, `other_unit`, `wifi_offer` and `udp_taken` (changed), and Control Ports' role and hub, from `address:info()`, `listener:status()` and `hub:role()`) belongs to P11 from wave 1 (§12.2), and `driver.lua` only calls it. | Cycles in the build order and the 180-local limit make a table of objects and closures the only safe shape. Sources: address-follow §12.3; power-timing §10.3; v1 §4.18. | Settled. |
| V63 | **The fakes.** Unknown behaviour is a profile switch with a default that a hardware check sets, in both twins: `input.boot_stale_source`, `udp.lkup_on_address_change` (true, ASSUMED until AFH1), `udp.srch_filtered`, `mute.shared`, `avmt10.unmutes`, `volume.reachable_while_muted`, `k01.ack_volume`, `other_brand`, `imitator`, dual-homed and multi-projector networks. `fake_c4.lua` goes **first** in its writer's order (the address specs cannot run without its `binding_write`, ARP-by-address, UDP-table and delivery switches); address-side agents write against the §12.7 API of address-follow and report which cases they could not run until it lands. The two twins agree through the shared scenarios; after both finish, the coordinator reruns the scenario specs and sends one fix brief. | The specs of three contracts depend on the same runtime additions; two twins with one scenario file cannot be edited by one agent each without a reconcile pass. Sources: address-follow §12.7; power-timing §10.8; av-compliance §5.5; `fake-projector-design.md`. | Settled. |
| V64 | **The probes** are built as generated variants of one source with a declared delta each, replacing `build.sh`'s rule that display probes differ only in the proxy: `awol_probe_tv` and `awol_probe_projector` (the audio frame; K4, K5, K6, K12, K13, K19, the K3 actions, K8, AFK1, and PTK1 with a property `ON Answer Delay (s)`), `awol_probe_fallback` (`has_audio` False, the same connections), `awol_probe_icons` (the icon pair and the Navigator files, K17), `awol_probe_powerdelay` (`<power_delay>` and `<power_command_delay>`, PTK2), and `awol_probe_net`. Build every variant before installing any. Probes are new drivers, so installing them needs no controller reboot; a reboot is needed only if an installed package's capabilities change, and K3r, K3e's long saves and K10 ride with the owner's next reboot whenever it is. | The review wants a fallback probe, the icons contract wants a twin, power-timing wants a power-delay build; `build.sh` would refuse all three. The "one reboot for all probes" claim of the review conflicts with the probes README (a new driver loads at device creation). AQ4's remark that the first install's capability change needs a reboot is withdrawn too: under V55 no build of the real driver is installed before the frame is settled, so nothing in the order needs a reboot, and K3r, K3e's long saves and K10 stay parked until the owner reboots the controller for another reason (AQ4 asks leave to read them then). Sources: `tools/probes/README.md` and `build.sh`; icons §10; av-compliance §9 finding 11; power-timing PTK1, PTK2; address-follow AQ4. | Settled. **Amended 2026-12-04 ([`projector-driver-design.md`](projector-driver-design.md) §1, §3, §9):** the probes did not run before the owner chose the `projector` proxy; the new package's first build is its frame, the beta's B1 to B4 read it in place of K12 and K17, and installing a new package needs no controller reboot (HOUSE: Modern Forms 1.3 and Hue Discussion 549). |
| V65 | **The session** (§11.5): A1 gains K20 (the receiver's side of 4001), A2 (the net probe: K1, K2, K14, K3a to K3g, K9a to K9c, K15, K16, AFK1 where it fits), A3 (K12, K4, then PTK1 and PTK2, K5, K6, K13 on both frames, K17, K19, K8 and AFK1 with two tv devices), B3 (conformance, AFC1 included), then part C with the room free: PTH1 first, C1 to C7 as v1, H30 (with its sound-return step) and H31 after C5, C8 to C10 with the PTH2 timeline, **C10b** (the cold earliest-set boot), C12 and the optional C12b (AFH1), **C13 with one observation and three earliest-set cycles, C13b (PTH3, promoted from optional)**, C14 for the rest. PTK1 cannot run before K4. H30 begins with the owner reading the on-screen volume and the projector's CEC setting (stop and ask if system audio is on); H31 always ends with explicit `AVMT 20` and `AVMT 10`. PTK1 uses N = 0, 15, 45 and 90 with a Room Off at N/2. **The PTH2 sample and its rule are fixed in V41 before the session.** Findings go to the issues as comments with placeholders; one pull request then sets constants, the PENDING XML rows and the manual's markers (the settling PR); §11.4's dev-loop check follows it, then the first beta. | Orders the new checks by dependency and by who must be present. No build or release waits on the session (`CLAUDE.md`, "No long test waits"): the waits inside it are the projector's own (PTH2's 5 minute standby gap, H21's 5 minute idle connection, the boots), each designed into one step of a session the owner attends, and the questions only time can answer (K3r, the long saves of K3e, K10) are parked to his next controller reboot. Sources: power-timing §10.9; address-follow §13; av-compliance §10; v1 §11.5; `CLAUDE.md` (no long test waits). | Settled. |
| V66 | **Texts and the Documentation tab.** All new texts live in `texts_timing.lua`, `texts_address.lua` and `texts_audio.lua`, with `texts.lua` keeping `FIELDS` (new: `was`, `why`, `n`, `time`, `typed`) and a template placeholder without a field rendering `?` instead of raising; the reason keys `input_reverted`, `blank_unknown` and the address reasons are added to `texts_reasons.lua`. Status shows "Control4 told it is on at hh:mm:ss" while a hold is pending. `documentation.html` is rewritten **once** for all four: the five stale places (a fixed address, the "moved" Attention row, "address is not followed", ON at the first answer pending Q1, the icon pending Q11), the two properties and a Sequencing paragraph carrying a `PENDING PTK1, PTK2` comment, the Default Source setup step, the projector-with-soundbar step "set the room's Audio End Point back to the soundbar if Composer chose the projector" (only if audio ships), the address sections, the limits (one UDP listener shared, the controller's own /24 only, found only while on with PJLink on, automatic finding only on checked software), a line on houses with more than one projector, the reason for the 30 s guard in plain words, and "Off means not answering". | Every contract changes the manual; one writer avoids contradictory edits. Sources: power-timing §10.5; address-follow §12.5, §12.9; av-compliance §9 findings 1, 2. | Settled. |
| V67 | **GitHub, pull requests, changelog and agents.** File four issues first (power timing, address, audio, icons; labels from `.github/labels.json`, board 4), then **two pull requests, one after the other** (second pass; there is no shared integration branch). **PR 1, "frame and icons"**, is V59's wave-0 commit (the §3 tables of this file, `driver.xml`, the ledger fixture and spec, the pinned driver spec, `config.lua` at its defaults) plus agent P16's icon files with the placeholder sprites it hand-draws (V55) and `build.sh`'s icon guard; its branch is cut from `main` and carries **the documents commit first and the frame commit second** (below), it `Closes` the icons issue and merges first (as soon as agent P16 reports, §12.2's Order), so that everything else is cut from a main whose ledger is green. **Landing the documents round.** The documents round (the four new documents and every amended one, the §3 tables of this file among them) is committed first on PR 1's branch, and V59's frame commit follows it. The §3 tables are amended ahead of `driver.xml` and `tests/fixtures/ledger.lua`: between the two commits `ledger_spec.lua` fails four cases (§3.2, §3.3, §3.5 and §3.6), and CI's `lua-test` would be red on a documents commit merged alone. So the two commits travel in one pull request, CI runs on its head, where the ledger is green, the documents are never merged alone and the §3 hunks are not held back; the red ledger exists only between two commits of one branch. **PR 2**'s branch is cut from the `main` that PR 1 leaves (the other agents' files wait uncommitted in the one checkout until then) and carries the three features (power timing, audio, address), with `Closes` for their three issues and each one's `CHANGELOG.md` Unreleased line (the delays and the timing row, address finding and following and Use This Address, audio if the gate passes). **The icon's Unreleased line** (the device now has its own icon) is written by agent P17 with the others, because `CHANGELOG.md` is agent P17's file, and rides in PR 2; PR 1's body says where it is, and no release is cut between the two merges, so the line is in place before any release. PR 2 is one pull request and not three because V61's single-writer files (`power.lua`, `power_seq.lua`, `power_evidence.lua`, `surface.lua`, `texts*.lua`, `store.lua`, `proxy.lua`, `rows.lua`, `tools/hwcheck.py`, `tools/probes/awol_probe_tv/`, the ledger) carry the code of more than one feature and no agent runs git, so no per-feature cut of the history exists; this is an exception to `CLAUDE.md`'s one pull request per feature, recorded in PR 2's body with a table of feature, agent and files, and its commits are one per agent in §12.2's order, so a reviewer can go agent by agent. The settling pull request follows the hardware session (V65). Docs: the new documents are indexed in `docs/README.md`, none linked from the front page; this decision set and every agent hand-back go to Discussions. `docs/status.md` was updated on 2026-12-03 and names 1.0 Deckard. Every agent: Opus 5.5 at effort xhigh, runs no git, sends no packet to any device (`hwcheck`, the probes and the fake tools are built and tested against loopback only), does not read `local/`, uses placeholders only, copies no Snap One, AWOL or JBMIA text, and cites the SDK file for every API claim; done = its specs pass, luacheck clean, `tools/lua_limits.py` passes; the coordinator runs `tools/check.sh` and `tools/build.sh`. | `CLAUDE.md` process rules; the file overlap makes four concurrent branches unworkable and a per-feature cut of one branch impossible without git by the agents, so the frame (which the ledger forces into one commit) goes first with the icons and the features follow together. Sources: `CLAUDE.md` (How I want you to work, Working with agents); icons §11. | Settled. |
| V68 | **The settling contract (2026-12-03, issue #30), from the hardware session of 09:31 to 11:20 EST (§11.5, "Results").** **1. The off keeps its path and gains a confirming OK.** `POWER_OFF_PATH` stays `standby` (4660 `Power_Off`, ``k01s`000``). After `Power_Off` is acknowledged (`k01y`) the driver confirms the projector's own power-off dialog with one OK (`k01sU004`, the existing `key_enter` frame), so the unit is off about 6 s after the key instead of the dialog's 23 s countdown. (a) A switch `OFF_CONFIRM_OK` (true) and a constant `OFF_CONFIRM_READ_MS` (1000) in `config.lua`, and a route `power_off_ok` (kind `key`, server `k01`). (b) `OFF_CONFIRM_READ_MS` after the acknowledgement the driver makes **one fresh `%1INPT ?` read**; only if it answers `ERR3` (the dialog is an Android screen) does it send the OK, **exactly once per off, on the 4660 link, never repeated, never retried, never on PJLink**. (c) Any other answer (an input number, `busy`, silence, an error) sends nothing more: the countdown turns the unit off by itself. (d) The OK is part of the same off request: it counts as no new command, does not restart `OFF_WINDOW_MS` and is skipped if a newer command (an `ON`) has arrived meanwhile. (e) The off's record says whether the OK was sent: its detail carries `ok` (true when the frame was written) and, when it was not, `ok_why` (`no_ack`, `newer_command`, `address_moved`, `no_read`, `not_dialog`, `not_sent` or `ended`); Last Action names the OK only when it was pressed. `%1POWR 0` (the shutdown) stays built and selectable through `POWER_OFF_PATH` but is not the default: it ends with no dialog, but one boot after it came up squashed (Zoom Auto, while the signal still read 3840 by 2160; re-selecting Auto fixed it) and a second boot after it was normal. **2. The constants the session measured or settled** are in §6.4, each marked "measured 2026-12-03": `WAKE_WINDOW_MS` and `BOOT_WINDOW_MS` 120000 (PJLink answered 41 to 43 s after the wake in nine wakes, a ping 17.6 to 20.6 s); `BOOT_SETTLE_MS` 1000 and `INPUT_AFTER_READY_MS` 0; `STANDBY_LOOKS` `silent` confirmed; `CONFIRM_SILENCE_MS` 5000, `OFF_MIN_HOLD_MS` 5000 and `OFF_WINDOW_MS` 60000 kept; `K01_KEEP` true; `INPUT_SETTLE_MS` 2000; `INPUT_TRIES_ON` 12, `INPUT_WINDOW_ON_MS` 60000, `INPUT_RETRY_GAP_MS` 5000 and `INPUT_HOLD_MS` 3000 kept; `TVAPP_EVIDENCE` false; `UNBLANK_ON_POWER_ON` true; `AUDIO_FRAME` false (the owner's receiver owns volume; K13, K19 and H31 have not run); the address flags stay off (part A has not run); every other constant is unchanged. **3. V41's rule and power-timing §7.4, applied.** The sample is four earliest-set boots (the cold boot of C10b and C13's cycles 2a, 2b and 2c, after standby gaps of 17 s, 31 s, 5 minutes and a random gap): every earliest set, sent at the first PJLink answer, landed on the first try (**L = 0 s**), the read-back agreed at 2.3 s (**W = 2.3 s**, **T = 2.3 s**) and no revert showed in the 15 s watch after any landing (**R = 0**); the source picture was up 30 to 33 s after the wake and PJLink first answered 41 to 43 s after it, already reading the Default Source's input. V41's outcome (i), L at most 6 s in all four, would **keep** the defaults (settle 5000, margin 1000), and §7.4 would keep the margin at 1000. **This contract departs from the letter of both, on the evidence and by its own decision:** the sample beat the rule's threshold by the whole 6 s, the owner's reply 9 asks to poll until it is known and to wait only as long as needed, and the read-back loop (a fresh read before the first set, a recheck, a repeat after every read that disagrees) makes an early set harmless; so `BOOT_SETTLE_MS` is 1000 (ready one second after the first contact) and `INPUT_AFTER_READY_MS` is 0 (the first set goes at ready, after the fresh read and the Input Switch Delay). The other rules of §7.4 give what the session already holds: T at most 4 s keeps the 5 s gap, W at most 45 s keeps the 60 s window and the 12 tries, R = 0 keeps the 3 s hold read. `TVAPP_EVIDENCE` stays false (no boot needed it). The ranges 0 to 120 and 0 to 60 of the two delays are re-confirmed (V39). **4. The owner's answers of about 09:25 EST** (Q3, Q8, Q14, Q16, §13.1a) change nothing in the build; each confirms what is built (V38, V51, V52). **5. The wake looks at both servers (second pass of the settling pull request, 2026-12-03).** The session saw PJLink answer 41 to 43 s after the wake in nine wakes and 4660 answer once, at 58 s, and not in the reads of the other eight, so a poll that looked at 4660 alone would end a wake at 4660's time (a minute or more, or never) or at the wake window with PJLink up since about 42 s, and would take a projector switched on with its own remote for off while PJLink answers. The poll in UNKNOWN, OFF, WAKING and UNREACHABLE therefore alternates PJLink's `INPT ?` and the 4660 probe (`power_seq.lua`; PJLink is looked at every second poll, so every 4 s while waking), and an answer or an accepted connect from either server ends the state: the first wins. Against the shared fake with the unit's timings the proxy `ON` goes at about 45 s and Power State reads On at about 46 s (a power-on lands in about 46 s when the projector already shows the input, about 52 s when a set and its read-back are needed); PJLink's 41 to 43 s plus the alternation's 0 to 4 s is what a dealer sees. **6. The off lands at confirmed silence, not when the unit goes dark.** The unit is dark about 6 s after the key with the OK (23 s without it), but it refuses connections for about 5 s after its ports close, and a refusal is not silence (`STANDBY_LOOKS` is `silent`); `CONFIRM_SILENCE_MS` then needs two silent contacts at least 5 s apart. Measured with the real modules against the shared fake: Last Action "Off: landed in 20 s" (19.8 s) and Power State Off at the same moment with the OK, "landed in 38 s" without it, both inside `OFF_WINDOW_MS`. The manual, the checklist (steps 13 and 49), the changelog and the README say the projector is dark at about 6 s and Control4 is told at about 20 s. | The findings of the session (`docs/status.md`; the comments of issue #30, placeholders only); V41 and §7.4 for the rule; the owner's own idea of the OK, tried on the unit. | Settled for the checks that ran (H7, G4, H16, H21, G7, C12, AFC1, PTH1 to PTH3, and G1 and H23 in part). The Composer checks of part A are **not run**: K1 to K20, PTK1, PTK2 and AFK1 keep every row that names them pending. |

**PTK1's three outcomes (V39), decided here before the session.** "Safe" means a Room Off at N/2 delivers `OFF` to the probe and to every other device on the path for N = 15, 45 and 90 (N = 0 is only the baseline, V39), and the late `ON` breaks nothing in the room. "Moves the chain" means at least one of: another device on the path receives a command later by about N than at N = 0; room variable 1010 or Navigator's Watch state changes at about N rather than at the command; a throwaway programming line on a power-looking event fires at about N. A PTK1 that was not run counts as outcome 3.

| PTK1 finds | The first install ships | The owner's lever, and what the manual says |
| --- | --- | --- |
| **1. Safe, and the hold moves the chain** | `Power On Delay (s)` as built (row 18) | the property; the manual says what it moves (what Director and the other drivers do with the notification) and what it does not (Power State, `IS_ON`, Powered On) |
| **2. Safe, but it moves nothing** (only the Devices-list display lags, or nothing visible) | if PTK2 shows the native `<power_delay>` and `<power_command_delay>` work for this device type: **the native elements** (declared before the first install, V39) and no `Power On Delay (s)`, since a display-only property beside a working native lever only confuses; if PTK2 shows they do nothing: `Power On Delay (s)` **documented as display-only** (tooltip and manual say so in plain words) | the native element, or the display-only property plus a Delay line after Powered On |
| **3. Unsafe** (an `OFF` is skipped for the probe or another device, or the late `ON` breaks the room), **or not run** | `Power On Delay (s)` is **withheld** (its XML row goes in the settling PR; the hold code stays built, tested and dormant) and the **fallback ships in row 18's place under its own name: `Powered On Delay (s)`**, RANGED_INTEGER 0 to 120 whole seconds, default 0, read when the projector becomes ready | the fallback delays **only the Powered On event** (event 1), N seconds after ready, for a Control4 `ON` that woke the projector, with V40's release and cancel rules applied to the event (a contact within `FRESH_READ_MS`, observed ON, the last command not an `OFF`; cancelled, never fired late, if the state leaves ON or a Control4 `OFF` arrives; Powered Off never fires for a boot whose Powered On did not, PTA2). The proxy `ON`, Power State, `IS_ON` and Status are never held, so Director's belief cannot go stale and nothing can skip an `OFF`. Programming lines that hang on Powered On get the delay, lines that read the `POWER_STATE` conditional do not, and the manual says so |

The fallback is not built now: it is a few lines of `power_hold.lua` (the same timer and rules, firing event 1 instead of the proxy `ON`) and its spec, written by the settling PR if PTK1 lands in outcome 3 (a property can be added by an update, `EC` F4, so waiting costs no frame). If the owner answers Q14 (b) "yes, the Powered On event should wait too", the fallback ships in every outcome, beside whatever PTK1 allows. The hand-back that reports PTK1 and the first release notes say which outcome applied, in plain words, not only the manual.

---

## 3. The release-1 frame

What the first device on the house freezes (`EC` §11). **Final** = written
as below; **pending** = its check must settle it before the first install,
or it is left out (where adding later is possible) as the row says.

**Amended 2026-12-03 (V59):** the tables of §3.1 to §3.10 are the release-1
frame as the build carries it before the checks, edited in place; each changed
row says which pending check decides it. The two audio frames are in §3.12,
the messages between devices in §3.13, and the new reason keys, the pending
markers and what is unchanged in §3.14. The frame lands in one commit with
`driver.xml`, the ledger fixture and the two specs (V59), or the ledger stays
red.

### 3.1 Header (`driver.xml`)

| Element | Value | Status |
| --- | --- | --- |
| file | `awol_projector.c4z` | final |
| `<name>`, `<model>`, `<manufacturer>`, `<creator>`, `<copyright>` | as the scaffold (`SC` §2.1): "AWOL Vision LTV-3500 Pro (community)", "LTV-3500 Pro (community driver, local network)", "AWOL Vision", `c4-awolvision-driver`, the owner's Apache line with "Not affiliated with AWOL Vision or Snap One" | final |
| `<control>` / `<controlmethod>` / `<driver>` | `lua_gen` / `IP` / `DriverWorks` | final |
| `<composer_categories>` | `Audio/Video` (XML `15_common_xml/_100-composercatagories.md`) | final |
| `<combo>` | removed (the scaffold's combo driver was never installed) | final |
| `<minimum_os_version>` | `3.3.0` | final |
| `<script jit="1" file="driver.lua"/>` | jit stays 1 for good (FUND `7_driverworks_and_luajit/_1-OS3LUAJIT.md`) | final |
| `<documentation file="www/documentation.html"/>` | | final |
| `<proxies>` | `<proxy proxybindingid="5001" primary="True" name="AWOL LTV-3500 Pro">tv</proxy>` | pending K12 (V2); the name is short and differs from the stock driver's "AWOL Projector" (`AV` A46) The proxy element also carries the icon attributes of the next row (V55). |
| icons | `<small image_source="c4z">images/devices_sm/awol_projector_16.png</small>` and `<large image_source="c4z">images/devices_lg/awol_projector_32.png</large>` right after `<version>`; on proxy 5001 the three attributes `image_source="c4z"`, `small_image="images/devices_sm/awol_projector_16.png"` and `large_image="images/devices_lg/awol_projector_32.png"`, written after `name` (the `<proxies>` row above keeps the form the ledger parses). Replaces the comment "No icons in v1 … PENDING Q11" | final in what is declared (V55: in the first build of the real driver installed anywhere, placeholder art allowed for the first merge; no controller reboot); the art is the owner's choice of 13:05 EST (Q15 answered: round 2 of the renders, the projector itself) |
| `navigator_display_option`, `display_icons` | not declared; added inside `<capabilities>` only if K17 shows Navigator uses the Navigator set (costs one reboot); the five `experience_<size>.png` files ship only then | pending K17 (V56) |
| `<config>` | `<power_delay>` and `<power_command_delay>` not declared, unless PTK2 shows Director honours them for this device type; decided before the first install | pending PTK2 (V39) |

### 3.2 Capabilities

| Capability | Value | Status |
| --- | --- | --- |
| `has_discrete_input_select` | True | final (FW `INPT`) |
| `has_toad_input_select` | False | final (`AV` A32) |
| `has_audio` | False | pending H30, H31, K19, K13 (V51): False is the fallback frame the build carries; True in the audio frame of §3.12 if the gate passes |
| `has_up_down_volume_control` | False | pending H30, K19 (V51): True in the audio frame |
| `has_discrete_mute_control`, `has_toggle_mute_control` | False | pending H31, K19 (V51): True in the audio frame (discrete False if K19 picks toggle only) |
| `has_discrete_volume_control` | False | final (no channel sets or reads a level, `08` R1.5; D3's level half, forced) |
| `throttled_vol_ms_rate` | not declared | pending H30 (V51): the value H30 measures, never below 200, else undeclared |
| `has_discrete_channel_select`, `has_channel_up_down`, `requires_channel_after_input`, every bass, treble, balance and loudness flag | False | final (`AV` A30) |
| `video_consumer_count` | 4 | final |
| `audio_consumer_count` | 4 | pending K13 (V29, V53) |
| `audio_provider_count` | 2 | pending K13 (V53): 4001 is declared now, so 2; K13 checks its class |
| `video_provider_count` | 0 | final |
| `has_feedback` | not declared | final (`AV` A32) |
| `<transports>` | not declared | pending K12 + G1 (V30) |

**Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** this table stays 1.0's. 2.0 from beta 5 declares
`audio_consumer_count` 1 (AV In's 3003 only), its other capabilities as above.

### 3.3 Connections

| Id | Type | Name | Class | Consumer | Notes | Status |
| --- | --- | --- | --- | --- | --- | --- |
| 5001 | 2 proxy | AWOL LTV-3500 Pro | `TV` | False | | pending K12 |
| 6001 | 4 network | Projector Network | `TCP`, ports 4352 and 4660, each with `auto_connect`, `monitor_connection`, `keep_connection` and `keep_alive` False and `suppress_connection_events` True; no delimiter | True | the address only (V4) | pending K1 |
| 1000 | 5 video | HDMI 1 | `HDMI` | True | `proxybindingid="5001"` | final |
| 1001 | 5 video | HDMI 2 | `HDMI` | True | the eARC port (DOC `01` §1.4) | final |
| 1002 | 5 video | HDMI 3 | `HDMI` | True | | final |
| 1003 | 5 video | AV In | `COMPOSITE` | True | | final |
| 3000–3002 | 6 audio | HDMI 1, HDMI 2, HDMI 3 | `HDMI` | True | paired by name with 1000–1002 (`AV` A37); routing only, no projector volume in v1 | pending K13, default included on both audio frames (V53) |
| 3003 | 6 audio | AV In | `STEREO` | True | paired with 1003 | pending K13, default included on both audio frames (V53) |
| 4000 | 6 audio | Optical Out | `DIGITAL_OPTICAL` | False | first audio output at 4000 (PP `30.5_tv_proxy_events/_0-HEADER.md`) | pending K13, default included on both audio frames (V53) |
| 4001 | 6 audio | HDMI 2 eARC Out | `HDMI` [assumed] | False | the projector's HDMI 2 is its eARC port (DOC); that the receiver's output feeding it can carry the return is ASSUMED (K20); declared now because adding it later changes a capability count and costs a reboot (V53); a 4001 that K20 shows cannot work is dropped before the first install | pending K13: the class; pending K20: the receiver's side |
| 7000 | 7 room | Room Selection - Output | `VIDEO_SELECTION`, `AUDIO_SELECTION`, `AUDIO_VOLUME` | False | id 7000 for auto-binding (PP `116_proxy_and_protocol_best_practices/_2-AUTOBINDINGSANDTVDRIVERS.md`); keeps all three classes in both audio frames (V53) | final |

The class names `HDMI`, `COMPOSITE`, `STEREO`, `DIGITAL_OPTICAL`, `TCP` and
the room classes are those of the TV example in XML
`15_common_xml/_34-connections.md`.

**Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** this table stays 1.0's. 2.0 from beta 5 declares no
3000 to 3002: the example cited above gives its HDMI inputs no audio input of their own and pairs one only
with its composite input, as 3003 is here. Every other row is 2.0's too.

### 3.4 The input table

Programming and pathing name inputs by binding id, so this table is frozen.

| Video id | Audio id | Name | PJLink code | 4660 frame id | Status |
| --- | --- | --- | --- | --- | --- |
| 1000 | 3000 | HDMI 1 | `31` | `input_hdmi1` (`k01sB014`) | 31 was set over PJLink and read back, and `k01sB014` selects HDMI 1 and reads back (UNIT, 2026-12-03, V68); the port label is the firmware's (FW, `04` Q11) |
| 1001 | 3001 | HDMI 2 | `32` | `input_hdmi2` (`k01sB024`) | 32 is HDMI 2 on this unit (UNIT: `INPT ?` answered 32 every time while the receiver's input was showing, and, with Default Source on HDMI 2, at the first answer of the timed wakes, C8 to C10; in the earliest-set boots the first PJLink line was already a set, so that read was not made in every wake); `k01sB024` selects it and reads back (UNIT, 2026-12-03) |
| 1002 | 3002 | HDMI 3 | `33` | `input_hdmi3` (`k01sB034`) | `%1INST` lists 33 (UNIT); the port label stays ASSUMED (FW) until the session record says it was read, H23 |
| 1003 | 3003 | AV In | `34` | `input_av` (`k01sB001`) | `%1INST` lists 34 (UNIT); the port label stays ASSUMED (FW) until the session record says it was read, H23 |

If H23 shows another order, the codes move between rows; the binding ids and
names never move (they follow the back panel). `INPT ?` answers outside this
table: `0` (LiveTV on another source) reads "Other source" (variable
`Other`), `ERR3` reads "Android home or app". An input that could not be read
is "Unknown" on the Current Input row and in the variable; the reason goes to
Last Action.

**Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** this table stays 1.0's. In 2.0 from beta 5 the Audio
id of HDMI 1 to 3 (3000 to 3002) is no connection: `projector/inputs.lua` keeps each as its row's `alias`,
which a `SET_INPUT` may still name and which selects that HDMI input; AV In keeps 3003 as a declared audio
input. The binding ids, names and codes do not move.

### 3.5 Properties, in this order

Writable rows are frozen in name and type; read-only rows may change later
(`EC` P5). Exact texts in §10. **Amended 2026-12-03 (V60):** rows 17 to 20 are
appended after Inputs and before the DEV-ONLY row, none of v1's rows moves,
and the writable rows are frozen in name, type **and range** at the first
install.

| # | Name | Type | Values | Writable |
| --- | --- | --- | --- | --- |
| 1 | Driver Version | STRING | `<build>`, `<build>-dev`, or the OS refusal text | no |
| 2 | Debug Mode | LIST | `Off` (default), `On` | yes |
| 3 | Status | STRING | §10.1 | no |
| 4 | Last Action | STRING | §10.2 | no |
| 5 | Attention | STRING | §10.3; `None` when nothing needs the owner | no |
| 6 | Power State | STRING | `Unknown`, `Off`, `Waking`, `Starting`, `On`, `Turning Off`, `Not Answering` | no |
| 7 | Current Input | STRING | `HDMI 1` … `AV In`, `Android home or app`, `Other source`, `Unknown`, with "(since hh:mm)" | no |
| 8 | Picture | STRING | `Shown`, `Blanked by Control4 at 21:02`, … (§10.4) | no |
| 9 | Control Ports | STRING | per server: PJLink, 4660, UDP 4352 (§10.4) | no |
| 10 | Projector | STRING | model, firmware, the projector's own name | no |
| 11 | Projector Address | STRING | mirror of 6001's address, which stays its first token; then `(not moved automatically)` for a pending address, or the whole text `none` (armed) or `none (stopped)` (AF28) | no |
| 12 | MAC Address | STRING | the MAC in use, and how it was learned | no |
| 13 | MAC Address Override | STRING | empty, or a typed wired MAC | yes |
| 14 | PJLink Password | STRING with `<password>true</password>` (FUND `15_composerpro_interface_into_the_sdk/_1-PROPERTIES.md`) | empty by default | yes |
| 15 | Found Projectors | STRING | Find Projector's result, each answer with its class (§10.4) | no |
| 16 | Inputs | STRING | `HDMI 1: <bound source> · HDMI 2: nothing bound …` from `C4:GetBoundProviderDevice` (API `32_serial_network_device/_4-GetBoundProviderDevice.md`) | no |
| 17 | Find And Follow Address | LIST | `On` (default; an empty value reads On), `Off` | yes |
| 18 | Power On Delay (s) | RANGED_INTEGER | 0 to 120, default 0, whole seconds | yes; pending PTK1 (V39); the range too (§6.4) |
| 19 | Input Switch Delay (s) | RANGED_INTEGER | 0 to 60, default 0, whole seconds | yes; pending PTK2 (V39); the range too, PTH2 (§6.4) |
| 20 | Power-On Timing | STRING | default `No power-on seen since the driver started`; then the stage times of the last boot watched (§10.4) | no |
| — | Power Off Method | LIST | `Standby (like the remote)`, `Full shutdown (PJLink)` | yes; only if H7 shows a wake from both offs (V24) |
| — | Dev Server | STRING | the dev loop (DEV-ONLY block) | dev builds only |

**Amended 2026-12-03 (V39, V46, V60).** The two delays are whole seconds, read
**once**, when a Control4 `ON` is received, and kept in the intent; an empty or
non-numeric value (a fresh device's table at its first init, `EC` F28) reads as
0, a number outside the range clamps to it and a decimal floors
(`delays.lua`, §4.20); neither delay has a property handler. The properties
carry a `<tooltip>` (the XML reference has no `<description>` for a property or
an action, address-follow F21). The delay tooltips are those of power-timing
§5.1: for `Power On Delay (s)`, "Seconds after the projector first answers, in a
power-on Control4 started, before Control4 is told it is on. 0 tells Control4
at once. Raise it only if something in the room needs the projector to count as
on later. The Power State row and the Powered On event do not wait."; for
`Input Switch Delay (s)`, "Extra seconds to wait, after the projector takes
commands, before the driver switches its input in a power-on. 0 switches as soon
as a read shows the switch is needed." The tooltip of `Find And Follow Address`
says what it switches (proposed wording: "On: the driver looks for the projector
on the network when this device has no address, and follows it to a new address.
Off: no search, no check and no change of the address. An address changed here
under Connections is never overwritten."). **The ledger reads rows 1 to 20
above; rows 18 and 19 are in the XML from the first build, marked PENDING PTK1
and PTK2 there, so the ledger compares their type, range and default** (V59). **Their ranges stay open until the settling PR:** PTK1 (its longest N is 90) and PTH2 (the measured boots and landings) may still change the maxima, the settling PR re-confirms them, and only then are the rows frozen (§6.4). If PTK1 lands in outcome 3 (V39), row 18 becomes `Powered On Delay (s)` with the same type, range and default.

### 3.6 Actions (free to change later)

All with `sort_order`, each unique (`AV` A54).

| Order | Name | Command | What it does |
| --- | --- | --- | --- |
| 0 | Test Connection | `TestConnection` | One read on each server, the identity check, and a summary in Last Action; reads only. |
| 1 | Find Projector | `FindProjector` | One broadcast `%2SRCH`; for 5 s collects `%2ACKN` replies, reads each unclaimed one (`CLSS ?`, `SVER ?`, `INF2 ?`, never a digest), writes Found Projectors (address, MAC and class of each, this device's MAC marked) and sets the offer for Use This Address. Never writes the address. |
| 2 | Use This Address | `UseThisAddress` | Writes the address of the offer (the projector that announced itself with the MAC in use and was held back by a gate, or the one eligible candidate of the last Find Projector, younger than 10 minutes) after reading it again; refuses another projector's MAC and another device's address. No ARP confirmation and no automatic undo: it is the dealer's decision. |
| 3 | Use This Projector | `UseThisProjector` | Accepts the projector answering at the address as this device's: learns its MAC, keeps the old one in history, clears the hold. |
| 4 | Use Previous Projector | `UsePreviousProjector` | Restores the previous MAC from history (undoes the action above, or a first learning). |

### 3.7 Events (ids final)

Each description carries `NAME`; ids from 1, `sort_order` equal to the id
(XML `40_events_xml/`, FUND `12.5_Events/_10-SORTINGEVENTSINCOMPOSERPRO.md`).
Fired with `C4:FireEventByID` (API `7_event/_4-FireEventByID.md`).

| Id | Name | Fires when |
| --- | --- | --- |
| 1 | Powered On | the projector became ready (state On) after being off, by any cause |
| 2 | Powered Off | silence confirmed after the projector was on, by any cause |
| 3 | Turned On Outside Control4 | with 1, when no Control4 `ON` was being carried out |
| 4 | Turned Off Outside Control4 | with 2, when no Control4 `OFF` was being carried out |
| 5 | Power On Failed | a Control4 `ON` ended without the projector answering, or without its input confirmed |
| 6 | Power Off Failed | a Control4 `OFF` ended with the projector still answering |
| 7 | Input Changed | a read-back shows a different input than the last one shown (by any cause) |
| 8 | Command Failed | any other Control4 command ended failed, or was refused for a fault (§1.2): an input outside a power-on, a Picture Blank, a key |
| 9 | Needs Attention | a line was added to the Attention row |
| 10 | Attention Cleared | the Attention row became `None` |

### 3.8 Variables (order final)

Added in `OnDriverInit` in this order (API `36_variable/_1-AddVariable.md`;
FUND `28_api_specific_info/_2-DRIVERINIT.md`), read-only, seeded from the
persisted last values so a start shows no change (`EC` T9).

| Order | Name | Type | Values |
| --- | --- | --- | --- |
| 1 | POWER_STATE | STRING | the Power State words of §3.5 |
| 2 | IS_ON | BOOL | `1` in Starting and On, else `0` |
| 3 | CURRENT_INPUT | STRING | `HDMI 1`, `HDMI 2`, `HDMI 3`, `AV In`, `Android home or app`, `Other`, `Unknown` |
| 4 | PICTURE_BLANKED | BOOL | the stored blank as Control4 last set and the projector last reported |
| 5 | ATTENTION | STRING | the Attention row's text, empty when none |

### 3.9 Conditionals (names, types and LIST items final)

Answered in `TestCondition` (FUND `10_conditionals/_4-USINGTHETESTCONDITIONFUNCTION.md`).
Lists are static: dynamic conditionals are OS 4.1 only (FUND
`10_conditionals/_2.5-DYNAMICCONDITIONAL.md`).

| Name | Type | Items |
| --- | --- | --- |
| IS_ON | BOOL | |
| POWER_STATE | LIST | `Off`, `Waking`, `Starting`, `On`, `Turning Off`, `Not Answering`, `Unknown` |
| CURRENT_INPUT | LIST | `HDMI 1`, `HDMI 2`, `HDMI 3`, `AV In`, `Android home or app` |
| PICTURE_BLANKED | BOOL | |

### 3.10 Programming commands (names, parameters and LIST items final)

`sort_order` on all (FUND `9_commands/_1-COMMANDS.md`). Each description says
it acts on the projector directly.

| Order | Command | Parameter | Items | Status |
| --- | --- | --- | --- | --- |
| 0 | Picture Blank | State (LIST) | `On`, `Off`, `Toggle` | final (V13) |
| 1 | Send Key | Key (LIST) | `Up`, `Down`, `Left`, `Right`, `OK`, `Back`, `Menu`, `Settings`, `Home` | pending G1: only the keys G1 saw work ship |

No Select Input command: inputs come from Control4's pathing (`AV` A18,
`EC` P8); one can be added later. **Amended 2026-12-03:** §3.7 to §3.10 are
unchanged (PT11, AF15): volume and mute are proxy commands and add no
programming command, and `IS_ON`'s statement stays "Projector is on or
starting".

### 3.11 Persisted keys (schema 1)

Written with `C4:PersistSetValue` (API `26.5_persistence/_4-PersistSetValue.md`),
only when the value changed; read once at start (`EC` T6).

| Key | Value | Purpose |
| --- | --- | --- |
| `awol.schema` | `1` | the schema version; an unknown higher version is read for the keys it knows and never rewritten or deleted (`EC` T4, T5) |
| `awol.identity` | `{ mac, how = "arp" \| "ackn" \| "k01" \| "override" \| "project" \| "accepted", at = epoch, model, sver, name, history = { { mac, until = epoch }, … up to 3 } }` | the projector this device is; survives update and reboot |
| `awol.seen` | `{ power = "on" \| "off" \| "unreachable", input = "31" \| …, blank = "11" \| "10" \| nil, at = epoch }`; `on` means last seen **ready**: ON and SHUTTING_DOWN persist `on`, OFF, WAKING and BOOTING `off`, UNREACHABLE `unreachable` | **only** to seed variables and to decide whether a start fires an event; never re-applied (`AV` A74) |
| `awol.controller` | the controller's address at the last start (`C4:GetControllerNetworkAddress()`, API `32_serial_network_device/_5-GetControllerNetworkAddress.md`) | `EC` L16 |
| `awol.intent` | `{ kind = "on", input = binding id \| nil, received = epoch, deadline = epoch }`, both in whole seconds of `ctx.epoch()` (the driver's only use of `os.time`; specs fake it). Only power writes it, only for an `ON` | the update resume of V20; deleted when the intent ends; refused by the store unless `deadline` is not before `received` and at most `store.MAX_INTENT_S` (3600 s) after it |
| `awol.unsupported` | `{ sver = text, pjlink = { op = true }, k01 = { op = true } }` | features a firmware stopped answering (`EP` S6); cleared when `sver` changes |
| `awol.debug_until` | epoch or nil | Debug Mode's automatic Off (`EC` T7) |
| `awol.wake_seen` | `{ ok = n, failed = n, last_ok = epoch }` | whether a wake ever succeeded here (`EP` N3) |
| `awol.address` | schema 1, every field optional: `{ ever = true, pending = { address, at }, wrote = { address, from, mac, at, how = "adopt" or "follow" or "click" or "reapply", confirmed }, adopted = { address, mac, at, proven }, last_seen = { address, at }, follows = { epoch, … } }` (address-follow §5.1) | what the driver did and what the dealer did with the address, never a desired state; written only on change, read once at start; unknown fields kept (`EC` T5) |

The MAC is also mirrored in the read-only MAC Address row, which the project
file keeps: a restore that loses the store reads it back from there (how
`"project"`, `EC` L15). **Amended 2026-12-03 (V46):** the Projector Address row
carries `ever` and `pending` the same way (§3.5, AF28). Nothing is persisted
for the delays, readiness, the hold, the timing row or audio; `awol.seen` is
unchanged and still follows the observed state.

### 3.12 The audio frames (V51 to V53)

Declared in `driver.xml` before the first device exists (a capability change
costs a controller reboot afterwards). The build carries the **fallback frame**
until the gate passes; both frames are built and tested, and `AUDIO_FRAME`
(§6.4) mirrors the XML's `has_audio`, a check the ledger spec makes.

| | Fallback frame (the build default) | Audio frame (only if the gate passes) |
| --- | --- | --- |
| `has_audio` | False | True |
| `has_up_down_volume_control` | False | True |
| `has_toggle_mute_control` | False | True |
| `has_discrete_mute_control` | False | True (False if K19 picks toggle only) |
| `has_discrete_volume_control` | False | False (no level exists) |
| `throttled_vol_ms_rate` | not declared | the value H30 measures, never below 200, else not declared |
| `audio_provider_count`, `audio_consumer_count` | 2, 4 | 2, 4 |
| connections of §3.3, room 7000's three classes | as §3.3 | as §3.3 |
| `AUDIO_FRAME` | false | true |
| proxy volume and mute commands | refused with a trace (§4.16) | routed to `volume.lua` and `avmt.lua` |
| the `volume` reason | kept | goes (the level refusal "steps only" and `blank_unknown` come) |

**The gate** (V51): H30, H31, K19 (a receiver room, a soundbar or Speaker Point
room, an amplifier room, the fallback probe beside it) and K13 on both frames.
**Pass:** the audio frame above. **Fail:** the fallback frame ships and D3 stays
whole. If K19 shows the house's receiver room affected, or more than one dealer
click, the build falls back automatically (the review's own rule) and no owner
question is needed unless that happens. The audio frame costs nothing before the
first install and a reboot after it.

**Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** in 2.0 from beta 5 the row `audio_provider_count`,
`audio_consumer_count` reads 2, 1 in both frames, and the connections are §3.3's without 3000 to 3002.

### 3.13 Messages between devices (V49)

Seven commands, routed by `dispatch.commands` and **not declared in
`driver.xml`**: `AWOL_HUB_ASK`, `AWOL_HUB`, `AWOL_SUB`, `AWOL_DGRAM`,
`AWOL_WHO`, `AWOL_IAM`, `AWOL_BYE` (address-follow §8.3). Dormant while
`SHARE_UDP` is false; registered at load (wave 2: the handler calls
`hub:command` when the device's hub object exists and `hub.hold` otherwise, so
a message that comes before this device's late init is held and handled first
when `hub:start()` runs, which is the safer reading of "held until late init
is done"); whether `ExecuteCommand` receives a command whose name the XML does
not declare is AFK1's question.

### 3.14 New reason keys, the pending markers, and what is unchanged

**New reason keys** (`texts.REASONS`, §4.15): `input_reverted`, `blank_unknown`,
`nothing_to_use`, `offer_stale`, `other_mac`, `claimed`, `address_switched_off`,
`build_not_measured`, `write_refused`, and the audio level refusal ("steps
only"). The `volume` reason ("the receiver or soundbar controls volume") goes
only when the audio frame ships. Power's `why.reason` values `report_released`
and `report_cancelled` are internal to `on_state`, not texts.

**Pending markers.** `driver.xml` carries a `PENDING` comment for PTK1, PTK2,
K17, K19, K20 and K3, and the Q11 marker is removed; the manual's Sequencing
paragraph carries `PENDING PTK1, PTK2`; the ledger spec pairs `AUDIO_FRAME`
with `has_audio`. The pull request that settles the checks removes them.

**Unchanged:** the file name, `<name>`, `<model>`, `<minimum_os_version>` 3.3.0,
`jit="1"`, `lua_gen`, `IP`, `DriverWorks`, `Audio/Video`, the four video inputs
1000 to 1003 and the input table, the ten events, the five variables, the four
conditionals and the two programming commands.

---

## 4. Architecture

### 4.1 Layout and conventions

```
src/common/tcp_tx.lua                 one TCP exchange, or a kept link, over C4:CreateTCPClient (new)
src/common/md5.lua                    MD5 in pure Lua, arithmetic only (new)
src/awol_ltv3500/driver.lua         entry points and wiring (coordinator)
src/awol_ltv3500/driver.xml         §3 (coordinator)
src/awol_ltv3500/projector/
  config.lua      constants, switches, routes (§6.4; coordinator)
  pjlink.lua      PJLink codec (pure)
  k01.lua         the 4660 codec and its frame table (pure)
  transport.lua   PJLink exchanges, the 4660 link
  health.lua      per-server health: the table and its outcome rules (seam cut from transport, V61; 2026-12-03)
  queue.lua       one command in flight, priorities, coalescing, query retry
  queue_route.lua routing, the fallback and AC3's exception (seam cut from queue, V61; 2026-12-03)
  power.lua       the power state machine: state, intents, entry points
  power_seq.lua   power's wake, off and polling (methods installed on power's object)
  power_evidence.lua  power's evidence: note and the contact_* helpers (seam cut from power_seq, V61; 2026-12-03)
  power_hold.lua  the report hold of the proxy ON (PT2 to PT4; new 2026-12-03, §4.21)
  power_confirm.lua  the OK that confirms the projector's power-off dialog (settling contract, V68; 2026-12-03, §4.8)
  readiness.lua   the ready rule and the stage recorder (new 2026-12-03, §4.20)
  delays.lua      the two delay properties as milliseconds (pure; new 2026-12-03, §4.20)
  wol.lua         Wake-on-LAN bursts
  inputs.lua      the input table and the input sequence, with the two profiles of V42
  inputs_seq.lua  the sequence itself, if inputs.lua passes 500 lines (new 2026-12-03)
  keys.lua        navigation keys, held keys
  picture.lua     laser blank
  avmt.lua        the one AVMT sequencer for mute and blank (new 2026-12-03, dormant until the audio gate, §4.25)
  volume.lua      volume steps, ramps and mute (new 2026-12-03, dormant until the audio gate, §4.25)
  identity.lua    the MAC, the identity check, the hold, history
  identity_clicks.lua  identity's searches and clicks, if identity.lua passes 500 lines (new 2026-12-03)
  listener.lua    UDP 4352: datagrams, the search, candidates, the hub's receiving side
  address.lua     the address record, the dealer's edits, the reconcile, the gates, the caps, the offer (new 2026-12-03, §4.22)
  address_follow.lua  the candidate pipeline: reads, write_binding, confirmation, undo (new 2026-12-03, §4.22)
  finder.lua      searches, the heard list, the classes, the decision (new 2026-12-03, §4.23)
  hub.lua         the UDP 4352 hub and the messages between devices (new 2026-12-03, dormant: SHARE_UDP, §4.24)
  store.lua       persistence with the schema version
  texts.lua       every Composer text (pure): FIELDS and the rendering
  texts_records.lua  the Last Action builders (seam cut from texts, V61; 2026-12-03)
  texts_reasons.lua  the phrase of every reason key (texts' data)
  texts_timing.lua, texts_address.lua, texts_audio.lua  the new texts (pure; new 2026-12-03)
  surface.lua     properties, variables, events, conditionals
  rows.lua        the Status, Attention, Control Ports and start-record computation (seam cut from driver.lua by the coordinator, V61; the address states, items and ports are P11's, V62)
  proxy.lua       the proxy's commands and notifications
  actions.lua     Composer actions and programming commands
  actions_address.lua  Find Projector, Use This Address and the ACKN code (seam cut from actions, V61; 2026-12-03)
tools/make_icons.py                   the icon PNGs, standard library only (V57, §4.26; 2026-12-03)
```

Rules for every module:

- Lua 5.1, tabs, `.luacheckrc` clean, no globals, `local M = {} … return M`,
  `require("projector.<name>")` or `require("common.<name>")`, nothing outside
  the package, no LuaSocket (API `3_whats_new/_7-WhatsNewin400.md`), no Snap
  One code. Each function stays far under Lua 5.1's 180 locals and 50
  upvalues (`tools/lua_limits.py`); each module aims under 500 lines.
  Four files stand above it for v1, each with its next seam named:
  `transport.lua` (664: the health table and its outcome rules move to
  `projector/health.lua`), `queue.lua` (634: routing, the fallback and AC3's
  exception move to `projector/queue_route.lua`), `texts.lua` (615, with
  `texts_reasons.lua` already split out: the Last Action builders move to
  `projector/texts_records.lua`), `driver.lua` (820: the Status, Attention,
  Control Ports and start-record computation moves to `projector/rows.lua`).
- **Amended 2026-12-03 (V61):** each file has exactly one writer across all
  contracts, and each writer cuts its own seam as step 0, a pure move with its
  existing spec unchanged and green, before adding features: `transport` to
  `health.lua` and `queue` to `queue_route.lua` (the transport and queue agent),
  `power_seq` to `power_evidence.lua` (the power agent), `actions` to
  `actions_address.lua` (the actions agent), `texts` to `texts_records.lua` (the
  texts agent), `driver.lua` to `rows.lua` (the coordinator, wave 0's pure move; then
  P11's, V62). There is no global "piece 0" barrier. New logic goes in new files; `power.lua` (501 lines)
  and `power_seq.lua` (487) take only the few edited lines named in §4.8.
- **Pure modules** (`pjlink`, `k01`, `texts`, `texts_reasons`, `texts_records`,
  `texts_timing`, `texts_address`, `texts_audio`, `config`, `delays`,
  `common/md5`, and `readiness.decide`) call no C4 function and keep no state
  between calls (`readiness.stages()` is a small recorder object).
- **Stateful modules** are `M.new(ctx)` objects. Every DriverWorks call they
  need comes through `ctx`, so specs inject fakes. Shared `ctx` fields:

  | Field | What the driver passes |
  | --- | --- |
  | `now()` | milliseconds, `C4:GetTime()` (API `34_timer/_2-GetTime.md`) |
  | `epoch()` | `os.time()`: the driver's only call of it; every module takes seconds from `ctx.epoch`, so specs fake the clock (the fake runtime does not fake `os.time` or `os.date`) |
  | `timer(ms, fn)` | `C4:SetTimer(ms, fn)` (API `34_timer/_1-SetTimer.md`, `ms` ≥ 1), returning a handle with `:cancel()` |
  | `log` | `common/log.lua` |
  | `config` | `projector/config.lua` |

- Every object has `:stop()`: it cancels its timers and sets `stopped`, and
  every timer or socket callback of the object returns at once when
  `stopped` is set. Calls into another object's callbacks run under `pcall`,
  with the error logged.
- No module reads another's fields; it calls the methods given here.
- Logs: the address is logged; a MAC only as its last two octets
  (`…:53:01`); the PJLink password and any digest never (`EP` rule 7).

**The exchange result** every transport call returns, and every module that
reads evidence takes:

```lua
result = {
  server   = "pjlink" | "k01",
  op       = "input_read",         -- the route key of §4.5
  outcome  = "replied" | "connected" | "refused" | "unreachable" | "connect_timeout"
           | "busy" | "greeting_closed" | "not_pjlink" | "auth_required" | "auth_rejected"
           | "no_reply" | "reply_timeout" | "reply_closed" | "overflow" | "error" | "cancelled"
           | "resting" | "unusable",     -- §5.1, §5.3
  written  = true | false,         -- the command's bytes were handed to Write
  reply    = <pjlink.reply()> | <k01.reply()> | nil,
  at       = ms, t = { connect = ms, greeting = ms, reply = ms },
  code     = n | nil, msg = text | nil,
}
transport.evidence(result) -> "answer" | "up" | "refused" | "silent" | "none"
```

`answer`: a reply line was read (any value, `ERR3` included; `k01y` or
`k01n`). `up`: TCP was accepted, so a server listens, but no answer came
(`busy`, `greeting_closed`, `auth_required`, `auth_rejected`, `no_reply`,
`reply_timeout`, `reply_closed`, a 4660 connect `connected`). `refused`: the
address refused. `silent`: `connect_timeout` or `unreachable`. `none`: not
attempted (`resting`, `unusable`, `cancelled`).

### 4.2 `common/tcp_tx.lua`

TCP over `C4:CreateTCPClient()` (API `14_lua_tcp_client/`: `_1-Overview.md`,
`_2-Close.md`, `_3-Connect.md`, `_6-OnConnect.md`, `_7-OnDisconnect.md`,
`_8-OnError.md`, `_9-OnRead.md`, `_11-Option.md`, `_13-ReadUntil.md`; `Write`
from the example in `_1-Overview.md`, which has no page of its own). Generic:
it knows no projector. Two shapes: a one-shot **exchange** (PJLink) and a
kept **link** (4660).

```lua
local tcp_tx = require("common.tcp_tx")
local tx = tcp_tx.new({ client = fn() -> C4:CreateTCPClient(), timer = fn(ms, fn) -> handle,
                        now = fn() -> ms, log = common.log, config = projector.config })
local run = tx:exchange({
  host = "10.0.2.160", port = 4352, connect_ms = 3000, nodelay = true,
  greeting = nil | { ms = 3000, max = 64, on_line = fn(line) -> bytes | nil, reason },
  write = nil | bytes,                  -- written in OnConnect when there is no greeting
  reply = nil | { ms = 5000, max = 256 },
}, done)                                -- done(result) once, from a 1 ms timer
run:cancel(reason)
local link = tx:open({ host, port = 4660, connect_ms, nodelay = true }, on_open, on_closed)
link:send(bytes, { ms = 3000, max = 128 }, done)
link:is_open() -> bool    link:close(why)
tx:stop()                 -- this instance's runs and links end; nothing more is reported
tcp_tx.invalidate()       -- OnDriverDestroyed: every run and link of the Lua state ends
result = { outcome, written, line, greeting, at, t = { connect, greeting, reply }, code, msg }
```

| Step | Outcomes |
| --- | --- |
| connect | `connected` (a link, or a run with nothing to write); `refused` (`OnError` code 111 before `OnConnect`, HOUSE, the only code relied on); `unreachable` (any other code before `OnConnect`); `connect_timeout`; `error` (`Connect` returned nil) |
| greeting | `greeting_timeout` (its deadline; the transport calls it `busy`); `greeting_closed` (closed before a line); `overflow` |
| after the write | `replied`; `no_reply` (closed with nothing); `reply_closed` (closed after part of a line); `reply_timeout`; `overflow`; `error` (`OnError` after `OnConnect`) |
| a link's send | `replied`; `reply_timeout` (the link then closes); `reply_closed` (the peer closed: the link ends `disconnected`); `error` when bytes arrive while no send waits (the link ends `unexpected_data`); `overflow` |
| any | `cancelled` |

- `line` and `greeting` hold the raw bytes with their terminators; the
  codecs strip and parse. `t` holds each step's time, or the time it had
  taken when the connection ended in it.
- `written` is true as soon as the bytes are handed to `Write`.
- `on_open(result)` and `on_closed(why)` fire once each. A link is single-use:
  once closed, a new one is opened.
- A line ends at the first CR or LF (a `ReadUntil` function); lines empty
  after stripping CR, LF, NUL and spaces are skipped (so `RCNC`'s second CR is
  harmless).
- `on_line` runs synchronously inside `OnRead` and its bytes are written in
  the same callback: no PJLink connection ever waits on the driver.
- `nodelay` sets `client:Option("nodelay", true)` before `Connect`.
- Every step has its deadline; a deadline closes the client (`Close(false)`)
  and its late `OnError` is ignored; generation numbers keep every callback
  of a closed connection, and every timer of a finished step, from acting.
- `done` runs from a 1 ms timer, never inside a socket callback. Whether a
  `Close` made inside `OnRead` takes effect at once is K14's question;
  `CLOSE_FROM_TIMER` (default false) moves it to that timer.
- `new()` makes no C4 call; the driver starts no exchange or link before
  `OnDriverLateInit` (`_1-Overview.md`). Persists nothing. **Never**: connects
  twice in one connection; writes after a deadline; logs a byte written or
  read (a line may carry a digest).

**MD5** (V22): `common/md5.lua` gives `md5.hex(text)` (32 lower-case hex
characters) and `md5.digest(text)` (16 bytes), arithmetic only. The driver
passes the transport `C4:Hash("MD5", text, { return_encoding = "HEX" })`,
lower-cased, when `C4:GetSupportedDigests()` lists MD5, else `md5.hex`.

### 4.3 `projector/pjlink.lua` (pure)

```lua
pjlink.LINES            -- the only lines the driver can build (§5.2), by name
pjlink.line(name, param) -> "%1INPT 31\r" | nil, "not allowed"
pjlink.greeting(raw) -> { auth = false } | { auth = true, seed = "498e4a67" } | { erra = true } | nil, why
pjlink.auth_prefix(seed, password, md5hex) -> 32 lower-case hex           -- md5hex(seed .. password)
pjlink.reply(raw, cmd) -> { class = "1" | "2", cmd = "INPT", value = "31" | "OK" | ..., err = nil | "ERR1".."ERR4" }
                        | { erra = true } | nil, why
pjlink.datagram(raw) -> list of { cmd = "LKUP" | "POWR" | "INPT" | "ACKN", value = text, mac = mac | nil }
pjlink.mac(text) -> "00:00:5e:00:53:01" (lower case, colons) | nil
pjlink.input(value) -> "31".."34" | "other" (value "0") | "android" (err "ERR3") | nil
```

Parsing follows `08` R2: CR, LF and CR LF end a line; leading NULs and
spaces stripped; text before the first `%` ignored; command letters compared
exactly (upper case); the reply class taken as it comes (it is fixed per
command and not always the request's, §5.2); `PJLINK 0 ` with its stray
space; a datagram may have no terminator; a MAC is accepted in either case
and normalised to lower case. A reply for another command is
`nil, "other command"`. `line()` refuses everything V23 lists.

**Amended 2026-12-03 (V52):** `line()` also builds `%1AVMT 21` and
`%1AVMT 20`, the discrete mute and unmute (V23 amended: `31`, `30` and `SVOL`
are still never built, `31` and `30` because they blank the picture too);
`pjlink_spec.lua` pins the closed set of AVMT lines and its count. The lines
are built whatever `AUDIO_FRAME` says; nothing sends them until the audio
modules are wired and the frame is true.

### 4.4 `projector/k01.lua` (pure)

```lua
k01.ROWS                  -- §5.3's table: id -> { frame, kind }
k01.frame(id) -> bytes | nil, "never send"
k01.reply(raw) -> { ack = true } | { nak = true } | nil, why     -- "k01y" / "k01n", CR (08 R1.2)
```

v1's rows only (§5.3): `power_off`, the four inputs and eight keys. There are
no query rows: 4660 has no reachable query in build 20250506 (`08` R1.1).

**Amended 2026-12-03 (V52):** `k01.ROWS` gains `vol_up` (`k01sP201`),
`vol_down` (`k01sP200`) and `mute_key` (`k01sU009`, kind `toggle`), with their
shapes in the shape rule; the `P` stub family with a value, and every other
volume frame, stay in the never-send list (§5.3, V23). Built dormant.

### 4.5 `projector/config.lua` (the coordinator's)

Every constant, switch and the route table of §6.4, one place, so a check's
result is a one-file change. Agents read it and never edit it; a needed
change goes to the coordinator. Routes, by op (first usable server first):

| Op | Default route | Kind |
| --- | --- | --- |
| `power_off` | `k01` (`POWER_OFF_PATH` = `standby`) | toggle |
| `power_off_full` | `pjlink` (`POWER_OFF_PATH` = `shutdown`) | one-way |
| `input_set` | `pjlink`, `k01` | absolute |
| `input_read` | `pjlink` | query |
| `blank_set`, `blank_read` | `pjlink` | absolute / query |
| `key` | `pjlink`, `k01` (not Home) | key |
| `identity_read` | `pjlink` (`NAME`, `INF2`, `SVER`, `CLSS`) | query |
| `probe` | `k01` (a connect: opens the kept link) | probe |
| `mute_set` | `pjlink` (`%1AVMT 21`, `%1AVMT 20`) | absolute (audio frame only, V52) |
| `mute_read` | `pjlink` | query (audio frame only) |
| `mute_key` | `k01` (`k01sU009`) | toggle (audio frame only) |
| `vol_step` | `k01` (`k01sP201`, `k01sP200`), never PJLink: `SVOL` never replies | key (audio frame only) |

**Amended 2026-12-03 (V46, V61):** `config.lua` also holds every constant of
§6.4's new rows, each at its default. It stays immutable: a runtime "off" of
`ADDRESS_ADOPT`, `ADDRESS_FOLLOW` or `SHARE_UDP` is module state, never a write
to the table.

### 4.6 `projector/transport.lua`

One exchange per call on PJLink; one frame per call on the kept 4660 link;
owns each server's health (§6.2).

```lua
local tr = transport.new(ctx)
-- ctx: now, timer, log, config, tx (a common.tcp_tx), address = fn() -> host | nil,
--      password = fn() -> text, md5 = fn(text) -> hex, on_health = fn(server, health, why)
tr:pjlink(line, opts, done)    -- opts = { reply_ms, op }; done(result) once
tr:k01(id, opts, done)         -- opts = { reply_ms, op }; opens the link if needed, sends one frame
tr:probe(done)                 -- opens the 4660 link if it is not open
tr:k01_close(why)              -- the projector went off, the address changed, or stop
tr:health(server) -> { state, since, rest_until, detail, reason, last }
tr:usable(server, op) -> true | false, why, reason
tr:password_changed()   tr:stop()
transport.evidence(result) -> "answer" | "up" | "refused" | "silent" | "none"
transport.REASONS        -- this module's part of queue.REASONS (§4.7)
```

- PJLink: §5.1's steps; tcp_tx's `greeting_timeout` becomes `busy`; its
  `no_reply` (a close after the line with nothing) stays `no_reply`, the
  firmware's answer to a line it does not know.
- 4660: §5.3; a reply deadline is `no_reply` and the link closes itself.
- **A probe on an open link** answers `connected` with `kept = true` at
  once, without a connect. So a caller that must see whether the projector
  still accepts (power, after a written off) calls `k01_close` first.
- **PJLink occupied**: while one of the driver's own PJLink exchanges has
  waited more than `GREETING_SLOW_MS` for its greeting (an idle projector
  greets at once), `usable("pjlink", op)` is false with `pjlink_slow`; the
  exchange in flight runs on to its own deadline. So a command with a second
  route goes to 4660 at once instead of queuing behind, or trying, a held
  thread (AC3).
- A call while one of that server's own exchanges is in flight ends
  `unusable` (reason `in_flight`) with no socket; no address: `unusable`
  (`address_unset`); a resting or unusable server: `resting` or `unusable`
  with the health's reason. A watchdog ends a call tcp_tx never answers,
  with `written = true` when the bytes had been handed over.
- Every result that is not `replied` or `connected` carries `reason`, a key
  of the closed list (§4.7); `usable`'s third value and `health.reason` are
  keys of the same list.
- Evidence (§4.1): `replied` is an answer; `busy`, `greeting_closed`,
  `auth_required`, `auth_rejected`, `not_pjlink`, `no_reply`,
  `reply_timeout`, `reply_closed`, `overflow` and `connected` are up (a
  server listened); `error` is up when it came after a connect, else none;
  `refused` is refused; `connect_timeout` and `unreachable` are silent;
  `resting`, `unusable` and `cancelled` are none.
- How each outcome moves health is §6.2's table; the outcomes it names leave
  health as it is.
- Lines are logged without the authentication prefix; the password and the
  digest never.
- **Never**: retries (the queue's job); opens 4352 without a line; opens a
  second connection to a server while one of its own is open; sends while
  `address()` is nil.

**Amended 2026-12-03 (V49, V52, V61; address-follow §12.3, av-compliance
§5.5).** The health table and its outcome rules move to `projector/health.lua`
first (a pure move, `transport_spec.lua` unchanged). Then:

- `tr:pjlink_at(host, line, opts, done)`: one exchange at a host that is not the
  bound address. It **never authenticates** (a `PJLINK 1` greeting ends it
  `auth_required` with nothing of the caller's written; since 2026-12-05, #55,
  the connection carries only the harmless `%1CLSS ?`, no digest, which a
  password-protected host answers `PJLINK ERRA` before it closes), never
  touches `health`, never uses the
  bound address's in-flight slot; at most one exchange per host at a time, and
  §6.2's busy rest rules per host (a small table cleared after `VERIFY_MS`);
  the same deadlines and evidence mapping as `tr:pjlink`.
- `ctx.verified = fn() -> bool`: a `PJLINK 1` greeting at the bound address is
  answered with a digest only when it returns true; otherwise the exchange ends
  `unverified`, nothing of the caller's written (only the harmless `%1CLSS ?`,
  no digest, #55), no health note (AF21).
- `_deliver` adds `host = req.host` to the result it hands on.
- A **separate counter** for the `no_reply` of the new 4660 frames (volume steps
  and the mute key): it never feeds `K01_MUTE_LIMIT` while
  `K01_AUDIO_COUNTS_TOWARD_MUTE` is false (ARA4).

### 4.7 `projector/queue.lua`

```lua
local q = queue.new(ctx)   -- ctx: now, timer, log, config, transport, identity,
                           --      on_result = fn(job, result), on_unsupported = fn(op, server, map)
local id, why, reason = q:submit(job)   -- nil, why, reason when refused at once: done is then never called
job = { op, kind = "query" | "absolute" | "key" | "toggle" | "one_way" | "probe",
        prio = "user" | "seq" | "poll", key, pjlink = line, k01 = id, name,   -- name: a label for logs
        changes_state, reply_ms, deadline = ms (ctx.now's clock), done = fn(result, info) }
-- info = { attempts, server, why, reason }
q:cancel(key_or_id, why) -> n   -- queued jobs end "cancelled"; an exchange in flight finishes, its done says cancelled
q:clear(why)   q:idle() -> bool   q:stop()
q:unsupported() -> { ["op:server"] = true }   q:set_unsupported(map)   q:forget_unsupported(why)
queue.REASONS            -- the closed list below
```

- **One exchange in flight per server, and normally one across both**
  (`EP` T12); never two of the driver's own connections to 4352. Jobs start
  from a 1 ms timer, never inside `submit`. Order: `user`, then `seq`, then
  `poll`; first in, first out within one. **The one exception** (AC3): while
  the driver's own PJLink exchange waits past `GREETING_SLOW_MS` for its
  greeting (`usable` says `pjlink_slow`), the first queued `user` job that has
  a 4660 frame and a 4660 route (an input, a key but Home) starts on 4660 at
  once, beside it; it never tries PJLink and ends accepted (an input: not
  confirmed). PJLink-only jobs and `seq` or `poll` jobs wait as before and
  end `pjlink_held` when the exchange in flight ends `busy`.
- **Coalescing**: a job with a `key` replaces the queued, not yet started job
  of that key, whose `done` gets `superseded`. A **query** whose key is queued
  or in flight joins it: one exchange, and each request gets its result.
- **Keys**: a `key` job while another key job is queued or in flight is
  refused at submit (`key_in_flight`).
- **Routing**: the first server of `config.ROUTES[op]` for which the job has
  something to send and `transport:usable()` allows; none: `unusable`
  (`no_route`, or the health's reason).
- **Fallback**: only after an attempt that wrote nothing, only to the next
  server of the route, never twice on one server.
- **Retry**: only a `query`, once, after its write, on a new connection.
- **Deadline**: a job not started by `deadline` ends `expired`.
- **Identity**: a `changes_state` job while `identity:held()` ends `refused`
  (`identity_held`).
- **Unsupported** (`EP` S6, T7): `no_reply` for one op on one server twice in
  a row, with an answer from that server in between, marks the pair; routing
  skips it; `on_unsupported(op, server, map)` lets the driver persist the map
  in `awol.unsupported`; `set_unsupported` restores it at start and
  `forget_unsupported` clears it when `sver` changes.
- A watchdog ends an attempt the transport never answers, as written.
- **Every attempt's result** goes to `on_result(job, result)` as it arrives
  (the fallback's first attempt included, for its evidence); the final one
  then goes to `done(result, info)`. An ending without an exchange goes to
  both, from a 1 ms timer. After `stop()` nothing is reported or sent.

**The closed list of reasons.** Every `why` text has a stable key beside it:
`info.reason`, `result.reason`, `submit`'s third value, `usable`'s third
value, `health.reason`. Dealer-facing texts are chosen by key (`texts.lua`
has a phrase for each); the `why` texts are only logged. `queue.REASONS`:

| Group | Keys |
| --- | --- |
| PJLink | `pjlink_held` (busy, or resting after busy), `pjlink_slow` (the driver's own exchange waits past `GREETING_SLOW_MS` for its greeting; a fault like `pjlink_held`; phrase "PJLink held by another system (no greeting yet)"), `pjlink_off` (refuses while 4660 answers), `pjlink_password_required`, `pjlink_password_rejected`, `not_pjlink` |
| 4660 | `k01_mute` |
| the network | `refused`, `unreachable` (connect timeout, no route), `closed` (closed before the greeting), `no_reply` (written, no answer: a deadline or a close), `bad_reply` (an overflow or a line no codec reads), `error`, `no_result` (the layer below never answered) |
| the driver | `address_unset`, `in_flight`, `never_send`, `cancelled`, `stopped` |
| the queue | `identity_held`, `unsupported`, `superseded`, `expired`, `no_route`, `bad_job`, `key_in_flight` |
| health only | `not_contacted` (unknown: start, address or password change), `answered` (ok) |

The outcome records' own reasons (§4.8, §4.10–§4.12, §4.17) are further keys
of `texts.REASONS`; a reason a record takes from an exchange is one of the
list above.

**Amended 2026-12-03 (V49, V52, V61).** Routing, the fallback and AC3's
exception move to `projector/queue_route.lua` first (a pure move,
`queue_spec.lua` unchanged). Then:

- `q:quiet() -> bool`: no exchange of the driver's own in flight to the bound
  address.
- `ctx.settling`: a state-changing job that is submitted, or reaches the front,
  while it returns true is **parked** under its own deadline (`SETTLE_MAX_MS`) and
  released when it turns false or when that deadline ends, then follows the
  normal path (a held identity still refuses). A parked job is never refused and
  never ends `identity_held` for the wait.
- `ctx.proven` is called when a state-changing exchange is written.
- The new routes of §4.5 are served generically; mute and volume jobs are
  state-changing (refused off or starting, held on an identity mismatch).

### 4.8 `projector/power.lua` and `projector/power_seq.lua`

The state machine of §6.1. `power.lua` holds the state, the intents and the
entry points; `power_seq.lua` installs the wake, the off, the evidence and
the polling on the same object (nothing calls it from outside). It sends
nothing except inside its own sequences, which only Control4 commands start.

```lua
local pw = power.new(ctx)
-- ctx: now, epoch, timer, log, config, queue, transport, wol, identity, inputs, picture, store,
--      address = fn() -> host | nil, on_state = fn(new, old, why), on_outcome = fn(record)
pw:request_on({ input = binding | nil, from = "proxy" | "programming" | "resume" })
pw:request_off({ from = "proxy" | "programming" })
pw:note(result)    pw:hint(kind)    pw:start(dit)    pw:stop()
pw:state() -> { observed, desired, since, intent = { kind, input, deadline, started } | nil, outside,
                word, since_epoch, will_wake, wake_failed_at, off_path }
pw:ready() -> bool -- observed == "ON"
power.REASONS      -- the record reasons below
```

**`on_state(new, old, why)`**: `new` and `old` are §6.1's internal names
(`power.WORDS` gives the Composer words); `why = { reason, proxy, events,
outside, start, dit }`. `why.proxy` is `"ON"` or `"OFF"` when §6.5 says to
tell the proxy now, never the same twice in a row within one runtime start
(the first after `pw:start` always goes). `why.events` lists the power events
of §3.7 due at this change (1, 2, 3, 4); at the first settled state after a
start or an address change they follow `awol.seen` (`EC` L12, L14). A call
with `new == old` only refreshes Status (`why.reason` `"will_wake"` or
`"off"`).

**`on_outcome(record)`**: one record per Control4 command (`cmd` `"on"` or
`"off"`, §4.15), with `record.event` = 5 or 6 when Power On Failed or Power
Off Failed fires; records with `from = "outside"` for changes made outside
Control4 (`outside`, `found_on`, `found_off`). A command folded into a
running one of the same kind shares its record. Reasons:

| Cmd | Result | Reasons |
| --- | --- | --- |
| on | landed | `ready` (woken), `already_on` |
| on | accepted | `input_not_confirmed` |
| on | failed (event 5) | `no_answer`, `input_failed`, `turned_off_again`, `not_answering`, `window`, `wake_not_sent` |
| on | refused | `no_mac`, `no_address`, `identity_held` (faults: event 5); `startup_guard`, `unknown_input`, `projector_off`, `dropped_at_start`, `expired` (rules: no event) |
| on | superseded | `superseded_by_off` |
| off | landed | `silence`, `already_off`, `stayed_off` |
| off | failed (event 6) | `still_answering`, `refusing`, `path_unusable`, `no_fresh_answer`, `never_ready`, `not_sent`, `not_answering` |
| off | refused (event 6) | `identity_held`, `no_address` |
| off | superseded | `superseded_by_on` |

What the code does, as §6.1 records: a fresh answer is a **reply line** within
`FRESH_READ_MS`; a 4660 connect is not one, so with PJLink held or switched
off a standby off ends failed `no_fresh_answer` after two reads (the
coordinator's decision), and the path is never switched. An `OFF` received
while waking stops the burst and gets its one record later: when the late
boot is put back off, or at `LATE_ADOPT_MS` (`stayed_off`). A late boot after
a failed wake applies the asked input with no second record. At start a
PJLink answer goes straight to ON with no settle wait. BOOTING with 4660 up
and PJLink never answering becomes ON when `BOOT_WINDOW_MS` ends
(`ready_4660`). A written off whose ports then refuse while `STANDBY_LOOKS` is
`silent` ends failed `refusing`, observed UNREACHABLE. An off that wrote
nothing is retried once. A resumed `ON` keeps its window from receipt and lands
`ready`; `no_fresh_answer`'s detail names `cause` (why the reads failed) and
`path`. The identity strings are read once per session (from
start-up, an address change or a silence to the next), at the first PJLink
answer, so a factory reset is caught when PJLink answers again.

- **Persists** `awol.intent` (on receipt; deleted when the intent ends),
  `awol.seen` (on each change of the observed power), `awol.wake_seen`.
- **Never**: sends Wake-on-LAN, an off or an input outside a sequence a
  Control4 command started; sends anything at start-up but reads; sends the
  4660 standby without a reply line in the last `FRESH_READ_MS`, or twice for
  one request; repeats an off whose bytes were written; acts on a datagram
  other than by reading; fights a change made outside Control4.

**Amended 2026-12-03 (V33, V38 to V43, V47; power-timing §10.3 and §10.4,
address-follow §12.3).** First, as step 0: `note`, the `contact_*` helpers and
the other evidence helpers move from `power_seq.lua` to `power_evidence.lua` (a
pure move, `power_spec.lua` unchanged and green). All new hold logic is in
`power_hold.lua` (§4.21) and the pure rule in `readiness.lua` (§4.20);
`power.lua` and `power_seq.lua` take only these lines:

- `power.lua`: `TIMERS` gains `"report"` (so `stop()` disarms it); `new_intent`
  reads `ctx.delays` once (`it.report_ms`, `it.input_ms`) and an `on` intent's
  span becomes `WAKE_WINDOW_MS + BOOT_WINDOW_MS + report_ms + INPUT_AFTER_READY_MS
  + input_ms + INPUT_WINDOW_ON_MS + INPUT_HOLD_MS` (at most about 483 s since V68's windows of 120 s, 604 s before, under
  `store.MAX_INTENT_S`); `set_state` decides the hold **before** it computes
  `tell`: on entering BOOTING it asks `hold_wanted` and arms; `tell == "ON"` is
  skipped while `self.hold` exists; on leaving BOOTING and ON it calls
  `hold_cancel`; `request_off` calls `hold_cancel("off")` at receipt; `state()`
  and `takes_input()` as §4.21. `on_state` itself is unchanged: the release is
  `on_state(obs, obs, { reason = "report_released", proxy = "ON", events = {} })`
  and a cancel from `request_off` is `{ reason = "report_cancelled", events = {}
  }`.
- `power:hint("address", "follow")` (the address module's call after a
  confirmed follow or an undo) resets identity and the contact record
  (`forget()`) and **keeps** `obs`, the intent and its deadline, `resolve`, the
  wake, the report hold, the stage marks and the Wake-on-LAN time base, and sends
  none of power events 1 to 4 and writes no `awol.seen` (V47, AF27); a dealer
  edit, a clear and a click keep v1's UNKNOWN.
- The calls to the address module, each nil-safe while the module is dormant:
  `address:outage(kind)` at the first silent contact of a possible outage (no
  Control4 `OFF` behind it); `silence_confirmed` and Off's failed fresh read run
  through `address:when_settled(fn)`; `address:wake_started()` and
  `wake_ended()` replace `identity:locate()` at the end of the wake window;
  `power:probe_now()` (the read G11 needs); `address:proven()` when a
  Wake-on-LAN burst starts. The four `identity_held` sites are unchanged
  (`held()` is unchanged).
- `power_seq.lua`: `came_up` marks `up` and resets the recorder (§4.20); `check_ready`
  and `ready_now` call `readiness.decide`; `contact_up` marks `pjlink`; `note()`
  feeds `tv_run` from `input_read` results (a code `31` to `34` extends the run,
  anything else resets it), marks `tvapp` at `TVAPP_CONFIRMS`, and **drops a
  result whose `host` is not the bound address and every result read at the
  bound address while `address:verified()` is false**; `silence_confirmed` and
  `forget()` reset `tv_run` and the recorder wherever they clear `first_up` (a
  stale run would make rule (a) true at the next boot's first read);
  `become_ready` marks `ready` (its `announced`, `evs` and `outside` logic is
  unchanged: events are at ready); `apply_on` defers a **landed** record to the
  release when `self.hold` exists (the intent keeps `landed_wait`; `hold_release`
  ends it), while accepted and failed end at once; `apply_steps` passes the
  power-on profile to `inputs:apply`; no call to `identity:locate`.
- `power.REASONS` gains `input_reverted` (cmd `on`, failed, event 5); the landed
  detail of an `ON` that waited names the delay.
- A hold's timer and the release's refresh read are **not** disarmed by
  `end_intent`: the hold belongs to the boot, not to the intent.

**What cancels what** (power-timing §10.3): `report` (the hold) is armed entering
BOOTING when PT3 holds and cancelled by the release, by the observed state
leaving BOOTING and ON, by a Control4 `OFF` received and by `stop()`; the
release's refresh read by its answer and the same causes (a token guards a late
callback); the pre-set wait, the settle, gap and hold-read timers of the input
sequence by `Inputs:cancel` (an `OFF`, an address change to UNKNOWN, silence, the
`ON`'s deadline), a newer `want` and `stop()`; `settle`, `boot`, `poll` as v1.

**Amended 2026-12-03 (V68): the confirming OK** (`power_confirm.lua`, called from the off sequence of
`power_seq.lua` and nowhere else). Only on the `standby` path (`POWER_OFF_PATH`), with `OFF_CONFIRM_OK`
true, and only after `power_off`'s `k01y`: it arms one timer of `OFF_CONFIRM_READ_MS`. At its end, if the
intent is still that off and no newer command (an `ON`) has arrived, it makes **one fresh `input_read`**
(`%1INPT ?`); an `ERR3` answer queues one `power_off_ok` job (route kind `key`, server `k01`, the existing
`key_enter` frame `k01sU004`), written at most once per request, never repeated, never retried, never on
PJLink; any other answer (an input number, `busy`, no answer, an error) ends the step and sends nothing. (`ERR3` means an Android screen is in front, the dialog or the home screen alike: the read narrows the risk of a blind OK and does not remove it, §6.6.)
The OK is part of the off request: no record of its own, no history entry, nothing counted by AC1 or AC10, no
restart of `OFF_WINDOW_MS`; the timer is disarmed by `stop()`, by a newer command and by the state leaving
SHUTTING_DOWN, by a change or a follow of the address, and by the off ending. The OK's own job carries a deadline of
`FRESH_READ_MS`, like the toggle. The off's record says whether the OK was sent (`ok` true in its detail, or `ok_why`,
V68 rule (e)); a refused, absent or `k01n` acknowledgement means no OK (`no_ack`). Why the read first: the same frame on any other Android
screen would press OK there, so it is sent only while the projector says an Android screen is in front (`ERR3`).

### 4.9 `projector/wol.lua`

```lua
local w = wol.new(ctx)     -- ctx: now, timer, log, config, send = fn(mac, port) (C4:SendWOL)
w:start(mac)               -- WOL_BURST rounds WOL_BURST_GAP_MS apart, then one round every WOL_REPEAT_MS
w:stop(why)  w:running() -> bool  w:count() -> packets sent
```

A round is one `C4:SendWOL(mac, port)` (API `32_serial_network_device/_22-SendWOL.md`)
per port of `WOL_PORTS`. Stops itself at `WAKE_WINDOW_MS` as a safety cap.
**Never**: sends without a MAC; runs two bursts; sends from a timer after
`stop`.

### 4.10 `projector/inputs.lua`

```lua
inputs.TABLE                -- §3.4 rows: { video, audio, name, pj, k01, var }, in back-panel order
inputs.by_binding(id) -> row | nil      -- a video or an audio id (2.0 beta 5: or an alias)
inputs.by_code(code) -> row | "android" | "other" | nil   -- an INPT ? answer
inputs.cause(result, info, generic) -> a key of queue.REASONS, or generic
local s = inputs.new(ctx)   -- ctx: now, timer, log, config, queue, on_input, on_outcome [, epoch]
s:want(binding) -> row | nil, "no input <id> on this projector"
s:apply(from, done)         -- done("landed" | "accepted" | "failed" | "superseded", detail), once
s:note(result)              -- every input_read result: updates the current input
s:current() -> row | "android" | "other" | nil, since (epoch), since_ms
s:wanted() -> row | nil     s:cancel(why)    s:stop()
```

**Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** a row carries `audio` (AV In's 3003, a declared input) or `alias` (an HDMI row's 3000 to 3002, no longer a connection in 2.0), and `by_binding` matches the video id, the audio id or the alias.

The sequence: when the last read already shows the input wanted, it reads
first and switches only if needed (so an input already shown is not re-sent,
`EC` R4); else `input_set`, then after `INPUT_SETTLE_MS` an `input_read`;
equal: landed; `android` or another input: `input_set` again, up to
`INPUT_TRIES` within `INPUT_WINDOW_MS`; then failed `input_not_confirmed`.
When PJLink cannot be read the sequence ends **accepted** with the queue's
reason (`not_read` when it gave none): there is no other read-back (`08`
R1.1).

- `from` `"proxy"` or `"programming"`: an outcome record of its own (cmd
  `"input"`); `"power"` or `"resume"`: the input step of a power-on, no
  record here (power reports the whole `ON`). `want()` with an unknown id
  records nothing: its caller refuses.
- A newer `want()` replaces the older and restarts a running sequence: the
  older command's record and `done` say superseded, or accepted when its set
  was already written; a power-on waiting for the input step follows the new
  sequence. A second `apply()` for the input in progress joins it.
- `cancel(why)` ends a running sequence (its `done` says superseded) and
  writes nothing more.
- Record reasons: `input_not_confirmed` (with `seen`), a key of
  `queue.REASONS` when nothing was written or nothing could be read,
  `not_sent`, `not_read`, `no_reply`, `projector_error` (an `ERRn`),
  `unsupported` (a 4660 `k01n`), `superseded`, `identity_held`.
- **Never** selects an input because a poll saw another one (`EP` R2); never
  builds a code outside §3.4.

**Amended 2026-12-03 (V42; power-timing §7, §10.3).**

```lua
s:apply(from, done)   -- from "power" or "resume": the power-on profile; "proxy" or "programming": V11's
-- profile = { tries, window, gap, hold, pre_set_ms, fresh_first }:
--   V11's  { INPUT_TRIES, INPUT_WINDOW_MS, 0, 0, 0, false }
--   power  { INPUT_TRIES_ON, INPUT_WINDOW_ON_MS, INPUT_RETRY_GAP_MS, INPUT_HOLD_MS,
--            INPUT_AFTER_READY_MS + it.input_ms, true }
-- done detail gains: sets = n, landed_ms, held = true or nil, reverted = "android" or "other" or <name> or nil
```

- The power-on step **begins with one fresh `%1INPT ?`**; a read that already shows
  the wanted input ends it landed (nothing sent, no delay, no hold read).
  Otherwise the first set waits until `pre_set_ms` after the step began, **one
  more `INPT ?`** confirms the set is still needed, and only a disagreeing answer
  is followed by the set. With PJLink unreadable the set goes after the wait and
  the step ends accepted. `pre_set_ms` is counted from the step's start, the
  window from the first set; the wait and the profile live inside `inputs.lua`,
  so the verify path and the set path cannot bypass them.
- Sets are spaced at least `gap` apart and a repeat only follows a read that
  disagreed; **the window governs** (12 sets at a 5 s gap fill 60 s; the cap by
  tries is a safety bound).
- After a landing that followed a set, one more read at `hold` is **observation
  only**: a different input ends the `ON` failed `input_reverted` (V43) and
  nothing is sent again; `reverted` names what was seen.
- (a) `Inputs:want()` with a different row retires the old sequence and begins a
  new one at once; the replacement **inherits the power-on profile and its carried
  power dones**. (b) The job deadline follows the profile. (c) A second `apply`
  for the input in progress joins it and the **longer** profile wins. `cancel` and
  `stop` kill every timer, the pre-set wait and the hold read included.
- Split into `inputs_seq.lua` if `inputs.lua` (398 lines) passes 500.

### 4.11 `projector/keys.lua`

```lua
keys.KEYS     -- up, down, left, right, ok, back, menu, settings, home -> { rcnc = 0..8, k01 = id | nil, name }
keys.PROXY    -- proxy command -> key, e.g. UP, START_UP and STOP_UP -> "up"
keys.proxy(cmd) -> key, "press" | "hold" | "release"   -- nil for a command that is not a key
local k = keys.new(ctx)   -- ctx: now, timer, log, config, queue, ready = fn() -> bool[, reason], on_outcome [, epoch]
k:press(key, from) -> true | nil, reason
k:hold(key[, from]) -> true | nil, reason
k:release(key)    k:busy() -> bool    k:stop()
```

- One key in flight; extra presses refused (`key_in_flight`), never queued,
  never retried. A hold presses once now, then once `KEY_REPEAT_MS` after each
  reply, until released or `KEY_HOLD_MAX_MS` has passed since it began; a
  press with no reply in `KEY_REPLY_MS` "may have been pressed" and ends the
  hold, unrepeated.
- `ready()` returns false with a reason while the projector is not ON:
  `projector_off`, or `projector_starting` while it boots.
- Records (cmd `"key"`, what the key): one per press; one per hold, when it
  ends (`detail.hold`, `detail.presses` accepted, `detail.ended` =
  `released`, `cap`, `another_key` or a failure's reason). accepted (no
  reason); refused `projector_off`, `projector_starting`, `key_in_flight`,
  `unknown_key`, `identity_held`; failed `no_reply`, a key of
  `queue.REASONS` when nothing was written (`pjlink_held`, `no_route`,
  `expired` …; `not_sent` otherwise), `projector_error`, `unsupported` (a
  4660 `k01n`). Home has no 4660 row, so with PJLink unusable it fails with
  PJLink's reason.

### 4.12 `projector/picture.lua`

```lua
local p = picture.new(ctx)   -- ctx: now, timer, log, config, queue, on_outcome, on_blank = fn(blanked, how) [, epoch]
p:blank(state, from)         -- "On" | "Off" | "Toggle"
p:after_power_on(done)       -- done("landed" | "accepted" | "failed" | "unchanged" | "superseded", detail)
p:note(result)               -- every blank_read result
p:state() -> { blanked = bool | nil, how = "set" | "stored" | nil, at = epoch | nil, code = "11" | ... }
p:stop()
```

- Only `%1AVMT 11` and `%1AVMT 10` are built (never 2x or 3x: they share the
  one stored value, `08` R2.2). A set lands when `AVMT ?` returns the value
  set ("the projector stores On"); it is sent again once when the read-back
  disagrees.
- **Toggle** reads first: a stored `11` or `31` (blanked) sets Off, anything
  else (`10`, `30`, a 2x code) sets On, since a 2x code says nothing of the
  laser and the picture is taken as shown; a read that fails ends the Toggle
  failed `not_read`, with nothing set.
- `after_power_on`: `UNBLANK_ON_POWER_ON` off: `unchanged` (`switch_off`);
  a stored value other than `11`: `unchanged`; `11`: one `AVMT 10`, then
  landed, accepted or failed as for a set; it makes no record (power
  reports).
- Records (cmd `"blank"`, what `On`, `Off`, or `Toggle` when it could not
  read): landed (`detail.stored`, `detail.set_at`); accepted (the projector
  said `OK` and no read followed: the queue's reason, or `not_read`); failed
  `stored_other`, `no_reply`, the queue's reason when nothing was written
  (`not_sent` otherwise), `not_read`, `projector_error`; refused `bad_state`,
  `identity_held`; superseded (a later blank before this one's set was
  written; accepted when it was).
- A stored `11` that this driver did not set (a never-used unit, another
  PJLink client) is shown as "stored by the projector" (`how = "stored"`),
  never as blanked by Control4.

**Amended 2026-12-03 (V52; av-compliance §5.5).** After `%1AVMT 21` the
projector answers `21` to `AVMT ?`, which says nothing of the laser, so:
`Picture:note` keeps the last known blank state across a 2x code (the row shows
it as "last known"); `Toggle` works from a known state (a stored `10`, `11`,
`30` or `31`, or the in-memory one) and from an unknown one (a 2x code and no
in-memory state, as after a Director restart: `awol.seen.blank` only seeds
variables) **refuses** with `blank_unknown` ("the laser state is not known:
choose Blank On or Off"); `after_power_on` stays conditional (one `AVMT 10` only
when the stored value reads `11` or `31`; a 2x code writes nothing and is logged;
whether a blank can hide behind a stored 2x is H31's question, and only then the
owner's Q19). Picture and mute share **one AVMT sequence at a time** through
`avmt.lua` (§4.25); they are not coalesced by queue key.

### 4.13 `projector/identity.lua`

```lua
local id = identity.new(ctx)
-- ctx: log, epoch, timer, config, store,
--      arp = fn() -> mac | nil       C4:GetDeviceMAC(6001) (API 32_serial_network_device/_7-GetDeviceMAC.md)
--      override = fn() -> text       the MAC Address Override property
--      search = fn() -> false | other   listener:search(); false when nothing was sent
--      listening = fn() -> bool      listener:status().bound
--      on_change = fn(verdict, info) info as id:info()
--    optional: address = fn() -> host | nil   (the bound address: where a report must come from)
--              project = fn() -> text         (the MAC Address row as the project kept it, EC L15)
id:mac() -> mac | nil, how    id:reset()    id:check(done)    id:report(ip, mac)
id:strings(t) -> "changed" | nil    id:held() -> bool    id:verdict()
id:accept_current() -> info | nil, why    id:use_previous() -> info | nil, why
id:locate() -> bool           -- a wake got no answer (EP A1): one search, if allowed
id:info() -> { mac, how, at, stored, override, arp, reported, verdict, held, checking, wifi,
               moved = ip | nil, family = "ltv" | "other" | nil, model, sver, name, clss, history }
id:stop()
```

Verdicts: **learned** (nothing stored and no override: the ARP MAC at the
dealer's address, `EP` A8); **same** (ARP equals the MAC in use, or ARP
differs and the `ACKN` from the bound address within `IDENTITY_REPORT_MS`
equals it: another interface, `EP` A6; an ARP MAC a report once vouched for is
accepted again without a search); **unverified** (no ARP entry: another
segment, `EP` N3; not a hold); **mismatch** (ARP differs and the report differs
or does not come, or no listener is bound, or no search may be sent).

- `held()` is true from a mismatch until a click (Use This Projector, Use
  Previous Projector) or a later check that finds the MAC in use again;
  **while a doubt waits for the report**; and **while the identity strings
  show another AWOL line** (`CLSS ?` other than `CLASS2`, or a firmware not
  starting `V1.`: `family = "other"`, `EP` A4). A missing ARP entry, a
  silence, time or a reset never releases a hold. Reads are never held.
- Searches: at most one per `SRCH_MIN_GAP_MS` from this module; Find
  Projector's searches are the listener's and do not count.
- A report of the stored MAC from another address only sets `info.moved`
  (Attention, §10.3); the address never moves (V17).
- **Persists** `awol.identity`. **Never** overwrites the stored MAC except on
  first learning or a click; never learns from a report or another address;
  logs a MAC only as its last two octets.

**Amended 2026-12-03 (V46, V47; address-follow §12.3).** `id:arp_now()` (a pure
read of `GetDeviceMAC(6001)`, no verdict); `id:adopt(mac)` (a **tentative** MAC,
in memory, `how = "ackn"`, never vouched for: `check` against it is strict);
`id:settle_adopted()` (persists it, history as `learn`); `id:drop_adopted(mac)`
(forgets an adopted MAC, history kept, so Use Previous Projector still works);
`id:vouched(mac, arp) -> bool` (a pair recorded earlier at the bound address);
`id:check` **parks while `ctx.settling()`** and runs when it ends, so a forged
host's report cannot be vouched for meanwhile; `id:report(ip, mac)` also calls
`ctx.on_candidate(ip, mac, "ackn")` for a report of the MAC in use from another
address; **`id:locate()` is removed** (the address module owns the searches);
`info.moved` stays as evidence but **no longer feeds Attention** (AF16). Seam if
the file passes 500 lines: its Searches and Clicks sections to
`identity_clicks.lua`.

### 4.14 `projector/listener.lua`

```lua
local l = listener.new(ctx)
-- ctx: log, timer, now, config,
--      create = fn(port, delim, udp) -> ok, err   C4:CreateServer (API 33_server_sockets/_2-CreateServer.md)
--      destroy = fn(port)                         C4:DestroyServer (API 33_server_sockets/_3-DestroyServer.md)
--      broadcast = fn(payload, port)              C4:SendBroadcast (API 32_serial_network_device/_18-SendBroadcast.md)
--      address = fn() -> host | nil, mac = fn() -> mac | nil (identity:mac),
--      on_hint = fn(dg), on_ackn = fn(ip, mac)    dg = { cmd, value, mac, ip, port, at }
--    optional: epoch = fn(), on_status = fn(status)   (when bound or err changes)
l:start()            -- create(4352, "", true): no delimiter; on failure one more try per LISTEN_RETRY_MS
l:data_in(handle, data, ip, port)   -- from the global OnServerDataIn (API 33_server_sockets/_5-OnServerDataIn.md)
l:search() -> true | false, why     -- one "%2SRCH" CR broadcast to 4352; false when not bound
l:status() -> { bound, err, last = { at, cmd, ip, epoch } | nil, seen, retry_at, hints, limited, dropped, searched }
l:stop()             -- destroys only a server this object holds
```

- Each `%2…` item of a datagram is parsed (it may end with CR or with
  nothing, `08` R2.4); anything else, this controller's own search echo
  included, is logged at debug and dropped.
- An item from the bound address, or an `LKUP` or `ACKN` carrying the MAC in
  use, becomes `on_hint`, at most `HINTS_PER_MIN` a minute; every `ACKN` also
  goes to `on_ackn`.
- `search()` sends on every call while bound (a Find Projector click is one
  search); the identity check limits its own (§4.13). Without the listener
  bound no reply can be heard, so nothing is sent.
- A failed bind is reported in `status()` and the log and retried every
  `LISTEN_RETRY_MS`; the port is never fought over. `LISTEN_UDP` false: nothing
  is bound.
- Persists nothing. **Never** treats a datagram as a state.

**Amended 2026-12-03 (V46, V49; address-follow §12.3).** The ctx gains
`armed = fn() -> bool`, `on_candidate = fn(item)`, `forward = fn(item, ip, port)`,
`subscribed = fn() -> bool` and `retry_ms = fn(attempt) -> ms` (the hub's
schedule; default `LISTEN_RETRY_MS`). `l:forwarded(item, ip, port)` runs the same
acceptance as a datagram heard directly. An `LKUP` or `ACKN` from an unknown
address is a **candidate** when the device is armed or the MAC is the one in use
(`LKUP_ANY_PER_MIN`). **`l:search(owner)` is the one place that enforces the 60 s
gap and the hourly cap** for every non-click caller (identity, finder, address)
and refuses with `gap` or `hour`; a click is exempt from the gap and counted.
`l:rebind()` tries to bind now. **`l:status()` carries `bound` (this device holds
the socket), `receiving` (bound, or subscribed with a refresh the hub confirmed),
`role` and `hub`**; `search` works while `receiving`; with `SHARE_UDP` false
`receiving` equals `bound`. The five consumers of `status().bound` that mean
"this device can hear UDP 4352" read `receiving`.

### 4.15 `projector/store.lua`, `projector/texts.lua`, `projector/surface.lua`

```lua
local s = store.new({ get = fn(key), set = fn(key, value), delete = fn(key), log = log })
-- the driver wraps C4:PersistGetValue(key), C4:PersistSetValue(key, value), C4:PersistDeleteValue(key)
-- (API 26.5_persistence/_3-PersistGetValue.md, _4-PersistSetValue.md, _2-PersistDeleteValue.md)
s:load() -> { [key] = value }      -- every key of §3.11, read once
s:get(key) -> a copy | nil
s:put(key, value) -> true | false | nil, why   -- true written, false unchanged, nil refused (unknown key, bad shape)
s:delete(key) -> true | false | nil, why       -- put(key, nil) deletes too
s:schema() -> n | nil, newer       s:stop()
```

Only §3.11's keys exist, so no desired state can be persisted. `awol.schema`
is written as 1 when absent and never rewritten when higher or malformed;
under a newer schema the known keys are used as usual. Reads are tolerant (a
field of the wrong type dropped, an unknown field kept and carried over on
every put), writes strict (a malformed put refused and logged), only on
change; it never raises.

**`texts.lua`** (pure) turns state into the words of §10: `texts.status(s)`,
`texts.last_action(record)`, `texts.attention(items)`, `texts.power(state)`,
`texts.ports(health)`, `texts.input(current)`, `texts.picture(state)`,
`texts.projector(identity)`, `texts.found(list)`, `texts.seconds(ms)`.
`texts.REASONS` has a phrase for every key of `queue.REASONS`, of
`power.REASONS` and of the record reasons of §4.10–§4.12 and §4.17;
`texts.FAULTS` marks the refusal reasons that are faults (§1.2). Every
dealer-facing text is chosen by key; a spec checks that no key lacks a
phrase.

**The outcome record**:

```lua
record = {
  seq = n,            -- set by the surface: 1, 2, … per runtime start, no gaps
  cmd = "on" | "off" | "input" | "blank" | "key" | "action" | "unsupported",
  what = "HDMI 1" | "OK" | "Test Connection" | ...,   -- with cmd and from, which command it was
  result = "landed" | "accepted" | "failed" | "refused" | "superseded",
  reason = <a key of texts.REASONS> | nil,      -- nil only for landed or accepted with nothing to add
  detail = { ... }, ms = elapsed, at = epoch,
  from = "proxy" | "programming" | "action" | "resume" | "outside",
  event = 5 | 6 | nil,                          -- set by power for its two failure events
}
```

The module that ends a command makes its record (power for `ON` and `OFF`,
inputs, picture and keys for theirs, the proxy for the refusals of §4.16,
actions for the actions and a command with a bad parameter) and passes it to
`on_outcome`; the driver hands it to `surface:outcome`.

**`surface.lua`** writes Composer and programming, every C4 call under
`pcall`:

```lua
surface.add_variables(c4, seen, by_code)   -- OnDriverInit: §3.8 in order, seeded from awol.seen
local sf = surface.new({ c4 = C4, log = log, seen = <awol.seen>, by_code = inputs.by_code })
sf:row(name, text)   sf:var(name, value)   sf:event(id)   sf:binding_status(online)
sf:test_condition(name, params) -> bool
sf:power(new, old, why)   sf:input(current, since)   sf:picture(state)   sf:attention(items)
sf:outcome(record) -> text   sf:status(s)   sf:counts()   sf:history() -> { record, ... }   sf:stop()
```

`sf:outcome(record)` numbers the record (`seq`), keeps the last `HISTORY_MAX`
records (`sf:history()` returns copies, oldest first), logs **one line per
record**, `Outcome #<seq> <cmd> <result> <reason>: <Last Action text>` (warn
for failed, info otherwise), writes Last Action (only when the text changes:
the history, not the row, is what counts), and fires event 5, 6 or 8 as §1.2
says (`record.event` first). Rows and variables are written only on change;
events fire only for real changes, at start-up only when the state differs
from `awol.seen`.

**Amended 2026-12-03 (V46, V61, V66).** `store.lua`: `awol.address` is a key
(validated shape, tolerant reads, strict writes, unknown fields kept).
`texts.lua` keeps `FIELDS`, which gains `was`, `why`, `n`, `time` and `typed`, and
**a template placeholder with no field renders `?` instead of raising** (the
Attention refresh must never fail); the Last Action builders move to
`texts_records.lua` first (a pure move), and the new texts live in
`texts_timing.lua`, `texts_address.lua` and `texts_audio.lua`; `texts_reasons.lua`
gains the keys of §3.14. `surface.lua`: `sf:timing(text)` writes the
`Power-On Timing` row; `surface:address_outcome(record)` writes Last Action and one
log line and keeps its **own** ring of `ADDRESS_HISTORY_MAX` records: address
records are not command outcomes, never count in AC1's tally or the 50-record
history and fire no event; Found Projectors is written from the finder; the
Attention items come from `address:info()`. `Surface:power` is **not changed**
(a held `ON` with an observed ON only re-writes the observed word and `IS_ON`,
no events).

### 4.16 `projector/proxy.lua`

Registers `dispatch.binding(5001)` handlers (`common/dispatch.lua`) and sends
notifications with `C4:SendToProxy(5001, name, params)` (API
`25_proxy/_5-ReceivedFromProxy.md`, `_6-SendToProxy.md`).

```lua
local px = proxy.new({ log, send = fn(cmd, params), power, inputs, keys, on_outcome,
                       by_binding = inputs.by_binding, epoch })
px:register(dispatch)
px:power(on)          -- ON or OFF, only when it differs from the last sent (the first after a start always goes)
px:state(new, old)    -- power's transition, as §6.5 says
px:input(row)         -- INPUT_CHANGED { INPUT = row.video }, only for a new input of §3.4
px:command(name, params)   px:stop()
```

| Proxy command | Does | Record |
| --- | --- | --- |
| `ON` | `power:request_on({ from = "proxy" })` | power's |
| `OFF` | `power:request_off({ from = "proxy" })` | power's |
| `SET_INPUT` (the key `INPUT` or `Input Binding ID`: any spelling that, upper-cased with spaces and underscores removed, reads `INPUT` or `INPUTBINDINGID`; `PREV DEV LIST` and `Output Binding ID` ignored; V45) | `power:request_on({ input = id })` when off or turning off; `inputs:want` + `inputs:apply("proxy")` when on; an id outside §3.4 refused (`EC` R16) | power's or inputs'; a refusal: the proxy's (`no_input`, or `no_input_given`) |
| `UP`, `DOWN`, `LEFT`, `RIGHT`, `ENTER` | `keys:press` | keys' |
| `MENU`, `SETTINGS`, `HOME`; the `START_`/`STOP_` form of every key | `keys:press`; `keys:hold` / `keys:release` | keys' (one per press, one per hold) |
| `BACK`, `CANCEL`, `EXIT` | key back | keys' |
| volume and mute (`PULSE_VOL_*`, `START_VOL_*`, `STOP_VOL_*`, `SET_VOLUME_LEVEL`, `MUTE_*`) | refused (V15), each one, while `AUDIO_FRAME` is false; routed to `volume.lua` and `avmt.lua` when it is true (V52) | `unsupported`, reason `volume`: "Not supported by the projector: the room's receiver or soundbar controls volume" |
| `PULSE_INPUT`, `INPUT_TOGGLE`, `TV_VIDEO`, `SET_DEFAULT_INPUT` | refused (`AV` A14, A15) | `unsupported`, reason `choose_input`: "Not supported: choose an input" |
| `PASSTHROUGH` (`PASSTHROUGH_COMMAND`), **ASSUMED**: neither display command list names it (below) | the named command, through this table | the named command's |
| `GET_DEFAULT_INPUT`, `DISCONNECT_OUTPUT`, `CONNECT_OUTPUT` | logged, nothing sent (`AV` A15, A16; `CONNECT_OUTPUT` is in `LOG_ONLY` until K4 shows the real set, V45) | none (informational) |
| anything else (channel, tone, number, transport, `INFO`, `GUIDE`, `RECALL`, `PAGE_*`, `PIP`, `CLOSED_CAPTION`, `PULSE_ASPECT_RATIO`, `EMIT_*`, unknown names) | logged at debug (`AV` A9, A10, A17) | `unsupported`, reason `unsupported`: "Not supported by the projector: <name>" |

Command names come from PP `28_tv_proxy_commands/` and
`18_projector_proxy_commands/`; the plain d-pad names that neither page lists
are handled anyway (`AV` A10).

**`PASSTHROUGH` is ASSUMED, not sourced (second pass).** It appears on no page of
`28_tv_proxy_commands/` or `18_projector_proxy_commands/`; the only mention of
the word under `~/c4-tools/reference/` is `PASSTHROUGH_PROXY` in the universal
minidrivers overview (FUND `21_universal_minidrivers/_1-OVERVIEW.md`), which is
another mechanism. v1 built it as an inert handler: it only re-enters this table
and refuses a nested one, so it can send nothing the table does not already send.
**K4 gains the observation "is `PASSTHROUGH` ever sent to a `tv` device"** (§11.5).
The settling PR keeps the row, and records the observation as HOUSE, only if K4
saw it sent; otherwise it removes the handler, its `NAMED` entry, this row and the
cases in `proxy_spec.lua` and `lifecycle_spec.lua`'s AC1 table. Until then it stays
as built, and no wave-1 agent touches it.

**Amended 2026-12-03 (V38, V45, V52; power-timing §10.3, av-compliance §5.4).**

- `SET_INPUT` asks `power:takes_input()` instead of `ready()`: while a Control4
  `ON` runs and its input step has not finished it folds into the `ON` through
  `request_on` (PT12, PTA7); afterwards it is a lone command with V11's profile.
  A lone `SET_INPUT` while the projector is not ready still wakes it (A92).
- `INPUT_CHANGED` is held while `power:state().report_at` is non-nil and sent right
  after the `ON` that follows the hold (TR4); `Proxy:state` drops a held one when
  `new` is neither BOOTING nor ON and on `why.reason == "report_cancelled"`.
  `Proxy:state` acts on `why.reason == "report_released"` like any `why.proxy`.
- With `AUDIO_FRAME` true: `PULSE_VOL_UP`, `PULSE_VOL_DOWN` and a run of them go
  to `volume:step`; `START_VOL_*` and `SET_VOL_UP` start a bounded ramp, a
  `STOP_VOL_*` ends one (accepted by name, informational when nothing runs);
  `MUTE_ON` and `MUTE_OFF` go through `avmt` as `%1AVMT 21` and `20` (accepted
  with `stored`, never landed; `MUTE_CHANGED { output, MUTE }` only after a write
  read back equal, with the output id the command carried, else 4000);
  `MUTE_TOGGLE` is the key `k01sU009` once, never retried; `SET_VOLUME_LEVEL`,
  tone, balance and loudness are refused ("the projector sets volume in steps
  only"); all of them are refused `projector_off` or `projector_starting` while
  not ON. With it false the table above stands. **`MUTE_CHANGED` is the only
  notification added**; `VOLUME_LEVEL_CHANGED` is never sent.

### 4.17 `projector/actions.lua`

```lua
local ac = actions.new({ log, now, epoch, timer, transport, queue, identity, listener, power, picture, keys,
                         surface, texts, on_outcome, address = fn() -> host | nil,
                         pjlink = <projector.pjlink>, evidence = <transport.evidence> })
ac:register(dispatch)   ac:ackn(ip, mac)   ac:stop()
```

Registers `dispatch.actions` for §3.6 and `dispatch.commands` for §3.10.
Test Connection and Find Projector only read (`ac:ackn` collects Find
Projector's replies); Use This Projector and Use Previous Projector change
only the driver's own identity. Picture Blank goes to `picture:blank`, Send
Key to `keys:press`, which make their own record; a parameter outside the
command's LIST is refused here (`bad_state` or `unknown_key`). Every action
and command ends in exactly one record (cmd `"action"` for the actions).

**Amended 2026-12-03 (V46, V61).** Step 0: `actions_address.lua` takes Find
Projector and the `ACKN` code from `actions.lua` (a pure move). Then
`ac:use_this_address()` with every outcome and reason of address-follow §12.5
(`nothing_to_use`, `offer_stale`, `other_mac`, `claimed`, `address_switched_off`,
`write_refused`; a click on it makes one action record); Find Projector classifies
each answer, sets the offer through the finder and still never writes the address;
Use This Projector calls `address:proven()`. Both new texts live in
`texts_address.lua`.

### 4.18 `driver.lua` (the coordinator's)

| Entry point | Does |
| --- | --- |
| `OnDriverInit(dit)` | `surface.add_variables` from the persisted `awol.seen`; `C4:AllowExecute(false)` in a release build (as the scaffold); nothing else (FUND `28_api_specific_info/_2-DRIVERINIT.md`) |
| `OnDriverLateInit(dit)` | build the objects in dependency order (store, tcp_tx, transport, queue, identity, wol, inputs, picture, keys, listener, power, proxy, actions); replay the properties; the OS check; Debug Mode's deadline; `queue:set_unsupported` from `awol.unsupported`; `listener:start()`; `power:start(dit)`; `C4:GetBoundProviderDevice` for the Inputs row at late init and at each power-on (API `32/_4`; 0 means nothing bound, HOUSE) |
| `OnDriverDestroyed` | every object's `stop()`, the listener's (which destroys only the UDP server it holds) and the store's last; `tcp_tx.invalidate()`, which closes every TCP client and link the driver holds (`AV` A73); nothing sent to the projector |
| `OnDriverRemovedFromProject` | the same; **no** command to the projector (`EC` L7) |
| `OnNetworkBindingChanged(6001, bound)` | `power:hint("address")` and `transport:k01_close`; with no address: the queue cleared with its reason, binding offline, Status "No address" (`EC` N3–N5) |
| `OnConnectionStatusChanged` | logged only (route C never connects 6001) |
| `OnServerDataIn` | `listener:data_in` |
| `ReceivedFromProxy`, `ExecuteCommand`, `OnPropertyChanged` | `common/dispatch.lua` |
| `TestCondition(name, params)` | `surface:test_condition` |

**What `driver.lua` computes itself**: the Status row (`texts.status`), the
Attention items, the Control Ports row, the start record ("Director started;
projector off", "Updated to build N; projector on, HDMI 2"), Debug Mode's
automatic Off after `DEBUG_HOURS`, `awol.controller` and `awol.unsupported`.
The proxy device's id, for the Inputs row, comes from
`C4:GetBoundConsumerDevices(C4:GetDeviceID(), 5001)` (API
`32_serial_network_device/_3-GetBoundConsumerDevices.md`,
`22_miscellaneous/_11-GetDeviceID.md`). The PJLink Password property bypasses
`common/dispatch.lua`'s debug line, so the password never reaches the log.

**Wiring**: the queue's `on_result` feeds `power:note`, `inputs:note` and
`picture:note` (power passes the identity strings to `identity:strings`
itself); `on_unsupported` persists `awol.unsupported`; every `on_outcome`
goes to `surface:outcome`; power's `on_state` goes to `surface:power` (with
`why`), `proxy:state` and the Status row; the listener's `on_hint` to
`power:hint("datagram")`, `on_ackn` to `identity:report` and `actions:ackn`;
`ctx.epoch` is `os.time`; wol's `send` is `C4:SendWOL`; identity's
`listening` is `listener:status().receiving` (V62: every consumer that means "can hear", S4's missed-input count included, reads `receiving`). `OnServerDataIn` joins the globals
of `.luacheckrc`. The coordinator also writes `config.lua`, `driver.xml` and
the fake runtime's additions (§11.1).

**Amended 2026-12-03 (V62; address-follow §12.3, power-timing §10.3).** The
coordinator wires with the O table (74 of 180 locals used before this change;
`tools/lua_limits.py` passes), in the build order store, tcp_tx, transport, queue,
identity, wol, inputs, picture (with avmt), keys, volume, listener, finder,
follower, hub, address, power, proxy, actions, `address` reached by the others
through late-bound closures (`function() return O.address end`, the pattern
`listening` already uses). `OnNetworkBindingChanged` calls `address:edited()` and
**nothing else**: v1's body (clear the queue, UNKNOWN, `power:hint("address")`, the
4660 close) becomes `on_address_edit(kind)`, which the address module calls after
`EDIT_SETTLE_MS` for a dealer edit or a clear. The `delays` closures read
`Properties["Power On Delay (s)"]` and `["Input Switch Delay (s)"]` (the exact keys
carry spaces and parentheses) at receipt; `on_timing` is wired to
`surface:timing`; **`first_rows()` writes the none text to `Power-On Timing` at
every late init**; `status_of()` passes `report_at`. The property handler for
`Find And Follow Address` is `dispatch.properties["Find_And_Follow_Address"]`; the
two delays have none. The seven `AWOL_*` commands register in `dispatch.commands`
at load (wave 2: until `hub:start()` the handler hands a message to `hub.hold`;
`hub.clear()` runs on the destroy paths only; `on_bye` is not wired because
nothing consumes it, and `on_ackn` feeds the finder through the click's window
alone, `actions:ackn`, while every other window reaches the address module
through its candidate path). `OnDriverDestroyed` and `OnDriverRemovedFromProject` call
`hub:bye()` first; `STOP_ORDER` gains `address`, `follower`, `hub`, `finder`,
`volume`, `avmt`. Dev builds ship `ADDRESS_ADOPT`, `ADDRESS_FOLLOW` and `SHARE_UDP`
off. **`driver.lua` computes none of the rows** (the Status states, the Attention
items, Control Ports): `rows.lua` does, owned by P11 (V62), and `driver.lua` calls
it with `address:info()`, `listener:status()`, `hub:role()` and the power state.

### 4.19 Two flows

**A source picked while the projector is in standby** (`EC` R1; possibly
`SET_INPUT` before `ON`, possibly each twice):

1. `SET_INPUT {INPUT=1000}`: `power:request_on({ input = 1000 })` (the
   projector is off). `ON`: the same intent, no second sequence.
2. `power`: MAC known, identity not held: WAKING; `wol:start(mac)`; one read
   every 2 s through the queue, PJLink's `INPT ?` and a 4660 probe (a
   connect) in turn, so PJLink is looked at every 4 s (V68, item 5).
3. The first read that answers or probe that is accepted, from either
   server: BOOTING; `wol:stop`; `identity:check`; proxy `ON`. On the measured
   unit that is PJLink, 41 to 43 s after the wake (seen up to 4 s later by the
   alternation), and 4660 only much later (once, at 58 s, and not in the reads of the other eight wakes).
4. A PJLink answer and `BOOT_SETTLE_MS` since the first contact (1 s after
   it, when PJLink was the first): ON; event Powered On;
   `picture:after_power_on`; `inputs:apply`: `%1INPT ?` first, `%1INPT 31`
   and `%1INPT ?` = `31` when a set is needed: landed; proxy
   `INPUT_CHANGED {INPUT=1000}`; Last Action "On: landed in 46 s (HDMI 1
   confirmed)" (on the shared fake with the unit's timings: 46 s when the
   projector already shows the input, about 52 s when a set and its
   read-back are needed).

**Room Off while on** (`EC` R5): `OFF`: the last reply line is younger
than `FRESH_READ_MS`, or an `input_read` is queued first (two at most). Then the off path:
`standby`, 4660 `Power_Off`, `k01y`; or `shutdown`, `%1POWR 0`,
`%1POWR=OK`. SHUTTING_DOWN; probes every 2 s; two silent contacts at least
`CONFIRM_SILENCE_MS` apart after `OFF_MIN_HOLD_MS`: OFF; proxy `OFF`; event
Powered Off; Last Action "Off: landed in 20 s (OK pressed on the projector's power-off screen)": the
projector is dark about 6 s after the command, and the off lands at confirmed silence, about 20 s after it
(the 5 s of refused connections after the ports close do not count as silence, then two silent contacts at
least `CONFIRM_SILENCE_MS` apart; about 38 s when no OK was pressed).

### 4.20 `projector/delays.lua` and `projector/readiness.lua` (V33, V41)

```lua
-- projector/delays.lua (pure): the two delay properties as milliseconds
delays.report_ms(raw, cfg) -> ms   -- raw = Properties["Power On Delay (s)"]: '' / a non-number / negative -> 0; a decimal, written with a point or a comma, floors ("7.9" and "7,9" both read 7); above REPORT_DELAY_MAX_S clamps
delays.input_ms(raw, cfg) -> ms    -- the same for Properties["Input Switch Delay (s)"], clamped at INPUT_DELAY_MAX_S
```

```lua
-- projector/readiness.lua (pure rule plus a small recorder)
readiness.decide(f, cfg) -> "ready", reason | "wait", ms | nil
-- f = { now, first_up, last_pj_answer, tv_run, pj_unusable, k01_up }; reason is "evidence", "settle" or "k01_settle";
-- "wait" gives the time until the rule can change by itself, nil when only evidence can change it
local st = readiness.stages()
st:reset(kind, at)    -- kind "wake" or "first_answer"; t0
st:mark(name, at)     -- "wake" "up" "pjlink" "tvapp" "ready" "told" "input_landed"; the first mark wins
st:since(name) -> ms | nil    st:list() -> { { name, ms }, ... } in time order    st:clear()
```

BOOTING ends in **ready** at the first of (PT5, power-timing §4.3):

- **(a) evidence**: `TVAPP_EVIDENCE` is true (default **false**) and the last
  `TVAPP_CONFIRMS` `INPT ?` answers since the first contact are all `31` to `34`,
  with a PJLink answer since the first contact;
- **(b) settle** (v1): a PJLink answer since the first contact and
  `BOOT_SETTLE_MS` since the first contact;
- **(c) 4660 only** (v1): PJLink unusable for a reason of §6.2, the 4660 link up and
  `BOOT_SETTLE_MS` since the first up; or `BOOT_WINDOW_MS` ending with 4660 up and
  PJLink never answering (`ready_4660`).

A projector found already answering on PJLink is ready at once. Evidence can end
the wait earlier than the settle only when PTH2 has raised the settle above 5 s
(V41). The recorder is reset wherever `first_up` is cleared (silence confirmed,
`forget()`), at a new wake and on a change to UNKNOWN, **not** by an address
follow that keeps WAKING or BOOTING (V47). `delays_spec.lua` pins `''`, `'abc'`,
a negative, `'7.9'`, `'7,9'`, `nil`, an over-range value and exactly the maximum.

### 4.21 `projector/power_hold.lua` (V33, V38, V40)

Installs on power's object as `power_seq.lua` does; all new hold logic is here
(power-timing §10.3).

```lua
-- ctx additions: delays = { report_ms = fn() -> ms, input_ms = fn() -> ms }, on_timing = fn(list, kind, at_epoch)
H:hold_wanted(old, it) -> ms | nil  -- nil unless PT3: `old` is WAKING (or OFF/UNREACHABLE with a Control4 `on` intent `it`),
                                    --   told ~= "ON", and it.report_ms > 0; never for UNKNOWN (found), an outside boot or a late adoption
H:hold_arm(ms)                      -- arms timer "report"; self.hold = { due, due_epoch }
H:hold_release()                    -- timer end: PT4's checks, the refresh read if needed, then tells
H:contact_fresh() -> bool           -- the last PJLink reply, or a fresh NEW 4660 up, within FRESH_READ_MS; never the kept-link probe
H:hold_cancel(why)                  -- disarms, self.hold = nil; from request_off it also calls on_state(obs, obs,
                                    --   { reason = "report_cancelled", events = {} })
pw:state() adds: report_at (epoch or nil: when the proxy ON will go), reported (told == "ON"), stages (readiness:list()), stage_kind
pw:takes_input() -> bool            -- obs == "ON" and not (an `on` intent whose input step has not finished); proxy.lua uses it for SET_INPUT
```

`ready()` (obs == "ON") is unchanged for keys and the rest. The release's fresh
contact: when a PJLink reply line is younger than `FRESH_READ_MS` the `ON` goes
at once, otherwise one `INPT ?` goes first at `seq` priority and the release waits
for its answer or for confirmed silence; when PJLink is unusable the refresh is a
**new 4660 connection** (the driver closes the kept link and probes), since a
probe on an open kept link answers "connected" without a connect and proves
nothing.

### 4.22 `projector/address.lua` and `projector/address_follow.lua` (V34, V46)

The signatures of address-follow §12.3, which is the text for everything else.
All flags default off (V46); new modules follow §4.1's rules.

```lua
-- projector/address.lua: the record, the dealer's edits, the reconcile, the gates, the caps, the offer
local ad = address.new(ctx)
-- ctx: log, now, epoch, timer, config, store,
--      get = fn() -> host | nil          C4:GetBindingAddress(6001)
--      identity, finder, follower, queue, power, hub, transport, listener   LATE-BOUND: fn() -> object
--      switch = fn() -> bool             the property Find And Follow Address (an empty property reads On)
--      measured = fn() -> bool           C4:GetVersionInfo().version is in MEASURED_OS (AF24)
--      controller = fn() -> host | nil   C4:GetControllerNetworkAddress()
--      devices = fn() -> table | nil     C4:GetDevices({ C4iNames = C4:GetDriverFileName() }); nil = unknown, never "none"
--      row = fn(text)                    the Projector Address row (AF28)
--      on_edit = fn(kind)                "edit" or "cleared": after EDIT_SETTLE_MS, the driver runs v1's handler body
--      on_change = fn(info)              the surface: rows, Attention, Last Action
ad:start(dit)   ad:edited()   ad:sync()   ad:switched()   ad:candidate(c)   -- c = { address, mac, source }
ad:wake_started()   ad:wake_ended()   ad:outage(kind)   ad:mismatch()
ad:settling() -> bool   ad:when_settled(fn)   ad:verified() -> bool   ad:proven()
ad:use_this() -> true | false, reason          -- the action; reason is a key of texts.REASONS
ad:info() -> { state, ever, pending, offer = { address, mac, why } or nil, wrote, adopted, last_seen, searching,
               follows_left, follows_hour, follows_day, flapping_until, confirming }
ad:stop()
-- Persists awol.address. Never: writes while pending, stopped, switched Off or on a hostname; writes to an address a
-- sibling holds; uses an address the page does not show; sends anything to the projector.

-- projector/address_follow.lua: the candidate pipeline
local fl = follower.new(ctx)    -- ctx: log, now, timer, config, set = fn(host) (C4:SetBindingAddress(6001, host)),
                                --      address, identity, transport, power, queue (late-bound)
fl:run(candidate, how, done)    -- the gates have passed: the reads, write_binding, the ARP confirmation; done(ok, why)
fl:write(value, why)            -- write_binding: the ONLY caller of C4:SetBindingAddress
fl:confirming() -> bool    fl:stop()
```

The write (AF8): persist the record; read the binding and abandon unless it
equals `known`; `C4:SetBindingAddress(6001, value)`; set `known = value`; close
the kept 4660 link and abandon exchanges in flight to the old address (their late
results are dropped; a greeting that comes there later gets nothing of the
caller's, only the harmless read `%1CLSS ?`, #55); read the binding back within `WRITE_READBACK_MS`; at a quiet
point, **no `NetConnect`** (departure AF-D1). The confirmation (AF7): ARP equal to
the **stored MAC** twice at least a second apart, the first at least
`ARP_LAG_MS` after the write; a report's vouch never confirms an automatic write.

### 4.23 `projector/finder.lua` (V34)

```lua
local fd = finder.new(ctx)
-- ctx: log, now, timer, config, listener, transport (pjlink_at), hub (lookups),
--      anchor = fn() -> host | nil, mac = fn() -> mac | nil, override = fn() -> mac | nil
fd:window(done)              -- one search window: the broadcast, 5 s of replies, then done(list)
fd:heard(item)               -- a datagram item: { cmd, mac, ip, port, at }
fd:classify(candidate, done) -- the reads (CLSS ?, SVER ?, INF2 ?, no digest); done(class, strings)
fd:decide(list) -> "adopt", candidate | "offer", candidate | "offers", list | "none", why
fd:list() -> { { address, mac, class, model, claimed_by }, ... }       -- Found Projectors' data
fd:stop()
```

The classes (§10.4): this projector, used by device N, `LTV-3500Pro` not used,
another unit, another LTV model, not an AWOL LTV, outside this network, PJLink
busy, password set, not answering on TCP.

### 4.24 `projector/hub.lua` (V34, V49)

Dormant while `SHARE_UDP` is false; last in its writer's commit order so it can
slip a release without touching anything else.

```lua
local hb = hub.new(ctx)
-- ctx: log, timer, config, send = fn(id, command, params), siblings = fn() -> { id, ... } or nil, my_id = fn() -> id,
--      listener, mine = fn() -> { address, mac, verdict, state }, on_dgram = fn(item, ip, port), on_bye = fn(id)
hb:start()   hb:role() -> "hub" or "subscriber" or "none", hub_id
hb:command(name, params)     -- the seven AWOL_* commands of §3.13, held until late init is done
hb:forward(item, ip, port)   -- the hub: to every subscriber, capped (FORWARD_PER_MIN)
hb:who(done)                 -- the sibling round: done({ iam, ... }, complete)
hb:bye()   hb:stop()
```

Election, subscription, the forward cap, `WHO`/`IAM`, `BYE`, two hubs resolved by
the higher id yielding, and the fallbacks are address-follow §8.

### 4.25 `projector/avmt.lua` and `projector/volume.lua` (V36, V51, V52)

Dormant until the audio gate (V51): built, wired and tested with `AUDIO_FRAME`
both ways, used only when it is true. The shapes below are this contract's; the
agent that builds them records any change in its hand-back.

```lua
-- projector/avmt.lua: one AVMT set-then-read sequence at a time, for mute and blank
local av = avmt.new(ctx)       -- ctx: now, timer, log, config
av:acquire(name, start)        -- name "blank" or "mute"; start(release) runs when the lane is free (arrival order, inside the
                               --   caller's own window); the caller calls release() when its read-back ends
av:busy() -> bool    av:stop() -- stop drops waiting callers silently
```

`picture.lua` and `volume.lua` both call it; `driver.lua` hands the same object to
both; a mute never supersedes a queued blank or the reverse (no queue-key
coalescing between them).

```lua
-- projector/volume.lua: volume steps, ramps and mute
local vo = volume.new(ctx)     -- ctx: now, timer, log, config, queue, avmt, ready = fn() -> bool[, reason],
                               --      on_outcome = fn(record), on_mute = fn(muted, output)
vo:step(dir, from)             -- dir "up" or "down": one 4660 step (route vol_step), never repeated after a lost reply; steps of one
                               --   direction each within VOL_BURST_MS of the last share one record, written when the run ends
vo:hold(dir)   vo:release(dir) -- START_VOL_*, SET_VOL_UP and STOP_VOL_*: a bounded run paced at VOL_REPEAT_MS after each acknowledgement,
                               --   ending at the first of VOL_HOLD_MAX_MS, VOL_HOLD_MAX_STEPS, a release, an OFF or a failure; one record
vo:mute(state, from, output)   -- "On" or "Off": an avmt sequence (%1AVMT 21 or 20, read back, one re-send) ending accepted with
                               --   `stored`; on_mute(muted, output) only after a read equal to the write
                               -- "Toggle": the key mute_key once, never retried, accepted, no on_mute
vo:busy() -> bool    vo:stop()
```

`keys.lua` stays untouched. Volume and mute are state-changing: refused
`projector_off` or `projector_starting` while not ON, held on an identity
mismatch. The `no_reply` of the new 4660 frames is counted apart (§4.6).

### 4.26 `tools/make_icons.py` and `tools/icons/render_device.py` (V35, V57; `icons-design.md` §8)

**Rewritten the afternoon of 2026-12-03** (the character maps and the standard-library generator are
withdrawn with the pixel art, V58). `tools/icons/render_device.py` (numpy, run by hand when the art changes,
never by CI or `tools/build.sh`) renders the projector as a faceted low-poly figurine in its real grey and
writes the committed 16 and 32 px PNGs; `tools/make_icons.py` (standard library only, serial) holds the
paths (`COMPOSER`, `NAVIGATOR`, `SHIPPED = ("composer",)`), the PNG writer and the **checker** of the committed
files' properties (`--root`, `--navigator --out` for the K17 probe's Navigator group, `--inspect`);
`tools/tests/test_make_icons.py` checks the files, the checker and that nothing CI runs imports the
renderer; `build.sh`'s `check_package` requires every `image_source="c4z"` icon path to exist in the
package. Interface, rules and tests: `icons-design.md` §8 and §6.

---

## 5. Wire contracts

All projector facts in this section are FW from `08` unless marked.

### 5.1 The PJLink exchange (TCP 4352)

| Step | Action | Deadline | Outcomes |
| --- | --- | --- | --- |
| 1 | connect to the binding's address, port 4352 | `CONNECT_MS` (3 s) | `refused`, `unreachable`, `connect_timeout`, `error` |
| 2 | read the greeting line | `GREETING_MS` (3 s) | `busy` (accepted, no greeting: another client holds the one thread, UNIT; the server has no timeout, with or without a password, `08` R2.1), `greeting_closed`, `overflow` |
| 3 | the greeting decides, inside the same callback: `PJLINK 0 ` writes the line; `PJLINK 1 <8 lower-case hex>` writes `auth_prefix .. line` when a password is set, else closes as `auth_required`; `PJLINK ERRA` closes as `auth_rejected`; anything else closes as `not_pjlink` | — | as listed; nothing written in the last three |
| 4 | read one reply line | `REPLY_MS` (5 s); `KEY_REPLY_MS` (5 s) for `RCNC`, which replies after the key was injected | `replied`; `no_reply` (closed after the write with nothing: the firmware's answer to a line it does not know, UNIT); `reply_timeout`; `auth_rejected` (`PJLINK ERRA` after a wrong digest) |
| 5 | close | — | — |

A server that rests (§6.2) is not contacted: `resting`. An abandoned `busy`
connection is later accepted by the projector, which reads end-of-file and
goes back to `accept()` **without closing it** (`08` R2.1): each costs the
projector a socket. So after `PJLINK_BUSY_LIMIT` (2) busy outcomes in a row
PJLink rests `PJLINK_REST_MS`, doubling to `PJLINK_REST_MAX_MS`.

### 5.2 PJLink lines

Every line the driver can build (V23 lists what it cannot). "Reply (class)"
is the firmware's, fixed per command (`08` R2.2); the codec accepts any.

| Name | Line | Reply (class) | What it proves | Retry after the write |
| --- | --- | --- | --- | --- |
| `POWR_Q` | `%1POWR ?` | `%1POWR=1` (1), always | the PJLink app runs; **never** power | once |
| `INPT_SET` | `%1INPT 31`, `32`, `33`, `34` only | `%1INPT=OK` (1), sent **before** the switch | receipt only | by `inputs`, after a read-back |
| `INPT_Q` | `%1INPT ?` | `%1INPT=31`–`34` (an input), `=0` (another source), `=ERR3` (an Android screen in front) | the input LiveTV shows | once |
| `AVMT_SET` | `%1AVMT 11` (laser off), `%1AVMT 10` (laser on) | `%1AVMT=OK` (1), sent before the action | receipt | by `picture`, after a read-back |
| `AVMT_Q` | `%1AVMT ?` | `%1AVMT=<stored>` (1): the last code set over PJLink; `11` on a never-used unit | the stored value, not the laser | once |
| `AVMT_MUTE` | `%1AVMT 21` (mute), `%1AVMT 20` (unmute) | `%1AVMT=OK` (1), sent before the action | receipt; `AVMT ?` then answers the stored value, not the sound | by `volume` through `avmt`, once after a read-back that disagrees (audio frame only, V52); `31`, `30` and `SVOL` never |
| `RCNC` | `%2RCNC 0` … `8` | `%2RCNC=OK` (2), **ending CR CR**, after the key was injected; `=ERR2` for `9` | receipt (firm) | **never** |
| `NAME_Q`, `INF1_Q`, `INF2_Q`, `INFO_Q`, `CLSS_Q` | `%1NAME ?` … `%1CLSS ?` | text (1): the device name or `AWOL`, `AWOL VISION`, the stored product name (`LTV-3500Pro` on the unit, UNIT), `Tri-Chroma Laser`, `CLASS2` | identity strings | once |
| `SVER_Q` | `%2SVER ?` | `%2SVER=V1.00.1A.20250506.<dlp>.<mcu>` (2) | the firmware | once |
| `POWR_OFF_FULL` | `%1POWR 0` | `%1POWR=OK` (1), then a full Android shutdown | receipt | **never**; only when `POWER_OFF_PATH` = `shutdown` |
| `SRCH` (UDP) | `%2SRCH` + CR, broadcast to 4352 | `%2ACKN=<MAC>`, upper case, no terminator, to port 4352 | who answers, and their wired MAC | — |

The firmware sends `ERR3` only for `INPT ?` and `ERR2` only for `RCNC 9`;
`ERR1`–`ERR4` are still parsed: `ERR3` elsewhere is "not now", `ERR4` is
logged as a projector fault, `ERR1`/`ERR2` end the job failed.

### 5.3 The 4660 link and frames

| Step | Action | Deadline | Outcomes |
| --- | --- | --- | --- |
| open | connect to port 4660 with `nodelay` (no greeting, `08` R3.3); the accept loop sleeps 100 ms after each accept | `CONNECT_MS`; `PROBE_CONNECT_MS` (1.5 s) for a probe | `connected`; as §5.1 step 1 |
| send | one frame in one `Write`; nothing else until its reply or deadline | — | — |
| reply | one line: `k01y` (ack) or `k01n` (nak), CR | `K01_REPLY_MS` (3 s); `KEY_REPLY_MS` for keys | `replied`; `no_reply` (deadline: the link closes itself); `reply_closed` |
| close | after a timeout, an error, an address change, when the projector goes off, at stop | — | — |

v1's frames (each ends in CR; ids as `FP` §3.2):

| Id | Frame | Kind | Reply and order | Confirmed by |
| --- | --- | --- | --- | --- |
| `power_off` | ``k01s`000`` (`k01s`, 0x60, `000`) | toggle | `k01y` **first**, then Android's power key on its own thread (short press: sleep) | two silent contacts (§6.1) |
| `input_hdmi1`, `_hdmi2`, `_hdmi3`, `_av` | `k01sB014`, `k01sB024`, `k01sB034`, `k01sB001` | absolute | `k01y` after the source broadcast, before the switch | PJLink `INPT ?` |
| `key_up`, `_down`, `_left`, `_right`, `_enter` | `k01sU000`–`U004` (Android keys 19–22, 66 ENTER) | key | `k01y` while the key is still in flight | receipt only |
| `key_menu`, `key_back`, `key_settings` | `k01sU006`, `U007` (BACK), `U008` | key | as above | receipt only |
| `vol_up`, `vol_down` | `k01sP201`, `k01sP200` | key (steps) | `k01y` (acknowledgements FW-only until H30) | receipt only; **never** repeated (audio frame only, V52) |
| `mute_key` | `k01sU009` | toggle | `k01y` or `k01n` (FW-only until H31) | receipt only; at most once per request (audio frame only, V52) |

Matching is exact for these rows (`08` R3.1): `k01sU004` followed by LF
matches nothing, so the driver never adds an LF. 4660's ENTER (key 66) is
not PJLink's OK (DPAD_CENTER): the same in most screens, ASSUMED; G1 and G6
compare. **Amended 2026-12-03 (V68):** `key_enter` has a second use, the OK of the off's
confirmation (`power_off_ok`): once per off, only after `power_off`'s `k01y` and an `ERR3` read, because
on the unit (UNIT, H7) it acts on the projector's power-off dialog and would press OK on whatever Android
screen was in front if sent blind; the order `Power_Off`, then OK 1.5 s later on the same link, was
acknowledged both times and ended the countdown at once.

### 5.4 What `08` settled, and what is still pending

| Value | Now | Was | Still pending |
| --- | --- | --- | --- |
| 4660 query frames | none exist | expected seven | — (H1 may confirm a guess gets no reply) |
| 4660 volume set, mute on/off | stubs, no reply: never sent | absolute volume, discrete mute | — |
| 4660 volume steps and the mute key | built, dormant until the audio gate (V52); acknowledgements FW-only | never sent | H30, H31, K19 |
| UDP search cadence and caps | the ladder and caps of address-follow §6.1 and §7.1, enforced in `listener:search(owner)` | the identity check's one search | K16 (a hard dependency of every search), AFC1 |
| 4660 picture presets | no handler: never sent | ten presets | H22 for the SDR command (out of v1) |
| 4660 key 202 | no reply; ASSUMED no effect: never sent | possible discrete standby | G5 (optional) |
| 4660 matching | pure prefix for value rows; exact rows exact | strict | G6 ran 2026-12-03: a merged or split frame is ignored (UNIT); H5 is moot |
| PJLink reply class | per command (§5.2) | echoed | C4 confirms |
| PJLink reply end | CR; `RCNC` CR CR | CR assumed | C2 confirms |
| PJLink auth | MD5, lower-case seed, no timeout in practice | 30 s timeout | H14 (see Q7) |
| PJLink `INPT` with an unknown valid pair | `OK` and HDMI 1 | ERR2 | — |
| `AVMT ?` | last code set over PJLink, kept across reboots; `11` fresh | stored value | — (G4 and H16 ran 2026-12-03: `11` blanks, `10` restores, and the stored code survives an off and a wake, UNIT) |
| UDP search reply | port 4352, no terminator, upper case | unknown | — (C12 and AFC1 ran 2026-12-03: one `%2ACKN` with the wired MAC per search, UNIT) |
| Notifications | `LKUP` at every network-up, `POWR=1` once per process, `INPT` per broadcast, from ephemeral ports | after boot | — (G7 ran 2026-12-03: `%2POWR=1` and `%2LKUP=<MAC>` 25.6 s after each wake, `%2INPT=<n>` at each change, nothing at the off, UNIT) |
| Input notifications after PJLink is switched on in the menu | only after the next reboot | — | — |
| What the ports show in standby | silent: refused for about 5 s, then no ping, ARP or port for 3 minutes (UNIT, H7, 2026-12-03) | — | — |
| Whether the remote's standby and 4660's are the same | yes: the same power-off dialog (PJLink reads `ERR3` while it is up), a 23 s countdown, and an OK ends it at once (UNIT, H7, V68) | — | — |
| Wake-on-LAN from each off | wakes the unit from the remote's off, 4660 `Power_Off` and `%1POWR 0` alike (UNIT, nine wakes: ping at 17.6 to 20.6 s, PJLink at 41.2 to 42.6 s) | — | — |
| SVER's last two fields | — | — | C3 |

### 5.5 Wake-on-LAN

`C4:SendWOL(mac, port)` (API `32_serial_network_device/_22-SendWOL.md`): a
broadcast magic packet, no confirmation, local network only, "does not work
over WiFi". A round sends one packet per port of `WOL_PORTS` (9 and 7: the
card ignores the port, `03` §10.1; a firmware filter might not, ASSUMED).
`WOL_BURST` (3) rounds `WOL_BURST_GAP_MS` (500) apart, then one round every
`WOL_REPEAT_MS` (2000) until a server answers or `WAKE_WINDOW_MS` ends.
Confirmed only by a server answering. The 4660 app re-arms Ethernet
Wake-on-LAN at every boot and connectivity change (`08` R3.4). A packet to a
projector that is on is ignored (UNIT, C7, 2026-12-03: nothing happens). Never two bursts; a new burst
only for a new Control4 `ON` after a failed one.

### 5.6 UDP 4352

In (the listener, `LISTEN_UDP`, no delimiter): `%2LKUP=<MAC>` at every
network-up of the projector, `%2POWR=1` once per process life, `%2INPT=3x`
per input-change broadcast with no de-duplication, each + CR from an
ephemeral port to the remote IP's port 4352; `%2ACKN=<MAC>` with no
terminator, to port 4352, in answer to a search (`08` R2.4). Never
`%2POWR=0`. Each becomes a read, never a state (`EP` rule 12). A resume from
standby may send nothing (no new process, perhaps no network change: H7,
G7), so the probe, not a datagram, ends a wake.

Out: `%2SRCH` + CR by `C4:SendBroadcast(payload, 4352)` on Find Projector,
and at most once per `SRCH_MIN_GAP_MS` (5 min) for the identity check
(V16). The reply comes to the listener's port whatever the source port, so
OS 3.x's ephemeral source port (the argument is 4.0+, API `32/_18`) does not
matter.

**Amended 2026-12-03 (V46, V50).** The searches follow the ladder and the caps of
address-follow §6.1 and §7.1, enforced in `listener:search(owner)`; an `LKUP` or
`ACKN` from another address that carries the MAC in use, or that comes to an
armed device, is a **candidate**; K16 is a hard dependency of every search (if it
fails, the ladder and T2 to T5 are off and discovery rests on the passive
`%2LKUP`).

### 5.7 Idempotency and what counts as confirmed

| Command | Server | Kind | Confirmed by | After its bytes were written |
| --- | --- | --- | --- | --- |
| every query | PJLink | read | the reply | retried once, new connection (queue) |
| `INPT 3x`, 4660 input | both | absolute | `INPT ?` equals it after `INPUT_SETTLE_MS` | re-sent only after a read-back disagrees, ≤ `INPUT_TRIES` in `INPUT_WINDOW_MS` (`inputs`) |
| `AVMT 11`/`10` | PJLink | absolute | `AVMT ?` equals it (stored value) | re-sent once if the read-back disagrees (`picture`) |
| volume step (4660 `P201`, `P200`) | 4660 | key | `k01y` (accepted) | **never** repeated; a run or ramp is bounded (audio frame only, V52) |
| `AVMT 21`/`20` (mute) | PJLink | absolute | `AVMT ?` equals it: the stored value, accepted with `stored`, never landed | re-sent once if the read-back disagrees (`volume`, through `avmt`) |
| 4660 mute key `U009` | 4660 | toggle | `k01y` (accepted) | **never** |
| `RCNC n`; 4660 keys | both | key | `OK`/`k01y` (accepted) | **never** |
| 4660 `power_off` | 4660 | toggle | two silent contacts | **never** (a second press may turn it back on, `EP` P16); a new attempt only for a new Control4 `OFF`, after a fresh answer |
| `POWR 0` | PJLink | one-way | two silent contacts | never (the next Control4 `OFF` may send it again: harmless) |
| Wake-on-LAN | UDP | harmless when on | a server answering | repeated in the bounded burst |
| `%2SRCH` | UDP | read, network-wide | `ACKN` | rate-capped |

Fallback to the other server happens only when nothing was written (§4.7).
For a 4660 frame, a missing ACK never means "not executed": the ACK comes
before the effect, and a lost ACK may follow an executed command (`08`
R3.2).

---

## 6. State machines

### 6.1 Power

Observed states (internal name, Composer word): **UNKNOWN** (Unknown),
**OFF** (Off), **WAKING** (Waking), **BOOTING** (Starting), **ON** (On),
**SHUTTING_DOWN** (Turning Off), **UNREACHABLE** (Not Answering). The desired
state (`on`, `off`, none) and the **intent** (a running Control4 command with
its deadline) are kept apart from it (`EP` rule 2).

Evidence (§4.1): **answer**, **up**, **refused**, **silent**. "Silence
confirmed" means two `silent` contacts at least `CONFIRM_SILENCE_MS` apart
with no answer or up between; if H7 shows that standby refuses instead,
`STANDBY_LOOKS` = `refused` makes two `refused` contacts count the same.
"Ready" means a PJLink `answer` (or, while PJLink is unusable for a reason of
§6.2, a 4660 `answer`) and `BOOT_SETTLE_MS` since the first `up`.

| From | Event | Guard | To | Actions | Control4 is told |
| --- | --- | --- | --- | --- | --- |
| UNKNOWN | start (`pw:start`) | — | UNKNOWN | one `input_read`, one probe; no command | — |
| UNKNOWN | answer or up | — | ON when PJLink answered, with no settle wait; else BOOTING | `identity:check`; the identity strings at the first PJLink answer | proxy `ON` and `INPUT_CHANGED` once; events only if `awol.seen` said otherwise (`EC` L12, L14), and Turned On Outside Control4 only if no `awol.intent` was found at start |
| UNKNOWN | silence confirmed | — | OFF | — | proxy `OFF` once; event as above |
| UNKNOWN | Control4 `ON` or `OFF` | — | UNKNOWN | the intent waits for the first read, its deadline running; then as from the state found | — |
| UNKNOWN, OFF, BOOTING | refused on both servers beyond `BOOT_WINDOW_MS`, with `STANDBY_LOOKS` = `silent` | — | UNREACHABLE | backoff polling | Status, Attention |
| OFF | Control4 `ON` | address, MAC, identity not held, not V31's guard | WAKING | `wol:start`; a read every `POLL_TRANSITION_MS`, PJLink's `INPT ?` and the 4660 probe in turn (V68, item 5); deadline `WAKE_WINDOW_MS` | Status "Waking …" |
| OFF | Control4 `ON` | no MAC, no address, or held; or V31's guard | OFF | outcome refused with the reason | Power On Failed for a fault (`no_mac`, `no_address`, `identity_held`), none for the guard (`startup_guard`); Last Action |
| OFF | answer or up, no intent | — | BOOTING (outside) | `identity:check` | proxy `ON` |
| WAKING | answer or up, from either server (the first wins, V68) | — | BOOTING | `wol:stop`; `identity:check` | proxy `ON` |
| WAKING | `WAKE_WINDOW_MS` ends | — | OFF | `wol:stop`; outcome failed `no_answer`; a boot within `LATE_ADOPT_MS` is adopted: it applies the asked input with no second record | Power On Failed; Last Action with the likely causes (`EP` S2, N3, N7) |
| WAKING | Control4 `OFF` | — | OFF | `wol:stop`; the `ON` superseded; the `OFF`'s record comes later: when a boot within `LATE_ADOPT_MS` is put back off once ready (`silence`, `EC` R8), or at `LATE_ADOPT_MS` (`stayed_off`) | Last Action "On cancelled by Off" |
| BOOTING | ready | — | ON | with an intent: `picture:after_power_on`, then `inputs:apply`; with desired off: the off sequence | event Powered On (and Turned On Outside Control4 without an intent); `INPUT_CHANGED` after the read-back |
| BOOTING | `BOOT_WINDOW_MS` ends with 4660 up and PJLink never answering | — | ON (`ready_4660`) | as ready | as ready |
| BOOTING | silence confirmed | — | OFF | — | proxy `OFF` (turned off again, `EP` R3) |
| ON | Control4 `OFF` | a reply line within `FRESH_READ_MS` (else up to two `input_read`s first), identity not held | SHUTTING_DOWN | the off path (§6.6) | Status "Turning off …" |
| ON | Control4 `OFF` | the off path's server unusable | ON | outcome failed with the reason; no switch to the other path (a different meaning, `EP` rule 9) | Power Off Failed |
| ON | Control4 `OFF` | no reply line after the two reads (PJLink held, switched off, or asking a password) | ON | outcome failed `no_fresh_answer`; the standby toggle is never sent without a fresh answer, and the path is never switched to the shutdown (the coordinator's decision) | Power Off Failed |
| ON | silence confirmed, no intent | — | OFF | `transport:k01_close` | proxy `OFF`; events Powered Off, Turned Off Outside Control4 |
| ON | Control4 `ON` | — | ON | `inputs:apply` when an input came | — |
| SHUTTING_DOWN | the off failed with `written = false` | — | ON | one more attempt allowed (nothing reached the projector) | — |
| SHUTTING_DOWN | the off answered `nak`, `no_reply` or `reply_timeout` | — | SHUTTING_DOWN | watch for silence; **no** second off | — |
| SHUTTING_DOWN | the standby `Power_Off` acknowledged (`k01y`), `OFF_CONFIRM_OK` true (V68) | `OFF_CONFIRM_READ_MS` passed, the intent still that off, no newer command, one fresh `INPT ?` answers `ERR3` | SHUTTING_DOWN | one `k01sU004` on the 4660 link (`power_off_ok`), once per off, never repeated, never retried, never on PJLink; part of the same request: no record of its own, `OFF_WINDOW_MS` not restarted; any other answer sends nothing and the countdown finishes the off | — |
| SHUTTING_DOWN | silence confirmed, `OFF_MIN_HOLD_MS` passed | — | OFF | `transport:k01_close` | proxy `OFF`; event Powered Off; outcome landed |
| SHUTTING_DOWN | `OFF_WINDOW_MS` ends, still answering | — | ON | outcome failed; **no** retry | Power Off Failed: "still answering 60 s after the off; not repeated" |
| SHUTTING_DOWN | Control4 `ON` | — | SHUTTING_DOWN | desired on; at OFF the wake sequence starts (`EC` R7) | Status "Turning off; will wake again" |
| SHUTTING_DOWN | Control4 `OFF` | — | SHUTTING_DOWN | joins the running off: no second record and **nothing written again**, even when the first off's acknowledgement is late (the standby is a toggle) | — |
| SHUTTING_DOWN | refused contacts after a written off, with `STANDBY_LOOKS` = `silent` | — | UNREACHABLE | outcome failed `refusing` | Power Off Failed |
| UNREACHABLE | answer or up | — | ON or BOOTING | `identity:check` | as from OFF |
| UNREACHABLE | silence confirmed | — | OFF | — | proxy `OFF` |
| UNREACHABLE | Control4 `ON` | address, MAC, identity not held, not V31's guard | WAKING | as from OFF: `wol:start`; a read every `POLL_TRANSITION_MS` (PJLink and the probe in turn); deadline `WAKE_WINDOW_MS` (Not Answering is a port that refuses or flaps, not proof that the projector is awake, so the wake is the right thing to try) | Status "Waking …"; a refusal as from OFF when there is no MAC, no address, the identity is held or the guard applies |
| UNREACHABLE | Control4 `OFF` | — | UNREACHABLE | nothing is sent: outcome **failed** `not_answering` ("the projector is not answering") with the likely causes; **not** "already off", because a port that refuses is no evidence of off and telling Control4 the projector is off when it may be showing a picture would break "notify the truth only" (AC7, D1); polling continues and confirmed silence still ends in OFF with the proxy `OFF` | Power Off Failed; Last Action |
| any | identity mismatch | — | (kept) | the queue refuses state-changing jobs | Attention; Needs Attention |
| any | address cleared | — | UNKNOWN | queue cleared with its reason; binding offline | Status "No address" |

An `ON` sequence lands when the projector is ready and, if an input was
asked, the input is confirmed; **Power On Failed** fires when either part
fails. A sequence interrupted by an update resumes at late init with
`DIT_UPDATING` until its deadline (V20); one interrupted by a Director start
is dropped with Last Action (`dropped_at_start`). After an update or a
Director start during WAKING or BOOTING, **Powered On fires when the
projector becomes ready**: `awol.seen` holds `off` for both states (§3.11);
Turned On Outside Control4 joins it only when no `awol.intent` was found at
start (none persisted means no Control4 `ON` was running).

**Polling** (§6.4 values): **amended 2026-12-03 (V68, item 5):** in UNKNOWN, OFF,
WAKING and UNREACHABLE each poll alternates PJLink's `INPT ?` (while PJLink is
usable and not refusing) and the 4660 probe, "up" or an answer from either
ending the state; the rest as written. OFF, one read every
`POLL_OFF_MS`; WAKING, BOOTING, SHUTTING_DOWN, every `POLL_TRANSITION_MS` (in
BOOTING and SHUTTING_DOWN a probe while the link is closed, a PJLink `input_read` once it is open); ON,
one `input_read` every `POLL_ON_MS`, and when PJLink is not usable a 4660
probe instead (the link open and a connect accepted is all 4660 can tell);
UNREACHABLE, from `POLL_BACKOFF_MS` doubling to `POLL_BACKOFF_MAX_MS`; a
hint polls at once (rate-capped).

**Amended 2026-12-03 (V33, V38 to V42, V47; power-timing §10.4).** The rows
below replace "WAKING answer or up", "OFF answer or up, no intent", "UNREACHABLE
answer or up", "BOOTING ready" and "BOOTING `BOOT_WINDOW_MS` ends…" **only where
they name what Control4 is told**; the rest of the table stands. Ready is the
rule of §4.20.

| From | Event | Guard | To | Actions | Control4 is told |
| --- | --- | --- | --- | --- | --- |
| WAKING (or OFF, UNREACHABLE with a Control4 `on` intent) | answer or up | a Control4 `on` intent and `Power On Delay (s)` above 0 (PT3) | BOOTING | marks `up`; `wol:stop`; `identity:check`; the `report` timer armed for the delay | Status "Projector starting; Control4 told it is on at hh:mm:ss"; **no proxy `ON` yet**; Power State `Starting` and `IS_ON` 1 as v1 |
| WAKING, OFF, UNREACHABLE | answer or up | delay 0, no intent, an outside boot, a late adoption, or `told` already `ON` | BOOTING | as v1 | proxy `ON` and `IS_ON` 1 now, as v1 |
| UNKNOWN | answer or up | — | ON (found) when PJLink answered, else BOOTING | as v1; no report timer (PT3) | proxy `ON` at once; Powered On at ready for a BOOTING found |
| BOOTING | the first PJLink reply | — | BOOTING | mark `pjlink` | — |
| BOOTING | `INPT ?` `31` to `34`, `TVAPP_CONFIRMS` times in a row | — | BOOTING, or ON when `TVAPP_EVIDENCE` | mark `tvapp`; with evidence, ready (`evidence`) | as ready |
| BOOTING | `BOOT_SETTLE_MS` since the first contact | a PJLink answer since then | ON (ready, `settle`) | mark `ready` | Powered On (and Turned On Outside Control4); **not** the proxy `ON` while a hold is pending |
| BOOTING | PJLink unusable, 4660 up, `BOOT_SETTLE_MS` since the first up; or `BOOT_WINDOW_MS` ends with 4660 up and PJLink never answering | — | ON (ready, `k01_settle` or `ready_4660`) | mark `ready` | as above |
| BOOTING or ON | the `report` timer ends | a contact within `FRESH_READ_MS` (else one refresh read first); observed BOOTING or ON; the last command not an `OFF` | (same) | mark `told`; `on_state(obs, obs, { reason = "report_released", proxy = "ON" })`; a landed `ON` record waiting for it ends | proxy `ON`, then `INPUT_CHANGED` if one waited |
| BOOTING or ON | the observed state leaves BOOTING and ON; a Control4 `OFF` received; stop | a hold pending | as v1 | `report` and its refresh read cancelled (TR2) | nothing about on |
| ON | ready, an `ON` with an input | — | ON | `picture:after_power_on`, then `inputs:apply("power")` with the profile of §4.10 | — |

An `ON` ends **landed** at the last of ready, the input step and the release;
**accepted** and **failed** (`input_reverted` included) at once. After a
cancelled hold the proxy `OFF` follows v1's dedupe on `told` (V40). A follow
that keeps WAKING or BOOTING keeps the hold, the stage marks and the
Wake-on-LAN time base (V47); a dealer edit, a clear or a click sends the state to
UNKNOWN and cancels a hold.

### 6.2 Server health

| Server | State | Entered by | Left by | Usable |
| --- | --- | --- | --- | --- |
| both | `unknown` | start, address change | any outcome | yes |
| both | `ok` | an `answer` | any failure below | yes |
| PJLink | `busy` | one `busy` | an answer | yes (`busy` once more starts the rest) |
| PJLink | (occupied) | one of the driver's own exchanges has waited `GREETING_SLOW_MS` for its greeting | that exchange's end | no (`pjlink_slow`); the state shown stays as it was |
| PJLink | `resting` | `PJLINK_BUSY_LIMIT` busy in a row; rest `PJLINK_REST_MS`, doubling to `PJLINK_REST_MAX_MS` | the rest's end (then one try) | no |
| PJLink | `off` | refused while 4660 answers, beyond `BOOT_WINDOW_MS` (`EP` S1) | an answer; one try every `PJLINK_OFF_RETRY_MS` | no |
| PJLink | `auth_required` / `auth_rejected` | the greeting asks, no password / `ERRA` | `password_changed()` | no |
| PJLink | `not_pjlink` | a greeting that is not PJLink's | address change | no |
| both | `refused` / `silent` | that outcome | any answer | yes (the power machine decides what it means) |
| 4660 | `mute` | `K01_MUTE_LIMIT` (3) `no_reply` in a row to v1's frames, which always answer, over at least `K01_MUTE_SPAN_MS` (`EP` P12) | an answer; one frame is let through every `K01_MUTE_RETRY_MS`, without which mute could never end | no (except that frame) |

Outcomes that leave health as it is: on PJLink `greeting_closed`,
`no_reply`, `reply_timeout`, `reply_closed`, `overflow`, `error`,
`cancelled`; on 4660 `connected` (it only marks 4660 up), `reply_closed`,
`overflow`, `error`, `cancelled` (a `no_reply` counts toward `mute`); and
`resting` or `unusable`, which were not attempted. Each health state carries
its reason key: `not_contacted`, `answered`, `pjlink_held`, `pjlink_off`,
`pjlink_password_required`, `pjlink_password_rejected`, `not_pjlink`,
`refused`, `unreachable`, `k01_mute`.

**Amended 2026-12-03 (V46, V53).** `tr:pjlink_at` keeps a small per-host table
of busy rests (cleared after `VERIFY_MS`) that never touches the table above.
The `no_reply` of the new 4660 frames (volume steps, the mute key) is counted
apart and does not feed `K01_MUTE_LIMIT` while
`K01_AUDIO_COUNTS_TOWARD_MUTE` is false (ARA4).

**Busy and hung told apart**: PJLink `busy` while 4660 answers is another
client (`EP` T1); PJLink `busy` and 4660 `mute` together, three times over
more than a minute, is a hung Android (`EP` P12): Attention "the projector's
software is not responding".

### 6.3 Command lifecycle

`received` → `refused` (with the reason) | `queued` → `superseded` |
`expired` | `in flight` → `receipt` (a reply) or `failed` (no route, `nak`,
`ERR1`/`ERR2`, a write with no reply) → for absolute commands `confirming`
(the read-back) → `landed` | `failed`; for keys the receipt ends as
`accepted`. Power commands are the sequences of §6.1. Each end produces one
outcome record (§4.15).

### 6.4 Constants and switches (`config.lua`)

| Name | Default | Tuned or settled by |
| --- | --- | --- |
| `CONNECT_MS` | 3000 | K14, C14 |
| `PROBE_CONNECT_MS` | 1500 | HOUSE (`bridge/sweep.lua`: 1.5 s on this LAN) |
| `GREETING_MS` | 3000 | measured 2026-12-03 (B2: an idle unit greets in 0.01 s; B1: 13.0 s and 27.5 s while the stock driver held the thread) |
| `GREETING_SLOW_MS` | 500 | measured 2026-12-03 (as `GREETING_MS`) |
| `REPLY_MS` | 5000 | C14 |
| `KEY_REPLY_MS` | 5000 | G1 (`FP` `ui_busy`) |
| `K01_REPLY_MS` | 3000 | G6 |
| `PJLINK_BUSY_LIMIT`, `PJLINK_REST_MS`, `PJLINK_REST_MAX_MS` | 2, 30000, 300000 | `EP` §7 |
| `PJLINK_OFF_RETRY_MS` | 300000 | `EP` S1 |
| `K01_MUTE_LIMIT`, `K01_MUTE_SPAN_MS`, `K01_MUTE_RETRY_MS` | 3, 60000, 60000 | `EP` P12 |
| `POLL_ON_MS`, `POLL_OFF_MS`, `POLL_TRANSITION_MS` | 30000, 60000, 2000 | `EP` §7; H7 (unchanged by the session, V68) |
| `POLL_BACKOFF_MS`, `POLL_BACKOFF_MAX_MS` | 60000, 300000 | `EP` P12 |
| `CONFIRM_SILENCE_MS` | 5000 | measured 2026-12-03 (H7: refused for about 5 s, then silent; kept) |
| `STANDBY_LOOKS` | `silent` (or `refused`) | measured 2026-12-03 (H7: no ping, ARP or port from about 5 s after the off, for 3 minutes) |
| `FRESH_READ_MS` | 3000 | `EP` §7 |
| `WOL_PORTS` | `{ 9, 7 }` | measured 2026-12-03 (H7: this burst woke the unit from all three offs; a dev build may use the live fake's port, `FP` §7.2) |
| `WOL_BURST`, `WOL_BURST_GAP_MS`, `WOL_REPEAT_MS` | 3, 500, 2000 | `EP` §7 |
| `WAKE_WINDOW_MS`, `BOOT_WINDOW_MS` | 120000, 120000 | measured 2026-12-03 (H7, PTH2: PJLink answered 41.2 to 42.6 s after the wake in nine wakes and a ping 17.6 to 20.6 s; 180000 before the session; DOC said about 90 s to controllable, `01` §3) |
| `BOOT_SETTLE_MS` | 1000 | **measured 2026-12-03, set by V68** (it was 5000: the four earliest-set boots landed at L = 0 s; V41's rule would have kept 5000). Rule and sources: H7, H15 (SPEC: about 10 s unreliable after power-on, `03` §3.5; the read-back covers the rest) and PTH2 by the rule of V41 (counted from the first contact; raised only under outcome (ii)) |
| `LATE_ADOPT_MS` | 300000 | — |
| `INPUT_SETTLE_MS`, `INPUT_TRIES`, `INPUT_WINDOW_MS` | 2000, 3, 30000 | H15, G2; `INPUT_SETTLE_MS` measured 2026-12-03 (the read-back agreed at 2.1 to 2.3 s), the others unchanged |
| `OFF_MIN_HOLD_MS`, `OFF_WINDOW_MS` | 5000, 60000 | measured 2026-12-03 (H7: the unit is off about 6 s after the key with the OK, 23 s without; both kept) |
| `OFF_CONFIRM_OK`, `OFF_CONFIRM_READ_MS` | true, 1000 | H7 and the owner's own idea, measured 2026-12-03 (V68: `Power_Off` then OK ended the dialog's countdown, the ports closed 5.6 s after the key; the OK goes only after one fresh `INPT ?` answers `ERR3`). **The switch is measured; the 1000 is not:** the session pressed the OK 1.5 s after the key, and the driver reads at 1 s after the acknowledgement and presses a moment later (about 1.0 to 1.1 s), a delay nobody tried; composer-checklist step 49 compares the two on the controller |
| `KEY_REPEAT_MS`, `KEY_HOLD_MAX_MS` | 250, 10000 | G1 |
| `HINTS_PER_MIN`, `LISTEN_RETRY_MS`, `SRCH_MIN_GAP_MS` | 10, 3600000, 300000 | K9, C12 (`SRCH_MIN_GAP_MS` keeps v1's meaning: the identity check's own search, on top of `listener:search`'s gap, V46) |
| `IDENTITY_REPORT_MS` | 3000 | C12, H2 (the reply has no delay, `08` R2.4) |
| `STARTUP_REPLAY_MS` | 30000 | K10 (parked) |
| `DEBUG_HOURS` | 8 | house convention |
| `HISTORY_MAX` | 50 | — (the surface's record history, §4.15) (address records are outside it, V37) |
| `POWER_OFF_PATH` | `standby` (or `shutdown`) | measured 2026-12-03 (H7, §6.6, V68: the standby with the confirming OK; `shutdown` stays selectable) |
| `K01_KEEP` | true | measured 2026-12-03 (H21: a kept link stays open 5 minutes idle and an unmatched line on it changes nothing; V6) |
| `CLOSE_FROM_TIMER` | false | K14 |
| `LISTEN_UDP` | true | K9, G7 (V18) and `SHARE_UDP` below (V49) |
| `UNBLANK_ON_POWER_ON` | true | H16 (measured 2026-12-03: the stored blank survives an off), owner Q3 (**answered yes, about 09:25 EST, V68, §13.1a**: a picture left blanked is shown again at a Control4 power-on; his reply 9 of the first list had been a reading) |
| `GUARD_STARTUP_ON` | true | owner Q5 (his answer 4), K10 (V31) (the owner's, V45; K10 may retire it, with him told first) |
| `ROUTES` | §4.5 | V7's checks plus the four audio routes of §4.5 |
| `TVAPP_EVIDENCE`, `TVAPP_CONFIRMS` | false, 2 | PTH2 (V41; measured 2026-12-03: no boot needed the evidence, false kept) |
| `INPUT_AFTER_READY_MS` | 0 | PTH2, measured 2026-12-03 (V68; it was 1000) |
| `INPUT_TRIES_ON`, `INPUT_WINDOW_ON_MS` | 12, 60000 from the first set | PTH2, kept (power-timing §7.4: W = 2.3 s, at most 45 s) |
| `INPUT_RETRY_GAP_MS` | 5000, above the time a switch from the home screen takes | H15, PTH2, kept (T = 2.3 s, at most 4 s) |
| `INPUT_HOLD_MS` | 3000 (0 = off) | PTH2, kept (R = 0: no revert in 15 s after any landing); Q17 does not arise |
| `REPORT_DELAY_MAX_S`, `INPUT_DELAY_MAX_S` | 120, 60 | the XML ranges, frozen at the first install; **PTK1** (its longest N is 90, so a maximum above what passed would be unmeasured) and **PTH2** (the measured boot and landing times: is 60 s of input delay ever too little?) may still change them before it, and the settling PR re-confirms them (V39); **re-confirmed 2026-12-03 (V68)**: PTH2's boots (PJLink at 41 to 43 s, an input landed in 2.3 s) give no reason to change either, PTK1 may still change the first |
| `ADDRESS_ADOPT`, `ADDRESS_FOLLOW` | false, false | K3b, K3d, K3e, K16 (V46) |
| `MEASURED_OS` | `{}`, then `{ "3.4.3" }` after K3b on both probe shapes | K3b (V48) |
| `SHARE_UDP` | false | K8, K9a, AFK1 (V49) |
| `REVERT_MS` | 0 (at most 30000 if K3e shows a revert) | K3e |
| `WRITE_SURVIVES` | true | K3c, K3r |
| `DISCOVER_LADDER_MS`, `DISCOVER_REPEAT_MS` | `{ 5000, 60000, 120000, 300000, 600000 }`, 900000 | address-follow §6.1 |
| `SEARCH_WINDOW_MS` | 5000 | AFC1 |
| `FOLLOW_WAKE_SEARCH_MS` | `{ 30000, 100000 }` | AFH1 |
| `FOLLOW_SEARCH_GAP_MS`, `SEARCHES_PER_HOUR`, `LKUP_ANY_PER_MIN` | 60000, 12, 6 | AF11 |
| `SUBNET_PREFIX`, `ADOPT_MODELS` | 24, `{ "LTV-3500Pro" }` | AF20, AQ1 |
| `VERIFY_MS`, `VERIFY_RETRY_MS`, `VERIFY_PER_HOUR` | 120000, `{ 10000, 30000, 90000 }`, 6 windows | AF11 |
| `CANDIDATES_MAX`, `LISTED_MAX` | 3, 8 | AF11 |
| `ARP_LAG_MS` | 1000 (1.5 times the lag K3b measures; above 4000 means outcome (d): no automatic move) | K3b |
| `CONFIRM_MS`, `CONFIRM_READS_MS`, `WRITE_READBACK_MS` | 10000, `{ 0, 1000, 3000, 6000 }`, 2000 | K3b |
| `REJECT_MS`, `OFFER_MS`, `CANDIDATE_KEEP_MS` | 600000, 600000, 120000 | AF11, AF14 |
| `SETTLE_MAX_MS`, `QUIET_MAX_MS`, `EDIT_SETTLE_MS`, `SYNC_MS` | 30000, 10000, 2000, 30000 | AF2, AF26 |
| `ADDRESS_HISTORY_MAX` | 10 | — |
| `FOLLOW_MAX_PER_HOUR`, `FOLLOW_MAX_PER_DAY` | 3, 6 | AF11 |
| `FORWARD_PER_MIN`, `WHO_WAIT_MS`, `SUB_REFRESH_MS` | 60, 3000, 300000 | K8, AFK1 |
| `HUB_RETRY_MS` | `{ 2000, 10000, 60000 }` | K9b |
| `AUDIO_FRAME` | false (mirrors the XML's `has_audio`; the ledger spec pairs them) | the gate (V51); K13, K19 and H31 have not run and the house receiver owns volume, so false in the first beta (V68) |
| `AUDIO_DISCRETE_MUTE` | true (false if K19 picks toggle only) | K19 |
| `VOL_REPEAT_MS` | 250 (proposed; H30 sets it, never below 200 with the slider) | H30 |
| `VOL_BURST_MS` | 1000 (proposed; above the slider's default 750 ms) | K19 |
| `VOL_HOLD_MAX_MS`, `VOL_HOLD_MAX_STEPS` | 2000, 8 (provisional) | K19 |
| `K01_AUDIO_COUNTS_TOWARD_MUTE` | false | H30, H31 |

**Amended 2026-12-03 (V38 to V46, V51).** Every new row above is a `-- pending`
line of `config.lua` with its check, and `config.lua` stays immutable (a runtime
"off" is module state). An `ON` intent's span is WAKE + BOOT + the report delay +
`INPUT_AFTER_READY_MS` + the input delay + `INPUT_WINDOW_ON_MS` + `INPUT_HOLD_MS`,
at most about 604 s, under `store.MAX_INTENT_S` (3600). There is no `SIGNAL_*`
constant (PT9). `INPUT_TRIES`, `INPUT_WINDOW_MS`, `INPUT_SETTLE_MS`,
`WAKE_WINDOW_MS`, `BOOT_WINDOW_MS`, `POLL_*` and `FRESH_READ_MS` are unchanged;
`LISTEN_UDP`, `HINTS_PER_MIN`, `LISTEN_RETRY_MS`, `STARTUP_REPLAY_MS`,
`POWER_OFF_PATH` (`standby`, H7), `K01_KEEP` and all the deadlines are unchanged
and recorded. The values the hardware session sets, in one pull request:
`ARP_LAG_MS` and `WRITE_READBACK_MS` (K3b), the audio throttle and ramp numbers
(H30, K19), the input and settle constants (PTH2), `POWER_OFF_PATH` (H7) and the
key list (G1). **Done on 2026-12-03 (V68):** the input and settle constants, the wake and boot windows and
`POWER_OFF_PATH`, in the settling pull request (issue #30); **still waiting:** `ARP_LAG_MS` and
`WRITE_READBACK_MS` (K3b), the audio throttle and ramp numbers (H30 in part, K19) and the key list (G1 in part).

**Amended 2026-12-03 (V68).** The rows marked "measured 2026-12-03" above are
the session's; every other `-- pending` line of `config.lua` keeps its check. An `ON` intent's span is now
WAKE + BOOT + the report delay + `INPUT_AFTER_READY_MS` (0) + the input delay + `INPUT_WINDOW_ON_MS` +
`INPUT_HOLD_MS`, at most about 483 s (120 + 120 + 120 + 0 + 60 + 60 + 3), under `store.MAX_INTENT_S`. The two
new rows are the confirming OK's switch and read delay (V68, §4.8); `ROUTES` gains `power_off_ok`.

### 6.5 What Control4 is told, and when

| Message | Sent when | Never |
| --- | --- | --- |
| proxy `ON` | first answer or up after OFF, UNKNOWN or UNREACHABLE (V21; owner Q1), **plus `Power On Delay (s)` when a Control4 `ON` woke the projector (V38)**; at once for a found projector, an outside boot and a late adoption; the first after each runtime start always goes | at the Wake-on-LAN; twice in a row within one runtime start |
| proxy `OFF` | silence confirmed (departure D1); the first after each runtime start always goes | at the off's receipt; twice in a row within one runtime start |
| `INPUT_CHANGED {INPUT = video id}` | a read-back shows an input of §3.4 different from the last sent; once at start; after the `ON` of the same boot (V38, TR4) | on `OK` alone; for Android or "other" |
| `MUTE_CHANGED`, `VOLUME_LEVEL_CHANGED` | `MUTE_CHANGED { output, MUTE }` only after a discrete mute written and read back equal, with `AUDIO_FRAME` true (V52); `VOLUME_LEVEL_CHANGED` never | after the mute key or an outside change |
| `SetBindingStatus(6001)` | `online` after an answer; `offline` when silence is confirmed or the address is cleared | — |
| events | §3.7; 1 to 4 through `why.events`, 5 and 6 through `record.event`, 7 to 10 from the surface | at start unless `awol.seen` differs (`EC` L12); Turned On Outside Control4 at start only without an `awol.intent` found |

### 6.6 The off path: what H7 decides

H7 runs the standby matrix for (a) the remote's power key, (b) 4660
`Power_Off`, (c) PJLink `%1POWR 0`: what the ports show for 3 minutes, then
whether a Wake-on-LAN burst wakes the projector and how long until the ports
answer. H7a looks for a window where the ports answer while the screen is
dark.

| H7 finds | `POWER_OFF_PATH` | `Power Off Method` (V24) | Note |
| --- | --- | --- | --- |
| Wake-on-LAN undoes (b), no dark window | `standby` | shipped only if it undoes (c) too, default `Standby (like the remote)` | fast resume; the toggle guarded by `FRESH_READ_MS` |
| Wake-on-LAN undoes (b), and a dark window exists | `shutdown` if it undoes (c); else `standby` only if H8 shows the key in the window does not light the picture | not shipped | the toggle hazard (`EP` P16) |
| Wake-on-LAN undoes (c) only | `shutdown` | not shipped | AWOL's own pattern (`02`) |
| Wake-on-LAN undoes neither | `standby` (the off works) | not shipped | network power-on is impossible: Power On Failed says so; owner question Q4 (his answer 8: never IR; decided then) |
| (b) is not the same state as (a) | the path whose off Wake-on-LAN undoes; the remote's own off is reported as it is | — | `08` R1.4 assumed them equal |

The choice is a `config.lua` value set before the first install; it is not a
release-1 frame item (it changes no XML) unless the property ships.

**Settled 2026-12-03 (H7, V68).** The matrix ran for all three offs. (a) The remote's power key, (b) 4660
`Power_Off` and (c) `%1POWR 0` each end silent on the network (about 5 s of refused ports, then no ping, ARP
or port for 3 minutes), and Wake-on-LAN woke the unit from each (nine wakes). No dark-but-awake window was
seen: while a power-off dialog is up PJLink answers `ERR3` and the dialog is on the screen. So the first row
of the table applies and `POWER_OFF_PATH` is `standby`. (b) is the remote's own off: it raises the same
power-off dialog, which counts down and turns the unit off 23 s after the key. **The driver confirms the dialog
with one OK** (V68), after which the unit is off about 6 s after the key (ports closed 5.6 s after it in the
test). (c) is an immediate off with no dialog (ports closed 0.3 s after the reply); it stays selectable
(`POWER_OFF_PATH` = `shutdown`) but is not the default: after the first such boot the picture came up
squashed with Zoom Auto (the signal still read 3840 by 2160; re-selecting Auto fixed it), a second one was
normal. The condition for the `Power Off Method` property is met (it undoes both), and V68 does not add it
(V24). The same OK, sent while no dialog is up, would press OK on whatever Android screen is in front: so it
is sent only after a fresh read answers `ERR3`. **That read narrows the risk and does not remove it:** `ERR3`
says an Android screen is in front, and the session saw the same `ERR3` on the dialog and on the Android home
screen, so an `ERR3` does not prove the dialog is up. The residual case is a Control4 Off sent while someone
has the Android home screen in front, where the OK lands on whatever the home screen has selected; it is
accepted (an Off from the home screen is rare, the key is sent once, and nothing else is sent), and
composer-checklist step 49 says what to look at.

---

## 7. Failure and lifecycle behaviour

Every case of the two edge-case notes, by id (§7.1 and §7.2; the cases of
2026-12-03 are indexed in §7.4): A = automatic, O = offered (a click),
F = forbidden without a click. "Where" names the section that implements it.

### 7.1 The projector and the network (`EP`)

| Case | Decision | Where |
| --- | --- | --- |
| A1 new address | A: report; Wake-on-LAN still goes by MAC; after a wake that gets no answer, one search; an `ACKN` with the stored MAC from another address puts "the projector now answers at 10.0.2.161: type it in Connections ▸ Network" in Attention. **Amended 2026-12-03 (V46): A: follow it** under address-follow AF1 to AF14 (the stored projector announces itself or a search finds it; three reads and an ARP table equal to the stored MAC check it; nothing the dealer did stands in the way; measured controller software only); the `moved` Attention item is rewritten and means announced, not verified, held back (§10.6). F: moving it without those checks, or on software K3 has not measured (AF22, AF24) | §4.13, §4.14, §10.3 |
| A2 another device at the address | A: hold every state-changing command, report; reads only | §4.13 (mismatch) |
| A3 same model replaced | A: hold, report. O: Use This Projector | §3.6, §4.13 |
| A4 another AWOL model or line | A: the LTV family (`CLSS ?` = `CLASS2`, `SVER` starting `V1.00.`) is offered Use This Projector; another line is refused with Status (Q9). F: LTV-only commands to it | §4.13, §10.1 |
| A5 two projectors | A: each device keys on its own MAC; the first device binds UDP 4352 and, when `SHARE_UDP` is on (V49), forwards to the others, otherwise the second polls | V18, V49 |
| A6 Ethernet to Wi-Fi | A: ARP shows another MAC while `ACKN` still reports the wired one (the firmware always reports the wired MAC, `08` R2.4): verdict same, Attention "the projector seems to be on Wi-Fi: Wake-on-LAN is not confirmed there". F: replacing the wake MAC | §4.13, §10.3 |
| A7 MAC mismatch | A: hold, each source shown in the MAC Address row. O: Use This Projector | §4.13 |
| A8 first contact | A: learn at the dealer's address. O: MAC Address Override | §4.13 |
| A9 renamed | A: shown in the Projector row. F: keying on it, renaming the device | §10.4 |
| S1 PJLink switched off | A: PJLink health `off`; input and the eight shared keys go to 4660 (same meaning); laser blank, Home and every read-back are lost, so inputs end accepted, not confirmed; Attention names the menu path; one PJLink try every 5 min. The input notifications return only after the projector's next reboot (`08` R2.4) | §6.2, §10.3 |
| S2 Wake-on-LAN off in the menu | A: the burst ends at its window; Power On Failed; Attention. (The 4660 app re-arms Ethernet Wake-on-LAN at each boot, `08` R3.4; H12.) F: endless packets | §6.1 |
| S3 PJLink password | A: MD5 with the property; one `ERRA` stops PJLink until the property changes; 4660 carries what it can. F: advising a factory reset; logging the password or a digest | V22, §6.2 |
| S4 remote IP empty or elsewhere | A: polling is the baseline; when two input changes seen by polls came with no `%2INPT=` datagram while the listener is bound, Attention "instant updates off: set the projector's PJLink remote IP to 10.0.2.10". F: trusting datagrams | §4.14, §10.3 |
| S5 firmware update resets settings | A: the reset switches PJLink off, so it shows in two steps. First S1's signature (PJLink refuses while 4660 answers, beyond `BOOT_WINDOW_MS`): Status `On (PJLink switched off)`, Attention's PJLink item, inputs accepted but not confirmed, laser blank and Home failing with that reason. Then, once the owner switches PJLink on and it answers, the identity strings of that session show `SVER` changed or the name back to `AWOL`: the settings-reset item, Needs Attention, `awol.unsupported` cleared. F: re-applying settings | §4.8, §4.13, §10.3 |
| S6 firmware changes behaviour | A: unsupported marking; same-meaning fallback only. O: none in v1. F: switching the off path by itself | §4.7 |
| S7 factory reset | as S5 without the version change | as S5 |
| P1 on | A: one `input_read` every 30 s | §6.1 |
| P2 remote's standby | A: silence confirmed: OFF, Powered Off, Turned Off Outside Control4. F: waking it again; driving the room | §6.1 |
| P3 full shutdown by another system | as P2; a later failed wake names it among the causes | §10.2 |
| P4 mains cut and back | A: report what is seen (P2, then P8 if it boots). F: waking or switching it off to match Director | §6.1 |
| P5 booting | A: commands wait with deadlines; keys refused ("the projector is starting") | §4.11, §6.1 |
| P6 turning off | A: SHUTTING_DOWN until silence; an `ON` waits for OFF, then wakes | §6.1 |
| P7 Wake-on-LAN while on | A: allowed only when the observed state is stale (harmless: UNIT, C7, 2026-12-03, a wake while on changes nothing). F: a toggle to power on | §5.5 |
| P8 turned on outside Control4 | A: BOOTING (outside), Powered On and Turned On Outside Control4. F: selecting an input, turning a room on or the projector off | §6.1 |
| P9 turned off outside | as P2 | §6.1 |
| P10 auto-off | as P2; the manual advises switching such timers off | §10.5 |
| P11 overheating or a fault | as P2. F: waking it again by itself | §6.1 |
| P12 Android hung | A: PJLink `busy` with 4660 `mute`: Attention, backoff. F: connection storms | §6.2 |
| P13 no MAC | A: `ON` refused with the reason, Attention. O: MAC Address Override | §6.1, §10.3 |
| P14 off while waking | A: the last command wins; the off once the projector is ready | §6.1 |
| P15 on while turning off | A: the wake after OFF | §6.1 |
| P16 dark-but-awake window | A: none seen (H7, 2026-12-03: the off dialog is visible while the ports answer, §6.6); the standby only after a fresh answer. F: the 4660 power key without one | §6.6 |
| T1 another client holds PJLink | A: past `GREETING_SLOW_MS` the first queued input or key (but Home) goes to 4660 beside the waiting exchange (`pjlink_slow`); `busy` after `GREETING_MS`; rest 30 s growing to 5 min; Control Ports and Attention name the likely holders. F: waiting with the connection open; two of the driver's own connections to 4352 | §4.6, §4.7, §5.1, §6.2 |
| T2 the driver wedges PJLink | A: prevented (the line is written in the greeting's callback); if it happens anyway it looks like T1 and is reported the same way, with the restart advice | §4.2, §10.3 |
| T3 commands while Android is busy | A: `KEY_REPLY_MS`; one key in flight; extras dropped with a reason. F: keys pressed by the driver itself | §4.11 |
| T4 `INPT ?` = `ERR3` | A: "Android home or app", never an error, never a trigger | §4.10 |
| T5 `INPT` `OK` before the switch | A: confirmed by read-back | §4.10 |
| T6 two frames in one 4660 segment | A: one frame in flight, `nodelay`, the link closes after any timeout | §4.2, §5.3 |
| T7 no reply to unknown commands | A: unsupported marking after two | §4.7 |
| T8 late reply after a retry | A: keys and offs never retried; a link closes after a timeout | §5.7 |
| T9 the 30 s holds are a client's | H4 and K11 measure | §11.5 |
| T10 non-standard answers | A: tolerant parsing per `08` R2 | §4.3 |
| T11 a kept 4660 connection half-open | A: closed on any error or timeout and reopened | §4.2 |
| T12 both servers at once | A: one queue; one exchange in flight per server and normally one across both, the only exception AC3's (an input or key on 4660 beside a PJLink exchange stuck before its greeting) | §4.7 |
| N1 link drop while on | as P2 and P8, with the identity check after; labelled "not answering" and "answering again" | §6.1, §10.2 |
| N2 ARP expires | A: the MAC is persisted; Wake-on-LAN is a broadcast. F: unicast wake only | §3.11, §5.5 |
| N3 another broadcast domain | A: ARP has no entry after a read: verdict unverified; after a failed wake, Attention "another network segment" | §4.13, §10.3 |
| N4 controller reboot, Director restart, update | A: start silent; read and report. F: re-sending the last state | V20 |
| N5 DHCP lease changes | as A1, A2 | — |
| N6 clocks | F: setting the projector's clock (never-send) | V23 |
| N7 a path that drops the link in standby | as S2 | — |
| N8 broadcast cost | A: bursts and searches capped | §5.5, §5.6 |
| R1 the receiver switches outputs or goes off | A: a different input on a poll: Input Changed. F: power or input commands | §6.1 |
| R2 boots to the Android home | A: inside a Control4 `ON` the input sequence fixes it (**amended 2026-12-03, V42:** up to 12 sets in 60 s from the first set, 5 s apart; a lone `SET_INPUT` keeps 3 tries in 30 s). O: the manual's Default Source step. F: selecting an input outside a sequence | §4.10, §10.5 |
| R3 the remote pressed during a sequence | A: the sequence stops at its first confirmation or its window | §6.1 |
| R4 the stick in the HDMI bay (CEC) | as P8, R1 | — |
| R5 CEC from the projector | O: the manual says CEC off; nothing in the driver | §10.5 |
| R6 laser blank across standby | A: `UNBLANK_ON_POWER_ON` inside a Control4 `ON`; the Picture row says "set", never "observed" (H16: the stored blank survives an off, 2026-12-03) | §4.12 |

### 7.2 Control4 (`EC`)

| Case | Decision | Where |
| --- | --- | --- |
| L1 first add | A: variables at init; rows at late init; with no address the device is **armed** and searches (**amended 2026-12-03, V46:** it adopts the one eligible LTV-3500 Pro when it is the project's only device, and offers otherwise). F: choosing a projector by any other means, any command | §4.18, §10.1 |
| L2 update in place | A: `OnDriverDestroyed` closes every socket and the listener, `tcp_tx.invalidate()`; late init reads once, resumes an interrupted `ON` until its deadline. F: re-sending the last command | V20, §4.18 |
| L3 update adding things | A | §3 |
| L4 capability change | O: only with the reboot named in the deploy brief; avoided by freezing §3.2 | §3.2 |
| L5 proxy or connection change, id renumbering | F, forever | §3 |
| L6 PUC Lua and LuaJIT switch | F: `jit="1"` for good | §3.1 |
| L7 device deleted | A: close and stop. F: any command, a standby above all | §4.18 |
| L8 deleted and added again | O: address it, learn again; the manual says never delete to fix | §10.5 |
| L9 a second projector | A: each device alone; the listener is the first device's, or the hub's with `SHARE_UDP` (V49) | V18 |
| L10 two devices for one projector | A: detection only if K8 shows other devices' addresses; otherwise the manual warns | §11.5 (K8) (AF3's sibling lookups read `C4:GetDevices`; an empty or failed answer is unknown, never "none") |
| L11 added while unreachable | A: slow polling; the MAC at the first answer. O: override. F: a guessed MAC | §4.13 |
| L12 Director restart | A: variables from `awol.seen`; one read; proxy told once; events only for a difference. F: commands at start; an `ON` replay waking the projector (V31) | §6.1, V31 |
| L13 controller reboot | as L12; the persisted MAC makes the first `ON` work | §3.11 |
| L14 controller power loss, projector on | A: Turned On Outside Control4 when `awol.seen` said off, the cause in Last Action (EC Q4). F: switching it off or on | §6.1 |
| L15 project restored | A: the MAC from the MAC Address row when the store came back empty | §3.11 |
| L16 restored on a new controller | A: `GetControllerNetworkAddress()` against `awol.controller`: Attention "set the projector's PJLink remote IP to <new>" | §10.3 |
| L17 OS upgrade to 4.x | A: log the version; nothing in v1 depends on 4.x | V3 |
| L18 dev build to release | A: dev-only rows leave; nothing else depends on them | `SC` §8 |
| N1 address typed | A: one read, identity, MAC, binding status. F: commands before the identity read | §6.1 |
| N2 an address property too | F: a second editable address; a read-only mirror instead | §3.5 |
| N3, N4 address changed | A: `k01_close`, cancel the in-flight exchange, keep the desired state, identity check at the new address before anything. F: queued commands to an unverified address; a follow's own confirmation comes first and state-changing jobs wait for it (AF26, AF27) | §4.18 |
| N5 address cleared | A: stop, clear the queue with its reason, keep the MAC, binding offline; no event. F: Wake-on-LAN without an address; **amended 2026-12-03 (V46, AF4):** a cleared address is the permanent stop: nothing searches or writes until the dealer types an address, or clicks Find Projector and then Use This Address | §4.18 |
| N6 a hostname | A: accepted; `Connect` resolves it (`_3-Connect.md`); `GetDeviceMAC` with a hostname is UNKNOWN (K3) | §4.2 |
| N7 Director connects 6001 by itself | per K1: 6001 declares 4660 only | V4 |
| N8 callback order | A: hints only; every step has its own deadline | §4.2 |
| N9 the connection indicator | A: `SetBindingStatus` (K2) | §6.5 |
| N10 connection events | A: suppressed in the XML | §3.3 |
| N11 another device answers | A: nothing sent. O: Use This Projector | §4.13 |
| N12 the driver moves the address | **A under AF1 to AF14 (V46)**: only after three reads and an ARP confirmation, on measured software. F: on an announcement alone | AF1 to AF14 |
| R1 a source picked | A: §4.19's flow; duplicates fold | §4.19 |
| R2 receiver and projector in either order | A: no dependency on the receiver | — |
| R3 the driver does not answer in time | A: every command ends in an outcome; failures are reported | §1.2 |
| R4 another source in the same room | A: `SET_INPUT` with a read-back; switch only if needed | §4.10 |
| R5 Room Off | A: `OFF` → the off path; `DISCONNECT_OUTPUT` logged only | §4.16 |
| R6 Room Off while waking | A: the off once ready, within `LATE_ADOPT_MS` | §6.1 |
| R7 a source during the shutdown | A: wake after OFF | §6.1 |
| R8 `ON` and `OFF` seconds apart | A: the last command wins; a boot already started is put back off. F: ignoring either | §6.1 |
| R9 Room Off already off | A: if a read answers, the off; else nothing; proxy `OFF` | §6.1 |
| R10 `ON` already on | A: no Wake-on-LAN; the input | §6.1 |
| R11 the remote used | A: own rows, variables, events; truthful proxy messages. F: driving rooms | §6.5 |
| R12 the endpoint of two rooms | A: obey each command. F: pathing logic in the driver | — |
| R13 linked rooms | A: nothing | — |
| R14 a command during a transition | A: queued under the desired state; refused only at its deadline | §6.1 |
| R15 `GET_DEFAULT_INPUT` | A: logged | §4.16 |
| R16 an unknown input id | A: refused with Last Action | §4.16 |
| R17 the receiver rebound | A: the Inputs row from `GetBoundProviderDevice` at late init and at each power-on | §4.18 |
| R18 moved to another room | A: nothing depends on the room | — |
| R19 renamed | F: renaming | — |
| P1–P5 events, variables, conditionals, commands, properties | frozen as §3.5–§3.10; a ledger spec guards them | §11.3 |
| P6 actions | free | §3.6 |
| P7 the proxy's own items | fixed with the proxy (K12) | V2 |
| P8 commands that bypass pathing | none in v1 but keys and blank, whose descriptions say they act on the projector directly | §3.10 |
| P9 a device deleted while programming names it | the manual: never delete to fix | §10.5 |
| P10 the size of v1's set | small: §3.7–§3.10 | V25 |
| M1 both drivers live | A: PJLink `busy` names AWOL's driver among the likely holders; detection of the other device only if K8 allows. F: touching the stock device | §6.2, §9 |
| M2–M4, M7–M9 cutover, going back | O: the Windows session's steps | §9 |
| M5 programming that names the stock device | O: the Windows session re-aims it. F: migration tooling in the driver | §9 |
| M6 `<replaces>` | F, forever | §9 |
| M10 the stock driver updated by Control4 | not possible | — |
| T1 what survives a restart | §3.11; never a desired state to re-apply | §3.11 |
| T2 timers after `OnDriverDestroyed` | `stopped` flags and `tcp_tx.invalidate()` | §4.1 |
| T3 an interrupted Wake-on-LAN | resumed after an update until its deadline; dropped after a Director start | V20 |
| T4, T5 other store shapes | migrate known, ignore unknown, never delete | §4.15 |
| T6 a read right after a write | values kept in memory | §4.15 |
| T7 Debug Mode's automatic Off | deadline persisted, re-armed at late init | V28 |
| T8 polling after a restart | rebuilt at late init | §4.18 |
| T9 variables after a restart | seeded from `awol.seen` | §3.8 |
| X1 where the driver runs | the primary controller | — |
| X2 notifications go to one address | as S4 and L16 | §10.3 |
| X3 another driver holds UDP 4352 | A: polling; Status names it; one bind try an hour; with the hub a second device receives through the first (V49). F: taking the port | V18 |
| X4 two devices of this driver | A: the second polls, or receives through the hub when `SHARE_UDP` is on (V49) | V18 |
| X5 Wake-on-LAN from the primary only | A: a failed wake names the likely causes | §10.2 |
| X6 two Control4 systems on one LAN | per-exchange connections keep both working; the manual warns | §10.5 |
| X7 remote access | nothing special | — |
| X8 IR on a secondary controller | later (V29 note) | — |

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

### 7.4 The cases of 2026-12-03

The three contracts that act over the life of the system enumerated their own
lifecycle cases on both sides, each decided automatic (A), offered (O) or
forbidden without a click (F), as `CLAUDE.md` asks before any automation. They
are **not repeated here**; each is decided in its document, and the rows of
§7.1 and §7.2 above name where one of them changes a row.

| Document | Cases | What they cover |
| --- | --- | --- |
| `power-timing-design.md` §8 | PE1 to PE28 | an empty or non-numeric delay property, a delay changed during a boot, an update that adds the properties, silence or a Room Off during a hold, a Director start, an update or an address change during a hold, a delay longer or shorter than the boot, an outside boot, a late boot, PJLink off, held or password-protected, Default Source on the home screen, another input or `Last Time`, no picture, an input that flips after the landing, a lost set, firmware and factory resets, two devices, a restore, the two boot kinds |
| `address-follow-design.md` §4.1 | DS1 to DS21 | a device with no address: discovery, the one eligible candidate, several, a password, another model, another brand, a forged answer, a projector in standby, a Wi-Fi projector |
| `address-follow-design.md` §4.2 | FW1 to FW30 | a device with an address: a moved projector, a dealer's edit, the old address typed back, a wake across a move, a command in the gap, flapping, the caps |
| `address-follow-design.md` §4.3 | CT1 to CT17 | Control4's side: add, update, restart, restore, delete and add again, the stale copy of a project, a write that does not stick, clearing |
| `address-follow-design.md` §4.4, §9 | MD1 to MD10, FM1 to FM15 | several devices of this driver and the one UDP port; the failure modes |

`edge-cases-projector.md` and `edge-cases-control4.md` carry a top block, amended
class and question tables, and a full new section each (EP §12, EC §14), which
decide or index every case the contracts changed or added (the top block of each
lists the rows). Cases that came with the amendments and have no row in §7.1 or
§7.2 are indexed there and carried here as follows: EP P17, P18, R7 and AU1 to
AU8 (`edge-cases-projector.md` §12.3 and §12.4): P17 and P18 in the UNREACHABLE
rows of §6.1, R7 in PT9 and PT10 (V44), AU1 to AU8 in `av-compliance-review.md`
§5 (V51 to V53).

---

## 8. Control4 guidelines

Each item of [`c4-av-guidelines.md`](c4-av-guidelines.md) A1–A92: how v1
meets it, or why not. **Amended 2026-12-03 (V54): five departures** after the
fold, D1, D2, D3 (narrowed), D4 and AF-D1, for that file's "Departures"
section; the rows below are corrected where the amendments change them, and A91
and A92 are added:

- **D1 (A4, A21): `OFF` follows confirmed silence.** The projector cannot say
  it is off: nothing answers in standby, and nothing tells standby from
  unplugged. The driver sends `OFF` after two silent contacts, the most
  likely truth; Status reads §10.1's `Off since <time>`.
- **D2 (A3, A72): an `ON` right after a Director start does not wake a
  sleeping projector** (V31, owner question Q5), so a power cut at night
  never switches it on. The owner's decision; written down with its reason. **Kept 2026-12-03 (V45):** the owner said yes (his answer 4, to "ignore an `ON` in the first 30 s after a controller restart while off?"); the manual says why in plain words, and K10 may retire it, with him told first. **Not a limit of the projector, so it stands only as his choice** (his answer 4: "yes"), which the contract records as a departure from `CLAUDE.md`'s rule; he was not asked to call it an exception; its reason rests on a Director behaviour nobody has measured (K10, parked). Keep or drop (Q20) is answered by the same reply: keep it.
- **D3 (A27, and A12, A26, A28 only if the audio gate fails), narrowed
  2026-12-03 (V51, V54): no discrete volume and no volume level or state
  reported.** The level half is forced: no channel reads volume or mute back;
  4660's absolute volume and mute on/off are stubs that never reply; PJLink's
  `SVOL` never replies; PJLink's audio mute shares one stored value with the laser
  blank (`08` R1.2, R1.5, R2.2, R2.3). The audio half (volume steps and mute, which
  the projector's 36 W speakers allow) is **avoidable**: it is built dormant and
  declared in the audio frame if H30, H31, K19 and K13 pass (§3.12); if the gate
  fails the fallback frame ships and the whole of v1's D3 stands (`has_audio` and
  every volume and mute capability False, the commands refused with a trace, V15).
- **D4 (A57, A58): the icon's style is not Control4's.** The SDK asks for icons in
  Control4's house look; this driver's icon is a render of the projector itself, a
  faceted low-poly figurine in its real grey (V35, V55, `icons-design.md` §9). It meets the
  template's rules in subject and function (the device's own shape and colours, simplified,
  centred, a soft shadow, no text or logo, not a photo) and departs only in its faceted,
  figurine style. **Not a limit of the projector, so it stands only as his choice** (the look:
  "go with round 2 icons", 13:05 EST, §13.1; the pixel-art likeness of the film's prop that
  this entry once described, and the copyright risk he took for it, went with the pixel art, V58),
  which the contract records as a departure from `CLAUDE.md`'s rule; he was not asked to call it
  an exception.
- **AF-D1 (A77): no `NetConnect` after `SetBindingAddress`.** The SDK page
  recommends it without condition; the driver holds no Director connection on 6001
  (V4), so it omits the call. Whether that costs anything is measured by K3b and
  K3g; "it matters" withdraws the departure and amends V4 (V34, AF8).

**How each departure meets "fully AV compliant"** (his answer 17, read as closing
every avoidable departure; second pass). `CLAUDE.md` allows a departure only where
the projector cannot do what Control4 expects, so each one either is forced by the
projector or is his choice, recorded as a departure:

| Departure | Forced by the projector? | Why it stands beside "fully AV compliant" | Status |
| --- | --- | --- | --- |
| D1, `OFF` follows confirmed silence | yes: nothing on the unit says it is off | inside the rule | kept |
| D2, the 30 s start-up guard | **no** | his choice (answer 4, "yes"), recorded by the contract as a departure, and he was not asked to call it an exception; the reason is an unmeasured Director replay (K10, parked); `c4-av-guidelines.md` §7 records it, with his words, so the rule and the table agree | kept (his answer 4); K10 may retire it, with him told first |
| D3, level half | yes: no channel reads or sets a level | inside the rule | kept |
| D3, audio half | no, avoidable | not a departure unless the audio gate fails: built dormant and declared only if H30, H31, K19 and K13 pass (V51) | gated |
| D4, the icon's style | **no** | his choice of the look (round 2 of the renders, 13:05 EST, §13.1), recorded as a departure in `c4-av-guidelines.md` §7; narrowed to the faceted style | kept |
| AF-D1, no `NetConnect` after `SetBindingAddress` | yes: a socket Director holds on 4352 blocks every client of the one-thread server | inside the rule while K3g does not show the omission matters; withdrawn, with V4 amended, if it does | conditional on K3g |

| Id | How v1 meets it |
| --- | --- |
| A1 | one proxy, `tv`, binding 5001, pending K12 (V2) |
| A2 | proxy commands, programming commands and actions reach the same modules and one queue (§4.7, §4.17) |
| A3 | `ON` = Wake-on-LAN, readiness, input; `OFF` = the off path of §6.6 (V8, V9), the standby confirmed with one OK on the projector's dialog (V68) |
| A4 | `ON` at the first answer, `OFF` at confirmed silence (D1), never at a receipt (§6.5). **Amended (V38):** the proxy `ON` may lag by `Power On Delay (s)` for a Control4 `ON`, never lead, and is cancelled when the evidence goes. |
| A5 | Waking, Starting and Turning Off on the Power State row, variable and conditional; Powered On at ready (§3.7–§3.9). **Amended (V38, V54):** the delay of the notification is the owner's request and the possible `<power_delay>` (PTK2), no longer a reading of the dealer-selectable clause of PP `116` (that clause concerns drivers that select other devices). |
| A6 | fixed table §3.4; video and audio ids of one port are one input (§4.10). **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** in 2.0 from beta 5 the HDMI rows' old audio ids are aliases |
| A7 | `INPUT_CHANGED` after a read-back only; none for Android or an unconfirmed input (§6.5). **Amended (V38):** and after the `ON` of the same boot (TR4). |
| A8 | desired state with deadlines; `SET_INPUT` during boot applied at ready; `ON` during the off after OFF (§6.1). **Amended (V42):** the deadline now includes both delays and the longer input window. |
| A9 | unsupported commands change nothing, log, and leave Last Action (§4.16) |
| A10 | any name accepted; the plain d-pad names handled; unknown ones logged (§4.16); `PASSTHROUGH` is ASSUMED (no display page names it) and observed by K4 |
| A11 | held keys: one press after each reply, until `STOP_` or `KEY_HOLD_MAX_MS` (§4.11) |
| A12 | **Amended 2026-12-03 (V51, V52):** up/down volume over 4660 steps in the audio frame, bounded runs, one record per run; D3 stands only if the gate fails |
| A13 | **Amended (V52):** `MUTE_CHANGED` only after a discrete mute written and read back equal; `VOLUME_LEVEL_CHANGED` never (no level exists, `08` R1.5) |
| A14 | discrete inputs; `PULSE_INPUT` and `TV_VIDEO` refused with a trace |
| A15 | `GET_DEFAULT_INPUT` logged; `SET_DEFAULT_INPUT` refused; the projector's Default Source never written |
| A16 | `DISCONNECT_OUTPUT` logged, no power change |
| A17 | not applicable (no tuner, no tone) |
| A18 | outside changes update the driver's own surfaces and events; rooms never driven (§6.5) |
| A19 | the proxy is told the truth after outside changes; K5 shows whether the device row follows |
| A20 | `C4:SendToProxy(5001, …)` with parameter tables, empty when none (§4.16) |
| A21 | reachability on Status, Power State, `IS_ON`, Attention and the binding status (D1) |
| A22 | the queue works in any order; specs cover `ON` before and after `SET_INPUT` and duplicates (§11.3) |
| A23 | **Amended (V51, V53):** nothing is declared that was not shown to work, except where adding later costs a reboot: the audio frame ships only if the gate passes, else the fallback frame; the eARC output 4001 is declared now, its class pending K13. The wording "a control whose effect the driver can never confirm is not offered" is this checklist's own, not Control4's (av-compliance §5.3) |
| A24 | capabilities frozen before the first device (§3.2) |
| A25 | `has_discrete_input_select` True |
| A26 | **Amended (V51):** `has_audio` False in the fallback frame, True in the audio frame; D3 stands only if the gate fails |
| A27 | departure D3, level half (forced): `has_discrete_volume_control` False, nothing sets or reads a level |
| A28 | **Amended (V51, V54):** the up/down and toggle flags True in the audio frame, False in the fallback; discrete mute IS on the tv capability pages (PP `30_tv_capabilities/_7-HASDISCRETEMUTECONTROL.md`) and the missing tv pages are `has_up_down_volume_control` and `has_toggle_mute_control`, which corrects the checklist's A28 and its §4.2 item 17 |
| A29 | **Amended (V51):** `throttled_vol_ms_rate` the value H30 measures (never below 200), else undeclared |
| A30 | not applicable: all False |
| A31 | counts equal §3.3's connections. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** in 2.0 from beta 5, 1 audio consumer (3003) |
| A32 | `has_toad_input_select` False, `has_feedback` not declared |
| A33 | no `<transports>` unless K12 and G1 (V30) |
| A34 | 5001, type 2, class `TV` (K12 for `projector`) |
| A35 | ids in their ranges; real inputs 1000–1003 and 3000–3003. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** in 2.0 from beta 5, 1000–1003 and 3003 |
| A36 | HDMI 1–3 and AV In, classes `HDMI` and `COMPOSITE` |
| A37 | audio inputs paired by name, pending K13 on both frames. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** in 2.0 from beta 5 only AV In's 3003; an HDMI input carries its sound and takes none |
| A38 | **Amended (V53):** first audio output 4000 (optical); the eARC output 4001 declared now, class pending K13; the receiver's side of its return path is ASSUMED, K20 |
| A39 | 7000 with `VIDEO_SELECTION`, `AUDIO_SELECTION`, `AUDIO_VOLUME` |
| A40 | 6001 TCP, flags False, the driver opens and closes its own connections (V4, K1) |
| A41 | `suppress_connection_events` True |
| A42 | no IR (owner, 2026-12-03: never, unless H7 shows network power-on impossible and it is decided then; the satellite EA3 is the only candidate emitter); a connection can be added later |
| A43 | no mini-app inputs in v1 |
| A44 | not applicable |
| A45 | header per `SC` §2.1; PJLink named as a protocol only |
| A46 | proxy name "AWOL LTV-3500 Pro", short and unlike the stock "AWOL Projector" |
| A47 | `lua_gen`, `IP`, `DriverWorks`, `Audio/Video`, frozen |
| A48 | read-only rows read-only; editable rows with tooltips (§3.5) The three new writable rows carry tooltips (§3.5). |
| A49 | Driver Version; the OS check writes there (V3) |
| A50 | Debug Mode Off/On, 8 hours (V28) |
| A51 | Status texts of §10.1; `SetBindingStatus(6001)`. **Amended (V38):** Status also says when Control4 will be told, as a clock time, while a hold is pending. |
| A52 | the password property is visible to anyone who prints properties; the manual says so; never logged (V22) |
| A53 | whole seconds and milliseconds as integers; the driver's own `UpdateProperty` never relied on to call `OnPropertyChanged` |
| A54 | set-up actions only, all with `sort_order` (§3.6) |
| A55 | the Documentation tab of §10.5. **Amended (V66):** rewritten once for all four contracts. |
| A56 | debug lines only with Debug Mode; errors always |
| A57 | **Designed (V55):** the pair declared in the header and on the proxy, in the first build of the real driver installed anywhere; D4 for the look |
| A58 | **Designed (V35, V55):** a render of the projector itself, a faceted figurine in its real grey (icons-design §7.1), simplified, centred, a soft shadow, no text or logo; the Navigator set is specified and shipped only if K17 finds a use; no OS 4 vector; D4 narrowed to the style |
| A59 | **Designed, pending K3, K8, AFK1, K16 (V46):** the Network page stays the one place; the driver finds and follows under AF1 to AF28, and Find Projector lists and classifies what answers |
| A60 | K12 lists the proxy's own events; the driver's (§3.7) do not repeat them |
| A61 | events with fixed ids from 1, `NAME` in descriptions, `sort_order` |
| A62 | §3.7: power and progress, input, attention, outside changes |
| A63 | §3.8 in fixed order, BOOL as "1"/"0", set only after init |
| A64 | §3.9 static lists; the manual warns that Loops on Power State run long |
| A65 | §3.10, stable names, `sort_order`, descriptions with `NAME` and `PARAM1` |
| A66 | not applicable (no lamp hours or errors anywhere) |
| A67 | the same words in rows, events, variables, conditionals and the manual |
| A68 | the poll is the heartbeat; silence confirmed twice before off |
| A69 | one exchange in flight per server, normally one in all (§4.7's one exception); one poll every 30 s on; faster only in transitions |
| A70 | timers and asynchronous callbacks only; the boot is a state, never a wait |
| A71 | variables in `OnDriverInit`, everything else at late init (§4.18) |
| A72 | start-up reads, never acts (V20); D2 |
| A73 | `OnDriverDestroyed` closes sockets, the link and the listener |
| A74 | settings and the MAC persisted; the last state only to seed variables and decide events, never re-applied |
| A75 | kept commands expire with a reason; Status, events, the binding say so |
| A76 | `C4:SendWOL` with the learned MAC; confirmed by an answer |
| A77 | **Designed, pending K3, K8, AFK1, K16 (V46):** `OnNetworkBindingChanged` handled and `SetBindingAddress` used under AF8 (departure AF-D1). **This is this project's reading of the SDK, not Control4 text** (AF23): neither page says `SetBindingAddress` is "the way" to follow a move |
| A78 | every physical connection in release 1, eARC included: 4001 is declared now because adding it later moves `audio_provider_count` and costs a reboot (V53, §3.3) |
| A79 | ids fixed in §3; the ledger spec guards them |
| A80 | writable properties frozen in name and type and range. |
| A81 | `jit="1"` for good |
| A82 | `<version>` from the build; changelog in the manual |
| A83 | 3.3.0 and the run-time check (V3) |
| A84 | other AWOL lines refused; a separate driver later |
| A85 | the manual says update in place, same file name |
| A86 | not applicable (no `<replaces>`) |
| A87 | not applicable (not in the online database) |
| A88 | not applicable (no SDDP); Find Projector instead The search is now automatic (V46). |
| A89 | not applicable (certification) |
| A90 | no certification or affiliation claim; NOTICE's lines kept |
| A91 | **New (V36):** the documented notification for each command received: `MUTE_CHANGED` after a discrete mute written and read back equal (V52); never `VOLUME_LEVEL_CHANGED` |
| A92 | **New (V45):** a source command alone (`SET_INPUT`) while the display is not ready keeps the wake; no hold; K4 gains the scratch-room case that could justify a change |

---

## 9. Migration from AWOL's driver

### 9.1 Rules

- By hand, through the Windows session (WS), with the owner's standing
  approval written into every brief so WS acts without asking again; the
  room free for every step that switches the projector.
- **The stock device is disarmed before ours is tested**: while its
  Director-kept socket holds the PJLink thread (UNIT: 30 s holds), every test
  of ours on 4352 measures the stock driver, not ours (`EC` M1, M7).
- No `<replaces>` (`EC` M6, `AV` A86); the driver never touches the stock
  device (`EC` rule 8); no migration report or tool in the driver (`EC` M5).
- Every step has a way back that takes a minute.

### 9.2 The cutover sitting

After a beta of v1 is installed (the device added, not yet in a room's path):

| Step | Who | What | Way back |
| --- | --- | --- | --- |
| C0 | WS | Project backup; Copy All of every script naming the stock device; screenshots of its Connections (room 7000, the receiver's HDMI output, audio out 4000) and properties, kept on the Windows machine only | — |
| C1 | WS, the VM | Our device added; **amended 2026-12-03 (V46):** the driver finds the address by itself when it is the project's only device and the stock device is not holding the PJLink port, and with the stock device armed, or several devices, the dealer types it on the Network page (faster); Test Connection; MAC learned (the projector on once); its inputs unbound; not an endpoint | delete our device |
| C2 | WS, room free | Disarm the stock device: clear its 6001 address, its `IP Address` and `MAC Address` properties (values kept in WS's local record). **The gap starts** | restore the three values (Set) |
| C3 | WS | Disconnect the receiver's output from the stock HDMI input; bind it to ours (the input H23 named); set Example Room's Video End Point to our device (K6 says whether Composer moved it already) | the reverse |
| C4 | WS; the owner's eyes once | In Example Room: pick a source (picture on the receiver's input), Room Off (standby), pick again, three times with random gaps: AC9; **after each cycle WS reads the device's `Power-On Timing`, Last Action and Power State rows and pastes them into the issue** (they hold no address or MAC; PTH2's rule takes them as extra samples, V41). **The gap ends** | C3's and C2's way back |
| C5 | WS | Old lines disabled, new lines added on our events where the owner had any; File ▸ Refresh Navigators | re-enable; names back |
| C6 | a later sitting | Delete the old lines, then the stock device; backup | load C0's backup |

**Step ids.** C0 to C6 here are the cutover's steps. §11.5's hardware session has
its own C0 to C14 (there C0 is PTH1, C4 is H15, H23 and H24, C13 is the dress
rehearsal), and other documents cite both lists. A reference to either says which:
"cutover C4" is this table's, "session C4" is §11.5's, and where a sentence gives
only a section ("§9.2 C4", "§11.5's C13") the section names the list.

### 9.3 The way back after a release

Restore the stock device's three values, its HDMI binding and the room's
end point; re-enable the old lines; clear our device's address (with no
address it sends nothing, `EC` N5) or delete it. Before 1.0 the prerelease
notes already promise this (`.github/prerelease-notes.md`: the way back is
AWOL's own driver).

### 9.4 What the manual says

A chapter "Replacing AWOL's driver": why both cannot run at once (the one
PJLink thread), the order above in dealer words, the way back, that
`<replaces>` is not used on purpose, and that deleting and re-adding our
device loses its bindings and programming (`EC` L8).

---

## 10. Composer surface

Times are the controller's local `hh:mm`. Texts are `texts.lua`'s; specs
compare them exactly. Addresses and MACs below are placeholders. **Amended
2026-12-03 (V66):** §10.6 holds the texts the amendments add or change; where a
row there names a row here it replaces it. The new texts live in
`texts_timing.lua`, `texts_address.lua` and `texts_audio.lua`; every placeholder
has a field in `FIELDS` and the texts spec walks every template to prove it.

### 10.1 Status (one line; the first that applies)

| When | Text |
| --- | --- |
| OS older than 3.3.0 | `Needs controller OS 3.3.0 or later` (also in Driver Version) |
| no address | `No address: identify the projector under Connections ▸ Network` (**replaced 2026-12-03 by the rows of §10.6**, which separate armed, stopped and the switch Off) |
| identity held | `10.0.2.160 answers as another device: no command is sent (reads continue)` |
| another AWOL line | `Another AWOL projector line answers at 10.0.2.160: this driver controls the LTV series` |
| UNKNOWN | `Reading the projector at 10.0.2.160…` |
| WAKING | `Waking the projector (35 s)` |
| BOOTING | `Projector starting (12 s)` |
| ON | `On, HDMI 1` · `On, Android home or app` · `On, other source` · `On, input not read` |
| SHUTTING_DOWN | `Turning off (8 s)` · with a pending `ON`: `Turning off; will wake again` |
| OFF | `Off since 21:14` (after a failed wake too: the failure is in Last Action and Attention) |
| UNREACHABLE | `Not answering as a projector at 10.0.2.160 since 14:02` |
| a degradation while on | the state, then ` (PJLink busy)`, ` (PJLink switched off)`, ` (PJLink password needed)` |

### 10.2 Last Action

`hh:mm <what>: <outcome>[ in <n> s][ (<detail>)]`, every record with its
time, actions included. Durations: tenths under 10 s (`2.1 s`, `7 s`), whole
seconds from 10 s (`41 s`) (`texts.seconds`). The outcomes and their standard
details:

| Record | Text |
| --- | --- |
| on, landed | `21:02 On: landed in 41 s (HDMI 1 confirmed)` · without an input: `21:02 On: landed in 41 s` |
| on, already on | `21:02 On: already on` · with an input: `21:02 On: already on (HDMI 1 confirmed)` |
| on, accepted | `21:02 On: accepted in 41 s (HDMI 1 not confirmed: PJLink held by another system)` |
| on, failed (no answer) | `21:02 On: failed: no answer 120 s after Wake-on-LAN (Wake-on-LAN off in the projector's menu, power, cable, another network segment, or it was shut down fully)` |
| on, failed (input) | `21:02 On: the projector is on, HDMI 1 not confirmed after 3 tries (Android home in front?)` · `… (the projector shows another source)` · `21:02 On: the projector is on, HDMI 1 failed: <phrase>` |
| on, failed (other) | `21:02 On: failed: <phrase>` |
| on, refused | `21:02 On: not sent: the projector's MAC is not known yet` · `…: no address` · `…: another device answers at the address` |
| on, guarded | `21:02 On at Director start: not acted on (a restart must not switch the projector on)` |
| on, dropped | `21:00 On: dropped (interrupted by a Director start)` |
| on, superseded | `21:02 On cancelled by Off` |
| off, landed | `21:06 Off: landed in 38 s` · with the confirming OK pressed (V68) the detail says so, and the off lands sooner: `21:06 Off: landed in 20 s (OK pressed on the projector's power-off screen)`; an off whose OK was not pressed has no such detail (the reason is `ok_why` in the record). The time is the confirmation of silence, not the moment the unit went dark: about 6 s after the command with the OK, 23 s without it, plus the refused connections that follow (about 5 s, not silence) and `CONFIRM_SILENCE_MS`; on the shared fake with the unit's timings the record reads 20 s with the OK and 38 s without |
| off, already off | `21:06 Off: already off` |
| off, failed | `21:06 Off: failed: still answering 60 s after the standby; not repeated (a second press could turn it back on)` · `21:06 Off: failed: still answering 60 s after the shutdown; not repeated` |
| off, no fresh answer | `21:06 Off: failed: the projector gave no answer to confirm it is on (PJLink held by another system); the standby was not sent` · `…; the shutdown was not sent` |
| off, failed (other), refused | `21:06 Off: failed: <phrase>` · `21:06 Off: not sent: <phrase>` |
| off, superseded | `21:06 Off cancelled by On` |
| input, landed | `21:05 HDMI 1: landed in 2.1 s` |
| input, accepted | `21:05 HDMI 1: accepted by the projector, not confirmed (PJLink held by another system)` |
| input, failed | `21:05 HDMI 1: failed: not confirmed after 3 tries (Android home in front?)` · `21:05 HDMI 1: failed: <phrase>` |
| input, refused | `21:05 Not switched: no input 1005 on this projector` · `21:05 Not switched: the command named no input` · `21:05 HDMI 1: not sent: <phrase>` |
| input, superseded | `21:05 HDMI 1: cancelled (a later input replaced it)` |
| blank, landed | `21:07 Picture blank On: landed (the projector stores On)` |
| blank, Toggle | `21:07 Picture blank Toggle: landed (the projector stores On)` · `21:07 Picture blank Toggle: failed (the stored value could not be read)` |
| blank, accepted | `21:07 Picture blank On: accepted, not confirmed (PJLink held by another system)` |
| blank, failed | `21:07 Picture blank On: failed (the projector stores Off after one re-send)` · `21:07 Picture blank On: failed (the projector does not answer on the network)` (while off) · `21:07 Picture blank On: failed (PJLink held by another system)` |
| blank, refused, superseded | `21:07 Picture blank On: not sent (<phrase>)` · `21:07 Picture blank On: cancelled (a later command replaced it)` |
| key, accepted | `21:08 Key OK: accepted` |
| key, dropped or refused | `21:08 Key Up: dropped (another key was still in flight)` · `21:08 Key Up: not sent (the projector is off)` · `21:08 Key OK: not sent (the projector is starting)` |
| key, late | `21:08 Key OK: no answer in 5 s: it may have been pressed; not repeated` |
| key, failed | `21:08 Key Home: failed (PJLink held by another system)` |
| key, held | `21:08 Key Up held: 6 presses accepted (released)` · `21:08 Key Up held: 1 press accepted (released)` · `… (stopped at the hold limit)` · `… (another key was pressed)` |
| key, superseded | `21:08 Key Up: cancelled (a later key replaced it)` |
| unsupported | `21:09 Not supported by the projector: PULSE_ASPECT_RATIO` · `21:09 Not supported by the projector: the room's receiver or soundbar controls volume` · `21:09 Not supported: choose an input` |
| outside | `19:02 Turned on outside Control4` · `19:02 Turned on outside Control4 (found on at the start, after being off)` · `19:02 Turned on outside Control4 (answering again)` · `21:14 Turned off outside Control4 (remote, timer or power)` · `21:14 Turned off outside Control4 (found off at the start, after being on)` · `21:14 Turned off outside Control4 (not answering: remote, timer, power or network)` |
| start | `21:00 Director started; projector off` · `21:00 Updated to build 41; projector on, HDMI 1` · `21:00 Updated to build 41; projector off (an interrupted On resumes)` · `21:00 Added; projector not read yet` · `21:00 Started; projector not answering` |
| Test Connection | `21:10 Test Connection: PJLink answers (0.1 s), 4660 answers, MAC …:53:01 (same), firmware V1.00.1A.20250506`; the PJLink part may read `PJLink busy (another system)`, `PJLink not tried (resting after busy answers)`, `PJLink asks for a password`, `PJLink password refused`, `PJLink not answering as PJLink`, `PJLink refused`, `PJLink not answering`, `PJLink switched off`, `PJLink not tried`, `PJLink not usable now`; the 4660 part `4660 refused`, `4660 not answering`, `4660 not tried`, `4660 not responding`, `4660 not usable now`; the MAC part `MAC not known`, or a verdict `(learned)`, `(not verified: no ARP entry)`, `(another device)`, `(not checked)` |
| other actions | `21:10 Find Projector: 1 answer` · `21:10 Find Projector: 2 answers` · `21:10 Find Projector: no answers in 5 s` · `21:10 Use This Projector: now …:53:02 (was …:53:01; Use Previous Projector undoes it)` · `21:10 Use This Projector: still …:53:01 (the same projector answers)` · `21:10 Use Previous Projector: now …:53:01 (was …:53:02)` · `21:10 <action>: not done (<phrase>)` |
| Debug Mode | `05:00 Debug Mode turned itself off after 8 hours` |

`<phrase>` is the reason's phrase from `texts_reasons.lua` (for example
`pjlink_held` "PJLink held by another system", `pjlink_slow` "PJLink held by
another system (no greeting yet)", `unreachable` "the projector does not answer
on the network", `no_reply` "no answer from the projector"); a record with no
known phrase ends "(no detail)".
### 10.3 Attention (one item per line, joined by ` · `; `None` when empty)

| Item | Text | Clears when |
| --- | --- | --- |
| PJLink switched off | `PJLink is switched off on the projector: switch it on in Settings ▸ General ▸ PJLink (laser blank, Home and every read-back need it)` | PJLink answers |
| password needed | `The projector asks for a PJLink password: enter it in PJLink Password` | the property changes and PJLink answers |
| password refused | `The PJLink password was refused: correct PJLink Password, or clear the password in the projector's PJLink menu` | as above |
| PJLink held | `The projector's PJLink port is held by another system (AWOL's driver, Home Assistant or a scanner?); commands use its second port meanwhile` | PJLink answers twice |
| hung | `The projector's software is not responding; AWOL's manual says to unplug it for a minute` | an answer |
| another device | `Another device answers at 10.0.2.160 (MAC …:53:02, not …:53:01): if the projector was replaced, Use This Projector; else correct the address` | a click, or the right device answers |
| moved | `The projector now answers at 10.0.2.161: type that address in Connections ▸ Network (and reserve it in the router)` | the address changes. **Rewritten 2026-12-03 (§10.6):** it now means announced, not verified, held back. |
| settings reset | `The projector's settings look reset (firmware V1.00.1A.20250506 → <new>): switch PJLink on, set its PJLink remote IP to 10.0.2.10, check Wake-on-LAN, Default Source and CEC` | PJLink answers and a datagram arrives, or a click on Test Connection |
| wake failed | `Wake-on-LAN got no answer: check Settings ▸ Network ▸ WOL, the projector's power and its cable` | a wake succeeds |
| no MAC | `Switch the projector on once with its remote so the driver learns its MAC, or type its wired MAC in MAC Address Override` | a MAC |
| other segment | `The projector is on another network segment: Wake-on-LAN cannot reach it unless the router relays it` | ARP has an entry |
| Wi-Fi | `The projector seems to be on Wi-Fi: Wake-on-LAN is not confirmed there; use its wired network` | ARP shows the wired MAC |
| notifications | `Instant updates off: set the projector's PJLink remote IP to 10.0.2.10` | a datagram arrives |
| UDP port taken | `Instant updates off: another driver holds UDP 4352 on this controller` | the bind succeeds. **Changed 2026-12-03 (§10.6).** |
| controller moved | `This controller is now 10.0.2.10: set the projector's PJLink remote IP to it` | a datagram arrives |
| an item this driver does not describe | `Something needs attention that this driver does not describe: see the Lua log` | its cause clears |

### 10.4 The other rows

| Row | Examples |
| --- | --- |
| Power State | the words of §3.5 |
| Current Input | `HDMI 1 (since 21:05)` · `Android home or app (since 21:07)` · `Other source` · `Unknown` |
| Picture | `Shown (set 21:02)` · `Shown` · `Blanked by Control4 at 21:02` · `Stored by the projector as blanked; not set by this driver` · `Not read` |
| Control Ports | `PJLink: answering · 4660: answering · UDP 4352: listening (last 21:02)` · PJLink or 4660 `not tried yet`, `busy (another system, 28 s)` (PJLink), `switched off`, `password needed`, `password refused`, `answers, but not as PJLink`, `refused`, `not answering`, `not responding` (4660) · UDP 4352 `held by another driver`, `switched off (polling only)`, `not listening`, `off` |
| Projector | `LTV-3500Pro, firmware V1.00.1A.20250506, name AWOL` · `Not read yet` |
| Projector Address | `10.0.2.160` (**amended 2026-12-03, §10.6:** the flags of AF28 follow the address) |
| MAC Address | `00:00:5e:00:53:01 (learned 2026-12-03 from the controller's ARP table)` · `… (learned 2026-12-03 from the projector's own report)` · `… (accepted 2026-12-03 with Use This Projector)` · `… (typed in MAC Address Override)` · `… (from the saved project)` · `Not known yet` · on a mismatch: `stored …:53:01 · ARP …:53:02 · projector reports …:53:02` (`none`, `nothing` when absent) |
| Found Projectors | `10.0.2.160 00:00:5e:00:53:01 (this projector) · 10.0.2.162 00:00:5e:00:53:02` · `No answers in 5 s` |
| Inputs | `HDMI 1: AV Receiver · HDMI 2: nothing bound · HDMI 3: nothing bound · AV In: nothing bound` |
| Driver Version | `41` · `41-dev` · `41: needs controller OS 3.3.0 or later` |

### 10.5 Debug Mode and the Documentation tab

**Debug Mode** `Off` (default) or `On`; On logs debug lines (every exchange
with its outcome and times, never the password or a digest, MACs shortened)
and turns itself Off after `DEBUG_HOURS`, with Last Action `Debug Mode
turned itself off after 8 hours`.

**The Documentation tab** (`src/awol_ltv3500/www/documentation.html`,
rendered with `CHANGELOG.md` at the bottom by `tools/build.sh`):

1. What the driver does, and what it does not (picture presets, apps; volume
   and mute only if the audio frame ships); an independent driver, not AWOL's; it
   speaks the PJLink protocol.
2. Setting up the projector: wired Ethernet; Settings ▸ Network ▸ WOL on;
   Settings ▸ General ▸ PJLink on, its remote IP set to the controller, no
   password unless wanted; **Default Source set to the input the room uses**, so
   the projector comes up on it and the driver usually has no input to send;
   CEC off; sleep and auto-off timers off (Control4 owns power); a DHCP
   reservation, recommended and no longer required (the driver finds and follows
   the projector).
3. Adding it in Composer: the Network page, Test Connection, learning the MAC;
   the driver looks for the projector by itself when it is the project's only
   device, and typing the address is the other way (the faster one beside an
   armed stock device or with several devices); Find Projector, Use This Address
   and the switch Find And Follow Address; clearing the address stops the
   search.
4. Wiring examples: behind a receiver (the house), sources on the projector
   with a soundbar on its outputs (**only if audio ships:** the step "set the
   room's Audio End Point back to the soundbar if Composer chose the projector").
5. Replacing AWOL's driver (§9.4).
6. What "landed" means, Last Action and Attention.
7. Properties (the two delays among them), actions, events, variables,
   conditionals, commands; a **Sequencing** paragraph (what the two delays hold
   and do not hold; Powered On and Input Changed as hooks; how to read
   Power-On Timing; `PENDING PTK1, PTK2` until the checks have run); a note that a
   Loop on Power State can run for minutes.
8. Troubleshooting: each Attention item and what to do.
9. Limits: power state from reachability only; laser blank shown as set; keys
   accepted, not confirmed; one UDP listener per controller, shared between the
   devices of this driver; discovery on the controller's own /24 only; a
   projector is found only while it is on with PJLink switched on; automatic
   finding and following only on controller software that has been checked; a
   house with more than one projector (power on every one, or type the
   address); why an `ON` right after a Director start does not wake the
   projector, in plain words; "Off" means not answering.
10. The changelog.

**Amended 2026-12-03 (V66):** `documentation.html` is rewritten **once** for all
four contracts: the five places that went stale (a fixed address, the "moved"
Attention row, "the address is not followed", the `ON` at the first answer pending
Q1, the icon pending Q11), the two properties, the Sequencing paragraph, the
Default Source step, the address sections and the limits above. (V58's permission to name the film prop the icon resembled is withdrawn with the pixel art: the manual
names no film.)

### 10.6 Texts added or changed on 2026-12-03

Sources: power-timing §6 and §10.5, address-follow §12.5, av-compliance §5.4 and
§5.5. Each row replaces or extends the row of §10.1 to §10.4 it names. Every
`{placeholder}` has a field in `FIELDS` (`was`, `why`, `n`, `time`, `typed` are
new) and a placeholder without a field renders `?` instead of raising.

**Status** (§10.1; the first row that applies; these replace the single `no
address` row and add the others):

| When | Text |
| --- | --- |
| no address, armed, nothing found yet | `No address yet: looking for the projector on the network` |
| armed, the last search found none | `No address yet: no projector answered at 21:02 (it answers only while on, with PJLink switched on); searching again at 21:17` |
| armed, a candidate could not be checked | `No address yet: a projector answered at 10.0.2.160 but could not be checked (PJLink busy); trying again at 21:05` |
| armed, a candidate checked too often | `No address yet: a projector at 10.0.2.160 was checked too often this hour; next try at 22:05` |
| armed, a candidate asks for a password | `No address yet: a projector at 10.0.2.162 asks for a PJLink password and was not checked: type the address of this device's projector` |
| armed, several eligible | `No address: 2 projectors answered; type the address of this one (see Found Projectors)` |
| armed, the only one found is claimed | `No address: the only projector found is controlled by device 1204 (Example Room)` |
| armed, one eligible, not adopted by itself | `No address: a projector answered at 10.0.2.160 (LTV-3500Pro) but this driver does not pick it by itself ({why}); click Use This Address, or type the address`; `{why}` is `other devices of this driver exist`, `automatic address finding is off on this controller software (4.0.1) until it has been checked here`, or `another projector asked for a password` |
| armed, the one found is not eligible | `No address: a projector answered at 10.0.2.162 but is not an LTV-3500 Pro (LTV-2500); type its address to use it` · `…is outside this controller's network; type its address under Connections ▸ Network` |
| armed, nothing can be heard | `No address: type the projector's address under Connections ▸ Network (searching needs UDP 4352, which another driver holds)` |
| stopped, or the switch Off, no address | `No address: identify the projector under Connections ▸ Network` |
| a follow under way | `Moving to 10.0.2.161: checking that it is the same projector` |
| not answering, address changed and pending | `Not answering as a projector at 10.0.2.160 since 14:02 (the address was changed at 21:02; not moved automatically)` |
| BOOTING, a hold pending | `Projector starting (12 s); Control4 told it is on at 21:02:18` |
| ON, a hold pending | `On, Android home or app; Control4 told it is on at 21:02:18` |

**Last Action** (§10.2). The first five rows are **address records** (`cmd =
"address"`, written by `surface:address_outcome`; not command outcomes, outside AC1
and AC10, no event). The Use This Address row is an **action's** record (`cmd =
"action"`, counted like every action):

| Record | Text |
| --- | --- |
| adopted | `21:02 Found the projector at 10.0.2.160 (MAC …:53:01; it was the only one that answered) and set the address` |
| followed | `21:02 Followed the projector from 10.0.2.160 to 10.0.2.161 (MAC …:53:01)` |
| undone | `21:02 Not followed to 10.0.2.161: the controller's ARP table does not show the projector there; the address is 10.0.2.160 again` |
| dealer's edit | `21:02 Address changed to 10.0.2.162 (not moved automatically until the projector answers there)` |
| adopted MAC forgotten | `21:02 Address changed to 10.0.2.161: the projector found earlier (MAC …:53:01) had not been used yet, so it was forgotten` |
| Use This Address (an action) | `21:02 Use This Address: now 10.0.2.161 (was 10.0.2.160)` · `21:02 Use This Address: not done (nothing to use: run Find Projector)` · `…(the projector found is another unit: type its address and use Use This Projector)` · `…(device 1204 uses that address)` · `…(that answer is older than 10 min: run Find Projector again)` · `…(the address could not be written on this controller)` |

Power-on records:

| Record | Text |
| --- | --- |
| on, landed, after a delay | `21:02 On: landed in 48 s (HDMI 2 confirmed; Control4 told after the 20 s Power On Delay)` |
| on, input reverted | `21:02 On: the projector is on, HDMI 2 did not stay: it switched to Android home or app (not switched back; its Default Source, or someone's remote?)` |
| on, input failed | as §10.2; the count reads the sets made (up to 12) |

Audio records (only with `AUDIO_FRAME` true; the wording is `texts_audio.lua`'s,
the content is the review's):

| Record | Text |
| --- | --- |
| volume run | `21:07 Volume: 7 steps up accepted` · `21:07 Volume: 1 step down accepted` (a ramp the same, with its count) |
| mute, discrete | `21:02 Mute on: accepted (the projector stored it; the sound is not read)` · `21:02 Mute off: accepted (the projector stored it; the sound is not read)` |
| mute, toggle | `21:02 Mute toggle: accepted, not confirmed` |
| level, tone | `21:09 Not supported: the projector sets volume in steps only` |
| Toggle of the laser from an unknown state | `21:07 Picture blank Toggle: not sent (the laser state is not known: choose Blank On or Off)` |

**Attention** (§10.3; `moved` is rewritten, six items are new or changed):

| Item | Text | Clears when |
| --- | --- | --- |
| `moved` | `The projector announced itself at {address}, not at {was}: {why}. Click Use This Address, or type it in Connections ▸ Network (and reserve it in the router)`; `{why}` is `Find And Follow Address is Off`, `automatic following is off on this controller software`, `the address was changed to {typed} at {time}`, `it is outside this network's /24` or `it has moved {n} times in an hour` | the address changes, or the projector answers at the bound address again |
| `several_found` | `{n} projectors answered the search: type the address of this device's under Connections ▸ Network, or its wired MAC in MAC Address Override` | an address is set, or one answer remains |
| `flapping` | `The projector moved {n} times in an hour: not following until {time}. Reserve an address for it in the router, or click Use This Address` | the guard clears, or a click |
| `follow_failed` | `{address} answered as a projector but the controller's ARP table does not show it there (MAC {seen}): not followed` | `REJECT_MS` passes, or the address changes |
| `other_unit` | `Another LTV answers at {address} (MAC {seen}, not {stored}): if it replaces this projector, type its address and click Use This Projector` | it stops answering, or the MAC in use changes |
| `wifi_offer` | `A projector answers at {address} from a different network interface (MAC {seen}); Wake-on-LAN is not confirmed there. If it is this projector, click Use This Address` | it stops answering, or the address changes |
| `udp_taken` (changed) | `Instant updates and automatic address finding are off: another driver holds UDP 4352 on this controller` | the bind succeeds, or the device is receiving through the hub |

**The other rows** (§10.4):

| Row | Text |
| --- | --- |
| Projector Address | `10.0.2.160` · `10.0.2.160 (not moved automatically)` (a pending address) · `none` (armed) · `none (stopped)` |
| Found Projectors | `10.0.2.160 00:00:5e:00:53:01 (this projector) · 10.0.2.162 00:00:5e:00:53:02 (LTV-3500Pro, not used) · 10.0.2.161 … (used by device 1204) · 10.0.2.170 … (not an AWOL LTV)`; the classes are this projector, used by device N, LTV-3500Pro not used, another unit, another LTV model, not an AWOL LTV, outside this network, PJLink busy, password set, not answering on TCP; `No answers in 5 s` as v1 |
| Control Ports (the UDP part) | `UDP 4352: listening (hub for 2 devices; last 21:02)` · `UDP 4352: via device 1204 (last 21:02)` · `UDP 4352: held by another driver` |
| Power-On Timing | `No power-on seen since the driver started` (the none text, written at every late init) · `21:02 from Wake-on-LAN: port answers 8 s · PJLink 9 s · ready 13 s · HDMI 2 landed 16 s · Control4 told 18 s · TV app 19 s` (only the stages reached; a stage that did not come says so: `TV app not seen`, `HDMI 2 not confirmed`, `HDMI 2 landed 16 s, then Android home or app (not switched back)`) · a boot the driver did not start: `19:02 from the first answer (turned on outside Control4): PJLink 1 s · ready 6 s · Control4 told 1 s`, with no input stage; rewritten as each stage is reached |

---

## 11. Testing

### 11.1 What the fake runtime gains

The fake projector's hook (`FP` §7.5, agent F5, `fake.set_net_transport`)
already covers `C4:SendWOL` (API `32/_22`), `C4:SendBroadcast` (`32/_18`),
UDP `C4:CreateServer`, `C4:DestroyServer` and the delivery of
`OnServerDataIn` (`33/_2`, `_3`, `_5`). This driver chooses route C, so the
hook must also carry **the `C4:CreateTCPClient()` object** (API
`14_lua_tcp_client/`): `Connect`, `OnConnect`, `OnError` (code 111 for a
refused port, HOUSE), `OnDisconnect`, `OnRead`, `ReadUntil` with a string and
with a function, `ReadUpTo`, `Write` (one call, one write), `Option`, `Close`
(cancelling a pending connect raises `OnError`, `_2-Close.md`). The
coordinator adds these with F5's hook, together with record-and-answer fakes
for:

| Call | SDK file | Fake |
| --- | --- | --- |
| `C4:GetDeviceMAC(binding)` | `32_serial_network_device/_7-GetDeviceMAC.md` | answers a spec-set MAC per binding, or nil |
| `C4:GetBindingAddress(binding)` | `_2-GetBindingAddress.md` | the spec's address; nil before late init |
| `C4:SetBindingStatus(binding, status)` | `_17-SetBindingStatus.md` | recorded |
| `C4:SetBindingAddress(binding, ip)` | `_16-SetBindingAddress.md` | recorded (unused in v1) |
| `C4:GetControllerNetworkAddress()` | `_5-GetControllerNetworkAddress.md` | `10.0.2.10` |
| `C4:Hash(digest, data, options)`, `C4:GetSupportedDigests()` | `6_encryption/_9-Hash.md`, `_8-GetSupportedDigests.md` | MD5 through `common/md5.lua`; a switch removes MD5 from the list |

`FireEventByID`, `AddVariable`, `SetVariable`, `UpdateProperty`, the
persistence calls, `SendToProxy`, timers and `GetBoundProviderDevice` exist
already.

Facts of the tooling the specs rely on: the fake runtime does not fake
`os.time` or `os.date` (the end-to-end harness does), so every module takes
seconds from `ctx.epoch` and the driver calls `os.time` nowhere else; the
network hook delivers socket and datagram callbacks asynchronously, on the
next `c4.advance`, timers first; error codes other than 111 are the fake's
assumption until K14 records the controller's. The end-to-end specs' `holder`
set-ups use holds of three poll intervals back to back and assert PJLink's
resting state before the command under test.

**Amended 2026-12-03 (V63; address-follow §12.7, power-timing §10.8,
av-compliance §5.5).** `tests/helpers/fake_c4.lua` goes **first** in its
writer's order, because the address specs cannot run without it; address-side
agents write against the API below and report which cases they could not run
until it lands.

| Fake | Addition |
| --- | --- |
| Lua runtime (`fake_c4.lua`) | switches on the binding behaviour: `c4.binding_write` = `sticks`, `memory_only` (reverts at `fake.restart`), `ignored` or `late(ms)`; `c4.binding_write_callback` (own writes raise `OnNetworkBindingChanged` never, once, late or false-then-true); `c4.binding_edit_callback` (a dealer's edit: none, one, false-then-true); `c4.binding_write_unaddressed`; `c4.binding_clear_empty`; `c4.composer_revert` (a stale copy puts the old value back after a delay). **ARP by address, not by binding**: `fake.arp(address, mac)`, an entry created by a connect to that address and expiring, `GetDeviceMAC(binding)` answering the binding's current address (nil without an entry), with `c4.arp_mode` = `tracks`, `lags(ms)`, **`stale`** or `device_keyed`. **A controller-wide UDP-server table** that works with no transport attached, with a `reuse` switch for K9a. **`fake.run(ms)`** advancing time and pumping `SendToDevice` together; an asynchronous-delivery mode (`fake.delay(ms)`) for `SendToDevice` and `OnNetworkBindingChanged`; a message-loss mode; a mode that drops empty parameters as Director does. `GetDevices` and `GetDevicesByC4iName` with the protocol-keyed `proxies` shape for own and sibling devices, a nil/empty/failed switch, and `c4.os_version` for `GetVersionInfo` |
| Lua fake projector (`fake_projector.lua`) | the `address` event sends the network-up notifications from the **new** address (`%2LKUP`, and `%2POWR=1` only the first time) after `down_s`, with switches `udp.lkup_on_address_change` (default true, ASSUMED until AFH1) and `udp.srch_filtered`; a **network of several projectors** keyed by host with one transport (`fake_projector.network({ pj1, pj2 })`); a **dual-homed** projector (one MAC, two hosts, a per-host ARP MAC); profile `other_brand` (a standard Class 2 projector: `CLSS ?` = `2`, an `ACKN` after a seeded random 0 to 10 s, `udp.srch_delay_ms` a range) and an `imitator`; `pj:inject_datagram(from_host, data)` for forged `LKUP` and `ACKN`; hosts not routed stay silent. Power timing: `input.boot_stale_source` (default off, ASSUMED; PTH2 decides); a late TV app is a `timing.<kind>.picture_s` override and lost sets are `input.from_android` = `ignored` (both exist). Audio: `mute.shared`, `avmt10.unmutes`, `volume.reachable_while_muted`, `k01.ack_volume`, each a profile switch whose default a hardware check sets |
| Python fake (`tools/fakepj/`) | the same switches, events and profiles with exactly the same names; `POST /event address` takes `{ host, down_s, notify }`; a second projector in one session; dual-homed; `other_brand`; the search filter; forged datagrams through the control interface; AFC1 in `conformance.py` (a broadcast `%2SRCH`, 12 s of replies) |
| Shared scenarios (`tests/fixtures/projector_scenarios.json`) | `address-change-lkup`, `address-change-silent-old`, `search-two-units`, `search-filtered`, `other-brand-search`, `forged-lkup`, `dual-homed`, `flapping`, `stale-arp`; a boot with a late `picture_s` and sets lost, then landed; `default_source` = home (ERR3 for good, settle); `default_source` = another input; `boot_stale_source` with evidence on (the loop recovers); a `foreground` event within 3 s of a landing (the hold read sees it); a hold read agreeing; the audio scenarios (a mute and a blank interleaved, the key and `AVMT` as one state or two). The Lua and Python twins must agree on each; after both finish the coordinator reruns the scenario specs and sends one fix brief |

`fake-projector-design.md` is amended with them and retires G9.

### 11.2 The fake projector

Specs use `tests/helpers/fake_projector.lua` (`FP` §7.5) attached to the fake
runtime, with the profiles of `FP` §1.8 as `08` corrected them: `ltv3500pro`
for nearly everything; `fixed` to show the driver is not tied to one
connection model; `other_model` and `other_line` for `EP` A4. Faults (`FP`
§5) drive the hard cases: `holder`, `wedged`, `greeting_delay`,
`reply_delay`, `lose_reply`, `reset_mid_reply`, `boot_silent`, `boot_hang`,
`slow_boot`, `hung`, `refuse`, `blackhole`, `ui_busy`, `k01_close`,
`udp_drop`, `wol_ignore`; events `firmware_update`, `factory_reset`,
`connectivity_change`, `replace_unit`, `address`, `mains_off`. End to end,
`tests/e2e/projector_e2e.lua` runs the driver's own flows against the Python
fake through `tests/helpers/real_net.lua` (`FP` §7.6). No other fake is
written.

**Amended 2026-12-03 (V63):** the profiles and switches of §11.1's table are added to the profile list above (`other_brand`, `imitator`, dual-homed and multi-projector networks; `input.boot_stale_source`, `udp.lkup_on_address_change`, `udp.srch_filtered`, `mute.shared`, `avmt10.unmutes`, `volume.reachable_while_muted`, `k01.ack_volume`), in both twins; an unknown behaviour is a switch with a default that a hardware check sets, never a hard-coded guess.

### 11.3 Specs, per module

| Spec | Cases that matter |
| --- | --- |
| `common_tcp_tx_spec.lua` | every outcome of §4.1 with a stub client; the line ends (CR, LF, CR LF, CR CR); empty lines skipped; overflow; `on_line` writes inside the callback; deadlines close the client and ignore the late `OnError`; `done` once, from a timer; `invalidate()` silences late callbacks; the link: one send at a time, closes itself after a timeout and on unsolicited bytes |
| `common_md5_spec.lua` | RFC 1321's vectors; the PJLink specification's vector (`03` §3.3.1, `JBMIAProjectorLink`, `498e4a67`); the placeholder password |
| `pjlink_spec.lua` | every line of §5.2 byte for byte; V23's refusals (`POWR 1`, `POWR 10`, `SVOL`, `INPT 35`, a line without `%`); every reply form of `08` R2.2 with its class; `PJLINK 0 ` with the space; `PJLINK 1` with a lower-case seed; `ERRA`; leading NULs; datagrams with and without CR, upper-case MACs, two items in one datagram |
| `k01_spec.lua` | the v1 frames byte for byte (``k01s`000`` with 0x60); no query rows; never-send ids refused; `k01y`/`k01n` |
| `transport_spec.lua` | greeting → line in one callback; `busy` and the rest doubling; auth required, rejected, cleared by `password_changed`; `not_pjlink`; `no_reply`; the 4660 link opened by a probe and kept; reopened after a timeout; closed on `k01_close`; health states of §6.2 |
| `queue_spec.lua` | one in flight per server and across both, and AC3's exception (`pjlink_slow`: a user input or key on 4660 beside the stuck read, PJLink-only and poll jobs waiting); priorities; coalescing and `superseded`; one key in flight; fallback only when `written = false` (`holder` fault: input via 4660; a key on PJLink that timed out after the write never goes to 4660); query retried once; deadlines; held identity refuses; unsupported marking and its reset on a new `sver` |
| `power_spec.lua` | every row of §6.1; the owner's complaint (AC2) at each idle gap; `ON` before and after `SET_INPUT`, each twice (`EC` R1); `ON`/`OFF` seconds apart (R8); `OFF` while waking; `ON` while turning off; a failed wake and a late boot within `LATE_ADOPT_MS`; both off paths; **the toggle hazard**: `lose_reply` and `reply_delay` on `power_off` never produce a second one, and `OFF_WINDOW_MS` ends in Power Off Failed; no standby without a fresh answer; outside on and off; `boot_silent`, `boot_hang`, `slow_boot`; `STANDBY_LOOKS` both ways; start silent for each `dit`; the update resume and the Director-start drop; V31's guard |
| `wol_spec.lua` | burst pacing, ports 9 and 7, the cap, never without a MAC, stop |
| `inputs_spec.lua` | the table both ways; `INPT ?` `0` and `ERR3`; landed, retried, failed; accepted not confirmed under `holder`; a newer `want` restarts; no input chosen by a poll |
| `keys_spec.lua` | the proxy map; one in flight, extras dropped; holds paced by replies and stopped by `STOP_` or the cap; a late reply (`reply_delay`) ends the hold and is not repeated; `ui_busy`; refused while not ON |
| `picture_spec.lua` | On, Off, Toggle with read-backs; a fresh unit's stored `11`; `UNBLANK_ON_POWER_ON` |
| `identity_spec.lua` | learned, same, unverified, mismatch; the `ACKN` second source; no listener means mismatch holds; override wins; history and Use Previous Projector; Wi-Fi (ARP another MAC, `ACKN` the wired one); `sver` change |
| `listener_spec.lua` | the bind and its failure; the hourly retry; filtering by address and MAC; the flood cap; the search; datagrams without a terminator |
| `store_spec.lua` | schema 1; an unknown higher schema read and never rewritten; malformed values ignored, never deleted; writes only on change |
| `texts_spec.lua` | every text of §10 exactly |
| `surface_spec.lua`, `proxy_spec.lua`, `actions_spec.lua` | variables in order and seeded; rows and variables written only on change; events by id; `TestCondition`; every proxy command of §4.16; notifications only after evidence (AC7); Find Projector, Use This Projector, Use Previous Projector, Test Connection reads only |
| `ledger_spec.lua` (with `tests/fixtures/ledger.lua`) | the frozen frame of §3 against `driver.xml`: proxy, connection ids and classes, capabilities, event ids and names, variable order, conditional and command names and LIST items, writable properties and types (the Hue project's ledger, `HOUSE` `tests/fixtures/ledger.lua`, as the pattern) |
| `complaint_spec.lua` | AC1–AC6 end to end through `driver.lua` and the Lua fake, counting outcomes in `surface:history()` (§4.15) |
| `lifecycle_spec.lua` | add, update in the middle of a wake, Director start, controller boot, delete, address change, address cleared, restore with an empty store (`EC` L1–L18) |
| `tests/e2e/projector_e2e.lua` | a wake, an input, a key, a blank, an off and a `holder` round against the Python fake over real TCP |

**Specs added or amended 2026-12-03** (V37, V63; power-timing §10.7,
address-follow §12.6, av-compliance §5.5):

| Spec | Cases that matter |
| --- | --- |
| `readiness_spec.lua` (new) | `decide` for every branch and boundary: evidence at the second `31` to `34`, a reset by `ERR3` or `0`, the settle from the first contact, 4660's rule with PJLink busy, resting, off and password, `BOOT_WINDOW_MS`, `TVAPP_EVIDENCE` false (default); the recorder's first-mark-wins, reset and clear |
| `delays_spec.lua` (new) | `''`, `'abc'`, negative, `'7.9'`, `'7,9'`, `nil`, over-range, exactly the maximum; both functions |
| `power_spec.lua` | the changed rows of §6.1, and the two UNREACHABLE rows (`ON` wakes as from OFF, which a spec already has; `OFF` fails `not_answering` with nothing sent, which is new); the hold: delay 0, shorter and longer than ready, silence, a Control4 `OFF` at receipt, a second `ON`, a `SET_INPUT` (PT12), an update and a Director start during it, an address follow in BOOTING (kept) and a clear (cancelled), the contact-age rule with PJLink usable, busy, off and password-protected (a new 4660 connection, never the kept-link probe), a 4660-only boot; no hold for a found projector, an outside boot, a late adoption or `told` already `ON`; Power State, `IS_ON` and Powered On identical to delay 0 at each step and under a refresh; Powered Off after a cancelled hold; the landed record waiting for the release while accepted and failed do not; the intent deadline from the delays read at receipt; a stale `tv_run` and recorder (boot, off, boot); `default_source` = home and a late TV app; `hint("address", "follow")` keeps WAKING, BOOTING, ON and SHUTTING_DOWN and sends none of events 1 to 4, a dealer edit still resets to UNKNOWN; `outage` only without a Control4 `OFF`; `silence_confirmed` and Off's failed fresh read waiting on `when_settled`; a late result from the old address dropped |
| `inputs_spec.lua` | the two profiles; the fresh read first; the wait on the verify path and the set path; the recheck; the gap; the window governing; the tries cap; the hold read as observation (`reverted`, nothing sent); `lost` during boot then landed; failed after the window; accepted when PJLink cannot be read; the timers cancelled by `cancel`, `stop` and a newer `want`, and a `want` replacement inheriting the profile |
| `proxy_spec.lua`, `surface_spec.lua` | `ON` held and released; `INPUT_CHANGED` held, sent after `ON`, dropped on cancel and on leaving BOOTING and ON; `takes_input`; `SET_INPUT` key spellings and none; `CONNECT_OUTPUT` logged only; `Surface:power` unchanged with observed ON and the proxy still held; the timing row written as stages arrive; address records outside the tally and the history; volume and mute routing under `AUDIO_FRAME` both ways |
| `address_spec.lua`, `follower_spec.lua`, `finder_spec.lua`, `hub_spec.lua` (new) | address-follow §12.6: every row of §5.2 and §5.3 against the fake runtime's K3 switches, an edit that raises no callback, every driver write updating `known`, pending set, persisted, mirrored and read back from the row, the gates G1 to G11 each failing alone, the caps and `flapping`, undo of a follow and an adoption, the restart during an adoption, the confirmation with ARP modes `tracks`, `lags`, `stale`, `nil` and `device_keyed`, the ladder, every class, the decision, forged and flooded datagrams, election, forwarding, two hubs, a sibling enumeration that is nil, empty or lacks this device |
| `identity_spec.lua`, `listener_spec.lua`, `transport_spec.lua`, `queue_spec.lua` | `adopt` tentative and strict, `settle_adopted`, `drop_adopted`, `check` parked while settling, `locate` gone; candidates for an armed device, `forwarded`, a subscriber (`receiving` true, `bound` false), `search(owner)` refusing `gap` and `hour`; `pjlink_at` (no digest, no health change, one at a time per host, `auth_required` for `PJLINK 1`), the digest gate, `result.host`, the separate counter of ARA4; `quiet`, a state-changing job parked while settling and released, never refused |
| `volume_spec.lua`, `avmt_spec.lua` (new), `picture_spec.lua`, `pjlink_spec.lua`, `k01_spec.lua` | ARA1 to ARA4; a mute inside a blank's set-to-read-back window and a blank inside a mute's; last known blank across a 2x code, `blank_unknown`, the conditional unblank; `AVMT 21` and `20` byte for byte, `31`, `30` and `SVOL` refused; `vol_up`, `vol_down`, `mute_key` and their shapes, the `P` stubs refused |
| `texts_spec.lua`, `actions_spec.lua`, `store_spec.lua` | every text of §10.6 exactly, every placeholder with a field, an unknown placeholder rendering `?`; `Use This Address` in every outcome; `awol.address` shapes |
| `rows_spec.lua` (new) | the address Status states, every Attention item with its clear condition and Control Ports' role and hub, against doubles of `address:info()`, `listener:status()` and `hub:role()` (§10.6), with v1's rows unchanged |
| `ledger_spec.lua`, `awol_ltv3500_driver_spec.lua` | the new rows of §3.2, §3.3, §3.5 and §3.6 with types, ranges and defaults (the type match `^([%u_]+)`); `AUDIO_FRAME` equal to the XML's `has_audio`; the pinned proxy row with the three image attributes; the closures read `Properties` at receipt, empty and non-numeric tables, `first_rows()` resetting the timing row at every late init |
| `complaint_spec.lua`, `lifecycle_spec.lua`, `tests/e2e/projector_e2e.lua` | AC2 once more with the delay at 15 s; PTA1 to PTA7, AFA1 to AFA6 and ARA1 to ARA4 end to end; CT1 to CT17; the AC1 table and the AC7 helper updated for `MUTE_CHANGED` under `AUDIO_FRAME` true while the refusals still pass under false; a wake with a late TV app and lost sets, a follow and an adoption over real TCP against the Python fake |
| `tools/tests/test_make_icons.py` (new) | icons-design §8.4 (as rewritten for the renderer): decoded pixels and structure, `driver.xml` naming exactly the shipped files, no film name, nothing in CI importing the renderer |

### 11.4 Dev-loop checks

On the house controller, a `--dev` build of the real driver in a scratch
room (never the stock device's room), addressed to the VM's live fake
(`FP` §7.2: `tools/fakepj.py serve --live --bind 192.0.2.7 --notify
10.0.2.10:4352 --wol-port 8096`, with `WOL_PORTS` set to `{ 8096 }` through
`tools/devctl.py set` in the dev build only). MAC Address Override is set to
the fake's MAC, so the ARP mismatch path (ARP: the VM's MAC; `ACKN`: the
fake's) is exercised. Runs: a source pick and Room Off on the scratch room;
`holder` on and off; a factory reset event; a Director restart. The session
ends with Use Previous Projector (or the override cleared), the address
cleared and the scratch device deleted, before the release build returns
(`FP` §7.2). No packet goes to the
projector in this check, but the live fake answers searches, so it runs
with the room free.

**Amended 2026-12-03 (V46, V55; address-follow §13.7); one rule for when it
runs and what the device is (second pass).** This check runs **after the settling
pull request**: the hardware session first (the probes measure everything that
freezes the frame, V64), then the settling PR, then this check with a `--dev`
build of the settled frame, then the first beta. So the first device of the real
driver is created under the frame the beta and the house will carry (the proxy,
the connections, the capabilities, the `<config>` elements and the icon pair): no
frame ever changes under a device (a proxy or a connection cannot, FUND
`14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`; a capability
asks for the owner's System Manager reboot), and no first install asks for a
reboot. The device is a **scratch device**: it lives in the scratch room against
the VM's fake with `MAC Address Override` set to the fake's MAC, **is deleted at
the end of every sitting** (after the closing steps below) and **never becomes the
house device**, unlike the Hue project's; the house device is the first beta's,
added at §9.2 C1. Until the settling PR the coordinator verifies through the
specs, the fake runtime and `tools/e2e_projector.sh`, not through the dev loop. A
build whose frame differs from the one a surviving device was created under is
never installed over it: the device is deleted first. **Dev builds ship
`ADDRESS_ADOPT`, `ADDRESS_FOLLOW` and `SHARE_UDP` off, so a new device never
searches on its own**: a fresh device's property table is empty at its first init
and a search would start within seconds, which no Windows session can beat. The
check sets `MAC Address Override` to the fake's MAC first, then turns the flags
on through the Lua command window; then, with the live fake and a second address
on the VM (an alias): an armed device adopts the fake; the fake's `address` event
moves it to the alias and the device follows; an address changed by hand is not
overwritten when the fake moves again; a cleared address stays empty; two devices
share the port. **The real projector answers a search too**; with the override
set it is never adopted (DS5), the room is free, and the check ends as above.

**Note, 2026-12-06 ([`follow-enable-design.md`](follow-enable-design.md) §3 R-d and
§6.2 G-2, #77): this check cannot run on this house.** The house device holds UDP
4352 (`docs/status.md`), so a scratch device of a `--dev` build beside it cannot hear a
search answer or the fake's announcement (`address.lua`'s `can_hear`), is never the
project's only device of this driver, so it never adopts (AF5), and its ARP check
reads the VM's MAC, not the fake's, so no follow to the fake can be confirmed. What
the check was for is covered otherwise: Director's half by the probes of Round 1
(K3a to K3e and K3g on `awol_probe_net` and `awol_probe_projector`, K8 route 1, K16;
that file's §3), the driver's half by Round 3, a real address change of the house
projector on the house device itself
([`composer-checklist.md`](composer-checklist.md) steps 82 to 85). Adoption is not
shown live on this controller: its evidence is K3d, K8, K16, the specs and the e2e.
The checklist's steps 43 to 47 are marked so. Two of this section's premises no
longer hold from beta 6: `config.lua` ships `ADDRESS_ADOPT` and `ADDRESS_FOLLOW` true
(set by Round 1, 2026-12-06), so a `--dev` build carries them on too and the Lua command window
is not needed to turn them on; and a live fake must never carry the house
projector's MAC while a build with following on is installed, since its
announcement would reach the house device as a forged move (G-17, the rule in
[`fake-projector-design.md`](fake-projector-design.md) §7.2). On a controller with no
other device of this driver the check needs its first premise back before it runs: a
`--dev` build whose flags stay off until the window turns them on (the build has no
such switch today). Without it, a new scratch device may adopt the one LTV-3500 Pro
that answers before `MAC Address Override` can be set.

### 11.5 The hardware session of 2026-12-03

Checks this contract adds:

| # | Check | Settles | Changes the projector? |
| --- | --- | --- | --- |
| H21 | 4660 connections: five connect-and-close cycles a second apart, then `FP` C13 (a connection that stays open after an unmatched line); then one connection kept idle 5 minutes and C13's line on it (replaces H6, which needed a query) | V6 | no |
| H22 | optional: the SDR picture-mode command `k01s\00n` for n = the current mode (read from the menu first), the owner reads the mode; restore | V14 (later release) | yes |
| H23 | `%1INPT 32`, `33`, `34` in turn, about 5 s each, the owner reads the source name shown; back to the receiver's input | §3.4 | yes **(32 is HDMI 2 on this unit, seen; 31, 33 and 34 remain.)** |
| H24 | 4660 `k01sB024`, `%1INPT ?`, then `k01sB014` (or the receiver's input) and `%1INPT ?` | V7 (4660 inputs and their read-back) | yes |
| H25 | the dress rehearsal: from the VM, the driver's own sequence in C13's four cycles (off by the path H7 chose, Wake-on-LAN burst, readiness, input with read-back), timing each phase | §6.1 constants | yes |
| K13 | the probes of **both** audio frames (`awol_probe_tv`/`awol_probe_projector` and `awol_probe_fallback`): can a source's audio reach a receiver or soundbar bound to 4000 and to 4001 (class `HDMI` assumed); does Composer accept the HDMI-class audio inputs 3000–3002 and the room classes with `has_audio` True **and** False. **Amended 2026-12-06 by #68 (the owner's decision, [`hdmi-audio-design.md`](hdmi-audio-design.md)):** the HDMI-class half is withdrawn, since 2.0 beta 5 removes 3000 to 3002 | V29, V53 | no (scratch room) |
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
(§8) with the instruction to read [`c4-av-guidelines.md`](c4-av-guidelines.md)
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
