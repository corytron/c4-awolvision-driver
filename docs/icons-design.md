# Icons: the specification for the projector driver's icons

> **Contract, 2026-12-03, revised the same day, and amended that afternoon for
> the owner's choice of the art.** Design only: no code follows from this text
> until the coordinator integrates it. It answers the contract's owner question
> Q11 ([`v1-design.md`](v1-design.md) §13, decision V32): the device gets its
> own icon. That icon went through four rounds on 2026-12-03 (§7.1): pixel art
> in the likeness of the film prop his first brief named, then three rounds of
> renders of the projector itself. He turned down the pixel art, the first
> round of renders and the third, and chose the second: "go with round 2 icons"
> (13:05). **The icon is the LTV-3500 Pro itself, rendered as a faceted
> low-poly figurine in its real grey** (the round's variant A, "faceted, real
> grey", the one its sheet recommended). It replaces V32's "the `tv` proxy's
> own icon in v1" and the `PENDING Q11` rows of `driver.xml`, and fills the
> checklist rows A57 and A58 of [`c4-av-guidelines.md`](c4-av-guidelines.md).
> The amendment withdraws the pixel-art contract (the rules P1 to P14, the art
> rules O1 to O5, the eleven-colour palette and the generator of hand-typed
> maps); §7.1 says what replaced each, so that a reference to them elsewhere can
> still be followed.

Three kinds of statement run through this text, marked as the other
contracts mark them: **SDK** (read in the Control4 reference under
`~/c4-tools/reference/`, with the file), **HOUSE** (measured on the owner's
controller by his Hue project, Composer Pro 3.4.2) and **ASSUMED** (an
inference, with the Composer check that would settle it). Where the Control4
documents say nothing, this text says so and does not invent.

## 0. The decisions

| # | Decision | Why |
| --- | --- | --- |
| I1 | The device has **its own icon: the projector itself**, a faceted low-poly figurine of the LTV-3500 Pro in its real grey, seen from above at three quarters, with a soft ground shadow; two rendered sizes, 16 and 32 px. | The owner's answer to Q11 and his choice of 2026-12-03 (§7.1). |
| I2 | The icon pair is declared **in the first build of the real driver that creates any device anywhere** (a probe does not count, V55), a beta, a dev build in a scratch room or the house's own: in the header (`<small>`, `<large>`) and on the proxy (`small_image`, `large_image`). Art that is not ready yet is replaced by placeholder art of the same names and sizes, never by an undeclared pair. | A proxy device's tree icon is decided at creation: a device created under a build that declared a custom icon follows every later change of the file, one created without keeps Composer's default for good (HOUSE, Hue builds 125 and 135; `edge-cases-control4.md` F28 and section 11 item 6). |
| I3 | **Composer pair**: `awol_projector_16.png` (16x16) and `awol_projector_32.png` (32x32), PNG, 96 DPI, under `www/images/devices_sm/` and `www/images/devices_lg/` (§2). Shipped in v1. | SDK Fundamentals 19 (§1). |
| I4 | **Navigator set**: 70, 90, 300, 512 and 1024 px, `www/icons/device/experience_<size>.png`, drawn for the K17 probe (§7.6, §8) but **not shipped, and `navigator_display_option` not declared, until the check K17 (§10) shows Navigator uses them for a display proxy**. Adding the files later is a plain update; declaring the capability later costs one controller reboot (HOUSE, `edge-cases-control4.md` F5). | Nothing in the TV or projector proxy documents Navigator icons (§4). A `<capabilities>` entry that nothing documents for the proxy is not worth a reboot on a guess. |
| I5 | No OS 4 vector icon ships (§5.4). | Its README describes artwork for Control4's driver database, not a file of the package [ASSUMED]. |
| I6 | The icon follows the rules of §6 and the brief of §7: RGBA with **soft alpha allowed** (an anti-aliased edge and a soft ground shadow, as the Hue drivers' icons have), one object that fills its canvas, a mid-tone body that holds on white, #f0f0f0 and the dark wallpaper, no text or logo. | Legibility at 16 px, on three backgrounds. |
| I7 | The art **depicts the projector the driver controls**, built as numbers from its published size and the reviews' descriptions: nothing traced, sampled or pasted from any image (R12), and no logo, wordmark or lettering, AWOL's or anyone's (R11). The film likeness of the first brief is withdrawn with the pixel art, and with it the copyright question it raised. | The owner's choice; the repository is public. |
| I8 | **The committed PNGs are the source of truth.** `tools/icons/render_device.py` (needs numpy; run by hand when the art changes) writes them; `tools/make_icons.py` (standard library only, so that CI runs it) checks only their properties and draws the K17 probe's Navigator group from the 32 px file; a unit test checks the files and the checker (§8). `tools/build.sh` runs neither. | CI installs only `tools/requirements-checks.txt` (lint tools, no numpy), and a check of properties keeps CI free of numpy's floating point. |
| I9 | The icon does not depend on K12: the art is the same for the `tv` and the `projector` proxy; only the `<proxy>` text differs. | Q10 is answered (his reply 13: `tv` unless K12 shows otherwise); K12 is pending. |
| I10 | The icon's **style** is a departure from Control4's house style, recorded as D4, **narrowed**: the icon meets the template in subject and function (the device's own shape and colours, simplified, no text or logo, a soft shadow), and departs only in its faceted, figurine look (§9). | His choice of the look (§7.1). |
| I11 | **Withdrawn with the pixel art**: the optional hand-drawn 64x64 master. The renderer's 512 px master and its 128 and 64 px reductions are review files, never committed; a Navigator set rendered at its own sizes is a later change, made only if K17 ships one (§7.6). | The art is rendered now, at any size. |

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
| HUE-ICONS | `~/projects/c4-hue-driver`: `docs/icons-research.md` (what Composer shows for each declaration), `docs/design.md` ("Build 125", "Build 135"), `tools/make_icons.py`, `src/hue_syncbox/driver.xml` (its Navigator icons), and its committed icons (RGBA, chunks `IHDR`, `pHYs`, `IDAT`, `IEND`, about 100 partly transparent pixels at 16 px and 300 at 32 px, read on 2026-12-03) |
| MF-ICONS | `~/projects/c4-modernforms-driver`: `tools/make_icons.py`, `tools/tests/test_make_icons.py` |
| UNIT | What the projector looks like, read for the renders on 2026-12-03 and kept as numbers in `tools/icons/render_device.py`: its published size, from the specification tables and texts of the reviews by Projector Reviews, ProjectorCentral, Digital Trends, TechRadar, What Hi-Fi? and Notebookcheck; its finish, trim, lens well, side grilles and feet from the same reviews' words and Android Headlines'; a few proportions and colours read by eye off those reviews' photographs and the maker's product renders that Projector Reviews published (§7.3). Cited, never copied; no picture is in the repository. |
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
drivers gained their icons in build 125 by an ordinary in-place update]. The
change of the art on 2026-12-03 changes neither line: the names and sizes stay.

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

What follows for the art: render for the 16 px tree icon first (it is the one
Composer is known to show for a device created under a build that declared
it; the renderer gives it its own, coarser facets, R1), make the 32 px the
same model with finer facets and the trim line, and treat Navigator as a bonus
that K17 may or may not confirm. The proxy's `name` is the only thing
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
  tool name travels in the file, and the Hue icons' structure is matched. The
  renderer writes exactly this form through `make_icons.encode_png`, never
  through an image library's encoder.
- **96 DPI**: a `pHYs` chunk of 3780 by 3780 pixels per metre, unit metre
  (96.01 DPI). FUND 19: both Composer icons "require the use of 96 DPI"; other
  values make them look stretched or shrunk and "will not work correctly".
  The Hue icons carry exactly this chunk (HUE-ICONS). The Navigator files carry
  it too, so one writer serves all.
- **Size** exactly the size of §2, square.
- **Transparent pixels** are written as (0, 0, 0, 0), always, so the bytes do
  not depend on what lay under the art.

With the filter, the chunk list and the transparent pixels fixed, a file's
bytes are a function of its pixels and the zlib that compressed them.

### 5.2 Transparency and background

Composer's backgrounds are white and light grey (#f0f0f0, the value the Hue
sheets use for Composer); Navigator draws on a wallpaper that can be dark,
light or a photograph. So: a transparent background, never a filled square,
and **soft alpha is allowed** where it means something: the body's
anti-aliased edge and its ground shadow, black with partial alpha. The Hue
drivers' icons are made the same way (HUE-ICONS: about 100 partly transparent
pixels at 16 px and 300 at 32 px) and Composer shows them on this controller
[HOUSE]. What keeps the icon visible on each background is a mid-tone body
(R8) with the shadow beneath it, not an outline. The pixel art's rule of
binary alpha (each pixel fully transparent or fully opaque) is withdrawn with
it. The Navigator set needs no added shadow: the art carries its own.

