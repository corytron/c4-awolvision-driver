#!/usr/bin/env python3
"""Check the AWOL projector driver's committed icons, and draw the K17 probe's Navigator group from them.

The contract is docs/icons-design.md (sections 5 to 8). Since the owner's choice of 2026-12-03 the icon is a
render of the projector itself, a faceted low-poly figurine in its real grey, made by tools/icons/render_device.py.
That renderer needs numpy, which CI does not install, and is run by hand when the art changes; the two PNGs it
writes are committed and are the source of truth. This tool is standard library only, so that CI and
tools/probes/build.sh can run it: it checks the committed files' properties (section 5.1, the format, and the
rules of section 6 marked T), never their art, and tools/build.sh does not run it.

    python3 tools/make_icons.py                   check the committed pair (the same as --check)
    python3 tools/make_icons.py --check           the same, said explicitly
    python3 tools/make_icons.py --root DIR        check the pair under DIR instead (DIR replaces the repository
                                                  root: DIR/src/awol_projector/www/images/...)
    python3 tools/make_icons.py --navigator --out DIR
                                                  write the Navigator group under DIR/src/awol_projector/www/icons/
                                                  device/: whole-number enlargements of the committed 32 px icon,
                                                  the K17 probe's (section 7.6); reads and checks only that file
    python3 tools/make_icons.py --inspect DIR     also write the review sheet under DIR (never tracked)

Exit status: 0 every file read passes (and the group was written, with --navigator); 1 a file is missing or
breaks a rule, and nothing is written; 2 a usage error.

What a committed icon must be (icons-design 5.1, and R5 to R8 of section 6): a PNG of exactly its size, RGBA with
8 bits a channel, not interlaced, the chunks IHDR, pHYs (96 DPI), one IDAT and IEND and no other (no text, time,
gamma, profile or other metadata, so no path, date or tool name travels in the file), filter type 0 on every row
and every fully transparent pixel (0, 0, 0, 0), so that its bytes are a function of its pixels alone (the
renderer writes exactly that, through encode_png below). Soft alpha is allowed, as the Hue drivers' icons have it
(an anti-aliased edge and a soft ground shadow), but the icon is neither empty nor a filled square: at least
MIN_OPAQUE of its pixels are opaque and MIN_CLEAR fully transparent, its top corners are transparent, its opaque
pixels are one 4-connected object whose box spans MIN_WIDTH of the canvas's width and MIN_HEIGHT of its height,
and their mean colour is a mid-tone that holds MIN_CONTRAST against white, #f0f0f0 and the dark Navigator
wallpaper.

Parallelism (the owner's rule to look at it for every tool): looked at and left serial. The check reads two small
files, and the Navigator group, the largest work, takes well under a second; JOBS is not read.
"""

import argparse
import collections
import os
import struct
import sys
import zlib

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WWW = "src/awol_projector/www"

# The pair the driver ships and driver.xml declares (icons-design section 2), by size.
COMPOSER = {
    16: WWW + "/images/devices_sm/awol_projector_16.png",
    32: WWW + "/images/devices_lg/awol_projector_32.png",
}
# The Navigator group: drawn for the K17 probe, not shipped until K17 says Navigator uses it (icons-design I4 and
# section 10). Each file is the committed 32 px icon enlarged k times and centred (section 7.6).
NAV_MASTER = 32
NAV_STEPS = {70: 2, 90: 2, 300: 7, 512: 12, 1024: 24}
NAVIGATOR = {size: WWW + "/icons/device/experience_%d.png" % size for size in NAV_STEPS}
# The groups the package ships; "navigator" joins only after K17 (icons-design I4).
SHIPPED = ("composer",)

SIGNATURE = b"\x89PNG\r\n\x1a\n"
CHUNKS = [b"IHDR", b"pHYs", b"IDAT", b"IEND"]
PHYS = (3780, 3780, 1)  # 96 DPI: pixels per metre in x and y, unit metre (icons-design 5.1, FUND 19)
CLEAR = b"\x00\x00\x00\x00"

# The property rules of icons-design section 6 (R5 to R8); the test restates them.
MIN_OPAQUE = 0.25  # of the pixels, alpha 255
MIN_CLEAR = 0.10  # of the pixels, alpha 0
MIN_WIDTH = 7 / 8  # of the canvas: the opaque pixels' bounding box
MIN_HEIGHT = 1 / 2
MIN_CONTRAST = 3.0  # the opaque pixels' mean colour against each background (the WCAG ratio, as a yardstick)
BACKGROUNDS = {"white": (255, 255, 255), "#f0f0f0": (240, 240, 240), "the dark wallpaper": (24, 30, 44)}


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


def regions(cells):
    """The number of 4-connected regions of CELLS, a set of (x, y)."""
    seen, count = set(), 0
    for start in sorted(cells):
        if start in seen:
            continue
        count += 1
        seen.add(start)
        stack = [start]
        while stack:
            x, y = stack.pop()
            for near in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                if near in cells and near not in seen:
                    seen.add(near)
                    stack.append(near)
    return count


