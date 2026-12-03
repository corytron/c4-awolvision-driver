#!/usr/bin/env python3
"""The same read-only probes against the fake and the real LTV-3500 Pro, and the difference (§8).

docs/fake-projector-design.md §8. `tools/fakepj.py conform ...` forwards here (main); it also runs alone
(python3 -I tools/fakepj/conformance.py ...).

  record --target real --host ADDRESS --out PATH [--only C2,C3] [--budget 120] [--pace-ms 250]
         [--greeting-wait 35] [--confirm ADDRESS]
      Prints what it will send, where and for how long (every line, every port, the limits), then stops
      unless --confirm repeats the address. Confirmed, it runs §8.2's probes C2 to C13, with AFC1 after C12, in
      that order (C1, the greeting, and C14, the timings, come from them) and writes the redacted transcript to
      PATH.
  record --target fake [--profile ltv3500pro] [--seed REAL.json] --out PATH [--only ...] [--budget ...]
      The same probes against the Python fake (tools/fakepj/server.py), started on loopback ports the
      system picks and stopped at the end. --seed first gives the fake the state a real transcript shows
      (the input or Android in front, the name, AVMT ?, IRES ?), so value probes compare exactly.
  diff A.json B.json [--report PATH]
      Bytes and ends exactly (value probes by shape unless one file was seeded from the other), timings
      reported and never a difference; each difference names the rules and switches (§1.7) it bears on.

What may be sent, and how, is tools/fakepj/safety.py: a closed allow-list checked for the whole plan
before any socket exists and again before each exchange; one exchange at a time, paced, within a budget
of seconds and of exchanges; nothing to TCP 4660 but the frames with a recorded source (none today, so
C13 only connects, watches and closes); the PJLink search over UDP, once unicast (C12) and once broadcast
(AFC1); no Wake-on-LAN.
The house rule on TCP 4352 (CLAUDE.md): each connection reads the greeting, sends its one line at once,
reads the reply and is closed when the projector closes it or after a short silence; C10 sends its
second line after the reply and C11 its two lines in one write, as the probes themselves.

The sockets: PJLink and 4660 through tools/fakepj/wire.py (pjlink_exchange, K01Conn; §7.4); the search
through two UDP sockets of this script, because C12 also listens on this VM's UDP 4352 and times the
replies, which wire.udp_exchange does not. They bind one local address, never the wildcard: the one the
system routes to the projector (read from a UDP socket connected to it, which sends nothing), 127.0.0.1 for
the fake. The search reply comes back unicast to UDP 4352 of that address (08 R2.4); when that port is
taken there, the transcript says the listener was unavailable.

AFC1 (address-follow-design.md §13.6, read-only): after C12, the same search datagram `%2SRCH` sent once to the
broadcast address of the projector's /24 (a.b.c.255 of --host's own a.b.c: no other destination exists, §13.6 says
the subnet's broadcast and the driver searches the /24, AF20), with this VM listening on UDP 4352, for
broadcast_wait_s (12 s): every datagram that comes back is recorded (the projector's own with its source port, the
port it went to, its delay and its MAC's letter case; any other device's counted and its payload kept redacted, never
its address). It changes nothing and reaches every
PJLink device on the segment, each of which answers as a read; it tests the projector's reply to a broadcast sent
from this VM, not the controller's `C4:SendBroadcast` (v1's K16). The guard that admits it is `Guard` below: the
datagram must be one of safety.SEARCH_DATAGRAMS and the destination the directed broadcast of the /24 the target
is on (safety.py's own check, which has no broadcast, still admits the datagram on UDP 4352 and does the pacing, the
budget and the one-at-a-time rule). A send that fails (no route to the /24, an output firewall) is recorded in the
entry ("broadcast: error: ENETUNREACH") and the run goes on: it never loses the transcript. Against the fake the
datagram goes unicast to the fake's UDP port (a loopback fake has no broadcast address), recorded as simulated.

Transcript (JSON): {format, version, meta, exchanges, summary}. Each exchange: id (C3.2), probe, channel,
line (the allow-listed writes), sent, connect, t_connect_ms, greeting, t_greeting_ms, reply, t_reply_ms,
end, t_end_ms (bytes as escaped text, times in ms from the start of the exchange), held, and for C12
replies [{via, from, data, t_ms}], listener and others. Privacy: the address reads 10.0.2.160 and every
MAC 00:00:5e:00:53:01 in the letter case it arrived in (meta.mac_case), a NAME other than AWOL <name>;
the file is written only to the path named, and inside the repository only under build/.

Exit codes: record 0 written (a projector that does not answer is a finding, not a failure), 1 refused or
not confirmed (nothing sent, nothing written) or the fake could not start; diff 0 no difference, 1
differences; 2 usage or an unreadable file; 130 interrupted. Standard library only; safe under python3 -I.
"""

import argparse
import contextlib
import dataclasses
import datetime
import ipaddress
import json
import os
import re
import secrets
import select
import socket
import statistics
import sys
import tempfile
import time
from typing import NamedTuple

if __package__ in (None, ""):  # run as a script, also under python3 -I
    sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from fakepj import safety  # noqa: E402

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(TOOLS)
FORMAT = "fakepj-conformance"
VERSION = 1
PROG = "fakepj.py conform"

# §8.2, in order of value (C1, the greeting, is recorded by every PJLink probe, the first of them C2).
# Each probe: its channel and the writes of each of its exchanges; safety.py holds the same lines as the
# allow-list, written out separately, and refuses anything that is not there. C9 leaves out §8.2's two
# lines with no `%` (`#1NAME ?`, `PJLINK 2`): with a password set they kill the PJLink server (safety.py).
PROBES = (
    ("C2", "pjlink", ((b"%1POWR ?\r",),)),
    (
        "C3",
        "pjlink",
        ((b"%1NAME ?\r",), (b"%1INF1 ?\r",), (b"%1INF2 ?\r",), (b"%1INFO ?\r",), (b"%1CLSS ?\r",), (b"%2SVER ?\r",)),
    ),
    ("C4", "pjlink", ((b"%2POWR ?\r",), (b"%2NAME ?\r",), (b"%2CLSS ?\r",), (b"%2INF2 ?\r",))),
    ("C5", "pjlink", ((b"%1INPT ?\r",), (b"%2INPT ?\r",), (b"%1INST ?\r",), (b"%2INST ?\r",))),
    ("C6", "pjlink", ((b"%1AVMT ?\r",),)),
    ("C7", "pjlink", ((b"%2IRES ?\r",), (b"%2RRES ?\r",))),
    (
        "C8",
        "pjlink",
        (
            (b"%1LAMP ?\r",),
            (b"%1ERST ?\r",),
            (b"%2FILT ?\r",),
            (b"%2SNUM ?\r",),
            (b"%2FREZ ?\r",),
            (b"%2INNM ?31\r",),
            (b"%2RLMP ?\r",),
            (b"%1ZZZZ ?\r",),
        ),
    ),
    (
        "C9",
        "pjlink",
        (
            (b"%1name ?\r",),
            (b"%1NAME?\r",),
            (b"%9NAME ?\r",),
            (b"%1NAME ?\n",),
            (b"%1NAME ?\r\n",),
        ),
    ),
    ("C10", "pjlink", ((b"%1POWR ?\r", b"%1NAME ?\r"),)),
    ("C11", "pjlink", ((b"%1NAME ?\r%1INF1 ?\r",),)),
    ("C12", "udp", ((b"%2SRCH\r",),)),
    ("AFC1", "broadcast", ((b"%2SRCH\r",),)),  # address-follow §13.6: C12's datagram, once, to the /24's broadcast
    ("C13", "k01", ((),)),  # its writes: c13_writes()
)
BROADCAST_CHANNEL = "broadcast"
# Where each channel's exchanges go on the projector; AFC1's port is C12's.
CHANNEL_PORTS = dict(safety.PORTS, **{BROADCAST_CHANNEL: safety.SEARCH_PORT})
# §8.2 C13's line, whose first bytes start no frame. It is sent only once safety.K01_FRAMES lists it with a
# recorded source; until then C13 connects, watches 2 s, checks the connection is open and closes.
C13_LINE = b"ZZZZZZZZ\r"
PROBE_IDS = ("C1",) + tuple(p[0] for p in PROBES) + ("C14",)  # C1 to C14 and AFC1
PJLINK_PROBES = frozenset(p[0] for p in PROBES if p[1] == "pjlink")

