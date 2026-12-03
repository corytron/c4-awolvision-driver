"""Unit tests for tools/fakepj/model.py: the fake LTV-3500 Pro's pure state model (docs/fake-projector-design.md
§1 to §4 and §9.3, as amended by docs/research/08-firmware-reread.md, which wins where they differ).

ManualClock only: no sockets, no real time, no files but the fixture. The `ltv3500pro` profile is the firmware
as 08 read it; `fixed` and per-test `set`s give the other value of each switch.

Placeholders only: projector MAC 00:00:5e:00:53:01 (another unit 00:00:5e:00:53:02), controller 10.0.2.10,
password TEST-PASSWORD-NOT-REAL.

Run: python3 -m unittest tools.tests.test_fakepj_model -v
"""

import hashlib
import os
import sys
import unittest

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)

from fakepj import model, profiles  # noqa: E402

MAC = "00:00:5e:00:53:01"
MAC_UPPER = "00:00:5E:00:53:01"
OTHER_MAC = "00:00:5e:00:53:02"
CONTROLLER = "10.0.2.10"
PASSWORD = "TEST-PASSWORD-NOT-REAL"
WRONG = PASSWORD + "-WRONG"
NOTIFY = {"settings.notify_ip": CONTROLLER}
MALFORMED = "pjlink.malformed_with_password"  # the switch, apart from its values (the secrets scan)
# The first design's round timeline with no dialog, for the `fixed` profile (a profile `round_timing` is based on
# ltv3500pro): the tests of rules that only need a short power change.
ROUND = {
    "switches.power_off.dialog": False, "timing.to_standby.ports_close_s": 0.5, "timing.to_standby.done_s": 2,
    "timing.resume.network_s": 3, "timing.resume.notify_s": 3, "timing.resume.listen_s": 4,
    "timing.resume.accept_s": 4, "timing.resume.k01_after_s": 0, "timing.resume.picture_s": 5,
}  # fmt: skip
POWR1 = b"%2POWR=1\r"
SERVE = {"pjlink": "serve", "k01": "serve", "udp": "serve"}
SILENT = {"pjlink": "silent", "k01": "silent", "udp": "silent"}
REFUSED = {"pjlink": "refused", "k01": "refused", "udp": "silent"}
BACKLOG = {"pjlink": "backlog", "k01": "backlog", "udp": "silent"}
# The design's §3.2 mute rows, which 08 R1.2 found to be empty stubs (the model's mute:on and mute:off actions).
DESIGN_MUTE_ROWS = [
    {"id": "mute_on", "frame": "k01sQ001\r", "match": "exact", "action": "mute:on", "ack": "after", "mark": "FW"},
    {"id": "mute_off", "frame": "k01sQ000\r", "match": "exact", "action": "mute:off", "ack": "after", "mark": "FW"},
]


class Conn:
    """A stand-in for the server's per-connection object."""


def make(profile="round_timing", start=None, **overrides):
    clock = model.ManualClock()
    return model.Projector(profile, clock, start=start, overrides=overrides or None), clock


def make_set(overrides, profile="round_timing", start=None):
    clock = model.ManualClock()
    return model.Projector(profile, clock, start=start, overrides=overrides), clock


def design_mute_profile():
    """ltv3500pro with the design's mute rows in place of 08's stubs."""
    profile = profiles.resolve("ltv3500pro")
    profile["k01_table"] = [r for r in profile["k01_table"] if not r["id"].startswith("mute_")] + DESIGN_MUTE_ROWS
    return profile


def line(p, text, seed=None, conn=None):
    data = text.encode("latin-1") if isinstance(text, str) else text
    return p.pjlink_line(conn if conn is not None else Conn(), data, seed)


def reply(p, text, **kwargs):
    return line(p, text, **kwargs).reply


def chunk(p, data):
    return p.k01_chunk(Conn(), data.encode("latin-1") if isinstance(data, str) else data)


def advance(p, s):
    return p.event("advance", s=s)


def magic(mac=MAC):
    return b"\xff" * 6 + profiles.parse_mac(mac) * 16


def payloads(p):
    return [data for _dest, data in p.take_outbox()]


def digest(seed, password=PASSWORD):
    return hashlib.md5((seed + password).encode("utf-8")).hexdigest()


def authed(p, command, password=PASSWORD, upper=False):
    conn = Conn()
    greeting = p.pjlink_greeting(conn)
    text = digest(greeting.seed, password)
    return p.pjlink_line(conn, ((text.upper() if upper else text) + command).encode("latin-1"), greeting.seed)


def to_standby(p):
    p.key("power")
    advance(p, 2)
    assert p.power == "standby", p.power


class ClockTests(unittest.TestCase):
    def test_manual_clock(self):
        clock = model.ManualClock(5)
        self.assertEqual(clock.now(), 5.0)
        clock.advance(1.5)
        self.assertEqual(clock.now(), 6.5)
        with self.assertRaises(ValueError):
            clock.advance(-1)

    def test_scaled_clock(self):
        wall = [100.0]
        clock = model.ScaledClock(20, monotonic=lambda: wall[0])
        self.assertEqual(clock.now(), 0.0)
        wall[0] = 102.25
        self.assertEqual(clock.now(), 45.0)  # §7.3: a 45 s cold boot at --time-scale 20 takes 2.25 s
        clock.advance(10)
        self.assertEqual(clock.now(), 55.0)
        self.assertEqual(clock.real_s(45), 2.25)
        with self.assertRaises(ValueError):
            model.ScaledClock(0)

    def test_a_scaled_clock_drives_the_timeline(self):
        wall = [0.0]
        p = model.Projector("round_timing", model.ScaledClock(10, monotonic=lambda: wall[0]))
        p.key("power")
        wall[0] = 0.25
        self.assertEqual(p.state()["power"], "standby")


class StateTests(unittest.TestCase):
    def test_state_keys(self):
        p, _ = make()
        state = p.state()
        self.assertEqual(
            set(state),
            {
                "power", "phase", "ports", "source", "foreground", "laser", "avmt_stored", "volume", "muted",
                "muted_key", "muted_avmt", "host", "hosts", "picture_mode", "sdr_mode", "hdr_mode", "signal",
                "settings", "wol_armed", "identity", "keys", "profile", "switches", "clock_s",
            },
        )  # fmt: skip
        self.assertEqual(
            state["settings"],
            {
                "pjlink": True, "wol": True, "notify_ip": "", "notify_port": 4352, "name": "AWOL",
                "default_source": "last", "password_set": False,
            },
        )  # fmt: skip
        self.assertEqual(state["power"], "on")
        self.assertIsNone(state["phase"])
        self.assertEqual(state["ports"], SERVE)
        self.assertEqual((state["source"], state["foreground"], state["laser"]), ("hdmi1", "livetv", True))
        self.assertEqual((state["volume"], state["muted"], state["avmt_stored"]), (20, False, "11"))
        self.assertEqual((state["muted_key"], state["muted_avmt"]), (False, False))
        self.assertEqual((state["host"], state["hosts"]), ("10.0.2.160", ["10.0.2.160"]))  # ID4
        self.assertEqual(state["signal"]["hdmi1"], "3840 2160")
        self.assertEqual(state["profile"], "round_timing")
        self.assertEqual(state["switches"]["k01.wildcard"], "prefix")
        self.assertEqual(state["identity"]["mac"], MAC)
        self.assertEqual(state["keys"], [])
        self.assertEqual(state["clock_s"], 0.0)
        p.set("settings.password", PASSWORD)
        self.assertIs(p.state()["settings"]["password_set"], True)
        self.assertNotIn(PASSWORD, repr(p.state()))

    def test_get_paths(self):
        p, _ = make()
        self.assertEqual(p.get("ports.k01"), "serve")
        self.assertIs(p.get("settings.pjlink"), True)
        self.assertIs(p.get("switches.wol.from_off"), True)  # UNIT, 2026-12-03
        p.key("up")
        self.assertEqual(p.get("keys.0"), {"key": "up", "channel": "remote"})
        self.assertEqual(p.get("keys.0.channel"), "remote")
        for path in ("nonsense", "ports.vga", "keys.5", "switches.nope", "", None):
            with self.subTest(path=path):
                with self.assertRaises(ValueError):
                    p.get(path)

    def test_set(self):
        p, _ = make()
        p.set("settings.name", "Theatre")
        p.set("volume", 55)
        p.set("source", "other")
        p.set("signal.hdmi2", "1920 1080")
        p.set("identity.inf2", "LTV-2500")
        p.set("switches.k01.wildcard", "strict")
        p.set("timing.reply_ms", 0)
        self.assertEqual(reply(p, "%1NAME ?"), b"%1NAME=Theatre\r")
        self.assertEqual(p.volume, 55)
        self.assertEqual(p.get("signal.hdmi2"), "1920 1080")
        self.assertEqual(p.get("switches.k01.wildcard"), "strict")
        self.assertEqual(line(p, "%1NAME ?").delay_s, 0.0)
        for path, value in (
            ("volume", 101), ("source", "hdmi4"), ("settings.pjlink", "on"), ("power", "booting"),
            ("ports.k01", "x"), ("switches.k01.wildcard", "x"), ("phase", None), ("keys", []),
            ("identity.colour", "x"), ("foreground", "boot"),
        ):  # fmt: skip
            with self.subTest(path=path):
                with self.assertRaises(ValueError):
                    p.set(path, value)
        self.assertEqual(p.history[-1]["what"], "control")

    def test_actions_carry_seq_time_and_channel(self):
        p, clock = make()
        advance(p, 1)
        result = line(p, "%1AVMT 31")
        self.assertEqual(result.actions, ["laser:off", "mute:on", "avmt_store:31"])
        first = result.actions[0]
        self.assertIsInstance(first, str)
        self.assertEqual((first.channel, first.t_s), ("pjlink", 1.0))
        self.assertEqual([a.seq for a in result.actions], sorted(a.seq for a in result.actions))
        self.assertEqual(p.actions[-3:], result.actions)

    def test_the_seed_is_deterministic_per_projector(self):
        seeds = []
        for pj_id in ("pj1", "pj1", "pj2"):
            p, _ = make_set({"settings.password": PASSWORD})
            p = model.Projector(
                "ltv3500pro", model.ManualClock(), pj_id=pj_id, overrides={"settings.password": PASSWORD}
            )
            seeds.append(p.pjlink_greeting(Conn()).seed)
        self.assertEqual(seeds[0], seeds[1])
        self.assertNotEqual(seeds[0], seeds[2])

    def test_a_resolved_dict_or_a_name(self):
        p = model.Projector(profiles.resolve("fixed"), model.ManualClock())
        self.assertEqual(p.state()["profile"], "fixed")
        with self.assertRaises(ValueError):
            model.Projector("ltv3500pro", model.ManualClock(), start="booting")
        with self.assertRaises(ValueError):
            model.Projector("ltv3500pro", model.ManualClock(), overrides={"switches.nope": 1})

    def test_load_profile(self):
        p, _ = make()
        p.set("volume", 33)
        p.load_profile("other_model")
        self.assertEqual(reply(p, "%1INF2 ?"), b"%1INF2=LTV-2500\r")
        self.assertEqual(p.volume, 33)
        p.load_profile("fixed", overrides={"switches.pjlink.sessions": "one_line"})
        self.assertEqual(p.state()["profile"], "fixed")
        self.assertEqual(line(p, "%1NAME ?").close, "fin")


