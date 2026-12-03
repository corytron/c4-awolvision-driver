#!/usr/bin/env python3
"""A fake AWOL Vision LTV-3500 Pro on this VM, for testing the projector driver without the projector.

The contract is docs/fake-projector-design.md (§6 this tool, §7 the processes). `serve` runs one or more fake
projectors (PJLink on TCP and UDP 4352, the 4660 server, a Wake-on-LAN listener) and a control API on 127.0.0.1;
every other command but `conform` drives the running fake through that API, found through <state-dir>/server.json
(mode 0600; it holds the run's token, which is never printed).

  serve [--pj SPEC]... [--live] [--bind ADDRESS] [--control-port 8095] [--state-dir DIR]
        [--time-scale X] [--start on|standby|off] [--set SWITCH=VALUE]... [--notify HOST:PORT]
        [--wol-port N]... [--quiet]
      SPEC: PROFILE[,id=ID][,mac=MAC][,host=ADDRESS][,also=ADDRESS[+ADDRESS]...][,pjlink=PORT][,k01=PORT]
            [,udp=PORT][,wol=PORT]
            host: the address LABEL the projector answers at (what the socket bridge's routes and `state` call
            it; default 10.0.2.160, a placeholder), also: more labels of a dual-homed one, joined with +; the
            sockets still bind --bind
      Without --live everything binds 127.0.0.1: one ltv3500pro on 4352 (TCP), 4660, 4352 (UDP) and
      Wake-on-LAN 8096 unless SPEC gives ports (0: any free one). --wol-port gives the Wake-on-LAN ports of
      every projector whose SPEC has none. --set adds a dotted override (switches.wol.from_off=true).
  state [--pj ID] [--path DOTTED]          key NAME [--pj ID] [--repeat N]
  set PATH VALUE [--pj ID]                 event NAME [KEY=VALUE]... [--pj ID]
  fault KIND [KEY=VALUE]... [--server S] [--count N] [--match M] [--pj ID]
  fault clear [KIND] [--pj ID]             profile [NAME] [--set SWITCH=VALUE]... [--pj ID]
  inject FROM DATA [--from-port N] [--port N] [--session S] [--pj ID]
  log [--pj ID] [-n 50] [--since SEQ] [--server S] [--kind K] [--json] [--follow]
  count [--pj ID] [--kind K] [--server S] [--cmd C] [--frame F] [--action A] [--since SEQ]
  wait PATH VALUE [--timeout 30] [--pj ID]   mark LABEL   projectors   stop
  conform record|diff ...                  (§8; forwards to fakepj.conformance.main)

`event address host=10.0.2.161 down_s=2 notify=true` moves the projector to a new address (the socket bridge's
routes follow, the old address goes silent; its link is down for down_s, then it notifies from the new address
unless notify is false or the switch udp.lkup_on_address_change is off; `ports={...}` moves the listeners; a fake
started with --live is refused a new host, its sockets stay bound to their own address; a `reset` puts the address and
the routes back; an address another projector is routed at, or no projector's at all, is refused).
`inject` is a forged datagram (PU8): the driver's UDP port (4352) hears DATA from FROM,
a host label that need not be any projector's; DATA is written as the log writes bytes (a backslash then r, n or
a second backslash, or backslash x and two hex digits); it reaches the sessions of the socket bridge that listen
on that port and nothing else (address-follow DS21, FW14).

VALUE and KEY=VALUE values are JSON when they parse (2, true, "x", {...}), else text. --state-dir (default
build/fakepj) may come before or after the command. Exit 0 on success, 1 on a refusal or an unreachable fake (the
message says which), 2 on usage. Standard library only; runs under python3 -I.
"""

import argparse
import base64
import ipaddress
import json
import os
import signal
import sys
import threading
import time

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)
sys.path.insert(0, TOOLS)  # also under python3 -I, which leaves the script's directory out

from fakepj import control  # noqa: E402  (the package tools/fakepj/)

DEFAULT_PROFILE = "ltv3500pro"
DEFAULT_PORTS = {"pjlink": 4352, "k01": 4660, "udp": 4352}
DEFAULT_WOL_PORT = 8096
DEFAULT_CONTROL_PORT = 8095
DEFAULT_STATE_DIR = os.path.join(ROOT, "build", "fakepj")
SPEC_KEYS = ("id", "mac", "host", "also", "pjlink", "k01", "udp", "wol")
FOLLOW_EVERY_S = 0.2


