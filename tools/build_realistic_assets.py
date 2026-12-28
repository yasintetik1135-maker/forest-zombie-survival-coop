#!/usr/bin/env python3
"""
Builds high-detail, realistic, mobile-optimized (60 FPS) glTF 2.0 (.glb) assets
using real Poly Haven CC0 PBR textures (albedo, normal, roughness) from assets/textures/.

Builds:
  1. Realistic Conifer Pine Trees (pine_tree.glb, pine_tree_alt.glb) using
     'The Forest' technique: organic curved trunk with Poly Haven knotted_pine_bark PBR,
     3D branches, and layered alpha-scissor pine needle bough cards (zero cones!).
  2. Realistic Tactical Flashlight (flashlight.glb) with 32-segment anodized metal
     body, knurled grip normal map, side/tail switch, cooling fins, crenelated bezel,
     chrome parabolic reflector, LED diode, glowing lens, and volumetric beam cone.
  3. Realistic Anatomical FPS Arms & Tactical Gloves (fps_arms.glb) with smooth lofted
     jacket sleeves (Poly Haven denim_fabric PBR), stitched leather tactical gloves
     (Poly Haven fabric_leather_02 PBR), articulated curled fingers, and field watch.
  4. High-Detail Walkable Airplane Crash Wreckage (airplane_wreck_front.glb,
     airplane_wreck_tail.glb, airplane_wing_detached.glb) with 48-segment thick double
     walls, riveted/scorched aluminum, exposed ribs, contoured passenger seats, and
     sculpted turbofan jet engine.

Standard: 1 unit = 1 meter, Right-Handed Y-Up, -Z Forward (Godot 4.3 standard).
"""

import io
import json
import math
import os
import random
import struct
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEX_DIR = os.path.join(ROOT, "assets", "textures")
MOD_DIR = os.path.join(ROOT, "assets", "models")


# ---------------------------------------------------------------------------
# Vector & Math Helpers
# ---------------------------------------------------------------------------

def v_add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])

def v_sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])

def v_mul(a, s):
    return (a[0] * s, a[1] * s, a[2] * s)

def v_dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

def v_cross(a, b):
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )

def v_len(v):
    return math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])

def v_norm(v):
    l = v_len(v)
    if l < 1e-8:
        return (0.0, 1.0, 0.0)
    return (v[0] / l, v[1] / l, v[2] / l)

def rot_pt(p, rx=0.0, ry=0.0, rz=0.0):
    x, y, z = p
    if rx:
        c, s = math.cos(rx), math.sin(rx)
        y, z = y * c - z * s, y * s + z * c
    if ry:
        c, s = math.cos(ry), math.sin(ry)
        x, z = x * c + z * s, -x * s + z * c
    if rz:
        c, s = math.cos(rz), math.sin(rz)
        x, y = x * c - y * s, x * s + y * c
    return (x, y, z)


# ---------------------------------------------------------------------------
# Texture Loaders & PBR Map Generators (512px mobile-friendly)
# ---------------------------------------------------------------------------

def load_tex_bytes(rel_path, max_size=512, force_png=False):
    full = os.path.join(TEX_DIR, rel_path)
    img = Image.open(full)
    if max(img.size) > max_size:
        img.thumbnail((max_size, max_size), Image.Resampling.LANCZOS)
    buf = io.BytesIO()
    if force_png or img.mode in ("RGBA", "LA"):
        img = img.convert("RGBA")
        img.save(buf, format="PNG", optimize=True)
        return buf.getvalue(), "image/png"
    img = img.convert("RGB")
    img.save(buf, format="JPEG", quality=84, optimize=True)
    return buf.getvalue(), "image/jpeg"


def make_glTF_mr_texture(roughness_rel_path, metallic_val=0.0, max_size=512):
    """Pack glTF metallicRoughnessTexture (G=roughness, B=metallic)."""
    full = os.path.join(TEX_DIR, roughness_rel_path)
    r_img = Image.open(full).convert("L")
    if max(r_img.size) > max_size:
        r_img.thumbnail((max_size, max_size), Image.Resampling.LANCZOS)
    w, h = r_img.size
    r_arr = np.array(r_img, dtype=np.uint8)
    m_arr = np.full((h, w), int(max(0, min(255, metallic_val * 255))), dtype=np.uint8)
    ao_arr = np.full((h, w), 255, dtype=np.uint8)
    rgb = np.stack([ao_arr, r_arr, m_arr], axis=-1)
    buf = io.BytesIO()
    Image.fromarray(rgb, mode="RGB").save(buf, format="JPEG", quality=82, optimize=True)
    return buf.getvalue(), "image/jpeg"


def gen_pine_branch_textures(size=512, seed=11, tint_shift=(0, 0, 0)):
    """
    Generate realistic 512x512 RGBA pine bough/needle branch texture + normal map
    for alpha-scissor foliage cards (The Forest conifer style).
    Stem runs from bottom-center (u=0.5, v=1.0) to top-center (u=0.5, v=0.04)
    with lateral sub-twigs and hundreds of crisp overlapping dark conifer needles.
    """
    rng = random.Random(seed)
    alb = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(alb)
    hmap = Image.new("L", (size, size), 0)
    hdraw = ImageDraw.Draw(hmap)

    cx = size * 0.5
    # Central woody stem + lateral twigs
    twigs = []
    # Main stem from bottom to top
    stem_pts = [(cx, size * 0.98)]
    sx = cx
    for step in range(1, 16):
        t = step / 15.0
        sx += rng.uniform(-size * 0.008, size * 0.008)
        sy = size * (0.98 - t * 0.91)
        stem_pts.append((sx, sy))

    # Draw lateral twigs branching off main stem
    for i in range(2, len(stem_pts) - 1):
        t = i / float(len(stem_pts) - 1)
        bx, by = stem_pts[i]
        # Wider near base/middle, tapering organically toward tip
        envelope = math.sin(t * math.pi) ** 0.72 * (1.12 - 0.35 * t)
        for side in (-1, 1):
            twig_len = size * (0.14 + 0.30 * envelope) * rng.uniform(0.82, 1.15)
            ang = side * rng.uniform(0.45, 0.98) - math.pi * 0.5
            # Sub-twig curved points
            tx0, ty0 = bx, by
            tx1 = bx + math.cos(ang) * twig_len * 0.52
            ty1 = by + math.sin(ang) * twig_len * 0.52
            tx2 = bx + math.cos(ang + side * 0.14) * twig_len
            ty2 = by + math.sin(ang + side * 0.14) * twig_len
            twigs.append(((tx0, ty0), (tx1, ty1), (tx2, ty2), max(1, int(size * 0.006 * (1.0 - 0.5 * t))), t))

            # Secondary mini-shoots off each lateral twig
            if twig_len > size * 0.16:
                for sub_s in (-1, 1):
                    sang = ang + sub_s * rng.uniform(0.35, 0.65)
                    slen = twig_len * rng.uniform(0.32, 0.52)
                    sx2 = tx1 + math.cos(sang) * slen
                    sy2 = ty1 + math.sin(sang) * slen
                    twigs.append(((tx1, ty1), ((tx1 + sx2) * 0.5, (ty1 + sy2) * 0.5), (sx2, sy2), 2, t))

    # 1. Draw dark back-layer pine needles (gives lush depth & zero bald gaps)
    def draw_needles_along(p0, p1, p2, density, n_len_base, bright_bias=0.0):
        for k in range(density):
            u = k / float(max(1, density - 1))
            # Quadratic bezier point & tangent
            inv = 1.0 - u
            px = inv * inv * p0[0] + 2 * inv * u * p1[0] + u * u * p2[0]
            py = inv * inv * p0[1] + 2 * inv * u * p1[1] + u * u * p2[1]
            dx = 2 * inv * (p1[0] - p0[0]) + 2 * u * (p2[0] - p1[0])
            dy = 2 * inv * (p1[1] - p0[1]) + 2 * u * (p2[1] - p1[1])
            base_ang = math.atan2(dy, dx)
            for side in (-1, 1):
                n_ang = base_ang + side * rng.uniform(0.32, 1.18)
                n_len = n_len_base * rng.uniform(0.65, 1.28) * (1.0 - 0.25 * u)
                ex = px + math.cos(n_ang) * n_len
                ey = py + math.sin(n_ang) * n_len
                # Natural dark boreal pine needle color variation
                g_base = int(42 + 34 * u + bright_bias * 26 + rng.randint(-12, 14) + tint_shift[1])
                r_base = int(g_base * rng.uniform(0.46, 0.64) + tint_shift[0])
                b_base = int(g_base * rng.uniform(0.38, 0.52) + tint_shift[2])
                col = (max(10, min(255, r_base)), max(18, min(255, g_base)), max(10, min(255, b_base)), 255)
                w_px = max(2, int(size * rng.uniform(0.0045, 0.0075)))
                draw.line([(px, py), (ex, ey)], fill=col, width=w_px)
                hv = int(115 + 95 * bright_bias + rng.randint(-20, 20))
                hdraw.line([(px, py), (ex, ey)], fill=max(30, min(255, hv)), width=w_px)

    # Back needles on lateral twigs
    for p0, p1, p2, _w, t in twigs:
        draw_needles_along(p0, p1, p2, density=24, n_len_base=size * 0.058, bright_bias=-0.25)

    # Draw woody stems on top of back needles
    for i in range(len(stem_pts) - 1):
        w_stem = max(3, int(size * 0.015 * (1.0 - 0.65 * (i / len(stem_pts)))))
        draw.line([stem_pts[i], stem_pts[i + 1]], fill=(68, 46, 30, 255), width=w_stem)
        hdraw.line([stem_pts[i], stem_pts[i + 1]], fill=180, width=w_stem)
    for p0, p1, p2, w_t, _t in twigs:
        draw.line([p0, p1, p2], fill=(62, 43, 28, 255), width=w_t)
        hdraw.line([p0, p1, p2], fill=165, width=w_t)

    # Front needles on main stem & twigs (brighter tips)
    for i in range(1, len(stem_pts) - 1):
        draw_needles_along(stem_pts[i - 1], stem_pts[i], stem_pts[i + 1], density=14, n_len_base=size * 0.064, bright_bias=0.20)
    for p0, p1, p2, _w, t in twigs:
        draw_needles_along(p0, p1, p2, density=20, n_len_base=size * 0.052, bright_bias=0.32 * t)

    # Subtle height-to-normal conversion
    h_arr = np.array(hmap.filter(ImageFilter.GaussianBlur(radius=1.0)), dtype=np.float32) / 255.0
    gy, gx = np.gradient(h_arr)
    strength = 4.5
    nx = -gx * strength
    ny = -gy * strength
    nz = np.ones_like(nx)
    nlen = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-6
    nrgb = np.stack([
        ((nx / nlen) * 0.5 + 0.5) * 255.0,
        ((ny / nlen) * 0.5 + 0.5) * 255.0,
        ((nz / nlen) * 0.5 + 0.5) * 255.0,
    ], axis=-1).clip(0, 255).astype(np.uint8)

    alb_buf = io.BytesIO()
    alb.save(alb_buf, format="PNG", optimize=True)
    nrm_buf = io.BytesIO()
    Image.fromarray(nrgb, mode="RGB").save(nrm_buf, format="JPEG", quality=82, optimize=True)
    return (alb_buf.getvalue(), "image/png"), (nrm_buf.getvalue(), "image/jpeg")


