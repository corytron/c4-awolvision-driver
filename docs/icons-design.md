# Icons: the specification for the projector driver's icons

> **Contract, 2026-12-03, revised the same day.** Design only: no icon exists
> yet and no code follows from this text until the coordinator integrates it.
> It answers the contract's owner question Q11 ([`v1-design.md`](v1-design.md)
> §13, decision V32) with the owner's words of 2026-12-03, quoted exactly as he
> typed them, his spellings marked [sic] (§7.1 holds them in full): the first
> brief, his reply 1, "cyberpunk pizel [sic] art of the voight kampf [sic]
> device from blade runner but it still conveys a sense of a projector", and
> his revision, a later message of the same day, which overrules the first
> reading: the icon is to "much more resemble the movie prop. Very closely. and
> be neo noir and pixel arty" (§7.1). The device gets its own
> icon. It replaces V32's "the `tv` proxy's own icon in v1" and the `PENDING
> Q11` rows of `driver.xml`, and fills the checklist rows A57 and A58 of
> [`c4-av-guidelines.md`](c4-av-guidelines.md). The repository is public: the
> likeness is a decision of the owner, who accepted the copyright risk (§7.3);
> the pixels are hand-authored and carry no title or logo by the coordinator's
> two rules, told to him in chat and not yet answered (§7.1).

Three kinds of statement run through this text, marked as the other
contracts mark them: **SDK** (read in the Control4 reference under
`~/c4-tools/reference/`, with the file), **HOUSE** (measured on the owner's
controller by his Hue project, Composer Pro 3.4.2) and **ASSUMED** (an
inference, with the Composer check that would settle it). Where the Control4
documents say nothing, this text says so and does not invent.

## 0. The decisions

| # | Decision | Why |
| --- | --- | --- |
| I1 | The device has **its own icon**: neo-noir pixel art in the likeness of the film's interrogation machine, with the eye-camera's lens throwing a beam so that it reads as a projector; two hand-drawn sizes (16 and 32 cells) and an optional 64-cell master. | The owner's answer to Q11. |
| I2 | The icon pair is declared **in the first build of the real driver that creates any device anywhere** (a probe does not count, V55), a beta, a dev build in a scratch room or the house's own: in the header (`<small>`, `<large>`) and on the proxy (`small_image`, `large_image`). Art that is not ready yet is replaced by placeholder art of the same names and sizes, never by an undeclared pair. | A proxy device's tree icon is decided at creation: a device created under a build that declared a custom icon follows every later change of the file, one created without keeps Composer's default for good (HOUSE, Hue builds 125 and 135; `edge-cases-control4.md` F28 and section 11 item 6). |
| I3 | **Composer pair**: `awol_projector_16.png` (16x16) and `awol_projector_32.png` (32x32), PNG, 96 DPI, under `www/images/devices_sm/` and `www/images/devices_lg/` (§2). Shipped in v1. | SDK Fundamentals 19 (§1). |
| I4 | **Navigator set**: 70, 90, 300, 512 and 1024 px, `www/icons/device/experience_<size>.png`, designed and tested now (§7.6, §8) but **not shipped, and `navigator_display_option` not declared, until the check K17 (§10) shows Navigator uses them for a display proxy**. Adding the files later is a plain update; declaring the capability later costs one controller reboot (HOUSE, `edge-cases-control4.md` F5). | Nothing in the TV or projector proxy documents Navigator icons (§4). A `<capabilities>` entry that nothing documents for the proxy is not worth a reboot on a guess. |
| I5 | No OS 4 vector icon ships (§5.4). | Its README describes artwork for Control4's driver database, not a file of the package [ASSUMED]. |
| I6 | The art follows the pixel-art rules of §6 and the brief of §7: binary alpha, a closed outline, eleven palette colours, one connected object, a neo-noir palette. | Legibility at 16 px, on three backgrounds. |
| I7 | The art **resembles the film's Voight-Kampff prop closely**, in neo-noir pixel art (the owner's decision of 2026-12-03, §7.1; he accepted the copyright risk himself) and is **hand-authored**: pixels typed by the artist, never traced, sampled or pasted from any image (§7.3, O1). The icon carries no film title, logo or lettering (O2). Those last two rules, hand-authored pixels and no title or logo, are the coordinator's, told to him in chat at 06:33 UTC the same day; he has not replied to them. A takedown request means swapping the art (O3). | The likeness, the neo-noir pixel look and the risk are the owner's decision; the two rules are the coordinator's and stand until he says otherwise; the repository is public. |
| I8 | `tools/make_icons.py`, **standard library only**, writes the PNGs from hand-typed character maps; the **PNG files are committed**; a unit test redraws them and compares pixels (§8). `tools/build.sh` does not run it. The art lives in that tool: placeholder maps in the first merge, replaceable by an art commit after the owner's look (§7.5). | The Hue and Modern Forms precedent (§8.1) and this project's rule that `tools/` is standard library only. |
| I9 | The icon does not depend on K12: the art is the same for the `tv` and the `projector` proxy; only the `<proxy>` text differs. | Q10 is answered (his reply 13: `tv` unless K12 shows otherwise); K12 is pending. |
| I10 | The icon's style is a **departure** from Control4's house style, recorded as D4 (§9). | His choice (his reply 1 and his message of 06:33 UTC), which the contract records as a departure from the rule; he was not asked to call it an exception. |
| I11 | An **optional hand-drawn 64x64 master** may be drawn for the Navigator sizes instead of enlarging the 32 (§7.6); the K17 gate stays: nothing Navigator ships before K17. | Detail at 512 and 1024 px. |

## 1. Sources

| Short name | File |
| --- | --- |
| FUND 19 | `docs-driverworks-fundamentals/source/includes/19_driver_icon_management/_1-DRIVERICONMANAGEMENT.md` (its five screenshots are `source/images/19_1-01.png` to `19_1-05.png`) |
| FUND 6/_1, 6/_2 | `…/6_Understanding .c4z Drivers/_1-OVERVIEW.md` (the package's `www/` is served by the controller), `_2-IDENTIFYINGC4ZDRIVER.md` |
| FUND 14/_2 | `…/14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md` |
| FUND 21/_1 | `…/21_universal_minidrivers/_1-OVERVIEW.md` (Control4's own file names for a driver's artwork) |
| XML 15 | `docs-driverworks-xml/source/includes/15_common_xml/`: `_26-small.md`, `_27-large.md`, `_31-proxies.md`, `_32-proxy.md` |
| UIB 104/_1 | `docs-driverworks-proxyprotocol-uibutton/source/includes/104_ui_button_proxy_capabilities/_1-UIBUTTONCAPABILITIES.md` (the same text is under `docs-driverworks-proxyprotocol/`): `navigator_display_option`, `display_icons`, `Icon`, `controller://driver/<driver file name>/` |
| UIB 106/_1 | `docs-driverworks-proxyprotocol-uibutton/source/includes/106_ui_button_protocol_notifications/_1-ICONCHANGED.md` (`ICON_CHANGED`, a UI Button notification) |
| API 8/_16 | `docs-driverworks-api/source/includes/8_file/_16-UNZIP.md` (an example listing of a Control4 package) |
| PP tv, PP projector | `docs-driverworks-proxyprotocol/source/includes/28_tv_proxy_commands/`, `29_tv_protocol_notifications/`, `30_tv_capabilities/`, `30.5_tv_proxy_events/`, `17_projector_protocol_notifications/`, `18_projector_proxy_commands/`: a search of all six for "icon" finds nothing |
| SDK-OS3, SDK-OS4 | Snap One's SDK repository, `icon_templates/OS3/README.md` and `icon_templates/OS4/README.md` (cited by `c4-av-guidelines.md` A58, read 2026-12-02; re-read on 2026-12-03 **as a summary of each page, not the page itself**, so a figure from them below is marked and checked against the page before it is relied on) |
| HUE-ICONS | `~/projects/c4-hue-driver`: `docs/icons-research.md` (what Composer shows for each declaration), `docs/design.md` ("Build 125", "Build 135"), `tools/make_icons.py`, `src/hue_syncbox/driver.xml` (its Navigator icons) |
| MF-ICONS | `~/projects/c4-modernforms-driver`: `tools/make_icons.py`, `tools/tests/test_make_icons.py` |
| `AV`, `EC`, `V` | [`c4-av-guidelines.md`](c4-av-guidelines.md), [`edge-cases-control4.md`](edge-cases-control4.md), [`v1-design.md`](v1-design.md) |

