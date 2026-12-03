"""What the conformance script may send to a real projector, and the guards around it (§8.1).

docs/fake-projector-design.md §8 runs the same read-only probes against the fake and the house's
projector. This module is the part to review before such a run: everything that keeps it read-only,
one at a time, short and private is here, and tools/fakepj/conformance.py goes through it for every
exchange.

1. A closed allow-list, not a deny-list. PJLINK_SCRIPTS lists, byte for byte, the writes of every TCP
   4352 connection the probes of §8.2 make; SEARCH_DATAGRAMS the one UDP datagram (C12's unicast
   search); K01_FRAMES the 4660 frames, each with the check that recorded it (R1, H1 ...). Anything
   else is refused (Refused) before a socket for it exists, and the tables themselves are checked
   when this module loads (verify_tables) against what the firmware acts on (docs/research/
   08-firmware-reread.md R2): every PJLink line starts with its only `%` (with a password set, a line
   with no `%` kills the PJLink server thread, R2.1); a command with a set form is exactly `%cCMD ?`
   (POWR acts on a line's last character, INPT and AVMT on 9 characters, R2.2); never SVOL or MVOL
   (SVOL turns the volume down on anything but `1`, `?` included); no 4660 frame without a recorded
   source or with the shape of a §3.2 command; no Wake-on-LAN packet anywhere.
2. Conduct on TCP 4352 (CLAUDE.md, "The projector serves the house while you test"): one
   connection at a time across every channel (Guard), at least MIN_PACE_S between two exchanges, no
   new exchange once the budget in seconds or in exchanges is spent. A connection carries one line,
   except the two probes whose point is a second line (C10 after the reply, C11 in the same write).
3. TCP 4660: the 4660 status queries' frames are unknown (§3.4), so K01_FRAMES is empty and nothing is
   sent there; C13 only connects, watches and closes until a frame joins with its source.
4. UDP: only SEARCH_DATAGRAMS, to UDP 4352, never broadcast; there is no Wake-on-LAN code here or in
   the script, and a magic packet is refused on every channel.
5. Addresses: a real target is an IPv4 literal (no name, so no DNS packet) on a private network, and
   never loopback, unspecified, multicast, reserved or broadcast (check_real_host). Locally the script
   binds one address, the one routed to the target (127.0.0.1 for the fake), never the wildcard
   (check_bind_address).
6. Privacy: Redactor turns the projector's address into 10.0.2.160, every MAC into the documentation
   MAC 00:00:5e:00:53:01 in the letter case it arrived in (that case is itself a finding), and a NAME
   other than AWOL into <name>; assert_clean refuses to write text that still holds the address or a
   MAC; check_out_path accepts only the path the caller names, and inside the repository only under
   build/ (gitignored).

Standard library only; safe under python3 -I.
"""

import contextlib
import errno
import ipaddress
import os
import re
import threading
import time
import types

PJLINK_PORT = 4352
K01_PORT = 4660
SEARCH_PORT = 4352
PORTS = types.MappingProxyType({"pjlink": PJLINK_PORT, "k01": K01_PORT, "udp": SEARCH_PORT})

# Limits of a run against a real projector (the CLI cannot go past them).
MIN_PACE_S = 0.25  # §8.1's default --pace-ms; a real run can only lengthen it
MAX_BUDGET_S = 300.0  # no new exchange after --budget seconds; --budget cannot exceed this
MAX_GREETING_WAIT_S = 60.0  # a held PJLink thread lets go after 30 s on the unit (00)
MAX_EXCHANGES = 48  # the whole plan is 35 exchanges

PLACEHOLDER_HOST = "10.0.2.160"
PLACEHOLDER_VM = "192.0.2.7"  # this VM, the local end of a real run
PLACEHOLDER_MAC = "00:00:5e:00:53:01"  # the n-th distinct MAC of a run ends in n (two digits, hex)
PLACEHOLDER_NAME = "<name>"
DEFAULT_NAME = "AWOL"  # ST5: the firmware's default name stays as it is

