"""The fake projector's control API: what tools/fakepj.py and the tests ask of a running fake
(docs/fake-projector-design.md §6).

Plain HTTP on 127.0.0.1 only (never another address), JSON both ways. Every request carries the header
X-Fakepj-Token with the random token of this run, which only server.json (mode 0600, in the state directory) holds;
a request without it, from another address, or with a Host other than 127.0.0.1:<port> or localhost:<port> (a
browser led there by DNS rebinding) is refused with 403. The token is never printed or logged.

  GET  /projectors                                   {"projectors": [{id, profile, mac, bind, ports, notify}]}
  GET  /state    ?pj&path                            state() plus faults and silent_supported; with path {path, value}
  GET  /log      ?pj&n=50&since&server&kind&conn     {"entries": [...]}, oldest first (§6.4)
  GET  /count    ?pj&kind&server&cmd&frame&action&since   {"count": n}
  GET  /actions  ?pj&since                           {"actions": [{seq, t_ms, channel, conn, action}]}
  POST /key      {pj, key, repeat}                   {ok, state}
  POST /event    {pj, name, args}                    {ok, state}; `address` takes {host, down_s, notify, ports}: host
                                                     moves the bridge's routes to the new address, then the projector's
                                                     link is down for down_s and it notifies from there; ports moves
                                                     the listeners
  POST /set      {pj, path, value}                   {ok}
  POST /profile  {pj, name, set}                     {ok, profile, switches}
  POST /fault    {pj, kind, server, count, match, params}   {ok, fault: {id, ...}}
  POST /clear    {pj, kind}                          {ok, cleared: n}
  POST /wait     {pj, path, equals | in, timeout_s}  {ok, value, waited_s}; at most MAX_WAIT_S
  POST /inject   {pj, from, data | data_b64, from_port, port, session}
                                                     {ok, delivered}: a forged datagram (PU8), as if the host label
                                                     `from` had sent `data` (text of one byte a character, CR as a
                                                     real CR; or data_b64) to the driver's UDP `port` (default 4352)
                                                     through the bridge; from_port defaults to 4352; session: one
                                                     bridge session (default every one that listens on `port`)
  POST /mark     {label}                             {seq}
  POST /reset    {pj}                                {ok}
  POST /stop                                         {ok}
  POST /bridge/...                                   the socket bridge (tools/fakepj/bridge.py, §7.6)
`pj` may be left out when one projector runs. Errors: 400 {"error": text}; 404 for an unknown route; 413 for a body
over MAX_BODY.

API:
  Controller(fleet, *, bridge=None, on_stop=None): the requests above as methods (a bridge over the fleet is made
      when none is given), and
      .dispatch(method, route, query, body) -> (status, dict)
  ControlServer(controller, port=0, token=None): .start() / .stop() / .url / .port / .token
  write_state(state_dir, info) / read_state(state_dir) / remove_state(state_dir, pid=None): server.json
  Client(state_dir, timeout=10): .call(method, route, body=None, query=None) -> dict (ControlError on failure)

The fleet is tools/fakepj/server.py's Fleet (§7.4), or a ProjectorServer's fleet of one: the requests call its
projectors' own methods (info, state, get, key, event, set, set_profile, fault, clear_faults, count, entries, actions,
mark, reset, set_notify). ControlServer starts and stops the controller's bridge with itself. A controller
that makes its own bridge also hands each projector the hooks the bridge needs: `address_hook` (the `address`
event, and a reset, move the routes), `inject_hook` (a forged datagram) and `search_reply_port` (a search reply
goes to the driver's UDP 4352 listener of the address the search went to, §7.6) unless the projector was given its
own.
"""

import base64
import binascii
import contextlib
import hmac
import http.client
import json
import math
import os
import secrets
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