## 2. What the package needs

Every path below is inside the `.c4z` and, in the repository, under
`src/awol_projector/`. `image_source="c4z"` makes the path relative to the
package's `www/` folder [SDK FUND 19]; the controller serves that folder at
`/driver/<driver file name>/…` [SDK FUND 6/_1], and the driver file is
`awol_projector.c4z` (v1 §3.1). All names are lower case: the controller's
file system is case sensitive and FUND 19's own example mixes cases.

| Size (WxH) | Purpose | File in the package | Referenced by | Ships |
| --- | --- | --- | --- | --- |
| 16x16 | Composer: the System Design tree and the Items pane (SDK FUND 19: the "small image") | `www/images/devices_sm/awol_projector_16.png` | `<small image_source="c4z">` and the proxy's `small_image` | v1 |
| 32x32 | Composer: the List View (SDK FUND 19: the "large image") | `www/images/devices_lg/awol_projector_32.png` | `<large image_source="c4z">` and the proxy's `large_image` | v1 |
| 70x70 | Navigator device icon, smallest | `www/icons/device/experience_70.png` | by convention, or `display_icons` if K17 says so | after K17 |
| 90x90 | Navigator device icon | `www/icons/device/experience_90.png` | as above | after K17 |
| 300x300 | Navigator device icon | `www/icons/device/experience_300.png` | as above | after K17 |
| 512x512 | Navigator, high-resolution screens | `www/icons/device/experience_512.png` | as above | after K17 |
| 1024x1024 | Navigator, high-resolution screens | `www/icons/device/experience_1024.png` | as above | after K17 |

The Navigator names are Control4's own for a driver's device artwork: its
minidriver guide asks for 16x16 `device_sm.png`, 32x32 `device_lg.png` and
`device/experience_70.png`, `_90`, `_300` under `www/icons/` [SDK FUND 21/_1],
and an example listing of a Control4 package shows `www/icons/device/
experience_80.png` and `_90` [SDK API 8/_16]. That those names are read by a
**display** proxy's Navigator is **not documented** (§4); 512 and 1024 follow
the same pattern [ASSUMED]. The `device_sm.png` and `device_lg.png` names of
that guide are not used: the Composer pair above is the one the Hue drivers
proved on this controller.

Not used: `<identify_image>` and `<identify_text>` (an identification picture
and text for devices that need one [SDK FUND 6/_2], not an icon);
`<capabilities><UI><Icons>` (media service drivers); the undocumented
`smimagepath` and `lgimagepath` attributes that some third-party drivers
carry (HUE-ICONS §3).

## 3. The `driver.xml` text

Element names and attributes as the SDK documents them: `<small>` and
`<large>` are children of `<devicedata>`, each "the root location and name"
of the icon [SDK XML 15/_26-small.md, _27-large.md]; `image_source="c4z"` on
each, and `small_image`, `large_image` and `image_source` on the `<proxy>`,
are FUND 19's form for a c4z [SDK FUND 19]. The XML reference itself lists only
`proxybindingid`, `name` and `primary` on `<proxy>` [SDK XML 15/_32-proxy.md];
the image attributes are documented in FUND 19 alone, and the Hue drivers use
exactly this form on this controller [HOUSE].

**1. In the header**, right after `<version>` (where the Hue drivers keep
them), replacing the comment "No icons in v1 … PENDING Q11":

```xml
<small image_source="c4z">images/devices_sm/awol_projector_16.png</small>
<large image_source="c4z">images/devices_lg/awol_projector_32.png</large>
```

**2. On the proxy**, the row of v1 §3.1 gains three attributes and keeps its
others, text and binding (it says `tv` while K12 has not settled the proxy):

```xml
<proxy proxybindingid="5001" primary="True" name="AWOL LTV-3500 Pro" image_source="c4z" small_image="images/devices_sm/awol_projector_16.png" large_image="images/devices_lg/awol_projector_32.png">tv</proxy>
```

FUND 19 says the proxy's own binding id is needed for the right icon to show,
and that without custom images the proxy's default icon shows. Neither line is
a `<capabilities>` change, so no controller reboot is expected [HOUSE: the Hue
drivers gained their icons in build 125 by an ordinary in-place update].

**3. Only if K17 says Navigator uses the set (I4)**, one more entry inside the
existing `<capabilities>`, which is the reboot:

```xml
<navigator_display_option proxybindingid="5001">
	<display_icons>
		<Icon width="70" height="70">controller://driver/awol_projector/icons/device/experience_70.png</Icon>
		<!-- the same line for 90, 300, 512 and 1024 -->
	</display_icons>
</navigator_display_option>
```

The element, `display_icons`, `Icon` with `width` and `height`, and the
`controller://driver/<driver file name>/` address (the package's `www/` as the
root, the name "MUST be the same as the driver's filename") are documented for
the **UI Button** proxy, with 300, 90 and 70 px for any proxy but the Media
Service Proxy [SDK UIB 104/_1]; the Hue sync box uses them for its four
buttons (HUE-ICONS). For `tv` or `projector` nothing documents the element,
and an optional `<state id>` per icon (a lit and an unlit projector) belongs
to `ICON_CHANGED`, which is a UI Button notification [SDK UIB 106]; the
projector has no state icon here.

## 4. What Composer and Navigator show for a device on the `tv` proxy