# §8.2, byte for byte: the writes of one TCP 4352 connection, in order, and the probe that makes it.
# A connection writes exactly one of these and nothing else. C10's second line goes out only after
# the first reply; C11's two lines go out in one write. Nothing here can change the projector: every
# line is a query (`?`) or a line the firmware has no command for (C8, C9).
PJLINK_SCRIPTS = types.MappingProxyType(
    {
        (b"%1POWR ?\r",): "C2",
        (b"%1NAME ?\r",): "C3",
        (b"%1INF1 ?\r",): "C3",
        (b"%1INF2 ?\r",): "C3",
        (b"%1INFO ?\r",): "C3",
        (b"%1CLSS ?\r",): "C3",
        (b"%2SVER ?\r",): "C3",
        (b"%2POWR ?\r",): "C4",
        (b"%2NAME ?\r",): "C4",
        (b"%2CLSS ?\r",): "C4",
        (b"%2INF2 ?\r",): "C4",
        (b"%1INPT ?\r",): "C5",
        (b"%2INPT ?\r",): "C5",
        (b"%1INST ?\r",): "C5",
        (b"%2INST ?\r",): "C5",
        (b"%1AVMT ?\r",): "C6",
        (b"%2IRES ?\r",): "C7",
        (b"%2RRES ?\r",): "C7",
        (b"%1LAMP ?\r",): "C8",
        (b"%1ERST ?\r",): "C8",
        (b"%2FILT ?\r",): "C8",
        (b"%2SNUM ?\r",): "C8",
        (b"%2FREZ ?\r",): "C8",
        (b"%2INNM ?31\r",): "C8",
        (b"%2RLMP ?\r",): "C8",
        (b"%1ZZZZ ?\r",): "C8",
        (b"%1name ?\r",): "C9",
        (b"%1NAME?\r",): "C9",
        (b"%9NAME ?\r",): "C9",
        # §8.2's C9 also names `#1NAME ?` and `PJLINK 2`: lines with no `%`, which kill the PJLink server
        # thread when a password is set (08 R2.1, "the design must not send such a line to the unit"). wire
        # sends a line as soon as the greeting is in, so no check could see `PJLINK 1` in time: they are left
        # out. 08 R2.1 settles what they would have shown (no `%`: closed with no reply).
        (b"%1NAME ?\n",): "C9",
        (b"%1NAME ?\r\n",): "C9",
        (b"%1POWR ?\r", b"%1NAME ?\r"): "C10",
        (b"%1NAME ?\r%1INF1 ?\r",): "C11",
    }
)

# §8.2 C12: the one datagram, to UDP 4352 of the projector's own address (never a broadcast).
SEARCH_DATAGRAMS = types.MappingProxyType({b"%2SRCH\r": "C12"})

# TCP 4660 frames that may be sent, each with the check that recorded it (R1 or H1, §3.4, §8.4).
# Empty: no query frame has a recorded source, so nothing is sent to 4660 (C13 only watches).
K01_FRAMES = types.MappingProxyType({})

# A source names the research round or hardware check that recorded the frame (§8.4, EC §9).
SOURCE_RE = re.compile(r"^(R[1-3]|H([1-9]|1[0-9]|20))\b")

# PJLink commands with a set form (the specification's and the firmware's RCNC): an allowed line that
# names one of them, in any case (pjlink.command_case), is exactly `%cCMD ?`, eight characters ending in
# `?` (08 R2.2: POWR acts on the line's last character, INPT and AVMT on any 9-character line).
SETTABLE = frozenset({b"POWR", b"INPT", b"AVMT", b"FREZ", b"RCNC", b"ERST", b"FILT", b"LAMP"})
# Never sent at all: SVOL turns the volume down on anything but `1`, `?` included (08 R2.2); MVOL alike.
NEVER = frozenset({b"SVOL", b"MVOL"})

# The shapes of §3.2's 4660 command rows: never sendable, whatever source a table entry claims.
K01_COMMAND_RE = re.compile(
    rb"^k01s(`000|A00[01]|B0(14|24|34|01|0A)|U00[0-9]|P[0-9]{3}|Q00[01]|M@..|\\[0-9]{3}|][0-9]{3})"
)

LINE_RE = re.compile(rb"[^\r\n]*(?:\r\n|\r|\n)")


class Refused(Exception):
    """A line, datagram, frame, address, option or path the script will not use."""


class BudgetSpent(Exception):
    """No new exchange starts: the budget in seconds or in exchanges is spent."""


# --- the allow-list ------------------------------------------------------------------------------


def split_lines(data):
    """The lines of one write, each with its own end (CR, LF or CR LF); None when bytes trail."""
    lines = LINE_RE.findall(data)
    return lines if b"".join(lines) == data else None


