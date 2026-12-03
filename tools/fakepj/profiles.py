"""The fake projector's profiles and 4660 table: loading, resolving and validating
tests/fixtures/fake_projector.json (docs/fake-projector-design.md §1.7, §1.8, §3.2, §3.4, as amended by the
firmware re-read docs/research/08-firmware-reread.md, which wins where the two differ).

The fixture holds named profiles and one 4660 table. A root profile (`ltv3500pro`) is complete: the sections
identity, settings, factory, start, timing, switches and k01_queries, every key of each, and optionally
`sources`. Any other profile is {"base": NAME, "set": {DOTTED PATH: VALUE}}: its base chain resolves first,
then its `set` applies. A run adds its own `set` on top (`--set`, `set=`, Projector's overrides).

Dotted paths: in a path that starts with "switches.", the rest is one key, because the switches are flat
("switches.wol.from_off" sets the key "wol.from_off"); every other section nests ("identity.inf2",
"k01_queries.power.frame", "timing.cold.network_s").

`sources` marks the values a research round or a hardware check settled: {DOTTED PATH: "R1" | "R2" | "R3" |
"H<n>" | "C<n>" | "G<n>"}, each path one that exists in the profile. A `set` that changes a marked path drops
its mark (the value no longer comes from that source). The 4660 queries carry their own "source" (§3.4) and so
may a 4660 table row.

The switches added on 2026-12-03 (v1-design.md §11.1; input.boot_stale_source, udp.lkup_on_address_change,
udp.srch_filtered, mute.shared, avmt10.unmutes, volume.reachable_while_muted, k01.ack_volume, and from the hardware
session power_off.dialog, power_off.ok_keys, notify.powr_at_resume) are listed in ADDED_SWITCHES with their
defaults: a root profile that lacks one of them takes the default, so a fixture written before them still
loads. udp.srch_delay_ms is one number of milliseconds or a range [low, high] (an `other_brand` projector
answers a search after a seeded random delay inside it; `srch_delay_range` reads it).

The timing section (docs/fake-projector-design.md §1.8): `resume` and `cold` hold network_s, notify_s, listen_s,
accept_s, k01_after_s (4660's start-up that much after PJLink's) and picture_s; `to_standby` holds dialog_s (the
power-off dialog's countdown), ports_close_s and done_s (from its end), ok_ports_close_s and ok_done_s (from an
OK that ends it); `to_off` holds ports_close_s and done_s. Every key is required.

Refused (ProfileError, a ValueError): an unknown key, a value of the wrong type, a switch value outside its
list, an unknown base, a cycle of bases, a fixture that is not version 1, and a non-null 4660 query frame in
the fixture file without its "source" ("R1" or "H1", §3.4). A run's own `set` may carry a stand-in query frame
(a test of the driver's query path, named as such).

API
  FIXTURE_JSON                              tests/fixtures/fake_projector.json
  load_fixture(path=None) -> dict           decoded and validated (every profile resolves); a fresh copy
  profile_names(fixture=None) -> [str]      the named profiles, in file order
  resolve(name="ltv3500pro", set=None, fixture=None) -> dict
      the resolved profile: {"name", "identity", "settings", "factory", "start", "timing", "switches",
      "k01_queries", "sources", "k01_table"}, validated; what Projector takes
  apply_set(profile, set) -> dict           a copy with the dotted paths of `set` applied, validated
  validate_profile(profile)                 raises ProfileError; name, sources and k01_table are optional
  validate_table(rows)                      the 4660 table (§3.2, 08 R1.2)
  check_value(value, spec, where)           one value against one type spec of this module
  flatten(profile) -> {path: value}         every leaf of the sections as a dotted path ("switches.<key>")
  parse_mac(text) -> 6 bytes;  format_mac(text_or_bytes, case="lower") -> "00:00:5e:00:53:01"
  srch_delay_range(value) -> (low_ms, high_ms)   udp.srch_delay_ms as a range (a number is low = high)

4660 table rows: {id, frame, match, action, ack, mark[, source]}. The words the Lua fake reads the same way:
  match   exact (the whole chunk, its CR included), digits3 (5 fixed bytes + 3 value bytes), any2 (6 + 2)
  action  key:<android name>   inject that key (up, down, left, right, enter, input, menu, back, settings,
                               mute, vol_up, vol_down, power, key202), with its effect (§1.6, AV2, AV5, PW2, K8)
          source:<source>      select hdmi1, hdmi2, hdmi3 or av (AV1, AV2, AV8)
          foreground:home      the Android home screen in front (AV2)
          mute:on, mute:off    `muted` (AV5)
          volume:set, sdr_mode:set, hdr_mode:set   the value of a digits3 row
          picture_mode:set     the value of an any2 row
          none                 nothing: an empty stub or a frame with no handler (08 R1.2)
  k01.out_of_range "ignore" makes the volume:set and picture_mode:set rows stubs too (no reply, no
  change, whatever the value: 08 R1.2, R3.1); "nak" and "clamp" give them the design's range check (K6).
  ack     after (k01y after the action), before (k01y, then the action: Power_Off), none (no reply),
          nak (k01n after the action, even on success: 08 R1.2's SDR picture mode)
"""

