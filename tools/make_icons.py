#!/usr/bin/env python3
"""Draw the AWOL projector driver's icons from character maps held as text.

The contract is docs/icons-design.md (sections 5 to 8); this file is the art and the writer.
Standard library only (struct, zlib), serial, deterministic, and not run by tools/build.sh:
the PNGs it writes are committed.

    python3 tools/make_icons.py                  write the shipped icons under the repository
    python3 tools/make_icons.py --out DIR        the same files under DIR (DIR replaces the repository
                                                 root: DIR/src/awol_projector/www/images/...)
    python3 tools/make_icons.py --navigator      include the Navigator group (not shipped until K17); with
                                                 --out DIR it lands in DIR/src/awol_projector/www/icons/device/
                                                 (a builder that wants it in a package's www/icons/device/
                                                 copies it from there)
    python3 tools/make_icons.py --check          write no icon; exit 1 and name each file that differs
    python3 tools/make_icons.py --inspect DIR    also write the review sheets under DIR (never tracked)

Exit status: 0 done (or every file up to date with --check), 1 some file differs (--check), 2 a bad map or
a usage error.

The art is data. MAP16, MAP32 and MAP64 are three separate drawings of one design, each on its own grid
(icons-design rules P1 and O1: the 16 is never a resampled 32, nothing is traced, sampled or pasted from an
image). A character is one cell: "." is transparent and every other key is a colour of PALETTE. Spaces are
ignored; they only mark the groups of cells (bellows | monitor | camera head | beam) so that a change of the
art is a readable diff. Row 0 is the top. The Navigator files are whole-number enlargements of the 64 master
(the 32 if there were no 64), centred on a transparent square: no pixel is ever resampled.

Provenance of the maps (icons-design O1). All three are text and were typed, not computed from a picture, but
not all of them cell by cell in this file. MAP16 and MAP32 are the grids of the candidate that the
coordinator's brief to this work named, each a character map typed by hand, with the edits listed below.
MAP64 is the same candidate's 64 px map: its author typed it in fragments (the bellows plates, the monitor's
rim, the iris rows, the head and the beam, and the body rows of an earlier typed map), and a short script of
the candidate repeated the typed pleat and iris rows and joined the fragments; the joined rows are what
stands here, as text. The candidate's files read no image (its only reader of one, compare.py, reads the
candidates' own output files to lay them side by side), and its own notes say nothing was traced. What no
file in this checkout can show is how the candidate's author came to the shapes: the pull request
description states what the coordinator knows of that (O1).

Where this art departs from the text of docs/icons-design.md as committed on 2026-12-03 (the coordinator owns
that text and amends it to match; until it does, the code and the contract differ in exactly these places):
  * The palette is eleven colours but not the keys and hexes of its section 7.4 (O K G S H A B Y C T W). The
    keys here are O K G H A Y R W D T L; the outline is #6E7CA3, not #5F7790, and holds 3:1 against white,
    #f0f0f0 and the dark Navigator wallpaper (the test computes it: 4.14, 3.63, 4.02). The beam is warm, an
    amber cone with a near-white core, not cyan: it shares the readouts' amber and is told from them by its
    shape and its white core. The iris is green on a deep teal screen.
  * Rule P3 (an all-outline edge) holds for the whole machine and not for the beam: the cone of light is the
    one part that is not outlined. BEAM below is the cone's box in each map (its first column, its first and
    last row; it runs to the canvas's right edge), and only light colours (A, Y, W, R) inside that box may
    touch transparency without being outline-coloured (may_stand_free()). The camera head and the case are
    outlined.
  * Rule P12 (no digits) is not kept at 64 px: the machine's readout shows the three digits 108, kept at the
    coordinator's instruction to this work (digits on the prop's own readout are neither title, lettering
    nor logo of the film or of any maker, v1-design V58). P12, O2 and section 12 item 9 of the contract
    still forbid numerals; the 16 and 32 px files have none, and the 64 px map reaches no shipped file
    before K17.
  * Rule P1 and section 7.6 (the 64 is the same design as the 16 and 32 with more detail) are not kept in
    form: the 64 px map is the candidate's own composition, an oblique case with a visible side face, a tall
    bellows, the head on a long stalk and two readouts, where the 16 and 32 show a flat front view with one
    readout. Navigator, if K17 ships it, would show a different projection from Composer's. For the owner's
    look (Q15).
  * Rule P7 (no one-cell gap between two shapes) is machine-checked for the shipped 16 and 32 px files (the
    test finds enclosed holes and one-cell slots two or more cells long); the 64 px master has one-cell
    slots at column 17 between the bellows and the monitor, left for the owner's look. The rest of P7 (the
    smallest features) is not checked.

Edits made to the candidate's maps, to meet the numbers of icons-design section 6 and the review of this
work: at 16 px the pale amber Y became A (ten colours to nine, rule P13); the one-cell arm, which cannot
carry an outline, became outline-coloured, then became a two-cell arm (a gunmetal fill with its lit elbow
beside the monitor's rim, an outline on its right) so that no one-cell hole is left between it and the
monitor (rule P7); the head's two right-hand corner cells became outline (rule P3); at 32 and 64 px the pink
LED P became A (twelve colours to eleven); at 32 px the monitor moved one column right so that it meets the
camera head and leaves two cells beside the bellows (rule P7), the arm moved one column left to meet the
monitor's rim, and the neck between the monitor and the case became a foot; at 64 px the head's two
right-hand corner cells became outline (rule P3).
"""

