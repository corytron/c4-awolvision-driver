#!/usr/bin/env python3
"""Render the AWOL projector driver's device icon: the LTV-3500 Pro as a crisp, symmetric low-poly figure.

The contracts are docs/icons-design.md (sections 5 to 8, and section 13, round 5) and
docs/projector-driver-design.md sections 4 and 10 (N1 to N3, E6). Round 5 (2.0 beta 2, issue #50) follows the
owner's style reference, a faceted low-poly figurine: few, large, regular facets, mirrored left and right, each one
flat colour with sharp edges, matte, calm, in two dark tones, a deep charcoal to an iron grey for the body and a
darker iron ore for the window and the trim; its second pass made it darker and zoomed in, at the owner's word on
the first. This tool renders the 16 and 32 px Composer pair and the five Navigator sizes, 70, 90, 300, 512 and 1024
px, each natively at its own size (nothing is ever scaled up). It is run by hand, only when the art changes. It
needs numpy (nothing else outside the standard library), which CI does not install, so nothing CI runs imports it:
the seven PNGs it writes are committed and are the source of truth, and tools/make_icons.py (standard library only)
checks their properties in CI. It writes through make_icons.py's PNG writer, takes its paths from make_icons.py, and
refuses to write a file that make_icons.py's check would refuse.

    python3 tools/icons/render_device.py              render the seven icons into the repository
    python3 tools/icons/render_device.py --out DIR    the same files under DIR (DIR replaces the repository root:
                                                      DIR/src/awol_ltv3500/www/images/... and icons/...)
    python3 tools/icons/render_device.py --check      write nothing; exit 1 and name each committed file whose
                                                      pixels differ from the render (under --out DIR if given)

Exit status: 0 done (or every file up to date with --check); 1 a committed file differs (--check), or a render
breaks a rule of make_icons.py and nothing is written; 2 a usage error.

The model (icons-design 13.2). The projector's published size, 599 x 353 x 145 mm (width, depth, height), lofted
from horizontal rings (BODY): each ring is the plan's rounded rectangle at one height, cut into the same number of
segments (LEVELS: so many along the front, round each corner, along the side and along the rear), so every ring has
the same count of vertices and is mirrored about the body's centre plane x = 0. Rings alternate between the
segments' ends and their middles, and two neighbouring rings of different kinds are joined by a regular strip of
triangles (each vertex meets six), the lattice of the reference's facets; two rings of the same kind (the trim band,
the upper waist) are joined by quads cut on a diagonal mirrored about x = 0. From the base up: the base, curving
under; the lower waist; the trim line, a band of the dark tone; the upper waist; the lid's edge; the bullnose, two
rows of facets that curve the lid over the front (64 deep, 58 tall) and round its sides and rear a little; the top's
outline. The top rises in a low hip from that outline to a ridge ring and falls again to the window's rim, so the
frame round the window is two rows of facets. The window is a recess of the dark tone, an inverted pyramid from the
rim (the lens well's real opening, 512 x 142 mm, 72 behind the front) to the lens at its bottom. The long faces bow
out a few millimetres and the top domes a little (BULGE, CROWN), so they break into planes. Nothing is random: no
jitter, no hash, no relief, no grain.

The look. Two materials only, each a ramp between two sRGB colours (TONES): the body, from a deep charcoal to an
iron grey, and the darker iron ore of the window and the trim. A facet's place on its ramp is a soft key light from
the upper left, a soft fill from the right and a little sky (SHADE), the same for every pixel of the facet: flat
colour, no gradient, texture or noise inside a facet, no black. The light reads each facet's orientation in the same
mesh with its pillow SHADING_PILLOW times deeper, so that neighbouring planes differ enough to read as facets, like
the reference's, while the silhouette and the trim line stay straight; the tones change smoothly and symmetrically
across the figure, never at random. Inside the window the key's place is taken by WELL_LIGHT, from the front and
above, and the light reads the walls in a well SHADING_WELL times deeper: the far wall, facing the viewer, is the
window's lightest plane and the end walls its darkest, so the window reads as a recess, not a flat inlay. The ground
is not drawn: its shadow is black with partial alpha, a soft contact shadow round the footprint (CONTACT), the
icon's only soft area besides its edge.

The sizes. No icon is a reduction of another or of a master: each is the model built at its own level of detail
(LEVELS: fewer, larger facets at 70 and 90 px, fewer again at 32 and fewest at 16, where the trim and the hip are
left out), rendered with its own supersampling (8 times in each direction, 6 at 1024 px) and box-averaged. The pair
fills its canvas and its coverage is firmed a little, so its edge is crisp at 1x (the shadow keeps its soft alpha).
The Navigator set fills its frame (NAV_FRAME: the silhouette spans 96 % of the width, past the 888/1024 of Snap
One's template box at the owner's word, centred across, its middle row the middle of the box, the bottom left for
the shadow, which fades out before the canvas's sides). Each supersampled image is drawn a band of rows at a time
(BAND_SAMPLES), so the 1024 px render needs little memory.

Provenance (icons-design 7.3). No photograph or other image is traced, sampled, imported or used as an underlay:
the model is numbers in this file. The size is the published specification; a few proportions (the bullnose, the
well's opening, the corner radii) were read off public review photographs and the maker's product renders by eye,
the way one reads a ruler held against a picture, and the pictures were never in the repository. The owner's style
reference (a photograph of a faceted fox figurine, kept in local/) was looked at for its style only.

Determinism: no randomness and no clock. The same numpy and zlib give the same bytes; another numpy may move a
pixel by a level, and a re-render is then an art change, reviewed as one. Parallelism: the renders run in a process
pool, at most JOBS at once (default: nproc), the longest first; JOBS=1 renders one after the other.
"""

