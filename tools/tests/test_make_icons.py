"""Unit tests for tools/make_icons.py: the checks of docs/icons-design.md section 8.4.

Standard library only. The one PNG decoder here is the test's own (chunk walk, CRC, zlib, filter 0), so
the tool's writer and reader are not trusted to check themselves. What is read: the committed PNGs under
src/awol_projector/www/, driver.xml, and the file names of src/ and tools/; what is written: temporary
directories only.

The palette, the outline colour, the beam's boxes, the sizes and the file names are restated here on
purpose: a change of the art's palette, of where its beam stands or of a path needs a change of this file as
well, so it is seen. The restated palette is the art's, not the hexes of icons-design 7.4: the tool's
docstring lists where the art departs from that section until the coordinator amends it.

Run: python3 -B -m unittest discover -s tools/tests -p test_make_icons.py -v
"""

import contextlib
import io
import os
import re
import struct
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zlib
from unittest import mock

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(TOOLS)
sys.path.insert(0, TOOLS)

import make_icons  # noqa: E402

WWW = os.path.join(REPO, "src", "awol_projector", "www")
DRIVER_XML = os.path.join(REPO, "src", "awol_projector", "driver.xml")

SIGNATURE = b"\x89PNG\r\n\x1a\n"
SMALL = "images/devices_sm/awol_projector_16.png"
LARGE = "images/devices_lg/awol_projector_32.png"
COMPOSER = {16: SMALL, 32: LARGE}
NAVIGATOR = {size: "icons/device/experience_%d.png" % size for size in (70, 90, 300, 512, 1024)}
# icons-design 7.6: the whole-number step and the margin (pixels each side) of each Navigator size.
NAV_PLAN = {
    64: {70: (1, 3), 90: (1, 13), 300: (4, 22), 512: (6, 64), 1024: (12, 128)},
    32: {70: (2, 3), 90: (2, 13), 300: (7, 38), 512: (12, 64), 1024: (24, 128)},
}
BRIEF_NAME_PARTS = ("voight", "kampff", "kampf", "blade runner", "bladerunner", "replicant", "tyrell")

PALETTE = {
    "O": "6E7CA3",
    "K": "1A1E27",
    "G": "3B4455",
    "H": "93A1BD",
    "A": "FF9A1F",
    "Y": "F5B032",
    "R": "8A4416",
    "W": "FFF6DC",
    "D": "0F3A38",
    "T": "2FA084",
    "L": "A6F0C0",
}


def rgb(hex_text):
    return tuple(int(hex_text[i : i + 2], 16) for i in (0, 2, 4))


ALLOWED = {rgb(h) for h in PALETTE.values()}
OUTLINE = rgb(PALETTE["O"])
LIGHT = {rgb(PALETTE[key]) for key in "AYWR"}
BACKGROUNDS = {"white": (255, 255, 255), "#f0f0f0": (240, 240, 240), "wallpaper": (24, 30, 44)}
MAX_COLOURS = {16: 9, 32: 11, 64: 11}
MIN_BOX = {16: (14, 12), 32: (28, 24), 64: (56, 48)}
# The cone of light, the one part that is not outlined: its first column, its first and last row (it runs
# to the canvas's right edge). Only a light colour inside it may touch transparency.
BEAM = {16: (13, 2, 6), 32: (25, 7, 14), 64: (53, 13, 26)}


class Png:
    """A decoded PNG: rows are bytes of RGBA, so large images are cheap to compare."""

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

    def grid(self):
        """rows of RGB tuples, None where transparent (needs alpha 0 or 255 everywhere)."""
        return [
            [None if self.pixel(x, y)[3] == 0 else self.pixel(x, y)[:3] for x in range(self.width)]
            for y in range(self.height)
        ]


def load(path):
    with open(path, "rb") as f:
        return Png(f.read())