# The probe-to-switch map: the rules (§1 to §4) and the profile switches and keys (§1.7, §1.8) a difference
# bears on. A greeting difference is C1's, a timing C14's (never a difference); `end` and `connect`
# differences add FIELD_BEARS_ON's.
BEARS_ON = {
    "C1": (("PJ9", "PJ10", "PJ2", "PJ3"), ("pjlink.seed_case", "pjlink.auth_timeout_s")),
    "C2": (("PJ16", "PW7"), ("pjlink.powr_query", "pjlink.reply_class")),
    "C3": (
        ("ID2", "ST5"),
        ("identity.inf1", "identity.inf2", "identity.info", "identity.clss", "identity.sver", "settings.name"),
    ),
    "C4": (("PJ12", "PJ16"), ("pjlink.reply_class", "pjlink.powr_query", "identity.clss")),
    "C5": (("AV1", "AV2", "PJ16"), ("pjlink.reply_class", "identity.inst", "input.from_android")),
    "C6": (("AV4",), ("pjlink.avmt_initial",)),
    "C7": (("AV7",), ("pjlink.ires_unavailable", "identity.rres")),
    "C8": (("PJ14",), ("pjlink.errors",)),
    "C9": (
        ("PJ5", "PJ12", "PJ13", "PJ15"),
        ("pjlink.command_case", "pjlink.header", "pjlink.undescribed_param", "pjlink.errors"),
    ),
    "C10": (("PJ5", "PJ6"), ("pjlink.sessions", "pjlink.session_idle_s")),
    "C11": (("PJ5", "PJ6"), ("pjlink.sessions",)),
    "C12": (("PU1", "PU2"), ("udp.srch_reply_to", "udp.srch_delay_ms", "udp.mac_case")),
    "AFC1": (
        ("PU1", "PU2", "F11"),
        ("udp.srch_reply_to", "udp.srch_delay_ms", "udp.mac_case", "udp.srch_filtered"),
    ),
    "C13": (("K1", "K2", "K5"), ("k01.enabled", "k01.idle_timeout_s")),
    "C14": (("PJ7",), ("timing.reply_ms",)),
}
BEARS_ON_LINE = {
    ("C3", "NAME"): ("settings.name",),
    ("C3", "INF1"): ("identity.inf1",),
    ("C3", "INF2"): ("identity.inf2",),
    ("C3", "INFO"): ("identity.info",),
    ("C3", "CLSS"): ("identity.clss",),
    ("C3", "SVER"): ("identity.sver",),
    ("C4", "POWR"): ("pjlink.reply_class", "pjlink.powr_query"),
    ("C4", "NAME"): ("pjlink.reply_class", "settings.name"),
    ("C4", "CLSS"): ("pjlink.reply_class", "identity.clss"),
    ("C4", "INF2"): ("pjlink.reply_class", "identity.inf2"),
    ("C5", "INPT"): ("pjlink.reply_class", "input.from_android"),
    ("C5", "INST"): ("pjlink.reply_class", "identity.inst"),
    ("C7", "IRES"): ("pjlink.ires_unavailable",),
    ("C7", "RRES"): ("identity.rres",),
}
FIELD_BEARS_ON = {
    "end": (("PJ6",), ("pjlink.sessions",)),
    "connect": (("ST1", "PW1"), ("settings.pjlink", "standby.ports", "off.ports")),
}
FIELDS = {
    "pjlink": ("sent", "connect", "greeting", "reply", "end"),
    "udp": ("sent", "replies"),
    "broadcast": ("sent", "replies"),
    "k01": ("sent", "connect", "greeting", "reply", "end"),
}
END_CLASS_PROBES = frozenset({"C10"})  # PJ5: FIN or RST, whichever the race gives; compared as "closed"
VALUE_COMMANDS = ("INPT", "NAME", "AVMT", "IRES")
VALUE_SHAPES = {
    "INPT": ((r"3[0-9]", "3x"),),
    "NAME": ((r".+", "<text>"),),
    "AVMT": ((r"[0-9]{2}", "nn"),),
    "IRES": ((r"[0-9]+ [0-9]+.*", "w h"),),
}
VALUE_RE = re.compile(r"(?i)(?:^|(?<=[\r\n]))([^\r\n=]{0,2}(INPT|NAME|AVMT|IRES)=)([^\r\n]*)")
SOURCE_BY_INPT = {"31": "hdmi1", "32": "hdmi2", "33": "hdmi3", "34": "av"}

SECTION = "§8"
MAX_OTHERS = 64  # AFC1: other devices' datagrams kept in detail
PJLINK_DATAGRAM_RE = re.compile(rb"^%[12][A-Z]{4}=[ -~]*[\r\n]*$")  # a PJLink reply or notification, plain text


class Exchange(NamedTuple):
    id: str
    probe: str
    channel: str
    port: int  # on the projector: 4352 (TCP and UDP) or 4660
    writes: tuple


@dataclasses.dataclass
class Options:
    target: str
    out: str
    host: str = None
    confirm: str = None
    only: tuple = None
    budget_s: float = 120.0
    pace_s: float = None  # default: safety.MIN_PACE_S against a real projector, 0 against the fake
    greeting_wait_s: float = None  # default: 35 s real, 5 s fake
    profile: str = None  # fake only; default ltv3500pro
    seed: str = None  # fake only
    # Not on the command line: the probe's own timings (the tests shorten them).
    connect_timeout_s: float = 2.0
    reply_wait_s: float = 2.0  # silence after the last byte before the client closes
    udp_wait_s: float = 3.0
    broadcast_wait_s: float = None  # AFC1: how long the replies are collected (default: real 12 s, fake 3 s)
    k01_watch_s: float = 2.0
    held_s: float = 5.0  # a slower greeting: "PJLink held by another client" (UNIT 00)
    listen_port: int = safety.SEARCH_PORT  # C12's listener; None: no listener
    max_failures: int = 2  # PJLink exchanges in a row with no greeting before PJLink is left alone

    def __post_init__(self):
        real = self.target == "real"
        if self.pace_s is None:
            self.pace_s = safety.MIN_PACE_S if real else 0.0
        if self.greeting_wait_s is None:
            self.greeting_wait_s = 35.0 if real else 5.0
        if self.broadcast_wait_s is None:
            self.broadcast_wait_s = 12.0 if real else 3.0
        if not real and self.profile is None:
            self.profile = "ltv3500pro"


# --- the plan -------------------------------------------------------------------------------------------------