import copy
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FIXTURE_JSON = os.path.join(ROOT, "tests", "fixtures", "fake_projector.json")
FIXTURE_VERSION = 1
DEFAULT_PROFILE = "ltv3500pro"

SOURCES = ("hdmi1", "hdmi2", "hdmi3", "av")  # AV1
DEFAULT_SOURCES = ("last", "home", "av", "hdmi1", "hdmi2", "hdmi3")  # ST6
START_POWERS = ("on", "standby", "off")  # PW1
FOREGROUNDS = ("livetv", "home", "settings", "app")  # AV2 (`boot` exists only inside a boot, PW6)
QUERY_NAMES = ("power", "input", "volume", "mute", "mac", "name", "temperature")  # §3.4
QUERY_SOURCES = ("R1", "H1")  # §3.4: who may mark a query frame as known
SOURCE_LABEL_RE = re.compile(r"R[1-9]|[CGH][0-9]{1,2}")  # §8: research rounds and checks
SECTIONS = ("identity", "settings", "factory", "start", "timing", "switches", "k01_queries")
OPTIONAL_KEYS = ("name", "sources", "k01_table")

# Type specs: ("bool",), ("str",), ("choice", VALUES), ("int", LOW, HIGH or None), ("number", LOW),
# ("number_or_null", LOW), ("number_or_range", LOW), ("str_or_null",), ("mac",), ("signal",),
# ("dict", SCHEMA, OPTIONAL KEYS).
BOOL = ("bool",)
STR = ("str",)
SECONDS = ("number", 0)

IDENTITY = {
    "mac": ("mac",),
    "inf1": STR,
    "inf2": STR,
    "info": STR,
    "clss": STR,
    "sver": STR,
    "rres": STR,
    "inst": STR,
}
SETTINGS = {
    "pjlink": BOOL,
    "password": STR,
    "wol": BOOL,
    "notify_ip": STR,
    "notify_port": ("int", 1, 65535),
    "name": STR,
    "default_source": ("choice", DEFAULT_SOURCES),
}
FACTORY = dict(SETTINGS, volume=("int", 0, None), picture_mode=("int", 0, 9))
START = {
    "power": ("choice", START_POWERS),
    "source": ("choice", SOURCES),
    "foreground": ("choice", FOREGROUNDS),
    "laser": BOOL,
    "volume": ("int", 0, None),
    "muted": BOOL,
    "picture_mode": ("int", 0, 9),
    "sdr_mode": ("int", 0, 999),
    "hdr_mode": ("int", 0, 999),
    "signal": ("signal",),
}
# Offsets from the start of a boot: the network up (the card answers ping and ARP), the PJLink service's
# network-up notifications (notify_s, measured 2026-12-03 well after the network: 25.6 s), PJLink listening and
# serving, the 4660 app's start-up `k01_after_s` after PJLink's (measured: later), and the picture.
BOOT_TIMING = {
    "network_s": SECONDS,
    "notify_s": SECONDS,
    "listen_s": SECONDS,
    "accept_s": SECONDS,
    "k01_after_s": SECONDS,
    "picture_s": SECONDS,
}
SHUTDOWN_TIMING = {"ports_close_s": SECONDS, "done_s": SECONDS}
# A standby by the power key (the remote's, 4660 Power_Off) first raises a dialog with a countdown (dialog_s);
# ports_close_s and done_s count from its end, ok_ports_close_s and ok_done_s from an OK that ends it early.
STANDBY_TIMING = dict(SHUTDOWN_TIMING, dialog_s=SECONDS, ok_ports_close_s=SECONDS, ok_done_s=SECONDS)
TIMING = {
    "resume": ("dict", BOOT_TIMING, ()),
    "cold": ("dict", BOOT_TIMING, ()),
    "to_standby": ("dict", STANDBY_TIMING, ()),
    "to_off": ("dict", SHUTDOWN_TIMING, ()),
    "update_s": SECONDS,
    "reply_ms": SECONDS,
    "key_inject_ms": SECONDS,
}
K01_QUERY = {"frame": ("str_or_null",), "reply": ("str_or_null",), "source": ("choice", QUERY_SOURCES)}

