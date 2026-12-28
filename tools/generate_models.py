#!/usr/bin/env python3
"""
Procedural glTF 2.0 (.glb) 3D Asset Generator for Forest Survival Co-op.
Generates detailed, multi-material, PBR-textured binary .glb models in assets/models/.
Standard: 1 unit = 1 meter, Right-Handed Y-Up, -Z Forward (Godot 4 standard).
Zero external dependencies (pure Python stdlib).
"""

import json
import math
import os
import random
import struct
import zlib

OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "models")


# ---------------------------------------------------------------------------
# Minimal PNG Encoder for embedded PBR textures
# ---------------------------------------------------------------------------

def make_png(width, height, rgb_bytes):
    """Encode RGB (3 bytes/px) into a valid PNG byte string."""
    def chunk(ctype, data):
        c = ctype + data
        return struct.pack(">I", len(data)) + c + struct.pack(">I", zlib.crc32(c) & 0xFFFFFFFF)

    raw = bytearray()
    stride = width * 3
    for y in range(height):
        raw.append(0)  # filter none
        raw.extend(rgb_bytes[y * stride:(y + 1) * stride])

    sig = b"\x89PNG\r\n\x1a\n"
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    idat = zlib.compress(bytes(raw), 6)
    return sig + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


def gen_texture_metal_aircraft(w=128, h=128):
    """Brushed weathered aircraft aluminum with panel seams, rivets, and scorch streaks."""
    rng = random.Random(101)
    buf = bytearray(w * h * 3)
    for y in range(h):
        for x in range(w):
            # Base weathered off-white/silver aircraft skin
            base = 198 + rng.randint(-6, 6)
            # Horizontal panel seam
            if y % 32 == 0 or x % 64 == 0:
                base -= 45
            # Rivets near seams
            elif (y % 32 == 3 or y % 32 == 29) and (x % 8 == 4):
                base -= 28
            # Subtle grime / scorch patches
            scorch = math.sin(x * 0.07) * math.cos(y * 0.09)
            if scorch > 0.55:
                base -= int((scorch - 0.55) * 90)
            r = max(30, min(255, base))
            g = max(30, min(255, base - 2))
            b = max(30, min(255, base - 5))
            idx = (y * w + x) * 3
            buf[idx:idx + 3] = bytes((r, g, b))
    return make_png(w, h, buf)


def gen_texture_wood(w=128, h=128, tint=(115, 78, 48)):
    """Organic wood grain texture."""
    rng = random.Random(202)
    buf = bytearray(w * h * 3)
    for y in range(h):
        for x in range(w):
            grain = math.sin(x * 0.35 + math.sin(y * 0.08) * 3.0) * 14
            plank = -25 if (x % 32 == 0) else 0
            noise = rng.randint(-5, 5)
            d = int(grain + plank + noise)
            idx = (y * w + x) * 3
            buf[idx] = max(15, min(255, tint[0] + d))
            buf[idx + 1] = max(15, min(255, tint[1] + int(d * 0.8)))
            buf[idx + 2] = max(15, min(255, tint[2] + int(d * 0.6)))
    return make_png(w, h, buf)


def gen_texture_bark(w=64, h=64):
    """Deep pine bark texture."""
    rng = random.Random(303)
    buf = bytearray(w * h * 3)
    for y in range(h):
        for x in range(w):
            ridge = math.sin(x * 0.7 + math.sin(y * 0.2) * 1.5) * 18
            n = rng.randint(-8, 8)
            r = max(15, min(255, int(68 + ridge + n)))
            g = max(12, min(255, int(48 + ridge * 0.7 + n)))
            b = max(10, min(255, int(34 + ridge * 0.5 + n)))
            idx = (y * w + x) * 3
            buf[idx:idx + 3] = bytes((r, g, b))
    return make_png(w, h, buf)


def gen_texture_fabric(w=64, h=64, tint=(64, 76, 62)):
    """Woven tactical fabric texture."""
    rng = random.Random(404)
    buf = bytearray(w * h * 3)
    for y in range(h):
        for x in range(w):
            weave = 8 if ((x + y) % 2 == 0) else -8
            n = rng.randint(-4, 4)
            idx = (y * w + x) * 3
            buf[idx] = max(10, min(255, tint[0] + weave + n))
            buf[idx + 1] = max(10, min(255, tint[1] + weave + n))
            buf[idx + 2] = max(10, min(255, tint[2] + weave + n))
    return make_png(w, h, buf)


def gen_texture_concrete(w=64, h=64):
    """Weathered concrete texture."""
    rng = random.Random(505)
    buf = bytearray(w * h * 3)
    for y in range(h):
        for x in range(w):
            n = rng.randint(-12, 12)
            stain = int(math.sin(x * 0.15) * math.cos(y * 0.12) * 10)
            v = max(40, min(210, 126 + n + stain))
            idx = (y * w + x) * 3
            buf[idx:idx + 3] = bytes((v, v, max(35, v - 4)))
    return make_png(w, h, buf)


# ---------------------------------------------------------------------------
# Vector & Mesh Helpers
# ---------------------------------------------------------------------------

def v_sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def v_cross(a, b):
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def v_norm(v):
    l = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
    if l < 1e-8:
        return (0.0, 1.0, 0.0)
    return (v[0] / l, v[1] / l, v[2] / l)


def rot_point(p, rx=0.0, ry=0.0, rz=0.0):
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