def c13_writes():
    """C13's writes: its line once safety.K01_FRAMES lists it with a recorded source, else none."""
    return (C13_LINE,) if safety.k01_source(C13_LINE) else ()


def parse_only(text):
    """--only's probe ids (C1 to C14 and AFC1), or None for every probe; ValueError for an unknown one."""
    if not text:
        return None
    ids = tuple(part.strip().upper() for part in re.split(r"[,\s]+", text) if part.strip())
    unknown = [p for p in ids if p not in PROBE_IDS]
    if unknown:
        raise ValueError("--only: unknown probe %s (C1 to C14 and AFC1)" % ", ".join(unknown))
    return ids


def plan(only=None):
    """The exchanges to run, in order. C14 (every timing) means every probe; C1 alone means C2."""
    wanted = None if not only or "C14" in only else set(only)
    if wanted is not None and "C1" in wanted and not wanted & PJLINK_PROBES:
        wanted.add("C2")
    exchanges = []
    for probe, channel, scripts in PROBES:
        if wanted is not None and probe not in wanted:
            continue
        if probe == "C13":
            scripts = (c13_writes(),)
        for n, writes in enumerate(scripts, 1):
            exchanges.append(Exchange("%s.%d" % (probe, n), probe, channel, CHANNEL_PORTS[channel], tuple(writes)))
    return exchanges


def check_exchange(channel, port, writes):
    """safety.check_exchange, which also knows AFC1's channel: the datagram of a broadcast exchange must be on
    safety's list of datagrams (C12's search, nothing else), to UDP 4352, and never a magic packet."""
    if channel == BROADCAST_CHANNEL:
        writes = tuple(writes)
        if len(writes) != 1:
            raise safety.Refused("UDP broadcast: one datagram per exchange")
        safety.check_exchange("udp", port, writes)
        return
    safety.check_exchange(channel, port, writes)


def check_broadcast_address(address, host=None):
    """The normalised destination of AFC1's datagram: a private network's directed broadcast (an IPv4 literal
    ending in .255 on a private network), never the limited broadcast 255.255.255.255, a loopback or multicast
    address, or a host's own. With `host` it must also be the broadcast of that host's own /24 (the first three
    octets the same), so the one datagram that is not unicast stays on the projector's segment. safety.Refused
    otherwise."""
    try:
        parsed = ipaddress.IPv4Address(address)
    except (TypeError, ValueError):
        raise safety.Refused("broadcast %r: an IPv4 address, written out" % (address,)) from None
    if (
        not isinstance(address, str)
        or parsed.is_loopback
        or parsed.is_unspecified
        or parsed.is_multicast
        or parsed == ipaddress.IPv4Address("255.255.255.255")
        or not parsed.is_private
        or not str(parsed).endswith(".255")
    ):
        raise safety.Refused(
            "broadcast %s: AFC1 goes to a private network's directed broadcast address (a.b.c.255), never to the "
            "limited broadcast, a loopback address or one host" % parsed
        )
    if host is not None:
        try:
            network = str(ipaddress.IPv4Address(host)).rsplit(".", 1)[0]
        except (TypeError, ValueError):
            raise safety.Refused("broadcast %s: the host %r is not an IPv4 address" % (parsed, host)) from None
        if str(parsed).rsplit(".", 1)[0] != network:
            raise safety.Refused(
                "broadcast %s is not the broadcast address of the /24 of %s: AFC1 stays on the projector's own segment"
                % (parsed, host)
            )
    return str(parsed)


def directed_broadcast(host):
    """The broadcast address of the /24 that holds `host` (a.b.c.255), the one the driver searches (AF20)."""
    return check_broadcast_address(str(ipaddress.IPv4Address(host)).rsplit(".", 1)[0] + ".255", host)


class Guard(safety.Guard):
    """safety.Guard that also admits AFC1's broadcast exchange: its datagram is checked here (check_exchange),
    the rest, the one-at-a-time rule, the pacing and the budget, is safety's, run as for C12's datagram."""

    def exchange(self, channel, port, writes):
        if channel == BROADCAST_CHANNEL:
            check_exchange(channel, port, writes)
            return super().exchange("udp", port, writes)
        return super().exchange(channel, port, writes)


def check_plan(exchanges):
    """Every exchange against the allow-list; raises safety.Refused at the first one off it."""
    if len(exchanges) > safety.MAX_EXCHANGES:
        raise safety.Refused("%d exchanges: at most %d in one run" % (len(exchanges), safety.MAX_EXCHANGES))
    for exchange in exchanges:
        try:
            check_exchange(exchange.channel, exchange.port, exchange.writes)
        except safety.Refused as refusal:
            raise safety.Refused("%s: %s" % (exchange.id, refusal)) from None


def line_text(writes):
    return " + ".join(safety.escape(w) for w in writes) if writes else ""


def longest_s(opts, exchanges):
    """An upper bound on one run's length: the budget, then the longest exchange that may start before it ends."""
    worst = 0.0
    for ex in exchanges:
        if ex.channel == "pjlink":
            silences = 1 + len(ex.writes)  # wire waits reply_wait_s of silence after each write
            one = opts.connect_timeout_s + opts.greeting_wait_s + silences * opts.reply_wait_s
        elif ex.channel == "udp":
            one = opts.udp_wait_s
        elif ex.channel == BROADCAST_CHANNEL:
            one = opts.broadcast_wait_s
        else:
            one = opts.connect_timeout_s + opts.k01_watch_s * (1 + bool(ex.writes))
        worst = max(worst, one)
    return opts.budget_s + opts.pace_s + worst


def describe(opts, host, exchanges):
    """What a real run will do, where and for how long (printed before anything is sent)."""
    by = {"pjlink": [], "udp": [], "k01": [], BROADCAST_CHANNEL: []}
    for ex in exchanges:
        by[ex.channel].append(ex)
    out = ["Read-only conformance probes of the projector at %s (docs/fake-projector-design.md %s):" % (host, SECTION)]
    if by["pjlink"]:
        out.append(
            "  TCP %d (PJLink): %d connections, one at a time: wait up to %g s for the greeting, send the line,"
            " read the reply, close when the projector closes or after %g s of silence (C10 sends its second"
            " line after the reply, C11 its two lines in one write)."
            % (safety.PJLINK_PORT, len(by["pjlink"]), opts.greeting_wait_s, opts.reply_wait_s)
        )
    if by["udp"]:
        listen = (
            "listening on this VM's UDP %d meanwhile" % opts.listen_port if opts.listen_port else "no second listener"
        )
        out.append(
            "  UDP %d: one datagram, the PJLink search %s, unicast from a port the system picks; replies"
            " collected for %g s, %s."
            % (safety.SEARCH_PORT, safety.escape(by["udp"][0].writes[0]), opts.udp_wait_s, listen)
        )
    for ex in by[BROADCAST_CHANNEL]:
        where = directed_broadcast(host)
        out.append(
            "  UDP %d, AFC1: the same search %s once, as a BROADCAST to %s, from a port the system picks; every"
            " PJLink device on this segment may answer (a read); replies collected for %g s on this VM's UDP %d."
            " Other devices' answers are counted and their payloads kept redacted, never their addresses."
            % (safety.SEARCH_PORT, safety.escape(ex.writes[0]), where, opts.broadcast_wait_s, safety.SEARCH_PORT)
        )
    for ex in by["k01"]:
        sent = "nothing sent" if not ex.writes else "sends %s" % line_text(ex.writes)
        out.append(
            "  TCP %d: one connection, %s, watched %g s, then closed." % (safety.K01_PORT, sent, opts.k01_watch_s)
        )
    out.append(
        "  Never: Wake-on-LAN, any datagram but that one search (the unicast one and AFC1's broadcast), any line"
        " outside the allow-list (safety.py)."
    )
    out.append(
        "  At least %d ms between exchanges; no exchange starts after %g s or after %d exchanges; at most about"
        " %d s in all (seconds if nothing holds the PJLink port)."
        % (int(round(opts.pace_s * 1000)), opts.budget_s, len(exchanges), int(longest_s(opts, exchanges) + 0.999))
    )
    out.append("  The exchanges:")
    for ex in exchanges:
        out.append("    %-6s %s %s" % (ex.id, ex.channel, line_text(ex.writes) or "(connect, watch, close)"))
    return "\n".join(out)