# §1.7 and 08's last table: every switch of the flat `switches` object and its values (the defaults are the
# fixture's). The first value listed is not necessarily the default.
SWITCHES = {
    "standby.ports": ("choice", ("silent", "refused")),
    "off.ports": ("choice", ("silent", "refused")),
    "wol.from_standby": BOOL,
    "wol.from_off": BOOL,
    "wol.rearm_at_network_up": BOOL,
    "mains.after": ("choice", ("off", "boot")),
    "pjlink.sessions": ("choice", ("one_line", "kept")),
    "pjlink.session_idle_s": ("number_or_null", 0),
    "pjlink.errors": ("choice", ("silent", "spec")),
    "pjlink.powr_query": ("choice", ("always_1", "state")),
    "pjlink.reply_class": ("choice", ("firmware", "research", "echo")),
    "pjlink.command_case": ("choice", ("exact", "insensitive")),
    "pjlink.header": ("choice", ("strict", "loose")),
    "pjlink.undescribed_param": ("choice", ("close", "err2")),
    "pjlink.avmt_initial": STR,
    "pjlink.close_on_eof": BOOL,
    "pjlink.seed_case": ("choice", ("lower", "upper")),
    "pjlink.auth_timeout_s": ("number_or_null", 0),
    "pjlink.ires_unavailable": STR,
    "pjlink.restart_on_connectivity": ("choice", ("noop", "restart")),
    "pjlink.rcnc_terminator": ("choice", ("\r\r", "\r")),
    "pjlink.svol_reply": ("choice", ("none", "ok")),
    "pjlink.malformed_with_password": ("choice", ("server_dies", "erra")),
    "input.from_android": ("choice", ("switches", "ignored")),
    "udp.srch_reply_to": ("choice", ("source", "4352", "notify_port")),  # notify_port: tests on loopback
    "udp.srch_delay_ms": ("number_or_range", 0),  # one number, or [low, high]: a seeded random delay inside it
    "udp.mac_case": ("choice", ("lower", "upper")),
    "udp.ackn_terminator": ("choice", ("", "\r")),
    "udp.notify_from": ("choice", ("ephemeral", "4352")),
    "notify.at_resume": BOOL,
    "notify.powr_at_resume": BOOL,  # a resume sends %2POWR=1 although the process already did (UNIT, C12)
    "notify.lkup_each_network_up": BOOL,
    "notify.powr_once_per_process": BOOL,
    "notify.inpt_on_return": BOOL,
    "notify.inpt_same_source": BOOL,
    "notify.inpt_needs_boot_after_enable": BOOL,
    "k01.enabled": BOOL,
    "k01.wildcard": ("choice", ("strict", "prefix")),
    "k01.out_of_range": ("choice", ("nak", "clamp", "ignore")),
    "k01.query_ack": ("choice", ("none", "before")),
    "k01.key202": ("choice", ("none", "standby", "toggle")),
    "k01.idle_timeout_s": ("number_or_null", 0),
    "k01.accept_pause_ms": SECONDS,
    "k01.ack_before_effect": BOOL,
    # Added 2026-12-03 (v1-design.md §11.1): an unknown is a switch with a default that a hardware check sets.
    "input.boot_stale_source": BOOL,  # INPT ? answers the stored source while the boot's foreground is `boot`
    "udp.lkup_on_address_change": BOOL,  # the address event sends the network-up notifications (AFH1)
    "udp.srch_filtered": BOOL,  # a broadcast search never arrives (address-follow FM1)
    "mute.shared": BOOL,  # the 4660 and remote mute key and AVMT's mute are one state (true) or two (H31)
    "avmt10.unmutes": BOOL,  # writing AVMT 10 also clears the mute (H31)
    "volume.reachable_while_muted": BOOL,  # a volume step changes the volume while muted (H30)
    "k01.ack_volume": BOOL,  # the 4660 volume steps are acknowledged (k01y) (H30)
    # Added 2026-12-03 from the hardware session (docs/fake-projector-design.md PW14, PW15):
    "power_off.dialog": BOOL,  # the power key raises a confirmation dialog with a countdown first (UNIT)
    "power_off.ok_keys": ("choice", ("enter", "enter_center")),  # which key confirms it (enter UNIT, center ASSUMED)
    "av.laser_after_source_change": ("choice", ("keep", "on")),
    "av.laser_after_resume": ("choice", ("on", "keep")),
    "volume.max": ("int", 1, None),
    "volume.step": ("int", 1, None),
}
# The switches added on 2026-12-03 and their defaults (the ones v1-design.md §11.1 and the contracts it folds name):
# a root profile without one of them takes the default.
ADDED_SWITCHES = {
    "input.boot_stale_source": False,
    "udp.lkup_on_address_change": True,
    "udp.srch_filtered": False,
    "mute.shared": True,
    "avmt10.unmutes": False,
    "volume.reachable_while_muted": True,
    "k01.ack_volume": True,
    "power_off.dialog": True,
    "power_off.ok_keys": "enter_center",
    "notify.powr_at_resume": True,
}
# Switch values that are port numbers in text; a whole number from a command line is taken for its text.
NUMERIC_TEXT_SWITCHES = ("udp.srch_reply_to", "udp.notify_from")