def gen_knurled_grip_textures(size=256):
    """Diamond-knurled black anodized aluminum albedo & normal map for tactical flashlight."""
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    freq = 2.0 * math.pi * 24.0 / size
    u = (x + y) * freq
    v = (x - y) * freq
    # Diamond pyramid pattern
    h = np.minimum(np.abs(np.sin(u)), np.abs(np.sin(v)))
    # Albedo: dark charcoal anodized aluminum with subtle highlights on diamond peaks
    base = 22.0 + h * 26.0
    alb = np.stack([base * 0.96, base * 0.98, base * 1.04], axis=-1).clip(0, 255).astype(np.uint8)
    # Normal map
    gy, gx = np.gradient(h)
    strength = 6.0
    nx, ny, nz = -gx * strength, -gy * strength, np.ones_like(h)
    nl = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-6
    nrm = np.stack([
        ((nx / nl) * 0.5 + 0.5) * 255.0,
        ((ny / nl) * 0.5 + 0.5) * 255.0,
        ((nz / nl) * 0.5 + 0.5) * 255.0,
    ], axis=-1).clip(0, 255).astype(np.uint8)
    ab, nb = io.BytesIO(), io.BytesIO()
    Image.fromarray(alb, mode="RGB").save(ab, format="JPEG", quality=85)
    Image.fromarray(nrm, mode="RGB").save(nb, format="JPEG", quality=85)
    return (ab.getvalue(), "image/jpeg"), (nb.getvalue(), "image/jpeg")


def gen_beam_gradient_png(w=64, h=256):
    """Soft volumetric flashlight beam gradient texture (bright near lens, smooth fade out)."""
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    # v=0 is near lens, v=1 is far end
    v = y / max(1.0, h - 1.0)
    # Smooth fade in right after lens, long exponential fade out
    fade = np.clip(v / 0.08, 0.0, 1.0) * ((1.0 - v) ** 1.9)
    alpha = (fade * 68.0).clip(0, 255).astype(np.uint8)
    rgba = np.zeros((h, w, 4), dtype=np.uint8)
    rgba[..., 0] = 255
    rgba[..., 1] = 246
    rgba[..., 2] = 220
    rgba[..., 3] = alpha
    buf = io.BytesIO()
    Image.fromarray(rgba, mode="RGBA").save(buf, format="PNG", optimize=True)
    return buf.getvalue(), "image/png"


def gen_aircraft_aluminum_pbr(size=512):
    """
    Blend real Poly Haven rusty_painted_metal + metal_plate_02 into realistic
    matte weathered off-white/gray airline paint with fine panel seams and
    organic vertical grime streaks (ZERO round polka-dot spots, ZERO plastic shine).
    """
    metal_img = Image.open(os.path.join(TEX_DIR, "metal_plate_02", "albedo.jpg")).convert("RGB").resize((size, size), Image.Resampling.LANCZOS)
    paint_img = Image.open(os.path.join(TEX_DIR, "rusty_painted_metal", "albedo.jpg")).convert("RGB").resize((size, size), Image.Resampling.LANCZOS)
    m_arr = np.array(metal_img, dtype=np.float32)
    p_arr = np.array(paint_img, dtype=np.float32)
    # Desaturate rusty paint slightly so it reads as weathered matte off-white/light-gray aircraft skin
    p_gray = p_arr.mean(axis=-1, keepdims=True)
    p_muted = p_arr * 0.25 + p_gray * 0.75
    arr = (m_arr * 0.30 + p_muted * 0.30) + 112.0

    # Subtle crisp aircraft skin panel seams & tiny rivet lines
    for sy in range(0, size, 128):
        arr[max(0, sy - 1):min(size, sy + 1), :, :] *= 0.76
    for sx in range(0, size, 256):
        arr[:, max(0, sx - 1):min(size, sx + 1), :] *= 0.80

    # Subtle linear rain/grime streaking along V (no sinusoidal polka dots!)
    rng = np.random.default_rng(42)
    streak = rng.uniform(0.92, 1.02, size=(1, size, 1)).astype(np.float32)
    arr *= streak

    out = arr.clip(45, 224).astype(np.uint8)
    buf = io.BytesIO()
    Image.fromarray(out, mode="RGB").save(buf, format="JPEG", quality=85, optimize=True)
    return buf.getvalue(), "image/jpeg"


# ---------------------------------------------------------------------------
# MeshBuilder & glTF 2.0 (.glb) Writer with Full PBR (Albedo/Normal/Roughness)
# ---------------------------------------------------------------------------

