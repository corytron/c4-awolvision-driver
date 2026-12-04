#!/usr/bin/env python3
"""Render the AWOL projector driver's device icon: the LTV-3500 Pro as a faceted low-poly figurine.

The contracts are docs/icons-design.md (sections 5 to 8) and docs/projector-driver-design.md section 4 (N1 to N3).
The owner chose this look on 2026-12-03 ("go with round 2 icons"): the second round of renders, variant A,
"faceted, real grey", the one its sheet recommended. This tool renders the 16 and 32 px Composer pair and the five
Navigator sizes, 70, 90, 300, 512 and 1024 px, each natively at its own size (nothing is ever scaled up). It is run
by hand, only when the art changes. It needs numpy (nothing else outside the standard library), which CI does not
install, so nothing CI runs imports it: the seven PNGs it writes are committed and are the source of truth, and
tools/make_icons.py (standard library only) checks their properties in CI. It writes through make_icons.py's PNG
writer, takes its paths from make_icons.py, and refuses to write a file that make_icons.py's check would refuse.

    python3 tools/icons/render_device.py                  render the seven icons into the repository
    python3 tools/icons/render_device.py --out DIR        the same files under DIR (DIR replaces the repository
                                                          root: DIR/src/awol_ltv3500/www/images/... and icons/...)
    python3 tools/icons/render_device.py --check          write nothing; exit 1 and name each committed file
                                                          whose pixels differ from the render (under --out DIR
                                                          if given)
    python3 tools/icons/render_device.py --masters DIR    also the 512 px master and its 128 and 64 px area
                                                          averages, for review only (never committed)
    python3 tools/icons/render_device.py --variant NAME   another candidate of the owner's round: facet_real (the
                                                          default, the chosen one), chunky_warm, facet_low

Exit status: 0 done (or every file up to date with --check); 1 a committed file differs (--check), or a render
breaks a rule of make_icons.py and nothing is written; 2 a usage error.

The model. The projector's shape is built from its published size, 599 x 353 x 145 mm (width, depth, height), and
the reviews' descriptions: a low, wide box whose grey lid curves over the front as a bullnose, a near-square rear,
a dark band under the lid with a thin champagne trim line, and the lens well, an inverted pyramid in the top with
the lens window at its bottom. It is held as an implicit surface (a side profile, a rounded plan and a rounded
front view, joined by smooth maxima). Points are scattered on the faces of its bounding box, triangulated (an own
Bowyer-Watson Delaunay) and pulled onto the surface, so the whole form is broken into irregular triangles; curved
parts become chunky faceted bevels, and every vertex gets a small relief offset along its normal so that
neighbouring triangles on a flat area catch the light differently. The lid line, the lip and the trim are rows of
points no relief moves, so they stay clean lines, and materials follow the undisplaced rows. The well is a
faceted pyramid.

Stylizations, each small against the real proportions: the lid has a pillow crown of up to 10 mm, the front and
sides bulge up to 7 and 5 mm, the well is 68 mm deep (the reference notes estimated 55) so its four planes read,
and each facet's shading normal is tilted by a coordinate hash (up to 13 degrees at the master and the Navigator
sizes from 300 px, 15 at 70 and 90 px, 18 at 32 px and 20 at 16 px) so that every facet has its own tone without
making the silhouette lumpy. The AWOL mark and the
lettering on the real lid are left out: the icon carries no logo, wordmark or text.

The look. Each triangle is flat-shaded: matte Lambert with a soft wrap, a warm key light from the upper left with a
soft shadow map (self-shadows and the ground shadow), a cool fill, sky and ground bounce; at the master and the
Navigator sizes from 300 px a faint world-space grain. No gloss, no reflections: the owner turned the glossy round
down (icons-design 7.1). The ground is not drawn: its shadow is black with partial alpha, the
icon's only soft area besides its anti-aliased edge.

The sizes. No icon is a reduction of another or of a master: each is the same shape re-tessellated for its size
(R1). The 16 and 32 px icons have fewer, bigger facets (190 mm at 16 px, without the trim and the lip; 130 mm at
32 px), are rendered 8 times supersampled and averaged, then sharpened a little and given a firmer alpha (the
coverage is hardened; the shadow keeps its soft alpha); they fill their canvas, which crops the key light's cast
shadow. The Navigator set has the master's 72 mm facets and faint grain from 300 px up and 100 mm facets at 70 and
90 px, is rendered 8 times supersampled in each direction (6 times at 1024 px) and box-averaged with no sharpening,
and sits in Snap One's template box (TEMPLATE: the silhouette spans 888/1024 of the width, centred, in the middle
of the box, the bottom left for the shadow) with a soft contact shadow (CONTACT: the ground's ambient occlusion
around the footprint and the key light's shadow near the base, faded out well inside the canvas). Each
supersampled image is shaded a band of rows at a time (BAND_SAMPLES), so the 1024 px render needs about 300 MB.
The 512 px master (72 mm facets, 4 times supersampled, framed to fill) and its 128 and 64 px area averages are for
review only, never committed.

Provenance (icons-design 7.3). No photograph or other image is traced, sampled, imported or used as an underlay:
the model is numbers in this file. The size is the published specification; a few proportions (the bullnose, the
well's opening, the corner radii) and colours were read off public review photographs and the maker's product
renders by eye, the way one reads a ruler held against a picture, and the pictures were never in the repository.

Determinism: fixed seeds and a coordinate hash, no clock. The same numpy and zlib give the same bytes (the
committed files were rendered on the project VM with Python 3.14.4, numpy 2.3.5 and zlib 1.3.1, and --check
reproduces them there); another numpy may move a pixel by a level, and a re-render is then an art change,
reviewed as one. Parallelism: the renders run in a process pool, at most JOBS at once (default: nproc), the
longest first; JOBS=1 renders one after the other. A run takes about 30 s on the project VM, bounded by the 1024 px
render, and no render needs much more than 300 MB.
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

# ---------------------------------------------------------------- dimensions (mm)
W, D, H = 599.0, 353.0, 145.0
HW, ZF, ZR = W / 2, D / 2, -D / 2
R_FRONT, R_REAR = 55.0, 41.0
OPEN = dict(x=256.0, zf=ZF - 72.0, zr=ZF - 214.0)  # the lens well's opening in the top
LENS = dict(x=52.0, zf=ZF - 91.0, zr=ZF - 116.0)  # the lens window at the bottom of the well
WELL_DEPTH = 68.0  # the reference notes estimated 55; the figurine deepens it so the funnel's planes read
LID_Y = 87.0  # the lower edge of the lid (the bullnose's lip)
LIP_Y = 84.0  # under the lip the waist steps back
INSET = 4.0
TRIM_LO, TRIM_HI = 67.8, 71.2


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def lin(h):
    c = np.array([int(h[i : i + 2], 16) for i in (1, 3, 5)], float) / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def to_srgb(c):
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1 / 2.4) - 0.055)


def nrm(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


# ---------------------------------------------------------------- the implicit shape
def profile_loop():
    """The side profile in (z, y), counter-clockwise: base, front (base curve, set-back waist, lid lip, bullnose),
    top, rear (small rounded top edge, flat face, small bottom radius)."""
    pts = [(ZR + 13.0, 0.0)]
    for a in np.radians(np.linspace(-90, 0, 9)):
        pts.append((ZF - INSET - 64 + 64 * math.cos(a), 50 + 50 * math.sin(a)))
    pts.append((ZF - INSET, LIP_Y))
    for a in np.radians(np.linspace(0, 90, 11)):
        pts.append((ZF - 64 + 64 * math.cos(a), LID_Y + (H - LID_Y) * math.sin(a)))
    pts.append((ZR + 29, H))
    for a in np.radians(np.linspace(90, 180, 6)[1:]):
        pts.append((ZR + 29 + 29 * math.cos(a), H - 15 + 15 * math.sin(a)))
    pts.append((ZR, 9.0))
    for a in np.radians(np.linspace(180, 270, 5)[1:-1]):
        pts.append((ZR + 13 + 13 * math.cos(a), 9 + 9 * math.sin(a)))
    return np.array(pts)


PROFILE = profile_loop()


def sd_poly(q, poly):
    a, b = poly, np.roll(poly, -1, axis=0)
    e = b - a
    w = q[:, None, :] - a[None]
    t = np.clip((w * e[None]).sum(-1) / (e * e).sum(-1)[None], 0, 1)
    d2 = ((w - t[..., None] * e[None]) ** 2).sum(-1).min(1)
    qy = q[:, 1:2]
    cond = (a[None, :, 1] > qy) != (b[None, :, 1] > qy)
    with np.errstate(divide="ignore", invalid="ignore"):
        xint = a[None, :, 0] + (qy - a[None, :, 1]) * (b[None, :, 0] - a[None, :, 0]) / (b[None, :, 1] - a[None, :, 1])
    inside = ((cond & (q[:, 0:1] < xint)).sum(1) % 2) == 1
    return np.sqrt(d2) * np.where(inside, -1.0, 1.0)


def sd_rrect(px, pz, hx, hz, r):
    qx = np.abs(px) - (hx - r)
    qz = np.abs(pz) - (hz - r)
    return np.hypot(np.maximum(qx, 0), np.maximum(qz, 0)) + np.minimum(np.maximum(qx, qz), 0) - r


def smax(a, b, k):
    h = np.clip(0.5 - 0.5 * (b - a) / k, 0, 1)
    return a * h + b * (1 - h) + k * h * (1 - h)


def body_sdf(p):
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    d1 = sd_poly(np.stack([z, y], 1), PROFILE)
    d2 = np.where(z > 0, sd_rrect(x, z, HW, D / 2, R_FRONT), sd_rrect(x, z, HW, D / 2, R_REAR))
    d3 = np.where(y > H / 2, sd_rrect(x, y - H / 2, HW, H / 2, 26.0), sd_rrect(x, y - H / 2, HW, H / 2, 10.0))
    return smax(smax(d1, d2, 3.0), d3, 3.0)


def sdf_grad(p, eps=0.25):
    g = np.zeros_like(p)
    for k in range(3):
        dp = np.zeros(3)
        dp[k] = eps
        g[:, k] = (body_sdf(p + dp) - body_sdf(p - dp)) / (2 * eps)
    return g


def project(p, iters=16):
    p = p.copy()
    for _ in range(iters):
        d = body_sdf(p)
        g = sdf_grad(p)
        p -= (d / np.maximum((g * g).sum(1), 1e-9))[:, None] * g
    return p


def funnel_t(x, z):
    """0 on the opening's rim, 1 on the lens window: the inverted pyramid frustum is a height field."""
    o, ln = OPEN, LENS
    t = np.minimum.reduce(
        [
            (o["x"] - x) / (o["x"] - ln["x"]),
            (o["x"] + x) / (o["x"] - ln["x"]),
            (z - o["zr"]) / (ln["zr"] - o["zr"]),
            (o["zf"] - z) / (o["zf"] - ln["zf"]),
        ]
    )
    return np.clip(t, 0.0, 1.0)


