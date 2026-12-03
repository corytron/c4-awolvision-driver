"""The socket bridge: Lua specs reach the fake projector's real sockets through HTTP (docs/fake-projector-design.md
§7.6).

Lua 5.1 has no sockets and the project takes no socket rock, so the end-to-end harness asks this bridge, through
`curl` (tests/helpers/real_net.lua), to hold real client sockets for it. It is mounted under /bridge/ on the control
server (tools/fakepj/control.py), behind the same token and loopback rules. Its rule above all: every socket it opens
or sends from goes to 127.0.0.1. A host the driver names (10.0.2.160) is only a label: a route maps it to a fake
projector's loopback ports, and an unrouted host behaves as `silent`, so nothing can leave the VM through the bridge.

  POST /bridge/open           {scale}                              -> {session, now_ms}
  POST /bridge/route          {session, host, pj, kind}            -> {ok}   kind fake | silent | refused
  POST /bridge/connect        {session, host, port}                -> {id}   the outcome comes as an event
  POST /bridge/send           {session, id, data_b64}              -> {ok}   one sendall, TCP_NODELAY on
  POST /bridge/close          {session, id, rst}                   -> {ok}
  POST /bridge/udp_send       {session, host, port, data_b64, broadcast, source_port} -> {ok, delivered}
  POST /bridge/udp_listen     {session, port}                      -> {ok}
  POST /bridge/udp_unlisten   {session, port}                      -> {ok}
  POST /bridge/inject         {from_host, data_b64, port, from_port, session} -> {ok, delivered}
  POST /bridge/poll           {session, wait_ms}  (at most 1000)   -> {now_ms, events}
  POST /bridge/close_session  {session}                            -> {ok}

Routes. `fake` maps the host's TCP 4352 to the projector's PJLink port, TCP 4660 to its 4660 port, UDP 4352 to its
UDP port, and UDP 9, 7 and 8096 (the dev hook's) to its first Wake-on-LAN port. Any other TCP port of that host is
`refused` while the projector's 4660 port is not silent (its network answers: the lookup's "modes", what each TCP port
shows now) and `silent` otherwise, as the Lua fake does; a datagram to any other port is lost (our reading: the design
names no other port). `silent` and `refused` make the whole host behave so. The ports are looked up at each connect
and datagram, so a projector whose listeners moved (the `address` event) is followed; `move_host` moves a projector's
routes to its new address in every session (the old address goes silent) except the routes at the other addresses a
dual-homed projector keeps (`keep`); it refuses a label route() would refuse (broadcast, loopback, unspecified,
multicast) and an address another projector is routed at.

Events, oldest first: {at_ms, kind, id, data_b64, port, from_host, from_port}, kind connected | refused | timeout |
data | closed | reset | datagram (§7.5), the fields that apply. `at_ms` and `now_ms` are the session's fake time: real
milliseconds since `open` times the session's scale. A connect that never completes (a silent port, an unrouted or a
`silent` host) is reported as `timeout` after TIMEOUT_S fake seconds; shorter connect timeouts are the fake runtime's.
`from_host` is the routed host, never 127.0.0.1; `from_port` is the projector-side port the datagram came from as the
driver would see it (4352 for the projector's UDP socket), or the real port when it has no such meaning (an ephemeral
source).

UDP. `udp_listen` makes, per host routed to a fake, a loopback socket that stands for the driver's port; when the port
is 4352 (PJLink's notification port) the projector's notification target is pointed at that socket (the `notify`
callback, which sets the projector's notification address and port), and pointed back when the listener goes. A
datagram sent with `source_port` the session listens on leaves from that socket; otherwise from an ephemeral socket
of the session for that host. Whatever the projector sends to the socket a datagram left from comes back as a
`datagram` event (`port`: the listened port, or the ephemeral socket's real port). The bridge assumes no reply on the
sending socket: the firmware sends its search reply to port 4352 of the sender's address
(docs/research/08-firmware-reread.md R2.4, `udp.srch_reply_to` = 4352), which on loopback is no socket a session can
stand for (one port 4352 per machine), so that reply reaches the bridge only with `udp.srch_reply_to` = source, or
when the projector's model sends it to its notification port. A datagram to
255.255.255.255, or to a.b.c.255, goes to the matching port of every host the session routes to a fake (in a.b.c.0/24
for the latter).

Search replies. The firmware answers a search at port 4352 of the sender's address (`udp.srch_reply_to` = 4352), which
on loopback is no socket a session can stand for. So the bridge hands each projector a function (`search_reply_port`,
installed by control.py) that, for a search that left one of the bridge's sockets, names the real port of the
driver's UDP 4352 listener towards the host that search went to: the reply then arrives as a `datagram` event on port
4352, from that host, whichever socket the search left from, and with one projector routed at two hosts (dual-homed)
each host's search is answered at its own address. A session with no 4352 listener loses the reply, as the network
would. A projector with `udp.srch_filtered` never receives a search sent to a broadcast address (a unicast one is
answered).

Notifications. A projector has one notification target: the 4352 listener of the first host routed to it (the oldest
listener still open), re-pointed when that listener goes (`_repoint`), so after the `address` event moves a projector,
its notifications come from the new host, and a dual-homed projector's notifications come from its first host.

`inject` (POST /bridge/inject, and control.py's POST /inject) puts a forged datagram into the sessions that
listen on `port`: the driver hears `data` from `from_host`, a host that need not be routed at all (DS21, FW14).

Additions to the table of §7.6, both needed by §7.5's transport: `udp_unlisten` (t:udp_unlisten has no other route)
and `source_port` on `udp_send` (opts.source_port). `udp_send` answers `delivered`, the datagrams really sent.

API:
  Bridge(lookup, *, scale=1.0, notify=None, clock=time.monotonic)
      lookup(pj) -> {"id", "bind", "ports": {"pjlink", "k01", "udp", "wol": [..]}, "modes": {"pjlink", "k01"},
          "srch_filtered": bool}  ("modes" and "srch_filtered" optional), LookupError when unknown
      notify(pj_id, (host, port) | None): point a projector's notifications at a loopback socket, or back
  .start() / .stop(); .dispatch(route, body) -> (status, answer), route relative to /bridge ("/open");
  .move_host(pj_id, host, keep=(), dry_run=False); the requests above as methods (open, route, connect, ...);
  .inject(from_host, data, ...);
  .search_reply_port(src) -> the port a search reply to (127.0.0.1, port) goes to: None for a source that is no
      socket of the bridge's, 0 when no listener can carry the reply, else the real port of the 4352 listener.
"""