# --- the sockets ----------------------------------------------------------------------------------------------


def _ms(start):
    return int(round((time.monotonic() - start) * 1000))


def _wire():
    from fakepj import wire

    return wire


class Net:
    """One run's sockets: host and the port of each channel (pjlink, k01, udp) where they really are, and
    `local`, the one local address its sockets bind: never the wildcard (safety.check_bind_address).

    A real run's Net is make_real_net(host): the projector's own ports, and the local address the system
    routes to it (local_address_for). The fake's: loopback, 127.0.0.1 and the ports the fake's servers got.
    The Guard checks each exchange against the projector's ports (safety.PORTS); the Net only says where
    those are.
    """

    def __init__(self, host, ports, *, local, listen_port, wire=None, broadcast_to=None):
        self.host = host
        self.ports = dict(ports)
        self.local = safety.check_bind_address(local)
        self.listen_port = listen_port
        # AFC1's destination (real): checked here whoever makes the Net, against this host's /24; None: unicast to
        # the host, as simulated
        self.broadcast_to = None if broadcast_to is None else check_broadcast_address(broadcast_to, host)
        self._wire = wire

    @property
    def wire(self):
        if self._wire is None:
            self._wire = _wire()
        return self._wire

    def run(self, exchange, opts):
        if exchange.channel == "pjlink":
            return self.pjlink(exchange.writes, opts)
        if exchange.channel == "udp":
            return self.search(exchange.writes[0], opts)
        if exchange.channel == BROADCAST_CHANNEL:
            return self.search(exchange.writes[0], opts, broadcast=True)
        return self.k01(exchange.writes, opts)

    def pjlink(self, writes, opts):
        """One connection through wire.pjlink_exchange; its transcript with bytes, not escaped text."""
        kwargs = {
            "connect_timeout": opts.connect_timeout_s,
            "greeting_timeout": opts.greeting_wait_s,
            "reply_timeout": opts.reply_wait_s,
        }
        if len(writes) == 2:
            line, kwargs["then_send"] = writes
        else:
            lines = safety.split_lines(writes[0])
            line = writes[0]
            if lines and len(lines) == 2:
                line, kwargs["then_send"] = lines
                kwargs["same_write"] = True
        try:
            t = self.wire.pjlink_exchange(self.host, self.ports["pjlink"], line, **kwargs)
        except OSError as error:
            return {"connect": "ok", "end": "error", "note": "the exchange failed: %s" % safety.errno_name(error)}
        result = {k: t.get(k) for k in ("connect", "t_connect_ms", "t_greeting_ms", "t_reply_ms", "end", "t_end_ms")}
        for key in ("sent", "greeting", "reply"):
            result[key] = safety.unescape(t[key]) if isinstance(t.get(key), str) else t.get(key)
        return result

    def search(self, data, opts, broadcast=False):
        """C12: the datagram from a port the system picks on the local address; replies to it and to the
        listener on that address's UDP 4352 (where 08 R2.4's reply goes), timed. A listener port already
        taken there is "unavailable", never a reason to bind anything wider.

        AFC1 (`broadcast`): the same datagram to broadcast_to, the /24's directed broadcast, collecting for
        opts.broadcast_wait_s: the projector's replies are kept as C12's are; every other device's is counted
        and, when it is a PJLink notification or reply, kept redacted (others_detail), never its address. With
        no broadcast_to (the fake: loopback has no broadcast address) the datagram goes unicast to the target's
        UDP port, and the entry says so (broadcast: simulated)."""
        result = {"sent": b"", "replies": [], "others": 0, "listener": "off"}
        wait_s = opts.udp_wait_s
        target = (self.host, self.ports["udp"])
        if broadcast:
            wait_s = opts.broadcast_wait_s
            result["others_detail"] = []
            result["broadcast"] = "directed" if self.broadcast_to else "simulated"
            if self.broadcast_to:
                target = (self.broadcast_to, safety.SEARCH_PORT)
        sender = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        listener = None
        try:
            try:
                if broadcast and self.broadcast_to:
                    sender.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
                sender.bind((self.local, 0))
            except OSError as error:
                return self._not_sent(result, error, broadcast)
            if self.listen_port is not None:
                listener = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                try:
                    listener.bind((self.local, self.listen_port))
                    result["listener"] = "ok"
                except OSError as error:
                    listener.close()
                    listener = None
                    result["listener"] = "unavailable: %s" % safety.errno_name(error)
            start = time.monotonic()
            try:
                sender.sendto(data, target)
            except OSError as error:  # no route to the /24 (ENETUNREACH), an output firewall (EPERM), EACCES
                return self._not_sent(result, error, broadcast)
            result["sent"] = data
            deadline = start + wait_s
            sockets = [s for s in (sender, listener) if s is not None]
            while True:
                left = deadline - time.monotonic()
                if left <= 0:
                    break
                ready, _, _ = select.select(sockets, [], [], left)
                for sock in ready:
                    try:
                        payload, source = sock.recvfrom(65535)
                    except OSError:
                        continue
                    if source[0] != self.host:
                        result["others"] += 1  # another device: counted, its address never kept
                        if broadcast and len(result["others_detail"]) < MAX_OTHERS:
                            result["others_detail"].append(
                                {
                                    "via": "source" if sock is sender else str(safety.SEARCH_PORT),
                                    "data": payload if PJLINK_DATAGRAM_RE.match(payload) else None,
                                    "length": len(payload),
                                    "t_ms": _ms(start),
                                }
                            )
                        continue
                    result["replies"].append(
                        {
                            "via": "source" if sock is sender else str(safety.SEARCH_PORT),
                            "from": "server_port" if source[1] == self.ports["udp"] else "other",
                            "data": payload,
                            "t_ms": _ms(start),
                        }
                    )
        finally:
            sender.close()
            if listener is not None:
                listener.close()
        return result

    @staticmethod
    def _not_sent(result, error, broadcast):
        """The entry of a datagram the system would not send: nothing was sent, no reply is waited for, and the
        run goes on to its other probes with the error recorded (AFC1's `broadcast` says it, the note says it for
        C12 too). A broadcast fails far more often than a unicast: no route to the /24, an output firewall."""
        reason = "error: %s" % safety.errno_name(error)
        result["sent"] = b""
        result["note"] = "the datagram was not sent (%s)" % reason
        if broadcast:
            result["broadcast"] = reason
        return result

    @staticmethod
    def failed(exchange, error):
        """What a probe that raised an OSError shows (any Net's, run() asks): no bytes, the error named, the same
        shape as the entry of a datagram that would not go."""
        raw = {"sent": b"", "replies": [], "others": 0, "listener": "not tried"}
        if exchange.channel == BROADCAST_CHANNEL:
            return Net._not_sent(raw, error, True)
        raw["note"] = "the exchange failed (error: %s)" % safety.errno_name(error)
        raw["connect"] = "error: %s" % safety.errno_name(error) if exchange.channel != "udp" else None
        return raw

    def k01(self, writes, opts):
        """C13: connect, take whatever comes for k01_watch_s, send the writes (none today), the same, close."""
        result = {"sent": b"", "greeting": None, "reply": None, "end": None}
        start = time.monotonic()
        try:
            conn = self.wire.K01Conn(self.host, self.ports["k01"], timeout=opts.connect_timeout_s, bind_host=self.local)
        except ConnectionRefusedError:
            result.update(connect="refused", t_connect_ms=_ms(start))
            return result
        except TimeoutError:
            result.update(connect="silent", t_connect_ms=_ms(start))
            return result
        except OSError as error:
            result.update(connect="error: %s" % safety.errno_name(error), t_connect_ms=_ms(start))
            return result
        result.update(connect="ok", t_connect_ms=_ms(start))
        with conn:
            result["greeting"], first, end = self._watch(conn, opts.k01_watch_s, start)
            result["t_greeting_ms"] = first
            if end is None and writes:
                for write in writes:
                    conn.write(write)
                    result["sent"] += write
                result["reply"], result["t_reply_ms"], end = self._watch(conn, opts.k01_watch_s, start)
            if end is None:  # still open? A pending end shows at once; late bytes join what came before them.
                late = conn.read(timeout=0)
                if late == b"":
                    end = conn.end or "fin"
                elif late:
                    key = "reply" if writes else "greeting"
                    result[key] = (result[key] or b"") + late
            result["end"] = end or "open"
            result["t_end_ms"] = _ms(start)
        return result

    @staticmethod
    def _watch(conn, seconds, start):
        got, first = b"", None
        deadline = time.monotonic() + seconds
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                return got, first, None
            data = conn.read(timeout=left)
            if data is None:
                continue
            if data == b"":
                return got, first, conn.end or "fin"
            if first is None:
                first = _ms(start)
            got += data


