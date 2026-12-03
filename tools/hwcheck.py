#!/usr/bin/env python3
"""The VM's side of the hardware session of 2026-12-03: one reviewed step of docs/v1-design.md §11.5 at a time.

  hwcheck.py list
  hwcheck.py show STEP
  hwcheck.py run STEP --host ADDRESS --out DIR [--mac MAC] [--room-is-free] [--off PATH] [--wol-broadcast ADDRESS]
  hwcheck.py run STEP --fake --host 127.0.0.1 --out DIR [...] [--time-scale X] [--pjlink-port N] [--k01-port N]
                 [--udp-port N] [--wol-port N] [--listen-port N]

Each step is a fixed script (the run function's docstring, printed by `show`) of lines to send, waits and
observations: greeting times, replies, which ports answer every few seconds, how long until the ports answer after
a wake. Before it sends anything, `run` prints what the projector will visibly do, for how long and how the state
is restored, then writes a transcript as it goes. Part A of §11.5 is Composer's (the Windows session); its VM side
(K1, K2, K14, K16: listeners that log what the probe drivers send) is the live fake,
`tools/fakepj.py serve --live --bind 192.0.2.7 --wol-port 8096`, which logs every connection, line, end and packet.
Part B only reads the projector; part C switches it, only with --room-is-free.

The safety rules, each with its test in tools/tests/test_hwcheck.py (CLAUDE.md, "The projector serves the house
while you test", is their specification):

1. A closed allow-list per step. PJLINK, K01 and DATAGRAMS are the only bytes this tool can send, each a named
   entry; a step names the entries it may use, and anything else is refused (Refused) before a socket for it
   opens. No option of the command line takes a line, a frame or a payload.
2. TCP 4352: connect only with the line ready, read the greeting, write the one line at once, read the reply, close
   at once; one connection at a time (Session._pj_open), at least MIN_GAP_S between two, never a second line, never
   a connection that sits idle after its greeting.
3. Parts A and B send nothing that changes the projector, checked twice and independently: every entry a read-only
   step names must be of kind "read" in its table, and its exact bytes must also be in READ_ONLY_PJLINK,
   READ_ONLY_K01 or READ_ONLY_DATAGRAMS (a separate literal list) and pass the parser of pjlink_acts().
4. Part C runs only with --room-is-free. A step reads the projector first (the input in front must be 31 to 34, or
   it refuses), records what it will have to restore before each change (RestorePlan), and restores it in a
   `finally`, also after SIGINT, SIGTERM or SIGHUP and when a reply is missing: the back key it owes, the projector
   on again (a wake, then the owner's remote), the laser on, the input it found, each confirmed by a read. A key or
   a toggle (the 4660 standby, %1POWR 0) is written at most once; a toggle needs an answer from PJLink less than
   FRESH_S before it, and a second one only after the projector was seen silent and answering again (C13's two
   cycles).
5. Wake-on-LAN only in the steps that say so (Step.wol), only for the MAC of --mac, which in a real run must also
   be the controller-free proof of identity: the VM's neighbour entry for the address after a read.
6. Never a line of decision V23's never-send list (docs/v1-design.md §2), in any step: pjlink_never_send() and
   k01_never_send() are checked when the tables load, for every step's list, and before every write. So §11.5's
   C6 (4660 key 202) and C14's H22 (the SDR picture-mode frame) are listed but not run, and H20 (connections
   closed without a line) is not part of B3 (rule 2).
7. --fake takes a loopback host only and a real run a non-loopback one only (an IPv4 literal on a private network,
   not this VM's own address), so a test can never reach the house and a real run can never silently hit a fake.
   Ports and --time-scale can be changed only with --fake.
8. Transcripts go only under the directory --out names (inside this repository: only under local/ or build/,
   both ignored by git), mode 0600, two copies: the raw one and one with the address and every MAC replaced by the
   placeholders 10.0.2.160 and 00:00:5e:00:53:0n (the MAC's letter case kept), for a public issue. What this tool
   prints is the redacted text.

Exit status: 0 the step ran and the state was restored; 1 refused (nothing was sent) or the step stopped before a
change; 2 usage; 3 interrupted and restored; 4 the restore is incomplete (the owner is told what to do).
Standard library only; safe under python3 -I. Durations are written in seconds of the projector's time: a fake run
divides them by --time-scale.
"""

import argparse
import collections
import contextlib
import dataclasses
import datetime
import errno
import ipaddress
import json
import os
import random
import re
import select
import signal
import socket
import struct
import sys
import threading
import time
import types

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)

# --- the projector's ports and the timings (seconds; docs/v1-design.md §5, §6.4) --------------------------------

PJLINK_PORT = 4352
K01_PORT = 4660
UDP_PORT = 4352
WOL_PORTS = (9, 7)  # §5.5 WOL_PORTS
WOL_BROADCAST = "255.255.255.255"
LISTEN_PORT = 4352  # 08 R2.4: the search reply goes to port 4352 of the sender

CONNECT_S = 3.0  # CONNECT_MS
PROBE_CONNECT_S = 1.5  # PROBE_CONNECT_MS
GREETING_S = 3.0  # GREETING_MS: the stock device disarmed
GREETING_HELD_S = 35.0  # B1, B2, C-end: the stock device holds the one thread up to 30 s (00)
REPLY_S = 5.0  # REPLY_MS and KEY_REPLY_MS
K01_REPLY_S = 3.0  # K01_REPLY_MS
K01_NOTHING_S = 2.0  # how long a frame that should match nothing is watched
REPLY_TAIL_S = 0.05  # after a reply's CR: RCNC's second CR, or the projector's FIN
MIN_GAP_S = 0.25  # between two TCP 4352 exchanges
FRESH_S = 3.0  # FRESH_READ_MS: an answer this recent before a toggle
INPUT_SETTLE_S = 2.0  # INPUT_SETTLE_MS
INPUT_TRIES = 3  # INPUT_TRIES
INPUT_WINDOW_S = 30.0  # INPUT_WINDOW_MS
BOOT_SETTLE_S = 5.0  # BOOT_SETTLE_MS
WOL_BURST = 3  # WOL_BURST
WOL_BURST_GAP_S = 0.5  # WOL_BURST_GAP_MS
WOL_REPEAT_S = 2.0  # WOL_REPEAT_MS
WAKE_WINDOW_S = 180.0  # WAKE_WINDOW_MS
POLL_TRANSITION_S = 2.0  # POLL_TRANSITION_MS
CONFIRM_SILENCE_S = 5.0  # CONFIRM_SILENCE_MS
OFF_MIN_HOLD_S = 5.0  # OFF_MIN_HOLD_MS
OFF_WINDOW_S = 60.0  # OFF_WINDOW_MS
MATRIX_S = 180.0  # H7: three minutes
MATRIX_EVERY_S = 5.0  # H7: every 5 s
PRESS_WAIT_S = 120.0  # how long a step waits for the owner's remote to switch the projector off
OWNER_WAIT_S = 180.0  # how long the restore waits for the owner's remote to switch it on
ALL_ANSWER_S = 90.0  # after a wake: how long to keep timing the ports that have not answered yet
LEAD_S = 3.0  # between the announcement and the first packet
PING_S = 1.0
ABSOLUTE_CAP = 16  # writes of one absolute line in one step: a runaway loop stops here
MAX_SCALE = 1000.0

PLACEHOLDER_HOST = "10.0.2.160"
PLACEHOLDER_MAC = "00:00:5e:00:53:%02x"  # the n-th distinct MAC of a run ends in n; --mac is the first
PLACEHOLDER_VM = "192.0.2.7"

INPUT_CODES = ("31", "32", "33", "34")
K01_INPUT = {"31": "input_hdmi1", "32": "input_hdmi2", "33": "input_hdmi3", "34": "input_av"}  # §5.3, H23 default

# --- what this tool can send: closed tables of named entries ----------------------------------------------------

KINDS = ("read", "absolute", "key", "toggle")


def _pj(line, kind, note):
    return types.SimpleNamespace(line=line, kind=kind, note=note)


# Every TCP 4352 line, by name. A connection carries exactly one of these.
PJLINK = types.MappingProxyType(
    {
        "powr_q": _pj(b"%1POWR ?\r", "read", "always %1POWR=1 while PJLink runs: liveness only (08 R2.2)"),
        "inpt_q": _pj(b"%1INPT ?\r", "read", "the input in front: 31-34, 0, or ERR3 for an Android screen"),
        "avmt_q": _pj(b"%1AVMT ?\r", "read", "the stored AV-mute code, not the laser (08 R2.3)"),
        "ires_q": _pj(b"%2IRES ?\r", "read", "the input resolution (H19)"),
        "inpt_31": _pj(b"%1INPT 31\r", "absolute", "input 31 (HDMI 1)"),
        "inpt_32": _pj(b"%1INPT 32\r", "absolute", "input 32 (HDMI 2)"),
        "inpt_33": _pj(b"%1INPT 33\r", "absolute", "input 33 (HDMI 3)"),
        "inpt_34": _pj(b"%1INPT 34\r", "absolute", "input 34 (AV)"),
        "inpt2_31": _pj(b"%2INPT 31\r", "absolute", "input 31, class 2 (G3)"),
        "inpt2_32": _pj(b"%2INPT 32\r", "absolute", "input 32, class 2 (G3)"),
        "inpt2_33": _pj(b"%2INPT 33\r", "absolute", "input 33, class 2 (G3)"),
        "inpt2_34": _pj(b"%2INPT 34\r", "absolute", "input 34, class 2 (G3)"),
        "avmt_off": _pj(b"%1AVMT 11\r", "absolute", "laser off (blank)"),
        "avmt_on": _pj(b"%1AVMT 10\r", "absolute", "laser on"),
        "rcnc_settings": _pj(b"%2RCNC 7\r", "key", "the settings key"),
        "rcnc_back": _pj(b"%1RCNC 5\r", "key", "the back key, class digit 1 (G1)"),
        "rcnc_err2": _pj(b"%2RCNC 9\r", "key", "a key code the firmware refuses with ERR2 (G1)"),
        "rcnc_home": _pj(b"%2RCNC 8\r", "key", "the home key"),
        "powr_off_full": _pj(b"%1POWR 0\r", "toggle", "full shutdown: reply first, then Android shuts down (V9)"),
    }
)


def _k01(writes, kind, expect, note, gap_s=0.0):
    return types.SimpleNamespace(writes=tuple(writes), kind=kind, expect=expect, note=note, gap_s=gap_s)


# Every TCP 4660 write sequence, by name: the writes go out one per send() with TCP_NODELAY, gap_s apart.
K01 = types.MappingProxyType(
    {
        "power_off": _k01([b"k01s`000\r"], "toggle", "ack", "Power_Off: ACK, then Android's power key (standby)"),
        "input_hdmi1": _k01([b"k01sB014\r"], "absolute", "ack", "input HDMI 1"),
        "input_hdmi2": _k01([b"k01sB024\r"], "absolute", "ack", "input HDMI 2"),
        "input_hdmi3": _k01([b"k01sB034\r"], "absolute", "ack", "input HDMI 3"),
        "input_av": _k01([b"k01sB001\r"], "absolute", "ack", "input AV"),
        "key_settings": _k01([b"k01sU008\r"], "key", "ack", "the settings key"),
        "key_back": _k01([b"k01sU007\r"], "key", "ack", "the back key"),
        "settings_back_one_write": _k01(
            [b"k01sU008\rk01sU007\r"], "key", "nothing", "two key frames in one write: matches nothing (G6)"
        ),
        "settings_split": _k01(
            [b"k01sU", b"008\r"], "key", "nothing", "one key frame split over two writes: nothing (G6)", gap_s=0.2
        ),
        "unmatched": _k01([b"ZZZZZZZZ\r"], "read", "nothing", "starts no frame: no reply, the connection stays (C13)"),
    }
)

# Every UDP datagram that is not a magic packet.
DATAGRAMS = types.MappingProxyType(
    {"srch": _pj(b"%2SRCH\r", "read", "the PJLink search: answered %2ACKN=<MAC> to port 4352 (08 R2.4)")}
)

# The read-only sets, written out separately from the tables (rule 3's second check).
READ_ONLY_PJLINK = frozenset({b"%1POWR ?\r", b"%1INPT ?\r", b"%1AVMT ?\r", b"%2IRES ?\r"})
READ_ONLY_K01 = frozenset({b"ZZZZZZZZ\r"})
READ_ONLY_DATAGRAMS = frozenset({b"%2SRCH\r"})

# --- decision V23: the never-send list (docs/v1-design.md §2) ---------------------------------------------------

