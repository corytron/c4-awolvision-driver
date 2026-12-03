# Power-on timing, readiness and input reliability: design contract

> **Contract, 2026-12-03, second draft (revised after three adversarial
> reviews). Design only: this file changes no code.** It amends
> [`v1-design.md`](v1-design.md) at the places section 10 lists, from the
> owner's replies of 2026-12-03 (his reply 3, the answer to Q1 of
> `v1-design.md` §13; his reply 9, which is his own words on the laser and the
> chain and **not an answer**, because he said he did not understand the laser
> question (`v1-design.md` §13 Q3, still a reading and a recommendation); and
> the facts he gave) and from
> the code as built (`power.lua`, `power_seq.lua`, `inputs.lua`, `proxy.lua`,
> `config.lua`). Until the coordinator folds the amendments into
> `v1-design.md`, this text wins where the two differ. The coordinator files
> the issue from this text (a follow-up of #10).
>
> **Four contracts of the same day touch the same rows**: this one,
> [`address-follow-design.md`](address-follow-design.md),
> [`av-compliance-review.md`](av-compliance-review.md) and
> [`icons-design.md`](icons-design.md). Each numbered its new decisions,
> criteria and checks on from v1's, so in the first drafts V33, AC11, H26 and K17
> were claimed four times over (the folded set does not use H26 to H29: the
> review's checks are H30, H31 and K19, `v1-design.md` §11.5). **This file
> therefore prefixes everything it adds with `PT`**
> (decisions `PT1`…, criteria `PTA1`…, edge cases `PE1`…, hardware checks
> `PTH1`…, Composer checks `PTK1`…, truth rules `TR1`…, questions `PTQ1`…); v1's own numbers are
> given to the four contracts once, at the fold, which is one pull request
> that reconciles all four.
>
> **This file governs the owner's delay.** `av-compliance-review.md` §6.3
> proposes the same thing under the name `Power On Delay` with check `K18`
> and a row `A91`. The two agree on what matters (the delay holds only the
> proxy `ON`, only for a Control4 `ON`, and leaves Power State, `IS_ON`,
> Status, Powered On and the input sequence alone) and differ in names and
> in what is measured. **One name and one check survive: the property is
> `Power On Delay (s)` (PT2) and the Composer checks are `PTK1` and `PTK2`.**
> The coordinator marks §6.3, `K18` and `A91` of the review as superseded by
> this file in the same pull request. **Done 2026-12-03:** the marks stand in
> the review (its §6.3 and its property `Power On Report Delay (s)`, its check
> `K18`, and the delay meaning of `A91`), each pointing at `v1-design.md` V33,
> V38 to V40 and V36.
>
> **Authority after the fold, 2026-12-03 (later the same day).**
> `v1-design.md` now carries the fold (V33 = PT1 to PT13, V38 to V44, V47, V60
> to V62): its precedence block orders the texts as the decision set (V37 to
> V67) and its §13 first, this file for the report delay, readiness, the input
> sequence and the timing row second, v1's earlier text third. That replaces the
> sentence above that this text wins where the two differ, and the decision
> set amends this file in six places, each marked where it stands: **PTQ1 to
> PTQ3 are open questions to the owner, not answered** (section 11; v1 §13 Q14; **superseded
> 2026-12-03: Q14 is answered**, see the settling note above);
> **PTK1 also tests N = 90** (V39; section 10.9); **PTH1 is the first step of
> part C, not step B4** (V44; sections 10.9 and 10.10); **the properties are
> rows 18 to 20** (V60; section 5.1); **the work split of section 10.11 is
> replaced by `v1-design.md` §12.2** (V61, V67); and **A91 is not PT2**
> (section 9). The number clash named above is resolved the same way: this
> file's prefixes stand, and V33 is v1's pointer row for PT1 to PT13.
>
> **Amended again, second pass of 2026-12-03 (`v1-design.md` V39, V41, V44,
> V65, §11.5 and the PTK1 table after V67):** PTK1's three outcomes and the
> pre-decided in-driver fallback `Powered On Delay (s)` replace the open
> choices of PT2, PTQ1 and PTQ2 (sections 5.1 and 11); PTH2 decides by V41's
> rule over four earliest-set boots, not by the "always lands" wording
> (sections 4.3 and 7.4); the hardware steps are those of `v1-design.md`
> §11.5, so the two-cycle C13 and the optional PTH3 of section 10.9 are
> superseded (C0, C10b, four cycles in C13, a required C13b, IRES reads gated
> by PTH1's verdict, the owner's marks); and the ranges of the two delay
> properties stay open until the settling pull request re-confirms them
> (section 5.1). Each is marked where it stands.
>
> Files that more than one of the four contracts edit (`power.lua`,
> `power_seq.lua`, `surface.lua`, `texts.lua`, `store.lua`, the ledger fixture
> and spec, `tools/hwcheck.py`, `tools/probes/awol_probe_tv/`) have **one
> writer for all of them**; the coordinator merges the briefs (10.11).

> **Settled by the hardware session of 2026-12-03 (`v1-design.md` V68, issue #30).**
> PTH1, PTH2 and PTH3 ran (09:31 to 11:20 EST; part A, with PTK1 and PTK2, has not). Their results are
> in sections 4.3, 4.6, 7.4 and 7.5 ("Result, 2026-12-03") and the constants of 10.4 carry
> the settled values: the wake and boot windows 120 s (PJLink answered 41 to 43 s after the wake),
> `BOOT_SETTLE_MS` 1000, `INPUT_AFTER_READY_MS` 0 and the other input constants kept. V68 records that
> `BOOT_SETTLE_MS` and `INPUT_AFTER_READY_MS` depart from the letter of V41's outcome (i) and of 7.4's first
> row, on the evidence. PTQ1 and PTQ4 are answered, PTQ5 does not arise (section 11).

The owner wants Control4 told the projector is on at its first answer, with a
dealer-settable delay for sequencing problems in the rest of the chain; and,
better than a fixed delay, a driver that polls until it knows the projector is
really on and knows how long to wait after that until "an HDMI switch will
reliably switch" (his words; whether he meant the projector's own input select
or the receiver's output coming up is PTQ3, open, and this contract is built
for the first of the two readings). The projector gives no ready signal on any channel, so "knowing" is a ladder of
evidence with measured limits, a read-back that retries, and numbers a hardware
session sets. This contract says exactly what is detected, how, what each
dealer control holds back, what Control4 does about it that is not known, and
what the hardware session must measure.

## Marks, sources and names

Projector facts carry the marks of `v1-design.md`: **UNIT** (seen on the
owner's unit), **FW** (read in AWOL's public firmware, build 20250506, the
build the unit runs), **DOC**, **SPEC** (the PJLink specification as `03`
describes it), **REPORTED**, **ASSUMED**. Control4 facts carry **SDK** with the
reference file, **HOUSE** (measured on this controller by the owner's Hue
project) or **UNDOCUMENTED**: the SDK is silent, and the Composer check that
would settle it is named. **OWNER** marks what the owner said on 2026-12-03.

| Key | Source |
| --- | --- |
| `V<n>`, `AC<n>`, `§n` | [`v1-design.md`](v1-design.md): its decisions, acceptance criteria and sections. Nothing here reuses a number above V32 or AC10 |
| `00`, `02`, `03`, `05`, `08` | [`research/00-summary.md`](research/00-summary.md), [`02-existing-drivers-teardown.md`](research/02-existing-drivers-teardown.md), [`03-pjlink-wol.md`](research/03-pjlink-wol.md), [`05-control4-side.md`](research/05-control4-side.md), [`08-firmware-reread.md`](research/08-firmware-reread.md) (`08` wins over `00` and `04` where they differ) |
| `EP`, `EC` | [`edge-cases-projector.md`](edge-cases-projector.md) (cases R1 to R7 (R1 to R6 in its section 6, R7 in §12.3), checks H1 to H20), [`edge-cases-control4.md`](edge-cases-control4.md) (facts F1 to F28, cases R1 to R19 of its section 4 (R1 to R10 are the power-on cases), checks K1 to K12) |
| `AV` | [`c4-av-guidelines.md`](c4-av-guidelines.md): items A1 to A92 (A91 and A92 added 2026-12-03) |
| `FP` | [`fake-projector-design.md`](fake-projector-design.md) |
| `AF`, `AR` | [`address-follow-design.md`](address-follow-design.md) (its rows FW, CT), [`av-compliance-review.md`](av-compliance-review.md) |
| `PP`, `FUND`, `API`, `XML` | `~/c4-tools/reference/docs-driverworks-{proxyprotocol,fundamentals,api,xml}/source/includes/<folder>/<file>.md` |
| **C4-POWER** | Control4's dealer page on power management options, listed in `AV` section 1 (read through `AR` §6.3) |

Placeholders only: projector 10.0.2.160, controller 10.0.2.10, receiver
10.0.2.170, VM 192.0.2.7, MAC `00:00:5e:00:53:01`.

## 0. The owner's answers this applies

| Owner (2026-12-03) | Where it lands |
| --- | --- |
| Reply 3: the recommendation (Control4 told on **at the first answer**, the question's wording, not his) is ok, "but there needs to be a way to manually set a delay to show power on in the driver in case there are sequencing issues when powering up other devices in the chain" | PT2, PT3; section 5. "Show power on" is read as the proxy's `ON`, the one notification that is how Control4 shows the device on (3.1 fact 4); whether the owner meant the Powered On event too is PTQ2 |
| Reply 9, to the laser question: "I don't understand this question. Laser goes on when a video zone is invoked in the navigator and the chain of equipment power on is handled by normal control4 orchestration. we need to get the delays perfect or better yet poll until we know power is [on], know how long to wait after that until an HDMI switch will reliably switch" | PT5, PT6, PT7; sections 3, 4, 7. **Not an answer to the laser question:** he did not understand it, and his words say the laser goes on when a video zone is invoked. The contract **reads** them as keeping `UNBLANK_ON_POWER_ON` true (a picture left blanked is shown again at a Control4 power-on): the recommendation, built, **not confirmed by him**; explained again in chat at 06:22 and put once more in plain words at 10:41 UTC, no reply to either (`v1-design.md` §13 Q3). The "poll until we know" and "how long to wait after that" parts are what PT5 to PT7 build |
| "the goal is to never use IR" | nothing here uses it; if H7 shows network power-on impossible it is decided then (`CLAUDE.md`) |
| "should be fully AV compliant to C4 best practices" | section 9 |
| His replies 5 to 7 and the project's read-only probe of his unit: the projector was on and on HDMI 2 when read (reply 5); the receiver, a Denon AVR-X2600H (the model is reply 6), feeds the projector's HDMI 2 (reply 5 and his answer to the coordinator's first questions, 2026-12-02 evening, item 4); he said to skip the PJLink password test (reply 7), and the probe's greeting was `PJLINK 0`, no password set (relayed to him in chat at 06:22); the probe's `INPT ?` answered `32` every time | UNIT: code 32 is HDMI 2 on this unit (H23 settles 31, 33 and 34). The house's input is 1001, so examples and checks use HDMI 2 |
| Q14 and Q16 (a), about 09:25 EST on 2026-12-03, as the coordinator relayed them in summary: the delay is to hold the chain's next item until the projector is completely online; Default Source HDMI 2, discrete inputs wanted, CEC off, HDMI Auto Detect off, no sleep timer, no fast boot | PT2, PT3, section 11 (PTQ1, PTQ4); `v1-design.md` §13.1a, V68 |

**Which "HDMI switch".** The owner's words allow two readings: the
projector's own input select (HDMI 1 to 3, AV In), and the receiver's HDMI
output coming up into the projector. This driver sequences only the first
(PT6, PT7); the second belongs to the receiver's driver and Control4
programming, and nothing this driver can do holds the receiver back (3.2). The
design serves the first reading and tells the owner so; PTQ3 asks which one
he meant (put to him in chat as `v1-design.md` §13 Q14 (c); no reply).

## 1. The shape, in short

1. **Nothing reports the projector's readiness**: `POWR ?` is always 1 and
   4660 has no query (V10, `08` R1.1, R2.2). Readiness is therefore an
   estimate from reachability and from what `INPT ?` shows, never a
   measurement. v1's estimate (a PJLink answer and 5 s since the first
   contact) stays the default; the evidence rule and the stage recorder are
   what is new, and a hardware session sets the numbers (PTH2).
2. **Truth and the notification are kept apart, and only the notification
   may lag.** Everything that says what the projector is (Power State, the
   `POWER_STATE` and `IS_ON` variables, Powered On, Turned On Outside Control4,
   Current Input, Status) is observed and **never waits**. The proxy's `ON`
   notification, sent only to answer a Control4 `ON`, may lag by the dealer's
   `Power On Delay (s)` and never leads.
3. **The input is switched only after a read says it must be**, a margin plus
   the dealer's `Input Switch Delay (s)` after the sequence starts, and is
   retried until a read-back agrees, longer inside a power-on than for a lone
   `SET_INPUT`. A read after the landing says whether it stayed; it never
   switches again.
4. **A signal is not read in release 1.** `%2IRES ?` is measured from the VM
   first (PTH1); what a read does to the picture and what it answers with no
   signal are unknown (4.6).
5. **The dealer gets two numbers and one row**: how long to hold the
   notification, how long to wait before the input switch, and the stage
   times of the last power-on to set them from evidence.
6. **What Control4 does with a held `ON` is not documented**, and the
   native Control4 power-delay elements have no documented effect either; two
   Composer checks (PTK1, PTK2) decide whether the property ships at all
   (PT2).

## 2. Decisions

"Pending" names the check and the default the code is built with. The fold
gives each a V number.

| # | Decision | Reason and source | Status |
| --- | --- | --- | --- |
| PT1 | **Truth and notification are kept apart; only the proxy `ON` may lag.** Power State, `POWER_STATE`, `IS_ON` (still "1 in Starting and On"), Powered On, Turned On Outside Control4, Current Input, Control Ports, Status and the timing row follow the **observed** state exactly as in v1. `awol.seen` still follows the observed state. A pending notification is dropped, never sent late, when the observed state stops supporting it. `IS_ON`'s declared statement ("Projector is on or starting"), the manual and the ledger do not change. | OWNER (a delay "to show power on"); V21; AC7. The `ON` and `OFF` notifications only drive the power display of Composer and Navigator, and anything built on the power state is the driver's own job (PP `28_tv_proxy_commands/_27-ON_.md`, usage note); the truth at the moment it is known is always safe to tell (`EC` §4, "What is safe to tell Director"). Keeping the driver's own rows observed removes any question of what a held row means (`AV` A67) and keeps the frozen programming surface unchanged (V25). | Settled |
| PT2 | **`Power On Delay (s)`**, a writable RANGED_INTEGER property, 0 to 120, default 0, whole seconds. When a **Control4 `ON`** wakes the projector, the proxy `ON` is sent at the first contact (the first answer or accepted connection, V21's moment) **plus the delay**. 0 is v1's behaviour, unchanged. The value is read **once, when the `ON` is received**, and kept in the intent. | OWNER; `AR` §6.3 (the same scope, one property, name unified here). AWOL's own Control4 driver has a `Startup Delay Seconds` property (10 to 300, default 90) and its ELAN sibling marks the display on at once and first checks a startup period later: a blind delay for the same problem (`02`). Counting from the first contact is the moment V21 already tells Control4. **Whether holding this notification moves anything in the chain is UNDOCUMENTED (3.1, 3.2): PTK1 and PTK2 gate the property's presence in the first install.** | **Pending PTK1, PTK2.** Built with default 0; if PTK1 shows Director skips an `OFF` for a device it believes off (PE5), or PTK1 has not run, the property is withheld from 1.0 and the fallback `Powered On Delay (s)` ships in row 18's place (V39; PTK1's three outcomes and what ships in each are in the table after V67 of `v1-design.md`) |
| PT3 | **The delay applies only where it would answer a Control4 command**: a boot this driver's wake started (WAKING to BOOTING), or OFF or UNREACHABLE to BOOTING with a Control4 `on` intent running, and only when the proxy has not been told `ON` already. A projector **found** by the first read (UNKNOWN to anything), a boot turned on **outside** Control4, a **late boot adopted** after a failed wake, and an `ON` that arrives after the proxy was told `ON` get no hold: the proxy `ON` goes at once, as v1. | The system ignores unsolicited notifications (PP `116_proxy_and_protocol_best_practices/_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md`; `AV` A18, A19), so a hold on an `ON` that answers no command could move nothing and would only keep the device row wrong for D seconds; a found projector means nothing is being sequenced (V20, `EC` L12; `AV` A72). | Settled |
| PT4 | **Release and cancel.** The hold ends with the proxy `ON` when its timer ends **and** a contact no older than `FRESH_READ_MS` shows the projector still up (a PJLink reply line; when PJLink is unusable, a **new** 4660 connection, never the kept link's probe) **and** the observed state is BOOTING or ON **and** the last Control4 command was not an `OFF`. It is **cancelled, never sent late,** the moment the observed state leaves BOOTING and ON (silence confirmed, UNKNOWN, WAKING, SHUTTING_DOWN, UNREACHABLE), when a Control4 `OFF` is received (at receipt, not at ready), at a stop, and never survives a boot. Nothing else (the input step, the intent ending) cancels or releases it. | A4 (never tell Director what the projector no longer is); the `ON` of a projector that already went away would be the vendor driver's failure (`CLAUDE.md`, the goal). A kept-link probe returns "connected" without a new connect (`transport.lua`, `T:probe`) and proves nothing about the projector. | Settled |
| PT5 | **Readiness keeps v1's rule and defaults, adds a recorder and an evidence rule that ships off** (section 4): ready at the first of (a) `TVAPP_CONFIRMS` consecutive `INPT ?` answers `31` to `34` while `TVAPP_EVIDENCE` is true (default **false**), (b) a PJLink answer and `BOOT_SETTLE_MS` (5 s, v1) since the first contact, (c) while PJLink is unusable, 4660 up and the same settle, or `BOOT_WINDOW_MS` ending with 4660 up (v1's `ready_4660`). A projector found already answering is ready at once (v1). The stage marks (`wake`, `up`, `pjlink`, `tvapp`, `ready`, `told`, `input_landed`) are recorded for the timing row. | OWNER ("poll until we know"). `INPT ?` answers `ERR3` whenever an Android screen is in front (FW, `08` R2.2), so `ERR3` alone cannot end the wait (`EP` R2, F15); what `INPT ?` answers in the first seconds of a boot is UNKNOWN, so evidence cannot be the default: it could declare ready early on a transient (PTH2 decides). With the defaults the driver's readiness is v1's, and **PTA3 pins that**. | **Pending PTH2** (`BOOT_SETTLE_MS` and `TVAPP_EVIDENCE` are set together by V41's rule over four earliest-set boots, 4.3; `TVAPP_CONFIRMS` stays 2, which is what V41's E counts) |
| PT6 | **The input of a power-on** (section 7): the step begins with one fresh `INPT ?`; a read that already shows the wanted input ends it (nothing sent, no delay). Otherwise the first set waits until `INPUT_AFTER_READY_MS` plus `Input Switch Delay (s)` after the step began, a read just before it confirms it is still needed, and the loop runs with the power-on's own limits: sets spaced at least `INPUT_RETRY_GAP_MS` apart, at most `INPUT_TRIES_ON` of them, all within `INPUT_WINDOW_ON_MS` of the first. After a landing that followed a set, one more read at `INPUT_HOLD_MS` **observes only**: a different input there ends the `ON` failed `input_reverted`, and **nothing is sent again**. A lone `SET_INPUT` while on keeps V11's profile. | The firmware answers `OK` before it switches and to any well-formed pair (FW, `08` R2.2); a set lost before the TV app runs is harmless to repeat (absolute, `EP` §7). After a confirmed success the remote wins and the projector's own automatic switching is reported, never corrected (`EP` R1, R3, R4; rule 11). The power-on's longer limits (12 sets in 60 s against V11's 3 in 30 s, and `EP` R2's proposal of 3 in 30 s) are ASSUMED: inside a boot the TV app may take longer than three tries to take a switch; PTH2 measures it and the constants move. | **Pending PTH2**; EP R2's proposal is amended for power-ons only (10.1) |
| PT7 | **`Input Switch Delay (s)`**, a writable RANGED_INTEGER, 0 to 60, default 0, whole seconds: extra seconds before the first set of a power-on, on top of `INPUT_AFTER_READY_MS`. Read once at receipt, kept in the intent. | OWNER ("know how long to wait after that until an HDMI switch will reliably switch"): the margin the driver cannot measure, in the dealer's hands; built for the first of the two readings of his "HDMI switch", the projector's own input select, which PTQ3 leaves open. It overlaps what the native `<power_delay>` might do (PTK2), which is why it is written down as the driver's own sequencing of its own input. | **Pending PTK2** (kept, replaced or documented as an addition) |
| PT8 | **`Power-On Timing`**, a read-only row: the stage times of the last boot the driver watched (section 6). Not persisted, no action; **reset to "No power-on seen since the driver started" at every late init**. | A dealer who must set the two delays needs evidence; any dealer would use it after the first install (`CLAUDE.md`: no one-off tooling). The stages come from reads the driver makes anyway. A property survives a restart (FUND `24_persisting_driver_data/_1-PERSISTINGDRIVERDATA.md`), so late init writes the row itself, as it does for Power State and Current Input (`driver.lua`, `first_rows`). | Settled |
| PT9 | **The driver reads no `%2IRES ?` in release 1** (4.6). Nothing is added to the codec, the routes or the queue. The signal question is measured from the VM with `tools/hwcheck.py` (PTH1, PTH3), outside the driver, as the project rule prefers. | What a read does to the screen is unmeasured (the firmware answers the TV banner's video-information text when there is no timing, `08` R2.2) and its no-signal answer is UNKNOWN (H19); it would gate nothing and fill one cell of a dealer row. `CLAUDE.md`: gather facts from outside the shipped driver. | Settled for release 1; a later contract decides after PTH1 |
| PT10 | **No re-select on missing signal.** Not in release 1 and not specified here beyond 7.5. | A re-select may flash the picture (H15, G2 unmeasured), a late signal is shown by the TV app by itself (ASSUMED), and the signal is not observable (PT9). | Settled |
| PT11 | **Nothing is added to events, variables, conditionals, programming commands or actions.** Powered On means "the driver's best evidence that the projector is up", at ready, never delayed; the dealer's hooks are Powered On, the `CURRENT_INPUT` conditional and Input Changed. The manual says that the input step retries and a key press does not. | V25 and `AV` A62 to A65: every event, variable, conditional and command is forever (`EC` P10). Input Changed fires only for a value different from the last one shown and is not reset at power-off (`surface.lua`), so it is **not** a "picture is up" hook; the manual says to use Powered On plus a timed wait or the conditional. | Settled |
| PT12 | **A `SET_INPUT` that arrives while a Control4 `ON` is running folds into it** and never starts a sequence of its own: `power:takes_input()` is false while an `on` intent exists whose input step has not finished (10.3). | `proxy.lua` decides by `power:ready()` (observed ON), which is true during the pre-set wait and before the input step starts; a second sequence there would bypass the delay and the power-on profile. `Inputs:apply` joins by row, so the first caller would fix the profile. | Settled |
| PT13 | **Polling is unchanged** (V19: 2 s while BOOTING, `POLL_ON_MS` once ready, whatever is pending) and the PJLink thread is budgeted (4.4). | V5, V19, `AV` A69; `08` R2.1. The release already needs a fresh read (PT4), so polling faster during a hold would only load the one-thread server. | Settled; PTA5 guards it |

**Amended, not replaced:** V8 (the boot settle keeps its default; PT5 adds the
recorder), V11 (PT6 adds the power-on profile), V21 (the proxy `ON` is the
first contact **plus `Power On Delay (s)` for a Control4 `ON`**; Powered On is
at ready as before), §6.5, §1.2's `ON` window, `EP` R2's proposal of 3 tries in
30 s (for power-ons only).

## 3. How a room's power-on reaches the driver, and what a delay can do

### 3.1 What is known

**How a room's power-on reaches this driver.** The user picks a source or
presses Watch; Director's pathing selects the best path to the endpoint and
sends the drivers on it their commands. For a display endpoint the expected
set is `ON` (perhaps with `CONNECT`), perhaps `CONNECT_OUTPUT`, and
`SET_INPUT {INPUT = <video id>}` within milliseconds, possibly each burst
twice; Room Off brings perhaps `DISCONNECT_OUTPUT` and then `OFF` (`EC` §4 R1,
R5, R7, R8). That set is **inferred from the one measurement, an AV switch**
(fact 2); it has never been seen for a `tv` or `projector` device (K4). What
the driver does with it is v1's: one desired power, one desired input, folded
(`EC` R1; `v1-design.md` §1.2). What Director and the other drivers do with
the notification the display sends back is the subject of the table.

| # | Fact | Source |
| --- | --- | --- |
| 1 | Control4 expects source and endpoint selection to be its own: the drivers on a path get the on/off, source and input commands and answer with the documented notifications. | SDK: PP `116_proxy_and_protocol_best_practices/_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md` |
| 2 | Measured on this controller (OS 3.4.3) for an AV switch on a room path: a selection brought `ON`, `CONNECT_OUTPUT` and `SET_INPUT` within about 12 ms, sometimes each burst twice 10 to 18 ms apart; Room Off brought `DISCONNECT_OUTPUT` and 15 ms later `OFF`. **Never measured for a `tv` or `projector` endpoint** (K4). | HOUSE, `EC` F16 |
| 3 | No page says Director waits for a display's notification, times out on a missing one, retries after silence or sequences other devices after it. That is **absence of documentation, not evidence of absence**: whether Director ever resends after silence is UNKNOWN (`EC` R3, K4). | UNDOCUMENTED; `EC` R3; `05` §4.1 |
| 4 | `ON` and `OFF` set the power state Composer and Navigator's Devices list show; anything that should happen because the device is on or off is the driver's own job. | SDK: PP `28_tv_proxy_commands/_27-ON_.md`, `_26-OFF_.md` (usage notes) |
| 5 | The system ignores unsolicited notifications (or ones for which no command was sent) and never runs its pathing backwards. The same page asks that a driver that selects other devices by itself make that dealer-selectable; it says nothing about the timing of a driver's own notification. | SDK: PP `116_proxy_and_protocol_best_practices/_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md` |
| 6 | Snap One's TV template restarts its own input retries the moment its device reports power on: the template keys its own logic on the notification, not Director. | REPORTED: its `tv_device_class.lua` (`PowerFlagIs`), read by the research, `05` §4.1 |
| 7 | Whether the proxy fires events of its own, and whether the room's power variable (1010) follows the notification, is undocumented. | UNDOCUMENTED: `AV` A19, A60; checks K12, K5, **PTK1** |
| 8 | AWOL's Control4 driver has a startup delay property (default 90 s; how its encrypted Lua uses it is not read). Its ELAN sibling marks the display on at its single Wake-on-LAN packet and first checks a startup period later. | VERIFIED in the ELAN code, `02` |
| 9 | The receiver and the other drivers of the room get their commands from Director; nothing documented routes a display's notification to them. | ASSUMED (the page of fact 1 has Director send the commands and the drivers send notifications back); HOUSE `EC` F16 for the commands. **PTK1** observes it |
| 10 | The elements `<power_management_method>`, `<power_command_delay>`, `<power_delay>` and `<power_command_needed>` exist in `<config>` of a TV-proxy driver (the XML reference's example is a TV driver's `<config>`), with **empty descriptions**; C4-POWER describes power management options for IR-type devices and names two delays for a device on a controlled outlet without saying what they do. Their effect on a DriverWorks `tv` or `projector` device is unknown: they may make Director itself hold later commands to the device after `ON`. | UNDOCUMENTED: XML `15_common_xml/_53-powermanagementmethod.md` to `_56-powercommandneeded.md`; `05` §2.5; `AR` §6.3; **PTK2** |

### 3.2 Where a delay might help, and where it cannot

| Link in the chain | Does this driver's Power On Delay move it? | Status |
| --- | --- | --- |
| The device's power display in Composer and Navigator's Devices list | **Yes**: the proxy `ON` goes at first contact + D. | SDK (fact 4) |
| The room's own power variable and the Watch flow of Navigator | **Unknown.** They may follow the proxy's `ON`, or ignore it. | UNDOCUMENTED (facts 3, 7): PTK1 |
| Director's commands to the other devices of the path (`ON`, `CONNECT_OUTPUT`, `SET_INPUT` to each, within milliseconds of each other for an AV switch, fact 2) | **Unknown.** If Director sends them without waiting for this device, a later `ON` slows nothing; if it keys on the display's `ON`, a long hold could stall the room's power-on. | UNDOCUMENTED (facts 2, 3): PTK1 |
| Director's handling of a Room Off while the `ON` is held | **Unknown.** If Director skips an `OFF` for a device it believes is off, a held `ON` could leave the projector running after Room Off. This is why PTK1 gates the property (PT2). | UNDOCUMENTED: PTK1 |
| The receiver's HDMI output coming up, HDCP, an Apple TV or Xbox waking | **Probably not**: nothing documented routes this driver's notification to them (fact 9). The dealer's levers are Control4 programming and this driver's **Powered On** event (never delayed here). | ASSUMED; PTK1 observes |
| Control4's native `<power_delay>` and `<power_command_delay>` | **Unknown whether they do for this device what a property does**; they could be the Control4-native lever. | UNDOCUMENTED: PTK2 |
| Programming on this driver's **Powered On** event, `POWER_STATE`, `IS_ON` or their conditionals | **No**: they say what the projector is and fire at ready (PT1). A dealer adds a Delay line after them, or uses a timed wait. | this contract |
| The projector's own input switch after its boot | **Yes, by its own control**: `Input Switch Delay (s)` (PT7). It is the one element of the chain this driver sequences itself. | this driver |
| The projector's boot; when a picture is visible | **No.** One Wake-on-LAN burst starts the boot; nothing slows or speeds it. A picture follows when the input lands (the `CURRENT_INPUT` conditional) and the receiver's signal arrives. | the projector |

So the delay is a lever on **one documented thing** (the device's power
display) and on **two undocumented ones** (the room's reaction, the native
elements). The manual's Sequencing paragraph says exactly that until PTK1 and
PTK2 have run, and is a pending item of the release like the other pending
checks (10.5). A dealer whose trouble is the receiver's HDMI timing fixes it
in Control4 programming.

## 4. Readiness, stage by stage

### 4.1 What the projector offers as evidence

| Evidence | What it shows | Source |
| --- | --- | --- |
| A 4660 connect accepted | the 4660 app runs (it starts at every boot with no delay, accepting about 10 connections a second) | FW `08` R3.3, R3.4 |
| A PJLink greeting and any reply line | the PJLink app serves. Its receiver has the higher priority, so it starts first, within the same second as 4660's (ASSUMED); PTH2 measures both | FW `08` R3.4 |
| `INPT ?` = `31` to `34` | LiveTV runs with that source in front | FW `08` R2.2 |
| `INPT ?` = `0` | LiveTV on a source outside the four. Not counted as evidence: whether a not-yet-running TV app also answers `0` is UNKNOWN (PTH2 reads every boot answer) | FW; UNKNOWN |
| `INPT ?` = `ERR3` | an Android screen is in front (home, settings, an app), **or LiveTV is not up yet**. What `INPT ?` answers in the first seconds is UNKNOWN (PTH2) | FW `08` R2.2; `EP` T4 |
| `%2IRES ?` | `%2IRES=<w> <h>` when the input timing has a non-zero frame rate; otherwise the TV banner's video-information text (class 2 always). The text is UNKNOWN. **Not read by the driver in release 1** (4.6) | FW `08` R2.2; UNKNOWN (H19) |
| `POWR ?` = 1 | never evidence (V10) | FW |
| `%2LKUP=`, `%2POWR=1`, `%2INPT=` datagrams | hints that trigger a read (V18) | FW `08` R2.4 |

### 4.2 The ladder

Each stage is marked once per boot (the first mark wins). The recorder is
reset wherever `first_up` is cleared (silence confirmed, `forget()`), at a new
wake, and by a change of state to UNKNOWN: **not by an address follow that keeps WAKING or
BOOTING** (`AF` FW2, FW16: the state, the intent and the deadline are kept, so
the Wake-on-LAN time base must survive too). Times in the row of section 6 are
from the first Wake-on-LAN packet, or from the first contact for a boot the
driver did not start.

| # | Stage (mark) | Proves | Detected by | Cadence | Deadline | PJLink thread |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | `wake` | the burst started | `wol:start` | one round per 2 s after the burst of 3 | `WAKE_WINDOW_MS` (120 s since V68; 180 s when this was written) | none |
| 2 | `up` | a control port serves | a 4660 connect accepted (the probe), or any PJLink reply | one read every `POLL_TRANSITION_MS` (2 s) while WAKING, PJLink's `INPT ?` and the 4660 probe in turn (V68 item 5; the first wording here, a 4660 probe alone, would have waited for 4660, which answered once in nine wakes) | `WAKE_WINDOW_MS` | one `INPT ?` every 4 s: a connect to a port whose app is not serving yet is refused or goes unanswered and sends nothing, so it holds no thread (the session's own wake loops read `INPT ?` every 2 s from the first packet in all nine wakes, and PJLink first answered at 41 to 43 s every time) |
| 3 | `pjlink` | the PJLink app serves; nothing about video | the first `INPT ?` reply line, `ERR3` included | one `INPT ?` every 2 s while BOOTING, alternating with a 4660 probe after a refusal (v1); while WAKING the two alternate from the start (V68 item 5) | `BOOT_WINDOW_MS` (120 s since V68; 180 s when this was written); then rule (c) of 4.3 | one exchange per 2 s |
| 4 | `tvapp` | LiveTV runs with a source in front | `TVAPP_CONFIRMS` (2) consecutive `INPT ?` answers `31` to `34` from any read of this boot (a poll, the input step's reads); any other answer restarts the count. **Recorded whether or not the evidence rule is on**, because the row is how a dealer and PTH2 see when it happened | the reads the driver makes anyway | none | none beyond those reads |
| 5 | `ready` | the projector takes commands: the moment Powered On fires and the input step starts | the rule of 4.3 | evaluated at each read and at the settle's end | — | none |
| 6 | `told` | Control4 was told `ON` | the proxy `ON` leaving (at the first contact, or the release of a hold) | — | the hold's timer | at most one refresh read (4.5) |
| 7 | `input_landed` | the wanted input is in front, read back: marked at the landing read; the hold read `INPUT_HOLD_MS` later after a set only adds a `reverted` note when it differs | the input sequence (section 7) | set, read at +`INPUT_SETTLE_MS`, gap `INPUT_RETRY_GAP_MS` | `INPUT_WINDOW_ON_MS` | two exchanges per try, one hold read |

After `ready` the poll is v1's `POLL_ON_MS` (30 s), so a boot whose input needs
no set records `tvapp` only if the fresh read and a later read both show a
source; the row says `TV app not seen` otherwise, which does not mean it was
not up.

### 4.3 The ready rule

BOOTING ends in **ready** at the first of:

- **(a) evidence**: `TVAPP_EVIDENCE` is true (default **false**) and the last
  `TVAPP_CONFIRMS` `INPT ?` answers since the first contact are all `31` to
  `34`, with a PJLink answer since the first contact.
- **(b) settle** (v1): a PJLink answer has come since the first contact and
  `BOOT_SETTLE_MS` (5 s when this was written, 1 s since V68) have passed **since the first contact**.
- **(c) 4660 only** (v1): PJLink is unusable for a reason of §6.2 (busy,
  resting, switched off, password), the 4660 link is up and `BOOT_SETTLE_MS`
  have passed since the first up; or `BOOT_WINDOW_MS` ends with 4660 up and
  PJLink never answering (`ready_4660`).

A projector found already answering on PJLink (UNKNOWN to ON) is ready at once
(v1, `power.lua` `came_up`).

The rule is a pure function, `readiness.decide(facts, config)`, returning
`"ready", reason` (`evidence`, `settle`, `k01_settle`) or `"wait", ms` (the
time until the rule can change by itself; nil when only evidence can change
it). v1's counting point (the first contact, not the first PJLink answer) is
kept: the specification's allowance of about ten seconds of unreliable answers
after power-on runs from power-on (SPEC, `03` §3.5), which argues for counting
from the earliest contact, and v1's default of 5 s is not changed without a
measurement.

Why (a) exists and ships off: with the Default Source on an input the TV app
is demonstrably up the moment the code shows, and waiting out a settle would
only add seconds; but a source code in the first seconds might be a stored or
transient value before the TV app takes sets, and a ready that is early on a
guess works against "every command lands the first time". PTH2 reads every
boot answer and decides by **V41's rule, fixed before the session over a
stated sample** (the wording "if a `31` to `34` answer always means a set
lands" of the first draft had no sample and no threshold, and is withdrawn).
The sample is four earliest-set boots: S1, S2 and S3 resumes from standby
after 31 s, after 5 min and after a random gap between the two, by the off
path H7 chose, and S4 a cold boot (off by `%1POWR 0`, step C10b; skipped, with
the reason written down, only if C10 shows Wake-on-LAN cannot wake the
projector from that off). For each boot **L** is the time from the first
contact to the first set whose read-back agrees, and **E** the time of the
second consecutive `INPT ?` answer `31` to `34` (`TVAPP_CONFIRMS` is 2). The
driver's own first set goes at 6 s (`BOOT_SETTLE_MS` plus
`INPUT_AFTER_READY_MS`).

- **(i)** L is at most 6 s in all four boots: keep the defaults.
- **(ii)** Otherwise `BOOT_SETTLE_MS` becomes the whole second above the worst
  L plus 4 s, so the first set goes at the worst L plus 5 s (the settle's 4 s
  margin plus `INPUT_AFTER_READY_MS`'s 1 s: 5 s, the same figure as the
  default `INPUT_RETRY_GAP_MS`, which 7.4 may raise); and `TVAPP_EVIDENCE`
  turns on only if E is at least L in all four boots, so a typical boot ends
  early on two answers `31` to `34` and never before a set can land.
- **(iii)** If E comes before L in any boot: evidence stays off and the settle
  is raised as in (ii).

One miss in four fails (i): four boots cannot show "every time", so the rule
gives no benefit of the doubt. Evidence can end the wait earlier than the
settle only when the settle is above 5 s. The cutover's cycles (`v1-design.md`
§9.2 C4) add samples: a cycle whose `Power-On Timing` row shows a landing
later than the settled constants re-runs the rule with that sample. The
session may not change the rule after seeing the data; a boot that cannot be
used is replaced, not dropped, and the reason goes into the issue before the
settling pull request. Why (b) exists: `INPT ?` shows `ERR3` for good when the
projector's Default Source is its Android home or an app (`EP` R2, F15), so a
rule that waited for a source code would never end in that setting.

The input step does not depend on getting this exactly right: a switch that
goes out too early is lost harmlessly and the read-back loop of section 7
repeats it. Readiness makes that rare; the loop makes it harmless.

**Result, 2026-12-03 (PTH2; `v1-design.md` V68).** The sample ran as four earliest-set boots (the cold boot
of C10b and C13's cycles 2a, 2b and 2c, after standby gaps of 17 s, 31 s, 5 minutes and a random gap; every
off by a path that Wake-on-LAN undoes). Every earliest set, sent at the first PJLink answer, landed on the
first try: **L = 0 s in all four**; the read-back at 2 s showed the new input at 2.1 to 2.3 s; there was no
revert in the 15 s watch. At the first PJLink answer the unit already read `INPT=32` and `IRES=3840 2160`
(Default Source HDMI 2): the source picture had been up since 30.1 to 32.6 s after the wake, about 10 s
before PJLink first answered (41.2 to 42.6 s after the wake in nine wakes; a ping answered at 17.6 to
20.6 s; 4660 did not answer within the timeline's reads except once, at 58 s). **Outcome (i) applies (L is at
most 6 s in all four) and its text says keep the defaults. The settling contract departs from that, on the
evidence and by its own decision (V68):** the sample beats the rule's threshold by the whole 6 s, the owner
asked to poll until it is known and to wait only as long as needed (his reply 9), and the read-back loop makes
an early set harmless; so `BOOT_SETTLE_MS` is **1000** and the first set goes at ready (`INPUT_AFTER_READY_MS`
**0**, 7.4). `TVAPP_EVIDENCE` stays false: by this section's own rule evidence can end the wait earlier than
the settle only when the settle is above 5 s, and no boot needed it.

### 4.4 What it costs on the single PJLink thread

The thread serves one line per connection (V5). The budget, per power-on:

- WAKING: no PJLink exchange (stage 2).
- BOOTING: one `INPT ?` per `POLL_TRANSITION_MS` from the first contact to
  ready, at most one in flight, deadlines `GREETING_MS` and `REPLY_MS`. An
  idle projector greets at once (UNIT), so an exchange holds the thread for
  tens of milliseconds; a booting Android may be slower, and nothing is sent
  while the previous exchange runs. A boot of 60 s costs about 30 reads. Plus,
  once, the four identity strings at the first PJLink answer (v1, §6.1).
- At ready: `picture:after_power_on` (an `AVMT ?` and, when blanked, an
  `AVMT 10`), then the input step.
- The input step: one fresh `INPT ?`; when a set is needed, a recheck read
  after the wait, then per try a set and a read-back; one hold read after a
  landing that followed a set.
- After ready: one read per `POLL_ON_MS` (30 s), whatever is pending.
- At the release of a hold: at most one refresh read (4.5).
- No `IRES` read (PT9), none in standby.

### 4.5 The release's fresh contact

The proxy's `ON` is never sent on evidence older than `FRESH_READ_MS` (3 s).
At the end of the hold's timer: when a PJLink reply line is that recent the
`ON` goes at once; otherwise one `INPT ?` goes first (at `seq` priority) and
the release waits for its answer or for confirmed silence. When PJLink is
unusable (PE16: busy, resting, switched off, password) the refresh is **a new
4660 connection** (the driver closes the kept link and probes, as `poll_job`
already does to see a standby): a probe on an open kept link answers
"connected" without a connect and proves nothing (`transport.lua`,
`T:probe`). `power.lua`'s `fresh()` counts PJLink answers only, so the
release uses a new helper, `contact_fresh()`, over the last answer **or** a
fresh 4660 up, and **never** the kept-link probe.

### 4.6 IRES, as far as it is known, and why the driver does not read it

- FW (`08` R2.2): the reply is `%2IRES=<w> <h>` when the input timing has a
  non-zero frame rate, else the banner's text; the parameter is ignored, so
  `%2IRES ?` (8 characters, over the 7-character minimum) works. `04` records
  the timing as `w h` with a possible rate. SPEC (`03` §4.18) says `<h>x<v>`,
  `-` for no signal, `*` for unknown; this firmware's own form differs.
  Nothing was read from the unit yet (UNIT: no IRES read exists; `ires_q` is
  already in `tools/hwcheck.py` as a read-only entry).
- **Unknown, and decisive:** whether the call that builds the banner's text
  **draws on the screen** (a banner over the picture would be a visible side
  effect of a read), how long it takes on the single PJLink thread, and what
  the no-signal text is (a banner that starts with two numbers would read as a
  signal). `docs/research/08-firmware-reread.md` says "UNKNOWN (H19)" for the text and nothing for
  the side effect.
- What it could prove: the TV app reports a timing for what is in front. It
  does not say which source: the Android home may report a timing too.
- **Why release 1 leaves it out**: it gates nothing (the receiver may be off on
  purpose and Powered On must not depend on a device this driver does not
  control), it would put up to ten more exchanges after every power-on on the
  one thread the house shares, and the question this design adds to his reply 9
  ("is a picture actually up": the coordinator's idea, from the chat of 06:22,
  not his words) cannot be answered by a read whose answer is unknown. PTH1
  reads it from the VM, with the owner watching the screen; PTH3 reads it
  while the receiver's output is away.
- **The gate for a later release**: a later contract may add a signal look
  only if PTH1 shows (1) a read draws nothing on the screen and answers within
  `REPLY_MS`, (2) PTH3 shows a no-signal answer of a fixed shape the parse can
  tell from banner text, and (3) a dealer would use the stage after the first
  install. Then it is observation only (an optional stage of the timing row at
  `poll` priority, at most ten reads, only for a boot the driver started and
  only after the input landed), exempt from the queue's persisted
  "unsupported" learning (a boot-time transient must not disable it until the
  firmware changes). None of that is built now.

**Result, 2026-12-03 (PTH1, step C0; `v1-design.md` V68).** The first `%2IRES ?` drew nothing on the screen
(the owner watched), answered within `REPLY_MS` and read `3840 2160` with a picture and `null` on a no-signal
input, so the read joined the session's timelines and the no-signal reads of C4 and C13. This settles the
positive form and the side effect of the read, and the form of a no-signal answer (`null`, not banner text);
what stays as written is the reason for leaving it out: it gates nothing, and the driver still reads no IRES
in release 1 (PT9). Gate (3) of the list above, that a dealer would use the stage, is for a later contract.

## 5. The dealer controls

### 5.1 The properties

Appended to `driver.xml`'s properties **after Inputs** (v1's row 16, row 17
if `address-follow-design.md` §12.2 lands first; the ledger compares order by
name, so the numbers are given at the fold), before the DEV-ONLY row
(**fixed 2026-12-03 by V60: 17 `Find And Follow Address`, 18 `Power On Delay
(s)`, 19 `Input Switch Delay (s)`, 20 `Power-On Timing`**, none of v1's rows
moving); whole
seconds, never floats (`AV` A53). A property that is empty or not a number, as
a fresh device's table is at its first init (`EC` F28), reads as its default;
a number outside the range clamps to it; a decimal (a comma or a point) is
floored. This is one pure function, `delays.lua` (10.3), used by the driver and
tested alone (`AV` A71).

| Name | Type | Range | Default | Unit | Read | Tooltip (the XML's) |
| --- | --- | --- | --- | --- | --- | --- |
| `Power On Delay (s)` | RANGED_INTEGER, writable | 0 to 120 | 0 | seconds | once, when a Control4 `ON` is received | "Seconds after the projector first answers, in a power-on Control4 started, before Control4 is told it is on. 0 tells Control4 at once. Raise it only if something in the room needs the projector to count as on later. The Power State row and the Powered On event do not wait." |
| `Input Switch Delay (s)` | RANGED_INTEGER, writable | 0 to 60 | 0 | seconds | once, when a Control4 `ON` is received | "Extra seconds to wait, after the projector takes commands, before the driver switches its input in a power-on. 0 switches as soon as a read shows the switch is needed." |
| `Power-On Timing` | STRING, read-only | — | `No power-on seen since the driver started` | — | — | — |

Names, types **and ranges** of the two writable rows are treated as frozen at
the first install (`AV` A80, `EC` F4: what a changed range does to a stored
value is not documented). They are added **before** it. The XML elements are
`<type>RANGED_INTEGER</type>`, `<minimum>`, `<maximum>`, `<default>`,
`<readonly>false</readonly>` and `<tooltip>` (FUND
`15_composerpro_interface_into_the_sdk/_1-PROPERTIES.md`, ranged integer
example; XML `20_properties/_40-minimum.md`, `_45-maximum.md`,
`_30-tooltip.md`). **No property handler is written**: both values are read
where used (at receipt), so `OnPropertyChanged` has nothing to refresh (API
`24_properties/_3-OnPropertyChanged.md`); `replay_properties` finds none.
The driver's own constants `REPORT_DELAY_MAX_S` (120) and `INPUT_DELAY_MAX_S`
(60) repeat the XML's ranges for the clamp.

**The frozen ranges are not final until the settling pull request** (`v1-design.md`
§3.5, §6.4, V39, V60; `EC` §11 item 8). **PTK1** (its longest N is 90, so a
maximum above what passed would be unmeasured; V39) and **PTH2** (the measured
boots and landings: is 60 s of input delay ever too little?) may still move
0 to 120 and 0 to 60 before the first install, and the settling pull request,
which follows the hardware session, re-confirms both ranges against what they
measured; only then are the rows frozen. If PTK1 lands in its third outcome
(unsafe, or not run), row 18 becomes `Powered On Delay (s)` with the same type,
range and default (V39, the table after V67 of `v1-design.md`).

### 5.2 What each delays

| Surface | Power On Delay | Input Switch Delay | Why |
| --- | --- | --- | --- |
| proxy `ON`, when a Control4 `ON` woke the projector (PT3) | **held**: first contact + D | no | the moment V21 already told Control4, plus D |
| proxy `INPUT_CHANGED` | sent after the `ON`, never before; a held one is dropped when the hold is cancelled | no | order (TR4) |
| Power State row, `POWER_STATE` and its conditional, `IS_ON` and its conditional | **not held** (observed) | no | one meaning in one place; the frozen programming surface is unchanged (PT1, PT11) |
| Powered On, Turned On Outside Control4 | **not held** (at ready, as v1) | no | the driver's own truth; a dealer adds a Delay line in programming |
| Current Input row, `CURRENT_INPUT`, Input Changed event | not held | no | they say what is on screen |
| Status, Control Ports, Power-On Timing, Last Action | not held; Status names when Control4 will be told | no | truth rows |
| proxy `OFF`, Powered Off | not delayed; a pending hold is cancelled by an `OFF` command | no | not asked; D1 already waits for confirmed silence |
| Wake-on-LAN, probes, readiness, the unblank | not delayed | no | the projector's own timeline |
| the input set of a power-on | no | **held**: sequence start + `INPUT_AFTER_READY_MS` + the property, and only when a read says a set is needed | PT6 |
| a lone `SET_INPUT` while on | no | no | the delays are for boots |
| the `ON` record (Last Action) | a **landed** record ends at the last of: ready, the input step, the release; **accepted and failed end at once** | | an `ON` is answered when the room has been told; a failure already known is not held back |

### 5.3 "Notify the truth only" stays true

- **TR1** Nothing is told before its evidence: V21 and AC7 hold. The
  notification only moves later.
- **TR2** A pending hold is **cancelled**, never sent late, whenever the
  observed state leaves BOOTING and ON, when a Control4 `OFF` is received, and
  at a stop (PT4). A boot whose hold was cancelled never tells Control4 `ON`.
  `told` stays what it was, so v1's dedupe sends an `OFF` only if the last
  thing told was not `OFF`. The driver's own events are unaffected: Powered On
  fired at ready if ready came, and Powered Off follows silence as in v1, so
  the events always pair.
- **TR3** The release needs a contact no older than `FRESH_READ_MS` (4.5).
- **TR4** The proxy gets `ON` before any `INPUT_CHANGED` of the same boot.
- **TR5** The delay never touches an `OFF`.
- **TR6** Rows that say what is true (everything but the proxy `ON` and its
  following `INPUT_CHANGED`) never wait.

### 5.4 An illustration (not measurements)

**The numbers below are an illustration. What the house unit really does, measured 2026-12-03 (`v1-design.md`
V68): a ping answers 18 s after the Wake-on-LAN packet, the source picture shows at 30 to 33 s, and PJLink
answers at 41 to 43 s, already reading `INPT=32` (the first contact: 4660 was seen answering once, at 58 s, and not
in the reads of the other eight wakes; the driver's wake poll alternates PJLink and 4660, so it notices PJLink up to
4 s late, v1 V68 item 5); the boot settle is 1 s, so ready is at about 43 to 48 s and a landing, when a set is
needed, follows in about 2.3 s (the real modules against the shared fake: Starting at 45 s, On at 46 s, landed
at 46 s with no set and at about 52 s with one).**

A source picked, the house's chain, Default Source on the receiver's input,
so the projector comes up on HDMI 2 by itself; `Power On Delay (s)` 0 or 10;
v1's 5 s settle:

| Seconds from Wake-on-LAN | What happens | D = 0 | D = 10 |
| --- | --- | --- | --- |
| 0 | the burst | | |
| 8 | the 4660 app accepts: the first contact | proxy `ON`; Power State `Starting`, `IS_ON` 1 | Power State `Starting`, `IS_ON` 1 (the same); the proxy `ON` held; Status "Projector starting (0 s); Control4 told it is on at 21:02:18" |
| 9 | PJLink answers `ERR3` | | |
| 13 | ready (settle: 5 s after the first contact) | Power State `On`, Powered On | the same; Status "On, Android home or app; Control4 told it is on at 21:02:18" |
| 13 | the unblank check, then the input step: a fresh `INPT ?` answers `ERR3` | | |
| 14 | after the margin, a recheck reads `ERR3`; `INPT 32` goes out (lost: the TV app is not up) | | |
| 15 | the projector brings up its TV app on its Default Source, HDMI 2 | | |
| 16 | the read-back shows `32`: landed | `INPUT_CHANGED` goes (the proxy `ON` went at 8) | `INPUT_CHANGED` is held: the proxy has not been told `ON` yet |
| 18 | | | the release: the last answer (16 s) is within 3 s, so no refresh read; the proxy `ON` goes, then the held `INPUT_CHANGED` |
| 19 | the hold read shows `32` again | `On: landed in 19 s` | `On: landed in 19 s (…; Control4 told after the 10 s delay)` |

### 5.5 Controls this design does not add, and why

- **A delay on Powered On or on the driver's own variables**: no (PTQ2). They
  say what the projector is; a dealer who wants seconds after them adds a Delay
  line in programming; `v1-design.md` V39 pre-decides the separate property,
  `Powered On Delay (s)` (the fallback of the table after V67), which ships in
  PTK1's third outcome and in every outcome if the owner answers Q14 (b) yes,
  and which can also be added by an update later (`EC` F4).
- **A wait-for-signal option**: no. A signal gate would tie Powered On to a
  device this driver does not control, and the signal is not read (PT9).
- **A "ready settle" or evidence switch for the dealer**: no. They are the
  driver's knowledge (constants a hardware session sets); the dealer's margin
  is the one number the input delay already is.
- **A no-signal re-select**: not in release 1 (PT10, 7.5).
- **Counting the delay from ready**: no (PTQ1). From the first contact is the
  moment Control4 is told today, so the default 0 changes nothing; the timing
  row shows both moments so a dealer can pick D.
- **The native `<power_delay>` and `<power_command_delay>` elements**: not
  declared in `driver.xml`'s `<config>` today (`src/awol_projector/driver.xml`
  has a `<config>` with no `power_*` elements). Their effect on a DriverWorks
  display is undocumented (3.1 fact 10), so they are neither used nor ruled
  out: **PTK2** reads what Director does with them, **before the first
  install**, because adding a `<config>` element to an installed device may
  need a restart that nothing documents. If PTK2 shows Director holds later
  commands after `ON` by that many seconds, the decision is between (a) the
  native element and no `Input Switch Delay (s)`, (b) both, written down as
  overlapping, and (c) neither; until then both properties stay as designed
  and the overlap is written down here.

## 6. Measured timing for dealers

The row `Power-On Timing` shows the stages of the last boot the driver
watched, in time order, so a dealer sets the two delays from what the
projector did instead of guessing. Format (times by `texts.seconds`, from the
first Wake-on-LAN packet):

`21:02 from Wake-on-LAN: port answers 8 s · PJLink 9 s · ready 13 s · HDMI 2 landed 16 s · Control4 told 18 s · TV app 19 s`

Only the stages reached are listed. A stage that did not come says so: `TV app
not seen`, `HDMI 2 not confirmed`, `HDMI 2 landed 16 s, then Android home or
app (not switched back)`. A boot the driver did not start reads `19:02 from the
first answer (turned on outside Control4): PJLink 1 s · ready 6 s · Control4
told 1 s`, with no input stage. The row is rewritten as each stage is reached,
so a dealer can watch it fill. Both moments a dealer needs, when the projector
answered and when it was ready, are in it, with when Control4 was told.

Weighed against `CLAUDE.md`'s rule on one-off tooling: it gathers a fact about
this one house, but any dealer would use it after the first install, because
the two delays have no other evidence; it adds no traffic of its own (the
stages come from reads the driver makes anyway); it adds no action, event or
variable. It is **not persisted** (runtime state is not kept, `AV` A74), and
because a property's value survives a restart, `first_rows()` writes "No
power-on seen since the driver started" to it at every late init, so a dealer
never takes last boot's times for a boot the new runtime watched. The debug
log (Debug Mode On) carries the same stages with milliseconds and each read's
answer.

## 7. Input reliability after power-on

### 7.1 When a set may go out

1. Never before ready (section 4), never at a Wake-on-LAN, never because a
   poll saw another input (`EP` R2: a sequence Control4 started is the only
   thing that switches).
2. The input step begins with one fresh `%1INPT ?` (not the last stored
   value: `inputs.lua`'s `cur` is never cleared at power-off, so a stale
   "HDMI 2" could otherwise pass for this boot's). When it equals the wanted
   input the step ends landed: no set, no delay, no hold read. This is the
   best case, and the manual says how to reach it: set the projector's Default
   Source to the room's input.
3. Otherwise the first set waits until `INPUT_AFTER_READY_MS` plus
   `Input Switch Delay (s)` after the step began (the step begins at ready,
   after the unblank pair), then **one more `INPT ?`** confirms the set is
   still needed (a person with the remote, the projector's auto-detection or
   its Default Source may have changed the input during the wait), and only a
   disagreeing answer is followed by the set. When PJLink cannot be read there
   is no read and the set goes after the wait, ending accepted (7.2 step 6).

The wait and the profile live **inside `inputs.lua`** (a `pre_set_ms` and a
`fresh_first` field of the power-on profile), not in `power.lua` between a
verdict and the apply, so the verify path and the set path cannot bypass them.

### 7.2 The power-on's input sequence

1. After the wait and the recheck, `%1INPT 3x` (the table of §3.4; the codec
   builds nothing else, V23). Its `OK` is a receipt: the firmware answers
   before it switches (`08` R2.2).
2. `INPUT_SETTLE_MS` later, `%1INPT ?`. A code equal to the wanted input is a
   landing.
3. `ERR3`, another code or `0` is a disagreement: the next set goes out when
   `INPUT_RETRY_GAP_MS` have passed since the previous set (not before the
   read-back), while fewer than `INPUT_TRIES_ON` sets have gone out and
   `INPUT_WINDOW_ON_MS` have not passed since the first set. A repeat is only
   ever sent after a read disagreed. **The window governs**: 12 sets at a 5 s
   gap fill it, so the cap by tries is a safety bound, not the limit that
   binds first.
4. After a landing that followed a set, one more `%1INPT ?` at
   `INPUT_HOLD_MS` (a landing that needed no set has none). Equal: landed.
   Different (the projector applied its Default Source, or its auto-detection,
   CEC or an app took the screen): the `ON` ends **failed `input_reverted`**
   with what was seen, Power On Failed (event 5), and **nothing is sent
   again**: after a confirmed success the remote wins and the projector's own
   automatic switching is adopted, never corrected (`EP` R1, R3, R4, rule 11).
   A person's key press inside those 3 s cannot be told from the projector's
   own switching, so the text names both. PTH2 measures whether it ever
   happens; if it does, whether to switch back is the owner's decision, with
   the evidence (PTQ5), and a departure from `EP` R3 and R4.
5. Out of tries or window: failed `input_not_confirmed` with what was seen,
   Power On Failed (event 5), as v1.
6. When PJLink cannot be read, the step ends **accepted**, not confirmed, with
   the queue's reason (v1, AC3): there is no other read-back (`08` R1.1). The
   4660 route of AC3 is unchanged.

The unblank (`UNBLANK_ON_POWER_ON`, `picture:after_power_on`) runs at ready,
**before** the input step, as v1: a blanked picture is shown again at a
Control4 power-on. Its read-back is the stored value only (V13), so an unblank
sent before the TV app is up and lost cannot be seen by the driver; PTH2 has
the owner say whether the laser was lit.

### 7.3 A power-on against a lone input command

| | A lone `SET_INPUT` while on | The input step of a power-on |
| --- | --- | --- |
| Starts | at once (verify first when the last read shows it) | at the step's start (a fresh read first, always) |
| First set | at once | after the margin, the dealer's delay and a recheck |
| Tries and window | `INPUT_TRIES` (3) in `INPUT_WINDOW_MS` (30 s) | up to `INPUT_TRIES_ON` (12) in `INPUT_WINDOW_ON_MS` (60 s) from the first set |
| Between sets | the read-back's settle | at least `INPUT_RETRY_GAP_MS` (5 s) |
| After a landing | nothing | one hold read after a set: observation only |

While a Control4 `ON` is running and its input step has not finished, a
`SET_INPUT` **folds into the `ON`** (PT12): `proxy.lua` asks
`power:takes_input()`, false in that window, and sends it through
`request_on`, which already carries the input; once the step has finished (a
landed record waiting for the hold's release, say) a `SET_INPUT` is a lone one
with V11's profile.

### 7.4 What the checks decide

`INPUT_AFTER_READY_MS`, `INPUT_TRIES_ON`, `INPUT_WINDOW_ON_MS`,
`INPUT_RETRY_GAP_MS` and `INPUT_HOLD_MS` are built with defaults (10.4) and set
by PTH2 **over the same four earliest-set boots as `BOOT_SETTLE_MS`** (S1 to
S4 and the figures L and E of 4.3; `v1-design.md` V41), by thresholds fixed
here before the session. The session may not change them after seeing the
data, a boot that cannot be used is replaced, not dropped, and one miss in four
counts as a miss: four boots cannot show "never" or "always". Where this text
and V41 differ, V41 wins. `v1-design.md` §6.4 and §11.5 name only PTH2 for
these five constants: **the rules for `INPUT_HOLD_MS`, `INPUT_RETRY_GAP_MS` and
the window and tries are the ones written in this section**, and PTH2 applies
them. The figures `tools/hwcheck.py` records per boot are
**L**, **W** (the time from the first set to the landing), the number of sets
sent, **E**, the slowest set-to-agreeing-read-back time **T** seen in the
session (C4's switches from the home screen and every earliest-set cycle: the
time a switch takes, `seconds_to_show`, H15) and **R** (below).

| Constant | Rule over the four boots | Why |
| --- | --- | --- |
| `INPUT_AFTER_READY_MS` | **Stays 1000.** V41's arithmetic puts the first set at the settle plus this margin (6 s with the defaults in case (i), the worst L plus 5 s in cases (ii) and (iii)), and (i) says keep the defaults, so no outcome of the four boots lowers it. The first draft's "becomes 0 if an early set always lands" is withdrawn: what it measured is L, and the rule for L is V41's | the margin costs one second and L's rule already moves the settle |
| `INPUT_HOLD_MS` | **R** is the number of the four boots whose revert watch (the `INPT ?` reads every 2 s for 15 s after the landing, C13's earliest-set cycles and C10b) shows an input other than the landed one. **R = 0: stays 3000** (one read after a landing that followed a set; four clean boots do not show that it never happens). **R of 1 or more: it becomes the whole second above the latest revert seen, counted from its landing, at most 15 s** (the watch's length), so the read falls after the revert, and the owner is asked PTQ5 with the evidence. 0 (off) is the owner's answer to PTQ5 or a later contract's, never a result of PTH2 | the hold read is the only thing that sees a revert; its cost is one read |
| `INPUT_RETRY_GAP_MS` | **Stays 5000 if T is at most 4 s**; otherwise the whole second above T plus 1 s | a repeat must come after a switch in progress has finished (H15) |
| `INPUT_WINDOW_ON_MS`, `INPUT_TRIES_ON` | **Take the largest W of the four boots: the window stays 60000 if it is at most 45 s**; otherwise W plus 15 s rounded up to a whole 15 s. The tries are the window divided by the gap, rounded up, and at least 12 (the window governs, 7.2 step 3). The intent's span of 10.3 is recomputed and stays under `store.MAX_INTENT_S` (3600 s) | the window must outlast the slowest landing with a margin, as a cold boot's late TV app may take longer than a resume's (PE24) |

The cutover's cycles add samples as for V41: a cycle whose `Power-On Timing`
row shows a landing later than the settled constants re-runs these rules with
that sample. A revert (R of 1 or more) is the one result that goes to the
owner: whether to switch back is PTQ5 (a departure from `EP` R3 and R4).

**Result, 2026-12-03 (PTH2; `v1-design.md` V68).** The figures over the four boots: **L = 0 s**, the largest
**W = 2.3 s** (the first set to its landing), the slowest set-to-agreeing-read-back **T = 2.3 s** and **R = 0**
(no revert in the 15 s watch after any landing); E was not needed, evidence staying off. By the table:
`INPUT_AFTER_READY_MS` is **0** (the table says it stays 1000; V68 departs from that row as it does from V41's
outcome (i), for the reason given in 4.3), `INPUT_RETRY_GAP_MS` stays **5000** (T is at most 4 s),
`INPUT_WINDOW_ON_MS` stays **60000** and `INPUT_TRIES_ON` **12** (W is at most 45 s), and `INPUT_HOLD_MS`
stays **3000** (R = 0). `INPUT_SETTLE_MS` stays 2000: a discrete selection shows on the screen 0.3 s after the
set and the read-back at 2 s agreed every time. No revert showed, so PTQ5 does not arise.

### 7.5 No-signal recovery: not in release 1

Re-selecting the input after N seconds without signal is a state change that
can flash the picture, and in the cases that matter it may do nothing:

- A **late signal** (the receiver or its source still waking) is shown by the
  TV app when it arrives (ASSUMED, PTH3 measures it): a re-select adds a flash
  and nothing else.
- A **failed handshake** is the source's or the receiver's, and the projector
  does not control it; a re-select toggles the projector's side only, which may
  or may not restart the handshake (UNKNOWN).
- The signal is **not observable with confidence** (4.6), and the driver reads
  none in release 1.

PTH3 measures both cases from the VM. If it finds one a re-select cures and an
early flash is acceptable, a later contract decides whether a dealer property
exists; properties may be added by an update (`EC` F4, F5, reboot need
ASSUMED, PE3). Until then the dealer sees in the timing row that the input
landed and looks at the receiver when no picture arrives.

**Result, 2026-12-03 (PTH3, step C13b; `v1-design.md` V68).** With the receiver switched off, the receiver
passed a source through in standby; the no-signal moment lasted only a few seconds and reads 5 s apart never
caught it. So the session saw no late signal or failed handshake that a re-select could cure, and nothing
here changes: no recovery in release 1, no `SIGNAL_*` constant (PT9, PT10).

## 8. Lifecycle and corner cases

This enumeration extends the two edge-case notes (`EP`, `EC`) for the cases the
new timers add. What this feature does by itself is bounded: timers and
retries **inside a power-on a Control4 command started** (the notification
hold, the pre-set wait, the repeated sets, one hold read). It does not act
over the life of the system (no sync, no import, no creation or removal of
anything), which is the class of automation `CLAUDE.md`'s "edge cases before
automation" is written for; the lifecycle cases of both sides were enumerated
in `EP` and `EC` for the v1 `ON` sequence this one extends. The design agent
that wrote this table had no way to start research agents, and its first draft
said the coordinator may run one round on rows marked UNKNOWN before the briefs
go out. **No such round is scheduled** (`v1-design.md` §12.2 has none): **the
three adversarial reviews this draft went through stood in for it**. The one
row marked UNKNOWN, PE5 (what Director does with a Room Off while the `ON` is
held), is settled by a Composer check, PTK1, which no reading of the documents
can replace, and PE3's ASSUMED (no reboot for an added property) by the first
update after the first install. A = automatic, O = offered, F = forbidden
without a click.

| # | Case | Decision |
| --- | --- | --- |
| PE1 | A fresh device's properties are empty at first init (`EC` F28), or hold a non-number | A: both delays read as 0; a number out of range clamps, a decimal floors; the value is logged at debug. Specs set `''` and `'abc'` explicitly (the fake's `declared_properties` returns each `<default>`, so a fresh table is not empty unless a spec makes it so) |
| PE2 | The dealer changes a delay during a boot | A: **both delays are read once, at receipt** and kept in the intent; the running `ON` keeps them (its deadline was computed from them); the next `ON` uses the new ones. An `ON` resumed after an update reads them at the resume |
| PE3 | An update adds these properties to a device installed earlier | A: allowed (`EC` F4). **ASSUMED**: no reboot (properties are not capabilities; `EC` F5 covers `<capabilities>` only) and the new rows read as empty or their defaults (PE1 covers either result). The first update after the first install checks it (a step of `docs/composer-checklist.md`: read the new rows' values and note whether "Restart Director?" appears). Moot before the first install |
| PE4 | Silence is confirmed while a hold is pending | A: the hold is cancelled (TR2); Control4 was never told `ON`; Powered On had fired at ready if ready came, and Powered Off follows as in v1, so the events pair. The `ON` record ends `failed turned_off_again` as v1 |
| PE5 | Control4 `OFF` (Room Off) arrives while a hold is pending | A: the hold is cancelled **at receipt**, not at ready; the off sequence starts at ready as v1 (R6). **UNKNOWN (PTK1)**: if Director believes the device off because its `ON` was held, it may skip the `OFF`; then the projector stays on with Control4's room off. That risk is why PTK1 gates the property (PT2) |
| PE6 | A second `ON` or a `SET_INPUT` while a hold is pending, or while the input step runs | A: folds into the running `ON` (PT12); the hold is unchanged; the longer profile wins because there is only one sequence |
| PE7 | A Director start or an update while a hold is pending | A: the timers die; at late init the projector is found on, which gets no hold (PT3): proxy `ON` at once, Powered On by `awol.seen` (it said off at BOOTING, so it still fires), Turned On Outside Control4 only if no `awol.intent` was found. An update resumes the `ON` (V20) and reads the delays then. The hold is shortened by the restart; written down, rare |
| PE8 | The address changes or is cleared while a hold is pending | A, per state: a **follow** that keeps WAKING or BOOTING (`AF` FW2, FW16) keeps the hold, the stage marks and the Wake-on-LAN time base; the release's fresh contact is read at the address then bound. A change that sends the state to UNKNOWN (a dealer edit, a clear) cancels the hold (TR2) as v1's `address_changed` does. A moved-while-on projector first read at its new address is **found**: no hold |
| PE9 | The delay is longer than the boot | A: told at first contact + D; Powered On at ready, earlier; the input step may land before the release, its `INPUT_CHANGED` held until after the `ON`; the `ON` record ends at the release, naming the delay |
| PE10 | The delay is shorter than readiness | A: the proxy `ON` goes at first contact + D, before ready; Powered On at ready: as D = 0 in order |
| PE11 | The projector is turned on outside Control4, or found on at a start | A: no hold (PT3); proxy `ON` at once as v1; no input step; the row reads "turned on outside Control4" with no `told` delay |
| PE12 | A network blip | A: silence confirmed then answering: if a Control4 `ON` runs it ended `turned_off_again` (v1), else it is an outside boot with no hold. UNREACHABLE (`BOOT_WINDOW_MS` of refusals, 120 s since V68) sends no `OFF`, so `told` stays `ON`: the next answer tells nothing again and arms no hold (a hold arms only when it would tell) |
| PE13 | Default Source is the Android home or an app | A: `INPT ?` is `ERR3` for good; ready by settle (b); the input step sets and reads back; the row says `TV app not seen`. O: the manual's setup step (Default Source = the room's input) |
| PE14 | Default Source is another input than the wanted one | A: evidence (a) if it is on, else settle; the fresh read disagrees; wait; recheck; set; hold read |
| PE15 | Default Source is `Last Time` | A: the projector comes up on whatever it showed at standby: the wanted input (no set at all) or another (PE14). Nothing to decide; the fresh read tells which |
| PE16 | PJLink is switched off, held by another system or asks a password | A: the first boot after PJLink is switched off still tries `INPT ?` and is refused (the transport enters `off` only after `BOOT_WINDOW_MS` of refusals), so ready comes by `ready_4660` at `BOOT_WINDOW_MS` (120 s since V68; 180 s when this was written), and by rule (c) once the transport says `off`; the hold's release uses a new 4660 connection (4.5); the input step ends accepted, not confirmed; Attention as v1 |
| PE17 | The receiver is off or slow: no picture | A: the `ON` lands, Powered On fires; nothing in the driver sees the missing signal (PT9); the manual says so. F: gating anything on a signal; re-selecting (PT10) |
| PE18 | The projector flips input after the landing (Default Source applied late, USB/HDMI auto-detection, CEC, the stick in the bay, a remote press) | A: the hold read (7.2 step 4) catches it within `INPUT_HOLD_MS`: failed `input_reverted`, **no re-send** (`EP` R1, R3, R4). Later changes are ordinary outside changes (Input Changed, never corrected). PTQ5 if PTH2 shows it happens |
| PE19 | An input set is lost during the boot | A: repeated after each disagreeing read, at least the gap apart, within the window and the tries; then Power On Failed `input_failed` with the tries |
| PE20 | A firmware changes what `INPT ?` shows in boot | A: evidence never fires (or the rule is off); the settle (b) governs; nothing fails (`EP` S6) |
| PE21 | A firmware update or a factory reset restores Default Source, the auto-detection switches and CEC | A: v1's "settings reset" Attention stands (`EP` S5, S7); a house may move from PE14 to PE13 without any driver change, because the loop handles every case; the timing row shows it. F: re-applying settings |
| PE22 | Two devices of this driver | A: each has its own delays, stages and row |
| PE23 | A project restore | A: the properties come back with the project; the row is reset at late init (PT8) |
| PE24 | **Boot kinds**: a resume from standby, and a cold boot (the `shutdown` off path, a power cut, a long remote press) | A: the driver does not classify them; the settle, the read-back loop and the 60 s window from the first set span both. The fake's ASSUMED profiles (`timing.resume` 4/5 s, `timing.cold` ports at 45 s and a picture 30 s later) show why the window must be longer than the 30 s of a lone `SET_INPUT`. PTH2 measures both kinds (C8, C9, C10, C10b, C13). The timing row shows the numbers; if a cold boot's TV app is later than the window, `INPUT_WINDOW_ON_MS` widens by the rule of 7.4 (a constant) |
| PE25 | A late boot after a failed wake (`power.late`, `adopted`: a boot within `LATE_ADOPT_MS` is taken as that `ON`'s) | A: no hold (the intent ended and Power On Failed already fired, so nothing waits for an `ON`): proxy `ON` at once; the asked input still applies with the profile and the delays stored in the adopted intent; the row says "late boot after a failed wake" |
| PE26 | A Control4 `ON` arrives during a boot already told `ON` (an outside boot, D = 0, a found projector) | A: no hold (already told); the `ON` folds and applies its input with the profile |
| PE27 | Room Off or an address change during the pre-set wait or the retries | A: `request_off` cancels the input sequence as v1 (`inputs:cancel`); every timer of the sequence dies with it (10.3's cancel table) |
| PE28 | A controller reboot during a hold | as PE7 |

## 9. Control4 guidelines

Items of [`c4-av-guidelines.md`](c4-av-guidelines.md) that apply. No new
departure. **Corrected 2026-12-03 (V36, V54):** the earlier remark here that the
row `A91` that `AR` §6.3 proposed "is this contract's PT2" is withdrawn. A91 is
now "send the documented notification for each command received" (the audio
frame's `MUTE_CHANGED`, `AR` §5.4) and A92 is "a source command alone while the
display is not ready: keep the wake"; **PT2 is not A91**. The delay's
compliance rests on A4, A5 and A22 below and has no row of its own, so whoever
folds the review into the checklist adds none for it.

| Id | How this meets it |
| --- | --- |
| A3 | `ON` is still Wake-on-LAN, readiness, then the input; the delays change only when Control4 is told the proxy `ON` and when the projector's input is set |
| A4 | The proxy `ON` follows evidence and is only ever later, never earlier; it is cancelled when the evidence goes; no command is echoed as done (TR1 to TR3) |
| A5 | Neither display proxy has a warm-up notification; the moment that counts as on for the room is the driver's, and here the dealer's (PT2); Power State, Status and the timing row show the progress. The Power On Delay is justified by the owner's request and the possible `<power_delay>` (3.1 fact 10), not by PP `116_proxy_and_protocol_best_practices/_1-AVPATHINGUNSOLICITEDNOTIFICATIONSANDCONTROL4UI.md`, whose dealer-selectable rule concerns drivers that select other devices |
| A7 | `INPUT_CHANGED` only after a read-back, and after the `ON` (TR4) |
| A8 | The wanted state keeps its deadline, now extended by both delays and the longer input window; `SET_INPUT` before or after `ON` folds as in v1 (PT12) |
| A18, A19 | Nothing here acts on an outside change; a projector found on or turned on outside Control4 gets no input step and no hold (PT3), so the unsolicited-notification rule is not leaned on |
| A21 | Unchanged (D1) |
| A22 | The queue and the intents work in any order of `ON` and `SET_INPUT`, each possibly twice; what Director sends and in which order is undocumented (K4) and PTK1 extends it |
| A48 | The two writable rows carry tooltips; the timing row is read-only |
| A51 | Status says what the driver is doing and when Control4 will be told, as a clock time ("Control4 told it is on at 21:02:18") so it never goes stale between refreshes |
| A53 | Whole seconds; RANGED_INTEGER; no floats; no property handler, so the driver's own `UpdateProperty` not calling `OnPropertyChanged` is not relied on |
| A55, A82 | The manual's property table, its Sequencing paragraph and the changelog line are part of the change (10.11) |
| A61 to A65, A79 | No event, variable, conditional or command is added or changed; `IS_ON`'s statement stays; the frozen frame only gains two writable properties and one read-only row |
| A67 | The same words in rows, events, variables, conditionals and the manual: the driver's own rows never wait, so one word means one thing |
| A68 to A70 | Polling is bounded (4.4); timers and callbacks only; one exchange in flight; no IRES read |
| A71 | Properties are empty at first init and read as their defaults (PE1); the delays are read at receipt, in `OnDriverLateInit`'s lifetime, never in `OnDriverInit` |
| A72 | Start-up reads and never acts; a projector found on gets no hold and no input step |
| A73 | The hold's timer joins power's `TIMERS` list and dies at `stop()`; the input sequence's timers die with `inputs:stop()` (10.3's cancel table) |
| A74 | The delays are settings (properties); the stage times are runtime and not persisted; `awol.seen` still only seeds variables and decides events, and still follows the observed state |
| A75 | A held notification and a kept `ON` have deadlines and say so in Status and Last Action |
| A80 | The two writable names, types and ranges are final at the first install, after the settling pull request has re-confirmed the ranges against PTK1 and PTH2 (5.1) |

## 10. Everything this changes

### 10.1 `v1-design.md` §2 (decisions) and the notes it rests on

Add PT1 to PT13 of section 2 above (the fold gives them V numbers). Amend V8
(the boot settle keeps its default; PT5 adds the recorder), V11 (PT6's
power-on profile), V21 (the proxy `ON` is the first contact **plus the
dealer's delay for a Control4 `ON`**; Powered On at ready as before). §13 Q1 is
answered: at the first answer, with the delay of PT2. `EP` R2's proposal of 3
tries in 30 s is amended for power-ons (12 in 60 s, PT6, ASSUMED until PTH2).
V19 is **not** amended. Observed in v1 and **not changed here**, for the fold's attention: `IS_ON` is 0 in SHUTTING_DOWN and UNREACHABLE while the proxy was told `ON` and stays so until confirmed silence (D1), so the variable and the proxy already differ there.

### 10.2 The release-1 frame (§3)

| Item | Change | Reboot? |
| --- | --- | --- |
| §3.1 header, capabilities (§3.2), connections (§3.3), the input table (§3.4) | none | no |
| §3.5 properties | add `Power On Delay (s)` and `Input Switch Delay (s)` (writable, RANGED_INTEGER, frozen in name, type and range), `Power-On Timing` (read-only, free to change), after `Inputs` | no (ASSUMED, PE3) |
| §3.6 actions, §3.7 events, §3.8 variables, §3.9 conditionals, §3.10 commands | none (PT11); `IS_ON`'s statement stays | no |
| §3.11 persisted keys | none: `awol.seen` is unchanged; no new key | no |
| `<config>` | none (PTK2 may add `<power_delay>`; decided before the first install) | UNKNOWN for an installed device |

Nothing in this change touches `<capabilities>`, a connection, the proxy, an
event id, a variable, a conditional or a command, so it is **expected** to need
no controller reboot, even as an update to a device installed earlier: that is
an inference from `EC` F4 and F5 (ASSUMED, PE3), checked by the first update
after the first install. The ledger spec gains the three properties.

### 10.3 Interfaces (§4)

`pjlink.lua`, `queue.lua`, `config.lua`'s `ROUTES`, `tests/fixtures/pjlink_lines.lua`
and `pjlink_spec.lua`: **unchanged** (PT9). V23's never-send list still refuses
`IRES_Q`, and the refused-name assertions stay.

`delays.lua` (new, pure; `driver.lua` is at 820 lines, so the closures live
here)

```lua
delays.report_ms(raw, cfg) -> ms     -- raw = Properties["Power On Delay (s)"]; '' / non-number / negative -> 0;
delays.input_ms(raw, cfg) -> ms      -- a decimal floors; above REPORT_DELAY_MAX_S / INPUT_DELAY_MAX_S clamps
```

`readiness.lua` (new, pure plus a small recorder)

```lua
readiness.decide(f, cfg) -> "ready", reason | "wait", ms | nil
-- f = { now, first_up, last_pj_answer, tv_run, pj_unusable, k01_up }; rules (a), (b), (c) of 4.3
local st = readiness.stages()
st:reset(kind, at)             -- kind "wake" | "first_answer"; t0
st:mark(name, at)              -- "wake" "up" "pjlink" "tvapp" "ready" "told" "input_landed"; first wins
st:since(name) -> ms | nil     st:list() -> { { name, ms }, ... } in time order     st:clear()
```

`power_hold.lua` (new; installs on power's object as `power_seq.lua` does; `power.lua`
is at 501 lines and `power_seq.lua` at 487, so **all new logic goes in new
files** and the edits to the two existing ones are the few lines named below)

```lua
-- ctx additions: delays: report_ms = fn() -> ms, input_ms = fn() -> ms, on_timing = fn(list, kind, at_epoch)
H:hold_wanted(old, it) -> ms | nil  -- nil unless PT3: `old` is WAKING (or OFF/UNREACHABLE with a Control4 `on` intent `it`),
                               --   told ~= "ON", and it.report_ms > 0; never for UNKNOWN (found), an outside boot or a late adoption
H:hold_arm(ms)                 -- arms timer "report"; self.hold = { due, due_epoch }
H:hold_release()               -- timer end: PT4 checks, the refresh read of 4.5 if needed, then tells
H:contact_fresh() -> bool      -- the last PJLink reply, or a fresh 4660 up, within FRESH_READ_MS; never the kept-link probe
H:hold_cancel(why)             -- disarms, self.hold = nil; from request_off it also calls on_state(obs, obs,
                               --   { reason = "report_cancelled", events = {} }); from set_state its own on_state follows
pw:state() adds: report_at (epoch | nil, the time the proxy `ON` will go), reported = (told == "ON"),
                 stages (readiness:list()), stage_kind
pw:takes_input() -> bool       -- obs == "ON" and not (an `on` intent whose input step has not finished); proxy.lua uses it
                               --   in place of ready() for SET_INPUT; ready() (obs == "ON") is unchanged for keys and the rest
```

The edits to existing power files (each stays within about 20 lines of its
present size; if a change would take either past 520 lines the agent moves a
whole existing function to a sibling file and says so, never the new code):

- `power.lua`: `TIMERS` gains `"report"` (so `stop()` disarms it); `new_intent`
  reads `ctx.delays` once (`it.report_ms`, `it.input_ms`) and its span becomes
  `WAKE_WINDOW_MS + BOOT_WINDOW_MS + report_ms + INPUT_AFTER_READY_MS +
  input_ms + INPUT_WINDOW_ON_MS + INPUT_HOLD_MS` for an `on` intent (at most
  about 604 s, under `store.MAX_INTENT_S`); `set_state` decides the hold
  **before** it computes `tell`: on entering BOOTING it asks `hold_wanted`
  and arms; `tell == "ON"` is skipped while `self.hold` exists, so ready does
  not tell Control4 early; on leaving BOOTING and ON it calls `hold_cancel`;
  `request_off` calls `hold_cancel("off")` at receipt; `state()` and
  `takes_input()` as above. `on_state` itself is unchanged: the release is
  `on_state(obs, obs, { reason = "report_released", proxy = "ON", events = {} })`,
  which `Proxy:state` already acts on (`why.proxy`), `Surface:power` treats as
  a no-op (the observed word and `IS_ON` are re-written unchanged, no events),
  and `refresh()` follows.
- `power_seq.lua`: `came_up` marks `up` and resets the recorder per 4.2;
  `check_ready` and `ready_now` call `readiness.decide`; `contact_up` marks
  `pjlink`; `note()` feeds `tv_run` from `input_read` results (a code `31` to
  `34` extends the run, anything else resets it) and marks `tvapp` when it
  reaches `TVAPP_CONFIRMS`; `silence_confirmed` and `forget()` reset `tv_run`
  and the recorder wherever they clear `first_up` (a stale run would make rule
  (a) true at the next boot's first read); `become_ready` marks `ready` (its
  `announced`, `evs` and `outside` logic is **unchanged**: events are at
  ready); `apply_on` defers a **landed** record to the release when
  `self.hold` exists (the intent keeps `landed_wait`; `hold_release` ends it),
  while accepted and failed end at once; `apply_steps` passes the power-on
  profile to `inputs:apply`.
- A hold's timer and the release's refresh read are **not** disarmed by
  `end_intent`: the hold belongs to the boot, not to the intent.

`inputs.lua`

```lua
s:apply(from, done)            -- from "power" | "resume": the power-on profile of PT6; "proxy" | "programming": V11's
-- profile = { tries, window, gap, hold, pre_set_ms, fresh_first }:
--   V11's  { INPUT_TRIES, INPUT_WINDOW_MS, 0, 0, 0, false }
--   power  { INPUT_TRIES_ON, INPUT_WINDOW_ON_MS, INPUT_RETRY_GAP_MS, INPUT_HOLD_MS,
--            INPUT_AFTER_READY_MS + it.input_ms, true }
-- done detail gains: sets = n, landed_ms, held = true | nil, reverted = "android" | "other" | <name> | nil
```

`pre_set_ms` is counted from the step's start; the window from the first set.
A `reverted` hold read is not sent on: `power_seq` ends the `ON` failed
`input_reverted` (`power.REASONS` and `texts_reasons.lua` gain the key). A
second `apply` for the same row joins the running sequence and the **longer**
profile wins, though PT12 makes that case rare. `Inputs:cancel` and `stop`
cancel every timer of the sequence, the pre-set wait and the hold read
included. `inputs.lua` is at 398 lines; if the profile pushes it past the 500
aim the agent moves the sequence into `inputs_seq.lua` and says so.

`proxy.lua`: `Proxy:input` keeps `INPUT_CHANGED` back while
`power:state().report_at` is non-nil and `Proxy:state` sends the held one right
after it sends `ON` (TR4); `Proxy:state` drops a held `INPUT_CHANGED` whenever
`new` is neither BOOTING nor ON and on `why.reason == "report_cancelled"`; `set_input` asks `power:takes_input()`
instead of `ready()` (PT12).

`surface.lua`: `sf:timing(text)` writes the row. `Surface:power` is **not
changed**. `texts_timing.lua` (new; `texts.lua` is over its size aim) holds
`timing_row`, `none`, the Status suffix `told_suffix(report_epoch)` ("Control4
told it is on at hh:mm:ss") and the detail of a landed `ON` that waited;
`texts.status` appends the suffix for BOOTING and ON while `report_at` is set.
`texts.REASONS`/`texts_reasons.lua` gain `input_reverted`.

`driver.lua`: builds `delays`, passes the two closures to power's ctx
(`Properties["Power On Delay (s)"]` and `["Input Switch Delay (s)"]`, which
carry spaces and parentheses, so the exact keys are the XML's names); wires
`on_timing` to `surface:timing`; **`first_rows()` writes the none text to
`Power-On Timing` at every late init**; `status_of()` passes `report_at`.
No property handler.

**What cancels what**

| Timer or wait | Owner | Armed | Cancelled by |
| --- | --- | --- | --- |
| `report` (the hold) | `power_hold` | entering BOOTING when PT3 holds | the release; observed leaving BOOTING and ON; a Control4 `OFF` received; `stop()`. **Not** `end_intent` |
| the release's refresh read | `power_hold` | the hold's timer ends with no fresh contact | its answer; the same causes; a token guards a late callback |
| pre-set wait, settle, gap and hold-read timers | `inputs` | inside the sequence | `Inputs:cancel` (an `OFF`, an address change to UNKNOWN, silence, the `ON`'s deadline), a newer `want`, `stop()` |
| `settle`, `boot`, `poll` … | `power` | as v1 | as v1 |

### 10.4 Transitions (§6.1), windows (§1.2), constants (§6.4), messages (§6.5)

**§6.1**: the rows below replace "WAKING answer or up", "OFF answer or up, no
intent", "UNREACHABLE answer or up", "BOOTING ready" and "BOOTING
`BOOT_WINDOW_MS` ends…" only where they name what Control4 is told; the rest
stand.

| From | Event | Guard | To | Actions | Control4 is told |
| --- | --- | --- | --- | --- | --- |
| WAKING (or OFF, UNREACHABLE with a Control4 `on` intent) | answer or up | a Control4 `on` intent, `Power On Delay (s)` > 0 (PT3) | BOOTING | marks `up`; `wol:stop`; `identity:check`; the `report` timer armed for the delay | Status "Projector starting; Control4 told it is on at hh:mm:ss"; **no proxy `ON` yet**; Power State `Starting`, `IS_ON` 1 as v1 |
| WAKING, OFF, UNREACHABLE | answer or up | delay 0, no intent, an outside boot, a late adoption, or `told == "ON"` | BOOTING | as v1 | proxy `ON` and `IS_ON` 1 now, as v1 |
| UNKNOWN | answer or up | — | ON (found) when PJLink answered, else BOOTING | as v1; no report timer (PT3) | proxy `ON` at once; Powered On at ready for a BOOTING found |
| BOOTING | a PJLink reply | the first | BOOTING | mark `pjlink` | — |
| BOOTING | `INPT ?` = `31` to `34` | `TVAPP_CONFIRMS` in a row | BOOTING, or ON when `TVAPP_EVIDENCE` | mark `tvapp`; with evidence, ready (`evidence`) | as ready |
| BOOTING | `BOOT_SETTLE_MS` since the first contact | a PJLink answer since then | ON (ready, `settle`) | mark `ready` | Powered On (and Turned On Outside Control4); **not** the proxy `ON` while a hold is pending |
| BOOTING | PJLink unusable, 4660 up, `BOOT_SETTLE_MS` since the first up; or `BOOT_WINDOW_MS` ends with 4660 up and PJLink never answering | — | ON (ready, `k01_settle` or `ready_4660`) | mark `ready` | as above |
| BOOTING or ON | the `report` timer ends | a contact within `FRESH_READ_MS` (else one refresh read first, 4.5); observed BOOTING or ON; last command not an `OFF` | (same) | mark `told`; `on_state(obs, obs, { reason = "report_released", proxy = "ON" })`; a landed `ON` record waiting for it ends | proxy `ON`, then `INPUT_CHANGED` if one waited |
| BOOTING or ON | observed state leaves BOOTING and ON; a Control4 `OFF` received; stop | a hold pending | as v1 | `report` and its refresh read cancelled (TR2) | nothing about on |
| ON | ready, an `ON` with an input | — | ON | `picture:after_power_on`, then `inputs:apply("power")` with the profile of 10.3 | — |

An `ON` ends: **landed** at the last of ready, the input step and the release;
**accepted** and **failed** (including `input_reverted`) at once.

**§1.2 windows**: the `ON` window becomes `WAKE_WINDOW_MS + BOOT_WINDOW_MS +
Power On Delay + INPUT_AFTER_READY_MS + Input Switch Delay + INPUT_WINDOW_ON_MS
+ INPUT_HOLD_MS` from receipt, the two delays being the values read at receipt.

**§6.4 constants** (`config.lua`; every one a `-- pending` line with its check):

| Name | Default | Tuned or settled by |
| --- | --- | --- |
| `BOOT_SETTLE_MS` | 5000 (v1, **unchanged**, counted from the first contact); **1000 since V68** (measured 2026-12-03, 4.3) | PTH2, by V41's rule (4.3) |
| `TVAPP_EVIDENCE` | **false** | PTH2, by V41's rule (4.3) |
| `TVAPP_CONFIRMS` | 2 | stays 2: V41's E counts two answers (4.3) |
| `INPUT_AFTER_READY_MS` | 1000; **0 since V68** (measured 2026-12-03, 7.4) | stays 1000 (7.4) |
| `INPUT_TRIES_ON` | 12 | PTH2, by the rule of 7.4 |
| `INPUT_WINDOW_ON_MS` | 60000 | PTH2, by the rule of 7.4 |
| `INPUT_RETRY_GAP_MS` | 5000 | PTH2, by the rule of 7.4 (above the time a switch from the home screen takes, H15) |
| `INPUT_HOLD_MS` | 3000 (0 = off) | PTH2, by the rule of 7.4 (lengthened on a revert; off only by the owner's answer to PTQ5) |
| `REPORT_DELAY_MAX_S`, `INPUT_DELAY_MAX_S` | 120, 60 | the XML ranges |

`INPUT_TRIES`, `INPUT_WINDOW_MS`, `INPUT_SETTLE_MS`, `WAKE_WINDOW_MS`,
`BOOT_WINDOW_MS`, `POLL_*` and `FRESH_READ_MS` are unchanged. There is no
`SIGNAL_*` constant (PT9). **Since V68** (measured 2026-12-03): `WAKE_WINDOW_MS` and `BOOT_WINDOW_MS` are 120000
each, and an `ON` intent's span is at most about 483 s (it was about 604 s).

**§6.5**: proxy `ON` is "first answer or up after OFF, UNKNOWN or UNREACHABLE;
**plus `Power On Delay (s)` when a Control4 `ON` woke the projector (PT3)**; at
once for a found projector, an outside boot and a late adoption; the first
after each runtime start always goes"; `INPUT_CHANGED` "after a read-back, and
after the `ON` of the same boot".

### 10.5 Texts (§10)

Status (§10.1): the BOOTING and ON rows gain a suffix while a hold is
pending, as a clock time so it never goes stale:

| When | Text |
| --- | --- |
| BOOTING, a hold pending | `Projector starting (12 s); Control4 told it is on at 21:02:18` |
| ON, a hold pending | `On, Android home or app; Control4 told it is on at 21:02:18` |

Last Action (§10.2), changed or added:

| Record | Text |
| --- | --- |
| on, landed, after a delay | `21:02 On: landed in 48 s (HDMI 2 confirmed; Control4 told after the 20 s Power On Delay)` |
| on, input reverted | `21:02 On: the projector is on, HDMI 2 did not stay: it switched to Android home or app (not switched back; its Default Source, or someone's remote?)` |
| on, input failed | as v1; the count reads the sets made (up to 12) |

Rows (§10.4): `Power-On Timing` as section 6 (the none text, the stage list,
`TV app not seen`, the reverted form). The manual's Documentation tab
(§10.5, item 7) gains: the two properties in the property table and in the
sentence that lists the rows you set; a **"Sequencing"** paragraph; and the
setup step "set Default Source to the input the room uses" with its reason
(7.1). The Sequencing paragraph says what the two delays hold and do not hold
(3.2 in dealer words): that the Power On Delay holds back the notification
that tells Control4 the projector is on and nothing the driver itself shows,
that **whether Control4 waits for that notification before sending commands to
the other devices in the room is not documented and has not been measured for
a projector**, that the receiver is not slowed by it, that Powered On is the
driver's best evidence that the projector is up (the input step retries and a
key press does not), that Input Changed is not a "picture is up" hook (use
Powered On with a Delay line, or the current-input condition), and how to read
`Power-On Timing` to choose the delays. **The paragraph is a pending item of
the release** (a `PENDING PTK1, PTK2` comment in the HTML), reworded when the
checks have run.

### 10.6 Acceptance criteria (§1.3)

| # | Criterion | How it is tested |
| --- | --- | --- |
| PTA1 | **The delay.** With `Power On Delay (s)` N and a Control4 `ON` that wakes the projector, the proxy `ON` follows the first contact by at least N s, and never when silence is confirmed, a Control4 `OFF`, a stop or a state change out of BOOTING and ON comes first. **Power State, `POWER_STATE`, `IS_ON`, Powered On, Turned On Outside Control4, Current Input and Status's state words are identical to N = 0 at every step.** With N = 0, no Control4 `ON`, a found projector, an outside boot or a late adoption the proxy `ON` is v1's. | Specs with the Lua fake, N in {0, 5, 120} and each cancelling cause; a refresh during a hold (a folded `Off`, `will_wake`) changes no row |
| PTA2 | **Truth only, as amended.** Every proxy `ON` sent after a hold pairs with evidence at least N s earlier, a contact within `FRESH_READ_MS` before it (a PJLink reply, or a new 4660 connection when PJLink is unusable) and no confirmed silence between; every other `ON` pairs with the evidence that produced it, as AC7; the `ON` precedes any `INPUT_CHANGED` of the boot; a cancelled hold sends no `ON` and drops a held `INPUT_CHANGED`; Powered Off never fires for a boot whose Powered On did not. | The AC7 helper, extended; `power_spec` cases for PJLink busy, off and password-protected, and a slow read |
| PTA3 | **Readiness.** With the defaults, ready is v1's: a PJLink answer and 5 s since the first contact, found at once, and 4660's rule while PJLink is unusable (including `ready_4660` at `BOOT_WINDOW_MS`). With `TVAPP_EVIDENCE` on, `31` to `34` twice ends BOOTING at the second read, never before a PJLink answer, and `ERR3` or `0` resets the run. The recorder and `tv_run` are cleared wherever `first_up` is: boot, off, boot reads the second boot's marks, not the first's. | `readiness_spec.lua` (pure) and `power_spec.lua` |
| PTA4 | **The input after a boot.** With a boot whose TV app comes late and loses sets before it, the `ON` lands within the window by repeats; no set precedes the step's start + margin + `Input Switch Delay (s)`; none is sent when the fresh read already shows the input; a set follows a disagreeing read (rechecked after a wait); a repeat follows a disagreeing read and at least the gap after the previous set; the hold read never sends; a reverted hold read ends the `ON` failed `input_reverted`; failed and accepted end at once. | `inputs_spec.lua`, `power_spec.lua`, `complaint_spec.lua` with the fake's `timing.<kind>.picture_s` set late and `input.from_android` = `ignored` |
| PTA5 | **The PJLink thread.** In a boot, never two of the driver's own exchanges at once; no PJLink exchange before something answered; at most one `INPT ?` per `POLL_TRANSITION_MS` before ready (not counting the four identity reads once and the unblank pair); after ready only `POLL_ON_MS` polls, whatever is pending; at most one refresh read at a release; no `IRES` line in the fake's log. | Fake log counts |
| PTA6 | **The row and the frame.** `Power-On Timing` names every stage reached with times from the Wake-on-LAN (or the first contact); it reads the none text after every late init; the ledger holds the two new writable properties with their types, **ranges and defaults**. | `texts_spec.lua`, `surface_spec.lua`, `awol_projector_driver_spec.lua`, `ledger_spec.lua` |
| PTA7 | **One writer of the input.** While a Control4 `ON` runs and its input step has not finished, a `SET_INPUT` folds into it (one record) and starts no sequence; after the step a `SET_INPUT` is a lone one with V11's profile. | `proxy_spec.lua`, `power_spec.lua` |

AC2 (the owner's complaint) runs once more with `Power On Delay (s)` at 15 s.

### 10.7 Specs to add or extend

| Spec | Cases |
| --- | --- |
| `readiness_spec.lua` (new) | `decide` for every branch and boundary: evidence at the second `31` to `34`, a reset by `ERR3` or `0`, the settle from the first contact, 4660's rule with PJLink busy, resting, off and password, `BOOT_WINDOW_MS`, `TVAPP_EVIDENCE` false (default); the recorder's first-mark-wins, reset and clear |
| `delays_spec.lua` (new) | `''`, `'abc'`, negative, `'7.9'`, `'7,9'`, `nil`, over-range, exactly the maximum; both functions |
| `power_spec.lua` | the changed rows of 10.4; the hold: delay 0, shorter and longer than ready, silence, a Control4 `OFF` at receipt, a second `ON`, a `SET_INPUT` (PT12 and `takes_input`), an update and a Director start during it, an address follow in BOOTING (kept) and a clear (cancelled), the contact-age rule with PJLink usable, busy, off and password-protected (a new 4660 connection, never the kept-link probe), a 4660-only boot; no hold for a found projector, an outside boot, a late adoption, `told == "ON"`; Power State, `IS_ON` and Powered On identical to delay 0 at each step and under a refresh; Powered Off after a cancelled hold; the landed record waiting for the release while accepted and failed do not; the intent deadline from the delays read at receipt (a later property change does not move it); a stale `tv_run` and recorder (boot, off, boot); `default_source = home` (settle) and a late TV app (`timing.cold.picture_s` 30) |
| `inputs_spec.lua` | the two profiles; the fresh read first; the wait on the verify path and on the set path; the recheck after the wait; the repeat gap; the window governing; the tries cap; the hold read as observation (`reverted`, nothing sent); `lost` during boot then landed; failed after the window; accepted when PJLink cannot be read; the timers cancelled by `cancel`, `stop` and a newer `want` |
| `proxy_spec.lua`, `surface_spec.lua` | `ON` held and released; `INPUT_CHANGED` held, sent after `ON`, dropped on cancel and on leaving BOOTING and ON; `takes_input`; `Surface:power` unchanged with observed ON and the proxy still held; the timing row written as stages arrive |
| `texts_spec.lua` | every text of 10.5 and the row's forms exactly, including the Status suffix |
| `ledger_spec.lua`, `tests/fixtures/ledger.lua` | the two writable properties and the read-only row with names, `RANGED_INTEGER`, range and default. The spec's type match `cells[3]:match("^(%u+)")` stops at the underscore (`RANGED_INTEGER` reads as `RANGED`): it becomes `^([%u_]+)`, the fixture gains range and default columns, and the release XML's `<minimum>`, `<maximum>` and `<default>` are compared. The coordinator's fold of §3.5 into `v1-design.md` lands in the same step as the fixture and the XML, or the ledger stays red |
| `awol_projector_driver_spec.lua` | the closures read `Properties` at receipt; empty and non-numeric tables (PE1); the replay of a restored project's properties finds no handler; `first_rows()` resets the timing row at every late init, including after a recorded boot |
| `complaint_spec.lua` | AC2 with the delay at 15 s; PTA1 to PTA7 end to end |
| `lifecycle_spec.lua` | update and Director start in the middle of a hold; address follow in BOOTING; a restore with the properties set |
| `tests/e2e/projector_e2e.lua` | a wake with a late TV app and lost sets against the Python fake |

### 10.8 What the fake projector must gain

`fake-projector-design.md` is amended; `tests/helpers/fake_projector.lua`,
`tools/fakepj/`, `tests/fixtures/fake_projector.json` and
`tests/fixtures/projector_scenarios.json` change together (the two fakes stay
the same, as the scenarios check). The fake already models most of what this
needs: a boot whose foreground is `boot` until `picture_s` and answers `INPT ?`
`ERR3` meanwhile (`timing.resume`, `timing.cold`), sets dropped before
`picture_s` (`input.from_android` = `ignored`), a source switched at
`picture_s` to `settings.default_source`, and the control event `foreground`.
So **a late TV app is a `timing.<kind>.picture_s` override and lost sets are
`input.from_android` = `ignored`**; nothing new models them, and the fake's
IRES answers are used as they are (PT9).

| Addition | Kind | What it does | Default |
| --- | --- | --- | --- |
| `input.boot_stale_source` | switch | `INPT ?` answers the stored source's code from the first answer of a boot while sets are still lost and the foreground is still `boot`: the failure that would make evidence rule (a) declare ready early | `off` (ASSUMED; PTH2 decides) |

New shared scenarios: a boot with a late `picture_s` and sets lost, then
landed; `default_source = home` (ERR3 for good, settle); `default_source` =
another input; `boot_stale_source` with evidence on (the loop recovers); a
`foreground` event within 3 s of a landing (the hold read sees it); a hold read
agreeing. The fake's request log already counts every line, so PTA5 reads it.

### 10.9 Checks (§11.5)

New: **PTH1 to PTH3** (hardware) and **PTK1, PTK2** (Composer). Changed: C3,
C8 to C10 and C13. New steps: **C0** (PTH1), **C10b** (PTH2's cold boot) and
**C13b** (PTH3, the former C14-H19). Every state change restores what it found;
reads come first; PJLink on 4352 stays one line per connection.

> **Amended 2026-12-03, second pass (`v1-design.md` V39, V41, V44, V65;
> §11.5):** the rows of this section are superseded where they differ from
> §11.5, and the P14 brief reads them with these marks.
>
> - **PTH1 is not part B's step B4**: V44 moves it to **C0, the start of part
>   C**, run with the room free and the owner watching the screen, because a
>   read that may draw a banner on the house projector's screen should not run
>   before he has said the room is free; it stays read-only on the wire, and the
>   rest of its row (the first read watched, then twice more 30 s apart) is
>   unchanged. **Its verdict gates every other IRES read of the session**: if
>   the read drew nothing and answered within `REPLY_MS`, `%2IRES ?` joins the
>   timelines (every 5 s) and is read once beside `%1INPT ?` on each no-signal
>   screen of C4 and of each earliest-set cycle of C13, and in PTH3; if it drew
>   anything or failed, **no further IRES read is made anywhere**.
> - **PTK1's N is 0, 15, 45 and 90**, not 0, 15 and 45: V39 adds the 90 s case,
>   with a Room Off at N/2 as below. The property ships only if PTK1 passes as
>   V39 states it (a proxy `ON` arriving N s after its command is accepted,
>   **and** a Room Off at N/2 delivering `OFF` to the probe and to the other
>   devices), and **what ships is one of the three outcomes of the table after
>   V67 of `v1-design.md`** (including the fallback `Powered On Delay (s)`), not
>   a yes or no for one property.
> - **C13 is four cycles, not two** (V41, §11.5): one observation (nothing
>   sent), then 2a, 2b and 2c, the earliest switch after **31 s, 5 min and a
>   random gap between the two** in standby (S1 to S3); the owner's marks in
>   every cycle; each earliest-set cycle ends with the 15 s revert watch. **C10b**
>   is S4, the cold earliest-set boot (`%1POWR 0`, then a wake). The sample and
>   the decision rule are V41's (4.3, 7.4), fixed before the session.
> - **PTH3 is a required step, C13b**, no longer the optional C14-H19 (V44),
>   and it stays required whatever the owner answers to Q14 (c): V44 promoted
>   it for more than his reading of "HDMI switch", because it is the only
>   evidence of the no-signal form and the gate for any later `IRES` look.
> - **PTK2 runs on the separate probe `awol_probe_powerdelay`** (V64), not on a
>   second build of `awol_probe_tv`; PTK1 rides in `awol_probe_tv` and
>   `awol_probe_projector` (their property `ON Answer Delay (s)`).
> - **The owner's marks** are two keypresses, `picture visible` and `laser lit`,
>   stamped by `hwcheck` on the same clock as the reads, in the timelines of
>   C8 to C10 and in every cycle of C13.

| # | Check | Settles | Changes the projector? |
| --- | --- | --- | --- |
| PTH1 | `%2IRES ?` read from the VM with the picture on HDMI 2, **at the start of part C (C0), the room free**: **once first, with the owner watching the screen** (does the call draw a banner or flash anything? if it does, the step stops), then twice more 30 s apart, each beside `%1INPT ?` (expected `32`); the reply and its time in ms. **The verdict (harmless or not) is recorded first and gates every other IRES read of the session** | 4.6: the positive form, the cost, and whether a read has a visible side effect | no change expected; **the side effect of the read is unmeasured**, so the first read is watched |
| PTH2 | the readiness timeline and the earliest landing of a set, over **V41's sample**: the 60 s timeline after the wake of C8, C9 and C10 (`%1INPT ?` every 2 s, `%1AVMT ?` every 10 s and, if PTH1 allowed it, `%2IRES ?` every 5 s, nothing else), C13's observation cycle and its three earliest-set cycles (after 31 s, 5 min and a random gap between the two in standby: S1 to S3), and C10b (S4, the cold boot), so a resume from standby and a cold boot are both measured; **the owner's marks** `picture visible` and `laser lit` in each | PT5, PT6; `BOOT_SETTLE_MS`, `TVAPP_EVIDENCE` and `TVAPP_CONFIRMS` by V41's rule (4.3); `INPUT_AFTER_READY_MS`, `INPUT_TRIES_ON`, `INPUT_WINDOW_ON_MS`, `INPUT_RETRY_GAP_MS` and `INPUT_HOLD_MS` by the rules of 7.4; what `INPT ?` answers in the first seconds of a boot; the time a switch takes (the gap); whether a landing is ever reverted; whether the laser was lit at ready | yes |
| PTH3 | **required, step C13b:** the receiver's output switched away for a minute and back: `%1INPT ?` and, if PTH1 allowed it, `%2IRES ?` every 10 s, recovery reads every 2 s, one re-select only after 30 s without the input, the owner's mark at `picture visible`; how fast the picture returns by itself | 4.6's no-signal form (H19), 7.5; the gate of 4.6 for any later signal look, which cannot open without it | yes (the receiver; one `INPT` at most) |
| PTK1 | **extension of K4, not K5; it cannot run before K4 has.** In a scratch room with the probe as the Video End Point and at least two other devices on the path whose commands are logged with timestamps (K4's source drivers and an AV-switch-class probe, as F16 measured one), the probe **answers a Director-sent `ON` after N s** (a probe property, `ON Answer Delay (s)`; N = 0, 15, 45 and 90, V39; never an action click). Log with timestamps every command the probe and the other devices receive; record Navigator's Watch screen, the Devices list row, room variables 1000 and 1010, and whether a throwaway programming line on each power-looking event K12 listed fires. **Then Room Off at N/2 s**: does the probe receive an `OFF`? Do the other devices? Does the room's state, and the projector after the hold, agree? The scratch room and the line are deleted afterwards | what a held `ON` moves (3.1 facts 3, 7, 9; 3.2); PE5 (a skipped `OFF`); **which of the three outcomes of V39's table applies, so whether `Power On Delay (s)` or the fallback `Powered On Delay (s)` ships in 1.0** (PT2; "safe" and "moves the chain" are defined in `v1-design.md` above that table, before the session) and the manual's Sequencing wording | no (scratch room) |
| PTK2 | **the separate probe `awol_probe_powerdelay`** (V64: a generated variant of the probe source whose delta is the `<config>`, not a second build of `awol_probe_tv`) declares `<power_delay>` and `<power_command_delay>` N in `<config>` (N = 10): read whether Composer's Edit Driver or Navigator shows a power-delay setting, whether Director spaces `SET_INPUT` or other commands after the `ON` by N s (timestamps, as PTK1), and whether adding the elements to an installed probe asks to restart Director | 3.1 fact 10; whether `Input Switch Delay (s)` stays, is replaced or is documented as an addition (5.5); **before the first install**, because adding `<config>` elements to an installed device is undocumented | no (scratch room) |

The owner reads the projector's menu once (H18, no change): **Default Source**,
which decides whether PE13 or PE14 is the house's case.

The hardware session's steps, new or changed (the others are those of §11.5,
whose step list and order win over this table):

| Step | What | The projector visibly does | Time | Restored by |
| --- | --- | --- | --- | --- |
| A3 (K4 extended) | PTK1 and PTK2 as above, in A3's probe sitting, after K4 | nothing | +15 min | probes and scratch room deleted |
| C0 (PTH1; was B4, **moved by V44 to the start of part C**) | PTH1, **the room free and the owner watching the screen**; the first read is announced and the step stops if it draws anything; **the verdict is recorded first, because it gates every later IRES read** | nothing expected | 2 min | read-only |
| C3 (changed) | as before | the home screen for a few seconds | 15 s | the input found first |
| C4 (changed) | as §11.5; **if PTH1 found IRES harmless, one `%2IRES ?` beside the `%1INPT ?` on each no-signal screen** | the home screen, then each input for about 5 s, then the receiver's picture | 1 min | `INPT` back |
| C8, C9, C10 (changed) | after the wake of each, PTH2's 60 s timeline: `%1INPT ?` every 2 s, `%1AVMT ?` every 10 s and, if PTH1 allowed it, `%2IRES ?` every 5 s, nothing else; **the owner's marks** `picture visible` and `laser lit` (a keypress each, stamped on the same clock) | as before | +1 min each | as before |
| C10b (new, PTH2's S4) | the cold earliest-set boot: `%1POWR 0` as in C10, a wake burst (or the owner's remote if C10 showed no wake from this off), and at the first PJLink answer the earliest set of C13's earliest-set cycle (read back at +2 s, repeated at least 5 s apart while a read disagrees, at most 10 sets), then the 15 s revert watch; the owner's marks. Skipped, with the reason written down, only if C10 showed that no wake from this off exists | a full shutdown, a cold boot, a no-signal screen, the receiver's picture | about 9 min | ends on, the input found first |
| C13 (changed, H25 and PTH2) | **four cycles** (V41). **Cycle 1**, observation: random gap, off by the chosen path, silence, random gap, a Wake-on-LAN burst; from the first contact of either port, the 60 s timeline of C8 to C10 (`%1INPT ?` every 2 s, `%1AVMT ?` every 10 s, `%2IRES ?` every 5 s if allowed), **sending nothing else**; the series shows what `INPT ?` answers in the first seconds, when `31` to `34` appears, whether the projector applies its Default Source and when. **Cycles 2a, 2b and 2c**, the earliest switch, after **31 s, 5 min and a random gap between the two** in standby (S1 to S3): the same off and wake; at the first PJLink answer, `%1INPT <another>` at once (another: an input other than the one found first), read back at +2 s, and sent again at least 5 s after the previous one while a read disagrees (at most 10 sets); once it reads back, `INPT ?` every 2 s for 15 s (the revert watch); then `%1INPT <found first>` with read-back; **if PTH1 allowed it, one `%2IRES ?` on the other input's no-signal screen**. **The owner's marks in every cycle.** Each phase timed from the first packet | off, boot, the receiver's picture (cycle 1); off, boot, a no-signal screen of the other input for a few seconds, then the receiver's picture (each of 2a to 2c) | about 30 min | ends on, the input found first |
| C13b (PTH3, **required, promoted from optional by V44; was C14-H19**) | as H19: `%1INPT ?` and, if PTH1 allowed it, `%2IRES ?` every 10 s for 60 s while the output is away; back; 20 s; then, after the output returns, the same reads every 2 s until `INPT ?` shows the input or 30 s; if it does not after 30 s, one `%1INPT <found first>` (the only re-select) and the same reads for 20 s. The owner or WS (a Composer source change on the receiver) switches the output; the owner reads the on-screen no-signal text at the prompt and marks `picture visible` | the picture leaves for a minute, comes back; perhaps one flash | about 4 min | the output back; `INPT` to the input found first |

The step order of §11.5 stays: **C0 is the first step of part C** (not B4 after
B3, V44); C10b follows C10; C13 follows C12; C13b follows C13. Findings go to
the issue as comments (placeholders only); `fake-projector-design.md` §8.5
then sets the fixture defaults (`input.boot_stale_source`, the timing offsets),
and the coordinator sets the constants of 10.4 in one pull request (the
settling pull request, which also applies V41's rule and the rules of 7.4).

### 10.10 `tools/hwcheck.py`

`v1-design.md` §12.2 (P14) and §11.5 win over this table where they differ; the
rows below carry the marks of the second pass.

| Change | Detail |
| --- | --- |
| New constants, mirroring 10.4 | `INPUT_AFTER_READY_S` 1, `INPUT_RETRY_GAP_S` 5, `INPUT_TRIES_ON` 12, `INPUT_WINDOW_ON_S` 60, `INPUT_HOLD_S` 3, `TVAPP_CONFIRMS` 2, `TIMELINE_S` 60, `TIMELINE_INPT_EVERY_S` 2, `TIMELINE_AVMT_EVERY_S` 10, `TIMELINE_IRES_EVERY_S` 5 (only when PTH1 allowed it), `EAGER_SET_EVERY_S` 5, `EAGER_SETS_MAX` 10 (under `ABSOLUTE_CAP`), `HOLD_S` 15 (the revert watch), the standby gaps of cycles 2a to 2c (31 s, 300 s and a random gap between the two; names at P14's choice). `BOOT_SETTLE_S` stays 5 |
| New helpers | `parse_ires(rec)` (records the pair, or the form: empty, `-`, `*`, other text; analysis stays offline); `timeline(s, eager)` (the series of the observation cycle and of an earliest-set cycle: each read with its time, the first `31` to `34`, the first landing, any revert); `figures(boot)` (the per-boot figures V41's rule and 7.4 read: L, W, the sets sent, E, the switch time T and R, the reverts seen in the watch); `s.owner_mark(label)` (reads a keypress from the terminal while a timeline runs, labels `picture visible` and `laser lit`, and stamps it with the clock the reads use); the **IRES verdict** of C0, kept for the session: an IRES read anywhere else refuses to run unless it was found harmless; `ready(s)` keeps the driver's rule (b) and also records rule (a)'s moment from the reads it makes |
| New step | **`C0`** ("PTH1: IRES while the picture is on"; was B4, **moved by V44 to the first step of part C**, run with the room free and the owner watching): `lines=("inpt_q", "ires_q")`, only reads, `run=run_c0`, the first read announced to the owner (`s.owner`) before it is sent, the step stops if it draws anything, and its verdict is recorded; the validation rules already allow it (`ires_q` is in the read-only set) |
| Changed and new steps | `C4` adds one `ires_q` beside the `INPT ?` on each no-signal screen when the verdict allows it; `C8`, `C9`, `C10` append `timeline(s, False)` after the wake (`avmt_q` is already a read-only entry; `ires_q` joins when allowed) with the owner's marks; **`C10b`** is new (the cold earliest-set boot of V41's S4); `C13` runs the **four cycles** of 10.9 (one observation, then the earliest switch after 31 s, 5 min and a random gap; its `lines` already carry `inpt_q` and the four sets; `avmt_q` is added; the owner's marks in every cycle); **`C13b`** (PTH3, required) replaces `C14-H19` and adds the recovery reads and the single re-select (`INPUT_SETS` already allowed) |
| `tools/tests/test_hwcheck.py` | cases against the Python fake: the PTH1 step (C0) sends only reads, announces first and records its verdict; an `ires_q` read in any other step refuses to run after a harmful or missing verdict; the C13 cycles (four) in fake time with a late `picture_s` and `input.from_android` = `ignored`, and C10b on the cold path; `figures` vectors (L, W, E, T, R); `owner_mark` stamps on the reads' clock; `parse_ires` vectors (a pair, a pair with a rate, empty, `-`, `*`, text); C13b's re-select only after 30 s without `INPT ?` agreeing; the never-send checks refuse an `IRES` line with a parameter |

### 10.11 Who edits what

> **Superseded 2026-12-03 by `v1-design.md` §12.2 (V61, V67): the work split is
> that table, agents P1 to P18 (the work parts of §12.2, not `EP`'s power cases
> P1 to P18) and the coordinator, one writer for every file across all four
> contracts; this table is the earlier proposal and is kept for
> history.** The agents below map as: Readiness to P1; Power to P2 (which also
> writes `power_evidence.lua`, the seam cut from `power_seq.lua` as its step 0,
> V61); "Features and surface" is split: `inputs.lua` and `inputs_seq.lua` to
> P3, `proxy.lua` to P8, `texts.lua`, `texts_records.lua`, `texts_reasons.lua`
> and `texts_timing.lua` to P10, `surface.lua` and `store.lua` to P11, and the
> ledger fixture and spec to the coordinator in V59's single frame commit; Fake
> projector to P12 (Lua) and P13 (Python); Hardware tool to P14; the probes,
> which this table never named, to P15; End-to-end specs to P18 (wave 2);
> Documentation to P17; and `rows.lua` is the coordinator's pure move in wave 0
> (V61), then **P11's from wave 1** (V62, §12.2), the coordinator only calling
> it from `driver.lua`.
> **The K17 named below is the icon check alone** (V35); PTK1 rides in
> `awol_probe_tv` and `awol_probe_projector` (their property `ON Answer Delay
> (s)`) and PTK2 is the separate probe `awol_probe_powerdelay` (V64), all written
> by P15.

Files that another contract also edits have **one writer for all of them**,
and the coordinator merges the briefs: `power.lua`, `power_seq.lua` (also
`address-follow-design.md` §14 piece C), `surface.lua`, `texts.lua`,
`texts_reasons.lua`, `store.lua`, `tests/fixtures/ledger.lua`,
`tests/spec/ledger_spec.lua` (also its piece D), `tools/hwcheck.py` (also its
piece F and the review's H30 and H31 (this block's first draft said H26 and
H27, first-draft ids that the fold left unused; P14 of `v1-design.md` §12.2
owns both), `tools/probes/awol_probe_tv/` (also
K17 of the address, icon and review contracts: PTK1 and PTK2 are two more
actions of the one probe).

| Agent | Files |
| --- | --- |
| Readiness | `projector/readiness.lua`, `projector/delays.lua`; `tests/spec/readiness_spec.lua`, `tests/spec/delays_spec.lua` |
| Power | `projector/power.lua`, `power_seq.lua`, new `power_hold.lua`; `tests/spec/power_spec.lua` |
| Features and surface | `projector/inputs.lua` (and `inputs_seq.lua` if needed), `proxy.lua`, `surface.lua`, `texts.lua`, `texts_reasons.lua`, new `texts_timing.lua`; their specs; `tests/fixtures/ledger.lua`, `tests/spec/ledger_spec.lua` (after the coordinator's fold of §3.5, 10.7) |
| Fake projector | `tests/helpers/fake_projector.lua`, `tools/fakepj/`, `tests/fixtures/fake_projector.json`, `projector_scenarios.json`, the amendments to `docs/fake-projector-design.md`; their specs |
| Hardware tool | `tools/hwcheck.py`, `tools/tests/test_hwcheck.py` |
| End-to-end specs (v1 §12 agent K) | `tests/spec/complaint_spec.lua`, `lifecycle_spec.lua`, `tests/e2e/projector_e2e.lua` (green once `driver.lua` is integrated) |
| Documentation (v1 §12 agent H) | `www/documentation.html` (the property table and sentence, the Sequencing paragraph with its PENDING comment, the Default Source step, the Q1 comment of the power-on steps), `CHANGELOG.md` (the `Unreleased` line, written for owners and dealers, with the issue number), `docs/composer-checklist.md` (PTK1, PTK2 and the first-update-adds-properties step of PE3), `docs/c4-av-guidelines.md` (the rows of section 9) |
| Coordinator | `driver.lua`, `driver.xml`, `projector/config.lua`, `tests/spec/awol_projector_driver_spec.lua`, the fold into `docs/v1-design.md`, `docs/README.md`, `docs/status.md`, the marking of `av-compliance-review.md` §6.3, `K18` and `A91` as superseded |

## 11. Open questions for the owner

> **Settling pass, 2026-12-03 (`v1-design.md` V68, §13.1a).** At about 09:25 EST the owner answered Q14
> (PTQ1 to PTQ3): **the delay is to hold the chain's next item until the projector is completely online**,
> taken as PTQ1 yes (the held message is the proxy `ON`; on the measured unit the first PJLink answer, 41 to
> 43 s after the wake, is already an online projector: the picture is up 10 s before it and the input reads
> right); he did not answer PTQ2 or PTQ3 separately, so their recommendations stand. **PTQ4 is answered**: the
> menu reads Default Source HDMI 2, CEC off, HDMI Auto Detect off, no sleep timer, no fast boot, and he wants
> discrete inputs. **PTQ5 does not arise**: no revert was seen (R = 0). The banner below is the state before
> this pass.

> **Status, 2026-12-03 (before the settling pass): PTQ1 to PTQ3 are OPEN. They were put to the owner in
> chat, in plain words, and none is answered: he has typed nothing since.** In
> `v1-design.md` they are folded into one question, **§13 Q14** (delay scope: (a)
> what the delay holds, (b) whether Powered On waits too, (c) which "HDMI switch"
> he meant), put to him in chat at 09:29 UTC and again at 10:08 UTC; it is open
> too. His twenty replies of that day were written before it existed, and his "a
> way to manually set a delay to show power on" (his reply 3 of the numbered list
> of 2026-12-03, `v1-design.md` §13.1) answers v1's Q1, not these. The decision
> set builds each recommendation below (V38, V39) as **recommended, built that
> way, not answered**, and v1's V38 says so itself for PTQ2 ("recommended, built
> that way, open"). PTQ4 is open as well: what the Default Source is set to was
> put to him in chat with v1 §13 Q16 (a) at 09:29 and 10:08 UTC, no reply. PTQ5
> (v1 §13 Q17) has not been asked. The owner can overrule any of them: what then
> changes is behaviour, or a property added later (`EC` F4); only the two
> writable rows' names, types and ranges are frozen at the first install (5.1).

| # | Question | Recommendation |
| --- | --- | --- |
| PTQ1 | A delay on this driver's `ON` notification holds back **only that notification** (the device's power display), and only for a power-on Control4 started; the driver's own Power State, `IS_ON` and Powered On stay truthful and never wait. **Whether holding that notification slows the receiver and the other devices in the room is not documented and not measured for a projector**, and if Director skips a Room Off for a device it believes off, a held `ON` could leave the projector running. Is that what you meant by "show power on", and may Composer check PTK1 (and PTK2, the native power-delay elements) measure Director before the property ships? The delay is counted from the projector's first answer, so the default 0 is exactly what you approved | Yes. Build it with default 0; run PTK1 and PTK2 in the next Composer session, before the first install. What ships follows PTK1's three outcomes in the table after V67 of `v1-design.md` (V39), decided before the session: safe and it moves the chain, `Power On Delay (s)` as built; safe but it moves nothing, the native `<power_delay>` and `<power_command_delay>` elements if PTK2 shows they work, else `Power On Delay (s)` documented as display-only; unsafe (an `OFF` skipped) or not run, `Power On Delay (s)` withheld and the fallback `Powered On Delay (s)` ships in its place |
| PTQ2 | Should the **Powered On** event (and the variables) also wait for the delay? | No. They say what the projector is; a Delay line after Powered On does the same and shows in programming. If you want it anyway, V39's fallback `Powered On Delay (s)` is that separate property: it ships beside whatever PTK1 allows, and can be added by an update later |
| PTQ3 | "know how long to wait after that until an HDMI switch will reliably switch" (your reply 9): did you mean the **projector's own input select** (this driver sequences it: `Input Switch Delay (s)`, the read-back loop) or the **receiver's HDMI output coming up** into the projector (this driver cannot hold the receiver back; Control4 programming does)? | Both are covered as far as the driver can; tell me if the second is the trouble, and the timing row will at least show when the projector was ready to receive a picture |
| PTQ4 | What is the projector's **Default Source** set to (Settings, read from the menu, H18), and may the manual's step "set Default Source to the room's input" (HDMI 2 here) be done on the house after PTH2 measured the unit both ways? Only the menu can say, and only you can change it | Read it before PTH2. Then set it to HDMI 2: the projector then comes up on the receiver's input, the fresh read finds nothing to switch, and the driver usually has no set to send |
| PTQ5 | If PTH2 shows the projector switching input by itself within seconds of a landing, should the driver switch back (a departure from `EP` R3 and R4: after a confirmed success the remote wins)? | No: report it (`input_reverted`, the row) and fix it at the source (Default Source, auto-detection, CEC in the menu); decide again only with PTH2's evidence |

**What is built until he answers** (every row is OPEN; the build follows the
recommendation and the owner is told so in the hand-back, not only in the
manual):

| # | Status | Built meanwhile |
| --- | --- | --- |
| PTQ1 | **Answered 2026-12-03, about 09:25 EST (v1 Q14 (a): the delay holds the chain's next item until the projector is completely online; V68). Before it: put to him in chat at 09:29 and 10:08 UTC, no reply** | `Power On Delay (s)` holds only the proxy `ON`, default 0. What ships is decided by **PTK1's three outcomes, in the table after V67 of `v1-design.md` (V39)**, written before the session; a PTK1 that was not run counts as outcome 3. **Outcome 1** (safe, and the hold moves the chain): `Power On Delay (s)` as built (row 18). **Outcome 2** (safe, but it moves nothing): the native `<power_delay>` and `<power_command_delay>` elements and no `Power On Delay (s)` if PTK2 shows they work for this device type (a display-only property beside a working native lever only confuses), else `Power On Delay (s)` documented as display-only in its tooltip and the manual's Sequencing paragraph (10.5). **Outcome 3** (an `OFF` skipped, the late `ON` breaks the room, or PTK1 not run): `Power On Delay (s)` is withheld (its XML row goes in the settling pull request; the hold code stays built, tested and dormant) and the **fallback `Powered On Delay (s)`** ships in row 18's place, delaying only the Powered On event, never the proxy `ON`: the owner's lever is then that property, not only a Delay line in programming. V39 decides the native element for `Input Switch Delay (s)` as well (PTK2 showing that Director spaces later commands after `ON` drops our property); the table above decides it for `Power On Delay (s)`. Properties can be added later (`EC` F4), so withholding costs no frame risk |
| PTQ2 | **OPEN. Put to him in chat on 2026-12-03 (v1 Q14 (b), at 09:29 and 10:08 UTC); no reply** | Powered On, `IS_ON` and the Power State word never wait (PT1, V38). If he wants Powered On to wait too (Q14 (b)), V39's fallback `Powered On Delay (s)` ships in every outcome beside whatever PTK1 allows (and in outcome 3 it ships anyway); the first install does not foreclose it, and an update can add it later (`EC` F4) |
| PTQ3 | **OPEN. Put to him in chat on 2026-12-03 (v1 Q14 (c), at 09:29 and 10:08 UTC); no reply** | the projector's own input select is sequenced (`Input Switch Delay (s)` and the read-back loop); the receiver's output coming up is Control4 programming's, and the `Power-On Timing` row shows when the projector was ready, not when a picture arrived. If he meant the second, the driver itself measures nothing for it in release 1; the hardware session does, from the VM (PTH3, step C13b, and the owner's marks) |
| PTQ4 | **Answered 2026-12-03, about 09:25 EST (v1 Q16 (a), V68): Default Source is HDMI 2** (the menu read: CEC off, HDMI Auto Detect off, no sleep timer, no fast boot); at the first answer of the timed wakes (C8 to C10) the unit already reads `INPT=32` | the fresh read and the loop work with any Default Source (PE13, PE14) |
| PTQ5 | **Does not arise** (v1 Q17; PTH2 showed no revert, R = 0, V68) | no switch back: `input_reverted` is reported and nothing is re-sent (V43) |

The one-read stability check after a landing (3 s, observation only) and the
fresh read at the start of the input step are decided here without asking, as
the research rules allow: both are reads, and the owner can switch the
second off (`INPUT_HOLD_MS` 0; PTH2 may only lengthen it, 7.4). Tell the
coordinator if either should go. What ships of the delay property depends on
PTK1 and PTK2 (PT2, V39's three outcomes), not on this table.
