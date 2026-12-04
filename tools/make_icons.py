#!/usr/bin/env python3
"""Check the AWOL projector driver's committed icons: the Composer pair and the Navigator set.

The contracts are docs/icons-design.md (sections 5 to 8) and docs/projector-driver-design.md section 4 (N1 to
N4). The icon is a render of the projector itself, a faceted low-poly figurine in its real grey (the owner's choice
of 2026-12-03), made by tools/icons/render_device.py: the 16 and 32 px pair for Composer and the five Navigator
sizes, 70, 90, 300, 512 and 1024 px, each rendered at its own size. That renderer needs numpy, which CI does not
install, and is run by hand when the art changes; the seven PNGs it writes are committed and are the source of
truth. This tool is standard library only, so that CI and tools/probes/build.sh can run it: it checks the committed
files' properties (section 5.1, the format, and the rules of section 6 and section 7.6 marked T), never their art,
and tools/build.sh does not run it.

    python3 tools/make_icons.py                   check the seven committed files (the same as --check)
    python3 tools/make_icons.py --check           the same, said explicitly
    python3 tools/make_icons.py --root DIR        check the files under DIR instead (DIR replaces the repository
                                                  root: DIR/src/awol_ltv3500/www/...)
    python3 tools/make_icons.py --navigator --out DIR
                                                  copy the Navigator set, checked, under DIR/src/awol_ltv3500/www/
                                                  icons/device/ (the probe builder's source for the K17 probes);
                                                  reads and checks only those five files
    python3 tools/make_icons.py --inspect DIR     also write the review sheets under DIR (never tracked):
                                                  sheet.png, the pair at 1x, 4x and 8x on the three backgrounds,
                                                  and navigator_<size>.png, each Navigator file at 100 % on
                                                  #f0f0f0 beside the same on the dark wallpaper

Exit status: 0 every file read passes (and the set was copied, with --navigator); 1 a file is missing or breaks a
rule, and nothing is written; 2 a usage error.

What a committed icon must be (icons-design 5.1): a PNG of exactly its size, RGBA with 8 bits a channel, not
interlaced, the chunks IHDR, pHYs (96 DPI), one IDAT and IEND and no other (no text, time, gamma, profile or other
metadata, so no path, date or tool name travels in the file), filter type 0 on every row and every fully
transparent pixel (0, 0, 0, 0), so that its bytes are a function of its pixels alone (the renderer writes exactly
that, through encode_png below). Soft alpha is allowed (an anti-aliased edge and a soft ground shadow), but no icon
is empty or a filled square: at least MIN_OPAQUE of its pixels are opaque and MIN_CLEAR fully transparent, its
opaque pixels are one 4-connected object, and their mean colour is a mid-tone that holds MIN_CONTRAST against
white, #f0f0f0 and the dark Navigator wallpaper (R5, R6, R8). Beyond that the two groups differ:

- the pair (R5, R7) fills its canvas: its top corners are transparent and its opaque pixels' box spans MIN_WIDTH
  of the canvas's width and MIN_HEIGHT of its height;
- the Navigator set (icons-design 7.6, N3) sits in Snap One's template box with a soft shadow beneath: its border
  is transparent all round (nothing is clipped at the canvas's edge), its opaque pixels span NAV_WIDTH of the
  canvas's width, centred across, their rows lie inside the template box (TEMPLATE_ROWS) with the base below the
  centre, and at least NAV_MIN_SHADOW of the canvas below them is partly transparent, the shadow.

Parallelism (the owner's rule to look at it for every tool): looked at and left serial. The check reads seven files
with byte-level scans (runs of a row's alpha, not pixel by pixel), about a second in all, and JOBS is not read.
"""

import argparse
import collections
import os
import re
import struct
import sys
import zlib

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WWW = "src/awol_ltv3500/www"

# The files the driver ships and driver.xml declares (icons-design section 2), by size: the Composer pair, named by
# <small>, <large> and the proxy's images, and the Navigator set, named by navigator_display_option's display_icons
# (projector-driver-design F4 and N1).
COMPOSER = {
    16: WWW + "/images/devices_sm/awol_ltv3500_16.png",
    32: WWW + "/images/devices_lg/awol_ltv3500_32.png",
}
NAVIGATOR = {size: WWW + "/icons/device/experience_%d.png" % size for size in (70, 90, 300, 512, 1024)}
ICONS = {**COMPOSER, **NAVIGATOR}
# The groups the package ships (both since 2.0, projector-driver-design section 4).
SHIPPED = ("composer", "navigator")

