#!/usr/bin/env python3
"""The VM's side of the hardware session of 2026-12-03: one reviewed step of docs/v1-design.md §11.5 at a time.

  hwcheck.py list
  hwcheck.py show STEP
  hwcheck.py run STEP --host ADDRESS --out DIR [--mac MAC] [--room-is-free] [--off PATH] [--wol-broadcast ADDRESS]
                 [--new-host ADDRESS]
  hwcheck.py run STEP --fake --host 127.0.0.1 --out DIR [...] [--time-scale X] [--pjlink-port N] [--k01-port N]
                 [--udp-port N] [--wol-port N] [--listen-port N] [--new-host 127.0.0.1 --new-pjlink-port N
                 --new-k01-port N --new-udp-port N]

Each step is a fixed script (the run function's docstring, printed by `show`) of lines to send, waits and
observations: greeting times, replies, which ports answer every few seconds, how long until the ports answer after
a wake. Before it sends anything, `run` prints what the projector will visibly do, for how long and how the state
is restored, then writes a transcript as it goes. Part A of §11.5 is Composer's (the Windows session); its VM side
(K1, K2, K14, K16: listeners that log what the probe drivers send) is the live fake,
`tools/fakepj.py serve --live --bind 192.0.2.7 --wol-port 8096`, which logs every connection, line, end and packet.
Part B only reads the projector; part C switches it, only with --room-is-free. The steps of part C in the order of
§11.5: C0 (PTH1, the IRES read, first), C1 to C5, C5a (H30, volume, with its sound-return step) and C5b (H31, mute),
C7 to C10, C10b (PTH2's cold earliest-set boot), C11, C12, C12b (AFH1, optional), C13 (the four boots of PTH2),
C13b (PTH3, the receiver's output away and back), the optional C14 rows and C-end.

The owner's input (rule 10) comes from standard input: a key stamps a mark the step asked for (`p` the picture is
visible, `l` the laser is lit, `a` and `b` the receiver's output away and back, `k` the cable is back) with the
clock the transcript uses, and a line `key=value` answers a question (`cec=off`, `volume0=20`, `drew=n`); the
prompts say which. Under a terminal a key needs no Enter; from a pipe or a FIFO the coordinator writes the words the
owner said (open a FIFO read-write, `<> fifo`, so that it never reads an end of file between two answers). With no
input at all (standard input closed or /dev/null) a step that needs an answer to go on goes no further.

The safety rules, each with its test in tools/tests/test_hwcheck.py (CLAUDE.md, "The projector serves the house
while you test", is their specification):

1. A closed allow-list per step. PJLINK, K01 and DATAGRAMS are the only bytes this tool can send, each a named
   entry; a step names the entries it may use, and anything else is refused (Refused) before a socket for it
   opens. No option of the command line takes a line, a frame or a payload.
2. TCP 4352: connect only with the line ready, read the greeting, write the one line at once, read the reply, close
   at once; one connection at a time (Session._pj_open), at least MIN_GAP_S between two, never a second line, never
   a connection that sits idle after its greeting.
3. Parts A and B send nothing that changes the projector, checked twice and independently: every entry a read-only
   step names must be of kind "read" in its table, and its exact bytes must also be in READ_ONLY_PJLINK,
   READ_ONLY_K01 or READ_ONLY_DATAGRAMS (a separate literal list) and pass the parser of pjlink_acts().
4. Part C runs only with --room-is-free. A step reads the projector first (the input in front must be 31 to 34, or
   it refuses), records what it will have to restore before each change (RestorePlan), and restores it in a
   `finally`, also after SIGINT, SIGTERM or SIGHUP and when a reply is missing: the back key it owes, the projector
   on again (a wake, then the owner's remote), the laser on and the sound unmuted (an explicit AVMT 20, then 10,
   always), the volume back where the owner first read it (steps toward his readouts: the level cannot be read from
   the projector), the input it found, each confirmed by a read. A key or a toggle (the 4660 standby, %1POWR 0, the
   mute key) is written at most once; a toggle needs an answer from PJLink less than FRESH_S before it, and a
   second off only after the projector was seen silent and answering again (C13's four cycles). A volume step is
   a counted key (kind "step"): written once per request by the step's own script, never sent again for a lost
   acknowledgement, at most STEP_CAP in a step.
5. Wake-on-LAN only in the steps that say so (Step.wol), only for the MAC of --mac, which in a real run must also
   be the controller-free proof of identity: the VM's neighbour entry for the address after a read.
6. Never a line of decision V23's never-send list (docs/v1-design.md §2), in any step: pjlink_never_send() and
   k01_never_send() are checked when the tables load, for every step's list, and before every write. So §11.5's
   C6 (4660 key 202) and C14's H22 (the SDR picture-mode frame) are listed but not run, and H20 (connections
   closed without a line) is not part of B3 (rule 2). V23 as amended on 2026-12-03 (V52) lets through exactly the
   audio frames H30 and H31 send: %1AVMT 21 and 20, and the 4660 frames k01sP201, k01sP200 and k01sU009 (31, 30,
   SVOL, every other P, Q and U frame, and any IRES line but %2IRES ? stay refused).
7. --fake takes a loopback host only and a real run a non-loopback one only (an IPv4 literal on a private network,
   not this VM's own address, and never one of RFC 5737's documentation networks 192.0.2.0/24, 198.51.100.0/24 and
   203.0.113.0/24, where the placeholders of the docs live and which Python counts as private: --host and
   --new-host), so a test can never reach the house and a real run can never silently hit a fake or a placeholder.
   Ports and --time-scale can be changed only with --fake.
8. Transcripts go only under the directory --out names (inside this repository: only under local/ or build/,
   both ignored by git), mode 0600, two copies: the raw one and one with the address and every MAC replaced by the
   placeholders 10.0.2.160 (a second address, C12b's, 10.0.2.161) and 00:00:5e:00:53:0n (the MAC's letter case kept),
   for a public issue. What this tool prints is the redacted text.
9. %2IRES ? is read only after PTH1 (step C0) found it harmless on this projector (docs/v1-design.md V44). C0
   first replaces any verdict on file with "not harmless, not finished", then asks the owner whether he is at the
   screen with the picture on HDMI 2 (no IRES read before a yes), announces its first read to him, asks whether it
   drew anything (a banner, a flash), stops if so, and records its verdicts in `ires-verdict.json` under --out (mode
   0600, for this host, at most IRES_VERDICT_MAX_AGE_S old, fake or real as the target is): "harmless" after the
   first read, but only as a provisional one (`complete` false) that no other step may use; the final one after the
   two later reads. Harmless means every read answered within REPLY_S and the owner said nothing was drawn. Any
   other step refuses an IRES read before a socket opens unless that verdict is on file, harmless and complete; a
   missing, stale, unreadable, unanswered, interrupted or unfinished verdict is "not harmless". Use one --out for
   the session.
10. The owner's marks and answers (the console, Console and Session.owner_mark / Session.ask) come from standard
   input only; a mark is stamped by a thread at the moment the key arrives, with Session.now(), the clock every
   transcript record carries. An answer is fresh: one that was typed before its question was printed is dropped
   (and recorded as `answer_discarded`), because nobody can answer a question not yet asked and a stale line must
   not stand for a look at the screen. An answer that gates a change (PTH1's, CEC, the volume read first) never
   defaults: no answer means the step goes no further, and nothing was changed. What the owner says in his own
   words is kept as typed in the raw transcript only; the redacted copy and the screen carry its length and a short
   hash.

Exit status: 0 the step ran and the state was restored; 1 refused (nothing was sent) or the step stopped before it
had changed the projector; 2 usage; 3 interrupted and restored; 4 the restore is incomplete (the owner is told what
to do); 5 the step stopped (refused, stopped or a fault of the tool) after it had changed something and the restore
completed (the `end` record says `changed`).
Standard library only; safe under python3 -I. Durations are written in seconds of the projector's time: a fake run
divides them by --time-scale.
"""

import argparse
import collections
import contextlib
import dataclasses
import datetime
import errno
import hashlib
import ipaddress
import json
import os
import random
import re
import select
import signal
import socket
import struct
import sys
import termios
import threading
import time
import traceback
import tty
import types

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)

# --- the projector's ports and the timings (seconds; docs/v1-design.md §5, §6.4) --------------------------------

PJLINK_PORT = 4352
K01_PORT = 4660
UDP_PORT = 4352
WOL_PORTS = (9, 7)  # §5.5 WOL_PORTS
WOL_BROADCAST = "255.255.255.255"
LISTEN_PORT = 4352  # 08 R2.4: the search reply goes to port 4352 of the sender

CONNECT_S = 3.0  # CONNECT_MS
PROBE_CONNECT_S = 1.5  # PROBE_CONNECT_MS
GREETING_S = 3.0  # GREETING_MS: the stock device disarmed
GREETING_HELD_S = 35.0  # B1, B2, C-end: the stock device holds the one thread up to 30 s (00)
REPLY_S = 5.0  # REPLY_MS and KEY_REPLY_MS
K01_REPLY_S = 3.0  # K01_REPLY_MS
K01_NOTHING_S = 2.0  # how long a frame that should match nothing is watched
REPLY_TAIL_S = 0.05  # after a reply's CR: RCNC's second CR, or the projector's FIN
MIN_GAP_S = 0.25  # between two TCP 4352 exchanges
NET_FLOOR_S = 0.25  # a fake run never waits less than this, in real seconds, for a greeting or a reply
TAIL_FLOOR_S = 0.02  # ... nor for a reply's tail (RCNC's second CR, the FIN) in a fake run
ANSWER_FLOOR_S = 5.0  # ... nor for the owner's answer (a simulated one comes at once; the wait is only a limit)
FRESH_S = 3.0  # FRESH_READ_MS: an answer this recent before a toggle
INPUT_SETTLE_S = 2.0  # INPUT_SETTLE_MS
INPUT_TRIES = 3  # INPUT_TRIES
INPUT_WINDOW_S = 30.0  # INPUT_WINDOW_MS
BOOT_SETTLE_S = 1.0  # BOOT_SETTLE_MS (measured 2026-12-03: a set sent at the first answer lands)
WOL_BURST = 3  # WOL_BURST
WOL_BURST_GAP_S = 0.5  # WOL_BURST_GAP_MS
WOL_REPEAT_S = 2.0  # WOL_REPEAT_MS
WAKE_WINDOW_S = 120.0  # WAKE_WINDOW_MS (measured 2026-12-03: PJLink at 41 to 43 s)
POLL_TRANSITION_S = 2.0  # POLL_TRANSITION_MS
CONFIRM_SILENCE_S = 5.0  # CONFIRM_SILENCE_MS
OFF_MIN_HOLD_S = 5.0  # OFF_MIN_HOLD_MS
OFF_WINDOW_S = 60.0  # OFF_WINDOW_MS
MATRIX_S = 180.0  # H7: three minutes
MATRIX_EVERY_S = 5.0  # H7: every 5 s
PRESS_WAIT_S = 120.0  # how long a step waits for the owner's remote to switch the projector off
OWNER_WAIT_S = 180.0  # how long the restore waits for the owner's remote to switch it on
ALL_ANSWER_S = 90.0  # after a wake: how long to keep timing the ports that have not answered yet
LEAD_S = 3.0  # between the announcement and the first packet
PING_S = 1.0
ABSOLUTE_CAP = 16  # writes of one absolute line in one cycle of one step: a runaway loop stops here
ABSOLUTE_TOTAL_CAP = 80  # writes of absolute lines in one step, all cycles together
STEP_CAP = 100  # writes of one counted step (a volume step) in one step: the owner's readouts are what bind first
MAX_SCALE = 1000.0

# The constants of config.lua the session mirrors (docs/v1-design.md §6.4, power-timing-design.md §10.10; a spec
# compares them with config.lua; the analysis that sets the constants stays offline, so the four the tool does not
# itself read are the ones power-timing §7.4's rules compare the figures with), and the hardware session's own
# (names at P14's choice).
INPUT_AFTER_READY_S = 0.0  # INPUT_AFTER_READY_MS (measured 2026-12-03)
INPUT_RETRY_GAP_S = 5.0  # INPUT_RETRY_GAP_MS
INPUT_TRIES_ON = 12  # INPUT_TRIES_ON
INPUT_WINDOW_ON_S = 60.0  # INPUT_WINDOW_ON_MS, from the first set
INPUT_HOLD_S = 3.0  # INPUT_HOLD_MS
TVAPP_CONFIRMS = 2  # TVAPP_CONFIRMS: E is the second consecutive INPT ? answer 31 to 34
VOL_REPEAT_S = 0.25  # VOL_REPEAT_MS: the pace of a run of volume steps, counted from each acknowledgement
TIMELINE_S = 60.0  # PTH2's timeline after the first contact of a boot
TIMELINE_INPT_EVERY_S = 2.0
TIMELINE_AVMT_EVERY_S = 10.0
TIMELINE_IRES_EVERY_S = 5.0  # only when PTH1 found the read harmless
EAGER_SET_EVERY_S = 5.0  # an earliest-set cycle repeats a set no sooner than this after the last one
EAGER_SETS_MAX = 10  # at most this many sets in one boot (under ABSOLUTE_CAP)
HOLD_S = 15.0  # the revert watch after a landing
STANDBY_GAP_S = (31.0, 300.0)  # S1 and S2; S3 is a random gap between the two (V41)
OBSERVATION_GAP_S = (5.0, 40.0)  # the random gaps of the observation cycle and before every off
# C13's four boots: (label, kind, seconds in standby before the wake: a number, "random" or None for a random gap)
CYCLES = (
    ("1", "observation", None),
    ("2a", "earliest-set", STANDBY_GAP_S[0]),
    ("2b", "earliest-set", STANDBY_GAP_S[1]),
    ("2c", "earliest-set", "random"),
)
OWNER_ANSWER_S = 120.0  # how long a question waits for the owner (a step that cannot go on without it gives up)
IRES_VERDICT_FILE = "ires-verdict.json"
IRES_VERDICT_MAX_AGE_S = 12 * 3600.0
PTH1_LOOK_S = 5.0  # after the announcement, before the first IRES read
PTH1_LATER_READS = 2  # then twice more
PTH1_GAP_S = 30.0  # ... 30 s apart
PTH3_AWAY_S = 60.0  # the receiver's output away: reads every PTH3_AWAY_EVERY_S
PTH3_AWAY_EVERY_S = 10.0
PTH3_BACK_S = 20.0  # at least this long after it returns, reads every PTH3_RECOVERY_EVERY_S
PTH3_RECOVERY_EVERY_S = 2.0
PTH3_RECOVERY_MAX_S = 30.0  # until INPT ? shows the input; after this the one re-select
PTH3_AFTER_RESELECT_S = 20.0
PTH3_MARK_WAIT_S = (
    90.0  # how long after a prompt the owner's key is waited for before the prompt's own time is the origin
)
PTH3_POLL_S = 0.5  # how often C13b looks for the owner's key between two reads
VOL_BURST = 5  # H30: five steps and five opposite
VOL_FIX_MAX = 10  # H30's correction: at most this many steps a round
VOL_FIX_ROUNDS = 6
VOL_LEVEL_MAX = 100  # ro.config.media_vol_steps (08 R1.5)
AFH1_PART1_MAX_S = 240.0  # C12b: how long the new address is waited for after the owner's change
AFH1_AFTER_UP_S = 20.0  # ... and how long the capture runs after it first answers
AFH1_SEARCH_AT_S = (30.0, 100.0)  # FOLLOW_WAKE_SEARCH_MS: broadcast searches this long after the wake burst
AFH1_SEARCH_LISTEN_S = 5.0  # SEARCH_WINDOW_MS
AFH1_BACK_MAX_S = 180.0  # after DHCP is set back

FINDING_LINE_MAX = 700  # a finding longer than this is cut on the screen (the transcripts keep it whole)

PLACEHOLDER_HOST = "10.0.2.160"
PLACEHOLDER_HOST_2 = "10.0.2.161"  # a second address (C12b's new address)
PLACEHOLDER_MAC = "00:00:5e:00:53:%02x"  # the n-th distinct MAC of a run ends in n; --mac is the first
PLACEHOLDER_VM = "192.0.2.7"

INPUT_CODES = ("31", "32", "33", "34")
K01_INPUT = {"31": "input_hdmi1", "32": "input_hdmi2", "33": "input_hdmi3", "34": "input_av"}  # §5.3, H23 default

# --- what this tool can send: closed tables of named entries ----------------------------------------------------

KINDS = ("read", "absolute", "key", "toggle", "step")
# read: never changes anything. absolute: sets a value, may be repeated after a read-back disagrees. key: written
# once per step. toggle: written once per step, only after an answer less than FRESH_S old; with power=True it is an
# off, which also needs the silence-then-answer evidence before the next one. step: a counted key (a volume step),
# written once per request by the step's own script, never repeated after a lost reply, at most STEP_CAP a step.


def _pj(line, kind, note, power=False):
    return types.SimpleNamespace(line=line, kind=kind, note=note, power=power)


# Every TCP 4352 line, by name. A connection carries exactly one of these.
PJLINK = types.MappingProxyType(
    {
        "powr_q": _pj(b"%1POWR ?\r", "read", "always %1POWR=1 while PJLink runs: liveness only (08 R2.2)"),
        "inpt_q": _pj(b"%1INPT ?\r", "read", "the input in front: 31-34, 0, or ERR3 for an Android screen"),
        "avmt_q": _pj(b"%1AVMT ?\r", "read", "the stored AV-mute code, not the laser (08 R2.3)"),
        "ires_q": _pj(b"%2IRES ?\r", "read", "the input resolution (FW 08 R2.2; PTH1, gated by its verdict, rule 9)"),
        "inpt_31": _pj(b"%1INPT 31\r", "absolute", "input 31 (HDMI 1)"),
        "inpt_32": _pj(b"%1INPT 32\r", "absolute", "input 32 (HDMI 2)"),
        "inpt_33": _pj(b"%1INPT 33\r", "absolute", "input 33 (HDMI 3)"),
        "inpt_34": _pj(b"%1INPT 34\r", "absolute", "input 34 (AV)"),
        "inpt2_31": _pj(b"%2INPT 31\r", "absolute", "input 31, class 2 (G3)"),
        "inpt2_32": _pj(b"%2INPT 32\r", "absolute", "input 32, class 2 (G3)"),
        "inpt2_33": _pj(b"%2INPT 33\r", "absolute", "input 33, class 2 (G3)"),
        "inpt2_34": _pj(b"%2INPT 34\r", "absolute", "input 34, class 2 (G3)"),
        "avmt_off": _pj(b"%1AVMT 11\r", "absolute", "laser off (blank)"),
        "avmt_on": _pj(b"%1AVMT 10\r", "absolute", "laser on"),
        "avmt_mute": _pj(
            b"%1AVMT 21\r", "absolute", "audio mute (FW 08 R2.2: Android's mute action; shares the stored value)"
        ),
        "avmt_unmute": _pj(b"%1AVMT 20\r", "absolute", "audio unmute"),
        "rcnc_settings": _pj(b"%2RCNC 7\r", "key", "the settings key"),
        "rcnc_back": _pj(b"%1RCNC 5\r", "key", "the back key, class digit 1 (G1)"),
        "rcnc_err2": _pj(b"%2RCNC 9\r", "key", "a key code the firmware refuses with ERR2 (G1)"),
        "rcnc_home": _pj(b"%2RCNC 8\r", "key", "the home key"),
        "powr_off_full": _pj(
            b"%1POWR 0\r", "toggle", "full shutdown: reply first, then Android shuts down (V9)", power=True
        ),
    }
)


def _k01(writes, kind, expect, note, gap_s=0.0, power=False):
    return types.SimpleNamespace(writes=tuple(writes), kind=kind, expect=expect, note=note, gap_s=gap_s, power=power)


# Every TCP 4660 write sequence, by name: the writes go out one per send() with TCP_NODELAY, gap_s apart.
K01 = types.MappingProxyType(
    {
        "power_off": _k01(
            [b"k01s`000\r"], "toggle", "ack", "Power_Off: ACK, then Android's power key (standby)", power=True
        ),
        "vol_up": _k01(
            [b"k01sP201\r"],
            "step",
            "ack",
            "volume up one step (FW 08 R1.2: Android key 24, k01y; not yet sent on the unit)",
        ),
        "vol_down": _k01([b"k01sP200\r"], "step", "ack", "volume down one step (FW 08 R1.2: Android key 25, k01y)"),
        "mute_key": _k01([b"k01sU009\r"], "toggle", "ack", "Android's mute key: a toggle (FW 08 R1.2)"),
        "input_hdmi1": _k01([b"k01sB014\r"], "absolute", "ack", "input HDMI 1"),
        "input_hdmi2": _k01([b"k01sB024\r"], "absolute", "ack", "input HDMI 2"),
        "input_hdmi3": _k01([b"k01sB034\r"], "absolute", "ack", "input HDMI 3"),
        "input_av": _k01([b"k01sB001\r"], "absolute", "ack", "input AV"),
        "key_settings": _k01([b"k01sU008\r"], "key", "ack", "the settings key"),
        "key_back": _k01([b"k01sU007\r"], "key", "ack", "the back key"),
        "settings_back_one_write": _k01(
            [b"k01sU008\rk01sU007\r"], "key", "nothing", "two key frames in one write: matches nothing (G6)"
        ),
        "settings_split": _k01(
            [b"k01sU", b"008\r"], "key", "nothing", "one key frame split over two writes: nothing (G6)", gap_s=0.2
        ),
        "unmatched": _k01([b"ZZZZZZZZ\r"], "read", "nothing", "starts no frame: no reply, the connection stays (C13)"),
    }
)

# Every UDP datagram that is not a magic packet.
DATAGRAMS = types.MappingProxyType(
    {"srch": _pj(b"%2SRCH\r", "read", "the PJLink search: answered %2ACKN=<MAC> to port 4352 (08 R2.4)")}
)

# The read-only sets, written out separately from the tables (rule 3's second check).
READ_ONLY_PJLINK = frozenset({b"%1POWR ?\r", b"%1INPT ?\r", b"%1AVMT ?\r", b"%2IRES ?\r"})
READ_ONLY_K01 = frozenset({b"ZZZZZZZZ\r"})
READ_ONLY_DATAGRAMS = frozenset({b"%2SRCH\r"})

# --- decision V23: the never-send list (docs/v1-design.md §2) ---------------------------------------------------

# 4660 frame prefixes V23 names: key 202 (A), the volume and mute stubs (P, Q), the rows without a handler (M, H, C
# to G), the Android input (B00A) and inputs the model lacks (every B but 014, 024, 034, 001), the input and mute
# keys (U005, U009), the digit keys (T), the information screen ([), the laser "power light" (_), the SDR, HDR and
# sound modes (backslash, ], ^). The lock, restore-defaults, language, clock and setup-wizard rows are not named
# here: their frames are not published (08 R1.2), and no frame outside the K01 table can be sent at all.
K01_NEVER_PREFIXES = (
    b"k01sA",
    b"k01sP",
    b"k01sQ",
    b"k01sM",
    b"k01sH",
    b"k01sC",
    b"k01sD",
    b"k01sE",
    b"k01sF",
    b"k01sG",
    b"k01sT",
    b"k01s[",
    b"k01s_",
    b"k01s\\",
    b"k01s]",
    b"k01s^",
)
K01_INPUT_FRAMES = frozenset({b"k01sB014\r", b"k01sB024\r", b"k01sB034\r", b"k01sB001\r"})
K01_KEYS = frozenset(b"k01sU00%d\r" % n for n in (0, 1, 2, 3, 4, 6, 7, 8, 9))  # 9: the mute key (V52); never 5
K01_AUDIO_FRAMES = frozenset({b"k01sP201\r", b"k01sP200\r"})  # V52: the two volume steps; every other P stays refused
K01_KNOWN = K01_INPUT_FRAMES | K01_KEYS | K01_AUDIO_FRAMES | {b"k01s`000\r"}
PJLINK_POWR_ALLOWED = frozenset({b"%1POWR ?\r", b"%1POWR 0\r"})
PJLINK_ACTING = frozenset({b"POWR", b"INPT", b"AVMT", b"SVOL", b"MVOL", b"RCNC", b"FREZ", b"ERST", b"FILT", b"LAMP"})