def in_opening(x, z, tol=1e-6):
    return (np.abs(x) <= OPEN["x"] + tol) & (z >= OPEN["zr"] - tol) & (z <= OPEN["zf"] + tol)


# ---------------------------------------------------------------- Delaunay (Bowyer-Watson)
def delaunay(pts):
    pts = np.asarray(pts, float)
    n = len(pts)
    lo, hi = pts.min(0), pts.max(0)
    c = (lo + hi) / 2
    d = max(hi - lo) * 20 + 1
    every = np.vstack([pts, [c + [-2 * d, -d], c + [2 * d, -d], c + [0, 2 * d]]])

    def circ(t):
        (ax, ay), (bx, by), (cx, cy) = every[t[0]], every[t[1]], every[t[2]]
        dd = 2 * (ax * (by - cy) + bx * (cy - ay) + cx * (ay - by))
        if abs(dd) < 1e-12:
            return (0.0, 0.0, -1.0)
        ux = ((ax * ax + ay * ay) * (by - cy) + (bx * bx + by * by) * (cy - ay) + (cx * cx + cy * cy) * (ay - by)) / dd
        uy = ((ax * ax + ay * ay) * (cx - bx) + (bx * bx + by * by) * (ax - cx) + (cx * cx + cy * cy) * (bx - ax)) / dd
        return (ux, uy, (ax - ux) ** 2 + (ay - uy) ** 2)

    tris = {(n, n + 1, n + 2): circ((n, n + 1, n + 2))}
    for i in range(n):
        px, py = every[i]
        bad = [t for t, (ux, uy, r2) in tris.items() if (px - ux) ** 2 + (py - uy) ** 2 < r2 * (1 - 1e-12)]
        edges = {}
        for t in bad:
            for e in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])):
                k = (min(e), max(e))
                edges[k] = edges.get(k, 0) + 1
            del tris[t]
        for (a, b), cnt in edges.items():
            if cnt == 1:
                t = (a, b, i)
                tris[t] = circ(t)
    out = []
    for t in tris:
        if max(t) >= n:
            continue
        a, b, c2 = every[t[0]], every[t[1]], every[t[2]]
        if abs((b[0] - a[0]) * (c2[1] - a[1]) - (c2[0] - a[0]) * (b[1] - a[1])) < 1e-6:
            continue
        out.append(t)
    return out


