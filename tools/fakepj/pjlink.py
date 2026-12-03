"""The fake projector's PJLink server: the one thread on TCP 4352, the holder client and UDP 4352
(docs/fake-projector-design.md §2, §5).

PJ1: one thread accepts a connection, sends the greeting, reads one line, executes it, replies, closes, and only
then accepts the next; the others wait in the listen backlog (PJ2, net.TcpPort). A client that sends nothing holds
the thread for as long as it stays connected (PJ3). PJ5: the line reader reads up to READ_SIZE bytes at a time
until its buffer holds a line end (CR, LF or CR LF); bytes after the first line are dropped (logged `rx
verdict=discarded`), so a second line that came with the first is lost and the close is a FIN, while one that came
later is still unread at the close and the kernel sends an RST. With `pjlink.sessions` = kept the buffer is kept
for the next line instead. PJ4: an end of file before a line leaves the socket open (`end how=leak`, at most
MAX_LEAKED, the oldest closed first) unless `pjlink.close_on_eof`.

What a line means is the model's (Projector.pjlink_greeting, pjlink_line); this module does the I/O, the delays
(fake seconds divided by the time scale, during which the one thread stays busy, PJ7), the faults of §5 that act on
PJLink and the log. The owner is a server.ProjectorServer; see its helpers (log_conn, model_call, sleep, ...).

UDP 4352 (PU1 to PU6) is UdpServer: it reads every datagram and hands it to the owner, which asks the model
(Projector.udp_in) while the port answers and drops it otherwise; replies and notifications leave through send().

Holder (the `holder` and `wedged` faults): a client inside the fake that connects to its own PJLink port, reads
the greeting, sends nothing for `hold_s`, closes (or sends `ends_with`), waits `gap_s` and again, until the fault
is cleared or its uses are spent. Its connections are logged with `holder: true`. A wedged holder holds one
connection until the fault is cleared or the connection ends (the projector restarted), which ends the fault.
"""

import collections
import select
import socket
import threading
import time
import traceback

from . import faults as faults_mod
from . import net

READ_SIZE = 8192  # PJ5
MAX_LEAKED = 256  # PJ4 housekeeping
POLL_S = 0.02
SERVER_DIED = "server_died"  # the model's verdict for a line that kills the thread (pjlink.malformed_with_password)
HOLDER_CONNECT_S = 0.5
HOLDER_REPLY_S = 2.0
SERVER_SEES_END_S = 0.5
MAX_DATAGRAM = 65535


def _phase(phase):
    return lambda record: record["params"]["phase"] == phase


def find_line_end(buf):
    """(index of the line end, its length) in `buf`, or (None, 0): CR, LF or CR LF. A CR at the very end has length
    1 (an LF may follow later; the reader then skips it, as a buffered line reader does)."""
    for i, b in enumerate(buf):
        if b == 0x0D:
            if buf[i + 1 : i + 2] == b"\n":
                return i, 2
            return i, 1
        if b == 0x0A:
            return i, 1
    return None, 0


def parse_cmd(line):
    """(cmd, class digit) by PJ12's fixed positions: "POWR 0" and "1" from b"%1POWR 0"; (None, None) when too
    short."""
    if len(line) < 6:
        return None, None
    text = line.decode("latin-1")
    cmd = text[2:6]
    param = text[7:]
    return (cmd + " " + param if len(text) > 6 else cmd), text[1]


class Reader:
    """PJ5's line reader over one connection."""

    def __init__(self):
        self.buf = b""
        self.skip_lf = False

    def take_line(self):
        """(line, end bytes) from the buffer, or None when it holds no line end."""
        if self.skip_lf and self.buf[:1] == b"\n":
            self.buf = self.buf[1:]
        self.skip_lf = False
        i, n = find_line_end(self.buf)
        if i is None:
            return None
        line, end = self.buf[:i], self.buf[i : i + n]
        self.buf = self.buf[i + n :]
        if end == b"\r":
            self.skip_lf = True
        return line, end