class UsageError(Exception):
    """A command line the tool cannot run (exit 2)."""


def _value(text):
    """A VALUE: JSON when it parses (2, true, "x", {...}), else the text itself."""
    try:
        return json.loads(text)
    except ValueError:
        return text


def _pairs(items, what="KEY=VALUE"):
    out = {}
    for item in items or []:
        if "=" not in item or item.startswith("="):
            raise UsageError("%r is not %s" % (item, what))
        key, text = item.split("=", 1)
        out[key] = _value(text)
    return out


def _port(text, what):
    try:
        port = int(text)
    except (TypeError, ValueError):
        raise UsageError("%s must be a port number, not %r" % (what, text)) from None
    if not 0 <= port < 65536:
        raise UsageError("%s must be a port from 0 to 65535" % what)
    return port


def parse_spec(text, index):
    """--pj SPEC -> {"profile", "id", "mac", "ports": {...} (only those given), "wol": [port] or None}."""
    parts = [p.strip() for p in str(text).split(",")]
    if not parts[0] or "=" in parts[0]:
        raise UsageError("a --pj SPEC starts with its profile: %r" % text)
    spec = {"profile": parts[0], "id": "pj%d" % index, "mac": None, "ports": {}, "wol": None, "host": None, "also": []}
    for part in parts[1:]:
        if "=" not in part:
            raise UsageError("%r in --pj %s is not KEY=VALUE" % (part, text))
        key, value = part.split("=", 1)
        if key not in SPEC_KEYS:
            raise UsageError("--pj takes %s, not %r" % (", ".join(SPEC_KEYS), key))
        if key == "id":
            if not value or not all(c.isalnum() or c in "-_" for c in value):
                raise UsageError("a projector id is letters, digits, - and _: %r" % value)
            spec["id"] = value
        elif key == "mac":
            spec["mac"] = value
        elif key == "host":
            spec["host"] = _label(value, "host")
        elif key == "also":
            spec["also"] = [_label(item, "also") for item in value.split("+")]
        elif key == "wol":
            spec["wol"] = [_port(value, "wol")]
        else:
            spec["ports"][key] = _port(value, key)
    return spec


def _label(text, what):
    """An address label of a --pj SPEC: an IPv4 literal (the bridge resolves no names)."""
    try:
        return str(ipaddress.IPv4Address(text))
    except ValueError:
        raise UsageError("--pj %s must be an IPv4 address, not %r" % (what, text)) from None


def _host_port(text, what):
    host, sep, port = str(text).rpartition(":")
    if not sep or not host:
        raise UsageError("%s is HOST:PORT, not %r" % (what, text))
    try:
        ipaddress.IPv4Address(host)
    except ValueError:
        raise UsageError("%s's host must be an IPv4 address: %r" % (what, host)) from None
    return host, _port(port, what)


def _loopback(host):
    return ipaddress.IPv4Address(host).is_loopback


# -- serve --------------------------------------------------------------------------------------------------------


def serve_plan(args):
    """What `serve` will start, checked before anything binds: (projector specs, bind address, notify target)."""
    bind = args.bind or "127.0.0.1"
    try:
        ipaddress.IPv4Address(bind)
    except ValueError:
        raise UsageError("--bind must be an IPv4 address: %r" % bind) from None
    if bind != "127.0.0.1" and not args.live:
        raise UsageError("--bind %s needs --live: without it everything stays on 127.0.0.1" % bind)
    notify = _host_port(args.notify, "--notify") if args.notify else None
    if notify and not args.live and not _loopback(notify[0]):
        raise UsageError("--notify %s:%d needs --live: without it nothing is sent off 127.0.0.1" % notify)
    if args.time_scale is not None and not args.time_scale > 0:
        raise UsageError("--time-scale must be above 0")
    wol_ports = [_port(p, "--wol-port") for p in (args.wol_port or [])] or [DEFAULT_WOL_PORT]
    specs = [parse_spec(text, i + 1) for i, text in enumerate(args.pj or [DEFAULT_PROFILE])]
    ids = [s["id"] for s in specs]
    if len(set(ids)) != len(ids):
        raise UsageError("two projectors share an id: %s" % ", ".join(ids))
    for spec in specs:
        ports = dict(DEFAULT_PORTS)
        ports.update(spec["ports"])
        spec["ports"] = ports
        spec["wol"] = spec["wol"] if spec["wol"] is not None else list(wol_ports)
    return specs, bind, notify