### 5.3 Colour

No palette limit: the colours are what the render's materials and light make
of them (§7.4), a few hundred in each file. Composer is documented to show
these files as they are; no colour management is assumed. Nothing relies on a
colour alone: the lid, the band under it and the well differ in luminance
(R10).

### 5.4 Size limits and the OS 4 vector

FUND 19 names 16 and 32 px for Composer, SDK-OS3 names 70, 90, 300, 512 and
1024 px for drivers that declare `display_icons` (the guide says Android and iOS
use the larger sizes on high-resolution screens) and SDK-OS4 asks for one
1024x1024 SVG, artwork about 70 % of the canvas and centred, on a solid
colour, with a warning against renaming a raster file (all three by summary).
No document read says where an OS 4 icon is referenced in `driver.xml` or
whether a driver outside Control4's database uses it [SDK-OS4, silent]. So
nothing ships for it. If it is wanted later, the renderer can write it
directly: every visible facet of the model is a flat-shaded triangle, so an SVG
of polygons on a solid background, scaled to about 70 %, is an export of what
it already computes, and nothing in it is a raster.

The files are small: the committed pair is about 2.2 KB in all (609 and 1602
bytes) and the K17 probe's Navigator group about 29 KB, measured on this VM
(Python 3.14.4, zlib 1.3.1). The package limit is not a concern.

## 6. What a rendered icon must do to stay legible at 16 px

The rules are the contract; the art (§7) is one rendering that meets them.
`tools/make_icons.py` and `tools/tests/test_make_icons.py` check the ones a
machine can (marked **T**); the others are the renderer's design and the
review of §7.3. A bare "R8" here is one of these rules. They replace the pixel
art's P1 to P14 (§7.1).