def luminance(colour):
    def part(value):
        value /= 255
        return value / 12.92 if value <= 0.03928 else ((value + 0.055) / 1.055) ** 2.4

    r, g, b = (part(v) for v in colour)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    high, low = sorted((luminance(a), luminance(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


def neighbours(x, y):
    return ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1))


def inside(grid, x, y):
    return 0 <= y < len(grid) and 0 <= x < len(grid[0])


def regions(grid):
    """The number of 4-connected regions of opaque cells."""
    seen, count = set(), 0
    for y, row in enumerate(grid):
        for x, cell in enumerate(row):
            if cell is None or (x, y) in seen:
                continue
            count += 1
            stack = [(x, y)]
            seen.add((x, y))
            while stack:
                cx, cy = stack.pop()
                for nx, ny in neighbours(cx, cy):
                    if inside(grid, nx, ny) and grid[ny][nx] is not None and (nx, ny) not in seen:
                        seen.add((nx, ny))
                        stack.append((nx, ny))
    return count


def bounding_box(grid):
    xs = [x for row in grid for x, cell in enumerate(row) if cell is not None]
    ys = [y for y, row in enumerate(grid) if any(cell is not None for cell in row)]
    return max(xs) - min(xs) + 1, max(ys) - min(ys) + 1


def edge_problems(grid):
    """Opaque cells that touch transparency or the canvas edge and are neither the outline nor the beam.

    The beam is the one part of the sprite that is not outlined: a light colour inside the cone's box
    (BEAM, the exemption stated at the top of tools/make_icons.py). The camera head and the case are not
    exempt, whatever their colour.
    """
    size, bad = len(grid), []
    first_column, first_row, last_row = BEAM[size]
    for y, row in enumerate(grid):
        for x, cell in enumerate(row):
            if cell is None or cell == OUTLINE or (cell in LIGHT and x >= first_column and first_row <= y <= last_row):
                continue
            if any(not inside(grid, nx, ny) or grid[ny][nx] is None for nx, ny in neighbours(x, y)):
                bad.append((x, y, cell))
    return bad


def gap_problems(grid):
    """Rule P7's gap rule: transparent cells shut in by the sprite, and one-cell slots two or more cells long.

    A hole is a transparent cell the outside cannot reach through transparent cells. A slot is a column (or a
    row) of two or more transparent cells with an opaque cell on both sides of each: a gap of one cell
    between two shapes, which closes up at 16 px. A one-cell notch is not a slot. Returns a list of
    ("hole", x, y) and ("slot", "column" or "row", fixed index, first, last).
    """
    height, width = len(grid), len(grid[0])

    def opaque(x, y):
        return inside(grid, x, y) and grid[y][x] is not None

    seen = set()
    stack = [
        (x, y)
        for y in range(height)
        for x in range(width)
        if grid[y][x] is None and (x in (0, width - 1) or y in (0, height - 1))
    ]
    seen.update(stack)
    while stack:
        cx, cy = stack.pop()
        for nx, ny in neighbours(cx, cy):
            if inside(grid, nx, ny) and grid[ny][nx] is None and (nx, ny) not in seen:
                seen.add((nx, ny))
                stack.append((nx, ny))
    problems = [
        ("hole", x, y) for y in range(height) for x in range(width) if grid[y][x] is None and (x, y) not in seen
    ]
    for kind, outer, inner, across in (("column", width, height, (1, 0)), ("row", height, width, (0, 1))):
        for fixed in range(outer):
            run = []
            for step in range(inner + 1):
                x, y = (fixed, step) if kind == "column" else (step, fixed)
                shut = (
                    step < inner
                    and not opaque(x, y)
                    and opaque(x - across[0], y - across[1])
                    and opaque(x + across[0], y + across[1])
                )
                if shut:
                    run.append(step)
                    continue
                if len(run) >= 2:
                    problems.append(("slot", kind, fixed, run[0], run[-1]))
                run = []
    return problems


def committed(size):
    return load(os.path.join(WWW, *COMPOSER[size].split("/")))


def run(argv):
    """make_icons.main(argv) with its output captured: (exit status, stdout)."""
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


def master_grid(png_70):
    """The 64x64 master's cells from experience_70.png (step 1, margin 3), or None without a 64 map."""
    if 64 not in make_icons.MAPS:
        return None
    grid = png_70.grid()
    return [row[3:67] for row in grid[3:67]]


class CommittedFiles(unittest.TestCase):
    """Section 8.4 items 1 to 4 on the files in the repository."""

    def test_paths_and_sizes_are_the_contracts(self):
        composer = {icon.size: icon.path for icon in make_icons.ICONS if icon.group == "composer"}
        self.assertEqual(composer, {size: "src/awol_projector/www/" + path for size, path in COMPOSER.items()})
        navigator = {icon.size: icon.path for icon in make_icons.ICONS if icon.group == "navigator"}
        self.assertEqual(navigator, {size: "src/awol_projector/www/" + path for size, path in NAVIGATOR.items()})
        self.assertEqual(make_icons.SHIPPED, ("composer",), "K17 has not said Navigator ships (icons-design I4)")

    def test_structure(self):
        for size in COMPOSER:
            with self.subTest(size=size):
                png = committed(size)
                self.assertEqual((png.width, png.height), (size, size))
                self.assertEqual((png.depth, png.colour, png.compression, png.filter_method), (8, 6, 0, 0))
                self.assertEqual(png.interlace, 0)
                self.assertEqual(png.filters, {0})
                self.assertEqual(png.chunks, [b"IHDR", b"pHYs", b"IDAT", b"IEND"])
                self.assertEqual(png.phys, (3780, 3780, 1), "96 DPI, FUND 19")

    def test_alpha_and_palette(self):
        for size in COMPOSER:
            with self.subTest(size=size):
                png = committed(size)
                for y in range(size):
                    for x in range(size):
                        r, g, b, a = png.pixel(x, y)
                        self.assertIn(a, (0, 255), "binary alpha at %d,%d" % (x, y))
                        if a == 0:
                            self.assertEqual((r, g, b), (0, 0, 0), "transparent is (0, 0, 0, 0)")
                        else:
                            self.assertIn((r, g, b), ALLOWED, "a colour outside the palette at %d,%d" % (x, y))
                grid = png.grid()
                self.assertEqual([grid[0][0], grid[0][-1], grid[-1][0], grid[-1][-1]], [None] * 4)

    def test_palette_counts_and_outline_contrast(self):
        for size in COMPOSER:
            with self.subTest(size=size):
                colours = {c for row in committed(size).grid() for c in row if c is not None}
                self.assertLessEqual(len(colours), MAX_COLOURS[size])
        self.assertLessEqual(len(PALETTE), 11)
        for name, background in BACKGROUNDS.items():
            with self.subTest(background=name):
                self.assertGreaterEqual(contrast(OUTLINE, background), 3.0, "rule P3")

    def test_sprite_rules(self):
        for size in COMPOSER:
            with self.subTest(size=size):
                grid = committed(size).grid()
                self.assertEqual(regions(grid), 1, "rule P5: one 4-connected region")
                self.assertEqual(edge_problems(grid), [], "rule P3: a closed outline, the beam apart")
                self.assertEqual(gap_problems(grid), [], "rule P7: no hole and no one-cell slot")
                width, height = bounding_box(grid)
                self.assertGreaterEqual(width, MIN_BOX[size][0], "rule P4")
                self.assertGreaterEqual(height, MIN_BOX[size][1], "rule P4")

    def test_files_are_the_generators_maps(self):
        for icon in make_icons.ICONS:
            if icon.group == "composer":
                with self.subTest(size=icon.size):
                    self.assertEqual(committed(icon.size).rows, make_icons.draw(icon))

    def test_the_tool_palette_is_the_one_restated_here(self):
        self.assertEqual(
            {key: "%02X%02X%02X" % value for key, value in make_icons.PALETTE.items()},
            PALETTE,
        )

    def test_the_beam_boxes_are_the_ones_restated_here(self):
        self.assertEqual(make_icons.BEAM, BEAM)
        self.assertEqual(set(make_icons.BEAM), set(make_icons.MAPS))

    def test_no_stray_files(self):
        shipped = set(COMPOSER.values())
        if "navigator" in make_icons.SHIPPED:
            shipped |= set(NAVIGATOR.values())
        found = {path for path in files_under(WWW) if path.startswith(("images/", "icons/"))}
        self.assertEqual(found, shipped)


class Maps(unittest.TestCase):
    """The maps are text, and the generator stops on a bad one before it writes anything."""

    def test_maps_are_palette_keys(self):
        for size, rows in make_icons.MAPS.items():
            with self.subTest(size=size):
                for line in rows:
                    self.assertRegex(line, r"^[. OKGHAYRWDTL]+$")
                self.assertEqual(len(make_icons.sprite(size)), size)

    def test_a_bad_map_stops_the_run_before_any_file(self):
        good = make_icons.MAPS[16]
        flipped = (
            good[:8] + (good[8].replace("O", "G", 1),) + good[9:]
        )  # the first outline cell of row 8 turns gunmetal
        bad = {
            "a key outside the palette": good[:4] + (good[4].replace("W", "Z", 1),) + good[5:],
            "a ragged row": good[:4] + (good[4] + "O",) + good[5:],
            "a wrong map size": good[:-1],
            "an outer-edge cell that is not the outline": flipped,
        }
        for name, rows in bad.items():
            with self.subTest(name), tempfile.TemporaryDirectory() as tmp:
                with mock.patch.dict(make_icons.MAPS, {16: rows}):
                    status, text = run(["--out", tmp])
                self.assertEqual(status, 2, text)
                self.assertEqual(files_under(tmp), set(), "nothing is written after a bad map")

    def test_only_the_beam_may_stand_free_of_the_outline(self):
        """A light colour on the edge of the case or of the camera head stops the run (rule P3).

        The cells are those a looser exemption (any light colour in the right quarter of the canvas) let
        through: the case's right edge, and the head's right-hand corners.
        """
        cases = {
            "16 px, the case's right edge": (16, 12, 13, "A"),
            "16 px, the head's top-right corner": (16, 12, 3, "A"),
            "16 px, the head's bottom-right corner": (16, 12, 5, "A"),
            "16 px, a dark colour on the beam's edge": (16, 14, 3, "G"),
            "32 px, the case's right edge": (32, 26, 25, "A"),
            "32 px, the head's bottom-right corner": (32, 24, 14, "A"),
            "32 px, a dark colour on the beam's edge": (32, 31, 10, "G"),
        }
        for name, (size, x, y, key) in cases.items():
            rows = list(make_icons.MAPS[size])
            line = "".join(rows[y].split())
            rows[y] = line[:x] + key + line[x + 1 :]
            with self.subTest(name), tempfile.TemporaryDirectory() as tmp:
                with mock.patch.dict(make_icons.MAPS, {size: tuple(rows)}):
                    status, text = run(["--out", tmp])
                self.assertEqual(status, 2, text)
                self.assertIn("column %d, row %d" % (x, y), text)
                self.assertEqual(files_under(tmp), set(), "nothing is written after a bad map")

    def test_a_light_colour_inside_the_beam_is_still_accepted(self):
        for size, x, y in ((16, 14, 3), (32, 28, 8)):
            rows = list(make_icons.MAPS[size])
            line = "".join(rows[y].split())
            rows[y] = line[:x] + "W" + line[x + 1 :]
            with self.subTest(size=size), tempfile.TemporaryDirectory() as tmp:
                with mock.patch.dict(make_icons.MAPS, {size: tuple(rows)}):
                    status, text = run(["--out", tmp])
                self.assertEqual(status, 0, text)


def cells(*rows):
    """A grid for the checkers: "." is transparent, any other character an opaque cell."""
    return [[None if char == "." else OUTLINE for char in row] for row in rows]


class Checkers(unittest.TestCase):
    """The test's own checkers, on grids drawn here, so that a checker that never fails is seen."""

    def test_edge_problems_refuses_a_light_colour_off_the_beam_and_a_dark_one_on_it(self):
        amber, dark = rgb(PALETTE["A"]), rgb(PALETTE["G"])
        for size, (x, y), colour, refused in (
            (16, (12, 13), amber, True),  # the case's right edge
            (16, (12, 3), amber, True),  # the head's corner
            (16, (14, 3), dark, True),  # the beam's edge, but not light
            (16, (14, 3), amber, False),  # the beam's edge, light: the one allowed case
            (32, (26, 25), amber, True),
            (32, (24, 14), amber, True),
            (32, (28, 8), dark, True),
            (32, (28, 8), amber, False),
        ):
            grid = [row[:] for row in committed(size).grid()]
            grid[y][x] = colour
            with self.subTest(size=size, cell=(x, y), colour=colour):
                self.assertEqual(bool(edge_problems(grid)), refused)

    def test_gap_problems_finds_a_hole_and_a_slot_and_lets_notches_and_wide_gaps_be(self):
        self.assertEqual(gap_problems(cells("OOO", "O.O", "OOO")), [("hole", 1, 1)])
        self.assertEqual(gap_problems(cells("OOOOO", "O.O.O", "O.O.O", "OOOOO"))[0], ("hole", 1, 1))
        self.assertEqual(gap_problems(cells("O.O", "O.O", "O.O")), [("slot", "column", 1, 0, 2)])
        self.assertEqual(gap_problems(cells("OOO", "...", "OOO")), [("slot", "row", 1, 0, 2)])
        self.assertEqual(gap_problems(cells("O.O", "OOO")), [], "a one-cell notch is not a slot")
        self.assertEqual(gap_problems(cells("O..O", "O..O", "O..O")), [], "two cells are wide enough")
        self.assertEqual(gap_problems(cells(".O.", "OOO", ".O.")), [])


class NavigatorGroup(unittest.TestCase):
    """Item 5: the Navigator group, drawn into a temporary directory whether shipped or not."""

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
        found = {p for p in files_under(self.www) if p.startswith("icons/")}
        self.assertEqual(found, set(NAVIGATOR.values()))

    def test_enlargements_of_the_master_with_the_planned_margins(self):
        master = make_icons.NAV_MASTER
        self.assertEqual(master, 64 if 64 in make_icons.MAPS else 32)
        rows = make_icons.sprite(master)
        cells = [[None if key == "." else rgb(PALETTE[key]) for key in row] for row in rows]
        for size, path in NAVIGATOR.items():
            with self.subTest(size=size):
                png = load(os.path.join(self.www, *path.split("/")))
                self.assertEqual((png.width, png.height), (size, size))
                self.assertEqual((png.depth, png.colour, png.interlace, png.filters), (8, 6, 0, {0}))
                self.assertEqual(png.chunks, [b"IHDR", b"pHYs", b"IDAT", b"IEND"])
                self.assertEqual(png.phys, (3780, 3780, 1))
                step, margin = NAV_PLAN[master][size]
                self.assertEqual(size - master * step, 2 * margin, "whole pixels, the same on both sides")
                clear = b"\x00\x00\x00\x00"
                blank = clear * size
                expected = [blank] * margin
                for cell_row in cells:
                    line = clear * margin
                    for cell in cell_row:
                        line += (bytes(cell) + b"\xff" if cell else clear) * step
                    expected += [line + clear * margin] * step
                expected += [blank] * margin
                # not assertEqual: a failing list of 1024 rows of 4 KB takes unittest many seconds to diff
                if png.rows != expected:
                    first = next(i for i, (a, b) in enumerate(zip(png.rows, expected, strict=True)) if a != b)
                    self.fail("the %d px file differs from the master's enlargement, first at row %d" % (size, first))
                # every step by step block is one colour
                for y in range(margin, margin + master * step, step):
                    for x in range(margin, margin + master * step, step):
                        block = png.rows[y][4 * x : 4 * (x + step)]
                        self.assertEqual(block, block[:4] * step)
                        for dy in range(1, step):
                            self.assertEqual(png.rows[y + dy][4 * x : 4 * (x + step)], block)

    def test_the_master_obeys_the_sprite_rules_too(self):
        png = load(os.path.join(self.www, *NAVIGATOR[70].split("/")))
        grid = master_grid(png)
        if grid is None:
            self.skipTest("no 64 map is drawn")
        self.assertEqual(regions(grid), 1)
        self.assertEqual(edge_problems(grid), [])
        width, height = bounding_box(grid)
        self.assertGreaterEqual((width, height), MIN_BOX[64])
        self.assertLessEqual(len({c for row in grid for c in row if c is not None}), MAX_COLOURS[64])
        self.assertTrue({c for row in grid for c in row if c is not None} <= ALLOWED)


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
                problems.append("<%s> names the picture %r, which the tool does not draw" % (element.tag, value))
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
    """Item 6: driver.xml names the files the tool draws."""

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
            "a picture the tool does not draw": xml_text(extra="<identify_image>extra.png</identify_image>"),
            "display icons without the files": xml_text(extra="<navigator_display_option/>"),
        }
        for name, text in cases.items():
            with self.subTest(name):
                self.assertNotEqual(icon_problems(text), [])

    def test_the_real_driver_xml(self):
        with open(DRIVER_XML, encoding="utf-8") as f:
            problems = icon_problems(f.read())
        self.assertEqual(problems, [], "driver.xml does not declare the icons as icons-design section 3 says")