def start_fleet(args, specs, bind, notify, state_dir):
    """The started server.Fleet of the specs (tools/fakepj/server.py, §7.4), its log in <state-dir>/log.jsonl."""
    from fakepj import server

    overrides = _pairs(args.set, "SWITCH=VALUE")
    options = []
    for spec in specs:
        options.append(
            {
                "profile": spec["profile"],
                "set": overrides or None,
                "pj_id": spec["id"],
                "mac": spec["mac"],
                "time_scale": args.time_scale or 1.0,
                "start": args.start,
                "notify": notify,
                "bind": bind,
                "live": bool(args.live),
                "ports": dict(spec["ports"]),
                "wol_ports": list(spec["wol"]),
                "host": spec["host"],
                "also_at": list(spec["also"]),
            }
        )
    fleet = server.Fleet(options, state_dir=state_dir, quiet=args.quiet)
    return fleet.start()


def _describe(info):
    ports = info.get("ports") or {}
    return "fakepj: %s %s %s on %s: PJLink TCP %s, 4660 %s, UDP %s, Wake-on-LAN %s" % (
        info.get("id"),
        info.get("profile"),
        info.get("mac"),
        info.get("bind"),
        ports.get("pjlink"),
        ports.get("k01"),
        ports.get("udp"),
        ",".join(str(p) for p in ports.get("wol") or []) or "none",
    )


def cmd_serve(args):
    specs, bind, notify = serve_plan(args)
    state_dir = args.state_dir
    os.makedirs(state_dir, mode=0o700, exist_ok=True)
    stopped = threading.Event()

    def on_signal(signum, frame):
        del signum, frame
        stopped.set()

    # Before anything binds or server.json exists, so a SIGTERM always ends in the clean-up below.
    signal.signal(signal.SIGINT, on_signal)
    signal.signal(signal.SIGTERM, on_signal)
    fleet = start_fleet(args, specs, bind, notify, state_dir)
    ctl = None
    try:
        controller = control.Controller(fleet, on_stop=stopped.set)
        ctl = control.ControlServer(controller, port=args.control_port).start()
        servers = list(fleet.servers)
        info = {
            "pid": os.getpid(),
            "control_url": ctl.url,
            "token": ctl.token,
            "started": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
            "live": bool(args.live),
            "silent_supported": all(bool(s.silent_supported) for s in servers),
            "time_scale": args.time_scale or 1.0,
            "projectors": [s.info() for s in servers],
        }
        path = control.write_state(state_dir, info)
        for s in servers:
            print(_describe(s.info()), flush=True)
        if args.live:
            print(
                "fakepj: LIVE: sends only to %s and to the senders of searches"
                % ("%s:%d" % notify if notify else "no notification address"),
                flush=True,
            )
        print(
            "fakepj: control %s; its token in %s (mode 0600); log %s"
            % (ctl.url, path, os.path.join(state_dir, "log.jsonl")),
            flush=True,
        )
        while not stopped.wait(0.2):
            pass
    finally:
        if ctl is not None:
            ctl.stop()
        fleet.stop()
        control.remove_state(state_dir, pid=os.getpid())
        print("fakepj: stopped", flush=True)
    return 0


# -- the client commands ------------------------------------------------------------------------------------------


def _client(args):
    return control.Client(args.state_dir)


def _print(answer):
    print(json.dumps(answer, indent=2, sort_keys=True))


def cmd_state(args):
    _print(_client(args).call("GET", "/state", query={"pj": args.pj, "path": args.path}))
    return 0


def cmd_key(args):
    answer = _client(args).call("POST", "/key", {"pj": args.pj, "key": args.name, "repeat": args.repeat})
    _print(answer)
    return 0


def cmd_set(args):
    _print(_client(args).call("POST", "/set", {"pj": args.pj, "path": args.path, "value": _value(args.value)}))
    return 0


def cmd_event(args):
    _print(_client(args).call("POST", "/event", {"pj": args.pj, "name": args.name, "args": _pairs(args.pairs)}))
    return 0


def cmd_fault(args):
    client = _client(args)
    if args.kind == "clear":
        if len(args.pairs) > 1:
            raise UsageError("fault clear takes at most one KIND")
        kind = args.pairs[0] if args.pairs else None
        _print(client.call("POST", "/clear", {"pj": args.pj, "kind": kind}))
        return 0
    body = {
        "pj": args.pj,
        "kind": args.kind,
        "server": args.server,
        "count": args.count,
        "match": args.match,
        "params": _pairs(args.pairs),
    }
    _print(client.call("POST", "/fault", body))
    return 0