def is_magic_packet(data):
    """Six FF bytes followed by any six bytes sixteen times, anywhere in data (03 §10.1)."""
    data = bytes(data)
    start = data.find(b"\xff" * 6)
    while start != -1:
        body = data[start + 6 : start + 6 + 96]
        if len(body) == 96 and body == body[:6] * 16:
            return True
        start = data.find(b"\xff" * 6, start + 1)
    return False


def _line_problem(line):
    """Why one PJLink line could act or is not a plain line; None when it is a read-only line."""
    body = line.rstrip(b"\r\n")
    if any(b < 0x20 or b > 0x7E for b in body):
        return "a byte outside printable ASCII"
    if not body.startswith(b"%") or body.count(b"%") != 1:
        return "not one `%` at its start (with a password set, a line with no `%` kills the server, 08 R2.1)"
    command = body[2:6].upper()
    if command in NEVER:
        return "%s acts on any parameter (08 R2.2)" % command.decode("ascii")
    if command in SETTABLE and (len(body) != 8 or not body.endswith(b"?")):
        return "%s that is not exactly a query `%%cCMD ?` (08 R2.2)" % command.decode("ascii")
    return None


def verify_tables(pjlink=None, search=None, k01=None):
    """Raise Refused when a table could send something that acts; run on the module's own at load."""
    pjlink = PJLINK_SCRIPTS if pjlink is None else pjlink
    search = SEARCH_DATAGRAMS if search is None else search
    k01 = K01_FRAMES if k01 is None else k01
    if len(pjlink) + len(search) + len(k01) > MAX_EXCHANGES:
        raise Refused("the allow-list is longer than a run may be")
    for script, probe in pjlink.items():
        if not isinstance(script, tuple) or not 1 <= len(script) <= 2 or not all(isinstance(w, bytes) for w in script):
            raise Refused("PJLink script %r (%s): one or two writes of bytes" % (script, probe))
        lines = [split_lines(w) for w in script]
        if any(not ls for ls in lines):
            raise Refused("PJLink script %r (%s): every write ends its last line" % (script, probe))
        count = sum(len(ls) for ls in lines)
        if count > 2 or (count == 2 and probe not in ("C10", "C11")):
            raise Refused("PJLink script %r (%s): one line a connection (only C10 and C11 send two)" % (script, probe))
        for ls in lines:
            for line in ls:
                problem = _line_problem(line)
                if problem:
                    raise Refused("PJLink line %r (%s): %s" % (line, probe, problem))
        if any(is_magic_packet(w) for w in script):
            raise Refused("PJLink script %r (%s): a magic packet" % (script, probe))
    for datagram, probe in search.items():
        if not re.fullmatch(rb"%2SRCH\r?", datagram):
            raise Refused("datagram %r (%s): only the PJLink search is sent over UDP" % (datagram, probe))
    for frame, source in k01.items():
        if not isinstance(frame, bytes) or not frame:
            raise Refused("4660 frame %r: bytes" % (frame,))
        if not isinstance(source, str) or not SOURCE_RE.match(source):
            raise Refused("4660 frame %r: no recorded source (R1, H1 ...), so it is not sent" % frame)
        if K01_COMMAND_RE.match(frame) or is_magic_packet(frame):
            raise Refused("4660 frame %r: the shape of a 4660 command (§3.2), never sent" % frame)


def check_pjlink(writes):
    """The probe a TCP 4352 connection's writes belong to; Refused unless they are on the list."""
    writes = tuple(writes)
    if not all(isinstance(w, bytes) for w in writes):
        raise Refused("TCP 4352: writes must be bytes")
    probe = PJLINK_SCRIPTS.get(writes)
    if probe is None:
        raise Refused("TCP 4352: %r is not on the read-only allow-list (§8.2)" % (writes,))
    verify_tables(pjlink={writes: probe}, search={}, k01={})
    return probe


def check_search(port, data):
    """The probe a UDP datagram belongs to; Refused unless it is the search, to UDP 4352."""
    if port != SEARCH_PORT:
        raise Refused("UDP: only port %d is used (not %r)" % (SEARCH_PORT, port))
    if not isinstance(data, bytes) or data not in SEARCH_DATAGRAMS or is_magic_packet(data):
        raise Refused("UDP: %r is not on the read-only allow-list (§8.2)" % (data,))
    return SEARCH_DATAGRAMS[data]


