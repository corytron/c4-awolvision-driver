"""Unit tests for tools/fakepj/profiles.py and tests/fixtures/fake_projector.json: the fake projector's profiles
and 4660 table (docs/fake-projector-design.md §1.7, §1.8, §3.2, §3.4, §9.3, as amended by
docs/research/08-firmware-reread.md's last table).

Every named profile resolves and validates; base chains and dotted `set`; the refusals (unknown key, wrong
type, a switch value outside its list, a cycle, a non-null query frame without its source); `fixed` differs
from `ltv3500pro` in exactly §2.5's values plus the PJLink-service values 08 changed and `fixed` keeps from the
design. Pure: the fixture and temporary copies of it, nothing else.

Placeholders only: MAC 00:00:5e:00:53:01.

Run: python3 -m unittest tools.tests.test_fakepj_profiles -v
"""

import copy
import json
import os
import sys
import tempfile
import unittest

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)

from fakepj import profiles  # noqa: E402

FIXTURE = profiles.load_fixture()

# The switch's name, held apart from its values so that no line reads as a password and its value.
MALFORMED = "pjlink.malformed_with_password"
# §1.7 as amended by 08's last table: every switch of ltv3500pro and its value.
LTV3500PRO_SWITCHES = {
    "standby.ports": "silent",
    "off.ports": "silent",
    "wol.from_standby": True,
    "wol.from_off": True,  # UNIT, 2026-12-03 (C10): the wake works from POWR 0's off
    "wol.rearm_at_network_up": True,
    "mains.after": "off",
    "pjlink.sessions": "one_line",
    "pjlink.session_idle_s": None,
    "pjlink.errors": "silent",
    "pjlink.powr_query": "always_1",
    "pjlink.reply_class": "firmware",
    "pjlink.command_case": "exact",
    "pjlink.header": "loose",
    "pjlink.undescribed_param": "close",
    "pjlink.avmt_initial": "11",
    "pjlink.close_on_eof": False,
    "pjlink.seed_case": "lower",
    "pjlink.auth_timeout_s": None,
    "pjlink.ires_unavailable": "null",  # UNIT, 2026-12-03 (C4)
    "pjlink.restart_on_connectivity": "noop",
    "pjlink.rcnc_terminator": "\r\r",
    "pjlink.svol_reply": "none",
    MALFORMED: "server_dies",
    "input.from_android": "switches",
    "input.boot_stale_source": False,
    "udp.srch_reply_to": "4352",
    "udp.srch_delay_ms": 0,
    "udp.lkup_on_address_change": True,
    "udp.srch_filtered": False,
    "udp.mac_case": "upper",
    "udp.ackn_terminator": "",
    "udp.notify_from": "ephemeral",
    "notify.at_resume": True,
    "notify.powr_at_resume": True,  # UNIT, 2026-12-03 (C12)
    "notify.lkup_each_network_up": True,
    "notify.powr_once_per_process": True,
    "notify.inpt_on_return": True,
    "notify.inpt_same_source": False,
    "notify.inpt_needs_boot_after_enable": True,
    "k01.enabled": True,
    "k01.wildcard": "prefix",
    "k01.out_of_range": "ignore",
    "k01.query_ack": "none",
    "k01.key202": "none",
    "k01.idle_timeout_s": None,
    "k01.accept_pause_ms": 100,
    "k01.ack_before_effect": True,
    "k01.ack_volume": True,
    "power_off.dialog": True,  # UNIT, 2026-12-03 (C9)
    "power_off.ok_keys": "enter_center",
    "mute.shared": True,
    "avmt10.unmutes": False,
    "volume.reachable_while_muted": True,
    "av.laser_after_source_change": "keep",
    "av.laser_after_resume": "on",
    "volume.max": 100,
    "volume.step": 1,
}