| Where | Documented | Measured on this controller | Left to see |
| --- | --- | --- | --- |
| **Composer tree** (System Design), 16 px | FUND 19: the System Design view takes the 16 px "small image". For a single proxy driver the proxy's `small_image` is the device's; with none, the proxy's default icon shows. | A proxy device's tree icon is the proxy's `small_image` **if the build that created the device declared one**, follows later changes of the file, and stays Composer's default for a device created without (Hue, light_v2 proxy: builds 125 and 135; HOUSE). | For the `tv` proxy: that the same holds (K17). |
| **Composer List View**, 32 px | FUND 19: the `<large>` fills it unless the proxy declares its own `large_image`, which then wins. | A light_v2 device is drawn there as a **status tile** (name line, level bar, Composer's own picture that follows the state) and never shows the driver's `large_image`; the Hue Bridge, whose proxy is the driver itself, shows its own 32 px at once (HUE-ICONS §2; HOUSE). | Whether a `tv` device is also a status tile, as Composer's own guide's screenshots of TV and DVD tiles with state marks suggest (HUE-ICONS §2, item 3) [ASSUMED]. If it is, the 32 px art is unseen in Composer and the 16 px icon is the one that matters (K17). |
| **Items pane**, "My Drivers" and Search, 16 px | FUND 19: `<small>` "will always be used in the My Drivers list". | The Items pane's search results showed a generic placeholder for every Hue driver and for Control4's own (HOUSE). | Nothing. The `<small>` is declared anyway. |
| **Navigator** | FUND 19 documents the proxy's `name` attribute for Navigator ("displayed in ComposerPro and on devices running Navigator") and describes every icon size for **Composer**. The XML reference says `<small>` and `<large>` are for "Composer Pro". The TV and projector proxy documents never mention an icon. Navigator icons by `display_icons` are documented for the UI Button proxy only [SDK UIB 104/_1]; Control4's file names for device artwork are documented for minidrivers (§2). | Hue: a light's tile on Navigator uses Navigator's own picture and not the driver's [ASSUMED; HUE-ICONS §1, `edge-cases-breeze.md` BE3 of the Modern Forms project]. | **Whether a driver's own icon replaces the proxy's in Navigator is not answered by any document read.** What Navigator draws for a `tv` device, for a `projector` device and for a `tv` device that carries the `experience_*` files is exactly what K17 reads (§10). |

What follows for the art: draw for the 16 px tree icon first (it is the one
Composer is known to show for a device created under a build that declared
it), make the 32 px the same object with more detail, and treat Navigator as
a bonus that K17 may or may not confirm. The proxy's `name` is the only thing
Navigator is documented to show.

Not checked anywhere: Composer Pro releases for OS 4.x (HUE-ICONS, "Not
checked"). The attributes are the SDK's own and are assumed to behave the same.

## 5. File format, transparency, colour and size

### 5.1 Every PNG

- **Format** PNG (the format the Hue drivers' icons ship in and Composer showed
  on this controller [HOUSE]; FUND 19's own examples use GIF). Colour type 6
  (RGBA), 8 bits a channel, not interlaced, filter type 0 on every row, one
  `IDAT`, chunks in the order `IHDR`, `pHYs`, `IDAT`, `IEND` and no others (no
  text, time, gamma, profile or palette chunk): so that no timestamp, path or
  tool name travels in the file, and the Hue icons' structure is matched.
- **96 DPI**: a `pHYs` chunk of 3780 by 3780 pixels per metre, unit metre
  (96.01 DPI). FUND 19: both Composer icons "require the use of 96 DPI"; other
  values make them look stretched or shrunk and "will not work correctly".
  The Hue icons carry exactly this chunk (HUE-ICONS). The Navigator files carry
  it too, so one writer serves all.
- **Size** exactly the size of §2, square.
- **Transparent pixels** are written as (0, 0, 0, 0), always, so the bytes do
  not depend on what lay under the art.

### 5.2 Transparency and background

Composer's backgrounds are white and light grey (#f0f0f0, the value the Hue
sheets use for Composer); Navigator draws on a wallpaper that can be dark,
light or a photograph. So: **the Composer pair has binary alpha**
(each pixel fully transparent or fully opaque: no anti-aliasing, no soft
shadow, no glow gradient); a transparent background, never a filled square;
and the sprite's own outline (§6, rule P3) is what keeps it visible on each
background. The Navigator set follows the same rule; if K17 shows that
Control4's own device icons carry a baked drop shadow (the OS3 template adds
one since 3.0 [SDK-OS3, by summary, no figures]), a pixel shadow is added to
the Navigator set only: one flat colour, one alpha value for the whole shadow,
offset one sprite cell down and right, never blurred.

### 5.3 Colour

Eleven colours (§7.4); no colour outside them in any file. Composer is
documented to show these files as they are; no colour management is assumed.
Nothing relies on a colour alone: the lens, the beam and the readouts
differ in shape and luminance too (rule P6).

### 5.4 Size limits and the OS 4 vector

FUND 19 names 16 and 32 px for Composer, SDK-OS3 names 70, 90, 300, 512 and
1024 px for drivers that declare `display_icons` (the guide says Android and iOS
use the larger sizes on high-resolution screens) and SDK-OS4 asks for one
1024x1024 SVG, artwork about 70 % of the canvas and centred, on a solid
colour, with a warning against renaming a raster file (all three by summary).
No document read says where an OS 4 icon is referenced in `driver.xml` or
whether a driver outside Control4's database uses it [SDK-OS4, silent]. So
nothing ships for it. If it is wanted later, the generator can write it from
the master sprite (the 64 if drawn, else the 32): every opaque run becomes one
`<rect>`, the canvas is 1024 with a solid deep blue-black background, the
sprite is scaled to about 70 % (a whole number of canvas units per cell) and
nothing is a raster.

The files are small: drawn with the throwaway script of the first draft of this
text on this VM (Python 3.14.4, zlib 1.3.1), the Composer pair was about
0.5 KB in all and the whole Navigator set about 18 KB. The 64 master's set is
of the same order. The package limit is not a concern.

## 6. What a pixel-art icon must do to stay legible at 16 px

The rules are the contract; the art, whether the placeholder maps agent P16
hand-draws now or the maps an art commit puts in after the owner's look, is one
drawing that meets them (§7.5). `tools/tests/test_make_icons.py` checks the
ones a machine can (marked **T**). A bare "P3" here is one of these rules; the
work parts of [`v1-design.md`](v1-design.md) §12.2 are cited as "agent P16".

| # | Rule |
| --- | --- |
| P1 | **One grid per size, drawn on that grid.** The 16x16, the 32x32 and the optional 64x64 are separate drawings of one design, each placed cell by cell; the 16 is never a resampled 32. They share the palette, the proportions and the motifs. The Navigator files are exact integer enlargements of the master (§7.6) **T**. |
| P2 | **Hard cells only**: no anti-aliasing, blur, gradient, sub-cell position or rotation; every pixel of every file is one palette colour or transparent **T**. |
| P3 | **A closed outline, one cell wide**, in the single outline colour on the whole outer edge of the machine: every opaque cell that touches a transparent cell (or the canvas edge) is outline-coloured **T**, **except the beam**. The cone of light is the one part that is not outlined: only a light colour (`A`, `Y`, `W` or `R`) inside the cone's box (`BEAM` in `tools/make_icons.py`: its first column and its first and last row in each map, running to the canvas's right edge, where the cone is cut off) may touch transparency without being `O`; the camera head and the case are outlined whatever the colour of a cell **T**. The outline colour is a mid-tone steel blue-grey chosen so that it keeps at least **3:1** contrast (WCAG's relative-luminance ratio, as the yardstick) against white, against #f0f0f0 and against the dark Navigator wallpaper (24, 30, 44): 4.14, 3.63 and 4.02 for `#6E7CA3` **T**. A near-black outline would vanish on the wallpaper; a pale one on white. |
| P4 | **The silhouette alone says projector.** Fill the sprite with one colour at 16x16: a low machine, an arm with a head, and a widening trapezoid of light from that head must still read. The sprite is wide and low, and fills its canvas the way Composer's own icons do: its bounding box is at least 14 cells wide and 12 tall at 16 px, 28 by 24 at 32 px and 56 by 48 at 64 px **T**. |
| P5 | **One object**: the opaque cells form a single 4-connected region, no stray speck **T**. The beam is joined to the lens head and the arm to the case. |
| P6 | **Shape before colour.** In a grey-scale view the beam is clearly lighter than the case, the lens is a bright centre inside a darker ring, and the readouts are lighter marks on a darker panel. Hue contrast alone never separates two large parts. The exceptions are the amber iris pupil on the teal monitor, which differ in hue and shape, with the pupil small and bounded by outline cells. A drawing that does better is welcome. |
| P7 | **Smallest features.** An area of colour is at least 2 cells in one direction. A one-cell line is allowed only for the outline, the lit edge of the case, a rib of the case, a bar meter and a bellows pleat. A single isolated cell is allowed only as a light or a glint and is then surrounded by a darker colour on every side. No one-cell gap between two shapes: it closes up at 16 px, so merge them or open it to two cells. |
| P8 | **Round things are drawn by hand** as symmetric pixel circles and ellipses (runs that step 2-1-1 down a quarter), never by a rasteriser's threshold. Where the 16 px cannot spare the cells, a shape becomes a simpler shape (the camera lens is a flat bright bar in a dark head, not a ringed eye; the monitor's iris is a two-colour block). |
| P9 | **What the 16 drops** against the 32, in this order: the beam's dither (solid, two tones in alternate rows), the haze, the bellows' pleats beyond two, the monitor's iris detail, the readout digits (blocks stand in), the ribs beyond two. What it never drops: the outline, the beam, the lens head and arm, the bellows as a bump on the case, the monitor as a lit rectangle and one amber readout. |
| P10 | **Light from the upper left**: the case's top edge and left side are lighter, its bottom and right darker; one glint on the lens, upper left. The beam is the brightest thing in the picture. |
| P11 | **Dither is allowed in one place only**, the beam (and its haze at 32 and 64 px): a one-cell checkerboard (cells where x + y is odd) between two colours. Nowhere at 16 px. |
| P12 | **No text, letter, logo, wordmark or serial plate** anywhere, at any size (§7.3), and no digit but one set: the readout of the 64 px master shows the three digits `108`, the prop's own readout and neither title, lettering nor logo of the film or of any maker (the coordinator's decision of 2026-12-03 under V58; the 16 and 32 px files carry none). Every other readout is abstract: bars and blocks. |
| P13 | **Palette discipline**: at most 9 colours in the 16 px sprite and 11 in the 32 and 64 px, all from §7.4 **T**. |
| P14 | **Look at it small.** The review sheet (§8) shows each size at 1x, on white, on #f0f0f0 and on the dark wallpaper; the art passes the coordinator's review (O5) only after the 1x row of the 16 px is read in place, not magnified. |