def check_k01(writes):
    """Refused unless every 4660 write is a frame of K01_FRAMES with a recorded source."""
    writes = tuple(writes)
    for frame in writes:
        if not isinstance(frame, bytes) or frame not in K01_FRAMES:
            raise Refused("TCP 4660: %r is not on the allow-list (no 4660 frame has a recorded source yet)" % (frame,))
        verify_tables(pjlink={}, search={}, k01={frame: K01_FRAMES[frame]})


def k01_source(frame):
    """The recorded source of a 4660 frame on the allow-list, or None (then it is not sent)."""
    source = K01_FRAMES.get(frame)
    if not isinstance(source, str) or not SOURCE_RE.match(source):
        return None
    try:
        check_k01((frame,))
    except Refused:
        return None
    return source


def check_exchange(channel, port, writes):
    """Refused unless this exchange, on this channel and port, is on the allow-list."""
    writes = tuple(writes)
    if any(is_magic_packet(w) for w in writes if isinstance(w, (bytes, bytearray))):
        raise Refused("a Wake-on-LAN magic packet is never sent")
    if channel not in PORTS:
        raise Refused("channel %r: only pjlink, k01 and udp" % (channel,))
    if port != PORTS[channel]:
        raise Refused("%s: port %r (only %d)" % (channel, port, PORTS[channel]))
    if channel == "pjlink":
        if not writes:
            raise Refused("TCP 4352: a connection that sends nothing holds the projector's one thread (PJ3)")
        check_pjlink(writes)
    elif channel == "udp":
        if len(writes) != 1:
            raise Refused("UDP: one datagram per exchange")
        check_search(port, writes[0])
    else:
        check_k01(writes)


# --- addresses, options and paths ---------------------------------------------------------------


def check_real_host(text):
    """The normalised IPv4 literal of a real target; Refused for anything that is not one."""
    if not isinstance(text, str) or not text:
        raise Refused("--target real needs --host with the projector's address")
    try:
        address = ipaddress.IPv4Address(text)
    except ValueError:
        raise Refused("--host %r: an IPv4 address, written out (a name would need a DNS lookup)" % text) from None
    if address.is_loopback:
        raise Refused("--host %s is loopback: --target real is for the projector, --target fake for the fake" % text)
    if (
        address.is_unspecified
        or address.is_multicast
        or address.is_reserved
        or address == ipaddress.IPv4Address("255.255.255.255")
    ):
        raise Refused("--host %s is not one device's address" % text)
    if not address.is_private:
        raise Refused("--host %s is not on a local network" % text)
    return str(address)


def check_bind_address(address):
    """The normalised local IPv4 address a socket may bind: one interface's, never the wildcard ('' or
    0.0.0.0, which would also take what reaches every other interface), a multicast or broadcast address."""
    try:
        parsed = ipaddress.IPv4Address(address)
    except (TypeError, ValueError):
        raise Refused("bind %r: one local IPv4 address, never the wildcard" % (address,)) from None
    if parsed.is_unspecified or parsed.is_multicast or parsed == ipaddress.IPv4Address("255.255.255.255"):
        raise Refused("bind %s: one local IPv4 address, never the wildcard" % parsed)
    return str(parsed)


def check_real_options(pace_s, budget_s, greeting_wait_s):
    """Refused when a real run's options would go past the limits above."""
    if pace_s < MIN_PACE_S:
        raise Refused("--pace-ms against a real projector is at least %d" % int(MIN_PACE_S * 1000))
    if not 0 < budget_s <= MAX_BUDGET_S:
        raise Refused("--budget against a real projector is more than 0 and at most %d s" % MAX_BUDGET_S)
    if not 0 < greeting_wait_s <= MAX_GREETING_WAIT_S:
        raise Refused("--greeting-wait against a real projector is more than 0 and at most %d s" % MAX_GREETING_WAIT_S)


def check_out_path(path, root):
    """The absolute path to write; inside the repository root only under build/ (gitignored)."""
    if not isinstance(path, str) or not path or path.endswith(os.sep):
        raise Refused("name the file to write (--out PATH)")
    target = os.path.abspath(path)
    real_parent = os.path.realpath(os.path.dirname(target))
    real_target = os.path.join(real_parent, os.path.basename(target))
    if os.path.isdir(real_target):
        raise Refused("%s is a directory: name the file to write" % path)
    root = os.path.realpath(root)
    build = os.path.join(root, "build")
    inside = os.path.commonpath([root, real_target]) == root
    if inside and os.path.commonpath([build, real_target]) != build:
        raise Refused("%s is inside the repository but not under build/ (gitignored)" % path)
    return real_target


