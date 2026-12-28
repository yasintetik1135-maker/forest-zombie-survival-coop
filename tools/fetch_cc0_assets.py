#!/usr/bin/env python3
"""
Downloads, validates, resizes (512-1024px mobile-friendly), packs, and normalizes
CC0 PBR textures (Poly Haven) and CC0 3D .glb models (Poly Haven & mintdotgg CC0).
All assets are stored locally in assets/textures/ and assets/models/ (no runtime fetching).
"""

import io
import json
import math
import os
import struct
import urllib.request
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEX_DIR = os.path.join(ROOT, "assets", "textures")
MOD_DIR = os.path.join(ROOT, "assets", "models")
CHAR_DIR = os.path.join(MOD_DIR, "characters")

UA = {"User-Agent": "ForestSurvivalCC0Fetcher/1.0"}


def http_get(url):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=30) as r:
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
    ("denim_fabric", 512),
    ("dirty_carpet", 512),
    ("bark_brown_01", 512),
    ("dark_wooden_planks", 512),
    ("dirty_concrete", 512),
    ("brown_mud_rocks_01", 512),
]


def fetch_polyhaven_textures():
    print("\n=== Fetching Poly Haven CC0 PBR Textures ===")
    for name, max_sz in POLYHAVEN_TEXTURES:
        out_sub = os.path.join(TEX_DIR, name)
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
# GLB AABB Inspection & Root Normalization (1 unit = 1m, base y=0)
# ---------------------------------------------------------------------------

def parse_glb(data):
    if len(data) < 20 or data[:4] != b"glTF":
        raise ValueError("Invalid GLB magic header (not binary glTF)")
    version, length = struct.unpack_from("<II", data, 4)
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
    """Compute world-space AABB (min_xyz, max_xyz) from accessor min/max & node hierarchy."""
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


def normalize_glb_bytes(glb_bytes, target_height=None, target_max_dim=None, center_xz=True, ground_y0=True):
    """Wrap scene roots under a NormalizedRoot node so dimensions match target (1 unit = 1m) and base is y=0."""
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


# ---------------------------------------------------------------------------
# 2. Poly Haven CC0 3D Models (glTF + bin + textures -> self-contained .glb)
# ---------------------------------------------------------------------------

POLYHAVEN_MODELS = [
    # (polyhaven_id, output_filename, target_height, target_max_dim, ground_y0, tex_max_px)
    ("wooden_axe_02", "survival_axe.glb", None, 0.72, False, 512),
    ("signal_flashlight", "flashlight.glb", None, 0.24, False, 512),
    ("vintage_suitcase", "suitcase.glb", None, 0.74, True, 512),
    ("fern_02", "forest_fern.glb", 0.95, None, True, 512),
    ("stone_fire_pit", "stone_fire_pit.glb", None, 1.75, True, 512),
    ("old_military_crate", "military_crate.glb", None, 1.15, True, 512),
    ("wooden_crate_01", "wooden_crate.glb", None, 0.95, True, 512),
]


def fetch_polyhaven_models():
    print("\n=== Fetching & Packing Poly Haven CC0 3D Models ===")
    for pid, out_name, t_h, t_max, ground_y0, tex_px in POLYHAVEN_MODELS:
        files = http_json(f"https://api.polyhaven.com/files/{pid}")
        ginfo = files["gltf"]["1k"]["gltf"]
        gltf = json.loads(http_get(ginfo["url"]).decode("utf-8"))
        includes = ginfo.get("include", {})

        bin_buf = bytearray()

        def align4():
            while len(bin_buf) % 4 != 0:
                bin_buf.append(0)

        # Inline external buffer (.bin)
        if gltf.get("buffers"):
            b0 = gltf["buffers"][0]
            uri = b0.get("uri", "")
            if uri in includes:
                raw_bin = http_get(includes[uri]["url"])
                bin_buf.extend(raw_bin)
                del b0["uri"]

        buffer_views = gltf.setdefault("bufferViews", [])
        # Inline external images (resized to mobile-friendly 512px)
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
        norm_glb, dims = normalize_glb_bytes(raw_glb, target_height=t_h, target_max_dim=t_max, center_xz=True, ground_y0=ground_y0)

        out_path = os.path.join(MOD_DIR, out_name)
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        with open(out_path, "wb") as f:
            f.write(norm_glb)
        print(f"  [GLB] {out_name:24s} <- PolyHaven:{pid:20s} | {len(norm_glb)//1024:>4d} KB | dims: ({dims[0]:.2f}, {dims[1]:.2f}, {dims[2]:.2f})m")


# ---------------------------------------------------------------------------
# 3. mintdotgg/free-low-poly-models (CC0-1.0) Trees, Props, Characters & Zombie
# ---------------------------------------------------------------------------

MINT_BASE = "https://raw.githubusercontent.com/mintdotgg/free-low-poly-models/main/"

MINT_MODELS = [
    # (repo_path, out_rel_path, target_height, target_max_dim)
    ("glb/low-poly-tall-pine-tree.glb", "pine_tree.glb", 11.0, None),
    ("glb/low-poly-game-pine-tree.glb", "pine_tree_alt.glb", 8.8, None),
    ("glb/survival-camping-tent.glb", "camping_tent.glb", 1.75, None),
    ("glb/wooden-signpost.glb", "wooden_signpost.glb", 2.2, None),
    ("glb/arena-soldier-character.glb", "characters/survivor_soldier.glb", 1.80, None),
    ("glb/low-poly-adventurer-character.glb", "characters/survivor_scout.glb", 1.80, None),
    ("glb/low-poly-zombie-character.glb", "characters/zombie_walker.glb", 1.80, None),
]


def fetch_mintdotgg_models():
    print("\n=== Fetching & Normalizing mintdotgg CC0-1.0 GLB Models ===")
    for repo_path, out_rel, t_h, t_max in MINT_MODELS:
        raw = http_get(MINT_BASE + repo_path)
        norm_glb, dims = normalize_glb_bytes(raw, target_height=t_h, target_max_dim=t_max, center_xz=True, ground_y0=True)
        out_path = os.path.join(MOD_DIR, out_rel)
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        with open(out_path, "wb") as f:
            f.write(norm_glb)
        print(f"  [GLB] {out_rel:32s} <- CC0:{os.path.basename(repo_path):32s} | {len(norm_glb)//1024:>4d} KB | dims: ({dims[0]:.2f}, {dims[1]:.2f}, {dims[2]:.2f})m")


def main():
    os.makedirs(TEX_DIR, exist_ok=True)
    os.makedirs(MOD_DIR, exist_ok=True)
    os.makedirs(CHAR_DIR, exist_ok=True)
    fetch_polyhaven_textures()
    fetch_polyhaven_models()
    fetch_mintdotgg_models()
    print("\nAll CC0 PBR textures and GLB models fetched, verified, and normalized!")


if __name__ == "__main__":
    main()