import argparse
import collections
import os
import struct
import sys
import zlib

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WWW = "src/awol_projector/www"

# The groups written by default; flipping this to ("composer", "navigator") is the one line that ships
# the Navigator set once K17 (icons-design section 10) says Navigator uses it.
SHIPPED = ("composer",)

# Eleven colours, the whole palette of every file (icons-design I6, P13). Key, role, hex.
PALETTE = {
    "O": (0x6E, 0x7C, 0xA3),  # the outline, and the rim of the machine
    "K": (0x1A, 0x1E, 0x27),  # near-black: the shadow side, grooves, the screen's frame
    "G": (0x3B, 0x44, 0x55),  # gunmetal: the case, the arm, the camera head
    "H": (0x93, 0xA1, 0xBD),  # lit metal: the top and left edges
    "A": (0xFF, 0x9A, 0x1F),  # amber: readouts, the lens ring, the beam's edge, the LED
    "Y": (0xF5, 0xB0, 0x32),  # the beam's fill (32 and 64 px)
    "R": (0x8A, 0x44, 0x16),  # rust: dim readout bars, the beam's lower edge
    "W": (0xFF, 0xF6, 0xDC),  # warm white: the lens glint, the beam's core
    "D": (0x0F, 0x3A, 0x38),  # deep teal: the screen
    "T": (0x2F, 0xA0, 0x84),  # iris green
    "L": (0xA6, 0xF0, 0xC0),  # iris light (32 and 64 px)
}
TRANSPARENT = "."
LIGHT = "AYWR"  # the colours of light: the beam, which is not outlined
# The cone of light, the one part that is not outlined: per map, its first column and its first and last row
# (it runs to the canvas's right edge, where the beam is cut off). A change of the art that moves the beam
# moves its box, and the test restates the boxes so that the move is seen.
BEAM = {16: (13, 2, 6), 32: (25, 7, 14), 64: (53, 13, 26)}
MAX_COLOURS = {16: 9, 32: 11, 64: 11}  # rule P13

SIGNATURE = b"\x89PNG\r\n\x1a\n"
PHYS = (3780, 3780, 1)  # 96 DPI: pixels per metre in x and y, unit metre (icons-design 5.1)
CLEAR = b"\x00\x00\x00\x00"
PIXELS = {key: bytes(rgb) + b"\xff" for key, rgb in PALETTE.items()}
PIXELS[TRANSPARENT] = CLEAR

