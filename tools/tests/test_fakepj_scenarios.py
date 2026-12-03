"""The shared scenarios of tests/fixtures/projector_scenarios.json against the Python fake projector.

docs/fake-projector-design.md §7.7: one model written twice (tools/fakepj/model.py and the Lua fake,
tests/helpers/fake_projector.lua), held to the same behaviour by these scenarios. This file runs every scenario
of level `model` against the pure model (model.Projector on a ManualClock) and every scenario, whatever its
level, once against the real servers on 127.0.0.1 (server.ProjectorServer, time scale 1, every port picked by
the system). tests/spec/projector_scenarios_spec.lua runs every scenario against the Lua fake. A scenario that
one fake fails is a bug in that fake (or in the design, which its `note` says), never a skipped test; the only
skip is §7.1's: a server run of a scenario that needs a `silent` port where the kernel cannot make one.

The file itself is checked whether or not the fakes exist: its format (below), at least 90 scenarios, every rule
id of the design (PW, AV, ST, ID, PJ, PU, K, WL, parsed from the design so a new rule fails this test until a
scenario covers it) in at least one scenario, every switch of §1.7 with two or more values, and every switch and
value the firmware re-read adds (docs/research/08-firmware-reread.md, its last table), set explicitly at each
value by at least one scenario; placeholders only, and no 4660 query frame (§3.4).

The format (§7.7; where the design leaves a detail open, the reading here is the one both runners use):
  scenario  id, rules, profile, level (model | server), start (on | standby | off), set (dotted overrides as
            §1.8), steps, and an optional note (an ambiguity of the design, or where 08 changes it).
  steps     one action key each:
    pjlink        a line on a new connection; auth none | good | bad (a digest of TEST-PASSWORD-NOT-REAL, or of
                  a wrong one). Connect (1 s), the greeting (2 s), send, collect until the server ends or 2 s
                  pass. expect: connect (ok | refused | silent), greeting (text, or null for none), greeting_seed
                  (lower | upper: "PJLINK 1 " + 8 hex digits of that case + CR, since the seed is random),
                  reply (everything after the greeting, or null), end (fin | rst | open, or a list of them:
                  any one of them passes, for an end the kernel's timing decides, as PJ5's second line).
    pjlink_lines  two lines, the second after the first reply or with same_write in the same write;
                  expect: connect, replies (compared joined: the bytes after the greeting), end.
    pjlink_hold   a connection kept idle after its greeting (2 s at most), named by the value; release closes it.
    k01           one write on the kept connection `conn` (opened on first use); expect reply within 1 s.
    k01_writes    several writes gap_ms apart on `conn`; expect reply.
    udp           a datagram to UDP 4352; expect datagrams: what comes back within 0.2 s to the sending port
                  or to the 4352 listener a runner keeps when the scenario has a notification address
                  (08 R2.4: the search reply goes to the sender's port 4352), compared as a multiset.
    wol           a magic packet for a MAC; expect verdict (no expect: whatever happens, for a lost packet).
    key (repeat), event (args), set (+ value), fault (+ server, params, count, match), clear (a kind or
    null), advance_s: as the control API (§6.2); advance_s is the `advance` event.
    inject (+ from, from_port)
                  a forged datagram (PU8): the controller's UDP 4352 hears the text from the host `from`; the
                  projector takes no part. Heard (it appears in the notifications) only when the scenario has
                  a notification address, as the 4352 listener is then kept.
    expect_state {dotted path: value}, expect_actions [...] and expect_notifications [...] (payloads, each since
    the previous step of its kind), expect_count {filter: {log field: value}, equals: n}.
  Amended 2026-12-03 (docs/fake-projector-design.md ID4, PW13, PU7, PU8; tests/spec/projector_scenarios_spec.lua
runs the same words): a scenario may name `units` (other projectors on the same network: each {host, profile,
start, set}; the scenario's own `set` is the main projector's, at 10.0.2.160) and `also_at` (more addresses the
main projector answers at: a dual-homed unit). A wire step (pjlink, pjlink_lines, pjlink_hold, k01, k01_writes,
udp) may name a `host` (default the main projector's current address): the unit that answers at that address
takes it, and an address nobody holds is silent (a connect that times out, a datagram that is lost); a udp step
may be a `broadcast`, which reaches every unit once per address it answers at (a search to a broadcast address
a filtered network never delivers, udp.srch_filtered); a `unit` (1 the main projector, 2 the first of `units`,
...) aims event, set, key, fault, clear and expect_state at another projector. A search reply that comes later
than the udp step's 0.2 s window is heard later: it appears among the notifications. Only the main projector's
actions and log are counted.

Time: each wire step costs the fake time a client waits (a silent connect 1 s, no greeting 2 s, no end 2 s,
  no 4660 reply 1 s); key, event, set, fault, clear and release are followed by a 30 ms settle in every runner.

Placeholders only: projector 10.0.2.160, controller 10.0.2.10, MAC 00:00:5e:00:53:01 (another unit :02),
password TEST-PASSWORD-NOT-REAL (a wrong one is that text reversed, computed, never written). Nothing binds
or sends off 127.0.0.1.

Run: python3 -m unittest discover -s tools/tests -p test_fakepj_scenarios.py -v
"""

import concurrent.futures
import contextlib
import hashlib
import json
import os
import re
import select
import socket
import sys
import threading
import time
import unittest
from unittest import mock

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(TOOLS)
sys.path.insert(0, TOOLS)

SCENARIOS = os.path.join(ROOT, "tests", "fixtures", "projector_scenarios.json")
DESIGN = os.path.join(ROOT, "docs", "fake-projector-design.md")
REREAD = os.path.join(ROOT, "docs", "research", "08-firmware-reread.md")

try:
    from fakepj import model  # noqa: E402
except ImportError as error:  # agent F1's module is not there yet
    model = None
    MODEL_MISSING = "tools/fakepj/model.py (agent F1) cannot be imported yet: %s" % error
else:
    MODEL_MISSING = None

try:
    from fakepj import server, wire  # noqa: E402
except ImportError as error:
    server = wire = None
    SERVER_MISSING = "tools/fakepj/server.py or wire.py (agent F2) cannot be imported yet: %s" % error
else:
    SERVER_MISSING = None

PASSWORD = "TEST-PASSWORD-NOT-REAL"
WRONG_PASSWORD = PASSWORD[::-1]  # a wrong one: the placeholder reversed (no other password is written)
CONTROLLER = "10.0.2.10"
MAIN_HOST = "10.0.2.160"  # the main projector's address (the unit-less default of a `host`)
SEARCH_SOURCE_PORT = 50000  # the model run's stand-in for the controller's ephemeral port
UDP_PORT = 4352  # the controller's port a search reply goes to (08 R2.4), and where notifications arrive
LOOPBACK = "127.0.0.1"

CONNECT_S = 1.0
GREETING_S = 2.0
COLLECT_S = 2.0
K01_S = 1.0
UDP_S = 0.2
SETTLE_S = 0.03