SIGNATURE = b"\x89PNG\r\n\x1a\n"
CHUNKS = [b"IHDR", b"pHYs", b"IDAT", b"IEND"]
PHYS = (3780, 3780, 1)  # 96 DPI: pixels per metre in x and y, unit metre (icons-design 5.1, FUND 19)
CLEAR = b"\x00\x00\x00\x00"

# The property rules of icons-design section 6 (R5 to R8) and section 7.6 (N3); the test restates them.
MIN_OPAQUE = 0.25  # of the pixels, alpha 255 (both groups)
MIN_CLEAR = 0.10  # of the pixels, alpha 0 (both groups)
MIN_WIDTH = 7 / 8  # of the canvas: the pair's opaque pixels' bounding box
MIN_HEIGHT = 1 / 2
MIN_CONTRAST = 3.0  # the opaque pixels' mean colour against each background (the WCAG ratio, as a yardstick)
BACKGROUNDS = {"white": (255, 255, 255), "#f0f0f0": (240, 240, 240), "the dark wallpaper": (24, 30, 44)}
# The Navigator set: Snap One's OS 3 template puts the art in an 888 px box on the 1024 canvas, 68 from each side
# and 32 from the top (research 12 section 4); the owner's Watch list shows the stock art filling 75 to 90 % of
# its frame. So the art spans NAV_WIDTH of the width, centred within CENTRE_SLACK pixels (one pixel at least,
# for the rounding at 70 px), and its rows lie within TEMPLATE_ROWS (fractions of the canvas, one pixel of slack).
NAV_WIDTH = (0.75, 0.90)
CENTRE_SLACK = 0.01
TEMPLATE_ROWS = (32 / 1024, 920 / 1024)
NAV_MIN_SHADOW = 0.005  # of the canvas: partly transparent pixels below the art, the soft contact shadow

IS_CLEAR = bytes([255] + [0] * 255)  # bytes.translate: 0xff where the alpha is 0, else 0
OPAQUE_RUN = re.compile(rb"\xff+")
ALPHA_RUN = re.compile(rb"\x00+|\xff+|[\x01-\xfe]+")


class IconError(Exception):
    """A file that cannot be read as a PNG at all."""


Png = collections.namedtuple("Png", "width height chunks header phys filters rows")


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)


def encode_png(rows):
    """A PNG of RGBA ROWS (bytes, width * 4 each): IHDR, pHYs, one IDAT, IEND, filter 0 on every row, nothing else.

    Transparent pixels must already be (0, 0, 0, 0). tools/icons/render_device.py writes through this."""
    width, height = len(rows[0]) // 4, len(rows)
    raw = b"".join(b"\x00" + bytes(row) for row in rows)
    return (
        SIGNATURE
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
        + chunk(b"pHYs", struct.pack(">IIB", *PHYS))
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )


def decode_png(data):
    """The chunks and, for an 8-bit RGBA file with filter 0 on every row, the pixel rows; IconError if unreadable.

    rows is None for any other kind of PNG, or when a row uses another filter (filters says which were found)."""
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
            raise IconError("the %s chunk has a bad CRC" % kind.decode("latin-1"))
        pos = end
        kinds.append(kind)
        if kind == b"IHDR" and len(body) == 13:
            header = struct.unpack(">IIBBBBB", body)
        elif kind == b"pHYs" and len(body) == 9:
            phys = struct.unpack(">IIB", body)
        elif kind == b"IDAT":
            idat += body
    if header is None:
        raise IconError("no IHDR chunk")
    width, height, depth, colour, _, _, interlace = header
    if (depth, colour, interlace) != (8, 6, 0):
        return Png(width, height, kinds, header, phys, set(), None)
    try:
        raw = zlib.decompress(idat)
    except zlib.error as error:
        raise IconError("the pixel data does not decompress (%s)" % error) from None
    stride = 1 + width * 4
    if len(raw) != stride * height:
        raise IconError("the pixel data has the wrong length")
    filters = {raw[y * stride] for y in range(height)}
    rows = [raw[y * stride + 1 : (y + 1) * stride] for y in range(height)] if filters == {0} else None
    return Png(width, height, kinds, header, phys, filters, rows)