# §2.5: what `fixed` sets.
FIXED_SECTION_2_5 = {
    "switches.pjlink.sessions": "kept",
    "switches.pjlink.session_idle_s": 30,
    "switches.pjlink.errors": "spec",
    "identity.clss": "2",
    "switches.pjlink.powr_query": "state",
    "switches.pjlink.reply_class": "echo",
}
# The PJLink-service values 08 changed in ltv3500pro that `fixed` (a spec-correct firmware) keeps from the design.
FIXED_KEEPS_DESIGN = {
    "switches.pjlink.header": "strict",
    "switches.pjlink.avmt_initial": "30",
    "switches.pjlink.auth_timeout_s": 30,
    "switches.pjlink.rcnc_terminator": "\r",
    "switches.pjlink.svol_reply": "ok",
    "switches." + MALFORMED: "erra",
    "switches.udp.srch_reply_to": "source",
    "switches.udp.mac_case": "lower",
    "switches.udp.ackn_terminator": "\r",
    "switches.notify.powr_once_per_process": False,
    "switches.notify.inpt_needs_boot_after_enable": False,
}

# 08 R1.2: the table's rows as (id, frame, match, action, ack).
TABLE = [
    ("power_off", "k01s`000\r", "exact", "key:power", "before"),
    ("key202_a", "k01sA000\r", "exact", "key:key202", "none"),
    ("key202_b", "k01sA001\r", "exact", "key:key202", "none"),
    ("input_hdmi1", "k01sB014\r", "exact", "source:hdmi1", "after"),
    ("input_hdmi2", "k01sB024\r", "exact", "source:hdmi2", "after"),
    ("input_hdmi3", "k01sB034\r", "exact", "source:hdmi3", "after"),
    ("input_av", "k01sB001\r", "exact", "source:av", "after"),
    ("input_android", "k01sB00A\r", "exact", "foreground:home", "after"),
    ("key_up", "k01sU000\r", "exact", "key:up", "after"),
    ("key_down", "k01sU001\r", "exact", "key:down", "after"),
    ("key_left", "k01sU002\r", "exact", "key:left", "after"),
    ("key_right", "k01sU003\r", "exact", "key:right", "after"),
    ("key_enter", "k01sU004\r", "exact", "key:enter", "after"),
    ("key_input", "k01sU005\r", "exact", "key:input", "after"),
    ("key_menu", "k01sU006\r", "exact", "key:menu", "after"),
    ("key_back", "k01sU007\r", "exact", "key:back", "after"),
    ("key_settings", "k01sU008\r", "exact", "key:settings", "after"),
    ("key_mute", "k01sU009\r", "exact", "key:mute", "after"),
    ("volume_down", "k01sP200\r", "exact", "key:vol_down", "after"),
    ("volume_up", "k01sP201\r", "exact", "key:vol_up", "after"),
    ("volume_set", "k01sP###\r", "digits3", "volume:set", "after"),  # a stub under k01.out_of_range ignore
    ("mute_on", "k01sQ001\r", "exact", "none", "none"),
    ("mute_off", "k01sQ000\r", "exact", "none", "none"),
    ("picture_mode", "k01sM@**\r", "any2", "picture_mode:set", "after"),  # the same
    ("sdr_mode", "k01s\\###\r", "digits3", "sdr_mode:set", "nak"),
    ("hdr_mode", "k01s]###\r", "digits3", "none", "nak"),
]


def write_fixture(test, data):
    """A temporary fixture file holding `data`; its path."""
    handle = tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8")
    test.addCleanup(os.unlink, handle.name)
    with handle:
        json.dump(data, handle)
    return handle.name


