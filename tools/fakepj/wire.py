"""Test clients for the fake projector and the conformance probes (docs/fake-projector-design.md §7.4, §8.1).

Every test, the scenario runner and the conformance script talk to a projector, fake or real, through these. They
send exactly what they are given, one write per call (TCP_NODELAY on), and record what came back with times, so a
test can tell a reply from no reply and a FIN from an RST. They refuse nothing themselves: what may reach a real
projector is the conformance script's allow-list (tools/fakepj/safety.py), checked before any of these runs.

pjlink_exchange(host, port, line, *, password=None, digest=None, then_send=None, same_write=False,
                connect_timeout=1, greeting_timeout=2, reply_timeout=2, probe=None) -> transcript
    One whole PJLink exchange on a new connection: connect, wait for the greeting, send `line` (with the digest
    of the greeting's seed and `password` before it when the greeting asks for one, or `digest` as given),
    collect until the server ends the connection or `reply_timeout` passes with nothing new. `then_send` is a
    second line: sent after the first reply (a CR-terminated line) arrived, or with `same_write` in the same
    write as `line`. The transcript (§8.1's fields, bytes as escaped text, log.escape):
      probe, channel ("pjlink"), sent, connect ("ok", "refused", "silent", "error: ..."), t_connect_ms,
      greeting (None when none came), t_greeting_ms, reply (everything after the greeting; None when nothing),
      t_reply_ms (the first reply byte), end ("fin", "rst", "open"), t_end_ms,
    and two more: replies (the reply cut after each CR, escaped) and seed (the greeting's, or None).
    Times are milliseconds from the start of the connect.
K01Conn(host, port, *, timeout=1, bind_host=None) - a kept 4660 connection: .write(data) (one sendall),
    .read(timeout=1, until=None) -> the bytes that arrived (None when nothing came in time; b"" at the end of the
    connection, .end then "fin" or "rst"), .close(rst=False); a context manager.
udp_exchange(host, port, data, timeout=1, bind_port=0, *, bind_host=None, count=None)
    -> [(data, (host, port)), ...]: the datagrams that came back to the sending socket within `timeout` (all of
    them, or the first `count`).
magic_packet(mac) -> the 102 bytes; send_magic(host, port, mac, *, bind_host=None) -> the bytes sent.
digest(seed, password) -> the 32 hex digits PJLink authentication sends.
escape, unescape: log.escape and log.unescape.

Binding: no client binds the wildcard address. To a loopback host every socket binds 127.0.0.1; to another host the
TCP clients and send_magic bind nothing (the operating system picks the source that routes there) and udp_exchange,
whose socket must receive the replies, binds the one local address that routes to the host (net.source_address).
A bind_host of '' or 0.0.0.0 is refused (ValueError) before any socket opens.
"""

import hashlib
import ipaddress
import select
import socket
import time

from . import net
from .log import escape, unescape
from .wol import magic_packet

__all__ = [
    "K01Conn",
    "digest",
    "escape",
    "magic_packet",
    "pjlink_exchange",
    "send_magic",
    "udp_exchange",
    "unescape",
]

MAX_READ = 65536


def digest(seed, password):
    if isinstance(seed, bytes):
        seed = seed.decode("ascii")
    # PJLink Class 1 authentication is, by specification, the MD5 of the greeting's random number and the password;
    # the fake (and this client) must compute what the projector computes. Nothing is stored.
    return hashlib.md5((seed + password).encode("utf-8"), usedforsecurity=False).hexdigest()


def _loopback(host):
    try:
        return ipaddress.ip_address(host).is_loopback
    except ValueError:
        return host == "localhost"


def _checked(bind_host):
    """A bind address a caller named: never the wildcard (a client has no reason to bind every interface)."""
    if bind_host in net.WILDCARDS:
        raise ValueError("a client never binds every interface (%r): name one address or none" % (bind_host,))
    return bind_host


