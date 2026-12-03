"""The fake projector's 4660 server (docs/fake-projector-design.md §3, docs/research/08-firmware-reread.md R3).

K1, K2: it runs while Android is up (the model's port mode), one thread per connection, connections kept, no
greeting, no idle timeout. The accept loop pauses `k01.accept_pause_ms` (fake time, so the time scale shortens it)
after every accepted connection (08 R3.3), so a burst is accepted about ten a second and the rest wait in the
backlog. K3: each recv of at most CHUNK bytes is handed to the model as a whole (Projector.k01_chunk), whatever has
arrived: two frames in one segment are one chunk, a frame split over two segments is two. The model matches the
chunk against the table (K4), says the reply (an ACK, a NAK, a query's text, or None: nothing is sent, K5), the
delay and the order (`reply_first`: the reply goes out at once and the thread stays busy for the delay after it,
as for keys, inputs and Power_Off, 08 R3.2), and this module writes exactly those bytes. What the chunk did is in
the log right after its `rx`, when it ran, whatever happens to the reply (#16); the reply is logged as `tx` when it
is sent, or never. When the peer closes, the connection's thread
returns without closing its socket (08 R3.3): the socket stays open (at most MAX_LEFT_OPEN, the oldest closed
first) until the fake stops.

Faults acting here (§5): reply_delay, lose_reply (then keep, fin or rst), reset_mid_reply, hung, refuse, blackhole
(the port modes, applied by the server) and k01_close (the server closes every connection with a FIN).
"""

import collections
import select
import threading
import traceback

from . import faults as faults_mod
from . import net

CHUNK = 100  # K3: one read of at most 100 bytes
POLL_S = 0.02
MAX_LEFT_OPEN = 256


def guess_row(chunk, table, wildcard="prefix"):
    """The id of the 4660 table row `chunk` would match (K4), for faults that must decide before the model runs
    (reply_delay before_action with a match). None when no row matches."""
    if not table:
        return None
    for row in table:
        if row.get("match") == "exact" and _frame(row) == chunk:
            return row.get("id")
    for kind, fixed in (("digits3", 5), ("any2", 6)):
        for row in table:
            if row.get("match") != kind:
                continue
            frame = _frame(row)
            if len(chunk) < fixed or chunk[:fixed] != frame[:fixed]:
                continue
            if wildcard == "strict" and (len(chunk) != len(frame) or not chunk.endswith(b"\r")):
                continue
            return row.get("id")
    return None


def _frame(row):
    frame = row.get("frame") or ""
    return frame.encode("latin-1") if isinstance(frame, str) else bytes(frame)


