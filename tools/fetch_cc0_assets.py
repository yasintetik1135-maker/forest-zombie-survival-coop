#!/usr/bin/env python3
"""
Downloads, extracts single meshes from multi-object sets, simplifies high-poly
photogrammetry meshes via @gltf-transform/cli (preserving UVs & PBR), resizes
textures (512-1024px mobile-friendly), packs, and normalizes photorealistic
CC0 PBR textures and 3D .glb models exclusively from Poly Haven.
Zero low-poly / cartoon packs. All assets stored locally in assets/.
"""

import io
import json
import os
import shutil
import struct
import subprocess
import tempfile
import urllib.request
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEX_DIR = os.path.join(ROOT, "assets", "textures")
MOD_DIR = os.path.join(ROOT, "assets", "models")

UA = {"User-Agent": "ForestSurvivalCC0Fetcher/2.0"}


def http_get(url):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def http_json(url):
    return json.loads(http_get(url).decode("utf-8"))


def save_resized_jpg(raw_bytes, out_path, max_size=512, quality=84):
    img = Image.open(io.BytesIO(raw_bytes))
    if img.mode != "RGB":
        img = img.convert("RGB")
    if max(img.size) > max_size:
        img.thumbnail((max_size, max_size), Image.Resampling.LANCZOS)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    img.save(out_path, format="JPEG", quality=quality, optimize=True)


def resize_img_bytes(raw_bytes, max_size=512, quality=82):
    img = Image.open(io.BytesIO(raw_bytes))
    has_alpha = img.mode in ("RGBA", "LA") or ("transparency" in img.info)
    if max(img.size) > max_size:
        img.thumbnail((max_size, max_size), Image.Resampling.LANCZOS)
    buf = io.BytesIO()
    if has_alpha:
        if img.mode != "RGBA":
            img = img.convert("RGBA")
        img.save(buf, format="PNG", optimize=True)
        return buf.getvalue(), "image/png"
    else:
        if img.mode != "RGB":
            img = img.convert("RGB")
        img.save(buf, format="JPEG", quality=quality, optimize=True)
        return buf.getvalue(), "image/jpeg"


# ---------------------------------------------------------------------------
# 1. Poly Haven CC0 PBR Textures
# ---------------------------------------------------------------------------

POLYHAVEN_TEXTURES = [
    ("forest_floor", 1024),
    ("metal_plate_02", 512),
    ("rust_coarse_01", 512),
    ("rusty_painted_metal", 512),
    ("denim_fabric", 512),
    ("fabric_leather_02", 512),
    ("dirty_carpet", 512),
    ("bark_brown_01", 512),
    ("knotted_pine_bark", 512),
    ("dark_wooden_planks", 512),
    ("dirty_concrete", 512),
    ("brown_mud_rocks_01", 512),
]


def fetch_polyhaven_textures(only_missing=True):
    print("\n=== Fetching Poly Haven CC0 PBR Textures ===")
    for name, max_sz in POLYHAVEN_TEXTURES:
        out_sub = os.path.join(TEX_DIR, name)
        if only_missing and all(os.path.exists(os.path.join(out_sub, f)) for f in ("albedo.jpg", "normal.jpg", "roughness.jpg")):
            print(f"  [SKIP] {name} (already present)")
            continue
        os.makedirs(out_sub, exist_ok=True)
        files = http_json(f"https://api.polyhaven.com/files/{name}")
        for map_key, out_name in [("Diffuse", "albedo.jpg"), ("nor_gl", "normal.jpg"), ("Rough", "roughness.jpg")]:
            entry = files.get(map_key, {}).get("1k", {})
            fmt = "jpg" if "jpg" in entry else ("png" if "png" in entry else None)
            if not fmt:
                print(f"  [WARN] {name} missing {map_key}")
                continue
            url = entry[fmt]["url"]
            data = http_get(url)
            out_path = os.path.join(out_sub, out_name)
            save_resized_jpg(data, out_path, max_size=max_sz)
        print(f"  [TEX] {name} ({max_sz}px albedo/normal/roughness)")


# ---------------------------------------------------------------------------
# GLB Binary Helpers, AABB Inspection & Root Normalization (1u = 1m, y = 0)
# ---------------------------------------------------------------------------

