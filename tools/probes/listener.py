#!/usr/bin/env python3
"""The VM-side listener of the Composer probes' checks K1, K2, K3g, K9 (a to c), K14 and K16
(tools/probes/README.md, "The VM listener"; docs/v1-design.md §11.5). The probes on the controller aim at it
through their network binding 6001.

  listener.py serve --bind ADDRESS --log-dir DIR [--controller ADDRESS] [--idle SECONDS]
                    [--pjlink-port 4352] [--k01-port 4660] [--refused-port 4361] [--silent-port 4362]
                    [--late-port 4363] [--late-greeting SECONDS] [--search-port 4352] [--wol-port 8096]
  listener.py send-k9 --to ADDRESS [--port 4352] [--gap SECONDS]

serve listens until Ctrl-C (or SIGTERM), then closes every socket and logs a count per port:
  TCP 4352 (pjlink)  on accept, sends AWOL-PROBE-LISTENER + CR (the marker the probes check before writing); answers
                     every line it reads (ended by CR or LF; empty lines skipped) with AWOL-PROBE-REPLY <n> + CR, n
                     counting that connection's lines; never closes first
  TCP 4660 (k01)     accepts and logs; sends nothing; never closes first (K1's connection to it, and K3g's one-shot
                     NetConnect, which writes nothing: the listener sees an accept and a FIN and no line)
  TCP 4361 (refused) nothing listens there: checked once at start (a connect from this VM must be refused)
  TCP 4362 (silent)  listening with backlog 0 and its accept queue kept full by one connection the listener opens to
                     itself and never accepts, so Linux drops new SYNs and a client's connect gets no answer (the fake
                     projector's technique, docs/fake-projector-design.md §0 item 3). Nothing waits for the filler's
                     handshake: it is followed on every round of the loop, dropped when another connection took the
                     queue's one place first (the queue is full, which is all that is needed) and started again when
                     its SYN was lost. At start one check: a connect from this VM must time out.
  TCP 4363 (late)    K14's Close from a timer (#55): accepts and stays silent, so the client's read waits with
                     nothing read; a FIN or reset from the client is logged with its delays and the socket kept (not
                     read from after a FIN); --late-greeting seconds (6) after the accept it sends the greeting line
                     once and records how the client's stack answers it, read each round of the loop (50 ms):
                     "acked" (SIOCOUTQ: nothing of it left unacknowledged, so the client's socket is still open),
                     "reset" (TCP_INFO's state is TCP_CLOSE, or a recv raised ECONNRESET: the socket is gone) or
                     "no answer" within 2 s; then it closes its side
  UDP 4352 (search)  logs each datagram, its source and, where the kernel says it (IP_PKTINFO), its destination;
                     answers nothing
  UDP 8096 (wol)     the same, and recognises a Wake-on-LAN magic packet (six FF bytes, then one MAC sixteen times),
                     whose MAC it prints with only its last two octets
A connection idle for --idle seconds (120) is closed and logged as such.

What it logs, one line per event, as "<UTC time to the ms> <proto>/<port> <connection> <event> <details>": every
accept; every recv() on its own line (two writes a second apart show as two reads, a merged pair as one); every line
and reply; the peer's FIN or reset with the delay since the accept, since the listener's last send and since the
last byte received; every datagram. The terminal and DIR/probe-listener-<time>-<pid>.log get the lines as they are;
DIR/probe-listener-<time>-<pid>-redacted.log gets them with every address replaced by a placeholder (--bind by
192.0.2.7, --controller by 10.0.2.10, any other by 198.51.100.<n>), ready for a public issue. Both files are created
0600 and never overwritten; DIR (the owner's private local/ in practice) is made 0700 when missing. MAC-like text is
cut to its last two octets everywhere.

Addresses: every TCP listener binds the one address --bind gives (this VM's own LAN address in a real run, 127.0.0.1
in tests); '' and 0.0.0.0 are refused. Only the two UDP listeners bind the wildcard, and only when --bind is not
loopback, because they must hear broadcasts (search_listen_address, wol_listen_address); with a loopback --bind they
bind 127.0.0.1.

Safety: it only listens, answers on its own TCP 4352 and greets once on its own TCP 4363 (only connections made to
it). It refuses to start when anything holds one of its ports (tools/fakepj.py serve --live holds TCP 4352 and 4660
and UDP 4352 and 8096: never run both) and says which.
send-k9 is the only thing that sends unprompted: two datagrams, two seconds apart, %2LKUP=00:00:5E:00:53:01 + CR and
then %2ACKN=00:00:5E:00:53:01 with no terminator (the documentation MAC, upper case as the projector writes it,
docs/research/08-firmware-reread.md R2.4), from an ephemeral port, to the address --to names, which must be a private
IPv4 address, and only to port 4352 (another --port only for a loopback --to: the tests).

Python 3 standard library only; safe under python3 -I. Exit codes: 0 done (or stopped by Ctrl-C), 1 refused (a port
taken, an address refused, the silent check failed), 2 usage.
"""