class MeshBuilder:
    def __init__(self):
        self.primitives = {}

    def _prim(self, mat):
        if mat not in self.primitives:
            self.primitives[mat] = {"pos": [], "norm": [], "uv": [], "idx": []}
        return self.primitives[mat]

    def tri_count(self):
        return sum(len(pr["idx"]) // 3 for pr in self.primitives.values())

    def add_tri(self, mat, p0, p1, p2, uv0=(0, 0), uv1=(1, 0), uv2=(1, 1), smooth_norms=None):
        pr = self._prim(mat)
        base = len(pr["pos"])
        if smooth_norms is None:
            n = v_norm(v_cross(v_sub(p1, p0), v_sub(p2, p0)))
            n0 = n1 = n2 = n
        else:
            n0, n1, n2 = smooth_norms
        pr["pos"].extend([p0, p1, p2])
        pr["norm"].extend([n0, n1, n2])
        pr["uv"].extend([uv0, uv1, uv2])
        pr["idx"].extend([base, base + 1, base + 2])

    def add_quad(self, mat, p0, p1, p2, p3, uvs=None, uv_scale=(1.0, 1.0), smooth_norms=None, double_sided=False):
        if uvs is None:
            u, v = uv_scale
            uv0, uv1, uv2, uv3 = (0, 0), (u, 0), (u, v), (0, v)
        else:
            uv0, uv1, uv2, uv3 = uvs
        sn0 = (smooth_norms[0], smooth_norms[1], smooth_norms[2]) if smooth_norms else None
        sn1 = (smooth_norms[0], smooth_norms[2], smooth_norms[3]) if smooth_norms else None
        self.add_tri(mat, p0, p1, p2, uv0, uv1, uv2, sn0)
        self.add_tri(mat, p0, p2, p3, uv0, uv2, uv3, sn1)
        if double_sided:
            sn0r = tuple((-n[0], -n[1], -n[2]) for n in (smooth_norms[0], smooth_norms[2], smooth_norms[1])) if smooth_norms else None
            sn1r = tuple((-n[0], -n[1], -n[2]) for n in (smooth_norms[0], smooth_norms[3], smooth_norms[2])) if smooth_norms else None
            self.add_tri(mat, p0, p2, p1, uv0, uv2, uv1, sn0r)
            self.add_tri(mat, p0, p3, p2, uv0, uv3, uv2, sn1r)

    def add_box(self, mat, center, size, rot=(0.0, 0.0, 0.0), uv_tile=1.0):
        cx, cy, cz = center
        hx, hy, hz = size[0] * 0.5, size[1] * 0.5, size[2] * 0.5
        rx, ry, rz = rot
        corners = [
            (-hx, -hy, -hz), (hx, -hy, -hz), (hx, hy, -hz), (-hx, hy, -hz),
            (-hx, -hy, hz),  (hx, -hy, hz),  (hx, hy, hz),  (-hx, hy, hz),
        ]
        pts = [v_add(rot_pt(c, rx, ry, rz), (cx, cy, cz)) for c in corners]
        faces = [
            (4, 5, 6, 7, size[0], size[1]),
            (1, 0, 3, 2, size[0], size[1]),
            (5, 1, 2, 6, size[2], size[1]),
            (0, 4, 7, 3, size[2], size[1]),
            (7, 6, 2, 3, size[0], size[2]),
            (0, 1, 5, 4, size[0], size[2]),
        ]
        for a, b, c, d, w, h in faces:
            self.add_quad(mat, pts[a], pts[b], pts[c], pts[d], uv_scale=(w * uv_tile, h * uv_tile))

    def add_smooth_lathe_z(self, mat, profile_zr, segs=32, uv_v_scale=1.0, flip=False, cap_start=False, cap_end=False):
        """
        Revolve a list of (z, radius) points around the Z axis with smooth averaged normals.
        Great for high-segment flashlight barrels, reflectors, engine nacelles, limbs.
        """
        n_rings = len(profile_zr)
        rings = []
        norms = []
        # Compute 2D profile normals in (z, r) plane
        prof_n = []
        for i in range(n_rings):
            i0 = max(0, i - 1)
            i1 = min(n_rings - 1, i + 1)
            dz = profile_zr[i1][0] - profile_zr[i0][0]
            dr = profile_zr[i1][1] - profile_zr[i0][1]
            # Outward normal perpendicular to tangent (dz, dr)
            l = math.hypot(dz, dr) + 1e-8
            # If z goes decreasing (toward -Z), outward normal has positive r component
            nz, nr = dr / l, -dz / l
            if nr < 0 and abs(dz) > 1e-6:
                nz, nr = -nz, -nr
            if flip:
                nz, nr = -nz, -nr
            prof_n.append((nz, nr))

        for ri, (z, r) in enumerate(profile_zr):
            ring = []
            nring = []
            nz, nr = prof_n[ri]
            for s in range(segs):
                a = 2.0 * math.pi * s / segs
                ca, sa = math.cos(a), math.sin(a)
                ring.append((r * ca, r * sa, z))
                nring.append(v_norm((nr * ca, nr * sa, nz)))
            rings.append(ring)
            norms.append(nring)

        for ri in range(n_rings - 1):
            v0 = (ri / max(1, n_rings - 1)) * uv_v_scale
            v1 = ((ri + 1) / max(1, n_rings - 1)) * uv_v_scale
            for s in range(segs):
                ns = (s + 1) % segs
                u0, u1 = s / segs, (s + 1) / segs
                p00, p01 = rings[ri][s], rings[ri][ns]
                p10, p11 = rings[ri + 1][s], rings[ri + 1][ns]
                n00, n01 = norms[ri][s], norms[ri][ns]
                n10, n11 = norms[ri + 1][s], norms[ri + 1][ns]
                if not flip:
                    self.add_tri(mat, p00, p01, p11, (u0, v0), (u1, v0), (u1, v1), (n00, n01, n11))
                    self.add_tri(mat, p00, p11, p10, (u0, v0), (u1, v1), (u0, v1), (n00, n11, n10))
                else:
                    self.add_tri(mat, p00, p11, p01, (u0, v0), (u1, v1), (u1, v0), (n00, n11, n01))
                    self.add_tri(mat, p00, p10, p11, (u0, v0), (u0, v1), (u1, v1), (n00, n10, n11))

        if cap_start and profile_zr[0][1] > 1e-5:
            z0 = profile_zr[0][0]
            c = (0.0, 0.0, z0)
            nc = (0.0, 0.0, 1.0 if not flip else -1.0)
            for s in range(segs):
                ns = (s + 1) % segs
                if not flip:
                    self.add_tri(mat, c, rings[0][s], rings[0][ns], (0.5, 0.5), (1, 0.5), (0.5, 1), (nc, nc, nc))
                else:
                    self.add_tri(mat, c, rings[0][ns], rings[0][s], (0.5, 0.5), (0.5, 1), (1, 0.5), (nc, nc, nc))

        if cap_end and profile_zr[-1][1] > 1e-5:
            ze = profile_zr[-1][0]
            c = (0.0, 0.0, ze)
            nc = (0.0, 0.0, -1.0 if not flip else 1.0)
            for s in range(segs):
                ns = (s + 1) % segs
                if not flip:
                    self.add_tri(mat, c, rings[-1][ns], rings[-1][s], (0.5, 0.5), (0.5, 1), (1, 0.5), (nc, nc, nc))
                else:
                    self.add_tri(mat, c, rings[-1][s], rings[-1][ns], (0.5, 0.5), (1, 0.5), (0.5, 1), (nc, nc, nc))

    def add_lofted_rings(self, mat_out, rings_pts, closed_ring=True, uv_u_tile=1.0, uv_v_tile=1.0,
                         mat_in=None, wall_thick=0.0, mat_edge=None, cap_start=False, cap_end=False):
        """Loft arbitrary 3D rings with smooth radial normals, optional thick inner shell & torn edge."""
        n_rings = len(rings_pts)
        n_pts = len(rings_pts[0])
        centers = [
            (
                sum(p[0] for p in ring) / n_pts,
                sum(p[1] for p in ring) / n_pts,
                sum(p[2] for p in ring) / n_pts,
            )
            for ring in rings_pts
        ]
        for r in range(n_rings - 1):
            ra, rb = rings_pts[r], rings_pts[r + 1]
            ca, cb = centers[r], centers[r + 1]
            limit = n_pts if closed_ring else n_pts - 1
            v0 = (r / max(1, n_rings - 1)) * uv_v_tile
            v1 = ((r + 1) / max(1, n_rings - 1)) * uv_v_tile
            for i in range(limit):
                ni = (i + 1) % n_pts
                u0 = (i / n_pts) * uv_u_tile
                u1 = ((i + 1) / n_pts) * uv_u_tile
                na0 = v_norm(v_sub(ra[i], ca))
                na1 = v_norm(v_sub(ra[ni], ca))
                nb0 = v_norm(v_sub(rb[i], cb))
                nb1 = v_norm(v_sub(rb[ni], cb))
                self.add_tri(mat_out, ra[i], rb[i], rb[ni], (u0, v0), (u0, v1), (u1, v1), (na0, nb0, nb1))
                self.add_tri(mat_out, ra[i], rb[ni], ra[ni], (u0, v0), (u1, v1), (u1, v0), (na0, nb1, na1))
                if mat_in is not None:
                    ia0 = v_sub(ra[i], v_mul(na0, wall_thick))
                    ia1 = v_sub(ra[ni], v_mul(na1, wall_thick))
                    ib0 = v_sub(rb[i], v_mul(nb0, wall_thick))
                    ib1 = v_sub(rb[ni], v_mul(nb1, wall_thick))
                    ina0, ina1 = v_mul(na0, -1), v_mul(na1, -1)
                    inb0, inb1 = v_mul(nb0, -1), v_mul(nb1, -1)
                    self.add_tri(mat_in, ia0, ib1, ib0, (u0, v0), (u1, v1), (u0, v1), (ina0, inb1, inb0))
                    self.add_tri(mat_in, ia0, ia1, ib1, (u0, v0), (u1, v0), (u1, v1), (ina0, ina1, inb1))

        if mat_edge and wall_thick > 0.0 and n_rings >= 2:
            # Close whichever ends are open (last ring for front wreck, first ring for tail wreck)
            for r_idx in (0, n_rings - 1):
                if r_idx == 0 and cap_start:
                    continue
                if r_idx == n_rings - 1 and cap_end:
                    continue
                ring_e = rings_pts[r_idx]
                c_e = centers[r_idx]
                # Only cap rim if radius > 0.4m (i.e. open break, not nose tip)
                avg_r = sum(v_len(v_sub(p, c_e)) for p in ring_e) / n_pts
                if avg_r < 0.45:
                    continue
                limit = n_pts if closed_ring else n_pts - 1
                for i in range(limit):
                    ni = (i + 1) % n_pts
                    d0 = v_norm(v_sub(c_e, ring_e[i]))
                    d1 = v_norm(v_sub(c_e, ring_e[ni]))
                    in0 = v_add(ring_e[i], v_mul(d0, wall_thick))
                    in1 = v_add(ring_e[ni], v_mul(d1, wall_thick))
                    if r_idx == n_rings - 1:
                        self.add_quad(mat_edge, ring_e[i], in0, in1, ring_e[ni])
                    else:
                        self.add_quad(mat_edge, ring_e[i], ring_e[ni], in1, in0)

        if cap_start:
            c0 = centers[0]
            for i in range(n_pts):
                ni = (i + 1) % n_pts
                self.add_tri(mat_out, c0, rings_pts[0][ni], rings_pts[0][i], (0.5, 0.5), (1, 0.5), (0.5, 1))
        if cap_end:
            ce = centers[-1]
            for i in range(n_pts):
                ni = (i + 1) % n_pts
                self.add_tri(mat_out, ce, rings_pts[-1][i], rings_pts[-1][ni], (0.5, 0.5), (0.5, 1), (1, 0.5))

    def add_tube_along_path(self, mat, path_pts, radii, segs=12, uv_v_tile=1.0, cap_start=False, cap_end=False, rx_scale=1.0, ry_scale=1.0):
        """Sweeps a smooth circular/elliptical tube along a 3D spine path."""
        rings = []
        n = len(path_pts)
        prev_up = (0.0, 1.0, 0.0)
        for i in range(n):
            p = path_pts[i]
            if i == 0:
                tang = v_norm(v_sub(path_pts[1], path_pts[0]))
            elif i == n - 1:
                tang = v_norm(v_sub(path_pts[-1], path_pts[-2]))
            else:
                tang = v_norm(v_sub(path_pts[i + 1], path_pts[i - 1]))
            if abs(v_dot(tang, prev_up)) > 0.94:
                prev_up = (1.0, 0.0, 0.0)
            right = v_norm(v_cross(tang, prev_up))
            up = v_norm(v_cross(right, tang))
            prev_up = up

            rad = radii[i]
            ring = []
            for s in range(segs):
                a = 2.0 * math.pi * s / segs
                ca, sa = math.cos(a) * rad * rx_scale, math.sin(a) * rad * ry_scale
                pt = v_add(p, v_add(v_mul(right, ca), v_mul(up, sa)))
                ring.append(pt)
            rings.append(ring)
        self.add_lofted_rings(mat, rings, closed_ring=True, uv_u_tile=1.0, uv_v_tile=uv_v_tile,
                              cap_start=cap_start, cap_end=cap_end)

    def add_capsule(self, mat, p0, p1, r0, r1=None, segs=12):
        """Smooth rounded-end tapered capsule between p0 and p1 (zero Frenet twisting, zero spiky tips)."""
        if r1 is None:
            r1 = r0
        axis = v_sub(p1, p0)
        length = v_len(axis)
        if length < 1e-6:
            self.add_sphere(mat, p0, r0, rings=6, segs=segs)
            return
        tang = v_mul(axis, 1.0 / length)
        ref = (0.0, 1.0, 0.0) if abs(tang[1]) < 0.85 else (1.0, 0.0, 0.0)
        right = v_norm(v_cross(tang, ref))
        up = v_norm(v_cross(right, tang))

        # 2 rings for barrel + rounded hemisphere caps
        rings = []
        for t, r in ((0.0, r0), (1.0, r1)):
            c = v_add(p0, v_mul(axis, t))
            ring = []
            for s in range(segs):
                a = 2.0 * math.pi * s / segs
                pt = v_add(c, v_add(v_mul(right, math.cos(a) * r), v_mul(up, math.sin(a) * r)))
                ring.append(pt)
            rings.append(ring)
        self.add_lofted_rings(mat, rings, closed_ring=True, uv_u_tile=1.0, uv_v_tile=1.0)
        self.add_sphere(mat, p0, r0, rings=6, segs=segs)
        self.add_sphere(mat, p1, r1, rings=6, segs=segs)

    def add_sphere(self, mat, center, radius, rings=10, segs=16):
        cx, cy, cz = center
        rx, ry, rz = (radius, radius, radius) if isinstance(radius, (int, float)) else radius
        grid, ngrid = [], []
        for r in range(rings + 1):
            phi = math.pi * r / rings
            row, nrow = [], []
            for s in range(segs):
                th = 2.0 * math.pi * s / segs
                px, py, pz = math.sin(phi) * math.cos(th), math.cos(phi), math.sin(phi) * math.sin(th)
                row.append((cx + px * rx, cy + py * ry, cz + pz * rz))
                nrow.append(v_norm((px / (rx + 1e-6), py / (ry + 1e-6), pz / (rz + 1e-6))))
            grid.append(row)
            ngrid.append(nrow)
        for r in range(rings):
            for s in range(segs):
                ns = (s + 1) % segs
                if r > 0:
                    self.add_tri(mat, grid[r][s], grid[r][ns], grid[r + 1][s],
                                 (s / segs, r / rings), ((s + 1) / segs, r / rings), (s / segs, (r + 1) / rings),
                                 (ngrid[r][s], ngrid[r][ns], ngrid[r + 1][s]))
                if r < rings - 1:
                    self.add_tri(mat, grid[r][ns], grid[r + 1][ns], grid[r + 1][s],
                                 ((s + 1) / segs, r / rings), ((s + 1) / segs, (r + 1) / rings), (s / segs, (r + 1) / rings),
                                 (ngrid[r][ns], ngrid[r + 1][ns], ngrid[r + 1][s]))


class GLBWriter:
    """Multi-node, multi-material glTF 2.0 binary (.glb) writer with full PBR maps."""
    def __init__(self):
        self.materials = {}
        self.textures = {}  # name -> (bytes, mime)
        self.nodes = []

    def add_texture(self, name, data_and_mime):
        self.textures[name] = data_and_mime

    def add_material(self, name, color=(1.0, 1.0, 1.0, 1.0), metallic=0.0, roughness=0.8,
                     emissive=(0.0, 0.0, 0.0), base_tex=None, normal_tex=None, normal_scale=1.0,
                     mr_tex=None, double_sided=False, alpha_mode="OPAQUE", alpha_cutoff=0.42):
        self.materials[name] = {
            "color": color,
            "metallic": metallic,
            "roughness": roughness,
            "emissive": emissive,
            "base_tex": base_tex,
            "normal_tex": normal_tex,
            "normal_scale": normal_scale,
            "mr_tex": mr_tex,
            "double_sided": double_sided,
            "alpha_mode": alpha_mode,
            "alpha_cutoff": alpha_cutoff,
        }

    def add_node(self, name, mesh_builder=None, translation=(0.0, 0.0, 0.0), children=None):
        idx = len(self.nodes)
        self.nodes.append({
            "name": name,
            "mesh_builder": mesh_builder,
            "translation": translation,
            "children": children or [],
        })
        return idx

    def write(self, filepath):
        bin_data = bytearray()
        buffer_views = []
        accessors = []
        images = []
        textures = []
        materials_json = []
        meshes_json = []
        nodes_json = []

        def align4():
            while len(bin_data) % 4 != 0:
                bin_data.append(0)

        def add_bv(data_bytes, target=None):
            align4()
            off = len(bin_data)
            bin_data.extend(data_bytes)
            bv = {"buffer": 0, "byteOffset": off, "byteLength": len(data_bytes)}
            if target is not None:
                bv["target"] = target
            idx = len(buffer_views)
            buffer_views.append(bv)
            return idx

        tex_map = {}
        for tname, (raw_bytes, mime) in self.textures.items():
            bv_idx = add_bv(raw_bytes)
            img_idx = len(images)
            images.append({"bufferView": bv_idx, "mimeType": mime})
            tex_idx = len(textures)
            textures.append({"source": img_idx})
            tex_map[tname] = tex_idx

        mat_map = {}
        for mname, m in self.materials.items():
            pbr = {
                "baseColorFactor": list(m["color"]),
                "metallicFactor": m["metallic"],
                "roughnessFactor": m["roughness"],
            }
            if m["base_tex"] and m["base_tex"] in tex_map:
                pbr["baseColorTexture"] = {"index": tex_map[m["base_tex"]]}
            if m["mr_tex"] and m["mr_tex"] in tex_map:
                pbr["metallicRoughnessTexture"] = {"index": tex_map[m["mr_tex"]]}
                pbr["roughnessFactor"] = 1.0
            md = {"name": mname, "pbrMetallicRoughness": pbr}
            if m["normal_tex"] and m["normal_tex"] in tex_map:
                md["normalTexture"] = {"index": tex_map[m["normal_tex"]], "scale": m["normal_scale"]}
            if any(c > 0.0 for c in m["emissive"]):
                md["emissiveFactor"] = list(m["emissive"])
            if m["double_sided"]:
                md["doubleSided"] = True
            if m["alpha_mode"] != "OPAQUE":
                md["alphaMode"] = m["alpha_mode"]
                if m["alpha_mode"] == "MASK":
                    md["alphaCutoff"] = m["alpha_cutoff"]
            mat_map[mname] = len(materials_json)
            materials_json.append(md)

        child_set = {c for n in self.nodes for c in n["children"]}
        total_tris = 0
        for n in self.nodes:
            nd = {"name": n["name"]}
            if any(abs(v) > 1e-6 for v in n["translation"]):
                nd["translation"] = list(n["translation"])
            if n["children"]:
                nd["children"] = list(n["children"])
            mb = n["mesh_builder"]
            if mb is not None and mb.primitives:
                total_tris += mb.tri_count()
                prims = []
                for mname, pr in mb.primitives.items():
                    if not pr["pos"]:
                        continue
                    pos_arr = np.asarray(pr["pos"], dtype=np.float32)
                    nrm_arr = np.asarray(pr["norm"], dtype=np.float32)
                    uv_arr = np.asarray(pr["uv"], dtype=np.float32)
                    idx_arr = np.asarray(pr["idx"], dtype=np.uint32)

                    min_p = pos_arr.min(axis=0).tolist()
                    max_p = pos_arr.max(axis=0).tolist()

                    bv_pos = add_bv(pos_arr.tobytes(), 34962)
                    acc_pos = len(accessors)
                    accessors.append({"bufferView": bv_pos, "componentType": 5126, "count": len(pos_arr), "type": "VEC3", "min": min_p, "max": max_p})

                    bv_nrm = add_bv(nrm_arr.tobytes(), 34962)
                    acc_nrm = len(accessors)
                    accessors.append({"bufferView": bv_nrm, "componentType": 5126, "count": len(nrm_arr), "type": "VEC3"})

                    bv_uv = add_bv(uv_arr.tobytes(), 34962)
                    acc_uv = len(accessors)
                    accessors.append({"bufferView": bv_uv, "componentType": 5126, "count": len(uv_arr), "type": "VEC2"})

                    bv_idx = add_bv(idx_arr.tobytes(), 34963)
                    acc_idx = len(accessors)
                    accessors.append({"bufferView": bv_idx, "componentType": 5125, "count": len(idx_arr), "type": "SCALAR"})

                    prims.append({
                        "attributes": {"POSITION": acc_pos, "NORMAL": acc_nrm, "TEXCOORD_0": acc_uv},
                        "indices": acc_idx,
                        "material": mat_map.get(mname, 0),
                    })
                if prims:
                    mi = len(meshes_json)
                    meshes_json.append({"name": n["name"] + "_Mesh", "primitives": prims})
                    nd["mesh"] = mi
            nodes_json.append(nd)

        root_nodes = [i for i in range(len(self.nodes)) if i not in child_set]
        align4()
        gltf = {
            "asset": {"version": "2.0", "generator": "ForestSurvivalRealisticBuilder/2.0"},
            "scene": 0,
            "scenes": [{"nodes": root_nodes}],
            "nodes": nodes_json,
            "meshes": meshes_json,
            "materials": materials_json,
            "accessors": accessors,
            "bufferViews": buffer_views,
            "buffers": [{"byteLength": len(bin_data)}],
        }
        if images:
            gltf["images"] = images
            gltf["textures"] = textures

        json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
        while len(json_bytes) % 4 != 0:
            json_bytes += b" "
        total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_data)
        header = struct.pack("<III", 0x46546C67, 2, total_len)
        c1 = struct.pack("<II", len(json_bytes), 0x4E4F534A) + json_bytes
        c2 = struct.pack("<II", len(bin_data), 0x004E4942) + bytes(bin_data)
        os.makedirs(os.path.dirname(filepath), exist_ok=True)
        with open(filepath, "wb") as f:
            f.write(header + c1 + c2)
        print(f"  [GLB] {os.path.basename(filepath):28s} | {total_len // 1024:>4d} KB | {total_tris:>5d} tris")


