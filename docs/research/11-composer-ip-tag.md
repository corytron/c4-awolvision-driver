# 11 — The "IP" tag in Composer's driver search

The owner reports that in Composer Pro's driver search (System Design ▸ Items
pane ▸ Search, with Local and Online results) the AWOL driver is not tagged as
an IP driver the way other IP-based drivers are. This note finds what Composer
reads for that tag, ranks the likely causes, and recommends a fix. Research done
2026-12-04 on the VM, read-only: the SDK under `~/c4-tools/reference/`, the
driver headers of this project, the Hue and Modern Forms projects, AWOL's stock
driver (the private copy under `local/`, read for element names and values only),
Snap One's public SDK repositories, Control4's public driver database and
Composer Pro help pages. Nothing was sent to the projector or the controller.

Marks:
- **VERIFIED**: read in an SDK document under `~/c4-tools/reference/` (or, for
  a driver header, in the file itself, path given).
- **HOUSE**: measured on the owner's house, citing the repository document that
  records it.
- **REPORTED**: a web or third-party source, with its URL (Control4's public
  help pages and driver database, Snap One's public GitHub repositories).
- **ASSUMED**: an inference, with its reason.

Path prefixes: `XML` is `~/c4-tools/reference/docs-driverworks-xml/source/includes/`,
`API` is `~/c4-tools/reference/docs-driverworks-api/source/includes/`, `FUND` is
`~/c4-tools/reference/docs-driverworks-fundamentals/source/includes/`.

## Summary of findings

- **The tag is the control-method word on each result row.** A row in
  Composer's Search tab has four lines: the driver's name; its manufacturer and
  model; its category; and at the bottom right a control-method word ("Serial"
  in Control4's own screenshot) beside the location pill ("Local" or "Online",
  with a check mark when the driver is certified) **[REPORTED: the screenshot of
  Control4's "Using the Search tab" help page, the same picture on page 48 of the
  Composer Pro 3.3 User Guide]**. Composer Pro 3.2.3 also added a **Control
  Method** filter under the search's Advanced button **[REPORTED: Composer Pro
  "What's new"]**. The "IP" the owner sees on other drivers is that word.
