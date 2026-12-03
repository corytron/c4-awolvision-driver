"""A fake AWOL Vision LTV-3500 Pro for testing the projector driver without the projector
(docs/fake-projector-design.md).

  model.py        the pure state model (§1 to §4): Projector, ManualClock, ScaledClock; no I/O, no threads
  profiles.py     loading, resolving and validating the profiles and the 4660 table of
                  tests/fixtures/fake_projector.json (§1.7, §1.8, §3.2)
  server.py       ProjectorServer, Fleet, start(): the model behind real sockets (§7)
  pjlink.py       the PJLink thread, the holder client, UDP 4352 (§2)
  k01.py          the 4660 server (§3)
  wol.py          the magic-packet listener (§4)
  net.py          port modes (§7.1)
  faults.py       fault records (§5)
  log.py          the log (§6.4)
  wire.py         test clients (§7.4)
  control.py      the HTTP control API and its client (§6)
  bridge.py       the socket bridge for the Lua end-to-end harness (§7.6)
  conformance.py  the read-only conformance script (§8), with safety.py's allow-list

Test tooling only: it ships in no package. Standard library only; python3 -I safe.
"""

__version__ = "1"
