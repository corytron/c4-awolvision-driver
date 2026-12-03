"""The fake LTV-3500 Pro's state machine (docs/fake-projector-design.md §1 to §4): pure, no I/O, no threads.

Where the firmware re-read docs/research/08-firmware-reread.md differs from the design, 08 wins; its values
are the `ltv3500pro` profile's (tests/fixtures/fake_projector.json) and `fixed` keeps the design's for the
PJLink service. The model says what to send and when; the servers do the I/O, apply the port modes it reports
and keep the faults of §5 except the three it takes (boot_hang, slow_boot, ui_busy). Rules are cited by id
(PW3, AV4, PJ16, K4, WL3, ...) and 08's sections (R1.2, R2.2, ...). Placeholders only.

API (§9.1)
  Projector(profile, clock, *, pj_id="pj1", start=None, overrides=None, host="10.0.2.160", also_at=())
      profile: a resolved dict (profiles.resolve) or a profile's name; overrides: a run's dotted `set`;
      start: "on", "standby" or "off" (PW1; None takes the profile's start.power, "on" in every profile);
      host: the address the projector answers at, and also_at the others of a dual-homed one (ID4): labels,
      reported in state() as `host` and `hosts`
  p.sync()                                  apply every timeline step due by clock.now(), each at its own time
  p.next_due() -> float | None              fake time (s) of the next step or pending notification
  p.ports() -> {"pjlink": mode, "k01": mode, "udp": mode}     serve, backlog, refused, silent (§1.2)
  p.pjlink_greeting(conn) -> Greeting(data, seed, auth_timeout_s)
  p.pjlink_line(conn, line, seed) -> LineResult(reply, close, delay_s, order, cmd, verdict, actions)
  p.k01_chunk(conn, chunk) -> ChunkResult(reply, row, verdict, delay_s, order, actions)
  p.udp_in(data, src) -> [(dest, data, delay_s)]
  p.wol_in(data) -> WolResult(verdict, reason)
  p.take_outbox() -> [(dest, data)]         notifications now due (PU4 to PU6)
  p.key(name); p.event(name, **args); p.set(path, value); p.get(path)    key and event return their actions
  p.model_fault(kind, **params); p.clear_model_fault(kind=None) -> n      boot_hang, slow_boot, ui_busy
  p.state() -> dict;  p.actions (newest last);  p.history (newest last)

Also: p.profile (the resolved profile in force), p.switches (its flat switches), p.model_faults (a copy),
p.load_profile(profile, overrides=None) (POST /profile: another profile, the state kept); set() of a profile
path ("switches.<key>", "timing.*", "k01_queries.*") patches the profile in force.

Every method calls sync() first. `conn` is the server's object for one connection: the model keeps the session
on it (an attribute `_fakepj_session`, or a table of its own for objects that take none); a greeting starts a
new session. Times are fake seconds; a delay_s is fake time the server divides by its time scale.

Results: verdicts on a line are ok, unknown, undescribed, auth_failed and server_died (08 R2.1: a line with no
`%` while a password is set kills the PJLink server; LineResult.close is then "fin" and ports() shows pjlink
refused, udp silent until the service is re-created at the next network-up or cold boot). A chunk's verdict is
ok (a row matched, whatever it replied) or unmatched; its row is the table row's id, or "query:<name>".

Actions (§6.5) are strings (class Action) that also carry .seq, .t_s and .channel (pjlink, k01, remote, wol,
control, model). History entries are dicts {seq, t_s, what, power, phase, step, note}. Both lists keep their
last HISTORY_MAX entries; follow them by .seq / ["seq"], one counter for both. `keys` entries are
{"key": <Android name>, "channel": "remote" | "pjlink" | "k01"}. A `notify:<payload>` action names the payload
without its CR. The source "other" (LiveTV on a source outside the four, which `INPT ?` answers with 0) is
reachable only through set("source", "other").

PJLink parsing. pjlink.header "loose" (08 R2.1): the text before the first `%` is dropped (with a password it is
the digest), a line with no `%` is closed, the class and separator are not checked, and a line shorter than 7
characters from the `%` is closed; "strict" (the design): `%` and a digit at 0 and 1, at least 6 characters,
the digest the first 32. pjlink.reply_class "firmware" means 08 R2.2's table in full: its reply classes, its
parameter rules (POWR by the last character, INPT's pattern check with an unknown pair selecting HDMI 1, AVMT
exactly 9 characters, SVOL anything but 1 a step down, the query commands ignoring their parameter, RCNC 9 ERR2
and a non-digit closed) and its order (INPT and AVMT reply before they act); "research" and "echo" use the
design's §2.4 parameters with their classes. A line either table closes is "undescribed": closed, or ERR2 under
pjlink.errors spec or pjlink.undescribed_param err2.

4660 (08 R1.2, R3). k01.wildcard "prefix": the 5 or 6 fixed bytes only, the value bytes parsed with a sign
accepted and anything else 0 (digits3) or -1 (any2). k01.ack_before_effect: key, input and Power_Off rows ACK
before their effect (order reply_first, no injection wait). k01.out_of_range "ignore": the volume and picture
mode value rows do nothing and send nothing, whatever the value (stubs); "nak" and "clamp": the design's K6.

Notifications (PU5, 08 R2.4). At a network-up the PJLink service (while switched on) sends `%2POWR=1` then
`%2LKUP=<MAC>`: POWR=1 only at the first network-up of the process when notify.powr_once_per_process, LKUP at
every one when notify.lkup_each_network_up (else only the first); a resume counts as a network-up when
notify.at_resume. A boot whose power-on source differs from the stored one notifies `%2INPT=3x` at
picture_s when its network is up by then (AV8: a resume, not a cold boot). A process starts at a cold boot and
when a dead server's service is re-created; a run that starts on or in standby is a process that has sent both.
`%2INPT=3x` needs the input listener, which a process registers only when PJLink was on at its start
(notify.inpt_needs_boot_after_enable). The PJLink database keeps
`AVMT ?`'s value across reboots (08 R2.3); a factory reset (and an update with reset, and another unit with
factory settings) starts it again at pjlink.avmt_initial.

Added 2026-12-03 (v1-design.md §11.1, address-follow §12.7, power-timing §10.8, av-compliance §5.5), each a
switch with a default a hardware check sets, the same names and behaviour as the Lua fake (docs/fake-projector-
design.md PW13, AV9, ID4, PU7, PU8, PJ18): input.boot_stale_source (INPT ? answers the stored source's code while
the boot's foreground is still `boot`); udp.srch_filtered (a search to a broadcast address never arrives:
udp_in(..., broadcast=True) is dropped, a unicast one is answered) and udp.srch_delay_ms as a number or a range
[low, high], a seeded random delay inside it per search (an `other_brand` projector answers after 0 to 10 s);
mute.shared (the key's mute, remote and 4660, and AVMT's are one state or two: `muted_key` and `muted_avmt`,
`muted` true while either is), avmt10.unmutes (AVMT 10 clears the AVMT mute), volume.reachable_while_muted (a
volume step does nothing while muted when false), k01.ack_volume (the two 4660 volume-step rows answer no k01y
when false). The address event (PW13): with only a host the move is instant and silent (the projector's `host`
changes, `hosts` follows); with down_s or notify it is a change of IP address: the link is down for down_s (default
0, every port silent, PW11) and then a network-up runs from the new address (`%2POWR=1` only the first time of the
process, `%2LKUP=<mac>`), unless notify is false (the outage happens, nothing is sent) or udp.lkup_on_address_change
is off (no connectivity change at all: no network-up, no notification, no restart of the service). The address is a
label (the socket bridge routes by it): the model starts at `host` (default 10.0.2.160) and answers at `hosts`.

Settled by the hardware session of 2026-12-03 (docs/fake-projector-design.md PW14, PW15, PW6, §8.5; issue #30), the
same names and behaviour as the Lua fake. The power key (the remote's, 4660's Power_Off) first raises a
confirmation dialog while power_off.dialog (foreground `dialog`, `INPT ?` reads ERR3, every port still serves, a
countdown of timing.to_standby.dialog_s), then the ports close ports_close_s after its end and the unit is silent
done_s after it; an OK during it (Android's `enter`, 4660's U004; also `dpad_center` with power_off.ok_keys =
enter_center) ends the countdown, the ports closing ok_ports_close_s after the OK (actions power:dialog_ok and
power:dialog_timeout; phase steps dialog_end and dialog_ok). The dialog is modal: other keys, a source set or pick
and the foreground changes do nothing under it, while volume and mute keys act. POWR 0 raises no dialog. A boot has
more offsets: network_s (the card answers), notify_s (the PJLink service's notifications, later), listen_s and
accept_s (PJLink), k01_after_s (4660 starts that much later than PJLink) and picture_s; a resume sends `%2POWR=1`
as well as `%2LKUP=` while notify.powr_at_resume; `INPT ?`'s first answer already reads the Default Source because
the picture comes before PJLink answers. IRES with no signal reads `null` (pjlink.ires_unavailable), and a wake
works from `POWR 0`'s off (wol.from_off).

Clocks (§7.3): seconds. ManualClock moves only by advance() (the tests', the scenarios', the Lua fake's);
ScaledClock is wall time times the scale plus whatever advance() added (the servers').
"""