NAV_SIZES = (70, 90, 300, 512, 1024)
# Whole-number steps of the master for NAV_SIZES (icons-design 7.6); the margin is what is left, halved.
NAV_STEPS = {64: (1, 1, 4, 6, 12), 32: (2, 2, 7, 12, 24)}

# Backgrounds of the review sheets: white and #f0f0f0 (Composer), the dark Navigator wallpaper, black.
WHITE, GREY, WALLPAPER, BLACK = (255, 255, 255), (240, 240, 240), (24, 30, 44), (0, 0, 0)
SILHOUETTE = (128, 128, 128)

# 16x16. Groups: bellows 5 | monitor 5 | camera head 3 | beam 3. Rows 0 to 15.
MAP16 = (
    "..... ..... ... ...",
    "..... ..... ... ...",
    "..... ..... ... ..A",
    "..... OOOOO OOO .AA",
    "OOOOO ODDDO OGW WWW",
    "OHHHO OWTTO OOO .RA",
    "OKKKO OTKTO GO. ..R",
    "OHHHO OTTTO GO. ...",
    "OKKKO ODDDO HO. ...",
    "OGGGO OOOOO GO. ...",
    "OOOOOOOOOOOOO ...",
    "OHHHHHHHHHHHO ...",
    "OGKGGKGGKGGGO ...",
    "OGGGGGGAARGGO ...",
    "OOOOOOOOOOOOO ...",
    "................",
)

# 32x32. Rows 0-17: bellows 8 | pad 1 | monitor 10 | camera head 6 | beam 7; rows 18-30, the body, group
# their parts too.
MAP32 = (
    "........ . .......... ...... .......",
    "........ . .......... ...... .......",
    "........ . .......... ...... .......",
    "........ . OOOOOOOOOO ...... .......",
    "........ . OAGGGGGGAO ...... .......",
    "........ . OGDDDDDDGO ...... .......",
    "........ . OGDDDDDDGO ...... .......",
    "OOOOOOO. . OGDDTTDDGO ...... .....AA",
    "OHHHHHO. . OGDTLLTDGO OOOOOO ..AAAYY",
    ".OGHGO.. . OGTLWKLTGO OGGGAA AAYYYAY",
    ".OKKKO.. . OGTLKKLTGO OKGAWW WWWYYYA",
    ".OGHGO.. . OGDTLLTDGO OKGAWW WWWWYYY",
    ".OKKKO.. . OGDDTTDDGO OGGGAA RRRYYAY",
    ".OGHGO.. . OGDDDDDDGO OGGGGO ...RRRA",
    ".OKKKO.. . OGDDDDDDGO OOOOOO ......R",
    "OHHHHHO. . OAGGGGGGAO OGO... .......",
    "OGGGGGO. . OOOOOOOOOO OHO... .......",
    "OOOOOOO. . OKKKKKKKKO OGO... .......",
    "OOOOOOOOOOOOOOOOOOOOOOOOOOO .....",
    "OHHHHHHHHHHHHHHHHHHHHHHHHHO .....",
    "OGGGGGGGGGGGGGGGGGGGGGGGGGO .....",
    "OGKGGKGGKGGKG G OOOOOOOOO G GG O .....",
    "OGKGGKGGKGGKG G OKAAAAARO G AA O .....",
    "OGKGGKGGKGGKG G OKKKKKKKO G AA O .....",
    "OGKGGKGGKGGKG G OKAAARRKO G GG O .....",
    "OGKGGKGGKGGKG G OKKKKKKKO G GG O .....",
    "OGKGGKGGKGGKG G OKAAAKKKO G GG O .....",
    "OGKGGKGGKGGKG G OOOOOOOOO G GG O .....",
    "OGGGGGGGGGGGG G GGGGGGGGG G GG O .....",
    "OGGGGGGGGGGGGGGGGGGGGGGGGGO .....",
    "OOOOOOOOOOOOOOOOOOOOOOOOOOO .....",
    "................................",
)