def luminance(colour):
    def part(value):
        value /= 255
        return value / 12.92 if value <= 0.03928 else ((value + 0.055) / 1.055) ** 2.4

    r, g, b = (part(v) for v in colour)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    high, low = sorted((luminance(a), luminance(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


def objects(runs_by_row):
    """The number of 4-connected objects made of RUNS_BY_ROW, a list per row of the [start, end) runs of a mask.

    Each run is a node; a run touches the runs of the row above it that overlap it in x (a union-find)."""
    parent = []

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    above = []
    for runs in runs_by_row:
        here, j = [], 0
        for start, end in runs:
            node = len(parent)
            parent.append(node)
            while j < len(above) and above[j][1] <= start:
                j += 1
            k = j
            while k < len(above) and above[k][0] < end:
                a, b = root(node), root(above[k][2])
                if a != b:
                    parent[a] = b
                k += 1
            here.append((start, end, node))
        above = here
    return len({root(i) for i in range(len(parent))})


Picture = collections.namedtuple("Picture", "size opaque clear dirty runs box mean border soft_below")


def picture(rows, size):
    """What the rules need of SIZE x SIZE RGBA ROWS, from byte-level scans of each row's alpha."""
    opaque = clear = 0
    dirty = False
    runs, sums = [], [0, 0, 0]
    for row in rows:
        alpha = row[3::4]
        clear += alpha.count(0)
        mask = int.from_bytes(alpha.translate(IS_CLEAR), "big")
        if mask and any(int.from_bytes(row[c::4], "big") & mask for c in range(3)):
            dirty = True
        line = [m.span() for m in OPAQUE_RUN.finditer(alpha)]
        runs.append(line)
        for start, end in line:
            opaque += end - start
            for c in range(3):
                sums[c] += sum(row[4 * start + c : 4 * end : 4])
    filled = [y for y, line in enumerate(runs) if line]
    box = mean = soft_below = None
    if filled:
        left = min(line[0][0] for line in runs if line)
        right = max(line[-1][1] for line in runs if line) - 1
        box = (left, filled[0], right, filled[-1])
        mean = tuple(total / opaque for total in sums)
        soft_below = sum(size - row[3::4].count(0) - row[3::4].count(255) for row in rows[filled[-1] + 1 :])
    edges = (rows[0][3::4], rows[-1][3::4], bytes(row[3] for row in rows), bytes(row[-1] for row in rows))
    border = any(edge.count(0) != size for edge in edges)
    return Picture(size, opaque, clear, dirty, runs, box, mean, border, soft_below)


def problems(data, size):
    """What is wrong with DATA as the committed SIZE px icon, one sentence each; [] when nothing is.

    SIZE 16 or 32 is held to the pair's rules, any other size to the Navigator set's."""
    try:
        png = decode_png(data)
    except IconError as error:
        return [str(error)]
    found = []
    if png.chunks != CHUNKS:
        found.append(
            "chunks %s, not exactly %s (no text, time, gamma, profile or other metadata; one IDAT)"
            % (" ".join(k.decode("latin-1") for k in png.chunks), " ".join(k.decode() for k in CHUNKS))
        )
    if (png.width, png.height) != (size, size):
        found.append("%dx%d, not %dx%d" % (png.width, png.height, size, size))
    depth, colour, compression, filter_method, interlace = png.header[2:]
    if (depth, colour, compression, filter_method) != (8, 6, 0, 0):
        found.append("bit depth %d and colour type %d, not 8-bit RGBA (depth 8, colour type 6)" % (depth, colour))
    if interlace:
        found.append("interlaced")
    if png.phys != PHYS:
        found.append("pHYs %s, not %s (96 DPI, FUND 19)" % (png.phys, PHYS))
    if png.rows is None and png.filters:
        found.append("row filters %s, not 0 on every row" % sorted(png.filters))
    if found:
        return found
    pic = picture(png.rows, size)
    total = size * size
    if pic.dirty:
        found.append("a fully transparent pixel that is not (0, 0, 0, 0)")
    if pic.opaque < MIN_OPAQUE * total:
        found.append("%d of %d pixels opaque, fewer than %d %%" % (pic.opaque, total, MIN_OPAQUE * 100))
    if pic.clear < MIN_CLEAR * total:
        found.append(
            "%d of %d pixels transparent, fewer than %d %%: a filled square" % (pic.clear, total, MIN_CLEAR * 100)
        )
    navigator = size not in COMPOSER
    if navigator and pic.border:
        found.append("the border is not transparent all round: the art or its shadow is clipped at the edge (N3)")
    if not navigator and (png.rows[0][3] or png.rows[0][-1]):
        found.append("a top corner is not transparent")
    if not pic.opaque:
        return found
    count = objects(pic.runs)
    if count != 1:
        found.append("the opaque pixels are %d objects, not one" % count)
    left, top, right, bottom = pic.box
    width, height = right - left + 1, bottom - top + 1
    if navigator:
        found += placement(pic, size, left, top, right, bottom, width)
    elif width < MIN_WIDTH * size or height < MIN_HEIGHT * size:
        found.append(
            "the opaque pixels span %dx%d, less than %g by %g of the canvas" % (width, height, MIN_WIDTH, MIN_HEIGHT)
        )
    for name, background in BACKGROUNDS.items():
        ratio = contrast(pic.mean, background)
        if ratio < MIN_CONTRAST:
            found.append("the mean colour holds %.2f:1 against %s, under %g:1" % (ratio, name, MIN_CONTRAST))
    return found


def placement(pic, size, left, top, right, bottom, width):
    """The Navigator set's rules of where the art sits (icons-design 7.6, N3)."""
    found = []
    low, high = NAV_WIDTH
    if not low * size <= width <= high * size:
        found.append(
            "the art spans %d of %d pixels across (%.1f %%), not %d to %d %% (N3)"
            % (width, size, 100.0 * width / size, low * 100, high * 100)
        )
    margins = (left, size - 1 - right)
    if abs(margins[0] - margins[1]) > max(1, CENTRE_SLACK * size):
        found.append("the art is not centred across: %d pixels clear on the left, %d on the right" % margins)
    first, last = (round(edge * size) for edge in TEMPLATE_ROWS)
    if top < first - 1 or bottom > last + 1:
        found.append("the art's rows %d to %d leave the template box, rows %d to %d (N3)" % (top, bottom, first, last))
    if 2 * bottom < size:
        found.append("the art's base, row %d, is above the canvas's centre (N3)" % bottom)
    if pic.soft_below < NAV_MIN_SHADOW * size * size:
        found.append(
            "%d partly transparent pixels below the art, fewer than %.1f %% of the canvas: no soft shadow (N3)"
            % (pic.soft_below, NAV_MIN_SHADOW * 100)
        )
    return found


def read_file(path):
    """The bytes at PATH, or None if it is missing, a link or not a file."""
    if os.path.islink(path) or not os.path.isfile(path):
        return None
    with open(path, "rb") as f:
        return f.read()


def checked(root, size):
    """(bytes, rows, problems) of the committed SIZE px icon under ROOT; rows is None when there are problems."""
    data = read_file(os.path.join(root, ICONS[size]))
    if data is None:
        return None, None, ["is missing, not a file or a link"]
    found = problems(data, size)
    return data, (None if found else decode_png(data).rows), found


def composite(rows, background, step):
    """RGBA ROWS over an opaque BACKGROUND, enlarged STEP times: opaque RGBA rows. Runs of a clear or an opaque
    alpha are copied whole; only the partly transparent pixels are mixed one by one."""
    out, behind = [], bytes(background) + b"\xff"
    for row in rows:
        alpha, line = row[3::4], bytearray()
        for run in ALPHA_RUN.finditer(alpha):
            start, end = run.span()
            if alpha[start] == 0:
                line += behind * ((end - start) * step)
            elif alpha[start] == 255 and step == 1:
                line += row[4 * start : 4 * end]
            else:
                for i in range(start, end):
                    r, g, b, a = row[4 * i : 4 * i + 4]
                    mixed = bytes(
                        (fg * a + bg * (255 - a) + 127) // 255 for fg, bg in zip((r, g, b), background, strict=True)
                    )
                    line += (mixed + b"\xff") * step
        out.extend([bytes(line)] * step)
    return out


def review_sheet(pair):
    """The review sheet: the 16 and 32 px icons at 1x, 4x and 8x on white, #f0f0f0 and the dark wallpaper, one
    panel per background, side by side. PAIR is {size: rows}. Returns the bytes of an opaque PNG."""
    pad, steps = 8, (1, 4, 8)
    panel_w = pad + sum(32 * step + pad for step in steps)
    height = pad + sum(size * steps[-1] + pad for size in pair)
    panels = []
    for background in BACKGROUNDS.values():
        panel = [bytearray((bytes(background) + b"\xff") * panel_w) for _ in range(height)]
        y = pad
        for size, rows in sorted(pair.items()):
            x = pad
            for step in steps:
                for j, line in enumerate(composite(rows, background, step)):
                    panel[y + j][4 * x : 4 * x + len(line)] = line
                x += 32 * step + pad
            y += size * steps[-1] + pad
        panels.append(panel)
    return encode_png([b"".join(bytes(panel[y]) for panel in panels) for y in range(height)])


def navigator_sheet(rows):
    """One Navigator file at 100 % on #f0f0f0 beside the same on the dark wallpaper: the bytes of an opaque PNG."""
    light = composite(rows, BACKGROUNDS["#f0f0f0"], 1)
    dark = composite(rows, BACKGROUNDS["the dark wallpaper"], 1)
    return encode_png([a + b for a, b in zip(light, dark, strict=True)])


def write_file(path, data):
    """Write DATA at PATH unless it already holds exactly that; True if it wrote."""
    if read_file(path) == data:
        return False
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)
    return True


def usage(message):
    print("make_icons: %s (see --help)" % message, file=sys.stderr)
    return 2


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Check the AWOL projector driver's committed icons, the Composer pair and the Navigator set"
        " (docs/icons-design.md); with --navigator, copy the checked Navigator set for the probe builder."
    )
    parser.add_argument("--check", action="store_true", help="check the seven committed files (the default)")
    parser.add_argument(
        "--root", metavar="DIR", default=REPO, help="read the files under DIR (default: the repository)"
    )
    parser.add_argument("--navigator", action="store_true", help="copy the checked Navigator set (needs --out)")
    parser.add_argument("--out", metavar="DIR", help="where --navigator copies to (DIR replaces the repository root)")
    parser.add_argument("--inspect", metavar="DIR", help="also write the review sheets under DIR")
    args = parser.parse_args(argv)
    if args.navigator and not args.out:
        return usage("--navigator needs --out DIR, the root the five files are copied under")
    if args.out and not args.navigator:
        return usage("--out is where --navigator copies to; the check reads the files under --root")
    if args.navigator and args.check:
        return usage("--navigator checks only the five files it copies; run --check on its own")
    sizes = sorted(NAVIGATOR) if args.navigator else sorted(ICONS)
    files, failed = {}, 0
    for size in sizes:
        data, rows, found = checked(args.root, size)
        if found:
            failed += 1
            for problem in found:
                print("problem  %s: %s" % (ICONS[size], problem), file=sys.stderr)
        else:
            files[size] = (data, rows)
            print("ok       %s" % ICONS[size])
    if not args.navigator:
        print("%d of %d icon files have problems" % (failed, len(sizes)))
    if failed:
        return 1
    if args.inspect and set(files) != set(ICONS):
        for size in sorted(set(ICONS) - set(files)):
            data, rows, found = checked(args.root, size)
            if found:
                print("make_icons: the review sheets need every icon to pass the check", file=sys.stderr)
                return 1
            files[size] = (data, rows)
    if args.navigator:
        for size in sorted(NAVIGATOR):
            wrote = write_file(os.path.join(args.out, NAVIGATOR[size]), files[size][0])
            print(("copied   " if wrote else "unchanged ") + NAVIGATOR[size])
    if args.inspect:
        sheets = [("sheet.png", review_sheet({size: files[size][1] for size in COMPOSER}))]
        sheets += [("navigator_%d.png" % size, navigator_sheet(files[size][1])) for size in sorted(NAVIGATOR)]
        for name, data in sheets:
            path = os.path.join(args.inspect, name)
            write_file(path, data)
            print("sheet    " + path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