PROFILES = ("ltv3500pro", "fixed", "round_timing", "k01_late", "other_model", "other_line", "other_brand", "imitator")
LEVELS = ("model", "server")
STARTS = ("on", "standby", "off")
SCENARIO_KEYS = {"id", "rules", "profile", "level", "start", "set", "steps", "note", "units", "also_at"}
UNIT_KEYS = {"host", "profile", "start", "set"}
# Each step: its action key, the other keys it may carry, the keys its expect may carry.
STEPS = {
    "pjlink": ({"auth", "host", "expect"}, {"connect", "greeting", "greeting_seed", "reply", "end"}),
    "pjlink_lines": (
        {"auth", "same_write", "host", "expect"},
        {"connect", "greeting", "greeting_seed", "replies", "end"},
    ),
    "pjlink_hold": ({"host", "expect"}, {"connect", "greeting", "greeting_seed"}),
    "release": (set(), set()),
    "k01": ({"conn", "host", "expect"}, {"reply"}),
    "k01_writes": ({"conn", "gap_ms", "host", "expect"}, {"reply"}),
    "udp": ({"host", "broadcast", "expect"}, {"datagrams"}),
    "wol": ({"expect"}, {"verdict"}),
    "key": ({"repeat", "unit"}, set()),
    "event": ({"args", "unit"}, set()),
    "set": ({"value", "unit"}, set()),
    "fault": ({"server", "params", "count", "match", "unit"}, set()),
    "clear": ({"unit"}, set()),
    "advance_s": (set(), set()),
    "inject": ({"from", "from_port"}, set()),
    "expect_state": ({"unit"}, set()),
    "expect_actions": (set(), set()),
    "expect_notifications": (set(), set()),
    "expect_count": (set(), set()),
}
SERVER_ONLY_STEPS = {"pjlink_hold", "release"}
WIRE_STEPS = {
    "pjlink",
    "pjlink_lines",
    "pjlink_hold",
    "k01",
    "k01_writes",
    "udp",
    "wol",
}  # the client waits on the fake
MODEL_FAULTS = {"boot_hang", "slow_boot", "ui_busy"}  # §5: the faults the model takes
FAULTS = MODEL_FAULTS | {
    "holder", "wedged", "greeting_delay", "reply_delay", "lose_reply", "reset_mid_reply", "boot_silent", "hung",
    "refuse", "blackhole", "k01_close", "udp_drop", "wol_ignore",
}  # fmt: skip
EVENTS = {
    "mains_off", "mains_on", "firmware_update", "factory_reset", "connectivity_change", "signal", "foreground",
    "replace_unit", "address",
}  # fmt: skip
KEYS = {
    "power", "up", "down", "left", "right", "ok", "back", "menu", "settings", "home", "input", "vol_up", "vol_down",
    "mute", "pick_hdmi1", "pick_hdmi2", "pick_hdmi3", "pick_av",
}  # fmt: skip
MALFORMED = "pjlink.malformed_with_password"
# Where 08 adds a switch the design lacks, the value that stands for the design's own behaviour (the other value
# each such switch must be exercised at; booleans take both values by themselves).
DESIGN_BEHAVIOUR = {
    "pjlink.rcnc_terminator": "\r",  # PJ16: every reply ends in one CR
    "pjlink.svol_reply": "ok",  # §2.4: %2SVOL=OK
    MALFORMED: "erra",  # PJ10: no digest is a mismatch, PJLINK ERRA
    "udp.ackn_terminator": "\r",  # PU2: %2ACKN=<mac> + CR
    "k01.accept_pause_ms": 0,  # K2: no pause
}
PLACEHOLDER_HOSTS = re.compile(r"^(?:10\.0\.2\.(?:160|161|162|10|170|255)|192\.0\.2\.\d{1,3}|127\.0\.0\.1)$")
PLACEHOLDER_MACS = {"00:00:5e:00:53:01", "00:00:5e:00:53:02"}

_MISSING = object()


# --- the documents --------------------------------------------------------------------------------------------


def read_text(path):
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def load_scenarios():
    with open(SCENARIOS, encoding="utf-8") as handle:
        return json.load(handle)


def design_rules(text=None):
    """Every rule id the design defines: a list item that opens with it in bold ("- **PW3 Full shutdown.**")."""
    text = read_text(DESIGN) if text is None else text
    return set(re.findall(r"^\s*- \*\*((?:PW|AV|ST|ID|PJ|PU|K|WL)\d+)\b", text, re.M))


def parse_value(token, as_string=False):
    """A value of a switch table: `text` is a string (the design's convention), bare true/false/null/numbers
    are JSON; with as_string false a backticked token that parses as JSON is JSON (08's convention)."""
    token = token.strip()
    if token.startswith("`") and token.endswith("`"):
        inner = token[1:-1]
        if as_string:
            return inner
        try:
            return json.loads(inner)
        except ValueError:
            return inner
    return json.loads(token)


EXCLUDED_ROWS = re.compile(r"(timing|k01_queries|identity|k01_table|volume\.(?:max|step))\b")


def design_table(text=None):
    """{switch: [default, alternatives...]} for every row of §1.7 that names switches and a value
    ("`silent` [`refused`]", "true [false]", "`30`"); timing.*, k01_queries.* and volume.* are left out."""
    text = read_text(DESIGN) if text is None else text
    section = text.split("### 1.7 Profile switches", 1)[1].split("### 1.8", 1)[0]
    found = {}
    for names, cell in re.findall(r"^\| (`[^|]+`) \| ([^|]+) \|", section, re.M):
        names = re.findall(r"`([^`]+)`", names)
        if any(EXCLUDED_ROWS.match(n) for n in names):
            continue
        default, _, others = cell.partition("[")
        try:
            values = [parse_value(default, as_string=True)]
            if others:
                values += [parse_value(v, as_string=True) for v in others.split("]", 1)[0].split(",")]
        except ValueError:
            continue
        for name in names:
            found[name] = values
    return found


def design_switches(text=None):
    """§1.7's switches with two or more values."""
    return {name: values for name, values in design_table(text).items() if len(values) >= 2}


def reread_switches(text=None):
    """From 08's last table: ({switch: [values 08 names]}, {switches it supersedes}). A row's first backticked
    token is its value; a "split" row names the switches that replace it, with their values."""
    text = read_text(REREAD) if text is None else text
    section = text.split("## Values for", 1)[1].split("\n## ", 1)[0]
    found, superseded = {}, set()
    for first, cell in re.findall(r"^\| ((?:new: )?`[^|]+`) \| ([^|]+) \|", section, re.M):
        names = re.findall(r"`([^`]+)`", first)
        if any(EXCLUDED_ROWS.match(n) or "<" in n for n in names):
            continue
        if cell.strip().startswith("split"):
            superseded.update(names)
            for name, value in re.findall(r"`([a-z0-9_.]+)` = (true|false)", cell):
                found.setdefault(name, []).append(json.loads(value))
            continue
        tokens = re.findall(r"`[^`]*`", cell)
        bare = re.match(r"\s*the value ([A-Za-z0-9_]+)", cell)
        if bare:
            tokens = ["`%s`" % bare.group(1)]
        if not tokens:
            continue
        for name in names:
            found.setdefault(name, []).append(parse_value(tokens[0]))
    return found, superseded