def parse_glb(data):
    if len(data) < 20 or data[:4] != b"glTF":
        raise ValueError("Invalid GLB magic header")
    version, _length = struct.unpack_from("<II", data, 4)
    if version != 2:
        raise ValueError(f"Unsupported glTF version: {version}")
    json_len, json_type = struct.unpack_from("<II", data, 12)
    if json_type != 0x4E4F534A:
        raise ValueError("Missing JSON chunk")
    gltf = json.loads(data[20:20 + json_len].decode("utf-8"))
    bin_off = 20 + json_len
    bin_data = b""
    if bin_off + 8 <= len(data):
        bin_len, bin_type = struct.unpack_from("<II", data, bin_off)
        if bin_type == 0x004E4942:
            bin_data = data[bin_off + 8:bin_off + 8 + bin_len]
    return gltf, bin_data


def pack_glb(gltf, bin_data):
    json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    while len(json_bytes) % 4 != 0:
        json_bytes += b" "
    bin_bytes = bytearray(bin_data)
    while len(bin_bytes) % 4 != 0:
        bin_bytes.append(0)
    total = 12 + 8 + len(json_bytes) + 8 + len(bin_bytes)
    header = struct.pack("<III", 0x46546C67, 2, total)
    c1 = struct.pack("<II", len(json_bytes), 0x4E4F534A) + json_bytes
    c2 = struct.pack("<II", len(bin_bytes), 0x004E4942) + bytes(bin_bytes)
    return header + c1 + c2


def mat4_mul(a, b):
    out = [0.0] * 16
    for col in range(4):
        for row in range(4):
            out[col * 4 + row] = sum(a[k * 4 + row] * b[col * 4 + k] for k in range(4))
    return out


def mat4_from_trs(t=(0, 0, 0), r=(0, 0, 0, 1), s=(1, 1, 1)):
    x, y, z, w = r
    xx, yy, zz = x * x, y * y, z * z
    xy, xz, yz = x * y, x * z, y * z
    wx, wy, wz = w * x, w * y, w * z
    return [
        (1 - 2 * (yy + zz)) * s[0], (2 * (xy + wz)) * s[0], (2 * (xz - wy)) * s[0], 0.0,
        (2 * (xy - wz)) * s[1], (1 - 2 * (xx + zz)) * s[1], (2 * (yz + wx)) * s[1], 0.0,
        (2 * (xz + wy)) * s[2], (2 * (yz - wx)) * s[2], (1 - 2 * (xx + yy)) * s[2], 0.0,
        t[0], t[1], t[2], 1.0,
    ]


def transform_pt(m, p):
    x, y, z = p
    return (
        m[0] * x + m[4] * y + m[8] * z + m[12],
        m[1] * x + m[5] * y + m[9] * z + m[13],
        m[2] * x + m[6] * y + m[10] * z + m[14],
    )


def compute_glb_bounds(gltf):
    nodes = gltf.get("nodes", [])
    meshes = gltf.get("meshes", [])
    accessors = gltf.get("accessors", [])
    scenes = gltf.get("scenes", [])
    roots = scenes[gltf.get("scene", 0)].get("nodes", []) if scenes else list(range(len(nodes)))

    min_v = [1e12, 1e12, 1e12]
    max_v = [-1e12, -1e12, -1e12]

    def walk(node_idx, parent_m):
        nd = nodes[node_idx]
        if "matrix" in nd:
            local_m = nd["matrix"]
        else:
            local_m = mat4_from_trs(
                nd.get("translation", (0, 0, 0)),
                nd.get("rotation", (0, 0, 0, 1)),
                nd.get("scale", (1, 1, 1)),
            )
        world_m = mat4_mul(parent_m, local_m)
        if "mesh" in nd:
            mesh = meshes[nd["mesh"]]
            for pr in mesh.get("primitives", []):
                pos_acc_idx = pr.get("attributes", {}).get("POSITION")
                if pos_acc_idx is not None:
                    acc = accessors[pos_acc_idx]
                    if "min" in acc and "max" in acc:
                        mn, mx = acc["min"], acc["max"]
                        for cx in (mn[0], mx[0]):
                            for cy in (mn[1], mx[1]):
                                for cz in (mn[2], mx[2]):
                                    tp = transform_pt(world_m, (cx, cy, cz))
                                    for k in range(3):
                                        if tp[k] < min_v[k]:
                                            min_v[k] = tp[k]
                                        if tp[k] > max_v[k]:
                                            max_v[k] = tp[k]
        for ch in nd.get("children", []):
            walk(ch, world_m)

    ident = mat4_from_trs()
    for r in roots:
        walk(r, ident)
    return min_v, max_v