import base64
import binascii
import contextlib
import errno
import ipaddress
import itertools
import selectors
import socket
import struct
import threading
import time

TIMEOUT_S = 120.0  # fake seconds before a connect that never completed is a `timeout` (§7.6)
MAX_WAIT_MS = 1000  # the longest a poll waits (§7.6)
MAX_SESSIONS = 64
MAX_CONNECTIONS = 4096  # per session, over its life
MAX_EVENTS = 100000  # queued per session; beyond, events are counted as dropped
MAX_DATAGRAM = 65535
SEND_TIMEOUT_S = 5.0
LOOPBACK = "127.0.0.1"
PJLINK_PORT = 4352
K01_PORT = 4660
SEARCH_TAG = b"%2SRCH"  # PU2: any datagram that contains it is a search
WOL_PORTS = (9, 7, 8096)
ROUTE_KINDS = ("fake", "silent", "refused")
REFUSED_ERRNOS = (errno.ECONNREFUSED,)
TIMEOUT_ERRNOS = (errno.ETIMEDOUT, errno.EHOSTUNREACH, errno.ENETUNREACH)


class BridgeError(ValueError):
    """A request the bridge refuses (400)."""


def _loopback(address):
    """The guard every socket call passes: the address is 127.0.0.1, or BridgeError."""
    if not address or address[0] != LOOPBACK:
        raise BridgeError("the bridge reaches 127.0.0.1 only, not %r" % (address,))
    return address


def _ipv4(host, what="host"):
    if not isinstance(host, str):
        raise BridgeError("%s must be an IPv4 address in text" % what)
    try:
        return str(ipaddress.IPv4Address(host))
    except ValueError:
        raise BridgeError("%s %r is not an IPv4 address (the bridge resolves no names)" % (what, host)) from None


def _label(host, what="host"):
    """A host label the bridge will route, move a projector to, or hear a forged datagram from: an IPv4 address in
    text that is no broadcast, loopback, unspecified or multicast address (the bridge's own targets are 127.0.0.1
    and `from_host` is never 127.0.0.1), or BridgeError. route(), move_host() and inject() share it."""
    text = _ipv4(host, what)
    address = ipaddress.IPv4Address(text)
    if _is_broadcast(text):
        raise BridgeError("%s is a broadcast address, not a projector's" % text)
    if address.is_loopback or address.is_unspecified or address.is_multicast:
        raise BridgeError("%s is a loopback, unspecified or multicast address, not a projector's" % text)
    return text


def check_host(host):
    """A projector's new address as the bridge will route it (an IPv4 address in text), or BridgeError."""
    return _label(host)


def _port(value, what="port"):
    if isinstance(value, bool) or not isinstance(value, int) or not 0 < value < 65536:
        raise BridgeError("%s must be a number from 1 to 65535" % what)
    return value


