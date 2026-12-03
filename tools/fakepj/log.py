"""The fake projector's log (docs/fake-projector-design.md §6.4): one entry per thing that happened.

Every connection, line, chunk, datagram, magic packet, executed action, port mode change, transition, fault
and control request becomes one entry, kept in memory (the last MAX_ENTRIES) and, when the run has a state
directory, appended to <state-dir>/log.jsonl. One Log serves a whole process (every projector of a Fleet), so
`seq` is monotonic per process; `t_ms` is the fake time of the projector that logged it.

Fields (§6.4), every one optional but `seq`, `t_ms`, `wall` and `kind`:
  seq      monotonic per process, from 1
  t_ms     fake milliseconds since the run started; `wall` the local time HH:MM:SS.mmm
  pj       the projector's id; `server` pjlink, k01, udp, wol, model or control
  conn     p<n> (PJLink TCP, in accept order), k<n> (4660), u<n> (datagram), w<n> (magic packet);
           `holder` true on the holder client's connections
  peer     host:port of the other end
  kind     mode, accept, greeting, rx, tx, exec, end, datagram_in, datagram_out, wol, transition, fault,
           control, mark
  bytes    the bytes, escaped (escape() below); a password digest replaced by <digest ok> or <digest wrong>
  cmd      PJLink: command and parameter (POWR 0), the class digit in `class`; 4660: the row id or null
           (the row id is also in `frame`, the field GET /count's `frame` filter reads)
  verdict  on rx: ok, unknown, undescribed, unmatched, discarded, auth_failed, auth_timeout; on wol: woke,
           ignored, other_mac, not_magic
  action   on exec: §6.5's vocabulary, with `channel` (pjlink, k01, wol, remote, control, model)
  how      on end: fin, rst, leak, abandon, peer_fin, peer_rst
  fault    "<kind>#<id>" of the fault that altered the entry; `note` free text

API:
  escape(data) -> text; unescape(text) -> bytes (the inverse)
  Log(path=None, *, maxlen=MAX_ENTRIES, echo=None)
    .add(kind, **fields) -> the entry (a dict; `bytes` may be given as bytes, `cls` stands for `class`)
    .mark(label, pj=None) -> seq
    .entries(n=None, since=None, **filters) -> matching entries, oldest first (the last n of them)
    .count(since=None, **filters) -> how many match
    .actions(pj=None, since=None) -> [{seq, t_ms, channel, conn, action}] from the exec entries
    .last_seq; .close()
  A filter is a field name and the value it must equal; None means no filter. `since` keeps entries whose seq
  is greater.
"""

import collections
import datetime
import json
import os
import threading
import time

MAX_ENTRIES = 20000
KINDS = (
    "mode", "accept", "greeting", "rx", "tx", "exec", "end", "datagram_in", "datagram_out", "wol",
    "transition", "fault", "control", "mark",
)  # fmt: skip
SERVERS = ("pjlink", "k01", "udp", "wol", "model", "control")
# The order of fields in an entry (and so in log.jsonl); others follow in the order given.
FIELD_ORDER = (
    "seq", "t_ms", "wall", "pj", "server", "conn", "holder", "peer", "kind", "bytes", "cmd", "class", "frame",
    "verdict", "action", "channel", "how", "fault", "note",
)  # fmt: skip

_PRINTABLE = frozenset(range(0x20, 0x7F)) - {0x5C}


def escape(data):
    """Bytes as text: printable ASCII as is, CR as \\r, LF as \\n, a backslash as \\\\, anything else \\xNN."""
    if data is None:
        return None
    if isinstance(data, str):
        return data
    out = []
    for b in bytes(data):
        if b in _PRINTABLE:
            out.append(chr(b))
        elif b == 0x0D:
            out.append("\\r")
        elif b == 0x0A:
            out.append("\\n")
        elif b == 0x5C:
            out.append("\\\\")
        else:
            out.append("\\x%02x" % b)
    return "".join(out)


def unescape(text):
    """The bytes escape() made `text` from; ValueError on a broken escape."""
    if text is None:
        return None
    out = bytearray()
    i = 0
    while i < len(text):
        c = text[i]
        if c != "\\":
            out += c.encode("latin-1")
            i += 1
            continue
        nxt = text[i + 1 : i + 2]
        if nxt == "r":
            out.append(0x0D)
            i += 2
        elif nxt == "n":
            out.append(0x0A)
            i += 2
        elif nxt == "\\":
            out.append(0x5C)
            i += 2
        elif nxt == "x" and len(text) >= i + 4:
            out.append(int(text[i + 2 : i + 4], 16))
            i += 4
        else:
            raise ValueError("a broken escape at %d in %r" % (i, text))
    return bytes(out)