def local_address_for(host):
    """The local address the system routes to host: a UDP socket connected to it, read back with
    getsockname (a UDP connect sends no packet). OSError when there is no route; Refused for the wildcard."""
    probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        probe.connect((host, safety.SEARCH_PORT))
        address = probe.getsockname()[0]
    finally:
        probe.close()
    return safety.check_bind_address(address)


def make_real_net(host, opts):
    """The projector's own ports at host, bound on the local address routed to it; nothing on the command
    line changes either. AFC1's destination is the /24's directed broadcast."""
    return Net(
        host,
        {"pjlink": safety.PJLINK_PORT, "k01": safety.K01_PORT, "udp": safety.SEARCH_PORT},
        local=local_address_for(host),
        listen_port=opts.listen_port,
        broadcast_to=directed_broadcast(host),
    )


def start_fake(profile):
    """The Python fake on loopback, every port picked by the system (§7.4), started."""
    from fakepj import server

    return server.start(profile=profile, start="on")


# --- one run --------------------------------------------------------------------------------------------------


def make_entry(exchange, raw, redactor, opts):
    entry = {
        "id": exchange.id,
        "probe": exchange.probe,
        "channel": exchange.channel,
        "line": line_text(exchange.writes),
        "sent": redactor.data(raw.get("sent") or b""),
        "connect": redactor.note(raw.get("connect")),
        "t_connect_ms": raw.get("t_connect_ms"),
        "greeting": redactor.data(raw.get("greeting")),
        "t_greeting_ms": raw.get("t_greeting_ms"),
        "reply": redactor.data(raw.get("reply")),
        "t_reply_ms": raw.get("t_reply_ms"),
        "end": raw.get("end"),
        "t_end_ms": raw.get("t_end_ms"),
    }
    if raw.get("note"):
        entry["note"] = redactor.note(raw["note"])
    if exchange.channel == "pjlink":
        wait = (entry["t_greeting_ms"] or 0) - (entry["t_connect_ms"] or 0)
        no_greeting = entry["connect"] == "ok" and entry["greeting"] is None and entry["end"] == "open"
        entry["held"] = bool(no_greeting or (entry["t_greeting_ms"] is not None and wait > opts.held_s * 1000))
        if no_greeting:
            entry["note"] = "PJLink held by another client: no greeting in %g s" % opts.greeting_wait_s
        elif entry["held"]:
            entry["note"] = "PJLink held by another client: the greeting came after %d ms" % wait
        elif entry["connect"] == "ok" and entry["greeting"] is None:
            entry["note"] = "closed (%s) before a greeting" % entry["end"]
    if exchange.channel in ("udp", BROADCAST_CHANNEL):
        replies = [
            {"via": r["via"], "from": r["from"], "data": redactor.data(r["data"]), "t_ms": r["t_ms"]}
            for r in raw.get("replies", [])
        ]
        entry.update(
            replies=replies,
            reply=replies[0]["data"] if replies else None,
            t_reply_ms=replies[0]["t_ms"] if replies else None,
            listener=raw.get("listener"),
            others=raw.get("others", 0),
        )
        if exchange.channel == BROADCAST_CHANNEL:
            entry["broadcast"] = raw.get("broadcast")
            entry["others_detail"] = [
                {
                    "via": other["via"],
                    "data": redactor.data(other["data"]) if other["data"] is not None else None,
                    "length": other["length"],
                    "t_ms": other["t_ms"],
                }
                for other in raw.get("others_detail", [])
            ]
    return entry


def run(exchanges, net, guard, redactor, opts, log=None):
    """The exchanges through the guard, in order: (entries, skipped ids, why it stopped or None, notes).

    PJLink is left alone (its other exchanges skipped, the rest go on) after max_failures exchanges in a row
    without a greeting (each one could leave a socket open on the projector, 08 R2.1), and after a greeting
    that asks for a password (every line would only get PJLINK ERRA)."""
    entries, skipped, stopped, notes = [], [], None, []
    failures = 0
    pjlink_left = None
    for exchange in exchanges:
        if stopped is not None:
            skipped.append(exchange.id)
            continue
        if exchange.channel == "pjlink" and pjlink_left is not None:
            skipped.append(exchange.id)
            continue
        try:
            with guard.exchange(exchange.channel, exchange.port, exchange.writes):
                try:
                    raw = net.run(exchange, opts)
                except OSError as error:  # no route, a firewall: this probe's entry, never the whole transcript
                    raw = Net.failed(exchange, error)
        except safety.BudgetSpent as spent:
            stopped = "budget: %s" % spent
            skipped.append(exchange.id)
            continue
        entry = make_entry(exchange, raw, redactor, opts)
        entries.append(entry)
        if exchange.channel == "pjlink":
            failures = failures + 1 if entry["greeting"] is None else 0
            if failures >= opts.max_failures:
                pjlink_left = "PJLink left alone after %d exchanges in a row without a greeting" % failures
            elif (entry["greeting"] or "").startswith("PJLINK 1"):
                pjlink_left = "PJLink asks for a password: no more PJLink probes (each would get PJLINK ERRA)"
            if pjlink_left:
                notes.append(pjlink_left)
        if log:
            log(
                "%-6s %-24s %s -> %s (%s)"
                % (
                    entry["id"],
                    entry["line"] or "(watch)",
                    entry["connect"] or "udp",
                    entry["reply"] if entry["reply"] is not None else "no reply",
                    entry["end"] or "-",
                )
            )
    return entries, skipped, stopped, notes