# 4660 frame prefixes V23 names: key 202 (A), the volume and mute stubs (P, Q), the rows without a handler (M, H, C
# to G), the Android input (B00A) and inputs the model lacks (every B but 014, 024, 034, 001), the input and mute
# keys (U005, U009), the digit keys (T), the information screen ([), the laser "power light" (_), the SDR, HDR and
# sound modes (backslash, ], ^). The lock, restore-defaults, language, clock and setup-wizard rows are not named
# here: their frames are not published (08 R1.2), and no frame outside the K01 table can be sent at all.
K01_NEVER_PREFIXES = (
    b"k01sA",
    b"k01sP",
    b"k01sQ",
    b"k01sM",
    b"k01sH",
    b"k01sC",
    b"k01sD",
    b"k01sE",
    b"k01sF",
    b"k01sG",
    b"k01sT",
    b"k01s[",
    b"k01s_",
    b"k01s\\",
    b"k01s]",
    b"k01s^",
)
K01_INPUT_FRAMES = frozenset({b"k01sB014\r", b"k01sB024\r", b"k01sB034\r", b"k01sB001\r"})
K01_KEYS = frozenset(b"k01sU00%d\r" % n for n in (0, 1, 2, 3, 4, 6, 7, 8))
K01_KNOWN = K01_INPUT_FRAMES | K01_KEYS | {b"k01s`000\r"}
PJLINK_POWR_ALLOWED = frozenset({b"%1POWR ?\r", b"%1POWR 0\r"})
PJLINK_ACTING = frozenset({b"POWR", b"INPT", b"AVMT", b"SVOL", b"MVOL", b"RCNC", b"FREZ", b"ERST", b"FILT", b"LAMP"})


def pjlink_never_send(line):
    """The reason V23 forbids this TCP 4352 line, or None. A line is one CR-terminated line that starts with its
    only %; POWR only as %1POWR ? or %1POWR 0 (the firmware reads a POWR line's last character: %1POWR 10 is an
    off); no SVOL (SVOL ? turns the volume down); an INPT pair only 31 to 34."""
    if not isinstance(line, bytes) or not line.endswith(b"\r") or line.count(b"\r") != 1 or b"\n" in line:
        return "not one line ending in CR"
    if not line.startswith(b"%") or line.count(b"%") != 1:
        return "a PJLink line starts with its only %: with a password set, a line without % kills the server (08 R2.1)"
    body = line[:-1]
    if len(body) < 8:
        return "shorter than %cCMD p"
    cmd = body[2:6].upper()
    param = body[7:]
    if cmd == b"POWR" and line not in PJLINK_POWR_ALLOWED:
        return "V23: a POWR line other than %1POWR ? and %1POWR 0"
    if cmd in (b"SVOL", b"MVOL"):
        return "V23: SVOL never replies, and anything but 1 turns the volume down"
    if cmd == b"INPT" and param != b"?" and param not in [c.encode() for c in INPUT_CODES]:
        return "V23: an INPT pair outside 31 to 34 (the firmware answers OK and switches to HDMI 1)"
    if cmd == b"INPT" and len(body) != 9 and param != b"?":
        return "V23: an INPT line is exactly 9 characters"
    if cmd == b"AVMT" and param not in (b"?", b"10", b"11"):
        return "an AVMT code other than 10 and 11 (audio mute shares the stored value with the blank)"
    if cmd == b"RCNC" and param not in [b"%d" % n for n in range(10)]:
        return "an RCNC code other than one digit"
    if body[2:6] != cmd and cmd in PJLINK_ACTING:
        return "a state-changing command in lower case"
    return None


def k01_never_send(writes):
    """The reason V23 forbids this sequence of TCP 4660 writes, or None. Each write, and all of them joined (TCP may
    deliver them as one chunk), is checked: never a V23 prefix, and a frame-shaped write is one of the known
    frames."""
    if not writes or not all(isinstance(w, bytes) and w for w in writes):
        return "an empty write"
    for chunk in list(writes) + ([b"".join(writes)] if len(writes) > 1 else []):
        if len(chunk) > 100:
            return "longer than one 100-byte read"
        for prefix in K01_NEVER_PREFIXES:
            if chunk.startswith(prefix):
                return "V23: a 4660 frame of the never-send list (%s...)" % prefix.decode("latin-1")
        if chunk.startswith(b"k01sB") and chunk[:9] not in K01_INPUT_FRAMES and len(chunk) >= 9:
            return "V23: a 4660 input other than HDMI 1 to 3 and AV"
        if chunk.startswith(b"k01sU") and len(chunk) >= 9 and chunk[:9] not in K01_KEYS:
            return "V23: a 4660 key other than the eight navigation keys"
        if chunk.startswith(b"k01s"):
            frames = [chunk[i : i + 9] for i in range(0, len(chunk), 9)]
            whole = all(f in K01_KNOWN for f in frames) and len(chunk) % 9 == 0
            if not whole and chunk != b"k01sU":
                return "a 4660 frame outside the known rows"
        if chunk.upper().startswith(b"K01S") and not chunk.startswith(b"k01s"):
            return "a 4660 frame in another letter case"
    return None


def datagram_never_send(payload):
    if payload not in READ_ONLY_DATAGRAMS:
        return "a UDP payload other than the PJLink search"
    return None


def pjlink_acts(line):
    """True when this line could change the projector (the parser of rule 3, independent of the tables): a command
    with a set form whose parameter is not ?, or any line this parser cannot read."""
    if not line.startswith(b"%") or not line.endswith(b"\r") or len(line) < 9:
        return True
    cmd = line[2:6].upper()
    param = line[7:-1]
    return cmd in PJLINK_ACTING and param != b"?"


def k01_acts(writes):
    """True when a 4660 write could change the projector: anything that starts like a frame."""
    return any(w.upper().startswith(b"K01") or w.upper().startswith(b"K0") for w in writes) or any(
        b"k01s" in w for w in writes
    )


def verify_tables(pjlink=PJLINK, k01=K01, datagrams=DATAGRAMS):
    """Every entry of the tables passes V23 and has a known kind; read entries are in the read-only sets. Raises
    Refused. Run at import."""
    for name, entry in pjlink.items():
        reason = pjlink_never_send(entry.line)
        if reason:
            raise Refused("PJLINK[%s]: %s" % (name, reason))
        if entry.kind not in KINDS:
            raise Refused("PJLINK[%s]: kind %r" % (name, entry.kind))
        if entry.kind == "read" and (entry.line not in READ_ONLY_PJLINK or pjlink_acts(entry.line)):
            raise Refused("PJLINK[%s]: a read that is not in the read-only set" % name)
    for name, entry in k01.items():
        reason = k01_never_send(entry.writes)
        if reason:
            raise Refused("K01[%s]: %s" % (name, reason))
        if entry.kind not in KINDS or entry.expect not in ("ack", "nothing"):
            raise Refused("K01[%s]: kind %r, expect %r" % (name, entry.kind, entry.expect))
        if entry.kind == "read" and (not set(entry.writes) <= READ_ONLY_K01 or k01_acts(entry.writes)):
            raise Refused("K01[%s]: a read that is not in the read-only set" % name)
    for name, entry in datagrams.items():
        reason = datagram_never_send(entry.line)
        if reason:
            raise Refused("DATAGRAMS[%s]: %s" % (name, reason))
    return True


class Refused(Exception):
    """Something this tool will not send or do; raised before a socket for it opens."""


class StepStopped(Exception):
    """The step cannot go on (the projector does not answer as needed); the restore still runs."""


class Interrupted(Exception):
    """SIGINT, SIGTERM or SIGHUP (or a test's interrupt event) during the step: the restore runs."""


# --- the steps of §11.5 -----------------------------------------------------------------------------------------


@dataclasses.dataclass(frozen=True)
class Step:
    id: str
    part: str  # "A", "B" or "C"
    title: str
    checks: str
    visible: str
    duration: str
    restore: str
    lines: tuple = ()  # PJLINK names
    frames: tuple = ()  # K01 names
    datagrams: tuple = ()  # DATAGRAMS names
    wol: bool = False
    k01_probe: bool = False
    listen: bool = False
    changes: bool = False  # sends lines that change the projector
    room: bool = False  # needs the room free (changes, or the owner changes the room)
    off: tuple = ()  # the closed choices of --off
    before: str = ""  # what must be done before the step (the owner, WS)
    after: str = ""  # what the owner does after it
    run: object = None  # the script; None: listed, not run
    why_not: str = ""  # why the tool does not run it

    @property
    def runnable(self):
        return self.run is not None


INPUT_SETS = tuple("inpt_%s" % c for c in INPUT_CODES)
INPUT_SETS_2 = tuple("inpt2_%s" % c for c in INPUT_CODES)
K01_INPUTS = tuple(K01_INPUT[c] for c in INPUT_CODES)

# --- the network: every socket of this tool is made here ---------------------------------------------------------


class Net:
    """Opens sockets. Tests replace it to count connections or to fail when touched."""

    def tcp(self, host, port, timeout, nodelay=False):
        """A connected TCP socket, or (None, outcome): refused, silent (timed out), unreachable, error: ..."""
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        if nodelay:
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        if ipaddress.ip_address(host).is_loopback:
            sock.bind(("127.0.0.1", 0))
        sock.settimeout(max(timeout, 0.001))
        try:
            sock.connect((host, port))
        except ConnectionRefusedError:
            sock.close()
            return None, "refused"
        except TimeoutError:
            sock.close()
            return None, "silent"
        except OSError as error:
            sock.close()
            if error.errno in (errno.EHOSTUNREACH, errno.ENETUNREACH, errno.EHOSTDOWN):
                return None, "unreachable"
            return None, "error: %s" % (error.strerror or error)
        except BaseException:
            sock.close()
            raise
        sock.settimeout(None)
        return sock, "ok"

    def udp(self, bind=("", 0), broadcast=False):
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        if broadcast:
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        sock.bind(bind)
        return sock

    def icmp(self):
        """An unprivileged ICMP echo socket (Linux, net.ipv4.ping_group_range), or None."""
        try:
            return socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_ICMP)
        except OSError:
            return None

    def neighbour_mac(self, host, path="/proc/net/arp"):
        """The VM's neighbour (ARP) entry for host, lower case, or None. Reads a local file: sends nothing."""
        try:
            with open(path, encoding="ascii", errors="replace") as handle:
                return parse_arp(handle.read(), host)
        except OSError:
            return None


def parse_arp(text, host):
    for row in text.splitlines()[1:]:
        fields = row.split()
        if len(fields) >= 4 and fields[0] == host and fields[3] != "00:00:00:00:00:00":
            return fields[3].lower()
    return None