class MeshBuilder:
    """Builds indexed triangle geometry grouped by material name."""
    def __init__(self):
        self.primitives = {}  # mat_name -> {"pos": [], "norm": [], "uv": [], "idx": []}

    def _prim(self, mat):
        if mat not in self.primitives:
            self.primitives[mat] = {"pos": [], "norm": [], "uv": [], "idx": []}
        return self.primitives[mat]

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

    def add_quad(self, mat, p0, p1, p2, p3, uv_scale=(1.0, 1.0), double_sided=False):
        u, v = uv_scale
        self.add_tri(mat, p0, p1, p2, (0, 0), (u, 0), (u, v))
        self.add_tri(mat, p0, p2, p3, (0, 0), (u, v), (0, v))
        if double_sided:
            self.add_tri(mat, p0, p2, p1, (0, 0), (u, v), (u, 0))
            self.add_tri(mat, p0, p3, p2, (0, 0), (0, v), (u, v))

    def add_box(self, mat, center, size, rot=(0.0, 0.0, 0.0), uv_tile=1.0):
        cx, cy, cz = center
        hx, hy, hz = size[0] * 0.5, size[1] * 0.5, size[2] * 0.5
        rx, ry, rz = rot
        corners = [
            (-hx, -hy, -hz), (hx, -hy, -hz), (hx, hy, -hz), (-hx, hy, -hz),
            (-hx, -hy, hz),  (hx, -hy, hz),  (hx, hy, hz),  (-hx, hy, hz),
        ]
        pts = []
        for c in corners:
            r = rot_point(c, rx, ry, rz)
            pts.append((r[0] + cx, r[1] + cy, r[2] + cz))
        # Faces with outward CCW winding
        faces = [
            (4, 5, 6, 7, size[0], size[1]),  # +Z
            (1, 0, 3, 2, size[0], size[1]),  # -Z
            (5, 1, 2, 6, size[2], size[1]),  # +X
            (0, 4, 7, 3, size[2], size[1]),  # -X
            (7, 6, 2, 3, size[0], size[2]),  # +Y
            (0, 1, 5, 4, size[0], size[2]),  # -Y
        ]
        for a, b, c, d, w, h in faces:
            self.add_quad(mat, pts[a], pts[b], pts[c], pts[d], (w * uv_tile, h * uv_tile))

    def add_cylinder(self, mat, center, r_bot, r_top, height, segs=16, rot=(0.0, 0.0, 0.0), cap_bot=True, cap_top=True):
        cx, cy, cz = center
        rx, ry, rz = rot
        hh = height * 0.5

        def xform(p):
            r = rot_point(p, rx, ry, rz)
            return (r[0] + cx, r[1] + cy, r[2] + cz)

        bot_ring = []
        top_ring = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            ca, sa = math.cos(a), math.sin(a)
            bot_ring.append(xform((r_bot * ca, -hh, r_bot * sa)))
            top_ring.append(xform((r_top * ca, hh, r_top * sa)))

        for i in range(segs):
            ni = (i + 1) % segs
            u0 = i / segs
            u1 = (i + 1) / segs
            # Outward winding (counter-clockwise when looking from outside)
            self.add_tri(mat, bot_ring[i], top_ring[i], top_ring[ni], (u0, 0), (u0, 1), (u1, 1))
            self.add_tri(mat, bot_ring[i], top_ring[ni], bot_ring[ni], (u0, 0), (u1, 1), (u1, 0))

        if cap_top and r_top > 1e-5:
            tc = xform((0.0, hh, 0.0))
            for i in range(segs):
                ni = (i + 1) % segs
                self.add_tri(mat, tc, top_ring[ni], top_ring[i], (0.5, 0.5), (1, 0.5), (0.5, 1))
        if cap_bot and r_bot > 1e-5:
            bc = xform((0.0, -hh, 0.0))
            for i in range(segs):
                ni = (i + 1) % segs
                self.add_tri(mat, bc, bot_ring[i], bot_ring[ni], (0.5, 0.5), (0.5, 1), (1, 0.5))

    def add_sphere(self, mat, center, radius, rings=8, segs=12, perturb=0.0, seed=0):
        rng = random.Random(seed)
        cx, cy, cz = center
        if isinstance(radius, (int, float)):
            rx, ry, rz = radius, radius, radius
        else:
            rx, ry, rz = radius

        grid = []
        for r in range(rings + 1):
            phi = math.pi * r / rings
            row = []
            for s in range(segs):
                theta = 2.0 * math.pi * s / segs
                px = math.sin(phi) * math.cos(theta)
                py = math.cos(phi)
                pz = math.sin(phi) * math.sin(theta)
                scale = 1.0
                if perturb > 0.0 and 0 < r < rings:
                    scale = 1.0 + rng.uniform(-perturb, perturb)
                row.append((cx + px * rx * scale, cy + py * ry * scale, cz + pz * rz * scale))
            grid.append(row)

        for r in range(rings):
            for s in range(segs):
                ns = (s + 1) % segs
                p00 = grid[r][s]
                p01 = grid[r][ns]
                p10 = grid[r + 1][s]
                p11 = grid[r + 1][ns]
                if r > 0:
                    self.add_tri(mat, p00, p01, p10)
                if r < rings - 1:
                    self.add_tri(mat, p01, p11, p10)

    def add_lofted_tube(self, mat_out, mat_in, rings_pts, closed_ring=True, wall_thick=0.0, mat_edge=None):
        """
        Loft a series of cross-section rings (list of list of (x,y,z)).
        If wall_thick > 0, also generates an inner shell and connects front/back rims.
        """
        n_rings = len(rings_pts)
        n_pts = len(rings_pts[0])
        for r in range(n_rings - 1):
            ring_a = rings_pts[r]
            ring_b = rings_pts[r + 1]
            limit = n_pts if closed_ring else n_pts - 1
            for i in range(limit):
                ni = (i + 1) % n_pts
                u0, u1 = i / n_pts, (i + 1) / n_pts
                v0, v1 = r / max(1, n_rings - 1), (r + 1) / max(1, n_rings - 1)
                self.add_tri(mat_out, ring_a[i], ring_b[i], ring_b[ni], (u0, v0), (u0, v1), (u1, v1))
                self.add_tri(mat_out, ring_a[i], ring_b[ni], ring_a[ni], (u0, v0), (u1, v1), (u1, v0))
                if mat_in is not None:
                    # Inner face (reversed winding, optionally inset by wall_thick toward ring center)
                    if wall_thick > 0.0:
                        ca = (
                            sum(p[0] for p in ring_a) / n_pts,
                            sum(p[1] for p in ring_a) / n_pts,
                            sum(p[2] for p in ring_a) / n_pts,
                        )
                        cb = (
                            sum(p[0] for p in ring_b) / n_pts,
                            sum(p[1] for p in ring_b) / n_pts,
                            sum(p[2] for p in ring_b) / n_pts,
                        )
                        def inset(p, c):
                            d = v_norm(v_sub(c, p))
                            return (p[0] + d[0] * wall_thick, p[1] + d[1] * wall_thick, p[2] + d[2] * wall_thick)
                        ia0 = inset(ring_a[i], ca)
                        ia1 = inset(ring_a[ni], ca)
                        ib0 = inset(ring_b[i], cb)
                        ib1 = inset(ring_b[ni], cb)
                    else:
                        ia0, ia1, ib0, ib1 = ring_a[i], ring_a[ni], ring_b[i], ring_b[ni]
                    self.add_tri(mat_in, ia0, ib1, ib0, (u0, v0), (u1, v1), (u0, v1))
                    self.add_tri(mat_in, ia0, ia1, ib1, (u0, v0), (u1, v0), (u1, v1))

        if mat_edge and wall_thick > 0.0 and n_rings >= 2:
            # Cap the last ring rim (jagged broken edge)
            ring_last = rings_pts[-1]
            c_last = (
                sum(p[0] for p in ring_last) / n_pts,
                sum(p[1] for p in ring_last) / n_pts,
                sum(p[2] for p in ring_last) / n_pts,
            )
            limit = n_pts if closed_ring else n_pts - 1
            for i in range(limit):
                ni = (i + 1) % n_pts
                d0 = v_norm(v_sub(c_last, ring_last[i]))
                d1 = v_norm(v_sub(c_last, ring_last[ni]))
                in0 = (ring_last[i][0] + d0[0] * wall_thick, ring_last[i][1] + d0[1] * wall_thick, ring_last[i][2] + d0[2] * wall_thick)
                in1 = (ring_last[ni][0] + d1[0] * wall_thick, ring_last[ni][1] + d1[1] * wall_thick, ring_last[ni][2] + d1[2] * wall_thick)
                self.add_quad(mat_edge, ring_last[i], in0, in1, ring_last[ni])


# ---------------------------------------------------------------------------
# glTF 2.0 (.glb) Writer
# ---------------------------------------------------------------------------