class PJLinkServer:
    """The PJLink thread of one projector."""

    def __init__(self, owner):
        self.owner = owner
        self.leaked = collections.deque()
        self._stop = threading.Event()
        self._threads = []
        self.generation = 0
        self.busy = None  # the connection being served, for tests

    def start(self):
        self._spawn()
        return self

    def _spawn(self):
        name = "fakepj-pjlink-%s-%d" % (self.owner.id, self.generation)
        thread = threading.Thread(target=self._run, args=(self.generation,), name=name, daemon=True)
        self._threads.append(thread)
        thread.start()

    def restart(self):
        """pjlink.restart_on_connectivity = restart (PW11): a new thread serves the next client; the old one keeps
        the connection it holds and ends with it."""
        self.generation += 1
        self._threads = [t for t in self._threads if t.is_alive()]
        self._spawn()

    def stop(self):
        self._stop.set()
        for thread in list(self._threads):
            thread.join(timeout=5)
        while self.leaked:
            net.quiet_close(self.leaked.popleft()[1])

    @property
    def stopping(self):
        return self._stop.is_set()

    def _run(self, generation):
        try:
            self._accept_loop(generation)
        finally:
            self.owner.idle()

    def _accept_loop(self, generation):
        port = self.owner.tcp["pjlink"]
        while not self._stop.is_set() and generation == self.generation:
            self.owner.idle()
            if not port.wait(POLL_S):
                continue
            if generation != self.generation:
                break
            got = port.accept()
            if got is None:
                continue
            self.owner.acting()
            sock, peer = got
            conn = self.owner.new_conn("pjlink", sock, peer)
            self.busy = conn
            try:
                self._serve(conn)
            except Exception:  # one connection must not stop the server
                traceback.print_exc()
                self.owner.end_conn(conn, "rst", note="server error")
            finally:
                if conn.cut is None:  # a delay cut short by the stop
                    self.owner.end_conn(conn, "rst", note="stopping")
                if self.busy is conn:
                    self.busy = None
                self.owner.forget_conn(conn)

    # --- one connection ---------------------------------------------------------------------------------------

    def _serve(self, conn):
        o = self.owner
        with o.lock:
            fault = o.faults.find("greeting_delay", "pjlink")
            if fault is not None:
                o.faults.use(fault)
            greeting, pending = o.model_call(lambda m: m.pjlink_greeting(conn), "pjlink", conn)
            password = o.password()
            keep_on_eof = not o.switch("pjlink.close_on_eof", False)
            idle_s = o.switch("pjlink.session_idle_s", None)
        o.emit(pending)
        mark = faults_mod.mark(fault) if fault is not None else None
        if fault is not None and not o.sleep_until(conn.accepted_at + fault["params"]["ms"] / 1000.0, conn):
            return
        if not o.send(conn, greeting.data, "greeting", fault=mark):
            return
        seed = getattr(greeting, "seed", None)
        authed = not seed
        failed = False  # PJ11 (`fixed`): after ERRA the session waits for the client, then closes when idle
        reader = Reader()
        first = True
        while True:
            if failed or (authed and not first):
                timeout = idle_s
            elif not authed:
                timeout = getattr(greeting, "auth_timeout_s", None)
            else:
                timeout = None
            # From the last bytes written (the greeting, a reply), however late this thread gets here.
            deadline = None if timeout is None else (conn.last_tx_at or o.clock.now()) + timeout
            status, line, end = self._read_line(conn, reader, deadline)
            if status == "cut":
                return
            if status == "peer_rst":
                o.end_conn(conn, "peer_rst")
                return
            if status == "timeout":
                if not authed and not failed:
                    o.log_conn(conn, "rx", verdict="auth_timeout", note="no line in %ss" % timeout)
                    o.send(conn, b"PJLINK ERRA\r", "tx")
                o.close_conn(conn, reader_rest=reader.buf, note="session idle" if authed or failed else None)
                return
            if status == "eof" and not line:
                if keep_on_eof and first:
                    o.end_conn(conn, "leak", keep_socket=True)
                    self._leak(conn)
                    return
                o.end_conn(conn, "peer_fin")
                return
            # A line (or, at an end of file, the partial line).
            result = self._line(conn, line, end, seed if not authed else None, password, first, reader)
            first = False
            if result is None:
                return
            if seed and not authed:
                failed = result.verdict == "auth_failed"
                authed = not failed
            if status == "eof":
                if result.close == "keep":
                    o.end_conn(conn, "peer_fin")
                return
            if result.close != "keep":
                return

    def _read_line(self, conn, reader, deadline):
        """Read a line until the fake time `deadline` (None: forever): ("line", line, end) | ("eof", partial, b"")
        | ("timeout"|"cut"|"peer_rst", None, None)."""
        o = self.owner
        o.waiting(deadline)
        try:
            return self._read_line_until(conn, reader, deadline)
        finally:
            o.acting()

    def _read_line_until(self, conn, reader, deadline):
        o = self.owner
        while True:
            got = reader.take_line()
            if got is not None:
                conn.rx_at = o.clock.now()
                return "line", got[0], got[1]
            state = o.conn_state(conn)
            if state in ("rst", "abandon", "gone") or self._stop.is_set():
                if self._stop.is_set() and state not in ("rst", "abandon", "gone"):
                    o.end_conn(conn, "rst", note="stopping")
                return "cut", None, None
            if deadline is not None and o.clock.now() >= deadline:
                return "timeout", None, None
            if state != "serve":
                time.sleep(POLL_S)
                continue
            wait = POLL_S if deadline is None else max(0.0, min(POLL_S, o.real_s(deadline - o.clock.now())))
            try:
                readable, _, _ = select.select([conn.sock], [], [], wait)
            except (OSError, ValueError):
                continue
            if not readable:
                continue
            if o.conn_state(conn) != "serve":
                continue
            try:
                data = conn.sock.recv(READ_SIZE)
            except ConnectionResetError:
                return "peer_rst", None, None
            except OSError:
                if conn.cut:
                    return "cut", None, None
                return "peer_rst", None, None
            if not data:
                conn.rx_at = o.clock.now()
                partial, reader.buf = reader.buf, b""
                if reader.skip_lf and partial[:1] == b"\n":
                    partial = partial[1:]
                return "eof", partial, b""
            reader.buf += data

    def _line(self, conn, line, end, seed, password, first, reader):
        """Execute one line; the model's LineResult, or None when the connection ended here."""
        o = self.owner
        rx_ms = o.fake_ms(conn.rx_at)  # the rx entry carries the time the line was read
        body = line[32:] if seed else line
        guess_cmd, klass = parse_cmd(body)
        shown = o.redact_line(line + end, seed, password)
        with o.lock:
            before = o.faults.find("reply_delay", "pjlink", guess_cmd, where=_phase("before_action"))
            if before is not None:
                o.faults.use(before)
        if before is not None:
            o.log_conn(conn, "rx", bytes=shown, cmd=guess_cmd, cls=klass, fault=faults_mod.mark(before), t_ms=rx_ms)
            self._log_discarded(conn, reader)
            if not o.sleep_until(conn.rx_at + before["params"]["ms"] / 1000.0, conn):
                return None
        with o.lock:
            result, pending = o.model_call(lambda m: m.pjlink_line(conn, line, seed), "pjlink", conn)
            cmd = result.cmd if result.cmd is not None else guess_cmd
            after = lose = cut = None
            if before is None:
                after = o.faults.find("reply_delay", "pjlink", cmd, where=_phase("after_action"))
                lose = o.faults.find("lose_reply", "pjlink", cmd)
                cut = o.faults.find("reset_mid_reply", "pjlink", cmd) if lose is None else None
                for f in (after, lose, cut):
                    if f is not None:
                        o.faults.use(f)
        pre, ops = pending
        early, late = o.split_at(pre, rx_ms)  # the model's own steps, in time order around the rx
        o.emit(early)
        if before is None:
            altered = next((faults_mod.mark(f) for f in (after, lose, cut) if f is not None), None)
            shown = o.redact_line(line + end, seed, password, result.verdict)
            o.log_conn(conn, "rx", bytes=shown, cmd=cmd, cls=klass, verdict=result.verdict, fault=altered, t_ms=rx_ms)
            if result.close != "keep":
                self._log_discarded(conn, reader)
        o.emit(late)
        o.emit(ops)  # what the line did, logged now (right after its rx), whatever happens to the reply (#16)
        if result.verdict == SERVER_DIED:
            # 08 R2.1: an exception the thread does not catch; its socket is never closed. The port's mode from now
            # on is the model's (the service is back at the next network-up).
            o.end_conn(conn, "leak", keep_socket=True, note="the PJLink thread died")
            self._leak(conn)
            return None
        reply_first = getattr(result, "order", "act_first") == "reply_first"
        delay = float(getattr(result, "delay_s", 0) or 0)
        anchor = conn.rx_at + (before["params"]["ms"] / 1000.0 if before is not None else 0.0)
        if lose is not None:
            if not reply_first and not o.sleep_until(anchor + delay, conn):
                return None
            self._lost_reply(conn, lose, anchor + (0.0 if reply_first else delay))
            return None
        extra = after["params"]["ms"] / 1000.0 if after is not None else 0.0
        mark = faults_mod.mark(after) if after is not None else None
        if not o.reply(conn, result.reply, reply_first, delay, extra_s=extra, mark=mark, cut=cut, anchor=anchor):
            return None
        if result.reply is None or result.close != "keep":
            o.close_conn(conn, reader_rest=b"", note=None if result.reply is not None else "no reply")
        return result

    def _log_discarded(self, conn, reader):
        if reader.buf:
            rest, reader.buf = reader.buf, b""
            self.owner.log_conn(conn, "rx", bytes=rest, verdict="discarded", t_ms=self.owner.fake_ms(conn.rx_at))

    def _lost_reply(self, conn, fault, since):
        o = self.owner
        mark = faults_mod.mark(fault)
        then = faults_mod.param(fault, "then", "pjlink")
        if then == "rst":
            o.end_conn(conn, "rst", fault=mark)
        elif then == "hold":
            o.sleep_until(since + float(fault["params"].get("hold_s") or 0), conn)
            if conn.cut is None:
                o.close_conn(conn, reader_rest=b"", fault=mark, note="held, no reply")
        else:
            o.close_conn(conn, reader_rest=b"", fault=mark, note="no reply")

    def _leak(self, conn):
        self.leaked.append((conn.id, conn.sock))
        while len(self.leaked) > MAX_LEAKED:
            _, sock = self.leaked.popleft()
            net.quiet_close(sock)