STATE_FILE = "server.json"
TOKEN_HEADER = "X-Fakepj-Token"
LOOPBACK = "127.0.0.1"
MAX_BODY = 1 << 20
MAX_WAIT_S = 60.0
WAIT_STEP_S = 0.01
MAX_REPEAT = 100
DEFAULT_LOG_N = 50
LOG_FILTERS = ("server", "kind", "conn")
COUNT_FILTERS = ("kind", "server", "cmd", "frame", "action")
_MISSING = object()


class ControlError(Exception):
    """The control API refused or could not be reached; the message says why."""


def _int(value, what, minimum=0):
    if value is None or value == "":
        return None
    if isinstance(value, bool):
        raise ValueError("%s must be a whole number" % what)
    try:
        number = int(value)
    except (TypeError, ValueError):
        raise ValueError("%s must be a whole number, not %r" % (what, value)) from None
    if number < minimum:
        raise ValueError("%s must be %d or more" % (what, minimum))
    return number


def _dig(document, path):
    """The value at a dotted path of a nested dict, or _MISSING."""
    node = document
    for part in path.split("."):
        if isinstance(node, dict) and part in node:
            node = node[part]
        else:
            return _MISSING
    return node


class Controller:
    """The control API's requests against a server.Fleet (or anything with .servers and .find(pj)) of
    server.ProjectorServer objects, whose own methods do the work under each projector's lock. Without a `bridge`
    the controller makes one over the fleet (the socket bridge of §7.6, at the first projector's time scale), so
    ProjectorServer.control() and Fleet.control() mount /bridge/ too."""

    def __init__(self, fleet, *, bridge=None, on_stop=None):
        self.fleet = fleet
        self.on_stop = on_stop
        own = bridge is None
        self.bridge = bridge if bridge is not None else self._make_bridge()
        if own:
            self._hook_servers()

    def _make_bridge(self):
        from . import bridge as bridge_mod

        servers = self._servers()
        scale = getattr(servers[0], "scale", 1.0) if servers else 1.0
        return bridge_mod.Bridge(self._bridge_lookup, scale=scale, notify=self._bridge_notify)

    def _bridge_lookup(self, pj):
        server = self.find(pj)
        info = server.info()
        info["modes"] = server.applied_ports()  # what each TCP port shows now, for the bridge's other ports
        with server.lock:
            info["srch_filtered"] = bool(server.switch("udp.srch_filtered", False))  # FM1: no broadcast search
        return info

    def _hook_servers(self):
        """The `address` event moves the bridge's routes; a search reply finds the driver's 4352 listener."""
        for server in self._servers():
            server.address_hook = lambda host, keep=(), dry_run=False, server=server: self.bridge.move_host(
                server.id, host, keep=keep, dry_run=dry_run
            )
            server.inject_hook = lambda from_host, data, port, from_port, session: self.bridge.inject(
                from_host, data, port=port, from_port=from_port, session_id=session
            )
            if server.search_reply_port is None:
                server.search_reply_port = self.bridge.search_reply_port

    def _bridge_notify(self, pj, target):
        self.find(pj).set_notify(target)

    # -- the fleet ---------------------------------------------------------------------------------------------------

    def _servers(self):
        return list(self.fleet.servers)

    def find(self, pj=None):
        """The ProjectorServer `pj` names; the only one when pj is left out; LookupError otherwise."""
        servers = self._servers()
        ids = ", ".join(str(s.id) for s in servers)
        if pj in (None, ""):
            if len(servers) == 1:
                return servers[0]
            raise LookupError("%d projectors run: name one with pj (%s)" % (len(servers), ids))
        for server in servers:
            if server.id == pj:
                return server
        raise LookupError("no projector %r (running: %s)" % (pj, ids))

    def _log_of(self, pj):
        """(the log, the projector id to filter on or None): one projector's entries, or every one's."""
        servers = self._servers()
        if pj in (None, "") and len(servers) > 1:
            return servers[0].log, None
        server = self.find(pj)
        return server.log, server.id

    # -- the requests ------------------------------------------------------------------------------------------------

    def projectors(self):
        return {"projectors": [s.info() for s in self._servers()]}

    def state(self, pj=None, path=None):
        server = self.find(pj)
        document = server.state()
        if not path:
            return document
        value = _dig(document, path)
        if value is _MISSING:
            value = server.get(path)
        return {"path": path, "value": value}

    def log(self, pj=None, n=None, since=None, **filters):
        log, pj_id = self._log_of(pj)
        n = _int(n, "n", 0)
        wanted = {k: filters.get(k) or None for k in LOG_FILTERS}
        entries = log.entries(n=DEFAULT_LOG_N if n is None else n, since=_int(since, "since"), pj=pj_id, **wanted)
        return {"entries": entries}

    def count(self, pj=None, since=None, **filters):
        server = self.find(pj)
        wanted = {k: filters.get(k) or None for k in COUNT_FILTERS}
        return {"count": server.count(since=_int(since, "since"), **wanted)}

    def actions(self, pj=None, since=None):
        return {"actions": self.find(pj).actions(since=_int(since, "since"))}

    def key(self, pj=None, key=None, repeat=None):
        server = self.find(pj)
        if not key or not isinstance(key, str):
            raise ValueError("a key needs its name (power, home, vol_up, pick_hdmi1, ...)")
        repeat = _int(repeat, "repeat", 1) or 1
        if repeat > MAX_REPEAT:
            raise ValueError("repeat is at most %d" % MAX_REPEAT)
        return {"ok": True, "state": server.key(key, repeat=repeat)}

    def event(self, pj=None, name=None, args=None):
        server = self.find(pj)
        if not name or not isinstance(name, str):
            raise ValueError("an event needs a name (mains_off, mains_on, firmware_update, ...)")
        if args is not None and not isinstance(args, dict):
            raise ValueError("an event's args are an object")
        args = dict(args or {})
        if name == "address" and args.get("host") is None and args.get("ports") is None:
            raise ValueError("the address event takes host (the new address) and/or ports ({pjlink, k01, ...})")
        # The server checks the arguments, moves the listeners and (through its address_hook) the bridge's routes.
        return {"ok": True, "state": server.event(name, **args)}

    def inject(self, pj=None, from_host=None, data=None, data_b64=None, port=None, from_port=None, session=None):
        """A forged datagram (address-follow DS21, FW14): the driver's UDP `port` hears `data` from `from_host`,
        a host label that need not be any projector's (ProjectorServer.inject). It goes into the bridge's sessions
        as an event; nothing is sent on a network."""
        server = self.find(pj)
        if self.bridge is None:
            raise ValueError("no socket bridge in this run")
        if (data is None) == (data_b64 is None):
            raise ValueError("inject takes data (text, one byte a character) or data_b64, not both")
        if data is not None:
            if not isinstance(data, str):
                raise ValueError("data is text")
            try:
                raw = data.encode("latin-1")
            except UnicodeEncodeError:
                raise ValueError("data is text of one byte a character (U+0000 to U+00FF); use data_b64") from None
        else:
            try:
                raw = base64.b64decode(str(data_b64).encode("ascii"), validate=True)
            except (binascii.Error, UnicodeEncodeError):
                raise ValueError("data_b64 is not base64") from None
        delivered = server.inject(from_host, raw, from_port, port=4352 if port is None else port, session=session)
        return {"ok": True, "delivered": delivered}

    def set(self, pj=None, path=None, value=None):
        server = self.find(pj)
        if not path or not isinstance(path, str):
            raise ValueError("set needs a dotted path (settings.pjlink, power, identity.inf2, ...)")
        server.set(path, value)
        return {"ok": True}

    def profile(self, pj=None, name=None, set=None):  # noqa: A002 - the §6.2 field
        server = self.find(pj)
        if set is not None and not isinstance(set, dict):
            raise ValueError("a profile's set is an object of dotted paths")
        if name is not None and not isinstance(name, str):
            raise ValueError("a profile's name is text")
        return dict({"ok": True}, **server.set_profile(name, set))

    def fault(self, pj=None, kind=None, server_name=None, count=None, match=None, params=None):
        server = self.find(pj)
        if not kind or not isinstance(kind, str):
            raise ValueError("a fault needs its kind")
        if params is not None and not isinstance(params, dict):
            raise ValueError("a fault's params are an object")
        record = server.fault(kind, server=server_name, count=_int(count, "count", 1), match=match, **(params or {}))
        return {"ok": True, "fault": record}

    def clear(self, pj=None, kind=None):
        return {"ok": True, "cleared": self.find(pj).clear_faults(kind)}

    def wait(self, pj=None, path=None, equals=_MISSING, within=_MISSING, timeout_s=None):
        """Wait until the value at `path` equals `equals` (or is in `within`), at most MAX_WAIT_S."""
        server = self.find(pj)
        if not path or not isinstance(path, str):
            raise ValueError("wait needs a dotted path")
        if (equals is _MISSING) == (within is _MISSING):
            raise ValueError("wait takes one of equals or in")
        if within is not _MISSING and not isinstance(within, list):
            raise ValueError("wait's in is a list of values")
        try:
            limit = 10.0 if timeout_s is None else float(timeout_s)
        except (TypeError, ValueError):
            raise ValueError("timeout_s must be a number of seconds") from None
        if math.isnan(limit) or limit < 0:
            raise ValueError("timeout_s must be a number of seconds, 0 or more")
        limit = min(limit, MAX_WAIT_S)
        started = time.monotonic()
        while True:
            value = self.state(server.id, path)["value"]
            if (equals is not _MISSING and value == equals) or (within is not _MISSING and value in within):
                return {"ok": True, "value": value, "waited_s": round(time.monotonic() - started, 3)}
            if time.monotonic() - started >= limit:
                return {"ok": False, "value": value, "waited_s": round(time.monotonic() - started, 3)}
            time.sleep(WAIT_STEP_S)

    def mark(self, label=None):
        if label is None or isinstance(label, (dict, list)):
            raise ValueError("a mark needs a label")
        servers = self._servers()
        if len(servers) == 1:
            return {"seq": servers[0].mark(str(label))}
        return {"seq": servers[0].log.mark(str(label))}

    def reset(self, pj=None):
        self.find(pj).reset()
        return {"ok": True}

    def stop(self):
        if self.on_stop:
            self.on_stop()
        return {"ok": True}

    # -- dispatch ----------------------------------------------------------------------------------------------------

    def dispatch(self, method, route, query, body):
        """(status, answer) of one control request."""
        query = query or {}
        body = body or {}
        pj = body.get("pj", query.get("pj"))
        try:
            if route.startswith("/bridge/"):
                if method != "POST":
                    return 404, {"error": "the bridge takes POST only"}
                if self.bridge is None:
                    return 404, {"error": "no socket bridge in this run"}
                return self.bridge.dispatch(route[len("/bridge") :], body)
            if method == "GET":
                if route == "/projectors":
                    return 200, self.projectors()
                if route == "/state":
                    return 200, self.state(pj, query.get("path"))
                if route == "/log":
                    filters = {k: query.get(k) for k in LOG_FILTERS}
                    return 200, self.log(pj, query.get("n"), query.get("since"), **filters)
                if route == "/count":
                    filters = {k: query.get(k) for k in COUNT_FILTERS}
                    return 200, self.count(pj, query.get("since"), **filters)
                if route == "/actions":
                    return 200, self.actions(pj, query.get("since"))
            if method == "POST":
                if route == "/key":
                    return 200, self.key(pj, body.get("key"), body.get("repeat"))
                if route == "/event":
                    return 200, self.event(pj, body.get("name"), body.get("args"))
                if route == "/set":
                    if "value" not in body:
                        raise ValueError("set needs a value")
                    return 200, self.set(pj, body.get("path"), body["value"])
                if route == "/profile":
                    return 200, self.profile(pj, body.get("name"), body.get("set"))
                if route == "/fault":
                    return 200, self.fault(
                        pj,
                        body.get("kind"),
                        body.get("server"),
                        body.get("count"),
                        body.get("match"),
                        body.get("params"),
                    )
                if route == "/clear":
                    return 200, self.clear(pj, body.get("kind"))
                if route == "/wait":
                    return 200, self.wait(
                        pj,
                        body.get("path"),
                        body["equals"] if "equals" in body else _MISSING,
                        body["in"] if "in" in body else _MISSING,
                        body.get("timeout_s"),
                    )
                if route == "/inject":
                    return 200, self.inject(
                        pj,
                        body.get("from"),
                        body.get("data"),
                        body.get("data_b64"),
                        body.get("port"),
                        body.get("from_port"),
                        body.get("session"),
                    )
                if route == "/mark":
                    return 200, self.mark(body.get("label"))
                if route == "/reset":
                    return 200, self.reset(pj)
                if route == "/stop":
                    return 200, self.stop()
        except (ValueError, LookupError, TypeError) as error:
            text = error.args[0] if isinstance(error, KeyError) and error.args else str(error)
            return 400, {"error": "%s: %s" % (error.__class__.__name__, text)}
        except OSError as error:
            return 400, {"error": "OSError: %s" % error}
        return 404, {"error": "no such control request: %s %s" % (method, route)}