def required_switch_values(design=None, reread=None):
    """{switch: [values]}: every switch with two or more values once §1.7 and 08's table are merged (08's value
    in the type of the design's default), booleans at both values, and for a switch 08 adds, the value that
    stands for the design's behaviour. Every one of them some scenario must set explicitly."""
    values = {name: list(v) for name, v in design_table(design).items()}
    added, _superseded = reread_switches(reread)  # a switch 08 splits stays: the design and the fake keep it
    for name, new in added.items():
        known = values.setdefault(name, [])
        for value in new:
            if known and isinstance(known[0], str) and not isinstance(value, str) and value is not None:
                value = str(value)
            if not any(same(value, k) for k in known):
                known.append(value)
    for name, known in values.items():
        if known and all(isinstance(v, bool) for v in known):
            known += [v for v in (True, False) if v not in known]
        if name in DESIGN_BEHAVIOUR and not any(same(DESIGN_BEHAVIOUR[name], k) for k in known):
            known.append(DESIGN_BEHAVIOUR[name])
    return {name: v for name, v in values.items() if len(v) >= 2}


# --- helpers ----------------------------------------------------------------------------------------------------


def same(a, b):
    """JSON equality: true and 1 differ, 1 and 1.0 do not."""
    if isinstance(a, bool) or isinstance(b, bool):
        return isinstance(a, bool) and isinstance(b, bool) and a == b
    if isinstance(a, dict) and isinstance(b, dict):
        return a.keys() == b.keys() and all(same(a[k], b[k]) for k in a)
    if isinstance(a, (list, tuple)) and isinstance(b, (list, tuple)):
        return len(a) == len(b) and all(same(x, y) for x, y in zip(a, b, strict=True))
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return a == b
    return type(a) is type(b) and a == b


def lookup(node, path):
    for part in str(path).split("."):
        if isinstance(node, dict) and part in node:
            node = node[part]
        elif isinstance(node, list) and part.isdigit() and int(part) < len(node):
            node = node[int(part)]
        else:
            return _MISSING
    return node


def show(value):
    if value is _MISSING:
        return "(absent)"
    return json.dumps(value, sort_keys=True, ensure_ascii=False)


def to_bytes(text):
    return None if text is None else text.encode("latin-1")


def to_text(data):
    return None if data is None else bytes(data).decode("latin-1")


def magic_packet(mac):
    raw = bytes.fromhex(mac.replace(":", ""))
    return b"\xff" * 6 + raw * 16


def digest_for(seed, password):
    return hashlib.md5((seed + password).encode("utf-8")).hexdigest()


def seed_shape(greeting, case):
    """Whether a greeting is "PJLINK 1 " + 8 hex digits of `case` + CR."""
    if greeting is None:
        return False
    match = re.fullmatch(r"PJLINK 1 ([0-9A-Fa-f]{8})\r", greeting)
    if not match:
        return False
    seed = match.group(1)
    return seed == (seed.lower() if case == "lower" else seed.upper())


def split_line(buf):
    """PJ5's line reader on one buffer: (line, rest) at the first CR, LF or CR LF; (None, buf) without one."""
    for i, byte in enumerate(buf):
        if byte in (0x0D, 0x0A):
            end = i + 2 if byte == 0x0D and buf[i + 1 : i + 2] == b"\n" else i + 1
            return buf[:i], buf[end:]
    return None, buf


def action_kind(step):
    keys = [k for k in step if k in STEPS]
    return keys[0] if len(keys) == 1 else None


def describe(step):
    kind = action_kind(step)
    value = step.get(kind)
    return "%s %s" % (kind, json.dumps(value, ensure_ascii=False)) if value is not None else kind


def notify_configured(scenario):
    """Whether the scenario has a notification address at any point (the runners keep a 4352 listener then)."""
    if scenario.get("set", {}).get("settings.notify_ip"):
        return True
    return any(s.get("set") == "settings.notify_ip" and s.get("value") for s in scenario["steps"])


def needs_silent(scenario):
    for step in scenario["steps"]:
        expect = step.get("expect") or {}
        if expect.get("connect") == "silent":
            return True
        if step.get("expect_state") and "silent" in step["expect_state"].values():
            return True
    return False


class ScenarioFailure(AssertionError):
    pass


class Conn:
    """The opaque per-connection object the model keeps a session on (model runs)."""


# --- the runner -------------------------------------------------------------------------------------------------


class Runner:
    """One scenario on one fake. Subclasses say how each kind of step reaches it."""

    def __init__(self, scenario):
        self.scenario = scenario
        self.notes = []
        self.listen_4352 = notify_configured(scenario)

    def run(self):
        for number, step in enumerate(self.scenario["steps"], 1):
            found = self.step(step)
            if found:
                raise ScenarioFailure(
                    "%s step %d (%s):\n  %s" % (self.scenario["id"], number, describe(step), "\n  ".join(found))
                )

    def step(self, step):
        kind = action_kind(step)
        expect = step.get("expect") or {}
        host = step.get("host")
        if kind == "pjlink":
            got = self.pjlink([to_bytes(step["pjlink"])], False, step.get("auth", "none"), host)
            return self.compare_exchange(expect, got)
        if kind == "pjlink_lines":
            got = self.pjlink([to_bytes(x) for x in step["pjlink_lines"]], step.get("same_write", False),
                              step.get("auth", "none"), host)  # fmt: skip
            return self.compare_exchange(expect, got)
        if kind == "pjlink_hold":
            return self.compare_exchange(expect, self.hold(step["pjlink_hold"], host))
        if kind == "release":
            self.release(step["release"])
        elif kind in ("k01", "k01_writes"):
            writes = [step["k01"]] if kind == "k01" else step["k01_writes"]
            want = expect.get("reply", _MISSING)
            got = self.k01(step.get("conn", "a"), [to_bytes(w) for w in writes], step.get("gap_ms", 0),
                           None if want is _MISSING else to_bytes(want), host)  # fmt: skip
            got = to_text(got)
            if want is not _MISSING and got != want:
                return ["reply: expected %s, got %s" % (show(want), show(got))]
            return []
        elif kind == "udp":
            want = expect.get("datagrams")
            got = [to_text(d) for d in self.udp(to_bytes(step["udp"]), len(want or ()), host,
                                                step.get("broadcast") is True)]  # fmt: skip
            if want is not None and sorted(got) != sorted(want):
                return ["datagrams: expected %s, got %s" % (show(want), show(got))]
            return []
        elif kind == "wol":
            got = self.wol(step["wol"], "verdict" in expect)
            if "verdict" in expect and got != expect["verdict"]:
                return ["verdict: expected %s, got %s" % (show(expect["verdict"]), show(got))]
            return []
        elif kind == "advance_s":
            self.advance(float(step["advance_s"]))
            return []
        elif kind == "expect_state":
            state = self.state(step.get("unit"))
            out = []
            for path, want in step["expect_state"].items():
                got = lookup(state, path)
                if got is _MISSING or not same(got, want):
                    out.append("state %s: expected %s, got %s" % (path, show(want), show(got)))
            return out
        elif kind == "expect_actions":
            got = self.actions_since()
            return [] if got == step["expect_actions"] else [
                "actions: expected %s, got %s" % (show(step["expect_actions"]), show(got))]  # fmt: skip
        elif kind == "expect_notifications":
            got = self.notifications_since(len(step["expect_notifications"]))
            want = step["expect_notifications"]
            return [] if got == want else ["notifications: expected %s, got %s" % (show(want), show(got))]
        elif kind == "expect_count":
            spec = step["expect_count"]
            got = self.count(spec["filter"])
            return [] if got == spec["equals"] else [
                "count %s: expected %s, got %s" % (show(spec["filter"]), spec["equals"], got)]  # fmt: skip
        else:
            self.control(kind, step)
        if kind in ("key", "event", "set", "fault", "clear", "release"):
            self.settle()
        return []

    @staticmethod
    def compare_exchange(expect, got):
        out = []
        for key in ("connect", "greeting", "reply", "end"):
            if key not in expect:
                continue
            want = expect[key]
            accepted = want if key == "end" and isinstance(want, list) else [want]
            if got.get(key) not in accepted:
                text = " or ".join(show(w) for w in accepted)
                out.append("%s: expected %s, got %s" % (key, text, show(got.get(key))))
        if "greeting_seed" in expect and not seed_shape(got.get("greeting"), expect["greeting_seed"]):
            out.append("greeting: expected PJLINK 1 with a %s-case seed, got %s"
                       % (expect["greeting_seed"], show(got.get("greeting"))))  # fmt: skip
        if "replies" in expect:
            want = "".join(expect["replies"])
            have = got.get("reply") or ""
            if have != want:
                out.append("replies: expected %s, got %s" % (show(expect["replies"]), show(have)))
        return out