class PowerTests(unittest.TestCase):
    def test_pw1_start_states(self):
        for start, ports in (("on", SERVE), ("standby", SILENT), ("off", SILENT)):
            with self.subTest(start=start):
                p, _ = make(start=start)
                self.assertEqual((p.state()["power"], p.ports()), (start, ports))
                self.assertIn("test shortcut", p.history[0]["note"])
        p, _ = make_set({"start.power": "standby"})
        self.assertEqual(p.power, "standby")

    def test_pw2_the_remotes_standby_and_its_port_modes(self):
        p, clock = make()
        self.assertEqual(p.key("power"), ["power:standby_key"])
        self.assertEqual(p.keys, [{"key": "power", "channel": "remote"}])
        self.assertEqual((p.power, p.state()["phase"]["kind"]), ("shutting_down", "to_standby"))
        self.assertEqual(p.ports(), SERVE)
        advance(p, 0.5)
        self.assertEqual(p.ports(), REFUSED)
        self.assertEqual(p.state()["phase"]["step"], "ports_close")
        self.assertEqual(p.state()["phase"]["next_s"], 2.0)
        advance(p, 1.5)
        self.assertEqual((p.power, p.ports(), p.state()["phase"]), ("standby", SILENT, None))
        p, _ = make_set({"switches.standby.ports": "refused"})
        to_standby(p)
        self.assertEqual(p.ports(), REFUSED)

    def test_pw2_through_4660s_power_off(self):
        p, _ = make()
        result = chunk(p, "k01s`000\r")
        self.assertEqual((result.reply, result.row, result.order), (b"k01y\r", "power_off", "reply_first"))
        self.assertEqual(result.actions, ["power:standby_key"])
        self.assertEqual(p.keys, [{"key": "power", "channel": "k01"}])
        self.assertEqual(p.state()["phase"]["kind"], "to_standby")

    def test_pw3_full_shutdown(self):
        p, clock = make()
        result = line(p, "%1POWR 0")
        self.assertEqual(
            (result.reply, result.order, result.actions), (b"%1POWR=OK\r", "reply_first", ["power:shutdown"])
        )
        self.assertEqual(p.state()["phase"]["kind"], "to_off")
        advance(p, 0.9)
        self.assertEqual(p.ports(), SERVE)
        advance(p, 0.1)
        self.assertEqual(p.ports(), REFUSED)
        advance(p, 9)
        self.assertEqual((p.power, p.ports()), ("off", SILENT))
        self.assertNotIn("power:standby_key", p.actions)
        p, _ = make_set({"switches.off.ports": "refused"})
        line(p, "%1POWR 0")
        advance(p, 10)
        self.assertEqual(p.ports(), REFUSED)

    def test_pw3_a_second_power_off_while_going_down(self):
        p, _ = make()
        line(p, "%1POWR 0")
        result = line(p, "%1POWR 0")
        self.assertEqual((result.reply, result.actions), (b"%1POWR=OK\r", []))
        self.assertEqual(p.actions.count("power:shutdown"), 1)

    def test_pw4_resume_and_its_port_modes_at_every_step(self):
        p, clock = make_set({"timing.resume.accept_s": 4.5}, start="standby")
        self.assertEqual(p.key("power"), ["power:resume"])
        self.assertEqual((p.power, p.foreground, p.ports()), ("booting", "boot", SILENT))
        advance(p, 3)
        self.assertEqual(p.ports(), REFUSED)
        self.assertEqual(p.state()["phase"], {"kind": "resume", "step": "notify", "since_s": 0.0, "next_s": 4.0})
        advance(p, 1)
        self.assertEqual(p.ports(), BACKLOG)
        advance(p, 0.5)
        self.assertEqual(p.ports(), SERVE)
        self.assertEqual(p.power, "booting")
        self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=ERR3\r")  # PW6: the foreground is boot
        self.assertEqual(reply(p, "%1POWR ?"), b"%1POWR=1\r")  # PW7: answers as in on
        advance(p, 0.5)
        self.assertEqual((p.power, p.foreground, p.laser), ("on", "livetv", True))
        self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=31\r")

    def test_pw5_cold_boot_and_its_port_modes(self):
        p, clock = make(start="off")
        self.assertEqual(p.key("power"), ["power:cold_boot"])
        advance(p, 29)
        self.assertEqual((p.foreground, p.ports()), ("boot", SILENT))
        advance(p, 1)
        self.assertEqual((p.foreground, p.ports()), ("livetv", SILENT))  # the picture before the network
        advance(p, 10)
        self.assertEqual(p.ports(), REFUSED)
        advance(p, 4.9)
        self.assertEqual(p.power, "booting")
        advance(p, 0.1)
        self.assertEqual((p.power, p.ports()), ("on", SERVE))

    def test_pw5_a_magic_packet_from_off(self):
        p, _ = make_set({"switches.wol.from_off": False}, start="off")
        self.assertEqual(p.wol_in(magic()), ("ignored", "not from off"))
        p, _ = make(start="off")  # the default since 2026-12-03 (UNIT, C10)
        self.assertEqual(p.wol_in(magic()), ("woke", None))
        p, _ = make_set({"switches.wol.from_off": True}, start="off")
        self.assertEqual(p.wol_in(magic()), ("woke", None))
        self.assertEqual(p.actions[-1], "power:cold_boot")
        self.assertEqual(p.actions[-1].channel, "wol")

    def test_pw6_default_source(self):
        cases = {
            "last": ("hdmi1", "livetv"),
            "home": ("hdmi1", "home"),
            "av": ("av", "livetv"),
            "hdmi2": ("hdmi2", "livetv"),
        }
        for default, (source, front) in cases.items():
            for start in ("standby", "off"):
                with self.subTest(default=default, start=start):
                    p, _ = make_set({"settings.default_source": default}, start=start)
                    p.key("power")
                    advance(p, 45)
                    self.assertEqual((p.power, p.source, p.foreground), ("on", source, front))

    def test_pw7_transitions_ignore_power_requests(self):
        p, _ = make(start="standby")
        p.key("power")
        self.assertEqual(p.key("power"), [])
        self.assertEqual(p.wol_in(magic()), ("ignored", "in a transition"))
        self.assertEqual(p.state()["phase"]["kind"], "resume")
        p, _ = make()
        p.key("power")
        self.assertEqual(p.key("power"), [])
        self.assertEqual(p.keys, [{"key": "power", "channel": "remote"}])

    def test_pw8_mains(self):
        for start in ("on", "standby", "off"):
            with self.subTest(start=start):
                p, _ = make(start=start)
                p.event("mains_off")
                self.assertEqual((p.power, p.ports(), p.state()["phase"]), ("mains_off", SILENT, None))
                self.assertEqual(p.wol_in(magic()), ("ignored", "mains off"))
                self.assertEqual(p.key("power"), [])
                p.event("mains_on")
                self.assertEqual(p.power, "off")
        p, _ = make()
        line(p, "%1POWR 0")
        p.event("mains_off")
        advance(p, 20)
        self.assertEqual(p.power, "mains_off")
        p, _ = make_set({"switches.mains.after": "boot"})
        p.event("mains_off")
        self.assertEqual(p.event("mains_on"), ["power:cold_boot"])
        self.assertEqual(p.state()["phase"]["kind"], "cold")
        advance(p, 45)
        self.assertEqual(p.power, "on")
        p.event("mains_on")  # the mains are on already: nothing
        self.assertEqual(p.power, "on")

    def test_pw9_firmware_update_with_reset(self):
        p, clock = make_set(NOTIFY)
        p.set("settings.password", PASSWORD)
        p.event("firmware_update", sver="V1.00.1B.20260101")
        self.assertEqual(p.state()["phase"]["kind"], "to_off")
        advance(p, 10)
        self.assertEqual((p.power, p.ports(), p.state()["phase"]["kind"]), ("updating", SILENT, "update"))
        advance(p, 119.9)
        self.assertEqual(p.power, "updating")
        advance(p, 0.1)
        self.assertEqual((p.power, p.state()["phase"]["kind"]), ("booting", "cold"))
        self.assertEqual(p.identity["sver"], "V1.00.1B.20260101")
        self.assertEqual(p.settings["pjlink"], False)  # ST7: as the boot starts
        self.assertEqual(p.settings["password"], "")
        self.assertIs(p.wol_armed, False)
        advance(p, 40)
        self.assertIs(p.wol_armed, True)  # ST3: the 4660 app re-arms at the network-up
        advance(p, 5)
        self.assertEqual(p.power, "on")
        self.assertEqual(p.ports(), {"pjlink": "refused", "k01": "serve", "udp": "silent"})
        self.assertEqual(p.get("identity.sver"), "V1.00.1B.20260101")
        self.assertEqual(p.avmt_stored, "11")

    def test_pw9_firmware_update_without_reset(self):
        p, _ = make()
        line(p, "%1AVMT 31")
        p.event("firmware_update", sver="V1.00.1B.20260101", reset=False)
        advance(p, 175)
        self.assertEqual(p.power, "on")
        self.assertEqual(p.settings["pjlink"], True)
        self.assertEqual(reply(p, "%2SVER ?"), b"%2SVER=V1.00.1B.20260101\r")
        self.assertEqual(p.avmt_stored, "31")  # 08 R2.3: the PJLink database survives the reboot

    def test_pw10_factory_reset(self):
        p, clock = make()
        line(p, "%1AVMT 31")
        p.set("settings.name", "Theatre")
        p.set("volume", 70)
        p.set("picture_mode", 4)
        p.event("factory_reset")
        self.assertEqual(p.settings["name"], "AWOL")
        self.assertEqual((p.settings["pjlink"], p.settings["wol"], p.volume, p.picture_mode), (False, False, 20, 0))
        self.assertEqual((p.avmt_stored, p.wol_armed), ("11", False))
        self.assertEqual(p.ports()["pjlink"], "refused")
        self.assertEqual(p.state()["phase"]["kind"], "to_off")
        advance(p, 10)
        self.assertEqual(p.state()["phase"]["kind"], "cold")
        advance(p, 45)
        self.assertEqual((p.power, p.ports()), ("on", {"pjlink": "refused", "k01": "serve", "udp": "silent"}))

    def test_pw9_and_pw10_need_the_projector_on(self):
        p, _ = make(start="standby")
        for name in ("firmware_update", "factory_reset", "foreground"):
            with self.subTest(event=name):
                with self.assertRaises(ValueError):
                    p.event(name)

    def test_pw11_connectivity_change(self):
        p, clock = make_set(NOTIFY)
        p.set("settings.wol", False)
        p.event("connectivity_change", down_s=2)
        self.assertEqual(p.ports(), SILENT)
        advance(p, 1.9)
        self.assertEqual(p.ports(), SILENT)
        advance(p, 0.1)
        self.assertEqual(p.ports(), SERVE)
        self.assertIs(p.wol_armed, True)  # ST3: re-armed at the network-up
        self.assertEqual(payloads(p), [("%2LKUP=" + MAC_UPPER + "\r").encode()])  # 08 R2.4: POWR=1 once a process
        p.event("connectivity_change")
        advance(p, 2)
        self.assertEqual(len(payloads(p)), 1)
        p, _ = make_set(dict(NOTIFY, **{"switches.notify.powr_once_per_process": False}))
        p.event("connectivity_change", down_s=0)
        self.assertEqual(payloads(p), [b"%2POWR=1\r", ("%2LKUP=" + MAC_UPPER + "\r").encode()])

    def test_pw11_a_link_drop_in_standby_is_no_network_up(self):
        p, _ = make_set(NOTIFY, start="standby")
        p.event("connectivity_change", down_s=1)
        advance(p, 1)
        self.assertEqual(payloads(p), [])

    def test_pw12_direct_jump(self):
        p, _ = make_set(NOTIFY, start="standby")
        p.set("power", "on")
        self.assertEqual((p.power, p.ports(), payloads(p)), ("on", SERVE, []))
        p.key("power")
        p.set("power", "off")
        self.assertEqual((p.power, p.state()["phase"]), ("off", None))
        p.set("power", "mains_off")
        self.assertEqual(p.ports(), SILENT)

    def test_next_due(self):
        p, clock = make()
        self.assertIsNone(p.next_due())
        p.key("power")
        self.assertEqual(p.next_due(), 0.5)
        advance(p, 0.5)
        self.assertEqual(p.next_due(), 2.0)
        advance(p, 5)
        self.assertIsNone(p.next_due())
        p.event("connectivity_change", down_s=3)
        self.assertEqual(p.next_due(), 8.5)

    def test_advance_fires_what_falls_due_on_the_way(self):
        p, _ = make_set(NOTIFY, start="off")
        p.key("power")
        actions = advance(p, 100)
        self.assertEqual(actions, ["notify:%2POWR=1", "notify:%2LKUP=" + MAC_UPPER])
        self.assertEqual([a.t_s for a in actions], [40.0, 40.0])
        self.assertEqual(p.state()["clock_s"], 100.0)


class ModelFaultTests(unittest.TestCase):
    def test_boot_hang(self):
        p, clock = make_set(NOTIFY, start="off")
        p.model_fault("boot_hang")
        p.key("power")
        advance(p, 40)
        self.assertEqual(p.ports(), REFUSED)
        advance(p, 500)
        self.assertEqual((p.power, p.ports()), ("booting", REFUSED))
        self.assertEqual(len(payloads(p)), 2)  # notifications go out at network_s
        self.assertEqual(p.model_faults, {})  # one boot by default
        self.assertIn("boot_hang", [h["note"] for h in p.history if h["what"] == "transition"][-1])

    def test_slow_boot(self):
        p, clock = make(start="standby")
        p.model_fault("slow_boot", factor=3)
        p.key("power")
        advance(p, 14.9)
        self.assertEqual(p.power, "booting")
        advance(p, 0.1)
        self.assertEqual(p.power, "on")
        to_standby(p)
        p.key("power")
        advance(p, 5)
        self.assertEqual(p.power, "on")  # the next boot only

    def test_ui_busy(self):
        p, _ = make()
        p.model_fault("ui_busy", ms=2000, count=2)
        self.assertEqual(line(p, "%2RCNC 0").delay_s, 0.005 + 2.0)
        self.assertEqual(line(p, "%2RCNC 1").delay_s, 0.005 + 2.0)
        self.assertEqual(line(p, "%2RCNC 2").delay_s, 0.005 + 0.05)
        p.model_fault("ui_busy", ms=500)
        p.set("switches.k01.ack_before_effect", False)
        self.assertEqual(chunk(p, "k01sU000\r").delay_s, 0.005 + 0.5)
        self.assertEqual(p.clear_model_fault("ui_busy"), 1)
        self.assertEqual(p.clear_model_fault(), 0)

    def test_refusals(self):
        p, _ = make()
        for kind, params in (
            ("holder", {}),
            ("slow_boot", {"factor": 0}),
            ("ui_busy", {"speed": 1}),
            ("boot_hang", {"count": 0}),
        ):
            with self.subTest(kind=kind):
                with self.assertRaises(ValueError):
                    p.model_fault(kind, **params)
        record = p.model_fault("slow_boot", factor=2, count=3, server="model", id=7)
        self.assertEqual(record, {"factor": 2.0, "count": 3})


class WolTests(unittest.TestCase):
    def test_wl2_the_parser(self):
        packet = magic()
        self.assertEqual(model.magic_macs(packet), [profiles.parse_mac(MAC)])
        self.assertEqual(model.magic_macs(b"header" + packet + b"trailer"), [profiles.parse_mac(MAC)])
        self.assertEqual(model.magic_macs(packet + b"\x01\x02\x03\x04\x05\x06"), [profiles.parse_mac(MAC)])  # SecureOn
        self.assertEqual(model.magic_macs(b"\xff" + packet), [profiles.parse_mac(MAC)])  # seven FF bytes
        self.assertEqual(model.magic_macs(packet[:-1]), [])
        self.assertEqual(
            model.magic_macs(b"\xff" * 6 + profiles.parse_mac(MAC) * 15 + profiles.parse_mac(OTHER_MAC)), []
        )
        self.assertEqual(model.magic_macs(b""), [])

    def test_wl2_verdicts(self):
        p, _ = make(start="standby")
        self.assertEqual(p.wol_in(b"not a magic packet"), ("not_magic", None))
        self.assertEqual(p.wol_in(magic()[:50]), ("not_magic", None))
        self.assertEqual(p.wol_in(magic(OTHER_MAC)), ("other_mac", None))
        self.assertEqual(p.wol_in(b"x" * 10 + magic() + b"\x00" * 6), ("woke", None))

    def test_wl2_the_mac_in_either_letter_case(self):
        for mac in (MAC, MAC_UPPER, "00-00-5E-00-53-01"):
            with self.subTest(mac=mac):
                p, _ = make_set({"identity.mac": mac}, start="standby")
                self.assertEqual(p.wol_in(magic()), ("woke", None))
                p, _ = make(start="standby")
                self.assertEqual(p.wol_in(magic(mac)), ("woke", None))

    def projector_in(self, state, armed):
        overrides = {"switches.wol.from_off": True}
        if state in ("on", "standby", "off"):
            p, _ = make_set(overrides, start=state)
        elif state == "booting":
            p, _ = make_set(overrides, start="standby")
            p.key("power")
        elif state == "shutting_down":
            p, _ = make_set(overrides)
            p.key("power")
        elif state == "updating":
            p, _ = make_set(overrides)
            p.event("firmware_update", sver="V2")
            advance(p, 10)
        else:
            p, _ = make_set(overrides)
            p.event("mains_off")
        self.assertEqual(p.power, state)
        p.set("wol_armed", armed)
        return p

    def test_wl3_every_state_armed_and_not(self):
        expected = {
            "on": ("ignored", "already on"),
            "booting": ("ignored", "in a transition"),
            "shutting_down": ("ignored", "in a transition"),
            "updating": ("ignored", "in a transition"),
            "standby": ("woke", None),
            "off": ("woke", None),
            "mains_off": ("ignored", "mains off"),
        }
        for state, verdict in expected.items():
            with self.subTest(state=state, armed=True):
                self.assertEqual(self.projector_in(state, True).wol_in(magic()), verdict)
            with self.subTest(state=state, armed=False):
                unarmed = ("ignored", "mains off") if state == "mains_off" else ("ignored", "not armed")
                self.assertEqual(self.projector_in(state, False).wol_in(magic()), unarmed)

    def test_wl3_from_standby_switched_off(self):
        p, _ = make_set({"switches.wol.from_standby": False}, start="standby")
        self.assertEqual(p.wol_in(magic()), ("ignored", "not from standby"))

    def test_wl5_a_burst_starts_one_boot(self):
        p, _ = make(start="standby")
        verdicts = [p.wol_in(magic()).verdict for _ in range(5)]
        self.assertEqual(verdicts, ["woke"] + ["ignored"] * 4)
        self.assertEqual(p.actions.count("power:resume"), 1)

    def test_st3_rearm_both_ways(self):
        p, _ = make_set({"settings.wol": False})
        self.assertIs(p.wol_armed, True)  # as if booted before the run, the 4660 app re-armed it
        p.set("settings.wol", False)
        self.assertIs(p.wol_armed, False)
        to_standby(p)
        self.assertEqual(p.wol_in(magic()), ("ignored", "not armed"))
        p.set("power", "on")
        p.event("connectivity_change", down_s=0)
        self.assertIs(p.wol_armed, True)
        p, _ = make_set({"settings.wol": False, "switches.wol.rearm_at_network_up": False})
        self.assertIs(p.wol_armed, False)
        p.event("connectivity_change", down_s=0)
        self.assertIs(p.wol_armed, False)
        p.set("settings.wol", True)
        self.assertIs(p.wol_armed, True)

    def test_st3_no_4660_app_no_rearm(self):
        p, _ = make_set({"settings.wol": False}, profile="other_line")
        self.assertIs(p.wol_armed, False)