class FixtureTests(unittest.TestCase):
    def test_every_named_profile_resolves_and_validates(self):
        names = profiles.profile_names(FIXTURE)
        self.assertEqual(
            names,
            ["ltv3500pro", "fixed", "round_timing", "k01_late", "other_model", "other_line", "other_brand", "imitator"],
        )
        for name in names:
            with self.subTest(name=name):
                profile = profiles.resolve(name, fixture=FIXTURE)
                profiles.validate_profile(profile)
                self.assertEqual(profile["name"], name)
                self.assertEqual(profile["k01_table"], FIXTURE["k01_table"])

    def test_the_file_has_the_designs_shape(self):
        self.assertEqual(set(FIXTURE), {"version", "profiles", "k01_table"})
        self.assertEqual(FIXTURE["version"], 1)
        root = FIXTURE["profiles"]["ltv3500pro"]
        self.assertEqual(set(root), set(profiles.SECTIONS) | {"sources"})
        for name in ("fixed", "round_timing", "k01_late", "other_model", "other_line", "other_brand", "imitator"):
            self.assertEqual(set(FIXTURE["profiles"][name]), {"base", "set"})

    def test_ltv3500pro_values(self):
        profile = profiles.resolve("ltv3500pro")
        self.assertEqual(profile["switches"], LTV3500PRO_SWITCHES)
        self.assertEqual(
            profile["identity"],
            {
                "mac": "00:00:5e:00:53:01",
                "inf1": "AWOL VISION",
                "inf2": "LTV-3500Pro",
                "info": "Tri-Chroma Laser",
                "clss": "CLASS2",
                "sver": "V1.00.1A.20250506",
                "rres": "3840 2160",
                "inst": "31 32 33 34",
            },
        )
        self.assertEqual(profile["settings"]["pjlink"], True)
        self.assertEqual(profile["settings"]["password"], "")
        self.assertEqual(profile["factory"]["pjlink"], False)
        self.assertEqual(profile["factory"]["wol"], False)
        self.assertEqual(profile["start"]["power"], "on")
        self.assertEqual(profile["start"]["signal"], {"hdmi1": "3840 2160", "hdmi2": "", "hdmi3": "", "av": ""})
        measured = {
            "network_s": 18,
            "notify_s": 25.6,
            "listen_s": 42,
            "accept_s": 42,
            "k01_after_s": 16,
            "picture_s": 31,
        }
        self.assertEqual(profile["timing"]["cold"], measured)  # UNIT, 2026-12-03: nine wakes, C8 to C13
        self.assertEqual(profile["timing"]["resume"], measured)
        self.assertEqual(
            profile["timing"]["to_standby"],
            {"dialog_s": 20, "ports_close_s": 3, "done_s": 8, "ok_ports_close_s": 4, "ok_done_s": 9},
        )
        self.assertEqual(profile["timing"]["to_off"], {"ports_close_s": 0.3, "done_s": 5.3})

    def test_no_4660_query_frame_exists(self):
        """08 R1.1: all seven frames null, marked R1; only power's reply text is known."""
        queries = profiles.resolve("ltv3500pro")["k01_queries"]
        self.assertEqual(list(queries), list(profiles.QUERY_NAMES))
        for name, entry in queries.items():
            with self.subTest(query=name):
                self.assertIsNone(entry["frame"])
                self.assertEqual(entry["source"], "R1")
                self.assertEqual(entry["reply"], "Now ON\n" if name == "power" else None)

    def test_the_4660_table_is_08s(self):
        rows = FIXTURE["k01_table"]
        self.assertEqual([(r["id"], r["frame"], r["match"], r["action"], r["ack"]) for r in rows], TABLE)
        for row in rows:
            self.assertEqual(row["mark"], "FW")
            self.assertEqual(row.get("source"), None if row["id"] == "picture_mode" else "R1")  # the design's form
        # The JSON escapes the backslash of the SDR frame (§3.2).
        with open(profiles.FIXTURE_JSON, encoding="utf-8") as handle:
            self.assertIn('"k01s\\\\###\\r"', handle.read())

    def test_sources_mark_paths_of_the_profile(self):
        profile = profiles.resolve("ltv3500pro")
        flat = profiles.flatten(profile)
        self.assertTrue(profile["sources"])
        for path, label in profile["sources"].items():
            self.assertIn(path, flat)
            self.assertRegex(label, r"^(R[1-3]|[CGH][0-9]{1,2})$")  # a research round, or a hardware step
        self.assertEqual(profile["sources"]["switches.pjlink.reply_class"], "R2")
        self.assertEqual(profile["sources"]["switches.k01.wildcard"], "R3")
        self.assertEqual(profile["sources"]["switches.volume.max"], "R1")

    def test_a_set_drops_the_mark_of_what_it_changes(self):
        profile = profiles.resolve("ltv3500pro", set={"switches.pjlink.header": "strict"})
        self.assertNotIn("switches.pjlink.header", profile["sources"])
        self.assertIn("switches.pjlink.reply_class", profile["sources"])
        fixed = profiles.resolve("fixed")
        for path in list(FIXED_SECTION_2_5) + list(FIXED_KEEPS_DESIGN):
            self.assertNotIn(path, fixed["sources"])

    def test_load_fixture_gives_a_fresh_copy(self):
        first = profiles.load_fixture()
        first["profiles"]["ltv3500pro"]["identity"]["inf2"] = "changed"
        self.assertEqual(profiles.load_fixture()["profiles"]["ltv3500pro"]["identity"]["inf2"], "LTV-3500Pro")