def _decode(data_b64):
    if not isinstance(data_b64, str):
        raise BridgeError("data_b64 must be base64 text")
    try:
        return base64.b64decode(data_b64.encode("ascii"), validate=True)
    except (binascii.Error, UnicodeEncodeError):
        raise BridgeError("data_b64 is not base64") from None


def _encode(data):
    return base64.b64encode(data).decode("ascii")


def _is_broadcast(host):
    return host == "255.255.255.255" or host.endswith(".255")


def _in_directed(host, broadcast):
    """Whether host is in the /24 whose broadcast address is `broadcast` (any host for 255.255.255.255)."""
    if broadcast == "255.255.255.255":
        return True
    return host.rsplit(".", 1)[0] == broadcast.rsplit(".", 1)[0]


class _Conn:
    """One TCP connection the driver asked for."""

    def __init__(self, session, conn_id, host, port):
        self.session = session
        self.id = conn_id
        self.host = host
        self.port = port
        self.sock = None
        self.state = "pending"  # pending, open, closed
        self.deadline = None  # monotonic time a pending connect becomes a timeout
        self.lock = threading.Lock()  # sendall against the I/O thread's close


class _Udp:
    """A loopback UDP socket of a session: a listener standing for the driver's `port`, or an ephemeral sender."""

    def __init__(self, session, host, port, sock, listener, seq):
        self.session = session
        self.host = host
        self.port = port  # the driver's port (a listener), or the socket's own port (an ephemeral sender)
        self.sock = sock
        self.listener = listener
        self.seq = seq  # creation order: the oldest listener of a projector carries its notifications


class _Session:
    def __init__(self, session_id, scale, started):
        self.id = session_id
        self.scale = scale
        self.started = started
        self.routes = {}  # host -> {"kind", "pj"}
        self.conns = {}  # id -> _Conn
        self.next_conn = 1
        self.listens = set()  # the driver's UDP ports
        self.udp = {}  # ("listen", port, host) or ("send", host) -> _Udp
        self.events = []
        self.dropped = 0
        self.closed = False