class PjlinkTests(unittest.TestCase):
    """§2.4's commands as 08 R2.2 read them (ltv3500pro: pjlink.reply_class firmware, header loose)."""

    def test_the_greeting(self):
        p, _ = make()
        self.assertEqual(p.pjlink_greeting(Conn()), (b"PJLINK 0 \r", None, None))

    def test_powr(self):
        p, _ = make()
        self.assertEqual(reply(p, "%1POWR ?"), b"%1POWR=1\r")
        self.assertEqual(reply(p, "%2POWR ?"), b"%2POWR=1\r")
        self.assertEqual(reply(p, "%9POWR ?"), b"%2POWR=1\r")
        result = line(p, "%1POWR 1")
        self.assertEqual((result.reply, result.actions, p.power), (b"%1POWR=OK\r", ["power:store_1"], "on"))
        self.assertEqual(line(p, "%2POWR 21").actions, ["power:store_1"])  # only the last character counts
        result = line(p, "%1POWR 2")
        self.assertEqual((result.reply, result.close, result.verdict), (None, "fin", "undescribed"))
        self.assertEqual(p.power, "on")
        result = line(p, "%1POWR 10")
        self.assertEqual((result.reply, result.actions), (b"%1POWR=OK\r", ["power:shutdown"]))

    def test_inpt(self):
        p, _ = make()
        for code, source in (("32", "hdmi2"), ("33", "hdmi3"), ("34", "av"), ("31", "hdmi1")):
            with self.subTest(code=code):
                result = line(p, "%1INPT " + code)
                self.assertEqual((result.reply, result.order), (b"%1INPT=OK\r", "reply_first"))
                self.assertEqual(result.actions, ["source:" + source])
                self.assertEqual(reply(p, "%1INPT ?"), ("%1INPT=" + code + "\r").encode())
                self.assertEqual(reply(p, "%2INPT ?"), ("%2INPT=" + code + "\r").encode())
        self.assertEqual(reply(p, "%2INPT 33"), b"%2INPT=OK\r")
        line(p, "%1INPT 33")
        result = line(p, "%1INPT 35")  # 08 R2.2: a valid-looking unknown pair selects HDMI 1
        self.assertEqual((result.reply, result.actions, p.source), (b"%1INPT=OK\r", ["source:hdmi1"], "hdmi1"))
        self.assertEqual(reply(p, "%2INPT 6Z"), b"%2INPT=OK\r")
        for text in ("%1INPT 3A", "%1INPT 71", "%1INPT 30", "%1INPT 3", "%1INPT 311", "%2INPT 3a"):
            with self.subTest(text=text):
                result = line(p, text)
                self.assertEqual((result.reply, result.verdict, result.actions), (None, "undescribed", []))
        self.assertEqual(reply(p, "%1INPT 3?"), b"%1INPT=31\r")  # any line ending in ? is the query

    def test_inpt_query_for_each_foreground(self):
        p, _ = make()
        self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=31\r")
        p.set("source", "other")
        self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=0\r")
        p.set("source", "hdmi2")
        for front in ("home", "settings", "app"):
            with self.subTest(front=front):
                p.set("foreground", front)
                self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=ERR3\r")
                self.assertEqual(reply(p, "%2INPT ?"), b"%2INPT=ERR3\r")

    def test_inst_echoes_the_class_character(self):
        p, _ = make()
        self.assertEqual(reply(p, "%1INST ?"), b"%1INST=31 32 33 34\r")
        self.assertEqual(reply(p, "%2INST ?"), b"%2INST=31 32 33 34\r")
        self.assertEqual(reply(p, "%xINST ?"), b"%xINST=31 32 33 34\r")

    def test_the_identity_queries_and_their_fixed_classes(self):
        p, _ = make()
        cases = {
            "NAME": b"%1NAME=AWOL\r",
            "INF1": b"%1INF1=AWOL VISION\r",
            "INF2": b"%1INF2=LTV-3500Pro\r",
            "INFO": b"%1INFO=Tri-Chroma Laser\r",
            "CLSS": b"%1CLSS=CLASS2\r",
            "SVER": b"%2SVER=V1.00.1A.20250506\r",
            "RRES": b"%2RRES=3840 2160\r",
            "IRES": b"%2IRES=3840 2160\r",
        }
        for command, expected in cases.items():
            for cls in "12":
                with self.subTest(command=command, cls=cls):
                    self.assertEqual(reply(p, "%" + cls + command + " ?"), expected)
                    self.assertEqual(reply(p, "%" + cls + command + " whatever"), expected)  # parameter ignored

    def test_ires_without_a_signal_or_with_android_in_front(self):
        p, _ = make()
        line(p, "%1INPT 32")
        self.assertEqual(reply(p, "%2IRES ?"), b"%2IRES=null\r")  # UNIT, C4: null on a screen with no signal
        p.event("signal", source="hdmi2", timing="1920 1080")
        self.assertEqual(reply(p, "%2IRES ?"), b"%2IRES=1920 1080\r")
        p.set("foreground", "home")
        self.assertEqual(reply(p, "%2IRES ?"), b"%2IRES=null\r")
        p, _ = make_set({"switches.pjlink.ires_unavailable": "-"})
        p.set("signal.hdmi1", "")
        self.assertEqual(reply(p, "%2IRES ?"), b"%2IRES=-\r")

    def test_avmt(self):
        p, _ = make()
        self.assertEqual(reply(p, "%1AVMT ?"), b"%1AVMT=11\r")  # 08 R2.3: a fresh database
        cases = {
            "11": (False, False, ["laser:off", "avmt_store:11"]),
            "10": (True, False, ["laser:on", "avmt_store:10"]),
            "21": (True, True, ["mute:on", "avmt_store:21"]),
            "20": (True, False, ["mute:off", "avmt_store:20"]),
            "31": (False, True, ["laser:off", "mute:on", "avmt_store:31"]),
            "30": (True, False, ["laser:on", "mute:off", "avmt_store:30"]),
        }
        for code, (laser, muted, actions) in cases.items():
            with self.subTest(code=code):
                result = line(p, "%2AVMT " + code)
                self.assertEqual((result.reply, result.order, result.actions), (b"%1AVMT=OK\r", "reply_first", actions))
                self.assertEqual((p.laser, p.muted), (laser, muted))
                self.assertEqual(reply(p, "%2AVMT ?"), ("%1AVMT=" + code + "\r").encode())
        for text in ("%1AVMT 12", "%1AVMT 41", "%1AVMT 1", "%1AVMT 100"):
            with self.subTest(text=text):
                self.assertEqual(line(p, text)[:2], (None, "fin"))
        self.assertEqual(p.avmt_stored, "30")

    def test_av4_the_stored_value_drifts_and_survives(self):
        p, _ = make()
        line(p, "%1AVMT 21")
        p.key("mute")
        self.assertIs(p.muted, False)
        self.assertEqual(reply(p, "%1AVMT ?"), b"%1AVMT=21\r")  # as received, whatever the remote did
        line(p, "%1AVMT 10")
        self.assertEqual(reply(p, "%1AVMT ?"), b"%1AVMT=10\r")  # never normalised to 30
        to_standby(p)
        p.key("power")
        advance(p, 5)
        self.assertEqual(reply(p, "%1AVMT ?"), b"%1AVMT=10\r")
        line(p, "%1POWR 0")
        advance(p, 10)
        p.key("power")
        advance(p, 45)
        self.assertEqual(reply(p, "%1AVMT ?"), b"%1AVMT=10\r")  # 08 R2.3: kept across a cold boot
        p.event("factory_reset")
        self.assertEqual(p.avmt_stored, "11")

    def test_svol_never_replies(self):
        p, _ = make()
        cases = (("%2SVOL 1", 21), ("%2SVOL 0", 20), ("%2SVOL ?", 19), ("%1SVOL 21", 20), ("%2SVOL x", 19))
        for text, volume in cases:
            with self.subTest(text=text):
                result = line(p, text)
                self.assertEqual((result.reply, result.close, result.verdict), (None, "fin", "ok"))
                self.assertEqual(p.volume, volume)
                self.assertEqual(result.actions, ["volume:%d" % volume])
        p.set("volume", 100)
        line(p, "%2SVOL 1")
        self.assertEqual(p.volume, 100)  # steps stop at the ends
        p.set("volume", 0)
        line(p, "%2SVOL 0")
        self.assertEqual(p.volume, 0)
        p, _ = make_set({"switches.pjlink.svol_reply": "ok"})
        self.assertEqual(reply(p, "%2SVOL 1"), b"%2SVOL=OK\r")

    def test_rcnc(self):
        p, _ = make()
        names = ["up", "down", "left", "right", "dpad_center", "back", "menu", "settings", "home"]
        for digit, name in enumerate(names):
            with self.subTest(digit=digit):
                result = line(p, "%2RCNC " + str(digit))
                self.assertEqual((result.reply, result.order), (b"%2RCNC=OK\r\r", "act_first"))
                self.assertEqual(result.delay_s, 0.005 + 0.05)  # PJ17: waits for the injection
                self.assertEqual(result.actions[0], "key:" + name)
                self.assertEqual(p.keys[-1], {"key": name, "channel": "pjlink"})
        self.assertEqual(reply(p, "%1RCNC 7"), b"%2RCNC=OK\r\r")  # always class 2
        self.assertEqual(line(p, "%2RCNC 45").actions[0], "key:dpad_center")  # only character 7 counts
        result = line(p, "%2RCNC 9")
        self.assertEqual((result.reply, result.verdict, result.actions), (b"%2RCNC=ERR2\r\r", "ok", []))
        for text in ("%2RCNC x", "%2RCNC ", "%2RCNC", "%2RCNC ?"):
            with self.subTest(text=text):
                self.assertEqual(line(p, text)[:2], (None, "fin"))

    def test_rcnc_effects(self):
        p, _ = make_set(NOTIFY)
        self.assertEqual(line(p, "%2RCNC 8").actions, ["key:home", "foreground:home"])
        self.assertEqual(line(p, "%2RCNC 7").actions, ["key:settings", "foreground:settings"])
        self.assertEqual(line(p, "%2RCNC 5").actions, ["key:back", "foreground:livetv", "notify:%2INPT=31"])
        self.assertEqual(line(p, "%2RCNC 5").actions, ["key:back"])  # back from LiveTV: nothing

    def test_the_class_digit_does_not_change_the_handler(self):
        p, _ = make()
        for cls in "0123456789A":
            with self.subTest(cls=cls):
                self.assertEqual(reply(p, "%" + cls + "NAME ?"), b"%1NAME=AWOL\r")
                self.assertEqual(line(p, "%" + cls + "SVOL 1").actions[0][:7], "volume:")

    def test_reply_class_each_way(self):
        expectations = {
            "firmware": {"%2POWR ?": b"%2POWR=1\r", "%1INPT 32": b"%1INPT=OK\r", "%2NAME ?": b"%1NAME=AWOL\r",
                         "%1SVER ?": b"%2SVER=V1.00.1A.20250506\r", "%1RCNC 0": b"%2RCNC=OK\r"},
            "research": {"%2POWR ?": b"%1POWR=1\r", "%1INPT 32": b"%2INPT=OK\r", "%2NAME ?": b"%2NAME=AWOL\r",
                         "%1SVER ?": b"%1SVER=V1.00.1A.20250506\r", "%1RCNC 0": b"%2RCNC=OK\r"},
            "echo": {"%2POWR ?": b"%2POWR=1\r", "%1INPT 32": b"%1INPT=OK\r", "%2NAME ?": b"%2NAME=AWOL\r",
                     "%1SVER ?": b"%1SVER=V1.00.1A.20250506\r", "%1RCNC 0": b"%1RCNC=OK\r"},
        }  # fmt: skip
        for mode, cases in expectations.items():
            p, _ = make_set({"switches.pjlink.reply_class": mode, "switches.pjlink.rcnc_terminator": "\r"})
            for text, expected in cases.items():
                with self.subTest(mode=mode, text=text):
                    self.assertEqual(reply(p, text), expected)

    def test_the_designs_parameters_under_research_and_echo(self):
        p, _ = make_set({"switches.pjlink.reply_class": "research", "switches.pjlink.header": "strict"})
        self.assertEqual(reply(p, "%1INPT 32"), b"%2INPT=OK\r")
        self.assertEqual(line(p, "%1INPT 32").order, "act_first")
        self.assertEqual(reply(p, "%1AVMT 11"), b"%1AVMT=OK\r")
        self.assertEqual(line(p, "%1AVMT 10").order, "act_first")
        for text in ("%1INPT 35", "%1POWR 2", "%1POWR 21", "%2SVOL 2", "%1NAME x", "%1CLSS 1", "%1AVMT 12"):
            with self.subTest(text=text):
                self.assertEqual(line(p, text)[:2], (None, "fin"))
        self.assertEqual(reply(p, "%2RCNC x"), b"%2RCNC=ERR2\r\r")  # the design: anything else at character 7

    def test_pj14_unimplemented_commands_get_nothing(self):
        p, _ = make()
        for command in (
            "LAMP ?",
            "ERST ?",
            "FREZ ?",
            "FILT ?",
            "INNM ?31",
            "SNUM ?",
            "MVOL ?",
            "RLMP ?",
            "RFIL ?",
            "ZZZZ ?",
        ):
            for cls in "12":
                with self.subTest(command=command, cls=cls):
                    result = line(p, "%" + cls + command)
                    self.assertEqual((result.reply, result.close, result.verdict), (None, "fin", "unknown"))
                    self.assertEqual(result.cmd, command)

    def test_pj15_undescribed_both_ways(self):
        cases = {
            "%1POWR 2": b"%1POWR=ERR2\r",
            "%1INPT 71": b"%1INPT=ERR2\r",
            "%1AVMT 12": b"%1AVMT=ERR2\r",
            "%2RCNC x": b"%2RCNC=ERR2\r\r",
        }
        for mode in ("close", "err2"):
            p, _ = make_set({"switches.pjlink.undescribed_param": mode})
            for text, err2 in cases.items():
                with self.subTest(mode=mode, text=text):
                    result = line(p, text)
                    self.assertEqual(result.verdict, "undescribed")
                    self.assertEqual(result.reply, None if mode == "close" else err2)
                    self.assertEqual(result.close, "fin")

    def test_command_case_both_ways(self):
        p, _ = make()
        self.assertEqual(line(p, "%1name ?")[:2], (None, "fin"))
        self.assertEqual(line(p, "%1name ?").verdict, "unknown")
        p, _ = make_set({"switches.pjlink.command_case": "insensitive"})
        self.assertEqual(reply(p, "%1name ?"), b"%1NAME=AWOL\r")
        self.assertEqual(line(p, "%1powr ?").cmd, "POWR ?")

    def test_header_both_ways(self):
        loose, _ = make()
        strict, _ = make_set({"switches.pjlink.header": "strict"})
        cases = {
            "%1NAME ?": (b"%1NAME=AWOL\r", b"%1NAME=AWOL\r"),
            "xx%1NAME ?": (b"%1NAME=AWOL\r", None),  # 08 R2.1: text before the first % dropped
            "%XNAME ?": (b"%1NAME=AWOL\r", None),  # the class character not checked
            "%1NAME?": (b"%1NAME=AWOL\r", b"%1NAME=AWOL\r"),  # the separator not checked
            "#1NAME ?": (None, None),
            "PJLINK 2": (None, None),
            "%1NAME": (None, b"%1NAME=AWOL\r"),  # loose: 7 characters at least; strict: 6
            "%1NAM": (None, None),
            "": (None, None),
        }
        for text, (from_loose, from_strict) in cases.items():
            with self.subTest(text=text):
                self.assertEqual(reply(loose, text), from_loose)
                self.assertEqual(reply(strict, text), from_strict)
        self.assertEqual(line(loose, "#1NAME ?").verdict, "unknown")

    def test_a_line_as_text_or_bytes(self):
        p, _ = make()
        self.assertEqual(p.pjlink_line(Conn(), "%1NAME ?", None).reply, b"%1NAME=AWOL\r")
        self.assertEqual(p.pjlink_line(Conn(), bytearray(b"%1NAME ?"), None).reply, b"%1NAME=AWOL\r")

    def test_delay_and_order(self):
        p, _ = make()
        result = line(p, "%1NAME ?")
        self.assertEqual(
            (result.delay_s, result.order, result.cmd, result.verdict), (0.005, "act_first", "NAME ?", "ok")
        )