SECTION_SCHEMAS = {
    "identity": IDENTITY,
    "settings": SETTINGS,
    "factory": FACTORY,
    "start": START,
    "timing": TIMING,
}

# §3.2 and 08 R1.2: the 4660 table's rows.
TABLE_ROW_KEYS = ("id", "frame", "match", "action", "ack", "mark")
TABLE_ROW_OPTIONAL = ("source",)
TABLE_MATCHES = ("exact", "digits3", "any2")
TABLE_ACKS = ("after", "before", "none", "nak")
K01_KEYS = (
    "up", "down", "left", "right", "enter", "input", "menu", "back", "settings", "mute", "vol_up", "vol_down",
    "power", "key202",
)  # fmt: skip
VALUE_ACTIONS = {
    "volume:set": "digits3",
    "sdr_mode:set": "digits3",
    "hdr_mode:set": "digits3",
    "picture_mode:set": "any2",
}
TABLE_ACTIONS = (
    tuple("key:" + key for key in K01_KEYS)
    + tuple("source:" + source for source in SOURCES)
    + ("foreground:home", "mute:on", "mute:off", "none")
    + tuple(VALUE_ACTIONS)
)

MAC_RE = re.compile(r"[0-9A-Fa-f]{2}([:-]?)[0-9A-Fa-f]{2}(?:\1[0-9A-Fa-f]{2}){4}")

_cache = {}


class ProfileError(ValueError):
    """A profile, a run's `set` or the fixture file that the loader refuses (§1.8)."""


def parse_mac(text):
    """Six bytes from "00:00:5e:00:53:01", "00-00-5E-00-53-01" or "00005e005301" (any letter case)."""
    if isinstance(text, (bytes, bytearray)) and len(text) == 6:
        return bytes(text)
    if not isinstance(text, str) or not MAC_RE.fullmatch(text.strip()):
        raise ProfileError("not a MAC address: %r" % (text,))
    return bytes.fromhex(re.sub(r"[:-]", "", text.strip()))