class Bridge:
    """The socket bridge (see the module text). Thread-safe; one I/O thread does every socket read."""

    def __init__(self, lookup, *, scale=1.0, notify=None, clock=time.monotonic):
        self.lookup = lookup
        self.notify = notify
        self.default_scale = float(scale)
        self.clock = clock
        self._lock = threading.RLock()
        self._cond = threading.Condition(self._lock)
        self._sessions = {}
        self._next_session = 1
        self._udp_seq = itertools.count(1)
        self._udp_by_port = {}  # real loopback port -> _Udp, every socket of every session
        self._pointed = {}  # projector id -> the listener its notifications go to
        self._selector = None
        self._wake_r = self._wake_w = None
        self._commands = []
        self._thread = None
        self._stopping = False

    # -- lifecycle -------------------------------------------------------------------------------------------------

    def start(self):
        if self._thread is not None:
            return self
        self._selector = selectors.DefaultSelector()
        self._wake_r, self._wake_w = socket.socketpair()
        self._wake_r.setblocking(False)
        self._wake_w.setblocking(False)
        self._selector.register(self._wake_r, selectors.EVENT_READ, None)
        self._stopping = False
        self._thread = threading.Thread(target=self._loop, name="fakepj-bridge", daemon=True)
        self._thread.start()
        return self

    def stop(self):
        """Close every session's sockets and stop the I/O thread."""
        if self._thread is None:
            return
        with self._lock:
            ids = list(self._sessions)
        for session_id in ids:
            with contextlib.suppress(BridgeError):
                self.close_session(session_id)
        self._stopping = True
        self._wake()
        self._thread.join(timeout=5)
        self._thread = None
        with contextlib.suppress(OSError):
            self._selector.close()
        for sock in (self._wake_r, self._wake_w):
            with contextlib.suppress(OSError):
                sock.close()
        with self._cond:
            self._cond.notify_all()

    def _wake(self):
        with contextlib.suppress(OSError):
            self._wake_w.send(b"x")

    def _in_io(self, fn):
        """Run fn in the I/O thread (every selector change happens there) and return its result."""
        if self._thread is None:
            raise BridgeError("the bridge is not running")
        if threading.current_thread() is self._thread:
            return fn()
        done = threading.Event()
        box = {}

        def run():
            try:
                box["result"] = fn()
            except BaseException as error:  # handed to the caller's thread
                box["error"] = error
            finally:
                done.set()

        with self._lock:
            self._commands.append(run)
        self._wake()
        if not done.wait(10):
            raise BridgeError("the bridge's I/O thread did not answer")
        if "error" in box:
            raise box["error"]
        return box.get("result")

    # -- time and events -------------------------------------------------------------------------------------------

    def _now_ms(self, session):
        return int((self.clock() - session.started) * 1000.0 * session.scale)

    def _real_s(self, session, fake_s):
        return fake_s / session.scale

    def _emit(self, session, kind, **fields):
        with self._cond:
            if session.closed:
                return
            if len(session.events) >= MAX_EVENTS:
                session.dropped += 1
                return
            event = {"at_ms": self._now_ms(session), "kind": kind}
            event.update({k: v for k, v in fields.items() if v is not None})
            session.events.append(event)
            self._cond.notify_all()

    # -- lookups ---------------------------------------------------------------------------------------------------

    def _session(self, session_id):
        with self._lock:
            session = self._sessions.get(session_id)
        if session is None or session.closed:
            raise BridgeError("no such bridge session: %r" % (session_id,))
        return session

    def _projector(self, pj):
        info = self.lookup(pj)
        bind = info.get("bind") or LOOPBACK
        try:
            loopback = ipaddress.ip_address(bind).is_loopback
        except ValueError:
            loopback = False
        if not loopback:
            raise BridgeError(
                "projector %s listens on %s: the bridge routes only to fakes on 127.0.0.1" % (info.get("id"), bind)
            )
        return info

    def _target(self, session, host, port, proto):
        """(route kind, projector info or None, loopback port or None) for a host:port of the driver's."""
        route = session.routes.get(host)
        if route is None:
            return "silent", None, None
        if route["kind"] != "fake":
            return route["kind"], None, None
        info = self._projector(route["pj"])
        ports = info.get("ports") or {}
        real = None
        if proto == "tcp" and port == PJLINK_PORT:
            real = ports.get("pjlink")
        elif proto == "tcp" and port == K01_PORT:
            real = ports.get("k01")
        elif proto == "udp" and port == PJLINK_PORT:
            real = ports.get("udp")
        elif proto == "udp" and port in WOL_PORTS:
            wol = ports.get("wol") or []
            real = wol[0] if wol else None
        if not real:
            # A TCP port nothing listens on: refused while the projector's network answers (its 4660 port is not
            # silent), as Linux under Android does and as the Lua fake rules (§7.5); a datagram there is lost.
            modes = info.get("modes") or {}
            if proto == "tcp" and modes.get("k01", "silent") != "silent":
                return "refused", info, None
            return "silent", info, None
        return "fake", info, int(real)

    @staticmethod
    def _from_port(info, real_port):
        """The port a datagram from the projector came from, as the driver would see it."""
        ports = (info or {}).get("ports") or {}
        if real_port in (ports.get("udp"), ports.get("pjlink")):
            return PJLINK_PORT
        if real_port == ports.get("k01"):
            return K01_PORT
        return real_port

    # -- requests --------------------------------------------------------------------------------------------------

    def open(self, scale=None):
        scale = self.default_scale if scale is None else scale
        if isinstance(scale, bool) or not isinstance(scale, (int, float)) or not scale > 0:
            raise BridgeError("scale must be a number above 0")
        with self._lock:
            if self._thread is None:
                raise BridgeError("the bridge is not running")
            if len(self._sessions) >= MAX_SESSIONS:
                raise BridgeError("too many bridge sessions (%d); close one" % MAX_SESSIONS)
            session_id = "s%d" % self._next_session
            self._next_session += 1
            session = _Session(session_id, float(scale), self.clock())
            self._sessions[session_id] = session
        return {"session": session_id, "now_ms": self._now_ms(session), "scale": session.scale}

    def route(self, session_id, host, pj=None, kind="fake"):
        session = self._session(session_id)
        host = _label(host)
        if kind not in ROUTE_KINDS:
            raise BridgeError("kind must be one of %s" % ", ".join(ROUTE_KINDS))
        pj_id = None
        if kind == "fake":
            pj_id = self._projector(pj).get("id")
        self._in_io(lambda: self._set_route(session, host, kind, pj_id))
        return {"ok": True}

    def _set_route(self, session, host, kind, pj_id):
        self._drop_host_udp(session, host)
        with self._lock:
            if kind == "fake":
                session.routes[host] = {"kind": kind, "pj": pj_id}
            else:
                session.routes[host] = {"kind": kind, "pj": None}
            ports = sorted(session.listens)
        if kind == "fake":
            for port in ports:
                self._listener(session, port, host)

    def move_host(self, pj_id, host, keep=(), dry_run=False):
        """The projector moved to `host` (the `address` event, or a reset back to its own): in every session its fake
        routes follow, the old address goes silent, except the routes at the labels in `keep`, its other addresses
        (a dual-homed projector keeps them, as the model's `hosts` and the Lua fake do). The same label check as
        route() applies, and a move onto an address another projector is routed at is refused (BridgeError)
        instead of replacing that route; nothing is changed before every check has passed, and `dry_run` stops
        there. How many routes moved (would move)."""
        host = _label(host)
        keep = {_ipv4(label, "keep") for label in keep}
        with self._lock:
            sessions = [s for s in self._sessions.values() if not s.closed]
        plan = []
        for session in sessions:
            with self._lock:
                leaving = [
                    h
                    for h, r in session.routes.items()
                    if r["kind"] == "fake" and r["pj"] == pj_id and h != host and h not in keep
                ]
                taken = session.routes.get(host)
            if leaving and taken is not None and taken["kind"] == "fake" and taken["pj"] != pj_id:
                raise BridgeError(
                    "%s is already routed to projector %s: a move onto it would replace that" % (host, taken["pj"])
                )
            plan.extend((session, old_host) for old_host in leaving)
        if dry_run:
            return len(plan)
        for session, old_host in plan:

            def move(session=session, old_host=old_host):
                self._drop_host_udp(session, old_host)
                with self._lock:
                    session.routes.pop(old_host, None)
                self._set_route(session, host, "fake", pj_id)

            self._in_io(move)
        return len(plan)

    def connect(self, session_id, host, port):
        session = self._session(session_id)
        host = _ipv4(host)
        port = _port(port)
        with self._lock:
            if session.next_conn > MAX_CONNECTIONS:
                raise BridgeError("too many connections in this session (%d)" % MAX_CONNECTIONS)
            conn = _Conn(session, "c%d" % session.next_conn, host, port)
            session.next_conn += 1
            session.conns[conn.id] = conn
        kind, _info, real = self._target(session, host, port, "tcp")
        conn.deadline = self.clock() + self._real_s(session, TIMEOUT_S)
        if kind == "refused":
            conn.state = "closed"
            self._emit(session, "refused", id=conn.id)
        elif kind == "fake":
            try:
                self._in_io(lambda: self._start_connect(conn, real))
            except OSError:
                with self._lock:
                    session.conns.pop(conn.id, None)
                conn.state = "closed"
                raise
        else:
            self._wake()  # a pending connect with no socket: the I/O thread times it out
        return {"id": conn.id}

    def _start_connect(self, conn, real_port):
        address = _loopback((LOOPBACK, real_port))
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        try:
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            sock.setblocking(False)
            code = sock.connect_ex(address)
        except OSError:
            sock.close()
            raise
        conn.sock = sock
        if code == 0:
            self._connected(conn)
        elif code in (errno.EINPROGRESS, errno.EWOULDBLOCK, errno.EALREADY):
            self._selector.register(sock, selectors.EVENT_WRITE, ("tcp", conn))
        else:
            self._failed(conn, code, registered=False)

    def _connected(self, conn):
        conn.state = "open"
        conn.deadline = None
        conn.sock.settimeout(SEND_TIMEOUT_S)
        try:
            self._selector.modify(conn.sock, selectors.EVENT_READ, ("tcp", conn))
        except KeyError:
            self._selector.register(conn.sock, selectors.EVENT_READ, ("tcp", conn))
        self._emit(conn.session, "connected", id=conn.id)

    def _failed(self, conn, code, registered=True):
        kind = "refused" if code in REFUSED_ERRNOS else "timeout" if code in TIMEOUT_ERRNOS else "reset"
        self._close_conn(conn, registered=registered)
        if code in (errno.ECONNRESET, errno.EPIPE):
            # A reset that came before the I/O thread saw the connect complete: the handshake did complete (an
            # RST to a SYN is a refusal), so the driver sees it connect, then reset.
            self._emit(conn.session, "connected", id=conn.id)
        self._emit(conn.session, kind, id=conn.id)

    def _close_conn(self, conn, registered=True, rst=False, drain=False):
        with conn.lock:
            conn.state = "closed"
            conn.deadline = None
            sock, conn.sock = conn.sock, None
        if sock is None:
            return
        if registered:
            with contextlib.suppress(KeyError, ValueError, OSError):
                self._selector.unregister(sock)
        if drain and not rst:
            # Unread bytes in the receive queue would turn the close into an RST: read them first.
            with contextlib.suppress(OSError):
                sock.setblocking(False)
                while sock.recv(65536):
                    pass
        if rst:
            with contextlib.suppress(OSError):
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        with contextlib.suppress(OSError):
            sock.close()

    def send(self, session_id, conn_id, data_b64):
        session = self._session(session_id)
        data = _decode(data_b64)
        with self._lock:
            conn = session.conns.get(conn_id)
        if conn is None:
            raise BridgeError("no such connection: %r" % (conn_id,))
        with conn.lock:
            if conn.state != "open" or conn.sock is None:
                return {"ok": False, "error": "connection %s is %s" % (conn_id, conn.state)}
            try:
                conn.sock.sendall(data)
            except OSError as error:
                # The I/O thread reports the end (reset or closed) when it reads it.
                return {"ok": False, "error": "send failed: %s" % error}
        return {"ok": True}

    def close(self, session_id, conn_id, rst=False):
        session = self._session(session_id)
        with self._lock:
            conn = session.conns.get(conn_id)
        if conn is None:
            raise BridgeError("no such connection: %r" % (conn_id,))
        if conn.state == "closed" and conn.sock is None:
            return {"ok": True}
        self._in_io(lambda: self._close_conn(conn, registered=True, rst=bool(rst), drain=True))
        return {"ok": True}

    def _new_udp(self, session, host, port, listener):
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            sock.bind(_loopback((LOOPBACK, 0)))
            sock.setblocking(False)
        except OSError:
            sock.close()
            raise
        udp = _Udp(session, host, port if listener else sock.getsockname()[1], sock, listener, next(self._udp_seq))
        self._selector.register(sock, selectors.EVENT_READ, ("udp", udp))
        with self._lock:
            self._udp_by_port[sock.getsockname()[1]] = udp
        return udp

    def _listener(self, session, port, host):
        """The loopback socket standing for the driver's UDP `port` towards `host` (I/O thread)."""
        key = ("listen", port, host)
        udp = session.udp.get(key)
        if udp is not None:
            return udp
        udp = self._new_udp(session, host, port, listener=True)
        session.udp[key] = udp
        route = session.routes.get(host) or {}
        if port == PJLINK_PORT and route.get("kind") == "fake":
            self._repoint(route["pj"])
        return udp

    def _repoint(self, pj_id, force=False):
        """Point a projector's notifications at the oldest 4352 listener routed to it, or back at the run's own
        target when there is none (I/O thread). `force`: the listener it was pointed at has just closed."""
        if self.notify is None:
            return
        best = None
        with self._lock:
            sessions = list(self._sessions.values())
        for session in sessions:
            for key, udp in list(session.udp.items()):
                if key[0] != "listen" or key[1] != PJLINK_PORT:
                    continue
                route = session.routes.get(key[2]) or {}
                if route.get("kind") == "fake" and route.get("pj") == pj_id and (best is None or udp.seq < best.seq):
                    best = udp
        if best is self._pointed.get(pj_id) and not force:
            return
        self._pointed[pj_id] = best
        with contextlib.suppress(Exception):
            self.notify(pj_id, (LOOPBACK, best.sock.getsockname()[1]) if best is not None else None)

    def _close_udp(self, udp):
        with contextlib.suppress(KeyError, ValueError, OSError):
            self._selector.unregister(udp.sock)
        with contextlib.suppress(OSError):
            port = udp.sock.getsockname()[1]
            with self._lock:
                if self._udp_by_port.get(port) is udp:
                    del self._udp_by_port[port]
        with contextlib.suppress(OSError):
            udp.sock.close()
        for pj_id in [pj for pj, pointed in self._pointed.items() if pointed is udp]:
            self._pointed[pj_id] = None
            self._repoint(pj_id, force=True)

    def _drop_host_udp(self, session, host):
        for key in [k for k in session.udp if k[-1] == host]:
            self._close_udp(session.udp.pop(key))

    def udp_listen(self, session_id, port):
        session = self._session(session_id)
        port = _port(port)

        def listen():
            with self._lock:
                if port in session.listens:
                    raise BridgeError("the session already listens on UDP %d (one listener per port)" % port)
                session.listens.add(port)
                hosts = [h for h, r in session.routes.items() if r["kind"] == "fake"]
            for host in hosts:
                self._listener(session, port, host)

        self._in_io(listen)
        return {"ok": True}

    def udp_unlisten(self, session_id, port):
        session = self._session(session_id)
        port = _port(port)

        def unlisten():
            with self._lock:
                session.listens.discard(port)
            for key in [k for k in session.udp if k[0] == "listen" and k[1] == port]:
                self._close_udp(session.udp.pop(key))

        self._in_io(unlisten)
        return {"ok": True}

    def udp_send(self, session_id, host, port, data_b64, broadcast=False, source_port=None):
        session = self._session(session_id)
        host = _ipv4(host)
        port = _port(port)
        data = _decode(data_b64)
        if len(data) > MAX_DATAGRAM:
            raise BridgeError("a datagram holds at most %d bytes" % MAX_DATAGRAM)
        if source_port is not None:
            source_port = _port(source_port, "source_port")
        with self._lock:
            if _is_broadcast(host):
                hosts = [h for h, r in session.routes.items() if r["kind"] == "fake" and _in_directed(h, host)]
            else:
                hosts = [host]
        broadcasting = _is_broadcast(host)
        plan = []
        for target_host in sorted(hosts):
            kind, info, real = self._target(session, target_host, port, "udp")
            if kind != "fake":
                continue
            if broadcasting and (info or {}).get("srch_filtered") and SEARCH_TAG in data:
                continue  # FM1: the network drops a broadcast search (a unicast one gets through)
            plan.append((target_host, real))

        def send_all():
            sent = 0
            for target_host, real in plan:
                if source_port is not None and source_port in session.listens:
                    udp = self._listener(session, source_port, target_host)
                else:
                    udp = session.udp.get(("send", target_host))
                    if udp is None:
                        udp = self._new_udp(session, target_host, None, listener=False)
                        session.udp[("send", target_host)] = udp
                try:
                    udp.sock.sendto(data, _loopback((LOOPBACK, real)))
                    sent += 1
                except OSError:
                    pass  # a datagram is a hint; a full buffer loses it
            return sent

        delivered = self._in_io(send_all) if plan else 0
        return {"ok": True, "delivered": delivered}

    def inject(self, from_host, data, port=PJLINK_PORT, from_port=PJLINK_PORT, session_id=None):
        """A forged datagram: every session that listens on UDP `port` (or the one named) hears `data` from
        `from_host`; how many did."""
        from_host = _label(from_host, "from_host")
        port = _port(port)
        from_port = _port(from_port, "from_port")
        data = bytes(data)
        if len(data) > MAX_DATAGRAM:
            raise BridgeError("a datagram holds at most %d bytes" % MAX_DATAGRAM)
        if session_id is not None:
            sessions = [self._session(session_id)]
        else:
            with self._lock:
                sessions = [s for s in self._sessions.values() if not s.closed]
        delivered = 0
        for session in sessions:
            with self._lock:
                listening = port in session.listens
            if listening:
                self._emit(session, "datagram", data_b64=_encode(data), port=port, from_host=from_host,
                           from_port=from_port)  # fmt: skip
                delivered += 1
        return delivered

    def search_reply_port(self, src):
        """Where a search reply the projector addressed to port 4352 of `src` goes: None when `src` is no socket
        of the bridge's (the reply goes where the projector sent it), 0 when no listener can carry it, else the
        real port of the driver's 4352 listener towards the host the search went to (see the module text)."""
        if not src or src[0] != LOOPBACK:
            return None
        with self._lock:
            udp = self._udp_by_port.get(src[1])
        if udp is None:
            return None
        listener = udp.session.udp.get(("listen", PJLINK_PORT, udp.host))
        if listener is None:
            return 0
        with contextlib.suppress(OSError):
            return listener.sock.getsockname()[1]
        return 0

    def poll(self, session_id, wait_ms=0):
        session = self._session(session_id)
        if isinstance(wait_ms, bool) or not isinstance(wait_ms, (int, float)) or wait_ms < 0:
            raise BridgeError("wait_ms must be a number of milliseconds, 0 or more")
        wait_s = min(float(wait_ms), MAX_WAIT_MS) / 1000.0
        end = time.monotonic() + wait_s
        with self._cond:
            while not session.events and not session.closed and not self._stopping:
                left = end - time.monotonic()
                if left <= 0:
                    break
                self._cond.wait(left)
            events, session.events = session.events, []
            dropped, session.dropped = session.dropped, 0
            answer = {"now_ms": self._now_ms(session), "events": events}
        if dropped:
            answer["dropped"] = dropped
        return answer

    def close_session(self, session_id):
        session = self._session(session_id)

        def close_all():
            for conn in list(session.conns.values()):
                self._close_conn(conn, registered=True)
            for key in list(session.udp):
                self._close_udp(session.udp.pop(key))

        if self._thread is not None and not self._stopping:
            with contextlib.suppress(BridgeError):
                self._in_io(close_all)
        with self._cond:
            session.closed = True
            self._sessions.pop(session.id, None)
            self._cond.notify_all()
        return {"ok": True}

    def sessions(self):
        with self._lock:
            return sorted(self._sessions)

    # -- the HTTP side ---------------------------------------------------------------------------------------------

    def dispatch(self, route, body):
        """(status, answer) of POST /bridge<route>."""
        body = body or {}
        session = body.get("session")
        try:
            if route == "/open":
                return 200, self.open(body.get("scale"))
            if route == "/route":
                return 200, self.route(session, body.get("host"), body.get("pj"), body.get("kind", "fake"))
            if route == "/connect":
                return 200, self.connect(session, body.get("host"), body.get("port"))
            if route == "/send":
                return 200, self.send(session, body.get("id"), body.get("data_b64"))
            if route == "/close":
                return 200, self.close(session, body.get("id"), bool(body.get("rst")))
            if route == "/udp_send":
                return 200, self.udp_send(
                    session,
                    body.get("host"),
                    body.get("port"),
                    body.get("data_b64"),
                    bool(body.get("broadcast")),
                    body.get("source_port"),
                )
            if route == "/udp_listen":
                return 200, self.udp_listen(session, body.get("port"))
            if route == "/udp_unlisten":
                return 200, self.udp_unlisten(session, body.get("port"))
            if route == "/inject":
                data = _decode(body.get("data_b64"))
                return 200, {
                    "ok": True,
                    "delivered": self.inject(
                        body.get("from_host"),
                        data,
                        body.get("port", PJLINK_PORT),
                        body.get("from_port", PJLINK_PORT),
                        session,
                    ),
                }
            if route == "/poll":
                return 200, self.poll(session, body.get("wait_ms", 0))
            if route == "/close_session":
                return 200, self.close_session(session)
        except (BridgeError, LookupError, TypeError, ValueError) as error:
            text = error.args[0] if isinstance(error, KeyError) and error.args else str(error)
            return 400, {"error": "%s: %s" % (error.__class__.__name__, text)}
        except OSError as error:
            return 400, {"error": "OSError: %s" % error}
        return 404, {"error": "no such bridge request: POST /bridge%s" % route}

    # -- the I/O thread --------------------------------------------------------------------------------------------

    def _loop(self):
        while not self._stopping:
            timeout = self._next_timeout()
            try:
                ready = self._selector.select(timeout)
            except OSError:
                ready = []
            for key, mask in ready:
                if key.data is None:
                    with contextlib.suppress(OSError):
                        while self._wake_r.recv(4096):
                            pass
                    continue
                kind, item = key.data
                try:
                    if kind == "tcp":
                        self._on_tcp(item, mask)
                    else:
                        self._on_udp(item)
                except OSError:
                    pass
            self._run_commands()
            self._expire()
        self._run_commands()

    def _run_commands(self):
        with self._lock:
            commands, self._commands = self._commands, []
        for run in commands:
            run()

    def _next_timeout(self):
        now = self.clock()
        soonest = 0.5
        with self._lock:
            if self._commands:
                return 0
            for session in self._sessions.values():
                for conn in session.conns.values():
                    if conn.state == "pending" and conn.deadline is not None:
                        soonest = min(soonest, max(0.0, conn.deadline - now))
        return soonest

    def _expire(self):
        now = self.clock()
        expired = []
        with self._lock:
            for session in self._sessions.values():
                for conn in session.conns.values():
                    if conn.state == "pending" and conn.deadline is not None and conn.deadline <= now:
                        expired.append(conn)
        for conn in expired:
            self._close_conn(conn, registered=True)
            self._emit(conn.session, "timeout", id=conn.id)

    def _on_tcp(self, conn, mask):
        if conn.sock is None:
            return
        if conn.state == "pending":
            if not mask & selectors.EVENT_WRITE:
                return
            code = conn.sock.getsockopt(socket.SOL_SOCKET, socket.SO_ERROR)
            if code == 0:
                self._connected(conn)
            else:
                self._failed(conn, code)
            return
        try:
            data = conn.sock.recv(65536)
        except (BlockingIOError, InterruptedError, TimeoutError):
            return
        except ConnectionResetError:
            self._close_conn(conn)
            self._emit(conn.session, "reset", id=conn.id)
            return
        except OSError:
            self._close_conn(conn)
            self._emit(conn.session, "reset", id=conn.id)
            return
        if not data:
            self._close_conn(conn)
            self._emit(conn.session, "closed", id=conn.id)
            return
        self._emit(conn.session, "data", id=conn.id, data_b64=_encode(data))

    def _on_udp(self, udp):
        for _ in range(64):
            try:
                data, source = udp.sock.recvfrom(MAX_DATAGRAM)
            except (BlockingIOError, InterruptedError):
                return
            except OSError:
                return
            session = udp.session
            route = session.routes.get(udp.host) or {}
            info = None
            if route.get("kind") == "fake":
                with contextlib.suppress(LookupError, BridgeError):
                    info = self._projector(route["pj"])
            self._emit(
                session,
                "datagram",
                data_b64=_encode(data),
                port=udp.port,
                from_host=udp.host,
                from_port=self._from_port(info, source[1]),
            )