## 7. The art brief

### 7.1 The owner's words

His words, exactly as he typed them; [sic] marks a spelling of his, kept as it
was, and an ellipsis marks one sentence left out. First brief (his reply 1 to
the numbered list, 2026-12-03): "I want the icon to look like cyberpunk pizel
[sic] art of the voight kampf [sic] device from blade runner but it still
conveys a sense of a projector." The owner then overruled the first reading of
it, which only evoked the machine, in a later message of the same day: "the
movie is so old that it would be ridiculous for any one associated with the
franchise to claim copyright infringement ... I will take the risk of the ICON
being flagged by the copyright holders, because changing it is trivial if we
get a Cease and Desist. I want it to much more resemble the movie prop. Very
closely. and be neo noir and pixel arty". And, on the driver as a whole (his
reply 17), "should be fully AV compliant to C4 best practices" (§9). Codename
1.0 is Deckard ([`.github/codename-notes.json`](../.github/codename-notes.json)):
the release that checks every command it sends, so the icon is, fittingly, an
instrument that looks into an eye.

What is his and what is the coordinator's. His, in his own words above: the
close likeness, neo-noir and pixel arty, and the copyright risk. The
coordinator's two lines, told to him in chat at 06:33 UTC the same day, to
which he has not replied: the pixels are hand-authored (O1)
and the icon carries no film title, lettering or logo (O2). They stand as the
contract's rules until he says otherwise.

Read as four requirements:

1. **Resembles the film's prop, closely**: the interrogation machine of the
   1982 film as this brief remembers it (§7.2), recognisable part for part, not
   merely "an eye-testing instrument".
2. **Neo-noir**: deep blue-black, smoke and one warm light, not neon (§7.4).
3. **Pixel art**: hard cells and a small palette (§6), in the manner of 16-bit
   icons.
4. **Still reads as a projector**: the eye-camera's lens throws a cone of
   light, so that at a glance the device projects. This also matches the unit,
   an ultra-short-throw projector, which throws its picture from a lens on
   its top.

### 7.2 What the icon depicts

The prop as the brief remembers it, from the film's interrogation scenes (this
is the artist's memory of it, written here; no image is consulted, §7.3):

- **The machine**: a low, compact, dark case about the size of a briefcase,
  sitting on a table; gunmetal and black, with ribbed detailing (horizontal
  grooves on the front and sides).
- **The bellows**: on top, a small concertina that slowly rises and falls as
  if it were breathing, sampling the air. Drawn as three or four stacked
  pleats narrowing upward, on the case's top face.
- **The arm and the eye**: an articulated arm rising from the unit (two
  segments and a joint), holding a small camera head with a round lens aimed at
  the subject's eye.
- **The monitor**: a small upright screen on the case showing a huge magnified
  iris and pupil filling it, tinted green or warm. Drawn as a lit rectangle
  with concentric rings and a pupil.
- **The readouts**: small amber and orange displays with bar meters and
  blocks, and a few faint indicator lights, on the case's front face.
- **The room**: smoke and cigarette haze, shafts of light through blinds, a
  slowly turning fan, warm amber against deep blue-black. The icon takes the
  haze (a sparse dither inside the beam) and the warm-against-cold light; it
  does not draw a room, a fan or blinds.

**The projector reading.** The camera head's lens throws a cone of warm light
that widens across the top of the picture to a bright cap line, like a picture
thrown on a wall. That cone is the only part of the icon that is not the prop;
it is also the most prominent part, so that the silhouette (P4) reads as a
projector. The arm stands at the left of the case, the head aims right and
slightly down, the cone widens to the right edge, the bellows sits mid-top
below the cone and the monitor stands at the right rear. The exact cells are
the artist's: agent P16 hand-draws placeholder maps now, to §6 and the tests of
§8.4, and the coordinator checks the sheet against O1 to O4 before the merge
(O5); the owner's look may replace the maps later by an art commit.