# ---------------------------------------------------------------- tessellation
def hash01(a, seed):
    """Deterministic pseudo-random values in [0, 1) from coordinates (rounded to 1e-3 mm)."""
    q = np.round(np.asarray(a, float) * 1000).astype(np.int64)
    h = np.full(q.shape[0], seed * 0x9E3779B1 + 0x85EBCA6B, dtype=np.uint64)
    for k in range(q.shape[1]):
        h ^= (q[:, k].astype(np.uint64) + np.uint64(0x7F4A7C15)) * np.uint64(0xBF58476D1CE4E5B9)
        h = (h ^ (h >> np.uint64(31))) * np.uint64(0x94D049BB133111EB)
        h ^= h >> np.uint64(29)
    return (h >> np.uint64(11)).astype(np.float64) / float(1 << 53)


def axis_samples(lo, hi, s, rng, fixed=()):
    n = max(1, int(round((hi - lo) / s)))
    step = (hi - lo) / n
    pos = lo + np.arange(1, n) * step + rng.uniform(-0.22, 0.22, max(n - 1, 0)) * step
    pos = [p for p in pos if all(abs(p - f) > 0.42 * s for f in fixed)]
    pos += [f for f in fixed if lo < f < hi]
    return [lo] + sorted(pos) + [hi]


def seg_points(a, b, s, ends=True):
    a, b = np.asarray(a, float), np.asarray(b, float)
    n = max(1, int(math.ceil(np.linalg.norm(b - a) / s)))
    ts = np.linspace(0, 1, n + 1)
    if not ends:
        ts = ts[1:-1]
    return [tuple(a + t * (b - a)) for t in ts]


def dist_to_segs(p, segs):
    p = np.asarray(p, float)
    best = np.full(len(p), np.inf)
    for a, b in segs:
        a, b = np.asarray(a, float), np.asarray(b, float)
        e = b - a
        t = np.clip(((p - a) @ e) / (e @ e), 0, 1)
        best = np.minimum(best, np.linalg.norm(p - (a + t[:, None] * e), axis=1))
    return best


def interior_points(u0, u1, v0, v1, s, rng, avoid_segs=(), avoid_rows=(), jit=0.12, dv_mul=0.87, row_gap=0.42):
    pts = []
    dv = s * dv_mul
    nv = max(1, int(round((v1 - v0) / dv)))
    dv = (v1 - v0) / nv
    for j in range(1, nv):
        v = v0 + j * dv
        off = (j % 2) * 0.5 * s
        for u in np.arange(u0 + off + 0.5 * s, u1 - 0.35 * s, s):
            pts.append((u, v))
    if not pts:
        return []
    pts = np.array(pts) + rng.uniform(-jit, jit, (len(pts), 2)) * [s, dv]
    ok = (
        (pts[:, 0] > u0 + 0.4 * s)
        & (pts[:, 0] < u1 - 0.4 * s)
        & (pts[:, 1] > v0 + 0.4 * dv)
        & (pts[:, 1] < v1 - 0.4 * dv)
    )
    if avoid_segs:
        ok &= dist_to_segs(pts, avoid_segs) > 0.42 * s
    for r in avoid_rows:
        ok &= np.abs(pts[:, 1] - r) > row_gap * s
    return [tuple(p) for p in pts[ok]]


def edge_sides(poly, pp):
    """The cross product of each edge of the quadrilateral POLY with the point PP[0], edge by edge."""
    return [
        (poly[(k + 1) % 4] - poly[k])[0] * (pp[0, 1] - poly[k][1])
        - (poly[(k + 1) % 4] - poly[k])[1] * (pp[0, 0] - poly[k][0])
        for k in range(4)
    ]