class PasswordTests(unittest.TestCase):
    def test_pj10_the_greeting(self):
        p, _ = make_set({"settings.password": PASSWORD})
        greeting = p.pjlink_greeting(Conn())
        self.assertRegex(greeting.data.decode(), r"^PJLINK 1 [0-9a-f]{8}\r$")  # no space after the seed
        self.assertEqual(greeting.data, ("PJLINK 1 " + greeting.seed + "\r").encode())
        self.assertIsNone(greeting.auth_timeout_s)  # 08 R2.1: the timer never runs
        self.assertNotEqual(greeting.seed, p.pjlink_greeting(Conn()).seed)  # a new seed per connection
        p, _ = make_set({"settings.password": PASSWORD, "switches.pjlink.seed_case": "upper"})
        self.assertRegex(p.pjlink_greeting(Conn()).data.decode(), r"^PJLINK 1 [0-9A-F]{8}\r$")
        p, _ = make_set({"settings.password": PASSWORD}, profile="fixed")
        self.assertEqual(p.pjlink_greeting(Conn()).auth_timeout_s, 30.0)

    def test_the_digest(self):
        p, _ = make_set({"settings.password": PASSWORD})
        self.assertEqual(authed(p, "%1NAME ?").reply, b"%1NAME=AWOL\r")
        self.assertEqual(authed(p, "%1NAME ?", upper=True).reply, b"%1NAME=AWOL\r")
        result = authed(p, "%1NAME ?", WRONG)
        self.assertEqual(
            (result.reply, result.close, result.verdict, result.cmd), (b"PJLINK ERRA\r", "fin", "auth_failed", None)
        )
        conn = Conn()
        seed = p.pjlink_greeting(conn).seed
        self.assertEqual(p.pjlink_line(conn, digest(seed)[:20].encode() + b"%1NAME ?", seed).reply, b"PJLINK ERRA\r")
        conn = Conn()
        seed = p.pjlink_greeting(conn).seed
        self.assertEqual(p.pjlink_line(conn, b"%1NAME ?", seed).reply, b"PJLINK ERRA\r")  # an empty digest

    def test_st2_the_password_of_the_greeting_counts(self):
        p, _ = make_set({"settings.password": PASSWORD})
        conn = Conn()
        seed = p.pjlink_greeting(conn).seed
        p.set("settings.password", "")
        self.assertEqual(p.pjlink_line(conn, (digest(seed) + "%1NAME ?").encode(), seed).reply, b"%1NAME=AWOL\r")
        self.assertEqual(p.pjlink_greeting(Conn()).seed, None)

    def test_a_conn_that_takes_no_attribute(self):
        p, _ = make_set({"settings.password": PASSWORD})
        for conn in ("p1", 7, object()):
            with self.subTest(conn=conn):
                seed = p.pjlink_greeting(conn).seed
                self.assertEqual(
                    p.pjlink_line(conn, (digest(seed) + "%1NAME ?").encode(), seed).reply, b"%1NAME=AWOL\r"
                )

    def test_a_line_with_no_percent_kills_the_server(self):
        p, clock = make_set(dict(NOTIFY, **{"settings.password": PASSWORD}))
        conn = Conn()
        seed = p.pjlink_greeting(conn).seed
        result = p.pjlink_line(conn, digest(seed).encode(), seed)
        self.assertEqual((result.reply, result.close, result.verdict), (None, "fin", "server_died"))
        self.assertEqual(p.ports(), {"pjlink": "refused", "k01": "serve", "udp": "silent"})
        self.assertEqual(p.udp_in(b"%2SRCH", ("127.0.0.1", 5555)), [])
        self.assertEqual(line(p, "%1INPT 32").actions, ["source:hdmi2"])  # no server, no notification
        self.assertEqual(payloads(p), [])
        p.event("connectivity_change", down_s=1)
        advance(p, 1)
        self.assertEqual(p.ports(), SERVE)  # the service re-created: a new process
        self.assertEqual(payloads(p), [b"%2POWR=1\r", ("%2LKUP=" + MAC_UPPER + "\r").encode()])

    def test_a_line_with_no_percent_under_erra_or_strict(self):
        p, _ = make_set({"settings.password": PASSWORD, "switches." + MALFORMED: "erra"})
        conn = Conn()
        seed = p.pjlink_greeting(conn).seed
        self.assertEqual(p.pjlink_line(conn, digest(seed).encode(), seed).reply, b"PJLINK ERRA\r")
        self.assertEqual(p.ports(), SERVE)
        p, _ = make_set({"settings.password": PASSWORD, "switches.pjlink.header": "strict"})
        self.assertEqual(authed(p, "%1NAME ?").reply, b"%1NAME=AWOL\r")
        conn = Conn()
        seed = p.pjlink_greeting(conn).seed
        self.assertEqual(p.pjlink_line(conn, b"short", seed).reply, b"PJLINK ERRA\r")
        self.assertEqual(p.ports(), SERVE)


class FixedTests(unittest.TestCase):
    """§2.5: the spec-correct firmware."""

    def test_errors(self):
        p, _ = make(profile="fixed")
        self.assertEqual(line(p, "%1LAMP ?")[:2], (b"%1LAMP=ERR1\r", "keep"))
        self.assertEqual(line(p, "%2ZZZZ ?")[:2], (b"%2ZZZZ=ERR1\r", "keep"))
        self.assertEqual(line(p, "%1INPT 35")[:2], (b"%1INPT=ERR2\r", "keep"))
        self.assertEqual(reply(p, "%2POWR 2"), b"%2POWR=ERR2\r")
        self.assertEqual(reply(p, "%1NAME x"), b"%1NAME=ERR2\r")
        self.assertEqual(line(p, "#1NAME ?")[:2], (None, "keep"))
        p.set("foreground", "home")
        self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=ERR3\r")

    def test_identity_and_classes(self):
        p, _ = make(profile="fixed")
        self.assertEqual(reply(p, "%1CLSS ?"), b"%1CLSS=2\r")
        self.assertEqual(reply(p, "%2NAME ?"), b"%2NAME=AWOL\r")
        self.assertEqual(reply(p, "%1RCNC 0"), b"%1RCNC=OK\r")
        self.assertEqual(reply(p, "%2SVOL 1"), b"%2SVOL=OK\r")
        self.assertEqual(reply(p, "%1AVMT ?"), b"%1AVMT=30\r")

    def test_powr_query_follows_the_state(self):
        p, clock = make_set(ROUND, profile="fixed")
        self.assertEqual(reply(p, "%1POWR ?"), b"%1POWR=1\r")
        p.key("power")
        self.assertEqual(reply(p, "%1POWR ?"), b"%1POWR=2\r")  # shutting down, the port still serving
        advance(p, 2)
        p.key("power")
        advance(p, 4)
        self.assertEqual(reply(p, "%1POWR ?"), b"%1POWR=3\r")  # booting, the port serving
        advance(p, 1)
        self.assertEqual(reply(p, "%1POWR ?"), b"%1POWR=1\r")

    def test_kept_sessions(self):
        p, _ = make(profile="fixed")
        conn = Conn()
        p.pjlink_greeting(conn)
        for text, expected in (("%1POWR ?", b"%1POWR=1\r"), ("%1NAME ?", b"%1NAME=AWOL\r")):
            result = p.pjlink_line(conn, text.encode(), None)
            self.assertEqual((result.reply, result.close), (expected, "keep"))

    def test_pj11_an_authenticated_session_and_a_failed_one(self):
        p, _ = make_set({"settings.password": PASSWORD}, profile="fixed")
        conn = Conn()
        seed = p.pjlink_greeting(conn).seed
        self.assertEqual(p.pjlink_line(conn, (digest(seed) + "%1POWR ?").encode(), seed)[:2], (b"%1POWR=1\r", "keep"))
        self.assertEqual(p.pjlink_line(conn, b"%1NAME ?", seed)[:2], (b"%1NAME=AWOL\r", "keep"))
        conn = Conn()
        seed = p.pjlink_greeting(conn).seed
        bad = ("0" * 32 + "%1POWR ?").encode()
        self.assertEqual(p.pjlink_line(conn, bad, seed)[:2], (b"PJLINK ERRA\r", "keep"))
        result = p.pjlink_line(conn, (digest(seed) + "%1POWR ?").encode(), seed)
        self.assertEqual((result.reply, result.close, result.verdict), (None, "keep", "auth_failed"))


