"""The fake projector behind real sockets: ProjectorServer, Fleet, start() (docs/fake-projector-design.md §7).

One ProjectorServer runs one model.Projector (the pure state machine of §1 to §4) behind real loopback sockets:
the PJLink thread on TCP (pjlink.PJLinkServer), UDP 4352 (pjlink.UdpServer), the 4660 server (k01.K01Server), a
Wake-on-LAN listener per port (wol.WolListener), the holder clients of the holder and wedged faults
(pjlink.Holder) and a ticker that every TICK_S calls model.sync(), applies the port modes (net.TcpPort), sends
the notifications that fell due and starts holder rounds. One threading.RLock per projector (`lock`) guards the
model and its faults; no thread sleeps or does network I/O while holding it. The model says what to send and when;
the servers do the I/O; every fault of §5 lives here (faults.Faults), except boot_hang, slow_boot and ui_busy,
which are handed to the model (Projector.model_fault).

Without `live`, everything binds 127.0.0.1 and nothing is sent anywhere else (a notification or reply to another
address is dropped and logged). In tests every port is 0 (the system picks).

Connections and port modes. A port leaving `serve` acts on the connections it holds (PJ8): to `refused`, the
connection being served and those waiting get an RST; to `silent` while the projector is not on (standby, off,
mains off, a boot before the network is up), they are abandoned: nothing more is read or written, no FIN, and
they get an RST when the port next wakes (leaves `silent`), or at stop; to `silent` while it is on (a link drop,
PW11, or the blackhole fault) and to `backlog`, they are only paused, and go on when the port serves again.

The in-process API (§7.4):
  start(profile="ltv3500pro", **options) -> a started ProjectorServer (a context manager)
  ProjectorServer(profile="ltv3500pro", *, set=None, pj_id="pj1", start="on", time_scale=1.0, notify=None,
                  bind="127.0.0.1", live=False, ports=None, wol_ports=None, mac=None, log=None, state_dir=None,
                  quiet=True, model_factory=None, clock=None, search_reply_port=None, host=None, also_at=())
      ports: {"pjlink", "k01", "udp"} numbers (default 0 each); wol_ports: a list (default [0]);
      notify: (host, port) the notifications go to (settings.notify_ip and notify_port); mac: identity.mac;
      log: a log.Log to share (a Fleet's); state_dir: where log.jsonl goes when this server makes its own log;
      quiet: False echoes every log entry to stdout; model_factory(clock) -> a model, for tests that bring their
      own; clock: the model's clock (default model.ScaledClock(time_scale));
      host, also_at: the address label the projector answers at (the model's default 10.0.2.160) and further
      labels of a dual-homed one (ID4); the `address` event moves `host`; they only name the projector, the
      sockets bind `bind`;
      search_reply_port: where a search reply the model sends to port 4352 goes instead (08 R2.4: the firmware
      answers port 4352 of the sender's address, which a test cannot bind; None, the default, is faithful). A
      number, or a function of the datagram's source (host, port) that answers a number, None (not a source the
      function knows: the reply goes where the model sent it) or 0 (nothing can carry it: the reply is lost):
      the socket bridge installs one, so a search it sends is answered at the driver's UDP 4352 listener
      of the address the search went to.
    Log entries get the projector's fake time; actions are logged from the model's own list (with its channel:
    pjlink, k01, remote, wol, control, model), each with the connection whose line or chunk caused it, right after
    that line's or chunk's `rx`, when it ran: a held, lost or cut reply never delays them (#16, as the Lua fake).
    .start() / .stop(); .ports -> {"pjlink", "k01", "udp", "wol": [...]}; .info() (GET /projectors' fields)
    attributes: id, profile, mac, bind, notify, host, lock, model, clock, faults, log, silent_supported, scale
    .call(fn, channel="control") -> fn(model) under the lock; the model's new actions are logged with `channel`,
        then the port modes and notifications are applied before it returns
    .key(name, repeat=1) (channel "remote"); .event(name, **args); .set(path, value); .get(path); .state()
        (state() plus faults and silent_supported); .wait(path, value=..., *, within=None, timeout_s=5)
        -> {"ok": True, "value", "waited_s"} or WaitTimeout (a TimeoutError with .value and .waited_s)
    .fault(kind, server=None, count=None, match=None, **params) -> the record; .clear_faults(kind=None) -> n
        (.clear is the same)
    .set_profile(name=None, set=None) -> {"profile", "switches"}; .reset(); .move(ports) -> the new .ports
    .set_notify((host, port) | None) -> the previous target (None restores the run's own)
    .inject(from_host, data, from_port=None, *, port=4352, session=None) -> how many bridge sessions heard it:
        PU8's forged datagram, as if `from_host` (a label, never a real address) had sent `data` to the driver's UDP
        `port`; the projector takes no part: it counts no notification and changes no state, and the log gets one
        `control` entry (`inject from HOST: bytes`, as the Lua twin's); it reaches the sessions the controller's
        bridge keeps (`inject_hook`) and none without one
    .inject_hook: a function(from_host, data, port, from_port, session) -> n the controller sets (bridge.inject)
    .address_hook: a function(host, keep=(), dry_run=False) the controller sets: it moves the bridge's routes of
        this projector to `host` except those at the labels in `keep` (its other addresses, a dual-homed one's), or
        with dry_run only checks the move (BridgeError, a ValueError, when `host` is no label or another
        projector's); the `address` event calls it, before the model runs, so the bridge's routes are at the new
        address when the network-up notifications leave; reset() calls it to move them back to the run's own
        address
    .event("address", host=None, ports=None, down_s=None, notify=None): `ports` moves the listeners; `host` is
        the projector's new address (an IPv4 literal in text: the bridge's label, §7.6): the hook moves the
        routes; with only a host that is all (instant, silent), with down_s or notify (PW13) and a host that is
        a change, the open connections are abandoned and the model takes the link down for down_s (default 0) and
        then notifies from the new address (see model.py: udp.lkup_on_address_change, notify). Everything is
        checked before anything moves. A live fake (live=True) is refused a new host: its sockets stay bound to
        their own address, so the notifications would still come from there
    .count(**filters), .entries(**filters), .actions(since=None), .mark(label) -> seq, .t_ms()
    .applied_ports() -> what each TCP port shows now (after faults and the silent fallback)
    .control(**options) -> control.ControlServer on a free port, stopped with this server
  Fleet(servers, *, log=None, state_dir=None, quiet=True): several projectors with one log; servers are
    ProjectorServer objects or dicts of their options. .start() / .stop(); .servers; .find(pj=None); a context
    manager; .control(**options).
"""

import ipaddress
import itertools
import threading
import time
import traceback

from . import faults as faults_mod
from . import k01, net, pjlink, wol
from .log import Log, escape