class Reproduction(unittest.TestCase):
    """Item 8: the tool reproduces the committed files, and --check, --out and --inspect work."""

    def test_out_matches_the_committed_files_and_a_second_run_changes_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            status, text = run(["--out", tmp])
            self.assertEqual(status, 0, text)
            self.assertEqual(files_under(tmp), {"src/awol_projector/www/" + p for p in COMPOSER.values()})
            first = {}
            for size, path in COMPOSER.items():
                full = os.path.join(tmp, "src", "awol_projector", "www", *path.split("/"))
                self.assertEqual(load(full).rows, committed(size).rows)
                with open(full, "rb") as f:
                    first[full] = f.read()
            status, text = run(["--out", tmp])
            self.assertEqual(status, 0, text)
            self.assertNotIn("wrote", text)
            for full, data in first.items():
                with open(full, "rb") as f:
                    self.assertEqual(f.read(), data)

    def test_two_runs_write_the_same_bytes(self):
        with tempfile.TemporaryDirectory() as one, tempfile.TemporaryDirectory() as two:
            run(["--navigator", "--out", one])
            run(["--navigator", "--out", two])
            self.assertEqual(files_under(one), files_under(two))
            for path in files_under(one):
                with open(os.path.join(one, path), "rb") as a, open(os.path.join(two, path), "rb") as b:
                    self.assertEqual(a.read(), b.read(), path)

    def test_check_agrees_with_the_repository(self):
        status, text = run(["--check"])
        self.assertEqual(status, 0, text)
        self.assertIn("0 of 2 icon files differ", text)

    def test_check_names_a_file_that_differs_and_writes_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            run(["--out", tmp])
            damaged = os.path.join(tmp, "src", "awol_projector", "www", *SMALL.split("/"))
            with open(damaged, "rb") as f:
                data = bytearray(f.read())
            data[-20] ^= 0xFF  # inside the IDAT's data or its CRC: the file no longer decodes to the art
            with open(damaged, "wb") as f:
                f.write(data)
            os.remove(os.path.join(tmp, "src", "awol_projector", "www", *LARGE.split("/")))
            status, text = run(["--check", "--out", tmp])
            self.assertEqual(status, 1)
            self.assertIn("differs  src/awol_projector/www/" + SMALL, text)
            self.assertIn("differs  src/awol_projector/www/" + LARGE, text)
            self.assertFalse(os.path.exists(os.path.join(tmp, "src", "awol_projector", "www", *LARGE.split("/"))))
            with open(damaged, "rb") as f:
                self.assertEqual(f.read(), bytes(data), "--check writes no icon")

    def test_a_file_with_the_same_pixels_is_left_alone(self):
        with tempfile.TemporaryDirectory() as tmp:
            run(["--out", tmp])
            path = os.path.join(tmp, "src", "awol_projector", "www", *SMALL.split("/"))
            png = load(path)
            raw = b"".join(b"\x00" + row for row in png.rows)
            recompressed = bytearray(SIGNATURE)
            for kind, body in (
                (b"IHDR", struct.pack(">IIBBBBB", 16, 16, 8, 6, 0, 0, 0)),
                (b"pHYs", struct.pack(">IIB", 3780, 3780, 1)),
                (b"IDAT", zlib.compress(raw, 0)),  # stored blocks: other bytes, same pixels
                (b"IEND", b""),
            ):
                recompressed += struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
            with open(path, "wb") as f:
                f.write(recompressed)
            status, text = run(["--out", tmp])
            self.assertEqual(status, 0, text)
            self.assertIn("unchanged src/awol_projector/www/" + SMALL, text)
            with open(path, "rb") as f:
                self.assertEqual(f.read(), bytes(recompressed))

    def test_a_file_without_the_96_dpi_chunk_is_rewritten(self):
        with tempfile.TemporaryDirectory() as tmp:
            run(["--out", tmp])
            path = os.path.join(tmp, "src", "awol_projector", "www", *SMALL.split("/"))
            with open(path, "rb") as f:
                data = f.read()
            start = data.index(b"pHYs") - 4
            with open(path, "wb") as f:
                f.write(data[:start] + data[start + 21 :])  # length, type, 9 bytes of data, CRC
            status, text = run(["--check", "--out", tmp])
            self.assertEqual(status, 1, text)
            status, text = run(["--out", tmp])
            self.assertEqual(status, 0, text)
            self.assertIn("wrote     src/awol_projector/www/" + SMALL, text)
            self.assertEqual(load(path).phys, (3780, 3780, 1))

    def test_inspect_writes_the_review_sheets(self):
        with tempfile.TemporaryDirectory() as tmp, tempfile.TemporaryDirectory() as sheets:
            status, text = run(["--out", tmp, "--inspect", sheets])
            self.assertEqual(status, 0, text)
            self.assertEqual(files_under(sheets), {"sheet.png", "sheet_navigator.png"})
            for name in ("sheet.png", "sheet_navigator.png"):
                with self.subTest(name):
                    png = load(os.path.join(sheets, name))
                    self.assertGreater(png.width, 400)
                    self.assertGreater(png.height, 400)
                    self.assertTrue(all(set(row[3::4]) == {255} for row in png.rows), "a sheet is opaque")
            # --check never writes an icon, but a sheet was asked for
            with tempfile.TemporaryDirectory() as again:
                status, _ = run(["--check", "--inspect", again])
                self.assertEqual(status, 0)
                self.assertEqual(files_under(again), {"sheet.png", "sheet_navigator.png"})