class K01Tests(unittest.TestCase):
    """§3 as 08 R1.2 and R3 read the 4660 server."""

    def test_power_off_acks_first(self):
        p, _ = make()
        result = chunk(p, "k01s`000\r")
        self.assertEqual((result.reply, result.order, result.delay_s), (b"k01y\r", "reply_first", 0.005))

    def test_key202_sends_nothing_and_does_nothing_by_default(self):
        for frame, row in (("k01sA000\r", "key202_a"), ("k01sA001\r", "key202_b")):
            with self.subTest(row=row):
                p, _ = make()
                result = chunk(p, frame)
                self.assertEqual((result.reply, result.row, result.verdict), (None, row, "ok"))
                self.assertEqual(result.actions, ["key:key202"])
                self.assertEqual((p.keys, p.power), ([{"key": "key202", "channel": "k01"}], "on"))

    def test_key202_values(self):
        for value in ("standby", "toggle"):
            with self.subTest(value=value):
                p, _ = make_set({"switches.k01.key202": value})
                self.assertEqual(chunk(p, "k01sA000\r").actions, ["key:key202", "power:standby_key"])
                self.assertEqual(p.state()["phase"]["kind"], "to_standby")

    def test_inputs(self):
        p, _ = make_set(NOTIFY)
        for frame, source in (
            ("k01sB024\r", "hdmi2"),
            ("k01sB034\r", "hdmi3"),
            ("k01sB001\r", "av"),
            ("k01sB014\r", "hdmi1"),
        ):
            with self.subTest(source=source):
                result = chunk(p, frame)
                self.assertEqual((result.reply, result.order), (b"k01y\r", "reply_first"))  # 08 R3.2
                self.assertEqual(result.actions, ["source:" + source, "notify:%2INPT=" + model.SOURCE_CODES[source]])
                self.assertEqual(p.source, source)
        self.assertEqual(chunk(p, "k01sB00A\r").actions, ["foreground:home"])
        self.assertEqual(p.foreground, "home")
        self.assertEqual(chunk(p, "k01sB014\r").actions, ["source:hdmi1", "foreground:livetv", "notify:%2INPT=31"])

    def test_keys(self):
        p, _ = make()
        for n, name in enumerate(["up", "down", "left", "right", "enter", "input", "menu", "back", "settings", "mute"]):
            with self.subTest(key=name):
                result = chunk(p, "k01sU00%d\r" % n)
                self.assertEqual((result.reply, result.row, result.order), (b"k01y\r", "key_" + name, "reply_first"))
                self.assertEqual(result.actions[0], "key:" + name)
                self.assertEqual(p.keys[-1], {"key": name, "channel": "k01"})
        self.assertIs(p.muted, True)  # U009 toggles
        chunk(p, "k01sU009\r")
        self.assertIs(p.muted, False)

    def test_volume_steps_win_over_the_wildcard(self):
        p, _ = make()
        result = chunk(p, "k01sP201\r")
        self.assertEqual(
            (result.reply, result.row, result.actions), (b"k01y\r", "volume_up", ["key:vol_up", "volume:21"])
        )
        result = chunk(p, "k01sP200\r")
        self.assertEqual((result.row, result.actions), ("volume_down", ["key:vol_down", "volume:20"]))

    def test_the_stubs(self):
        """08 R1.2: absolute volume, mute on and off, and the picture-mode rows do nothing and send nothing."""
        p, _ = make()
        for frame, row in (
            ("k01sP050\r", "volume_set"), ("k01sP150\r", "volume_set"), ("k01sQ001\r", "mute_on"),
            ("k01sQ000\r", "mute_off"), ("k01sM@03\r", "picture_mode"), ("k01sM@12\r", "picture_mode"),
        ):  # fmt: skip
            with self.subTest(frame=frame):
                result = chunk(p, frame)
                self.assertEqual((result.reply, result.row, result.verdict, result.actions), (None, row, "ok", []))
        self.assertEqual((p.volume, p.muted, p.picture_mode), (20, False, 0))

    def test_the_designs_mute_rows(self):
        p = model.Projector(design_mute_profile(), model.ManualClock())
        self.assertEqual(chunk(p, "k01sQ001\r")[:1] + (chunk(p, "k01sQ001\r").actions,), (b"k01y\r", ["mute:on"]))
        self.assertEqual(chunk(p, "k01sQ000\r").actions, ["mute:off"])
        self.assertIs(p.get("muted"), False)

    def test_picture_modes(self):
        p, _ = make()
        result = chunk(p, "k01s\\005\r")
        self.assertEqual((result.reply, result.row, result.actions), (b"k01n\r", "sdr_mode", ["sdr_mode:5"]))
        self.assertEqual(p.sdr_mode, 5)  # NAK even on success
        result = chunk(p, "k01s]007\r")
        self.assertEqual((result.reply, result.row, result.actions, p.hdr_mode), (b"k01n\r", "hdr_mode", [], 0))

    def test_08_prefix_values(self):
        p, _ = make()
        for data, value in (
            ("k01s\\005", 5),
            ("k01s\\-05\r", -5),
            ("k01s\\abc\r", 0),
            ("k01s\\", 0),
            ("k01s\\12", 0),
            ("k01s\\+07\r", 7),
        ):
            with self.subTest(data=data):
                self.assertEqual(chunk(p, data).reply, b"k01n\r")
                self.assertEqual(p.sdr_mode, value)

    def test_two_frames_in_one_chunk_and_half_a_frame(self):
        for wildcard in ("prefix", "strict"):
            p, _ = make_set({"switches.k01.wildcard": wildcard})
            with self.subTest(wildcard=wildcard):
                self.assertEqual(chunk(p, "k01sU008\rk01sU007\r")[:3], (None, None, "unmatched"))
                self.assertEqual(chunk(p, "k01sU00")[:3], (None, None, "unmatched"))
                self.assertEqual(chunk(p, "k01sU004\r\n")[:3], (None, None, "unmatched"))
                self.assertEqual(chunk(p, "K01sU004\r")[:3], (None, None, "unmatched"))
                self.assertEqual(p.keys, [])
        p, _ = make()
        self.assertEqual(chunk(p, "k01sP201\rk01sP201\r")[:2], (None, "volume_set"))  # 08 R3.1: the stub
        self.assertEqual(p.volume, 20)
        p, _ = make_set({"switches.k01.wildcard": "strict"})
        self.assertEqual(chunk(p, "k01s\\005")[:3], (None, None, "unmatched"))
        self.assertEqual(chunk(p, "k01s\\0a5\r")[:3], (None, None, "unmatched"))
        self.assertEqual(chunk(p, "k01s\\005\r")[:2], (b"k01n\r", "sdr_mode"))

    def test_out_of_range_each_way(self):
        """k01.out_of_range: ignore (08's stubs), nak and clamp (the design's K6 range check)."""
        cases = {
            "nak": ((b"k01y\r", 50), (b"k01n\r", 50), (b"k01y\r", 7), (b"k01n\r", 7)),
            "clamp": ((b"k01y\r", 50), (b"k01y\r", 100), (b"k01y\r", 7), (b"k01y\r", 9)),
            "ignore": ((None, 20), (None, 20), (None, 0), (None, 0)),
        }
        for mode, (in_range, above, picture, picture_above) in cases.items():
            with self.subTest(mode=mode):
                p, _ = make_set({"switches.k01.out_of_range": mode})
                self.assertEqual((chunk(p, "k01sP050\r").reply, p.get("volume")), in_range)
                self.assertEqual((chunk(p, "k01sP150\r").reply, p.get("volume")), above)
                self.assertEqual((chunk(p, "k01sM@07\r").reply, p.get("picture_mode")), picture)
                self.assertEqual((chunk(p, "k01sM@12\r").reply, p.get("picture_mode")), picture_above)
        p, _ = make_set({"switches.k01.out_of_range": "nak"})
        self.assertEqual(chunk(p, "k01sP050\r").actions, ["volume:50"])
        self.assertEqual(chunk(p, "k01sP050\rk01sP060\r").reply, b"k01y\r")  # prefix: P050 + P060 sets 50
        self.assertEqual(chunk(p, "k01sP-01\r").reply, b"k01n\r")
        self.assertEqual(chunk(p, "k01sM@1A\r").reply, b"k01n\r")  # not two digits
        p, _ = make_set({"switches.k01.out_of_range": "clamp"})
        self.assertEqual((chunk(p, "k01sM@xx\r").reply, p.get("picture_mode")), (b"k01y\r", 0))
        p, _ = make_set({"switches.k01.out_of_range": "nak", "switches.k01.wildcard": "strict"})
        self.assertEqual(chunk(p, "k01sP050\rk01sP060\r").verdict, "unmatched")
        self.assertEqual(chunk(p, "k01sP05a\r").verdict, "unmatched")
        self.assertEqual(chunk(p, "k01sM@1A\r").reply, b"k01n\r")
        self.assertEqual(chunk(p, "k01sM@07").verdict, "unmatched")

    def test_ack_after_the_effect(self):
        p, _ = make_set({"switches.k01.ack_before_effect": False})
        result = chunk(p, "k01sU000\r")
        self.assertEqual((result.order, result.delay_s), ("act_first", 0.005 + 0.05))
        self.assertEqual(chunk(p, "k01sB024\r").order, "act_first")
        self.assertEqual(chunk(p, "k01s`000\r").order, "reply_first")  # Power_Off acks first regardless

    def test_queries_with_null_frames_are_never_answered(self):
        p, _ = make()
        for guess in ("k01sGetPower\r", "k01sX000\r", "Now ON\n"):
            with self.subTest(guess=guess):
                self.assertEqual(chunk(p, guess)[:3], (None, None, "unmatched"))

    def test_a_stand_in_query_is_answered_with_its_template(self):
        overrides = {
            "k01_queries.volume.frame": "TEST-ONLY-VOLUME\r",
            "k01_queries.volume.reply": "VOL {volume} MUTE {muted} {mac} {name} {source} {temperature}\n",
            "k01_queries.power.frame": "TEST-ONLY-POWER\r",
        }
        p, _ = make_set(overrides)
        result = chunk(p, "TEST-ONLY-VOLUME\r")
        self.assertEqual(
            (result.reply, result.row), (b"VOL 20 MUTE 0 00:00:5e:00:53:01 AWOL hdmi1 40\n", "query:volume")
        )
        self.assertEqual(chunk(p, "TEST-ONLY-POWER\r").reply, b"Now ON\n")
        p.set("switches.k01.query_ack", "before")
        self.assertEqual(chunk(p, "TEST-ONLY-POWER\r").reply, b"k01y\rNow ON\n")
        p.set("k01_queries.input.frame", "TEST-ONLY-INPUT\r")
        self.assertEqual(chunk(p, "TEST-ONLY-INPUT\r")[:2], (b"k01y\r", "query:input"))


class UdpTests(unittest.TestCase):
    def test_pu2_the_search(self):
        p, _ = make()
        expected = [(("127.0.0.1", 4352), ("%2ACKN=" + MAC_UPPER).encode(), 0.0)]  # 08 R2.4
        for data in (b"%2SRCH", b"%2SRCH\r", b"%2SRCH\n", b"xx%2SRCHyy"):
            with self.subTest(data=data):
                self.assertEqual(p.udp_in(data, ("127.0.0.1", 50123)), expected)

    def test_pu2_each_switch(self):
        p, _ = make_set(
            {
                "switches.udp.srch_reply_to": "source",
                "switches.udp.mac_case": "lower",
                "switches.udp.ackn_terminator": "\r",
                "switches.udp.srch_delay_ms": 250,
            }
        )
        self.assertEqual(
            p.udp_in(b"%2SRCH\r", ("127.0.0.1", 50123)),
            [(("127.0.0.1", 50123), b"%2ACKN=" + MAC.encode() + b"\r", 0.25)],
        )
        p, _ = make(profile="fixed")
        self.assertEqual(
            p.udp_in(b"%2SRCH\r", ("127.0.0.1", 50123)),
            [(("127.0.0.1", 50123), b"%2ACKN=" + MAC.encode() + b"\r", 0.0)],
        )

    def test_pu2_the_reply_to_the_notification_port(self):
        """For a run on loopback: 4352's stand-in is settings.notify_port, as for the notifications (ST4)."""
        p, _ = make_set({"switches.udp.srch_reply_to": "notify_port", "settings.notify_port": 41001})
        self.assertEqual(
            p.udp_in(b"%2SRCH\r", ("127.0.0.1", 50123)), [(("127.0.0.1", 41001), b"%2ACKN=" + MAC_UPPER.encode(), 0.0)]
        )

    def test_pu3_anything_else_is_ignored(self):
        p, _ = make()
        for data in (b"%1SRCH", b"%2ACKN=00:00:5e:00:53:01", b"%1POWR ?\r", b"", b"%2SRC"):
            with self.subTest(data=data):
                self.assertEqual(p.udp_in(data, ("127.0.0.1", 50123)), [])

    def test_nothing_in_standby_or_with_pjlink_off(self):
        p, _ = make(start="standby")
        self.assertEqual(p.udp_in(b"%2SRCH", ("127.0.0.1", 50123)), [])
        p, _ = make_set({"settings.pjlink": False})
        self.assertEqual(p.ports(), {"pjlink": "refused", "k01": "serve", "udp": "silent"})
        self.assertEqual(p.udp_in(b"%2SRCH", ("127.0.0.1", 50123)), [])
        p, _ = make()
        p.set("settings.pjlink", False)  # ST1: at once
        self.assertEqual(p.udp_in(b"%2SRCH", ("127.0.0.1", 50123)), [])


class NotifyTests(unittest.TestCase):
    LKUP = ("%2LKUP=" + MAC_UPPER + "\r").encode()

    def test_cold_boot(self):
        p, clock = make_set(dict(NOTIFY, **{"settings.notify_port": 41000}), start="off")
        p.key("power")
        advance(p, 39.9)
        self.assertEqual(p.take_outbox(), [])
        advance(p, 0.1)
        self.assertEqual(p.take_outbox(), [((CONTROLLER, 41000), b"%2POWR=1\r"), ((CONTROLLER, 41000), self.LKUP)])
        self.assertEqual(p.take_outbox(), [])

    def test_resume_both_values_of_at_resume_and_the_process(self):
        once = {"switches.notify.powr_at_resume": False}
        p, _ = make_set(dict(NOTIFY, **once))
        to_standby(p)
        p.wol_in(magic())
        advance(p, 5)
        self.assertEqual(payloads(p), [self.LKUP])  # 08 R2.4: POWR=1 once a process
        p, _ = make_set(NOTIFY)  # the default: UNIT, C12, a wake from standby sends both
        to_standby(p)
        p.wol_in(magic())
        advance(p, 5)
        self.assertEqual(payloads(p), [POWR1, self.LKUP])
        p, _ = make_set(dict(NOTIFY, **{"switches.notify.powr_once_per_process": False}))
        to_standby(p)
        p.wol_in(magic())
        advance(p, 5)
        self.assertEqual(payloads(p), [b"%2POWR=1\r", self.LKUP])
        p, _ = make_set(dict(NOTIFY, **{"switches.notify.at_resume": False}))
        to_standby(p)
        p.wol_in(magic())
        advance(p, 5)
        self.assertEqual(payloads(p), [])
        p, _ = make_set(dict(NOTIFY, **once, **{"switches.notify.lkup_each_network_up": False}))
        to_standby(p)
        p.wol_in(magic())
        advance(p, 5)
        self.assertEqual(payloads(p), [])  # this process sent its LKUP before the run

    def test_a_boots_power_on_source_is_a_change(self):
        p, _ = make_set(dict(NOTIFY, **{"settings.default_source": "hdmi2"}), start="standby")
        p.key("power")
        advance(p, 6)
        self.assertEqual(payloads(p), [POWR1, self.LKUP, b"%2INPT=32\r"])
        p, _ = make_set(dict(NOTIFY, **{"settings.default_source": "hdmi2"}), start="off")
        p.key("power")
        advance(p, 45)
        self.assertEqual(payloads(p), [b"%2POWR=1\r", self.LKUP])  # the picture came before the network
        p, _ = make_set(dict(NOTIFY, **{"settings.default_source": "hdmi1"}), start="standby")
        p.key("power")
        advance(p, 6)
        self.assertEqual(payloads(p), [POWR1, self.LKUP])  # the same source: no change

    def test_the_mac_case(self):
        p, _ = make_set(dict(NOTIFY, **{"switches.udp.mac_case": "lower"}), start="off")
        p.key("power")
        advance(p, 40)
        self.assertEqual(payloads(p), [b"%2POWR=1\r", ("%2LKUP=" + MAC + "\r").encode()])

    def test_a_source_change_by_each_channel(self):
        p, _ = make_set(NOTIFY)
        line(p, "%1INPT 32")
        chunk(p, "k01sB034\r")
        p.key("pick_av")
        p.key("pick_hdmi1")
        self.assertEqual(payloads(p), [b"%2INPT=32\r", b"%2INPT=33\r", b"%2INPT=34\r", b"%2INPT=31\r"])
        self.assertEqual(
            [a.channel for a in p.actions if a.startswith("notify:")], ["pjlink", "k01", "remote", "remote"]
        )

    def test_the_same_source(self):
        p, _ = make_set(NOTIFY)
        self.assertEqual(line(p, "%1INPT 31").actions, ["source:hdmi1"])
        self.assertEqual(payloads(p), [])
        p, _ = make_set(dict(NOTIFY, **{"switches.notify.inpt_same_source": True}))
        line(p, "%1INPT 31")
        self.assertEqual(payloads(p), [b"%2INPT=31\r"])

    def test_the_return_to_livetv(self):
        p, _ = make_set(NOTIFY)
        p.key("home")
        p.key("back")
        self.assertEqual(payloads(p), [b"%2INPT=31\r"])
        p.key("settings")
        line(p, "%1INPT 31")  # selecting the source from Android brings LiveTV back on it
        self.assertEqual(payloads(p), [b"%2INPT=31\r"])
        p, _ = make_set(dict(NOTIFY, **{"switches.notify.inpt_on_return": False}))
        p.key("home")
        p.key("back")
        self.assertEqual(payloads(p), [])

    def test_none_without_an_address_or_with_pjlink_off(self):
        p, _ = make(start="off")
        p.key("power")
        advance(p, 45)
        line(p, "%1INPT 32")
        self.assertEqual(payloads(p), [])
        self.assertNotIn("notify:%2INPT=32", p.actions)
        p, _ = make_set(dict(NOTIFY, **{"settings.pjlink": False}), start="off")
        p.key("power")
        advance(p, 45)
        chunk(p, "k01sB024\r")
        self.assertEqual(payloads(p), [])

    def test_input_notifications_need_a_boot_after_pjlink_is_switched_on(self):
        p, _ = make_set(dict(NOTIFY, **{"settings.pjlink": False}))
        p.set("settings.pjlink", True)
        line(p, "%1INPT 32")
        self.assertEqual(payloads(p), [])
        line(p, "%1POWR 0")
        advance(p, 10)
        p.key("power")
        advance(p, 45)
        payloads(p)
        line(p, "%1INPT 33")
        self.assertEqual(payloads(p), [b"%2INPT=33\r"])
        p, _ = make_set(
            dict(NOTIFY, **{"settings.pjlink": False, "switches.notify.inpt_needs_boot_after_enable": False})
        )
        p.set("settings.pjlink", True)
        line(p, "%1INPT 32")
        self.assertEqual(payloads(p), [b"%2INPT=32\r"])

    def test_never_powr_0(self):
        p, _ = make_set(NOTIFY)
        line(p, "%1POWR 0")
        p.key("power")
        advance(p, 60)
        p.key("power")
        advance(p, 60)
        p.event("factory_reset")
        advance(p, 60)
        sent = payloads(p)
        self.assertTrue(sent)
        self.assertNotIn(b"%2POWR=0\r", sent)
        self.assertFalse([data for data in sent if data.startswith(b"%2ERST")])

    def test_link_down_drops_them(self):
        p, _ = make_set(NOTIFY)
        p.event("connectivity_change", down_s=5)
        p.set("power", "on")
        self.assertEqual(line(p, "%1INPT 32").actions, ["source:hdmi2"])
        self.assertEqual(p.history[-1]["what"], "dropped")
        self.assertEqual(payloads(p), [])