class _ControlHandler(BaseHTTPRequestHandler):
    server_version = "fakepj-control"
    sys_version = ""
    protocol_version = "HTTP/1.0"

    def log_message(self, format, *args):
        pass  # the request line may carry a query; nothing here is printed, the token never is

    def version_string(self):
        return self.server_version

    def _answer(self, status, body):
        payload = json.dumps(body, sort_keys=True).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(payload)

    def _allowed(self):
        port = self.server.server_address[1]
        host = (self.headers.get("Host") or "").strip().lower()
        if self.client_address[0] != LOOPBACK or host not in ("%s:%d" % (LOOPBACK, port), "localhost:%d" % port):
            return False
        sent = self.headers.get(TOKEN_HEADER) or ""
        return hmac.compare_digest(sent.encode("utf-8"), self.server.token.encode("utf-8"))

    def _handle(self):
        if not self._allowed():
            self._answer(403, {"error": "refused: the control API takes the token of server.json on 127.0.0.1"})
            return
        parsed = urllib.parse.urlsplit(self.path)
        query = {k: v[-1] for k, v in urllib.parse.parse_qs(parsed.query).items()}
        body = {}
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            self._answer(400, {"error": "a bad Content-Length"})
            return
        if length > MAX_BODY or length < 0:
            self._answer(413, {"error": "the body is over %d bytes" % MAX_BODY})
            return
        if length:
            try:
                body = json.loads(self.rfile.read(length).decode("utf-8"))
            except (UnicodeDecodeError, ValueError):
                self._answer(400, {"error": "the body is not JSON"})
                return
            if not isinstance(body, dict):
                self._answer(400, {"error": "the body is not a JSON object"})
                return
        status, answer = self.server.controller.dispatch(self.command, parsed.path, query, body)
        self._answer(status, answer)

    do_GET = do_POST = _handle