class ResolveTests(unittest.TestCase):
    def test_fixed_differs_in_exactly_section_2_5_and_the_design_values_it_keeps(self):
        base = profiles.flatten(profiles.resolve("ltv3500pro"))
        fixed = profiles.flatten(profiles.resolve("fixed"))
        self.assertEqual(set(base), set(fixed))
        differences = {path: fixed[path] for path in base if base[path] != fixed[path]}
        self.assertEqual(differences, dict(FIXED_SECTION_2_5, **FIXED_KEEPS_DESIGN))

    def test_other_model_and_other_line(self):
        base = profiles.flatten(profiles.resolve("ltv3500pro"))
        other_model = profiles.flatten(profiles.resolve("other_model"))
        self.assertEqual({p: v for p, v in other_model.items() if base[p] != v}, {"identity.inf2": "LTV-2500"})
        fixed = profiles.flatten(profiles.resolve("fixed"))
        other_line = profiles.flatten(profiles.resolve("other_line"))
        self.assertEqual(
            {p: v for p, v in other_line.items() if fixed[p] != v},
            {"identity.inf2": "Aetherion", "switches.k01.enabled": False},
        )

    def test_a_runs_set_applies_dotted_paths(self):
        profile = profiles.resolve(
            "fixed",
            set={
                "switches.wol.from_off": True,
                "identity.inf2": "LTV-2500",
                "timing.cold.network_s": 20,
                "settings.notify_ip": "10.0.2.10",
                "k01_queries.power.frame": "TEST-ONLY-POWER\r",
            },
        )
        self.assertIs(profile["switches"]["wol.from_off"], True)
        self.assertEqual(profile["identity"]["inf2"], "LTV-2500")
        self.assertEqual(profile["timing"]["cold"]["network_s"], 20)
        self.assertEqual(profile["settings"]["notify_ip"], "10.0.2.10")
        self.assertEqual(profile["k01_queries"]["power"]["frame"], "TEST-ONLY-POWER\r")
        self.assertEqual(profile["switches"]["pjlink.sessions"], "kept")  # the base chain first

    def test_switches_are_flat(self):
        profile = profiles.resolve(set={"switches.k01.wildcard": "strict"})
        self.assertEqual(profile["switches"]["k01.wildcard"], "strict")
        self.assertNotIn("k01", profile["switches"])
        with self.assertRaises(profiles.ProfileError):
            profiles.resolve(set={"switches.k01": {"wildcard": "strict"}})

    def test_apply_set_copies(self):
        profile = profiles.resolve()
        changed = profiles.apply_set(profile, {"switches.mains.after": "boot"})
        self.assertEqual(changed["switches"]["mains.after"], "boot")
        self.assertEqual(profile["switches"]["mains.after"], "off")

    def test_a_port_number_in_a_text_switch(self):
        profile = profiles.resolve(set={"switches.udp.srch_reply_to": 4352, "switches.udp.notify_from": 4352})
        self.assertEqual(profile["switches"]["udp.srch_reply_to"], "4352")
        self.assertEqual(profile["switches"]["udp.notify_from"], "4352")

    def test_every_switch_takes_each_of_its_values(self):
        for key, spec in profiles.SWITCHES.items():
            if spec[0] != "choice":
                continue
            for value in spec[1]:
                with self.subTest(switch=key, value=value):
                    self.assertEqual(profiles.resolve(set={"switches." + key: value})["switches"][key], value)
        self.assertIsNone(
            profiles.resolve(set={"switches.pjlink.auth_timeout_s": None})["switches"]["pjlink.auth_timeout_s"]
        )

    def test_a_listen_after_accept_is_refused_a_listen_before_the_network_is_not(self):
        with self.assertRaises(profiles.ProfileError):
            profiles.resolve(set={"timing.cold.listen_s": 50})
        with self.assertRaises(profiles.ProfileError):
            profiles.resolve(set={"timing.to_off.ports_close_s": 20})
        profiles.resolve(set={"timing.cold.listen_s": 1, "timing.cold.accept_s": 2})  # 08 R3.4: no delay

    def test_a_volume_above_the_maximum_is_refused(self):
        with self.assertRaises(profiles.ProfileError):
            profiles.resolve(set={"switches.volume.max": 10})