# 64x64. Groups of eight columns, so a cell is found by counting: columns 0-7 | 8-15 | ... | 56-63.
MAP64 = (
    "........ ........ ........ ........ ........ ........ ........ ........",
    "........ ........ ........ ........ ........ ........ ........ ........",
    "........ ........ ........ ........ ........ ........ ........ ........",
    "........ ........ ........ ........ ........ ........ ........ ........",
    "........ ........ ........ ........ ........ ........ ........ ........",
    "........ ........ ........ ........ ........ ........ ........ ........",
    "........ ........ ..OOOOOO OOOOOOOO OOOO.... ........ ........ ........",
    "........ ........ ..OAGGGG GGGGGGGG GGAO.... ........ ........ ........",
    "........ ........ ..OGAADD DDDDDDDD AAGO.... ........ ........ ........",
    "........ ........ ..OGADDD DDDDDDDD DAGO.... ........ ........ ........",
    ".....OOO OOOOOOOO O.OGDDDD DDDDDDDD DDGO.... ........ ........ ........",
    ".....OHH HHHHHHHH O.OGDDDD DKKKKDDD DDGO.... ........ ........ ........",
    ".....OGG GGGGGGGG O.OGDDDK KTTTTKKD DDGO.... ........ ........ ........",
    ".....OHH HHHHHHHH O.OGDDKT TTLLTTTK DDGO.... ........ ........ .......A",
    ".....OGG GGGGGGGG O.OGDDKT TLLLLTTK DDGO.... .OOOOOOO OOOOO... .....AAY",
    "......OK KKKKKKKO ..OGDKTT LWKKKLTT KDGO.... .OHHHHHH HHHHO... ...AAYAY",
    "......OK KKKKKKGO ..OGDKTT LKKKKLTT KDGO.... .OGGGGGG GGGGO... .AAYYAYA",
    ".....OHH HHHHHHHH O.OGDKTT LKKKKLTT KDGO.... .OGGGGGG GAAAO..A AYYYAYAY",
    ".....OGG GGGGGGGG O.OGDKTT LKKKKLTT KDGO.... .OGKKKKK GAWWAAAY YYYAYAYA",
    "......OK KKKKKKKO ..OGDDKT TLLLLTTK DDGO.... .OGKKKKK GAWWAWWW WWWYYYYA",
    "......OK KKKKKKGO ..OGDDKT TTLLTTTK DDGO.... .OGKKKKK GAWWAWWW WWYYYYAY",
    ".....OHH HHHHHHHH O.OGDDDK KTTTTKKD DDGO.... .OGKKKKK GAWWARYY YYYYAYAY",
    ".....OGG GGGGGGGG O.OGDDDD DKKKKDDD DDGO.... .OGGGGGG GARRO.RR YYAYAYAY",
    "......OK KKKKKKKO ..OGDDDD DDDDDDDD DDGO.... .OGGGGGG GGGGO... RRYAYAYA",
    "......OK KKKKKKGO ..OGADDD DDDDDDDD DAGO.... .OOOOOOO OOOOO... ..RRAYAY",
    ".....OHH HHHHHHHH O.OGAADD DDDDDDDD AAGO.... ....OHGO ........ ....RRYA",
    ".....OGG GGGGGGGG O.OAGGGG GGGGGGGG GGAO.... ....OHGO ........ ......RR",
    "......OK KKKKKKKO ..OOOOOO OOOOOOOO OOOO.... ....OHGO ........ ........",
    "......OK KKKKKKGO ........ .OGGO... ........ ....OOOO ........ ........",
    ".....OHH HHHHHHHH O....... .OGGO... ........ ...OHHGG O....... ........",
    ".....OGG GGGGGGGG O....... .OGGO... ........ ..OHGAAG GO...... ........",
    "......OK KKKKKKKO ........ .OGGO... ........ ..OGGAAG KO...... ........",
    "......OK KKKKKKGO ........ .OGGO... ........ ...OGGKK O....... ........",
    ".....OHH HHHHHHHH O....... .OGGO... ........ ....OOOO ........ ........",
    ".....OGG GGGGGGGG O....... .OGGO... ........ ....OHGO ........ ........",
    ".....OOO OOOOOOOO O....... .OGGO... ........ ....OHGO ........ ........",
    "......OO OOOOOOOO OOOOOOOO OOOOOOOO OOOOOOOO OOOOOOOO OOO..... ........",
    ".....OGG GGGGGGGG GGGGGGGG GGGGGGGG GGGGGGGG GGGGGGGG GOO..... ........",
    "....OGGG GGGGGGGG GGGGGGGG GGGGGGGG GGGGGGGG GGGGGGGG OKO..... ........",
    "...OGGGG GGGGGGGG GGGGGGGG GGGGGGGG GGGGGGGG GGGGGGGO KKO..... ........",
    "..OGGGGG GGGGGGGG GGGGGGGG GGGGGGGG GGGGGGGG GGGGGGOK KKO..... ........",
    ".OGGGGGG GGGGGGGG GGGGGGGG GGGGGGGG GGGGGGGG GGGGGOKK KKO..... ........",
    "OOOOOOOO OOOOOOOO OOOOOOOO OOOOOOOO OOOOOOOO OOOOOKKK KKO..... ........",
    "OHHHHHHH HHHHHHHH HHHHHHHH HHHHHHHH HHHHHHHH HHHHOKKK KKO..... ........",
    "OKKKKKKK KKKKKKKK KKKKKKKG KKKKKKKK KKKKKKKK KKKKOKKK KKO..... ........",
    "OKKKOOOO OOOOOOOO OOOOOOKG KOOOOOOO OOOOOOOO OKKKOKKK KKO..... ........",
    "OKKKOKKK KKKKKKKK KKKKKOKG KOKKKKKK KKKKKKKK OKAAOKKK KKO..... ........",
    "OKKKOKAA AAAAAAAA AARRKOKG KOKKAKKA AAKAAAKK OKAAOKKK KKO..... ........",
    "OKKKOKKK KKKKKKKK KKKKKOKG KOKAAKKA KAKAKAKK OKKKOKKK KKO..... ........",
    "OKKKOKAA AAAAAARR RRRRKOKG KOKKAKKA KAKAAAKK OKKKOKKK KKO..... ........",
    "OKKKOKKK KKKKKKKK KKKKKOKG KOKKAKKA KAKAKAKK OKAAOKKK KKO..... ........",
    "OKKKOKAA AAAAAAAA RRRRKOKG KOKAAAKA AAKAAAKK OKAAOKKK KKO..... ........",
    "OKKKOKKK KKKKKKKK KKKKKOKG KOKKKKKK KKKKKKKK OKKKOKKK KO...... ........",
    "OKKKOOOO OOOOOOOO OOOOOOKG KOOOOOOO OOOOOOOO OKKKOKKK O....... ........",
    "OKKKKKKK KKKKKKKK KKKKKKKG KKKKKKKK KKKKKKKK KKKKOKKO ........ ........",
    "OKKKGGGG GGGGGGGG GGGGGGGG GGGGGGGG GGGGGGGG GKKKOKO. ........ ........",
    "OKKKKKKK KKKKKKKK KKKKKKKG KKKKKKKK KKKKKKKK KKKKOO.. ........ ........",
    "OOOOOOOO OOOOOOOO OOOOOOOO OOOOOOOO OOOOOOOO OOOOO... ........ ........",
    "...OOOOO O....... ........ ........ ....OOOO OO...... ........ ........",
    "........ ........ ........ ........ ........ ........ ........ ........",
    "........ ........ ........ ........ ........ ........ ........ ........",
    "........ ........ ........ ........ ........ ........ ........ ........",
    "........ ........ ........ ........ ........ ........ ........ ........",
    "........ ........ ........ ........ ........ ........ ........ ........",
)