class AvTests(unittest.TestCase):
    def test_av2_foregrounds(self):
        p, _ = make()
        self.assertEqual(p.key("home"), ["key:home", "foreground:home"])
        self.assertEqual(p.key("settings"), ["key:settings", "foreground:settings"])
        self.assertEqual(p.key("back"), ["key:back", "foreground:livetv"])
        self.assertEqual(p.event("foreground", app="a video app"), ["foreground:app"])
        self.assertEqual(p.key("back"), ["key:back", "foreground:livetv"])
        p.event("foreground")
        self.assertEqual(chunk(p, "k01sU007\r").actions, ["key:back", "foreground:livetv"])
        p.event("foreground")
        self.assertEqual(line(p, "%1INPT 33").actions, ["source:hdmi3", "foreground:livetv"])

    def test_input_from_android_both_ways(self):
        p, _ = make_set({"switches.input.from_android": "ignored"})
        p.key("home")
        result = line(p, "%1INPT 32")
        self.assertEqual((result.reply, result.actions), (b"%1INPT=OK\r", []))  # OK follows the request
        self.assertEqual((p.source, p.foreground), ("hdmi1", "home"))
        self.assertEqual(chunk(p, "k01sB024\r")[:1] + (p.source,), (b"k01y\r", "hdmi1"))
        p.key("pick_hdmi2")  # the remote's source menu still switches
        self.assertEqual((p.source, p.foreground), ("hdmi2", "livetv"))
        line(p, "%1INPT 33")
        self.assertEqual(p.source, "hdmi3")  # LiveTV in front: the selection runs

    def test_av3_the_laser(self):
        p, _ = make()
        line(p, "%1AVMT 11")
        line(p, "%1INPT 32")
        self.assertIs(p.laser, False)  # keep across a source change
        p, _ = make_set({"switches.av.laser_after_source_change": "on"})
        line(p, "%1AVMT 11")
        self.assertEqual(line(p, "%1INPT 32").actions, ["source:hdmi2", "laser:on"])
        self.assertIs(p.laser, True)
        for value, after in (("on", True), ("keep", False)):
            with self.subTest(laser_after_resume=value):
                p, _ = make_set({"switches.av.laser_after_resume": value})
                line(p, "%1AVMT 11")
                to_standby(p)
                p.key("power")
                advance(p, 5)
                self.assertIs(p.laser, after)
        p, _ = make_set({"switches.av.laser_after_resume": "keep"})
        line(p, "%1AVMT 11")
        line(p, "%1POWR 0")
        advance(p, 10)
        p.key("power")
        advance(p, 45)
        self.assertIs(p.laser, True)  # a cold boot lights it

    def test_av5_volume_and_mute(self):
        p, _ = make_set({"switches.volume.step": 5})
        self.assertEqual(p.key("vol_up"), ["key:vol_up", "volume:25"])
        self.assertEqual(line(p, "%2SVOL 1").actions, ["volume:30"])
        p.set("volume", 98)
        self.assertEqual(p.key("vol_up"), ["key:vol_up", "volume:100"])
        p.set("volume", 3)
        self.assertEqual(p.key("vol_down"), ["key:vol_down", "volume:0"])
        self.assertEqual(p.key("mute"), ["key:mute", "mute:on"])
        self.assertEqual(p.key("mute"), ["key:mute", "mute:off"])
        line(p, "%1AVMT 21")
        self.assertIs(p.muted, True)
        line(p, "%1AVMT 20")
        self.assertIs(p.muted, False)

    def test_av7_signal(self):
        p, _ = make()
        p.event("signal", source="hdmi1", timing="")
        self.assertEqual(reply(p, "%2IRES ?"), b"%2IRES=null\r")
        p.event("signal", source="hdmi1", timing="1920 1080 60")
        self.assertEqual(reply(p, "%2IRES ?"), b"%2IRES=1920 1080 60\r")
        with self.assertRaises(ValueError):
            p.event("signal", source="vga", timing="")

    def test_the_remote_key_table(self):
        android = {"ok": "dpad_center"}
        for key in model.REMOTE_KEYS:
            if key == "power":
                continue
            with self.subTest(key=key, state="on"):
                p, _ = make()
                actions = p.key(key)
                self.assertEqual(actions[0], "key:" + android.get(key, key))
                self.assertEqual(p.keys, [{"key": android.get(key, key), "channel": "remote"}])
            for state in ("standby", "off", "booting", "shutting_down", "mains_off"):
                with self.subTest(key=key, state=state):
                    p, _ = make(
                        start="standby"
                        if state == "booting"
                        else "on"
                        if state in ("shutting_down", "mains_off")
                        else state
                    )
                    if state == "booting":
                        p.key("power")
                    elif state == "shutting_down":
                        p.key("power")
                    elif state == "mains_off":
                        p.event("mains_off")
                    keys = list(p.keys)
                    self.assertEqual(p.key(key), [])
                    self.assertEqual(p.keys, keys)
        for key in ("up", "down", "left", "right", "ok", "menu", "input"):
            with self.subTest(recorded_only=key):
                p, _ = make()
                self.assertEqual(len(p.key(key)), 1)
                self.assertEqual((p.foreground, p.source, p.volume, p.muted), ("livetv", "hdmi1", 20, False))
        for key, source in model.PICKS.items():
            with self.subTest(pick=key):
                p, _ = make()
                p.set("source", "hdmi3" if source != "hdmi3" else "hdmi2")
                self.assertEqual(p.key(key), ["source:" + source])
                self.assertEqual(p.keys, [])
                p, _ = make(start="standby")
                self.assertEqual(p.key(key), [])
        with self.assertRaises(ValueError):
            make()[0].key("netflix")


class EventTests(unittest.TestCase):
    def test_unknown_events_and_arguments(self):
        p, _ = make()
        with self.assertRaises(ValueError):
            p.event("earthquake")
        with self.assertRaises(ValueError):
            p.event("mains_off", force=True)
        with self.assertRaises(ValueError):
            p.event("advance", s=-1)
        with self.assertRaises(ValueError):
            p.event("connectivity_change", down_s="long")
        with self.assertRaises(ValueError):
            p.event("firmware_update", reset="yes")

    def test_replace_unit(self):
        p, _ = make()
        line(p, "%1AVMT 31")
        p.set("settings.name", "Theatre")
        p.event("replace_unit", inf2="LTV-2500")
        self.assertEqual(p.identity["mac"], OTHER_MAC)
        self.assertEqual(p.ports()["pjlink"], "refused")  # factory settings: PJLink off
        self.assertEqual(reply(p, "%1INF2 ?"), b"%1INF2=LTV-2500\r")
        self.assertEqual(p.settings["name"], "AWOL")
        self.assertEqual(p.avmt_stored, "11")
        self.assertEqual(p.wol_in(magic()), ("other_mac", None))
        p, _ = make()
        p.set("settings.name", "Theatre")
        p.event("replace_unit", mac="00:00:5e:00:53:03", settings="same", sver="V9")
        self.assertEqual((reply(p, "%1NAME ?"), reply(p, "%2SVER ?")), (b"%1NAME=Theatre\r", b"%2SVER=V9\r"))
        for args in ({"mac": "nope"}, {"settings": "half"}, {"colour": "red"}, {"inf2": 5}):
            with self.subTest(args=args):
                with self.assertRaises(ValueError):
                    p.event("replace_unit", **args)

    def test_address_is_recorded_only(self):
        p, _ = make()
        self.assertEqual(p.event("address", host="10.0.2.161"), [])
        self.assertIn("10.0.2.161", p.history[-1]["note"])
        self.assertEqual(p.ports(), SERVE)