import argparse
import datetime
import errno
import fcntl
import ipaddress
import os
import re
import select
import selectors
import signal
import socket
import struct
import sys
import termios
import threading
import time

GREETING = b"AWOL-PROBE-LISTENER\r"
REPLY = b"AWOL-PROBE-REPLY %d\r"
K9_DATAGRAMS = (b"%2LKUP=00:00:5E:00:53:01\r", b"%2ACKN=00:00:5E:00:53:01")
K9_PORT = 4352
DEFAULT_PORTS = {
    "pjlink": 4352,
    "k01": 4660,
    "refused": 4361,
    "silent": 4362,
    "late": 4363,
    "search": 4352,
    "wol": 8096,
}
TCP_KINDS = ("pjlink", "k01", "refused", "silent", "late")
UDP_KINDS = ("search", "wol")
IDLE_S = 120.0
LATE_GREETING_S = 6.0  # the late port's greeting, after the accept: past K14's Close at 3 s and its FIN
LATE_ANSWER_S = 2.0  # how long the late port waits for the client's stack to answer its greeting
TCP_CLOSE = 7  # Linux's TCP_CLOSE in TCP_INFO's tcpi_state: the socket was reset
TICK_S = 0.05
REFUSED_CHECK_S = 1.0
FILLER_FIRST_WAIT_S = 0.002  # a look, not a wait: on the VM's own address the handshake is all but immediate
FILLER_RETRY_S = 0.5  # a filler still connecting this long lost its SYN: start another
SILENT_FILLER_S = 0.5  # the start-up check may wait this long for the filler, once
SILENT_CHECK_S = 0.3  # and a connect to the full queue must time out within this
TEXT_MAX = 200  # bytes of a payload a line shows
LOOPBACK = "127.0.0.1"
WILDCARD = "0.0.0.0"
VM_PLACEHOLDER = "192.0.2.7"
CONTROLLER_PLACEHOLDER = "10.0.2.10"
OTHER_PLACEHOLDER = "198.51.100.%d"
# Placeholders and documentation ranges the redacted copy leaves as they are (docs/scaffold-design.md §2.2).
# 0.0.0.0/8 and 224.0.0.0/3 (multicast, reserved, broadcast) are never a host on a LAN.
KEPT = ("10.0.2.10", "10.0.2.160", "10.0.2.161", "10.0.2.162", "10.0.2.170", "10.0.2.255")
KEPT_NETWORKS = tuple(
    ipaddress.IPv4Network(n) for n in ("192.0.2.0/24", "198.51.100.0/24", "203.0.113.0/24", "0.0.0.0/8", "224.0.0.0/3")
)
FAKE_HINT = "tools/fakepj.py serve --live holds TCP 4352 and 4660 and UDP 4352 and 8096; never run both"


class ListenerError(Exception):
    """A refusal for the user: printed to stderr, exit 1."""


# Addresses ------------------------------------------------------------------------------------------------------------


def ipv4(text, what):
    """The IPv4 address `text` names, as text; ListenerError for anything else (a host name included)."""
    try:
        return str(ipaddress.IPv4Address(str(text).strip()))
    except ValueError:
        raise ListenerError("%s must be an IPv4 address, not %r" % (what, text)) from None


def tcp_bind_address(text):
    """The one address every TCP listener binds: never the wildcard."""
    if text is None or str(text).strip() in ("", WILDCARD):
        raise ListenerError(
            "refusing to bind every interface (%r): --bind takes this VM's own LAN address (127.0.0.1 in tests)" % text
        )
    address = ipaddress.IPv4Address(ipv4(text, "--bind"))
    if address.is_multicast or address == ipaddress.IPv4Address("255.255.255.255"):
        raise ListenerError("--bind must be one address of this machine, not %s" % address)
    return str(address)


def is_loopback(address):
    return ipaddress.IPv4Address(address).is_loopback


def search_listen_address(bind):
    """Where UDP 4352 (the K16 search) listens. On the LAN the wildcard, one of the listener's two wildcard binds,
    because the probe's search is a broadcast (C4:SendBroadcast: the directed broadcast address, else
    255.255.255.255): Linux delivers a datagram sent to the limited broadcast address only to a socket bound to
    INADDR_ANY (or to that broadcast address), never to one bound to the host's own unicast address. The socket only
    receives. With a loopback --bind (the tests), 127.0.0.1."""
    return LOOPBACK if is_loopback(bind) else WILDCARD