class Tess:
    """The figurine's mesh at one facet size s (mm)."""

    def __init__(self, s, relief, seed=7, trim=True, lip=True, crown=10.0, bulge=(7.0, 5.0)):
        rng = np.random.default_rng(seed)
        self.s = s
        rows = [LID_Y] + ([LIP_Y] if lip else []) + ([TRIM_LO, TRIM_HI] if trim else [])
        sy = s * 0.8
        xs = axis_samples(-HW, HW, s, rng)
        ys = axis_samples(0.0, H, sy, rng, fixed=rows)
        zs = axis_samples(ZR, ZF, s, rng)
        self.keys = {}
        self.box = []  # the points on the bounding box's faces
        self.crisp = []
        self.faces = []  # (i, j, k, tag)

        def vid(p, crisp=False):
            k = tuple(np.round(p, 4))
            if k not in self.keys:
                self.keys[k] = len(self.box)
                self.box.append(np.array(p, float))
                self.crisp.append(crisp)
            elif crisp:
                self.crisp[self.keys[k]] = True
            return self.keys[k]

        def face(us, vs, to3d, extra=(), avoid_segs=(), avoid_rows=(), tag="body", s_face=None, strips=(), dv_mul=0.87):
            sf = s_face or s
            pts = []
            flags = []
            for u in us:
                for v in (vs[0], vs[-1]):
                    pts.append((u, v))
                    flags.append(False)
            for v in vs[1:-1]:
                for u in (us[0], us[-1]):
                    pts.append((u, v))
                    flags.append(v in rows)
            for p, cr in extra:
                pts.append(p)
                flags.append(cr)
            gap = 0.25 if strips else 0.42
            for p in interior_points(
                us[0], us[-1], vs[0], vs[-1], sf, rng, avoid_segs, avoid_rows, dv_mul=dv_mul, row_gap=gap
            ):
                pts.append(p)
                flags.append(False)
            # de-duplicate the 2D points
            uniq = {}
            p2, f2 = [], []
            for p, f in zip(pts, flags, strict=True):
                k = (round(p[0], 4), round(p[1], 4))
                if k in uniq:
                    f2[uniq[k]] = f2[uniq[k]] or f
                    continue
                uniq[k] = len(p2)
                p2.append(p)
                f2.append(f)
            ids = [vid(to3d(*p), f) for p, f in zip(p2, f2, strict=True)]
            if not strips:
                for a, b, c in delaunay(p2):
                    self.faces.append((ids[a], ids[b], ids[c], tag))
                return
            # each strip between the fixed rows is triangulated on its own, so a thin band (the trim, the lip) is
            # a clean zigzag of triangles between its two rows; the rows are shared, so the mesh stays closed
            p2a = np.array(p2)
            cuts = [vs[0]] + sorted(strips) + [vs[-1]]
            for lo, hi in zip(cuts[:-1], cuts[1:], strict=True):
                sel = np.nonzero((p2a[:, 1] >= lo - 1e-6) & (p2a[:, 1] <= hi + 1e-6))[0]
                for a, b, c in delaunay(p2a[sel]):
                    self.faces.append((ids[sel[a]], ids[sel[b]], ids[sel[c]], tag))

        def row_extra(us):
            # the thin bands (trim, lip) get dense points so they follow the rounded corners instead of cutting
            # flat chords across them; the lid line a little denser than the facets
            ex = []
            for r_i, r in enumerate(rows):
                step = 0.5 * s if r == LID_Y else min(0.3 * s, 24.0)
                off = (r_i % 2) * 0.5 * step
                for u in np.arange(us[0] + 0.5 * step + off, us[-1] - 0.3 * step, step):
                    ex.append(((u, r), True))
            return ex

        # the vertical faces: front, rear (u = x), right, left (u = z); v = y
        face(xs, ys, lambda u, v: (u, v, ZF), row_extra(xs), avoid_rows=rows, strips=rows, dv_mul=0.42)
        face(xs, ys, lambda u, v: (u, v, ZR), row_extra(xs), avoid_rows=rows, strips=rows, dv_mul=0.42)
        face(zs, ys, lambda u, v: (HW, v, u), row_extra(zs), avoid_rows=rows, strips=rows, dv_mul=0.42)
        face(zs, ys, lambda u, v: (-HW, v, u), row_extra(zs), avoid_rows=rows, strips=rows, dv_mul=0.42)
        # the bottom
        face(xs, zs, lambda u, v: (u, 0.0, v))
        # the top, triangulated in regions that share their boundary points so that every crease is a real edge:
        # the lid outside the opening, the four walls of the funnel (rim side, two valley lines, lens side), the lens
        o, ln = OPEN, LENS
        rim = [(o["x"], o["zf"]), (o["x"], o["zr"]), (-o["x"], o["zr"]), (-o["x"], o["zf"])]
        lens = [(ln["x"], ln["zf"]), (ln["x"], ln["zr"]), (-ln["x"], ln["zr"]), (-ln["x"], ln["zf"])]

        def top3d(u, v):
            return (u, H, v)

        rim_side = [seg_points(rim[i], rim[(i + 1) % 4], 0.8 * s) for i in range(4)]
        lens_side = [seg_points(lens[i], lens[(i + 1) % 4], 0.8 * s) for i in range(4)]
        valley = [seg_points(rim[i], lens[i], 0.8 * s) for i in range(4)]

        def region(points, flags, drop=None):
            uniq, p2, f2 = {}, [], []
            for p, f in zip(points, flags, strict=True):
                k = (round(p[0], 4), round(p[1], 4))
                if k in uniq:
                    f2[uniq[k]] = f2[uniq[k]] or f
                    continue
                uniq[k] = len(p2)
                p2.append(p)
                f2.append(f)
            ids = [vid(top3d(*p), f) for p, f in zip(p2, f2, strict=True)]
            p2a = np.array(p2)
            for a, b, c in delaunay(p2):
                cx, cz = (p2a[a] + p2a[b] + p2a[c]) / 3
                if drop is not None and drop(cx, cz):
                    continue
                self.faces.append((ids[a], ids[b], ids[c], "body"))

        # the lid around the opening
        pts, fl = [], []
        for u in xs:
            for v in (zs[0], zs[-1]):
                pts.append((u, v))
                fl.append(False)
        for v in zs[1:-1]:
            for u in (xs[0], xs[-1]):
                pts.append((u, v))
                fl.append(False)
        for side in rim_side:
            pts += side
            fl += [True] * len(side)
        for p in interior_points(xs[0], xs[-1], zs[0], zs[-1], s, rng):
            if in_opening(np.array([p[0]]), np.array([p[1]]), 0.42 * s)[0]:
                continue
            pts.append(p)
            fl.append(False)
        region(pts, fl, drop=lambda cx, cz: bool(in_opening(np.array([cx]), np.array([cz]), -1e-6)[0]))
        # the four walls
        for i in range(4):
            j = (i + 1) % 4
            poly = np.array([rim[i], rim[j], lens[j], lens[i]])
            pts = rim_side[i] + lens_side[i] + valley[i] + valley[j]
            fl = [True] * len(pts)
            lo, hi = poly.min(0), poly.max(0)
            for p in interior_points(lo[0], hi[0], lo[1], hi[1], 0.9 * s, rng):
                pp = np.array([p])
                sides = edge_sides(poly, pp)
                inside = all(side < 0 for side in sides) or all(side > 0 for side in sides)
                if inside and dist_to_segs(pp, [(poly[k], poly[(k + 1) % 4]) for k in range(4)])[0] > 0.38 * s:
                    pts.append(p)
                    fl.append(False)
            region(pts, fl)
        # the lens window
        pts = sum(lens_side, [])
        region(pts, [True] * len(pts))

        box = np.array(self.box)
        self.crisp = np.array(self.crisp)
        x, y, z = box[:, 0], box[:, 1], box[:, 2]
        fun = (np.abs(y - H) < 1e-6) & in_opening(x, z)
        verts = box.copy()
        verts[fun, 1] = H - WELL_DEPTH * funnel_t(x[fun], z[fun])
        rest = ~fun
        verts[rest] = project(box[rest])
        normals = np.zeros_like(verts)
        normals[rest] = nrm(sdf_grad(verts[rest]))
        normals[fun] = [0.0, 1.0, 0.0]
        # relief: each vertex moves along its normal by up to +-relief (a coordinate hash, so it is stable)
        rel = (hash01(box, seed) * 2 - 1) * relief
        rel[self.crisp] = 0.0
        # calmer near the lid line and the base, so that the lid edge and the footprint stay clean lines
        calm = (~fun) & (
            ((verts[:, 1] > LID_Y - 1) & (verts[:, 1] < H - 12) & (normals[:, 2] > 0.3)) | (verts[:, 1] < 16)
        )
        rel[calm] *= 0.35
        rel[fun] *= 0.3  # the funnel keeps its four planes and valley lines
        on_rim = fun & (funnel_t(x, z) <= 1e-9)
        rel[on_rim] = 0.0
        verts += normals * rel[:, None]
        # a slight pillow bulge of the front and the sides (a stylization of a few mm), so their facets turn too
        yb = np.clip(1 - ((verts[:, 1] - 72.0) / 78.0) ** 2, 0, 1)
        fz = np.clip(normals[:, 2], 0, 1) ** 2 * np.clip(1 - (verts[:, 0] / HW) ** 2, 0, 1) * yb * bulge[0]
        fx = np.abs(normals[:, 0]) ** 2 * np.clip(1 - (verts[:, 2] / (D / 2)) ** 2, 0, 1) * yb * bulge[1]
        verts[:, [0, 2]] += normals[:, [0, 2]] * ((fz + fx) * (~fun))[:, None]  # horizontal only: rows stay level
        # a gentle pillow crown on the lid (a stylization: at most `crown` mm, at the centre of the top), so that the
        # top's facets fan through different tones like a carved figure's; the funnel rides on it
        bump = np.clip(1 - (verts[:, 0] / HW) ** 2, 0, 1) * np.clip(1 - (verts[:, 2] / (D / 2)) ** 2, 0, 1)
        verts[:, 1] += crown * bump * smoothstep(LID_Y, H, np.minimum(verts[:, 1] + WELL_DEPTH * fun, H))
        self.V = verts
        self.fun = fun
        tris = np.array([f[:3] for f in self.faces])
        # orientation: outward for the body, up (out of the solid, into the hole) for the funnel
        va, vb, vc = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
        fn = np.cross(vb - va, vc - va)
        cen = (va + vb + vc) / 3
        ref = np.zeros_like(cen)
        tf = fun[tris].all(1)
        ref[~tf] = sdf_grad(cen[~tf])
        ref[tf] = [0, 1, 0]
        flip = (fn * ref).sum(1) < 0
        tris[flip] = tris[flip][:, [0, 2, 1]]
        self.tris = tris
        va, vb, vc = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
        self.fn = nrm(np.cross(vb - va, vc - va))
        self.cen = (va + vb + vc) / 3
        # the materials
        tag = np.array(["body"] * len(tris), dtype=object)
        tag[tf] = "well"
        bx, bz = box[:, 0], box[:, 2]
        lens_v = fun & (np.abs(bx) <= ln["x"] + 1e-6) & (bz <= ln["zf"] + 1e-6) & (bz >= ln["zr"] - 1e-6)
        lens_t = tf & lens_v[tris].all(1)
        tag[lens_t] = "lens"
        tri_ys = box[tris][:, :, 1]  # materials follow the undisplaced rows, so the lid line and the trim stay clean
        body = tag == "body"
        tag[body & (tri_ys.min(1) >= LID_Y - 1e-6)] = "lid"
        upright = np.abs(self.fn[:, 1]) < 0.45  # a sliver lying flat across a rounded corner is not the line
        tag[body & (tri_ys.min(1) >= TRIM_LO - 1e-6) & (tri_ys.max(1) <= TRIM_HI + 1e-6) & upright & trim] = "trim"
        tag[tag == "body"] = "band"
        self.tag = tag