class RefusalTests(unittest.TestCase):
    def assertRefused(self, overrides, name="ltv3500pro"):
        with self.assertRaises(profiles.ProfileError) as caught:
            profiles.resolve(name, set=overrides)
        self.assertIsInstance(caught.exception, ValueError)
        return str(caught.exception)

    def test_unknown_keys(self):
        self.assertIn("unknown", self.assertRefused({"identity.colour": "black"}))
        self.assertIn("unknown switch", self.assertRefused({"switches.pjlink.nonsense": True}))
        self.assertIn("unknown", self.assertRefused({"k01_table.0.id": "x"}))
        self.assertIn("unknown", self.assertRefused({"timing.warm.network_s": 1}))
        self.assertIn("unknown", self.assertRefused({"nonsense": 1}))
        self.assertIn("unknown", self.assertRefused({"k01_queries.lamp.frame": "x"}))
        with self.assertRaises(profiles.ProfileError):
            profiles.resolve("no_such_profile")

    def test_wrong_types(self):
        self.assertIn("true or false", self.assertRefused({"settings.pjlink": "yes"}))
        self.assertIn("true or false", self.assertRefused({"switches.wol.from_off": 1}))
        self.assertIn("whole number", self.assertRefused({"settings.notify_port": "4352"}))
        self.assertIn("whole number", self.assertRefused({"switches.volume.max": 100.5}))
        self.assertIn("number", self.assertRefused({"timing.update_s": True}))
        self.assertIn("number", self.assertRefused({"timing.reply_ms": -1}))
        self.assertIn("MAC", self.assertRefused({"identity.mac": "00:00:5e:00:53"}))
        self.assertIn("text", self.assertRefused({"identity.inf2": 3500}))
        self.assertIn("null or a number", self.assertRefused({"switches.pjlink.session_idle_s": 0}))
        self.assertRefused({"start.signal": {"hdmi1": ""}})
        self.assertRefused({"start.volume": -1})

    def test_values_outside_a_switchs_list(self):
        self.assertIn("one of", self.assertRefused({"switches.k01.wildcard": "maybe"}))
        self.assertIn("one of", self.assertRefused({"switches.pjlink.reply_class": "class1"}))
        self.assertIn("one of", self.assertRefused({"switches.k01.out_of_range": "drop"}))
        self.assertIn("one of", self.assertRefused({"settings.default_source": "hdmi4"}))
        self.assertIn("one of", self.assertRefused({"start.power": "booting"}))
        self.assertIn("one of", self.assertRefused({"switches.pjlink.rcnc_terminator": "\n"}))

    def test_a_set_that_is_not_an_object(self):
        with self.assertRaises(profiles.ProfileError):
            profiles.resolve(set=["switches.wol.from_off"])

    def test_a_cycle_of_bases(self):
        data = copy.deepcopy(FIXTURE)
        data["profiles"]["a"] = {"base": "b", "set": {}}
        data["profiles"]["b"] = {"base": "a", "set": {}}
        with self.assertRaises(profiles.ProfileError) as caught:
            profiles.load_fixture(write_fixture(self, data))
        self.assertIn("cycle", str(caught.exception))
        data["profiles"] = {"ltv3500pro": data["profiles"]["ltv3500pro"], "loop": {"base": "loop"}}
        with self.assertRaises(profiles.ProfileError):
            profiles.load_fixture(write_fixture(self, data))

    def test_an_unknown_base(self):
        data = copy.deepcopy(FIXTURE)
        data["profiles"]["orphan"] = {"base": "ltv9000", "set": {}}
        with self.assertRaises(profiles.ProfileError):
            profiles.load_fixture(write_fixture(self, data))

    def test_a_derived_profile_with_its_own_sections(self):
        data = copy.deepcopy(FIXTURE)
        data["profiles"]["odd"] = {"base": "ltv3500pro", "identity": {}}
        with self.assertRaises(profiles.ProfileError):
            profiles.load_fixture(write_fixture(self, data))

    def test_a_non_null_query_frame_needs_its_source_in_the_fixture_file(self):
        data = copy.deepcopy(FIXTURE)
        del data["profiles"]["ltv3500pro"]["k01_queries"]["power"]["source"]
        data["profiles"]["ltv3500pro"]["k01_queries"]["power"]["frame"] = "k01sINVENTED\r"
        with self.assertRaises(profiles.ProfileError) as caught:
            profiles.load_fixture(write_fixture(self, data))
        self.assertIn("source", str(caught.exception))
        data["profiles"]["ltv3500pro"]["k01_queries"]["power"]["source"] = "C1"
        with self.assertRaises(profiles.ProfileError):  # only R1 or H1 may mark a query frame
            profiles.load_fixture(write_fixture(self, data))
        data["profiles"]["ltv3500pro"]["k01_queries"]["power"]["source"] = "H1"
        loaded = profiles.load_fixture(write_fixture(self, data))
        self.assertEqual(loaded["profiles"]["ltv3500pro"]["k01_queries"]["power"]["frame"], "k01sINVENTED\r")

    def test_a_derived_profiles_query_frame_needs_its_source_too(self):
        data = copy.deepcopy(FIXTURE)
        data["profiles"]["guess"] = {"base": "ltv3500pro", "set": {"k01_queries.volume.frame": "k01sGUESS\r"}}
        with self.assertRaises(profiles.ProfileError):
            profiles.load_fixture(write_fixture(self, data))

    def test_a_runs_stand_in_query_frame_is_accepted(self):
        profile = profiles.resolve(set={"k01_queries.volume.frame": "TEST-ONLY-VOLUME\r"})
        self.assertEqual(profile["k01_queries"]["volume"]["frame"], "TEST-ONLY-VOLUME\r")

    def test_the_fixture_file_itself(self):
        cases = {
            "version": lambda d: d.update(version=2),
            "top key": lambda d: d.update(extra=1),
            "no root": lambda d: d["profiles"].pop("ltv3500pro"),
            "missing switch": lambda d: d["profiles"]["ltv3500pro"]["switches"].pop("k01.wildcard"),
            "missing section": lambda d: d["profiles"]["ltv3500pro"].pop("timing"),
            "bad source mark": lambda d: d["profiles"]["ltv3500pro"]["sources"].update({"switches.k01.wildcard": "R"}),
            "unknown source path": lambda d: d["profiles"]["ltv3500pro"]["sources"].update({"switches.nope": "R2"}),
        }
        for label, change in cases.items():
            with self.subTest(case=label):
                data = copy.deepcopy(FIXTURE)
                change(data)
                with self.assertRaises(profiles.ProfileError):
                    profiles.load_fixture(write_fixture(self, data))

    def test_text_that_is_not_strict_json(self):
        for text in ('{"version": 1, "version": 1}', '{"version": NaN}', "{not json"):
            with self.subTest(text=text):
                handle = tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8")
                self.addCleanup(os.unlink, handle.name)
                with handle:
                    handle.write(text)
                with self.assertRaises(profiles.ProfileError):
                    profiles.load_fixture(handle.name)
        with self.assertRaises(profiles.ProfileError):
            profiles.load_fixture(os.path.join(tempfile.gettempdir(), "no-such-fakepj-fixture.json"))