### 7.3 Likeness, risk and the rules for the art

The Voight-Kampff machine, the film and their names belong to others. The
owner decided on 2026-12-03 that the icon resembles the prop closely and that
he accepts the risk that a rights holder objects. A request to take the icon
down means swapping the art for another drawing in the same files, sizes and
names (`tools/make_icons.py`, one commit); nothing else in the driver depends
on the look. This text gives no legal advice and does not say the risk is
absent. These rules bind whoever draws or changes the art, and the pull request
that adds it says in its description that each was kept:

- **O1 Hand-authored pixels only.** Every pixel is typed by the artist into the
  character maps of `tools/make_icons.py` (§8) from this brief and from the
  artist's knowledge of the prop. No frame, still, poster, concept art,
  photograph of the prop or a replica, fan art, game or film sprite, or any
  image is opened, traced, sampled, imported or used as an underlay, and no
  image data is pasted in as pixels, by the person or agent drawing it. Git
  history is the provenance: every change to the maps is a visible commit.
- **O2 No title, logo or lettering.** No text, letters, numerals (but the three digits `108` of the 64 px master's readout, P12), serial
  plates, film title, initials, company names (the fictional corporation's
  included), logos, and none of AWOL Vision's, Snap One's, Control4's or
  PJLink's marks. The SDK's template guide asks for no text or logo beyond what
  is on the device because the device's name is usually shown beneath the icon
  [SDK-OS3, by summary].
- **O3 The risk is the owner's, and a takedown means a swap.** The owner
  accepted the copyright risk of the close likeness on 2026-12-03. If a rights
  holder asks for the icon's removal, the response is to replace the art
  (§7.2's brief is then rewritten to the new drawing), not to argue.
- **O4 No name in the product.** The shipped files and `driver.xml` never name
  the film or the machine: the files are `awol_projector_<size>.png` and
  `experience_<size>.png`. `NOTICE` gets one sentence (§11): "The icon is a fan
  rendering of a prop from a 1982 film; it is not affiliated with or endorsed
  by the film's rights holders."
- **O5 Review.** The coordinator checks the sheet against O1 to O4 before the
  merge. The owner's look at the sheet (Q15 of `v1-design.md`, the one design
  choice in this document that is his) gates the release or a follow-up art
  commit, never the merge (`v1-design.md` V55, Q15). A later change of the art
  follows the same rules.

### 7.4 The palette

Eleven colours, the whole palette of every file. Contrast is the WCAG
relative-luminance ratio, measured on this VM with the formula of the standard,
as a yardstick only.

| Key | Use | Hex | vs white | vs #f0f0f0 | vs wallpaper (24,30,44) |
| --- | --- | --- | --- | --- | --- |
| `O` | the outline, and the rim of the machine | `#6E7CA3` | 4.14 | 3.63 | 4.02 |
| `K` | near-black: the case's shadow side, grooves, the monitor's frame, the iris's pupil | `#1A1E27` | 16.68 | 14.64 | 1.00 |
| `G` | gunmetal: the case, the arm, the camera head | `#3B4455` | 9.79 | 8.59 | 1.70 |
| `H` | lit metal: the case's top edge and left side | `#93A1BD` | 2.60 | 2.28 | 6.40 |
| `A` | amber: readouts, the lens ring, the beam's edge, a light | `#FF9A1F` | 2.12 | 1.86 | 7.85 |
| `Y` | amber, paler: the beam's fill (32 and 64 px) | `#F5B032` | 1.89 | 1.65 | 8.83 |
| `R` | rust: dim readout bars, the beam's lower edge | `#8A4416` | 7.19 | 6.31 | 2.32 |
| `W` | warm white: the lens glint, the beam's core | `#FFF6DC` | 1.08 | 1.06 | 15.44 |
| `D` | deep teal: the monitor's screen | `#0F3A38` | 12.48 | 10.95 | 1.33 |
| `T` | iris green | `#2FA084` | 3.24 | 2.84 | 5.14 |
| `L` | iris light (32 and 64 px) | `#A6F0C0` | 1.33 | 1.16 | 12.57 |

Why this palette (the call is the artist's; the owner's look at the sheet may
change it, by an art commit): neo-noir is a dark, low-key picture with a few warm lights, so the case
is blue-black and gunmetal, the monitor a deep teal with a green iris (the film's
screen, tinted), and the warm colour is amber: the readouts, the lens ring and the
beam. The beam is **warm**, an amber cone with a near-white core: it is the
picture's one bright shaft, the shaft of light through blinds that the film's
rooms are full of, and it reads as projector light. It shares amber with the
readouts and is told from them by its shape (a widening cone against bars and
blocks) and by its core, the brightest cells of the sprite (P6, P10). The
amber is warm and dark enough to stay neo-noir rather than neon. Only `O` has to
hold against every background; the others always lie inside it.

### 7.5 Where the art lives

The art is not in this document. Agent P16 hand-draws **placeholder maps now**,
to the rules of §6 and the tests of §8.4: it types the character maps (`.`
transparent, the keys of §7.4, row 0 at the top) into `tools/make_icons.py` and
the committed PNGs are generated from them (§8). The first merge (PR 1,
`v1-design.md` V55 and V67) carries them under the final names and sizes, so
the declaration of I2 is never held up. The owner's look at the `--inspect`
sheet gates the release or a follow-up art commit, never a merge (Q15), and may
replace the maps by a commit that changes only them (the swap of O3, in the
same files). The maps in the tool, with their git history, are the reference.
The earlier maps of this contract (the cone-and-eye projector) are withdrawn,
and with them any fix once listed against them. The measured properties the
test checks are P3 to P5 and P13.

### 7.6 Navigator placement (built and tested now, shipped after K17)

The Navigator files are the **master enlarged by a whole number k** (each cell
becomes k by k pixels, nearest neighbour, nothing else), centred on a
transparent square. Every margin is a whole number of pixels and the same on
both sides, so the art is exactly centred; the sprite already fills its cells,
so its own margin is the outline.

**Optional 64x64 master.** Enlarging the 32 to 512 or 1024 px shows blocks of
8 to 24 pixels, which is coarse for a machine this detailed. The artist may
therefore hand-draw a third map, 64x64, with the same design and palette and
more detail (the bellows' pleats, the arm's joint, the rings of the monitor's
iris, the ribs, the haze). It is drawn by hand like the others (O1), never made
by enlarging or smoothing the 32. When it exists, **the 64 is the master of
the Navigator set**; when it does not, the 32 is. The 16 and 32 Composer files
do not change either way, and nothing is shipped before K17 (I4, §10).

| File | With the 64 master: k, art, margin each side, art / canvas | With the 32 master: k, art, margin, art / canvas |
| --- | --- | --- |
| `experience_70.png` | 1, 64x64, 3, 91 % | 2, 64x64, 3, 91 % |
| `experience_90.png` | 1, 64x64, 13, 71 % | 2, 64x64, 13, 71 % |
| `experience_300.png` | 4, 256x256, 22, 85 % | 7, 224x224, 38, 75 % |
| `experience_512.png` | 6, 384x384, 64, 75 % | 12, 384x384, 64, 75 % |
| `experience_1024.png` | 12, 768x768, 128, 75 % | 24, 768x768, 128, 75 % |

70 px cannot take a second whole step of either master, so its art is tight;
with the 64 master, 300 px takes k = 4 (85 %), a little fuller than the others
because k = 3 (64 %) would be small. The large sizes sit at 75 %, leaving the
room Control4's templates leave for a shadow and a name beneath (SDK-OS3 is
silent on figures; the OS 4 icon asks for about 70 % [SDK-OS4, by summary]). A
pixel is never resampled to reach a size: the sizes are chosen so that none
needs it.