def wol_listen_address(bind):
    """Where UDP 8096 (the K16 magic packets) listens. On the LAN the wildcard, the listener's other wildcard bind,
    because a magic packet is a broadcast (C4:SendWOL): Linux delivers a datagram sent to the limited broadcast address
    only to a socket bound to INADDR_ANY (or to that broadcast address), never to one bound to the host's own unicast
    address. The socket only receives. With a loopback --bind (the tests), 127.0.0.1."""
    return LOOPBACK if is_loopback(bind) else WILDCARD


def k9_target(text, port):
    """The address send-k9 may send to: one private IPv4 address, port 4352 unless it is loopback."""
    address = ipaddress.IPv4Address(ipv4(text, "--to"))
    if address.is_unspecified or address.is_multicast or address == ipaddress.IPv4Address("255.255.255.255"):
        raise ListenerError("send-k9 sends to one address, not to %s" % address)
    if not address.is_private:
        raise ListenerError("send-k9 sends only to a private address (the controller's), not to %s" % address)
    if port != K9_PORT and not address.is_loopback:
        raise ListenerError("send-k9 sends only to port %d of a LAN address, not to port %d" % (K9_PORT, port))
    return str(address)


# Text -----------------------------------------------------------------------------------------------------------------

MAC_RE = re.compile(r"(?<![0-9A-Fa-f])(?:[0-9A-Fa-f]{2}[:-]){4}([0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2})(?![0-9A-Fa-f])")
BARE_MAC_RE = re.compile(r"(ACKN=|LKUP=)[0-9A-Fa-f]{8}([0-9A-Fa-f]{4})(?![0-9A-Fa-f])")
IPV4_RE = re.compile(r"(?<![\d.])(\d{1,3}(?:\.\d{1,3}){3})(?![\d.])")


def hide_macs(text):
    """MAC-like text cut to its last two octets, everywhere (bare twelve hex digits after ACKN= or LKUP=)."""
    text = MAC_RE.sub(lambda m: "xx:xx:xx:xx:" + m.group(1), text)
    return BARE_MAC_RE.sub(lambda m: m.group(1) + "xxxxxxxx" + m.group(2), text)


def escape(data):
    """Bytes as text: printable ASCII as it is, \\r, \\n, \\\\, \\", other bytes \\xNN; cut to TEXT_MAX bytes."""
    out = []
    for byte in data[:TEXT_MAX]:
        char = chr(byte)
        if char == "\r":
            out.append("\\r")
        elif char == "\n":
            out.append("\\n")
        elif char in '\\"':
            out.append("\\" + char)
        elif 0x20 <= byte < 0x7F:
            out.append(char)
        else:
            out.append("\\x%02x" % byte)
    more = len(data) - TEXT_MAX
    return "".join(out) + ("...(+%d bytes)" % more if more > 0 else "")


def magic_mac(data):
    """The MAC (six bytes) a Wake-on-LAN magic packet carries: six FF bytes, then the MAC sixteen times, anywhere in
    the datagram; None when there is none."""
    sync = b"\xff" * 6
    start = data.find(sync)
    while start != -1:
        mac = data[start + 6 : start + 12]
        if len(mac) == 6 and data[start + 6 : start + 102] == mac * 16:
            return mac
        start = data.find(sync, start + 1)
    return None


def short_mac(mac):
    """Only the last two octets of a MAC: xx:xx:xx:xx:53:01."""
    return "xx:xx:xx:xx:%02x:%02x" % (mac[4], mac[5])


class Redactor:
    """Replaces every IPv4 address of a line by a placeholder: --bind by the VM's, --controller by the controller's,
    any other (the placeholders and documentation ranges aside) by 198.51.100.<n>, the same n each time."""

    def __init__(self, bind, controller=None):
        self.names = {bind: VM_PLACEHOLDER}
        if controller:
            self.names[controller] = CONTROLLER_PLACEHOLDER
        self.others = 0

    def _one(self, match):
        text = match.group(1)
        try:
            address = ipaddress.IPv4Address(text)
        except ValueError:
            return text
        if text in self.names:
            return self.names[text]
        if text in KEPT or any(address in network for network in KEPT_NETWORKS):
            return text
        self.others += 1
        self.names[text] = OTHER_PLACEHOLDER % self.others
        return self.names[text]

    def __call__(self, line):
        return IPV4_RE.sub(self._one, line)


# The log --------------------------------------------------------------------------------------------------------------


def utc_now():
    return datetime.datetime.now(datetime.UTC).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def open_private(path):
    """A new file, 0600, never one that exists (nor a link)."""
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0), 0o600)
    return os.fdopen(fd, "w", encoding="utf-8")