| # | Rule |
| --- | --- |
| R1 | **One model, re-tessellated per size.** The 16 and 32 px icons are separate renders of one model, each with facets sized for it (190 mm at 16 px, without the trim and the lip, which would be sub-pixel; 130 mm at 32 px); neither is a reduction of the other or of a master. |
| R2 | **Supersampled, then firmed.** Each is rendered 8 times supersampled in each direction and averaged; then the body's coverage is hardened and its colour sharpened a little, so that the edge is crisp at 1x, while the ground shadow keeps its soft alpha. |
| R3 | **Soft alpha only where it means something**: the body's edge and the ground shadow. The background is transparent and every fully transparent pixel is (0, 0, 0, 0) **T**. |
| R4 | **The silhouette says projector.** The wide, low box with the bullnose front, seen from above at three quarters with the dark well in its top, reads at 16 px; the icon is the unit itself, so a dealer who knows the projector knows the icon. |
| R5 | **Neither empty nor a filled square**: at least 25 % of the pixels opaque and at least 10 % fully transparent, and the two top corners transparent **T**. |
| R6 | **One object**: the opaque pixels form a single 4-connected region, no stray speck **T**. |
| R7 | **It fills its canvas**: the opaque pixels' bounding box spans at least 7/8 of the canvas's width and half its height (14 by 8 at 16 px, 28 by 16 at 32 px) **T**; the committed pair spans the full width (16 by 10 and 32 by 20). The shadow may run to the canvas's edge. |
| R8 | **A mid-tone on every background**: the opaque pixels' mean colour holds at least **3:1** (WCAG's relative-luminance ratio, as a yardstick) against white, #f0f0f0 and the dark Navigator wallpaper (24, 30, 44) **T**: 4.75, 4.17 and 3.50 at 16 px, 4.86, 4.26 and 3.43 at 32 px for the committed pair. A near-black body would vanish on the wallpaper, a pale one on white. |
| R9 | **Light from the upper left**: a warm key light with soft shadows, a cool fill, sky and ground bounce; matte, no gloss and no reflections. |
| R10 | **Shape before colour.** The lid, the band under it and the well differ in luminance, not only in hue; the facets' tones differ by a small tilt of each facet's shading normal, never by noise across a facet (the master's faint grain apart, which the 16 and 32 px renders leave out). |
| R11 | **No text, letter, logo, wordmark or serial plate** anywhere, at any size: the AWOL mark and the lettering on the real lid are left out, and none of AWOL Vision's, Snap One's, Control4's or PJLink's marks appears. |
| R12 | **Made from numbers, not pictures.** The model is the published size and the measurements of §7.2, held as numbers in the renderer; no photograph, render or other image is traced, sampled, imported or used as an underlay, and no image is committed but the pair: no master, review sheet, candidate or reference picture **T**. |
| R13 | **The format of §5.1** **T**. |
| R14 | **Look at it small.** The review sheet (§8.3) shows the pair at 1x, 4x and 8x on white, #f0f0f0 and the dark wallpaper; a change of the art is read at 1x, in place, not magnified, before it is merged. |

## 7. The art

### 7.1 The owner's words and decisions

His words, exactly as he typed them; [sic] marks a spelling of his, kept as it
was, and an ellipsis marks one sentence left out. First brief (his reply 1 to
the numbered list, 2026-12-03): "I want the icon to look like cyberpunk pizel
[sic] art of the voight kampf [sic] device from blade runner but it still
conveys a sense of a projector." He then overruled the first reading of it, in
a message of 06:33 UTC the same day: "the movie is so old that it would be
ridiculous for any one associated with the franchise to claim copyright
infringement ... I will take the risk of the ICON being flagged by the
copyright holders, because changing it is trivial if we get a Cease and
Desist. I want it to much more resemble the movie prop. Very closely. and be
neo noir and pixel arty". And, on the driver as a whole (his reply 17),
"should be fully AV compliant to C4 best practices" (§9).

What followed the same day, in order, as the coordinator relayed it:

1. **The pixel art**, drawn to the first contract (hand-typed character maps of
   the film's interrogation machine, its eye-camera throwing a cone of light,
   eleven colours, a closed outline), went to him at 09:43 UTC with "is this
   the right direction". **He turned it down.**
2. **Round 1**: renders of the projector itself, a low-poly product render in
   a studio look (gloss, reflections, a key, a fill and a rim light), in five
   variants of the view. **He turned it down.**
3. **Round 2**: the projector as a faceted low-poly figurine, matte and
   flat-shaded, in three variants: A "faceted, real grey", B "chunky, warm
   grey", C "faceted, lower view"; the sheet marked A as recommended.
4. **Round 3**: a sculpted, boldly faceted figurine (a domed top, a crater for
   the well). **He turned it down.**
5. **His choice, at 13:05: "go with round 2 icons".** He did not name a
   variant; A, the one the round recommended, is adopted. B or C is the
   renderer's `--variant` option and a re-render (§8.3), if he says so.

The icon is therefore no longer the film's machine: the likeness, the
neo-noir palette, the pixel look and the copyright risk he accepted for them
all went with the pixel art. "Cyberpunk" and "still conveys a sense of a
projector" are met by the icon being the projector. His reply 17 stands
(§9).

What the amendment withdrew, and what replaced it, so that a reference to the
old text elsewhere can be followed:

| Withdrawn | Replaced by |
| --- | --- |
| I1's likeness of the film's interrogation machine; §7.2's brief of the prop; the projector read from a beam of light | I1 and §7.2: the projector itself |
| P1 to P13: one grid per size, hard cells, a closed outline of `#6E7CA3`, the silhouette, one object, shape before colour, smallest features, pixel circles, what the 16 drops, light from the upper left, dither in the beam only, no digits but `108`, palette discipline | R1 to R13 (§6) |
| P14, look at it small | R14 |
| O1, hand-authored pixels | R12, made from numbers, nothing traced |
| O2, no title, logo or lettering | R11 |
| O3, a takedown means a swap; O4, no name of the film in the product, and the `NOTICE` sentence about the film | not needed: the icon depicts the product the driver controls and names nothing; the sentence leaves `NOTICE` and the Documentation tab (§11) |
| O5, the review of the sheet against O1 to O4 | §7.3, the review of a change of the art |
| §7.4's eleven-colour palette and section 5.3's eleven colours | §7.4, the render's materials and light |
| I8's character maps and standard-library generator of the art | the renderer and the property checker (I8, §8) |
| I11, the optional hand-drawn 64x64 master | the renderer's review master (§7.6) |
| D4 as "pixel art of a film prop's likeness" | D4 narrowed to the faceted style (§9) |
| Q15 of `v1-design.md`, his look at the pixel-art sheet | answered by his choice of round 2; a later change of the look is his again (§7.3) |

### 7.2 What the icon depicts

The LTV-3500 Pro as the reviews describe it and as the renderer models it
(UNIT; the figures in millimetres; "read" marks a figure read by eye off a
picture, §7.3):

- **The body**: 599 wide, 353 deep and 145 high, a low, wide, rounded box. In
  plan its front corners are rounded about 55 and its rear corners about 41
  (read).
- **The front**: a bullnose. The lid's top curves down over the front, 64 deep
  by 58 tall, to the lid's lower edge 87 above the base; below it the band is
  set back a few millimetres and carries a thin trim line at about 70, a warm
  champagne silver; the base curves back under from 50 (read).
- **The rear**: nearly square, with a small rounded top edge and a small
  bottom radius (read).
- **The lid**: one matte grey part, its colour a cool dark grey in the maker's
  renders (read).
- **The lens well**: an inverted pyramid in the top, its opening about 512 by
  142, its front edge 72 behind the front; the lens window, about 104 by 25,
  at its bottom near the front (read). The model makes it 68 deep, where the
  reference estimated 55, so that its four planes read.

The figurine's stylizations, each small against these proportions: a pillow
crown of up to 10 mm on the lid, a bulge of up to 7 mm on the front and 5 mm on
the sides, the deeper well, and a tilt of each facet's shading normal (up to
13 degrees at the master, 18 at 32 px and 20 at 16 px), so that every facet
has its own tone and the silhouette stays clean. The view is from the front
right and above (yaw 34 degrees, elevation 36), the light from the upper left.