def format_mac(mac, case="lower"):
    """ "00:00:5e:00:53:01" (or upper case) from a MAC's text or its six bytes."""
    text = ":".join("%02x" % byte for byte in parse_mac(mac))
    return text.upper() if case == "upper" else text


def _is_number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and value == value  # not NaN


def _is_range(value, low):
    """A number from `low`, or a list of two such numbers in order (udp.srch_delay_ms)."""
    if _is_number(value):
        return value >= low
    return (
        isinstance(value, list)
        and len(value) == 2
        and all(_is_number(item) and item >= low for item in value)
        and value[0] <= value[1]
    )


def srch_delay_range(value):
    """(low, high) of udp.srch_delay_ms in milliseconds: a number n is (n, n)."""
    if isinstance(value, (list, tuple)):
        return float(value[0]), float(value[1])
    return float(value), float(value)


def check_value(value, spec, where):
    """Raise ProfileError unless `value` fits `spec` (one of this module's type specs)."""
    kind = spec[0]
    if kind == "bool":
        ok = isinstance(value, bool)
        wanted = "true or false"
    elif kind == "str":
        ok = isinstance(value, str)
        wanted = "text"
    elif kind == "str_or_null":
        ok = value is None or isinstance(value, str)
        wanted = "text or null"
    elif kind == "choice":
        ok = isinstance(value, str) and value in spec[1]
        wanted = "one of " + ", ".join(json.dumps(choice) for choice in spec[1])
    elif kind == "int":
        low, high = spec[1], spec[2]
        ok = isinstance(value, int) and not isinstance(value, bool) and value >= low and (high is None or value <= high)
        wanted = "a whole number from %d" % low + ("" if high is None else " to %d" % high)
    elif kind == "number":
        ok = _is_number(value) and value >= spec[1]
        wanted = "a number from %s" % spec[1]
    elif kind == "number_or_null":
        ok = value is None or (_is_number(value) and value > spec[1])
        wanted = "null or a number above %s" % spec[1]
    elif kind == "number_or_range":
        ok = _is_range(value, spec[1])
        wanted = "a number of milliseconds, or [low, high] with 0 <= low <= high"
    elif kind == "mac":
        ok = isinstance(value, str) and MAC_RE.fullmatch(value) is not None
        wanted = "a MAC address (00:00:5e:00:53:01)"
    elif kind == "signal":
        if not isinstance(value, dict):
            raise ProfileError("%s: wanted an object with the keys %s" % (where, ", ".join(SOURCES)))
        _check_keys(value, SOURCES, (), where)
        for source in SOURCES:
            check_value(value[source], STR, "%s.%s" % (where, source))
        return
    elif kind == "dict":
        if not isinstance(value, dict):
            raise ProfileError("%s: wanted an object" % where)
        _check_dict(value, spec[1], spec[2], where)
        return
    else:  # pragma: no cover - a mistake in this module
        raise AssertionError("unknown spec %r" % (spec,))
    if not ok:
        raise ProfileError("%s: wanted %s, not %s" % (where, wanted, json.dumps(value)))


def _check_keys(value, required, optional, where):
    for key in value:
        if key not in required and key not in optional:
            raise ProfileError("%s: unknown key %r" % (where, key))
    for key in required:
        if key not in value:
            raise ProfileError("%s: missing key %r" % (where, key))


def _check_dict(value, schema, optional, where):
    required = tuple(key for key in schema if key not in optional)
    _check_keys(value, required, optional, where)
    for key, spec in schema.items():
        if key in value:
            check_value(value[key], spec, "%s.%s" % (where, key))


def _check_order(values, first, second, where):
    if values[first] > values[second]:
        raise ProfileError(
            "%s: %s (%s) must not come after %s (%s)" % (where, first, values[first], second, values[second])
        )