class Log:
    """The lines: to the terminal, to the private log and, redacted, to its public copy. Thread-safe."""

    def __init__(self, directory, redact, out=None):
        os.makedirs(directory, mode=0o700, exist_ok=True)
        stamp = time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())
        base = os.path.join(directory, "probe-listener-%s-%d" % (stamp, os.getpid()))
        self.paths = (base + ".log", base + "-redacted.log")
        self.redact = redact
        self.out = sys.stdout if out is None else out
        self.lines = []  # every line as written to the private log
        self._lock = threading.Lock()
        self._files = []
        try:
            for path in self.paths:
                self._files.append(open_private(path))
        except OSError:
            self.close()
            raise

    def write(self, proto, port, conn, event, details=""):
        line = hide_macs("%s %s/%s %s %s%s" % (utc_now(), proto, port, conn, event, " " + details if details else ""))
        with self._lock:
            self.lines.append(line)
            for stream, text in ((self.out, line), *zip(self._files, (line, self.redact(line)), strict=False)):
                try:
                    stream.write(text + "\n")
                    stream.flush()
                except (OSError, ValueError):
                    pass

    def close(self):
        with self._lock:
            for f in self._files:
                try:
                    f.close()
                except OSError:
                    pass
            self._files = []


# Sockets --------------------------------------------------------------------------------------------------------------


def rst_close(sock):
    """Close with a reset (SO_LINGER on, 0 s)."""
    try:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
    except OSError:
        pass
    try:
        sock.close()
    except OSError:
        pass


def bind_or_explain(sock, address, proto, port):
    """bind, or a ListenerError that names the port and why."""
    try:
        sock.bind(address)
    except OSError as e:
        sock.close()
        if e.errno == errno.EADDRINUSE:
            raise ListenerError(
                "port %d/%s on %s is taken by another program (%s)" % (port, proto, address[0], FAKE_HINT)
            ) from None
        if e.errno == errno.EADDRNOTAVAIL:
            raise ListenerError("%s is not an address of this machine" % address[0]) from None
        raise ListenerError("cannot bind %d/%s on %s: %s" % (port, proto, address[0], e.strerror or e)) from None
    return sock