class ModelRunner(Runner):
    """The scenario on model.Projector with a ManualClock: this runner plays the servers' part (port modes,
    the line reader, the client's waits) exactly as the format above says. The main projector and each of the
    scenario's `units` share one clock; a connect or datagram goes to the unit that answers at the address named."""

    def __init__(self, scenario):
        super().__init__(scenario)
        self.clock = model.ManualClock()
        self.p = model.Projector(scenario["profile"], self.clock, start=scenario["start"],
                                 overrides=dict(scenario.get("set") or {}) or None,
                                 host=MAIN_HOST, also_at=tuple(scenario.get("also_at") or ()))  # fmt: skip
        self.units = [self.p]
        for number, unit in enumerate(scenario.get("units") or (), 2):
            self.units.append(
                model.Projector(unit.get("profile", scenario["profile"]), self.clock, pj_id="pj%d" % number,
                                start=unit.get("start", scenario["start"]),
                                overrides=dict(unit.get("set") or {}) or None, host=unit["host"])
            )  # fmt: skip
        self.k01_conns = {}
        self.pending = []  # [(due fake s, payload bytes)]: datagrams a unit will deliver to this runner's sockets
        self.window = None  # a udp step's datagrams while it collects
        self.seen_seq = self._last_seq()

    def _last_seq(self):
        seqs = [getattr(a, "seq", 0) for a in self.p.actions]
        return max(seqs) if seqs else 0

    def unit_for(self, host):
        """The unit that answers at `host` (the first, when two claim it), or None: silent."""
        want = host or self.p.host
        for unit in self.units:
            if want in unit.hosts:
                return unit
        return None

    def deliver_due(self):
        now = self.clock.now()
        due = [item for item in self.pending if item[0] <= now]
        if due:
            self.pending = [item for item in self.pending if item[0] > now]
            for _when, payload in sorted(due, key=lambda item: item[0]):
                if self.window is not None:
                    self.window.append(payload)  # bytes: the udp step compares texts itself
                else:
                    self.notes.append(to_text(payload))

    def drain(self):
        for unit in self.units:
            for _dest, payload in unit.take_outbox() or ():
                self.notes.append(to_text(payload))
        self.deliver_due()

    def wait(self, s):
        if s > 0:
            self.clock.advance(s)
        for unit in self.units:
            unit.sync()
        self.drain()

    def settle(self):
        self.wait(SETTLE_S)

    def advance(self, s):
        self.p.event("advance", s=s)
        self.wait(0)

    def pjlink(self, lines_, same_write, how, host=None):
        unit = self.unit_for(host)
        if unit is None:  # an address nobody holds
            self.wait(CONNECT_S)
            return {"connect": "silent"}
        mode = unit.ports()["pjlink"]
        if mode == "refused":
            return {"connect": "refused"}
        if mode == "silent":
            self.wait(CONNECT_S)
            return {"connect": "silent"}
        if mode != "serve":
            self.wait(GREETING_S)
            return {"connect": "ok", "greeting": None, "reply": None, "end": "open"}
        conn = Conn()
        greeting = unit.pjlink_greeting(conn)
        self.drain()
        prefix = b""
        if greeting.seed and how in ("good", "bad"):
            prefix = digest_for(greeting.seed, PASSWORD if how == "good" else WRONG_PASSWORD).encode("ascii")
        first = prefix + lines_[0]
        pending = list(lines_[1:])
        buf = first + b"".join(pending) if same_write else first
        if same_write:
            pending = []
        stream, end = b"", None
        while True:
            line, rest = split_line(buf)
            if line is None:
                self.wait(COLLECT_S)
                end = "open"
                break
            result = unit.pjlink_line(conn, line, greeting.seed)
            self.drain()
            if result.delay_s and result.delay_s > COLLECT_S:
                self.wait(COLLECT_S)  # the reply comes after the client gave up
                end = "open"
                break
            self.wait(result.delay_s or 0)
            if result.reply:
                stream += result.reply
            if result.close == "fin":
                # Bytes that came with the line are dropped (FIN); a line sent after the reply meets a closed
                # socket (RST): PJ5.
                end = "rst" if pending else "fin"
                break
            buf = rest
            if not buf:
                if pending:
                    buf = pending.pop(0)
                    continue
                self.wait(COLLECT_S)
                end = "open"
                break
        return {"connect": "ok", "greeting": to_text(greeting.data), "reply": to_text(stream) or None, "end": end}

    def hold(self, name, host=None):
        raise ScenarioFailure("pjlink_hold is a server-level step")

    def release(self, name):
        raise ScenarioFailure("release is a server-level step")

    def k01(self, name, writes, gap_ms, want, host=None):
        unit = self.unit_for(host)
        if unit is None:
            self.wait(CONNECT_S)
            return None
        mode = unit.ports()["k01"]
        if name not in self.k01_conns:
            if mode == "silent":
                self.wait(CONNECT_S)
                return None
            if mode == "refused":
                return None
            self.k01_conns[name] = Conn()
        if mode != "serve":
            self.wait(K01_S)
            return None
        conn = self.k01_conns[name]
        reply = b""
        for i, chunk in enumerate(writes):
            if i:
                self.wait(gap_ms / 1000.0)
            result = unit.k01_chunk(conn, chunk)
            self.drain()
            delay = result.delay_s or 0
            if result.reply and delay <= K01_S:
                reply += result.reply
        self.wait(K01_S if not reply else 0)
        return reply or None

    def udp(self, data, expected, host=None, broadcast=False):
        """The datagram to the unit at `host`, or (a broadcast) to every unit once per address it answers at,
        from this runner's search port; what comes back within UDP_S (a reply with a delay lands later: it is
        a notification then, as in the Lua runner). The window ends early once `expected` replies are in."""
        src = (CONTROLLER, SEARCH_SOURCE_PORT)
        if broadcast:
            targets = [unit for unit in self.units for _ in unit.hosts]
        else:
            unit = self.unit_for(host)
            targets = [] if unit is None else [unit]
        self.window = []
        for unit in targets:
            if unit.ports()["udp"] != "serve":
                continue
            for dest, payload, delay in unit.udp_in(data, src, broadcast=broadcast) or ():
                port = tuple(dest)[1]
                if port == SEARCH_SOURCE_PORT or (port == UDP_PORT and self.listen_4352):
                    self.pending.append((self.clock.now() + (delay or 0.0), payload))
        self.drain()
        end = self.clock.now() + UDP_S
        while not (expected and len(self.window) >= expected):
            now = self.clock.now()
            due = [when for when, _ in self.pending if when <= end]
            step = (min(due) if due else end) - now
            if step <= 0 and not due:
                break
            self.wait(max(step, 0.0))
            if self.clock.now() >= end:
                break
        got, self.window = self.window, None
        return got

    def wol(self, mac, wanted):
        if self.p.state()["power"] == "mains_off":
            return None  # WL1: no listener
        result = self.p.wol_in(magic_packet(mac))
        self.drain()
        return result.verdict

    def target(self, step):
        number = step.get("unit")
        return self.p if number is None else self.units[number - 1]

    def control(self, kind, step):
        unit = self.target(step)
        if kind == "key":
            for _ in range(int(step.get("repeat") or 1)):
                unit.key(step["key"])
        elif kind == "event":
            unit.event(step["event"], **(step.get("args") or {}))
        elif kind == "set":
            unit.set(step["set"], step["value"])
        elif kind == "fault":
            unit.model_fault(step["fault"], **(step.get("params") or {}))
        elif kind == "clear":
            unit.clear_model_fault(step["clear"])
        elif kind == "inject":  # PU8: heard only where the runner holds UDP 4352
            if self.listen_4352:
                self.notes.append(step["inject"])
        self.wait(0)

    def state(self, unit=None):
        return (self.p if unit is None else self.units[unit - 1]).state()

    def actions_since(self):
        new = [a for a in self.p.actions if getattr(a, "seq", 0) > self.seen_seq]
        self.seen_seq = self._last_seq()
        return [str(a) for a in new]

    def notifications_since(self, expected):
        self.drain()
        got, self.notes = self.notes, []
        return got

    def count(self, filt):
        if set(filt) != {"action"}:
            raise ScenarioFailure("a model run counts actions only, not %s" % show(filt))
        return sum(1 for a in self.p.actions if str(a) == filt["action"])