class AddedSwitchTests(unittest.TestCase):
    """The switches of 2026-12-03 (v1-design.md §11.1): PJ18, PU7, AV9, each with its default and its other value."""

    def test_the_defaults_are_the_behaviour_that_was_modelled_before(self):
        p, _ = make()
        for name, value in {
            "input.boot_stale_source": False,
            "udp.lkup_on_address_change": True,
            "udp.srch_filtered": False,
            "mute.shared": True,
            "avmt10.unmutes": False,
            "volume.reachable_while_muted": True,
            "k01.ack_volume": True,
        }.items():
            with self.subTest(switch=name):
                self.assertIs(p.switches[name], value)
        self.assertEqual(p.switches["udp.srch_delay_ms"], 0)

    # PJ18 ---------------------------------------------------------------------------------------------------

    def boot_to_the_network(self, overrides):
        """A cold boot until PJLink serves and the foreground is still `boot`; the stored source is hdmi2."""
        p, _ = make_set(dict(overrides, **{"settings.default_source": "hdmi3"}), start="off")
        p.set("source", "hdmi2")
        p.key("power")
        advance(p, 45)  # accept_s: the server answers; picture_s is 30 s and passed: use a late picture instead
        return p

    def test_pj18_inpt_during_a_boot_is_err3_by_default_and_the_stored_source_with_the_switch(self):
        for stale, want in ((False, b"%1INPT=ERR3\r"), (True, b"%1INPT=32\r")):
            with self.subTest(stale=stale):
                p, _ = make_set({"switches.input.boot_stale_source": stale, "timing.cold.picture_s": 60.0}, start="off")
                p.set("source", "hdmi2")
                p.key("power")
                advance(p, 50)  # PJLink serves (accept_s 45), the picture comes at 60 s
                self.assertEqual((p.power, p.foreground, p.ports()["pjlink"]), ("booting", "boot", "serve"))
                self.assertEqual(reply(p, "%1INPT ?"), want)
                self.assertEqual(reply(p, "%2INPT ?"), want.replace(b"%1", b"%2"))
                advance(p, 15)  # after picture_s: as always
                self.assertEqual(p.foreground, "livetv")
                self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=32\r")

    def test_pj18_the_stale_answer_is_not_for_other_foregrounds(self):
        p, _ = make_set({"switches.input.boot_stale_source": True})
        p.set("foreground", "home")
        self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=ERR3\r")
        p.set("foreground", "settings")
        self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=ERR3\r")

    # PU7 ----------------------------------------------------------------------------------------------------

    def test_pu7_a_filtered_network_drops_a_broadcast_search_and_not_a_unicast_one(self):
        p, _ = make_set({"switches.udp.srch_filtered": True})
        seen = len(p.history)
        self.assertEqual(p.udp_in(b"%2SRCH\r", ("127.0.0.1", 50123), broadcast=True), [])
        self.assertEqual(len(p.history), seen, "it never arrived: no trace")
        self.assertEqual(len(p.udp_in(b"%2SRCH\r", ("127.0.0.1", 50123))), 1)
        self.assertEqual(len(p.udp_in(b"%2SRCH\r", ("127.0.0.1", 50123), broadcast=False)), 1)
        p, _ = make()  # the default: a broadcast search is answered
        self.assertEqual(len(p.udp_in(b"%2SRCH\r", ("127.0.0.1", 50123), broadcast=True)), 1)

    def test_pu7_the_search_delay_is_a_number_or_a_seeded_range(self):
        p, _ = make_set({"switches.udp.srch_delay_ms": 250})
        self.assertEqual(p.udp_in(b"%2SRCH", ("127.0.0.1", 50123))[0][2], 0.25)
        p, _ = make_set({"switches.udp.srch_delay_ms": [0, 10000]})
        delays = [p.udp_in(b"%2SRCH", ("127.0.0.1", 50123))[0][2] for _ in range(40)]
        self.assertTrue(all(0.0 <= d <= 10.0 for d in delays), delays)
        self.assertGreater(len(set(delays)), 20, "a delay drawn per search")
        self.assertGreater(max(delays) - min(delays), 3.0)
        again, _ = make_set({"switches.udp.srch_delay_ms": [0, 10000]})
        self.assertEqual(delays, [again.udp_in(b"%2SRCH", ("127.0.0.1", 50123))[0][2] for _ in range(40)], "seeded")
        other, _ = (
            model.Projector(
                "ltv3500pro", model.ManualClock(), pj_id="pj2", overrides={"switches.udp.srch_delay_ms": [0, 10000]}
            ),
            None,
        )
        self.assertNotEqual(delays[:5], [other.udp_in(b"%2SRCH", ("127.0.0.1", 50123))[0][2] for _ in range(5)])
        p, _ = make_set({"switches.udp.srch_delay_ms": [500, 500]})
        self.assertEqual(p.udp_in(b"%2SRCH", ("127.0.0.1", 50123))[0][2], 0.5)

    def test_pu7_the_standard_projectors_profile_replies_late_and_in_the_specifications_class(self):
        p, _ = make(profile="other_brand")
        self.assertEqual(p.switches["udp.srch_delay_ms"], [0, 10000])
        self.assertEqual(reply(p, "%2CLSS ?"), b"%2CLSS=2\r")
        self.assertEqual(p.identity["mac"], OTHER_MAC)
        (_dest, data, delay) = p.udp_in(b"%2SRCH", ("127.0.0.1", 50123))[0]
        self.assertEqual(data, b"%2ACKN=00:00:5e:00:53:02\r")  # `fixed`'s: lower case and a CR (PU2)
        self.assertTrue(0 <= delay <= 10)

    def test_id4_the_imitator_passes_for_an_ltv_with_its_own_mac(self):
        p, _ = make(profile="imitator")
        self.assertEqual(reply(p, "%1INF2 ?"), b"%1INF2=LTV-3500Pro\r")
        self.assertEqual(reply(p, "%1CLSS ?"), b"%1CLSS=CLASS2\r")
        self.assertEqual(p.udp_in(b"%2SRCH", ("127.0.0.1", 50123))[0][1], b"%2ACKN=00:00:5E:00:53:02")
        self.assertEqual(
            p.k01_chunk(Conn(), b"k01sU008\r").reply, b"k01y\r", "the table is the model's; k01.enabled is the server's"
        )
        self.assertFalse(p.switches["k01.enabled"])
        self.assertEqual(p.ports()["k01"], "refused")

    # AV9 ----------------------------------------------------------------------------------------------------

    def test_av9_one_mute_state_by_default(self):
        p, _ = make()
        line(p, "%1AVMT 21")
        self.assertEqual((p.muted, p.muted_key, p.muted_avmt), (True, True, True))
        self.assertEqual(chunk(p, "k01sU009\r").reply, b"k01y\r")  # the key toggles the one state: off
        self.assertEqual((p.muted, p.muted_key, p.muted_avmt), (False, False, False))
        self.assertEqual(p.avmt_stored, "21", "AVMT ? still reads what was written (AV4)")
        chunk(p, "k01sU009\r")
        line(p, "%1AVMT 20")
        self.assertEqual(p.muted, False)

    def test_av9_two_mute_states_with_the_switch(self):
        p, _ = make_set({"switches.mute.shared": False})
        line(p, "%1AVMT 21")
        self.assertEqual((p.muted, p.muted_key, p.muted_avmt), (True, False, True))
        chunk(p, "k01sU009\r")  # the key's own state: now both
        self.assertEqual((p.muted, p.muted_key, p.muted_avmt), (True, True, True))
        line(p, "%1AVMT 20")  # AVMT's off: the key's mute stands
        self.assertEqual((p.muted, p.muted_key, p.muted_avmt), (True, True, False))
        chunk(p, "k01sU009\r")
        self.assertEqual((p.muted, p.muted_key, p.muted_avmt), (False, False, False))
        self.assertEqual(
            [str(a) for a in p.actions if str(a).startswith("mute:")],
            ["mute:on", "mute:on", "mute:off", "mute:off"],
            "each change logs the state that changed",
        )
        p.set("muted", True)  # a control set mutes both
        self.assertEqual((p.muted_key, p.muted_avmt), (True, True))
        self.assertEqual(p.state()["muted_key"], True)

    def test_av9_avmt_10_leaves_the_mute_alone_unless_the_switch_says_it_ends_it(self):
        p, _ = make()
        line(p, "%1AVMT 21")
        line(p, "%1AVMT 10")
        self.assertTrue(p.muted)
        self.assertEqual((p.laser, p.avmt_stored), (True, "10"))
        p, _ = make_set({"switches.avmt10.unmutes": True})
        line(p, "%1AVMT 21")
        line(p, "%1AVMT 10")
        self.assertFalse(p.muted)
        self.assertEqual([str(a) for a in p.actions if str(a).startswith("mute:")], ["mute:on", "mute:off"])
        line(p, "%1AVMT 10")  # nothing to clear: no mute:off
        self.assertEqual(len([a for a in p.actions if str(a) == "mute:off"]), 1)

    def test_av9_avmt_10_clears_the_avmt_side_only_when_the_mute_states_are_two(self):
        p, _ = make_set({"switches.avmt10.unmutes": True, "switches.mute.shared": False})
        chunk(p, "k01sU009\r")  # the key mutes
        line(p, "%1AVMT 21")
        line(p, "%1AVMT 10")
        self.assertEqual((p.muted_key, p.muted_avmt, p.muted), (True, False, True))

    def test_av9_a_volume_step_while_muted(self):
        for reachable in (True, False):
            with self.subTest(reachable=reachable):
                p, _ = make_set({"switches.volume.reachable_while_muted": reachable})
                line(p, "%1AVMT 21")
                self.assertEqual(chunk(p, "k01sP201\r").reply, b"k01y\r")
                key = p.key("vol_up")
                line(p, "%2SVOL 1")
                steps = [str(a) for a in p.actions if str(a).startswith("volume:")]
                self.assertEqual(p.volume, 23 if reachable else 20)
                self.assertEqual(len(steps), 3 if reachable else 0)
                self.assertEqual(len(key), 2 if reachable else 1, "the key press itself is still an action")
                if not reachable:
                    ignored = [h for h in p.history if "volume.reachable_while_muted" in (h["note"] or "")]
                    self.assertTrue(ignored)
                    self.assertEqual({h["what"] for h in ignored}, {"control"}, "AV9: a control entry")
                line(p, "%1AVMT 20")
                p.key("vol_up")
                self.assertEqual(p.volume, 24 if reachable else 21, "unmuted: a step counts again")

    def test_av9_the_acknowledgement_of_the_volume_steps(self):
        p, _ = make()
        self.assertEqual(chunk(p, "k01sP201\r").reply, b"k01y\r")
        p, _ = make_set({"switches.k01.ack_volume": False})
        for frame, volume in (("k01sP201\r", 21), ("k01sP200\r", 20)):
            result = chunk(p, frame)
            self.assertIsNone(result.reply, frame)
            self.assertEqual((result.verdict, p.volume), ("ok", volume), "the step still happens")
        self.assertEqual(chunk(p, "k01sU008\r").reply, b"k01y\r", "every other frame keeps its acknowledgement")
        self.assertEqual(chunk(p, "k01sU009\r").reply, b"k01y\r")
        self.assertEqual(chunk(p, "k01sP050\r").reply, None, "08's stub: nothing, whatever the switch")


class AddressEventTests(unittest.TestCase):
    """PW13: the `address` event (docs/fake-projector-design.md; address-follow FW1, FW2, FW23, FW30, AFH1)."""

    LKUP = ("%2LKUP=" + MAC_UPPER + "\r").encode()
    NEW = "10.0.2.161"

    def test_a_host_alone_is_an_instant_silent_move(self):
        p, _ = make_set(NOTIFY)
        self.assertEqual((p.host, p.hosts), ("10.0.2.160", ["10.0.2.160"]))
        self.assertEqual(p.event("address", host=self.NEW), [])
        self.assertEqual((p.host, p.hosts), (self.NEW, [self.NEW]))
        self.assertEqual(p.state()["host"], self.NEW)
        self.assertEqual(p.ports(), SERVE, "no outage")
        advance(p, 10)
        self.assertEqual(payloads(p), [], "no notification")

    def test_ports_alone_is_recorded_only(self):
        p, _ = make_set(NOTIFY)
        p.event("address", ports={"pjlink": 0})
        self.assertEqual((p.host, p.ports()), ("10.0.2.160", SERVE))
        self.assertIn("ports", p.history[-1]["note"])

    def test_down_s_takes_the_link_down_and_the_network_up_notifies_from_the_new_address(self):
        p, _ = make_set(NOTIFY)
        p.event("address", host=self.NEW, down_s=2)
        self.assertEqual(p.ports(), SILENT)
        advance(p, 1.9)
        self.assertEqual((p.ports(), payloads(p)), (SILENT, []))
        advance(p, 0.2)
        self.assertEqual(p.ports(), SERVE)
        # %2POWR=1 only the first time of the process (notify.powr_once_per_process); this process sent it already
        self.assertEqual(payloads(p), [self.LKUP])
        self.assertEqual(p.host, self.NEW)

    def test_the_default_down_s_is_zero_and_notify_alone_asks_for_the_change(self):
        p, _ = make_set(NOTIFY)
        p.event("address", host=self.NEW, notify=True)
        self.assertEqual(p.ports(), SERVE)
        self.assertEqual(payloads(p), [self.LKUP])
        p, _ = make_set(NOTIFY)
        p.event("address", host=self.NEW, down_s=0)
        self.assertEqual(payloads(p), [self.LKUP])

    def test_powr_comes_again_when_the_switch_says_every_network_up_sends_it(self):
        p, _ = make_set(dict(NOTIFY, **{"switches.notify.powr_once_per_process": False}))
        p.event("address", host=self.NEW, down_s=1)
        advance(p, 1)
        self.assertEqual(payloads(p), [b"%2POWR=1\r", self.LKUP])

    def test_notify_false_moves_and_drops_the_link_and_sends_nothing(self):
        p, _ = make_set(NOTIFY)
        p.event("address", host=self.NEW, down_s=1, notify=False)
        self.assertEqual(p.ports(), SILENT)
        advance(p, 1)
        self.assertEqual((p.ports(), payloads(p)), (SERVE, []))
        self.assertEqual(p.host, self.NEW)

    def test_without_lkup_on_address_change_an_ip_change_is_no_connectivity_change(self):
        p, _ = make_set(dict(NOTIFY, **{"switches.udp.lkup_on_address_change": False}))
        p.event("address", host=self.NEW, down_s=2)
        advance(p, 5)
        self.assertEqual(payloads(p), [])
        self.assertEqual(p.host, self.NEW)
        self.assertTrue(any("no connectivity change" in (h["note"] or "") for h in p.history))

    def test_without_the_switch_wake_on_lan_is_not_rearmed_and_a_dead_service_is_not_created(self):
        p, _ = make_set({"switches.wol.rearm_at_network_up": True, "settings.wol": False})
        p.set("wol_armed", False)
        p.event("address", host=self.NEW, down_s=0)
        self.assertTrue(p.wol_armed, "a network-up re-arms Wake-on-LAN (ST3)")
        p, _ = make_set({"switches.wol.rearm_at_network_up": True, "switches.udp.lkup_on_address_change": False})
        p.set("wol_armed", False)
        p.event("address", host=self.NEW, down_s=0)
        self.assertFalse(p.wol_armed, "no network-up at all")

    def test_it_may_repeat_and_every_move_is_its_own_network_up(self):
        p, _ = make_set(dict(NOTIFY, **{"switches.notify.powr_once_per_process": False}))
        for index, host in enumerate((self.NEW, "10.0.2.162", "10.0.2.160")):
            p.event("address", host=host, down_s=1)
            advance(p, 1)
            self.assertEqual(payloads(p), [b"%2POWR=1\r", self.LKUP], index)
        self.assertEqual(p.host, "10.0.2.160")

    def test_in_standby_the_move_sends_nothing_and_the_wake_notifies_at_the_new_address(self):
        p, _ = make_set(NOTIFY)
        to_standby(p)
        p.event("address", host=self.NEW, down_s=1)
        advance(p, 2)
        self.assertEqual(payloads(p), [])  # FW2: the service is frozen; nothing hears the change
        self.assertEqual(p.host, self.NEW)
        p.wol_in(magic())
        advance(p, 5)
        self.assertEqual(payloads(p), [POWR1, self.LKUP])  # a wake from standby sends both (UNIT, C12)

    def test_a_dual_homed_unit_answers_at_two_addresses_and_the_move_replaces_one(self):
        clock = model.ManualClock()
        p = model.Projector("ltv3500pro", clock, host="10.0.2.160", also_at=("10.0.2.162",))
        self.assertEqual(p.hosts, ["10.0.2.160", "10.0.2.162"])
        p.event("address", host=self.NEW)
        self.assertEqual((p.host, p.hosts), (self.NEW, ["10.0.2.161", "10.0.2.162"]))

    def test_a_connectivity_change_during_a_silent_address_move_is_a_plain_link_bounce(self):
        # The address event asked for no notification (or the firmware would not announce); a later link bounce
        # before the link returns is nobody's address change, so it notifies like any other (the Lua twin's kind
        # "link" ignores addr_quiet and the switch).
        for settings in ({}, {"switches.udp.lkup_on_address_change": False}):
            with self.subTest(settings=settings):
                p, _ = make_set(dict(NOTIFY, **settings))
                quiet = {"notify": False} if not settings else {}
                p.event("address", host=self.NEW, down_s=3, **quiet)
                advance(p, 1)
                p.event("connectivity_change", down_s=1)
                self.assertEqual(p.ports(), SILENT)
                advance(p, 0.9)
                self.assertEqual(payloads(p), [])
                advance(p, 0.2)
                self.assertEqual(p.ports(), SERVE)
                self.assertEqual(payloads(p), [self.LKUP], "the bounce's own network-up")
                advance(p, 10)
                self.assertEqual(payloads(p), [], "and the first drop's end is not a second one")
                self.assertEqual(p.host, self.NEW)

    def test_an_address_event_after_a_connectivity_change_takes_the_link_over(self):
        p, _ = make_set(NOTIFY)
        p.event("connectivity_change", down_s=5)
        p.event("address", host=self.NEW, down_s=1, notify=False)
        advance(p, 1.1)
        self.assertEqual((p.ports(), payloads(p)), (SERVE, []), "the address's drop ends it, and is quiet")

    def test_bad_arguments(self):
        p, _ = make()
        for args in ({"host": 5}, {"host": "10.0.2.161", "down_s": -1}, {"host": "10.0.2.161", "notify": "no"},
                     {"host": "10.0.2.161", "down_s": "long"}):  # fmt: skip
            with self.subTest(args=args), self.assertRaises(ValueError):
                p.event("address", **args)
        self.assertEqual(p.host, "10.0.2.160")