MAPS = {16: MAP16, 32: MAP32, 64: MAP64}
# What the Navigator group is enlarged from: the 64 when it is drawn, else the 32 (icons-design 7.6).
NAV_MASTER = 64 if 64 in MAPS else 32

Icon = collections.namedtuple("Icon", "group size path master step")
ICONS = (
    Icon("composer", 16, WWW + "/images/devices_sm/awol_projector_16.png", 16, 1),
    Icon("composer", 32, WWW + "/images/devices_lg/awol_projector_32.png", 32, 1),
) + tuple(
    Icon("navigator", size, WWW + "/icons/device/experience_%d.png" % size, NAV_MASTER, step)
    for size, step in zip(NAV_SIZES, NAV_STEPS[NAV_MASTER], strict=True)
)


class IconError(Exception):
    """A map, a size or a file that breaks the contract; nothing is written after one."""


def may_stand_free(x, y, key, size):
    """True if the cell at column x, row y may touch transparency without being outline-coloured.

    Only the beam is not outlined (icons-design P3 says everything is; see the top of this file): a light
    colour inside the cone's box of BEAM. The camera head and the case stay outlined, so a light colour on
    their edge is refused.
    """
    first_column, first_row, last_row = BEAM[size]
    return key in LIGHT and x >= first_column and first_row <= y <= last_row