## 8. `tools/make_icons.py` and its tests

### 8.1 The precedent and what changes

The owner's Hue and Modern Forms projects each have a `tools/make_icons.py`
(HUE-ICONS, MF-ICONS). Both draw lit, shaded objects on a 512 px master with
Pillow and downsample with LANCZOS to 16 and 32 px; both **commit the PNG
files** and neither runs the generator from `tools/build.sh`; the Modern
Forms one adds `--out DIR` (the same files under another root) and `--inspect
DIR` (the masters and a sheet on white and on #f0f0f0), and its unit test
redraws into a temporary directory and compares bytes with the committed
files. Hue writes `src/<driver>/www/images/devices_sm/<name>_16.png` and
`devices_lg/<name>_32.png`, and its sync box's Navigator icons under
`www/icons/`.

Kept here: the output paths and names, `--out`, `--inspect`, deterministic
output, committed files, a test that redraws and compares, per-package checks
of what `driver.xml` names. Changed: **no Pillow.** Pixel art needs no
resampling, filter or drawing library, and this project's tools are standard
library only (`tools/requirements-checks.txt`: the lint tools "are never
imported by the code in tools/"; the Modern Forms test is skipped where Pillow
is missing, which a standard-library tool never is). The art is data, not a
renderer: the 16, 32 and optional 64 sprites are character maps held as tuples
of strings in the tool, typed by hand by agent P16 as placeholder art now and
replaceable by an art commit after the owner's look (§7.5), so the art's
history is a readable diff.

### 8.2 Commit the files, do not build them

Decided with the precedent: the PNGs are committed under `src/awol_projector/www/`
and `tools/build.sh` is unchanged. Reasons: `build.sh` stages only the files
git tracks under `src/` and builds from a clean checkout in CI, so a generated
icon would have to be written into each stage and every build would depend on
the generator; a committed file is reviewed, attested and byte-identical in
every package; and the art changes rarely. `build.sh` already warns by name
about an untracked file under `src/` that would be left out of every package.

### 8.3 Interface

```
python3 tools/make_icons.py                  write the shipped icons under the repository
python3 tools/make_icons.py --out DIR        write the same files under DIR (same relative paths)
python3 tools/make_icons.py --navigator      include the Navigator group (not shipped until K17)
python3 tools/make_icons.py --check          write nothing; exit 1 and name each file that differs
python3 tools/make_icons.py --inspect DIR    also write the review sheet under DIR
```

- **Groups.** The tool holds a list of icons, each with a group (`composer`,
  `navigator`), a size, a path and how it is drawn. The shipped groups are one
  constant, `SHIPPED = ("composer",)`; flipping it to include `navigator` is
  the one line that ships the set after K17. The test (below) draws every
  group, whatever is shipped.
- **Drawing.** `sprite(size)` returns the rows of palette keys for 16, 32 and,
  when drawn, 64 (from the maps, typed by hand, O1); `enlarge(rows, k, canvas)`
  returns RGBA rows by nearest neighbour with the margin of §7.6; nothing else
  touches a pixel. A key outside the palette, a ragged row, a wrong map size
  or an outer-edge cell that is neither `O` nor a light cell of the beam
  stops the run before any file is
  written.
- **PNG writer.** `struct` and `zlib` only: signature; `IHDR` (width, height,
  8, 6, 0, 0, 0); `pHYs` 3780, 3780, 1; one `IDAT` of `zlib.compress(raw, 9)`
  where `raw` is every row preceded by a 0 filter byte; `IEND`; each chunk with
  its CRC-32. Transparent cells are (0, 0, 0, 0).
- **`--inspect`.** A sheet (a PNG the tool writes with the same writer): each
  Composer size at 1x, 4x and 8x on white, on #f0f0f0 and on the dark
  wallpaper (24, 30, 44), each Navigator size as shipped on the dark
  wallpaper, black, white and #f0f0f0, and the sprite cut to its silhouette in
  one colour (rule P4). It goes under a scratch directory and is never
  tracked; it is what the owner looks at (his look, Q15 of `v1-design.md`; the
  coordinator's check against O1 to O4 is §7.3 O5) and what the pull request
  shows.
- **Determinism.** No clock, random number or environment is read, and the PNG
  carries no timestamp, so a second run on the same machine yields the same
  bytes. A zlib of another version may compress the same pixels to other
  bytes, so **the test compares decoded pixels and structure, not compressed
  bytes**, and the writer leaves an existing file alone when its decoded
  pixels already match, so a run on another machine leaves `git status` clean.
- **Parallelism** (the owner's rule to look at it for every new tool): looked
  at and left serial. Measured on this VM with a naive per-pixel loop, the
  Navigator set, the largest work, takes about 0.45 s in one process and the
  Composer pair milliseconds; there is nothing worth splitting. `JOBS` is not
  read.
- **Style.** The tool and its test pass `ruff check tools` and `ruff format
  --check tools` (line length 120, `ruff.toml`); `python3 -I` runs it.

### 8.4 `tools/tests/test_make_icons.py`

Standard library only, so it always runs, in CI's `python-test` as in
`tools/check.sh` (`tools/parallel.py unittest` runs each test file as its own
process). A small PNG reader in the test (chunk walk, CRC check,
`zlib.decompress`, row unfiltering for filter 0) is the only decoder.

1. Every shipped file exists, is a PNG of its size, colour type 6, depth 8, not
   interlaced, with chunks in the order of §5.1 and a valid CRC on each, one
   `IDAT`, a `pHYs` of 3780 by 3780 per metre and unit 1.
2. Alpha is 0 or 255 only; every transparent pixel is (0, 0, 0, 0); every
   opaque pixel is a palette colour; the four corners are transparent.
3. The palette rules of §6: at most 9 colours at 16, 11 at 32 and at 64; `O`
   is at least 3:1 against white, #f0f0f0 and (24, 30, 44), computed in the
   test.
4. The sprite rules of §6: one 4-connected region; every outer-edge cell is
   `O` or a light cell inside the beam's box (`BEAM`; a light colour on the
   edge of the case or of the camera head fails); no enclosed hole and no
   one-cell slot of two or more cells between opaque cells at 16 and 32 px
   (P7's gap rule); the bounding box meets P4 at each size; the maps match the
   generator's.
5. **Navigator group** (drawn into a temporary directory whether shipped or
   not): each size is square, every k by k block is one colour (the file is a
   whole-number enlargement), the block grid equals the master (the 64 map if
   it exists, else the 32), and the margins are those of §7.6.
6. **`driver.xml`**: `<small>` and `<large>` have `image_source="c4z"`; the
   proxy 5001 carries `image_source="c4z"`, `small_image` and `large_image`;
   the four paths name the same two files; each resolves under
   `src/awol_projector/www/` and is 16 and 32 px square; and nothing else in
   `driver.xml` names a picture the tool does not draw. If `navigator` is
   shipped, the files exist (and the `display_icons` entries, if declared,
   name exactly them with the matching `width` and `height`).
7. **No stray files**: the PNGs under `www/images/` and `www/icons/` are
   exactly the shipped set.
8. **Reproduction**: `main(["--out", tmp])` and `main(["--check"])` agree
   with the committed files pixel for pixel, and two runs write the same bytes.
9. Provenance guards: no icon file holds a chunk other than the four, and no
   file name or `driver.xml` text names the film or the machine (O4); no
   icon-related file in the repository holds a decoded image other than the
   generator's own output (the maps are text, O1).

### 8.5 Beside the tool

`tools/build.sh`'s `check_package` already opens every built package; it
should also require every `image_source="c4z"` icon path of the `driver.xml`
(header and proxies) to be a file under `www/` in the package, since a
missing icon is silent in Composer (a generic icon appears) and, once a device
exists, cannot be put right for it (I2). `tools/probes/build.sh` needs the
same for the K17 probe (§10).

## 9. Control4 guidelines

How each item of [`c4-av-guidelines.md`](c4-av-guidelines.md) that this
contract touches is met.

| Item | Met how |
| --- | --- |
| **A57** a 16x16 small and a 32x32 large icon at 96 DPI, shipped in the `.c4z` under `www/` with `image_source="c4z"`; the proxy's images override the header's | Met: §2 and §3 declare both in the header and on the proxy, PNG with a 96 DPI `pHYs` chunk (§5.1). The icon is in the first build that creates a device (I2), the one condition that cannot be repaired later. |
| **A58** simplified artwork of the device's recognisable shape, not a photo, no added text or logo beyond what is on the device; Navigator sizes 70, 90, 300, 512, 1024 only for drivers that declare `display_icons`; OS 4's 1024 px vector | Met in function: a projector's recognisable shape (a machine with a lens that throws a cone of light), hand-simplified pixel art, no text and no logo (P12, O2); the Navigator set is specified (§7.6) and shipped only if K17 finds a use, with `display_icons` then declared; the OS 4 vector is not shipped (§5.4). **Departure D4 for the look**, below. |
| **A46** the proxy `name` is the device's default name in Composer and on Navigators | Unchanged: "AWOL LTV-3500 Pro"; it is the one thing FUND 19 documents Navigator showing (§4). |
| **A47** `lua_gen`, `IP`, `DriverWorks`, `Audio/Video` frozen | Unchanged; the icon lines touch none of them. |
| A33 transports, A34 binding class | Not touched. |

**D4 (`c4-av-guidelines.md` §7): the icon's style is not Control4's.** The SDK
asks for icons in Control4's house look so that they appear native (A58). This
driver's icon is neo-noir pixel art of a film prop's likeness. It meets the
template's functional rules (recognisable shape, simplified, centred, no text
or logo, no photo) and none of its style. Why: not a limit of the projector but
his choice of 2026-12-03 (his reply 1 and his message of 06:33 UTC); the
contract records it as a departure from the rule, and he was not asked to call
it an exception. Decided by: the owner chose the look; the contract records the
departure.

## 10. The Composer check: K17

**K17** (v1 §11.5). It joins step A3, in the scratch room where K12's two
probes are, and answers what §4 leaves open before any real device exists.

**Probe.** `awol_probe_icons`, beside `awol_probe_tv`, `awol_probe_projector`
and `awol_probe_fallback` (the display probes of `v1-design.md` V64):
`awol_probe_tv`'s twin
(same `driver.lua`, same `<proxy>` text `tv`) that differs in `<name>` and
`<model>` and in declaring the Composer pair in the header and on the proxy,
with the Navigator group's five files under `www/icons/device/` and **no**
`navigator_display_option` (that would be a capability and a reboot). It
leaves K12 alone: `awol_probe_tv` and `awol_probe_projector` keep differing
only in the proxy, with no custom icon, so the comparison "own icon or
proxy's" is `awol_probe_tv` against `awol_probe_icons`. The art may be the
first draft or a placeholder; the check does not judge the drawing. The probe
builder takes the Composer pair from `src/awol_projector/www/` and draws the
Navigator group with `python3 tools/make_icons.py --navigator --out <tmp>` and
copies the five files from `<tmp>/src/awol_projector/www/icons/device/` into the
probe's `www/icons/device/` (`--out` replaces the repository root, §8.3; the
pixels the package would ship; never a second copy of an icon under
`tools/probes/`), and its "exactly four files" rule grows for this probe only.

**Steps** (the Windows session, read-only apart from adding and deleting the
probe, covered by the owner's standing approval, `composer-remote.md`):

1. Add AWOL Probe Icons to the scratch room beside the two K12 probes. For all
   three, with screenshots at 100 % and the pixels read, not described:
   - **Tree:** is the 16 px row icon the proxy's own (the two K12 probes) or
     the art (AWOL Probe Icons)?
   - **List View:** status tile (a name line, state text or a state mark,
     Composer's own picture) or a plain icon tile, and which picture each
     shows.
   - **Items pane:** My Drivers and Search for the probes' driver names: our
     16 px, or a placeholder.
2. **Navigator:** the room's Watch list and device list: the picture beside
   each probe's name. Does AWOL Probe Icons differ from AWOL Probe TV, and does
   either show a projector or a TV picture of Navigator's own? Note which
   Navigator (model, OS) was looked at.
3. **Update in place:** rebuild AWOL Probe Icons with a visibly different 16
   px file (invert the palette) and update it in place: does the tree icon
   follow? (The Hue rule for a device created under a build that declared an
   icon, I2, held for a `tv` proxy or not.)
4. Optional, if time allows: the other half of the Hue rule. Do **not** change
   `awol_probe_tv` or `awol_probe_projector`: they are K17's control and must
   never declare the pair (`v1-design.md` V55). Run it on a throwaway copy of
   `awol_probe_tv` under another name (a separate probe, so the control is
   untouched), or on `awol_probe_tv` itself only after steps 1 to 3 and the
   comparison are recorded: update the device in place to a build that
   declares the pair. Does its existing device keep Composer's default?

**What each answer changes.**

| Reading | Consequence |
| --- | --- |
| Tree shows the art for the new device and follows step 3 | Ship the pair as designed (I2, I3). The expected answer. |
| Tree shows the proxy's own icon | The `<proxy>` image attributes do not take for this proxy. Check the proxy row's spelling against FUND 19 first; the header's `<small>` and `<large>` are already declared, so nothing further can be tried in the XML without a new probe. Record it and ask the owner (the art could not be seen in the tree). |
| List View is a status tile | Record it; the 32 px stays shipped for the places that use it (the header's `<large>`), and the 16 px is the design's priority (§4). |
| Navigator shows the `experience_*` art of the probe that has them and not the other | Ship the Navigator group (`SHIPPED` in the tool), and consider declaring `display_icons` (a K17b, one reboot) only if Navigator needs it. |
| Navigator shows the same picture for both | The files do nothing: they stay out of the package (I4), and Navigator's own picture for the proxy is what the owner sees. K12's `tv` or `projector` answer then decides which picture that is. |

## 11. Work split and files

The coordinator integrates; no agent runs `git`; one writer per file. The
writers are those of [`v1-design.md`](v1-design.md) §12.2 (agents P15, P16, P17
and the coordinator), and this table agrees with it; where the two ever differ,
§12.2 wins.

| Owner | Files |
| --- | --- |
| Art and tool agent (P16) | `tools/make_icons.py`, `tools/tests/test_make_icons.py`, and the generated `src/awol_projector/www/images/devices_sm/awol_projector_16.png`, `…/devices_lg/awol_projector_32.png` (the Navigator group under `…/www/icons/device/` is written by default only once `SHIPPED` includes it, which K17 decides) |
| Probe agent (P15) | `tools/probes/` for K17: `awol_probe_icons`, the builder's check of every `image_source="c4z"` icon path of a probe (§8.5) and the K17 section of `tools/probes/README.md` (§10) |
| Documents agent (P17) | `src/awol_projector/www/documentation.html` (the manual), `CHANGELOG.md`, `NOTICE`, `docs/c4-av-guidelines.md`, `docs/edge-cases-control4.md` |
| Coordinator | `src/awol_projector/driver.xml` (§3: the two header lines, the proxy row, the removal of the "No icons in v1 … PENDING Q11" comment, a comment citing FUND 19 and the XML pages), `tests/spec/awol_projector_driver_spec.lua`, `tests/fixtures/ledger.lua`, `tools/build.sh` (§8.5), `docs/v1-design.md`, `docs/status.md`, `docs/README.md` |

What changes in the other files, by the writer of each:

- **Specs that pin the old text.** `tests/spec/awol_projector_driver_spec.lua`
  asserts the exact proxy row `<proxy proxybindingid="5001" primary="True"
  name="AWOL LTV-3500 Pro">tv</proxy>`: it becomes an assertion on the same
  attributes plus the three of §3 (or on the attributes by name), and its list
  of PENDING markers loses `"Q11"` once the marker leaves `driver.xml`.
  `tests/spec/drivers_spec.lua` only needs a `proxybindingid` and is
  unaffected; `tests/fixtures/ledger.lua`'s `ledger.proxy` row may gain the two
  image paths.
- **The contract and the checklists.** The coordinator, in `v1-design.md`: V32
  becomes "the device's own pixel-art icon, §2 to §3 of `icons-design.md`",
  §3.1's `icons` row loses "pending Q11", Q11 is answered, A57 and A58 in §8's
  table say "designed", the K17 check is in §11.5's table; and in `status.md`,
  which says the icon is specified. Agent P17, in `c4-av-guidelines.md`: the
  A57 and A58 rows and the departure D4 of §9 (already in the file on
  2026-12-03; P17 verifies, `v1-design.md` §12.2); in `edge-cases-control4.md`:
  verifies that F28 and section 11 item 6 carry the V55 wording (the final or
  a placeholder custom icon in the first build of the real driver that creates
  any device anywhere, a probe not counting) and point here. Agent P15, in
  `tools/probes/README.md`: the K17 section.
- **The changelog** (agent P17 writes it, with the other `## Unreleased` lines; the
  pull request that carries it is the one `v1-design.md` V67 names for those
  lines), for owners and dealers: the projector has its own icon in Composer's
  tree and list, with the issue number.
- **`NOTICE`** (agent P17 writes it, `v1-design.md` §12.2): the sentence of O4 (a fan
  rendering; not affiliated with or endorsed by the film's rights holders).
- **Is the document for visitors?** No: it is a design contract. It is listed
  in the index of `docs/README.md` (contract, 2026-12-03) and not linked from
  the front page of `README.md`; `python3 tools/check_links.py --unlinked` will
  list it as unreached from the README, which is intended. Every link in this
  file works (`tools/check.sh --only links`).
- **GitHub**: the coordinator finds or files the issue, branches from `main`
  with its number, opens the PR early with "Closes #N", posts the review sheet
  and the K17 findings there and in Discussions with private data replaced,
  and adds the issue to project board 4.

**Verification the agent runs:** `python3 tools/make_icons.py` (twice: no
change the second time), `python3 -B -m unittest discover -s tools/tests -p
'test_make_icons.py' -v`, `ruff check tools`, `ruff format --check tools`,
`python3 tools/make_icons.py --check`, `python3 tools/make_icons.py
--inspect <scratch dir>` and a look at the sheet; then the coordinator runs
`tools/check.sh` and `tools/build.sh` and opens the built package to see both
PNGs in it.

## 12. Constraints for an artist, in one list

1. Two drawings, 16x16 and 32x32, each on its own grid; an optional third,
   64x64, for the Navigator sizes. Without the 64 the Navigator sizes are
   whole-number enlargements of the 32; with it, of the 64. Never resampled.
2. PNG, RGBA, 8 bits, not interlaced, 96 DPI (`pHYs` 3780 by 3780 per metre),
   no other chunk; transparent pixels (0, 0, 0, 0).
3. Binary alpha, no anti-aliasing, no gradient, no soft shadow, no glow
   except dither in the beam.
4. Eleven palette colours only (§7.4); at most 9 at 16 px, 11 at 32 px and
   11 at 64 px.
5. A closed one-cell outline of `#6E7CA3` on the whole outer edge of the
   machine, at least 3:1 against white, #f0f0f0 and (24, 30, 44); the beam is
   the one part without an outline (P3).
6. One connected object that fills its canvas (§6, P4) and reads as a
   projector in a one-colour silhouette at 1x: a dark machine, an arm with
   an eye-camera, and a cone of light leaving the lens.
7. Nothing smaller than 2 cells in one direction except the outline, the lit
   edge, a rib, a gauge bar or a light; no one-cell gaps; lights and glints
   sit on a darker neighbour.
8. Hand-drawn pixel circles; light from the upper left.
9. No text, letters, logo, wordmark, serial plate, film title or company
   names, and no digit but the three of `108` on the 64 px master's readout; none of AWOL's, Snap One's, Control4's or PJLink's marks.
10. Hand-authored: every pixel typed by the artist into the character maps;
    nothing traced, sampled or pasted from a frame, photo, replica, fan art
    or drawing. The resemblance to the film's prop is by design and the
    owner accepted the copyright risk (§7.3).
11. The file names are `awol_projector_16.png`, `awol_projector_32.png` and
    `experience_<size>.png`, all lower case, under the paths of §2; no name
    mentions the film.
12. The first build of the real driver that creates a device anywhere (a probe
    does not count, V55) declares the pair; draft art in the right names and
    sizes is better than no declaration (I2).