def _default_bind(host):
    """The address a client binds to reach `host`: 127.0.0.1 for a loopback host, else the one local address that
    routes there (never the wildcard)."""
    return net.LOOPBACK if _loopback(host) else net.source_address(host)


def _sender_bind(host, bind_host):
    """What a sender that needs no particular source binds: the caller's address, 127.0.0.1 for a loopback host, or
    None (no bind: the operating system picks the source address that routes to `host`)."""
    if bind_host is not None:
        return _checked(bind_host)
    return net.LOOPBACK if _loopback(host) else None


def _ms(t0):
    return int(round((time.monotonic() - t0) * 1000))


def _as_bytes(data):
    if data is None:
        return None
    if isinstance(data, str):
        return data.encode("latin-1")
    return bytes(data)


def _recv(sock, timeout):
    """One recv within `timeout`: (data, end) with data None on a timeout, b"" at the end ("fin" or "rst")."""
    try:
        readable, _, _ = select.select([sock], [], [], max(0.0, timeout))
    except (OSError, ValueError):
        return b"", "rst"
    if not readable:
        return None, None
    try:
        data = sock.recv(MAX_READ)
    except ConnectionResetError:
        return b"", "rst"
    except OSError:
        return b"", "rst"
    if not data:
        return b"", "fin"
    return data, None


def _connect(host, port, timeout, bind_host=None):
    local = _sender_bind(host, bind_host)
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    if local is not None:
        sock.bind((local, 0))
    sock.settimeout(timeout)
    try:
        sock.connect((host, port))
    except BaseException:
        # Close at once: a socket left in SYN_SENT keeps retrying and could connect long after.
        sock.close()
        raise
    sock.settimeout(None)
    return sock


def pjlink_exchange(
    host,
    port,
    line,
    *,
    password=None,
    digest=None,  # the keyword of §7.4 shadows the module's function inside this one
    then_send=None,
    same_write=False,
    connect_timeout=1,
    greeting_timeout=2,
    reply_timeout=2,
    probe=None,
):
    line = _as_bytes(line)
    then_send = _as_bytes(then_send)
    t = {
        "probe": probe,
        "channel": "pjlink",
        "sent": None,
        "connect": None,
        "t_connect_ms": None,
        "greeting": None,
        "t_greeting_ms": None,
        "reply": None,
        "t_reply_ms": None,
        "end": None,
        "t_end_ms": None,
        "replies": [],
        "seed": None,
    }
    t0 = time.monotonic()
    try:
        sock = _connect(host, port, connect_timeout)
    except ConnectionRefusedError:
        t.update(connect="refused", t_connect_ms=_ms(t0))
        return t
    except TimeoutError:
        t.update(connect="silent", t_connect_ms=_ms(t0))
        return t
    except OSError as e:
        t.update(connect="error: %s" % e, t_connect_ms=_ms(t0))
        return t
    t.update(connect="ok", t_connect_ms=_ms(t0))
    sent = b""
    try:
        # The greeting: up to its CR.
        greeting = b""
        deadline = time.monotonic() + greeting_timeout
        end = None
        while b"\r" not in greeting:
            data, end = _recv(sock, deadline - time.monotonic())
            if data is None or end:
                break
            if not greeting:
                t["t_greeting_ms"] = _ms(t0)
            greeting += data
        extra = b""
        if b"\r" in greeting:
            cut = greeting.index(b"\r") + 1
            greeting, extra = greeting[:cut], greeting[cut:]
        if greeting:
            t["greeting"] = escape(greeting)
        if end or b"\r" not in greeting:
            if extra:
                greeting += extra
            t.update(end=end or "open", t_end_ms=_ms(t0), sent=escape(sent))
            return t
        prefix = b""
        if greeting.startswith(b"PJLINK 1 "):
            seed = greeting[9:].strip().decode("ascii", "replace")
            t["seed"] = seed
            if digest is not None:
                prefix = _as_bytes(digest)
            elif password is not None:
                prefix = _digest(seed, password).encode("ascii")
        first = prefix + line
        if then_send is not None and same_write:
            first += then_send
        try:
            sock.sendall(first)
        except OSError:
            t.update(end="rst", t_end_ms=_ms(t0), sent=escape(sent))
            return t
        sent += first
        reply = extra
        if extra and t["t_reply_ms"] is None:
            t["t_reply_ms"] = _ms(t0)
        pending_second = then_send is not None and not same_write
        deadline = time.monotonic() + reply_timeout
        while True:
            if pending_second and b"\r" in reply:
                try:
                    sock.sendall(then_send)
                    sent += then_send
                except OSError:
                    pass
                pending_second = False
                deadline = time.monotonic() + reply_timeout
            data, end = _recv(sock, deadline - time.monotonic())
            if data is None:
                if pending_second:
                    # No first reply in time: the second line goes anyway, as a client that gave up waiting would.
                    try:
                        sock.sendall(then_send)
                        sent += then_send
                    except OSError:
                        pass
                    pending_second = False
                    deadline = time.monotonic() + reply_timeout
                    continue
                t["end"] = "open"
                break
            if end:
                t["end"] = end
                break
            if t["t_reply_ms"] is None:
                t["t_reply_ms"] = _ms(t0)
            reply += data
            deadline = time.monotonic() + reply_timeout
        t["t_end_ms"] = _ms(t0)
        if reply:
            t["reply"] = escape(reply)
            parts = reply.split(b"\r")
            t["replies"] = [escape(p + b"\r") for p in parts[:-1]] + ([escape(parts[-1])] if parts[-1] else [])
        t["sent"] = escape(sent)
        return t
    finally:
        try:
            sock.close()
        except OSError:
            pass