def cmd_inject(args):
    from fakepj import log as fakelog

    try:
        raw = fakelog.unescape(args.data)
    except ValueError as error:
        raise UsageError("DATA: %s" % error) from None
    body = {
        "pj": args.pj,
        "from": args.from_host,
        "data_b64": base64.b64encode(raw).decode("ascii"),
        "port": args.port,
        "from_port": args.from_port,
        "session": args.session,
    }
    _print(_client(args).call("POST", "/inject", body))
    return 0


def cmd_profile(args):
    body = {"pj": args.pj, "name": args.name, "set": _pairs(args.set, "SWITCH=VALUE") or None}
    _print(_client(args).call("POST", "/profile", body))
    return 0


def _format_entry(entry):
    try:
        from fakepj import log as fakelog

        return fakelog.format_entry(entry)
    except ImportError:
        return json.dumps(entry, sort_keys=True)


def cmd_log(args):
    client = _client(args)
    query = {"pj": args.pj, "n": args.n, "since": args.since, "server": args.server, "kind": args.kind}

    def show(entries):
        for entry in entries:
            print(json.dumps(entry, sort_keys=True) if args.json else _format_entry(entry), flush=True)

    entries = client.call("GET", "/log", query=query)["entries"]
    show(entries)
    if not args.follow:
        return 0
    last = entries[-1]["seq"] if entries else args.since
    if last is None:
        last = 0
    while True:
        time.sleep(FOLLOW_EVERY_S)
        try:
            entries = client.call("GET", "/log", query=dict(query, n=control.DEFAULT_LOG_N * 100, since=last))[
                "entries"
            ]
        except control.ControlError:
            print("fakepj.py: the fake stopped", file=sys.stderr)
            return 0
        show(entries)
        if entries:
            last = entries[-1]["seq"]


def cmd_count(args):
    query = {
        "pj": args.pj,
        "kind": args.kind,
        "server": args.server,
        "cmd": args.cmd,
        "frame": args.frame,
        "action": args.action,
        "since": args.since,
    }
    print(_client(args).call("GET", "/count", query=query)["count"])
    return 0


def cmd_wait(args):
    if args.timeout < 0:
        raise UsageError("--timeout must be 0 or more")
    body = {"pj": args.pj, "path": args.path, "equals": _value(args.value), "timeout_s": args.timeout}
    answer = _client(args).call("POST", "/wait", body, timeout=min(args.timeout, control.MAX_WAIT_S) + 10)
    _print(answer)
    if not answer.get("ok"):
        print(
            "fakepj.py: %s is still %s after %ss"
            % (args.path, json.dumps(answer.get("value")), answer.get("waited_s")),
            file=sys.stderr,
        )
        return 1
    return 0


def cmd_mark(args):
    print(_client(args).call("POST", "/mark", {"label": args.label})["seq"])
    return 0


def cmd_projectors(args):
    _print(_client(args).call("GET", "/projectors"))
    return 0


def cmd_stop(args):
    _print(_client(args).call("POST", "/stop"))
    return 0


def cmd_conform(args):
    try:
        from fakepj import conformance
    except ImportError as error:
        print("fakepj.py: conform needs tools/fakepj/conformance.py: %s" % error, file=sys.stderr)
        return 1
    return conformance.main(list(args.rest))


# -- the parser ---------------------------------------------------------------------------------------------------


