#!/usr/bin/env python3
"""Stage only the approved, bound combat VFX source and authored gun mounts."""
from io import BytesIO
import hashlib
import json
import math
from pathlib import Path
import zipfile

from PIL import Image

SOURCE = "SeaCraft_VFX_Assets_V2.zip"
SOURCE_SHA = "fb5b4210d137d46734703cf7ad574a74482a59181dfacbb33e5497b54e3d1ec5"
ORDER = ("N", "NE", "E", "SE", "S", "SW", "W", "NW")
ATLASES = {"blast": (5, 5, 128, 128, 25), "powder_smoke": (5, 5, 128, 128, 25),
           "wispy_smoke": (8, 8, 96, 96, 64), "flame": (15, 4, 68, 128, 60)}


def point(value):
    if (not isinstance(value, list) or len(value) != 2
            or any(type(x) not in (int, float) or not math.isfinite(x) for x in value)):
        raise ValueError("Invalid VFX mount/anchor point")
    return value


def stage_combat_vfx(root, approved_ships, direction_offsets):
    source = root / SOURCE
    if hashlib.sha256(source.read_bytes()).hexdigest() != SOURCE_SHA:
        raise ValueError("VFX archive differs from reviewed v2 source")
    out = root / "src/presentation/ship/pilot_atlases/combat_vfx"
    out.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(source) as z:
        manifest = json.loads(z.read("manifest.json"))
        if set(z.namelist()) != {"manifest.json", *(name + ".png" for name in ATLASES)}:
            raise ValueError("Unexpected VFX archive member")
        if manifest["license"] != "CC0-1.0" or manifest["version"] != "2" or manifest["reference_cell_px"] != 576:
            raise ValueError("VFX manifest source mismatch")
        for name, expected in ATLASES.items():
            atlas = manifest["atlases"][name]
            cols, rows, w, h, frames = expected
            if tuple(atlas[k] for k in ("columns", "rows", "frame_width", "frame_height", "frames")) != expected:
                raise ValueError(f"VFX atlas geometry differs: {name}")
            if len(atlas["anchors"]) != frames or any(not 0 <= v <= 1 for p in atlas["anchors"] for v in point(p)):
                raise ValueError(f"VFX anchor data invalid: {name}")
            raw = z.read(name + ".png")
            with Image.open(BytesIO(raw)) as im:
                if im.size != (cols * w, rows * h) or im.mode != "RGBA":
                    raise ValueError(f"VFX texture invalid: {name}")
                im.load()
            (out / (name + ".png")).write_bytes(raw)
    mounts = {}
    for ship, archive in approved_ships.items():
        if not ship.startswith("SC-"):
            continue
        with zipfile.ZipFile(root / archive) as z:
            if "mounts.json" not in z.namelist():
                continue
            meta = json.loads(z.read("manifest.json"))
            if meta.get("package_format") != "seacraft-atlas-mounts-v2":
                continue
            raw = z.read("mounts.json")
            binding = meta["mounts"]
            atlas_hash = hashlib.sha256(z.read(meta["runtime_atlas"])).hexdigest()
            if hashlib.sha256(raw).hexdigest() != binding["sha256"] or atlas_hash != binding["atlas_sha256"]:
                raise ValueError(f"Unbound VFX mounts: {ship}")
            source_mounts = json.loads(raw)["mounts"]
            if source_mounts["aligned_space"] != "cell-1024-top-left":
                raise ValueError(f"Unknown mount coordinate space: {ship}")
            frames = []
            for i in range(8):
                src = ORDER[(i + direction_offsets.get(ship, 0)) % 8]
                guns = []
                for item in source_mounts["frames"][src]:
                    if item.get("kind") != "gun" or item.get("hidden", False):
                        continue
                    # The existing aligner draws legacy guns in front unless explicitly rear.
                    layer = item.get("render_layer", "front")
                    if layer not in ("front", "rear") or len(item["aligned"]) != 2:
                        raise ValueError(f"Invalid gun mount: {ship} {src}")
                    p, q = (point(v) for v in item["aligned"])
                    if math.dist(p, q) < 0.001:
                        raise ValueError(f"Zero gun direction: {ship} {src}")
                    guns.append({"p": [v / 1024 for v in p], "q": [v / 1024 for v in q],
                                 "rear": layer == "rear"})
                frames.append(guns)
            mounts[ship] = frames
    manifest["gun_mounts"] = mounts
    data = json.dumps(manifest, ensure_ascii=True, separators=(",", ":"))
    # A normal imported .tres, so both desktop and Android resource exports
    # include the metadata without changing save/network/content manifests.
    resource = '[gd_resource type="Resource" script_class="CombatVfxCatalog" load_steps=2 format=3]\n\n'
    resource += '[ext_resource type="Script" path="res://src/presentation/ship/combat_vfx_catalog.gd" id="1_catalog"]\n\n'
    resource += '[resource]\nscript = ExtResource("1_catalog")\nmanifest_json = ' + json.dumps(data) + '\n'
    (out / "catalog.tres").write_text(resource, encoding="utf-8")
    print("PLAY03_VFX_STAGED atlases=4 mounts=" + ",".join(sorted(mounts)))