class StepClock:
    """The servers' clock in a scenario run: real time, but only while the runner is waiting on the projector (a
    wire step, a settle, a wait for a notification); between those it stands still. So `advance_s 4.9` and a check
    of the state mean 4.9 s, as in the model run and the Lua runner, and not 4.9 s plus the real time the runner
    spent reading sockets. Used as the `monotonic` of a model.ScaledClock at time scale 1."""

    def __init__(self):
        self._lock = threading.Lock()
        self._paused_at = time.monotonic()
        self._frozen = 0.0  # the real seconds the clock stood still

    def monotonic(self):
        with self._lock:
            return (time.monotonic() if self._paused_at is None else self._paused_at) - self._frozen

    def resume(self):
        with self._lock:
            if self._paused_at is not None:
                self._frozen += time.monotonic() - self._paused_at
                self._paused_at = None

    def pause(self):
        with self._lock:
            if self._paused_at is None:
                self._paused_at = time.monotonic()

    @contextlib.contextmanager
    def running(self):
        self.resume()
        try:
            yield
        finally:
            self.pause()


class ServerRunner(Runner):
    """The scenario on server.ProjectorServer over real loopback sockets at time scale 1, through wire's clients.
    The notification address, when the scenario has one, is this runner's own UDP socket (§7.7), which also
    stands for the controller's port 4352 that a search reply goes to (08 R2.4, search_reply_port)."""

    def __init__(self, scenario):
        super().__init__(scenario)
        self.socks = []
        self.stepclock = StepClock()
        self.clock = model.ScaledClock(1.0, monotonic=self.stepclock.monotonic)  # one clock for every unit
        self.notify_sock = self._udp_socket() if self.listen_4352 else None
        self.search_sock = self._udp_socket()
        self.pj = self._start(scenario, scenario["profile"], 1, MAIN_HOST, tuple(scenario.get("also_at") or ()))
        self.units = [self.pj]
        for number, unit in enumerate(scenario.get("units") or (), 2):
            self.units.append(
                self._start(
                    {"set": unit.get("set"), "start": unit.get("start", scenario["start"])},
                    unit.get("profile", scenario["profile"]),
                    number,
                    unit["host"],
                    (),
                )
            )
        self.ports = self.pj.ports
        self.holds = {}
        self.k01_conns = {}
        self.seen_seq = self._last_seq()

    def _start(self, scenario, profile, number, host, also_at):
        options = {"set": dict(scenario.get("set") or {}), "start": scenario["start"], "time_scale": 1.0,
                   "pj_id": "pj%d" % number, "host": host, "also_at": also_at, "clock": self.clock}  # fmt: skip
        if options["set"].pop("settings.notify_ip", None):
            options["notify"] = (LOOPBACK, self.notify_sock.getsockname()[1])
        if self.notify_sock is not None:
            options["search_reply_port"] = self.notify_sock.getsockname()[1]
        started = server.start(profile, **options)
        self.started = getattr(self, "started", []) + [started]
        return started

    def unit_for(self, host):
        """The unit that answers at `host` (the first, when two claim it), or None: silent."""
        want = host or self.pj.get("host")
        for unit in self.units:
            if want in unit.get("hosts"):
                return unit
        return None

    def _udp_socket(self):
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.bind((LOOPBACK, 0))
        self.socks.append(sock)
        return sock

    def _last_seq(self):
        acts = self.pj.actions()
        return acts[-1]["seq"] if acts else 0

    def close(self):
        for sock in list(self.holds.values()):
            sock.close()
        for conn in self.k01_conns.values():
            conn.close()
        try:
            for started in getattr(self, "started", ()):
                started.stop()
        finally:
            for sock in self.socks:
                sock.close()

    @staticmethod
    def _read(sock, timeout):
        out = []
        deadline = time.monotonic() + timeout
        while True:
            left = deadline - time.monotonic()
            ready, _, _ = select.select([sock], [], [], max(0.0, left))
            if not ready:
                return out
            out.append(sock.recvfrom(65535)[0])
            deadline = min(deadline, time.monotonic() + 0.005)

    def drain(self):
        if self.notify_sock is not None:
            self.notes += [to_text(d) for d in self._read(self.notify_sock, 0)]

    def step(self, step):
        if action_kind(step) in WIRE_STEPS:
            with self.stepclock.running():
                return super().step(step)
        return super().step(step)

    def settle(self):
        with self.stepclock.running():
            time.sleep(SETTLE_S)

    def advance(self, s):
        self.pj.event("advance", s=s)

    def pjlink(self, lines_, same_write, how, host=None):
        self.drain()
        unit = self.unit_for(host)
        if unit is None:  # an address nobody holds: a connect that times out
            time.sleep(CONNECT_S)
            return {"connect": "silent"}
        options = {"connect_timeout": CONNECT_S, "greeting_timeout": GREETING_S, "reply_timeout": COLLECT_S}
        if how == "good":
            options["password"] = PASSWORD
        elif how == "bad":
            options["password"] = WRONG_PASSWORD
        if len(lines_) > 1:
            options.update(then_send=lines_[1], same_write=same_write)
        t = wire.pjlink_exchange(LOOPBACK, unit.ports["pjlink"], lines_[0], **options)

        def raw(field):
            return None if t.get(field) is None else to_text(wire.unescape(t[field]))

        return {"connect": t["connect"], "greeting": raw("greeting"), "reply": raw("reply"), "end": t.get("end")}

    def hold(self, name, host=None):
        got = {"connect": None, "greeting": None}
        unit = self.unit_for(host)
        if unit is None:
            time.sleep(CONNECT_S)
            got["connect"] = "silent"
            return got
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.settimeout(CONNECT_S)
        try:
            sock.connect((LOOPBACK, unit.ports["pjlink"]))
        except ConnectionRefusedError:
            sock.close()
            got["connect"] = "refused"
            return got
        except OSError:
            sock.close()
            got["connect"] = "silent"
            return got
        got["connect"] = "ok"
        self.holds[name] = sock
        data, deadline = b"", time.monotonic() + GREETING_S
        while b"\r" not in data:
            left = deadline - time.monotonic()
            if left <= 0:
                break
            ready, _, _ = select.select([sock], [], [], left)
            if not ready:
                break
            try:
                chunk = sock.recv(256)
            except OSError:
                break
            if not chunk:
                break
            data += chunk
        got["greeting"] = to_text(data) if data else None
        return got

    def release(self, name):
        sock = self.holds.pop(name, None)
        if sock is not None:
            sock.close()

    def k01(self, name, writes, gap_ms, want, host=None):
        conn = self.k01_conns.get(name)
        if conn is None:
            unit = self.unit_for(host)
            if unit is None:
                time.sleep(CONNECT_S)
                return None
            try:
                conn = wire.K01Conn(LOOPBACK, unit.ports["k01"], timeout=CONNECT_S)
            except OSError:
                return None
            self.k01_conns[name] = conn
        try:
            for i, chunk in enumerate(writes):
                if i:
                    time.sleep(gap_ms / 1000.0)
                conn.write(chunk)
            got = conn.read(timeout=K01_S, until=want) if want else conn.read(timeout=K01_S)
        except OSError:
            got = b""
        if got == b"" or conn.end:
            conn.close()
            self.k01_conns.pop(name, None)
        return got or None

    def udp(self, data, expected, host=None, broadcast=False):
        self.drain()
        source = self.search_sock.getsockname()
        if broadcast:
            # A broadcast cannot reach a loopback socket: it is handed to each unit once per address it answers at,
            # through the one door the socket bridge uses (the filtered network never delivers a search).
            for unit in self.units:
                for _ in unit.get("hosts"):
                    unit.udp_datagram(data, source, broadcast=True)
        else:
            unit = self.unit_for(host)
            if unit is not None:
                self.search_sock.sendto(data, (LOOPBACK, unit.ports["udp"]))
        socks = [s for s in (self.search_sock, self.notify_sock) if s is not None]
        got, deadline = [], time.monotonic() + UDP_S
        while True:
            left = deadline - time.monotonic()
            if left <= 0 or (expected and len(got) >= expected):
                break
            ready, _, _ = select.select(socks, [], [], left)
            for sock in ready:
                got.append(sock.recvfrom(65535)[0])
        for sock in socks:
            got += self._read(sock, 0.05 if expected else 0)
        return got

    def wol(self, mac, wanted):
        before = self.pj.count(kind="wol")
        wire.send_magic(LOOPBACK, self.ports["wol"][0], mac)
        deadline = time.monotonic() + (1.0 if wanted else 0.3)
        while time.monotonic() < deadline:
            if self.pj.count(kind="wol") > before:
                return self.pj.entries(kind="wol")[-1].get("verdict")
            time.sleep(0.005)
        return None

    def target(self, step):
        number = step.get("unit")
        return self.pj if number is None else self.units[number - 1]

    def control(self, kind, step):
        unit = self.target(step)
        if kind == "key":
            unit.key(step["key"], repeat=int(step.get("repeat") or 1))
        elif kind == "event":
            unit.event(step["event"], **(step.get("args") or {}))
        elif kind == "set":
            if step["set"] == "settings.notify_ip" and step["value"]:
                unit.set_notify((LOOPBACK, self.notify_sock.getsockname()[1]))
            else:
                unit.set(step["set"], step["value"])
        elif kind == "fault":
            unit.fault(step["fault"], server=step.get("server"), count=step.get("count"),
                       match=step.get("match"), **(step.get("params") or {}))  # fmt: skip
        elif kind == "clear":
            unit.clear_faults(step["clear"])
        elif kind == "inject":  # PU8: heard only where the runner holds UDP 4352
            if self.notify_sock is not None:
                self.notes.append(step["inject"])

    def state(self, unit=None):
        return (self.pj if unit is None else self.units[unit - 1]).state()

    def actions_since(self):
        new = self.pj.actions(since=self.seen_seq)
        new = [a for a in new if a["seq"] > self.seen_seq]
        if new:
            self.seen_seq = new[-1]["seq"]
        return [a["action"] for a in new]

    def notifications_since(self, expected):
        socks = [s for s in (self.notify_sock, self.search_sock) if s is not None]
        for sock in socks:
            self.notes += [to_text(d) for d in self._read(sock, 0.02)]
        if len(self.notes) < expected:  # wait for the rest, the fake time running as the Lua runner's pump does
            with self.stepclock.running():
                deadline = time.monotonic() + 0.2
                while len(self.notes) < expected and time.monotonic() < deadline:
                    ready, _, _ = select.select(socks, [], [], max(0.0, deadline - time.monotonic()))
                    for sock in ready:
                        self.notes.append(to_text(sock.recvfrom(65535)[0]))
        for sock in socks:
            self.notes += [to_text(d) for d in self._read(sock, 0.02)]
        got, self.notes = self.notes, []
        return got

    def count(self, filt):
        return self.pj.count(**filt)