- **Composer most likely takes the word from the driver's `<controlmethod>`
  element.** What the SDK states is narrower: Snap One's Agents page says its
  agent list, which works like the Drivers Search tab, can sort results on the
  control method an agent defines, and its screenshot shows a "Control Method:
  All Methods" filter **[VERIFIED: FUND `22_driver_agents/_1-DRIVERWORKSAGENTS.md`,
  image `source/images/22_1-01.png`]**. The page never names the `<controlmethod>`
  element and says nothing about a word printed on a Search-tab row; the agent
  rows in its screenshot carry no control-method word at all. That the row word
  comes from `<controlmethod>` is therefore **[ASSUMED, strong]**: the online
  database stores that element as its `controlMethod` field **[REPORTED:
  Control4's driver database]**, and no document says the word comes from
  anything else. IPT6 settles it.
- **The value we declare, `IP` in capitals, is spelled differently from every
  IP driver in Control4's online database.** All 14,472 online records with an
  IP control method store exactly `ip`, in lower case, and every other value
  there is lower case too (`ir`, `serial`, `zigbee`, `relay` and so on)
  **[REPORTED: database read 2026-12-04]**. The SDK is inconsistent on case: its
  code examples with a value are lower case (`ip`, `serial`), while the
  `<controlmethod>` page's own prose names the values IP and Serial in capitals
  **[VERIFIED: XML `15_common_xml/_29-controlmethod.md`;
  API `22_miscellaneous/_8-GetDeviceData.md`; FUND
  `19_driver_icon_management/_1-DRIVERICONMANAGEMENT.md`]**. AWOL's stock driver
  declares `ip` **[VERIFIED: the private copy's `driver.xml`; R02]**. Read
  against today's records, Control4's screenshot shows a stored `serial` as
  "Serial" and no word on the row whose database value is `relay`, which suggests
  Composer maps the stored value to a display word rather than printing it raw
  **[ASSUMED, as in §1: the screenshot is older than today's records, and its
  rows are matched to records by name]**. A mapping keyed on lower-case values
  would show nothing for `IP` **[ASSUMED]**.
- **The search-type element is the other plausible cause.** Every compared
  driver expected to be tagged declares a search type and ours declares none
  (nor do the probes, Hue, Modern Forms and Snap One's training sample, whose tag
  state is unknown): AWOL's stock driver and
  the six certified Pulse-Eight ProAudio drivers carry the undocumented singular
  `<search_type>` directly under `<devicedata>`, the other 15 Pulse-Eight drivers
  the documented plural `<search_types>`, and every Pulse-Eight record in
  Control4's database stores a `searchType` (§3). The SDK documents it only as
  text the search matches, and 803 IP records in the database (242 certified)
  have no `searchType`, but whether Composer shows "IP" on those rows was never
  observed (§4, IPT5). The rest of the header is not a plausible cause: SDDP has
  no `driver.xml` element and needs the device's licensed SDK; `<identify_text>`
  is an identification hint; our driver even has the type-4 TCP connection a
  connection-based rule would need. Details in §5.
- **The Hue and Modern Forms drivers declare `IP` in capitals too**, and so do
  Snap One's own training sample and every probe of this project **[VERIFIED:
  the files; REPORTED: Snap One's repository]**; none of them has a search type
  either. If the case or the missing search type is the cause, those seven
  drivers are untagged as well; the owner did not say.
- **Not proven yet.** Composer's own code was not read and no document states
  how the word is chosen. The reads of §7 settle it in one Windows session
  sitting, with no device created and no reboot.

## Recommendation

1. **Change `<controlmethod>IP</controlmethod>` to `<controlmethod>ip</controlmethod>`**
   in `src/awol_projector/driver.xml`, once read IPT6 of §7 (throwaway drivers
   that separate the case from the search-type element) shows which one carries
   the tag. If the coordinator wants to save the sitting, the case change can go
   first: lower case is what every IP driver in Control4's database stores, what
   the SDK's code examples show (its prose writes the values in capitals) and
   what the stock driver declares, and it costs nothing (§6). It may not be
   enough on its own, since our driver also lacks the search type every
   compared driver expected to be tagged has (§5 candidate 2). If IPT6 shows the search type carries
   the tag, add it in the form that was tagged (§7 outcomes). Either way the
   Windows session reads the row afterwards (IPT8).
2. **It is a plain header change, not a `<capabilities>` change, so no
   controller reboot is expected [ASSUMED].** `<controlmethod>` is a direct child
   of `<devicedata>`, outside `<capabilities>` **[VERIFIED: XML
   `15_common_xml/_29-controlmethod.md`; `7_xml_data_hierarchy/_0-header.md`]**.
   Support for the expectation: every build already changes the header elements
   `<version>` and `<modified>` (`tools/build.sh` stamps them) and none has asked
   for a restart, and the owner's records tie the "Restart Director?" prompt to
   `<capabilities>` changes while Lua-only and connection-only builds take
   effect at once **[HOUSE: `docs/edge-cases-control4.md` F5, from the Hue
   project's `composer-remote.md` rules 9 and 10]**. Those records say nothing
   about any other header element, and no project has yet changed
   `<controlmethod>`, `<name>` or `<model>` on an installed device, so IPT8 is
   the check.
3. **Update in place stays safe.** Keep the file name `awol_projector.c4z`,
   `<name>`, `<model>`, `<manufacturer>` and `<creator>` exactly as they are;
   change only the text of `<controlmethod>` (and add the search-type element
   only if IPT6 calls for it). Composer matches an update by the
   file name **[ASSUMED: `docs/edge-cases-control4.md` §11 item 1]**, and no
   document ties update matching to the control method. A changed `<name>` or
   `<model>` is not needed and is not recommended.
4. **If the driver moves to the `projector` proxy as a new driver file** (FUND
   `14_updating_released_drivers/_2-DRIVERUPDATECONSIDERATIONS.md`: a changed
   proxy type needs a new driver), declare `ip` in its first build.
5. **Tell the owner the Hue and Modern Forms drivers carry the same spelling,
   and no search type either.**
   This project never changes them; the finding goes to the owner for those
   projects' own sessions.
6. **Add a search-type element only if IPT6 shows it carries the tag, and never
   `<keywords>`, `<identify_text>` or anything SDDP-like for it.** None of them
   is documented to produce the word (§5); the search type stays in play because
   every comparison driver has one and ours has none (§3), while `<keywords>`
   with an agent value would hide the driver from a standard search
   **[VERIFIED: XML `15_common_xml/_29.5-keywords.md`]**.

## 1. What the tag is

Control4's help page for the Search tab, and the Composer Pro 3.3 User Guide
(pages 47 to 49 and 138 to 140), describe the tab's controls: the search text, the
**Local** (the default), **Online** and **Certified Only** check boxes, the
Device Types and Manufacturers filters, Sort by, and results listing each
driver's manufacturer, model and location, with a certification icon to the
right of a certified driver **[REPORTED: help page and guide]**. The same
screenshot appears in both. It shows, for each row:

| Line | Left | Right |
| --- | --- | --- |
| 1 | the driver's name | |
| 2 | the manufacturer | the model |
| 3 | the category ("Blinds" in that search) | the control-method word ("Serial" on three of six rows), then the location pill ("Online"; one pill carries a check mark) |

**[REPORTED: `using_the_search_tab_265x392.png` of the help page; image on page
48 of the 3.3 guide]**. The check mark sits on the one Control4-made driver of
the six, which fits it being the certification icon the text describes
**[ASSUMED]**.

Composer Pro 3.2.3 rebuilt the driver search: optional filters hidden under an
**Advanced** button, which shows Category, Type, Manufacturer and **Control
Method** **[REPORTED: Composer Pro "What's new in this release"]**. The house's
Composer is a 3.4-era build (OS 3.4.3 project), so it has that filter
**[ASSUMED: the exact Composer build is read in IPT1]**.

What the word is for the six rows, compared with what Control4's database stores
for the same drivers today **[REPORTED: database read 2026-12-04]**:

| Row in the screenshot | Word shown | `controlMethod` stored today |
| --- | --- | --- |
| Somfy Systems ILT Group Default 232 | Serial | `serial` |
| Somfy RTS (Channel 11), (Channel 4) | Serial | `serial` |
| Lutron RadioRA 2 Shade | none | no record by exactly that name; the nearest, a Control4-made RadioRA 2 roller shade driver, has no control method |
| Two-wire Shade | none | `relay` |
| Lutron HomeWorks QS Shade | none | no record under that name today |

Two things follow, both **[ASSUMED]**, since the screenshot is older than
today's records and its rows are matched to them by name: Composer turns the stored value into a display word (`serial`
becomes "Serial"), and a value it does not map (`relay`) shows no word. A fixed
table of display words keyed on stored values fits both. Whether that table
compares case is exactly what §7 tests.

## 2. The header elements, one by one

What the SDK says about every `<devicedata>` header element that could bear on
the search, with our value and the stock driver's.

| Element | What the SDK says | Ours | AWOL's stock driver | Bearing on the tag |
| --- | --- | --- | --- | --- |
| `<controlmethod>` | Child of `<devicedata>`; says how the device is controlled, the prose naming IP and Serial (in capitals) as examples; the one code example is `ip` **[VERIFIED: XML `15_common_xml/_29-controlmethod.md`]**. Control4's own pool-controller example declares `ip` **[VERIFIED: API `22_miscellaneous/_8-GetDeviceData.md`]**; the icon page's receiver example `serial` **[VERIFIED: FUND `19_driver_icon_management/_1-DRIVERICONMANAGEMENT.md`]**. No list of accepted values, nothing on case **[VERIFIED: absence, grep of all three references]**. | `IP` | `ip` | **The likely source of the word** **[ASSUMED, strong: FUND 22/_1 only says agents sort and filter on a control method they define; §1, summary]**. |
| `<control>` | The framework, `av_gen` or `lua_gen` **[VERIFIED: XML `15_common_xml/_28-control.md`]** | `lua_gen` | `lua_gen` | none: certified IP drivers use both |
| `<driver>` | Marks a DriverWorks driver, value `DriverWorks` **[VERIFIED: XML `15_common_xml/_30-driver.md`]** | `DriverWorks` | `DriverWorks` | none |
| `<composer_categories>` | `<category>` children, example `Audio/Video` **[VERIFIED: XML `15_common_xml/_100-composercatagories.md`]** | `Audio/Video` | `Audio/Video` | the row's category line, not the word **[ASSUMED]** |
| `<search_types>` / `<type>` | Searchable text used to locate the driver; example `control4:tv:<model>` **[VERIFIED: XML `15_common_xml/_21_searchtypes.md`, `_22_type.md`]** | none | `<search_type>c4:av_gen</search_type>`, singular and directly under `<devicedata>`, an older form the reference does not document (the six certified Pulse-Eight ProAudio drivers use it too, §3) | documented as text matching only; still open, since every compared driver expected to be tagged has one form and ours has neither (§5 candidate 2, IPT6) |
| `<keywords>` | Decides whether the online database returns the driver in a standard search; `Lua_Agent` makes it an agent and hides it **[VERIFIED: XML `15_common_xml/_29.5-keywords.md`]** | none | none | none; never add it |
| `<identify_text>`, `<identify_image>` | In `<config>`: the text and picture that tell an installer how to identify the device **[VERIFIED: FUND `6_Understanding .c4z Drivers/_2-IDENTIFYINGC4ZDRIVER.md`]** | none | none | none documented |
| SDDP | No `driver.xml` element exists in the XML reference or its data hierarchy **[VERIFIED: grep of the three references; XML `7_xml_data_hierarchy/_0-header.md`]**. SDDP is implemented by the device and needs Snap One's signed SDK licence **[REPORTED: `sddp/README.md` of github.com/snap-one/docs-driverworks]**; Composer marks SDDP devices with an "SDDP" highlight on the Discovered and Network lists, not on Search rows **[REPORTED: Composer Pro 3.3 User Guide, "Auto Discovery (SDDP)"]** | n/a | n/a | not the Search tag |
| `<replaces>` | A replaced driver is marked "Obsolete" in driver searches **[VERIFIED: XML `15_common_xml/_33.5-replaces.md`]** | none | none | shows the search has per-row status from the XML; not used (`CLAUDE.md` scope) |
| `<agent>` | Turns a driver into an agent, listed on the Agents screen **[VERIFIED: FUND `22_driver_agents/_1-DRIVERWORKSAGENTS.md`]** | none | none | never add it |
| connections | The network connection is type 4, class `TCP` **[VERIFIED: XML `15_common_xml/_39-type.md`; API `32_serial_network_device/_29-SampleTCPConnection.md`]** | 6001, type 4, `TCP`, not hidden | 6001, type 4, `TCP`, hidden | if the word came from connections ours would be tagged; it is not, so it does not **[ASSUMED]** |

The data hierarchy page lists `<controlmethod>` among the first-level header
elements and has no `<search_types>`, `<keywords>` or SDDP entry **[VERIFIED: XML
`7_xml_data_hierarchy/_0-header.md`]**. `C4:GetDeviceData(id, "controlmethod")`
returns the element's text, so Director keeps the header as written **[VERIFIED:
API `22_miscellaneous/_8-GetDeviceData.md`]**; the driver's Lua never reads it
**[VERIFIED: grep of `src/`]**.

## 3. The headers compared

| Driver | `<controlmethod>` | `<search_types>` or `<search_type>` | identify / SDDP | Type-4 connection | Source |
| --- | --- | --- | --- | --- | --- |
| `awol_projector` (this driver) | `IP` | none | none | 6001 `TCP` | `src/awol_projector/driver.xml` **[VERIFIED]** |
| the seven probes `awol_probe_*` | `IP` | none | none | varies | `tools/probes/*/driver.xml` **[VERIFIED]** |
| Hue: bridge, light, scene, motion, sync box | `IP` (all five) | none | none | none | `~/projects/c4-hue-driver/src/*/driver.xml` **[VERIFIED]** |
| Modern Forms: fan, Breeze fan | `IP` (both) | none | none | none | `~/projects/c4-modernforms-driver/src/*/driver.xml` **[VERIFIED]** |
| AWOL's stock driver | `ip` | `<search_type>` `c4:av_gen` | none | 6001 `TCP`, hidden | private copy under `local/downloads/`; R02 **[VERIFIED]** |
| Pulse-Eight's 21 public Control4 drivers | `ip` (all 21) | all 21: the plural `<search_types>` in 15; the singular `<search_type>pulse-eight:ProAudioNN</search_type>` directly under `<devicedata>` in the 6 ProAudio drivers (8, 16, 32, 48, 64, 1632), the stock driver's form | an `<identify_text>` in 6 | yes in the 6 certified ones (the others not read) | https://github.com/Pulse-Eight/drivers `Control4/*/driver.xml` **[REPORTED]** |
| the same, as Control4's database stores them | `ip` (12 records; 6 certified, the ProAudio drivers; 6 uncertified: neo:X+ twice, neo:XMR, neo:XSR, CEC Sink, CEC Source) | a `searchType` in all 12 (for example `pulse-eight:ProAudio1632`) | — | — | database, `q=manufacturer:Pulse*` **[REPORTED]** |
| Snap One's training sample light driver (two copies) | `IP` | none | none | — | github.com/snap-one/docs-driverworks `driver_development_training/`, github.com/snap-one/c4next-driver-development **[REPORTED]** |
| Snap One's other SDK samples read (`generic_tcp`, `ssdp_example`, `uibutton_remote_icons`, `um_driver`) | none declared | none | none | — | github.com/snap-one/docs-driverworks at 78d0c5b **[REPORTED]** |
| 100 public `driver.xml` files on GitHub (code search for `controlmethod` in files named `driver.xml`, first 100 hits, 2026-12-04) | 58 `ip`, 15 `IP`, 24 `other`, 1 `ir`, 2 empty | 13 of 100 | — | — | GitHub code search **[REPORTED]**; the 15 capitals are the two Snap One samples and two individual developers' bridge suites |
| `~/c4-tools/drivers-common-public/` | no `driver.xml` in the library | — | — | — | **[VERIFIED]** |

What the comparison shows: capitals are a minority spelling in public drivers
(15 in 100), used by Snap One's training sample, which is the likely origin of
the spelling in the owner's projects **[ASSUMED]**; none of the capitalised
drivers is in Control4's database, so nothing shows whether the database would
keep the capitals **[REPORTED: database searches by their `<name>` texts find
only other drivers]**. Every driver in the comparison that is expected to be
tagged (the stock driver, all 21 Pulse-Eight drivers) declares a search type in
one form or the other, and every Pulse-Eight database record stores one; ours,
the probes, Hue and Modern Forms declare none **[VERIFIED: the files; REPORTED:
Pulse-Eight's repository and the database]**. "Tagged" itself was never observed
for any of them: the database storing `ip` is not Composer showing the word. So
the comparison cannot separate the case of `<controlmethod>` from the missing
search type; IPT6 does.

## 4. Control4's online driver database

Composer's Online results most likely come from Control4's public driver
database, a search index at `https://drivers.control4.com/solr/drivers/browse`
(the address R02 queried, A10) **[ASSUMED: the index's fields match what the
Search tab shows; Composer's own endpoint was not read, and R02 records only its
own queries]**. Each record carries fields read from the driver's XML, among them
`controlMethod`, `control`, `driver`, `composerCategory`, `searchType`,
`primaryProxy`, `connections`, `certified`, `certifiedDate`, `certifiedLevel`,
`isAgent`, `autoUpdate` and `minimumOSVersion` **[REPORTED: records read
2026-12-04, for example `q=filename:hisense_tv_PX3NU.c4z`, a certified IP `tv`
driver storing `controlMethod` `ip`]**.

The `controlMethod` values over all 24,728 records **[REPORTED:
`q=*:*&rows=0&facet=true&facet.field=controlMethod`, 2026-12-04]**:

| Value | Records |
| --- | --- |
| `ip` | 14,472 |
| `ir` | 6,659 |
| `serial` | 2,541 |
| `other` | 246 |
| `relay` | 161 |
| `zigbee` | 81 |
| `zwave` | 32 |
| `ip, serial`, `knx`, `rs232`, `virtual` | 1 each |
| none | about 532 (the remainder) |

The stored text was also read record by record for all 14,472 IP records: every
one is exactly `ip` **[REPORTED]**. The index's query on that field ignores case
(`controlMethod:IP` finds the same 14,472), so the lower case of the stored text
is not an artefact of the facet **[REPORTED]**.

Whether the database lower-cases what a submitter wrote, or every submitter wrote
lower case, cannot be told from outside: no capitalised public driver is in the
database. The odd values (`rs232`, `knx`, `virtual`) being lower case hints at
normalisation **[ASSUMED]**. Either way, every driver Composer receives from the
online path says `ip`, so Composer's display table has only ever had to handle
`ip` from that path **[ASSUMED]**.

The database has no record of a search type for 803 of the IP records, 242 of
them certified (`q=controlMethod:ip AND -searchType:[* TO *]`; for example
`Intesis_HVAC_AC.c4z`, a certified IP thermostat driver) **[REPORTED: database
read 2026-12-04]**. Whether Composer shows "IP" on those rows is unobserved;
IPT5 reads one.

Our driver is not in the database, and this project cannot put it there by
itself. Control4 hosts drivers in the database, certified or not: the SDK names
its certification program as a way for a third-party developer to get posted,
and says in the same page that a hosted driver may be certified or not
**[VERIFIED: FUND `14_updating_released_drivers/_1-UPDATINGRELEASEDDRIVERS.md`]**,
and the database holds 10,133 uncertified records against 14,595 certified
(six of the twelve Pulse-Eight records are uncertified) **[REPORTED:
`facet.field=certified` and `q=manufacturer:Pulse*`, 2026-12-04]**. So certification requiring SDDP in the
device for an IP-controlled driver **[REPORTED: "Connects with Control4
Certification Overview" PDF, github.com/snap-one/docs-driverworks
`driver_certification/`; R05 §7]** does not by itself keep a driver out of the
database. Getting hosted is Control4's decision, not a change this project can
make, so until then our driver appears only as a Local row, and the database's
metadata is not a fix within the project's reach.

## 5. Candidate causes, ranked

1. **The capital letters of `IP`** (most likely). For: the word most likely
   comes from `<controlmethod>` (§1, **[ASSUMED, strong]**); Composer seems to
   map stored values to display words and show none for a value it does not map
   (§1, **[ASSUMED]**); every IP record Composer handles online is `ip` (§4); the
   SDK's code examples are lower case (§2); the stock driver says `ip`. Against:
   no document or code read says the comparison is case-sensitive; the
   `<controlmethod>` page's prose names the values IP and Serial in capitals, and
   only its code example is lower case, so the SDK itself is inconsistent on
   case (§2); and Snap One's own training sample uses `IP` (a training sample is
   never put through the database, so it proves nothing about Composer).
   Settled by IPT3 and IPT6.
2. **No search type.** For: every compared driver expected to be tagged
   declares one and ours declares neither `<search_types>` nor `<search_type>`
   (the probes, Hue, Modern Forms and the training sample, whose tag state is
   unknown, declare none either); the stock driver and the six
   certified Pulse-Eight ProAudio drivers carry the singular form directly under
   `<devicedata>`, the other 15 Pulse-Eight drivers the plural, and all 12
   Pulse-Eight database records store a `searchType` (§3). Against: the SDK
   documents it only as searchable text (XML `_21_searchtypes.md`,
   `_22_type.md`), and 803 IP records in the database (242 certified) store no
   `searchType`, though whether Composer tags those rows is unobserved (§4,
   IPT5). The comparison drivers expected to be tagged differ from ours in both
   this and the case, so only IPT6 separates the two. Tested in IPT6's first
   pass, in the stock driver's singular form and in the documented plural.
3. **Composer shows the word only for drivers its database describes, never
   from a local file's XML.** For: the Online path has a ready `controlMethod`
   field. Against: FUND 22/_1 says local agents can be sorted on the control
   method an agent defines. If true, no header change can tag the driver, and
   the stock driver's Local row would be untagged too. Settled by IPT3 (the
   stock row) and IPT6.
