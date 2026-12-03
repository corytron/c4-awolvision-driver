"""Port modes for the fake projector's TCP servers (docs/fake-projector-design.md §1.2, §7.1).

What a client sees of a port is one of four modes, made by the kernel rather than imitated:
  serve    a listening socket (backlog 50, SO_REUSEADDR) whose connections the server accepts
  backlog  the same socket, accept paused: connects complete and wait, in arrival order, for the server
  refused  the port held by a bound socket that does not listen, so a SYN gets an RST and no other process
           takes the port; going there from a listening socket closes it (the kernel resets the connections
           waiting in its queue) and binds the non-listening one at once; a failed bind is retried every
           RETRY_S by the caller (apply() again) and reported
  silent   the listening socket's backlog set to 0 (listen(0) again) and its accept queue kept full, by the
           connections already waiting or else by one filler connection the port opens to itself, with
           accept paused: Linux then drops new SYNs and clients' connects time out, with no privilege and no
           firewall rule. Leaving it: listen(50), accept the filler and close it, and reset (SO_LINGER 0) the
           connections that were waiting when asked to (they predate the wake, PJ8)

silent_supported() checks the technique once per process (a connect to a silent listener must time out within
SELF_TEST_S); where it does not, set_mode("silent") gives `refused` instead and the server reports
silent_supported false.

The queue length comes from TCP_INFO on the listening socket (Linux reports a listener's accept queue in
tcpi_unacked and its limit in tcpi_sacked).

Addresses. Nothing of the fake binds the wildcard address ('' or 0.0.0.0) except the two live-mode listeners that
must hear broadcasts (pjlink.search_listen_address, wol.listen_address): bind_address() is the check every other
bind goes through, and senders bind the one address that routes to their peer (source_address) or nothing at all.

API:
  bind_address(host, live=False) -> host, or ValueError for the wildcard (always) or for anything but 127.0.0.1
      without live
  source_address(host) -> the local address that routes to `host` (127.0.0.1 for a loopback host)
  silent_supported() -> bool (cached)
  rst_close(sock); unread(sock) -> True when the kernel holds bytes the server never read (its close is an RST)
  TcpPort(host, port=0, *, silent=None)
    .port, .mode, .host; .set_mode(mode, reset_waiting=False) -> {"mode", "reset": n, "error": text|None}
    .accept() -> (sock, (host, port)) or None (only in serve); .wait(timeout) -> True when one is waiting
    .move(port) -> the new port (the mode is kept); .close()
"""

import errno
import select
import socket
import struct
import threading
import time

BACKLOG = 50
RETRY_S = 0.05
SELF_TEST_S = 0.3
FILLER_WAIT_S = 0.5
MODES = ("serve", "backlog", "refused", "silent")

LOOPBACK = "127.0.0.1"
WILDCARDS = ("", "0.0.0.0")

_self_test = {}
_self_test_lock = threading.Lock()


def bind_address(host, live=False):
    """The one address a socket of the fake may bind: never the wildcard; without `live`, only 127.0.0.1."""
    host = "" if host is None else str(host)
    if host in WILDCARDS:
        raise ValueError("refusing to bind every interface (%r): the fake binds one address" % host)
    if not live and host != LOOPBACK:
        raise ValueError("binding %s needs live=True (tests and every other run bind 127.0.0.1)" % host)
    return host


def is_loopback(host):
    return host == "localhost" or str(host).startswith("127.")


def source_address(host):
    """The local address that routes to `host`, for a sender that must bind one: connecting a UDP socket only looks
    the route up (nothing is sent). 127.0.0.1 for a loopback host."""
    if is_loopback(host):
        return LOOPBACK
    probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        probe.connect((host, 9))
        return probe.getsockname()[0]
    finally:
        probe.close()


def rst_close(sock):
    """Close with an RST (SO_LINGER on, 0 s)."""
    try:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
    except OSError:
        pass
    try:
        sock.close()
    except OSError:
        pass