Left out: the side grilles of small triangular holes, the feet, the rear
ports, the power button, the two sensors in the well and every marking (the
AWOL mark and wordmark on the lid, the lettering and format logos behind the
well; R11).

### 7.3 Provenance and the rules for the art

The renderer's model is numbers: the published size and the figures of §7.2.
To read the few figures marked "read", the author of the renders looked at
public review photographs of the unit and at the maker's product renders as a
review published them, and read proportions and colours off them by eye, the
way one reads a ruler held against a picture. The pictures were downloaded to
a scratch folder outside the repository only to be looked at, and deleted when
the work was done; no picture was traced, sampled, imported or used as an
underlay, and none is in the repository (R12, checked). The reviews are cited
in §1 (UNIT), never copied.

The icon shows the product the driver controls, to identify it, and carries
none of its maker's marks (R11); `NOTICE` already says the project is not
affiliated with AWOL Vision. Nothing in it is a film's or anyone else's work,
so the film's sentence leaves `NOTICE` and the Documentation tab (§11).

**A change of the art** follows these rules: it changes the renderer (or its
`--variant`), re-renders on this VM, keeps R1 to R14, and goes in one commit
with the two PNGs; the pull request shows the review sheet (`make_icons.py
--inspect`); the coordinator checks it against R11 and R12 before the merge;
and a change of the look is the owner's to approve, as this one was, before it
ships in a release. It never holds up the declaration (I2).

### 7.4 The materials and the light

The colours are the materials' albedos (sRGB, before the light), lit as R9
says; the render makes them read darker or lighter. The values are the
renderer's `PALETTES["real"]`.

| Part | Albedo | What it is |
| --- | --- | --- |
| The lid, top and bullnose | `#666c73` | the matte grey lid; the maker's renders read a cool dark grey |
| The band under the lid | `#3e4145` | the dark waist and base, matte here (the real one is glossy black) |
| The trim line | `#cdbda7` | the warm champagne keyline, one even tone, at 32 px and the master only |
| The lens well | `#4a5056` | the well's four planes, darkened toward the bottom |
| The lens window | `#1d2126` | dark glass |