import argparse
import math
import os
import sys
from concurrent.futures import ProcessPoolExecutor

try:
    import numpy as np
except ImportError:  # pragma: no cover - the VM has numpy; CI never runs this tool
    sys.exit("render_device: needs numpy (python3 -m pip install --user numpy); CI never runs this tool")

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(TOOLS)
sys.path.insert(0, TOOLS)  # also under python3 -I, which leaves the script's directory out

import make_icons  # noqa: E402

# ---------------------------------------------------------------- dimensions (mm): x across, y up, z to the front
W, D, H = 599.0, 353.0, 145.0
HW, ZF, ZR = W / 2, D / 2, -D / 2
R_FRONT, R_REAR = 55.0, 41.0  # the plan's corner radii at the lid's edge
OPENING = dict(hx=256.0, zf=ZF - 72.0, zr=ZF - 214.0)  # the lens well's opening in the top
LENS = dict(hx=52.0, zf=ZF - 91.0, zr=ZF - 116.0)  # the lens window at the bottom of the well
WELL_DEPTH = 62.0

# The rings of the body, from the base up: (name, y, inset at the sides, at the front, at the rear, corner radius at
# the front, at the rear, phase: 0 at the segments' ends, 1 at their middles). An inset is measured in from the lid's
# edge, the widest ring. The strip that ends at "trim_hi" is the trim line, in the dark tone.
BODY = (
    ("base", 0.0, 22.0, 40.0, 18.0, 38.0, 28.0, 1),
    ("foot", 20.0, 9.0, 14.0, 7.0, 48.0, 35.0, 0),
    ("belly", 44.0, 3.0, 4.0, 2.0, 53.0, 40.0, 1),
    ("trim_lo", 63.0, 1.5, 2.0, 1.5, 54.0, 40.0, 0),
    ("trim_hi", 72.0, 1.5, 2.0, 1.5, 54.0, 40.0, 0),
    ("lid", 87.0, 0.0, 0.0, 0.0, R_FRONT, R_REAR, 0),
    ("bevel", 127.0, 7.0, 19.0, 5.0, 50.0, 37.0, 1),
    ("top", H, 24.0, 64.0, 26.0, 34.0, 24.0, 0),
)

# How far each ring's straight sides bow out (mm, at the front and rear centre, at the middle of the sides): the
# figure's slight pillow, so the long faces are broken into planes.
BULGE = {
    "base": (3.0, 1.0),
    "foot": (5.5, 2.0),
    "belly": (6.5, 2.5),
    "trim_lo": (6.0, 2.0),
    "trim_hi": (6.0, 2.0),
    "lid": (6.0, 2.0),
    "bevel": (4.5, 1.5),
    "top": (2.0, 1.0),
}
CROWN = 6.5  # the top's dome (mm at the centre), the window's rim rising with it
# The tones are read from the same mesh with its pillow (BULGE and CROWN) this many times deeper: the same triangles in
# the same places, each turned further, so that neighbouring planes differ enough to read as facets while the
# silhouette and the trim line stay straight and true to the unit.
SHADING_PILLOW = 13.5
# The light reads the window's walls in a well this many times deeper (the shading mesh only), so the walls turn
# steeper and differ under WELL_LIGHT: the far wall, facing the viewer, lighter, the end walls darker, and the
# recess reads as one (with the true depth they all face up alike and the window reads as a flat inlay).
SHADING_WELL = 3.0
FACET_GAIN = 1.0