def check_sprite(rows, size):
    """Raise IconError unless ROWS is a size-by-size map of palette keys with a sound outer edge."""
    if len(rows) != size:
        raise IconError("the %d px map has %d rows" % (size, len(rows)))
    for y, row in enumerate(rows):
        if len(row) != size:
            raise IconError("the %d px map's row %d has %d cells" % (size, y, len(row)))
        for x, key in enumerate(row):
            if key != TRANSPARENT and key not in PALETTE:
                raise IconError("the %d px map has the key %r at column %d, row %d" % (size, key, x, y))
    for y, row in enumerate(rows):
        for x, key in enumerate(row):
            if key in (TRANSPARENT, "O") or may_stand_free(x, y, key, size):
                continue
            for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                if not (0 <= nx < size and 0 <= ny < size) or rows[ny][nx] == TRANSPARENT:
                    raise IconError(
                        "the %d px map's cell %r at column %d, row %d touches transparency and is not the outline"
                        % (size, key, x, y)
                    )


def sprite(size):
    """The rows of palette keys of the SIZE-cell map (spaces removed), checked."""
    if size not in MAPS:
        raise IconError("there is no %d px map" % size)
    rows = ["".join(line.split()) for line in MAPS[size]]
    check_sprite(rows, size)
    return rows