4. **Composer's local index keeps what it read when `awol_projector.c4z` was
   first added** and does not re-read the header on an update. Not a cause of
   the missing word, but it could hide the fix: the corrected build would stay
   untagged until the index is rebuilt **[ASSUMED: undocumented]**. Checked by
   IPT7 and IPT8.
5. **SDDP or identification elements.** Against: there is no SDDP element in
   `driver.xml`; SDDP's mark is on the Discovered and Network lists; identify
   text is an installer hint. Very unlikely.
6. **Something derived from the connections or the proxy.** Against: our driver
   has the type-4 `TCP` connection and is untagged, while drivers with no
   network connection at all (Hue, Modern Forms) are an open read. Very
   unlikely.

## 6. The fix and what it costs

The change is one word in one element, plus a search-type element only if IPT6
shows it carries the tag (§7 outcomes):

```xml
<controlmethod>ip</controlmethod>
```

- **Not a `<capabilities>` change.** No "Restart Director?" and no System
  Manager reboot is expected (§ Recommendation, item 2). If Composer asks anyway,
  that is a finding (IPT8).
- **Identity.** The file name and `<name>`, `<model>`, `<manufacturer>`,
  `<creator>` stay as they are, so the update in place is the same kind of update
  as every release so far. Nothing in the SDK uses `<controlmethod>` for update
  matching or for Director's connections **[VERIFIED: absence in XML
  `15_common_xml/_29-controlmethod.md` and FUND `14_updating_released_drivers/`]**.
  Whether Composer's update matches the file name alone is still **[ASSUMED]**
  (`docs/edge-cases-control4.md` §11 item 1), but this change does not touch
  anything it could match on.