# The level of detail per output: segments of each half-outline (along the front, round each corner, along the
# side, along the rear), the hip of the top (degrees; 0 leaves it flat) and whether the trim band is drawn. SIZES
# gives each output its level, its supersampling in each direction and its frame.
LEVELS = {
    "nav": dict(seg=(2, 2, 1, 2), hip=12.0, trim=True),
    "nav_small": dict(seg=(2, 1, 1, 2), hip=12.0, trim=True),
    32: dict(seg=(2, 1, 1, 2), hip=7.0, trim=True),
    16: dict(seg=(1, 1, 1, 1), hip=0.0, trim=False),
}
SIZES = {
    1024: dict(level="nav", ss=6, frame="navigator"),
    512: dict(level="nav", ss=8, frame="navigator"),
    300: dict(level="nav", ss=8, frame="navigator"),
    90: dict(level="nav_small", ss=8, frame="navigator"),
    70: dict(level="nav_small", ss=8, frame="navigator"),
    32: dict(level=32, ss=8, frame="fill"),
    16: dict(level=16, ss=8, frame="fill"),
}

# ---------------------------------------------------------------- the look
# Each material is a ramp from its darkest to its lightest sRGB colour; a facet's shade (0 to 1) picks its colour.
TONES = {
    "body": ("#35383c", "#71767e"),  # deep charcoal to iron grey: the front and right end about #43474c, top #60646b
    "dark": ("#1d1f22", "#3e4146"),  # iron ore: the trim about #25272b, the window's walls #2e3034 to #3d4044
}
L_KEY = (-0.60, 0.76, 0.18)  # a soft key from the upper left (and a little toward the viewer)
L_FILL = (0.95, 0.30, -0.05)  # a soft fill from the right
WELL_LIGHT = (-0.30, 0.55, 0.78)  # the key's place inside the window: from the front, above and a little left
SHADE = dict(base=0.06, key=0.92, fill=0.14, sky=0.04)
CAMERA = dict(yaw=34.0, elevation=36.0, distance=2600.0, target=(0.0, 40.0, 0.0))  # round 2's view
# The Navigator frame (icons-design R28): the silhouette spans WIDTH of the canvas, centred across, and its middle row
# is MIDDLE of the canvas down, the middle of Snap One's OS 3 template box (docs/research/12-navigator-halo-icons.md
# section 4: an 888 by 888 box 32 from the top of a 1024 canvas), which leaves the bottom for the shadow. WIDTH is
# past the box's 888/1024 at the owner's word ("zoom in", #50): a long, low body at three quarters otherwise reads
# smaller than the stock art's near-square devices. The shadow beyond the ends fades out within EDGE of the sides.
NAV_FRAME = dict(width=0.96, margin=0.0, middle=(32.0 + 888.0 / 2) / 1024, edge=0.02)
# The contact shadow, in mm on the ground from the footprint's outline: a dark core and a wider soft skirt, nudged a
# little back, away from the key light, faded to nothing by fade_mm so it ends well inside the canvas.
CONTACT = dict(core=0.34, core_mm=10.0, skirt=0.20, skirt_mm=24.0, fade_mm=(12.0, 40.0), offset=(0.0, -6.0))
BAND_SAMPLES = 600_000  # supersamples drawn at once: a band of rows