def build_parser():
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--state-dir", default=argparse.SUPPRESS, help="where server.json lives (build/fakepj)")

    # argparse exits 2 on a usage error, as §6.3 wants.
    parser = argparse.ArgumentParser(
        prog="fakepj.py", description="A fake LTV-3500 Pro (docs/fake-projector-design.md)."
    )
    parser.add_argument("--state-dir", default=DEFAULT_STATE_DIR, help="where server.json lives (%(default)s)")
    sub = parser.add_subparsers(dest="cmd", required=True)

    def command(name, func, help_text, aliases=()):
        p = sub.add_parser(name, help=help_text, parents=[common], aliases=list(aliases))
        p.set_defaults(func=func)
        return p

    def with_pj(p):
        p.add_argument("--pj", default=None, help="the projector id (needed when several run)")
        return p

    serve = command("serve", cmd_serve, "run the fake projectors and the control API")
    serve.add_argument("--pj", action="append", metavar="SPEC", help="PROFILE[,id=ID][,mac=MAC][,pjlink=PORT]...")
    serve.add_argument("--live", action="store_true", help="allow another address than 127.0.0.1 (never in tests)")
    serve.add_argument("--bind", default=None, help="the projectors' address (127.0.0.1; another needs --live)")
    serve.add_argument("--control-port", type=int, default=DEFAULT_CONTROL_PORT, help="on 127.0.0.1 (%(default)s)")
    serve.add_argument("--time-scale", type=float, default=None, help="fake seconds per real second (1)")
    serve.add_argument("--start", choices=("on", "standby", "off"), default="on", help="the power state at start")
    serve.add_argument("--set", action="append", metavar="SWITCH=VALUE", help="a dotted override of the profile")
    serve.add_argument("--notify", default=None, metavar="HOST:PORT", help="where notifications go")
    serve.add_argument("--wol-port", action="append", metavar="N", help="a Wake-on-LAN port (8096; repeatable)")
    serve.add_argument("--quiet", action="store_true", help="no log lines on stdout")

    state = with_pj(command("state", cmd_state, "the projector's state, faults and silent_supported"))
    state.add_argument("--path", default=None, help="one dotted path (ports.pjlink)")

    key = with_pj(command("key", cmd_key, "press a remote key"))
    key.add_argument("name")
    key.add_argument("--repeat", type=int, default=None)

    setp = with_pj(command("set", cmd_set, "change a dotted path (settings, AV fields, power, identity)"))
    setp.add_argument("path")
    setp.add_argument("value")

    event = with_pj(command("event", cmd_event, "a house event (mains_off, firmware_update, address, ...)"))
    event.add_argument("name")
    event.add_argument("pairs", nargs="*", metavar="KEY=VALUE")

    fault = with_pj(command("fault", cmd_fault, "add a fault, or `fault clear [KIND]`"))
    fault.add_argument("kind")
    fault.add_argument("pairs", nargs="*", metavar="KEY=VALUE")
    fault.add_argument("--server", default=None)
    fault.add_argument("--count", type=int, default=None)
    fault.add_argument("--match", default=None)

    inject = with_pj(command("inject", cmd_inject, "a forged UDP datagram the driver hears"))
    inject.set_defaults(port=None, from_port=None)
    inject.add_argument("from_host", metavar="FROM", help="the host label it seems to come from (an IPv4 address)")
    inject.add_argument("data", metavar="DATA", help="the bytes, escaped as the log does (\\r, \\n, \\xNN)")
    inject.add_argument("--port", type=int, default=None, help="the driver's UDP port that hears it (4352)")
    inject.add_argument("--from-port", type=int, default=None, help="the source port it seems to come from (4352)")
    inject.add_argument("--session", default=None, help="one bridge session (default: every one listening on it)")

    profile = with_pj(command("profile", cmd_profile, "switch the profile or patch switches live"))
    profile.add_argument("name", nargs="?", default=None)
    profile.add_argument("--set", action="append", metavar="SWITCH=VALUE")

    log = with_pj(command("log", cmd_log, "the log (§6.4)"))
    log.add_argument("-n", type=int, default=control.DEFAULT_LOG_N)
    log.add_argument("--since", type=int, default=None)
    log.add_argument("--server", default=None)
    log.add_argument("--kind", default=None)
    log.add_argument("--json", action="store_true", help="one JSON object a line")
    log.add_argument("--follow", action="store_true", help="keep printing new entries until the fake stops")

    count = with_pj(command("count", cmd_count, "how many log entries match"))
    for name in ("kind", "server", "cmd", "frame", "action"):
        count.add_argument("--" + name, default=None)
    count.add_argument("--since", type=int, default=None)

    wait = with_pj(command("wait", cmd_wait, "wait until a dotted path has a value"))
    wait.add_argument("path")
    wait.add_argument("value")
    wait.add_argument("--timeout", type=float, default=30.0)

    mark = command("mark", cmd_mark, "a marker in the log; prints its seq")
    mark.add_argument("label")

    command("projectors", cmd_projectors, "the running projectors")
    command("stop", cmd_stop, "stop the fake")

    conform = command("conform", cmd_conform, "the conformance script (§8)")
    conform.add_argument("rest", nargs=argparse.REMAINDER)
    return parser


def main(argv=None):
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except UsageError as error:
        parser.print_usage(sys.stderr)
        print("fakepj.py: %s" % error, file=sys.stderr)
        return 2
    except (control.ControlError, ValueError, LookupError, OSError) as error:
        print("fakepj.py: %s" % error, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