def pjlink_never_send(line):
    """The reason V23 forbids this TCP 4352 line, or None. A line is one CR-terminated line that starts with its
    only %; POWR only as %1POWR ? or %1POWR 0 (the firmware reads a POWR line's last character: %1POWR 10 is an
    off); no SVOL (SVOL ? turns the volume down); an INPT pair only 31 to 34."""
    if not isinstance(line, bytes) or not line.endswith(b"\r") or line.count(b"\r") != 1 or b"\n" in line:
        return "not one line ending in CR"
    if not line.startswith(b"%") or line.count(b"%") != 1:
        return "a PJLink line starts with its only %: with a password set, a line without % kills the server (08 R2.1)"
    body = line[:-1]
    if len(body) < 8:
        return "shorter than %cCMD p"
    cmd = body[2:6].upper()
    param = body[7:]
    if cmd == b"POWR" and line not in PJLINK_POWR_ALLOWED:
        return "V23: a POWR line other than %1POWR ? and %1POWR 0"
    if cmd in (b"SVOL", b"MVOL"):
        return "V23: SVOL never replies, and anything but 1 turns the volume down"
    if cmd == b"INPT" and param != b"?" and param not in [c.encode() for c in INPUT_CODES]:
        return "V23: an INPT pair outside 31 to 34 (the firmware answers OK and switches to HDMI 1)"
    if cmd == b"INPT" and len(body) != 9 and param != b"?":
        return "V23: an INPT line is exactly 9 characters"
    if cmd == b"AVMT" and param not in (b"?", b"10", b"11", b"20", b"21"):
        return "an AVMT code other than 10, 11, 20 and 21 (30 and 31 mute and blank at once: V23, V52)"
    if cmd == b"IRES" and line != b"%2IRES ?\r":
        return "an IRES line other than %2IRES ? (the read; this tool sends no parameter)"
    if cmd == b"RCNC" and param not in [b"%d" % n for n in range(10)]:
        return "an RCNC code other than one digit"
    if body[2:6] != cmd and cmd in PJLINK_ACTING:
        return "a state-changing command in lower case"
    return None


def k01_never_send(writes):
    """The reason V23 forbids this sequence of TCP 4660 writes, or None. Each write, and all of them joined (TCP may
    deliver them as one chunk), is checked: never a V23 prefix, and a frame-shaped write is one of the known
    frames."""
    if not writes or not all(isinstance(w, bytes) and w for w in writes):
        return "an empty write"
    for chunk in list(writes) + ([b"".join(writes)] if len(writes) > 1 else []):
        if len(chunk) > 100:
            return "longer than one 100-byte read"
        for prefix in K01_NEVER_PREFIXES:
            if chunk.startswith(prefix) and chunk[:9] not in K01_AUDIO_FRAMES:
                return "V23: a 4660 frame of the never-send list (%s...)" % prefix.decode("latin-1")
        if chunk.startswith(b"k01sB") and chunk[:9] not in K01_INPUT_FRAMES and len(chunk) >= 9:
            return "V23: a 4660 input other than HDMI 1 to 3 and AV"
        if chunk.startswith(b"k01sU") and len(chunk) >= 9 and chunk[:9] not in K01_KEYS:
            return "V23: a 4660 key other than the eight navigation keys"
        if chunk.startswith(b"k01s"):
            frames = [chunk[i : i + 9] for i in range(0, len(chunk), 9)]
            whole = all(f in K01_KNOWN for f in frames) and len(chunk) % 9 == 0
            if not whole and chunk != b"k01sU":
                return "a 4660 frame outside the known rows"
        if chunk.upper().startswith(b"K01S") and not chunk.startswith(b"k01s"):
            return "a 4660 frame in another letter case"
    return None


def datagram_never_send(payload):
    if payload not in READ_ONLY_DATAGRAMS:
        return "a UDP payload other than the PJLink search"
    return None


def pjlink_acts(line):
    """True when this line could change the projector (the parser of rule 3, independent of the tables): a command
    with a set form whose parameter is not ?, or any line this parser cannot read."""
    if not line.startswith(b"%") or not line.endswith(b"\r") or len(line) < 9:
        return True
    cmd = line[2:6].upper()
    param = line[7:-1]
    return cmd in PJLINK_ACTING and param != b"?"


def k01_acts(writes):
    """True when a 4660 write could change the projector: anything that starts like a frame."""
    return any(w.upper().startswith(b"K01") or w.upper().startswith(b"K0") for w in writes) or any(
        b"k01s" in w for w in writes
    )


def verify_tables(pjlink=PJLINK, k01=K01, datagrams=DATAGRAMS):
    """Every entry of the tables passes V23 and has a known kind; read entries are in the read-only sets. Raises
    Refused. Run at import."""
    for name, entry in pjlink.items():
        reason = pjlink_never_send(entry.line)
        if reason:
            raise Refused("PJLINK[%s]: %s" % (name, reason))
        if entry.kind not in KINDS:
            raise Refused("PJLINK[%s]: kind %r" % (name, entry.kind))
        if entry.kind == "read" and (entry.line not in READ_ONLY_PJLINK or pjlink_acts(entry.line)):
            raise Refused("PJLINK[%s]: a read that is not in the read-only set" % name)
    for name, entry in k01.items():
        reason = k01_never_send(entry.writes)
        if reason:
            raise Refused("K01[%s]: %s" % (name, reason))
        if entry.kind not in KINDS or entry.expect not in ("ack", "nothing"):
            raise Refused("K01[%s]: kind %r, expect %r" % (name, entry.kind, entry.expect))
        if entry.kind == "read" and (not set(entry.writes) <= READ_ONLY_K01 or k01_acts(entry.writes)):
            raise Refused("K01[%s]: a read that is not in the read-only set" % name)
    for name, entry in datagrams.items():
        reason = datagram_never_send(entry.line)
        if reason:
            raise Refused("DATAGRAMS[%s]: %s" % (name, reason))
    return True


class Refused(Exception):
    """Something this tool will not send or do; raised before a socket for it opens."""


class StepStopped(Exception):
    """The step cannot go on (the projector does not answer as needed); the restore still runs."""


class Interrupted(Exception):
    """SIGINT, SIGTERM or SIGHUP (or a test's interrupt event) during the step: the restore runs."""


# --- the steps of §11.5 -----------------------------------------------------------------------------------------


@dataclasses.dataclass(frozen=True)
class Step:
    id: str
    part: str  # "A", "B" or "C"
    title: str
    checks: str
    visible: str
    duration: str
    restore: str
    lines: tuple = ()  # PJLINK names
    frames: tuple = ()  # K01 names
    datagrams: tuple = ()  # DATAGRAMS names
    wol: bool = False
    k01_probe: bool = False
    listen: bool = False
    changes: bool = False  # sends lines that change the projector
    room: bool = False  # needs the room free (changes, or the owner changes the room)
    off: tuple = ()  # the closed choices of --off
    before: str = ""  # what must be done before the step (the owner, WS)
    after: str = ""  # what the owner does after it
    run: object = None  # the script; None: listed, not run
    why_not: str = ""  # why the tool does not run it
    console: bool = False  # reads the owner's marks and answers from standard input (rule 10)
    owner_input: str = ""  # what the owner types, for the announcement
    ires_probe: bool = False  # PTH1: the one step that reads IRES without a verdict on file (rule 9)
    new_host: bool = False  # C12b: --new-host is required, and only here

    @property
    def runnable(self):
        return self.run is not None


INPUT_SETS = tuple("inpt_%s" % c for c in INPUT_CODES)
INPUT_SETS_2 = tuple("inpt2_%s" % c for c in INPUT_CODES)
K01_INPUTS = tuple(K01_INPUT[c] for c in INPUT_CODES)

# --- the network: every socket of this tool is made here ---------------------------------------------------------


class Net:
    """Opens sockets. Tests replace it to count connections or to fail when touched."""

    def tcp(self, host, port, timeout, nodelay=False):
        """A connected TCP socket, or (None, outcome): refused, silent (timed out), unreachable, error: ..."""
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        if nodelay:
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        if ipaddress.ip_address(host).is_loopback:
            sock.bind(("127.0.0.1", 0))
        sock.settimeout(max(timeout, 0.001))
        try:
            sock.connect((host, port))
        except ConnectionRefusedError:
            sock.close()
            return None, "refused"
        except TimeoutError:
            sock.close()
            return None, "silent"
        except OSError as error:
            sock.close()
            if error.errno in (errno.EHOSTUNREACH, errno.ENETUNREACH, errno.EHOSTDOWN):
                return None, "unreachable"
            return None, "error: %s" % (error.strerror or error)
        except BaseException:
            sock.close()
            raise
        sock.settimeout(None)
        return sock, "ok"

    def udp(self, bind=("", 0), broadcast=False):
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            if broadcast:
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
            sock.bind(bind)
        except BaseException:  # a port already in use must not leak the socket that asked for it
            sock.close()
            raise
        return sock

    def icmp(self):
        """An unprivileged ICMP echo socket (Linux, net.ipv4.ping_group_range), or None."""
        try:
            return socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_ICMP)
        except OSError:
            return None

    def neighbour_mac(self, host, path="/proc/net/arp"):
        """The VM's neighbour (ARP) entry for host, lower case, or None. Reads a local file: sends nothing."""
        try:
            with open(path, encoding="ascii", errors="replace") as handle:
                return parse_arp(handle.read(), host)
        except OSError:
            return None


def parse_arp(text, host):
    for row in text.splitlines()[1:]:
        fields = row.split()
        if len(fields) >= 4 and fields[0] == host and fields[3] != "00:00:00:00:00:00":
            return fields[3].lower()
    return None