TICK_S = 0.01  # §7.1
WAIT_STEP_S = 0.005
SETTLE_LIMIT_S = 2.0  # the longest an `advance` waits for the server threads (real seconds)
SETTLE_CLEAR_CHECKS = 3
LOOPBACK = "127.0.0.1"
TCP_SERVERS = ("pjlink", "k01")
PORT_FAULT_MODES = {"refuse": "refused", "blackhole": "silent", "hung": "backlog"}
_new_set = set  # the builtin, for methods whose §7.4 keyword `set` hides it
SEARCH_REPLY_PORT = 4352  # 08 R2.4: where the firmware sends a search reply (the sender's address)
SEARCH_TAG = b"%2SRCH"  # PU2: any datagram that contains it is a search


class WaitTimeout(TimeoutError):
    def __init__(self, path, value, waited_s):
        super().__init__("%s is %r after %.2f s" % (path, value, waited_s))
        self.path = path
        self.value = value
        self.waited_s = waited_s


class Conn:
    """One TCP connection; the opaque object the model receives (it may keep session state on it)."""

    def __init__(self, conn_id, server, sock, peer, holder=None):
        self.id = conn_id
        self.server = server
        self.sock = sock
        self.peer = peer
        self.holder = holder  # the holder fault's record, for its connections
        self.lock = threading.Lock()
        self.cut = None  # None, "rst", "abandon", "closed"
        # Fake times the server's waits are anchored to, so a wait computed late still ends where it should:
        self.accepted_at = None  # when the server accepted it
        self.rx_at = None  # when the last line or chunk was read
        self.last_tx_at = None  # when the last bytes were written (the greeting, a reply)

    def __repr__(self):
        return "<Conn %s %s:%d>" % (self.id, self.peer[0], self.peer[1])


def _default_model_factory(profile, overrides, pj_id, start, host=None, also_at=()):
    from . import model as model_mod

    def factory(clock):
        options = {} if host is None else {"host": host}
        return model_mod.Projector(
            profile,
            clock,
            pj_id=pj_id,
            start=start,
            overrides=dict(overrides) or None,
            also_at=tuple(also_at),
            **options,
        )

    return factory


def _scaled_clock(scale):
    from . import model as model_mod

    return model_mod.ScaledClock(scale)


def _ipv4_label(host, what):
    """An address label in text (an IPv4 literal; no names are resolved): ValueError otherwise. A number or a
    boolean is no label, though ipaddress would take it."""
    if not isinstance(host, str):
        raise ValueError("%s: %r is not an IPv4 address in text (a label: no names are resolved)" % (what, host))
    try:
        return str(ipaddress.IPv4Address(host))
    except ValueError:
        raise ValueError("%s: %r is not an IPv4 address (a label: no names are resolved)" % (what, host)) from None


def _action_text(item):
    if isinstance(item, str):
        return item
    if isinstance(item, dict):
        return item.get("action")
    if isinstance(item, (tuple, list)) and item:
        return item[-1] if isinstance(item[-1], str) else str(item)
    return str(item)