class GLBWriter:
    """Writes a multi-node, multi-material glTF 2.0 binary (.glb) file."""
    def __init__(self):
        self.materials = {}   # name -> dict
        self.textures = {}    # tex_name -> png_bytes
        self.nodes = []       # list of dicts: name, mesh_builder, translation, rotation, scale, children

    def add_texture(self, name, png_bytes):
        self.textures[name] = png_bytes

    def add_material(self, name, color=(0.8, 0.8, 0.8, 1.0), metallic=0.0, roughness=0.7,
                     emissive=(0.0, 0.0, 0.0), texture=None, double_sided=False, alpha_mode="OPAQUE"):
        self.materials[name] = {
            "color": color,
            "metallic": metallic,
            "roughness": roughness,
            "emissive": emissive,
            "texture": texture,
            "double_sided": double_sided,
            "alpha_mode": alpha_mode,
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

        def add_buffer_view(data_bytes, target=None):
            align4()
            offset = len(bin_data)
            bin_data.extend(data_bytes)
            bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(data_bytes)}
            if target is not None:
                bv["target"] = target
            idx = len(buffer_views)
            buffer_views.append(bv)
            return idx

        # 1. Embed PNG textures
        tex_name_to_idx = {}
        for tname, png_bytes in self.textures.items():
            bv_idx = add_buffer_view(png_bytes)
            img_idx = len(images)
            images.append({"bufferView": bv_idx, "mimeType": "image/png"})
            tex_idx = len(textures)
            textures.append({"source": img_idx})
            tex_name_to_idx[tname] = tex_idx

        # 2. Materials
        mat_name_to_idx = {}
        for mname, m in self.materials.items():
            pbr = {
                "baseColorFactor": list(m["color"]),
                "metallicFactor": m["metallic"],
                "roughnessFactor": m["roughness"],
            }
            if m["texture"] and m["texture"] in tex_name_to_idx:
                pbr["baseColorTexture"] = {"index": tex_name_to_idx[m["texture"]]}
            mat_def = {"name": mname, "pbrMetallicRoughness": pbr}
            if any(c > 0.0 for c in m["emissive"]):
                mat_def["emissiveFactor"] = list(m["emissive"])
            if m["double_sided"]:
                mat_def["doubleSided"] = True
            if m["alpha_mode"] != "OPAQUE":
                mat_def["alphaMode"] = m["alpha_mode"]
            mat_name_to_idx[mname] = len(materials_json)
            materials_json.append(mat_def)

        # 3. Nodes & Meshes
        child_set = set()
        for n in self.nodes:
            for c in n["children"]:
                child_set.add(c)

        for n in self.nodes:
            nd = {"name": n["name"]}
            if any(abs(v) > 1e-6 for v in n["translation"]):
                nd["translation"] = list(n["translation"])
            if n["children"]:
                nd["children"] = list(n["children"])

            mb = n["mesh_builder"]
            if mb is not None and mb.primitives:
                gltf_prims = []
                for mname, pr in mb.primitives.items():
                    if not pr["pos"]:
                        continue
                    # Positions
                    pos_bytes = bytearray()
                    min_p = [1e9, 1e9, 1e9]
                    max_p = [-1e9, -1e9, -1e9]
                    for p in pr["pos"]:
                        pos_bytes.extend(struct.pack("<fff", p[0], p[1], p[2]))
                        for k in range(3):
                            if p[k] < min_p[k]:
                                min_p[k] = p[k]
                            if p[k] > max_p[k]:
                                max_p[k] = p[k]
                    bv_pos = add_buffer_view(pos_bytes, 34962)
                    acc_pos = len(accessors)
                    accessors.append({
                        "bufferView": bv_pos,
                        "componentType": 5126,
                        "count": len(pr["pos"]),
                        "type": "VEC3",
                        "min": min_p,
                        "max": max_p,
                    })

                    # Normals
                    norm_bytes = bytearray()
                    for nm in pr["norm"]:
                        norm_bytes.extend(struct.pack("<fff", nm[0], nm[1], nm[2]))
                    bv_norm = add_buffer_view(norm_bytes, 34962)
                    acc_norm = len(accessors)
                    accessors.append({
                        "bufferView": bv_norm,
                        "componentType": 5126,
                        "count": len(pr["norm"]),
                        "type": "VEC3",
                    })

                    # UVs
                    uv_bytes = bytearray()
                    for uv in pr["uv"]:
                        uv_bytes.extend(struct.pack("<ff", uv[0], uv[1]))
                    bv_uv = add_buffer_view(uv_bytes, 34962)
                    acc_uv = len(accessors)
                    accessors.append({
                        "bufferView": bv_uv,
                        "componentType": 5126,
                        "count": len(pr["uv"]),
                        "type": "VEC2",
                    })

                    # Indices (uint32)
                    idx_bytes = bytearray()
                    for iv in pr["idx"]:
                        idx_bytes.extend(struct.pack("<I", iv))
                    bv_idx = add_buffer_view(idx_bytes, 34963)
                    acc_idx = len(accessors)
                    accessors.append({
                        "bufferView": bv_idx,
                        "componentType": 5125,
                        "count": len(pr["idx"]),
                        "type": "SCALAR",
                    })

                    prim_obj = {
                        "attributes": {
                            "POSITION": acc_pos,
                            "NORMAL": acc_norm,
                            "TEXCOORD_0": acc_uv,
                        },
                        "indices": acc_idx,
                        "material": mat_name_to_idx.get(mname, 0),
                    }
                    gltf_prims.append(prim_obj)

                if gltf_prims:
                    mesh_idx = len(meshes_json)
                    meshes_json.append({"name": n["name"] + "_Mesh", "primitives": gltf_prims})
                    nd["mesh"] = mesh_idx

            nodes_json.append(nd)

        root_nodes = [i for i in range(len(self.nodes)) if i not in child_set]

        align4()
        gltf = {
            "asset": {"version": "2.0", "generator": "ForestSurvivalGLBGen/1.0"},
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

        total_length = 12 + 8 + len(json_bytes) + 8 + len(bin_data)
        header = struct.pack("<III", 0x46546C67, 2, total_length)
        json_chunk = struct.pack("<II", len(json_bytes), 0x4E4F534A) + json_bytes
        bin_chunk = struct.pack("<II", len(bin_data), 0x004E4942) + bytes(bin_data)

        os.makedirs(os.path.dirname(filepath), exist_ok=True)
        with open(filepath, "wb") as f:
            f.write(header + json_chunk + bin_chunk)
        print(f"  [GLB] {os.path.basename(filepath)} ({total_length // 1024} KB)")


# ---------------------------------------------------------------------------
# Shared Texture Cache
# ---------------------------------------------------------------------------

TEX_METAL = gen_texture_metal_aircraft()
TEX_WOOD = gen_texture_wood()
TEX_WOOD_DARK = gen_texture_wood(tint=(78, 52, 34))
TEX_BARK = gen_texture_bark()
TEX_FABRIC = gen_texture_fabric()
TEX_CONCRETE = gen_texture_concrete()


# ---------------------------------------------------------------------------
# 1. Detailed 3D Passenger Airplane Wreck (Front Walkable Section)
# ---------------------------------------------------------------------------

def add_passenger_seat(mb, x, y, z, yaw=0.0, tilt_x=0.0, tilt_z=0.0):
    """Detailed airline passenger seat with cushion, reclined back, headrest, armrests, frame."""
    # Seat legs
    mb.add_box("SeatMetal", (x - 0.16, y + 0.18, z), (0.04, 0.36, 0.36), (tilt_x, yaw, tilt_z))
    mb.add_box("SeatMetal", (x + 0.16, y + 0.18, z), (0.04, 0.36, 0.36), (tilt_x, yaw, tilt_z))
    # Seat cushion
    mb.add_box("SeatFabric", (x, y + 0.40, z), (0.46, 0.11, 0.46), (tilt_x, yaw, tilt_z))
    # Backrest (slightly reclined toward +Z)
    mb.add_box("SeatFabric", (x, y + 0.78, z + 0.20), (0.45, 0.68, 0.10), (tilt_x - 0.14, yaw, tilt_z))
    # Headrest cover
    mb.add_box("CabinTrim", (x, y + 1.06, z + 0.23), (0.34, 0.18, 0.11), (tilt_x - 0.14, yaw, tilt_z))
    # Armrests
    mb.add_box("DarkMetal", (x - 0.24, y + 0.56, z + 0.02), (0.05, 0.06, 0.38), (tilt_x, yaw, tilt_z))
    mb.add_box("DarkMetal", (x + 0.24, y + 0.56, z + 0.02), (0.05, 0.06, 0.38), (tilt_x, yaw, tilt_z))


def build_airplane_wreck_front():
    w = GLBWriter()
    w.add_texture("aircraft_skin", TEX_METAL)
    w.add_texture("seat_fabric", TEX_FABRIC)
    w.add_material("FuselageOuter", (0.86, 0.88, 0.90, 1.0), metallic=0.35, roughness=0.45, texture="aircraft_skin")
    w.add_material("LiveryStripe", (0.14, 0.30, 0.54, 1.0), metallic=0.25, roughness=0.45, texture="aircraft_skin")
    w.add_material("LiveryAccent", (0.72, 0.16, 0.14, 1.0), metallic=0.2, roughness=0.48)
    w.add_material("CabinInner", (0.76, 0.75, 0.72, 1.0), metallic=0.05, roughness=0.75)
    w.add_material("CabinFloor", (0.20, 0.22, 0.26, 1.0), metallic=0.05, roughness=0.90, texture="seat_fabric")
    w.add_material("AisleStrip", (0.55, 0.56, 0.52, 1.0), metallic=0.1, roughness=0.7)
    w.add_material("CabinTrim", (0.82, 0.80, 0.76, 1.0), metallic=0.05, roughness=0.65)
    w.add_material("SeatFabric", (0.16, 0.25, 0.38, 1.0), metallic=0.0, roughness=0.88, texture="seat_fabric")
    w.add_material("SeatMetal", (0.32, 0.34, 0.36, 1.0), metallic=0.7, roughness=0.4)
    w.add_material("DarkMetal", (0.14, 0.15, 0.16, 1.0), metallic=0.6, roughness=0.5)
    w.add_material("TornMetal", (0.28, 0.24, 0.22, 1.0), metallic=0.65, roughness=0.6, double_sided=True)
    w.add_material("GlassDark", (0.06, 0.10, 0.14, 0.82), metallic=0.1, roughness=0.12, alpha_mode="BLEND")
    w.add_material("CockpitGlow", (0.95, 0.45, 0.12, 1.0), metallic=0.1, roughness=0.3, emissive=(0.85, 0.35, 0.08))
    w.add_material("EmergencyLight", (0.95, 0.12, 0.08, 1.0), metallic=0.1, roughness=0.3, emissive=(0.9, 0.1, 0.05))

    mb = MeshBuilder()

    # Fuselage profile along Z: Nose at z=-8.5, cabin z=-4.5..+7.5 (open jagged crash break at +7.5)
    # Radius ~1.9m, floor at y=-0.75 (origin y=0 is fuselage center; model placed with y offset ~1.4m above ground)
    segs = 20
    z_stations = [
        (-8.6, 0.12, -0.35),
        (-8.2, 0.52, -0.30),
        (-7.4, 1.05, -0.22),
        (-6.2, 1.55, -0.10),
        (-4.8, 1.88, 0.0),
        (-2.0, 1.92, 0.0),
        (1.0,  1.92, 0.0),
        (4.0,  1.92, 0.0),
        (6.8,  1.92, 0.0),
        (7.7,  1.90, 0.0),  # jagged crash break
    ]

    rng = random.Random(77)
    rings = []
    for si, (z, rad, y_off) in enumerate(z_stations):
        ring = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            # Slight oval passenger fuselage (wider than tall? actually slightly taller)
            px = math.cos(a) * rad * 1.02
            py = math.sin(a) * rad * 1.08 + y_off
            pz = z
            if si == len(z_stations) - 1:
                # Jagged torn crash edge at rear
                pz += rng.uniform(-0.45, 0.55)
            ring.append((px, py, pz))
        rings.append(ring)

    mb.add_lofted_tube("FuselageOuter", "CabinInner", rings, closed_ring=True, wall_thick=0.14, mat_edge="TornMetal")

    # Nose cap
    mb.add_sphere("DarkMetal", (0.0, -0.35, -8.62), (0.16, 0.16, 0.18), rings=6, segs=10)

    # Airline livery stripes along both sides of fuselage
    for side in (-1, 1):
        mb.add_box("LiveryStripe", (side * 1.94, 0.08, 1.2), (0.04, 0.34, 12.2))
        mb.add_box("LiveryAccent", (side * 1.95, -0.14, 1.2), (0.04, 0.10, 12.2))

    # Recessed passenger window frames along both sides
    for side in (-1, 1):
        for wz in [-3.4, -2.2, -1.0, 0.2, 1.4, 2.6, 3.8, 5.0, 6.2]:
            mb.add_box("DarkMetal", (side * 1.89, 0.38, wz), (0.10, 0.42, 0.32))
            mb.add_box("GlassDark", (side * 1.93, 0.38, wz), (0.03, 0.32, 0.22))
            # Interior window frame trim
            mb.add_box("CabinTrim", (side * 1.72, 0.38, wz), (0.08, 0.44, 0.34))

    # Cockpit windshield panes
    for side in (-1, 1):
        mb.add_box("DarkMetal", (side * 0.65, 0.55, -6.35), (0.85, 0.52, 0.12), (0.28, side * 0.45, 0.0))
        mb.add_box("GlassDark", (side * 0.66, 0.55, -6.38), (0.74, 0.40, 0.06), (0.28, side * 0.45, 0.0))

    # Walkable Cabin Floor (z = -6.8 to +7.5, width 3.2m, y = -0.78)
    mb.add_box("CabinFloor", (0.0, -0.82, 0.35), (3.30, 0.14, 14.3))
    # Central aisle carpet runner
    mb.add_box("AisleStrip", (0.0, -0.74, 1.5), (0.86, 0.02, 11.8))

    # Cockpit Bulkhead with open doorway (at z = -4.6)
    mb.add_box("CabinTrim", (-1.10, 0.30, -4.60), (1.15, 2.20, 0.12))
    mb.add_box("CabinTrim", (1.10, 0.30, -4.60), (1.15, 2.20, 0.12))
    mb.add_box("CabinTrim", (0.0, 1.38, -4.60), (1.10, 0.45, 0.12))
    # Half-open cockpit door swung into cabin
    mb.add_box("DarkMetal", (-0.65, 0.25, -4.10), (0.06, 1.95, 0.85), (0.0, 0.45, 0.0))

    # Cockpit Interior: Instrument console, glare shield, pilot seats, yokes
    mb.add_box("DarkMetal", (0.0, -0.05, -6.35), (2.20, 0.85, 0.70))
    mb.add_box("CockpitGlow", (-0.52, 0.12, -5.98), (0.65, 0.32, 0.04), (-0.25, 0.0, 0.0))
    mb.add_box("CockpitGlow", (0.52, 0.12, -5.98), (0.65, 0.32, 0.04), (-0.25, 0.0, 0.0))
    mb.add_box("DarkMetal", (0.0, -0.25, -5.75), (0.35, 0.65, 0.90))  # center throttle pedestal
    add_passenger_seat(mb, -0.62, -0.74, -5.35, yaw=0.0)
    add_passenger_seat(mb, 0.62, -0.74, -5.35, yaw=0.0)

    # Overhead Luggage Bins along both sides (y = 1.15)
    for side in (-1, 1):
        mb.add_box("CabinTrim", (side * 1.15, 1.24, 1.2), (0.72, 0.42, 11.4), (0.0, 0.0, side * 0.22))
        # Hanging open bin door for crash detail
        mb.add_box("CabinTrim", (side * 0.82, 0.95, 2.6), (0.05, 0.36, 1.3), (0.0, 0.0, -side * 0.6))

    # Ceiling panel & flickering emergency light strips
    mb.add_box("CabinTrim", (0.0, 1.68, 1.2), (1.10, 0.08, 11.4))
    for ez in [-3.0, 0.0, 3.0, 6.0]:
        mb.add_box("EmergencyLight", (0.0, 1.62, ez), (0.14, 0.04, 0.55))

    # 6 Rows of Passenger Seats (2+2 with 0.92m walkable aisle!)
    seat_rows_z = [-3.3, -1.9, -0.5, 0.9, 2.3, 3.7, 5.1]
    for ri, sz in enumerate(seat_rows_z):
        # Left pair
        tilt = 0.22 if ri == 5 else 0.0
        add_passenger_seat(mb, -1.28, -0.74, sz, tilt_z=tilt)
        add_passenger_seat(mb, -0.76, -0.74, sz, tilt_z=tilt * 0.5)
        # Right pair (skip one seat near crash break for debris/walk room)
        if ri != 6:
            add_passenger_seat(mb, 0.76, -0.74, sz, tilt_x=-0.12 if ri == 4 else 0.0)
            add_passenger_seat(mb, 1.28, -0.74, sz)

    # Broken Wing Root Stubs on both sides
    for side in (-1, 1):
        mb.add_box("FuselageOuter", (side * 2.45, -0.55, 1.8), (1.5, 0.42, 3.2), (0.0, side * 0.18, side * 0.08))
        mb.add_box("TornMetal", (side * 3.15, -0.55, 1.8), (0.18, 0.38, 2.8), (0.0, side * 0.18, side * 0.08))

    # Collapsed nose landing gear
    mb.add_cylinder("DarkMetal", (0.0, -1.75, -5.8), 0.10, 0.10, 1.1, segs=10, rot=(0.5, 0.0, 0.2))
    mb.add_cylinder("DarkMetal", (-0.22, -2.10, -5.5), 0.32, 0.32, 0.16, segs=12, rot=(0.0, 0.0, math.pi * 0.5))
    mb.add_cylinder("DarkMetal", (0.22, -2.10, -5.5), 0.32, 0.32, 0.16, segs=12, rot=(0.0, 0.0, math.pi * 0.5))

    w.add_node("AirplaneWreckFront", mb)
    w.write(os.path.join(OUT_DIR, "airplane_wreck_front.glb"))


# ---------------------------------------------------------------------------
# 2. Airplane Wreck Tail Section (Walkable Rear + Vertical Tail Fin)
# ---------------------------------------------------------------------------

def build_airplane_wreck_tail():
    w = GLBWriter()
    w.add_texture("aircraft_skin", TEX_METAL)
    w.add_texture("seat_fabric", TEX_FABRIC)
    w.add_material("FuselageOuter", (0.86, 0.88, 0.90, 1.0), metallic=0.35, roughness=0.45, texture="aircraft_skin")
    w.add_material("LiveryStripe", (0.14, 0.30, 0.54, 1.0), metallic=0.25, roughness=0.45, texture="aircraft_skin")
    w.add_material("LiveryAccent", (0.72, 0.16, 0.14, 1.0), metallic=0.2, roughness=0.48)
    w.add_material("CabinInner", (0.76, 0.75, 0.72, 1.0), metallic=0.05, roughness=0.75)
    w.add_material("CabinFloor", (0.20, 0.22, 0.26, 1.0), metallic=0.05, roughness=0.90, texture="seat_fabric")
    w.add_material("SeatFabric", (0.16, 0.25, 0.38, 1.0), metallic=0.0, roughness=0.88, texture="seat_fabric")
    w.add_material("SeatMetal", (0.32, 0.34, 0.36, 1.0), metallic=0.7, roughness=0.4)
    w.add_material("CabinTrim", (0.82, 0.80, 0.76, 1.0), metallic=0.05, roughness=0.65)
    w.add_material("DarkMetal", (0.14, 0.15, 0.16, 1.0), metallic=0.6, roughness=0.5)
    w.add_material("TornMetal", (0.28, 0.24, 0.22, 1.0), metallic=0.65, roughness=0.6, double_sided=True)

    mb = MeshBuilder()
    segs = 20
    z_stations = [
        (-4.8, 1.88, 0.0),   # torn front break
        (-3.2, 1.90, 0.0),
        (-1.0, 1.82, 0.08),
        (1.5,  1.48, 0.28),
        (4.0,  0.96, 0.52),
        (6.2,  0.38, 0.72),
    ]
    rng = random.Random(88)
    rings = []
    for si, (z, rad, y_off) in enumerate(z_stations):
        ring = []
        for i in range(segs):
            a = 2.0 * math.pi * i / segs
            px = math.cos(a) * rad * 1.02
            py = math.sin(a) * rad * 1.08 + y_off
            pz = z + (rng.uniform(-0.4, 0.4) if si == 0 else 0.0)
            ring.append((px, py, pz))
        rings.append(ring)

    mb.add_lofted_tube("FuselageOuter", "CabinInner", rings, closed_ring=True, wall_thick=0.14, mat_edge="TornMetal")
    mb.add_box("CabinFloor", (0.0, -0.82, -2.5), (3.1, 0.14, 4.8))
    # Rear bulkhead
    mb.add_box("CabinTrim", (0.0, 0.30, -0.2), (3.0, 2.2, 0.14))
    # 2 rows of rear seats
    for sz in [-3.4, -2.0]:
        add_passenger_seat(mb, -1.15, -0.74, sz)
        add_passenger_seat(mb, 1.15, -0.74, sz)

    # Vertical Tail Fin (swept back)
    fin_pts = [
        (0.0, 1.55, 0.2),   # root front
        (0.0, 1.05, 5.2),   # root back
        (0.0, 5.85, 5.8),   # tip back
        (0.0, 5.65, 3.6),   # tip front
    ]
    for side in (-1, 1):
        t = side * 0.18
        t_tip = side * 0.07
        p0 = (t, fin_pts[0][1], fin_pts[0][2])
        p1 = (t, fin_pts[1][1], fin_pts[1][2])
        p2 = (t_tip, fin_pts[2][1], fin_pts[2][2])
        p3 = (t_tip, fin_pts[3][1], fin_pts[3][2])
        if side == 1:
            mb.add_quad("LiveryStripe", p0, p1, p2, p3)
        else:
            mb.add_quad("LiveryStripe", p0, p3, p2, p1)
    # Leading/trailing edges & tip of vertical fin
    mb.add_box("LiveryAccent", (0.0, 3.65, 4.7), (0.28, 0.55, 2.2), (0.0, 0.0, 0.0))
    mb.add_box("FuselageOuter", (0.0, 3.6, 1.9), (0.26, 4.4, 0.35), (0.68, 0.0, 0.0))

    # Horizontal Stabilizers
    for side in (-1, 1):
        mb.add_box("FuselageOuter", (side * 2.55, 0.85, 4.55), (4.6, 0.18, 1.55), (0.0, side * 0.38, side * 0.08))

    w.add_node("AirplaneWreckTail", mb)
    w.write(os.path.join(OUT_DIR, "airplane_wreck_tail.glb"))


# ---------------------------------------------------------------------------
# 3. Detached Wing + Jet Engine Nacelle
# ---------------------------------------------------------------------------

def build_airplane_wing():
    w = GLBWriter()
    w.add_texture("aircraft_skin", TEX_METAL)
    w.add_material("FuselageOuter", (0.84, 0.86, 0.88, 1.0), metallic=0.38, roughness=0.42, texture="aircraft_skin")
    w.add_material("LiveryStripe", (0.14, 0.30, 0.54, 1.0), metallic=0.3, roughness=0.45)
    w.add_material("DarkMetal", (0.16, 0.17, 0.19, 1.0), metallic=0.72, roughness=0.38)
    w.add_material("TornMetal", (0.26, 0.22, 0.20, 1.0), metallic=0.65, roughness=0.58)

    mb = MeshBuilder()
    # Lofted swept airfoil wing along X (0..12m)
    stations = [
        (0.0, 0.0, 3.4, 0.48),
        (3.5, 0.9, 2.7, 0.36),
        (7.5, 2.1, 1.9, 0.24),
        (11.5, 3.4, 1.1, 0.14),
    ]
    airfoil = [
        (-0.5, 0.0), (-0.3, 0.48), (0.0, 0.55), (0.35, 0.32), (0.5, 0.0),
        (0.35, -0.18), (0.0, -0.30), (-0.3, -0.25),
    ]
    rings = []
    for x, z_sweep, chord, thick in stations:
        ring = []
        for ax, ay in airfoil:
            ring.append((x, ay * thick, z_sweep + ax * chord))
        rings.append(ring)
    mb.add_lofted_tube("FuselageOuter", None, rings, closed_ring=True)

    # Torn root cap
    mb.add_box("TornMetal", (0.0, 0.05, 0.0), (0.25, 0.45, 3.2))
    # Winglet at tip
    mb.add_box("LiveryStripe", (11.65, 0.65, 3.6), (0.12, 1.35, 0.95), (0.22, 0.0, -0.25))

    # Under-wing engine pylon & turbofan nacelle
    mb.add_box("DarkMetal", (3.6, -0.45, 0.3), (0.36, 0.72, 2.1))
    mb.add_cylinder("FuselageOuter", (3.6, -1.05, -0.3), 0.78, 0.82, 2.6, segs=18, rot=(math.pi * 0.5, 0.0, 0.0), cap_bot=False, cap_top=False)
    mb.add_cylinder("DarkMetal", (3.6, -1.05, -0.3), 0.68, 0.68, 2.62, segs=16, rot=(math.pi * 0.5, 0.0, 0.0))
    # Fan spinner cone
    mb.add_cylinder("DarkMetal", (3.6, -1.05, -1.45), 0.22, 0.04, 0.45, segs=12, rot=(math.pi * 0.5, 0.0, 0.0))

    w.add_node("AirplaneWingDetached", mb)
    w.write(os.path.join(OUT_DIR, "airplane_wing_detached.glb"))


# ---------------------------------------------------------------------------
# 4. Crash Suitcase (Lootable Prop)
# ---------------------------------------------------------------------------

def build_suitcase():
    w = GLBWriter()
    w.add_material("Shell", (0.48, 0.16, 0.14, 1.0), metallic=0.1, roughness=0.55)
    w.add_material("Trim", (0.14, 0.14, 0.16, 1.0), metallic=0.45, roughness=0.45)
    w.add_material("Latch", (0.76, 0.72, 0.58, 1.0), metallic=0.8, roughness=0.3)

    mb = MeshBuilder()
    mb.add_box("Shell", (0.0, 0.14, 0.0), (0.68, 0.24, 0.46))
    # Molded ribs
    for rx in (-0.22, 0.0, 0.22):
        mb.add_box("Shell", (rx, 0.265, 0.0), (0.05, 0.02, 0.42))
    # Frame seam & corner bumpers
    mb.add_box("Trim", (0.0, 0.14, 0.0), (0.70, 0.04, 0.48))
    # Handle & clasps
    mb.add_box("Trim", (0.0, 0.14, 0.26), (0.20, 0.05, 0.06))
    mb.add_box("Latch", (-0.18, 0.15, 0.24), (0.06, 0.06, 0.03))
    mb.add_box("Latch", (0.18, 0.15, 0.24), (0.06, 0.06, 0.03))

    w.add_node("Suitcase", mb)
    w.write(os.path.join(OUT_DIR, "suitcase.glb"))


# ---------------------------------------------------------------------------
# 5. FPS Arms & Hands Rig (Viewmodel with Sockets)
# ---------------------------------------------------------------------------

def build_arm_mesh(side=1):
    """Build articulated forearm + sleeve + tactical glove + thumb & 4 fingers.
    side = +1 for Right arm, -1 for Left arm.
    Origin of pivot is near elbow/back, extending forward along -Z.
    """
    mb = MeshBuilder()
    # Forearm jacket sleeve
    mb.add_cylinder("SleeveMaterial", (0.0, -0.02, 0.18), 0.052, 0.062, 0.32, segs=12, rot=(math.pi * 0.5, 0.0, 0.0))
    # Rolled sleeve cuff
    mb.add_cylinder("CuffMaterial", (0.0, -0.02, 0.02), 0.054, 0.056, 0.045, segs=12, rot=(math.pi * 0.5, 0.0, 0.0))
    # Wrist skin / glove gauntlet
    mb.add_cylinder("GloveMaterial", (0.0, -0.02, -0.035), 0.042, 0.046, 0.08, segs=12, rot=(math.pi * 0.5, 0.0, 0.0))
    # Wristwatch on left wrist
    if side == -1:
        mb.add_cylinder("MetalAccent", (0.0, -0.02, -0.015), 0.049, 0.049, 0.022, segs=12, rot=(math.pi * 0.5, 0.0, 0.0))
        mb.add_box("MetalAccent", (0.0, 0.032, -0.015), (0.032, 0.012, 0.036))

    # Sculpted Palm (angled slightly inward for natural grip)
    mb.add_box("GloveMaterial", (0.0, -0.02, -0.105), (0.078, 0.042, 0.092), (0.0, 0.0, -side * 0.25))
    # Knuckle guard pad
    mb.add_box("CuffMaterial", (0.0, 0.004, -0.135), (0.076, 0.014, 0.026), (0.0, 0.0, -side * 0.25))

    # 4 Curled Gripping Fingers (wrapping around tool handle)
    for fi in range(4):
        fx = (-0.027 + fi * 0.018) * side
        # Proximal phalanx
        mb.add_cylinder("GloveMaterial", (fx, -0.018, -0.165), 0.009, 0.010, 0.042, segs=8, rot=(math.pi * 0.5 - 0.55, 0.0, 0.0))
        # Distal curled phalanx
        mb.add_cylinder("GloveMaterial", (fx, -0.045, -0.175), 0.008, 0.009, 0.038, segs=8, rot=(0.25, 0.0, 0.0))

    # Opposable Thumb
    mb.add_cylinder("GloveMaterial", (-side * 0.044, -0.005, -0.115), 0.011, 0.012, 0.046, segs=8, rot=(math.pi * 0.5 - 0.2, side * 0.55, 0.0))
    mb.add_cylinder("GloveMaterial", (-side * 0.052, -0.012, -0.152), 0.010, 0.010, 0.034, segs=8, rot=(math.pi * 0.5 + 0.25, side * 0.35, 0.0))
    return mb


def build_fps_arms():
    w = GLBWriter()
    w.add_texture("fabric", TEX_FABRIC)
    w.add_material("SleeveMaterial", (0.24, 0.30, 0.22, 1.0), metallic=0.0, roughness=0.85, texture="fabric")
    w.add_material("CuffMaterial", (0.16, 0.18, 0.16, 1.0), metallic=0.05, roughness=0.80)
    w.add_material("GloveMaterial", (0.14, 0.13, 0.12, 1.0), metallic=0.05, roughness=0.72)
    w.add_material("MetalAccent", (0.55, 0.58, 0.60, 1.0), metallic=0.8, roughness=0.3)

    r_socket = w.add_node("RightHandSocket", translation=(0.0, -0.03, -0.15))
    l_socket = w.add_node("LeftHandSocket", translation=(0.0, -0.03, -0.15))
    r_arm = w.add_node("RightArmPivot", build_arm_mesh(side=1), translation=(0.24, -0.22, -0.26), children=[r_socket])
    l_arm = w.add_node("LeftArmPivot", build_arm_mesh(side=-1), translation=(-0.24, -0.23, -0.28), children=[l_socket])
    w.add_node("FPSArmsRoot", children=[r_arm, l_arm])
    w.write(os.path.join(OUT_DIR, "fps_arms.glb"))


# ---------------------------------------------------------------------------
# 6. Survival Fire Axe
# ---------------------------------------------------------------------------

def build_survival_axe():
    w = GLBWriter()
    w.add_texture("wood", TEX_WOOD)
    w.add_material("AxeWood", (0.55, 0.36, 0.21, 1.0), metallic=0.0, roughness=0.75, texture="wood")
    w.add_material("AxeGrip", (0.15, 0.14, 0.14, 1.0), metallic=0.0, roughness=0.90)
    w.add_material("AxeHeadRed", (0.64, 0.14, 0.12, 1.0), metallic=0.55, roughness=0.45)
    w.add_material("AxeEdgeSteel", (0.78, 0.80, 0.84, 1.0), metallic=0.90, roughness=0.22)

    mb = MeshBuilder()
    # Curved ergonomic handle (origin at lower grip)
    mb.add_cylinder("AxeGrip", (0.0, 0.0, 0.0), 0.020, 0.019, 0.18, segs=12)
    mb.add_cylinder("AxeWood", (0.0, 0.20, -0.01), 0.019, 0.021, 0.26, segs=12, rot=(-0.06, 0.0, 0.0))
    mb.add_cylinder("AxeWood", (0.0, 0.44, -0.015), 0.021, 0.022, 0.25, segs=12, rot=(0.05, 0.0, 0.0))
    # Metal eye/collar
    mb.add_box("AxeHeadRed", (0.0, 0.56, -0.01), (0.038, 0.075, 0.072))
    # Rear poll / spike
    mb.add_box("AxeHeadRed", (0.0, 0.56, 0.055), (0.026, 0.052, 0.065))
    # Forward blade cheek
    mb.add_box("AxeHeadRed", (0.0, 0.56, -0.075), (0.022, 0.115, 0.085))
    # Sharp beveled steel cutting edge (tapered wedge)
    p_tl = (-0.011, 0.625, -0.115)
    p_tr = (0.011, 0.625, -0.115)
    p_bl = (-0.011, 0.495, -0.115)
    p_br = (0.011, 0.495, -0.115)
    e_t = (0.0, 0.635, -0.165)
    e_b = (0.0, 0.485, -0.165)
    mb.add_quad("AxeEdgeSteel", p_tl, e_t, e_b, p_bl)
    mb.add_quad("AxeEdgeSteel", p_tr, p_br, e_b, e_t)
    mb.add_tri("AxeEdgeSteel", p_tl, p_tr, e_t)
    mb.add_tri("AxeEdgeSteel", p_bl, e_b, p_br)

    w.add_node("SurvivalAxe", mb)
    w.write(os.path.join(OUT_DIR, "survival_axe.glb"))


# ---------------------------------------------------------------------------
# 7. Tactical Flashlight
# ---------------------------------------------------------------------------

def build_flashlight():
    w = GLBWriter()
    w.add_material("Body", (0.14, 0.15, 0.17, 1.0), metallic=0.75, roughness=0.42)
    w.add_material("Grip", (0.09, 0.09, 0.10, 1.0), metallic=0.35, roughness=0.80)
    w.add_material("Lens", (1.0, 0.96, 0.85, 1.0), metallic=0.0, roughness=0.1, emissive=(0.95, 0.90, 0.72))

    mb = MeshBuilder()
    # Aligned along -Z (lens points toward -Z)
    mb.add_cylinder("Body", (0.0, 0.0, 0.09), 0.019, 0.019, 0.04, segs=14, rot=(math.pi * 0.5, 0.0, 0.0))
    mb.add_cylinder("Grip", (0.0, 0.0, 0.0), 0.018, 0.018, 0.14, segs=14, rot=(math.pi * 0.5, 0.0, 0.0))
    mb.add_cylinder("Body", (0.0, 0.0, -0.095), 0.028, 0.019, 0.055, segs=16, rot=(math.pi * 0.5, 0.0, 0.0))
    mb.add_cylinder("Body", (0.0, 0.0, -0.132), 0.029, 0.028, 0.025, segs=16, rot=(math.pi * 0.5, 0.0, 0.0))
    mb.add_cylinder("Lens", (0.0, 0.0, -0.142), 0.024, 0.024, 0.008, segs=16, rot=(math.pi * 0.5, 0.0, 0.0))

    w.add_node("Flashlight", mb)
    w.write(os.path.join(OUT_DIR, "flashlight.glb"))


# ---------------------------------------------------------------------------
# 8. Pine Tree (MultiMesh Forest Asset)
# ---------------------------------------------------------------------------

def build_pine_tree():
    w = GLBWriter()
    w.add_texture("bark", TEX_BARK)
    w.add_material("Bark", (0.36, 0.25, 0.17, 1.0), metallic=0.0, roughness=0.92, texture="bark")
    w.add_material("NeedlesDark", (0.10, 0.22, 0.12, 1.0), metallic=0.0, roughness=0.88)
    w.add_material("NeedlesMid", (0.14, 0.29, 0.15, 1.0), metallic=0.0, roughness=0.85)

    mb = MeshBuilder()
    # Tapered trunk (0..9m)
    mb.add_cylinder("Bark", (0.0, 4.5, 0.0), 0.34, 0.08, 9.0, segs=8)
    # 5 layered conifer bough tiers
    tiers = [
        (3.4, 2.55, 0.45, 2.7, "NeedlesDark"),
        (5.1, 2.15, 0.38, 2.5, "NeedlesMid"),
        (6.7, 1.72, 0.30, 2.3, "NeedlesDark"),
        (8.1, 1.25, 0.22, 2.0, "NeedlesMid"),
        (9.3, 0.78, 0.02, 1.8, "NeedlesMid"),
    ]
    for cy, rb, rt, h, mat in tiers:
        mb.add_cylinder(mat, (0.0, cy, 0.0), rb, rt, h, segs=7, cap_top=False)

    w.add_node("PineTree", mb)
    w.write(os.path.join(OUT_DIR, "pine_tree.glb"))


# ---------------------------------------------------------------------------
# 9. Forest Boulder
# ---------------------------------------------------------------------------

def build_rock_boulder():
    w = GLBWriter()
    w.add_texture("concrete", TEX_CONCRETE)
    w.add_material("Rock", (0.38, 0.40, 0.37, 1.0), metallic=0.0, roughness=0.92, texture="concrete")

    mb = MeshBuilder()
    mb.add_sphere("Rock", (0.0, 0.45, 0.0), (1.15, 0.78, 0.95), rings=6, segs=9, perturb=0.22, seed=42)
    w.add_node("RockBoulder", mb)
    w.write(os.path.join(OUT_DIR, "rock_boulder.glb"))


# ---------------------------------------------------------------------------
# 10. POI #2: Forest Watchtower (Climbable Lookout + Radio Desk)
# ---------------------------------------------------------------------------

def build_watchtower():
    w = GLBWriter()
    w.add_texture("wood", TEX_WOOD)
    w.add_texture("wood_dark", TEX_WOOD_DARK)
    w.add_material("Timber", (0.48, 0.34, 0.22, 1.0), metallic=0.0, roughness=0.85, texture="wood")
    w.add_material("Plank", (0.58, 0.43, 0.28, 1.0), metallic=0.0, roughness=0.82, texture="wood_dark")
    w.add_material("RoofMetal", (0.24, 0.29, 0.28, 1.0), metallic=0.55, roughness=0.55)
    w.add_material("RadioBody", (0.16, 0.18, 0.16, 1.0), metallic=0.5, roughness=0.5)
    w.add_material("RadioLED", (0.95, 0.25, 0.15, 1.0), metallic=0.1, roughness=0.2, emissive=(0.9, 0.2, 0.1))

    mb = MeshBuilder()
    # 4 corner support posts (height 6.5m)
    for sx in (-2.0, 2.0):
        for sz in (-2.0, 2.0):
            mb.add_box("Timber", (sx, 3.25, sz), (0.28, 6.5, 0.28))

    # Cross bracing beams
    for side in (-2.0, 2.0):
        mb.add_box("Timber", (0.0, 3.0, side), (4.8, 0.16, 0.16), (0.0, 0.0, 0.75))
        mb.add_box("Timber", (0.0, 3.0, side), (4.8, 0.16, 0.16), (0.0, 0.0, -0.75))
        mb.add_box("Timber", (side, 3.0, 0.0), (0.16, 0.16, 4.8), (0.75, 0.0, 0.0))

    # Upper Platform Deck at y=6.0m (5.4m x 5.4m)
    mb.add_box("Plank", (0.0, 6.0, 0.0), (5.4, 0.24, 5.4))

    # Perimeter Railing (with opening on +Z side for stairs)
    mb.add_box("Timber", (0.0, 7.05, -2.55), (5.3, 0.12, 0.12))
    mb.add_box("Timber", (-2.55, 7.05, 0.0), (0.12, 0.12, 5.3))
    mb.add_box("Timber", (2.55, 7.05, 0.0), (0.12, 0.12, 5.3))
    mb.add_box("Timber", (-1.45, 7.05, 2.55), (2.4, 0.12, 0.12))

    # Observation Cabin (3.8m x 3.8m, open windows + door)
    mb.add_box("Plank", (0.0, 6.65, -1.85), (3.8, 1.1, 0.16))
    mb.add_box("Plank", (-1.85, 6.65, 0.0), (0.16, 1.1, 3.8))
    mb.add_box("Plank", (1.85, 6.65, 0.0), (0.16, 1.1, 3.8))
    # Cabin corner pillars up to roof (y=6.1..8.9)
    for sx in (-1.85, 1.85):
        for sz in (-1.85, 1.85):
            mb.add_box("Timber", (sx, 7.5, sz), (0.18, 2.8, 0.18))
    # Pitched Roof
    mb.add_box("RoofMetal", (0.0, 9.15, -1.35), (5.2, 0.14, 3.0), (0.28, 0.0, 0.0))
    mb.add_box("RoofMetal", (0.0, 9.15, 1.35), (5.2, 0.14, 3.0), (-0.28, 0.0, 0.0))

    # Walkable Wooden Ramp/Stairs leading up to +Z deck opening (x=1.4)
    # 2 flights: ground (y=0) -> mid landing (y=3.0) -> top deck (y=6.0)
    mb.add_box("Plank", (3.2, 3.0, 2.2), (1.4, 0.18, 1.8))  # mid landing
    mb.add_box("Timber", (3.8, 1.5, 3.0), (0.22, 3.0, 0.22))
    mb.add_box("Timber", (3.8, 1.5, 1.4), (0.22, 3.0, 0.22))
    # Flight 1 steps (z=-2.2 to +1.4, x=3.2, y=0..3.0)
    for step in range(12):
        t = (step + 0.5) / 12.0
        mb.add_box("Plank", (3.2, t * 3.0, -2.0 + t * 3.4), (1.25, 0.12, 0.34))
    # Flight 2 steps (x=3.2 to 1.4, z=2.8, y=3.0..6.0)
    for step in range(12):
        t = (step + 0.5) / 12.0
        mb.add_box("Plank", (2.6 - t * 1.4, 3.0 + t * 3.0, 3.1 + (1.0 - t) * 0.0), (0.34, 0.12, 1.25))

    # Radio Desk & Emergency Transceiver inside cabin
    mb.add_box("Timber", (0.0, 6.55, -1.25), (1.6, 0.85, 0.72))
    mb.add_box("RadioBody", (0.0, 7.15, -1.28), (0.65, 0.34, 0.38))
    mb.add_box("RadioLED", (0.20, 7.20, -1.08), (0.06, 0.06, 0.02))
    mb.add_cylinder("RadioBody", (-0.24, 7.65, -1.35), 0.015, 0.01, 0.85, segs=6)

    w.add_node("Watchtower", mb)
    w.write(os.path.join(OUT_DIR, "watchtower.glb"))


# ---------------------------------------------------------------------------
# 11. POI #3: Abandoned Hunter Cabin
# ---------------------------------------------------------------------------

def build_hunter_cabin():
    w = GLBWriter()
    w.add_texture("wood", TEX_WOOD)
    w.add_texture("wood_dark", TEX_WOOD_DARK)
    w.add_material("Logs", (0.44, 0.30, 0.19, 1.0), metallic=0.0, roughness=0.88, texture="wood")
    w.add_material("Plank", (0.52, 0.38, 0.25, 1.0), metallic=0.0, roughness=0.84, texture="wood_dark")
    w.add_material("Roof", (0.20, 0.22, 0.20, 1.0), metallic=0.25, roughness=0.72)

    mb = MeshBuilder()
    # Floor & front porch
    mb.add_box("Plank", (0.0, 0.15, 0.4), (6.6, 0.30, 6.4))
    # Back wall (z = -2.6)
    mb.add_box("Logs", (0.0, 1.65, -2.6), (6.4, 2.8, 0.26))
    # Side walls (x = +-3.1) with window cutouts
    for side in (-1, 1):
        mb.add_box("Logs", (side * 3.1, 0.75, -0.3), (0.26, 1.0, 4.6))
        mb.add_box("Logs", (side * 3.1, 2.55, -0.3), (0.26, 1.0, 4.6))
        mb.add_box("Logs", (side * 3.1, 1.65, -1.9), (0.26, 0.9, 1.4))
        mb.add_box("Logs", (side * 3.1, 1.65, 1.3), (0.26, 0.9, 1.4))
    # Front wall (z = +1.9) with open doorway in center
    mb.add_box("Logs", (-1.9, 1.65, 1.9), (2.4, 2.8, 0.26))
    mb.add_box("Logs", (1.9, 1.65, 1.9), (2.4, 2.8, 0.26))
    mb.add_box("Logs", (0.0, 2.75, 1.9), (1.4, 0.6, 0.26))
    # Porch posts
    mb.add_box("Logs", (-3.0, 1.65, 3.3), (0.22, 2.8, 0.22))
    mb.add_box("Logs", (3.0, 1.65, 3.3), (0.22, 2.8, 0.22))
    # Pitched Roof
    mb.add_box("Roof", (-1.95, 3.65, 0.4), (4.5, 0.18, 7.2), (0.0, 0.0, 0.42))
    mb.add_box("Roof", (1.95, 3.65, 0.4), (4.5, 0.18, 7.2), (0.0, 0.0, -0.42))
    # Interior wooden table
    mb.add_box("Plank", (-1.6, 0.92, -1.4), (1.6, 0.10, 0.85))
    for lx in (-2.25, -0.95):
        for lz in (-1.7, -1.1):
            mb.add_box("Logs", (lx, 0.55, lz), (0.10, 0.72, 0.10))

    w.add_node("HunterCabin", mb)
    w.write(os.path.join(OUT_DIR, "hunter_cabin.glb"))


# ---------------------------------------------------------------------------
# 12. POI #5: Bunker Entrance & Diesel Generator
# ---------------------------------------------------------------------------

def build_bunker_generator():
    w = GLBWriter()
    w.add_texture("concrete", TEX_CONCRETE)
    w.add_material("Concrete", (0.50, 0.51, 0.49, 1.0), metallic=0.0, roughness=0.92, texture="concrete")
    w.add_material("SteelDoor", (0.24, 0.26, 0.28, 1.0), metallic=0.72, roughness=0.45)
    w.add_material("GenYellow", (0.74, 0.56, 0.14, 1.0), metallic=0.4, roughness=0.5)
    w.add_material("GenDark", (0.16, 0.17, 0.18, 1.0), metallic=0.65, roughness=0.45)

    mb = MeshBuilder()
    # Concrete bunker hatch/entrance structure
    mb.add_box("Concrete", (0.0, 1.35, -1.2), (4.6, 2.7, 4.2))
    mb.add_box("Concrete", (0.0, 2.85, -1.2), (5.0, 0.35, 4.6))
    mb.add_box("SteelDoor", (0.0, 1.25, 0.95), (1.75, 2.2, 0.18))
    # Vent stack
    mb.add_cylinder("SteelDoor", (-1.5, 3.6, -2.0), 0.22, 0.22, 1.4, segs=10)

    # Industrial Diesel Generator beside bunker
    mb.add_box("GenDark", (3.6, 0.15, 0.4), (2.2, 0.30, 1.3))
    mb.add_box("GenYellow", (3.6, 0.95, 0.4), (1.9, 1.30, 1.05))
    mb.add_box("GenDark", (2.62, 1.05, 0.4), (0.08, 0.72, 0.65))  # control panel
    mb.add_cylinder("GenDark", (4.2, 1.95, 0.4), 0.08, 0.08, 0.85, segs=8)  # exhaust pipe

    w.add_node("BunkerGenerator", mb)
    w.write(os.path.join(OUT_DIR, "bunker_generator.glb"))


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    print(f"Generating 3D GLB models in {OUT_DIR} ...")
    build_airplane_wreck_front()
    build_airplane_wreck_tail()
    build_airplane_wing()
    build_suitcase()
    build_fps_arms()
    build_survival_axe()
    build_flashlight()
    build_pine_tree()
    build_rock_boulder()
    build_watchtower()
    build_hunter_cabin()
    build_bunker_generator()
    print("All 12 GLB models generated successfully.")


if __name__ == "__main__":
    main()