The light: a warm key from the upper left (direction (-0.55, 0.74, 0.38)), a
cool fill from the right, a sky term and a faint warm bounce, soft shadows from
a shadow map, an exposure of 0.95 and a gentle tone curve. The committed
pair's opaque pixels average about (112, 115, 116), a cool mid grey: R8's
numbers are theirs. Variant B's warmer palette (`PALETTES["warm"]`) is kept in
the renderer for the swap of §7.1.

### 7.5 Where the art lives

The art is the renderer, `tools/icons/render_device.py` (the model, the look
and the sizes are numbers in it), and its output, the two committed PNGs.
**The PNGs are the source of truth**: the package ships them, CI checks them
(§8.4), and nothing rebuilds them. The renderer is run by hand on this VM when
the art changes and with `--check` to show that the committed files are still
its output; its output is the same bytes for the same numpy and zlib (the
committed files: Python 3.14.4, numpy 2.3.5, zlib 1.3.1). Another numpy may
move a pixel by a level; a re-render that does is an art change, reviewed as
one (§7.3), and until then the committed files stand. The scratch renders of
the four rounds, the masters and the sheets are never committed (R12).

### 7.6 Navigator placement (drawn for K17, shipped only after it)

The K17 probe (§10) needs a Navigator group to see whether Navigator reads a
display driver's files at all; the picture in them does not matter to that
reading. So `tools/make_icons.py --navigator` draws the group as **the
committed 32 px icon enlarged by a whole number k** (each pixel becomes k by k
pixels, nearest neighbour, alpha included, nothing else), centred on a
transparent square. Every margin is a whole number of pixels and the same on
both sides, so the art is exactly centred.

| File | k, art, margin each side, art / canvas |
| --- | --- |
| `experience_70.png` | 2, 64x64, 3, 91 % |
| `experience_90.png` | 2, 64x64, 13, 71 % |
| `experience_300.png` | 7, 224x224, 38, 75 % |
| `experience_512.png` | 12, 384x384, 64, 75 % |
| `experience_1024.png` | 24, 768x768, 128, 75 % |

70 px cannot take a second whole step, so its art is tight; the large sizes
sit at 75 %, leaving the room Control4's templates leave for a shadow and a
name beneath (SDK-OS3 is silent on figures; the OS 4 icon asks for about 70 %
[SDK-OS4, by summary]). At 512 and 1024 px the enlargement shows blocks of 12
and 24 pixels: enough for a probe, not for a product. **If K17 ships the
group, it is rendered**, not enlarged: the renderer draws the model at each
size with the master's facets (72 mm) and a margin for 75 %, the files are
committed and checked like the pair, and `SHIPPED` in `make_icons.py` gains
`navigator`; that change also amends this section, §8 and §11. The renderer's
`--masters` output (a 512 px master and its 128 and 64 px area averages) is
what that work starts from, for review only.

## 8. `tools/make_icons.py`, the renderer and their tests

### 8.1 The precedent and what changes

