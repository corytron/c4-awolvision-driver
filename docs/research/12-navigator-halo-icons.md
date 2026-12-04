# 12 — The driver's own picture on Navigators and Halo remotes

The owner wants the driver's icon, the grey faceted figure of the LTV-3500 Pro
(the 16 and 32 px pair under `src/awol_projector/www/images/`), shown on
Navigators (T3, T4 and T5 touch screens, the Control4 app on phones and
tablets) and on Halo remotes, in place of the generic TV picture (issue #40,
un-parked on 2026-12-04). This note finds what each of those surfaces draws for
an AV device and where that picture comes from, ranks the ways of changing it,
and revises the check K17 of [`v1-design.md`](../v1-design.md) and
[`icons-design.md`](../icons-design.md) §10 into a test the owner can run. It
also says what the other request of 2026-12-04, a switch to the `projector`
proxy (issue #42), changes for the picture.

Research done 2026-12-04 on the VM, read-only: the SDK under
`~/c4-tools/reference/`, this project's documents and `driver.xml`, the Hue
project's icon notes and sync box driver, Snap One's public SDK repository
(the icon templates and a sample driver), Control4's public help pages, and
public third-party drivers on GitHub. Nothing was sent to the projector or the
controller. Snap One's and third parties' texts are paraphrased, never copied.
Revised later the same day after a check of every citation; the corrections
are folded into the text.

Marks:
- **VERIFIED**: read in an SDK document under `~/c4-tools/reference/`, or in a
  Snap One file or Control4 document whose public URL is given.
- **HOUSE**: measured on the owner's house, citing the repository document,
  issue or Discussion that records it (the Hue project's when it was measured
  there).
- **REPORTED**: a third-party source (a public driver, a forum, a review), with
  its URL. A third party's claim that something works on hardware is REPORTED,
  never VERIFIED.
- **ASSUMED**: an inference, with its reason.

## Summary of findings

1. **What a Navigator draws.** Snap One's icon guide expects a device's name
   to be shown below its icon (VERIFIED, SDK-OS3), and the name is the proxy's
   `name` (VERIFIED, FUND 19). The Watch menu lists the room's video sources
   (VERIFIED, C4-WATCH). That a display device has a tile of its own there is
   ASSUMED (open question 2). For the picture there are two known candidates:
   the driver's own Navigator icons, if it declares `navigator_display_option`
   with `display_icons` in its `<capabilities>`, or otherwise the stock picture
   for the proxy type (ASSUMED: FUND 19 says so for Composer, and nothing else
   could supply one). Whether the `experience_<size>.png` files alone can
   supply it is open (item 6). Today the house device declares no Navigator
   icons, so it gets the stock TV picture.
2. **The 16 and 32 px pair is documented for Composer only.** FUND 19 and the
   XML reference describe `<small>`, `<large>` and the proxy's `small_image` and
   `large_image` for Composer only (VERIFIED). That the Hue lights, whose proxy
   carries the same attributes, show Navigator's own picture is ASSUMED, not
   measured (Hue `docs/icons-research.md` §1, which cites Hue
   `docs/documentation-plan.md` §6, a planning sentence; `icons-design.md` §4
   marks it the same way). The pair stays right for Composer, but no document
   makes it the route to a Navigator.
3. **`navigator_display_option` is the route with the most evidence behind it.**
   - The element is documented for the UI Button proxy only (VERIFIED, UIB
     104/_1).
   - Snap One's icon guide applies it to device icons, which it defines as
     pictures of physical equipment, and asks for five sizes, 70, 90, 300, 512
     and 1024 px, saying the requirement applies to every driver that uses
     `display_icons` (VERIFIED, SDK-OS3).
   - One public capture of Director's item list carries
     `navigator_display_option` among the capabilities of six media service
     devices, each holding only a translation entry (`type` xml and a
     `translation_url` under `controller://driver/<name>/`) and no
     `display_icons` anywhere (REPORTED, DUMP; that it is genuine Director
     output is ASSUMED). It does not show an icon set reaching a Navigator.
   - Public drivers declare it on the `satellite`, `cable`, `media_player`,
     `avswitch`, `receiver` and `tv` proxies (REPORTED, read in the public
     files). One of them, a `receiver` proxy driver, says it saw its icon on
     Navigators and on handheld remotes (REPORTED, MONOLITH). None of them is a
     `projector` proxy driver, and the only `tv` one (EFIC1) has no hardware
     report for its icons: its README says the reclassified device's Watch tile
     is not yet confirmed on hardware and says nothing of the icons.
   - So it is likely, but not proven, that a `tv` or `projector` device takes its
     Navigator picture from this element.
4. **Halo and Halo Touch are reported to show a driver's declared icon. The
   SR-260 cannot.**
   - The Halo has a 2.8-inch colour screen and the Halo Touch a 3.2-inch
     touchscreen (REPORTED, DENALI). The Halo Touch shows Favorites and the
     Experience menus (VERIFIED, HALO-QR).
   - A UI Button driver's declared icon appears on Halo and NEEO remotes
     (REPORTED, DYNBTN), and the receiver driver above reports the same on
     handheld remotes (REPORTED, MONOLITH). That is all the Halo evidence: no
     Snap One or Control4 document read ties an icon to the Halo. (Snap One's
     2025 sample "Experience Button with Remote Icons", SDK-REMOTE, is about
     icons loaded from remote URLs, not about remotes.)
   - The SR-260's screen is text only (VERIFIED, SR260). It has nothing to draw,
     and the UI Button proxy's `ICON_CHANGED` sends a text description for list
     interfaces instead of a picture (VERIFIED, UIB 106/_1).
5. **There is no Composer setting for a device's Navigator picture.**
   Composer's per-room Watch and Listen dialog sets only the order and the
   visibility of devices (REPORTED, C4-VIS). The UI Configuration agent sets
   wallpaper, the screen saver and favourites (REPORTED, C4-UIC). Composer's
   only icon picker is for engraving keypad buttons (REPORTED, search result
   from Control4's dealer help). Dealer forums say a custom device picture needs
   a driver that carries it (REPORTED, C4F-OS3). The dealer route the brief
   asked about does not exist, so this has to be a driver change.
6. **The `experience_<size>.png` files alone are untested, and they are the one
   route that could spare the house device a reboot.**
   - The file names are Control4's convention for minidrivers. Those go through
     Control4's build, or a developer edits an existing driver's `driver.xml`
     (VERIFIED, FUND 21/_1). Nothing documents a Navigator that looks for the
     files without the declaration.
   - Against the declaration being needed: MONOLITH's comments say every
     first-party driver ships the five sizes and that no receiver driver in the
     author's local Composer library declares the element (REPORTED). Control4's TuneIn
     package ships `www/icons/device/experience_80.png` and `_90` (VERIFIED,
     API 8/_16), and its item in the capture carries `navigator_display_option`
     with no `display_icons` (REPORTED, DUMP). A media service may name its
     icons another way, so TuneIn does not show that files alone work; it shows
     the convention in use without the element.
   - For the declaration being needed: every public third-party driver read
     ships the files with it (REPORTED, read in the public files).
   - Files are not capabilities, so shipping them is an ordinary update with no
     reboot (§5). If they suffice, the house's `tv` device gets the art with no
     reboot and no new device. `awol_probe_icons` (the files, no element) is
     already built and stays in the probe run (§7).
7. **Cost.**
   - The element sits inside `<capabilities>` (VERIFIED, UIB 104/_1).
     Updating the house device in place to a build that adds it is a
     capabilities change: Composer asks "Restart Director?", and the owner must
     reboot the controller from System Manager (HOUSE, `edge-cases-control4.md`
     F5; the Hue sync box's button icons needed exactly that, Hue
     `CHANGELOG.md`, Unreleased, the Navigator-buttons line (#568), and Hue
     Discussion 592, "the System Manager reboot owed since beta 4").
   - A new driver whose first build already carries it costs no reboot. The Hue
     sync box driver was added new with its capabilities and no reboot (HOUSE,
     Hue Discussion 549), and v1 V64 relies on the same rule for the probes.
   - So a probe can test the element without a reboot.
     [`icons-design.md`](../icons-design.md) §10 left it out of the probe "as a
     capability and a reboot". That holds only for an installed driver, not for a
     new probe.
   - The files alone, without the element, cost no reboot on any device
     (ASSUMED from F5, §5).
8. **What is fixed when a device is created.**
   - The Composer tree icon is fixed at creation (HOUSE, F28; Hue
     `docs/design.md`, builds 125 and 135).
   - Capabilities are not: devices take changed capabilities after a reboot
     (HOUSE, F5). So Navigator icons added to an existing device are expected to
     show after the reboot (ASSUMED). The Hue sync box's buttons are this house's
     precedent: the owner saw them in all four Experience menus on 2026-12-04
     (HOUSE, Hue #608), but whether they showed their own pictures is not
     recorded.
   - A `projector` device would be created new (issue #42). If its first build
     declares both the pair and the Navigator set, neither question arises, but
     the new device replaces the house's `tv` device: every connection and
     programming line is made again, and the `tv` device is removed under #42's
     own contract (issue #42;
     [`10-projector-migration-edge-cases.md`](10-projector-migration-edge-cases.md),
     summary 2).
9. **The `projector` proxy's stock picture is undocumented.** Director's item
   data records `devices_sm/tv.gif` and `devices_lg/tv.gif` as a `tv` device's
   defaults (REPORTED, DUMP). Nothing read says what Composer or Navigator
   draws for a `projector` device. If the driver's own icons work, the stock
   picture no longer matters. If they do not, the projector proxy's stock
   picture is the only other change available, and the probe below shows it at
   no extra cost.

## Recommendation

1. **The route:** declare `navigator_display_option` for proxy binding 5001 with
   the five sizes, as files `www/icons/device/experience_<size>.png` addressed as
   `controller://driver/<driver file name>/icons/device/experience_<size>.png`,
   never an internet URL. There is no documented route that avoids a driver
   change, and this is the route Snap One's icon guide describes and the one
   public driver with a hardware report uses (MONOLITH). The files alone may be
   enough (§3.4), which would spare the `tv` device its reboot, so the probe
   tests that too. Do not add a UI Button proxy for the picture (§3.6): it is a
   button beside the device, not the device's own tile, and a released driver
   can never gain a proxy (VERIFIED, FUND 14/_2).
2. **Prove it with new probes first, at no reboot**, in a scratch room (§7):
   `awol_probe_navicons` (`tv` proxy, the element and the five files) and its
   projector twin `awol_probe_navicons_projector`, beside `awol_probe_icons`
   (the files without the element, already built) and `awol_probe_projector`
   (the projector proxy's stock picture). The probe builder needs the changes
   listed in §7 first. Nothing on the house device changes.
3. **Ship it where it costs least, by what the probes showed.**
   - If `awol_probe_icons` shows the art, the `tv` driver ships the files alone
     in an ordinary update: no reboot, no new device.
   - If only the declared element shows it, the `tv` driver ships the set in a
     1.1 update in place, with the one System Manager reboot.
   - The projector driver of #42 carries the set in its first build only if
     `awol_probe_navicons_projector` showed the art, and only once #42 is
     decided on its own merits: for the picture alone it trades the reboot for
     a migration (a new device, every connection and programming line made
     again, the `tv` device removed under #42's contract).
   - Either way the set goes in once, and later art changes replace only the
     files (an ordinary update, then Refresh Navigators).
4. **Render the set rather than enlarging the 32 px icon.** The owner will judge
   the look as well as whether it shows. The renderer can be extended to draw
   the model at each size inside the artwork box of Snap One's template:
   centred horizontally, offset from the top, room left below for the shadow
   (§4); today it draws only the Composer sizes and the 512 px master (§7). The
   enlarged 32 px group of [`icons-design.md`](../icons-design.md) §7.6 shows
   24 px blocks at 1024.
5. **Look at the Hue Sync button first.** It is free, and it tells whether this
   house's Navigators and Halo remotes draw a driver's own icons at all (open
   question 1).

## 1. Sources

| Short name | Where |
| --- | --- |
| FUND 19 | `~/c4-tools/reference/docs-driverworks-fundamentals/source/includes/19_driver_icon_management/_1-DRIVERICONMANAGEMENT.md` |
| FUND 21/_1 | `…/docs-driverworks-fundamentals/source/includes/21_universal_minidrivers/_1-OVERVIEW.md` (the minidriver artwork names) |
| FUND 14/_2 | `…/docs-driverworks-fundamentals/source/includes/14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md` |
| API 8/_16 | `~/c4-tools/reference/docs-driverworks-api/source/includes/8_file/_16-UNZIP.md` (a listing of Control4's `TuneIn.c4z` with `www/icons/device/experience_80.png` and `_90`) |
| XML 15 | `~/c4-tools/reference/docs-driverworks-xml/source/includes/15_common_xml/_26-small.md`, `_27-large.md` (both "used to represent the driver in Composer Pro") |
| UIB 103/_1, 104/_1, 106/_1 | `~/c4-tools/reference/docs-driverworks-proxyprotocol-uibutton/source/includes/103_ui_button_proxy_overview/_1-UIBUTTONPROXYOVERVIEW.md`, `104_ui_button_proxy_capabilities/_1-UIBUTTONCAPABILITIES.md`, `106_ui_button_protocol_notifications/_1-ICONCHANGED.md` (the same texts are under `docs-driverworks-proxyprotocol/`) |
| PP tv, PP projector | `~/c4-tools/reference/docs-driverworks-proxyprotocol/source/includes/28_tv_proxy_commands/` to `30.5_tv_proxy_events/`, `17_projector_protocol_notifications/`, `18_projector_proxy_commands/`: no page mentions an icon or image (searched) |
| SDK-OS3, SDK-OS4 | Snap One, `icon_templates/OS3/README.md` and its PDF, and `icon_templates/OS4/README.md`, https://github.com/snap-one/docs-driverworks/tree/master/icon_templates (read 2026-12-04) |
| SDK-SKETCH | The same folder's `OS3/templates/Device & Service Icon Template 3.0.sketch`: its artboard export list and layer geometry, read as numbers |
| SDK-REMOTE | Snap One, `sample_drivers/uibutton_remote_icons/driver.xml`, `driver.lua` and `uibutton_remote_icons.c4zproj` ("Experience Button with Remote Icons", 2025-03-20), same repository: a UI Button whose Navigator icons are loaded from URLs, five sizes per state. Every `Icon` is an https address of a PNG in the repository's `remote/` folder, which the package does not carry (its project file packs `www/`, `driver.xml` and `driver.lua`; `www/` holds only `icons/device_sm.png` and `device_lg.png`). "Remote" means a remote URL; the sample says nothing of the Halo or any handheld remote |
| DUMP | A public capture of Director's `/api/v1/items` answer, https://github.com/The1TrueJoe/control4-fake-navigator/blob/main/backend/demo/items.json (third party, so REPORTED; that it is genuine Director output is ASSUMED, as the Hue note assumed). Its `navigator_display_option` entries are on six media service items only, each a translation entry with no `display_icons` |
| MONOLITH | https://github.com/ajguerre1/Control4-Monolith-HTP1/blob/main/driver.xml, a `receiver` proxy driver whose comments say its `display_icons` were seen on Navigators and handheld remotes, that first-party drivers ship the five sizes, and that no receiver driver in the author's local Composer library declares the element (pushed 2026-08-31) |
| EFIC1 | https://github.com/efic1/C4-AndroidTV, a `tv` proxy driver that declares `display_icons` at 70, 90 and 300 px; its README says the reclassified device's Watch tile is not yet confirmed end to end on hardware, and says nothing of the icons, so they are unconfirmed on hardware |
| OTHERS | `driver.xml` of https://github.com/bmrowe/control4-apple-tv (`media_player`), https://github.com/Greg-MM/C4-AndroidTV (`cable`), https://github.com/scruzals/Berto (`satellite` drivers declare it; its BenQ `projector` driver does not), https://github.com/Pulse-Eight/drivers (`satellite`), https://github.com/alexraddas/control4_drivers (`avswitch` template); found with GitHub code search for the element (61 files, read 2026-12-04) |
| DYNBTN | https://github.com/finitelabs/control4-dynamic-buttons, a UI Button driver; its `CHANGELOG.md` (v20261113, v20261115) on Halo and NEEO remotes |
| BICONS | BNet Solutions, bIcons driver manual, https://www.bnet4solutions.com/c4_drivers/bIcons.pdf ("Custom driver build" and "Known issues") |
| HALO-QR | Control4, Halo Remote Touch button guide, https://docs.control4.com/docs/product/halo-remote-touch/quick-reference/english/latest |
| DENALI | Reviews of the Halo and Halo Touch, https://denalitechs.com/blogs/control4-halo-button-remote-review/ and https://denalitechs.com/blogs/control4-halo-remote-review/ |
| SR260 | Control4, SR-260 user guide, https://docs.control4.com/docs/product/system-remote-control-sr-260/user-guide/english/latest |
| C4-VIS, C4-UIC | Control4 dealer help: "Change the order and visibility of devices", https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/change_the_order_of_watch.htm; "Using the UI Configuration agent", https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/using_the_ui_configuration.htm |
| C4-WATCH | Control4 user guide, "Watch basics", https://docs.control4.com/help/c4/user/userguide/content/topics/entertainment/basics-watch.htm |
| C4F-OS3 | C4 Forums, "Custom Icons in OS3", https://www.c4forums.com/forums/topic/30552-custom-icons-in-os3/, and related threads (seen only as search-engine extracts, the site refuses automated readers; the dates of the posts were not read) |
| C4DB | Control4's public driver database, `https://drivers.control4.com/solr/drivers/select?q=*:*&fq=primaryProxy:"projector"` (936 drivers with the `projector` primary proxy on 2026-12-04, Control4's own certified 2026 Epson drivers among them) |
| HUE | `~/projects/c4-hue-driver`: `docs/icons-research.md`, `docs/documentation-plan.md` §6, `docs/design.md` (builds 125 and 135), `src/hue_syncbox/driver.xml`, `CHANGELOG.md` (Unreleased, the Navigator-buttons line, #568; prereleases are not listed there), issue #608, Discussions 549 and 592 |
| EC, V | [`edge-cases-control4.md`](../edge-cases-control4.md) (F5, F28), [`v1-design.md`](../v1-design.md) (V2, V55, V56, V64, K12, K17) |
| R10 | [`10-projector-migration-edge-cases.md`](10-projector-migration-edge-cases.md) (summary 2: no device can be converted; the swap re-makes every connection and programming line) |
| TOOLS | this repository's `tools/build.sh` (the icon check of `check_package`), `tools/probes/build.sh` (`ALL`, `DELTAS`, `icon_files`, `check`), `tools/icons/render_device.py` (its `main`), `tools/make_icons.py` (`NAVIGATOR`) |

## 2. What each surface draws for an AV device

| Surface | Screen | What it draws for a device | Where the picture comes from | Marks |
| --- | --- | --- | --- | --- |
| Composer tree, Items pane | 16 px | the device's icon | `<small>` and the proxy's `small_image`; a proxy device's tree icon follows the driver only if the build that created it declared one | VERIFIED, FUND 19; HOUSE, F28 |
| Composer List View | 32 px | an icon tile, or for some proxies a status tile with Composer's own picture | `<large>`, or the proxy's `large_image`, which wins | VERIFIED, FUND 19; HOUSE, Hue `icons-research.md` §2 |
| T3, T4, T5 touch screens; the Control4 app (iOS, Android) | full colour | Watch and Listen tiles (a picture, the name below; a display's own tile ASSUMED, open question 2); Experience buttons; favourites | the device's `display_icons` if declared (ASSUMED for `tv` and `projector`, REPORTED for `receiver`); perhaps the `experience_<size>.png` files alone (untested, §3.4); otherwise Navigator's stock picture for the proxy (ASSUMED); the app takes the larger sizes on high-resolution screens (VERIFIED, SDK-OS3) | as given |
| Halo, Halo Touch | 2.8-inch colour, buttons only; 3.2-inch colour touchscreen | Watch and Listen lists, Favorites, Experience menus, custom buttons | a UI Button driver's declared icon (REPORTED, DYNBTN); a `receiver` driver's `display_icons` (REPORTED, MONOLITH); no Snap One or Control4 document read ties an icon to the Halo | as given; screens REPORTED, DENALI; menus VERIFIED, HALO-QR |
| NEEO remote | colour | buttons with the driver's icon | as Halo (REPORTED, DYNBTN) | REPORTED |
| SR-260 | backlit, text only | a text list of rooms and devices | nothing to draw | VERIFIED, SR260; UIB 106/_1 |
| OS 4 (X4) clients | not checked | not checked | Snap One asks X4 driver icons to be one 1024 px SVG on a solid colour, artwork about 70 % of the canvas (VERIFIED, SDK-OS4), and documents no XML that names it | VERIFIED as far as it goes |

Three places in a Navigator can show a display device, and the documents
settle none of them for a `tv` or `projector` device:

- **The Watch menu.** It lists the room's video sources, with pictures that
  depend on the installed devices (VERIFIED, C4-WATCH). Composer sets per room
  and per menu which devices show and in what order (REPORTED, C4-VIS). Whether
  the display itself is one of those tiles is ASSUMED. The owner's report of a
  generic TV picture for the device suggests it is, and open question 2 settles
  it.
- **The device's own control page.** Whether it shows the picture at all is
  not documented.
- **A "Devices" list.** The display proxies' ON and OFF exist so that the power
  state shows in Composer and in Navigator's Devices list (VERIFIED, PP
  28_tv_proxy_commands/_27-ON_.md, 18_projector_proxy_commands/_27-ON_.md).
  Whether that list has pictures is not documented.

## 3. The candidate routes

### 3.1 The proxy's default (what the house shows now)

- With no custom images, Composer shows the proxy's own icon (VERIFIED, FUND
  19).
- Director's item data for a `tv` device records the proxy's defaults as
  `devices_sm/tv.gif` and `devices_lg/tv.gif`, beside a copy of the driver's
  `<proxy>` image attributes (REPORTED, DUMP; genuine Director output
  ASSUMED).
- Navigator's stock pictures are its own, and no document describes them.
- The house device declares no Navigator icons (VERIFIED,
  `src/awol_projector/driver.xml`), so whatever the owner sees on a Navigator
  today is the stock `tv` picture (ASSUMED, consistent with his report).

### 3.2 `<small>`, `<large>`, `small_image`, `large_image`

These are for Composer only. FUND 19 describes all four for Composer's three
panes, and XML 15 says the same of `<small>` and `<large>` (VERIFIED). The
only Navigator-facing attribute FUND 19 names is the proxy's `name`. That Hue
lights whose `<proxy>` carries both image attributes show Navigator's own light
picture is ASSUMED: nothing on this house has measured it (Hue
`docs/icons-research.md` §1 marks it assumed and cites Hue
`docs/documentation-plan.md` §6, a planning sentence; `icons-design.md` §4
marks it ASSUMED too). The AWOL driver already declares the pair (V55), so
the house device's tree icon should be the grey figure, because the device was
created by beta 1, build 36, which declared it (HOUSE, deploy issue #35; v1
V55). Checklist step 42 has not recorded this look yet.

### 3.3 `navigator_display_option` with `display_icons` (recommended)

**What is documented.** UIB 104/_1 (VERIFIED):

- The element lives inside `<capabilities>` and names a proxy binding.
- It holds `display_icons`: one `Icon` per size with `width` and `height`, and
  optional `state` groups, each with its own `id` and its own `Icon` set.
- Its icons for proxies other than the Media Service Proxy are 300, 90 and
  70 px.
- The `controller://driver/<name>/` scheme reaches the package's `www/`
  folder, and the name must be the driver's file name.

The page's heading spells the element in the plural, but its example and every
working driver use the singular `navigator_display_option`.

ICON_CHANGED (UIB 106/_1, VERIFIED) is how a UI Button driver picks a state:
an empty icon name means the default, and a text description stands in for the
picture on list interfaces. Snap One's icon guide says the five sizes 70, 90,
300, 512 and 1024 are required for device icons, apply to every driver that
uses `display_icons` (UI Button drivers included), and that Android and iOS
take the larger sizes (VERIFIED, SDK-OS3).

**Why it should work for a display, though no page says so.**

1. The public capture of Director's item list carries
   `navigator_display_option` inside the `capabilities` of six media service
   devices (REPORTED, DUMP; genuine Director output ASSUMED). Each holds only a
   translation entry: `proxybindingid` 5001, `type` xml and a `translation_url`
   of `controller://driver/<name>/translations`. No `display_icons` appear
   anywhere in it. So it shows that the element's name reaches Director's item
   data for one proxy, and nothing about an icon set or a `tv` device.
2. Snap One's own words tie the sizes to device icons, which it defines as
   pictures of physical equipment (VERIFIED, SDK-OS3).
3. Third-party AV drivers declare it on `satellite`, `cable`, `media_player`,
   `avswitch`, `receiver` and `tv` proxies (REPORTED, read in the public files:
   OTHERS, EFIC1, MONOLITH). The `receiver` driver's author records that the
   icon showed on the owner's Navigators and handheld remotes, after a scan of
   Composer's files had wrongly suggested it would not (REPORTED, MONOLITH).
4. Against it: older forum posts, seen only as search extracts, said proxies
   then took no custom icons except media services (REPORTED, C4F-OS3 and
   related threads; the extracts speak of OS 2.6, and their dates were not
   read). The 2026 receiver report is newer.

**Exact text for binding 5001** of `awol_projector.c4z`, inside the existing
`<capabilities>` (the form of [`icons-design.md`](../icons-design.md) §3 step 3,
written out):

```xml
<navigator_display_option proxybindingid="5001">
	<display_icons>
		<Icon width="70" height="70">controller://driver/awol_projector/icons/device/experience_70.png</Icon>
		<Icon width="90" height="90">controller://driver/awol_projector/icons/device/experience_90.png</Icon>
		<Icon width="300" height="300">controller://driver/awol_projector/icons/device/experience_300.png</Icon>
		<Icon width="512" height="512">controller://driver/awol_projector/icons/device/experience_512.png</Icon>
		<Icon width="1024" height="1024">controller://driver/awol_projector/icons/device/experience_1024.png</Icon>
	</display_icons>
</navigator_display_option>
```

- The files are `www/icons/device/experience_<size>.png` in the package.
  Each `Icon` is a `controller://driver/<file name>/` address into the
  package, never an internet URL (no internet reliance, `CLAUDE.md`).
- A driver under another file name (the `projector` successor of #42) puts
  its own file name in the path. That the match is case-sensitive is REPORTED
  (MONOLITH). **No check guards it today.** `tools/build.sh`'s icon check
  (`icons-design.md` §8.5) reads only the `image_source="c4z"` paths of
  `<small>`, `<large>` and the proxy's `small_image` and `large_image`; it never
  reads an `Icon` under `display_icons`, so a wrong case, a wrong file name or
  a missing experience file would pass silently. Both `tools/build.sh` and
  `tools/probes/build.sh` need a new check: every `display_icons/Icon` and
  `display_icons/state/Icon` must start with `controller://driver/<the
  package's exact base name>/`, and `www/<the rest>` must be in the package.
- No `state` group is declared. ICON_CHANGED is a UI Button notification, and
  sending it to a `tv` or `projector` binding is undocumented, so the device
  has one picture. If the Halo ignores the plain set while Navigators draw it,
  no document offers a next step. One cheap try, with no evidence that it
  helps: Snap One's UI Button sample declares a `Default` state holding the
  same icons as its plain set (VERIFIED, SDK-REMOTE), so that form is Snap
  One's own for a UI Button, and a client that reads only state groups is
  conceivable (ASSUMED). A probe with that state costs no reboot (§7). Its
  `Icon` paths stay `controller://driver/<file name>/…`, never the sample's
  https addresses.

### 3.4 The `experience_<size>.png` files without a declaration

- FUND 21/_1 names `device/experience_70.png`, `_90` and `_300` under
  `www/icons/` for minidriver artwork, and API 8/_16 lists such files
  (`experience_80` and `_90`) in Control4's `TuneIn.c4z` (VERIFIED).
- Minidrivers go through Control4's build, or a developer takes an existing
  driver and edits its `driver.lua` and `driver.xml` (VERIFIED, FUND 21/_1).
  The documents do not show whether a Navigator finds the files by their names.
- Evidence that the files may be enough without the element:
  - MONOLITH's comments say every first-party driver ships the five sizes,
    and that no receiver driver in the author's local Composer library
    declares the element (REPORTED).
  - TuneIn's item in the capture carries `navigator_display_option` with no
    `display_icons` (REPORTED, DUMP). A media service may name its icons in
    its translations, so this shows the file-name convention in use without
    the element, not that files alone work.
- Evidence the other way: every public third-party driver read ships the files
  with the declaration (REPORTED, read in the public files: OTHERS).
- Why it matters most on the `tv` path: files are not capabilities, so
  shipping them is an ordinary update with no reboot (§5). If files alone
  show the art, the house's `tv` device gets it without the reboot and without
  a new device, which no other route offers.
- This is the old K17's question, and `awol_probe_icons` (the files without
  the element) is already built and costs no reboot. It stays in the run of
  §7 beside the declared probes. Open question 4 (how Control4's own AV
  drivers carry their pictures) informs it, but only a Navigator shows what a
  Navigator draws (MONOLITH's own lesson).

### 3.5 A Composer setting for the device's picture

None was found.

- Composer's per-room Device Visibility and Display Order dialog orders and
  hides devices in each Experience menu, with no picture field (REPORTED,
  C4-VIS).
- The UI Configuration agent has Wallpaper (up to ten dealer images per room),
  Screen Saver and Favorites (REPORTED, C4-UIC).
- Older Navigators let a user change a favourite's icon among stock types
  (REPORTED, Control4 System Quick Start Guide, OS 2 era, in search results),
  which is not a custom image and not the device's tile.
- Dealers on C4 Forums answer that a custom device picture needs a driver that
  carries it, unchanged in OS 3 (REPORTED, C4F-OS3).
- Third-party icon products are all drivers: UI Button style tiles such as
  bIcons and Dynamic Buttons (REPORTED, BICONS, DYNBTN).

### 3.6 A UI Button with the projector's picture

- A UI Button is documented to carry its own pictures on any Experience menu
  (VERIFIED, UIB 103/_1, 104/_1).
- On this house, the Hue sync box's four buttons appear in all four menus by
  default and needed hiding (HOUSE, Hue #608).
- Remotes show such icons (REPORTED, DYNBTN).
- But it would be a second tile beside the display's own, not the display's
  picture.
- It cannot be added to the released `awol_projector` driver (a proxy can
  never be added: VERIFIED, FUND 14/_2), so it would be a separate small driver.
- Kept as the fallback only if §3.3 fails on every surface and the owner wants
  a picture anyway.

### 3.7 The `projector` proxy's stock picture

Nothing read says what Composer or Navigator draws by default for a
`projector` device (searched: PP projector, FUND 19, XML 15, SDK, the
Composer help pages). FUND 19 says Composer's own pictures are installed with
Composer, in its `Images` folder (VERIFIED). So the Windows session can list
whether a projector picture exists there (open question 3). Navigator's stock
set cannot be read from the VM. The revised probe shows it by placing
`awol_probe_projector`, which declares no icons, beside the others (§7).

### 3.8 Ranking

Ranked first by documented support, then by what the owner must do.

| Rank | Route | Documented support | What the owner does | Reboot |
| --- | --- | --- | --- | --- |
| 1 | `navigator_display_option` in the projector driver's first build (only once #42 is decided on its own merits) | the element (UI Button page), the five sizes for device icons (SDK-OS3); a working `receiver` precedent (REPORTED, MONOLITH); for a `projector` device, only the reading of `awol_probe_navicons_projector` (§7) | #42's migration: a new device, every connection and programming line made again by the Windows session, the `tv` device removed under #42's contract (R10); then looks at three surfaces once | none for the icons (a new driver), but the migration above |
| 2 | `navigator_display_option` added to the `tv` driver by an update in place (1.1) | the element and the sizes as above; for a `tv` device, the reading of `awol_probe_navicons` | looks, plus one System Manager reboot | one |
| 3 | The `projector` proxy's stock picture (#42 alone, no icons) | none for the picture; the proxy itself is documented and current (VERIFIED, PP projector; REPORTED, C4DB) | #42's migration, then looks | none, but the migration |
| 4 | The `experience_*` files without the declaration | the names, for minidrivers (FUND 21/_1); first-party drivers reportedly ship them without the element (REPORTED, MONOLITH; TuneIn, API 8/_16 and DUMP) | looks | none, even on the `tv` device (an ordinary update) |
| 5 | A separate UI Button driver with the picture | fully documented for buttons (UIB 103 to 106) | hides it from the menus that do not fit (Hue #608) and lives with a second tile | none if new |
| — | A Composer setting | none exists (REPORTED, C4-VIS, C4-UIC) | — | — |
| — | `small_image`, `large_image` | documented for Composer only | already done | — |

Rank 1 is first only once #42 is decided on its own merits (§6). For the
picture alone it is not cheaper than rank 2: it trades one reboot for a
migration. If `awol_probe_icons` shows the art, rank 4 moves above rank 2,
because it gives the house's `tv` device the picture with no reboot and no
new device.

## 4. Sizes, states and backgrounds

- **Composer**: 16 and 32 px at 96 DPI (VERIFIED, FUND 19). Shipped.
- **Navigators and the app**: 70, 90 and 300 px in the element's page
  (VERIFIED, UIB 104/_1). 512 and 1024 px are required by Snap One's guide,
  for the app on high-resolution screens (VERIFIED, SDK-OS3). Which size each
  device picks is not documented.
- **Halo and Halo Touch**: no size is documented for them. Their screens are
  480 by 640 and 480 by 800 pixels (REPORTED, DENALI). The same five files are
  expected to cover them (ASSUMED: the remotes are reported to draw a driver's
  declared set, DYNBTN and MONOLITH, and no other set is known).
- **The Media Service Proxy set** (20 to 140 px in 10 px steps) is only for
  that proxy (VERIFIED, SDK-OS3). Snap One's template exports those sizes too,
  together with the five and the two Composer files (VERIFIED, SDK-SKETCH: its
  export names are `experience_<size>`, `device_lg` and `device_sm`). Not
  needed here.
- **States.** One default picture is required. State groups are optional and
  are switched by ICON_CHANGED (VERIFIED, UIB 104/_1, 106/_1). The "Selected"
  and "Default" states of Snap One's URL-icon sample are names the driver sets
  on each press, not a selection look drawn by Navigator (VERIFIED, SDK-REMOTE
  `driver.lua`). A display has no documented way to switch states, so no
  selected variant is drawn.
- **Light and dark.** The element has no background or theme variant: one
  transparent set must hold on a dark wallpaper and on light screens alike
  (VERIFIED: the element has only `Icon` and `state`). The icon contract's rule
  R8 already holds the art to a 3:1 mean contrast on white, #f0f0f0 and a dark
  wallpaper (`icons-design.md` §6).
- **Placement.** Snap One's OS 3 template draws the artwork inside an 888 by
  888 box on the 1024 canvas, 68 px from each side and 32 px from the top. That
  leaves 104 px below for a two-layer drop shadow: blur 58 at a 35 px drop with
  black at 30 %, and blur 23 at 12 px with black at 20 %, in 1024 px units
  (VERIFIED, SDK-SKETCH; SDK-OS3 says the art is centred horizontally and
  offset from the top because of OS 3's shadow). The probe group of
  `icons-design.md` §7.6 sits centred at 75 %. A rendered set should follow the
  template's box: about 87 % wide, top-offset, with the model's own ground
  shadow standing in for the template's.
- **Format**: PNG with transparency, as every public example uses, carried in
  the package and addressed by `controller://driver/<file name>/`, never by an
  internet URL as in Snap One's URL-icon sample. The 96 DPI `pHYs` chunk that
  `make_icons.encode_png` writes is harmless at these sizes (ASSUMED).
- **OS 4**: one 1024 px SVG on a solid background, artwork about 70 % and
  centred (VERIFIED, SDK-OS4). No document says where `driver.xml` names it or
  whether drivers outside Control4's database use it, so it is not shipped
  (unchanged from `icons-design.md` I5).

## 5. Reboots, caches, and what is fixed at creation

| Question | Answer | Marks |
| --- | --- | --- |
| Is declaring the Navigator set a `<capabilities>` change? | Yes: the element sits inside `<capabilities>` | VERIFIED, UIB 104/_1 |
| Does adding it to the installed house device cost a reboot? | Yes: Composer asks "Restart Director?", Yes does not load it, and the owner reboots the controller from System Manager | HOUSE, F5; the Hue sync box's button icons, Hue `CHANGELOG.md`, Unreleased, the Navigator-buttons line (#568), and Hue Discussion 592 ("the System Manager reboot owed since beta 4") |
| Does a new driver that carries it from its first build cost a reboot? | No: a new driver's capabilities load when its first device is created | HOUSE, Hue Discussion 549 (the sync box driver added new, no reboot); v1 V64 |
| Is the Composer tree icon fixed at creation? | Yes: a device follows the driver's icon only if the build that created it declared one | HOUSE, F28; Hue `docs/design.md` builds 125, 135 |
| Are a device's Navigator icons fixed at creation? | Probably not: capabilities follow the driver after a reboot | ASSUMED from F5; the Hue sync box buttons are the house's test case (open question 1) |
| Does a change of the picture files alone need a reboot? | No: files are not capabilities; an ordinary update, then File ▸ Refresh Navigators. This holds for adding the files to the house's `tv` device as well, which is why files alone (§3.4) are the one route that could need no reboot there | ASSUMED from F5 (only `<capabilities>` changes need it); BICONS: Navigator icon references are gathered into the Navigator configuration at a refresh |
| Do Navigators cache icons? | Yes, persistently: an updated picture can stay old after a refresh until the Navigator is restarted | REPORTED, BICONS ("Known issues") |
| Does #42's new device change this? | It moves the cost rather than removing it: the projector device is created new, so its first build carries the pair (tree) and the Navigator set (capability) with no reboot, but it replaces the house's `tv` device: a new device, every connection and programming line made again, the `tv` device removed under #42's own contract | from the rows above; issue #42; R10 summary 2; `CLAUDE.md` (deleting a device loses its state and every connection and programming line that names it) |

## 6. The `projector` proxy and the picture

- **Feasibility of #42.** The `projector` proxy is current. Control4 keeps a
  separate document set for it (VERIFIED, PP projector; its split repository was
  pushed 2026-11-30, `05-control4-side.md` §1.1). Control4's own driver
  database lists 936 drivers with it as the primary proxy. Among them are
  Control4-made Epson drivers certified in October 2026, with the proxy binding
  class `TV` and a Room Selection output connection (REPORTED, C4DB). That is
  #42's business, but it means a projector device is an ordinary thing for
  Composer and Navigator.
- **What it changes for the picture.** Unknown by document (§3.7), and
  Navigator may honour the element for one proxy and not another. If §3.3 works
  on a `projector` device (`awol_probe_navicons_projector`), the stock picture
  no longer matters, and the proxy question can be settled on other grounds.
- **What it changes for the plan.** If #42 goes ahead on its own merits and
  the projector twin showed the art, the Navigator set belongs in the projector
  driver's first build, beside the pair, and the reboot of rank 2 is never
  needed. The migration is #42's cost, not the picture's, and the picture alone
  is no reason to take it on. The probes below show what the projector driver
  would look like at a glance: our art on a `projector` tile, our art on a
  `tv` tile, and the projector proxy's own picture for comparison.

## 7. The K17 probe plan, revised

What changes from [`icons-design.md`](../icons-design.md) §10 and V56: two new
probes **declare** the element, because a new probe driver loads its
capabilities with no reboot (§5). One is on the `tv` proxy, the other on the
`projector` proxy, so the projector outcome the owner asked about is measured
and not inferred from the `tv` one. The files-only probe `awol_probe_icons`
stays in the run, because files alone are the one route that could spare the
house's `tv` device its reboot (§3.4). The comparison with the stock picture
uses the house device itself and `awol_probe_projector`, which leaves K12's
two probes undeclared, as V55 requires. The one reboot is spent only at the
end, and only if the house stays on the `tv` driver and the files alone did
not show the art.

**The test build** (built on the VM, never on the house as the real driver):

- `awol_probe_navicons.c4z`: `tools/probes/awol_probe_icons/driver.xml` (the
  base display probe with the pair declared) plus the element, under its own
  `<name>`, `<model>` and proxy name ("AWOL Probe Nav Icons"). The element is
  this block inside `<capabilities>`:

  ```xml
  <navigator_display_option proxybindingid="5001">
  	<display_icons>
  		<Icon width="70" height="70">controller://driver/awol_probe_navicons/icons/device/experience_70.png</Icon>
  		<Icon width="90" height="90">controller://driver/awol_probe_navicons/icons/device/experience_90.png</Icon>
  		<Icon width="300" height="300">controller://driver/awol_probe_navicons/icons/device/experience_300.png</Icon>
  		<Icon width="512" height="512">controller://driver/awol_probe_navicons/icons/device/experience_512.png</Icon>
  		<Icon width="1024" height="1024">controller://driver/awol_probe_navicons/icons/device/experience_1024.png</Icon>
  	</display_icons>
  </navigator_display_option>
  ```

- `awol_probe_navicons_projector.c4z`: the same with the `<proxy>` text
  `projector` (the delta of `awol_probe_projector`), its own names ("AWOL Probe
  Projector Nav Icons") and `awol_probe_navicons_projector` in each `Icon`
  path. It carries the pair and the five files too.
- Files in both new packages:
  - `www/images/devices_sm/awol_projector_16.png` and
    `www/images/devices_lg/awol_projector_32.png` (the committed pair);
  - `www/icons/device/experience_70.png`, `_90`, `_300`, `_512` and `_1024`.
    For the first run these are the group `make_icons.py --navigator` draws
    (`icons-design.md` §7.6, enlarged from the 32 px icon), exactly as
    `awol_probe_icons` carries them: enough to see whether the art shows,
    though the owner will see blocks at the large sizes. Rendered files are a
    second step (below).
- `awol_probe_icons.c4z`, unchanged: the `tv` proxy, the pair and the same
  five files, no element (the files-only case).
- `awol_probe_projector.c4z`, unchanged: the `projector` proxy with no icons.

**What the probe builder needs first.** Today `tools/probes/build.sh` would
refuse both new probes on several rules. That is the probe builder owner's
change and the contract owner's, not this note's:

- **V55** ("of the probes only `awol_probe_icons` declares the pair") is
  amended so that the two navicons probes may declare the pair and the
  element; `awol_probe_tv` and `awol_probe_projector` stay undeclared. The
  builder's refusal "only awol_probe_icons does (V55)" in `check` follows it.
- The refusal of `navigator_display_option` in every probe (`check`;
  `tools/probes/README.md`) is narrowed to allow it in the two navicons probes
  only.
- **One delta:** each display probe is the base with exactly one delta
  (`DELTAS`, the header's rule). The navicons probe is the base plus two
  (the pair and the element), its projector twin the base plus three (the
  proxy text as well). Either `DELTAS` gains a composite named delta for each,
  built from `delta_icons`, the element and `delta_proxy`, and the header's
  rule is restated to allow it, or the rule refuses them.
- Every rule that names `awol_probe_icons` alone is extended to the two new
  probes: `icon_files` (the declared pair, and the five files that must be what
  `make_icons.py --navigator` drew), the staging of `www/`, the package
  verification that allows `www/` only there, and the `PROBE_ICONS=none`
  option.
- `ALL` and `ORDER` gain the two probes, and each gets its folder
  `tools/probes/<name>/` holding its `driver.xml` only. No icon is ever copied
  under `tools/probes/` (`check` refuses it): the files come from `src/` and
  the tools.
- The new `Icon` path check of §3.3, in `tools/probes/build.sh` and in
  `tools/build.sh`: the `controller://driver/<exact package base name>/` prefix
  and `www/<the rest>` in the package.

**Rendered files, the second step.** `tools/icons/render_device.py` renders
only the Composer sizes (16 and 32 px) and, with `--masters`, the 512 px
master. Rendering the five Navigator sizes inside the template's box of §4
needs a renderer change, and taking those files into a probe needs
`icon_files`' rule relaxed for the navicons probes, with the files written
through the renderer's `--out DIR` to a build folder, never under `src/` or
`tools/probes/` until they ship. Until then the probes use the enlarged group.

**Steps** (at most five; one reboot, in step 4, and only on the `tv` path when
the files alone did not show the art):

1. **VM.** Build the four probes and serve them with `python3 -I
   tools/serve_install.py build/probes/awol_probe_navicons.c4z
   build/probes/awol_probe_navicons_projector.c4z
   build/probes/awol_probe_icons.c4z build/probes/awol_probe_projector.c4z`.
   Write the Windows brief with the standing-approval sentence of
   `docs/composer-remote.md` rule 8. No reboot.
2. **Windows session.**
   - Back up the project and note its item count.
   - Add the four probes to a scratch room, Example Probe Room. They are new
     drivers, so they need no reboot; if Composer asks "Restart Director?"
     anyway, that is a finding.
   - In Apply To ▸ Watch ▸ Modify, set the four probes Visible there, and read
     the projector's room's Watch list: is "AWOL LTV-3500 Pro" listed, and is
     it visible?
   - Run File ▸ Refresh Navigators.
   - Screenshot the probes' tree icons. No reboot.
3. **The owner looks**, on a T-series touch screen, on the Control4 app (phone
   or tablet) and on a Halo or Halo Touch. In the scratch room's Watch menu he
   notes the picture beside each probe's name:
   - AWOL Probe Nav Icons (`tv`, the element): the grey projector, or a stock
     picture?
   - AWOL Probe Projector Nav Icons (`projector`, the element): the grey
     projector, or a stock picture?
   - AWOL Probe Icons (`tv`, the files alone): the grey projector, or the
     stock TV?
   - AWOL Probe Projector (no icons): a projector picture or the TV one?

   Then, as controls:
   - in the projector's room: the house device's picture (the stock TV, the
     control);
   - in the Hue sync box's room: the Hue Sync button (its own picture, or a
     generic button).

   He photographs each, and notes each Navigator's model and app version. A
   picture that looks stale is looked at again after closing and reopening
   the app, or holding the Halo's power button to restart it (HALO-QR).

   If the Halo shows a stock picture while the touch screen shows ours, there
   is no documented next step. The one cheap try is a probe with a `Default`
   state holding the same five files (§3.3: Snap One's form for a UI Button,
   with `controller://` paths, never the sample's https addresses); steps 1 to
   3 repeat for it, and still no reboot.
4. **Ship, if step 3 showed the art.**
   - Put the set into `src/<driver>/www/icons/device/` (rendered, if the
     renderer is ready by then), add §3.3's block where the reading calls for
     it, and add the changelog line.
   - On the `tv` driver, if AWOL Probe Icons showed the art: the files alone,
     in an ordinary update, then Refresh Navigators. No reboot.
   - On the `tv` driver, if only AWOL Probe Nav Icons showed it: 1.1, the
     release, the desired-state PR, `deploy.py start` with `--note` naming the
     reboot, the Windows session's update in place, the owner's one reboot from
     System Manager, then Refresh Navigators.
   - On the projector driver of #42, only if AWOL Probe Projector Nav Icons
     showed the art and #42 is going ahead on its own merits: in its first
     build, no reboot (the migration is #42's).
   - The owner looks at the house device in its room on the same three
     surfaces.
   - If step 3 showed the art nowhere, nothing ships and the house is
     untouched; the finding goes to #40.
5. **Clean up.** The Windows session deletes the four probes and the scratch
   room and compares the item count with the backup. Findings go to #40 as
   comments, and the round goes to Discussions with placeholders only.

**What each reading means.**

| Step 3 reading | Consequence |
| --- | --- |
| Our art on AWOL Probe Icons (the files alone) | Files alone are enough on a `tv` device: the `tv` driver ships the files in an ordinary update with no reboot, and that route (rank 4) moves above rank 2. The element may still be wanted for the other surfaces; read the declared probes too |
| Our art on AWOL Probe Nav Icons on the touch screen, the app and the Halo | Ship §3.3 on the `tv` driver (step 4), unless the files alone already did it |
| Our art on AWOL Probe Projector Nav Icons | The projector driver of #42 can carry the set in its first build. A point for the picture on that path, not a reason for #42 by itself |
| Our art on AWOL Probe Nav Icons, a stock picture on its projector twin | Navigator honours the element for `tv` but not for `projector`: the projector path loses the art, a point against #42 for the picture |
| Our art on Navigators, a stock picture on the Halo | No documented next step. Optionally the `Default` state probe (no reboot, no evidence that it helps). Otherwise ship for Navigators and record the Halo as a limit of the remote, a departure with its reason |
| A stock picture on every probe, and the Hue Sync button shows its own picture | Navigators honour the element for UI Buttons but not for `tv` or `projector`. Ship nothing. If AWOL Probe Projector's stock picture is a projector, that is a point for #42 |
| A stock picture everywhere, and the Hue Sync button also generic | This house's Navigators draw no driver icons at all, whatever the proxy (a client version or cache question). Ship nothing; record it with the Navigator versions |
| The probes do not appear in any Watch list | Open question 2: the display is not a Watch tile, so look at its control page and the Devices list instead; that is the only place the picture could show |

## 8. Open questions

Each is a read or test that would settle a point, with who can run it and
whether it needs a controller reboot.

1. **Does this house draw a driver's own Navigator icons at all, and did a
   capability added to an existing device take effect after the reboot?**
   - The test: the owner looks at the Hue sync box's Hue Sync and Sync
     Intensity buttons on a touch screen, the app and a Halo. Their pictures
     are the Hue project's custom art, not a generic button.
   - Who: the owner, on a Navigator and a Halo. No reboot: the Hue reboot of
     2026-12-03 already happened (Hue Discussion 600).
2. **Is a display device a Watch tile at all, and where does the owner see the
   generic TV picture today?**
   - The test: the Windows session reads the Watch list of the projector's
     room through Apply To ▸ Watch ▸ Modify (UI Automation, read only), and
     the owner says on which screen he saw the TV picture: Watch, the device
     page, a Devices list or the Halo's list.
   - Who: the Windows session and the owner. No reboot.
3. **Does Composer have a stock projector picture?**
   - The test: the Windows session lists `*projector*` and `tv*` in Composer's
     install folder, `Images\devices_sm` and `Images\devices_lg` (FUND 19 says
     the stock pictures are installed there).
   - Who: the Windows session, read only. No reboot.
4. **How do Control4's own AV drivers carry their Navigator pictures?**
   - The test: the Windows session finds the cached packages of the house's
     receiver and Apple TV drivers in Composer's local driver folders, lists
     their `www/icons/` folders and searches their `driver.xml` for
     `navigator_display_option`. The packages stay there, unchanged, and
     nothing is quoted.
   - What it settles: whether first-party AV drivers declare the element or
     rely on the file names alone (§3.4; MONOLITH reports the latter for
     receiver drivers, REPORTED). It informs the files-only reading of §7 but
     does not replace it.
   - Who: the Windows session, read only. No reboot.
5. **Does a new driver carrying the element really load it without a
   reboot?** Settled by step 2 of §7: the probe's tile showing our art without a
   reboot, or Composer asking "Restart Director?" on the probe's add. Who: the
   Windows session and the owner. No reboot, by design; if it needs one, the
   reboot moves here and step 4's `tv` path needs none of its own.
6. **Which size does each surface pick?** Not needed for shipping, since all
   five go in. A probe with a different mark at each size would show it, and
   it costs no reboot. Who: the VM builds it, the owner looks. Low value; only
   if a surface draws the art blurred.
7. **Does an art change reach Navigators without a restart of each one?** At
   the first art change after shipping: update in place, Refresh Navigators,
   and the owner looks before and after restarting the app and the Halo
   (BICONS reports sticky caches). Who: the Windows session and the owner. No
   controller reboot.
8. **OS 4.** Whether OS 4 Navigators use `display_icons` or the X4 SVG
   (SDK-OS4) cannot be read on this house (OS 3.4.3). It is parked until an
   OS 4 controller or tester is available, and it does not block anything.