# ===========================================================================
# 1. REALISTIC CONIFER PINE TREES ('The Forest' Technique — ZERO CONES!)
# ===========================================================================

def add_curved_bough_card(mb, mat, origin, direction, up_hint, length, width, arch_drop=0.18, roll=0.0):
    """
    Create a 3x2 curved 3D pine bough frond card (slightly arched & cupped so it
    never looks like a flat plane or geometric cone from any angle).
    UV: v=1 at base (attached to trunk/branch), v=0 at tip.
    """
    fwd = v_norm(direction)
    right = v_norm(v_cross(fwd, up_hint))
    if v_len(right) < 1e-4:
        right = (1.0, 0.0, 0.0)
    up = v_norm(v_cross(right, fwd))
    if abs(roll) > 1e-4:
        cr, sr = math.cos(roll), math.sin(roll)
        r2 = v_add(v_mul(right, cr), v_mul(up, sr))
        u2 = v_add(v_mul(right, -sr), v_mul(up, cr))
        right, up = r2, u2

    # 3 segments along length, 3 vertices across width (creates V-cupped realistic bough)
    rows = []
    segs_l = 3
    for i in range(segs_l + 1):
        t = i / float(segs_l)
        # Natural pine bough curve: slight droop in middle, gentle lift at tip
        dy = -arch_drop * length * math.sin(t * math.pi * 0.85) + 0.06 * length * (t ** 2)
        center = v_add(origin, v_add(v_mul(fwd, t * length), v_mul(up, dy)))
        # Width swells gently then tapers organically
        w_half = width * 0.5 * (0.65 + 0.35 * math.sin(t * math.pi * 0.85))
        cup = width * 0.11 * (1.0 - 0.4 * t)
        p_l = v_add(center, v_add(v_mul(right, -w_half), v_mul(up, -cup)))
        p_m = v_add(center, v_mul(up, cup * 0.5))
        p_r = v_add(center, v_add(v_mul(right, w_half), v_mul(up, -cup)))
        rows.append((p_l, p_m, p_r, 1.0 - t))

    for i in range(segs_l):
        l0, m0, r0, v0 = rows[i]
        l1, m1, r1, v1 = rows[i + 1]
        # Left half & right half of cupped frond
        mb.add_quad(mat, l0, m0, m1, l1, uvs=[(0.0, v0), (0.5, v0), (0.5, v1), (0.0, v1)])
        mb.add_quad(mat, m0, r0, r1, m1, uvs=[(0.5, v0), (1.0, v0), (1.0, v1), (0.5, v1)])