# ---------------------------------------------------------------- camera, raster, shadow map
class Camera:
    def __init__(self, yaw, elev, dist, target):
        self.target = np.array(target, float)
        y, e = math.radians(yaw), math.radians(elev)
        self.eye = self.target + dist * np.array([math.sin(y) * math.cos(e), math.sin(e), math.cos(y) * math.cos(e)])
        self.f = nrm(self.target - self.eye)
        self.r = nrm(np.cross(self.f, [0.0, 1.0, 0.0]))
        self.u = np.cross(self.r, self.f)

    def plane(self, points):
        d = points - self.eye
        zc = d @ self.f
        return (d @ self.r) / zc, (d @ self.u) / zc, zc


def raster(px, py, dep, tris, nw, nh, persp, idx=None, row0=0):
    """A z-buffer and the triangle id per sample of the NH rows from ROW0 (a band of the image; the sample
    positions stay those of the whole image, so a band holds exactly what the whole image holds there)."""
    zbuf = np.full((nh, nw), np.inf, np.float64)
    tid = np.full((nh, nw), -1, np.int32)
    ids = range(len(tris)) if idx is None else idx
    for t in ids:
        i0, i1, i2 = tris[t]
        x0, y0, x1, y1, x2, y2 = px[i0], py[i0], px[i1], py[i1], px[i2], py[i2]
        area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        if abs(area) < 1e-12:
            continue
        xa, xb = max(int(math.floor(min(x0, x1, x2))), 0), min(int(math.ceil(max(x0, x1, x2))), nw - 1)
        ya, yb = max(int(math.floor(min(y0, y1, y2))), row0), min(int(math.ceil(max(y0, y1, y2))), row0 + nh - 1)
        if xa > xb or ya > yb:
            continue
        gx, gy = np.meshgrid(np.arange(xa, xb + 1) + 0.5, np.arange(ya, yb + 1) + 0.5)
        w0 = ((x1 - gx) * (y2 - gy) - (x2 - gx) * (y1 - gy)) / area
        w1 = ((x2 - gx) * (y0 - gy) - (x0 - gx) * (y2 - gy)) / area
        w2 = 1 - w0 - w1
        ins = (w0 >= -1e-9) & (w1 >= -1e-9) & (w2 >= -1e-9)
        if not ins.any():
            continue
        if persp:
            z = 1.0 / (w0 / dep[i0] + w1 / dep[i1] + w2 / dep[i2])
        else:
            z = w0 * dep[i0] + w1 * dep[i1] + w2 * dep[i2]
        sub = zbuf[ya - row0 : yb - row0 + 1, xa : xb + 1]
        upd = ins & (z < sub)
        sub[upd] = z[upd]
        tid[ya - row0 : yb - row0 + 1, xa : xb + 1][upd] = t
    return zbuf, tid


class ShadowMap:
    def __init__(self, verts, tris, light, res=1600):
        self.L = nrm(light)
        up = np.array([0.0, 1.0, 0.0]) if abs(self.L[1]) < 0.95 else np.array([1.0, 0.0, 0.0])
        self.u = nrm(np.cross(up, self.L))
        self.v = np.cross(self.L, self.u)
        su, sv, sd = verts @ self.u, verts @ self.v, verts @ self.L
        m = 60.0
        self.u0, self.v0 = su.min() - m, sv.min() - m
        span = max(su.max() + m - self.u0, sv.max() + m - self.v0)
        self.scale = res / span
        self.res = res
        zb, _ = raster((su - self.u0) * self.scale, (sv - self.v0) * self.scale, -sd, tris, res, res, False)
        self.top = np.where(np.isfinite(zb), -zb, -np.inf)  # the largest distance toward the light per texel

    def lit(self, points, n, radius, taps=28, bias=1.2):
        out = np.empty(len(points))
        gold = math.pi * (3 - math.sqrt(5))
        k = np.arange(taps)
        r = np.sqrt((k + 0.5) / taps) * radius
        offs = np.stack([r * np.cos(k * gold), r * np.sin(k * gold)], 1)
        for a in range(0, len(points), 400000):
            q = points[a : a + 400000] + n[a : a + 400000] * 0.8
            nl = np.clip(n[a : a + 400000] @ self.L, 0.05, 1.0)
            b = bias + np.minimum(radius * np.sqrt(1 - nl * nl) / nl, 40.0) * 0.6
            su, sv, sd = q @ self.u, q @ self.v, q @ self.L
            acc = np.zeros(len(q))
            for du, dv in offs:
                iu = np.clip(((su + du - self.u0) * self.scale).astype(np.int64), 0, self.res - 1)
                iv = np.clip(((sv + dv - self.v0) * self.scale).astype(np.int64), 0, self.res - 1)
                acc += self.top[iv, iu] <= sd + b
            out[a : a + 400000] = acc / taps
        return out