def _stats(values):
    values = [v for v in values if isinstance(v, (int, float))]
    if not values:
        return None
    return {"min": min(values), "median": statistics.median(values), "max": max(values), "n": len(values)}


def summarise(entries, skipped, stopped, run_notes):
    pjlink = [e for e in entries if e["channel"] == "pjlink"]
    greetings = {}
    for entry in pjlink:
        if entry["greeting"] is not None:
            greetings[entry["greeting"]] = greetings.get(entry["greeting"], 0) + 1
    notes = []
    held = [{"id": e["id"], "note": e.get("note")} for e in pjlink if e.get("held")]
    if held:
        notes.append("PJLink held by another client in %d exchanges (UNIT 00; pause the other driver, H4)" % len(held))
    for entry in entries:
        if entry["channel"] == BROADCAST_CHANNEL:
            listener = entry.get("listener")
            notes.append(
                "AFC1: %d reply(ies) from the projector, %d from other devices (%s); listener on UDP %d: %s"
                % (
                    len(entry["replies"]),
                    entry.get("others", 0),
                    entry.get("broadcast"),
                    safety.SEARCH_PORT,
                    listener,
                )
            )
            if str(entry.get("broadcast")).startswith("error"):
                notes.append("AFC1 sent nothing (%s): no reply says nothing about the projector" % entry["broadcast"])
            elif listener != "ok":
                notes.append(
                    "AFC1 warning: this VM's UDP %d listener was %s, so a reply the projector sends to port %d could "
                    "not be heard (something else may hold the port, the live fake or the dev loop): no reply here "
                    "does not mean the projector ignored the broadcast"
                    % (safety.SEARCH_PORT, listener, safety.SEARCH_PORT)
                )
    notes += run_notes
    if stopped:
        notes.append("stopped: %s" % stopped)
    if skipped:
        notes.append("not run: %s" % ", ".join(skipped))
    return {
        "C1": {"greetings": greetings, "held": held},
        "C14": {
            "t_greeting_ms": _stats(e["t_greeting_ms"] for e in pjlink),
            "t_reply_ms": _stats(e["t_reply_ms"] for e in entries),
            "t_end_ms": _stats(e["t_end_ms"] for e in pjlink),
        },
        "notes": notes,
    }


def write_file(path, text):
    """text to path (made atomically in the same directory, so a half file never stays)."""
    folder = os.path.dirname(path)
    os.makedirs(folder, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".%s." % os.path.basename(path), suffix=".tmp", dir=folder)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
        os.chmod(tmp, 0o644)
        os.replace(tmp, path)
    except BaseException:
        with contextlib.suppress(OSError):
            os.unlink(tmp)
        raise


# --- seeding --------------------------------------------------------------------------------------------------


def load_transcript(path):
    """A transcript written by record; ValueError when it is not one."""
    with open(path, encoding="utf-8") as fh:
        doc = json.load(fh)
    if not isinstance(doc, dict) or doc.get("format") != FORMAT or not isinstance(doc.get("exchanges"), list):
        raise ValueError("%s is not a conformance transcript" % path)
    if not isinstance(doc.get("meta"), dict):
        raise ValueError("%s has no meta" % path)
    return doc


def _reply_value(doc, line, command):
    for entry in doc["exchanges"]:
        if entry.get("line") == safety.escape(line) and entry.get("reply"):
            text = safety.unescape(entry["reply"]).decode("latin-1")
            match = re.match(r"^[^\r\n=]{2}%s=([^\r\n]*)" % command, text)
            if match:
                return match.group(1)
    return None


def seed_values(doc):
    """[(path, value)] for the fake from a transcript's replies (§8.1 Seeding), and notes on what was not used."""
    values, notes = [], []
    inpt = _reply_value(doc, b"%1INPT ?\r", "INPT")
    source = None
    if inpt in SOURCE_BY_INPT:
        source = SOURCE_BY_INPT[inpt]
        values += [("source", source), ("foreground", "livetv")]
    elif inpt == "0":  # LiveTV in front on a source that is none of the four (the model's "other")
        values += [("source", "other"), ("foreground", "livetv")]
    elif inpt is not None and re.match(r"ERR", inpt):
        values.append(("foreground", "home"))
    elif inpt is not None:
        notes.append("INPT ? answered %r: not a state the fake has, not seeded" % inpt)
    name = _reply_value(doc, b"%1NAME ?\r", "NAME")
    if name is not None and not re.match(r"ERR[0-9A]$", name):
        values.append(("settings.name", name))
    avmt = _reply_value(doc, b"%1AVMT ?\r", "AVMT")
    if avmt is not None and re.fullmatch(r"[0-9]{2}", avmt):
        values.append(("avmt_stored", avmt))
    ires = _reply_value(doc, b"%2IRES ?\r", "IRES")
    if ires is not None and source is not None:
        values.append(("signal.%s" % source, "" if re.match(r"ERR", ires) else ires))
    return values, notes


def apply_seed(pj, values):
    """The values set on the fake through its set(); [notes] for each one it refused."""
    notes = []
    for path, value in values:
        try:
            pj.set(path, value)
        except Exception as error:  # noqa: BLE001 - one refused value is a note, not the end of the run
            notes.append("seed %s=%r refused by the fake: %s" % (path, value, error))
    return notes


# --- record ---------------------------------------------------------------------------------------------------