class ControlServer:
    """The control API on 127.0.0.1:`port` (0: a free one)."""

    def __init__(self, controller, port=0, token=None):
        self.controller = controller
        self.token = token or secrets.token_hex(32)
        self._httpd = ThreadingHTTPServer((LOOPBACK, int(port)), _ControlHandler)
        self._httpd.daemon_threads = True
        self._httpd.controller = controller
        self._httpd.token = self.token
        self._thread = None

    @property
    def port(self):
        return self._httpd.server_address[1]

    @property
    def url(self):
        return "http://%s:%d" % (LOOPBACK, self.port)

    def start(self):
        bridge = getattr(self.controller, "bridge", None)
        if bridge is not None:
            bridge.start()
        self._thread = threading.Thread(
            target=self._httpd.serve_forever, kwargs={"poll_interval": 0.05}, name="fakepj-control", daemon=True
        )
        self._thread.start()
        return self

    def stop(self):
        if self._thread is not None:
            self._httpd.shutdown()
            self._thread.join(timeout=5)
            self._thread = None
        self._httpd.server_close()
        bridge = getattr(self.controller, "bridge", None)
        if bridge is not None:
            bridge.stop()


def state_path(state_dir):
    return os.path.join(state_dir, STATE_FILE)


def write_state(state_dir, info):
    """server.json, mode 0600 from its creation (mkstemp), written whole and moved into place: it holds the token."""
    os.makedirs(state_dir, mode=0o700, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=state_dir, prefix=".server-", suffix=".json")
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(info, handle, indent=2, sort_keys=True)
            handle.write("\n")
        os.replace(tmp, state_path(state_dir))
    except BaseException:
        with contextlib.suppress(OSError):
            os.unlink(tmp)
        raise
    return state_path(state_dir)