def run_one(runner_class, scenario):
    """None when the scenario passed, else the failure's text."""
    runner = None
    try:
        runner = runner_class(scenario)
        runner.run()
        return None
    except ScenarioFailure as failure:
        return str(failure)
    except Exception as error:  # noqa: BLE001 - the fake refused a step: that is the scenario's failure
        return "%s: %s: %s" % (scenario["id"], type(error).__name__, error)
    finally:
        if runner is not None and hasattr(runner, "close"):
            try:
                runner.close()
            except Exception:  # noqa: BLE001
                pass


def jobs():
    try:
        return max(1, int(os.environ.get("JOBS", "")))
    except ValueError:
        return max(1, len(os.sched_getaffinity(0)) if hasattr(os, "sched_getaffinity") else os.cpu_count() or 1)


def run_all(runner_class, scenarios):
    """{id: failure or None}, the scenarios run at once (each on its own fake and ports)."""
    with concurrent.futures.ThreadPoolExecutor(max_workers=min(jobs(), 32)) as pool:
        futures = {s["id"]: pool.submit(run_one, runner_class, s) for s in scenarios}
        return {sid: f.result() for sid, f in futures.items()}


# --- the tests --------------------------------------------------------------------------------------------------


class TestScenarioFile(unittest.TestCase):
    """The scenarios file, whatever the fakes do."""

    @classmethod
    def setUpClass(cls):
        cls.file = load_scenarios()
        cls.scenarios = cls.file["scenarios"]
        cls.rules = design_rules()

    def test_version_count_and_unique_ids(self):
        self.assertEqual(1, self.file["version"])
        ids = [s["id"] for s in self.scenarios]
        self.assertGreaterEqual(len(ids), 90, "§7.7: at least 90 scenarios")
        self.assertEqual(len(ids), len(set(ids)), "duplicate scenario ids")
        for sid in ids:
            self.assertRegex(sid, r"^SC-[A-Z]+-\d{3}$")

    def test_scenarios_follow_the_format(self):
        for s in self.scenarios:
            with self.subTest(scenario=s["id"]):
                self.assertLessEqual(set(s), SCENARIO_KEYS)
                self.assertLessEqual(SCENARIO_KEYS - {"note", "units", "also_at"}, set(s))
                self.assertIn(s["profile"], PROFILES)
                self.assertIn(s["level"], LEVELS)
                self.assertIn(s["start"], STARTS)
                self.assertIsInstance(s["set"], dict)
                self.assertTrue(s["steps"])
                self.check_network(s)
                for step in s["steps"]:
                    self.check_step(s, step)

    def check_network(self, s):
        """`units` and `also_at` (2026-12-03): other projectors and further addresses of the main one."""
        hosts = {MAIN_HOST}
        for unit in s.get("units", []):
            self.assertLessEqual(set(unit), UNIT_KEYS, unit)
            self.assertIn("host", unit)
            self.assertRegex(unit["host"], PLACEHOLDER_HOSTS)
            self.assertNotIn(unit["host"], hosts, "two units at one address")
            hosts.add(unit["host"])
            self.assertIn(unit.get("profile", s["profile"]), PROFILES)
            self.assertIn(unit.get("start", s["start"]), STARTS)
            self.assertIsInstance(unit.get("set", {}), dict)
        for host in s.get("also_at", []):
            self.assertRegex(host, PLACEHOLDER_HOSTS)
            self.assertNotIn(host, hosts, "a dual-homed address another unit holds")
            hosts.add(host)

    def check_step(self, s, step):
        kind = action_kind(step)
        self.assertIsNotNone(kind, "a step needs exactly one action: %s" % show(step))
        extra, expects = STEPS[kind]
        self.assertLessEqual(set(step) - {kind}, extra, step)
        if "host" in step:
            self.assertRegex(step["host"], PLACEHOLDER_HOSTS, step)
        if "unit" in step:
            self.assertIn(step["unit"], range(1, 2 + len(s.get("units", []))), "a unit the scenario does not name")
        if "broadcast" in step:
            self.assertIs(step["broadcast"], True)
            self.assertNotIn("host", step, "a broadcast goes to every unit")
        if kind == "inject":
            self.assertIsInstance(step["inject"], str)
            self.assertRegex(step.get("from", ""), PLACEHOLDER_HOSTS, "a forged datagram names its sender")
        self.assertLessEqual(set(step.get("expect") or {}), expects, step)
        value = step[kind]
        if kind in ("pjlink", "k01", "udp"):
            self.assertIsInstance(value, str)
            to_bytes(value)
        if kind == "pjlink_lines":
            self.assertEqual(2, len(value))
        if kind == "k01_writes":
            self.assertGreaterEqual(len(value), 2)
            self.assertGreaterEqual(step.get("gap_ms", 0), 50, "writes closer than 50 ms may coalesce")
        if "auth" in step:
            self.assertIn(step["auth"], ("none", "good", "bad"))
        if "end" in (step.get("expect") or {}):
            end = step["expect"]["end"]
            ends = end if isinstance(end, list) else [end]
            self.assertTrue(ends, step)
            self.assertLessEqual(set(ends), {"fin", "rst", "open"}, step)
        if kind == "key":
            self.assertIn(value, KEYS)
        if kind == "event":
            self.assertIn(value, EVENTS)
        if kind == "fault":
            self.assertIn(value, FAULTS)
            if value not in MODEL_FAULTS:
                self.assertEqual("server", s["level"], "%s is a server fault" % value)
        if kind == "clear":
            self.assertTrue(value is None or value in FAULTS)
        if kind == "advance_s":
            self.assertGreater(value, 0)
        if kind == "expect_count":
            self.assertEqual({"filter", "equals"}, set(value))
            if s["level"] == "model":
                self.assertEqual({"action"}, set(value["filter"]), "a model run counts actions only")
        if kind in SERVER_ONLY_STEPS:
            self.assertEqual("server", s["level"], "%s needs real sockets" % kind)
        if kind == "set":
            self.assertNotRegex(value, r"^k01_queries\.[a-z]+\.frame$", "§3.4: no invented query frame")

    def test_every_rule_in_a_scenario_and_every_scenario_rule_in_the_design(self):
        self.assertGreaterEqual(len(self.rules), 60, "the design lost its rules")
        used = set()
        for s in self.scenarios:
            self.assertTrue(s["rules"], s["id"])
            for rule in s["rules"]:
                self.assertIn(rule, self.rules, "%s names %s, which the design lacks" % (s["id"], rule))
                used.add(rule)
        self.assertEqual([], sorted(self.rules - used), "rules without a scenario")

    def test_every_multi_valued_switch_is_set_at_each_value(self):
        required = required_switch_values()
        for name in ("standby.ports", "pjlink.reply_class", "k01.out_of_range", "pjlink.rcnc_terminator"):
            self.assertIn(name, required, "the switch tables lost %s" % name)
        self.assertIn("firmware", required["pjlink.reply_class"])
        self.assertIn("ignore", required["k01.out_of_range"])
        explicit = {}
        for s in self.scenarios:
            for path, value in s["set"].items():
                if path.startswith("switches."):
                    explicit.setdefault(path[len("switches.") :], []).append(value)
        missing = []
        for name, values in sorted(required.items()):
            for value in values:
                if not any(same(value, v) for v in explicit.get(name, ())):
                    missing.append("%s = %s" % (name, show(value)))
        self.assertEqual([], missing, "switch values no scenario sets")

    def test_scenarios_set_only_known_switches(self):
        known = set(design_table()) | set(reread_switches()[0]) | {"volume.max", "volume.step"}
        for s in self.scenarios:
            for path in s["set"]:
                if path.startswith("switches."):
                    self.assertIn(path[len("switches.") :], known, "%s sets an unknown switch %s" % (s["id"], path))

    def test_placeholders_only(self):
        text = read_text(SCENARIOS)
        for host in re.findall(r"\b\d{1,3}(?:\.\d{1,3}){3}\b", text):
            self.assertRegex(host, PLACEHOLDER_HOSTS)
        for mac in re.findall(r"\b[0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5}\b", text):
            self.assertIn(mac.lower(), PLACEHOLDER_MACS)
        for word in re.findall(r"[A-Z-]*PASSWORD[A-Z-]*", text):
            self.assertEqual(PASSWORD, word)

    def test_level_server_scenarios_are_what_needs_sockets(self):
        server_level = [s for s in self.scenarios if s["level"] == "server"]
        self.assertTrue(server_level)
        for s in self.scenarios:
            kinds = {action_kind(step) for step in s["steps"]}
            faults = {step["fault"] for step in s["steps"] if "fault" in step}
            if s["level"] == "model":
                self.assertFalse(kinds & SERVER_ONLY_STEPS, s["id"])
                self.assertLessEqual(faults, MODEL_FAULTS, s["id"])