def open_udp(address, port, proto_port):
    """A receiving UDP socket, without SO_REUSEADDR so that a port another program holds is refused."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    bind_or_explain(sock, (address, port), "udp", proto_port)
    try:
        sock.setsockopt(socket.IPPROTO_IP, socket.IP_PKTINFO, 1)
    except (AttributeError, OSError):
        pass  # the destination address is then not logged
    sock.setblocking(False)
    return sock


def connected(sock, wait=0.0):
    """True once a non-blocking connect completed, False while it is under way, None when it failed."""
    try:
        _, writable, _ = select.select([], [sock], [], wait)
    except (OSError, ValueError):
        return None
    if not writable:
        return False
    try:
        return sock.getsockopt(socket.SOL_SOCKET, socket.SO_ERROR) == 0 or None
    except OSError:
        return None


def queue_waiting(listener):
    """How many connections wait in a listening socket's accept queue (Linux reports it in TCP_INFO's tcpi_unacked,
    as the fake projector reads it); None when unknown."""
    try:
        return struct.unpack_from("I", listener.getsockopt(socket.IPPROTO_TCP, socket.TCP_INFO, 104), 24)[0]
    except (OSError, struct.error, AttributeError):
        return None


def tcp_state(sock):
    """A connected socket's TCP state from Linux's TCP_INFO (struct tcp_info's first byte, tcpi_state: TCP_CLOSE once a
    reset came); None when unknown."""
    try:
        return struct.unpack_from("B", sock.getsockopt(socket.IPPROTO_TCP, socket.TCP_INFO, 104), 0)[0]
    except (OSError, struct.error, AttributeError):
        return None


def unacknowledged(sock):
    """How many bytes written on a connected socket the peer has not acknowledged yet, sent or not (Linux's SIOCOUTQ,
    the value of TIOCOUTQ: write_seq - snd_una for TCP); None when unknown."""
    try:
        return struct.unpack("i", fcntl.ioctl(sock.fileno(), termios.TIOCOUTQ, b"\0\0\0\0"))[0]
    except (OSError, struct.error, AttributeError, ValueError):
        return None


def destination(ancillary):
    """The destination address of a datagram from its IP_PKTINFO (struct in_pktinfo: ifindex, spec_dst, addr)."""
    for level, kind, data in ancillary:
        if level == socket.IPPROTO_IP and kind == getattr(socket, "IP_PKTINFO", -1) and len(data) >= 12:
            return socket.inet_ntoa(data[8:12])
    return None


class Connection:
    def __init__(self, cid, sock, kind, port, peer):
        self.cid, self.sock, self.kind, self.port, self.peer = cid, sock, kind, port, peer
        self.t_accept = self.t_active = time.monotonic()
        self.t_send = self.t_recv = None
        self.buf = b""
        self.lines = 0
        self.closed = False
        # the late port: when its greeting goes, when it went, the client's FIN, and the answer once recorded
        self.greet_at = self.t_greet = self.t_fin = None
        self.answer = None


class ProbeListener:
    """The listener: open() binds everything (or raises ListenerError and holds nothing), run() serves until stop()
    or Ctrl-C and then closes every socket. ports overrides DEFAULT_PORTS (0: any free port, for the tests)."""

    def __init__(self, bind, log, ports=None, idle_s=IDLE_S, check_silent=True, late_greeting_s=LATE_GREETING_S):
        self.bind = tcp_bind_address(bind)
        self.log = log
        self.ports = dict(DEFAULT_PORTS, **(ports or {}))
        self.idle_s = float(idle_s)
        self.late_greeting_s = float(late_greeting_s)
        self.check_silent = check_silent
        for kinds, proto in ((TCP_KINDS, "tcp"), (UDP_KINDS, "udp")):
            numbers = [self.ports[k] for k in kinds if self.ports[k]]
            if len(numbers) != len(set(numbers)):
                raise ListenerError("the %s ports must differ: %s" % (proto, {k: self.ports[k] for k in kinds}))
        if not self.ports["refused"]:
            raise ListenerError("the refused port needs a number: nothing may listen there")
        self.bound = {"refused": self.ports["refused"]}
        self.counts = {}
        self._udp_address = {}
        self._sel = selectors.DefaultSelector()
        self._sockets = []
        self._conns = []
        self._next = 0
        self._silent = None
        self._filler = None
        self._filler_done = False
        self._filler_since = 0.0
        self._stop = threading.Event()
        self._wake_r, self._wake_w = socket.socketpair()
        self._closed = False
        self.ready = threading.Event()

    # Opening ----------------------------------------------------------------------------------------------------------

    def open(self):
        try:
            self._check_refused()
            self._listen("pjlink")
            self._listen("k01")
            self._listen("late")
            self._open_silent()
            self._open_udp("search", search_listen_address(self.bind))
            self._open_udp("wol", wol_listen_address(self.bind))
        except BaseException:
            self.close(summary=False)
            raise
        self._sel.register(self._wake_r, selectors.EVENT_READ, ("wake", None))
        for kind in TCP_KINDS + UDP_KINDS:
            self.counts[kind] = {"connections": 0, "lines": 0, "datagrams": 0, "magic": 0}
        self.log.write(
            "listener", "-", "-", "start", "TCP on %s: %s; UDP: %s" % (self.bind, self._tcp_text(), self._udp_text())
        )
        self.ready.set()

    def _tcp_text(self):
        return ", ".join("%s %d" % (k, self.bound[k]) for k in TCP_KINDS)

    def _udp_text(self):
        return ", ".join("%s %s:%d" % (k, self._udp_address[k], self.bound[k]) for k in UDP_KINDS)

    def _check_refused(self):
        port = self.ports["refused"]
        probe = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        probe.settimeout(REFUSED_CHECK_S)
        try:
            probe.connect((self.bind, port))
        except ConnectionRefusedError:
            return
        except OSError as e:
            raise ListenerError(
                "cannot check that nothing listens on %d/tcp at %s: %s" % (port, self.bind, e)
            ) from None
        finally:
            probe.close()
        raise ListenerError(
            "something listens on %d/tcp at %s: K14's refused port must have nothing" % (port, self.bind)
        )

    def _tcp_socket(self, kind, backlog):
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        bind_or_explain(sock, (self.bind, self.ports[kind]), "tcp", self.ports[kind])
        self._sockets.append(sock)
        sock.listen(backlog)
        sock.setblocking(False)
        self.bound[kind] = sock.getsockname()[1]
        return sock

    def _listen(self, kind):
        sock = self._tcp_socket(kind, 16)
        self._sel.register(sock, selectors.EVENT_READ, ("accept", kind))

    def _open_udp(self, kind, address):
        sock = open_udp(address, self.ports[kind], self.ports[kind])
        self._sockets.append(sock)
        self.bound[kind] = sock.getsockname()[1]
        self._udp_address[kind] = address
        self._sel.register(sock, selectors.EVENT_READ, ("udp", kind))

    def _open_silent(self):
        self._silent = self._tcp_socket("silent", 0)
        self._start_filler()
        if self.check_silent:
            self._check_silence()

    def _start_filler(self):
        """A non-blocking connect to the silent port; nothing waits for it (_maintain_filler follows it)."""
        if queue_waiting(self._silent):
            return  # another connection holds the queue's one place: it is full already
        filler = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        filler.setblocking(False)
        try:
            filler.connect((self.bind, self.bound["silent"]))
        except (BlockingIOError, InterruptedError):
            pass
        except OSError:
            filler.close()
            return
        self._filler, self._filler_done, self._filler_since = filler, False, time.monotonic()
        self._maintain_filler(FILLER_FIRST_WAIT_S)

    def _maintain_filler(self, wait=0.0):
        if self._silent is None or self._filler_done:
            return
        if self._filler is None:
            self._start_filler()
            return
        state = connected(self._filler, wait)
        if state:
            self._filler_done = True
            return
        lost = time.monotonic() - self._filler_since > FILLER_RETRY_S
        # Another connection took the queue's one place first (the queue is full, which is all that is needed):
        # looked at again after the queue, since the filler's own handshake may have completed in between.
        taken = queue_waiting(self._silent) and not connected(self._filler)
        if state is None or lost or taken:
            rst_close(self._filler)  # the next round starts another, unless the queue is full already
            self._filler = None

    def _check_silence(self):
        """Once, at start: the filler in the queue, a connect from this VM must time out."""
        deadline = time.monotonic() + SILENT_FILLER_S
        while not self._filler_done and time.monotonic() < deadline:
            self._maintain_filler(0.01)
        if not self._filler_done and not queue_waiting(self._silent):
            raise ListenerError("the silent port's queue could not be filled within %.1f s" % SILENT_FILLER_S)
        probe = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        probe.settimeout(SILENT_CHECK_S)
        try:
            probe.connect((self.bind, self.bound["silent"]))
        except TimeoutError:
            return
        except OSError as e:
            raise ListenerError("the silent port answered a connect with %s instead of silence" % e) from None
        finally:
            rst_close(probe)
        raise ListenerError(
            "the kernel accepted a connection on the full queue of %d/tcp: K14's silent port cannot be shown here"
            % self.bound["silent"]
        )

    # Serving ----------------------------------------------------------------------------------------------------------

    def run(self):
        try:
            while not self._stop.is_set():
                for key, _ in self._sel.select(TICK_S):
                    what, kind = key.data
                    if what == "accept":
                        self._accept(kind, key.fileobj)
                    elif what == "conn":
                        self._read(kind)
                    elif what == "udp":
                        self._datagram(kind, key.fileobj)
                    else:
                        self._drain_wake()
                self._maintain_filler()
                self._late_round()
                self._close_idle()
        finally:
            self.close()

    def stop(self):
        """From any thread (or a signal handler): run() returns after closing everything."""
        self._stop.set()
        try:
            self._wake_w.send(b"x")
        except OSError:
            pass

    def _drain_wake(self):
        try:
            self._wake_r.recv(64)
        except OSError:
            pass

    def _accept(self, kind, listener):
        try:
            sock, peer = listener.accept()
        except (BlockingIOError, InterruptedError, OSError):
            return
        sock.setblocking(False)
        self._next += 1
        conn = Connection("c%d" % self._next, sock, kind, self.bound[kind], peer[:2])
        self._conns.append(conn)
        self._sel.register(sock, selectors.EVENT_READ, ("conn", conn))
        self.counts[kind]["connections"] += 1
        self.log.write("tcp", conn.port, conn.cid, "accept", "from %s:%d" % conn.peer)
        if kind == "pjlink":
            self._send(conn, GREETING)
        elif kind == "late":
            conn.greet_at = conn.t_accept + self.late_greeting_s

    def _send(self, conn, data):
        try:
            conn.sock.sendall(data)
        except OSError as e:
            self.log.write("tcp", conn.port, conn.cid, "send failed", str(e))
            return False
        conn.t_send = conn.t_active = time.monotonic()
        self.log.write("tcp", conn.port, conn.cid, "sent", '%d bytes "%s"' % (len(data), escape(data)))
        return True

    def _read(self, conn):
        if conn.closed:
            return
        try:
            data = conn.sock.recv(4096)
        except (BlockingIOError, InterruptedError):
            return
        except ConnectionResetError:
            return self._end(conn, "reset")
        except OSError as e:
            return self._end(conn, "error %s" % e)
        if not data and conn.kind == "late" and conn.answer is None:
            return self._late_fin(conn)
        if not data:
            return self._end(conn, "fin")
        conn.t_recv = conn.t_active = time.monotonic()
        self.log.write("tcp", conn.port, conn.cid, "recv", '%d bytes "%s"' % (len(data), escape(data)))
        if conn.kind != "pjlink":
            return
        conn.buf += data
        while True:
            ends = [i for i in (conn.buf.find(b"\r"), conn.buf.find(b"\n")) if i != -1]
            if not ends:
                break
            line, conn.buf = conn.buf[: min(ends)], conn.buf[min(ends) + 1 :]
            if line:
                conn.lines += 1
                self.counts["pjlink"]["lines"] += 1
                self.log.write("tcp", conn.port, conn.cid, "line", '"%s"' % escape(line))
                self._send(conn, REPLY % conn.lines)

    def _since(self, then, now):
        return "none" if then is None else "+%d ms" % round((now - then) * 1000)

    def _delays(self, conn, now):
        return "%s after the accept, %s after the last send, %s after the last byte received" % (
            self._since(conn.t_accept, now),
            self._since(conn.t_send, now),
            self._since(conn.t_recv, now),
        )

    def _end(self, conn, how):
        now = time.monotonic()
        if conn.kind == "late" and conn.t_greet is not None and conn.answer is None and how == "reset":
            self._late_answer(conn, "reset", now)
        self.log.write("tcp", conn.port, conn.cid, how, self._delays(conn, now))
        self._close_conn(conn, "closed")

    # The late port (K14's Close from a timer) ------------------------------------------------------------------------

    def _late_fin(self, conn):
        """The client's FIN before the late greeting was answered: logged, and the socket kept for the greeting (no
        longer read: an end of file stays readable)."""
        now = time.monotonic()
        conn.t_fin = now
        self.log.write("tcp", conn.port, conn.cid, "fin", self._delays(conn, now) + "; kept for the late greeting")
        try:
            self._sel.unregister(conn.sock)
        except (KeyError, ValueError):
            pass

    def _late_answer(self, conn, answer, now):
        conn.answer = answer
        self.log.write(
            "tcp",
            conn.port,
            conn.cid,
            "late greeting " + answer,
            "%s after the greeting, %s after the accept; %s"
            % (
                self._since(conn.t_greet, now),
                self._since(conn.t_accept, now),
                "a FIN came %s after the accept" % self._since(conn.t_accept, conn.t_fin)
                if conn.t_fin is not None
                else "no FIN before it",
            ),
        )

    def _late_round(self):
        """Each round: send the late greeting when it is due, then read the client's answer from TCP_INFO."""
        now = time.monotonic()
        for conn in [c for c in self._conns if c.kind == "late" and not c.closed]:
            if conn.t_greet is None:
                if now >= conn.greet_at:
                    conn.t_greet = now
                    if not self._send(conn, GREETING):
                        # a socket the client reset already (TCP_CLOSE), or a send that failed for itself
                        self._late_answer(conn, "reset" if tcp_state(conn.sock) == TCP_CLOSE else "not sent", now)
                continue
            if conn.answer is None:
                state, waiting = tcp_state(conn.sock), unacknowledged(conn.sock)
                if state == TCP_CLOSE:
                    self._late_answer(conn, "reset", now)
                elif waiting == 0:
                    self._late_answer(conn, "acked", now)
                elif now - conn.t_greet > LATE_ANSWER_S:
                    known = state is not None and waiting is not None
                    self._late_answer(conn, "no answer" if known else "unknown (no TCP_INFO or SIOCOUTQ)", now)
            if conn.answer is not None and now - conn.t_greet > LATE_ANSWER_S:
                self._close_conn(conn, "closed by the listener", "%.0f s after the late greeting" % LATE_ANSWER_S)

    def _close_conn(self, conn, event, details=""):
        if conn.closed:
            return
        conn.closed = True
        try:
            self._sel.unregister(conn.sock)
        except (KeyError, ValueError):
            pass
        try:
            conn.sock.close()
        except OSError:
            pass
        self._conns.remove(conn)
        self.log.write("tcp", conn.port, conn.cid, event, details)

    def _close_idle(self):
        now = time.monotonic()
        for conn in list(self._conns):
            if now - conn.t_active > self.idle_s:
                self._close_conn(conn, "closed by the listener", "after %.0f s idle" % self.idle_s)

    def _datagram(self, kind, sock):
        try:
            data, ancillary, _, source = sock.recvmsg(65535, socket.CMSG_SPACE(12))
        except (BlockingIOError, InterruptedError):
            return
        except OSError as e:
            self.log.write("udp", self.bound[kind], "-", "recv failed", str(e))
            return
        self.counts[kind]["datagrams"] += 1
        details = "from %s:%d %d bytes" % (source[0], source[1], len(data))
        if kind == "wol":
            mac = magic_mac(data)
            if mac is not None:
                self.counts[kind]["magic"] += 1
                details += " magic packet for %s" % short_mac(mac)
            else:
                details += ' not a magic packet "%s"' % escape(data)
        else:
            details += ' "%s"' % escape(data)
        to = destination(ancillary)
        self.log.write("udp", self.bound[kind], "-", "datagram", details + (" to %s" % to if to else ""))

    # Closing ----------------------------------------------------------------------------------------------------------

    def close(self, summary=True):
        """Close every socket (idempotent); log a count per port once."""
        if self._closed:
            return
        self._closed = True
        for conn in list(self._conns):
            self._close_conn(conn, "closed by the listener", "at the end")
        if self._filler is not None:
            rst_close(self._filler)
            self._filler = None
        for sock in self._sockets + [self._wake_r, self._wake_w]:
            try:
                sock.close()
            except OSError:
                pass
        self._sockets = []
        try:
            self._sel.close()
        except OSError:
            pass
        if summary and self.counts:
            self.log.write(
                "listener",
                "-",
                "-",
                "stop",
                "; ".join(
                    "%s: %d connections, %d lines" % (k, self.counts[k]["connections"], self.counts[k]["lines"])
                    for k in ("pjlink", "k01", "late")
                )
                + "; "
                + "; ".join(
                    "%s: %d datagrams, %d magic" % (k, self.counts[k]["datagrams"], self.counts[k]["magic"])
                    for k in UDP_KINDS
                ),
            )