class TableTests(unittest.TestCase):
    def row(self, **changes):
        return dict(
            {"id": "x", "frame": "k01sZ000\r", "match": "exact", "action": "none", "ack": "none"}, mark="FW", **changes
        )

    def test_valid_rows(self):
        profiles.validate_table([self.row()])
        profiles.validate_table([self.row(match="digits3", frame="k01sP###\r", action="volume:set", ack="after")])
        profiles.validate_table([self.row(match="any2", frame="k01sM@**\r", action="picture_mode:set", ack="nak")])
        profiles.validate_table([self.row(source="R1")])

    def test_refused_rows(self):
        bad = {
            "unknown key": self.row(extra=1),
            "missing key": {k: v for k, v in self.row().items() if k != "ack"},
            "match": self.row(match="regex"),
            "action": self.row(action="key:power2"),
            "ack": self.row(ack="later"),
            "exact without CR": self.row(frame="k01sZ000"),
            "exact with #": self.row(frame="k01sP###\r"),
            "digits3 shape": self.row(match="digits3", frame="k01sP##\r", action="volume:set"),
            "any2 shape": self.row(match="any2", frame="k01sM@*1\r", action="picture_mode:set"),
            "value action on exact": self.row(action="volume:set"),
            "value action on the other wildcard": self.row(match="any2", frame="k01sM@**\r", action="volume:set"),
            "source": self.row(source="someone"),
            "not bytes": self.row(frame="k01s€000\r"),
        }
        for label, row in bad.items():
            with self.subTest(case=label):
                with self.assertRaises(profiles.ProfileError):
                    profiles.validate_table([row])
        with self.assertRaises(profiles.ProfileError):
            profiles.validate_table([self.row(), self.row(frame="k01sZ001\r")])  # a repeated id
        with self.assertRaises(profiles.ProfileError):
            profiles.validate_table([self.row(), self.row(id="y")])  # a repeated frame
        with self.assertRaises(profiles.ProfileError):
            profiles.validate_table([])