def search_listen_address(bind, live):
    """Where UDP 4352 listens. Live: the wildcard 0.0.0.0, the one wildcard bind of the PJLink side, because it must
    receive the search a client broadcasts (PU2, `%2SRCH` to 255.255.255.255): Linux delivers a datagram sent to the
    limited broadcast address only to sockets bound to INADDR_ANY (or to that broadcast address), never to one bound
    to the host's own unicast address. Otherwise the run's one address (127.0.0.1)."""
    if live:
        return "0.0.0.0"
    return net.bind_address(bind, live)


class UdpServer:
    """UDP 4352 of one projector: reads every datagram; replies and notifications go out through send()."""

    def __init__(self, owner, host, port):
        self.owner = owner
        self.host = host
        self.sock = self._bind(host, port)
        self.port = self.sock.getsockname()[1]
        self._stop = threading.Event()
        self._thread = None

    @staticmethod
    def _bind(host, port):
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            # An ephemeral port (0) is bound without SO_REUSEADDR (see WolListener._bind): the kernel then
            # never hands the same port to another socket of the VM, REUSEADDR or not.
            if port:
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
            sock.bind((host, port))
        except OSError:
            sock.close()
            raise
        return sock

    def start(self):
        self._thread = threading.Thread(target=self._run, name="fakepj-udp-%s" % self.owner.id, daemon=True)
        self._thread.start()
        return self

    def _run(self):
        while not self._stop.is_set():
            sock = self.sock
            try:
                readable, _, _ = select.select([sock], [], [], POLL_S * 2.5)
            except (OSError, ValueError):
                if self._stop.wait(POLL_S):
                    break
                continue
            if not readable:
                continue
            try:
                data, src = sock.recvfrom(MAX_DATAGRAM)
            except OSError:
                continue
            try:
                self.owner.udp_datagram(data, src[:2])
            except Exception:  # one datagram must not stop the server
                traceback.print_exc()

    def send(self, data, dest):
        return self.sock.sendto(data, dest)

    def move(self, port):
        old = self.sock
        self.sock = self._bind(self.host, port)
        self.port = self.sock.getsockname()[1]
        old.close()
        return self.port

    def stop(self):
        self._stop.set()
        if self._thread is not None:
            self._thread.join(timeout=2)
        net.quiet_close(self.sock)