def validate_profile(profile, where="profile"):
    """Raise ProfileError unless `profile` is a complete, valid profile (§1.7, §1.8)."""
    if not isinstance(profile, dict):
        raise ProfileError("%s: wanted an object" % where)
    _check_keys(profile, SECTIONS, OPTIONAL_KEYS, where)
    if "name" in profile and not isinstance(profile["name"], str):
        raise ProfileError("%s.name: wanted text" % where)
    for section, schema in SECTION_SCHEMAS.items():
        check_value(profile[section], ("dict", schema, ()), "%s.%s" % (where, section))
    switches = profile["switches"]
    if not isinstance(switches, dict):
        raise ProfileError("%s.switches: wanted an object" % where)
    _check_dict(switches, SWITCHES, (), where + ".switches")
    queries = profile["k01_queries"]
    if not isinstance(queries, dict):
        raise ProfileError("%s.k01_queries: wanted an object" % where)
    _check_keys(queries, QUERY_NAMES, (), where + ".k01_queries")
    for name in QUERY_NAMES:
        check_value(queries[name], ("dict", K01_QUERY, ("source",)), "%s.k01_queries.%s" % (where, name))
        frame = queries[name]["frame"]
        if frame is not None and (frame == "" or not _latin1(frame)):
            raise ProfileError("%s.k01_queries.%s.frame: wanted bytes as text (U+0000 to U+00FF)" % (where, name))
    timing = profile["timing"]
    for kind in ("resume", "cold"):
        _check_order(timing[kind], "listen_s", "accept_s", "%s.timing.%s" % (where, kind))
    for kind in ("to_standby", "to_off"):
        _check_order(timing[kind], "ports_close_s", "done_s", "%s.timing.%s" % (where, kind))
    _check_order(timing["to_standby"], "ok_ports_close_s", "ok_done_s", "%s.timing.to_standby" % where)
    top = switches["volume.max"]
    for section in ("start", "factory"):
        if profile[section]["volume"] > top:
            raise ProfileError("%s.%s.volume: above volume.max (%d)" % (where, section, top))
    if "sources" in profile:
        _check_sources(profile, where)
    if "k01_table" in profile:
        validate_table(profile["k01_table"], where + ".k01_table")


def _check_sources(profile, where):
    sources = profile["sources"]
    if not isinstance(sources, dict):
        raise ProfileError("%s.sources: wanted an object of dotted paths" % where)
    paths = flatten(profile)
    for path, label in sources.items():
        if path not in paths:
            raise ProfileError("%s.sources: %r is not a path of the profile" % (where, path))
        if not isinstance(label, str) or not SOURCE_LABEL_RE.fullmatch(label):
            raise ProfileError(
                "%s.sources.%s: wanted R<n>, H<n>, C<n> or G<n>, not %s" % (where, path, json.dumps(label))
            )


def _latin1(text):
    return all(ord(char) <= 0xFF for char in text)


def validate_table(rows, where="k01_table"):
    """Raise ProfileError unless `rows` is a valid 4660 table (§3.2, 08 R1.2)."""
    if not isinstance(rows, list) or not rows:
        raise ProfileError("%s: wanted a list of rows" % where)
    seen_ids, seen_frames = set(), set()
    for index, row in enumerate(rows):
        here = "%s[%d]" % (where, index)
        if not isinstance(row, dict):
            raise ProfileError("%s: wanted an object" % here)
        _check_keys(row, TABLE_ROW_KEYS, TABLE_ROW_OPTIONAL, here)
        for key in TABLE_ROW_KEYS:
            check_value(row[key], STR, "%s.%s" % (here, key))
        if "source" in row and (not isinstance(row["source"], str) or not SOURCE_LABEL_RE.fullmatch(row["source"])):
            raise ProfileError("%s.source: wanted R<n>, H<n>, C<n> or G<n>" % here)
        here = "%s (%s)" % (here, row["id"])
        if not row["id"] or row["id"] in seen_ids:
            raise ProfileError("%s: an empty or repeated id" % here)
        seen_ids.add(row["id"])
        check_value(row["match"], ("choice", TABLE_MATCHES), here + ".match")
        check_value(row["action"], ("choice", TABLE_ACTIONS), here + ".action")
        check_value(row["ack"], ("choice", TABLE_ACKS), here + ".ack")
        frame = row["frame"]
        if not _latin1(frame) or frame in seen_frames:
            raise ProfileError("%s.frame: not bytes as text, or repeated" % here)
        seen_frames.add(frame)
        match, action = row["match"], row["action"]
        if action != "none" and VALUE_ACTIONS.get(action, "exact") != match:
            raise ProfileError("%s: the action %s does not go with the match %s" % (here, action, match))
        if match == "exact":
            ok = frame.endswith("\r") and "#" not in frame and "*" not in frame
        elif match == "digits3":
            ok = len(frame) == 9 and frame[5:8] == "###" and frame.endswith("\r") and not set(frame[:5]) & set("#*")
        else:
            ok = len(frame) == 9 and frame[6:8] == "**" and frame.endswith("\r") and not set(frame[:6]) & set("#*")
        if not ok:
            raise ProfileError("%s.frame: %r is not a frame of kind %s" % (here, frame, match))