def count_glb_triangles(gltf):
    total = 0
    accessors = gltf.get("accessors", [])
    for m in gltf.get("meshes", []):
        for pr in m.get("primitives", []):
            if "indices" in pr:
                total += accessors[pr["indices"]]["count"] // 3
            elif "POSITION" in pr.get("attributes", {}):
                total += accessors[pr["attributes"]["POSITION"]]["count"] // 3
    return total


def normalize_glb_bytes(glb_bytes, target_height=None, target_max_dim=None, center_xz=True, ground_y0=True):
    gltf, bin_data = parse_glb(glb_bytes)
    mn, mx = compute_glb_bounds(gltf)
    dims = [mx[i] - mn[i] for i in range(3)]
    max_d = max(dims)
    if max_d < 1e-6:
        return glb_bytes, dims

    scale = 1.0
    if target_height is not None and dims[1] > 1e-6:
        scale = target_height / dims[1]
    elif target_max_dim is not None:
        scale = target_max_dim / max_d

    cx = (mn[0] + mx[0]) * 0.5 if center_xz else 0.0
    cz = (mn[2] + mx[2]) * 0.5 if center_xz else 0.0
    cy = mn[1] if ground_y0 else (mn[1] + mx[1]) * 0.5

    tx = -cx * scale
    ty = -cy * scale
    tz = -cz * scale

    nodes = gltf.setdefault("nodes", [])
    scenes = gltf.setdefault("scenes", [{"nodes": []}])
    sc = scenes[gltf.get("scene", 0)]
    old_roots = list(sc.get("nodes", []))

    wrapper_idx = len(nodes)
    nodes.append({
        "name": "NormalizedRoot",
        "children": old_roots,
        "translation": [tx, ty, tz],
        "scale": [scale, scale, scale],
    })
    sc["nodes"] = [wrapper_idx]

    out_bytes = pack_glb(gltf, bin_data)
    new_dims = [d * scale for d in dims]
    return out_bytes, new_dims


def simplify_glb_if_needed(raw_glb, target_tris):
    """Use @gltf-transform/cli prune + simplify to decimate high-poly scans while keeping UVs & PBR."""
    with tempfile.TemporaryDirectory() as td:
        in_p = os.path.join(td, "in.glb")
        pruned_p = os.path.join(td, "pruned.glb")
        out_p = os.path.join(td, "out.glb")
        with open(in_p, "wb") as f:
            f.write(raw_glb)
        subprocess.run(
            ["npx", "-y", "@gltf-transform/cli", "prune", in_p, pruned_p],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )
        with open(pruned_p, "rb") as f:
            pruned_glb = f.read()
        gltf, _ = parse_glb(pruned_glb)
        tris = count_glb_triangles(gltf)
        if target_tris is None or tris <= target_tris:
            return pruned_glb, tris

        ratio = max(0.03, min(0.95, float(target_tris) / float(tris)))
        subprocess.run(
            ["npx", "-y", "@gltf-transform/cli", "simplify", pruned_p, out_p,
             "--ratio", f"{ratio:.4f}", "--error", "0.015"],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )
        with open(out_p, "rb") as f:
            sim_glb = f.read()
    gltf2, _ = parse_glb(sim_glb)
    return sim_glb, count_glb_triangles(gltf2)


# ---------------------------------------------------------------------------
# 2. Poly Haven CC0 Photorealistic 3D Models
# ---------------------------------------------------------------------------