import copy
import hashlib
import random
import re
import time
from typing import NamedTuple

from . import profiles

SOURCES = profiles.SOURCES
OTHER_SOURCE = "other"
SOURCE_CODES = {"hdmi1": "31", "hdmi2": "32", "hdmi3": "33", "av": "34"}  # AV1
CODE_SOURCES = {code: source for source, code in SOURCE_CODES.items()}
POWER_STATES = ("on", "standby", "off", "booting", "shutting_down", "updating", "mains_off")
TRANSITIONS = ("booting", "shutting_down", "updating")
JUMP_POWERS = ("on", "standby", "off", "mains_off")  # PW12
SERVERS = ("pjlink", "k01", "udp")
SILENT = {"pjlink": "silent", "k01": "silent", "udp": "silent"}
AVMT_CODES = ("10", "11", "20", "21", "30", "31")  # AV3, AV5
RCNC_KEYS = ("up", "down", "left", "right", "dpad_center", "back", "menu", "settings", "home")  # §2.4
# §1.6: the remote's keys and their Android names; pick_* are a source chosen in the source menu, one step.
REMOTE_KEYS = {
    "power": "power", "up": "up", "down": "down", "left": "left", "right": "right", "ok": "dpad_center",
    "back": "back", "menu": "menu", "settings": "settings", "home": "home", "input": "input",
    "vol_up": "vol_up", "vol_down": "vol_down", "mute": "mute",
}  # fmt: skip
PICKS = {"pick_hdmi1": "hdmi1", "pick_hdmi2": "hdmi2", "pick_hdmi3": "hdmi3", "pick_av": "av"}
EVENTS = (
    "mains_off", "mains_on", "firmware_update", "factory_reset", "connectivity_change", "signal", "foreground",
    "replace_unit", "address", "advance",
)  # fmt: skip
MODEL_FAULTS = {"boot_hang": {}, "slow_boot": {"factor": 3.0}, "ui_busy": {"ms": 2000}}  # §5
BOOT_FAULTS = ("boot_hang", "slow_boot")  # count: boots (default the next one); ui_busy: injections
FAULT_PASSTHROUGH = ("id", "server", "match")  # record fields a server may hand over with the parameters
SETTING_KEYS = tuple(profiles.SETTINGS)
REPLACE_UNIT_MAC = "00:00:5e:00:53:02"  # ID3, SC §2.2
DEFAULT_HOST = "10.0.2.160"  # the placeholder projector address (SC §2.2)

GREETING_OPEN = b"PJLINK 0 \r"  # PJ9, with the space before the CR (UNIT)
ERRA = b"PJLINK ERRA\r"  # PJ10
ACK = b"k01y\r"  # K6
NAK = b"k01n\r"
SRCH = b"%2SRCH"  # PU2; 08 R2.4: any datagram containing it
FIXED_SEARCH_PORT = 4352  # udp.srch_reply_to = "4352"
WOL_SYNC = b"\xff" * 6  # WL2
TEMPERATURE = 40  # what a stand-in query template's {temperature} reads; no real query frame exists (08 R1.1)
HISTORY_MAX = 20000
SESSION_TABLE_MAX = 1024
UNDESCRIBED = object()  # a handler's answer for a line its table closes (PJ15, 08 R2.2)
NO_REPLY = object()  # a handler's answer that acts and sends nothing (08 R2.2: SVOL)
DIGITS = "0123456789"
UPPER = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
QUERY_COMMANDS = ("INST", "NAME", "INF1", "INF2", "INFO", "CLSS", "SVER", "RRES", "IRES")
FIRMWARE_CLASS_1 = ("AVMT", "NAME", "INF1", "INF2", "INFO", "CLSS")  # 08 R2.2
FIRMWARE_CLASS_2 = ("SVER", "IRES", "RRES", "RCNC", "SVOL")
JAVA_INT_RE = re.compile(rb"[+-]?[0-9]+")
VOLUME_STEP_ACTIONS = ("key:vol_up", "key:vol_down")  # the 4660 rows k01.ack_volume covers
# PW15: the keys an Android dialog does not take (the window manager acts on them whatever is in front), and the
# keys that confirm the power-off dialog per power_off.ok_keys (enter UNIT, 4660 U004; dpad_center ASSUMED).
GLOBAL_KEYS = ("power", "key202", "mute", "vol_up", "vol_down")
DIALOG_OK_KEYS = {"enter": ("enter",), "enter_center": ("enter", "dpad_center")}
KEY_ROW_PREFIXES = ("key:", "source:", "foreground:")  # 08 R3.2: rows whose ACK precedes their effect


class Greeting(NamedTuple):
    data: bytes
    seed: str | None
    auth_timeout_s: float | None


class LineResult(NamedTuple):
    reply: bytes | None
    close: str  # "fin" | "keep"
    delay_s: float
    order: str  # "act_first" | "reply_first"
    cmd: str | None
    verdict: str
    actions: list


class ChunkResult(NamedTuple):
    reply: bytes | None
    row: str | None
    verdict: str
    delay_s: float
    order: str
    actions: list


class WolResult(NamedTuple):
    verdict: str  # woke, ignored, other_mac, not_magic (WL2)
    reason: str | None


class Action(str):
    """One action of §6.5 ("power:shutdown"), equal to its text, carrying .seq, .t_s and .channel."""

    def __new__(cls, text, t_s=0.0, channel=None, seq=0):
        action = super().__new__(cls, text)
        action.t_s = t_s
        action.channel = channel
        action.seq = seq
        return action


class ManualClock:
    """Fake seconds that move only by advance(): the tests' and the scenarios' clock (§7.3)."""

    def __init__(self, start_s=0.0):
        self._now = float(start_s)

    def now(self):
        return self._now

    def advance(self, s):
        if not s >= 0:
            raise ValueError("a clock moves forward only, not %r s" % (s,))
        self._now += float(s)


class ScaledClock:
    """Wall seconds times `scale` (--time-scale) plus whatever advance() added: the servers' clock (§7.3)."""

    def __init__(self, scale=1.0, monotonic=time.monotonic):
        if not scale > 0:
            raise ValueError("the time scale must be above 0")
        self.scale = float(scale)
        self._monotonic = monotonic
        self._start = monotonic()
        self._offset = 0.0

    def now(self):
        return (self._monotonic() - self._start) * self.scale + self._offset

    def advance(self, s):
        if not s >= 0:
            raise ValueError("a clock moves forward only, not %r s" % (s,))
        self._offset += float(s)

    def real_s(self, fake_s):
        """The wall seconds a fake duration takes at this scale (a server's sleep)."""
        return fake_s / self.scale


def magic_macs(data):
    """The MACs (6 bytes each) of every magic sequence in `data`: six FF bytes, then one MAC 16 times (WL2)."""
    data = bytes(data)
    found = []
    index = data.find(WOL_SYNC)
    while index != -1:
        body = data[index + 6 : index + 6 + 96]
        if len(body) == 96 and body == body[:6] * 16 and body[:6] not in found:
            found.append(body[:6])
        index = data.find(WOL_SYNC, index + 1)
    return found


def _number(value, name, low=0.0):
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not value >= low:
        raise ValueError("%s: wanted a number from %s, not %r" % (name, low, value))
    return float(value)


def _java_int(raw, fallback):
    """08 R3.1: the value bytes parsed as a decimal integer (a sign accepted), else `fallback`."""
    return int(raw) if JAVA_INT_RE.fullmatch(raw) else fallback