def _checksum(data):
    if len(data) % 2:
        data += b"\0"
    total = sum(struct.unpack("!%dH" % (len(data) // 2), data))
    total = (total >> 16) + (total & 0xFFFF)
    total += total >> 16
    return ~total & 0xFFFF


def icmp_echo(net, host, timeout, seq=1):
    """One ICMP echo: the round trip in ms, "no reply" or "unavailable"."""
    sock = net.icmp()
    if sock is None:
        return "unavailable"
    try:
        body = b"hwcheck-echo-%04d" % (seq % 10000)
        header = struct.pack("!BBHHH", 8, 0, 0, 0, seq & 0xFFFF)
        packet = struct.pack("!BBHHH", 8, 0, _checksum(header + body), 0, seq & 0xFFFF) + body
        t0 = time.monotonic()
        sock.sendto(packet, (host, 0))
        deadline = t0 + timeout
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                return "no reply"
            readable, _, _ = select.select([sock], [], [], left)
            if not readable:
                return "no reply"
            data, _ = sock.recvfrom(2048)
            if len(data) >= 8 and data[0] == 0 and struct.unpack("!H", data[6:8])[0] == seq & 0xFFFF:
                return round((time.monotonic() - t0) * 1000, 1)
    except OSError as error:
        return "error: %s" % (error.strerror or error)
    finally:
        sock.close()


# --- targets -----------------------------------------------------------------------------------------------------


@dataclasses.dataclass
class Target:
    host: str
    fake: bool
    mac: str = None  # colon form, as given
    scale: float = 1.0
    pjlink_port: int = PJLINK_PORT
    k01_port: int = K01_PORT
    udp_port: int = UDP_PORT
    wol_ports: tuple = WOL_PORTS
    wol_dest: str = WOL_BROADCAST
    listen_host: str = "0.0.0.0"
    listen_port: int = LISTEN_PORT
    search_broadcast: str = WOL_BROADCAST

    def mac_bytes(self):
        return bytes.fromhex(self.mac.replace(":", ""))


MAC_RE = re.compile(r"^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$")


def check_mac(mac):
    """A unicast MAC in colon form; Refused otherwise."""
    if mac is None:
        return None
    text = mac.strip().replace("-", ":")
    if not MAC_RE.match(text):
        raise Refused("--mac must be six hex octets joined by colons")
    raw = bytes.fromhex(text.replace(":", ""))
    if raw[0] & 1 or raw == b"\0" * 6 or raw == b"\xff" * 6:
        raise Refused("--mac must be a unicast device address")
    return text


def is_own_address(host, net=None):
    """True when the address belongs to this VM (binding to it succeeds): sends nothing."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.bind((host, 0))
        return True
    except OSError:
        return False
    finally:
        sock.close()


def check_host(host, fake):
    """Rule 7: --fake only with a loopback IPv4 literal; a real run only with a private, non-loopback IPv4 literal
    that is not this VM's own. Returns the address text; Refused otherwise. Sends nothing."""
    try:
        address = ipaddress.IPv4Address(host)
    except (ipaddress.AddressValueError, ValueError):
        raise Refused("--host must be an IPv4 literal (no names: nothing is looked up)") from None
    if fake:
        if not address.is_loopback:
            raise Refused("--fake takes a loopback address only: a fake never runs at a LAN address here")
        return str(address)
    if address.is_loopback:
        raise Refused("a loopback address is a fake: say --fake")
    if (
        address.is_unspecified
        or address.is_multicast
        or address.is_reserved
        or address.is_link_local
        or str(address).endswith(".255")
        or not address.is_private
    ):
        raise Refused("--host must be the projector's address on the local network")
    if is_own_address(str(address)):
        raise Refused("--host is this VM's own address (a live fake?): a real run talks to the projector only")
    return str(address)


def check_broadcast(address):
    try:
        value = ipaddress.IPv4Address(address)
    except (ipaddress.AddressValueError, ValueError):
        raise Refused("--wol-broadcast must be an IPv4 literal") from None
    if str(value) != WOL_BROADCAST and not (str(value).endswith(".255") and value.is_private):
        raise Refused("--wol-broadcast must be 255.255.255.255 or a private network's x.x.x.255")
    return str(value)


def make_target(
    host,
    *,
    fake=False,
    mac=None,
    scale=None,
    ports=None,
    wol_broadcast=None,
):
    """The Target of a run, after rule 7's checks. ports (fake only): pjlink, k01, udp, wol (one or a list),
    listen."""
    host = check_host(host, fake)
    mac = check_mac(mac)
    if not fake:
        if scale not in (None, 1, 1.0):
            raise Refused("--time-scale is for --fake runs only")
        if ports:
            raise Refused("ports can be changed for --fake runs only")
        target = Target(host=host, fake=False, mac=mac)
        if wol_broadcast:
            target.wol_dest = target.search_broadcast = check_broadcast(wol_broadcast)
        return target
    if wol_broadcast:
        raise Refused("--wol-broadcast is for real runs only (a fake gets its packets on loopback)")
    scale = 1.0 if scale is None else float(scale)
    if not 0 < scale <= MAX_SCALE:
        raise Refused("--time-scale must be above 0 and at most %d" % MAX_SCALE)
    ports = dict(ports or {})
    wol = ports.get("wol", 8096)
    wol = tuple(wol) if isinstance(wol, (list, tuple)) else (wol,)
    target = Target(
        host=host,
        fake=True,
        mac=mac,
        scale=scale,
        pjlink_port=int(ports.get("pjlink", PJLINK_PORT)),
        k01_port=int(ports.get("k01", K01_PORT)),
        udp_port=int(ports.get("udp", UDP_PORT)),
        wol_ports=tuple(int(p) for p in wol),
        wol_dest=host,
        listen_host=host,
        listen_port=int(ports.get("listen", 0)),
        search_broadcast=host,
    )
    for value in (target.pjlink_port, target.k01_port, target.udp_port, target.listen_port, *target.wol_ports):
        if not 0 <= value <= 65535:
            raise Refused("a port is a number from 0 to 65535")
    return target


# --- redaction and the transcript --------------------------------------------------------------------------------

IPV4_RE = re.compile(r"(?<![0-9.])(?:[0-9]{1,3}\.){3}[0-9]{1,3}(?![0-9.])")
MAC_TEXT_RE = re.compile(r"(?i)(?<![0-9a-f:-])[0-9a-f]{2}([:-])[0-9a-f]{2}(?:\1[0-9a-f]{2}){4}(?![0-9a-f:-])")
NAME_RE = re.compile(r"(%[12]NAME=)([^\\\r\n\"]*)")
MAC_FIND_RE = re.compile(r"(?i)(?<![0-9a-f:])[0-9a-f]{2}(?::[0-9a-f]{2}){5}(?![0-9a-f:])")
KEEP_ADDRESSES = frozenset({"0.0.0.0", "255.255.255.255", PLACEHOLDER_HOST, "10.0.2.10", PLACEHOLDER_VM})


class Redactor:
    """The address becomes 10.0.2.160; each distinct MAC 00:00:5e:00:53:0n (n = 1 for --mac), in the letter case
    and separator it was written in; any other address <address>; a projector name other than AWOL <name>."""

    def __init__(self, host, mac=None):
        self.host = host
        self.macs = {}
        if mac:
            self._index(mac)

    def _index(self, mac):
        key = mac.lower().replace("-", ":")
        if key not in self.macs:
            self.macs[key] = len(self.macs) + 1
        return self.macs[key]

    def _mac(self, match):
        text = match.group(0)
        placeholder = PLACEHOLDER_MAC % min(self._index(text), 255)
        placeholder = placeholder.replace(":", match.group(1))
        if any(c.isalpha() for c in text) and text == text.upper():
            placeholder = placeholder.upper()
        return placeholder

    def _ip(self, match):
        text = match.group(0)
        if text == self.host:
            return PLACEHOLDER_HOST
        if text in KEEP_ADDRESSES or text.startswith("0."):
            return text
        return "<address>"

    def __call__(self, text):
        text = MAC_TEXT_RE.sub(self._mac, text)
        text = IPV4_RE.sub(self._ip, text)
        return NAME_RE.sub(lambda m: m.group(0) if m.group(2) == "AWOL" else m.group(1) + "<name>", text)


def check_out_dir(out):
    """Rule 8: the directory the caller names; inside this repository only under local/ or build/."""
    if not out:
        raise Refused("--out names the directory for the transcripts (the owner's local/ folder)")
    path = os.path.realpath(out)
    root = os.path.realpath(ROOT)
    if path == root or path.startswith(root + os.sep):
        relative = os.path.relpath(path, root)
        if relative.split(os.sep)[0] not in ("local", "build"):
            raise Refused("inside the repository, transcripts go under local/ or build/ only (git ignores both)")
    if os.path.exists(path) and not os.path.isdir(path):
        raise Refused("--out is not a directory")
    return path


class Transcript:
    """Two JSON-lines files under the out directory, mode 0600: raw, and redacted. Written as the step goes."""

    def __init__(self, out_dir, step_id, redactor):
        self.dir = check_out_dir(out_dir)
        os.makedirs(self.dir, mode=0o700, exist_ok=True)
        stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
        base = "%s-%s-%d" % (re.sub(r"[^A-Za-z0-9-]", "_", step_id), stamp, os.getpid())
        self.raw_path = os.path.join(self.dir, base + ".jsonl")
        self.redacted_path = os.path.join(self.dir, base + ".redacted.jsonl")
        self.redactor = redactor
        self._raw = self._open(self.raw_path)
        self._red = self._open(self.redacted_path)

    def _open(self, path):
        if os.path.dirname(os.path.realpath(path)) != self.dir:
            raise Refused("a transcript path outside --out")
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        return os.fdopen(fd, "w", encoding="utf-8")

    def write(self, record):
        line = json.dumps(record, ensure_ascii=True, default=str)
        self._raw.write(line + "\n")
        self._raw.flush()
        self._red.write(self.redactor(line) + "\n")
        self._red.flush()

    def close(self):
        for handle in (self._raw, self._red):
            with contextlib.suppress(OSError):
                handle.close()


def esc(data):
    if data is None:
        return None
    out = []
    for byte in data:
        if byte == 0x0D:
            out.append("\\r")
        elif byte == 0x0A:
            out.append("\\n")
        elif byte == 0x5C:
            out.append("\\\\")
        elif 0x20 <= byte < 0x7F:
            out.append(chr(byte))
        else:
            out.append("\\x%02x" % byte)
    return "".join(out)


# --- the session: the only way a step reaches the projector -------------------------------------------------------


class RestorePlan:
    """What the step owes the house, filled before each change it makes (rule 4)."""

    def __init__(self):
        self.input = None  # the input found first (31 to 34)
        self.laser = False  # a blank was written and not yet undone
        self.keys = []  # (channel, name) keys to send once if the step did not send them itself
        self.power_on = False  # an off was written or asked of the owner: the projector must answer again
        self.owner_after = []  # what the owner does when the step ends

    def as_dict(self):
        return {
            "input": self.input,
            "laser": self.laser,
            "keys": list(self.keys),
            "power_on": self.power_on,
            "owner_after": list(self.owner_after),
        }


class K01Link:
    """One kept TCP 4660 connection of a session."""

    def __init__(self, session, sock):
        self.s = session
        self.sock = sock
        self.end = None

    def send(self, name):
        return self.s._k01_send(self, name)

    def watch(self, seconds):
        """Wait `seconds` with the connection open, watching for bytes or its end. What came, or None."""
        deadline = time.monotonic() + self.s.real(seconds)
        got = b""
        while self.end is None:
            left = deadline - time.monotonic()
            if left <= 0:
                break
            self.s._check_interrupt()
            data, end = _recv(self.sock, min(left, 0.1))
            if end:
                self.end = "%s at %.1f s" % (end, self.s.now())
                break
            if data:
                got += data
        return got or None

    @property
    def open(self):
        return self.end is None and self.sock is not None

    def close(self):
        if self.sock is not None:
            with contextlib.suppress(OSError):
                self.sock.close()
            self.sock = None
            self.s.event("k01_close")


def _recv(sock, timeout):
    try:
        readable, _, _ = select.select([sock], [], [], max(0.0, timeout))
    except (OSError, ValueError):
        return b"", "rst"
    if not readable:
        return None, None
    try:
        data = sock.recv(4096)
    except ConnectionResetError:
        return b"", "rst"
    except OSError:
        return b"", "rst"
    if not data:
        return b"", "fin"
    return data, None


class Capture:
    """UDP sockets read on a thread: (t_s, via, from, data) per datagram."""

    def __init__(self, session, socks):
        self.s = session
        self._lock = threading.Lock()
        self._socks = dict(socks)  # via -> socket
        self.items = []
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._loop, name="hwcheck-capture", daemon=True)
        self._thread.start()

    def add(self, via, sock):
        with self._lock:
            self._socks[via] = sock

    def _loop(self):
        while not self._stop.is_set():
            with self._lock:
                socks = {sock: via for via, sock in self._socks.items() if sock.fileno() >= 0}
            if not socks:
                return
            try:
                readable, _, _ = select.select(list(socks), [], [], 0.02)
            except (OSError, ValueError):
                continue
            for sock in readable:
                try:
                    data, src = sock.recvfrom(65535)
                except OSError:
                    continue
                self.items.append(
                    {"t_s": round(self.s.now(), 3), "via": socks[sock], "from": "%s:%d" % src[:2], "data": esc(data)}
                )

    def stop(self):
        self._stop.set()
        self._thread.join(timeout=2)
        with self._lock:
            for sock in self._socks.values():
                with contextlib.suppress(OSError):
                    sock.close()
        return list(self.items)


class Session:
    """One run of one step: every send goes through here, against the step's allow-list (rules 1 to 6)."""

    def __init__(
        self, step, target, *, transcript, echo, net=None, interrupt=None, on_owner=None, rng=None, options=None
    ):
        self.step = step
        self.target = target
        self.options = dict(options or {})
        self.transcript = transcript
        self.echo = echo
        self.net = net or Net()
        self.interrupt = interrupt or threading.Event()
        self.on_owner = on_owner
        self.rng = rng or random.SystemRandom()
        self.plan = RestorePlan()
        self.findings = collections.OrderedDict()
        self.restoring = False
        self.interrupted = False
        self.woke_failed = False
        self.asked_remote = False
        self._t0 = time.monotonic()
        self._pj_open = False
        self._last_pj_end = None
        self._last_answer = None
        self._writes = collections.Counter()
        self._off_written_at = None  # a toggle written and not yet followed by silence then an answer
        self._seen_silent_after_off = False
        self._seq = 0
        self.sent = []  # (channel, bytes): what was written, for the record

    # time ----------------------------------------------------------------------------------------------------

    def now(self):
        """Seconds of the projector's time since the step started."""
        return (time.monotonic() - self._t0) * self.target.scale

    def real(self, seconds):
        return float(seconds) / self.target.scale

    def _check_interrupt(self):
        if self.interrupt.is_set() and not self.restoring:
            self.interrupted = True
            raise Interrupted()

    def wait(self, seconds, note=None):
        if note:
            self.event("wait", s=seconds, note=note)
        deadline = time.monotonic() + self.real(seconds)
        while True:
            self._check_interrupt()
            left = deadline - time.monotonic()
            if left <= 0:
                return
            if self.restoring:
                time.sleep(min(left, 0.05))
            else:
                self.interrupt.wait(min(left, 0.05))

    def wait_until(self, t_s):
        if t_s > self.now():
            self.wait(t_s - self.now())

    # the record ----------------------------------------------------------------------------------------------

    def event(self, op, **fields):
        record = {"t_s": round(self.now(), 3), "op": op}
        record.update({k: v for k, v in fields.items() if v is not None})
        self.transcript.write(record)
        self.echo(_one_line(record))
        return record

    def owner(self, text):
        """An instruction for the owner (the coordinator relays it)."""
        self.event("owner", text=text)
        if self.on_owner is not None:
            self.on_owner(text)

    def finding(self, key, value):
        self.findings[key] = value
        self.event("finding", key=key, value=value)

    # the checks of rules 1, 3, 4 and 6 ------------------------------------------------------------------------

    def _check_kind(self, name, kind):
        if kind in ("key", "toggle") and self._writes[name] > 0:
            raise Refused("%s was written once in this step: a key or a toggle is never repeated" % name)
        if kind == "absolute" and self._writes[name] >= ABSOLUTE_CAP:
            raise Refused("%s written %d times in this step: stopped" % (name, ABSOLUTE_CAP))
        if kind == "toggle":
            if self._last_answer is None or self.now() - self._last_answer > FRESH_S:
                raise Refused("a toggle needs an answer from the projector less than %.0f s before it" % FRESH_S)
            if self._off_written_at is not None:
                raise Refused("an off is still unconfirmed: no second toggle")

    def _check_pjlink(self, name):
        if name not in self.step.lines:
            raise Refused("%s is not in step %s's allow-list" % (name, self.step.id))
        entry = PJLINK.get(name)
        if entry is None:
            raise Refused("%s is not a PJLink line of this tool" % name)
        reason = pjlink_never_send(entry.line)
        if reason:
            raise Refused(reason)
        if not self.step.changes and (
            entry.kind != "read" or entry.line not in READ_ONLY_PJLINK or pjlink_acts(entry.line)
        ):
            raise Refused("step %s only reads: %s could change the projector" % (self.step.id, name))
        self._check_kind(name, entry.kind)
        return entry

    def _check_k01(self, name):
        if name not in self.step.frames:
            raise Refused("%s is not in step %s's allow-list" % (name, self.step.id))
        entry = K01.get(name)
        if entry is None:
            raise Refused("%s is not a 4660 frame of this tool" % name)
        reason = k01_never_send(entry.writes)
        if reason:
            raise Refused(reason)
        if not self.step.changes and (
            entry.kind != "read" or not set(entry.writes) <= READ_ONLY_K01 or k01_acts(entry.writes)
        ):
            raise Refused("step %s only reads: %s could change the projector" % (self.step.id, name))
        self._check_kind(name, entry.kind)
        return entry

    def _note_write(self, name, kind, channel, data):
        self._writes[name] += 1
        self.sent.append((channel, data))
        if kind == "toggle":
            self._off_written_at = self.now()
            self._seen_silent_after_off = False

    def _note_contact(self, answered):
        """Evidence for new_cycle(): silence after an off, then an answer."""
        if self._off_written_at is None:
            return
        if not answered:
            self._seen_silent_after_off = True
        elif self._seen_silent_after_off:
            self._off_written_at = None

    def new_cycle(self):
        """Allow the next toggle (C13's second cycle): only after the projector was seen silent after the last
        off, and answering again since."""
        if self._off_written_at is not None:
            raise Refused("the last off has not been followed by silence and an answer: no new cycle")
        for name, entry in list(PJLINK.items()) + list(K01.items()):
            if entry.kind == "toggle":
                self._writes[name] = 0
        self.event("cycle")

    # TCP 4352 (rule 2) ----------------------------------------------------------------------------------------

    def _pace(self):
        if self._last_pj_end is not None:
            left = self._last_pj_end + self.real(MIN_GAP_S) - time.monotonic()
            if left > 0:
                time.sleep(left)

    def pjlink(self, name, *, connect_s=CONNECT_S, greeting_s=GREETING_S, reply_s=REPLY_S):
        """One whole exchange on a new connection: connect, greeting, the line at once, the reply, close."""
        entry = self._check_pjlink(name)
        self._check_interrupt()
        if self._pj_open:
            raise Refused("a TCP 4352 connection is open: never two")
        self._pace()
        rec = {"name": name, "line": esc(entry.line), "connect": None, "written": False}
        t0 = time.monotonic()

        def ms():
            return round((time.monotonic() - t0) * 1000 * self.target.scale, 1)

        sock, outcome = self.net.tcp(self.target.host, self.target.pjlink_port, self.real(connect_s))
        rec["connect"] = outcome
        rec["t_connect_ms"] = ms()
        if sock is None:
            self._last_pj_end = time.monotonic()
            rec["outcome"] = outcome
            self._note_contact(False)
            return self._pj_record(rec)
        self._pj_open = True
        try:
            self._pj_talk(sock, entry, name, rec, ms, greeting_s, reply_s)
        finally:
            with contextlib.suppress(OSError):
                sock.close()
            self._pj_open = False
            self._last_pj_end = time.monotonic()
        self._note_contact(True)
        if rec.get("outcome") == "replied":
            self._last_answer = self.now()
        return self._pj_record(rec)

    def _pj_talk(self, sock, entry, name, rec, ms, greeting_s, reply_s):
        buf = b""
        deadline = time.monotonic() + self.real(greeting_s)
        end = None
        while b"\r" not in buf:
            if self.interrupt.is_set() and not self.restoring:
                rec["outcome"] = "interrupted"
                self.interrupted = True
                return
            left = deadline - time.monotonic()
            if left <= 0:
                break
            data, end = _recv(sock, min(left, 0.05))
            if end:
                break
            if data:
                if not buf:
                    rec["t_greeting_ms"] = ms()
                buf += data
        if b"\r" not in buf:
            rec["greeting"] = esc(buf) if buf else None
            rec["outcome"] = "greeting_closed" if end else "busy"
            return
        cut = buf.index(b"\r") + 1
        greeting, reply = buf[:cut], buf[cut:]
        rec["greeting"] = esc(greeting)
        if greeting.startswith(b"PJLINK 0"):
            sock.sendall(entry.line)  # in the same pass that read the greeting: never an idle connection
            rec["written"] = True
            rec["t_written_ms"] = ms()
            self._note_write(name, entry.kind, "pjlink", entry.line)
        elif greeting.startswith(b"PJLINK 1"):
            rec["outcome"] = "auth_required"
            return
        elif greeting.startswith(b"PJLINK ERRA"):
            rec["outcome"] = "auth_rejected"
            return
        else:
            rec["outcome"] = "not_pjlink"
            return
        deadline = time.monotonic() + self.real(reply_s)
        end = None
        while b"\r" not in reply:
            left = deadline - time.monotonic()
            if left <= 0:
                break
            data, end = _recv(sock, min(left, 0.05))
            if end:
                break
            if data:
                if "t_reply_ms" not in rec:
                    rec["t_reply_ms"] = ms()
                reply += data
        if b"\r" in reply and end is None:
            tail = time.monotonic() + max(self.real(REPLY_TAIL_S), 0.002)
            while True:
                left = tail - time.monotonic()
                if left <= 0:
                    break
                data, end = _recv(sock, left)
                if end or data is None:
                    break
                reply += data
        rec["reply"] = esc(reply) if reply else None
        rec["end"] = end or "closed by the tool"
        if b"\r" in reply:
            rec["outcome"] = "replied"
        elif end:
            rec["outcome"] = "no_reply"
        else:
            rec["outcome"] = "reply_timeout"

    def _pj_record(self, rec):
        self.event("pjlink", **rec)
        if rec.get("outcome") in ("auth_required", "auth_rejected", "not_pjlink"):
            raise StepStopped("PJLink answered %s: this tool sends nothing more there" % rec["outcome"])
        if rec.get("outcome") == "interrupted":
            raise Interrupted()
        return rec

    # TCP 4660 -------------------------------------------------------------------------------------------------

    def k01_open(self, connect_s=CONNECT_S):
        """The step's kept 4660 connection, or None when the port does not accept."""
        if not self.step.frames:
            raise Refused("step %s sends no 4660 frame" % self.step.id)
        self._check_interrupt()
        sock, outcome = self.net.tcp(self.target.host, self.target.k01_port, self.real(connect_s), nodelay=True)
        self.event("k01_open", connect=outcome)
        return K01Link(self, sock) if sock is not None else None

    def _k01_send(self, link, name):
        entry = self._check_k01(name)
        self._check_interrupt()
        rec = {"name": name, "writes": [esc(w) for w in entry.writes], "written": False}
        if not link.open:
            rec["outcome"] = "link closed"
            self.event("k01", **rec)
            return rec
        t0 = time.monotonic()
        try:
            for i, chunk in enumerate(entry.writes):
                if i:
                    time.sleep(self.real(entry.gap_s))
                link.sock.sendall(chunk)
                if i == 0:
                    rec["written"] = True
                    self._note_write(name, entry.kind, "k01", b"".join(entry.writes))
        except OSError as error:
            rec["outcome"] = "write failed: %s" % (error.strerror or error)
            link.end = "write failed"
            self.event("k01", **rec)
            return rec
        window = K01_REPLY_S if entry.expect == "ack" else K01_NOTHING_S
        reply = b""
        deadline = time.monotonic() + self.real(window)
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                break
            data, end = _recv(link.sock, min(left, 0.05))
            if end:
                link.end = end
                break
            if data:
                if "t_reply_ms" not in rec:
                    rec["t_reply_ms"] = round((time.monotonic() - t0) * 1000 * self.target.scale, 1)
                reply += data
                if entry.expect == "ack" and b"\r" in reply:
                    break
        rec["reply"] = esc(reply) if reply else None
        rec["outcome"] = (
            ("replied" if b"\r" in reply else "no_reply")
            if entry.expect == "ack"
            else ("nothing, as expected" if not reply else "unexpected reply")
        )
        if link.end:
            rec["end"] = link.end
        self.event("k01", **rec)
        return rec

    def k01_probe(self, connect_s=PROBE_CONNECT_S):
        """Connect to 4660 and close at once: accepted, refused, silent or unreachable. Sends no byte."""
        if not self.step.k01_probe:
            raise Refused("step %s does not probe 4660" % self.step.id)
        self._check_interrupt()
        sock, outcome = self.net.tcp(self.target.host, self.target.k01_port, self.real(connect_s))
        if sock is not None:
            with contextlib.suppress(OSError):
                sock.close()
            outcome = "accepted"
        self._note_contact(sock is not None)
        return outcome

    # ICMP, ARP, UDP, Wake-on-LAN --------------------------------------------------------------------------------

    def ping(self, timeout_s=PING_S):
        if self.target.fake:
            return "not measured (fake)"
        self._seq += 1
        return icmp_echo(self.net, self.target.host, self.real(timeout_s), self._seq)

    def neighbour_mac(self):
        if self.target.fake:
            return None
        return self.net.neighbour_mac(self.target.host)

    def wol_round(self):
        """One magic packet for --mac to each Wake-on-LAN port (rule 5)."""
        if not self.step.wol or not self.step.changes:
            raise Refused("step %s sends no Wake-on-LAN packet" % self.step.id)
        if not self.target.mac:
            raise Refused("Wake-on-LAN needs --mac")
        self._check_interrupt()
        packet = b"\xff" * 6 + self.target.mac_bytes() * 16
        sock = self.net.udp(bind=("127.0.0.1", 0) if self.target.fake else ("", 0), broadcast=not self.target.fake)
        sent = []
        try:
            for port in self.target.wol_ports:
                sock.sendto(packet, (self.target.wol_dest, port))
                sent.append(port)
        except OSError as error:
            self.event("wol", mac=self.target.mac, ports=sent, error=error.strerror or str(error))
            return False
        finally:
            sock.close()
        self.sent.append(("wol", packet))
        self.event("wol", mac=self.target.mac, to=self.target.wol_dest, ports=sent)
        return True

    @contextlib.contextmanager
    def listening(self):
        """The VM's UDP 4352 (the search replies and the projector's notifications go there), captured."""
        if not self.step.listen:
            raise Refused("step %s does not listen" % self.step.id)
        try:
            sock = self.net.udp(bind=(self.target.listen_host, self.target.listen_port))
        except OSError as error:
            raise StepStopped(
                "cannot listen on UDP %d (%s): stop what holds it (a live fake?)"
                % (self.target.listen_port, error.strerror or error)
            ) from None
        capture = Capture(self, {"listener": sock})
        self.event("listen", port=self.target.listen_port)
        try:
            yield capture
        finally:
            items = capture.stop()
            self.event("listened", datagrams=items)

    def search(self, capture, broadcast=False):
        """One PJLink search datagram from an ephemeral port; replies to that port are captured too."""
        if "srch" not in self.step.datagrams:
            raise Refused("step %s sends no search" % self.step.id)
        payload = DATAGRAMS["srch"].line
        reason = datagram_never_send(payload)
        if reason:
            raise Refused(reason)
        self._check_interrupt()
        dest = self.target.search_broadcast if broadcast else self.target.host
        port = self.target.udp_port
        bind = ("127.0.0.1", 0) if self.target.fake else ("", 0)
        sock = self.net.udp(bind=bind, broadcast=broadcast and not self.target.fake)
        sock.sendto(payload, (dest, port))
        self.sent.append(("udp", payload))
        capture.add("sender", sock)
        self.event("search", to="%s:%d" % (dest, port), broadcast=broadcast, from_port=sock.getsockname()[1])


def _one_line(record):
    op = record.get("op")
    t = "[%8.1f s]" % record.get("t_s", 0)
    if op == "pjlink":
        parts = [record.get("line"), "->", record.get("outcome")]
        if record.get("reply"):
            parts.append(record["reply"])
        if record.get("t_greeting_ms") is not None:
            parts.append("(greeting %s ms)" % record["t_greeting_ms"])
        return "%s 4352 %s" % (t, " ".join(str(p) for p in parts))
    if op == "k01":
        return "%s 4660 %s -> %s %s" % (
            t,
            "+".join(record.get("writes", [])),
            record.get("outcome"),
            record.get("reply"),
        )
    if op == "owner":
        return "%s OWNER: %s" % (t, record.get("text"))
    if op == "finding":
        return "%s finding %s: %s" % (t, record.get("key"), json.dumps(record.get("value"), default=str))
    fields = {k: v for k, v in record.items() if k not in ("t_s", "op")}
    return "%s %s %s" % (t, op, json.dumps(fields, default=str) if fields else "")


# --- building blocks of the scripts ------------------------------------------------------------------------------


def parse_input(rec):
    match = re.search(r"%[12]INPT=([0-9A-Z]+)", rec.get("reply") or "")
    return match.group(1) if match else None


def parse_avmt(rec):
    match = re.search(r"%[12]AVMT=([0-9]+)", rec.get("reply") or "")
    return match.group(1) if match else None


def answered(rec):
    return rec.get("connect") == "ok"


def read_input(s, **kw):
    return parse_input(s.pjlink("inpt_q", **kw))


def prelude(s):
    """Read the input in front; refuse to go on unless it is 31 to 34 (so it can be restored). With Wake-on-LAN in
    a real run, the VM's neighbour entry for the address must be --mac."""
    rec = s.pjlink("inpt_q")
    code = parse_input(rec)
    if not answered(rec) or rec.get("outcome") != "replied":
        raise StepStopped("the projector does not answer PJLink (%s): nothing was changed" % rec.get("outcome"))
    if code not in INPUT_CODES:
        raise StepStopped("the projector shows %s, not an input 31 to 34: nothing was changed" % code)
    s.plan.input = code
    s.finding("input_found", code)
    if s.step.wol and not s.target.fake:
        mac = s.neighbour_mac()
        if mac is None:
            raise StepStopped("this VM has no neighbour entry for the address: a wake could not be checked")
        if mac != s.target.mac.lower():
            raise StepStopped("the address answers with another MAC (%s) than --mac: nothing was changed" % mac)
        s.finding("mac_checked", "the neighbour entry equals --mac")
    return code


def other_input(code):
    return "32" if code != "32" else "31"


def set_input(s, code, tries=INPUT_TRIES, window=INPUT_WINDOW_S):
    """An absolute input with read-back: re-sent only after a read-back disagrees, at most `tries` in `window`."""
    started = s.now()
    for attempt in range(tries):
        if attempt and s.now() - started > window:
            break
        s.pjlink("inpt_%s" % code)
        s.wait(INPUT_SETTLE_S)
        got = read_input(s)
        if got == code:
            return {"landed": True, "tries": attempt + 1, "s": round(s.now() - started, 1)}
    return {"landed": False, "tries": attempt + 1, "s": round(s.now() - started, 1), "read": got}


def restore_input(s, code):
    got = read_input(s)
    if got == code:
        return {"landed": True, "tries": 0}
    return set_input(s, code)


NOT_ANSWERING = ("refused", "silent", "unreachable")


def probe_pjlink(s, connect_s=PROBE_CONNECT_S):
    """One %1INPT ? exchange as a liveness probe (a read; it also shows what is in front)."""
    return s.pjlink("inpt_q", connect_s=connect_s, greeting_s=GREETING_S)


def wait_for_answer(s, seconds, every=POLL_TRANSITION_S):
    """Poll PJLink until a connection is accepted or `seconds` pass; the time it answered, or None."""
    started = s.now()
    while s.now() - started < seconds:
        tick = s.now()
        if answered(probe_pjlink(s)):
            return s.now()
        s.wait_until(tick + every)
    return None


def off_standby(s):
    """The 4660 standby, as the driver sends it: the link open, a fresh PJLink answer, the frame once."""
    link = s.k01_open()
    if link is None:
        s.finding("off", "4660 does not accept: the standby was not sent")
        return None
    try:
        fresh = s.pjlink("inpt_q")
        if fresh.get("outcome") != "replied":
            s.finding("off", "no fresh answer from PJLink: the standby was not sent")
            return None
        s.plan.power_on = True
        rec = link.send("power_off")
        return s.now() if rec["written"] else None
    finally:
        link.close()


def off_shutdown(s):
    fresh = s.pjlink("inpt_q")
    if fresh.get("outcome") != "replied":
        s.finding("off", "no fresh answer from PJLink: %1POWR 0 was not sent")
        return None
    s.plan.power_on = True
    rec = s.pjlink("powr_off_full")
    return s.now() if rec["written"] else None


def off_remote(s, every=POLL_TRANSITION_S):
    """The owner's remote: asked once, then PJLink polled until it stops accepting (the press seen)."""
    s.plan.power_on = True
    s.asked_remote = True
    s.owner("press the power key on the projector's remote now, once")
    started = s.now()
    while s.now() - started < PRESS_WAIT_S:
        tick = s.now()
        if not answered(probe_pjlink(s)):
            s.asked_remote = False
            return s.now()
        s.wait_until(tick + every)
    s.finding("off", "no change on the ports %.0f s after asking for the remote" % PRESS_WAIT_S)
    return None


OFF_PATHS = {"standby": off_standby, "shutdown": off_shutdown, "remote": off_remote}


def confirm_off(s, t_off):
    """Two silent contacts CONFIRM_SILENCE_S apart, after OFF_MIN_HOLD_S, within OFF_WINDOW_S; the time, or None."""
    silent = []
    while s.now() - t_off < OFF_WINDOW_S:
        tick = s.now()
        if answered(probe_pjlink(s)):
            silent = []
        else:
            silent.append(s.now())
            if s.now() - t_off >= OFF_MIN_HOLD_S and len(silent) >= 2 and silent[-1] - silent[0] >= CONFIRM_SILENCE_S:
                return s.now()
        s.wait_until(tick + POLL_TRANSITION_S)
    return None


def wake(s, window=WAKE_WINDOW_S):
    """A Wake-on-LAN burst, then a round every WOL_REPEAT_S until a TCP port answers or the window ends; then the
    ports are timed until both answered. Seconds from the first packet to ping, 4660 and 4352."""
    t0 = s.now()
    first = {"ping": None, "k01": None, "pjlink": None}
    last_round = None
    for i in range(WOL_BURST):
        if i:
            s.wait(WOL_BURST_GAP_S)
        s.wol_round()
        last_round = s.now()
    limit = t0 + window
    while s.now() < limit:
        tick = s.now()
        if first["ping"] is None and not s.target.fake:
            if isinstance(s.ping(0.5), float):
                first["ping"] = round(s.now() - t0, 1)
        if first["k01"] is None and s.step.k01_probe and s.k01_probe(1.0) == "accepted":
            first["k01"] = round(s.now() - t0, 1)
        if first["pjlink"] is None and answered(probe_pjlink(s, connect_s=1.0)):
            first["pjlink"] = round(s.now() - t0, 1)
        tcp = first["k01"] is not None or first["pjlink"] is not None
        if first["pjlink"] is not None and (first["k01"] is not None or not s.step.k01_probe):
            break
        if tcp:
            limit = min(limit, t0 + max(first["k01"] or 0, first["pjlink"] or 0) + ALL_ANSWER_S)
        elif s.now() - last_round >= WOL_REPEAT_S:
            s.wol_round()
            last_round = s.now()
        s.wait_until(tick + POLL_TRANSITION_S)
    woke = first["k01"] is not None or first["pjlink"] is not None
    if not woke:
        s.woke_failed = True
    s.finding("wake", {"answered": woke, "seconds_to": first})
    return woke


def ready(s):
    """PJLink answers, then BOOT_SETTLE_S."""
    t = wait_for_answer(s, ALL_ANSWER_S)
    if t is not None:
        s.wait(BOOT_SETTLE_S)
    return t is not None


def matrix(s, t_off):
    """H7: every MATRIX_EVERY_S for MATRIX_S after the off, ping, a 4352 exchange (%1INPT ?) and a 4660 connect."""
    rows = []
    while s.now() - t_off < MATRIX_S:
        tick = s.now()
        row = {"t_s": round(tick - t_off, 1), "ping": s.ping(PING_S)}
        rec = probe_pjlink(s)
        row["pjlink"] = rec.get("outcome") if answered(rec) else rec.get("connect")
        row["k01"] = s.k01_probe()
        rows.append(row)
        s.event("matrix", **row)
        s.wait_until(tick + MATRIX_EVERY_S)
    summary = {"rows": len(rows)}
    for channel in ("ping", "pjlink", "k01"):
        ok = [r["t_s"] for r in rows if _ok(channel, r[channel])]
        gone = [r["t_s"] for r in rows if not _ok(channel, r[channel])]
        summary[channel] = {
            "answering_until_s": max(ok) if ok else None,
            "first_silent_s": min(gone) if gone else None,
            "answers_after_silence_s": [t for t in ok if gone and t > min(gone)],
        }
    late = [r["t_s"] for r in rows if r["t_s"] >= 10 and (_ok("pjlink", r["pjlink"]) or _ok("k01", r["k01"]))]
    summary["h7a_ports_answering_after_10_s"] = late
    s.finding("matrix", summary)
    if late:
        s.owner("the ports answered %.0f s or more after the off (H7a): was the screen dark then?" % min(late))
    return rows


def _ok(channel, value):
    if channel == "ping":
        return isinstance(value, float)
    if channel == "pjlink":
        return value not in NOT_ANSWERING and not str(value).startswith("error")
    return value == "accepted"


def still_answering(s):
    return answered(probe_pjlink(s))


def back_on(s):
    """After an off: wake, or (when the wake fails) the owner's remote; then ready. True when the projector
    answers again."""
    if s.step.wol and not s.woke_failed:
        woke = wake(s)
    else:
        woke = False
    if not woke:
        s.owner("the projector did not wake over the network: switch it on with its remote now")
        if wait_for_answer(s, OWNER_WAIT_S) is None:
            return False
    if not ready(s):
        return False
    s.plan.power_on = False
    return True


# --- the scripts -------------------------------------------------------------------------------------------------


def run_b1(s):
    """H4, first half (the stock device armed): ten %1POWR ? exchanges, each start at least 30 s after the one
    before, each waiting up to 35 s for its greeting; records the greeting times and replies."""
    rows = []
    start = s.now()
    for i in range(10):
        s.wait_until(start + 30.0 * i)
        rec = s.pjlink("powr_q", greeting_s=GREETING_HELD_S)
        rows.append({"t_s": round(s.now(), 1), "greeting_ms": rec.get("t_greeting_ms"), "outcome": rec.get("outcome")})
    s.finding("greetings", rows)


def run_b2(s):
    """K11 (after WS cleared the stock device's address): three %1POWR ? exchanges a minute apart, greeting times."""
    rows = []
    start = s.now()
    for i in range(3):
        s.wait_until(start + 60.0 * i)
        rec = s.pjlink("powr_q", greeting_s=GREETING_HELD_S)
        rows.append({"t_s": round(s.now(), 1), "greeting_ms": rec.get("t_greeting_ms"), "outcome": rec.get("outcome")})
    s.finding("greetings", rows)


def run_b3(s):
    """H2: one %1POWR ? exchange, the VM's neighbour (ARP) entry for the address, one broadcast %2SRCH with UDP 4352
    listened to for 3 s; the MACs compared. H3: one unicast %2SRCH from an ephemeral port, 3 s listened to on both
    sockets; then the owner reads the PJLink remote IP field and H18's items (reading only). H21: five 4660
    connect-and-close cycles 1 s apart; one connection watched 2 s, ZZZZZZZZ + CR on it, watched 2 s, still open?;
    one connection kept idle 300 s, ZZZZZZZZ + CR on it, watched 2 s, still open?; closed."""
    rec = s.pjlink("powr_q")
    arp = s.neighbour_mac()
    with s.listening() as capture:
        s.search(capture, broadcast=True)
        s.wait(3.0)
        broadcast_replies = list(capture.items)
    with s.listening() as capture:
        s.search(capture, broadcast=False)
        s.wait(3.0)
        unicast_replies = list(capture.items)
    own = esc(DATAGRAMS["srch"].line)
    macs = sorted({m.lower() for r in broadcast_replies if r["data"] != own for m in MAC_FIND_RE.findall(r["data"])})
    s.finding(
        "h2",
        {
            "exchange": rec.get("outcome"),
            "neighbour_mac": arp,
            "search_macs": macs,
            "mac_given": s.target.mac,
            "agree": bool(arp) and arp in macs and (s.target.mac is None or s.target.mac.lower() == arp),
        },
    )
    s.finding("h3", {"replies": unicast_replies})
    s.owner(
        "read, without changing anything: the PJLink remote IP field (still the controller?), and for H18 Default "
        "Source, the sleep timer, USB and HDMI auto-detection, CEC Enable, any power-mode or fast-boot item, WOL, "
        "System Version"
    )
    cycles = []
    for i in range(5):
        if i:
            s.wait(1.0)
        cycles.append(s.k01_probe(CONNECT_S))
    s.finding("h21_cycles", cycles)
    for label, idle in (("c13", 2.0), ("h21_idle", 300.0)):
        link = s.k01_open()
        if link is None:
            s.finding(label, "4660 does not accept")
            continue
        try:
            before = link.watch(idle)
            rec = link.send("unmatched") if link.open else {"outcome": "closed before the line"}
            s.finding(
                label,
                {
                    "bytes_while_idle": esc(before),
                    "after_line": rec.get("outcome"),
                    "still_open": link.open,
                    "end": link.end,
                },
            )
        finally:
            link.close()


def run_c1(s):
    """FP G1: %2RCNC 7 (settings opens), 3 s, %1RCNC 5 (back, class digit 1), 2 s, %2RCNC 9 (ERR2); reply bytes and
    times. Restore: the back key if it was not written, then the input found first, confirmed by %1INPT ?."""
    orig = prelude(s)
    s.plan.keys.append(("pjlink", "rcnc_back"))
    s.pjlink("rcnc_settings", reply_s=REPLY_S)
    s.wait(3.0, "settings should be open")
    s.pjlink("rcnc_back")
    s.wait(2.0)
    s.pjlink("rcnc_err2")
    s.wait(1.0)
    s.finding("input_after", read_input(s))
    return orig


def run_c2(s):
    """FP G6 on one 4660 connection: k01sU008 (settings, ACK), 2 s; U008 and U007 in one write (nothing expected,
    2 s); k01sU then 008 + CR 0.2 s later (nothing expected, 2 s); k01sU007 (back, ACK). Restore: k01sU007 if it
    was not written, then the input found first."""
    orig = prelude(s)
    link = s.k01_open()
    if link is None:
        raise StepStopped("4660 does not accept: nothing was changed")
    try:
        s.plan.keys.append(("k01", "key_back"))
        first = link.send("key_settings")
        s.wait(2.0, "settings should be open")
        merged = link.send("settings_back_one_write")
        split = link.send("settings_split")
        back = link.send("key_back")
        s.finding(
            "g6",
            {
                "alone": first.get("outcome"),
                "one_write": merged.get("outcome"),
                "split": split.get("outcome"),
                "back": back.get("outcome"),
            },
        )
    finally:
        link.close()
    s.wait(1.0)
    return orig


def run_c3(s):
    """FP G2 and G3: %2RCNC 8 (home), 3 s, %1INPT ? (ERR3 expected), %1INPT <found> with read-back (from the Android
    home); then the same input again, %1INPT <found> and %2INPT <found>, each followed by %1INPT ?. Restore: the
    input found first."""
    orig = prelude(s)
    s.pjlink("rcnc_home")
    s.wait(3.0, "the home screen should be in front")
    s.finding("g2_home_reads", read_input(s))
    s.finding("g2_back_to_input", set_input(s, orig))
    s.pjlink("inpt_%s" % orig)
    s.wait(2.0)
    first = read_input(s)
    s.pjlink("inpt2_%s" % orig)
    s.wait(2.0)
    s.finding("g3_same_input", {"class_1_then": first, "class_2_then": read_input(s)})
    return orig


def run_c4(s):
    """H15: %2RCNC 8 (home), 3 s, %1INPT ?, %1INPT <found>, %1INPT ? every 0.5 s until it shows (the switch timed),
    then %1INPT <found> again (the owner: any flash?) and %1INPT ?. H23: each other input in turn, about 5 s each
    (the owner reads the source name shown), %1INPT ?; back to the input found. H24: 4660 k01sB0x4 for another
    input, 2 s, %1INPT ?, then the 4660 frame of the input found, 2 s, %1INPT ?. Restore: the input found first."""
    orig = prelude(s)
    s.pjlink("rcnc_home")
    s.wait(3.0, "the home screen should be in front")
    home = read_input(s)
    s.pjlink("inpt_%s" % orig)
    t_set = s.now()
    shown = None
    while s.now() - t_set < 10.0:
        if read_input(s) == orig:
            shown = round(s.now() - t_set, 1)
            break
        s.wait(0.5)
    s.owner("H15: the same input is selected again now: does the picture flash?")
    s.pjlink("inpt_%s" % orig)
    s.wait(2.0)
    s.finding("h15", {"home_reads": home, "seconds_to_show": shown, "after_repeat": read_input(s)})
    shown_names = {}
    for code in INPUT_CODES:
        if code == orig:
            continue
        s.pjlink("inpt_%s" % code)
        s.owner("H23: read the source name the projector shows now (input %s)" % code)
        s.wait(5.0)
        shown_names[code] = read_input(s)
    s.finding("h23_reads", shown_names)
    s.finding("h23_back", set_input(s, orig))
    link = s.k01_open()
    if link is None:
        s.finding("h24", "4660 does not accept")
        return orig
    try:
        other = other_input(orig)
        a = link.send(K01_INPUT[other])
        s.wait(2.0)
        read_other = read_input(s)
        b = link.send(K01_INPUT[orig])
        s.wait(2.0)
        s.finding(
            "h24",
            {
                "frame_other": a.get("outcome"),
                "reads_other": read_other,
                "frame_back": b.get("outcome"),
                "reads_back": read_input(s),
            },
        )
    finally:
        link.close()
    return orig


def run_c5(s):
    """FP G4: %1AVMT 11, 1 s, %1AVMT ?, 4 s, %1AVMT 10, %1AVMT ?; then %1AVMT 11, %1INPT <another input> (a source
    change while blanked), 3 s, %1AVMT ? (the owner: dark, or the other input's screen?), %1INPT <found> with
    read-back, %1AVMT 10, %1AVMT ?. Restore: %1AVMT 10 (confirmed by %1AVMT ?), the input found first."""
    orig = prelude(s)
    s.plan.laser = True
    s.pjlink("avmt_off")
    s.wait(1.0)
    first = parse_avmt(s.pjlink("avmt_q"))
    s.wait(4.0, "dark")
    s.pjlink("avmt_on")
    on = parse_avmt(s.pjlink("avmt_q"))
    s.plan.laser = True
    s.pjlink("avmt_off")
    s.wait(1.0)
    s.pjlink("inpt_%s" % other_input(orig))
    s.wait(3.0)
    during = parse_avmt(s.pjlink("avmt_q"))
    s.owner("G4: is the picture still dark after the source change, or lit?")
    s.wait(2.0)
    back = set_input(s, orig)
    s.pjlink("avmt_on")
    last = parse_avmt(s.pjlink("avmt_q"))
    s.plan.laser = last != "10"
    s.finding("g4", {"blanked_reads": first, "unblanked_reads": on, "after_source_change": during, "end": last})
    s.finding("g4_input_back", back)
    return orig


def run_c7(s):
    """H9: one Wake-on-LAN burst (three rounds 0.5 s apart) while the projector is on; %1INPT ? before, then every
    2 s for 10 s: does anything change? Restore: the input found first."""
    orig = prelude(s)
    for i in range(WOL_BURST):
        if i:
            s.wait(WOL_BURST_GAP_S)
        s.wol_round()
    reads = []
    for _ in range(5):
        s.wait(2.0)
        reads.append(read_input(s))
    s.finding("h9_reads", reads)
    return orig


def _h7(s, path):
    orig = prelude(s)
    t_off = OFF_PATHS[path](s)
    if t_off is None:
        return orig
    s.finding("off_sent_or_seen_at_s", round(t_off, 1))
    matrix(s, t_off)
    if still_answering(s):
        s.finding("h7", "the projector answers %.0f s after the off: no wake sent, no second off" % MATRIX_S)
        s.plan.power_on = False
        return orig
    if back_on(s):
        s.owner("is there a picture, and is it the receiver's input?")
    return orig


def run_c8(s):
    """H7 (a): the owner presses the remote's power key (PJLink polled every 2 s until it stops answering, at most
    120 s); then for 180 s every 5 s: ping, one %1INPT ? exchange, one 4660 connect; then a Wake-on-LAN burst and a
    round every 2 s until a port answers (at most 180 s), timing ping, 4660 and 4352; ready; the input found. When
    the wake fails, the owner's remote. Restore: the wake (or the remote), the input found first."""
    return _h7(s, "remote")


def run_c9(s):
    """H7 (b): 4660 opened, a fresh %1INPT ?, then k01s`000 (Power_Off) once; then as C8 (180 s of ping, 4352 and
    4660 every 5 s; the wake and its timings). Never a second Power_Off: an off that does not land is reported.
    Restore: the wake (or the remote), the input found first."""
    return _h7(s, "standby")


def run_c10(s):
    """H7 (c): a fresh %1INPT ?, then %1POWR 0 (full shutdown) once; then as C8. When the wake fails within 180 s,
    the owner's remote (a cold boot). Restore: the wake or the remote, the input found first."""
    return _h7(s, "shutdown")


def run_c11(s):
    """H16: %1AVMT 11, %1AVMT ?, the off chosen with --off (standby, shutdown or remote), silence confirmed (at most
    60 s), a wake, ready, %1AVMT ? and the owner's look (lit or dark?), 5 s, %1AVMT 10, %1AVMT ?. Restore: %1AVMT 10,
    the projector on, the input found first."""
    orig = prelude(s)
    s.plan.laser = True
    s.pjlink("avmt_off")
    before = parse_avmt(s.pjlink("avmt_q"))
    t_off = OFF_PATHS[s.options["off"]](s)
    if t_off is None or confirm_off(s, t_off) is None:
        s.finding("h16", "the off did not land within %.0f s: not repeated" % OFF_WINDOW_S)
        return orig
    if not back_on(s):
        return orig
    after = parse_avmt(s.pjlink("avmt_q"))
    s.owner("H16: is the picture lit or dark now?")
    s.wait(5.0)
    s.pjlink("avmt_on")
    last = parse_avmt(s.pjlink("avmt_q"))
    s.plan.laser = last != "10"
    s.finding("h16", {"stored_before_off": before, "stored_after_wake": after, "end": last})
    return orig


def run_c12(s):
    """FP G7 (the owner has pointed the projector's PJLink remote IP at this VM): UDP 4352 captured on the VM for
    the whole step; the off chosen with --off, silence confirmed, a wake, ready, one input change (another input,
    3 s, back with read-back), 5 s more. Restore: the projector on, the input found first; the owner sets the remote
    IP back to the controller."""
    orig = prelude(s)
    s.plan.owner_after.append("set the projector's PJLink remote IP back to the controller's address")
    with s.listening() as capture:
        t_off = OFF_PATHS[s.options["off"]](s)
        if t_off is None or confirm_off(s, t_off) is None:
            s.finding("g7", "the off did not land within %.0f s: not repeated" % OFF_WINDOW_S)
            return orig
        if not back_on(s):
            return orig
        s.pjlink("inpt_%s" % other_input(orig))
        s.wait(3.0)
        s.finding("g7_input_back", set_input(s, orig))
        s.wait(5.0)
        s.finding("g7_datagrams", list(capture.items))
    return orig


def run_c13(s):
    """H25, the dress rehearsal, twice: a random gap (5 to 40 s); a fresh %1INPT ? and the off chosen with --off
    (standby or shutdown) once; silence confirmed (two silent %1INPT ? 5 s apart after 5 s, at most 60 s); a random
    gap; a Wake-on-LAN burst and rounds until a port answers; ready; %1INPT <found> with read-back. Each phase timed.
    An off that does not land ends the step, never repeated. Restore: the projector on, the input found first."""
    orig = prelude(s)
    cycles = []
    for number in (1, 2):
        row = {"cycle": number, "gap_before_off_s": round(s.rng.uniform(5.0, 40.0), 1)}
        s.wait(row["gap_before_off_s"])
        t_cmd = s.now()
        t_off = OFF_PATHS[s.options["off"]](s)
        if t_off is None:
            row["off"] = "not sent"
            cycles.append(row)
            break
        t_silent = confirm_off(s, t_off)
        if t_silent is None:
            row["off"] = "still answering %.0f s after the off: not repeated" % OFF_WINDOW_S
            cycles.append(row)
            break
        row["off_to_silence_s"] = round(t_silent - t_cmd, 1)
        row["gap_before_on_s"] = round(s.rng.uniform(5.0, 40.0), 1)
        s.wait(row["gap_before_on_s"])
        t_wake = s.now()
        if not wake(s):
            row["wake"] = "no answer"
            cycles.append(row)
            break
        row["wake_to_answer_s"] = round(s.now() - t_wake, 1)
        if not ready(s):
            row["ready"] = "no answer"
            cycles.append(row)
            break
        s.plan.power_on = False
        row["input"] = restore_input(s, orig)
        row["ready_to_input_s"] = round(s.now() - t_wake, 1)
        cycles.append(row)
        if number == 1:
            s.new_cycle()
    s.finding("h25", cycles)
    return orig


def run_h19(s):
    """H19 (C14, optional; the receiver is switched by the owner): %2IRES ? and %1INPT ?; the owner switches the
    receiver's output away from the projector; %2IRES ? and %1INPT ? every 10 s for 60 s; the owner switches it
    back; 20 s; both again. Restore: the input found first (if the projector moved by itself)."""
    orig = prelude(s)
    rows = [{"t_s": 0, "ires": s.pjlink("ires_q").get("reply"), "input": orig}]
    s.owner("H19: switch the receiver's output away from the projector now, for one minute")
    for _ in range(6):
        s.wait(10.0)
        rows.append({"t_s": round(s.now(), 1), "ires": s.pjlink("ires_q").get("reply"), "input": read_input(s)})
    s.owner("H19: switch the receiver's output back to the projector now")
    s.wait(20.0)
    rows.append({"t_s": round(s.now(), 1), "ires": s.pjlink("ires_q").get("reply"), "input": read_input(s)})
    s.finding("h19", rows)
    return orig


def run_c_end(s):
    """C-end (after WS re-armed the stock device): one %1POWR ? exchange, waiting up to 35 s for the greeting: is
    the hold back?"""
    rec = s.pjlink("powr_q", greeting_s=GREETING_HELD_S)
    s.finding("greeting_ms", rec.get("t_greeting_ms"))


def run_restore(s):
    """The restore of rule 4, in this order, each confirmed by a read: the back key owed; the projector on again (a
    wake when the step may send one and none failed yet, else the owner's remote); the laser on; the input found."""
    s.restoring = True
    plan = s.plan
    done = {}
    try:
        for channel, name in plan.keys:
            if s._writes[name]:
                continue
            if channel == "pjlink":
                done[name] = s.pjlink(name).get("outcome")
            else:
                link = s.k01_open()
                if link is None:
                    done[name] = "4660 does not accept"
                    continue
                try:
                    done[name] = link.send(name).get("outcome")
                finally:
                    link.close()
        if plan.power_on:
            if s._off_written_at is not None and not s._seen_silent_after_off:
                # An off was written and its outcome is not known yet: watch until silence or its window's end,
                # so a projector on its way to standby is not taken for one that stayed on.
                done["off_watched"] = "silent" if confirm_off(s, s._off_written_at) is not None else "answering"
            if still_answering(s):
                plan.power_on = False
                if s.asked_remote:
                    s.owner("the step stopped: do not press the remote's power key now")
            else:
                done["power"] = "on" if back_on(s) else "not answering"
        if plan.laser and "avmt_on" in s.step.lines and still_answering(s):
            s.pjlink("avmt_on")
            if parse_avmt(s.pjlink("avmt_q")) != "10" and s._writes["avmt_on"] < ABSOLUTE_CAP:
                s.pjlink("avmt_on")
            plan.laser = parse_avmt(s.pjlink("avmt_q")) != "10"
            done["laser"] = "on" if not plan.laser else "not confirmed"
        if plan.input and not plan.power_on:
            result = restore_input(s, plan.input)
            done["input"] = result
            if not result.get("landed"):
                s.owner("the input %s is not back: select the receiver's input with the remote" % plan.input)
        if plan.power_on:
            s.owner("the projector is still not answering: switch it on with its remote")
        if plan.laser:
            s.owner("the laser blank is not confirmed off: press any key, or switch the projector off and on")
        for text in plan.owner_after:
            s.owner(text)
    except Exception as error:  # whatever went wrong, the owner is told what is left to do
        done["error"] = "%s: %s" % (type(error).__name__, error)
        s.owner("the restore stopped (%s): check the projector, and use its remote if needed" % error)
    complete = not plan.power_on and not plan.laser and (plan.input is None or done.get("input", {}).get("landed"))
    complete = bool(complete) and "error" not in done
    s.event("restore", done=done, plan=plan.as_dict(), complete=complete)
    return complete


# --- the step list (§11.5's order) -------------------------------------------------------------------------------

_COMPOSER = "Composer, through the Windows session; nothing for the VM"
_A2 = (
    "Composer, through the Windows session. The VM's side of K1, K2, K14 and K16 (listeners that log the probe "
    "driver's connections, lines, FIN times and packets) is the live fake: tools/fakepj.py serve --live --bind "
    "192.0.2.7 --wol-port 8096 (stopped before part B; it holds UDP 4352)"
)
_H7_LINES = ("inpt_q",) + INPUT_SETS

STEPS = (
    Step("A1", "A", "K7: read the stock device", "EC K7", "nothing", "5 min", "read-only", why_not=_COMPOSER),
    Step("A2", "A", "K1-K3, K8, K9, K14-K16 with awol_probe_net", "EC K1-K16", "nothing", "30 min", "probe deleted",
         why_not=_A2),
    Step("A3", "A", "K12, K4-K6, K13 with the tv and projector probes", "EC K4-K13", "nothing", "40 min",
         "probes and scratch rooms deleted", why_not=_COMPOSER),
    Step("B1", "B", "H4 first half: ten %1POWR ? 30 s apart, the stock device armed", "EP H4, FP C1", "nothing",
         "5 min", "read-only", lines=("powr_q",), run=run_b1),
    Step("B2", "B", "K11: three greetings a minute apart, the stock device disarmed", "EC K11", "nothing",
         "2 to 4 min", "the stock device is re-armed at C-end", lines=("powr_q",),
         before="WS clears the stock device's address, IP and MAC properties", run=run_b2),
    Step("B3", "B", "H2, H3, H21 (C1-C14 are tools/fakepj.py conform)", "EP H2, H3, H18, H21; FP C12, C13",
         "nothing", "7 min", "read-only", lines=("powr_q",), frames=("unmatched",), datagrams=("srch",),
         k01_probe=True, listen=True,
         before="tools/fakepj.py conform record --target real covers FP C1-C14 (run it first); the live fake is "
         "stopped (this step listens on UDP 4352). H20 (connections closed without a line) is not run: it breaks "
         "the one-line rule of TCP 4352", run=run_b3),
    Step("C1", "C", "FP G1: the settings key, back, RCNC 9", "FP G1", "the settings screen opens and closes",
         "10 s", "the back key, then the input found first", lines=("inpt_q", "rcnc_settings", "rcnc_back",
         "rcnc_err2") + INPUT_SETS, changes=True, room=True, run=run_c1),
    Step("C2", "C", "FP G6: 4660 frames alone, merged and split", "FP G6", "settings opens and closes", "15 s",
         "k01sU007, then the input found first", lines=("inpt_q",) + INPUT_SETS,
         frames=("key_settings", "settings_back_one_write", "settings_split", "key_back"), changes=True, room=True,
         run=run_c2),
    Step("C3", "C", "FP G2, G3: home, ERR3, the input back; the same input in both classes", "FP G2, G3",
         "the home screen for a few seconds, then the receiver's picture", "15 s", "the input found first",
         lines=("inpt_q", "rcnc_home") + INPUT_SETS + INPUT_SETS_2, changes=True, room=True, run=run_c3),
    Step("C4", "C", "H15, H23, H24: inputs from home, each input, 4660 inputs", "EP H15; v1 H23, H24",
         "the home screen, then each input for about 5 s (no-signal screens), then the receiver's picture",
         "1 min", "the input found first", lines=("inpt_q", "rcnc_home") + INPUT_SETS, frames=K01_INPUTS,
         changes=True, room=True, run=run_c4),
    Step("C5", "C", "FP G4: the laser blank, and a source change while blanked", "FP G4",
         "the picture goes dark for 5 s, twice (the second time with another input's screen)", "30 s",
         "%1AVMT 10, then the input found first", lines=("inpt_q", "avmt_q", "avmt_off", "avmt_on") + INPUT_SETS,
         changes=True, room=True, run=run_c5),
    Step("C6", "C", "FP G5: 4660 k01sA000 once", "FP G5", "nothing expected", "10 s", "-",
         why_not="not run: k01sA000 (key 202) is on decision V23's never-send list, and 08 R1.3 found no effect"),
    Step("C7", "C", "H9: a wake burst while on", "EP H9", "nothing", "15 s", "the input found first (unchanged)",
         lines=("inpt_q",) + INPUT_SETS, wol=True, changes=True, room=True, run=run_c7),
    Step("C8", "C", "H7 (a): the remote's power key, 3 min of ports, the wake", "EP H7, H7a",
         "standby, then the boot", "about 6 min", "the wake (or the remote), then the input found first",
         lines=_H7_LINES, k01_probe=True, wol=True, changes=True, room=True,
         before="the owner holds the projector's remote and presses power when the tool says so",
         after="H8, if C8 or C9 found a dark window: the owner presses power once inside it (the tool never sends "
         "a second Power_Off)", run=run_c8),
    Step("C9", "C", "H7 (b): 4660 Power_Off, 3 min of ports, the wake", "EP H7", "standby, then the boot",
         "about 6 min", "the wake (or the remote), then the input found first", lines=_H7_LINES,
         frames=("power_off",), k01_probe=True, wol=True, changes=True, room=True, run=run_c9),
    Step("C10", "C", "H7 (c): %1POWR 0, 3 min of ports, the wake", "EP H7, H7c",
         "a full shutdown, then a cold boot", "about 8 min", "the wake, or the owner's remote, then the input",
         lines=_H7_LINES + ("powr_off_full",), k01_probe=True, wol=True, changes=True, room=True, run=run_c10),
    Step("C11", "C", "H16: the laser blank across the off", "EP H16", "dark, standby, boot; lit or not",
         "about 4 min", "%1AVMT 10, the projector on, the input found first",
         lines=_H7_LINES + ("avmt_q", "avmt_off", "avmt_on", "powr_off_full"), frames=("power_off",),
         k01_probe=True, wol=True, changes=True, room=True, off=("standby", "shutdown", "remote"), run=run_c11),
    Step("C12", "C", "FP G7: the projector's datagrams, captured on the VM", "FP G7",
         "standby, boot, an input change", "about 5 min",
         "the projector on, the input found first; the owner sets the remote IP back",
         lines=_H7_LINES + ("powr_off_full",), frames=("power_off",), k01_probe=True, listen=True, wol=True,
         changes=True, room=True, off=("standby", "shutdown", "remote"),
         before="the owner points the projector's PJLink remote IP at this VM; the live fake is stopped",
         run=run_c12),
    Step("C13", "C", "H25: the dress rehearsal, twice, random gaps", "v1 H25", "off, boot, the receiver's picture",
         "about 8 min", "ends on: the input found first", lines=_H7_LINES + ("powr_off_full",),
         frames=("power_off",), k01_probe=True, wol=True, changes=True, room=True, off=("standby", "shutdown"),
         run=run_c13),
    Step("C14-H19", "C", "H19 (optional): the receiver's output switched away", "EP H19",
         "the receiver's picture leaves the projector for a minute", "about 2 min", "the input found first",
         lines=("inpt_q", "ires_q") + INPUT_SETS, changes=True, room=True,
         before="the owner can switch the receiver's output", run=run_h19),
    Step("C14-H12", "C", "H12 (optional): Wake-on-LAN off in the menu", "EP H12", "standby and boot, twice",
         "about 15 min", "WOL back on in the menu",
         why_not="composed, not a step of its own: the owner switches WOL off in the menu, the coordinator runs C8 "
         "twice (a failed wake ends in the owner's remote), the owner switches WOL on again"),
    Step("C14-H13", "C", "H13 (optional): PJLink off and on in the menu", "EP H13", "nothing", "about 5 min",
         "PJLink back on in the menu",
         why_not="not a step: B1's exchanges and C9's 4660 probe already show the ports; switching PJLink on again "
         "stops the input notifications until the next reboot (08 R2.4), so the owner decides first"),
    Step("C14-H22", "C", "H22 (optional): the SDR picture-mode command", "v1 H22", "-", "-", "-",
         why_not="not run: the SDR picture-mode frame is on decision V23's never-send list"),
    Step("C-end", "C", "after WS re-armed the stock device: one greeting", "EC K11", "nothing", "1 min", "-",
         lines=("powr_q",), before="WS sets the stock device's three values back", run=run_c_end),
)  # fmt: skip

STEP_BY_ID = types.MappingProxyType({step.id: step for step in STEPS})


def validate_step(step):
    """Rules 1, 3, 5 and 6 for one step's declared lists; Refused otherwise. Opens nothing."""
    for name in step.lines:
        entry = PJLINK.get(name)
        if entry is None:
            raise Refused("step %s names an unknown PJLink line %r" % (step.id, name))
        reason = pjlink_never_send(entry.line)
        if reason:
            raise Refused("step %s: %s: %s" % (step.id, name, reason))
        if not step.changes and (entry.kind != "read" or entry.line not in READ_ONLY_PJLINK or pjlink_acts(entry.line)):
            raise Refused("step %s only reads, but names %s" % (step.id, name))
    for name in step.frames:
        entry = K01.get(name)
        if entry is None:
            raise Refused("step %s names an unknown 4660 frame %r" % (step.id, name))
        reason = k01_never_send(entry.writes)
        if reason:
            raise Refused("step %s: %s: %s" % (step.id, name, reason))
        if not step.changes and (
            entry.kind != "read" or not set(entry.writes) <= READ_ONLY_K01 or k01_acts(entry.writes)
        ):
            raise Refused("step %s only reads, but names %s" % (step.id, name))
    for name in step.datagrams:
        entry = DATAGRAMS.get(name)
        if entry is None or datagram_never_send(entry.line):
            raise Refused("step %s names a datagram that is not the search: %r" % (step.id, name))
    if step.wol and not step.changes:
        raise Refused("step %s only reads, but sends Wake-on-LAN" % step.id)
    if step.part in ("A", "B") and (step.changes or step.wol):
        raise Refused("step %s is in part %s, which only reads" % (step.id, step.part))
    if step.changes and not step.room:
        raise Refused("step %s changes the projector: it needs the room free" % step.id)
    return True


def verify_steps(steps=STEPS):
    for step in steps:
        validate_step(step)
    return True


# --- running a step ----------------------------------------------------------------------------------------------


def announce(step, target, options):
    """The text printed before anything is sent."""
    lines = [
        "Step %s: %s (%s)" % (step.id, step.title, step.checks),
        "  The projector visibly: %s" % step.visible,
        "  For: %s" % step.duration,
        "  Restored by: %s" % step.restore,
    ]
    if step.before:
        lines.append("  Before: %s" % step.before)
    if step.after:
        lines.append("  After: %s" % step.after)
    if options.get("off"):
        lines.append("  The off path: %s" % options["off"])
    lines.append("  It may send, and nothing else:")
    for name in step.lines:
        lines.append("    TCP 4352  %-24s %s" % (esc(PJLINK[name].line), PJLINK[name].note))
    for name in step.frames:
        lines.append("    TCP 4660  %-24s %s" % (" + ".join(esc(w) for w in K01[name].writes), K01[name].note))
    if step.k01_probe:
        lines.append("    TCP 4660  connect and close, no byte")
    for name in step.datagrams:
        lines.append("    UDP 4352  %-24s %s" % (esc(DATAGRAMS[name].line), DATAGRAMS[name].note))
    if step.wol:
        lines.append("    Wake-on-LAN magic packets for %s only" % (target.mac if target else "--mac"))
    if step.listen:
        lines.append("    (listens on UDP 4352 of this VM)")
    lines.append("  Target: %s%s" % (target.host if target else "--host", " (fake)" if target and target.fake else ""))
    return "\n".join(lines)


def run_step(
    step_id,
    target,
    *,
    out,
    room_is_free=False,
    options=None,
    interrupt=None,
    echo=None,
    net=None,
    on_owner=None,
    rng=None,
    lead_s=LEAD_S,
):
    """Run one step against `target` (a Target from make_target). Returns (exit status, the session or None)."""
    options = dict(options or {})
    step = STEP_BY_ID.get(step_id)
    if step is None:
        raise Refused("no step %r (hwcheck.py list)" % step_id)
    if not step.runnable:
        raise Refused("step %s is not run by this tool: %s" % (step.id, step.why_not))
    validate_step(step)
    if step.room and not room_is_free:
        raise Refused("step %s switches the projector or the room: only with --room-is-free" % step.id)
    if step.wol and not target.mac:
        raise Refused("step %s sends Wake-on-LAN: --mac is required" % step.id)
    if step.off:
        if options.get("off") not in step.off:
            raise Refused("step %s needs --off, one of %s" % (step.id, ", ".join(step.off)))
    elif options.get("off"):
        raise Refused("step %s takes no --off" % step.id)
    redactor = Redactor(target.host, target.mac)
    printer = echo or print

    def say(text):
        printer(redactor(text))

    transcript = Transcript(out, step.id, redactor)
    session = Session(
        step,
        target,
        transcript=transcript,
        echo=say,
        net=net,
        interrupt=interrupt,
        on_owner=on_owner,
        rng=rng,
        options=options,
    )
    status = 0
    try:
        text = announce(step, target, options)
        say(text)
        transcript.write(
            {
                "op": "start",
                "tool": "hwcheck",
                "version": 1,
                "step": step.id,
                "fake": target.fake,
                "scale": target.scale,
                "host": target.host,
                "mac": target.mac,
                "options": options,
                "announce": text,
                "started": datetime.datetime.now().isoformat(timespec="seconds"),
            }
        )
        try:
            session.wait(lead_s)
            step.run(session)
        except Interrupted:
            session.interrupted = True
            session.event("interrupted")
        except StepStopped as stop:
            session.event("stopped", reason=str(stop))
            status = 1
        except Refused as refused:
            session.event("refused", reason=str(refused))
            status = 1
        except Exception as error:  # a fault of this tool or the network: stop, and the restore still runs
            session.event("error", reason="%s: %s" % (type(error).__name__, error))
            status = 1
        finally:
            complete = run_restore(session)
        if not complete:
            status = 4
        elif session.interrupted:
            status = 3
        session.event(
            "end",
            status=status,
            findings=dict(session.findings),
            sent=len(session.sent),
            transcript=os.path.basename(transcript.redacted_path),
        )
    finally:
        transcript.close()
    say("Transcripts: %s (raw), %s (redacted)" % (transcript.raw_path, transcript.redacted_path))
    return status, session


# --- the command line --------------------------------------------------------------------------------------------


def _port(text):
    value = int(text)
    if not 0 <= value <= 65535:
        raise argparse.ArgumentTypeError("a port is 0 to 65535")
    return value


def build_parser():
    parser = argparse.ArgumentParser(prog="hwcheck.py", description=__doc__.split("\n\n")[0], allow_abbrev=False)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("list", help="the steps of §11.5", allow_abbrev=False)
    show = sub.add_parser(
        "show", help="one step: what it sends, what the projector does, the restore", allow_abbrev=False
    )
    show.add_argument("step")
    run = sub.add_parser("run", help="run one step", allow_abbrev=False)
    run.add_argument("step")
    run.add_argument("--host", required=True, help="the projector's IPv4 address (with --fake: 127.0.0.1)")
    run.add_argument("--out", required=True, help="the directory for the transcripts (the owner's local/ folder)")
    run.add_argument("--mac", help="the projector's wired MAC: the only one Wake-on-LAN packets carry")
    run.add_argument("--room-is-free", action="store_true", help="part C: the owner said the room is free")
    run.add_argument("--off", choices=("standby", "shutdown", "remote"), help="C11, C12, C13: the off path")
    run.add_argument("--wol-broadcast", help="real runs: where magic packets go (default 255.255.255.255)")
    run.add_argument("--fake", action="store_true", help="the target is a fake projector on loopback")
    run.add_argument("--time-scale", type=float, help="--fake: the fake's time scale")
    run.add_argument("--pjlink-port", type=_port, help="--fake: its TCP 4352")
    run.add_argument("--k01-port", type=_port, help="--fake: its TCP 4660")
    run.add_argument("--udp-port", type=_port, help="--fake: its UDP 4352")
    run.add_argument("--wol-port", type=_port, help="--fake: its Wake-on-LAN port")
    run.add_argument("--listen-port", type=_port, help="--fake: where this tool listens for its datagrams")
    return parser


FAKE_PORT_OPTIONS = {
    "pjlink_port": "pjlink",
    "k01_port": "k01",
    "udp_port": "udp",
    "wol_port": "wol",
    "listen_port": "listen",
}


def cmd_list(out):
    for part, title in (
        ("A", "Part A: the controller only (Composer)"),
        ("B", "Part B: reads the projector only"),
        ("C", "Part C: switches the projector (--room-is-free)"),
    ):
        out(title)
        for step in STEPS:
            if step.part != part:
                continue
            state = step.duration if step.runnable else "not run here"
            out("  %-8s %-64s %s" % (step.id, step.title, state))
    return 0


def cmd_show(step_id, out):
    step = STEP_BY_ID.get(step_id)
    if step is None:
        out("no step %r (hwcheck.py list)" % step_id)
        return 2
    out(announce(step, None, {}))
    if not step.runnable:
        out("  Not run by this tool: %s" % step.why_not)
        return 0
    if step.off:
        out("  --off: one of %s" % ", ".join(step.off))
    flags = []
    if step.room:
        flags.append("--room-is-free")
    if step.wol:
        flags.append("--mac")
    if flags:
        out("  Needs: %s" % " ".join(flags))
    out("  The script:")
    for line in (step.run.__doc__ or "").split("\n"):
        out("    %s" % line.strip())
    out("  Afterwards, the restore: %s" % " ".join(run_restore.__doc__.split(":", 1)[1].split()))
    return 0


def main(argv=None, *, echo=None, interrupt=None, net=None, on_owner=None):
    echo = echo or (lambda text: print(text, flush=True))
    parser = build_parser()
    try:
        args = parser.parse_args(argv)
    except SystemExit as exit_:
        return int(exit_.code or 0) if exit_.code not in (None, 0) else 0
    if args.command == "list":
        return cmd_list(echo)
    if args.command == "show":
        return cmd_show(args.step, echo)
    ports = {key: getattr(args, attr) for attr, key in FAKE_PORT_OPTIONS.items() if getattr(args, attr) is not None}
    try:
        target = make_target(
            args.host,
            fake=args.fake,
            mac=args.mac,
            scale=args.time_scale,
            ports=ports or None,
            wol_broadcast=args.wol_broadcast,
        )
        check_out_dir(args.out)
    except Refused as refused:
        echo("refused: %s" % refused)
        return 1
    own_interrupt = interrupt is None
    interrupt = interrupt or threading.Event()
    previous = {}
    if own_interrupt and threading.current_thread() is threading.main_thread():

        def handler(signum, frame):
            if not interrupt.is_set():
                echo("interrupted (signal %d): the step stops and its restore runs" % signum)
            else:
                echo("the restore is running and ends by itself; it is not interrupted")
            interrupt.set()

        for signum in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            previous[signum] = signal.signal(signum, handler)
    try:
        status, _ = run_step(
            args.step,
            target,
            out=args.out,
            room_is_free=args.room_is_free,
            options={"off": args.off} if args.off else {},
            interrupt=interrupt,
            echo=echo,
            net=net,
            on_owner=on_owner,
        )
        return status
    except Refused as refused:
        echo("refused: %s" % refused)
        return 1
    finally:
        for signum, old in previous.items():
            signal.signal(signum, old)


verify_tables()
verify_steps()

if __name__ == "__main__":
    sys.exit(main())