# ---------------------------------------------------------------- grain
def value_noise(points, scale, seed):
    q = points / scale
    i = np.floor(q)
    f = q - i
    f = f * f * (3 - 2 * f)
    out = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                c = i + [dx, dy, dz]
                w = (
                    (f[:, 0] if dx else 1 - f[:, 0])
                    * (f[:, 1] if dy else 1 - f[:, 1])
                    * (f[:, 2] if dz else 1 - f[:, 2])
                )
                out = out + w * hash01(c / 1000.0, seed)
    return out


# ---------------------------------------------------------------- the look
PALETTES = {
    "real": dict(lid="#666c73", band="#3e4145", trim="#cdbda7", well="#4a5056", lens="#1d2126"),
    "warm": dict(lid="#827b72", band="#4a4643", trim="#d6c3a8", well="#655f58", lens="#2a2724"),
}
L_KEY = nrm([-0.55, 0.74, 0.38])
L_FILL = nrm([0.75, 0.30, 0.60])

# The owner's round of candidates; he chose facet_real (icons-design 7.1).
VARIANTS = {
    "facet_real": dict(label="A  faceted, real grey", s=72.0, relief=4.5, palette="real", yaw=34.0, elev=36.0),
    "chunky_warm": dict(label="B  chunky, warm grey", s=100.0, relief=6.0, palette="warm", yaw=34.0, elev=36.0),
    "facet_low": dict(label="C  faceted, lower view", s=72.0, relief=4.5, palette="real", yaw=26.0, elev=20.0),
}
CHOSEN = "facet_real"
# The facets and the look per output (128 and 64 come from the master). The 16 and 32 px pair and the master are
# the owner's round 2 as committed; the five Navigator sizes (docs/projector-driver-design.md section 4, N1 to N3)
# are the same model in the same materials and light, each re-tessellated for its size (R1): the master's facets
# from 300 px up, a little coarser at 70 and 90 px so that a facet stays several pixels wide. They are framed in
# Snap One's template box ("template", TEMPLATE below) instead of filling the canvas, and their ground shadow is a
# soft contact shadow ("contact") that ends inside the canvas, where the pair's is the key light's cast shadow,
# cropped by its tight frame ("cast"). ss is the supersampling in each direction.
_NAV = dict(relief=None, grain=1.0, trim=True, lip=True, amb=0.5, frame="template", shadow="contact")
SIZES = {
    "master": dict(s_mul=1.0, relief=None, grain=1.0, trim=True, lip=True, amb=0.5, tone=0.06, tilt=13.0),
    32: dict(s_fixed=130.0, relief=5.0, grain=0.0, trim=True, lip=True, amb=0.5, tone=0.10, tilt=18.0),
    16: dict(s_fixed=190.0, relief=6.0, grain=0.0, trim=False, lip=False, amb=0.5, tone=0.10, tilt=20.0),
    1024: dict(_NAV, s_mul=1.0, tone=0.06, tilt=13.0, ss=6),
    512: dict(_NAV, s_mul=1.0, tone=0.06, tilt=13.0, ss=8),
    300: dict(_NAV, s_mul=1.0, tone=0.06, tilt=13.0, ss=8),
    90: dict(_NAV, s_fixed=100.0, grain=0.0, tone=0.08, tilt=15.0, ss=8),
    70: dict(_NAV, s_fixed=100.0, grain=0.0, tone=0.08, tilt=15.0, ss=8),
}
MASTER_SIZE = 512
MASTER_REDUCTIONS = (128, 64)
# Snap One's OS 3 icon template (docs/research/12-navigator-halo-icons.md section 4, read as numbers from the
# template's layer geometry): on a 1024 canvas the artwork's box is 888 by 888, 68 from each side and 32 from the
# top, which leaves the bottom for a shadow. The model's silhouette spans the box's width and is centred in it.
TEMPLATE = dict(canvas=1024.0, top=32.0, box=888.0)
# The contact shadow, in mm on the ground from the footprint's outline: a dark core and a wider soft skirt of
# ambient occlusion, the key light's cast shadow kept only near the base, all faded to nothing by FADE_MM so that
# it ends well inside the canvas on every side.
CONTACT = dict(core=0.40, core_mm=10.0, skirt=0.24, skirt_mm=26.0, cast=0.55, fade_mm=(14.0, 46.0))
BAND_SAMPLES = 600_000  # supersamples shaded at once: a band of rows, so the 1024 px render fits in little memory


def build(variant, which):
    var, sz = VARIANTS[variant], SIZES[which]
    s = sz.get("s_fixed") or var["s"] * sz["s_mul"]
    relief = sz["relief"] if sz["relief"] is not None else var["relief"]
    return Tess(s, relief, seed=7, trim=sz["trim"], lip=sz["lip"])


KEY_COL = np.array([1.0, 0.91, 0.78]) * 2.7
FILL_COL = np.array([0.82, 0.88, 1.0]) * 0.30
SKY_COL = np.array([0.88, 0.93, 1.0]) * 0.42
BOUNCE_COL = np.array([1.0, 0.94, 0.86]) * 0.16