def enlarge(rows, step, canvas):
    """RGBA rows (bytes) of ROWS enlarged STEP times by nearest neighbour, centred on a CANVAS square.

    Transparent cells are (0, 0, 0, 0). The margin must be a whole number of pixels, the same on both sides.
    """
    free = canvas - len(rows) * step
    if free < 0 or free % 2:
        raise IconError("%d cells enlarged %d times do not centre on %d pixels" % (len(rows), step, canvas))
    margin = CLEAR * (free // 2)
    blank = CLEAR * canvas
    out = [blank] * (free // 2)
    for row in rows:
        line = margin + b"".join(PIXELS[key] * step for key in row) + margin
        out.extend([line] * step)
    out.extend([blank] * (free // 2))
    return out


def draw(icon):
    """The RGBA rows of one icon."""
    return enlarge(sprite(icon.master), icon.step, icon.size)


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)


def encode_png(rows):
    """A PNG of RGBA ROWS: IHDR, pHYs, one IDAT, IEND, filter 0 on every row, nothing else in the file."""
    width, height = len(rows[0]) // 4, len(rows)
    raw = b"".join(b"\x00" + bytes(row) for row in rows)
    return (
        SIGNATURE
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
        + chunk(b"pHYs", struct.pack(">IIB", *PHYS))
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )


Png = collections.namedtuple("Png", "width height chunks phys rows")


def decode_png(data):
    """Decode a PNG this tool could have written (RGBA, 8 bits, not interlaced, filter 0); else IconError."""
    if data[:8] != SIGNATURE:
        raise IconError("not a PNG")
    pos, kinds, header, phys, idat = 8, [], None, None, b""
    while pos < len(data):
        if pos + 12 > len(data):
            raise IconError("a truncated chunk")
        (length,) = struct.unpack(">I", data[pos : pos + 4])
        end = pos + 12 + length
        if end > len(data):
            raise IconError("a truncated chunk")
        kind, body = data[pos + 4 : pos + 8], data[pos + 8 : end - 4]
        (crc,) = struct.unpack(">I", data[end - 4 : end])
        if crc != zlib.crc32(kind + body) & 0xFFFFFFFF:
            raise IconError("a chunk with a bad CRC")
        pos = end
        kinds.append(kind)
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", body)
        elif kind == b"pHYs":
            phys = struct.unpack(">IIB", body)
        elif kind == b"IDAT":
            idat += body
    if header is None or header[2:] != (8, 6, 0, 0, 0):
        raise IconError("not RGBA, 8 bits, not interlaced")
    width, height = header[0], header[1]
    raw = zlib.decompress(idat)
    stride = 1 + width * 4
    if len(raw) != stride * height:
        raise IconError("the pixel data has the wrong length")
    rows = []
    for y in range(height):
        if raw[y * stride] != 0:
            raise IconError("a row with a filter other than 0")
        rows.append(raw[y * stride + 1 : (y + 1) * stride])
    return Png(width, height, kinds, phys, rows)


def same_file(path, rows):
    """True if the file at PATH has the structure of encode_png and the pixels of ROWS."""
    try:
        with open(path, "rb") as f:
            png = decode_png(f.read())
    except (OSError, IconError, zlib.error, struct.error):
        return False
    return (
        png.chunks == [b"IHDR", b"pHYs", b"IDAT", b"IEND"]
        and png.phys == PHYS
        and (png.width, png.height) == (len(rows[0]) // 4, len(rows))
        and png.rows == [bytes(row) for row in rows]
    )


def write_file(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)


class Canvas:
    """A sheet of opaque RGBA rows to paint cells on."""

    def __init__(self, width, height, background):
        pixel = bytes(background) + b"\xff"
        self.rows = [bytearray(pixel * width) for _ in range(height)]

    def fill(self, x, y, width, height, colour):
        block = (bytes(colour) + b"\xff") * width
        for row in self.rows[y : y + height]:
            row[4 * x : 4 * (x + width)] = block

    def paint(self, x, y, cells, step, colours, background):
        """Paint CELLS (rows of keys) STEP times enlarged at x, y; a transparent cell shows BACKGROUND."""
        table = {key: (bytes(rgb) + b"\xff") * step for key, rgb in colours.items()}
        table[TRANSPARENT] = (bytes(background) + b"\xff") * step
        for j, cells_row in enumerate(cells):
            line = b"".join(table[key] for key in cells_row)
            for i in range(step):
                self.rows[y + j * step + i][4 * x : 4 * (x + len(cells_row) * step)] = line


def silhouette(rows):
    """The sprite cut to one colour (rule P4): every opaque cell the same key."""
    return ["".join(TRANSPARENT if key == TRANSPARENT else "S" for key in row) for row in rows]


def composer_sheet():
    """The review sheet of the Composer sizes: 16, 32 and the 64 master at 1x and magnified, and the
    silhouettes of rule P4, each on white, on #f0f0f0 and on the dark wallpaper. Returns PNG bytes."""
    pad = 8
    sheet_rows = [
        [(sprite(size), step, PALETTE) for step in steps] for size, steps in ((16, (1, 4, 8)), (32, (1, 4, 8)))
    ]
    if 64 in MAPS:
        sheet_rows.append([(sprite(64), step, PALETTE) for step in (1, 4)])
    grey = {"S": SILHOUETTE}
    sheet_rows.append([(silhouette(sprite(size)), step, grey) for size, step in ((16, 1), (16, 8), (32, 1), (32, 4))])
    panel = max(sum(len(c) * step for c, step, _ in items) + pad * (len(items) + 1) for items in sheet_rows)
    height = pad + sum(max(len(c) * step for c, step, _ in items) + pad for items in sheet_rows)
    canvas = Canvas(3 * panel, height, WHITE)
    for column, background in enumerate((WHITE, GREY, WALLPAPER)):
        canvas.fill(column * panel, 0, panel, height, background)
        y = pad
        for items in sheet_rows:
            x = column * panel + pad
            for cells, step, colours in items:
                canvas.paint(x, y, cells, step, colours, background)
                x += len(cells) * step + pad
            y += max(len(c) * step for c, step, _ in items) + pad
    return encode_png(canvas.rows)


def navigator_sheet():
    """The review sheet of the Navigator group as it would ship (each file's own pixels, margins
    included) on the dark wallpaper, black, white and #f0f0f0, in a 2 by 2 grid. Returns PNG bytes."""
    pad = 8
    panel_w, panel_h = pad + 1024 + pad + 512 + pad, pad + 1024 + pad
    canvas = Canvas(2 * panel_w, 2 * panel_h, BLACK)
    # 1024 at the left; 512 and 300 stacked at its right, then 90 and 70 side by side beneath them.
    slots = {1024: (pad, pad), 512: (2 * pad + 1024, pad), 300: (2 * pad + 1024, 2 * pad + 512)}
    slots[90] = (2 * pad + 1024, 3 * pad + 512 + 300)
    slots[70] = (3 * pad + 1024 + 90, 3 * pad + 512 + 300)
    master = sprite(NAV_MASTER)
    for index, background in enumerate((WALLPAPER, BLACK, WHITE, GREY)):
        ox, oy = (index % 2) * panel_w, (index // 2) * panel_h
        canvas.fill(ox, oy, panel_w, panel_h, background)
        for icon in ICONS:
            if icon.group == "navigator":
                x, y = slots[icon.size]
                margin = (icon.size - NAV_MASTER * icon.step) // 2
                canvas.paint(ox + x + margin, oy + y + margin, master, icon.step, PALETTE, background)
    return encode_png(canvas.rows)


def main(argv=None):
    parser = argparse.ArgumentParser(description="Draw the AWOL projector driver's icons (docs/icons-design.md).")
    parser.add_argument("--out", metavar="DIR", default=REPO, help="root to write under (default: the repository)")
    parser.add_argument("--navigator", action="store_true", help="include the Navigator group (not shipped until K17)")
    parser.add_argument("--check", action="store_true", help="write nothing; exit 1 and name each file that differs")
    parser.add_argument("--inspect", metavar="DIR", help="also write the review sheets under DIR")
    args = parser.parse_args(argv)
    groups = SHIPPED + (("navigator",) if args.navigator and "navigator" not in SHIPPED else ())
    try:
        wanted = [(icon, os.path.join(args.out, icon.path), draw(icon)) for icon in ICONS if icon.group in groups]
        sheets = []
        if args.inspect:
            sheets = [("sheet.png", composer_sheet()), ("sheet_navigator.png", navigator_sheet())]
    except IconError as error:
        print("make_icons: %s" % error, file=sys.stderr)
        return 2
    differing = 0
    for icon, path, rows in wanted:
        current = same_file(path, rows)
        if args.check:
            print(("ok       " if current else "differs  ") + icon.path)
            differing += not current
        elif current:
            print("unchanged " + icon.path)
        else:
            write_file(path, encode_png(rows))
            print("wrote     " + icon.path)
    for name, data in sheets:
        path = os.path.join(args.inspect, name)
        write_file(path, data)
        print("sheet     " + path)
    if args.check:
        print("%d of %d icon files differ" % (differing, len(wanted)))
    return 1 if differing else 0


if __name__ == "__main__":
    sys.exit(main())