def build_realistic_pine_tree(out_name, height=12.4, base_rad=0.38, seed=101, tint_shift=(0, 0, 0), dense_crown=True):
    """
    Build a realistic dark boreal conifer pine tree:
    - Organic slightly curving trunk with root flare at y=0 (Poly Haven knotted_pine_bark PBR)
    - Real 3D wooden branches radiating in natural irregular whorls
    - Layered alpha-scissor pine needle bough frond clusters (512px RGBA + normal map)
    """
    rng = random.Random(seed)
    w = GLBWriter()
    w.add_texture("bark_alb", load_tex_bytes("knotted_pine_bark/albedo.jpg", 512))
    w.add_texture("bark_nrm", load_tex_bytes("knotted_pine_bark/normal.jpg", 512))
    w.add_texture("bark_mr", make_glTF_mr_texture("knotted_pine_bark/roughness.jpg", 0.0, 512))

    needle_alb, needle_nrm = gen_pine_branch_textures(512, seed=seed + 7, tint_shift=tint_shift)
    w.add_texture("needle_alb", needle_alb)
    w.add_texture("needle_nrm", needle_nrm)

    w.add_material("PineBark", (0.92, 0.88, 0.84, 1.0), metallic=0.0, roughness=0.95,
                   base_tex="bark_alb", normal_tex="bark_nrm", normal_scale=1.1, mr_tex="bark_mr")
    w.add_material("PineNeedles", (1.0, 1.0, 1.0, 1.0), metallic=0.0, roughness=0.82,
                   base_tex="needle_alb", normal_tex="needle_nrm", normal_scale=0.85,
                   double_sided=True, alpha_mode="MASK", alpha_cutoff=0.40)

    mb = MeshBuilder()

    # 1. Organic trunk with flared root base (y = 0 .. height * 0.94)
    trunk_segs = 11
    trunk_pts = []
    trunk_rads = []
    lean_x = rng.uniform(-0.35, 0.35)
    lean_z = rng.uniform(-0.35, 0.35)
    for i in range(trunk_segs):
        t = i / float(trunk_segs - 1)
        y = t * height * 0.94
        # Gentle organic S-curve
        px = lean_x * (t ** 1.4) + math.sin(t * 4.5 + seed) * 0.08 * t
        pz = lean_z * (t ** 1.4) + math.cos(t * 3.8 + seed) * 0.08 * t
        # Root flare at y=0
        flare = 1.48 if i == 0 else (1.14 if i == 1 else 1.0)
        rad = max(0.035, base_rad * flare * ((1.0 - t * 0.88) ** 0.82))
        trunk_pts.append((px, y, pz))
        trunk_rads.append(rad)

    mb.add_tube_along_path("PineBark", trunk_pts, trunk_rads, segs=10, uv_v_tile=5.0, cap_start=True, cap_end=True)

    # Helper to sample trunk center at normalized height t
    def trunk_at(t):
        idx_f = max(0.0, min(trunk_segs - 1.001, t * (trunk_segs - 1)))
        i0 = int(idx_f)
        frac = idx_f - i0
        p0, p1 = trunk_pts[i0], trunk_pts[i0 + 1]
        r0, r1 = trunk_rads[i0], trunk_rads[i0 + 1]
        return (
            p0[0] + (p1[0] - p0[0]) * frac,
            p0[1] + (p1[1] - p0[1]) * frac,
            p0[2] + (p1[2] - p0[2]) * frac,
        ), r0 + (r1 - r0) * frac

    # 2. A few bare broken lower deadwood twigs (classic dark forest pine silhouette!)
    for d in range(3):
        dt = rng.uniform(0.14, 0.24)
        tp, tr = trunk_at(dt)
        ang = rng.uniform(0, 2 * math.pi)
        blen = rng.uniform(0.7, 1.35)
        b_pts = [
            tp,
            (tp[0] + math.cos(ang) * blen * 0.5, tp[1] - 0.12, tp[2] + math.sin(ang) * blen * 0.5),
            (tp[0] + math.cos(ang) * blen, tp[1] - 0.34, tp[2] + math.sin(ang) * blen),
        ]
        mb.add_tube_along_path("PineBark", b_pts, [0.055, 0.035, 0.015], segs=5, cap_end=True)

    # 3. Irregular organic branch whorls from ~24% to 96% height
    # Lower branches wide & slightly drooping; upper branches shorter & angled upward
    n_whorls = 9 if dense_crown else 7
    for wi in range(n_whorls):
        wt = 0.25 + (wi / float(n_whorls - 1)) * 0.70
        tp, tr = trunk_at(wt)
        # Organic irregular width profile (NOT a rigid triangle!)
        crown_u = (wt - 0.25) / 0.70  # 0 at bottom of crown, 1 at top
        base_span = (2.85 if dense_crown else 2.45) * (height / 12.0)
        bough_len = base_span * ((1.0 - crown_u * 0.78) ** 0.75) * rng.uniform(0.84, 1.18)
        n_branches = 5 if crown_u < 0.55 else (4 if crown_u < 0.85 else 3)
        base_yaw = rng.uniform(0, 2 * math.pi)

        for bi in range(n_branches):
            yaw = base_yaw + (2.0 * math.pi * bi / n_branches) + rng.uniform(-0.34, 0.34)
            # Lower boughs droop slightly; upper boughs angle slightly upward
            pitch = -0.26 + crown_u * 0.52 + rng.uniform(-0.12, 0.12)
            dx = math.cos(yaw) * math.cos(pitch)
            dy = math.sin(pitch)
            dz = math.sin(yaw) * math.cos(pitch)
            bdir = v_norm((dx, dy, dz))
            origin = (tp[0] + math.cos(yaw) * tr * 0.65, tp[1] + rng.uniform(-0.22, 0.22), tp[2] + math.sin(yaw) * tr * 0.65)

            # Real 3D wooden branch core on lower/mid whorls
            if crown_u < 0.72:
                bl = bough_len * 0.68
                mid = v_add(origin, v_add(v_mul(bdir, bl * 0.5), (0.0, -0.08 * bl, 0.0)))
                end = v_add(origin, v_add(v_mul(bdir, bl), (0.0, -0.10 * bl, 0.0)))
                mb.add_tube_along_path("PineBark", [origin, mid, end], [0.055 * (1 - 0.4 * crown_u), 0.032, 0.014], segs=5, cap_end=True)

            # Primary bough frond card
            card_w = bough_len * rng.uniform(0.66, 0.86)
            add_curved_bough_card(
                mb, "PineNeedles", origin, bdir, (0.0, 1.0, 0.0),
                length=bough_len * rng.uniform(0.95, 1.15),
                width=card_w,
                arch_drop=0.22 * (1.0 - 0.5 * crown_u),
                roll=rng.uniform(-0.28, 0.28),
            )
            # Crossed angled secondary frond on same branch for rich 3D volume from below & side!
            add_curved_bough_card(
                mb, "PineNeedles",
                v_add(origin, v_mul(bdir, bough_len * 0.22)),
                v_norm(v_add(bdir, (0.0, 0.14, 0.0))),
                (0.0, 1.0, 0.0),
                length=bough_len * 0.82,
                width=card_w * 0.82,
                arch_drop=0.14,
                roll=rng.choice([-1, 1]) * rng.uniform(0.55, 0.88),
            )

    # 4. Organic tufted spire/crown top (crossed vertical-angled pine shoots)
    top_p, _ = trunk_at(0.96)
    for ti in range(4):
        yaw = ti * math.pi * 0.5 + rng.uniform(-0.2, 0.2)
        tdir = v_norm((math.cos(yaw) * 0.35, 0.94, math.sin(yaw) * 0.35))
        add_curved_bough_card(
            mb, "PineNeedles",
            (top_p[0], top_p[1] - 0.35, top_p[2]),
            tdir,
            (math.sin(yaw), 0.0, -math.cos(yaw)),
            length=1.45 * (height / 12.0),
            width=0.95 * (height / 12.0),
            arch_drop=0.05,
            roll=rng.uniform(-0.2, 0.2),
        )

    w.add_node("RealisticPineTree", mb)
    w.write(os.path.join(MOD_DIR, out_name))


# ===========================================================================
# 2. REALISTIC TACTICAL FLASHLIGHT (Smooth 32-seg, Knurled Grip, Reflector,
#    Glowing Lens & Volumetric Mist Beam Cone)
# ===========================================================================

def build_realistic_flashlight():
    w = GLBWriter()
    knurl_alb, knurl_nrm = gen_knurled_grip_textures(256)
    beam_png = gen_beam_gradient_png(64, 256)
    w.add_texture("knurl_alb", knurl_alb)
    w.add_texture("knurl_nrm", knurl_nrm)
    w.add_texture("beam_grad", beam_png)

    # Anodized matte tactical black aluminum
    w.add_material("FlashlightBody", (0.11, 0.12, 0.13, 1.0), metallic=0.84, roughness=0.34)
    w.add_material("FlashlightKnurl", (0.85, 0.85, 0.88, 1.0), metallic=0.62, roughness=0.58,
                   base_tex="knurl_alb", normal_tex="knurl_nrm", normal_scale=1.35)
    w.add_material("FlashlightRubber", (0.07, 0.07, 0.08, 1.0), metallic=0.05, roughness=0.88)
    w.add_material("FlashlightReflector", (0.94, 0.95, 0.98, 1.0), metallic=0.98, roughness=0.06, double_sided=True)
    w.add_material("FlashlightSwitchLED", (0.18, 0.88, 0.32, 1.0), metallic=0.1, roughness=0.25, emissive=(0.15, 0.85, 0.28))
    w.add_material("FlashlightLens", (1.0, 0.97, 0.88, 0.94), metallic=0.05, roughness=0.06,
                   emissive=(1.0, 0.95, 0.80), alpha_mode="BLEND")
    w.add_material("FlashlightBeam", (1.0, 0.96, 0.84, 1.0), metallic=0.0, roughness=1.0,
                   emissive=(0.95, 0.90, 0.72), base_tex="beam_grad", double_sided=True, alpha_mode="BLEND")

    body_mb = MeshBuilder()
    # Aligned along -Z (tail at +0.105m, grip centered around 0.0, front bezel at -0.145m)
    # 1. Tail cap + lanyard ridge (z = +0.105 .. +0.068)
    tail_prof = [
        (0.105, 0.0145),
        (0.102, 0.0175),
        (0.088, 0.0185),
        (0.084, 0.0170),
        (0.072, 0.0185),
        (0.068, 0.0168),
    ]
    body_mb.add_smooth_lathe_z("FlashlightBody", tail_prof, segs=32, cap_start=True, cap_end=False)
    # Rubberized tactical tail clicky button
    body_mb.add_smooth_lathe_z("FlashlightRubber", [(0.111, 0.0085), (0.109, 0.0105), (0.104, 0.0108)], segs=24, cap_start=True)

    # 2. Knurled grip barrel (z = +0.068 .. -0.055)
    knurl_prof = [
        (0.068, 0.0168),
        (0.064, 0.0174),
        (-0.050, 0.0174),
        (-0.055, 0.0168),
    ]
    body_mb.add_smooth_lathe_z("FlashlightKnurl", knurl_prof, segs=32, uv_v_scale=2.2)

    # 3. Switch collar + cooling fins + flared tactical head (z = -0.055 .. -0.140)
    head_prof = [
        (-0.055, 0.0168),
        (-0.060, 0.0195),  # switch collar
        (-0.080, 0.0195),
        (-0.084, 0.0178),  # cooling fin 1
        (-0.087, 0.0225),
        (-0.090, 0.0225),
        (-0.092, 0.0192),  # cooling fin 2
        (-0.095, 0.0245),
        (-0.098, 0.0245),
        (-0.100, 0.0212),  # cooling fin 3
        (-0.104, 0.0268),
        (-0.112, 0.0278),  # head barrel
        (-0.136, 0.0282),
        (-0.141, 0.0265),  # front bezel bevel
        (-0.141, 0.0235),  # bezel inner lip
        (-0.133, 0.0232),
    ]
    body_mb.add_smooth_lathe_z("FlashlightBody", head_prof, segs=32)

    # 6 Tactical crenelated strike bezel teeth around front rim
    for k in range(6):
        a = k * (2.0 * math.pi / 6.0)
        bx, by = math.cos(a) * 0.0252, math.sin(a) * 0.0252
        body_mb.add_box("FlashlightBody", (bx, by, -0.143), (0.0085, 0.0032, 0.0055), (0.0, 0.0, a + math.pi * 0.5))

    # Side power button housing & rubberized thumb switch (on top +Y so thumb rests naturally!)
    body_mb.add_box("FlashlightBody", (0.0, 0.0195, -0.070), (0.012, 0.005, 0.018))
    body_mb.add_box("FlashlightRubber", (0.0, 0.0225, -0.070), (0.0085, 0.0038, 0.012))
    body_mb.add_box("FlashlightSwitchLED", (0.0, 0.0246, -0.070), (0.003, 0.001, 0.003))

    # Pocket/belt clip along side
    body_mb.add_box("FlashlightBody", (0.0195, 0.0, 0.015), (0.0022, 0.007, 0.088))
    body_mb.add_box("FlashlightBody", (0.0175, 0.0, -0.028), (0.0055, 0.007, 0.008))

    # 4. Deep Parabolic Chrome Reflector Dish inside the head (z = -0.133 .. -0.106)
    refl_prof = [
        (-0.133, 0.0232),
        (-0.127, 0.0205),
        (-0.120, 0.0165),
        (-0.113, 0.0112),
        (-0.107, 0.0045),
    ]
    body_mb.add_smooth_lathe_z("FlashlightReflector", refl_prof, segs=32, flip=True, cap_end=True)

    # 5. Glowing Front Glass Lens + LED Emitter (separate node so fps_viewmodel.gd can dim/brighten cleanly)
    lens_mb = MeshBuilder()
    lens_mb.add_sphere("FlashlightLens", (0.0, 0.0, -0.108), (0.0042, 0.0042, 0.0030), rings=6, segs=12)
    lens_mb.add_smooth_lathe_z("FlashlightLens", [(-0.1355, 0.0230), (-0.1365, 0.0228)], segs=32, cap_end=True)

    # 6. Soft Volumetric Mist Beam Cone (separate node toggled ON/OFF with flashlight!)
    beam_mb = MeshBuilder()
    beam_prof = [
        (-0.142, 0.023),
        (-0.35, 0.085),
        (-0.85, 0.230),
        (-1.65, 0.460),
        (-2.60, 0.740),
    ]
    beam_mb.add_smooth_lathe_z("FlashlightBeam", beam_prof, segs=24, uv_v_scale=1.0)

    lens_node = w.add_node("FlashlightLensMesh", lens_mb)
    beam_node = w.add_node("FlashlightBeamCone", beam_mb)
    w.add_node("Flashlight", body_mb, children=[lens_node, beam_node])
    w.write(os.path.join(MOD_DIR, "flashlight.glb"))


