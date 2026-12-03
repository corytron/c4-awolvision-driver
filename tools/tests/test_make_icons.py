"""Unit tests for tools/make_icons.py: the checks of docs/icons-design.md section 8.4.

Standard library only, so that CI runs them: CI installs no numpy, and tools/icons/render_device.py, which needs
it, is never imported here. The PNG reader and writer here are the test's own (chunk walk, CRC, zlib, filter 0),
so the tool's are not trusted to check themselves. What is read: the committed PNGs under src/awol_projector/www/,
driver.xml, and the files of src/ and tools/; what is written: temporary directories only.

The paths, the sizes, the Navigator plan and the property thresholds are restated here on purpose: a change of one
needs a change of this file as well, so that it is seen.

Run: python3 -B -m unittest discover -s tools/tests -p test_make_icons.py -v
"""

import contextlib
import io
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

WWW = os.path.join(REPO, "src", "awol_projector", "www")
DRIVER_XML = os.path.join(REPO, "src", "awol_projector", "driver.xml")
RENDERER = os.path.join(TOOLS, "icons", "render_device.py")

SIGNATURE = b"\x89PNG\r\n\x1a\n"
SMALL = "images/devices_sm/awol_projector_16.png"
LARGE = "images/devices_lg/awol_projector_32.png"
COMPOSER = {16: SMALL, 32: LARGE}
NAVIGATOR = {size: "icons/device/experience_%d.png" % size for size in (70, 90, 300, 512, 1024)}
# icons-design 7.6: the whole-number step of the 32 px icon and the margin (pixels each side) of each size.
NAV_PLAN = {70: (2, 3), 90: (2, 13), 300: (7, 38), 512: (12, 64), 1024: (24, 128)}
CHUNKS = [b"IHDR", b"pHYs", b"IDAT", b"IEND"]
PHYS = (3780, 3780, 1)
# icons-design section 6, R5 to R8
MIN_OPAQUE, MIN_CLEAR, MIN_WIDTH, MIN_HEIGHT, MIN_CONTRAST = 0.25, 0.10, 7 / 8, 1 / 2, 3.0
BACKGROUNDS = {"white": (255, 255, 255), "#f0f0f0": (240, 240, 240), "the dark wallpaper": (24, 30, 44)}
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


def committed(size):
    return load(os.path.join(WWW, *COMPOSER[size].split("/")))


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


def regions(cells):
    """The number of 4-connected regions of CELLS, a set of (x, y)."""
    seen, count = set(), 0
    for start in cells:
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


def opaque_cells(png):
    return {(x, y) for y in range(png.height) for x in range(png.width) if png.pixel(x, y)[3] == 255}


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


def copy_pair(root):
    """The committed pair under ROOT, at its paths."""
    for path in COMPOSER.values():
        target = os.path.join(root, "src", "awol_projector", "www", *path.split("/"))
        os.makedirs(os.path.dirname(target), exist_ok=True)
        shutil.copy(os.path.join(WWW, *path.split("/")), target)