- **Freeze rules.** The v1 contract marks `<controlmethod>` "final" with the
  other header rows (`docs/v1-design.md` §3.1, A47). That freeze is a design
  choice, not a documented Director constraint; changing the value is an
  amendment the coordinator records there.
- **Files the coordinator would change** (none by this note):
  `src/awol_projector/driver.xml` (the element; its neighbouring comment may
  cite this note; and, only if IPT6 shows it carries the tag, a search-type
  element in the form that was tagged); `tests/fixtures/ledger.lua` (`controlmethod = "ip"`);
  `tests/spec/awol_projector_driver_spec.lua` (the assertion that reads
  `controlmethod`); `docs/v1-design.md` §3.1 and the A47 row;
  `docs/c4-av-guidelines.md` A47 (which also says the stock driver uses `av_gen`;
  the stock file says `lua_gen`, as R02 records); a `CHANGELOG.md` line under
  Unreleased; optionally the probes' `driver.xml`. `tests/spec/drivers_spec.lua`
  only checks the element is not empty and needs no change.
- **Who else is affected.** Composer Pro, not Director, is the only reader of
  the word found in the docs; Navigators and touch screens never show a control
  method **[ASSUMED: no Navigator document mentions it]**.

## 7. Observed in Composer

*Placeholder: the Windows Composer session's reads go here. Each read is
read-only unless it says otherwise; IPT6 adds four driver files to Composer's
local driver database and creates no device. The owner's standing approval
covers every step; no step needs a controller reboot.*