# ===========================================================================
# 3. REALISTIC ANATOMICAL FPS ARMS & TACTICAL GLOVES (Poly Haven PBR!)
# ===========================================================================

def build_anatomical_arm_mesh(side=1):
    """
    Clean, smooth, anatomically proportioned tactical jacket sleeve + leather glove
    with rounded capsule phalanges (ZERO spiky claws, ZERO floating knuckle/watch bars).
    - side = +1 (Right arm): hand oriented palm-inward (-X) gripping vertical axe handle at (-0.022, -0.018, -0.140)
    - side = -1 (Left arm):  hand oriented palm-up/inward gripping cylindrical flashlight along -Z at (+0.010, -0.014, -0.130)
    """
    mb = MeshBuilder()
    segs = 20

    # 1. Smooth organically tapered forearm jacket sleeve (z = +0.38 .. +0.02)
    sleeve_rings = []
    z_steps = [
        (0.38, 0.064, 0.060, side * 0.032, -0.045),
        (0.28, 0.059, 0.055, side * 0.022, -0.036),
        (0.18, 0.054, 0.050, side * 0.012, -0.028),
        (0.08, 0.049, 0.045, side * 0.004, -0.022),
        (0.02, 0.045, 0.041, 0.0,          -0.020),
    ]
    for zi, (z, rx, ry, cx, cy) in enumerate(z_steps):
        ring = []
        for s in range(segs):
            a = 2.0 * math.pi * s / segs
            fold = 1.0 + 0.024 * math.sin(a * 4.0 + zi * 0.8)
            ring.append((cx + math.cos(a) * rx * fold, cy + math.sin(a) * ry * fold, z))
        sleeve_rings.append(ring)
    mb.add_lofted_rings("SleeveMaterial", sleeve_rings, closed_ring=True, uv_u_tile=2.0, uv_v_tile=2.0, cap_start=True)

    # 2. Snug jacket cuff transitioning seamlessly into leather glove wrist
    cuff_rings = []
    for z, rx, ry in [(0.026, 0.048, 0.044), (0.004, 0.049, 0.045), (-0.016, 0.042, 0.038)]:
        cuff_rings.append([(math.cos(2 * math.pi * s / segs) * rx, -0.020 + math.sin(2 * math.pi * s / segs) * ry, z) for s in range(segs)])
    mb.add_lofted_rings("CuffMaterial", cuff_rings, closed_ring=True, uv_u_tile=2.0, uv_v_tile=0.5)

    # 3. Glove gauntlet & sculpted palm tailored to each hand's real tool grip
    if side == 1:
        # RIGHT HAND: vertical axe grip (palm faces -X inward, back of hand faces +X outward)
        # Grip cylinder center: (-0.022, y, -0.140), radius ~0.019m
        palm_stations = [
            (-0.012, 0.038, 0.035,  0.000, -0.020),  # wrist
            (-0.045, 0.032, 0.038,  0.004, -0.020),  # heel of hand
            (-0.085, 0.024, 0.044,  0.012, -0.019),  # mid palm (outer side of axe shaft)
            (-0.122, 0.021, 0.044,  0.016, -0.018),  # knuckle ridge beside axe shaft
            (-0.138, 0.017, 0.039,  0.015, -0.018),  # base of fingers
        ]
        palm_rings = []
        for z, rx, ry, ox, oy in palm_stations:
            palm_rings.append([(ox + math.cos(2 * math.pi * s / segs) * rx, oy + math.sin(2 * math.pi * s / segs) * ry, z) for s in range(segs)])
        mb.add_lofted_rings("GloveMaterial", palm_rings, closed_ring=True, uv_u_tile=1.5, uv_v_tile=1.5, cap_start=True, cap_end=True)

        # 4 smooth rounded fingers wrapping horizontally around vertical axe shaft at (-0.022, y, -0.140)
        for fy, frad in [(0.014, 0.0098), (-0.006, 0.0102), (-0.026, 0.0096), (-0.045, 0.0086)]:
            p0 = (0.014, fy, -0.134)
            p1 = (0.002, fy, -0.163)   # front of shaft
            p2 = (-0.034, fy, -0.163)  # across front-left of shaft
            p3 = (-0.042, fy, -0.136)  # curling around inner side of shaft
            mb.add_capsule("GloveMaterial", p0, p1, frad, frad * 0.96, segs=10)
            mb.add_capsule("GloveMaterial", p1, p2, frad * 0.96, frad * 0.92, segs=10)
            mb.add_capsule("GloveMaterial", p2, p3, frad * 0.92, frad * 0.84, segs=10)

        # Thumb wrapping cleanly over top of index finger & shaft
        t0 = (-0.004, 0.016, -0.088)
        t1 = (-0.022, 0.028, -0.118)
        t2 = (-0.034, 0.025, -0.148)
        t3 = (-0.018, 0.018, -0.162)
        mb.add_capsule("GloveMaterial", t0, t1, 0.013, 0.0115, segs=10)
        mb.add_capsule("GloveMaterial", t1, t2, 0.0115, 0.0105, segs=10)
        mb.add_capsule("GloveMaterial", t2, t3, 0.0105, 0.0090, segs=10)

    else:
        # LEFT HAND: cradling & gripping horizontal cylindrical flashlight barrel along -Z
        # Flashlight barrel center: (+0.010, -0.014, z), radius = 0.0175m
        palm_stations = [
            (-0.012, 0.038, 0.035,  0.000, -0.020),  # wrist
            (-0.046, 0.036, 0.032, -0.005, -0.026),  # heel of palm under barrel
            (-0.082, 0.034, 0.026, -0.008, -0.034),  # mid palm cradling underside of barrel
            (-0.118, 0.031, 0.022, -0.006, -0.036),  # knuckle ridge under/outside barrel
            (-0.142, 0.025, 0.018, -0.002, -0.034),  # front palm edge
        ]
        palm_rings = []
        for z, rx, ry, ox, oy in palm_stations:
            palm_rings.append([(ox + math.cos(2 * math.pi * s / segs) * rx, oy + math.sin(2 * math.pi * s / segs) * ry, z) for s in range(segs)])
        mb.add_lofted_rings("GloveMaterial", palm_rings, closed_ring=True, uv_u_tile=1.5, uv_v_tile=1.5, cap_start=True, cap_end=True)

        # 4 smooth rounded fingers curling cleanly up & around the flashlight barrel (+0.010, -0.014, z)
        for fz, frad in [(-0.136, 0.0095), (-0.116, 0.0098), (-0.096, 0.0094), (-0.077, 0.0084)]:
            p0 = (-0.010, -0.034, fz)   # bottom-left of barrel
            p1 = ( 0.022, -0.033, fz)   # underside-right of barrel
            p2 = ( 0.033, -0.012, fz)   # right side of barrel
            p3 = ( 0.020,  0.008, fz)   # curling neatly onto top-right of barrel
            mb.add_capsule("GloveMaterial", p0, p1, frad, frad * 0.96, segs=10)
            mb.add_capsule("GloveMaterial", p1, p2, frad * 0.96, frad * 0.92, segs=10)
            mb.add_capsule("GloveMaterial", p2, p3, frad * 0.92, frad * 0.84, segs=10)

        # Thumb resting naturally along upper-left side of flashlight pointing toward switch
        t0 = (-0.018, -0.016, -0.072)
        t1 = (-0.016,  0.004, -0.104)
        t2 = (-0.006,  0.009, -0.136)
        mb.add_capsule("GloveMaterial", t0, t1, 0.013, 0.0115, segs=10)
        mb.add_capsule("GloveMaterial", t1, t2, 0.0115, 0.0095, segs=10)

    return mb


def build_realistic_fps_arms():
    w = GLBWriter()
    w.add_texture("sleeve_alb", load_tex_bytes("denim_fabric/albedo.jpg", 512))
    w.add_texture("sleeve_nrm", load_tex_bytes("denim_fabric/normal.jpg", 512))
    w.add_texture("sleeve_mr", make_glTF_mr_texture("denim_fabric/roughness.jpg", 0.0, 512))

    w.add_texture("glove_alb", load_tex_bytes("fabric_leather_02/albedo.jpg", 512))
    w.add_texture("glove_nrm", load_tex_bytes("fabric_leather_02/normal.jpg", 512))
    w.add_texture("glove_mr", make_glTF_mr_texture("fabric_leather_02/roughness.jpg", 0.04, 512))

    # Material names MUST stay "SleeveMaterial" & "GloveMaterial" for fps_viewmodel.gd class tinting!
    w.add_material("SleeveMaterial", (0.28, 0.34, 0.25, 1.0), metallic=0.0, roughness=0.90,
                   base_tex="sleeve_alb", normal_tex="sleeve_nrm", normal_scale=0.85, mr_tex="sleeve_mr")
    w.add_material("CuffMaterial", (0.14, 0.15, 0.14, 1.0), metallic=0.04, roughness=0.84,
                   normal_tex="sleeve_nrm", normal_scale=0.65)
    w.add_material("GloveMaterial", (0.24, 0.22, 0.20, 1.0), metallic=0.04, roughness=0.76,
                   base_tex="glove_alb", normal_tex="glove_nrm", normal_scale=0.95, mr_tex="glove_mr")

    r_socket = w.add_node("RightHandSocket", translation=(-0.022, -0.018, -0.140))
    l_socket = w.add_node("LeftHandSocket", translation=(0.010, -0.014, -0.130))
    r_arm = w.add_node("RightArmPivot", build_anatomical_arm_mesh(side=1), translation=(0.25, -0.22, -0.25), children=[r_socket])
    l_arm = w.add_node("LeftArmPivot", build_anatomical_arm_mesh(side=-1), translation=(-0.25, -0.22, -0.26), children=[l_socket])
    w.add_node("FPSArmsRoot", children=[r_arm, l_arm])
    w.write(os.path.join(MOD_DIR, "fps_arms.glb"))


# ===========================================================================
# 4. REALISTIC MATTE-WEATHERED AIRPLANE CRASH WRECKAGE (48-seg Thick Walls,
#    Oval Windows, Plush Airliner Seats, Clean Tail, Zero Light Leaks)
# ===========================================================================