def record(opts, *, net_factory=None, fake_factory=None, clock=time.monotonic, sleep=time.sleep, out=None, err=None):
    """One recording (see the module's text); returns the exit code. Nothing is sent or written on a refusal."""
    out = out or sys.stdout
    err = err or sys.stderr
    real = opts.target == "real"
    try:
        out_path = safety.check_out_path(opts.out, ROOT)
        exchanges = plan(opts.only)
        check_plan(exchanges)  # the whole plan against the allow-list, before any socket exists
        if real:
            host = safety.check_real_host(opts.host)
            safety.check_real_options(opts.pace_s, opts.budget_s, opts.greeting_wait_s)
            print(describe(opts, host, exchanges), file=out)
            if opts.confirm is None:
                print("Nothing was sent. To run it, add --confirm %s." % host, file=err)
                return 1
            if opts.confirm.strip() != host and opts.confirm.strip() != opts.host:
                raise safety.Refused("--confirm %s does not repeat --host %s" % (opts.confirm, host))
        else:
            host = None
        seed_doc = load_transcript(opts.seed) if opts.seed else None
        guard = Guard(
            pace_s=opts.pace_s, budget_s=opts.budget_s, max_exchanges=len(exchanges), clock=clock, sleep=sleep
        )
    except safety.Refused as refusal:
        print("refused: %s" % refusal, file=err)
        return 1
    except (OSError, ValueError) as error:
        print("cannot read the seed: %s" % error, file=err)
        return 2

    redactor = safety.Redactor(host)
    meta = {
        "target": opts.target,
        "host": safety.PLACEHOLDER_HOST if real else "127.0.0.1",
        "profile": None if real else opts.profile,
        "run_id": secrets.token_hex(8),
        "started": datetime.datetime.now(datetime.UTC).isoformat(timespec="seconds"),
        "options": {
            "only": list(opts.only) if opts.only else None,
            "budget_s": opts.budget_s,
            "pace_ms": int(round(opts.pace_s * 1000)),
            "greeting_wait_s": opts.greeting_wait_s,
            "reply_wait_s": opts.reply_wait_s,
        },
        "seed": None,
        "notes": [],
    }
    log = lambda text: print(text, file=out)  # noqa: E731
    try:
        if real:
            try:
                net = (net_factory or make_real_net)(host, opts)
            except OSError as error:
                print("no route to %s: %s; nothing sent, nothing written" % (host, safety.errno_name(error)), file=err)
                return 1
            redactor.add_address(net.local, safety.PLACEHOLDER_VM)  # this VM's own address stays out too
            entries, skipped, stopped, run_notes = run(exchanges, net, guard, redactor, opts, log)
        else:
            try:
                fake = (fake_factory or start_fake)(opts.profile)
            except Exception as error:  # noqa: BLE001 - reported, exit 1
                print("the fake could not start: %s" % error, file=err)
                return 1
            with fake:
                if seed_doc is not None:
                    values, notes = seed_values(seed_doc)
                    notes += apply_seed(fake, values)
                    meta["seed"] = {
                        "run_id": seed_doc["meta"].get("run_id"),
                        "values": {path: value for path, value in values},
                    }
                    meta["notes"] += notes
                ports = fake.ports
                net = Net(
                    "127.0.0.1",
                    {"pjlink": ports["pjlink"], "k01": ports["k01"], "udp": ports["udp"]},
                    local="127.0.0.1",
                    listen_port=opts.listen_port,
                )
                entries, skipped, stopped, run_notes = run(exchanges, net, guard, redactor, opts, log)
    except safety.Refused as refusal:
        print("refused: %s (stopped; nothing written)" % refusal, file=err)
        return 1
    except KeyboardInterrupt:
        print("interrupted; nothing written", file=err)
        return 130

    meta["mac_case"] = redactor.mac_case
    meta["stopped"] = stopped
    meta["skipped"] = skipped
    summary = summarise(entries, skipped, stopped, run_notes)
    doc = {"format": FORMAT, "version": VERSION, "meta": meta, "exchanges": entries, "summary": summary}
    text = json.dumps(doc, indent=2) + "\n"
    try:
        redactor.assert_clean(text)
    except safety.Refused as refusal:
        print("refused: %s" % refusal, file=err)
        return 1
    write_file(out_path, text)
    for note in summary["notes"] + meta["notes"]:
        print("note: %s" % note, file=out)
    print("wrote %s: %d exchanges, %d not run" % (opts.out, len(entries), len(skipped)), file=out)
    return 0


# --- diff -----------------------------------------------------------------------------------------------------


def linked(a, b):
    """True when one transcript was seeded from the other: value probes then compare exactly."""
    for x, y in ((a, b), (b, a)):
        seed = x["meta"].get("seed") or {}
        if seed.get("run_id") and seed.get("run_id") == y["meta"].get("run_id"):
            return True
    return False


def shape(text):
    """A reply with the values of INPT, NAME, AVMT and IRES replaced by their form (§8.1: `%1INPT=3x`)."""
    if text is None:
        return None
    raw = safety.unescape(text).decode("latin-1")

    def one(match):
        value = match.group(3)
        if not value or re.fullmatch(r"ERR[0-9A]", value):
            return match.group(0)
        for pattern, token in VALUE_SHAPES[match.group(2).upper()]:
            if re.fullmatch(pattern, value):
                return match.group(1) + token
        return match.group(0)

    return safety.escape(VALUE_RE.sub(one, raw).encode("latin-1"))


def _view(entry, field, exact, case_blind, drop_listener):
    value = entry.get(field)
    if field == "end" and entry.get("probe") in END_CLASS_PROBES and value in ("fin", "rst"):
        return "closed"
    if field in ("greeting", "reply") and not exact:
        value = shape(value)
    if field == "replies":
        rows = [(r.get("via"), r.get("from"), r.get("data")) for r in value or []]
        if drop_listener:
            rows = [r for r in rows if r[0] == "source"]
        if case_blind:
            rows = [(v, f, d.lower() if isinstance(d, str) else d) for v, f, d in rows]
        return rows
    if case_blind and entry.get("channel") in ("udp", BROADCAST_CHANNEL) and isinstance(value, str):
        return value.lower()
    return value


def bears_on(probe, field, line=None):
    """(rules, switches and profile keys) a difference in this probe's field bears on; line (escaped) narrows
    C3, C4, C5 and C7 to the keys of its own command."""
    owner = "C1" if field == "greeting" and probe in PJLINK_PROBES else probe
    rules, keys = BEARS_ON.get(owner, ((), ()))
    command = re.match(r"^..([A-Za-z0-9]{4})", line or "")
    if owner == probe and command and (probe, command.group(1)) in BEARS_ON_LINE:
        keys = BEARS_ON_LINE[(probe, command.group(1))]
    extra_rules, extra_keys = FIELD_BEARS_ON.get(field, ((), ()))
    return list(dict.fromkeys(rules + extra_rules)), list(dict.fromkeys(keys + extra_keys))


TIMING_FIELDS = ("t_connect_ms", "t_greeting_ms", "t_reply_ms", "t_end_ms")


def compare(a, b):
    """The differences between two transcripts (see the module's text); timings never count."""
    exact = linked(a, b)
    case_blind = "none" in (a["meta"].get("mac_case"), b["meta"].get("mac_case"))
    ea = {e.get("id"): e for e in a["exchanges"]}
    eb = {e.get("id"): e for e in b["exchanges"]}
    notes = []
    if case_blind:
        notes.append("a MAC with no letter: its case says nothing (udp.mac_case), compared ignoring case")
    differences, timings = [], []
    for xid, x in ea.items():
        y = eb.get(xid)
        if y is None:
            continue
        probe = x.get("probe")
        if x.get("line") != y.get("line") or x.get("channel") != y.get("channel"):
            rules, keys = bears_on(probe, "line", x.get("line"))
            differences.append(
                {
                    "id": xid,
                    "probe": probe,
                    "line": x.get("line"),
                    "field": "line",
                    "a": x.get("line"),
                    "b": y.get("line"),
                    "rules": rules,
                    "bears_on": keys,
                }
            )
            continue
        drop_listener = False
        if x.get("channel") in ("udp", BROADCAST_CHANNEL) and (x.get("listener") != "ok" or y.get("listener") != "ok"):
            drop_listener = True
            notes.append(
                "%s: this VM's UDP %d listener was %s / %s: only the replies to the sender compared"
                % (xid, safety.SEARCH_PORT, x.get("listener"), y.get("listener"))
            )
        for field in FIELDS.get(x.get("channel"), ()):
            va = _view(x, field, exact, case_blind, drop_listener)
            vb = _view(y, field, exact, case_blind, drop_listener)
            if va != vb:
                rules, keys = bears_on(probe, field, x.get("line"))
                differences.append(
                    {
                        "id": xid,
                        "probe": probe,
                        "line": x.get("line"),
                        "field": field,
                        "a": x.get(field),
                        "b": y.get(field),
                        "rules": rules,
                        "bears_on": keys,
                    }
                )
        ends = {x.get("end"), y.get("end")}
        if x.get("probe") in END_CLASS_PROBES and len(ends) == 2 and ends <= {"fin", "rst"}:
            notes.append("%s ended %s / %s (FIN or RST, PJ5: not a difference)" % (xid, x.get("end"), y.get("end")))
        timings.append(
            {"id": xid, "a": {k: x.get(k) for k in TIMING_FIELDS}, "b": {k: y.get(k) for k in TIMING_FIELDS}}
        )
    return {
        "values": "exact" if exact else "shape",
        "differences": differences,
        "only_a": [i for i in ea if i not in eb],
        "only_b": [i for i in eb if i not in ea],
        "timings": timings,
        "notes": notes,
    }


