"""Fault records, matching and counting for the fake projector (docs/fake-projector-design.md §5).

A fault is added through the control API (POST /fault) or a scenario step, lives until cleared or for `count`
uses, and marks every log entry it altered with "<kind>#<id>". What a use is depends on the kind: a connection
for the connection faults (holder, wedged, greeting_delay), a line or a chunk for the command faults
(reply_delay, lose_reply, reset_mid_reply), a boot for boot_silent, a datagram for udp_drop, a packet for
wol_ignore. The port faults (hung, refuse, blackhole) last until cleared (a count is refused: the kernel, not
the fake, meets the connections they affect). k01_close acts once, when it is added. boot_hang, slow_boot and
ui_busy are the model's (Projector.model_fault); their count is the model's business and is passed to it.

`server` names the server a fault acts on; left out, the fault acts on every server its kind applies to.
`match` narrows a command fault: a PJLink command (`POWR`, or with its parameter `POWR 0`) or a 4660 row id
(`power_off`).

Every method is called under the projector's lock (ProjectorServer), so the class has none of its own.

API:
  Faults()
    .add(kind, server=None, count=None, match=None, **params) -> the record (a copy)
    .clear(kind=None) -> how many were cleared
    .active(kind=None, server=None) -> the live records (not copies)
    .find(kind, server, cmd=None, where=None) -> the first live record of `kind` acting on `server`, matching
        `cmd` (and where(record), when given)
    .use(record) -> spends one use; True when that was its last
    .records() -> copies of the live records, for GET /state
  mark(record) -> "<kind>#<id>"
  param(record, name, server=None) -> the record's parameter, its default filled in
"""

import math

# kind: (servers it may act on, default parameters, unit of `count`)
KINDS = {
    "holder": (("pjlink",), {"hold_s": 30.0, "gap_s": 0.1, "repeat": None, "ends_with": "close"}, "connection"),
    "wedged": (("pjlink",), {}, "connection"),
    "greeting_delay": (("pjlink",), {"ms": 3000}, "connection"),
    "reply_delay": (("pjlink", "k01"), {"ms": 8000, "phase": "after_action"}, "command"),
    "lose_reply": (("pjlink", "k01"), {"then": None, "hold_s": 30.0}, "command"),
    "reset_mid_reply": (("pjlink", "k01"), {"bytes": None}, "command"),
    "boot_silent": (("pjlink", "k01"), {"s": 10.0, "then": "serve"}, "boot"),
    "boot_hang": (("model",), {}, "model"),
    "slow_boot": (("model",), {"factor": 3.0}, "model"),
    "hung": (("pjlink", "k01"), {}, "port"),
    "refuse": (("pjlink", "k01"), {}, "port"),
    "blackhole": (("pjlink", "k01"), {}, "port"),
    "ui_busy": (("model",), {"ms": 2000}, "model"),
    "k01_close": (("k01",), {}, "instant"),
    "udp_drop": (("udp",), {"what": "notify"}, "datagram"),
    "wol_ignore": (("wol",), {}, "packet"),
}
MODEL_KINDS = ("boot_hang", "slow_boot", "ui_busy")
PORT_KINDS = ("refuse", "blackhole", "hung")  # in this order of precedence
CHOICES = {
    ("reply_delay", "phase"): ("after_action", "before_action"),
    ("boot_silent", "then"): ("serve", "reset"),
    ("udp_drop", "what"): ("notify", "ackn", "all"),
}
LOSE_REPLY_THEN = {"pjlink": ("fin", "rst", "hold"), "k01": ("keep", "fin", "rst")}
NUMBER_PARAMS = ("hold_s", "gap_s", "ms", "s", "factor")


def _number(value, what):
    if isinstance(value, bool) or not isinstance(value, (int, float)) or math.isnan(value) or value < 0:
        raise ValueError("%s must be a number from 0" % what)
    return value


def mark(record):
    return "%s#%d" % (record["kind"], record["id"])


def param(record, name, server=None):
    """The record's parameter `name`; lose_reply's `then` defaults by server (pjlink fin, k01 keep)."""
    value = record["params"].get(name)
    if value is None and record["kind"] == "lose_reply" and name == "then":
        return "keep" if server == "k01" else "fin"
    return value