def quiet_close(sock):
    if sock is None:
        return
    try:
        sock.close()
    except OSError:
        pass


def unread(sock):
    """True when bytes wait unread in the kernel (closing then sends an RST); False at end of file or when none."""
    try:
        data = sock.recv(1, socket.MSG_PEEK | socket.MSG_DONTWAIT)
    except (BlockingIOError, InterruptedError):
        return False
    except OSError:
        return False
    return bool(data)


def queue_length(listener):
    """(waiting, limit) of a listening socket's accept queue, from TCP_INFO; (None, None) when unknown."""
    try:
        info = listener.getsockopt(socket.IPPROTO_TCP, socket.TCP_INFO, 104)
        return struct.unpack_from("II", info, 24)
    except (OSError, struct.error, AttributeError):
        return (None, None)


def _bind_listener(host, port, backlog=BACKLOG):
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        sock.bind((host, port))
        sock.listen(backlog)
        sock.setblocking(False)
    except OSError:
        sock.close()
        raise
    return sock


def _bind_holder(host, port):
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        sock.bind((host, port))
    except OSError:
        sock.close()
        raise
    return sock


def _connect_filler(listener):
    """Connect to `listener` at its address; the client socket once the handshake completed, else None."""
    host, port = listener.getsockname()[:2]  # one address: listeners never bind the wildcard (bind_address)
    filler = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    filler.setblocking(False)
    try:
        filler.connect((host, port))
    except (BlockingIOError, InterruptedError):
        pass
    except OSError:
        filler.close()
        return None
    _, writable, _ = select.select([], [filler], [], FILLER_WAIT_S)
    if not writable or filler.getsockopt(socket.SOL_SOCKET, socket.SO_ERROR) != 0:
        rst_close(filler)
        return None
    return filler


def silent_supported():
    """Whether a full accept queue makes Linux drop new SYNs here (checked once per process)."""
    with _self_test_lock:
        if "ok" in _self_test:
            return _self_test["ok"]
        ok = False
        listener = filler = probe = None
        try:
            listener = _bind_listener("127.0.0.1", 0)
            listener.listen(0)
            filler = _connect_filler(listener)
            if filler is not None:
                probe = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
                probe.settimeout(SELF_TEST_S)
                try:
                    probe.connect(listener.getsockname())
                except TimeoutError:
                    ok = True
                except OSError:
                    ok = False
        except OSError:
            ok = False
        finally:
            for s in (probe, filler):
                if s is not None:
                    rst_close(s)
            if listener is not None:
                quiet_close(listener)
        _self_test["ok"] = ok
        return ok