_digest = digest


class K01Conn:
    """A kept 4660 connection."""

    def __init__(self, host, port, *, timeout=1, bind_host=None):
        self.host = host
        self.port = port
        self.end = None
        self.sock = _connect(host, port, timeout, bind_host)

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()

    @property
    def local_port(self):
        return self.sock.getsockname()[1]

    def write(self, data):
        self.sock.sendall(_as_bytes(data))

    def read(self, timeout=1, until=None):
        """What arrives within `timeout`: the first recv's bytes, or with `until` (bytes) everything up to and
        including it. None when nothing came; b"" when the connection ended (.end says how)."""
        if self.end:
            return b""
        deadline = time.monotonic() + timeout
        got = b""
        while True:
            data, end = _recv(self.sock, deadline - time.monotonic())
            if data is None:
                return got or None
            if end:
                self.end = end
                return got
            got += data
            if until is None or _as_bytes(until) in got:
                return got

    def close(self, rst=False):
        if self.sock is None:
            return
        if rst:
            from .net import rst_close

            rst_close(self.sock)
        else:
            try:
                self.sock.close()
            except OSError:
                pass
        self.sock = None


def udp_exchange(host, port, data, timeout=1, bind_port=0, *, bind_host=None, count=None):
    # The replies come back to this socket, so it binds before it sends: one address, never the wildcard.
    local = _checked(bind_host) if bind_host is not None else _default_bind(host)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.bind((local, bind_port))
        sock.sendto(_as_bytes(data), (host, port))
        got = []
        deadline = time.monotonic() + timeout
        while count is None or len(got) < count:
            left = deadline - time.monotonic()
            if left <= 0:
                break
            readable, _, _ = select.select([sock], [], [], left)
            if not readable:
                break
            try:
                payload, src = sock.recvfrom(65535)
            except OSError:
                break
            got.append((payload, src[:2]))
        return got
    finally:
        sock.close()


def send_magic(host, port, mac, *, bind_host=None):
    packet = magic_packet(mac)
    local = _sender_bind(host, bind_host)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        if local is not None:
            sock.bind((local, 0))
        return sock.sendto(packet, (host, port))
    finally:
        sock.close()