class Scene:
    """One output's mesh, camera, frame, shadow map and per-facet shading terms; band() shades a band of rows."""

    def __init__(self, variant, which, size):
        var = VARIANTS[variant]
        self.look = look = SIZES[which]
        self.pal = {k: lin(v) for k, v in PALETTES[var["palette"]].items()}
        self.tess = tess = build(variant, which)
        verts, tris, fn = tess.V, tess.tris, tess.fn
        self.cam = cam = Camera(var["yaw"], var["elev"], 2600.0, (0.0, 40.0, 0.0))
        self.size = size
        self.ss = ss = look.get("ss") or (4 if size >= 256 else 8)
        self.big_w = self.big_h = big = size * ss
        a, b, self.zc = cam.plane(verts)
        if look.get("frame") == "template":
            # the silhouette spans the template box's width, centred across, and is centred in the box down
            box, top, canvas = TEMPLATE["box"], TEMPLATE["top"], TEMPLATE["canvas"]
            s_ = big * (box / canvas) / (a.max() - a.min())
            ox = big / 2 - s_ * (a.min() + a.max()) / 2
            oy = big * (top + box / 2) / canvas + s_ * (b.min() + b.max()) / 2
        else:
            margin = 0.04 if size >= 64 else 0.0
            gpts = np.array([[x, 0.0, z] for x in (-HW, HW) for z in (ZR, ZF)])
            _, gb, _ = cam.plane(gpts)
            bmin = min(b.min(), b.min() * 0.8 + gb.min() * 0.2)
            span = max(a.max() - a.min(), b.max() - bmin)
            s_ = big * (1 - 2 * margin) / span
            ox = big / 2 - s_ * (a.min() + a.max()) / 2
            oy = big / 2 + s_ * (bmin + b.max()) / 2
        self.s_, self.ox, self.oy = s_, ox, oy
        self.px, self.py = ox + s_ * a, oy - s_ * b
        facing = np.nonzero(np.einsum("ij,ij->i", fn, tess.cen - cam.eye) < 0)[0]
        ty = self.py[tris[facing]]
        self.facing, self.ty0, self.ty1 = facing, ty.min(1), ty.max(1)
        self.smap = ShadowMap(verts, tris, L_KEY)
        # each facet gets its own small tilt for shading (a carved figure's planes), but not the funnel or the trim
        self.normals = fn
        tilt = math.radians(look["tilt"])
        if tilt > 0:
            h1, h2 = hash01(tess.cen, 23), hash01(tess.cen, 29)
            ang, mag = h1 * 2 * math.pi, np.sqrt(h2) * tilt
            a1 = nrm(np.cross(fn, np.where(np.abs(fn[:, 1:2]) < 0.9, [[0.0, 1.0, 0.0]], [[1.0, 0.0, 0.0]])))
            a2 = np.cross(fn, a1)
            pert = nrm(fn + np.tan(mag)[:, None] * (np.cos(ang)[:, None] * a1 + np.sin(ang)[:, None] * a2))
            keep = (tess.tag == "well") | (tess.tag == "lens") | (tess.tag == "trim")
            pert[keep] = fn[keep]
            self.normals = pert
        # a faint per-facet tone variation, like a print's
        self.tone = 1 + look["tone"] * (hash01(tess.cen, 11) * 2 - 1)

    def band(self, row0, nrows):
        """(premultiplied colour, alpha, the object's coverage) of the supersampled rows ROW0 .. ROW0 + NROWS."""
        cam, tess, look, pal, smap = self.cam, self.tess, self.look, self.pal, self.smap
        big_w, s_, ox, oy = self.big_w, self.s_, self.ox, self.oy
        near = (self.ty1 >= row0 - 1) & (self.ty0 <= row0 + nrows + 1)
        zbuf, tid = raster(self.px, self.py, self.zc, tess.tris, big_w, nrows, True, self.facing[near], row0)
        cols, rows = np.meshgrid(
            np.arange(big_w, dtype=np.float32) + 0.5, np.arange(row0, row0 + nrows, dtype=np.float32) + 0.5
        )
        sa = (cols - ox) / s_
        sb = -(rows - oy) / s_
        del cols, rows
        hit = tid >= 0
        rgb = np.zeros((nrows, big_w, 3), np.float32)
        alpha = np.zeros((nrows, big_w), np.float32)

        # ---- the object
        t_ = tid[hit]
        d_ = cam.f[None, :] + sa[hit][:, None] * cam.r[None, :] + sb[hit][:, None] * cam.u[None, :]
        points = cam.eye + zbuf[hit][:, None] * d_
        del d_, zbuf
        n = self.normals[t_]
        tg = tess.tag[t_]
        alb = np.zeros((len(t_), 3))
        for name in ("lid", "band", "trim", "well", "lens"):
            m = tg == name
            alb[m] = pal[name]
        alb *= self.tone[t_][:, None]
        if look["grain"] > 0:
            g = value_noise(points, 0.7, 3) * 0.6 + value_noise(points, 2.6, 5) * 0.4
            alb *= (1 + look["grain"] * 0.16 * (g - 0.5))[:, None]
        lk = smap.lit(points, n, radius=7.0)
        ndl = n @ L_KEY
        wrap = np.clip((ndl + 0.18) / 1.18, 0, 1) * np.where(ndl > 0, lk, lk * 0.5)
        diff_f = np.clip(n @ L_FILL, 0, 1)
        sky = 0.55 + 0.45 * n[:, 1]
        bnc = 0.5 - 0.5 * n[:, 1]
        ao = np.ones(len(t_))
        in_well = (tg == "well") | (tg == "lens")
        ao[in_well] = 0.85 - 0.3 * funnel_t(points[in_well, 0], points[in_well, 2])
        low = ~in_well & (n[:, 1] < 0.4)
        ao[low] *= 0.62 + 0.38 * smoothstep(0, 55, points[low, 1])
        amb = look["amb"]
        light = (
            wrap[:, None] * KEY_COL
            + diff_f[:, None] * FILL_COL
            + amb * (sky[:, None] * SKY_COL + bnc[:, None] * BOUNCE_COL) * ao[:, None]
        )
        col = alb * light
        trim_px = tg == "trim"
        col[trim_px] = alb[trim_px] * (0.62 * KEY_COL + 0.6 * SKY_COL)  # a thin line: one even tone, no glints
        rgb[hit] = col
        alpha[hit] = 1.0
        del points, n, tg, alb, col, light

        # ---- the ground: not drawn, only its shadow, black with alpha
        dirs_y = cam.f[1] + sa * cam.r[1] + sb * cam.u[1]
        tg_ = np.where(dirs_y < -1e-6, (0.0 - cam.eye[1]) / np.where(dirs_y < -1e-6, dirs_y, -1), np.inf)
        gx = cam.eye[0] + tg_ * (cam.f[0] + sa * cam.r[0] + sb * cam.u[0])
        gz = cam.eye[2] + tg_ * (cam.f[2] + sa * cam.r[2] + sb * cam.u[2])
        gmask = ~hit & np.isfinite(tg_)
        sdg = sd_rrect(gx, gz, HW, D / 2, 48.0)
        contact_look = look.get("shadow") == "contact"
        gmask &= sdg < (CONTACT["fade_mm"][1] if contact_look else 260)
        ground = np.stack([gx[gmask], np.zeros(gmask.sum()), gz[gmask]], 1)
        up = np.tile([0.0, 1.0, 0.0], (len(ground), 1))
        glk = smap.lit(ground, up, radius=40.0, taps=48)
        dist = np.maximum(sdg[gmask], 0)
        if contact_look:
            c = CONTACT
            occlusion = c["core"] * np.exp(-dist / c["core_mm"]) + c["skirt"] * np.exp(-dist / c["skirt_mm"])
            cast = c["cast"] * (1 - glk) * np.exp(-dist / c["skirt_mm"])
            fade = 1 - smoothstep(c["fade_mm"][0], c["fade_mm"][1], dist)
            alpha[gmask] = np.clip(1 - (1 - occlusion) * (1 - cast), 0, 1) * fade
        else:
            contact = np.exp(-dist / 16.0) * 0.55 + np.exp(-dist / 70.0) * 0.25
            gao = 1 - np.clip(contact, 0, 0.8)
            g_key = L_KEY[1] * glk
            key_mean, sky_mean = KEY_COL.mean(), SKY_COL.mean()
            g_full = L_KEY[1] * key_mean + sky_mean + 0.0
            g_lit = (g_key * key_mean * 0.8 + 0.2 * L_KEY[1] * key_mean + sky_mean * gao) / g_full
            alpha[gmask] = np.clip(1 - g_lit, 0, 1) * 0.8

        expo = 0.95
        rgb = rgb * expo
        rgb = rgb * (1 + rgb / 9.0) / (1 + rgb)
        srgb = to_srgb(rgb).astype(np.float32)
        prem = srgb * alpha[..., None]
        ss, nw = self.ss, self.size
        prem = prem.reshape(nrows // ss, ss, nw, ss, 3).mean(axis=(1, 3))
        al = alpha.reshape(nrows // ss, ss, nw, ss).mean(axis=(1, 3))
        cov = hit.reshape(nrows // ss, ss, nw, ss).mean(axis=(1, 3))
        return prem, al, cov


def render(variant, which, size):
    """The RGBA pixels (size x size x 4, uint8) of one output: WHICH is a key of SIZES (16, 32, a Navigator size or
    "master"). The supersampled image is shaded a band of rows at a time and each band reduced at once, so memory
    stays small at 1024 px; a band holds exactly what the whole image would hold there."""
    scene = Scene(variant, which, size)
    ss = scene.ss
    step = max(1, BAND_SAMPLES // (scene.big_w * ss)) * ss  # whole output rows per band
    parts = [scene.band(row0, min(step, scene.big_h - row0)) for row0 in range(0, scene.big_h, step)]
    prem, al, cov = (np.concatenate([part[k] for part in parts]) for k in range(3))
    out_rgb = np.where(al[..., None] > 1e-6, prem / np.maximum(al, 1e-6)[..., None], 0)
    if size <= 32:
        out_rgb = sharpen(out_rgb, cov, 0.3 if size == 32 else 0.4)
        hard = np.clip((cov - 0.5) * 1.4 + 0.5, 0, 1)
        shadow_part = np.clip(al - cov, 0, 1) / np.maximum(1 - cov, 1e-6)
        al = hard + (1 - hard) * shadow_part
        out_rgb = np.where(cov[..., None] > 0.02, out_rgb, 0.0)
    out = np.dstack([np.clip(out_rgb, 0, 1) * 255.0, np.clip(al, 0, 1) * 255.0])
    out = np.round(out).astype(np.uint8)
    out[out[..., 3] == 0] = 0
    return out


def sharpen(col, cov, amount):
    k = np.array([[1, 2, 1], [2, 4, 2], [1, 2, 1]], float) / 16
    pad = np.pad(col, ((1, 1), (1, 1), (0, 0)), mode="edge")
    blur = sum(k[i, j] * pad[i : i + col.shape[0], j : j + col.shape[1]] for i in range(3) for j in range(3))
    return np.where(cov[..., None] > 0.6, col + amount * (col - blur), col)


def area_down(img, size):
    k = img.shape[0] // size
    a = img[..., 3].astype(float) / 255.0
    prem = (img[..., :3].astype(float) * a[..., None]).reshape(size, k, size, k, 3).mean(axis=(1, 3))
    al = a.reshape(size, k, size, k).mean(axis=(1, 3))
    rgb = np.where(al[..., None] > 1e-6, prem / np.maximum(al, 1e-6)[..., None], 0)
    out = np.round(np.dstack([np.clip(rgb, 0, 255), np.clip(al * 255, 0, 255)])).astype(np.uint8)
    out[out[..., 3] == 0] = 0
    return out


# ---------------------------------------------------------------- the files
def job(task):
    """One render in a worker: TASK is (variant, which, size), WHICH a key of SIZES. Returns (which, pixels)."""
    variant, which, size = task
    return which, render(variant, which, size)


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


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Render the AWOL projector driver's device icon (docs/icons-design.md)."
    )
    parser.add_argument("--out", metavar="DIR", default=REPO, help="root to write under (default: the repository)")
    parser.add_argument("--check", action="store_true", help="write nothing; exit 1 if a committed file differs")
    parser.add_argument("--masters", metavar="DIR", help="also the 512 px master and its 128 and 64 px reductions")
    parser.add_argument(
        "--variant", choices=sorted(VARIANTS), default=CHOSEN, help="the candidate (default: %(default)s)"
    )
    args = parser.parse_args(argv)
    try:
        workers = jobs_from_environment()
    except ValueError as error:
        print("render_device: %s" % error, file=sys.stderr)
        return 2
    files = committed_files()
    tasks = [(args.variant, size, size) for size in sorted(files, reverse=True)]  # the longest first
    if args.masters:
        tasks.insert(1, (args.variant, "master", MASTER_SIZE))
    workers = min(workers, len(tasks))
    if workers > 1:
        with ProcessPoolExecutor(max_workers=workers) as pool:
            images = dict(pool.map(job, tasks))
    else:
        images = dict(job(task) for task in tasks)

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
    if args.masters:
        master = images["master"]
        reviews = [("master_%d.png" % MASTER_SIZE, master)]
        reviews += [("icon_%d.png" % size, area_down(master, size)) for size in MASTER_REDUCTIONS]
        for name, img in reviews:
            path = os.path.join(args.masters, name)
            make_icons.write_file(path, make_icons.encode_png(png_rows(img)))
            print("master    " + path)
    if args.check:
        print("%d of %d icon files differ from the render" % (differing, len(rendered)))
    return 1 if differing else 0


if __name__ == "__main__":
    sys.exit(main())