def _checksum(data):
    if len(data) % 2:
        data += b"\0"
    total = sum(struct.unpack("!%dH" % (len(data) // 2), data))
    total = (total >> 16) + (total & 0xFFFF)
    total += total >> 16
    return ~total & 0xFFFF


def icmp_echo(net, host, timeout, seq=1):
    """One ICMP echo: the round trip in ms, "no reply" or "unavailable"."""
    sock = net.icmp()
    if sock is None:
        return "unavailable"
    try:
        body = b"hwcheck-echo-%04d" % (seq % 10000)
        header = struct.pack("!BBHHH", 8, 0, 0, 0, seq & 0xFFFF)
        packet = struct.pack("!BBHHH", 8, 0, _checksum(header + body), 0, seq & 0xFFFF) + body
        t0 = time.monotonic()
        sock.sendto(packet, (host, 0))
        deadline = t0 + timeout
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                return "no reply"
            readable, _, _ = select.select([sock], [], [], left)
            if not readable:
                return "no reply"
            data, _ = sock.recvfrom(2048)
            if len(data) >= 8 and data[0] == 0 and struct.unpack("!H", data[6:8])[0] == seq & 0xFFFF:
                return round((time.monotonic() - t0) * 1000, 1)
    except OSError as error:
        return "error: %s" % (error.strerror or error)
    finally:
        sock.close()


# --- targets -----------------------------------------------------------------------------------------------------


@dataclasses.dataclass
class Endpoint:
    """Where the projector answers at one address: C12b has two (the address it had and the one the owner gave it)."""

    host: str
    pjlink_port: int = PJLINK_PORT
    k01_port: int = K01_PORT
    udp_port: int = UDP_PORT


@dataclasses.dataclass
class Target:
    host: str
    fake: bool
    mac: str = None  # colon form, as given
    scale: float = 1.0
    pjlink_port: int = PJLINK_PORT
    k01_port: int = K01_PORT
    udp_port: int = UDP_PORT
    wol_ports: tuple = WOL_PORTS
    wol_dest: str = WOL_BROADCAST
    listen_host: str = "0.0.0.0"
    listen_port: int = LISTEN_PORT
    search_broadcast: str = WOL_BROADCAST
    alt: Endpoint = None  # C12b: where the projector answers once its address has changed (--new-host)

    def mac_bytes(self):
        return bytes.fromhex(self.mac.replace(":", ""))

    def primary(self):
        return Endpoint(self.host, self.pjlink_port, self.k01_port, self.udp_port)


MAC_RE = re.compile(r"^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$")


def check_mac(mac):
    """A unicast MAC in colon form; Refused otherwise."""
    if mac is None:
        return None
    text = mac.strip().replace("-", ":")
    if not MAC_RE.match(text):
        raise Refused("--mac must be six hex octets joined by colons")
    raw = bytes.fromhex(text.replace(":", ""))
    if raw[0] & 1 or raw == b"\0" * 6 or raw == b"\xff" * 6:
        raise Refused("--mac must be a unicast device address")
    return text


def is_own_address(host, net=None):
    """True when the address belongs to this VM (binding to it succeeds): sends nothing."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.bind((host, 0))
        return True
    except OSError:
        return False
    finally:
        sock.close()


# RFC 5737's documentation networks: the placeholders (192.0.2.7 the VM) live there, and Python counts them private.
DOCUMENTATION_NETWORKS = tuple(ipaddress.ip_network(n) for n in ("192.0.2.0/24", "198.51.100.0/24", "203.0.113.0/24"))


def check_host(host, fake):
    """Rule 7: --fake only with a loopback IPv4 literal; a real run only with a private, non-loopback IPv4 literal
    that is not this VM's own. Returns the address text; Refused otherwise. Sends nothing."""
    try:
        address = ipaddress.IPv4Address(host)
    except (ipaddress.AddressValueError, ValueError):
        raise Refused("--host must be an IPv4 literal (no names: nothing is looked up)") from None
    if fake:
        if not address.is_loopback:
            raise Refused("--fake takes a loopback address only: a fake never runs at a LAN address here")
        return str(address)
    if address.is_loopback:
        raise Refused("a loopback address is a fake: say --fake")
    if any(address in network for network in DOCUMENTATION_NETWORKS):
        raise Refused("--host is a documentation address (a placeholder of the docs), not the projector's")
    if (
        address.is_unspecified
        or address.is_multicast
        or address.is_reserved
        or address.is_link_local
        or str(address).endswith(".255")
        or not address.is_private
    ):
        raise Refused("--host must be the projector's address on the local network")
    if is_own_address(str(address)):
        raise Refused("--host is this VM's own address (a live fake?): a real run talks to the projector only")
    return str(address)


def check_broadcast(address):
    try:
        value = ipaddress.IPv4Address(address)
    except (ipaddress.AddressValueError, ValueError):
        raise Refused("--wol-broadcast must be an IPv4 literal") from None
    if str(value) != WOL_BROADCAST and not (str(value).endswith(".255") and value.is_private):
        raise Refused("--wol-broadcast must be 255.255.255.255 or a private network's x.x.x.255")
    return str(value)


def make_target(
    host,
    *,
    fake=False,
    mac=None,
    scale=None,
    ports=None,
    wol_broadcast=None,
    new_host=None,
    new_ports=None,
):
    """The Target of a run, after rule 7's checks. ports (fake only): pjlink, k01, udp, wol (one or a list),
    listen. new_host (C12b): the address the projector will have once the owner has changed it, held to the same
    checks as host and never the same; new_ports (fake only, with new_host): pjlink, k01, udp, the ports a moved
    fake answers on, which must differ from the first ones (a fake's address is its ports)."""
    host = check_host(host, fake)
    mac = check_mac(mac)
    if not fake:
        if scale not in (None, 1, 1.0):
            raise Refused("--time-scale is for --fake runs only")
        if ports:
            raise Refused("ports can be changed for --fake runs only")
        if new_ports:
            raise Refused("the new ports can be changed for --fake runs only")
        target = Target(host=host, fake=False, mac=mac)
        if wol_broadcast:
            target.wol_dest = target.search_broadcast = check_broadcast(wol_broadcast)
        if new_host is not None:
            alt_host = check_host(new_host, False)
            if alt_host == host:
                raise Refused("--new-host is the address the projector will have afterwards: not --host itself")
            target.alt = Endpoint(alt_host)
        return target
    if wol_broadcast:
        raise Refused("--wol-broadcast is for real runs only (a fake gets its packets on loopback)")
    scale = 1.0 if scale is None else float(scale)
    if not 0 < scale <= MAX_SCALE:
        raise Refused("--time-scale must be above 0 and at most %d" % MAX_SCALE)
    ports = dict(ports or {})
    wol = ports.get("wol", 8096)
    wol = tuple(wol) if isinstance(wol, (list, tuple)) else (wol,)
    target = Target(
        host=host,
        fake=True,
        mac=mac,
        scale=scale,
        pjlink_port=int(ports.get("pjlink", PJLINK_PORT)),
        k01_port=int(ports.get("k01", K01_PORT)),
        udp_port=int(ports.get("udp", UDP_PORT)),
        wol_ports=tuple(int(p) for p in wol),
        wol_dest=host,
        listen_host=host,
        listen_port=int(ports.get("listen", 0)),
        search_broadcast=host,
    )
    for value in (target.pjlink_port, target.k01_port, target.udp_port, target.listen_port, *target.wol_ports):
        if not 0 <= value <= 65535:
            raise Refused("a port is a number from 0 to 65535")
    if new_host is not None or new_ports:
        if new_host is None:
            raise Refused("the new ports belong to --new-host")
        alt_host = check_host(new_host, True)
        new_ports = dict(new_ports or {})
        alt = Endpoint(
            alt_host,
            int(new_ports.get("pjlink", target.pjlink_port)),
            int(new_ports.get("k01", target.k01_port)),
            int(new_ports.get("udp", target.udp_port)),
        )
        if not all(0 <= v <= 65535 for v in (alt.pjlink_port, alt.k01_port, alt.udp_port)):
            raise Refused("a port is a number from 0 to 65535")
        if (alt.host, alt.pjlink_port, alt.k01_port, alt.udp_port) == (
            target.host,
            target.pjlink_port,
            target.k01_port,
            target.udp_port,
        ):
            raise Refused("--new-host and its ports must differ from the first address (a fake's address is its ports)")
        target.alt = alt
    return target


# --- redaction and the transcript --------------------------------------------------------------------------------

IPV4_RE = re.compile(r"(?<![0-9.])(?:[0-9]{1,3}\.){3}[0-9]{1,3}(?![0-9.])")
MAC_TEXT_RE = re.compile(r"(?i)(?<![0-9a-f:-])[0-9a-f]{2}([:-])[0-9a-f]{2}(?:\1[0-9a-f]{2}){4}(?![0-9a-f:-])")
NAME_RE = re.compile(r"(%[12]NAME=)([^\\\r\n\"]*)")
MAC_FIND_RE = re.compile(r"(?i)(?<![0-9a-f:])[0-9a-f]{2}(?::[0-9a-f]{2}){5}(?![0-9a-f:])")
KEEP_ADDRESSES = frozenset({"0.0.0.0", "255.255.255.255", PLACEHOLDER_HOST, "10.0.2.10", PLACEHOLDER_VM})


class Redactor:
    """The address becomes 10.0.2.160 (C12b's new address 10.0.2.161); each distinct MAC 00:00:5e:00:53:0n (n = 1
    for --mac), in the letter case and separator it was written in; any other address <address>; a projector name
    other than AWOL <name>."""

    def __init__(self, host, mac=None, alt_host=None):
        self.host = host
        self.alt_host = alt_host
        self.macs = {}
        if mac:
            self._index(mac)

    def _index(self, mac):
        key = mac.lower().replace("-", ":")
        if key not in self.macs:
            self.macs[key] = len(self.macs) + 1
        return self.macs[key]

    def _mac(self, match):
        text = match.group(0)
        placeholder = PLACEHOLDER_MAC % min(self._index(text), 255)
        placeholder = placeholder.replace(":", match.group(1))
        if any(c.isalpha() for c in text) and text == text.upper():
            placeholder = placeholder.upper()
        return placeholder

    def _ip(self, match):
        text = match.group(0)
        if text == self.host:
            return PLACEHOLDER_HOST
        if self.alt_host is not None and text == self.alt_host:
            return PLACEHOLDER_HOST_2
        if text in KEEP_ADDRESSES or text.startswith("0."):
            return text
        return "<address>"

    def __call__(self, text):
        text = MAC_TEXT_RE.sub(self._mac, text)
        text = IPV4_RE.sub(self._ip, text)
        return NAME_RE.sub(lambda m: m.group(0) if m.group(2) == "AWOL" else m.group(1) + "<name>", text)


def check_out_dir(out):
    """Rule 8: the directory the caller names; inside this repository only under local/ or build/."""
    if not out:
        raise Refused("--out names the directory for the transcripts (the owner's local/ folder)")
    path = os.path.realpath(out)
    root = os.path.realpath(ROOT)
    if path == root or path.startswith(root + os.sep):
        relative = os.path.relpath(path, root)
        if relative.split(os.sep)[0] not in ("local", "build"):
            raise Refused("inside the repository, transcripts go under local/ or build/ only (git ignores both)")
    if os.path.exists(path) and not os.path.isdir(path):
        raise Refused("--out is not a directory")
    return path


class Words(str):
    """What the owner said in his own words (free text, or an answer that was not understood). The raw transcript
    keeps it as typed; the redacted copy and the screen carry only its length and a short hash (see _scrub), because
    an answer can name a room, a person or a device that no address or MAC redaction would catch."""


def _scrub(value):
    """A copy of a record with every Words replaced by {"chars": its length, "sha256_8": a short hash}."""
    if isinstance(value, Words):
        return {"chars": len(value), "sha256_8": hashlib.sha256(value.encode("utf-8")).hexdigest()[:8]}
    if isinstance(value, dict):
        return {key: _scrub(item) for key, item in value.items()}
    if isinstance(value, (list, tuple)):
        return [_scrub(item) for item in value]
    return value


class Transcript:
    """Two JSON-lines files under the out directory, mode 0600: raw, and redacted (addresses, MACs and names replaced,
    the owner's own words only as a length and a hash). Written as the step goes."""

    def __init__(self, out_dir, step_id, redactor):
        self.dir = check_out_dir(out_dir)
        os.makedirs(self.dir, mode=0o700, exist_ok=True)
        stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
        base = "%s-%s-%d" % (re.sub(r"[^A-Za-z0-9-]", "_", step_id), stamp, os.getpid())
        self.raw_path = os.path.join(self.dir, base + ".jsonl")
        self.redacted_path = os.path.join(self.dir, base + ".redacted.jsonl")
        self.redactor = redactor
        self._raw = self._open(self.raw_path)
        self._red = self._open(self.redacted_path)

    def _open(self, path):
        if os.path.dirname(os.path.realpath(path)) != self.dir:
            raise Refused("a transcript path outside --out")
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        return os.fdopen(fd, "w", encoding="utf-8")

    def write(self, record):
        line = json.dumps(record, ensure_ascii=True, default=str)
        self._raw.write(line + "\n")
        self._raw.flush()
        self._red.write(self.redactor(json.dumps(_scrub(record), ensure_ascii=True, default=str)) + "\n")
        self._red.flush()

    def close(self):
        for handle in (self._raw, self._red):
            with contextlib.suppress(OSError):
                handle.close()


def esc(data):
    if data is None:
        return None
    out = []
    for byte in data:
        if byte == 0x0D:
            out.append("\\r")
        elif byte == 0x0A:
            out.append("\\n")
        elif byte == 0x5C:
            out.append("\\\\")
        elif 0x20 <= byte < 0x7F:
            out.append(chr(byte))
        else:
            out.append("\\x%02x" % byte)
    return "".join(out)


# --- the session: the only way a step reaches the projector -------------------------------------------------------


class RestorePlan:
    """What the step owes the house, filled before each change it makes (rule 4)."""

    def __init__(self):
        self.input = None  # the input found first (31 to 34)
        self.laser = False  # a blank was written and not yet undone
        self.mute = False  # a mute (AVMT 21 or the mute key) was written and not yet undone: always 20, then 10
        self.volume = None  # {"level0": the owner's first readout}: set before the first volume step
        self.keys = []  # (channel, name) keys to send once if the step did not send them itself
        self.power_on = False  # an off was written or asked of the owner: the projector must answer again
        self.owner_after = []  # what the owner does when the step ends

    def as_dict(self):
        return {
            "input": self.input,
            "laser": self.laser,
            "mute": self.mute,
            "volume": dict(self.volume) if self.volume else None,
            "keys": list(self.keys),
            "power_on": self.power_on,
            "owner_after": list(self.owner_after),
        }


# --- the owner's input: marks (a key, stamped on the session's clock) and answers (`key=value` lines) -----------------

# The marks a step may ask for: label -> the key that stamps it. The set is closed: Session.owner_mark refuses another.
MARK_KEYS = types.MappingProxyType(
    {
        "picture visible": "p",
        "laser lit": "l",
        "output away": "a",
        "output back": "b",
        "link back": "k",
    }
)


def parse_yes_no(text):
    """y/yes/n/no (any case) -> True/False; ValueError otherwise."""
    word = text.strip().lower()
    if word in ("y", "yes"):
        return True
    if word in ("n", "no"):
        return False
    raise ValueError("wanted y or n")


def parse_choice(*names):
    def parse(text):
        word = text.strip().lower()
        if word in names:
            return word
        raise ValueError("wanted one of %s" % ", ".join(names))

    return parse


def parse_level(text):
    """The on-screen volume the owner read: a whole number from 0 to VOL_LEVEL_MAX (a trailing % is dropped)."""
    word = text.strip().rstrip("%").strip()
    if not re.fullmatch(r"[0-9]{1,3}", word) or not 0 <= int(word) <= VOL_LEVEL_MAX:
        raise ValueError("wanted a whole number from 0 to %d" % VOL_LEVEL_MAX)
    return int(word)


def parse_words(text):
    """What the owner said, kept as typed (printable ASCII, at most 120 characters) as Words: the raw transcript
    keeps the text, the redacted copy only its length and a hash."""
    word = " ".join(text.split())[:120]
    if not word or not all(" " <= c < "\x7f" for c in word):
        raise ValueError("wanted a few plain words")
    return Words(word)


class Console:
    """The owner's input to a run, read on a thread from a file descriptor (standard input in a real run), one
    byte at a time. While marks are armed, a key that stamps one is a mark: the thread stamps it with `clock()` (the
    session's) the moment it arrives, so the stamp is on the clock every record of the transcript uses; any other
    byte is ignored. With no mark armed, bytes make lines: `key=value` is an answer kept under `key`, a bare value
    answers the question being asked. End of input (the writer closed, /dev/null) ends the thread for good: a
    pending or later question then answers None at once. A terminal in the foreground is put in cbreak mode, so a
    key needs no Enter, and is restored by close()."""

    def __init__(self, fd=None):
        self.fd = fd
        self.clock = lambda: 0.0
        self.eof = fd is None
        self.unused = []  # lines nobody asked for
        self._cond = threading.Condition()
        self._armed = {}  # key -> label
        self._stamps = {}  # label -> {"t": first stamp or None, "key": key, "presses": n}
        self._answers = {}
        self._pending = None
        self._line = ""
        self._thread = None
        self._stop = threading.Event()
        self._saved = None

    @classmethod
    def from_stdin(cls):
        try:
            return cls(sys.stdin.fileno())
        except (AttributeError, ValueError, OSError):
            return cls(None)

    def start(self, clock):
        self.clock = clock
        if self.fd is None or self._thread is not None:
            return self
        try:
            if os.isatty(self.fd) and os.tcgetpgrp(self.fd) == os.getpgrp():
                self._saved = termios.tcgetattr(self.fd)
                tty.setcbreak(self.fd)
                mode = termios.tcgetattr(self.fd)
                mode[3] |= termios.ECHO  # what the owner types as an answer stays on his screen
                termios.tcsetattr(self.fd, termios.TCSANOW, mode)
        except (termios.error, OSError):
            self._saved = None
        self._thread = threading.Thread(target=self._loop, name="hwcheck-console", daemon=True)
        self._thread.start()
        return self

    def close(self):
        self._stop.set()
        if self._thread is not None:
            self._thread.join(timeout=1)
            self._thread = None
        if self._saved is not None:
            with contextlib.suppress(termios.error, OSError):
                termios.tcsetattr(self.fd, termios.TCSADRAIN, self._saved)
            self._saved = None

    def _loop(self):
        while not self._stop.is_set():
            try:
                readable, _, _ = select.select([self.fd], [], [], 0.05)
                if not readable:
                    continue
                data = os.read(self.fd, 256)
            except (OSError, ValueError):
                break
            if not data:
                break
            now = self.clock()
            for byte in data:
                self._byte(chr(byte) if byte < 0x80 else "?", now)
        with self._cond:
            self.eof = True
            self._cond.notify_all()

    def _byte(self, char, now):
        with self._cond:
            if self._armed:
                label = self._armed.get(char)
                if label is not None:
                    stamp = self._stamps[label]
                    stamp["presses"] += 1
                    if stamp["t"] is None:
                        stamp["t"] = now
                return
            if char in "\r\n":
                self._commit()
            elif char in "\x7f\x08":
                self._line = self._line[:-1]
            elif " " <= char < "\x7f" and len(self._line) < 200:
                self._line += char

    def _commit(self):
        text, self._line = self._line.strip(), ""
        if not text:
            return
        key, sep, value = text.partition("=")
        if sep and re.fullmatch(r"[A-Za-z0-9_]+", key.strip()):
            self._answers[key.strip().lower()] = value.strip()
        elif self._pending is not None:
            self._answers[self._pending] = text
        else:
            self.unused.append(text)
        self._cond.notify_all()

    def arm(self, label):
        """Start waiting for the key of this mark; an earlier stamp of it is forgotten."""
        key = MARK_KEYS[label]
        with self._cond:
            self._armed[key] = label
            self._stamps[label] = {"t": None, "key": key, "presses": 0}

    def disarm_all(self):
        with self._cond:
            self._armed.clear()

    def stamp(self, label):
        """{"t", "key", "presses"} of an armed mark, or None."""
        with self._cond:
            stamp = self._stamps.get(label)
            return dict(stamp) if stamp is not None else None

    def marks_armed(self):
        with self._cond:
            return sorted(self._armed.values())

    def expect(self, key, fresh=True):
        """Called before the prompt for `key` is printed: the question is now pending (a bare value answers it).
        With `fresh`, an answer already waiting under `key` was typed before the question existed: it is dropped and
        returned (None when there was none). Nobody can answer a question that has not been asked."""
        with self._cond:
            self._pending = key
            return self._answers.pop(key, None) if fresh else None

    def forget(self):
        """The pending question was never asked after all (its prompt could not be delivered)."""
        with self._cond:
            self._pending = None

    def ask(self, key, timeout_s, stop=None):
        """The text answered under `key`, waiting up to timeout_s (real seconds); None on the timeout, an end of
        input or when stop() turns true. An answer already waiting is taken (Session.ask drops the stale ones with
        expect() before it prints its prompt)."""
        deadline = time.monotonic() + timeout_s
        with self._cond:
            self._pending = key
            try:
                while key not in self._answers:
                    left = deadline - time.monotonic()
                    if left <= 0 or self.eof or (stop is not None and stop()):
                        return None
                    self._cond.wait(min(left, 0.05))
                return self._answers.pop(key)
            finally:
                self._pending = None


class K01Link:
    """One kept TCP 4660 connection of a session."""

    def __init__(self, session, sock):
        self.s = session
        self.sock = sock
        self.end = None

    def send(self, name):
        return self.s._k01_send(self, name)

    def watch(self, seconds):
        """Wait `seconds` with the connection open, watching for bytes or its end. What came, or None."""
        deadline = time.monotonic() + self.s.real(seconds)
        got = b""
        while self.end is None:
            left = deadline - time.monotonic()
            if left <= 0:
                break
            self.s._check_interrupt()
            data, end = _recv(self.sock, min(left, 0.1))
            if end:
                self.end = "%s at %.1f s" % (end, self.s.now())
                break
            if data:
                got += data
        return got or None

    @property
    def open(self):
        return self.end is None and self.sock is not None

    def close(self):
        if self.sock is not None:
            with contextlib.suppress(OSError):
                self.sock.close()
            self.sock = None
            self.s.event("k01_close")


def _recv(sock, timeout):
    try:
        readable, _, _ = select.select([sock], [], [], max(0.0, timeout))
    except (OSError, ValueError):
        return b"", "rst"
    if not readable:
        return None, None
    try:
        data = sock.recv(4096)
    except ConnectionResetError:
        return b"", "rst"
    except OSError:
        return b"", "rst"
    if not data:
        return b"", "fin"
    return data, None


class Capture:
    """UDP sockets read on a thread: (t_s, via, from, data) per datagram."""

    def __init__(self, session, socks):
        self.s = session
        self._lock = threading.Lock()
        self._socks = dict(socks)  # via -> socket
        self.items = []
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._loop, name="hwcheck-capture", daemon=True)
        self._thread.start()

    def add(self, via, sock):
        """Register a socket under `via`; one already held under that name (an earlier search's sender) is closed
        and dropped, never leaked."""
        with self._lock:
            old = self._socks.get(via)
            self._socks[via] = sock
            if old is not None and old is not sock:
                with contextlib.suppress(OSError):
                    old.close()

    def _loop(self):
        while not self._stop.is_set():
            with self._lock:
                socks = {sock: via for via, sock in self._socks.items() if sock.fileno() >= 0}
            if not socks:
                return
            try:
                readable, _, _ = select.select(list(socks), [], [], 0.02)
            except (OSError, ValueError):
                continue
            for sock in readable:
                try:
                    data, src = sock.recvfrom(65535)
                except OSError:
                    continue
                self.items.append(
                    {"t_s": round(self.s.now(), 3), "via": socks[sock], "from": "%s:%d" % src[:2], "data": esc(data)}
                )

    def stop(self):
        self._stop.set()
        self._thread.join(timeout=2)
        with self._lock:
            for sock in self._socks.values():
                with contextlib.suppress(OSError):
                    sock.close()
        return list(self.items)


def ires_verdict_path(out_dir):
    return os.path.join(out_dir, IRES_VERDICT_FILE)


def save_ires_verdict(out_dir, target, harmless, why, reads=(), complete=True):
    """PTH1's verdict for this host, kept for the session (rule 9): written at once, mode 0600, replacing any
    earlier one. `complete` is False for a verdict C0 has written but not finished (its provisional "harmless" after
    the first read, and the "not harmless, not finished" it writes on starting): no other step may read IRES on
    it. Returns the record."""
    record = {
        "harmless": bool(harmless),
        "complete": bool(complete),
        "why": why,
        "host": target.host,
        "fake": bool(target.fake),
        "at": time.time(),
        "reads": list(reads),
    }
    path = ires_verdict_path(out_dir)
    temporary = "%s.%d.tmp" % (path, os.getpid())
    descriptor = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
        json.dump(record, handle)
    os.replace(temporary, path)
    return record


def load_ires_verdict(out_dir, target, now=None):
    """The verdict on file for this host, or None: missing, unreadable, malformed, another host or another kind of
    target (a fake's never counts for a real run), or older than IRES_VERDICT_MAX_AGE_S. A file without a
    `complete` field (written before the field existed) is read as unfinished."""
    try:
        with open(ires_verdict_path(out_dir), encoding="utf-8") as handle:
            record = json.load(handle)
    except (OSError, ValueError):
        return None
    if not isinstance(record, dict) or not isinstance(record.get("harmless"), bool):
        return None
    if record.get("host") != target.host or record.get("fake") != bool(target.fake):
        return None
    if not isinstance(record.get("complete", False), bool):
        return None
    record["complete"] = record.get("complete", False)
    written = record.get("at")
    if isinstance(written, bool) or not isinstance(written, (int, float)):
        return None
    age = (time.time() if now is None else now) - written
    if age < 0 or age > IRES_VERDICT_MAX_AGE_S:
        return None
    return record


class Session:
    """One run of one step: every send goes through here, against the step's allow-list (rules 1 to 6)."""

    def __init__(
        self,
        step,
        target,
        *,
        transcript,
        echo,
        net=None,
        interrupt=None,
        on_owner=None,
        rng=None,
        options=None,
        console=None,
    ):
        self.step = step
        self.target = target
        self.ep = target.primary()  # where the projector is answering now (C12b switches it)
        self.options = dict(options or {})
        self.transcript = transcript
        self.echo = echo
        self.net = net or Net()
        self.interrupt = interrupt or threading.Event()
        self.on_owner = on_owner
        self.rng = rng or random.SystemRandom()
        self.console = console
        self.ires = load_ires_verdict(transcript.dir, target)  # PTH1's verdict on file (rule 9), or None
        self._ires_announced = False
        self._marks_announced = set()
        self.vol_net = 0  # volume steps written, up positive: what the restore may owe
        self.changed = False  # something that changes the projector was written (a set, a key, a toggle, a wake)
        self.plan = RestorePlan()
        self.findings = collections.OrderedDict()
        self.restoring = False
        self.interrupted = False
        self.woke_failed = False
        self.asked_remote = False
        self._t0 = time.monotonic()
        self._pj_open = False
        self._last_pj_end = None
        self._last_answer = None
        self._writes = collections.Counter()
        self._absolute_total = 0
        self._off_written_at = None  # a toggle written and not yet followed by silence then an answer
        self._seen_silent_after_off = False
        self._seq = 0
        self.sent = []  # (channel, bytes): what was written, for the record

    # time ----------------------------------------------------------------------------------------------------

    def now(self):
        """Seconds of the projector's time since the step started."""
        return (time.monotonic() - self._t0) * self.target.scale

    def real(self, seconds):
        return float(seconds) / self.target.scale

    def net_real(self, seconds):
        """The real seconds of a wait for a greeting or a reply (and for a 4660 acknowledgement): scaled like every
        wait, and in a fake run never below NET_FLOOR_S. At a high --time-scale a scaled timeout is a few
        milliseconds, and one scheduler hiccup on a busy machine would turn an answer into "busy" or "no reply". A
        connect is not floored: on loopback it is the kernel's and completes at once, and "silent" is what a
        projector in standby answers, so a floor there would stretch every row of H7 in a fake run. A real run has
        scale 1 and waits of 1 s or more: nothing changes there."""
        real = self.real(seconds)
        return max(real, NET_FLOOR_S) if self.target.fake else real

    def answer_real(self, seconds):
        """The real seconds a question waits for the owner: scaled, and in a fake run at least ANSWER_FLOOR_S."""
        real = self.real(seconds)
        return max(real, ANSWER_FLOOR_S) if self.target.fake else real

    def tail_real(self):
        """The real seconds a reply's tail is watched (RCNC's second CR, the projector's FIN)."""
        return max(self.real(REPLY_TAIL_S), TAIL_FLOOR_S if self.target.fake else 0.002)

    def _check_interrupt(self):
        if self.interrupt.is_set() and not self.restoring:
            self.interrupted = True
            raise Interrupted()

    def wait(self, seconds, note=None):
        if note:
            self.event("wait", s=seconds, note=note)
        deadline = time.monotonic() + self.real(seconds)
        while True:
            self._check_interrupt()
            left = deadline - time.monotonic()
            if left <= 0:
                return
            if self.restoring:
                time.sleep(min(left, 0.05))
            else:
                self.interrupt.wait(min(left, 0.05))

    def wait_until(self, t_s):
        if t_s > self.now():
            self.wait(t_s - self.now())

    # the record ----------------------------------------------------------------------------------------------

    def event(self, op, **fields):
        record = {"t_s": round(self.now(), 3), "op": op}
        record.update({k: v for k, v in fields.items() if v is not None})
        self.transcript.write(record)
        self.echo(_one_line(_scrub(record)))
        return record

    def owner(self, text):
        """An instruction for the owner (the coordinator relays it)."""
        self.event("owner", text=text)
        if self.on_owner is not None:
            self.on_owner(text)

    def finding(self, key, value):
        self.findings[key] = value
        self.event("finding", key=key, value=value)

    # the owner's marks and answers (rule 10) ------------------------------------------------------------------

    def _stop_waiting(self):
        return self.interrupt.is_set() and not self.restoring

    def ask(self, key, prompt, *, parse=parse_words, wait_s=OWNER_ANSWER_S, fresh=True):
        """One question for the owner (the coordinator relays it): the prompt is printed with how to answer; the
        answer, typed as `key=value` or as the bare value, is read from the console. None when the owner does not
        answer in wait_s, when there is no console or when the answer does not parse (the answer is then recorded
        as typed). Nothing is defaulted: a step that needs the answer to go on stops on None. The answer is fresh
        (`fresh`, the default): one typed before the prompt was printed is dropped and recorded as
        `answer_discarded`, never taken (rule 10); `fresh=False` keeps it."""
        if self.console is not None and self.console.marks_armed():
            raise Refused("a question while marks are armed: their keys would stamp the answer")
        stale = self.console.expect(key, fresh) if self.console is not None else None
        if stale is not None:
            self.event("answer_discarded", key=key, raw=Words(stale), why="typed before the question was asked")
        try:
            self.owner("%s [answer: %s=<value>]" % (prompt, key))
        except BaseException:  # the prompt did not reach him: a later bare line is not an answer to it
            if self.console is not None:
                self.console.forget()
            raise
        if self.console is None:
            self.event("answer", key=key, value=None, why="no console: standard input is not read")
            return None
        raw = self.console.ask(key, self.answer_real(wait_s), stop=self._stop_waiting)
        self._check_interrupt()
        value = None
        if raw is not None:
            try:
                value = parse(raw)
            except ValueError as error:
                self.event("answer", key=key, value=None, raw=Words(raw), why="not understood: %s" % error)
                return None
        self.event("answer", key=key, value=value, raw=Words(raw) if parse is parse_words else raw)
        return value

    def owner_mark(self, label):
        """The owner's mark `label` (picture visible, laser lit, ...): the first time it is asked for, the owner is
        told which key to press and the mark is armed; every time, the stamp (Session.now() when the key arrived,
        the clock the reads are timed on, set by the console's thread) or None while nothing was pressed. Never
        blocks: a timeline calls it between reads, and collect_marks() at its end."""
        if label not in MARK_KEYS:
            raise Refused("%r is not a mark of this tool (%s)" % (label, ", ".join(MARK_KEYS)))
        if self.console is None:
            if label not in self._marks_announced:
                self._marks_announced.add(label)
                self.event("mark_unavailable", label=label, why="no console: standard input is not read")
            return None
        if label not in self._marks_announced:
            self._marks_announced.add(label)
            self.console.arm(label)
            self.owner("press %s when %s [mark: %s]" % (MARK_KEYS[label], label, MARK_KEYS[label]))
        stamp = self.console.stamp(label)
        return None if stamp is None else stamp["t"]

    def collect_marks(self, labels):
        """{label: stamp or None} for these marks, each recorded once as a `mark` event; the marks are then
        disarmed, so the next cycle asks for them again."""
        marks = {}
        for label in labels:
            stamp = self.console.stamp(label) if self.console is not None else None
            stamped = None if stamp is None else stamp["t"]
            marks[label] = stamped
            if label in self._marks_announced:
                self.event(
                    "mark",
                    label=label,
                    stamp_s=None if stamped is None else round(stamped, 3),
                    key=MARK_KEYS[label],
                    presses=None if stamp is None else stamp["presses"],
                )
        self.reset_marks()
        return marks

    def reset_marks(self):
        if self.console is not None:
            self.console.disarm_all()
        self._marks_announced.clear()

    # which address the projector answers at (C12b) ------------------------------------------------------------

    def use_address(self, which):
        """Talk to the projector at its first address ("primary") or at the one it was given ("alt", C12b only)."""
        if which == "alt":
            if self.target.alt is None:
                raise Refused("step %s has no --new-host" % self.step.id)
            self.ep = self.target.alt
        elif which == "primary":
            self.ep = self.target.primary()
        else:
            raise Refused("no such address: %r" % (which,))
        self.event("address", which=which, host=self.ep.host)

    @property
    def at_alt(self):
        return self.target.alt is not None and self.ep == self.target.alt

    @contextlib.contextmanager
    def at(self, which):
        """Talk to one of the two addresses for the length of a `with`, without a record of the switch (a probe of
        both, C12b), and back to where it was."""
        endpoint = self.target.alt if which == "alt" else self.target.primary()
        if endpoint is None:
            raise Refused("step %s has no --new-host" % self.step.id)
        saved, self.ep = self.ep, endpoint
        try:
            yield
        finally:
            self.ep = saved

    # the checks of rules 1, 3, 4 and 6 ------------------------------------------------------------------------

    def _check_kind(self, name, kind, power=False):
        if kind in ("key", "toggle") and self._writes[name] > 0:
            raise Refused("%s was written once in this step: a key or a toggle is never repeated" % name)
        if kind == "absolute":
            if self._writes[name] >= ABSOLUTE_CAP:
                raise Refused("%s written %d times in this cycle of the step: stopped" % (name, ABSOLUTE_CAP))
            if self._absolute_total >= ABSOLUTE_TOTAL_CAP:
                raise Refused("%d absolute lines written in this step: stopped" % ABSOLUTE_TOTAL_CAP)
        if kind == "step" and self._writes[name] >= STEP_CAP:
            raise Refused("%s written %d times in this step: stopped" % (name, STEP_CAP))
        if kind == "toggle":
            if self._last_answer is None or self.now() - self._last_answer > FRESH_S:
                raise Refused("a toggle needs an answer from the projector less than %.0f s before it" % FRESH_S)
            if power and self._off_written_at is not None:
                raise Refused("an off is still unconfirmed: no second toggle")

    def _check_pjlink(self, name):
        if name not in self.step.lines:
            raise Refused("%s is not in step %s's allow-list" % (name, self.step.id))
        entry = PJLINK.get(name)
        if entry is None:
            raise Refused("%s is not a PJLink line of this tool" % name)
        reason = pjlink_never_send(entry.line)
        if reason:
            raise Refused(reason)
        if not self.step.changes and (
            entry.kind != "read" or entry.line not in READ_ONLY_PJLINK or pjlink_acts(entry.line)
        ):
            raise Refused("step %s only reads: %s could change the projector" % (self.step.id, name))
        if name == "ires_q":
            self._check_ires()
        self._check_kind(name, entry.kind, entry.power)
        return entry

    def _check_ires(self):
        """Rule 9: PTH1 (the step that probes) may read once the first read has been announced to the owner; every
        other step only after PTH1 found the read harmless on this host and finished."""
        if self.step.ires_probe:
            if not self._ires_announced:
                raise Refused("PTH1's first %2IRES ? read is announced to the owner before it is sent")
        elif not self.ires_ok:
            if self.ires and self.ires.get("harmless") and not self.ires.get("complete"):
                raise Refused(
                    "%2IRES ? is read only after PTH1 (step C0) finished: its verdict is harmless so far only"
                )
            raise Refused("%2IRES ? is read only after PTH1 (step C0) found it harmless: rule 9")

    @property
    def ires_ok(self):
        """True when PTH1's verdict on file says the IRES read is harmless and PTH1 finished."""
        return bool(self.ires and self.ires.get("harmless") and self.ires.get("complete"))

    def announce_ires(self):
        """Tell the owner that the first IRES read is about to be sent (C0 only); only then may it go."""
        if not self.step.ires_probe:
            raise Refused("step %s does not probe IRES" % self.step.id)
        self._ires_announced = True

    def _check_k01(self, name):
        if name not in self.step.frames:
            raise Refused("%s is not in step %s's allow-list" % (name, self.step.id))
        entry = K01.get(name)
        if entry is None:
            raise Refused("%s is not a 4660 frame of this tool" % name)
        reason = k01_never_send(entry.writes)
        if reason:
            raise Refused(reason)
        if not self.step.changes and (
            entry.kind != "read" or not set(entry.writes) <= READ_ONLY_K01 or k01_acts(entry.writes)
        ):
            raise Refused("step %s only reads: %s could change the projector" % (self.step.id, name))
        self._check_kind(name, entry.kind, entry.power)
        return entry

    def _note_write(self, name, kind, channel, data, power=False):
        self._writes[name] += 1
        if kind == "absolute":
            self._absolute_total += 1
        if kind != "read":
            self.changed = True
        self.sent.append((channel, data))
        if name == "vol_up":
            self.vol_net += 1
        elif name == "vol_down":
            self.vol_net -= 1
        if kind == "toggle" and power:
            self._off_written_at = self.now()
            self._seen_silent_after_off = False

    def _note_contact(self, answered):
        """Evidence for new_cycle(): silence after an off, then an answer."""
        if self._off_written_at is None:
            return
        if not answered:
            self._seen_silent_after_off = True
        elif self._seen_silent_after_off:
            self._off_written_at = None

    def new_cycle(self):
        """Allow the next toggle (C13's second cycle): only after the projector was seen silent after the last
        off, and answering again since."""
        if self._off_written_at is not None:
            raise Refused("the last off has not been followed by silence and an answer: no new cycle")
        for name, entry in list(PJLINK.items()) + list(K01.items()):
            if entry.kind in ("toggle", "absolute"):
                self._writes[name] = 0
        self.event("cycle")

    # TCP 4352 (rule 2) ----------------------------------------------------------------------------------------

    def _pace(self):
        if self._last_pj_end is not None:
            left = self._last_pj_end + self.real(MIN_GAP_S) - time.monotonic()
            if left > 0:
                time.sleep(left)

    def pjlink(self, name, *, connect_s=CONNECT_S, greeting_s=GREETING_S, reply_s=REPLY_S):
        """One whole exchange on a new connection: connect, greeting, the line at once, the reply, close."""
        entry = self._check_pjlink(name)
        self._check_interrupt()
        if self._pj_open:
            raise Refused("a TCP 4352 connection is open: never two")
        self._pace()
        rec = {"name": name, "line": esc(entry.line), "connect": None, "written": False}
        t0 = time.monotonic()

        def ms():
            return round((time.monotonic() - t0) * 1000 * self.target.scale, 1)

        sock, outcome = self.net.tcp(self.ep.host, self.ep.pjlink_port, self.real(connect_s))
        rec["connect"] = outcome
        rec["t_connect_ms"] = ms()
        if sock is None:
            self._last_pj_end = time.monotonic()
            rec["outcome"] = outcome
            self._note_contact(False)
            return self._pj_record(rec)
        self._pj_open = True
        try:
            self._pj_talk(sock, entry, name, rec, ms, greeting_s, reply_s)
        finally:
            with contextlib.suppress(OSError):
                sock.close()
            self._pj_open = False
            self._last_pj_end = time.monotonic()
        self._note_contact(True)
        if rec.get("outcome") == "replied":
            self._last_answer = self.now()
        return self._pj_record(rec)

    def _pj_talk(self, sock, entry, name, rec, ms, greeting_s, reply_s):
        buf = b""
        deadline = time.monotonic() + self.net_real(greeting_s)
        end = None
        while b"\r" not in buf:
            if self.interrupt.is_set() and not self.restoring:
                rec["outcome"] = "interrupted"
                self.interrupted = True
                return
            left = deadline - time.monotonic()
            if left <= 0:
                break
            data, end = _recv(sock, min(left, 0.05))
            if end:
                break
            if data:
                if not buf:
                    rec["t_greeting_ms"] = ms()
                buf += data
        if b"\r" not in buf:
            rec["greeting"] = esc(buf) if buf else None
            rec["outcome"] = "greeting_closed" if end else "busy"
            return
        cut = buf.index(b"\r") + 1
        greeting, reply = buf[:cut], buf[cut:]
        rec["greeting"] = esc(greeting)
        if greeting.startswith(b"PJLINK 0"):
            try:
                sock.sendall(entry.line)  # in the same pass that read the greeting: never an idle connection
            except OSError as error:  # reset between the greeting and the line (a projector that boots does that)
                rec["outcome"] = "write_failed"
                rec["error"] = error.strerror or str(error)
                return
            rec["written"] = True
            rec["t_written_ms"] = ms()
            self._note_write(name, entry.kind, "pjlink", entry.line, entry.power)
        elif greeting.startswith(b"PJLINK 1"):
            rec["outcome"] = "auth_required"
            return
        elif greeting.startswith(b"PJLINK ERRA"):
            rec["outcome"] = "auth_rejected"
            return
        else:
            rec["outcome"] = "not_pjlink"
            return
        deadline = time.monotonic() + self.net_real(reply_s)
        end = None
        while b"\r" not in reply:
            left = deadline - time.monotonic()
            if left <= 0:
                break
            data, end = _recv(sock, min(left, 0.05))
            if end:
                break
            if data:
                if "t_reply_ms" not in rec:
                    rec["t_reply_ms"] = ms()
                reply += data
        if b"\r" in reply and end is None:
            tail = time.monotonic() + self.tail_real()
            while True:
                left = tail - time.monotonic()
                if left <= 0:
                    break
                data, end = _recv(sock, left)
                if end or data is None:
                    break
                reply += data
        rec["reply"] = esc(reply) if reply else None
        rec["end"] = end or "closed by the tool"
        if b"\r" in reply:
            rec["outcome"] = "replied"
        elif end:
            rec["outcome"] = "no_reply"
        else:
            rec["outcome"] = "reply_timeout"

    def _pj_record(self, rec):
        self.event("pjlink", **rec)
        if rec.get("outcome") in ("auth_required", "auth_rejected", "not_pjlink"):
            raise StepStopped("PJLink answered %s: this tool sends nothing more there" % rec["outcome"])
        if rec.get("outcome") == "interrupted":
            raise Interrupted()
        return rec

    # TCP 4660 -------------------------------------------------------------------------------------------------

    def k01_open(self, connect_s=CONNECT_S):
        """The step's kept 4660 connection, or None when the port does not accept."""
        if not self.step.frames:
            raise Refused("step %s sends no 4660 frame" % self.step.id)
        self._check_interrupt()
        sock, outcome = self.net.tcp(self.ep.host, self.ep.k01_port, self.real(connect_s), nodelay=True)
        self.event("k01_open", connect=outcome)
        return K01Link(self, sock) if sock is not None else None

    def _k01_send(self, link, name):
        entry = self._check_k01(name)
        self._check_interrupt()
        rec = {"name": name, "writes": [esc(w) for w in entry.writes], "written": False}
        if not link.open:
            rec["outcome"] = "link closed"
            self.event("k01", **rec)
            return rec
        t0 = time.monotonic()
        try:
            for i, chunk in enumerate(entry.writes):
                if i:
                    time.sleep(self.real(entry.gap_s))
                link.sock.sendall(chunk)
                if i == 0:
                    rec["written"] = True
                    self._note_write(name, entry.kind, "k01", b"".join(entry.writes), entry.power)
        except OSError as error:
            rec["outcome"] = "write failed: %s" % (error.strerror or error)
            link.end = "write failed"
            self.event("k01", **rec)
            return rec
        window = K01_REPLY_S if entry.expect == "ack" else K01_NOTHING_S
        reply = b""
        deadline = time.monotonic() + self.net_real(window)
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                break
            data, end = _recv(link.sock, min(left, 0.05))
            if end:
                link.end = end
                break
            if data:
                if "t_reply_ms" not in rec:
                    rec["t_reply_ms"] = round((time.monotonic() - t0) * 1000 * self.target.scale, 1)
                reply += data
                if entry.expect == "ack" and b"\r" in reply:
                    break
        rec["reply"] = esc(reply) if reply else None
        rec["outcome"] = (
            ("replied" if b"\r" in reply else "no_reply")
            if entry.expect == "ack"
            else ("nothing, as expected" if not reply else "unexpected reply")
        )
        if link.end:
            rec["end"] = link.end
        self.event("k01", **rec)
        return rec

    def k01_probe(self, connect_s=PROBE_CONNECT_S):
        """Connect to 4660 and close at once: accepted, refused, silent or unreachable. Sends no byte."""
        if not self.step.k01_probe:
            raise Refused("step %s does not probe 4660" % self.step.id)
        self._check_interrupt()
        sock, outcome = self.net.tcp(self.ep.host, self.ep.k01_port, self.real(connect_s))
        if sock is not None:
            with contextlib.suppress(OSError):
                sock.close()
            outcome = "accepted"
        self._note_contact(sock is not None)
        return outcome

    # ICMP, ARP, UDP, Wake-on-LAN --------------------------------------------------------------------------------

    def ping(self, timeout_s=PING_S):
        if self.target.fake:
            return "not measured (fake)"
        self._seq += 1
        return icmp_echo(self.net, self.ep.host, self.real(timeout_s), self._seq)

    def neighbour_mac(self):
        if self.target.fake:
            return None
        return self.net.neighbour_mac(self.ep.host)

    def wol_round(self):
        """One magic packet for --mac to each Wake-on-LAN port (rule 5)."""
        if not self.step.wol or not self.step.changes:
            raise Refused("step %s sends no Wake-on-LAN packet" % self.step.id)
        if not self.target.mac:
            raise Refused("Wake-on-LAN needs --mac")
        self._check_interrupt()
        packet = b"\xff" * 6 + self.target.mac_bytes() * 16
        sock = self.net.udp(bind=("127.0.0.1", 0) if self.target.fake else ("", 0), broadcast=not self.target.fake)
        sent = []
        try:
            for port in self.target.wol_ports:
                sock.sendto(packet, (self.target.wol_dest, port))
                sent.append(port)
        except OSError as error:
            self.event("wol", mac=self.target.mac, ports=sent, error=error.strerror or str(error))
            return False
        finally:
            sock.close()
        self.sent.append(("wol", packet))
        self.changed = True
        self.event("wol", mac=self.target.mac, to=self.target.wol_dest, ports=sent)
        return True

    @contextlib.contextmanager
    def listening(self):
        """The VM's UDP 4352 (the search replies and the projector's notifications go there), captured."""
        if not self.step.listen:
            raise Refused("step %s does not listen" % self.step.id)
        try:
            sock = self.net.udp(bind=(self.target.listen_host, self.target.listen_port))
        except OSError as error:
            raise StepStopped(
                "cannot listen on UDP %d (%s): stop what holds it (a live fake?)"
                % (self.target.listen_port, error.strerror or error)
            ) from None
        capture = Capture(self, {"listener": sock})
        self.event("listen", port=self.target.listen_port)
        try:
            yield capture
        finally:
            items = capture.stop()
            self.event("listened", datagrams=items)

    def search(self, capture, broadcast=False):
        """One PJLink search datagram from an ephemeral port; replies to that port are captured too."""
        if "srch" not in self.step.datagrams:
            raise Refused("step %s sends no search" % self.step.id)
        payload = DATAGRAMS["srch"].line
        reason = datagram_never_send(payload)
        if reason:
            raise Refused(reason)
        self._check_interrupt()
        dest = self.target.search_broadcast if broadcast else self.ep.host
        port = self.ep.udp_port
        bind = ("127.0.0.1", 0) if self.target.fake else ("", 0)
        sock = self.net.udp(bind=bind, broadcast=broadcast and not self.target.fake)
        try:
            sock.sendto(payload, (dest, port))
        except OSError as error:  # no route, a refused broadcast: recorded, the step goes on
            with contextlib.suppress(OSError):
                sock.close()
            self.event("search", to="%s:%d" % (dest, port), broadcast=broadcast, error=error.strerror or str(error))
            return
        self.sent.append(("udp", payload))
        capture.add("sender", sock)
        self.event("search", to="%s:%d" % (dest, port), broadcast=broadcast, from_port=sock.getsockname()[1])


def _one_line(record):
    op = record.get("op")
    t = "[%8.1f s]" % record.get("t_s", 0)
    if op == "pjlink":
        parts = [record.get("line"), "->", record.get("outcome")]
        if record.get("reply"):
            parts.append(record["reply"])
        if record.get("t_greeting_ms") is not None:
            parts.append("(greeting %s ms)" % record["t_greeting_ms"])
        return "%s 4352 %s" % (t, " ".join(str(p) for p in parts))
    if op == "k01":
        return "%s 4660 %s -> %s %s" % (
            t,
            "+".join(record.get("writes", [])),
            record.get("outcome"),
            record.get("reply"),
        )
    if op == "owner":
        return "%s OWNER: %s" % (t, record.get("text"))
    if op == "finding":
        text = json.dumps(record.get("value"), default=str)
        if len(text) > FINDING_LINE_MAX:  # the transcript keeps it whole
            text = "%s... (%d characters in the transcript)" % (text[:FINDING_LINE_MAX], len(text))
        return "%s finding %s: %s" % (t, record.get("key"), text)
    fields = {k: v for k, v in record.items() if k not in ("t_s", "op")}
    text = json.dumps(fields, default=str) if fields else ""
    if len(text) > FINDING_LINE_MAX:  # the transcript keeps it whole
        text = "%s... (%d characters in the transcript)" % (text[:FINDING_LINE_MAX], len(text))
    return "%s %s %s" % (t, op, text)


# --- building blocks of the scripts ------------------------------------------------------------------------------


def parse_input(rec):
    match = re.search(r"%[12]INPT=([0-9A-Z]+)", rec.get("reply") or "")
    return match.group(1) if match else None


def parse_avmt(rec):
    match = re.search(r"%[12]AVMT=([0-9]+)", rec.get("reply") or "")
    return match.group(1) if match else None


IRES_VALUE_RE = re.compile(r"%[12]IRES=(.*?)(?:\\r|$)")  # the reply is the escaped text of esc(): a CR is `\r`
IRES_PAIR_RE = re.compile(r"(\d+)\s*[x ]\s*(\d+)(?:\s*[@ ]\s*(\d+(?:\.\d+)?)\s*(?:hz)?)?", re.IGNORECASE)


def parse_ires(rec):
    """The form of an IRES reply, kept for the analysis offline (power-timing §4.6: this firmware's own form is
    `w h` with a possible rate (FW), the specification's is `<h>x<v>`, `-` for no signal and `*` for unknown (SPEC)):
    {"form": "pair" | "pair_rate" | "empty" | "dash" | "star" | "error" | "text" | "none", "text": the value as the
    reply carries it, and "w", "h", "rate" for a pair}. "none" is no reply line at all."""
    reply = rec.get("reply") or ""
    match = IRES_VALUE_RE.search(reply)
    if not match:
        return {"form": "none", "text": reply or None}
    text = match.group(1).strip()
    out = {"form": "text", "text": text}
    if not text:
        out["form"] = "empty"
    elif text == "-":
        out["form"] = "dash"
    elif text == "*":
        out["form"] = "star"
    elif re.fullmatch(r"ERR[1-4]", text):
        out["form"] = "error"
    else:
        pair = IRES_PAIR_RE.fullmatch(text)
        if pair:
            out.update(form="pair_rate" if pair.group(3) else "pair", w=int(pair.group(1)), h=int(pair.group(2)))
            if pair.group(3):
                out["rate"] = pair.group(3)
    return out


def answered(rec):
    return rec.get("connect") == "ok"


def read_input(s, **kw):
    return parse_input(s.pjlink("inpt_q", **kw))


def prelude(s):
    """Read the input in front; refuse to go on unless it is 31 to 34 (so it can be restored). With Wake-on-LAN in
    a real run, the VM's neighbour entry for the address must be --mac."""
    rec = s.pjlink("inpt_q")
    code = parse_input(rec)
    if not answered(rec) or rec.get("outcome") != "replied":
        raise StepStopped("the projector does not answer PJLink (%s): nothing was changed" % rec.get("outcome"))
    if code not in INPUT_CODES:
        raise StepStopped("the projector shows %s, not an input 31 to 34: nothing was changed" % code)
    s.plan.input = code
    s.finding("input_found", code)
    check_identity(s)
    return code


def check_identity(s):
    """With Wake-on-LAN in a real run: the VM's neighbour entry for the address in use must be --mac (the address
    that answers is the projector whose MAC the packets carry)."""
    if s.step.wol and not s.target.fake:
        mac = s.neighbour_mac()
        if mac is None:
            raise StepStopped("this VM has no neighbour entry for the address: a wake could not be checked")
        if mac != s.target.mac.lower():
            raise StepStopped("the address answers with another MAC (%s) than --mac: nothing was changed" % mac)
        s.finding("mac_checked", "the neighbour entry equals --mac")


def other_input(code):
    return "32" if code != "32" else "31"


def set_input(s, code, tries=INPUT_TRIES, window=INPUT_WINDOW_S):
    """An absolute input with read-back: re-sent only after a read-back disagrees, at most `tries` in `window`."""
    started = s.now()
    for attempt in range(tries):
        if attempt and s.now() - started > window:
            break
        s.pjlink("inpt_%s" % code)
        s.wait(INPUT_SETTLE_S)
        got = read_input(s)
        if got == code:
            return {"landed": True, "tries": attempt + 1, "s": round(s.now() - started, 1)}
    return {"landed": False, "tries": attempt + 1, "s": round(s.now() - started, 1), "read": got}


def restore_input(s, code):
    got = read_input(s)
    if got == code:
        return {"landed": True, "tries": 0}
    return set_input(s, code)


NOT_ANSWERING = ("refused", "silent", "unreachable")


def probe_pjlink(s, connect_s=PROBE_CONNECT_S):
    """One %1INPT ? exchange as a liveness probe (a read; it also shows what is in front)."""
    return s.pjlink("inpt_q", connect_s=connect_s, greeting_s=GREETING_S)


def wait_for_answer(s, seconds, every=POLL_TRANSITION_S, boot=None):
    """Poll PJLink until a connection is accepted or `seconds` pass; the time it answered, or None. With a `boot`
    (a record of new_boot) every read is kept in it."""
    started = s.now()
    while s.now() - started < seconds:
        tick = s.now()
        rec = probe_pjlink(s)
        if boot is not None:
            note_read(s, boot, "inpt", rec, tick)
        if answered(rec):
            return s.now()
        s.wait_until(tick + every)
    return None


def off_standby(s):
    """The 4660 standby, as the driver sends it: the link open, a fresh PJLink answer, the frame once."""
    link = s.k01_open()
    if link is None:
        s.finding("off", "4660 does not accept: the standby was not sent")
        return None
    try:
        fresh = s.pjlink("inpt_q")
        if fresh.get("outcome") != "replied":
            s.finding("off", "no fresh answer from PJLink: the standby was not sent")
            return None
        s.plan.power_on = True
        rec = link.send("power_off")
        return s.now() if rec["written"] else None
    finally:
        link.close()


def off_shutdown(s):
    fresh = s.pjlink("inpt_q")
    if fresh.get("outcome") != "replied":
        s.finding("off", "no fresh answer from PJLink: %1POWR 0 was not sent")
        return None
    s.plan.power_on = True
    rec = s.pjlink("powr_off_full")
    return s.now() if rec["written"] else None


def off_remote(s, every=POLL_TRANSITION_S):
    """The owner's remote: asked once, then PJLink polled until it stops accepting (the press seen)."""
    s.plan.power_on = True
    s.asked_remote = True
    s.owner("press the power key on the projector's remote now, once")
    started = s.now()
    while s.now() - started < PRESS_WAIT_S:
        tick = s.now()
        if not answered(probe_pjlink(s)):
            s.asked_remote = False
            return s.now()
        s.wait_until(tick + every)
    s.finding("off", "no change on the ports %.0f s after asking for the remote" % PRESS_WAIT_S)
    return None


OFF_PATHS = {"standby": off_standby, "shutdown": off_shutdown, "remote": off_remote}


def confirm_off(s, t_off):
    """Two silent contacts CONFIRM_SILENCE_S apart, after OFF_MIN_HOLD_S, within OFF_WINDOW_S; the time, or None."""
    silent = []
    while s.now() - t_off < OFF_WINDOW_S:
        tick = s.now()
        if answered(probe_pjlink(s)):
            silent = []
        else:
            silent.append(s.now())
            if s.now() - t_off >= OFF_MIN_HOLD_S and len(silent) >= 2 and silent[-1] - silent[0] >= CONFIRM_SILENCE_S:
                return s.now()
        s.wait_until(tick + POLL_TRANSITION_S)
    return None


def wake(s, window=WAKE_WINDOW_S, *, boot=None, until="both"):
    """A Wake-on-LAN burst, then a round every WOL_REPEAT_S until a TCP port answers or the window ends; then the
    ports are timed until both answered. Seconds from the first packet to ping, 4660 and 4352. `until` says when
    the wait ends: "both" (the two ports have answered, or ALL_ANSWER_S after the first), "first" (either port
    has) or "pjlink_reply" (PJLink has answered a line: the moment an earliest-set cycle starts). With a `boot`
    the first packet, the first contact (of either port) and every INPT ? read are kept in it."""
    t0 = s.now()
    first = {"ping": None, "k01": None, "pjlink": None}
    absolute = {"k01": None, "pjlink": None}
    last_round = None
    for i in range(WOL_BURST):
        if i:
            s.wait(WOL_BURST_GAP_S)
        s.wol_round()
        last_round = s.now()
    if boot is not None:
        boot["t_wake"] = round(t0, 3)
    limit = t0 + window
    while s.now() < limit:
        tick = s.now()
        if first["ping"] is None and not s.target.fake:
            if isinstance(s.ping(0.5), float):
                first["ping"] = round(s.now() - t0, 1)
        if first["k01"] is None and s.step.k01_probe and s.k01_probe(1.0) == "accepted":
            first["k01"] = round(s.now() - t0, 1)
            absolute["k01"] = s.now()
        if first["pjlink"] is None:
            rec = probe_pjlink(s, connect_s=1.0)
            if boot is not None:
                note_read(s, boot, "inpt", rec, tick)
            if rec.get("outcome") == "replied" if until == "pjlink_reply" else answered(rec):
                first["pjlink"] = round(s.now() - t0, 1)
                absolute["pjlink"] = s.now()
        tcp = first["k01"] is not None or first["pjlink"] is not None
        if until == "first" and tcp:
            break
        if until == "pjlink_reply" and first["pjlink"] is not None:
            break
        if first["pjlink"] is not None and (first["k01"] is not None or not s.step.k01_probe):
            break
        if tcp:
            limit = min(limit, t0 + max(first["k01"] or 0, first["pjlink"] or 0) + ALL_ANSWER_S)
        elif s.now() - last_round >= WOL_REPEAT_S:
            s.wol_round()
            last_round = s.now()
        s.wait_until(tick + POLL_TRANSITION_S)
    woke = first["k01"] is not None or first["pjlink"] is not None
    if not woke:
        s.woke_failed = True
    if boot is not None:
        seen = [(v, k) for k, v in absolute.items() if v is not None]
        if seen:
            boot["t_contact"], boot["contact"] = round(min(seen)[0], 3), min(seen)[1]
        boot["first"] = dict(first)
    s.finding("wake", {"answered": woke, "seconds_to": first})
    return woke


def ready(s, boot=None):
    """The driver's rule (b), as the restore needs it after a wake: PJLink answers, then BOOT_SETTLE_S counted from
    that first contact, with INPT ? read every POLL_TRANSITION_S meanwhile, as the driver does while a projector
    boots (power-timing §4.4). The reads also give rule (a)'s moment: the second consecutive answer 31 to 34
    (TVAPP_CONFIRMS), recorded as the finding "ready" (evidence_s, from the contact). True when PJLink answered."""
    boot = boot if boot is not None else new_boot("ready", "ready")
    t = wait_for_answer(s, ALL_ANSWER_S, boot=boot)
    if t is None:
        return False
    boot["t_contact"], boot["contact"] = round(t, 3), "pjlink"
    settled = t + BOOT_SETTLE_S
    while s.now() < settled:
        tick = s.now()
        timed_read(s, boot, "inpt")
        s.wait_until(min(tick + POLL_TRANSITION_S, settled))
    figs = figures(boot)
    s.finding("ready", {"settle_s": BOOT_SETTLE_S, "evidence_s": figs["E_s"], "first_input_s": figs["first_input_s"]})
    return True


def matrix(s, t_off):
    """H7: every MATRIX_EVERY_S for MATRIX_S after the off, ping, a 4352 exchange (%1INPT ?) and a 4660 connect."""
    rows = []
    while s.now() - t_off < MATRIX_S:
        tick = s.now()
        row = {"t_s": round(tick - t_off, 1), "ping": s.ping(PING_S)}
        rec = probe_pjlink(s)
        row["pjlink"] = rec.get("outcome") if answered(rec) else rec.get("connect")
        row["k01"] = s.k01_probe()
        rows.append(row)
        s.event("matrix", **row)
        s.wait_until(tick + MATRIX_EVERY_S)
    summary = {"rows": len(rows)}
    for channel in ("ping", "pjlink", "k01"):
        ok = [r["t_s"] for r in rows if _ok(channel, r[channel])]
        gone = [r["t_s"] for r in rows if not _ok(channel, r[channel])]
        summary[channel] = {
            "answering_until_s": max(ok) if ok else None,
            "first_silent_s": min(gone) if gone else None,
            "answers_after_silence_s": [t for t in ok if gone and t > min(gone)],
        }
    late = [r["t_s"] for r in rows if r["t_s"] >= 10 and (_ok("pjlink", r["pjlink"]) or _ok("k01", r["k01"]))]
    summary["h7a_ports_answering_after_10_s"] = late
    s.finding("matrix", summary)
    if late:
        s.owner("the ports answered %.0f s or more after the off (H7a): was the screen dark then?" % min(late))
    return rows


def _ok(channel, value):
    if channel == "ping":
        return isinstance(value, float)
    if channel == "pjlink":
        return value not in NOT_ANSWERING and not str(value).startswith("error")
    return value == "accepted"


def still_answering(s):
    return answered(probe_pjlink(s))


def back_on(s, boot=None):
    """After an off: wake, or (when the wake fails) the owner's remote; then ready. True when the projector
    answers again. With a `boot` (C8 to C10) the wake ends at the first contact of either port and PTH2's timeline
    (INPT ?, AVMT ?, IRES ? when allowed, from that contact for TIMELINE_S, the owner's marks in it) takes the place
    of ready(): the answer is True when PJLink replied during it."""
    if s.step.wol and not s.woke_failed:
        woke = wake(s, boot=boot, until="first" if boot is not None else "both")
    else:
        woke = False
    if not woke:
        s.owner("the projector did not wake over the network: switch it on with its remote now")
        t = wait_for_answer(s, OWNER_WAIT_S, boot=boot)
        if t is None:
            return False
        if boot is not None:
            boot["t_contact"], boot["contact"] = round(t, 3), "owner"
    if boot is not None:
        timeline(s, boot, probes=True)
        up = any(r["what"] == "inpt" and r["outcome"] == "replied" for r in boot["reads"])
        if up:
            s.plan.power_on = False
        return up
    if not ready(s):
        return False
    s.plan.power_on = False
    return True


# --- one boot, as PTH2 records it: reads, sets, the revert watch, the owner's marks, the figures --------------------

READ_LINES = types.MappingProxyType({"inpt": "inpt_q", "avmt": "avmt_q", "ires": "ires_q"})
MARK_LABELS = ("picture visible", "laser lit")


def new_boot(label, kind):
    """The record of one boot (all times are Session.now() seconds, the clock of the transcript). `reads` holds
    every INPT, AVMT and IRES read with its start, its end (`t`), its outcome and its answer; `sets` every set of
    an earliest-set cycle (written or not); `watch` the revert watch's reads after the landing."""
    return {
        "label": label,
        "kind": kind,
        "t_wake": None,  # the first Wake-on-LAN packet (None when the owner's remote switched it on)
        "t_contact": None,  # the first contact of either port: what L and E are counted from (V41)
        "contact": None,  # which: k01, pjlink or owner
        "first": {},  # seconds from the first packet to the first answer of ping, 4660 and 4352
        "reads": [],
        "sets": [],
        "landing": None,
        "watch": [],
        "ires_other": None,
        "input_back": None,
        "marks": {},
    }


def note_read(s, boot, what, rec, t_start, due=None):
    """Keep one read in the boot: when it started and ended, how it ended and what it answered, and (a read of a
    schedule) the time it was due."""
    entry = {"what": what, "t_start": round(t_start, 3), "t": round(s.now(), 3), "outcome": rec.get("outcome")}
    if due is not None:
        entry["due"] = round(due, 3)
    answer = None
    if rec.get("outcome") == "replied":
        answer = {"inpt": parse_input, "avmt": parse_avmt, "ires": parse_ires}[what](rec)
    entry["answer"] = answer
    boot["reads"].append(entry)
    return entry


def timed_read(s, boot, what, due=None):
    t_start = s.now()
    return note_read(s, boot, what, s.pjlink(READ_LINES[what]), t_start, due)


def late_ports(s, boot):
    """C8 to C10 go on timing the ports that had not answered at the first contact (H7: a ping and a 4660
    connect-and-close, no byte sent). True once there is nothing left to time."""
    first = boot.setdefault("first", {})
    base = boot["t_wake"] if boot["t_wake"] is not None else boot["t_contact"]
    ping_done = s.target.fake or first.get("ping") is not None
    if not ping_done and isinstance(s.ping(0.5), float):
        first["ping"] = round(s.now() - base, 1)
        ping_done = True
    k01_done = not s.step.k01_probe or first.get("k01") is not None
    if not k01_done and s.k01_probe(1.0) == "accepted":
        first["k01"] = round(s.now() - base, 1)
        k01_done = True
    return ping_done and k01_done


def _grid(first, period, end):
    """first, first + period, ... up to end (inclusive)."""
    out, k = [], 0
    while first + k * period <= end + 1e-9:
        out.append(round(first + k * period, 6))
        k += 1
    return out


def timeline_plan(t0, duration=TIMELINE_S, *, ires=False, ports=False):
    """PTH2's schedule, on the contact's clock (Session.now() seconds): {kind: [the times it is due]}. INPT ? every
    TIMELINE_INPT_EVERY_S from the second tick (the contact read is the first sample), AVMT ? every
    TIMELINE_AVMT_EVERY_S from the contact, IRES ? every TIMELINE_IRES_EVERY_S from the contact when PTH1 allowed
    it, and (C8 to C10, `ports`) the ports not yet answering every MATRIX_EVERY_S, H7's own cadence."""
    end = t0 + duration
    plan = {
        "inpt": _grid(t0 + TIMELINE_INPT_EVERY_S, TIMELINE_INPT_EVERY_S, end),
        "avmt": _grid(t0, TIMELINE_AVMT_EVERY_S, end),
    }
    if ires:
        plan["ires"] = _grid(t0, TIMELINE_IRES_EVERY_S, end)
    if ports:
        plan["ports"] = _grid(t0 + MATRIX_EVERY_S, MATRIX_EVERY_S, end)
    return plan


def timeline(s, boot, *, duration=TIMELINE_S, probes=False):
    """PTH2's timeline from the boot's first contact, for `duration` (timeline_plan): INPT ? every
    TIMELINE_INPT_EVERY_S, AVMT ? every TIMELINE_AVMT_EVERY_S and, when PTH1 found it harmless, IRES ? every
    TIMELINE_IRES_EVERY_S: nothing else on PJLink. With `probes` (C8 to C10) the ports that had not answered at the
    contact are also timed, on H7's 5 s cadence until each has answered: a ping and a connect-and-close on 4660,
    neither of which sends a byte (§11.5 lists the three PJLink reads; these two are H7's port timing, which the
    contract's "nothing else" does not mention). Scheduled on the contact's clock, not on the end of the last read:
    a read that ran long skips the ticks it covered, and each read records the tick it was due at (`due`). Returns
    the boot."""
    t0 = boot["t_contact"]
    if t0 is None:
        return boot
    pending = {kind: list(dues) for kind, dues in timeline_plan(t0, duration, ires=s.ires_ok, ports=probes).items()}
    while pending:
        kind = min(pending, key=lambda name: pending[name][0])
        due = pending[kind].pop(0)
        s.wait_until(due)
        if kind == "ports":
            if late_ports(s, boot):
                pending[kind] = []
        else:
            timed_read(s, boot, kind, due=due)
        while pending[kind] and pending[kind][0] < s.now() - 0.001:
            pending[kind].pop(0)
        if not pending[kind]:
            del pending[kind]
    return boot


def eager_sets(s, boot, orig):
    """An earliest-set cycle, from the first PJLink reply of a boot (V41, power-timing §10.9): at once %1INPT <the
    other input> (another than the one found first), read back at INPUT_SETTLE_S, and sent again no sooner than
    EAGER_SET_EVERY_S after the previous set while a read disagrees, at most EAGER_SETS_MAX sets and
    INPUT_WINDOW_ON_S from the first. Once a read agrees (the landing), INPT ? every TIMELINE_INPT_EVERY_S for
    HOLD_S (the revert watch), one IRES ? on that no-signal screen if PTH1 allowed it, then %1INPT <found first>
    with its read-back."""
    code = other_input(orig)
    sets = boot["sets"]
    while len(sets) < EAGER_SETS_MAX:
        if sets:
            s.wait_until(sets[-1]["t"] + EAGER_SET_EVERY_S)
            if s.now() - sets[0]["t"] > INPUT_WINDOW_ON_S:
                break
        t_start = s.now()
        rec = s.pjlink("inpt_%s" % code)
        written = bool(rec.get("written"))
        t_set = t_start + rec["t_written_ms"] / 1000.0 if written else s.now()
        entry = {
            "t": round(t_set, 3),
            "t_start": round(t_start, 3),
            "code": code,
            "written": written,
            "outcome": rec.get("outcome"),
        }
        sets.append(entry)
        s.wait(INPUT_SETTLE_S)
        read = timed_read(s, boot, "inpt")
        entry["read"] = {"t": read["t"], "answer": read["answer"]}
        if read["answer"] == code:
            boot["landing"] = {"t": read["t"], "code": code, "set": len(sets) - 1}
            break
    landing = boot["landing"]
    if landing is not None:
        k = 1
        while k * TIMELINE_INPT_EVERY_S <= HOLD_S:
            s.wait_until(landing["t"] + k * TIMELINE_INPT_EVERY_S)
            read = timed_read(s, boot, "inpt")
            boot["watch"].append({"t": read["t"], "answer": read["answer"]})
            k += 1
        if s.ires_ok:
            boot["ires_other"] = timed_read(s, boot, "ires")
    boot["input_back"] = restore_input(s, orig)
    return boot


def figures(boot):
    """The per-boot figures V41's rule and power-timing §7.4 read, in seconds from the first contact (None where
    the boot has none):
      L        the first set whose own read-back agrees (the time the set was written);
      W        from the first set written to the read that agreed (the landing);
      sets     how many sets were written;
      E        the second consecutive INPT ? answer 31 to 34 (TVAPP_CONFIRMS), from any read of the boot, a missing
               answer neither counting nor breaking the run;
      E_pre_set_s, first_input_pre_set_s
               the same streak and the first answer, counted only over the reads that ended before the first set
               was written (all of them when no set was written). In an earliest-set boot E also counts the
               read-backs of the tool's own set and the revert watch, which show the set and not whether the TV app
               was ready, so E is at least L there by construction: **the offline analysis (V41's rule (ii), the
               TVAPP_EVIDENCE decision) must read E_pre_set_s for the earliest-set boots**, and E_s for the
               observation boot and the timelines of C8 to C10, which send no set;
      T        from the set that landed to the read that agreed (the time a switch takes, at the read-back's pace);
      R        True when the revert watch showed an input other than the landed one, False when it showed none,
               None without a landing; revert_s the latest such read, counted from the landing; reverts how many;
      first_input_s  the first INPT answer 31 to 34 of any read."""
    out = {
        "L_s": None,
        "W_s": None,
        "sets": 0,
        "E_s": None,
        "E_pre_set_s": None,
        "T_s": None,
        "R": None,
        "revert_s": None,
        "reverts": 0,
        "first_input_s": None,
        "first_input_pre_set_s": None,
        "landed": False,
    }
    t0 = boot.get("t_contact")
    sets = [entry for entry in boot.get("sets", []) if entry.get("written")]
    out["sets"] = len(sets)
    if t0 is None:
        return out
    for entry in sets:
        read = entry.get("read") or {}
        if read.get("answer") is not None and read["answer"] == entry["code"]:
            out["L_s"] = round(entry["t"] - t0, 1)
            break
    t_first_set = sets[0]["t"] if sets else None
    streak = pre_streak = 0
    for read in boot.get("reads", []):
        answer = read.get("answer")
        if read.get("what") != "inpt" or answer is None:
            continue
        pre = t_first_set is None or read["t"] < t_first_set
        if answer in INPUT_CODES:
            streak += 1
            if out["first_input_s"] is None:
                out["first_input_s"] = round(read["t"] - t0, 1)
            if streak >= TVAPP_CONFIRMS and out["E_s"] is None:
                out["E_s"] = round(read["t"] - t0, 1)
            if pre:
                pre_streak += 1
                if out["first_input_pre_set_s"] is None:
                    out["first_input_pre_set_s"] = round(read["t"] - t0, 1)
                if pre_streak >= TVAPP_CONFIRMS and out["E_pre_set_s"] is None:
                    out["E_pre_set_s"] = round(read["t"] - t0, 1)
        else:
            streak = 0
            if pre:
                pre_streak = 0
    landing = boot.get("landing")
    if landing is not None and sets:
        out["landed"] = True
        out["W_s"] = round(landing["t"] - sets[0]["t"], 1)
        landed_set = boot["sets"][landing["set"]]
        out["T_s"] = round(landing["t"] - landed_set["t"], 1)
        reverts = [w for w in boot.get("watch", []) if w.get("answer") is not None and w["answer"] != landing["code"]]
        out["R"] = bool(reverts)
        out["reverts"] = len(reverts)
        if reverts:
            out["revert_s"] = round(max(w["t"] for w in reverts) - landing["t"], 1)
    return out


# --- the scripts -------------------------------------------------------------------------------------------------


def run_b1(s):
    """H4, first half (the stock device armed): ten %1POWR ? exchanges, each start at least 30 s after the one
    before, each waiting up to 35 s for its greeting; records the greeting times and replies."""
    rows = []
    start = s.now()
    for i in range(10):
        s.wait_until(start + 30.0 * i)
        rec = s.pjlink("powr_q", greeting_s=GREETING_HELD_S)
        rows.append({"t_s": round(s.now(), 1), "greeting_ms": rec.get("t_greeting_ms"), "outcome": rec.get("outcome")})
    s.finding("greetings", rows)


def run_b2(s):
    """K11 (after WS cleared the stock device's address): three %1POWR ? exchanges a minute apart, greeting times."""
    rows = []
    start = s.now()
    for i in range(3):
        s.wait_until(start + 60.0 * i)
        rec = s.pjlink("powr_q", greeting_s=GREETING_HELD_S)
        rows.append({"t_s": round(s.now(), 1), "greeting_ms": rec.get("t_greeting_ms"), "outcome": rec.get("outcome")})
    s.finding("greetings", rows)


def run_b3(s):
    """H2: one %1POWR ? exchange, the VM's neighbour (ARP) entry for the address, one broadcast %2SRCH with UDP 4352
    listened to for 3 s; the MACs compared. H3: one unicast %2SRCH from an ephemeral port, 3 s listened to on both
    sockets; then the owner reads the PJLink remote IP field and H18's items (reading only). H21: five 4660
    connect-and-close cycles 1 s apart; one connection watched 2 s, ZZZZZZZZ + CR on it, watched 2 s, still open?;
    one connection kept idle 300 s, ZZZZZZZZ + CR on it, watched 2 s, still open?; closed."""
    rec = s.pjlink("powr_q")
    arp = s.neighbour_mac()
    with s.listening() as capture:
        s.search(capture, broadcast=True)
        s.wait(3.0)
        broadcast_replies = list(capture.items)
    with s.listening() as capture:
        s.search(capture, broadcast=False)
        s.wait(3.0)
        unicast_replies = list(capture.items)
    own = esc(DATAGRAMS["srch"].line)
    macs = sorted({m.lower() for r in broadcast_replies if r["data"] != own for m in MAC_FIND_RE.findall(r["data"])})
    s.finding(
        "h2",
        {
            "exchange": rec.get("outcome"),
            "neighbour_mac": arp,
            "search_macs": macs,
            "mac_given": s.target.mac,
            "agree": bool(arp) and arp in macs and (s.target.mac is None or s.target.mac.lower() == arp),
        },
    )
    s.finding("h3", {"replies": unicast_replies})
    s.owner(
        "read, without changing anything: the PJLink remote IP field (still the controller?), and for H18 Default "
        "Source, the sleep timer, USB and HDMI auto-detection, CEC Enable, any power-mode or fast-boot item, WOL, "
        "System Version; and, on the receiver, the HDMI output set for ARC or eARC and what it calls its connection "
        "(K20, nothing changed)"
    )
    cycles = []
    for i in range(5):
        if i:
            s.wait(1.0)
        cycles.append(s.k01_probe(CONNECT_S))
    s.finding("h21_cycles", cycles)
    for label, idle in (("c13", 2.0), ("h21_idle", 300.0)):
        link = s.k01_open()
        if link is None:
            s.finding(label, "4660 does not accept")
            continue
        try:
            before = link.watch(idle)
            rec = link.send("unmatched") if link.open else {"outcome": "closed before the line"}
            s.finding(
                label,
                {
                    "bytes_while_idle": esc(before),
                    "after_line": rec.get("outcome"),
                    "still_open": link.open,
                    "end": link.end,
                },
            )
        finally:
            link.close()


def run_c1(s):
    """FP G1: %2RCNC 7 (settings opens), 3 s, %1RCNC 5 (back, class digit 1), 2 s, %2RCNC 9 (ERR2); reply bytes and
    times. Restore: the back key if it was not written, then the input found first, confirmed by %1INPT ?."""
    orig = prelude(s)
    s.plan.keys.append(("pjlink", "rcnc_back"))
    s.pjlink("rcnc_settings", reply_s=REPLY_S)
    s.wait(3.0, "settings should be open")
    s.pjlink("rcnc_back")
    s.wait(2.0)
    s.pjlink("rcnc_err2")
    s.wait(1.0)
    s.finding("input_after", read_input(s))
    return orig


def run_c2(s):
    """FP G6 on one 4660 connection: k01sU008 (settings, ACK), 2 s; U008 and U007 in one write (nothing expected,
    2 s); k01sU then 008 + CR 0.2 s later (nothing expected, 2 s); k01sU007 (back, ACK). Restore: k01sU007 if it
    was not written, then the input found first."""
    orig = prelude(s)
    link = s.k01_open()
    if link is None:
        raise StepStopped("4660 does not accept: nothing was changed")
    try:
        s.plan.keys.append(("k01", "key_back"))
        first = link.send("key_settings")
        s.wait(2.0, "settings should be open")
        merged = link.send("settings_back_one_write")
        split = link.send("settings_split")
        back = link.send("key_back")
        s.finding(
            "g6",
            {
                "alone": first.get("outcome"),
                "one_write": merged.get("outcome"),
                "split": split.get("outcome"),
                "back": back.get("outcome"),
            },
        )
    finally:
        link.close()
    s.wait(1.0)
    return orig


def run_c3(s):
    """FP G2 and G3: %2RCNC 8 (home), 3 s, %1INPT ? (ERR3 expected), %1INPT <found> with read-back (from the Android
    home); then the same input again, %1INPT <found> and %2INPT <found>, each followed by %1INPT ?. Restore: the
    input found first."""
    orig = prelude(s)
    s.pjlink("rcnc_home")
    s.wait(3.0, "the home screen should be in front")
    s.finding("g2_home_reads", read_input(s))
    s.finding("g2_back_to_input", set_input(s, orig))
    s.pjlink("inpt_%s" % orig)
    s.wait(2.0)
    first = read_input(s)
    s.pjlink("inpt2_%s" % orig)
    s.wait(2.0)
    s.finding("g3_same_input", {"class_1_then": first, "class_2_then": read_input(s)})
    return orig


def run_c4(s):
    """H15: %2RCNC 8 (home), 3 s, %1INPT ?, %1INPT <found>, %1INPT ? every 0.5 s until it shows (the switch timed),
    then %1INPT <found> again (the owner: any flash?) and %1INPT ?. H23: each other input in turn, about 5 s each
    (the owner reads the source name shown), %1INPT ?, and one %2IRES ? beside it when PTH1 (C0) found the read
    harmless; back to the input found. H24: 4660 k01sB0x4 for another input, 2 s, %1INPT ?, then the 4660 frame of
    the input found, 2 s, %1INPT ?. Restore: the input found first."""
    orig = prelude(s)
    s.pjlink("rcnc_home")
    s.wait(3.0, "the home screen should be in front")
    home = read_input(s)
    s.pjlink("inpt_%s" % orig)
    t_set = s.now()
    shown = None
    while s.now() - t_set < 10.0:
        if read_input(s) == orig:
            shown = round(s.now() - t_set, 1)
            break
        s.wait(0.5)
    s.owner("H15: the same input is selected again now: does the picture flash?")
    s.pjlink("inpt_%s" % orig)
    s.wait(2.0)
    s.finding("h15", {"home_reads": home, "seconds_to_show": shown, "after_repeat": read_input(s)})
    shown_names = {}
    ires_reads = {}
    for code in INPUT_CODES:
        if code == orig:
            continue
        s.pjlink("inpt_%s" % code)
        s.owner("H23: read the source name the projector shows now (input %s)" % code)
        s.wait(5.0)
        shown_names[code] = read_input(s)
        if s.ires_ok:  # PTH1 found it harmless: one IRES ? beside the INPT ? on each no-signal screen
            ires_reads[code] = parse_ires(s.pjlink("ires_q"))
    s.finding("h23_reads", shown_names)
    if ires_reads:
        s.finding("h23_ires", ires_reads)
    s.finding("h23_back", set_input(s, orig))
    link = s.k01_open()
    if link is None:
        s.finding("h24", "4660 does not accept")
        return orig
    try:
        other = other_input(orig)
        a = link.send(K01_INPUT[other])
        s.wait(2.0)
        read_other = read_input(s)
        b = link.send(K01_INPUT[orig])
        s.wait(2.0)
        s.finding(
            "h24",
            {
                "frame_other": a.get("outcome"),
                "reads_other": read_other,
                "frame_back": b.get("outcome"),
                "reads_back": read_input(s),
            },
        )
    finally:
        link.close()
    return orig


def run_c5(s):
    """FP G4: %1AVMT 11, 1 s, %1AVMT ?, 4 s, %1AVMT 10, %1AVMT ?; then %1AVMT 11, %1INPT <another input> (a source
    change while blanked), 3 s, %1AVMT ? (the owner: dark, or the other input's screen?), %1INPT <found> with
    read-back, %1AVMT 10, %1AVMT ?. Restore: %1AVMT 10 (confirmed by %1AVMT ?), the input found first."""
    orig = prelude(s)
    s.plan.laser = True
    s.pjlink("avmt_off")
    s.wait(1.0)
    first = parse_avmt(s.pjlink("avmt_q"))
    s.wait(4.0, "dark")
    s.pjlink("avmt_on")
    on = parse_avmt(s.pjlink("avmt_q"))
    s.plan.laser = True
    s.pjlink("avmt_off")
    s.wait(1.0)
    s.pjlink("inpt_%s" % other_input(orig))
    s.wait(3.0)
    during = parse_avmt(s.pjlink("avmt_q"))
    s.owner("G4: is the picture still dark after the source change, or lit?")
    s.wait(2.0)
    back = set_input(s, orig)
    s.pjlink("avmt_on")
    last = parse_avmt(s.pjlink("avmt_q"))
    s.plan.laser = last != "10"
    s.finding("g4", {"blanked_reads": first, "unblanked_reads": on, "after_source_change": during, "end": last})
    s.finding("g4_input_back", back)
    return orig


def run_c7(s):
    """H9: one Wake-on-LAN burst (three rounds 0.5 s apart) while the projector is on; %1INPT ? before, then every
    2 s for 10 s: does anything change? Restore: the input found first."""
    orig = prelude(s)
    for i in range(WOL_BURST):
        if i:
            s.wait(WOL_BURST_GAP_S)
        s.wol_round()
    reads = []
    for _ in range(5):
        s.wait(2.0)
        reads.append(read_input(s))
    s.finding("h9_reads", reads)
    return orig


def _marks_ready(s):
    """Arm and announce the owner's two marks for the boot that starts now (a console is needed; without one the
    marks are None and the transcript says so)."""
    s.reset_marks()
    for label in MARK_LABELS:
        s.owner_mark(label)


def _end_boot(s, boot):
    """The boot's marks, its record and its figures, in the transcript."""
    boot["marks"] = s.collect_marks(MARK_LABELS)
    figs = figures(boot)
    s.finding("boot_%s" % boot["label"], boot)
    s.finding("figures_%s" % boot["label"], figs)
    return figs


def _h7(s, path):
    orig = prelude(s)
    t_off = OFF_PATHS[path](s)
    if t_off is None:
        return orig
    s.finding("off_sent_or_seen_at_s", round(t_off, 1))
    matrix(s, t_off)
    if still_answering(s):
        s.finding("h7", "the projector answers %.0f s after the off: no wake sent, no second off" % MATRIX_S)
        s.plan.power_on = False
        return orig
    boot = new_boot("h7_%s" % path, "observation")
    _marks_ready(s)
    up = back_on(s, boot)
    _end_boot(s, boot)
    if up:
        s.owner("is there a picture, and is it the receiver's input?")
    return orig


def run_c8(s):
    """H7 (a): the owner presses the remote's power key (PJLink polled every 2 s until it stops answering, at most
    120 s); then for 180 s every 5 s: ping, one %1INPT ? exchange, one 4660 connect; then a Wake-on-LAN burst and a
    round every 2 s until a port answers (at most 180 s); then PTH2's timeline from the first contact, 60 s: %1INPT ?
    every 2 s, %1AVMT ? every 10 s, %2IRES ? every 5 s when PTH1 (C0) found it harmless, nothing else on PJLink; in
    addition, and not in the contract's list of three reads, H7's port timing: every 5 s until each has answered, a
    ping and a connect-and-close on 4660 (no byte sent). The owner's marks (p: picture visible, l: laser lit) are
    stamped. When the wake fails, the owner's remote. Restore: the wake (or the remote), the input found first."""
    return _h7(s, "remote")


def run_c9(s):
    """H7 (b): 4660 opened, a fresh %1INPT ?, then k01s`000 (Power_Off) once; then as C8 (180 s of ping, 4352 and
    4660 every 5 s; the wake, PTH2's timeline with H7's port timing as in C8, and its marks). Never a second
    Power_Off: an off that does not land is reported. Restore: the wake (or the remote), the input found first."""
    return _h7(s, "standby")


def run_c10(s):
    """H7 (c): a fresh %1INPT ?, then %1POWR 0 (full shutdown) once; then as C8, with PTH2's timeline (and H7's port
    timing) and the owner's marks. When the wake fails within 180 s, the owner's remote (a cold boot). Restore: the
    wake or the remote, the input found first."""
    return _h7(s, "shutdown")


def _gap(s, spec):
    """The seconds of a standby gap: a number, "random" (between the first two of STANDBY_GAP_S, S3) or None (the
    observation cycle's own random gap, OBSERVATION_GAP_S)."""
    if spec is None:
        return round(s.rng.uniform(*OBSERVATION_GAP_S), 1)
    if spec == "random":
        return round(s.rng.uniform(*STANDBY_GAP_S), 1)
    return float(spec)


def cycle_boot(s, orig, label, kind, standby, off, owner_fallback=False):
    """One off-and-wake cycle of PTH2's sample (V41). A random gap (OBSERVATION_GAP_S), a fresh INPT ? and the off
    chosen (`off`) once, silence confirmed (two silent INPT ? 5 s apart after 5 s, at most 60 s), then `standby`
    seconds in standby counted from the confirmed silence (see _gap), a Wake-on-LAN burst and rounds until a port
    answers; and then, for kind "observation", PTH2's timeline from the first contact (nothing sent but INPT ?, AVMT
    ? and IRES ? when allowed) and %1INPT <found first> if the projector is not on it; for "earliest-set", at the
    first PJLink reply eager_sets(). The owner's marks are asked for as the wake starts. A wake that fails ends
    the cycle, unless `owner_fallback` (C10b, whose off may allow no wake): then the owner is asked to switch the
    projector on with its remote and the cycle goes on from the first answer. Returns the row: its phases timed
    from the command, its boot record and its figures; row["stopped"] when the cycle could not finish (an off that
    did not land is never repeated)."""
    row = {"cycle": label, "kind": kind, "gap_before_off_s": _gap(s, None)}
    s.wait(row["gap_before_off_s"])
    t_cmd = s.now()
    t_off = OFF_PATHS[off](s)
    if t_off is None:
        row.update(off="not sent", stopped=True)
        return row
    t_silent = confirm_off(s, t_off)
    if t_silent is None:
        row.update(off="still answering %.0f s after the off: not repeated" % OFF_WINDOW_S, stopped=True)
        return row
    row["off_to_silence_s"] = round(t_silent - t_cmd, 1)
    row["silent_at_s"] = round(t_silent, 3)
    row["standby_gap_s"] = _gap(s, standby)
    s.wait(row["standby_gap_s"])
    boot = new_boot(label, kind)
    _marks_ready(s)
    t_wake = s.now()
    row["wake_at_s"] = round(t_wake, 3)
    eager = kind == "earliest-set"
    if not wake(s, boot=boot, until="pjlink_reply" if eager else "first"):
        if not owner_fallback:
            row.update(wake="no answer", stopped=True)
            return row
        row["wake"] = "no answer: the owner's remote"
        s.owner("the projector did not wake over the network: switch it on with its remote now")
        t_answer = wait_for_answer(s, OWNER_WAIT_S, boot=boot)
        if t_answer is None:
            row.update(wake_by_remote="no answer", stopped=True)
            return row
        boot["t_contact"], boot["contact"] = round(t_answer, 3), "owner"
    elif eager and boot["first"].get("pjlink") is None:
        row.update(wake="no PJLink reply", stopped=True)
        return row
    row["wake_to_contact_s"] = round(boot["t_contact"] - t_wake, 1)
    if eager:
        s.plan.power_on = False  # the projector answers: what is left to restore is its input
        eager_sets(s, boot, orig)
    else:
        timeline(s, boot)
        if not any(r["what"] == "inpt" and r["outcome"] == "replied" for r in boot["reads"]):
            row.update(ready="no answer", stopped=True)
            _end_boot(s, boot)
            return row
        s.plan.power_on = False
        boot["input_back"] = restore_input(s, orig)
    row["input"] = boot["input_back"]
    row["figures"] = _end_boot(s, boot)
    row["ready_to_input_s"] = round(s.now() - t_wake, 1)
    return row


def run_c10b(s):
    """PTH2's cold earliest-set boot (S4, V41): a fresh %1INPT ?, %1POWR 0 once, silence confirmed, a random standby
    gap, a Wake-on-LAN burst and rounds until PJLink replies (the owner's remote when the wake fails) and at that
    first reply %1INPT <another input> at once, read back at +2 s, repeated no sooner than 5 s after the previous
    set while a read disagrees (at most 10 sets, 60 s from the first); once it reads back INPT ? every 2 s for 15 s
    (the revert watch) and one %2IRES ? on that screen when PTH1 allowed it; then %1INPT <found first> with its
    read-back; the owner's marks. Figures L, the sets, E, W, T, R. Restore: the projector on, the input found first."""
    orig = prelude(s)
    row = cycle_boot(s, orig, "S4", "earliest-set", None, "shutdown", owner_fallback=True)
    s.finding("pth2_s4", row)
    return orig


def run_c13(s):
    """H25 with PTH2, the dress rehearsal, four cycles (V41; the off by --off, standby or shutdown, once each, never
    repeated): 1 an observation (random gaps; from the first contact PTH2's timeline, 60 s of %1INPT ? every 2 s,
    %1AVMT ? every 10 s, %2IRES ? every 5 s when PTH1 allowed it, nothing else), then 2a, 2b and 2c, the earliest
    switch after 31 s, 5 min and a random gap between the two in standby: at the first PJLink reply %1INPT <another
    input> at once, read back at +2 s, repeated no sooner than 5 s after the previous set while a read disagrees (at
    most 10 sets), the revert watch (INPT ? every 2 s for 15 s), one %2IRES ? on that screen when allowed, then
    %1INPT <found first> with its read-back. The owner's marks (p, l) in every cycle. Per boot the figures L, the
    sets sent, E, W, T and R. An off that does not land ends the step. Restore: the projector on, the input found
    first."""
    orig = prelude(s)
    cycles = []
    for number, (label, kind, standby) in enumerate(CYCLES):
        row = cycle_boot(s, orig, label, kind, standby, s.options["off"])
        cycles.append(row)
        if row.get("stopped"):
            break
        if number < len(CYCLES) - 1:
            s.new_cycle()
    s.finding("h25", cycles)
    s.finding("pth2_figures", {row["cycle"]: row.get("figures") for row in cycles})
    return orig


def run_c11(s):
    """H16: %1AVMT 11, %1AVMT ?, the off chosen with --off (standby, shutdown or remote), silence confirmed (at most
    60 s), a wake, ready, %1AVMT ? and the owner's look (lit or dark?), 5 s, %1AVMT 10, %1AVMT ?. Restore: %1AVMT 10,
    the projector on, the input found first."""
    orig = prelude(s)
    s.plan.laser = True
    s.pjlink("avmt_off")
    before = parse_avmt(s.pjlink("avmt_q"))
    t_off = OFF_PATHS[s.options["off"]](s)
    if t_off is None or confirm_off(s, t_off) is None:
        s.finding("h16", "the off did not land within %.0f s: not repeated" % OFF_WINDOW_S)
        return orig
    if not back_on(s):
        return orig
    after = parse_avmt(s.pjlink("avmt_q"))
    s.owner("H16: is the picture lit or dark now?")
    s.wait(5.0)
    s.pjlink("avmt_on")
    last = parse_avmt(s.pjlink("avmt_q"))
    s.plan.laser = last != "10"
    s.finding("h16", {"stored_before_off": before, "stored_after_wake": after, "end": last})
    return orig


def run_c12(s):
    """FP G7 (the owner has pointed the projector's PJLink remote IP at this VM): UDP 4352 captured on the VM for
    the whole step; the off chosen with --off, silence confirmed, a wake, ready, one input change (another input,
    3 s, back with read-back), 5 s more. Restore: the projector on, the input found first; the owner sets the remote
    IP back to the controller."""
    orig = prelude(s)
    s.plan.owner_after.append("set the projector's PJLink remote IP back to the controller's address")
    with s.listening() as capture:
        t_off = OFF_PATHS[s.options["off"]](s)
        if t_off is None or confirm_off(s, t_off) is None:
            s.finding("g7", "the off did not land within %.0f s: not repeated" % OFF_WINDOW_S)
            return orig
        if not back_on(s):
            return orig
        s.pjlink("inpt_%s" % other_input(orig))
        s.wait(3.0)
        s.finding("g7_input_back", set_input(s, orig))
        s.wait(5.0)
        s.finding("g7_datagrams", list(capture.items))
    return orig


def pth3_origin(s, label, t_prompt):
    """The origin of one of PTH3's clocks, once it is known: (the owner's stamp of the mark `label`, "mark") when he
    pressed its key; (t_prompt, why) when there is no console (nothing can be pressed) or no key came within
    PTH3_MARK_WAIT_S of the prompt; (None, None) while the key is still waited for. The relay between this tool and
    the owner can take half a minute, so the minute away and the 30 s without the input count from what he did,
    not from what the tool printed."""
    stamp = s.owner_mark(label)
    if stamp is not None:
        return stamp, "mark"
    if s.console is None:
        return t_prompt, "prompt (no console)"
    if s.now() - t_prompt >= PTH3_MARK_WAIT_S:
        return t_prompt, "prompt (no key within %d s)" % PTH3_MARK_WAIT_S
    return None, None


def run_c13b(s):
    """PTH3 (required): the receiver's output away from the projector for a minute and back (the owner, or Windows
    through Composer, switches it; this tool never does). %1INPT ? and, when PTH1 (C0) found it harmless, %2IRES ?
    once; then the prompt to switch the output away, with the same reads every 10 s from the prompt. The minute is
    counted from the owner's key `a` (output away), the 30 s without the input from his key `b` (output back); a
    clock falls back to the prompt's own time only when there is no console or no key arrives within
    PTH3_MARK_WAIT_S, and the finding says which clock was used. After the minute the prompt to switch the output
    back, and the same reads every 2 s from that prompt: at least 20 s after the output's return and until INPT ?
    shows the input found first, at most 30 s; if the input is not shown by then, the one re-select %1INPT <found
    first> (never another), and the same reads every 2 s for 20 s more. The owner reads the on-screen no-signal text
    at the prompt and presses p when the picture is visible. Restore: the receiver's output back (the owner), the
    input found first."""
    orig = prelude(s)
    s.plan.owner_after.append("make sure the receiver's output is back on the projector")
    boot = new_boot("pth3", "pth3")
    boot["t_contact"] = round(s.now(), 3)
    boot["contact"] = "found"
    s.reset_marks()
    for label in ("output away", "output back", "picture visible"):
        s.owner_mark(label)
    reads = []  # (start, end, answer) of every INPT ? read, for the readings counted from a stamp

    def sample(due=None):
        t_start = s.now()
        read = timed_read(s, boot, "inpt", due=due)
        reads.append((t_start, read["t"], read["answer"]))
        if s.ires_ok:
            timed_read(s, boot, "ires", due=due)
        return read["answer"]

    def every(next_read, period):
        """The next due time on the prompt's grid after a read: a read that ran long skips the ticks it covered."""
        next_read += period
        while next_read < s.now() - 0.001:
            next_read += period
        return next_read

    sample()
    s.owner(
        "PTH3: switch the receiver's output AWAY from the projector now, for one minute, and read the no-signal "
        "text the projector shows (press a when it is away)"
    )
    t_prompt = s.now()
    phases = {"away_prompt_s": round(t_prompt, 3)}
    clock = {}
    next_read = t_prompt
    origin = None
    while True:
        if origin is None:
            origin, clock["away"] = pth3_origin(s, "output away", t_prompt)
        if origin is not None and s.now() >= origin + PTH3_AWAY_S:
            break
        if s.now() >= next_read:
            sample(due=next_read)
            next_read = every(next_read, PTH3_AWAY_EVERY_S)
        s.wait(PTH3_POLL_S)
    phases["away_s"] = round(origin, 3)
    s.owner("PTH3: switch the receiver's output BACK to the projector now (press b when it is back)")
    t_prompt = s.now()
    phases["back_prompt_s"] = round(t_prompt, 3)
    next_read = t_prompt
    origin = None
    shown = reselect = None
    while True:
        if origin is None:
            origin, clock["back"] = pth3_origin(s, "output back", t_prompt)
        if origin is not None:
            if shown is None:
                came = next(((end, a) for start, end, a in reads if start >= origin and a == orig), None)
                if came is not None:
                    shown = round(came[0] - origin, 1)
            if shown is not None and s.now() >= origin + PTH3_BACK_S:
                break
            if shown is None and s.now() - origin >= PTH3_RECOVERY_MAX_S:
                break
        if s.now() >= next_read:
            sample(due=next_read)
            next_read = every(next_read, PTH3_RECOVERY_EVERY_S)
        s.wait(PTH3_POLL_S)
    phases["back_s"] = round(origin, 3)
    if shown is None:
        phases["reselect_s"] = round(s.now(), 3)
        s.pjlink("inpt_%s" % orig)  # the only re-select of the step, 30 s after the output's return
        reselect = {"t": round(s.now(), 3), "sent": True}
        t_after = s.now()
        next_read = t_after
        while s.now() - t_after < PTH3_AFTER_RESELECT_S:
            if s.now() >= next_read:
                if sample(due=next_read) == orig and "shown_s" not in reselect:
                    reselect["shown_s"] = round(s.now() - t_after, 1)
                next_read = every(next_read, PTH3_RECOVERY_EVERY_S)
            s.wait(PTH3_POLL_S)
    boot["marks"] = s.collect_marks(("output away", "output back", "picture visible"))
    s.finding(
        "pth3",
        {"phases": phases, "clock": clock, "input_shown_s_after_return": shown, "reselect": reselect},
    )
    s.finding("boot_pth3", boot)
    return orig


def run_c0(s):
    """PTH1 (the first step of part C, the owner watching the screen). First the verdict on file is replaced by "not
    harmless, not finished", so that a C0 that stops or is interrupted leaves no permission behind. Then one %1INPT ?
    (expected 32, HDMI 2; an input other than 31 to 34 in front stops the step, nothing else sent) and the owner is
    asked whether he is at the screen with the picture on HDMI 2: anything but yes (or no answer) is the verdict "not
    harmless" and the step stops with no IRES read made. Then the owner is told the first %2IRES ? read is about to be
    sent, and PTH1_LOOK_S later it is sent once; then he is asked whether it drew anything (a banner, a flash): if it
    did, or he did not answer, or the read did not reply within REPLY_S, the verdict is "not harmless", written to
    ires-verdict.json at once, and the step stops (no further IRES read is made anywhere, rule 9). Otherwise the
    verdict "harmless" is written at once, as a provisional one (`complete` false: no other step may read IRES on it
    yet), and twice more, PTH1_GAP_S apart, %1INPT ? and %2IRES ? (each IRES reply and its time kept, its form by
    parse_ires); the owner is asked whether either later read drew anything and the final verdict is written
    (`complete` true). Changes nothing."""
    reads = []

    def verdict(harmless, why, complete=True):
        record = save_ires_verdict(s.transcript.dir, s.target, harmless, why, reads, complete)
        s.ires = record
        s.finding("ires_verdict", {"harmless": harmless, "complete": complete, "why": why})

    def one(label):
        rec = s.pjlink("ires_q")
        entry = {
            "read": label,
            "outcome": rec.get("outcome"),
            "reply_ms": None if rec.get("t_reply_ms") is None else rec["t_reply_ms"] - rec.get("t_written_ms", 0),
            "ires": parse_ires(rec) if rec.get("outcome") == "replied" else None,
        }
        reads.append(entry)
        return entry

    verdict(False, "PTH1 started and has judged nothing yet", complete=False)
    first = s.pjlink("inpt_q")
    if first.get("outcome") != "replied":
        verdict(False, "the projector does not answer PJLink (%s)" % first.get("outcome"))
        raise StepStopped("the projector does not answer PJLink (%s): no IRES read was made" % first.get("outcome"))
    code = parse_input(first)
    s.finding("input_in_front", code)
    s.finding("input_is_the_expected_32", code == "32")
    if code not in INPUT_CODES:
        verdict(False, "the picture is not an input (%s): PTH1 needs the receiver's picture on HDMI 2" % code)
        raise StepStopped("the projector shows %s, not an input 31 to 34: no IRES read was made" % code)
    watching = s.ask(
        "watching", "PTH1: are you at the screen, with the picture on HDMI 2 in front of you now? y or n",
        parse=parse_yes_no,
    )  # fmt: skip
    if watching is not True:
        verdict(False, "the owner was not at the screen, or did not say so: no IRES read was made")
        raise StepStopped("the owner is not at the screen (or did not answer): no IRES read was made")
    s.owner(
        "PTH1: watch the screen now: in %d s the first %%2IRES ? read is sent. Does it draw a banner or flash "
        "anything?" % PTH1_LOOK_S
    )
    s.announce_ires()
    s.wait(PTH1_LOOK_S)
    entry = one("first")
    drew = s.ask("drew", "PTH1: did that read draw anything on the screen? y or n", parse=parse_yes_no)
    if entry["outcome"] != "replied":
        verdict(False, "the first read did not reply (%s)" % entry["outcome"])
        raise StepStopped("the first IRES read did not reply: no further IRES read is made anywhere")
    if drew is None:
        verdict(False, "the owner did not answer")
        raise StepStopped("the first IRES read was not judged by the owner: no further IRES read is made anywhere")
    if drew:
        verdict(False, "the owner saw the read draw something")
        raise StepStopped("the first IRES read drew something: no further IRES read is made anywhere")
    verdict(True, "the first read drew nothing and replied", complete=False)
    for number in range(PTH1_LATER_READS):
        s.wait(PTH1_GAP_S)
        s.finding("input_beside_read_%d" % (number + 2), read_input(s))
        one("later_%d" % (number + 1))
    drew_later = s.ask(
        "drew_later", "PTH1: did either of the two later reads draw anything? y or n", parse=parse_yes_no
    )
    failed = [r["read"] for r in reads if r["outcome"] != "replied"]
    if failed:
        verdict(False, "a later read failed (%s)" % ", ".join(failed))
    elif drew_later is None:
        verdict(False, "the owner did not answer for the later reads")
    elif drew_later:
        verdict(False, "the owner saw a later read draw something")
    else:
        verdict(True, "all three reads drew nothing and replied")
    s.finding("ires_reads", reads)


def vol_step(s, link, name):
    """One volume step on the kept link, then the pace of a run: VOL_REPEAT_S counted from its acknowledgement.
    Written once whatever the answer: a lost acknowledgement is never a reason to send it again."""
    rec = link.send(name)
    row = {"step": name, "outcome": rec.get("outcome"), "reply": rec.get("reply"), "ack_ms": rec.get("t_reply_ms")}
    s.wait(VOL_REPEAT_S)
    return row


def volume_steps_sent(s):
    return s._writes["vol_up"] + s._writes["vol_down"]


def fix_volume(s):
    """H30's restore: the owner reads the on-screen level, and steps go toward the level he first read (at most
    VOL_FIX_MAX a round, VOL_FIX_ROUNDS rounds) until his readout equals it. The level cannot be read back from
    the projector (08 R1.2: no query reaches it), and that a step stops at an end of the range is ASSUMED (the fake
    contract's own mark; the range 0 to 100 is 08 R1.5), so only his readout says. When he cannot answer, or it
    does not match, the plan stays open and he is told what was sent."""
    plan = s.plan.volume
    level0 = plan["level0"]
    result = {"landed": False, "rounds": 0}
    link = None
    try:
        for number in range(1, VOL_FIX_ROUNDS + 1):
            level = s.ask(
                "volume_fix%d" % number,
                "H30: read the on-screen volume now (it must be back at %d)" % level0,
                parse=parse_level,
            )
            if level is None:
                break
            result.update(rounds=number, owner_level=level)
            if level == level0:
                result["landed"] = True
                s.plan.volume = None
                return result
            name = "vol_up" if level < level0 else "vol_down"
            if link is None or not link.open:
                link = s.k01_open()
                if link is None:
                    result["error"] = "4660 does not accept"
                    break
            for _ in range(min(abs(level0 - level), VOL_FIX_MAX)):
                vol_step(s, link, name)
    finally:
        if link is not None:
            link.close()
    s.owner(
        "the volume is not confirmed back at %d (%d steps up net were sent): use the remote's volume keys until the "
        "on-screen volume reads %d" % (level0, s.vol_net, level0)
    )
    return result


def sound_return(s):
    """H30's last step (V53): with CEC off on the projector and on the receiver, the owner starts a sound on the
    projector's own home screen or in an app and says where it plays. The answers are recorded whatever they are: a
    return that works only with CEC on is a finding for the issue, never something this tool or the session turns
    on (and CEC is only ever read: the owner changes nothing but what he is told)."""
    s.plan.owner_after.append("put CEC back the way it was on the projector and on the receiver")
    cec = {}
    for key, where in (("cec_projector", "the PROJECTOR"), ("cec_receiver", "the RECEIVER")):
        cec[key] = s.ask(
            key,
            "H30 sound return: is CEC (HDMI control) OFF on %s for this step? Set it off if it is not; this tool "
            "never changes it. off or on" % where,
            parse=parse_choice("on", "off"),
        )
    s.owner("H30 sound return: now start a sound on the projector's own home screen or in an app, with its remote")
    plays = s.ask(
        "sound_from",
        "H30 sound return: does that sound play from the receiver, from the projector's speakers or nowhere? "
        "receiver, projector or none",
        parse=parse_choice("receiver", "projector", "none"),
    )
    off = cec["cec_projector"] == "off" and cec["cec_receiver"] == "off"
    s.finding(
        "sound_return",
        {
            "cec_projector": cec["cec_projector"],
            "cec_receiver": cec["cec_receiver"],
            "with_cec_off": off,
            "plays_from": plays,
            "note": "answered with CEC off on both"
            if off
            else "CEC was not off on both (or unanswered): no verdict "
            "on a return without CEC; the session never switches CEC on",
        },
    )


def run_c5a(s):
    """H30, volume (after C5; the owner at the projector). First, before any change: the owner reads the projector's
    CEC setting (`cec=off` to go on; with system audio on, or no answer, nothing is changed and the step stops) and
    the on-screen volume (`volume0`, 0 to 100). Then on one kept 4660 link, starting away from the nearer end:
    k01sP201 (or P200) once, acknowledged k01y, the owner reads the level; the opposite step; five steps and five
    opposite, each VOL_REPEAT_S after the previous acknowledgement, each acknowledgement timed, the owner reading the
    level and the steps he saw after each five and listening on the output in use. When he gives no level after the
    first step or after the five, no further step is sent: the correction starts at once. The level is then
    corrected by steps until the owner's readout equals the first one. Last, when the level is confirmed back (never
    at an unknown level), the sound-return step (V53): CEC off on both, a sound started on the projector's home
    screen, where it plays. Restore: steps until the owner's readout matches the first one, the input found first."""
    orig = prelude(s)
    cec = s.ask(
        "cec",
        "H30 precondition: read the projector's CEC setting: is system audio (CEC audio control) ON or OFF? off, or "
        "on (then nothing is changed)",
        parse=parse_choice("on", "off"),
    )
    if cec != "off":
        s.finding("cec_system_audio", cec)
        raise StepStopped(
            "the projector's CEC system audio is %s: the volume keys could move the receiver's volume. Nothing was "
            "changed; ask the owner" % ("on" if cec == "on" else "not known (no answer)")
        )
    level0 = s.ask("volume0", "H30 precondition: read the on-screen volume now", parse=parse_level)
    if level0 is None:
        raise StepStopped("the owner did not read the on-screen volume: nothing was changed")
    s.finding("owner_start", {"cec_system_audio": cec, "level": level0})
    s.plan.volume = {"level0": level0}
    link = s.k01_open()
    if link is None:
        s.plan.volume = None
        raise StepStopped("4660 does not accept: nothing was changed")
    first = "vol_up" if level0 <= VOL_LEVEL_MAX // 2 else "vol_down"
    back = "vol_down" if first == "vol_up" else "vol_up"
    rows = {"direction": first, "level_after_one": None, "level_after_five": None, "level_after_ten": None}
    try:
        rows["one"] = vol_step(s, link, first)
        rows["level_after_one"] = s.ask(
            "volume1", "H30: read the on-screen volume after ONE step (%s)" % first, parse=parse_level
        )
        if rows["level_after_one"] is None:
            rows["stopped_early"] = "no level read after ONE step: no further step was sent"
        else:
            rows["one_back"] = vol_step(s, link, back)
            rows["five"] = [vol_step(s, link, first) for _ in range(VOL_BURST)]
            rows["level_after_five"] = s.ask(
                "volume5",
                "H30: read the on-screen volume after FIVE steps (%s), and listen on the output the room uses" % first,
                parse=parse_level,
            )
            if rows["level_after_five"] is None:
                rows["stopped_early"] = "no level read after FIVE steps: no further step was sent"
            else:
                rows["five_back"] = [vol_step(s, link, back) for _ in range(VOL_BURST)]
                rows["level_after_ten"] = s.ask(
                    "volume10",
                    "H30: read the on-screen volume after the FIVE opposite steps (%s)" % back,
                    parse=parse_level,
                )
    finally:
        link.close()
    sign = 1 if first == "vol_up" else -1
    for key, level in (("seen_after_five", rows["level_after_five"]), ("seen_net_after_ten", rows["level_after_ten"])):
        rows[key] = None if level is None else sign * (level - level0)  # steps the owner saw move, in the direction
    steps = [rows[k] for k in ("one", "one_back") if k in rows] + rows.get("five", []) + rows.get("five_back", [])
    rows["acknowledged"] = sum(1 for r in steps if r["outcome"] == "replied")
    rows["unacknowledged"] = len(steps) - rows["acknowledged"]
    rows["every_step_acknowledged"] = rows["unacknowledged"] == 0
    s.finding("h30", rows)
    if rows["level_after_ten"] == level0:
        s.plan.volume = None
    else:
        s.finding("h30_fix", fix_volume(s))
    if s.plan.volume is None:
        sound_return(s)
    else:
        s.finding(
            "sound_return", {"skipped": "the volume is not confirmed back: no sound is started at an unknown level"}
        )
    s.finding("input_after", read_input(s))
    return orig


def run_c5b(s):
    """H31, mute (after C5a). %1AVMT ?; %1AVMT 21, %1AVMT ? (expect 21), the owner says whether the sound is muted
    and the picture unchanged; on a kept 4660 link a fresh AVMT ? and k01sU009 once (is it an unmute? are the two one
    mute?), its acknowledgement recorded; %1AVMT 20, %1AVMT ? (expect 20); with the laser blanked first (%1AVMT 11),
    %1AVMT 21: does it leave the picture blanked; %1AVMT 10: is the sound back; once the owner mutes with the
    remote and %1AVMT ? is read. Always ends with an explicit %1AVMT 20 and %1AVMT 10 (also when a step failed:
    the restore sends them) and the owner confirms the sound and the picture. Restore: those two lines, the input
    found first."""
    orig = prelude(s)
    stored = parse_avmt(s.pjlink("avmt_q"))
    out = {"stored_at_start": stored}
    s.plan.mute = True

    def stored_after(line):
        s.pjlink(line)
        return parse_avmt(s.pjlink("avmt_q"))

    out["after_21"] = stored_after("avmt_mute")
    out["owner_21"] = s.ask(
        "h31_muted", "H31: after %1AVMT 21: is the sound muted, and is the picture unchanged?", parse=parse_words
    )
    link = s.k01_open()
    if link is None:
        out["mute_key"] = "4660 does not accept"
    else:
        try:
            s.pjlink("avmt_q")  # a fresh answer, as the toggle needs
            rec = link.send("mute_key")
            out["mute_key"] = {
                "outcome": rec.get("outcome"),
                "reply": rec.get("reply"),
                "ack_ms": rec.get("t_reply_ms"),
            }
        finally:
            link.close()
        out["stored_after_key"] = parse_avmt(s.pjlink("avmt_q"))
        out["owner_key"] = s.ask(
            "h31_key", "H31: after the mute key (k01sU009): is the sound muted or not?", parse=parse_words
        )
    out["after_20"] = stored_after("avmt_unmute")
    s.plan.laser = True
    out["after_11"] = stored_after("avmt_off")
    out["after_11_then_21"] = stored_after("avmt_mute")
    out["owner_blank_mute"] = s.ask(
        "h31_blank", "H31: with the laser blanked (11) and then 21: is the picture dark or lit?", parse=parse_words
    )
    out["after_10"] = stored_after("avmt_on")
    out["owner_10"] = s.ask("h31_unmute10", "H31: after %1AVMT 10: is the sound back?", parse=parse_words)
    s.ask("h31_remote", "H31: press the remote's mute key once now, then say done", parse=parse_words)
    out["stored_after_remote_mute"] = parse_avmt(s.pjlink("avmt_q"))
    out["end"] = end_avmt(s)
    confirmed = out["end"] == "10"
    s.plan.mute = s.plan.laser = not confirmed
    out["owner_end"] = s.ask(
        "h31_end", "H31: after the explicit 20 and 10: is the sound on and the picture lit?", parse=parse_words
    )
    s.finding("h31", out)
    return orig


def end_avmt(s):
    """V52's rule: always end with an explicit %1AVMT 20 and %1AVMT 10 (the unmute only in a step that carries it),
    then read AVMT ?. The stored code read back (10 when it ended well)."""
    if "avmt_unmute" in s.step.lines:
        s.pjlink("avmt_unmute")
    if "avmt_on" in s.step.lines:
        s.pjlink("avmt_on")
    return parse_avmt(s.pjlink("avmt_q"))


def run_c12b(s):
    """AFH1 (optional; the owner at the projector's network menu, the PJLink remote IP pointed at this VM as in C12,
    the live fake stopped, --new-host the static address he will set): UDP 4352 captured on the VM for the whole step.
    (1) the owner sets the static address and takes the cable out for 10 s (presses k when it is back); every 2 s
    %1INPT ? at the old and the new address until the new one answers, then AFH1_AFTER_UP_S more: the VM records
    %2LKUP from the new address, its time after the cable's mark, and whether %2POWR=1 follows. (2) the owner presses
    the projector's remote power key once (standby, polled at the new address); after the silence a Wake-on-LAN
    burst; the datagrams at its boot; a broadcast %2SRCH 30 s and 100 s after the burst, each listened to for 5 s: the
    replies with the address each came from. (3) the owner sets DHCP back and says dhcp_back=done; the projector is
    looked for at both addresses. Restore: the projector on at whichever address answers, the input found first;
    the owner sets DHCP back and checks the remote IP."""
    orig = prelude(s)
    s.plan.owner_after.append(
        "set the projector's network back to DHCP and check that its PJLink remote IP is the controller"
    )
    with s.listening() as capture:
        s.reset_marks()
        s.owner_mark("link back")
        s.owner(
            "AFH1 (1): in the projector's network menu set the static address you gave as --new-host, then take "
            "the Ethernet cable out for 10 s and put it back"
        )
        t_start = s.now()
        timeline_rows = []
        first_new = None
        while s.now() - t_start < AFH1_PART1_MAX_S:
            tick = s.now()
            with s.at("primary"):
                old = probe_pjlink(s, connect_s=1.0)
            with s.at("alt"):
                new = probe_pjlink(s, connect_s=1.0)
            timeline_rows.append({"t_s": round(tick, 1), "old": old.get("outcome"), "new": new.get("outcome")})
            if first_new is None and new.get("outcome") == "replied":
                first_new = s.now()
            if first_new is not None and s.now() - first_new >= AFH1_AFTER_UP_S:
                break
            s.wait_until(tick + POLL_TRANSITION_S)
        link_back = s.collect_marks(("link back",))["link back"]
        datagrams = list(capture.items)
        lkup = [i for i in datagrams if "%2LKUP=" in i["data"]]
        powr = [i["t_s"] for i in datagrams if "%2POWR=1" in i["data"]]
        s.finding(
            "afh1_part1",
            {
                "timeline": timeline_rows,
                "new_address_answered_at_s": None if first_new is None else round(first_new, 1),
                "link_back_mark_s": link_back,
                "lkup": [{"t_s": i["t_s"], "from": i["from"]} for i in lkup],
                "lkup_s_after_link_back": (
                    round(lkup[0]["t_s"] - link_back, 1) if lkup and link_back is not None else None
                ),
                "powr_datagrams_s": powr,
                "powr_after_the_first_lkup": bool(lkup) and any(p >= lkup[0]["t_s"] for p in powr),
            },
        )
        if first_new is None:
            raise StepStopped("the projector did not answer at the new address in %.0f s" % AFH1_PART1_MAX_S)
        s.use_address("alt")
        check_identity(s)
        s.owner("AFH1 (2): the projector is at the new address; the next prompt asks for its remote's power key")
        t_off = off_remote(s)
        if t_off is None or confirm_off(s, t_off) is None:
            raise StepStopped("the projector did not go to standby: the wake was not sent")
        boot = new_boot("afh1", "afh1")
        woke = wake(s, boot=boot, until="first")
        if not woke:
            s.owner("the projector did not wake over the network: switch it on with its remote now")
            t = wait_for_answer(s, OWNER_WAIT_S, boot=boot)
            if t is None:
                raise StepStopped("the projector is not answering at the new address")
            boot["t_contact"], boot["contact"] = round(t, 3), "owner"
        s.plan.power_on = False
        base = boot["t_wake"] if boot["t_wake"] is not None else boot["t_contact"]
        searches = []
        for at in AFH1_SEARCH_AT_S:
            s.wait_until(base + at)
            mark = len(capture.items)
            sent_at = s.now()
            s.search(capture, broadcast=True)
            s.wait(AFH1_SEARCH_LISTEN_S)
            replies = [i for i in capture.items[mark:] if "%2ACKN=" in i["data"]]
            searches.append(
                {
                    "after_s": at,
                    "sent_at_s": round(sent_at, 3),
                    "replies": [{"t_s": r["t_s"], "from": r["from"], "data": r["data"]} for r in replies],
                }
            )
        s.finding(
            "afh1_part2",
            {
                "base_s": round(base, 3),
                "boot_datagrams": [
                    {"t_s": i["t_s"], "from": i["from"], "data": i["data"]}
                    for i in capture.items
                    if base <= i["t_s"] < base + AFH1_SEARCH_AT_S[0]
                ],
                "searches": searches,
            },
        )
        s.owner("AFH1 (3): set the projector's network back to DHCP now")
        s.ask(
            "dhcp_back",
            "AFH1 (3): say done when DHCP is set back, and the PJLink remote IP is the controller",
            parse=parse_words,
        )
        where = None
        t3 = s.now()
        while s.now() - t3 < AFH1_BACK_MAX_S and where is None:
            tick = s.now()
            for which in ("primary", "alt"):
                with s.at(which):
                    if probe_pjlink(s, connect_s=1.0).get("outcome") == "replied":
                        where = which
                        break
            if where is None:
                s.wait_until(tick + POLL_TRANSITION_S)
        if where == "primary":
            s.use_address("primary")
        s.finding("afh1_part3", {"answers_at": where or "neither"})
    return orig


def run_c_end(s):
    """C-end (after WS re-armed the stock device): one %1POWR ? exchange, waiting up to 35 s for the greeting: is
    the hold back?"""
    rec = s.pjlink("powr_q", greeting_s=GREETING_HELD_S)
    s.finding("greeting_ms", rec.get("t_greeting_ms"))


def run_restore(s):
    """The restore of rule 4, in this order, each confirmed by a read: the address the projector answers at (C12b);
    the back key owed; the projector on again (a wake when the step may send one and none failed yet, else the
    owner's remote); the laser on and the sound unmuted (explicit AVMT 20 and AVMT 10, V52); the volume back at the
    owner's first readout; the input found."""
    s.restoring = True
    plan = s.plan
    done = {}
    try:
        if s.target.alt is not None:
            for which in ("alt", "primary") if s.at_alt else ("primary", "alt"):
                with s.at(which):
                    up = still_answering(s)
                if up:
                    s.ep = s.target.alt if which == "alt" else s.target.primary()
                    break
        for channel, name in plan.keys:
            if s._writes[name]:
                continue
            if channel == "pjlink":
                done[name] = s.pjlink(name).get("outcome")
            else:
                link = s.k01_open()
                if link is None:
                    done[name] = "4660 does not accept"
                    continue
                try:
                    done[name] = link.send(name).get("outcome")
                finally:
                    link.close()
        if plan.power_on:
            if s._off_written_at is not None and not s._seen_silent_after_off:
                # An off was written and its outcome is not known yet: watch until silence or its window's end,
                # so a projector on its way to standby is not taken for one that stayed on.
                done["off_watched"] = "silent" if confirm_off(s, s._off_written_at) is not None else "answering"
            if still_answering(s):
                plan.power_on = False
                if s.asked_remote:
                    s.owner("the step stopped: do not press the remote's power key now")
            else:
                done["power"] = "on" if back_on(s) else "not answering"
        if (plan.laser or plan.mute) and "avmt_on" in s.step.lines and still_answering(s):
            last = end_avmt(s)
            if last != "10" and s._writes["avmt_on"] < ABSOLUTE_CAP:
                last = end_avmt(s)
            if last == "10":
                plan.laser = plan.mute = False
            done["laser"] = "on" if not plan.laser else "not confirmed"
            if "avmt_unmute" in s.step.lines:
                done["mute"] = "unmuted" if not plan.mute else "not confirmed"
                s.owner("confirm that the sound is audible and the picture is lit")
        if plan.volume is not None:
            if volume_steps_sent(s) and "vol_up" in s.step.frames and still_answering(s):
                done["volume"] = fix_volume(s)
            elif not volume_steps_sent(s):
                plan.volume = None  # no volume step was ever written: nothing is owed
        if plan.input and not plan.power_on:
            result = restore_input(s, plan.input)
            done["input"] = result
            if not result.get("landed"):
                s.owner("the input %s is not back: select the receiver's input with the remote" % plan.input)
        if plan.power_on:
            s.owner("the projector is still not answering: switch it on with its remote")
        if plan.laser:
            s.owner("the laser blank is not confirmed off: press any key, or switch the projector off and on")
        if plan.mute:
            s.owner("the mute is not confirmed off: unmute with the remote's mute key if the sound is still muted")
        for text in plan.owner_after:
            s.owner(text)
    except Exception as error:  # whatever went wrong, the owner is told what is left to do
        done["error"] = "%s: %s" % (type(error).__name__, error)
        s.owner("the restore stopped (%s): check the projector, and use its remote if needed" % error)
    complete = (
        not plan.power_on
        and not plan.laser
        and not plan.mute
        and plan.volume is None
        and (plan.input is None or done.get("input", {}).get("landed"))
    )
    complete = bool(complete) and "error" not in done
    s.event("restore", done=done, plan=plan.as_dict(), complete=complete)
    return complete


# --- the step list (§11.5's order) -------------------------------------------------------------------------------

_COMPOSER = "Composer, through the Windows session; nothing for the VM"
_A2 = (
    "Composer, through the Windows session. The VM's side of K1, K2, K14 and K16 (listeners that log the probe "
    "driver's connections, lines, FIN times and packets) is the live fake: tools/fakepj.py serve --live --bind "
    "192.0.2.7 --wol-port 8096 (stopped before part B; it holds UDP 4352)"
)
_H7_LINES = ("inpt_q", "avmt_q", "ires_q") + INPUT_SETS
_MARKS = (
    "p when the picture is visible, l when the laser is lit (keys, stamped on the clock of the reads); "
    "answers as key=value, the prompts say which"
)

STEPS = (
    Step("A1", "A", "K7: read the stock device; K20: the receiver's side of the eARC output", "EC K7; v1 K20",
         "nothing", "8 min", "read-only", why_not=_COMPOSER),
    Step("A2", "A", "K1-K3, K8, K9, K14-K16 with awol_probe_net (AFK1 is A3's, on two awol_probe_tv devices)",
         "EC K1-K16; AF AFK1", "nothing", "40 min", "probe deleted", why_not=_A2),
    Step("A3", "A", "K12, K4, PTK1, PTK2, K5, K6, K13, K17, K19, K8, AFK1 with the probes", "EC K4-K13; PT PTK1, PTK2",
         "nothing", "90 min", "probes and scratch rooms deleted", why_not=_COMPOSER),
    Step("B1", "B", "H4 first half: ten %1POWR ? 30 s apart, the stock device armed", "EP H4, FP C1", "nothing",
         "5 min", "read-only", lines=("powr_q",), run=run_b1),
    Step("B2", "B", "K11: three greetings a minute apart, the stock device disarmed", "EC K11", "nothing",
         "2 to 4 min", "the stock device is re-armed at C-end", lines=("powr_q",),
         before="WS clears the stock device's address, IP and MAC properties", run=run_b2),
    Step("B3", "B", "H2, H3, H21 (C1-C14 are tools/fakepj.py conform)", "EP H2, H3, H18, H21; FP C12, C13; v1 K20",
         "nothing", "7 min", "read-only", lines=("powr_q",), frames=("unmatched",), datagrams=("srch",),
         k01_probe=True, listen=True,
         before="tools/fakepj.py conform record --target real covers FP C1-C14 (run it first) and AFC1 after C12; "
         "the live fake is stopped (this step listens on UDP 4352). H20 (connections closed without a line) is not "
         "run: it breaks the one-line rule of TCP 4352", run=run_b3),
    Step("C0", "C", "PTH1: %2IRES ? with the picture on HDMI 2, the owner watching", "PT PTH1; v1 V44",
         "nothing expected (the owner watches for a banner or a flash)", "2 min", "read-only",
         lines=("inpt_q", "ires_q"), room=True, console=True, ires_probe=True,
         owner_input="watching=y|n (he is at the screen with the picture on HDMI 2) before any read, drew=y|n "
         "after the first read (and drew_later=y|n after the two later ones)",
         before="the owner is at the screen with the picture on HDMI 2; use one --out for the whole session: the "
         "verdict (ires-verdict.json) gates every later IRES read, and only a finished C0 opens the gate", run=run_c0),
    Step("C1", "C", "FP G1: the settings key, back, RCNC 9", "FP G1", "the settings screen opens and closes",
         "10 s", "the back key, then the input found first", lines=("inpt_q", "rcnc_settings", "rcnc_back",
         "rcnc_err2") + INPUT_SETS, changes=True, room=True, run=run_c1),
    Step("C2", "C", "FP G6: 4660 frames alone, merged and split", "FP G6", "settings opens and closes", "15 s",
         "k01sU007, then the input found first", lines=("inpt_q",) + INPUT_SETS,
         frames=("key_settings", "settings_back_one_write", "settings_split", "key_back"), changes=True, room=True,
         run=run_c2),
    Step("C3", "C", "FP G2, G3: home, ERR3, the input back; the same input in both classes", "FP G2, G3",
         "the home screen for a few seconds, then the receiver's picture", "15 s", "the input found first",
         lines=("inpt_q", "rcnc_home") + INPUT_SETS + INPUT_SETS_2, changes=True, room=True, run=run_c3),
    Step("C4", "C", "H15, H23, H24: inputs from home, each input, 4660 inputs (+ IRES on each no-signal screen)",
         "EP H15; v1 H23, H24; PT PTH1's gate",
         "the home screen, then each input for about 5 s (no-signal screens), then the receiver's picture",
         "1 min", "the input found first", lines=("inpt_q", "ires_q", "rcnc_home") + INPUT_SETS, frames=K01_INPUTS,
         changes=True, room=True, run=run_c4),
    Step("C5", "C", "FP G4: the laser blank, and a source change while blanked", "FP G4",
         "the picture goes dark for 5 s, twice (the second time with another input's screen)", "30 s",
         "%1AVMT 10, then the input found first", lines=("inpt_q", "avmt_q", "avmt_off", "avmt_on") + INPUT_SETS,
         changes=True, room=True, run=run_c5),
    Step("C5a", "C", "H30: volume steps on the 4660 link, and the sound-return step", "AR H30; v1 V53",
         "the on-screen volume moves by steps; a sound on the home screen at the end", "8 min",
         "steps until the owner's readout matches what he first read, the input found first",
         lines=("inpt_q",) + INPUT_SETS, frames=("vol_up", "vol_down"), changes=True, room=True, console=True,
         owner_input="cec=on|off, volume0=N (before any change), then volume1, volume5, volume10, volume_fixN, "
         "cec_projector, cec_receiver, sound_from=receiver|projector|none",
         before="the owner reads the projector's CEC setting and the on-screen volume first and says the room is "
         "free; with system audio on, the step stops and asks; the tool never changes CEC", run=run_c5a),
    Step("C5b", "C", "H31: mute, discrete and by key, and the blank with it", "AR H31", "the sound mutes, the "
         "picture does not (the laser blanked once)", "3 min", "%1AVMT 20 and %1AVMT 10, then the input found first",
         lines=("inpt_q", "avmt_q", "avmt_off", "avmt_on", "avmt_mute", "avmt_unmute") + INPUT_SETS,
         frames=("mute_key",), changes=True, room=True, console=True,
         owner_input="h31_muted, h31_key, h31_blank, h31_unmute10, h31_remote, h31_end (words)",
         before="after C5a; the owner is at the projector", run=run_c5b),
    Step("C6", "C", "FP G5: 4660 k01sA000 once", "FP G5", "nothing expected", "10 s", "-",
         why_not="not run: k01sA000 (key 202) is on decision V23's never-send list, and 08 R1.3 found no effect"),
    Step("C7", "C", "H9: a wake burst while on", "EP H9", "nothing", "15 s", "the input found first (unchanged)",
         lines=("inpt_q",) + INPUT_SETS, wol=True, changes=True, room=True, run=run_c7),
    Step("C8", "C", "H7 (a): the remote's power key, 3 min of ports, the wake, PTH2's timeline", "EP H7, H7a; PT PTH2",
         "standby, then the boot", "about 8 min", "the wake (or the remote), then the input found first",
         lines=_H7_LINES, k01_probe=True, wol=True, changes=True, room=True, console=True, owner_input=_MARKS,
         before="the owner holds the projector's remote and presses power when the tool says so",
         after="H8, if C8 or C9 found a dark window: the owner presses power once inside it (the tool never sends "
         "a second Power_Off)", run=run_c8),
    Step("C9", "C", "H7 (b): 4660 Power_Off, 3 min of ports, the wake, PTH2's timeline", "EP H7; PT PTH2",
         "standby, then the boot", "about 7 min", "the wake (or the remote), then the input found first",
         lines=_H7_LINES, frames=("power_off",), k01_probe=True, wol=True, changes=True, room=True, console=True,
         owner_input=_MARKS, run=run_c9),
    Step("C10", "C", "H7 (c): %1POWR 0, 3 min of ports, the wake, PTH2's timeline", "EP H7, H7c; PT PTH2",
         "a full shutdown, then a cold boot", "about 9 min", "the wake, or the owner's remote, then the input",
         lines=_H7_LINES + ("powr_off_full",), k01_probe=True, wol=True, changes=True, room=True, console=True,
         owner_input=_MARKS, run=run_c10),
    Step("C10b", "C", "PTH2's cold earliest-set boot (S4): %1POWR 0, the wake, the earliest set", "PT PTH2; v1 V41",
         "a full shutdown, a cold boot, a no-signal screen, the receiver's picture", "about 9 min",
         "ends on, the input found first", lines=_H7_LINES + ("powr_off_full",), k01_probe=True, wol=True,
         changes=True, room=True, console=True, owner_input=_MARKS,
         before="skipped, with the reason written down, only if C10 showed that no wake from this off exists "
         "(the owner's remote is then the only way back)", run=run_c10b),
    Step("C11", "C", "H16: the laser blank across the off", "EP H16", "dark, standby, boot; lit or not",
         "about 4 min", "%1AVMT 10, the projector on, the input found first",
         lines=("inpt_q", "avmt_q", "avmt_off", "avmt_on", "powr_off_full") + INPUT_SETS, frames=("power_off",),
         k01_probe=True, wol=True, changes=True, room=True, off=("standby", "shutdown", "remote"), run=run_c11),
    Step("C12", "C", "FP G7: the projector's datagrams, captured on the VM", "FP G7",
         "standby, boot, an input change", "about 5 min",
         "the projector on, the input found first; the owner sets the remote IP back",
         lines=("inpt_q", "powr_off_full") + INPUT_SETS, frames=("power_off",), k01_probe=True, listen=True,
         wol=True, changes=True, room=True, off=("standby", "shutdown", "remote"),
         before="the owner points the projector's PJLink remote IP at this VM; the live fake is stopped",
         run=run_c12),
    Step("C12b", "C", "AFH1 (optional): what the projector sends when its address changes", "AF AFH1; v1 H11",
         "the network drops for 10 s; standby and boot at the new address", "about 8 min",
         "the projector on at whichever address answers, the input found first; the owner sets DHCP back and "
         "checks the remote IP", lines=("inpt_q",) + INPUT_SETS, datagrams=("srch",), k01_probe=True, listen=True,
         wol=True, changes=True, room=True, console=True, new_host=True,
         owner_input="k when the cable is back; dhcp_back=done",
         before="the owner is at the projector's network menu and has the static address ready (--new-host); the "
         "owner points the PJLink remote IP at this VM as in C12; the live fake is stopped; optional, out of the "
         "release path (AQ3)", run=run_c12b),
    Step("C13", "C", "H25, PTH2: the dress rehearsal, four cycles (an observation, then 31 s, 5 min and a random "
         "gap in standby)", "v1 H25; PT PTH2; V41", "off, boot, the receiver's picture (cycle 1); off, boot, a "
         "no-signal screen of the other input, then the receiver's picture (each of 2a to 2c)", "about 30 min",
         "ends on: the input found first", lines=_H7_LINES + ("powr_off_full",), frames=("power_off",),
         k01_probe=True, wol=True, changes=True, room=True, off=("standby", "shutdown"), console=True,
         owner_input=_MARKS, run=run_c13),
    Step("C13b", "C", "PTH3: the receiver's output away for a minute and back", "PT PTH3; v1 V44",
         "the picture leaves the projector for a minute, comes back; perhaps one flash", "about 4 min",
         "the receiver's output back; the input found first", lines=("inpt_q", "ires_q") + INPUT_SETS,
         changes=True, room=True, console=True,
         owner_input="a when the output is away (the minute is counted from it), b when it is back (the 30 s without "
         "the input are counted from it), p when the picture is visible; the owner reads the no-signal text at the "
         "prompt",
         before="the owner (or WS, in Composer) can switch the receiver's output away and back when the tool "
         "says so", run=run_c13b),
    Step("C14-H12", "C", "H12 (optional): Wake-on-LAN off in the menu", "EP H12", "standby and boot, twice",
         "about 15 min", "WOL back on in the menu",
         why_not="composed, not a step of its own: the owner switches WOL off in the menu, the coordinator runs C8 "
         "twice (a failed wake ends in the owner's remote), the owner switches WOL on again"),
    Step("C14-H13", "C", "H13 (optional): PJLink off and on in the menu", "EP H13", "nothing", "about 5 min",
         "PJLink back on in the menu",
         why_not="not a step: B1's exchanges and C9's 4660 probe already show the ports; switching PJLink on again "
         "stops the input notifications until the next reboot (08 R2.4), so the owner decides first"),
    Step("C14-H22", "C", "H22 (optional): the SDR picture-mode command", "v1 H22", "-", "-", "-",
         why_not="not run: the SDR picture-mode frame is on decision V23's never-send list"),
    Step("C-end", "C", "after WS re-armed the stock device: one greeting", "EC K11", "nothing", "1 min", "-",
         lines=("powr_q",), before="WS sets the stock device's three values back", run=run_c_end),
)  # fmt: skip

STEP_BY_ID = types.MappingProxyType({step.id: step for step in STEPS})


def validate_step(step):
    """Rules 1, 3, 5 and 6 for one step's declared lists; Refused otherwise. Opens nothing."""
    for name in step.lines:
        entry = PJLINK.get(name)
        if entry is None:
            raise Refused("step %s names an unknown PJLink line %r" % (step.id, name))
        reason = pjlink_never_send(entry.line)
        if reason:
            raise Refused("step %s: %s: %s" % (step.id, name, reason))
        if not step.changes and (entry.kind != "read" or entry.line not in READ_ONLY_PJLINK or pjlink_acts(entry.line)):
            raise Refused("step %s only reads, but names %s" % (step.id, name))
    for name in step.frames:
        entry = K01.get(name)
        if entry is None:
            raise Refused("step %s names an unknown 4660 frame %r" % (step.id, name))
        reason = k01_never_send(entry.writes)
        if reason:
            raise Refused("step %s: %s: %s" % (step.id, name, reason))
        if not step.changes and (
            entry.kind != "read" or not set(entry.writes) <= READ_ONLY_K01 or k01_acts(entry.writes)
        ):
            raise Refused("step %s only reads, but names %s" % (step.id, name))
    for name in step.datagrams:
        entry = DATAGRAMS.get(name)
        if entry is None or datagram_never_send(entry.line):
            raise Refused("step %s names a datagram that is not the search: %r" % (step.id, name))
    if step.wol and not step.changes:
        raise Refused("step %s only reads, but sends Wake-on-LAN" % step.id)
    if step.part in ("A", "B") and (step.changes or step.wol):
        raise Refused("step %s is in part %s, which only reads" % (step.id, step.part))
    if step.changes and not step.room:
        raise Refused("step %s changes the projector: it needs the room free" % step.id)
    if "ires_q" in step.lines and step.part != "C":
        raise Refused("step %s reads IRES outside part C: PTH1 moved to the start of part C (V44)" % step.id)
    if step.ires_probe and (step.changes or "ires_q" not in step.lines):
        raise Refused("step %s probes IRES: it reads it, and only reads" % step.id)
    for name in step.frames:
        if K01[name].kind == "step" and not step.changes:
            raise Refused("step %s only reads, but names the counted key %s" % (step.id, name))
    return True


def verify_steps(steps=STEPS):
    for step in steps:
        validate_step(step)
    return True


# --- running a step ----------------------------------------------------------------------------------------------


def announce(step, target, options):
    """The text printed before anything is sent."""
    lines = [
        "Step %s: %s (%s)" % (step.id, step.title, step.checks),
        "  The projector visibly: %s" % step.visible,
        "  For: %s" % step.duration,
        "  Restored by: %s" % step.restore,
    ]
    if step.before:
        lines.append("  Before: %s" % step.before)
    if step.after:
        lines.append("  After: %s" % step.after)
    if options.get("off"):
        lines.append("  The off path: %s" % options["off"])
    if step.owner_input:
        lines.append("  The owner's input (standard input): %s" % step.owner_input)
    if step.ires_probe:
        lines.append("  The verdict is written to %s under --out and gates every later IRES read" % IRES_VERDICT_FILE)
    lines.append("  It may send, and nothing else:")
    for name in step.lines:
        lines.append("    TCP 4352  %-24s %s" % (esc(PJLINK[name].line), PJLINK[name].note))
    for name in step.frames:
        lines.append("    TCP 4660  %-24s %s" % (" + ".join(esc(w) for w in K01[name].writes), K01[name].note))
    if step.k01_probe:
        lines.append("    TCP 4660  connect and close, no byte")
    for name in step.datagrams:
        lines.append("    UDP 4352  %-24s %s" % (esc(DATAGRAMS[name].line), DATAGRAMS[name].note))
    if step.wol:
        lines.append("    Wake-on-LAN magic packets for %s only" % (target.mac if target else "--mac"))
    if step.listen:
        lines.append("    (listens on UDP 4352 of this VM)")
    lines.append("  Target: %s%s" % (target.host if target else "--host", " (fake)" if target and target.fake else ""))
    if step.new_host:
        lines.append("  New address: %s" % (target.alt.host if target and target.alt else "--new-host"))
    return "\n".join(lines)


def run_step(
    step_id,
    target,
    *,
    out,
    room_is_free=False,
    options=None,
    interrupt=None,
    echo=None,
    net=None,
    on_owner=None,
    rng=None,
    lead_s=LEAD_S,
    console=None,
):
    """Run one step against `target` (a Target from make_target). Returns (exit status, the session). `console` is
    the owner's input (a Console; None: no marks and no answers), started on the session's clock and closed here,
    and only for a step that reads it."""
    options = dict(options or {})
    step = STEP_BY_ID.get(step_id)
    if step is None:
        raise Refused("no step %r (hwcheck.py list)" % step_id)
    if not step.runnable:
        raise Refused("step %s is not run by this tool: %s" % (step.id, step.why_not))
    validate_step(step)
    if step.room and not room_is_free:
        raise Refused("step %s switches the projector or the room: only with --room-is-free" % step.id)
    if step.wol and not target.mac:
        raise Refused("step %s sends Wake-on-LAN: --mac is required" % step.id)
    if step.off:
        if options.get("off") not in step.off:
            raise Refused("step %s needs --off, one of %s" % (step.id, ", ".join(step.off)))
    elif options.get("off"):
        raise Refused("step %s takes no --off" % step.id)
    if step.new_host and target.alt is None:
        raise Refused("step %s needs --new-host: the address the projector will have afterwards" % step.id)
    if not step.new_host and target.alt is not None:
        raise Refused("step %s takes no --new-host" % step.id)
    redactor = Redactor(target.host, target.mac, target.alt.host if target.alt else None)
    printer = echo or print

    def say(text):
        printer(redactor(text))

    transcript = Transcript(out, step.id, redactor)
    session = Session(
        step,
        target,
        transcript=transcript,
        echo=say,
        net=net,
        interrupt=interrupt,
        on_owner=on_owner,
        rng=rng,
        options=options,
        console=console if step.console else None,
    )
    status = 0
    stopped = None  # the step stopped before its end: whether it had changed anything by then
    try:
        if session.console is not None:
            session.console.start(session.now)
        text = announce(step, target, options)
        say(text)
        transcript.write(
            {
                "op": "start",
                "tool": "hwcheck",
                "version": 1,
                "step": step.id,
                "fake": target.fake,
                "scale": target.scale,
                "host": target.host,
                "new_host": target.alt.host if target.alt else None,
                "mac": target.mac,
                "options": options,
                "announce": text,
                "started": datetime.datetime.now().isoformat(timespec="seconds"),
            }
        )
        try:
            session.wait(lead_s)
            step.run(session)
        except Interrupted:
            session.interrupted = True
            session.event("interrupted")
        except StepStopped as stop:
            session.event("stopped", reason=str(stop))
            stopped = session.changed
        except Refused as refused:
            session.event("refused", reason=str(refused))
            stopped = session.changed
        except Exception as error:  # a fault of this tool or the network: stop, and the restore still runs
            where = traceback.extract_tb(error.__traceback__)[-1]
            session.event(
                "error",
                reason="%s: %s" % (type(error).__name__, error),
                at="%s:%d in %s" % (os.path.basename(where.filename), where.lineno, where.name),
            )
            stopped = session.changed
        finally:
            complete = run_restore(session)
        if not complete:
            status = 4
        elif session.interrupted:
            status = 3
        elif stopped is not None:
            status = 5 if stopped else 1
        session.event(
            "end",
            status=status,
            changed=session.changed,
            findings=dict(session.findings),
            sent=len(session.sent),
            transcript=os.path.basename(transcript.redacted_path),
        )
    finally:
        if session.console is not None:
            session.console.close()
        transcript.close()
    say(
        "Transcripts, under --out: %s (raw), %s (redacted)"
        % (os.path.basename(transcript.raw_path), os.path.basename(transcript.redacted_path))
    )
    return status, session


# --- the command line --------------------------------------------------------------------------------------------


def _port(text):
    value = int(text)
    if not 0 <= value <= 65535:
        raise argparse.ArgumentTypeError("a port is 0 to 65535")
    return value


def build_parser():
    parser = argparse.ArgumentParser(prog="hwcheck.py", description=__doc__.split("\n\n")[0], allow_abbrev=False)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("list", help="the steps of §11.5", allow_abbrev=False)
    show = sub.add_parser(
        "show", help="one step: what it sends, what the projector does, the restore", allow_abbrev=False
    )
    show.add_argument("step")
    run = sub.add_parser("run", help="run one step", allow_abbrev=False)
    run.add_argument("step")
    run.add_argument("--host", required=True, help="the projector's IPv4 address (with --fake: 127.0.0.1)")
    run.add_argument("--out", required=True, help="the directory for the transcripts (the owner's local/ folder)")
    run.add_argument("--mac", help="the projector's wired MAC: the only one Wake-on-LAN packets carry")
    run.add_argument("--room-is-free", action="store_true", help="part C: the owner said the room is free")
    run.add_argument("--off", choices=("standby", "shutdown", "remote"), help="C11, C12, C13: the off path")
    run.add_argument("--wol-broadcast", help="real runs: where magic packets go (default 255.255.255.255)")
    run.add_argument("--new-host", help="C12b: the address the projector will have once the owner has changed it")
    run.add_argument("--fake", action="store_true", help="the target is a fake projector on loopback")
    run.add_argument("--time-scale", type=float, help="--fake: the fake's time scale")
    run.add_argument("--pjlink-port", type=_port, help="--fake: its TCP 4352")
    run.add_argument("--k01-port", type=_port, help="--fake: its TCP 4660")
    run.add_argument("--udp-port", type=_port, help="--fake: its UDP 4352")
    run.add_argument("--wol-port", type=_port, help="--fake: its Wake-on-LAN port")
    run.add_argument("--listen-port", type=_port, help="--fake: where this tool listens for its datagrams")
    run.add_argument("--new-pjlink-port", type=_port, help="--fake, with --new-host: its TCP 4352 once moved")
    run.add_argument("--new-k01-port", type=_port, help="--fake, with --new-host: its TCP 4660 once moved")
    run.add_argument("--new-udp-port", type=_port, help="--fake, with --new-host: its UDP 4352 once moved")
    return parser


FAKE_PORT_OPTIONS = {
    "pjlink_port": "pjlink",
    "k01_port": "k01",
    "udp_port": "udp",
    "wol_port": "wol",
    "listen_port": "listen",
}
FAKE_NEW_PORT_OPTIONS = {"new_pjlink_port": "pjlink", "new_k01_port": "k01", "new_udp_port": "udp"}


def cmd_list(out):
    for part, title in (
        ("A", "Part A: the controller only (Composer)"),
        ("B", "Part B: reads the projector only"),
        ("C", "Part C: switches the projector (--room-is-free)"),
    ):
        out(title)
        for step in STEPS:
            if step.part != part:
                continue
            state = step.duration if step.runnable else "not run here"
            out("  %-8s %-64s %s" % (step.id, step.title, state))
    return 0


def cmd_show(step_id, out):
    step = STEP_BY_ID.get(step_id)
    if step is None:
        out("no step %r (hwcheck.py list)" % step_id)
        return 2
    out(announce(step, None, {}))
    if not step.runnable:
        out("  Not run by this tool: %s" % step.why_not)
        return 0
    if step.off:
        out("  --off: one of %s" % ", ".join(step.off))
    flags = []
    if step.room:
        flags.append("--room-is-free")
    if step.wol:
        flags.append("--mac")
    if step.new_host:
        flags.append("--new-host")
    if flags:
        out("  Needs: %s" % " ".join(flags))
    out("  The script:")
    for line in (step.run.__doc__ or "").split("\n"):
        out("    %s" % line.strip())
    out("  Afterwards, the restore: %s" % " ".join(run_restore.__doc__.split(":", 1)[1].split()))
    return 0


def signal_handler(interrupt, echo=None, fd=None):
    """The handler of SIGINT, SIGTERM and SIGHUP: it sets `interrupt` and says so. It never prints through the
    program's buffered stdout: a signal that arrives while the main thread is inside print() would make the handler's
    print raise "reentrant call" in the middle of the step (it did, once in a few dozen runs). With no `echo` (the
    default printer) it writes the line to the raw file descriptor `fd` (standard output) with one os.write."""

    def handler(signum, frame):
        text = (
            "the restore is running and ends by itself; it is not interrupted"
            if interrupt.is_set()
            else "interrupted (signal %d): the step stops and its restore runs" % signum
        )
        interrupt.set()
        if echo is not None:
            echo(text)
            return
        with contextlib.suppress(OSError, ValueError, AttributeError, TypeError):
            os.write(sys.stdout.fileno() if fd is None else fd, (text + "\n").encode("ascii", "replace"))

    return handler


def main(argv=None, *, echo=None, interrupt=None, net=None, on_owner=None, console=None):
    custom_echo = echo
    echo = echo or (lambda text: print(text, flush=True))
    parser = build_parser()
    try:
        args = parser.parse_args(argv)
    except SystemExit as exit_:
        return int(exit_.code or 0) if exit_.code not in (None, 0) else 0
    if args.command == "list":
        return cmd_list(echo)
    if args.command == "show":
        return cmd_show(args.step, echo)
    ports = {key: getattr(args, attr) for attr, key in FAKE_PORT_OPTIONS.items() if getattr(args, attr) is not None}
    new_ports = {
        key: getattr(args, attr) for attr, key in FAKE_NEW_PORT_OPTIONS.items() if getattr(args, attr) is not None
    }
    try:
        target = make_target(
            args.host,
            fake=args.fake,
            mac=args.mac,
            scale=args.time_scale,
            ports=ports or None,
            wol_broadcast=args.wol_broadcast,
            new_host=args.new_host,
            new_ports=new_ports or None,
        )
        check_out_dir(args.out)
    except Refused as refused:
        echo("refused: %s" % refused)
        return 1
    step = STEP_BY_ID.get(args.step)
    if console is None and step is not None and step.console and step.runnable:
        console = Console.from_stdin()
    own_interrupt = interrupt is None
    interrupt = interrupt or threading.Event()
    previous = {}
    if own_interrupt and threading.current_thread() is threading.main_thread():
        handler = signal_handler(interrupt, custom_echo)
        for signum in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            previous[signum] = signal.signal(signum, handler)
    try:
        status, _ = run_step(
            args.step,
            target,
            out=args.out,
            room_is_free=args.room_is_free,
            options={"off": args.off} if args.off else {},
            interrupt=interrupt,
            echo=echo,
            net=net,
            on_owner=on_owner,
            console=console,
        )
        return status
    except Refused as refused:
        echo("refused: %s" % refused)
        return 1
    finally:
        for signum, old in previous.items():
            signal.signal(signum, old)


verify_tables()
verify_steps()

if __name__ == "__main__":
    sys.exit(main())