def _code(text):
    if text is None:
        return "(none)"
    text = str(text).replace("|", "\\|")
    fence = "``" if "`" in text else "`"
    pad = " " if text.startswith("`") or text.endswith("`") else ""
    return "%s%s%s%s%s" % (fence, pad, text, pad, fence)


def report(a_name, a, b_name, b, result):
    """The comparison as Markdown."""

    def who(doc):
        meta = doc["meta"]
        what = "real" if meta.get("target") == "real" else "fake, profile %s" % meta.get("profile")
        seeded = ", seeded from run %s" % meta["seed"]["run_id"] if meta.get("seed") else ""
        return "%s (%s, run %s%s)" % (what, meta.get("host"), meta.get("run_id"), seeded)

    lines = [
        "# Conformance: %s against %s" % (os.path.basename(a_name), os.path.basename(b_name)),
        "",
        "- a: `%s`: %s" % (os.path.basename(a_name), who(a)),
        "- b: `%s`: %s" % (os.path.basename(b_name), who(b)),
        "- values: %s" % ("exact (one file was seeded from the other)" if result["values"] == "exact" else "by shape"),
        "- results never change a default by themselves (docs/fake-projector-design.md §8.5)",
        "",
        "## Differences (%d)" % len(result["differences"]),
        "",
    ]
    if result["differences"]:
        lines += [
            "| Exchange | Line | Field | a | b | Rules | Bears on |",
            "| --- | --- | --- | --- | --- | --- | --- |",
        ]
        for d in result["differences"]:
            lines.append(
                "| %s | %s | %s | %s | %s | %s | %s |"
                % (
                    d["id"],
                    _code(d["line"]),
                    d["field"],
                    _code(d["a"] if not isinstance(d["a"], list) else json.dumps(d["a"])),
                    _code(d["b"] if not isinstance(d["b"], list) else json.dumps(d["b"])),
                    ", ".join(d["rules"]),
                    ", ".join("`%s`" % k for k in d["bears_on"]),
                )
            )
    else:
        lines.append("None.")
    if result["only_a"] or result["only_b"]:
        lines += ["", "## Run on one side only", ""]
        lines.append("- only in a: %s" % (", ".join(result["only_a"]) or "none"))
        lines.append("- only in b: %s" % (", ".join(result["only_b"]) or "none"))
    lines += ["", "## Timings (C14, ms from the start of each exchange; never a difference)", ""]
    lines += ["| Exchange | greeting a | greeting b | reply a | reply b | end a | end b |"]
    lines += ["| --- | --- | --- | --- | --- | --- | --- |"]
    for t in result["timings"]:
        cells = []
        for key in ("t_greeting_ms", "t_reply_ms", "t_end_ms"):
            cells += [t["a"].get(key), t["b"].get(key)]
        lines.append("| %s | %s |" % (t["id"], " | ".join("" if c is None else str(c) for c in cells)))
    notes = result["notes"] + a.get("summary", {}).get("notes", []) + b.get("summary", {}).get("notes", [])
    if notes:
        lines += ["", "## Notes", ""] + ["- %s" % n for n in notes]
    return "\n".join(lines) + "\n"


def _shown(value):
    return "(none)" if value is None else json.dumps(value) if isinstance(value, list) else value


def diff_files(a_path, b_path, report_path=None, *, out=None, err=None):
    out = out or sys.stdout
    err = err or sys.stderr
    try:
        target = safety.check_out_path(report_path, ROOT) if report_path else None
    except safety.Refused as refusal:
        print("refused: %s" % refusal, file=err)
        return 1
    try:
        a, b = load_transcript(a_path), load_transcript(b_path)
    except (OSError, ValueError) as error:
        print("cannot read: %s" % error, file=err)
        return 2
    result = compare(a, b)
    for d in result["differences"]:
        print(
            "%s %s %s: a %s, b %s (bears on %s)"
            % (d["id"], d["line"], d["field"], _shown(d["a"]), _shown(d["b"]), ", ".join(d["bears_on"]) or "-"),
            file=out,
        )
    for note in result["notes"]:
        print("note: %s" % note, file=out)
    print(
        "%d difference(s); values compared %s; %d exchange(s) on one side only"
        % (len(result["differences"]), result["values"], len(result["only_a"]) + len(result["only_b"])),
        file=out,
    )
    if target:
        write_file(target, report(a_path, a, b_path, b, result))
        print("wrote %s" % report_path, file=out)
    return 1 if result["differences"] else 0


# --- command line ---------------------------------------------------------------------------------------------


def build_parser():
    parser = argparse.ArgumentParser(
        prog=PROG, description="Read-only conformance probes against the fake and the real projector (§8)."
    )
    commands = parser.add_subparsers(dest="command", required=True)
    rec = commands.add_parser("record", help="run the probes and write a transcript")
    rec.add_argument("--target", choices=("real", "fake"), required=True)
    rec.add_argument("--host", help="real: the projector's IPv4 address (never loopback)")
    rec.add_argument("--confirm", metavar="ADDRESS", help="real: the same address again, to run after reading the plan")
    rec.add_argument("--out", required=True, help="the transcript to write (inside the repository: under build/)")
    rec.add_argument("--only", help="probes to run, as C2,C3 (C1 to C14, AFC1)")
    rec.add_argument("--budget", type=float, default=120.0, help="seconds after which no probe starts (120)")
    rec.add_argument("--pace-ms", type=float, help="ms between two exchanges (real: 250, at least 250; fake: 0)")
    rec.add_argument("--greeting-wait", type=float, help="seconds to wait for a greeting (real: 35; fake: 5)")
    rec.add_argument("--profile", help="fake: the profile (ltv3500pro)")
    rec.add_argument("--seed", help="fake: a real transcript whose state the fake takes first")
    dif = commands.add_parser("diff", help="compare two transcripts")
    dif.add_argument("a")
    dif.add_argument("b")
    dif.add_argument("--report", help="also write the comparison as Markdown here (inside the repository: build/)")
    return parser


def options_from_args(args):
    """Options from parsed arguments; ValueError for a combination that makes no sense."""
    real = args.target == "real"
    if real and (args.profile or args.seed):
        raise ValueError("--profile and --seed are for --target fake")
    if not real and (args.host or args.confirm):
        raise ValueError("--host and --confirm are for --target real (the fake runs on loopback)")
    if real and not args.host:
        raise ValueError("--target real needs --host ADDRESS")
    return Options(
        target=args.target,
        out=args.out,
        host=args.host,
        confirm=args.confirm,
        only=parse_only(args.only),
        budget_s=args.budget,
        pace_s=None if args.pace_ms is None else args.pace_ms / 1000.0,
        greeting_wait_s=args.greeting_wait,
        profile=args.profile,
        seed=args.seed,
    )


def main(argv=None):
    parser = build_parser()
    try:
        args = parser.parse_args(argv)
    except SystemExit as exit_:
        return exit_.code if isinstance(exit_.code, int) else 2
    if args.command == "diff":
        return diff_files(args.a, args.b, args.report)
    try:
        opts = options_from_args(args)
    except ValueError as error:
        print("%s record: %s" % (PROG, error), file=sys.stderr)
        return 2
    return record(opts)


if __name__ == "__main__":
    sys.exit(main())