def add_contoured_airline_seat(mb, x, y, z, yaw=0.0, tilt_x=0.0, tilt_z=0.0):
    """Plush, thick-cushioned commercial airliner seat with enclosed pedestal, bolsters & wide armrests."""
    def tp(lx, ly, lz):
        rx, ry, rz = rot_pt((lx, ly, lz), tilt_x, yaw, tilt_z)
        return (x + rx, y + ry, z + rz)

    # Sturdy enclosed aluminum under-seat pedestal & base frame (NOT thin dining-chair legs!)
    mb.add_box("SeatMetal", tp(0.0, 0.17, 0.04), (0.36, 0.34, 0.34), (tilt_x, yaw, tilt_z))
    mb.add_box("DarkMetal", tp(0.0, 0.34, 0.02), (0.48, 0.06, 0.48), (tilt_x, yaw, tilt_z))

    # Thick plush sculpted seat cushion (0.15m thick!)
    cush_rings = []
    for lz in (-0.24, -0.16, 0.00, 0.16, 0.24):
        sc = 0.86 if abs(lz) > 0.20 else 1.0
        ring = [tp(math.cos(2 * math.pi * s / 14) * 0.245 * sc, 0.43 + math.sin(2 * math.pi * s / 14) * 0.078 * sc, lz) for s in range(14)]
        cush_rings.append(ring)
    mb.add_lofted_rings("SeatFabric", cush_rings, closed_ring=True, cap_start=True, cap_end=True)

    # Thick contoured reclined backrest with bolster fullness (0.14m thick!)
    back_rings = []
    for t in (0.0, 0.20, 0.55, 0.85, 1.0):
        ly = 0.45 + t * 0.74
        lz = 0.19 + t * 0.11
        rx = 0.245 * (1.0 - 0.10 * (t ** 2))
        rz_t = 0.075 * (1.0 - 0.18 * t)
        ring = [tp(math.cos(2 * math.pi * s / 14) * rx, ly, lz + math.sin(2 * math.pi * s / 14) * rz_t) for s in range(14)]
        back_rings.append(ring)
    mb.add_lofted_rings("SeatFabric", back_rings, closed_ring=True, cap_start=True, cap_end=True)

    # Thick padded headrest & molded rear shell/tray table
    mb.add_box("CabinTrim", tp(0.0, 1.10, 0.28), (0.36, 0.20, 0.12), (tilt_x - 0.14, yaw, tilt_z))
    mb.add_box("CabinTrim", tp(0.0, 0.78, 0.31), (0.40, 0.30, 0.03), (tilt_x - 0.14, yaw, tilt_z))

    # Wide padded commercial airliner armrests + side shroud panels
    for sx in (-0.255, 0.255):
        mb.add_box("DarkMetal", tp(sx, 0.48, 0.04), (0.055, 0.24, 0.38), (tilt_x, yaw, tilt_z))
        mb.add_box("DarkMetal", tp(sx, 0.61, 0.02), (0.068, 0.055, 0.42), (tilt_x, yaw, tilt_z))


def add_oval_window(mb, side, hull_x, y, z):
    """Smooth 16-segment rounded oval airplane window frame + recessed dark tinted glass + interior trim."""
    segs = 16
    # Outer dark rubber/aluminum bezel extruded along X
    outer_r = []
    inner_r = []
    for dx in (-0.05, 0.03):
        ring = []
        for s in range(segs):
            a = 2.0 * math.pi * s / segs
            ring.append((hull_x + side * dx, y + math.sin(a) * 0.20, z + math.cos(a) * 0.14))
        outer_r.append(ring)
    mb.add_lofted_rings("DarkMetal", outer_r, closed_ring=True)

    # Recessed matte dark oval window glass pane
    gx = hull_x + side * 0.022
    gc = (gx, y, z)
    gpts = [(gx, y + math.sin(2 * math.pi * s / segs) * 0.165, z + math.cos(2 * math.pi * s / segs) * 0.112) for s in range(segs)]
    for s in range(segs):
        ns = (s + 1) % segs
        if side == 1:
            mb.add_tri("GlassDark", gc, gpts[s], gpts[ns])
        else:
            mb.add_tri("GlassDark", gc, gpts[ns], gpts[s])

    # Interior rounded cream window frame bezel
    ix = side * 1.73
    for dx in (-0.03, 0.03):
        ring = [(ix + dx, y + math.sin(2 * math.pi * s / segs) * 0.21, z + math.cos(2 * math.pi * s / segs) * 0.15) for s in range(segs)]
        inner_r.append(ring)
    mb.add_lofted_rings("CabinTrim", inner_r, closed_ring=True)


def add_aircraft_materials(w):
    w.add_texture("aircraft_alb", gen_aircraft_aluminum_pbr(512))
    w.add_texture("aircraft_nrm", load_tex_bytes("rusty_painted_metal/normal.jpg", 512))
    w.add_texture("rust_alb", load_tex_bytes("rust_coarse_01/albedo.jpg", 512))
    w.add_texture("rust_nrm", load_tex_bytes("rust_coarse_01/normal.jpg", 512))
    w.add_texture("fabric_alb", load_tex_bytes("denim_fabric/albedo.jpg", 512))
    w.add_texture("fabric_nrm", load_tex_bytes("denim_fabric/normal.jpg", 512))
    w.add_texture("carpet_alb", load_tex_bytes("dirty_carpet/albedo.jpg", 512))
    w.add_texture("carpet_nrm", load_tex_bytes("dirty_carpet/normal.jpg", 512))

    # Matte-weathered airline aluminum paint (high roughness 0.78-0.86 -> ZERO plastic gloss!)
    w.add_material("FuselageOuter", (0.86, 0.87, 0.88, 1.0), metallic=0.18, roughness=0.80,
                   base_tex="aircraft_alb", normal_tex="aircraft_nrm", normal_scale=0.65, double_sided=True)
    w.add_material("LiveryStripe", (0.18, 0.28, 0.42, 1.0), metallic=0.14, roughness=0.82,
                   base_tex="aircraft_alb", normal_tex="aircraft_nrm", normal_scale=0.55, double_sided=True)
    w.add_material("LiveryAccent", (0.48, 0.18, 0.15, 1.0), metallic=0.12, roughness=0.85, double_sided=True)
    w.add_material("CabinInner", (0.80, 0.78, 0.74, 1.0), metallic=0.04, roughness=0.86,
                   normal_tex="aircraft_nrm", normal_scale=0.25, double_sided=True)
    w.add_material("CabinFloor", (0.30, 0.32, 0.36, 1.0), metallic=0.0, roughness=0.94,
                   base_tex="carpet_alb", normal_tex="carpet_nrm", normal_scale=0.75)
    w.add_material("AisleStrip", (0.52, 0.50, 0.46, 1.0), metallic=0.04, roughness=0.86)
    w.add_material("CabinTrim", (0.82, 0.80, 0.76, 1.0), metallic=0.04, roughness=0.82)
    w.add_material("SeatFabric", (0.20, 0.30, 0.44, 1.0), metallic=0.0, roughness=0.92,
                   base_tex="fabric_alb", normal_tex="fabric_nrm", normal_scale=0.85)
    w.add_material("SeatMetal", (0.30, 0.32, 0.35, 1.0), metallic=0.45, roughness=0.68)
    w.add_material("DarkMetal", (0.14, 0.15, 0.17, 1.0), metallic=0.42, roughness=0.66)
    w.add_material("TornMetal", (0.56, 0.48, 0.44, 1.0), metallic=0.40, roughness=0.78,
                   base_tex="rust_alb", normal_tex="rust_nrm", normal_scale=1.0, double_sided=True)
    w.add_material("GlassDark", (0.06, 0.09, 0.12, 0.88), metallic=0.08, roughness=0.28, alpha_mode="BLEND")
    w.add_material("CockpitGlow", (0.88, 0.46, 0.16, 1.0), metallic=0.05, roughness=0.4, emissive=(0.45, 0.22, 0.06))
    # Subtle warm amber emergency strip (never neon pink/red!)
    w.add_material("EmergencyLight", (0.92, 0.62, 0.28, 1.0), metallic=0.05, roughness=0.4, emissive=(0.52, 0.28, 0.10))


def build_realistic_airplane_front():
    w = GLBWriter()
    add_aircraft_materials(w)
    mb = MeshBuilder()

    # Smooth 48-segment oval fuselage with thick 0.16m double wall
    segs = 48
    z_stations = [
        (-8.65, 0.08, -0.36),
        (-8.35, 0.42, -0.33),
        (-7.80, 0.86, -0.26),
        (-7.05, 1.32, -0.17),
        (-6.10, 1.66, -0.07),
        (-4.90, 1.90, 0.0),
        (-2.20, 1.93, 0.0),
        (1.00,  1.93, 0.0),
        (4.20,  1.93, 0.0),
        (6.75,  1.93, 0.0),
        (7.72,  1.90, 0.0),
    ]
    rng = random.Random(77)
    rings = []
    for si, (z, rad, y_off) in enumerate(z_stations):
        ring = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            px = math.cos(a) * rad * 1.02
            py = math.sin(a) * rad * 1.08 + y_off
            pz = z
            if si == len(z_stations) - 1:
                pz += math.sin(a * 5.0) * 0.26 + rng.uniform(-0.22, 0.28)
                px *= rng.uniform(0.97, 1.02)
            ring.append((px, py, pz))
        rings.append(ring)

    mb.add_lofted_rings("FuselageOuter", rings, closed_ring=True, uv_u_tile=4.0, uv_v_tile=5.0,
                        mat_in="CabinInner", wall_thick=0.16, mat_edge="TornMetal", cap_start=True)

    # Exposed structural aluminum fuselage ribs at the torn rear break
    for rz in (6.5, 7.15):
        rib_pts = [(math.cos(2 * math.pi * i / 36) * 1.78, math.sin(2 * math.pi * i / 36) * 1.88, rz) for i in range(36)]
        mb.add_tube_along_path("TornMetal", rib_pts + [rib_pts[0]], [0.042] * 37, segs=6)

    # Smooth nose radome cap
    mb.add_sphere("DarkMetal", (0.0, -0.36, -8.62), (0.22, 0.20, 0.28), rings=10, segs=18)

    # Subtle weathered airline livery cheatline stripe along both sides
    for side in (-1, 1):
        mb.add_box("LiveryStripe", (side * 1.96, 0.06, 1.2), (0.03, 0.28, 12.2))

    # True 16-segment rounded oval passenger windows (exterior bezel + dark oval glass + interior frame)
    for side in (-1, 1):
        for wz in [-3.4, -2.2, -1.0, 0.2, 1.4, 2.6, 3.8, 5.0, 6.2]:
            add_oval_window(mb, side, side * 1.92, 0.38, wz)

    # Cockpit windshield panes
    for side in (-1, 1):
        mb.add_box("DarkMetal", (side * 0.65, 0.55, -6.35), (0.85, 0.52, 0.12), (0.28, side * 0.45, 0.0))
        mb.add_box("GlassDark", (side * 0.66, 0.55, -6.38), (0.74, 0.40, 0.06), (0.28, side * 0.45, 0.0))

    # Walkable Cabin Floor & Aisle Runner
    mb.add_box("CabinFloor", (0.0, -0.82, 0.35), (3.30, 0.14, 14.3), uv_tile=0.5)
    mb.add_box("AisleStrip", (0.0, -0.74, 1.5), (0.86, 0.02, 11.8), uv_tile=0.5)

    # Cockpit Bulkhead (open doorway, zero clipping into row 1 seats!)
    mb.add_box("CabinTrim", (-1.12, 0.30, -4.60), (1.12, 2.20, 0.12))
    mb.add_box("CabinTrim", (1.12, 0.30, -4.60), (1.12, 2.20, 0.12))
    mb.add_box("CabinTrim", (0.0, 1.38, -4.60), (1.12, 0.45, 0.12))

    # Cockpit Console, Glareshield, Dual Yokes & Pilot Seats
    mb.add_box("DarkMetal", (0.0, -0.05, -6.35), (2.20, 0.85, 0.70))
    mb.add_box("CockpitGlow", (-0.52, 0.12, -5.98), (0.65, 0.32, 0.04), (-0.25, 0.0, 0.0))
    mb.add_box("CockpitGlow", (0.52, 0.12, -5.98), (0.65, 0.32, 0.04), (-0.25, 0.0, 0.0))
    mb.add_box("DarkMetal", (0.0, -0.25, -5.75), (0.35, 0.65, 0.90))
    for sx in (-0.58, 0.58):
        mb.add_tube_along_path("DarkMetal", [(sx, -0.70, -5.85), (sx, -0.15, -5.75)], [0.03, 0.025], segs=8)
        mb.add_tube_along_path("DarkMetal", [(sx - 0.14, -0.10, -5.74), (sx, -0.16, -5.75), (sx + 0.14, -0.10, -5.74)], [0.022, 0.024, 0.022], segs=8, cap_start=True, cap_end=True)
    add_contoured_airline_seat(mb, -0.62, -0.74, -5.35)
    add_contoured_airline_seat(mb, 0.62, -0.74, -5.35)

    # Overhead Luggage Bins mounted cleanly high above seats (ZERO hanging clipping doors!)
    for side in (-1, 1):
        mb.add_box("CabinTrim", (side * 1.16, 1.36, 1.2), (0.68, 0.36, 11.4), (0.0, 0.0, side * 0.18))
    mb.add_box("CabinTrim", (0.0, 1.72, 1.2), (1.06, 0.08, 11.4))
    for ez in [-3.0, 0.0, 3.0, 6.0]:
        mb.add_box("EmergencyLight", (0.0, 1.66, ez), (0.14, 0.03, 0.50))

    # 7 Rows of Plush Commercial Airliner Seats (aligned cleanly, ZERO seat-into-seat clipping!)
    for ri, sz in enumerate([-3.3, -1.9, -0.5, 0.9, 2.3, 3.7, 5.1]):
        add_contoured_airline_seat(mb, -1.28, -0.74, sz)
        add_contoured_airline_seat(mb, -0.74, -0.74, sz)
        if ri != 6:
            add_contoured_airline_seat(mb, 0.74, -0.74, sz)
            add_contoured_airline_seat(mb, 1.28, -0.74, sz)

    # Torn Wing Root Stubs with exposed wing spars
    for side in (-1, 1):
        mb.add_box("FuselageOuter", (side * 2.45, -0.55, 1.8), (1.5, 0.42, 3.2), (0.0, side * 0.18, side * 0.08))
        mb.add_box("TornMetal", (side * 3.15, -0.55, 1.8), (0.20, 0.38, 2.8), (0.0, side * 0.18, side * 0.08))
        for sp_z in (1.0, 2.5):
            mb.add_tube_along_path("TornMetal", [(side * 2.9, -0.55, sp_z), (side * 3.65, -0.62, sp_z + 0.15)], [0.06, 0.04], segs=6, cap_end=True)

    # Collapsed nose landing gear
    mb.add_tube_along_path("DarkMetal", [(0.0, -1.30, -6.0), (0.0, -2.05, -5.5)], [0.10, 0.09], segs=12)
    for wx in (-0.22, 0.22):
        mb.add_tube_along_path("DarkMetal", [(wx - 0.08, -2.08, -5.5), (wx + 0.08, -2.08, -5.5)], [0.32, 0.32], segs=18, cap_start=True, cap_end=True)

    w.add_node("AirplaneWreckFront", mb)
    w.write(os.path.join(MOD_DIR, "airplane_wreck_front.glb"))