The owner's Hue and Modern Forms projects each have a `tools/make_icons.py`
(HUE-ICONS, MF-ICONS). Both draw lit, shaded objects on a 512 px master with
Pillow and downsample with LANCZOS to 16 and 32 px; both **commit the PNG
files** and neither runs the generator from `tools/build.sh`; the Modern
Forms one adds `--out DIR` (the same files under another root) and `--inspect
DIR` (the masters and a sheet on white and on #f0f0f0), and its unit test
redraws into a temporary directory and compares bytes with the committed
files, skipped where Pillow is missing. Hue writes
`src/<driver>/www/images/devices_sm/<name>_16.png` and
`devices_lg/<name>_32.png`, and its sync box's Navigator icons under
`www/icons/`.

Kept here: the output paths and names, `--out`, `--inspect`, deterministic
output, committed files, per-package checks of what `driver.xml` names, and
soft alpha. Changed: the art is a **3D render** (a faceted mesh, a z-buffer
and a shadow map) that needs **numpy**; it uses no Pillow, since it writes its
PNGs through the standard-library writer of `make_icons.py`. This project's
CI installs only the lint tools of `tools/requirements-checks.txt` ("never
imported by the code in tools/"), so the renderer lives apart, under
`tools/icons/`, and nothing CI runs imports it (the test checks that, §8.4).
CI does not redraw the icons: a redraw would bind CI to numpy and its floating
point. It checks the committed files' properties with `make_icons.py`, which is
standard library only, and the renderer's `--check` is the by-hand proof that
the files are its output.

### 8.2 Commit the files, do not build them

Decided with the precedent: the PNGs are committed under `src/awol_projector/www/`
and `tools/build.sh` is unchanged. Reasons: `build.sh` stages only the files
git tracks under `src/` and builds from a clean checkout in CI, so a generated
icon would have to be written into each stage and every build would depend on
the renderer and on numpy; a committed file is reviewed, attested and
byte-identical in every package; and the art changes rarely. `build.sh`
already warns by name about an untracked file under `src/` that would be left
out of every package.

### 8.3 Interface

The renderer, run by hand (numpy):

```
python3 tools/icons/render_device.py                  render the 16 and 32 px icons into the repository
python3 tools/icons/render_device.py --out DIR        the same files under DIR (DIR replaces the repository root)
python3 tools/icons/render_device.py --check          write nothing; exit 1 and name each committed file whose pixels differ
python3 tools/icons/render_device.py --masters DIR    also the 512 px master and its 128 and 64 px area averages (review only)
python3 tools/icons/render_device.py --variant NAME   facet_real (the default, the chosen one), chunky_warm or facet_low
```

The checker, standard library only (CI, the probe builder):

```
python3 tools/make_icons.py                           check the committed pair (the same as --check)
python3 tools/make_icons.py --root DIR                check the pair under DIR instead
python3 tools/make_icons.py --navigator --out DIR     write the K17 probe's Navigator group under DIR (§7.6)
python3 tools/make_icons.py --inspect DIR             also write the review sheet under DIR
```

- **Groups.** `make_icons.py` holds the paths: `COMPOSER` (16 and 32 px),
  `NAVIGATOR` (the five sizes, with `NAV_STEPS`) and `SHIPPED =
  ("composer",)`; adding `navigator` to `SHIPPED` is part of shipping the
  group after K17 (§7.6). The renderer takes the pair's paths from it, so the
  two tools cannot disagree.
- **Rendering.** The renderer builds the mesh per size (R1), rasterises it
  with a z-buffer, lights it (R9, R10) and reduces the supersampled image
  (R2); every fully transparent pixel becomes (0, 0, 0, 0). Before it writes
  anything it runs `make_icons.problems` on each file it would write; a file
  the check would refuse stops the run, and nothing is written. A file whose
  pixels already match is left alone ("unchanged"), so a run that changes
  nothing leaves `git status` clean.
- **Checking.** `make_icons.problems(data, size)` names every way a file
  breaks §5.1 or R3 and R5 to R8. `--navigator` reads and checks only its
  source, the 32 px file, so that the probe builder's own messages about the
  16 px file stay its own; without that file it fails, writes nothing and says
  the file "is missing".
- **PNG writer.** `make_icons.encode_png`, `struct` and `zlib` only:
  signature; `IHDR` (width, height, 8, 6, 0, 0, 0); `pHYs` 3780, 3780, 1; one
  `IDAT` of `zlib.compress(raw, 9)` where `raw` is every row preceded by a 0
  filter byte; `IEND`; each chunk with its CRC-32. Both tools write through it.
- **`--inspect`.** A sheet (a PNG written by the same writer): the 16 and 32
  px icons at 1x, 4x and 8x (nearest neighbour), composited on white, on
  #f0f0f0 and on the dark wallpaper (24, 30, 44), one panel each. It goes
  under a scratch directory and is never tracked; it is what a change of the
  art shows in its pull request (§7.3, R14).
- **Determinism.** No clock or environment is read and the renderer's
  randomness is fixed seeds and a coordinate hash, so a second run on the same
  machine yields the same bytes; the Navigator group is a pure function of the
  32 px file. A zlib of another version may compress the same pixels to other
  bytes, so **the test compares decoded pixels and structure, not compressed
  bytes**.
- **Parallelism** (the owner's rule to look at it for every new tool). The
  renderer runs its renders in a process pool, at most `JOBS` at once
  (default: nproc; `JOBS=1` one after the other): the 16 and 32 px icons take
  about 0.2 and 0.3 s each and the master about 4 s and 1 GB on this VM, so
  with `--masters` the pool saves the small renders' time. The checker is left
  serial: it reads two small files, and the Navigator group, its largest work,
  takes well under a second; it does not read `JOBS`.
- **Style.** Both tools and the test pass `ruff check tools` and `ruff format
  --check tools` (line length 120, `ruff.toml`); `python3 -I` runs either.

### 8.4 `tools/tests/test_make_icons.py`

Standard library only, so it always runs, in CI's `python-test` as in
`tools/check.sh` (`tools/parallel.py unittest` runs each test file as its own
process); it never imports the renderer. A small PNG reader and writer in the
test (chunk walk, CRC check, `zlib`, filter 0) are its own, so the tool's are
not trusted to check themselves. The paths, the Navigator plan and the
thresholds are restated in the test, so a change of one is seen.

1. **The committed files**: each is a PNG of its size, colour type 6, depth
   8, not interlaced, filter 0 on every row, chunks exactly `IHDR`, `pHYs`,
   `IDAT`, `IEND`, a `pHYs` of 3780 by 3780 per metre and unit 1 (§5.1, R13).
2. **Their pictures**: every fully transparent pixel is (0, 0, 0, 0) (R3); R5
   (coverage and the top corners), R6 (one object), R7 (the bounding box) and
   R8 (the mean colour against the three backgrounds), each computed in the
   test; and `make_icons.py` accepts them.
3. **The checker** names each defect, on files the test writes: not a PNG, a
   truncated file, a bad CRC, a text, time or gamma chunk, no or another
   `pHYs`, two `IDAT` chunks, the wrong size, RGB, 16 bits, interlacing, a row
   filter other than 0, a coloured transparent pixel, an empty icon, a filled
   square, an opaque top corner, a stray speck, half the machine, a body too
   dark for the wallpaper and one too light for white; its command line names
   each file with a problem and writes nothing; its usage errors write nothing.
4. **No stray files**: the PNGs under `www/images/` and `www/icons/` are
   exactly the shipped set.
5. **The Navigator group** (drawn into a temporary directory whether shipped
   or not): exactly the five files, each square, in the form of §5.1, equal to
   the 32 px icon enlarged by its k with the margins of §7.6; two runs write
   the same bytes and a third changes nothing; it reads only the 32 px file
   and writes nothing without it. The review sheet is written, opaque.
6. **`driver.xml`**: `<small>` and `<large>` have `image_source="c4z"`; the
   proxy 5001 carries `image_source="c4z"`, `small_image` and `large_image`;
   the four paths name the same two files; each resolves under
   `src/awol_projector/www/` and is 16 and 32 px square; and nothing else in
   `driver.xml` names a picture but the shipped icons. If `navigator` is
   shipped, the files exist (and the `display_icons` entries, if declared,
   name exactly them with the matching `width` and `height`).
7. **Provenance and CI**: no image under `src/` or `tools/` but the shipped
   pair (R12: no master, sheet, candidate or reference picture); neither tool
   holds image data; `make_icons.py` imports only the standard library; no
   file of `tools/` or `tools/tests/` imports numpy, Pillow or the renderer;
   and the renderer writes through `make_icons.encode_png`, checks with
   `make_icons.problems` and takes its paths from `make_icons.COMPOSER`.

### 8.5 Beside the tool

`tools/build.sh`'s `check_package` already opens every built package; it
should also require every `image_source="c4z"` icon path of the `driver.xml`
(header and proxies) to be a file under `www/` in the package, since a
missing icon is silent in Composer (a generic icon appears) and, once a device
exists, cannot be put right for it (I2). `tools/probes/build.sh` needs the
same for the K17 probe (§10). Both are in place; neither reads the art, and
the change of the art on 2026-12-03 needs no change of either.

## 9. Control4 guidelines

How each item of [`c4-av-guidelines.md`](c4-av-guidelines.md) that this
contract touches is met.

| Item | Met how |
| --- | --- |
| **A57** a 16x16 small and a 32x32 large icon at 96 DPI, shipped in the `.c4z` under `www/` with `image_source="c4z"`; the proxy's images override the header's | Met: §2 and §3 declare both in the header and on the proxy, PNG with a 96 DPI `pHYs` chunk (§5.1). The icon is in the first build that creates a device (I2), the one condition that cannot be repaired later. |
| **A58** simplified artwork of the device's recognisable shape and colour, not a photo, no added text or logo beyond what is on the device; Navigator sizes 70, 90, 300, 512, 1024 only for drivers that declare `display_icons`; OS 4's 1024 px vector | Met in subject and function: the device's own recognisable shape in its own colours (R4, §7.2, §7.4), simplified into facets, rendered from numbers and not a photo (R12), centred, with a soft shadow, and with less marking than the device itself carries: no text and no logo (R11). The Navigator set is specified (§7.6) and shipped only if K17 finds a use, with `display_icons` then declared; the OS 4 vector is not shipped (§5.4). **Departure D4, narrowed, for the style**, below. |
| **A46** the proxy `name` is the device's default name in Composer and on Navigators | Unchanged: "AWOL LTV-3500 Pro"; it is the one thing FUND 19 documents Navigator showing (§4). |
| **A47** `lua_gen`, `IP`, `DriverWorks`, `Audio/Video` frozen | Unchanged; the icon lines touch none of them. |
| A33 transports, A34 binding class | Not touched. |

**D4 (`c4-av-guidelines.md` §7), narrowed on 2026-12-03: the icon's style is
not Control4's.** The SDK asks for icons in Control4's house look, simplified
vector artwork, so that they appear native (A58). This driver's icon now meets
the template's rules in subject and function: it is the device, in its own
shape and colours, simplified, centred, with a soft shadow and no text or
logo. What departs is its style alone: a faceted low-poly figurine, rendered as
a raster, rather than Control4's smooth vector illustration. Why: not a limit
of the projector but the owner's choice of the look (§7.1, "go with round 2
icons"). The first D4, neo-noir pixel art in a film prop's likeness, is
withdrawn with that art. Decided by: the owner chose the look; the contract
records the departure, and he was not asked to call it an exception.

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
proxy's" is `awol_probe_tv` against `awol_probe_icons`. The check does not
judge the drawing. The probe builder takes the Composer pair from
`src/awol_projector/www/` and draws the Navigator group with `python3
tools/make_icons.py --navigator --out <tmp>`, the 32 px icon enlarged (§7.6),
and copies the five files from `<tmp>/src/awol_projector/www/icons/device/`
into the probe's `www/icons/device/` (`--out` replaces the repository root,
§8.3; never a second copy of an icon under `tools/probes/`), and its "exactly
four files" rule grows for this probe only.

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
   px file (its colours inverted, alpha kept: `PROBE_ICONS_INVERT=1`) and
   update it in place: does the tree icon follow? (The Hue rule for a device
   created under a build that declared an icon, I2, held for a `tv` proxy or
   not.)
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
| Navigator shows the `experience_*` art of the probe that has them and not the other | Render the Navigator group at its sizes and ship it (§7.6: `SHIPPED` in the checker), and consider declaring `display_icons` (a K17b, one reboot) only if Navigator needs it. |
| Navigator shows the same picture for both | The files do nothing: they stay out of the package (I4), and Navigator's own picture for the proxy is what the owner sees. K12's `tv` or `projector` answer then decides which picture that is. |

## 11. Work split and files

The coordinator integrates; no agent runs `git`; one writer per file. The
first split, for the pixel art, was that of [`v1-design.md`](v1-design.md)
§12.2 (agents P15, P16 and P17 and the coordinator); this amendment's is
below, and where §12.2 still names agent P16 for the icon files, this table
names who writes them now.

| Owner | Files |
| --- | --- |
| Art and tool agent (this amendment) | `tools/icons/render_device.py` (new), `tools/make_icons.py`, `tools/tests/test_make_icons.py`, `docs/icons-design.md`, and the rendered `src/awol_projector/www/images/devices_sm/awol_projector_16.png` and `…/devices_lg/awol_projector_32.png` |
| Probe agent (P15), unchanged | `tools/probes/`: `awol_probe_icons` and its builder, which call `tools/make_icons.py --navigator --out <tmp>` exactly as before (§10); nothing there changes with the art |
| The coordinator, or the documents agent he names | `NOTICE`, `src/awol_projector/www/documentation.html`, `CHANGELOG.md`, `docs/c4-av-guidelines.md`, `docs/composer-checklist.md`, `docs/v1-design.md`, `docs/status.md`, `docs/README.md` |

What changes in the other files, by the writer of each:

- **`NOTICE`**: the sentence "The icon is a fan rendering of a prop from a
  1982 film; it is not affiliated with or endorsed by the film's rights
  holders." goes; the existing line that the project is not affiliated with
  AWOL Vision covers the icon.
- **The Documentation tab** (`documentation.html`, section 2): "a pixel-art
  machine whose lens throws a beam of light the way a projector's does" and
  the film sentence become a description of the projector's own figure; the
  `PENDING K17` comment stays.
- **The changelog**, for owners and dealers: the projector has its own icon in
  Composer's tree and lists, a figure of the projector itself, with the issue
  number (the line of the pixel art is rewritten, not added to).
- **`c4-av-guidelines.md`**: A57's "Q15 open" and A58's text say what §9 says;
  D4 is narrowed as §9 says; the second-pass row for A57 and A58 records the
  change.
- **`composer-checklist.md`**: step 42 and the line that points to it expect
  "its own icon, a grey figure of the projector" instead of the pixel-art
  machine.
- **`v1-design.md`**: V35 and V58 (the likeness, hand-authoring and naming)
  point to this amendment; V54's D4 and the A58 row are narrowed; Q11's answer
  gains the choice of 13:05; Q15 is answered ("go with round 2 icons"); §13.1
  records the four rounds. **`status.md`** and **`docs/README.md`**'s index
  entry for this file say the icon is a render of the projector, not pixel art
  of the film's machine.
- **Is the document for visitors?** No: it is a design contract. It is listed
  in the index of `docs/README.md` and not linked from the front page of
  `README.md`; `python3 tools/check_links.py --unlinked` will list it as
  unreached from the README, which is intended. Every link in this file works
  (`tools/check.sh --only links`).
- **GitHub**: the coordinator posts the review sheet in the pull request and,
  with private data replaced, in Discussions, and adds the issue to project
  board 4.

**Verification the agent runs:** `python3 -I tools/icons/render_device.py`
(twice: no change the second time) and `--check`; `python3 -I
tools/make_icons.py`; `python3 -I tools/make_icons.py --navigator --out
<scratch> --inspect <scratch>` and a look at the sheet; `python3 -B -m
unittest tools/tests/test_make_icons.py`; the probe builder's tests
(`tools/tests/test_probe_build.py`), which run `make_icons.py --navigator`;
`ruff check` and `ruff format --check` on the three Python files; `python3
tools/check_links.py`; then the coordinator runs `tools/check.sh` and
`tools/build.sh` and opens the built package to see both PNGs in it.

## 12. Constraints for a change of the art, in one list

1. Two rendered files, 16x16 and 32x32, each a render of the one model with
   facets sized for it; neither a reduction of the other (R1, R2).
2. PNG, RGBA, 8 bits, not interlaced, filter 0, 96 DPI (`pHYs` 3780 by 3780
   per metre), no other chunk; transparent pixels (0, 0, 0, 0) (§5.1).
3. Soft alpha only at the body's edge and in its ground shadow; a transparent
   background (R3).
4. At least 25 % opaque and 10 % transparent pixels, the top corners clear;
   one object; a box of at least 7/8 of the width and half the height (R5 to
   R7).
5. A mid-tone body: its mean colour at least 3:1 against white, #f0f0f0 and
   (24, 30, 44) (R8).
6. The projector itself, recognisable at 1x as a wide, low box with a bullnose
   front and a well in its top (R4); light from the upper left, matte (R9).
7. No text, letters, logo, wordmark or serial plate; none of AWOL's, Snap
   One's, Control4's or PJLink's marks (R11).
8. Made from numbers in the renderer; nothing traced, sampled or pasted from a
   photograph, a render or any picture, and no picture committed but the pair
   (R12).
9. The file names are `awol_projector_16.png`, `awol_projector_32.png` and
   `experience_<size>.png`, all lower case, under the paths of §2.
10. The renderer's `--check` agrees with the committed files on this VM, and
    `tools/make_icons.py` accepts them; the look is the owner's to approve
    before a release ships it (§7.3).
11. The first build of the real driver that creates a device anywhere (a probe
    does not count, V55) declares the pair; draft art in the right names and
    sizes is better than no declaration (I2).