class Holder:
    """The holder client of one `holder` or `wedged` fault."""

    def __init__(self, owner, record):
        self.owner = owner
        self.record = record
        self.wedged = record["kind"] == "wedged"
        self._stop = threading.Event()
        self._thread = None
        self.sock = None
        self.rounds = 0

    def start(self):
        name = "fakepj-%s-%s-%d" % (self.record["kind"], self.owner.id, self.record["id"])
        self._thread = threading.Thread(target=self._run, name=name, daemon=True)
        self._thread.start()
        return self

    def stop(self):
        self._stop.set()
        if self._thread is not None and self._thread is not threading.current_thread():
            self._thread.join(timeout=5)

    @property
    def alive(self):
        return self._thread is not None and self._thread.is_alive()

    def _live(self):
        if self._stop.is_set() or self.owner.stopping:
            return False
        with self.owner.lock:
            return self.record in self.owner.faults.items

    def _server_saw_the_end(self, local_port, limit_s=SERVER_SEES_END_S):
        """After the holder closed: wait (real time, briefly) until the server has ended that connection too, so the
        next round, or an `advance` that ended this one, finds the log complete."""
        if local_port is None:
            return
        give_up = time.monotonic() + limit_s
        while time.monotonic() < give_up and not self.owner.stopping:
            if not any(c.peer[1] == local_port and c.cut is None for c in list(self.owner.conns["pjlink"])):
                return
            time.sleep(0.002)

    def _wait_abs(self, deadline, sock=None):
        self.owner.waiting(deadline)
        try:
            return self._wait_until(deadline, sock)
        finally:
            self.owner.acting()

    def _wait(self, fake_s, sock=None):
        """Wait `fake_s` fake seconds while the fault lives; with `sock`, also return early when the server ends it.
        Returns
        "live", "gone" (fault cleared or stopping) or "ended" (the server closed or reset the connection)."""
        clock = self.owner.clock
        deadline = clock.now() + fake_s
        self.owner.waiting(deadline)
        try:
            return self._wait_until(deadline, sock)
        finally:
            self.owner.acting()

    def _wait_until(self, deadline, sock):
        clock = self.owner.clock
        while True:
            if not self._live():
                return "gone"
            left = self.owner.real_s(deadline - clock.now())
            if left <= 0:
                return "live"
            if sock is None:
                time.sleep(min(POLL_S, left))
                continue
            try:
                readable, _, _ = select.select([sock], [], [], min(POLL_S, left))
            except (OSError, ValueError):
                return "ended"
            if readable:
                try:
                    data = sock.recv(4096, socket.MSG_PEEK)
                except OSError:
                    return "ended"
                if not data:
                    return "ended"
                time.sleep(min(POLL_S, max(0.0, left)))

    def _run(self):
        try:
            self._rounds()
        finally:
            self.owner.idle()

    def _rounds(self):
        o = self.owner
        p = self.record["params"]
        hold_s = None if self.wedged else float(p.get("hold_s") or 0)
        gap_s = 0.0 if self.wedged else float(p.get("gap_s") or 0)
        repeat = None if self.wedged else p.get("repeat")
        ends_with = "close" if self.wedged else p.get("ends_with", "close")
        while self._live():
            sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            self.sock = sock
            ended = "live"
            try:
                sock.bind((o.client_host, 0))
                local = sock.getsockname()[1]
                o.holder_ports[local] = self.record
                sock.settimeout(HOLDER_CONNECT_S)
                try:
                    sock.connect((o.client_host, o.tcp["pjlink"].port))
                except OSError:
                    net.quiet_close(sock)
                    o.holder_ports.pop(local, None)
                    if self._wait(max(gap_s, POLL_S * o.scale)) == "gone":
                        break
                    continue
                sock.settimeout(None)
                # The greeting, however long the thread takes to reach us.
                greeting = b""
                while b"\r" not in greeting and self._live():
                    o.waiting(o.clock.now() + POLL_S * o.scale)  # renewed: an `advance` waits one round for us
                    try:
                        readable, _, _ = select.select([sock], [], [], POLL_S)
                        if readable:
                            data = sock.recv(4096)
                            if not data:
                                ended = "ended"
                                break
                            greeting += data
                    except OSError:
                        ended = "ended"
                        break
                o.acting()
                if not self._live():
                    break
                if ended == "live":
                    # The hold runs from the greeting the server sent (its fake time), however late we read it.
                    greeted = o.holder_greeted.pop(local, None)
                    start = greeted if greeted is not None else o.clock.now()
                    ended = self._wait_abs(float("inf") if hold_s is None else start + hold_s, sock)
                    if ended == "gone":
                        break
                if ended == "live" and ends_with != "close":
                    line = ends_with.encode("latin-1")
                    if not line.endswith((b"\r", b"\n")):
                        line += b"\r"
                    try:
                        sock.sendall(line)
                        deadline = time.monotonic() + HOLDER_REPLY_S
                        while time.monotonic() < deadline:
                            readable, _, _ = select.select([sock], [], [], POLL_S)
                            if readable and not sock.recv(4096):
                                break
                    except OSError:
                        pass
            finally:
                local_port = sock.getsockname()[1] if sock.fileno() != -1 else None
                net.quiet_close(sock)
                self.sock = None
            self._server_saw_the_end(local_port)
            self.rounds += 1
            with o.lock:
                last = False
                if self.record in o.faults.items:
                    last = o.faults.use(self.record)
                    if self.wedged and ended == "ended":
                        o.faults.drop(self.record)
                        last = True
                    elif repeat is not None and self.rounds >= repeat:
                        o.faults.drop(self.record)
                        last = True
            if last:
                break
            if self._wait(gap_s) == "gone":
                break
        with o.lock:
            for port, record in list(o.holder_ports.items()):
                if record is self.record and (self.sock is None):
                    o.holder_ports.pop(port, None)