| Read | What to do and record | Result |
| --- | --- | --- |
| IPT1 | Composer Pro's exact version (Help ▸ About) and the project's controller OS. | *pending* |
| IPT2 | System Design ▸ Items ▸ Search. Open **Advanced**; record every item of the **Control Method** drop-down, exactly as written, in order. | *pending* |
| IPT3 | Local checked, Online and Certified Only unchecked, every filter at "All". Search `AWOL`, then `Hue`, then `Modern Forms`. For every row record the four lines exactly (name; manufacturer, model; category; control-method word or none; pill text; check mark or none). Expected: this driver, AWOL's stock driver if it is still in the local database, the probes, the five Hue drivers, the two Modern Forms drivers, and Control4's own Hue drivers if present. | *pending* |
| IPT4 | The same three searches with **Control Method** set to `IP` (or however IPT2 spells it). Which of IPT3's rows remain. | *pending* |
| IPT5 | For every row of IPT3, the `<controlmethod>` text of that driver file exactly as written (copy from the `driver.xml` inside the file in `Documents\Control4\Drivers`, read-only), and whether it has `<search_types>` or `<search_type>`, `<composer_categories>` and `<identify_text>`. Add two rows that do show "IP" from the online database (any manufacturer) for comparison, with their `<controlmethod>` text if the file is in the local store. Add, with Online checked, the row of one certified IP record that stores no `searchType` (search `Intesis HVAC AC`, file `Intesis_HVAC_AC.c4z`, §4) and record whether it shows "IP". | *pending* |
| IPT6 | **The decisive test.** The VM builds four throwaway drivers, identical except `<controlmethod>`, the search-type element, `<name>` and the file name: `awol_probe_cm_lower.c4z` (`<controlmethod>ip</controlmethod>`, no search type, name "AWOL Probe CM lower"); `awol_probe_cm_upper.c4z` (`IP`, no search type, "AWOL Probe CM upper"); `awol_probe_cm_search.c4z` (`ip` and `<search_type>c4:av_gen</search_type>` directly under `<devicedata>`, the stock driver's form, "AWOL Probe CM search"); `awol_probe_cm_searches.c4z` (`ip` and `<search_types><type>c4:av_gen</type></search_types>`, the documented form, "AWOL Probe CM searches"). Served with `tools/serve_install.py`. Add all four through Driver ▸ "Add or Update Driver or Agent…" (this adds them to the local database only; do not add them to any room). Search `AWOL Probe CM`; record every row as in IPT3, then with Control Method `IP`. | *pending* |
| IPT7 | Read-only: where Composer keeps its local driver index. Find files under `Documents\Control4`, `%LOCALAPPDATA%`, `%APPDATA%` and `%PROGRAMDATA%\Control4` whose last write time matches IPT6's add, and report each file's path, size and type, and whether it holds the control method of the IPT6 drivers. Change nothing. | *pending* |
| IPT8 | After the corrected build is installed by the normal update in place: the device's `Driver Version`, whether Composer asked "Restart Director?", and the row of IPT3 for this driver (before and after restarting Composer, if the first read is still untagged). | *pending* |

How the results decide:

| Outcome | Meaning | Action |
| --- | --- | --- |
| IPT6: lower tagged, upper untagged | the case is the cause | ship `ip` (§6) |
| IPT6: lower and upper both tagged | case does not matter, and neither does the search type; then IPT3's untagged row has another cause (a stale index, IPT7) | update in place and read IPT8; if still untagged, look at IPT7's index entry |
| IPT6: lower and upper untagged, one or both search packages tagged | a search type is needed | ship `ip` with the search-type element in the form that was tagged (the documented plural if both were), with the stock driver's `c4:av_gen` (a header change, no reboot expected) |
| IPT6: none tagged, stock row (IPT3) tagged | something else in the stock header; compare IPT5 element by element | another set of probes for the next difference |
| nothing local is ever tagged (IPT3, IPT6) | the word comes only from the online database | no local fix; only a driver Control4 hosts in its database gets the word, and hosting is Control4's to decide, not the project's (parked); record the limitation in the manual |

## Open questions

1. **Does Composer compare `<controlmethod>` case-sensitively, and does it need
   a search-type element (singular or plural) to show the word?** Settled by
   IPT6 (four throwaway drivers in the local database). Who: the VM builds and
   serves the packages; the Windows Composer session adds them and reads the
   rows. No device is created; no controller reboot.
2. **Are the Hue and Modern Forms drivers tagged today?** Settled by IPT3 and
   IPT5. Who: the Windows Composer session, read-only. No reboot.
3. **What words can the Control Method filter take?** Settled by IPT2. Who: the
   Windows Composer session, read-only. No reboot.
4. **Does an update in place refresh Composer's local index of the driver?**
   Settled by IPT8 (and IPT7 for where the index lives). Who: the Windows
   Composer session, during the next install. No reboot expected; if Composer
   asks for one, that is a finding.
5. **Does the database lower-case a capitalised `<controlmethod>` on
   submission?** Only Control4 can answer; it does not affect the fix, since
   hosting in the database is Control4's to decide and not a change this project
   can make (§4). Parked.
6. **Does a Navigator, touch screen or Halo remote show the control method
   anywhere?** No document says so. Who: the owner, a glance at the device's
   tile or details on a Navigator; no reboot. Expected answer: no.

## Sources

- Snap One DriverWorks references under `~/c4-tools/reference/` (paths in the
  text): XML `15_common_xml/` (`_21_searchtypes.md`, `_22_type.md`,
  `_28-control.md`, `_29-controlmethod.md`, `_29.5-keywords.md`, `_30-driver.md`,
  `_33.5-replaces.md`, `_39-type.md`,
  `_100-composercatagories.md`), XML `7_xml_data_hierarchy/_0-header.md`, API
  `22_miscellaneous/_8-GetDeviceData.md`,
  `32_serial_network_device/_29-SampleTCPConnection.md`, FUND
  `6_Understanding .c4z Drivers/_2-IDENTIFYINGC4ZDRIVER.md`,
  `14_updating_released_drivers/_1-UPDATINGRELEASEDDRIVERS.md`, `_2-DRIVERUPDATECONSIDERATIONS.md`,
  `19_driver_icon_management/_1-DRIVERICONMANAGEMENT.md`,
  `22_driver_agents/_1-DRIVERWORKSAGENTS.md` and `source/images/22_1-01.png`.
- Control4, "Using the Search tab" (Composer Pro help), with its screenshot:
  https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/composerpro_userguide/using_the_search_tab.htm
- Control4, Composer Pro "What's new in this release" (3.2.3 Driver Search):
  https://docs.control4.com/help/c4/software/cpro/dealer-composer-help/content/alltopics/what_s_new_in_this_release.htm
- Control4, Composer Pro 3.3 User Guide (Search tab pp. 47 to 49 and 138 to 140;
  Auto Discovery (SDDP)): https://control4.com/docs/product/composer-pro/dealer-user-guide/english/latest
- Control4's public driver database, read 2026-12-04:
  https://drivers.control4.com/solr/drivers/browse (queries given in §1 and §4).
- Snap One SDK repository at 78d0c5b: https://github.com/snap-one/docs-driverworks
  (`sddp/README.md`, `sddp/SDDP Overview.pptx`, `driver_certification/` and its
  overview PDF, `sample_drivers/`, `universal_minidrivers/`,
  `driver_development_training/`); https://github.com/snap-one/c4next-driver-development.
- Pulse-Eight's public Control4 drivers: https://github.com/Pulse-Eight/drivers (`Control4/`).
- A Cabasse support article lists "Control Method: IP" among the details of its
  driver in the Search tab: https://cabasse.happyfox.com/kb/article/130-control4-compatibility
  (REPORTED, supporting §1).
- This project: [`02-existing-drivers-teardown.md`](02-existing-drivers-teardown.md)
  (R02: the stock driver's header, A10), [`05-control4-side.md`](05-control4-side.md)
  (R05 §7, §8), [`../v1-design.md`](../v1-design.md) (§3.1, A47),
  [`../edge-cases-control4.md`](../edge-cases-control4.md) (F5, §11),
  [`../c4-av-guidelines.md`](../c4-av-guidelines.md) (A47),
  [`../../tools/probes/README.md`](../../tools/probes/README.md).