def _split(path):
    if not isinstance(path, str) or not path:
        raise ProfileError("a dotted path, not %r" % (path,))
    if path.startswith("switches."):
        key = path[len("switches.") :]
        if key not in SWITCHES:
            raise ProfileError("%s: unknown switch %r" % (path, key))
        return ["switches", key]
    parts = path.split(".")
    if parts[0] not in SECTIONS or parts[0] == "switches" or len(parts) < 2 or "" in parts:
        raise ProfileError("%s: unknown key (a path starts with one of %s)" % (path, ", ".join(SECTIONS)))
    return parts


def _set_path(profile, path, value):
    parts = _split(path)
    node = profile
    for depth, part in enumerate(parts[:-1]):
        if not isinstance(node, dict) or part not in node:
            raise ProfileError("%s: unknown key %r" % (path, ".".join(parts[: depth + 1])))
        node = node[part]
    if not isinstance(node, dict):
        raise ProfileError("%s: %r is not an object" % (path, ".".join(parts[:-1])))
    if parts[0] == "switches" and parts[1] in NUMERIC_TEXT_SWITCHES and type(value) is int:
        value = str(value)
    node[parts[-1]] = copy.deepcopy(value)
    sources = profile.get("sources")
    if isinstance(sources, dict):
        for marked in [marked for marked in sources if marked == path or marked.startswith(path + ".")]:
            del sources[marked]


def _apply(profile, overrides, where):
    if overrides is None:
        return profile
    if not isinstance(overrides, dict):
        raise ProfileError("%s: wanted an object of dotted paths" % where)
    for path, value in overrides.items():
        try:
            _set_path(profile, path, value)
        except ProfileError as err:
            raise ProfileError("%s: %s" % (where, err)) from None
    for path in overrides:  # a query frame set here no longer comes from the source its entry named
        parts = path.split(".")
        if len(parts) == 3 and parts[0] == "k01_queries" and parts[2] == "frame":
            if "k01_queries.%s.source" % parts[1] not in overrides and isinstance(
                profile["k01_queries"].get(parts[1]), dict
            ):
                profile["k01_queries"][parts[1]].pop("source", None)
    return profile


def apply_set(profile, overrides):
    """A copy of `profile` with the dotted paths of `overrides` applied, then validated."""
    result = _apply(copy.deepcopy(profile), overrides, "set")
    validate_profile(result)
    return result


def flatten(profile):
    """{dotted path: value} for every leaf of a profile's sections (switches as "switches.<key>")."""
    flat = {}

    def walk(prefix, value):
        if isinstance(value, dict) and value:
            for key, item in value.items():
                walk(prefix + "." + key, item)
        else:
            flat[prefix] = value

    for section in SECTIONS:
        if section == "switches":
            for key, value in profile[section].items():
                flat["switches." + key] = value
        else:
            walk(section, profile[section])
    return flat


