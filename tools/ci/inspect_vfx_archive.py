#!/usr/bin/env python3
"""Inspect approved combat VFX archives without guessing frame layout or extracting untrusted paths."""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import math
from pathlib import Path, PurePosixPath
import zipfile

from PIL import Image, ImageDraw

MAX_ARCHIVE_UNCOMPRESSED = 128 * 1024 * 1024
MAX_ENTRY_BYTES = 32 * 1024 * 1024
MAX_PIXELS = 16 * 1024 * 1024
MAX_FILES = 256
Image.MAX_IMAGE_PIXELS = MAX_PIXELS


def inspect(source: Path, output: Path) -> dict:
    output.mkdir(parents=True, exist_ok=True)
    rows = []
    thumbs = []
    with zipfile.ZipFile(source) as archive:
        files = [entry for entry in archive.infolist() if not entry.is_dir()]
        if not files or len(files) > MAX_FILES or sum(x.file_size for x in files) > MAX_ARCHIVE_UNCOMPRESSED:
            raise ValueError("VFX archive size/count budget exceeded")
        seen = set()
        for entry in files:
            path = PurePosixPath(entry.filename)
            if path.is_absolute() or ".." in path.parts or "\\" in entry.filename or ":" in entry.filename:
                raise ValueError(f"Unsafe archive member: {entry.filename}")
            key = path.as_posix().casefold()
            if key in seen or entry.file_size > MAX_ENTRY_BYTES:
                raise ValueError(f"Duplicate or oversized archive member: {entry.filename}")
            seen.add(key)
            data = archive.read(entry)
            row = {"path": path.as_posix(), "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
            suffix = path.suffix.lower()
            if suffix in {".png", ".webp", ".jpg", ".jpeg", ".gif"}:
                with Image.open(io.BytesIO(data)) as original:
                    width, height = original.size
                    if width < 1 or height < 1 or width * height > MAX_PIXELS:
                        raise ValueError(f"Image dimensions exceed budget: {entry.filename}")
                    row.update(width=width, height=height, format=original.format,
                               frames=getattr(original, "n_frames", 1), mode=original.mode)
                    img = original.convert("RGBA")
                    row["alpha_min"], row["alpha_max"] = img.getchannel("A").getextrema()
                    row["alpha_bbox"] = img.getchannel("A").getbbox()
                    img.thumbnail((220, 160), Image.Resampling.LANCZOS)
                    thumbs.append((path.as_posix(), img.copy(), f"{width}x{height}, frames={row['frames']}"))
            elif suffix == ".json":
                parsed = json.loads(data.decode("utf-8-sig"))
                row["json_kind"] = type(parsed).__name__
                if isinstance(parsed, dict):
                    row["json_keys"] = sorted(parsed)
                    if path.name == "manifest.json" and len(data) <= 65536:
                        (output / "source_manifest.json").write_bytes(data)
            rows.append(row)
    if not thumbs:
        raise ValueError("VFX archive contains no inspectable images")
    manifest = {"archive": source.name, "archive_sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
                "files": sorted(rows, key=lambda x: x["path"])}
    (output / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    for i in range(0, len(thumbs), 24):
        chunk = thumbs[i:i + 24]
        sheet = Image.new("RGB", (1000, math.ceil(len(chunk) / 4) * 220), (25, 35, 44))
        draw = ImageDraw.Draw(sheet)
        for j, (name, img, info) in enumerate(chunk):
            x, y = j % 4 * 250, j // 4 * 220
            for yy in range(y + 5, y + 165, 12):
                for xx in range(x + 5, x + 245, 12):
                    shade = 78 if ((xx - x) // 12 + (yy - y) // 12) % 2 else 54
                    draw.rectangle((xx, yy, xx + 11, yy + 11), fill=(shade, shade, shade))
            sheet.paste(img, (x + (250 - img.width) // 2, y + (170 - img.height) // 2), img)
            # Keep long filenames visible and exact paths in manifest.json.
            label = PurePosixPath(name).name.encode("ascii", "replace").decode("ascii")
            draw.text((x + 6, y + 173), label[:39], fill="white")
            draw.text((x + 6, y + 187), label[39:78], fill="white")
            draw.text((x + 6, y + 202), info, fill=(190, 215, 229))
        sheet.save(output / f"review_{i // 24 + 1:02d}.png")
    return manifest


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    result = inspect(args.archive, args.output)
    print(json.dumps(result, ensure_ascii=False))
    print("PLAY03_VFX_ARCHIVE_INSPECTED")


if __name__ == "__main__":
    main()