class TestDocumentParsers(unittest.TestCase):
    """The parsers the coverage tests rely on, on small texts."""

    def test_design_rules(self):
        text = "- **PW1 Start.** x\n  - **PW2** y\n- **XX9** no\nPW3 in prose\n- **K4 Matching**, z\n"
        self.assertEqual({"PW1", "PW2", "K4"}, design_rules(text))

    def test_design_switches(self):
        text = (
            "### 1.7 Profile switches\n\n| Switch | Default [others] | Mark | Settled by |\n| --- | --- | --- | --- |\n"
            "| `a.b` | `silent` [`refused`] | A | H7 |\n| `c` | true [false] | A | - |\n| `d` | null [30] | x | - |\n"
            "| `e` | `none` [`standby`, `toggle`] | U | G5 |\n| `f` | 50 | A | - |\n"
            "| `g` | `source` [`4352`] | A | C |\n"
            "### 1.8 Profiles\n"
        )
        found = design_switches(text)
        self.assertEqual(["silent", "refused"], found["a.b"])
        self.assertEqual([True, False], found["c"])
        self.assertEqual([None, 30], found["d"])
        self.assertEqual(["none", "standby", "toggle"], found["e"])
        self.assertEqual(["source", "4352"], found["g"])
        self.assertNotIn("f", found)

    def test_reread_switches(self):
        text = (
            "## Values for `x`\n\n| Key | Value | Basis |\n|---|---|---|\n"
            '| `p.a` | **new value `firmware`**: more | R2 |\n| new: `p.t` | `"\\r\\r"` | R2 |\n'
            "| new: `p.m` | the value server_dies: a fault | R2 |\n"
            "| `n.r` | split. **`n.x` = true**; **`n.y` = true**, so | R2 |\n| `k.m` | `100` | R3 |\n"
            "| `k01_queries.power.frame` … | **`null`** | R1 |\n| `a.b`, `a.c` | keep the defaults | G7 |\n"
            "\n## Still unknown\n"
        )
        found, superseded = reread_switches(text)
        self.assertEqual(["firmware"], found["p.a"])
        self.assertEqual(["\r\r"], found["p.t"])
        self.assertEqual(["server_dies"], found["p.m"])
        self.assertEqual([True], found["n.x"])
        self.assertEqual([100], found["k.m"])
        self.assertEqual({"n.r"}, superseded)
        self.assertNotIn("a.b", found)
        self.assertFalse(any(k.startswith("k01_queries") for k in found))

    def test_line_reader_and_seed_shape(self):
        self.assertEqual((b"%1POWR ?", b""), split_line(b"%1POWR ?\r"))
        self.assertEqual((b"%1POWR ?", b"x"), split_line(b"%1POWR ?\r\nx"))
        self.assertEqual((b"a", b"b\r"), split_line(b"a\nb\r"))
        self.assertEqual((None, b"abc"), split_line(b"abc"))
        self.assertTrue(seed_shape("PJLINK 1 0a1b2c3d\r", "lower"))
        self.assertFalse(seed_shape("PJLINK 1 0A1B2C3D\r", "lower"))
        self.assertTrue(seed_shape("PJLINK 1 0A1B2C3D\r", "upper"))
        self.assertFalse(seed_shape("PJLINK 1 0a1b2c3d \r", "lower"))
        self.assertEqual(102, len(magic_packet("00:00:5e:00:53:01")))

    def test_the_step_clock_runs_only_while_a_step_waits(self):
        real = [100.0]
        clock = StepClock()
        with mock.patch.object(time, "monotonic", lambda: real[0]):
            clock = StepClock()
            first = clock.monotonic()
            real[0] += 5  # the runner reads sockets: the fake does not age
            self.assertEqual(clock.monotonic(), first)
            with clock.running():
                real[0] += 2
                self.assertEqual(clock.monotonic(), first + 2)
            real[0] += 9
            self.assertEqual(clock.monotonic(), first + 2)
            clock.resume()
            clock.resume()  # idempotent
            real[0] += 1
            clock.pause()
            clock.pause()
            real[0] += 4
            self.assertEqual(clock.monotonic(), first + 3)
            scaled = model.ScaledClock(1.0, monotonic=clock.monotonic) if model else None
            if scaled is not None:
                scaled.advance(4.9)
                self.assertAlmostEqual(scaled.now(), 4.9)  # an advance is all that moves it between steps

    def test_same_keeps_booleans_apart_from_numbers(self):
        self.assertFalse(same(True, 1))
        self.assertTrue(same(None, None))
        self.assertTrue(same(30, 30.0))
        self.assertFalse(same("30", 30))