def cmd_matches(match, cmd):
    """Whether a PJLink command (`POWR 0`) or a 4660 row id (`power_off`) is what `match` names. `POWR` matches
    every POWR line; `POWR 0` only that one."""
    if match is None:
        return True
    if cmd is None:
        return False
    match = str(match)
    if cmd == match:
        return True
    return cmd.split(" ", 1)[0] == match


class Faults:
    def __init__(self):
        self.items = []
        self._next = 1

    def add(self, kind, server=None, count=None, match=None, **params):
        if kind not in KINDS:
            raise ValueError("no fault %r (have %s)" % (kind, ", ".join(KINDS)))
        servers, defaults, unit = KINDS[kind]
        if server is not None and server not in servers:
            raise ValueError("fault %s acts on %s, not %r" % (kind, " or ".join(servers), server))
        if count is not None:
            if isinstance(count, bool) or not isinstance(count, int) or count < 1:
                raise ValueError("a count is a whole number from 1")
            if unit == "port":
                raise ValueError("fault %s lasts until cleared; it takes no count" % kind)
        if kind == "wol_ignore" and count is None:
            count = 1
        if match is not None and unit not in ("command",):
            raise ValueError("fault %s takes no match (only reply_delay, lose_reply, reset_mid_reply)" % kind)
        unknown = sorted(set(params) - set(defaults))
        if unknown:
            raise ValueError("fault %s takes no parameter %s" % (kind, ", ".join(unknown)))
        merged = dict(defaults)
        merged.update({k: v for k, v in params.items() if v is not None})
        for name in NUMBER_PARAMS:
            if name in merged and merged[name] is not None:
                merged[name] = _number(merged[name], name)
        for (k, name), allowed in CHOICES.items():
            if k == kind and merged.get(name) not in allowed:
                raise ValueError("%s's %s is one of %s" % (kind, name, ", ".join(allowed)))
        if kind == "lose_reply" and merged.get("then") is not None:
            ok = set()
            for s in [server] if server else servers:
                ok |= set(LOSE_REPLY_THEN[s])
            if merged["then"] not in ok:
                raise ValueError("lose_reply's then is one of %s" % ", ".join(sorted(ok)))
        if kind == "reset_mid_reply" and merged.get("bytes") is not None:
            b = merged["bytes"]
            if isinstance(b, bool) or not isinstance(b, int) or b < 0:
                raise ValueError("reset_mid_reply's bytes is a whole number from 0")
        if kind == "holder":
            if merged.get("repeat") is not None:
                r = merged["repeat"]
                if isinstance(r, bool) or not isinstance(r, int) or r < 1:
                    raise ValueError("holder's repeat is a whole number from 1, or null")
            ends = merged.get("ends_with")
            if not isinstance(ends, str) or not ends:
                raise ValueError("holder's ends_with is `close` or a line to send")
        record = {
            "id": self._next,
            "kind": kind,
            "server": server,
            "count": count,
            "used": 0,
            "match": match,
            "params": merged,
        }
        self._next += 1
        self.items.append(record)
        return dict(record, params=dict(merged))

    def clear(self, kind=None):
        keep, gone = [], 0
        for record in self.items:
            if kind is None or record["kind"] == kind:
                gone += 1
            else:
                keep.append(record)
        self.items = keep
        return gone

    def acts_on(self, record, server):
        if record["server"] is not None:
            return record["server"] == server
        return server in KINDS[record["kind"]][0]

    def active(self, kind=None, server=None):
        return [
            r
            for r in self.items
            if (kind is None or r["kind"] == kind) and (server is None or self.acts_on(r, server)) and self.live(r)
        ]

    @staticmethod
    def live(record):
        return record["count"] is None or record["used"] < record["count"]

    def find(self, kind, server, cmd=None, where=None):
        """The first live record of `kind` acting on `server`, matching `cmd`, and for which where(record) holds."""
        for record in self.items:
            if record["kind"] != kind or not self.live(record) or not self.acts_on(record, server):
                continue
            if not cmd_matches(record["match"], cmd):
                continue
            if where is not None and not where(record):
                continue
            return record
        return None

    def use(self, record):
        """Spend one use; a record whose uses are spent leaves the list. True when that was its last."""
        record["used"] += 1
        if record["count"] is not None and record["used"] >= record["count"]:
            if record in self.items:
                self.items.remove(record)
            return True
        return False

    def drop(self, record):
        if record in self.items:
            self.items.remove(record)

    def records(self):
        return [dict(r, params=dict(r["params"])) for r in self.items]
