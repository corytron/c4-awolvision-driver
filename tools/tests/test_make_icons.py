"""Unit tests for tools/make_icons.py: the checks of docs/icons-design.md section 8.4.

Standard library only, so that CI runs them: CI installs no numpy, and tools/icons/render_device.py, which needs
it, is never imported here. The PNG reader and writer here are the test's own (chunk walk, CRC, zlib, filter 0),
and so is every measure of a picture (a flood fill where the tool joins runs, pixel loops where it scans bytes),
so the tool's are not trusted to check themselves. What is read: the committed PNGs under src/awol_ltv3500/www/,
driver.xml, and the files of src/ and tools/; what is written: temporary directories only.

The paths, the sizes, the template box and the property thresholds are restated here on purpose: a change of one
needs a change of this file as well, so that it is seen.

Run: python3 -B -m unittest discover -s tools/tests -p test_make_icons.py -v
"""

import contextlib
import io
import math
import os
import re
import shutil
import struct
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zlib

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(TOOLS)
sys.path.insert(0, TOOLS)

import make_icons  # noqa: E402

PACKAGE = "awol_ltv3500"
WWW = os.path.join(REPO, "src", PACKAGE, "www")
DRIVER_XML = os.path.join(REPO, "src", PACKAGE, "driver.xml")
RENDERER = os.path.join(TOOLS, "icons", "render_device.py")

SIGNATURE = b"\x89PNG\r\n\x1a\n"
SMALL = "images/devices_sm/awol_ltv3500_16.png"
LARGE = "images/devices_lg/awol_ltv3500_32.png"
COMPOSER = {16: SMALL, 32: LARGE}
NAVIGATOR = {size: "icons/device/experience_%d.png" % size for size in (70, 90, 300, 512, 1024)}
ICONS = {**COMPOSER, **NAVIGATOR}
CHUNKS = [b"IHDR", b"pHYs", b"IDAT", b"IEND"]
PHYS = (3780, 3780, 1)
# icons-design section 6, R5 to R8 (both groups, but R7 the pair's only)
MIN_OPAQUE, MIN_CLEAR, MIN_WIDTH, MIN_HEIGHT, MIN_CONTRAST = 0.25, 0.10, 7 / 8, 1 / 2, 3.0
BACKGROUNDS = {"white": (255, 255, 255), "#f0f0f0": (240, 240, 240), "the dark wallpaper": (24, 30, 44)}
# icons-design 13, R27 (R8 for the dark figure of round 5's second pass): on the dark wallpaper the mean colour holds
# 1.5:1 and the lightest tenth of the opaque pixels (the lit facets) 3:1; on white and #f0f0f0 the mean holds 3:1
DARK, MIN_DARK_MEAN, LIT_SHARE = "the dark wallpaper", 1.5, 0.1
# icons-design 7.6 and 13 (R28), projector-driver-design N3: the Navigator set zoomed in past the width of Snap
# One's template box (888 of 1024), 90 to 97 % of the width, centred, its rows inside the box's rows (32 to 920 of
# 1024), a soft shadow beneath
NAV_WIDTH, CENTRE_SLACK, TEMPLATE_ROWS, NAV_MIN_SHADOW = (0.90, 0.97), 0.01, (32 / 1024, 920 / 1024), 0.005
# icons-design 13 (round 5, #50), R21: flat-shaded facets, no grain: from 300 px up, at least half of the opaque
# pixels have exactly the RGBA of their four neighbours
FLAT_FROM, MIN_FLAT = 300, 0.5
CLEAR = (0, 0, 0, 0)


class Png:
    """A decoded 8-bit RGBA PNG: rows are bytes of RGBA, so that large images are cheap to compare."""

    def __init__(self, data):
        if data[:8] != SIGNATURE:
            raise ValueError("not a PNG")
        pos, self.chunks, bodies = 8, [], []
        while pos < len(data):
            (length,) = struct.unpack(">I", data[pos : pos + 4])
            kind, body = data[pos + 4 : pos + 8], data[pos + 8 : pos + 8 + length]
            (crc,) = struct.unpack(">I", data[pos + 8 + length : pos + 12 + length])
            if crc != zlib.crc32(kind + body) & 0xFFFFFFFF:
                raise ValueError("bad CRC in %r" % kind)
            self.chunks.append(kind)
            bodies.append(body)
            pos += 12 + length
        by_kind = dict(zip(self.chunks, bodies, strict=True))
        self.width, self.height, self.depth, self.colour, self.compression, self.filter_method, self.interlace = (
            struct.unpack(">IIBBBBB", by_kind[b"IHDR"])
        )
        self.phys = struct.unpack(">IIB", by_kind[b"pHYs"]) if b"pHYs" in by_kind else None
        raw = zlib.decompress(b"".join(b for k, b in zip(self.chunks, bodies, strict=True) if k == b"IDAT"))
        stride = 1 + self.width * 4
        if len(raw) != stride * self.height:
            raise ValueError("the pixel data has the wrong length")
        self.filters = {raw[y * stride] for y in range(self.height)}
        self.rows = [raw[y * stride + 1 : (y + 1) * stride] for y in range(self.height)]

    def pixel(self, x, y):
        return tuple(self.rows[y][4 * x : 4 * x + 4])

    def pixels(self):
        return [self.pixel(x, y) for y in range(self.height) for x in range(self.width)]


def load(path):
    with open(path, "rb") as f:
        return Png(f.read())