class MacTests(unittest.TestCase):
    def test_parse_and_format(self):
        raw = bytes.fromhex("00005e005301")
        for text in ("00:00:5e:00:53:01", "00:00:5E:00:53:01", "00-00-5e-00-53-01", "00005e005301"):
            with self.subTest(text=text):
                self.assertEqual(profiles.parse_mac(text), raw)
        self.assertEqual(profiles.parse_mac(raw), raw)
        self.assertEqual(profiles.format_mac("00:00:5E:00:53:01"), "00:00:5e:00:53:01")
        self.assertEqual(profiles.format_mac(raw, "upper"), "00:00:5E:00:53:01")
        for text in ("00:00:5e:00:53", "00:00-5e:00:53:01", "zz:00:5e:00:53:01", 5):
            with self.subTest(text=text):
                with self.assertRaises(profiles.ProfileError):
                    profiles.parse_mac(text)


class AddedSwitchTests(unittest.TestCase):
    """The switches of 2026-12-03 (v1-design.md §11.1): their defaults, their types, the range of the search delay,
    the two new profiles, and the loader that takes a default for a switch an older fixture lacks."""

    ADDED = {
        "input.boot_stale_source": False,
        "udp.lkup_on_address_change": True,
        "udp.srch_filtered": False,
        "mute.shared": True,
        "avmt10.unmutes": False,
        "volume.reachable_while_muted": True,
        "k01.ack_volume": True,
        "power_off.dialog": True,  # the hardware session's, 2026-12-03 (PW14, PW15)
        "power_off.ok_keys": "enter_center",
        "notify.powr_at_resume": True,
    }

    def test_the_added_switches_are_in_the_fixture_at_their_defaults(self):
        self.assertEqual(profiles.ADDED_SWITCHES, self.ADDED)
        switches = FIXTURE["profiles"]["ltv3500pro"]["switches"]
        for name, default in self.ADDED.items():
            with self.subTest(switch=name):
                self.assertIn(name, profiles.SWITCHES)
                self.assertEqual(switches[name], default)
                if isinstance(default, bool):
                    for value in (True, False):
                        self.assertIs(profiles.resolve(set={"switches." + name: value})["switches"][name], value)
                    self.assertIn("true or false", self.refusal({"switches." + name: "yes"}))
        for value in ("enter", "enter_center"):
            profile = profiles.resolve(set={"switches.power_off.ok_keys": value})
            self.assertEqual(profile["switches"]["power_off.ok_keys"], value)
        self.assertIn("enter_center", self.refusal({"switches.power_off.ok_keys": "back"}))

    @staticmethod
    def refusal(overrides):
        try:
            profiles.resolve(set=overrides)
        except profiles.ProfileError as error:
            return str(error)
        raise AssertionError("not refused: %r" % (overrides,))

    def test_a_root_profile_without_them_takes_the_defaults(self):
        fixture = profiles.load_fixture()
        root = fixture["profiles"]["ltv3500pro"]["switches"]
        for name in self.ADDED:
            del root[name]
        resolved = profiles.resolve("ltv3500pro", fixture=fixture)
        for name, default in self.ADDED.items():
            self.assertEqual(resolved["switches"][name], default)
        self.assertEqual(resolved["switches"], LTV3500PRO_SWITCHES)

    def test_an_unknown_switch_is_still_refused(self):
        fixture = profiles.load_fixture()
        fixture["profiles"]["ltv3500pro"]["switches"]["udp.nonsense"] = True
        with self.assertRaises(profiles.ProfileError):
            profiles.resolve("ltv3500pro", fixture=fixture)

    def test_the_search_delay_is_a_number_or_a_range(self):
        for value in (0, 250, 1.5, [0, 10000], [500, 500], [0.5, 2]):
            with self.subTest(value=value):
                profile = profiles.resolve(set={"switches.udp.srch_delay_ms": value})
                self.assertEqual(profile["switches"]["udp.srch_delay_ms"], value)
        for value in (-1, [5, 1], [0], [0, 1, 2], [-1, 5], ["a", "b"], "250", None, True, {"lo": 0, "hi": 1}):
            with self.subTest(value=value):
                self.assertIn("milliseconds", self.refusal({"switches.udp.srch_delay_ms": value}))

    def test_srch_delay_range(self):
        self.assertEqual(profiles.srch_delay_range(0), (0.0, 0.0))
        self.assertEqual(profiles.srch_delay_range(250), (250.0, 250.0))
        self.assertEqual(profiles.srch_delay_range([0, 10000]), (0.0, 10000.0))

    def test_round_timing_is_ltv3500pro_with_the_first_designs_timeline(self):
        base = profiles.flatten(profiles.resolve("ltv3500pro"))
        round_timing = profiles.flatten(profiles.resolve("round_timing"))
        changed = {path for path, value in round_timing.items() if base[path] != value}
        self.assertEqual(set(round_timing), set(base))
        self.assertEqual(
            changed,
            {path for path in changed if path.startswith(("timing.resume.", "timing.cold.", "timing.to_"))}
            | {"switches.power_off.dialog"},
        )
        timing = profiles.resolve("round_timing")["timing"]
        self.assertEqual(
            timing["resume"],
            {"network_s": 3, "notify_s": 3, "listen_s": 4, "accept_s": 4, "k01_after_s": 0, "picture_s": 5},
        )
        self.assertEqual(
            timing["cold"],
            {"network_s": 40, "notify_s": 40, "listen_s": 45, "accept_s": 45, "k01_after_s": 0, "picture_s": 30},
        )
        self.assertEqual((timing["to_standby"]["ports_close_s"], timing["to_standby"]["done_s"]), (0.5, 2))
        self.assertEqual((timing["to_off"]["ports_close_s"], timing["to_off"]["done_s"]), (1, 10))
        self.assertIs(profiles.resolve("round_timing")["switches"]["power_off.dialog"], False)
        self.assertNotIn("timing.resume.network_s", profiles.resolve("round_timing")["sources"])  # a set drops the mark

    def test_k01_late_is_ltv3500pro_with_4660_after_every_window_a_driver_waits_in(self):
        base = profiles.flatten(profiles.resolve("ltv3500pro"))
        late = profiles.flatten(profiles.resolve("k01_late"))
        changed = {path: value for path, value in late.items() if base[path] != value}
        self.assertEqual(changed, {"timing.resume.k01_after_s": 90, "timing.cold.k01_after_s": 90})
        timing = profiles.resolve("k01_late")["timing"]["resume"]
        self.assertEqual(timing["accept_s"] + timing["k01_after_s"], 132)  # 4660's first answer: past 120 s
        self.assertGreater(timing["accept_s"] + timing["k01_after_s"], 120)  # WAKE_WINDOW_MS, BOOT_WINDOW_MS
        self.assertLess(timing["accept_s"], 60)  # PJLink is up well inside them

    def test_other_brand_is_a_standard_class_2_projector_of_another_maker(self):
        fixed = profiles.flatten(profiles.resolve("fixed"))
        other = profiles.flatten(profiles.resolve("other_brand"))
        changed = {path: value for path, value in other.items() if fixed[path] != value}
        self.assertEqual(changed["identity.mac"], "00:00:5e:00:53:02")
        self.assertEqual(changed["switches.udp.srch_delay_ms"], [0, 10000])
        self.assertEqual(changed["switches.k01.enabled"], False)
        self.assertEqual(other["identity.clss"], "2")  # the specification's Class 2, as `fixed`
        self.assertNotEqual(other["identity.inf1"], fixed["identity.inf1"])
        self.assertNotIn("LTV", other["identity.inf2"])

    def test_imitator_passes_for_an_ltv_with_its_own_mac(self):
        base = profiles.flatten(profiles.resolve("ltv3500pro"))
        imitator = profiles.flatten(profiles.resolve("imitator"))
        self.assertEqual(
            {p: v for p, v in imitator.items() if base[p] != v},
            {"identity.mac": "00:00:5e:00:53:02", "switches.k01.enabled": False},
        )


if __name__ == "__main__":
    unittest.main()