# The command line -----------------------------------------------------------------------------------------------------


def port_number(text):
    value = int(text)
    if not 0 <= value <= 65535:
        raise argparse.ArgumentTypeError("not a port: %r" % text)
    return value


def seconds(text):
    value = float(text)
    if not 0 <= value <= 3600:
        raise argparse.ArgumentTypeError("not a number of seconds from 0 to 3600: %r" % text)
    return value


def build_parser():
    parser = argparse.ArgumentParser(
        prog="listener.py",
        description="The VM-side listener of the Composer probes (tools/probes/README.md, The VM listener).",
        epilog="Exit codes: 0 done or stopped by Ctrl-C, 1 refused, 2 usage.",
    )
    commands = parser.add_subparsers(dest="command", required=True)
    serve = commands.add_parser("serve", help="listen on the probes' ports until Ctrl-C")
    serve.add_argument("--bind", required=True, help="this VM's own LAN address (127.0.0.1 in tests); never 0.0.0.0")
    serve.add_argument("--log-dir", required=True, help="where the two log files go (the owner's private local/)")
    serve.add_argument("--controller", help="the controller's address, shown as 10.0.2.10 in the redacted copy")
    serve.add_argument("--idle", type=seconds, default=IDLE_S, help="close a connection idle this long (120 s)")
    serve.add_argument(
        "--late-greeting",
        type=seconds,
        default=LATE_GREETING_S,
        help="seconds from an accept on the late port to its greeting (6)",
    )
    for kind in TCP_KINDS + UDP_KINDS:
        serve.add_argument(
            "--%s-port" % kind, dest=kind, type=port_number, default=DEFAULT_PORTS[kind], help="default %(default)s"
        )
    k9 = commands.add_parser("send-k9", help="send K9's two datagrams to the controller's UDP 4352")
    k9.add_argument("--to", required=True, help="the controller's address (a private IPv4 address)")
    k9.add_argument("--port", type=port_number, default=K9_PORT, help="4352 (another only to a loopback --to)")
    k9.add_argument("--gap", type=seconds, default=2.0, help="seconds between the two datagrams (2)")
    return parser