def problems(data, size):
    """What is wrong with DATA as the committed SIZE px icon, one sentence each; [] when nothing is."""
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
    pixels = [tuple(row[i : i + 4]) for row in png.rows for i in range(0, len(row), 4)]
    total = len(pixels)
    if any(p[3] == 0 and p != (0, 0, 0, 0) for p in pixels):
        found.append("a fully transparent pixel that is not (0, 0, 0, 0)")
    opaque = {(i % size, i // size) for i, p in enumerate(pixels) if p[3] == 255}
    clear = sum(1 for p in pixels if p[3] == 0)
    if len(opaque) < MIN_OPAQUE * total:
        found.append("%d of %d pixels opaque, fewer than %d %%" % (len(opaque), total, MIN_OPAQUE * 100))
    if clear < MIN_CLEAR * total:
        found.append("%d of %d pixels transparent, fewer than %d %%: a filled square" % (clear, total, MIN_CLEAR * 100))
    if pixels[0][3] or pixels[size - 1][3]:
        found.append("a top corner is not transparent")
    if not opaque:
        return found
    objects = regions(opaque)
    if objects != 1:
        found.append("the opaque pixels are %d objects, not one" % objects)
    xs, ys = [x for x, _ in opaque], [y for _, y in opaque]
    width, height = max(xs) - min(xs) + 1, max(ys) - min(ys) + 1
    if width < MIN_WIDTH * size or height < MIN_HEIGHT * size:
        found.append(
            "the opaque pixels span %dx%d, less than %g by %g of the canvas" % (width, height, MIN_WIDTH, MIN_HEIGHT)
        )
    mean = tuple(sum(pixels[x + y * size][c] for x, y in opaque) / len(opaque) for c in range(3))
    for name, background in BACKGROUNDS.items():
        ratio = contrast(mean, background)
        if ratio < MIN_CONTRAST:
            found.append("the mean colour holds %.2f:1 against %s, under %g:1" % (ratio, name, MIN_CONTRAST))
    return found


def read_file(path):
    """The bytes at PATH, or None if it is missing, a link or not a file."""
    if os.path.islink(path) or not os.path.isfile(path):
        return None
    with open(path, "rb") as f:
        return f.read()


def checked(root, size):
    """(rows, problems) of the committed SIZE px icon under ROOT; rows is None when there are problems."""
    data = read_file(os.path.join(root, COMPOSER[size]))
    if data is None:
        return None, ["is missing, not a file or a link"]
    found = problems(data, size)
    return (None if found else decode_png(data).rows), found


def enlarge(rows, step, canvas):
    """RGBA ROWS enlarged STEP times by nearest neighbour, centred on a CANVAS square of (0, 0, 0, 0)."""
    free = canvas - len(rows) * step
    if free < 0 or free % 2:
        raise ValueError("%d pixels enlarged %d times do not centre on %d" % (len(rows), step, canvas))
    margin = CLEAR * (free // 2)
    blank = CLEAR * canvas
    out = [blank] * (free // 2)
    for row in rows:
        line = margin + b"".join(row[i : i + 4] * step for i in range(0, len(row), 4)) + margin
        out.extend([line] * step)
    out.extend([blank] * (free // 2))
    return out


def composite(rows, background, step):
    """RGBA ROWS over an opaque BACKGROUND, enlarged STEP times: opaque RGBA rows."""
    out = []
    for row in rows:
        line = bytearray()
        for i in range(0, len(row), 4):
            r, g, b, a = row[i : i + 4]
            mixed = bytes((fg * a + bg * (255 - a) + 127) // 255 for fg, bg in zip((r, g, b), background, strict=True))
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
        description="Check the AWOL projector driver's committed icons (docs/icons-design.md); with --navigator,"
        " draw the K17 probe's Navigator group from the 32 px icon."
    )
    parser.add_argument("--check", action="store_true", help="check the committed pair (the default)")
    parser.add_argument("--root", metavar="DIR", default=REPO, help="read the pair under DIR (default: the repository)")
    parser.add_argument("--navigator", action="store_true", help="write the Navigator group (needs --out)")
    parser.add_argument("--out", metavar="DIR", help="where --navigator writes (DIR replaces the repository root)")
    parser.add_argument("--inspect", metavar="DIR", help="also write the review sheet under DIR")
    args = parser.parse_args(argv)
    if args.navigator and not args.out:
        return usage("--navigator needs --out DIR: the group is not shipped until K17 (icons-design I4)")
    if args.out and not args.navigator:
        return usage("--out is where --navigator writes; the check reads the pair under --root")
    if args.navigator and args.check:
        return usage("--navigator checks only its source, the 32 px icon; run --check on its own")
    sizes = (NAV_MASTER,) if args.navigator else tuple(sorted(COMPOSER))
    pair, failed = {}, 0
    for size in sizes:
        rows, found = checked(args.root, size)
        if found:
            failed += 1
            for problem in found:
                print("problem  %s: %s" % (COMPOSER[size], problem), file=sys.stderr)
        else:
            pair[size] = rows
            print("ok       %s" % COMPOSER[size])
    if not args.navigator:
        print("%d of %d icon files have problems" % (failed, len(sizes)))
    if failed:
        return 1
    if args.inspect and set(pair) != set(COMPOSER):
        pair.update({size: checked(args.root, size)[0] for size in COMPOSER if size not in pair})
        if any(rows is None for rows in pair.values()):
            print("make_icons: the review sheet needs both icons to pass the check", file=sys.stderr)
            return 1
    if args.navigator:
        for size, step in NAV_STEPS.items():
            wrote = write_file(
                os.path.join(args.out, NAVIGATOR[size]), encode_png(enlarge(pair[NAV_MASTER], step, size))
            )
            print(("wrote    " if wrote else "unchanged ") + NAVIGATOR[size])
    if args.inspect:
        path = os.path.join(args.inspect, "sheet.png")
        write_file(path, review_sheet(pair))
        print("sheet    " + path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