def read_state(state_dir):
    """server.json of the running fake; ControlError when there is none."""
    try:
        with open(state_path(state_dir), encoding="utf-8") as handle:
            info = json.load(handle)
    except FileNotFoundError:
        raise ControlError(
            "no fake running: %s not found (start one with tools/fakepj.py serve)" % state_path(state_dir)
        ) from None
    except ValueError as error:
        raise ControlError("%s is not JSON: %s" % (state_path(state_dir), error)) from None
    if not isinstance(info, dict):
        raise ControlError("%s is not a JSON object" % state_path(state_dir))
    return info


def remove_state(state_dir, pid=None):
    """Remove server.json (only when it is this process's, if `pid` is given)."""
    path = state_path(state_dir)
    with contextlib.suppress(OSError, ValueError, AttributeError):
        if pid is not None:
            with open(path, encoding="utf-8") as handle:
                if json.load(handle).get("pid") != pid:
                    return
        os.unlink(path)


class Client:
    """One control request at a time to the fake whose server.json is in state_dir."""

    def __init__(self, state_dir, timeout=10.0):
        info = read_state(state_dir)
        self.url = info.get("control_url")
        self.token = info.get("token")
        self.timeout = timeout
        if not self.url or not self.token:
            raise ControlError("%s has no control_url or token" % state_path(state_dir))
        if not str(self.url).startswith("http://%s:" % LOOPBACK):
            raise ControlError("the control API is on 127.0.0.1 only, not %s" % self.url)

    def call(self, method, route, body=None, query=None, timeout=None):
        url = self.url + route
        if query:
            url += "?" + urllib.parse.urlencode({k: v for k, v in query.items() if v is not None})
        data = json.dumps(body).encode("utf-8") if body is not None else None
        request = urllib.request.Request(url, data=data, method=method)
        request.add_header(TOKEN_HEADER, self.token)
        if data is not None:
            request.add_header("Content-Type", "application/json")
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))  # never through a proxy
        try:
            with opener.open(request, timeout=timeout or self.timeout) as response:
                return json.loads(response.read().decode("utf-8"))
        except urllib.error.HTTPError as error:
            with error:
                try:
                    detail = json.loads(error.read().decode("utf-8")).get("error")
                except (ValueError, UnicodeDecodeError, AttributeError):
                    detail = None
            raise ControlError(detail or "HTTP %d" % error.code) from None
        except (urllib.error.URLError, http.client.HTTPException, OSError, ValueError) as error:
            # HTTPException: something that is not this API answers there (a port reused since the fake stopped).
            raise ControlError("the fake does not answer at %s: %r" % (self.url, error)) from None