def nrm(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def colour(text):
    return np.array([int(text[i : i + 2], 16) for i in (1, 3, 5)], float) / 255.0


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


# ---------------------------------------------------------------- rings
def half_outline(hx, zf, zr, rf, rr, seg):
    """The right half (x >= 0) of a rounded rectangle, from the front centre to the rear centre, as a list of
    segments, each a function of t in [0, 1] giving (x, z). SEG is (front, each corner, side, rear) counts."""
    nf, nc, ns, nr = seg
    out = []

    def line(a, b):
        return lambda t: (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)

    def arc(cx, cz, r, a0, a1):
        def point(t):
            a = math.radians(a0 + (a1 - a0) * t)
            return (cx + r * math.cos(a), cz + r * math.sin(a))

        return point

    for i in range(nf):
        out.append(line(((hx - rf) * i / nf, zf), ((hx - rf) * (i + 1) / nf, zf)))
    for i in range(nc):
        out.append(arc(hx - rf, zf - rf, rf, 90 - 90 * i / nc, 90 - 90 * (i + 1) / nc))
    side = (zf - rf) - (zr + rr)
    for i in range(ns):
        out.append(line((hx, zf - rf - side * i / ns), (hx, zf - rf - side * (i + 1) / ns)))
    for i in range(nc):
        out.append(arc(hx - rr, zr + rr, rr, -90 * i / nc, -90 * (i + 1) / nc))
    for i in range(nr):
        out.append(line((hx - rr - (hx - rr) * i / nr, zr), (hx - rr - (hx - rr) * (i + 1) / nr, zr)))
    return out


def ring(hx, zf, zr, rf, rr, seg, phase, bulge=(0.0, 0.0)):
    """The whole outline as 2S points (x, z), mirrored about x = 0: at the segments' ends (phase 0, starting at the
    front centre) or at their middles (phase 1). Point i lies at parameter i (phase 0) or i + 1/2 (phase 1) round
    the outline, so the two kinds interleave."""
    segs = half_outline(hx, zf, zr, rf, rr, seg)
    if phase == 0:
        right = [segs[0](0.0)] + [s(1.0) for s in segs]
        left = [(-x, z) for x, z in right[-2:0:-1]]
    else:
        right = [s(0.5) for s in segs]
        left = [(-x, z) for x, z in right[::-1]]
    pts = np.array(right + left, float)
    # a pillow: the straight front and rear bow out by bulge[0] at the centre, the sides by bulge[1] at their middle
    x, z = pts[:, 0], pts[:, 1]
    on_front, on_rear, on_side = np.abs(z - zf) < 1e-6, np.abs(z - zr) < 1e-6, np.abs(np.abs(x) - hx) < 1e-6
    pts[on_front, 1] += bulge[0] * np.clip(1 - (x[on_front] / max(hx - rf, 1e-6)) ** 2, 0.0, 1.0)
    pts[on_rear, 1] -= bulge[0] * np.clip(1 - (x[on_rear] / max(hx - rr, 1e-6)) ** 2, 0.0, 1.0)
    mid, half = ((zf - rf) + (zr + rr)) / 2, max(((zf - rf) - (zr + rr)) / 2, 1e-6)
    pts[on_side, 0] += np.sign(x[on_side]) * bulge[1] * np.clip(1 - ((z[on_side] - mid) / half) ** 2, 0.0, 1.0)
    return pts


class Mesh:
    """The figure at one level of detail: vertices, triangles and a material per triangle."""

    def __init__(self, level, pillow=1.0, well=1.0):
        seg, hip, trim = level["seg"], level["hip"], level["trim"]
        depth = WELL_DEPTH * well
        self.verts, self.tris, self.mats = [], [], []
        rings = []  # (vertex ids, phase, name)
        for name, y, side, front, rear, rf, rr, phase in BODY:
            if not trim and name in ("trim_lo", "trim_hi"):
                continue
            pts = ring(HW - side, ZF - front, ZR + rear, rf, rr, seg, phase, [pillow * b for b in BULGE[name]])
            rings.append((self.add(pts, y), phase, name))
        # the strips of the body's sides: the one up to the trim's upper ring is the dark trim line
        for (a, pa, _), (b, pb, upper) in zip(rings[:-1], rings[1:], strict=True):
            self.strip(a, pa, b, pb, "dark" if upper == "trim_hi" else "body")
        # the top: from its outline up a low hip to a ridge and down to the window's rim, then the window, a recess
        top_ids, _, _ = rings[-1]
        _, y_top, side, front, rear, rf, rr, _ = BODY[-1]
        o = OPENING
        rim_pts = ring(o["hx"], o["zf"], o["zr"], 0.0, 0.0, seg, 0)
        if hip > 0:
            outer = ring(HW - side, ZF - front, ZR + rear, rf, rr, seg, 1, [pillow * b for b in BULGE["top"]])
            inner = ring(o["hx"], o["zf"], o["zr"], 0.0, 0.0, seg, 1)
            mid = (outer + inner) / 2
            rise = math.tan(math.radians(hip)) * np.linalg.norm(outer - inner, axis=1) / 2
            ridge = self.add(mid, y_top + rise)
            rim = self.add(rim_pts, y_top)
            self.strip(top_ids, 0, ridge, 1, "body")
            self.strip(ridge, 1, rim, 0, "body")
        else:
            rim = self.add(rim_pts, y_top)
            self.strip(top_ids, 0, rim, 0, "body")
        ln = LENS
        lens = self.add(ring(ln["hx"], ln["zf"], ln["zr"], 0.0, 0.0, seg, 1), y_top - depth)
        first_wall = len(self.tris)
        self.strip(rim, 0, lens, 1, "dark")
        centre = len(self.verts)
        self.verts.append((0.0, y_top - depth, (ln["zf"] + ln["zr"]) / 2))
        n = len(lens)
        for i in range(n):
            self.tri(centre, lens[i], lens[(i + 1) % n], "dark")
        self.well = np.arange(len(self.tris)) >= first_wall  # the facets inside the window: its walls and the lens
        self.V = np.array(self.verts, float)
        # the top's dome: the top and the window rise with a smooth bump, the bullnose's middle ring and the lid's
        # edge do not; the rings below the trim's top rise with it too, a little, where the bump reaches them (the
        # middle of the front and the rear), which turns the lower facets of the shading mesh (the look of round 5's
        # first pass, kept); the well's bottom (the lens and its centre) rises with the rim above it
        x, y, z = self.V[:, 0], self.V[:, 1], self.V[:, 2]
        bump = np.clip(1 - (x / HW) ** 2, 0, 1) * np.clip(1 - (z / (D / 2)) ** 2, 0, 1)
        weight = smoothstep(127.0, H, np.where(y < H - WELL_DEPTH + 1, H, y))
        weight[lens[0] :] = 1.0
        self.V[:, 1] += pillow * CROWN * bump * weight
        self.T = np.array(self.tris, np.int64)
        self.M = np.array(self.mats)
        if self.unmirrored():
            raise ValueError("the mesh is not mirrored about x = 0: %d facets have no twin" % self.unmirrored())

    def unmirrored(self):
        """How many facets (not collapsed to a line or a point) lack a twin of the same material mirrored about
        x = 0 (icons-design R22)."""

        def at(i, sign):
            x, y, z = np.round(self.V[i], 5)
            return (sign * x + 0.0, y, z)

        facets = {}
        for tri, mat in zip(self.T, self.M, strict=True):
            corners = frozenset(at(i, 1) for i in tri)
            if len(corners) == 3:
                facets[corners] = mat
        return sum(
            facets.get(frozenset((-x + 0.0, y, z) for x, y, z in corners)) != mat for corners, mat in facets.items()
        )

    def add(self, pts, y):
        ys = np.broadcast_to(np.asarray(y, float), (len(pts),))
        first = len(self.verts)
        self.verts += [(x, yy, z) for (x, z), yy in zip(pts, ys, strict=True)]
        return list(range(first, first + len(pts)))

    def tri(self, a, b, c, mat):
        self.tris.append((a, b, c))
        self.mats.append(mat)

    def strip(self, a, pa, b, pb, mat):
        """Join the rings A and B (vertex ids, the same count) with triangles: the regular lattice between rings of
        different phases, quads cut on a diagonal mirrored about x = 0 between rings of the same phase."""
        n = len(a)
        if pa != pb:
            even, odd = (a, b) if pa == 0 else (b, a)
            for i in range(n):
                j = (i + 1) % n
                self.tri(even[i], even[j], odd[i], mat)
                self.tri(odd[i], odd[j], even[j], mat)
            return
        # rings of phase 1 have no vertex on x = 0, so a quad would straddle the centre line and break the mirror
        assert pa == 0, "quads join rings of phase 0 only"
        half = n // 2
        for i in range(n):
            j = (i + 1) % n
            if i < half:  # the right half: the diagonal from a[i] to b[j]
                self.tri(a[i], a[j], b[j], mat)
                self.tri(a[i], b[j], b[i], mat)
            else:  # the left half, mirrored: from a[j] to b[i]
                self.tri(a[i], a[j], b[i], mat)
                self.tri(a[j], b[j], b[i], mat)


# ---------------------------------------------------------------- camera and raster
class Camera:
    def __init__(self, yaw, elevation, distance, target):
        self.target = np.array(target, float)
        y, e = math.radians(yaw), math.radians(elevation)
        self.eye = self.target + distance * np.array(
            [math.sin(y) * math.cos(e), math.sin(e), math.cos(y) * math.cos(e)]
        )
        self.f = nrm(self.target - self.eye)
        self.r = nrm(np.cross(self.f, [0.0, 1.0, 0.0]))
        self.u = np.cross(self.r, self.f)

    def plane(self, points):
        d = points - self.eye
        zc = d @ self.f
        return (d @ self.r) / zc, (d @ self.u) / zc, zc


def raster(px, py, dep, tris, width, nrows, row0, ids):
    """The triangle id per sample of the NROWS rows from ROW0 (a band of the image; the sample positions stay those
    of the whole image), with a perspective-correct z-buffer."""
    zbuf = np.full((nrows, width), np.inf)
    tid = np.full((nrows, width), -1, np.int32)
    for t in ids:
        i0, i1, i2 = tris[t]
        x0, y0, x1, y1, x2, y2 = px[i0], py[i0], px[i1], py[i1], px[i2], py[i2]
        area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        if abs(area) < 1e-9:
            continue
        xa, xb = max(int(math.floor(min(x0, x1, x2))), 0), min(int(math.ceil(max(x0, x1, x2))), width - 1)
        ya, yb = max(int(math.floor(min(y0, y1, y2))), row0), min(int(math.ceil(max(y0, y1, y2))), row0 + nrows - 1)
        if xa > xb or ya > yb:
            continue
        gx, gy = np.meshgrid(np.arange(xa, xb + 1) + 0.5, np.arange(ya, yb + 1) + 0.5)
        w0 = ((x1 - gx) * (y2 - gy) - (x2 - gx) * (y1 - gy)) / area
        w1 = ((x2 - gx) * (y0 - gy) - (x0 - gx) * (y2 - gy)) / area
        w2 = 1 - w0 - w1
        inside = (w0 >= -1e-9) & (w1 >= -1e-9) & (w2 >= -1e-9)
        if not inside.any():
            continue
        z = 1.0 / (w0 / dep[i0] + w1 / dep[i1] + w2 / dep[i2])
        sub = zbuf[ya - row0 : yb - row0 + 1, xa : xb + 1]
        nearer = inside & (z < sub)
        sub[nearer] = z[nearer]
        tid[ya - row0 : yb - row0 + 1, xa : xb + 1][nearer] = t
    return tid


def sd_rrect(px, pz, hx, hz, r):
    qx = np.abs(px) - (hx - r)
    qz = np.abs(pz) - (hz - r)
    return np.hypot(np.maximum(qx, 0), np.maximum(qz, 0)) + np.minimum(np.maximum(qx, qz), 0) - r


# ---------------------------------------------------------------- one render
class Scene:
    """One output's mesh, camera, frame and the flat colour of every facet; band() draws a band of rows."""

    def __init__(self, size):
        spec = SIZES[size]
        self.size, self.ss = size, spec["ss"]
        self.mesh = mesh = Mesh(LEVELS[spec["level"]])
        self.cam = cam = Camera(**CAMERA)
        self.big = big = size * self.ss
        a, b, self.zc = cam.plane(mesh.V)
        self.navigator = spec["frame"] == "navigator"
        if self.navigator:
            width = min(NAV_FRAME["width"], 1 - 2 * NAV_FRAME["margin"] / size)
            scale = big * width / (a.max() - a.min())
            ox = big / 2 - scale * (a.min() + a.max()) / 2
            oy = big * NAV_FRAME["middle"] + scale * (b.min() + b.max()) / 2
        else:  # the pair fills its canvas across, centred down with a little room for the shadow below
            scale = big / (a.max() - a.min())
            ox = big / 2 - scale * (a.min() + a.max()) / 2
            oy = big * 0.47 + scale * (b.min() + b.max()) / 2
        self.scale, self.ox, self.oy = scale, ox, oy
        self.px, self.py = ox + scale * a, oy - scale * b
        ty = self.py[mesh.T]
        self.ty0, self.ty1 = ty.min(1), ty.max(1)
        # the tones come from the same mesh with its pillow exaggerated (SHADING_PILLOW): the same triangles, so each
        # facet keeps its place, but turned further, so neighbouring facets differ enough to read as planes
        self.colours = facet_colours(mesh, Mesh(LEVELS[spec["level"]], SHADING_PILLOW, SHADING_WELL), cam)

    def band(self, row0, nrows):
        """(premultiplied colour, alpha, the object's coverage) of the supersampled rows ROW0 .. ROW0 + NROWS,
        reduced to output pixels."""
        cam, big, scale = self.cam, self.big, self.scale
        near = np.nonzero((self.ty1 >= row0 - 1) & (self.ty0 <= row0 + nrows + 1))[0]
        tid = raster(self.px, self.py, self.zc, self.mesh.T, big, nrows, row0, near)
        hit = tid >= 0
        rgb = np.zeros((nrows, big, 3))
        alpha = np.zeros((nrows, big))
        rgb[hit] = self.colours[tid[hit]]
        alpha[hit] = 1.0
        # the ground: not drawn, only its contact shadow, black with alpha
        cols, rows = np.meshgrid(np.arange(big) + 0.5, np.arange(row0, row0 + nrows) + 0.5)
        sa, sb = (cols - self.ox) / scale, -(rows - self.oy) / scale
        dy = cam.f[1] + sa * cam.r[1] + sb * cam.u[1]
        down = dy < -1e-6
        t = np.where(down, -cam.eye[1] / np.where(down, dy, -1.0), np.inf)
        gx = cam.eye[0] + t * (cam.f[0] + sa * cam.r[0] + sb * cam.u[0])
        gz = cam.eye[2] + t * (cam.f[2] + sa * cam.r[2] + sb * cam.u[2])
        c = CONTACT
        dist = np.maximum(sd_rrect(gx - c["offset"][0], gz - c["offset"][1], HW, D / 2, 48.0), 0.0)
        ground = ~hit & down
        shadow = c["core"] * np.exp(-dist / c["core_mm"]) + c["skirt"] * np.exp(-dist / c["skirt_mm"])
        shadow *= 1 - smoothstep(c["fade_mm"][0], c["fade_mm"][1], dist)
        if self.navigator:
            # the art reaches close to the canvas's sides, so the shadow beyond its ends is faded out before the
            # edge: nothing within a pixel of the left or right edge, the whole shadow from NAV_FRAME's edge in
            edge = np.minimum(cols, big - cols) / self.ss
            shadow *= smoothstep(1.0, 1.0 + max(1.0, NAV_FRAME["edge"] * self.size), edge)
        alpha[ground] = np.clip(shadow[ground], 0.0, 1.0)
        ss, n = self.ss, self.size
        prem = (rgb * alpha[..., None]).reshape(nrows // ss, ss, n, ss, 3).mean(axis=(1, 3))
        al = alpha.reshape(nrows // ss, ss, n, ss).mean(axis=(1, 3))
        cov = hit.reshape(nrows // ss, ss, n, ss).mean(axis=(1, 3))
        return prem, al, cov


def shade_of(normal, well):
    """The place on its ramp (0 to 1, not clipped) of a facet facing NORMAL: SHADE's key, fill and sky; inside the
    window (WELL) the key's place is taken by WELL_LIGHT, from the front and above: the far wall, facing the viewer,
    takes the light, the end walls fall into shadow, and the recess reads as one."""
    key = np.clip(normal @ nrm(L_KEY), 0.0, 1.0)
    key[well] = np.clip(normal[well] @ nrm(WELL_LIGHT), 0.0, 1.0)
    fill = np.clip(normal @ nrm(L_FILL), 0.0, 1.0)
    sky = 0.5 + 0.5 * normal[:, 1]
    return SHADE["base"] + SHADE["key"] * key + SHADE["fill"] * fill + SHADE["sky"] * sky


def facet_colours(mesh, shading, cam):
    """The flat sRGB colour (0 to 1) of every triangle of MESH: its material's ramp at its shade, from the
    orientation of the same triangle in SHADING."""

    def raw(m):
        v = m.V[m.T]
        n = np.cross(v[:, 1] - v[:, 0], v[:, 2] - v[:, 0])
        return n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None], v.mean(axis=1)

    true, centre = raw(mesh)
    normal, _ = raw(shading)
    # the strips' winding is not kept: a visible facet faces the eye, so its true normal is turned that way, and the
    # shading normal (the same triangle, the same winding) with it
    facing = np.where((true * (cam.eye - centre)).sum(1) < 0, -1.0, 1.0)[:, None]
    plain = shade_of(true * facing, mesh.well)
    turned = shade_of(normal * facing, mesh.well)
    # the facets' modulation, what the deeper pillow adds to the plain mesh's tones, scaled by FACET_GAIN
    shade = np.clip(plain + FACET_GAIN * (turned - plain), 0.0, 1.0)
    out = np.zeros((len(mesh.T), 3))
    for name, (dark, light) in TONES.items():
        m = mesh.M == name
        out[m] = colour(dark) + (colour(light) - colour(dark)) * shade[m][:, None]
    return out


def render(size):
    """The RGBA pixels (size x size x 4, uint8) of one output, drawn a band of rows at a time."""
    scene = Scene(size)
    ss = scene.ss
    step = max(1, BAND_SAMPLES // (scene.big * ss)) * ss  # whole output rows per band
    parts = [scene.band(row0, min(step, scene.big - row0)) for row0 in range(0, scene.big, step)]
    prem, al, cov = (np.concatenate([part[k] for part in parts]) for k in range(3))
    rgb = np.where(al[..., None] > 1e-6, prem / np.maximum(al, 1e-6)[..., None], 0.0)
    if size <= 32:
        # the pair: firm the object's coverage so its edge is crisp at 1x; the shadow keeps its soft alpha
        hard = np.clip((cov - 0.5) * 1.4 + 0.5, 0.0, 1.0)
        shadow_part = np.clip(al - cov, 0.0, 1.0) / np.maximum(1 - cov, 1e-6)
        object_rgb = np.where(cov[..., None] > 1e-6, prem / np.maximum(cov, 1e-6)[..., None], 0.0)
        al = hard + (1 - hard) * shadow_part
        rgb = np.where(al[..., None] > 1e-6, object_rgb * (hard / np.maximum(al, 1e-6))[..., None], 0.0)
    out = np.dstack([np.clip(rgb, 0, 1) * 255.0, np.clip(al, 0, 1) * 255.0])
    out = np.round(out).astype(np.uint8)
    out[out[..., 3] == 0] = 0
    return out


# ---------------------------------------------------------------- the files
def committed_files():
    """{size: path relative to the repository} of every committed file: the Composer pair, then the Navigator set."""
    return {**make_icons.COMPOSER, **make_icons.NAVIGATOR}


def png_rows(img):
    return [img[y].tobytes() for y in range(img.shape[0])]


def same_pixels(path, rows):
    """True if PATH holds a file make_icons.py accepts with exactly the pixels ROWS (its bytes may differ)."""
    data = make_icons.read_file(path)
    if data is None:
        return False
    try:
        png = make_icons.decode_png(data)
    except make_icons.IconError:
        return False
    return png.chunks == make_icons.CHUNKS and png.phys == make_icons.PHYS and png.rows == rows


def jobs_from_environment():
    text = os.environ.get("JOBS", "")
    if not text:
        return os.cpu_count() or 1
    if not text.isdigit() or int(text) < 1:
        raise ValueError("JOBS must be a whole number of 1 or more, not %r" % text)
    return int(text)


def job(size):
    return size, render(size)


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Render the AWOL projector driver's device icon (docs/icons-design.md)."
    )
    parser.add_argument("--out", metavar="DIR", default=REPO, help="root to write under (default: the repository)")
    parser.add_argument("--check", action="store_true", help="write nothing; exit 1 if a committed file differs")
    args = parser.parse_args(argv)
    try:
        workers = jobs_from_environment()
    except ValueError as error:
        print("render_device: %s" % error, file=sys.stderr)
        return 2
    files = committed_files()
    sizes = sorted(files, reverse=True)  # the longest first
    workers = min(workers, len(sizes))
    if workers > 1:
        with ProcessPoolExecutor(max_workers=workers) as pool:
            images = dict(pool.map(job, sizes))
    else:
        images = dict(job(size) for size in sizes)
    rendered = {size: png_rows(images[size]) for size in sorted(files)}
    refused = 0
    for size, rows in rendered.items():
        for problem in make_icons.problems(make_icons.encode_png(rows), size):
            print("render_device: the %d px render breaks a rule: %s" % (size, problem), file=sys.stderr)
            refused += 1
    if refused:
        return 1
    differing = 0
    for size, rows in rendered.items():
        relative = files[size]
        path = os.path.join(args.out, relative)
        current = same_pixels(path, rows)
        if args.check:
            print(("ok       " if current else "differs  ") + relative)
            differing += not current
        elif current:
            print("unchanged " + relative)
        else:
            make_icons.write_file(path, make_icons.encode_png(rows))
            print("wrote     " + relative)
    if args.check:
        print("%d of %d icon files differ from the render" % (differing, len(rendered)))
    return 1 if differing else 0


if __name__ == "__main__":
    sys.exit(main())