# --- one at a time, paced, within a budget ------------------------------------------------------


class Guard:
    """Admits one exchange at a time: on the allow-list, paced, while the budget lasts.

    exchange() is a context manager around one connection or datagram: it checks the exchange
    (Refused), refuses a second one while one is open, starts nothing once budget_s seconds have
    passed since the first exchange or max_exchanges have run (BudgetSpent), and sleeps until pace_s
    after the end of the previous exchange.
    """

    def __init__(self, *, pace_s, budget_s, max_exchanges, clock=time.monotonic, sleep=time.sleep):
        if max_exchanges > MAX_EXCHANGES:
            raise Refused("at most %d exchanges in one run" % MAX_EXCHANGES)
        self.pace_s = max(0.0, float(pace_s))
        self.budget_s = float(budget_s)
        self.max_exchanges = int(max_exchanges)
        self.clock = clock
        self.sleep = sleep
        self.started = None
        self.last_end = None
        self.count = 0
        self.open = 0
        self._lock = threading.Lock()

    def _admit(self, now):
        if self.count >= self.max_exchanges:
            raise BudgetSpent("exchanges: %d run, the budget is %d" % (self.count, self.max_exchanges))
        if now - self.started >= self.budget_s:
            raise BudgetSpent("seconds: %.1f s passed, the budget is %.1f s" % (now - self.started, self.budget_s))

    @contextlib.contextmanager
    def exchange(self, channel, port, writes):
        check_exchange(channel, port, writes)
        if not self._lock.acquire(blocking=False):
            raise Refused("an exchange is already open: never two at once")
        admitted = False
        try:
            now = self.clock()
            if self.started is None:
                self.started = now
            self._admit(now)
            if self.last_end is not None and self.last_end + self.pace_s > now:
                self.sleep(self.last_end + self.pace_s - now)
                self._admit(self.clock())
            self.count += 1
            self.open += 1
            admitted = True
            yield self.count
        finally:
            if admitted:
                self.open -= 1
                self.last_end = self.clock()
            self._lock.release()


# --- privacy -------------------------------------------------------------------------------------

_HEX = "0-9A-Fa-f"
MAC_RE = re.compile(r"(?<![%s])[%s]{2}([:-])[%s]{2}(?:\1[%s]{2}){4}(?![%s])" % ((_HEX,) * 5))
NAME_RE = re.compile(r"(?i)(NAME=)([^\r\n]*)")
ERROR_RE = re.compile(r"ERR[0-9A]$")


def _hex12(mac):
    return re.sub(r"[^0-9A-Fa-f]", "", mac).lower()


def letter_case(text):
    """upper, lower, mixed, or none (no letter at all) for the hex letters of text."""
    letters = [c for c in text if c.isalpha()]
    if not letters:
        return "none"
    if all(c.isupper() for c in letters):
        return "upper"
    if all(c.islower() for c in letters):
        return "lower"
    return "mixed"