class CommittedFiles(unittest.TestCase):
    """Section 8.4 items 1 to 4 on the files in the repository."""

    def test_paths_steps_and_thresholds_are_the_contracts(self):
        self.assertEqual(make_icons.COMPOSER, {size: "src/awol_projector/www/" + p for size, p in COMPOSER.items()})
        self.assertEqual(make_icons.NAVIGATOR, {size: "src/awol_projector/www/" + p for size, p in NAVIGATOR.items()})
        self.assertEqual(make_icons.NAV_STEPS, {size: step for size, (step, _) in NAV_PLAN.items()})
        self.assertEqual(make_icons.NAV_MASTER, 32)
        self.assertEqual(make_icons.SHIPPED, ("composer",), "K17 has not said Navigator ships (icons-design I4)")
        self.assertEqual(make_icons.CHUNKS, CHUNKS)
        self.assertEqual(make_icons.PHYS, PHYS)
        self.assertEqual(
            (make_icons.MIN_OPAQUE, make_icons.MIN_CLEAR, make_icons.MIN_WIDTH, make_icons.MIN_HEIGHT),
            (MIN_OPAQUE, MIN_CLEAR, MIN_WIDTH, MIN_HEIGHT),
        )
        self.assertEqual(make_icons.MIN_CONTRAST, MIN_CONTRAST)
        self.assertEqual(make_icons.BACKGROUNDS, BACKGROUNDS)

    def test_structure(self):
        for size in COMPOSER:
            with self.subTest(size=size):
                png = committed(size)
                self.assertEqual((png.width, png.height), (size, size))
                self.assertEqual((png.depth, png.colour, png.compression, png.filter_method), (8, 6, 0, 0))
                self.assertEqual(png.interlace, 0)
                self.assertEqual(png.filters, {0})
                self.assertEqual(png.chunks, CHUNKS, "no text, time or other metadata, one IDAT (5.1)")
                self.assertEqual(png.phys, PHYS, "96 DPI, FUND 19")

    def test_transparency_and_coverage(self):
        for size in COMPOSER:
            with self.subTest(size=size):
                png = committed(size)
                pixels = png.pixels()
                for p in pixels:
                    if p[3] == 0:
                        self.assertEqual(p, CLEAR, "a transparent pixel is (0, 0, 0, 0)")
                self.assertGreaterEqual(sum(p[3] == 255 for p in pixels), MIN_OPAQUE * len(pixels), "R5: not empty")
                self.assertGreaterEqual(sum(p[3] == 0 for p in pixels), MIN_CLEAR * len(pixels), "R5: not a square")
                self.assertEqual((png.pixel(0, 0)[3], png.pixel(size - 1, 0)[3]), (0, 0), "R5: top corners clear")

    def test_one_object_that_fills_the_canvas(self):
        for size in COMPOSER:
            with self.subTest(size=size):
                cells = opaque_cells(committed(size))
                self.assertEqual(regions(cells), 1, "R6: one object")
                width = max(x for x, _ in cells) - min(x for x, _ in cells) + 1
                height = max(y for _, y in cells) - min(y for _, y in cells) + 1
                self.assertGreaterEqual(width, MIN_WIDTH * size, "R7")
                self.assertGreaterEqual(height, MIN_HEIGHT * size, "R7")

    def test_a_mid_tone_on_every_background(self):
        for size in COMPOSER:
            png = committed(size)
            cells = opaque_cells(png)
            mean = tuple(sum(png.pixel(x, y)[c] for x, y in cells) / len(cells) for c in range(3))
            for name, background in BACKGROUNDS.items():
                with self.subTest(size=size, background=name):
                    self.assertGreaterEqual(contrast(mean, background), MIN_CONTRAST, "R8")

    def test_the_tool_accepts_the_committed_pair(self):
        for argv in ([], ["--check"]):
            with self.subTest(argv=argv):
                status, text = run(argv)
                self.assertEqual(status, 0, text)
                self.assertIn("0 of 2 icon files have problems", text)
                for path in COMPOSER.values():
                    self.assertIn("ok       src/awol_projector/www/" + path, text)

    def test_no_stray_files(self):
        shipped = set(COMPOSER.values())
        if "navigator" in make_icons.SHIPPED:
            shipped |= set(NAVIGATOR.values())
        found = {path for path in files_under(WWW) if path.startswith(("images/", "icons/"))}
        self.assertEqual(found, shipped)


class Checker(unittest.TestCase):
    """problems() names each way a file can break the contract; built here with the test's own writer."""

    @classmethod
    def setUpClass(cls):
        cls.large = committed(32).pixels()

    def check(self, data, size=32):
        return " | ".join(make_icons.problems(data, size))

    def test_a_file_written_the_contracts_way_passes(self):
        self.assertEqual(self.check(png_from(parts_of(self.large, 32))), "")

    def test_each_defect_of_the_format_is_named(self):
        good = parts_of(self.large, 32)
        data = png_from(good)
        idat = data.index(b"IDAT")
        flipped = data[: idat + 10] + bytes([data[idat + 10] ^ 0xFF]) + data[idat + 11 :]
        compressed = dict(good)[b"IDAT"]
        split = [(b"IDAT", compressed[:100]), (b"IDAT", compressed[100:])]  # a valid PNG, its data in two chunks
        with open(os.path.join(WWW, *SMALL.split("/")), "rb") as f:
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

    def test_each_defect_of_the_picture_is_named(self):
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
                "against the dark wallpaper",
            ),
            "too light for white": (
                changed(lambda x, y, p: (250, 250, 250, 255) if p[3] == 255 else p),
                "against white",
            ),
        }
        for name, (bad, expected) in cases.items():
            with self.subTest(name):
                self.assertIn(expected, self.check(bad))

    def test_main_names_each_file_with_a_problem_and_writes_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            copy_pair(tmp)
            small = os.path.join(tmp, "src", "awol_projector", "www", *SMALL.split("/"))
            with open(small, "wb") as f:
                f.write(png_from(parts_of([(128, 128, 128, 255)] * 256, 16)))
            os.remove(os.path.join(tmp, "src", "awol_projector", "www", *LARGE.split("/")))
            before = files_under(tmp)
            status, text = run(["--root", tmp])
            self.assertEqual(status, 1, text)
            self.assertIn("problem  src/awol_projector/www/%s: " % SMALL, text)
            self.assertIn("a filled square", text)
            self.assertIn("problem  src/awol_projector/www/%s: is missing" % LARGE, text)
            self.assertIn("2 of 2 icon files have problems", text)
            self.assertEqual(files_under(tmp), before)

    def test_usage_errors_write_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            for argv in (["--navigator"], ["--out", tmp], ["--navigator", "--check", "--out", tmp]):
                with self.subTest(argv=argv):
                    status, text = run(argv)
                    self.assertEqual(status, 2, text)
                    self.assertEqual(files_under(tmp), set())