class ProjectorServer:
    def __init__(
        self,
        profile="ltv3500pro",
        *,
        set=None,  # the §7.4 keyword
        pj_id="pj1",
        start="on",
        time_scale=1.0,
        notify=None,
        bind=LOOPBACK,
        live=False,
        ports=None,
        wol_ports=None,
        mac=None,
        log=None,
        state_dir=None,
        quiet=True,
        model_factory=None,
        clock=None,
        search_reply_port=None,
        host=None,
        also_at=(),
    ):
        bind = net.bind_address(bind, live)  # never the wildcard; without live, only 127.0.0.1
        if not time_scale or time_scale <= 0:
            raise ValueError("the time scale must be a positive number")
        self.id = pj_id
        self.profile = profile if isinstance(profile, str) else "custom"
        self._profile_arg = profile
        self.bind = bind
        self.live = bool(live)
        self.scale = float(time_scale)
        self.start_power = start
        self.overrides = dict(set or {})
        if mac is not None:
            self.overrides["identity.mac"] = wol.format_mac(mac)
        self.requested_ports = {"pjlink": 0, "k01": 0, "udp": 0}
        self.requested_ports.update({k: v for k, v in (ports or {}).items() if k in self.requested_ports})
        self.requested_wol = list(wol_ports) if wol_ports is not None else [0]
        self.notify = tuple(notify) if notify else None
        self._run_notify = self.notify
        # 08 R2.4: a search reply goes to port 4352 of the sender's address. A test cannot bind that port, so it may
        # name another one here: the replies the model sends to port 4352 go there instead.
        self.search_reply_port = search_reply_port
        self._host0 = host  # the run's own address: reset() goes back to it
        self.host = host  # the address the bridge routes to this projector (the `address` event); a label (PW13)
        self.also_at = tuple(also_at)  # ID4: the other addresses a dual-homed projector answers at
        self.address_hook = None  # function(host): the controller's, moves the bridge's routes (the `address` event)
        self.inject_hook = None  # function(from_host, data, port, from_port, session): the controller's bridge.inject
        self.lock = threading.RLock()
        self.faults = faults_mod.Faults()
        self._own_log = log is None
        if log is None:
            import os

            path = os.path.join(state_dir, "log.jsonl") if state_dir else None
            log = Log(path, echo=None if quiet else print)
        self.log = log
        self._custom_factory = model_factory is not None
        self._model_factory = model_factory or _default_model_factory(
            profile, self.overrides, pj_id, start, host, self.also_at
        )
        self.clock = clock if clock is not None else _scaled_clock(self.scale)
        self.model = None
        self._t0 = 0.0
        self.silent_supported = net.silent_supported()
        self.tcp = {}
        self.udp = None
        self.wol = []
        self.pj_server = None
        self.k01_server = None
        self.holders = {}
        self.holder_ports = {}
        self.holder_greeted = {}  # a holder's local port -> the fake time the server greeted it
        self.conns = {"pjlink": _new_set(), "k01": _new_set()}
        self.abandoned = {"pjlink": [], "k01": []}
        self.abandon = {"pjlink": False, "k01": False}
        self._retry_at = {}
        self._threads_lock = threading.Lock()
        self._thread_state = {}  # thread id -> the fake end of its wait (inf: none), None while it acts
        self._mode_fault = {}  # the fault behind each TCP port's mode now, if one is
        self._pending_out = []  # (due, fake s, dest, data, what, conn)
        self._seen_actions = 0
        self._seen_history = 0
        self._ids = {"p": itertools.count(1), "k": itertools.count(1), "u": itertools.count(1), "w": itertools.count(1)}
        self._boot_silent = {}
        self._pump_lock = threading.Lock()
        self._stop = threading.Event()
        self._ticker = None
        self._control = None
        self.started = False

    # --- life ---------------------------------------------------------------------------------------------------

    def __enter__(self):
        if not self.started:
            self.start()
        return self

    def __exit__(self, *exc):
        self.stop()

    def start(self):
        if self.started:
            return self
        with self.lock:
            self._t0 = self.clock.now()
            self.model = self._model_factory(self.clock)
            self._seen_actions = self._seen_history = 0
            if self.notify:
                self._set_notify_locked(self.notify)
        try:
            for name in TCP_SERVERS:
                self.tcp[name] = net.TcpPort(self.bind, self.requested_ports[name], silent=self.silent_supported)
            search_host = pjlink.search_listen_address(self.bind, self.live)
            self.udp = pjlink.UdpServer(self, search_host, self.requested_ports["udp"])
            wol_host = wol.listen_address(self.bind, self.live)
            for port in self.requested_wol:
                self.wol.append(wol.WolListener(wol_host, port, self._wol_datagram, name="wol-%s" % self.id))
        except OSError:
            self._close_ports()
            for part in [self.udp] + self.wol:
                if part is not None:
                    net.quiet_close(part.sock)
            if self._own_log:
                self.log.close()
            raise
        self.started = True
        for name in TCP_SERVERS:
            self._log("mode", server=name, mode="serve", note="listening on %s:%d" % (self.bind, self.tcp[name].port))
        self.pump()
        self.pj_server = pjlink.PJLinkServer(self).start()
        self.k01_server = k01.K01Server(self).start()
        self.udp.start()
        for listener in self.wol:
            listener.start()
        self._ticker = threading.Thread(target=self._tick, name="fakepj-ticker-%s" % self.id, daemon=True)
        self._ticker.start()
        return self

    def stop(self):
        if not self.started or self._stop.is_set():
            return
        self._stop.set()
        if self._control is not None:
            try:
                self._control.stop()
            except Exception:
                traceback.print_exc()
        if self._ticker is not None:
            self._ticker.join(timeout=5)
        for holder in list(self.holders.values()):
            holder.stop()
        for part in (self.pj_server, self.k01_server, self.udp):
            if part is not None:
                part.stop()
        for listener in self.wol:
            listener.stop()
        for name in TCP_SERVERS:
            for conn in list(self.conns[name]):
                self.end_conn(conn, "rst", note="stopping")
            for sock in self.abandoned[name]:
                net.rst_close(sock)
            self.abandoned[name] = []
        self._close_ports()
        if self._own_log:
            self.log.close()

    def _close_ports(self):
        for port in self.tcp.values():
            port.close()

    @property
    def stopping(self):
        return self._stop.is_set()

    @property
    def client_host(self):
        """Where the fake's own clients (the holder) connect to reach its ports: the one address they listen on."""
        return self.bind

    @property
    def ports(self):
        if not self.started:
            return dict(self.requested_ports, wol=list(self.requested_wol))
        return {
            "pjlink": self.tcp["pjlink"].port,
            "k01": self.tcp["k01"].port,
            "udp": self.udp.port,
            "wol": [listener.port for listener in self.wol],
        }

    @property
    def mac(self):
        with self.lock:
            value = self._get("identity.mac", None)
        if value is None:
            value = self.overrides.get("identity.mac")
        return value

    def info(self):
        return {
            "id": self.id,
            "profile": self.profile,
            "mac": self.mac,
            "bind": self.bind,
            "ports": self.ports,
            "notify": list(self.notify) if self.notify else None,
        }

    def control(self, **options):
        """The HTTP control API (control.py, agent F3) for this projector, on a free port unless `port` says; it is
        stopped with this server."""
        from . import control as control_mod

        controller = control_mod.Controller(_OneFleet(self))
        server = control_mod.ControlServer(controller, **options)
        server.start()
        self._control = server
        return server

    # --- time -----------------------------------------------------------------------------------------------------

    def t_ms(self):
        try:
            return int(round((self.clock.now() - self._t0) * 1000))
        except Exception:
            return None

    def real_s(self, fake_s):
        if fake_s is None:
            return None
        return float(fake_s) / self.scale

    def sleep(self, fake_s, conn=None):
        """Sleep `fake_s` fake seconds; False when the connection was cut or the server stops meanwhile."""
        return self.sleep_until(self.clock.now() + float(fake_s or 0), conn)

    def sleep_until(self, deadline, conn=None):
        """Sleep until the fake clock reaches `deadline` (an `advance` event ends it at once); False when the
        connection was cut or the server stops meanwhile."""
        self.waiting(deadline)
        try:
            while True:
                if self._stop.is_set() or (conn is not None and conn.cut is not None):
                    return False
                left = self.real_s(deadline - self.clock.now())
                if left <= 0:
                    return True
                time.sleep(min(left, pjlink.POLL_S))
        finally:
            self.acting()

    # Every server thread says what it is doing, so that an `advance` returns only once the waits it ended have
    # been acted on (settle): waiting(deadline) before a wait that ends at a fake time (None: no end), acting()
    # when a wait ended and the thread works, idle() when it waits for the network with nothing due.

    def waiting(self, deadline=None):
        with self._threads_lock:
            self._thread_state[threading.get_ident()] = float("inf") if deadline is None else float(deadline)

    def acting(self):
        with self._threads_lock:
            self._thread_state[threading.get_ident()] = None

    def idle(self):
        with self._threads_lock:
            self._thread_state.pop(threading.get_ident(), None)

    def settle(self, limit_s=SETTLE_LIMIT_S):
        """Wait (real time, at most limit_s) until no server thread is acting or has a wait whose fake end has
        passed: what an `advance` made due has then been done (a timeout answered, a hold ended, a delay served)."""
        give_up = time.monotonic() + limit_s
        clear = 0
        while time.monotonic() < give_up and not self._stop.is_set():
            self.pump()
            now = self.clock.now()
            with self._threads_lock:
                busy = [d for d in self._thread_state.values() if d is None or d <= now]
            clear = 0 if busy else clear + 1
            if clear >= SETTLE_CLEAR_CHECKS:  # clear twice in a row: one thread's act may wake another
                return True
            time.sleep(0.002)
        return False

    # --- the model ------------------------------------------------------------------------------------------------

    def _power(self):
        power = getattr(self.model, "power", None)
        return power if isinstance(power, str) else self._get("power", "on")

    def _get(self, path, default=None):
        try:
            return self.model.get(path)
        except Exception:  # a path the model does not know
            return default

    def switch(self, name, default=None):
        """A profile switch (§1.7) of the running model; `default` when the model does not say. Under the lock."""
        switches = getattr(self.model, "switches", None)
        if isinstance(switches, dict):
            return switches.get(name, default)
        sentinel = object()
        value = self._get("switches." + name, sentinel)
        if value is not sentinel:
            return value
        try:
            return self.model.state()["switches"][name]
        except Exception:
            return default

    def password(self):
        """settings.password of the model (under the lock), for the log's digest verdict; None when hidden."""
        settings = getattr(self.model, "settings", None)
        value = settings.get("password") if isinstance(settings, dict) else self._get("settings.password", None)
        return value if isinstance(value, str) else None

    def _fake_ms(self, t_s, default):
        try:
            return int(round((float(t_s) - self._t0) * 1000))
        except (TypeError, ValueError):
            return default

    def fake_ms(self, t_s):
        """A fake time (s, the model's clock) as the log's t_ms; now when t_s is None."""
        return self._fake_ms(t_s, None) if t_s is not None else self.t_ms()

    @staticmethod
    def split_at(entries, t_ms):
        """Pending log entries split into those at or before t_ms and those after, each in its order."""
        early = [e for e in entries if (e[1].get("t_ms") or 0) <= t_ms]
        late = [e for e in entries if (e[1].get("t_ms") or 0) > t_ms]
        return early, late

    def _drain(self, channel="model", conn=None, op_actions=None):
        """Log entries (pending, not yet written) for the model's actions and history since the last drain, in the
        model's order (its .seq). The actions of the operation (op_actions, the result's; or, for a control call
        with op_actions None and channel not "model", every new one) are the operation's: logged with `conn` and
        the server of `channel`. The rest are the model's own timeline. Returns (model_entries, op_entries).
        Under the lock."""
        now = self.t_ms()
        items = []
        for action in reversed(getattr(self.model, "actions", None) or ()):  # newest last: stop at the seen ones
            seq = getattr(action, "seq", None)
            if seq is None or seq <= self._seen_actions:
                break
            items.append((seq, "action", action))
        for record in reversed(getattr(self.model, "history", None) or ()):
            seq = record.get("seq") if isinstance(record, dict) else None
            if seq is None or seq <= self._seen_history:
                break
            items.append((seq, "history", record))
        items.sort(key=lambda item: item[0])
        for seq, what, _ in items:
            if what == "action":
                self._seen_actions = max(self._seen_actions, seq)
            else:
                self._seen_history = max(self._seen_history, seq)
        if op_actions is not None:
            op_seqs = {getattr(a, "seq", None) for a in op_actions}
        else:
            op_seqs = None
        server = channel if channel in ("pjlink", "k01", "udp", "wol") else "control"
        model_entries, op_entries = [], []
        for seq, what, item in items:
            if what == "history":
                kind = {"fault": "fault", "control": "control", "event": "control"}.get(item.get("what"), "transition")
                note = "%s: %s" % (item.get("what"), item.get("note")) if item.get("note") else item.get("what")
                fields = {
                    "server": "model",
                    "note": note,
                    "t_ms": self._fake_ms(item.get("t_s"), now),
                    "mode": None,
                }
                if item.get("power") is not None:
                    fields["note"] = "%s [%s%s]" % (
                        note,
                        item["power"],
                        " %s %s" % (item.get("phase"), item.get("step")) if item.get("phase") else "",
                    )
                model_entries.append((kind, fields))
                continue
            text = _action_text(item)
            t_ms = self._fake_ms(getattr(item, "t_s", None), now)
            own_channel = getattr(item, "channel", None)
            is_op = (op_seqs is not None and seq in op_seqs) or (op_seqs is None and channel != "model")
            if is_op:
                op_entries.append(
                    (
                        "exec",
                        {
                            "server": server,
                            "channel": own_channel or channel,
                            "conn": getattr(conn, "id", conn),
                            "action": text,
                            "t_ms": t_ms,
                            "holder": bool(getattr(conn, "holder", None)),
                            "fault": faults_mod.mark(conn.holder) if getattr(conn, "holder", None) else None,
                        },
                    )
                )
            else:
                model_entries.append(
                    ("exec", {"server": "model", "channel": own_channel or "model", "action": text, "t_ms": t_ms})
                )
        return model_entries, op_entries

    def model_call(self, fn, channel, conn=None):
        """fn(model) under the lock (the caller holds it): (result, (model_entries, op_entries))."""
        with self.lock:
            pre, _ = self._drain("model")
            result = fn(self.model)
            more, ops = self._drain(channel, conn, getattr(result, "actions", None))
        return result, (pre + more, ops)

    def emit(self, entries):
        """Write pending log entries (outside the lock)."""
        if isinstance(entries, tuple):
            for part in entries:
                self.emit(part)
            return
        for kind, fields in entries:
            fields = dict(fields)
            fields.setdefault("pj", self.id)
            self.log.add(kind, **fields)

    def _log(self, kind, **fields):
        fields.setdefault("pj", self.id)
        if fields.get("t_ms") is None:
            fields["t_ms"] = self.t_ms()
        return self.log.add(kind, **fields)

    def call(self, fn, channel="control"):
        """fn(model) under the lock; its actions logged; the port modes and notifications applied. When fn moved
        the fake clock (the `advance` event), the server threads settle first (settle())."""
        real0, fake0 = time.monotonic(), self.clock.now()
        with self.lock:
            pre, _ = self._drain("model")
            result = fn(self.model)
            more, ops = self._drain(channel, None, None)
        self.emit((pre + more, ops))
        jumped = self.clock.now() - fake0 - (time.monotonic() - real0) * self.scale
        if jumped > 1e-6:
            self.settle()
        else:
            self.pump()
        return result

    def key(self, name, repeat=1):
        for _ in range(int(repeat or 1)):
            self.call(lambda m: m.key(name), channel="remote")
        return self.state()

    def event(self, name, **args):
        if name == "address":
            return self._address_event(**args)
        self._log("control", server="control", note="event %s %s" % (name, args or ""))
        self.call(lambda m: m.event(name, **args))
        return self.state()

    def _model_host(self):
        """The address the model answers at now (the label the bridge's routes are at), or None when the model has
        none (a custom model_factory)."""
        with self.lock:
            return getattr(self.model, "host", None)

    def _kept_labels(self, old):
        """The model's other addresses than `old` (a dual-homed projector's second one): their routes stay."""
        with self.lock:
            hosts = getattr(self.model, "hosts", None) or ()
        return tuple(label for label in hosts if label != old)

    def _check_move(self, host, keep):
        """The bridge refuses a move it could not make (a label that is no projector's address, an address another
        projector holds) before anything has changed: BridgeError, a ValueError."""
        if self.address_hook is not None and host is not None:
            self.address_hook(host, keep, True)

    def _address_event(self, host=None, ports=None, down_s=None, notify=None, **rest):
        """The `address` event (§6.2): `ports` moves the listeners, `host` is the projector's new address. The
        arguments are checked before anything moves."""
        if rest:
            raise ValueError("the address event takes host, ports, down_s and notify, not %s" % ", ".join(sorted(rest)))
        old = self._model_host()
        if host is not None:
            host = _ipv4_label(host, "address host")
            if self.live and host != old:
                raise ValueError(
                    "address host: a live fake stays bound to its own address and cannot move to %s yet (the alias "
                    "rebind is not built): the notifications would still come from the old address; use `ports`, or "
                    "run it without --live" % host
                )
        if ports is not None and not isinstance(ports, dict):
            raise ValueError("address ports is an object {pjlink, k01, udp, wol}")
        if notify is not None and not isinstance(notify, bool):
            raise ValueError("address notify: wanted true or false, not %r" % (notify,))
        if down_s is not None and (isinstance(down_s, bool) or not isinstance(down_s, (int, float)) or not down_s >= 0):
            raise ValueError("address down_s: wanted a number of seconds from 0, not %r" % (down_s,))
        keep = self._kept_labels(old)
        self._check_move(host, keep)
        if ports:
            self.move(ports)
        if host is not None:
            self.host = host
            if self.address_hook is not None:
                self.address_hook(host, keep)
        self._log("control", server="control", note="address host=%s ports=%s" % (host, ports))
        if host is not None:
            if host != old and (down_s is not None or notify is not None):  # PW13: a change of IP address
                self._abandon_connections("address moved")
            self.call(lambda m: m.event("address", host=host, down_s=down_s, notify=notify))
        return self.state()

    def _abandon_connections(self, note):
        """The connections open to the old address are left dead: never written, reset at the next wake (PJ8)."""
        for name in TCP_SERVERS:
            for conn in list(self.conns[name]):
                self.end_conn(conn, "abandon", note=note)

    def inject(self, from_host, data, from_port=None, *, port=SEARCH_REPLY_PORT, session=None):
        """PU8: a forged datagram to the driver's UDP `port`, from the host label `from_host` (bytes, or text of one
        byte a character). The projector takes no part: it counts no notification, changes no state and the log
        gets one `control` entry (the Lua twin's `inject from HOST: bytes`), no `datagram_out`, which is what the
        projector sent. How many bridge sessions heard it."""
        from_host = _ipv4_label(from_host, "inject")
        if isinstance(data, str):
            try:
                data = data.encode("latin-1")
            except UnicodeEncodeError:
                raise ValueError("inject: text of one byte a character (U+0000 to U+00FF), or bytes") from None
        data = bytes(data)
        from_port = SEARCH_REPLY_PORT if from_port is None else from_port
        delivered = 0
        if self.inject_hook is not None:
            delivered = self.inject_hook(from_host, data, port, from_port, session)
        self._log(
            "control",
            server="control",
            peer="%s:%s" % (from_host, from_port),
            bytes=data,
            note="inject from %s: %s (to %d session(s))" % (from_host, escape(data), delivered),
        )
        return delivered

    def set(self, path, value):
        self._log("control", server="control", note="set %s" % path)
        return self.call(lambda m: m.set(path, value))

    def get(self, path):
        with self.lock:
            return self.model.get(path)

    def state(self):
        with self.lock:
            document = self.model.state()
            document["faults"] = self.faults.records()
        document["silent_supported"] = bool(self.silent_supported)
        return document

    def applied_ports(self):
        return {name: port.mode for name, port in self.tcp.items()}

    def wait(self, path, value=None, *, within=None, timeout_s=5.0, equals=None):
        """Wait until model.get(path) equals `value` (or is in `within`); then the port modes are applied."""
        want = equals if equals is not None else value
        started = time.monotonic()
        while True:
            with self.lock:
                current = self.model.get(path)
            if (within is not None and current in within) or (within is None and current == want):
                self.pump()
                return {"ok": True, "value": current, "waited_s": round(time.monotonic() - started, 3)}
            waited = time.monotonic() - started
            if waited >= timeout_s:
                raise WaitTimeout(path, current, waited)
            time.sleep(WAIT_STEP_S)

    def set_notify(self, target):
        """Point the notifications at (host, port), or with None back at the run's own target. The previous one."""
        previous = self.notify
        target = tuple(target) if target else self._run_notify
        with self.lock:
            self._set_notify_locked(target)
        self.notify = target
        return previous

    def _set_notify_locked(self, target):
        if target:
            self.model.set("settings.notify_ip", target[0])
            self.model.set("settings.notify_port", int(target[1]))
        else:
            self.model.set("settings.notify_ip", "")

    def set_profile(self, name=None, set=None):  # the §6.2 field
        """POST /profile: another named profile in force (Projector.load_profile: its switches, timing, table and
        identity, the settings and AV state kept; the run's own overrides and `set` on top), or with only `set`,
        switches patched on the running model ("switches.<key>" or a bare key; timing.* and k01_queries.* too).
        The run's start state (reset) follows: it uses the new profile from then on. {"profile", "switches"}."""
        patch = {}
        for path, value in dict(set or {}).items():
            if not path.startswith(("switches.", "timing.", "k01_queries.", "identity.")):
                path = "switches." + path
            patch[path] = value
        with self.lock:
            pre, _ = self._drain("model")
            if name:
                overrides = dict(self.overrides)
                overrides.update(patch)
                self.model.load_profile(name, overrides=overrides or None)
                self.profile = name
                self._profile_arg = name
            else:
                for path, value in patch.items():
                    self.model.set(path, value)
            more, _ = self._drain("model")
            self.overrides.update(patch)
            if not self._custom_factory:
                self._model_factory = _default_model_factory(
                    self._profile_arg, self.overrides, self.id, self.start_power, self._host0, self.also_at
                )
            switches = dict(self.model.state().get("switches", {}))
        self.emit(pre + more)
        self._log("control", server="control", note="profile %s %s" % (name or self.profile, patch or ""))
        self.pump()
        return {"profile": self.profile, "switches": switches}

    def _replace_model(self):
        with self.lock:
            pre, _ = self._drain("model")
            self.model = self._model_factory(self.clock)
            self._seen_actions = self._seen_history = 0
            if self.notify:
                self._set_notify_locked(self.notify)
            more, _ = self._drain("model")
        self.emit(pre + more)

    def reset(self):
        """Back to the run's start state, faults cleared, log kept. A projector that moved (the `address` event) is
        at the run's own address again, and so are the bridge's routes to it (address_hook), as the model's and
        the Lua twin's own address are."""
        old = self._model_host()
        own = self._host0
        if own is None and not self._custom_factory:
            from . import model as model_mod

            own = model_mod.DEFAULT_HOST  # what the default factory gives a projector with no host of its own
        keep = self._kept_labels(old)
        if own is not None and own != old:
            self._check_move(own, keep)  # refused here, before the faults are cleared or the model replaced
        self.clear_faults()
        self._replace_model()
        self.host = self._host0
        if own is not None and own != old and self.address_hook is not None:
            self.address_hook(own, keep)
        self._boot_silent = {}
        self._log("control", server="control", note="reset")
        self.pump()

    def move(self, ports):
        """Move listeners: {"pjlink": n, "k01": n, "udp": n, "wol": [n, ...]} (0: any free port). The new ports."""
        for name in TCP_SERVERS:
            if name in ports and ports[name] is not None:
                old = self.tcp[name].port
                new = self.tcp[name].move(int(ports[name]))
                self._log("mode", server=name, mode=self.tcp[name].mode, note="moved %d -> %d" % (old, new))
        if ports.get("udp") is not None:
            self.udp.move(int(ports["udp"]))
        if ports.get("wol") is not None:
            wanted = ports["wol"] if isinstance(ports["wol"], list) else [ports["wol"]]
            for listener, port in zip(self.wol, wanted, strict=False):
                listener.move(int(port))
        return self.ports

    # --- faults ---------------------------------------------------------------------------------------------------

    def fault(self, kind, server=None, count=None, match=None, **params):
        with self.lock:
            record = self.faults.add(kind, server=server, count=count, match=match, **params)
            live = self.faults.items[-1]
            if kind in faults_mod.MODEL_KINDS:
                model_params = dict(live["params"])
                if count is not None:
                    model_params["count"] = count
                try:
                    self.model.model_fault(kind, **model_params)
                except TypeError:
                    model_params.pop("count", None)
                    self.model.model_fault(kind, **model_params)
        self._log(
            "fault",
            server=record["server"] or ",".join(faults_mod.KINDS[kind][0]),
            fault=faults_mod.mark(record),
            note="added %s count=%s match=%s %s" % (kind, count, match, record["params"]),
        )
        if kind == "k01_close":
            with self.lock:
                self.faults.use(live)
                self.faults.drop(live)
            for conn in list(self.conns["k01"]):
                self.close_conn(conn, b"", fault=faults_mod.mark(record), note="k01_close")
        self.pump()
        return record

    def clear_faults(self, kind=None):
        with self.lock:
            n = self.faults.clear(kind)
            if kind is None or kind in faults_mod.MODEL_KINDS:
                try:
                    self.model.clear_model_fault(kind)
                except Exception:
                    traceback.print_exc()
        self._log("fault", server="control", note="cleared %d%s" % (n, " " + kind if kind else ""))
        self.pump()
        return n

    clear = clear_faults

    # --- the log --------------------------------------------------------------------------------------------------

    def count(self, since=None, **filters):
        return self.log.count(since=since, pj=self.id, **filters)

    def entries(self, n=None, since=None, **filters):
        return self.log.entries(n=n, since=since, pj=self.id, **filters)

    def actions(self, since=None):
        return self.log.actions(pj=self.id, since=since)

    def mark(self, label):
        return self.log.mark(label, pj=self.id, t_ms=self.t_ms())

    # --- connections ----------------------------------------------------------------------------------------------

    def new_conn(self, server, sock, peer):
        prefix = "p" if server == "pjlink" else "k"
        holder = self.holder_ports.get(peer[1]) if server == "pjlink" and peer[0] == self.client_host else None
        conn = Conn("%s%d" % (prefix, next(self._ids[prefix])), server, sock, peer, holder)
        conn.accepted_at = self.clock.now()
        self.conns[server].add(conn)
        self.log_conn(conn, "accept")
        return conn

    def forget_conn(self, conn):
        self.conns[conn.server].discard(conn)

    def log_conn(self, conn, kind, **fields):
        fields.setdefault("server", conn.server)
        fields.setdefault("conn", conn.id)
        fields.setdefault("peer", "%s:%d" % conn.peer)
        if conn.holder is not None:
            fields["holder"] = True
            if fields.get("fault") is None:
                fields["fault"] = faults_mod.mark(conn.holder)
        return self._log(kind, **fields)

    def conn_state(self, conn):
        """serve, pause, rst, abandon or gone: what a connection's thread may do now."""
        if conn.cut is not None:
            return "gone" if conn.cut == "closed" else conn.cut
        port = self.tcp[conn.server]
        mode = port.mode
        if mode == "refused":
            self.end_conn(conn, "rst", note="port refused")
            return "rst"
        if mode == "silent" and self.abandon[conn.server]:
            self.end_conn(conn, "abandon")
            return "abandon"
        return "serve" if mode == "serve" else "pause"

    def send(self, conn, data, kind="tx", fault=None, also=()):
        """Log `data` (then the pending entries `also`, so the log has them before the client can see the bytes),
        then write it (one sendall). False when the connection is gone."""
        note = None
        with conn.lock:
            gone = conn.cut is not None
            if not gone:
                conn.last_tx_at = self.clock.now()
                if kind == "greeting" and conn.holder is not None:
                    self.holder_greeted[conn.peer[1]] = conn.last_tx_at
                self.log_conn(conn, kind, bytes=data, fault=fault)
                self.emit(also)
                try:
                    conn.sock.sendall(data)
                except OSError as e:
                    note = "write failed: %s" % e
        if gone:
            self.emit(also)
            return False
        if note is not None:
            self.end_conn(conn, "peer_rst", note=note)
            return False
        return True

    def reply(self, conn, reply, reply_first, delay_s, *, extra_s=0.0, mark=None, cut=None, anchor=None):
        """Deliver a line's or a chunk's reply in the model's order; the caller has logged what the command did
        already, when it ran (#16: an action is in the log from the moment it ran, whatever happens to the reply;
        the reply is logged as `tx` when it is sent, or never). act_first waits the command's delay (and a
        reply_delay fault's extra), then replies; reply_first replies (after the fault's extra, if any) and then
        keeps the thread busy for the delay. `cut`: a reset_mid_reply fault (the first bytes, then an RST).
        `anchor`: the fake time the delays run from (the line's or chunk's arrival; default now). True while the
        connection may go on."""
        anchor = self.clock.now() if anchor is None else anchor
        if not reply_first:
            if not self.sleep_until(anchor + delay_s + extra_s, conn):
                return False
        elif extra_s and not self.sleep_until(anchor + extra_s, conn):
            return False
        if reply is None:
            pass
        elif cut is not None:
            n = cut["params"]["bytes"]
            n = len(reply) // 2 if n is None else min(n, len(reply))
            self.send(conn, reply[:n], "tx", fault=faults_mod.mark(cut))
            self.end_conn(conn, "rst", fault=faults_mod.mark(cut))
            return False
        elif not self.send(conn, reply, "tx", fault=mark):
            return False
        if reply_first and delay_s and not self.sleep_until((conn.last_tx_at or anchor) + delay_s, conn):
            return False
        return True

    def end_conn(self, conn, how, note=None, fault=None, keep_socket=False):
        """End a connection: how = rst (an RST now), abandon (kept, never written, reset at the next wake), leak
        (kept: PJ4), fin, peer_fin or peer_rst (closed now). Logged once, before the socket closes."""
        with conn.lock:
            if conn.cut is not None:
                return False
            conn.cut = "abandon" if how == "abandon" else ("closed" if how != "rst" else "rst")
            self.log_conn(conn, "end", how=how, note=note, fault=fault)
            if how == "rst":
                net.rst_close(conn.sock)
            elif how == "abandon":
                self.abandoned[conn.server].append(conn.sock)
            elif not keep_socket and how != "leak":
                net.quiet_close(conn.sock)
        return True

    def close_conn(self, conn, reader_rest=b"", note=None, fault=None):
        """Close normally; the end is an RST when the kernel still holds unread bytes (PJ5), else a FIN."""
        how = "rst" if net.unread(conn.sock) else "fin"
        with conn.lock:
            if conn.cut is not None:
                return False
            conn.cut = "closed"
            self.log_conn(conn, "end", how=how, note=note, fault=fault)
            net.quiet_close(conn.sock)
        return True

    def redact_line(self, data, seed, password, verdict=None):
        """A PJLink line for the log: with a password seed, its first 32 characters (the digest) replaced by
        <digest ok> or <digest wrong>: the model's verdict says which when it is known, else the digest is checked
        here against the password of the greeting."""
        if not seed:
            return escape(data)
        if verdict is not None:
            ok = verdict != "auth_failed"
        else:
            import hashlib

            head = data[:32].decode("latin-1").lower()
            # PJLink Class 1 authentication is, by specification, the MD5 of the greeting's random number and the
            # password; the fake must compute what the projector computes. Nothing is stored.
            digest = hashlib.md5((seed + password).encode(), usedforsecurity=False).hexdigest() if password else None
            ok = password is not None and head == digest
        if len(data) < 32:
            ok = False
        return ("<digest ok>" if ok else "<digest wrong>") + escape(data[32:])

    # --- UDP and Wake-on-LAN ------------------------------------------------------------------------------------

    def _may_send_to(self, host):
        return self.live or host.startswith("127.")

    def _search_reply_dest(self, dest, src):
        """Where a search reply the model addressed to `dest` goes: `dest`, the port search_reply_port names
        in place of 4352, or None (lost)."""
        redirect = self.search_reply_port
        if not redirect or dest[1] != SEARCH_REPLY_PORT:
            return dest
        port = redirect(src) if callable(redirect) else redirect
        if port is None:
            return dest
        return (dest[0], int(port)) if port else None

    def udp_datagram(self, data, src, broadcast=False):
        """A datagram to UDP 4352 from `src`. `broadcast`: it was sent to a broadcast address, which a socket
        bound to this projector's address cannot see: the socket bridge, which knows, says so (a search that a
        filtered network, udp.srch_filtered, drops never arrives: it leaves no trace, PU7)."""
        if broadcast and SEARCH_TAG in bytes(data):
            with self.lock:
                filtered = bool(self.switch("udp.srch_filtered", False))
            if filtered:
                return
        conn = "u%d" % next(self._ids["u"])
        self._log("datagram_in", server="udp", conn=conn, peer="%s:%d" % src, bytes=data)
        with self.lock:
            answering = self.model.ports().get("udp") == "serve"
            if not answering:
                replies, pending = [], ((), ())
            else:
                if broadcast:
                    replies, pending = self.model_call(lambda m: m.udp_in(data, src, broadcast=True), "udp", conn)
                else:
                    replies, pending = self.model_call(lambda m: m.udp_in(data, src), "udp", conn)
        if not answering:
            self._log("datagram_in", server="udp", conn=conn, note="dropped: the port does not answer")
            return
        self.emit(pending)
        now = self.clock.now()
        for dest, payload, delay_s in replies or []:
            dest = self._search_reply_dest(tuple(dest), tuple(src))
            if dest is None:
                self._log("fault", server="udp", conn=conn, bytes=payload,
                          note="search reply not sent: nothing listens on UDP 4352 for it")  # fmt: skip
                continue
            self._pending_out.append((now + float(delay_s or 0), dest, payload, "ackn", conn))
        self._send_due()

    def _send_due(self):
        now = self.clock.now()
        due = [p for p in self._pending_out if p[0] <= now]
        if not due:
            return
        self._pending_out = [p for p in self._pending_out if p[0] > now]
        for _, dest, payload, what, conn in due:
            self._send_datagram(dest, payload, what, conn)

    def _send_datagram(self, dest, payload, what, conn=None):
        with self.lock:
            drop = self.faults.find("udp_drop", "udp", where=lambda r: r["params"]["what"] in (what, "all"))
            if drop is not None:
                self.faults.use(drop)
            source = self.switch("udp.notify_from", "ephemeral") if what == "notify" else "4352"
        conn = conn or "u%d" % next(self._ids["u"])
        peer = "%s:%d" % dest
        if drop is not None:
            self._log("fault", server="udp", conn=conn, peer=peer, bytes=payload, fault=faults_mod.mark(drop),
                      note="dropped %s datagram" % what)  # fmt: skip
            return
        if not self._may_send_to(dest[0]):
            self._log("fault", server="udp", conn=conn, peer=peer, bytes=payload,
                      note="not sent: %s is not loopback and the run is not live" % dest[0])  # fmt: skip
            return
        try:
            if source == "ephemeral":
                import socket

                sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                try:
                    # A sender binds the one address that routes to its peer (live), else the run's 127.0.0.1.
                    sock.bind((net.source_address(dest[0]) if self.live else self.bind, 0))
                    sock.sendto(payload, dest)
                    src_port = sock.getsockname()[1]
                finally:
                    sock.close()
            else:
                self.udp.send(payload, dest)
                src_port = self.udp.port
        except OSError as e:
            self._log("datagram_out", server="udp", conn=conn, peer=peer, bytes=payload, note="failed: %s" % e)
            return
        self._log("datagram_out", server="udp", conn=conn, peer=peer, bytes=payload,
                  note="%s from port %d" % (what, src_port))  # fmt: skip

    def _wol_datagram(self, data, src, listener):
        conn = "w%d" % next(self._ids["w"])
        macs = wol.find_magic(data)
        with self.lock:
            mine = self._get("identity.mac", None)
            kind = wol.classify(data, mine) if mine else ("magic" if macs else "not_magic")
            drop = self.faults.find("wol_ignore", "wol") if kind == "magic" else None
            if drop is not None:
                self.faults.use(drop)
                result, pending = None, ((), ())
            else:
                result, pending = self.model_call(lambda m: m.wol_in(data), "wol", conn)
        self.emit(pending[0])
        if drop is not None:
            verdict, reason = "ignored", "the wol_ignore fault"
        else:
            verdict, reason = getattr(result, "verdict", None), getattr(result, "reason", None)
        note = "port %d%s%s" % (
            listener.port,
            "; mac %s" % ",".join(wol.format_mac(m) for m in macs) if macs else "; %d bytes" % len(data),
            "; " + reason if reason else "",
        )
        self._log("wol", server="wol", conn=conn, peer="%s:%d" % src, verdict=verdict, note=note,
                  fault=faults_mod.mark(drop) if drop is not None else None)  # fmt: skip
        self.emit(pending[1])
        self.pump()

    # --- the ticker -----------------------------------------------------------------------------------------------

    def _tick(self):
        wait = TICK_S
        while not self._stop.wait(wait):
            try:
                self.pump()
            except Exception:  # the ticker must keep going
                traceback.print_exc()
            wait = self._next_wait()

    def _next_wait(self):
        """Real seconds until the model's next timeline step, at most TICK_S: a transition is applied as it falls
        due, not up to a tick later (at --time-scale 200 a tick is 2 s of the projector's time)."""
        try:
            with self.lock:
                due = self.model.next_due()
                now = self.clock.now()
        except Exception:
            return TICK_S
        if due is None:
            return TICK_S
        return max(0.0005, min(TICK_S, self.real_s(due - now)))

    def pump(self):
        """One round of the ticker: sync the model, apply the port modes, send what fell due, start holders."""
        if not self.started or self.model is None:
            return
        with self._pump_lock:
            with self.lock:
                try:
                    self.model.sync()
                except Exception:
                    traceback.print_exc()
                pre, _ = self._drain("model")
                desired = self._desired()
                outbox = list(self.model.take_outbox() or [])
                wanted_holders = [r for r in self.faults.items if r["kind"] in ("holder", "wedged")]
            self.emit(pre)
            self._apply_modes(desired)
            for dest, payload in outbox:
                self._send_datagram(tuple(dest), payload, "notify")
            self._send_due()
            if not self._stop.is_set():
                self._manage_holders(wanted_holders)

    def _desired(self):
        """{server: (mode, abandon, fault mark)} for the TCP ports, under the lock."""
        ports = self.model.ports()
        power = self._power()
        out = {}
        for name in TCP_SERVERS:
            mode = ports.get(name, "silent")
            mark = None
            if mode == "serve":
                for kind in faults_mod.PORT_KINDS:
                    found = self.faults.active(kind, name)
                    if found:
                        mode = PORT_FAULT_MODES[kind]
                        mark = faults_mod.mark(found[0])
                        break
            mode, bs_mark, reset = self._apply_boot_silent(name, mode, power)
            mark = mark or bs_mark
            abandon = mode == "silent" and power != "on"
            out[name] = (mode, abandon, mark, reset)
        return out

    def _apply_boot_silent(self, name, mode, power):
        record = self.faults.find("boot_silent", name)
        if record is None:
            return mode, None, False
        st = self._boot_silent.setdefault(record["id"], {"phase": "wait", "start": {}, "done": set()})
        if st["phase"] == "wait" and power == "booting":
            st["phase"] = "boot"
        if st["phase"] == "after":
            if power != "booting":
                st.update(phase="wait", start={}, done=set())
            return mode, None, False
        if st["phase"] != "boot" or mode != "serve":
            return mode, None, False
        now = self.clock.now()
        start = st["start"].setdefault(name, now)
        if now < start + float(record["params"]["s"]):
            return "backlog", faults_mod.mark(record), False
        reset = False
        if name not in st["done"]:
            st["done"].add(name)
            reset = record["params"]["then"] == "reset"
            servers = [record["server"]] if record["server"] else list(faults_mod.KINDS["boot_silent"][0])
            if all(s in st["done"] for s in servers):
                st["phase"] = "after"
                self.faults.use(record)
        return mode, faults_mod.mark(record) if reset else None, reset

    def _apply_modes(self, desired):
        for name in TCP_SERVERS:
            mode, abandon, mark, reset_queue = desired[name]
            port = self.tcp[name]
            port.maintain()
            old, old_abandon = port.mode, self.abandon[name]
            if reset_queue and old == "backlog":
                n = port.reset_queue()
                self._log("mode", server=name, mode=old, fault=mark, note="reset %d waiting" % n)
            if mode == old and abandon == old_abandon and not port.pending:
                continue
            if mode == old and mode == "silent":
                self.abandon[name] = abandon
                if abandon:
                    for conn in list(self.conns[name]):
                        self.end_conn(conn, "abandon")
                continue
            retry = self._retry_at.get(name)
            if retry is not None and time.monotonic() < retry:
                continue
            result = port.set_mode(mode, reset_waiting=(old == "silent" and old_abandon))
            new = result["mode"]
            if result["error"]:
                self._retry_at[name] = time.monotonic() + net.RETRY_S
            else:
                self._retry_at.pop(name, None)
            self.abandon[name] = abandon and new == "silent"
            notes = ["%s -> %s" % (old, new)]
            if new != mode:
                notes.append("wanted %s" % mode)
            if result["reset"]:
                notes.append("reset %d waiting" % result["reset"])
            if result["error"]:
                notes.append("bind failed, retrying: %s" % result["error"])
            if old == "silent" and new != "silent" and self.abandoned[name]:
                notes.append("reset %d abandoned" % len(self.abandoned[name]))
                for sock in self.abandoned[name]:
                    net.rst_close(sock)
                self.abandoned[name] = []
            restart = (
                name == "pjlink"
                and old == "silent"
                and not old_abandon
                and new == "serve"
                and not self._mode_fault.get(name)
                and self.pj_server is not None
            )
            if restart:
                with self.lock:
                    restart = self.switch("pjlink.restart_on_connectivity", "noop") == "restart"
            if restart:
                self.pj_server.restart()
                notes.append("the PJLink service restarted (pjlink.restart_on_connectivity)")
            self._mode_fault[name] = mark
            if new != old:
                self._log("mode", server=name, mode=new, fault=mark, note="; ".join(notes))
            for conn in list(self.conns[name]):
                if new == "refused":
                    self.end_conn(conn, "rst", note="port refused")
                elif new == "silent" and self.abandon[name]:
                    self.end_conn(conn, "abandon")

    def _manage_holders(self, records):
        wanted = {r["id"]: r for r in records}
        for fid in list(self.holders):
            holder = self.holders[fid]
            if fid not in wanted and not holder.alive:
                del self.holders[fid]
        for fid, record in wanted.items():
            holder = self.holders.get(fid)
            if holder is None or (not holder.alive and record in self.faults.items):
                self.holders[fid] = pjlink.Holder(self, record).start()