class SettledHardwareTests(unittest.TestCase):
    """The settling PR of 2026-12-03 (#30, docs/fake-projector-design.md PW14, PW15, PW6, §8.5): the measured
    timeline of `ltv3500pro` on a ManualClock, where the other tests use `round_timing`'s."""

    LKUP = ("%2LKUP=" + MAC_UPPER + "\r").encode()
    ENTER = "k01sU004\r"
    POWER_OFF = "k01s`000\r"

    def at(self, p, seconds):
        """Move the clock to `seconds` since the run started (the clock starts at 0)."""
        advance(p, seconds - p.state()["clock_s"])

    def test_the_measured_numbers(self):
        timing = profiles.resolve("ltv3500pro")["timing"]
        for kind in ("resume", "cold"):  # nine wakes: ping 18 s, notifications 25.6 s, picture 31 s, PJLink 42 s
            self.assertEqual(
                timing[kind],
                {"network_s": 18, "notify_s": 25.6, "listen_s": 42, "accept_s": 42, "k01_after_s": 16, "picture_s": 31},
            )
        self.assertEqual(
            timing["to_standby"],
            {"dialog_s": 20, "ports_close_s": 3, "done_s": 8, "ok_ports_close_s": 4, "ok_done_s": 9},
        )
        self.assertEqual(timing["to_off"], {"ports_close_s": 0.3, "done_s": 5.3})
        switches = profiles.resolve("ltv3500pro")["switches"]
        self.assertEqual(
            (switches["power_off.dialog"], switches["power_off.ok_keys"], switches["notify.powr_at_resume"]),
            (True, "enter_center", True),
        )
        self.assertIs(switches["wol.from_off"], True)
        self.assertEqual(switches["pjlink.ires_unavailable"], "null")

    def test_pw14_power_off_raises_the_dialog_and_the_countdown_ends_the_unit(self):
        p, _ = make("ltv3500pro")
        result = chunk(p, self.POWER_OFF)
        self.assertEqual(
            (result.reply, result.order, result.actions), (b"k01y\r", "reply_first", ["power:standby_key"])
        )
        state = p.state()
        self.assertEqual((state["power"], state["foreground"], state["ports"]), ("shutting_down", "dialog", SERVE))
        self.assertEqual(state["phase"], {"kind": "to_standby", "step": "start", "since_s": 0.0, "next_s": 20.0})
        self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=ERR3\r")  # the dialog is an Android screen
        self.assertEqual(reply(p, "%2IRES ?"), b"%2IRES=null\r")
        self.at(p, 19.9)
        self.assertEqual((p.state()["phase"]["step"], p.ports()), ("start", SERVE))
        self.at(p, 20)
        self.assertEqual(p.state()["phase"]["step"], "dialog_end")
        self.assertEqual(p.actions[-1], "power:dialog_timeout")
        self.assertEqual((p.foreground, p.ports()), ("dialog", SERVE))
        self.at(p, 22.9)
        self.assertEqual(p.ports(), SERVE)
        self.at(p, 23)  # 23 s after the key (UNIT, C9)
        self.assertEqual(p.ports(), REFUSED)
        self.at(p, 27.9)
        self.assertEqual((p.power, p.ports()), ("shutting_down", REFUSED))  # about 5 s of refusal
        self.at(p, 28)
        self.assertEqual((p.power, p.ports(), p.foreground), ("standby", SILENT, "livetv"))
        self.assertEqual(p.actions.count("power:dialog_ok"), 0)

    def test_pw15_an_ok_1_5_s_after_the_key_closes_the_ports_at_5_5_s(self):
        p, _ = make("ltv3500pro")
        chunk(p, self.POWER_OFF)
        self.at(p, 1.5)
        result = chunk(p, self.ENTER)
        self.assertEqual((result.reply, result.actions), (b"k01y\r", ["key:enter", "power:dialog_ok"]))
        self.assertEqual(p.state()["phase"], {"kind": "to_standby", "step": "dialog_ok", "since_s": 0.0, "next_s": 5.5})
        self.at(p, 5.4)
        self.assertEqual(p.ports(), SERVE)
        self.at(p, 5.5)  # UNIT, C9: 5.6 s after the key
        self.assertEqual(p.ports(), REFUSED)
        self.at(p, 10.4)
        self.assertEqual(p.power, "shutting_down")
        self.at(p, 10.5)
        self.assertEqual((p.power, p.ports()), ("standby", SILENT))
        self.at(p, 40)
        self.assertEqual(p.actions.count("power:dialog_timeout"), 0)  # the countdown never ended
        self.assertEqual(p.actions.count("power:dialog_ok"), 1)

    def test_pw15_the_ok_keys_switch(self):
        for ok_keys, confirms in (("enter", ["enter"]), ("enter_center", ["enter", "dpad_center"])):
            for key in ("enter", "dpad_center"):
                with self.subTest(ok_keys=ok_keys, key=key):
                    p, _ = make_set({"switches.power_off.ok_keys": ok_keys}, profile="ltv3500pro")
                    p.key("power")
                    self.assertEqual(p.state()["foreground"], "dialog")
                    if key == "enter":
                        chunk(p, self.ENTER)
                    else:
                        reply(p, "%2RCNC 4")  # PJLink's OK: Android's dpad_center
                    self.assertEqual(p.state()["phase"]["step"], "dialog_ok" if key in confirms else "start")

    def test_pw15_the_remote_ok_is_dpad_center(self):
        p, _ = make("ltv3500pro")
        p.key("power")
        self.assertEqual(p.key("ok"), ["key:dpad_center", "power:dialog_ok"])
        self.assertEqual(p.state()["phase"]["step"], "dialog_ok")

    def test_pw15_the_dialog_is_modal(self):
        p, _ = make("ltv3500pro")
        p.key("power")
        before = p.actions.count("power:standby_key")
        self.assertEqual(p.key("home"), ["key:home"])
        self.assertEqual(p.key("settings"), ["key:settings"])
        self.assertEqual(p.key("back"), ["key:back"])
        self.assertEqual(p.foreground, "dialog")
        p.key("pick_hdmi2")
        self.assertEqual((p.source, p.foreground), ("hdmi1", "dialog"))
        self.assertEqual(reply(p, "%1INPT 32"), b"%1INPT=OK\r")  # the reply goes out, the set meets the dialog
        self.assertEqual((p.source, p.foreground), ("hdmi1", "dialog"))
        self.assertEqual(chunk(p, "k01sB024\r").reply, b"k01y\r")
        self.assertEqual(chunk(p, "k01sB00A\r").reply, b"k01y\r")
        self.assertEqual((p.source, p.foreground), ("hdmi1", "dialog"))
        self.assertEqual(reply(p, "%2RCNC 8"), b"%2RCNC=OK\r\r")  # home
        self.assertEqual(p.foreground, "dialog")
        p.key("vol_up")  # the window manager takes the volume and mute keys
        p.key("mute")
        self.assertEqual((p.volume, p.muted), (21, True))
        self.assertEqual(p.wol_in(magic()), ("ignored", "in a transition"))
        self.assertEqual(reply(p, "%1POWR 0"), b"%1POWR=OK\r")
        self.assertEqual(p.actions.count("power:shutdown"), 0)
        p.key("power")
        self.assertEqual(p.actions.count("power:standby_key"), before)
        self.assertEqual(p.state()["phase"]["step"], "start")
        self.assertEqual(p.state()["keys"][-1]["key"], "mute")  # PW7: a power key in a transition is dropped

    def test_pw15_an_ok_outside_the_dialog_is_the_enter_key(self):
        p, _ = make("ltv3500pro")
        self.assertEqual(chunk(p, self.ENTER).actions, ["key:enter"])
        self.assertEqual((p.power, p.state()["phase"]), ("on", None))
        chunk(p, self.POWER_OFF)
        self.at(p, 20.5)
        self.assertEqual(p.state()["phase"]["step"], "dialog_end")
        self.assertEqual(chunk(p, self.ENTER).actions, ["key:enter"])  # the countdown ended: nothing to confirm
        self.assertEqual(p.state()["phase"]["step"], "dialog_end")
        self.at(p, 23)
        self.assertEqual(p.ports(), REFUSED)  # the countdown's own timing stands

    def test_pw14_no_dialog_when_the_switch_is_off(self):
        p, _ = make_set({"switches.power_off.dialog": False}, profile="ltv3500pro")
        chunk(p, self.POWER_OFF)
        self.assertEqual((p.foreground, p.state()["phase"]["step"]), ("livetv", "start"))
        self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=31\r")
        self.assertEqual(chunk(p, self.ENTER).actions, ["key:enter"])
        self.at(p, 2.9)
        self.assertEqual(p.ports(), SERVE)
        self.at(p, 3)
        self.assertEqual(p.ports(), REFUSED)
        self.at(p, 8)
        self.assertEqual((p.power, p.ports()), ("standby", SILENT))
        self.assertEqual((p.actions.count("power:dialog_ok"), p.actions.count("power:dialog_timeout")), (0, 0))

    def test_the_remote_power_key_raises_the_dialog_too_and_key_202_when_it_acts_as_power(self):
        p, _ = make("ltv3500pro")
        self.assertEqual(p.key("power"), ["power:standby_key"])
        self.assertEqual(p.foreground, "dialog")
        p, _ = make_set({"switches.k01.key202": "standby"}, profile="ltv3500pro")
        chunk(p, "k01sA000\r")
        self.assertEqual((p.foreground, p.state()["phase"]["kind"]), ("dialog", "to_standby"))

    def test_pw3_power_off_by_powr_0_has_no_dialog_and_wakes_by_wol(self):
        p, _ = make("ltv3500pro")
        self.assertEqual(reply(p, "%1POWR 0"), b"%1POWR=OK\r")
        self.assertEqual((p.foreground, p.state()["phase"]["kind"]), ("livetv", "to_off"))
        self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=31\r")
        self.at(p, 0.29)
        self.assertEqual(p.ports(), SERVE)
        self.at(p, 0.3)
        self.assertEqual(p.ports(), REFUSED)
        self.at(p, 5.2)
        self.assertEqual(p.power, "shutting_down")
        self.at(p, 5.3)
        self.assertEqual((p.power, p.ports()), ("off", SILENT))
        self.assertEqual(p.wol_in(magic()), ("woke", None))
        self.assertEqual(p.state()["phase"]["kind"], "cold")

    def test_pw6_the_boot_timeline_of_a_wake(self):
        p, _ = make_set(dict(NOTIFY, **{"settings.default_source": "hdmi2"}), profile="ltv3500pro", start="standby")
        p.set("signal.hdmi2", "3840 2160")
        self.assertEqual(p.wol_in(magic()), ("woke", None))
        self.at(p, 17.9)
        self.assertEqual((p.ports(), p.foreground), (SILENT, "boot"))
        self.at(p, 18)  # the card answers (ping and ARP)
        self.assertEqual(p.ports(), REFUSED)
        self.at(p, 25.5)
        self.assertEqual(payloads(p), [])
        self.at(p, 25.6)  # the PJLink service's notifications, 17 s before it accepts
        self.assertEqual(payloads(p), [POWR1, self.LKUP])
        self.at(p, 30.9)
        self.assertEqual(p.foreground, "boot")
        self.assertEqual(payloads(p), [])
        self.at(p, 31)  # the picture, with the Default Source in front
        self.assertEqual((p.foreground, p.source), ("livetv", "hdmi2"))
        self.assertEqual(payloads(p), [b"%2INPT=32\r"])
        self.at(p, 41.9)
        self.assertEqual(p.ports(), REFUSED)
        self.at(p, 42)  # PJLink's first answer already reads the Default Source and its signal
        self.assertEqual(p.ports(), {"pjlink": "serve", "k01": "refused", "udp": "serve"})
        self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=32\r")
        self.assertEqual(reply(p, "%2IRES ?"), b"%2IRES=3840 2160\r")
        self.assertEqual(p.power, "booting")
        self.at(p, 57.9)
        self.assertEqual(p.ports()["k01"], "refused")
        self.at(p, 58)  # 4660 answers later
        self.assertEqual((p.power, p.ports()), ("on", SERVE))

    def test_pw6_the_cold_boot_has_the_same_times(self):
        p, _ = make_set(NOTIFY, profile="ltv3500pro", start="off")
        self.assertEqual(p.wol_in(magic()), ("woke", None))
        self.at(p, 25.5)
        self.assertEqual((p.ports(), payloads(p)), (REFUSED, []))
        self.at(p, 25.6)
        self.assertEqual(payloads(p), [POWR1, self.LKUP])  # a new process: both
        self.at(p, 58)
        self.assertEqual((p.power, p.ports()), ("on", SERVE))

    def test_pw6_no_4660_app_does_not_hold_the_boot_open(self):
        p, _ = make_set({"switches.k01.enabled": False}, profile="ltv3500pro", start="standby")
        p.wol_in(magic())
        self.at(p, 42)
        self.assertEqual((p.power, p.ports()), ("on", {"pjlink": "serve", "k01": "refused", "udp": "serve"}))

    def test_pw6_k01_after_s_zero_starts_both_together(self):
        p, _ = make_set({"timing.resume.k01_after_s": 0}, profile="ltv3500pro", start="standby")
        p.wol_in(magic())
        self.at(p, 42)
        self.assertEqual((p.power, p.ports()), ("on", SERVE))

    def test_pw6_k01_late_serves_pjlink_alone_until_132_s(self):
        p, _ = make("k01_late", start="standby")
        p.wol_in(magic())
        self.at(p, 42)
        self.assertEqual((p.power, p.ports()), ("booting", {"pjlink": "serve", "k01": "refused", "udp": "serve"}))
        self.at(p, 120)  # WAKE_WINDOW_MS and BOOT_WINDOW_MS of the driver end here
        self.assertEqual((p.power, p.ports()["k01"]), ("booting", "refused"))
        self.at(p, 132)
        self.assertEqual((p.power, p.ports()), ("on", SERVE))
        p, _ = make("k01_late", start="off")  # a cold boot, woken from POWR 0's off (wol.from_off is true)
        p.wol_in(magic())
        self.at(p, 131)
        self.assertEqual(p.ports()["k01"], "refused")
        self.at(p, 132)
        self.assertEqual((p.power, p.ports()), ("on", SERVE))

    def test_slow_boot_and_boot_hang_take_the_new_offsets(self):
        p, _ = make_set(NOTIFY, profile="ltv3500pro", start="standby")
        p.model_fault("slow_boot", factor=2)
        p.wol_in(magic())
        self.at(p, 51.1)  # 2 x 25.6 is 51.2
        self.assertEqual(payloads(p), [])
        self.at(p, 51.2)
        self.assertEqual(payloads(p), [POWR1, self.LKUP])
        self.at(p, 115)
        self.assertEqual(p.ports()["k01"], "refused")  # 2 x 58 is 116
        self.at(p, 116)
        self.assertEqual((p.power, p.ports()), ("on", SERVE))
        p, _ = make_set(NOTIFY, profile="ltv3500pro", start="standby")
        p.model_fault("boot_hang")
        p.wol_in(magic())
        self.at(p, 26)
        self.assertEqual(payloads(p), [POWR1, self.LKUP])  # the notifications leave, the ports never listen
        self.at(p, 300)
        self.assertEqual((p.power, p.ports()), ("booting", REFUSED))

    def test_a_direct_jump_ends_the_dialog_screen(self):
        p, _ = make("ltv3500pro")
        p.key("power")
        self.assertEqual(p.foreground, "dialog")
        p.set("power", "on")
        self.assertEqual((p.power, p.foreground, p.state()["phase"]), ("on", "livetv", None))
        self.assertEqual(reply(p, "%1INPT ?"), b"%1INPT=31\r")

    def test_the_new_timing_keys_are_required_and_ordered(self):
        for path in ("timing.to_standby.dialog_s", "timing.resume.notify_s", "timing.resume.k01_after_s"):
            with self.subTest(path=path):
                profile = profiles.resolve("ltv3500pro")
                section, kind, key = path.split(".")
                del profile["timing"][kind][key]
                with self.assertRaises(profiles.ProfileError):
                    profiles.validate_profile(profile)
        with self.assertRaises(profiles.ProfileError):
            profiles.resolve(set={"timing.to_standby.ok_ports_close_s": 10})  # after ok_done_s (9)
        profiles.resolve(set={"timing.to_standby.dialog_s": 0})  # a zero countdown is a number like any


if __name__ == "__main__":
    unittest.main()