def _wall():
    now = datetime.datetime.now()
    return now.strftime("%H:%M:%S.") + "%03d" % (now.microsecond // 1000)


def format_entry(entry):
    """One line for a console: time, projector, server, connection, kind and what matters of the rest."""
    parts = [entry.get("wall", ""), "%8.3fs" % (entry.get("t_ms", 0) / 1000.0)]
    for key in ("pj", "server", "conn"):
        if entry.get(key) is not None:
            parts.append(str(entry[key]))
    parts.append(entry.get("kind", "?"))
    for key in ("cmd", "verdict", "action", "how", "peer"):
        if entry.get(key) is not None:
            parts.append("%s=%s" % (key, entry[key]))
    if entry.get("bytes") is not None:
        parts.append("'%s'" % entry["bytes"])
    if entry.get("holder"):
        parts.append("holder")
    if entry.get("fault"):
        parts.append("fault=%s" % entry["fault"])
    if entry.get("note"):
        parts.append("(%s)" % entry["note"])
    return " ".join(parts)


class Log:
    """The log of one process; thread-safe."""

    def __init__(self, path=None, *, maxlen=MAX_ENTRIES, echo=None):
        self._lock = threading.Lock()
        self._entries = collections.deque(maxlen=maxlen)
        self._seq = 0
        self._echo = echo
        self._start = time.monotonic()
        self._file = None
        self.path = path
        if path:
            os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
            self._file = open(path, "a", encoding="utf-8")

    @property
    def last_seq(self):
        with self._lock:
            return self._seq

    def add(self, kind, **fields):
        """Append one entry and return it. `t_ms` defaults to real milliseconds since the log was made."""
        if kind not in KINDS:
            raise ValueError("no log kind %r" % kind)
        if "cls" in fields:
            fields["class"] = fields.pop("cls")
        if "bytes" in fields and not isinstance(fields["bytes"], (str, type(None))):
            fields["bytes"] = escape(fields["bytes"])
        if fields.get("t_ms") is None:
            fields["t_ms"] = int(round((time.monotonic() - self._start) * 1000))
        with self._lock:
            self._seq += 1
            entry = {"seq": self._seq, "t_ms": fields.pop("t_ms"), "wall": _wall(), "kind": kind}
            for key, value in fields.items():
                if value is not None and value is not False:
                    entry[key] = value
            entry = {k: entry[k] for k in FIELD_ORDER if k in entry} | {
                k: v for k, v in entry.items() if k not in FIELD_ORDER
            }
            self._entries.append(entry)
            if self._file is not None:
                try:
                    self._file.write(json.dumps(entry, sort_keys=False) + "\n")
                    self._file.flush()
                except (OSError, ValueError):
                    pass
        if self._echo is not None:
            try:
                self._echo(format_entry(entry))
            except Exception:  # a console that went away must not stop the fake
                pass
        return entry

    def mark(self, label, pj=None, t_ms=None):
        """A marker for `since`; its seq."""
        return self.add("mark", pj=pj, server="control", note=str(label), t_ms=t_ms)["seq"]

    @staticmethod
    def _match(entry, since, filters):
        if since is not None and entry["seq"] <= since:
            return False
        for key, value in filters.items():
            if value is None:
                continue
            if entry.get(key) != value:
                return False
        return True

    def entries(self, n=None, since=None, **filters):
        """Matching entries, oldest first; with n, the last n of them."""
        if "cls" in filters:
            filters["class"] = filters.pop("cls")
        with self._lock:
            found = [dict(e) for e in self._entries if self._match(e, since, filters)]
        if n is not None:
            found = found[-n:] if n > 0 else []
        return found

    def count(self, since=None, **filters):
        if "cls" in filters:
            filters["class"] = filters.pop("cls")
        with self._lock:
            return sum(1 for e in self._entries if self._match(e, since, filters))

    def actions(self, pj=None, since=None):
        """What the model did (§6.5), oldest first: {seq, t_ms, channel, conn, action}."""
        found = self.entries(since=since, kind="exec", pj=pj)
        return [
            {
                "seq": e["seq"],
                "t_ms": e["t_ms"],
                "channel": e.get("channel"),
                "conn": e.get("conn"),
                "action": e.get("action"),
            }
            for e in found
            if e.get("action") is not None
        ]

    def close(self):
        with self._lock:
            if self._file is not None:
                try:
                    self._file.close()
                except OSError:
                    pass
                self._file = None