class _OneFleet:
    """A fleet of one, for ProjectorServer.control()."""

    def __init__(self, server):
        self.servers = [server]

    def find(self, pj=None):
        return self.servers[0]


class Fleet:
    """Several projectors in one process, sharing one log."""

    def __init__(self, servers, *, log=None, state_dir=None, quiet=True):
        if log is None:
            import os

            log = Log(os.path.join(state_dir, "log.jsonl") if state_dir else None, echo=None if quiet else print)
            self._own_log = True
        else:
            self._own_log = False
        self.log = log
        self.servers = []
        for item in servers:
            if isinstance(item, ProjectorServer):
                if item._own_log and not item.started:
                    item.log.close()
                    item.log = log
                    item._own_log = False
                self.servers.append(item)
            else:
                options = dict(item)
                options.setdefault("log", log)
                options.setdefault("quiet", quiet)
                self.servers.append(ProjectorServer(**options))
        ids = [s.id for s in self.servers]
        if len(set(ids)) != len(ids):
            raise ValueError("two projectors with one id: %s" % ", ".join(ids))
        self._control = None

    def __enter__(self):
        return self.start()

    def __exit__(self, *exc):
        self.stop()

    def __iter__(self):
        return iter(self.servers)

    def start(self):
        try:
            for server in self.servers:
                server.start()
        except Exception:
            self.stop()
            raise
        return self

    def stop(self):
        if self._control is not None:
            try:
                self._control.stop()
            except Exception:
                traceback.print_exc()
            self._control = None
        for server in self.servers:
            server.stop()
        if self._own_log:
            self.log.close()

    def find(self, pj=None):
        if pj in (None, ""):
            if len(self.servers) == 1:
                return self.servers[0]
            raise LookupError("%d projectors run: name one" % len(self.servers))
        for server in self.servers:
            if server.id == pj:
                return server
        raise LookupError("no projector %r" % pj)

    def control(self, **options):
        from . import control as control_mod

        controller = control_mod.Controller(self)
        server = control_mod.ControlServer(controller, **options)
        server.start()
        self._control = server
        return server


def start(profile="ltv3500pro", **options):
    """A started ProjectorServer (§7.4); every port 0 and 127.0.0.1 unless the options say otherwise."""
    return ProjectorServer(profile, **options).start()