def _no_duplicates(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ProfileError("a repeated key %r" % key)
        result[key] = value
    return result


def _no_constant(name):
    raise ProfileError("%s is not JSON" % name)


def _decode(path):
    try:
        with open(path, encoding="utf-8") as handle:
            return json.load(handle, object_pairs_hook=_no_duplicates, parse_constant=_no_constant)
    except OSError as err:
        raise ProfileError("%s: %s" % (path, err.strerror or err)) from None
    except json.JSONDecodeError as err:
        raise ProfileError("%s: not JSON: %s" % (path, err)) from None
    except ProfileError as err:
        raise ProfileError("%s: %s" % (path, err)) from None


def _chain(profiles, name, seen):
    """The raw profile `name` with its base chain resolved and its own `set` applied (not yet validated)."""
    if not isinstance(name, str) or name not in profiles:
        raise ProfileError("unknown profile %r" % (name,))
    if name in seen:
        raise ProfileError("a cycle of bases: %s" % " -> ".join(seen + [name]))
    raw = profiles[name]
    if not isinstance(raw, dict):
        raise ProfileError("profiles.%s: wanted an object" % name)
    if "base" not in raw:
        root = copy.deepcopy(raw)
        switches = root.get("switches")
        if isinstance(switches, dict):
            for key, default in ADDED_SWITCHES.items():
                switches.setdefault(key, default)
        return root
    _check_keys(raw, ("base",), ("set",), "profiles." + name)
    base = _chain(profiles, raw["base"], seen + [name])
    return _apply(base, raw.get("set", {}), "profiles.%s.set" % name)


def _check_fixture_queries(profile, name):
    for query, entry in profile.get("k01_queries", {}).items():
        if isinstance(entry, dict) and entry.get("frame") is not None and entry.get("source") not in QUERY_SOURCES:
            raise ProfileError(
                "profiles.%s.k01_queries.%s.frame: a query frame needs its source (%s) in the fixture file (§3.4)"
                % (name, query, " or ".join(QUERY_SOURCES))
            )


def _validate_fixture(data, path):
    if not isinstance(data, dict):
        raise ProfileError("%s: wanted an object" % path)
    try:
        _check_keys(data, ("version", "profiles", "k01_table"), (), "fixture")
        if data["version"] != FIXTURE_VERSION or isinstance(data["version"], bool):
            raise ProfileError("fixture.version: wanted %d, not %s" % (FIXTURE_VERSION, json.dumps(data["version"])))
        if not isinstance(data["profiles"], dict) or DEFAULT_PROFILE not in data["profiles"]:
            raise ProfileError("fixture.profiles: wanted an object with the profile %s" % DEFAULT_PROFILE)
        validate_table(data["k01_table"])
        for name in data["profiles"]:
            profile = _chain(data["profiles"], name, [])
            _check_fixture_queries(profile, name)
            validate_profile(profile, "profiles." + name)
    except ProfileError as err:
        raise ProfileError("%s: %s" % (path, err)) from None


def load_fixture(path=None):
    """tests/fixtures/fake_projector.json (or `path`), decoded and validated; the caller's own copy."""
    path = path or FIXTURE_JSON
    try:
        stat = os.stat(path)
        key = (os.path.abspath(path), stat.st_mtime_ns, stat.st_size)
    except OSError:
        key = None
    if key is None or key not in _cache:
        data = _decode(path)
        _validate_fixture(data, path)
        if key is not None:
            _cache.clear()
            _cache[key] = data
    else:
        data = _cache[key]
    return copy.deepcopy(data)


def profile_names(fixture=None):
    """The fixture's named profiles, in file order."""
    return list((fixture or load_fixture())["profiles"])


def resolve(name=DEFAULT_PROFILE, set=None, fixture=None):
    """The resolved, validated profile `name` with the run's `set` on top (§7.4's word), and the 4660 table."""
    fixture = fixture if fixture is not None else load_fixture()
    profile = _chain(fixture["profiles"], name, [])
    _check_fixture_queries(profile, name)
    profile = _apply(profile, set, "set")
    profile["name"] = name
    profile.setdefault("sources", {})
    profile["k01_table"] = copy.deepcopy(fixture["k01_table"])
    validate_profile(profile, name)
    return profile