class Redactor:
    """Replaces the projector's address, every MAC and a name in text a run writes.

    host: the real target's address (None for the fake, whose address is loopback). MACs: the n-th
    distinct MAC seen becomes 00:00:5e:00:53:0n, with the original's separator and letter case (upper
    or lower; mixed keeps the case of the majority; none, a MAC with no letter, writes lower case and
    says so in mac_case). A NAME= value other than AWOL or an error code becomes <name>.
    """

    def __init__(self, host=None):
        self.host = host
        self._host_re = re.compile(r"(?<![0-9.])%s(?![0-9])" % re.escape(host)) if host else None
        self.macs = {}  # 12 lower-case hex digits -> its placeholder's 12 hex digits
        self.mac_case = None  # of the first MAC seen
        self.addresses = []  # (compiled pattern, placeholder): other local addresses kept out (add_address)

    def add_address(self, address, placeholder):
        """Also replace this address (this VM's own, for one) by placeholder; loopback needs no hiding."""
        if address and not ipaddress.IPv4Address(address).is_loopback and address != placeholder:
            self.addresses.append((re.compile(r"(?<![0-9.])%s(?![0-9])" % re.escape(address)), placeholder))

    def _placeholder(self, hex12):
        if hex12 not in self.macs:
            self.macs[hex12] = "00005e0053%02x" % min(len(self.macs) + 1, 0xFF)
        return self.macs[hex12]

    def _mac(self, match):
        original = match.group(0)
        if self.mac_case is None:
            self.mac_case = letter_case(original)
        digits = self._placeholder(_hex12(original))
        letters = [c for c in original if c.isalpha()]
        if letters and sum(c.isupper() for c in letters) * 2 > len(letters):
            digits = digits.upper()
        return match.group(1).join(digits[i : i + 2] for i in range(0, 12, 2))

    def text(self, text):
        """text (str) with the address, every MAC and a name replaced."""
        if text is None:
            return None
        text = MAC_RE.sub(self._mac, text)
        for hex12, digits in self.macs.items():
            bare = re.compile(r"(?<![%s])(%s)(?![%s])" % (_HEX, hex12, _HEX), re.IGNORECASE)
            text = bare.sub(lambda m, d=digits: d.upper() if letter_case(m.group(1)) == "upper" else d, text)
        if self._host_re is not None:
            text = self._host_re.sub(PLACEHOLDER_HOST, text)
        for pattern, placeholder in self.addresses:
            text = pattern.sub(placeholder, text)
        return NAME_RE.sub(self._name, text)

    @staticmethod
    def _name(match):
        value = match.group(2)
        if value in ("", DEFAULT_NAME, PLACEHOLDER_NAME) or ERROR_RE.match(value):
            return match.group(0)
        return match.group(1) + PLACEHOLDER_NAME

    def data(self, data):
        """Bytes (or None) redacted, as escaped text (§6.4)."""
        if data is None:
            return None
        return escape(self.text(bytes(data).decode("latin-1")).encode("latin-1"))

    def note(self, text):
        """Free text (an error, a remark) with the address and MACs replaced."""
        return None if text is None else self.text(str(text))

    def assert_clean(self, text):
        """Refused when text still holds the target's address, a MAC other than the placeholders this run gave
        out, or a MAC this run saw in any form (bare, dashes, colons)."""
        if self.host and self._host_re.search(text):
            raise Refused("refusing to write: the projector's address is still in the transcript")
        if any(pattern.search(text) for pattern, _ in self.addresses):
            raise Refused("refusing to write: this VM's address is in the transcript")
        placeholders = {_hex12(PLACEHOLDER_MAC)} | set(self.macs.values())
        for match in MAC_RE.finditer(text):
            if _hex12(match.group(0)) not in placeholders:
                raise Refused("refusing to write: a MAC that is not this run's placeholder is in the transcript")
        for hex12, digits in self.macs.items():
            if hex12 == digits:
                continue
            pattern = "[:-]?".join(hex12[i : i + 2] for i in range(0, 12, 2))
            if re.search(r"(?<![%s])%s(?![%s])" % (_HEX, pattern, _HEX), text, re.IGNORECASE):
                raise Refused("refusing to write: a MAC is still in the transcript")


def escape(data):
    """Bytes as text, as log.escape writes them: printable ASCII, \\r, \\n, \\\\ for a backslash, else \\xNN."""
    out = []
    for byte in bytes(data):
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


def unescape(text):
    """The bytes escaped text stands for (escape's inverse, lenient: a broken escape is kept as it is)."""
    if text is None:
        return None
    out = bytearray()
    i = 0
    simple = {"r": 0x0D, "n": 0x0A, "t": 0x09, "\\": 0x5C, "0": 0x00}
    while i < len(text):
        char = text[i]
        if char == "\\" and i + 1 < len(text):
            nxt = text[i + 1]
            if nxt == "x" and re.fullmatch(r"[0-9A-Fa-f]{2}", text[i + 2 : i + 4]):
                out.append(int(text[i + 2 : i + 4], 16))
                i += 4
                continue
            if nxt in simple:
                out.append(simple[nxt])
                i += 2
                continue
        out.extend(char.encode("latin-1", "replace"))
        i += 1
    return bytes(out)


def errno_name(error):
    """A short name for an OSError, with no address in it."""
    code = getattr(error, "errno", None)
    if code in errno.errorcode:
        return errno.errorcode[code]
    return type(error).__name__


verify_tables()