class Projector:
    """One fake LTV-3500 Pro: the state of §1.1 and every rule of §1 to §4 (as 08 amends them)."""

    def __init__(self, profile, clock, *, pj_id="pj1", start=None, overrides=None, host=DEFAULT_HOST, also_at=()):
        if isinstance(profile, str):
            profile = profiles.resolve(profile)
        else:
            profile = copy.deepcopy(profile)
            if "k01_table" not in profile:
                profile["k01_table"] = profiles.load_fixture()["k01_table"]
            profile.setdefault("name", "custom")
        if overrides:
            profile = profiles.apply_set(profile, overrides)
        else:
            profiles.validate_profile(profile)
        self.profile = profile
        self.clock = clock
        self.pj_id = pj_id
        self.host = host  # PW13: the address this projector answers at (a label); also_at: ID4's second address
        self._hosts = {host, *also_at}
        start = profile["start"]["power"] if start is None else start
        if start not in profiles.START_POWERS:
            raise ValueError("start: wanted on, standby or off, not %r" % (start,))
        self.actions = []
        self.history = []
        self.keys = []
        self._seq = 0
        self._t = float(clock.now())
        self._tr = None  # the transition in progress (§1.2)
        self._link_down_until = None  # PW11
        self._outbox = []  # [(due_s, dest, data)] (PU6)
        self._model_faults = {}
        self._sessions = {}  # sessions of conn objects that take no attribute
        self._rng = random.Random("fakepj:" + str(pj_id))  # deterministic seeds (PJ10)
        self._rng_search = random.Random("fakepj:search:" + str(pj_id))  # udp.srch_delay_ms's range
        self._link_cause = None  # the address event behind the link drop in progress, if one is
        self._begin(start)
        self._record("start", "start %s, profile %s: a test shortcut (PW1)" % (start, profile["name"]))

    def _begin(self, power):
        """PW1: the profile's start values, the given power state, as if the projector had booted before."""
        start = self.profile["start"]
        self.power = power
        self.source = start["source"]
        self.foreground = start["foreground"]
        self.laser = start["laser"]
        self.volume = start["volume"]
        self.muted_key = self.muted_avmt = start["muted"]  # AV9: the key's mute and AVMT's, equal until they split
        self.picture_mode = start["picture_mode"]
        self.sdr_mode = start["sdr_mode"]
        self.hdr_mode = start["hdr_mode"]
        self.signal = dict(start["signal"])
        self.settings = dict(self.profile["settings"])
        self.identity = dict(self.profile["identity"])
        self.avmt_stored = self.switches["pjlink.avmt_initial"]
        self.wol_armed = self._armed_at_start()
        self._process_as_booted()

    def _process_as_booted(self):
        """The PJLink service's process of a projector that booted before: notified, listening (08 R2.4)."""
        self._pjlink_dead = False
        self._inpt_listener = self.settings["pjlink"]
        sent = self.settings["pjlink"] and self.power != "off"
        self._powr_sent = sent
        self._lkup_sent = sent

    def _new_process(self):
        """A new PJLink service process (a cold boot, or the service re-created after its server died)."""
        self._pjlink_dead = False
        self._inpt_listener = self.settings["pjlink"]
        self._powr_sent = False
        self._lkup_sent = False

    # ----------------------------------------------------------------------------------------- helpers

    @property
    def switches(self):
        return self.profile["switches"]

    @property
    def muted(self):
        """AV5, AV9: the sound is muted while the key's mute or AVMT's is."""
        return self.muted_key or self.muted_avmt

    @muted.setter
    def muted(self, value):
        self.muted_key = self.muted_avmt = bool(value)

    @property
    def hosts(self):
        """ID4: every address the projector answers at, sorted."""
        return sorted(self._hosts)

    @property
    def model_faults(self):
        return copy.deepcopy(self._model_faults)

    def _timing(self):
        return self.profile["timing"]

    def _rearms(self):
        """ST3: the 4660 app re-arms Wake-on-LAN at every network-up (no 4660 app, no re-arm)."""
        return self.switches["wol.rearm_at_network_up"] and self.switches["k01.enabled"]

    def _armed_at_start(self):
        """§1.1: settings.wol, or true when the 4660 app re-arms (as if the projector had booted before the run)."""
        return bool(self.settings["wol"] or self._rearms())

    def _next_seq(self):
        self._seq += 1
        return self._seq

    def _act(self, text, channel):
        action = Action(text, self._t, channel, self._next_seq())
        self.actions.append(action)
        if len(self.actions) > HISTORY_MAX:
            del self.actions[: len(self.actions) - HISTORY_MAX]
        return action

    def _record(self, what, note=None):
        phase = self._phase()
        self.history.append(
            {
                "seq": self._next_seq(),
                "t_s": self._t,
                "what": what,
                "power": self.power,
                "phase": phase["kind"] if phase else None,
                "step": phase["step"] if phase else None,
                "note": note,
            }
        )
        if len(self.history) > HISTORY_MAX:
            del self.history[: len(self.history) - HISTORY_MAX]

    def _since(self, seq):
        """The actions recorded after `seq`, oldest first."""
        found = []
        for action in reversed(self.actions):
            if action.seq <= seq:
                break
            found.append(action)
        found.reverse()
        return found

    def _mac_text(self):
        return profiles.format_mac(self.identity["mac"], self.switches["udp.mac_case"])

    def _reached(self, name):
        return self._tr is not None and name in self._tr["reached"]

    def _link_down(self):
        return self._link_down_until is not None

    # ----------------------------------------------------------------------------------------- time

    def _due_item(self):
        """(time, order, what) of the next internal step: a transition's point or the link coming back."""
        items = []
        if self._tr is not None and self._tr["i"] < len(self._tr["points"]):
            offset, _name = self._tr["points"][self._tr["i"]]
            items.append((self._tr["since"] + offset, 0, "tr"))
        if self._link_down_until is not None:
            items.append((self._link_down_until, 1, "link"))
        return min(items) if items else None

    def sync(self):
        """Apply every timeline step due by clock.now(), each at its own fake time, in order."""
        now = float(self.clock.now())
        while True:
            item = self._due_item()
            if item is None or item[0] > now:
                break
            self._t = max(self._t, item[0])
            if item[2] == "tr":
                self._fire_point()
            else:
                self._link_up()
        self._t = max(self._t, now)

    def next_due(self):
        """The fake time of the next timeline step or pending notification, or None."""
        self.sync()
        times = [due for due, _dest, _data in self._outbox]
        item = self._due_item()
        if item is not None:
            times.append(item[0])
        return min(times) if times else None

    # ----------------------------------------------------------------------------------------- transitions

    def _phase(self):
        tr = self._tr
        if tr is None:
            return None
        nxt = tr["since"] + tr["points"][tr["i"]][0] if tr["i"] < len(tr["points"]) else None
        return {"kind": tr["kind"], "step": tr["step"], "since_s": tr["since"], "next_s": nxt}

    def _use_fault(self, kind):
        """The model fault's record when active, spending one use of its count."""
        record = self._model_faults.get(kind)
        if record is None:
            return None
        if record["count"] is not None:
            record["count"] -= 1
            if record["count"] <= 0:
                del self._model_faults[kind]
        return record

    def _start_transition(self, kind, points, then=None):
        self._tr = {
            "kind": kind,
            "since": self._t,
            "points": points,
            "i": 0,
            "step": "start",
            "reached": set(),
            "then": then,
        }

    def _start_boot(self, kind, channel, sver=None, reset=False):
        """PW4, PW5, PW6: a resume or a cold boot, from now."""
        timing = self._timing()[kind]
        factor, notes = 1.0, []
        slow = self._use_fault("slow_boot")
        if slow is not None:
            factor = slow["factor"]
            notes.append("slow_boot x%s" % factor)
        hang = self._use_fault("boot_hang") is not None
        network, notify = timing["network_s"] * factor, timing["notify_s"] * factor
        listen, accept = timing["listen_s"] * factor, timing["accept_s"] * factor
        picture = timing["picture_s"] * factor
        k01_after = timing["k01_after_s"] * factor if self.switches["k01.enabled"] else 0.0  # PW6: 4660 starts later
        points = [(network, 0, "network"), (notify, 1, "notify"), (listen, 2, "listen"), (accept, 3, "accept")]
        points += [(listen + k01_after, 4, "k01_listen"), (accept + k01_after, 5, "k01_accept")]
        points += [(picture, 6, "picture"), (max(accept + k01_after, picture), 7, "done")]
        if hang:  # §5 boot_hang: network_s and notify_s are reached, listen_s never
            notes.append("boot_hang")
            points = [p for p in points if p[2] in ("network", "notify") or (p[2] == "picture" and p[0] <= network)]
        points.sort()
        action = self._act("power:resume" if kind == "resume" else "power:cold_boot", channel)
        self.power = "booting"
        self.foreground = "boot"
        if sver is not None:
            self.identity["sver"] = sver  # PW9
        if reset:
            self._apply_factory()  # PW9 with reset: as the boot starts
        if kind == "cold":
            self._new_process()
        self._start_transition(kind, [(offset, name) for offset, _order, name in points])
        self._record("transition", "%s boot%s" % (kind, (" (" + ", ".join(notes) + ")") if notes else ""))
        return action

    def _start_shutdown(self, kind, then=None, dialog=False):
        """PW2, PW3 (and the shutdowns of PW9, PW10): to_standby or to_off, from now. With `dialog` (PW14, the
        power key with power_off.dialog on) the confirmation dialog comes first: its countdown lasts dialog_s and
        the ports close ports_close_s after it ends (or ok_ports_close_s after an OK, PW15)."""
        timing = self._timing()[kind]
        lead = float(timing["dialog_s"]) if dialog else 0.0
        points = [(lead + timing["ports_close_s"], 1, "ports_close"), (lead + timing["done_s"], 2, "done")]
        if dialog:
            points.append((lead, 0, "dialog_end"))
        self.power = "shutting_down"
        self._start_transition(kind, [(offset, name) for offset, _order, name in sorted(points)], then)
        if dialog:
            self._tr["dialog"] = True
            self.foreground = "dialog"
        self._record("transition", kind + (" (power-off dialog)" if dialog else ""))

    def _dialog_up(self):
        """PW14: the power-off dialog is on screen (its countdown has not ended and no OK has come)."""
        return self._tr is not None and self._tr["kind"] == "to_standby" and bool(self._tr.get("dialog"))

    def _dialog_ok(self, channel):
        """PW15: an OK during the dialog ends the countdown: the ports close ok_ports_close_s from now."""
        timing = self._timing()["to_standby"]
        tr = self._tr
        tr["dialog"] = False
        offset = self._t - tr["since"]
        tr["points"] = tr["points"][: tr["i"]] + [
            (offset + timing["ok_ports_close_s"], "ports_close"),
            (offset + timing["ok_done_s"], "done"),
        ]
        tr["step"] = "dialog_ok"
        self._record("step", "OK on the power-off dialog")
        return [self._act("power:dialog_ok", channel)]

    def _fire_point(self):
        tr = self._tr
        _offset, name = tr["points"][tr["i"]]
        tr["i"] += 1
        tr["step"] = name
        tr["reached"].add(name)
        kind = tr["kind"]
        if kind in ("resume", "cold"):
            if name == "network":
                self._record("step", "network up")
                self._network_up(kind, notify=False)
            elif name == "notify":  # PW6: the PJLink service's network-up notifications, later than the network
                self._record("step", "PJLink service notifies")
                self._network_notify(kind)
            elif name == "picture":
                self._picture(kind)
            elif name == "done":
                self._tr = None
                self.power = "on"
                self._record("transition", "%s boot done" % kind)
            else:
                self._record("step", name)
        elif kind in ("to_standby", "to_off"):
            if name == "dialog_end":  # PW14: the countdown ran out
                tr["dialog"] = False
                self._record("step", "power-off dialog: the countdown ended")
                self._act("power:dialog_timeout", "model")
                return
            if name != "done":
                self._record("step", name)
                return
            self._tr = None
            then = tr["then"]
            if kind == "to_standby":
                self.power = "standby"
                if self.foreground == "dialog":
                    self.foreground = "livetv"
                self._record("transition", "standby")
            elif then is None:
                self.power = "off"
                self._record("transition", "off")
            elif then[0] == "update":  # PW9
                self.power = "updating"
                self._start_transition("update", [(self._timing()["update_s"], "done")], then)
                self._record("transition", "updating")
            else:  # PW10: the cold boot after a factory reset
                self.power = "off"
                self._start_boot("cold", "model")
        elif kind == "update":
            args = tr["then"][1]
            self._tr = None
            self.power = "off"
            self._start_boot("cold", "model", sver=args["sver"], reset=args["reset"])

    def _network_up(self, kind, address=None, notify=True):
        """PW6, PW11, 08 R2.4 and R3.4: the 4660 app re-arms Wake-on-LAN (ST3); a dead PJLink service is
        re-created; the PJLink server (while switched on) notifies (PU5), at once unless `notify` is false (a boot
        notifies at its own, later point: notify_s). `address` is the address event's record when the link drop
        came from it: its notifications follow notify and udp.lkup_on_address_change."""
        if self._rearms() and not self.wol_armed:
            self.wol_armed = True
            self._record("step", "Wake-on-LAN re-armed (ST3)")
        if self._pjlink_dead:
            self._new_process()
            self._record("step", "PJLink service re-created")
        if notify:
            self._network_notify(kind, address)

    def _network_notify(self, kind, address=None):
        """PU5: the network-up notifications. `%2POWR=1` once per process, but at every resume while
        notify.powr_at_resume (UNIT, C12: a wake from standby sends both), then `%2LKUP=<mac>`."""
        if not self.settings["pjlink"] or (kind == "resume" and not self.switches["notify.at_resume"]):
            return
        if address is not None and not address["notify"]:
            self._record("step", "new address: no notification (notify false)")
            return
        send_powr = not (self.switches["notify.powr_once_per_process"] and self._powr_sent) or (
            kind == "resume" and self.switches["notify.powr_at_resume"]
        )
        send_lkup = self.switches["notify.lkup_each_network_up"] or not self._lkup_sent
        self._powr_sent = self._lkup_sent = True
        if send_powr:
            self._notify("%2POWR=1", "model")
        if send_lkup:
            self._notify("%2LKUP=" + self._mac_text(), "model")

    def _picture(self, kind):
        """PW6 at picture_s: LiveTV (or home) in front per settings.default_source; the laser (AV3)."""
        default, before = self.settings["default_source"], self.source
        if default == "home":
            self.foreground = "home"
        else:
            self.foreground = "livetv"
            if default in SOURCES:
                self.source = default
        if kind == "cold" or self.switches["av.laser_after_resume"] == "on":
            self.laser = True
        self._record("step", "picture: %s on %s, laser %s" % (self.foreground, self.source, self.laser))
        if self.source != before and self._reached("notify"):  # AV8: the power-on source is a change
            self._notify_input(self.source, "model")

    def _link_up(self):
        """PW11: the link is back; a network-up when Android is up."""
        self._link_down_until = None
        android = (
            self.power == "on"
            or (self.power == "booting" and self._reached("network"))
            or (self.power == "shutting_down" and not self._reached("ports_close"))
        )
        cause, self._link_cause = self._link_cause, None
        self._record("step", "link up")
        if android and cause is not None and not self.switches["udp.lkup_on_address_change"]:
            self._record("step", "new address: no connectivity change (udp.lkup_on_address_change is off)")
        elif android:
            self._network_up("link", address=cause)

    # ----------------------------------------------------------------------------------------- ports

    def _pjlink_up(self):
        return self.settings["pjlink"] and not self._pjlink_dead

    def _up_ports(self):
        return {
            "pjlink": "serve" if self._pjlink_up() else "refused",  # ST1, 08 R2.1
            "k01": "serve" if self.switches["k01.enabled"] else "refused",  # K1
            "udp": "serve" if self._pjlink_up() else "silent",  # PU1
        }

    def _boot_port(self, enabled, listen, accept):
        """A TCP server's port during a boot, once the network is up: refused until it listens, backlog until it
        serves (a server that is switched off refuses throughout)."""
        if not enabled:
            return "refused"
        if self._reached(accept):
            return "serve"
        return "backlog" if self._reached(listen) else "refused"

    def _ports(self):
        if self._link_down():
            return dict(SILENT)
        power = self.power
        if power == "on":
            return self._up_ports()
        if power == "booting":
            if not self._reached("network"):
                return dict(SILENT)
            return {  # PW6: each server on its own offsets, the 4660 app's later than PJLink's
                "pjlink": self._boot_port(self._pjlink_up(), "listen", "accept"),
                "k01": self._boot_port(self.switches["k01.enabled"], "k01_listen", "k01_accept"),
                "udp": "serve" if self._reached("accept") and self._pjlink_up() else "silent",  # PU1
            }
        if power == "shutting_down":
            if self._reached("ports_close"):
                return {"pjlink": "refused", "k01": "refused", "udp": "silent"}
            return self._up_ports()
        if power in ("standby", "off"):
            mode = self.switches[power + ".ports"]
            return {"pjlink": mode, "k01": mode, "udp": "silent"}
        return dict(SILENT)  # updating, mains_off

    def ports(self):
        """The port mode of each server now (§1.2)."""
        self.sync()
        return self._ports()

    # ----------------------------------------------------------------------------------------- notifications

    def _notify(self, payload, channel):
        """PU4, PU5: queue a notification to settings.notify_ip (none without an address or a PJLink server)."""
        if not self._pjlink_up() or not self.settings["notify_ip"]:
            return None
        if self._link_down():
            self._record("dropped", "notification %s: the link is down" % payload)
            return None
        dest = (self.settings["notify_ip"], self.settings["notify_port"])
        self._outbox.append((self._t, dest, (payload + "\r").encode("latin-1")))
        return self._act("notify:" + payload, channel)

    def _notify_input(self, source, channel):
        """AV8, PU5: `%2INPT=3x`, through the input listener (08 R2.4)."""
        if self.switches["notify.inpt_needs_boot_after_enable"] and not self._inpt_listener:
            self._record("dropped", "input notification: no listener since PJLink was switched on")
            return None
        return self._notify("%2INPT=" + SOURCE_CODES[source], channel)

    def take_outbox(self):
        """The notifications now due, oldest first, as (dest, data); they leave the queue."""
        self.sync()
        due = [(dest, data) for when, dest, data in self._outbox if when <= self._t]
        self._outbox = [entry for entry in self._outbox if entry[0] > self._t]
        return due

    # ----------------------------------------------------------------------------------------- shared rules

    def _step_volume(self, direction, channel):
        """AV5: one step of volume.step, stopping at the ends; none while the sound is muted when
        volume.reachable_while_muted is false (H30)."""
        if self.muted and not self.switches["volume.reachable_while_muted"]:
            self._record("control", "volume step while muted (volume.reachable_while_muted)")  # AV9: a control entry
            return []
        top, step = self.switches["volume.max"], self.switches["volume.step"]
        self.volume = max(0, min(top, self.volume + direction * step))
        return [self._act("volume:%d" % self.volume, channel)]

    def _set_muted(self, muted, channel, avmt=False):
        """AV5, AV9: the mute of a key (`muted_key`) or of AVMT (`avmt`, `muted_avmt`): one state while
        mute.shared, else each its own."""
        if self.switches["mute.shared"]:
            self.muted = muted
        elif avmt:
            self.muted_avmt = muted
        else:
            self.muted_key = muted
        return [self._act("mute:on" if muted else "mute:off", channel)]

    def _set_foreground(self, value, channel):
        if self.foreground == "dialog":  # PW15: the power-off dialog is modal
            self._record("ignored", "foreground %s with the power-off dialog up (PW15)" % value)
            return []
        self.foreground = value
        return [self._act("foreground:" + value, channel)]

    @staticmethod
    def _append(actions, action):
        if action is not None:
            actions.append(action)

    def _return_to_livetv(self, channel):
        """AV2's back: LiveTV in front again on its source; PU5's return notification."""
        actions = self._set_foreground("livetv", channel)
        if self.switches["notify.inpt_on_return"] and self.source in SOURCE_CODES:
            self._append(actions, self._notify_input(self.source, channel))
        return actions

    def _select_source(self, source, channel, network):
        """AV1, AV2, AV3, AV8 and PU5: select one of the four sources."""
        before_source, before_front = self.source, self.foreground
        if before_front == "dialog":  # PW15: a source set or pick meets the modal dialog, whichever the channel
            self._record("ignored", "source %s with the power-off dialog up (PW15)" % source)
            return []
        if before_front != "livetv" and network and self.switches["input.from_android"] == "ignored":
            self._record("ignored", "source %s with %s in front (input.from_android)" % (source, before_front))
            return []
        actions = [self._act("source:" + source, channel)]
        self.source = source
        if before_front not in ("livetv", "boot"):
            actions += self._set_foreground("livetv", channel)
        changed = source != before_source
        if changed and self.switches["av.laser_after_source_change"] == "on":
            self.laser = True
            actions.append(self._act("laser:on", channel))
        if changed:
            send = True  # AV8
        elif before_front == "livetv":
            send = self.switches["notify.inpt_same_source"]
        elif before_front == "boot":
            send = False
        else:
            send = self.switches["notify.inpt_on_return"]
        if send:
            self._append(actions, self._notify_input(source, channel))
        return actions

    def _inject_cost(self):
        """PJ17, K6: what one key injection takes, in fake seconds (ui_busy's ms when that fault is on)."""
        busy = self._use_fault("ui_busy")
        return (busy["ms"] if busy is not None else self._timing()["key_inject_ms"]) / 1000.0

    def _inject(self, key, channel):
        """An Android key (§1.6): recorded in `keys`, then its effect while Android is up."""
        self.keys.append({"key": key, "channel": channel})
        if len(self.keys) > HISTORY_MAX:
            del self.keys[: len(self.keys) - HISTORY_MAX]
        actions = [] if key == "power" else [self._act("key:" + key, channel)]
        if self._dialog_up() and key not in GLOBAL_KEYS:  # PW15: the dialog takes the keys, OK confirms it
            if key in DIALOG_OK_KEYS[self.switches["power_off.ok_keys"]]:
                actions += self._dialog_ok(channel)
            return actions
        if key == "power" or (key == "key202" and self.switches["k01.key202"] != "none"):
            if self.power == "on":  # PW2, 08 R1.4 (K8: key 202 as the power key when k01.key202 says so)
                actions.append(self._act("power:standby_key", channel))
                self._start_shutdown("to_standby", dialog=self.switches["power_off.dialog"])  # PW14
        elif key == "back":
            if self.foreground in ("home", "settings", "app"):
                actions += self._return_to_livetv(channel)
        elif key in ("home", "settings"):
            actions += self._set_foreground(key, channel)
        elif key == "mute":  # the key toggles its own state (the shared one with mute.shared)
            shared = self.switches["mute.shared"]
            actions += self._set_muted(not (self.muted if shared else self.muted_key), channel)
        elif key in ("vol_up", "vol_down"):
            actions += self._step_volume(1 if key == "vol_up" else -1, channel)
        return actions

    # ----------------------------------------------------------------------------------------- PJLink

    def _session(self, conn, reset=False):
        fresh = {"auth": False, "failed": False, "password": None}
        try:
            session = None if reset else getattr(conn, "_fakepj_session", None)
            if session is None:
                session = fresh
                conn._fakepj_session = session
            return session
        except (AttributeError, TypeError):
            pass
        try:
            key = ("conn", conn)
            hash(key)
        except TypeError:
            key = ("id", id(conn))
        if reset or key not in self._sessions:
            self._sessions.pop(key, None)
            self._sessions[key] = fresh
            while len(self._sessions) > SESSION_TABLE_MAX:
                del self._sessions[next(iter(self._sessions))]
        return self._sessions[key]

    def pjlink_greeting(self, conn):
        """PJ9, PJ10: the greeting of a new connection; it starts the connection's session."""
        self.sync()
        password = self.settings["password"]
        session = self._session(conn, reset=True)
        session["password"] = password
        if not password:
            return Greeting(GREETING_OPEN, None, None)
        seed = "%08x" % self._rng.getrandbits(32)
        if self.switches["pjlink.seed_case"] == "upper":
            seed = seed.upper()
        timeout = self.switches["pjlink.auth_timeout_s"]  # 08 R2.1: null, the timer never runs
        return Greeting(("PJLINK 1 " + seed + "\r").encode("ascii"), seed, None if timeout is None else float(timeout))

    def pjlink_line(self, conn, line, seed):
        """PJ10 to PJ17, §2.4, 08 R2: one line (without its end) on a connection greeted with `seed` (or None)."""
        self.sync()
        text = (line.encode("latin-1") if isinstance(line, str) else bytes(line)).decode("latin-1")
        kept = self.switches["pjlink.sessions"] == "kept"
        base = self._timing()["reply_ms"] / 1000.0
        if seed is not None:
            session = self._session(conn)
            if session["failed"]:  # PJ11: after ERRA the session waits for the client to close
                return LineResult(None, "keep" if kept else "fin", base, "act_first", None, "auth_failed", [])
            if not session["auth"]:
                password = session["password"] if session["password"] is not None else self.settings["password"]
                # PJLink Class 1 authentication is MD5 of the greeting's random number and the
                # password by specification: the fake computes what the projector computes, and
                # stores nothing. Not a choice of hash for protecting a password.
                expected = hashlib.md5((seed + password).encode("utf-8"), usedforsecurity=False).hexdigest()
                if self.switches["pjlink.header"] == "loose":
                    at = text.find("%")
                    if at < 0 and self.switches["pjlink.malformed_with_password"] == "server_dies":
                        self._pjlink_dead = True  # 08 R2.1: the thread dies, and with it the service (ASSUMED)
                        self._record("fault", "a line with no %% while a password is set: the PJLink server died")
                        return LineResult(None, "fin", base, "act_first", None, "server_died", [])
                    digest, rest = (text[:at], text[at:]) if at >= 0 else (None, "")
                else:
                    digest, rest = (text[:32], text[32:]) if len(text) >= 32 else (None, "")
                if digest is None or digest.lower() != expected:
                    session["failed"] = True
                    self._record("auth", "digest wrong")
                    return LineResult(ERRA, "keep" if kept else "fin", base, "act_first", None, "auth_failed", [])
                session["auth"] = kept  # PJ11: a session that authenticated keeps that for its later lines
                text = rest
        return self._pjlink_command(text, kept, base)

    def _reply_class(self, name, cls, is_set):
        """PJ16 and 08 R2.2: the class character of a reply."""
        mode = self.switches["pjlink.reply_class"]
        if mode == "echo":
            return cls
        if mode == "firmware":
            if name in ("POWR", "INPT"):
                return "1" if cls == "1" else "2"
            if name in FIRMWARE_CLASS_1:
                return "1"
            if name in FIRMWARE_CLASS_2:
                return "2"
            return cls  # INST echoes the request's character
        if name == "POWR":
            return "1"
        if name == "RCNC" or (name == "INPT" and is_set):
            return "2"
        return cls

    def _reply(self, name, cls, is_set, value):
        end = self.switches["pjlink.rcnc_terminator"] if name == "RCNC" else "\r"
        return ("%" + self._reply_class(name, cls, is_set) + name + "=" + value + end).encode("latin-1")

    def _pjlink_command(self, text, kept, base):
        sw = self.switches
        spec = sw["pjlink.errors"] == "spec"
        keep_or_fin = "keep" if kept else "fin"
        unparseable = LineResult(None, keep_or_fin if spec else "fin", base, "act_first", None, "unknown", [])
        if sw["pjlink.header"] == "loose":  # 08 R2.1
            at = text.find("%")
            if at < 0:
                return unparseable
            text = text[at:]
            minimum = 7
        else:  # PJ12
            if text[:1] != "%" or text[1:2] == "" or text[1] not in DIGITS:
                return unparseable
            minimum = 6
        if len(text) < minimum:
            return unparseable
        cls, letters, param = text[1], text[2:6], text[7:]
        name = letters.upper() if sw["pjlink.command_case"] == "insensitive" else letters
        cmd = name + (" " + param if param else "")
        handler = getattr(self, "_pj_" + name, None) if name.isalnum() and name.isupper() else None
        if handler is None:  # PJ14
            if spec:
                reply = ("%" + cls + letters + "=ERR1\r").encode("latin-1")
                return LineResult(reply, keep_or_fin, base, "act_first", cmd, "unknown", [])
            return LineResult(None, "fin", base, "act_first", cmd, "unknown", [])
        mark = self._seq
        firmware = sw["pjlink.reply_class"] == "firmware"
        answer = handler(text, param, cls, firmware)
        is_set = not (text.endswith("?") if firmware else param == "?")
        if answer is UNDESCRIBED:  # PJ15, 08 R2.2's "close"
            if spec or sw["pjlink.undescribed_param"] == "err2":
                reply = self._reply(name, cls, is_set, "ERR2")
                return LineResult(reply, keep_or_fin, base, "act_first", cmd, "undescribed", [])
            return LineResult(None, "fin", base, "act_first", cmd, "undescribed", [])
        value, extra_s, order = answer
        reply = None if value is NO_REPLY else self._reply(name, cls, is_set, value)
        return LineResult(reply, keep_or_fin, base + extra_s, order, cmd, "ok", self._since(mark))

    # Each handler takes the line from its `%`, the parameter (from character 7), the class character and
    # whether 08 R2.2's table is in force, and answers (value, extra_s, order), UNDESCRIBED or (NO_REPLY, ...).

    def _pj_POWR(self, text, param, cls, firmware):
        key = text[-1:] if firmware else param  # 08 R2.2: only the last character counts
        if key == "?":
            if self.switches["pjlink.powr_query"] == "always_1":
                return "1", 0.0, "act_first"  # hard-coded (FW)
            return {"on": "1", "booting": "3", "shutting_down": "2"}.get(self.power, "0"), 0.0, "act_first"
        if key == "1":
            self._act("power:store_1", "pjlink")  # stores 1, nothing else (FW)
            return "OK", 0.0, "act_first"
        if key == "0":  # PW3: the reply goes first, then the full shutdown
            if self.power in ("on", "booting"):
                self._act("power:shutdown", "pjlink")
                self._start_shutdown("to_off")
            return "OK", 0.0, "reply_first"
        return UNDESCRIBED

    def _pj_INPT(self, text, param, cls, firmware):
        if text.endswith("?") if firmware else param == "?":
            if self.foreground != "livetv":
                if self.foreground == "boot" and self.switches["input.boot_stale_source"]:
                    return SOURCE_CODES.get(self.source, "0"), 0.0, "act_first"  # PTH2: the stored source, stale
                return "ERR3", 0.0, "act_first"
            return SOURCE_CODES.get(self.source, "0"), 0.0, "act_first"
        if firmware:  # 08 R2.2: exactly 9 characters, a pattern check, any other passing pair is HDMI 1
            ys = DIGITS[1:] if cls == "1" else DIGITS[1:] + UPPER
            if len(text) != 9 or text[7] not in "123456" or text[8] not in ys:
                return UNDESCRIBED
            self._select_source(CODE_SOURCES.get(text[7:9], "hdmi1"), "pjlink", network=True)
            return "OK", 0.0, "reply_first"
        if param in CODE_SOURCES:  # OK follows the request, not input.from_android
            self._select_source(CODE_SOURCES[param], "pjlink", network=True)
            return "OK", 0.0, "act_first"
        return UNDESCRIBED

    def _pj_AVMT(self, text, param, cls, firmware):
        if param == "?":
            return self.avmt_stored, 0.0, "act_first"  # AV4: as received
        if firmware:  # 08 R2.2: exactly 9 characters, x in 1-3, y in 0-1, OK before the action
            if len(text) != 9 or text[7] not in "123" or text[8] not in "01":
                return UNDESCRIBED
            code, order = text[7:9], "reply_first"
        elif param in AVMT_CODES:
            code, order = param, "act_first"
        else:
            return UNDESCRIBED
        if code[0] in "13":
            self.laser = code[1] == "0"  # AV3: 11 and 31 blank, 10 and 30 light
            self._act("laser:on" if self.laser else "laser:off", "pjlink")
        if code[0] in "23":
            self._set_muted(code[1] == "1", "pjlink", avmt=True)
        elif code == "10" and self.switches["avmt10.unmutes"]:  # H31: the stored value is one: 10 ends a mute
            was = self.muted if self.switches["mute.shared"] else self.muted_avmt
            if was:
                self._set_muted(False, "pjlink", avmt=True)
        self.avmt_stored = code
        self._act("avmt_store:" + code, "pjlink")
        return "OK", 0.0, order

    def _pj_SVOL(self, text, param, cls, firmware):
        if firmware:
            up = text.endswith("1")  # 08 R2.2: anything but 1 is a step down, `?` included
        elif param in ("0", "1"):
            up = param == "1"
        else:
            return UNDESCRIBED
        self._step_volume(1 if up else -1, "pjlink")
        return (NO_REPLY if self.switches["pjlink.svol_reply"] == "none" else "OK"), 0.0, "act_first"

    def _pj_RCNC(self, text, param, cls, firmware):
        digit = param[:1]  # only character 7 counts (FW)
        if digit != "" and digit in "012345678":
            cost = self._inject_cost()
            self._inject(RCNC_KEYS[int(digit)], "pjlink")
            return "OK", cost, "act_first"  # PJ17: the injection is synchronous
        if firmware and digit != "9":
            return UNDESCRIBED  # 08 R2.2: a non-digit, or no character 7, is closed
        return "ERR2", 0.0, "act_first"

    def _query(self, param, firmware, value):
        return (value, 0.0, "act_first") if firmware or param == "?" else UNDESCRIBED

    def _pj_INST(self, text, param, cls, firmware):
        return self._query(param, firmware, self.identity["inst"])

    def _pj_NAME(self, text, param, cls, firmware):
        return self._query(param, firmware, self.settings["name"])

    def _pj_INF1(self, text, param, cls, firmware):
        return self._query(param, firmware, self.identity["inf1"])

    def _pj_INF2(self, text, param, cls, firmware):
        return self._query(param, firmware, self.identity["inf2"])

    def _pj_INFO(self, text, param, cls, firmware):
        return self._query(param, firmware, self.identity["info"])

    def _pj_CLSS(self, text, param, cls, firmware):
        return self._query(param, firmware, self.identity["clss"])

    def _pj_SVER(self, text, param, cls, firmware):
        return self._query(param, firmware, self.identity["sver"])

    def _pj_RRES(self, text, param, cls, firmware):
        return self._query(param, firmware, self.identity["rres"])

    def _pj_IRES(self, text, param, cls, firmware):
        timing = self.signal.get(self.source, "") if self.foreground == "livetv" else ""
        return self._query(param, firmware, timing or self.switches["pjlink.ires_unavailable"])  # AV7

    # ----------------------------------------------------------------------------------------- 4660

    def k01_chunk(self, conn, chunk):
        """K3 to K8, §3.4, 08 R1.2 and R3: one recv of at most 100 bytes, matched as a whole."""
        self.sync()
        chunk = bytes(chunk)
        base = self._timing()["reply_ms"] / 1000.0
        for name, query in self.profile["k01_queries"].items():  # K7: a query frame (none exists, 08 R1.1)
            if query["frame"] is not None and chunk == query["frame"].encode("latin-1"):
                return self._k01_query(name, query, base)
        rows = self.profile["k01_table"]
        for row in rows:  # K4 step 1: the whole chunk, its CR included
            if row["match"] == "exact" and chunk == row["frame"].encode("latin-1"):
                return self._k01_run(row, None, base)
        prefix = self.switches["k01.wildcard"] == "prefix"
        for match, fixed in (("digits3", 5), ("any2", 6)):  # K4 steps 2 and 3
            if len(chunk) < fixed:
                continue
            for row in rows:
                if row["match"] == match and chunk[:fixed] == row["frame"][:fixed].encode("latin-1"):
                    value = self._k01_wildcard_value(chunk, match, prefix)
                    if value is not None:
                        return self._k01_run(row, value, base)
        return ChunkResult(None, None, "unmatched", base, "act_first", [])  # K5

    @staticmethod
    def _k01_wildcard_value(chunk, match, prefix):
        """The value of a wildcard row, or None when the chunk does not match (k01.wildcard)."""
        if prefix:  # 08 R3.1: no length, digit or CR check; unparseable is 0 (digits3) or -1 (any2)
            if match == "digits3":
                return _java_int(chunk[5:8], 0) if len(chunk) >= 8 else 0
            return _java_int(chunk[6:8], -1) if len(chunk) >= 8 else -1
        if len(chunk) != 9 or chunk[8:] != b"\r":  # K4 strict: exactly one frame
            return None
        if match == "digits3":
            return int(chunk[5:8]) if chunk[5:8].isdigit() else None
        return int(chunk[6:8]) if chunk[6:8].isdigit() else -1  # K6: not two digits is out of range

    def _k01_query(self, name, query, base):
        reply = ACK if self.switches["k01.query_ack"] == "before" else b""
        if query["reply"] is not None:
            values = {
                "volume": str(self.volume),
                "muted": "1" if self.muted else "0",
                "mac": profiles.format_mac(self.identity["mac"]),
                "name": self.settings["name"],
                "source": self.source,
                "temperature": str(TEMPERATURE),
            }
            text = query["reply"]
            for key, value in values.items():
                text = text.replace("{" + key + "}", value)
            reply += text.encode("latin-1", "replace")
        return ChunkResult(reply or None, "query:" + name, "ok", base, "act_first", [])

    def _k01_run(self, row, value, base):
        mark = self._seq
        action, ack = row["action"], row["ack"]
        early = ack == "before" or (
            ack == "after" and self.switches["k01.ack_before_effect"] and action.startswith(KEY_ROW_PREFIXES)
        )
        order = "reply_first" if early else "act_first"
        reply = {"after": ACK, "before": ACK, "nak": NAK, "none": None}[ack]
        if action in VOLUME_STEP_ACTIONS and not self.switches["k01.ack_volume"]:
            reply = None  # H30: whether every volume step is acknowledged (the step still happens)
        delay = base
        if action == "none":
            pass  # an empty stub or no handler (08 R1.2)
        elif action.startswith("key:"):
            cost = self._inject_cost()
            self._inject(action[4:], "k01")
            if not early and reply is not None:
                delay += cost  # K6: the ACK waits for the injection
        elif action.startswith("source:"):
            self._select_source(action[7:], "k01", network=True)
        elif action == "foreground:home":
            self._set_foreground("home", "k01")
        elif action in ("mute:on", "mute:off"):
            self._set_muted(action == "mute:on", "k01")
        else:
            field = action[: -len(":set")]
            top = {"volume": self.switches["volume.max"], "picture_mode": 9}.get(field)
            mode = self.switches["k01.out_of_range"]
            if top is not None and mode == "ignore":  # 08 R1.2, R3.1: these rows are stubs; nothing, any value
                return ChunkResult(None, row["id"], "ok", delay, "act_first", [])
            if top is not None and not 0 <= value <= top:  # K6, k01.out_of_range
                if mode != "clamp":
                    return ChunkResult(NAK if mode == "nak" else None, row["id"], "ok", delay, "act_first", [])
                value = max(0, min(top, value))
            setattr(self, field, value)
            self._act("%s:%d" % (field, value), "k01")
        return ChunkResult(reply, row["id"], "ok", delay, order, self._since(mark))

    # ----------------------------------------------------------------------------------------- UDP, WoL

    def _search_delay_s(self):
        """udp.srch_delay_ms in seconds: one number, or a seeded random point of its range [low, high]."""
        low, high = profiles.srch_delay_range(self.switches["udp.srch_delay_ms"])
        return (low if low == high else self._rng_search.uniform(low, high)) / 1000.0

    def udp_in(self, data, src, broadcast=False):
        """PU1 to PU3, 08 R2.4: a datagram to UDP 4352 from `src` (host, port); the replies to send. A search
        sent to a broadcast address never arrives while udp.srch_filtered is on (address-follow FM1)."""
        self.sync()
        if self._ports()["udp"] != "serve" or SRCH not in bytes(data):
            return []
        if broadcast and self.switches["udp.srch_filtered"]:
            return []  # PU7: it never arrived, so nothing is recorded
        reply_to = self.switches["udp.srch_reply_to"]  # notify_port: 4352's stand-in on loopback (ST4)
        port = {"source": src[1], "notify_port": self.settings["notify_port"]}.get(reply_to, FIXED_SEARCH_PORT)
        reply = ("%2ACKN=" + self._mac_text() + self.switches["udp.ackn_terminator"]).encode("ascii")
        return [((src[0], port), reply, self._search_delay_s())]

    def wol_in(self, data):
        """WL2, WL3, WL5: one datagram to the Wake-on-LAN listener."""
        self.sync()
        found = magic_macs(data)
        if not found:
            return WolResult("not_magic", None)
        if profiles.parse_mac(self.identity["mac"]) not in found:
            return WolResult("other_mac", None)
        if self.power == "mains_off":
            return WolResult("ignored", "mains off")
        if not self.wol_armed:
            return WolResult("ignored", "not armed")
        if self.power == "on":
            return WolResult("ignored", "already on")
        if self.power in TRANSITIONS:
            return WolResult("ignored", "in a transition")
        kind, switch = ("resume", "wol.from_standby") if self.power == "standby" else ("cold", "wol.from_off")
        if not self.switches[switch]:
            return WolResult("ignored", "not from " + self.power)
        self._start_boot(kind, "wol")
        return WolResult("woke", None)

    # ----------------------------------------------------------------------------------------- remote, events

    def key(self, name):
        """A key of the remote (§1.6); returns the actions it caused."""
        if name not in REMOTE_KEYS and name not in PICKS:
            raise ValueError("unknown key %r (one of %s)" % (name, ", ".join(list(REMOTE_KEYS) + list(PICKS))))
        self.sync()
        mark = self._seq
        if self.power == "on" or (self._dialog_up() and name not in ("power",)):
            if name in PICKS:
                self._select_source(PICKS[name], "remote", network=False)
            else:
                self._inject(REMOTE_KEYS[name], "remote")
        elif name == "power" and self.power in ("standby", "off"):  # PW4, PW5
            self.keys.append({"key": "power", "channel": "remote"})
            self._start_boot("resume" if self.power == "standby" else "cold", "remote")
        else:
            self._record("ignored", "remote key %s in %s" % (name, self.power))  # PW7, §1.6
        self.sync()
        return self._since(mark)

    def event(self, name, **args):
        """A house event (§1.6); returns the actions it caused. ValueError on an unknown event or argument."""
        if name not in EVENTS:
            raise ValueError("unknown event %r (one of %s)" % (name, ", ".join(EVENTS)))
        self.sync()
        mark = self._seq
        handler = getattr(self, "_event_" + name)
        try:
            handler(**args)
        except TypeError as err:
            raise ValueError("event %s: %s" % (name, err)) from None
        self.sync()
        return self._since(mark)

    def _event_advance(self, s):
        """The fake clock jumps ahead, firing what falls due on the way."""
        self.clock.advance(_number(s, "advance s"))
        self._record("event", "advance %s s" % s)

    def _event_mains_off(self):
        """PW8: every port silent at once, connections abandoned, packets ignored."""
        self._tr = None
        self._link_down_until = None
        self._link_cause = None
        self._outbox = []
        self.power = "mains_off"
        self._record("transition", "mains off")

    def _event_mains_on(self):
        """PW8: `off`, or a cold boot when mains.after is boot."""
        if self.power != "mains_off":
            self._record("ignored", "mains on: the mains are on")
            return
        self.power = "off"
        self._record("transition", "mains on")
        if self.switches["mains.after"] == "boot":
            self._start_boot("cold", "control")

    def _require_on(self, what):
        if self.power != "on":
            raise ValueError("%s needs the projector on, not %s" % (what, self.power))

    def _apply_factory(self):
        """ST7: the factory settings, volume and picture mode; ST3: wol_armed follows the menu; the PJLink
        database starts again (AV4: AVMT ? at pjlink.avmt_initial; ASSUMED that a reset clears it)."""
        factory = self.profile["factory"]
        for key in SETTING_KEYS:
            self.settings[key] = factory[key]
        self.volume = min(factory["volume"], self.switches["volume.max"])
        self.picture_mode = factory["picture_mode"]
        self.wol_armed = self.settings["wol"]
        self.avmt_stored = self.switches["pjlink.avmt_initial"]
        self._record("control", "factory settings (ST7)")

    def _event_firmware_update(self, sver=None, reset=True):
        """PW9: a to_off shutdown, update_s silent, then a cold boot with the new sver (factory settings)."""
        self._require_on("firmware_update")
        if sver is not None:
            profiles.check_value(sver, profiles.STR, "firmware_update sver")
        if not isinstance(reset, bool):
            raise ValueError("firmware_update reset: wanted true or false")
        self._start_shutdown("to_off", then=("update", {"sver": sver, "reset": reset}))

    def _event_factory_reset(self):
        """PW10: the factory settings, then a to_off shutdown and a cold boot."""
        self._require_on("factory_reset")
        self._apply_factory()
        self._start_shutdown("to_off", then=("cold", {}))

    def _event_connectivity_change(self, down_s=2):
        """PW11: every port silent for down_s, then a network-up. It is a plain link bounce: it replaces a link drop
        in progress, an address event's included, so the network-up that ends it is no address's (the Lua twin's
        link_gen does the same): it notifies whatever that address event asked."""
        down_s = _number(down_s, "connectivity_change down_s")
        self._link_down_until = self._t + down_s
        self._link_cause = None
        self._record("event", "link down for %s s" % down_s)

    def _event_signal(self, source, timing):
        """AV7: a source's timing text ("" for no signal)."""
        profiles.check_value(source, ("choice", SOURCES), "signal source")
        profiles.check_value(timing, profiles.STR, "signal timing")
        self.signal[source] = timing
        self._record("event", "signal %s %r" % (source, timing))

    def _event_foreground(self, app=None):
        """AV2: an app the user opened comes to the front."""
        self._require_on("foreground")
        self._record("event", "app %s in front" % (app if app is not None else "(unnamed)"))
        self._set_foreground("app", "control")

    def _event_replace_unit(self, mac=REPLACE_UNIT_MAC, settings="factory", **identity):
        """ID3: another unit at the address: its MAC and identity, factory (or the same) settings."""
        profiles.check_value(mac, ("mac",), "replace_unit mac")
        profiles.check_value(settings, ("choice", ("factory", "same")), "replace_unit settings")
        for key, value in identity.items():
            if key not in profiles.IDENTITY or key == "mac":
                raise ValueError("replace_unit: unknown argument %r" % key)
            profiles.check_value(value, profiles.STR, "replace_unit " + key)
        self.identity = dict(self.profile["identity"], mac=mac, **identity)
        if settings == "factory":
            self._apply_factory()
        self.wol_armed = self._armed_at_start()
        self._process_as_booted()
        self._record("event", "another unit, %s" % mac)

    def _event_address(self, host=None, down_s=None, notify=None, **args):
        """PW13, §6.2: the projector answers at `host` from now on. Without a host (the listeners moved, the
        servers' business) the model only records it. With only a host the move is instant and silent; with
        down_s or notify it is a change of IP address: the link is down for down_s (default 0, PW11) and then a
        network-up runs from the new address (`%2POWR=1` only the first time of the process, `%2LKUP=<mac>`),
        unless notify is false (nothing is sent) or udp.lkup_on_address_change is off (no connectivity change)."""
        shown = dict(args)
        for key, value in (("host", host), ("down_s", down_s), ("notify", notify)):
            if value is not None:
                shown[key] = value
        self._record("event", "address %s" % ", ".join("%s=%s" % item for item in sorted(shown.items())))
        if host is None:
            return
        profiles.check_value(host, profiles.STR, "address host")
        if notify is not None and not isinstance(notify, bool):
            raise ValueError("address notify: wanted true or false, not %r" % (notify,))
        if down_s is not None:
            _number(down_s, "address down_s")
        old = self.host
        if host != old:
            self._hosts.discard(old)
            self.host = host
        self._hosts.add(host)
        self._record("step", "address %s -> %s" % (old, host))
        if down_s is None and notify is None:
            return
        self._link_down_until = self._t + (0.0 if down_s is None else float(down_s))
        self._link_cause = {"host": host, "notify": notify is not False}
        self._record("event", "address %s: link down for %s s" % (host, 0 if down_s is None else down_s))

    # ----------------------------------------------------------------------------------------- faults

    def model_fault(self, kind, **params):
        """§5's boot_hang, slow_boot (factor) and ui_busy (ms); count: uses (boots, injections)."""
        self.sync()
        if kind not in MODEL_FAULTS:
            raise ValueError("not a model fault: %r (one of %s)" % (kind, ", ".join(MODEL_FAULTS)))
        record = dict(MODEL_FAULTS[kind])
        count = params.pop("count", None)
        for key in FAULT_PASSTHROUGH:
            params.pop(key, None)
        for key, value in params.items():
            if key not in record:
                raise ValueError("%s: unknown parameter %r" % (kind, key))
            low = 0.0 if key == "ms" else 1e-9
            record[key] = _number(value, "%s %s" % (kind, key), low)
        if count is None and kind in BOOT_FAULTS:
            count = 1
        if count is not None and (isinstance(count, bool) or not isinstance(count, int) or count < 1):
            raise ValueError("%s count: wanted a whole number from 1, not %r" % (kind, count))
        record["count"] = count
        self._model_faults[kind] = record
        self._record("fault", "%s %s" % (kind, record))
        return dict(record)

    def clear_model_fault(self, kind=None):
        """Clear one model fault, or all of them; how many were cleared."""
        self.sync()
        kinds = list(self._model_faults) if kind is None else [kind] if kind in self._model_faults else []
        for name in kinds:
            del self._model_faults[name]
        if kinds:
            self._record("fault", "cleared %s" % ", ".join(kinds))
        return len(kinds)

    # ----------------------------------------------------------------------------------------- state

    def state(self):
        """§1.1's fields (settings.password as settings.password_set), profile, switches and clock_s."""
        self.sync()
        settings = dict(self.settings)
        settings["password_set"] = bool(settings.pop("password"))
        return {
            "power": self.power,
            "phase": self._phase(),
            "ports": self._ports(),
            "source": self.source,
            "foreground": self.foreground,
            "laser": self.laser,
            "avmt_stored": self.avmt_stored,
            "volume": self.volume,
            "muted": self.muted,
            "muted_key": self.muted_key,
            "muted_avmt": self.muted_avmt,
            "host": self.host,
            "hosts": self.hosts,
            "picture_mode": self.picture_mode,
            "sdr_mode": self.sdr_mode,
            "hdr_mode": self.hdr_mode,
            "signal": dict(self.signal),
            "settings": settings,
            "wol_armed": self.wol_armed,
            "identity": dict(self.identity),
            "keys": [dict(entry) for entry in self.keys],
            "profile": self.profile["name"],
            "switches": dict(self.switches),
            "clock_s": self._t,
        }

    def get(self, path):
        """A dotted path of state() ("settings.pjlink", "ports.k01", "switches.wol.from_off", "keys.0.key")."""
        node = self.state()
        if isinstance(path, str) and path.startswith("switches."):
            parts = ["switches", path[len("switches.") :]]
        elif isinstance(path, str) and path:
            parts = path.split(".")
        else:
            raise ValueError("a dotted path, not %r" % (path,))
        for part in parts:
            if isinstance(node, dict) and part in node:
                node = node[part]
            elif isinstance(node, list) and part.isdigit() and int(part) < len(node):
                node = node[int(part)]
            else:
                raise ValueError("no such path: %s" % path)
        return node

    def set(self, path, value):
        """The control API's set (§6.2): settings, AV fields, power (PW12), identity, a profile path."""
        self.sync()
        if not isinstance(path, str):
            raise ValueError("a dotted path, not %r" % (path,))
        if path.startswith(("switches.", "timing.", "k01_queries.")):
            self.profile = profiles.apply_set(self.profile, {path: value})
        elif path == "power":
            self._jump(value)
        elif path.startswith("settings.") and path[len("settings.") :] in profiles.SETTINGS:
            key = path[len("settings.") :]
            profiles.check_value(value, profiles.SETTINGS[key], path)
            self.settings[key] = value
            if key == "wol":
                self.wol_armed = value  # ST3
        elif path.startswith("identity.") and path[len("identity.") :] in profiles.IDENTITY:
            profiles.check_value(value, profiles.IDENTITY[path[len("identity.") :]], path)
            self.identity[path[len("identity.") :]] = value
        elif path.startswith("signal.") and path[len("signal.") :] in SOURCES:
            profiles.check_value(value, profiles.STR, path)
            self.signal[path[len("signal.") :]] = value
        elif path in AV_FIELDS:
            profiles.check_value(value, self._av_spec(path), path)
            setattr(self, path, value)
        else:
            raise ValueError("cannot set %r" % path)
        self._record("control", "set %s = %r" % (path, value))
        self.sync()

    def _av_spec(self, path):
        if path == "volume":
            return ("int", 0, self.switches["volume.max"])
        return AV_FIELDS[path]

    def _jump(self, power):
        """PW12: a direct jump, no timeline, no notification."""
        if power not in JUMP_POWERS:
            raise ValueError("power: wanted one of %s, not %r" % (", ".join(JUMP_POWERS), power))
        self._tr = None
        if power == "mains_off":
            self._link_down_until = None
            self._link_cause = None
            self._outbox = []
        self.power = power
        if self.foreground in ("boot", "dialog"):
            self.foreground = "livetv"

    def load_profile(self, profile, overrides=None):
        """Another profile in force (POST /profile): its switches, timing, queries, table, factory values
        and identity; the settings and the AV state kept."""
        self.sync()
        if isinstance(profile, str):
            profile = profiles.resolve(profile, set=overrides)
        else:
            profile = profiles.apply_set(profile, overrides) if overrides else copy.deepcopy(profile)
            profile.setdefault("k01_table", self.profile["k01_table"])
            profile.setdefault("name", "custom")
            profiles.validate_profile(profile)
        self.profile = profile
        self.identity = dict(profile["identity"])
        self.volume = min(self.volume, self.switches["volume.max"])
        self._record("control", "profile %s" % profile["name"])


AV_FIELDS = {
    "source": ("choice", SOURCES + (OTHER_SOURCE,)),
    "foreground": ("choice", profiles.FOREGROUNDS),
    "laser": profiles.BOOL,
    "avmt_stored": profiles.STR,
    "volume": None,  # 0 to volume.max (_av_spec)
    "muted": profiles.BOOL,
    "muted_key": profiles.BOOL,
    "muted_avmt": profiles.BOOL,
    "picture_mode": ("int", 0, 9),
    "sdr_mode": ("int", 0, 999),
    "hdr_mode": ("int", 0, 999),
    "wol_armed": profiles.BOOL,
}