def committed_path(size):
    return os.path.join(WWW, *ICONS[size].split("/"))


CACHE = {}


def committed(size):
    if size not in CACHE:
        CACHE[size] = load(committed_path(size))
    return CACHE[size]


class Measure:
    """The test's own measures of a picture, pixel by pixel (a flood fill for the objects)."""

    def __init__(self, png):
        self.size = size = png.width
        alpha = bytearray(size * size)
        self.dirty = 0
        sums, opaque = [0, 0, 0], []
        for y, row in enumerate(png.rows):
            for x in range(size):
                r, g, b, a = row[4 * x : 4 * x + 4]
                alpha[y * size + x] = a
                if a == 0 and (r or g or b):
                    self.dirty += 1
                elif a == 255:
                    opaque.append(y * size + x)
                    sums[0] += r
                    sums[1] += g
                    sums[2] += b
        self.alpha = alpha
        self.opaque = len(opaque)
        self.clear = alpha.count(0)
        self.mean = tuple(total / max(len(opaque), 1) for total in sums)
        self.lit = self.lit_mean(png, opaque)
        xs = [i % size for i in opaque] or [0]
        ys = [i // size for i in opaque] or [0]
        self.left, self.right, self.top, self.bottom = min(xs), max(xs), min(ys), max(ys)
        self.objects = self.flood(set(opaque))
        self.soft_below = sum(0 < a < 255 for a in alpha[(self.bottom + 1) * size :])
        self.flat = self.flat_share(png.rows) if size >= FLAT_FROM else None

    def flat_share(self, rows):
        """The share of the opaque pixels whose RGBA equals that of the four pixels round them, pixel by pixel."""
        size, flat = self.size, 0
        for y in range(1, size - 1):
            above, row, below = rows[y - 1], rows[y], rows[y + 1]
            for x in range(1, size - 1):
                i = 4 * x
                p = row[i : i + 4]
                if p[3] == 255 and p == above[i : i + 4] == below[i : i + 4] == row[i - 4 : i] == row[i + 4 : i + 8]:
                    flat += 1
        return flat / max(self.opaque, 1)

    def lit_mean(self, png, opaque):
        """The mean colour of the lightest LIT_SHARE of the opaque pixels (at least one), each pixel sorted by its
        relative luminance and then by its (r, g, b)."""
        size = self.size
        colours = [tuple(png.rows[i // size][4 * (i % size) : 4 * (i % size) + 3]) for i in opaque]
        colours.sort(key=lambda rgb: (luminance(rgb), rgb), reverse=True)
        lit = colours[: max(1, math.ceil(round(LIT_SHARE * len(colours), 6)))] or [(0, 0, 0)]
        return tuple(sum(rgb[c] for rgb in lit) / len(lit) for c in range(3))

    def flood(self, cells):
        size, count = self.size, 0
        seen = bytearray(size * size)
        for start in cells:
            if seen[start]:
                continue
            count += 1
            seen[start] = 1
            stack = [start]
            while stack:
                i = stack.pop()
                x = i % size
                for near, ok in ((i - 1, x > 0), (i + 1, x < size - 1), (i - size, i >= size), (i + size, True)):
                    if ok and near < size * size and near in cells and not seen[near]:
                        seen[near] = 1
                        stack.append(near)
        return count

    def border(self):
        size, a = self.size, self.alpha
        edge = list(a[:size]) + list(a[-size:]) + [a[y * size] for y in range(size)]
        return edge + [a[y * size + size - 1] for y in range(size)]


MEASURES = {}


def measure(size):
    if size not in MEASURES:
        MEASURES[size] = Measure(committed(size))
    return MEASURES[size]


def chunk(kind, body):
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)


def png_from(parts):
    """The bytes of a PNG made of PARTS, [(kind, body)], each with its CRC."""
    return SIGNATURE + b"".join(chunk(kind, body) for kind, body in parts)


def parts_of(pixels, size, filters=None, header=None, phys=PHYS):
    """The chunks of a PNG of the SIZE x SIZE PIXELS ((r, g, b, a) row by row): IHDR, pHYs, IDAT, IEND."""
    filters = filters or [0] * size
    raw = b"".join(
        bytes([filters[y]]) + b"".join(bytes(p) for p in pixels[y * size : (y + 1) * size]) for y in range(size)
    )
    header = header or (size, size, 8, 6, 0, 0, 0)
    parts = [(b"IHDR", struct.pack(">IIBBBBB", *header))]
    if phys is not None:
        parts.append((b"pHYs", struct.pack(">IIB", *phys)))
    return parts + [(b"IDAT", zlib.compress(raw, 9)), (b"IEND", b"")]


def luminance(colour):
    def part(value):
        value /= 255
        return value / 12.92 if value <= 0.03928 else ((value + 0.055) / 1.055) ** 2.4

    r, g, b = (part(v) for v in colour)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    high, low = sorted((luminance(a), luminance(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


def run(argv):
    """make_icons.main(argv) with its output captured: (exit status, stdout and stderr)."""
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        status = make_icons.main(argv)
    return status, out.getvalue() + err.getvalue()


def files_under(root):
    found = set()
    for folder, _, names in os.walk(root):
        for name in names:
            found.add(os.path.relpath(os.path.join(folder, name), root).replace(os.sep, "/"))
    return found


def copy_icons(root, sizes=tuple(ICONS)):
    """The committed icons of SIZES under ROOT, at their paths."""
    for size in sizes:
        target = os.path.join(root, "src", PACKAGE, "www", *ICONS[size].split("/"))
        os.makedirs(os.path.dirname(target), exist_ok=True)
        shutil.copy(committed_path(size), target)


def synthetic(size=300, left=None, right=None, top=None, bottom=None, shadow=6, colour=(110, 113, 114)):
    """A Navigator-like picture that passes every rule unless told otherwise: an opaque block of COLOUR in the
    frame (94 % of the width, inside the template box's rows) with SHADOW rows of black, partly transparent shadow
    beneath it; [(r, g, b, a)] row by row."""
    width = round(0.94 * size)
    left = (size - width) // 2 if left is None else left
    right = left + width - 1 if right is None else right
    top = round(0.18 * size) if top is None else top
    bottom = round(0.75 * size) if bottom is None else bottom
    pixels = []
    for y in range(size):
        for x in range(size):
            if left <= x <= right and top <= y <= bottom:
                pixels.append(colour + (255,))
            elif left <= x <= right and bottom < y <= bottom + shadow:
                pixels.append((0, 0, 0, 120 - 15 * (y - bottom)))
            else:
                pixels.append(CLEAR)
    return pixels


class CommittedFiles(unittest.TestCase):
    """Section 8.4 items 1 to 4 on the seven files in the repository."""

    def test_paths_groups_and_thresholds_are_the_contracts(self):
        www = "src/%s/www/" % PACKAGE
        self.assertEqual(make_icons.COMPOSER, {size: www + p for size, p in COMPOSER.items()})
        self.assertEqual(make_icons.NAVIGATOR, {size: www + p for size, p in NAVIGATOR.items()})
        self.assertEqual(make_icons.ICONS, {size: www + p for size, p in ICONS.items()})
        self.assertEqual(make_icons.SHIPPED, ("composer", "navigator"), "projector-driver-design N1: both ship")
        self.assertEqual(make_icons.CHUNKS, CHUNKS)
        self.assertEqual(make_icons.PHYS, PHYS)
        self.assertEqual(
            (make_icons.MIN_OPAQUE, make_icons.MIN_CLEAR, make_icons.MIN_WIDTH, make_icons.MIN_HEIGHT),
            (MIN_OPAQUE, MIN_CLEAR, MIN_WIDTH, MIN_HEIGHT),
        )
        self.assertEqual(make_icons.MIN_CONTRAST, MIN_CONTRAST)
        self.assertEqual(make_icons.BACKGROUNDS, BACKGROUNDS)
        self.assertEqual(
            (make_icons.DARK, make_icons.MIN_DARK_MEAN, make_icons.LIT_SHARE), (DARK, MIN_DARK_MEAN, LIT_SHARE)
        )
        self.assertEqual(
            (make_icons.NAV_WIDTH, make_icons.CENTRE_SLACK, make_icons.TEMPLATE_ROWS, make_icons.NAV_MIN_SHADOW),
            (NAV_WIDTH, CENTRE_SLACK, TEMPLATE_ROWS, NAV_MIN_SHADOW),
        )
        self.assertEqual((make_icons.FLAT_FROM, make_icons.MIN_FLAT), (FLAT_FROM, MIN_FLAT))

    def test_structure(self):
        for size in ICONS:
            with self.subTest(size=size):
                png = committed(size)
                self.assertEqual((png.width, png.height), (size, size))
                self.assertEqual((png.depth, png.colour, png.compression, png.filter_method), (8, 6, 0, 0))
                self.assertEqual(png.interlace, 0)
                self.assertEqual(png.filters, {0})
                self.assertEqual(png.chunks, CHUNKS, "no text, time or other metadata, one IDAT (5.1)")
                self.assertEqual(png.phys, PHYS, "96 DPI, FUND 19")

    def test_transparency_and_coverage(self):
        for size in ICONS:
            with self.subTest(size=size):
                m = measure(size)
                self.assertEqual(m.dirty, 0, "R3: a transparent pixel is (0, 0, 0, 0)")
                self.assertGreaterEqual(m.opaque, MIN_OPAQUE * size * size, "R5: not empty")
                self.assertGreaterEqual(m.clear, MIN_CLEAR * size * size, "R5: not a square")

    def test_the_pair_fills_its_canvas(self):
        for size in COMPOSER:
            with self.subTest(size=size):
                png, m = committed(size), measure(size)
                self.assertEqual((png.pixel(0, 0)[3], png.pixel(size - 1, 0)[3]), (0, 0), "R5: top corners clear")
                self.assertGreaterEqual(m.right - m.left + 1, MIN_WIDTH * size, "R7")
                self.assertGreaterEqual(m.bottom - m.top + 1, MIN_HEIGHT * size, "R7")

    def test_the_navigator_set_fills_its_frame(self):
        for size in NAVIGATOR:
            with self.subTest(size=size):
                m = measure(size)
                self.assertEqual(set(m.border()), {0}, "N3: nothing reaches the canvas's edge, corners included")
                width = m.right - m.left + 1
                self.assertGreaterEqual(width, NAV_WIDTH[0] * size, "N3, R28: the art fills 90 to 97 % across")
                self.assertLessEqual(width, NAV_WIDTH[1] * size, "N3, R28: the art fills 90 to 97 % across")
                self.assertLessEqual(abs(m.left - (size - 1 - m.right)), max(1, CENTRE_SLACK * size), "centred")
                self.assertGreaterEqual(m.top, round(TEMPLATE_ROWS[0] * size) - 1, "inside the template box")
                self.assertLessEqual(m.bottom, round(TEMPLATE_ROWS[1] * size) + 1, "inside the template box")
                self.assertGreater(2 * m.bottom, size, "N3: the base below the centre")
                self.assertGreaterEqual(m.soft_below, NAV_MIN_SHADOW * size * size, "N3: a soft shadow beneath")

    def test_the_navigator_set_is_rendered_at_each_size_not_enlarged(self):
        """N2: an enlargement by k >= 2 repeats at least half of its rows; a render at its own size repeats none."""
        for size in NAVIGATOR:
            with self.subTest(size=size):
                rows = [row for row in committed(size).rows if row.count(0) != len(row)]
                repeats = sum(a == b for a, b in zip(rows, rows[1:], strict=False))
                self.assertLessEqual(repeats, 0.01 * len(rows), "rows repeat: scaled up, not rendered")

    def test_the_large_navigator_files_are_flat_facets_not_grain(self):
        """R21 (round 5, #50): the facets are flat-shaded, with no grain or noise inside a facet."""
        for size in (s for s in NAVIGATOR if s >= FLAT_FROM):
            with self.subTest(size=size):
                self.assertGreaterEqual(measure(size).flat, MIN_FLAT, "R21: flat facets, not grain")
                share = make_icons.flat_share(committed(size).rows, size)
                self.assertAlmostEqual(share, measure(size).flat, places=9, msg="the tool measures as the test does")

    def test_one_object(self):
        for size in ICONS:
            with self.subTest(size=size):
                self.assertEqual(measure(size).objects, 1, "R6: one object")

    def test_it_reads_on_every_background(self):
        """R8 as R27 amends it: the mean holds 3:1 on white and #f0f0f0 and 1.5:1 on the dark wallpaper, where the
        lit facets (the lightest tenth of the opaque pixels) hold 3:1."""
        for size in ICONS:
            m = measure(size)
            for name, background in BACKGROUNDS.items():
                with self.subTest(size=size, background=name):
                    floor = MIN_DARK_MEAN if name == DARK else MIN_CONTRAST
                    self.assertGreaterEqual(contrast(m.mean, background), floor, "R8, R27: the mean")
            with self.subTest(size=size, lit=True):
                self.assertGreaterEqual(contrast(m.lit, BACKGROUNDS[DARK]), MIN_CONTRAST, "R27: the lit facets")
                pic = make_icons.picture(committed(size).rows, size)
                tool = make_icons.lit_mean(pic)
                self.assertEqual([round(v, 9) for v in tool], [round(v, 9) for v in m.lit], "the tool agrees")

    def test_the_tool_accepts_the_committed_files(self):
        for argv in ([], ["--check"]):
            with self.subTest(argv=argv):
                status, text = run(argv)
                self.assertEqual(status, 0, text)
                self.assertIn("0 of 7 icon files have problems", text)
                for path in ICONS.values():
                    self.assertIn("ok       src/%s/www/%s" % (PACKAGE, path), text)

    def test_no_stray_files(self):
        found = {path for path in files_under(WWW) if path.startswith(("images/", "icons/"))}
        self.assertEqual(found, set(ICONS.values()))


class Checker(unittest.TestCase):
    """problems() names each way a file can break the contract; built here with the test's own writer."""

    @classmethod
    def setUpClass(cls):
        cls.large = committed(32).pixels()

    def check(self, data, size=32):
        return " | ".join(make_icons.problems(data, size))

    def test_a_file_written_the_contracts_way_passes(self):
        self.assertEqual(self.check(png_from(parts_of(self.large, 32))), "")
        self.assertEqual(self.check(png_from(parts_of(synthetic(), 300)), 300), "")
        self.assertEqual(self.check(png_from(parts_of(committed(300).pixels(), 300)), 300), "")

    def test_each_defect_of_the_format_is_named(self):
        good = parts_of(self.large, 32)
        data = png_from(good)
        idat = data.index(b"IDAT")
        flipped = data[: idat + 10] + bytes([data[idat + 10] ^ 0xFF]) + data[idat + 11 :]
        compressed = dict(good)[b"IDAT"]
        split = [(b"IDAT", compressed[:100]), (b"IDAT", compressed[100:])]  # a valid PNG, its data in two chunks
        with open(committed_path(16), "rb") as f:
            small = f.read()
        cases = {
            "not a PNG": (b"GIF89a" + data[6:], "not a PNG"),
            "a truncated file": (data[:-5], "truncated"),
            "a bad CRC": (flipped, "bad CRC"),
            "a text chunk with a path": (
                png_from(good[:2] + [(b"tEXt", b"Comment\x00/home/someone/icon.png")] + good[2:]),
                "chunks IHDR pHYs tEXt IDAT IEND",
            ),
            "a time chunk": (png_from(good[:2] + [(b"tIME", bytes(7))] + good[2:]), "tIME"),
            "a gamma chunk": (png_from(good[:1] + [(b"gAMA", struct.pack(">I", 45455))] + good[1:]), "gAMA"),
            "no pHYs": (png_from(parts_of(self.large, 32, phys=None)), "pHYs None"),
            "72 DPI": (png_from(parts_of(self.large, 32, phys=(2835, 2835, 1))), "96 DPI"),
            "two IDAT chunks": (png_from(good[:2] + split + good[3:]), "IDAT IDAT"),
            "the 16 px file where the 32 px belongs": (small, "16x16, not 32x32"),
            "RGB, no alpha": (
                png_from([(b"IHDR", struct.pack(">IIBBBBB", 32, 32, 8, 2, 0, 0, 0))] + good[1:]),
                "colour type 2",
            ),
            "16 bits a channel": (
                png_from([(b"IHDR", struct.pack(">IIBBBBB", 32, 32, 16, 6, 0, 0, 0))] + good[1:]),
                "bit depth 16",
            ),
            "interlaced": (
                png_from([(b"IHDR", struct.pack(">IIBBBBB", 32, 32, 8, 6, 0, 0, 1))] + good[1:]),
                "interlaced",
            ),
            "a row with filter 1": (
                png_from(parts_of(self.large, 32, filters=[0] * 10 + [1] + [0] * 21)),
                "row filters [0, 1]",
            ),
        }
        for name, (bad, expected) in cases.items():
            with self.subTest(name):
                self.assertIn(expected, self.check(bad))
        with self.subTest("a Navigator file of the wrong size"):
            self.assertIn("90x90, not 70x70", self.check(png_from(parts_of(synthetic(90), 90)), 70))

    def test_each_defect_of_the_pairs_picture_is_named(self):
        def changed(change):
            return png_from(parts_of([change(x % 32, x // 32, p) for x, p in enumerate(self.large)], 32))

        first_clear = next(i for i, p in enumerate(self.large) if p[3] == 0)
        cases = {
            "a coloured transparent pixel": (
                changed(lambda x, y, p: (9, 9, 9, 0) if x + 32 * y == first_clear else p),
                "(0, 0, 0, 0)",
            ),
            "an empty icon": (changed(lambda x, y, p: CLEAR), "pixels opaque, fewer than 25 %"),
            "a filled square": (changed(lambda x, y, p: (128, 128, 128, 255)), "a filled square"),
            "an opaque top corner": (
                changed(lambda x, y, p: (90, 90, 90, 255) if (x, y) == (0, 0) else p),
                "top corner",
            ),
            "a stray speck": (changed(lambda x, y, p: (90, 90, 90, 255) if (x, y) == (16, 0) else p), "2 objects"),
            "half the machine": (changed(lambda x, y, p: CLEAR if x < 16 else p), "span"),
            "too dark for the wallpaper": (
                changed(lambda x, y, p: (20, 22, 25, 255) if p[3] == 255 else p),
                "against the dark wallpaper, under 1.5:1",
            ),
            "dark enough on average, but no lit facets": (
                changed(lambda x, y, p: (70, 72, 76, 255) if p[3] == 255 else p),
                "the lit facets (the lightest 10 % of the opaque pixels) hold 1.82:1 against the dark wallpaper",
            ),
            "too light for white": (
                changed(lambda x, y, p: (250, 250, 250, 255) if p[3] == 255 else p),
                "against white",
            ),
        }
        for name, (bad, expected) in cases.items():
            with self.subTest(name):
                self.assertIn(expected, self.check(bad))

    def test_each_defect_of_the_navigator_placement_is_named(self):
        def nav(**changes):
            return self.check(png_from(parts_of(synthetic(**changes), 300)), 300)

        speck = synthetic()
        speck[150 * 300] = (90, 90, 90, 255)  # an opaque pixel on the left edge
        dirty = synthetic()
        dirty[5] = (9, 9, 9, 0)
        rendered = committed(300).pixels()
        bottom = measure(300).bottom
        shadowless = [CLEAR if i // 300 > bottom and 0 < p[3] < 255 else p for i, p in enumerate(rendered)]

        def grain(i, p):  # a level of noise on every opaque pixel, a fixed pattern: the rejected look of round 2
            step = (i * 7 + (i // 300) * 13) % 3 - 1
            return tuple(min(255, max(0, c + step)) for c in p[:3]) + (255,) if p[3] == 255 else p

        grainy = [grain(i, p) for i, p in enumerate(rendered)]
        cases = {
            "art at the canvas's edge": (self.check(png_from(parts_of(speck, 300)), 300), "the border"),
            "a coloured transparent pixel": (self.check(png_from(parts_of(dirty, 300)), 300), "(0, 0, 0, 0)"),
            "too narrow": (nav(left=60, right=239), "not 90 to 97 %"),
            "the old template width": (nav(left=20, right=279), "(86.7 %), not 90 to 97 % (N3, R28)"),
            "too wide": (nav(left=2, right=297), "not 90 to 97 %"),
            "not centred": (nav(left=30, right=287), "not centred across: 30 pixels clear on the left, 12"),
            "above the template box": (nav(top=5), "leave the template box"),
            "below the template box": (nav(bottom=280, shadow=8), "leave the template box"),
            "the base above the centre": (nav(top=40, bottom=140), "above the canvas's centre"),
            "no shadow": (nav(shadow=0), "no soft shadow"),
            "the render without its shadow": (
                self.check(png_from(parts_of(shadowless, 300)), 300),
                "no soft shadow",
            ),
            "too dark for the wallpaper": (nav(colour=(20, 22, 25)), "against the dark wallpaper, under 1.5:1"),
            "no lit facets": (nav(colour=(70, 72, 76)), "hold 1.82:1 against the dark wallpaper, under 3:1 (R27)"),
            "too light for white": (nav(colour=(200, 200, 200)), "against white, under 3:1"),
            "the render with grain on its facets": (
                self.check(png_from(parts_of(grainy, 300)), 300),
                "lie inside a flat facet, under 50 %: grain or noise",
            ),
            "two objects": (
                self.check(
                    png_from(parts_of([CLEAR if x % 300 == 150 else p for x, p in enumerate(synthetic())], 300)),
                    300,
                ),
                "2 objects",
            ),
        }
        for name, (found, expected) in cases.items():
            with self.subTest(name):
                self.assertIn(expected, found)

    def test_main_names_each_file_with_a_problem_and_writes_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            copy_icons(tmp)
            www = os.path.join(tmp, "src", PACKAGE, "www")
            with open(os.path.join(www, *SMALL.split("/")), "wb") as f:
                f.write(png_from(parts_of([(128, 128, 128, 255)] * 256, 16)))
            os.remove(os.path.join(www, *LARGE.split("/")))
            with open(os.path.join(www, *NAVIGATOR[300].split("/")), "wb") as f:
                f.write(png_from(parts_of(synthetic(left=30, right=287), 300)))
            before = files_under(tmp)
            status, text = run(["--root", tmp])
            self.assertEqual(status, 1, text)
            self.assertIn("problem  src/%s/www/%s: " % (PACKAGE, SMALL), text)
            self.assertIn("a filled square", text)
            self.assertIn("problem  src/%s/www/%s: is missing" % (PACKAGE, LARGE), text)
            self.assertIn("problem  src/%s/www/%s: the art is not centred" % (PACKAGE, NAVIGATOR[300]), text)
            self.assertIn("ok       src/%s/www/%s" % (PACKAGE, NAVIGATOR[1024]), text)
            self.assertIn("3 of 7 icon files have problems", text)
            self.assertEqual(files_under(tmp), before)

    def test_usage_errors_write_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            for argv in (["--navigator"], ["--out", tmp], ["--navigator", "--check", "--out", tmp]):
                with self.subTest(argv=argv):
                    status, text = run(argv)
                    self.assertEqual(status, 2, text)
                    self.assertEqual(files_under(tmp), set())


class NavigatorCopy(unittest.TestCase):
    """Item 5: --navigator --out DIR copies the committed, checked Navigator set (the probe builder's source)."""

    def test_the_set_is_copied_whole_and_byte_for_byte(self):
        with tempfile.TemporaryDirectory() as out:
            status, text = run(["--navigator", "--out", out])
            self.assertEqual(status, 0, text)
            self.assertEqual(files_under(out), {"src/%s/www/%s" % (PACKAGE, p) for p in NAVIGATOR.values()})
            for size, path in NAVIGATOR.items():
                with self.subTest(size=size):
                    with open(os.path.join(out, "src", PACKAGE, "www", *path.split("/")), "rb") as a:
                        with open(committed_path(size), "rb") as b:
                            self.assertEqual(a.read(), b.read())
            status, text = run(["--navigator", "--out", out])
            self.assertEqual(status, 0, text)
            self.assertNotIn("copied", text)
            self.assertEqual(text.count("unchanged"), 5)

    def test_only_the_five_files_are_read_and_a_bad_one_stops_the_copy(self):
        with tempfile.TemporaryDirectory() as root, tempfile.TemporaryDirectory() as out:
            copy_icons(root, NAVIGATOR)  # no pair: the probe builder reports the pair itself
            status, text = run(["--navigator", "--root", root, "--out", out])
            self.assertEqual(status, 0, text)
            self.assertNotIn(SMALL, text)
            self.assertNotIn(LARGE, text)
        with tempfile.TemporaryDirectory() as root, tempfile.TemporaryDirectory() as out:
            copy_icons(root)
            os.remove(os.path.join(root, "src", PACKAGE, "www", *NAVIGATOR[512].split("/")))
            status, text = run(["--navigator", "--root", root, "--out", out])
            self.assertEqual(status, 1, text)
            self.assertIn("is missing", text)  # tools/probes/build.sh's refusal carries this text
            self.assertEqual(files_under(out), set())
        with tempfile.TemporaryDirectory() as root, tempfile.TemporaryDirectory() as out:
            copy_icons(root)
            with open(os.path.join(root, "src", PACKAGE, "www", *NAVIGATOR[90].split("/")), "wb") as f:
                f.write(png_from(parts_of(synthetic(90, shadow=0), 90)))
            status, text = run(["--navigator", "--root", root, "--out", out])
            self.assertEqual(status, 1, text)
            self.assertIn("no soft shadow", text)
            self.assertEqual(files_under(out), set())


def over(png, background):
    """The test's own composite of PNG over BACKGROUND: opaque RGBA rows."""
    rows = []
    for row in png.rows:
        line = bytearray()
        for x in range(png.width):
            r, g, b, a = row[4 * x : 4 * x + 4]
            line += (
                bytes((fg * a + bg * (255 - a) + 127) // 255 for fg, bg in zip((r, g, b), background, strict=True))
                + b"\xff"
            )
        rows.append(bytes(line))
    return rows


class Inspect(unittest.TestCase):
    """The review sheets of section 8.3."""

    def test_inspect_writes_the_pair_sheet_and_one_navigator_sheet_a_size(self):
        with tempfile.TemporaryDirectory() as sheets:
            status, text = run(["--inspect", sheets])
            self.assertEqual(status, 0, text)
            names = {"sheet.png"} | {"navigator_%d.png" % size for size in NAVIGATOR}
            self.assertEqual(files_under(sheets), names)
            png = load(os.path.join(sheets, "sheet.png"))
            self.assertGreater(png.width, 400)
            self.assertGreater(png.height, 400)
            self.assertTrue(all(set(row[3::4]) == {255} for row in png.rows), "a sheet is opaque")
            for size in (70, 300):  # the others are made the same way
                with self.subTest(size=size):
                    png = load(os.path.join(sheets, "navigator_%d.png" % size))
                    self.assertEqual((png.width, png.height), (2 * size, size), "100 %, light beside dark")
                    light = over(committed(size), BACKGROUNDS["#f0f0f0"])
                    dark = over(committed(size), BACKGROUNDS["the dark wallpaper"])
                    self.assertTrue(png.rows == [a + b for a, b in zip(light, dark, strict=True)])

    def test_inspect_works_beside_the_navigator_copy(self):
        with tempfile.TemporaryDirectory() as out, tempfile.TemporaryDirectory() as sheets:
            status, text = run(["--navigator", "--out", out, "--inspect", sheets])
            self.assertEqual(status, 0, text)
            self.assertIn("sheet.png", files_under(sheets))
            self.assertEqual(len(files_under(sheets)), 6)


XML_HEAD = (
    "<devicedata>\n"
    '\t<small image_source="c4z">%(small)s</small>\n'
    '\t<large image_source="c4z">%(large)s</large>\n'
    "\t<proxies>\n"
    '\t\t<proxy proxybindingid="5001" primary="True" name="x" image_source="c4z" '
    'small_image="%(psmall)s" large_image="%(plarge)s">projector</proxy>\n'
    "\t</proxies>\n"
    "\t<capabilities>\n%(display)s\t</capabilities>\n"
    "\t%(extra)s\n"
    "</devicedata>\n"
)
ICON_LINE = '\t\t\t\t<Icon width="%(w)s" height="%(h)s">controller://driver/%(name)s/%(path)s</Icon>\n'


def display_text(binding="5001", name=PACKAGE, sizes=tuple(NAVIGATOR), override=None):
    """navigator_display_option for BINDING naming the Navigator files of SIZES under the package NAME; OVERRIDE
    maps a size to (width, height, path) for one wrong line."""
    lines = []
    for size in sizes:
        w, h, path = (override or {}).get(size, (size, size, NAVIGATOR[size]))
        lines.append(ICON_LINE % {"w": w, "h": h, "name": name, "path": path})
    return (
        '\t\t<navigator_display_option proxybindingid="%s">\n\t\t\t<display_icons>\n%s\t\t\t</display_icons>\n'
        "\t\t</navigator_display_option>\n" % (binding, "".join(lines))
    )


def xml_text(**changes):
    values = {"small": SMALL, "large": LARGE, "psmall": SMALL, "plarge": LARGE, "display": display_text(), "extra": ""}
    values.update(changes)
    return XML_HEAD % values


def icon_problems(text, www=WWW):
    """What driver.xml's icon declarations get wrong (section 8.4 item 6); [] when they are right."""
    root = ET.fromstring(text)
    problems = []
    for tag, path in (("small", SMALL), ("large", LARGE)):
        element = root.find(tag)
        if element is None:
            problems.append("the header has no <%s>" % tag)
            continue
        if element.get("image_source") != "c4z":
            problems.append('<%s> lacks image_source="c4z"' % tag)
        if (element.text or "").strip() != path:
            problems.append("<%s> names %r, not %r" % (tag, (element.text or "").strip(), path))
    proxies = [p for p in root.iter("proxy") if p.get("proxybindingid") == "5001"]
    if len(proxies) != 1:
        problems.append("there is not exactly one proxy 5001")
    else:
        proxy = proxies[0]
        for attribute, expected in (("image_source", "c4z"), ("small_image", SMALL), ("large_image", LARGE)):
            if proxy.get(attribute) != expected:
                problems.append("proxy 5001 has %s=%r, not %r" % (attribute, proxy.get(attribute), expected))
    for size, path in ICONS.items():
        full = os.path.join(www, *path.split("/"))
        if not os.path.isfile(full):
            problems.append("%s is not under www/" % path)
        else:
            png = load(full)
            if (png.width, png.height) != (size, size):
                problems.append("%s is %dx%d, not %dx%d" % (path, png.width, png.height, size, size))
    address = "controller://driver/%s/" % PACKAGE  # UIB 104/_1: the driver's own file name, exactly
    allowed = {SMALL, LARGE} | {address + path for path in NAVIGATOR.values()}
    for element in root.iter():
        for value in [element.text or ""] + list(element.attrib.values()):
            value = value.strip()
            if re.search(r"\.(png|gif|jpe?g|svg|ico|bmp)$", value, re.IGNORECASE) and value not in allowed:
                problems.append("<%s> names the picture %r, which is not a shipped icon" % (element.tag, value))
    displays = list(root.iter("navigator_display_option"))
    if len(displays) != 1:
        problems.append("not exactly one navigator_display_option: the Navigator set ships (F4)")
        return problems
    display = displays[0]
    if display.get("proxybindingid") != "5001":
        problems.append("navigator_display_option is for binding %r, not 5001" % display.get("proxybindingid"))
    if display.find("display_icons/state") is not None:
        problems.append("a state group: the device has one picture (research 12 section 3.3)")
    found = [(i.get("width"), i.get("height"), (i.text or "").strip()) for i in display.iter("Icon")]
    want = [(str(size), str(size), address + path) for size, path in NAVIGATOR.items()]
    if sorted(found) != sorted(want):
        problems.append("display_icons do not name exactly the Navigator files with their width and height")
    return problems


class DriverXml(unittest.TestCase):
    """Item 6: driver.xml names the seven committed files."""

    def test_the_checker_accepts_the_declaration_of_the_contracts(self):
        self.assertEqual(icon_problems(xml_text()), [])

    def test_the_checker_finds_each_way_to_get_it_wrong(self):
        wrong_size = {300: (300, 300, NAVIGATOR[512])}
        cases = {
            "header small gone": xml_text().replace('<small image_source="c4z">' + SMALL + "</small>", ""),
            "header image_source gone": xml_text().replace('<large image_source="c4z">', "<large>"),
            "header path": xml_text(small="images/devices_sm/other_16.png"),
            "proxy image_source gone": xml_text().replace(' image_source="c4z" small_image', " small_image"),
            "proxy small_image": xml_text(psmall=LARGE),
            "proxy large_image gone": xml_text().replace(' large_image="%s"' % LARGE, ""),
            "a picture that is not a shipped icon": xml_text(extra="<identify_image>extra.png</identify_image>"),
            "no Navigator declaration": xml_text(display=""),
            "two Navigator declarations": xml_text(display=display_text() * 2),
            "another binding": xml_text(display=display_text(binding="5002")),
            "the 1.0 package's file name": xml_text(display=display_text(name="awol_projector")),
            "the file name in another case": xml_text(display=display_text(name="AWOL_LTV3500")),
            "a size missing": xml_text(display=display_text(sizes=(70, 90, 300, 512))),
            "the wrong file at a size": xml_text(display=display_text(override=wrong_size)),
            "a width that is not the file's": xml_text(display=display_text(override={90: (80, 90, NAVIGATOR[90])})),
            "an internet address": xml_text(display=display_text().replace("controller://driver", "https://x")),
            "a state group": xml_text(
                display=display_text().replace("<display_icons>", '<display_icons><state id="Default"/>')
            ),
        }
        for name, text in cases.items():
            with self.subTest(name):
                self.assertNotEqual(icon_problems(text), [])

    def test_the_real_driver_xml(self):
        with open(DRIVER_XML, encoding="utf-8") as f:
            problems = icon_problems(f.read())
        self.assertEqual(problems, [], "driver.xml does not declare the icons as the contracts say")


class Provenance(unittest.TestCase):
    """Item 7: what the repository holds and what CI may import."""

    def test_every_image_in_src_and_tools_is_a_shipped_icon(self):
        """No master, review sheet, candidate or reference photograph is committed (icons-design 7.3, 7.5)."""
        shipped = set(make_icons.ICONS.values())
        magic = (b"\x89PNG", b"GIF8", b"\xff\xd8\xff", b"\x00\x00\x01\x00", b"RIFF")
        extensions = (".png", ".gif", ".jpg", ".jpeg", ".svg", ".ico", ".bmp", ".webp")
        found = set()
        for top in ("src", "tools"):
            for folder, dirs, names in os.walk(os.path.join(REPO, top)):
                dirs[:] = [d for d in dirs if d not in ("__pycache__", "build", "local", ".git")]
                for name in names:
                    path = os.path.join(folder, name)
                    with open(path, "rb") as f:
                        head = f.read(4)
                    if name.lower().endswith(extensions) or head.startswith(magic):
                        found.add(os.path.relpath(path, REPO).replace(os.sep, "/"))
        self.assertEqual(found, shipped)

    def test_the_tools_hold_no_image_data(self):
        for path in (os.path.join(TOOLS, "make_icons.py"), RENDERER):
            with self.subTest(path=os.path.relpath(path, REPO)), open(path, "rb") as f:
                source = f.read()
                self.assertNotIn(SIGNATURE, source)
                self.assertNotIn(b"base64", source)
                self.assertNotIn(b"data:image", source)

    def test_make_icons_imports_only_the_standard_library(self):
        with open(os.path.join(TOOLS, "make_icons.py"), encoding="utf-8") as f:
            source = f.read()
        modules = re.findall(r"^(?:import|from)\s+([A-Za-z_][A-Za-z0-9_]*)", source, re.MULTILINE)
        self.assertTrue(modules)
        for module in modules:
            self.assertIn(module, sys.stdlib_module_names, "make_icons.py imports %s (CI has only the stdlib)" % module)

    def test_nothing_outside_tools_icons_imports_numpy_pillow_or_the_renderer(self):
        pattern = re.compile(r"^\s*(?:import|from)\s+(numpy|PIL|render_device)\b", re.MULTILINE)
        for folder in (TOOLS, os.path.join(TOOLS, "tests")):
            for name in sorted(os.listdir(folder)):
                if name.endswith(".py"):
                    with open(os.path.join(folder, name), encoding="utf-8") as f:
                        found = pattern.findall(f.read())
                    with self.subTest(name=name):
                        self.assertEqual(found, [], "CI installs only tools/requirements-checks.txt")

    def test_the_renderer_writes_through_this_tool(self):
        """So it can never write a file the check refuses, nor one in another form (icons-design 8.3)."""
        with open(RENDERER, encoding="utf-8") as f:
            source = f.read()
        for needle in ("make_icons.encode_png", "make_icons.problems", "make_icons.COMPOSER", "make_icons.NAVIGATOR"):
            self.assertIn(needle, source)
        self.assertNotRegex(source, r"\b(resize|zoom|repeat|kron)\(", "N2: nothing is scaled up")


if __name__ == "__main__":
    unittest.main()
