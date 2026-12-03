"""The fake projector's Wake-on-LAN listener and magic-packet parser (docs/fake-projector-design.md §4).

WL1: one UDP socket per Wake-on-LAN port, standing for the network card: on 127.0.0.1 in tests, on the wildcard
address in a live run (a broadcast reaches only a socket bound to it). WL2: a magic packet is six FF bytes
followed by the MAC sixteen times, anywhere in the datagram; bytes after it (a SecureOn password) are ignored and
the port does not matter. What a packet does (WL3, WL4, WL5) is the model's (Projector.wol_in); the listener reads
each datagram, hands it to its owner and the owner logs the verdict (WL6) and applies the wol_ignore fault.

API:
  parse_mac(text_or_bytes) -> 6 bytes (colons, hyphens, dots or none; any letter case)
  format_mac(raw, upper=False) -> "00:00:5e:00:53:01"
  magic_packet(mac) -> the 102 bytes
  find_magic(data) -> the MACs (6 bytes each) of every magic sequence in `data`, in order
  classify(data, mac) -> "magic" (one for `mac`), "other_mac" (magic, another MAC) or "not_magic"
  WolListener(host, port, handler, *, name="wol") .start() .stop() .port .move(port)
      handler(data, (host, port), listener) is called on the listener's thread for each datagram
"""

import re
import select
import socket
import threading

from . import net

SYNC = b"\xff" * 6
MAGIC_LEN = 6 + 16 * 6
MAX_DATAGRAM = 65535
POLL_S = 0.05


def parse_mac(mac):
    """Six bytes from "00:00:5e:00:53:01", "00-00-5E-00-53-01", "0000.5e00.5301", "00005e005301" or six bytes."""
    if isinstance(mac, (bytes, bytearray)) and len(mac) == 6:
        return bytes(mac)
    if isinstance(mac, (bytes, bytearray)):
        mac = mac.decode("ascii", "replace")
    text = re.sub(r"[:\-.]", "", str(mac).strip())
    if not re.fullmatch(r"[0-9A-Fa-f]{12}", text):
        raise ValueError("not a MAC address: %r" % (mac,))
    return bytes.fromhex(text)


def format_mac(raw, upper=False):
    text = ":".join("%02x" % b for b in parse_mac(raw))
    return text.upper() if upper else text


def magic_packet(mac):
    return SYNC + parse_mac(mac) * 16


def find_magic(data):
    found = []
    data = bytes(data)
    i = data.find(SYNC)
    while i != -1 and i + MAGIC_LEN <= len(data):
        candidate = data[i + 6 : i + 12]
        if data[i + 6 : i + MAGIC_LEN] == candidate * 16:
            found.append(candidate)
        i = data.find(SYNC, i + 1)
    return found


def classify(data, mac):
    macs = find_magic(data)
    if not macs:
        return "not_magic"
    return "magic" if parse_mac(mac) in macs else "other_mac"


def listen_address(bind, live):
    """Where the Wake-on-LAN listeners bind. Live: the wildcard 0.0.0.0, the one wildcard bind of the Wake-on-LAN
    side, because a magic packet is a broadcast (WL1; C4:SendWOL sends to 255.255.255.255): Linux delivers a datagram
    sent to the limited broadcast address only to sockets bound to INADDR_ANY (or to that broadcast address), never to
    one bound to the host's own unicast address. Otherwise the run's one address (127.0.0.1)."""
    if live:
        return "0.0.0.0"
    return net.bind_address(bind, live)


class WolListener:
    """One Wake-on-LAN port."""

    def __init__(self, host, port, handler, *, name="wol"):
        self.host = host
        self.handler = handler
        self.name = name
        self.sock = self._bind(host, port)
        self.port = self.sock.getsockname()[1]
        self._stop = threading.Event()
        self._thread = None

    @staticmethod
    def _bind(host, port):
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            # An ephemeral port (0) is bound without SO_REUSEADDR: two UDP sockets that both set it may share a
            # port, and the kernel does not count them as taken when it picks an ephemeral one, so a fake and
            # another process of the same VM (a parallel test, another fake) could be given the same port and
            # each hear the other's datagrams. A port that was asked for by number keeps the option.
            if port:
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            sock.bind((host, port))
        except OSError:
            sock.close()
            raise
        return sock

    def start(self):
        self._thread = threading.Thread(target=self._run, name="fakepj-%s-%d" % (self.name, self.port), daemon=True)
        self._thread.start()
        return self

    def _run(self):
        while not self._stop.is_set():
            sock = self.sock
            try:
                readable, _, _ = select.select([sock], [], [], POLL_S)
            except (OSError, ValueError):
                if self._stop.wait(POLL_S):
                    break
                continue
            if not readable:
                continue
            try:
                data, src = sock.recvfrom(MAX_DATAGRAM)
            except (BlockingIOError, InterruptedError):
                continue
            except OSError:
                continue
            try:
                self.handler(data, src[:2], self)
            except Exception:  # one bad packet must not stop the card
                import traceback

                traceback.print_exc()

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
        try:
            self.sock.close()
        except OSError:
            pass