POLYHAVEN_MODELS = [
    # (polyhaven_id, out_filename, target_height, target_max_dim, ground_y0, tex_max_px, pick_node, max_tris)
    # Photorealistic mossy forest boulders (2 distinct variants)
    ("rock_moss_set_01", "rock_boulder.glb", None, 2.20, True, 512, "rock_moss_set_01_rock01", 1800),
    ("rock_moss_set_02", "rock_boulder_alt.glb", None, 2.10, True, 512, "rock_moss_set_02_rock07", 1800),
    # Photorealistic forest undergrowth & logs
    ("shrub_03", "forest_bush.glb", 1.15, None, True, 512, "shrub_03_a", 2200),
    ("tree_stump_01", "tree_stump.glb", 0.95, None, True, 512, None, 2200),
    ("dead_quiver_trunk", "fallen_log.glb", None, 3.60, True, 512, None, 2400),
    # Crash site, camp & cabin props
    ("Barrel_01", "metal_barrel.glb", 0.92, None, True, 512, None, 2800),
    ("wooden_lantern_01", "camp_lantern.glb", 0.42, None, True, 512, None, 2400),
    ("medical_box", "medical_box.glb", None, 0.46, True, 512, None, 2500),
    ("propane_tank", "propane_tank.glb", 0.72, None, True, 512, None, 2200),
    ("ammo_box", "ammo_box.glb", None, 0.38, True, 512, None, 2200),
]


def fetch_polyhaven_models():
    print("\n=== Fetching, Simplifying & Normalizing Poly Haven CC0 3D Models ===")
    for pid, out_name, t_h, t_max, ground_y0, tex_px, pick_node, max_tris in POLYHAVEN_MODELS:
        files = http_json(f"https://api.polyhaven.com/files/{pid}")
        ginfo = files["gltf"]["1k"]["gltf"]
        gltf = json.loads(http_get(ginfo["url"]).decode("utf-8"))
        includes = ginfo.get("include", {})

        # If this is a multi-object set, isolate only the selected hero node
        if pick_node is not None:
            nodes = gltf.get("nodes", [])
            picked_idx = None
            for idx, nd in enumerate(nodes):
                if nd.get("name") == pick_node:
                    picked_idx = idx
                    break
            if picked_idx is not None:
                sc = gltf.get("scenes", [{}])[gltf.get("scene", 0)]
                sc["nodes"] = [picked_idx]

        bin_buf = bytearray()

        def align4():
            while len(bin_buf) % 4 != 0:
                bin_buf.append(0)

        if gltf.get("buffers"):
            b0 = gltf["buffers"][0]
            uri = b0.get("uri", "")
            if uri in includes:
                raw_bin = http_get(includes[uri]["url"])
                bin_buf.extend(raw_bin)
                del b0["uri"]

        buffer_views = gltf.setdefault("bufferViews", [])
        for img in gltf.get("images", []):
            uri = img.get("uri", "")
            if uri in includes:
                raw_img = http_get(includes[uri]["url"])
                comp_img, mime = resize_img_bytes(raw_img, max_size=tex_px)
                align4()
                off = len(bin_buf)
                bin_buf.extend(comp_img)
                bv_idx = len(buffer_views)
                buffer_views.append({
                    "buffer": 0,
                    "byteOffset": off,
                    "byteLength": len(comp_img),
                })
                del img["uri"]
                img["bufferView"] = bv_idx
                img["mimeType"] = mime

        align4()
        gltf["buffers"][0]["byteLength"] = len(bin_buf)
        raw_glb = pack_glb(gltf, bin_buf)

        # Prune unused nodes/buffers & simplify to mobile-friendly triangle budget
        if pick_node is not None or max_tris is not None:
            raw_glb, final_tris = simplify_glb_if_needed(raw_glb, max_tris)
        else:
            final_tris = count_glb_triangles(gltf)

        norm_glb, dims = normalize_glb_bytes(
            raw_glb, target_height=t_h, target_max_dim=t_max, center_xz=True, ground_y0=ground_y0
        )

        out_path = os.path.join(MOD_DIR, out_name)
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        with open(out_path, "wb") as f:
            f.write(norm_glb)
        print(
            f"  [GLB] {out_name:22s} <- PolyHaven:{pid:18s} | "
            f"{len(norm_glb)//1024:>4d} KB | {final_tris:>5d} tris | "
            f"dims: ({dims[0]:.2f}, {dims[1]:.2f}, {dims[2]:.2f})m"
        )


def main():
    os.makedirs(TEX_DIR, exist_ok=True)
    os.makedirs(MOD_DIR, exist_ok=True)
    fetch_polyhaven_textures(only_missing=True)
    fetch_polyhaven_models()
    print("\nAll Poly Haven CC0 PBR textures and photorealistic GLB models ready!")


if __name__ == "__main__":
    main()
