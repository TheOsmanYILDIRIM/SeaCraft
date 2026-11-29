#!/usr/bin/env python3
import io
from pathlib import Path
import tempfile
import unittest
import zipfile

from PIL import Image
from inspect_vfx_archive import inspect


class VfxArchiveTest(unittest.TestCase):
    def fixture(self, folder, path="shots/flash.png"):
        source = folder / "vfx.zip"
        img = Image.new("RGBA", (16, 8), (0, 0, 0, 0))
        img.putpixel((4, 5), (255, 100, 10, 255))
        buf = io.BytesIO()
        img.save(buf, format="PNG")
        with zipfile.ZipFile(source, "w") as z:
            z.writestr(path, buf.getvalue())
            z.writestr("layout.json", '{"frames": 1}')
        return source

    def test_image_metadata_and_review(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            data = inspect(self.fixture(root), root / "qa")
            image = next(x for x in data["files"] if x["path"].endswith(".png"))
            self.assertEqual((image["width"], image["height"]), (16, 8))
            self.assertEqual((image["alpha_min"], image["alpha_max"]), (0, 255))
            self.assertEqual(tuple(image["alpha_bbox"]), (4, 5, 5, 6))
            self.assertTrue((root / "qa/manifest.json").is_file())
            self.assertTrue((root / "qa/review_01.png").is_file())

    def test_path_traversal_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            with self.assertRaises(ValueError):
                inspect(self.fixture(root, "../flash.png"), root / "qa")

    def test_duplicate_member_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            source = self.fixture(root)
            with zipfile.ZipFile(source, "a") as z:
                z.writestr("SHOTS/FLASH.PNG", b"duplicate")
            with self.assertRaises(ValueError):
                inspect(source, root / "qa")


if __name__ == "__main__":
    unittest.main()