class TcpPort:
    """One TCP port and its mode. set_mode, accept and move may be called from different threads."""

    def __init__(self, host, port=0, *, silent=None):
        self.host = bind_address(host, live=True)
        self._lock = threading.Lock()
        self._silent_ok = silent_supported() if silent is None else bool(silent)
        self.listener = _bind_listener(host, port)
        self.port = self.listener.getsockname()[1]
        self.holder = None  # the non-listening socket of `refused`
        self.filler = None  # the client end of the filler connection of `silent`
        self.mode = "serve"

    @property
    def silent_ok(self):
        return self._silent_ok

    @property
    def pending(self):
        """True when a bind failed and the mode is not really shown yet (the caller retries set_mode)."""
        if self.mode == "refused":
            return self.holder is None
        return self.listener is None

    def _close_listener(self):
        """Close the listening socket: the kernel resets the connections in its queue. Their number."""
        waiting = 0
        if self.listener is not None:
            waiting, _ = queue_length(self.listener)
            # shutdown first: a thread in select() on the socket keeps it alive (and listening) past close().
            try:
                self.listener.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            quiet_close(self.listener)
            self.listener = None
        if self.filler is not None:
            rst_close(self.filler)
            self.filler = None
            waiting = max(0, (waiting or 0) - 1)
        return waiting or 0

    def _drain(self, reset):
        """Accept what waits in the queue: the filler is closed; the others are reset when `reset`, else left (we
        stop at the first one that is not the filler). The number reset."""
        count = 0
        filler_addr = self.filler.getsockname() if self.filler is not None else None
        if filler_addr is None and not reset:
            return 0
        while True:
            try:
                sock, addr = self.listener.accept()
            except (BlockingIOError, InterruptedError):
                break
            except OSError:
                break
            if filler_addr is not None and addr[:2] == filler_addr[:2]:
                rst_close(sock)
                rst_close(self.filler)
                self.filler = None
                filler_addr = None
                if not reset:
                    break
                continue
            rst_close(sock)
            count += 1
        if self.filler is not None:
            rst_close(self.filler)
            self.filler = None
        return count

    def set_mode(self, mode, reset_waiting=False):
        """Make the port show `mode`. Returns {"mode": the mode now shown, "reset": connections reset,
        "error": the bind error that kept the port from changing, or None}."""
        if mode not in MODES:
            raise ValueError("no port mode %r" % mode)
        if mode == "silent" and not self._silent_ok:
            mode = "refused"
        with self._lock:
            result = {"mode": self.mode, "reset": 0, "error": None}
            old = self.mode
            if mode == old and not self.pending:
                return result
            try:
                if mode == "refused":
                    result["reset"] = self._close_listener()
                    quiet_close(self.holder)
                    self.holder = None
                    self.holder = _bind_holder(self.host, self.port)
                elif old == "refused" or self.listener is None:
                    quiet_close(self.holder)
                    self.holder = None
                    self.listener = _bind_listener(self.host, self.port, 0 if mode == "silent" else BACKLOG)
                    if mode == "silent":
                        self._fill()
                elif mode == "silent":
                    self.listener.listen(0)
                    self._fill()
                elif old == "silent":
                    self.listener.listen(BACKLOG)
                    result["reset"] = self._drain(reset_waiting)
                self.mode = mode
            except OSError as e:
                result["error"] = "%s: %s" % (errno.errorcode.get(e.errno, "error"), e.strerror or e)
                if self.listener is None and self.holder is None:
                    self.mode = mode  # the old socket is gone: `pending` until a retry binds the new one
                return dict(result, mode=self.mode)
            result["mode"] = self.mode
            return result

    def _fill(self):
        waiting, _ = queue_length(self.listener)
        if waiting:
            return
        self.filler = _connect_filler(self.listener)

    def reset_queue(self):
        """Reset (SO_LINGER 0) every connection waiting in the queue, the filler aside; how many."""
        with self._lock:
            if self.listener is None:
                return 0
            return self._drain(True) if self.filler is None else 0

    def wait(self, timeout):
        """Wait up to `timeout` for a connection to accept; True when one waits (in serve)."""
        listener = self.listener
        if listener is None or self.mode != "serve":
            time.sleep(timeout)
            return False
        try:
            readable, _, _ = select.select([listener], [], [], timeout)
        except (OSError, ValueError):
            return False
        return bool(readable)

    def accept(self):
        """The next waiting connection, only in serve; None otherwise."""
        with self._lock:
            if self.mode != "serve" or self.listener is None:
                return None
            try:
                sock, addr = self.listener.accept()
            except (BlockingIOError, InterruptedError):
                return None
            except OSError:
                return None
        sock.setblocking(True)
        return sock, addr[:2]

    def move(self, port):
        """Listen on another port (0: any free one), keeping the mode; the connections waiting on the old one are
        reset. The new port."""
        with self._lock:
            mode = self.mode
            self._close_listener()
            quiet_close(self.holder)
            self.holder = None
            if mode == "refused":
                self.holder = _bind_holder(self.host, port)
                self.port = self.holder.getsockname()[1]
            else:
                self.listener = _bind_listener(self.host, port, 0 if mode == "silent" else BACKLOG)
                self.port = self.listener.getsockname()[1]
                if mode == "silent":
                    self._fill()
            return self.port

    def close(self):
        with self._lock:
            self._close_listener()
            quiet_close(self.holder)
            self.holder = None
