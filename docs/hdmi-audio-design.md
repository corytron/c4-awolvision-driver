# The HDMI audio inputs removed (contract, 2026-12-06)

Issue #68, branch `feat/hdmi-audio-68`, for `v2.0-beta.5`. The house runs
`v2.0-beta.4`, build 61 (deploy issue #65). This contract amends, by reference
and with dated notes in each, [`v1-design.md`](v1-design.md) (V29, V53, §3.2 to
§3.4, which stay 1.0's frame), [`projector-driver-design.md`](projector-driver-design.md)
(F3 and F5: 2.0's frame was 1.0's item for item, frozen from its first
device), [`c4-av-guidelines.md`](c4-av-guidelines.md),
[`av-compliance-review.md`](av-compliance-review.md) and
[`edge-cases-control4.md`](edge-cases-control4.md). Where they differ about the
HDMI audio inputs, this contract wins.

Marks as in the v1 contract: **VERIFIED** read in the SDK (the file is named),
**ASSUMED** not read anywhere and not yet seen on the house.

## 1. The decision

The owner, 2026-12-06, after reading the device in Composer:

> "you show 3 hdmi video inputs and 3 hdmi audio inputs in composer, eliminate
> the 3 hdmi audio inputs, it is not usual to have that. hdmi is assumed to be
> both video and audio"

The first plan (issue #68's body) put a probe round before the change: a probe
driver with the inputs, updated in place to one without them, with a binding on
a removed input, to see what Composer and Director do. The owner then said of
the three inputs "we don't use those" and decided to skip that round; the
decision as recorded on #68 the same day:

> "skip the probe round. Nothing in the house project is bound to the HDMI audio
> inputs, so beta 5 removes 3000-3002 directly in an in-place update. The
> install round reads Connections before and after the update."

The probe plan is **withdrawn**. What a binding on a removed input does at an
update therefore stays ASSUMED (case HL2), and the install round (§7) checks
only the case the house has, nothing bound.

## 2. The change

| # | Item | 1.0, and 2.0 betas 1 to 4 (builds 45 to 61) | 2.0 from beta 5 |
| --- | --- | --- | --- |
| HA1 | Audio inputs 3000, 3001, 3002 (type 6, names `HDMI 1`, `HDMI 2`, `HDMI 3`, class `HDMI`, consumer, `proxybindingid="5001"`) | declared | **removed** |
| HA2 | `audio_consumer_count` in `<capabilities>` | 4 | **1** |
| HA3 | Audio input 3003 (`AV In`, class `STEREO`), AV In's analog input | declared | unchanged |
| HA4 | `SET_INPUT` naming 3000, 3001 or 3002 | HDMI 1, 2 or 3 (a declared input) | HDMI 1, 2 or 3 (an alias, §3) |
| HA5 | Everything else of the frame: 5001, 6001, the video inputs 1000 to 1003, the outputs 4000 and 4001, room 7000 with its three classes, `has_audio` False, `video_consumer_count` 4, `audio_provider_count` 2 | as declared | unchanged |

In `src/awol_ltv3500/driver.xml` (the coordinator's file): the three
`<connection>` blocks with `<id>` 3000, 3001 and 3002 are deleted;
`<audio_consumer_count>` goes from 4 to 1; the comments above both say why and
cite this issue. 1.0's package, `awol_projector.c4z`, gets no further build and
keeps its four audio inputs; [`v1-design.md`](v1-design.md) §3 stays its
frame. The 2.0 contract gains a frame row for the change (F6, the
coordinator's, in [`projector-driver-design.md`](projector-driver-design.md)
§3), which the ledger spec reads.

HA2 is a change of `<capabilities>` under an existing device: on this house it
loads only after the owner reboots the controller from System Manager
(`edge-cases-control4.md` F5), so the install round of §7 includes that reboot.
The removal of the connections itself takes effect at the update [ASSUMED from
the house's rule that a connection-only change does, `CLAUDE.md`
"Environment"].

## 3. `SET_INPUT` aliases

`projector/inputs.lua` keeps each removed id on its HDMI row as `alias`
(`{ video = 1000, alias = 3000, name = "HDMI 1", … }`), and `by_binding` matches
`video`, `audio` or `alias`. So a `SET_INPUT` whose input binding id is 3000,
3001 or 3002 selects HDMI 1, 2 or 3 exactly as 1000, 1001 or 1002 does, with the
same read-back and the same texts; 3003 selects AV In as before. No connection
carries an alias, so nothing in Composer shows one, and the `Inputs` row lists
the declared inputs only.

Why keep them: the `SET_INPUT` pages (PP `28_tv_proxy_commands/_55 SETINPUT.md`,
PP `18_projector_proxy_commands/_54 SETINPUT.md`, VERIFIED) name the input by
its binding id, with audio inputs in the range 3000 to 3099. A project that
still carries a path through a removed input (a restored backup, a stale
binding Director keeps, a programming line made on beta 4) may still send one
of those ids, and an input intent persisted before the update may hold one. An
alias costs nothing and turns those into the input the dealer meant, instead of
a refusal.

## 4. The departure from Control4's update rule (D7)

**What Control4 says** (FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`,
VERIFIED, paraphrased): changing the connections in a driver update is
discouraged; where it must happen, connections may only be added, never removed,
retyped or redefined, because the project configuration of an updated driver
can break. The project's own documents carried that rule as "the HDMI audio
inputs can never be removed" (`c4-av-guidelines.md` A37 and A78,
`av-compliance-review.md` sections 4.4 and 5.6, `edge-cases-control4.md` F4 and
section 11, `v1-design.md` V29 and V53).

**What beta 5 does instead:** it removes three connections (HA1) and lowers a
capability count (HA2) in an update in place, once: from any 2.0 build before
beta 5 to beta 5. Every later update adds only, as before.

**Why:** not a limit of the projector, so **the owner's decision** (section 1),
written down as the departure D7 in `c4-av-guidelines.md` section 7. His
reasons, and what supports them:

- An HDMI input carries the picture and the sound in one cable and one
  connection. Three audio inputs beside the three HDMI video inputs, of the
  same names, are not what a dealer expects to see in Composer.
- Snap One's own TV example (XML `15_common_xml/_34-connections.md`, VERIFIED)
  declares four HDMI video inputs (1001 to 1004) with **no** audio input of
  their own and pairs an audio input (3005, `STEREO`) only with its composite
  input; its capabilities example (XML `15_common_xml/_33-capabilities.md`)
  counts one audio consumer. The pairing of an HDMI input with an HDMI-class
  audio input was never shown on a Control4 page (`av-compliance-review.md`
  section 4.4), so the removed inputs were this project's reading, not
  Control4's pattern.
- The house project has nothing bound to them (the owner's word; the install
  round reads it before the update, §7), so the update breaks nothing there.
- Another of the owner's display drivers (a TV) made the same removal for the
  same reason.

The risk he accepted is the one the guide names: a project elsewhere with a
binding on 3000 to 3002 (case HL2). The driver softens it with the aliases
(§3); the changelog and the Documentation tab tell the dealer what to do.

## 5. Lifecycle cases

**A** = automatic, **O** = offered (one click), **F** = forbidden without a
click; as in [`edge-cases-control4.md`](edge-cases-control4.md).

| # | Case | What happens | Decision |
| --- | --- | --- | --- |
| HL1 | **The house's device, nothing bound to 3000 to 3002**, updated in place from beta 4 to beta 5 | The three audio inputs leave its Connections; every other binding, property and programming line stays; `audio_consumer_count` 1 loads after the owner's reboot | **A** (the update does it; the driver does nothing about connections at run time). Checked by §7 |
| HL2 | **A project elsewhere with a source's audio bound on 3000 to 3002** (a tester or dealer on a 2.0 beta before beta 5), updated in place | Undocumented beyond the guide's "can break" [ASSUMED]: Director may drop the binding, keep a stale one, or show an error. The source's HDMI output is (or should be) bound to the HDMI video input of the same name, which carries the sound. A `SET_INPUT` that still names the old id selects the right input (§3) | **F** for the driver: it never makes, changes or removes a binding (Control4 is the source of truth). The dealer rebinds the video only, and removes a stale binding if Composer shows one; the changelog and the manual's "Updating the driver" say so. The way back is HL4 or the backup |
| HL3 | **A project backup made before the update, restored** | What a restore does with the driver package is not documented on the pages read [ASSUMED]: either the device comes back as beta 4, with its three inputs and their bindings (then the next update is HL1 or HL2 again), or the project's bindings name inputs the installed beta 5 does not declare (HL2) | **F**: nothing automatic. The aliases keep source picks working either way |
| HL4 | **A downgrade to beta 4**, an update in place with beta 4's file | The three inputs reappear, empty: an **add**, which the update guide allows. The count goes back to 4, a `<capabilities>` change: one more reboot. Nothing re-binds by itself | **Allowed**: the way back after an update, on the dealer's click |
| HL5 | **A new device** of beta 5 or later | Created with 3003 as its only audio input; nothing to decide | **A** |
| HL6 | **A 1.0 device moved to 2.0** by the cutover (Documentation tab, "Moving from 1.0"; 2.0 contract §7) with a source's audio bound to one of its HDMI audio inputs | The new device has no such input: the cutover moves the HDMI output to the input of the same name, and that binding has no counterpart | **F** for the driver; the manual's step 5 says to move the HDMI output only and to leave that audio binding with the 1.0 device |
| HL7 | **A programming line or a room path** that names one of the removed inputs | Composer's programming names inputs by binding id [ASSUMED for the projector proxy's own input commands]; such a line keeps sending the old id | **A**: the alias selects the HDMI input (§3) |

## 6. Control4 guidelines

The rows of [`c4-av-guidelines.md`](c4-av-guidelines.md) this change touches,
each amended in place with a dated note (2026-12-06, #68):

| Row | How beta 5 meets it |
| --- | --- |
| A6 `SET_INPUT` by binding id | Unchanged in kind: one fixed table from binding id to input. The HDMI rows now have a video id and an alias (3000 to 3002) and AV In a video id and an audio id (1003, 3003); either id of a row is the same input. Still pending H23 for the codes 31, 33 and 34. Sources: PP `28_tv_proxy_commands/_55 SETINPUT.md`, PP `18_projector_proxy_commands/_54 SETINPUT.md` |
| A24 capabilities static | **Departure D7**, once: HA2 changes a count under an existing device, so the install costs one controller reboot (`edge-cases-control4.md` F5). Otherwise pending K13 and K19 as before |
| A31 counts equal the connections | Met in the frame: 4 video consumers (1000 to 1003), **1 audio consumer (3003)**, 2 audio providers (4000, 4001), 0 video providers. Still pending K13 for 4001's class. Sources: PP `19_receiver_capabilities/_1-AUDIOCONSUMERCOUNT.md` (written for receivers), XML `15_common_xml/_33-capabilities.md` |
| A35 ids in their ranges | The real inputs are 1000 to 1003 and 3003 |
| A37 audio inputs | **Corrected reading:** an audio input for an input whose sound arrives on a connection of its own, named like its video input. AV In's 3003 (`STEREO`) is that input; an HDMI input carries its sound in the same connection and takes none, as in XML `15_common_xml/_34-connections.md`. Still pending K13 (whether Composer routes a source's audio through 3003 with `has_audio` False) |
| A78 connections only added in an update | **Departure D7**, once (section 4). Source: FUND `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md` |

A36 (one video input per physical input), A38 (the outputs) and A39 (room
7000's three classes) are unchanged.

## 7. The beta 5 install round

An update in place of the house's one `awol_ltv3500.c4z` device, with the
`<capabilities>` change of HA2: `tools/deploy.py start --note` names the
owner's reboot, so the brief carries it. The Windows session runs it under the
standing approval, which every brief states (Connections, Update Driver and
"Restart Director?" included); the reboot from System Manager is the owner's.
The steps are the checklist's section N
([`composer-checklist.md`](composer-checklist.md), steps 75 to 77); **HK1** is
their verdict:

1. **Before** (step 75): in the Connections view, with the projector device
   selected, read every input and output of the device and what each is bound
   to, and the room's end points. Expect the three HDMI audio inputs (`HDMI 1`,
   `HDMI 2`, `HDMI 3` under audio) **with nothing bound**. If one is bound,
   stop: the install waits, and the binding goes to #68 for a decision.
2. **The install** (step 76): Driver ▸ "Add or Update Driver or Agent…" with
   `v2.0-beta.5`. Composer is expected to ask "Restart Director?": answer Yes;
   then the owner reboots the controller from System Manager, the session
   waits until Composer has Director again and chooses File ▸ Refresh
   Navigators.
3. **After** (step 77), the same read: the three HDMI audio inputs **gone**;
   AV In's audio input **present**; the four video inputs, Optical Out, HDMI 2
   eARC Out, the room connection and the network connection present; **every
   other binding unchanged** against step 75 (the receiver into HDMI 2, the room
   connection); `Driver Version` the beta 5 build, no `[ERROR]` in the Lua tab.
   Then, with the room free, the owner picks a source once: **the room still
   selects** (the room's Video End Point is still the device, `Last Action`
   reads the input landed, `HDMI 2`, and with `Debug Mode` On the Lua tab shows
   the `SET_INPUT` with its input binding id: report the id, 1001 expected, an
   alias if 3001).

HK1 passes when step 77 matches step 75 but for the three inputs. It shows HL1
only; HL2 stays ASSUMED, and a report of it from a project elsewhere goes to an
issue.

## 8. What this amends

Each with a dated note "amended 2026-12-06 by #68, the owner's decision",
nothing deleted: [`v1-design.md`](v1-design.md) (its header, V29, V53, notes
after the tables of §3.2 to §3.4, which stay 1.0's for the ledger spec, §3.12,
§4.10, §8 A6, A31, A35, A37, §11.5 K13);
[`c4-av-guidelines.md`](c4-av-guidelines.md) (its introduction, A6, A24, A31,
A35, A37, A78, K13, departure D7, the totals, section 12);
[`av-compliance-review.md`](av-compliance-review.md) (its header, sections
4.4, 5.4, 5.6, 9 finding 3, 10 and 11);
[`edge-cases-control4.md`](edge-cases-control4.md) (its header, F4, section
11's item 3 and its closing paragraph, section 14.5 and the new section
14.6); [`composer-checklist.md`](composer-checklist.md) (its introduction and
section N); [`status.md`](status.md); `CHANGELOG.md`; the Documentation tab
(`src/awol_ltv3500/www/documentation.html`: the connections table, the
paragraph and the PENDING note after it, the second wiring example, "Updating
the driver" and "Moving from 1.0" step 5). The 2.0 contract's row F6 and the
code (`driver.xml`, `projector/inputs.lua`, the ledger and its spec, the
probes' frame check) are the coordinator's and the code agent's.