class Provenance(unittest.TestCase):
    """Item 9: no stray chunk, no name of the film or the machine, no image the tool did not draw."""

    def test_no_file_name_or_driver_xml_text_names_the_film_or_the_machine(self):
        with open(DRIVER_XML, encoding="utf-8") as f:
            xml = f.read().lower()
        names = [path.lower() for path in files_under(WWW)] + [icon.path.lower() for icon in make_icons.ICONS]
        for part in BRIEF_NAME_PARTS:
            self.assertNotIn(part, xml, "driver.xml names the film or the machine (O4)")
            for name in names:
                self.assertNotIn(part, name, "a file name names the film or the machine (O4)")

    def test_every_image_in_the_repository_is_the_generators_output(self):
        shipped = {icon.path for icon in make_icons.ICONS if icon.group in make_icons.SHIPPED}
        magic = (b"\x89PNG", b"GIF8", b"\xff\xd8\xff", b"\x00\x00\x01\x00")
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

    def test_the_tool_holds_no_image_data(self):
        with open(os.path.join(TOOLS, "make_icons.py"), "rb") as f:
            source = f.read()
        self.assertNotIn(SIGNATURE, source)
        self.assertNotIn(b"base64", source)
        self.assertNotIn(b"import PIL", source)


if __name__ == "__main__":
    unittest.main()