def serve(args, out=None):
    bind = tcp_bind_address(args.bind)
    controller = ipv4(args.controller, "--controller") if args.controller else None
    ports = {kind: getattr(args, kind) for kind in TCP_KINDS + UDP_KINDS}
    log = Log(args.log_dir, Redactor(bind, controller), out)
    try:
        listener = ProbeListener(bind, log, ports, idle_s=args.idle, late_greeting_s=args.late_greeting)
        listener.open()
    except ListenerError as e:
        log.write("listener", "-", "-", "refused", str(e))
        log.close()
        raise
    # Ctrl-C and SIGTERM end the loop, which closes every socket. SIGINT is handled explicitly: a shell that starts the
    # tool in the background hands it SIGINT ignored, and KeyboardInterrupt would then never come.
    previous = {sig: signal.signal(sig, lambda *_: listener.stop()) for sig in (signal.SIGINT, signal.SIGTERM)}
    try:
        listener.run()
    except KeyboardInterrupt:
        pass  # run() closed every socket on its way out
    finally:
        for sig, handler in previous.items():
            signal.signal(sig, handler)
        # File names only: the full paths name the home directory, which the redacted copy must not carry.
        log.write("listener", "-", "-", "logs", "%s and %s" % tuple(os.path.basename(p) for p in log.paths))
        log.close()
        (out or sys.stdout).write("logs: %s and %s\n" % log.paths)
    return 0


def send_k9(args, out=None):
    out = sys.stdout if out is None else out
    target = k9_target(args.to, args.port)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        for index, payload in enumerate(K9_DATAGRAMS):
            if index:
                time.sleep(args.gap)
            sock.sendto(payload, (target, args.port))
            source = sock.getsockname()
            out.write(
                hide_macs(
                    '%s udp/%d - sent to %s:%d from port %d, %d bytes "%s"\n'
                    % (utc_now(), args.port, target, args.port, source[1], len(payload), escape(payload))
                )
            )
            out.flush()
    finally:
        sock.close()
    return 0


def main(argv=None, out=None):
    args = build_parser().parse_args(argv)
    try:
        return serve(args, out) if args.command == "serve" else send_k9(args, out)
    except ListenerError as e:
        print("listener.py: %s" % e, file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 0


if __name__ == "__main__":
    sys.exit(main())