def build_realistic_airplane_tail():
    w = GLBWriter()
    add_aircraft_materials(w)
    mb = MeshBuilder()

    segs = 48
    z_stations = [
        (-4.8, 1.88, 0.0),
        (-3.2, 1.90, 0.0),
        (-1.0, 1.82, 0.08),
        (1.5,  1.48, 0.28),
        (4.0,  0.96, 0.52),
        (6.2,  0.34, 0.72),
        (6.8,  0.14, 0.76),
    ]
    rng = random.Random(88)
    rings = []
    for si, (z, rad, y_off) in enumerate(z_stations):
        ring = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            px = math.cos(a) * rad * 1.02
            py = math.sin(a) * rad * 1.08 + y_off
            pz = z + (math.sin(a * 5.0) * 0.22 + rng.uniform(-0.20, 0.24) if si == 0 else 0.0)
            ring.append((px, py, pz))
        rings.append(ring)

    mb.add_lofted_rings("FuselageOuter", rings, closed_ring=True, uv_u_tile=4.0, uv_v_tile=4.0,
                        mat_in="CabinInner", wall_thick=0.16, mat_edge="TornMetal", cap_end=True)
    mb.add_box("CabinFloor", (0.0, -0.82, -2.5), (3.1, 0.14, 4.8), uv_tile=0.5)
    mb.add_box("CabinTrim", (0.0, 0.30, -0.2), (3.0, 2.2, 0.14))
    for sz in [-3.4, -2.0]:
        add_contoured_airline_seat(mb, -1.15, -0.74, sz)
        add_contoured_airline_seat(mb, 1.15, -0.74, sz)

    # Clean matte swept airfoil Vertical Tail Fin (removed protruding pink/red box!)
    fin_airfoil = [(-0.5, 0.0), (-0.32, 0.45), (0.0, 0.52), (0.35, 0.28), (0.5, 0.0), (0.35, -0.28), (0.0, -0.52), (-0.32, -0.45)]
    fin_stations = [
        (1.30, 2.75, 4.9, 0.34),
        (3.50, 3.85, 3.4, 0.24),
        (5.75, 4.75, 2.1, 0.14),
    ]
    fin_rings = []
    for fy, fz, chord, thick in fin_stations:
        fin_rings.append([(ay * thick, fy, fz + ax * chord) for ax, ay in fin_airfoil])
    mb.add_lofted_rings("LiveryStripe", fin_rings, closed_ring=True, uv_u_tile=2.0, uv_v_tile=2.0, cap_end=True)

    # Smooth airfoil Horizontal Stabilizers
    for side in (-1, 1):
        h_rings = []
        for hx, hz, hc, ht in [(0.45 * side, 4.0, 1.85, 0.20), (2.6 * side, 4.65, 1.35, 0.14), (4.8 * side, 5.25, 0.85, 0.09)]:
            h_rings.append([(hx, 0.85 + ay * ht + abs(hx) * 0.06, hz + ax * hc) for ax, ay in fin_airfoil])
        mb.add_lofted_rings("FuselageOuter", h_rings, closed_ring=True, cap_start=True, cap_end=True)

    w.add_node("AirplaneWreckTail", mb)
    w.write(os.path.join(MOD_DIR, "airplane_wreck_tail.glb"))


def build_realistic_airplane_wing():
    w = GLBWriter()
    add_aircraft_materials(w)
    mb = MeshBuilder()

    # Smooth 16-point NACA-like swept airfoil wing
    airfoil = [
        (-0.50, 0.00), (-0.42, 0.28), (-0.28, 0.48), (-0.10, 0.56), (0.12, 0.50),
        (0.32, 0.32), (0.46, 0.12), (0.50, 0.00), (0.44, -0.09), (0.26, -0.18),
        (0.05, -0.26), (-0.18, -0.27), (-0.36, -0.20), (-0.46, -0.10),
    ]
    stations = [
        (0.0, 0.0, 3.45, 0.50),
        (3.5, 0.9, 2.75, 0.38),
        (7.5, 2.1, 1.95, 0.25),
        (11.5, 3.4, 1.15, 0.15),
    ]
    rings = []
    for x, z_sw, chord, thick in stations:
        rings.append([(x, ay * thick, z_sw + ax * chord) for ax, ay in airfoil])
    mb.add_lofted_rings("FuselageOuter", rings, closed_ring=True, uv_u_tile=3.0, uv_v_tile=4.0, cap_start=True, cap_end=True)

    # Torn root spar ribs
    mb.add_box("TornMetal", (0.0, 0.05, 0.0), (0.24, 0.44, 3.2))
    for sz in (-0.9, 0.0, 0.9):
        mb.add_tube_along_path("TornMetal", [(0.0, 0.02, sz), (-0.75, -0.06, sz + 0.12)], [0.06, 0.035], segs=6, cap_end=True)

    # Swept blended winglet
    mb.add_box("LiveryStripe", (11.65, 0.65, 3.6), (0.12, 1.35, 0.95), (0.22, 0.0, -0.25))

    # Aerodynamic Pylon + High-Bypass Sculpted Turbofan Jet Engine (32 segments!)
    mb.add_box("DarkMetal", (3.6, -0.45, 0.3), (0.34, 0.72, 2.15))
    # Outer sculpted nacelle cowling shifted to (3.6, -1.05, -0.3)
    nacelle_prof = [
        (-1.62, 0.70),  # curved intake lip
        (-1.55, 0.79),
        (-1.25, 0.86),
        (-0.30, 0.88),
        (0.65,  0.82),
        (1.15,  0.72),  # exhaust nozzle
        (1.12,  0.60),  # inner nozzle wall
        (-1.45, 0.66),  # inner intake barrel
        (-1.62, 0.70),
    ]
    n_rings = []
    for nz, nr in nacelle_prof:
        n_rings.append([(3.6 + math.cos(2 * math.pi * s / 32) * nr, -1.05 + math.sin(2 * math.pi * s / 32) * nr, -0.3 + nz) for s in range(32)])
    mb.add_lofted_rings("FuselageOuter", n_rings, closed_ring=True, uv_u_tile=3.0, uv_v_tile=2.0)

    # Core exhaust cone + front turbofan spinner + 16 fan blades
    mb.add_tube_along_path("DarkMetal", [(3.6, -1.05, 0.4), (3.6, -1.05, 1.48)], [0.42, 0.12], segs=20, cap_end=True)
    mb.add_tube_along_path("DarkMetal", [(3.6, -1.05, -1.10), (3.6, -1.05, -1.58)], [0.24, 0.03], segs=16, cap_start=True, cap_end=True)
    for bi in range(16):
        a = 2.0 * math.pi * bi / 16
        bx, by = 3.6 + math.cos(a) * 0.42, -1.05 + math.sin(a) * 0.42
        mb.add_box("SeatMetal", (bx, by, -1.18), (0.44, 0.025, 0.14), (0.38, 0.0, a))

    w.add_node("AirplaneWingDetached", mb)
    w.write(os.path.join(MOD_DIR, "airplane_wing_detached.glb"))


def main():
    os.makedirs(MOD_DIR, exist_ok=True)
    print("\n=== Building Realistic Conifer Pine Trees (The Forest Alpha-Scissor PBR) ===")
    build_realistic_pine_tree("pine_tree.glb", height=12.6, base_rad=0.38, seed=101, tint_shift=(0, 0, 0), dense_crown=True)
    build_realistic_pine_tree("pine_tree_alt.glb", height=10.2, base_rad=0.32, seed=207, tint_shift=(-4, 6, -2), dense_crown=False)

    print("\n=== Building Realistic Tactical Flashlight & Anatomical FPS Arms ===")
    build_realistic_flashlight()
    build_realistic_fps_arms()

    print("\n=== Building Realistic 48-Seg Thick-Wall Airplane Crash Wreckage ===")
    build_realistic_airplane_front()
    build_realistic_airplane_tail()
    build_realistic_airplane_wing()
    print("\nAll realistic PBR GLB models built successfully!")


if __name__ == "__main__":
    main()