@unittest.skipIf(model is None, MODEL_MISSING)
class TestModelScenarios(unittest.TestCase):
    """Every scenario of level `model` against model.Projector: one subtest each."""

    def test_scenarios(self):
        scenarios = [s for s in load_scenarios()["scenarios"] if s["level"] == "model"]
        results = run_all(ModelRunner, scenarios)
        for s in scenarios:
            with self.subTest(scenario=s["id"]):
                if results[s["id"]]:
                    self.fail(results[s["id"]])


@unittest.skipIf(model is None or server is None, MODEL_MISSING or SERVER_MISSING)
class TestServerScenarios(unittest.TestCase):
    """Every scenario once against the servers on 127.0.0.1 (§7.7), many at once: one subtest each."""

    def test_scenarios(self):
        scenarios = load_scenarios()["scenarios"]
        silent_ok = server.net.silent_supported()
        runnable = [s for s in scenarios if silent_ok or not needs_silent(s)]
        results = run_all(ServerRunner, runnable)
        for s in scenarios:
            with self.subTest(scenario=s["id"]):
                if s["id"] not in results:
                    self.skipTest("this kernel cannot make a silent port (§7.1)")
                if results[s["id"]]:
                    self.fail(results[s["id"]])


if __name__ == "__main__":
    unittest.main()