class K01Server:
    """The 4660 server of one projector."""

    def __init__(self, owner):
        self.owner = owner
        self._stop = threading.Event()
        self._thread = None
        self.threads = set()
        self.left_open = collections.deque()

    def start(self):
        self._thread = threading.Thread(target=self._run, name="fakepj-k01-%s" % self.owner.id, daemon=True)
        self._thread.start()
        return self

    def stop(self):
        self._stop.set()
        if self._thread is not None:
            self._thread.join(timeout=5)
        for thread in list(self.threads):
            thread.join(timeout=5)
        while self.left_open:
            net.quiet_close(self.left_open.popleft())

    def _run(self):
        try:
            self._accept_loop()
        finally:
            self.owner.idle()

    def _accept_loop(self):
        o = self.owner
        port = o.tcp["k01"]
        while not self._stop.is_set():
            o.idle()
            if not port.wait(POLL_S):
                continue
            got = port.accept()
            if got is None:
                continue
            o.acting()
            sock, peer = got
            conn = o.new_conn("k01", sock, peer)  # its accepted_at anchors the pause
            thread = threading.Thread(target=self._conn_thread, args=(conn,), name="fakepj-%s" % conn.id, daemon=True)
            self.threads.add(thread)
            thread.start()
            with o.lock:
                pause_ms = o.switch("k01.accept_pause_ms", 0) or 0
            if pause_ms:
                o.sleep_until(conn.accepted_at + pause_ms / 1000.0)

    def _conn_thread(self, conn):
        try:
            self._serve(conn)
        except Exception:  # one connection must not stop the server
            traceback.print_exc()
            self.owner.end_conn(conn, "rst", note="server error")
        finally:
            if conn.cut is None:  # a delay cut short by the stop
                self.owner.end_conn(conn, "rst", note="stopping")
            self.owner.forget_conn(conn)
            self.owner.idle()
            self.threads.discard(threading.current_thread())

    def _serve(self, conn):
        o = self.owner
        while True:
            state = o.conn_state(conn)
            if state in ("rst", "abandon", "gone"):
                return
            if self._stop.is_set():
                o.end_conn(conn, "rst", note="stopping")
                return
            if state != "serve":
                o.idle()
                self._stop.wait(POLL_S)
                continue
            try:
                readable, _, _ = select.select([conn.sock], [], [], POLL_S)
            except (OSError, ValueError):
                if conn.cut is not None:
                    return
                continue
            if not readable or o.conn_state(conn) != "serve":
                o.idle()  # waiting for the client: nothing of ours is due
                continue
            o.acting()
            try:
                chunk = conn.sock.recv(CHUNK)
                conn.rx_at = o.clock.now()
            except ConnectionResetError:
                o.end_conn(conn, "peer_rst")
                return
            except OSError:
                if conn.cut is None:
                    o.end_conn(conn, "peer_rst")
                return
            if not chunk:
                # 08 R3.3: the thread returns without closing its socket.
                if o.end_conn(conn, "peer_fin", keep_socket=True, note="socket left open"):
                    self._leave_open(conn.sock)
                return
            if not self._chunk(conn, chunk):
                return

    def _leave_open(self, sock):
        self.left_open.append(sock)
        while len(self.left_open) > MAX_LEFT_OPEN:
            net.quiet_close(self.left_open.popleft())

    def _chunk(self, conn, chunk):
        """Handle one chunk; False when the connection ended here."""
        o = self.owner
        rx_ms = o.fake_ms(conn.rx_at)  # the rx entry carries the time the chunk was read
        with o.lock:
            before = None
            for record in o.faults.active("reply_delay", "k01"):
                if record["params"]["phase"] != "before_action":
                    continue
                if record["match"] is not None:
                    table = getattr(o.model, "profile", {}) or {}
                    table = table.get("k01_table") if isinstance(table, dict) else None
                    wildcard = o.switch("k01.wildcard", "prefix")
                    if not faults_mod.cmd_matches(record["match"], guess_row(chunk, table, wildcard)):
                        continue
                before = record
                o.faults.use(record)
                break
        if before is not None:
            o.log_conn(
                conn, "rx", bytes=chunk, fault=faults_mod.mark(before), note="held before the action", t_ms=rx_ms
            )
            if not o.sleep_until(conn.rx_at + before["params"]["ms"] / 1000.0, conn):
                return False
        with o.lock:
            result, pending = o.model_call(lambda m: m.k01_chunk(conn, chunk), "k01", conn)
            row = getattr(result, "row", None)
            after = lose = cut = None
            if before is None:
                after = o.faults.find("reply_delay", "k01", row, where=lambda r: r["params"]["phase"] == "after_action")
                lose = o.faults.find("lose_reply", "k01", row)
                cut = o.faults.find("reset_mid_reply", "k01", row) if lose is None else None
                for f in (after, lose, cut):
                    if f is not None:
                        o.faults.use(f)
        pre, ops = pending
        early, late = o.split_at(pre, rx_ms)  # the model's own steps, in time order around the rx
        o.emit(early)
        if before is None:
            altered = next((faults_mod.mark(f) for f in (after, lose, cut) if f is not None), None)
            o.log_conn(conn, "rx", bytes=chunk, cmd=row, frame=row, verdict=result.verdict, fault=altered, t_ms=rx_ms)
        o.emit(late)
        o.emit(ops)  # what the chunk did, logged now (right after its rx), whatever happens to the reply (#16)
        reply_first = getattr(result, "order", "act_first") == "reply_first"
        delay = float(getattr(result, "delay_s", 0) or 0)
        anchor = conn.rx_at + (before["params"]["ms"] / 1000.0 if before is not None else 0.0)
        if lose is not None:
            if not reply_first and not o.sleep_until(anchor + delay, conn):
                return False
            mark = faults_mod.mark(lose)
            then = faults_mod.param(lose, "then", "k01")
            if then == "rst":
                o.end_conn(conn, "rst", fault=mark, note="reply lost")
                return False
            if then == "fin":
                o.close_conn(conn, fault=mark, note="reply lost")
                return False
            o.log_conn(conn, "tx", bytes=b"", fault=mark, note="reply lost")
            return True
        extra = after["params"]["ms"] / 1000.0 if after is not None else 0.0
        mark = faults_mod.mark(after) if after is not None else None
        return o.reply(conn, result.reply, reply_first, delay, extra_s=extra, mark=mark, cut=cut, anchor=anchor)

    def close_all(self, fault=None, note=None):
        for conn in list(self.owner.conns["k01"]):
            self.owner.close_conn(conn, fault=fault, note=note)