class NavigatorGroup(unittest.TestCase):
    """Item 5: the K17 probe's Navigator group, enlarged from the committed 32 px icon."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        status, text = run(["--navigator", "--out", cls.tmp.name])
        assert status == 0, text
        cls.www = os.path.join(cls.tmp.name, "src", "awol_projector", "www")

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_the_group_is_written_whole(self):
        self.assertEqual(files_under(self.tmp.name), {"src/awol_projector/www/" + p for p in NAVIGATOR.values()})

    def test_enlargements_of_the_32_px_icon_with_the_planned_margins(self):
        master = committed(32)
        for size, path in NAVIGATOR.items():
            with self.subTest(size=size):
                png = load(os.path.join(self.www, *path.split("/")))
                self.assertEqual((png.width, png.height), (size, size))
                self.assertEqual((png.depth, png.colour, png.interlace, png.filters), (8, 6, 0, {0}))
                self.assertEqual(png.chunks, CHUNKS)
                self.assertEqual(png.phys, PHYS)
                step, margin = NAV_PLAN[size]
                self.assertEqual(size - 32 * step, 2 * margin, "whole pixels, the same on both sides")
                clear = bytes(CLEAR)
                expected = [clear * size] * margin
                for row in master.rows:
                    line = clear * margin + b"".join(row[i : i + 4] * step for i in range(0, len(row), 4))
                    expected += [line + clear * margin] * step
                expected += [clear * size] * margin
                # not assertEqual: a failing list of 1024 rows of 4 KB takes unittest many seconds to diff
                if png.rows != expected:
                    first = next(i for i, (a, b) in enumerate(zip(png.rows, expected, strict=True)) if a != b)
                    self.fail(
                        "the %d px file differs from the 32 px icon's enlargement, first at row %d" % (size, first)
                    )

    def test_two_runs_write_the_same_bytes_and_a_third_changes_nothing(self):
        with tempfile.TemporaryDirectory() as other:
            status, text = run(["--navigator", "--out", other])
            self.assertEqual(status, 0, text)
            for path in files_under(other):
                with open(os.path.join(other, path), "rb") as a, open(os.path.join(self.tmp.name, path), "rb") as b:
                    self.assertEqual(a.read(), b.read(), path)
            status, text = run(["--navigator", "--out", other])
            self.assertEqual(status, 0, text)
            self.assertNotIn("wrote", text)

    def test_only_the_32_px_icon_is_read_and_without_it_nothing_is_written(self):
        with tempfile.TemporaryDirectory() as root, tempfile.TemporaryDirectory() as out:
            copy_pair(root)
            os.remove(os.path.join(root, "src", "awol_projector", "www", *SMALL.split("/")))
            status, text = run(["--navigator", "--root", root, "--out", out])
            self.assertEqual(status, 0, text)  # the probe builder reports a missing 16 px icon itself
            self.assertNotIn(SMALL, text)
        with tempfile.TemporaryDirectory() as root, tempfile.TemporaryDirectory() as out:
            copy_pair(root)
            os.remove(os.path.join(root, "src", "awol_projector", "www", *LARGE.split("/")))
            status, text = run(["--navigator", "--root", root, "--out", out])
            self.assertEqual(status, 1, text)
            self.assertIn("is missing", text)  # tools/probes/build.sh's refusal carries this text
            self.assertEqual(files_under(out), set())


class Inspect(unittest.TestCase):
    """The review sheet of section 8.3."""

    def test_inspect_writes_an_opaque_sheet(self):
        with tempfile.TemporaryDirectory() as sheets:
            status, text = run(["--inspect", sheets])
            self.assertEqual(status, 0, text)
            self.assertEqual(files_under(sheets), {"sheet.png"})
            png = load(os.path.join(sheets, "sheet.png"))
            self.assertGreater(png.width, 400)
            self.assertGreater(png.height, 400)
            self.assertTrue(all(set(row[3::4]) == {255} for row in png.rows), "a sheet is opaque")

    def test_inspect_works_beside_the_navigator_group(self):
        with tempfile.TemporaryDirectory() as out, tempfile.TemporaryDirectory() as sheets:
            status, text = run(["--navigator", "--out", out, "--inspect", sheets])
            self.assertEqual(status, 0, text)
            self.assertEqual(files_under(sheets), {"sheet.png"})


XML_HEAD = (
    "<devicedata>\n"
    '\t<small image_source="c4z">%(small)s</small>\n'
    '\t<large image_source="c4z">%(large)s</large>\n'
    "\t<proxies>\n"
    '\t\t<proxy proxybindingid="5001" primary="True" name="x" image_source="c4z" '
    'small_image="%(psmall)s" large_image="%(plarge)s">tv</proxy>\n'
    "\t</proxies>\n"
    "\t%(extra)s\n"
    "</devicedata>\n"
)


def xml_text(**changes):
    values = {"small": SMALL, "large": LARGE, "psmall": SMALL, "plarge": LARGE, "extra": ""}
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
    for path, size in ((SMALL, 16), (LARGE, 32)):
        full = os.path.join(www, *path.split("/"))
        if not os.path.isfile(full):
            problems.append("%s is not under www/" % path)
        else:
            png = load(full)
            if (png.width, png.height) != (size, size):
                problems.append("%s is %dx%d, not %dx%d" % (path, png.width, png.height, size, size))
    shipped_navigator = "navigator" in make_icons.SHIPPED
    allowed = {SMALL, LARGE}
    if shipped_navigator:
        allowed |= {"controller://driver/awol_projector/" + path for path in NAVIGATOR.values()}
    for element in root.iter():
        for value in [element.text or ""] + list(element.attrib.values()):
            value = value.strip()
            if re.search(r"\.(png|gif|jpe?g|svg|ico|bmp)$", value, re.IGNORECASE) and value not in allowed:
                problems.append("<%s> names the picture %r, which is not a shipped icon" % (element.tag, value))
    displays = list(root.iter("navigator_display_option"))
    if displays and not shipped_navigator:
        problems.append("navigator_display_option is declared but the Navigator group is not shipped (K17)")
    if displays and shipped_navigator:
        found = {}
        for icon in root.iter("Icon"):
            found[(icon.get("width"), icon.get("height"))] = (icon.text or "").strip()
        want = {
            (str(size), str(size)): "controller://driver/awol_projector/" + path for size, path in NAVIGATOR.items()
        }
        if found != want:
            problems.append("display_icons do not name exactly the Navigator files with their width and height")
    return problems


class DriverXml(unittest.TestCase):
    """Item 6: driver.xml names the committed pair."""

    def test_the_checker_accepts_the_declaration_of_icons_design_section_3(self):
        self.assertEqual(icon_problems(xml_text()), [])

    def test_the_checker_finds_each_way_to_get_it_wrong(self):
        cases = {
            "header small gone": xml_text().replace('<small image_source="c4z">' + SMALL + "</small>", ""),
            "header image_source gone": xml_text().replace('<large image_source="c4z">', "<large>"),
            "header path": xml_text(small="images/devices_sm/other_16.png"),
            "proxy image_source gone": xml_text().replace(' image_source="c4z" small_image', " small_image"),
            "proxy small_image": xml_text(psmall=LARGE),
            "proxy large_image gone": xml_text().replace(' large_image="%s"' % LARGE, ""),
            "a picture that is not a shipped icon": xml_text(extra="<identify_image>extra.png</identify_image>"),
            "display icons without the files": xml_text(extra="<navigator_display_option/>"),
        }
        for name, text in cases.items():
            with self.subTest(name):
                self.assertNotEqual(icon_problems(text), [])

    def test_the_real_driver_xml(self):
        with open(DRIVER_XML, encoding="utf-8") as f:
            problems = icon_problems(f.read())
        self.assertEqual(problems, [], "driver.xml does not declare the icons as icons-design section 3 says")


class Provenance(unittest.TestCase):
    """Item 7: what the repository holds and what CI may import."""

    def test_every_image_in_src_and_tools_is_the_shipped_pair(self):
        """No master, review sheet, candidate or reference photograph is committed (icons-design 7.3, 7.5)."""
        shipped = {make_icons.COMPOSER[size] for size in COMPOSER}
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
        for needle in ("make_icons.encode_png", "make_icons.problems", "make_icons.COMPOSER"):
            self.assertIn(needle, source)


if __name__ == "__main__":
    unittest.main()
